#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "arm64" ]]; then
    echo '请在 Apple 芯片 Mac 上使用原生终端构建 EigenType。' >&2
    exit 1
fi
export COPYFILE_DISABLE=1
Tools/engine.sh
Tools/input.sh
Tools/center.sh
Tools/package.sh
