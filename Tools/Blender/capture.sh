#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer
phase="${1:?캡처 이름을 지정해야 한다.}"
export SNAKES_CAPTURE_MAPS="${2:-gym,ice,pool,workshop,moon}"
xcodegen generate
trap 'xcodegen generate >/dev/null' EXIT
python3 - <<'PY'
from pathlib import Path
import os
import xml.etree.ElementTree as ET
p=Path('YachtDice.xcodeproj/xcshareddata/xcschemes/YachtDice.xcscheme')
tree=ET.parse(p)
action=tree.getroot().find('TestAction')
action.set('shouldUseLaunchSchemeArgsEnv','NO')
envs=ET.SubElement(action,'EnvironmentVariables')
ET.SubElement(envs,'EnvironmentVariable',key='SNAKES_CAPTURE_MAPS',value=os.environ['SNAKES_CAPTURE_MAPS'],isEnabled='YES')
tree.write(p,encoding='UTF-8',xml_declaration=True)
PY
xcodebuild -project YachtDice.xcodeproj -scheme YachtDice \
  -destination id=6825FB94-F6BD-4908-AD71-94C0262C7190 \
  -destination id=660AA84A-3116-4053-B859-C872A993CB70 \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/codex-snakes-blender" \
  -only-testing:YachtDiceUITests/SnakesDesignCaptureTests \
  -collect-test-diagnostics never -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -resultBundlePath "build/blender/$phase.xcresult" test
xcrun xcresulttool export attachments --path "build/blender/$phase.xcresult" \
  --output-path "build/blender/captures/$phase" --filter '*.png'
python3 - "$phase" <<'PY'
import json,shutil,sys
from pathlib import Path
root=Path('build/blender/captures')/sys.argv[1]
for entry in json.loads((root/'manifest.json').read_text()):
    for a in entry['attachments']:
        name=a['suggestedHumanReadableName'].split('_')[0]
        if name.startswith('design-'):
            shutil.copyfile(root/a['exportedFileName'],root/f"{a['deviceName'].replace(' ','').lower()}-{name[7:]}.png")
PY
