# P20a 섯다 컴퓨터 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 섯다를 기기 안에서 컴퓨터 1–3명(쉬움·보통·어려움)과 끝까지 두고, 혼자 남으면 단계별 고정 보상을 받는다.

**Architecture:** 규칙은 `Packages/GameCore`의 `Seotda`(값 상태·수·사건)이고 좌석 수가 2–4로 바뀌므로 `Game` 규약을 따르지 않는 독립 엔진이며, 섞기는 상태 안의 씨앗 난수로 해서 같은 씨앗·같은 수열이면 늘 같은 판이 된다(20b 서버가 같은 엔진의 기준 수열로 맞춘다). 컴퓨터는 `Packages/GameBots`의 `SeotdaBot`이고 자기 패와 공개 정보만 본다. 앱은 섯다 전용 기기 안 판 세션 `SeotdaLocalMatch`가 사람 좌석 0과 컴퓨터 좌석을 돌리고 판을 파일로 저장하며, `SeotdaSession`이 엔진 상태를 `SeotdaTableModel`로 옮겨 Codex의 판 화면에 넘긴다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, XcodeGen, Supabase Postgres(plpgsql) 마이그레이션 하나.

**Spec:** `docs/superpowers/specs/2026-11-05-p20-seotda-design.md`

## Global Constraints

- 패는 1–10월 20장(`HwatuCard`의 `01-gwang`·`01-hongdan`·`02-yeol`·`02-hongdan`·`03-gwang`·`03-hongdan`·`04-yeol`·`04-chodan`·`05-yeol`·`05-chodan`·`06-yeol`·`06-cheongdan`·`07-yeol`·`07-chodan`·`08-gwang`·`08-pi-1`·`09-yeol`·`09-cheongdan`·`10-yeol`·`10-cheongdan`)이다.
- 족보 사다리는 28단계: 1 3·8광땡, 2 1·8광땡·1·3광땡, 3 장땡, 4–12 9땡…1땡(n땡은 13−n), 13 알리(1·2), 14 독사(1·4), 15 구삥(1·9), 16 장삥(1·10), 17 장사(4·10), 18 세륙(4·6), 19 갑오(9끗), 20–27 8끗…1끗(n끗은 28−n), 28 망통. 단계 숫자가 작을수록 높다.
- 특수패: 암행어사 = `04-yeol`+`07-yeol`(밑은 1끗), 땡잡이 = `03-gwang`+`07-yeol`(밑은 망통), 멍텅구리구사 = `04-yeol`+`09-yeol`(밑은 3끗), 구사 = 그 밖의 4월+9월(밑은 3끗).
- 돈 단위는 1만 원(`Seotda.unit = 10_000`)이고 모든 베팅 금액은 이 단위로 올림한다. 컴퓨터 대전은 앤티 1만 원, 모두 판 칩 20만 원으로 시작한다.
- 단추는 다이·체크·콜·따당·하프 다섯이다. 따당 목표는 이번 바퀴 최고 누적의 두 배(아무도 안 걸었으면 앤티의 두 배), 하프는 콜 + 올림((판돈 + 콜) / 2), 한 바퀴에 한 사람은 한 번만 올린다, 한 판에 한 사람이 낼 수 있는 돈(앤티 포함)은 그 판 시작 때 앉은 사람 가운데 가장 적은 판 칩까지다.
- `Seotda.id = "seotda"`, `rulesVersion = 1`. 컴퓨터 보상은 쉬움 5,000·보통 15,000·어려움 25,000원(하루 50만 원 상한 그대로), 섯다 최소 진행 시간은 60초다.
- 화면 글자는 이름·돈·초·족보 이름·단추 이름만(사용자 의견). 화면·연출·소리는 Codex 지시문으로 넘기고 Claude는 모형·엔진·연결만 만든다.
- 온라인 섯다(20b)는 이 계획에 없다. 섯다 메뉴에 온라인 카드를 두지 않고, 방 만들기 게임 목록과 서버 `matches`·`rooms`의 게임 목록에도 넣지 않는다.

## Review Focus

1. 판 한도에 닿은 사람이 있는 바퀴에서 따당·하프가 한도로 잘리고 바퀴가 반드시 끝난다(무한 바퀴 없음) — Task 3의 `한도에_닿은_사람이_있어도_바퀴가_끝난다`.
2. 재경기에서 앤티 없이 판돈이 이월되고 누적 베팅과 한도가 이어지며, 재경기가 연달아 나도 판 칩 합이 보존된다 — Task 3의 `재경기가_이어져도_칩_합이_같다`.
3. 둘째 바퀴의 선이 다이했을 때 시작 좌석과 반시계 방향의 순서, 두 사람 판에서 한 사람이 다이하면 공개 없이 끝남 — Task 3의 `선이_죽으면_다음_살아있는_사람부터`.
4. 앱을 껐다 켠 뒤 판을 이어 하면 같은 상태·같은 칩이고, 이긴 경기의 보상 청구는 한 번뿐이다 — Task 7의 `이어하기는_같은_상태이고_보상은_한번`.
5. 마지막 컴퓨터가 일어나는 판의 정산 뒤 이김 판정과 보상, 사람이 판 칩 부족으로 일어나면 짐이고 남은 컴퓨터끼리 계속 치지 않음 — Task 7의 `사람이_일어나면_경기가_끝난다`.

---

### Task 1: 족보 판정 `SeotdaHand`

**Files:** Create `Packages/GameCore/Sources/GameCore/SeotdaHand.swift`, Test `Packages/GameCore/Tests/GameCoreTests/SeotdaHandTests.swift`

**Interfaces:**
- Consumes: `HwatuCard`(month·kind).
- Produces: `public enum Seotda { public static let deck: [HwatuCard] /* 위 20장, 월 순 */ }`, `public struct SeotdaHand: Codable, Equatable, Sendable { public let cards: [HwatuCard]; public let step: Int /* 1...28, 특수패는 밑 족보의 단계 */; public let name: String /* "38광땡"·"장땡"·"9땡"·"알리"·"갑오"·"7끗"·"망통"·"암행어사"·"땡잡이"·"구사"·"멍텅구리구사" */; public let special: SeotdaSpecial? }`, `public enum SeotdaSpecial: String, Codable, Sendable { case amhaengeosa, ttaengjabi, gusa, meongteongguriGusa }`, `SeotdaHand.evaluate(_ a: HwatuCard, _ b: HwatuCard) -> SeotdaHand`(순서 무관), `SeotdaHand.ladder: [(step: Int, name: String)]`(28단계 대표 이름, 안내가 쓴다).

- [ ] **시험 쓰기:** `광땡_땡_이름패_끗의_단계`(38광땡 1, 18·13광땡 2, `01-hongdan`+`03-gwang`은 4끗 24, 10땡 3·9땡 4·1땡 12, 알리 13·독사 14·구삥 15·장삥 16·장사 17·세륙 18, `02`+`07` 갑오 19, `05`+`03` 8끗 20, `05-yeol`+`05-chodan` 5땡 8, `02`+`08` 망통 28), `특수패는_이름과_밑_단계`(암행어사 step 27, 땡잡이 28, 구사 25, 멍텅구리구사 25, `04-chodan`+`09-yeol`은 구사), `스무장의_모든_두장_조합`(190조합이 모두 1...28, 순서를 바꿔도 같음, 광땡은 광 두 장일 때만). 실행해 실패를 본다.
- [ ] **구현:** 광땡 → 같은 월 땡 → 이름패 → 끗(두 월 합의 끝자리) 순으로 판정하고, 특수패 넷은 위 카드 조합으로 표시만 더한다.
- [ ] **통과:** `swift test --package-path Packages/GameCore --filter SeotdaHand` 통과. 커밋 `feat(seotda): 섯다 족보 28단계와 특수패를 판정한다`.

### Task 2: 공개 판정 `SeotdaShowdown`

**Files:** Create `Packages/GameCore/Sources/GameCore/SeotdaShowdown.swift`, Test `SeotdaShowdownTests.swift`

**Interfaces:**
- Consumes: `SeotdaHand`.
- Produces: `public enum SeotdaShowdown: Codable, Equatable, Sendable { case win(seat: Int, caught: SeotdaSpecial?); case rematch(seats: [Int], reason: SeotdaRematchReason) }`, `public enum SeotdaRematchReason: String, Codable, Sendable { case gusa, tie }`, `SeotdaShowdown.resolve(_ hands: [Int: SeotdaHand]) -> SeotdaShowdown`(키는 좌석, 둘 이상).
- 판정 순서(빌더가 정할 수 없는 것): (1) 모두의 `step`(특수패는 밑 단계) 가운데 가장 작은 값 best를 찾는다. (2) best == 2이고 암행어사가 있으면 그 좌석이 이긴다(`caught: .amhaengeosa`). (3) 4 ≤ best ≤ 12이고 땡잡이가 있으면 그 좌석이 이긴다(`caught: .ttaengjabi`). (4) 구사를 든 좌석마다 나머지 좌석의 최소 step이 13 이상이면, 멍텅구리구사를 든 좌석마다 나머지의 최소 step이 4 이상이면 재경기(`seats`는 공개한 모든 좌석, 오름차순). (5) 아니면 최소 step 좌석이 이기고, 둘 이상이면 재경기(`.tie`, `seats`는 공개한 모든 좌석).

- [ ] **시험 쓰기:** `보통_족보는_단계가_작은_쪽`, `암행어사는_18_13광땡만_잡는다`(38광땡 앞에서는 1끗으로 짐, 18광땡·장땡·암행어사 셋이면 암행어사), `땡잡이는_1에서_9땡만`(장땡 앞에서는 망통), `구사는_알리_이하에서_재경기`(상대 알리 → 재경기, 상대 1땡 → 구사 3끗으로 비교), `멍텅구리구사는_9땡_이하에서_재경기`(상대 9땡 → 재경기, 장땡 → 짐), `같은_단계는_재경기`(7끗 둘), `세_사람_동점_아닌_둘_동점`(가장 높은 둘이 같으면 재경기). 실패를 본다.
- [ ] **구현 → 통과 → 커밋** `feat(seotda): 공개 판정 순서와 재경기를 정한다`.

### Task 3: 판 진행 `Seotda`

**Files:** Create `Packages/GameCore/Sources/GameCore/Seotda.swift`(상태·수·사건·시작), `Packages/GameCore/Sources/GameCore/SeotdaBetting.swift`(금액·합법 수·바퀴 끝·적용), Test `SeotdaBettingTests.swift`, `SeotdaFlowTests.swift`

**Interfaces:**
- Consumes: `SeotdaHand`, `SeotdaShowdown`.
- Produces:
  - `Seotda.State: Codable, Equatable, Sendable` 필드: `players: Int`, `ante: Int`, `chips: [Int]`(이번 판에 낸 돈을 뺀 판 칩), `seated: [Bool]`, `dealer: Int`, `clockwise: Bool`, `alive: [Bool]`, `hands: [[HwatuCard]]`, `deck: [HwatuCard]`(앞에서 나눈다), `pot: Int`, `bets: [Int]`(이번 판 누적, 재경기 포함), `roundBets: [Int]`, `raised: [Bool]`, `acted: [Bool]`, `cap: Int`, `round: Int`(1·2), `turn: Int?`, `handNumber: Int`, `rematch: SeotdaRematchReason?`, `rng: UInt64`, `events: [Seotda.Event]`(마지막 수가 낳은 사건만, 수마다 비운다).
  - `Seotda.Move: String, Codable, CaseIterable` = `die, check, call, ttadang, half`.
  - `Seotda.Event: Codable, Equatable, Sendable` = `.ante(seats: [Int], amount: Int)`, `.dealt(seat: Int)`(장수만, 패는 손에), `.bet(seat: Int, move: Move, amount: Int)`, `.secondRound`, `.showdown(hands: [Int: [HwatuCard]], result: SeotdaShowdown)`, `.uncontested(seat: Int)`, `.rematch(seats: [Int], reason: SeotdaRematchReason)`, `.won(seat: Int, pot: Int)`, `.stoodUp(seat: Int)`, `.matchOver(winner: Int)`.
  - `Seotda.start(chips: [Int], ante: Int, dealer: Int, clockwise: Bool, seed: UInt64) -> State`(앤티를 걷고 첫 장을 나누고 첫 바퀴), `Seotda.start(chips:ante:dealer:clockwise:deck:)`(시험·20b용 고정 더미, 재경기·다음 판은 `rng`로 섞는다), `Seotda.legalMoves(_ s: State) -> [Move]`, `Seotda.amount(_ m: Move, in s: State) -> Int`(그 수로 지금 더 낼 돈, 단추에 쓴다), `Seotda.apply(_ m: Move, to s: State) -> State`(합법이 아니면 그대로 돌려준다), `Seotda.currentSeat(_ s: State) -> Int?`, `Seotda.winner(_ s: State) -> Int?`(앉은 사람이 하나면 그 좌석).
- 흐름(빌더가 정할 수 없는 것): 판 시작 때 판 칩이 앤티보다 적은 좌석은 `.stoodUp`으로 일어나고, 앉은 사람이 하나면 `.matchOver`. `cap`은 판 시작 때 앉은 사람의 판 칩 최솟값이다. 앤티를 걷어 `pot`·`bets`에 넣고 선부터 방향대로 한 장씩 나눠 첫 바퀴를 연다. 바퀴의 첫 차례는 선(죽었으면 방향대로 다음 살아 있는 사람)이다. 올리면 다른 살아 있는 사람의 `acted`를 거짓으로 되돌린다. 살아 있는 모두가 `acted`이고 각자 `roundBets`가 최고 누적과 같거나 `bets`가 `cap`이면 바퀴가 끝난다. 살아 있는 사람이 하나가 되면 바로 `.uncontested`·`.won`. 첫 바퀴 끝에 살아 있는 사람에게 둘째 장을 선부터 나누고 둘째 바퀴, 둘째 바퀴 끝에 공개·판정한다. 재경기는 `pot`·`bets`를 그대로 두고 공개한 좌석만 살려 20장을 `rng`로 새로 섞어 첫 장부터 다시 친다(앤티 없음, 같은 선). 이기면 `chips[winner] += pot` 뒤 다음 판을 저절로 시작하고 선은 이긴 사람이다. 금액은 `min(올림 금액, cap − bets[seat])`이고 체크는 콜 금액이 0일 때만, 콜은 콜 금액이 0보다 클 때만, 따당·하프는 아직 올리지 않았고 그 금액이 콜 금액보다 클 때만 합법이다. 다이는 늘 합법이다.

- [ ] **`SeotdaBettingTests` 쓰기:** `단추_금액은_만원_올림`(판돈 4만·최고 1만·내 0일 때 콜 1만·따당 2만·하프 1만 + 올림(5만/2)=4만), `아무도_안_걸었을_때_체크와_따당은_앤티_두배`, `한_바퀴에_한_번만_올린다`, `한도에_닿은_사람이_있어도_바퀴가_끝난다`(칩 20만·5만·20만 세 사람, 한도 5만, 따당·하프가 한도로 잘리고 모두 콜하면 둘째 장), `올린_뒤_다른_사람은_다시_고른다`. 실패를 본다 → 구현 → 통과.
- [ ] **`SeotdaFlowTests` 쓰기(고정 더미):** `앤티와_첫_장`, `둘째_장은_살아있는_사람만`, `선이_죽으면_다음_살아있는_사람부터`(반시계 포함), `둘이서_한_명이_죽으면_공개_없이_이긴다`(사건에 `.showdown` 없음), `공개와_판돈_이동과_다음_판_선`, `구사_재경기는_앤티_없이_판돈_이월`, `재경기가_이어져도_칩_합이_같다`, `칩이_앤티보다_적으면_일어나고_혼자_남으면_경기_끝`, `같은_씨앗이면_같은_판`, 무작위 씨앗 500판의 모든 수 뒤 `chips` 합 + `pot` = 처음 합과 손·더미 패 중복 없음. 실패 → 구현 → 통과. 커밋 `feat(seotda): 앤티·두 바퀴 베팅·공개·재경기·정산으로 판을 돌린다`.

### Task 4: 컴퓨터 `SeotdaBot`

**Files:** Create `Packages/GameBots/Sources/GameBots/SeotdaBot.swift`, Test `Packages/GameBots/Tests/GameBotsTests/SeotdaBotTests.swift`

**Interfaces:** Produces `public enum SeotdaBot { public static func move(for state: Seotda.State, level: BotLevel, using rng: inout some RandomNumberGenerator) -> Seotda.Move }`(좌석은 `Seotda.currentSeat`). 봇은 남의 `hands`와 `deck`을 읽지 않는다.

- [ ] **시험 쓰기:** `늘_합법_수`(세 단계, 무작위 상태 수천), `남의_패와_더미를_바꿔도_같은_수`, `네_명_삼백_경기가_끝난다`(단계 섞어 앉힘, 경기당 판 수 상한 2,000), `어려움이_쉬움을_이긴다`(둘이서 200경기, 칩 20만·앤티 1만, 어려움 승 ≥ 60%), `보통이_쉬움을_이긴다`(≥ 55%). 실패를 본다.
- [ ] **구현:** 자기 패의 이길 확률을 아직 보지 못한 패로 세어 추정하고(첫 바퀴는 한 장, 둘째 바퀴는 두 장, 살아 있는 사람 수만큼 상대를 가정), 쉬움은 확률에 무작위를 크게 섞어 거의 콜·체크, 보통은 확률 문턱으로 다이·콜·따당, 어려움은 판돈 대비 콜 금액과 상대의 올리기(올린 상대가 있으면 확률을 낮춘다)를 보고 가끔 허세를 섞는다. 특수패(구사의 재경기, 암행어사·땡잡이의 잡기)는 확률 계산에 넣는다.
- [ ] **통과 → 커밋** `feat(seotda): 섯다 컴퓨터 세 단계를 만든다`. 승률 문턱을 못 넘으면 전략을 고치고, 그래도 안 되면 Ruling으로 문턱과 까닭을 남긴다.

### Task 5: 서버 — 컴퓨터 보상에 섯다 더하기

**Files:** Create `supabase/migrations/20261109_seotda_bot.sql`, Test `Tools/SQLTests/test_seotda_bot.py`

- [ ] **시험 쓰기:** `start_bot_game('seotda','hard')`가 표를 주고, 60초 전 청구는 거절('too early'), 뒤에는 25,000원(쉬움 5,000·보통 15,000), 하루 상한 50만 그대로, 예전 게임·맞고 값 그대로. `PG_PORT=554xx Tools/SQLTests/run.sh test_seotda_bot.py`로 실패를 본다.
- [ ] **구현:** `bot_tickets` 게임 check에 `seotda`를 더하고 `claim_bot_reward`의 최소 시간 case에 섯다 60초, 어려움 금액 case에 섯다 25,000원을 넣는다(`20261105_matgo_bot.sql`의 함수 본문을 그대로 바꿔 쓴다). `matches`·`rooms`의 게임 목록은 20b에서 바꾼다.
- [ ] **통과 → 커밋** `feat(seotda): 컴퓨터 보상 표에 섯다를 더한다`.

### Task 6: 화면 모형·족보 안내 내용·Codex 지시문

**Files:** Create `App/Games/Seotda/SeotdaTableModel.swift`, `App/Games/Seotda/SeotdaTableModel+Fixtures.swift`, `App/Games/Seotda/SeotdaGuide.swift`, Test `Tests/YachtDiceTests/SeotdaGuideTests.swift`, Create `.superpowers/design-fix/CODEX-seotda-ui.md`

**Interfaces:**
- Consumes: `Seotda`, `SeotdaHand`, `SeotdaShowdown`.
- Produces:
  - `struct SeotdaTableModel: Equatable, Sendable { struct Seat { name: String; avatarStyle: Int; isComputer: Bool; chips: Int; bet: Int; cardCount: Int; isSeated: Bool; isAlive: Bool; isDealer: Bool; isTurn: Bool; revealed: [HwatuCard]?; hand: SeotdaHand? }; var seats: [Seat]; var mySeat: Int; var myCards: [HwatuCard]; var myHand: SeotdaHand?; var pot: Int; var ante: Int; var round: Int; var buttons: [Button]; var events: [Event]; var showdown: Showdown?; var result: Result?; var online: Online? /* 20a는 nil */ }`, `struct Button { move: Seotda.Move; amount: Int; isEnabled: Bool }`, `struct Showdown { hands: [Int: SeotdaHand]; outcome: SeotdaShowdown; pot: Int }`, `struct Result { won: Bool; reward: Int? }`, `enum Event`(엔진 사건을 좌석·금액과 함께 그대로 옮긴 것).
  - `enum SeotdaTableAction { case bet(Seotda.Move), leave, openGuide }`.
  - 고정 장면 `SeotdaFixtureScene`: 2·3·4인 첫 바퀴 내 차례, 둘째 바퀴 내 차례, 상대 차례, 공개 이김, 암행어사 잡기, 땡잡이 잡기, 구사 재경기, 동점 재경기, 혼자 남아 이김(공개 없음), 경기 이김(보상)·짐, 한도에 닿은 단추. UI 시험이 실행 인자 `-seotda-scene <이름>`으로 연다.
  - `SeotdaGuide.ladder: [Row]`(28단계: 단계·이름·예시 두 장, `SeotdaHand.ladder`와 `evaluate`에서 만든다), `SeotdaGuide.specials: [SpecialRow]`(넷: 이름·두 장·무엇을 잡는지/재경기 조건 한 줄), `SeotdaGuide.position(of hand: SeotdaHand) -> Int`.
- [ ] **`SeotdaGuideTests` 쓰기:** 사다리 28줄의 예시 두 장을 `evaluate`하면 그 줄의 단계와 이름이 나온다, 특수패 넷의 예시가 해당 special, 특수패 설명의 잡는 대상·재경기 조건이 Task 2의 `resolve` 결과와 맞는다(예: 설명에 쓴 상대 족보로 `resolve`를 돌려 잡기·재경기가 난다). 실패 → 구현 → 통과.
- [ ] **고정 장면:** 장면마다 엔진으로 만든 상태를 쓸 수 있으면 엔진으로, 아니면 값을 직접 채운다. 단위 시험 `SeotdaFixtureTests`가 장면마다 단추 금액과 좌석 수가 맞음을 본다.
- [ ] **Codex 지시문 쓰기**(`CODEX-seotda-ui.md`): 판 화면(`table-a.html` 배치, 2–4인, 내 패 눌러 펴기·끌어 펴기, 다섯 단추와 금액), 족보 안내 시트(`jokbo-a.html`, 판 위 "족보" 단추와 메뉴, 내 자리 표시), 공개 연출(설계 "공개 순간" 순서, 잡기·광땡·재경기 전용, 동작 줄이기), 사건 재생(맞고 `MatgoPlayback`처럼 사건 순서대로, 화면이 재생을 마치면 `didFinishPresenting`), 소리(`HwatuSounds` 이어 쓰기 + 설계의 섯다 소리 목록, `SeotdaSounds`), 섯다 메뉴(컴퓨터 수 1–3·단계, 이어 하기, 화투 출처), 허브 일곱째 칸, 결과 화면(이김·짐·보상), 식별자 목록, 시험(UI 시험·L·AX5·17e 캡처), 디자인 규칙(맞고 지시문과 같음). 워크트리 `p20a-seotda-ui`, 가지 `feat/p20a-seotda-ui`(이 가지의 Task 6 커밋에서 가른다). Codex를 띄우고 감시를 건다.
- [ ] **커밋** `feat(seotda): 판 화면 모형과 족보 안내 내용을 엔진에 묶는다`.

### Task 7: 기기 안 판 세션과 앱 연결

**Files:** Create `App/Games/Seotda/SeotdaSession.swift`(엔진 상태 → 모형, 동작 → 수), `App/Games/Seotda/SeotdaLocalMatch.swift`(판 돌리기·컴퓨터·저장·보상), `App/Games/Seotda/SeotdaSaveStore.swift`, Modify `App/Games/GameCatalog.swift`(`GameID.seotda`), `App/AppContainer.swift`(섯다 판 열기·이어 하기·보상), `App/YachtDiceApp.swift`(라우팅), `App/Design/Theme.swift`(`GameAccent` 섯다 색은 Codex가 정하고 자리만 둔다), 그 밖에 `GameID` switch가 있는 곳(`Room.swift` 정원·`FakeOnlineClock.swift` 등 — 섯다는 온라인·토너먼트에서 빠짐), Test `Tests/YachtDiceTests/SeotdaSessionTests.swift`, `SeotdaLocalMatchTests.swift`

**Interfaces:**
- Consumes: Task 3·4·6, `WalletStore`의 컴퓨터 보상 표(지금 `startBotGame`·`claimBotReward` 흐름), Codex의 `SeotdaTableView`·`SeotdaMenu`(합친 뒤).
- Produces: `SeotdaSession.model(from state: Seotda.State, mySeat: Int, names: [String], levels: [BotLevel?], result: SeotdaTableModel.Result?) -> SeotdaTableModel`; `@MainActor @Observable final class SeotdaLocalMatch { init(computers: [BotLevel], seed: UInt64, store: SeotdaSaveStore, rewards: SeotdaRewards); var state: Seotda.State; var model: SeotdaTableModel; func perform(_ action: SeotdaTableAction); func didFinishPresenting(); var onFinished: ((Bool) -> Void)? }`; `SeotdaSaveStore`는 `state`·컴퓨터 단계·씨앗·보상 표를 JSON 한 파일로 저장·불러오기·지우기; `protocol SeotdaRewards { func start(level: BotLevel) async; func claim() async }`(`WalletStore` 위의 얇은 어댑터).
- 경기의 끝(사용자 결정: 혼자 남으면 이김): 사람 좌석 0이 일어나면 짐, `Seotda.winner == 0`이면 이김(보상 청구), "나가기"는 짐. 이기거나 지면 저장을 지운다. 컴퓨터 단계는 좌석마다 받는다(대기실 판이 같은 엔진을 쓴다).
- [ ] **`SeotdaSessionTests` 쓰기:** 내 패만 앞면이고 남의 패는 장수만, 공개 사건 뒤에만 `revealed`가 차고 다이한 패는 끝까지 nil, 단추 다섯의 금액·켜짐이 `Seotda.amount`·`legalMoves`와 같음, 내 차례가 아니면 단추가 모두 꺼짐, 사건 옮기기, `bet(m)` → `m`. 실패 → 구현 → 통과.
- [ ] **`SeotdaLocalMatchTests` 쓰기:** `컴퓨터는_사람_차례까지_둔다`(화면 재생 알림 없이도 시간 제한 뒤 이어 간다), `이어하기는_같은_상태이고_보상은_한번`, `사람이_일어나면_경기가_끝난다`, `혼자_남으면_이기고_보상을_청구한다`, `나가기는_보상_없이_짐`. 실패 → 구현 → 통과.
- [ ] **앱 연결:** 허브 섯다 칸 → 메뉴 → 컴퓨터 수·단계 → 가위바위보(2인은 선·후, 3–4인은 선과 방향 — 지금 가위바위보 화면이 3–4인을 받지 못하면 컴퓨터 판은 무작위 선과 시계 방향으로 하고 Ruling으로 남긴다) → 판. 앱 재시작 뒤 이어 하기. `xcodegen generate` 뒤 단위 시험 전체 통과. 커밋 `feat(seotda): 기기 안 섯다 판을 돌리고 앱에 잇는다`.

### Task 8: 합치기·검토·출시 준비

- [ ] Codex 가지(`feat/p20a-seotda-ui`)를 합치고 `SeotdaLocalMatch`를 판 화면에 잇는다. 패키지(`GameCore`·`GameBots`)·SQL·단위·`SeotdaUITests`·`MatgoUITests`를 17 Pro와 17e에서 돌린다.
- [ ] 가지 전체 최종 검토(가장 좋은 모델) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 출시 전 사용자 확인: 운영 반영(20261109 적용), main 합치기, 빌드 올리기.
