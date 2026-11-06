"""P21b 뱀주사위 방: 판돈 1·5·10·50만 원, 2–4인, 방장이 고른 맵(무작위 포함), 예전 앱(빌드 ≤28) 막기, 초대 목록,
사람 수에 따른 판 행 모양(2좌석은 방장 0·손님 1, N좌석은 방 자리 = 판 좌석, 사람 하나는 기기 판)과 판돈 묶기."""
import json
from harness import *

# 새 앱과 빌드 28(21a)이 보내는 게임별 규칙 버전.
NEW = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1}'
OLD = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1}'
MAPS = ['gym', 'ice', 'pool', 'workshop', 'moon']
LOG = '{"rulesVersion":1}'


def create(stake=10000, game='snakes', capacity=2, versions=NEW, snakes_map='gym'):
    v = 'null' if versions is None else f"'{versions}'::jsonb"
    m = 'null' if snakes_map is None else f"'{snakes_map}'"
    return f"select public.create_room('{game}', '한 판', {stake}, {capacity}::smallint, null, {v}, {m});"


def make(host, stake=10000, capacity=2, versions=NEW, game='snakes', snakes_map='gym'):
    return as_user(host, create(stake, game, capacity, versions, snakes_map))


def join(uid, rid, versions=NEW):
    if versions is None:
        return err(uid, f"select public.join_room('{rid}', null);")
    return err(uid, f"select public.join_room('{rid}', null, true, '{versions}'::jsonb);")


def ready(uid, rid):
    return err(uid, f"select public.set_ready('{rid}', true);")


def start(uid, rid):
    return json.loads(as_user(uid, f"select public.start_room('{rid}', '{LOG}'::jsonb)::text;"))


def start_err(uid, rid):
    return err(uid, f"select public.start_room('{rid}', '{LOG}'::jsonb);")


def balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def wallet(uid):
    b, h = sql(f"select balance, held from public.wallets where uid = '{uid}'").split('|')
    return int(b), int(h)


def holds(match):
    return sql(f"select seat, uid, amount from public.stake_holds where match_id = '{match}' order by seat").splitlines()


def name(uid):
    return sql(f"select public.account_display_name('{uid}')")


def room_with(stake=10000, capacity=2, humans=2, bots=0, snakes_map='gym'):
    """방장과 손님 humans − 1명이 앉고 컴퓨터 bots개를 넣어 손님이 모두 준비한 방."""
    host = account_user('방장')
    rid = make(host, stake, capacity, snakes_map=snakes_map)
    users = [host]
    for i in range(1, humans):
        u = account_user(f'손님{i}')
        assert join(u, rid) == 'OK'
        users.append(u)
    for _ in range(bots):
        as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    for u in users[1:]:
        assert ready(u, rid) == 'OK'
    return rid, users


def test_뱀주사위_방은_판돈_넷과_인원_2에서_4이고_맵을_꼭_고른다():
    host = account_user('방장')
    for stake in (10000, 50000, 100000, 500000):
        assert err(host, create(stake)) == 'OK', stake
    for stake in (20000, 1000):
        assert 'invalid stake' in err(host, create(stake)), stake
    for capacity in (2, 3, 4):
        assert err(host, create(capacity=capacity)) == 'OK', capacity
    assert 'invalid capacity' in err(host, create(capacity=5))
    for m in MAPS + ['random']:
        rid = make(host, snakes_map=m)
        assert row('rooms', f"id = '{rid}'")['snakes_map'] == m
    assert 'invalid map' in err(host, create(snakes_map=None))
    assert 'invalid map' in err(host, create(snakes_map='lava'))
    # 다른 게임은 맵을 버린다.
    yacht = make(host, game='yacht', snakes_map='ice')
    assert row('rooms', f"id = '{yacht}'")['snakes_map'] is None
    # 표의 제약도 뱀주사위 방에만 맵을 둔다(방을 새로 만들면 방장의 앞 방은 닫히므로 다른 방장의 방으로 본다).
    snakes = make(account_user('다른방장'), snakes_map='pool')
    assert sql(f"update public.rooms set snakes_map = 'gym' where id = '{yacht}';", ok=False).returncode != 0
    assert sql(f"update public.rooms set snakes_map = 'lava' where id = '{snakes}';", ok=False).returncode != 0
    assert sql(f"update public.rooms set snakes_map = null where id = '{snakes}';", ok=False).returncode != 0


def test_방_상태·로비·초대에_맵이_실린다():
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, snakes_map='ice')
    as_user(account_user('요트방'), create(game='yacht', snakes_map=None))
    state = json.loads(as_user(host, f"select public.room_state('{rid}')::text;"))
    assert state['snakesMap'] == 'ice' and state['game'] == 'snakes'
    lobby = json.loads(as_user(guest, "select public.lobby_rooms('snakes')::text;"))
    assert [(r['id'], r['snakesMap']) for r in lobby] == [(rid, 'ice')]
    assert json.loads(as_user(guest, "select public.lobby_rooms('yacht')::text;"))[0]['snakesMap'] is None
    as_user(host, f"select public.invite_to_room('{rid}', '{guest}');")
    invites = json.loads(as_user(guest, "select public.my_invites(p_matgo => true, p_seotda => true, p_snakes => true)::text;"))
    assert [(i['roomId'], i['snakesMap'], i['game']) for i in invites] == [(rid, 'ice', 'snakes')]


def test_예전_앱은_뱀주사위_방에_앉지_못하고_초대도_받지_않는다():
    host, old, older, fresh = account_user('방장'), account_user('빌드28'), account_user('빌드20'), account_user('새앱')
    rid = make(host, capacity=3)
    assert 'rules version mismatch' in join(old, rid, OLD)
    assert 'rules version mismatch' in join(older, rid, None)
    assert 'rules version mismatch' in err(old, create(versions=OLD))
    assert 'rules version mismatch' in err(old, create(versions=None))
    as_user(host, f"select public.invite_to_room('{rid}', '{old}');")
    invite = sql(f"select id from public.room_invites where to_uid = '{old}'")
    assert 'rules version mismatch' in err(old, f"select public.respond_invite('{invite}', true, true, '{OLD}'::jsonb);")
    assert 'rules version mismatch' in err(old, f"select public.respond_invite('{invite}', true);")
    # 예전 세 꼴의 초대 목록에는 뱀주사위 초대가 없다.
    seotda = as_user(account_user('섯다방'), f"select public.create_room('seotda', '한 판', 10000, 2::smallint, null, '{NEW}'::jsonb);")
    as_user(sql(f"select host_uid from public.rooms where id = '{seotda}'"), f"select public.invite_to_room('{seotda}', '{old}');")
    def rooms(q):
        return sorted(i['roomId'] for i in json.loads(as_user(old, q)))
    assert rooms("select public.my_invites();") == []
    assert rooms("select public.my_invites(true);") == []
    assert rooms("select public.my_invites(p_matgo => true, p_seotda => true);") == [seotda]
    assert rooms("select public.my_invites(p_matgo => true, p_seotda => true, p_snakes => true);") == sorted([rid, seotda])
    assert join(fresh, rid) == 'OK'
    # 다른 게임 방에는 빌드 28도 앉는다.
    assert join(old, seotda, OLD) == 'OK'


def test_사람_둘·자리_둘은_2좌석_행이고_판돈만큼_묶는다():
    rid, (host, guest) = room_with(stake=50000, snakes_map='ice')
    got = start(host, rid)
    m = got['match']
    assert got['kind'] == 'match' and m['game'] == 'snakes' and m['seat_count'] == 2 and m['stake'] == 50000
    assert m['log'] == {'map': 'ice', 'rulesVersion': 1}
    assert m['status'] == 'playing' and m['guest_uid'] == guest and m['host_uid'] == host
    assert m['seats'] is None and m['seat_uids'] is None and m['turn_seat'] is None
    assert wallet(host) == (950000, 50000) and wallet(guest) == (950000, 50000)
    assert holds(m['id']) == [f'0|{host}|50000', f'1|{guest}|50000']
    assert m['clock']['phase'] == 'opening' and m['clock']['actors'] == [0, 1]
    r = row('rooms', f"id = '{rid}'")
    assert r['status'] == 'playing' and r['current_match'] == m['id']


def test_방장이_1번_자리인_2좌석_방도_판_좌석은_방장_0_손님_1이다():
    a, b, c = account_user('처음방장'), account_user('이은방장'), account_user('새손님')
    rid = make(a, 10000)
    assert join(b, rid) == 'OK'
    as_user(a, f"select public.leave_room('{rid}');")
    assert row('rooms', f"id = '{rid}'")['host_uid'] == b
    assert join(c, rid) == 'OK'
    assert sql(f"select seat from public.room_seats where room_id = '{rid}' and uid = '{c}'") == '0'
    assert ready(c, rid) == 'OK'
    m = start(b, rid)['match']
    assert m['host_uid'] == b and m['guest_uid'] == c
    # 판 좌석은 seat_in대로 방장 0·손님 1이다. 방 자리 번호(방장 1·손님 0)를 쓰면 돈의 주인이 바뀐다.
    assert holds(m['id']) == [f'0|{b}|10000', f'1|{c}|10000']


def test_사람_둘·컴퓨터_둘은_N좌석_행이고_컴퓨터는_묶지_않는다():
    rid, (host, guest) = room_with(stake=100000, capacity=4, bots=2, snakes_map='moon')
    m = start(host, rid)['match']
    assert m['seat_count'] == 4 and m['log'] == {'map': 'moon', 'rulesVersion': 1}
    assert m['seat_uids'] == [host, guest, None, None]
    assert [s['bot'] for s in m['seats']] == [None, None, 'normal', 'normal']
    # 컴퓨터가 둘 이상이면 좌석 순으로 "컴퓨터 1"…이다(21a와 같다).
    assert [s['name'] for s in m['seats']] == [name(host), name(guest), '컴퓨터 1', '컴퓨터 2']
    assert holds(m['id']) == [f'0|{host}|100000', f'1|{guest}|100000']
    assert wallet(host) == (900000, 100000) and wallet(guest) == (900000, 100000)
    # 컴퓨터는 첫 판의 손을 바로 냈다.
    assert m['opening']['thrown'] == [False, False, True, True]
    assert m['clock']['bots'] == [False, False, True, True]
    # 컴퓨터가 하나면 이름은 "컴퓨터"다.
    rid3, (h3, g3) = room_with(capacity=3, bots=1)
    m3 = start(h3, rid3)['match']
    assert [s['name'] for s in m3['seats']] == [name(h3), name(g3), '컴퓨터']


def test_사람_하나면_기기_판이고_서버가_맵을_정해_준다():
    rid, (host,) = room_with(humans=1, bots=1, snakes_map='gym')
    assert start(host, rid) == {'kind': 'bot', 'level': 'normal', 'map': 'gym'}
    big, (owner,) = room_with(capacity=4, humans=1, bots=3, snakes_map='random')
    got = start(owner, big)
    assert got['kind'] == 'bot' and got['bots'] == ['normal', 'normal', 'normal'] and got['map'] in MAPS
    assert wallet(host) == (1000000, 0) and wallet(owner) == (1000000, 0)
    assert row('rooms', f"id = '{big}'")['snakes_map'] == 'random'


def test_무작위_방은_시작할_때_맵을_정하고_방은_무작위로_남는다():
    seen = set()
    for _ in range(12):
        rid, (host, guest) = room_with(snakes_map='random')
        m = start(host, rid)['match']
        assert m['log']['map'] in MAPS
        seen.add(m['log']['map'])
        assert row('rooms', f"id = '{rid}'")['snakes_map'] == 'random'
        assert json.loads(as_user(host, f"select public.room_state('{rid}')::text;"))['snakesMap'] == 'random'
    assert len(seen) > 1, seen


def test_시작_직전_잔액이_판돈보다_적으면_아무것도_묶지_않는다():
    rid, (host, guest) = room_with(stake=50000)
    balance(guest, 49999)
    assert 'insufficient funds' in start_err(host, rid)
    assert wallet(guest) == (49999, 0) and wallet(host) == (1000000, 0)
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'
    assert sql("select count(*) from public.matches where game = 'snakes'") == '0'
    big, (h, g1, g2) = room_with(stake=10000, capacity=4, humans=3, bots=1)
    balance(g2, 9999)
    assert 'insufficient funds' in start_err(h, big)
    assert wallet(h) == (1000000, 0) and wallet(g1) == (1000000, 0) and wallet(g2) == (9999, 0)
    balance(g2, 10000)
    m = start(h, big)['match']
    assert wallet(g2) == (0, 10000) and len(holds(m['id'])) == 3


if __name__ == '__main__':
    run_tests(globals())
