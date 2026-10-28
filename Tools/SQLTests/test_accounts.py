"""P16a 작업 1: 계정 표와 닉네임·번호 규칙."""
import re
from harness import as_user, err, new_user, row, run_tests, sql


def account(uid):
    return row('accounts', f"uid = '{uid}'")


def test_익명은_계정을_만들_수_없고_계정은_한_번만_만든다():
    anon = new_user(anonymous=True)
    assert 'account required' in err(anon, 'select public.ensure_account();', anonymous=True)
    me = new_user()
    as_user(me, 'select public.ensure_account();')
    as_user(me, 'select public.ensure_account();')
    assert sql(f"select count(*) from public.accounts where uid = '{me}'") == '1'
    assert 0 <= account(me)['avatar_style'] <= 7


def test_닉네임은_한글_영문_숫자_2에서_10자다():
    me = new_user(); as_user(me, 'select public.ensure_account();')
    for bad in ['가', '가나다라마바사아자차카', 'a b', '주사위!', '']:
        assert 'invalid nickname' in err(me, f"select public.set_nickname('{bad}');"), bad
    assert err(me, "select public.set_nickname('Dice7');") == 'OK'


def test_금칙어를_품은_닉네임은_받지_않는다():
    me = new_user(); as_user(me, 'select public.ensure_account();')
    for bad in ['나는관리자', 'FUCKdice', '탈퇴한사람']:
        assert 'banned nickname' in err(me, f"select public.set_nickname('{bad}');"), bad


def test_처음_정하면_번호를_주고_표시_이름은_네_자리다():
    me = new_user(); as_user(me, 'select public.ensure_account();')
    as_user(me, "select public.set_nickname('주사위');")
    a = account(me)
    assert 1 <= a['tag'] <= 9999 and a['nickname'] == '주사위'
    name = sql(f"select public.account_display_name('{me}')")
    assert re.fullmatch(r'주사위#\d{4}', name) and int(name[-4:]) == a['tag'], name
    other = new_user(); as_user(other, 'select public.ensure_account();')
    assert sql(f"select coalesce(public.account_display_name('{other}'), 'NULL')") == 'NULL'


def test_닉네임은_하루에_한_번_바꾸고_번호는_그대로다():
    me = new_user(); as_user(me, 'select public.ensure_account();')
    as_user(me, "select public.set_nickname('주사위');")
    tag = account(me)['tag']
    assert 'nickname cooldown' not in err(me, "select public.set_nickname('윷놀이');")
    assert 'nickname cooldown' in err(me, "select public.set_nickname('바둑');")
    sql(f"update public.accounts set nickname_changed_at = now() - interval '25 hours' where uid = '{me}';")
    assert err(me, "select public.set_nickname('바둑');") == 'OK'
    assert account(me)['tag'] == tag and account(me)['nickname'] == '바둑'


def test_새_닉네임에_같은_번호가_있으면_바꿀_수_없다():
    a = new_user(); b = new_user()
    for u in (a, b):
        as_user(u, 'select public.ensure_account();')
    as_user(a, "select public.set_nickname('하나');")
    as_user(b, "select public.set_nickname('둘째');")
    sql(f"update public.accounts set tag = 7 where uid in ('{a}', '{b}');")
    assert 'nickname taken' in err(b, "select public.set_nickname('하나');")


def test_한_닉네임의_번호가_다_차면_더_만들_수_없다():
    # 번호 9998개를 미리 채워 두면 다음 한 사람이 마지막 번호를 받고 그다음은 막힌다.
    sql("""with u as (insert into auth.users(id) select gen_random_uuid() from generate_series(1, 9998) returning id)
           insert into public.accounts(uid, nickname, tag) select id, '셋째', row_number() over () from u;""")
    users = [new_user() for _ in range(2)]
    for u in users:
        as_user(u, 'select public.ensure_account();')
    assert err(users[0], "select public.set_nickname('셋째');") == 'OK'
    assert row('accounts', f"uid = '{users[0]}'")['tag'] == 9999
    assert 'nickname full' in err(users[1], "select public.set_nickname('셋째');")


def test_계정_표는_직접_쓸_수_없고_모두_읽을_수_있다():
    me = new_user(); other = new_user()
    for u in (me, other):
        as_user(u, 'select public.ensure_account();')
    as_user(other, "select public.set_nickname('남궁');")
    assert err(me, f"update public.accounts set nickname = '해킹' where uid = '{me}';") == 'OK'
    assert account(me)['nickname'] is None  # 쓰기 정책이 없어 0행이 바뀐다
    assert err(me, f"insert into public.accounts(uid, avatar_style) values ('{new_user()}', 0);") != 'OK'
    assert as_user(me, f"select nickname from public.accounts where uid = '{other}';") == '남궁'


def test_Apple_신원이_없는_로그인은_계정이_아니다():
    email = new_user(provider='email')
    assert 'account required' in err(email, 'select public.ensure_account();')
    assert 'account required' in err(email, "select public.set_nickname('메일사람');")


if __name__ == '__main__':
    run_tests(globals())
