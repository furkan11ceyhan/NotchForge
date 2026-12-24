#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT_DIR/scripts/build_app.sh"

echo "==> Installing to /Applications/NotchForge.app..."
killall NotchForge 2>/dev/null || true
sleep 0.5
rm -rf /Applications/NotchForge.app
cp -R "$ROOT_DIR/build/NotchForge.app" /Applications/NotchForge.app
xattr -cr /Applications/NotchForge.app
codesign --verify --deep --strict /Applications/NotchForge.app

echo "==> Launching /Applications/NotchForge.app..."
open /Applications/NotchForge.app
echo "==> Done! If Accessibility was previously enabled, toggle NotchForge OFF and back ON in System Settings > Privacy & Security > Accessibility."
