#!/usr/bin/env bash
# Builds build/Bezel.app.
#   ./scripts/build-app.sh              native architecture (works with Command Line Tools)
#   ./scripts/build-app.sh --universal  Apple Silicon + Intel (needs full Xcode)
# Set VERSION=1.2.3 to stamp the version.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [[ "${1:-}" == "--universal" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/Bezel.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Bezel" "$APP/Contents/MacOS/Bezel"
cp Support/Info.plist "$APP/Contents/Info.plist"
if [[ -f Support/AppIcon.icns ]]; then
  cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

# Ad-hoc signature, so macOS accepts the bundle on Apple Silicon.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
