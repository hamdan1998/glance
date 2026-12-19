#!/usr/bin/env bash
set -euo pipefail

# Downloads official Google Android SDK Platform Tools (adb, Universal arm64 + x86_64)
# into Resources/bin/ for building Glance from source.
# Note: Resources/bin/scrcpy-server (v5.1, 720 KB) is included directly in the repository
# to guarantee exact wire-protocol compatibility with GlanceCore.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BIN_DIR="$ROOT_DIR/Resources/bin"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$BIN_DIR"

echo "▶ Checking Android Platform Tools (adb)…"
if [[ -x "$BIN_DIR/adb" && "${FORCE_FETCH:-0}" != "1" ]]; then
  echo "  ✓ Resources/bin/adb already present ($(file -b "$BIN_DIR/adb" | head -n 1))"
else
  ADB_ZIP="$TMP_DIR/platform-tools-latest-darwin.zip"
  echo "  ↓ Downloading official Google Android SDK Platform Tools for macOS…"
  curl -fsSL "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip" -o "$ADB_ZIP"
  unzip -q "$ADB_ZIP" "platform-tools/adb" "platform-tools/NOTICE.txt" -d "$TMP_DIR"
  cp "$TMP_DIR/platform-tools/adb" "$BIN_DIR/adb"
  chmod +x "$BIN_DIR/adb"
  [[ -f "$TMP_DIR/platform-tools/NOTICE.txt" ]] && cp "$TMP_DIR/platform-tools/NOTICE.txt" "$BIN_DIR/ADB-NOTICE.txt"
  echo "  ✓ Installed Resources/bin/adb"
fi

if [[ ! -f "$BIN_DIR/scrcpy-server" ]]; then
  echo "Error: Resources/bin/scrcpy-server (v5.1) is missing from the repository." >&2
  exit 1
fi

echo "✅ Tool binaries ready in $BIN_DIR"
ls -lh "$BIN_DIR"
