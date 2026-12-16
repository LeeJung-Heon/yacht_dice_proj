"""사과 게임 방: 판돈 1·5·10·50만 원, 2–4인, 컴퓨터 좌석 없음, 예전 앱(빌드 ≤35) 막기, 초대 목록, 시작한 판 행 모양
(log.apple·턴 없는 시계·2좌석은 방장 0·손님 1, N좌석은 방 좌석 = 판 좌석)과 좌석마다 같은 서버 판, 판돈 묶기."""

import json
from datetime import datetime, timedelta

from harness import account_user, as_user, err, row, run_tests, sql

# 새 앱과 빌드 35(사과 게임 전)가 보내는 게임별 규칙 버전.
NEW = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1,"apple":1}'
OLD = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1}'
LOG = '{"rulesVersion":1}'
ALL = "p_matgo => true, p_seotda => true, p_snakes => true, p_apple => true"


def create(stake=10000, capacity=2, versions=NEW, game="apple"):
    v = "null" if versions is None else f"'{versions}'::jsonb"
    return f"select public.create_room('{game}', '한 판', {stake}, {capacity}::smallint, null, {v});"


def make(host, stake=10000, capacity=2, versions=NEW, game="apple"):
    return as_user(host, create(stake, capacity, versions, game))


def join(uid, rid, versions=NEW):
    if versions is None:
        return err(uid, f"select public.join_room('{rid}', null);")
    return err(uid, f"select public.join_room('{rid}', null, true, '{versions}'::jsonb);")


def ready(uid, rid):
    return err(uid, f"select public.set_ready('{rid}', true);")


def cells_prefix(cells):
    if cells is None:
        return ""
    return f"select set_config('yacht.apple_cells', '{json.dumps(cells)}', false) is null;\n"


def start(uid, rid, cells=None):
    q = cells_prefix(cells) + f"select public.start_room('{rid}', '{LOG}'::jsonb)::text;"
    return json.loads(as_user(uid, q))


def start_err(uid, rid):
    return err(uid, f"select public.start_room('{rid}', '{LOG}'::jsonb);")


def balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def wallet(uid):
    b, h = sql(f"select balance, held from public.wallets where uid = '{uid}'").split("|")
    return int(b), int(h)


def holds(match):
    return sql(
        f"select seat, uid, amount from public.stake_holds where match_id = '{match}' order by seat"
    ).splitlines()


def name(uid):
    return sql(f"select public.account_display_name('{uid}')")


def boards(match):
    out = sql(
        f"select seat, cells::text from public.apple_boards where match_id = '{match}' order by seat"
    ).splitlines()
    return [(int(s), json.loads(c)) for s, c in (x.split("|", 1) for x in out)]


def room_with(stake=10000, capacity=2, humans=None):
    """방장과 손님들이 앉아 손님이 모두 준비한 방. humans가 None이면 인원만큼 앉는다."""
    host = account_user("방장")
    rid = make(host, stake, capacity)
    users = [host]
    for i in range(1, humans or capacity):
        u = account_user(f"손님{i}")
        assert join(u, rid) == "OK"
        users.append(u)
    for u in users[1:]:
        assert ready(u, rid) == "OK"
    return rid, users


def stamp(value):
    return datetime.fromisoformat(value)


def test_사과_방은_판돈_넷과_인원_2에서_4다():
    host = account_user("방장")
    for stake in (10000, 50000, 100000, 500000):
        assert err(host, create(stake)) == "OK", stake
    for stake in (20000, 1000, 1000000):
        assert "invalid stake" in err(host, create(stake)), stake
    for capacity in (2, 3, 4):
        rid = make(host, capacity=capacity)
        r = row("rooms", f"id = '{rid}'")
        assert r["game"] == "apple" and r["capacity"] == capacity and r["snakes_map"] is None
    for capacity in (1, 5):
        assert "invalid capacity" in err(host, create(capacity=capacity)), capacity
    # 방 상태와 로비에는 사과 전용 필드 없이 기본 모양으로 실린다.
    rid = make(host)
    state = json.loads(as_user(host, f"select public.room_state('{rid}')::text;"))
    assert state["game"] == "apple" and state["capacity"] == 2 and state["seats"][0]["uid"] == host
    lobby = json.loads(as_user(account_user("구경꾼"), "select public.lobby_rooms('apple')::text;"))
    assert [r["id"] for r in lobby] == [rid]


def test_사과_방에는_컴퓨터를_넣지_못한다():
    host = account_user("방장")
    rid = make(host, capacity=3)
    assert "bots not allowed" in err(host, f"select public.add_room_bot('{rid}', 'normal');")
    assert "bots not allowed" in err(host, f"select public.add_room_bot('{rid}', 'nope');")
    assert sql(f"select count(*) from public.room_seats where room_id = '{rid}'") == "1"
    # 다른 게임 방은 그대로 넣는다.
    snakes = as_user(
        account_user("뱀방장"),
        f"select public.create_room('snakes', '한 판', 10000, 3::smallint, null, '{NEW}'::jsonb, 'gym');",
    )
    owner = sql(f"select host_uid from public.rooms where id = '{snakes}'")
    assert err(owner, f"select public.add_room_bot('{snakes}', 'normal');") == "OK"
    # 어떻게든 컴퓨터 좌석이 생긴 사과 방은 시작하지 않는다.
    guest = account_user("손님")
    assert join(guest, rid) == "OK" and ready(guest, rid) == "OK"
    sql(
        f"insert into public.room_seats(room_id, seat, bot_level, ready) values ('{rid}', 2, 'normal', true);"
    )
    assert "bots not allowed" in start_err(host, rid)
    assert sql("select count(*) from public.matches where game = 'apple'") == "0"
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0)


def test_예전_앱은_사과_방에_앉지_못하고_초대도_받지_않는다():
    host, old, older, fresh = (
        account_user("방장"),
        account_user("빌드35"),
        account_user("빌드20"),
        account_user("새앱"),
    )
    rid = make(host, capacity=3)
    assert "rules version mismatch" in join(old, rid, OLD)
    assert "rules version mismatch" in join(older, rid, None)
    assert "rules version mismatch" in err(old, create(versions=OLD))
    assert "rules version mismatch" in err(old, create(versions=None))
    as_user(host, f"select public.invite_to_room('{rid}', '{old}');")
    invite = sql(f"select id from public.room_invites where to_uid = '{old}'")
    assert "rules version mismatch" in err(
        old, f"select public.respond_invite('{invite}', true, true, '{OLD}'::jsonb);"
    )
    assert "rules version mismatch" in err(old, f"select public.respond_invite('{invite}', true);")
    # 예전 꼴(0–3인자)의 초대 목록에는 사과 초대가 없고, p_apple => true에만 있다.
    snakes = as_user(
        account_user("뱀방장"),
        f"select public.create_room('snakes', '한 판', 10000, 2::smallint, null, '{NEW}'::jsonb, 'gym');",
    )
    as_user(
        sql(f"select host_uid from public.rooms where id = '{snakes}'"),
        f"select public.invite_to_room('{snakes}', '{old}');",
    )

    def rooms(q):
        return sorted(i["roomId"] for i in json.loads(as_user(old, q)))

    assert rooms("select public.my_invites();") == []
    assert rooms("select public.my_invites(true);") == []
    assert rooms("select public.my_invites(p_matgo => true, p_seotda => true);") == []
    assert rooms("select public.my_invites(p_matgo => true, p_seotda => true, p_snakes => true);") == [snakes]
    assert rooms(f"select public.my_invites({ALL});") == sorted([rid, snakes])
    invites = json.loads(as_user(old, f"select public.my_invites({ALL})::text;"))
    assert {i["game"] for i in invites} == {"apple", "snakes"}
    assert join(fresh, rid) == "OK"
    # 다른 게임 방에는 빌드 35도 앉는다.
    assert join(old, snakes, OLD) == "OK"
    # 예전 3인자 함수는 남지 않는다(PostgREST의 이름 인자 호출이 모호해지지 않는다).
    assert sql("select count(*) from pg_proc where proname = 'my_invites'") == "1"


def test_사람_둘은_2좌석_행이고_좌석마다_같은_판과_턴_없는_시계를_둔다():
    rid, (host, guest) = room_with(stake=50000)
    fixed = [1 + i % 9 for i in range(126)]
    before = datetime.now().astimezone()
    got = start(host, rid, fixed)
    m = got["match"]
    assert got["kind"] == "match" and m["game"] == "apple" and m["seat_count"] == 2 and m["stake"] == 50000
    assert (
        m["status"] == "playing"
        and m["host_uid"] == host
        and m["guest_uid"] == guest
        and m["guest_name"] == name(guest)
    )
    assert m["seats"] is None and m["seat_uids"] is None and m["turn_seat"] is None and m["opening"] is None
    assert m["event_count"] == 0 and m["totals"] == [0, 0] and m["winner_seat"] is None
    apple = m["log"]["apple"]
    assert set(m["log"]) == {"apple"}
    assert {k: v for k, v in apple.items() if k not in ("startsAt", "endsAt")} == {
        "rulesVersion": 1,
        "columns": 9,
        "rows": 14,
        "scores": [0, 0],
        "done": [False, False],
        "left": [False, False],
        "ending": None,
    }
    starts, ends = stamp(apple["startsAt"]), stamp(apple["endsAt"])
    assert ends - starts == timedelta(seconds=90)
    assert timedelta(seconds=4) < starts - before < timedelta(seconds=6), starts - before
    assert apple["startsAt"].endswith("+00:00") and apple["endsAt"].endswith("+00:00")
    assert m["clock"] == {
        "phase": "play",
        "actors": [],
        "limitMs": 90000,
        "deadline": apple["endsAt"],
        "leftMs": None,
        "turnMissed": False,
        "misses": [0, 0],
        "present": [False, False],
        "seen": [None, None],
        "awayUsedMs": [0, 0],
        "awaySince": [None, None],
        "started": True,
        "end": None,
    }
    assert boards(m["id"]) == [(0, fixed), (1, fixed)]
    assert holds(m["id"]) == [f"0|{host}|50000", f"1|{guest}|50000"]
    assert wallet(host) == (950000, 50000) and wallet(guest) == (950000, 50000)
    r = row("rooms", f"id = '{rid}'")
    assert r["status"] == "playing" and r["current_match"] == m["id"]
    # 서버가 만든 판은 126칸이고 1–9다.
    rid2, (h2, _) = room_with()
    m2 = start(h2, rid2)["match"]
    (_, cells), (_, cells1) = boards(m2["id"])
    assert len(cells) == 126 and set(cells) <= set(range(1, 10)) and cells == cells1


def test_방장이_방_좌석_1번인_2좌석_방도_판_좌석은_방장_0_손님_1이다():
    a, b, c = account_user("처음방장"), account_user("이은방장"), account_user("새손님")
    rid = make(a, 10000)
    assert join(b, rid) == "OK"
    as_user(a, f"select public.leave_room('{rid}');")
    assert row("rooms", f"id = '{rid}'")["host_uid"] == b
    assert join(c, rid) == "OK"
    assert sql(f"select seat from public.room_seats where room_id = '{rid}' and uid = '{c}'") == "0"
    assert ready(c, rid) == "OK"
    m = start(b, rid)["match"]
    assert m["host_uid"] == b and m["guest_uid"] == c
    assert holds(m["id"]) == [f"0|{b}|10000", f"1|{c}|10000"]


def test_사람_셋_넷은_N좌석_행이고_방_좌석이_판_좌석이다():
    for capacity in (3, 4):
        rid, users = room_with(stake=100000, capacity=capacity)
        m = start(users[0], rid)["match"]
        assert m["seat_count"] == capacity and m["seat_uids"] == users and m["guest_uid"] is None
        assert [{k: v for k, v in x.items() if k != "avatarStyle"} for x in m["seats"]] == [
            {"seat": s, "uid": u, "name": name(u), "bot": None, "dropped": False, "rank": None}
            for s, u in enumerate(users)
        ]
        apple = m["log"]["apple"]
        assert (
            apple["scores"] == [0] * capacity
            and apple["done"] == [False] * capacity
            and apple["left"] == [False] * capacity
        )
        assert m["totals"] == [0] * capacity
        c = m["clock"]
        assert (
            c["actors"] == []
            and c["deadline"] == apple["endsAt"]
            and c["started"] is True
            and c["limitMs"] == 90000
        )
        assert (
            c["dropped"] == [False] * capacity
            and c["bots"] == [False] * capacity
            and c["present"] == [False] * capacity
        )
        assert len(c["misses"]) == capacity and c["end"] is None
        got = boards(m["id"])
        assert [s for s, _ in got] == list(range(capacity)) and len(
            {json.dumps(cells) for _, cells in got}
        ) == 1
        assert holds(m["id"]) == [f"{s}|{u}|100000" for s, u in enumerate(users)]
        assert all(wallet(u) == (900000, 100000) for u in users)


def test_빈_좌석이나_준비하지_않은_손님이_있으면_시작하지_않는다():
    host = account_user("방장")
    rid = make(host, capacity=3)
    guest = account_user("손님")
    assert join(guest, rid) == "OK" and ready(guest, rid) == "OK"
    assert "not ready" in start_err(host, rid)
    late = account_user("늦은손님")
    assert join(late, rid) == "OK"
    assert "not ready" in start_err(host, rid)
    assert sql("select count(*) from public.matches where game = 'apple'") == "0"


def test_시작_직전_잔액이_판돈보다_적으면_아무것도_묶지_않는다():
    rid, (host, guest) = room_with(stake=50000)
    balance(guest, 49999)
    assert "insufficient funds" in start_err(host, rid)
    assert wallet(guest) == (49999, 0) and wallet(host) == (1000000, 0)
    assert row("rooms", f"id = '{rid}'")["status"] == "waiting"
    assert sql("select count(*) from public.matches where game = 'apple'") == "0"
    assert sql("select count(*) from public.apple_boards") == "0"
    big, (h, g1, g2, g3) = room_with(stake=10000, capacity=4)
    balance(g3, 9999)
    assert "insufficient funds" in start_err(h, big)
    assert all(wallet(u) == (1000000, 0) for u in (h, g1, g2)) and wallet(g3) == (9999, 0)
    balance(g3, 10000)
    m = start(h, big)["match"]
    assert wallet(g3) == (0, 10000) and len(holds(m["id"])) == 4


def test_앱은_사과_판_행을_만들지_못하고_판은_읽지_못한다():
    rid, (host, _) = room_with()
    m = start(host, rid)["match"]
    r = err(
        account_user("딴방장"),
        """insert into public.matches(code, host_uid, host_name, game, log, opening)
           values ('123456', auth.uid(), '방장', 'apple', '{"apple":{}}', '{"round":1,"thrown":[false,false]}');""",
    )
    assert "server owned match" in r, r
    assert err(host, "select count(*) from public.apple_boards;").startswith("ERROR:  permission denied")
    for f in (
        f"public.apple_start_room((select r from public.rooms r where id = '{rid}'))",
        "public.apple_room_check('apple', null)",
    ):
        assert err(host, f"select {f};").startswith("ERROR:  permission denied"), f
    assert row("matches", f"id = '{m['id']}'")["status"] == "playing"


if __name__ == "__main__":
    run_tests(globals())
