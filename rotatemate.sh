#!/bin/bash
# rotatemate.sh —— 命令行入口，包装 App 内的可执行文件
#
#   ./rotatemate.sh toggle          在设置里勾选的角度之间轮转
#   ./rotatemate.sh set 90          转到指定角度：0 / 90 / 180 / 270
#   ./rotatemate.sh next            顺时针 90°
#   ./rotatemate.sh angles 0,180    设置轮转角度
#   ./rotatemate.sh mode list       列出当前屏支持的分辨率
#   ./rotatemate.sh mode 2560x1440  切换分辨率
#   ./rotatemate.sh main external   把外接屏设为主屏
#   ./rotatemate.sh mirror on|off   镜像 / 扩展
#   ./rotatemate.sh layout save     保存整套排列（restore 恢复）
#   ./rotatemate.sh sleep on|off    阻止系统休眠
#   ./rotatemate.sh status          查看所有显示器状态
#   ./rotatemate.sh json            JSON 输出，便于被其他脚本消费
#   ./rotatemate.sh prefs           打开设置窗口
#
# 可以指定目标屏：./rotatemate.sh toggle internal / toggle 3 / toggle "External 4K"

set -uo pipefail

BIN="${ROTATEMATE_BIN:-/Applications/RotateMate.app/Contents/MacOS/RotateMate}"
if [ ! -x "$BIN" ]; then
    BIN="$(cd "$(dirname "$0")" && pwd)/RotateMate.app/Contents/MacOS/RotateMate"
fi
if [ ! -x "$BIN" ]; then
    echo "找不到 RotateMate 可执行文件；可用环境变量 ROTATEMATE_BIN 指定路径" >&2
    exit 127
fi

exec "$BIN" "$@"
