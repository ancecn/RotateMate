<p align="center">
  <img src="assets/icon.png" width="140" alt="RotateMate 图标">
</p>

<h1 align="center">RotateMate</h1>

<p align="center">
  macOS 显示器管理菜单栏工具：<br>
  旋转、分辨率与刷新率、主显示器、镜像、布局预设、阻止系统休眠。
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

## 概述

macOS 未提供旋转显示器的命令行或脚本接口，也不支持保存多显示器排列。相关操作只能通过
**系统设置 → 显示器** 的多级界面完成，在竖屏阅读、竖屏编码、向他人展示屏幕等需要频繁切换的场景中较为繁琐。

RotateMate 将上述操作集中到菜单栏、全局热键与命令行三种入口，默认热键为 **⌃⌥⌘R**。

## 功能特性

- **角度轮转**：全局热键在用户选定的角度之间循环切换，未选定的角度不参与切换（例如仅选择 0° 与 90° 时，只在横向与竖向之间切换）
- **设置窗口**：集中管理目标显示器、轮转角度、热键录制、开机自启与阻止休眠
- **分辨率与刷新率**：列出系统提供的全部显示模式（含 HiDPI 缩放变体），并标注实际缩放倍率
- **主显示器切换**：将菜单栏与程序坞迁移至指定显示器
- **镜像 / 扩展**：切换外接显示器与主显示器的镜像关系
- **位置保持**：切换分辨率后，显示器保持相对主显示器的原有位置
- **布局预设**：保存并恢复多显示器的旋转角度与排列位置
- **阻止休眠**：抑制系统睡眠，可选同时保持屏幕常亮；支持到达设定时长后询问是否继续、系统从睡眠恢复后询问是否关闭；启用期间菜单栏图标显示咖啡杯角标
- **无第三方依赖**：仅使用 Swift 与系统框架实现，无额外运行时组件
- **中英双语界面**：跟随系统语言
- **脚本支持**：各项功能均提供命令行入口，状态查询支持 JSON 输出

## 性能参考

测试环境：M4 MacBook Air、4K 外接显示器（3840×2160）、macOS 27.2.1。

| 操作 | 实测结果 |
| --- | --- |
| 单次旋转 | 0.34 – 0.43 秒 |
| 恢复双显示器布局 | 0.31 秒 |
| 切换主显示器 | 0.9 – 1.35 秒 |
| 镜像开启 / 关闭 | 约 0.5 秒 |
| 切换分辨率 | 未观察到可感知延迟 |
| 旋转后的分辨率与缩放 | 保持不变（1920×1080 @ 60Hz，2 倍缩放） |
| 连续旋转 | 连续 6 次，无失败 |
| 空闲 CPU 占用 | 20 秒连续采样为 0.00% |
| 常驻内存 | 约 75 MB（3 个线程） |

以上数据来自单一环境实测，仅供参考，不构成对其他硬件组合的性能承诺。

## 系统要求

- macOS 13 Ventura 或更高版本（开发与测试环境为 macOS 27.2）
- Apple Silicon 或 Intel Mac；CI 发布版为通用二进制，本地构建包含当前工具链支持的架构
- 旋转功能需要支持该特性的外接显示器；Apple Silicon 笔记本的内置显示器不受系统支持

## 安装

**下载发布包**

从 [Releases](../../releases) 下载 `RotateMate-1.3.0.zip`，解压后将 `RotateMate.app` 移入 `/Applications`。
应用采用 ad-hoc 签名且未经公证，首次启动需通过右键菜单选择"打开"。

**从源码构建**

```bash
git clone https://github.com/ancecn/RotateMate.git
cd RotateMate
./build.sh --install
```

需要安装 Xcode Command Line Tools（`xcode-select --install`）。详见[开发指南](#开发指南)。

## 使用说明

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
关于 RotateMate 1.3.0
退出                        ⌘Q
```

### 设置窗口

设置窗口分为三组：

- **旋转**：选择目标显示器、勾选参与轮转的角度、录制全局热键（单击按钮后按下新的组合键，Esc 取消）
- **启动与电源**：登录时自动启动、阻止系统自动睡眠、同时保持屏幕常亮、定时询问、醒来询问
- **显示器**：分辨率、主显示器、镜像、布局预设

关于轮转角度：热键仅在已勾选的角度之间循环。仅勾选 0° 与 90° 时，切换范围限于横向与竖向，不会进入倒置状态。

关于休眠状态提示：阻止休眠启用期间，菜单栏图标在旋转箭头旁显示咖啡杯角标（对应系统 `caffeinate` 的语义），
角标以 `caffeinate` 进程是否实际运行为准。命令行 `sleep on/off` 与菜单栏进程通过分布式通知同步，图标实时更新。

<p align="center"><img src="assets/icon-states-zh.png" width="420" alt="阻止休眠角标的两种状态"></p>

### 定时询问与醒来询问

阻止休眠长时间运行时，用户容易遗忘，继而在只需要电池续航的场合继续耗电。设置窗口提供两种提醒：

- **定时询问**：启用后可指定时长（1–1440 分钟，默认 120 分钟）。到达时长时弹出询问窗口，显示 10 秒倒计时；
  期间不作选择则继续阻止休眠，并从此刻重新计时；选择"关闭阻止休眠"才恢复系统原有的睡眠策略。
  未启用时不产生任何询问。
- **醒来询问**：启用后，系统从睡眠中恢复且阻止休眠仍在运行时弹出询问窗口，选项与倒计时规则同上。
  合上机盖再打开，以及由其他原因进入的睡眠-恢复循环，都会触发。

<p align="center"><img src="assets/prompt-zh.png" width="420" alt="定时询问窗口"></p>

询问窗口以"关闭阻止休眠"为默认按钮（Enter），"继续保持"对应 Esc；倒计时结束按"继续保持"处理。
两种提醒都依赖菜单栏程序运行：命令行进程用完即退，无法承载界面。命令行 `sleep on` 启动的阻止休眠同样受管，
其开始时刻记录在 `~/Library/Application Support/RotateMate/caffeinate.started`。

### 命令行

```bash
RotateMate toggle                 # 轮转至下一个选定角度（默认目标为外接显示器）
RotateMate set 90                 # 设为指定角度（0 / 90 / 180 / 270）
RotateMate next                   # 顺时针旋转 90°
RotateMate angles 0,180           # 设置参与轮转的角度
RotateMate status                 # 输出各显示器的方向、分辨率与位置
RotateMate json                   # 以 JSON 格式输出状态，供脚本处理
RotateMate mode list              # 列出该显示器支持的分辨率与刷新率
RotateMate mode 2560x1440@60      # 切换分辨率与刷新率
RotateMate main external          # 将外接显示器设为主显示器
RotateMate mirror on              # 开启镜像
RotateMate layout save            # 保存当前布局（恢复使用 layout restore）
RotateMate hotkey ctrl+opt+cmd+r  # 设置全局热键
RotateMate sleep on               # 阻止系统休眠
RotateMate sleep off              # 恢复系统休眠策略
RotateMate sleep autooff 120      # 阻止休眠 120 分钟后询问是否继续
RotateMate sleep autooff off      # 取消定时询问
RotateMate sleep wake on          # 系统从睡眠恢复后询问是否关闭
RotateMate login on               # 启用开机自动运行
RotateMate prefs                  # 打开设置窗口
```

```console
$ RotateMate status
Built-in Retina Display [主屏] | 横向 0° | 1470×956 @60Hz (2.0x) | 位置(0,0) | id=1
外接 4K | 横向 0° | 1920×1080 @60Hz (2.0x) | 位置(-1920,0) | id=3
轮转角度：0/90　热键：⌃⌥⌘R
防休眠：关　开机自启：开
```

目标显示器参数支持 `external`（默认）、`internal`、显示器 ID 或名称片段：

```bash
RotateMate toggle "外接 4K"
RotateMate set 180 3
```

`--allow-internal` 用于解除内置显示器旋转限制，仅适用于系统支持该特性的 Intel MacBook。

## 实现原理

macOS 提供读取旋转角度的接口（`CGDisplayRotation`），但未提供设置旋转的公开接口。本实现组合两层接口：

1. **CoreGraphics（公开接口）**：枚举显示器与显示模式、计算目标原点（保持与主显示器的相对位置），
   通过 `CGBeginDisplayConfiguration` / `CGCompleteDisplayConfiguration` 事务提交配置。
2. **SkyLight（私有符号）**：`SLSSetDisplayRotation(displayID, degrees)` 设置旋转角度。

两次调用位于**同一个**显示配置事务内，避免产生中间状态；事务仅在整体配置有效时提交。
布局恢复采用相同机制：全部旋转与原点变更一次性提交。

分辨率、主显示器与镜像功能仅使用公开的 CoreGraphics 接口
（`CGConfigureDisplayWithDisplayMode`、`CGConfigureDisplayOrigin`、`CGConfigureDisplayMirrorOfDisplay`）。

分辨率切换额外包含三项保障，均来自真机实测中发现的问题：

- 新原点与显示模式在同一事务中提交，否则系统会将显示器重新排列至主显示器右侧；
- 提交后回读实际模式并逐项比对。缩放模式超出链路承载能力时，系统可能将其替换为相同逻辑尺寸的低密度模式；检测到替换时回滚至原模式并报错；
- 所有失败路径均显式调用 `CGCancelDisplayConfiguration`。未取消的事务会导致后续显示配置请求持续以错误码 1014 失败，直至显示器休眠或重新连接。

此外，处于睡眠状态的显示器不返回模式列表，且拒绝配置请求，因此相关操作会先唤醒显示器。

阻止休眠复用系统自带的 `/usr/bin/caffeinate`，不自行实现电源断言：菜单栏模式下其生命周期与主进程绑定，
应用退出即自动解除；命令行模式通过 PID 文件跟踪，终端关闭不影响其运行，系统重启后无残留。

**风险说明**：本实现依赖一个私有符号。该符号存在于多个 macOS 版本中，但 Apple 可能在后续版本中变更。
若发生变更，程序将明确报错（"当前系统版本不提供旋转接口"），不会静默失败；适配工作量约为替换一处符号名称。

### 与现有方案的比较

开发初期曾评估 `displayplacer`：在 macOS 27 上其输出参数异常（`degree:574235237`、
`res:1819242530x578380649`），旋转实际生效却返回失败状态码，每次调用附加约 10 秒等待，退出码不可靠。

AppleScript 界面脚本方案需要辅助功能权限，单次操作耗时数秒，且系统设置界面改版后容易失效。

## 已知限制

1. **Apple Silicon 内置显示器无法旋转**：系统不支持该特性，强行操作可能使面板进入需要重启的状态，程序直接拒绝此类请求。
2. **依赖一个私有符号**：见"实现原理"中的风险说明。
3. **布局预设仅记录旋转角度与位置，不记录分辨率**：分辨率需在设置窗口中单独调整。
4. **超出面板物理像素的缩放模式可能被系统拒绝**：例如 4K 面板上的 3360×1890 需要 6720 像素宽的缓冲区，部分接口带宽不足以承载；此时程序明确报错并保持原模式。
5. **未经公证**：ad-hoc 签名，首次启动需通过右键菜单选择"打开"。
6. **热插拔**：显示器重新连接后 ID 可能变化，布局预设退化为按名称匹配；两者均变化时，需在菜单中重新选择目标显示器。
7. **定时询问与醒来询问依赖菜单栏程序**：仅在命令行执行 `sleep on` 且菜单栏程序未运行时，不会出现询问窗口。

## 开发指南

```
RotateMate.swift         全部源码（命令行、设置窗口与菜单栏共用同一二进制）
tools/make_icon.swift    应用图标绘制代码（无需手工设计的二进制素材）
build.sh                 通用二进制构建、图标生成与打包
rotatemate.sh            命令行调用封装脚本
```

```bash
./build.sh              # 生成 RotateMate.app
./build.sh --install    # 构建并替换 /Applications/RotateMate.app
./build.sh --package    # 构建并输出 dist/RotateMate-<version>.zip
swift tools/make_icon.swift preview   # 渲染四个图标候选至 /tmp 供比较
```

调试命令（均无需屏幕录制权限）：

```bash
RotateMate.app/Contents/MacOS/RotateMate selftest          # 检查状态栏、菜单、热键与设置窗口
RotateMate.app/Contents/MacOS/RotateMate render-ui ui.png  # 将设置窗口离屏渲染为图片
RotateMate.app/Contents/MacOS/RotateMate menu-dump --click 8  # 模拟点击分辨率子菜单第 9 项
RotateMate.app/Contents/MacOS/RotateMate render-icon icon.png  # 渲染菜单栏图标两种状态（浅色/深色背景）
RotateMate.app/Contents/MacOS/RotateMate render-prompt prompt.png  # 将询问窗口离屏渲染为图片
RotateMate.app/Contents/MacOS/RotateMate prompt-test autooff --answer disable  # 弹窗并自动作答，验证倒计时与回调
```

以下环境变量用于验证与截图，正常使用无需设置：`RM_AUTO_OFF_SECONDS`（以秒覆盖定时询问间隔）、
`RM_PROMPT_AUTO=keep|disable`（询问窗口自动作答）、`RM_WAKE_TEST_DELAY`（模拟一次睡眠恢复）、
`RM_DEBUG_LOG`（将调度过程写入指定文件）、`RM_DEMO_DISPLAY_NAME`（渲染截图时替换外接显示器名称）。

## 关于 AI 编程

本项目基于 AI 编程完成，特此说明并致谢。

Swift 源码、构建脚本、图标绘制代码与全部文档，由字节跳动的 AI 助手**豆包（Doubao）**编写；
需求提出、方案取舍、真机逐项验证与项目维护由 [@ancecn](https://github.com/ancecn) 负责。
从第一行旋转代码到防休眠角标，每个功能发布前都在真实 Mac 上实测通过——包括那些只有真机才能暴露的问题
（睡眠中的显示器拒绝一切配置、缩放模式被系统悄悄替换）。

这是一次人机协作的完整实践：人负责判断与验收，AI 负责实现与求证。如果你也打算做自己的第一个开源项目，
希望这个仓库能说明——门槛比想象中低。

## 致谢

如参考了本项目的实现思路（SkyLight 旋转调用、原点计算、模式校验流程），欢迎在你的项目文档中注明来源。
此为社区惯例层面的请求，并非许可条件：MIT 许可证约束代码的复制与分发，不约束思路的借鉴。

本项目亦受益于社区的先行工作：`displayplacer` 及社区中关于 `SLSSetDisplayRotation` 的讨论提供了重要参考。

## 许可证

[MIT](LICENSE)，Copyright (c) 2026 ancecn。允许使用、修改与分发（包括商业用途），需保留版权声明与许可文本。
