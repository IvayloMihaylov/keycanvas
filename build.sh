#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
#  build.sh — turns the Swift files in Sources/ into build/KeyCanvas.app
#  Usage:  bash build.sh
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="KeyCanvas"
APP="build/$APP_NAME.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "The Swift compiler is missing. Install Apple's free Command Line Tools with:"
    echo "    xcode-select --install"
    echo "then run this script again."
    exit 1
fi

echo "1/4  Cleaning old build…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "2/4  Compiling Swift sources…"
# Oldest macOS the app is allowed to run on. Stated explicitly so the compiler
# cannot stamp the app as needing a newer macOS than the one installed.
MIN_MACOS="13.0"
xcrun swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos$MIN_MACOS" \
    -o "$APP/Contents/MacOS/$APP_NAME" Sources/*.swift

echo "3/4  Assembling the app bundle…"
cp Info.plist "$APP/Contents/Info.plist"
if [ -f AppIcon.icns ]; then
    cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
xattr -cr "$APP" 2>/dev/null || true

echo "4/4  Signing (local ad-hoc signature, needed for the microphone prompt)…"
codesign --force --sign - "$APP"

echo
echo "Done: $(pwd)/$APP"
echo "Drag it to your Desktop or Applications folder, then double-click to launch."
echo "Quit with Cmd+Q (or Esc twice quickly)."
if [ "${1:-}" != "--quiet" ]; then
    open -R "$APP" 2>/dev/null || true
fi
