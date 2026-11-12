# 뱀주사위 Blender 모델 구현 보고 — 전체 검증 대기

**상태: 모델 구현과 관련 단위 검사는 완료했다. 전체 단위/UI 실행은 Mac의 절전 구간에 입력 합성 시간 초과가 발생해 중단했다. 전체 통과로 처리하지 않으며, 깨어 있는 환경에서 재검증과 최종 일괄 캡처가 남아 있다.**

정글짐·얼음·물놀이장·공방·달의 판과 네 꼴 말을 Blender 스크립트와 여섯 USDZ로 교체한다. 큰 대표 조형, 층이 드러나는 받침, 서로 다른 이동 경로, 베벨과 구운 표면을 더해 폰 기본 화면에서 테마를 구별할 수 있게 한다.

## 완성한 조형

| 맵 | 대표 조형과 둘레 | 판과 이동 경로 |
|---|---|---|
| 구름 정글짐 | 지붕 달린 놀이탑 두 개, 그물·튜브, 모래놀이·시소·스프링 말·그네·화단 | 흙·모래·자갈 단면, 두 색 매트, 곧은·아치·그물 사다리, 넓은·물결·튜브 미끄럼틀 |
| 얼음 골짜기 | 큰 얼음 동굴과 절벽, 빨간 리프트 정류장, 구조 썰매 | 깨진 빙층과 눈, 빙판 화살표, 다섯 빨간 객실과 케이블, 얼음 홈 |
| 햇살 물놀이장 | 두 층 워터슬라이드 탑·차양, 파라솔·선베드·튜브·샤워기 | 모자이크 수조, 두 물 구역과 디딤 타일, 은색 사다리, 산호색 슬라이드, 숨겨 두었다가 움직이는 파면 |
| 황동 공방 | 큰 시계와 열린 기어 세 개, 구리 피스톤·연결 관, 작업등·공구 | 호두나무 작업대와 서랍, 롤러 칸, 황동 승강 경로, 목재 슈트 |
| 달빛 분화구 | 착륙선·태양전지, 로켓 발사 철탑, 탐사차와 바퀴 자국 | 부서진 달 지층, 낮은 분화구, 금빛 추진 유도선과 원형 문, 돌 골짜기 |

말은 받침·몸통·머리를 가진 원형 머리·네모 탑·뾰족 머리·보석 머리다. 높이 0.51–0.525, 받침 반지름 0.18이며 네 말을 같은 칸에 배치할 수 있다. 최다 삼각형 말 네 개를 기준으로 움직임 예산을 계산한다.


## 예산과 파일 크기

모든 맵이 정적 15만 삼각형/80호출, 움직임 2만 삼각형/16호출, 텍스처 24MiB를 지킨다. 정적 수치는 앱의 숫자·접지 그림자를 포함하고, 움직임은 가장 무거운 말 네 개와 맵의 움직이는 부품을 합친다. RealityKit에서 읽은 실제 메시 부분과 연결된 텍스처 자원으로 센다.

| 맵 | 정적 삼각형 전 → 후 | 정적 호출 전 → 후 | 움직임 삼각형 전 → 후 | 움직임 호출 전 → 후 | 후 텍스처·밉 | USDZ |
|---|---:|---:|---:|---:|---:|---:|
| 구름 정글짐 | 21,510 → 111,914 | 22 → 32 | 1,536 → 5,648 | 4 → 4 | 11.42MiB | 4.39MiB |
| 얼음 골짜기 | 16,318 → 87,894 | 20 → 21 | 1,756 → 13,308 | 9 → 14 | 11.42MiB | 3.63MiB |
| 햇살 물놀이장 | 26,018 → 128,986 | 23 → 19 | 3,696 → 9,720 | 6 → 8 | 11.42MiB | 4.48MiB |
| 황동 공방 | 22,482 → 105,002 | 15 → 15 | 2,544 → 17,688 | 7 → 10 | 11.42MiB | 4.86MiB |
| 달빛 분화구 | 21,866 → 81,736 | 18 → 22 | 1,536 → 5,648 | 4 → 4 | 11.42MiB | 3.47MiB |

재질 재생성 뒤에도 메시 수·텍스처 해상도는 그대로이며, 달의 수치는 받침 간섭 수정 후 iPhone 17의 실측값이다. 모든 현재 파일은 두 기기의 예산 단위 검사를 통과했다.

여섯 파일 합계는 **21,967,774바이트(20.95MiB)**다. 말 파일은 127,903바이트다. 이전 텍스처 6.75MiB는 옛 코드의 고정 추정치이므로 실제 측정한 새 값과 절감률로 비교하지 않는다.

## 맵별 최근 검토 시점의 읽기와 갱신 간격

아래는 맵별 최근 정상 캡처 시점의 참고값이다. 정글짐·얼음은 최종 공통 금속/AO 보정 전, 물놀이장은 최종 금속 보정 전이다. 공방은 최종 조형과 같고, 달은 17이 받침 간섭 수정 후·17e가 수정 전이다. 현재 파일의 전체 재계측은 대기 중이다. 각 맵을 새 앱 프로세스로 실행해 30프레임 준비 뒤 180프레임을 기록한다. 단위는 ms다. 읽기 값은 파일별 비동기 로딩 시간이며 UI에 준비 상태를 표시한다. 두 파일을 순서대로 읽으므로 첫 판 준비에는 말과 맵의 시간이 모두 포함된다.

| 기기 | 맵 | 말 읽기 | 맵 읽기 | 평균 전 → 후 | p95 전 → 후 |
|---|---|---:|---:|---:|---:|
| iPhone 17 | 구름 정글짐 | 407.1 | 399.6 | 17.50 → 17.31 | 17.26 → 17.04 |
| iPhone 17 | 얼음 골짜기 | 412.9 | 336.8 | 17.13 → 17.22 | 16.69 → 16.72 |
| iPhone 17 | 햇살 물놀이장 | 367.7 | 303.2 | 17.13 → 17.31 | 16.70 → 17.18 |
| iPhone 17 | 황동 공방 | 416.8 | 304.6 | 17.22 → 17.41 | 16.70 → 16.70 |
| iPhone 17 | 달빛 분화구 | 368.8 | 295.1 | 17.13 → 17.31 | 17.10 → 17.28 |
| iPhone 17e | 구름 정글짐 | 420.1 | 351.6 | 17.31 → 17.13 | 17.25 → 17.27 |
| iPhone 17e | 얼음 골짜기 | 375.1 | 292.3 | 17.13 → 17.04 | 16.70 → 17.26 |
| iPhone 17e | 햇살 물놀이장 | 404.7 | 301.4 | 17.32 → 17.13 | 16.72 → 16.70 |
| iPhone 17e | 황동 공방 | 453.4 | 359.4 | 17.13 → 17.31 | 16.71 → 16.83 |
| iPhone 17e | 달빛 분화구 | 409.2 | 352.3 | 17.04 → 17.22 | 16.70 → 16.71 |

장면 갱신 간격은 GPU 작업 시간이 아니다. 이 계측은 맵별 캡처를 기기마다 순서대로 실행한 결과다. 호스트 부하의 영향도 포함한다. 실기기 성능의 보증으로 해석하지 않는다.

## 검증 상태

최종 관련 단위 시험 `crater-and-pad-green.xcresult`는 iPhone 17과 17e에서 각각 39회 통과, 실패 0회다. 전체 파일 계약과 곡선 검사도 통과했다. 아래는 절전으로 중단한 전체 실행의 결과이며 완료 수치가 아니다.

중단한 전체 결과는 `Failed`다. 결과 번들은 `build/blender/final-full.xcresult`, 로그는 `build/blender/final-full.log`다. Xcode 27.1·iOS 시뮬레이터 26.5를 사용한다.

| 기기 | 통과 실행 | 실패 | 건너뜀 |
|---|---:|---:|---:|
| iPhone 17 | 1217 | 7 | 26 |
| iPhone 17e | 1213 | 8 | 26 |

매개변수별 실행을 포함한 중단 시점의 기기별 수다. UI 실패에는 밤사이 입력 합성 시간 초과와 취소가 포함된다. 해당 실패를 코드 회귀로 단정하지 않으며 깨어 있는 환경에서 다시 확인해야 한다. 전체 실행은 `SnakesUITests`·`SnakesFlowUITests`·`SnakesOnlineUITests`·최종 디자인 캡처까지 도달하지 못했다. 이 네 묶음과 앱 스킴 전체 통과가 남아 있다.

- 좌표 JSON 일치, 축 표지 1mm 일치, 다섯 파일의 단위 변환과 1·50·100칸 윗면 높이를 검사한다.
- 네 말의 높이·너비·재질 색, 리프트 매다는 원점과 반복 탑승·복귀, 기어의 초기 회전, 파면의 쉬는 위치를 검사한다.
- 모든 맵의 실제 삼각형·그리기 호출·텍스처 형식·공유 자원을 검사한다.
- Blender의 여섯 파일 계약 검사와 `usdchecker`를 통과한다. Python 곡선 시험은 50경로 × 101표본, 총 5,050점을 확인한다.
- 기본/위 화면 변화, 기본으로 복귀, 핀치 후 화면 변화, 정확한 3배 초기 시점 화면을 검사한다.

11월 13일 05:46:44의 잠자기와 06:04:41의 DarkWake 등 반복 절전 기록을 확인했다. 일부 UI 시험이 828–11,190초까지 늘어났다. 입력 이벤트 합성 시간 초과가 기록된 실행을 SIGINT로 중단했고, 원본 결과를 보존했다. 오디오 예외는 확인되지 않아 sound.enabled를 변경하지 않았다. 재실행 명령은 다음과 같다.

```sh
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer xcodebuild \
  -project YachtDice.xcodeproj -scheme YachtDice \
  -destination id=6825FB94-F6BD-4908-AD71-94C0262C7190 \
  -destination id=660AA84A-3116-4053-B859-C872A993CB70 \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/codex-snakes-blender" \
  -collect-test-diagnostics never -parallel-testing-enabled NO \
  -resultBundlePath build/blender/final-full-awake.xcresult test
```

## 정상 검토를 마친 시점의 변경 전·후 비교

같은 초기 상태와 고친 카메라로 비교한다. 변경 전은 `9bb83bb`의 판·말 조형이며, 카메라 갱신과 캡처 방식은 양쪽에 똑같이 적용한다. 변경 전 PNG는 `build/blender/captures/before-camera-fixed/`다. 변경 후는 맵별 `v2-final`, `ice-final`, `pool-final`, `workshop-final`, `moon-final` 캡처다. 아래 비교 30장은 각 맵 검토 시점의 기록이며 최종 일괄 캡처로 표기하지 않는다. 정글짐은 변경 전/v1/v2의 세 열이다. 추가로 복귀·핀치 화면도 XCTest 첨부에 남긴다.

정글짐의 변경 전/v1/v2 과정은 [중간 보고](2026-11-12-snakes-blender-interim.md)에 보존한다. 최종 공통 재질 보정을 반영한 일괄 비교는 재검증 뒤 갱신한다. 달 받침 간섭 수정 후의 17 사진은 `build/blender/captures/crater-and-pad-app/`에서 확인할 수 있다.

### 구름 정글짐

![구름 정글짐 iPhone 17 기본 전후](assets/snakes-blender/gym-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender/gym-iphone17-default.jpg) | [보기](assets/snakes-blender/gym-iphone17-top.jpg) | [보기](assets/snakes-blender/gym-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender/gym-iphone17e-default.jpg) | [보기](assets/snakes-blender/gym-iphone17e-top.jpg) | [보기](assets/snakes-blender/gym-iphone17e-zoom3.jpg) |

### 얼음 골짜기

![얼음 골짜기 iPhone 17 기본 전후](assets/snakes-blender/ice-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender/ice-iphone17-default.jpg) | [보기](assets/snakes-blender/ice-iphone17-top.jpg) | [보기](assets/snakes-blender/ice-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender/ice-iphone17e-default.jpg) | [보기](assets/snakes-blender/ice-iphone17e-top.jpg) | [보기](assets/snakes-blender/ice-iphone17e-zoom3.jpg) |

### 햇살 물놀이장

![햇살 물놀이장 iPhone 17 기본 전후](assets/snakes-blender/pool-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender/pool-iphone17-default.jpg) | [보기](assets/snakes-blender/pool-iphone17-top.jpg) | [보기](assets/snakes-blender/pool-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender/pool-iphone17e-default.jpg) | [보기](assets/snakes-blender/pool-iphone17e-top.jpg) | [보기](assets/snakes-blender/pool-iphone17e-zoom3.jpg) |

### 황동 공방

![황동 공방 iPhone 17 기본 전후](assets/snakes-blender/workshop-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender/workshop-iphone17-default.jpg) | [보기](assets/snakes-blender/workshop-iphone17-top.jpg) | [보기](assets/snakes-blender/workshop-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender/workshop-iphone17e-default.jpg) | [보기](assets/snakes-blender/workshop-iphone17e-top.jpg) | [보기](assets/snakes-blender/workshop-iphone17e-zoom3.jpg) |

### 달빛 분화구

![달빛 분화구 iPhone 17 기본 전후](assets/snakes-blender/moon-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender/moon-iphone17-default.jpg) | [보기](assets/snakes-blender/moon-iphone17-top.jpg) | [보기](assets/snakes-blender/moon-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender/moon-iphone17e-default.jpg) | [보기](assets/snakes-blender/moon-iphone17e-top.jpg) | [보기](assets/snakes-blender/moon-iphone17e-zoom3.jpg) |

두 각도 Blender 미리보기와 네 말의 실루엣은 [모델 모음](assets/snakes-blender-final/model-previews.jpg)에서 볼 수 있다. 앱의 숫자와 조명은 이 미리보기와 별도로 조합한다.

## 제작과 앱 연결에서 정한 것

- 달 분화구는 칸 구석 (+0.39,+0.39), 반지름 0.045로 두어 네 말의 반지름 0.18 받침을 비운다. 발사 받침의 금속 띠와 표식도 1mm 이내의 평면으로 만든다. 세 분화구 칸의 말 중심·받침 둘레 108점을 실제 메시에서 검사한다.
- Swift 엔진에서 100칸의 위치·행·열·특수 칸과 경로 제어점·표본점을 JSON으로 내보낸다. Blender는 이 자료를 읽는다. 칸 중앙과 숫자 자리는 기존 높이를 지키고, 줄눈·모서리·단면에 변화를 준다.
- Blender의 Z-up 정점과 노드 변환을 Y-up으로 구워 내보낸다. 앱 뿌리에 보정 회전을 남기지 않는다. 1·10·91·100 표지의 월드 위치는 RealityKit에서 1mm 오차 안으로 검사한다.
- 색·AO·법선은 1024², 거칠기는 512²로 굽는다. AO를 색에 합쳐 별도 AO 텍스처를 줄인다. 정적 부분과 움직이는 부분을 나누어 구워 객실·기어·파도의 그림자가 판에 고정되지 않게 한다. 금속의 색을 구울 때만 금속성을 0으로 두고 복원해 황동이 검게 구워지는 문제를 고친다.
- 내보낸 USDZ 내부의 세 텍스처가 이번에 구운 PNG와 같은 바이트인지 확인한다. 기존 파일의 UV 아틀라스를 잘못 재사용하는 회귀를 막는다.
- 객실의 경로 노드는 엔진 곡선의 0.48 지점이다. 안쪽 객실 노드의 원점은 그 위 0.63인 실제 매다는 점이다. 기어·파면도 파일의 쉬는 위치·회전·축척을 저장하고 애니메이션을 더한다.
- 여섯 파일은 한 번 읽고 복제하며, 화면 진입 시 비동기로 판과 말을 미리 읽는다. 숫자 아틀라스·조명·카메라·게임 애니메이션은 앱에 남긴다. 대신한 받침·칸·길·소품 생성 코드와 재질 배치를 제거한다. 주사위 구현은 변경하지 않는다.
- 시뮬레이터의 복수 RealityView 화면 갱신 문제는 판 크기에 맞는 CAMetalLayer의 `presentsWithTransaction`을 끄는 시뮬레이터 전용 처리로 보정한다. 실기기 코드에는 이 처리가 들어가지 않는다. 근거와 진단 과정은 중간 보고에 기록한다.
- XCTest의 핀치가 회전도 합성하므로 핀치 후 실제 화면 변화와 초기화 버튼을 별도로 검사한다. 비교용 3배 사진은 같은 초기 상태를 기본 각도·정확히 3배로 다시 실행해 찍는다. 위 시점 사진을 확대 사진으로 재사용하지 않는다.
- 다른 체크아웃에 파일을 복사하지 않는다. 사용자가 지정한 워크트리 제한을 따라 모든 결과를 이 워크트리에 보관한다. push·merge는 하지 않는다.

## 재생성 방법

저장소 루트에서 실행한다. 외부 모델·텍스처·HDRI·애드온은 사용하지 않는다. Python 스크립트가 원본이며 `.blend`는 확인용 산출물이다.

```sh
Tools/Blender/export-data.sh
python3 Tools/Blender/test_curves.py
Tools/Blender/build.sh moon  # 달만 다시 만든다.
Tools/Blender/build.sh all   # 말과 다섯 맵을 다시 만든다.
blender -b --factory-startup --python-exit-code 1 --python Tools/Blender/test_assets.py
Tools/Blender/capture.sh review moon
```

[제작 안내](../../../Tools/Blender/README.md)에 축·노드 이름·경로와 전체 명령이 있다. `BLENDER`로 실행 경로를 바꿀 수 있다. `build.sh`는 두 각도 미리보기와 USDZ를 만들고 `usdchecker`를 실행한다. 구운 PNG·중간 USD·예산 JSON·`.blend`·미리보기는 `build/blender/`, 앱에 넣는 파일은 `App/Resources/Snakes3D/`다.

## 남은 검증과 한계

Mac이 계속 깨어 있는 환경에서 전체 단위/UI 시험을 다시 통과시키고, 현재 파일의 다섯 맵 × 세 각도 × 두 기기 캡처와 로딩 계측을 갱신해야 한다. 계획의 마지막 검증 항목은 완료로 체크하지 않는다.

실기기의 GPU 시간·발열·장시간 메모리는 측정하지 않았다. 프레임 값은 시뮬레이터의 `SceneEvents.Update` 간격이며 GPU 렌더 시간이나 실기기 FPS를 뜻하지 않는다. 파일 최초 읽기 시간은 앱 프로세스 기준이며 운영체제 파일 캐시는 따뜻할 수 있다. 가장 가까운 3배 확대에서는 1024² 아틀라스와 저폴리곤 곡면의 한계가 보인다. 여러 경로가 교차해 일부 숫자를 가리는 기존 배치는 엔진 좌표를 지키기 위해 유지한다.

## 코드 검토

### 규약(Standards)

하드 위반 0건, 판단 사항 0건이다. 이전 Blender 예외 전파 누락은 `--python-exit-code 1`로 수정한다. 기존 구조와 범위를 유지하며 삭제한 절차 조형의 잔여 참조가 없음을 확인한다.

### 명세(Spec)

확정 지적 1건을 수정한다. 달 분화구 테가 네 번째 말의 중심을 침범했으며, 회귀 시험은 인접 발사 받침의 금속 테도 찾아낸다. 분화구를 구석으로 줄이고 금속 표식을 평면으로 바꾼 뒤 두 기기에서 통과한다. 나머지 기존 지적인 카메라·체크무늬·중간 보고는 수정된 코드와 캡처에서 해소를 확인한다.

규약 지적 0건, 명세 지적 1건 수정 후 남은 확정 지적 0건이다. 읽기 검토와 실행 검증은 구분한다.

## 커밋

`feat/snakes-blender`에서 요소별로 커밋한다. 기준은 `9bb83bb`다.

```text
e25c59e feat(snakes): Blender 좌표와 내보내기 파이프라인을 만든다
4de13bc feat(snakes): Blender 말 네 꼴을 읽고 자리 색을 입힌다
810c935 feat(snakes): 정글짐 받침을 Blender 모델로 바꾼다
f3bb2b1 feat(snakes): 정글짐의 백 칸과 도착 표시를 모델링한다
7735335 feat(snakes): 정글짐 사다리 다섯 개를 모델링한다
7aeb396 feat(snakes): 정글짐 미끄럼틀과 지주를 모델링한다
b09727e feat(snakes): 정글짐 놀이대와 둥근 나무를 조합한다
0a61bd3 fix(snakes): 시뮬레이터의 판 갱신과 비동기 로딩을 바로잡는다
73575cd build(snakes): 모델의 열 좌표와 Blender 실패 전파를 보완한다
dada0a9 feat(snakes): 받침과 머리가 다른 키 있는 말 네 꼴을 만든다
5ef8dd5 feat(snakes): 정글짐의 흙층과 체크 매트에 표면을 굽는다
b8deeea feat(snakes): 정글짐 길을 그물과 튜브 등으로 나눈다
ec2ebca feat(snakes): 큰 놀이탑과 둘레 소품으로 정글짐 v2를 마친다
3e9baab docs(snakes): 정글짐의 변경 전과 v1·v2를 비교한다
796043a feat(snakes): 얼음의 층진 받침과 눈 덮인 빙판을 만든다
50bcb63 feat(snakes): 얼음 케이블 객실과 넓은 홈을 모델링한다
bf7a06a feat(snakes): 얼음 동굴과 높은 리프트 정류장을 조합한다
b2b53f1 feat(snakes): 물놀이장의 수조와 디딤 타일을 만든다
c92d621 feat(snakes): 은색 사다리와 여러 워터슬라이드를 만든다
f6560f1 feat(snakes): 높은 슬라이드 탑과 차양·파도를 조합한다
d0ed1cf feat(snakes): 서랍이 있는 원목 작업대와 컨베이어 칸을 만든다
637924e feat(snakes): 공방의 황동 레일과 목재 슈트를 만든다
4c6cd47 feat(snakes): 큰 시계와 피스톤으로 공방을 완성한다
93f5056 feat(snakes): 달 지층과 분화구 판석을 만든다
ccdf0aa feat(snakes): 달의 추진 유도선과 돌 골짜기를 만든다
da40399 feat(snakes): 착륙선과 로켓 철탑으로 달 기지를 완성한다
ac96794 refactor(snakes): 모델로 대신한 절차 조형을 정리한다
8fd43c7 fix(snakes): 달의 네 말 받침 자리를 평평하게 비운다
```
