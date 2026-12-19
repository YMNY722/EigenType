#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
target=.build/Distribution
mkdir -p "$target" Release
version=$(plutil -extract CFBundleShortVersionString raw Assets/Center/Info.plist)
release="Release/Zhici-$version-macOS-arm64.dmg"
ditto --norsrc --noextattr --noacl ".build/知词拼音.app" "$target/知词拼音.app"
codesign --verify --strict --deep "$target/知词拼音.app"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "知词拼音" -srcfolder "$target" "$release"
codesign --force --sign - "$release"
echo "$release"
