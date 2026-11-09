"""P16b 작업 1: 사진·차단·신고 자동 가림·관리자 처리·계정 삭제 준비."""
import base64, json
from harness import (account_user, as_user, err, join, new_user, open_room, row, run_tests, sql, start_play)

JPEG = base64.b64encode(b'\xff\xd8\xff\xe0' + b'0' * 200).decode()


def photo_visible(viewer, owner, anonymous=False):
    return as_user(viewer, f"select count(*) from public.account_photos where uid = '{owner}';", anonymous=anonymous) == '1'


def report(reporter, target, kind):
    return err(reporter, f"select public.report_account('{target}', '{kind}', '사유');")


def admin():
    uid = account_user('관리인')
    sql(f"insert into public.app_admins(uid) values ('{uid}');")
    return uid


def test_사진은_계정이_올리고_로그인한_계정만_읽는다():
    me = account_user('사진임'); you = account_user('보는이'); anon = new_user(anonymous=True)
    assert err(me, f"select public.set_photo('{JPEG}');") == 'OK'
    assert photo_visible(you, me) and photo_visible(me, me)
    assert not photo_visible(anon, me, anonymous=True)
    assert 'invalid photo' in err(me, "select public.set_photo('" + base64.b64encode(b'GIF89a' + b'0' * 50).decode() + "');")
    big = base64.b64encode(b'\xff\xd8\xff\xe0' + b'0' * 70000).decode()
    assert 'invalid photo' in err(me, f"select public.set_photo('{big}');")
    assert err(me, 'select public.set_photo(null);') == 'OK'
    assert not photo_visible(you, me)


def test_세_사람이_사진을_신고하면_모두에게_가리고_사진과_닉네임_변경을_막는다():
    target = account_user('신고됨'); as_user(target, f"select public.set_photo('{JPEG}');")
    viewer = account_user('구경꾼')
    reporters = [account_user(f'신고자{i}') for i in range(3)]
    assert report(reporters[0], target, 'photo') == 'OK'
    assert report(reporters[0], target, 'photo') == 'OK'  # 같은 사람의 두 번째는 세지 않는다
    assert report(reporters[1], target, 'photo') == 'OK'
    assert photo_visible(viewer, target)
    assert report(reporters[2], target, 'photo') == 'OK'
    assert not photo_visible(viewer, target)
    assert photo_visible(target, target)
    a = row('accounts', f"uid = '{target}'")
    assert a['photo_hidden'] and a['moderation_hold']
    assert 'moderation hold' in err(target, f"select public.set_photo('{JPEG}');")
    sql(f"update public.accounts set nickname_changed_at = now() - interval '2 days' where uid = '{target}';")
    assert 'moderation hold' in err(target, "select public.set_nickname('새이름');")
    assert 'invalid report' in err(target, f"select public.report_account('{target}', 'photo', null);")
    assert 'invalid report' in err(viewer, f"select public.report_account('{target}', 'weird', null);")


def test_닉네임_신고_셋이면_플레이어_번호로_보이고_기타는_가리지_않는다():
    target = account_user('나쁜이름'); tag = row('accounts', f"uid = '{target}'")['tag']
    for i in range(3):
        report(account_user(f'닉신고{i}'), target, 'nickname')
    assert sql(f"select public.account_display_name('{target}')") == f'플레이어#{tag:04d}'
    other = account_user('기타대상')
    for i in range(3):
        report(account_user(f'기타신고{i}'), other, 'other')
    assert not row('accounts', f"uid = '{other}'")['moderation_hold']


def test_신고는_관리자에게_웹훅을_보낸다():
    target = account_user('웹훅대상')
    report(account_user('웹훅신고'), target, 'photo')
    body = json.loads(sql("select body from net.calls order by id desc limit 1"))
    assert body['table'] == 'reports' and body['record']['target'] == target, body


def test_차단하면_사진과_컵퐁_디자인을_못_보고_서로의_방에_못_들어가며_풀면_된다():
    a = account_user('차단자'); b = account_user('차단됨')
    as_user(b, f"select public.set_photo('{JPEG}');")
    sql(f"insert into public.cuppong_designs(owner_uid) values ('{b}');")
    sql(f"""set session_replication_role = replica;
    insert into public.matches(code, host_uid, guest_uid, host_name, guest_name, game, log, status) values ('500001', '{a}', '{b}', 'a', 'b', 'cuppong', '{{}}', 'finished');""")
    assert as_user(a, f"select count(*) from public.cuppong_designs where owner_uid = '{b}';") == '1'
    assert err(a, f"insert into public.blocks(blocker, blocked) values ('{a}', '{b}');") == 'OK'
    assert not photo_visible(a, b)
    assert as_user(a, f"select count(*) from public.cuppong_designs where owner_uid = '{b}';") == '0'
    _, c = open_room(a)
    assert 'room not found' in join(b, c)
    sql(f"delete from public.matches where host_uid = '{a}' and status = 'waiting';")
    _, c2 = open_room(b)
    assert 'room not found' in join(a, c2)
    assert err(a, f"delete from public.blocks where blocked = '{b}';") == 'OK'
    assert photo_visible(a, b)
    assert join(a, c2) == 'OK'


def test_관리자만_신고를_보고_처리한다():
    boss = admin(); nobody = account_user('보통사람')
    target = account_user('처리대상'); as_user(target, f"select public.set_photo('{JPEG}');")
    for i in range(3):
        report(account_user(f'처리신고{i}'), target, 'photo')
    assert 'not admin' in err(nobody, 'select public.admin_reports();')
    assert 'not admin' in err(nobody, f"select public.admin_resolve('{target}', 'restore');")
    reports = json.loads(as_user(boss, 'select public.admin_reports();'))
    assert any(r['target'] == target and r['kind'] == 'photo' and r['count'] == 3 for r in reports), reports
    assert as_user(boss, 'select public.am_i_admin();') == 't' and as_user(nobody, 'select public.am_i_admin();') == 'f'
    as_user(boss, f"select public.admin_resolve('{target}', 'restore');")
    a = row('accounts', f"uid = '{target}'")
    assert not a['photo_hidden'] and not a['moderation_hold']
    assert sql(f"select count(*) from public.reports where target = '{target}' and resolved_at is null") == '0'
    as_user(boss, f"select public.admin_resolve('{target}', 'remove_photo');")
    assert sql(f"select count(*) from public.account_photos where uid = '{target}'") == '0'
    as_user(boss, f"select public.admin_resolve('{target}', 'reset_nickname');")
    r = as_user(target, f"insert into public.matches(code, host_uid, host_name, game, log) values ('600001', '{target}', 'x', 'omok', '{{\"rulesVersion\":3,\"moves\":[]}}');", ok=False)
    assert r.returncode and 'nickname required' in r.stderr, r.stderr
    as_user(target, "select public.set_nickname('다시정함');")
    as_user(boss, f"select public.admin_resolve('{target}', 'suspend');")
    r = as_user(target, f"insert into public.matches(code, host_uid, host_name, game, log) values ('600002', '{target}', 'x', 'omok', '{{\"rulesVersion\":3,\"moves\":[]}}');", ok=False)
    assert r.returncode and 'account suspended' in r.stderr, r.stderr
    host = account_user('정지방장'); _, c = open_room(host)
    assert 'account suspended' in join(target, c)
    as_user(boss, f"select public.admin_resolve('{target}', 'unsuspend');")
    assert join(target, c) == 'OK'


def test_삭제_준비는_좌석을_유령으로_바꾸고_상대_전적과_시각을_지킨다():
    x = account_user('떠나는이'); foe = account_user('남는이'); ghost = new_user()
    sql(f"""set session_replication_role = replica;
    insert into public.matches(id, code, host_uid, guest_uid, host_name, guest_name, game, log, status, winner_seat, host_player, updated_at) values
      ('70000000-0000-0000-0000-000000000001', '700001', '{x}', '{foe}', 'x', 'f', 'omok', '{{}}', 'finished', 0, 'G:x', '2026-01-01'),
      ('70000000-0000-0000-0000-000000000002', '700002', '{foe}', '{x}', 'f', 'x', 'omok', '{{}}', 'finished', 0, null, '2026-01-02');
    set session_replication_role = origin;
    insert into public.profiles(player, uid, name) values ('G:x', '{x}', 'x');
    insert into public.cuppong_designs(owner_uid) values ('{x}');
    insert into public.device_tokens(uid, token) values ('{x}', 'tok-x');""")
    as_user(x, f"select public.set_photo('{JPEG}');")
    live, c = open_room(x); assert join(foe, c) == 'OK'; start_play(live, x, foe)
    sql(f"insert into public.blocks(blocker, blocked) values ('{x}', '{foe}');")
    before = sql(f"""select set_config('request.jwt.claims', '{{"sub":"{foe}","role":"authenticated","is_anonymous":false}}', false);
                    set role authenticated; select wins || '|' || losses from public.account_records where uid = '{foe}' and game = 'omok';""").splitlines()[-1]
    r = as_user(x, f"select public.prepare_account_deletion('{x}', '{ghost}');", ok=False)
    assert r.returncode and 'permission denied' in r.stderr, r.stderr
    sql(f"set role service_role; select public.prepare_account_deletion('{x}', '{ghost}');")
    first = row('matches', "id = '70000000-0000-0000-0000-000000000001'")
    assert first['host_uid'] == ghost and first['host_name'] == '탈퇴한 사용자' and first['host_player'] is None
    assert first['updated_at'].startswith('2026-01-01')
    second = row('matches', "id = '70000000-0000-0000-0000-000000000002'")
    assert second['guest_uid'] == ghost and second['guest_name'] == '탈퇴한 사용자'
    ended = row('matches', f"id = '{live}'")
    assert ended['status'] == 'finished' and ended['winner_seat'] == 1 and ended['end_reason'] == 'away' and ended['host_uid'] == ghost, ended
    for table, col in [('profiles', 'uid'), ('cuppong_designs', 'owner_uid'), ('device_tokens', 'uid'), ('blocks', 'blocker'), ('account_photos', 'uid')]:
        assert sql(f"select count(*) from public.{table} where {col} = '{x}'") == '0', table
    assert sql(f"delete from auth.users where id = '{x}'; select count(*) from public.matches where '{ghost}' in (host_uid, guest_uid);").splitlines()[-1] == '3'
    after = sql(f"""select set_config('request.jwt.claims', '{{"sub":"{foe}","role":"authenticated","is_anonymous":false}}', false);
                   set role authenticated; select wins || '|' || losses from public.account_records where uid = '{foe}' and game = 'omok';""").splitlines()[-1]
    # 진행 중이던 판은 남는 사람의 승으로 하나 늘고, 끝나 있던 두 판은 그대로다.
    bw, bl = map(int, before.split('|')); aw, al = map(int, after.split('|'))
    assert (aw, al) == (bw + 1, bl), (before, after)


def test_무효로_끝난_판이_있어도_삭제를_준비한다():
    x = account_user('무효떠남'); foe = account_user('무효남음'); ghost = new_user(provider=None)
    sql(f"""set session_replication_role = replica;
    insert into public.matches(code, host_uid, guest_uid, host_name, guest_name, game, log, status, clock, end_reason)
      values ('830001', '{x}', '{foe}', 'x', 'f', 'omok', '{{}}', 'abandoned', '{{"end":{{"reason":"void","winner":null}}}}', 'void');""")
    r = sql(f"set role service_role; select public.prepare_account_deletion('{x}', '{ghost}');", ok=False)
    assert r.returncode == 0, r.stderr
    assert row('matches', "code = '830001'")['host_uid'] == ghost


def test_삭제는_예전_좌석에_남은_내_Game_Center_식별자도_지운다():
    x = account_user('식별자주인'); old_anon = new_user(anonymous=True); foe = account_user('예전상대'); ghost = new_user(provider=None)
    sql(f"""insert into public.profiles(player, uid, name) values ('G:old', '{x}', 'x');
    set session_replication_role = replica;
    insert into public.matches(code, host_uid, guest_uid, host_name, guest_name, game, log, status, winner_seat, host_player)
      values ('840001', '{old_anon}', '{foe}', 'x', 'f', 'omok', '{{}}', 'finished', 0, 'G:old');""")
    sql(f"set role service_role; select public.prepare_account_deletion('{x}', '{ghost}');")
    assert row('matches', "code = '840001'")['host_player'] is None
    thief = new_user(anonymous=True)
    as_user(thief, "select public.link_profile('G:old', 'thief');", anonymous=True)
    assert as_user(thief, "select count(*) from public.matches where code = '840001';", anonymous=True) == '0'


def test_푸시_토큰은_RPC로_등록하면_이_기기의_새_주인에게_간다():
    a = account_user('토큰전'); b = account_user('토큰후')
    assert err(a, "select public.register_device_token('tok-1', 'ios');") == 'OK'
    assert row('device_tokens', "token = 'tok-1'")['uid'] == a
    assert err(b, "select public.register_device_token('tok-1', 'ios');") == 'OK'
    assert row('device_tokens', "token = 'tok-1'")['uid'] == b
    assert err(b, "select public.register_device_token('', 'ios');") != 'OK'


def test_푸시_토큰은_앱이_아는_게임을_함께_올리고_옛_앱은_비워_둔다():
    a = account_user('게임토큰')
    assert err(a, "select public.register_device_token('tok-g', 'ios', array['yacht', 'snakes']);") == 'OK'
    assert row('device_tokens', "token = 'tok-g'")['games'] == ['yacht', 'snakes']
    assert err(a, "select public.register_device_token('tok-g', 'ios');") == 'OK'
    assert row('device_tokens', "token = 'tok-g'")['games'] is None
    assert err(a, "select public.register_device_token('tok-h', 'ios', array[repeat('x', 21)]);") != 'OK'
    assert err(a, "select public.register_device_token('tok-h', 'ios', array_fill('yacht'::text, array[40]));") != 'OK'


if __name__ == '__main__':
    run_tests(globals())
