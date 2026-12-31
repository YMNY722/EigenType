#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
app=".build/EigenType.app/Contents"
mkdir -p "$app/"{MacOS,Resources}
cp Assets/Center/Info.plist "$app/"
cp .build/AppIcon.icns .build/Input.zip "$app/Resources/"
cp -R Vendor/Licenses "$app/Resources/"
cp LICENSE "$app/Resources/Licenses/EigenType-GPL.txt"
swiftc -target "arm64-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -file-prefix-map "$PWD=." -O -whole-module-optimization Sources/Core/*.swift Sources/Input/{Motion,CandidateGlass,CandidateView,MathSymbols}.swift Sources/Center/*.swift -o "$app/MacOS/EigenType"
codesign --force --sign - ".build/EigenType.app"
codesign --verify --deep --strict ".build/EigenType.app"
