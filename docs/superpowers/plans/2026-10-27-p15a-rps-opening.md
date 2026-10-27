# P15a 가위바위보 선공 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 이 계획은 사용자 지시에 따라 **오른쪽 창의 Codex가 작업 순서대로 수행**한다. 작업마다 검증을 돌려 통과를 확인하고 커밋하며, 계획과 다르게 정한 것은 커밋 본문에 `판단:`으로 남긴다. 작업 9의 운영 DB 반영과 운영 E2E는 Codex가 하지 않고 Claude가 사용자 승인을 받아 한다. 전체 검토는 Claude가 한다. 서버 시계(차례 제한·기다림 몫·알림·한 번에 한 경기·지우기 제한)는 다음 계획 P15b가 이 계획의 결과 위에 만든다.

**Goal:** 요트·오목·컵퐁·알까기·활쏘기의 모든 새 2인 경기를 게임 화면 위의 가위바위보(시안 C 말풍선)로 시작해 이긴 사람이 먼저·나중을 고르게 하고, 요트를 2인 대전과 혼자 연습만 남긴다.

**Architecture:** 선공은 게임 규칙 밖의 **여는 수(`Opening`: 선공 좌석과 씨앗)**로 두고, 로그 머리에 한 번 적은 뒤에야 수를 받는다. `GameCore`의 `Game`은 `initial(_ opening:)`으로 첫 상태를 만들고, `MoveLog`와 요트의 `MatchLog`는 `opening`이 비어 있으면 수를 거부한다. 업데이트 전 로그는 이전 규칙 버전으로 읽어 여는 수 없이 좌석 0이 선공인 지금 규칙으로 연다. 가위바위보 진행은 앱의 `OpeningSession` 하나가 맡아 같은 기기·컴퓨터는 앱 안에서, 온라인은 서버 RPC(`rps_throw`, `rps_choose`)로 판정하며, 서버는 두 손이 다 들어오기 전에는 어느 손도 내보내지 않고 판정이 끝나면 `matches.log.opening`을 직접 적는다. 화면은 공용 `OpeningOverlay`(가운데 카드)와 명패에 붙는 `openingBubble`(말풍선)만 쓴다.

**Tech Stack:** Swift 6 엄격 동시성, SwiftUI(iOS 18+), Swift Testing·XCTest UI, XcodeGen, Supabase(Postgres plpgsql, Realtime broadcast).

**Spec:** `docs/superpowers/specs/2026-10-27-p15-match-start-and-clock-design.md` (기준 시안 `docs/superpowers/specs/2026-10-27-p15-assets/rps-speech-bubble.jpg`)

## Global Constraints

- 새 2인 경기는 첫 수 전에 가위바위보를 한 번 하며, 비기면 바로 다시 내고, 이긴 사람이 "먼저"·"나중에"를 고른다. "한 판 더"와 요트 "새 게임"도 새 경기다. 요트 혼자 연습은 가위바위보가 없다.
- 시간: 손 고르기 5초(지나면 그 사람 손을 무작위로 낸다), 이긴 사람 고르기 5초(지나면 "먼저"). 가운데 카드에 글자 없는 5초 고리를 둔다. 펼침은 두 말풍선이 동시에 바뀐다.
- 문구는 이것만 쓴다: "가위바위보", "이겼다!", "아쉽다!"(진 쪽, 같은 길이), "비겼다!", "먼저 할래?", "먼저", "나중에", "상대가 고르는 중", 오목 버튼 아래의 "흑돌"·"백돌". 같은 기기 2인은 결과와 질문 앞에 이긴 사람 이름을 붙인다(예: "민준 이겼다!", "민준, 먼저 할래?"). 설명 문장은 더하지 않는다.
- 손 모양은 그림 문자 ✌️(가위)·✊(바위)·✋(보). `Hand`의 원시값은 바위 0, 보 1, 가위 2이고 `a`가 `b`를 이기는 조건은 `(a - b + 3) % 3 == 1`이다(서버 SQL과 같다).
- 게임마다 "먼저"의 뜻: 요트 첫 턴, 오목 흑돌(먼저 두는 쪽이 흑), 컵퐁 첫 공, 알까기 1라운드 배치와 첫 튕김(이후 라운드는 번갈아), 활쏘기 1라운드 먼저(2R 반대, 3R 같음).
- 컴퓨터는 손과 먼저·나중을 무작위로 고르고 사람이 낸 뒤 잠깐 생각하는 척한다. 같은 기기 2인은 요트의 `HandoffOverlay`로 한 사람씩 가린 채 낸다.
- 좌석의 정체는 바꾸지 않는다: 온라인 좌석 0은 방장, 컴퓨터 대전 좌석 0은 사람이다. `winner_seat`·`records`는 그대로 맞는다.
- 업데이트 전 로그(오목·컵퐁 규칙 2, 알까기 규칙 4, `rulesVersion`이 없는 요트)는 그대로 열려 가위바위보 없이 좌석 0이 선공으로 끝까지 둔다. 다시 저장해도 이전 버전 번호를 그대로 쓴다.
- 새 규칙 버전: 오목 3(이전 2), 컵퐁 3(이전 2), 알까기 5(이전 4), 활쏘기 2(이전 없음 — 출시 전이라 v1 로그는 읽지 않는다), 요트 `MatchLog.rulesVersion` 2(이전 1).
- 결과가 나기 전에 같은 기기·컴퓨터 대전 앱을 끄면 다시 열 때 처음부터 한다. 온라인에서 이미 낸 손은 서버에 남아 다시 고를 수 없다.
- 크롬은 P13 펠트(`Theme.accented(for:)`, `paperCard`, `brassButton`, `FeltBackground`)와 게임별 강조색을 따른다. 동작 줄이기면 흔들림·튀어나옴 없이 바로 바뀐다. 가장 큰 글자에서도 카드와 버튼이 화면 안에 있고 명패를 가리지 않는다.
- 새 파일을 더하면 `xcodegen generate`. 테스트: 시뮬레이터 `64A5E02A-510C-4E97-AFF0-5BB8AFA368EB`, `-derivedDataPath /private/tmp/p15-build`, `-collect-test-diagnostics never`. 패키지는 `swift test --package-path Packages/<이름> --scratch-path /private/tmp/p15-<이름>`.
- 코드 주석과 커밋 본문은 한국어 평서문(~다), 커밋 제목은 `feat(p15): …`·`test(p15): …`. 브랜치는 `feat/archery`의 끝(`6414ed6` 이후)에서 새로 딴 `feat/p15-opening`.

## Review Focus

1. **여는 수가 두 번 들어오는 경우**: 온라인에서 서버 상태 스트림과 상대 로그 재생이 같은 여는 수를 거의 함께 줄 때 한 번만 적용되고, 서로 다른 여는 수가 오면 판을 열지 않고 오류를 남겨야 한다 — 작업 7의 두 세션 테스트에 넣는다.
2. **다시 연 온라인 가위바위보**: 손을 낸 뒤 앱을 다시 열면 다시 고를 수 없고 상대를 기다리는 상태로 돌아와야 한다 — 작업 7에 서버 상태 `thrown`으로 복원하는 테스트를 넣는다.
3. **컴퓨터가 이기고 "나중에"를 고른 판**: 사람이 먼저 두고, 여는 수 전에는 컴퓨터가 어떤 수도 두지 않으며, 알까기는 사람이 먼저 놓는다 — 작업 4에 테스트가 있다.
4. **이전 로그 이어하기**: 오목 규칙 2, 알까기 규칙 4, 요트 3인 저장 판이 가위바위보 없이 열리고 다시 저장해도 이전 버전 번호를 지킨다 — 작업 1·2·8에 테스트가 있다.
5. **같은 기기에서 앞사람 손 숨기기**: 넘겨 주기 동안 화면과 VoiceOver 어디에도 앞사람의 손이 드러나지 않는다 — 작업 5의 UI 테스트가 접근성 트리에 손 이름이 없는지 본다.

---

### Task 1: GameCore — 여는 수, 가위바위보 판정, 네 게임의 선공

**Files:**
- Create: `Packages/GameCore/Sources/GameCore/Opening.swift`
- Modify: `Packages/GameCore/Sources/GameCore/Game.swift`, `MoveLog.swift`, `Omok.swift`, `CupPong.swift`, `Alkkagi.swift`, `Archery.swift`
- Modify: `Packages/GameBots/Sources/GameBots/OmokBot.swift`, `ArcheryBot.swift`
- Modify (컴파일만): `App/AppContainer.swift`(`newArcheryLog`), `App/Online/SupabaseService.swift`(`initialLog` 활쏘기), `App/Games/Omok/OmokBoardView.swift`·`OmokScreen.swift`(돌 색)
- Test: `Packages/GameCore/Tests/GameCoreTests/OpeningTests.swift`(새로), `MoveLogTests.swift`, `RulesVersionTests.swift`, `OmokTests.swift`, `CupPongTests.swift`, `AlkkagiTests.swift`, `ArcheryRulesTests.swift`, `ArcheryPhysicsTests.swift`, `Packages/GameBots/Tests/GameBotsTests/*`

**Interfaces:**
- Produces:
  - `public struct Opening: Codable, Equatable, Sendable { public let firstSeat: Int; public let seed: UInt32; public static let standard = Opening(firstSeat: 0, seed: 0) }` — JSON은 `{"firstSeat":1,"seed":123}`.
  - `public enum Hand: Int, Codable, CaseIterable, Sendable { case rock = 0, paper = 1, scissors = 2 }`와 `public static func Hand.winner(_ a: Hand, _ b: Hand) -> Int?` — `a`가 이기면 0, `b`가 이기면 1, 같으면 nil.
  - `Game`에 `static func initial(_ opening: Opening) -> State`와 `static var legacyRulesVersion: Int? { get }`(기본 nil)을 더하고, 확장으로 `static func initial() -> State { initial(.standard) }`를 둔다.
  - `MoveLog<G>`: `public private(set) var rulesVersion: Int`, `public private(set) var opening: Opening?`, `public init()`(= `init(opening: .standard)`, 테스트와 기존 호출용), `public init(opening: Opening)`, `public static func awaitingOpening() -> MoveLog`, `public var isLegacy: Bool`(`rulesVersion == G.legacyRulesVersion`), `public var needsOpening: Bool`(`!isLegacy && opening == nil`), `@discardableResult public mutating func open(_ opening: Opening) -> Bool`(여는 수가 비어 있고 수가 없고 `firstSeat`이 `0..<G.seatCount`일 때만 참), `append`는 `needsOpening`이면 거짓. 인코딩은 `{"rulesVersion":N,"opening":{…}?,"moves":[…]}`이고 이전 버전 로그는 이전 번호와 `opening` 없이 쓴다. 디코딩은 `G.rulesVersion`(여는 수는 있거나 없다 — 없으면 수도 없어야 한다)과 `G.legacyRulesVersion`(여는 수 없음, `.standard`로 재생)만 받는다.
  - `Omok`: `rulesVersion = 3`, `legacyRulesVersion = 2`, `State.firstSeat`, 칸 값은 이제 **돌 색**(1 흑, 2 백)이고 `public func stone(forSeat seat: Int) -> UInt8`(`seat == firstSeat ? 1 : 2`). `initial(_:)`은 `nextSeat = firstSeat`.
  - `CupPong`: `rulesVersion = 3`, `legacyRulesVersion = 2`, `initial(_:)`은 `nextSeat = firstSeat`.
  - `Alkkagi`: `rulesVersion = 5`, `legacyRulesVersion = 4`, `State.firstSeat`(인코딩 키 `firstSeat`, 없으면 0), `startingSeat = (roundNumber - 1 + firstSeat) % 2`, `initial(_:)`은 `nextSeat = firstSeat`, `.nextRound`는 `firstSeat`을 이어 간다.
  - `Archery`: `rulesVersion = 2`, `legacyRulesVersion = nil`, `Move`에서 `.start`를 지우고 `initial(_:)`이 `seed`·`firstSeat`·`nextSeat`을 채운다(`seed`의 타입 `UInt32?`는 그대로 두고 언제나 채운다).
  - `OmokBot`은 `state.stone(forSeat:)`로 내 돌과 상대 돌을 고르고, `ArcheryBot`은 `.start` 분기를 지운다.

- [ ] **Step 1: 실패하는 테스트를 쓴다.**
  - `OpeningTests.판정`: 아홉 쌍 전부 — `winner(.rock, .scissors) == 0`, `winner(.paper, .rock) == 0`, `winner(.scissors, .paper) == 0`, 뒤집은 셋은 1, 같은 셋은 nil.
  - `MoveLogTests.여는_수_전에는_수를_받지_않는다`: `awaitingOpening()`은 `needsOpening`이고 `append`가 거짓, `open(Opening(firstSeat: 1, seed: 7))`이 참이고 다시 `open`하면 거짓, 그 뒤 `append`가 참.
  - `MoveLogTests.여는_수_왕복`: 연 로그를 인코딩한 JSON에 `opening.firstSeat == 1`, `opening.seed == 7`, `rulesVersion == G.rulesVersion`이 있고 디코딩하면 같은 상태다. 여는 수 없는 새 버전 로그에 수가 하나라도 있으면 디코딩이 실패한다.
  - `RulesVersionTests`: 오목 `{"rulesVersion":2,"moves":[{"x":7,"y":7}]}`는 이전 로그로 열려 좌석 0이 흑을 두었고 다시 인코딩해도 `rulesVersion == 2`이며 `opening` 키가 없다. 알까기 규칙 4도 같다. 오목 규칙 1, 알까기 규칙 3, 활쏘기 규칙 1은 거부한다. `Omok.rulesVersion == 3 && CupPong.rulesVersion == 3 && Alkkagi.rulesVersion == 5 && Archery.rulesVersion == 2`.
  - `OmokTests.선공_좌석이_흑이다`: `initial(Opening(firstSeat: 1, seed: 0))`에서 `nextSeat == 1`, 좌석 1의 첫 수 칸 값이 1(흑), 좌석 0의 다음 수 칸 값이 2(백), 좌석 1이 다섯을 이으면 `.win(seat: 1)`.
  - `CupPongTests.선공_좌석이_먼저_던진다`: `initial(Opening(firstSeat: 1, seed: 0)).nextSeat == 1`.
  - `AlkkagiTests.선공_좌석이_먼저_놓고_먼저_튕긴다`: `firstSeat 1`이면 좌석 1이 먼저 배치하고, 둘 다 놓은 뒤 좌석 1이 튕기며, 2라운드 시작 좌석은 0, 3라운드는 1이다. 이전 로그(`firstSeat` 키 없음)는 지금처럼 0에서 시작한다.
  - `ArcheryRulesTests`: `initial(Opening(firstSeat: 1, seed: 42))`의 `seed == 42`, `nextSeat == 1`, 1R 선공 1·2R 선공 0·3R 선공 1. 기존 `.start` 테스트는 `initial(_:)`로 옮긴다.
- [ ] **Step 2: 실패를 확인한다.** Run: `swift test --package-path Packages/GameCore --scratch-path /private/tmp/p15-GameCore` — Expected: 새 테스트가 컴파일 오류나 실패로 떨어진다.
- [ ] **Step 3: 위 인터페이스를 구현한다.** 오목의 `longestLine`은 칸 값(색)으로 이어 세므로 그대로 두고 둘 돌만 `stone(forSeat:)`로 바꾼다. 앱의 오목 그림은 `black: stone == 1`을 그대로 쓰고, 미리보기와 명패의 색만 `state.stone(forSeat:) == 1`로 바꾼다. 앱의 활쏘기 새 로그는 이 작업에서는 `MoveLog<Archery>(opening: Opening(firstSeat: 0, seed: .random(in: .min ... .max)))`로 두어 컴파일만 맞춘다(작업 4에서 가위바위보로 바꾼다).
- [ ] **Step 4: 통과를 확인한다.** Run: GameCore·GameBots 패키지 테스트, 그리고 앱 빌드(`xcodebuild … build-for-testing`). Expected: 모두 통과, 앱 빌드 성공.
- [ ] **Step 5: 커밋한다.** `feat(p15): 게임 규칙이 여는 수로 선공을 받는다`

### Task 2: YachtCore — 요트의 선공과 여는 수

**Files:**
- Modify: `Packages/YachtCore/Sources/YachtCore/GameState.swift`, `MatchLog.swift`
- Test: `Packages/YachtCore/Tests/YachtCoreTests/MatchLogTests.swift`, `GameStateTests.swift`

**Interfaces:**
- Produces:
  - `GameState.init(playerCount: Int = 1, firstPlayer: Int = 0)`, `public private(set) var firstPlayer: Int`. `currentPlayer`는 `firstPlayer`에서 시작하고 `turnIndex`는 차례가 `firstPlayer`로 돌아올 때 오른다. `replaying(_:playerCount:firstPlayer:)`(기본 0).
  - `MatchLog.Opening: Codable, Equatable, Sendable { firstSeat: Int; seed: UInt32 }` — GameCore의 `Opening`과 같은 JSON 모양(YachtCore는 Foundation 밖을 들이지 않는다).
  - `MatchLog.rulesVersion = 2`(정적), 인스턴스 `rulesVersion`(없으면 1로 읽는다), `opening: Opening?`, `init(playerCount:)`(= 여는 수 `firstSeat 0`으로 연 로그 — 혼자 연습·테스트용), `static func awaitingOpening(playerCount:) -> MatchLog`, `isLegacy`(`rulesVersion < 2`), `needsOpening`(`!isLegacy && opening == nil && playerCount > 1`), `mutating func open(_:) -> Bool`, `firstPlayer`(`opening?.firstSeat ?? 0`). 인코딩은 늘 `rulesVersion`을 쓴다. `decoded(from:)`는 `firstSeat`이 `0..<playerCount`인지, 여는 수가 필요한 로그에 이벤트가 없는지 본다.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** `firstPlayer: 1`인 2인 판에서 좌석 1이 먼저 굴리고, 좌석 0이 기록한 뒤에 `turnIndex`가 2가 되며, 12턴 끝에 `gameEnded`가 된다. `rulesVersion` 키가 없는 3인 로그는 `isLegacy`이고 좌석 0이 먼저다. `awaitingOpening(playerCount: 2)`에 이벤트를 넣은 JSON은 디코딩이 실패한다. `open`은 한 번만 참이다.
- [ ] **Step 2: 실패를 확인한다.** Run: `swift test --package-path Packages/YachtCore --scratch-path /private/tmp/p15-YachtCore`
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** YachtCore·YachtBot 패키지 테스트와 앱 빌드.
- [ ] **Step 5: 커밋한다.** `feat(p15): 요트 로그가 여는 수로 선공을 받는다`

### Task 3: OpeningSession — 같은 기기와 컴퓨터의 가위바위보

**Files:**
- Create: `App/Game/Opening/OpeningSession.swift`, `App/Game/Opening/OpeningTiming.swift`
- Test: `Tests/YachtDiceTests/OpeningSessionTests.swift`

**Interfaces:**
- Consumes: 작업 1의 `Opening`, `Hand`, `Hand.winner`.
- Produces:
  - `struct OpeningTiming: Sendable { var pick: Duration = .seconds(5); var choose: Duration = .seconds(5); var reveal: Duration = .milliseconds(1200); var tie: Duration = .milliseconds(900); var computerThinking: ClosedRange<Double> = 0.5...1.0; var timeoutsEnabled = true; static let standard }`와 `static func fromLaunchArguments(_ arguments: [String]) -> OpeningTiming` — `-openingNoTimeout`이면 `timeoutsEnabled = false`, `-instantComputer`면 `computerThinking = 0...0`.
  - `@MainActor @Observable final class OpeningSession`:
    - `enum Mode { case passAndPlay; case computer(seat: Int, forcedHand: Hand?, forcedChoice: Bool?) }` — 온라인은 작업 7에서 `case online(localSeat: Int, transport: any TurnTransport)`를 더한다.
    - `enum Phase: Equatable { case picking(round: Int); case handoff(nextSeat: Int); case revealed(round: Int, hands: [Hand], winner: Int?); case choosing(winner: Int); case decided(Opening) }`
    - `init(seatNames: [String], mode: Mode, timing: OpeningTiming = .standard)`, `private(set) var phase`, `private(set) var thrown: [Bool]`(손은 공개하지 않는다), `var pickingSeat: Int?`(지금 이 기기에서 손을 낼 좌석), `var choosingHere: Bool`(이긴 사람이 이 기기에서 고르는가), `private(set) var countdown: Countdown?`(`struct Countdown: Equatable { let deadline: ContinuousClock.Instant; let total: Duration }`), `var onDecided: (@MainActor (Opening) -> Void)?`, `func start()`, `func pick(_ hand: Hand)`, `func acknowledgeHandoff()`, `func choose(first: Bool)`, `func stop()`.
  - 흐름: 같은 기기는 좌석 0이 내고 → `handoff(nextSeat: 1)` → `acknowledgeHandoff()` 뒤 좌석 1이 낸다. 컴퓨터는 사람이 낸 뒤 `computerThinking`만큼 쉬고 낸다(`forcedHand`가 있으면 그 손). 둘 다 내면 `revealed`를 `reveal`(비기면 `tie`)만큼 보이고, 비기면 `picking(round: +1)`로, 아니면 `choosing(winner)`로 간다. 컴퓨터가 이기면 생각한 뒤 `forcedChoice ?? 무작위`로 고른다. 고르면 `decided(Opening(firstSeat: first ? winner : 1 - winner, seed: 무작위))`가 되고 `onDecided`를 한 번 부른다.
  - 시간: `timeoutsEnabled`일 때 손 고르기(넘겨 주기를 확인한 뒤부터)와 고르기에 `countdown`을 두고, 다 되면 무작위 손이나 "먼저"를 넣는다.
- [ ] **Step 1: 실패하는 테스트를 쓴다(시간은 10–50ms로 줄인 `OpeningTiming`).** 같은 기기에서 넘겨 주기를 거쳐 바위·가위면 좌석 0이 `choosing`이 되고 "나중에"면 `decided.firstSeat == 1`. 비기면 `picking(round: 2)`로 돌아가고 `thrown`이 다시 `[false, false]`. 손 시간이 지나면 그 좌석 `thrown`이 참이 되고 판정까지 간다. 고르기 시간이 지나면 `firstSeat == winner`. 컴퓨터가 `forcedHand: .scissors`면 사람이 바위를 낸 판에서 사람이 이긴다. 컴퓨터가 이기고 `forcedChoice: false`면 `firstSeat`이 사람 좌석이다. `stop()` 뒤에는 컴퓨터도 시계도 아무것도 하지 않는다. `onDecided`는 한 번만 불린다. 넘겨 주기 중에는 `pickingSeat == nil`이다.
- [ ] **Step 2: 실패를 확인한다.** Run: `xcodebuild … -only-testing:YachtDiceTests/OpeningSessionTests test`
- [ ] **Step 3: 구현한다.** 시계와 컴퓨터는 `Task`로 돌리고 `stop()`과 단계 변화마다 취소한다.
- [ ] **Step 4: 통과를 확인한다.**
- [ ] **Step 5: 커밋한다.** `feat(p15): 같은 기기와 컴퓨터의 가위바위보 진행을 만든다`

### Task 4: 판 세션 잇기 — 여는 수 전에는 아무도 두지 않는다

**Files:**
- Modify: `App/Game/OnlineMatch.swift`, `App/Game/GameSession.swift`, `App/Game/Participant.swift`(`MatchRecord.init(mode:)`), `App/AppContainer.swift`, `App/YachtDiceApp.swift`(활쏘기 "한 판 더"는 그대로 새 판), `App/Games/Omok/OmokMenu.swift`(기본 이름 "나"·"상대")
- Test: `Tests/YachtDiceTests/OnlineMatchComputerTests.swift`, `OnlineMatchTests.swift`, `GameSessionTests.swift`, `AppContainerTests.swift`, `MatchStoreTests.swift`

**Interfaces:**
- Consumes: 작업 1–3.
- Produces:
  - `OnlineMatch`: `private(set) var opening: OpeningSession?`(로그가 `needsOpening`이면 만든다), `var currentSeat: Int?`(`needsOpening`이면 nil, 아니면 `G.currentSeat(state)`), `isLocalTurn`과 컴퓨터 예약은 여는 수 전에는 거짓·대기. 여는 수가 정해지면 `log.open`, 반응 차례 갱신, 저장 알림(`onLogChanged`), `opening = nil`, 컴퓨터 예약 순으로 한다. 초기화에 `openingTiming: OpeningTiming`과 컴퓨터 대전용 `forcedHand`·`forcedChoice`를 받는다.
  - `GameSession`: 같은 모양의 `opening`과 `currentSeat`. 정해지면 `record.log.open`, `visibleState = record.log.state`, `onLogChanged(record)`, `scheduleTurnOwner(announceHandoff: false)`. `startNewGame()`은 2인 이상이면 `MatchLog.awaitingOpening`으로 새 판을 열어 가위바위보를 다시 한다.
  - `MatchRecord.init(mode:)`는 2인 이상이면 `MatchLog.awaitingOpening(playerCount:)`.
  - `AppContainer`: 모든 새 2인 판(`start*Local`, `start*Bot`, `startGame(mode:)`, 활쏘기 둘)을 `MoveLog<G>.awaitingOpening()`으로 연다. `launchArchery`의 `seed != nil` 검사는 `needsOpening || seed != nil`로 바꾼다. 실행 인자 `-openingComputerHand <rock|paper|scissors>`와 `-openingComputerChoice <first|second>`를 읽어 컴퓨터 대전에 넘기고(UI 테스트용), `OpeningTiming.fromLaunchArguments`를 쓴다.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** 컴퓨터 대전 오목에서 여는 수 전에는 `isLocalTurn == false`, `currentSeat == nil`, 2초 기다려도 컴퓨터가 두지 않는다. 컴퓨터가 이기고 "나중에"를 고르면 사람(좌석 0)이 먼저 둔다. 컴퓨터가 이기고 "먼저"를 고르면 컴퓨터가 먼저 둔다. 같은 기기 알까기에서 `firstSeat 1`이면 좌석 1이 먼저 놓는다. 여는 수 전에 저장된 기록을 다시 열면 `opening`이 처음부터 다시 생긴다. 정해진 뒤 저장한 기록을 다시 열면 `opening == nil`이고 같은 선공이다. 오목 규칙 2 저장 기록과 요트 3인 이전 기록은 `opening == nil`로 열려 좌석 0이 둔다. 요트 `startNewGame()`은 새 `opening`을 만든다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** 앱 단위 테스트 전체.
- [ ] **Step 5: 커밋한다.** `feat(p15): 가위바위보가 끝나야 판이 시작된다`

### Task 5: 가위바위보 카드와 말풍선 — 오목 화면

**Files:**
- Create: `App/Views/Opening/OpeningOverlay.swift`, `App/Views/Opening/OpeningBubble.swift`, `App/Views/Opening/TimerRing.swift`
- Modify: `App/Games/Omok/OmokScreen.swift`, `App/Games/Omok/OmokBoardView.swift`
- Test: `Tests/YachtDiceUITests/OpeningUITests.swift`(새로), `OmokUITests.swift`, `AccessibilityUITests.swift`

**Interfaces:**
- Consumes: 작업 3·4의 `OpeningSession`, `OnlineMatch.opening`·`currentSeat`.
- Produces:
  - `struct OpeningOverlay: View { let session: OpeningSession; let seatNames: [String]; let firstLabels: (first: String, second: String)? }` — 판 위를 `feltShade` 40%로 덮고 가운데 작은 카드 하나에서 고르기(세 칸 `opening.hand.rock|paper|scissors`, 접근성 라벨 "바위"·"보"·"가위"), 펼침 배지(`opening.result`), 고르기(`opening.first`, `opening.second`), 진 쪽의 "상대가 고르는 중"(`opening.waiting`)을 보인다. 같은 기기의 넘겨 주기는 이 오버레이 안에서 `HandoffOverlay`를 쓴다. `firstLabels`는 오목만 `("흑돌", "백돌")`이다.
  - `extension View { func openingBubble(_ session: OpeningSession?, seat: Int) -> some View }` — 명패 오른쪽 아래에 말풍선을 단다. 아직 안 냈으면 물음표가 흔들리고(동작 줄이기면 멈춤), 펼침과 고르기 동안은 그 좌석의 손, 정해지면 사라진다. 접근성 식별자 `opening.bubble.<seat>`, 펼치기 전에는 손 이름을 접근성 트리에 넣지 않는다.
  - `struct TimerRing: View { let countdown: OpeningSession.Countdown? }` — 글자 없는 고리. P15b가 차례 시계에도 쓴다.
  - 오목 화면: 명패 둘에 `openingBubble`, 판 위에 `OpeningOverlay`, 여는 수 전에는 차례 배너·명패 강조를 띄우지 않고(`match.currentSeat` 기준), 정해진 순간 선공에게 지금의 "내 차례"·"<이름> 차례" 배너를 보인다. 명패의 돌 색은 `state.stone(forSeat:)`.
  - VoiceOver: 펼친 순간 "<이름> 바위, <이름> 가위, 이겼다!"처럼 한 번, 선공이 정해진 순간 "<이름> 먼저"를 한 번 알린다(`AccessibilityNotification.Announcement`). 고리는 접근성 값으로 남은 초를 주되 매초 읽지 않는다.
- [ ] **Step 1: 실패하는 UI 테스트를 쓴다.** 실행 인자 `-resetMatch -noPush -noGameCenter -instantComputer -openingNoTimeout -openingComputerHand scissors`로 컴퓨터 쉬움 오목을 열면 `opening.hand.rock`이 보이고, 누르면 `opening.bubble.1`이 "가위"로 바뀌며 `opening.result`가 "이겼다!", `opening.first`를 누르면 카드가 사라지고 판을 둘 수 있다. `-openingComputerHand rock -openingComputerChoice first`(비김 → 다시) 흐름과, 같은 기기 오목에서 넘겨 주기 동안 접근성 트리에 "바위"·"보"·"가위" 손 라벨이 없음을 확인한다. 기존 `OmokUITests`는 가위바위보를 거쳐 통과하도록 고친다. 가장 큰 글자(`-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`)에서 카드의 버튼이 화면 안에 있고 명패와 겹치지 않는다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.** 색은 `Theme.accented(for: .omok)`의 강조색, 카드는 `paperCard`, 버튼은 `brassButton`, 손 칸은 시안 C처럼 둥근 타일이다.
- [ ] **Step 4: 통과를 확인한다.** UI 테스트 전체와 단위 테스트 전체. 고르기·펼치기·고르기 화면과 가장 큰 글자 화면을 `.superpowers/p15-screens/omok-*.png`로 남긴다.
- [ ] **Step 5: 커밋한다.** `feat(p15): 오목 화면에 가위바위보 카드와 말풍선을 붙인다`

### Task 6: 나머지 네 화면 — 컵퐁, 알까기, 활쏘기, 요트

**Files:**
- Modify: `App/Games/CupPong/CupPongScreen.swift`, `App/Games/Alkkagi/AlkkagiScreen.swift`, `App/Games/Archery/ArcheryScreen.swift`, `App/Views/GameScreen.swift`, `App/Views/PlayerStrip.swift`
- Test: `Tests/YachtDiceUITests/CupPongUITests.swift`, `AlkkagiUITests.swift`, `ArcheryUITests.swift`, `FullGameUITests.swift`, `MenuUITests.swift`, `OpeningUITests.swift`

**Interfaces:**
- Consumes: 작업 5의 `OpeningOverlay`, `openingBubble`, `TimerRing`.
- Produces: 네 화면 모두 명패(요트는 `PlayerStrip`의 선수 칸)의 `reactionBadge` 옆에 `openingBubble`을 달고, 판 위에 `OpeningOverlay`를 얹으며, 여는 수 전에는 차례 배너·강조·입력·첫 발 안내(활쏘기 "당겨서 쏘기")를 띄우지 않는다. 요트의 넘겨 주기 오버레이와 가위바위보의 넘겨 주기가 겹치지 않게 여는 수 동안에는 요트 판의 넘겨 주기를 띄우지 않는다.
- [ ] **Step 1: 실패하는 UI 테스트를 쓴다.** 네 게임 각각 컴퓨터 대전에서 가위바위보를 거쳐 첫 수가 들어가는 흐름, 활쏘기 "한 판 더"와 요트 "새 게임"이 가위바위보를 다시 여는 흐름, 컴퓨터가 이기고 `first`를 고른 활쏘기에서 컴퓨터가 1R 첫 발을 쏘는 흐름. 기존 UI 테스트는 가위바위보를 거쳐 통과하게 고친다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** UI·단위 테스트 전체. 네 게임의 고르기·펼치기·고르기 화면과 요트의 가장 큰 글자 화면을 `.superpowers/p15-screens/<게임>-*.png`로 남긴다.
- [ ] **Step 5: 커밋한다.** `feat(p15): 컵퐁·알까기·활쏘기·요트 화면에 가위바위보를 붙인다`

### Task 7: 온라인 — 서버가 손을 숨기고 판정한다

**Files:**
- Create: `supabase/migrations/20261028_rps_opening.sql`, `App/Online/OpeningStatus.swift`
- Modify: `App/Online/TurnTransport.swift`, `App/Online/SupabaseTurnTransport.swift`, `App/Online/MatchRow.swift`, `App/Online/SupabaseService.swift`, `App/Game/Opening/OpeningSession.swift`, `App/Game/OnlineMatch.swift`, `App/Game/GameSession.swift`, `App/AppContainer.swift`
- Test: `Tests/YachtDiceTests/OnlineOpeningTests.swift`(새로), `MatchRowTests.swift`, `TurnTransportTests.swift`, `SupabaseE2ETests.swift`(운영 E2E, 기본 건너뜀)

**Interfaces:**
- Consumes: 작업 1–6.
- Produces:
  - 마이그레이션(아래 SQL 요지를 그대로 따른다):
    - `matches.opening jsonb`(null이면 가위바위보를 쓰지 않는 이전 방). 새 방은 `{"round":1,"thrown":[false,false]}`로 만든다.
    - `match_rps(match_id uuid references matches on delete cascade, round int, seat smallint, hand smallint check (hand in (0,1,2)), thrown_at timestamptz default now(), primary key (match_id, round, seat))` — RLS를 켜고 정책을 두지 않으며 `anon`·`authenticated`의 모든 권한을 거둔다. 손은 이 표에만 있다.
    - `rps_throw(p_match uuid, p_hand smallint) returns jsonb`(security definer): 로그인·참가자·`status = 'playing'`·`opening` 있음·`winner`와 `firstSeat` 없음을 확인하고 행을 `for update`로 잠근 뒤 이번 판에 한 번만 넣는다(이미 냈으면 `already thrown`). 두 손이 다 들어오면 `last = {"round": r, "hands": [좌석0, 좌석1]}`를 적고, 같으면 `round = r + 1`·`thrown = [false,false]`·`winner = null`, 다르면 `winner`를 적는다. 하나만 들어왔으면 `thrown[내 좌석] = true`만 적는다. 새 `opening`을 돌려준다.
    - `rps_choose(p_match uuid, p_first boolean) returns jsonb`(security definer): 호출자가 `winner`일 때만, `firstSeat = p_first ? winner : 1 - winner`, `seed = floor(random() * 4294967296)::bigint`를 `opening`에 더하고, 같은 값으로 `log = jsonb_set(log, '{opening}', {"firstSeat":…,"seed":…})`, `turn_seat = firstSeat`.
    - `matches_guard_opening` 트리거(before insert or update): 삽입 때 `opening`은 null이거나 위 초기값이고 `log`에 `opening` 키가 없어야 한다. 갱신 때 `opening`이나 `log->'opening'`이 바뀌면 `current_setting('yacht.opening', true) = 'on'`일 때만 허용한다(두 RPC가 `set_config('yacht.opening', 'on', true)`로 켜고 끝나면 끈다). 메시지 `opening is fixed`.
    - `join_match`의 버전 계산을 모든 게임에 `coalesce((m.log ->> 'rulesVersion')::integer, 1)`로 바꾸고(요트도 로그 버전을 본다), `matches_guard_rules_version`에서 요트 예외를 지운다.
    - 함수 권한은 `authenticated`만 실행, 트리거 함수는 실행 권한을 거둔다. 끝에 `notify pgrst, 'reload schema';`.
  - `struct OpeningStatus: Codable, Equatable, Sendable { struct Reveal: Codable, Equatable, Sendable { let round: Int; let hands: [Int] }; var round: Int; var thrown: [Bool]; var last: Reveal?; var winner: Int?; var firstSeat: Int?; var seed: UInt32?; static let initial }` — `MatchRow.opening: OpeningStatus?`로 읽는다.
  - `TurnTransport`에 `func throwHand(_ hand: Hand) async throws -> OpeningStatus`, `func chooseFirst(_ first: Bool) async throws -> OpeningStatus`, `var openingStatus: AsyncStream<OpeningStatus> { get }`(기본 구현은 던지기·빈 스트림). `SupabaseTurnTransport`는 RPC 결과, 브로드캐스트 `UPDATE` 행, 폴링 `refresh()` 행의 `opening`을 바뀐 때만 흘린다. `InMemoryTurnTransport.pair()`는 두 쪽이 함께 쓰는 `InMemoryOpeningReferee`(위 SQL과 같은 판정, 테스트용 씨앗 주입)를 둔다.
  - `OpeningSession.Mode.online(localSeat: Int, transport: any TurnTransport)`: 내 손은 `throwHand`로 내고, 상태 스트림으로 `thrown`·펼침(`last`의 새 판)·`choosing`·`decided(Opening(firstSeat:seed:))`를 만든다. 5초 손 시계와 고르기 시계는 상대가 접속해 있을 때만 돈다(`var opponentPresent`를 `OnlineMatch`·`GameSession`이 넘긴다 — 서버 마감은 P15b). 다시 열면 서버 상태의 `thrown[내 좌석]`으로 낸 상태를 되살린다.
  - `OnlineMatch`·`GameSession`은 온라인이면 이 모드로 `opening`을 만들고, 상대 로그 재생에서 내 로그가 `needsOpening`인데 상대 로그에 `opening`이 있으면 그것으로 연다. 같은 여는 수가 두 길로 오면 한 번만 열고, 다르면 열지 않고 `lastTransportError`를 남긴다.
  - `SupabaseService.createRoom`은 새 방에 `opening` 초기값을 넣고, `initialLog(for:)`는 모든 게임에 여는 수를 기다리는 로그를 준다(요트 `MatchLog.awaitingOpening(playerCount: 2)`, 활쏘기도 빈 로그). `JoinRoomParameters`의 요트 버전은 `MatchLog.rulesVersion`(2).
- [ ] **Step 1: 실패하는 테스트를 쓴다.** `OnlineOpeningTests`(`InMemoryTurnTransport.pair()`): 두 `OnlineMatch<Omok>`가 바위·가위를 내면 둘 다 같은 `Opening`을 얻고 이긴 쪽만 고를 수 있으며 같은 좌석이 먼저 둔다. 한쪽만 냈을 때 상대 쪽 상태에 손이 없다(`last == nil`, `thrown`만 참). 같은 판에 두 번 내면 오류. 비기면 둘 다 2판으로 간다. 진 쪽이 `chooseFirst`를 부르면 오류. 손을 낸 쪽을 새 세션으로 다시 열면(같은 심판) `pickingSeat == nil`이다. 여는 수가 상태 스트림과 재생으로 함께 와도 한 번만 열린다. 요트 `GameSession` 두 개도 같은 흐름으로 같은 `firstPlayer`를 얻는다. `MatchRowTests`는 `opening`을 읽는다. `SupabaseE2ETests`에 두 익명 계정으로 오목 방을 만들어 `rps_throw` 두 번·`rps_choose`로 `log.opening`과 `turn_seat`이 맞는지, 한쪽만 냈을 때 상대가 `match_rps`를 읽지 못하는지, 클라이언트가 `opening`이나 `log.opening`을 직접 바꾸면 `opening is fixed`인지, 요트 규칙 1 참가가 거부되는지를 더한다(`YACHT_SUPABASE_E2E=1`일 때만).
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.** 마이그레이션은 파일로만 만들고 운영에 적용하지 않는다.
- [ ] **Step 4: 통과를 확인한다.** 단위·UI·패키지 테스트 전체(E2E는 건너뜀).
- [ ] **Step 5: 커밋한다.** `feat(p15): 온라인 가위바위보를 서버가 숨기고 판정한다`

### Task 8: 요트를 2인 대전과 혼자 연습으로 정리한다

**Files:**
- Modify: `App/Views/MenuScreen.swift`, `App/Game/Participant.swift`(`GameMode.title`)
- Test: `Tests/YachtDiceTests/MatchStoreTests.swift`, `AppContainerTests.swift`, `Tests/YachtDiceUITests/MenuUITests.swift`, `FullGameUITests.swift`

**Interfaces:**
- Produces: 요트 메뉴의 "로컬 2~4인"을 다른 게임과 같은 "로컬 2인"(부제 "한 기기에서 번갈아 굴린다")으로 바꾸고 인원 고르기(`menu.local.count.*`)를 지워 이름 두 칸만 받는다. 업데이트 전에 저장된 3–4인 판은 "이어하기"로 열려 끝까지 둔다. `GameMode.title`의 같은 기기 표기는 인원과 무관하게 "로컬 대전"으로 둔다.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** 메뉴에 `menu.local.count.3`이 없고 이름 칸이 둘이다. `rulesVersion` 없는 3인 요트 저장 기록이 `load()`로 읽히고 열려 가위바위보 없이 좌석 0이 굴린다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** 단위·UI·패키지 테스트 전체. 결과를 `.superpowers/p15-screens/verification.md`에 남긴다(테스트 수, 캡처 목록, `판단:` 요약).
- [ ] **Step 5: 커밋한다.** `feat(p15): 요트를 2인 대전과 혼자 연습으로 정리한다`

끝나면 Codex는 `P15A DONE: <커밋 범위> — <테스트 결과>`를 출력하고, 운영 반영이 필요하므로 `P15A NEEDS CLAUDE`를 덧붙인다.

### Task 9 (Claude만): 운영 반영과 운영 E2E

- [ ] **Step 1:** 사용자 승인을 받아 `supabase/migrations/20261028_rps_opening.sql`을 운영에 적용한다(`supabase db query --linked`). 적용 전후로 `matches_game_check`, `join_match` 정의, 새 트리거·함수·표를 읽어 확인한다.
- [ ] **Step 2:** `TEST_RUNNER_YACHT_SUPABASE_E2E=1`로 `SupabaseE2ETests`를 돌려 규칙 버전 호환과 가위바위보 테스트가 통과하는지 본다.
