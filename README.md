# 요트 다이스 (Yacht Dice)

닌텐도 『세계의 게임 대전 51』의 Yacht Dice를 레퍼런스로 삼은 iOS 네이티브 야추 다이스 게임에서 출발했다. 지금은 요트 다이스·오목·컵퐁·알까기·활쏘기 다섯 게임을 세로 화면에서 즐기는 게임 허브다. 요트는 혼자 연습·컴퓨터 대전(3단계)·같은 기기 2인을, 나머지는 컴퓨터 대전(3단계)·같은 기기 2인을 지원한다. 새 2인 경기는 가위바위보에서 이긴 사람이 먼저·나중을 고른다. 이전 3–4인 요트 저장 판은 그대로 끝까지 이어하고, 완주 뒤 새 게임은 앞의 두 사람으로 시작한다.

Supabase 방 코드 온라인 대전, 게임 중 이모지 반응, 선택적인 Game Center 로그인·전적·리더보드를 공통으로 쓴다. **P14 활쏘기는 앱 구현과 로컬 검증을 마쳤으며, 운영 DB 마이그레이션과 `wins.archery` 리더보드 생성·운영 E2E는 Claude의 후속 작업으로 남아 있다.**

> 빠른 이동: [구조](#구조) · [온라인 대전 서버 설계](#온라인-대전) · [TestFlight 공개 베타](https://testflight.apple.com/join/RzDa5YCf)

## 빌드

Xcode 프로젝트는 저장소에 두지 않고 [XcodeGen](https://github.com/yonaskolb/XcodeGen)이 `project.yml`에서 만들며, Xcode 26과 iOS 18 이상, Swift 6 strict concurrency를 요구한다.

```sh
brew install xcodegen
xcodegen generate
open YachtDice.xcodeproj
```

스킴 `YachtDice`는 iOS 앱과 단위·UI 테스트를, 스킴 `TrajectoryBaker`는 궤적을 굽는 macOS 툴을 빌드하며, 앱 테스트는 시뮬레이터에서 돌리고 패키지 테스트는 Xcode 없이도 돈다.

```sh
xcodebuild -project YachtDice.xcodeproj -scheme YachtDice \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test

swift test --package-path Packages/YachtCore
swift test --package-path Packages/DiceTrajectory
swift test --package-path Packages/YachtBot
swift test --package-path Packages/GameCore
swift test --package-path Packages/GameBots
```

## 구조

```
SwiftUI Views ──관찰──▶ GameSession  (@Observable, @MainActor)
                          ├─▶ YachtCore.GameState   (순수 규칙, 의존성 0)
                          ├─▶ MatchDriver           (눈의 출처)
                          ├─▶ TurnTransport         (온라인 로그 전송)
                          └─▶ DiceStage             (RealityKit 연출)
```

| 경로 | 역할 |
|---|---|
| `Packages/YachtCore` | `Intent`(하고 싶은 것)와 `Event`(확정된 사실)를 분리한 이벤트 소싱 규칙 엔진으로, UI와 3D를 모른다. |
| `Packages/DiceTrajectory` | 구운 궤적 자료구조, 바이너리 포맷, 정육면체 대칭군 회전 오프셋, 트레이 치수, 궤적 검증기. |
| `Packages/YachtBot` | 난이도 3단계의 컴퓨터 상대로, 손패 기대값을 전수 계산하며 YachtCore만 의존한다. |
| `App/Game` | 유일한 오케스트레이터 `GameSession`, `MatchDriver`, 진행 저장 `MatchStore`. |
| `App/Scene3D` | RealityKit 씬으로, `DiceSceneBuilder`가 지오메트리를, `SceneMaterials`가 절차적 PBR 텍스처를, `SceneLighting`이 조명과 IBL을, `DiceStage`가 궤적 재생을 맡는다. |
| `App/Views` | 시작 메뉴, 참가자 띠, 점수판, 액션 바, 결과 카드 등 세로 화면 UI. |
| `App/Design` | 늘 어두운 펠트 테마 토큰과 대비 검사, 정지 질감 배경, 게임별 강조색 표면, 주사위 면 뷰, 메뉴 카드. |
| `App/Feedback` | 햅틱 매핑, 외부 파일 없는 합성 효과음, 세션 콜백을 잇는 `FeedbackCoordinator`, 설정 키. |
| `App/Online` | `TurnTransport` 프로토콜, 테스트용 메모리 전송, Supabase 서비스·전송·행 모델, 그리고 Game Center 신원·리더보드 서비스와 전적 저장소로, Supabase SDK와 GameKit은 여기서만 import한다. |
| `App/AppContainer.swift` | 앱 조립, 메뉴 상태, 저장된 판 복원, 온라인 매치 열기. |
| `Tools/TrajectoryBaker` | 물리 시뮬로 궤적을 굽는 macOS 앱으로, 결과는 `App/Resources/trajectories.bin`에 들어간다. |
| `docs/superpowers` | 설계 스펙과 구현 계획. |

### 주사위는 물리를 돌리지 않는다

결과(눈)를 먼저 정하고 물리는 연출만 하도록, 베이커가 미리 구운 궤적을 재생하되 각 주사위의 회전에 정육면체 대칭군의 원소를 곱해 원하는 눈이 위를 향하게 하며, 회전 대칭이라 매 프레임 주사위가 점유하는 공간이 원본과 완전히 같으므로 이것은 눈속임이 아니라 동일한 궤적이다. 이 덕분에 온라인 대전에서 두 화면이 프레임 단위로 같고 기기에서 물리를 돌리지 않으며, 근거는 `docs/superpowers/specs/2026-08-28-yacht-dice-p1-core-3d-design.md` §7에 있다.

### 화면도 테이블 위에 있다

허브 제목 아래의 부제는 없앤다.

허브와 다섯 게임은 시스템의 밝기 설정과 관계없이 짙은 와인색 펠트 바탕을 공유한다. 정지한 질감과 부드러운 상부 조명 위에 두툼하고 둥근 카드·명패·단추를 놓고, 요트는 금색, 오목은 하늘색, 컵퐁은 초록색, 알까기는 보라색, 활쏘기는 살구색으로 현재 차례와 주요 동작을 구분한다. 글꼴은 둥글고 굵게 맞추며, 색은 `App/Design/Theme.swift`의 토큰으로 관리하고 글자 조합의 대비는 테스트가 4.5:1 이상으로 강제한다. 앱 아이콘은 `swift Tools/AppIcon/GenerateAppIcon.swift <출력.png>`로 다시 그린다.

Release 시뮬레이터에서 화면을 연 뒤 5초(요트는 첫 굴림 여유를 포함해 8초)를 기다려 `ps` CPU를 1초 간격으로 15번씩 잰 평균은 허브 0.63%, 오목 0.61%, 컵퐁 20.92%, 알까기 0.53%였고, 요트는 네 창 60개 표본의 평균 20.40%(창별 18.91~22.15%)였다. 요트의 이전 기준 18.8%는 굴리기 전 화면이라 조건이 달라, 리디자인 전(`2e5b24d`)과 후(`244b0ac`) 빌드를 같은 장치로 컴퓨터 대전 첫 굴림 뒤 화면에서 번갈아 여섯 창씩 다시 재었고, 평균이 전 22.24%, 후 22.01%로 리디자인이 요트의 쉬는 CPU를 늘리지 않았다.

P14도 같은 iPhone 17 Pro 시뮬레이터의 Release 빌드에서 5초 대기 후 `ps -o %cpu`를 1초 간격으로 15번 재었다. 활쏘기 조준 대기 **15.85%**, 연속 비행 **17.31%**, 같은 조건의 컵퐁 대기 **23.20%**로 활쏘기 두 조건 모두 컵퐁 이하였다. 비행 측정은 실제 30Hz 카메라·화살 경로를 임시 인자로 반복했고, 측정 인자는 커밋에서 제거했다. 이 값은 시뮬레이터 앱 프로세스의 CPU 비교이며 실기기 발열 측정값은 아니다. 원시 표본은 `.superpowers/p14-screens/cpu-results.json`, 허브·조준·비행·과녁·판 결과와 기준 시안의 비교는 `.superpowers/p14-screens/comparison.html`에 남겼다.

2026-10-27 조준 변경은 당김을 유지한 상태로 같은 방법으로 재었다. 1R 무풍 14.13%, 2R 17.78%, 3R 14.94%, AX5의3R 18.49%, 동작 줄이기의2R 14.43%로 모두 기준 23.20% 이하였다. 시간에 따라 움직이는 조준점만 별도 뷰에서 갱신하고 명패·3D 들판의 반복 갱신을 줄였다. 캡처·원시 CPU 표본과 검증 과정은 작업 worktree의 `.superpowers/archery-aim/verification.md`에 남긴다.

P14 최종 검증은 앱 단위 300개와 UI 27개, GameCore 73개, GameBots 19개가 모두 통과했다. 운영 Supabase 등에 접속하는 테스트 15개는 별도 실행 조건이 없어 건너뛰었고, 운영 활성화 후 Claude가 규칙 호환성 E2E를 실행한다.

### 3D 에셋은 전부 코드다

가죽·호두나무·주사위 눈은 `App/Scene3D/ProceduralTexture.swift`의 결정적 노이즈로 앱 시작 시 그리므로 외부 텍스처와 모델 파일이 없으며, 트레이의 보이는 모양(모서리 라운드, 선반 패드)은 자유롭게 바꿔도 되지만 주사위가 닿는 면의 위치(`TrayGeometry`)는 구운 궤적과 맞물려 있어 바꾸면 다시 구워야 한다.

## 게임 허브

시작 화면은 `AppContainer.Status.hub`로, 요트 다이스·오목·컵퐁·알까기 2×2 카드 아래에 넓은 활쏘기 카드를 둔다. 요트가 아닌 게임의 규칙은 `Packages/GameCore`의 `Game` 프로토콜(초기 상태·수를 둘 수 있는지·다음 좌석·승부 결과를 순수 함수로만 정의)과 `MoveLog<G>`(수 목록이 곧 판이고 서버 `log` 열의 JSON과 그대로 왕복)로 게임마다 갈라지며, 전송·검증·재생·Presence·연결 상태·끝남 알림은 게임에 무관한 `OnlineMatch<G>`(`App/Game/OnlineMatch.swift`) 하나가 맡아 요트 전용 `GameSession`과 `TurnTransport`를 함께 쓴다. 전적은 서버 `records` 뷰를 `RecordsStore`가 읽어 허브 카드와 최근 매치 목록에 보여 주며, Game Center 로그인은 선택이라 로그인하면 표시 이름이 닉네임이 되고 `gamePlayerID`로 전적이 앱을 지웠다 깔아도 이어지고, 로그인하지 않으면 그 기기의 익명 계정 uid로 전적이 남는다. 앱을 지우면 익명 계정이 사라져 새 uid를 받으므로 좌석 uid만 보는 정책으로는 예전 판이 통째로 안 보이는데, 로그인할 때마다 `link_profile`이 `gamePlayerID`를 지금 uid에 다시 이어 두고 `matches`에 그 연결을 지나는 두 번째 SELECT 정책(`matches_select_linked_player`)을 두어 내 `gamePlayerID`가 좌석에 적힌 행이면 uid가 달라도 읽히며, 갱신·삭제 정책은 uid 그대로라 예전 uid의 판은 전적으로만 남고 손댈 수는 없다. 좌석의 플레이어 문자열은 클라이언트가 보내는 값이라 그대로 믿으면 남의 `gamePlayerID`를 적어 남의 전적을 늘릴 수 있으므로, 방을 만들 때(`matches_guard_players` INSERT 트리거)와 들어갈 때(`join_match`), 그리고 나중에 값이 새로 적힐 때(`matches_guard_seats`) 모두 `profiles`에 그 uid로 이어진 플레이어인지를 서버가 확인하고 아니면 거절한다. 로그인한 사용자의 게임별 승수는 값이 바뀔 때만 리더보드 `wins.yacht`·`wins.omok`·`wins.cuppong`·`wins.alkkagi`·`wins.archery`에 제출한다(활쏘기는 운영 리더보드 생성 후 활성화). UI 테스트는 GameKit 로그인 창을 넘길 수 없어 `AppContainer`에 launchArguments `-noGameCenter`를 주어 인증을 건너뛴다.

오목은 실제 플레이 영역을 **19×19 교차점**으로 넓혔다. 흑부터 번갈아 두며 가로·세로·대각선으로 다섯 개 이상 이으면 승리하고 금수는 없다. 화면도 좌우 여백을 줄여 판을 크게 표시하며, 나뭇결·화점 아홉 개·돌의 광택을 그린다. 교차점을 선택하면 좌표를 확인하고 “놓기”로 확정한다.

컵퐁은 상대의 컵 열 개를 먼저 모두 비우면 이기는 게임이다. 상대 컵에 넣으면 같은 사람이 다시 던지고, 빗나가면 차례가 넘어간다. `CupPongPhysics`는 `Shot { dx, power }`를 1/240초 정수 시뮬레이션으로 재생하며 중력·공기 저항·테이블 바운스·컵 테두리와 벽의 충돌을 계산한다. 화면은 같은 시뮬레이션의 공 위치와 충돌 사건을 사용하므로 튕김과 판정이 일치하고 온라인 상대도 같은 결과를 본다. 던지기 전 예상 궤적과 착지 표시는 없다. 공이 컵 테두리나 벽에 맞고 튕겨 나갔거나 남은 컵 테두리에서 컵 반지름 하나 이내에 떨어진 아까운 슛이면(`CupPongNearMiss`), 손을 놓는 순간 계산된 궤적으로 그 구간을 미리 알아 접촉 앞뒤 0.25초를 1/4 속도로 늦추고 카메라가 그 컵으로 다가가며 "아깝다!"를 띄우고, 소리와 진동도 늦춘 시간에 맞춰 나며, 동작 줄이기가 켜져 있으면 늦추거나 다가가지 않고 글자만 띄운다.

컵퐁의 3D 장면은 속이 열린 테이퍼 컵, 말린 테두리와 표면 굴곡, 액체 표면, 코팅된 테이블을 코드로 만든다. 재질별 반사와 거칠기, 조명·접지 그림자로 플라스틱·탁구공·테이블의 질감을 구분한다. 던지는 사람의 시점에서 먼 쪽 컵이 목표이며, 넣거나 테두리·테이블에 닿으면 해당 사건에 맞춰 소리와 진동을 낸다.

컵퐁 메뉴의 **나만의 컵**에서 컵 1~10을 골라 사진 보관함의 이미지를 각각 넣거나 지울 수 있다. 사진은 회전을 보정하고 가운데를 512×512로 잘라 컵 앞 곡면에 붙이며 3D 미리보기에서 확인한다. 기기에 저장되어 재실행 뒤에도 유지되고 온라인에서는 `cuppong_designs`를 통해 상대에게 공유된다. 사진 행은 본인과 실제 컵퐁 대전 상대만 읽고 본인만 고칠 수 있으며 게임 로그에는 사진을 넣지 않는다. 온라인 화면은 좌석별 소유자의 디자인을 보여 주고 10초마다 버전을 확인해 변경된 사진만 받는다. 사진 업로드가 실패하면 로컬 저장을 유지하고 편집 화면에 재시도를 표시한다.

알까기는 **17줄 판에서 3판 2선승제**로 진행한다. 1라운드는 클래식, 2라운드는 모서리가 잘린 판, 3라운드는 중앙 범퍼가 있는 판이다. 잘린 모서리는 실제 낙하 영역이고, 범퍼는 핀볼의 점퍼처럼 돌을 튕겨 내어, 나가는 법선 속도가 들어온 속도의 두 배와 세기 400으로 튕긴 속도(`bumperKick`) 가운데 큰 쪽이라 살짝 닿아도 세게 밀려난다. 각 라운드에서 상대 돌 다섯 개를 모두 밀어내면 1승을 얻으며, 두 라운드를 먼저 이기면 경기가 끝난다. 양쪽 마지막 돌이 함께 떨어지면 점수를 더하지 않고 같은 맵에서 해당 라운드를 다시 시작한다.

라운드마다 자기 진영의 교차점에 돌 다섯 개를 배치하고, 첫 선공은 가위바위보로 정하고 이후 라운드마다 번갈아 바뀐다. 돌이나 범퍼와 겹치거나 잘린 모서리에 놓는 배치는 거부한다. 다음 라운드 선공인 플레이어가 “다음 라운드”를 누르면 양쪽 화면이 새 배치 단계로 넘어간다. 판은 화면 좌우 여백을 줄여 크게 표시하며 점수·현재 라운드·맵 이름·남은 돌 수를 함께 보여 준다.

알까기의 `Move`는 배치·튕김·다음 라운드 진행을 기록한다. 이동·마찰·돌끼리의 충돌·범퍼 반사·낙하는 1/120초 정수 시뮬레이션으로 계산하고, 화면은 프레임 사이를 보간해 화면 주사율에 맞춰 부드럽게 재생한다. 내 돌을 당겼다 놓는 새총식 입력을 쓴다. 배치와 튕기기 중 판 위에서 두 손가락을 비틀면 내 화면의 판이 함께 돌고, 손을 떼면 가장 가까운 90도 방향에 맞춰져 가장자리 돌도 화면 아래 여유로 당길 수 있다. 조준선은 초기 이동만 최대 약 2.5칸까지 짧게 표시하고 끝으로 갈수록 흐려진다. 돌 충돌·범퍼·낙하 뒤의 경로와 최종 정지점은 표시하지 않으며, 온라인 게스트의 화면은 내 돌이 아래에 오도록 판을 180도 돌린다.

활쏘기는 **3라운드 × 각자 3발, 아홉 발 합계**로 겨룬다. 한 발마다 번갈아 쏘며 1R 20m·무풍, 2R 40m·라운드 내내 같은 약한 바람, 3R 60m·발마다 바뀌는 바람으로 어려워진다. 중심 10점부터 바깥 1점까지이며 과녁 밖은 0점이다. 동점이면 60m에서 한 발씩 연장해 점수, 중심까지의 거리 순으로 비교한다. 둘 다 빗나가거나 거리까지 같으면 다음 쌍으로 이어진다. 첫 수 `.start(seed:firstSeat:)`에 판의 씨앗과 선공을 담으며 P15 전까지 첫 선공은 좌석 0이다.

고정된 시위 가운데 반경 65pt에서 잡고, 그 점에서 손가락까지의 길이로 세기를 정한다. 활은 당기는 반대 방향으로 돌아 화살이 손가락에서 손잡이를 지나가고, 강하게 당길수록 림이 더 휜다. 짧게 당기면 취소하며 최대 당김은 150pt다. 1–3R과 연장 모두 당기는 동안 무풍 조준점을 보이고, 2초 뒤부터의 흔들림은 조준점에만 더한다. 바람은 과녁 옆 깃발과 들판의 얇은 줄 4–8개로 방향과 세기를 읽어 보정한다. 무풍에는 깃발이 늘어지며 동작 줄이기에서는 기운 깃발만 정지해 보인다. 실제 발사의 바람·흔들림·작은 손떨림과 규칙 버전은 그대로이며, `ArcheryPhysics`의 1/240초 정수 적분으로 같은 로그는 같은 탄착점과 점수를 재생한다.

저녁 하늘·능선·들판·두 나무·초승달·과녁은 정적 RealityKit 장면이다. 비행 중에만 카메라와 화살을 초당 30번 옮겨 약 1.35초 따라간 뒤, 과녁 클로즈업과 `+점수`를 보여 준다. 동작 줄이기에서는 바로 결과로 넘어간다. 각 사람의 첫 발에만 `당겨서 쏘기`를 표시한다. 컴퓨터(`ArcheryBot`)는 예상 탄착점으로 중심을 찾고 쉬움은 바람을 보정하지 않으며, 보통은 절반, 어려움은 전부 보정한 뒤 단계별 조준 오차를 넣는다. 같은 기기·컴퓨터 판은 수마다 저장되어 같은 라운드와 점수에서 이어진다.

사과 게임은 **9열 14행에 놓인 1–9 사과를 사각형으로 끌어 합이 10이면 지우는** 게임이다. 사각형 안에 남은 사과의 합이 정확히 10일 때만 지워지고 지운 사과 수가 점수이며, 90초가 지나거나 더 지울 곳이 없으면 끝난다. 순서 없이 모두 같은 판을 각자 푸는 게임이라 `Game` 프로토콜과 `MoveLog` 대신 `GameCore`의 값 엔진 `AppleGame`(같은 씨앗은 같은 판)을 쓴다. 메뉴에는 혼자 하기, 컴퓨터 1–3명과 겨루는 컴퓨터 대전(쉬움·보통·어려움, `AppleBot`), 온라인 대전이 있고 이어 하기는 없다. 혼자 하기의 최고 기록은 판 크기와 시간별로 기기에 남아 결과와 메뉴에 보이고, 컴퓨터 대전에서 30초 이상 두어 단독 1등을 하면 세기에 따라 5천·1만 5천·4만 원을 받는다. 효과음 열 개는 파일 없이 `SoundSynth`로 합성하며, VoiceOver에서는 시작 칸과 끝 칸을 순서대로 활성화해 사각형을 선택한다.

사과 게임의 온라인 대전은 2–4인 방에서 컴퓨터 좌석과 토너먼트 없이 열린다. 서버가 판을 만들어 좌석마다 같은 판을 비공개 테이블 `apple_boards`에 두고, 시작 시각(지금 + 5초)과 끝 시각(시작 + 90초)을 `matches.log.apple`에 적는다. 앱(`AppleOnlineMatch`)은 지우기를 제 판에 먼저 적용한 뒤 `apple_clear`로 하나씩 보내고, 보낼 것이 없으면 서버 판으로 고치며, 더 지울 곳이 없으면 `apple_done`으로 알린다. 서버는 끝 시각 1초 뒤까지 온 지우기만 판정하고, 시간이 끝나거나 남은 사람이 모두 막히면 2인은 `settle_pay`(동점 환불), 3–4인은 `settle_ranked`로 정산한다. 시작 전에 누가 나가면 판은 무효로 모두 환불되고, 시작 뒤에 나가면 그 사람만 판돈을 잃는다. 경계와 순서는 `docs/superpowers/specs/2026-12-17-apple-online-design.md`에 있다. **마이그레이션 `20261121`–`20261124`를 운영 DB에 반영해야 동작하고 앱보다 DB를 먼저 반영하며, 초대 푸시에 게임 이름이 나오려면 Edge Function `notify-turn`도 다시 배포한다.**

오목·컵퐁·알까기·활쏘기의 컴퓨터 대전은 메뉴의 "컴퓨터 대전" 카드에서 쉬움·보통·어려움을 고르며, 사람이 좌석 0이고 컴퓨터가 좌석 1이다. 수를 고르는 알고리즘은 GameCore에만 기대는 `Packages/GameBots`에 게임별 순수 함수로 있고, 오목(`OmokBot`)은 놓인 돌 둘레의 빈 자리를 줄 모양으로 점수 매겨 쉬움은 상위 절반에서 무작위, 보통은 이길 자리·막을 자리·최고 점수 순, 어려움은 넷을 잇달아 두어 이기는 수순과 열린 넷·넷삼을 먼저 찾고 상대의 공격 응수까지 두 수를 내다보되 상대에게 연속 넷 수순이나 막을 수 없는 위협(열린 셋 둘 포함)을 남기는 수를 버려 보통에게 고정 씨앗 20판 10승 2패 8무를 거두고, 컵퐁(`CupPongBot`)은 남은 컵마다 실제로 들어가는 던지기를 규칙의 물리로 여러 코어에 나누어 찾아 앞쪽 컵의 가장 넉넉한 곳을 겨눈 뒤 손을 떨어 꽉 찬 컵 상대로 쉬움 20%·보통 40%·어려움 70% 안팎을 넣으며, 알까기(`AlkkagiBot`)는 제 돌마다 24방향 × 세기 4단계를 굴려 떨어뜨린 상대 돌과 잃은 제 돌로 점수를 매겨 어려움은 최고 점수, 보통은 상위 다섯, 쉬움은 제 돌을 잃지 않는 수에서 고르고 배치와 다음 라운드도 스스로 둔다. `OnlineMatch`는 컨테이너가 넘긴 `Computer`로 컴퓨터 차례마다 0.6~1.2초 생각한 뒤(수 고르기는 메인 액터 밖에서, 알까기 라운드 결과에서는 카드를 읽도록 2.5초 더 쉰다) 원격 수와 같은 `onRemoteMove` 길로 그려 두며, 컵퐁·알까기·활쏘기는 사람의 공·돌·화살 연출이 끝났다는 화면의 알림(`didFinishPresenting()`)을 받은 뒤에 생각하고 알림이 없어도 8초 뒤에는 두며, "컴퓨터가 생각 중"은 그 연출이 끝난 뒤에 뜨고 컴퓨터의 수를 그리는 중에 화면을 떠나면 그 수는 넣지도 저장하지도 않는다. 컴퓨터 대전은 로컬 판처럼 수마다 저장되어 이어하기로 돌아오며, 전적·리더보드·이모지 반응에는 들어가지 않고, UI 테스트는 `-instantComputer`로 생각 시간을 없앤다.

새 게임을 붙이는 데는 세 조각이면 된다: `Packages/GameCore`에 `Game`을 구현한 규칙 파일 하나(오목의 `Omok.swift`처럼 상태·수·승부 판정을 외부 의존성 없이 순수 함수로만 적는다), 그 게임의 화면(오목은 `App/Games/Omok/OmokScreen.swift`와 `OmokBoardView.swift`), 그리고 `AppContainer`에 그 게임을 여는 갈래 하나(`Status`에 케이스를 더하고 `resumeSavedGame`·`openSupabaseMatch`의 `GameID` 분기에 `OnlineMatch(game:mode:participants:log:transport:)`로 세션을 만들어 끼우는 함수를 오목의 `launchOmok`처럼 둔다) — 허브 타일, 전송, 전적 읽기·리더보드 제출은 그대로 재사용된다.

## 실기기에 설치하기

유료 개발자 계정 없이 무료 Apple ID의 개인 팀으로 설치할 수 있으며, 프로필이 7일마다 만료되고 기기는 팀당 3대까지라 테스트 용도에 맞고, 아이폰은 iOS 18 이상이어야 한다.

1. Xcode → Settings → Accounts에서 Apple ID를 추가하면 "Personal Team"이 생기고, 그 팀을 선택했을 때 오른쪽에 보이는 Team ID(영숫자 10자리)를 적어 둔다.
2. 프로젝트를 팀 ID와 함께 생성하고 연다. 팀 ID를 생략하면 Xcode의 Signing & Capabilities에서 팀을 고르면 되지만 다시 generate할 때마다 초기화된다.

   ```sh
   DEVELOPMENT_TEAM=ABCDE12345 xcodegen generate
   open YachtDice.xcodeproj
   ```

3. 아이폰을 케이블로 연결하고 잠금을 푼 뒤 "이 컴퓨터를 신뢰"를 누르며, iOS 16 이상은 설정 → 개인정보 보호 및 보안 → 개발자 모드를 켜고 재시동해야 Xcode가 기기를 쓸 수 있다.
4. Xcode 상단의 실행 대상을 그 아이폰으로 바꾸고 `YachtDice` 스킴을 Run(⌘R)하면 빌드·서명·설치가 한 번에 되며, 처음 한 번은 아이폰의 설정 → 일반 → VPN 및 기기 관리에서 내 Apple ID 개발자 앱을 신뢰해야 아이콘을 눌러 열 수 있다.
5. 한 번 설치한 뒤에는 케이블 없이도 같은 Wi-Fi에서 Run할 수 있고(기기 창에서 "Connect via network"), 7일이 지나 앱이 열리지 않으면 Xcode에서 다시 Run하면 된다.

온라인 대전을 실기기 두 대로 해 보려면 각 기기에 위 절차로 설치하고(한 Apple ID의 개인 팀으로 두 기기 모두 가능) 한쪽이 방을 만들어 코드를 알려 주면 되며, Game Center 엔타이틀먼트(`com.apple.developer.game-center`)는 `project.yml`에 이미 걸려 있고 앱 ID의 Game Center 기능과 App Store Connect의 리더보드 `wins.yacht`·`wins.omok`·`wins.cuppong`·`wins.alkkagi`도 만들어 둔 상태라, 유료 팀으로 서명하면 로그인과 승수 제출이 그대로 된다. 다섯 번째 게임의 `wins.archery` 리더보드는 Claude가 별도로 생성한 뒤 활성화한다.

## TestFlight로 배포하기

**규칙 3·4(알까기) 배포:** 범퍼 반발을 0.9배에서 1.5배(규칙 3, 빌드 13)로, 다시 점퍼처럼 두 배와 최소 세기(규칙 4)로 바꾸면 같은 수도 결과가 달라지므로 알까기만 규칙 버전을 올렸다(오목·컵퐁은 2 그대로). 방을 만들 때 로그에 버전이 적히고 `join_match`가 들어오는 앱의 버전과 비교하므로 서버는 바꾸지 않았으며, 이전 빌드와는 알까기 방을 함께 쓸 수 없고 진행 중이던 규칙 2 알까기 판은 새로 시작해야 한다.

**규칙 2 배포:** `supabase/migrations/20260922_game_rules_version.sql`은 2026-09-22 운영 DB에 적용했다. 새 `join_match`는 게임과 규칙 버전을 확인한 뒤 자리를 배정하므로 구버전 앱과 새 규칙의 방이 섞이지 않는다. 오목·컵퐁·알까기의 기존 규칙 1 기록은 새 규칙으로 이어할 수 없으며 새 판을 시작해야 한다. 요트 기록은 유지된다.

2026-09-22 사용자가 모든 디자인과 규칙을 확정했다. 규칙 2 서버 동작은 임시 PostgreSQL에서 검증했고, 운영 마이그레이션은 트랜잭션으로 적용했다. 빌드 11의 온라인 통합 검증과 TestFlight 배포 결과는 릴리스 기록에 남긴다.

남에게 온라인으로 설치하게 하는 공식 경로는 유료 개발자 계정(연 129,000원)의 TestFlight뿐이며, 저장소 쪽 준비는 끝나 있어서 계정과 App Store Connect 레코드만 만들면 아카이브해 올릴 수 있다. 준비된 것은 UserDefaults 사용 이유와 수집 항목(익명 계정 ID, 닉네임)을 적은 `App/PrivacyInfo.xcprivacy`, 버전 설정(`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`), 업로드 스크립트 `Tools/Release/upload.sh`, 그리고 외부 테스터 정보에 넣을 개인정보처리방침 `docs/privacy-policy.md`다.

1. https://developer.apple.com/programs/enroll 에서 Apple Developer Program에 개인으로 등록하면 승인까지 하루쯤 걸리며, 승인되면 Xcode → Settings → Accounts에 그 팀이 나타나고 Team ID를 알 수 있다.
2. https://appstoreconnect.apple.com 에서 앱을 새로 만들되 번들 ID는 `com.leejungheon.yachtdice.YachtDice`, 이름은 "요트 다이스", 기본 언어는 한국어로 하며, 번들 ID가 목록에 없으면 https://developer.apple.com/account/resources/identifiers 에서 먼저 등록한다.
3. 아카이브와 업로드는 스크립트 한 줄로 되며, Xcode에 로그인된 Apple ID로 서명과 업로드가 진행된다.

   ```sh
   DEVELOPMENT_TEAM=ABCDE12345 Tools/Release/upload.sh
   ```

   서명과 업로드는 App Store Connect의 Users and Access → Integrations → Team Keys에서 만든 API 키로 하며, 내려받은 `AuthKey_<KEY_ID>.p8`을 git이 무시하는 `Tools/Release/keys/`에 두면 `Tools/Release/env.sh`가 찾아 `ASC_KEY_PATH`·`ASC_KEY_ID`·`ASC_ISSUER_ID`를 채운다. 역할이 Admin이면 키만으로 끝나고, App Manager면 내보내기 단계가 Xcode → Settings → Accounts에 로그인된 팀 계정으로 되돌아가므로 그 세션이 살아 있어야 한다. .p8은 한 번만 내려받을 수 있으니 잃으면 키를 새로 만든다. Xcode에서 직접 하려면 실행 대상을 Any iOS Device로 두고 Product → Archive 뒤 Organizer에서 Distribute App → App Store Connect → Upload를 고르면 같다.
   API 키가 있으면 TestFlight 설정도 터미널에서 할 수 있는데, `Tools/Release/asc.swift`가 ES256 JWT를 만들어 App Store Connect API를 그대로 호출하므로 `swift Tools/Release/asc.swift get /v1/apps` 처럼 앱·빌드·베타 그룹·테스터·심사 상태를 읽고 `post`/`patch`로 바꿀 수 있다.
4. App Store Connect → TestFlight 탭에서 빌드 처리가 끝나면(보통 10분 안쪽) 외부 테스트 그룹을 만들고 Test Information에 연락처 이메일과 개인정보처리방침 URL(`docs/privacy-policy.md`를 GitHub Pages나 저장소 링크로)을 넣은 뒤 빌드를 그룹에 붙이면 첫 빌드는 간단한 Beta App Review를 거친다.
5. 그룹의 Public Link를 켜 링크를 나누면 받는 사람은 TestFlight 앱을 설치하고 링크를 눌러 받으며, 빌드는 90일 뒤 만료되고 새 빌드를 올릴 때는 `project.yml`의 `CURRENT_PROJECT_VERSION`을 1 올린다.

Game Center 엔타이틀먼트(`App/YachtDice.entitlements`)는 `project.yml`에 이미 걸려 있어 유료 팀으로 서명하면 로그인이 되며, 로그인은 선택이라 하면 표시 이름이 닉네임이 되고 게임별 승수가 리더보드 `wins.<게임>`에 오르고 안 해도 익명 계정으로 그대로 대전할 수 있다(자세한 구조는 "게임 허브" 절 참고).

## 온라인 대전

![실시간 온라인 대전 이중 경로 동기화 및 동시성 제어](docs/diagrams/online-match-architecture.png)

| 설계 항목 | 해결한 문제 | 구현 방식 |
|---|---|---|
| **방 입장 경합 제어** | 같은 방에 두 사람이 동시에 들어오는 동시성 경합 | `join_match` RPC에서 `SELECT FOR UPDATE` 행 잠금 안에서 규칙 버전 확인과 자리 배정 처리 |
| **상태 순서 역전 방지** | 늦게 도착한 이전 갱신이 최신 턴 기록을 덮어쓰는 문제 | 서버 `event_count`가 더 작을 때만 쓰는 조건부 갱신과 감소 거절 트리거(`matches_guard_event_count`) |
| **빠른 전달과 정합성 분리** | DB 저장 후 브로드캐스트 대기 지연과 소켓 단절 누락 | 채널(`match:<id>`)로 먼저 전파하되 DB를 최종 기준으로 삼고 3초 폴링으로 재동기화 |
| **비동기 차례 푸시 분리** | 푸시 발송 지연·실패가 턴 저장 트랜잭션에 미치는 영향 | DB 트리거 `matches_turn_webhook`가 `pg_net`으로 Edge Function `notify-turn`을 비동기 호출 |
| **처리량 한도 · 하위 호환** | 초당 100개 Realtime 한도 및 구버전 앱 혼재 | `live` 조준 상태 100ms 배칭(동시 5판 한도 계산), 구버전(빌드 11 이하)은 DB 경로로 호환 유지 |

온라인 대전은 Supabase 무료 티어(프로젝트 `yacht-dice`, 서울)로 동작하며, 기기마다 익명 로그인으로 계정 하나를 받고 6자리 방 코드로 상대와 만나며, 한 판은 `public.matches` 행 하나다. 행은 어떤 게임인지를 `game` 열로, 호스트·게스트의 Game Center `gamePlayerID`(미로그인이면 null)를 `host_player`·`guest_player` 열로, 끝났을 때의 승자 좌석을 `winner_seat` 열로 갖고, 매치 데이터는 게임마다 다른 모양의 JSON을 그대로 나른다 — 요트는 `MatchLog`, 그 외는 `GameCore`의 `MoveLog<G>`다.

굴림·고정·기록 이벤트나 수가 생길 때마다 클라이언트는 구독 중인 비공개 채널 `match:<id>`에 브로드캐스트 `move`로 로그 전체를 먼저 보내고 이어서 행을 갱신하며, 그러면 DB 트리거 `matches_broadcast`가 `realtime.broadcast_changes`로 같은 채널에 행 전체를 다시 쏘고, 상대는 그 채널을 세션 토큰으로 구독해 둘 중 먼저 온 것의 새 이벤트만 `GameState.canApply`(요트) 또는 게임별 `Game.canApply`(그 외)로 검증한 뒤 재생하며, 소켓이 끊긴 사이의 변경은 3초 폴링이 같은 행을 읽어 채우고 앱이 앞으로 돌아오면 한 번 더 읽는다. 행 갱신은 서버의 `event_count`가 보낼 값보다 작을 때만 걸리고 트리거 `matches_guard_event_count`가 `event_count`를 줄이는 갱신을 거절하므로, 빠른 길로 수를 먼저 받은 상대가 그 위에 둔 로그를 늦게 도착한 옛 갱신이 덮지 못한다.

요트 굴림과 컵퐁 던지기는 굴린 쪽의 연출이 끝나기를 기다리지 않고 손을 놓는 순간 올라가 두 화면이 같은 연출을 거의 함께 시작하며, 굴린 쪽 화면은 지금처럼 착지한 뒤에 결과를 드러낸다. 굴린 쪽은 궤적 ID·방향·회전 선택을 `throws` 열에 이벤트 번호와 함께 적어 두고 받는 쪽은 같은 값으로 재생하므로 두 화면이 같은 던지기를 보며, 같은 채널의 Presence로 상대의 접속을 명패의 점으로, 채널 상태로 연결 끊김을 띠로 보여 준다. 규칙 위반은 막지만 주사위는 각 클라이언트가 굴려 조작된 클라이언트의 "운 좋은 눈"은 막지 못하고(스펙 P2/P3 §7.4), 서버 쪽 RLS는 참가자만 행을 읽고 갱신하게 하며 `realtime.messages` 정책이 참가자만 그 토픽을 받게 하고, 방 입장은 `join_match` 함수가 대기 중인 빈 자리에만 넣으며, 좌석·게임·플레이어는 한 번 정해지면 트리거가 바꾸지 못하게 막고 끝난 매치는 아예 더 못 고치며, 3일 넘게 멈춘 판은 `pg_cron`이 10분마다 `abandoned`로 바꿔 목록에 "상대가 떠남"으로 보인다.

확정 전의 손놀림은 같은 채널의 브로드캐스트 `live`로 흘러 상대 화면에 보이는데, 오목은 고른 교차점을 상대 색의 반투명 돌로, 알까기는 당김선과 짧은 조준선과 배치 중인 초안을, 컵퐁은 공을 잡은 동안 "상대가 조준 중"을 보이며, `OnlineMatch.publishLive`가 100ms에 한 번으로 묶어 보내고 받는 쪽은 자기 로그와 같은 수 위의 것만 그리다가 상대 수가 오거나 상대가 채널을 떠나거나 연결이 끊기면 거둔다. 순간 상태는 로그·전적·`throws` 어디에도 저장하지 않아 놓쳐도 판에 영향이 없고, Supabase 무료 티어는 프로젝트 전체에서 초당 100개의 Realtime 메시지(보내기와 받기를 각각 센다)를 허용하므로 동시에 조준하는 판이 다섯을 넘으면 한도에 닿는다. 빌드 11 이하 앱은 `move`와 `live`를 받지 않고 DB 경로로 지금처럼 동작하므로 새 앱과 섞여 두어도 판이 이어진다.

게임 도중과 결과 카드가 떠 있는 동안에는 머리글 오른쪽의 😊 단추로 시스템 이모지 키보드를 열어 아이폰 기본 이모지 아무것이나 상대에게 보낼 수 있고, 고르는 순간 같은 채널의 브로드캐스트 `emoji`로 `{"emoji", "event_count"}`가 가며, 양쪽 화면에서는 아이메시지 화면 효과처럼 고른 이모지 여러 개가 화면 아래에서 위로 물밀듯이 3초쯤 올라온 뒤 보낸 사람 명패 모서리에 배지로 남는다. 물결은 그림자를 구운 이모지 그림 하나를 입자 28개의 코어 애니메이션 층에 실어 렌더 서버가 키프레임으로 움직이게 하므로 오르는 동안 메인 스레드가 프레임마다 다시 그리지 않으며, 시뮬레이터에서 3초마다 물결을 띄운 오목 화면의 앱 CPU가 프레임마다 Canvas로 그리던 때의 27%에서 1%로 줄었다. 판정과 빈도, 떠오름과 배지는 `ReactionBoard`(`App/Game`)가 맡는데, 한 글자이면서 UTF-8로 64바이트 이하인 이모지만 보내고 받아 이 통로로 글자가 오가지 않고, 보내기는 3초에 하나이며 받는 쪽은 같은 사람이 2초 안에 보낸 둘째를 버린다(망이 흔들려 조금 가깝게 닿은 정상 반응은 받는다). 배지는 보낸 순간의 수 뒤에 처음 차례가 바뀌면 사라지므로 상대가 내 수를 아직 재생하고 있어도 두 화면이 같은 수에서 배지를 지우고, 끝난 판에서는 다음 이모지로만 바뀐다. 반응은 저장하지 않아 그 판 화면을 보고 있지 않던 상대는 받지 못하며, 로컬 대전에는 받을 사람이 없어 단추가 없고, 빌드 11 이하와 P10 빌드는 `emoji`를 받지 않을 뿐 판은 그대로 이어진다.

Game Center로 로그인하면 `gamePlayerID`와 그 순간의 익명 uid를 security definer RPC `link_profile`이 `profiles` 테이블(`player`, `uid`, `name`)에 이어 두므로 앱을 지웠다 다시 깔아 uid가 바뀌어도 같은 `gamePlayerID`로 전적이 이어지고, 끝난 매치는 뷰 `records`가 `matches`에서 게임·플레이어(좌석에 `gamePlayerID`가 적혀 있으면 그것, 아니면 uid)별 승·패·무를 집계해 앱의 전적 카드와 Game Center 리더보드 제출의 원천이 된다. 로그인한 사람도 Game Center 열이 생기기 전이나 그 실행에서 신원을 잇지 못했을 때 둔 판은 좌석에 uid만 남아 uid 줄로 세어지므로, `RecordsStore`는 로그인했으면 `gamePlayerID` 줄과 지금 기기의 uid 줄을 함께 읽어 게임별로 더하며, 한 판의 내 좌석은 둘 중 한 줄에만 들어가 두 번 세지 않는다. 앱을 지웠다 깔기 전의 uid로 익명으로 둔 판은 지금 uid로 읽을 수 없어 전적에 들어오지 않는다.

앱이 닫혀 있어도 차례가 오면 알림이 오는데, 온라인 메뉴에 들어올 때 알림 권한을 묻고 APNs 토큰을 `device_tokens`에 올리며, 내 턴이 끝나 `turn_seat`가 바뀌거나 게스트가 들어오면 트리거 `matches_turn_webhook`가 `pg_net`으로 Edge Function `notify-turn`을 부르고, 함수는 알릴 좌석의 토큰을 읽어 APNs(HTTP/2, ES256 JWT)로 "내 차례"를 보내며 죽은 토큰은 지우고, 알림을 탭하면 그 판이 열린다. 함수 시크릿은 `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY`(.p8 본문), `APNS_BUNDLE_ID`, `WEBHOOK_SECRET`이며 `supabase secrets set --project-ref lkernselwouldtuialjh`로 넣고, `WEBHOOK_SECRET`은 Vault의 `webhook_secret`과 같은 값이어야 하며, 서버 SQL은 `supabase/migrations/`에, 함수는 `supabase/functions/notify-turn/`에 있고 JWT 생성은 `deno test supabase/functions/notify-turn/`으로 검증한다.

검증은 세 층으로 되어 있는데, 메모리 전송으로 두 세션이 12턴을 완주하고 힌트로 같은 자세에 멈추는 단위 테스트, `YACHT_SUPABASE_E2E=1`을 주면 실제 프로젝트에 익명 계정 둘로 방 만들기·입장·턴 왕복과 전달 지연(중앙값 1.5초 아래, 2026-10-22 측정은 0.084초)과 빠른 길 도착, 낯선 계정의 구독 거부와 브로드캐스트 차단, Presence와 순간 상태·이모지 반응 전달, 옛 갱신이 새 로그를 덮지 못하는 것, 자세 재현, 폴링만으로의 전달과, 오목 방을 만들어 다섯 수로 끝내고 `winner_seat`·`records`·끝난 매치의 불변까지 확인하는 통합 테스트(`SupabaseE2ETests`), 그리고 시뮬레이터 두 대가 화면에서 코드로 만나 턴을 주고받는 것까지 확인했다.

```sh
TEST_RUNNER_YACHT_SUPABASE_E2E=1 xcodebuild -project YachtDice.xcodeproj -scheme YachtDice \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:YachtDiceTests/SupabaseE2ETests test
```

익명 계정은 앱을 지우면 사라지므로 진행 중인 매치도 함께 잃으며(Game Center로 로그인해 두면 전적만은 `gamePlayerID`로 이어진다), 서버 설정은 대시보드에서 Anonymous sign-ins를 켜 두어야 하고, 익명 가입은 같은 IP에서 시간당 30회로 제한되어 통합 테스트를 한 시간에 여러 번 돌리면 `notSignedIn`(HTTP 429)으로 실패하므로 한 시간 뒤에 다시 돌린다. `GameCenterService`(`App/Online`)는 GameKit 턴제 매치가 아니라 신원 인증과 리더보드 제출만 맡으며, 대전 자체는 게임과 무관하게 Supabase로 돈다.

## 궤적 다시 굽기

`TrayGeometry`나 주사위 물성을 바꿨을 때만 필요하며, 스킴 `TrajectoryBaker`를 빌드한 뒤 반드시 Finder나 `open -a`로 앱을 띄워야 하는데 셸에서 바이너리를 직접 실행하거나 샌드박스 안에서 `open`하면 창이 생기지 않아 RealityKit 물리가 돌지 않고 CPU 0%로 영원히 대기한다. 진행 로그는 `open --stdout 파일 -a TrajectoryBaker.app`으로 받고 900회 시도에 약 15분이 걸리며, `--args -variants 30`으로 시도 수를 줄여 파라미터를 맞춰 보고, `--args -dice 5`로 그 개수만 굽거나 `--args -merge 기존.bin`으로 기존 아카이브 뒤에 이어 붙여 채택률이 낮은 조합만 보충할 수 있다. 굽기가 끝나면 `/private/tmp/trajectories.bin`을 `App/Resources/`에 덮어쓰고 `TrajectoryLibraryTests`와 `StageProjectionTests`로 개수·다양성·화면 안 배치를 확인한다.

## 저장소가 iCloud 안에 있다

iCloud Drive는 동기화 충돌 시 `Info 2.plist`처럼 " 2." 접미사 사본을 만드는데, `.gitignore`가 소스·설정 확장자에 대해서는 이를 무시하지만 `YachtDice 2.xcodeproj` 같은 디렉터리는 직접 지워야 하며, 프로젝트는 언제든 `xcodegen generate`로 다시 만들 수 있다.
