"""XCTest 캡처를 기기·장면별 파일명으로 정리한다."""
import json
import shutil
import sys
from pathlib import Path
root=Path(sys.argv[1])
for entry in json.loads((root/'manifest.json').read_text()):
    for item in entry['attachments']:
        name=item['suggestedHumanReadableName'].split('_')[0]
        device=item['deviceName'].replace(' ','').lower()
        shutil.copyfile(root/item['exportedFileName'],root/f'{device}-{name}.png')
