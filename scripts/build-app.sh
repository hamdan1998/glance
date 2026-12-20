#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Glance"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
BIN_DIR="$RES_DIR/bin"
ICONSET_DIR="$ROOT_DIR/.build/AppIcon.iconset"

VERSION="${GLANCE_VERSION:-1.2.1}"
BUILD_NUM="${GLANCE_BUILD:-7}"
BUNDLE_ID="${GLANCE_BUNDLE_ID:-app.glance.mac}"
CODESIGN_ID="${CODESIGN_IDENTITY:--}"
UNIVERSAL="${GLANCE_UNIVERSAL:-1}"

echo "▶ Building ${APP_NAME} v${VERSION} (release)…"
cd "$ROOT_DIR"

if [[ "$UNIVERSAL" == "1" ]] && swift build -c release --arch arm64 --arch x86_64 2>/dev/null; then
  EXEC_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Glance"
  echo "  ✓ Built Universal Binary (Apple Silicon + Intel)"
else
  swift build -c release
  EXEC_PATH="$(swift build -c release --show-bin-path)/Glance"
  echo "  ✓ Built Native Binary ($(uname -m))"
fi

if [[ ! -f "$EXEC_PATH" ]]; then
  echo "Error: compiled binary not found at $EXEC_PATH" >&2
  exit 1
fi

echo "▶ Generating Retina macOS AppIcon.icns…"
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICONSET_DIR"

echo "▶ Assembling ${APP_NAME}.app bundle…"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$BIN_DIR"
cp "$EXEC_PATH" "$MACOS_DIR/Glance"
chmod +x "$MACOS_DIR/Glance"

iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"

# Bundle official adb and scrcpy-server v5.1
if [[ ! -x "$ROOT_DIR/Resources/bin/adb" || ! -f "$ROOT_DIR/Resources/bin/scrcpy-server" ]]; then
  echo "Error: Resources/bin/adb or scrcpy-server missing. Run ./scripts/fetch-tools.sh first." >&2
  exit 1
fi
cp "$ROOT_DIR/Resources/bin/adb" "$BIN_DIR/adb"
cp "$ROOT_DIR/Resources/bin/scrcpy-server" "$BIN_DIR/scrcpy-server"
[[ -f "$ROOT_DIR/Resources/bin/glance-indicator.jar" ]] && cp "$ROOT_DIR/Resources/bin/glance-indicator.jar" "$BIN_DIR/glance-indicator.jar"
[[ -f "$ROOT_DIR/Resources/bin/SCRCPY-LICENSE" ]] && cp "$ROOT_DIR/Resources/bin/SCRCPY-LICENSE" "$BIN_DIR/SCRCPY-LICENSE"
chmod +x "$BIN_DIR/adb"

cat > "$CONTENTS/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Glance</string>
    <key>CFBundleExecutable</key>
    <string>Glance</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Glance</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Glance uses your local Wi-Fi network to discover and wirelessly mirror your Android device.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

echo "▶ Code signing ${APP_NAME}.app (identity: ${CODESIGN_ID})…"
if [[ "$CODESIGN_ID" == "-" ]]; then
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_ID" "$APP_BUNDLE"
fi

echo "✅ Built self-contained app bundle at:"
echo "   $APP_BUNDLE"
