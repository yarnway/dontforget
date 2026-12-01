#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
flutter pub get --enforce-lockfile
share_test="$(mktemp -d)"
trap 'rm -f "$share_test/share-test"; rmdir "$share_test"' EXIT
xcrun swiftc -swift-version 5 ios/Shared/ShareHandoff.swift scripts/tests/ios_share_handoff_smoke.swift -o "$share_test/share-test"
"$share_test/share-test"
mkdir -p build/symbols/ios
flutter build ipa --release --no-codesign --no-pub --obfuscate --split-debug-info=build/symbols/ios
IOS_ASSETS="build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app/Frameworks/App.framework/flutter_assets"
if [ -d "$IOS_ASSETS" ]; then
  rm -f "$IOS_ASSETS/assets/app_icon.ico"
  rm -rf "$IOS_ASSETS/packages/record_web"
  rmdir "$IOS_ASSETS/packages" 2>/dev/null || true
fi
python3 scripts/package_artifacts.py --platform ios
