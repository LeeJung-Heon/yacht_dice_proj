"""P16a 작업 2: 익명 기록을 계정으로 옮기기와 Game Center 연결의 주인 규칙."""
import json
from harness import (account_user, as_user, err, join, new_user, open_room, row, run_tests, sql, start_play)


def begin(anon):
    return as_user(anon, 'select public.begin_account_transfer();', anonymous=True)


def complete(account, token):
    return json.loads(as_user(account, f"select public.complete_account_transfer('{token}');"))


def anon_with_history():
    """끝난 판(방장), 진행 중 시간 판(방장), Game Center 연결, 컵퐁 디자인, 푸시 토큰을 가진 익명 A와 상대 B."""
    a = new_user(anonymous=True); b = new_user(anonymous=True)
    sql(f"""set session_replication_role = replica;
    insert into public.matches(id, code, host_uid, guest_uid, host_name, guest_name, game, log, status, winner_seat, host_player, updated_at) values
      ('30000000-0000-0000-0000-000000000001', '300001', '{a}', '{b}', 'A', 'B', 'omok', '{{}}', 'finished', 0, 'G:a', '2026-01-01');
    set session_replication_role = origin;
    insert into public.profiles(player, uid, name) values ('G:a', '{a}', 'a');
    insert into public.cuppong_designs(owner_uid) values ('{a}');
    insert into public.device_tokens(uid, token) values ('{a}', 'tok-a');""")
    live, c = open_room(a)
    assert join(b, c) == 'OK'
    start_play(live, a, b)
    return a, b, live


def test_익명의_기록을_계정으로_옮기고_상대와_시각은_그대로다():
    a, b, live = anon_with_history()
    x = account_user('옮긴이')
    token = begin(a)
    summary = complete(x, token)
    assert summary == {'matches': 2, 'profiles': 1, 'designs': 1, 'tokens': 1}, summary
    done = row('matches', "id = '30000000-0000-0000-0000-000000000001'")
    assert done['host_uid'] == x and done['guest_uid'] == b and done['host_player'] == 'G:a'
    assert done['updated_at'].startswith('2026-01-01'), done['updated_at']
    assert row('matches', f"id = '{live}'")['host_uid'] == x
    assert row('profiles', "player = 'G:a'")['uid'] == x
    assert row('cuppong_designs', f"owner_uid = '{x}'") is not None
    assert row('device_tokens', "token = 'tok-a'")['uid'] == x
    # 옮긴 진행 중 판을 계정으로 이어 둔다.
    assert err(x, f"update public.matches set event_count = event_count + 1, turn_seat = 1 where id = '{live}';") == 'OK'


def test_표는_익명만_받고_한_번만_10분_안에_계정이_낸다():
    a = new_user(anonymous=True); x = account_user('계정임'); y = account_user('남의것')
    assert 'transfer invalid' in err(x, 'select public.begin_account_transfer();')
    token = begin(a)
    assert 'transfer invalid' in err(a, f"select public.complete_account_transfer('{token}');", anonymous=True)
    assert 'transfer invalid' in err(x, "select public.complete_account_transfer('00000000-0000-0000-0000-000000000000');")
    complete(x, token)
    assert 'transfer invalid' in err(y, f"select public.complete_account_transfer('{token}');")
    late = begin(a)
    sql(f"update public.account_transfers set expires_at = now() - interval '1 second' where token = '{late}';")
    assert 'transfer invalid' in err(x, f"select public.complete_account_transfer('{late}');")


def test_두_기기의_진행_중_판이_한_계정에_모이면_둘_다_두고_새_방은_막는다():
    x = account_user('두기기'); foe = account_user('맞수')
    mine, c = open_room(x)
    assert join(foe, c) == 'OK'
    start_play(mine, x, foe)
    a, b, live = anon_with_history()
    complete(x, begin(a))
    assert err(x, f"update public.matches set event_count = event_count + 1, turn_seat = 1 where id = '{mine}';") == 'OK'
    assert err(x, f"update public.matches set event_count = event_count + 1, turn_seat = 1 where id = '{live}';") == 'OK'
    r = as_user(x, f"insert into public.matches(code, host_uid, host_name, game, log, opening) values ('777777', '{x}', 'x', 'omok', '{{\"rulesVersion\":3,\"moves\":[]}}', '{{\"round\":1,\"thrown\":[false,false]}}');", ok=False)
    assert r.returncode and 'match in progress' in r.stderr, r.stderr


def test_계정에_디자인이_있으면_계정의_것을_남긴다():
    a = new_user(anonymous=True); x = account_user('디자인')
    sql(f"""insert into public.cuppong_designs(owner_uid, revision) values ('{a}', '11111111-1111-1111-1111-111111111111');
            insert into public.cuppong_designs(owner_uid, revision) values ('{x}', '22222222-2222-2222-2222-222222222222');""")
    summary = complete(x, begin(a))
    assert summary['designs'] == 0
    assert row('cuppong_designs', f"owner_uid = '{x}'")['revision'] == '22222222-2222-2222-2222-222222222222'
    assert row('cuppong_designs', f"owner_uid = '{a}'") is None


def link(uid, player, anonymous):
    return err(uid, f"select public.link_profile('{player}', 'gc');", anonymous=anonymous)


def test_계정에_이어진_Game_Center는_그_계정만_가진다():
    x = account_user('게임센터'); y = account_user('가로채기'); anon = new_user(anonymous=True)
    assert link(x, 'G:x', False) == 'OK'
    assert 'player is linked to another account' in link(anon, 'G:x', True)
    assert 'player is linked to another account' in link(y, 'G:x', False)
    assert link(x, 'G:x', False) == 'OK'
    assert row('profiles', "player = 'G:x'")['uid'] == x


def test_익명에_이어진_식별자는_옮기기로만_계정에_간다():
    a = new_user(anonymous=True); a2 = new_user(anonymous=True); x = account_user('주인임')
    assert link(a, 'G:a', True) == 'OK'
    assert 'player is linked to another account' in link(x, 'G:a', False)
    # 예전 앱을 지웠다 깐 익명끼리의 다시 잇기는 지금처럼 된다.
    # 이미 이어진 식별자는 다른 익명 세션도 다시 잇지 못한다. 남의 식별자를 익명으로 잇고 옮겨 가로채는 길을 막는다(Claude 결정, 사용자 권장안).
    assert 'player is linked to another account' in link(a2, 'G:a', True)
    assert row('profiles', "player = 'G:a'")['uid'] == a
    assert link(a, 'G:a', True) == 'OK'
    assert link(x, 'G:new', False) == 'OK'


def void_match(host, guest, code_):
    """P15 시계가 무효로 끝낸 판(status abandoned, clock 있음)."""
    sql(f"""set session_replication_role = replica;
    insert into public.matches(code, host_uid, guest_uid, host_name, guest_name, game, log, status, clock, end_reason)
      values ('{code_}', '{host}', '{guest}', 'h', 'g', 'omok', '{{}}', 'abandoned', '{{"end":{{"reason":"void","winner":null}}}}', 'void');""")


def test_무효로_끝난_판이_있어도_옮긴다():
    a = new_user(anonymous=True); b = new_user(anonymous=True); x = account_user('무효판')
    void_match(a, b, '810001')
    summary = complete(x, begin(a))
    assert summary['matches'] == 1, summary
    assert row('matches', "code = '810001'")['host_uid'] == x


def test_양쪽에_대기_방이_있으면_익명의_대기_방은_닫고_옮긴다():
    a = new_user(anonymous=True); x = account_user('대기방들')
    open_room(a, room_code='820001'); open_room(x, room_code='820002')
    summary = complete(x, begin(a))
    assert summary['matches'] == 0, summary
    assert row('matches', "code = '820001'") is None
    assert row('matches', "code = '820002'")['host_uid'] == x


if __name__ == '__main__':
    run_tests(globals())
