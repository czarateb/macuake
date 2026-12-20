#!/usr/bin/env bash
set -euo pipefail

# Build a release Macuake.app and install it to /Applications.
# Usage: ./scripts/build-install.sh
#
# Installs as Macuake_dev.app so it doesn't overwrite an official Macuake.app.
# Override with INSTALL_NAME=Whatever ./scripts/build-install.sh
#
# Signing is ad-hoc by default. To sign with your own certificate:
#   SIGNING_IDENTITY="Developer ID Application: ..." ./scripts/build-install.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_BUNDLE="$PROJECT_ROOT/build/Macuake.app"
ENTITLEMENTS="$PROJECT_ROOT/Macuake/Resources/Macuake.entitlements"
INSTALL_NAME="${INSTALL_NAME:-Macuake_dev}"
INSTALL_PATH="/Applications/${INSTALL_NAME}.app"

# Build + assemble + ad-hoc sign (shared with the dev loop)
"$SCRIPT_DIR/dev-run.sh" --release --no-launch

if [ -n "${SIGNING_IDENTITY:-}" ]; then
    echo "==> Re-signing with: $SIGNING_IDENTITY"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime \
        --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
fi
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Installing to $INSTALL_PATH..."
pkill -f "$INSTALL_PATH/Contents/MacOS/" 2>/dev/null || true
sleep 0.3
rm -rf "$INSTALL_PATH"
cp -R "$APP_BUNDLE" "$INSTALL_PATH"
echo "Done: $INSTALL_PATH"
