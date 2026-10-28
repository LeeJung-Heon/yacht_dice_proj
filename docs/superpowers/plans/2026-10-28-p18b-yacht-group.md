# P18b 요트 3–4인 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 요트 방을 2–4인으로 열어 사람과 컴퓨터가 섞인 온라인 판을 서버 시계·여럿이 내는 가위바위보·빠짐·1등 독식 정산까지 끝까지 두고, 끝나면 같은 대기실로 돌아온다.

**Architecture:** 판은 지금의 `matches` 한 행에 남기고 좌석 수(`seat_count`)와 좌석별 계정(`seat_uids`)·표시 정보(`seats` jsonb)를 더한다. 2좌석 행은 지금 JSON 모양 그대로 두어 빌드 18과 방 코드 흐름을 지키고, 3–4좌석은 요트만 쓴다. 시계·가위바위보·정산은 좌석 수만큼 넓히되 2좌석 분기는 지금 코드를 그대로 지난다. 앱에서는 "운전 기기"(접속 중인 가장 낮은 좌석의 사람)가 컴퓨터 수와 대신 두기를 맡는다.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, XCTest UI, supabase-swift 2.55.1, Postgres 17 로컬 하네스, pg_cron, Deno Edge Function.

**Spec:** `docs/superpowers/specs/2026-10-28-p18-rooms-lobby-design.md`("결정한 것 — 돈", "요트 3–4인 (18b)"). 조사 지도: `docs/superpowers/plans/2026-10-28-p18b-two-seat-map.md`.

## Global Constraints

- 2좌석 판(방 코드 `join_match`, 18a `start_room`의 2인)은 행·`clock`·`opening`·로그 JSON 모양과 동작이 지금과 바이트 단위로 같아야 한다. 빌드 18의 `MatchClock`·`OpeningStatus` 디코더가 2칸 아니면 거절하기 때문이다.
- 3–4좌석은 요트만이다(`create_room`: 요트 2–4, 그 밖의 게임 2 — 18c가 4인 토너먼트를 더한다). 앱의 `RoomCapacity.options(for:)`도 18b 동안 요트만 [2,3,4], 나머지는 [2]를 돌려준다.
- 돈은 사람끼리만 오간다. 1등(사람만 센 순위)이 사람들의 판돈을 모두 가져가고, 1등 동점이면 똑같이 나누며 남는 원은 좌석 순서대로 1원씩 준다. 합은 언제나 0이다. 첫 수 전에 깨지거나 남은 사람이 모두 동시에 자리를 비운 판은 무효로 모두 돌려준다.
- 빠진 사람(나가기·시간 초과·자리 비움 소진)은 꼴찌이고(먼저 빠질수록 아래), 사람이 하나만 남으면 그 사람이 1등으로 판이 끝난다(컴퓨터는 세지 않는다).
- 선공은 앉은 모두(컴퓨터 포함)가 함께 낸 가위바위보로 정한다: 손이 셋 다 나오거나 모두 같으면 다시, 이긴 손이 여럿이면 그 사람들끼리 다시, 한 사람이 남으면 그 사람이 시계 방향(좌석 번호가 커지는 쪽)과 반시계 방향 중 고른다. 고르지 않고 시간이 지나면 시계 방향이다.
- 서버 시계의 차례·자리 비움·대신 두기·시간 초과 시간 값은 P15와 같다.
- 문구는 한국어 `~다` 체, 돈은 🪙 + `Won.text`.
- 작업 위치: main에서 만든 워크트리의 `feat/p18b-yacht-group`. 시뮬레이터 07101F69-0863-40E5-A7F7-0D7822F6A174, derivedDataPath `/private/tmp/p18b-build`. 디자인 화면은 Codex가 만든 브랜치(`p18b-multi-rps-ui`, `p18b-room-seats-ui`)를 합쳐 쓰고, 화면 다듬기는 Codex에 지시문으로 넘긴다.

## Review Focus

- 4인 판에서 한 사람이 빠진 순간 그 사람 차례였다면 다음 차례가 방향대로 다음 남은 좌석으로 가고, 빠진 사람의 점수판이 다른 사람의 끝을 막지 않아야 한다(작업 3·6의 시험).
- 컴퓨터가 1등인 판에서 돈은 사람 가운데 가장 높은 사람에게 가고 컴퓨터 좌석에는 돈 줄이 생기지 않아야 한다(작업 4의 시험).
- 운전 기기의 사람이 앱을 내리면 다음으로 낮은 좌석의 접속 중인 사람이 컴퓨터 수를 이어 두고, 두 기기가 같은 컴퓨터 수를 두 번 쓰지 않아야 한다(작업 9의 시험).
- 3인 판의 가위바위보에서 손이 셋 다 나와 다시 내고, 그다음 둘이 이겨 둘만 다시 내는 흐름이 판마다 같은 순서로 재현되어야 한다(작업 2의 시험).
- 빌드 18이 자기 계정으로 3–4좌석 판을 읽어도 최근 목록이 비지 않아야 한다(작업 5·7의 시험: 3–4좌석 행은 예전 조회에 나오지 않는다).

---

### 작업 1: N좌석 판 행과 시작

**Files:**
- Create: `supabase/migrations/20261103_group_matches.sql`, `Tools/SQLTests/test_group.py`
- Modify: `Tools/SQLTests/stub.sql`(matches RLS 거울에 좌석 조건)

**Interfaces:**
- Produces:
  - `matches.seat_count smallint not null default 2 check (seat_count between 2 and 4)`, `matches.seat_uids uuid[]`(길이 seat_count, 컴퓨터 좌석은 null), `matches.seats jsonb`(`[{seat, uid, name, avatarStyle, bot: "easy"|"normal"|"hard"|null, dropped: bool, rank: int|null}]`, 서버만 쓴다). 2좌석 행은 세 열이 기본값(2, null, null)이다.
  - `winner_seat`·`turn_seat` 검사를 0–3으로 넓힌다. `room_id`처럼 `seat_count`·`seat_uids`·`seats`도 `authenticated`가 넣거나 바꾸면 거절한다(`matches_guard_room_id`를 넓힌다).
  - 도우미 `public.match_seat_of(p_match uuid, p_uid uuid) returns smallint`(2좌석은 host 0·guest 1, N좌석은 seat_uids에서), `public.is_match_member(p_match uuid, p_uid uuid) returns boolean`.
  - RLS: matches select·update와 Realtime `match:<id>` 정책에 `or auth.uid() = any(seat_uids)`를 더한다. `ensure_match_available`과 `matches_guard_active`가 seat_uids도 본다.
  - 3–4좌석 행은 host_uid = 방장, guest_uid = null, status 'playing'으로 바로 만든다(대기 행이 없어 `join_match`로 들어올 수 없다).
  - `create_room`: 요트는 capacity 2–4, 그 밖은 2.
  - `start_room`: capacity 2는 지금 그대로. 요트 3–4는 컴퓨터가 앉아 있어도 온라인 판을 연다: seat_uids·seats를 채우고, 사람 좌석마다 `stake_take`(컴퓨터는 묶지 않는다), opening을 `{"round":1,"active":[0..n-1],"thrown":[false×n]}`, clock을 n칸 배열로 시작한다. 응답은 지금처럼 `{"kind":"match","match":...}`.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `test_group.py`: `test_요트_4인_방은_컴퓨터가_있어도_온라인_판을_열고_사람_판돈만_묶는다`(사람 셋·컴퓨터 하나, seat_uids 넷 중 하나 null, wallet held가 사람만 1만), `test_3좌석_판의_clock과_opening은_세_칸이다`, `test_다른_게임은_3인_방을_만들_수_없다`, `test_좌석_열은_앱이_바꿀_수_없다`, `test_셋째_좌석의_사람도_판을_읽고_쓸_수_있다`(as_user로 select·log update), `test_N좌석에_앉은_사람은_다른_판을_열_수_없다`(ensure_match_available), `test_2인_시작은_지금과_같은_모양이다`(clock 키·배열 길이 2, opening 리터럴 그대로).
- [ ] **Step 2: 실패를 확인한다** — Run: `Tools/SQLTests/run.sh test_group.py` / Expected: FAIL(열 없음).
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: `Tools/SQLTests/run.sh` / Expected: 전체 PASS(기존 119개 포함).
- [ ] **Step 5: 커밋한다** — `feat(p18b): 요트 3–4좌석 판 행을 만들고 방장이 시작한다`

### 작업 2: 여럿이 내는 가위바위보와 방향 고르기

**Files:**
- Modify: `supabase/migrations/20261103_group_matches.sql`, `Tools/SQLTests/test_group.py`

**Interfaces:**
- Consumes: 작업 1의 seat_count·seats·opening 모양.
- Produces:
  - `rps_throw_as`가 N좌석이면: `opening.active`의 사람만 던지고, 판(round)이 시작될 때 active의 컴퓨터 손은 서버가 무작위로 정해 `match_rps`에 넣는다(`match_rps.seat` 검사를 0–3으로). active가 모두 내면 판정한다: 서로 다른 손이 1가지나 3가지면 같은 active로 round+1, 2가지면 이긴 손의 좌석들이 새 active, 그 수가 1이면 `opening.chooser`를 정하고 고르기 단계로 간다. `opening.thrown`은 늘 n칸이다. 공개 상태 `opening`에 `lastHands`(n칸, 직전 판의 공개 손, 안 낸 좌석은 null)와 `redo`(`"allSame"|"allThree"|null`)를 둔다.
  - 새 RPC `public.rps_choose_direction(p_match uuid, p_clockwise boolean)`: chooser만 부를 수 있고 `log.opening = {"firstSeat": chooser, "seed": <기존 방식>, "direction": 1|-1}`을 쓰고 play 단계로 간다. chooser가 컴퓨터면 서버가 시계 방향으로 바로 고른다. 시간 초과(`clock_tick_as`) 자동 선택도 시계 방향이다.
  - `opening_clock`은 active 가운데 아직 안 낸 사람 좌석을 actors로 둔다. 2좌석의 `rps_throw`·`rps_choose`는 그대로다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `test_3인_손이_셋_다_나오면_같은_사람이_다시_낸다`, `test_4인에서_둘이_이기면_둘만_다시_낸다`, `test_마지막_한_사람이_방향을_고르면_선공과_방향이_로그에_남는다`, `test_컴퓨터가_마지막에_남으면_시계_방향으로_바로_정한다`, `test_고르지_않으면_시간_초과에_시계_방향이다`, `test_active가_아닌_사람은_던질_수_없다`, `test_2인_가위바위보는_그대로다`(기존 test_rooms/test_p15 통과로 확인). 컴퓨터 손은 시험에서 `set yacht.rps_seed`류 설정으로 고정할 수 있게 한다.
- [ ] **Step 2–5:** 실패 확인 → 구현 → `Tools/SQLTests/run.sh` 전체 PASS → 커밋 `feat(p18b): 여럿이 함께 내는 가위바위보와 차례 방향 고르기를 더한다`

### 작업 3: N좌석 서버 시계와 빠짐

**Files:**
- Modify: `supabase/migrations/20261103_group_matches.sql`, `Tools/SQLTests/test_group.py`

**Interfaces:**
- Consumes: 작업 1·2.
- Produces:
  - `clock_step`이 seat_count만큼의 배열(misses·present·seen·awayUsedMs·awaySince)을 쓰고, N좌석이면 `dropped`(n칸 bool)를 더한다(2좌석 clock에는 `dropped` 키를 넣지 않는다).
  - N좌석의 끝 규칙: 사람 좌석이 세 번 놓치거나 자리 비움을 다 쓰면 판을 끝내지 않고 그 좌석을 빠짐으로 둔다 — `seats[s].dropped = true`, `seats[s].rank` = 그때 남은 사람 수+남은 컴퓨터 수(꼴찌부터 채움), `log.drops`에 `{"seat": s, "at": event_count}`를 더하고, 그 좌석 차례였으면 `turn_seat`를 방향대로 다음 남은 좌석으로 넘긴다. 남은 사람이 하나면 status finished, `end_reason` 'last', winner_seat = 그 사람, 순위를 채운다. 남은 사람이 모두 자리 비움이면 무효(`end_reason` 'void').
  - 컴퓨터 좌석은 늘 접속 중으로 치고 놓침으로 빠지지 않는다(컴퓨터 차례의 마감이 지나도 misses를 세지 않고 운전 기기의 다음 쓰기를 기다린다).
  - `matches_tick_turn`의 수 둔 좌석 찾기, `match_tick`·`match_presence`·`rps_throw`·`rps_choose_direction`·`clock_sweep`의 좌석 찾기를 `match_seat_of`로 바꾼다.
  - 새 RPC `public.leave_match(p_match uuid)`: N좌석 판에서 스스로 나가면 바로 빠짐 처리한다(2좌석은 지금의 기권 흐름 그대로).
- [ ] **Step 1: 실패하는 시험을 쓴다** — `test_4인에서_한_사람이_세_번_놓치면_빠지고_나머지가_이어_둔다`, `test_빠진_사람_차례면_방향대로_다음_좌석으로_넘어간다`(반시계 포함), `test_사람이_하나_남으면_그_사람이_1등으로_끝난다`, `test_컴퓨터_차례는_놓침을_세지_않는다`, `test_남은_사람이_모두_자리를_비우면_무효다`, `test_스스로_나가면_바로_빠진다`, `test_2인_시계는_그대로다`(기존 test_p15_clock 전체 통과).
- [ ] **Step 2–5:** 실패 확인 → 구현 → 전체 PASS → 커밋 `feat(p18b): 서버 시계를 3–4좌석으로 넓히고 빠진 사람을 건너뛴다`

### 작업 4: 사람만 센 순위로 1등 독식 정산

**Files:**
- Modify: `supabase/migrations/20261103_group_matches.sql`, `Tools/SQLTests/test_group.py`

**Interfaces:**
- Consumes: 작업 1·3의 seats·rank.
- Produces:
  - `public.match_ranking(p_match uuid) returns jsonb` — `[{seat, rank}]`, 남은 좌석은 `totals` 큰 순(같으면 같은 순위), 빠진 좌석은 그 아래 빠진 순서 거꾸로. 돈 순위는 이 가운데 사람만 다시 매긴다.
  - `public.settle_ranked(p_match uuid)` — 사람 좌석 판돈의 합을 사람 1등(들)이 나눠 갖고 나머지 원은 좌석 순서대로 1원씩, 지갑 줄은 사람마다 win/loss(상대 이름은 "3명과의 판"처럼 쓴다). 사람 1등만 남은 경우·무효는 모두 돌려준다. 2좌석은 `settle_pay`를 그대로 쓴다.
  - `stake_holds.seat`·`match_reports.seat` 검사를 0–3으로. `report_match_result`·`match_money`의 좌석 찾기를 `match_seat_of`로.
  - `settlement_evaluate`: N좌석이면 빠지지 않은 사람 좌석의 보고가 모두 `match_ranking`의 사람 1등 가운데 가장 낮은 좌석과 같을 때 정산하고, 서버가 끝낸 판(`last`·`void`·`timeout`)은 바로 정산한다. 다르면 지금처럼 돌려주고 관리자에게 알린다.
  - `prepare_account_deletion`: N좌석 판이면 지우는 사람을 빠짐으로 두고 판은 이어진다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `test_4인_1등이_사람_셋의_판돈을_모두_받고_합이_0이다`, `test_컴퓨터가_1등이면_사람_가운데_가장_높은_사람이_받는다`, `test_1등_동점이면_나누고_남는_원은_좌석_순서대로다`(판돈 1만, 1등 셋 → 3334·3333·3333), `test_빠진_사람은_꼴찌로_판돈을_잃는다`, `test_사람_보고가_다르면_돌려주고_관리자에게_알린다`, `test_무효면_모두_돌려받는다`, `test_N좌석_판의_계정을_지우면_그_사람만_빠진다`.
- [ ] **Step 2–5:** 실패 확인 → 구현 → 전체 PASS → 커밋 `feat(p18b): 사람만 센 순위로 1등이 판돈을 모두 받는다`

### 작업 5: 전적·예전 앱 보호·알림

**Files:**
- Modify: `supabase/migrations/20261103_group_matches.sql`, `Tools/SQLTests/test_group.py`, `supabase/functions/notify-turn/notification.ts`, `supabase/functions/notify-turn/index.ts`, `supabase/functions/notify-turn/notify_test.ts`

**Interfaces:**
- Produces:
  - `records` 뷰(빌드 18이 읽는다)는 `seat_count = 2` 판만 센다. `account_records`·`account_game_record`는 N좌석 판도 `seats[].rank`(사람만 센 순위 1이면 승)로 센다.
  - 예전 앱 보호: matches를 읽는 RLS select 정책은 그대로 두되, 빌드 18이 쓰는 조회(host_uid/guest_uid로 거르는 목록)에 N좌석 행이 나오지 않도록 N좌석 행의 guest_uid는 null로 두고(작업 1), 방장 쪽은 앱 판정 Ruling으로 둔다(아래 "Claude가 정한 것").
  - notify-turn: 레코드에 `seat_count`·`seat_uids`를 받아 `turn_seat`의 사람에게 보내고 컴퓨터·빠진 좌석은 건너뛴다. N좌석은 "상대가 들어왔어요"를 보내지 않는다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — SQL: `test_예전_전적_뷰는_N좌석_판을_세지_않는다`, `test_계정_전적은_N좌석_1등을_승으로_센다`. Deno: `plan: N좌석 turn_seat 2의 사람에게 보낸다`, `plan: 컴퓨터 차례면 보내지 않는다`.
- [ ] **Step 2–5:** 실패 확인 → 구현 → `Tools/SQLTests/run.sh`와 `cd supabase/functions/notify-turn && deno test` PASS → 커밋 `feat(p18b): N좌석 판의 전적과 차례 알림을 맞춘다`

### 작업 6: YachtCore 차례 방향과 빠진 좌석

**Files:**
- Modify: `Packages/YachtCore/Sources/YachtCore/GameState.swift`, `MatchLog.swift`
- Test: `Packages/YachtCore/Tests/YachtCoreTests/GroupPlayTests.swift`

**Interfaces:**
- Produces: `MatchLog.Opening`에 `direction: Int`(1 시계, -1 반시계, 없으면 1)와 `MatchLog.drops: [Drop]`(`struct Drop: Codable, Equatable, Sendable { let seat: Int; let at: Int }`, 없으면 빈 배열) — 2좌석 로그는 두 키가 없고 인코드해도 생기지 않는다(같은 바이트). `GameState`는 다음 차례를 방향대로 다음 남은 좌석으로 고르고, `at`(그 사건 수)에 이르면 그 좌석을 빼며, 남은 좌석의 점수판이 다 차면 끝난다. `GameState.standings: [Int]`(순위, 빠진 좌석은 아래).
- [ ] **Step 1: 실패하는 시험을 쓴다** — `반시계_방향이면_좌석이_거꾸로_돈다`, `빠진_좌석은_그_사건부터_건너뛴다`, `빠진_사람이_있어도_남은_점수판이_차면_끝난다`, `선공이_빠지면_한_바퀴의_끝이_다음_남은_좌석으로_옮겨진다`, `2좌석_로그는_예전과_같은_바이트로_인코드된다`.
- [ ] **Step 2: 실패를 확인한다** — Run: `cd Packages/YachtCore && swift test` / Expected: FAIL.
- [ ] **Step 3–5:** 구현 → `swift test` PASS(기존 포함) → 커밋 `feat(p18b): 요트 판이 차례 방향과 빠진 좌석을 따른다`

### 작업 7: 앱의 N좌석 행·시계·가위바위보 상태 읽기

**Files:**
- Modify: `App/Online/MatchRow.swift`, `App/Online/MatchClock.swift`, `App/Online/OpeningStatus.swift`, `App/Online/SupabaseService.swift`(목록 조회가 seat_uids도 본다)
- Test: `Tests/YachtDiceTests/GroupMatchDecodingTests.swift`

**Interfaces:**
- Produces: `MatchRow.seatCount: Int`(없으면 2), `seatUids: [UUID?]`, `groupSeats: [GroupSeat]`(`struct GroupSeat: Decodable, Equatable, Sendable { seat, uid: UUID?, name, avatarStyle, bot: String?, dropped: Bool, rank: Int? }`), `seats(localUid:)`가 N좌석을 돌려준다. `MatchClock`·`OpeningStatus`는 n칸(2–4)을 받고 `dropped`·`active`·`lastHands`·`redo`·`chooser`를 읽는다. `ServerEnd`에 `ranks: [Int]?`. 목록 조회(`myMatches`·`fetchFinished`)는 `seat_uids` 포함 조건으로 N좌석 판도 가져온다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — 로컬 하네스에서 뽑은 실제 4좌석 행 JSON(작업 1–3 뒤 `start_room`·빠짐 상태)을 붙여 `4좌석_행과_시계를_읽는다`, `빠진_좌석과_순위를_읽는다`, `2좌석_행은_예전과_같이_읽는다`, `가위바위보_공개_상태의_active와_직전_손을_읽는다`.
- [ ] **Step 2–5:** 실패 확인 → 구현 → `xcodebuild … -only-testing:YachtDiceTests test` PASS → 커밋 `feat(p18b): 앱이 3–4좌석 판 행과 시계를 읽는다`

### 작업 8: 여럿 가위바위보 세션과 화면 잇기

**Files:**
- Create: `App/Game/Opening/MultiOpeningSession.swift`
- Merge: Codex 브랜치 `p18b-multi-rps-ui`(`App/Views/Opening/MultiOpeningPresentation.swift`, `MultiOpeningView.swift`, `MultiOpeningUITests`)
- Modify: `App/Game/GameSession.swift`(N좌석 온라인이면 `OpeningSession` 대신 `MultiOpeningSession`), `App/Online/SupabaseTurnTransport.swift`(`rps_choose_direction` 호출)
- Test: `Tests/YachtDiceTests/MultiOpeningSessionTests.swift`

**Interfaces:**
- Consumes: 작업 7의 `OpeningStatus` N, Codex B의 `MultiOpeningPresentation`·`MultiOpeningView(presentation:onThrow:onChoose:)`.
- Produces: `MultiOpeningSession`(서버 opening 상태 → `MultiOpeningPresentation`, `throw(_ hand: Hand)`, `choose(clockwise:)`), 고른 결과가 `MatchLog.opening.direction`으로 이어진다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `서버의_판_상태를_화면_모형으로_바꾼다`(throwing·reveal·redo·narrowed·choosingDirection·decided 각각), `내가_고르면_방향_RPC를_부른다`, `내가_active가_아니면_손_단추가_없다`.
- [ ] **Step 2–5:** 실패 확인 → 구현 → 단위·`MultiOpeningUITests`·`OpeningUITests` PASS → 커밋 `feat(p18b): 여럿 가위바위보를 서버 상태와 잇는다`

### 작업 9: 앱의 N좌석 판 — 운전 기기·컴퓨터·대신 두기·결과

**Files:**
- Modify: `App/Online/Seating.swift`, `App/Game/GameSession.swift`, `App/Game/ReactionBoard.swift`, `App/Views/GameOverBar.swift`, `App/Views/Opening/ClockBadge.swift`, `App/Online/Wallet.swift`, `App/Online/WalletStore.swift`, `App/AppContainer.swift`
- Test: `Tests/YachtDiceTests/GroupSessionTests.swift`, `Tests/YachtDiceUITests/GroupMatchUITests.swift`(고정 4인 판 `-fakeGroupMatch`)

**Interfaces:**
- Consumes: 작업 6·7·8.
- Produces:
  - 운전 기기: `clock.present`가 참이고 빠지지 않은 사람 좌석 가운데 가장 낮은 좌석의 기기. 그 기기만 컴퓨터 차례(YachtBot)와 놓친 사람의 대신 두기를 쓴다. 운전 기기가 바뀌면 다음 기기가 이어 받고, 같은 사건을 두 번 쓰지 않도록 지금의 `.lt(event_count)` 조건부 쓰기를 그대로 쓴다.
  - `ReactionBoard`가 원격 좌석 여럿을 받는다(반응 말풍선은 지금 프로필 말풍선 방식).
  - `GameOverBar`가 순위대로(빠진 사람은 "빠짐"과 함께 아래) 보이고, 결과 카드의 돈은 `match_money`의 내 줄을 보인다.
  - 판 도중 나가기는 `leave_match`를 부르고 대기실로 간다(2좌석은 지금 그대로).
- [ ] **Step 1: 실패하는 시험을 쓴다** — `운전_기기만_컴퓨터_수를_쓴다`, `운전_기기가_빠지면_다음_좌석이_이어_둔다`, `놓친_사람의_차례는_운전_기기가_대신_둔다`, `결과는_순위대로이고_빠진_사람은_아래다`; UI: `4인_판의_명패_넷과_순위_결과가_화면_안에_있다`(L·AX5 캡처 `group-match`, `group-result`).
- [ ] **Step 2–5:** 실패 확인 → 구현 → 단위·`GroupMatchUITests`·`LobbyUITests`·`WalletUITests` PASS → 커밋 `feat(p18b): 3–4인 요트 판을 운전 기기로 이어 두고 순위 결과를 보인다`. 명패·결과 화면 다듬기는 Codex에 지시문으로 넘긴다.

### 작업 10: 3–4인 방 화면 잇기

**Files:**
- Merge: Codex 브랜치 `p18b-room-seats-ui`(`RoomCapacity`, 방 만들기 인원, 대기실 4좌석, 로비 상자, 툴바 덮개)
- Modify: `App/Online/Room.swift`(`RoomCapacity.options`: 요트 [2,3,4], 나머지 [2] — 18c에서 [2,4]), `App/Online/RoomStore.swift`(`create(…capacity:)`), `App/AppContainer.swift`(N좌석 `start_room` 응답)
- Test: `Tests/YachtDiceUITests/LobbyUITests.swift`

- [ ] **Step 1: 실패하는 시험을 쓴다** — `요트_방_만들기에서_4명을_고르면_대기실_좌석이_넷이다`, `오목_방은_2명만_고를_수_있다`(18b 제한), `4인_방에서_방장이_시작하면_여럿_가위바위보가_뜬다`(고정 백엔드가 N좌석 `.match`를 준다).
- [ ] **Step 2–5:** 실패 확인 → 구현 → `LobbyUITests` 전체 PASS → 커밋 `feat(p18b): 요트 방을 3–4인으로 열어 시작한다`

### 작업 11: 운영 반영

- [ ] **Step 1:** 운영 시뮬레이션 SQL(`prod-check-group.sql`): 한 트랜잭션에서 계정 셋 + 컴퓨터 하나 4인 방 → 시작(사람 판돈만 묶임) → 가위바위보(손 셋 다 → 다시 → 한 사람) → 방향 → 한 사람 빠짐 → 남은 둘 끝 → 순위·돈 합 0 → 방 대기 → 예외로 되돌림. 로컬 하네스에서 먼저 같은 결과를 본다.
- [ ] **Step 2:** `apply_20261103_group_matches.sql`(begin/commit)을 `supabase db query --linked -f`로, notify-turn 배포.
- [ ] **Step 3:** 확인: 시뮬레이션 RESULT, 기존 운영 E2E 11개, 18a 확인 SQL(`prod-check-rooms.sql`) 다시 통과.
- [ ] **Step 4:** 빌드 번호를 올려 main에 합치고 `DEVELOPMENT_TEAM=9P8KX3RJRR Tools/Release/upload.sh`.

## Claude가 정한 것 (사용자 확인용)

- 판은 `matches` 한 행에 두고 좌석 수·좌석별 계정·표시 정보를 열로 더한다(새 표로 나누면 P15·P17의 트리거·정산을 모두 둘로 갈라야 한다).
- 3–4좌석 판은 대기 행 없이 바로 진행 중으로 만들고 guest 칸을 비워 둔다. 같은 계정으로 빌드 18을 함께 쓰는 기기에서는 방장 쪽 최근 목록에 그 판이 읽히지 않아 빠질 수 있다(빌드 18은 곧 사라지므로 받아들인다).
- 컴퓨터의 가위바위보 손은 서버가 무작위로 정하고, 컴퓨터가 마지막에 남으면 시계 방향으로 바로 정한다.
- 컴퓨터 수와 놓친 사람의 대신 두기는 접속 중인 가장 낮은 좌석의 사람 기기가 쓴다.
- 1등 동점의 판정은 점수 합계가 같을 때이고, 빠진 사람끼리는 늦게 빠진 사람이 위다.
- 결과 확인은 빠지지 않은 사람의 보고가 모두 같을 때 정산한다(빠진 사람은 보고하지 않는다).
