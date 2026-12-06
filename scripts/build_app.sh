#!/bin/zsh
# Builds "XM5 Studio.app" (release) into ./build and ad-hoc signs it.
#   scripts/build_app.sh            build
#   scripts/build_app.sh --install  build and copy to /Applications
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build_app.sh   sign with a real identity
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/XM5 Studio.app"
swift build -c release --product XM5Studio
BIN="$(swift build -c release --show-bin-path)/XM5Studio"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/XM5Studio"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f build/AppIcon.icns ]]; then
  rm -rf build/AppIcon.iconset
  swift scripts/make_icon.swift build/AppIcon.iconset >/dev/null
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signing is enough to run locally. Note: macOS ties the System Audio Recording
# permission to the signature, so each ad-hoc rebuild may ask for permission again.
IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --options runtime --timestamp=none --entitlements Resources/XM5Studio.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/XM5 Studio.app"
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/XM5 Studio.app"
fi
