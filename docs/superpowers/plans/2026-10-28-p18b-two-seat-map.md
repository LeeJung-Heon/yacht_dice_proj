# P18b 준비 — 2좌석 가정 지도 (2026-10-28 조사, 기준 p18a-lobby 8f82fea)

마이그레이션 약칭: stub=Tools/SQLTests/stub.sql(운영 기본 표·RLS 거울), bt=20260909_broadcast_throws, dt=20260909_device_tokens, gm=20260910_games, rc=20260910_records_continuity, lb=20261022_live_broadcast, rps=20261028_rps_opening, clk=20261029_match_clock, acc=20261030_accounts, ps=20261031_profile_safety, wal=20261101_wallet, rm=20261102_rooms.

## 서버
- matches 열: host/guest uid·name·player만 있다(stub:30-43, gm:4-6). winner_seat in (0,1)(gm:11), turn_seat in (0,1)(clk:6-7). stake는 판당 하나(wal:194)라 그대로 쓴다.
- RLS: matches insert/select/update/delete가 auth.uid() in (host, guest)(stub:46-54), Realtime match:<id> 정책도 host/guest(bt:28-36, lb:4-11).
- 트리거: matches_guard_seats(acc:274-310), matches_turn_webhook(dt:19-47, guest 들어옴), matches_guard_players(rc:16-35), matches_guard_opening(rps:17-34, INSERT 때 {"round":1,"thrown":[false,false]} 고정), matches_tick_turn(clk:222-263, mover를 host→0 guest→1로), matches_guard_active(acc:312-324), matches_account_seat(ps:351-363), matches_stake_hold(wal:248-260, 방장 seat 0만), matches_stake_settle(wal:536-559).
- 시계: clock_step 기본 배열이 모두 2칸(clk:28), present 좌석 0/1 검사(clk:41), for s in 0..1 반복(clk:85,105,112,120), 끝 규칙이 모두 "상대 승리로 판 끝"(clk:79,133-136,150). actors는 목록이라 여러 명 가능(clk:96-103). clock_seen 2칸(clk:165-170), clock_settle 무승부는 totals 2개일 때만(clk:194-199), clock_store winner_seat 하나(clk:202-219). opening_clock generate_series(0,1)(clk:278).
- 가위바위보: rps_throw_as는 손 2개일 때만 판정·2손 공식(clk:296-320), match_rps.seat in (0,1)(rps:8). rps_choose_as는 선/후만, 방향 필드 없음(clk:341-358), clock_tick_as 자동 선택은 "먼저"(clk:461). 공개 RPC(match_tick clk:489, match_presence 504-506, rps_throw 529, rps_choose 549)가 host/guest로 좌석을 찾는다. clock_sweep for s in 0..1(clk:569).
- 로그 쓰기: 서버가 차례 주인을 검사하지 않는다(앱이 PostgREST UPDATE, .lt("event_count")만, App/Online/SupabaseTurnTransport.swift:362-366). 3인 이상이면 아무나 아무 좌석을 쓸 수 있고 컴퓨터 수를 누가 쓸지 정해야 한다.
- 돈: stake_holds.seat·match_reports.seat in (0,1)(wal:199,417-424). settle_pay(wal:439-460)는 진 쪽을 1-winner로 보고 판돈 한쪽이 없으면 모두 돌려준다(컴퓨터는 판돈이 없으므로 컴퓨터 1등이면 전부 환불되는 함정). settlement_evaluate는 보고 2개(wal:484). matches_stake_settle은 timeout/away에 바로 정산(wal:546-548) — N인에서 한 명 빠짐은 끝이 아니다. report_match_result(wal:566)·match_money(wal:583)는 host/guest로 좌석.
- 방: start_room 손님 하나·seat 1 판돈·2칸 opening·actors [0,1](rm:349-394), 컴퓨터가 있으면 방 전체가 로컬 컴퓨터 판(rm:362-366). create_room capacity=2만(rm:121).
- 전적: records 뷰(gm:123-133, 빌드 18이 읽는다), account_records(acc:191-205), account_game_record(rm:56-63) 모두 host/guest.
- 계정: complete_account_transfer(acc:255-256), prepare_account_deletion(wal:607-618, 상대가 이김).
- notify-turn: 레코드 형식 host/guest(notification.ts:1-10), turn_seat 0→host 1→guest(35), 좌석 2–3은 알림 없음.

## 앱
- 2좌석 전용: MatchRow seats()·record() playerCount==2(MatchRow.swift:8-25,130-142), MatchClock 디코더가 2칸 아니면 던진다(MatchClock.swift:48-51, 빌드 18도 같다), OpeningStatus 2칸(19,55,74-109), OpeningSession 전부 2인(App/Game/Opening/OpeningSession.swift:30-258), Opening {firstSeat, seed}에 방향 없음(GameCore Opening.swift:2-13, YachtCore MatchLog.swift:8-12), GameSession ReactionBoard 원격 하나·opponentPresent·winnerSeat·.bot 좌석이 모든 기기에서 돈다(GameSession.swift:107-113,136-140,303-308,459,597-598), SupabaseService 첫 요트 로그 playerCount 2(275), ServerEnd winnerSeat 하나(MatchClock.swift:82-85), GameOverBar 서버 끝이면 승자 다음은 좌석 순(GameOverBar.swift:18-20), LocalOutcome.win(seat)(Wallet.swift:55-59).
- 이미 N인: YachtCore maxPlayers=4(YachtCore.swift:11), YachtBot, PlayerStrip·ScoreboardView, MatchClockSession 좌석별 읽기, RoomState.canStart, RoomScreen.
- YachtCore 빈틈: 차례가 (current+1)%n만(GameState.swift:64, 방향·빠진 좌석 건너뛰기 없음), gameEnded가 모든 점수판 완성 필요(GameState.swift:143) — 빠진 사람이 있으면 영영 안 끝난다.

## 위험
- 빌드 18 디코더가 2칸이 아니면 거절하므로 2좌석 행(join_match, 18a start_room)은 지금 JSON 모양을 그대로 내고, N좌석 행은 빌드 18 질의(fetchFinished는 한 행만 깨져도 목록 전체 실패)에 보이지 않게 한다.
- join_match 서명과 records 뷰 열은 바꾸지 않는다.
- 컴퓨터 수는 한 기기만 쓴다(지금 .lt(event_count)는 진 쪽을 조용히 버린다).
- N인의 빠짐은 status finished가 아니어야 한다(정산·방 되돌리기가 바로 돈다).
- 컴퓨터는 stake_holds가 없으므로 순위는 사람만 센다.

## 결론
- 새 좌석 표 `match_seats(match_id, seat 0–3, uid | bot_level, dropped)`와 좌석 수 필드를 두는 쪽이 host/guest 열을 늘리는 것보다 낫다(조사자 권고 b). 2좌석 행은 host/guest를 그대로 채워 예전 앱·뷰를 지킨다.
