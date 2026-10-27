# P12 — 오목·컵퐁·알까기 컴퓨터 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 오목·컵퐁·알까기 메뉴에서 쉬움·보통·어려움 컴퓨터를 골라 끝까지 겨룰 수 있다.

**Architecture:** 새 패키지 `GameBots`(GameCore에만 의존)가 게임별로 "상태와 난수기를 받아 수를 돌려주는" 순수 함수를 갖고, `OnlineMatch<G>`는 컨테이너가 넘긴 `Computer`(좌석과 수 고르기 함수)로 컴퓨터 차례마다 생각·계산(메인 액터 밖)·두기를 맡으며, 컴퓨터의 수는 원격 수와 같은 `onRemoteMove` 재생 경로로 그려진다. 화면은 사람의 연출이 끝나면 `didFinishPresenting()`으로 알리고, 결과·배너·시점은 `GameMode.facesOpponent`로 가른다.

**Tech Stack:** Swift 6, SwiftPM 로컬 패키지, SwiftUI, Swift Testing, XCTest UI.

**Spec:** `docs/superpowers/specs/2026-10-23-p12-computer-opponents-design.md`

## Global Constraints

- iOS 18.0 이상, Swift 6, `SWIFT_STRICT_CONCURRENCY: complete`. 패키지를 더하거나 파일을 더하면 `xcodegen generate`를 돌린다.
- `GameBots`는 Foundation과 GameCore 외에 아무것도 import하지 않는다. 앱의 `BotDifficulty`(YachtBot)는 컨테이너에서 `BotLevel`로 옮긴다.
- 패키지 테스트: `swift test --package-path Packages/GameBots --scratch-path "$SCRATCH/gamebots-build"` (iCloud 안의 `.build`는 코드 서명이 실패한다).
- 앱 테스트: `xcodebuild -project YachtDice.xcodeproj -scheme YachtDice -destination 'id=64A5E02A-510C-4E97-AFF0-5BB8AFA368EB' -derivedDataPath "$SCRATCH/dd" -collect-test-diagnostics never -only-testing:<…> test`, `SCRATCH=/private/tmp/claude-501/-Users-leejungheon-Library-Mobile-Documents-com-apple-CloudDocs-yacht-dice-proj/8bf6896e-6449-4a26-ae36-cc8621d77f4c/scratchpad`. 기준선: 단위 269, UI 16.
- 값: 생각 시간 0.6~1.2초, 컵퐁 탐색 격자 좌우 -500…500(20 간격)·세기 300…800(10 간격), 알까기 후보 24방향 × 세기 300·500·700·1000, 점수 "상대 돌 × 10 − 내 돌 × 12 + 가장자리 항(같은 떨어뜨림 수 안에서만 순서를 가르는 1 미만의 값)".
- 문구·식별자: 메뉴 카드 "컴퓨터 대전"(부제 "난이도 셋 중 하나를 고른다"), `menu.<omok|cuppong|alkkagi>.bot`, `menu.<게임>.bot.<easy|normal|hard>`, 액션 바 "컴퓨터가 생각 중"(식별자 `computer.thinking`), UI 테스트 launch argument `-instantComputer`.
- 커밋: Conventional Commits, 한국어 제목, 본문은 왜만, 끝에 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. 브랜치 `feat/computer-opponents`, 푸시하지 않는다.

## Review Focus

- 컴퓨터가 생각하는 동안 사람이 판을 눌러도 수가 들어가지 않아야 한다 → Task 4의 입력 잠금 테스트.
- 저장된 판을 컴퓨터 차례로 다시 열면 멈추지 않고 컴퓨터가 두어야 한다 → Task 4의 복원 테스트.
- 화면을 떠나거나 판을 접으면 생각 중이던 컴퓨터가 뒤늦게 수를 두지 않아야 한다 → Task 4의 `stop()` 테스트.
- 연출을 알리지 않는 경우에도 컴퓨터가 영영 멈추지 않아야 한다 → Task 4의 안전 시간 테스트.
- 어느 단계, 어느 판에서도 컴퓨터가 규칙에 어긋난 수를 두지 않아야 한다 → Task 1~3의 공통 합법성 테스트.

---

## 파일 구조

| 파일 | 책임 |
|---|---|
| `Packages/GameBots/Package.swift`, `Sources/GameBots/BotLevel.swift`, `SplitMix.swift` | 패키지, 단계, 테스트용 씨앗 난수기 (Task 1) |
| `Packages/GameBots/Sources/GameBots/OmokBot.swift` + 테스트 | 오목 (Task 1) |
| `Packages/GameBots/Sources/GameBots/CupPongBot.swift` + 테스트 | 컵퐁 (Task 2) |
| `Packages/GameBots/Sources/GameBots/AlkkagiBot.swift` + 테스트 | 알까기 (Task 3) |
| `App/Game/OnlineMatch.swift`, `Tests/YachtDiceTests/OnlineMatchComputerTests.swift` | 컴퓨터 차례 진행 (Task 4) |
| `project.yml`, `App/Game/Participant.swift`, `App/AppContainer.swift`, `App/Games/*/…Menu.swift`, `App/Games/*/…Screen.swift`, `Tests/YachtDiceUITests/OmokUITests.swift` | 연결·메뉴·화면 (Task 5) |
| `README.md`, 스펙 | 문서 (Task 6) |

---

### Task 1: `GameBots` 패키지와 오목 컴퓨터

**Files:** Create `Packages/GameBots/Package.swift`, `Sources/GameBots/{BotLevel,SplitMix,OmokBot}.swift`, `Tests/GameBotsTests/OmokBotTests.swift`

**Interfaces:**
- Produces: `public enum BotLevel: String, CaseIterable, Sendable { case easy, normal, hard }`, `public struct SplitMix: RandomNumberGenerator { public init(seed: UInt64) }`, `public enum OmokBot { public static func move(for state: Omok.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Omok.Move }`

- [ ] **Step 1: 실패하는 테스트를 쓴다**

```swift
@Test("어느 단계든 바로 이기는 자리를 둔다", arguments: BotLevel.allCases)
// 흑 넷 (5,9)…(8,9)에 백 넷이 흩어진 판, 흑 차례 → (4,9) 또는 (9,9)
@Test("보통·어려움은 상대가 다음에 이길 자리를 막는다", arguments: [BotLevel.normal, .hard])
// 백이 (5,9)…(8,9)로 넷, 한쪽 (4,9)는 흑이 막았고 흑 차례 → (9,9)
@Test("어려움은 상대의 열린 셋을 막는다")
// 백 열린 셋 (7,9),(8,9),(9,9), 양 끝 비었고 흑 차례, 흑에게 더 급한 수 없음 → (6,9) 또는 (10,9)
@Test("빈 판의 첫 수는 가운데다", arguments: BotLevel.allCases)   // (9,9)
@Test("어느 단계든 둔 수는 규칙에 맞는다", arguments: BotLevel.allCases)
// 씨앗 1…20의 무작위 판(서로 무작위로 10~40수)에서 Omok.canApply(move, to: state)
@Test("어려움이 쉬움을 씨앗 고정 10판 중 8판 이상 이긴다")   // 판마다 흑백을 바꾼다
```

- [ ] **Step 2: 실패를 확인한다** — Run: 패키지 테스트. Expected: 컴파일 실패
- [ ] **Step 3: 구현한다** — 스펙 4.1의 후보·점수·단계 규칙을 따른다. 점수 가중치는 구현자가 정하되 다섯 > 열린 넷 > 막힌 넷 = 열린 셋 두 개 > 열린 셋 > 막힌 셋 > 둘 순서를 지키고, 막는 점수는 같은 모양의 공격 점수보다 조금 낮게 둔다.
- [ ] **Step 4: 통과를 확인한다** — Run: 패키지 테스트. Expected: PASS
- [ ] **Step 5: 커밋한다** — `feat(bots): 오목 컴퓨터를 세 단계로 만든다`

---

### Task 2: 컵퐁 컴퓨터

**Files:** Create `Packages/GameBots/Sources/GameBots/CupPongBot.swift`, `Tests/GameBotsTests/CupPongBotTests.swift`

**Interfaces:**
- Produces: `public enum CupPongBot { public static func shot(for state: CupPong.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> CupPong.Shot }` — 던지는 좌석은 `state.nextSeat`, 노리는 컵은 `state.cups[1 - seat]`

- [ ] **Step 1: 실패하는 테스트를 쓴다**

```swift
@Test("꽉 찬 컵을 상대로 넣는 비율이 단계별 목표 안이다", arguments: [(BotLevel.easy, 0.10...0.35), (.normal, 0.30...0.60), (.hard, 0.55...0.85)])
// SplitMix(seed: 2026) 하나로 200번: shot(for: CupPong.initial(), …) → CupPong.simulate(shot, against: 꽉 찬 컵).landing.cup != nil 비율
@Test("컵이 하나 남으면 그 컵을 노린다")   // 컵 4만 남은 상태, 어려움 50번 중 그 컵에 들어간 비율 ≥ 0.5, 다른 컵 인덱스는 나올 수 없다
@Test("어느 단계든 던지기는 규칙 범위 안이다", arguments: BotLevel.allCases)   // CupPong.canApply
```

- [ ] **Step 2: 실패를 확인한다** — Expected: 컴파일 실패
- [ ] **Step 3: 구현한다** — 남은 컵을 앞쪽(인덱스가 큰 쪽)부터 고르고, 그 컵에 들어가는 격자 던지기들의 좌우·세기 중앙값을 기준으로 단계별 정규분포 흔들기(Box–Muller)를 더한 뒤 규칙 범위로 자른다. 흔드는 폭은 이 테스트가 통과하도록 맞춘다. 들어가는 던지기가 하나도 없는 컵이면 다음 컵을 노린다.
- [ ] **Step 4: 통과를 확인한다** — Expected: PASS
- [ ] **Step 5: 커밋한다** — `feat(bots): 컵퐁 컴퓨터를 세 단계로 만든다`

---

### Task 3: 알까기 컴퓨터

**Files:** Create `Packages/GameBots/Sources/GameBots/AlkkagiBot.swift`, `Tests/GameBotsTests/AlkkagiBotTests.swift`

**Interfaces:**
- Produces: `public enum AlkkagiBot { public static func move(for state: Alkkagi.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Alkkagi.Move }` — 단계(`phase`)가 `.setup`이면 `.setup`, `.play`면 `.flick`, `.roundOver`이면 `.nextRound`

- [ ] **Step 1: 실패하는 테스트를 쓴다**

```swift
@Test("배치는 어느 단계든 규칙에 맞는다", arguments: BotLevel.allCases)   // 씨앗 1…20, 라운드 1~3 맵, 좌석 0·1: placementIsValid
@Test("상대 돌을 떨어뜨릴 수 있으면 어려움은 떨어뜨린다")
// 컴퓨터 돌 하나가 가장자리 가까운 상대 돌 바로 앞에 있는 판 → 고른 튕김의 simulate에서 상대 돌 dropped ≥ 1
@Test("어느 단계든 제 돌만 떨어뜨리는 수는 두지 않는다", arguments: BotLevel.allCases)
// 같은 판에서 고른 튕김: 떨어진 내 돌 수 ≤ 떨어진 상대 돌 수
@Test("라운드가 끝났고 다음 선공이면 다음 라운드를 둔다")   // phase == .roundOver → .nextRound
@Test("어느 단계든 둔 수는 규칙에 맞는다", arguments: BotLevel.allCases)   // 무작위 진행 판들에서 Alkkagi.canApply
```

- [ ] **Step 2: 실패를 확인한다** — Expected: 컴파일 실패
- [ ] **Step 3: 구현한다** — 스펙 4.3을 따른다. 배치는 기본 배치에서 돌마다 진영 안 이웃 교차점으로 옮기는 시도를 `placementIsValid`가 참일 때만 받아들이고, 쉬움은 기본 배치 그대로다.
- [ ] **Step 4: 통과를 확인한다** — Expected: PASS
- [ ] **Step 5: 커밋한다** — `feat(bots): 알까기 컴퓨터를 세 단계로 만든다`

---

### Task 4: `OnlineMatch`가 컴퓨터 차례를 진행한다

**Files:** Modify `App/Game/OnlineMatch.swift`; Create `Tests/YachtDiceTests/OnlineMatchComputerTests.swift`

**Interfaces:**
- Produces:
  - `struct Computer: Sendable { let seat: Int; let thinking: ClosedRange<Double>; let choose: @Sendable (G.State) -> G.Move }` (`OnlineMatch` 안의 중첩 타입)
  - `init(game:mode:participants:log:transport:computer: Computer? = nil)`
  - `private(set) var isComputerThinking: Bool`
  - `var presentsLocalMoves = false` — 참이면 사람의 수 뒤에 `didFinishPresenting()`을 기다렸다가(최대 8초) 생각을 시작한다
  - `func didFinishPresenting()`, `func startComputer()` — 판을 연 뒤나 복원한 뒤 컴퓨터 차례면 생각을 시작한다
- 규칙: 컴퓨터가 있으면 `localSeat`는 사람 좌석이다. 컴퓨터의 수는 `isReplaying`을 세운 채 `onRemoteMove`로 그린 뒤 로그에 더하고, 저장(`onLogChanged`)·`lastRemoteMove`·끝남 알림은 원격 수와 같다. 수 고르기는 `Task.detached`에서 한다. 같은 좌석이 이어 둘 차례면(컵퐁 명중, 알까기 라운드 진행) 다시 생각한다. `stop()`은 생각 중인 Task를 취소하고 취소된 Task는 수를 두지 않는다.

- [ ] **Step 1: 실패하는 테스트를 쓴다**

오목 판, 사람 좌석 0, 컴퓨터 좌석 1, `thinking: 0...0`, `choose`는 비어 있는 첫 교차점을 고르는 테스트용 함수.

```swift
@Test("사람이 두면 컴퓨터가 응수하고 차례가 돌아온다")   // play((9,9)) → 2초 안에 log.moves.count == 2, isLocalTurn, lastRemoteMove?.seat == 1
@Test("컴퓨터 차례에는 사람의 수를 받지 않는다")   // thinking 0.3...0.3, play 직후 isComputerThinking, play((0,0)) == false
@Test("컴퓨터 차례에서 시작한 판은 startComputer로 바로 둔다")   // 수 하나(사람)가 든 로그로 열고 startComputer() → 수 2
@Test("연출을 알리는 화면이면 알림을 기다렸다가 생각한다")   // presentsLocalMoves = true: play 뒤 0.2초에 수 1, didFinishPresenting() 뒤 수 2
@Test("연출 알림이 오지 않아도 정해진 시간 뒤에는 생각한다")   // 안전 시간을 테스트에서 0.3초로 주입: 0.5초 뒤 수 2
@Test("stop() 뒤에는 생각 중이던 컴퓨터가 두지 않는다")   // thinking 0.3...0.3, play 뒤 stop(), 0.6초 뒤 수 1
@Test("컴퓨터의 수도 저장된다")   // onLogChanged가 수 2인 로그를 받는다
@Test("끝나면 컴퓨터가 더 두지 않는다")   // 사람이 다섯을 이으면 outcome == .win(0), 0.3초 뒤에도 수가 그대로다
```

- [ ] **Step 2: 실패를 확인한다** — Expected: `computer:` 인자가 없어 컴파일 실패
- [ ] **Step 3: 구현한다** — 안전 시간은 기본 8초이고 테스트가 바꿀 수 있는 내부 속성으로 둔다. 생각 시간은 `thinking`에서 무작위로 고른다.
- [ ] **Step 4: 통과와 기존 세션 테스트를 확인한다** — Run: `-only-testing:YachtDiceTests/OnlineMatchComputerTests -only-testing:YachtDiceTests/OnlineMatchTests -only-testing:YachtDiceTests/OnlineMatchLiveTests -only-testing:YachtDiceTests/CupPongMatchTests`. Expected: PASS
- [ ] **Step 5: 커밋한다** — `feat(games): 판 세션이 컴퓨터 차례를 생각하고 두게 한다`

---

### Task 5: 메뉴·컨테이너·화면 연결

**Files:** Modify `project.yml`, `App/Game/Participant.swift`, `App/AppContainer.swift`, `App/Games/Omok/{OmokMenu,OmokScreen}.swift`, `App/Games/CupPong/{CupPongMenu,CupPongScreen}.swift`, `App/Games/Alkkagi/{AlkkagiMenu,AlkkagiScreen}.swift`, `Tests/YachtDiceUITests/OmokUITests.swift`

**Interfaces:**
- Consumes: Task 1~3의 봇 함수, Task 4의 `Computer`·`isComputerThinking`·`presentsLocalMoves`·`didFinishPresenting()`·`startComputer()`
- Produces: `GameMode.facesOpponent: Bool`(온라인이거나 컴퓨터 대전), `AppContainer.startOmokBot(_:)`, `startCupPongBot(_:)`, `startAlkkagiBot(_:)` (모두 `BotDifficulty`를 받는다)

- [ ] **Step 1: 실패하는 UI 테스트를 쓴다**

`OmokUITests`에 `test_컴퓨터_쉬움과_한_수씩_둔다`: `-instantComputer`로 띄워 `hub.omok` → `menu.omok.bot` → `menu.omok.bot.easy` → (9,9) 탭·놓기 → `header.status`가 "2수"가 될 때까지(5초) 기다린다.

- [ ] **Step 2: 실패를 확인한다** — Run: `-only-testing:YachtDiceUITests/OmokUITests`. Expected: `menu.omok.bot`이 없어 실패
- [ ] **Step 3: 연결한다**
  - `project.yml`에 `GameBots` 패키지와 앱 의존성을 더한다.
  - 컨테이너는 참가자에 `.bot(difficulty)`가 있으면 그 좌석과 `BotLevel`로 게임별 `Computer`를 만들어 판을 열고(생각 시간 0.6...1.2, `-instantComputer`면 0...0), 연 뒤 `startComputer()`를 부른다. 새 판 시작 함수 셋은 `[.human(name: "나"), .bot(difficulty)]`로 연다.
  - 메뉴 셋에 요트 `MenuScreen`과 같은 펼침형 "컴퓨터 대전" 카드를 둔다.
  - 화면: 결과 문구·차례 배너·`mySeat`·컵퐁 "상대가 내 컵 … 노린다"·알까기 배치 잠금이 `mode.isOnline`을 보던 곳을 `mode.facesOpponent`로 바꾸고(반응·사진 동기화·연결 띠·알까기 판 뒤집기·상대 조준 표시는 그대로 `isOnline`), 컴퓨터가 생각하는 동안 액션 바에 "컴퓨터가 생각 중"을 보인다. 컵퐁·알까기 화면은 나타날 때 `presentsLocalMoves = true`로 두고 사람의 연출이 끝나면 `didFinishPresenting()`을 부른다.
- [ ] **Step 4: UI 테스트와 단위 테스트를 확인한다** — Run: `-only-testing:YachtDiceUITests` 전체, 이어서 `-only-testing:YachtDiceTests`. Expected: 모두 통과
- [ ] **Step 5: 커밋한다** — `feat(games): 오목·컵퐁·알까기 메뉴에 컴퓨터 대전을 연다`

---

### Task 6: 문서

**Files:** Modify `README.md`, 스펙

- [ ] **Step 1:** README 첫 문단의 모드 설명(요트만 컴퓨터 대전)을 네 게임 모두로 고치고, "게임 허브" 절에 `GameBots`와 게임별 컴퓨터 한 문단을 더하며, 스펙 상태를 구현 완료로 바꾼다. `writing-korean-prose` 문체를 따른다.
- [ ] **Step 2: 커밋한다** — `docs: 컴퓨터 대전을 README에 적는다`
