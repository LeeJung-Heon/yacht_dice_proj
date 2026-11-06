# P21b 뱀주사위게임 온라인 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 방장이 고른 맵(무작위 포함)과 판돈으로 2–4인 뱀주사위 방을 열어 서버가 굴린 눈으로 사람과 서버 컴퓨터가 섞인 판을 두고, 끝나는 순간 사람 가운데 가장 앞선 사람이 나머지 사람(나간 사람 포함)의 판돈을 받는다.

**Architecture:** 숨길 정보가 없어 판 상태(씨앗을 뺀 `SnakesWire.State`)를 `matches.log.snakes`에 두고 앱은 `snakes_roll`만 보내며 눈은 서버가 정한다. 서버 판정은 21a 엔진 `Snakes`(나가기·컴퓨터 좌석·순위를 더한다)를 plpgsql로 옮겨 기준 수열 `Tools/SQLTests/snakes_vectors.json`으로 맞추고, 행·가위바위보·시계는 섯다 20b, 돈은 기존 `settle_pay`·`settle_ranked`, 앱은 새 세션 `SnakesOnlineMatch`다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, XcodeGen, Supabase Postgres(plpgsql) 마이그레이션 둘, Deno.

**Spec:** `docs/superpowers/specs/2026-11-06-p21-snakes-design.md`("결정한 것 — 대전 방식·돈·맵 고르기·주사위와 말", "정해야 할 것"의 판돈과 정산, "하면 안 되는 것"). 앞 계획은 `…/plans/2026-11-06-p21a-snakes-computer.md`, 본보기는 `…/plans/2026-11-06-p20b-seotda-online.md`와 그 원장(`/Users/leejungheon/orca/workspaces/yacht_dice_proj/p20b-seotda/.superpowers/sdd/2026-11-06-p20b-seotda-online/progress.md`의 `Final:` 줄, 아래 "20b 결함")이다.

**가지:** 워크트리 `/Users/leejungheon/orca/workspaces/yacht_dice_proj/p21b-snakes`, 가지 `feat/p21b-snakes`를 `feat/p21a-snakes` 끝에서 가르고, 21a가 Codex 화면을 합치면 `feat/p21a-snakes`를, 21a가 main에 들어가면 main을 합친다.

**실행:** 직접 구현(executing-plans), 화면은 Codex 지시문.

## Global Constraints

- 규칙은 21a 엔진(`Snakes.rulesVersion = 1`) 그대로이고, 맵 ID는 `Snakes.MapID` rawValue(`gym`·`ice`·`pool`·`workshop`·`moon`), 무작위는 `random`이다.
- 판돈은 1만·5만·10만·50만 원(`StakeRules.stakes`, 서버 `stake_allowed` 기본 갈래)이고, 앉고 준비하려면 쓸 수 있는 돈이 판돈 이상이어야 하며, 시작할 때 사람마다 판돈 그대로 묶고 컴퓨터는 묶지도 받지도 않는다.
- 판이 끝나면(누가 100칸에 정확히 닿거나 사람이 하나만 남으면) 그 쓰기에서 사람 순위 1등(동률이면 모두)이 사람 판돈 합(나간 사람 몫 포함)을 똑같이 나눈다. 컴퓨터가 이기면 칸이 가장 높은 사람이 1등이고, 사람끼리의 돈 합은 늘 0이며 누구도 판돈보다 많이 잃지 않는다.
- 앱은 눈을 보내지 못하고 `snakes_roll(p_match, p_revision)`만 보내며, 뱀주사위 판 행을 만들거나 `log`·`event_count`·`turn_seat`·`status`·`winner_seat`·`totals`·`throws`를 바꾸면 `'server owned match'`다.
- 시계는 한 차례 30,000ms(`turn_limit_ms` 기본값)이고, 넘기면 서버가 대신 굴려 놓침을 세며(더블이면 같은 사람에게 새 30초, 놓침은 이어짐), 세 번 이어 넘기면 나간다. 자리 비움 25초·몫 300초·끊김은 P15·18b 규칙이고 판을 연 뒤에는 무효가 없다.
- 예전 앱(빌드 ≤28)을 깨지 않는다: 기존 RPC에는 기본값 있는 인자만 더하고, `p_rules_versions`에 `snakes: 1`이 없으면 뱀주사위 방을 만들거나 앉지 못하며, 예전 꼴 `my_invites`에는 뱀주사위 초대가 없고, 21a 저장은 그대로 읽힌다.
- 마이그레이션은 `supabase/migrations/20261113_snakes_engine.sql`·`20261114_snakes_online.sql`이고(main의 마지막이 `20261112`보다 뒤면 그다음 날짜로 이름만 바꾼다), 서버 함수는 Task에 적은 저장소 직전 정의 위에서 고치며 운영 반영 전에 그 운영 `md5(prosrc)`가 같은지 본다.
- 화면은 Codex가 메인 저장소의 `.superpowers/design-fix/CODEX-snakes-online.md`(커밋하지 않음)로 받고 화면 글자는 이름·돈·칸·남은 초·단추 이름만이다. Claude의 앱 시험은 64A5E02A(`-derivedDataPath /private/tmp/claude-p21b`), Codex는 07101F69·357F3E9E다.
- 운영 DB 반영, notify-turn 배포, Game Center `wins.snakes`, TestFlight 업로드는 사용자 승인 뒤에 하고, 업로드는 `DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer ASC_KEY_PATH="$PWD/Tools/Release/keys/AuthKey_P5KWZAUGDH.p8" ASC_KEY_ID=P5KWZAUGDH DEVELOPMENT_TEAM=9P8KX3RJRR Tools/Release/upload.sh`이며 비밀 키는 커밋하거나 출력하지 않는다.

## Review Focus

1. 컴퓨터가 먼저 닿고 사람 1등 둘이 같은 칸이며 나간 사람도 있으면 둘이 나간 몫까지 똑같이 나누고 합이 0이다 — Task 8 `test_컴퓨터가_이기고_사람_1등이_같은_칸이면_나간_사람_판돈까지_똑같이_나눈다`.
2. 사람이 하나만 남으면 컴퓨터가 앞서 있어도 곧바로 끝나 그 사람이 모든 판돈을 받는다 — Task 1·Task 8의 `…사람이_하나_남으면_컴퓨터가_있어도…`.
3. 쓰기 하나에 굴림이 여럿 담기고 화면이 쓰기를 건너뛰어도 순서대로 재생하며 여덟보다 많이 놓치면 최신 칸에 놓는다 — Task 11 `놓친_쓰기의…`·`여덟_쓰기보다…`.
4. 대신 굴린 눈이 더블이어도 놓침이 지워지지 않아 세 번째에 나간다 — Task 8 `test_대신_굴린_더블은_같은_사람에게_새_30초를_주고_놓침을_이어_센다`.
5. 빌드 28(21a)은 온라인 방에 앉거나 초대를 받지 못하고 그 저장은 21b에서 이어진다 — Task 6 `test_예전_앱은…`, Task 1 `빌드28_저장을_읽는다`.

## 이 계획에서 정한 것 (사용자 확인용, 실행 때 Ruling으로 옮긴다)

1. 숨길 것이 없어 비밀 표 없이 판 상태를 `matches.log.snakes`에 두고, 쓰기마다의 사건은 앱이 읽지 못하는 기록 표 `snakes_writes`에 남겨 서버 눈 기록과 놓친 쓰기 재생(최근 여덟, 그보다 많이 놓치면 마지막 쓰기만 — 20b Ruling)에 쓴다.
2. 눈은 굴림마다 서버가 `gen_random_bytes`로 정하고 SplitMix64는 서버로 옮기지 않는다. 씨앗이 없어야 앞으로의 눈을 누구도 미리 계산하지 못하고, 같은 엔진임은 기준 수열의 눈을 SQL이 같은 순서로 넣어 증명하며, 시험은 `yacht.snakes_dice`로 눈을 정한다.
3. 행 모양은 20b와 같다: 사람 둘·자리 둘은 2좌석 행(방장 0·손님 1, P15 가위바위보), 자리 셋·넷에 사람 둘 이상은 N좌석 행(여럿 가위바위보), 사람 하나는 기기 안 판(돈·보상 없음)이다.
4. 맵은 방을 만들 때 `rooms.snakes_map`에 적고 바꾸지 않으며, 무작위는 시작하는 순간 서버가 정해 `log.map`에 적으므로 대기실은 "무작위"로 보이고 다음 판은 다시 뽑는다.
5. 사람 1등이 여럿이면 `settle_ranked`대로 똑같이 나누고(이때 사람이 셋 이하라 늘 나누어 떨어진다), 사람이 모두 같은 순위면 모두 돌려받고 전적은 비김이다.
6. 판을 연 뒤 나간 사람(스스로·세 번 놓침·자리 비움 소진·계정 삭제)은 엔진에서도 나가 말이 빠지고 순위는 남은 좌석 아래(늦게 나갈수록 위)다. N좌석은 나가는 쓰기에서 묶음을 판으로 옮겨(`seats[].forfeit`) `loss` 줄을 곧바로 남겨 결과 카드가 기다리지 않고, 2좌석은 남은 사람이 곧바로 이긴다.
7. 사람이 하나만 남으면 컴퓨터가 있어도 끝나 그 사람이 1등이고(18b·20b의 'last'), 엔진이 `State.bots`로 이를 알아 `.lastStanding`으로 끝내므로 기준 수열이 이 끝도 덮는다.
8. 판의 시작은 서버가 판을 연 순간이다. 그 전에 깨지면 무효이고, 그 뒤에는 첫 굴림 전이어도 나가면 판돈을 잃으며, 모두 자리를 비워도 무효가 아니라 몫이 다한 사람이 나간다(20b 결함).
9. 서버 컴퓨터는 같은 쓰기 안에서 사람 차례나 판 끝까지 이어 굴리고, 판의 이름은 21a처럼 "컴퓨터" 또는 좌석 순 "컴퓨터 1"…이며, 방에는 `normal`로 앉히고 대기실은 "컴퓨터"로만 보인다.
10. 시작 팝업은 기기마다 띄우고 서버는 기다리지 않는다. 처음 받은 판에 굴림이 없었으면 닫을 때까지 두고 그동안 내 굴리기가 꺼지며, 첫 차례의 30초는 판을 연 순간부터 돈다.
11. 전적과 `wins.snakes`는 기존 일반 경로(2좌석 `winner_seat`, N좌석 `seats[].rank`)로 세고, 끝난 쓰기가 `seats[].rank`를 엔진 순위로, `winner_seat`을 엔진의 이긴 좌석(컴퓨터일 수 있다)으로 채운다.

---

### Task 1: 엔진 보강 — 나가기·컴퓨터 좌석·남은 사람·순위

**Files:** Modify `Packages/GameCore/Sources/GameCore/Snakes.swift`, `SnakesTurn.swift`, Create `Packages/GameCore/Tests/GameCoreTests/SnakesOnlineRulesTests.swift`

**Interfaces:**
- Produces: `Snakes.State.bots: [Bool]?`(컴퓨터 좌석)·`left: [Int]?`(나간 좌석을 나간 차례대로, 옵셔널이라 21a 저장이 읽힌다), `Snakes.start(…, seed:, bots: [Bool]? = nil)`, 사건 `.left(seat:)`·`.lastStanding(seat:)`, `Snakes.active(_:) -> [Int]`(`order`에서 나간 좌석을 뺌), `Snakes.leave(_ seat: Int, from s: State) -> State`, `Snakes.ranks(_:) -> [Int]`.
- 나가기: 끝난 판·이미 나간 좌석·없는 좌석이면 그대로이고, 아니면 `events = [.left(seat)]`로 `left`에 더한다. 남은 사람(`bots`가 있으면 사람 좌석만, 없으면 모든 좌석)이 하나 이하면 그 좌석(없으면 `active` 첫 좌석)을 `winner`로 두어 `.lastStanding`·`turn = nil`로 끝내고, 아니고 그의 차례였으면 더블이 아닌 굴림처럼 넘긴다. 다음 차례는 `active`에서 지금 좌석 다음이고 그 `order` 자리가 지금보다 앞이거나 같으면 바퀴가 끝난 것(`.roundEnded`·파도)이며, 굴림도 이 규칙을 쓰고(아무도 나가지 않으면 21a와 같다) 겹침·파도는 나간 말을 세지 않는다.
- 순위: 이긴 사람 1등, 남은 다른 좌석은 1 + (이긴 사람이 있으면 1) + (이긴 사람 밖에서 칸이 더 높은 남은 좌석 수), `left`의 i번째(0부터)는 `players − i`등이다(18b `group_drop_row`와 같다).

- [ ] 메인 저장소에서 `git worktree add <머리말의 워크트리> -b feat/p21b-snakes feat/p21a-snakes`, 원장 `.superpowers/sdd/2026-11-06-p21b-snakes-online/progress.md`.
- [ ] `SnakesOnlineRulesTests`(정글짐·선 0·시계 방향, `(a,b)`는 `Dice(a, b)`):
  - `나간_좌석은_차례를_건너뛴다`(3인 차례 0에서 `leave(1)` → `[.left(1)]`·`turn == 0`, 좌석 0의 (1,2) 뒤 `.turn(2)`), `차례에_나가면_다음_남은_좌석으로_넘어간다`(`turn = 1`, `leave(1)` → `[.left(1), .turn(2)]`), `선이_나가도_바퀴를_센다`(3인 `turn = 1`에서 `leave(0)`, 좌석 1의 (1,2) 뒤 `.roundEnded` 없음, 좌석 2의 (1,2) 뒤 `.roundEnded(1)`·`.turn(1)`).
  - `차례에_나가_바퀴가_끝나면_파도도_치고_나간_말은_밀리지_않는다`: 물놀이장 3인 `rounds = 2`·`turn = 2`·`[24, 50, 30]`, `leave(2)` → `[.left(2), .roundEnded(3), .wave([Push(0, 24, 23)]), .turn(0)]`.
  - `나간_말은_겹침에서_빠진다`: `[3, 5, 5]`에서 좌석 2가 나간 뒤 좌석 0의 (1,1) → `.stacked(cell: 5, seats: [0, 1])`.
  - `사람이_하나_남으면_컴퓨터가_있어도_그_사람이_남아_이긴다`: 4인 `bots [false, true, false, true]`·`[30, 80, 20, 90]`·`turn = 1`, `leave(2)` → `[.left(2), .lastStanding(0)]`, `turn == nil`, 뒤의 `apply`·`leave`는 그대로, `ranks == [1, 3, 4, 2]`. `컴퓨터_좌석을_모르면_마지막_한_좌석이_이긴다`(2인 `leave(0)` → `.lastStanding(1)`), `끝난_판이나_이미_나간_좌석의_나가기는_그대로다`.
  - `순위는_이긴_사람·칸·나간_차례로_매긴다`: `[100, 40, 40, 12]`·이긴 0 → `[1, 2, 2, 4]`, `[30, 55, 60, 9]`에서 3 → 2 순으로 나감 → `[2, 1, 3, 4]`.
  - `빌드28_저장을_읽는다`(21a 엔진의 3인 물놀이장 `SnakesSave` JSON 문자열을 읽어 sortedKeys로 다시 쓰면 같다), `무작위_판에_나가기가_섞여도_불변식을_지킨다`(다섯 맵 × 2–4인 × 씨앗 40, 굴림마다 1/30로 사람이 나가도 나간 좌석은 차례를 받지 않고 1등은 이긴 사람뿐이다).
- [ ] 실패를 본다(`swift test --package-path Packages/GameCore --filter SnakesOnlineRules`) → 구현 → 21a 시험과 함께 통과. 커밋 `feat(snakes): 나가기·컴퓨터 좌석·남은 사람의 이김·순위를 엔진에 더한다`.

### Task 2: 전송 형식과 기준 수열

**Files:** Create `Packages/GameCore/Sources/GameCore/SnakesWire.swift`, `Packages/GameCore/Tests/GameCoreTests/SnakesWireTests.swift`, `SnakesVectorTests.swift`, `Tools/SQLTests/snakes_vectors.json`(생성물)

**Interfaces:**(모두 `Codable, Equatable, Sendable`, nil은 키를 빼서 서버가 Swift 자동 열거형 모양에 묶이지 않는다)
- `SnakesWire.Event { type: String; seat: Int?; dice: Snakes.Dice?; path: [Int]?; from: Int?; to: Int?; cell: Int?; seats: [Int]?; round: Int?; pushes: [Snakes.Push]? }`, `init(_ e: Snakes.Event)`, `var event: Snakes.Event?`. `type`은 Swift 사건 이름 그대로(`iceSlid`·`roundEnded`·`lastStanding` 꼴)다.
- `SnakesWire.State`는 엔진 상태에서 `rng`만 뺀 같은 이름의 필드이고 `init(_ s: Snakes.State)`·`func state(rng: UInt64 = 0) -> Snakes.State?`를 두며, 서버 `log.snakes`이자 앱의 view다.
- 기준 수열: `{ rulesVersion: 1, maps: [{id, ups: [[from, to]], downs, iceRuns, water: [[lo, hi]], conveyors, craters}], walks: [{from, steps, path}], games: [{name, map, players, first, clockwise, bots, initial, steps: [{seat, dice?, leave?, state, ranks}]}] }`. `walks`는 출발 90–99 × 2–12 전부와 그 아래 무작위 40개다.

- [ ] `SnakesWireTests`: 사건 열여섯 왕복, sortedKeys 모양(`.rolled(seat: 1, dice: Dice(2, 3))` → `{"dice":{"a":2,"b":3},"seat":1,"type":"rolled"}`, `.wave(pushes: [Push(0, 24, 23)])` → `{"pushes":[{"from":24,"seat":0,"to":23}],"type":"wave"}`), 상태 JSON에 `rng` 키 없음, `State(s).state(rng: s.rng) == s`. 실패 → 구현 → 통과. 커밋.
- [ ] `SnakesVectorTests`: 씨앗 1부터 맵(씨앗 % 5)·좌석 수·선·방향·컴퓨터 좌석을 씨앗으로 정해 `Snakes.roll`로 끝까지 두되 굴림마다 1/40로 사람 하나가 `leave`하고 굴림 걸음에 눈을 `dice`로 적는다(판 이름 `seed-<n>`). 특징 `two_seats·three_seats·four_seats·counterclockwise·climb·descend·bounce·bounce_then_path·double·double_chain3·exact_win·double_win·stacked·ice_slide·ice_slide_path·ice_end_stop·wave_push·wave_empty·conveyor·conveyor_skips_path·crater·path_onto_crater·computer_wins·leave_on_turn·leave_off_turn·leave_first_seat·leave_ends_round·last_standing_with_bots·last_standing_humans`를 모두 덮을 때까지 모으고(최대 20,000판, 고르는 판 30판 이하) 못 덮으면 빠진 이름으로 실패한다. 저장소 파일과 같아야 통과하고 `SNAKES_WRITE_VECTORS=1`이면 쓴다(한 줄 sortedKeys, 경로는 `#filePath`로 찾는다). 커밋 `feat(snakes): 뱀주사위 전송 형식과 서버 기준 수열을 둔다`.

Run: `swift test --package-path Packages/GameCore` → 모두 통과.

### Task 3: 앱 모형 계약·고정 장면·방 모형

**Files:** Modify `App/Games/Snakes/SnakesTableModel.swift`, `SnakesSession.swift`, `SnakesTableModel+Fixtures.swift`, `App/Online/Room.swift`, `RoomStore.swift`, `RoomFixture.swift`, Test `Tests/YachtDiceTests/SnakesSessionTests.swift`, `SnakesFixtureTests.swift`, `RoomStoreTests.swift`, `StakeRulesTests.swift`

**Interfaces:**
- Produces: `SnakesTableModel.Seat.left: Bool`, `online: Online?`(`Online { stake: Int; present: [Int: Bool] }`), `Result.net: Int?`(온라인만, 받은 돈 − 판돈), `struct SnakesClockReading { let turn: (Int) -> OpeningSession.Countdown?; let away: (Int) -> OpeningSession.Countdown? }`, `SnakesSession.model(view: SnakesWire.State, mySeat:, players:, introSeen:, result:, online:)`(같은 상태의 `model(_ state:…)`와 online만 다르다), `Snakes.ranks`로 매기는 `SnakesSession.ranking`(21a 시험 그대로 통과), `SnakesMapChoice.init?(wire:)`·`wire`, `RoomState`·`LobbyRoom`·`RoomInvite`의 `snakesMap: String? = nil`, `RoomSeat.displayName(for game: GameID?)`(뱀주사위 컴퓨터는 "컴퓨터"), `RoomBackend.createRoom(…, snakesMap: String?)`·`RoomStore.create(…, snakesMap: SnakesMapChoice? = nil)`(값이 있을 때만 `p_snakes_map`).
- 고정 장면 `online-my-turn`(4인 나·컴퓨터 1·하늘·컴퓨터 2, 내 차례, 두 시계)·`online-away`(하늘 자리 비움)·`online-left`(하늘이 나감)·`online-leave`(나가기 확인, 판돈 1만 원)·`online-result-win`(net +2만 원)·`online-result-lost`(내가 나가 −1만 원)·`online-last`(`.lastStanding(0)`)를 엔진 상태로 만든다.
- [ ] 시험: `view로_만든_모형이_상태로_만든_모형과_같다`(기준 수열 걸음·좌석마다), `나간_좌석은_left이고_차례가_아니다`, 새 장면 일곱, `방_상태와_로비·초대의_맵을_읽는다`(키 있는·없는 JSON), `뱀주사위_컴퓨터_자리는_단계_없이_컴퓨터다`, `뱀주사위_방을_만들면_맵을_보낸다`(요트 방은 키 없음), `뱀주사위는_기본_판돈을_쓴다`. 실패 → 구현 → 통과. 커밋 `feat(snakes): 온라인 화면 모형 계약과 방의 맵·고정 장면을 둔다`.

Run: `xcodegen generate && xcodebuild -project YachtDice.xcodeproj -scheme YachtDice -destination id=64A5E02A-510C-4E97-AFF0-5BB8AFA368EB -derivedDataPath /private/tmp/claude-p21b -only-testing:YachtDiceTests test` → 통과(Task 10·11도 같다).

### Task 4: 온라인 화면 Codex 지시문

전제: 21a 화면(`feat/p21a-snakes-ui`)이 `feat/p21a-snakes`를 거쳐 이 가지에 들어왔다. 아직이면 Task 5–10을 먼저 하고, 합칠 때 `SnakesPlayback`·`SnakesSounds`의 분기에 `.left`·`.lastStanding` 자리를 연출 없이 두어 빌드를 잇는다.

- [ ] `CODEX-snakes-online.md`를 `CODEX-seotda-online.md` 꼴(한국어 보고·커밋, 질문은 "정한 것:", push·merge 없음)로 쓴다. 작업 공간은 이 시점에서 가른 워크트리 `/Users/leejungheon/orca/workspaces/yacht_dice_proj/p21b-snakes-ui`, 가지 `feat/p21b-snakes-ui`이고, `Packages/`·`supabase/`·`Tools/`·`App/Online/`·`AppContainer.swift`와 뱀주사위 모형·세션·판 세션·`SnakesScreen`은 읽기만 하며, 항목마다 커밋한다.
  1. **메뉴**: `SnakesMenu`의 `onOnline: (() -> Void)? = nil`이 있으면 다른 게임과 같은 모양의 `menu.snakes.online` 카드.
  2. **방의 맵**: `CreateRoomSheet`는 뱀주사위에서만 다섯 맵과 무작위(기본 정글짐, `create.snakesMap.<wire>`)를 고르고 만들기 콜백에 `_ snakesMap: SnakesMapChoice?`를 더해 `LobbyScreen`이 `rooms.create(…, snakesMap:)`로 넘긴다. `RoomCard`·`RoomScreen`·`InvitePopup`은 맵 이름(무작위면 "무작위", `room.snakesMap`)을 보이고, 뱀주사위 대기실은 단계 없이 `normal`로 앉히며 이름은 `RoomSeat.displayName(for:)`다.
  3. **온라인 꾸밈**: `SnakesTableView`의 `clock: SnakesClockReading? = nil`로 `.clockRing`·`.awayBadge`(`clock.turn.<seat>`·`clock.away.<seat>`)를 붙이고, 사람 명패의 접속 점(`snakes.seat.<n>.present`)과 나간 좌석의 흐린 명패·빠진 말(`snakes.seat.<n>.left`)을 둔다. 온라인 나가기 확인은 잃을 판돈(`snakes.leave.stake`)과 "나가기"(`snakes.leave.confirm`)·"계속"만, 온라인 결과는 손익(`snakes.result.net`)과 "대기실로"(`.leave`, `snakes.result.room`)만 둔다.
  4. **사건과 장면**: `.left`는 말이 사라지는 짧은 연출과 새 합성음 하나, `.lastStanding`은 `.won`과 같은 연출·소리이고, 한 모형에 온 컴퓨터 굴림 여럿은 순서대로 재생한 뒤 `onPresented()`를 한 번 부르며, `online-*` 일곱을 `-snakesFixture`로 띄운다. 디자인 규칙은 `CODEX-snakes-ui.md`와 같다.
  - 시험: `SnakesSoundTests`에 새 소리, `SnakesUITests`에 새 장면마다, `LobbyUITests`에 `menu.snakes.online` → 방 만들기의 맵 칩 여섯, AX5·17e 겹침 없음, 기존 UI 시험 통과(`-derivedDataPath /private/tmp/codex-snakes-online`), 보고에 로비·방 만들기·대기실·초대와 `online-*`의 L·AX5·17e 캡처.
- [ ] Orca로 Codex 터미널을 만들어 지시문을 보내고 감시를 띄워 끝남·허락에 스스로 대응하며 원장에 터미널 ID를 적는다.

### Task 5: 서버 판정·눈·맵 고르기 `20261113_snakes_engine.sql`

**Files:** Create `supabase/migrations/20261113_snakes_engine.sql`, `Tools/SQLTests/test_snakes_engine.py`

**Interfaces:**(모두 `set search_path = ''`, 앱 실행 권한 없음, JSON은 `SnakesWire`)
- `snakes_map(p_map text) returns jsonb`(기준 수열 `maps`와 같은 모양, 모르면 null), `snakes_walk(p_from, p_steps)`, `snakes_start(p_map text, p_players, p_first, p_clockwise boolean, p_bots jsonb)`, `snakes_apply(p_state jsonb, p_a, p_b)`(끝난 판이나 1–6 밖의 눈이면 그대로), `snakes_leave(p_state jsonb, p_seat)`, `snakes_current_seat(p_state)`, `snakes_ranks(p_state)`, `snakes_is_bot(p_state, p_seat)`(정수 인자는 `integer`, 반환은 jsonb·integer·boolean). 판정은 Swift 세 파일을 줄 단위로 옮기고 사건·배열 순서도 같게 둔다.
- `snakes_dice() returns jsonb`(`{a, b}`): `yacht.snakes_dice`(`[[a,b],…]`)가 비지 않았고 `session_user <> 'authenticator'`이면 첫 쌍을 꺼내 나머지를 되쓰고, 아니면 `extensions.gen_random_bytes(1)`을 252 미만이 나올 때까지 뽑아 `1 + b % 6`으로 두 눈을 정한다.
- `snakes_pick_map(p_choice text) returns text`: 다섯 맵은 그대로, `random`은 250 미만 바이트의 `b % 5`로 `MapID.allCases` 순서의 하나, 그 밖은 `'invalid map'`.
- [ ] `test_snakes_engine.py`(`test_seotda_engine.py` 도우미 꼴): `test_다섯_맵과_걸음이_엔진과_같다`, `test_판_시작과_굴림·나가기마다_같은_상태와_순위`, `test_끝난_판이나_1에서_6이_아닌_눈은_그대로다`, `test_서버_눈은_고르게_나온다`(6,000번에서 눈마다 800–1,200번), `test_앱_요청에서는_고정_눈을_무시한다`(authenticator 흉내 세션에 `(1,1)` 스무 쌍을 넣어도 스무 번이 모두 `(1,1)`이지 않다), `test_무작위_맵은_다섯_가운데_하나다`(500번에 다섯 모두), `test_판정_함수는_앱이_부를_수_없다`. 실패 → 구현 → 통과. 커밋 `feat(snakes): 서버 뱀주사위 판정·눈·맵 고르기를 둔다`.

Run: `PG_PORT=55481 Tools/SQLTests/run.sh test_snakes_engine.py` → `SQL TESTS PASS`.

### Task 6: 방·맵·예전 앱 막기·시작 (`20261114_snakes_online.sql` 1부)

**Files:** Create `supabase/migrations/20261114_snakes_online.sql`, `Tools/SQLTests/test_snakes_rooms.py`

**Interfaces:**(직전 정의: `create_room`·`room_take_seat`·`my_invites`·`start_room`·`matches_stake_hold`는 `20261111`, `room_state`는 `20261104`, `lobby_rooms`는 `20261107`)
- `matches_game_check`·`rooms_game_check`에 `snakes`(판돈 제약은 기본 갈래가 덮는다), `rooms.snakes_map text`와 `rooms_snakes_map_check check ((game = 'snakes') = (snakes_map is not null) and (snakes_map is null or snakes_map in ('gym','ice','pool','workshop','moon','random')))`.
- `snakes_room_check(p_game text, p_rules_versions jsonb) returns void`(뱀주사위 방에서 `snakes` 버전이 1이 아니면 `'rules version mismatch'`)를 `create_room`·`room_take_seat`가 부른다. `create_room`은 끝에 `p_snakes_map text default null`을 더해 다시 만들고(여섯 인자 함수는 지운다) 뱀주사위는 인원 2–4·맵이 다섯이나 `random`이 아니면 `'invalid map'`이며 다른 게임은 맵을 버린다.
- `room_state`·`lobby_rooms`·`my_invites` 항목에 `'snakesMap'`을 더하고, `my_invites`는 끝에 `p_snakes boolean default false`를 더해 다시 만들어(두 인자 함수는 지운다) 거짓이면 뱀주사위 초대를 뺀다.
- `start_room`: 사람 하나의 기기 판 응답에 뱀주사위면 `map: snakes_pick_map(r.snakes_map)`을 더하고, 사람이 둘 이상이면 `snakes_start_room(r public.rooms) returns jsonb`(`seotda_start_room` 꼴: 잔액 < 판돈이면 `'insufficient funds'`로 아무것도 묶지 않음, 2좌석 행은 방장 0·손님 1, N좌석 행은 방 자리 = 판 좌석과 결정 9의 이름, `log = {"rulesVersion":1,"map": …}`, 사람마다 `stake_take(.., r.stake)`)로 간다. `matches_stake_hold`는 뱀주사위를 건너뛴다.
- [ ] `test_snakes_rooms.py`: `test_뱀주사위_방은_판돈_넷과_인원_2–4이고_맵을_꼭_고른다`(2만 원·인원 5·맵 null·`'lava'`는 각 오류, 요트 방의 맵은 null), `test_방_상태·로비·초대에_맵이_실린다`, `test_예전_앱은_뱀주사위_방에_앉지_못하고_초대도_받지_않는다`(`seotda`까지만 있는 빌드 28 꼴 버전의 `create_room`·`join_room`·`respond_invite`는 `'rules version mismatch'`, 예전 세 꼴 `my_invites`에 초대 없음), `test_사람_둘·자리_둘은_2좌석_행이고_판돈만큼_묶는다`(`log` = `{"map":"ice","rulesVersion":1}`), `test_방장이_1번_자리인_2좌석_방도_판_좌석은_방장_0_손님_1이다`(20b 결함), `test_사람_둘·컴퓨터_둘은_N좌석_행이고_컴퓨터는_묶지_않는다`, `test_사람_하나면_기기_판이고_서버가_맵을_정해_준다`(자리 둘·정글짐 → `{kind:'bot', level:'normal', map:'gym'}`), `test_무작위_방은_시작할_때_맵을_정하고_방은_무작위로_남는다`, `test_시작_직전_잔액이_판돈보다_적으면_아무것도_묶지_않는다`. 실패 → 구현 → 통과. 커밋 `feat(snakes): 뱀주사위 방·맵·예전 앱 막기와 시작을 둔다`.

Run: `PG_PORT=55482 Tools/SQLTests/run.sh test_snakes_rooms.py test_lobby.py test_stakes.py test_rooms.py test_seotda_rooms.py test_matgo_rooms.py` → 통과.

### Task 7: 서버가 굴리는 판·컴퓨터 사슬·끝 정산 (`20261114` 2부)

**Files:** Modify `supabase/migrations/20261114_snakes_online.sql`, Create `Tools/SQLTests/test_snakes_online.py`

**Interfaces:**(직전 정의: `rps_choose_as`·`group_rps_choose`·`matches_stake_settle`은 `20261111`)
- 표 `snakes_writes(match_id uuid references matches on delete cascade, revision integer, events jsonb not null, at timestamptz default now(), primary key (match_id, revision))`(RLS, 앱 권한 없음), 트리거 `matches_guard_snakes`(`matches_guard_seotda`와 같은 열 목록).
- `snakes_bots(m public.matches) returns jsonb`, `snakes_bot_chain(p_state jsonb) returns jsonb`(컴퓨터 차례면 `snakes_dice()`로 사람 차례나 판 끝까지 이어 굴려 사건을 이어 붙임, 300번 상한).
- `snakes_write(p_match uuid, p_state jsonb, p_clock jsonb, p_mover integer, p_now timestamptz, p_drops jsonb default '[]')`(내부, `seotda_write` 꼴): `log.snakes`, `event_count + 1`, `snakes_writes` 행, `totals = positions`, `turn_seat`, 시계 step(차례 좌석에 새 30초, `moved = p_mover`, `started = true`), N좌석 drops의 `group_drop_row`. 엔진에 이긴 사람이 생기면 `finished`·`winner_seat = 엔진 winner`·N좌석 `seats[].rank = snakes_ranks`이고, 시계가 끝낸 쓰기는 부르는 쪽이 끝낸 좌석을 먼저 `snakes_leave`해 엔진도 끝나 있다.
- `snakes_begin(p_match uuid, p_first integer, p_clockwise boolean, p_now timestamptz)`을 `rps_choose_as`(시계 방향)·`group_rps_choose`(고른 방향)가 선을 정한 뒤 부르고, 그 전에는 `turn_seat`을 쓰지 않는다(두 함수의 맞고·섯다 목록에 `snakes`).
- `snakes_snapshot(p_match, p_seat)`(`{seat, revision, view, recent: 최근 여덟 쓰기 [{revision, events}] 오름차순}`), `snakes_seat(p_match)`(`'not a participant'`), authenticated용 `snakes_state(p_match uuid) returns jsonb`.
- `snakes_roll(p_match uuid, p_revision integer) returns jsonb`(authenticated)는 `seotda_move` 꼴로 `clock_tick_as` → `'match not playing'`·`'stale revision'`·`'not your turn'` → `snakes_apply(s, 눈)` → 사슬 → 접속 소식 → 쓰기 → 스냅숏이다.
- `matches_stake_settle`의 뱀주사위 갈래: `abandoned`면 `'refunded'`, `finished`면 2좌석 `settle_pay(winner_seat)`·N좌석 `settle_ranked`로 곧바로 남긴다(보고를 기다리지 않는다).
- [ ] `test_snakes_online.py`(판 상태가 필요하면 postgres로 `log.snakes`의 칸·차례를 고친다): `test_기준_수열을_서버_굴림으로_재생하면_쓰기마다_상태가_같다`(2좌석 판과 사람 셋·컴퓨터 하나 판의 선·방향을 맞추고 그 눈을 `yacht.snakes_dice`에 넣어 첫 나가기 전까지 두면 쓰기마다 `log->'snakes'`가 기준 `state`와 같다), `test_앱은_뱀주사위_판에_직접_쓰지_못한다`, `test_낡은_상태_번호·남의_차례·참가자_아님·열리기_전을_거절한다`, `test_컴퓨터는_사람_차례나_판_끝까지_이어_굴리고_한_번에_쓴다`, `test_더블이면_같은_사람에게_새_30초를_준다`, `test_상태_읽기는_최근_쓰기들의_사건을_함께_준다`(쓰기 셋 뒤 셋 오름차순, 열 번 뒤 여덟), `test_판이_끝나면_곧바로_정산한다`(2좌석 ±판돈, N좌석 사람이 100이면 모두 받고 컴퓨터 돈 줄 없음, 사람이 모두 같은 칸이면 `'refunded'`, 합 0·방은 대기로), `test_N좌석_끝은_엔진_순위를_좌석에_적고_전적이_사람_순위로_센다`. 실패 → 구현 → 통과. 커밋 `feat(snakes): 서버가 굴리는 뱀주사위 판과 컴퓨터 사슬·끝 정산을 둔다`.

Run: `PG_PORT=55483 Tools/SQLTests/run.sh test_snakes_online.py test_snakes_rooms.py test_p15_clock.py test_group.py` → 통과.

### Task 8: 시계·대신 굴리기·나가기·판돈 넘기기 (`20261114` 3부)

**Files:** Modify `supabase/migrations/20261114_snakes_online.sql`, Create `Tools/SQLTests/test_snakes_settle.py`

**Interfaces:**(직전 정의: `clock_tick_as`·`leave_match`·`match_money`는 `20261111`)
- `snakes_tick(p_match uuid, p_now timestamptz)`(`seotda_tick` 꼴, `clock_tick_as`가 판이 열린 뒤의 뱀주사위를 보낸다): (1) 시계에서 빠졌지만 엔진에서 나가지 않은 좌석(`group_leave_deleted` 등), tick의 drops, 판을 연 뒤 'void' 끝일 때 몫이 다한 좌석(2좌석은 남은 사람이 이기는 'away' 끝, N좌석은 그 좌석만 'away'), 2좌석 'timeout'·'away' 끝의 진 사람을 `snakes_leave`한다. (2) 마감을 새로 놓친 좌석이 아직 차례이면 `snakes_dice()`로 대신 굴린다. (3) 바뀌었으면 사슬 뒤 `p_mover => null`로 한 번 쓴다(새 30초는 붙고 놓침은 이어진다).
- `leave_match`: 판이 열린 뒤면 `snakes_leave` → 2좌석 시계 끝 `{reason:'away', winner: 1 − s}`, N좌석 `clock_drop(…, 'left', …, false)` → 사슬 → 쓰기이고, 가위바위보 중은 기존 무효 길이며, 2좌석 목록 두 곳(`'not a group match'`·시작 전 무효)에 `snakes`를 더한다.
- `snakes_forfeit(p_match uuid, p_seat integer)`(`snakes_write`가 판을 끝내는 update보다 먼저 부른다): 이번 쓰기로 빠진 N좌석 사람의 묶음을 지워 `seats[s].forfeit`에 옮기고 `wallet_entries`에 `'loss'`·−판돈·`opponent "(seat_count − 1)명과의 판"`을 남긴다(`settle_ranked`는 forfeit을 이미 판돈 합에 넣는다). `match_money`는 N좌석에서 부른 사람이 빠졌으면 판 도중이라도 그 줄로 `settled`를 준다.
- [ ] `test_snakes_settle.py`:
  - `test_마감을_넘기면_서버가_대신_굴리고_놓침을_센다`, `test_제때_굴리면_놓침이_0으로_돌아간다`.
  - `test_대신_굴린_더블은_같은_사람에게_새_30초를_주고_놓침을_이어_센다`: `yacht.snakes_dice = [[3,3],[3,3],[2,5]]`, 접속해 있으면서 굴리지 않는 사람의 마감을 세 번 넘기면 첫째·둘째 뒤 차례가 그 사람이고 새 30초이며 `misses`가 1·2, 셋째에 나간다(N좌석 `dropReason 'timeout'`, 2좌석은 상대가 이기는 'timeout' 끝).
  - `test_세_번_이어_놓친_사람은_나가고_판돈을_곧바로_잃는다`(`match_money`가 판 도중에도 `settled`), `test_차례_밖에서_나가면_말이_빠지고_차례는_그대로다`, `test_차례에_나가면_다음_남은_사람에게_간다`, `test_2좌석에서_나가면_남은_사람이_이긴다`, `test_사람이_하나_남으면_컴퓨터가_있어도_곧바로_끝나고_모든_판돈을_받는다`(사람 셋·컴퓨터 하나·1만 원, 둘이 나가면 남은 사람 +2만 원).
  - `test_컴퓨터가_이기고_사람_1등이_같은_칸이면_나간_사람_판돈까지_똑같이_나눈다`: 4좌석(사람 0·2·3, 컴퓨터 1)·1만 원에서 좌석 3이 나가 −1만 원, 칸 `[37, 98, 40, 12]`·차례 0·`yacht.snakes_dice = [[1,2],[1,1]]`이면 컴퓨터가 100에 닿고 좌석 0·2가 1만 5천 원씩 받아 +5천 원씩이며 합 0이다.
  - `test_가위바위보_중_나가기는_무효로_모두_돌려받는다`, `test_판을_연_뒤_첫_굴림_전에_나가도_판돈을_잃는다`, `test_판을_연_뒤에는_모두_자리를_비워도_무효가_아니고_몫이_다한_사람이_나간다`(20b 결함), `test_계정을_지운_사람은_엔진에서도_나가고_판돈은_1등에게_간다`.
- [ ] 실패 → 구현 → 통과. 커밋 `feat(snakes): 뱀주사위 시계·대신 굴리기·나가기와 판돈 넘기기를 둔다`.

Run: `PG_PORT=55484 Tools/SQLTests/run.sh` → 모든 SQL 시험 통과.

### Task 9: 차례 알림

- [ ] `supabase/functions/notify-turn/notification.ts`의 `gameNames`에 `snakes: "뱀주사위"`를 더하고 `notify_test.ts`에 시험(제목 `[뱀주사위] 차례가 돌아왔어요!`, `turn_seat`이 그대로인 더블 쓰기에는 알림 없음, 초대 본문의 이름 `뱀주사위`, 본문에 `log` 없음)을 쓴다. `deno test supabase/functions/notify-turn` 통과 뒤 커밋 `feat(snakes): 뱀주사위 차례·초대 알림 이름을 둔다`(배포는 Task 12).

### Task 10: 앱 방 연결 — 규칙 버전·초대·사람 하나 방

**Files:** Modify `App/Online/SupabaseService.swift`(`rulesVersions`에 `Snakes.id: Snakes.rulesVersion`, `initialLog`은 `{"rulesVersion":1}`), `App/Online/RoomStore.swift`(`my_invites`에 `p_snakes: true`), `App/Online/Room.swift`, `SnakesLocalMatch.swift`, `App/AppContainer.swift`, Test `RoomStoreTests`·`SnakesLocalMatchTests`·`AppContainerTests`

**Interfaces:**
- Produces: `RoomStartResponse.snakesBots(computers: Int, map: Snakes.MapID)`(`kind == "bot"`이고 `map`이 있을 때, `computers = bots?.count ?? 1`), `SnakesRewards.claims: Bool`(확장 기본값 참)과 `final class NoSnakesRewards: SnakesRewards`(`claims == false`면 `SnakesLocalMatch`가 다시 청구하지 않는다), `AppContainer.startRoomSnakesBot(computers: Int, map: Snakes.MapID)`(저장 묶음 `UserDefaults(suiteName: "snakes.room")`를 열 때마다 비우고 `NoSnakesRewards`로 연다). `startRoom`은 `.snakesBots`를 `roomGame = .snakes`와 함께 여기로 보내고, `snakesAgain()`은 방 판이면 같은 컴퓨터 수와 방의 맵(무작위면 다시 뽑음)으로 다시 연다.
- [ ] 시험: `뱀주사위_기기_판_응답은_컴퓨터_수와_맵을_준다`(`{kind:'bot', level:'normal', map:'ice'}` → `.snakesBots(1, .ice)`, `bots` 셋·`moon` → `.snakesBots(3, .moon)`), `초대는_뱀주사위까지_받는다`, `규칙_버전에_뱀주사위가_있다`, `보상_없는_판은_이겨도_기다리지_않고_끝난다`(`minimumClaimAge = 30`이어도 곧바로 `onFinished(true)`), `뱀주사위_방_컴퓨터_판은_서버가_정한_맵으로_보상_없이_연다`(`.snakesBots(2, .pool)` → `map == .pool`·이어 하기 저장 없음). 실패 → 구현 → 통과. 커밋 `feat(snakes): 뱀주사위 방의 규칙 버전·초대·사람 하나 판을 앱에 잇는다`.

### Task 11: 앱 연결 — 온라인 세션과 라우팅

**Files:** Create `App/Games/Snakes/SnakesOnlineMatch.swift`, `App/Online/SnakesBackend.swift`, `App/Online/FakeSnakesOnline.swift`, Modify `App/AppContainer.swift`, `App/YachtDiceApp.swift`, `App/Games/Snakes/SnakesScreen.swift`(`SnakesOnlineScreen`, 메뉴 `onOnline`), Test `Tests/YachtDiceTests/SnakesOnlineMatchTests.swift`, `Tests/YachtDiceUITests/SnakesOnlineUITests.swift`

**Interfaces:**
- Produces: `SnakesSnapshot`(`seat`·`revision`·`view: SnakesWire.State?`·`recent: [{revision, events}]?`), `SnakesBackendError`(`staleRevision`·`notYourTurn`·`notPlaying`), `protocol SnakesBackend: Sendable { roll(match:revision:) async throws -> SnakesSnapshot; state(match:) async throws -> SnakesSnapshot; openingDecided(first:clockwise:match:) async; left(match:) async }`(뒤 둘은 운영에서 빈 구현), `SupabaseSnakesBackend(client:)`, `actor InMemorySnakesServer(map:players:bots:seed:autoplay:)`(`attach(_:seat:)`·`begin(first:clockwise:)`·`backend(seat:)`, Swift 엔진과 `Snakes.dice(&rng)`로 컴퓨터·`autoplay` 좌석을 이어 굴리고 최근 여덟 쓰기를 준다), `SnakesOnlineMatch`(`SeotdaOnlineMatch`와 같은 init 인자에서 `held`를 빼고, 같은 이름 멤버에 `introSeen: Bool`을 더한다).
- 흐름: 뼈대는 `SeotdaOnlineMatch`(방송 revision·주기 읽기, `'stale revision'`·`'not your turn'`은 오류 없이 다시 읽기)다. 처음 받은 view의 `rolls`가 0이면 `introSeen = false`이고 온라인 `showsIntro`는 `!introSeen`이며, `.roll`은 내 차례·팝업 닫음·보내는 중 아님·시계 입력 가능일 때만 보낸다. 놓친 쓰기는 `recent`에서 이어 붙이고 가장 새 revision이 없으면 그 view의 사건만 둔다. 끝남은 `serverEnd`·엔진 `winner`·내 좌석의 `left`이고, 결과는 `settledNet`을 받은 뒤에만 `Result(won: net > 0, reward: nil, ranking:, net:)`이며, `.leave`는 끝나기 전이면 `leaveMatch`·`backend.left` 뒤 판 화면에 남는다. `launchSnakesOnline`은 섯다처럼 `wallet.track(…, serverEnded: true)`로 `settledNet`을 채우고, `openSupabaseMatch`는 `log.snakes`가 없으면 가위바위보부터 연다. `-fakeSnakesOnline`은 4인(나·컴퓨터 1·하늘·컴퓨터 2)·정글짐·선 0·씨앗 7·판돈 1만 원이다.
- [ ] `SnakesOnlineMatchTests`: `선이_정해지기_전에는_모형이_없고_가위바위보가_있다`, `굴리면_상태_번호와_칸이_바뀐다`, `staleRevisionRefetches`, `botChainPlaysAllEvents`, `놓친_쓰기의_사건을_차례대로_재생한다`, `여덟_쓰기보다_많이_놓치면_최신_칸에_놓는다`, `시작_팝업은_남이_굴려도_닫을_때까지_남는다`, `다시_연_판에는_시작_팝업이_없다`, `정산을_받기_전에는_결과가_없다`, `나가면_판_화면에_남아_잃은_판돈을_결과로_본다`(`settledNet = −10_000` → `net == −10_000`·`won == false`), `서버가_시간_초과로_끝내면_serverEnd를_들고_끝났다고_알린다`, `나가기는_leave_match로_보낸다`. 실패 → 구현 → 통과.
- [ ] Codex 가지를 합쳐 `SnakesOnlineScreen`을 `SeotdaOnlineScreen`처럼 짓고 메뉴와 방 만들기의 맵을 잇는다. `SnakesOnlineUITests`: `test_온라인_판에서_굴리면_서버가_컴퓨터와_상대를_이어_굴리고_다시_내_차례가_온다`(`snakes.intro.start` → `snakes.roll` → 다시 켜진 `snakes.roll`과 `clock.turn.0`), `test_온라인_판을_나가면_잃을_판돈을_보고_판_화면에_남는다`(`snakes.leave` → `snakes.leave.stake` → `snakes.leave.confirm` → 꺼진 `snakes.roll`과 남은 `snakes.table`). 단위 전체와 `SnakesUITests`·`SnakesOnlineUITests`·`LobbyUITests`·`SeotdaOnlineUITests`·`MatgoUITests`가 07101F69·357F3E9E에서 통과한다. 커밋 `feat(snakes): 온라인 뱀주사위 판을 앱에 잇는다`.

### Task 12: 합치기·검토·운영 확인·출시 준비

- [ ] main을 합치고 전체 시험을 돌리며, 시뮬레이터 두 대로 2인 방과 4인 방(컴퓨터 둘·무작위)을 끝까지 둔다.
- [ ] 가지 전체 최종 검토(가장 좋은 모델, Review Focus와 정한 것 포함) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 운영 확인 SQL `Tools/SQLTests/prodcheck/snakes_online.sql`을 `make_snakes_check.py`로 기준 수열의 첫 2좌석 판에서 만든다(섯다 확인 SQL 꼴): 계정 셋(새 앱 둘, 빌드 28 하나)과 판돈 5만 원 방으로 빌드 28의 막힘, 최대 여섯 쓰기의 칸이 기준과 같음, 차례인 사람이 나간 뒤의 정산(합 0·묶음 0), 직접 쓰기 막기를 보고 맨 끝 예외로 되돌린다. 로컬 실행기 `test_prodcheck_snakes.py`로 통과를 본다.
- [ ] 사용자 확인 뒤: Task 6–8에 적은 바꿀 함수 열셋의 운영 md5와 제약 이름 둘이 저장소 직전 정의와 같고 뱀주사위 객체가 없음을 확인 → (21a `20261112`가 운영에 없으면 그것까지) `20261113`·`20261114`를 한 트랜잭션으로 적용 → 운영 md5 = 저장소 마지막 정의 → 운영 확인 SQL → notify-turn 배포(`--use-docker`) → Game Center `wins.snakes`(뱀주사위 승수, 정수·높은 순·0–1,000,000, ko) → main 합치기 → 21a 다음 빌드 번호 → Xcode 27.1로 TestFlight 업로드.
