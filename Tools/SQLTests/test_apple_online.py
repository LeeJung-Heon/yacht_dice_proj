"""서버가 판정하는 사과 판: 사람은 apple_clear·apple_done만 보내고, 서버는 그 좌석의 서버 판에서 합이 10인지 다시 보고 점수를 올린다.
받아들인 지우기 하나에 판 행을 한 번만 쓰고 거절은 쓰지 않으며, 끝 시각 + 1초 뒤의 요청·match_tick·clock_sweep이 time으로,
모두의 신고가 done으로 끝낸다. 시작 전 나가기는 무효, 시작 뒤 2좌석은 away, N좌석은 그 사람만 판돈을 잃는다."""

import json
import os
import subprocess

import harness
import test_apple_rooms as rooms
from harness import ENV, PSQL, account_user, as_user, claims, err, row, run_tests, sql

with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "apple_vectors.json")) as f:
    V = json.load(f)
BOARD = V["boards"][0]
FIXED = BOARD["cells"]
STEPS = [st for st in BOARD["steps"] if st["applied"]]
MOVES = [(st["minColumn"], st["minRow"], st["maxColumn"], st["maxRow"]) for st in STEPS]
MAN = 10000
KEYS = {
    "seat",
    "revision",
    "status",
    "board",
    "scores",
    "done",
    "left",
    "startsAt",
    "endsAt",
    "ending",
    "ranks",
}


def server(q):
    sql("select set_config('yacht.clock', 'on', false);\n" + q)


def match(mid):
    return row("matches", f"id = '{mid}'")


def apple(mid):
    return match(mid)["log"]["apple"]


def times(mid, starts, ends=None):
    """시작·끝 시각을 지금에서 starts·ends초 떨어진 때로 옮기고 시계의 마감도 끝 시각으로 맞춘다(서버 권한)."""
    ends = starts + 90 if ends is None else ends
    server(f"""update public.matches m
                  set log = jsonb_set(jsonb_set(m.log, '{{apple,startsAt}}', to_jsonb(now() + interval '{starts} seconds')),
                                      '{{apple,endsAt}}', to_jsonb(now() + interval '{ends} seconds')),
                      clock = m.clock || jsonb_build_object('deadline', now() + interval '{ends} seconds')
                where id = '{mid}';""")


def started(n=2, stake=MAN, cells=FIXED, begun=True):
    """사람 n명이 앉은 사과 방을 고정 판으로 시작한다. begun이면 시작 시각을 1초 전으로 옮겨 바로 지울 수 있다."""
    rid, users = rooms.room_with(stake=stake, capacity=n)
    m = rooms.start(users[0], rid, cells)["match"]
    if begun:
        times(m["id"], -1)
    return m["id"], users, rid


def call(uid, q):
    r = as_user(uid, q, ok=False)
    if r.returncode:
        return r.stderr.strip().splitlines()[0]
    return json.loads(r.stdout.strip().splitlines()[-1])


def clear(uid, mid, rect):
    args = ", ".join("null" if v is None else str(v) for v in rect)
    return call(uid, f"select public.apple_clear('{mid}', {args})::text;")


def done(uid, mid):
    return call(uid, f"select public.apple_done('{mid}')::text;")


def snapshot(uid, mid):
    return call(uid, f"select public.apple_state('{mid}')::text;")


def leave(uid, mid):
    return err(uid, f"select public.leave_match('{mid}');")


def sent(mid):
    """판 행 방송 수(판 행을 쓴 횟수)."""
    return int(sql(f"select count(*) from realtime.sent where topic = 'match:{mid}'"))


def board(mid, seat):
    return json.loads(
        sql(f"select cells::text from public.apple_boards where match_id = '{mid}' and seat = {seat}")
    )


def settlement(mid):
    return sql(f"select state from public.match_settlements where match_id = '{mid}'")


def entries(mid):
    out = sql(
        f"select uid, amount from public.wallet_entries where match_id = '{mid}' order by amount desc, uid"
    ).splitlines()
    return [(u, int(a)) for u, a in (x.split("|") for x in out)]


def spawn(uid, q):
    prefix = (
        f"select set_config('request.jwt.claims', '{claims(uid, False)}', false);\nset role authenticated;\n"
    )
    p = subprocess.Popen(
        [*PSQL, "-d", harness.DB],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=ENV,
    )
    p.stdin.write((prefix + q).encode())
    p.stdin.close()
    return p


def finish(p):
    out = p.stdout.read().decode()
    error = p.stderr.read().decode()
    assert p.wait() == 0, error
    return out


def test_스냅샷_모양과_받아들인_지우기는_판_행을_한_번_쓴다():
    mid, (host, guest), _ = started()
    snap = snapshot(guest, mid)
    a = apple(mid)
    assert set(snap) == KEYS
    assert snap["seat"] == 1 and snap["revision"] == 0 and snap["status"] == "playing"
    assert snap["board"] == {"columns": 9, "rows": 14, "cells": FIXED, "score": 0}
    assert snap["scores"] == [0, 0] and snap["done"] == [False, False] and snap["left"] == [False, False]
    assert snap["startsAt"] == a["startsAt"] and snap["endsAt"] == a["endsAt"]
    assert snap["ending"] is None and snap["ranks"] is None
    before = sent(mid)
    got = clear(host, mid, MOVES[0])
    assert set(got) == KEYS | {"applied"} and got["applied"] is True, got
    assert got["seat"] == 0 and got["revision"] == 1
    assert got["board"] == {
        "columns": 9,
        "rows": 14,
        "cells": STEPS[0]["cells"],
        "score": STEPS[0]["removed"],
    }
    assert got["scores"] == [STEPS[0]["removed"], 0]
    assert sent(mid) == before + 1
    m = match(mid)
    assert (
        m["event_count"] == 1
        and m["totals"] == [STEPS[0]["removed"], 0]
        and m["log"]["apple"]["scores"] == got["scores"]
    )
    assert m["clock"]["deadline"] == a["endsAt"] and m["turn_seat"] is None
    # 다른 좌석의 판은 그대로이고 다른 좌석에는 점수만 보인다.
    assert board(mid, 1) == FIXED and board(mid, 0) == STEPS[0]["cells"]
    other = snapshot(guest, mid)
    assert (
        other["board"]["cells"] == FIXED and other["board"]["score"] == 0 and other["scores"] == got["scores"]
    )
    # 이어서 지우면 점수가 쌓인다.
    total = STEPS[0]["removed"]
    for i in range(1, 6):
        got = clear(host, mid, MOVES[i])
        total += STEPS[i]["removed"]
        assert (
            got["applied"] and got["board"]["cells"] == STEPS[i]["cells"] and got["board"]["score"] == total
        )
    assert sent(mid) == before + 6 and match(mid)["event_count"] == 6


def test_거절된_지우기는_아무것도_쓰지_않는다():
    mid, (host, _), _ = started(begun=False)
    before = sent(mid)
    # 시작 시각 전.
    got = clear(host, mid, MOVES[0])
    assert got["applied"] is False and got["board"]["cells"] == FIXED and got["revision"] == 0
    assert done(host, mid)["applied"] is False
    assert sent(mid) == before and match(mid)["event_count"] == 0
    times(mid, -1)
    first = clear(host, mid, MOVES[0])
    assert first["applied"]
    after = sent(mid)
    c0, r0, c1, r1 = MOVES[0]
    rejected = [
        MOVES[0],  # 이미 지운 사각형(합 0)
        (0, 0, 8, 13),  # 판 전체(합이 10보다 크다)
        (c0, r0, 9, r1),  # 판 밖
        (-1, r0, c1, r1),
        (c0, r0, c1, 14),
        (c1 + 1, r0, c0, r1) if c0 == c1 else (c1, r0, c0, r1),  # min > max
        (c0, r1 + 1, c1, r0),
        (None, r0, c1, r1),
        (c0, None, c1, r1),
        (c0, r0, None, r1),
        (c0, r0, c1, None),
    ]
    for rect in rejected:
        got = clear(host, mid, rect)
        assert (
            got["applied"] is False and got["board"]["cells"] == STEPS[0]["cells"] and got["revision"] == 1
        ), rect
    assert sent(mid) == after and match(mid)["event_count"] == 1
    # 판에 없는 사람·없는 판·남의 판·다른 게임의 판.
    stranger = account_user("구경꾼")
    assert clear(stranger, mid, MOVES[1]) == "ERROR:  not a participant"
    assert done(stranger, mid) == "ERROR:  not a participant"
    assert snapshot(stranger, mid) == "ERROR:  not a participant"
    assert clear(host, "00000000-0000-0000-0000-000000000000", MOVES[1]) == "ERROR:  not a participant"
    other, (other_host, _), _ = started()
    assert clear(host, other, MOVES[1]) == "ERROR:  not a participant"
    assert board(other, 0) == FIXED
    r = sql(
        f"""select set_config('request.jwt.claims', '{{"role":"authenticated"}}', false);
                set role authenticated; select public.apple_clear('{mid}', 0, 0, 0, 0);""",
        ok=False,
    )
    assert "not signed in" in r.stderr
    assert match(mid)["event_count"] == 1 and other_host


def test_같은_사각형을_다시_보내면_두_번째는_거절된다():
    mid, (host, _), _ = started()
    assert clear(host, mid, MOVES[0])["applied"] is True
    again = clear(host, mid, MOVES[0])
    assert again["applied"] is False and again["board"]["score"] == STEPS[0]["removed"]
    # 같은 좌석이 같은 사각형을 두 연결로 동시에 보내도 한 번만 받는다.
    for _ in range(5):
        mid, (host, _), _ = started()
        procs = [
            spawn(host, f"select public.apple_clear('{mid}', {', '.join(map(str, MOVES[0]))}) ->> 'applied';")
            for _ in range(2)
        ]
        results = sorted(finish(p).strip().splitlines()[-1] for p in procs)
        assert results == ["false", "true"], results
        assert apple(mid)["scores"] == [STEPS[0]["removed"], 0] and match(mid)["event_count"] == 1


def test_두_좌석의_동시_지우기는_한_줄로_서고_점수와_판이_맞는다():
    k = 12
    want = sum(st["removed"] for st in STEPS[:k])
    for n in (2, 4, 2, 4, 2):
        mid, users, _ = started(n)
        before = sent(mid)
        q = "".join(
            f"select public.apple_clear('{mid}', {', '.join(map(str, rect))}) ->> 'applied';\n"
            for rect in MOVES[:k]
        )
        procs = [spawn(u, q) for u in users]
        for p in procs:
            assert finish(p).strip().splitlines()[-k:] == ["true"] * k
        m = match(mid)
        assert m["log"]["apple"]["scores"] == [want] * n and m["totals"] == [want] * n
        assert m["event_count"] == n * k and sent(mid) == before + n * k
        assert all(board(mid, s) == STEPS[k - 1]["cells"] for s in range(n))


def test_끝_시각_1초_안의_지우기는_받고_그_뒤의_요청은_time으로_끝낸다():
    mid, (host, guest), rid = started()
    clear(guest, mid, MOVES[0])
    for i in range(2):
        times(mid, -90, -0.3)
        got = clear(host, mid, MOVES[i])
        assert got["applied"] is True and got["status"] == "playing", i
    times(mid, -91, -1.2)
    before = sent(mid)
    got = clear(host, mid, MOVES[2])
    assert got["applied"] is False and got["status"] == "finished" and got["ending"] == "time"
    host_score = STEPS[0]["removed"] + STEPS[1]["removed"]
    assert got["scores"] == [host_score, STEPS[0]["removed"]] and got["ranks"] == [1, 2]
    assert sent(mid) == before + 1
    m = match(mid)
    assert m["status"] == "finished" and m["winner_seat"] == 0 and m["end_reason"] is None
    assert (
        m["log"]["apple"]["ending"] == "time" and m["clock"]["deadline"] is None and m["clock"]["end"] is None
    )
    assert settlement(mid) == "settled" and row("rooms", f"id = '{rid}'")["status"] == "waiting"
    # 끝난 판에는 더 지우거나 신고하지 못한다.
    assert clear(guest, mid, MOVES[1])["applied"] is False and done(guest, mid)["applied"] is False
    assert snapshot(guest, mid)["ending"] == "time"
    # 신고도 끝 시각 + 1초 뒤에 오면 time으로 끝낸다.
    mid, (host, guest), _ = started()
    times(mid, -92, -2)
    got = done(guest, mid)
    assert got["applied"] is False and got["ending"] == "time" and got["ranks"] == [1, 1]
    assert match(mid)["winner_seat"] is None and settlement(mid) == "refunded"


def test_신고·나간_뒤의_지우기는_거절한다():
    mid, users, _ = started(3)
    assert done(users[1], mid)["applied"] is True
    assert clear(users[1], mid, MOVES[0])["applied"] is False
    assert done(users[1], mid)["applied"] is False
    assert leave(users[2], mid) == "OK"
    got = clear(users[2], mid, MOVES[0])
    assert (
        got["applied"] is False
        and got["left"] == [False, False, True]
        and got["done"] == [False, True, False]
    )
    assert clear(users[0], mid, MOVES[0])["applied"] is True
    assert match(mid)["status"] == "playing"


def test_모두_신고하면_done으로_끝나고_같은_쓰기에서_정산한다():
    mid, (host, guest), rid = started()
    clear(host, mid, MOVES[0])
    before = sent(mid)
    got = done(host, mid)
    assert (
        got["applied"] is True
        and got["done"] == [True, False]
        and got["status"] == "playing"
        and got["revision"] == 2
    )
    assert done(host, mid)["applied"] is False
    assert sent(mid) == before + 1
    got = done(guest, mid)
    assert (
        got["applied"] is True
        and got["status"] == "finished"
        and got["ending"] == "done"
        and got["ranks"] == [1, 2]
    )
    # 신고와 끝을 한 번에 쓴다(사건은 둘이라 revision은 2 오른다).
    assert got["revision"] == 4 and sent(mid) == before + 2
    m = match(mid)
    assert m["winner_seat"] == 0 and m["log"]["apple"]["ending"] == "done" and m["clock"]["deadline"] is None
    assert settlement(mid) == "settled" and row("rooms", f"id = '{rid}'")["status"] == "waiting"
    assert rooms.wallet(host) == (1000000 + MAN, 0) and rooms.wallet(guest) == (1000000 - MAN, 0)


def test_끝_시각_뒤에는_match_tick과_clock_sweep이_time으로_끝낸다():
    mid, (host, guest), _ = started()
    clear(guest, mid, MOVES[0])
    # 끝 시각 전의 tick은 끝내지 않고 마감(끝 시각)을 그대로 둔다.
    as_user(host, f"select public.match_tick('{mid}');")
    m = match(mid)
    assert m["status"] == "playing" and m["clock"]["deadline"] == m["log"]["apple"]["endsAt"]
    times(mid, -92, -2)
    tick = json.loads(as_user(host, f"select public.match_tick('{mid}')::text;"))
    assert tick["status"] == "finished"
    m = match(mid)
    assert m["status"] == "finished" and m["winner_seat"] == 1 and m["log"]["apple"]["ending"] == "time"
    # 아무 앱도 없으면 쓸기가 끝낸다(마감 + 1.5초).
    mid, _, _ = started()
    times(mid, -91, -1.2)
    sql("select public.clock_sweep();")
    assert match(mid)["status"] == "playing"
    times(mid, -92, -1.6)
    sql("select public.clock_sweep();")
    m = match(mid)
    assert m["status"] == "finished" and m["log"]["apple"]["ending"] == "time" and m["winner_seat"] is None
    assert settlement(mid) == "refunded"


def test_접속은_present만_바꾸고_끝_시각과_진행은_그대로다():
    mid, (host, guest), _ = started()
    for u in (host, guest):
        as_user(u, f"select public.match_presence('{mid}', true);")
    m = match(mid)
    assert m["clock"]["present"] == [True, True] and m["clock"]["deadline"] == m["log"]["apple"]["endsAt"]
    assert m["clock"]["awaySince"] == [None, None] and m["status"] == "playing" and m["event_count"] == 0
    # 손님이 오래 소식이 없으면 접속만 끊긴 것으로 보고 판은 이어진다(턴 주인이 없어 away 몫이 흐르지 않는다).
    server(f"""update public.match_presence set seen_at = now() - interval '10 minutes' where match_id = '{mid}' and seat = 1;
               update public.matches set clock = jsonb_set(clock, '{{seen,1}}', to_jsonb(now() - interval '10 minutes'))
                where id = '{mid}';""")
    sql("select public.clock_sweep();")
    m = match(mid)
    assert m["clock"]["present"] == [True, False] and m["clock"]["awaySince"] == [None, None]
    assert (
        m["status"] == "playing"
        and m["clock"]["end"] is None
        and m["clock"]["deadline"] == m["log"]["apple"]["endsAt"]
    )
    assert m["clock"]["misses"] == [0, 0] and m["event_count"] == 0
    assert clear(guest, mid, MOVES[0])["applied"] is True


def test_시작_전에_나가면_무효이고_모두_돌려받는다():
    for n in (2, 3):
        mid, users, rid = started(n, begun=False)
        before = sent(mid)
        assert leave(users[-1], mid) == "OK"
        m = match(mid)
        assert m["status"] == "abandoned" and m["end_reason"] == "void" and m["winner_seat"] is None
        assert m["log"]["apple"]["left"] == [False] * (n - 1) + [True] and m["log"]["apple"]["ending"] is None
        assert m["clock"]["end"] == {"reason": "void", "winner": None}
        assert sent(mid) == before + 1
        assert settlement(mid) == "refunded" and entries(mid) == []
        assert all(rooms.wallet(u) == (1000000, 0) for u in users)
        assert row("rooms", f"id = '{rid}'")["status"] == "waiting"
        snap = snapshot(users[0], mid)
        assert snap["status"] == "abandoned" and snap["ending"] == "void" and snap["ranks"] is None
        assert clear(users[0], mid, MOVES[0])["applied"] is False


def test_2좌석에서_시작_뒤에_나가면_남은_사람이_곧바로_이긴다():
    mid, (host, guest), rid = started()
    clear(guest, mid, MOVES[0])
    assert leave(guest, mid) == "OK"
    m = match(mid)
    assert m["status"] == "finished" and m["end_reason"] == "away" and m["winner_seat"] == 0
    assert m["clock"]["end"] == {"reason": "away", "winner": 0} and m["clock"]["present"][1] is False
    assert m["log"]["apple"]["left"] == [False, True]
    snap = snapshot(host, mid)
    assert snap["ending"] == "away" and snap["ranks"] == [1, 2] and snap["scores"] == [0, STEPS[0]["removed"]]
    assert snap["left"] == [False, True]
    assert settlement(mid) == "settled" and entries(mid) == [(host, MAN), (guest, -MAN)]
    assert row("rooms", f"id = '{rid}'")["status"] == "waiting"
    # 끝난 판에서 다시 나가도 그대로다.
    assert leave(host, mid) == "OK" and match(mid)["winner_seat"] == 0


def test_N좌석에서_나가면_그_사람만_판돈을_잃고_한_명이_남으면_last로_끝난다():
    mid, users, rid = started(3)
    clear(users[2], mid, MOVES[0])
    assert leave(users[2], mid) == "OK"
    m = match(mid)
    assert m["status"] == "playing" and m["log"]["apple"]["left"] == [False, False, True]
    assert m["seats"][2]["dropped"] is True and m["seats"][2]["rank"] == 3 and m["seats"][2]["forfeit"] == MAN
    assert m["log"]["drops"] == [{"seat": 2, "at": m["event_count"]}] and m["clock"]["dropped"] == [
        False,
        False,
        True,
    ]
    assert entries(mid) == [(users[2], -MAN)] and rooms.wallet(users[2]) == (1000000 - MAN, 0)
    money = json.loads(as_user(users[2], f"select public.match_money('{mid}')::text;"))
    assert money["state"] == "settled" and money["amount"] == -MAN
    # 남은 사람은 이어 지운다.
    assert clear(users[1], mid, MOVES[0])["applied"] is True
    assert leave(users[1], mid) == "OK"
    m = match(mid)
    assert m["status"] == "finished" and m["end_reason"] == "last" and m["winner_seat"] == 0
    assert [s["rank"] for s in m["seats"]] == [1, 2, 3]
    snap = snapshot(users[0], mid)
    assert snap["ending"] == "last" and snap["ranks"] == [1, 2, 3] and snap["left"] == [False, True, True]
    assert settlement(mid) == "settled"
    assert entries(mid) == sorted(
        [(users[0], 2 * MAN), (users[1], -MAN), (users[2], -MAN)], key=lambda x: (-x[1], x[0])
    )
    assert sum(a for _, a in entries(mid)) == 0
    assert row("rooms", f"id = '{rid}'")["status"] == "waiting"


def test_N좌석에서_남은_사람이_모두_신고했으면_나가기로_done_끝이_된다():
    mid, users, _ = started(3)
    clear(users[1], mid, MOVES[0])
    assert done(users[0], mid)["applied"] and done(users[1], mid)["applied"]
    assert match(mid)["status"] == "playing"
    assert leave(users[2], mid) == "OK"
    m = match(mid)
    assert m["status"] == "finished" and m["log"]["apple"]["ending"] == "done" and m["end_reason"] is None
    assert [s["rank"] for s in m["seats"]] == [2, 1, 3] and m["winner_seat"] == 1
    assert settlement(mid) == "settled"
    assert entries(mid) == sorted(
        [(users[1], 2 * MAN), (users[0], -MAN), (users[2], -MAN)], key=lambda x: (-x[1], x[0])
    )
    # 4인: 나간 사람을 빼고 모두 신고하면 끝난다.
    mid, users, _ = started(4)
    assert leave(users[3], mid) == "OK"
    for u in users[:2]:
        assert done(u, mid)["status"] == "playing"
    got = done(users[2], mid)
    assert got["status"] == "finished" and got["ending"] == "done" and got["ranks"] == [1, 1, 1, 4]
    assert settlement(mid) == "settled"
    assert sorted(a for _, a in entries(mid)) == [-MAN, MAN // 3, MAN // 3, MAN // 3 + 1]


def test_앱은_사과_판에_직접_쓰지_못한다():
    mid, (host, _), _ = started()
    for q in (
        """update public.matches set log = log || '{"moves":[]}' where id = '%s';""",
        "update public.matches set event_count = event_count + 1 where id = '%s';",
        "update public.matches set status = 'finished', winner_seat = 0 where id = '%s';",
        "update public.matches set totals = '{100,1}' where id = '%s';",
        "update public.matches set turn_seat = 1 where id = '%s';",
    ):
        assert "server owned match" in err(host, q % mid), q
    assert err(host, "select count(*) from public.apple_boards;").startswith("ERROR:  permission denied")
    assert err(host, f"update public.apple_boards set cells = '[]' where match_id = '{mid}';").startswith(
        "ERROR:  permission denied"
    )
    for f in (
        f"public.apple_snapshot('{mid}', 0)",
        f"public.apple_seat('{mid}')",
        f"public.apple_finish('{mid}', 'time')",
        f"public.apple_tick('{mid}', now())",
        f"public.apple_leave('{mid}', 0, now())",
        "public.apple_store(null::public.matches)",
        "public.apple_finished(null::public.matches, 'done')",
    ):
        assert err(host, f"select {f};").startswith("ERROR:  permission denied"), f
    # 가위바위보 RPC는 opening이 없는 사과 판에 닿지 못한다.
    assert "opening unavailable" in err(host, f"select public.rps_throw('{mid}', 0::smallint);")
    assert match(mid)["status"] == "playing" and match(mid)["event_count"] == 0


if __name__ == "__main__":
    run_tests(globals())
