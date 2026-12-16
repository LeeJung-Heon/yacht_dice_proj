# 사과 게임 온라인 대전 설계

- 날짜: 2026-12-17(사용자 지시 2026-12-16 "온라인 대전까지 진행")
- 근거 코드: `apple-game` 브랜치 `ccdea8f`, 마이그레이션은 `20261120_archery_room_venue.sql`까지와 작업 중인 `20261121_apple_bot.sql`
- 처음 쓴 곳은 gitignore된 `.superpowers/apple-online/DESIGN.md`이고, 서버 워커가 이 파일로 옮기면서 코디네이터가 정한 것(1.2)을 본문에 반영했다.
- 표시: "(추측)"은 코드로 확인하지 못한 내용이고, "(제안)"은 범위에 넣지 않은 선택지다.

## 0. 한눈에 보기

사과 게임 온라인은 뱀주사위처럼 서버가 판을 쥐는 2–4인 방이지만, 턴이 없이 모두가 같은 시작 판을 동시에 풀므로 가위바위보·턴 시계·대신 두기를 쓰지 않는다. 서버는 방장이 시작하는 순간 숫자 126개를 만들어 좌석마다 같은 판을 주고, 시작 시각(지금 + 5초)과 끝 시각(시작 + 90초)을 판 기록에 적는다. 앱은 자기 판에서 먼저 지우고 지운 사각형을 하나씩 `apple_clear`로 보내며, 서버는 그 좌석의 판에서 합이 10인지 다시 확인해 점수를 올리고 모든 좌석의 점수만 판 행으로 알린다. 시계는 지금의 `matches.clock`을 "턴이 없는 시계"(`actors = []`, `deadline = 끝 시각`)로 써서 서버 시각 동기화·접속 표시·끝 시각의 `match_tick`과 15초 `clock_sweep`을 그대로 얻고, 판돈·정산·전적·방·초대·안전 메뉴·이모지 반응은 뱀주사위가 쓰는 장치를 그대로 쓴다.

## 1. 정한 것(최종)

1. 방은 2–4인이고 판돈은 기본 판돈(1만·5만·10만·50만 원)이며 보유금 기준은 판돈 그대로다. `stake_allowed`·`stake_minimum`의 기본 분기가 이미 이 값이므로 이 함수들은 바꾸지 않는다. `matches_stake_check`는 판돈 판에 가위바위보(`opening`)를 요구하므로 사과 판만 빼 준다(2.5). 토너먼트는 없다(`RoomCapacity.isTournament`는 사과 게임에 늘 거짓이다).
2. 방의 컴퓨터 좌석은 두지 않는다. 서버가 컴퓨터를 실시간으로 움직일 장치가 없으므로 `add_room_bot`이 사과 방을 거절하고, 대기실 좌석 상자(`SeatCard`)는 사과 방에서 컴퓨터 버튼을 숨긴다. 기존 구조로 싸게 할 수 있는 방법은 7.4에 제안으로 적었지만 하지 않기로 했다(1.2).
3. 판은 서버가 만든다. 시작할 때 `gen_random_bytes`로 1–9를 고르게 126개 뽑고(Swift `AppleGame.initial`과 같은 분포), 모든 좌석이 그 판에서 시작해 각자 자기 판을 지운다. 씨앗을 두지 않는 이유는 SQL에 SplitMix64가 없고 64비트 부호 없는 연산을 plpgsql로 옮길 이유가 없기 때문이다. 앱은 응답의 `board`(`AppleGame.State`의 Codable 모양)를 그대로 디코딩하므로 `State(columns:rows:cells:)`를 따로 부르지 않고, 이 디코딩이 크기·칸 값·점수 검사를 함께 한다.
4. 가위바위보와 선공은 없다. 방장이 시작하면 서버가 시작 시각(`now() + 5초`)과 끝 시각(시작 + 90초)을 정해 `log.apple`에 적고, 앱은 서버 시각 기준으로 카운트다운한 뒤 시작한다. 서버 시각은 지금 온라인 시계처럼 `MatchClockSession`의 `ServerTime`(가장 짧은 왕복의 중간 시각을 단조 시계에 고정)으로 얻는다.
5. 지울 때마다 서버에 보낸다. 앱은 같은 규칙의 Swift 엔진으로 자기 화면에서 먼저 지우고, 지운 사각형을 큐에 넣어 앞의 것이 응답을 받은 뒤 다음 것을 보낸다. 서버는 부른 사람 좌석의 판에서 합이 10이면 지우고 점수를 올린 뒤, 거절하든 받아들이든 그 좌석의 서버 판을 응답에 싣는다. 큐가 비면 앱은 마지막 응답의 판과 자기 판이 다를 때 서버 판으로 바꾼다.
6. 서버는 끝 시각 + 1초까지 지우기를 처리하고, 앱은 서버 시각으로 끝 시각에 입력을 막는다. 큐에 남은 지우기는 그 1초 동안 계속 보낸다.
7. 다른 좌석에는 점수만 알린다. 좌석별 판은 앱이 읽지 못하는 `apple_boards` 테이블에 두고, 판 행(`matches.log.apple`)에는 점수·막힘 신고·나감만 둔다. 화면은 지금 컴퓨터 대전처럼 상대의 점수만 보인다.
8. 끝은 두 가지다. 끝 시각 + 1초가 지나면 `time`으로, 나가지 않은 모든 좌석이 "더 지울 수 없음"(`apple_done`)을 보내면 `done`으로 끝난다. 서버는 이 신고를 검증하지 않고(거짓 신고는 본인만 손해다) 신고한 좌석의 지우기를 더 처리하지 않는다. 앱은 큐가 비고 서버 판으로 동기화한 뒤 그 판에 둘 수 있는 수가 없을 때 자동으로 신고한다. 끝 시각이 지난 뒤의 끝 처리는 지금 시계 장치가 부른다. 앱의 `MatchClockSession`이 마감(`clock.deadline` = 끝 시각) + 2초에 `match_tick`을 보내고, 아무 앱도 없으면 15초마다 도는 `clock_sweep`이 마감 + 1.5초 뒤에 부르며, 둘 다 `clock_tick_as`의 사과 분기(`apple_tick`)로 들어간다. 그보다 먼저 끝 시각 + 1초 뒤의 `apple_clear`·`apple_done`이 오면 그 함수가 끝 시각을 직접 보고 `apple_finish`를 부른다(1.2).
9. 순위는 점수 순이고 동점은 공동 순위다. 2좌석은 점수가 높은 좌석이 상대 판돈을 받고 동점이면 환불한다(`settle_pay`, 이긴 좌석 null). 3–4좌석은 사람 1등(공동 포함)들이 사람 판돈 합(도중에 나간 사람의 판돈 포함)을 나누고, 모두 1등이면 환불한다(`settle_ranked`, 뱀주사위와 같다).
10. 시작 시각 전에 누가 나가면 판은 무효(`void`)이고 모두 환불한다. 시작 뒤에 나가면 그 사람만 판돈을 잃고 순위에서 빠진다. 2좌석은 남은 사람이 곧바로 이기고(`away`), 3–4좌석은 나간 사람이 그 순간 판돈을 잃고(`snakes_forfeit` 재사용) 사람이 하나 남으면 그 사람이 이기며 끝난다(`last`). 남은 사람이 모두 이미 막힘 신고를 했으면 그 나가기로 `done` 끝이 된다.
11. 끊긴 사람은 끝 시각까지 올린 점수로 순위에 든다. 사과 시계에는 턴 주인(`actors`)이 없으므로 away 5분 몫·무효가 생기지 않는다. 다시 들어오면 `apple_state`로 내 판·모두의 점수·시작·끝 시각을 읽어 이어 하고, 끝 시각이 지났으면 결과만 보인다.
12. 사과 규칙 버전 1(`AppleGame.rulesVersion`)을 서버에 알린 앱만 사과 방을 만들거나 앉는다(`apple_room_check`). 기기 안 사과와 온라인은 한 빌드로 내므로(1.2) 예전 앱은 빌드 35 이하뿐이고, 이 앱들은 `rulesVersions`에 사과가 없어 막히고, `my_invites`의 새 인자 `p_apple`을 보내지 않아 사과 초대가 보이지 않으며, 푸시 토큰의 게임 목록에 사과가 없어 사과 초대 푸시도 받지 않는다. 예전 앱의 다른 게임은 그대로 돈다(2.8).
13. 안전 메뉴(차단·신고), 이모지 반응, 결과의 돈 표시, 대기실·초대는 지금 것을 쓴다. `turn_seat`이 늘 null이라 `matches_turn_webhook`이 턴 푸시를 보내지 않는다. 턴이 없으므로 반응 배지는 턴으로 지우지 않고 다음 이모지가 올 때까지 남는다(1.2).
14. 미션은 온라인 판도 근거가 된다(`apple.easy`, `apple.medium`, `apple.hard`). 판정은 미션 워커가 만든 `MissionJudge.apple(bestClear:scores:seat:rivals:)`를 그대로 쓰고 온라인 판은 상대 좌석마다 `.person`을 넘긴다. 이 판정은 `.person`을 어려움 상대로 보므로(`MissionRival.isHard`) 온라인 단독 1등이면 `apple.hard`도 돌려주고, 오목의 같은 이름 미션도 사람 상대 승리를 인정하므로 앱은 `apple.hard`를 빼지 않고 판정 결과를 그대로 청구한다(1.2). `bestClear`는 `AppleOnlineMatch`가 서버가 받아 준(`applied: true`) 지우기의 사과 수로 세며, 다시 들어온 판은 그 앞의 지우기를 세지 못한다. 서버는 `20261122`가 `mission_catalog`에 사과를 넣고 `mission_min_seconds('apple')`이 기본 30초이며 `claim_mission`의 판 근거 분기가 게임과 무관하므로 미션 함수는 바꾸지 않는다.
15. 화면은 지금 `AppleScreen`을 함께 쓰고, 상대 점수 표시에 실제 사람(닉네임)이 온다. 새 상태는 시작 전 카운트다운, 연결 중(입력 잠김), 내 판이 막혀 기다리는 중, 상대가 나감, 나가기 확인, 결과의 순위·돈(정산 대기 포함), 무효다(5절).
16. 자동 풀이(매크로) 방지, 관전, 상대 판 보기, 서버의 막힘 검증은 범위 밖이다.

### 1.1 초안에서 바꾼 것

| 초안 | 바꾼 것 | 이유 |
|---|---|---|
| 3. 숫자 126개를 판 기록에 둔다 | 좌석별 판은 `apple_boards` 테이블에 두고 판 기록(`log.apple`)에는 점수·신고·나감·시각만 둔다 | 판 행은 지울 때마다 모든 좌석에 방송되므로 판 넷(약 1.5KB)을 매번 싣지 않고, 7번 "점수만 알린다"를 데이터에서도 지킨다 |
| 3. 앱은 `State(columns:rows:cells:)`로 받는다 | 응답의 `board`를 `AppleGame.State`로 바로 디코딩한다 | 이 생성자는 점수를 0으로 두므로 다시 들어온 판의 점수를 실을 수 없고, Codable 디코딩은 같은 검사를 하면서 점수까지 읽는다 |
| 5. 거절하면 서버 상태로 내 판을 다시 읽는다 | 모든 응답이 내 서버 판을 싣고, 거절이 있어도 큐는 끝까지 보내며 큐가 빌 때 한 번 서버 판으로 바꾼다 | 따로 읽는 왕복이 없고, 거절 뒤의 지우기도 서버 판에서 성립하면 살아남는다 |
| 4. 시계 차이는 지금 방식을 따른다 | `matches.clock`을 턴 없는 시계(`actors = []`, `deadline` = 끝 시각, `started = true`)로 두고 `clock_tick_as`에 사과 분기를 둔다 | 앱의 `MatchClockSession`(시각 동기화·접속·끝 시각 tick)과 서버 `clock_sweep`을 고치지 않고 쓴다 |
| 8. 신고를 보낸다 | 앱이 큐를 비우고 서버 판에 수가 없을 때 자동으로 보낸다 | 로컬 컴퓨터 대전도 막힘을 자동으로 판정하고, 버튼을 두면 누르지 않는 사람 때문에 판이 길어진다 |
| 15. 새 상태 네 가지 | 연결 중(입력 잠김)·나가기 확인·무효를 추가한다 | `acceptsInput`이 거짓인 동안과 시작 전 나가기(무효)를 보여야 한다 |

### 1.2 코디네이터가 정한 것(2026-12-17)

이 절은 이 문서의 다른 곳보다 앞서고, 본문은 이 절에 맞게 고쳤다.

1. 미션: 온라인 판의 단독 1등도 `apple.hard`로 인정한다. `MissionRival.isHard`가 사람을 어려움 상대로 세고 오목의 같은 이름 미션도 사람 상대 승리를 인정하므로 같은 규칙을 따른다. 앱에는 `apple.hard`를 빼는 코드를 두지 않는다(1절 14번, 3.8, A6).
2. 받아들인 지우기 하나에 판 행을 한 번만 쓴다. 처음 설계는 `apple_clear`가 `apple_tick`을 먼저 불러 시계를 다시 쓰게 되어 있었는데, 그러면 지울 때마다 행이 두 번 바뀌고 방송도 두 번 간다. 그래서 `apple_clear`와 `apple_done`은 끝 시각을 직접 확인하고(끝 시각 + 1초가 지났으면 `apple_finish`), 접속 판정용 시계 갱신은 다른 게임처럼 `match_tick`·`match_presence`·`clock_sweep`이 맡는다. 거절된 지우기는 판 행을 쓰지 않는다(2.4, 2.6).
3. 7.3의 값은 이 문서대로 간다. 준비 시간 5초, 늦은 지우기 여유 1초, 카운트다운 동안 판을 가린다, 온라인 결과는 "대기실로" 하나, 이모지 배지는 다음 이모지까지 남긴다, 기기 안 사과와 온라인은 한 빌드로 낸다. 7.4의 컴퓨터 좌석 제안은 하지 않는다.

## 2. 서버

### 2.1 마이그레이션

- `20261123_apple_engine.sql`: 엔진 함수 두 개(`apple_cells`, `apple_apply`)와 권한 회수다. 테이블이나 기존 함수는 건드리지 않는다.
- `20261124_apple_online.sql`: 1부 방·시작, 2부 지우기·신고·끝, 3부 시계·나가기·정산이다. 기존 함수는 2.5의 기준 정의 위에서 그대로 옮겨 필요한 줄만 고치고, 파일 끝에 `notify pgrst, 'reload schema';`를 둔다.
- `20261121`(컴퓨터 보상, `bot_tickets_game_check`만 바꾼다)과 `20261122`(미션, `mission_catalog`만 다시 정의한다)는 다른 워커가 쓰며 2.5의 함수와 겹치지 않는다. 두 파일이 커밋 전에 바뀌어 2.5의 함수를 다시 정의하게 되면 그 정의 위에서 고친다.

### 2.2 테이블과 판 기록

`matches` 행은 뱀주사위처럼 2좌석은 방장·손님 열(`host_uid`=좌석 0, `guest_uid`=좌석 1), 3–4좌석은 `seat_uids`·`seats`를 쓴다. 2좌석 행의 좌석 번호는 방 좌석이 아니라 방장 0·손님 1이다. `opening`은 null, `turn_seat`은 늘 null, `totals`는 좌석별 점수, `event_count`는 지우기·신고·나감·끝마다 1씩 오른다.

`log` 모양(앱이 행 방송으로 읽는 경계):

```json
{
  "apple": {
    "rulesVersion": 1,
    "columns": 9,
    "rows": 14,
    "startsAt": "2026-12-17T03:00:05.123456+00:00",
    "endsAt": "2026-12-17T03:01:35.123456+00:00",
    "scores": [0, 0, 0],
    "done": [false, false, false],
    "left": [false, false, false],
    "ending": null
  }
}
```

- 시각은 `to_jsonb(timestamptz)` 꼴이고 앱은 시계처럼 `ClockDate.parse`로 읽는다.
- `ending`은 `apple_finish`가 `time` 또는 `done`으로 적는다. 나가기로 끝난 판(`away`·`last`)과 무효(`void`)는 `clock.end.reason`에 있고, 응답의 `ending`이 둘을 합쳐 준다(2.4).
- 3–4좌석 판에서 나간 좌석은 `group_drop_row`가 `log.drops`와 `seats[].dropped·rank`에도 적는다.
- 판 크기와 시간은 `log.apple`에서 읽으므로 9×14·90초를 바꿀 때 서버 상수만 고치면 되고 규칙 버전을 올리지 않는다.

새 테이블:

```sql
create table public.apple_boards (
  match_id uuid not null references public.matches(id) on delete cascade,
  seat smallint not null,
  cells jsonb not null,        -- 행 우선 columns × rows, 0은 빈 칸, 1–9는 사과
  primary key (match_id, seat)
);
alter table public.apple_boards enable row level security;
revoke all on table public.apple_boards from public, anon, authenticated;
```

시계(`matches.clock`) 모양: 2좌석은 `clock_step(null, {"type":"step","phase":"play","actors":[],"limitMs":90000,"started":true}, now())`, 3–4좌석은 `clock_initial(모두 false)`에 같은 step을 적용한 뒤 `deadline`을 끝 시각으로 둔다. 앱의 `MatchClock` 디코딩 조건(좌석 수 2–4, 배열 길이, `limitMs > 0`, 중복 없는 `actors`)을 만족한다.

```json
{"phase":"play","actors":[],"limitMs":90000,"deadline":"<endsAt>","leftMs":null,"turnMissed":false,
 "misses":[0,0],"present":[false,false],"seen":[null,null],"awayUsedMs":[0,0],"awaySince":[null,null],
 "started":true,"end":null}
```

턴 주인이 없으므로 `clock_step`의 presence 분기는 `present`·`seen`만 바꾸고 away 몫을 쓰지 않는다. `deadline`은 사과 분기만 쓰는 끝 시각이라, `apple_tick`은 `clock_step`의 tick을 부를 때 `deadline`을 null로 넣었다가 결과에 끝 시각을 다시 넣는다(마감 분기가 `actors[0]` null로 놓침을 세지 않게 한다). `started = true`는 시작 뒤 나가기에서 `clock_drop`이 무효로 끝내지 않게 하려는 값이고, 시작 전 나가기의 무효는 사과 분기가 `startsAt`으로 정한다.

### 2.3 상수

| 이름 | 값 | 쓰는 곳 |
|---|---|---|
| 판 크기 | 9 × 14 | `apple_start_room`(Swift `AppleGame.defaultColumns`·`defaultRows`와 같다) |
| 준비 시간 | 5초 | `apple_start_room`. 손님 앱이 방을 2초마다 읽고(`RoomStore.pollInterval`) 판을 열어 첫 접속 응답으로 시각을 동기화하는 데 드는 시간이다 |
| 제한 시간 | 90초 | `apple_start_room`, `clock.limitMs` |
| 늦은 지우기 여유 | 1초 | `apple_clear`, `apple_done`, `apple_tick` |

### 2.4 새 함수

앱이 부르는 RPC(`authenticated`에 grant, `public`·`anon`에서 revoke):

| 함수 | 인자 | 하는 일 | 오류 |
|---|---|---|---|
| `apple_state` | `p_match uuid` | 부른 사람의 스냅샷을 준다. 읽기만 한다(`stable`) | `not signed in`, `not a participant` |
| `apple_clear` | `p_match uuid, p_min_column integer, p_min_row integer, p_max_column integer, p_max_row integer` | 판 행을 잠그고 끝 시각을 직접 본다(`apple_tick`을 부르지 않는다). 진행 중인데 `now() ≥ endsAt + 1초`면 `apple_finish(..., 'time')`을 부르고 `applied: false`를 준다. 판이 진행 중이고 `startsAt ≤ now() < endsAt + 1초`이며 그 좌석이 신고·나가기 전이고 `apple_apply`가 성립하면 `apple_boards`의 판을 바꾸고 `log.apple.scores`·`totals`·`event_count`를 올려 판 행을 한 번 쓴다. 거절하면 판 행을 쓰지 않는다. 스냅샷에 `applied`를 실어 준다 | `not signed in`, `not a participant`(그 밖의 거절은 오류 없이 `applied: false`) |
| `apple_done` | `p_match uuid` | 같은 방식으로 끝 시각을 직접 보고, 같은 조건에서 그 좌석의 `done`을 참으로 두고 `event_count`를 올리며, 나가지 않은 좌석이 모두 신고했으면 같은 쓰기에서 `apple_finish(..., 'done')`으로 끝낸다. 이미 신고했으면 판 행을 쓰지 않고 `applied: false`다 | 위와 같다 |

서버 안에서만 쓰는 함수(모두 revoke):

| 함수 | 인자·반환 | 하는 일 |
|---|---|---|
| `apple_cells` | `(p_columns integer, p_rows integer) returns jsonb`, volatile | 1–9를 고르게 뽑은 배열. 바이트가 252 미만일 때만 `% 9`를 쓴다. 테스트는 `yacht.apple_cells` 설정(`session_user <> 'authenticator'`일 때만)으로 판을 정한다(`snakes_dice`와 같은 장치) |
| `apple_apply` | `(p_cells jsonb, p_columns, p_rows, p_min_column, p_min_row, p_max_column, p_max_row integer) returns jsonb`, immutable | 사각형이 판 안이고(`0 ≤ min ≤ max < 크기`) 남은 사과의 합이 정확히 10이면 `{"cells": 바뀐 배열, "removed": 지운 수}`, 아니면 null. Swift `AppleGame.canApply`·`apply`와 같은 판정이다 |
| `apple_room_check` | `(p_game text, p_rules_versions jsonb) returns void` | 사과 방이면 `room_rules_version(p_rules_versions, 'apple')`이 1이 아닐 때 `rules version mismatch` |
| `apple_start_room` | `(r public.rooms) returns jsonb` | 컴퓨터 좌석이 있으면 `bots not allowed`, 쓸 수 있는 돈이 판돈보다 적은 사람이 있으면 `insufficient funds`로 거절하고, `ensure_match_available` 뒤 판 행·`apple_boards`·시계를 만들어 사람마다 판돈을 묶은 뒤 방을 `playing`으로 둔다. `{"kind":"match","match": 행}`을 준다 |
| `apple_seat` | `(p_match uuid) returns integer` | 로그인한 사람의 판 좌석. 판이 없거나 사과 판이 아니거나 앉지 않았으면 `not a participant` |
| `apple_snapshot` | `(p_match uuid, p_seat integer) returns jsonb`, stable | 아래 스냅샷 |
| `apple_tick` | `(p_match uuid, p_now timestamptz) returns void` | 판 행을 잠그고, 진행 중이며 `p_now ≥ endsAt + 1초`면 `apple_finish(..., 'time')`, 아니면 `deadline`을 뺀 시계로 `clock_step` tick(접속 끊김 판정)을 한 뒤 끝 시각을 되돌려 `clock_store` |
| `apple_store` | `(m public.matches) returns void` | `yacht.clock`을 켜고 판 행(`log`·`event_count`·`totals`·`status`·`winner_seat`·`seats`·`clock`·`end_reason`)을 한 번 쓴다 |
| `apple_finished` | `(m public.matches, p_ending text) returns public.matches` | 쓰지 않고 행을 끝난 모양으로 바꾼다(아래 `apple_finish`의 규칙). `apple_done`·`apple_leave`가 신고·나감과 끝을 같은 쓰기에 담을 때 쓴다 |
| `apple_finish` | `(p_match uuid, p_ending text) returns void` | 판 행을 잠그고 진행 중일 때만 `status = finished`, `ending` 기록, `clock.deadline = null`, `event_count + 1`. 2좌석은 점수가 높은 좌석을 `winner_seat`(동점 null)으로, 3–4좌석은 `group_ranking`의 순위를 `seats[].rank`에 적고 `winner_seat = (group_winners(m))[1]`로 둔다(`group_drop_row`의 "앱이 끝낸 판" 분기와 같은 규칙). `end_reason`은 null이다 |
| `apple_leave` | `(p_match uuid, p_seat integer, p_now timestamptz) returns void` | 2.6의 나가기 |
| `matches_guard_apple` | 트리거 | `authenticated`가 사과 판 행을 만들거나 `log`·`event_count`·`turn_seat`·`status`·`winner_seat`·`totals`·`game`을 바꾸면 `server owned match`(`matches_guard_snakes`와 같다) |

스냅샷(앱과 서버가 만나는 경계):

```json
{
  "seat": 1,
  "revision": 42,
  "status": "playing",
  "board": {"columns": 9, "rows": 14, "cells": [3, 0, 7, "… 126개"], "score": 18},
  "scores": [21, 18, 9],
  "done": [false, false, true],
  "left": [false, false, false],
  "startsAt": "2026-12-17T03:00:05.123456+00:00",
  "endsAt": "2026-12-17T03:01:35.123456+00:00",
  "ending": null,
  "ranks": null,
  "applied": true
}
```

- `revision`은 `matches.event_count`, `status`는 `matches.status`(`playing`·`finished`·`abandoned`)다.
- `board`는 부른 좌석의 서버 판이고 모양은 `AppleGame.State`의 Codable과 같다(`score`는 그 좌석의 점수).
- `ending`은 `log.apple.ending`(`time`·`done`)이 있으면 그것, 없으면 `clock.end.reason`(`away`·`last`·`void`), 진행 중이면 null이다.
- `ranks`는 `finished`일 때만 있다. 3–4좌석은 `seats[].rank`, 2좌석은 점수로 정하되(동점 `[1, 1]`) `away` 끝은 이긴 좌석 1·나간 좌석 2다. `abandoned`이면 null이다.
- `applied`는 `apple_clear`·`apple_done` 응답에만 있다.

### 2.5 다시 정의하는 기존 함수

| 함수 | 기준 정의 | 바꿀 것 |
|---|---|---|
| `matches_game_check`, `rooms_game_check`(제약) | `20261114` | 게임 목록에 `apple` 추가 |
| `create_room(text,text,integer,smallint,text,jsonb,text,text)` | `20261120` | 게임 목록에 `apple`, 인원 조건 `p_game in ('seotda','snakes','apple') and p_capacity between 3 and 4`, `perform apple_room_check(...)`. 시그니처는 그대로라 drop하지 않는다 |
| `room_take_seat` | `20261117` | `perform apple_room_check(r.game, p_rules_versions)` |
| `add_room_bot` | `20261102` | 사과 방이면 `bots not allowed` |
| `my_invites` | `20261120` | 3인자 함수를 drop하고 `p_apple boolean default false`를 끝에 추가한 4인자로 다시 만들며 조건 `(coalesce(p_apple,false) or r.game <> 'apple')`을 추가한다. 예전 앱의 0–3인자 호출은 기본값으로 이 함수에 닿는다 |
| `start_room` | `20261120` | 토너먼트 분기 바로 뒤(컴퓨터 판 분기 앞)에 `if r.game = 'apple' then return public.apple_start_room(r); end if;` |
| `matches_stake_check` | `20261107` | 판돈 판의 `opening is null` 거절에서 사과 판을 뺀다(`new.opening is null and new.game <> 'apple'`). 사과 판 행은 서버만 만들므로 앱이 가위바위보 없는 판돈 판을 만들지는 못한다 |
| `matches_stake_hold` | `20261114` | 제외 목록에 `apple`(2좌석 판돈도 `apple_start_room`이 묶는다) |
| `clock_tick_as` | `20261114` | 뱀주사위 분기 뒤에 사과 분기: 진행 중이고 `log ? 'apple'`이면 `apple_tick` 뒤 같은 모양의 jsonb를 돌려준다 |
| `leave_match` | `20261114` | `clock_tick_as` 뒤 뱀주사위 분기 옆에 `if m.game = 'apple' and m.log ? 'apple' then perform apple_leave(p_match, s, now()); return clock_tick_as(p_match, now()); end if;`, 그리고 `not a group match` 조건의 목록에 `apple` |
| `matches_stake_settle` | `20261114` | `if new.game = 'snakes'`를 `new.game in ('snakes', 'apple')`로 |
| `match_money` | `20261114` | 도중에 빠진 N좌석 사람의 분기 조건을 `m.game in ('snakes', 'apple')`로 |

바꾸지 않는 것: `room_state`·`lobby_rooms`(사과 전용 필드가 없다), `stake_allowed`·`stake_minimum`, `clock_step`·`clock_sweep`·`clock_drop`·`clock_store_drops`·`group_drop_row`, `settle_pay`·`settle_ranked`, `account_game_record`·`account_records`(2좌석은 `winner_seat`, N좌석은 `seats[].rank`로 센다), `claim_mission`, `snakes_forfeit`(본문이 게임과 무관해 그대로 부른다), `matches_turn_webhook`.

### 2.6 흐름

시작(`start_room` → `apple_start_room`): 대기실의 준비·접속 확인과 초대 삭제는 `start_room` 앞부분이 그대로 하고, `apple_start_room`이 `startsAt = now() + 5초`, `endsAt = startsAt + 90초`, `apple_cells(9, 14)`로 판 행을 만든 뒤 좌석마다 같은 판으로 `apple_boards` 행을 넣고, 사람마다 `stake_take`(2좌석은 방장 0·손님 1)한 다음 `yacht.clock`을 켜고 시계·`guest_uid`(2좌석)·`status = playing`을 쓴다.

지우기(`apple_clear`): 처리 조건이 하나라도 맞지 않으면 아무것도 쓰지 않고 `applied: false` 스냅샷을 준다. 받아들인 지우기는 판 행을 한 번만 쓴다(시계를 다시 쓰지 않는다, 1.2). 판 행을 `for update`로 잠그므로 여러 좌석의 동시 지우기는 한 줄로 서고, 같은 사각형을 두 번 보내면 두 번째는 합이 0이라 거절된다(재시도가 안전하다).

끝: `time`은 `apple_tick`(앱의 `match_tick`, `clock_sweep`, `leave_match` 앞의 `clock_tick_as`)이나 끝 시각 + 1초 뒤에 온 `apple_clear`·`apple_done` 중 먼저 오는 것이, `done`은 `apple_done`이나 나가기가 `apple_finish`를 부른다. `status`가 바뀌면 `rooms_match_ended`가 방을 대기로 되돌리고 `matches_stake_settle`이 곧바로 정산한다.

나가기(`leave_match` → `apple_leave`): 이미 나간 좌석이거나 끝난 판이면 그대로다.

- `p_now < startsAt`: `log.apple.left[s] = true`, `clock.end = {"reason":"void","winner":null}`, `status = abandoned`, `end_reason = void`를 판 행에 한 번 쓴다(`apple_store`) → 모두 환불.
- 2좌석, 시작 뒤: `log.apple.left[s] = true`, `present[s] = false`, `clock.end = {"reason":"away","winner":1-s}`, `status = finished`, `winner_seat = 1-s`, `end_reason = away`를 한 번 쓴다 → 남은 사람이 판돈을 받는다.
- 3–4좌석, 시작 뒤: `snakes_forfeit(p_match, s)`로 판돈을 먼저 잃게 하고(이 함수가 `seats`를 한 번 쓴다), `clock_drop(c, s, 'left', 1, p_now, false)`와 `left[s] = true`를 `group_drop_row`로 행에 담아 한 번 쓴다. 사람이 하나 남으면 `last` 끝이고, 남은 좌석이 모두 이미 신고했으면 같은 쓰기에서 `done`으로 끝낸다.
- `event_count`는 사건마다 오르므로 신고·나감과 끝을 같은 쓰기에 담으면 2 오른다.

정산: `matches_stake_settle`의 뱀주사위 분기를 같이 쓴다. `abandoned`는 `stake_release`·`refunded`, `finished`는 2좌석 `settle_pay(winner_seat)`(동점이면 null이라 환불), 3–4좌석 `settle_ranked`다.

### 2.7 권한

`apple_boards`는 RLS를 켜고 모든 역할에서 회수한다. 엔진·내부 함수는 `public`·`anon`·`authenticated`에서 회수하고, `apple_state`·`apple_clear`·`apple_done`만 `authenticated`에 준다. 모든 함수는 `security definer set search_path = ''`이고, 서버가 판 행을 쓸 때는 지금처럼 `yacht.clock`을 켠다.

### 2.8 예전 앱 호환

- 빌드 35 이하에는 사과 게임이 없다. 사과 로비를 열지 않고, `create_room` 시그니처는 그대로이며, `room_take_seat`은 규칙 버전으로 막고, `my_invites`는 `p_apple`을 보내지 않으면 사과 초대를 빼며, `device_tokens.games`에 사과가 없어 `invitableTokens`가 사과 초대 푸시를 보내지 않는다(빌드 30 이하는 목록이 비어 모든 초대 푸시를 받지만 열어도 초대가 보이지 않는다).
- 예전 코드 참가(`join_match`)는 `status = 'waiting'`이고 `guest_uid`가 빈 행만 받는데 사과 판 행은 처음부터 `playing`이라 그 경로로 들어올 수 없다.
- 기존 함수의 시그니처가 바뀌는 것은 `my_invites` 하나이고 기본값으로 예전 호출을 받는다.

## 3. 앱

### 3.1 새 파일

| 파일 | 내용 |
|---|---|
| `App/Online/AppleBackend.swift` | `AppleSnapshot`(2.4 JSON, `board: AppleGame.State`, 시각은 `ClockDate.parse`), `AppleWire`(행 방송의 `log.apple`), `AppleBackend` 프로토콜(`state`·`clear(match:rect:)`·`done`), `SupabaseAppleBackend`, 테스트용 `InMemoryAppleServer` actor와 `InMemoryAppleBackend`(Swift 엔진으로 좌석별 판·시각·신고·나가기·끝을 재현하고 붙은 전송에 행 갱신을 흘린다) |
| `App/Games/Apple/AppleOnlineMatch.swift` | 온라인 한 판(3.5–3.7) |
| `App/Online/FakeAppleOnline.swift` | UI 테스트 전용 `-fakeAppleOnline` 판(3인, 씨앗 고정, 상대 둘은 `AppleBot`이 서버 안에서 지운다, 판돈 1만 원, `FixtureSeatMoneyBackend`). 제한 시간을 줄이는 인자(예: `-fakeAppleSeconds 20`)를 둔다 |

### 3.2 바꾸는 파일

- `Packages/GameCore/Sources/GameCore/AppleGame.swift`: 문서 주석의 "판은 씨앗 하나로 정해지고(온라인에서 모든 좌석이 같은 판을 쓴다)"를 "온라인은 서버가 만든 칸 배열을 쓴다"로 고친다. 코드는 바꾸지 않는다.
- `App/Games/GameCatalog.swift`: 아홉 게임이 모두 서버에 있으므로 `isOnline`과 `online`을 지우고 쓰는 곳을 `allCases`로 바꾼다. `Mission.all`·`MissionsScreen`·`MissionStore.minimumWait(.apple)`은 미션 워커가 이미 `allCases`와 31초로 바꿨으므로(아직 커밋 전) 남는 곳은 `AppContainer`(`-openCodeMenu`, `showLobby`, `showRoom`)와 테스트(`AppleHubTests`, `RoomStoreTests`, `StakeRulesTests`)이고, 미션 워커의 커밋이 들어온 뒤에 한다.
- `App/Online/StakeRules.swift`: `options(for:)`의 `.apple: []`를 지워 기본 판돈을 쓴다.
- `App/Online/Room.swift`: `RoomCapacity.options(for: .apple)`을 `[2, 3, 4]`로.
- `App/Online/SupabaseService.swift`: `rulesVersions`에 `AppleGame.id: AppleGame.rulesVersion`, `initialLog`에 `AppleGame.id` → `{"rulesVersion": 1}`(서버가 쓰지 않는다), `myInvitesParameters`에 `"p_apple": true`. `rulesVersions`가 푸시 토큰의 게임 목록도 되므로 따로 고칠 곳이 없다.
- `App/Views/Lobby/SeatCard.swift`: `iAmHost && game != .apple`일 때만 컴퓨터 버튼을 보인다.
- `App/Games/Apple/AppleMenu.swift`: "온라인 대전" `ModeCard`(→ `container.showLobby(.apple)`)를 추가한다. 미션 영역은 미션 워커 몫이다.
- `App/Online/MatchClockSession.swift`: 서버 시각을 단조 시각으로 바꾸는 `func serverInstant(for date: Date) -> ContinuousClock.Instant?`를 추가한다(동기화 전이거나 복귀 시계를 기다리는 동안 nil). 기존 동작은 바꾸지 않는다.
- `App/AppContainer.swift`: `case playingAppleOnline(AppleOnlineMatch)`, `launchSupabaseMatch`의 `.apple` 분기(뱀주사위 분기와 같은 모양, 관전 거절), `launchAppleOnline`(미션·끝 처리: `records.reload`, `wallet.track(match:outcome: .unfinished, serverEnded: true)`, `settledNet`), `currentGame`, `stopCurrentGame`, 진행 중 판 확인(`!match.isFinished`), `PushRegistration.currentMatchID`. `startRoomBotGame`의 `.apple`은 컴퓨터 좌석이 없어 닿지 않으므로 그대로 둔다.
- `App/YachtDiceApp.swift`: `.playingAppleOnline`이면 `AppleScreen`을 온라인 모델로 그린다.
- `App/Games/Apple/AppleScreen.swift`, `AppleLocalMatch.swift`: 3.3.

### 3.3 AppleScreen 함께 쓰기

`AppleScreen`이 지금 `AppleLocalMatch`에서 읽는 것은 `boards[0]`, `phase`, `remaining`, `seconds`, `levels.count`, `scores`, `names`, `standings`, `play(_:)`뿐이므로, 화면이 읽는 것만 모은 `@MainActor` 프로토콜(이름 예: `AppleMatchModel`, `AnyObject & Observable`)을 두고 `AppleLocalMatch`와 `AppleOnlineMatch`가 따르게 하며 `AppleScreen`은 `any AppleMatchModel`을 받는다. `AppleLocalMatch.Phase`는 테스트가 쓰므로 그대로 두고 프로토콜용 계산 속성으로 옮긴다. 아래는 제안이고 이름은 앱 워커가 정한다(경계가 아니다).

```swift
@MainActor protocol AppleMatchModel: AnyObject, Observable {
    var board: AppleGame.State { get }          // 내 판. 온라인은 서버 확인 전 먼저 지운 판이다.
    var seconds: TimeInterval { get }
    var remaining: TimeInterval { get }         // 시작 전이면 seconds. TimelineView 안에서 읽는다.
    var startsIn: TimeInterval? { get }         // 온라인 카운트다운. 로컬은 nil.
    var rivals: [AppleRival] { get }            // 나를 뺀 좌석: 이름·점수·나감·접속
    var stage: AppleStage { get }               // countdown·connecting·playing·waiting·finished(AppleResult)
    func play(_ rect: AppleGame.Rect) -> Bool
}
```

`AppleResult`는 끝난 이유(`timeUp`·`noMoves`·`lastStanding`·`opponentLeft`·`iLeft`·`void`)와 결과 행(`GroupResultPresentation.standings(_:money:isOnline:)`로 만든 순위·점수·돈, 정산 대기 여부)을 싣는다. 로컬 결과의 "다시 하기"는 그대로 두고, 온라인 결과는 "대기실로" 하나만 둔다. 헤더의 "…" 버튼은 온라인에서 바로 나가지 않고 나가기 확인을 띄운다.

같은 워크트리에서 VoiceOver 워커가 `AppleScreen`을 고치고 있으므로 이 리팩터는 그 작업이 들어온 뒤에 한다.

### 3.4 방·대기실·로비·초대

로비·방 만들기·대기실·초대 팝업은 게임별 분기가 맵·사로·맞고·섯다에만 있어 사과 게임은 기본 모양(판돈 칩, 인원 2–4, 맵·사로 없음)으로 그대로 그려진다. 바꿀 곳은 3.2의 판돈·인원·컴퓨터 버튼·메뉴 카드·서비스 인자다. 방장의 시작은 `RoomStartResponse.match`로 오고 손님은 지금처럼 `followRoomMatch`로 따라 열며, 판이 끝나면 `rooms_match_ended`가 방을 대기로 되돌린다.

### 3.5 시계

`AppleOnlineMatch`는 뱀주사위처럼 `MatchClockSession`을 하나 들고 `start()`에서 `clockSession.start()`, 화면이 보이면 `setOnScreen(true)`를 부른다. 이것으로 접속 소식(15초 heartbeat), 첫 응답의 서버 시각 동기화, 복귀 뒤 새 시계가 오기 전의 입력 잠금(`acceptsInput`), 끝 시각(`clock.deadline`) + 2초의 `match_tick`을 그대로 얻는다. 턴 주인이 없으므로 `onSubstitute`·`substitutesFor`·`noteTurn`은 쓰지 않는다.

- 카운트다운: `serverInstant(for: startsAt)`까지 남은 시간. nil이면 "연결 중"이다.
- 남은 시간: `serverInstant(for: endsAt) - .now`를 0 아래로 내리지 않는다.
- 입력 가능: `stage == .playing`(시작 시각이 지났고 끝 시각 전), `clockSession.acceptsInput`, 내가 신고·나가기 전, `status == playing`.
- 끝: 행 방송(`log.apple.ending`)이나 시계 갱신(`status` 변화 → `onRowFinished`·`onEnd`)을 받으면 `apple_state`를 다시 읽어 순위를 얻고, `onFinished`로 지갑의 정산 결과를 읽는다.

### 3.6 먼저 지우고 되돌리는 흐름

1. 손을 떼면 `play(rect)`가 입력 가능과 `AppleGame.canApply`를 확인하고, 내 판에 `AppleGame.apply`를 적용한 뒤 사각형을 큐에 넣는다(햅틱·`+n` 표시는 지금과 같다).
2. 보내는 작업 하나가 큐의 맨 앞을 `apple_clear`로 보내고, 응답을 받으면 큐에서 빼며 응답의 `scores`·`done`·`left`·`status`를 반영한다. 네트워크 오류는 같은 사각형을 짧게 기다려 다시 보내고(이미 처리됐으면 서버가 `applied: false`로 돌려줘 안전하다), 끝 시각 + 1초가 지나면 큐를 비운다.
3. 큐가 비면 마지막 응답의 `board`와 내 판이 다를 때 내 판을 서버 판으로 바꾼다. 이때 사라졌던 사과가 다시 나타나고 점수가 내려갈 수 있다.
4. 큐가 비고 동기화한 판에 `AppleGame.hasMove`가 거짓이면 `apple_done`을 한 번 보내고 "기다리는 중"으로 간다.
5. 내 점수는 내 판의 점수(먼저 지운 값)를 보이고, 상대 점수는 행 방송의 `log.apple.scores`(`event_count`가 늘 때 `AppleWire`로 디코딩)와 응답의 `scores` 중 새 것을 보인다. 결과의 점수는 서버 스냅샷만 쓴다.

### 3.7 다시 들어오기

대기실의 "판으로"나 방장 시작 뒤의 따라 열기가 `openSupabaseMatch`로 같은 판을 다시 연다. `AppleOnlineMatch.start()`는 큐가 빈 상태로 `apple_state`를 읽어 내 판·점수·신고·나감·시각을 그대로 쓰고, 끝 시각이 지났으면 서버가 끝내기를 기다려 결과를 보인다. 앱이 꺼졌다 켜진 경우도 방이 `playing`이고 `current_match`가 있으므로 같은 경로다.

### 3.8 반응·안전 메뉴·돈·전적·미션

- 이모지 반응: 사람 상대가 있으면 `ReactionBoard`를 들고 보낼 때 `revision`을 싣는다. 턴이 없으므로 `noteTurn`을 부르지 않아 배지는 다음 이모지까지 남는다.
- 안전 메뉴: 상대 점수 캡슐에 지금의 `.safetyMenu(participant, online: true)`를 단다. 참가자 id는 `MatchRow.seats(localUid:)`의 uid다.
- 돈: 결과의 내 손익은 `wallet.money(for:)`, 다른 사람의 금액은 `GroupResultPresentation.standings`가 판돈과 순위로 계산한다. 2좌석 동점은 `refunded`라 0원이다.
- 전적: 서버가 끝난 판을 센다. 앱은 끝날 때 `records.reload()`만 부른다.
- 미션: 끝난 판(`status`가 `finished`)에서 `MissionJudge.apple(bestClear:scores:seat:rivals:)`에 내가 센 `bestClear`, 스냅샷의 `scores`·`seat`, 상대 좌석 수만큼의 `.person`을 넣고, 판정 결과(`apple.easy`·`apple.medium`·`apple.hard`)를 빼지 않고 그대로 `.match(matchID)` 근거로 청구한다(1절 14번, 1.2). 무효(`ending`이 `void`)인 판은 청구하지 않는다.

## 4. 테스트

### 4.1 Swift와 SQL 엔진 벡터

`Packages/GameCore/Tests/GameCoreTests/AppleVectorTests.swift`가 `Tools/SQLTests/apple_vectors.json`을 만들고 비교한다(`APPLE_WRITE_VECTORS=1`이면 다시 쓴다, `SnakesVectorTests`와 같은 방식). 판마다 크기, 시작 칸(`AppleGame.initial(seed:)`), 걸음 목록(`minColumn`·`minRow`·`maxColumn`·`maxRow`, `applied`, `removed`, 걸음 뒤 칸, 점수)을 담는다. 걸음에는 `validMoves`에서 SplitMix로 선택한 수, 꼭 맞지 않는 큰 사각형이지만 합이 10인 수, 이미 지운 사각형(합 0), 합이 10이 아닌 사각형, 판 밖, min > max, 빈 칸 줄을 지나는 사각형, 판을 거의 다 지우는 긴 수열을 넣고, 9×14 판 여럿과 작은 판(예: 3×2) 하나를 둔다.

### 4.2 SQL 테스트(`Tools/SQLTests/run.sh`)

- `test_apple_engine.py`: 벡터의 모든 걸음을 `apple_apply`로 재생해 칸·지운 수·거절이 같은지, `apple_cells`가 126개이고 값이 1–9인지, 테스트 설정으로 판이 정해지는지 본다.
- `test_apple_rooms.py`: 사과 방 만들기·앉기(규칙 버전 없음 → `rules version mismatch`), 인원 2–4, 판돈 목록, `add_room_bot` 거절, `my_invites`의 0–3인자 호출에 사과 초대가 없고 `p_apple => true`에만 있는지, 시작 뒤 판 행 모양(`log.apple`, 시계, 2좌석 좌석 번호, `apple_boards` 행 수·같은 판), 판돈 묶임, 돈이 모자란 사람이 있으면 아무것도 묶이지 않는지 본다.
- `test_apple_online.py`: 지우기 성립·거절(합, 판 밖, min > max, null 인자, 시작 전, 끝 + 1초 뒤, 신고 뒤, 나간 뒤, 끝난 판, 남의 판), 같은 사각형 재전송, 두 좌석의 동시 지우기(두 psql 프로세스를 함께 띄워 점수 합과 `event_count`가 맞는지), 모두 신고하면 `done` 끝, 끝 시각 뒤 `match_tick`과 `clock_sweep`의 `time` 끝, 시작 전 나가기 무효, 시작 뒤 2좌석 `away`, 3–4좌석 forfeit·`last`·남은 사람 모두 신고했을 때의 `done`, 앱의 직접 쓰기 막힘(`server owned match`), `apple_boards` 직접 조회 막힘, 스냅샷 모양을 본다. 시각은 `log.apple.startsAt·endsAt`과 `clock.deadline`을 서버 권한으로 앞당겨 만든다(뱀주사위 테스트가 마감을 고치는 방식).
- `test_apple_settle.py`: 2좌석 승·동점 환불, 3–4좌석 공동 1등 나누기·나간 사람 판돈 포함·모두 동점 환불, 무효 환불, `match_money`(도중에 빠진 사람 포함), 전적(`account_game_record`), 사과 판을 근거로 한 `claim_mission`(`20261122`가 들어온 뒤).
- 기존 테스트 전체가 그대로 통과해야 한다(다시 정의한 함수가 다른 게임 분기를 지우지 않았는지 본다).

### 4.3 Swift 단위 테스트

- `AppleBackendTests`: 스냅샷·`AppleWire` 디코딩(크기·칸 값·점수가 틀리면 실패), 서버 오류 메시지 매핑.
- `AppleOnlineMatchTests`(`InMemoryAppleServer`·`InMemoryTurnTransport`): 먼저 지운 뒤 확인, 큐 순서, 거절 뒤에도 큐를 보내고 빌 때 서버 판으로 바뀜, 네트워크 실패 뒤 재전송, 끝 시각에 입력이 막히고 여유 1초 안의 큐는 처리됨, 막히면 큐를 비운 뒤 한 번만 신고, 상대 점수가 행 방송으로 바뀜, 다시 들어오면 서버 판·점수로 시작, 시작 전 나가기 무효·시작 뒤 나가기, 두 좌석의 동시 지우기, 결과의 돈.
- `AppleHubTests`·`RoomStoreTests`·`StakeRulesTests`: 사과 게임이 온라인 목록·판돈·인원·규칙 버전·초대 인자에 들어간 기대로 고친다.

### 4.4 UI 테스트

`AppleOnlineUITests`가 `-fakeAppleOnline`으로 카운트다운 → 지우기 → 상대 점수 변화 → 끝 → 결과의 순위·돈 → 대기실로를 본다. 대기실 UI 테스트에는 사과 방의 컴퓨터 버튼이 없고 방 만들기에 맵·사로가 없는 경우를 추가한다. 큰 글자(AX5)와 움직임 줄이기는 기존 `AppleUITests` 방식을 따른다.

### 4.5 운영 확인

`Tools/SQLTests/prodcheck/make_apple_check.py`가 벡터의 첫 9×14 판으로 `apple_online.sql`을 만든다. 운영 DB에서 계정 셋(새 앱 둘, 예전 앱 하나)으로 2좌석 사과 방을 열어 정해 둔 판으로 몇 번 지우고, 예전 앱이 막히는지, 직접 쓰기가 막히는지, 나가기 뒤 정산이 합 0인지 본 뒤 맨 끝 예외로 모두 되돌린다(`snakes_online.sql`과 같은 방식).

## 5. 화면 상태 목록(Codex 디자인 일)

1. 메뉴의 "온라인 대전" 카드(혼자 하기·컴퓨터 대전 아래).
2. 로비 방 카드, 방 만들기 시트(판돈·인원·비밀번호만), 대기실 좌석 상자(컴퓨터 버튼 없음), 초대 팝업: 기존 모양에 사과 색만 쓴다.
3. 시작 전 카운트다운(5초): 판을 가린 채 숫자로 세고 상대 이름이 보인다.
4. 연결 중(입력 잠김): 시각 동기화 전이나 앱 복귀 직후.
5. 진행 중 2·3·4인: 상대 캡슐에 닉네임(또는 아바타)과 점수, 이모지 반응 버튼과 배지 위치, 캡슐의 안전 메뉴.
6. 서버 확인을 기다리는 지우기가 있을 때 표시가 필요한지(디자인이 정한다).
7. 내 판이 막혀 기다리는 중: 판은 그대로 두고 남은 시간과 상대 점수가 계속 움직인다.
8. 상대가 나감: 3–4인은 그 캡슐이 "나감"으로 바뀌고, 2인은 곧바로 결과(이김)로 간다.
9. 나가기 확인: 시작 전은 "판이 무효가 되고 모두 돌려받는다", 시작 뒤는 "판돈을 잃는다".
10. 결과: 끝난 이유(시간 끝·모두 막힘·상대가 모두 나감), 순위·점수·돈, 정산 대기, 동점 환불, 내가 나간 판(판돈 잃음), 무효(환불), "대기실로" 버튼.
11. 위 상태의 VoiceOver 문구와 큰 글자 배치(VoiceOver 워커의 결과를 따른다).

## 6. 작업 나누기

### 6.1 먼저 고정하는 경계

서버 워커와 앱 워커는 이 문서의 아래 네 가지를 바꾸지 않고 동시에 일한다. 바꿔야 하면 코디네이터를 거쳐 둘 다 고친다.

1. `log.apple` 모양(2.2)과 `matches.clock` 모양(2.2).
2. 스냅샷 JSON(2.4)과 `ending` 값(`time`·`done`·`away`·`last`·`void`).
3. RPC: `apple_state(p_match)`, `apple_clear(p_match, p_min_column, p_min_row, p_max_column, p_max_row)`, `apple_done(p_match)`, 그리고 오류 문자열 `not signed in`·`not a participant`. 그 밖의 거절은 `applied: false`다.
4. 기존 RPC의 바뀐 인자: `my_invites(..., p_apple)`, 방 RPC의 `p_rules_versions`에 `"apple": 1`.

### 6.2 서버 워커

| 작업 | 파일 | 완료 조건 |
|---|---|---|
| S1 벡터 | `Packages/GameCore/Tests/GameCoreTests/AppleVectorTests.swift`, `Tools/SQLTests/apple_vectors.json` | `swift test --filter AppleVectorTests` 통과, 다시 써도 파일이 같다 |
| S2 엔진 | `supabase/migrations/20261123_apple_engine.sql`, `Tools/SQLTests/test_apple_engine.py` | `run.sh test_apple_engine.py` 통과 |
| S3 방·시작 | `20261124_apple_online.sql` 1부, `test_apple_rooms.py` | 4.2의 방 항목 통과 |
| S4 지우기·끝·나가기·정산 | `20261124_apple_online.sql` 2–3부, `test_apple_online.py`, `test_apple_settle.py` | 4.2 항목과 기존 SQL 테스트 전체 통과 |
| S5 초대 푸시 이름 | `supabase/functions/notify-turn/notification.ts`(`gameNames`에 `apple: "사과 게임"`), `notify_test.ts` | `deno test` 통과 |
| S6 운영 확인 | `Tools/SQLTests/prodcheck/make_apple_check.py`, `apple_online.sql` | 로컬 DB에서 기대 RESULT가 나온다 |

### 6.3 앱 워커

| 작업 | 파일 | 완료 조건 | 먼저 필요한 것 |
|---|---|---|---|
| A1 경계 타입 | `App/Online/AppleBackend.swift`, `AppleGame.swift` 주석, `AppleBackendTests` | 디코딩·매핑 테스트 통과 | 없음 |
| A2 온라인 판 | `App/Games/Apple/AppleOnlineMatch.swift`, `MatchClockSession.serverInstant`, `AppleOnlineMatchTests` | 4.3 항목 통과 | A1 |
| A3 연결 | `GameCatalog`, `StakeRules`, `Room`, `SeatCard`, `AppleMenu`, `SupabaseService`, `AppContainer`, `YachtDiceApp`, 기존 테스트 고침 | 단위 테스트 전체 통과, 시뮬레이터에서 사과 로비·방이 열린다 | A2, 미션 워커의 `Mission.all` 변경 |
| A4 화면 | `AppleScreen`, `AppleLocalMatch`(프로토콜 따르기) | 로컬 `AppleUITests` 그대로 통과, 온라인 상태가 5절 시안대로 그려진다 | VoiceOver 워커의 `AppleScreen` 변경, Codex 시안 |
| A5 가짜 판과 UI 테스트 | `App/Online/FakeAppleOnline.swift`, `AppleOnlineUITests`, 대기실 UI 테스트 | 4.4 통과 | A4 |
| A6 미션 | `AppleOnlineMatch.bestClear`, `launchAppleOnline`의 미션 청구 | 온라인 판에서 판정 결과대로 청구되고, 단독 1등이면 어려움도 청구된다(1.2) | 미션 워커의 커밋(`MissionJudge.apple`) |

### 6.4 디자인

5절 목록을 지시문 문서로 만들어 Codex 터미널에 넘긴다(사용자 메모리의 디자인 작업 규칙). 시안은 글자를 최소로 하고, 지금 햇살 과수원 화면의 판·헤더·하단 배치를 그대로 둔 채 상태만 추가한다.

### 6.5 겹치는 파일

같은 워크트리에서 다른 워커가 `AppleScreen.swift`(VoiceOver), `Mission.swift`·`MissionStore.swift`·`MissionsScreen`·`AppleMenu.swift`(미션), `AppContainer.swift`(컴퓨터 보상)를 고친다. 서버 작업 S1–S6은 이 파일들과 겹치지 않아 바로 시작할 수 있고, 앱 작업은 A1–A2를 먼저 하고 A3–A6은 그 작업들이 커밋된 뒤에 한다.

## 7. 운영 반영 순서, 위험, 사용자가 정할 것

### 7.1 반영 순서

1. DB: `20261121`·`20261122`를 먼저(또는 함께), 그다음 `20261123`·`20261124`를 올린다. 마이그레이션은 파일 이름 순서로 올리는 것이 지금 방식이다.
2. 운영 확인: `apple_online.sql`과 기존 `snakes_online.sql`·`funds_rules.sql`·`missions.sql`을 다시 돌려 다른 게임이 그대로인지 본다.
3. Edge Function `notify-turn` 배포(초대 푸시의 게임 이름).
4. 앱(TestFlight). 새 앱이 `my_invites`에 `p_apple`을 보내므로 DB가 먼저가 아니면 새 앱의 초대 목록 전체가 실패하고, 사과 방 만들기는 `invalid game`으로 실패한다. 예전 앱은 새 DB에서 그대로 돈다(2.8).

### 7.2 가장 큰 위험 셋

1. 지울 때마다 판 행을 쓰고 방송한다. 네 명이 1초에 한 번씩 지우면 한 판에서 초당 네 번 행이 바뀌고 그때마다 네 기기로 방송이 가며, 같은 행을 잠그므로 지우기가 한 줄로 선다. Supabase Realtime의 초당 메시지 한도(요금제마다 다르다, 숫자는 확인하지 않았다)와 끝 직전의 응답 지연이 겹치면 마지막 지우기가 여유 1초를 넘겨 거절될 수 있다. 판 기록을 작게 둔 것(1.1)이 크기는 줄이지만 횟수는 줄이지 못하므로, 운영 확인 때 네 명 판의 지연을 재고 필요하면 점수 방송을 묶어 보내는 방식을 따로 설계한다.
2. 공용 함수 열한 개를 다시 정의한다(`start_room`, `leave_match`, `clock_tick_as`, `matches_stake_settle`, `match_money`, `create_room`, `room_take_seat`, `my_invites`, `add_room_bot`, `matches_stake_hold`, `matches_stake_check`). 기준 정의를 잘못 잡거나 커밋 전의 `20261121`·`20261122`가 바뀌어 같은 함수를 고치면 다른 게임의 분기가 사라진다. 기존 SQL 테스트 전체와 다른 게임의 운영 확인을 반영 전후에 돌리는 것으로 막는다.
3. 먼저 지우기와 서버 판이 어긋나면 사용자가 본 사과가 다시 나타나거나 점수가 내려간다. 끝 직전에 보낸 지우기가 여유 1초를 넘기거나 큐를 보내는 중 연결이 끊기면 결과 점수가 화면에서 본 점수보다 낮다. 결과는 서버 점수만 보이고, 서버 확인을 기다리는 동안의 표시(5절 6번)로 어긋남을 줄인다.

그 밖의 위험: `AppleScreen`을 VoiceOver 워커와 동시에 고치면 충돌한다(6.5). 손님 앱이 준비 시간 5초 안에 판을 열지 못하면 늦게 시작한 만큼 손해다. 앱을 뒤로 보내면 `acceptsInput`이 거짓이 되어 돌아올 때까지 지우지 못한다(판에서 빠지지는 않는다).

### 7.3 정한 값(1.2)

처음에는 사용자가 정할 것으로 적었고, 코디네이터가 모두 이 문서의 값으로 정했다.

1. 준비 시간은 5초다(손님이 판을 여는 데 2–3초가 든다).
2. 늦은 지우기 여유는 1초다.
3. 카운트다운 동안 판을 가린다.
4. 온라인 결과 화면은 "대기실로" 하나만 둔다(다시 하기는 방장이 대기실에서 다시 시작한다).
5. 이모지 배지는 다음 이모지까지 남긴다.
6. 기기 안 사과 게임과 온라인은 한 빌드로 낸다.
7. 7.4의 컴퓨터 좌석 제안은 하지 않는다.

### 7.4 제안(범위 밖, 하지 않기로 했다)

- 방장 혼자 + 컴퓨터: 지금 `start_room`은 사람이 방장 하나이고 나머지가 컴퓨터이면 판 행을 만들지 않고 `kind: bot`을 돌려 방장 기기에서 판을 연다. 사과 방에서 `add_room_bot`을 허용하고 `apple_start_room`이 사람 둘 이상과 컴퓨터가 섞인 방만 거절하면, 방장 기기가 `AppleLocalMatch(computers:)`로 판돈 없는 판을 연다(뱀주사위 방의 컴퓨터 판과 같다). 비용은 서버 몇 줄, `startRoomBotGame`·`startRoomGroupBotGame`의 사과 분기, 섞인 방에서 시작 버튼을 막는 대기실 규칙이고, 메뉴에 이미 컴퓨터 대전이 있어 얻는 것은 작다.
- 반응 배지를 시간으로 지우려면 `ReactionBoard`에 시간 기준 지우기를 추가해야 한다(다른 게임에 영향이 없게 사과 판만 켠다).
