#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DEST="/Applications/NotchForge.app"
BUNDLE_ID="com.notchforge.app"
LOCAL_IDENTITY="NotchForge Local Signing"
SIGN_KC="$HOME/Library/Keychains/notchforge-signing.keychain-db"
SIGN_KCPASS="notchforge-signing"
ENTITLEMENTS="$ROOT_DIR/scripts/NotchForge.entitlements"
MARKER="$HOME/Library/Application Support/NotchForge/.signed_local_v1"

if [[ -x "$ROOT_DIR/scripts/setup_signing.sh" ]]; then
    "$ROOT_DIR/scripts/setup_signing.sh" || echo "==> Warning: local signing setup failed; falling back to ad-hoc."
fi

"$ROOT_DIR/scripts/build_app.sh"

PREV_WAS_ADHOC=0
if [[ -d "$APP_DEST" ]]; then
    if /usr/bin/codesign -dv "$APP_DEST" 2>&1 | grep -q "Signature=adhoc"; then
        PREV_WAS_ADHOC=1
    fi
fi

echo "==> Installing to $APP_DEST..."
killall NotchForge 2>/dev/null || true
sleep 0.5
rm -rf "$APP_DEST"
ditto --noextattr --noqtn "$ROOT_DIR/build/NotchForge.app" "$APP_DEST"
xattr -cr "$APP_DEST" 2>/dev/null || true

security unlock-keychain -p "$SIGN_KCPASS" "$SIGN_KC" 2>/dev/null || true
USING_LOCAL=0
if /usr/bin/codesign --force --deep --strip-disallowed-xattrs \
    --identifier "$BUNDLE_ID" \
    --entitlements "$ENTITLEMENTS" \
    --sign "$LOCAL_IDENTITY" "$APP_DEST" 2>/dev/null; then
    USING_LOCAL=1
else
    /usr/bin/codesign --force --deep --strip-disallowed-xattrs \
        --identifier "$BUNDLE_ID" \
        --entitlements "$ENTITLEMENTS" \
        --sign - "$APP_DEST"
fi
/usr/bin/codesign --verify --deep --strict "$APP_DEST"

if (( USING_LOCAL )) && { (( PREV_WAS_ADHOC )) || [[ ! -f "$MARKER" ]]; }; then
    echo "==> Migrating from ad-hoc signature to '$LOCAL_IDENTITY'..."
    echo "==> Resetting stale AudioCapture permission so macOS can prompt cleanly..."
    /usr/bin/tccutil reset AudioCapture "$BUNDLE_ID" 2>/dev/null || true
    mkdir -p "$(dirname "$MARKER")"
    touch "$MARKER"
fi

echo "==> Launching $APP_DEST..."
open "$APP_DEST"
if (( USING_LOCAL )); then
    echo "==> Done! Signed with persistent identity '$LOCAL_IDENTITY'. Future updates keep macOS permissions."
else
    echo "==> Done! Signed ad-hoc. If permissions stop working after updating, toggle NotchForge OFF and back ON in System Settings > Privacy & Security."
fi
