#!/bin/bash
# Builds "Chamo.app" inside this folder. Installs nothing system-wide.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product Chamo
APP="build/Chamo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Chamo "$APP/Contents/MacOS/Chamo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Chamo.icns "$APP/Contents/Resources/Chamo.icns"
# Signed with a local certificate, so macOS keeps Chamo's permissions across rebuilds.
IDENTITY="Chamo Local Signing"
if ! security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
  echo "Note: no \"$IDENTITY\" certificate found. Signing ad-hoc; permissions must be granted again after this build."
  IDENTITY="-"
fi
codesign --force --sign "$IDENTITY" --identifier local.chamo.app "$APP"
echo "Built: $(pwd)/$APP"
