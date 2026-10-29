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


def test_컴퓨터_차례에_사람이_모두_없으면_무효다():
    mid, p = playing(2, bots=1, hands='2:0')
    for uid in p:
        assert throw(uid, mid, 2) == 'OK'
    for uid in p:
        as_user(uid, f"select public.match_presence('{mid}', false);")
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '2 seconds') where id = '{mid}';")
    as_user(p[0], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('abandoned', 'void'), (m['status'], m['end_reason'])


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


if __name__ == '__main__':
    run_tests(globals())
