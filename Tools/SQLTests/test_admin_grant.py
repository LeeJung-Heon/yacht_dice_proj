"""P22 관리자 지급: 번호(와 닉네임)로 계정을 찾아 돈을 넣고 내역에 'grant'로 남긴다. 앱 역할은 부를 수 없다."""
import json
from harness import (account_user, as_user, err, run_tests, sql)


def tag_of(uid):
    return int(sql(f"select tag from public.accounts where uid = '{uid}'"))


def nickname_of(uid):
    return sql(f"select nickname from public.accounts where uid = '{uid}'")


def balance(uid):
    return int(sql(f"select balance from public.wallets where uid = '{uid}'"))


def grant(tag, amount, nickname=None):
    nick = f", '{nickname}'" if nickname else ''
    return json.loads(sql(f"select public.admin_grant({tag}, {amount}{nick});"))


def grant_error(tag, amount, nickname=None):
    nick = f", '{nickname}'" if nickname else ''
    try:
        sql(f"select public.admin_grant({tag}, {amount}{nick});")
    except Exception as e:  # noqa: BLE001
        return str(e)
    return None


def test_번호로_찾아_돈을_넣고_관리자_지급으로_남긴다():
    me = account_user('지급받음')
    before = balance(me)
    out = grant(tag_of(me), 1000000)
    assert out['uid'] == me and out['amount'] == 1000000 and out['balance'] == before + 1000000, out
    assert balance(me) == before + 1000000
    last = json.loads(sql(f"select row_to_json(e) from public.wallet_entries e where uid = '{me}' order by id desc limit 1"))
    assert last['kind'] == 'grant' and last['amount'] == 1000000, last
    assert last['balance_after'] == before + 1000000, last


def test_같은_번호가_둘이면_닉네임이_있어야_한다():
    a = account_user('같은번호가')
    b = account_user('같은번호나')
    tag = tag_of(a)
    sql(f"update public.accounts set tag = {tag} where uid = '{b}'")
    assert 'ambiguous tag' in (grant_error(tag, 5000) or '')
    before = balance(b)
    out = grant(tag, 5000, nickname_of(b))
    assert out['uid'] == b and balance(b) == before + 5000, out


def test_없는_계정과_잘못된_금액은_거절한다():
    me = account_user('금액검사')
    assert 'account not found' in (grant_error(tag_of(me), 5000, '없는닉네임') or '')
    assert 'invalid amount' in (grant_error(tag_of(me), 0) or '')
    assert 'invalid amount' in (grant_error(tag_of(me), -100) or '')
    assert 'invalid amount' in (grant_error(tag_of(me), 100000001) or '')


def test_컴퓨터_보상_하루_상한에_들지_않는다():
    me = account_user('상한분리')
    grant(tag_of(me), 300000)
    status = json.loads(as_user(me, 'select public.wallet_status();'))
    assert status['botToday'] == 0, status


def test_앱_역할은_부를_수_없다():
    me = account_user('앱에서부름')
    message = err(me, f"select public.admin_grant({tag_of(me)}, 1000000);")
    assert 'permission denied' in message, message


def test_운영_확인_SQL이_기대_줄을_낸다():
    import os
    here = os.path.dirname(os.path.abspath(__file__))
    q = open(os.path.join(here, 'prodcheck', 'admin_grant.sql')).read()
    assert sql(q) == 'RESULT 1:f,f 2:t/t 3:t/t', sql(q)


if __name__ == '__main__':
    run_tests(globals())
