# 뱀주사위 맵 로딩 화면

추가 지시의 배경·실패 화면·전환 수정과 전후 비교는 [후속 보고서](2026-11-13-snakes-loading-v2.md)에 기록했다.

2026-11-13, `feat/snakes-loading`에서 작업했다. 기준은 main `f3f8b67`, 빌드 번호는 33이다. Xcode 27.1과 전용 `codex-snakes-loading` derivedData를 사용했다. 지정된 iPhone 17과 iPhone 17e(iOS 26.5)에서만 실행했다.

## 구현

공용 `SceneLoadingCover`는 제목·그림·강조색·표시기·재시도·나가기 동작을 받는다. 뱀주사위는 다섯 맵의 대표 그림과 네 말 실루엣을 연결한다. 화면에는 맵 이름만 쓰며, 실패하면 다시 시도를 보인다.

200ms 전에 판의 첫 갱신이 끝나면 덮개를 생략한다. 덮개를 띄운 뒤에는 최소 600ms를 유지하고 250ms 동안 흐려진다. RealityView에 현재 모형을 붙인 뒤 세 번째 장면 갱신을 기다린다. 동작 줄이기에서는 말의 위치를 고정하고 투명도만 바꾸며 120ms 동안 걷는다. 전환이 끝날 때까지 굴리기를 막는다.

환경광의 픽셀 계산도 백그라운드 미리 읽기에 포함하고 만들어 둔 조명을 복제한다. 판 생성의 긴 메인 스레드 구간을 줄여 표시기의 갱신을 유지한다.

로딩 중의 서버 갱신은 재생 대기열을 비우고 최신 칸에 바로 반영한다. 덮개가 걷힐 때 예전 모형으로 되돌리지 않는다. 서버의 시간 규칙은 바꾸지 않았다. 나가기는 덮개에서도 기존 확인 동작을 사용한다.

메뉴에서 맵을 누를 때, 방에서 맵이 정해질 때, 로컬·온라인 경기의 맵이 확정될 때 미리 읽는다. 같은 파일의 진행 중인 읽기를 공유하고, 원본은 말과 최근 맵 둘까지 남긴다. 실패한 읽기는 진행 중 목록에서 제거해 재시도를 허용한다.

덮개의 접근성 식별자는 `snakes.loading`이며 “맵 이름 판을 준비하고 있다”를 읽는다. 제목과 장식 그림은 중복해서 읽지 않는다. 덮개는 모달 요소이며, 해제 완료 후 판으로 초점을 옮긴다. `snakes.board`의 “불러오는 중”/“준비됨” 계약을 유지한다.

`-snakesLoadDelay <ms>`와 `-snakesLoadFail`은 DEBUG에서만 동작한다. 실패 인자는 첫 시도를 실패시키고 다시 시도는 실제 파일을 읽는다. 출시 빌드에 두 실행 인자 문자열이 없음을 확인했다.

## 구간별 측정

게임 화면에서 파일 읽기를 시작한 시점부터 측정했다. 앱 실행·시스템 시작 화면 시간은 포함하지 않는다. 기준 버전은 원래 로딩 흐름에 동일한 읽기·생성 계측과 세 번째 장면 갱신 계측만 넣어 다시 빌드했다. 각 값은 정글짐 한 번의 측정이며 시뮬레이터·동시 시험 부하의 영향을 받는다. 장면 갱신은 GPU 완료 시간을 직접 재는 값이 아니므로 전환 영상도 함께 확인했다.

| 기기 | 조건 | 파일 읽기 ms | 판 생성 ms | 생성 후 첫 갱신 대기 ms | 덮개 |
|---|---|---:|---:|---:|---|
| iPhone 17 | 기준 | 839.52 | 106.69 | 53.54 | 기존 진행 표시 |
| iPhone 17 | 첫 진입 | 759.50 | 13.26 | 65.40 | 표시 |
| iPhone 17 | 미리 읽기 | 0.02 | 8.98 | 229.29 | 생략 |
| iPhone 17e | 기준 | 775.28 | 109.24 | 64.68 | 기존 진행 표시 |
| iPhone 17e | 첫 진입 | 745.18 | 13.35 | 70.24 | 표시 |
| iPhone 17e | 미리 읽기 | 0.01 | 8.19 | 223.35 | 생략 |

기준 영상에서는 파일을 읽는 동안 빈 판 영역과 작은 진행 표시가 노출됐다. 새 영상은 완성된 판 위에서 대표 그림이 흐려지며, 전환 프레임 띠에서 빈 판이나 회색 틀이 사이에 끼지 않는 것을 확인했다. 측정 JSON은 `snakes-loading/metrics-*.json`에 보관했다. 기준 첫 갱신 대기는 RealityView 부착부터, 새 구현은 생성 완료부터 재므로 새 값에는 SwiftUI의 부착 대기도 포함된다.

[기준 iPhone 17 프레임](snakes-loading/baseline-strip-17.jpg) · [기준 iPhone 17e 프레임](snakes-loading/baseline-strip-17e.jpg)

## 맵별 캡처

지연 인자 6000ms로 덮개를 유지해 촬영했다. 실제 맵 지정이 적용되는 이동 장면을 사용했다.

| 맵 | iPhone 17 | iPhone 17e |
|---|---|---|
| 구름 정글짐 | <img src="snakes-loading/loading-gym-17.jpg" width="220"> | <img src="snakes-loading/loading-gym-17e.jpg" width="220"> |
| 얼음 골짜기 | <img src="snakes-loading/loading-ice-17.jpg" width="220"> | <img src="snakes-loading/loading-ice-17e.jpg" width="220"> |
| 햇살 물놀이장 | <img src="snakes-loading/loading-pool-17.jpg" width="220"> | <img src="snakes-loading/loading-pool-17e.jpg" width="220"> |
| 황동 공방 | <img src="snakes-loading/loading-workshop-17.jpg" width="220"> | <img src="snakes-loading/loading-workshop-17e.jpg" width="220"> |
| 달빛 분화구 | <img src="snakes-loading/loading-moon-17.jpg" width="220"> | <img src="snakes-loading/loading-moon-17e.jpg" width="220"> |
| 실패와 다시 시도 | <img src="snakes-loading/loading-failure-17.jpg" width="220"> | <img src="snakes-loading/loading-failure-17e.jpg" width="220"> |

동작 줄이기 화면과 [표시기 연속 화면](snakes-loading/reduced-strip-17e.jpg)도 촬영했다. [iPhone 17](snakes-loading/loading-reduced-17.jpg) · [iPhone 17e](snakes-loading/loading-reduced-17e.jpg)

## 전환 프레임

각 띠는 33.3ms 간격으로 20장을 뽑았다. 시작 시각은 `transitions.json`에 기록했다. 전환 녹화는 `loading-맵-기기.mp4`에 남겼다. 최종 나가기 재검사는 `/tmp/snakes-shared-exit-v2-17.xcresult`, `/tmp/snakes-shared-exit-v2-17e.xcresult`에 남겼다.

| 맵 | iPhone 17 | iPhone 17e |
|---|---|---|
| gym | [프레임 띠](snakes-loading/transition-gym-17.jpg) | [프레임 띠](snakes-loading/transition-gym-17e.jpg) |
| ice | [프레임 띠](snakes-loading/transition-ice-17.jpg) | [프레임 띠](snakes-loading/transition-ice-17e.jpg) |
| pool | [프레임 띠](snakes-loading/transition-pool-17.jpg) | [프레임 띠](snakes-loading/transition-pool-17e.jpg) |
| workshop | [프레임 띠](snakes-loading/transition-workshop-17.jpg) | [프레임 띠](snakes-loading/transition-workshop-17e.jpg) |
| moon | [프레임 띠](snakes-loading/transition-moon-17.jpg) | [프레임 띠](snakes-loading/transition-moon-17e.jpg) |

![iPhone 17 전환](snakes-loading/transition-gym-17.jpg)

![iPhone 17e 전환](snakes-loading/transition-gym-17e.jpg)

## 그림과 앱 크기

Blender 5.3.0에서 기존 다섯 장면과 `tokens.py`를 재사용했다. `bash Tools/Blender/build.sh keyart`로 다시 만든다. JPEG는 720×1280, PNG는 투명 배경 160×200이다. 외부 자산과 애드온은 쓰지 않았다.

| 파일 | 바이트 |
|---|---:|
| snakes-loading-gym.jpg | 93,217 |
| snakes-loading-ice.jpg | 91,657 |
| snakes-loading-moon.jpg | 62,231 |
| snakes-loading-pool.jpg | 97,589 |
| snakes-loading-token.circle.png | 24,360 |
| snakes-loading-token.diamond.png | 24,613 |
| snakes-loading-token.square.png | 26,040 |
| snakes-loading-token.triangle.png | 23,334 |
| snakes-loading-workshop.jpg | 97,767 |

그림 합계는 **540,808바이트**다. JPEG 한 장 300KB, 다섯 장 1.5MB, 새 그림 전체 2MB 예산을 모두 충족한다. 비압축 Debug 시뮬레이터 앱은 124,095,660바이트에서 124,950,262바이트로 **854,602바이트 증가**했다. IPA 다운로드 크기와는 다른 값이다.

## 검증 결과

- 조명 계산을 백그라운드로 옮긴 최종 코드에서 앱 뱀주사위 단위 시험 106개를 두 기기 모두 다시 통과했다.
- 기존 뱀주사위 UI 28개를 두 기기에서 모두 통과했다. 메뉴·이어 하기·온라인·이동·겹침·큰 글자·결과·보상 화면을 포함한다.
- 최종 로딩 UI 5개를 두 기기에서 통과했다. 다섯 맵의 제목과 해제, 실패 재시도, 로딩 중 나가기, 미리 읽기 계측, 가짜 서버의 덮개 중 갱신을 검증했다. 가짜 서버가 900ms 뒤 실제 전송 경로로 수를 갱신하며, 해제 후 네 좌석의 칸이 갱신되고 추가 재생으로 바뀌지 않는지 확인했다.
- 처음 전체 실행에서는 새 로딩 시험이 흐림 종료 전에 “준비됨”을 확인해 기기마다 한 번 실패했다. 완료 값을 기다리도록 수정했다. 이후 모달 덮개와 시스템 확인창의 나가기 단추가 함께 검색되는 것을 확인해 시스템 확인창을 제목으로 지정했고, 최종 다섯 UI 시험은 두 기기 모두 통과했다. 맵 지정이 이동 장면에만 적용되는 기존 시험 장치도 반영해 맵 이름을 정확히 검증했다.
- 헤더와 덮개의 나가기 처리를 같은 함수로 정리한 뒤 Debug 구성을 명시한 나가기 시험을 두 기기에서 다시 통과했다. 그 직전 구성 생략 실행은 이전 시험 바이너리를 선택해 이미 수정한 단추 중복 검색으로 실패했으므로 최종 결과에서 제외했다.
- GameCore 뱀주사위 시험 61개가 통과했다.
- Debug 테스트 빌드와 Release 빌드가 통과했다. 이번 변경의 `any Error` 경고를 정리했다. 기존 코드와 SDK의 경고는 범위를 넓혀 수정하지 않았다.
- 접근성 트리의 라벨과 식별자를 자동 시험으로 확인했다. 실제 VoiceOver 음성 낭독은 수동 실행하지 않았다.
- 앱 전체 시험은 요청 범위에서 제외했다. push와 merge는 하지 않았다.

전체 결과는 `test-results.json`, 크기는 `sizes.json`, 구간 시간은 `metrics-*.json`에 기록했다. 상세 xcresult는 `/tmp/snakes-verified-17.xcresult`, `/tmp/snakes-verified-17e.xcresult`, `/tmp/snakes-final-tests-v2-17.xcresult`, `/tmp/snakes-final-unit-17e.xcresult`, `/tmp/snakes-accepted-tests-17.xcresult`, `/tmp/snakes-accepted-tests-17e.xcresult`에 남겼다. 최종 나가기 재검사는 `/tmp/snakes-shared-exit-v2-17.xcresult`, `/tmp/snakes-shared-exit-v2-17e.xcresult`에 남겼다.
