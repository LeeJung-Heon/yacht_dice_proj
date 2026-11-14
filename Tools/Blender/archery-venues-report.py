"""사로별 XCTest 캡처와 Blender 미리보기를 보고서 그림으로 정리한다."""
import json
import os
import re
import sys
import shutil
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw
ROOT=Path(__file__).resolve().parents[2]
BUILD=ROOT/'build/blender'
OUT=ROOT/'docs/superpowers/reports/archery-venues'
OUT.mkdir(parents=True,exist_ok=True)
env=dict(os.environ,DEVELOPER_DIR='/Applications/Xcode-27.1.app/Contents/Developer')
for venue in ['dusk','forest','snow','coast']:
    log=BUILD/f'{venue}-ui.log'
    if not log.exists(): continue
    matches=re.findall(r'^\s+(/[^\n]+\.xcresult)$',log.read_text(),re.M)
    if len(sys.argv)>1: matches=[sys.argv[1]]
    if not matches: continue
    folder=BUILD/f'venue-export-{venue}';folder.mkdir(exist_ok=True)
    if Path(matches[-1].strip()).exists():
        shutil.rmtree(folder)
        folder.mkdir()
        subprocess.run(['xcrun','xcresulttool','export','attachments','--path',matches[-1].strip(),'--output-path',str(folder)],env=env,check=True,stdout=subprocess.DEVNULL)
    if not (folder/'manifest.json').exists(): continue
    for entry in json.loads((folder/'manifest.json').read_text()):
        for item in entry['attachments']:
            label=item['suggestedHumanReadableName'].split('_')[0]
            if not label.startswith(f'venue-{venue}-') or not item['exportedFileName'].endswith('.png'): continue
            device='17e' if item['deviceName'].endswith('17e') else '17'
            image=Image.open(folder/item['exportedFileName']).convert('RGB')
            image.thumbnail((480,1100))
            image.save(OUT/f'{label}-{device}.jpg',quality=88)
    for angle in [1,3]:
        source=BUILD/'previews'/f'archery-range-{venue}-aim-{angle}.png'
        if source.exists(): Image.open(source).convert('RGB').save(OUT/f'blender-{venue}-{angle}.jpg',quality=88)
for device in ['17','17e']:
    for angle in [1,3]:
        canvas=Image.new('RGB',(480*4,1100),'#211b18');draw=ImageDraw.Draw(canvas)
        for i,venue in enumerate(['dusk','forest','snow','coast']):
            path=OUT/f'venue-{venue}-aim-{angle}-{device}.jpg'
            if path.exists(): canvas.paste(Image.open(path),(480*i,30))
            draw.text((480*i+12,8),venue,fill='white')
        canvas.save(OUT/f'comparison-{device}-{angle}.jpg',quality=90)
for venue in ['dusk','forest','snow','coast']:
    for angle in [1,3]:
        canvas=Image.new('RGB',(1440,1100),'#211b18');draw=ImageDraw.Draw(canvas)
        paths=[OUT/('reference-dusk-v2.jpg' if angle==1 else 'reference-dusk-v2-3.jpg'),OUT.parent/'archery-venues-v1'/f'venue-{venue}-aim-{angle}-17.jpg',OUT/f'venue-{venue}-aim-{angle}-17.jpg']
        for i,(label,path) in enumerate(zip(['dusk reference','v1','v2'],paths)):
            if path.exists():canvas.paste(Image.open(path),(480*i,30))
            draw.text((480*i+10,8),label,fill='white')
        canvas.save(OUT/f'{venue}-v1-v2-{angle}.jpg',quality=90)
metrics=OUT/'metrics';metrics.mkdir(exist_ok=True)
for label,device in [('17','67F240F0-E547-4C7F-82DB-2031E90F9D12'),('17e','6617A6F9-ED4C-477E-9509-340FA5ABE71E')]:
    folder=Path(subprocess.check_output(['xcrun','simctl','get_app_container',device,'com.leejungheon.yachtdice.YachtDice','data'],env=env,text=True).strip())
    for source in (folder/'Documents').glob('archery-metrics-*.json'):
        shutil.copyfile(source,metrics/f'{source.stem}-{label}.json')
if len(sys.argv)>1:
    data=subprocess.check_output(['xcrun','xcresulttool','get','test-results','summary','--path',sys.argv[1],'--compact'],env=env)
    (OUT/'ui-tests.json').write_bytes(data)
