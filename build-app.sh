#!/bin/bash
# Builds Zapas.app and puts it into ~/Applications. Usage: ./build-app.sh [--open | --only-build]
set -euo pipefail
cd "$(dirname "$0")"
name="Zapas"
# `ARCHS="arm64 x86_64"` makes an app for both kinds of Mac.
arch=()
for one in ${ARCHS:-}; do arch+=(--arch "$one"); done
swift build -c release -j "${JOBS:-6}" ${arch[@]+"${arch[@]}"}
products="$(swift build -c release ${arch[@]+"${arch[@]}"} --show-bin-path)"
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Zapas" "$app/Contents/MacOS/Zapas"
# Sparkle installs the updates. Its services for sandboxed apps are not needed here.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/Frameworks"
ditto "$products/Sparkle.framework" "$sparkle"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Zapas"
cp -R Resources/icons "$app/Contents/Resources/icons"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# The accent colour of the app. Made of Resources/Assets.xcassets, which needs the whole Xcode:
# xcrun actool Resources/Assets.xcassets --compile Resources --platform macosx --minimum-deployment-target 26.0 --accent-color AccentColor --output-partial-info-plist /dev/null
cp Resources/Assets.car "$app/Contents/Resources/Assets.car"
cp NOTICE "$app/Contents/Resources/NOTICE"
# macOS learns the languages of the app from these folders. The texts themselves are in the code.
localized() {
  mkdir -p "$app/Contents/Resources/$1.lproj"
  printf 'CFBundleName = "%s";\nCFBundleDisplayName = "%s";\n' "$2" "$2" > "$app/Contents/Resources/$1.lproj/InfoPlist.strings"
}
localized en Zapas
localized uk Запас
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.mikekorotych.zapas</string>
<key>CFBundleName</key><string>Zapas</string>
<key>CFBundleDisplayName</key><string>Zapas</string>
<key>CFBundleExecutable</key><string>Zapas</string>
<key>NSAccentColorName</key><string>AccentColor</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6.2</string>
<key>CFBundleVersion</key><string>10</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSHasLocalizedDisplayName</key><true/>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>SUFeedURL</key><string>https://github.com/MikeKorotych/zapas/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>d2bJ2ywC46zbBW0OXlBXaZVmezScIViOMEzckPeySGk=</string>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
PLIST
# With a real certificate every build is the same app for the Keychain, so it does not ask about the keys again.
certificate() { security find-identity -v -p codesigning | grep "$1" | head -1 | sed -E 's/.*"([^"]+)".*/\1/' || true; }
identity="${SIGN_IDENTITY:-$(certificate 'Developer ID Application')}"
identity="${identity:-$(certificate 'Apple Development')}"
for part in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
  codesign --force --options runtime "${TIMESTAMP:---timestamp=none}" --sign "${identity:--}" "$part"
done
if [ "${1:-}" = "--only-build" ]; then exit 0; fi
installed="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
# Opened while the old copy is still quitting, the new one would not start.
pkill -x Zapas || true
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Zapas >/dev/null || break; sleep 0.3; done
# Before 1.2 the app had a Ukrainian file name.
rm -rf "$installed" "$HOME/Applications/Запас.app"
cp -R "$app" "$installed"
echo "$installed"
if [ "${1:-}" = "--open" ]; then open "$installed" || { sleep 1; open "$installed"; }; fi
