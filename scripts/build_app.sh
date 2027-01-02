#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="NotchForge"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "==> Building $APP_NAME (release)..."
swift build --disable-sandbox -c release

BIN_PATH="$(swift build --disable-sandbox -c release --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Generating app icon..."
rm -rf "$BUILD_DIR/$APP_NAME.iconset" "$BUILD_DIR/icon_1024.png" "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

swift "$ROOT_DIR/scripts/generate_icon.swift" "$RESOURCES/AppIcon.icns"

echo "==> Assembling $APP_BUNDLE..."
cp "$BIN_PATH" "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"

cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>tr</string>
    <key>CFBundleExecutable</key>
    <string>NotchForge</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.notchforge.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchForge</string>
    <key>CFBundleDisplayName</key>
    <string>NotchForge</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCameraUsageDescription</key>
    <string>NotchForge uses the camera solely for the quick mirror tab inside the Dynamic Island while that tab is open.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>NotchForge reads and controls microphone mute state.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>NotchForge uses per-app audio capture to provide independent volume and mute controls in the audio mixer.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>NotchForge reads Now Playing track metadata and controls volume for Spotify and Apple Music when enabled.</string>
</dict>
</plist>
EOF

ENTITLEMENTS="$ROOT_DIR/scripts/NotchForge.entitlements"
LOCAL_IDENTITY="NotchForge Local Signing"
SIGN_KC="$HOME/Library/Keychains/notchforge-signing.keychain-db"
SIGN_KCPASS="notchforge-signing"

can_use_local_identity() {
    local probe signed=1
    security unlock-keychain -p "$SIGN_KCPASS" "$SIGN_KC" 2>/dev/null || true
    probe="$(mktemp)"
    cp /bin/echo "$probe"
    if /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LOCAL_IDENTITY" "$probe" >/dev/null 2>&1; then
        signed=0
    fi
    rm -f "$probe"
    return $signed
}

if can_use_local_identity; then
    echo "==> Signing $APP_BUNDLE with '$LOCAL_IDENTITY'..."
    /usr/bin/codesign --force --deep --strip-disallowed-xattrs \
        --identifier com.notchforge.app \
        --entitlements "$ENTITLEMENTS" \
        --sign "$LOCAL_IDENTITY" "$APP_BUNDLE"
else
    echo "==> Ad-hoc signing $APP_BUNDLE (run scripts/setup_signing.sh for persistent permissions)..."
    /usr/bin/codesign --force --deep --strip-disallowed-xattrs \
        --identifier com.notchforge.app \
        --entitlements "$ENTITLEMENTS" \
        --sign - "$APP_BUNDLE"
fi
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"
