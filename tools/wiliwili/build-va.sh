#!/bin/bash
# WSL, #16 sources; build a private VA driver, never install into the host.
set -euo pipefail
out=$(realpath -e "${1:?output directory}")
here=$(cd "$(dirname "$0")" && pwd -P)
bash "$here/../vaapi/build.sh" wiliwili "$out"
