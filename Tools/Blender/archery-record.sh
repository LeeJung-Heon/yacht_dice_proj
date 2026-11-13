#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer
mkdir -p build/blender/video
xcrun simctl io 67F240F0-E547-4C7F-82DB-2031E90F9D12 recordVideo --codec=h264 --force build/blender/video/archery-17.mp4 > build/blender/video/17.log 2>&1 &
record17=$!
xcrun simctl io 6617A6F9-ED4C-477E-9509-340FA5ABE71E recordVideo --codec=h264 --force build/blender/video/archery-17e.mp4 > build/blender/video/17e.log 2>&1 &
record17e=$!
trap 'kill -INT "$record17" "$record17e" 2>/dev/null || true; wait || true' EXIT
bash Tools/Blender/archery-test.sh -only-testing:YachtDiceUITests/ArcheryUITests \
 -resultBundlePath build/blender/final-archery-ui.xcresult
