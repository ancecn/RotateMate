# Changelog

本项目遵循 [Semantic Versioning](https://semver.org/)。

## [1.2.0] - 2026-12-27

### 新增
- README 新增「关于 AI 编程 / AI-assisted development」声明：实现由豆包（Doubao）编写，
  需求、取舍、真机验证与维护由 ancecn 负责
- 防休眠开启时，菜单栏图标叠加咖啡杯角标（caffeinate 隐喻），关闭即恢复纯旋转箭头；
  悬停提示同步显示"防休眠中"
- 命令行与菜单栏两个进程通过分布式通知同步防休眠状态：`sleep on/off` 立即反映到图标与设置窗口
- 调试命令 `render-icon`：把图标两种状态渲染到浅色/深色背景对比图，README 配图由此生成

## [1.1.0] - 2026-12-17

从"转屏工具"扩展到"显示器管家"，并改名 RotateMate。

### 变更
- 项目改名 **DisplayRotate → RotateMate**，bundle id 改为 `io.github.ancecn.RotateMate`
- 最低系统版本提升到 macOS 13（开机自启改用 `SMAppService`，写 LaunchAgent 只作为兜底）
- 升级时自动迁移：旧 bundle id 里的热键与目标屏偏好会被搬到新域，旧 LaunchAgent 被清理并沿用原来的自启选择

### 新增
- **设置窗口**（⌘,）：目标显示器、轮转角度、热键录制、开机自启、防休眠、分辨率、主屏、镜像、布局预设
- **可配置轮转角度**：热键只在勾选的角度之间循环，例如只勾 0° 与 90° 就不会出现倒置
- **热键录制器**：点一下按钮按下新组合键即可修改，不再需要 `defaults write`；也可以在命令行用 `hotkey ctrl+opt+cmd+r`
- **防休眠**：菜单项与设置开关，底层调用系统自带的 `caffeinate`；菜单栏模式跟随 App 生命周期，命令行模式用 PID 文件跟踪，重启后不留残留
- **分辨率 / 刷新率切换**：`mode list`、`mode 2560x1440@60`，设置窗口与菜单里可直接选
- **主显示器切换**：`main external`，把菜单栏和程序坞移到指定屏
- **镜像 / 扩展**：`mirror on|off`，开会投屏一键切换
- **布局预设**：`layout save|restore`，整套旋转与排列一次事务提交
- 命令行新增 `angles`、`mode`、`main`、`mirror`、`layout`、`sleep`、`hotkey`、`prefs`
- 开发辅助命令 `render-ui`：把设置窗口离屏渲染成 PNG，无需屏幕录制权限，README 里的设置界面截图就是这么生成的

### 修复
- **换分辨率不再把屏幕甩到一边**：以前只提交模式，系统会顺手把显示器挪到主屏右侧；现在把原点一起写进同一次事务，原先在左边就还在左边
- **HiDPI 说了算**：菜单里的缩放模式现在会标出倍率（如 `· 2×`），悬停能看到实际渲染的像素尺寸；提交后会回读真实模式，被系统换成别的就回滚并报错，不再出现"菜单写着缩放、屏幕还是模糊"
- **显示器睡着时不再假装成功**：系统对睡眠中的显示器会拒绝所有显示配置（1014），旧代码把这个错误咽掉了，现在先唤醒再配置
- **失败的事务会被取消**：任何一步没提交成功都显式 `CGCancelDisplayConfiguration`，避免一条挂起的配置把所有后续显示请求都拒到显示器休眠或重插为止
- 显示器睡着时模式清单是空的，`mode 1920x1080` 会报"没有匹配的分辨率"；现在枚举前先唤醒
- 竖屏状态下按 `1920x1080` 这类横向尺寸切分辨率会匹配失败（系统在竖屏时返回的是 1080x1920），现在两种朝向都会尝试
- `--lang` 这类以 `-` 开头的参数曾被系统参数过滤器吞掉，导致程序误入菜单栏模式
- 命令行 `sleep on` 启动的 `caffeinate` 曾随命令结束立刻退出，现在改为脱离进程并用 PID 文件跟踪

### 已知限制
- 依赖 SkyLight 私有符号 `SLSSetDisplayRotation`
- 布局预设只保存旋转与位置，不保存分辨率
- 发布包为 ad-hoc 签名，未做公证

## [1.0.0] - 2026-12-16

首个公开版本（当时名为 DisplayRotate）。

### 新增
- 菜单栏控制：0° / 90° / 180° / 270° 直接切换，当前角度打勾显示
- 全局热键 ⌃⌥⌘R：横竖屏互切，可通过 `defaults` 自定义键位
- 命令行：`toggle` / `next` / `set` / `status` / `json` / `login` / `version`
- 多显示器支持：菜单里选择目标屏，命令行可按 id 或名称片段指定
- 旋转后保持分辨率、HiDPI 缩放与相对主屏的左右排列
- 开机自动运行（LaunchAgent，可在菜单里开关）
- 中英双语界面，跟随系统语言
- 应用图标与菜单栏图标，图标由代码绘制，可在 CI 中重建

### 修复
- Apple Silicon 内置屏会被直接拒绝旋转，避免系统进入需要重启的状态
- 热键被其他应用占用时给出提示，而不是静默失效

[1.2.0]: https://github.com/ancecn/RotateMate/releases/tag/v1.2.0
[1.1.0]: https://github.com/ancecn/RotateMate/releases/tag/v1.1.0
[1.0.0]: https://github.com/ancecn/RotateMate/releases/tag/v1.0.0
