#!/bin/bash
# Builds «Запас.app» and puts it into ~/Applications. Usage: ./build-app.sh [--open]
set -euo pipefail
cd "$(dirname "$0")"
name="Запас"
swift build -c release -j "${JOBS:-6}"
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Zapas "$app/Contents/MacOS/Zapas"
cp -R Resources/icons "$app/Contents/Resources/icons"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp NOTICE "$app/Contents/Resources/NOTICE"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.mikekorotych.zapas</string>
<key>CFBundleName</key><string>Запас</string>
<key>CFBundleDisplayName</key><string>Запас</string>
<key>CFBundleExecutable</key><string>Zapas</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>uk</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict></plist>
PLIST
# With a real certificate every build is the same app for the Keychain, so it does not ask about the keys again.
certificate() { security find-identity -v -p codesigning | grep "$1" | head -1 | sed -E 's/.*"([^"]+)".*/\1/' || true; }
identity="${SIGN_IDENTITY:-$(certificate 'Developer ID Application')}"
identity="${identity:-$(certificate 'Apple Development')}"
codesign --force --options runtime --timestamp=none --sign "${identity:--}" "$app"
installed="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
# Opened while the old copy is still quitting, the new one would not start.
pkill -x Zapas || true
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Zapas >/dev/null || break; sleep 0.3; done
rm -rf "$installed"
cp -R "$app" "$installed"
echo "$installed"
if [ "${1:-}" = "--open" ]; then open "$installed" || { sleep 1; open "$installed"; }; fi
