"""P17 판돈: 묶기, 판돈 방 참가, 방 엿보기, 정산."""
import json
from harness import (account_user, as_user, err, join, new_user, open_room, row, run_tests, sql, start_play)


def wallet(uid):
    w = row('wallets', f"uid = '{uid}'")
    return (w['balance'], w['held'])


def set_balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def open_err(host, stake, anonymous=False):
    return err(host, f"""insert into public.matches(code, host_uid, host_name, game, log, opening, stake)
        values ('{abs(hash(host)) % 1000000:06d}', '{host}', '방장', 'omok', '{{"rulesVersion":3,"moves":[]}}',
                '{{"round":1,"thrown":[false,false]}}', {stake});""", anonymous=anonymous)


def holds(mid):
    return sql(f"select coalesce(json_agg(json_build_array(seat, amount) order by seat), '[]') from public.stake_holds where match_id = '{mid}'")


def test_판돈_방을_만들면_방장의_판돈이_묶인다():
    host = account_user('방장임')
    mid, _ = open_room(host, stake=100000)
    assert wallet(host) == (900000, 100000)
    assert json.loads(holds(mid)) == [[0, 100000]]


def test_쓸_수_있는_돈보다_큰_판돈의_방은_만들_수_없다():
    host = account_user('가난함')
    set_balance(host, 40000)
    assert 'insufficient funds' in open_err(host, 50000)
    assert wallet(host) == (40000, 0)
    assert open_err(host, 10000) == 'OK'
    assert wallet(host) == (30000, 10000)


def test_목록에_없는_판돈은_거절한다():
    host = account_user('이상함')
    assert 'invalid stake' in open_err(host, 20000)
    assert 'invalid stake' in open_err(host, 0)
    assert wallet(host) == (1000000, 0)


def test_판돈은_만든_뒤_바꿀_수_없다():
    host = account_user('고정함')
    mid, _ = open_room(host, stake=100000)
    assert 'stake is fixed' in err(host, f"update public.matches set stake = 10000 where id = '{mid}';")
    assert 'stake is fixed' in err(host, f"update public.matches set stake = null where id = '{mid}';")


def test_대기_방을_지우거나_새_방을_만들면_묶인_돈이_풀린다():
    host = account_user('지움임')
    mid, _ = open_room(host, stake=500000)
    assert wallet(host) == (500000, 500000)
    assert err(host, f"delete from public.matches where id = '{mid}';") == 'OK'
    assert wallet(host) == (1000000, 0)
    assert sql(f"select count(*) from public.stake_holds where uid = '{host}'") == '0'


def test_참가하면_손님의_판돈이_묶이고_모자라면_거절한다():
    host = account_user('주인임'); guest = account_user('손님임'); poor = account_user('빈손임')
    mid, room = open_room(host, stake=100000)
    set_balance(poor, 50000)
    assert 'insufficient funds' in join(poor, room, stakes=True)
    assert wallet(poor) == (50000, 0)
    assert join(guest, room, stakes=True) == 'OK'
    assert wallet(guest) == (900000, 100000)
    assert json.loads(holds(mid)) == [[0, 100000], [1, 100000]]


def test_예전_앱은_판돈_방에_들어오지_못한다():
    host = account_user('새앱임'); guest = account_user('옛앱임')
    _, room = open_room(host, stake=10000)
    assert 'rules version mismatch' in join(guest, room)
    assert wallet(guest) == (1000000, 0)


def test_판돈_없는_방은_예전처럼_돈_없이_둔다():
    host = account_user('친선임'); guest = account_user('친구임'); other = account_user('또친구'); newapp = account_user('새앱손님')
    mid, room = open_room(host)
    assert join(guest, room) == 'OK'
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0)
    assert json.loads(holds(mid)) == []
    # 새 앱도 판돈 없는 방에는 돈 없이 들어간다.
    mid2, room2 = open_room(other)
    assert join(newapp, room2, stakes=True) == 'OK'
    assert wallet(newapp) == (1000000, 0) and json.loads(holds(mid2)) == []


def test_방_엿보기는_대기_방의_게임과_방장과_판돈만_보인다():
    host = account_user('엿봄임'); guest = account_user('보는임')
    mid, room = open_room(host, stake=50000)
    peek = json.loads(as_user(guest, f"select public.peek_room('{room}');"))
    assert peek == {'game': 'omok', 'hostName': sql(f"select public.account_display_name('{host}')"), 'stake': 50000}, peek
    m = row('matches', f"id = '{mid}'")
    assert m['status'] == 'waiting' and m['guest_uid'] is None
    assert 'room not found' in err(guest, "select public.peek_room('999999');")
    assert 'room not found' in err(host, f"select public.peek_room('{room}');")
    free_host = account_user('무료임')
    _, free_room = open_room(free_host)
    assert json.loads(as_user(guest, f"select public.peek_room('{free_room}');"))['stake'] is None


def test_다른_방에_참가하면_내_대기_방의_묶인_돈이_풀린다():
    host = account_user('큰방임'); guest = account_user('작은방')
    _, room = open_room(host, stake=100000)
    open_room(guest, stake=50000)
    assert wallet(guest) == (950000, 50000)
    assert join(guest, room, stakes=True) == 'OK'
    assert wallet(guest) == (900000, 100000)


def test_익명은_판돈_방을_만들지_못한다():
    anon = new_user(anonymous=True)
    assert 'account required' in open_err(anon, 10000, anonymous=True)


if __name__ == '__main__':
    run_tests(globals())
