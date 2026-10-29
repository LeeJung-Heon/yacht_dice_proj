"""P18a 로비·대기실: 방과 좌석, 목록, 들어가기·나가기, 준비, 시작, 초대."""
import json
from harness import (account_user, as_user, code, err, new_user, open_room, row, run_tests, sql, start_play)


def make_room(host, game='omok', title='한 판', stake=10000, password=None):
    pw = 'null' if password is None else f"'{password}'"
    return as_user(host, f"select public.create_room('{game}', '{title}', {stake}, 2::smallint, {pw});")


def state(uid, rid):
    return json.loads(as_user(uid, f"select public.room_state('{rid}');"))


def lobby(uid, game='omok', open_seat='false', no_password='false', max_stake='null'):
    return json.loads(as_user(uid, f"select public.lobby_rooms('{game}', {open_seat}, {no_password}, {max_stake});"))


def join(uid, rid, password=None):
    pw = 'null' if password is None else f"'{password}'"
    return err(uid, f"select public.join_room('{rid}', {pw});")


def seats(rid):
    out = sql(f"select coalesce(json_agg(json_build_array(seat, uid) order by seat), '[]') from public.room_seats where room_id = '{rid}'")
    return json.loads(out)


def test_계정이_방을_만들면_방장으로_앉는다():
    host = account_user('방장이')
    rid = make_room(host, game='yacht', title='친구끼리')
    s = state(host, rid)
    assert (s['game'], s['title'], s['capacity'], s['stake'], s['locked'], s['status']) == ('yacht', '친구끼리', 2, 10000, False, 'waiting'), s
    assert s['hostUid'] == host and s['seats'][0]['uid'] == host and s['seats'][0]['seat'] == 0
    assert s['seats'][0]['nickname'] == '방장이' and s['seats'][0]['games'] == 0
    assert 'invalid capacity' in err(host, "select public.create_room('omok', '셋', 10000, 3::smallint, null);")
    assert 'invalid stake' in err(host, "select public.create_room('omok', '이상', 20000, 2::smallint, null);")


def test_목록은_게임과_조건대로_거르고_비밀번호는_보이지_않는다():
    a = account_user('가방장'); b = account_user('나방장'); c = account_user('다방장'); viewer = account_user('구경이')
    open_room = make_room(a, title='열린방', stake=10000)
    locked = make_room(b, title='잠긴방', stake=500000, password='1234')
    make_room(c, game='yacht', title='요트방')
    rooms = lobby(viewer)
    assert {r['title'] for r in rooms} == {'열린방', '잠긴방'}
    lk = next(r for r in rooms if r['id'] == locked)
    assert lk['locked'] is True and 'password_hash' not in lk and 'password_salt' not in lk
    assert [r['title'] for r in lobby(viewer, no_password='true')] == ['열린방']
    assert [r['title'] for r in lobby(viewer, max_stake='100000')] == ['열린방']
    assert next(r for r in rooms if r['id'] == open_room)['seated'] == 1
    assert sql(f"select password_hash is not null and password_hash <> '1234' from public.rooms where id = '{locked}'") == 't'


def test_비밀번호가_틀리면_들어가지_못한다():
    host = account_user('잠금방장'); guest = account_user('손님이')
    rid = make_room(host, password='4821')
    assert 'wrong password' in join(guest, rid, '0000')
    assert 'wrong password' in join(guest, rid)
    assert join(guest, rid, '4821') == 'OK'
    assert seats(rid) == [[0, host], [1, guest]]


def test_마지막_빈자리에_둘이_들어오면_한_사람만_앉는다():
    host = account_user('자리방장'); a = account_user('먼저옴'); b = account_user('늦게옴')
    rid = make_room(host)
    assert join(a, rid) == 'OK'
    assert 'room full' in join(b, rid)
    assert len(seats(rid)) == 2


def test_방장이_나가면_가장_위_좌석이_방장이_된다():
    host = account_user('떠날방장'); guest = account_user('남는손님')
    rid = make_room(host)
    assert join(guest, rid) == 'OK'
    assert err(host, f"select public.leave_room('{rid}');") == 'OK'
    assert state(guest, rid)['hostUid'] == guest
    assert seats(rid) == [[1, guest]]


def test_마지막_사람이_나가면_방이_사라진다():
    host = account_user('혼자방장')
    rid = make_room(host)
    assert err(host, f"select public.leave_room('{rid}');") == 'OK'
    assert row('rooms', f"id = '{rid}'") is None


def test_차단한_사람의_방은_목록에_없고_들어갈_수_없다():
    host = account_user('차단방장'); blocked = account_user('막힌사람')
    rid = make_room(host)
    sql(f"insert into public.blocks(blocker, blocked) values ('{host}', '{blocked}');")
    assert lobby(blocked) == []
    assert 'room not found' in join(blocked, rid)


def test_익명은_방을_만들거나_들어가지_못한다():
    anon = new_user(anonymous=True); host = account_user('계정방장')
    assert 'account required' in err(anon, "select public.create_room('omok', '익명', 10000, 2::smallint, null);", anonymous=True)
    rid = make_room(host)
    assert 'account required' in err(anon, f"select public.join_room('{rid}', null);", anonymous=True)


def test_다른_방에_들어가면_앉아_있던_방에서_나온다():
    a = account_user('갑방장'); b = account_user('을방장'); mover = account_user('옮기는이')
    r1 = make_room(a); r2 = make_room(b)
    assert join(mover, r1) == 'OK'
    assert join(mover, r2) == 'OK'
    assert seats(r1) == [[0, a]] and seats(r2) == [[0, b], [1, mover]]
    # 방장이 새 방을 만들면 앉아 있던 방에서 나온다.
    r3 = make_room(a, title='새방')
    assert row('rooms', f"id = '{r1}'") is None and seats(r3) == [[0, a]]


def test_앉지_않은_사람은_방_상태를_읽지_못한다():
    host = account_user('비밀방장'); outsider = account_user('바깥사람')
    rid = make_room(host)
    assert 'room not found' in err(outsider, f"select public.room_state('{rid}');")



# --- 준비·판돈·접속·쓸기 -------------------------------------------------------
def pair(stake=10000, game='omok'):
    host = account_user('짝방장'); guest = account_user('짝손님')
    rid = make_room(host, game=game, stake=stake)
    assert join(guest, rid) == 'OK'
    return rid, host, guest


def ready(uid, rid, value='true'):
    return err(uid, f"select public.set_ready('{rid}', {value});")


def seat_of(rid, uid):
    return next(x for x in state(uid, rid)['seats'] if x['uid'] == uid)


def test_판돈이_바뀌면_모두의_준비가_풀린다():
    rid, host, guest = pair()
    assert ready(guest, rid) == 'OK' and seat_of(rid, guest)['ready'] is True
    assert err(host, f"select public.set_room_stake('{rid}', 50000);") == 'OK'
    assert seat_of(rid, guest)['ready'] is False and state(host, rid)['stake'] == 50000


def test_돈이_모자라면_준비할_수_없다():
    rid, host, guest = pair(stake=500000)
    sql(f"update public.wallets set balance = 100000 where uid = '{guest}';")
    assert 'insufficient funds' in ready(guest, rid)
    assert seat_of(rid, guest)['ready'] is False


def test_방장만_판돈과_컴퓨터를_바꾼다():
    rid, host, guest = pair()
    assert 'not host' in err(guest, f"select public.set_room_stake('{rid}', 50000);")
    assert 'not host' in err(guest, f"select public.add_room_bot('{rid}', 'easy');")
    host2 = account_user('봇방장')
    r2 = make_room(host2)
    assert err(host2, f"select public.add_room_bot('{r2}', 'hard');") == 'OK'
    bot = [x for x in state(host2, r2)['seats'] if x['botLevel']][0]
    assert (bot['seat'], bot['botLevel'], bot['ready'], bot['uid']) == (1, 'hard', True, None)
    assert 'room full' in err(host2, f"select public.add_room_bot('{r2}', 'easy');")
    assert err(host2, f"select public.remove_room_bot('{r2}', 1::smallint);") == 'OK'
    assert len(state(host2, r2)['seats']) == 1


def test_60초_넘게_소식이_없는_사람은_쓸기가_빼고_방장을_넘긴다():
    rid, host, guest = pair()
    assert err(guest, f"select public.room_heartbeat('{rid}');") == 'OK'
    sql(f"update public.room_seats set seen_at = now() - interval '61 seconds' where uid = '{host}';")
    assert seat_of(rid, host)['present'] is False
    sql('select public.rooms_sweep();')
    st = state(guest, rid)
    assert st['hostUid'] == guest and [x['uid'] for x in st['seats']] == [guest]
    assert sql("select count(*) from cron.jobs where name = 'rooms-sweep'") == '1'


def test_사람이_없는_방은_쓸기가_지운다():
    host = account_user('잠든방장')
    rid = make_room(host)
    as_user(host, f"select public.add_room_bot('{rid}', 'easy');")
    sql(f"update public.room_seats set seen_at = now() - interval '2 minutes' where uid = '{host}';")
    sql('select public.rooms_sweep();')
    assert row('rooms', f"id = '{rid}'") is None


def test_소식을_보내면_자리와_준비가_그대로다():
    rid, host, guest = pair()
    assert ready(guest, rid) == 'OK'
    sql(f"update public.room_seats set seen_at = now() - interval '50 seconds' where uid = '{guest}';")
    assert err(guest, f"select public.room_heartbeat('{rid}');") == 'OK'
    sql('select public.rooms_sweep();')
    g = seat_of(rid, guest)
    assert g['ready'] is True and g['present'] is True



# --- 시작과 돌아오기 ----------------------------------------------------------
OMOK_LOG = '{"rulesVersion":3,"moves":[]}'


def start(uid, rid, log=OMOK_LOG):
    return as_user(uid, f"select public.start_room('{rid}', '{log}'::jsonb);")


def wallet(uid):
    w = row('wallets', f"uid = '{uid}'")
    return (w['balance'], w['held'])


def server(q):
    return sql("set yacht.clock = 'on'; set yacht.opening = 'on';\n" + q)


def test_모두_준비되면_방장이_시작해_판돈을_건_판이_열린다():
    rid, host, guest = pair(stake=50000)
    assert ready(guest, rid) == 'OK'
    out = json.loads(start(host, rid))
    assert out['kind'] == 'match'
    m = out['match']
    assert (m['status'], m['host_uid'], m['guest_uid'], m['stake'], m['room_id'], m['game']) == ('playing', host, guest, 50000, rid, 'omok'), m
    assert m['opening'] is not None and m['clock']['phase'] == 'opening'
    assert wallet(host) == (950000, 50000) and wallet(guest) == (950000, 50000)
    st = state(host, rid)
    assert (st['status'], st['currentMatch']) == ('playing', m['id'])


def test_준비가_안_됐거나_접속이_끊긴_사람이_있으면_시작하지_못한다():
    rid, host, guest = pair()
    assert 'not ready' in err(host, f"select public.start_room('{rid}', '{OMOK_LOG}'::jsonb);")
    assert ready(guest, rid) == 'OK'
    sql(f"update public.room_seats set seen_at = now() - interval '40 seconds' where uid = '{guest}';")
    assert 'not ready' in err(host, f"select public.start_room('{rid}', '{OMOK_LOG}'::jsonb);")
    solo = account_user('혼자시작'); r2 = make_room(solo)
    assert 'not ready' in err(solo, f"select public.start_room('{r2}', '{OMOK_LOG}'::jsonb);")


def test_시작_순간_잔액이_모자라면_거절되고_아무_돈도_묶이지_않는다():
    rid, host, guest = pair(stake=100000)
    assert ready(guest, rid) == 'OK'
    sql(f"update public.wallets set balance = 50000 where uid = '{guest}';")
    assert 'insufficient funds' in err(host, f"select public.start_room('{rid}', '{OMOK_LOG}'::jsonb);")
    assert wallet(host) == (1000000, 0) and wallet(guest) == (50000, 0)
    assert state(host, rid)['status'] == 'waiting'
    assert sql(f"select count(*) from public.matches where room_id = '{rid}'") == '0'


def test_방장이_아니면_시작하지_못한다():
    rid, host, guest = pair()
    assert ready(guest, rid) == 'OK'
    assert 'not host' in err(guest, f"select public.start_room('{rid}', '{OMOK_LOG}'::jsonb);")


def test_판이_끝나면_방이_대기로_돌아오고_준비가_풀린다():
    rid, host, guest = pair(stake=10000)
    assert ready(guest, rid) == 'OK'
    mid = json.loads(start(host, rid))['match']['id']
    start_play(mid, host, guest)
    server(f"update public.matches set clock = clock || jsonb_build_object('misses', '[2,0]'::jsonb, 'deadline', now() - interval '2 seconds') where id = '{mid}';")
    as_user(guest, f"select public.match_tick('{mid}');")
    st = state(guest, rid)
    assert (st['status'], st['currentMatch']) == ('waiting', None), st
    assert all(x['ready'] is False for x in st['seats'] if x['uid'] != host or True)
    assert wallet(guest) == (1010000, 0) and wallet(host) == (990000, 0)
    # 같은 방에서 다시 준비하고 시작할 수 있다.
    assert ready(guest, rid) == 'OK'
    assert json.loads(start(host, rid))['kind'] == 'match'


def played_room():
    """판 하나를 끝까지 치른 대기 중인 방."""
    rid, host, guest = pair(stake=10000)
    assert ready(guest, rid) == 'OK'
    mid = json.loads(start(host, rid))['match']['id']
    server(f"update public.matches set status = 'finished', end_reason = 'timeout', winner_seat = 1 where id = '{mid}';")
    assert state(host, rid)['status'] == 'waiting'
    return rid, host, guest, mid


def test_판을_치른_방도_마지막_사람이_나가거나_쓸기나_계정_삭제로_사라진다():
    rid, host, guest, mid = played_room()
    assert err(guest, f"select public.leave_room('{rid}');") == 'OK'
    assert err(host, f"select public.leave_room('{rid}');") == 'OK'
    assert sql(f"select count(*) from public.rooms where id = '{rid}'") == '0'
    assert sql(f"select status from public.matches where id = '{mid}'") == 'finished'
    # 판을 치른 방 하나가 쓸기 전체를 멈추지 않는다.
    r2, _, _, _ = played_room()
    r3 = make_room(account_user('그냥방장'))
    sql(f"update public.room_seats set seen_at = now() - interval '2 minutes' where room_id in ('{r2}', '{r3}');")
    sql("select public.rooms_sweep();")
    assert sql(f"select count(*) from public.rooms where id in ('{r2}', '{r3}')") == '0'
    # 방장이 계정을 지우면 그 방도 함께 사라진다.
    r4, h4, _, _ = played_room()
    sql(f"delete from auth.users where id = '{h4}';")
    assert sql(f"select count(*) from public.rooms where id = '{r4}'") == '0'


def test_컴퓨터가_앉은_방은_판_없이_시작하고_끝내면_대기로_돌아온다():
    host = account_user('봇과한판'); rid = make_room(host)
    as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    out = json.loads(start(host, rid))
    assert out == {'kind': 'bot', 'level': 'normal'}, out
    assert state(host, rid)['status'] == 'playing'
    assert wallet(host) == (1000000, 0)
    assert err(host, f"select public.finish_room_bot('{rid}');") == 'OK'
    assert state(host, rid)['status'] == 'waiting'


def test_진행_중인_방은_목록에서_시작됨으로_보인다():
    rid, host, guest = pair()
    assert ready(guest, rid) == 'OK'
    start(host, rid)
    viewer = account_user('목록보는이')
    r = next(x for x in lobby(viewer) if x['id'] == rid)
    assert r['status'] == 'playing'
    assert all(x['id'] != rid for x in lobby(viewer, open_seat='true'))



# --- 계정 검색과 초대 ---------------------------------------------------------
def search(uid, q, game='omok'):
    return json.loads(as_user(uid, f"select public.search_accounts('{q}', '{game}');"))


def invites(uid):
    return json.loads(as_user(uid, "select public.my_invites();"))


def invite(uid, rid, to):
    return err(uid, f"select public.invite_to_room('{rid}', '{to}');")


def test_닉네임_앞부분으로_계정을_찾고_차단_관계는_빠진다():
    me = account_user('찾는이'); a = account_user('주사위왕'); b = account_user('주사위둘'); c = account_user('다른이름')
    hits = search(me, '주사')
    assert {h['nickname'] for h in hits} == {'주사위왕', '주사위둘'}
    assert all(set(h) >= {'uid', 'nickname', 'tag', 'avatarStyle', 'wins', 'games'} for h in hits)
    sql(f"insert into public.blocks(blocker, blocked) values ('{b}', '{me}');")
    assert {h['nickname'] for h in search(me, '주사')} == {'주사위왕'}
    assert search(me, '') == []
    assert all(h['uid'] != me for h in search(me, '찾는'))


def test_초대하면_받은_사람의_목록에_보이고_알림_웹훅이_나간다():
    rid, host, guest = pair()
    as_user(guest, f"select public.leave_room('{rid}');")
    friend = account_user('초대받음')
    assert invite(host, rid, friend) == 'OK'
    got = invites(friend)
    assert len(got) == 1 and got[0]['roomId'] == rid and got[0]['fromName'] == sql(f"select public.account_display_name('{host}')")
    assert (got[0]['game'], got[0]['seated'], got[0]['capacity'], got[0]['stake']) == ('omok', 1, 2, 10000)
    assert sql("select count(*) from net.calls where body ->> 'table' = 'room_invites'") == '1'
    assert invite(host, rid, friend) == 'OK'  # 다시 보내도 하나만 남는다
    assert len(invites(friend)) == 1


def test_수락하면_비밀번호_없이_앉는다():
    host = account_user('잠근방장'); friend = account_user('초대손님')
    rid = make_room(host, password='9999')
    invite(host, rid, friend)
    inv = invites(friend)[0]['id']
    st = json.loads(as_user(friend, f"select public.respond_invite('{inv}', true);"))
    assert [x['uid'] for x in st['seats']] == [host, friend]
    assert invites(friend) == []


def test_방이_시작되거나_차면_초대가_목록에서_사라진다():
    rid, host, guest = pair()
    friend = account_user('늦은초대')
    assert 'room full' in invite(host, rid, friend) or invites(friend) == []
    host2 = account_user('둘째방장'); r2 = make_room(host2)
    invite(host2, r2, friend)
    assert len(invites(friend)) == 1
    other = account_user('먼저온이')
    assert join(other, r2) == 'OK'
    assert invites(friend) == []
    inv = sql(f"select id from public.room_invites where to_uid = '{friend}'")
    assert 'room full' in err(friend, f"select public.respond_invite('{inv}', true);")


def test_앉지_않은_사람은_초대하지_못한다():
    host = account_user('주인장'); outsider = account_user('남의방'); friend = account_user('친구야')
    rid = make_room(host)
    assert 'room not found' in invite(outsider, rid, friend)


def test_거절하면_초대가_지워진다():
    host = account_user('거절방장'); friend = account_user('거절손님')
    rid = make_room(host)
    invite(host, rid, friend)
    inv = invites(friend)[0]['id']
    assert err(friend, f"select public.respond_invite('{inv}', false);") == 'OK'
    assert sql(f"select count(*) from public.room_invites where id = '{inv}'") == '0'


def test_차단한_사람은_초대할_수_없다():
    host = account_user('막는방장'); friend = account_user('막힌친구')
    rid = make_room(host)
    sql(f"insert into public.blocks(blocker, blocked) values ('{friend}', '{host}');")
    assert 'account not found' in invite(host, rid, friend)


# --- 최종 검토 수정 ----------------------------------------------------------
def room_count(rid):
    return sql(f"select count(*) from public.rooms where id = '{rid}'")


def finish(mid):
    server(f"update public.matches set status = 'finished', end_reason = 'timeout', winner_seat = 1 where id = '{mid}';")


def test_사용자는_판의_방_꼬리표를_넣거나_바꾸지_못한다():
    rid, host, guest = pair(stake=10000)
    other = account_user('꼬리표위조')
    r = err(other, f"""insert into public.matches(code, host_uid, host_name, game, log, opening, room_id)
        values ('{code()}', '{other}', '방장', 'omok', '{OMOK_LOG}', '{{"round":1,"thrown":[false,false]}}', '{rid}');""")
    assert 'room is fixed' in r, r
    mid, _ = open_room(other)
    assert 'room is fixed' in err(other, f"update public.matches set room_id = '{rid}' where id = '{mid}';")
    assert ready(guest, rid) == 'OK'
    m = json.loads(start(host, rid))['match']['id']
    assert 'room is fixed' in err(guest, f"update public.matches set room_id = null where id = '{m}';")
    assert sql(f"select room_id from public.matches where id = '{m}'") == rid


def test_지금_판이_아닌_판이_끝나도_방은_그대로다():
    rid, host, guest = pair(stake=10000)
    assert ready(guest, rid) == 'OK'
    m = json.loads(start(host, rid))['match']['id']
    stray, _ = open_room(account_user('딴판방장'))
    sql(f"update public.matches set room_id = '{rid}' where id = '{stray}';")
    server(f"update public.matches set status = 'abandoned' where id = '{stray}';")
    st = state(host, rid)
    assert (st['status'], st['currentMatch']) == ('playing', m), st
    finish(m)
    assert state(host, rid)['status'] == 'waiting'


def test_컴퓨터_판_중_소식이_끊긴_방은_쓸기가_지우고_소식을_보내는_동안은_남는다():
    host = account_user('봇판끊김'); rid = make_room(host)
    as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    start(host, rid)
    as_user(host, f"select public.room_heartbeat('{rid}');")
    sql("select public.rooms_sweep();")
    assert room_count(rid) == '1' and state(host, rid)['status'] == 'playing'
    # 사람끼리 판이 진행 중인 방은 소식이 끊겨도 쓸기가 건드리지 않는다.
    r2, h2, g2 = pair()
    assert ready(g2, r2) == 'OK'
    start(h2, r2)
    sql(f"update public.room_seats set seen_at = now() - interval '2 minutes' where room_id in ('{rid}', '{r2}') and uid is not null;")
    sql("select public.rooms_sweep();")
    assert room_count(rid) == '0'
    assert room_count(r2) == '1' and len(seats(r2)) == 2


def test_좌석이_비거나_컴퓨터만_남은_방도_쓸기가_지운다():
    h1 = account_user('유령방장'); r1 = make_room(h1)
    sql(f"delete from public.room_seats where room_id = '{r1}';")
    h2 = account_user('봇만남김'); r2 = make_room(h2)
    as_user(h2, f"select public.add_room_bot('{r2}', 'easy');")
    sql(f"delete from public.room_seats where room_id = '{r2}' and uid is not null;")
    sql("select public.rooms_sweep();")
    assert room_count(r1) == '0' and room_count(r2) == '0'


def test_컴퓨터_판_방에_앉은_사람이_다른_방을_만들면_옛_방에서_빠진다():
    host = account_user('봇판이동'); rid = make_room(host)
    as_user(host, f"select public.add_room_bot('{rid}', 'hard');")
    start(host, rid)
    r2 = make_room(host)
    assert room_count(rid) == '0'
    assert state(host, r2)['hostUid'] == host


def test_시작하면_그_방의_초대가_지워져_대기로_돌아와도_되살아나지_않는다():
    host = account_user('초대지움방장'); friend = account_user('초대지움친구'); guest = account_user('초대지움손님')
    rid = make_room(host)
    assert invite(host, rid, friend) == 'OK'
    assert join(guest, rid) == 'OK' and ready(guest, rid) == 'OK'
    finish(json.loads(start(host, rid))['match']['id'])
    assert err(guest, f"select public.leave_room('{rid}');") == 'OK'
    assert invites(friend) == [], invites(friend)
    # 컴퓨터 판을 시작해도 같다.
    assert invite(host, rid, friend) == 'OK'
    as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    start(host, rid)
    assert err(host, f"select public.finish_room_bot('{rid}');") == 'OK'
    assert err(host, f"select public.remove_room_bot('{rid}', 1::smallint);") == 'OK'
    assert invites(friend) == [], invites(friend)


def test_내_방_찾기는_앉은_방을_돌려주고_나가면_null이다():
    host = account_user('내방찾기'); rid = make_room(host)
    j = json.loads(as_user(host, "select public.my_room();"))
    assert j['id'] == rid and j['seats'][0]['uid'] == host and j['status'] == 'waiting', j
    as_user(host, f"select public.leave_room('{rid}');")
    assert as_user(host, "select coalesce(public.my_room()::text, 'null');") == 'null'
    anon = new_user(anonymous=True)
    r = as_user(anon, "select coalesce(public.my_room()::text, 'null');", anonymous=True, ok=False)
    assert r.returncode != 0 or r.stdout.strip().endswith('null'), r.stdout


if __name__ == '__main__':
    run_tests(globals())
