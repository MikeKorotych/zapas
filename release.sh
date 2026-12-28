#!/bin/bash
# Makes build/Zapas-<version>.dmg that opens on any Mac: signed with a Developer ID and checked by Apple.
# Once before the first time: xcrun notarytool store-credentials "${NOTARY_PROFILE:-notary}" --apple-id … --team-id …
set -euo pipefail
cd "$(dirname "$0")"
name="Zapas"
app="build/$name.app"
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"([^"]+)".*/\1/')}"
[ -n "$identity" ] || { echo "No Developer ID Application certificate"; exit 1; }
ARCHS="arm64 x86_64" TIMESTAMP="--timestamp" SIGN_IDENTITY="$identity" ./build-app.sh --only-build
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
image="build/$name-$version.dmg"
[ -f "notes/$version.md" ] || { echo "No notes/$version.md"; exit 1; }

notarize() { xcrun notarytool submit "$1" --keychain-profile "${NOTARY_PROFILE:-notary}" --wait; }

if [ "${1:-}" != "--draft" ]; then
  # The app gets its own ticket, so that it also opens without a network after it has left the disk image.
  ditto -c -k --keepParent "$app" "build/$name.zip"
  notarize "build/$name.zip"
  rm "build/$name.zip"
  xcrun stapler staple "$app"
fi

folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
cp -R "$app" "$folder/"
ln -s /Applications "$folder/Applications"
rm -f "$image"
hdiutil create -quiet -volname "$name" -srcfolder "$folder" -format UDZO "$image"
codesign --force --timestamp --sign "$identity" "$image"
if [ "${1:-}" != "--draft" ]; then
  notarize "$image"
  xcrun stapler staple "$image"
  spctl --assess --type open --context context:primary-signature --verbose "$image"
fi
./Tools/appcast.sh "$app" "$image" "notes/$version.md"
shasum -a 256 "$image"
