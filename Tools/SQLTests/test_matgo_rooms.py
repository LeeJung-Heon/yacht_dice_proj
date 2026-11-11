"""P19b 맞고 방: 점당 1천~5만 원, 앉기·준비·시작에 점당 × 100(P22a에서 × 20을 올렸다), 묶음 점당 × 100, 예전 앱 막기."""
import json
from harness import *

# 새 앱과 빌드 22가 보내는 게임별 규칙 버전.
NEW = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1}'
OLD = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2}'


def create(host, stake=1000, game='matgo', capacity=2, versions=NEW):
    v = 'null' if versions is None else f"'{versions}'::jsonb"
    return f"select public.create_room('{game}', '한 판', {stake}, {capacity}::smallint, null, {v});"


def make(host, stake=1000, game='matgo', versions=NEW):
    return as_user(host, create(host, stake, game, versions=versions))


def join(uid, rid, versions=NEW):
    if versions is None:
        return err(uid, f"select public.join_room('{rid}', null);")
    return err(uid, f"select public.join_room('{rid}', null, true, '{versions}'::jsonb);")


def ready(uid, rid):
    return err(uid, f"select public.set_ready('{rid}', true);")


def start(uid, rid):
    return as_user(uid, f"""select public.start_room('{rid}', '{{"rulesVersion":1}}'::jsonb)::text;""")


def balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def wallet(uid):
    b, h = sql(f"select balance, held from public.wallets where uid = '{uid}'").split('|')
    return int(b), int(h)


def pair(stake=1000):
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, stake)
    assert join(guest, rid) == 'OK'
    return rid, host, guest


def test_맞고_방은_점당_넷만_되고_인원은_2다():
    host = account_user('방장')
    balance(host, 5000000)
    for stake in (1000, 5000, 10000, 50000):
        assert err(host, create(host, stake)) == 'OK', stake
    for stake in (100000, 500000, 2000):
        assert 'invalid stake' in err(host, create(host, stake)), stake
    assert 'invalid capacity' in err(host, create(host, 1000, capacity=3))
    assert 'invalid stake' in err(host, create(host, 1000, game='omok'))
    assert err(host, create(host, 10000, game='omok')) == 'OK'
    rid = make(host, 5000)
    assert row('rooms', f"id = '{rid}'")['stake'] == 5000
    assert 'invalid stake' in err(host, f"select public.set_room_stake('{rid}', 100000);")
    assert err(host, f"select public.set_room_stake('{rid}', 50000);") == 'OK'


def test_점당_100배가_없으면_만들기_앉기_준비를_못한다():
    host, guest = account_user('방장'), account_user('손님')
    balance(host, 99999)
    assert 'insufficient funds' in err(host, create(host, 1000))
    balance(host, 100000)
    rid = make(host, 1000)
    balance(guest, 99999)
    assert 'insufficient funds' in join(guest, rid)
    balance(guest, 100000)
    assert join(guest, rid) == 'OK'
    assert ready(guest, rid) == 'OK'
    balance(guest, 99999)
    assert 'insufficient funds' in ready(guest, rid)
    other = account_user('오목')
    balance(other, 10000)
    assert err(other, create(other, 10000, game='omok')) == 'OK'


def test_로비_거르기는_맞고에서_점당_100배로_본다():
    a, b, viewer = account_user('작은방장'), account_user('큰방장'), account_user('구경꾼')
    small, big = make(a, 1000), make(b, 5000)
    def ids(max_stake):
        return [r['id'] for r in json.loads(as_user(viewer, f"select public.lobby_rooms('matgo', false, false, {max_stake});"))]
    assert ids(99999) == [] and ids(100000) == [small]
    assert sorted(ids(500000)) == sorted([small, big])
    assert sorted(ids('null')) == sorted([small, big])


def test_맞고_규칙_버전이_없는_앱은_맞고_방에_앉지_못한다():
    host, old, older, fresh = account_user('방장'), account_user('빌드22'), account_user('빌드20'), account_user('새앱')
    rid = make(host, 1000)
    assert 'rules version mismatch' in join(old, rid, OLD)
    assert 'rules version mismatch' in join(older, rid, None)
    assert 'rules version mismatch' in err(old, create(old, 1000, versions=OLD))
    as_user(host, f"select public.invite_to_room('{rid}', '{old}');")
    invite = sql(f"select id from public.room_invites where to_uid = '{old}'")
    assert 'rules version mismatch' in err(old, f"select public.respond_invite('{invite}', true, true, '{OLD}'::jsonb);")
    assert 'rules version mismatch' in err(old, f"select public.respond_invite('{invite}', true);")
    assert join(fresh, rid) == 'OK'
    omok = make(account_user('오목방'), 10000, game='omok', versions=OLD)
    assert join(old, omok, OLD) == 'OK'


def test_인자_없는_초대_목록에는_맞고가_없다():
    h1, h2, guest = account_user('맞고방'), account_user('오목방'), account_user('손님')
    matgo = make(h1, 1000)
    omok = make(h2, 10000, game='omok')
    as_user(h1, f"select public.invite_to_room('{matgo}', '{guest}');")
    as_user(h2, f"select public.invite_to_room('{omok}', '{guest}');")
    old = [i['roomId'] for i in json.loads(as_user(guest, "select public.my_invites();"))]
    new = [i['roomId'] for i in json.loads(as_user(guest, "select public.my_invites(true);"))]
    assert old == [omok]
    assert sorted(new) == sorted([matgo, omok])


def test_start_rechecks_balance():
    rid, host, guest = pair(1000)
    assert ready(guest, rid) == 'OK'
    balance(guest, 99000)
    assert 'insufficient funds' in err(host, f"""select public.start_room('{rid}', '{{"rulesVersion":1}}'::jsonb);""")
    assert wallet(guest) == (99000, 0) and wallet(host) == (1000000, 0)
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'
    balance(guest, 150000)
    started = json.loads(start(host, rid))
    m = started['match']
    assert started['kind'] == 'match' and m['game'] == 'matgo' and m['stake'] == 1000
    assert m['log'] == {'rulesVersion': 1} and m['status'] == 'playing' and m['guest_uid'] == guest
    assert wallet(guest) == (50000, 100000) and wallet(host) == (900000, 100000)


def test_점당_100배까지만_묶는다():
    rid, host, guest = pair(5000)
    assert ready(guest, rid) == 'OK'
    balance(guest, 700000)
    start(host, rid)
    assert wallet(host) == (500000, 500000) and wallet(guest) == (200000, 500000)


def test_컴퓨터_자리_맞고_방은_기기_판이고_돈을_묶지_않는다():
    host = account_user('방장')
    rid = make(host, 1000)
    as_user(host, f"select public.add_room_bot('{rid}', 'easy');")
    started = json.loads(start(host, rid))
    assert started == {'kind': 'bot', 'level': 'easy'}
    assert wallet(host) == (1000000, 0)


if __name__ == '__main__':
    run_tests(globals())
