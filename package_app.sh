#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo "🚀 [1/4] 正在以 Release 优化模式编译 ClaudeDog..."
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift build -c release --disable-sandbox

APP_DIR="ClaudeDog.app"
ICONSET_DIR="/tmp/ClaudeDogAppIcon.iconset"

# Logo 源文件:优先根目录 Logo.png,其次内置资源与 docs 中的副本
LOGO_SRC="Logo.png"
if [ ! -f "$LOGO_SRC" ]; then
    if [ -f "Sources/ClaudeDog/Resources/Logo.png" ]; then
        LOGO_SRC="Sources/ClaudeDog/Resources/Logo.png"
    elif [ -f "docs/images/Logo.png" ]; then
        LOGO_SRC="docs/images/Logo.png"
    fi
fi

echo "🎨 [2/4] 正在从 $LOGO_SRC 生成 macOS 高清多尺寸图标 (AppIcon.icns)..."
rm -rf "$ICONSET_DIR" "$APP_DIR"
mkdir -p "$ICONSET_DIR" "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

sips -z 16 16     "$LOGO_SRC" --out "$ICONSET_DIR/icon_16x16.png"      >/dev/null
sips -z 32 32     "$LOGO_SRC" --out "$ICONSET_DIR/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     "$LOGO_SRC" --out "$ICONSET_DIR/icon_32x32.png"      >/dev/null
sips -z 64 64     "$LOGO_SRC" --out "$ICONSET_DIR/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   "$LOGO_SRC" --out "$ICONSET_DIR/icon_128x128.png"    >/dev/null
sips -z 256 256   "$LOGO_SRC" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$LOGO_SRC" --out "$ICONSET_DIR/icon_256x256.png"    >/dev/null
sips -z 512 512   "$LOGO_SRC" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$LOGO_SRC" --out "$ICONSET_DIR/icon_512x512.png"    >/dev/null
sips -z 1024 1024 "$LOGO_SRC" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null

iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "📦 [3/4] 正在组装 ClaudeDog.app 应用包..."
cp .build/release/ClaudeDog "$APP_DIR/Contents/MacOS/ClaudeDog"
chmod +x "$APP_DIR/Contents/MacOS/ClaudeDog"
cp "$LOGO_SRC" "$APP_DIR/Contents/Resources/Logo.png"

if [ -d ".build/release/ClaudeDog_ClaudeDog.bundle" ]; then
    cp -R ".build/release/ClaudeDog_ClaudeDog.bundle" "$APP_DIR/Contents/Resources/"
fi

cat > "$APP_DIR/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>ClaudeDog</string>
    <key>CFBundleExecutable</key>
    <string>ClaudeDog</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lovewcc.claudedog</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>ClaudeDog</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.4.1</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "🔏 [4/4] 正在执行本地 Ad-hoc 签名并刷新图标缓存..."
codesign --force --deep --sign - "$APP_DIR" 2>/dev/null || true
touch "$APP_DIR"

echo "✅ 打包完成: $(pwd)/$APP_DIR"
