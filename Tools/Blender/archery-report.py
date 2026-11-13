"""실제 캡처와 녹화에서 전후 비교와 여섯 프레임 띠를 만든다."""
import json
import sys
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw
root=Path(__file__).resolve().parents[2]
captures=root/'build/blender/captures'
video=root/'build/blender/video'
version=sys.argv[1] if len(sys.argv)>1 else 'final'
recording=sys.argv[2] if len(sys.argv)>2 else 'final-review'
output=root/('docs/superpowers/reports/archery-blender-v2' if version=='v2' else 'docs/superpowers/reports/archery-blender')
output.mkdir(parents=True,exist_ok=True)
start=json.loads((video/f'{recording}-start.json').read_text())['start']
manifest=json.loads((captures/version/'manifest.json').read_text())
for device in ['17','17e']:
    prefix=f'archeryiphone{device}'
    names=['aim-1r','aim-2r','aim-3r','fix-flight','fix-impact-3r','fix-miss']
    phases=['before','v1',version] if version=='v2' else ['before','final']
    canvas=Image.new('RGB',(1440,522*len(phases)),'#142139')
    for row,phase in enumerate(phases):
        for column,name in enumerate(names):
            im=Image.open(captures/phase/f'{prefix}-{name}.png'); im.thumbnail((240,522))
            canvas.paste(im,(column*240,row*522))
    canvas.save(output/f'comparison-{device}.jpg',quality=92)
    times={a['suggestedHumanReadableName'].split('_')[0]:a['timestamp']-start
           for e in manifest for a in e['attachments'] if a['deviceName']==f'Archery iPhone {device}'}
    scenes={f'round-{i}':(f'aim-{i}r',[-1.5,-.5,.1,.6,1.1,1.8]) for i in range(1,4)}
    scenes.update({'ground':('design-ground-flight',[-3.5,-3,-2.3,-1.6,-1,-.5]),
                   'outside':('design-outside',[-3.8,-3,-2.3,-1.6,-1,-.5]),
                   'reduced':('design-reduced-miss',[-2.4,-2,-1.7,-1.4,-1.1,-.8]),
                   'round-change':('aim-2r',[-7,-5,-3,-1,.5,1.8])})
    if version=='v2':
        scenes['flag']=('aim-2r',[-2,-1.82,-1.64,-1.46,-1.28,-1.1])
    if recording=='v2-ground-video' and device=='17e':
        # 각 라운드의 조준·비행·탄착이 읽히는 실제 녹화 시점을 골랐다.
        scenes['round-2']=('aim-2r',[-2.85,-2.15,-1.75,-1.35,-.85,1.15])
        scenes['round-3']=('aim-3r',[-2.9,-1.9,-.5,-.4,1.1,1.4])
        scenes['round-change']=('aim-2r',[-7,-5,-2.85,-1.75,-.85,1.15])
    if recording=='v2-soil-review' and device=='17':
        # 다음 차례의 조준으로 돌아가기 전 탄착 구간까지 고른다.
        scenes['round-3']=('aim-3r',[-1.5,-.5,.1,.6,1.1,1.25])
        scenes['ground']=('design-ground-flight',[-3.5,-3,-2.3,-1.6,-1,-.85])
    for scene,(anchor,offsets) in scenes.items():
        frames=[]
        for i,delta in enumerate(offsets):
            seconds=max(0,times[anchor]+delta)
            frame=root/f'build/blender/video/frame-{device}-{scene}-{i}.png'
            crop='crop=iw*0.29:ih*0.10:iw*0.40:ih*0.53,' if scene=='flag' else ''
            subprocess.run(['ffmpeg','-v','error','-y','-ss',str(seconds),'-i',str(video/f'{recording}-{device}.mp4'),'-vf',crop+'scale=240:-1','-frames:v','1',str(frame)],check=True)
            im=Image.open(frame).convert('RGB'); frames.append((im,seconds))
        height=max(im.height for im,_ in frames)
        canvas=Image.new('RGB',(1440,height+24),'#142139'); draw=ImageDraw.Draw(canvas)
        for i,(im,seconds) in enumerate(frames):
            canvas.paste(im,(i*240,0)); draw.text((i*240+8,height+5),f'{seconds:.2f}s',fill='white')
        canvas.save(output/f'{scene}-{device}.jpg',quality=92)
print(output)
