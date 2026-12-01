#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
flutter pub get --enforce-lockfile
mkdir -p build/symbols/macos
flutter build macos --release --no-pub --obfuscate --split-debug-info=build/symbols/macos
APP_BUNDLE="build/macos/Build/Products/Release/dont_forget.app"
APP_FRAMEWORK="$APP_BUNDLE/Contents/Frameworks/App.framework"
ASSETS_DIR="$APP_FRAMEWORK/Resources/flutter_assets"
FONT_FILE="$ASSETS_DIR/fonts/MaterialIcons-Regular.otf"
if [ -f "$FONT_FILE" ]; then
  FONT_SIZE=$(wc -c < "$FONT_FILE")
  if [ "$FONT_SIZE" -ge 200000 ]; then
    echo "MaterialIcons font was not tree-shaken ($FONT_SIZE bytes)" >&2
    exit 1
  fi
fi
# Drop Windows-only tray ICO and Web-only record_web JS assets, then refresh ad-hoc seals.
rm -f "$ASSETS_DIR/assets/app_icon.ico"
rm -rf "$ASSETS_DIR/packages/record_web"
rmdir "$ASSETS_DIR/packages" 2>/dev/null || true
codesign --force --sign - "$APP_FRAMEWORK"
codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"
python3 scripts/package_artifacts.py --platform macos
