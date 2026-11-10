"""P22a 돈 규칙: 보유금 기준(맞고 점당 × 100, 섯다 판돈 × 50, 그 밖 판돈), 모자란 사람의 추방과 알림, 판 멤버의 보유금 읽기."""
import json
from harness import *

VERSIONS = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1}'
OLD_22 = '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2}'
OMOK_LOG = '{"rulesVersion":3,"moves":[]}'


def create(game='omok', stake=10000, capacity=2, versions=VERSIONS, title='한 판'):
    snakes_map = "'gym'" if game == 'snakes' else 'null'
    v = 'null' if versions is None else f"'{versions}'::jsonb"
    return f"select public.create_room('{game}', '{title}', {stake}, {capacity}::smallint, null, {v}, {snakes_map});"


def make(host, game='omok', stake=10000, capacity=2, title='한 판'):
    return as_user(host, create(game, stake, capacity, title=title))


def join(uid, rid, versions=VERSIONS):
    return err(uid, f"select public.join_room('{rid}', null, true, '{versions}'::jsonb);")


def ready(uid, rid):
    return err(uid, f"select public.set_ready('{rid}', true);")


def start(uid, rid, log=OMOK_LOG):
    return json.loads(as_user(uid, f"select public.start_room('{rid}', '{log}'::jsonb)::text;"))


def start_err(uid, rid, log=OMOK_LOG):
    return err(uid, f"select public.start_room('{rid}', '{log}'::jsonb);")


def set_stake(uid, rid, stake):
    return err(uid, f"select public.set_room_stake('{rid}', {stake});")


def balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def wallet(uid):
    b, h = sql(f"select balance, held from public.wallets where uid = '{uid}'").split('|')
    return int(b), int(h)


def seats(rid):
    return json.loads(sql(f"select coalesce(json_agg(uid order by seat), '[]') from public.room_seats where room_id = '{rid}'"))


def room(rid):
    return row('rooms', f"id = '{rid}'")


def server(q):
    return sql("set yacht.clock = 'on'; set yacht.opening = 'on';\n" + q)


def minimum(game, stake):
    return int(sql(f"select public.stake_minimum('{game}', {stake})"))


# --- 1. 보유금 기준 -------------------------------------------------------------
def test_기준은_맞고_점당_100배_섯다_판돈_50배_그_밖은_판돈이다():
    assert [minimum('matgo', s) for s in (1000, 5000, 10000, 50000)] == [100000, 500000, 1000000, 5000000]
    assert [minimum('seotda', s) for s in (10000, 20000, 50000, 100000)] == [500000, 1000000, 2500000, 5000000]
    for game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'snakes'):
        assert [minimum(game, s) for s in (10000, 50000, 100000, 500000)] == [10000, 50000, 100000, 500000], game
    uid = account_user('앱이')
    assert err(uid, "select public.stake_minimum('matgo', 1000);").startswith('ERROR:  permission denied')


def test_모든_게임에서_기준보다_적으면_방을_만들지_못한다():
    host = account_user('방장')
    cases = [('omok', 10000, 2, 10000), ('yacht', 50000, 3, 50000), ('cuppong', 10000, 2, 10000), ('alkkagi', 100000, 2, 100000),
             ('archery', 10000, 4, 10000), ('snakes', 50000, 2, 50000), ('matgo', 1000, 2, 100000), ('matgo', 5000, 2, 500000),
             ('seotda', 10000, 2, 500000), ('seotda', 20000, 4, 1000000)]
    for game, stake, capacity, need in cases:
        balance(host, need - 1)
        assert 'insufficient funds' in err(host, create(game, stake, capacity)), (game, stake)
        assert sql(f"select count(*) from public.rooms where host_uid = '{host}'") == '0'
        balance(host, need)
        assert err(host, create(game, stake, capacity)) == 'OK', (game, stake)
        sql(f"delete from public.rooms where host_uid = '{host}';")


def test_모든_게임에서_기준보다_적으면_앉지_못하고_이미_앉은_사람은_다시_들어온다():
    for index, (game, stake, need) in enumerate([('omok', 50000, 50000), ('yacht', 10000, 10000), ('snakes', 100000, 100000),
                                                 ('matgo', 1000, 100000), ('seotda', 10000, 500000)]):
        host, guest = account_user(f'방장{index}'), account_user(f'손님{index}')
        rid = make(host, game, stake)
        balance(guest, need - 1)
        assert 'insufficient funds' in join(guest, rid), game
        assert seats(rid) == [host]
        balance(guest, need)
        assert join(guest, rid) == 'OK', game
        # 앉은 뒤 돈이 줄어도 다시 들어오는 갈래는 검사하지 않는다.
        balance(guest, 0)
        assert join(guest, rid) == 'OK', game
        assert seats(rid) == [host, guest]


def test_초대를_받아_앉을_때도_기준을_본다():
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, 'omok', 100000)
    as_user(host, f"select public.invite_to_room('{rid}', '{guest}');")
    invite = sql(f"select id from public.room_invites where to_uid = '{guest}'")
    balance(guest, 99999)
    assert 'insufficient funds' in err(guest, f"select public.respond_invite('{invite}', true, true, '{VERSIONS}'::jsonb);")
    balance(guest, 100000)
    assert err(guest, f"select public.respond_invite('{invite}', true, true, '{VERSIONS}'::jsonb);") == 'OK'


def test_예전_앱은_규칙_버전_거절을_먼저_받는다():
    host, old = account_user('방장'), account_user('빌드22')
    rid = make(host, 'matgo', 1000)
    balance(old, 0)
    assert 'rules version mismatch' in join(old, rid, OLD_22)
    assert 'rules version mismatch' in err(old, create('matgo', 1000, versions=OLD_22))
    # 아는 게임에서는 예전 앱도 지금 있는 돈 모자람 거절을 받는다.
    assert 'insufficient funds' in err(old, "select public.create_room('omok', '한 판', 10000, 2::smallint, null);")
    omok = make(host, 'omok', 10000)
    assert 'insufficient funds' in err(old, f"select public.join_room('{omok}', null);")


def test_방장은_자기_돈이_새_판돈의_기준보다_적으면_판돈을_바꾸지_못한다():
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, 'omok', 10000)
    assert join(guest, rid) == 'OK'
    balance(host, 99999)
    assert 'insufficient funds' in set_stake(host, rid, 100000)
    assert room(rid)['stake'] == 10000 and seats(rid) == [host, guest]
    assert set_stake(host, rid, 50000) == 'OK' and room(rid)['stake'] == 50000
    for game, low, high, need in (('matgo', 1000, 5000, 500000), ('seotda', 10000, 20000, 1000000)):
        h = account_user(f'{game}방장')
        r = make(h, game, low)
        balance(h, need - 1)
        assert 'insufficient funds' in set_stake(h, r, high), game
        balance(h, need)
        assert set_stake(h, r, high) == 'OK', game


def test_준비와_로비_거르기와_시작이_새_기준을_따른다():
    viewer = account_user('구경꾼')
    for index, (game, stake, need, log) in enumerate([('matgo', 1000, 100000, '{"rulesVersion":1}'),
                                                      ('seotda', 10000, 500000, '{"rulesVersion":1}'),
                                                      ('snakes', 50000, 50000, '{"rulesVersion":1}'),
                                                      ('omok', 50000, 50000, OMOK_LOG)]):
        host, guest = account_user(f'방장{index}'), account_user(f'손님{index}')
        rid = make(host, game, stake)
        assert join(guest, rid) == 'OK'
        balance(guest, need - 1)
        assert 'insufficient funds' in ready(guest, rid), game
        balance(guest, need)
        assert ready(guest, rid) == 'OK', game
        def listed(max_stake):
            return rid in [r['id'] for r in json.loads(as_user(viewer, f"select public.lobby_rooms('{game}', false, false, {max_stake});"))]
        assert not listed(need - 1) and listed(need) and listed('null'), game
        # 준비한 뒤 돈이 줄면 시작이 거절하고 아무것도 묶지 않는다.
        balance(guest, need - 1)
        assert 'insufficient funds' in start_err(host, rid, log), game
        assert wallet(guest) == (need - 1, 0) and wallet(host) == (1000000, 0) and room(rid)['status'] == 'waiting'
        balance(guest, need)
        assert start(host, rid, log)['kind'] == 'match', game
        hold = {'matgo': 100000, 'seotda': 500000}.get(game, stake)
        assert wallet(guest) == (need - hold, hold) and wallet(host) == (1000000 - hold, hold), game



if __name__ == '__main__':
    run_tests(globals())
