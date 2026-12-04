#!/bin/bash
# Build Mole Desktop.app (ad-hoc signed) from the SwiftPM package.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG"

APP="build/Mole.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp ".build/$CONFIG/MoleApp" "$APP/Contents/MacOS/MoleApp"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Optional: vendor the Mole CLI inside the bundle.
if [ -d vendor/mole ]; then
    cp -R vendor/mole "$APP/Contents/Resources/mole"
fi

# Ad-hoc signature so the app can run locally.
codesign --force --sign - "$APP" 2>/dev/null || codesign --force --sign - --deep "$APP"

echo "built $APP"