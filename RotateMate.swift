//
//  RotateMate.swift
//  macOS 菜单栏显示器管家：旋转、分辨率、主屏、镜像、布局预设、防休眠
//
//  Copyright (c) 2026 RotateMate contributors
//  Released under the MIT License. See LICENSE.
//
//  实现要点：
//  · CoreGraphics 公开接口负责查询显示器、切换模式、计算位置、提交显示配置
//  · SkyLight 的 SLSSetDisplayRotation 设置旋转方向（唯一的非公开符号，已隔离）
//  · 旋转与定位在同一个 CGDisplayConfiguration 事务里提交，屏幕只闪一次
//  · 防休眠复用系统自带的 /usr/bin/caffeinate，不常驻后台线程
//
//  编译：./build.sh
//

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import ServiceManagement

// MARK: - 身份

let appName = "RotateMate"
let appBundleID = "io.github.ancecn.RotateMate"
let legacyBundleID = "com.local.DisplayRotate"
let legacyAgentLabel = "com.local.DisplayRotate"

// MARK: - 本地化

/// `--lang zh|en` 可以强制切换界面语言，方便测试和截图
var languageOverride: String?

var isChineseUI: Bool {
    if let override = languageOverride {
        return override.lowercased().hasPrefix("zh")
    }
    return (Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
}

/// 极简双语：中文系统用中文，其余用英文
func t(_ zh: String, _ en: String) -> String {
    isChineseUI ? zh : en
}

// MARK: - 常量

let appVersion: String = {
    if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
        return version
    }
    return "dev"
}()

/// 仓库地址：build.sh 会把 `git remote` 解析结果写进 Info.plist 的 RMRepositoryURL
let repositoryURL: String = {
    Bundle.main.infoDictionary?["RMRepositoryURL"] as? String
        ?? "https://github.com/ancecn/RotateMate"
}()

enum DefaultsKey {
    static let targetDisplay = "targetDisplayID"
    static let angles = "rotationAngles"
    static let hotKeyCode = "hotkeyKeyCode"
    static let hotKeyModifiers = "hotkeyModifiers"
    static let preventSleep = "preventSleep"
    static let keepDisplayAwake = "keepDisplayAwake"
    static let savedLayout = "savedLayout"
    /// 阻止休眠运行到指定时长后弹窗确认（Bool）
    static let sleepAutoOffEnabled = "sleepAutoOffEnabled"
    /// 上述时长的分钟数（Int，1…1440，默认 120）
    static let sleepAutoOffMinutes = "sleepAutoOffMinutes"
    /// 系统从睡眠恢复后询问是否关闭阻止休眠（Bool）
    static let sleepWakePrompt = "sleepWakePrompt"
}

/// 定时询问的默认时长：2 小时
let defaultAutoOffMinutes = 120
/// 询问窗口的倒计时秒数，超时视为"继续保持"
let sleepPromptCountdown = 10

func sleepAutoOffMinutes() -> Int {
    let defaults = UserDefaults.standard
    guard let value = defaults.object(forKey: DefaultsKey.sleepAutoOffMinutes) as? Int else {
        return defaultAutoOffMinutes
    }
    return min(max(value, 1), 1440)
}

// MARK: - 显示信息

struct Display {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltin: Bool
    let isMain: Bool
    let isMirrored: Bool
    let rotation: Int          // 0 / 90 / 180 / 270
    let bounds: CGRect
    let mode: CGDisplayMode?

    var width: Int { Int(bounds.width.rounded()) }
    var height: Int { Int(bounds.height.rounded()) }

    /// 面板的横向基准尺寸（把竖屏状态换算回横向）
    var baseSize: (w: Int, h: Int) {
        rotation == 90 || rotation == 270 ? (height, width) : (width, height)
    }

    var scale: Double {
        guard let mode, mode.width > 0 else { return 1 }
        return Double(mode.pixelWidth) / Double(mode.width)
    }

    var refreshRate: Int { Int((mode?.refreshRate ?? 0).rounded()) }

    /// 逻辑分辨率描述，例如 "1920×1080 @60Hz (2x)"
    var modeSummary: String {
        guard let mode else { return t("未知", "Unknown") }
        var text = "\(mode.width)×\(mode.height)"
        if mode.refreshRate > 0 { text += String(format: " @%.0fHz", mode.refreshRate) }
        if scale > 1.01 { text += String(format: " (%.1fx)", scale) }
        return text
    }

    var orientationText: String {
        switch rotation {
        case 0:   return t("横向", "Landscape")
        case 90:  return t("竖屏（左转）", "Portrait left")
        case 180: return t("倒置", "Upside down")
        case 270: return t("竖屏（右转）", "Portrait right")
        default:  return "\(rotation)°"
        }
    }
}

func onlineDisplayIDs() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    guard count > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetOnlineDisplayList(count, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

/// 生成文档截图时用：把真实显示器型号换成中性名字，
/// 避免把开发者的设备信息写进公开仓库（RM_DEMO_DISPLAY_NAME="External 4K"）
let demoDisplayName = ProcessInfo.processInfo.environment["RM_DEMO_DISPLAY_NAME"]

func screenName(for id: CGDirectDisplayID) -> String? {
    if let demoDisplayName, CGDisplayIsBuiltin(id) == 0 { return demoDisplayName }
    for screen in NSScreen.screens {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           number.uint32Value == id {
            return screen.localizedName
        }
    }
    return nil
}

func snapshot() -> [Display] {
    onlineDisplayIDs().map { id in
        let builtin = CGDisplayIsBuiltin(id) != 0
        let fallback = builtin ? t("内置显示器", "Built-in Display") : t("外接显示器", "External Display")
        let mirrored = CGDisplayIsInMirrorSet(id) != 0 && CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
        return Display(
            id: id,
            name: screenName(for: id) ?? "\(fallback) #\(id)",
            isBuiltin: builtin,
            isMain: CGDisplayIsMain(id) != 0,
            isMirrored: mirrored,
            rotation: Int(CGDisplayRotation(id).rounded()) % 360,
            bounds: CGDisplayBounds(id),
            mode: CGDisplayCopyDisplayMode(id)
        )
    }
}

// MARK: - 错误

enum RotateMateError: LocalizedError {
    case noDisplay
    case builtinUnsupported
    case apiUnavailable
    case invalidDegree(Int)
    case configureFailed(Int32)
    case verifyFailed(Int)
    case modeUnavailable
    case layoutEmpty
    case layoutMismatch
    case mirrorFailed
    case modeSubstituted

    var errorDescription: String? {
        switch self {
        case .noDisplay:
            return t("没有找到可用的显示器", "No display available")
        case .builtinUnsupported:
            return t("内置屏幕不支持旋转（系统限制），请对外接显示器操作",
                     "Rotating the built-in display is not supported by macOS")
        case .apiUnavailable:
            return t("当前系统版本不提供旋转接口", "This macOS version doesn't expose the rotation API")
        case .invalidDegree(let degree):
            return t("角度 \(degree) 无效，只支持 0 / 90 / 180 / 270",
                     "Invalid degree \(degree); use 0 / 90 / 180 / 270")
        case .configureFailed(let code):
            return t("系统拒绝了这次显示配置（错误码 \(code)）",
                     "The system rejected the display configuration (code \(code))")
        case .verifyFailed(let degree):
            return t("显示配置没有生效（目标 \(degree)°）", "The display change did not take effect (target \(degree)°)")
        case .modeUnavailable:
            return t("这块显示器没有匹配的分辨率", "No matching resolution on this display")
        case .layoutEmpty:
            return t("还没有保存过布局", "No layout has been saved yet")
        case .layoutMismatch:
            return t("保存布局时的显示器现在都不在了", "None of the saved displays are connected")
        case .mirrorFailed:
            return t("镜像切换没有生效", "Mirroring did not take effect")
        case .modeSubstituted:
            return t("系统没有接受这个分辨率，显示器仍是原来的模式（系统对超过面板像素的缩放模式有限制）",
                     "macOS refused this resolution and kept the previous mode (scaled modes above the panel's pixel count are limited)")
        }
    }
}

// MARK: - 旋转

private typealias SLSSetDisplayRotationFn = @convention(c) (UInt32, Int32) -> Int32

private let slsSetRotation: SLSSetDisplayRotationFn? = {
    let path = "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight"
    guard let handle = dlopen(path, RTLD_LAZY), let symbol = dlsym(handle, "SLSSetDisplayRotation") else {
        return nil
    }
    return unsafeBitCast(symbol, to: SLSSetDisplayRotationFn.self)
}()

func isValidDegree(_ value: Int) -> Bool {
    value == 0 || value == 90 || value == 180 || value == 270
}

/// 把指定显示器旋转到 target 角度，并保持它相对主屏的左右位置。
func rotate(displayID: CGDirectDisplayID, to target: Int, allowBuiltin: Bool = false) throws {
    guard let setRotation = slsSetRotation else { throw RotateMateError.apiUnavailable }
    guard isValidDegree(target) else { throw RotateMateError.invalidDegree(target) }
    wakeDisplayIfNeeded(displayID)
    guard let display = snapshot().first(where: { $0.id == displayID }) else { throw RotateMateError.noDisplay }
    if display.isBuiltin && !allowBuiltin { throw RotateMateError.builtinUnsupported }
    if display.rotation == target { return }

    let (baseWidth, baseHeight) = display.baseSize
    let newWidth = (target == 90 || target == 270) ? baseHeight : baseWidth

    // 主屏参考框：用于保持左右排列关系
    let mainFrame = snapshot().first(where: { $0.isMain })?.bounds
        ?? CGRect(x: 0, y: 0, width: newWidth, height: 0)

    var originX = Int(display.bounds.minX.rounded())
    var originY = Int(display.bounds.minY.rounded())

    if display.isMain {
        originX = 0
        originY = 0
    } else if display.bounds.maxX <= mainFrame.minX + 1 {
        // 位于主屏左侧：旋转后让右边缘继续贴住主屏
        originX = Int(mainFrame.minX) - newWidth
        originY = 0
    } else if display.bounds.minX >= mainFrame.maxX - 1 {
        // 位于主屏右侧：左边缘不动
        originX = Int(mainFrame.maxX)
        originY = 0
    }

    func commit() -> CGError {
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin.rawValue == 0, let config else { return begin }
        _ = setRotation(displayID, Int32(target))
        CGConfigureDisplayOrigin(config, displayID, Int32(originX), Int32(originY))
        return CGCompleteDisplayConfiguration(config, .forSession)
    }

    let result = commit()
    if result.rawValue != 0 { throw RotateMateError.configureFailed(result.rawValue) }

    // 等窗口服务器把新尺寸落地（通常 0.1~0.4 秒）
    for _ in 0..<12 {
        usleep(120_000)
        if let current = snapshot().first(where: { $0.id == displayID }), current.rotation == target {
            return
        }
    }

    // 偶发的第一次提交被丢弃，补发一次
    if commit().rawValue == 0 {
        for _ in 0..<12 {
            usleep(120_000)
            if let current = snapshot().first(where: { $0.id == displayID }), current.rotation == target {
                return
            }
        }
    }
    throw RotateMateError.verifyFailed(target)
}

func resolveTarget(_ selector: String?, in displays: [Display]) -> Display? {
    guard !displays.isEmpty else { return nil }
    switch selector {
    case .none, .some(""), .some("auto"), .some("external"):
        return displays.first(where: { !$0.isBuiltin }) ?? displays.first
    case .some("internal"), .some("builtin"):
        return displays.first(where: { $0.isBuiltin }) ?? displays.first
    case .some(let raw):
        if let id = UInt32(raw), let hit = displays.first(where: { $0.id == id }) { return hit }
        let digits = raw.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if let id = UInt32(digits), let hit = displays.first(where: { $0.id == id }) { return hit }
        let lowered = raw.lowercased()
        return displays.first { $0.name.lowercased().contains(lowered) }
            ?? displays.first(where: { !$0.isBuiltin })
    }
}

/// 菜单栏使用的目标屏：优先用户选过的，其次外接屏
func targetedDisplay() -> Display? {
    let displays = snapshot()
    if let stored = UserDefaults.standard.string(forKey: DefaultsKey.targetDisplay),
       let id = UInt32(stored),
       let hit = displays.first(where: { $0.id == id }) {
        return hit
    }
    return resolveTarget("auto", in: displays)
}

// MARK: - 角度组合

/// 用户在设置里勾选、允许热键轮转的角度，升序保存
func rotationAngles() -> [Int] {
    guard let stored = UserDefaults.standard.array(forKey: DefaultsKey.angles) as? [Int] else {
        return [0, 90]
    }
    let valid = Array(Set(stored.filter { isValidDegree($0) })).sorted()
    return valid.isEmpty ? [0, 90] : valid
}

func setRotationAngles(_ values: [Int]) {
    let valid = Array(Set(values.filter { isValidDegree($0) })).sorted()
    guard !valid.isEmpty else { return }
    UserDefaults.standard.set(valid, forKey: DefaultsKey.angles)
}

/// 在当前角度基础上，按用户选定的集合轮转到下一个角度
func nextRotation(after current: Int) -> Int {
    let angles = rotationAngles()
    if let index = angles.firstIndex(of: current) {
        return angles[(index + 1) % angles.count]
    }
    return angles.first(where: { $0 > current }) ?? angles[0]
}

// MARK: - 分辨率与刷新率

/// 把 CGDisplayMode 去重成用户能理解的一份清单，按分辨率、刷新率降序。
/// 必须带上 ShowDuplicateLowResolutionModes，否则"看起来像 1920×1080"这类缩放模式
/// （实际 3840×2160 像素）不会出现在列表里，切过去就退化成模糊的原生 1920×1080。
/// 同一尺寸同时存在原生与 HiDPI 时保留 HiDPI。
func displayModes(for id: CGDirectDisplayID) -> [CGDisplayMode] {
    // 显示器睡着时系统不返回任何模式，先叫醒再枚举，否则清单是空的
    wakeDisplayIfNeeded(id)
    let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
    let raw = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode])
        ?? (CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode])
        ?? []
    var best: [String: CGDisplayMode] = [:]
    for mode in raw {
        guard mode.width >= 640, mode.height >= 360 else { continue }
        // 太小的缩放模式（像素宽度不足 1920）系统会直接驳回或用低分辨率顶替，列出来只会误导
        if mode.pixelWidth > mode.width && mode.pixelWidth < 1920 { continue }
        let key = "\(mode.width)x\(mode.height)@\(Int(mode.refreshRate.rounded()))"
        if let current = best[key], current.pixelWidth >= mode.pixelWidth { continue }
        best[key] = mode
    }
    let unique = Array(best.values)
    return unique.sorted { lhs, rhs in
        if lhs.width != rhs.width { return lhs.width > rhs.width }
        if lhs.height != rhs.height { return lhs.height > rhs.height }
        if lhs.pixelWidth != rhs.pixelWidth { return lhs.pixelWidth > rhs.pixelWidth }
        return lhs.refreshRate > rhs.refreshRate
    }
}

/// NSPopUpButton 的 representedObject 不能直接放 CGDisplayMode（CF 类型不支持条件转型）
final class ModeBox {
    let mode: CGDisplayMode
    init(_ mode: CGDisplayMode) { self.mode = mode }
}

func modeLabel(_ mode: CGDisplayMode) -> String {
    var text = "\(mode.width)×\(mode.height)"
    if mode.refreshRate > 0 { text += String(format: " @%.0fHz", mode.refreshRate) }
    // 用倍率标注，菜单宽度有限；具体像素数放在 toolTip 里（见 modeDetail）
    if mode.width > 0 && mode.pixelWidth / mode.width > 1 {
        let scale = Double(mode.pixelWidth) / Double(mode.width)
        text += String(format: " · %.0f×", scale)
    }
    return text
}

/// 菜单项与下拉框的悬停说明，把"这块屏实际渲染多少像素"讲清楚
func modeDetail(_ mode: CGDisplayMode) -> String {
    var text = "\(mode.width)×\(mode.height)"
    if mode.refreshRate > 0 { text += String(format: " @%.0fHz", mode.refreshRate) }
    if mode.width > 0 && mode.pixelWidth > mode.width {
        let scale = Double(mode.pixelWidth) / Double(mode.width)
        text += t("；实际渲染 \(mode.pixelWidth)×\(mode.pixelHeight) 像素（\(String(format: "%.1f", scale)) 倍）",
                  "; renders \(mode.pixelWidth)×\(mode.pixelHeight) pixels (\(String(format: "%.1f", scale))x)")
    } else {
        text += t("；1:1 原生像素，无缩放", "; 1:1 native pixels, no scaling")
    }
    return text
}

/// 显示器睡着的时候，系统会把所有显示配置请求都驳回（1014）。
/// 从命令行或定时任务触发时很容易撞上，所以先把它叫醒。
func wakeDisplayIfNeeded(_ id: CGDirectDisplayID) {
    guard CGDisplayIsAsleep(id) != 0 else { return }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
    task.arguments = ["-u", "-t", "1"]
    try? task.run()
    task.waitUntilExit()
    usleep(400_000)
}

/// 换分辨率时，显示器应该留在原来的那一侧，而不是被系统甩到主屏右边。
/// 坐标系是"点"，主屏左上角为 (0,0)；旋转 90/270 时宽高要互换。
func anchoredOrigin(display: Display, newMode: CGDisplayMode) -> CGPoint? {
    if display.isMain { return CGPoint(x: 0, y: 0) }
    let displays = snapshot()
    guard let main = displays.first(where: { $0.isMain }) else { return nil }
    let swapped = display.rotation == 90 || display.rotation == 270
    let width = CGFloat(swapped ? newMode.height : newMode.width)
    let height = CGFloat(swapped ? newMode.width : newMode.height)
    let old = display.bounds
    let mainBounds = main.bounds

    if old.maxX <= mainBounds.minX + 1 {
        return CGPoint(x: mainBounds.minX - width, y: old.minY)
    }
    if old.minX >= mainBounds.maxX - 1 {
        return CGPoint(x: mainBounds.maxX, y: old.minY)
    }
    if old.maxY <= mainBounds.minY + 1 {
        return CGPoint(x: old.minX, y: mainBounds.minY - height)
    }
    if old.minY >= mainBounds.maxY - 1 {
        return CGPoint(x: old.minX, y: mainBounds.maxY)
    }
    return CGPoint(x: old.minX, y: old.minY)
}

/// 提交后确认系统真的吃下了这个模式：像素宽度、逻辑尺寸、刷新率都要对上。
/// 有些"超过面板像素"的缩放模式会被系统悄悄换成同尺寸的低分辨率模式，
/// 菜单上写着 HiDPI、屏幕却还是模糊的，就是这个原因。
func confirmMode(displayID: CGDirectDisplayID, expected: CGDisplayMode, timeout: TimeInterval = 1.2) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
        if let now = CGDisplayCopyDisplayMode(displayID),
           now.width == expected.width, now.height == expected.height,
           now.pixelWidth == expected.pixelWidth,
           abs(now.refreshRate - expected.refreshRate) < 1.5 {
            return true
        }
        usleep(80_000)
    } while Date() < deadline
    return false
}

func applyMode(displayID: CGDirectDisplayID, mode: CGDisplayMode) throws {
    wakeDisplayIfNeeded(displayID)
    let display = snapshot().first(where: { $0.id == displayID })
    if let current = display?.mode,
       current.width == mode.width, current.height == mode.height,
       current.pixelWidth == mode.pixelWidth,
       Int(current.refreshRate.rounded()) == Int(mode.refreshRate.rounded()) {
        return
    }
    let origin = display.flatMap { anchoredOrigin(display: $0, newMode: mode) }
    let previous = display?.mode

    var config: CGDisplayConfigRef?
    let begin = CGBeginDisplayConfiguration(&config)
    guard begin.rawValue == 0, let config else { throw RotateMateError.configureFailed(begin.rawValue) }

    // 任何一步失败都必须显式取消，否则这条配置事务会挂在那里，
    // 之后所有显示配置都会以 1014 被拒，直到显示器休眠或重插才恢复。
    var committed = false
    defer { if !committed { CGCancelDisplayConfiguration(config) } }

    let configure = CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
    guard configure.rawValue == 0 else { throw RotateMateError.configureFailed(configure.rawValue) }
    if let origin {
        let moved = CGConfigureDisplayOrigin(config, displayID, Int32(origin.x), Int32(origin.y))
        if moved.rawValue != 0 {
            // 原点不被接受时退回只改分辨率，总比整次操作失败好
            CGCancelDisplayConfiguration(config)
            var retry: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&retry).rawValue == 0, let retry else {
                throw RotateMateError.configureFailed(moved.rawValue)
            }
            let again = CGConfigureDisplayWithDisplayMode(retry, displayID, mode, nil)
            guard again.rawValue == 0 else {
                CGCancelDisplayConfiguration(retry)
                throw RotateMateError.configureFailed(again.rawValue)
            }
            let retryDone = CGCompleteDisplayConfiguration(retry, .forSession)
            guard retryDone.rawValue == 0 else { throw RotateMateError.configureFailed(retryDone.rawValue) }
            if !confirmMode(displayID: displayID, expected: mode) {
                rollbackMode(displayID: displayID, previous: previous, origin: display?.bounds.origin)
                throw RotateMateError.modeSubstituted
            }
            return
        }
    }

    let done = CGCompleteDisplayConfiguration(config, .forSession)
    guard done.rawValue == 0 else { throw RotateMateError.configureFailed(done.rawValue) }
    committed = true
    if !confirmMode(displayID: displayID, expected: mode) {
        rollbackMode(displayID: displayID, previous: previous, origin: display?.bounds.origin)
        throw RotateMateError.modeSubstituted
    }
}

/// 系统把请求的模式换成了别的（常见于超过面板像素的缩放模式），
/// 把原来的模式装回去，别让屏幕停在一个菜单上没有的中间态。
func rollbackMode(displayID: CGDirectDisplayID, previous: CGDisplayMode?, origin: CGPoint?) {
    guard let previous else { return }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config).rawValue == 0, let config else { return }
    if CGConfigureDisplayWithDisplayMode(config, displayID, previous, nil).rawValue != 0 {
        CGCancelDisplayConfiguration(config)
        return
    }
    if let origin {
        _ = CGConfigureDisplayOrigin(config, displayID, Int32(origin.x), Int32(origin.y))
    }
    _ = CGCompleteDisplayConfiguration(config, .forSession)
    usleep(150_000)
}

/// 按 "1920x1080" 或 "1920x1080@60" 在候选里找最接近的一块。
/// 竖屏时系统返回的模式本身是转过来的（1080x1920），所以两种朝向都要试。
func findMode(_ query: String, in modes: [CGDisplayMode], rotation: Int = 0) -> CGDisplayMode? {
    let normalized = query.lowercased()
        .replacingOccurrences(of: "×", with: "x")
        .replacingOccurrences(of: " ", with: "")
    let parts = normalized.split(separator: "@")
    let sizeParts = parts[0].split(separator: "x")
    guard sizeParts.count == 2, let width = Int(sizeParts[0]), let height = Int(sizeParts[1]) else {
        return nil
    }
    let wantRate = parts.count > 1 ? Int(parts[1].replacingOccurrences(of: "hz", with: "")) : nil

    func pick(_ w: Int, _ h: Int) -> CGDisplayMode? {
        let candidates = modes.filter { $0.width == w && $0.height == h }
        guard !candidates.isEmpty else { return nil }
        if let wantRate {
            return candidates.min {
                abs(Int($0.refreshRate.rounded()) - wantRate) < abs(Int($1.refreshRate.rounded()) - wantRate)
            }
        }
        return candidates.max {
            if $0.pixelWidth != $1.pixelWidth { return $0.pixelWidth < $1.pixelWidth }
            return $0.refreshRate < $1.refreshRate
        }
    }

    if let hit = pick(width, height) { return hit }
    if rotation == 90 || rotation == 270 {
        return pick(height, width)
    }
    return nil
}

// MARK: - 主显示器

/// 把指定显示器移到原点，菜单栏与程序坞随之迁移
func setMainDisplay(_ id: CGDirectDisplayID) throws {
    wakeDisplayIfNeeded(id)
    let displays = snapshot().filter { !$0.isMirrored }
    guard let target = displays.first(where: { $0.id == id }) else { throw RotateMateError.noDisplay }
    if target.isMain { return }

    let dx = -target.bounds.minX
    let dy = -target.bounds.minY

    var config: CGDisplayConfigRef?
    let begin = CGBeginDisplayConfiguration(&config)
    guard begin.rawValue == 0, let config else { throw RotateMateError.configureFailed(begin.rawValue) }
    for display in displays {
        let x = Int32((display.bounds.minX + dx).rounded())
        let y = Int32((display.bounds.minY + dy).rounded())
        CGConfigureDisplayOrigin(config, display.id, x, y)
    }
    let done = CGCompleteDisplayConfiguration(config, .forSession)
    guard done.rawValue == 0 else { throw RotateMateError.configureFailed(done.rawValue) }

    for _ in 0..<10 {
        usleep(120_000)
        if CGDisplayIsMain(id) != 0 { return }
    }
    throw RotateMateError.verifyFailed(0)
}

// MARK: - 镜像

func setMirror(_ enabled: Bool, secondary: CGDirectDisplayID, master: CGDirectDisplayID) throws {
    wakeDisplayIfNeeded(secondary)
    wakeDisplayIfNeeded(master)
    var config: CGDisplayConfigRef?
    let begin = CGBeginDisplayConfiguration(&config)
    guard begin.rawValue == 0, let config else { throw RotateMateError.configureFailed(begin.rawValue) }
    let target: CGDirectDisplayID = enabled ? master : kCGNullDirectDisplay
    let result = CGConfigureDisplayMirrorOfDisplay(config, secondary, target)
    guard result.rawValue == 0 else {
        CGCancelDisplayConfiguration(config)
        throw RotateMateError.configureFailed(result.rawValue)
    }
    let done = CGCompleteDisplayConfiguration(config, .forSession)
    guard done.rawValue == 0 else { throw RotateMateError.configureFailed(done.rawValue) }

    for _ in 0..<10 {
        usleep(120_000)
        let mirrored = CGDisplayIsInMirrorSet(secondary) != 0 && CGDisplayMirrorsDisplay(secondary) != kCGNullDirectDisplay
        if mirrored == enabled { return }
    }
    throw RotateMateError.mirrorFailed
}

// MARK: - 布局预设

struct LayoutEntry: Codable {
    var id: UInt32
    var name: String
    var x: Int
    var y: Int
    var rotation: Int
    var isMain: Bool
    var isMirrored: Bool
}

func captureLayout() -> [LayoutEntry] {
    snapshot().map {
        LayoutEntry(id: $0.id, name: $0.name,
                    x: Int($0.bounds.minX.rounded()), y: Int($0.bounds.minY.rounded()),
                    rotation: $0.rotation, isMain: $0.isMain, isMirrored: $0.isMirrored)
    }
}

func saveLayoutPreset() {
    guard let data = try? JSONEncoder().encode(captureLayout()) else { return }
    UserDefaults.standard.set(data, forKey: DefaultsKey.savedLayout)
}

func loadLayoutPreset() throws -> [LayoutEntry] {
    guard let data = UserDefaults.standard.data(forKey: DefaultsKey.savedLayout),
          let entries = try? JSONDecoder().decode([LayoutEntry].self, from: data),
          !entries.isEmpty else {
        throw RotateMateError.layoutEmpty
    }
    return entries
}

/// 恢复保存时的旋转与排列；不存在的显示器自动跳过
@discardableResult
func restoreLayoutPreset(allowBuiltin: Bool = false) throws -> Int {
    let entries = try loadLayoutPreset()
    let current = snapshot()
    var matched: [(Display, LayoutEntry)] = []
    for entry in entries {
        if let hit = current.first(where: { $0.id == entry.id }) {
            matched.append((hit, entry))
        } else if let hit = current.first(where: { $0.name == entry.name }) {
            matched.append((hit, entry))
        }
    }
    guard !matched.isEmpty else { throw RotateMateError.layoutMismatch }

    // 保存的主屏没接上时，把所有坐标平移，保证原点落在还活着的屏幕上
    var dx = 0
    var dy = 0
    if !matched.contains(where: { $0.1.isMain }) {
        let anchor = matched[0].1
        dx = -anchor.x
        dy = -anchor.y
    }

    guard let setRotation = slsSetRotation else { throw RotateMateError.apiUnavailable }
    var config: CGDisplayConfigRef?
    let begin = CGBeginDisplayConfiguration(&config)
    guard begin.rawValue == 0, let config else { throw RotateMateError.configureFailed(begin.rawValue) }

    for (display, entry) in matched {
        if display.rotation != entry.rotation && !(display.isBuiltin && !allowBuiltin) {
            _ = setRotation(display.id, Int32(entry.rotation))
        }
        CGConfigureDisplayOrigin(config, display.id, Int32(entry.x + dx), Int32(entry.y + dy))
    }
    let done = CGCompleteDisplayConfiguration(config, .forSession)
    guard done.rawValue == 0 else { throw RotateMateError.configureFailed(done.rawValue) }

    for _ in 0..<12 {
        usleep(120_000)
        let settled = matched.allSatisfy { display, entry in
            guard let fresh = snapshot().first(where: { $0.id == display.id }) else { return true }
            if fresh.isBuiltin && !allowBuiltin { return true }
            return fresh.rotation == entry.rotation
        }
        if settled { break }
    }

    // 若保存时另有主屏，把它挪回原点
    if let mainEntry = matched.first(where: { $0.1.isMain }) {
        try? setMainDisplay(mainEntry.0.id)
    }
    return matched.count
}

// MARK: - 热键

struct HotKeySetting {
    var keyCode: Int
    var modifiers: Int

    static let `default` = HotKeySetting(keyCode: kVK_ANSI_R,
                                         modifiers: controlKey | optionKey | cmdKey)

    static var current: HotKeySetting {
        let defaults = UserDefaults.standard
        return HotKeySetting(
            keyCode: defaults.object(forKey: DefaultsKey.hotKeyCode) as? Int ?? HotKeySetting.default.keyCode,
            modifiers: defaults.object(forKey: DefaultsKey.hotKeyModifiers) as? Int ?? HotKeySetting.default.modifiers
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(keyCode, forKey: DefaultsKey.hotKeyCode)
        defaults.set(modifiers, forKey: DefaultsKey.hotKeyModifiers)
    }

    var displayName: String {
        var text = ""
        if modifiers & controlKey != 0 { text += "⌃" }
        if modifiers & optionKey != 0 { text += "⌥" }
        if modifiers & shiftKey != 0 { text += "⇧" }
        if modifiers & cmdKey != 0 { text += "⌘" }
        return text + HotKeySetting.keyName(keyCode)
    }

    static func keyName(_ code: Int) -> String {
        let table: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥",
            kVK_Delete: "⌫", kVK_Escape: "⎋"
        ]
        return table[code] ?? "#\(code)"
    }

    static func keyCode(for name: String) -> Int? {
        let upper = name.uppercased()
        if let named = ["SPACE": kVK_Space, "RETURN": kVK_Return, "TAB": kVK_Tab][upper] {
            return named
        }
        for code in 0...127 where keyName(code) == upper {
            return code
        }
        return nil
    }

    /// 解析 "ctrl+opt+cmd+r" 这类描述
    static func parse(_ text: String) -> HotKeySetting? {
        let parts = text.lowercased().split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last, let code = keyCode(for: last) else { return nil }
        var modifiers = 0
        for part in parts.dropLast() {
            switch part {
            case "ctrl", "control": modifiers |= controlKey
            case "opt", "alt", "option": modifiers |= optionKey
            case "cmd", "command": modifiers |= cmdKey
            case "shift": modifiers |= shiftKey
            default: return nil
            }
        }
        guard modifiers != 0 else { return nil }
        return HotKeySetting(keyCode: code, modifiers: modifiers)
    }
}

/// 把 NSEvent 的修饰键换算成 Carbon 位掩码
func carbonModifiers(from flags: NSEvent.ModifierFlags) -> Int {
    var value = 0
    if flags.contains(.control) { value |= controlKey }
    if flags.contains(.option) { value |= optionKey }
    if flags.contains(.shift) { value |= shiftKey }
    if flags.contains(.command) { value |= cmdKey }
    return value
}

// MARK: - 防休眠

/// 通过系统自带的 caffeinate 阻止休眠
///
/// 菜单栏模式下让 caffeinate 盯着主进程（`-w`），App 退出即自动解除；
/// 命令行走另一条路：脱离进程记录 PID，这样终端关掉也不会掉。
// MARK: - 菜单栏图标

/// 旋转箭头 + 防休眠角标。角标用咖啡杯——系统 caffeinate 的隐喻，
/// Caffeine/Amphetamine 一类工具也用它，用户不用学。整张图保持 template，
/// 由系统负责深浅色与菜单栏染色。
func statusBarImage(sleepGuardActive: Bool) -> NSImage? {
    let baseConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
    var base: NSImage?
    for name in ["rotate.right", "arrow.triangle.2.circlepath"] {
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: appName) {
            base = image.withSymbolConfiguration(baseConfig) ?? image
            break
        }
    }
    guard let base else { return nil }
    base.isTemplate = true
    guard sleepGuardActive else { return base }

    let badgeConfig = NSImage.SymbolConfiguration(pointSize: 8, weight: .semibold)
    let badge = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(badgeConfig)

    let gap: CGFloat = 1.5
    let badgeSize = badge?.size ?? NSSize(width: 6, height: 6)
    let width = base.size.width + gap + badgeSize.width
    let height = max(base.size.height, badgeSize.height + 2)

    let composed = NSImage(size: NSSize(width: width, height: height))
    composed.lockFocus()
    base.draw(in: NSRect(x: 0, y: (height - base.size.height) / 2 + 1,
                         width: base.size.width, height: base.size.height))
    if let badge {
        badge.draw(in: NSRect(x: width - badgeSize.width, y: 0,
                              width: badgeSize.width, height: badgeSize.height))
    } else {
        // 系统没有这个符号时退化为实心圆点，至少状态可见
        NSBezierPath(ovalIn: NSRect(x: width - 6, y: 0, width: 5, height: 5)).fill()
    }
    composed.unlockFocus()
    composed.isTemplate = true
    return composed
}

final class SleepGuard {
    static let shared = SleepGuard()

    /// CLI 与菜单栏是两个进程，谁改了防休眠状态都广播一声，另一边刷新图标
    static let stateChangedNotification = Notification.Name("\(appBundleID).sleepStateChanged")

    private func broadcastStateChange() {
        DistributedNotificationCenter.default().postNotificationName(
            Self.stateChangedNotification, object: appBundleID, userInfo: nil, deliverImmediately: true)
    }

    static var pidFile: String {
        let base = ("~/Library/Application Support/RotateMate" as NSString).expandingTildeInPath
        return (base as NSString).appendingPathComponent("caffeinate.pid")
    }

    /// 记录本次阻止休眠的开始时刻，供定时询问计算截止时间（两个进程共用）
    static var startStampFile: String {
        let base = ("~/Library/Application Support/RotateMate" as NSString).expandingTildeInPath
        return (base as NSString).appendingPathComponent("caffeinate.started")
    }

    private var process: Process?

    private func recordedPID() -> Int32? {
        guard let text = try? String(contentsOfFile: Self.pidFile, encoding: .utf8),
              let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        // PID 可能被系统复用，确认它真的是 caffeinate
        guard isCaffeinate(pid) else {
            clearPID()
            return nil
        }
        return pid
    }

    private func isCaffeinate(_ pid: Int32) -> Bool {
        guard kill(pid, 0) == 0 else { return false }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-p", String(pid), "-o", "comm="]
        let pipe = Pipe()
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let path = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return path.hasSuffix("caffeinate")
    }

    private func writePID(_ pid: Int32) {
        let manager = FileManager.default
        try? manager.createDirectory(atPath: (Self.pidFile as NSString).deletingLastPathComponent,
                                     withIntermediateDirectories: true)
        try? String(pid).write(toFile: Self.pidFile, atomically: true, encoding: .utf8)
    }

    private func clearPID() {
        try? FileManager.default.removeItem(atPath: Self.pidFile)
    }

    private func writeStartStamp() {
        try? FileManager.default.createDirectory(
            atPath: (Self.startStampFile as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true)
        try? String(Date().timeIntervalSince1970).write(toFile: Self.startStampFile, atomically: true, encoding: .utf8)
    }

    private func clearStartStamp() {
        try? FileManager.default.removeItem(atPath: Self.startStampFile)
    }

    /// 本次阻止休眠的开始时刻；没有记录时返回 nil
    var startedAt: Date? {
        guard let text = try? String(contentsOfFile: Self.startStampFile, encoding: .utf8),
              let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Date(timeIntervalSince1970: value)
    }

    /// 用户选择"继续保持"后重新计时，从此刻开始累计
    func restartClock() {
        guard isActive else { return }
        writeStartStamp()
    }

    var isActive: Bool {
        if let process, process.isRunning { return true }
        return recordedPID() != nil
    }

    /// tiedToSelf 为真时 caffeinate 会在主进程结束时自动退出（菜单栏 App 用）
    func start(tiedToSelf: Bool = true) {
        guard !isActive else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        var args = ["-i", "-s"]
        if UserDefaults.standard.bool(forKey: DefaultsKey.keepDisplayAwake) {
            args.insert("-d", at: 0)
        }
        if tiedToSelf {
            args += ["-w", String(getpid())]
        }
        task.arguments = args
        do {
            try task.run()
            process = task
            if !tiedToSelf { writePID(task.processIdentifier) }
            writeStartStamp()
            broadcastStateChange()
        } catch {
            process = nil
        }
    }

    func stop() {
        let hadProcess = process != nil
        process?.terminate()
        process = nil
        let pid = recordedPID()
        if let pid {
            kill(pid, SIGTERM)
        }
        clearPID()
        clearStartStamp()
        if hadProcess || pid != nil { broadcastStateChange() }
    }

    /// 让当前状态与设置保持一致
    func syncWithSettings() {
        if UserDefaults.standard.bool(forKey: DefaultsKey.preventSleep) {
            if !isActive { start() }
        } else {
            stop()
        }
    }
}

// MARK: - 防休眠提醒

/// 调试日志：只有设置了 RM_DEBUG_LOG 才写文件，正常使用不留任何痕迹
func rmDebugLog(_ message: String) {
    guard let path = ProcessInfo.processInfo.environment["RM_DEBUG_LOG"] else { return }
    let line = "[\(String(format: "%.1f", Date().timeIntervalSince1970))] \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    if let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        try? data.write(to: URL(fileURLWithPath: path))
    }
}

enum SleepPromptKind {
    case autoOff
    case wake

    var heading: String {
        switch self {
        case .autoOff: return t("阻止系统休眠已运行较长时间", "The sleep guard has been running for a while")
        case .wake:    return t("系统已从睡眠中恢复", "The Mac has just woken from sleep")
        }
    }
}

/// 询问窗口：默认 10 秒倒计时，超时视为"继续保持"；
/// "关闭阻止休眠"必须由用户主动确认才执行，避免无人值守时被误关。
final class SleepPromptController: NSWindowController {
    enum Result: String {
        case keep
        case disable
    }

    private let kind: SleepPromptKind
    private let detail: String
    private var remaining: Int
    private let onFinish: (Result) -> Void
    private var ticker: Timer?
    private var finished = false
    private var countdownLabel: NSTextField!

    init(kind: SleepPromptKind, detail: String, countdown: Int = sleepPromptCountdown,
         onFinish: @escaping (Result) -> Void) {
        self.kind = kind
        self.detail = detail
        self.remaining = countdown
        self.onFinish = onFinish
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 180),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = appName
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        super.init(window: panel)
        buildContent()
        panel.center()
    }

    required init?(coder: NSCoder) {
        fatalError("SleepPromptController is created in code")
    }

    private func buildContent() {
        guard let window else { return }
        let heading = NSTextField(labelWithString: kind.heading)
        heading.font = NSFont.boldSystemFont(ofSize: 13)

        let body = NSTextField(wrappingLabelWithString: detail)
        body.font = NSFont.systemFont(ofSize: 11)
        body.textColor = .secondaryLabelColor

        countdownLabel = NSTextField(labelWithString: "")
        countdownLabel.font = NSFont.systemFont(ofSize: 11)
        countdownLabel.textColor = .tertiaryLabelColor

        let stopButton = NSButton(title: t("关闭阻止休眠", "Stop blocking sleep"),
                                  target: self, action: #selector(stopTapped))
        stopButton.bezelStyle = .rounded
        stopButton.keyEquivalent = "\r"

        let keepButton = NSButton(title: t("继续保持", "Keep it on"),
                                  target: self, action: #selector(keepTapped))
        keepButton.bezelStyle = .rounded
        keepButton.keyEquivalent = "\u{1b}"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [spacer, keepButton, stopButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 10

        let column = NSStackView(views: [heading, body, countdownLabel, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            body.widthAnchor.constraint(equalTo: column.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: column.widthAnchor)
        ])
        window.contentView = content
        window.setContentSize(NSSize(width: 420, height: content.fittingSize.height))
        window.center()
        updateCountdownText()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        updateCountdownText()
        let ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.remaining -= 1
            if self.remaining <= 0 {
                self.finish(.keep)
            } else {
                self.updateCountdownText()
            }
        }
        ticker.tolerance = 0.2
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker

        // 自动化测试：RM_PROMPT_AUTO=keep|disable 时自动作答
        if let auto = ProcessInfo.processInfo.environment["RM_PROMPT_AUTO"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.finish(auto == "disable" ? .disable : .keep)
            }
        }
    }

    private func updateCountdownText() {
        countdownLabel.stringValue = t("\(remaining) 秒内不作选择，将继续阻止休眠",
                                       "No choice within \(remaining) s keeps the guard on")
    }

    private func finish(_ result: Result) {
        guard !finished else { return }
        finished = true
        ticker?.invalidate()
        ticker = nil
        window?.orderOut(nil)
        window?.close()
        rmDebugLog("prompt finished: \(result.rawValue)")
        onFinish(result)
    }

    @objc private func stopTapped() { finish(.disable) }
    @objc private func keepTapped() { finish(.keep) }
}

/// 定时询问与"醒来询问"的调度中心
///
/// 只运行在菜单栏进程里：命令行进程用完即退，无法承担弹窗。
/// 触发时刻由 `caffeinate.started` 里的开始时刻加设置中的时长算出，
/// 因此命令行 `sleep on` 启动的拦截同样受管。
final class SleepWatchdog: NSObject {
    static let shared = SleepWatchdog()

    private var timer: Timer?
    private var prompt: SleepPromptController?
    private var activated = false
    /// 每次重新调度就递增，回调里比对自己的代号，丢弃已过期的触发
    private var generation = 0

    func activate() {
        guard !activated else { return }
        activated = true
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleWake), name: NSWorkspace.didWakeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            forName: SleepGuard.stateChangedNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.schedule() }
        schedule()

        // 测试用：RM_WAKE_TEST_DELAY=秒数 时，延迟触发一次"从睡眠恢复"的处理流程
        if let raw = ProcessInfo.processInfo.environment["RM_WAKE_TEST_DELAY"],
           let delay = Double(raw), delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                rmDebugLog("simulated wake")
                self?.handleWake()
            }
        }
    }

    func deactivate() {
        timer?.invalidate()
        timer = nil
        prompt?.close()
        prompt = nil
    }

    /// 重算下一次询问时刻；启动、状态变化、设置修改都会调用
    func schedule() {
        timer?.invalidate()
        timer = nil
        generation += 1
        let generation = self.generation
        guard SleepGuard.shared.isActive else {
            rmDebugLog("schedule: guard idle")
            return
        }
        guard UserDefaults.standard.bool(forKey: DefaultsKey.sleepAutoOffEnabled) else {
            rmDebugLog("schedule: auto-off disabled")
            return
        }
        let interval = autoOffInterval()
        var started = SleepGuard.shared.startedAt
        if started == nil {
            SleepGuard.shared.restartClock()
            started = Date()
        }
        let delay = (started ?? Date()).addingTimeInterval(interval).timeIntervalSinceNow
        rmDebugLog("schedule: interval=\(Int(interval))s delay=\(String(format: "%.1f", delay))s")
        if delay <= 0.5 {
            DispatchQueue.main.async { [weak self] in self?.fireAutoOff(generation: generation) }
            return
        }
        let pending = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.fireAutoOff(generation: generation)
        }
        pending.tolerance = 1
        RunLoop.main.add(pending, forMode: .common)
        timer = pending
    }

    private func autoOffInterval() -> TimeInterval {
        if let raw = ProcessInfo.processInfo.environment["RM_AUTO_OFF_SECONDS"],
           let seconds = Double(raw), seconds > 0 {
            return seconds
        }
        return TimeInterval(sleepAutoOffMinutes()) * 60
    }

    private func fireAutoOff(generation: Int) {
        guard generation == self.generation else {
            rmDebugLog("fireAutoOff: stale generation \(generation) ignored")
            return
        }
        rmDebugLog("fireAutoOff: active=\(SleepGuard.shared.isActive) promptOpen=\(prompt != nil)")
        guard SleepGuard.shared.isActive, prompt == nil else { return }
        let minutes = sleepAutoOffMinutes()
        let detail = t("阻止休眠已运行 \(minutes) 分钟。关闭后恢复系统原有的睡眠策略；不作选择则继续阻止休眠。",
                       "The sleep guard has been running for \(minutes) minutes. Stopping it restores the normal sleep policy; doing nothing keeps it running.")
        present(kind: .autoOff, detail: detail)
    }

    @objc private func handleWake() {
        rmDebugLog("handleWake: active=\(SleepGuard.shared.isActive)")
        schedule()
        guard SleepGuard.shared.isActive, prompt == nil else { return }
        guard UserDefaults.standard.bool(forKey: DefaultsKey.sleepWakePrompt) else { return }
        let detail = t("系统已从睡眠中恢复，阻止休眠仍在运行。关闭后恢复系统原有的睡眠策略。",
                       "The Mac has woken up and the sleep guard is still running. Stopping it restores the normal sleep policy.")
        present(kind: .wake, detail: detail)
    }

    private func present(kind: SleepPromptKind, detail: String) {
        rmDebugLog("present: \(kind == .wake ? "wake" : "autoOff")")
        let controller = SleepPromptController(kind: kind, detail: detail) { [weak self] result in
            self?.resolve(result, kind: kind)
            DispatchQueue.main.async { self?.prompt = nil }
        }
        prompt = controller
        controller.show()
    }

    private func resolve(_ result: SleepPromptController.Result, kind: SleepPromptKind) {
        switch result {
        case .disable:
            disableGuard()
        case .keep:
            // 定时询问选择继续时重新计时，避免下一次立刻再问
            if kind == .autoOff {
                SleepGuard.shared.restartClock()
                schedule()
            }
        }
    }

    private func disableGuard() {
        generation += 1
        UserDefaults.standard.set(false, forKey: DefaultsKey.preventSleep)
        SleepGuard.shared.stop()
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - 开机自动运行

enum LoginItem {
    static var launchAgentPath: String {
        ("~/Library/LaunchAgents/\(appBundleID).plist" as NSString).expandingTildeInPath
    }

    static var legacyAgentPath: String {
        ("~/Library/LaunchAgents/\(legacyAgentLabel).plist" as NSString).expandingTildeInPath
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *), SMAppService.mainApp.status == .enabled { return true }
        return FileManager.default.fileExists(atPath: launchAgentPath)
    }

    static var requiresApproval: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .requiresApproval }
        return false
    }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    if SMAppService.mainApp.status != .enabled {
                        try SMAppService.mainApp.register()
                    }
                } else {
                    try? SMAppService.mainApp.unregister()
                }
                removeAgents()
                return true
            } catch {
                return writeLaunchAgent(enabled)
            }
        }
        return writeLaunchAgent(enabled)
    }

    private static func removeAgents() {
        try? FileManager.default.removeItem(atPath: launchAgentPath)
        try? FileManager.default.removeItem(atPath: legacyAgentPath)
    }

    @discardableResult
    private static func writeLaunchAgent(_ enabled: Bool) -> Bool {
        let manager = FileManager.default
        removeAgents()
        guard enabled else { return true }
        let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key><string>\(appBundleID)</string>
            <key>ProgramArguments</key>
            <array><string>\(executable)</string></array>
            <key>RunAtLoad</key><true/>
            <key>ProcessType</key><string>Interactive</string>
            <key>LimitLoadToSessionType</key><string>Aqua</string>
        </dict>
        </plist>
        """
        try? manager.createDirectory(atPath: ("~/Library/LaunchAgents" as NSString).expandingTildeInPath,
                                     withIntermediateDirectories: true)
        return (try? plist.write(toFile: launchAgentPath, atomically: true, encoding: .utf8)) != nil
    }
}

// MARK: - 命令行

func helpersText() -> String {
    t("""
    用法：RotateMate <命令> [参数]

      toggle [目标]        在设置里勾选的角度之间轮转（默认外接屏）
      next   [目标]        顺时针旋转 90°
      set <角度> [目标]    转到 0 / 90 / 180 / 270
      angles [列表]        查看或设置轮转角度，例如 angles 0,90,270
      status               查看所有显示器的方向、分辨率与位置
      json                 以 JSON 输出，便于脚本消费
      mode list [目标]     列出该显示器支持的分辨率与刷新率
      mode <WxH[@Hz]> [目标]  切换分辨率，例如 mode 1920x1080@60
      main <目标>          把指定显示器设为主屏
      mirror on|off        镜像 / 扩展
      layout save|restore  保存或恢复整套屏幕排列
      sleep on|off|status  阻止系统休眠（长任务用）
      sleep autooff <分钟|off>  到设定时长后弹窗询问是否继续，不设则不询问
      sleep wake on|off    系统从睡眠恢复后是否询问关闭阻止休眠
      login on|off         开机自动运行（不带参数则查询）
      hotkey [组合键]      查看或设置热键，例如 hotkey ctrl+opt+cmd+r
      prefs                打开设置窗口
      version              显示版本

    目标可以写：external（默认）、internal、显示器 id、名称片段
    选项：
      --allow-internal     允许旋转内置屏（Intel MacBook 支持，Apple Silicon 不支持）

    示例：
      RotateMate set 90
      RotateMate angles 0,180
      RotateMate mode 2560x1440@60 external
      RotateMate sleep on && rsync ...
    """,
    """
    Usage: RotateMate <command> [arguments]

      toggle [target]      Cycle through the angles enabled in Settings
      next   [target]      Rotate 90° clockwise
      set <degrees> [target]   Rotate to 0 / 90 / 180 / 270
      angles [list]        Show or set the cycle, e.g. angles 0,90,270
      status               Show orientation, resolution and position
      json                 Machine-readable output
      mode list [target]   List supported resolutions and refresh rates
      mode <WxH[@Hz]> [target]  Switch resolution, e.g. mode 1920x1080@60
      main <target>        Make the given display the main one
      mirror on|off        Mirror or extend
      layout save|restore  Save or restore the whole arrangement
      sleep on|off|status  Prevent system sleep during long jobs
      sleep autooff <min|off>  Ask after this long whether to keep blocking sleep
      sleep wake on|off    Ask whether to stop blocking after the Mac wakes
      login on|off         Launch at login (no argument to query)
      hotkey [combo]       Show or set the shortcut, e.g. hotkey ctrl+opt+cmd+r
      prefs                Open the settings window
      version              Show version

    Target can be: external (default), internal, a display id, or a name fragment.
    Options:
      --allow-internal     Allow rotating the built-in display (Intel MacBooks only)

    Examples:
      RotateMate set 90
      RotateMate angles 0,180
      RotateMate mode 2560x1440@60 external
      RotateMate sleep on && rsync ...
    """)
}

private func boolText(_ value: Bool) -> String {
    value ? t("开", "on") : t("关", "off")
}

func runCLI(_ arguments: [String]) -> Int32 {
    func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
        return 1
    }

    let allowBuiltin = arguments.contains("--allow-internal")
    let args = arguments.filter { $0 != "--allow-internal" }
    guard let command = args.first else {
        print(helpersText())
        return 0
    }
    let rest = Array(args.dropFirst())

    switch command {
    case "version", "--version", "-v":
        print("\(appName) \(appVersion)")
        return 0

    case "help", "-h", "--help":
        print(helpersText())
        return 0

    case "status", "list":
        let displays = snapshot()
        guard !displays.isEmpty else { return fail(t("没有找到显示器", "No displays found")) }
        for display in displays {
            var line = display.name
            if display.isMain { line += t(" [主屏]", " [main]") }
            if display.isMirrored { line += t(" [镜像]", " [mirrored]") }
            line += " | \(display.orientationText) \(display.rotation)° | \(display.modeSummary) | "
            line += t("位置", "position") + "(\(Int(display.bounds.minX)),\(Int(display.bounds.minY)))"
            line += " | id=\(display.id)"
            print(line)
        }
        let angles = rotationAngles().map { "\($0)" }.joined(separator: "/")
        print(t("轮转角度：\(angles)　热键：\(HotKeySetting.current.displayName)",
                "Cycle: \(angles)  Shortcut: \(HotKeySetting.current.displayName)"))
        print(t("防休眠：\(boolText(SleepGuard.shared.isActive))　开机自启：\(boolText(LoginItem.isEnabled))",
                "Sleep guard: \(boolText(SleepGuard.shared.isActive))  Login item: \(boolText(LoginItem.isEnabled))"))
        return 0

    case "json":
        let displays = snapshot().map { display -> [String: Any] in
            [
                "id": display.id,
                "name": display.name,
                "builtin": display.isBuiltin,
                "main": display.isMain,
                "mirrored": display.isMirrored,
                "rotation": display.rotation,
                "width": display.width,
                "height": display.height,
                "x": Int(display.bounds.minX),
                "y": Int(display.bounds.minY),
                "refresh": display.refreshRate,
                "scale": display.scale
            ]
        }
        let payload: [String: Any] = [
            "version": appVersion,
            "angles": rotationAngles(),
            "hotkey": HotKeySetting.current.displayName,
            "preventSleep": SleepGuard.shared.isActive,
            "loginItem": LoginItem.isEnabled,
            "displays": displays
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            print(text)
            return 0
        }
        return fail("json encoding failed")

    case "toggle":
        guard let display = resolveTarget(rest.first, in: snapshot()) else {
            return fail(t("没有找到显示器", "No display found"))
        }
        let target = nextRotation(after: display.rotation)
        do {
            try rotate(displayID: display.id, to: target, allowBuiltin: allowBuiltin)
            print("\(display.name) → \(target)°")
            return 0
        } catch {
            return fail(error.localizedDescription)
        }

    case "next":
        guard let display = resolveTarget(rest.first, in: snapshot()) else {
            return fail(t("没有找到显示器", "No display found"))
        }
        let target = (display.rotation + 90) % 360
        do {
            try rotate(displayID: display.id, to: target, allowBuiltin: allowBuiltin)
            print("\(display.name) → \(target)°")
            return 0
        } catch {
            return fail(error.localizedDescription)
        }

    case "set":
        guard let raw = rest.first, let degree = Int(raw) else {
            return fail(t("用法：set <0|90|180|270> [目标]", "Usage: set <0|90|180|270> [target]"))
        }
        guard isValidDegree(degree) else { return fail(RotateMateError.invalidDegree(degree).localizedDescription) }
        guard let display = resolveTarget(rest.count > 1 ? rest[1] : nil, in: snapshot()) else {
            return fail(t("没有找到显示器", "No display found"))
        }
        do {
            try rotate(displayID: display.id, to: degree, allowBuiltin: allowBuiltin)
            print("\(display.name) → \(degree)°")
            return 0
        } catch {
            return fail(error.localizedDescription)
        }

    case "angles":
        if rest.isEmpty {
            print(rotationAngles().map { "\($0)" }.joined(separator: ","))
            return 0
        }
        let values = rest[0].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard !values.isEmpty, values.allSatisfy({ isValidDegree($0) }) else {
            return fail(t("角度只能是 0 / 90 / 180 / 270", "Angles must be 0 / 90 / 180 / 270"))
        }
        setRotationAngles(values)
        print(t("轮转角度：", "Cycle: ") + rotationAngles().map { "\($0)" }.joined(separator: "/"))
        return 0

    case "hotkey":
        if rest.isEmpty {
            print(HotKeySetting.current.displayName)
            return 0
        }
        guard let setting = HotKeySetting.parse(rest.joined(separator: " ")) else {
            return fail(t("无法解析这个组合键，示例：ctrl+opt+cmd+r", "Cannot parse the shortcut, e.g. ctrl+opt+cmd+r"))
        }
        setting.save()
        print(t("热键已设为 ", "Shortcut set to ") + setting.displayName + t("（重启应用后生效）", " (restart the app to apply)"))
        return 0

    case "mode":
        guard !rest.isEmpty else {
            return fail(t("用法：mode list | mode <WxH[@Hz]>", "Usage: mode list | mode <WxH[@Hz]>"))
        }
        if rest[0] == "list" {
            guard let display = resolveTarget(rest.count > 1 ? rest[1] : nil, in: snapshot()) else {
                return fail(t("没有找到显示器", "No display found"))
            }
            print("\(display.name) — \(display.modeSummary)")
            for mode in displayModes(for: display.id) {
                print("  " + modeLabel(mode))
            }
            return 0
        }
        guard let display = resolveTarget(rest.count > 1 ? rest[1] : nil, in: snapshot()) else {
            return fail(t("没有找到显示器", "No display found"))
        }
        guard let mode = findMode(rest[0], in: displayModes(for: display.id), rotation: display.rotation) else {
            return fail(RotateMateError.modeUnavailable.localizedDescription)
        }
        do {
            try applyMode(displayID: display.id, mode: mode)
            print("\(display.name) → \(modeLabel(mode))")
            return 0
        } catch {
            return fail(error.localizedDescription)
        }

    case "main":
        guard let selector = rest.first else {
            return fail(t("用法：main <目标>", "Usage: main <target>"))
        }
        guard let display = resolveTarget(selector, in: snapshot()) else {
            return fail(t("没有找到显示器", "No display found"))
        }
        do {
            try setMainDisplay(display.id)
            print(t("\(display.name) 已设为主屏", "\(display.name) is now the main display"))
            return 0
        } catch {
            return fail(error.localizedDescription)
        }

    case "mirror":
        guard let state = rest.first, state == "on" || state == "off" else {
            return fail(t("用法：mirror on|off", "Usage: mirror on|off"))
        }
        let displays = snapshot()
        guard let master = displays.first(where: { $0.isMain }) else {
            return fail(t("没有找到主屏", "No main display"))
        }
        guard let secondary = displays.first(where: { !$0.isMain && !$0.isBuiltin })
                ?? displays.first(where: { !$0.isMain }) else {
            return fail(t("没有可镜像的第二块屏", "No second display to mirror"))
        }
        do {
            try setMirror(state == "on", secondary: secondary.id, master: master.id)
            let verb = state == "on" ? t("开启", "enabled") : t("关闭", "disabled")
            print(t("镜像已\(verb)：\(secondary.name) → \(master.name)", "Mirroring \(verb): \(secondary.name) → \(master.name)"))
            return 0
        } catch {
            return fail(error.localizedDescription)
        }

    case "layout":
        guard let action = rest.first else {
            return fail(t("用法：layout save|restore", "Usage: layout save|restore"))
        }
        switch action {
        case "save":
            saveLayoutPreset()
            print(t("已保存当前布局（\(captureLayout().count) 块屏）",
                    "Saved the current layout (\(captureLayout().count) displays)"))
            return 0
        case "restore":
            do {
                let count = try restoreLayoutPreset(allowBuiltin: allowBuiltin)
                print(t("已恢复布局（\(count) 块屏）", "Restored the layout (\(count) displays)"))
                return 0
            } catch {
                return fail(error.localizedDescription)
            }
        case "status":
            let entries = (try? loadLayoutPreset()) ?? []
            if entries.isEmpty {
                print(t("还没有保存过布局", "No layout saved yet"))
            } else {
                for entry in entries {
                    print("\(entry.name) | \(entry.rotation)° | (\(entry.x),\(entry.y))"
                          + (entry.isMain ? t(" [主屏]", " [main]") : ""))
                }
            }
            return 0
        default:
            return fail(t("用法：layout save|restore|status", "Usage: layout save|restore|status"))
        }

    case "sleep":
        let defaults = UserDefaults.standard
        switch rest.first {
        case "on":
            defaults.set(true, forKey: DefaultsKey.preventSleep)
            SleepGuard.shared.start(tiedToSelf: false)
            print(t("已阻止系统休眠", "System sleep is now blocked"))
            if defaults.bool(forKey: DefaultsKey.sleepAutoOffEnabled) {
                print(t("将在 \(sleepAutoOffMinutes()) 分钟后询问是否继续（需要菜单栏程序在运行）",
                        "Will ask after \(sleepAutoOffMinutes()) minutes (the menu bar app must be running)"))
            }
            return 0
        case "off":
            defaults.set(false, forKey: DefaultsKey.preventSleep)
            SleepGuard.shared.stop()
            print(t("已恢复正常的睡眠策略", "Normal sleep behaviour restored"))
            return 0
        case "autooff":
            let value = rest.dropFirst().first
            if value == nil || value == "status" {
                print(t("定时询问：\(boolText(defaults.bool(forKey: DefaultsKey.sleepAutoOffEnabled)))（\(sleepAutoOffMinutes()) 分钟）",
                        "Timed prompt: \(boolText(defaults.bool(forKey: DefaultsKey.sleepAutoOffEnabled))) (\(sleepAutoOffMinutes()) min)"))
                return 0
            }
            if value == "off" || value == "0" {
                defaults.set(false, forKey: DefaultsKey.sleepAutoOffEnabled)
                print(t("已取消定时询问", "Timed prompt disabled"))
                return 0
            }
            guard let text = value, let minutes = Int(text), minutes > 0 else {
                return fail(t("用法：sleep autooff <分钟|off>", "Usage: sleep autooff <minutes|off>"))
            }
            let clamped = min(max(minutes, 1), 1440)
            defaults.set(true, forKey: DefaultsKey.sleepAutoOffEnabled)
            defaults.set(clamped, forKey: DefaultsKey.sleepAutoOffMinutes)
            print(t("将在阻止休眠 \(clamped) 分钟后询问是否继续",
                    "Will ask after \(clamped) minutes of blocked sleep"))
            return 0
        case "wake":
            let value = rest.dropFirst().first
            switch value {
            case "on", "off":
                let enabled = value == "on"
                defaults.set(enabled, forKey: DefaultsKey.sleepWakePrompt)
                print(enabled
                      ? t("系统从睡眠恢复后会询问是否关闭阻止休眠", "Will ask after the Mac wakes from sleep")
                      : t("系统从睡眠恢复后不再询问", "No prompt after the Mac wakes"))
                return 0
            case "status", nil:
                print(t("醒来询问：\(boolText(defaults.bool(forKey: DefaultsKey.sleepWakePrompt)))",
                        "Wake prompt: \(boolText(defaults.bool(forKey: DefaultsKey.sleepWakePrompt)))"))
                return 0
            default:
                return fail(t("用法：sleep wake on|off", "Usage: sleep wake on|off"))
            }
        case "status", .none:
            let autoOff = defaults.bool(forKey: DefaultsKey.sleepAutoOffEnabled)
                ? t("开（\(sleepAutoOffMinutes()) 分钟）", "on (\(sleepAutoOffMinutes()) min)")
                : boolText(false)
            let wake = boolText(defaults.bool(forKey: DefaultsKey.sleepWakePrompt))
            print(t("防休眠：\(boolText(SleepGuard.shared.isActive))　定时询问：\(autoOff)　醒来询问：\(wake)",
                    "Sleep guard: \(boolText(SleepGuard.shared.isActive))  Timed prompt: \(autoOff)  Wake prompt: \(wake)"))
            return 0
        default:
            return fail(t("用法：sleep on|off|autooff|wake|status",
                          "Usage: sleep on|off|autooff|wake|status"))
        }

    case "login":
        switch rest.first {
        case "on":
            let ok = LoginItem.set(true)
            print(ok ? t("已开启开机自动运行", "Launch at login enabled")
                     : t("系统拒绝了这次操作，请到“系统设置 → 通用 → 登录项”里手动添加",
                         "macOS refused; add it manually in System Settings → General → Login Items"))
            return ok ? 0 : 1
        case "off":
            let ok = LoginItem.set(false)
            print(ok ? t("已关闭开机自动运行", "Launch at login disabled") : t("关闭失败", "Failed to disable"))
            return ok ? 0 : 1
        case "status", .none:
            print(t("开机自动运行：\(boolText(LoginItem.isEnabled))",
                    "Launch at login: \(boolText(LoginItem.isEnabled))"))
            return 0
        default:
            return fail(t("用法：login on|off", "Usage: login on|off"))
        }

    default:
        return fail(t("未知命令：\(command)\n\n", "Unknown command: \(command)\n\n") + helpersText())
    }
}

// MARK: - 设置窗口

final class HotKeyRecorderButton: NSButton {
    var onCapture: ((HotKeySetting) -> Void)?
    private var isRecording = false
    private var normalTitle = ""

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if !isRecording { beginRecording() }
        super.mouseDown(with: event)
    }

    func beginRecording() {
        isRecording = true
        normalTitle = title
        title = t("按下组合键…", "Press keys…")
        window?.makeFirstResponder(self)
    }

    private func finish() {
        guard isRecording else { return }
        isRecording = false
        title = normalTitle
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == UInt16(kVK_Escape) {
            finish()
            return
        }
        let modifiers = carbonModifiers(from: event.modifierFlags)
        // 只按修饰键时不接收，避免录到空组合
        guard modifiers != 0 else {
            NSSound.beep()
            return
        }
        let setting = HotKeySetting(keyCode: Int(event.keyCode), modifiers: modifiers)
        finish()
        onCapture?(setting)
    }

    override func resignFirstResponder() -> Bool {
        finish()
        return super.resignFirstResponder()
    }
}

final class SettingsWindowController: NSWindowController {
    static var shared: SettingsWindowController?

    var onChange: (() -> Void)?

    private var targetPopup: NSPopUpButton!
    private var modePopup: NSPopUpButton!
    private var angleBoxes: [Int: NSButton] = [:]
    private var recorder: HotKeyRecorderButton!
    private var loginBox: NSButton!
    private var sleepBox: NSButton!
    private var displayAwakeBox: NSButton!
    private var autoOffBox: NSButton!
    private var autoOffField: NSTextField!
    private var wakeBox: NSButton!
    private var statusLabel: NSTextField!

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 680),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = t("\(appName) 设置", "\(appName) Settings")
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
        buildUI()
        reload()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.reload() }
    }

    // MARK: 构建界面

    private func label(_ text: String, size: CGFloat = 13, bold: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        return field
    }

    private func row(_ title: String, _ control: NSView, hint: String? = nil) -> NSView {
        let caption = label(title)
        caption.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        caption.widthAnchor.constraint(equalToConstant: 116).isActive = true

        let line = NSStackView(views: [caption, control])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = 10

        guard let hint else { return line }
        let hintLabel = label(hint, size: 11)
        hintLabel.textColor = .secondaryLabelColor
        let column = NSStackView(views: [line, hintLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 3
        return column
    }

    private func section(_ title: String, rows: [NSView]) -> NSView {
        let header = label(title, size: 12, bold: true)
        header.textColor = .secondaryLabelColor

        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 10
        box.contentViewMargins = NSSize(width: 14, height: 12)

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        box.contentView = container

        let column = NSStackView(views: [header, box])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        // 盒子跟着整列走，避免只有一行控件的分组缩成小方块
        box.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    private func buildUI() {
        guard let window else { return }

        targetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        targetPopup.target = self
        targetPopup.action = #selector(targetChanged)
        targetPopup.widthAnchor.constraint(equalToConstant: 300).isActive = true

        let angleStack = NSStackView()
        angleStack.orientation = .horizontal
        angleStack.spacing = 14
        for degree in [0, 90, 180, 270] {
            let box = NSButton(checkboxWithTitle: "\(degree)°",
                               target: self, action: #selector(anglesChanged))
            box.tag = degree
            angleBoxes[degree] = box
            angleStack.addArrangedSubview(box)
        }

        recorder = HotKeyRecorderButton(title: HotKeySetting.current.displayName,
                                        target: nil, action: nil)
        recorder.bezelStyle = .rounded
        recorder.widthAnchor.constraint(equalToConstant: 170).isActive = true
        recorder.onCapture = { [weak self] setting in
            setting.save()
            self?.recorder.title = setting.displayName
            self?.onChange?()
            self?.flashStatus(t("热键已更新：", "Shortcut updated: ") + setting.displayName)
        }

        loginBox = NSButton(checkboxWithTitle: t("登录时自动启动", "Launch at login"),
                            target: self, action: #selector(loginChanged))
        sleepBox = NSButton(checkboxWithTitle: t("阻止系统自动睡眠", "Prevent system sleep"),
                            target: self, action: #selector(sleepChanged))
        displayAwakeBox = NSButton(checkboxWithTitle: t("同时保持屏幕常亮", "Also keep the display awake"),
                                   target: self, action: #selector(displayAwakeChanged))

        autoOffBox = NSButton(checkboxWithTitle: t("到达设定时长后询问", "Ask after a set duration"),
                              target: self, action: #selector(autoOffChanged))
        autoOffField = NSTextField(string: "\(sleepAutoOffMinutes())")
        autoOffField.alignment = .right
        autoOffField.widthAnchor.constraint(equalToConstant: 56).isActive = true
        autoOffField.target = self
        autoOffField.action = #selector(autoOffMinutesChanged)
        let minutesLabel = label(t("分钟", "min"))

        let autoOffRow = NSStackView(views: [autoOffBox, autoOffField, minutesLabel])
        autoOffRow.orientation = .horizontal
        autoOffRow.alignment = .firstBaseline
        autoOffRow.spacing = 8

        let autoOffHint = label(t("到点弹出询问窗口，10 秒内不作选择则继续阻止休眠",
                                  "A prompt appears at that point; with no choice within 10 seconds the guard keeps running"),
                                size: 11)
        autoOffHint.textColor = .secondaryLabelColor

        let autoOffColumn = NSStackView(views: [autoOffRow, autoOffHint])
        autoOffColumn.orientation = .vertical
        autoOffColumn.alignment = .leading
        autoOffColumn.spacing = 3

        wakeBox = NSButton(checkboxWithTitle: t("从睡眠恢复后询问是否关闭", "Ask after the Mac wakes from sleep"),
                           target: self, action: #selector(wakePromptChanged))

        modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        modePopup.widthAnchor.constraint(equalToConstant: 210).isActive = true

        let applyModeButton = NSButton(title: t("应用分辨率", "Apply resolution"),
                                       target: self, action: #selector(applyModeTapped))
        applyModeButton.bezelStyle = .rounded

        let mainButton = NSButton(title: t("设为主屏幕", "Make main display"),
                                  target: self, action: #selector(makeMainTapped))
        mainButton.bezelStyle = .rounded

        let mirrorButton = NSButton(title: t("镜像 / 扩展", "Mirror / extend"),
                                    target: self, action: #selector(mirrorTapped))
        mirrorButton.bezelStyle = .rounded

        let saveButton = NSButton(title: t("保存当前布局", "Save layout"),
                                  target: self, action: #selector(saveLayoutTapped))
        saveButton.bezelStyle = .rounded

        let restoreButton = NSButton(title: t("恢复布局", "Restore layout"),
                                     target: self, action: #selector(restoreLayoutTapped))
        restoreButton.bezelStyle = .rounded

        for button in [applyModeButton, mainButton, mirrorButton, saveButton, restoreButton] {
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        statusLabel = label("", size: 11)
        statusLabel.textColor = .secondaryLabelColor

        let angleCaption = label(t("轮转角度", "Cycle angles"))
        angleCaption.widthAnchor.constraint(equalToConstant: 116).isActive = true
        let angleRow = NSStackView(views: [angleCaption, angleStack])
        angleRow.orientation = .horizontal
        angleRow.alignment = .centerY
        angleRow.spacing = 10

        let modeStack = NSStackView(views: [modePopup, applyModeButton])
        modeStack.orientation = .horizontal
        modeStack.spacing = 8

        let buttonRow = NSStackView(views: [mainButton, mirrorButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 10

        let layoutRow = NSStackView(views: [saveButton, restoreButton])
        layoutRow.orientation = .horizontal
        layoutRow.spacing = 10

        let aboutLink = NSButton(title: t("项目主页", "Project page"), target: self, action: #selector(openRepo))
        aboutLink.bezelStyle = .inline
        aboutLink.isBordered = false

        let aboutRow = NSStackView(views: [label("\(appName) \(appVersion)", size: 11), aboutLink])
        aboutRow.orientation = .horizontal
        aboutRow.spacing = 12

        let stack = NSStackView(views: [
            section(t("旋转", "Rotation"), rows: [
                row(t("目标显示器", "Target display"), targetPopup),
                angleRow,
                row(t("全局热键", "Global shortcut"), recorder,
                    hint: t("点击后按下新的组合键，按 Esc 取消", "Click, then press the new shortcut; Esc to cancel")),
                statusLabel
            ]),
            section(t("启动与电源", "Startup & power"), rows: [
                loginBox,
                sleepBox,
                displayAwakeBox,
                autoOffColumn,
                wakeBox
            ]),
            section(t("显示器", "Displays"), rows: [
                row(t("分辨率", "Resolution"), modeStack),
                buttonRow,
                layoutRow
            ]),
            aboutRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false

        for box in stack.arrangedSubviews {
            box.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true
        }

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
        window.contentView = content
        let fitting = content.fittingSize
        window.setContentSize(NSSize(width: 540, height: fitting.height))
        window.center()
    }

    // MARK: 状态同步

    func reload() {
        guard targetPopup != nil else { return }
        let displays = snapshot()

        targetPopup.removeAllItems()
        for display in displays {
            var title = "\(display.name) · \(display.rotation)°"
            if display.isMain { title += t("（主屏）", " (main)") }
            targetPopup.addItem(withTitle: title)
            targetPopup.lastItem?.representedObject = Int(display.id)
        }
        if let current = targetedDisplay(),
           let index = displays.firstIndex(where: { $0.id == current.id }) {
            targetPopup.selectItem(at: index)
        }

        let angles = rotationAngles()
        for (degree, box) in angleBoxes {
            box.state = angles.contains(degree) ? .on : .off
        }
        recorder.title = HotKeySetting.current.displayName
        loginBox.state = LoginItem.isEnabled ? .on : .off
        sleepBox.state = UserDefaults.standard.bool(forKey: DefaultsKey.preventSleep) ? .on : .off
        displayAwakeBox.state = UserDefaults.standard.bool(forKey: DefaultsKey.keepDisplayAwake) ? .on : .off
        displayAwakeBox.isEnabled = sleepBox.state == .on
        autoOffBox.state = UserDefaults.standard.bool(forKey: DefaultsKey.sleepAutoOffEnabled) ? .on : .off
        autoOffField.stringValue = "\(sleepAutoOffMinutes())"
        autoOffField.isEnabled = autoOffBox.state == .on
        wakeBox.state = UserDefaults.standard.bool(forKey: DefaultsKey.sleepWakePrompt) ? .on : .off

        reloadModes()
    }

    private func reloadModes() {
        guard modePopup != nil, let display = targetedDisplay() else { return }
        modePopup.removeAllItems()
        let modes = displayModes(for: display.id)
        for mode in modes {
            modePopup.addItem(withTitle: modeLabel(mode))
            modePopup.lastItem?.representedObject = ModeBox(mode)
            modePopup.lastItem?.toolTip = modeDetail(mode)
        }
        if let current = display.mode,
           let index = modes.firstIndex(where: {
               $0.width == current.width && $0.height == current.height &&
               $0.pixelWidth == current.pixelWidth &&
               Int($0.refreshRate.rounded()) == Int(current.refreshRate.rounded())
           }) {
            modePopup.selectItem(at: index)
        }
    }

    private func flashStatus(_ text: String) {
        statusLabel.stringValue = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.statusLabel.stringValue == text { self?.statusLabel.stringValue = "" }
        }
    }

    private func report(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = t("操作失败", "Action failed")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: 动作

    @objc private func targetChanged() {
        guard let value = targetPopup.selectedItem?.representedObject as? Int else { return }
        UserDefaults.standard.set(String(value), forKey: DefaultsKey.targetDisplay)
        reloadModes()
        onChange?()
    }

    @objc private func anglesChanged() {
        let values = angleBoxes.filter { $0.value.state == .on }.map { $0.key }
        guard !values.isEmpty else {
            // 不允许一个都不选，回退到上一次的状态
            NSSound.beep()
            reload()
            return
        }
        setRotationAngles(values)
        onChange?()
        flashStatus(t("轮转角度：", "Cycle: ") + rotationAngles().map { "\($0)" }.joined(separator: "/"))
    }

    @objc private func loginChanged() {
        let enabled = loginBox.state == .on
        if !LoginItem.set(enabled) {
            loginBox.state = enabled ? .off : .on
            flashStatus(t("系统拒绝了这次修改，请到系统设置里调整登录项",
                          "macOS refused; adjust it in System Settings → Login Items"))
        } else if enabled && LoginItem.requiresApproval {
            flashStatus(t("已注册，但还需要在系统设置里允许", "Registered, but macOS still needs your approval"))
        }
        onChange?()
    }

    @objc private func sleepChanged() {
        let enabled = sleepBox.state == .on
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.preventSleep)
        SleepGuard.shared.syncWithSettings()
        SleepWatchdog.shared.schedule()
        displayAwakeBox.isEnabled = enabled
        flashStatus(enabled ? t("防休眠已开启", "Sleep guard on") : t("防休眠已关闭", "Sleep guard off"))
        onChange?()
    }

    @objc private func autoOffChanged() {
        let enabled = autoOffBox.state == .on
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.sleepAutoOffEnabled)
        autoOffField.isEnabled = enabled
        if enabled { commitAutoOffMinutes() }
        SleepWatchdog.shared.schedule()
        flashStatus(enabled
                    ? t("将在 \(sleepAutoOffMinutes()) 分钟后询问是否继续",
                        "Will ask whether to keep the guard on after \(sleepAutoOffMinutes()) minutes")
                    : t("已取消定时询问", "Timed prompt disabled"))
        onChange?()
    }

    @objc private func autoOffMinutesChanged() {
        commitAutoOffMinutes()
        SleepWatchdog.shared.schedule()
        flashStatus(t("询问间隔：\(sleepAutoOffMinutes()) 分钟",
                      "Asking every \(sleepAutoOffMinutes()) minutes"))
    }

    private func commitAutoOffMinutes() {
        let raw = autoOffField.stringValue.trimmingCharacters(in: .whitespaces)
        let value = min(max(Int(raw) ?? defaultAutoOffMinutes, 1), 1440)
        UserDefaults.standard.set(value, forKey: DefaultsKey.sleepAutoOffMinutes)
        if autoOffField.stringValue != "\(value)" {
            autoOffField.stringValue = "\(value)"
        }
    }

    @objc private func wakePromptChanged() {
        UserDefaults.standard.set(wakeBox.state == .on, forKey: DefaultsKey.sleepWakePrompt)
        flashStatus(wakeBox.state == .on
                    ? t("从睡眠恢复后会询问是否关闭", "Will ask after the Mac wakes")
                    : t("从睡眠恢复后不再询问", "No prompt after wake"))
    }

    @objc private func displayAwakeChanged() {
        let enabled = displayAwakeBox.state == .on
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.keepDisplayAwake)
        if UserDefaults.standard.bool(forKey: DefaultsKey.preventSleep) {
            SleepGuard.shared.stop()
            SleepGuard.shared.start()
        }
        onChange?()
    }

    @objc private func applyModeTapped() {
        guard let box = modePopup.selectedItem?.representedObject as? ModeBox,
              let display = targetedDisplay() else { return }
        let mode = box.mode
        do {
            try applyMode(displayID: display.id, mode: mode)
            flashStatus(t("已切换分辨率", "Resolution changed"))
            onChange?()
            reload()
        } catch {
            report(error)
        }
    }

    @objc private func makeMainTapped() {
        guard let display = targetedDisplay() else { return }
        do {
            try setMainDisplay(display.id)
            flashStatus(t("已设为主屏幕", "Main display changed"))
            onChange?()
            reload()
        } catch {
            report(error)
        }
    }

    @objc private func mirrorTapped() {
        let displays = snapshot()
        guard let master = displays.first(where: { $0.isMain }),
              let secondary = displays.first(where: { !$0.isMain && !$0.isBuiltin })
                ?? displays.first(where: { !$0.isMain }) else {
            flashStatus(t("需要两块屏幕才能镜像", "Mirroring needs two displays"))
            return
        }
        do {
            try setMirror(!secondary.isMirrored, secondary: secondary.id, master: master.id)
            flashStatus(secondary.isMirrored ? t("已切换为扩展", "Switched to extend")
                                             : t("已切换为镜像", "Switched to mirror"))
            onChange?()
            reload()
        } catch {
            report(error)
        }
    }

    @objc private func saveLayoutTapped() {
        saveLayoutPreset()
        flashStatus(t("已保存 \(captureLayout().count) 块屏的布局",
                      "Saved the layout of \(captureLayout().count) displays"))
    }

    @objc private func restoreLayoutTapped() {
        do {
            let count = try restoreLayoutPreset()
            flashStatus(t("已恢复 \(count) 块屏", "Restored \(count) displays"))
            reload()
            onChange?()
        } catch {
            report(error)
        }
    }

    @objc private func openRepo() {
        if let url = URL(string: repositoryURL) {
            NSWorkspace.shared.open(url)
        }
    }

    func show() {
        reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - 菜单栏

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate!

    private var statusItem: NSStatusItem!
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var hotKeyStatus: OSStatus = -1
    private var didWarnAboutHotKey = false
    private let workQueue = DispatchQueue(label: "\(appBundleID).work")
    private var busy = false
    var openSettingsOnLaunch = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)

        migratePreferences()
        migrateLegacyLoginItem()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = menuBarIcon()
        statusItem.button?.imagePosition = .imageOnly

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        installHotKey()
        refreshIcon()
        SleepGuard.shared.syncWithSettings()
        SleepWatchdog.shared.activate()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshIcon()
        }

        // CLI 进程开关防休眠时，这边跟着换图标、刷新设置窗口
        DistributedNotificationCenter.default().addObserver(
            forName: SleepGuard.stateChangedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshIcon()
            SettingsWindowController.shared?.reload()
        }

        if openSettingsOnLaunch {
            DispatchQueue.main.async { self.showSettings() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SleepWatchdog.shared.deactivate()
        SleepGuard.shared.stop()
    }

    // MARK: 迁移

    /// 老版本以 bundle id com.local.DisplayRotate 存偏好，这里搬一次
    private func migratePreferences() {
        guard UserDefaults.standard.object(forKey: DefaultsKey.hotKeyCode) == nil,
              let legacy = UserDefaults(suiteName: legacyBundleID) else { return }
        for key in [DefaultsKey.hotKeyCode, DefaultsKey.hotKeyModifiers, DefaultsKey.targetDisplay] {
            if let value = legacy.object(forKey: key) {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
    }

    /// 老版本的 LaunchAgent 指向旧二进制，删掉并沿用用户原来的选择
    private func migrateLegacyLoginItem() {
        let manager = FileManager.default
        guard manager.fileExists(atPath: LoginItem.legacyAgentPath) else { return }
        try? manager.removeItem(atPath: LoginItem.legacyAgentPath)
        if !LoginItem.isEnabled { LoginItem.set(true) }
    }

    // MARK: 图标

    private func menuBarIcon() -> NSImage? {
        if let image = statusBarImage(sleepGuardActive: SleepGuard.shared.isActive) {
            return image
        }
        statusItem?.button?.title = "⟳"
        return nil
    }

    private func refreshIcon() {
        statusItem.button?.image = menuBarIcon()
        guard let display = targetedDisplay() else { return }
        var tip = "\(display.name) · \(display.orientationText) \(display.rotation)° · \(display.modeSummary)"
        if SleepGuard.shared.isActive {
            tip += t(" · 防休眠中", " · sleep blocked")
        }
        statusItem.button?.toolTip = tip
    }

    // MARK: 菜单

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let displays = snapshot()
        let current = targetedDisplay()
        let hotKey = HotKeySetting.current

        if let current {
            let header = NSMenuItem(title: "\(current.name) · \(current.orientationText) \(current.rotation)°",
                                    action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            if current.isBuiltin {
                let hint = NSMenuItem(title: t("内置屏不支持旋转", "Built-in display can't be rotated"),
                                      action: nil, keyEquivalent: "")
                hint.isEnabled = false
                menu.addItem(hint)
            }
            menu.addItem(.separator())
        }

        let canRotate = (current?.isBuiltin ?? true) == false
        for degree in [0, 90, 180, 270] {
            let item = NSMenuItem(title: orientationName(degree),
                                  action: #selector(menuSetDegree(_:)), keyEquivalent: "")
            item.tag = degree
            item.target = self
            item.state = (current?.rotation == degree) ? .on : .off
            item.isEnabled = canRotate
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let cycleLabel = rotationAngles().map { "\($0)°" }.joined(separator: " → ")
        let toggleItem = NSMenuItem(title: t("切换（\(cycleLabel)）", "Cycle (\(cycleLabel))"),
                                    action: #selector(menuToggle), keyEquivalent: "")
        toggleItem.target = self
        toggleItem.isEnabled = canRotate
        if canRotate { toggleItem.attributedTitle = shortcutTitle(toggleItem.title, hotKey.displayName) }
        menu.addItem(toggleItem)

        let sleepItem = NSMenuItem(title: t("阻止系统睡眠", "Prevent system sleep"),
                                   action: #selector(menuToggleSleep), keyEquivalent: "")
        sleepItem.target = self
        sleepItem.state = SleepGuard.shared.isActive ? .on : .off
        menu.addItem(sleepItem)

        menu.addItem(.separator())

        let targetItem = NSMenuItem(title: t("目标显示器", "Target display"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for display in displays {
            let label = "\(display.name)　\(display.width)×\(display.height)"
            let item = NSMenuItem(title: label, action: #selector(menuSelectDisplay(_:)), keyEquivalent: "")
            item.tag = Int(display.id)
            item.target = self
            item.state = (current?.id == display.id) ? .on : .off
            submenu.addItem(item)
        }
        targetItem.submenu = submenu
        menu.addItem(targetItem)

        let mainItem = NSMenuItem(title: t("设为主屏幕", "Make main display"), action: nil, keyEquivalent: "")
        let mainSubmenu = NSMenu()
        for display in displays where !display.isMirrored {
            let item = NSMenuItem(title: display.name, action: #selector(menuSetMain(_:)), keyEquivalent: "")
            item.tag = Int(display.id)
            item.target = self
            item.state = display.isMain ? .on : .off
            mainSubmenu.addItem(item)
        }
        mainItem.submenu = mainSubmenu
        menu.addItem(mainItem)

        let mirrorItem = NSMenuItem(title: t("镜像 / 扩展", "Mirror / extend"),
                                    action: #selector(menuToggleMirror), keyEquivalent: "")
        mirrorItem.target = self
        mirrorItem.isEnabled = displays.count > 1
        if let secondary = displays.first(where: { !$0.isMain && !$0.isBuiltin })
            ?? displays.first(where: { !$0.isMain }) {
            mirrorItem.state = secondary.isMirrored ? .on : .off
        }
        menu.addItem(mirrorItem)

        let modeItem = NSMenuItem(title: t("分辨率", "Resolution"), action: nil, keyEquivalent: "")
        let modeSubmenu = NSMenu()
        if let current {
            for mode in displayModes(for: current.id).prefix(20) {
                let item = NSMenuItem(title: modeLabel(mode), action: #selector(menuSetMode(_:)), keyEquivalent: "")
                item.toolTip = modeDetail(mode)
                item.representedObject = ModeBox(mode)
                item.target = self
                if let now = current.mode, now.width == mode.width, now.height == mode.height,
                   now.pixelWidth == mode.pixelWidth,
                   Int(now.refreshRate.rounded()) == Int(mode.refreshRate.rounded()) {
                    item.state = .on
                }
                modeSubmenu.addItem(item)
            }
        }
        modeItem.submenu = modeSubmenu
        menu.addItem(modeItem)

        let layoutItem = NSMenuItem(title: t("布局", "Layout"), action: nil, keyEquivalent: "")
        let layoutSubmenu = NSMenu()
        let saveItem = NSMenuItem(title: t("保存当前布局", "Save current layout"),
                                  action: #selector(menuSaveLayout), keyEquivalent: "")
        saveItem.target = self
        layoutSubmenu.addItem(saveItem)
        let restoreItem = NSMenuItem(title: t("恢复布局", "Restore layout"),
                                     action: #selector(menuRestoreLayout), keyEquivalent: "")
        restoreItem.target = self
        layoutSubmenu.addItem(restoreItem)
        layoutItem.submenu = layoutSubmenu
        menu.addItem(layoutItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: t("设置…", "Settings…"),
                                      action: #selector(menuSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: t("关于 \(appName) \(appVersion)", "About \(appName) \(appVersion)"),
                                   action: #selector(menuAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: t("退出", "Quit"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func orientationName(_ degree: Int) -> String {
        switch degree {
        case 0:   return t("横向　0°", "Landscape　0°")
        case 90:  return t("竖屏（左转）　90°", "Portrait left　90°")
        case 180: return t("倒置　180°", "Upside down　180°")
        default:  return t("竖屏（右转）　270°", "Portrait right　270°")
        }
    }

    private func shortcutTitle(_ title: String, _ shortcut: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: title)
        let suffix = NSMutableAttributedString(string: "    " + shortcut)
        suffix.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor,
                            range: NSRange(location: 0, length: suffix.length))
        text.append(suffix)
        return text
    }

    // MARK: 动作

    @objc private func menuSetDegree(_ sender: NSMenuItem) {
        apply(degree: sender.tag)
    }

    @objc private func menuToggle() {
        guard let current = targetedDisplay() else { return }
        apply(degree: nextRotation(after: current.rotation))
    }

    @objc private func menuSelectDisplay(_ sender: NSMenuItem) {
        UserDefaults.standard.set(String(sender.tag), forKey: DefaultsKey.targetDisplay)
        refreshIcon()
        SettingsWindowController.shared?.reload()
    }

    @objc private func menuSetMain(_ sender: NSMenuItem) {
        run { try setMainDisplay(CGDirectDisplayID(sender.tag)) }
    }

    @objc private func menuToggleMirror() {
        let displays = snapshot()
        guard let master = displays.first(where: { $0.isMain }),
              let secondary = displays.first(where: { !$0.isMain && !$0.isBuiltin })
                ?? displays.first(where: { !$0.isMain }) else { return }
        run { try setMirror(!secondary.isMirrored, secondary: secondary.id, master: master.id) }
    }

    @objc private func menuSetMode(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? ModeBox,
              let current = targetedDisplay() else { return }
        let mode = box.mode
        run { try applyMode(displayID: current.id, mode: mode) }
    }

    @objc private func menuSaveLayout() {
        saveLayoutPreset()
    }

    @objc private func menuRestoreLayout() {
        run { _ = try restoreLayoutPreset() }
    }

    @objc private func menuToggleSleep() {
        let defaults = UserDefaults.standard
        let next = !defaults.bool(forKey: DefaultsKey.preventSleep)
        defaults.set(next, forKey: DefaultsKey.preventSleep)
        SleepGuard.shared.syncWithSettings()
        refreshIcon()
        SettingsWindowController.shared?.reload()
    }

    @objc private func menuSettings() {
        showSettings()
    }

    @objc private func menuAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: appName,
            .applicationVersion: appVersion,
            .credits: NSAttributedString(
                string: t("旋转屏幕、切换分辨率、管理多屏排列\n\(repositoryURL)",
                          "Rotate, resize and arrange your displays\n\(repositoryURL)"),
                attributes: [.font: NSFont.systemFont(ofSize: 11)]
            )
        ])
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    func showSettings() {
        if SettingsWindowController.shared == nil {
            let controller = SettingsWindowController()
            controller.onChange = { [weak self] in
                self?.installHotKey()
                self?.refreshIcon()
            }
            SettingsWindowController.shared = controller
        }
        SettingsWindowController.shared?.show()
    }

    /// 统一的“后台执行 + 失败弹窗”包装
    private func run(_ work: @escaping () throws -> Void) {
        guard !busy else { return }
        busy = true
        workQueue.async { [weak self] in
            defer { DispatchQueue.main.async { self?.busy = false } }
            do {
                try work()
            } catch {
                self?.presentError(error)
                return
            }
            DispatchQueue.main.async {
                self?.refreshIcon()
                SettingsWindowController.shared?.reload()
            }
        }
    }

    func apply(degree: Int) {
        guard let display = targetedDisplay() else { return }
        run { try rotate(displayID: display.id, to: degree) }
    }

    private func presentError(_ error: Error) {
        DispatchQueue.main.async {
            NSSound.beep()
            let alert = NSAlert()
            alert.messageText = t("操作失败", "Action failed")
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    // MARK: 全局热键

    func handleHotKey() {
        guard let current = targetedDisplay() else { return }
        apply(degree: nextRotation(after: current.rotation))
    }

    func installHotKey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if hotKeyHandler == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                          eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
                DispatchQueue.main.async { AppDelegate.shared?.handleHotKey() }
                return noErr
            }, 1, &eventType, nil, &hotKeyHandler)
        }

        let setting = HotKeySetting.current
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x524D4154), id: 1)  // 'RMAT'
        hotKeyStatus = RegisterEventHotKey(UInt32(setting.keyCode), UInt32(setting.modifiers),
                                           hotKeyID, GetApplicationEventTarget(), 0, &ref)
        hotKeyRef = ref

        // 组合键被别的程序占用时提示一次，不阻断使用
        if hotKeyStatus != 0 && !didWarnAboutHotKey {
            didWarnAboutHotKey = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                let alert = NSAlert()
                alert.messageText = t("快捷键 \(setting.displayName) 被占用", "Shortcut \(setting.displayName) is taken")
                alert.informativeText = t("菜单栏功能不受影响，可以在设置里换一个组合键。",
                                          "The menu still works. Pick another shortcut in Settings.")
                alert.alertStyle = .informational
                alert.runModal()
                self?.statusItem.button?.toolTip = t("显示器管理（快捷键不可用）", "\(appName) (shortcut unavailable)")
            }
        }
    }

    // MARK: 自检（CI 与本地测试用）

    func selfTestReport() -> String {
        var lines: [String] = []
        lines.append("statusItem: \(statusItem != nil ? "ok" : "failed")")
        lines.append("icon: \(statusItem?.button?.image != nil ? "symbol" : "text")")
        lines.append("hotkey: \(hotKeyStatus == 0 ? "registered \(HotKeySetting.current.displayName)" : "failed(\(hotKeyStatus))")")
        lines.append("angles: \(rotationAngles().map { "\($0)" }.joined(separator: "/"))")
        lines.append("sleepGuard: \(SleepGuard.shared.isActive ? "active" : "idle")")
        let autoOff = UserDefaults.standard.bool(forKey: DefaultsKey.sleepAutoOffEnabled)
            ? "\(sleepAutoOffMinutes())min" : "off"
        let wakePrompt = UserDefaults.standard.bool(forKey: DefaultsKey.sleepWakePrompt) ? "on" : "off"
        lines.append("sleepPrompt: autoOff=\(autoOff) wake=\(wakePrompt)")
        lines.append("loginItem: \(LoginItem.isEnabled ? "enabled" : "disabled")")
        if let menu = statusItem?.menu {
            menuNeedsUpdate(menu)
            let titles = menu.items.map { $0.isSeparatorItem ? "---" : $0.title }
            lines.append("menu: " + titles.joined(separator: " / "))
        }
        let settings = SettingsWindowController()
        settings.reload()
        if let window = settings.window {
            window.layoutIfNeeded()
            window.contentView?.layoutSubtreeIfNeeded()
            lines.append("settingsWindow: built \(Int(window.frame.width))x\(Int(window.frame.height)), "
                         + "subviews=\(window.contentView?.subviews.count ?? 0)")
        } else {
            lines.append("settingsWindow: failed")
        }
        lines.append("displays: " + snapshot().map { "\($0.name)[\($0.rotation)°,\($0.modeSummary)]" }.joined(separator: ", "))
        return lines.joined(separator: "\n")
    }
}

// MARK: - 入口

let rawArguments = CommandLine.arguments
// 以 `swift file.swift` 解释运行时，用户参数在 "--" 之后
var userArguments: [String]
if let separator = rawArguments.firstIndex(of: "--") {
    userArguments = Array(rawArguments[(separator + 1)...])
} else {
    userArguments = Array(rawArguments.dropFirst())
}
// 先把 --lang 摘出来，避免被下面的系统参数过滤规则吃掉
if let index = userArguments.firstIndex(of: "--lang"), index + 1 < userArguments.count {
    languageOverride = userArguments[index + 1]
    userArguments.removeSubrange(index...(index + 1))
}

// Finder、launchd 以及 NSUserDefaults 会塞入 -psn_、-NSxxx、-AppleLanguages 之类的系统参数，
// 这类以 "-" 开头且不是我们认识的命令，一律当作"没有参数"，直接进菜单栏模式。
let knownCommands: Set<String> = [
    "toggle", "next", "set", "angles", "status", "list", "json", "login",
    "mode", "main", "mirror", "layout", "sleep", "hotkey", "prefs", "render-ui", "menu-dump", "render-icon",
    "render-prompt", "prompt-test",
    "version", "--version", "-v", "help", "-h", "--help", "selftest"
]

if let first = userArguments.first,
   first.hasPrefix("-"),
   !knownCommands.contains(first) {
    userArguments = []
}

if let first = userArguments.first, first == "selftest" {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    AppDelegate.shared = delegate
    app.delegate = delegate
    delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    print(delegate.selfTestReport())
    exit(0)
}

// 开发/文档用：把设置窗口离屏渲染成 PNG，不依赖屏幕录制权限
if let first = userArguments.first, first == "render-ui" {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let path = userArguments.count > 1 ? userArguments[1] : "/tmp/rotatemate-settings.png"
    let controller = SettingsWindowController()
    guard let window = controller.window, let view = window.contentView else {
        FileHandle.standardError.write("cannot build settings window\n".data(using: .utf8)!)
        exit(1)
    }
    window.layoutIfNeeded()
    view.layoutSubtreeIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(2) }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { exit(3) }
    try? data.write(to: URL(fileURLWithPath: path))
    print("rendered \(Int(view.bounds.width))x\(Int(view.bounds.height)) -> \(path)")
    exit(0)
}

// 开发/文档用：把询问窗口离屏渲染成 PNG（--kind wake 渲染醒来询问）
if let first = userArguments.first, first == "render-prompt" {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let path = userArguments.count > 1 && !userArguments[1].hasPrefix("--")
        ? userArguments[1] : "/tmp/rotatemate-prompt.png"
    var kind = SleepPromptKind.autoOff
    if let idx = userArguments.firstIndex(of: "--kind"), idx + 1 < userArguments.count,
       userArguments[idx + 1] == "wake" {
        kind = .wake
    }
    let detail = kind == .autoOff
        ? t("阻止休眠已运行 \(defaultAutoOffMinutes) 分钟。关闭后恢复系统原有的睡眠策略；不作选择则继续阻止休眠。",
            "The sleep guard has been running for \(defaultAutoOffMinutes) minutes. Stopping it restores the normal sleep policy; doing nothing keeps it running.")
        : t("系统已从睡眠中恢复，阻止休眠仍在运行。关闭后恢复系统原有的睡眠策略。",
            "The Mac has woken up and the sleep guard is still running. Stopping it restores the normal sleep policy.")
    let controller = SleepPromptController(kind: kind, detail: detail) { _ in }
    guard let window = controller.window, let view = window.contentView else {
        FileHandle.standardError.write("cannot build prompt window\n".data(using: .utf8)!)
        exit(1)
    }
    window.layoutIfNeeded()
    view.layoutSubtreeIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(2) }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { exit(3) }
    try? data.write(to: URL(fileURLWithPath: path))
    print("rendered \(Int(view.bounds.width))x\(Int(view.bounds.height)) -> \(path)")
    exit(0)
}

// 开发用：真实弹出询问窗口并自动作答，验证倒计时与回调
//   prompt-test autooff|wake [--answer keep|disable]
if let first = userArguments.first, first == "prompt-test" {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let kind: SleepPromptKind = (userArguments.count > 1 && userArguments[1] == "wake") ? .wake : .autoOff
    if let idx = userArguments.firstIndex(of: "--answer"), idx + 1 < userArguments.count {
        setenv("RM_PROMPT_AUTO", userArguments[idx + 1], 1)
    }
    let controller = SleepPromptController(kind: kind, detail: t("测试用提示", "Test prompt")) { result in
        print("prompt result: \(result.rawValue)")
        exit(0)
    }
    controller.show()
    RunLoop.main.run(until: Date().addingTimeInterval(30))
    print("prompt result: timeout(no answer)")
    exit(1)
}

// 开发用：把状态栏菜单原样构建出来，可选地"点"其中一项，用来复现菜单路径的行为
if let first = userArguments.first, first == "menu-dump" {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    AppDelegate.shared = delegate
    app.delegate = delegate
    delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))

    let menu = NSMenu()
    menu.delegate = delegate
    delegate.menuNeedsUpdate(menu)

    if ProcessInfo.processInfo.environment["RM_DEBUG_MENU"] != nil {
        for (i, item) in menu.items.enumerated() {
            print("  menu[\(i)] \"\(item.title)\" submenu=\(item.submenu != nil) action=\(item.action.map(NSStringFromSelector) ?? "nil")")
        }
    }
    guard let modeItem = menu.items.first(where: { $0.submenu != nil && $0.title == t("分辨率", "Resolution") }),
          let submenu = modeItem.submenu else {
        FileHandle.standardError.write("no resolution submenu\n".data(using: .utf8)!)
        exit(1)
    }
    var clickIndex: Int?
    if let idx = userArguments.firstIndex(of: "--click"), idx + 1 < userArguments.count {
        clickIndex = Int(userArguments[idx + 1])
    }
    for (i, item) in submenu.items.enumerated() {
        var detail = ""
        if let box = item.representedObject as? ModeBox {
            let m = box.mode
            detail = "  [\(m.width)x\(m.height) px\(m.pixelWidth) \(Int(m.refreshRate.rounded()))Hz]"
        }
        print("\(i). \(item.title)\(detail)\(item.state == .on ? "  ✓" : "")")
    }
    if let clickIndex, clickIndex >= 0, clickIndex < submenu.items.count {
        let item = submenu.items[clickIndex]
        print("→ 触发菜单项 #\(clickIndex): \(item.title)")
        _ = item.target?.perform(item.action, with: item)
        usleep(900_000)
        print("--- 点击后的实际状态 ---")
        _ = runCLI(["status"])
    }
    exit(0)
}

// 开发/文档用：把菜单栏图标的两种状态渲染成对比图（浅色/深色背景各一行）
if let first = userArguments.first, first == "render-icon" {
    let path = userArguments.count > 1 ? userArguments[1] : "/tmp/rotatemate-icon.png"
    let width = 640, height = 360
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { exit(2) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    func tinted(_ image: NSImage, rect: NSRect, color: NSColor) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        ctx.saveGState()
        ctx.clip(to: rect, mask: cg)
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
        ctx.restoreGState()
    }

    let rows: [(NSColor, NSColor, CGFloat)] = [
        (NSColor(white: 0.96, alpha: 1), .black, 180),   // 浅色菜单栏
        (NSColor(white: 0.12, alpha: 1), .white, 0),     // 深色菜单栏
    ]
    for (background, ink, y) in rows {
        background.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: y, width: CGFloat(width), height: 180)).fill()
        for (active, x) in [(false, CGFloat(90)), (true, CGFloat(370))] {
            guard let icon = statusBarImage(sleepGuardActive: active) else { continue }
            let scale: CGFloat = 7
            let size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
            let rect = NSRect(x: x, y: y + (180 - size.height) / 2, width: size.width, height: size.height)
            tinted(icon, rect: rect, color: ink)
            let label = active ? t("防休眠：开", "Sleep guard: ON") : t("防休眠：关", "Sleep guard: OFF")
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: ink]
            NSAttributedString(string: label, attributes: attrs)
                .draw(at: NSPoint(x: x, y: y + 14))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else { exit(3) }
    try? data.write(to: URL(fileURLWithPath: path))
    print("rendered icon states -> \(path)")
    exit(0)
}

// prefs 需要真实的 run loop 才能开窗口，走图形模式
if let first = userArguments.first, first == "prefs" {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    AppDelegate.shared = delegate
    delegate.openSettingsOnLaunch = true
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
    exit(0)
}

if !userArguments.isEmpty {
    exit(runCLI(userArguments))
}

let application = NSApplication.shared
let delegate = AppDelegate()
AppDelegate.shared = delegate
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
