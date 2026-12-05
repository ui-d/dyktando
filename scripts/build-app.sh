#!/bin/bash
# Builds Dyktando.app, signs it with the stable Apple Development identity, and installs it
# to /Applications. Never signs ad hoc: Accessibility permission is tied to the signature.
#
# Usage: scripts/build-app.sh [--no-install]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Dyktando"
BUNDLE="$ROOT/build/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"
IDENTITY_NAME="${DYKTANDO_SIGN_IDENTITY:-Apple Development}"

INSTALL=1
if [[ "${1:-}" == "--no-install" ]]; then
    INSTALL=0
fi

IDENTITY_HASH="$(security find-identity -v -p codesigning | awk -v name="$IDENTITY_NAME" 'index($0, "\"" name) { print $2; exit }')"
if [[ -z "$IDENTITY_HASH" ]]; then
    echo "error: no valid \"$IDENTITY_NAME\" code-signing identity found." >&2
    echo "Create one in Xcode → Settings → Accounts → Manage Certificates, then re-run." >&2
    exit 1
fi

cd "$ROOT"
swift build -c release --product "$APP_NAME"
BINARY="$(swift build -c release --show-bin-path)/$APP_NAME"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BINARY" "$BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$BUNDLE/Contents/Info.plist"

codesign --force --options runtime --timestamp=none \
    --entitlements "$ROOT/Resources/$APP_NAME.entitlements" \
    --sign "$IDENTITY_HASH" "$BUNDLE"
codesign --verify --strict "$BUNDLE"
echo "Signed: $BUNDLE"
codesign -dv "$BUNDLE" 2>&1 | grep -E '^(Identifier|TeamIdentifier)='

if [[ "$INSTALL" -eq 1 ]]; then
    if pgrep -x "$APP_NAME" >/dev/null; then
        echo "Quitting the running ${APP_NAME}..."
        pkill -x "$APP_NAME" || true
        sleep 1
    fi
    rm -rf "$INSTALL_PATH"
    ditto "$BUNDLE" "$INSTALL_PATH"
    codesign --verify --strict "$INSTALL_PATH"
    echo "Installed: $INSTALL_PATH"
fi
