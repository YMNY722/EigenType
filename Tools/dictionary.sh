#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
data="$PWD/.build/dictionary"
mkdir -p "$data"/{source,user,build}
cp Assets/Rime/*.yaml "$data/source/"
ln -sfn "$PWD/Vendor/Data/cn_dicts" "$data/source/cn_dicts"
python3 Tools/extra_words.py
export DYLD_LIBRARY_PATH="$PWD/Vendor/lib"
Vendor/bin/rime_deployer --build "$data/user" "$data/source" "$data/build" > "$data/build.log" 2>&1 || { tail -20 "$data/build.log"; exit 1; }
ls -lh "$data/build"
