#!/bin/bash
# publish.sh: puts the version that release.sh has made on GitHub. Everyone's copy sees it within an hour.
# Run it on main with everything committed. The release goes first: the feed must not name a file that is not there yet.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw build/Zapas.app/Contents/Info.plist)"
image="build/Zapas-$version.dmg"
[ "$(git branch --show-current)" = main ] && [ -z "$(git status --porcelain)" ] || { echo "Commit everything on main first"; exit 1; }
grep -q "<sparkle:shortVersionString>$version<" build/appcast.xml || { echo "build/appcast.xml is of another version"; exit 1; }
git push origin main:main
gh release create "v$version" "$image" build/appcast.xml --target "$(git rev-parse HEAD)" --title "Zapas $version" --notes-file "notes/$version.md"
cp build/appcast.xml appcast.xml
git add appcast.xml
git commit -q -m "Feed: $version"
git push origin main:main
# The Homebrew cask names the version too. The tap is its own repository, next to this one.
if [ -x ../homebrew-tap/bump.sh ]; then ../homebrew-tap/bump.sh zapas "$version" "$PWD/$image"; fi
