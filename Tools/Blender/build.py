"""고정된 엔진 자료에서 선택한 요소를 만든다."""
import argparse
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import common as c

parser=argparse.ArgumentParser()
parser.add_argument("target",choices=["axis","tokens","gym","ice","pool","workshop","moon","all"])
parser.add_argument("--no-render",action="store_true")
args=parser.parse_args(sys.argv[sys.argv.index("--")+1:])

def build(target):
    c.reset()
    if target == "axis":
        board=next(m for m in c.maps() if m["id"] == "gym")
        for cell in board["cells"]:
            if cell["number"] in (1,10,91,100):
                c.empty(f'cell_{cell["number"]}',cell["point"])
        c.box("방향 확인",(0,0,0),(1,0.1,1),c.material("axis.white",0xffffff))
        c.export(target,path=c.ROOT/"Tools/Blender/data/snakes-axis.usdz",render=not args.no_render)
    else:
        module=__import__(target)
        module.build()
        c.export(target,render=not args.no_render,detail=target=="tokens",bake_textures=target!="tokens")

for target in (["tokens","gym","ice","pool","workshop","moon"] if args.target=="all" else [args.target]):
    build(target)
