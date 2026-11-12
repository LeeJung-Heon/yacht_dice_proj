#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer
xcodegen generate
trap 'xcodegen generate >/dev/null' EXIT
python3 - <<'PY'
from pathlib import Path
import xml.etree.ElementTree as ET
p=Path('YachtDice.xcodeproj/xcshareddata/xcschemes/YachtDice.xcscheme')
tree=ET.parse(p)
action=tree.getroot().find('TestAction')
action.set('shouldUseLaunchSchemeArgsEnv','NO')
envs=ET.SubElement(action,'EnvironmentVariables')
ET.SubElement(envs,'EnvironmentVariable',key='SNAKES_EXPORT_JSON',value='1',isEnabled='YES')
tree.write(p,encoding='UTF-8',xml_declaration=True)
PY
# 처음에는 축 장면이 없으므로 좌표 생성만 선택한다. 괄호까지 넣어 Swift Testing 시험을 지정한다.
xcodebuild -project YachtDice.xcodeproj -scheme YachtDice \
  -destination id=6825FB94-F6BD-4908-AD71-94C0262C7190 \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/codex-snakes-blender" \
  '-only-testing:YachtDiceTests/SnakesBlenderTests/모델_좌표_JSON은_엔진과_같다()' \
  -collect-test-diagnostics never -parallel-testing-enabled NO test
