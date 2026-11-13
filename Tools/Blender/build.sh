#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
"${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}" -b --factory-startup --python-exit-code 1 --python Tools/Blender/build.py -- "${@:-all}"
if [[ "${1:-all}" == axis ]]; then
    usdchecker Tools/Blender/data/snakes-axis.usdz
elif [[ "${1:-all}" == all ]]; then
    for asset in tokens gym ice pool workshop moon; do usdchecker "App/Resources/Snakes3D/$asset.usdz"; done
else
    usdchecker "App/Resources/Snakes3D/$1.usdz"
fi
