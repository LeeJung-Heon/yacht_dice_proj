# P18c 활쏘기·오목·알까기 4인 토너먼트 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 활쏘기·오목·알까기의 4인 방을 토너먼트로 열어, 서버가 정한 대진의 추첨 연출부터 동시에 열리는 두 준결승, 탈락자의 결승 관전과 반응, 우승자의 판돈 독식 정산, 같은 대기실로 돌아오기까지 끝까지 둔다.

**Architecture:** 토너먼트 하나는 `tournaments` 한 행이 대진·판돈·진행 단계를 들고, 대진 판(준결승 둘·결승·비겨서 다시 두는 판)은 판돈 없는 지금의 2좌석 `matches` 행이라 P15 시계와 가위바위보를 그대로 탄다. 판이 끝나면 트리거와 15초 쓸기가 같은 멱등 함수 `tournament_advance`로 대진을 진행하고, 토너먼트가 끝나면 사람만 센 단계 순위로 `tournament_holds`를 정산한 뒤 방을 대기로 돌린다. 앱은 `TournamentSession`이 서버 상태를 디자이너의 `TournamentPresentation`·`TournamentMatchContext`로 바꾸고, 컴퓨터 상대 판은 사람 기기의 `OnlineMatch`가 컴퓨터 수를 서버에 올리며, 탈락자는 같은 판 행을 쓰기 없이 열어 관전하고 `tournament:<id>` 채널로 반응을 보낸다.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, XCTest UI, supabase-swift 2.55.1(Realtime 포함), Postgres 17 로컬 하네스, pg_cron, Deno Edge Function.

**Spec:** `docs/superpowers/specs/2026-10-28-p18-rooms-lobby-design.md`("결정한 것 — 돈", "4인 토너먼트 (18c)", "화면 문구와 접근성", "완료 기준"). 앞 단계: `docs/superpowers/plans/2026-10-28-p18b-yacht-group.md`, 2좌석 가정 지도 `docs/superpowers/plans/2026-10-28-p18b-two-seat-map.md`, 18b 원장 `.superpowers/sdd/2026-10-28-p18b-yacht-group/progress.md`의 Ruling 줄.

## Global Constraints

- 토너먼트는 활쏘기·오목·알까기의 4인 방이다(`create_room`: 이 셋은 인원 2 또는 4, 요트 2–4, 컵퐁 2). 네 자리가 사람이나 컴퓨터로 모두 차고 사람이 모두 준비·접속 중이어야 시작한다.
- 대진 판은 지금의 2좌석 행 모양(`clock` 배열 2칸, `opening` `{"round":1,"thrown":[false,false]}`로 시작, `seat_count` 2, `seat_uids`·`seats` null)이고 `stake`는 null이다. 컴퓨터가 상대인 판만 `clock`에 `bots` 키(`[false,true]`)가 더 있고 `dropped`·`dropReasons` 키는 두지 않는다(N좌석 갈래를 타지 않게). 방 코드 판, 18a 2인 판, 18b 3–4인 판의 동작과 JSON은 바뀌지 않는다.
- 대진 판의 좌석: 사람끼리는 대진 앞 칸이 좌석 0(방장 칸 `host_uid`)이고, 컴퓨터가 끼면 사람이 좌석 0, 컴퓨터가 좌석 1(`guest_uid` null, `guest_bot` 단계)이다. 컴퓨터 대 컴퓨터 판은 행 없이 서버가 무작위로 바로 정한다.
- 사람 대 컴퓨터 판은 사람 기기가 컴퓨터 수를 두어 올린다. 컴퓨터의 가위바위보 손은 서버가 판마다 먼저 내고, 컴퓨터가 이기면 서버가 "먼저"를 고른다.
- 판돈: 사람이 둘 이상이면 시작 순간 사람마다 방 판돈을 `tournament_holds`에 묶고(하나라도 모자라면 시작이 거절되고 아무것도 묶이지 않는다), 사람이 하나면 돈 없이 연다. 상금 `pot` = 판돈 × 사람 수다.
- 돈 순위는 사람만 센다: 우승 1 > 준우승 2 > 준결승 탈락(둘 다 없어 떨어진 사람 포함) 3. 사람 1등(들)이 모든 묶음(계정을 지운 사람이 남긴 `forfeit` 포함)을 똑같이 나누고 나누어떨어지지 않는 원은 방 좌석 순서대로 1원씩 주며, 사람이 모두 같은 순위면 모두 돌려준다. 합은 언제나 0이다.
- 대진 규칙: 비기면 같은 두 사람이 가위바위보부터 새 판으로 다시 둔다. 무효(`abandoned`)면 시계의 `present`가 참인 쪽이 올라가고, 둘 다 없으면 둘 다 떨어진다. 한 준결승만 둘 다 떨어지면 다른 준결승 승자가 부전승으로 우승하고, 두 준결승이 모두 그렇거나 결승이 둘 다 없어 무효면 토너먼트 전체가 무효로 모두 돌려받는다. 대진 판에서 스스로 나가면 바로 진다.
- 결과 확인: 서버가 끝낸 판(`timeout`·`away`·`void`)은 그대로 믿는다. 앱이 끝낸 판은 그 판의 사람 좌석 보고가 모두 판과 같아야 하고, 하나라도 다르면 묶음을 모두 돌려주고 관리자에게 알리되 대진은 이어지며, 토너먼트가 끝난 뒤 10분 동안 보고가 모자라도 반박이 없으면 대진대로 정산한다.
- 시계 값은 P15 그대로다: 가위바위보 8000ms, 자리 비움 몫 300000ms, 접속 소식 25초, 놓침 3번, 마감 유예 1500ms, 쓸기 15초.
- 예전 앱(빌드 19·20)은 토너먼트 방에 앉지 못한다: `join_room`·`respond_invite`가 새 인자 `p_tournaments`(기본 false)가 참이 아니면 토너먼트 방을 `rules version mismatch`로 거절한다(예전 앱은 이 오류를 업데이트 안내로 보인다).
- 관전 반응은 탈락자만 보내고, 보내기 간격 `ReactionBoard.defaultCooldown`(3초), 말풍선 유지 `ReactionBoard.defaultBurstDuration`(3.3초), 토픽 `tournament:<id 소문자>`, 이벤트 `cheer`, 페이로드 `{"emoji","seat"}`다.
- 문구는 한국어 `~다` 체, 돈은 🪙 + `Won.text`다. 화면 그리기는 디자이너 브랜치를 그대로 쓰고 다듬기는 Codex에 지시문으로 넘긴다.
- 작업 위치: 18b가 main에 합쳐진 뒤 main에서 만든 워크트리의 `feat/p18c-tournament`. 마이그레이션 `supabase/migrations/20261104_tournaments.sql`(앞 마이그레이션의 함수는 `create or replace`로 본문을 옮겨 고친다), SQL 시험 `Tools/SQLTests/test_tournament.py`. 시뮬레이터 07101F69-0863-40E5-A7F7-0D7822F6A174, derivedDataPath `/private/tmp/p18c-build`, Swift 파일을 더하면 `xcodegen generate`를 먼저 돌린다.

## Review Focus

- 두 준결승이 거의 같은 때 끝나거나 쓸기가 끝 트리거와 겹쳐도 결승 행은 하나만 생겨야 한다(작업 3 `test_대진_진행은_여러_번_불러도_결승을_하나만_연다`).
- 사람 대 컴퓨터 판에서 컴퓨터 차례에 사람이 앱을 내리면 판이 끝없이 늘어나지 않고 사람의 자리 비움 몫이 흘러 컴퓨터가 이겨야 한다(작업 1 `test_컴퓨터_차례에_사람이_없으면_자리_비움이_흘러_컴퓨터가_이긴다`).
- 결승을 기다리다 앱을 내린 사람이 결승 알림이나 이어하기로 돌아오면 결승 판이 머리띠와 함께 열리고 끝나면 토너먼트 화면으로 가야 한다(작업 9 `토너먼트_행을_알림으로_열면_세션을_붙여_머리띠를_준다`).
- 준결승에서 진 사람이 대기실로 간 동안 방은 토너먼트 진행 중으로 남고, 대기실 쓸기·컴퓨터 판 끝내기·앱의 메뉴로 가기가 방을 대기로 되돌리지 않아야 한다(작업 2 `test_토너먼트_중인_방은_쓸기와_컴퓨터_판_끝내기가_건드리지_않는다`, 작업 9 `토너먼트_중인_방에서는_컴퓨터_판_끝내기를_부르지_않는다`).
- 예전 앱이 로비에서 토너먼트 방이나 그 초대를 눌러도 앉지 못하고 업데이트 안내를 받아야 한다(작업 2 `test_토너먼트를_모르는_앱은_4인_방에_들어오지_못한다`).

---

### 작업 1: 2좌석 컴퓨터 좌석 판

**Files:**
- Create: `supabase/migrations/20261104_tournaments.sql`, `Tools/SQLTests/test_tournament.py`

**Interfaces:**
- Produces:
  - `matches.guest_bot text check (guest_bot in ('easy','normal','hard'))`(손님 좌석이 컴퓨터면 단계), `matches.tournament_id uuid`(외래 키 없는 꼬리표, `room_id`와 같은 까닭), `matches.bracket_game smallint check (bracket_game between 0 and 2)`(0 준결승 A, 1 준결승 B, 2 결승). 트리거 `matches_guard_tournament`(SECURITY DEFINER 아님): `authenticated`가 세 열을 넣거나 바꾸면, 또는 `guest_bot`이 있는 행의 `guest_uid`를 채우면 `tournament is fixed`.
  - `public.open_pair_match(p_game text, p_log jsonb, p_host uuid, p_guest uuid, p_guest_bot text, p_room uuid, p_tournament uuid, p_bracket_game smallint) returns public.matches` — `p_guest`와 `p_guest_bot` 가운데 하나만 있다. 6자리 코드 충돌을 다시 뽑아 넣고(start_room과 같은 고리), `stake` null, `opening_initial(2)`, `status` 'playing', 손님 이름은 사람이면 `account_display_name`, 컴퓨터면 `bot_name`. 시계: 사람끼리는 start_room 2인과 같은 `clock_step(null, step opening actors [0,1] 8000)`, 컴퓨터 상대는 `clock_initial(array[false,true]) - 'dropped' - 'dropReasons'`에서 시작해 `pair_bot_rps`가 컴퓨터 손을 낸 뒤 actors `[0]`. 넣는 동안 `yacht.tournament`를 'on'으로 둔다(작업 3의 바쁨 검사를 건너뛴다). 어느 역할에도 실행 권한을 주지 않는다.
  - `public.pair_bot_rps(p_match uuid, p_now timestamptz) returns jsonb` — `guest_bot`이 있고 선공이 정해지지 않았으면: 이번 판에 좌석 1이 안 냈으면 `group_bot_hand(round, 1)`로 손을 넣고 `thrown[1]`을 참으로, `opening.winner`가 1이면 `rps_choose_as(p_match, true, 1, p_now)`. `rps_throw_as`(P15)를 옮겨 와 끝에서 `guest_bot`이 있으면 이 함수를 부른다(사람끼리 갈래는 그대로).
  - `clock_step`의 2좌석(`dropped` 키 없음) tick 마감 갈래: 차례 주인이 컴퓨터(`bots[actor]`)면 놓침을 세지 않고, 사람(`1 - actor`)이 접속 중이면 마감만 `limitMs` 늘리며, 접속 중이 아니면 `awaySince[1-actor]`를 `coalesce(그 값, next_at)`으로 두고 마감을 늘린다. 몫을 다 쓰면 지금 규칙대로 첫 수 뒤면 `away` 승자 1, 첫 수 전이면 `void`다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `test_tournament.py`(도우미 `pair(game='omok', bot='normal')`은 postgres로 `open_pair_match`를 부른다, 컴퓨터 손은 18b `bot_hands`처럼 `alter database … set yacht.bot_hands`로 고정): `test_컴퓨터_좌석_판은_손님_칸이_비고_컴퓨터_손을_먼저_낸다`(`guest_uid is None`, `guest_bot == 'normal'`, `guest_name == '컴퓨터 (보통)'`, `stake is None`, `opening['thrown'] == [False, True]`, `clock['bots'] == [False, True]`, `clock['present'] == [False, True]`, `'dropped' not in clock`, `clock['actors'] == [0]`), `test_비기면_컴퓨터가_새_판에_먼저_다시_낸다`(`bot_hands('1:00')`, 사람 바위 → `opening['round'] == 2`, `thrown == [False, True]`), `test_컴퓨터가_이기면_서버가_먼저를_고른다`(`bot_hands('1:1')`, 사람 바위 → `log['opening']['firstSeat'] == 1`, `turn_seat == 1`, `clock['phase'] == 'play'`), `test_사람이_컴퓨터_수를_늦게_써도_놓침을_세지_않는다`(컴퓨터 차례 마감을 2초 지나게 당긴 뒤 사람이 `turn_seat` 0으로 쓰면 `clock['misses'] == [0, 0]`), `test_컴퓨터_차례에_사람이_있으면_마감만_늘어난다`(마감을 당기고 `match_tick` → `status == 'playing'`, misses `[0,0]`, 새 마감 > now), `test_컴퓨터_차례에_사람이_없으면_자리_비움이_흘러_컴퓨터가_이긴다`(첫 수 뒤, `match_presence(false)`, 마감 당김 → `awaySince[0]`이 채워지고, 그것을 301초 당겨 `clock_sweep` → `status == 'finished'`, `end_reason == 'away'`, `winner_seat == 1`), `test_첫_수_전에_사람이_없으면_무효이고_컴퓨터는_자리에_있다`(가위바위보 중 `awaySince[0]`을 301초 당김 → `status == 'abandoned'`, `clock['present'] == [False, True]`), `test_앱은_컴퓨터_좌석과_토너먼트_꼬리표를_바꿀_수_없다`(사람이 `guest_bot = null`·`guest_uid = 남`·`tournament_id = 아무 uuid`로 쓰면 모두 `tournament is fixed`).
- [ ] **Step 2: 실패를 확인한다** — Run: `Tools/SQLTests/run.sh test_tournament.py` / Expected: FAIL(`open_pair_match` 없음).
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: `Tools/SQLTests/run.sh` / Expected: `SQL TESTS PASS`(사람끼리 2인 판은 `test_p15_clock`·`test_rooms`·`test_lobby`·`test_stakes`가 그대로 지킨다).
- [ ] **Step 5: 커밋한다** — `feat(p18c): 손님 좌석이 컴퓨터인 2좌석 서버 판을 연다`

### 작업 2: 토너먼트 표·시작·읽기 권한·예전 앱 막기

**Files:**
- Modify: `supabase/migrations/20261104_tournaments.sql`, `Tools/SQLTests/test_tournament.py`

**Interfaces:**
- Consumes: 작업 1의 `open_pair_match`, 18a `require_room_host`·`room_reopen`·`rooms_sweep`·`room_leave_others`·`finish_room_bot`·`room_take_seat`·`respond_invite`, 18b `start_room`·`create_room`·`ensure_match_available`·`bot_name`.
- Produces:
  - 표 `public.tournaments(id uuid pk default gen_random_uuid(), room_id uuid, game text not null check (game in ('omok','alkkagi','archery')), stake integer check (stake is null or stake in (10000,50000,100000,500000)), log jsonb not null, entrants jsonb not null, bracket smallint[] not null, games jsonb not null, stage text not null default 'semifinals' check (stage in ('semifinals','final','finished','void')), champion smallint, money text not null check (money in ('none','held','pending','settled','refunded','disputed')), money_due timestamptz, forfeit bigint not null default 0, created_at timestamptz not null default now(), finished_at timestamptz)`. `entrants`는 방 좌석 순서 네 칸 `[{seat, uid, name, avatarStyle, bot}]`, `bracket`은 칸 순서의 방 좌석 넷(준결승 A = 칸 0·1, B = 칸 2·3), `games`는 세 칸 `[{players:[좌석0의 참가자, 좌석1의 참가자], match, winner, how}]`(결승 players는 정해지기 전 `[null,null]`, how는 `played|random|present|bothOut|walkover|null`). RLS를 켜고 `grant select`와 정책 `tournaments_read_entrant using (public.is_tournament_entrant(id, (select auth.uid())))`만 둔다(쓰기는 함수만, 작업 5의 security invoker 전적 뷰가 이 읽기를 쓴다).
  - 표 `public.tournament_holds(tournament_id uuid references public.tournaments(id) on delete cascade, seat smallint check (seat between 0 and 3), uid uuid not null references public.wallets(uid) on delete cascade, amount bigint not null, primary key (tournament_id, seat))`, `public.tournament_hold_take(p_tournament uuid, p_seat smallint, p_uid uuid, p_amount bigint)`(`stake_take`와 같은 규칙과 `insufficient funds`), `public.tournament_hold_release(p_tournament uuid)`.
  - `rooms.current_tournament uuid references public.tournaments(id) on delete set null`. `room_state`·`my_room`이 `currentTournament`를 싣는다. `room_reopen`은 `current_tournament`도 비운다. `rooms_sweep`·`room_leave_others`·`finish_room_bot`은 `current_tournament`가 있는 방을 건드리지 않는다.
  - `create_room`: 활쏘기·오목·알까기는 인원 2·4, 요트 2–4, 컵퐁 2(그 밖은 `invalid capacity`).
  - `public.tournament_draw() returns smallint[]`(0–3의 무작위 순서, 설정 `yacht.tournament_draw`가 `'2,3,0,1'`처럼 있으면 그 값), `public.tournament_coin() returns integer`(0·1 무작위, 설정 `yacht.tournament_coin`이 있으면 그 값). 시험은 `alter database … set`으로 고정한다.
  - `start_room`: 인원 4이고 게임이 셋 가운데 하나면 지금의 컴퓨터 갈래보다 먼저 토너먼트를 연다 — 사람 모두 `ensure_match_available`, 사람이 둘 이상이면 `stake` = 방 판돈·사람마다 `tournament_hold_take`·`money` 'held', 하나면 `stake` null·`money` 'none', `log` = 방장 앱이 보낸 첫 로그, `bracket` = `tournament_draw()`, 준결승 둘은 `tournament_advance`(작업 3, 이 작업에서는 컴퓨터끼리면 `tournament_coin()`으로 winner·how 'random', 아니면 `open_pair_match`만 하는 최소판)로 연다. 방은 `status` 'playing', `current_tournament` = 새 id, `current_match` null. 응답 `{"kind":"tournament","tournament": tournament_state(id)}`.
  - `public.is_tournament_entrant(p_tournament uuid, p_uid uuid) returns boolean`(SECURITY DEFINER, 사람 참가자인가), `public.tournament_state(p_tournament uuid) returns jsonb` — 사람 참가자만(`tournament not found`): `{id, roomId, game, stake, pot, stage, bracket, entrants, games, champion, money:{state, amount, balanceAfter}}`(이 작업에서는 amount·balanceAfter가 null, 작업 4가 채운다).
  - 읽기 권한: `matches_select_members`와 Realtime "participants receive match broadcasts"에 `tournament_id is not null and is_tournament_entrant(tournament_id, auth.uid())`를 더한다(수정·보내기 정책은 그 판의 두 사람 그대로). 새 Realtime 정책 "tournament entrants receive cheers"(select)·"tournament entrants send cheers"(insert): `extension = 'broadcast'`이고 토픽이 `'tournament:' || t.id`인 토너먼트의 사람 참가자.
  - 예전 앱 막기: `join_room(p_room uuid, p_password text default null, p_tournaments boolean default false)`·`respond_invite(p_invite uuid, p_accept boolean, p_tournaments boolean default false)`로 바꾸고 옛 서명은 지운다(`room_take_seat`에도 인자를 넘긴다). 인원 4의 활쏘기·오목·알까기 방은 `p_tournaments`가 참이 아니면 `rules version mismatch`.
- [ ] **Step 1: 실패하는 시험을 쓴다** — 도우미 `tournament_room(humans, bots, stake=10000, game='archery')`(방장 좌석 0, 손님은 `join_room(…, true)`로 앉아 준비, 컴퓨터가 뒤를 채움), `start_t(host, rid, draw='2,3,0,1', coin=None)`. `test_활쏘기_4인_방을_만들_수_있고_컵퐁은_2인만이다`(archery·omok 4 OK, alkkagi 3·cuppong 4는 `invalid capacity`, yacht 3 OK), `test_네_자리가_모두_차야_시작한다`(사람 둘·컴퓨터 하나면 `not ready`, tournaments 0행), `test_토너먼트를_모르는_앱은_4인_방에_들어오지_못한다`(`join_room(rid, null)` → `rules version mismatch`, `join_room(rid, null, true)` → OK, 2인 방의 `join_room(rid2, null)` → OK, 초대 `respond_invite(inv, true)` → `rules version mismatch`, `respond_invite(inv, true, true)` → OK), `test_사람_넷이면_대진대로_두_준결승을_열고_넷의_판돈을_묶는다`(`out['kind'] == 'tournament'`, `bracket == [2,3,0,1]`, `games[0]['players'] == [2,3]`, `games[1]['players'] == [0,1]`, `games[2]['players'] == [None, None]`, `pot == 40000`, `money['state'] == 'held'`; 준결승 A 행 `host_uid == people[2]`·`guest_uid == people[3]`·`stake is None`·`bracket_game == 0`·`tournament_id`·`room_id == rid`·`opening == {'round':1,'thrown':[False,False]}`·`'bots' not in clock`; 네 지갑 `(990000, 10000)`; `tournament_holds` 좌석 `'0,1,2,3'`; 방 `('playing', tid, None)`), `test_컴퓨터끼리_준결승은_서버가_바로_정한다`(사람 좌석 0·1, 컴퓨터 2·3, coin `'1'` → `games[0] == {'players':[2,3],'match':None,'winner':3,'how':'random'}`, `pot == 20000`, 묶음 좌석 `'0,1'`), `test_사람과_컴퓨터_준결승은_사람이_좌석_0인_컴퓨터_좌석_판이다`(사람 0·1·2, 컴퓨터 3, draw `'3,0,1,2'` → `games[0]['players'] == [0,3]`, 그 행 `host_uid == people[0]`·`guest_bot == 'normal'`), `test_사람이_하나면_판돈_없이_연다`(`money['state'] == 'none'`, `stake is None`, `pot == 0`, 지갑 `(1000000, 0)`), `test_시작할_때_판돈이_모자란_사람이_있으면_아무것도_묶지_않는다`(준비 뒤 손님 잔액을 5000으로 → `insufficient funds`, tournaments 0행, 묶음 0행, 방 'waiting'), `test_토너먼트_참가자는_모든_대진_판을_읽고_다른_사람은_못_읽는다`(준결승 B의 사람이 A 행을 읽으면 1행·고치면 0행, 남은 0행), `test_참가자만_토너먼트_채널을_주고받는다`(`test.topic`을 `tournament:<id>`로 두고 참가자 insert OK, 남은 RLS 오류, 참가자가 남의 준결승 `match:<id>`에 insert하면 RLS 오류), `test_대기실_상태에_진행_중인_토너먼트가_보인다`(`room_state`·`my_room`의 `currentTournament == tid`), `test_토너먼트_중인_방은_쓸기와_컴퓨터_판_끝내기가_건드리지_않는다`(손님 `seen_at`을 2분 당겨 `rooms_sweep()` 뒤에도 좌석이 있고, 방장의 `finish_room_bot` 뒤에도 방 'playing').
- [ ] **Step 2: 실패를 확인한다** — Run: `Tools/SQLTests/run.sh test_tournament.py` / Expected: FAIL(`tournaments` 없음).
- [ ] **Step 3: 구현한다** — 이미 있는 시험(`test_lobby.py` 등)의 `join_room`·`respond_invite` 두 인자 호출은 기본값으로 그대로 지난다.
- [ ] **Step 4: 통과를 확인한다** — Run: `Tools/SQLTests/run.sh` / Expected: `SQL TESTS PASS`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 4인 방을 시작하면 서버가 대진을 뽑아 두 준결승을 연다`

### 작업 3: 대진 진행

**Files:**
- Modify: `supabase/migrations/20261104_tournaments.sql`, `Tools/SQLTests/test_tournament.py`

**Interfaces:**
- Consumes: 작업 1·2, 18b `leave_match`·`clock_store`, 18a `room_reopen`.
- Produces:
  - `public.tournament_advance(p_tournament uuid) returns void` — 토너먼트 행을 잠그고 바뀐 것이 없을 때까지 아래를 되풀이한 뒤 행을 한 번만 쓴다(멱등). 정해지지 않은 판(winner·how 모두 null)마다: players가 둘 다 컴퓨터면 `players[tournament_coin()]`·'random'; match가 없고 players가 정해졌으면 한쪽이 계정을 지운 참가자(`entrants[].left`, 작업 4)면 다른 쪽 'present', 아니면 `open_pair_match`; match 행이 finished이고 `winner_seat`이 있으면 `players[winner_seat]`·'played'; finished이고 `winner_seat`이 null이면 같은 players로 새 판을 열어 match를 바꾼다; abandoned면 `clock.present`가 참인 좌석 하나의 참가자가 'present', 없으면 winner null·'bothOut'. 두 준결승이 모두 정해지면: 둘 다 winner가 있으면 결승 players = `[A 승자, B 승자]`(컴퓨터가 끼면 사람이 앞)·stage 'final', 하나만 bothOut이면 결승 how 'walkover'·winner = 다른 승자, 둘 다 bothOut이면 stage 'void'. 결승이 winner로 정해지면 champion·stage 'finished', bothOut이면 'void'. stage가 finished·void가 되는 쓰기에서 `finished_at`, `room_reopen`(그 방의 `current_tournament`가 이 토너먼트일 때), `tournament_money_evaluate`(작업 4, 이 작업에서는 void면 `tournament_hold_release`·money 'refunded'만).
  - 트리거 `tournaments_match_ended` after update on matches `when (old.status is distinct from new.status and new.tournament_id is not null and new.status in ('finished','abandoned'))`: `tournament_advance`를 `begin … exception when others then raise warning`으로 부른다(판 끝 쓰기를 막지 않는다).
  - `public.tournament_sweep() returns void` + `cron.schedule('tournament-sweep', '15 seconds', …)`: stage가 semifinals·final인 토너먼트마다 따로 `tournament_advance`(작업 4가 돈 기한을 더한다).
  - `public.tournament_busy(p_uids uuid[]) returns boolean` — 진행 중 토너먼트에서 정해지지 않은 판의 players이거나 준결승을 이기고 결승을 기다리는 사람이 있는가. `ensure_match_available`이 `yacht.tournament`가 'on'이 아닐 때 이것이 참이면 `match in progress`.
  - `leave_match`: `tournament_id`가 있는 2좌석 판도 받는다 — 부른 좌석의 `present`를 거짓으로 두고 `clock.started`면 end `{'reason':'away','winner':1-s}`, 아니면 `{'reason':'void'}`로 `clock_store`(일반 2좌석 판은 지금처럼 `not a group match`).
- [ ] **Step 1: 실패하는 시험을 쓴다** — 도우미 `play_out(mid, winner_seat)`(두 사람이 가위바위보를 마치고 이긴 쪽이 status finished·winner_seat를 쓴다, None이면 비김), `time_out(mid, loser_seat)`(진 쪽 마감을 세 번 당겨 서버 시간 초과), `void_out(mid, present=[True, False])`(첫 수 전 몫 소진으로 무효). `test_두_준결승이_끝나면_결승을_열고_결승이_끝나면_우승자와_방이_대기로_돌아온다`(A 좌석 0 승 → `games[0] == {'players':[2,3],…,'winner':2,'how':'played'}`, 결승 행 없음; B 좌석 1 승 → 결승 행 `host_uid == people[2]`·`guest_uid == people[1]`·`bracket_game == 2`, `stage == 'final'`; 결승 좌석 0 승 → `champion == 2`, `stage == 'finished'`, 방 `('waiting', None)`·좌석 준비 모두 거짓), `test_준결승이_비기면_같은_두_사람이_가위바위보부터_다시_둔다`(`games[0]['match']`가 새 id, 새 행 host·guest 같음·`opening == {'round':1,'thrown':[False,False]}`, 옛 행 finished·winner None, `games[0]['winner'] is None`), `test_첫_수_전에_한_사람만_있으면_그_사람이_올라간다`(`void_out(A, [True, False])` → `winner == 2`, `how == 'present'`), `test_둘_다_없으면_둘_다_떨어지고_다른_준결승_승자가_부전승으로_우승한다`(A bothOut, B 좌석 0 승 → `games[2]['how'] == 'walkover'`, `champion == 0`, 결승 행 없음), `test_두_준결승이_모두_비면_판_전체가_무효로_돌아간다`(`stage == 'void'`, `money == 'refunded'`, 네 지갑 `(1000000, 0)`, 방 'waiting'), `test_결승에_둘_다_없으면_판_전체가_무효다`, `test_결승이_컴퓨터끼리면_서버가_바로_정한다`(사람 하나 좌석 0, draw `'0,1,2,3'`, coin `'0'`: 사람이 A에서 시간 초과로 지면 결승 `players == [1,2]`·`how == 'random'`·`champion == 1`·stage 'finished'·결승 행 없음), `test_판_도중_나가면_상대가_올라간다`(첫 수 뒤 `leave_match` → 행 `end_reason == 'away'`·`winner_seat == 1`, `games[0]['winner'] == 3`; 첫 수 전이면 'present'로 상대), `test_결승을_기다리는_사람은_다른_방에서_판을_열_수_없다`(A 승자가 다른 2인 방을 만들어 시작하면 `match in progress`, A 패자는 같은 일이 OK), `test_대진_진행은_여러_번_불러도_결승을_하나만_연다`(두 준결승 뒤 `tournament_advance` 두 번과 `tournament_sweep()` → `bracket_game = 2`인 행 1개).
- [ ] **Step 2: 실패를 확인한다** — Run: `Tools/SQLTests/run.sh test_tournament.py` / Expected: FAIL.
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: `Tools/SQLTests/run.sh` / Expected: `SQL TESTS PASS`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 준결승이 끝나면 결승을 열고 비김·무효·나가기를 대진 규칙대로 잇는다`

### 작업 4: 토너먼트 판돈과 결과 확인

**Files:**
- Modify: `supabase/migrations/20261104_tournaments.sql`, `Tools/SQLTests/test_tournament.py`

**Interfaces:**
- Consumes: 작업 2의 `tournament_holds`, 작업 3의 `tournament_advance`·`tournament_sweep`, P17 `wallet_credit`·`match_reports`·`wallet_disputes`·`prepare_account_deletion`, 18b `report_match_result`.
- Produces:
  - `public.tournament_ranks(t public.tournaments) returns jsonb` — `[{seat, rank}]`(champion 1, 결승의 다른 쪽 2, 나머지 3).
  - `public.tournament_settle(p_tournament uuid) returns text` — 사람만 센 1등들이 묶음 합 + `forfeit`을 나누고(남는 원은 방 좌석 순서), 1등이 아닌 사람 참가자가 없거나(사람이 모두 같은 순위) 1등의 묶음이 없으면 `tournament_hold_release`로 'refunded'(18b `settle_ranked`와 같은 조건, 계정을 지운 참가자도 사람으로 센다). 돈 줄은 이긴 사람 `wallet_credit(…,'win', game, 토너먼트 id, '4인 토너먼트')`(받은 몫 − 자기 묶음), 진 사람 'loss' −묶음, 같은 `match_id`·`opponent`.
  - `public.tournament_money_evaluate(p_tournament uuid) returns text` — money가 held·pending이 아니면 그대로 돌려준다. 이 토너먼트의 앱이 끝낸 판(`status` finished·`end_reason` null) 가운데 사람 좌석 보고가 판과 다르면(`not finished` 또는 `winner is distinct from winner_seat`) 묶음을 돌려주고 'disputed'·`wallet_disputes(match_id = 그 판)`. stage void면 'refunded'. stage finished이고 그 판들의 사람 좌석 보고가 모두 있으면 `tournament_settle`, 모자라면 'pending'·`money_due = now() + interval '10 minutes'`(처음 한 번).
  - `public.tournament_money_force(p_tournament uuid)` — 다툼이 없으면 보고가 모자라도 대진대로 정산. `tournament_sweep`이 `money = 'pending' and money_due < now()`인 토너먼트마다 부른다.
  - `report_match_result`: `tournament_id`가 있는 판(stake null)의 보고도 사람 좌석이면 저장하고 `tournament_money_evaluate`를 부른다.
  - 계정 삭제: `public.tournament_force_for(p_uid uuid)`(그 사람의 묶음이 있는 pending 토너먼트를 먼저 정산), `public.tournament_leave_deleted(p_tournament uuid, p_uid uuid)`(그 사람의 묶음을 지우며 `forfeit`에 더하고 `entrants[seat].left = true`, `uid`·`name`을 대리 계정·'탈퇴한 사용자'로 바꾼 뒤 `tournament_advance`). `prepare_account_deletion`이 settlement_force_for 다음에 둘을 부른다(그 사람의 진행 중 대진 판은 지금의 2좌석 갈래가 상대 승리로 끝낸다).
  - `tournament_state.money`: `{state, amount, balanceAfter}` — amount·balanceAfter는 부른 사람의 이 토너먼트 win·loss 줄(정산 전이면 null).
- [ ] **Step 1: 실패하는 시험을 쓴다** — `test_사람_넷이면_우승자가_네_판돈을_모두_받고_합이_0이다`(판돈 1만, 세 판 모두 `time_out` → 끝나자마자 `money == 'settled'`, 우승자 `(1030000, 0)`, 나머지 셋 `(990000, 0)`, 네 잔액 합 4000000, 우승자 줄 `('win', 30000, '4인 토너먼트', tid)`), `test_우승자가_컴퓨터면_가장_높이_올라간_사람이_받는다`(사람 0·1, 컴퓨터 2·3, draw `'0,2,1,3'`: A는 사람 0이 앱으로 끝내고 보고, B는 사람 1 시간 초과, 결승에서 사람 0 `leave_match` → 사람 0 `(1010000, 0)`, 사람 1 `(990000, 0)`), `test_사람이_모두_같은_단계에서_떨어지면_모두_돌려받는다`(사람 둘 모두 컴퓨터에게 시간 초과 → `money == 'refunded'`, 지갑 `(1000000, 0)`), `test_앱이_끝낸_판은_사람_보고가_모두_같아야_바로_정산한다`(준결승 둘을 `play_out`, 결승 `time_out` → 'pending'; 네 사람이 자기 준결승을 같게 보고하면 'settled'), `test_보고가_다르면_모두_돌려주고_관리자에게_알리며_대진은_이어진다`(A 패자가 자기 승리로 보고 → 'disputed', 네 지갑 `(1000000, 0)`, `wallet_disputes` 1행; 이어서 B가 끝나면 결승 행이 열린다; 끝나도 'disputed'), `test_보고가_모자라도_10분_뒤_대진대로_정산한다`(`money_due`를 당기고 `tournament_sweep()` → 'settled'), `test_판_중에_계정을_지우면_판돈은_판에_남고_상대가_올라간다`(A 진행 중 `prepare_account_deletion(people[2], ghost)` → A 행 'away' 승자 1, `games[0]['winner'] == 3`, `forfeit == 10000`, `entrants[2]['name'] == '탈퇴한 사용자'`, 끝나면 우승자 순증 30000), `test_결승을_기다리던_사람이_계정을_지우면_결승_상대가_올라간다`(A 승자 삭제 뒤 B가 끝나면 `games[2]['how'] == 'present'`, champion = B 승자), `test_내_돈_결과를_토너먼트_상태로_읽는다`(우승자 `money == {'state':'settled','amount':30000,'balanceAfter':1030000}`, 패자 `amount == -10000`).
- [ ] **Step 2: 실패를 확인한다** — Run: `Tools/SQLTests/run.sh test_tournament.py` / Expected: FAIL.
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: `Tools/SQLTests/run.sh` / Expected: `SQL TESTS PASS`(18b `test_group.py`의 계정 삭제·정산 시험 포함).
- [ ] **Step 5: 커밋한다** — `feat(p18c): 사람만 센 단계 순위로 우승자가 토너먼트 판돈을 모두 받는다`

### 작업 5: 전적과 결승 알림

**Files:**
- Modify: `supabase/migrations/20261104_tournaments.sql`, `Tools/SQLTests/test_tournament.py`, `supabase/functions/notify-turn/notification.ts`, `supabase/functions/notify-turn/index.ts`, `supabase/functions/notify-turn/notify_test.ts`

**Interfaces:**
- Consumes: 작업 3·4, 18b `records`·`account_records`·`account_game_record`, `matches_turn_webhook()`(행 전체를 `{type, table, record, old_record}`로 보낸다).
- Produces:
  - `records`(빌드 18이 읽는다)·`account_records`·`account_game_record`는 `tournament_id`가 있는 대진 판 행을 세지 않는다. `account_records`·`account_game_record`는 stage 'finished'인 토너먼트의 사람 참가자마다 한 판을 더한다: `public.tournament_outcome(t public.tournaments, p_seat integer) returns text`(사람만 센 순위가 1이면 'win', 사람이 모두 같은 순위면 'draw', 나머지 'loss', `authenticated`에 실행 권한). 무효 토너먼트는 세지 않는다.
  - 트리거 `tournaments_final_webhook after update of stage on public.tournaments for each row when (old.stage = 'semifinals' and new.stage = 'final') execute function public.matches_turn_webhook()`.
  - `notification.ts`: `export function planTournamentNotification(hook: Webhook): { uids: string[]; title: string; matchID: string } | null` — `table === 'tournaments'`이고 stage가 semifinals → final이면 `games[2].players`의 사람 참가자 uid들에게 `[${게임 이름}] 결승이 열렸어요!`, `matchID = games[2].match`. `planNotification`은 지금처럼 matches만 본다(컴퓨터 손님 차례는 `guest_uid`가 null이라 보내지 않는다). `index.ts`가 tournaments 갈래로 여러 uid에 `notificationPayload(plan, matchID)`를 보낸다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — SQL: `test_토너먼트는_전적에_한_판으로_센다`(끝난 4인 토너먼트 뒤 `account_records`의 archery: 우승자 `(1, 0, 0)`, 준결승 패자 `(0, 1, 0)`, `account_game_record(우승자, 'archery') == {'wins':1,'games':1}`), `test_사람이_모두_같은_순위면_무승부로_센다`, `test_예전_전적_뷰는_토너먼트_판을_세지_않는다`(`records`에 대진 판의 player 줄이 없다), `test_무효_토너먼트는_전적에_없다`, `test_결승이_열리면_결승_진출자_웹훅을_보낸다`(`net.calls`에 `body->>'table' = 'tournaments'`·`record.stage = 'final'` 1행, 컴퓨터끼리 결승이면 0행). Deno: `planTournamentNotification: 결승이 열리면 사람 결승 진출자 둘에게 보낸다`(uids 둘, title `[활쏘기] 결승이 열렸어요!`, matchID), `planTournamentNotification: 컴퓨터 결승 진출자는 빼고 보낸다`, `planTournamentNotification: 결승이 아닌 단계 바뀜은 보내지 않는다`, `planNotification: 컴퓨터 손님 차례는 보내지 않는다`.
- [ ] **Step 2: 실패를 확인한다** — Run: `Tools/SQLTests/run.sh test_tournament.py`와 `cd supabase/functions/notify-turn && deno test` / Expected: FAIL.
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: `Tools/SQLTests/run.sh && (cd supabase/functions/notify-turn && deno test)` / Expected: `SQL TESTS PASS`, deno `0 failed`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 토너먼트를 전적에 한 판으로 세고 결승이 열리면 알린다`

### 작업 6: 앱이 토너먼트 상태와 컴퓨터 좌석 행을 읽는다

**Files:**
- Create: `App/Online/Tournament.swift`
- Modify: `App/Online/Room.swift`, `App/Online/MatchRow.swift`, `App/Online/RoomStore.swift`
- Test: `Tests/YachtDiceTests/TournamentDecodingTests.swift`, `Tests/YachtDiceTests/TournamentServiceTests.swift`

**Interfaces:**
- Consumes: 작업 2–4의 `tournament_state`·`start_room` 응답·대진 판 행.
- Produces:
  - `struct TournamentEntrant: Decodable, Equatable, Sendable { let seat: Int; let uid: UUID?; let name: String; let avatarStyle: Int?; let bot: String? }`
  - `struct TournamentGame: Decodable, Equatable, Sendable { enum How: String, Decodable, Sendable { case played, random, present, bothOut, walkover }; let players: [Int?]; let match: UUID?; let winner: Int?; let how: How? }`
  - `struct TournamentMoney: Decodable, Equatable, Sendable { enum State: String, Decodable, Sendable { case noStake = "none", held, pending, settled, refunded, disputed }; let state: State; let amount: Int?; let balanceAfter: Int? }`
  - `struct TournamentState: Decodable, Equatable, Sendable { enum Stage: String, Decodable, Sendable { case semifinals, final, finished, void }; let id: UUID; let roomId: UUID?; let game: String; let stake: Int?; let pot: Int; let stage: Stage; let bracket: [Int]; let entrants: [TournamentEntrant]; let games: [TournamentGame]; let champion: Int?; let money: TournamentMoney; func seat(of uid: UUID) -> Int? }`
  - `RoomState.currentTournament: UUID?`(`var … = nil`, 키가 없으면 nil), `RoomStartResponse.tournament(TournamentState)`(`kind` "tournament").
  - `MatchRow.guestBot: String?`, `tournamentId: UUID?`, `bracketGame: Int?`(키 `guest_bot`·`tournament_id`·`bracket_game`, 읽기만 하고 인코드하지 않는다). 2좌석 `seats(localUid:)`의 손님은 `SeatPlayer(id: guestUid?.uuidString, name: guestName, bot: guestBot)`.
  - `RoomBackend.joinRoom`·`respond`의 RPC가 `p_tournaments: true`를 싣는다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — 작업 2–4 하네스에서 뽑은 실제 JSON을 18b `GroupMatchSampleTests`처럼 문자열로 붙인다(`start_room` 4인 응답, 컴퓨터 좌석 대진 판 행, 끝난 `tournament_state`, `room_state`). `TournamentDecodingTests`: `토너먼트_시작_응답을_읽는다`(`.tournament(state)`, `state.bracket == [2,3,0,1]`, `games[0].players == [2,3]`, `money.state == .held`, `pot == 40000`), `컴퓨터_좌석_행은_손님이_컴퓨터다`(`guestBot == "normal"`, `bracketGame == 0`, `clock?.bots == [false, true]`, `seatParticipants(localID:players: row.seats(localUid:))`의 둘째가 `.bot(.normal)`), `끝난_토너먼트의_우승자와_돈을_읽는다`(`champion`, `games[2].how == .played`, `money == .init(state: .settled, amount: 30000, balanceAfter: 1030000)`), `대기실_상태의_진행_중인_토너먼트를_읽는다`, `예전_대기실_상태도_읽는다`(`currentTournament == nil`). `TournamentServiceTests`(`SupabaseClockTransportTests`의 URLProtocol 대역 방식): `입장과_초대_수락은_토너먼트를_안다고_알린다`(`rpc/join_room`·`rpc/respond_invite` 요청 본문에 `"p_tournaments":true`).
- [ ] **Step 2: 실패를 확인한다** — Run: `xcodebuild -project YachtDice.xcodeproj -scheme YachtDice -destination id=07101F69-0863-40E5-A7F7-0D7822F6A174 -derivedDataPath /private/tmp/p18c-build -collect-test-diagnostics never -only-testing:YachtDiceTests/TournamentDecodingTests -only-testing:YachtDiceTests/TournamentServiceTests test` / Expected: 빌드 실패(형 없음).
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: 위 명령과 `-only-testing:YachtDiceTests/MatchRowTests -only-testing:YachtDiceTests/RoomStoreTests -only-testing:YachtDiceTests/GroupMatchSampleTests` / Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 앱이 토너먼트 상태와 컴퓨터 좌석 대진 판을 읽는다`

### 작업 7: 판 세션의 컴퓨터 좌석과 관전

**Files:**
- Modify: `App/Game/OnlineMatch.swift`, `App/Online/SupabaseTurnTransport.swift`, `App/AppContainer.swift`(`launchOmok`·`launchArchery`·`launchAlkkagi`·`launchSupabaseMatch`·`openSupabaseMatch`)
- Test: `Tests/YachtDiceTests/OnlineMatchTournamentTests.swift`, `Tests/YachtDiceTests/SupabaseClockTransportTests.swift`, `Tests/YachtDiceTests/AppContainerTests.swift`

**Interfaces:**
- Consumes: 작업 6의 `MatchRow.guestBot`, 지금의 `OnlineMatch.Computer`·`computer(for:)`·`InMemoryTurnTransport`.
- Produces:
  - 전송과 컴퓨터가 함께 있는 `OnlineMatch`: 컴퓨터 수도 사람 수와 같은 `publish()`로 올리고, 가위바위보는 `.online(localSeat:)` 그대로 서버 결정을 받으며, `opponentPresent`는 늘 참이다.
  - `OnlineMatch.init(…, spectating: Bool = false)`: 참이면 `OpeningSession`을 만들지 않고(선공은 `transport.openingStatus`의 결정으로만 연다) `localSeat` nil·`play(_:)` 거짓·컴퓨터 없음·`publish`·`sendReaction`·`publishLive`를 하지 않는다. `var isSpectating: Bool { get }`, `func leave() async`(`transport?.leaveMatch()`).
  - `SupabaseTurnTransport.init(client:matchID:realtimeEnabled:initialOpening:initialClock:spectating: Bool = false)`: 참이면 `reportPresence`·`tick`·`publish`·`sendLive`·`sendReaction`을 서버에 보내지 않고 채널 Presence를 `track`하지 않는다(받기만 한다).
  - `AppContainer.openSupabaseMatch(_ row: MatchRow, spectating: Bool = false) -> Bool`과 `openSupabaseMatch(_:localUid:transport:spectating:)`: 관전이면 참가자를 모두 `.remote(playerID: uid ?? "bot-<좌석>", name:)`으로 두고 "내 자리가 없다" 검사를 건너뛴다. `launchSupabaseMatch`의 손님 검사는 `guestUid != nil || guestBot != nil || seatCount > 2`.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `OnlineMatchTournamentTests`: `컴퓨터_좌석_판은_컴퓨터_수를_서버에_올린다`(오목, 참가자 `[.human, .bot(.normal)]`, 선공 1로 연 로그, `InMemoryTurnTransport.pair()`의 한쪽, 바로 두는 컴퓨터 → 반대편이 `eventCount == 1`인 갱신 하나를 받고 `match.currentSeat == 0`), `컴퓨터_좌석_판의_상대는_늘_자리에_있다`(Presence가 비어도 `opponentPresent == true`), `관전_판은_입력과_전송_없이_원격_수를_재생한다`(`isSpectating`, `opening == nil`, `localSeat == nil`, `await play(move) == false`, 원격이 둔 수 하나 뒤 `log.moves.count == 1`, 관전 쪽 전송이 보낸 것 0), `관전_판은_서버_가위바위보_결정으로_연다`(`openingStatus` 결정 `Opening(firstSeat: 1, seed: 7)` → `log.opening` 같음). `SupabaseClockTransportTests`: `관전_전송은_접속_소식과_시계를_부르지_않는다`(`reportPresence(true)`·`tick()` 뒤 요청 0). `AppContainerTests`: `컴퓨터_좌석_행을_열면_컴퓨터가_붙은_서버_판이다`(`.playingOmok`, 참가자 `[.human, .bot(.normal)]`, 모드 `.online`), `토너먼트_관전자는_자리_없이_결승을_연다`(`.playingArchery(match)`, `match.isSpectating`).
- [ ] **Step 2: 실패를 확인한다** — Run: `xcodebuild … -only-testing:YachtDiceTests/OnlineMatchTournamentTests -only-testing:YachtDiceTests/SupabaseClockTransportTests -only-testing:YachtDiceTests/AppContainerTests test` / Expected: FAIL.
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: 위 명령과 `-only-testing:YachtDiceTests/OnlineMatchTests -only-testing:YachtDiceTests/OnlineMatchComputerTests -only-testing:YachtDiceTests/OnlineMatchClockTests -only-testing:YachtDiceTests/OnlineOpeningTests` / Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 사람 기기가 컴퓨터 상대 서버 판을 두고 탈락자는 쓰기 없이 관전한다`

### 작업 8: 토너먼트 세션과 응원 채널

**Files:**
- Merge: Codex 브랜치 `feat/p18c-tournament-ui`(`App/Views/Tournament/`의 `TournamentPresentation`·`TournamentDrawView`·`TournamentBracketView`·`TournamentChampionView`·`TournamentWaitingView`·`TournamentEliminatedPopup`·`SpectatorBanner`·`TournamentMatchBand`(`TournamentMatchContext`·`TournamentSpectators`·`TournamentMatchHeader`)·미리보기 화면, 세 판 화면의 `tournament:` 입력, `TournamentUITests`·`TournamentMatchUITests`)
- Create: `App/Online/TournamentBackend.swift`, `App/Game/TournamentSession.swift`
- Test: `Tests/YachtDiceTests/TournamentSessionTests.swift`

**Interfaces:**
- Consumes: 작업 6의 `TournamentState`, 디자이너의 `TournamentPresentation(players:bracket:semifinalWinners:champion:pot:stage:)`·`TournamentPlayer(id:name:avatarStyle:isBot:isMe:)`·`TournamentMatchContext(stage:pot:spectating:)`·`TournamentSpectators(players:localID:)`(`badges`·`onSend`·`send(_:)`).
- Produces:
  - `struct TournamentCheer: Codable, Equatable, Sendable { let emoji: String; let seat: Int }`, `protocol TournamentCheerChannel: AnyObject, Sendable { var cheers: AsyncStream<TournamentCheer> { get }; func send(_ cheer: TournamentCheer) async; func close() async }`, `@MainActor protocol TournamentBackend: AnyObject { func tournamentState(_ id: UUID) async throws -> TournamentState; func match(_ id: UUID) async throws -> MatchRow; func cheerChannel(_ id: UUID) -> any TournamentCheerChannel }`, `final class SupabaseCheerChannel: TournamentCheerChannel`(비공개 채널 `tournament:<id 소문자>`, 이벤트 `cheer`), `extension SupabaseService: TournamentBackend`(RPC `tournament_state`, `match`는 지금의 `fetchMatch(id:)`).
  - `@MainActor @Observable final class TournamentSession` — `enum Step: Equatable { case drawing, play(UUID), waiting, advancing, eliminated(winner: Int), watching(UUID?), finished, void }`, `let id: UUID`, `let game: GameID`, `private(set) var state: TournamentState?`, `private(set) var step: Step`, `private(set) var presentation: TournamentPresentation?`, `private(set) var spectators: TournamentSpectators?`, `var mySeat: Int? { get }`, `var isStillIn: Bool { get }`, `init(id: UUID, game: GameID, localUid: UUID, backend: any TournamentBackend, initial: TournamentState?, showDraw: Bool, pollInterval: Duration = .seconds(2), cheerCooldown: Duration = ReactionBoard.defaultCooldown, badgeDuration: Duration = ReactionBoard.defaultBurstDuration)`, `func start()`(2초마다 `refresh`와 응원 채널), `func stop()`, `func refresh() async`, `func finishDraw()`, `func finishAdvance()`, `func watchFinal()`, `func context(for matchID: UUID) -> TournamentMatchContext?`.
  - 단계 규칙(위에서부터 처음 맞는 것): `showDraw`이고 추첨을 마치지 않았으면 `.drawing` → stage void `.void` → finished `.finished` → 내가 이긴 사람이 있는 판에서 졌고 `watchFinal()` 전이면 `.eliminated(winner:)` → 결승 players가 정해졌고 진출 연출을 마치지 않았으면 `.advancing` → 내가 players인 판이 정해지지 않았고 match가 있으면 `.play(match)` → 내가 준결승 승자이고 결승 match가 아직 없으면 `.waiting` → 그 밖의 탈락자(bothOut 포함)는 `.watching(결승 match)`(결승이 없거나 아직이면 nil). `isStillIn`은 `.play`·`.waiting`·`.advancing`(결승 진출자) 또는 추첨 중 내 판이 정해지지 않은 때다.
  - 화면 모형: players = entrants를 `TournamentPlayer(id: seat, name, avatarStyle: avatarStyle ?? seat, isBot: bot != nil, isMe: uid == localUid)`로, bracket = `state.bracket`, semifinalWinners = `[games[0].winner, games[1].winner]`, champion = `state.champion`, pot = `state.pot`, stage는 `.drawing → .draw`, `.advancing → .advance`, `.finished → .champion`, 서버 stage final → `.final`, 그 밖 `.semifinals`.
  - 머리띠: `context(for:)`는 match가 `games[i].match`인 판의 i로 `.semifinalA`·`.semifinalB`·`.final`, `pot`, `spectating` = 내가 그 판의 players가 아님.
  - 반응: `spectators`는 준결승에서 진 사람 참가자로 만들고(패자가 바뀌면 배지를 옮겨 새로 만든다) `localID = mySeat ?? -1`. `onSend`는 `cheerCooldown` 안의 두 번째를 버리고 `TournamentCheer(emoji:, seat: mySeat)`를 보낸다. 받은 응원은 `badges[seat]`에 두고 `badgeDuration` 뒤 같은 값이면 지운다. 결승 진출자도 받는다(보내는 단추는 탈락자 화면에만 있다).
- [ ] **Step 1: 실패하는 시험을 쓴다** — 가짜 `TournamentBackend`(상태를 차례로 주고 응원 채널을 기록한다), 사람 넷·판돈 1만(`pot` 40000), 나는 좌석 0, bracket `[2,3,0,1]`. `처음에는_추첨부터_보이고_추첨이_끝나면_내_준결승을_연다`(`.drawing`·`presentation?.stage == .draw` → `finishDraw()` → `.play(semiB)`), `준결승을_이기고_다른_준결승이_남았으면_기다린다`(`.waiting`, `isStillIn`), `준결승에서_지면_이긴_사람을_보이고_결승_보기를_고르면_결승을_관전한다`(`.eliminated(winner: 1)` → 결승 열림 → `watchFinal()` → `.advancing` → `finishAdvance()` → `.watching(final)`), `결승이_열리면_진출_연출을_한_번_보인_뒤_결승을_연다`(`.advancing`·stage `.advance` → `finishAdvance()` → `.play(final)`, 다시 읽어도 `.advancing`이 돌아오지 않는다), `끝나면_우승_단계와_상금을_보인다`(`.finished`, `presentation?.stage == .champion`, `champion == 0`, `pot == 40000`), `대진_판의_머리띠_문맥을_준다`(`context(for: semiB) == .init(stage: .semifinalB, pot: 40000, spectating: false)`, 탈락 뒤 `context(for: final)?.spectating == true`), `관전_반응은_채널로_보내고_받은_반응은_보낸_좌석의_배지로_보인다`(`send("👏")` → 채널이 `TournamentCheer(emoji: "👏", seat: 0)`; 받은 `(🔥, 1)` → `badges[1] == "🔥"`, `badgeDuration` 뒤 nil), `반응은_간격_안에_한_번만_보낸다`, `무효_토너먼트는_무효_단계다`, `이어_열면_추첨을_건너뛴다`(`showDraw: false` → 처음부터 `.play`).
- [ ] **Step 2: 실패를 확인한다** — Run: `xcodebuild … -only-testing:YachtDiceTests/TournamentSessionTests test` / Expected: 빌드 실패.
- [ ] **Step 3: 구현한다** — Codex 브랜치를 먼저 합친다(디자이너 브랜치는 18a 위에서 갈라졌으므로 `YachtDiceApp.swift`와 세 판 화면의 충돌은 두 쪽 갈래를 모두 남겨 푼다).
- [ ] **Step 4: 통과를 확인한다** — Run: 위 명령과 `-only-testing:YachtDiceUITests/TournamentUITests -only-testing:YachtDiceUITests/TournamentMatchUITests -only-testing:YachtDiceUITests/ArcheryUITests -only-testing:YachtDiceUITests/OmokUITests -only-testing:YachtDiceUITests/AlkkagiUITests` / Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 서버 토너먼트 상태를 대진 화면 모형과 관전 반응으로 잇는다`

### 작업 9: 앱 흐름 잇기와 토너먼트 켜기

**Files:**
- Create: `App/Views/Tournament/TournamentScreen.swift`, `App/Online/TournamentFixture.swift`
- Modify: `App/AppContainer.swift`, `App/YachtDiceApp.swift`, `App/Views/Lobby/RoomScreen.swift`, `App/Online/RoomFixture.swift`, `App/Online/Room.swift`
- Test: `Tests/YachtDiceTests/AppContainerTests.swift`, `Tests/YachtDiceUITests/TournamentFlowUITests.swift`, `Tests/YachtDiceUITests/LobbyUITests.swift`

**Interfaces:**
- Consumes: 작업 6–8.
- Produces:
  - `AppContainer.Status.tournament(GameID)`(`currentGame`에 넣는다), `let tournaments: any TournamentBackend`(고정 인자면 `FixtureTournamentBackend`), `private(set) var tournament: TournamentSession?`, `func openTournament(_ id: UUID, game: GameID, initial: TournamentState?, showDraw: Bool) async`(같은 id면 세션을 다시 쓴다), `func openTournamentMatch(_ id: UUID, spectating: Bool) async -> Bool`, `func leaveTournament()`(세션을 멈추고 `.room(game)`), `func tournamentContext(matchID: String) -> TournamentMatchContext?`, `var tournamentMatchInProgress: Bool { get }`(나가기 확인 팝업이 본다).
  - `startRoom()`: `.tournament(state)`면 `openTournament(state.id, …, initial: state, showDraw: true)`. `followRoomMatch()`: 방에 `currentTournament`가 있으면 `openTournament(…, initial: nil, showDraw: true)`. `openSupabaseMatch`가 `tournamentId`가 있는 행을 열면 세션이 없을 때 `showDraw: false`로 붙인다(알림·이어하기 목록).
  - `returnToMenu()`: 토너먼트 판이면 끝나지 않은 내 판은 `leave()`(기권) 뒤, 끝난 판은 그대로 `.tournament(game)`로 가고, 관전 판이면 `leaveTournament()`. 방에 `currentTournament`가 있으면 `rooms.finishBot()`을 부르지 않는다. 관전 판은 `trackMoney`를 건너뛴다. `respondInvite` 수락은 `tournament?.isStillIn`이면 `matchInProgress`. 세션이 `.finished`가 되면 `wallet.refresh()`.
  - 루트(`YachtDiceApp`): `.tournament` → `TournamentScreen(container:)`. 활쏘기·오목·알까기 화면에 `tournament: container.tournamentContext(matchID:)`와 `.environment(\.tournamentSpectators, container.tournament?.spectators)`를 주고, 토너먼트 판의 `onAgain`은 `returnToMenu`다.
  - `TournamentScreen(container: AppContainer)`: 디자이너 `TournamentPreviewScreen`의 배치를 따라 `step`마다 고른다 — `.drawing` `TournamentDrawView(onFinished: finishDraw)`, `.waiting` `TournamentWaitingView`, `.advancing` `TournamentBracketView`(2초 뒤 `finishAdvance`, 동작 줄이기면 바로), `.eliminated` 대진표 위 `TournamentEliminatedPopup(winnerName:onWatch: watchFinal, onLeave: watchFinal 뒤 leaveTournament)`, `.watching(nil)`·`.play` 직전 `TournamentBracketView`, `.finished` `TournamentChampionView(onDone: leaveTournament)`, `.void` 대진표와 문구 "토너먼트가 무효가 되어 판돈을 돌려받았다"·대기실로 단추(`tournament.void.leave`). `.task(id: step)`이 `.play(id)`면 `openTournamentMatch(id, spectating: false)`, `.watching(id?)`에 id가 있으면 `spectating: true`.
  - `RoomScreen`: 방이 playing이 되며 `currentMatch` 또는 `currentTournament`가 생기면 따라 열고, `room.rejoin`은 `currentTournament`에도 보인다.
  - 고정 화면: `-fakeRoom tournament`의 고정 대기실(나 0·상대 1·컴퓨터 2, 좌석 3은 기존 시험이 쓰는 빈자리)은 그대로 두고, `FixtureRoomBackend.start`가 토너먼트 방이면 `.tournament(고정 상태)`(판돈 10만, 사람 둘, `pot` 200000, bracket `[2,3,0,1]`이라 준결승 A는 컴퓨터끼리, B는 나 대 상대)를 준다. `-fakeTournamentFlow semifinal|eliminated|champion`이 `FixtureTournamentBackend`의 상태 흐름을 고르고, 고정 대진 판은 `openFakeOnlineClock(row:localUid:)`처럼 `InMemoryTurnTransport`로 연다.
  - `RoomCapacity.tournamentsEnabled`를 늘 참으로 켜고 `-enableTournaments` 인자를 지운다.
- [ ] **Step 1: 실패하는 시험을 쓴다** — `AppContainerTests`: `토너먼트_시작_응답이면_토너먼트_화면으로_간다`(`status == .tournament(.archery)`, `tournament?.id`), `토너먼트_판이_끝나고_메뉴로_가면_토너먼트_화면으로_돌아온다`, `토너먼트_판_도중_메뉴로_가면_기권하고_토너먼트_화면으로_간다`(전송의 `leaveMatch` 1번), `관전자가_메뉴로_가면_대기실로_간다`, `토너먼트_중인_방에서는_컴퓨터_판_끝내기를_부르지_않는다`(고정 방 백엔드의 `finishBot` 0번), `관전자는_돈_보고를_하지_않는다`, `토너먼트_행을_알림으로_열면_세션을_붙여_머리띠를_준다`(알림·이어하기가 지나는 `openSupabaseMatch(final, localUid:transport:)` → `tournament?.id == row.tournamentId`, `tournamentContext(matchID:) == .init(stage: .final, pot: 200000, spectating: false)`), `토너먼트에_남아_있으면_초대를_수락하지_못한다`. `TournamentFlowUITests`(`-fakeRoom tournament -noGameCenter -tournamentReduceMotion -instantComputer`, 먼저 `room.seat.3.bot` → `room.bot.normal`로 좌석 3을 채운다): `test_방장이_시작하면_추첨_뒤_준결승_판이_머리띠와_함께_열린다`(`room.start` → `tournament.screen`·`tournament.slot.0` → 활쏘기 화면의 `tournament.band` 라벨 "준결승 B"), `test_준결승에서_지면_결승_보기로_관전한다`(flow eliminated → `tournament.eliminated` → `tournament.watch` → `spectator.banner`·`spectator.react` → `tournament.match.leave` → `room.screen`), `test_우승하면_상금을_보고_대기실로_돌아온다`(flow champion → `tournament.champion` 값 "우승했다", `tournament.pot` 라벨 "20만 원" → `tournament.continue` → `room.screen`). `LobbyUITests`: `test_토너먼트가_열리기_전에는_활쏘기·오목·알까기가_두_명만이다`를 지우고, `-enableTournaments`를 쓰던 `test_활쏘기_네_명은_토너먼트_방을_만든다`·`test_오목과_알까기는_두_명과_토너먼트만_고른다`·`test_로비_상자는_다인_인원과_토너먼트를_읽는다`가 인자 없이 통과한다.
- [ ] **Step 2: 실패를 확인한다** — Run: `xcodebuild … -only-testing:YachtDiceTests/AppContainerTests -only-testing:YachtDiceUITests/TournamentFlowUITests -only-testing:YachtDiceUITests/LobbyUITests test` / Expected: FAIL.
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다** — Run: `xcodebuild … -only-testing:YachtDiceTests test`(단위 전체)와 `-only-testing:YachtDiceUITests/TournamentFlowUITests -only-testing:YachtDiceUITests/LobbyUITests -only-testing:YachtDiceUITests/WalletUITests -only-testing:YachtDiceUITests/OnlineClockUITests -only-testing:YachtDiceUITests/GroupMatchUITests` / Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: 커밋한다** — `feat(p18c): 4인 토너먼트를 켜고 추첨부터 우승과 대기실 복귀까지 잇는다`. 결과 카드의 "대진표로" 문구, 토너먼트 판 도중 나가기 확인 팝업(`tournamentMatchInProgress`), 우승자가 컴퓨터일 때 돈 받는 사람(`tournament.state?.money`) 표시, 무효 안내, 결승 진출자 쪽 관전 반응 배지, 대기실의 "토너먼트로 돌아가기" 문구는 Codex에 지시문으로 넘긴다.

### 작업 10: 운영 반영

- [ ] **Step 1: 운영 확인 SQL을 쓴다** — 스크래치패드 `prod-check-tournament.sql`(운영용)과 `prod-check-tournament-local.sql`(로컬 대역): 한 트랜잭션에서 `set local yacht.tournament_draw = '0,1,2,3'`, 계정 셋 + 컴퓨터 하나의 4인 활쏘기 방(판돈 1만) → 시작(사람 셋 묶임, `pot` 30000) → 준결승 B(사람 2 대 컴퓨터)를 첫 수 전 몫 소진으로 무효(컴퓨터가 'present'로 올라감) → 준결승 A를 서버 시간 초과로 사람 0 승 → 결승(사람 0 대 컴퓨터, 컴퓨터 좌석 판)이 열리고 탈락한 사람 1이 `set role authenticated`로 결승 행을 읽는다 → 결승에서 사람 0 `leave_match` → 컴퓨터 우승 → 돈: 사람 0 +20000, 1·2 −10000, 합 0, `money` 'settled' → 방 'waiting' → 전적: 0 승, 1·2 패 → 예외로 되돌린다(웹훅과 `tournament:<id>` 정책은 하네스 시험이 맡는다). 로컬에서 RESULT 줄의 기대값을 먼저 맞춘다.
- [ ] **Step 2: 운영에 반영한다** — 스크래치패드의 `apply_20261104_tournaments.sql`(마이그레이션을 begin/commit으로 감싼 것)을 `supabase db query --linked -f`로, `supabase functions deploy notify-turn --project-ref lkernselwouldtuialjh --use-docker`.
- [ ] **Step 3: 확인한다** — 운영 확인 SQL의 RESULT가 로컬과 같고, 운영 E2E 11개(`-only-testing:YachtDiceTests/SupabaseE2ETests`)와 18a·18b 확인 SQL(`prod-check-rooms.sql`, `prod-check-group.sql`)이 다시 통과하며, 합치기 전 `Tools/SQLTests/run.sh`·`Packages/` 아래 패키지마다 `swift test`·단위 전체·UI 전체가 통과한다.
- [ ] **Step 4: 빌드를 올려 합친다** — `project.yml`의 `CURRENT_PROJECT_VERSION`을 21(18b가 20을 썼다는 전제, 아니면 main 값 + 1)로 올려 main에 합치고 `ASC_KEY_PATH=Tools/Release/keys/AuthKey_P5KWZAUGDH.p8 ASC_KEY_ID=P5KWZAUGDH DEVELOPMENT_TEAM=9P8KX3RJRR Tools/Release/upload.sh`.

## Claude가 정한 것 (사용자 확인용)

- 토너먼트는 `tournaments` 한 행과 대진 판마다의 2좌석 `matches` 행으로 두고 판돈은 토너먼트에 묶는다. `stake_holds`는 판 하나에 매여 세 판에 걸친 판돈을 담지 못하고, 대진 판을 지금의 2좌석 모양으로 두면 P15 시계·가위바위보·차례 알림을 그대로 쓴다.
- 사람 대 컴퓨터 판은 사람 기기가 컴퓨터 수를 두는 서버 판이다. 결승을 관전자가 봐야 하고 나가기·시간 초과를 서버가 판정해야 해서 로컬 판으로 두지 않는다. 비용: 서버가 컴퓨터 수를 검증하지 못해 고친 앱이 컴퓨터를 일부러 지게 할 수 있다(18b 운전 기기와 같은 신뢰). 결승의 사람 대 컴퓨터는 돈을 바꾸지 못하고(결승에 오른 사람은 어느 쪽이든 사람 가운데 가장 높다) 준결승의 사람 대 컴퓨터만 돈에 닿는다.
- 컴퓨터 차례의 마감이 지나면 사람이 접속해 있는 동안 마감만 늘리고, 없으면 사람의 자리 비움 몫을 흘려 다 쓰면 컴퓨터가 이긴다. 컴퓨터 수를 둘 기기가 그 사람뿐이므로 그 사람의 부재로 센다.
- 사람이 하나뿐인 토너먼트도 서버에서 열되 판돈은 묶지 않는다. 18b의 혼자 3–4인 요트는 로컬 판이지만 기기 안에서 도는 토너먼트 진행이 없다. 비용: 혼자서도 연결이 있어야 한다.
- 결승이 둘 다 없어 무효면 토너먼트 전체를 돌려준다(두 준결승이 모두 빈 경우와 "남은 사람이 모두 자리를 비우면 무효"를 따른다). 둘 다 없어 떨어진 사람은 돈 순위에서 준결승 탈락자와 같은 3위다.
- 대진 판에서 스스로 나가면 바로 진다. 다른 사람이 결승이나 대진 진행을 기다리므로 자리 비움 몫 5분을 기다리지 않는다. 일반 2인 판의 나가기는 지금처럼 이어하기다.
- 준결승을 이기고 결승을 기다리는 사람과 아직 판 중인 사람은 다른 방에서 판을 열 수 없다. 결승 행을 만들 때 한 사람 한 경기 검사에 걸려 대진이 멈추지 않게 한다.
- 정산은 토너먼트가 끝난 때 하고, 앱이 끝낸 대진 판의 보고가 모자라면 끝난 뒤 10분에 대진대로 정산한다. 다툼이면 돈만 모두 돌려주고 대진은 이어진다(놀이는 끝까지 간다).
- 전적은 토너먼트 하나를 한 판으로 센다(사람만 센 순위 1이면 승, 사람이 모두 같은 순위면 무승부, 나머지 패). 대진 판을 따로 세면 우승자가 한 토너먼트로 2승이 된다. 무효 토너먼트는 세지 않는다.
- 사람 참가자는 모두 모든 대진 판을 읽고 그 판의 브로드캐스트를 받지만 `match:<id>`에 쓰지는 못한다. 관전자가 쓰면 수의 빠른 길을 위조할 수 있으므로 반응은 새 토픽 `tournament:<id>`로 보내고, 결승 진출자까지 모두 받는다. 비용: 보낸 좌석은 보낸 쪽의 주장이다(18b 반응과 같다).
- 결승이 열리면 사람 결승 진출자에게 "[게임] 결승이 열렸어요!"를 보낸다. 기다리다 앱을 내린 사람이 가위바위보 자리 비움 몫 5분 안에 돌아오게 한다.
- 예전 앱 막기는 `join_room`·`respond_invite`의 새 기본 인자로 한다. 로비 목록에는 토너먼트 방이 그대로 보이고 누르면 업데이트 안내가 뜬다.
- 계정을 지운 사람의 묶음은 토너먼트로 옮겨(`forfeit`) 1등에게 가고, 무효가 되면 계정과 함께 사라진다(18b와 같다).
- 돈 줄의 상대 이름은 "4인 토너먼트", `match_id` 자리는 토너먼트 id다.
- 추첨 연출은 시작 응답이나 대기실에서 따라 연 경우에만 보이고 알림·이어하기로 다시 열면 건너뛰며, 결승은 진출 연출 2초 뒤에 연다(동작 줄이기면 바로).
