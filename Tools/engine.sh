#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# librime runtime and headers used by EigenType.
version=1.19.0
archive="rime-$version-macOS-universal.tar.bz2"
if [[ -f Vendor/lib/librime.1.dylib && -f Vendor/include/rime_api.h && -x Vendor/bin/rime_deployer ]]; then
    exit 0
fi
mkdir -p .build/engine Vendor/bin Vendor/lib Vendor/include
if [[ ! -f ".build/$archive" ]]; then
    curl --proto '=https' --proto-redir '=https' --fail --location --retry 2 --show-error \
        "https://github.com/rime/librime/releases/download/$version/$archive" -o ".build/$archive.download"
    mv ".build/$archive.download" ".build/$archive"
fi
tar -xjf ".build/$archive" -C .build/engine dist/bin/rime_deployer dist/include/rime_api.h "dist/lib/librime.$version.dylib"
cp .build/engine/dist/bin/rime_deployer Vendor/bin/
cp .build/engine/dist/include/rime_api.h Vendor/include/
cp ".build/engine/dist/lib/librime.$version.dylib" Vendor/lib/librime.1.dylib
