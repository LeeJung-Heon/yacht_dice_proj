# 활쏘기 결승 관전 반응 수정 보고서

## 원인

기준 커밋은 `0259232`다. 지정한 Archery iPhone 17과 17e에서 원래 `TournamentFlowUITests.test_준결승에서_지면_결승_보기로_관전한다`가 모두 127행 키보드 검사에서 실패했다. 추가 전달된 main 시험 결과도 두 기기 모두 실패이므로, 최초 지시문의 “17e 통과”는 정정한다.

결승 고정 데이터는 `MoveLog<Archery>.awaitingOpening()`이다. 관전자는 가위바위보 입력 화면을 띄우지 않는다. `ArcheryScreen`은 `needsOpening`이 참이면 사로 생성 작업을 반환하지만, 동시에 `loading.ready`가 거짓인 동안 전체 VStack의 터치와 접근성을 차단했다. 이 범위에 `spectator.react`도 들어 있었다. `loading.begin()`조차 실행되지 않아 덮개도 들판도 없는 어두운 화면에 머물렀다. 단추의 `isEnabled`는 참이어도 실제 탭은 차단되므로 키보드가 열리지 않았다.

`f3f8b67`과 현재 코드를 비교했다. 이전 코드는 `onAppear`에서 장면을 만들며 전체 화면의 로딩 입력 차단이 없었다. `301a19c`의 변경에서 열기 완료 조건, 전체 VStack 입력 차단, 로딩 상태가 함께 도입되었다. 이 변경이 열기 전 관전의 빈 들판과 반응 차단을 설명한다. 과거 커밋 비교는 소스 비교이며 과거 앱을 따로 실행한 결과는 아니다.

원래 실패 경로는 로딩 시작 이전이므로 로딩 종료 색상 전환, 접근성 모달, 들판 접근성 초점 이동이 발생하기 전이다. 이들이 원래 실패의 직접 원인은 아니다.

## 수정

- 관전 머리띠를 게임 로딩 영역 밖에 둔다. 게임 조작과 게임 접근성은 준비 전까지 차단하지만 관전 반응은 계속 사용할 수 있다.
- 열기 전 관전에서도 사로를 준비한다. 고정 사로는 방의 설정을 사용하고, 무작위 사로는 씨앗이 없는 동안 기존 해석 규칙의 0을 사용한다. 씨앗 확정 후 사로가 달라지면 새 장면으로 바꾼다.
- 새 장면은 고유한 View 식별자를 사용해 RealityView 구독과 첫 프레임 준비 검사를 다시 수행한다.
- 관전의 로딩 덮개는 접근성 모달로 지정하지 않아 덮개 밖 관전 반응에 접근할 수 있게 한다. 참가자의 로딩 모달은 유지한다.
- 숨은 입력란과 키보드 구현, 색상 전환, 기존 키보드 5초 검사는 바꾸지 않는다.

## 회귀 시험

새 시험은 실제 결승 관전 경로에서 15초 로딩 지연을 사용한다. 덮개가 있는 동안 반응을 누르고 키보드를 확인한 뒤, 덮개가 사라져도 키보드가 남는지 확인한다. `archery.field` 값이 실제 자산 이름에서 나온 사로 값인지 검증하고, 이모지를 입력해 전송 후 재사용 대기 상태로 바뀌는지 확인한다. 해 질 녘·눈·바닷가를 각각 검증한다. 밝은 사로 두 개는 로딩 종료 색상 전환도 지나간다.

기존 결승 관전 시험에는 실제 `dusk` 사로 확인을 추가했다. 고정 토너먼트 백엔드는 기존 가짜 온라인 판과 같은 `-fakeArcheryVenue` 인수를 받아 시험할 사로를 지정한다.

## 실행 환경과 결과

- Xcode: `/Applications/Xcode-27.1.app/Contents/Developer`다.
- derivedData: `$HOME/Library/Developer/Xcode/DerivedData/codex-spectator-react`다.
- 기기: Archery iPhone 17 `67F240F0-E547-4C7F-82DB-2031E90F9D12`, Archery iPhone 17e `6617A6F9-ED4C-477E-9509-340FA5ABE71E`만 사용한다.
- `xcodegen generate`, 최종 `build-for-testing`이 성공했다.
- 수정 전 원래 시험은 두 기기에서 실패했다. 새 시험도 수정 전에는 로딩 덮개가 나타나지 않아 실패했다.
- 첫 수정본에서 원래 시험과 해 질 녘 로딩 회귀 시험이 통과했다.
- 최종 변경에 대해 아래 61개 시험을 두 기기에서 모두 통과했다. 원래 실패 시험은 `-test-iterations 5`로 기기마다 5회 모두 통과했다.
- `git diff --check`가 통과했다.

| 시험 묶음 | Archery iPhone 17 | Archery iPhone 17e |
| --- | --- | --- |
| TournamentFlowUITests | 11/11 통과다 | 11/11 통과다 |
| TournamentUITests | 17/17 통과다 | 17/17 통과다 |
| TournamentMatchUITests | 4/4 통과다 | 4/4 통과다 |
| TableReactionUITests | 4/4 통과다 | 4/4 통과다 |
| ArcheryUITests | 20/20 통과다 | 20/20 통과다 |
| ArcheryLoadingUITests | 5/5 통과다 | 5/5 통과다 |
| 원래 실패 시험 반복 | 5/5 통과다 | 5/5 통과다 |

최초 묶음 실행은 제품 검사에 들어가기 전에 시뮬레이터 러너가 `Busy / Application failed preflight checks`로 시작하지 못했다. 지정된 기기를 명시적으로 부팅한 뒤 정상 실행했다. 그 뒤 Orca 재시작으로 실행 프로세스가 중단되어 완료된 시험의 로그를 보존하고 미완료 시험만 재개했다. 17에서는 이미 통과한 토너먼트 경기 한 개도 재실행에서 제외했다. 위 표는 소스에 정의된 시험 이름과 통과 로그를 대조한 합산 결과이며, 단일 실행이 중단 없이 끝났다는 뜻은 아니다.

증거 파일은 다음과 같다. `{기기}`는 `17` 또는 `17e`다.

- `baseline{기기}.xcresult`와 `.log`는 수정 전 원래 실패 결과다.
- `red.xcresult`와 `.log`는 수정 전 신규 회귀 시험 실패 결과다.
- `flow-retry{기기}.xcresult`와 `.log`는 결승 흐름 11개 및 세 사로 입력 유지 결과다.
- `games-final-{기기}.log`는 Orca 재시작 전 완료된 로딩·활쏘기·공통 반응 시험의 통과 기록이다. 해당 실행의 결과 번들은 중단되었으므로 최종 성공 번들로 취급하지 않는다.
- `resumed-{기기}.xcresult`와 `.log`는 나머지 토너먼트 시험의 성공 결과다.
- `repeat-{기기}.xcresult`와 `.log`는 원래 실패 시험 5회 반복 성공 결과다.

빌드와 시험 로그에는 기존 Supabase 초기 세션 안내와 Xcode의 OS 빌드 문자열 경고가 남았다. 제품 검사 실패는 없다. 별도의 전체 단위 시험이나 실기기·운영 서버 검증은 실행하지 않았다.

결과 번들과 상세 로그는 워크트리의 `build/spectator-react/`에 둔다. 모든 장시간 시험은 `caffeinate -dimsu`로 실행한다. 사용자 브라우저, 운영 DB, push와 merge는 사용하지 않는다.

## 관전 화면

두 기기 모두 실제 사로와 과녁, 전송한 반응이 보인다. 눈 사로 캡처는 로딩 종료 뒤에도 입력 키보드가 유지된 상태다.

| 기기 | 들판과 전송 결과 | 눈 사로 로딩 완료 후 키보드 |
| --- | --- | --- |
| Archery iPhone 17 | ![17 관전 들판](2026-11-18-spectator-react/17-spectator-field-ready-dusk.png) | ![17 입력 유지](2026-11-18-spectator-react/17-spectator-loading-ready-keyboard-snow.png) |
| Archery iPhone 17e | ![17e 관전 들판](2026-11-18-spectator-react/17e-spectator-field-ready-dusk.png) | ![17e 입력 유지](2026-11-18-spectator-react/17e-spectator-loading-ready-keyboard-snow.png) |
