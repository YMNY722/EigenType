#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
build=.build
app="$build/EigenTypeInput.app/Contents"
res="$app/Resources"
mkdir -p "$app/"{MacOS,Frameworks} "$res/Rime/build" "$res/zh-Hans.lproj" "$res/en.lproj"
if [[ ! -f .build/AppIcon.icns || ! -f .build/EigenTypeMark.pdf || Tools/icons.swift -nt .build/AppIcon.icns || Assets/EigenType.png -nt .build/AppIcon.icns ]]; then
  swift Tools/icons.swift
  iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns
fi
if [[ ! -f .build/dictionary/build/eigentype.table.bin ]] || [[ -n "$(find Assets/Rime Vendor/Data/cn_dicts Tools/extra_words.py Tools/dictionary.sh -newer .build/dictionary/build/eigentype.table.bin -print -quit)" ]]; then
  Tools/dictionary.sh
fi
cp Assets/Input/Info.plist "$app/"
for path in "$res" "$res/zh-Hans.lproj" "$res/en.lproj"; do cp Assets/Input/InfoPlist.strings "$path"; done
cp .build/{AppIcon.icns,EigenTypeMark.pdf} "$res/"
cp .build/dictionary/build/{default.yaml,eigentype.*} "$res/Rime/build/"
cp .build/dictionary/build/{default.yaml,eigentype.schema.yaml} "$res/Rime/"
cp -R Vendor/Licenses "$res/"
cp LICENSE "$res/Licenses/EigenType-GPL.txt"
cp Vendor/lib/librime.1.dylib "$app/Frameworks/"
python3 Tools/english.py
if [[ ! -f .build/supplement.db || Tools/supplement.py -nt .build/supplement.db ]] ||
   [[ -n "$(find Vendor/Data -newer .build/supplement.db -print -quit)" ]]; then
    python3 Tools/supplement.py
fi
if [[ ! -f .build/phonetics.db || ! -f .build/spellings.tsv || Tools/phonetics.py -nt .build/phonetics.db ]] ||
   [[ -n "$(find Vendor/Data/cn_dicts Assets/Rime/daily.dict.yaml -newer .build/phonetics.db -print -quit)" ]]; then
  python3 Tools/phonetics.py
fi
cp .build/{supplement.db,phonetics.db,spellings.tsv} "$res/"
cp .build/english.tsv Assets/{terms.txt,context.tsv,poetry.tsv} "$res/"
clang -target "arm64-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -ffile-prefix-map="$PWD=." -fobjc-arc -O2 -IVendor/include -c Sources/Input/Bridge.m -o .build/Bridge.o
swiftc -target "arm64-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -file-prefix-map "$PWD=." -O -whole-module-optimization -import-objc-header Sources/Input/Bridge.h Sources/Core/*.swift Sources/Input/*.swift .build/Bridge.o -LVendor/lib -lrime.1 -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$app/MacOS/EigenTypeInput"
codesign --force --sign - "$app/Frameworks/librime.1.dylib"
codesign --force --sign - "$build/EigenTypeInput.app"
codesign --verify --strict --deep "$build/EigenTypeInput.app"
ditto -c -k --noextattr --noacl --norsrc --keepParent "$build/EigenTypeInput.app" "$build/Input.zip"
