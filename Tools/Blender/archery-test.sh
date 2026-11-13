#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer
xcodegen generate
if [[ "${ARCHERY_EXPORT_JSON:-0}" == 1 ]]; then
python3 - <<'PY'
import xml.etree.ElementTree as ET
p='YachtDice.xcodeproj/xcshareddata/xcschemes/YachtDice.xcscheme'
tree=ET.parse(p)
a=tree.getroot().find('TestAction'); a.set('shouldUseLaunchSchemeArgsEnv','NO')
e=ET.SubElement(a,'EnvironmentVariables')
ET.SubElement(e,'EnvironmentVariable',key='ARCHERY_EXPORT_JSON',value='1',isEnabled='YES')
tree.write(p)
PY
fi
caffeinate -dimsu xcodebuild -project YachtDice.xcodeproj -scheme YachtDice \
 -destination id=67F240F0-E547-4C7F-82DB-2031E90F9D12 \
 -destination id=6617A6F9-ED4C-477E-9509-340FA5ABE71E \
 -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/codex-archery-blender" \
 -collect-test-diagnostics never -parallel-testing-enabled NO "$@" test
