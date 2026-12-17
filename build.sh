#!/bin/bash
# 构建脚本：编译二进制并打包成 RotateMate.app
#
#   ./build.sh              生成 RotateMate.app
#   ./build.sh --install    额外覆盖安装到 /Applications 并重启（会移除旧的 DisplayRotate.app）
#   ./build.sh --package    额外打出发布用的 zip
#
# 依赖：Xcode Command Line Tools（swiftc、iconutil、codesign、lipo）

set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="RotateMate"
APP="${APP_NAME}.app"
BUNDLE_ID="io.github.ancecn.RotateMate"
LEGACY_APP="DisplayRotate.app"
VERSION="$(cat VERSION 2>/dev/null || echo 1.1.0)"
DEPLOY_TARGET="13.0"
BUILD_DIR="build"

mkdir -p "$BUILD_DIR" "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 图标：缺了就现场生成（源码可控，CI 里也能重建）
if [ ! -f "$BUILD_DIR/AppIcon.icns" ]; then
    echo "==> 生成图标"
    swift tools/make_icon.swift build
    iconutil -c icns "$BUILD_DIR/AppIcon.iconset" -o "$BUILD_DIR/AppIcon.icns"
fi
cp "$BUILD_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

echo "==> 编译"
# 本机只有 Command Line Tools 时，x86_64 的 Swift 兼容库可能缺失；
# 这种情况下退化为单架构构建，发布用的通用二进制交给 GitHub Actions（跑在完整 Xcode 上）。
BUILT_ARCHS=()
for arch in arm64 x86_64; do
    if swiftc -O -swift-version 5 \
        -target "${arch}-apple-macos${DEPLOY_TARGET}" \
        -o "$BUILD_DIR/${APP_NAME}-${arch}" \
        RotateMate.swift \
        -framework AppKit -framework Carbon 2>"$BUILD_DIR/${arch}.log"; then
        BUILT_ARCHS+=("$arch")
        echo "    ${arch} 编译成功"
    else
        echo "    ${arch} 编译失败（详见 $BUILD_DIR/${arch}.log）"
    fi
done

if [ ${#BUILT_ARCHS[@]} -eq 0 ]; then
    echo "两种架构都编译失败，请检查 Xcode Command Line Tools" >&2
    exit 1
fi

echo "==> 合成二进制（${BUILT_ARCHS[*]}）"
BINARIES=()
for arch in "${BUILT_ARCHS[@]}"; do
    BINARIES+=("$BUILD_DIR/${APP_NAME}-${arch}")
done
lipo -create -output "$APP/Contents/MacOS/${APP_NAME}" "${BINARIES[@]}"
if [ ${#BUILT_ARCHS[@]} -eq 1 ]; then
    echo "    注意：当前工具链只支持 ${BUILT_ARCHS[0]}，已生成单架构版本"
fi

echo "==> 解析仓库地址"
REPO_URL="${REPO_URL:-}"
if [ -z "$REPO_URL" ]; then
    REPO_URL="$(git remote get-url origin 2>/dev/null \
        | sed -e 's#^git@github.com:#https://github.com/#' -e 's#\.git$##' || true)"
fi
[ -z "$REPO_URL" ] && REPO_URL="https://github.com/ancecn/RotateMate"
echo "    $REPO_URL"

echo "==> 写入 Info.plist"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>${DEPLOY_TARGET}</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>RMRepositoryURL</key><string>${REPO_URL}</string>
</dict>
</plist>
PLIST

echo "==> 本地签名（ad-hoc）"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "   签名跳过（不影响本机运行）"

echo "完成：$(pwd)/$APP"

for option in "$@"; do
    case "$option" in
        --install)
            echo "==> 安装到 /Applications"
            pkill -f "/Applications/${APP}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
            pkill -f "/Applications/${LEGACY_APP}/Contents/MacOS/DisplayRotate" 2>/dev/null || true
            sleep 1
            rm -rf "/Applications/${APP}"
            cp -R "$APP" /Applications/
            codesign --force --deep --sign - "/Applications/${APP}" >/dev/null 2>&1 || true
            # 旧版本改名前的残留：删掉应用本体与其登录项，避免两个菜单栏图标打架
            if [ -d "/Applications/${LEGACY_APP}" ]; then
                rm -rf "/Applications/${LEGACY_APP}"
                echo "    已移除旧版 ${LEGACY_APP}"
            fi
            rm -f "$HOME/Library/LaunchAgents/com.local.DisplayRotate.plist"
            open "/Applications/${APP}"
            echo "已安装并启动"
            ;;
        --package)
            echo "==> 打包发布 zip"
            mkdir -p dist
            rm -f "dist/${APP_NAME}-${VERSION}.zip"
            ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/${APP_NAME}-${VERSION}.zip"
            echo "已生成 dist/${APP_NAME}-${VERSION}.zip"
            ;;
    esac
done
