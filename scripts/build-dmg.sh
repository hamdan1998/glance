#!/usr/bin/env bash
set -euo pipefail

# Builds a release-ready Glance.app + styled drag-to-Applications DMG + ZIP + SHA256SUMS.txt
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${GLANCE_VERSION:-1.1.1}"
APP_NAME="Glance"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
RELEASE_DIR="$ROOT_DIR/dist/release"
STAGING_DIR="$ROOT_DIR/.build/dmg-staging"
BG_PNG="$ROOT_DIR/.build/dmg-background.png"
RW_DMG="$ROOT_DIR/.build/${APP_NAME}-rw.dmg"

# 1. Build signed Glance.app (Universal arm64 + x86_64 if supported, else native)
GLANCE_VERSION="$VERSION" "$ROOT_DIR/scripts/build-app.sh"

# Detect actual built architecture tag for clean release artifact filenames
ARCH_INFO="$(lipo -archs "$APP_BUNDLE/Contents/MacOS/Glance" 2>/dev/null || uname -m)"
if [[ "$ARCH_INFO" == *"arm64"* && "$ARCH_INFO" == *"x86_64"* ]]; then
  ARCH_TAG="universal"
elif [[ "$ARCH_INFO" == *"arm64"* ]]; then
  ARCH_TAG="arm64"
else
  ARCH_TAG="x86_64"
fi

FINAL_DMG="$RELEASE_DIR/${APP_NAME}-v${VERSION}-macOS-${ARCH_TAG}.dmg"
FINAL_ZIP="$RELEASE_DIR/${APP_NAME}-v${VERSION}-macOS-${ARCH_TAG}.zip"
CHECKSUMS="$RELEASE_DIR/SHA256SUMS.txt"

echo "▶ Preparing release artifacts (${ARCH_TAG})…"
rm -rf "$RELEASE_DIR" "$STAGING_DIR" "$RW_DMG"
mkdir -p "$RELEASE_DIR" "$STAGING_DIR/.background"

# Generate Retina DMG installer background
swift "$ROOT_DIR/scripts/generate-dmg-bg.swift" "$BG_PNG"
cp "$BG_PNG" "$STAGING_DIR/.background/background.png"

# Stage Glance.app + /Applications symlink
cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "▶ Creating writable DMG image…"
hdiutil create \
  -srcfolder "$STAGING_DIR" \
  -volname "$APP_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -ov \
  "$RW_DMG" >/dev/null

# Attach and style Finder DMG layout cleanly (best-effort if headless CI)
MOUNT_PLIST="$(hdiutil attach -readwrite -noverify -noautoopen -plist "$RW_DMG" 2>/dev/null || true)"
read -r DEVICE MOUNT_POINT < <(
  python3 - "$MOUNT_PLIST" <<'PY' || true
import plistlib, sys
raw = sys.argv[1].encode()
try:
    data = plistlib.loads(raw)
    for ent in data.get("system-entities", []):
        mp = ent.get("mount-point")
        dev = ent.get("dev-entry")
        if mp and dev:
            print(dev, mp)
            break
except Exception:
    pass
PY
)
DEVICE="${DEVICE:-}"
MOUNT_POINT="${MOUNT_POINT:-}"

if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
  echo "▶ Styling Finder DMG layout at ${MOUNT_POINT}…"
  osascript <<EOF 2>/dev/null || true
tell application "Finder"
    tell disk "${APP_NAME}"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {160, 140, 800, 540}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 104
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"
        set position of item "${APP_NAME}.app" of container window to {175, 220}
        set position of item "Applications" of container window to {465, 220}
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
  sync
  sleep 1
  hdiutil detach "$DEVICE" -quiet 2>/dev/null || hdiutil detach "$DEVICE" -force -quiet 2>/dev/null || true
fi

echo "▶ Compressing final release DMG…"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$FINAL_DMG" >/dev/null
rm -f "$RW_DMG"

echo "▶ Creating companion ZIP archive…"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$FINAL_ZIP"

echo "▶ Generating SHA256SUMS.txt…"
(
  cd "$RELEASE_DIR"
  shasum -a 256 "$(basename "$FINAL_DMG")" "$(basename "$FINAL_ZIP")" > "$CHECKSUMS"
)

echo "✅ Release artifacts ready in $RELEASE_DIR:"
ls -lh "$RELEASE_DIR"
cat "$CHECKSUMS"
