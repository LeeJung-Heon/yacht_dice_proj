# 섯다 첫 패 족보 UI 작업 보고

`feat/seotda-first-card` 워크트리에서 작업했다. 시작과 최종 시험 전에 `xcodegen generate`를 실행했다. 지정한 iPhone 17·17e만 사용했으며 사용자 브라우저 탭을 열거나 읽지 않았다. 읽기 전용 파일·계산부·고정 장면은 변경하지 않았고 push·merge는 하지 않았다.

## 구현과 정한 것

- 첫 패를 편 뒤부터 둘째 패를 펼 때까지 사다리 배지를 표시한다. `firstOutcomes`와 `SeotdaGuide.ladder`를 그대로 사용하며 최고 족보·단계·최빈 동률을 표시한다. 가능한 칸은 색과 너비로 함께 구분한다.
- 편 첫 패나 배지는 목록을 열고 닫으며, 뒷면 패의 누르기·끌기는 펼치기만 수행한다. 목록은 순위·장수를 읽고 같은 단계의 다른 족보를 별도 행으로 유지한다. 특수패는 기본 단계에 두고 ※ 표시와 기존 안내의 음성 설명을 붙인다.
- 닫기 단추·바깥 누르기·VoiceOver 닫기·Escape를 연결한다. 명시적으로 닫으면 원래 패나 배지로 접근성 초점을 돌린다. 첫 패 공개 때만 요약을 알리고 둘째 공개에서는 기존 실제 족보 알림을 유지한다.
- 둘째 패를 펼치면 목록과 후보 배지가 사라지고 한 칸 사다리와 `seotda.myHand`로 이어진다. 베팅에 의한 공개도 같으며 새 판·패 교체·앤티·재경기에서 펼침 상태를 초기화한다.
- 일반 글자는 내 자리의 베팅 금액을 이름 줄에 두고 배지 공간을 미리 확보한다. 4인 판돈은 좌우 상대 좌석 사이에 두며, 목록은 실제 빈 공간 안에서 최대 144pt로 스크롤한다. 목록을 열어도 좌석·판돈·내 패·다섯 베팅 단추의 위치는 유지한다.
- AX5는 내 자리 다음에 높이 440pt의 목록을 두고 판 전체를 세로로 읽는다. 단계 아래에 족보 이름과 장수를 나란히 놓으며 글자를 줄이거나 생략하지 않는다. 동작 줄이기에서는 목록 전환 애니메이션을 생략한다.
- 식별자는 `seotda.firstOutcome.badge`, `list`, `close`, `row.<step>-<n>`을 사용한다. `n`은 같은 단계 안에서 1부터 센다. 바깥 묶음에는 식별자를 붙이지 않는다.

## 커밋

- `0b3ed13` 첫 패 사다리 배지를 표시한다.
- `7e9e6e9` 판 안의 후보 목록과 닫기 동작을 연결한다.
- `2abfbaa` 실제 족보 확정과 새 판 초기화를 처리한다.
- `84caf13` 작은 온라인 판의 목록 공간을 확보한다.
- `ae0d3ba` 실제 경계 측정·AX5·접근성·동작 줄이기 검증을 보완한다.
- `01259c4` AX5의 이름과 장수 배치를 시안에 맞춘다.

## 검증 결과

최종 코드 `01259c4`에서 지정한 두 시뮬레이터로 검증했다. 다음 숫자는 매개변수가 있는 시험의 개별 실행을 포함하며 재실행을 중복 집계하지 않는다.

| 시험 범위 | iPhone 17 · iOS 27.0 | iPhone 17e · iOS 27.2 |
| --- | ---: | ---: |
| YachtDiceTests | 898 통과 · 26 건너뜀 | 898 통과 · 26 건너뜀 |
| SeotdaUITests | 21 통과 | 21 통과 |
| SeotdaOnlineUITests | 2 통과 | 2 통과 |
| MatgoUITests | 35 통과 | 35 통과 |
| 합계 | 956 통과 · 26 건너뜀 | 956 통과 · 26 건너뜀 |

지시문의 전체 명령을 실행했으나 호스트가 17:55:08부터 21:22:27까지 덮개 닫힘으로 잠들어 섯다 UI 시험에 연결 끊김과 시간 초과가 발생했다. 해당 실행을 중단하고 같은 코드로 YachtDiceTests·SeotdaUITests·SeotdaOnlineUITests 전체를 다시 실행했다. 재검증은 각 기기 921 통과·0 실패·26 건너뜀으로 종료했다. MatgoUITests는 잠자기 전에 두 기기 모두 35개가 통과한 최종 코드의 결과를 사용한다. 따라서 위 표는 전체 실행과 재검증을 합친 결과이며 한 번의 전체 실행 성공을 뜻하지 않는다.

건너뛴 26개는 기존 `YACHT_SUPABASE_E2E=1` 조건의 Supabase 시험 25개와 CupPongPhoto 시험 1개다. 실제 백엔드 통합 검증은 수행하지 않았다. 첫 공개·목록 열기와 닫기·중복 단계·특수패·둘째 공개·새 판 초기화·베팅 공개·온라인 장면·L/AX5·동작 줄이기를 새 UI 시험 6개로 검증했다. 기존 섯다 온라인·맞고 시험 파일은 변경하지 않았다.

접근성 이름과 요소 경계는 자동 시험으로 확인하고 최종 화면을 직접 검토했다. VoiceOver 닫기 동작과 초점 복귀를 구현했으나 실제 VoiceOver 제스처를 이용한 수동 검증은 수행하지 않았다.

시험 증거는 워크트리의 무시 경로 `.superpowers/seotda-first-card/`에 보관한다.

- `recovered.xcresult`, `recovered.log`, `recovered-summary.json`, `recovered-tests.json`에 재검증 성공 결과를 보관한다.
- `final.xcresult`, `final.log`, `interrupted-summary.json`, `interrupted-tests.json`에 잠자기의 영향을 받은 전체 실행 결과를 보관한다. 중단 과정에서 일부 진단 로그 수집 경고가 있었으며 결과 요약과 시험 트리는 추출했다.
- `matgo-passed.json`에 두 기기의 맞고 35개 통과 결과를, `sleep-events.log`에 호스트 잠자기·깨우기 시각을 보관한다.

## 최종 캡처

재검증 결과에서 PNG를 추출했다. `.superpowers/seotda-first-card/captures/17/`과 `.superpowers/seotda-first-card/captures/17e/`에 각각 27개를 보관한다. 아래 파일명은 두 폴더에 공통으로 존재한다.

| 장면 | 파일명 |
| --- | --- |
| 첫 패 배지 · L | `seotda-first-badge-L.png` |
| 후보 목록 · L | `seotda-first-list-L.png` |
| 실제 족보 확정 · L | `seotda-first-confirmed-L.png` |
| 2인 배지·목록 · AX5 | `seotda-first-badge-two-my-turn-AX5.png`, `seotda-first-list-two-my-turn-AX5.png` |
| 4인 배지·목록 · L | `seotda-first-badge-four-my-turn-L.png`, `seotda-first-list-four-my-turn-L.png` |
| 4인 배지·목록 · AX5 | `seotda-first-badge-four-my-turn-AX5.png`, `seotda-first-list-four-my-turn-AX5.png` |
| 온라인 배지·목록 · L | `seotda-first-badge-online-my-turn-L.png`, `seotda-first-list-online-my-turn-L.png` |
| 온라인 배지·목록 · AX5 | `seotda-first-badge-online-my-turn-AX5.png`, `seotda-first-list-online-my-turn-AX5.png` |
| 온라인 특수패 | `seotda-first-online-my-turn-special-L.png` |
| 상대 차례 배지·목록 | `seotda-first-opponent-turn-badge-L.png`, `seotda-first-opponent-turn-list-L.png` |
| 확정 · 동작 줄이기 · L/AX5 | `seotda-first-confirmed-L-reduced.png`, `seotda-first-confirmed-AX5-reduced.png` |
| 베팅 단추 도달 · AX5 | `seotda-first-actions-two-my-turn-AX5.png`, `seotda-first-actions-four-my-turn-AX5.png`, `seotda-first-actions-online-my-turn-AX5.png` |

작은 화면의 일반 목록이 상대와 내 패 사이에 들어가고 AX5에서는 이름과 장수가 같은 줄에 놓이는 것을 확인했다. 전체 캡처와 시험 번들은 이 워크트리에 남기며 저장소에는 보고서와 코드만 커밋한다.
