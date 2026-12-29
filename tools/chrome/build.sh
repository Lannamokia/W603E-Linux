#!/bin/bash
# WSL Debian: patch a scratch copy only. Output must be on the host drive.
set -euo pipefail
out=$(realpath -e "${1:?output directory}")
here=$(cd "$(dirname "$0")" && pwd -P)
bash "$here/../vaapi/build.sh" chrome "$out"
