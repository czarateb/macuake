#!/usr/bin/env bash
set -euo pipefail

# Local dev loop: build with xcodebuild, assemble build.noindex/Macuake.app, ad-hoc sign, launch.
# Does NOT install to /Applications.
#
# Usage: ./scripts/dev-run.sh [--release] [--no-launch]
#
# Uses xcodebuild instead of `swift build` because plain SwiftPM can't load the
# SwiftUI macro plugins (#Preview, @State) needed by KeyboardShortcuts on newer SDKs.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

CONFIG="Debug"
LAUNCH=1
for arg in "$@"; do
    case "$arg" in
        --release)   CONFIG="Release" ;;
        --no-launch) LAUNCH=0 ;;
        *) echo "Unknown option: $arg"; exit 1 ;;
    esac
done

# GhosttyKit is required (gitignored, fetched separately)
if [ ! -d vendor/ghostty/macos/GhosttyKit.xcframework ]; then
    echo "==> GhosttyKit missing, fetching..."
    git submodule update --init --depth 1 vendor/ghostty
    "$SCRIPT_DIR/download-ghosttykit.sh"
fi

DERIVED="$PROJECT_ROOT/.build/xcode"
PRODUCTS="$DERIVED/Build/Products/$CONFIG"
APP="$PROJECT_ROOT/build.noindex/Macuake.app"
ENTITLEMENTS="$PROJECT_ROOT/Macuake/Resources/Macuake.entitlements"

echo "==> Building ($CONFIG)..."
set +e
xcodebuild -scheme Macuake -configuration "$CONFIG" \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$DERIVED" build > "$PROJECT_ROOT/.build/xcodebuild.log" 2>&1
STATUS=$?
set -e
if [ $STATUS -ne 0 ]; then
    grep -E "error:" "$PROJECT_ROOT/.build/xcodebuild.log" | sort -u | head -30
    echo "BUILD FAILED — full log: .build/xcodebuild.log"
    exit 1
fi

echo "==> Assembling $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$PRODUCTS/Macuake" "$APP/Contents/MacOS/Macuake"
cp Macuake/Resources/Info.plist "$APP/Contents/Info.plist"
# App icon: Icon Composer file → Assets.car (Liquid Glass on macOS 26+) + AppIcon.icns fallback.
xcrun actool Macuake/Resources/AppIcon.icon --compile "$APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon \
    --output-partial-info-plist "$PROJECT_ROOT/.build/icon-partial.plist" > /dev/null
# Only the bundles we actually depend on (the products dir can hold stale ones).
cp -R "$PRODUCTS/KeyboardShortcuts_KeyboardShortcuts.bundle" "$APP/Contents/Resources/"

# Ghostty resources dir: its shell integration (zsh/bash/fish…) reports the current
# directory and running command, which drive tab titles and cwd tracking.
mkdir -p "$APP/Contents/Resources/ghostty"
cp -R vendor/ghostty/src/shell-integration "$APP/Contents/Resources/ghostty/shell-integration"
# Ghostty points TERMINFO at <Resources>/terminfo once a resources dir is set.
# macuake pins TERM=xterm-256color, so ship the system's entry for it there.
mkdir -p "$APP/Contents/Resources/terminfo/78"
cp /usr/share/terminfo/78/xterm-256color "$APP/Contents/Resources/terminfo/78/"

echo "==> Signing (ad-hoc)..."
codesign --force --sign - --entitlements "$ENTITLEMENTS" "$APP"

if [ $LAUNCH -eq 1 ]; then
    echo "==> Restarting app..."
    # Only kill this build, not an installed official Macuake.app
    pkill -f "^$APP/Contents/MacOS/Macuake" 2>/dev/null || true
    sleep 0.5
    open "$APP"
    echo "Running. Toggle with Option+Space (menu bar icon: terminal)."
fi
echo "Done: $APP"
