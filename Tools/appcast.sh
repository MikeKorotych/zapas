#!/bin/bash
# appcast.sh <app> <disk image or zip> <notes.md> [address of the file]: writes appcast.xml next to the file.
# The apps out there read it to learn about the new version. Both the file and the feed are signed with the key from the
# Keychain, account com.mikekorotych.zapas. Without that key nobody gets updates any more, so keep a copy of it.
set -euo pipefail
app="$1" file="$2" notes="$3"
tools="$(cd "$(dirname "$0")/.." && pwd)/.build/artifacts/sparkle/Sparkle/bin" account="com.mikekorotych.zapas"
of() { plutil -extract "$1" raw "$app/Contents/Info.plist"; }
version="$(of CFBundleShortVersionString)" out="$(dirname "$file")/appcast.xml"
address="${4:-https://github.com/MikeKorotych/zapas/releases/download/v$version/$(basename "$file")}"
grep -q '^- ' "$notes" || { echo "No list of news in $notes"; exit 1; }
if grep -q ']]>' "$notes"; then echo "]]> cannot stand in $notes"; exit 1; fi
signature="$("$tools/sign_update" --account "$account" "$file")"
cat > "$out" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Zapas</title>
    <sparkle:bundleIdentifier>$(of CFBundleIdentifier)</sparkle:bundleIdentifier>
    <item>
      <title>Zapas $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$(of CFBundleVersion)</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(of LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <description sparkle:format="plain-text"><![CDATA[$(cat "$notes")]]></description>
      <enclosure url="$address" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
XML
"$tools/sign_update" --account "$account" "$out" >/dev/null
"$tools/sign_update" --account "$account" --verify "$out"
echo "$out"
