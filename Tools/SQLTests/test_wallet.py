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


if __name__ == '__main__':
    run_tests(globals())
