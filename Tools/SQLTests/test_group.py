"""P18b 요트 3–4인: 좌석 수만큼 넓힌 판, 여럿이 내는 가위바위보, 빠짐, 순위 정산, 전적·알림."""
import json
import harness
from harness import (account_user, as_user, err, open_room, row, run_tests, sql)


def yacht_log(n):
    return '{"formatVersion":1,"rulesVersion":2,"playerCount":%d,"events":[]}' % n


def group_room(humans=3, bots=1, stake=10000, capacity=None):
    """방장(좌석 0)과 손님들이 차례로 앉고 컴퓨터가 뒤를 채운 요트 방. 손님은 모두 준비했다."""
    capacity = capacity or humans + bots
    host = account_user('방장')
    rid = as_user(host, f"select public.create_room('yacht', '여럿', {stake}, {capacity}::smallint, null);")
    people = [host]
    for i in range(humans - 1):
        g = account_user(f'손님{i}')
        assert err(g, f"select public.join_room('{rid}', null);") == 'OK'
        assert err(g, f"select public.set_ready('{rid}', true);") == 'OK'
        people.append(g)
    for _ in range(bots):
        as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    return rid, people


def start(host, rid, n):
    return json.loads(as_user(host, f"select public.start_room('{rid}', '{yacht_log(n)}'::jsonb);"))


def match(mid):
    return row('matches', f"id = '{mid}'")


def wallet(uid):
    w = row('wallets', f"uid = '{uid}'")
    return (w['balance'], w['held'])


# --- 작업 1: N좌석 판 행과 시작 ------------------------------------------------
def test_요트_4인_방은_컴퓨터가_있어도_온라인_판을_열고_사람_판돈만_묶는다():
    rid, people = group_room(humans=3, bots=1, stake=10000)
    out = start(people[0], rid, 4)
    assert out['kind'] == 'match', out
    m = out['match']
    assert (m['seat_count'], m['status'], m['room_id'], m['guest_uid']) == (4, 'playing', rid, None), m
    assert m['seat_uids'][:3] == people and m['seat_uids'][3] is None, m['seat_uids']
    seats = m['seats']
    assert [s['seat'] for s in seats] == [0, 1, 2, 3]
    assert [s['bot'] for s in seats] == [None, None, None, 'normal'], seats
    assert seats[3]['name'] == '컴퓨터 (보통)' and seats[0]['name'].startswith('방장#'), seats
    assert all(s['dropped'] is False and s['rank'] is None for s in seats)
    for uid in people:
        assert wallet(uid) == (990000, 10000), uid
    assert sql(f"select string_agg(seat::text, ',' order by seat) from public.stake_holds where match_id = '{m['id']}'") == '0,1,2'
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'playing'


def test_요트_4인_시작에_2인_로그를_보내면_거절한다():
    # 2인용 첫 로그로 연 4좌석 판은 앱이 재생하지 못해 아무도 두지 못한다.
    rid, people = group_room(humans=3, bots=1)
    host = people[0]
    for log in (yacht_log(2), yacht_log(3), '{"formatVersion":1,"rulesVersion":2,"events":[]}',
                '{"formatVersion":1,"rulesVersion":2,"playerCount":"4","events":[]}'):
        assert 'log seats mismatch' in err(host, f"select public.start_room('{rid}', '{log}'::jsonb);"), log
    assert sql(f"select count(*) from public.matches where room_id = '{rid}'") == '0'
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'waiting'
    assert all(wallet(uid) == (1000000, 0) for uid in people)
    assert start(host, rid, 4)['kind'] == 'match'


def test_4인이_모두_사람이면_네_좌석의_판돈을_묶는다():
    rid, people = group_room(humans=4, bots=0, stake=50000)
    m = start(people[0], rid, 4)['match']
    assert sql(f"select string_agg(seat::text, ',' order by seat) from public.stake_holds where match_id = '{m['id']}'") == '0,1,2,3'
    assert all(wallet(uid) == (950000, 50000) for uid in people)


def test_3좌석_판의_clock과_opening은_세_칸이다():
    rid, people = group_room(humans=3, bots=0)
    m = start(people[0], rid, 3)['match']
    c = m['clock']
    for key in ('misses', 'present', 'seen', 'awayUsedMs', 'awaySince', 'dropped', 'bots', 'dropReasons'):
        assert len(c[key]) == 3, (key, c)
    assert c['phase'] == 'opening' and c['actors'] == [0, 1, 2] and c['bots'] == [False, False, False]
    assert m['opening'] == {'round': 1, 'active': [0, 1, 2], 'thrown': [False, False, False]}, m['opening']


def test_사람이_하나인_3인_방은_컴퓨터_판으로_연다():
    rid, people = group_room(humans=1, bots=2)
    out = start(people[0], rid, 3)
    assert out == {'kind': 'bot', 'level': 'normal', 'bots': ['normal', 'normal']}, out
    assert sql(f"select count(*) from public.matches where room_id = '{rid}'") == '0'
    assert wallet(people[0]) == (1000000, 0)


def test_다른_게임은_3인_방을_만들_수_없다():
    host = account_user('방장')
    assert 'invalid capacity' in err(host, "select public.create_room('omok', '오목', 10000, 3::smallint, null);")
    assert 'invalid capacity' in err(host, "select public.create_room('yacht', '요트', 10000, 5::smallint, null);")
    assert err(host, "select public.create_room('yacht', '요트', 10000, 4::smallint, null);") == 'OK'


def test_좌석_열은_앱이_바꿀_수_없다():
    rid, people = group_room(humans=3, bots=0)
    mid = start(people[0], rid, 3)['match']['id']
    assert 'seats are fixed' in err(people[1], f"update public.matches set seat_uids = array['{people[1]}'::uuid, null, null] where id = '{mid}';")
    assert 'seats are fixed' in err(people[1], f"update public.matches set seats = '[]'::jsonb where id = '{mid}';")
    host = account_user('딴방장')
    log = '{"formatVersion":1,"rulesVersion":2,"playerCount":2,"events":[]}'
    assert 'seats are fixed' in err(host, f"""insert into public.matches(code, host_uid, host_name, game, log, opening, seat_count)
        values ('123123', '{host}', '방장', 'yacht', '{log}', '{{"round":1,"thrown":[false,false]}}', 3);""")


def test_앱은_N좌석_판의_손님_칸을_채우지_못한다():
    # 손님 칸을 채우면 판에 앉지 않은 사람이 판을 읽고, 그 사람의 다른 판도 막힌다.
    rid, people = group_room(humans=3, bots=0)
    mid = start(people[0], rid, 3)['match']['id']
    stranger = account_user('남남')
    for change in (f"guest_uid = '{stranger}'", "guest_name = '가짜'", "guest_player = 'G:1'"):
        assert 'seats are fixed' in err(people[1], f"update public.matches set {change} where id = '{mid}';"), change
    m = match(mid)
    assert (m['guest_uid'], m['guest_name'], m['guest_player']) == (None, None, None), m
    assert as_user(stranger, f"select count(*) from public.matches where id = '{mid}';") == '0'


def test_셋째_좌석의_사람도_판을_읽고_쓸_수_있다():
    rid, people = group_room(humans=3, bots=0)
    mid = start(people[0], rid, 3)['match']['id']
    assert as_user(people[2], f"select count(*) from public.matches where id = '{mid}';") == '1'
    assert as_user(people[2], f"with u as (update public.matches set totals = '{{0,0,0}}' where id = '{mid}' returning 1) select count(*) from u;") == '1'
    stranger = account_user('남남')
    assert as_user(stranger, f"select count(*) from public.matches where id = '{mid}';") == '0'


def test_N좌석에_앉은_사람은_다른_판을_열_수_없다():
    rid, people = group_room(humans=3, bots=0)
    start(people[0], rid, 3)
    try:
        open_room(people[2], game='omok')
        raise AssertionError('셋째 좌석 사람이 다른 판을 열었다')
    except RuntimeError as e:
        assert 'match in progress' in str(e), e


def test_빠진_사람은_다른_방에서_판을_열_수_있다():
    mid, p = playing(4)
    assert first_move(p[0], mid) == 'OK'
    # 방장(host_uid)과 둘째 좌석이 빠지고 판은 남은 둘이 잇는다.
    assert err(p[0], f"select public.leave_match('{mid}');") == 'OK'
    assert err(p[1], f"select public.leave_match('{mid}');") == 'OK'
    assert match(mid)['status'] == 'playing'
    friend = account_user('새친구')
    rid2 = as_user(p[0], "select public.create_room('yacht', '새판', 10000, 2::smallint, null);")
    assert err(friend, f"select public.join_room('{rid2}', null);") == 'OK'
    assert err(friend, f"select public.set_ready('{rid2}', true);") == 'OK'
    assert start(p[0], rid2, 2)['kind'] == 'match'
    open_room(p[1], game='omok')
    # 아직 앉아 있는 사람은 그대로 막힌다.
    try:
        open_room(p[2], game='omok')
        raise AssertionError('남은 사람이 다른 판을 열었다')
    except RuntimeError as e:
        assert 'match in progress' in str(e), e


def test_2인_시작은_지금과_같은_모양이다():
    host = account_user('둘방장'); guest = account_user('둘손님')
    rid = as_user(host, "select public.create_room('yacht', '둘', 10000, 2::smallint, null);")
    assert err(guest, f"select public.join_room('{rid}', null);") == 'OK'
    assert err(guest, f"select public.set_ready('{rid}', true);") == 'OK'
    m = start(host, rid, 2)['match']
    assert (m['seat_count'], m['seat_uids'], m['seats']) == (2, None, None), m
    assert m['opening'] == {'round': 1, 'thrown': [False, False]}
    assert sorted(m['clock'].keys()) == sorted(['phase', 'actors', 'limitMs', 'deadline', 'leftMs', 'turnMissed', 'misses',
                                                'present', 'seen', 'awayUsedMs', 'awaySince', 'started', 'end']), m['clock']
    assert all(len(m['clock'][k]) == 2 for k in ('misses', 'present', 'seen', 'awayUsedMs', 'awaySince'))


# --- 작업 2: 여럿이 함께 내는 가위바위보와 방향 고르기 ---------------------------
def server(q):
    return sql("set yacht.clock = 'on'; set yacht.opening = 'on';\n" + q)


def bot_hands(spec):
    """컴퓨터 손을 고정한다: '좌석:판마다의 손'(바위 0, 보 1, 가위 2)."""
    sql(f"alter database {harness.DB} set yacht.bot_hands = '{spec}';")


def throw(uid, mid, hand):
    return err(uid, f"select public.rps_throw('{mid}', {hand}::smallint);")


def opened(humans, bots=0, hands=None):
    if hands:
        bot_hands(hands)
    rid, people = group_room(humans=humans, bots=bots)
    mid = start(people[0], rid, humans + bots)['match']['id']
    return mid, people


def test_3인_손이_셋_다_나오면_같은_사람이_다시_낸다():
    mid, p = opened(3)
    for uid, hand in zip(p, [0, 1, 2]):
        assert throw(uid, mid, hand) == 'OK'
    o = match(mid)['opening']
    assert (o['round'], o['active'], o['thrown'], o['redo'], o['lastHands']) == (2, [0, 1, 2], [False] * 3, 'allThree', [0, 1, 2]), o
    assert 'chooser' not in o


def test_모두_같은_손이면_다시_낸다():
    mid, p = opened(3)
    for uid in p:
        assert throw(uid, mid, 1) == 'OK'
    o = match(mid)['opening']
    assert (o['round'], o['redo']) == (2, 'allSame'), o


def test_4인에서_둘이_이기면_둘만_다시_낸다():
    mid, p = opened(4)
    for uid, hand in zip(p, [1, 0, 1, 0]):
        assert throw(uid, mid, hand) == 'OK'
    o = match(mid)['opening']
    assert (o['round'], o['active'], o['redo'], o['lastHands']) == (2, [0, 2], None, [1, 0, 1, 0]), o
    assert match(mid)['clock']['actors'] == [0, 2]
    assert 'not active' in throw(p[1], mid, 0)
    assert throw(p[0], mid, 1) == 'OK' and throw(p[2], mid, 0) == 'OK'
    o = match(mid)['opening']
    assert (o['chooser'], o['lastHands']) == (0, [1, None, 0, None]), o


def test_마지막_한_사람이_방향을_고르면_선공과_방향이_로그에_남는다():
    mid, p = opened(3)
    for uid, hand in zip(p, [0, 2, 2]):
        assert throw(uid, mid, hand) == 'OK'
    assert match(mid)['opening']['chooser'] == 0
    assert 'only winner' in err(p[1], f"select public.rps_choose_direction('{mid}', true);")
    assert err(p[0], f"select public.rps_choose_direction('{mid}', false);") == 'OK'
    m = match(mid)
    lo = m['log']['opening']
    assert (lo['firstSeat'], lo['direction']) == (0, -1) and isinstance(lo['seed'], int), lo
    assert (m['turn_seat'], m['clock']['phase'], m['clock']['actors'], m['opening']['direction']) == (0, 'play', [0], -1), m['clock']
    assert 'opening is decided' in err(p[0], f"select public.rps_choose_direction('{mid}', true);")


def test_컴퓨터_손은_판이_시작될_때_서버가_낸다():
    mid, p = opened(2, bots=1, hands='2:0')
    o = match(mid)['opening']
    assert o['thrown'] == [False, False, True] and match(mid)['clock']['actors'] == [0, 1], o


def test_컴퓨터가_마지막에_남으면_시계_방향으로_바로_정한다():
    mid, p = opened(2, bots=1, hands='2:1')
    assert throw(p[0], mid, 0) == 'OK' and throw(p[1], mid, 0) == 'OK'
    m = match(mid)
    assert (m['opening']['chooser'], m['log']['opening']['firstSeat'], m['log']['opening']['direction'], m['turn_seat']) == (2, 2, 1, 2), m['opening']


def test_컴퓨터끼리_남아도_서버가_끝까지_정한다():
    # 사람 둘이 보(1)로 지고 컴퓨터 둘이 가위(2)로 이긴 뒤, 다음 판에서 컴퓨터 3이 바위로 2를 이긴다.
    mid, p = opened(2, bots=2, hands='2:22,3:20')
    assert throw(p[0], mid, 1) == 'OK' and throw(p[1], mid, 1) == 'OK'
    m = match(mid)
    assert (m['opening']['chooser'], m['log']['opening']['firstSeat'], m['turn_seat']) == (3, 3, 3), m['opening']


def test_고르지_않으면_시간_초과에_시계_방향이다():
    mid, p = opened(3)
    as_user(p[0], f"select public.match_presence('{mid}', true);")
    for uid, hand in zip(p, [0, 2, 2]):
        assert throw(uid, mid, hand) == 'OK'
    assert match(mid)['clock']['actors'] == [0]
    server(f"update public.matches set clock = jsonb_set(clock, '{{deadline}}', to_jsonb(now() - interval '10 seconds')) where id = '{mid}';")
    as_user(p[0], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['log']['opening']['firstSeat'], m['log']['opening']['direction'], m['turn_seat']) == (0, 1, 0), m['opening']


def test_2좌석_판은_방향_고르기를_쓰지_않는다():
    host = account_user('둘방장'); guest = account_user('둘손님')
    rid = as_user(host, "select public.create_room('yacht', '둘', 10000, 2::smallint, null);")
    assert err(guest, f"select public.join_room('{rid}', null);") == 'OK'
    assert err(guest, f"select public.set_ready('{rid}', true);") == 'OK'
    mid = start(host, rid, 2)['match']['id']
    assert 'invalid choice' in err(host, f"select public.rps_choose_direction('{mid}', true);")
    assert throw(host, mid, 0) == 'OK' and throw(guest, mid, 2) == 'OK'
    o = match(mid)['opening']
    assert o == {'round': 1, 'thrown': [True, True], 'winner': 0, 'last': {'round': 1, 'hands': [0, 2]}}, o


# --- 작업 3: N좌석 서버 시계와 빠짐 ----------------------------------------------
def playing(humans, bots=0, hands=None, clockwise=True, present=True):
    """모두 접속한 채 좌석 0이 가위바위보를 이겨 방향을 고른 판. 컴퓨터는 hands로 진다(기본 가위)."""
    n = humans + bots
    spec = hands or ','.join(f'{s}:2222' for s in range(humans, n))
    mid, p = opened(humans, bots=bots, hands=spec if bots else None)
    if present:
        for uid in p:
            as_user(uid, f"select public.match_presence('{mid}', true);")
    if hands is None:
        for i, uid in enumerate(p):
            assert throw(uid, mid, 0 if i == 0 else 2) == 'OK'
        assert err(p[0], f"select public.rps_choose_direction('{mid}', {'true' if clockwise else 'false'});") == 'OK'
    return mid, p


def first_move(uid, mid):
    """좌석 주인이 첫 굴림을 둔다(시작됨으로 바뀐다)."""
    return err(uid, f"""update public.matches set event_count = event_count + 1,
        log = jsonb_set(log, '{{events}}', (log -> 'events') || '[{{"rolled":{{"_0":[1,2,3,4,5]}}}}]'::jsonb) where id = '{mid}';""")


def miss_out(mid, seat, by):
    """그 좌석이 두 번 놓친 채 세 번째 마감이 지났다."""
    n = match(mid)['seat_count']
    misses = [2 if s == seat else 0 for s in range(n)]
    server(f"update public.matches set clock = clock || jsonb_build_object('misses', '{json.dumps(misses)}'::jsonb, 'deadline', now() - interval '2 seconds') where id = '{mid}';")
    return as_user(by, f"select public.match_tick('{mid}');")


def test_4인에서_한_사람이_세_번_놓치면_빠지고_나머지가_이어_둔다():
    mid, p = playing(4)
    assert first_move(p[0], mid) == 'OK'
    miss_out(mid, 0, p[1])
    m = match(mid)
    assert m['status'] == 'playing', m['status']
    assert (m['seats'][0]['dropped'], m['seats'][0]['rank'], m['seats'][0]['dropReason']) == (True, 4, 'timeout'), m['seats'][0]
    assert m['log']['drops'] == [{'seat': 0, 'at': m['event_count']}], m['log'].get('drops')
    assert (m['turn_seat'], m['clock']['phase'], m['clock']['actors'], m['clock']['dropped']) == (1, 'play', [1], [True, False, False, False]), m['clock']


def test_빠진_사람_차례면_방향대로_다음_좌석으로_넘어간다():
    mid, p = playing(4, clockwise=False)
    assert first_move(p[0], mid) == 'OK'
    miss_out(mid, 0, p[1])
    assert match(mid)['turn_seat'] == 3


def test_사람이_하나_남으면_그_사람이_1등으로_끝난다():
    mid, p = playing(2, bots=1)
    assert first_move(p[0], mid) == 'OK'
    miss_out(mid, 0, p[1])
    m = match(mid)
    assert (m['status'], m['end_reason'], m['winner_seat']) == ('finished', 'last', 1), (m['status'], m['end_reason'], m['winner_seat'])
    assert [x['rank'] for x in m['seats']] == [3, 1, 2], m['seats']
    rid = m['room_id']
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'waiting'


def test_컴퓨터_차례는_놓침을_세지_않는다():
    mid, p = playing(2, bots=1, hands='2:0')
    for i, uid in enumerate(p):
        assert throw(uid, mid, 2) == 'OK'
    m = match(mid)
    assert m['turn_seat'] == 2 and m['clock']['actors'] == [2], m['clock']
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '2 seconds') where id = '{mid}';")
    as_user(p[0], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['status'], m['clock']['misses'], m['clock']['dropped']) == ('playing', [0, 0, 0], [False, False, False]), m['clock']
    assert sql(f"select (clock ->> 'deadline')::timestamptz > now() from public.matches where id = '{mid}'") == 't'


def bot_turn_all_away():
    """컴퓨터(좌석 2)가 선공인 판에서 사람 둘이 모두 화면을 떠났다."""
    mid, p = playing(2, bots=1, hands='2:0')
    for uid in p:
        assert throw(uid, mid, 2) == 'OK'
    assert match(mid)['clock']['actors'] == [2]
    for uid in p:
        as_user(uid, f"select public.match_presence('{mid}', false);")
    return mid, p


def test_컴퓨터_차례에_모두_잠깐_자리를_비워도_자리_비움_몫을_다_쓰기_전에는_무효가_아니다():
    mid, p = bot_turn_all_away()
    # 좌석 0은 몫을 이미 다 썼어도 좌석 1의 몫이 남아 있으면 마감을 늘리고 그 몫을 쓴다.
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '2 seconds', 'awayUsedMs', '[300000,0,0]'::jsonb) where id = '{mid}';")
    as_user(p[0], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('playing', None), (m['status'], m['end_reason'])
    assert sql(f"select (clock ->> 'deadline')::timestamptz > now() from public.matches where id = '{mid}'") == 't'
    c = m['clock']
    assert (c['awaySince'][0], c['awaySince'][2], c['misses']) == (None, None, [0, 0, 0]) and c['awaySince'][1] is not None, c
    # 누구든 돌아오면 컴퓨터를 둘 기기가 생겼으므로 모두의 몫이 멈춘다.
    as_user(p[1], f"select public.match_presence('{mid}', true);")
    c = match(mid)['clock']
    assert c['awaySince'] == [None, None, None] and c['present'][:2] == [False, True], c
    assert 0 <= c['awayUsedMs'][1] < 300000, c


def test_자리_비움_몫을_다_쓰면_무효다():
    mid, p = bot_turn_all_away()
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '2 seconds') where id = '{mid}';")
    as_user(p[0], f"select public.match_tick('{mid}');")
    assert match(mid)['status'] == 'playing'
    # 둘 다 몫을 다 쓸 만큼 자리를 비웠다. 앱이 아무도 없으므로 쓸기가 끝낸다.
    server(f"update public.matches set clock = clock || jsonb_build_object('awaySince', jsonb_build_array(now() - interval '301 seconds', now() - interval '301 seconds', null)) where id = '{mid}';")
    sql('select public.clock_sweep();')
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('abandoned', 'void'), (m['status'], m['end_reason'])
    assert settlement(mid) == 'refunded' and all(wallet(uid) == (1000000, 0) for uid in p)


def test_자리_비움을_다_쓴_사람은_빠지고_다른_사람이_있으면_이어진다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    as_user(p[0], f"select public.match_presence('{mid}', false);")
    server(f"update public.matches set clock = clock || jsonb_build_object('awayUsedMs', '[300000,0,0]'::jsonb, 'awaySince', jsonb_build_array(now() - interval '1 second', null, null)) where id = '{mid}';")
    as_user(p[1], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['status'], m['seats'][0]['dropReason'], m['turn_seat']) == ('playing', 'away', 1), (m['status'], m['seats'][0], m['turn_seat'])


def test_남은_사람이_모두_자리를_비우면_무효다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    for uid in p:
        as_user(uid, f"select public.match_presence('{mid}', false);")
    server(f"update public.matches set clock = clock || jsonb_build_object('awayUsedMs', '[300000,0,0]'::jsonb, 'awaySince', jsonb_build_array(now() - interval '1 second', null, null)) where id = '{mid}';")
    as_user(p[1], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('abandoned', 'void'), (m['status'], m['end_reason'])


def test_스스로_나가면_바로_빠진다():
    mid, p = playing(4)
    assert first_move(p[0], mid) == 'OK'
    assert err(p[1], f"select public.leave_match('{mid}');") == 'OK'
    m = match(mid)
    assert (m['seats'][1]['dropped'], m['seats'][1]['dropReason'], m['turn_seat']) == (True, 'left', 0), m['seats'][1]
    assert err(p[0], f"select public.leave_match('{mid}');") == 'OK'
    m = match(mid)
    assert (m['turn_seat'], m['status'], [d['seat'] for d in m['log']['drops']]) == (2, 'playing', [1, 0]), (m['turn_seat'], m['log'])
    assert [x['rank'] for x in m['seats']][:2] == [3, 4], m['seats']


def test_가위바위보_중에_나가면_판_전체가_무효다():
    mid, p = opened(3)
    assert err(p[2], f"select public.leave_match('{mid}');") == 'OK'
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('abandoned', 'void')
    assert all(wallet(uid) == (1000000, 0) for uid in p)


def test_세_번째로_늦게_둔_사람도_빠진다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    server(f"update public.matches set clock = clock || jsonb_build_object('misses', '[2,0,0]'::jsonb, 'deadline', now() - interval '3 seconds') where id = '{mid}';")
    assert err(p[0], f"update public.matches set event_count = event_count + 2, turn_seat = 1 where id = '{mid}';") == 'OK'
    m = match(mid)
    assert (m['seats'][0]['dropped'], m['turn_seat'], m['status']) == (True, 1, 'playing'), (m['seats'][0], m['turn_seat'])


def test_앱은_로그의_빠짐_기록을_지우지_못한다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    miss_out(mid, 0, p[1])
    assert 'drops are fixed' in err(p[1], f"update public.matches set log = log - 'drops' where id = '{mid}';")
    assert 'drops are fixed' in err(p[1], f"""update public.matches set log = jsonb_set(log, '{{drops}}', '[]'::jsonb) where id = '{mid}';""")
    assert err(p[1], f"update public.matches set totals = '{{1,2,3}}' where id = '{mid}';") == 'OK'


def test_빠진_사람의_기기는_더_두지_못한다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    assert err(p[2], f"select public.leave_match('{mid}');") == 'OK'
    assert 'seat dropped' in first_move(p[2], mid)
    assert first_move(p[0], mid) == 'OK'


def test_셋째_좌석도_접속_소식과_시계를_쓴다():
    mid, p = opened(4)
    as_user(p[3], f"select public.match_presence('{mid}', true);")
    c = match(mid)['clock']
    assert c['present'] == [False, False, False, True] and c['seen'][3] is not None, c
    assert 'phase' in json.loads(as_user(p[2], f"select public.match_tick('{mid}');"))['clock']


def send(uid, mid):
    """그 판의 Realtime 토픽에 브로드캐스트 한 건을 보낸다."""
    return err(uid, f"""select set_config('test.topic', 'match:{mid}', false);
        insert into realtime.messages(extension, topic, payload) values ('broadcast', 'match:{mid}', '{{}}');""")


def received(uid, mid):
    return as_user(uid, f"""select set_config('test.topic', 'match:{mid}', false);
        select count(*) from realtime.messages;""")


def test_빠진_사람은_판_채널에_보내지_못한다():
    mid, p = playing(4)
    assert first_move(p[0], mid) == 'OK'
    assert all(send(uid, mid) == 'OK' for uid in p)
    # 방장(host_uid)도 빠지면 더 보내지 못한다. 빠진 사람이 보낸 수·반응이 남은 사람들의 판에 섞인다.
    assert err(p[0], f"select public.leave_match('{mid}');") == 'OK'
    assert err(p[2], f"select public.leave_match('{mid}');") == 'OK'
    assert 'row-level security' in send(p[0], mid)
    assert 'row-level security' in send(p[2], mid)
    assert send(p[1], mid) == 'OK' and send(p[3], mid) == 'OK'
    # 읽기는 그대로다.
    assert received(p[0], mid) == '6'
    assert 'row-level security' in send(account_user('남남'), mid)
    # 2좌석 판은 지금처럼 방장과 손님이 보낸다.
    host = account_user('둘방장'); guest = account_user('둘손님')
    rid = as_user(host, "select public.create_room('yacht', '둘', 10000, 2::smallint, null);")
    assert err(guest, f"select public.join_room('{rid}', null);") == 'OK'
    assert err(guest, f"select public.set_ready('{rid}', true);") == 'OK'
    mid2 = start(host, rid, 2)['match']['id']
    assert send(host, mid2) == 'OK' and send(guest, mid2) == 'OK'



# --- 작업 4: 사람만 센 순위로 1등 독식 정산 ---------------------------------------
def finish(uid, mid, totals):
    """앱이 마지막 수와 함께 판을 끝낸다. 총점은 앱이 쓴 값을 믿는다."""
    t = '{' + ','.join(str(x) for x in totals) + '}'
    return err(uid, f"update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished', totals = '{t}' where id = '{mid}';")


def report(uid, mid, winner, finished=True):
    w = 'null' if winner is None else winner
    return err(uid, f"select public.report_match_result('{mid}', {str(finished).lower()}, {w}::smallint);")


def settlement(mid):
    r = row('match_settlements', f"match_id = '{mid}'")
    return r and r['state']


def entries(mid):
    out = sql(f"""select coalesce(json_agg(json_build_array(uid, kind, amount, opponent) order by id), '[]')
                    from public.wallet_entries where match_id = '{mid}'""")
    return json.loads(out)


def test_4인_1등이_사람_셋의_판돈을_모두_받고_합이_0이다():
    mid, p = playing(3, bots=1)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [100, 200, 50, 150]) == 'OK'
    m = match(mid)
    assert ([s['rank'] for s in m['seats']], m['winner_seat']) == ([3, 1, 4, 2], 1), (m['seats'], m['winner_seat'])
    assert json.loads(as_user(p[2], f"select public.match_ranking('{mid}');")) == [
        {'seat': 0, 'rank': 3}, {'seat': 1, 'rank': 1}, {'seat': 2, 'rank': 4}, {'seat': 3, 'rank': 2}]
    assert settlement(mid) == 'pending'
    for uid in p:
        assert report(uid, mid, 1) == 'OK'
    assert settlement(mid) == 'settled'
    assert [wallet(uid) for uid in p] == [(990000, 0), (1020000, 0), (990000, 0)]
    e = entries(mid)
    assert sorted((x[0], x[1], x[2]) for x in e) == sorted([(p[0], 'loss', -10000), (p[1], 'win', 20000), (p[2], 'loss', -10000)]), e
    assert all(x[3] == '3명과의 판' for x in e) and sum(x[2] for x in e) == 0
    assert json.loads(as_user(p[1], f"select public.match_money('{mid}');"))['amount'] == 20000
    assert sql(f"select count(*) from public.stake_holds where match_id = '{mid}'") == '0'


def test_컴퓨터가_1등이면_사람_가운데_가장_높은_사람이_받는다():
    mid, p = playing(3, bots=1)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [100, 50, 30, 200]) == 'OK'
    m = match(mid)
    assert ([s['rank'] for s in m['seats']], m['winner_seat']) == ([2, 3, 4, 1], 0), m['seats']
    for uid in p:
        assert report(uid, mid, 0) == 'OK'
    assert settlement(mid) == 'settled'
    assert [wallet(uid) for uid in p] == [(1020000, 0), (990000, 0), (990000, 0)]
    e = entries(mid)
    assert len(e) == 3 and sum(x[2] for x in e) == 0 and None not in [x[0] for x in e], e


def test_1등_동점이면_나누고_남는_원은_좌석_순서대로다():
    mid, p = playing(4)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [100, 100, 100, 50]) == 'OK'
    m = match(mid)
    assert ([s['rank'] for s in m['seats']], m['winner_seat']) == ([1, 1, 1, 4], 0), m['seats']
    for uid in p:
        assert report(uid, mid, 0) == 'OK'
    assert settlement(mid) == 'settled'
    assert [wallet(uid)[0] for uid in p] == [1003334, 1003333, 1003333, 990000]
    assert sum(x[2] for x in entries(mid)) == 0


def test_빠진_사람은_꼴찌로_판돈을_잃는다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    assert err(p[2], f"select public.leave_match('{mid}');") == 'OK'
    # 빠진 사람의 보고는 셈에 넣지 않는다.
    assert report(p[2], mid, 2) == 'OK'
    assert finish(p[0], mid, [10, 20, 999]) == 'OK'
    m = match(mid)
    assert ([s['rank'] for s in m['seats']], m['winner_seat']) == ([2, 1, 3], 1), m['seats']
    assert report(p[0], mid, 1) == 'OK' and settlement(mid) == 'pending'
    assert report(p[1], mid, 1) == 'OK' and settlement(mid) == 'settled'
    assert [wallet(uid) for uid in p] == [(990000, 0), (1020000, 0), (990000, 0)]


def test_사람이_하나_남아_끝나면_바로_정산한다():
    mid, p = playing(2, bots=1)
    assert first_move(p[0], mid) == 'OK'
    assert err(p[0], f"select public.leave_match('{mid}');") == 'OK'
    assert match(mid)['end_reason'] == 'last' and settlement(mid) == 'settled'
    assert [wallet(uid) for uid in p] == [(990000, 0), (1010000, 0)]
    e = entries(mid)
    assert sorted((x[1], x[2], x[3]) for x in e) == [('loss', -10000, '2명과의 판'), ('win', 10000, '2명과의 판')], e


def test_사람_보고가_다르면_돌려주고_관리자에게_알린다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [30, 20, 10]) == 'OK'
    assert report(p[0], mid, 0) == 'OK'
    assert report(p[1], mid, 2) == 'OK'
    assert settlement(mid) == 'disputed'
    assert all(wallet(uid) == (1000000, 0) for uid in p)
    assert sql(f"select count(*) from public.wallet_disputes where match_id = '{mid}'") == '1'


def test_보고가_모자라도_10분_뒤_순위대로_정산한다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [30, 20, 10]) == 'OK'
    assert report(p[0], mid, 0) == 'OK'
    sql(f"update public.match_settlements set due_at = now() - interval '1 second' where match_id = '{mid}';")
    sql('select public.settlement_sweep();')
    assert settlement(mid) == 'settled' and wallet(p[0]) == (1020000, 0)


def test_무효면_모두_돌려받는다():
    # 사람이 모두 1등으로 같으면 오갈 돈이 없다.
    mid, p = playing(2, bots=1)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [40, 40, 90]) == 'OK'
    for uid in p:
        assert report(uid, mid, 0) == 'OK'
    assert settlement(mid) == 'refunded' and all(wallet(uid) == (1000000, 0) for uid in p)
    # 남은 사람이 모두 자리를 비워 서버가 끝낸 판도 무효다.
    mid2, q = playing(3)
    assert first_move(q[0], mid2) == 'OK'
    for uid in q:
        as_user(uid, f"select public.match_presence('{mid2}', false);")
    server(f"update public.matches set clock = clock || jsonb_build_object('awayUsedMs', '[300000,0,0]'::jsonb, 'awaySince', jsonb_build_array(now() - interval '1 second', null, null)) where id = '{mid2}';")
    as_user(q[1], f"select public.match_tick('{mid2}');")
    assert match(mid2)['end_reason'] == 'void' and settlement(mid2) == 'refunded'
    assert all(wallet(uid) == (1000000, 0) for uid in q)


def test_N좌석_판의_계정을_지우면_그_사람만_빠진다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    ghost = harness.new_user()
    sql(f"set role service_role; select public.prepare_account_deletion('{p[0]}', '{ghost}');")
    m = match(mid)
    assert (m['status'], m['turn_seat'], m['host_uid'], m['seat_uids'][0]) == ('playing', 1, ghost, ghost), m
    s0 = m['seats'][0]
    assert (s0['dropped'], s0['dropReason'], s0['rank'], s0['uid'], s0['name']) == (True, 'deleted', 3, ghost, '탈퇴한 사용자'), s0
    sql(f"delete from auth.users where id = '{p[0]}';")
    assert finish(p[1], mid, [0, 30, 20]) == 'OK'
    assert report(p[1], mid, 1) == 'OK' and report(p[2], mid, 1) == 'OK'
    assert settlement(mid) == 'settled'
    # 지운 사람의 판돈도 1등에게 간다.
    assert (wallet(p[1]), wallet(p[2])) == ((1020000, 0), (990000, 0))


def test_빠짐으로_점수판이_다_찬_판을_앱이_끝내면_순위와_돈이_정해진다():
    # 마지막 바퀴의 마지막 차례(좌석 3)가 빠지면 남은 점수판이 이미 다 차 있어, 앱은 새 사건 없이 판을 끝낸다.
    mid, p = playing(4)
    assert first_move(p[0], mid) == 'OK'
    for seat, uid in ((1, p[0]), (2, p[1]), (3, p[2])):
        assert err(uid, f"update public.matches set event_count = event_count + 1, turn_seat = {seat} where id = '{mid}';") == 'OK'
    assert err(p[3], f"select public.leave_match('{mid}');") == 'OK'
    m = match(mid)
    assert (m['status'], m['turn_seat'], m['log']['drops']) == ('playing', 0, [{'seat': 3, 'at': 4}]), (m['status'], m['turn_seat'], m['log'])
    base = m['event_count']
    # 앱의 3–4좌석 쓰기: 아는 사건 수와 진행 중일 때만, 사건 수는 그대로 두고 로그 전체·끝남·총점을 보낸다.
    changed = as_user(p[0], f"""with u as (update public.matches
        set log = log, event_count = {base}, status = 'finished', turn_seat = null, winner_seat = null, totals = '{{150,250,200,300}}'
        where id = '{mid}' and event_count = {base} and status = 'playing' returning 1) select count(*) from u;""")
    assert changed == '1', changed
    m = match(mid)
    assert (m['status'], m['end_reason'], m['event_count'], m['turn_seat']) == ('finished', None, base, None), m
    # 빠진 좌석은 총점이 가장 높아도 빠질 때 매긴 꼴찌이고, 승자는 사람 1등 가운데 가장 낮은 좌석이다.
    assert ([s['rank'] for s in m['seats']], m['winner_seat']) == ([3, 1, 2, 4], 1), (m['seats'], m['winner_seat'])
    assert (m['clock']['actors'], m['clock']['deadline'], m['clock']['end']) == ([], None, None), m['clock']
    assert sql(f"select status from public.rooms where id = '{m['room_id']}'") == 'waiting'
    assert settlement(mid) == 'pending'
    for uid in p:
        assert report(uid, mid, 1) == 'OK'
    assert settlement(mid) == 'settled'
    # 빠진 사람의 판돈까지 넷의 판돈이 1등에게 간다.
    assert [wallet(uid) for uid in p] == [(990000, 0), (1030000, 0), (990000, 0), (990000, 0)]
    e = entries(mid)
    assert sum(x[2] for x in e) == 0 and sorted(x[1] for x in e) == ['loss', 'loss', 'loss', 'win'], e
    assert sql(f"select count(*) from public.stake_holds where match_id = '{mid}'") == '0'


def test_2인_판의_정산은_그대로다():
    host = account_user('둘방장'); guest = account_user('둘손님')
    rid = as_user(host, "select public.create_room('yacht', '둘', 10000, 2::smallint, null);")
    assert err(guest, f"select public.join_room('{rid}', null);") == 'OK'
    assert err(guest, f"select public.set_ready('{rid}', true);") == 'OK'
    mid = start(host, rid, 2)['match']['id']
    harness.start_play(mid, host, guest)
    assert err(host, f"update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished', winner_seat = 0 where id = '{mid}';") == 'OK'
    assert match(mid)['seats'] is None
    assert report(host, mid, 0) == 'OK' and report(guest, mid, 0) == 'OK'
    assert settlement(mid) == 'settled' and wallet(host) == (1010000, 0) and wallet(guest) == (990000, 0)



# --- 작업 5: 전적·예전 앱 보호·알림 ---------------------------------------------
def test_예전_전적_뷰는_N좌석_판을_세지_않는다():
    mid, p = playing(3)
    assert first_move(p[0], mid) == 'OK'
    assert finish(p[0], mid, [30, 20, 10]) == 'OK'
    for uid in p:
        assert as_user(uid, "select count(*) from public.records where game = 'yacht';") == '0', uid
    # 2좌석 판은 지금처럼 센다.
    host = account_user('둘방장'); guest = account_user('둘손님')
    rid = as_user(host, "select public.create_room('yacht', '둘', 10000, 2::smallint, null);")
    assert err(guest, f"select public.join_room('{rid}', null);") == 'OK'
    assert err(guest, f"select public.set_ready('{rid}', true);") == 'OK'
    mid2 = start(host, rid, 2)['match']['id']
    harness.start_play(mid2, host, guest)
    assert err(host, f"update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished', winner_seat = 0 where id = '{mid2}';") == 'OK'
    assert as_user(host, f"select wins || '/' || losses from public.records where player = '{host}' and game = 'yacht';") == '1/0'


def test_계정_전적은_N좌석_1등을_승으로_센다():
    mid, p = playing(3, bots=1)
    assert first_move(p[0], mid) == 'OK'
    # 컴퓨터(좌석 3)가 가장 높아도 사람 가운데 가장 높은 좌석 1이 이긴 것이다.
    assert finish(p[0], mid, [100, 200, 50, 300]) == 'OK'
    rec = lambda uid: as_user(uid, f"select wins || '/' || losses || '/' || draws from public.account_records where uid = '{uid}' and game = 'yacht';")
    assert [rec(uid) for uid in p] == ['0/1/0', '1/0/0', '0/1/0']
    games = [json.loads(sql(f"select public.account_game_record('{uid}', 'yacht');")) for uid in p]
    assert games == [{'wins': 0, 'games': 1}, {'wins': 1, 'games': 1}, {'wins': 0, 'games': 1}], games
    # 사람이 모두 1등으로 같으면 무승부다.
    mid2, q = playing(2, bots=1)
    assert first_move(q[0], mid2) == 'OK'
    assert finish(q[0], mid2, [40, 40, 90]) == 'OK'
    assert [rec(uid) for uid in q] == ['0/0/1', '0/0/1']


if __name__ == '__main__':
    run_tests(globals())
