<p align="center">
  <img src="assets/icon.png" width="140" alt="RotateMate 图标">
</p>

<h1 align="center">RotateMate</h1>

<p align="center">
  把 macOS 藏在三层设置里的显示器操作搬到菜单栏：<br>
  旋转、切分辨率、换主屏、镜像、保存排列、阻止休眠。
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black.svg" alt="macOS 13+">
  <img src="https://img.shields.io/badge/dependencies-none-brightgreen.svg" alt="无第三方依赖">
  <img src="https://img.shields.io/badge/binary-universal-lightgrey.svg" alt="通用二进制">
</p>

<p align="center">
  <a href="README.md">English</a>
</p>

---

<p align="center">
  <img src="assets/settings-zh.png" width="460" alt="RotateMate 设置窗口">
</p>

## 要解决的问题

macOS 没有提供旋转显示器的命令行或脚本接口，多屏排列更是连"存一套"的能力都没有。官方路径只有一条：
**系统设置 → 显示器**，三层点击，还会打断手上的工作。

竖屏看代码、竖屏看文档、把屏幕转给对面的人看——一天可能来回好几次，每次都要重走一遍这条路。

RotateMate 把它压缩成一个 **⌃⌥⌘R**。

## 功能

- **一个热键**：在你勾选的角度之间轮转，比如只勾 0° 和 90°，就永远不会误转到倒置
- **设置窗口**：目标显示器、轮转角度、热键录制、开机自启、防休眠，都在一个窗口里
- **分辨率与刷新率**：列出该屏所有模式，HiDPI 变体也在内，并标出真实倍率
- **主屏切换**：把菜单栏和程序坞移到指定屏，不用再拖那根细细的白条
- **镜像 / 扩展**：开会投屏一键切换
- **换分辨率不挪位置**：缩放之后显示器仍留在主屏的同一侧
- **布局预设**：存下整套排列，插拔扩展坞之后一键还原
- **防休眠**：跑长任务时阻止系统睡眠，可选同时保持屏幕常亮；开启时菜单栏图标带咖啡杯角标，一眼可辨
- **零依赖**：纯 Swift 调用系统框架，不需要 Homebrew，没有常驻后台进程
- **中英双语**：中文系统显示中文，其余显示英文
- **可脚本化**：每一项功能都有对应的命令行入口，支持 JSON 输出

## 实测数据

在 M4 MacBook Air + 4K 外接显示器（3840×2160）、macOS 27.2.1 上测得：

| 操作 | 结果 |
| --- | --- |
| 单次旋转 | 0.34 – 0.43 秒 |
| 恢复两块屏的布局 | 0.31 秒 |
| 切换主显示器 | 0.9 – 1.35 秒 |
| 镜像 / 取消镜像 | 约 0.5 秒 |
| 切换分辨率 | 立即生效 |
| 旋转后的分辨率与 HiDPI | 保持（1920×1080 @ 60Hz，2 倍缩放） |
| 连续快速旋转 | 连转 6 次无失败 |
| 空闲 CPU | 20 秒连续采样 0.00% |
| 常驻内存 | 约 75 MB，3 个线程 |

以上是单机实测，不构成对其他硬件组合的保证。

## 环境要求

- macOS 13 Ventura 或更新版本（开发与测试环境为 macOS 27.2）
- Apple Silicon 或 Intel Mac——CI 发布版是通用二进制，本地构建只包含当前工具链支持的架构
- 一块支持旋转的外接显示器；Apple Silicon 笔记本的内置屏不支持

## 安装

**下载发布包**

从 [Releases](../../releases) 下载 `RotateMate-1.2.0.zip`，解压后把 `RotateMate.app` 拖进 `/Applications`。
应用是 ad-hoc 签名，首次启动需要右键 → 打开。

**从源码构建**

```bash
git clone https://github.com/ancecn/RotateMate.git
cd RotateMate
./build.sh --install
```

需要 Xcode Command Line Tools（`xcode-select --install`）。细节见[开发](#开发)一节。

## 用法

### 菜单栏

```
外接 4K · 横向 0°
────────────────────────
横向　0°   ✓
竖屏（左转）　90°
倒置　180°
竖屏（右转）　270°
────────────────────────
切换（0° → 90°）            ⌃⌥⌘R
阻止系统睡眠
────────────────────────
目标显示器                ▸
设为主屏幕                ▸
镜像 / 扩展
分辨率                    ▸
布局                      ▸
────────────────────────
设置…                       ⌘,
关于 RotateMate 1.2.0
退出                        ⌘Q
```

### 设置窗口

窗口分三组。**旋转**组选目标屏、勾选参与轮转的角度、录制全局热键（点一下按钮，按下新组合键，Esc 取消）。
**启动与电源**组管开机自启和防休眠。**显示器**组放分辨率、主屏、镜像和布局预设。

轮转角度这个设计值得说明：只勾 0° 和 90° 时，热键就在横竖屏之间来回，不会一不小心转到倒置。

防休眠开启时，菜单栏的旋转箭头旁边会多出一枚咖啡杯角标（caffeinate 的隐喻）；命令行 `sleep on/off`
也会实时反映到图标上，两个进程通过分布式通知同步。

<p align="center"><img src="assets/icon-states-zh.png" width="420" alt="防休眠角标两种状态"></p>

### 命令行

```bash
RotateMate toggle                 # 轮转到下一个勾选的角度（默认外接屏）
RotateMate set 90                 # 0 / 90 / 180 / 270
RotateMate next                   # 顺时针转 90°
RotateMate angles 0,180           # 重设轮转角度
RotateMate status                 # 所有显示器的方向、分辨率、位置
RotateMate json                   # JSON 输出，便于被其他脚本消费
RotateMate mode list              # 该屏支持的分辨率与刷新率
RotateMate mode 2560x1440@60      # 切换分辨率
RotateMate main external          # 把外接屏设为主屏
RotateMate mirror on              # 镜像到主屏
RotateMate layout save            # 之后用 layout restore 还原
RotateMate hotkey ctrl+opt+cmd+r  # 用脚本改全局热键
RotateMate sleep on               # 长任务期间阻止系统睡眠
RotateMate sleep off              # 交还睡眠策略
RotateMate login on               # 开机自动运行
RotateMate prefs                  # 打开设置窗口
```

```console
$ RotateMate status
Built-in Retina Display [主屏] | 横向 0° | 1470×956 @60Hz (2.0x) | 位置(0,0) | id=1
外接 4K | 横向 0° | 1920×1080 @60Hz (2.0x) | 位置(-1920,0) | id=3
轮转角度：0/90　热键：⌃⌥⌘R
防休眠：关　开机自启：开
```

目标可以写 `external`（默认）、`internal`、显示器 id，或名称片段：

```bash
RotateMate toggle "外接 4K"
RotateMate set 180 3
```

`--allow-internal` 可以解锁内置屏旋转，仅对 macOS 确实支持的 Intel MacBook 有意义。

## 实现原理

macOS 能读旋转角度（`CGDisplayRotation`），但不能写。RotateMate 用两层组合起来：

1. **CoreGraphics（公开接口）**：枚举显示器、列出模式、算出目标原点（保证旋转后仍贴在主屏同一侧），
   通过 `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration` 提交配置。
2. **SkyLight（私有符号）**：`SLSSetDisplayRotation(displayID, degrees)` 设置真正的方向。

两次调用放在**同一个**显示配置事务里，所以屏幕只闪一次，不会出现中间态；事务只有在整份配置合法时才提交。
布局恢复用的是同一个技巧：所有旋转和原点位置一次性提交。

分辨率、主屏、镜像三项只用到公开的 CoreGraphics 接口
（`CGConfigureDisplayWithDisplayMode`、`CGConfigureDisplayOrigin`、`CGConfigureDisplayMirrorOfDisplay`）。

换分辨率这一步额外做了三件事，都是在真机上踩出来的：新的原点写进**同一个**事务（否则 macOS 会把显示器
甩到主屏右边）；提交后回读实际模式逐个字段比对（缩放模式超出链路能力时，系统会悄悄换成同尺寸的低密度模式）；
任何失败分支都显式 `CGCancelDisplayConfiguration`（一条悬空的事务会让之后所有显示请求都以 1014 失败，
直到显示器休眠或重插）。显示器睡着时既不返回模式清单也拒绝一切配置，所以动手前先唤醒它。

防休眠没有自己造电源断言：直接调用系统自带的 `/usr/bin/caffeinate`。菜单栏模式下让它盯着主进程，App 退出即解除；
命令行走另一条路，用 PID 文件跟踪，关掉终端也不会掉，重启后不会留残留。

代价说得直白些：用了一个私有符号。它在多个 macOS 版本里都在，但苹果随时可能改名。真发生了，程序会明确报
*"当前系统版本不提供旋转接口"*，不会静默失败，改动量是一行。

### 为什么不用现成工具

开发初期用的是 `displayplacer`。在 macOS 27 上它会输出乱码参数（`degree:574235237`、
`res:1819242530x578380649`），屏幕明明已经转过去却返回失败状态码，每次调用还要空等 10 秒，退出码不可信。

另一条路是 AppleScript 模拟界面点击：需要辅助功能权限、每次要几秒，系统设置一改版就失效。

## 已知限制

1. **Apple Silicon 无法旋转内置屏**。系统不支持，强行操作可能让面板进入需要重启的状态，程序选择直接拒绝。
2. **依赖一个私有符号**，见上文。
3. **布局预设只记录旋转与位置，不记录分辨率**。预设负责"哪块屏在哪、朝哪个方向"，分辨率在同窗口里单独调。
4. **超过面板像素的缩放模式可能被系统拒绝**。例如 4K 面板上的 3360×1890 需要 6720 像素的缓冲区，个别接口带宽下系统会驳回，此时程序会明确报错并保持原模式，不会留下半截状态。
5. **未做公证**。ad-hoc 签名，首次打开需要右键 → 打开。
6. **热插拔**。显示器回来时 id 变了，预设会退化为按名称匹配；两者都变时，请在菜单里重新选一次目标屏。

## 开发

```
RotateMate.swift         全部源码：命令行、设置窗口与菜单栏共用一个二进制
tools/make_icon.swift    用代码画出应用图标，仓库里不放需要手工设计的二进制素材
build.sh                 通用二进制构建、图标生成、打包
rotatemate.sh            脚本调用的薄封装
```

```bash
./build.sh              # 生成 RotateMate.app
./build.sh --install    # 构建并替换 /Applications/RotateMate.app
./build.sh --package    # 构建并输出 dist/RotateMate-<version>.zip
swift tools/make_icon.swift preview   # 渲染四个图标候选到 /tmp 供对比
```

调试命令（都不需要屏幕录制权限）：

```bash
RotateMate.app/Contents/MacOS/RotateMate selftest          # 状态栏、菜单、热键、设置窗口
RotateMate.app/Contents/MacOS/RotateMate render-ui ui.png  # 把设置窗口离屏渲染成图片
RotateMate.app/Contents/MacOS/RotateMate menu-dump --click 8  # 复现"点菜单第 9 项"的行为
RotateMate.app/Contents/MacOS/RotateMate render-icon icon.png  # 渲染图标两种状态（浅/深色背景）
```

## 关于 AI 编程

本项目基于 AI 编程完成，特此说明并致谢。

Swift 源码、构建脚本、图标绘制代码与全部文档，由字节跳动的 AI 助手**豆包（Doubao）**编写；
需求提出、方案取舍、真机逐项验证与项目维护由 [@ancecn](https://github.com/ancecn) 负责。
从第一行旋转代码到防休眠角标，每个功能发布前都在真实 Mac 上实测通过——包括那些只有真机才能暴露的问题
（睡眠中的显示器拒绝一切配置、缩放模式被系统悄悄替换）。

这是一次人机协作的完整实践：人负责判断与验收，AI 负责实现与求证。如果你也打算做自己的第一个开源项目，
希望这个仓库能说明——门槛比想象中低。

## 致谢

如果你借用了这里的实现思路——SkyLight 的旋转调用、原点换算、模式校验那套循环——希望你在自己的 README 里
提一句来源。这只是请求，不是许可条件：MIT 管的是代码，管不了思路。

这个项目也站在别人的调试结果上：`displayplacer` 以及社区里关于 `SLSSetDisplayRotation` 的讨论先趟过了这片地。

## 许可证

[MIT](LICENSE)，Copyright (c) 2026 ancecn。随便用、随便改、随便分发，保留版权声明和许可文本即可。
