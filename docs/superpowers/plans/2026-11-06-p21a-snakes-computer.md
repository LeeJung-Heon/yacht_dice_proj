# P21a 뱀주사위게임 컴퓨터 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 뱀주사위게임을 기기 안에서 컴퓨터 1–3명과 다섯 3D 맵 가운데 하나(또는 무작위)로 끝까지 하고, 처음 100칸에 정확히 닿으면 컴퓨터 수에 따른 고정 보상을 받는다.

**Architecture:** 규칙은 `Packages/GameCore`의 `Snakes`(맵 자료·값 상태·굴림·사건)이고 좌석 수가 2–4로 바뀌므로 `Game` 규약을 따르지 않는 독립 엔진이며, 두 눈은 상태 안의 씨앗 난수로 뽑거나 밖에서 넣을 수 있어 같은 씨앗·같은 눈 수열이면 늘 같은 판이 된다(21b 서버가 정한 눈을 같은 엔진으로 재생한다). 컴퓨터는 고를 것이 없으므로 봇 없이 판 세션이 대신 굴리고, 앱은 `SnakesLocalMatch`가 가위바위보·시작 팝업·사람 좌석 0과 컴퓨터 좌석·저장·보상을 돌리며 `SnakesSession`이 엔진 상태를 `SnakesTableModel`로 옮겨 Codex의 RealityKit 판 화면에 넘긴다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, RealityKit(Codex), XcodeGen, Supabase Postgres(plpgsql) 마이그레이션 하나.

**Spec:** `docs/superpowers/specs/2026-11-06-p21-snakes-design.md`(근거 시안: `.superpowers/design-drafts/snakes/themes-3d/`의 `README.md`·`data.js`·`scene.js`·`references.html`, `themes/`의 `README.md`·`sounds.js`·`dice.html`·`pieces.html`, 10-29 `snakes-flow-README.md`·`snakes-result-README.md`)

**가지:** 섯다 20b(`feat/p20b-seotda`)가 main에 합쳐진 뒤 main에서 `feat/p21a-snakes`를 가르고 워크트리는 `/Users/leejungheon/orca/workspaces/yacht_dice_proj/p21a-snakes`다. 20b의 `LocalGroupOpeningTransport`·`SeotdaLocalMatch`의 가위바위보 연결·`AppContainer`의 `openingHand`·`openingTiming`·`instantComputer`를 그대로 쓴다.

## Global Constraints

- `Snakes.id = "snakes"`, `Snakes.rulesVersion = 1`, `GameID.snakes`(rawValue `"snakes"`, 제목 "뱀주사위")다.
- 판은 10×10 100칸이고 1칸은 아래 왼쪽, 100칸은 위 왼쪽이며 줄마다 방향이 바뀐다. 모든 말은 1칸에서 함께 출발한다.
- 두 주사위의 합만큼 가고, 두 눈이 같으면 같은 사람이 상한 없이 한 번 더 굴린다. 100을 넘치면 100까지 간 뒤 남은 눈만큼 되돌아오고, 이동이 끝난 칸이 정확히 100이면 이기며 판이 끝난다(더블이어도 더 굴리지 않는다). 지나가며 밟은 100은 이김이 아니다.
- 이동이 끝난 칸(되돌아와 멈춘 칸 포함)이 길의 시작이면 끝으로 간다. 특수 규칙·파도로 옮겨진 칸과 길로 도착한 칸에는 길·특수 칸을 다시 적용하지 않으며, 얼음 빙판 끝의 길만 한 번 탄다.
- 맵 자료는 `themes-3d/data.js` 값 그대로이고 Task 1의 표가 그 값이다.
- 한 바퀴는 차례 순서의 모든 좌석이 한 차례씩 마친 것이고, 차례는 더블이 아닌 굴림(또는 이김)으로 끝난다. 물놀이장의 파도는 마친 바퀴 수가 3의 배수가 되는 순간 한 번 쳐서 그 직전 위치로 정한 물 구역(21–40, 61–80)의 말을 모두 한 칸 뒤로 밀고, 판이 끝난 차례에는 치지 않는다.
- 한 칸에 여러 말이 함께 서고 잡기는 없다.
- 좌석: 사람은 좌석 0 "나", 컴퓨터는 1–3이고 이름은 하나면 "컴퓨터", 둘 이상이면 "컴퓨터 1"…이다. 말은 좌석 순으로 원·네모·세모·마름모다.
- 선: 컴퓨터 하나면 `OpeningSession(mode: .computer(seat: 1, …))`로 이긴 사람이 선이고 시계 방향, 둘·셋이면 `LocalGroupOpeningTransport`+`MultiOpeningSession`으로 남은 한 사람이 선이고 그가 고른 방향(컴퓨터면 시계)이다.
- 컴퓨터 보상은 컴퓨터 1명 5,000·2명 10,000·3명 15,000원이고 단계가 없으며 하루 50만 원 상한 그대로다. 서버 `bot_tickets.level`에는 뱀주사위만 `'1'`·`'2'`·`'3'`(컴퓨터 수)을 적고, 뱀주사위의 최소 진행 시간은 30초다.
- 지갑의 컴퓨터 보상 표는 한 장뿐이므로 뱀주사위 새 경기는 다른 컴퓨터 판의 이어 할 판(요트 `MatchStore`·섯다)을 지우고, 다른 컴퓨터 판은 뱀주사위의 이어 할 판을 지운다.
- 마이그레이션은 `supabase/migrations/20261112_snakes_bot.sql`이다. 20b를 합친 main의 마지막 마이그레이션이 `20261111`보다 뒤면 그 다음 날짜로 이름만 바꾼다.
- 화면 글자는 이름·숫자·단추 이름만이고 설명은 시작 팝업과 규칙 안내에만 둔다. 화면·3D·연출·소리는 Codex 지시문으로 넘기고 Claude는 엔진·모형·세션·서버·연결만 만든다.
- 온라인(21b)은 이 계획에 없다. 뱀주사위 메뉴에 온라인 카드를 두지 않고 서버 `matches`·`rooms`의 게임 목록에도 넣지 않는다. 엔진은 Foundation 난수를 쓰지 않고, 상태·사건은 `Codable`이며, 눈을 밖에서 넣는 `Snakes.apply(_:to:)`를 둔다.
- Codex가 07101F69·357F3E9E로 시험하는 동안 Claude의 앱 시험은 iPhone 17 Pro `64A5E02A-510C-4E97-AFF0-5BB8AFA368EB`로 한다.

## Review Focus

1. 보상 표가 한 장이라 뱀주사위 새 경기와 다른 컴퓨터 판이 서로의 이어 할 판을 지워야 표와 판이 늘 짝이 된다 — Task 5의 `뱀주사위와_다른_컴퓨터_판은_서로의_저장을_지운다`.
2. 가위바위보로 컴퓨터가 선이 되어도 시작 팝업을 닫기 전에는 굴리지 않고, 닫은 뒤에는 화면의 재생 알림이 오지 않아도(시간 제한) 더블까지 이어 굴려 내 차례나 판 끝에서 멈춘다 — Task 5의 `컴퓨터는_팝업을_닫은_뒤_내_차례까지_굴린다`.
3. 더블 도중이나 첫 굴림 전에 앱을 껐다 켜면 같은 맵·자리·차례·씨앗으로 이어지고 첫 굴림 전이면 팝업이 다시 뜨며, 이긴 경기의 청구는 한 번뿐이다 — Task 5의 `이어하기는_같은_판이고_보상은_한번`, `시작_팝업은_첫_굴림_전에만_다시_뜬다`.
4. 최소 네 번 굴림으로도 끝날 수 있어 30초 안에 정직하게 이긴 판은 서버가 거절해도 31초 뒤 다시 청구해 결과에 보상을 보인다 — Task 5의 `빨리_이겨도_최소_시간_뒤_보상을_보인다`.
5. 지갑 기록의 뱀주사위 보상 줄은 단계 이름 대신 컴퓨터 수로 "뱀주사위 컴퓨터 2명 승리"라고 읽힌다(예전 앱은 게임 이름 없이 보이지만 깨지지 않는다) — Task 5의 `뱀주사위_보상_줄은_컴퓨터_수로_읽는다`.

---

### Task 1: 맵 자료와 칸 `SnakesMap`

**Files:** Create `Packages/GameCore/Sources/GameCore/Snakes.swift`(이름공간·맵 이름·칸·걸음), `Packages/GameCore/Sources/GameCore/SnakesMap.swift`, Test `Packages/GameCore/Tests/GameCoreTests/SnakesMapTests.swift`

**Interfaces:**
- Produces: `public enum Snakes { public static let id = "snakes"; public static let rulesVersion = 1; public static let goal = 100; public static let waveEvery = 3; public enum MapID: String, Codable, CaseIterable, Sendable { case gym, ice, pool, workshop, moon }; public static func grid(_ cell: Int) -> (row: Int, column: Int); public static func walkPath(from cell: Int, steps: Int) -> [Int] }`(`walkPath`는 밟는 칸을 차례로, 100을 넘치면 되돌아온 칸까지 담는다).
- Produces: `public struct SnakesMap: Equatable, Sendable { public let id: Snakes.MapID; public let ups: [Int: Int]; public let downs: [Int: Int]; public let iceRuns: [[Int]]; public let water: [ClosedRange<Int>]; public let conveyors: Set<Int>; public let craters: Set<Int>; public static func of(_ id: Snakes.MapID) -> SnakesMap; public func path(at cell: Int) -> (to: Int, up: Bool)?; public func iceRun(containing cell: Int) -> [Int]?; public func isWater(_ cell: Int) -> Bool }`.

| 맵 | 오르는 길 | 내려가는 길 | 특수 칸 |
|---|---|---|---|
| `gym` | 6→27, 12→35, 42→65, 54→74, 72→94 | 30→9, 39→18, 67→48, 80→57, 96→76 | 없음 |
| `ice` | 7→25, 16→38, 43→64, 52→73, 75→97 | 29→10, 40→19, 62→45, 79→59, 95→77 | 빙판 [27,28,29]·[53,54]·[84,85,86] |
| `pool` | 8→26, 14→36, 44→63, 55→78, 71→92 | 28→5, 37→17, 66→46, 82→60, 98→75 | 물 21...40·61...80 |
| `workshop` | 9→31, 15→34, 41→62, 58→79, 74→93 | 26→4, 40→20, 68→47, 81→61, 99→78 | 컨베이어 32·56·83 |
| `moon` | 10→32, 13→33, 45→64, 53→72, 76→95 | 27→7, 38→16, 69→49, 84→63, 97→73 | 분화구 33·57·86 |

- [ ] **시험 쓰기:** `다섯_맵은_시안_자료_그대로다`(위 표를 시험 안에 그대로 적어 맵마다 비교), `길은_오르면_커지고_내리면_작아지며_서로_잇지_않는다`(맵마다 오르는 길 5개는 시작 < 끝, 내려가는 길 5개는 시작 > 끝, 시작 10개가 서로 다르고 1·100이 아니며, 어느 끝도 다른 길의 시작이나 100이 아니다), `칸은_아래_왼쪽_1에서_지그재그로_위_왼쪽_100`(`grid(1) == (0,0)`, `grid(10) == (0,9)`, `grid(11) == (1,9)`, `grid(20) == (1,0)`, `grid(91) == (9,9)`, `grid(100) == (9,0)`), `걸음은_100에서_남은_만큼_되돌아온다`(`walkPath(from: 1, steps: 7) == [2,3,4,5,6,7,8]`, `(95, 5) == [96,97,98,99,100]`, `(99, 3) == [100,99,98]`, `(90, 12) == [91,…,100,99,98]`, `(88, 12) == [89,…,100]`). `swift test --package-path Packages/GameCore --filter SnakesMap`로 실패를 본다.
- [ ] **구현 → 통과 → 커밋** `feat(snakes): 다섯 맵의 길과 특수 칸, 칸 번호와 걸음을 둔다`.

### Task 2: 판 진행 `Snakes`

**Files:** Modify `Packages/GameCore/Sources/GameCore/Snakes.swift`(상태·사건·시작·조회·난수), Create `Packages/GameCore/Sources/GameCore/SnakesTurn.swift`(굴림 적용·착지·바퀴·파도), Test `SnakesRulesTests.swift`, `SnakesSpecialTests.swift`, `SnakesFlowTests.swift`

**Interfaces:**
- Consumes: Task 1의 `SnakesMap`·`grid`·`walkPath`.
- Produces:
  - `Snakes.Dice: Codable, Equatable, Sendable { public var a: Int; public var b: Int; public init(_ a: Int, _ b: Int); public var sum: Int; public var isDouble: Bool }`, `Snakes.Push: Codable, Equatable, Sendable { seat: Int; from: Int; to: Int }`.
  - `Snakes.Event: Codable, Equatable, Sendable` = `.turn(seat:)`(이 좌석의 차례가 열렸다), `.rolled(seat:dice:)`, `.walked(seat:path:)`(`walkPath`의 칸들), `.bounced(seat:)`(100을 넘쳐 되돌아왔다), `.iceSlid(seat:path:)`(빙판 다음 칸부터 끝까지), `.climbed(seat:from:to:)`, `.descended(seat:from:to:)`, `.conveyed(seat:path:)`(두 칸), `.cratered(seat:from:to:)`, `.stacked(cell:seats:)`(그 칸의 모든 좌석, 오름차순), `.double(seat:)`, `.roundEnded(round:)`(마친 바퀴 수), `.wave(pushes:)`(밀린 말이 없어도 친다), `.won(seat:)`.
  - `Snakes.State: Codable, Equatable, Sendable` 필드(모두 `public var`): `map: MapID`, `players: Int`, `first: Int`, `clockwise: Bool`, `positions: [Int]`, `turn: Int?`, `rounds: Int`(마친 바퀴), `rolls: Int`, `dice: Dice?`(마지막 굴림), `winner: Int?`, `rng: UInt64`, `events: [Event]`(마지막 굴림(또는 시작)이 낳은 사건만).
  - `Snakes.start(map: MapID, players: Int, first: Int, clockwise: Bool, seed: UInt64) -> State`(모두 1칸, `turn = first`, `events == [.turn(seat: first)]`), `Snakes.order(_ s: State) -> [Int]`(선부터 방향대로), `Snakes.currentSeat(_:) -> Int?`, `Snakes.winner(_:) -> Int?`, `Snakes.wavesIn(_:) -> Int?`(물놀이장만 `3 − rounds % 3`, 그 밖은 nil), `Snakes.dice(_ rng: inout UInt64) -> Dice`(`a = 1 + Int(next(&rng) % 6)` 뒤 `b`를 같은 식으로, `next`는 `Seotda.next`와 같은 SplitMix64를 `Snakes` 안에 따로 둔다), `Snakes.roll(_ s: State) -> State`(`dice(&s.rng)`로 뽑아 `apply`), `Snakes.apply(_ dice: Dice, to s: State) -> State`(판이 끝났거나 눈이 1...6이 아니면 그대로 돌려준다).
- 한 굴림의 순서(빌더가 정할 수 없는 것): (1) `.rolled`, 말을 `walkPath` 끝으로 옮기고 `.walked`, 시작 + 합 > 100이면 `.bounced`. (2) 끝 칸이 100이면 `.won`, `winner` 설정, `turn = nil`로 끝낸다. (3) 착지: 얼음에서 빙판에 멈췄고 그 칸이 빙판 끝이 아니면 끝까지 옮기고 `.iceSlid`; 이어서 그 칸이 길의 시작이면 `.climbed`/`.descended`; 빙판을 미끄러지지도 길을 타지도 않았을 때만 공방은 합이 짝수이고 컨베이어 칸이면 +2(`.conveyed`), 달은 합이 홀수이고 분화구 칸이면 −1(`.cratered`). (4) 그 칸에 다른 말이 있으면 `.stacked`. (5) 더블이면 `.double`로 같은 좌석 차례를 둔다. (6) 아니면 `order`의 다음 좌석으로 넘기고, 다음 좌석이 `first`면 `rounds += 1`·`.roundEnded`, 물놀이장이고 `rounds % waveEvery == 0`이면 `.wave`로 민다. 끝으로 `.turn(seat: 다음)`. `rolls`는 굴림마다 1씩 는다.

시험의 `(a,b)`는 `Snakes.Dice(a, b)`이고, 사건은 꼬리표를 줄여 `.walked(0,[2,3])`처럼 적었으며, "24 + (1,2)"는 차례인 좌석을 24칸에 두고 그 눈을 `apply`한다는 뜻이다(따로 적지 않으면 2인·선 0·시계 방향).

- [ ] **`SnakesRulesTests` 쓰기**(정글짐, 상태를 만든 뒤 `positions`·`turn`·`rounds`를 직접 고친다): `두_눈의_합만큼_가고_차례가_넘어간다`(2인 선 0, 1칸 + (1,3) → `events == [.rolled(0,(1,3)), .walked(0,[2,3,4,5]), .turn(1)]`), `바퀴는_차례_순서의_마지막_사람이_마쳐야_센다`(3인 선 1·반시계 → `order == [1,0,2]`, 셋이 굴린 뒤에만 `.roundEnded(1)`), `더블이면_같은_사람이_한_번_더`((2,2) → 끝이 `.double(0)`, `turn == 0`, `rounds` 그대로), `더블이_연달아_나와도_상한_없이_굴린다`(더블 다섯 번 뒤에도 좌석 0), `넘치면_되돌아오고_지나간_100은_이김이_아니다`(99 + (1,2) → `.walked(0,[100,99,98])`, `.bounced(0)`, 98, 이긴 사람 없음), `정확히_100이면_이기고_더블이어도_끝난다`(98 + (1,1) → `[.rolled, .walked(0,[99,100]), .won(0)]`, `turn == nil`, 뒤의 `apply`는 그대로), `오르는_길과_내려가는_길`(1 + (2,3) → `.climbed(0,6,27)`, 25 + (2,3) → `.descended(0,30,9)`), `되돌아와_멈춘_칸의_길도_탄다`(물놀이장 95 + (3,4) → `.bounced` 뒤 `.descended(0,98,75)`), `한_칸에_여러_말이_함께_선다`(3인 `[1,5,5]` → `.stacked(cell: 5, seats: [0,1,2])`). 실패를 본다 → 구현 → 통과.
- [ ] **`SnakesSpecialTests` 쓰기:** `빙판에_멈추면_끝까지_미끄러지고_끝의_길을_탄다`(얼음 24 + (1,2) → `.walked(0,[25,26,27])`, `.iceSlid(0,[28,29])`, `.descended(0,29,10)`), `빙판_끝에_멈추면_더_가지_않는다`(51 + (1,2) → 54, 26 + (1,2) → 29에서 `.iceSlid` 없이 `.descended(0,29,10)`, 81 + (1,3) → `.iceSlid(0,[86])`), `세_바퀴마다_파도가_물_구역을_민다`(물놀이장 4인 `rounds = 2`, `turn = 3`, `[24,39,68,45]`, (2,3) → `.roundEnded(3)`, `.wave([(0,24,23),(1,39,38),(2,68,67)])`, `.turn(0)`, 50칸 말은 그대로), `파도로_밀린_칸의_길은_타지_않는다`(3인 `rounds = 2`, `[29,72,60]`, 좌석 2의 (1,2) → 63 뒤 파도로 28·71·62에 서고 길을 타지 않는다), `파도는_물_밖으로도_한_칸_민다`(2인 `rounds = 2`, `[21,58]`, 좌석 1의 (1,2) → 61 뒤 파도로 20·60), `더블의_추가_굴림은_바퀴를_늘리지_않는다`, `이긴_차례에는_파도가_없다`(96 + (2,2) → `.won`만), `파도까지_남은_바퀴`(물놀이장 3 → 2 → 1 → 파도 뒤 3, 다른 맵 nil), `짝수_합으로_컨베이어에_멈추면_두_칸`(공방 28 + (1,3) → `.conveyed(0,[33,34])`, 29 + (1,2) → 32 그대로), `컨베이어로_간_칸의_길은_타지_않는다`(52 + (2,2) → `[.rolled, .walked(0,[53,54,55,56]), .conveyed(0,[57,58]), .double(0)]`, 58의 승강기를 타지 않는다), `홀수_합으로_분화구에_멈추면_한_칸_뒤`(달 30 + (1,2) → `.cratered(0,33,32)`, 29 + (2,2) → 33 그대로), `길로_도착한_분화구에는_규칙이_없다`(달 8 + (2,3) → `.climbed(0,13,33)`만, 33에 선다), `정글짐에는_특수_규칙이_없다`(28 + (1,3) → 32). 실패 → 구현 → 통과.
- [ ] **`SnakesFlowTests` 쓰기:** `시작은_모두_1칸에서_선부터`, `같은_씨앗이면_같은_판`(씨앗 42로 끝까지 `roll`한 두 판의 모든 상태가 같다), `굴림은_상태의_씨앗_수열로_정한다`(`var r = s.rng; let d = Snakes.dice(&r)` → `roll(s).dice == d`, `roll(s).rng == r`), `눈이_1에서_6이_아니거나_끝난_판이면_그대로`((0,3)·(7,1)·이긴 뒤), `무작위_천_판이_끝나고_불변식을_지킨다`(다섯 맵 × 2–4인 × 씨앗 67개, 판마다 굴림 상한 3,000, 굴림마다 위치가 1...100이고 100에는 이긴 사람만 서며 `winner != nil`과 `turn == nil`이 같고 `rounds`가 줄지 않으며 사건이 `.rolled`로 시작한다), `상태는_JSON으로_되돌아온다`. 실패 → 구현 → 통과. `swift test --package-path Packages/GameCore --filter Snakes` 전체 통과. 커밋 `feat(snakes): 두 주사위·더블·정확히 도착과 맵별 규칙으로 판을 돌린다`.

### Task 3: 서버 — 컴퓨터 보상 표에 뱀주사위 더하기

**Files:** Create `supabase/migrations/20261112_snakes_bot.sql`, Test `Tools/SQLTests/test_snakes_bot.py`, Modify `Tools/SQLTests/test_matgo_bot.py:38`·`Tools/SQLTests/test_seotda_bot.py:46`(모르는 게임 이름 `'snakes'` → `'baduk'`)

- [ ] **시험 쓰기**(`test_seotda_bot.py`의 `ticket` 도우미 꼴): `뱀주사위는_컴퓨터_수만큼_보상을_받는다`(`start_bot_game('snakes','1'|'2'|'3')`, 31초 전 발급 → `[5000, 10000, 15000]`, 마지막 `wallet_entries`가 `('bot','snakes','3')`), `뱀주사위는_30초_전에_청구하면_거절한다`(25초 → 'too early'), `뱀주사위는_단계_대신_컴퓨터_수만_받는다`(`('snakes','hard')`·`('snakes','4')`·`('seotda','2')`가 'check'로 거절), `뱀주사위_보상도_하루_상한_50만_원에_든다`(49만 원 뒤 `'3'` → paid 10,000·today 500,000), `다른_게임의_보상은_그대로다`(섯다 어려움 61초 25,000, 맞고 쉬움 61초 5,000, 오목 어려움 25초 40,000), `모르는_게임의_표는_만들지_못한다`(`'baduk'`). `PG_PORT=55491 Tools/SQLTests/run.sh test_snakes_bot.py`로 실패를 본다.
- [ ] **구현:** `bot_tickets_game_check`에 `'snakes'`를 더하고, `bot_tickets_level_check`를 `check (case when game = 'snakes' then level in ('1','2','3') else level in ('easy','normal','hard') end)`로 바꾸며, `claim_bot_reward`를 `20261109_seotda_bot.sql`의 본문 그대로 다시 쓰되 최소 시간 case에 `when 'snakes' then 30`을, 금액 앞에 `case when t.game = 'snakes' then 5000 * t.level::bigint else (지금 식) end`를 넣는다. 머리 주석에 예전 앱은 이 게임 이름을 보내지 않아 영향이 없음을 적는다.
- [ ] **통과:** `PG_PORT=55491 Tools/SQLTests/run.sh test_snakes_bot.py test_seotda_bot.py test_matgo_bot.py test_wallet.py`가 `SQL TESTS PASS`. 커밋 `feat(snakes): 컴퓨터 보상 표에 뱀주사위를 컴퓨터 수로 더한다`.

### Task 4: 게임 자리·화면 모형·안내 문구·고정 장면·Codex 지시문

**Files:** Modify `App/Games/GameCatalog.swift`(`GameID.snakes`: 제목 "뱀주사위", 부제 "100칸에 먼저 닿는다", 아이콘 자리 `"stairs"`), `App/Design/Theme.swift`(`.snakes` 자리 색 `fill 0x9CBB83`·`ink 0x26331C`·`deep 0x5E7F4A`, Codex가 바꾼다), `App/Online/Room.swift`(`[2, 3, 4]`, "21b에서 연다"), `App/Online/FakeOnlineClock.swift`(`return`), `App/AppContainer.swift`(방 컴퓨터 판 switch의 `.snakes: break`), `App/YachtDiceApp.swift`(`.menu(.snakes)` → 자리 화면), Create `App/Games/Snakes/SnakesScreen.swift`(돌아가기만 있는 `SnakesMenuScreen` 자리), `App/Games/Snakes/SnakesTableModel.swift`, `App/Games/Snakes/SnakesSession.swift`, `App/Games/Snakes/SnakesGuide.swift`, `App/Games/Snakes/SnakesTableModel+Fixtures.swift`, Test `Tests/YachtDiceTests/SnakesSessionTests.swift`·`SnakesGuideTests.swift`·`SnakesFixtureTests.swift`, Create `.superpowers/design-fix/CODEX-snakes-ui.md`

**Interfaces:**
- Consumes: Task 2의 `Snakes`.
- Produces:
  - `struct SnakesTableModel: Equatable, Sendable { struct Seat: Equatable, Sendable, Identifiable { var seat: Int; var name: String; var token: SnakesToken; var isComputer: Bool; var cell: Int; var isTurn: Bool; var id: Int { seat } }; struct Place: Equatable, Sendable { var seat: Int; var rank: Int; var cell: Int }; struct Result: Equatable, Sendable { var won: Bool; var reward: Int?; var ranking: [Place] }; var map: Snakes.MapID; var seats: [Seat]; var mySeat: Int; var order: [Int]; var dice: Snakes.Dice?; var canRoll: Bool; var showsIntro: Bool; var wavesIn: Int?; var round: Int /* rounds + 1 */; var events: [Snakes.Event]; var result: Result? }`, `enum SnakesToken: String, CaseIterable, Sendable { case circle, square, triangle, diamond }`.
  - `enum SnakesTableAction: Equatable, Sendable { case roll, dismissIntro, leave }`, `enum SnakesMapChoice: Hashable, Sendable { case map(Snakes.MapID), random }`.
  - `enum SnakesSession { struct Seat: Equatable, Sendable { var name: String; var isComputer: Bool }; static func model(_ s: Snakes.State, mySeat: Int, players: [Seat], introSeen: Bool, result: SnakesTableModel.Result?) -> SnakesTableModel; static func ranking(_ s: Snakes.State) -> [SnakesTableModel.Place] }` — `canRoll`은 내 차례이고 이긴 사람이 없고 `introSeen`일 때, `showsIntro`는 `!introSeen && s.rolls == 0`이다. 순위는 이긴 사람이 1등, 나머지는 끝난 칸이 높은 순이고 같은 칸은 같은 등수(1·2·2·4)다(10-29 결과 시안 A).
  - `enum SnakesGuide { static let common: String; static func title(_ map: Snakes.MapID) -> String; static func rule(_ map: Snakes.MapID) -> String; static func upName(_:) -> String; static func downName(_:) -> String }` — 문구는 아래 그대로다.
    - common: "주사위 두 개의 합만큼 간다. 두 눈이 같으면 한 번 더 굴린다. 100칸에 정확히 닿아야 이기고, 넘치면 남은 눈만큼 되돌아온다."
    - gym "구름 정글짐" / "오르기와 내리기만 있는 기본 판이다." / 구름사다리 / 굴곡 미끄럼틀
    - ice "얼음 골짜기" / "빙판 칸에 멈추면 이어진 빙판의 끝까지 앞으로 미끄러지고, 끝에 길이 있으면 그 길을 탄다." / 얼음 리프트 / 빙하 미끄럼길
    - pool "햇살 물놀이장" / "모두가 세 바퀴를 마칠 때마다 파도가 쳐 물 구역의 말이 모두 한 칸씩 뒤로 밀린다." / 다이빙대 사다리 / 워터슬라이드
    - workshop "황동 공방" / "두 눈의 합이 짝수일 때 컨베이어 칸에 멈추면 두 칸 더 간다." / 톱니 승강기 / 목재 슈트
    - moon "달빛 분화구" / "두 눈의 합이 홀수일 때 분화구 칸에 멈추면 한 칸 뒤로 간다." / 추진 레일 / 중력 골짜기
  - 고정 장면 `enum SnakesFixtureScene: String, CaseIterable { var model: SnakesTableModel }`: `intro-gym`·`intro-ice`·`intro-pool`·`intro-workshop`·`intro-moon`(2인, 첫 굴림 전), `two-my-turn`·`three-my-turn`·`four-my-turn`, `opponent-turn`, `climb`, `descend`, `double`, `bounce`, `stack-four`, `ice-slide`, `wave`, `conveyor`, `crater`, `won`(보상 5,000), `lost`(컴퓨터가 100), `won-four`(4인, 순위에 같은 등수). 모두 `Snakes.start` 뒤 위치·차례를 고치고 Task 2 시험의 눈을 `apply`해 만든 실제 상태다. UI 시험은 실행 인자 `-snakesFixture <rawValue>`로 연다.
- [ ] **게임 자리:** 위 Modify 목록으로 `GameID.snakes`를 더해 모든 switch를 채우고 허브 칸이 자리 메뉴로 열리게 한다. `xcodegen generate` 뒤 빌드가 된다.
- [ ] **`SnakesSessionTests` 쓰기:** 좌석 순으로 원·네모·세모·마름모와 이름, 칸이 `positions`와 같음, 내 차례이고 팝업을 닫았을 때만 `canRoll`, 이긴 뒤 `canRoll == false`, `showsIntro`는 첫 굴림 전에만, `wavesIn`은 물놀이장만, `dice`는 마지막 굴림, 사건 그대로 옮김, `ranking`(`[100,40,40,12]` → 등수 `[1,2,2,4]`, 이긴 사람이 없으면 칸 순). 실패 → 구현 → 통과.
- [ ] **`SnakesGuideTests` 쓰기:** 다섯 맵의 이름·규칙·길 이름이 위 문구와 같고 서로 다르며, `common`이 위 문구와 같다. 실패 → 구현 → 통과.
- [ ] **`SnakesFixtureTests` 쓰기:** 장면마다 좌석 수, 내 차례 장면은 `canRoll`, 팝업 장면은 `showsIntro`와 맵, `ice-slide`는 `.iceSlid` 뒤 `.descended`, `wave`는 `.roundEnded(3)` 뒤 `.wave`, `conveyor`·`crater`·`bounce`·`double`·`stack-four`가 해당 사건을 담고, `won`·`lost`·`won-four`의 결과와 순위가 맞다. 실패 → 구현 → 통과. 커밋 `feat(snakes): 뱀주사위 자리와 판 화면 모형·안내 문구·고정 장면을 엔진에 묶는다`.
- [ ] **Codex 지시문 쓰기**(`CODEX-snakes-ui.md`, `CODEX-seotda-ui.md`의 꼴: 한국어 보고·커밋, 질문은 "정한 것:"으로, push·merge 없음): 작업 공간은 워크트리 `/Users/leejungheon/orca/workspaces/yacht_dice_proj/p21a-snakes-ui`, 가지 `feat/p21a-snakes-ui`(이 Task의 커밋에서 가른다)이고 `Packages/`·`supabase/`·`App/Games/Snakes/SnakesTableModel*.swift`·`SnakesSession.swift`·`SnakesGuide.swift`·`SnakesScreen.swift`·`App/AppContainer.swift`는 읽기만 한다(`YachtDiceApp.swift`에는 고정 장면 입구 한 줄만 더한다). 만들 것은 순서대로 항목마다 커밋한다.
  1. **판 화면** `SnakesTableView(model: SnakesTableModel, onAction: @escaping (SnakesTableAction) -> Void, onPresented: @escaping () -> Void = {}, onAgain: @escaping () -> Void = {})`: 위 명패 2–4개(말 모양·이름·칸, 차례 표시), 가운데 3D 판, 아래 두 주사위와 "굴리기"(`canRoll`이고 재생 중이 아닐 때만 켜짐), 물놀이장의 남은 바퀴 표시, "규칙"(`SnakesGuideView(map:)`)과 나가기(확인 한 번 → `.leave`). 배치는 `themes-3d`의 402×874 폰 화면이다.
  2. **3D 판 다섯**: RealityKit(`App/Scene3D/`의 요트 주사위 흐름)으로 `themes-3d/scene.js`의 맵별 형태·PBR 재질·조명과 카메라(정투영 부감 `(9.5, 18, 22)` → `(0, 0.4, 0)`, 위에서 `(0, 28, 0.01)`)를 옮기고 칸 번호·특수 칸 표식(빙판 화살표·롤러·분화구 테두리·물 구역)을 둔다. 고른 맵 한 장면만 켜고, 맵마다 기본 삼각형 40,000·draw call 80 이하, 움직이는 효과 4,000 삼각형·12 draw call 이하, 텍스처 8MiB 이내(시안 README 예산)이며 iPhone 17e 60fps가 목표다.
  3. **주사위와 말**: 요트 상아 주사위 두 개(`DiceStage`를 두 칸으로, `TrajectoryLibrary`의 2개 궤적, 멈춘 윗면 = `model.dice`), 네 모양 토큰(`pieces.html`의 네 모양 안, 금·파랑·옥·보라), 겹침은 2개 나란히·3개 삼각형·4개 2×2.
  4. **사건 재생** `SnakesPlayback`(섯다 `SeotdaPlayback`처럼 `model.events`를 차례로 재생한 뒤 최종 자리로 놓고 재생이 끝날 때마다 `onPresented()`를 한 번 부른다): 시간은 `themes-3d/README.md` "움직임과 소리" 표(굴림 860·한 칸 125·맵별 오르기/내리기 `upMs`/`downMs`·빙판 750·파도 1200·컨베이어 560·중력 650ms)와 `themes/README.md`(파도 예고 650·더블 강조 370·자리 나눔 180ms)를 따르고, 오르내리기는 맵마다의 3D 길을 따라간다. 동작 줄이기에서는 움직임 없이 결과 자리로 옮기고 소리와 순서는 같다.
  5. **소리** `SnakesSound`·`SoundSynth+Snakes.swift`·`SnakesSounds`(섯다 꼴): `themes/sounds.js`의 `rollA`·`land`·`stack`·`win`·`lose`·`double`·`bounce`·`iceSlide`·`wave`·`conveyor`·`gravity`와 맵마다 `step`·`up`·`down` 15개, 모두 26개를 같은 합성 요소·`SOUND_INFO` 피크로 옮긴다. 사건 → 소리: `.rolled` rollA 뒤 land, `.walked` 칸마다 그 맵 발걸음, `.bounced` bounce, `.climbed`/`.descended` 그 맵 up/down, `.iceSlid` iceSlide, `.conveyed` conveyor, `.cratered` gravity, `.wave` wave(한 번), `.stacked` stack, `.double` double, `.won` 내가 이기면 win·아니면 lose. 소리 끄기·무음은 기존 정책이다.
  6. **시작 팝업**(`model.showsIntro`): 맵 이름·`SnakesGuide.rule`·"시작" → `.dismissIntro`. **규칙 안내** `SnakesGuideView(map: Snakes.MapID?)`(nil이면 다섯 맵 모두, 공통 규칙 먼저). 문구는 `SnakesGuide`의 것만 쓴다.
  7. **결과**(`model.result`): 10-29 결과 시안 A(1등 왕관, 나머지 등수 배지·끝난 칸, 같은 칸 공동), 이기면 받은 보상, "한 판 더" → `onAgain()`, "나가기" → `.leave`. 18b `GroupResultView`의 말투와 배치를 잇는다.
  8. **메뉴** `SnakesMenu(onStart: @escaping (_ computers: Int, _ map: SnakesMapChoice) -> Void, onBack: @escaping () -> Void, onGuide: @escaping () -> Void, resume: (subtitle: String, action: () -> Void)? = nil)`: 컴퓨터 1–3(기본 1), 다섯 맵과 무작위(기본 구름 정글짐, 맵마다 작은 그림과 이름), 시작, 이어 하기, 규칙. 온라인 카드는 없다.
  9. **허브 여덟째 칸**과 뱀주사위 색: 여덟 칸이 2열 네 줄로 맞으므로 섯다의 홀로 넓은 칸을 없애고 모두 격자에 둔다.
  10. **고정 장면 열기**: 실행 인자 `-snakesFixture <SnakesFixtureScene.rawValue>`로 그 장면의 `model`을 판 화면에 띄우고(맞고·섯다와 같은 길) `-snakesReduceMotion`으로 동작 줄이기를 켜며, 재생은 장면의 `events`부터 한다.
  - 식별자: `snakes.table`, `snakes.board`, `snakes.seat.<n>`, `snakes.seat.<n>.cell`, `snakes.dice`, `snakes.roll`, `snakes.wavesIn`, `snakes.intro`, `snakes.intro.start`, `snakes.rules`, `snakes.guideSheet`, `snakes.result`, `snakes.result.again`, `snakes.leave`, `snakes.menu.start`, `snakes.menu.computers.<1|2|3>`, `snakes.menu.map.<gym|ice|pool|workshop|moon|random>`, `snakes.menu.resume`, `snakes.menu.guide`, `snakes.menu.back`, `hub.snakes`.
  - 디자인 규칙: 섯다 지시문과 같고(색 면 구분, 동심 모서리, 바깥 묶음 식별자 금지, AX5·17e에서 겹침 없음, Reduce Motion, 색만으로 가르지 않음), VoiceOver는 칸 "34칸, 나와 컴퓨터 1", 주사위 "2와 4, 합 6", 길 "구름사다리, 6칸에서 27칸", 상용 뱀과 사다리·보드게임의 그림·배치·소리를 베끼지 않는다.
  - 시험: 단위 `SnakesSoundTests`(사건마다 정한 소리, 맵마다 다른 발걸음·오르기·내리기, 소리 끄면 재생 없음, 26개 표본이 비지 않고 서로 다르며 피크가 `SOUND_INFO` 값 ±0.001), UI `SnakesUITests`(고정 장면: 2·3·4인 명패, 팝업 다섯 맵과 "시작", 굴리기 켜짐·꺼짐, 오르기·내리기·빙판·파도·컨베이어·중력·되돌아오기·겹침 재생 뒤 칸 값, 결과·한 판 더·나가기, 메뉴 고르기, AX5·17e 겹침 없음, 동작 줄이기), 맵마다 삼각형·draw call 수와 17e 프레임 시간 보고, 기존 `MenuUITests`·`SeotdaUITests` 통과. 명령은 섯다 지시문과 같고(`xcodegen generate`, 07101F69·357F3E9E, `-derivedDataPath /private/tmp/codex-snakes-ui`, `-only-testing:YachtDiceTests -only-testing:YachtDiceUITests/SnakesUITests -only-testing:YachtDiceUITests/MenuUITests -only-testing:YachtDiceUITests/SeotdaUITests`), 보고에 캡처(다섯 맵 L·AX5·17e, 팝업, 특수 연출, 결과, 메뉴, 허브)를 붙인다.
- [ ] **Codex 띄우기:** 워크트리와 Codex 터미널을 Orca로 만들고 지시문을 보내며 감시를 띄워 끝남·허락 요청에 스스로 대응한다. 커밋 `docs(snakes): 뱀주사위 화면·3D·소리 Codex 지시문`.

### Task 5: 기기 안 판 세션·저장·보상과 앱 연결

**Files:** Create `App/Games/Snakes/SnakesLocalMatch.swift`(판 돌리기·가위바위보·컴퓨터 굴림·저장·보상), `App/Games/Snakes/SnakesSaveStore.swift`, Modify `App/Games/Snakes/SnakesScreen.swift`(`SnakesMenuScreen`·`SnakesPlayScreen`, 판 화면은 Task 6에서 Codex 것으로 바꾼다), `App/AppContainer.swift`, `App/YachtDiceApp.swift`, `App/Online/WalletStore.swift`, `App/Views/Wallet/WalletScreen.swift`(`WalletEntryRow.title`), Test `Tests/YachtDiceTests/SnakesLocalMatchTests.swift`, `AppContainerTests.swift`, `WalletStoreTests.swift`

**Interfaces:**
- Consumes: Task 2·4, 20b의 `OpeningSession`·`MultiOpeningSession`·`LocalGroupOpeningTransport`·`OpeningTiming`·`Hand`, `WalletStore`의 컴퓨터 보상 표.
- Produces:
  - `WalletStore.beginComputerGame(game: String, computers: Int) async`(표의 level을 `"\(computers)"`로 보낸다, 지금의 `beginComputerGame(game:level:)`과 한 내부 함수를 함께 쓴다).
  - `@MainActor protocol SnakesRewards: AnyObject { func begin(computers: Int) async; func finish(won: Bool) async -> Int?; func retry() async -> Int? }`, `WalletSnakesRewards(wallet:)`(섯다 어댑터와 같은 꼴).
  - `struct SnakesSave: Codable, Equatable, Sendable { var state: Snakes.State; var introSeen: Bool; var began: Date?; var subtitle: String { /* 계산 속성, "구름 정글짐 · 컴퓨터 2명" */ } }`(컴퓨터 수는 `state.players − 1`, 맵은 `state.map`), `struct SnakesSaveStore`(키 `"snakes.saved"`, `save`·`load`·`clear`, 섯다 꼴).
  - `@MainActor @Observable final class SnakesLocalMatch { private(set) var state: Snakes.State?; private(set) var opening: OpeningSession?; private(set) var multiOpening: MultiOpeningSession?; let computers: Int; let map: Snakes.MapID; private(set) var introSeen: Bool; private(set) var result: SnakesTableModel.Result?; var onFinished: ((Bool) -> Void)?; var rollDelay: ClosedRange<Double> = 0.4...0.8; var presentationTimeout: Duration = .seconds(12); var minimumClaimAge: TimeInterval = 31; let began: Date; var players: [SnakesSession.Seat]; var model: SnakesTableModel?; convenience init(computers: Int, map: Snakes.MapID, seed: UInt64, store: SnakesSaveStore, rewards: SnakesRewards, hands: (@Sendable (Int, Int) -> Hand)? = nil, openingTiming: OpeningTiming = .standard); convenience init?(resume store: SnakesSaveStore, rewards: SnakesRewards); init(state: Snakes.State?, computers: Int, map: Snakes.MapID, introSeen: Bool, began: Date = Date(), seed: UInt64 = 0, store: SnakesSaveStore, rewards: SnakesRewards); func start(); func stop(); func perform(_ action: SnakesTableAction); func throwHand(_ hand: Hand) async; func chooseDirection(clockwise: Bool) async; func didFinishPresenting(); func waitForComputers() async }`.
  - `AppContainer`: `case playingSnakes(SnakesLocalMatch)`, `private(set) var savedSnakes: SnakesSave?`, `func startSnakesBot(computers: Int, map: SnakesMapChoice)`(무작위는 여기서 `Snakes.MapID.allCases`에서 한 번 뽑는다, 씨앗은 `-snakesSeed <n>`이 있으면 그 값), `func resumeSnakes()`, `func snakesAgain()`(같은 컴퓨터 수·같은 맵). 가위바위보 손·시간·즉시 컴퓨터는 섯다와 같은 `openingHand`(`-openingComputerHand`)·`openingTiming`·`instantComputer`(참이면 `rollDelay = 0...0`)를 쓴다.
- 흐름(빌더가 정할 수 없는 것): 새 경기는 만들 때 `rewards.begin(computers:)`로 표를 받고 가위바위보로 선·방향이 정해지면 `Snakes.start(map:players:first:clockwise:seed:)`로 판을 열어 그때부터 굴림마다 저장한다(가위바위보 중에는 저장하지 않는다). 팝업을 닫기(`.dismissIntro`) 전에는 아무도 굴리지 않고, 닫으면 `introSeen`을 저장한다. 컴퓨터 차례면 화면 재생 알림(없으면 `presentationTimeout`)과 `rollDelay` 뒤 `Snakes.roll`하고 사람 차례나 판 끝까지 이어 간다. `.roll`은 내 차례이고 `canRoll`일 때만 `Snakes.roll`이다. `winner == 0`이면 이김(보상 청구, 서버가 거절하면 `began + minimumClaimAge`에 다시), 컴퓨터가 이기면 짐, `.leave`는 짐이고, 끝나면 저장을 지우고 `result`에 `SnakesSession.ranking`을 담는다. 새 뱀주사위 경기는 `MatchStore`·섯다 저장을 지우고, 다른 컴퓨터 판의 표를 받는 `beginComputerTicket`과 `startSeotdaBot`은 뱀주사위 저장을 지운다. `SnakesPlayScreen`은 `SeotdaPlayScreen`(20b)처럼 `state == nil`이면 `openingLayer`(선·후)와 `MultiOpeningView`를 띄운다.
- [ ] **`SnakesLocalMatchTests` 쓰기**(`FakeSnakesRewards`는 섯다 가짜 꼴로 `paid = 5_000`, `rollDelay = 0...0`, `presentationTimeout = .milliseconds(5)`, 원하는 눈이 나오는 씨앗은 시험 도우미가 `Snakes.dice`로 찾는다): `새_경기는_가위바위보_뒤에_판을_연다`(컴퓨터 하나·이기는 손 → 좌석 2·모두 1칸·선이 이긴 사람, 셋 → 여럿 가위바위보, `begun == [3]`, 가위바위보 전 저장 없음), `컴퓨터는_팝업을_닫은_뒤_내_차례까지_굴린다`(선이 컴퓨터, 팝업 전 `rolls == 0`, 닫은 뒤 재생 알림 없이 `currentSeat == 0 || winner != nil`), `사람은_자기_차례에만_굴린다`, `이어하기는_같은_판이고_보상은_한번`(더블 도중 저장 → 같은 상태·맵·`introSeen`, 이긴 뒤 `finished == [true]` 한 번, 저장 지움), `시작_팝업은_첫_굴림_전에만_다시_뜬다`, `컴퓨터가_먼저_닿으면_지고_청구하지_않는다`, `빨리_이겨도_최소_시간_뒤_보상을_보인다`(`tooEarlyUntil`을 0.3초 뒤로, `minimumClaimAge = 0.4` → `result.reward == 5000`, `retried == 1`), `나가기는_보상_없이_짐`. 실패 → 구현 → 통과.
- [ ] **`AppContainerTests`·`WalletStoreTests` 더하기:** `뱀주사위와_다른_컴퓨터_판은_서로의_저장을_지운다`(뱀주사위 저장을 둔 뒤 `startMatgoBot` → 지워짐, 요트 `MatchStore`·섯다 저장을 둔 뒤 `startSnakesBot` → 둘 다 지워짐), `무작위_맵은_만들_때_정한다`(`.random` → `match.map`이 다섯 가운데 하나이고 판의 `map`과 같음), `뱀주사위_표는_컴퓨터_수를_단계_자리에_보낸다`(가짜 백엔드가 `("snakes", "2")`를 받음), `뱀주사위_보상_줄은_컴퓨터_수로_읽는다`(`kind .bot`·`game "snakes"`·`level "2"` → "뱀주사위 컴퓨터 2명 승리", 다른 게임의 줄은 그대로). 실패 → 구현 → 통과.
- [ ] **앱 연결:** 허브 뱀주사위 칸 → 메뉴(자리 화면에 컴퓨터 수·맵 고르기 임시 단추) → 가위바위보 → 판(자리 판 화면은 모형 값을 글로만 보이고 굴리기·팝업 닫기·나가기 단추를 둔다) → 결과, 앱 재시작 뒤 이어 하기, `-resetState`가 뱀주사위 저장도 지움. `xcodegen generate` 뒤 `xcodebuild -project YachtDice.xcodeproj -scheme YachtDice -destination id=64A5E02A-510C-4E97-AFF0-5BB8AFA368EB -derivedDataPath /private/tmp/claude-p21a -only-testing:YachtDiceTests test` 통과. 커밋 `feat(snakes): 기기 안 뱀주사위 판을 돌리고 앱과 지갑에 잇는다`.

### Task 6: 합치기·검토·출시 준비

- [ ] Codex 가지(`feat/p21a-snakes-ui`)를 합치고 `SnakesMenuScreen`·`SnakesPlayScreen`의 자리 화면을 `SnakesMenu`·`SnakesTableView`·`SnakesGuideView`로 바꿔 `SnakesLocalMatch`에 잇는다(`onPresented` → `didFinishPresenting`, `onAgain` → `snakesAgain`). `GameCore` 패키지·SQL 전체·단위·`SnakesUITests`·`MenuUITests`·`SeotdaUITests`·`MatgoUITests`를 07101F69(17 Pro)와 357F3E9E(17e)에서 돌리고, 시뮬레이터에서 다섯 맵으로 메뉴 → 가위바위보 → 팝업 → 굴림·더블·특수 규칙 → 결과를 한 번씩 끝까지 해 본다.
- [ ] 가지 전체 최종 검토(가장 좋은 모델) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 출시 전 사용자 확인: 운영 반영(`20261112_snakes_bot.sql`), main 합치기, 다음 빌드 번호로 올리기(`DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer`, `ASC_KEY_PATH="$PWD/Tools/Release/keys/AuthKey_P5KWZAUGDH.p8" ASC_KEY_ID=P5KWZAUGDH`로 `Tools/Release/upload.sh`), TestFlight 빌드의 실기기 17e에서 다섯 맵의 60fps 확인.

## 이 계획에서 정한 것(사용자가 바꿀 수 있다)

1. 모든 말은 판 밖 출발 칸 없이 1칸에서 함께 출발한다(시안의 시작 칸).
2. `bot_tickets`는 열을 늘리지 않고 뱀주사위만 `level`에 컴퓨터 수 `'1'`·`'2'`·`'3'`을 적으며, 금액은 5,000원 × 컴퓨터 수다.
3. 뱀주사위 최소 진행 시간은 30초다(가장 빠른 판은 내 굴림 네 번이고, 두 사람 판의 아래 5%도 굴림 19번이라 정직한 판은 거의 걸리지 않으며 걸려도 앱이 31초 뒤 다시 청구한다).
4. 시작 팝업은 가위바위보 뒤 첫 굴림 전에 뜨고, 닫기 전에는 컴퓨터도 굴리지 않는다.
5. 컴퓨터는 화면 재생이 끝난 뒤 0.4–0.8초 쉬고 굴리며, 재생 알림이 12초 없으면 이어 간다.
6. 무작위 맵은 경기를 만들 때 정하고 이어 하기·한 판 더도 그 맵이다. 메뉴 기본값은 컴퓨터 1명·구름 정글짐이다.
7. 결과는 10-29 결과 시안 A(이긴 사람 1등, 나머지는 끝난 칸 순, 같은 칸 공동)다.
8. 소리는 판에서 쓰는 26개를 옮기고, 비교용 `rollB`·`rollC`·`reference`와 맵 발걸음에 밀린 공통 `step`은 옮기지 않는다.
9. 설계의 연쇄 없음 규칙대로 공방 56에서 컨베이어로 58에 서도 58의 톱니 승강기를 타지 않고, 파도로 28·37·66·71에 밀려도 그 길을 타지 않는다.
