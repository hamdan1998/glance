#!/usr/bin/env bash
set -euo pipefail

# Compiles android-indicator/com/glance/indicator/Main.java into Resources/bin/glance-indicator.jar (DEX).
# Compile-time-only Android stubs live in android-indicator/stubs/ and are excluded from the output DEX.
# Requires JDK 11+ (JAVAC_BIN / JAVA_BIN) and Google R8/D8 jar (D8_JAR).
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_FILE="$ROOT_DIR/android-indicator/com/glance/indicator/Main.java"
STUBS_DIR="$ROOT_DIR/android-indicator/stubs"
OUT_JAR="$ROOT_DIR/Resources/bin/glance-indicator.jar"
BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

JAVAC_BIN="${JAVAC_BIN:-javac}"
JAVA_BIN="${JAVA_BIN:-java}"
D8_JAR="${D8_JAR:?Set D8_JAR to the path of r8.jar / d8.jar}"

STUB_FILES=()
while IFS= read -r f; do
  STUB_FILES+=("$f")
done < <(find "$STUBS_DIR" -name '*.java' | sort)

"$JAVAC_BIN" --release 11 -d "$BUILD_TMP" "${STUB_FILES[@]}" "$SRC_FILE"

CLASS_FILES=()
while IFS= read -r f; do
  CLASS_FILES+=("$f")
done < <(find "$BUILD_TMP/com/glance/indicator" -name '*.class' | sort)

"$JAVA_BIN" -cp "$D8_JAR" com.android.tools.r8.D8 \
  --min-api 29 \
  --output "$OUT_JAR" \
  "${CLASS_FILES[@]}"

ls -lh "$OUT_JAR"
