#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ "${1:-all}" == keyart ]]; then
    "${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}" -b --factory-startup --python-exit-code 1 --python Tools/Blender/keyart.py
    exit
fi
if [[ "${1:-all}" == archery* ]]; then
    "${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}" -b --factory-startup --python-exit-code 1 --python Tools/Blender/archery_build.py -- "$@"
    if [[ "$1" == archery-axis ]]; then
        usdchecker Tools/Blender/data/archery-axis.usdz
    elif [[ "$1" == archery ]]; then
        for asset in arrow target range-dusk; do usdchecker "App/Resources/Archery3D/$asset.usdz"; done
    elif [[ "$1" == archery-range ]]; then
        usdchecker App/Resources/Archery3D/range-dusk.usdz
    else
        usdchecker "App/Resources/Archery3D/${1#archery-}.usdz"
    fi
    exit
fi
"${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}" -b --factory-startup --python-exit-code 1 --python Tools/Blender/build.py -- "${@:-all}"
if [[ "${1:-all}" == axis ]]; then
    usdchecker Tools/Blender/data/snakes-axis.usdz
elif [[ "${1:-all}" == all ]]; then
    for asset in tokens gym ice pool workshop moon; do usdchecker "App/Resources/Snakes3D/$asset.usdz"; done
else
    usdchecker "App/Resources/Snakes3D/$1.usdz"
fi
