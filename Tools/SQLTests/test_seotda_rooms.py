"""P20b 섯다 방: 판돈 1·2·5·10만 원, 2–4인, 앉기·준비·시작에 판돈 × 50(P22a에서 × 10을 올렸다), 묶음 판돈 × 50,
예전 앱(빌드 ≤26) 막기, 초대 목록, 사람 수에 따른 판 행 모양."""
import json
from harness import *

# 새 앱과 빌드 26이 보내는 게임별 규칙 버전.
NEW = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1}'
OLD = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1}'


def create(stake=10000, game='seotda', capacity=2, versions=NEW):
    v = 'null' if versions is None else f"'{versions}'::jsonb"
    return f"select public.create_room('{game}', '한 판', {stake}, {capacity}::smallint, null, {v});"


def make(host, stake=10000, capacity=2, versions=NEW, game='seotda'):
    return as_user(host, create(stake, game, capacity, versions))


def join(uid, rid, versions=NEW):
    if versions is None:
        return err(uid, f"select public.join_room('{rid}', null);")
    return err(uid, f"select public.join_room('{rid}', null, true, '{versions}'::jsonb);")


def ready(uid, rid):
    return err(uid, f"select public.set_ready('{rid}', true);")


def start(uid, rid):
    return as_user(uid, f"""select public.start_room('{rid}', '{{"rulesVersion":1}}'::jsonb)::text;""")


def start_err(uid, rid):
    return err(uid, f"""select public.start_room('{rid}', '{{"rulesVersion":1}}'::jsonb);""")


def balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def wallet(uid):
    b, h = sql(f"select balance, held from public.wallets where uid = '{uid}'").split('|')
    return int(b), int(h)


def seats(match):
    out = sql(f"select seat, uid, held, released from public.seotda_seats where match_id = '{match}' order by seat")
    return [tuple(line.split('|')) for line in out.splitlines()] if out else []


def test_섯다_방은_판돈_넷만_되고_인원은_2에서_4다():
    host = account_user('방장')
    balance(host, 5000000)
    for stake in (10000, 20000, 50000, 100000):
        assert err(host, create(stake)) == 'OK', stake
    for stake in (500000, 1000, 30000):
        assert 'invalid stake' in err(host, create(stake)), stake
    for capacity in (2, 3, 4):
        assert err(host, create(10000, capacity=capacity)) == 'OK', capacity
    assert 'invalid capacity' in err(host, create(10000, capacity=5))
    assert 'invalid stake' in err(host, create(20000, game='omok'))
    rid = make(host, 20000)
    assert 'invalid stake' in err(host, f"select public.set_room_stake('{rid}', 500000);")
    assert err(host, f"select public.set_room_stake('{rid}', 100000);") == 'OK'


def test_판돈_50배가_없으면_만들기_앉기_준비를_못한다():
    host, guest = account_user('방장'), account_user('손님')
    balance(host, 499999)
    assert 'insufficient funds' in err(host, create(10000))
    balance(host, 500000)
    rid = make(host, 10000)
    balance(guest, 499999)
    assert 'insufficient funds' in join(guest, rid)
    balance(guest, 500000)
    assert join(guest, rid) == 'OK'
    assert ready(guest, rid) == 'OK'
    balance(guest, 499999)
    assert 'insufficient funds' in ready(guest, rid)


def test_로비_거르기는_섯다에서_판돈_50배로_본다():
    a, b, viewer = account_user('작은방장'), account_user('큰방장'), account_user('구경꾼')
    small, big = make(a, 10000), make(b, 20000)
    def ids(max_stake):
        return [r['id'] for r in json.loads(as_user(viewer, f"select public.lobby_rooms('seotda', false, false, {max_stake});"))]
    assert ids(499999) == [] and ids(500000) == [small]
    assert sorted(ids(1000000)) == sorted([small, big])


def test_섯다_규칙_버전이_없는_앱은_섯다_방에_앉지_못한다():
    host, old, older, fresh = account_user('방장'), account_user('빌드26'), account_user('빌드20'), account_user('새앱')
    rid = make(host, 10000, capacity=3)
    assert 'rules version mismatch' in join(old, rid, OLD)
    assert 'rules version mismatch' in join(older, rid, None)
    assert 'rules version mismatch' in err(old, create(10000, versions=OLD))
    as_user(host, f"select public.invite_to_room('{rid}', '{old}');")
    invite = sql(f"select id from public.room_invites where to_uid = '{old}'")
    assert 'rules version mismatch' in err(old, f"select public.respond_invite('{invite}', true, true, '{OLD}'::jsonb);")
    assert 'rules version mismatch' in err(old, f"select public.respond_invite('{invite}', true);")
    assert join(fresh, rid) == 'OK'
    matgo = as_user(account_user('맞고방'), create(1000, game='matgo', versions=OLD))
    assert join(old, matgo, OLD) == 'OK'


def test_섯다_초대는_섯다를_아는_앱에만_보인다():
    h1, h2, guest = account_user('섯다방'), account_user('오목방'), account_user('손님')
    seotda = make(h1, 10000)
    omok = make(h2, 10000, game='omok')
    as_user(h1, f"select public.invite_to_room('{seotda}', '{guest}');")
    as_user(h2, f"select public.invite_to_room('{omok}', '{guest}');")
    def rooms(q):
        return sorted(i['roomId'] for i in json.loads(as_user(guest, q)))
    assert rooms("select public.my_invites();") == [omok]
    assert rooms("select public.my_invites(true);") == [omok]
    assert rooms("select public.my_invites(p_matgo => true);") == [omok]
    assert rooms("select public.my_invites(p_matgo => true, p_seotda => true);") == sorted([seotda, omok])


def two(stake=10000):
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, stake)
    assert join(guest, rid) == 'OK'
    return rid, host, guest


def test_start_rechecks_balance():
    rid, host, guest = two(10000)
    assert ready(guest, rid) == 'OK'
    balance(guest, 499000)
    assert 'insufficient funds' in start_err(host, rid)
    assert wallet(guest) == (499000, 0) and wallet(host) == (1000000, 0)
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'
    balance(guest, 735000)
    started = json.loads(start(host, rid))
    m = started['match']
    assert started['kind'] == 'match' and m['game'] == 'seotda' and m['stake'] == 10000 and m['seat_count'] == 2
    assert m['log'] == {'rulesVersion': 1} and m['status'] == 'playing' and m['guest_uid'] == guest
    # 기준이 판돈 × 50이라 두 사람 모두 판돈 × 50인 50만을 묶고 나머지는 쓸 수 있는 돈으로 남는다.
    assert wallet(guest) == (235000, 500000) and wallet(host) == (500000, 500000)
    assert seats(m['id']) == [('0', host, '500000', '0'), ('1', guest, '500000', '0')]


def test_방장이_1번_자리인_2좌석_방도_판_좌석은_방장_0_손님_1이다():
    a, b, c = account_user('처음방장'), account_user('이은방장'), account_user('새손님')
    rooms_balance = {b: 600000, c: 700000}
    rid = make(a, 10000)
    for u, amount in rooms_balance.items():
        balance(u, amount)
    assert join(b, rid) == 'OK'
    as_user(a, f"select public.leave_room('{rid}');")
    assert row('rooms', f"id = '{rid}'")['host_uid'] == b
    assert join(c, rid) == 'OK'
    assert sql(f"select seat from public.room_seats where room_id = '{rid}' and uid = '{c}'") == '0'
    assert ready(c, rid) == 'OK'
    m = json.loads(start(b, rid))['match']
    assert m['host_uid'] == b and m['guest_uid'] == c
    # 판 좌석은 방장 0·손님 1이다(seat_in). 방 좌석 번호(방장 1·손님 0)를 그대로 쓰면 돈의 주인이 바뀐다.
    assert seats(m['id']) == [('0', b, '500000', '0'), ('1', c, '500000', '0')]
    holds = sql(f"select seat, uid, amount from public.stake_holds where match_id = '{m['id']}' order by seat").splitlines()
    assert holds == [f'0|{b}|500000', f'1|{c}|500000'], holds
    assert wallet(b) == (100000, 500000) and wallet(c) == (200000, 500000)


def test_사람_둘과_컴퓨터_둘은_N좌석_행이고_컴퓨터는_묶지_않는다():
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, 20000, capacity=4)
    assert join(guest, rid) == 'OK'
    as_user(host, f"select public.add_room_bot('{rid}', 'easy');")
    as_user(host, f"select public.add_room_bot('{rid}', 'hard');")
    assert ready(guest, rid) == 'OK'
    m = json.loads(start(host, rid))['match']
    assert m['seat_count'] == 4 and m['log'] == {'rulesVersion': 1}
    assert [s['bot'] for s in m['seats']] == [None, None, 'easy', 'hard']
    assert sql(f"select count(*) from public.stake_holds where match_id = '{m['id']}'") == '2'
    assert [s[0] for s in seats(m['id'])] == ['0', '1']
    assert wallet(host) == (0, 1000000) and wallet(guest) == (0, 1000000)
    # 컴퓨터는 첫 판의 손을 바로 냈다.
    assert m['opening']['thrown'] == [False, False, True, True]


def test_사람이_하나면_기기_판이고_돈을_묶지_않는다():
    host = account_user('방장')
    rid = make(host, 10000)
    as_user(host, f"select public.add_room_bot('{rid}', 'easy');")
    assert json.loads(start(host, rid)) == {'kind': 'bot', 'level': 'easy'}
    big = make(account_user('방장2'), 10000, capacity=4)
    owner = sql(f"select host_uid from public.rooms where id = '{big}'")
    for level in ('easy', 'normal', 'hard'):
        as_user(owner, f"select public.add_room_bot('{big}', '{level}');")
    got = json.loads(start(owner, big))
    assert got['kind'] == 'bot' and got['bots'] == ['easy', 'normal', 'hard']
    assert wallet(host) == (1000000, 0) and wallet(owner) == (1000000, 0)


def test_섯다_좌석_표는_앱이_읽지_못한다():
    uid = new_user()
    assert err(uid, "select count(*) from public.seotda_seats;").startswith('ERROR:  permission denied')


if __name__ == '__main__':
    run_tests(globals())
