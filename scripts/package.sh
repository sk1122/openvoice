#!/bin/bash
# Build release artifacts into build/release:
#   OpenVoice-macos-arm64.zip   used by get.sh
#   OpenVoice-macos-arm64.dmg   drag-to-Applications disk image
#   SHA256SUMS
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
OUT="build/release"
rm -rf "$OUT"
mkdir -p "$OUT/stage"

DEST="$PWD/$OUT/stage" OPENVOICE_NO_LAUNCH=1 ./install.sh
APP="$OUT/stage/OpenVoice.app"
codesign --verify --strict "$APP"

ditto -c -k --keepParent "$APP" "$OUT/OpenVoice-macos-arm64.zip"

mkdir -p "$OUT/dmg"
cp -R "$APP" "$OUT/dmg/OpenVoice.app"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -volname "OpenVoice $VERSION" -srcfolder "$OUT/dmg" -fs HFS+ -format UDZO -ov "$OUT/OpenVoice-macos-arm64.dmg" >/dev/null
rm -rf "$OUT/dmg" "$OUT/stage"

(cd "$OUT" && shasum -a 256 OpenVoice-macos-arm64.zip OpenVoice-macos-arm64.dmg > SHA256SUMS)
echo "Built OpenVoice $VERSION:"
ls -lh "$OUT"
