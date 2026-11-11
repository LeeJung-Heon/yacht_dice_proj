# P22 오늘의 미션 화면

허브 카드, 게임별 24개 목록, 여덟 메뉴의 공통 미션 묶음, 3초 달성 알림과 결과 기록, 지갑 요약을 구현했다. `feat/p22-missions-ui`에서 항목별로 커밋했다. push·merge·브라우저 접근은 하지 않았다.

## 시험

2026-11-11(KST)에 검증을 마쳤다. 전체 실행과 실패 대상 재검증을 합산해 **기기마다 단위 1,101개와 UI 341개가 모두 통과**했다. 서버 환경이 필요한 기존 조건부 시험은 26개씩, 총 52개 건너뛰었다.

| 실행 | iPhone 17 통과 / 실패 | iPhone 17e 통과 / 실패 |
|---|---:|---:|
| 전체 단위 | 1,101 / 0 | 1,101 / 0 |
| 전체 UI 첫 실행 | 325 / 16 | 317 / 24 |
| 실패 25종과 수정 영향 범위 44개 재검증 | 35 / 9 | 36 / 8 |
| 남은 9종 최종 재검증 | 9 / 0 | 9 / 0 |

- 신규 미션 UI 9개는 독립 실행에서 18회 모두 통과했고, 전체 실행 안에서도 양 기기에서 다시 통과했다.
- 기존 시험의 좁은 화면 식별자·스크롤·현재 판돈 규칙을 보완했다. 큰 글자의 다인 가위바위보 접근성 영역도 수정했다. 최초 실패 25종과 재검증에 남은 9종의 포함 여부를 대조해 누락이 없음을 확인했다.
- `SoundPlayer → AVAudioEngine → _ReportRPCTimeout` 충돌이 시뮬레이터 재시작 후에도 반복됐다. 지정된 두 기기의 앱 효과음을 일시적으로 꺼 UI 재검증을 마쳤다. 이 재실행에서는 효과음 재생을 검증하지 않았다. 앱 음향 코드는 유지했으며, 완료 후 원래 설정으로 복구하고 다른 설정이 바뀌지 않았음을 확인했다.
- 기록은 `/private/tmp/codex-p22-missions/`의 `Missions-verified.xcresult`, `Full.xcresult`, `Retest.xcresult`, `Audio-retest.xcresult`에 있다. 마지막 실행의 종료 코드는 0이다.
- 지정 기기 `6825FB94-F6BD-4908-AD71-94C0262C7190`, `660AA84A-3116-4053-B859-C872A993CB70`와 derivedData `/private/tmp/codex-p22-missions`만 썼다. `git diff --check`도 통과했다.

## 정한 것

- 조건은 접지 않고 작은 글자로 보여 준다. AX5에서는 이름 아래에 보상을 둔다. 제목 줄 전체를 눌러 이동한다.
- 로그인 전에는 게임 메뉴의 “오늘의 미션” 제목으로 목록을 연다. 로그인·닉네임 설정은 허브와 같은 시트를 쓴다.
- 허브의 큰 글자는 제목 아래에 진행 수와 금액을 둔다. 일반 크기 카드 높이는 출석 카드 이하임을 UI 시험으로 확인했다.
- 알림은 이동 없이 나타나고 3초 뒤 또는 누르면 닫힌다. 동작 줄이기에서도 위치가 움직이지 않는다. VoiceOver 알림을 보낸다.
- 결과 기록은 뷰에서 보관한다. 판 객체·게임 종류·판 시작 시각으로 걸러서 알림을 닫아도 남긴다.
- **데이터 한계:** `MissionAward`에 판 또는 표 ID가 없다. 같은 게임의 이전 판 보상이 새 판 시작 뒤 늦게 도착하면 두 판을 엄밀히 구분할 수 없다. 로직 파일을 수정하지 않았다.
- 앱 뿌리에는 `.missionAwards(container)`, 지갑 요약에는 `.walletMissionSummary()` 한 줄씩만 더했다. 지정된 읽기 전용·충돌 금지 파일은 유지했다.
- 계정 번호 시험은 좁은 화면의 닉네임·번호 결합 요소도 검사한다. 디자인 캡처는 목표 위치에 맞춰 양방향으로 조금씩 스크롤하며 화면 안의 실제 터치 가능 여부를 확인한다.
- 화투 갤러리는 작은 기기의 여섯 열을 스크롤하며 검증한다. 맞고 선택 흐름 시험은 잔액 100만 원을 쓰고, 잔액 부족 시험은 기본 잔액 32만 원에서 점당 1,000원만 허용됨을 검사한다. 관련 앱 로직은 바꾸지 않았다.
- 맞고 나가기 시험의 예전 7,000원 기대값을 현재 규칙인 최대 손실 10만 원으로 맞췄다. 요트 점수판 시험도 짧은 영역에서 행을 지나치지 않도록 작은 드래그를 사용한다.
- 다인 가위바위보의 대체 접근성 영역이 오른쪽으로 넘치는 기존 문제를 확인했다. `MultiOpeningView`의 안내 기준 틀을 전체 너비로 맞추고 두 기기의 제목·안내 영역을 검사한다.
- 토너먼트 관전 뒤 허브 복귀는 지연 생성되는 아래 게임 타일 대신 위쪽 계정 단추로 확인한다. 뱀주사위 나가기 시험은 확인창 종료와 선택 값 갱신을 기다린다.

## 커밋

- `deebc38` test(missions): 오늘의 미션 화면 시험과 구현 계획을 추가한다
- `7d93431` feat(missions): 게임별 오늘의 미션 목록을 구현한다
- `f3bfc12` feat(missions): 허브에 오늘의 미션 진행 카드를 더한다
- `888bb98` feat(missions): 달성 알림과 이번 판의 결과 기록을 연결한다
- `6dea63f` feat(missions): 여덟 게임 메뉴에 공통 미션 묶음을 더한다
- `5514e72` feat(missions): 지갑 요약에 오늘 받은 미션 보상을 더한다
- `f8e09a9` fix(missions): 큰 글자의 허브 카드를 두 줄로 정돈한다
- `3873fdc` docs(missions): 두 기기의 미션 화면 검증 캡처를 남긴다
- `63133d1` fix(a11y): 다인 가위바위보 안내의 접근성 영역을 맞춘다
- `453e9f4` test(ui): 작은 화면과 현재 판돈 규칙에 맞춰 검증한다
- 이 보고서는 `docs(missions): 최종 검증 결과와 구현 판단을 기록한다` 커밋에 담는다.

## 캡처

[캡처 폴더](assets/2026-11-10-p22-missions-ui)에 30장을 보관했다. [index.json](assets/2026-11-10-p22-missions-ui/index.json)에 원본 시험·기기·파일을 연결했다. L은 기본 글자, AX5는 가장 큰 접근성 글자다.

| 화면 | 17 L | 17 AX5 | 17e L | 17e AX5 |
|---|---|---|---|---|
| 허브 카드 | [보기](assets/2026-11-10-p22-missions-ui/missions-hub-L-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-hub-AX5-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-hub-L-17e.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-hub-AX5-17e.png) |
| 목록 위 | [보기](assets/2026-11-10-p22-missions-ui/missions-list-top-L-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-list-top-AX5-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-list-top-L-17e.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-list-top-AX5-17e.png) |
| 목록 아래 | [보기](assets/2026-11-10-p22-missions-ui/missions-list-bottom-L-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-list-bottom-AX5-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-list-bottom-L-17e.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-list-bottom-AX5-17e.png) |
| 메뉴 묶음 | [보기](assets/2026-11-10-p22-missions-ui/missions-menu-L-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-menu-AX5-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-menu-L-17e.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-menu-AX5-17e.png) |
| 달성 조각 | [보기](assets/2026-11-10-p22-missions-ui/missions-award-L-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-award-AX5-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-award-L-17e.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-award-AX5-17e.png) |
| 로그인 전 | [보기](assets/2026-11-10-p22-missions-ui/missions-signed-out-L-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-signed-out-AX5-17.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-signed-out-L-17e.png) | [보기](assets/2026-11-10-p22-missions-ui/missions-signed-out-AX5-17e.png) |

AX5 메뉴의 쉬움·보통·어려움 각 줄은 같은 폴더의 `missions-menu-<easy|medium|hard>-AX5-<17|17e>.png`에 따로 남겼다.
