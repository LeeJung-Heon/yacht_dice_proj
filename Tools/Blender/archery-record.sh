#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer
phase="${1:-archery}"
if [[ $# -gt 0 ]]; then shift; fi
if [[ $# == 0 ]]; then set -- -only-testing:YachtDiceUITests/ArcheryUITests; fi
mkdir -p build/blender/video
python3 - "$phase" <<'PYTIME'
import json,time,sys
from pathlib import Path
Path(f'build/blender/video/{sys.argv[1]}-start.json').write_text(json.dumps({'start':time.time()}))
PYTIME
xcrun simctl io 67F240F0-E547-4C7F-82DB-2031E90F9D12 recordVideo --codec=h264 --force "build/blender/video/$phase-17.mp4" > build/blender/video/17.log 2>&1 &
record17=$!
xcrun simctl io 6617A6F9-ED4C-477E-9509-340FA5ABE71E recordVideo --codec=h264 --force "build/blender/video/$phase-17e.mp4" > build/blender/video/17e.log 2>&1 &
record17e=$!
trap 'kill -INT "$record17" "$record17e" 2>/dev/null || true; wait || true' EXIT
sleep 1
if ! kill -0 "$record17" "$record17e" 2>/dev/null; then
    printf '%s\n' '시뮬레이터 녹화를 시작하지 못했다. build/blender/video의 17.log와 17e.log를 확인한다.' >&2
    exit 1
fi
bash Tools/Blender/archery-test.sh "$@" \
 -resultBundlePath "build/blender/$phase.xcresult"
