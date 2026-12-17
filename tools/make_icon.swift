// make_icon.swift —— 生成 RotateMate 的应用图标
//
// 用法：
//   swift tools/make_icon.swift preview       输出 4 个候选方案的对比图
//   swift tools/make_icon.swift build         生成 iconset + AppIcon.icns + assets/icon.png
//
// 设计：macOS Big Sur 之后的图标网格（内容区 824/1024，圆角 185.4），
// 蓝色渐变方块 + 白色旋转字形，和菜单栏图标保持同一套视觉语言。

import AppKit
import Foundation

let contentRatio: CGFloat = 824.0 / 1024.0
let cornerRatio: CGFloat = 185.4 / 824.0

func contentRect(in size: CGFloat) -> CGRect {
    let side = size * contentRatio
    let inset = (size - side) / 2
    return CGRect(x: inset, y: inset, width: side, height: side)
}

func squircle(_ rect: CGRect) -> NSBezierPath {
    let r = rect.width * cornerRatio
    return NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
}

func tintedSymbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    guard let symbol = base.withSymbolConfiguration(config) else { return nil }

    let size = symbol.size
    let out = NSImage(size: size)
    out.lockFocus()
    color.setFill()
    CGRect(origin: .zero, size: size).fill()
    symbol.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .destinationIn, fraction: 1)
    out.unlockFocus()
    return out
}

/// 圆角方块底 + 渐变 + 高光
func drawBase(size: CGFloat, top: NSColor, bottom: NSColor) -> CGRect {
    let rect = contentRect(in: size)
    let path = squircle(rect)

    let ctx = NSGraphicsContext.current!.cgContext

    // 投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.010),
                  blur: size * 0.022,
                  color: NSColor.black.withAlphaComponent(0.28).cgColor)
    NSColor.white.setFill()
    path.fill()
    ctx.restoreGState()

    // 渐变主体
    ctx.saveGState()
    path.addClip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [top.cgColor, bottom.cgColor] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient,
                           start: CGPoint(x: rect.midX, y: rect.maxY),
                           end: CGPoint(x: rect.midX, y: rect.minY),
                           options: [])

    // 顶部柔光
    let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                           colors: [NSColor.white.withAlphaComponent(0.22).cgColor,
                                    NSColor.white.withAlphaComponent(0.0).cgColor] as CFArray,
                           locations: [0, 1])!
    ctx.drawLinearGradient(sheen,
                           start: CGPoint(x: rect.midX, y: rect.maxY),
                           end: CGPoint(x: rect.midX, y: rect.midY * 1.02),
                           options: [])
    ctx.restoreGState()

    // 边缘细线，让图标在浅色背景上不发虚
    ctx.saveGState()
    NSColor.white.withAlphaComponent(0.18).setStroke()
    path.lineWidth = max(1, size * 0.002)
    path.stroke()
    ctx.restoreGState()

    return rect
}

func glyphRect(in content: CGRect, scale: CGFloat, xOffset: CGFloat = 0, yOffset: CGFloat = 0) -> CGRect {
    let side = content.width * scale
    return CGRect(x: content.midX - side / 2 + content.width * xOffset,
                  y: content.midY - side / 2 + content.height * yOffset,
                  width: side, height: side)
}

func drawGlyph(_ name: String, in rect: CGRect, size: CGFloat, weight: NSFont.Weight) {
    guard let image = tintedSymbol(name, pointSize: size * 0.5, weight: weight, color: .white) else { return }
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.006),
                  blur: size * 0.018,
                  color: NSColor.black.withAlphaComponent(0.22).cgColor)
    // 等比例放入目标矩形
    let aspect = image.size.width / max(image.size.height, 1)
    var target = rect
    if aspect > 1 {
        target.size.height = rect.width / aspect
        target.origin.y = rect.midY - target.height / 2
    } else {
        target.size.width = rect.height * aspect
        target.origin.x = rect.midX - target.width / 2
    }
    image.draw(in: target)
    ctx.restoreGState()
}

// MARK: - 方案

enum Variant: String, CaseIterable {
    case symbolRotate   // SF Symbol rotate.right
    case symbolRotateRect // rotate.right + 小屏幕矩形
    case symbolScreen   // rectangle.portrait.rotate（若存在）
    case symbolArrows   // arrow.triangle.2.circlepath

    var symbolName: String {
        switch self {
        case .symbolRotate, .symbolRotateRect: return "rotate.right"
        case .symbolScreen: return "rectangle.portrait.rotate"
        case .symbolArrows: return "arrow.triangle.2.circlepath"
        }
    }
}

func render(variant: Variant, size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let content = drawBase(size: size,
                           top: NSColor(srgbRed: 0.40, green: 0.66, blue: 1.00, alpha: 1),
                           bottom: NSColor(srgbRed: 0.11, green: 0.32, blue: 0.84, alpha: 1))

    switch variant {
    case .symbolRotate:
        drawGlyph(variant.symbolName, in: glyphRect(in: content, scale: 0.70, xOffset: 0.022, yOffset: -0.022), size: size, weight: .medium)
    case .symbolRotateRect:
        // 中央一块白色竖向屏幕，字环绕在外
        let w = content.width * 0.30, h = content.height * 0.42
        let screen = CGRect(x: content.midX - w / 2, y: content.midY - h / 2, width: w, height: h)
        let path = NSBezierPath(roundedRect: screen, xRadius: w * 0.22, yRadius: w * 0.22)
        NSColor.white.withAlphaComponent(0.95).setFill()
        path.fill()
        drawGlyph(variant.symbolName, in: glyphRect(in: content, scale: 0.84), size: size, weight: .regular)
    case .symbolScreen, .symbolArrows:
        drawGlyph(variant.symbolName, in: glyphRect(in: content, scale: 0.62), size: size, weight: .regular)
    }
    image.unlockFocus()
    return image
}

func pngData(_ image: NSImage, pixelWidth: Int, pixelHeight: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                     pixelsWide: pixelWidth, pixelsHigh: pixelHeight,
                                     bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = NSSize(width: pixelWidth, height: pixelHeight)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func writePNG(_ image: NSImage, pixelSize: Int, to path: String) {
    writePNG(image, pixelWidth: pixelSize, pixelHeight: pixelSize, to: path)
}

func writePNG(_ image: NSImage, pixelWidth: Int, pixelHeight: Int, to path: String) {
    guard let data = pngData(image, pixelWidth: pixelWidth, pixelHeight: pixelHeight) else { return }
    try? data.write(to: URL(fileURLWithPath: path))
}

// MARK: - 入口

// swift 以解释方式运行时会把自身参数塞进 CommandLine.arguments，"--" 之后才是真正的用户参数
var cliArgs: [String] = []
if let separator = CommandLine.arguments.firstIndex(of: "--") {
    cliArgs = Array(CommandLine.arguments[(separator + 1)...])
} else if CommandLine.arguments.count > 1 {
    cliArgs = Array(CommandLine.arguments.dropFirst())
}
let mode = cliArgs.first ?? "build"

if mode == "preview" {
    let tile: CGFloat = 512
    let variants = Variant.allCases
    let sheet = NSImage(size: NSSize(width: tile * CGFloat(variants.count), height: tile))
    sheet.lockFocus()
    NSColor(white: 0.16, alpha: 1).setFill()
    CGRect(x: 0, y: 0, width: tile * CGFloat(variants.count), height: tile).fill()
    for (index, variant) in variants.enumerated() {
        let icon = render(variant: variant, size: tile)
        icon.draw(in: CGRect(x: tile * CGFloat(index), y: 0, width: tile, height: tile))
        let label = variant.rawValue as NSString
        label.draw(at: NSPoint(x: tile * CGFloat(index) + 16, y: 16),
                   withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 22)])
    }
    sheet.unlockFocus()
    writePNG(sheet, pixelWidth: Int(tile) * variants.count, pixelHeight: Int(tile), to: "/tmp/icon-preview.png")
    print("已生成 /tmp/icon-preview.png")
    exit(0)
}

// build：生成 iconset 与 icns
let variant: Variant = .symbolRotate
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
]

for (px, name) in sizes {
    let icon = render(variant: variant, size: CGFloat(px))
    writePNG(icon, pixelSize: px, to: iconset.appendingPathComponent(name).path)
}

writePNG(render(variant: variant, size: 1024), pixelSize: 1024, to: root.appendingPathComponent("assets/icon.png").path)
print("已生成 iconset：\(iconset.path)")
