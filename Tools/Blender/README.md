# 뱀주사위 모델 제작

Blender 5.3.0과 Xcode 27.1을 사용한다. 스크립트가 원본이며 외부 모델·텍스처·애드온을 사용하지 않는다. 명령은 저장소 루트에서 실행한다.

```sh
# Swift 엔진의 좌표와 곡선 표본을 다시 내보낸다.
Tools/Blender/export-data.sh
python3 Tools/Blender/test_curves.py
# 축 시험 장면, 말, 한 맵 또는 전체를 만든다.
Tools/Blender/build.sh axis
Tools/Blender/build.sh tokens
Tools/Blender/build.sh gym
Tools/Blender/build.sh all
# Blender 실행 경로를 바꿀 수 있다.
BLENDER=/Applications/Blender.app/Contents/MacOS/Blender Tools/Blender/build.sh ice
```

`--no-render`는 조형을 바꾸지 않은 내보내기 진단에만 사용한다. 검토할 결과는 두 각도의 렌더를 남긴다. `.blend`, 중간 USD, 예산 JSON, 미리보기는 무시되는 `build/blender/`에 생성한다. 앱에 들어가는 여섯 USDZ는 `App/Resources/Snakes3D/`, 작은 축 시험 USDZ는 `Tools/Blender/data/`에 저장한다.

앱 `(x,y,z)`를 Blender `(x,-z,y)`로 조형하고 렌더한다. 내보내기 직전 정점과 노드의 변환에 역회전을 구운 뒤 USD의 upAxis를 Y로 명시한다. RealityKit에서 1·10·91·100칸의 월드 위치와 뿌리의 단위 회전을 검사한다. 엔진 좌표 JSON을 수정해서 모델에 맞추지 않는다.

정적 메시를 재질별로 합치고 움직이는 부품은 부모별·재질별로 합친다. USD 식별자에는 마침표를 넣을 수 없어 `lift_7`, `gear_0`, `wave_2`로 저장하고 displayName에 역할 이름을 남긴다. 앱은 이를 `lift.7`, `gear.0`, `wave.2`로 정규화한다. 리프트 경로 노드는 곡선 0.48 지점에 두고 안쪽 객실 원점은 매다는 점인 +0.63 높이에 둔다. 앱의 움직임은 파일에서 읽은 쉬는 변환에 더한다.

색·AO·법선은 1024², 거칠기는 512²로 직접 굽는다. AO는 색에 합치며, 정적 판과 움직이는 부품을 분리해 움직임의 그림자가 판에 고정되지 않게 한다. 금속의 바탕색을 구울 때만 금속성을 0으로 두고 복원한다. USDZ에 포장된 텍스처는 이번 PNG와 바이트가 같은지 확인한다.

`usdchecker`는 각 내보내기 뒤 자동 실행한다. 전체 파일 계약은 아래 명령으로 검사한다.

```sh
blender -b --factory-startup --python-exit-code 1 --python Tools/Blender/test_assets.py
```

`SnakesBlenderTests`, `SnakesBlenderAssetTests`, `SnakesBoardTests`는 좌표·모델·움직임을 검사한다. `SnakesDesignCaptureTests`는 동일한 초기 상태에서 다섯 맵의 기본·위·3배 확대 화면을 XCTest 첨부로 남긴다. 지정된 두 시뮬레이터만 사용한다.

두 기기의 화면은 `Tools/Blender/capture.sh after`로 남긴다. 한 맵만 비교할 때는 `Tools/Blender/capture.sh gym-review gym`처럼 캡처 이름과 맵을 준다. 결과와 원본 PNG는 `build/blender/`에 저장하며 같은 이름의 결과 번들을 덮어쓰지 않는다.

## 움직임 확인

`SnakesMotionCaptureUITests`는 정상 속도의 고정 장면 22개를 실행해 장면마다 32장의 연속 화면을 XCTest 첨부로 남기고 최종 도착 칸을 확인한다. 전체 시험 명령에 `-only-testing:YachtDiceUITests/SnakesMotionCaptureUITests`를 더하면 이 묶음만 실행한다. 두 지정 기기와 같은 derivedData를 쓰고 `caffeinate -dimsu`로 실행한다. `SnakesMotionFixtureUITests`는 맵·경로 선택과 네 말의 합류를 검사한다.

직접 장면을 열 때는 `-snakesFixture climb -snakesFixtureMap ice -snakesFixtureFrom 7`처럼 인자를 준다. `climb`·`descend`의 시작 칸은 해당 맵의 실제 경로를 고른다. `stack-four`는 맵만 지정한다. 특수 장면은 `ice-slide`·`wave`·`conveyor`·`crater`다. 움직임을 확인할 때 `-snakesReduceMotion`은 주지 않는다. 연속 화면의 번호와 경과 시간은 첨부 이름에 남는다.
