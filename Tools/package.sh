#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
target=.build/EigenType-Distribution
mkdir -p "$target" Release
version=$(plutil -extract CFBundleShortVersionString raw Assets/Center/Info.plist)
release="Release/EigenType-$version-macOS-arm64.dmg"
ditto --norsrc --noextattr --noacl ".build/EigenType.app" "$target/EigenType.app"
codesign --verify --strict --deep "$target/EigenType.app"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "EigenType" -srcfolder "$target" "$release"
codesign --force --sign - "$release"
echo "$release"
