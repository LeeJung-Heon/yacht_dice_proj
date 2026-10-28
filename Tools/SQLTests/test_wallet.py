"""P17 지갑: 시작 금액, 출석, 컴퓨터 보상."""
import json, uuid
from harness import (account_user, as_user, err, new_user, row, run_tests, sql)


def status(uid):
    return json.loads(as_user(uid, 'select public.wallet_status();'))


def entries(uid):
    out = sql(f"select coalesce(json_agg(e order by e.id), '[]') from public.wallet_entries e where uid = '{uid}'")
    return json.loads(out)


def test_새_계정과_기존_계정이_100만_원으로_시작한다():
    me = account_user('지갑임')
    s = status(me)
    assert (s['balance'], s['held'], s['attendanceToday'], s['botToday'], s['botCap']) == (1000000, 0, False, 0, 500000), s
    assert [(e['kind'], e['amount'], e['balance_after']) for e in entries(me)] == [('start', 1000000, 1000000)]
    # 지갑이 생기기 전에 있던 계정은 마이그레이션의 채우기로 한 번만 받는다.
    old = new_user()
    sql(f"set session_replication_role = replica; insert into public.accounts(uid) values ('{old}'); set session_replication_role = origin;")
    assert row('wallets', f"uid = '{old}'") is None
    sql('select public.wallet_backfill();'); sql('select public.wallet_backfill();')
    assert status(old)['balance'] == 1000000
    assert len(entries(old)) == 1


def test_익명과_신원_없는_사용자는_지갑이_없다():
    anon = new_user(anonymous=True)
    assert 'account required' in err(anon, 'select public.wallet_status();', anonymous=True)
    email = new_user(provider=None)
    assert 'account required' in err(email, 'select public.wallet_status();')


def test_다른_사람의_내역은_읽지_못한다():
    me = account_user('나에요'); you = account_user('너에요')
    assert as_user(you, f"select count(*) from public.wallet_entries where uid = '{me}';") == '0'
    assert as_user(you, f"select count(*) from public.wallets where uid = '{me}';") == '0'
    assert as_user(me, f"select count(*) from public.wallet_entries where uid = '{me}';") == '1'
    assert as_user(me, f"select balance from public.wallets where uid = '{me}';") == '1000000'


def test_앱은_지갑과_내역을_직접_쓰지_못한다():
    me = account_user('쓰기임')
    assert err(me, f"update public.wallets set balance = 9999999 where uid = '{me}';") != 'OK' or status(me)['balance'] == 1000000
    assert status(me)['balance'] == 1000000
    assert err(me, f"insert into public.wallet_entries(uid, amount, balance_after, kind) values ('{me}', 1, 1, 'start');") != 'OK'
    assert 'permission denied' in err(me, f"select public.wallet_credit('{me}', 100, 'start');")


def attend(uid):
    return json.loads(as_user(uid, 'select public.claim_attendance();'))


def test_출석은_하루에_한_번_10만_원이다():
    me = account_user('출석함')
    first = attend(me)
    assert (first['claimed'], first['balance'], first['attendanceToday']) == (True, 1100000, True), first
    again = attend(me)
    assert (again['claimed'], again['balance']) == (False, 1100000), again
    assert status(me)['attendanceToday'] is True
    assert [(e['kind'], e['amount']) for e in entries(me)] == [('start', 1000000), ('attendance', 100000)]


def test_어제_받았으면_오늘_또_받는다():
    me = account_user('어제옴')
    sql(f"insert into public.attendance(uid, day) values ('{me}', public.kst_today() - 1);")
    assert status(me)['attendanceToday'] is False
    assert attend(me)['claimed'] is True


def test_출석은_계정만_받는다():
    anon = new_user(anonymous=True)
    assert 'account required' in err(anon, 'select public.claim_attendance();', anonymous=True)


def ticket(uid, game='omok', level='normal', ago_seconds=600):
    t = as_user(uid, f"select public.start_bot_game('{game}', '{level}');")
    # 최소 진행 시간을 지난 것처럼 발급 시각을 당긴다.
    sql(f"update public.bot_tickets set issued_at = now() - interval '{ago_seconds} seconds' where id = '{t}';")
    return t


def claim(uid, t):
    return json.loads(as_user(uid, f"select public.claim_bot_reward('{t}');"))


def test_컴퓨터를_이기면_난이도별_보상을_받는다():
    me = account_user('보상임')
    paid = [claim(me, ticket(me, level=l))['paid'] for l in ('easy', 'normal', 'hard')]
    assert paid == [5000, 15000, 40000], paid
    last = [e for e in entries(me) if e['kind'] == 'bot'][-1]
    assert (last['amount'], last['game'], last['level']) == (40000, 'omok', 'hard')
    s = status(me)
    assert (s['balance'], s['botToday']) == (1060000, 60000), s


def test_같은_표로_두_번_받지_못한다():
    me = account_user('두번임')
    t = ticket(me)
    claim(me, t)
    assert 'invalid ticket' in err(me, f"select public.claim_bot_reward('{t}');")
    assert status(me)['balance'] == 1015000


def test_남의_표와_24시간_지난_표는_쓸_수_없다():
    me = account_user('내표임'); you = account_user('남표임')
    t = ticket(me)
    assert 'invalid ticket' in err(you, f"select public.claim_bot_reward('{t}');")
    old = ticket(me, ago_seconds=25 * 3600)
    assert 'invalid ticket' in err(me, f"select public.claim_bot_reward('{old}');")
    assert 'invalid ticket' in err(me, f"select public.claim_bot_reward('{uuid.uuid4()}');")
    assert err(me, "select public.start_bot_game('chess', 'easy');") != 'OK'
    assert err(me, "select public.start_bot_game('omok', 'expert');") != 'OK'


def test_최소_진행_시간_전에는_받지_못한다():
    me = account_user('빨리임')
    t = ticket(me, game='yacht', ago_seconds=30)
    assert 'too early' in err(me, f"select public.claim_bot_reward('{t}');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '61 seconds' where id = '{t}';")
    assert claim(me, t)['paid'] == 15000


def test_하루_상한을_넘으면_남은_만큼만_받고_차면_0원이다():
    me = account_user('상한임')
    sql(f"insert into public.wallet_entries(uid, amount, balance_after, kind, game, level) values ('{me}', 485000, 1485000, 'bot', 'omok', 'hard');")
    sql(f"update public.wallets set balance = 1485000 where uid = '{me}';")
    r = claim(me, ticket(me, level='hard'))
    assert (r['paid'], r['today'], r['cap'], r['balance']) == (15000, 500000, 500000, 1500000), r
    r = claim(me, ticket(me, level='hard'))
    assert (r['paid'], r['today']) == (0, 500000), r
    assert sum(1 for e in entries(me) if e['kind'] == 'bot' and e['amount'] == 0) == 0


def test_로그인하지_않으면_표를_받지_못한다():
    anon = new_user(anonymous=True)
    assert 'account required' in err(anon, "select public.start_bot_game('omok', 'easy');", anonymous=True)


if __name__ == '__main__':
    run_tests(globals())
