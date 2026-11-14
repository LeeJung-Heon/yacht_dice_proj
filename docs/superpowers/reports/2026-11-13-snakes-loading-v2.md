# 뱀주사위 로딩 화면 추가 수정 결과

`CODEX-snakes-loading-v2.md`의 배경·실패 화면·전환 시간 세 항목을 수정했다. `feat/snakes-loading`에서 Xcode 27.1과 전용 derivedData를 사용했다. iPhone 17과 iPhone 17e의 지정 시뮬레이터만 사용했다.

## 배경과 실패 화면

기존 Blender 장면과 구도는 유지하면서 카메라 뒤에 맵별 배경을 렌더했다. 외부 자산을 내려받거나 의존성을 추가하지 않았다. 구름 정글짐은 아침 하늘과 둥근 구름, 얼음 골짜기는 눈 안개, 물놀이장은 파란 여름 하늘과 흰 구름으로 구분했다. 공방에는 나뭇결·판재 틈·따뜻한 작업등 빛을 넣었다. 달에는 검푸른 우주·별·구면에 투영한 지구를 넣었다. 어두운 그라디언트의 띠 현상을 막기 위해 Blender 배경 텍스처는 부동소수점 정밀도로 만든다.

공용 덮개는 하단색과 전경색을 입력받는다. 하단색은 렌더한 각 JPEG의 아래쪽 30행 중앙값과 맞췄다. 밝은 맵에는 진한 글자와 말, 공방·달에는 밝은 글자와 말을 쓴다. 어두운 덮개에서는 상태 막대도 밝게 보이며, 아래의 게임 화면은 기존 밝은 테마를 유지한다.

실패하면 맵 이름 아래에 “판을 불러오지 못했다”를 표시한다. 재시도 버튼은 최소 64pt 높이이며, 큰 글자에서 내용 높이에 맞춰 늘어난다. 테마의 글자색과 바탕색을 뒤집어 버튼을 만들었으며 두 색의 대비는 맵별 6.09:1~16.70:1이다. 실패 화면의 그라디언트는 큰 제목 뒤까지 올라와 그림 위에서도 읽힌다. 큰 글자의 나가기 아이콘은 48pt 버튼 안에 유지한다.

## 전후 화면

왼쪽은 첫 구현의 캡처이며 오른쪽은 이번 수정 후 캡처다.

### iPhone 17

| 화면 | 수정 전 | 수정 후 |
|---|---|---|
| 구름 정글짐 | <img src="snakes-loading/loading-gym-17.jpg" width="200"> | <img src="snakes-loading-v2/loading-gym-17.jpg" width="200"> |
| 얼음 골짜기 | <img src="snakes-loading/loading-ice-17.jpg" width="200"> | <img src="snakes-loading-v2/loading-ice-17.jpg" width="200"> |
| 햇살 물놀이장 | <img src="snakes-loading/loading-pool-17.jpg" width="200"> | <img src="snakes-loading-v2/loading-pool-17.jpg" width="200"> |
| 황동 공방 | <img src="snakes-loading/loading-workshop-17.jpg" width="200"> | <img src="snakes-loading-v2/loading-workshop-17.jpg" width="200"> |
| 달빛 분화구 | <img src="snakes-loading/loading-moon-17.jpg" width="200"> | <img src="snakes-loading-v2/loading-moon-17.jpg" width="200"> |
| 실패 화면 | <img src="snakes-loading/loading-failure-17.jpg" width="200"> | <img src="snakes-loading-v2/loading-failure-17.jpg" width="200"> |

### iPhone 17e

| 화면 | 수정 전 | 수정 후 |
|---|---|---|
| 구름 정글짐 | <img src="snakes-loading/loading-gym-17e.jpg" width="200"> | <img src="snakes-loading-v2/loading-gym-17e.jpg" width="200"> |
| 얼음 골짜기 | <img src="snakes-loading/loading-ice-17e.jpg" width="200"> | <img src="snakes-loading-v2/loading-ice-17e.jpg" width="200"> |
| 햇살 물놀이장 | <img src="snakes-loading/loading-pool-17e.jpg" width="200"> | <img src="snakes-loading-v2/loading-pool-17e.jpg" width="200"> |
| 황동 공방 | <img src="snakes-loading/loading-workshop-17e.jpg" width="200"> | <img src="snakes-loading-v2/loading-workshop-17e.jpg" width="200"> |
| 달빛 분화구 | <img src="snakes-loading/loading-moon-17e.jpg" width="200"> | <img src="snakes-loading-v2/loading-moon-17e.jpg" width="200"> |
| 실패 화면 | <img src="snakes-loading/loading-failure-17e.jpg" width="200"> | <img src="snakes-loading-v2/loading-failure-17e.jpg" width="200"> |

### 최대 접근성 글자 크기

실패 UI 시험은 `UICTContentSizeCategoryAccessibilityXXXL`에서 버튼 높이·누르기 가능 여부·실패 안내·재시도 후 준비 완료를 확인한다.

| iPhone 17 | iPhone 17e |
|---|---|
| <img src="snakes-loading-v2/loading-failure-large-17.jpg" width="240"> | <img src="snakes-loading-v2/loading-failure-large-17e.jpg" width="240"> |

## 실제 흐림 검증

기존 구현은 `visible = false`로 제거 전환을 시작하고 별도 타이머를 기다렸다. 최종 구현은 덮개를 유지한 채 `ContinuousClock`의 실제 경과 시간으로 명시적인 `opacity`를 계산해 약 16ms 간격으로 갱신한다. 장면·표시기 갱신과 함께 암시적 애니메이션이 생략되거나 다시 시작되는 영향을 피한다. 투명도 0을 전달한 뒤 16ms를 더 기다려 마지막 갱신이 표시될 여유를 두고 덮개를 제거한다. 투명도를 읽는 부분은 `SnakesLoadingOverlay`에 두어 판의 RealityView까지 매 프레임 갱신하지 않는다. 설정값은 일반 250ms, 동작 줄이기 120ms다. 첫 프레임이 준비된 뒤에만 흐림을 시작하고, 완료까지 주사위 입력을 막는 기존 규칙은 유지한다.

아래 프레임 띠는 녹화 원본을 처음부터 디코딩해 30fps로 추출했다. 앱 시작 화면과 덮개 등장 구간을 제외하고, 덮개의 안정된 프레임과 마지막 해제 구간을 기준으로 추출했다. 최종 영상은 한 기기씩 녹화했다. 각 프레임 아래의 숫자는 영상의 시각이며 간격은 33.3ms다. 중간 단계 수는 덮개와 판의 고정 영역 픽셀 차이로 후보를 찾고 프레임 띠에서 직접 확인했다. 픽셀 혼합값은 SwiftUI의 내부 opacity와 동일한 값으로 취급하지 않는다. 양쪽 완전한 상태 사이의 구간은 샘플링 오차가 있어 설정 시간과 함께 판정한다.

| 맵/설정 | iPhone 17 중간 단계 | iPhone 17e 중간 단계 |
|---|---:|---:|
| 구름 정글짐 | [6장](snakes-loading-v2/transition-gym-17.jpg) · [영상](snakes-loading-v2/loading-gym-17.mp4) | [7장](snakes-loading-v2/transition-gym-17e.jpg) · [영상](snakes-loading-v2/loading-gym-17e.mp4) |
| 얼음 골짜기 | [7장](snakes-loading-v2/transition-ice-17.jpg) · [영상](snakes-loading-v2/loading-ice-17.mp4) | [6장](snakes-loading-v2/transition-ice-17e.jpg) · [영상](snakes-loading-v2/loading-ice-17e.mp4) |
| 햇살 물놀이장 | [6장](snakes-loading-v2/transition-pool-17.jpg) · [영상](snakes-loading-v2/loading-pool-17.mp4) | [6장](snakes-loading-v2/transition-pool-17e.jpg) · [영상](snakes-loading-v2/loading-pool-17e.mp4) |
| 황동 공방 | [6장](snakes-loading-v2/transition-workshop-17.jpg) · [영상](snakes-loading-v2/loading-workshop-17.mp4) | [7장](snakes-loading-v2/transition-workshop-17e.jpg) · [영상](snakes-loading-v2/loading-workshop-17e.mp4) |
| 달빛 분화구 | [6장](snakes-loading-v2/transition-moon-17.jpg) · [영상](snakes-loading-v2/loading-moon-17.mp4) | [6장](snakes-loading-v2/transition-moon-17e.jpg) · [영상](snakes-loading-v2/loading-moon-17e.mp4) |
| 동작 줄이기 | [3장](snakes-loading-v2/transition-reduced-17.jpg) · [영상](snakes-loading-v2/loading-reduced-17.mp4) | [3장](snakes-loading-v2/transition-reduced-17e.jpg) · [영상](snakes-loading-v2/loading-reduced-17e.mp4) |

정글짐 일반 전환을 전후로 비교한다.

수정 전:

![수정 전 전환](snakes-loading/transition-gym-17.jpg)

수정 후:

![수정 후 전환](snakes-loading-v2/transition-gym-17.jpg)

동작 줄이기:

![120ms 전환](snakes-loading-v2/transition-reduced-17e.jpg)

일반 전환은 두 기기의 다섯 맵 모두 서로 다른 중간 단계가 6장 이상 나타났다. 동작 줄이기에서는 말의 위치가 고정되고 밝기만 천천히 바뀌며, 짧은 교차 흐림이 끝난 뒤 판을 보인다. 모든 전환에서 빈 판이나 회색 틀을 확인하지 못했다. 640px·30fps 공유 영상과 프레임별 혼합 추정값은 이 보고서 옆 `snakes-loading-v2/`에 남겼다. 프레임 띠를 추출한 원본 녹화는 `/tmp/snakes-v2-recordings/`에 보관했다.

## 크기와 검증

| 그림 | 바이트 |
|---|---:|
| `snakes-loading-gym.jpg` | 96,176 |
| `snakes-loading-ice.jpg` | 92,336 |
| `snakes-loading-moon.jpg` | 78,049 |
| `snakes-loading-pool.jpg` | 101,648 |
| `snakes-loading-token.circle.png` | 24,360 |
| `snakes-loading-token.diamond.png` | 24,613 |
| `snakes-loading-token.square.png` | 26,040 |
| `snakes-loading-token.triangle.png` | 23,334 |
| `snakes-loading-workshop.jpg` | 113,248 |

그림 합계는 **579,804바이트**이며 첫 구현보다 38,996바이트 늘었다. JPEG 한 장 300KB와 새 그림 전체 2MB 예산을 충족한다. Debug 시뮬레이터 앱은 125,073,754바이트이며 첫 구현 최종 앱보다 123,492바이트 늘었다.

- 새 단위 시험은 일반·동작 줄이기 모두 흐림 도중 덮개가 제거되는 기존 동작에서 실패했다. 수정 후 실제 완료까지 덮개를 유지하고 준비 완료를 알리는 동작을 통과했다.
- 실패 UI 시험은 안내가 없던 기존 화면에서 실패했다. 수정 후 최대 접근성 글자 크기로 통과했다.
- 두 기기에서 뱀주사위 앱 단위 시험 107개와 기존 UI 28개·로딩 UI 5개를 모두 통과했다. 최종 검증은 2026년 11월 14일에 마쳤다.
- GameCore 뱀주사위 시험 61개를 통과했다.
- Debug 테스트 빌드와 Release 빌드를 통과했다.
- 실제 VoiceOver 음성 낭독은 이번에도 수동 실행하지 않았다. 앱 전체 시험은 범위에 포함하지 않았다. push·merge는 하지 않았다.

상세 결과는 `/tmp/snakes-v2-accepted-unit-17.xcresult`, `/tmp/snakes-v2-accepted-ui-17.xcresult`, `/tmp/snakes-v2-accepted-unit-17e.xcresult`, `/tmp/snakes-v2-accepted-ui-17e.xcresult`에 남겼다. 렌더 스크립트는 `Tools/Blender/keyart.py`이며 `caffeinate -dimsu bash Tools/Blender/build.sh keyart`로 재생성한다.
