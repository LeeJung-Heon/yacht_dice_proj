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



# --- 2. 추방과 알림 -------------------------------------------------------------
def notices(uid):
    out = sql(f"""select coalesce(json_agg(json_build_object('reason', reason, 'game', game, 'title', title, 'stake', stake,
                    'required', required, 'balance', balance, 'room', room_id) order by id), '[]') from public.room_notices where uid = '{uid}'""")
    return json.loads(out)


def take(uid):
    out = as_user(uid, "select coalesce(public.take_room_notice()::text, 'null');")
    return json.loads(out)


def sweep():
    sql('select public.rooms_sweep();')


def playing(stake=500000, balances=(1000000, 1000000), title='한 판'):
    """오목 방에서 방장(좌석 0)과 손님(좌석 1)이 판을 시작한다."""
    host, guest = account_user('방장'), account_user('손님')
    rid = make(host, 'omok', stake, title=title)
    assert join(guest, rid) == 'OK' and ready(guest, rid) == 'OK'
    balance(host, balances[0]); balance(guest, balances[1])
    mid = start(host, rid)['match']['id']
    return rid, mid, host, guest


def server_finish(mid, winner):
    """서버가 시간 초과로 끝낸 판: 곧바로 정산된다."""
    server(f"update public.matches set status = 'finished', end_reason = 'timeout', winner_seat = {winner} where id = '{mid}';")


def client_finish(mid, uid, winner):
    """앱이 끝낸 판: 두 사람의 보고를 기다리며 묶음이 남는다."""
    start_play(mid, *sql(f"select host_uid || ' ' || guest_uid from public.matches where id = '{mid}'").split())
    assert err(uid, f"""update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished',
                        winner_seat = {winner} where id = '{mid}';""") == 'OK'
    assert sql(f"select state from public.match_settlements where match_id = '{mid}'") == 'pending'


def report(uid, mid, winner):
    assert err(uid, f"select public.report_match_result('{mid}', true, {winner}::smallint);") == 'OK'


def test_판_뒤_기준보다_적은_손님은_방에서_빠지고_알림이_남는다():
    rid, mid, host, guest = playing(500000, (1000000, 600000), title='큰 판')
    assert wallet(guest) == (100000, 500000)
    server_finish(mid, 0)
    assert wallet(guest) == (100000, 0) and wallet(host) == (1500000, 0)
    assert seats(rid) == [host] and room(rid)['host_uid'] == host and room(rid)['status'] == 'waiting'
    assert notices(guest) == [{'reason': 'funds', 'game': 'omok', 'title': '큰 판', 'stake': 500000, 'required': 500000,
                               'balance': 100000, 'room': rid}]
    assert notices(host) == []
    # 빠진 사람은 대기실 상태를 더 읽지 못하고, 돈이 모자란 동안 다시 앉지도 못한다.
    assert 'room not found' in err(guest, f"select public.room_state('{rid}');")
    assert 'insufficient funds' in join(guest, rid)


def test_방장이_빠지면_다음_좌석이_방장이_된다():
    rid, mid, host, guest = playing(500000, (600000, 1000000))
    server_finish(mid, 1)
    assert seats(rid) == [guest] and room(rid)['host_uid'] == guest
    assert [n['balance'] for n in notices(host)] == [100000] and notices(guest) == []


def test_혼자_있던_방장이_빠지면_방이_지워진다():
    host = account_user('방장')
    rid = make(host, 'snakes', 100000, title='혼자')
    balance(host, 99999)
    sweep()
    assert room(rid) is None
    assert notices(host) == [{'reason': 'funds', 'game': 'snakes', 'title': '혼자', 'stake': 100000, 'required': 100000,
                              'balance': 99999, 'room': rid}]


def test_정산_대기인_사람은_빠지지_않다가_정산_뒤_훑기에서_판정되고_이긴_사람은_남는다():
    rid, mid, host, guest = playing(500000, (500000, 500000))
    client_finish(mid, host, 0)
    # 판이 끝나 방은 다시 열렸지만 두 사람의 판돈이 아직 묶여 있어 쓸 수 있는 돈이 0원이다.
    assert room(rid)['status'] == 'waiting' and wallet(host) == (0, 500000) and wallet(guest) == (0, 500000)
    assert seats(rid) == [host, guest]
    sweep()
    assert seats(rid) == [host, guest] and notices(host) == [] and notices(guest) == []
    report(host, mid, 0); report(guest, mid, 0)
    assert wallet(host) == (1000000, 0) and wallet(guest) == (0, 0)
    sweep()
    assert seats(rid) == [host] and notices(host) == []
    assert [(n['required'], n['balance']) for n in notices(guest)] == [(500000, 0)]


def test_다른_방의_판에_묶인_돈은_추방을_미루지_않는다():
    rid, mid, host, guest = playing(500000, (500000, 500000))
    client_finish(mid, host, 0)
    # 손님이 정산 대기 중에 다른 방으로 옮겨 앉는다(쓸 수 있는 돈을 잠깐 채워 앉은 뒤 다시 0원이다).
    other = account_user('딴방장')
    r2 = make(other, 'omok', 10000)
    balance(guest, 10000)
    assert join(guest, r2) == 'OK'
    balance(guest, 0)
    sweep()
    assert seats(r2) == [other] and [n['room'] for n in notices(guest)] == [r2]
    assert seats(rid) == [host]


def test_판돈을_올리면_기준보다_적은_손님이_빠진다():
    host, guest, rich = account_user('방장'), account_user('손님'), account_user('부자')
    rid = make(host, 'yacht', 10000, capacity=3, title='요트')
    assert join(guest, rid) == 'OK' and join(rich, rid) == 'OK'
    balance(guest, 30000)
    state = json.loads(as_user(host, f"select public.set_room_stake('{rid}', 50000)::text;"))
    assert [s['uid'] for s in state['seats']] == [host, rich] and state['stake'] == 50000
    assert notices(guest) == [{'reason': 'funds', 'game': 'yacht', 'title': '요트', 'stake': 50000, 'required': 50000,
                               'balance': 30000, 'room': rid}]
    # 판돈을 내려도 기준을 채운 사람은 그대로다.
    assert set_stake(host, rid, 10000) == 'OK' and seats(rid) == [host, rich]
    # 맞고·섯다는 최대 금액으로 본다.
    h2, g2 = account_user('맞고방장'), account_user('맞고손님')
    r2 = make(h2, 'matgo', 1000)
    assert join(g2, r2) == 'OK'
    balance(g2, 499999)
    assert set_stake(h2, r2, 5000) == 'OK'
    assert seats(r2) == [h2] and [(n['stake'], n['required'], n['balance']) for n in notices(g2)] == [(5000, 500000, 499999)]


def test_판이_도는_방은_건드리지_않는다():
    rid, mid, host, guest = playing(500000, (500000, 500000))
    assert wallet(guest) == (0, 500000) and room(rid)['status'] == 'playing'
    sweep()
    sql(f"select public.room_enforce_funds('{rid}');")
    assert seats(rid) == [host, guest] and notices(guest) == [] and notices(host) == []
    # 컴퓨터 판을 하는 방(판 행 없이 진행 중)도 판이 끝나 대기로 돌아온 뒤에 본다.
    solo = account_user('혼자')
    r2 = make(solo, 'omok', 10000)
    as_user(solo, f"select public.add_room_bot('{r2}', 'easy');")
    assert start(solo, r2)['kind'] == 'bot'
    balance(solo, 0)
    as_user(solo, f"select public.room_heartbeat('{r2}');")
    sweep()
    assert room(r2)['status'] == 'playing' and notices(solo) == []
    assert err(solo, f"select public.finish_room_bot('{r2}');") == 'OK'
    assert room(r2) is None and [n['balance'] for n in notices(solo)] == [0]


def test_토너먼트가_도는_방은_건드리지_않고_정산_대기인_참가자도_정산_뒤에_판정한다():
    import test_tournament as tour
    rid, people = tour.tournament_room(humans=4, stake=500000)
    for uid in people:
        balance(uid, 500000)
    t = tour.start_t(people[0], rid)['tournament']
    tid = t['id']
    assert all(wallet(u) == (0, 500000) for u in people)
    sweep()
    sql(f"select public.room_enforce_funds('{rid}');")
    assert seats(rid) == people
    # 두 준결승을 앱이 끝내 보고를 기다리는 동안은 토너먼트가 끝나 방이 열려도 묶음이 남아 아무도 빠지지 않는다.
    a, b = t['games'][0]['match'], t['games'][1]['match']
    tour.play_out(a, 0); tour.play_out(b, 0)
    tour.time_out(tour.final_of(tid), 1)
    assert tour.tget(tid)['money'] == 'pending' and room(rid)['status'] == 'waiting' and room(rid)['current_tournament'] is None
    sweep()
    assert seats(rid) == people and all(notices(u) == [] for u in people)
    # 정산되면 우승자(좌석 2)만 남고 나머지는 다음 훑기에서 빠진다.
    for uid, mid in [(people[2], a), (people[3], a), (people[0], b), (people[1], b)]:
        assert tour.report(uid, mid, 0) == 'OK'
    assert tour.tget(tid)['money'] == 'settled' and wallet(people[2]) == (2000000, 0)
    sweep()
    assert seats(rid) == [people[2]] and room(rid)['host_uid'] == people[2]
    assert all([(n['game'], n['required'], n['balance']) for n in notices(u)] == [('archery', 500000, 0)] for u in (people[0], people[1], people[3]))


def test_컴퓨터_좌석은_보지_않는다():
    host = account_user('방장')
    rid = make(host, 'omok', 10000)
    as_user(host, f"select public.add_room_bot('{rid}', 'hard');")
    sweep()
    assert sql(f"select count(*) from public.room_seats where room_id = '{rid}'") == '2' and sql("select count(*) from public.room_notices") == '0'
    # 사람이 빠져 컴퓨터만 남으면 방이 지워진다.
    balance(host, 0)
    sweep()
    assert room(rid) is None and sql("select count(*) from public.room_notices") == '1'


def test_알림은_가장_새_것을_한_번_주고_모두_지운다():
    host, other = account_user('방장'), account_user('남남')
    for title, stake in (('첫 방', 10000), ('둘째 방', 50000)):
        rid = make(host, 'omok', stake, title=title)
        balance(host, stake - 1)
        sweep()
        balance(host, 1000000)
    assert len(notices(host)) == 2
    assert take(other) is None and len(notices(host)) == 2
    assert take(host) == {'reason': 'funds', 'game': 'omok', 'title': '둘째 방', 'stake': 50000, 'required': 50000, 'balance': 49999}
    assert take(host) is None and notices(host) == []


def test_알림_표와_추방_함수는_앱에_닫혀_있다():
    host = account_user('방장')
    rid = make(host, 'omok', 10000)
    balance(host, 0)
    sweep()
    for q in ("select count(*) from public.room_notices;", "delete from public.room_notices;",
              f"insert into public.room_notices(uid, reason) values ('{host}', 'funds');",
              f"select public.room_enforce_funds('{rid}');"):
        assert err(host, q).startswith('ERROR:  permission denied'), q
    anon = sql("set role anon; select public.take_room_notice();", ok=False)
    assert anon.returncode and 'permission denied' in anon.stderr, anon.stderr
    # 로그인하지 않은 요청(JWT 없음)은 알림을 받지 못한다.
    r = sql("set role authenticated; select public.take_room_notice();", ok=False)
    assert r.returncode and 'not signed in' in r.stderr, r.stderr
    assert len(notices(host)) == 1
    assert sql("select relrowsecurity from pg_class where oid = 'public.room_notices'::regclass") == 't'


def test_훑기는_하루_지난_알림을_지운다():
    a, b = account_user('어제'), account_user('오늘')
    sql(f"""insert into public.room_notices(uid, reason, created_at) values ('{a}', 'funds', now() - interval '25 hours'),
                                                                           ('{b}', 'funds', now() - interval '23 hours');""")
    sweep()
    assert notices(a) == [] and len(notices(b)) == 1


def test_훑기는_한_방이_실패해도_다른_방을_본다():
    a, b = account_user('가방장'), account_user('나방장')
    bad, good = make(a, 'omok', 10000, title='고장'), make(b, 'omok', 10000, title='멀쩡')
    sql("""create function public.break_notice() returns trigger language plpgsql as $f$
           begin if new.title = '고장' then raise exception 'broken'; end if; return new; end $f$;
           create trigger break_notice before insert on public.room_notices for each row execute function public.break_notice();""")
    balance(a, 0); balance(b, 0)
    sweep()
    assert seats(bad) == [a] and notices(a) == []
    assert room(good) is None and len(notices(b)) == 1


def test_판_끝의_추방이_실패해도_판은_끝나고_정산된다():
    rid, mid, host, guest = playing(500000, (1000000, 600000), title='고장')
    sql("""create function public.break_notice() returns trigger language plpgsql as $f$
           begin raise exception 'broken'; end $f$;
           create trigger break_notice before insert on public.room_notices for each row execute function public.break_notice();""")
    server_finish(mid, 0)
    assert sql(f"select status from public.matches where id = '{mid}'") == 'finished'
    assert wallet(guest) == (100000, 0) and wallet(host) == (1500000, 0)
    assert room(rid)['status'] == 'waiting' and seats(rid) == [host, guest] and notices(guest) == []
    # 고장이 풀리면 다음 훑기가 뺀다.
    sql("drop trigger break_notice on public.room_notices;")
    sweep()
    assert seats(rid) == [host] and len(notices(guest)) == 1



# --- 4. 판 멤버의 보유금 읽기 ---------------------------------------------------
def balances(uid, mid, anonymous=False):
    return json.loads(as_user(uid, f"select public.match_balances('{mid}')::text;", anonymous=anonymous))


def test_판의_두_사람은_서로의_보유금을_읽고_묶인_돈이_더해져_있다():
    rid, mid, host, guest = playing(500000, (1000000, 600000))
    assert wallet(host) == (500000, 500000) and wallet(guest) == (100000, 500000)
    expected = [{'seat': 0, 'money': 1000000}, {'seat': 1, 'money': 600000}]
    assert balances(host, mid) == expected and balances(guest, mid) == expected
    # 판이 끝나 정산된 뒤에도 그 판의 좌석 번호로 읽는다(진 손님은 방에서 빠졌어도 판의 멤버다).
    server_finish(mid, 0)
    expected = [{'seat': 0, 'money': 1500000}, {'seat': 1, 'money': 100000}]
    assert seats(rid) == [host] and balances(host, mid) == expected and balances(guest, mid) == expected


def test_끝난_지_10분이_지난_판은_보유금을_주지_않는다():
    rid, mid, host, guest = playing(10000)
    server_finish(mid, 0)
    sql(f"set session_replication_role = replica; update public.matches set updated_at = now() - interval '9 minutes' where id = '{mid}'; set session_replication_role = origin;")
    assert len(balances(host, mid)) == 2
    sql(f"set session_replication_role = replica; update public.matches set updated_at = now() - interval '11 minutes' where id = '{mid}'; set session_replication_role = origin;")
    assert 'not a member' in err(host, f"select public.match_balances('{mid}');")


def test_차단한_사이에는_서로의_보유금이_빠진다():
    rid, mid, host, guest = playing(10000)
    sql(f"insert into public.blocks(blocker, blocked) values ('{guest}', '{host}');")
    assert [r['seat'] for r in balances(host, mid)] == [0]
    assert [r['seat'] for r in balances(guest, mid)] == [1]


def test_판의_멤버가_아니면_보유금을_읽지_못한다():
    rid, mid, host, guest = playing(10000)
    stranger = account_user('구경꾼')
    assert 'not a member' in err(stranger, f"select public.match_balances('{mid}');")
    assert 'not a member' in err(host, "select public.match_balances('00000000-0000-0000-0000-000000000000');")
    anon = sql(f"set role anon; select public.match_balances('{mid}');", ok=False)
    assert anon.returncode and 'permission denied' in anon.stderr, anon.stderr
    r = sql(f"set role authenticated; select public.match_balances('{mid}');", ok=False)
    assert r.returncode and 'not signed in' in r.stderr, r.stderr
    # 지갑 표는 지금처럼 자기 것만 읽는다.
    assert as_user(host, "select count(*) from public.wallets;") == '1'


def test_N좌석_판은_seat_uids_순서의_좌석_번호로_주고_컴퓨터_좌석은_뺀다():
    host, guest, stranger = account_user('방장'), account_user('손님'), account_user('구경꾼')
    rid = make(host, 'snakes', 50000, capacity=4)
    as_user(host, f"select public.add_room_bot('{rid}', 'easy');")
    assert join(guest, rid) == 'OK' and ready(guest, rid) == 'OK'
    as_user(host, f"select public.add_room_bot('{rid}', 'hard');")
    balance(guest, 70000)
    m = start(host, rid, '{"rulesVersion":1}')['match']
    assert m['seat_count'] == 4 and m['seat_uids'] == [host, None, guest, None]
    assert wallet(guest) == (20000, 50000)
    expected = [{'seat': 0, 'money': 1000000}, {'seat': 2, 'money': 70000}]
    assert balances(host, m['id']) == expected and balances(guest, m['id']) == expected
    assert 'not a member' in err(stranger, f"select public.match_balances('{m['id']}');")


def test_토너먼트_대진_판은_그_판에_앉지_않은_참가자도_읽고_다른_사람은_못_읽는다():
    import test_tournament as tour
    rid, people, tid, t = tour.started4(stake=50000)
    a = t['games'][0]['match']
    m = tour.match(a)
    assert [m['host_uid'], m['guest_uid']] == [people[2], people[3]]
    sql(f"update public.wallets set balance = balance + 5000 where uid = '{people[3]}';")
    # 판돈은 토너먼트에 묶여 있다(쓸 수 있는 돈 95만 + 묶인 돈 5만).
    assert wallet(people[2]) == (950000, 50000)
    expected = [{'seat': 0, 'money': 1000000}, {'seat': 1, 'money': 1005000}]
    for uid in people:
        assert balances(uid, a) == expected, uid
    stranger = account_user('구경꾼')
    assert 'not a member' in err(stranger, f"select public.match_balances('{a}');")
    # 컴퓨터와 붙는 대진 판은 사람 좌석만 준다.
    rid2, people2, tid2, t2 = tour.started4(humans=3, bots=1, draw='0,3,1,2')
    bot_game = next(g['match'] for g in t2['games'] if g.get('match') and tour.match(g['match'])['guest_bot'])
    assert balances(people2[1], bot_game) == [{'seat': 0, 'money': 1000000}]
    assert 'not a member' in err(people[0], f"select public.match_balances('{bot_game}');")


def test_지갑이_없는_익명_판은_빈_목록이다():
    host, guest = new_user(anonymous=True), new_user(anonymous=True)
    mid, room_code = open_room(host)
    from harness import join as join_match
    assert join_match(guest, room_code) == 'OK'
    assert balances(host, mid, anonymous=True) == []


if __name__ == '__main__':
    run_tests(globals())
