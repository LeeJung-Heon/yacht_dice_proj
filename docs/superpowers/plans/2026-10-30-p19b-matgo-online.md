# P19b 맞고 온라인 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 로비·대기실에서 2인 맞고 방을 열고, 서버가 섞고 나눠 쥔 패로 두며, 판이 끝나면 서버가 점수 × 점당 × 배수대로 곧바로 정산한다.

**Architecture:** 판의 원본은 서버의 비밀 표 `matgo_secrets`(전체 상태 JSON)에 두고, `matches.log.matgo`에는 공개 투영(view)만 둔다. 서버 판정은 Swift 엔진 `Matgo`를 plpgsql로 옮긴 함수 묶음이고, 두 엔진이 같은 답을 내는지는 Swift가 만든 기준 수열(`Tools/SQLTests/matgo_vectors.json`)을 SQL 시험이 수마다 재생해 맞춘다. 앱은 `matgo_move`·`matgo_hand` RPC와 행 방송만 쓰는 새 세션 `MatgoOnlineMatch`로 판을 그리며, 선공 가위바위보·시계·자리 비움은 지금의 `OpeningSession`·`MatchClockSession`을 그대로 붙인다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, XcodeGen, Supabase Postgres(plpgsql, pgcrypto) 마이그레이션 둘, Deno(notify-turn).

**Spec:** `docs/superpowers/specs/2026-10-30-p19-matgo-design.md`(“결정한 것 — 규칙”, “결정한 것 — 온라인 대전 (19b)”, “하면 안 되는 것”, “완료 기준”의 19b)

## Global Constraints

- 규칙은 19a 엔진 그대로다: `Matgo.rulesVersion = 1`, 패 ID는 `HwatuCard` rawValue(`01-gwang` 꼴), 고르기 선택지·흔들기 석 장·상대 피 순서는 `HwatuCard.allCases` 순서다. 나누기는 선에게 앞 10장, 후에게 다음 10장, 바닥 8장, 나머지 더미다(`Matgo.deal`).
- 점당은 1,000·5,000·10,000·50,000원이고, 앉기·준비·시작에는 쓸 수 있는 돈이 점당 × 20 이상이어야 하며, 시작할 때 사람마다 min(쓸 수 있는 돈, 점당 × 100)을 묶는다.
- 정산: 진 사람은 min(결과 점수 × 점당, 자기 묶음)을 내고 나머지 묶음은 돌려받는다. 나가기·시간 초과·자리 비움으로 서버가 끝낸 판은 점당 × 7 × 그때의 나가리 배수(묶음 한도 안), 첫 수 전에 깨진 판은 무효로 모두 돌려받는다. 결과 보고·다툼(P17) 단계를 거치지 않는다.
- 시계: 한 차례(내기와 그 차례의 고르기·국진·고/스톱까지) 90,000ms, 세 번째 연속 초과는 대신 두지 않고 시간 초과 패배, 자리 비움 25초·좌석당 300초와 무효는 P15 그대로다.
- 상대 손패와 더미 순서는 `matgo_secrets`에만 있고 `matches` 행·`log`·방송(`realtime.sent`)·notify-turn 본문·`matgo_hand`의 다른 좌석 결과·오류 문구 어디에도 나오지 않는다. 섞기는 `extensions.gen_random_bytes`이고 공개된 `opening.seed`를 쓰지 않는다.
- 앱은 맞고 판 행에 직접 쓰지 못한다(insert·log·event_count·turn_seat·status·winner_seat·totals·throws). 수는 `matgo_move(p_match, p_revision, p_move)`로만 보낸다.
- 예전 앱(빌드 ≤22)을 깨지 않는다: 기존 RPC 시그니처는 그대로 두거나 기본값 있는 인자만 더하고, `matgo` 규칙 버전을 보내지 않는 앱은 맞고 방에 앉지 못하며 인자 없는 `my_invites()`에는 맞고 초대가 없다.
- 화면 글자는 이름·돈·점수·초·장수·단추 이름만이고, 화면 작업은 Codex가 지시문 문서로 받는다. 엔진·서버·연결은 Claude가 한다.
- 운영 DB 반영, notify-turn 배포, TestFlight 업로드는 사용자 승인 뒤에 하고, 업로드는 `DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer`로 한다. 비밀 키는 커밋하거나 출력하지 않는다.

## Review Focus

1. 같은 수를 빠르게 두 번 보내거나 재접속 뒤 옛 revision으로 보낸 수는 두 번째가 `'stale revision'`으로 거절되고, 앱은 오류 문구 없이 최신 view와 손패를 다시 읽는다 — Task 5 `stale_revision`, Task 8 `staleRevisionRefetches`.
2. 내 차례에 앱이 꺼져 있는 동안 서버가 대신 두면, 돌아온 앱은 열려 있던 물음을 닫고 최신 판을 그린다 — Task 8 `substitutedTurnClosesPrompt`.
3. revision이 한 번에 여러 칸 뛰는 경우(대신 둔 수의 사슬, 나가리 재분배)에 서버는 사건을 이어 붙여 한 번에 쓰고 앱은 최신 view만 그린다 — Task 6 `substitute_chain_events`, Task 8 `revisionJumpShowsLatestNagari`.
4. 준비한 뒤 시작 전에 잔액이 바뀌면(다른 판·출석), 점당 × 20 미만은 `'insufficient funds'`로 아무것도 묶지 않고, 20배와 100배 사이면 그 잔액만 묶으며 정산이 그 묶음을 넘지 않는다 — Task 4 `start_rechecks_balance`, Task 6 `settle_capped_by_hold`.
5. 총통이 후에게 있는 판은 첫 물음의 `turn_seat`와 시계 actors가 후 좌석이고, 총통 월은 view에 없다 — Task 5 `chongtong_on_second_seat`.

## 계획에서 정한 것 (사용자 확인용, 실행 때 Ruling으로 옮긴다)

1. 점당은 새 열 없이 `rooms.stake`·`matches.stake`를 같이 쓰고, 맞고만 1천~5만 목록을 허용한다. 기존 판돈 트리거(`matches_stake_hold`·`matches_stake_settle`)는 맞고에서 맞고 전용 함수로 갈라진다.
2. 총통 물음의 view에는 누가 묻는지만 있고 월은 없다. 계속 치면 총통이 있었다는 사실은 상대가 알게 된다(물음을 기다리는 동안 차례가 그 사람에게 있으므로 피할 수 없다).
3. 시간 초과 대신 두기: 내기는 손패 가운데 판정 순서상 가장 앞 패(가장 낮은 월)를 흔들지 않고 내고, 폭탄 뒤 차례는 뒤집기, 바닥 고르기는 첫 선택지, 국진은 열끗(합법 수의 첫 번째), 고/스톱은 스톱, 총통은 계속이다.
4. 대신 둔 수가 한 차례에 여럿이면 사건을 이어 붙여 행 하나로 쓴다.
5. 시험용 고정 더미는 DB 설정 `yacht.matgo_decks`(48장 순서의 JSON 배열들)로 넣고, `session_user = 'authenticator'`(앱 요청)이면 무시한다. 운영 확인 SQL도 이 길로 정해진 판을 둔다.
6. 예전 앱 사용자에게 가는 맞고 초대 알림은 막지 않는다(서버는 받는 사람의 앱 버전을 모른다). 예전 앱은 알림을 눌러도 초대 목록에 맞고가 없다.
7. 온라인 나가기 확인 창은 잃을 돈 점당 × 7 × 나가리 배수를 보인다(묶음이 그보다 작으면 실제로는 묶음만큼 낸다).
8. 서버는 마이그레이션 둘로 나눈다: `20261106_matgo_engine.sql`(순수 판정), `20261107_matgo_online.sql`(표·방·RPC·시계·정산).

---

### Task 1: 전송 형식과 기준 수열 (Swift)

**Files:** Create `Packages/GameCore/Sources/GameCore/MatgoWire.swift`, `Packages/GameBots/Tests/GameBotsTests/MatgoVectorTests.swift`, `Tools/SQLTests/matgo_vectors.json`(생성물), Modify `Packages/GameCore/Sources/GameCore/Matgo.swift`, Test `Packages/GameCore/Tests/GameCoreTests/MatgoWireTests.swift`

**Interfaces:**
- Produces (모두 `Codable, Equatable, Sendable`, 키는 아래 이름 그대로, nil은 키를 뺀다):
  - `MatgoWire.Move { type: "play"|"bomb"|"flip"|"choose"|"gukjin"|"go"|"stop"|"chongtong"; card?; shake?; month?; asPi?; win? }`, `init(_ m: Matgo.Move)`, `var move: Matgo.Move?`(모르는 값이면 nil).
  - `MatgoWire.Phase { type: "chongtong"|"play"|"chooseFloor"|"gukjin"|"goStop"|"finished"; seat?; month?; played?; options?; winner?; chongtong? }`, `MatgoWire.Event { type: 사건 이름 그대로; seat?; from?; card?; cards?; month?; count?; multiplier? }`, `MatgoWire.Pending { stage: "played"|"flipped"|"gukjin"; played?; floorMatches?; target?; flipped?; steals; tookGukjin }`, `MatgoWire.Result { winner, base, goAdd, goMultiplier, multipliers: [String], nagari, chongtong, points }` — 각각 엔진 타입과 양방향 변환.
  - `MatgoWire.State { dealer, turn, hands, floor, deck, captured, gukjinAsPi, phase, goCount, goScore, shakes, bombs, drawOnly, ppeok, shown, nagari, events, pending?, result? }`(`rng` 없음, `result`는 끝난 판만), `init(_ s: Matgo.State)`.
  - `MatgoWire.View { dealer, turn, phase(총통이면 month 없음), floor, captured, gukjinAsPi, handCounts: [Int], deckCount, goCount, goScore, shakes, bombs, drawOnly, ppeok, shown, nagari, events, result? }`, `static func view(_ s: State) -> View`.
  - `Matgo.State.init(view: MatgoWire.View, hand: [HwatuCard], seat: Int)`: 그리기 전용 상태. 상대 손패와 더미 자리에는 장수만 맞춘 자리표(`.m01Gwang`)를 넣고, 내 총통 물음의 월은 내 손패에서 넉 장인 가장 낮은 월로 채운다. 이 상태에 수를 적용하지 않는다.
  - `Matgo.dealtOrder(_ s: State) -> [HwatuCard]` = `hands[dealer] + hands[1-dealer] + floor + deck`(나눈 직후 상태에만 쓴다).
- 기준 수열 파일: `{ rulesVersion: 1, cards: [{id, ord, month, kind, dan?}], games: [{ name, dealer, deck: [48], initial: State, steps: [{ seat, move, legalCount, redeal?: [48], state, view, scores: [Int, Int] }], result }] }`. `legalCount`는 수 직전 상태의 합법 수 개수, `redeal`은 그 수가 나가리를 낳았을 때 다음 판의 `dealtOrder`, `scores`는 수 뒤 `Matgo.score(..).total` 두 좌석이다.

- [ ] `MatgoWireTests`: 수 여덟 가지의 왕복, 단계 여섯·사건 열둘·`Pending` 세 단계의 왕복, `JSONEncoder(.sortedKeys)` 결과가 위 키 이름과 같음(예: `{"card":"03-gwang","shake":false,"type":"play"}`), view에 손패·더미 카드가 없고 `handCounts`·`deckCount`만 있음, 총통 view에 month 없음, 기준 판의 수마다 `State(view:hand:seat:)`로 만든 상태가 원래 상태와 `Matgo.score`·`Matgo.result`·`Matgo.stopPreview`·`currentSeat`가 같고 내 차례면 `legalMoves`도 같음, `deal(deck: dealtOrder(s))`가 같은 손패·바닥·더미. 실패를 본다 → 구현 → 통과. 커밋.
- [ ] `MatgoVectorTests`: 씨앗 1부터 차례로 두 좌석 모두 `MatgoBot.move(for:level:using:)`(씨앗마다 단계를 바꾼다)로 판을 끝까지 두되 총통·국진은 씨앗 난수 동전으로 골라, 아래 특징을 모두 덮을 때까지 판을 모으고(최대 20,000판, 고르는 판은 24판 이하) 못 덮으면 빠진 특징 이름으로 실패한다: 사건 `ppeok·jjok·ttadak·sseul·stolePi·shake·bomb·go·nagari`, 나가리 배수 2·4·8, 단계 `chongtong(win true/false)·chooseFloor(낸 패/뒤집은 패)·gukjin(true/false)`, 배수 `piBak·gwangBak·meongTta·shake·bomb·goBak`, 3고 이상, 더미가 빈 마지막 차례의 자동 스톱, 폭탄 뒤 `flip`. 생성 결과가 저장소의 `Tools/SQLTests/matgo_vectors.json`과 같아야 통과하고, `MATGO_WRITE_VECTORS=1`이면 파일을 쓴다(한 줄 JSON, sortedKeys). 실패를 본다 → 구현 → 파일 생성 → 통과. 커밋.

Run: `swift test --package-path Packages/GameCore && swift test --package-path Packages/GameBots` → 모두 통과.

### Task 2: 앱 점당 규칙과 Codex 지시문

**Files:** Create `App/Online/StakeRules.swift`, `.superpowers/design-fix/CODEX-matgo-online.md`, Modify `App/Online/RoomStore.swift`(살 수 있는 방 거르기), `App/Views/Lobby/InvitePopup.swift:32`(수락 조건), `App/Views/Lobby/CreateRoomSheet.swift:86`, Test `Tests/YachtDiceTests/StakeRulesTests.swift`

**Interfaces:**
- Produces: `enum StakeRules { static func options(for game: GameID) -> [Int]; static func defaultStake(for game: GameID, available: Int) -> Int; static func minimumBalance(for game: GameID, stake: Int) -> Int; static func maxHold(for game: GameID, stake: Int) -> Int? }` — 맞고는 `[1_000, 5_000, 10_000, 50_000]`·`stake × 20`·`stake × 100`, 다른 게임은 지금의 `StakePicker.stakeOptions`·`stake`·nil.

- [ ] `StakeRulesTests`: 맞고 선택지, 기본값(맞고는 `minimumBalance ≤ 쓸 수 있는 돈`인 가장 큰 점당이고 없으면 1,000원 — 쓸 수 있는 돈 15만이면 5,000원, 1만 9천이면 1,000원), 최소 잔액, 최대 묶음, 다른 게임은 지금 값(`StakePicker.defaultStake` 그대로). 실패 → 구현 → 거르기·수락·만들기 조건을 `minimumBalance`로 바꾸고 기존 로비 단위 시험 통과. 커밋.
- [ ] Codex 지시문을 쓰고 Orca의 Codex 터미널에 보낸다(가지 `feat/p19b-matgo-ui`, 워크트리 `p19b-matgo-ui`, 화면만, 엔진·서버·git 병합 금지). 계약:
  - 방 만들기·대기실 판돈 팝업·로비 상자·초대 팝업: 맞고는 `StakeRules.options(for: .matgo)`를 쓰고 "점당 🪙 1,000원"과 "최대 🪙 10만 원"(`maxHold`)을 함께 보인다.
  - 맞고 메뉴에 온라인 카드 `menu.matgo.online` → `container.showLobby(.matgo)`(다른 게임 메뉴와 같은 `ModeCard`).
  - `MatgoTableModel.online: Online?`(`struct Online: Equatable, Sendable { var leavePenalty: Int; var opponentPresent: Bool }`)와 `MatgoTableView(..., clock: MatgoClockReading? = nil)`(`struct MatgoClockReading { let turn: (Int) -> OpeningSession.Countdown?; let away: (Int) -> OpeningSession.Countdown? }`)를 더하고, 명패에 기존 `.clockRing(_:seat:ink:)`·`.awayBadge(_:seat:)`(식별자 `clock.turn.<seat>`·`clock.away.<seat>`)와 접속 점을 붙이며, 온라인 나가기 확인 창은 "나가기"·"계속"과 −🪙 `leavePenalty`만 보인다.
  - UI 시험 고정 장면 `online-my-turn`·`online-away`·`online-leave`와 L·AX5·17e 캡처.

### Task 3: 서버 순수 판정 `20261106_matgo_engine.sql`

**Files:** Create `supabase/migrations/20261106_matgo_engine.sql`, `Tools/SQLTests/test_matgo_engine.py`, Modify `Tools/SQLTests/stub.sql`(`create extension if not exists pgcrypto with schema extensions;`)

**Interfaces:** (모두 `set search_path = ''`, 앱 실행 권한 없음, JSON 모양은 Task 1의 `MatgoWire`)
- `matgo_card_ord(p_id text) returns integer`(immutable, `HwatuCard.allCases` 순서 0–47, 모르는 ID는 null), `matgo_card_kind(p_id text) returns text`(`gwang|yeol|tti|ssangpi|pi`), `matgo_card_dan(p_id text) returns text`(`hong|cheong|cho|null`).
- `matgo_score(p_cards jsonb, p_gukjin_as_pi boolean) returns jsonb` — `{gwang, yeol, tti, pi, godori, dan, total, piCount, yeolCount, gwangCount, sets}`(MatgoScore와 같은 값).
- `matgo_deal(p_order jsonb, p_dealer integer, p_nagari integer) returns jsonb` — 전체 상태, 바닥에 같은 월 넉 장이면 null. `matgo_shuffle() returns jsonb` — `yacht.matgo_decks`가 있고 `session_user <> 'authenticator'`이면 첫 순서를 꺼내고 나머지를 세션 설정으로 되쓰며, 아니면 `gen_random_bytes`로 거절 표본을 쓰는 치우침 없는 Fisher–Yates. `matgo_new_deal(p_dealer integer, p_nagari integer) returns jsonb` — null이 아닐 때까지 섞어 나눈다.
- `matgo_legal(p_state jsonb) returns jsonb`(엔진 `legalMoves`와 같은 순서), `matgo_apply(p_state jsonb, p_seat integer, p_move jsonb) returns jsonb`(합법이 아니거나 차례가 아니면 `'illegal move'`, 나가리면 `matgo_new_deal`로 같은 선이 다시 나누고 `nagari = least(nagari * 2, 8)`, 끝나면 `result`를 채운다), `matgo_result(p_state jsonb) returns jsonb`, `matgo_view(p_state jsonb) returns jsonb`, `matgo_current_seat(p_state jsonb) returns integer`, `matgo_default_move(p_state jsonb) returns jsonb`(“계획에서 정한 것” 3).
- 판정 순서는 `MatgoTurn.swift`·`MatgoScore.swift`·`MatgoResult.swift`를 줄 단위로 옮기고, 목록에 패를 넣고 빼는 순서도 Swift와 같게 둔다(기준 수열이 키 순서가 아닌 배열 순서까지 본다).

- [ ] `test_matgo_engine.py`(null 값 키를 재귀로 지운 뒤 비교): 카드 48장의 ord·월·종류·단이 기준 파일과 같음, 판마다 `matgo_deal(deck, dealer, 1)`이 `initial`과 같음, 수마다(그 수에 `redeal`이 있으면 `yacht.matgo_decks`를 먼저 넣고) `matgo_apply(이전, seat, move)`가 `state`와, `matgo_view`가 `view`와, `matgo_legal(이전)` 길이가 `legalCount`와, 두 좌석 `matgo_score(..)->'total'`이 `scores`와 같음, 마지막 `result`가 같음, 차례 아닌 좌석·손에 없는 패·선택지 밖 패·물음 아닌 때의 고는 `'illegal move'`, 바닥 넉 장 순서 다음에 정상 순서를 넣으면 정상 순서로 나눔, 설정 없이 섞은 2,000번에서 48장 모두가 맨 앞에 한 번 이상 나오고 두 번 연속 같은 순서가 없음, 설정이 있어도 `session_user`가 authenticator인 흉내(역할을 만든 세션)에서는 무시함, `matgo_default_move`가 단계마다 정한 수. 실패를 본다 → 구현 → 통과. 커밋.

Run: `PG_PORT=55491 Tools/SQLTests/run.sh test_matgo_engine.py` → 통과.

### Task 4: 방·점당·예전 앱 막기 (`20261107_matgo_online.sql` 1부)

**Files:** Create `supabase/migrations/20261107_matgo_online.sql`, `Tools/SQLTests/test_matgo_rooms.py`

**Interfaces:**
- 게임 제약 `matches_game_check`·`rooms_game_check`에 `matgo`를 더하고, 판돈 제약 `matches_stake_check`(제약 이름, 같은 이름의 트리거와 다르다)·`rooms_stake_check`를 "맞고는 (1000,5000,10000,50000), 그 밖은 (10000,50000,100000,500000)"으로 바꾼다(운영 반영 전에 `pg_constraint`로 이름을 확인한다). 같은 목록 검사를 트리거 함수 `matches_stake_check()`·`create_room`·`set_room_stake`에도 둔다.
- 잔액 검사가 있는 곳(`create_room`·`room_take_seat`·`set_ready`·`start_room`)과 `lobby_rooms`의 `p_max_stake` 거르기는 맞고에서 `stake * 20`으로 본다.
- `room_take_seat`: 맞고 방은 `room_rules_version(p_rules_versions, 'matgo') = 1`이 아니면 `'rules version mismatch'`. `create_room`도 맞고는 같은 검사를 한다.
- `my_invites()`를 지우고 `my_invites(p_matgo boolean default false) returns …`(같은 반환 모양)로 다시 만들어 인자가 거짓이면 맞고 방 초대를 뺀다.
- `start_room`의 2인 사람 갈래(20261104:823-863)에서 맞고는 `matgo_start_room(r public.rooms) returns jsonb`로 간다: 두 사람 모두 쓸 수 있는 돈 ≥ 점당 × 20을 다시 보고(아니면 `'insufficient funds'`, 아무것도 묶지 않음), 행은 `log = {"rulesVersion":1}`(앱의 `p_log`는 쓰지 않는다)·`stake = 점당`·`opening_initial(2)`로 만들고, `stake_take`로 좌석마다 min(쓸 수 있는 돈, 점당 × 100)을 묶는다. `matches_stake_hold`는 맞고를 건너뛴다. 컴퓨터가 앉은 2인 맞고 방은 지금처럼 `{kind:'bot'}`이다.

- [ ] `test_matgo_rooms.py`: 맞고 방은 점당 1,000·5,000·10,000·50,000원만 되고 100,000·500,000원은 기존 판돈 오류 문구로 거절되며 인원은 2만, 다른 게임 방에 1,000원은 안 됨, 잔액 19,999원은 점당 1,000원 방에 앉기·준비 `'insufficient funds'`, 20,000원은 됨, `lobby_rooms('matgo', p_max_stake => 20000)`에 점당 1,000원 방만, 맞고 규칙 버전 없는 `join_room`·`respond_invite`(빌드 22처럼 `{"yacht":2,…}`만, 인자 없음 둘 다)는 `'rules version mismatch'`, `my_invites()`에 맞고 초대 없음·`my_invites(true)`에 있음·다른 게임 초대는 둘 다 있음, `start_rechecks_balance`(준비 뒤 손님 잔액을 19,000원으로 줄이면 시작이 `'insufficient funds'`이고 `held` 둘 다 0, 50,000원이면 50,000원만 묶음, 점당 1,000원·잔액 100만이면 100,000원 묶음), 시작한 행의 `stake = 1000`·`log`에 `moves` 없음·`game = 'matgo'`, 컴퓨터 자리 방은 `{kind:'bot'}`이고 묶음 없음, 기존 `test_lobby.py`·`test_stakes.py` 그대로 통과. 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55491 Tools/SQLTests/run.sh test_matgo_rooms.py test_lobby.py test_stakes.py` → 통과.

### Task 5: 서버가 쥐는 판 (`20261107` 2부)

**Files:** Modify `supabase/migrations/20261107_matgo_online.sql`, Create `Tools/SQLTests/test_matgo_online.py`

**Interfaces:**
- 표 `matgo_secrets(match_id uuid primary key references public.matches(id) on delete cascade, state jsonb not null, updated_at timestamptz not null default now())`, RLS를 켜고 정책 없이 `revoke all … from public, anon, authenticated`.
- 트리거 `matches_guard_matgo`(BEFORE INSERT OR UPDATE, security definer 아님): `current_user = 'authenticated'`이고 맞고 판이면 insert와 `log·event_count·turn_seat·status·winner_seat·totals·throws` 바꾸기를 `'server owned match'`로 막는다.
- `turn_limit_ms('matgo') = 90000`.
- `rps_choose_as`가 선을 정한 뒤 맞고면 `matgo_begin(p_match uuid, p_dealer integer, p_now timestamptz)`를 부른다: `matgo_new_deal(dealer, 1)`을 비밀 표에 넣고, `log = log || {"matgo": view}`, `event_count = 1`, `turn_seat = matgo_current_seat`, 총통 물음이 후에게 있으면 시계 actors를 그 좌석으로 다시 step한다(`started`는 거짓으로 둔다).
- `matgo_move(p_match uuid, p_revision integer, p_move jsonb) returns jsonb`(security definer, authenticated 실행): 참가자가 아니면 `'not a participant'`, 먼저 `clock_tick_as(p_match, now())`, 행을 잠근 뒤 진행 중이 아니면 `'match not playing'`, `p_revision <> event_count`면 `'stale revision'`, 차례 좌석이 아니면 `'not your turn'`, `matgo_apply`로 판정한다. 쓰기는 `yacht.clock`을 켜고 비밀 표 갱신, `log.matgo`, `event_count + 1`, `turn_seat`(끝나면 null), 끝나면 `status='finished'`·`winner_seat`. 시계는 `matches_tick_turn`의 2좌석 갈래를 따른다: 둔 사람의 접속 소식, 차례 좌석이 바뀌었거나 새로 나눴거나 끝났을 때만 `step`(`limitMs` 90000, `moved` = 둔 좌석, `started` true), 같은 차례 안의 물음은 마감을 새로 채우지 않는다. 돌려주는 값은 `{seat, revision, view, hand}`다.
- `matgo_hand(p_match uuid) returns jsonb`: `{seat, revision, view, hand}`(부른 사람 좌석의 손패만, 나누기 전이면 `hand: []`, `view: null`).

- [ ] `test_matgo_online.py`: 두 계정 방에서 시작해 가위바위보로 선을 정할 때 `yacht.matgo_decks`를 넣고, 기준 수열 셋(나가리 판 하나, 총통 계속 판 하나 포함)을 두 계정이 `matgo_move`로 끝까지 두며 수마다 `log->'matgo'`가 `view`와 같고 끝 상태·`winner_seat`이 같음, 숨김(모든 수 뒤 그 시점 비밀 표의 두 손패와 더미에 있는 ID가 `matches` 행 전체·`realtime.sent`의 모든 레코드·`net.calls` 본문 문자열에 하나도 없음, `matgo_hand`는 부른 좌석 손패만, 비참가자는 `'not a participant'`, `select … from matgo_secrets`는 authenticated에 권한 없음), `stale_revision`(같은 revision 두 번째 `'stale revision'`), 차례 아닌 좌석 `'not your turn'`, 합법 아닌 수 `'illegal move'`이고 오류 문구에 패 ID 없음, 앱의 직접 쓰기(맞고 행 insert, `log`·`turn_seat`·`status` update) `'server owned match'`, 같은 차례의 바닥 고르기·고/스톱은 마감이 그대로이고 차례가 넘어가면 90초로 새로 채움, 마감 1초 뒤에 둔 수는 받아들여 놓친 수로 세지 않음, `chongtong_on_second_seat`(후 좌석 총통 더미: `turn_seat = 후`, actors `[후]`, view phase에 month 없음, `matgo_hand(후)`에 넉 장). 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55491 Tools/SQLTests/run.sh test_matgo_online.py test_p15_clock.py test_matgo_rooms.py` → 통과.

### Task 6: 대신 두기·나가기·정산 (`20261107` 3부)

**Files:** Modify `supabase/migrations/20261107_matgo_online.sql`, Create `Tools/SQLTests/test_matgo_settle.py`

**Interfaces:**
- `clock_tick_as`: 맞고 판에서 tick이 play 마감을 새로 놓쳤고(`turnMissed`가 거짓 → 참) 판이 끝나지 않았으면 `matgo_substitute(p_match uuid, p_now timestamptz)`를 부른다. 이 함수는 차례 좌석이 바뀌거나 새로 나누거나 끝날 때까지 `matgo_default_move`를 이어 적용하고, 사건을 이어 붙여 `matgo_move`와 같은 방식으로 한 번 쓴다(`moved` = 그 좌석, 이미 놓친 차례라 다시 세지 않는다). 세 번째 초과는 지금처럼 tick이 끝내므로 대신 두지 않는다.
- `leave_match`: 2좌석 맞고 판도 받는다. 시계 `started`가 거짓(첫 수 전)이면 `end {reason:'void'}`, 아니면 지금처럼 `away`로 남은 사람 승.
- `matches_stake_settle`: 맞고면 `matgo_settle(p_match uuid) returns text`로 간다. 무효는 `stake_release`와 `'refunded'`, 끝난 판은 금액 = `end_reason in ('timeout','away','last')`이면 `stake × 7 × state.nagari`, 아니면 `result.points × stake`이고 `matgo_settle_pay(p_match uuid, p_winner smallint, p_amount bigint) returns text`(`settle_pay` 20261101:439-461을 본떠 진 사람 묶음에서 min(금액, 묶음)만 옮기고 나머지와 이긴 사람 묶음은 돌려준다, `wallet_entries`의 `win`·`loss`)가 정산해 `match_settlements`에 `'settled'`를 남긴다. `match_money`는 그대로 쓴다.

- [ ] `test_matgo_settle.py`: 기준 수열 판을 끝까지 두면 진 사람 `−min(points × 1000, 묶음)`·이긴 사람 `+같은 값`·두 사람 `held = 0`·합 0·`match_money`가 `settled`와 그 금액, `settle_capped_by_hold`(진 사람 잔액 30,000원으로 시작해 점수가 그보다 큰 판: 30,000원만 냄), 대신 두기 한 번(마감을 지나게 하고 `match_tick`: 정한 수가 적용되고 `misses = 1`, 차례가 넘어가고 상대가 받을 수 있음), `substitute_chain_events`(낸 패가 바닥 두 장과 짝인 상태에서 초과: 내기와 첫 선택지 고르기가 한 번의 쓰기로 이어지고 `view.events`에 둘의 사건이 모두 있음), 연속 초과 둘째까지 대신 두고 셋째는 `end_reason = 'timeout'`이며 7점 이상 앞선 사람도 지고 `7 × 점당 × 나가리` 정산, 제때 둔 수는 `misses`를 0으로, 나가리 판(기준 수열)에서 다음 판의 view `nagari = 2`와 같은 선, 그 판을 시간 초과로 지면 `7 × 점당 × 2`, 첫 수 전 `leave_match`는 `abandoned`·환불·`'refunded'`, 첫 수 뒤 `leave_match`는 상대 승과 `7 × 점당 × 나가리`, 자리 비움 300초 소진은 `away` 정산, 판이 끝나면 방이 대기로 돌아감, 기존 `test_stakes.py`·`test_group.py`·`test_tournament.py` 그대로 통과. 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55491 Tools/SQLTests/run.sh` → 모든 SQL 시험 통과.

### Task 7: 차례 알림

**Files:** Modify `supabase/functions/notify-turn/notification.ts:26`(`gameNames`에 `matgo: "맞고"`), `supabase/functions/notify-turn/notify_test.ts:8`

- [ ] 시험: 맞고 차례 알림 제목 `[맞고] 차례가 돌아왔어요!`, 맞고 초대 본문의 게임 이름 `맞고`, 알림 본문에 `log`가 없음. 실패 → 고침 → `deno test supabase/functions/notify-turn` 통과. 커밋. 배포는 Task 9에서 사용자 승인 뒤에 한다.

### Task 8: 앱 연결 — 온라인 세션과 라우팅

**Files:** Create `App/Games/Matgo/MatgoOnlineMatch.swift`, `App/Online/MatgoBackend.swift`(`MatgoBackend`, `SupabaseMatgoBackend`, `InMemoryMatgoBackend`), Modify `App/Online/SupabaseService.swift`(`rulesVersions`에 `"matgo": Matgo.rulesVersion`, `initialLog(for: .matgo)`, `my_invites`에 `p_matgo: true`), `App/AppContainer.swift`(`Status.playingMatgoOnline`, `startRoom`의 `.match` 맞고, `launchSupabaseMatch`·`openOnlineMatchID`, 방 컴퓨터 판 시작 때 `lastReward` 지우기), `App/YachtDiceApp.swift`, `App/Games/Matgo/MatgoScreen.swift`(`MatgoOnlineScreen`), Test `Tests/YachtDiceTests/MatgoOnlineMatchTests.swift`, `Tests/YachtDiceUITests/MatgoOnlineUITests.swift`

**Interfaces:**
- Consumes: `MatgoWire`(Task 1), `matgo_move`·`matgo_hand`(Task 5), Codex의 `MatgoTableModel.Online`·`MatgoClockReading`(Task 2 계약, 합친 뒤).
- Produces:
  - `protocol MatgoBackend: Sendable { func move(match: UUID, revision: Int, move: MatgoWire.Move) async throws -> MatgoSnapshot; func hand(match: UUID) async throws -> MatgoSnapshot }`, `struct MatgoSnapshot: Decodable, Equatable, Sendable { seat: Int; revision: Int; view: MatgoWire.View?; hand: [HwatuCard] }`. `InMemoryMatgoBackend`은 Swift 엔진으로 서버를 흉내 내는 시험·UI 시험용이다(고정 씨앗, 상대 좌석은 `MatgoBot`).
  - `@MainActor @Observable final class MatgoOnlineMatch { init(matchID: UUID, mySeat: Int, players: [MatgoSession.Seat], pointValue: Int, transport: any TurnTransport, backend: any MatgoBackend, openingTiming: OpeningTiming = .standard, clockTiming: ClockTiming = .init()); var model: MatgoTableModel?; var opening: OpeningSession?; var serverEnd: ServerEnd?; func send(_ move: Matgo.Move) async; func leave() async; var onFinished: (@MainActor () -> Void)? }` — 선공이 정해지거나 행 방송의 `event_count`가 내 revision보다 크면 `hand`를 다시 읽고, `send`가 `'stale revision'`을 받으면 오류를 보이지 않고 다시 읽는다. 모형은 `MatgoSession.model(Matgo.State(view:hand:seat:), …, pointValue:)`에 `online = Online(leavePenalty: 점당 × 7 × nagari, opponentPresent:)`를 채우고, 결과 돈은 `wallet.track(…, serverEnded: true)`로 받은 정산 금액으로 바꾼다. 시간 초과 대신 두기는 서버가 하므로 `MatchClockSession.onSubstitute`를 두지 않는다.

- [ ] `MatgoOnlineMatchTests`(`InMemoryMatgoBackend` + `InMemoryTurnTransport`): 선공 뒤 손패 10장과 상대 장수 10만 보임, 내기 → revision이 오르고 모형 갱신, `staleRevisionRefetches`(옛 revision으로 보낸 수는 오류 없이 최신 상태), `substitutedTurnClosesPrompt`(고/스톱 물음이 열린 채 서버가 스톱으로 대신 두면 물음이 닫히고 결과), `revisionJumpShowsLatestNagari`(revision이 3칸 뛰어 나가리 다음 판이 오면 `nagariMultiplier = 2`와 새 손패), 서버 시간 초과 끝은 `serverEnd`와 결과, `leave`는 `leave_match`를 부름, 모형의 상대 손패는 장수뿐, 방 컴퓨터 맞고 판은 앞선 보상을 보이지 않음. 실패 → 구현 → 통과.
- [ ] Codex 가지를 합친다(`xcodegen generate` 후 빌드). `MatgoOnlineUITests`(`-fakeMatgoOnline` 실행 인자: 고정 방 시작 → 가위바위보 → 판 → 한 장 내기 → 상대 수 → 결과와 돈, 나가기 확인 창의 잃을 돈, 시계 배지 `clock.turn.0`), 로비 UI 시험의 맞고 방 만들기(점당 선택지 넷과 최대 금액). 단위 전체·`MatgoUITests`·`MatgoOnlineUITests`·`LobbyUITests` 통과(17 Pro, 17e). 커밋.

### Task 9: 합치기·검토·출시 준비

- [ ] 패키지·SQL 전체·Deno·단위·UI 전체 시험을 돌린다.
- [ ] 가지 전체 최종 검토(가장 좋은 모델, 이 계획의 Review Focus와 “계획에서 정한 것” 포함) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 운영 확인 SQL을 저장소에 둔다: `Tools/SQLTests/prodcheck/matgo_online.sql`(계정 둘을 만들고 `yacht.matgo_decks`로 기준 수열 한 판을 서버 함수로 끝까지 두어 정산·숨김·예전 앱 막기를 확인한 뒤 맨 끝 예외로 모두 되돌림, 결과를 `RESULT…` 한 줄로)과 로컬 대역판, 로컬 실행기. 로컬 대역에서 통과를 본다.
- [ ] 사용자 확인 뒤: 운영에 pgcrypto가 `extensions`에 있는지와 제약 이름을 읽기 전용으로 확인 → `20261106`·`20261107` 적용 → 운영 확인 SQL → notify-turn 배포 → `CURRENT_PROJECT_VERSION` 23 → Xcode 27.1로 TestFlight 업로드.
