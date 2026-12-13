#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NotchIsland"
BUILD_DIR="$PROJECT_DIR/build"
CACHE_DIR="/tmp/notchisland-module-cache"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"

mkdir -p "$BUILD_DIR" "$CACHE_DIR"
export CLANG_MODULE_CACHE_PATH="$CACHE_DIR"
export TMPDIR="/tmp"

SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"

echo "==> 1. 使用 SwiftPM 编译 Release 可执行文件 ($ARCH)..."
swift build \
    --disable-sandbox \
    --package-path "$PROJECT_DIR" \
    -c release \
    --scratch-path "$PROJECT_DIR/.build"

BIN_PATH="$PROJECT_DIR/.build/release/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "错误：未找到 Release 可执行文件 $BIN_PATH" >&2
    exit 1
fi

echo "==> 2. 组装 $APP_NAME.app 目录结构..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR/MediaRemote" "$FRAMEWORKS_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

echo "==> 3. 嵌入 MediaRemoteAdapter 资源与框架..."
cp -f "$PROJECT_DIR/Resources/MediaRemote/mediaremote-adapter.pl" "$RESOURCES_DIR/MediaRemote/"
chmod +x "$RESOURCES_DIR/MediaRemote/mediaremote-adapter.pl"
cp -R "$PROJECT_DIR/Resources/MediaRemote/MediaRemoteAdapter.framework" "$FRAMEWORKS_DIR/"

echo "==> 4. 生成应用图标..."
TMP_ICON_DIR="$BUILD_DIR/icon_tmp"
rm -rf "$TMP_ICON_DIR"
mkdir -p "$TMP_ICON_DIR"
ICON_GEN_BIN="$TMP_ICON_DIR/gen_icon"

swiftc \
    -target "${ARCH}-apple-macosx14.0" \
    -sdk "$SDK_PATH" \
    -module-cache-path "$CACHE_DIR" \
    -framework AppKit \
    "$PROJECT_DIR/Scripts/generate_icon.swift" \
    -o "$ICON_GEN_BIN"

"$ICON_GEN_BIN" "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$TMP_ICON_DIR"

echo "==> 5. 写入 Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>NotchIsland</string>
    <key>CFBundleExecutable</key>
    <string>NotchIsland</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.notchisland.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchIsland</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>NotchIsland 需要通过 Apple Events 读取和控制 Apple Music 与 Spotify 的播放状态。</string>
</dict>
</plist>
EOF

cp "$PROJECT_DIR/THIRD_PARTY_LICENSES.md" "$RESOURCES_DIR/"

echo "==> 6. 执行本地 Ad-hoc 深度签名与校验..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> 构建完成：$APP_BUNDLE"
