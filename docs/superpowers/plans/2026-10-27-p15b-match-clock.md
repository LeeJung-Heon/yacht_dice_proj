# P15b 경기 시계 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 이 계획은 **오른쪽 창의 Codex가 P15a(`docs/superpowers/plans/2026-10-27-p15a-rps-opening.md`)를 마친 뒤 같은 브랜치에서 작업 순서대로 수행**한다. 작업마다 검증을 돌려 통과를 확인하고 커밋하며, 계획과 다르게 정한 것은 커밋 본문에 `판단:`으로 남긴다. 작업 6의 운영 DB 반영, Edge Function 배포, 운영 E2E는 Claude가 사용자 승인을 받아 한다.

**Goal:** 온라인 시간 제한 경기(가위바위보를 쓰는 새 방)가 무조건 끝나도록 차례 제한, 자기 차례에만 줄어드는 5분 기다림 몫, 서버 판정, 차례 푸시 알림, 한 번에 한 경기, 지우기 제한을 더한다.

**Architecture:** 시계는 서버의 `matches.clock`(jsonb) 하나에 두고, 모든 규칙은 표를 건드리지 않는 순수 함수 `clock_step(clock, event, now)`에 모은다. 표를 고치는 쪽은 얇은 감싸개뿐이다 — 클라이언트 갱신 트리거(차례가 바뀜), 가위바위보 RPC(단계가 바뀜), 접속 RPC(`match_presence`), 판정 RPC(`match_tick`), 15초마다 도는 `pg_cron` 쓸기. 접속의 살아 있음 표시(15초마다)는 `match_presence` 표에만 적어 `matches` 브로드캐스트를 늘리지 않고, 나감·돌아옴 같은 전환만 `clock`에 적는다. 서버는 게임 수를 두지 않는다 — 시간 초과의 대신 두기는 그 차례인 사람의 앱이 쉬움 컴퓨터의 수로 두고, 서버는 마감을 넘긴 횟수만 센다. 앱은 `clock`을 받아 남은 시간을 서버 시각에 맞춰 고리로 그리고, 서버가 끝낸 판(`status`와 `end_reason`)을 결과 화면으로 보인다.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing·XCTest UI, Supabase(Postgres plpgsql, pg_cron 초 단위 일정, Realtime), Deno(Edge Function `notify-turn`).

**Spec:** `docs/superpowers/specs/2026-10-27-p15-match-start-and-clock-design.md` — "결정한 것 — 시간 제한 (온라인)"과 그 아래 절.

## Global Constraints

- 대상은 시간 제한 경기, 즉 `matches.opening`이 null이 아닌 새 방뿐이다. 이전 방(`opening` null)은 지금 규칙(3일 방치 처리, 차례 알림)을 그대로 따르고 한 번에 한 경기에도 세지 않는다. 컴퓨터·같은 기기 대전에는 시계가 없다.
- 차례 제한: 요트 60초(굴리기·고정·기록을 합친 한 차례, 차례 좌석이 바뀔 때 끝난다), 오목·컵퐁·알까기·활쏘기 30초(수 하나가 한 차례). 마감 뒤 1.5초 안에 들어온 수는 제때로 본다.
- 시간 초과: 마감에 차례인 사람이 화면에 있으면 그 사람의 앱이 마감 2초 뒤 쉬움 컴퓨터의 수를 대신 둔다(요트는 굴리지 않았으면 굴린 뒤 기록까지). 대신 둔 수와 늦은 수는 넘김 1회다. 같은 사람이 세 차례 연속 넘기면(한 차례 안에서 대신 두는 수도 오지 않으면 30·60초마다 1회씩 더해) 기권패. 넘기기 전에 제때 한 번 두면 다시 0이다.
- 나감: 그 경기의 게임 화면에 있지 않으면 나감이다. 앱은 화면에 들어오고 나갈 때와 배경으로 갈 때 `match_presence`를 부르고, 화면에 있는 동안 15초마다 살아 있음을 알린다. 서버는 25초 넘게 소식이 없으면 마지막 소식 25초 뒤부터 나간 것으로 본다.
- 기다림 몫: 한 사람이 한 경기에서 5분(300000ms). 자기가 해야 할 일이 남았는데(가위바위보에서 아직 안 냄, 이긴 사람의 고르기, 자기 차례) 나가 있는 시간만 줄어들고, 그동안 차례 시계는 멈췄다가 돌아오면 남은 시간부터 다시 돈다. 몫은 새로 채워지지 않는다.
- 몫이 다 된 순간: 첫 수 전이면 무효, 상대가 화면에 있으면 다 쓴 사람의 패, 상대도 나가 있으면 무효. 무효는 `status = 'abandoned'`(전적에 남지 않는다), 승패는 `status = 'finished'`와 `winner_seat`. 끝난 까닭은 `matches.end_reason` — `timeout`, `away`, `void`.
- 가위바위보 단계의 서버 마감은 8초(앱의 5초에 여유 3초)이며, 마감까지 화면에 있으면서 손을 내지 않은 사람은 서버가 무작위 손을 넣고, 고르지 않은 이긴 사람은 "먼저"로 정한다. 앱의 5초 시계는 상대 접속과 무관하게 돈다(P15a의 상대 접속 조건을 지운다).
- 시계는 참가자가 들어와 방이 `playing`이 되는 순간 시작하며, 그때 두 사람 모두 아직 화면에 없으면 둘 다의 몫이 줄기 시작한다.
- 푸시: 제목만 보내고 본문은 없다. 차례가 바뀌면 `[<게임 이름>] 차례가 돌아왔어요!`, 참가자가 들어오면 `[<게임 이름>] 상대가 들어왔어요!`. 게임 이름은 요트 다이스·오목·컵퐁·알까기·활쏘기. 그 경기 화면을 보고 있으면 앱이 띄우지 않는다(지금의 `PushRegistration` 그대로). 이전 방도 새 모양을 받는다.
- 한 번에 한 경기: 진행 중인 시간 제한 경기가 있는 사람은 방을 만들 수도 들어갈 수도 없다(서버가 `match in progress`로 거부). 온라인 메뉴는 그 경기로 돌아가는 카드만 보인다. 참가자를 기다리는 방은 세지 않는다.
- 지우기: 참가자를 기다리는 방과 무효가 된 방만 지울 수 있다. 끝난 경기(이전 방 포함)와 진행 중인 시간 제한 경기는 서버가 거부한다(`match cannot be deleted`). 이전 방의 진행 중 판은 지금처럼 지울 수 있다.
- 화면: 차례인 사람 명패에 글자 없는 고리(작업 P15a의 `TimerRing`), 마지막 10초만 눈에 띄게 바꾼다. 상대 차례에 상대가 나가 있으면 상대 명패의 접속 표시 자리에 남은 몫 고리를 두고 1분 이하일 때만 `m:ss`를 적는다. 결과 화면에만 끝난 까닭 한 줄 — 내가 넘겨 짐 "시간 초과로 졌다", 상대가 넘겨 이김 "상대가 시간을 넘겨 이겼다", 상대가 안 와 이김 "상대가 돌아오지 않아 이겼다", 내가 안 와 짐 "돌아오지 않아 졌다", 무효 "무효가 된 경기다". 고리는 접근성 값으로 남은 초를 주되 매초 읽지 않는다.
- P15a의 Global Constraints(문구·크롬·테스트 명령·커밋 규칙·브랜치 `feat/p15-opening`)를 그대로 따른다. 마이그레이션은 파일로만 만들고 `supabase` 명령은 실행하지 않는다. Edge Function 테스트는 `deno test supabase/functions/notify-turn`.

## Review Focus

1. **시계 가장자리의 겹침**: 몫이 다 되는 순간, 마감, 25초 무소식이 같은 판정에서 겹칠 때 먼저 일어난 일부터 그 시각으로 처리해야 결과가 한 가지로 정해진다 — 작업 1의 `clock_step` 테스트가 일어난 순서를 바꾼 두 경우를 함께 본다.
2. **서버가 끝낸 판에 늦게 온 수**: 기권패가 정해진 뒤 진 쪽 앱이 대신 둔 수를 올려도 결과가 바뀌지 않고, 그 앱은 다시 보내기를 멈추고 결과 화면을 보인다 — 작업 1(트리거가 끝난 판 갱신을 거부)과 작업 2(앱이 `serverEnd`로 결과를 보임)에 테스트가 있다.
3. **잠깐 나갔다 오기**: 자기 차례에 5초씩 나갔다 들어오기를 되풀이하면 몫이 쓴 만큼 줄고, 상대 차례에 나가 있던 시간은 줄지 않는다 — 작업 1에 테스트가 있다.
4. **배경으로 갈 때 알리지 못한 나감**: 앱이 갑자기 죽어 `match_presence(false)`를 못 보내도 25초 뒤부터 나감으로 세어 경기가 끝난다 — 작업 1의 25초 규칙 테스트와 작업 6의 운영 E2E가 본다.
5. **한 번에 한 경기와 이어하기**: 진행 중인 경기가 있는 사람이 메뉴에서 그 경기로 돌아가면 같은 시계로 이어지고, 새 방 만들기는 막힌다 — 작업 5에 테스트가 있다.

---

### Task 1: 서버 시계 — `clock_step`과 감싸개

**Files:**
- Create: `supabase/migrations/20261029_match_clock.sql`
- Test: `Tests/YachtDiceTests/SupabaseE2ETests.swift`(운영 E2E, `YACHT_SUPABASE_E2E=1`일 때만 — Codex는 컴파일만 확인한다), `Tests/YachtDiceTests/MatchClockTests.swift`(작업 2에서 쓸 디코딩 예시 JSON을 여기서 정한다)

**Interfaces:**
- Produces:
  - 열: `matches.clock jsonb`(시간 제한 경기만), `matches.end_reason text check (end_reason in ('timeout','away','void'))`. 표: `match_presence(match_id uuid references matches on delete cascade, seat smallint, seen_at timestamptz, primary key (match_id, seat))` — RLS 켜고 정책 없음, 모든 권한 회수.
  - `clock` 모양(모든 시각은 ISO 8601 UTC, ms는 정수):
    `{"phase":"opening"|"play", "actors":[좌석…], "limitMs":n, "deadline":시각|null, "leftMs":n|null, "turnMissed":bool, "misses":[n,n], "present":[bool,bool], "seen":[시각|null,시각|null], "awayUsedMs":[n,n], "awaySince":[시각|null,시각|null], "started":bool, "end":null|{"reason":"timeout"|"away"|"void","winner":좌석|null}}`
  - `public.clock_step(p_clock jsonb, p_event jsonb, p_now timestamptz) returns jsonb` — 표를 읽지도 쓰지도 않는 순수 함수(`immutable`이 아니라 `stable`이어도 되며 `authenticated`가 실행할 수 있다). 결과는 `{"clock": 새 clock, "expired": [좌석…]}`이고 `expired`는 가위바위보 단계에서 마감을 넘긴 화면에 있는 사람들이다(감싸개가 무작위 손이나 "먼저"를 넣는다). 사건과 규칙:
    - `{"type":"presence","seat":s,"present":b}`: 나감으로 바뀌면 `present[s] = false`, s가 `actors`에 있으면 `awaySince[s] = now`이고, `play`의 차례 주인이면 `leftMs = max(0, deadline - now)`, `deadline = null`. 화면에 있음으로 바뀌면 `present[s] = true`, `seen[s] = now`, `awaySince[s]`가 있으면 `awayUsedMs[s] += now - awaySince[s]`·`awaySince[s] = null`, s가 `actors`에 있으면 `play`는 `deadline = now + (leftMs ?? limitMs)`·`leftMs = null`, `opening`은 `deadline`이 없을 때 `now + limitMs`. 같은 상태로의 사건은 `seen`만 고친다.
    - `{"type":"step","phase":p,"actors":[…],"limitMs":n,"moved":좌석|null,"started":bool}`: `moved`가 있으면(play에서 차례를 마친 사람) `turnMissed`가 거짓일 때 `now <= deadline + 1500ms`면 `misses[moved] = 0`, 아니면 `misses[moved] += 1`이고, 3 이상이면 `end = {"reason":"timeout","winner":1 - moved}`. 새 `actors`에서 빠지는 사람의 `awaySince`는 정산해 비운다. 그다음 `actors`·`phase`·`limitMs`를 바꾸고 `turnMissed = false`, `deadline = null`, `leftMs = null`, `started = started || 사건.started`로 둔 뒤, 화면에 있는 `actors`가 있으면 `deadline = now + limitMs`(play에서 주인이 나가 있으면 `leftMs = limitMs`), 나가 있는 `actors`는 `awaySince`가 없을 때 `now`로 둔다.
    - `{"type":"tick","seen":[시각|null,시각|null]}`: 아래 세 종류의 일어날 시각을 모아 **이른 것부터 그 시각으로** 처리하고, 남은 것이 `now`보다 늦을 때까지 되풀이한다. (가) 25초 무소식 — `present[s]`가 참이고 `seen[s] + 25s`(사건의 `seen`과 `clock.seen` 가운데 늦은 쪽)가 지났으면 그 시각의 나감 사건. (나) 몫 소진 — `awaySince[s]`가 있으면 `awaySince[s] + (300000 - awayUsedMs[s])`; 그 시각에 `started`가 거짓이면 무효, 상대가 화면에 있으면 `{"reason":"away","winner":1-s}`, 아니면 무효(`winner` null). (다) 마감 — `deadline + 1500ms`; `opening`이면 그때 화면에 있는 `actors`를 `expired`에 넣고 `deadline = null`, `play`면 `misses[주인] += 1`, `turnMissed = true`, 3 이상이면 시간 초과 기권패, 아니면 `deadline += limitMs`. `end`가 정해지면 즉시 멈춘다.
    - `end`가 이미 있으면 어떤 사건도 바꾸지 않는다.
  - 감싸개:
    - `join_match`: 시간 제한 방이면 `status = 'playing'`이 될 때 `clock`을 `{"phase":"opening","actors":[0,1],"limitMs":8000,…}`에 `step` 사건(둘 다 아직 화면에 없음)을 지난 값으로 둔다.
    - 가위바위보 RPC(P15a의 `rps_throw`·`rps_choose`)는 판정이 바뀔 때마다 `step`을 지난다 — 두 손을 기다리면 `actors`는 아직 안 낸 좌석, 이긴 사람이 정해지면 `[winner]`, 선공이 정해지면 `phase "play"`, `actors [firstSeat]`, `limitMs`는 게임 제한, `started` 거짓. 좌석을 인자로 받는 내부 함수(`rps_throw_as`, `rps_choose_as`)로 나눠 서버의 무작위 손과 "먼저"에도 쓴다.
    - `matches_tick_turn` 트리거(before update — Postgres는 같은 시점의 트리거를 이름순으로 돌리므로 `matches_guard_*` 가드들이 클라이언트가 보낸 값을 먼저 본 뒤에 돈다): 시간 제한 경기이고 선공이 정해진 뒤 `turn_seat`이 바뀌었거나 요트가 아닌 게임의 `event_count`가 늘었으면 `step(play, [new.turn_seat], 제한, moved = old.turn_seat, started = true)`. 클라이언트가 `status = 'finished'`로 판을 끝내면 `clock.end`를 두지 않고 `deadline`을 비운다. `step` 결과에 `end`가 있으면 같은 갱신에서 `status`·`winner_seat`·`end_reason`을 적는다.
    - 가드 `matches_guard_clock`(before update): 클라이언트가 보낸 갱신이 `clock`·`end_reason`을 바꾸면 서버 함수가 `set_config('yacht.clock','on',true)`를 켠 때가 아니면 거부한다(`clock is server-owned`). `matches_tick_turn`이 고치는 값은 이 가드 뒤에 들어가므로 막히지 않는다. `status = 'abandoned'`인 시간 제한 경기는 갱신을 거부한다(`match is over`). 끝난 판은 지금의 `match is finished`가 막는다.
    - `match_presence(p_match uuid, p_present boolean) returns jsonb`: 참가자 확인, `match_presence.seen_at = now()`, 상태가 바뀌었으면 `presence` 사건, 이어서 `tick`. 결과 `{"clock":…, "now": 서버 시각}`.
    - `match_tick(p_match uuid) returns jsonb`: 참가자 확인 뒤 `tick`, `expired`의 가위바위보 대신하기, `end` 적용. 결과는 같은 모양.
    - `clock_sweep()`(security definer, 실행 권한 없음)과 `select cron.schedule('match-clock-sweep', '15 seconds', $$select public.clock_sweep()$$)` — 진행 중인 시간 제한 경기 가운데 다음에 일어날 시각이 지난 판만 `tick`한다.
    - 차례 제한: `public.turn_limit_ms(p_game text) returns integer` — 요트 60000, 그 밖 30000.
- [ ] **Step 1: 실패하는 테스트를 쓴다(운영 E2E, `clock_step`을 RPC로 불러 합성 시각으로 본다).** 제때 둔 수는 넘김을 0으로, 마감 2초 뒤의 수는 1로 만든다. 대신 둔 수가 안 오면 30초마다 하나씩 늘어 세 번째에 `timeout` 기권패. 자기 차례에 10초 나갔다 오면 `awayUsedMs = 10000`이고 차례 시계는 남은 시간부터 다시 돈다. 상대 차례에 나가 있던 시간은 몫에서 빠지지 않는다. 몫 소진 순간 상대가 화면에 있으면 `away` 패, 상대도 나가 있으면 무효, `started` 전이면 무효. 25초 무소식은 마지막 소식 25초 뒤부터 나감이다. 몫 소진과 마감이 같은 `tick`에 겹치면 이른 쪽으로 정해지고, 순서를 바꾼 경우는 반대 결과가 된다. 가위바위보 단계의 마감이 지나면 화면에 있는 미제출자가 `expired`에 들어간다. 통합: 두 익명 계정으로 시간 제한 오목 방을 만들고 들어가면 `clock.phase == "opening"`, 둘 다 `match_presence(true)` 뒤 손을 내고 고르면 `phase == "play"`, 클라이언트가 `clock`을 직접 바꾸면 거부된다.
- [ ] **Step 2: 컴파일을 확인한다.** E2E는 운영 반영 전이라 건너뛴다(작업 6에서 Claude가 돌린다).
- [ ] **Step 3: 마이그레이션을 쓴다.** `clock_step`의 시각 계산은 `timestamptz`와 `interval '1 millisecond' * n`으로 하고, 배열 첨자는 좌석 + 1이다.
- [ ] **Step 4: 앱 전체 테스트가 그대로 통과하는지 확인한다.**
- [ ] **Step 5: 커밋한다.** `feat(p15): 서버 시계와 판정을 만든다`

### Task 2: 앱의 시계 모형 — 서버 시각, 접속 알림, 대신 두기, 서버가 끝낸 판

**Files:**
- Create: `App/Online/MatchClock.swift`, `App/Online/ServerTime.swift`
- Modify: `App/Online/TurnTransport.swift`, `SupabaseTurnTransport.swift`, `MatchRow.swift`, `App/Game/OnlineMatch.swift`, `App/Game/GameSession.swift`, `App/Game/Opening/OpeningSession.swift`, `App/AppContainer.swift`
- Test: `Tests/YachtDiceTests/MatchClockTests.swift`, `OnlineMatchClockTests.swift`(새로), `GameSessionOnlineTests.swift`, `OnlineOpeningTests.swift`

**Interfaces:**
- Consumes: 작업 1의 `clock` 모양과 RPC 결과 `{"clock","now"}`.
- Produces:
  - `struct MatchClock: Codable, Equatable, Sendable` — 위 모양 그대로(`End { reason: Reason; winner: Int? }`, `enum Reason: String { case timeout, away, void }`). `MatchRow.clock: MatchClock?`, `MatchRow.endReason: String?`.
  - `struct ServerTime: Sendable { var offset: Duration; mutating func observe(serverNow: Date, sentAt: Date, receivedAt: Date); func instant(for date: Date) -> ContinuousClock.Instant }` — 왕복의 가운데를 서버 시각으로 보고 가장 짧은 왕복의 값을 쓴다.
  - `TurnTransport`에 `func reportPresence(_ present: Bool) async`, `func tick() async`, `var clock: AsyncStream<ClockUpdate> { get }`(`struct ClockUpdate { let clock: MatchClock; let status: String; let winnerSeat: Int?; let serverNow: Date? }`). `SupabaseTurnTransport`는 RPC 결과·브로드캐스트·폴링 행에서 바뀐 때만 흘린다. `InMemoryTurnTransport`는 테스트가 `emitClock(_:)`으로 흘린다.
  - `OnlineMatch`·`GameSession`: `private(set) var clock: MatchClock?`, `func turnCountdown(for seat: Int) -> OpeningSession.Countdown?`(차례 주인에게만, 서버 마감을 내 시각으로 옮긴 것), `func awayCountdown(for seat: Int) -> OpeningSession.Countdown?`(그 좌석이 해야 할 일이 있는데 나가 있을 때 남은 몫), `private(set) var serverEnd: ServerEnd?`(`struct ServerEnd: Equatable { let reason: MatchClock.Reason; let winnerSeat: Int? }`), `func setOnScreen(_ onScreen: Bool)`(화면이 나타나고 사라질 때·배경으로 갈 때 부른다. 화면에 있는 동안 15초마다 `reportPresence(true)`). 내 차례가 서버 마감 2초 뒤까지 끝나지 않았으면 쉬움 컴퓨터의 수를 대신 둔다(`OnlineMatch`는 초기화에 받은 `substitute: @Sendable (G.State) -> G.Move`, 요트는 `BotPlayer(difficulty: .easy)`의 계획). 상대의 마감이나 몫이 다 될 시각 2초 뒤에는 `tick()`을 부른다. `serverEnd`가 생기면 입력을 잠그고 보류 중인 전송을 멈추며 `onFinished`를 한 번 부른다.
  - `AppContainer`는 온라인 판에 게임별 쉬움 컴퓨터를 `substitute`로 넘긴다(`OmokBot`·`CupPongBot`·`AlkkagiBot`·`ArcheryBot`의 `level: .easy`).
  - `OpeningSession.online`의 5초 손·고르기 시계에서 상대 접속 조건을 지운다.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** 예시 `clock` JSON 디코딩, `ServerTime` 오프셋(서버가 3초 앞선 경우 마감이 3초 일찍 온다), 내 차례 마감 2초 뒤 오목이 쉬움 컴퓨터의 수를 한 번만 둔다, 상대 차례에는 대신 두지 않는다, 상대 마감 2초 뒤 `tick`이 불린다, `status = 'finished'`·`end_reason = 'timeout'` 갱신을 받으면 `serverEnd`가 생기고 그 뒤 `play`가 거짓이다, 무효는 `winnerSeat == nil`, `setOnScreen(false)`가 `reportPresence(false)`를 보내고 `true`면 15초 주기로 보낸다(주기를 줄인 테스트), 요트도 같은 대신 두기와 `serverEnd`를 지난다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** 단위·UI 테스트 전체.
- [ ] **Step 5: 커밋한다.** `feat(p15): 앱이 서버 시계를 따라 대신 두고 서버가 끝낸 판을 받는다`

### Task 3: 화면 — 차례 고리, 남은 몫, 끝난 까닭

**Files:**
- Create: `App/Views/Opening/ClockBadge.swift`
- Modify: `App/Games/Omok/OmokScreen.swift`, `App/Games/CupPong/CupPongScreen.swift`, `App/Games/Alkkagi/AlkkagiScreen.swift`, `App/Games/Archery/ArcheryScreen.swift`, `App/Views/GameScreen.swift`, `App/Views/PlayerStrip.swift`, `App/Views/GameOverBar.swift`
- Test: `Tests/YachtDiceUITests/OnlineClockUITests.swift`(새로, 실행 인자 `-fakeOnlineClock`으로 가짜 전송을 여는 시험용 판), `Tests/YachtDiceTests/ClockBadgeTests.swift`

**Interfaces:**
- Consumes: 작업 2의 `turnCountdown`, `awayCountdown`, `serverEnd`, P15a의 `TimerRing`.
- Produces:
  - `extension View { func clockRing(_ countdown: OpeningSession.Countdown?, urgentBelow: Duration = .seconds(10)) -> some View }` — 명패 테두리에 고리를 겹치고 마지막 10초는 오류색으로 바꾼다. `func awayBadge(_ countdown: OpeningSession.Countdown?) -> some View` — 접속 표시 자리에 남은 몫 고리, 1분 이하면 `m:ss`. 접근성 식별자 `clock.turn.<seat>`, `clock.away.<seat>`.
  - 다섯 화면의 명패에 두 수식어를 단다. 서버가 끝낸 판은 각 게임의 결과 카드(요트는 `GameOverBar`)를 그대로 쓰고, 승패 문구 아래에 끝난 까닭 한 줄(`result.reason`)을 더한다.
  - `-fakeOnlineClock <game>`(UI 테스트용)은 `InMemoryTurnTransport`로 상대 없는 온라인 판을 열고 짧은 마감의 `clock`을 흘린다.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** 내 차례에 `clock.turn.0`이 보이고 상대 차례에는 상대 명패에 있다. 상대가 나가 있으면 `clock.away.1`이 보이고 남은 몫이 1분 이하일 때 `0:59` 같은 글자가 있다. 가짜 서버 끝(`timeout`, 내가 짐)을 흘리면 결과 카드에 "시간 초과로 졌다"가 보인다. 무효는 "무효가 된 경기다". 가장 큰 글자에서 고리와 글자가 명패를 벗어나지 않는다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** UI·단위 테스트 전체와 다섯 게임의 고리·몫·끝난 까닭 캡처(`.superpowers/p15-screens/clock-*.png`).
- [ ] **Step 5: 커밋한다.** `feat(p15): 명패에 차례 고리와 남은 몫을 보이고 끝난 까닭을 적는다`

### Task 4: 푸시 알림 — 제목만, 게임 이름을 붙여

**Files:**
- Modify: `supabase/functions/notify-turn/index.ts`
- Test: `supabase/functions/notify-turn/notify_test.ts`(새로)

**Interfaces:**
- Produces: `planNotification(hook)`이 `{ uid, title }`만 돌려주고 `body`를 없앤다. 차례가 바뀌면 그 좌석에게 `[<게임 이름>] 차례가 돌아왔어요!`, 게스트가 들어오면 방장에게 `[<게임 이름>] 상대가 들어왔어요!`. 게임 이름 표 `{"yacht":"요트 다이스","omok":"오목","cuppong":"컵퐁","alkkagi":"알까기","archery":"활쏘기"}`, 모르는 게임은 보내지 않는다. 끝났거나(`finished`·`abandoned`) 차례가 그대로면 보내지 않는다. APNs 페이로드는 `aps.alert = { title }`.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** 다섯 게임의 차례·입장 제목, 본문 없음, 끝난 판과 같은 차례는 null, 모르는 게임은 null.
- [ ] **Step 2: 실패를 확인한다.** Run: `deno test supabase/functions/notify-turn`
- [ ] **Step 3: 구현한다.** 배포는 하지 않는다.
- [ ] **Step 4: 통과를 확인한다.**
- [ ] **Step 5: 커밋한다.** `feat(p15): 차례 알림을 게임 이름을 붙인 제목 한 줄로 바꾼다`

### Task 5: 한 번에 한 경기와 지우기 제한

**Files:**
- Modify: `supabase/migrations/20261029_match_clock.sql`(같은 파일에 더한다), `App/Online/SupabaseService.swift`, `App/Views/OnlineMenu.swift`
- Test: `Tests/YachtDiceTests/SupabaseE2ETests.swift`(운영 E2E), `Tests/YachtDiceTests/OnlineMenuModelTests.swift`(새로 — 메뉴가 보일 카드를 고르는 순수 함수), `Tests/YachtDiceUITests/MenuUITests.swift`

**Interfaces:**
- Produces:
  - 서버: `matches` 삽입 트리거와 `join_match`가 호출자에게 진행 중인 시간 제한 경기(`status = 'playing' and clock is not null`)가 있으면 `match in progress`로 거부한다. 삭제 트리거(before delete)는 `status = 'finished'`이거나 시간 제한 경기의 `status = 'playing'`이면 `match cannot be deleted`로 거부한다. 기존 E2E의 끝난 판 지우기는 지우지 않고 남기는 쪽으로 고친다(익명 시험 계정의 기록으로 남는다).
  - 앱: `SupabaseService.ServiceError.matchInProgress`("진행 중인 경기가 있습니다. 그 경기를 먼저 끝내 주세요."), `.cannotDelete`. `OnlineMenu`는 진행 중인 시간 제한 경기가 있으면 방 만들기·코드 입력을 숨기고 그 경기의 카드("진행 중인 경기", 상대 이름, 돌아가기)만 보이며 휴지통을 두지 않는다. 다른 게임의 메뉴에서도 그 경기로 돌아가는 카드가 보인다. `func onlineMenuCards(matches: [MatchRow], game: GameID, uid: UUID) -> [OnlineMenuCard]`로 고르는 일을 빼내 테스트한다.
- [ ] **Step 1: 실패하는 테스트를 쓴다.** 메뉴 모형: 시간 제한 경기가 `playing`이면 카드는 그것 하나이고 만들기·입력이 없다, 이전 방의 진행 중 판은 지금처럼 목록과 휴지통, 기다리는 방은 세지 않는다. E2E: 진행 중인 경기가 있는 계정의 방 만들기·참가 거부, 끝난 판과 진행 중 시간 제한 판 지우기 거부, 기다리는 방 지우기 허용.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 구현한다.**
- [ ] **Step 4: 통과를 확인한다.** 단위·UI·패키지 테스트 전체와 `deno test`. 결과를 `.superpowers/p15-screens/verification.md`에 P15b 절로 덧붙인다.
- [ ] **Step 5: 커밋한다.** `feat(p15): 한 번에 한 경기만 두고 시작된 경기는 지우지 못하게 한다`

끝나면 Codex는 `P15B DONE: <커밋 범위> — <테스트 결과>`와 `P15B NEEDS CLAUDE`를 출력한다.

### Task 6 (Claude만): 운영 반영, 함수 배포, 운영 E2E

- [ ] **Step 1:** 사용자 승인을 받아 `20261028_rps_opening.sql`(P15a)과 `20261029_match_clock.sql`을 차례로 운영에 적용하고, `cron.job`에 `match-clock-sweep`이 15초 주기로 있는지, 새 함수·트리거·표가 있는지 읽어 확인한다.
- [ ] **Step 2:** 사용자 승인을 받아 `supabase functions deploy notify-turn`.
- [ ] **Step 3:** `TEST_RUNNER_YACHT_SUPABASE_E2E=1`로 `SupabaseE2ETests` 전체를 돌린다. 실제 시간이 드는 확인 하나 — 두 계정으로 시간 제한 오목 방을 열고 한쪽만 화면에 있게 한 채 30초 남짓 두어 차례 시계가 서버에서 넘김을 세는지 — 를 함께 본다.
