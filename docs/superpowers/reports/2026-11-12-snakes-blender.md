# 뱀주사위 Blender 모델 최종 보고

상태: 2026-11-13 최종 검증을 마쳤다. 지정한 두 기기의 전체 시험과 현재 파일의 일괄 캡처·계측을 완료했다.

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
| 구름 정글짐 | 21,510 → 113,954 | 22 → 32 | 1,536 → 5,648 | 4 → 4 | 11.42MiB | 4.42MiB |
| 얼음 골짜기 | 16,318 → 87,318 | 20 → 21 | 1,756 → 18,708 | 9 → 14 | 11.42MiB | 3.81MiB |
| 햇살 물놀이장 | 26,018 → 129,320 | 23 → 20 | 3,696 → 9,720 | 6 → 8 | 11.42MiB | 4.55MiB |
| 황동 공방 | 22,482 → 105,002 | 15 → 15 | 2,544 → 17,688 | 7 → 10 | 11.42MiB | 4.86MiB |
| 달빛 분화구 | 21,866 → 81,736 | 18 → 22 | 1,536 → 5,648 | 4 → 4 | 11.42MiB | 3.49MiB |

여섯 파일 합계는 **22,285,055바이트(21.25MiB)**다. 말 파일은 127,903바이트다. 이전 텍스처 6.75MiB는 옛 코드의 고정 추정치이므로 실제 측정한 새 값과 절감률로 비교하지 않는다.

## 최초 읽기와 장면 갱신 간격

각 맵을 새 앱 프로세스로 실행해 30프레임 준비 뒤 180프레임을 기록한다. 단위는 ms다. 읽기 값은 파일별 비동기 로딩 시간이며 UI에 준비 상태를 표시한다. 두 파일을 순서대로 읽으므로 첫 판 준비에는 말과 맵의 시간이 모두 포함된다.

| 기기 | 맵 | 말 읽기 | 맵 읽기 | 평균 전 → 후 | p95 전 → 후 |
|---|---|---:|---:|---:|---:|
| iPhone 17 | 구름 정글짐 | 443.4 | 423.7 | 17.50 → 17.22 | 17.26 → 16.70 |
| iPhone 17 | 얼음 골짜기 | 388.0 | 342.5 | 17.13 → 17.13 | 16.69 → 16.69 |
| iPhone 17 | 햇살 물놀이장 | 392.2 | 343.4 | 17.13 → 17.13 | 16.70 → 16.70 |
| iPhone 17 | 황동 공방 | 374.2 | 330.8 | 17.22 → 17.13 | 16.70 → 16.70 |
| iPhone 17 | 달빛 분화구 | 409.0 | 309.2 | 17.13 → 17.04 | 17.10 → 16.69 |
| iPhone 17e | 구름 정글짐 | 498.3 | 577.3 | 17.31 → 17.22 | 17.25 → 16.71 |
| iPhone 17e | 얼음 골짜기 | 377.1 | 344.2 | 17.13 → 17.13 | 16.70 → 16.82 |
| iPhone 17e | 햇살 물놀이장 | 368.0 | 347.7 | 17.32 → 17.13 | 16.72 → 16.70 |
| iPhone 17e | 황동 공방 | 378.8 | 311.3 | 17.13 → 17.04 | 16.71 → 16.69 |
| iPhone 17e | 달빛 분화구 | 383.7 | 335.0 | 17.04 → 17.04 | 16.70 → 16.70 |

움직임을 줄이지 않은 사건 장면도 각 맵에서 180프레임을 별도로 기록한다. 아래 움직임 구간은 그중 실제로 말·장치가 이동한 표본만 집계한다. 표본 수가 달라 단순 속도 비교에는 쓰지 않는다.

| 기기 | 맵 | 전체 평균 / p95 | 움직임 표본 | 움직임 평균 / p95 |
|---|---|---:|---:|---:|
| iPhone 17 | 구름 정글짐 | 19.07 / 17.25 | 74 | 18.92 / 31.71 |
| iPhone 17 | 얼음 골짜기 | 18.89 / 16.71 | 116 | 19.25 / 18.66 |
| iPhone 17 | 햇살 물놀이장 | 19.17 / 16.70 | 91 | 20.33 / 18.11 |
| iPhone 17 | 황동 공방 | 18.89 / 17.23 | 53 | 16.67 / 16.70 |
| iPhone 17 | 달빛 분화구 | 18.80 / 17.14 | 52 | 16.67 / 16.71 |
| iPhone 17e | 구름 정글짐 | 19.17 / 17.26 | 76 | 19.08 / 16.91 |
| iPhone 17e | 얼음 골짜기 | 18.98 / 17.07 | 112 | 19.20 / 18.91 |
| iPhone 17e | 햇살 물놀이장 | 19.54 / 16.80 | 85 | 18.84 / 17.35 |
| iPhone 17e | 황동 공방 | 18.89 / 17.27 | 53 | 16.67 / 16.72 |
| iPhone 17e | 달빛 분화구 | 19.35 / 17.25 | 49 | 16.67 / 16.89 |

장면 갱신 간격은 GPU 작업 시간이 아니다. 전체 시험에서 두 시뮬레이터를 함께 실행하므로 호스트 부하의 영향도 포함한다. 실기기 성능의 보증으로 해석하지 않는다.

## 검증

전체 실행 당시 단위 검사와 UI 372개를 두 기기에서 완료했다. 이후 움직임 검사에서 고친 범위는 관련 단위 11묶음과 아래 필수 UI 묶음으로 다시 검증한다. 원래 `final-full-awake.xcresult`는 Orca 재시작으로 결과 인덱스 생성 전에 끊겼다. 그 안의 완료된 단위/UI 원본 로그를 보존하고, 남은 UI만 별도 복구 번들에서 실행해 함수별·기기별로 합쳐 대조한다. 원래 번들 자체를 통과한 결과로 표시하지 않는다. Xcode 27.1·iOS 시뮬레이터 26.5를 사용한다.

| 기기 | 단위 통과 함수 | 단위 기존 건너뜀 | UI 통과 함수 | 미해결 실패 / 누락 |
|---|---:|---:|---:|---:|
| iPhone 17 | 925 | 26 | 372 | 0 / 0 |
| iPhone 17e | 925 | 26 | 372 | 0 / 0 |

단위 수는 Swift Testing의 시험 함수 기준이며 매개변수별 반복 횟수를 더하지 않는다. 26개 건너뜀은 기존 Supabase·사진 공유 네트워크 통합 시험이다. UI 수는 최초 전체 실행의 소스 함수 372개를 기준으로 중복 재실행을 제거한다. 복구 내역과 원본 로그 경로는 `build/blender/recovered-verification.json`에 남긴다.

복구 결과 번들은 다음과 같다.

- `build/blender/final-awake-snakes.xcresult`
- `build/blender/final-awake-rest-a-17.xcresult`
- `build/blender/final-awake-rest-a-17e.xcresult`
- `build/blender/final-awake-rest-b-17.xcresult`
- `build/blender/final-awake-rest-b-17e.xcresult`
- `build/blender/final-awake-rest-c-17e.xcresult`
- `build/blender/final-awake-rest-c-17.xcresult`
- `build/blender/final-awake-rest-d-17.xcresult`
- `build/blender/final-awake-rest-d-17e.xcresult`
- `build/blender/final-awake-group-retry.xcresult`
- `build/blender/final-motion-awake3.xcresult`

현재 코드의 필수 네 묶음·캡처·계측 결과는 `build/blender/final-motion-awake3.xcresult`다. 2026-11-13 14:25–14:50에 실행했으며 앱·모델은 `47604ea` 기준이다. 최종 캡처의 여섯 USDZ 해시가 저장소와 빌드된 앱의 파일에 모두 일치한다.


필수 네 묶음은 결과 번들의 시험·기기 노드를 소스의 시험 함수 목록과 대조한다. 누락이나 건너뜀이 없이 다음 수만큼 통과한다.

| 필수 묶음 | iPhone 17 | iPhone 17e |
|---|---:|---:|
| SnakesUITests | 17 | 17 |
| SnakesFlowUITests | 3 | 3 |
| SnakesOnlineUITests | 4 | 4 |
| SnakesDesignCaptureTests | 1 | 1 |

앞선 `final-full.xcresult`는 밤사이 절전과 입력 합성 시간 초과로 중단된 기록으로 보존한다. 이후 전체 실행과 복구 실행에는 `caffeinate -dimsu`를 사용한다. iPhone 17 다인전 두 실패는 충돌 보고에서 Metal 시뮬레이터 호스트의 XPC 연결 끊김(code 102)을 확인했다. 해당 묶음 전체를 두 기기에서 순차 재실행해 통과한 결과로 해소한다. 앱 회귀로 판단해 관련 없는 코드를 고치지 않았으며, 소리·전원 시스템 설정도 바꾸지 않는다.

최종 UI 결과에는 기존 Supabase의 초기 세션 방출 동작 경고가 56회 남는다. 앞선 복구 실행과 같은 메시지이며 시험 실패는 아니다. 이번 모델 작업에서 인증 설정을 바꾸지 않는다.

움직임 수정 후 관련 단위는 `stack-clearance-green2.xcresult`에서 **99함수·기기별 190회**, 실패·건너뜀 0으로 통과한다. 네 꼴 말의 손잡이·객실·덮개 통로·홈 높이 검사 네 함수와 승하차 기둥 간섭 검사 한 함수, 합류 칸의 몸통·받침 검사 한 함수를 추가한다. 녹화용 고정 장면을 고르는 UI 두 함수와 22장면의 연속 캡처 UI 한 함수도 현재 최종 번들에서 두 기기 모두 통과한다. 최종 UI는 필수 25함수와 추가 3함수를 합쳐 **기기별 28함수**, 실패·건너뜀 0이다. 최초 전체 집계에 없던 추가 시험은 단위 7함수(고정 장면 1·간섭 6)와 UI 3함수다. 기존 전체 범위와 변경 후 재검증 범위를 구분해 기록한다.


`SnakesUITests`·`SnakesFlowUITests`·`SnakesOnlineUITests`·디자인 캡처를 포함한 앱 스킴 전체 단위/UI 시험을 실행한다.

- 좌표 JSON 일치, 축 표지 1mm 일치, 다섯 파일의 단위 변환과 1·50·100칸 윗면 높이를 검사한다.
- 네 말의 높이·너비·재질 색, 리프트 매다는 원점과 반복 탑승·복귀, 기어의 초기 회전, 파면의 쉬는 위치를 검사한다.
- 모든 맵의 실제 삼각형·그리기 호출·텍스처 형식·공유 자원을 검사한다.
- Blender의 여섯 파일 계약 검사와 `usdchecker`를 통과한다. Python 곡선 시험은 50경로 × 101표본, 총 5,050점을 확인한다.
- 기본/위 화면 변화, 기본으로 복귀, 핀치 후 화면 변화, 정확한 3배 초기 시점 화면을 검사한다.

실행 명령은 다음과 같다.

```sh
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer caffeinate -dimsu xcodebuild \
  -project YachtDice.xcodeproj -scheme YachtDice \
  -destination id=6825FB94-F6BD-4908-AD71-94C0262C7190 \
  -destination id=660AA84A-3116-4053-B859-C872A993CB70 \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/codex-snakes-blender" \
  -collect-test-diagnostics never -parallel-testing-enabled NO \
  -resultBundlePath build/blender/final-full-awake.xcresult test
```

## 변경 전·후 비교

같은 초기 상태와 고친 카메라로 비교한다. 변경 전은 `9bb83bb`의 판·말 조형이며, 카메라 갱신과 캡처 방식은 양쪽에 똑같이 적용한다. 원본 PNG는 `build/blender/captures/before-camera-fixed/`와 `build/blender/captures/final-motion-awake3/`다. 다섯 맵 × 세 각도 × 두 기기의 전·후 원본 60장을 비교 이미지 30장으로 묶는다. 추가로 복귀·핀치 화면도 XCTest 첨부에 남긴다.

정글짐의 변경 전/v1/v2 과정은 [중간 보고](2026-11-12-snakes-blender-interim.md)에 보존한다. 이번 최종 비교에는 이후 공통 재질 보정까지 반영한다.

### 구름 정글짐

![구름 정글짐 iPhone 17 기본 전후](assets/snakes-blender-final/gym-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender-final/gym-iphone17-default.jpg) | [보기](assets/snakes-blender-final/gym-iphone17-top.jpg) | [보기](assets/snakes-blender-final/gym-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender-final/gym-iphone17e-default.jpg) | [보기](assets/snakes-blender-final/gym-iphone17e-top.jpg) | [보기](assets/snakes-blender-final/gym-iphone17e-zoom3.jpg) |

### 얼음 골짜기

![얼음 골짜기 iPhone 17 기본 전후](assets/snakes-blender-final/ice-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender-final/ice-iphone17-default.jpg) | [보기](assets/snakes-blender-final/ice-iphone17-top.jpg) | [보기](assets/snakes-blender-final/ice-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender-final/ice-iphone17e-default.jpg) | [보기](assets/snakes-blender-final/ice-iphone17e-top.jpg) | [보기](assets/snakes-blender-final/ice-iphone17e-zoom3.jpg) |

### 햇살 물놀이장

![햇살 물놀이장 iPhone 17 기본 전후](assets/snakes-blender-final/pool-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender-final/pool-iphone17-default.jpg) | [보기](assets/snakes-blender-final/pool-iphone17-top.jpg) | [보기](assets/snakes-blender-final/pool-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender-final/pool-iphone17e-default.jpg) | [보기](assets/snakes-blender-final/pool-iphone17e-top.jpg) | [보기](assets/snakes-blender-final/pool-iphone17e-zoom3.jpg) |

### 황동 공방

![황동 공방 iPhone 17 기본 전후](assets/snakes-blender-final/workshop-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender-final/workshop-iphone17-default.jpg) | [보기](assets/snakes-blender-final/workshop-iphone17-top.jpg) | [보기](assets/snakes-blender-final/workshop-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender-final/workshop-iphone17e-default.jpg) | [보기](assets/snakes-blender-final/workshop-iphone17e-top.jpg) | [보기](assets/snakes-blender-final/workshop-iphone17e-zoom3.jpg) |

### 달빛 분화구

![달빛 분화구 iPhone 17 기본 전후](assets/snakes-blender-final/moon-iphone17-default.jpg)

| 기기 | 기본 | 위에서 | 3배 확대 |
|---|---|---|---|
| iPhone 17 | [보기](assets/snakes-blender-final/moon-iphone17-default.jpg) | [보기](assets/snakes-blender-final/moon-iphone17-top.jpg) | [보기](assets/snakes-blender-final/moon-iphone17-zoom3.jpg) |
| iPhone 17e | [보기](assets/snakes-blender-final/moon-iphone17e-default.jpg) | [보기](assets/snakes-blender-final/moon-iphone17e-top.jpg) | [보기](assets/snakes-blender-final/moon-iphone17e-zoom3.jpg) |

## 실제 움직임 확인

변환 값 검사에 더해 iPhone 17에서 정상 속도로 22개 고정 장면을 녹화한다. 같은 장면을 두 기기에서 XCTest로 실행해 장면마다 32장의 화면을 연속 저장하고 도착 칸도 검사한다. 다섯 맵의 걷기·오르기·내리기·네 말 모이기와 리프트 복귀·빙판·기어·컨베이어·파면·추진 유도선·분화구를 포함한다. 대표 장면의 화면 검사이며 모든 50개 경로의 전 구간을 녹화한 것은 아니다.

영상 원본은 `build/blender/motion/verified-*.mp4`이며, 지주를 고친 얼음은 `verified2-ice-*.mp4`, 출구를 고친 물놀이장은 `verified3-pool-*.mp4`가 최종본이다. 각 JSON에 사용한 앱 소스와 모델 해시를 기록한다. 해당 맵과 말 파일·앱 소스가 현재 파일과 일치하는 22개를 `final-video-inventory.json`으로 대조한다.

`simctl recordVideo`의 일부 H.264·HEVC 영상에는 완료 화면이 중간에 섞였다. 순차 디코딩에서도 같았지만 동시에 찍은 개별 화면은 시간순으로 정상이다. 따라서 아래 프레임 띠는 영상 인코더를 거치지 않은 XCTest 원본으로 만든다. 재생 속도를 바꾸거나 움직임 줄이기를 켜지 않는다. 번호와 초는 `app.launch()`가 돌아온 뒤 캡처를 요청한 순서·경과 시간이다.

원본 1,408장(두 기기 × 22장면 × 32장)과 `groups.json`, 선택한 프레임·해시를 담은 `selected-frames.json`은 `build/blender/motion/final-motion-awake3/`에 남긴다. 아래 29개 띠는 iPhone 17에서 장면당 6장을 골랐다.

### 화면에서 찾아 고친 문제

| 문제 | 수정과 재검증 |
|---|---|
| 정글짐 사다리 끝의 가로 손잡이가 말 몸통을 지난다([수정 전](assets/snakes-blender-final/motion-gym-handle-before.jpg)). | 손잡이를 통로 양옆으로 나눈다. 네 꼴·다섯 사다리 양끝의 실제 메시와 말 높이를 검사하고 손잡이 통과를 다시 촬영한다. |
| 얼음 객실의 채워진 벽·창이 말을 삼킨다. | 객실 바닥·벽·창틀을 나누어 내부를 비운다. 네 꼴 말의 탑승 공간을 검사한다. |
| 내리막의 공통 높이 보정 때문에 말이 홈에서 뜨거나 튜브 천장에 닿는다. | 홈의 실제 높이로 맞춘다. 중앙 받침이 있는 정글짐 30→9만 기존 높이를 유지한다. 각 맵의 대표 홈 표면과 튜브를 실제 메시로 검사한다. |
| 달 추진 유도선 문이 말 머리를 지난다. | 문 반지름과 중심 높이를 넓힌다. 네 꼴의 머리 통로를 검사한다. |
| 얼음 승하차 지주가 객실 중심을 관통한다. | 지주를 경로 옆으로 옮기고 가로대를 뻗는다. 다섯 경로의 양끝 공간을 검사한다. |
| 물놀이장 5칸에서 네모 말 몸통·받침이 슬라이드 출구에 묻힌다([수정 전](assets/snakes-blender-final/motion-pool-stack-before.jpg)). | 해당 출구에 네 받침의 여유 공간을 내고 오목한 면을 삼각화한다. 다섯 맵 합류 칸의 몸통과 물놀이장 받침 둘레 32점을 검사한다. |

각 문제는 수정 전 두 기기에서 회귀 시험 실패를 확인한 뒤 수정했다. 최종 관련 단위 99함수·190회씩과 현재 UI 결과는 앞의 검증 표에 기록한다. 경로 제어점, 시작·끝 칸, 객실 매다는 점과 재생 속도는 유지한다.

### 구름 정글짐 움직임

걷기, 6→27 끝 손잡이, 42→65 그물 사다리, 30→9 넓은 미끄럼틀, 39→18 튜브와 네 말 합류를 확인했다. 손잡이가 몸통을 가로지르던 문제가 사라졌고, 그물·튜브를 지날 때 머리가 덮개를 뚫고 나오지 않는다. 넓은 미끄럼틀에서는 말 받침이 중앙 받침을 따라간다. 대표 놀이탑과 뒤쪽 소품은 이동 구간을 침범하지 않는다.

정글짐 한 칸씩 걷기

![정글짐 한 칸씩 걷기](assets/snakes-blender-final/motion-gym-walk.jpg)

정글짐 그물 사다리 오르기

![정글짐 그물 사다리 오르기](assets/snakes-blender-final/motion-gym-climb.jpg)

정글짐 넓은 미끄럼틀의 중앙 받침

![정글짐 넓은 미끄럼틀의 중앙 받침](assets/snakes-blender-final/motion-gym-wide-slide.jpg)

정글짐 튜브 진입과 출구

![정글짐 튜브 진입과 출구](assets/snakes-blender-final/motion-gym-tube.jpg)

정글짐 네 말이 같은 칸에 모인다

![정글짐 네 말이 같은 칸에 모인다](assets/snakes-blender-final/motion-gym-stack.jpg)

정글짐 양옆 손잡이 통과

![정글짐 양옆 손잡이 통과](assets/snakes-blender-final/motion-gym-handle-after.jpg)


### 얼음 골짜기 움직임

7→25 객실의 승차·이동·하차·복귀, 62→45 터널, 29→10 홈, 27→29 빙판과 네 말 합류를 확인했다. 객실은 매다는 점을 케이블에 붙인 채 이동하며 말이 열린 내부에 들어간다. 도착한 말이 원래 크기로 돌아온 뒤 빈 객실이 곡선 0.48의 쉬는 자리로 복귀한다. 옮긴 지주는 승하차 중 객실 중심을 지나지 않는다. 객실이 떠난 자리에 사각형의 구운 그림자가 남지 않는다.

얼음 한 칸씩 걷기

![얼음 한 칸씩 걷기](assets/snakes-blender-final/motion-ice-walk.jpg)

얼음 열린 객실에 탑승해 오른다

![얼음 열린 객실에 탑승해 오른다](assets/snakes-blender-final/motion-ice-climb.jpg)

얼음 객실이 케이블을 따라 쉬는 자리로 돌아온다

![얼음 객실이 케이블을 따라 쉬는 자리로 돌아온다](assets/snakes-blender-final/motion-ice-return.jpg)

얼음 터널과 홈 내려가기

![얼음 터널과 홈 내려가기](assets/snakes-blender-final/motion-ice-tunnel.jpg)

얼음 열린 홈과 말 받침

![얼음 열린 홈과 말 받침](assets/snakes-blender-final/motion-ice-slide.jpg)

얼음 네 말이 같은 칸에 모인다

![얼음 네 말이 같은 칸에 모인다](assets/snakes-blender-final/motion-ice-stack.jpg)

빙판 칸에서 이어지는 미끄러짐

![빙판 칸에서 이어지는 미끄러짐](assets/snakes-blender-final/motion-ice-ice-slide.jpg)


### 햇살 물놀이장 움직임

8→26 은색 사다리, 28→5 워터슬라이드, 걷기와 네 말 합류를 확인했다. 말 받침은 슬라이드 바닥을 따라가며 큰 탑·차양·튜브 소품과 부딪히지 않는다. 합류 칸 출구의 여유 공간으로 네모 말 아래쪽이 파묻히던 문제를 고쳤고 네 받침이 타일 위에 선다. 파면은 두 물 구역의 높이와 방향을 지키며 이동한 뒤 숨는다. 마지막 프레임에 파면이나 구운 그림자 띠가 남지 않는다.

물놀이장 한 칸씩 걷기

![물놀이장 한 칸씩 걷기](assets/snakes-blender-final/motion-pool-walk.jpg)

물놀이장 은색 사다리 오르기

![물놀이장 은색 사다리 오르기](assets/snakes-blender-final/motion-pool-climb.jpg)

물놀이장 워터슬라이드 내려가기

![물놀이장 워터슬라이드 내려가기](assets/snakes-blender-final/motion-pool-slide.jpg)

물놀이장 네 말이 같은 칸에 모인다

![물놀이장 네 말이 같은 칸에 모인다](assets/snakes-blender-final/motion-pool-stack.jpg)

파면이 두 물 구역을 움직인 뒤 숨는다

![파면이 두 물 구역을 움직인 뒤 숨는다](assets/snakes-blender-final/motion-pool-wave.jpg)


### 황동 공방 움직임

9→31 황동 경로, 26→4 목재 슈트, 걷기·네 말 합류와 32→34 컨베이어 이동을 확인했다. 슈트 위의 받침 높이가 맞고 뒤쪽 시계·피스톤과 경로가 떨어져 있다. 기어 셋의 중심 위치는 고정된 채 살과 톱니의 각도만 바뀐다. 회전 전 살 모양이 판에 그림자로 고정되어 남는 현상은 보이지 않는다.

공방 한 칸씩 걷기

![공방 한 칸씩 걷기](assets/snakes-blender-final/motion-workshop-walk.jpg)

공방 황동 경로 오르기

![공방 황동 경로 오르기](assets/snakes-blender-final/motion-workshop-climb.jpg)

공방 목재 슈트 내려가기

![공방 목재 슈트 내려가기](assets/snakes-blender-final/motion-workshop-chute.jpg)

공방 네 말이 같은 칸에 모인다

![공방 네 말이 같은 칸에 모인다](assets/snakes-blender-final/motion-workshop-stack.jpg)

공방 세 기어가 자기 중심에서 회전한다

![공방 세 기어가 자기 중심에서 회전한다](assets/snakes-blender-final/motion-workshop-gear.jpg)

공방 롤러 칸을 따라 이동한다

![공방 롤러 칸을 따라 이동한다](assets/snakes-blender-final/motion-workshop-conveyor.jpg)


### 달빛 분화구 움직임

13→33 추진 유도선, 27→7 골짜기, 걷기·네 말 합류와 33→32 분화구 이동을 확인했다. 넓힌 문 안으로 머리가 지나며 받침은 유도선을 따라 오른다. 내려갈 때는 골짜기 표면과 받침 사이가 벌어지지 않는다. 착륙선·발사 철탑·탐사차는 말의 이동 구간을 가리지 않는다.

달 한 칸씩 걷기

![달 한 칸씩 걷기](assets/snakes-blender-final/motion-moon-walk.jpg)

달 추진 유도선의 넓힌 문을 통과한다

![달 추진 유도선의 넓힌 문을 통과한다](assets/snakes-blender-final/motion-moon-climb.jpg)

달 골짜기 표면을 따라 내려간다

![달 골짜기 표면을 따라 내려간다](assets/snakes-blender-final/motion-moon-gully.jpg)

달 네 말이 같은 칸에 모인다

![달 네 말이 같은 칸에 모인다](assets/snakes-blender-final/motion-moon-stack.jpg)

달 분화구 칸에서 이동한다

![달 분화구 칸에서 이동한다](assets/snakes-blender-final/motion-moon-crater.jpg)


두 각도 Blender 미리보기와 네 말의 실루엣은 [모델 모음](assets/snakes-blender-final/model-previews.jpg)에서 볼 수 있다. 앱의 숫자와 조명은 이 미리보기와 별도로 조합한다.

## 제작과 앱 연결에서 정한 것

- 실제 움직임 검사에서 찾은 손잡이·객실·튜브·원형 문 간섭을 고친다. 정글짐 손잡이는 통로 양옆에 두고 객실은 속을 비운다. 내리막 말은 홈 표면에 붙이되 정글짐 30→9의 중앙 받침 높이는 유지한다. 달 원형 문은 키 큰 말이 지날 여유를 넓힌다. 얼음 승하차 기둥은 경로 옆으로 옮겨 객실 중심을 관통하지 않게 한다. 물놀이장 5칸 출구에는 네 받침의 여유 공간을 내고 오목한 면을 삼각화해 합류한 말이 묻히지 않게 한다. 경로 제어점·시작·끝 칸과 재생 속도는 유지한다.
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

## 한계

실기기의 GPU 시간·발열·장시간 메모리는 측정하지 않았다. 프레임 값은 시뮬레이터의 `SceneEvents.Update` 간격이며 GPU 렌더 시간이나 실기기 FPS를 뜻하지 않는다. 파일 최초 읽기 시간은 앱 프로세스 기준이며 운영체제 파일 캐시는 따뜻할 수 있다. 가장 가까운 3배 확대에서는 1024² 아틀라스와 저폴리곤 곡면의 한계가 보인다. 여러 경로가 교차해 일부 숫자를 가리는 기존 배치는 엔진 좌표를 지키기 위해 유지한다.

## 코드 검토

### 규약(Standards)

하드 위반 0건, 판단 사항 0건이다. 이전 Blender 예외 전파 누락은 `--python-exit-code 1`로 수정한다. 기존 구조와 범위를 유지하며 삭제한 절차 조형의 잔여 참조가 없음을 확인한다.

### 명세(Spec)

확정 지적 1건을 수정한다. 달 분화구 테가 네 번째 말의 중심을 침범했으며, 회귀 시험은 인접 발사 받침의 금속 테도 찾아낸다. 분화구를 구석으로 줄이고 금속 표식을 평면으로 바꾼 뒤 두 기기에서 통과한다. 나머지 기존 지적인 카메라·체크무늬·중간 보고는 수정된 코드와 캡처에서 해소를 확인한다.

앞선 읽기 검토의 규약 지적은 0건이고 명세 지적 1건을 수정했다. 이후 움직임 화면 검사에서 확인한 간섭과 표면 높이 문제 여섯 가지도 회귀 시험·재녹화로 수정한다. 읽기 검토와 실행 검증은 구분한다.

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
0cbc5ac docs(snakes): 모델 구현과 남은 전체 검증을 기록한다
4517c1e test(snakes): 다섯 맵의 움직임 고정 장면을 고른다
1548e50 fix(snakes): 키 큰 말의 이동 통로와 탑승 공간을 맞춘다
a5a69af fix(snakes): 리프트 승하차 지주를 객실 통로 밖으로 옮긴다
c2bed3a test(snakes): 다섯 맵의 실제 움직임을 연속 화면으로 남긴다
47604ea fix(snakes): 슬라이드 출구의 네 말 합류 자리를 비운다
```
