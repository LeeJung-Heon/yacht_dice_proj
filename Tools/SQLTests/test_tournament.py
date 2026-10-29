"""P18c 4인 토너먼트: 컴퓨터 좌석 2좌석 판, 대진 뽑기와 두 준결승, 대진 진행, 판돈 독식 정산, 전적·결승 알림."""
import json
import uuid
import harness
from harness import (account_user, as_user, err, row, run_tests, sql)

OMOK_LOG = '{"rulesVersion":3,"moves":[]}'


def server(q):
    return sql("set yacht.clock = 'on'; set yacht.opening = 'on';\n" + q)


def match(mid):
    return row('matches', f"id = '{mid}'")


def bot_hands(spec):
    """컴퓨터 손을 고정한다: '좌석:판마다의 손'(바위 0, 보 1, 가위 2)."""
    sql(f"alter database {harness.DB} set yacht.bot_hands = '{spec}';")


def throw(uid, mid, hand):
    return err(uid, f"select public.rps_throw('{mid}', {hand}::smallint);")


def present(uid, mid, value=True):
    as_user(uid, f"select public.match_presence('{mid}', {str(value).lower()});")


def pull_deadline(mid, seconds=2):
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '{seconds} seconds') where id = '{mid}';")


def move(uid, mid, turn, status='playing'):
    ts = 'null' if turn is None else turn
    return err(uid, f"update public.matches set event_count = event_count + 1, turn_seat = {ts}, status = '{status}' where id = '{mid}';")


# --- 작업 1: 2좌석 컴퓨터 좌석 판 --------------------------------------------------
def pair(game='omok', bot='normal', host=None, guest=None):
    """서버가 2좌석 대진 판을 연다. bot이 있으면 손님 좌석이 컴퓨터다."""
    host = host or account_user('사람')
    g = 'null' if guest is None else f"'{guest}'"
    b = 'null' if guest is not None or bot is None else f"'{bot}'"
    out = sql(f"select to_jsonb(public.open_pair_match('{game}', '{OMOK_LOG}'::jsonb, '{host}', {g}, {b}, null, null, null));")
    return json.loads(out), host


def bot_turn(hands='1:1'):
    """컴퓨터가 가위바위보를 이겨 먼저 두는 판. 사람은 접속해 있다."""
    bot_hands(hands)
    m, host = pair()
    present(host, m['id'])
    assert throw(host, m['id'], 0) == 'OK'
    m = match(m['id'])
    assert m['turn_seat'] == 1 and m['clock']['actors'] == [1], m['clock']
    return m['id'], host


def test_컴퓨터_좌석_판은_손님_칸이_비고_컴퓨터_손을_먼저_낸다():
    m, host = pair()
    assert m['host_uid'] == host and m['guest_uid'] is None, m
    assert (m['guest_bot'], m['guest_name'], m['stake'], m['status'], m['seat_count']) == ('normal', '컴퓨터 (보통)', None, 'playing', 2), m
    assert m['seat_uids'] is None and m['seats'] is None
    assert m['opening']['round'] == 1 and m['opening']['thrown'] == [False, True], m['opening']
    c = m['clock']
    assert c['bots'] == [False, True] and c['present'] == [False, True], c
    assert 'dropped' not in c and 'dropReasons' not in c, c
    assert c['actors'] == [0] and c['phase'] == 'opening', c
    assert sql(f"select count(*) from public.match_rps where match_id = '{m['id']}' and seat = 1") == '1'


def test_사람끼리_대진_판은_방_2인_판과_같은_시계로_연다():
    guest = account_user('손님')
    m, host = pair(guest=guest)
    assert (m['guest_uid'], m['guest_bot'], m['stake']) == (guest, None, None), m
    assert m['opening'] == {'round': 1, 'thrown': [False, False]}, m['opening']
    assert sorted(m['clock'].keys()) == sorted(['phase', 'actors', 'limitMs', 'deadline', 'leftMs', 'turnMissed', 'misses',
                                                'present', 'seen', 'awayUsedMs', 'awaySince', 'started', 'end']), m['clock']
    assert m['clock']['actors'] == [0, 1]


def test_비기면_컴퓨터가_새_판에_먼저_다시_낸다():
    bot_hands('1:00')
    m, host = pair()
    assert throw(host, m['id'], 0) == 'OK'
    o = match(m['id'])['opening']
    assert o['round'] == 2 and o['thrown'] == [False, True], o
    assert match(m['id'])['clock']['actors'] == [0]


def test_컴퓨터가_이기면_서버가_먼저를_고른다():
    bot_hands('1:1')
    m, host = pair()
    assert throw(host, m['id'], 0) == 'OK'
    m = match(m['id'])
    assert m['log']['opening']['firstSeat'] == 1, m['log']
    assert m['turn_seat'] == 1 and m['clock']['phase'] == 'play', m['clock']


def test_사람이_이기면_사람이_먼저를_고른다():
    bot_hands('1:2')
    m, host = pair()
    assert throw(host, m['id'], 0) == 'OK'
    m = match(m['id'])
    assert m['opening']['winner'] == 0 and 'firstSeat' not in m['opening'], m['opening']
    assert err(host, f"select public.rps_choose('{m['id']}', true);") == 'OK'
    assert match(m['id'])['turn_seat'] == 0


def test_사람이_컴퓨터_수를_늦게_써도_놓침을_세지_않는다():
    mid, host = bot_turn()
    pull_deadline(mid)
    assert move(host, mid, 0) == 'OK'
    m = match(mid)
    assert m['clock']['misses'] == [0, 0] and m['status'] == 'playing', m['clock']
    assert m['clock']['actors'] == [0]


def test_컴퓨터_차례에_사람이_있으면_마감만_늘어난다():
    mid, host = bot_turn()
    pull_deadline(mid)
    as_user(host, f"select public.match_tick('{mid}');")
    m = match(mid)
    assert m['status'] == 'playing' and m['clock']['misses'] == [0, 0], m['clock']
    assert m['clock']['awaySince'] == [None, None], m['clock']
    assert sql(f"select (clock ->> 'deadline')::timestamptz > now() from public.matches where id = '{mid}'") == 't'


def test_컴퓨터_차례에_사람이_없으면_자리_비움이_흘러_컴퓨터가_이긴다():
    bot_hands('1:2')
    m, host = pair()
    mid = m['id']
    present(host, mid)
    assert throw(host, mid, 0) == 'OK'
    assert err(host, f"select public.rps_choose('{mid}', true);") == 'OK'
    assert move(host, mid, 1) == 'OK'
    assert match(mid)['clock']['started'] is True
    present(host, mid, False)
    pull_deadline(mid)
    as_user(host, f"select public.match_tick('{mid}');")
    m = match(mid)
    assert m['status'] == 'playing' and m['clock']['awaySince'][0] is not None, m['clock']
    assert m['clock']['misses'] == [0, 0], m['clock']
    server(f"""update public.matches set clock = jsonb_set(clock, '{{awaySince,0}}', to_jsonb(now() - interval '301 seconds'))
               where id = '{mid}';""")
    sql('select public.clock_sweep();')
    m = match(mid)
    assert (m['status'], m['end_reason'], m['winner_seat']) == ('finished', 'away', 1), m


def test_첫_수_전에_사람이_없으면_무효이고_컴퓨터는_자리에_있다():
    m, host = pair()
    mid = m['id']
    assert m['clock']['awaySince'][0] is not None, m['clock']
    server(f"""update public.matches set clock = jsonb_set(clock, '{{awaySince,0}}', to_jsonb(now() - interval '301 seconds'))
               where id = '{mid}';""")
    sql('select public.clock_sweep();')
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('abandoned', 'void'), m
    assert m['clock']['present'] == [False, True], m['clock']


def test_앱은_컴퓨터_좌석과_토너먼트_꼬리표를_바꿀_수_없다():
    m, host = pair()
    mid = m['id']
    stranger = account_user('남남')
    assert 'tournament is fixed' in err(host, f"update public.matches set guest_bot = null where id = '{mid}';")
    assert 'tournament is fixed' in err(host, f"update public.matches set guest_uid = '{stranger}' where id = '{mid}';")
    assert 'tournament is fixed' in err(host, f"update public.matches set tournament_id = '{uuid.uuid4()}' where id = '{mid}';")
    assert 'tournament is fixed' in err(host, f"update public.matches set bracket_game = 2 where id = '{mid}';")
    other = account_user('딴사람')
    assert 'tournament is fixed' in err(other, f"""insert into public.matches(code, host_uid, host_name, game, log, opening, guest_bot)
        values ('123321', '{other}', '방장', 'omok', '{OMOK_LOG}', '{{"round":1,"thrown":[false,false]}}', 'easy');""")
    m = match(mid)
    assert (m['guest_bot'], m['guest_uid'], m['tournament_id']) == ('normal', None, None), m


# --- 작업 2: 토너먼트 표·시작·읽기 권한·예전 앱 막기 ------------------------------
T_LOG = '{"rulesVersion":1,"moves":[]}'


# 새 앱이 앉을 때 알리는 게임별 규칙 버전. T_LOG의 버전과 같다.
NEW_APP = '{"yacht":1,"omok":1,"cuppong":1,"alkkagi":1,"archery":1}'


def tournament_room(humans=4, bots=0, stake=10000, game='archery'):
    """방장(좌석 0)과 새 앱 손님들이 앉아 준비하고 컴퓨터가 뒤를 채운 4인 방."""
    host = account_user('방장')
    rid = as_user(host, f"select public.create_room('{game}', '토너먼트', {stake}, 4::smallint, null, '{NEW_APP}'::jsonb);")
    people = [host]
    for i in range(humans - 1):
        g = account_user(f'손님{i}')
        assert err(g, f"select public.join_room('{rid}', null, true, '{NEW_APP}'::jsonb);") == 'OK'
        assert err(g, f"select public.set_ready('{rid}', true);") == 'OK'
        people.append(g)
    for _ in range(bots):
        as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    return rid, people


def fix(name, value):
    if value is None:
        sql(f"alter database {harness.DB} reset yacht.{name};")
    else:
        sql(f"alter database {harness.DB} set yacht.{name} = '{value}';")


def start_t(host, rid, draw='2,3,0,1', coin=None):
    fix('tournament_draw', draw)
    fix('tournament_coin', coin)
    return json.loads(as_user(host, f"select public.start_room('{rid}', '{T_LOG}'::jsonb);"))


def tstate(uid, tid):
    return json.loads(as_user(uid, f"select public.tournament_state('{tid}');"))


def wallet(uid):
    w = row('wallets', f"uid = '{uid}'")
    return (w['balance'], w['held'])


def holds(tid):
    return sql(f"select coalesce(string_agg(seat::text, ',' order by seat), '') from public.tournament_holds where tournament_id = '{tid}'")


def test_활쏘기_4인_방을_만들_수_있고_컵퐁은_2인만이다():
    host = account_user('방장')
    for game, cap, want in [('archery', 4, 'OK'), ('omok', 4, 'OK'), ('alkkagi', 3, 'invalid capacity'),
                            ('cuppong', 4, 'invalid capacity'), ('yacht', 3, 'OK'), ('archery', 2, 'OK'), ('cuppong', 2, 'OK')]:
        got = err(host, f"select public.create_room('{game}', '방', 10000, {cap}::smallint, null);")
        assert (want == 'OK' and got == 'OK') or (want != 'OK' and want in got), (game, cap, got)


def test_네_자리가_모두_차야_시작한다():
    rid, people = tournament_room(humans=2, bots=1)
    fix('tournament_draw', '2,3,0,1')
    assert 'not ready' in err(people[0], f"select public.start_room('{rid}', '{T_LOG}'::jsonb);")
    assert sql("select count(*) from public.tournaments") == '0'


def test_토너먼트를_모르는_앱은_4인_방에_들어오지_못한다():
    host = account_user('방장')
    rid = as_user(host, "select public.create_room('archery', '넷', 10000, 4::smallint, null);")
    old = account_user('옛앱')
    assert 'rules version mismatch' in err(old, f"select public.join_room('{rid}', null);")
    assert err(old, f"select public.join_room('{rid}', null, true);") == 'OK'
    host2 = account_user('둘방장')
    rid2 = as_user(host2, "select public.create_room('archery', '둘', 10000, 2::smallint, null);")
    guest2 = account_user('둘손님')
    assert err(guest2, f"select public.join_room('{rid2}', null);") == 'OK'
    friend = account_user('초대손님')
    assert err(host, f"select public.invite_to_room('{rid}', '{friend}');") == 'OK'
    inv = json.loads(as_user(friend, "select public.my_invites();"))[0]['id']
    assert 'rules version mismatch' in err(friend, f"select public.respond_invite('{inv}', true);")
    assert err(friend, f"select public.respond_invite('{inv}', true, true);") == 'OK'
    seated = sql(f"select string_agg(uid::text, ',' order by seat) from public.room_seats where room_id = '{rid}'")
    assert seated == f'{host},{old},{friend}', seated


def test_사람_넷이면_대진대로_두_준결승을_열고_넷의_판돈을_묶는다():
    rid, people = tournament_room(humans=4)
    out = start_t(people[0], rid)
    assert out['kind'] == 'tournament', out
    t = out['tournament']
    tid = t['id']
    assert (t['roomId'], t['game'], t['stake'], t['stage'], t['champion']) == (rid, 'archery', 10000, 'semifinals', None), t
    assert t['bracket'] == [2, 3, 0, 1], t
    assert [e['seat'] for e in t['entrants']] == [0, 1, 2, 3] and [e['uid'] for e in t['entrants']] == people, t['entrants']
    assert all(e['bot'] is None for e in t['entrants']) and t['entrants'][0]['name'].startswith('방장#'), t['entrants']
    g = t['games']
    assert g[0]['players'] == [2, 3] and g[1]['players'] == [0, 1] and g[2]['players'] == [None, None], g
    assert g[2] == {'players': [None, None], 'match': None, 'winner': None, 'how': None}, g
    assert t['pot'] == 40000 and t['money'] == {'state': 'held', 'amount': None, 'balanceAfter': None}, t
    a = match(g[0]['match'])
    assert (a['host_uid'], a['guest_uid'], a['stake'], a['bracket_game'], a['tournament_id'], a['room_id']) == \
        (people[2], people[3], None, 0, tid, rid), a
    assert a['opening'] == {'round': 1, 'thrown': [False, False]} and 'bots' not in a['clock'], a
    b = match(g[1]['match'])
    assert (b['host_uid'], b['guest_uid'], b['bracket_game']) == (people[0], people[1], 1), b
    for uid in people:
        assert wallet(uid) == (990000, 10000), uid
    assert holds(tid) == '0,1,2,3'
    assert sql(f"select status || ',' || current_tournament || ',' || coalesce(current_match::text, 'null') from public.rooms where id = '{rid}'") \
        == f'playing,{tid},null'


def test_컴퓨터끼리_준결승은_서버가_바로_정한다():
    rid, people = tournament_room(humans=2, bots=2)
    t = start_t(people[0], rid, coin='1')['tournament']
    assert t['games'][0] == {'players': [2, 3], 'match': None, 'winner': 3, 'how': 'random'}, t['games']
    assert t['games'][1]['players'] == [0, 1] and t['games'][1]['match'] is not None, t['games']
    assert t['entrants'][2]['bot'] == 'normal' and t['entrants'][2]['uid'] is None and t['entrants'][2]['name'] == '컴퓨터 (보통)'
    assert t['pot'] == 20000 and holds(t['id']) == '0,1'


def test_사람과_컴퓨터_준결승은_사람이_좌석_0인_컴퓨터_좌석_판이다():
    rid, people = tournament_room(humans=3, bots=1)
    t = start_t(people[0], rid, draw='3,0,1,2')['tournament']
    assert t['games'][0]['players'] == [0, 3] and t['games'][1]['players'] == [1, 2], t['games']
    a = match(t['games'][0]['match'])
    assert (a['host_uid'], a['guest_uid'], a['guest_bot'], a['clock']['bots']) == (people[0], None, 'normal', [False, True]), a
    assert a['opening']['thrown'] == [False, True], a['opening']


def test_사람이_하나면_판돈_없이_연다():
    rid, people = tournament_room(humans=1, bots=3)
    t = start_t(people[0], rid, draw='0,1,2,3')['tournament']
    assert (t['money']['state'], t['stake'], t['pot']) == ('none', None, 0), t
    assert wallet(people[0]) == (1000000, 0) and holds(t['id']) == ''
    assert match(t['games'][0]['match'])['guest_bot'] == 'normal'


def test_시작하면_참가자의_방_코드_대기_판이_닫히고_묶인_돈이_풀린다():
    rid, people = tournament_room(humans=4)
    code_match, _ = harness.open_room(people[2], game='archery', stake=10000)
    assert wallet(people[2]) == (990000, 10000)
    t = start_t(people[0], rid)['tournament']
    assert match(code_match) is None
    assert sql(f"select count(*) from public.stake_holds where match_id = '{code_match}'") == '0'
    assert wallet(people[2]) == (990000, 10000) and holds(t['id']) == '0,1,2,3'
    assert match(t['games'][0]['match'])['host_uid'] == people[2]


def test_시작할_때_판돈이_모자란_사람이_있으면_아무것도_묶지_않는다():
    rid, people = tournament_room(humans=4)
    sql(f"update public.wallets set balance = 5000 where uid = '{people[2]}';")
    fix('tournament_draw', '2,3,0,1')
    assert 'insufficient funds' in err(people[0], f"select public.start_room('{rid}', '{T_LOG}'::jsonb);")
    assert sql("select count(*) from public.tournaments") == '0'
    assert sql("select count(*) from public.tournament_holds") == '0'
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'waiting'
    assert wallet(people[0]) == (1000000, 0)


def test_토너먼트_참가자는_모든_대진_판을_읽고_다른_사람은_못_읽는다():
    rid, people = tournament_room(humans=4)
    t = start_t(people[0], rid)
    a = t['tournament']['games'][0]['match']
    assert as_user(people[0], f"select count(*) from public.matches where id = '{a}';") == '1'
    assert as_user(people[0], f"with u as (update public.matches set totals = '{{0,0}}' where id = '{a}' returning 1) select count(*) from u;") == '0'
    stranger = account_user('남남')
    assert as_user(stranger, f"select count(*) from public.matches where id = '{a}';") == '0'
    assert as_user(stranger, f"select count(*) from public.tournaments where id = '{t['tournament']['id']}';") == '0'
    assert as_user(people[1], f"select count(*) from public.tournaments where id = '{t['tournament']['id']}';") == '1'
    assert 'tournament not found' in err(stranger, f"select public.tournament_state('{t['tournament']['id']}');")


def cheer(uid, topic):
    sql("grant usage on sequence realtime.messages_id_seq to authenticated;")
    return err(uid, f"""select set_config('test.topic', '{topic}', false);
        insert into realtime.messages(extension, topic, payload) values ('broadcast', '{topic}', '{{"emoji":"👏","seat":0}}');""")


def test_참가자만_토너먼트_채널을_주고받는다():
    rid, people = tournament_room(humans=4)
    t = start_t(people[0], rid)['tournament']
    topic = f"tournament:{t['id']}"
    assert cheer(people[0], topic) == 'OK'
    assert cheer(people[3], topic) == 'OK'
    stranger = account_user('남남')
    assert 'row-level security' in cheer(stranger, topic)
    a = t['games'][0]['match']
    assert 'row-level security' in cheer(people[0], f'match:{a}')
    assert cheer(people[2], f'match:{a}') == 'OK'


def test_대기실_상태에_진행_중인_토너먼트가_보인다():
    rid, people = tournament_room(humans=4)
    tid = start_t(people[0], rid)['tournament']['id']
    st = json.loads(as_user(people[1], f"select public.room_state('{rid}');"))
    assert (st['status'], st['currentTournament'], st['currentMatch']) == ('playing', tid, None), st
    assert json.loads(as_user(people[2], "select public.my_room();"))['currentTournament'] == tid
    assert as_user(people[1], f"select current_tournament from public.rooms where id = '{rid}';") == tid


def test_토너먼트_중인_방은_쓸기와_컴퓨터_판_끝내기가_건드리지_않는다():
    rid, people = tournament_room(humans=4)
    tid = start_t(people[0], rid)['tournament']['id']
    sql(f"update public.room_seats set seen_at = now() - interval '2 minutes' where room_id = '{rid}' and uid = '{people[1]}';")
    sql('select public.rooms_sweep();')
    assert sql(f"select count(*) from public.room_seats where room_id = '{rid}'") == '4'
    assert err(people[0], f"select public.finish_room_bot('{rid}');") == 'OK'
    assert sql(f"select status || ',' || current_tournament from public.rooms where id = '{rid}'") == f'playing,{tid}'
    # 진 사람이 다른 방을 만들어도 토너먼트 방의 좌석은 남는다.
    assert err(people[3], "select public.create_room('omok', '딴방', 10000, 2::smallint, null);") == 'OK'
    assert sql(f"select count(*) from public.room_seats where room_id = '{rid}'") == '4'


# --- 작업 3: 대진 진행 ------------------------------------------------------------
def tget(tid):
    t = row('tournaments', f"id = '{tid}'")
    return t


def opening_to_play(mid, first):
    """두 좌석이 접속해 좌석 0이 가위바위보를 이기고 first가 먼저 둔다. 컴퓨터 손님은 가위를 낸다(bot_hands)."""
    m = match(mid)
    host, guest = m['host_uid'], m['guest_uid']
    present(host, mid)
    if guest:
        present(guest, mid)
    assert throw(host, mid, 0) == 'OK'
    if guest:
        assert throw(guest, mid, 2) == 'OK'
    assert err(host, f"select public.rps_choose('{mid}', {'true' if first == 0 else 'false'});") == 'OK'
    m = match(mid)
    assert m['turn_seat'] == first and m['clock']['phase'] == 'play', m['clock']
    return m


def play_out(mid, winner_seat):
    """두 사람이 가위바위보를 마치고 좌석 0이 첫 수를 둔 뒤 앱이 판을 끝낸다. winner_seat이 None이면 비김이다.
    대진 판은 첫 수 전에 앱이 끝내지 못한다."""
    m = opening_to_play(mid, 0)
    assert move(m['host_uid'], mid, 1) == 'OK'
    w = 'null' if winner_seat is None else winner_seat
    assert err(m['host_uid'], f"""update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished',
        winner_seat = {w} where id = '{mid}';""") == 'OK'
    m = match(mid)
    assert (m['status'], m['winner_seat'], m['end_reason']) == ('finished', winner_seat, None), m


def time_out(mid, loser_seat):
    """진 쪽이 세 번째 마감을 넘겨 서버가 시간 초과로 끝낸다."""
    m = opening_to_play(mid, loser_seat)
    server(f"""update public.matches set clock = clock || jsonb_build_object('misses', jsonb_set('[0,0]'::jsonb, '{{{loser_seat}}}', '2'),
        'deadline', now() - interval '2 seconds') where id = '{mid}';""")
    as_user(m['host_uid'], f"select public.match_tick('{mid}');")
    m = match(mid)
    assert (m['status'], m['end_reason'], m['winner_seat']) == ('finished', 'timeout', 1 - loser_seat), m


def void_out(mid, present_seats=(True, False)):
    """첫 수 전에 자리에 없는 쪽의 몫이 다 되어 서버가 무효로 끝낸다."""
    m = match(mid)
    uids = [m['host_uid'], m['guest_uid']]
    for s, here in enumerate(present_seats):
        if here and uids[s]:
            present(uids[s], mid)
    for s, here in enumerate(present_seats):
        if not here:
            server(f"""update public.matches set clock = jsonb_set(clock, '{{awaySince,{s}}}', to_jsonb(now() - interval '301 seconds'))
                       where id = '{mid}';""")
    sql('select public.clock_sweep();')
    m = match(mid)
    assert (m['status'], m['end_reason']) == ('abandoned', 'void'), m
    return m


def started4(humans=4, bots=0, draw='2,3,0,1', coin=None, stake=10000):
    rid, people = tournament_room(humans=humans, bots=bots, stake=stake)
    t = start_t(people[0], rid, draw=draw, coin=coin)['tournament']
    return rid, people, t['id'], t


def games(tid):
    return tget(tid)['games']


def test_두_준결승이_끝나면_결승을_열고_결승이_끝나면_우승자와_방이_대기로_돌아온다():
    rid, people, tid, t = started4()
    a, b = t['games'][0]['match'], t['games'][1]['match']
    play_out(a, 0)
    g = games(tid)
    assert g[0] == {'players': [2, 3], 'match': a, 'winner': 2, 'how': 'played'}, g
    assert sql(f"select count(*) from public.matches where tournament_id = '{tid}' and bracket_game = 2") == '0'
    assert tget(tid)['stage'] == 'semifinals'
    play_out(b, 1)
    t2 = tget(tid)
    assert t2['stage'] == 'final' and t2['games'][1]['winner'] == 1, t2
    assert t2['games'][2]['players'] == [2, 1] and t2['games'][2]['match'] is not None, t2['games']
    f = match(t2['games'][2]['match'])
    assert (f['host_uid'], f['guest_uid'], f['bracket_game'], f['tournament_id'], f['stake']) == (people[2], people[1], 2, tid, None), f
    assert f['opening'] == {'round': 1, 'thrown': [False, False]}
    play_out(f['id'], 0)
    t3 = tget(tid)
    assert (t3['champion'], t3['stage']) == (2, 'finished'), t3
    assert t3['games'][2] == {'players': [2, 1], 'match': f['id'], 'winner': 2, 'how': 'played'}, t3['games']
    assert t3['finished_at'] is not None
    assert sql(f"select status || ',' || coalesce(current_tournament::text, 'null') from public.rooms where id = '{rid}'") == 'waiting,null'
    assert sql(f"select bool_or(ready) from public.room_seats where room_id = '{rid}' and uid is not null") == 'f'
    assert tstate(people[3], tid)['stage'] == 'finished'


def test_준결승이_비기면_같은_두_사람이_가위바위보부터_다시_둔다():
    rid, people, tid, t = started4()
    a = t['games'][0]['match']
    play_out(a, None)
    g = games(tid)
    assert g[0]['match'] != a and g[0]['winner'] is None and g[0]['how'] is None, g
    n = match(g[0]['match'])
    assert (n['host_uid'], n['guest_uid'], n['bracket_game'], n['status']) == (people[2], people[3], 0, 'playing'), n
    assert n['opening'] == {'round': 1, 'thrown': [False, False]}, n['opening']
    old = match(a)
    assert (old['status'], old['winner_seat']) == ('finished', None)


def test_첫_수_전에_한_사람만_있으면_그_사람이_올라간다():
    rid, people, tid, t = started4()
    void_out(t['games'][0]['match'], (True, False))
    g = games(tid)
    assert (g[0]['winner'], g[0]['how']) == (2, 'present'), g


def test_둘_다_없으면_둘_다_떨어지고_다른_준결승_승자가_부전승으로_우승한다():
    rid, people, tid, t = started4()
    void_out(t['games'][0]['match'], (False, False))
    g = games(tid)
    assert (g[0]['winner'], g[0]['how']) == (None, 'bothOut'), g
    play_out(t['games'][1]['match'], 0)
    t2 = tget(tid)
    assert t2['games'][2]['how'] == 'walkover' and t2['games'][2]['winner'] == 0 and t2['games'][2]['match'] is None, t2['games']
    assert (t2['champion'], t2['stage']) == (0, 'finished'), t2
    assert sql(f"select count(*) from public.matches where tournament_id = '{tid}' and bracket_game = 2") == '0'
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'waiting'


def test_두_준결승이_모두_비면_판_전체가_무효로_돌아간다():
    rid, people, tid, t = started4()
    void_out(t['games'][0]['match'], (False, False))
    void_out(t['games'][1]['match'], (False, False))
    t2 = tget(tid)
    assert (t2['stage'], t2['money'], t2['champion']) == ('void', 'refunded', None), t2
    for uid in people:
        assert wallet(uid) == (1000000, 0), uid
    assert holds(tid) == ''
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'waiting'


def test_결승에_둘_다_없으면_판_전체가_무효다():
    rid, people, tid, t = started4()
    play_out(t['games'][0]['match'], 0)
    play_out(t['games'][1]['match'], 0)
    f = games(tid)[2]['match']
    void_out(f, (False, False))
    t2 = tget(tid)
    assert (t2['stage'], t2['money'], t2['games'][2]['how']) == ('void', 'refunded', 'bothOut'), t2
    assert all(wallet(uid) == (1000000, 0) for uid in people)


def test_결승이_컴퓨터끼리면_서버가_바로_정한다():
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=1, bots=3, draw='0,1,2,3', coin='0')
    g = t['games']
    assert g[1] == {'players': [2, 3], 'match': None, 'winner': 2, 'how': 'random'}, g
    time_out(g[0]['match'], 0)
    t2 = tget(tid)
    assert t2['games'][0]['winner'] == 1 and t2['games'][0]['how'] == 'played', t2['games']
    assert t2['games'][2] == {'players': [1, 2], 'match': None, 'winner': 1, 'how': 'random'}, t2['games']
    assert (t2['champion'], t2['stage']) == (1, 'finished'), t2
    assert sql(f"select count(*) from public.matches where tournament_id = '{tid}' and bracket_game = 2") == '0'


def test_컴퓨터와의_판이_첫_수_전에_깨지면_컴퓨터가_올라간다():
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=3, bots=1, draw='0,1,2,3')
    b = t['games'][1]['match']
    assert match(b)['guest_bot'] == 'normal'
    void_out(b, (False, True))
    assert games(tid)[1]['winner'] == 3 and games(tid)[1]['how'] == 'present'


def test_판_도중_나가면_상대가_올라간다():
    rid, people, tid, t = started4()
    a, b = t['games'][0]['match'], t['games'][1]['match']
    opening_to_play(a, 0)
    assert move(people[2], a, 1) == 'OK'
    assert err(people[2], f"select public.leave_match('{a}');") == 'OK'
    m = match(a)
    assert (m['status'], m['end_reason'], m['winner_seat']) == ('finished', 'away', 1), m
    assert m['clock']['present'][0] is False
    assert (games(tid)[0]['winner'], games(tid)[0]['how']) == (3, 'played')
    # 첫 수 전에 나가도 나간 사람이 지고 상대가 올라간다.
    present(people[0], b); present(people[1], b)
    assert err(people[1], f"select public.leave_match('{b}');") == 'OK'
    m = match(b)
    assert (m['status'], m['end_reason'], m['winner_seat']) == ('finished', 'away', 0), m
    assert (games(tid)[1]['winner'], games(tid)[1]['how']) == (0, 'played')
    assert tget(tid)['stage'] == 'final'


def test_일반_2인_판은_나가기를_받지_않는다():
    host = account_user('둘방장'); guest = account_user('둘손님')
    mid, c = harness.open_room(host, game='omok')
    assert harness.join(guest, c, game='omok') == 'OK'
    assert 'not a group match' in err(host, f"select public.leave_match('{mid}');")


def test_결승을_기다리는_사람은_다른_방에서_판을_열_수_없다():
    rid, people, tid, t = started4()
    play_out(t['games'][0]['match'], 0)
    for uid, want in [(people[2], 'match in progress'), (people[3], 'OK')]:
        r2 = as_user(uid, "select public.create_room('omok', '딴판', 10000, 2::smallint, null);")
        g2 = account_user('딴손님')
        assert err(g2, f"select public.join_room('{r2}', null);") == 'OK'
        assert err(g2, f"select public.set_ready('{r2}', true);") == 'OK'
        got = err(uid, f"select public.start_room('{r2}', '{OMOK_LOG}'::jsonb);")
        assert (want == 'OK' and got == 'OK') or (want != 'OK' and want in got), (uid, got)
    assert 'match in progress' in harness.err(people[2], f"""insert into public.matches(code, host_uid, host_name, game, log, opening)
        values ('654456', '{people[2]}', '방장', 'omok', '{OMOK_LOG}', '{{"round":1,"thrown":[false,false]}}');""")


def test_대진_진행은_여러_번_불러도_결승을_하나만_연다():
    rid, people, tid, t = started4()
    play_out(t['games'][0]['match'], 0)
    play_out(t['games'][1]['match'], 0)
    sql(f"select public.tournament_advance('{tid}'); select public.tournament_advance('{tid}'); select public.tournament_sweep();")
    assert sql(f"select count(*) from public.matches where tournament_id = '{tid}' and bracket_game = 2") == '1'
    assert sql("select count(*) from cron.jobs where name = 'tournament-sweep'") == '1'


def test_쓸기가_놓친_끝을_이어_받는다():
    rid, people, tid, t = started4()
    a = t['games'][0]['match']
    play_out(a, 0)
    # 끝 트리거가 실패해 진행을 놓친 것처럼 되돌린다.
    sql(f"update public.tournaments set games = jsonb_set(games, '{{0}}', jsonb_build_object('players', '[2,3]'::jsonb, 'match', '{a}', 'winner', null, 'how', null)) where id = '{tid}';")
    sql('select public.tournament_sweep();')
    assert games(tid)[0]['winner'] == 2


# --- 작업 4: 토너먼트 판돈과 결과 확인 ---------------------------------------------
def report(uid, mid, winner, finished=True):
    w = 'null' if winner is None else winner
    return err(uid, f"select public.report_match_result('{mid}', {str(finished).lower()}, {w}::smallint);")


def money(tid):
    return tget(tid)['money']


def entry(uid, tid):
    out = sql(f"""select json_build_array(kind, amount, opponent, match_id) from public.wallet_entries
                   where uid = '{uid}' and match_id = '{tid}' and kind in ('win', 'loss')""")
    return json.loads(out) if out else None


def delete_account(uid):
    ghost = harness.new_user()
    sql(f"set role service_role; select public.prepare_account_deletion('{uid}', '{ghost}');")
    return ghost


def final_of(tid):
    return games(tid)[2]['match']


def test_사람_넷이면_우승자가_네_판돈을_모두_받고_합이_0이다():
    rid, people, tid, t = started4()
    time_out(t['games'][0]['match'], 1)
    time_out(t['games'][1]['match'], 1)
    assert money(tid) == 'held'
    time_out(final_of(tid), 1)
    t2 = tget(tid)
    assert (t2['stage'], t2['champion'], t2['money']) == ('finished', 2, 'settled'), t2
    assert wallet(people[2]) == (1030000, 0)
    for uid in (people[0], people[1], people[3]):
        assert wallet(uid) == (990000, 0), uid
    assert sum(sum(wallet(u)) for u in people) == 4000000
    assert entry(people[2], tid) == ['win', 30000, '4인 토너먼트', tid]
    assert entry(people[0], tid) == ['loss', -10000, '4인 토너먼트', tid]
    assert holds(tid) == ''


def test_우승자가_컴퓨터면_가장_높이_올라간_사람이_받는다():
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=2, bots=2, draw='0,2,1,3')
    a, b = t['games'][0]['match'], t['games'][1]['match']
    assert t['games'][0]['players'] == [0, 2] and t['games'][1]['players'] == [1, 3], t['games']
    play_out(a, 0)
    assert report(people[0], a, 0) == 'OK'
    time_out(b, 0)
    f = final_of(tid)
    assert match(f)['guest_bot'] == 'normal' and tget(tid)['games'][2]['players'] == [0, 3]
    assert err(people[0], f"select public.leave_match('{f}');") == 'OK'
    t2 = tget(tid)
    assert (t2['champion'], t2['money']) == (3, 'settled'), t2
    assert wallet(people[0]) == (1010000, 0) and wallet(people[1]) == (990000, 0)


def test_사람이_모두_같은_단계에서_떨어지면_모두_돌려받는다():
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=2, bots=2, draw='0,2,1,3', coin='0')
    time_out(t['games'][0]['match'], 0)
    time_out(t['games'][1]['match'], 0)
    t2 = tget(tid)
    assert (t2['stage'], t2['champion'], t2['money']) == ('finished', 2, 'refunded'), t2
    assert wallet(people[0]) == (1000000, 0) and wallet(people[1]) == (1000000, 0)


def reported_semis():
    """두 준결승을 앱이 끝내고 결승은 서버가 끝낸다(우승 좌석 2). 보고는 아직 없다."""
    rid, people, tid, t = started4()
    a, b = t['games'][0]['match'], t['games'][1]['match']
    play_out(a, 0)
    play_out(b, 0)
    time_out(final_of(tid), 1)
    return people, tid, a, b


def test_앱이_끝낸_판은_사람_보고가_모두_같아야_바로_정산한다():
    people, tid, a, b = reported_semis()
    t2 = tget(tid)
    assert (t2['stage'], t2['champion'], t2['money']) == ('finished', 2, 'pending'), t2
    assert t2['money_due'] is not None
    for uid, mid in [(people[2], a), (people[3], a), (people[0], b)]:
        assert report(uid, mid, 0) == 'OK'
    assert money(tid) == 'pending'
    assert report(people[1], b, 0) == 'OK'
    assert money(tid) == 'settled'
    assert wallet(people[2]) == (1030000, 0)


def test_보고가_다르면_모두_돌려주고_관리자에게_알리며_대진은_이어진다():
    rid, people, tid, t = started4()
    a, b = t['games'][0]['match'], t['games'][1]['match']
    play_out(a, 0)
    assert report(people[3], a, 1) == 'OK'
    assert money(tid) == 'disputed'
    for uid in people:
        assert wallet(uid) == (1000000, 0), uid
    assert sql(f"select count(*) from public.wallet_disputes where match_id = '{a}'") == '1'
    assert sql("select count(*) from net.calls where body ->> 'table' = 'wallet_disputes'") == '1'
    play_out(b, 0)
    f = final_of(tid)
    assert f is not None and match(f)['status'] == 'playing'
    time_out(f, 1)
    assert (tget(tid)['stage'], money(tid)) == ('finished', 'disputed')
    assert all(wallet(uid) == (1000000, 0) for uid in people)


def test_보고가_모자라도_10분_뒤_대진대로_정산한다():
    people, tid, a, b = reported_semis()
    assert report(people[2], a, 0) == 'OK'
    sql('select public.tournament_sweep();')
    assert money(tid) == 'pending'
    sql(f"update public.tournaments set money_due = now() - interval '1 second' where id = '{tid}';")
    sql('select public.tournament_sweep();')
    assert money(tid) == 'settled'
    assert wallet(people[2]) == (1030000, 0) and wallet(people[1]) == (990000, 0)


def test_판_중에_계정을_지우면_판돈은_판에_남고_상대가_올라간다():
    rid, people, tid, t = started4()
    a, b = t['games'][0]['match'], t['games'][1]['match']
    opening_to_play(a, 0)
    assert move(people[2], a, 1) == 'OK'
    ghost = delete_account(people[2])
    m = match(a)
    assert (m['status'], m['end_reason'], m['winner_seat'], m['host_uid']) == ('finished', 'away', 1, ghost), m
    t2 = tget(tid)
    assert (t2['games'][0]['winner'], t2['games'][0]['how']) == (3, 'played'), t2['games']
    assert t2['forfeit'] == 10000 and holds(tid) == '0,1,3', t2
    e = t2['entrants'][2]
    assert (e['name'], e['uid'], e['left'], e['bot']) == ('탈퇴한 사용자', ghost, True, None), e
    sql(f"delete from auth.users where id = '{people[2]}';")
    time_out(b, 1)
    time_out(final_of(tid), 1)
    t3 = tget(tid)
    assert (t3['champion'], t3['money']) == (3, 'settled'), t3
    assert wallet(people[3]) == (1030000, 0)
    assert wallet(people[0]) == (990000, 0) and wallet(people[1]) == (990000, 0)


def test_결승을_기다리던_사람이_계정을_지우면_결승_상대가_올라간다():
    rid, people, tid, t = started4()
    time_out(t['games'][0]['match'], 1)
    delete_account(people[2])
    sql(f"delete from auth.users where id = '{people[2]}';")
    time_out(t['games'][1]['match'], 1)
    t2 = tget(tid)
    assert t2['games'][2] == {'players': [2, 0], 'match': None, 'winner': 0, 'how': 'present'}, t2['games']
    assert (t2['champion'], t2['stage'], t2['money']) == (0, 'finished', 'settled'), t2
    assert wallet(people[0]) == (1030000, 0)


def test_내_돈_결과를_토너먼트_상태로_읽는다():
    rid, people, tid, t = started4()
    assert tstate(people[0], tid)['money'] == {'state': 'held', 'amount': None, 'balanceAfter': None}
    time_out(t['games'][0]['match'], 1)
    time_out(t['games'][1]['match'], 1)
    time_out(final_of(tid), 1)
    assert tstate(people[2], tid)['money'] == {'state': 'settled', 'amount': 30000, 'balanceAfter': 1030000}
    m = tstate(people[1], tid)['money']
    assert (m['state'], m['amount'], m['balanceAfter']) == ('settled', -10000, 990000), m


# --- 작업 5: 전적과 결승 알림 --------------------------------------------------------
def record(uid, game='archery'):
    out = as_user(uid, f"""select coalesce((select json_build_array(wins, losses, draws) from public.account_records
                                where uid = '{uid}' and game = '{game}'), '[0,0,0]'::json);""")
    return tuple(json.loads(out))


def finished4():
    """사람 넷이 서버 시간 초과로 끝까지 둔 토너먼트(우승 좌석 2, 준우승 0, 준결승 탈락 3·1)."""
    rid, people, tid, t = started4()
    time_out(t['games'][0]['match'], 1)
    time_out(t['games'][1]['match'], 1)
    time_out(final_of(tid), 1)
    assert (tget(tid)['stage'], tget(tid)['champion']) == ('finished', 2)
    return people, tid


def test_토너먼트는_전적에_한_판으로_센다():
    people, tid = finished4()
    assert record(people[2]) == (1, 0, 0)
    assert record(people[0]) == (0, 1, 0)
    assert record(people[3]) == (0, 1, 0)
    got = json.loads(sql(f"select public.account_game_record('{people[2]}', 'archery');"))
    assert got == {'wins': 1, 'games': 1}, got
    assert json.loads(sql(f"select public.account_game_record('{people[1]}', 'archery');")) == {'wins': 0, 'games': 1}
    assert sql(f"select public.tournament_outcome(t, 0) from public.tournaments t where id = '{tid}'") == 'loss'


def test_사람이_모두_같은_순위면_무승부로_센다():
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=2, bots=2, draw='0,2,1,3', coin='0')
    time_out(t['games'][0]['match'], 0)
    time_out(t['games'][1]['match'], 0)
    assert tget(tid)['stage'] == 'finished'
    assert record(people[0]) == (0, 0, 1) and record(people[1]) == (0, 0, 1)
    assert json.loads(sql(f"select public.account_game_record('{people[0]}', 'archery');")) == {'wins': 0, 'games': 1}


def test_예전_전적_뷰는_토너먼트_판을_세지_않는다():
    people, tid = finished4()
    for uid in people:
        assert as_user(uid, f"select count(*) from public.records where player = '{uid}';") == '0', uid
    # 일반 2인 판은 그대로 센다.
    host = account_user('둘방장'); guest = account_user('둘손님')
    mid, c = harness.open_room(host, game='archery')
    assert harness.join(guest, c, game='archery') == 'OK'
    harness.start_play(mid, host, guest)
    assert err(host, f"update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished', winner_seat = 0 where id = '{mid}';") == 'OK'
    assert as_user(host, f"select wins from public.records where player = '{host}' and game = 'archery';") == '1'


def test_무효_토너먼트는_전적에_없다():
    rid, people, tid, t = started4()
    void_out(t['games'][0]['match'], (False, False))
    void_out(t['games'][1]['match'], (False, False))
    assert tget(tid)['stage'] == 'void'
    for uid in people:
        assert record(uid) == (0, 0, 0), uid
        assert json.loads(sql(f"select public.account_game_record('{uid}', 'archery');")) == {'wins': 0, 'games': 0}


def final_hooks(tid):
    return sql(f"""select count(*) from net.calls where body ->> 'table' = 'tournaments'
                    and body -> 'record' ->> 'id' = '{tid}' and body -> 'record' ->> 'stage' = 'final'
                    and body -> 'old_record' ->> 'stage' = 'semifinals'""")


def test_결승이_열리면_결승_진출자_웹훅을_보낸다():
    rid, people, tid, t = started4()
    time_out(t['games'][0]['match'], 1)
    assert final_hooks(tid) == '0'
    time_out(t['games'][1]['match'], 1)
    assert final_hooks(tid) == '1'
    body = json.loads(sql(f"select body from net.calls where body ->> 'table' = 'tournaments' and body -> 'record' ->> 'id' = '{tid}'"))
    assert body['record']['games'][2]['players'] == [2, 0] and body['record']['games'][2]['match'] is not None, body
    time_out(final_of(tid), 1)
    assert sql(f"select count(*) from net.calls where body ->> 'table' = 'tournaments' and body -> 'record' ->> 'id' = '{tid}'") == '1'


def test_컴퓨터끼리_결승이면_결승_웹훅이_없다():
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=1, bots=3, draw='0,1,2,3', coin='0')
    time_out(t['games'][0]['match'], 0)
    assert tget(tid)['stage'] == 'finished'
    assert sql(f"select count(*) from net.calls where body ->> 'table' = 'tournaments'") == '0'


# --- 18b 최종 수정과 함께 돌기 -----------------------------------------------------
# 20261104가 다시 정의한 start_room·ensure_match_available이 18b의 첫 로그 인원 검사와 빠진 좌석 판정을 지우지 않고,
# 그 둘이 토너먼트를 막지도 않는지 본다. 요트 3–4좌석 판 도우미는 18b 시험에서 빌린다(모듈로 들여와 그쪽 시험은 돌지 않는다).
import test_group as group


def tournament_with_bots(host, title='토너먼트'):
    rid = as_user(host, f"select public.create_room('archery', '{title}', 10000, 4::smallint, null);")
    for _ in range(3):
        as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    return rid


def test_토너먼트_시작은_요트_다인_판의_첫_로그_인원_검사를_받지_않는다():
    # 대진 판은 2좌석이라 4인 방이어도 첫 로그에 playerCount가 없다. 'log seats mismatch'는 요트 3–4좌석 판에만 걸린다.
    assert 'playerCount' not in T_LOG
    rid, people = tournament_room(humans=4)
    t = start_t(people[0], rid)
    assert t['kind'] == 'tournament', t
    for g in t['tournament']['games'][:2]:
        m = match(g['match'])
        assert m['seat_count'] == 2 and m['log'] == json.loads(T_LOG), m
    rid, p = group.group_room(humans=4, bots=0)
    assert 'log seats mismatch' in err(p[0], f"select public.start_room('{rid}', '{T_LOG}'::jsonb);")


def test_N좌석_판에서_빠진_사람은_토너먼트를_열고_남은_사람은_막힌다():
    mid, p = group.playing(4)
    assert group.first_move(p[0], mid) == 'OK'
    assert err(p[0], f"select public.leave_match('{mid}');") == 'OK'
    assert group.match(mid)['status'] == 'playing'
    t = start_t(p[0], tournament_with_bots(p[0]))
    assert t['kind'] == 'tournament', t
    rid2 = tournament_with_bots(p[1], '남은사람')
    assert 'match in progress' in err(p[1], f"select public.start_room('{rid2}', '{T_LOG}'::jsonb);")
    # 빠진 방장은 이제 대진 판(사람 대 컴퓨터 준결승)에 앉아 있으므로 다른 방에서 판을 열지 못한다.
    r3 = as_user(p[0], "select public.create_room('omok', '딴판', 10000, 2::smallint, null);")
    g3 = account_user('딴손님')
    assert err(g3, f"select public.join_room('{r3}', null);") == 'OK'
    assert err(g3, f"select public.set_ready('{r3}', true);") == 'OK'
    assert 'match in progress' in err(p[0], f"select public.start_room('{r3}', '{OMOK_LOG}'::jsonb);")


# --- 최종 검토 수정 ----------------------------------------------------------------
# 방장 앱이 보낸 첫 로그를 다른 사람 앱이 열 수 없으면 아무도 접속하지 못해 "자리에 있던 쪽" 규칙으로 방장이 판돈을 가져간다.
# 앉을 때 앱이 게임별 규칙 버전을 알리고, 토너먼트 시작은 첫 로그 모양과 사람 좌석의 버전을 본다.
def versions(v=1):
    return f'{{"yacht":{v},"omok":{v},"cuppong":{v},"alkkagi":{v},"archery":{v}}}'


def versioned_room(guest_versions, host_version=1, game='archery', bots=0):
    """방장(좌석 0)이 host_version으로 방을 만들고, 손님마다 알린 버전(None이면 알리지 않음)으로 앉아 준비한다."""
    host = account_user('방장')
    hv = 'null' if host_version is None else f"'{versions(host_version)}'::jsonb"
    rid = as_user(host, f"select public.create_room('{game}', '토너먼트', 10000, 4::smallint, null, {hv});")
    people = [host]
    for i, v in enumerate(guest_versions):
        g = account_user(f'손님{i}')
        gv = 'null' if v is None else f"'{versions(v)}'::jsonb"
        assert err(g, f"select public.join_room('{rid}', null, true, {gv});") == 'OK'
        assert err(g, f"select public.set_ready('{rid}', true);") == 'OK'
        people.append(g)
    for _ in range(bots):
        as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    return rid, people


def seat_versions(rid):
    return sql(f"select string_agg(coalesce(rules_version::text, 'null'), ',' order by seat) from public.room_seats where room_id = '{rid}'")


def try_start(host, rid, log, draw='0,1,2,3'):
    fix('tournament_draw', draw)
    fix('tournament_coin', None)
    return err(host, f"select public.start_room('{rid}', '{log}'::jsonb);")


def nothing_started(rid, people):
    assert sql("select count(*) from public.tournaments") == '0'
    assert sql("select count(*) from public.matches where tournament_id is not null") == '0'
    assert sql(f"select status from public.rooms where id = '{rid}'") == 'waiting'
    for uid in people:
        assert wallet(uid) == (1000000, 0), uid


def test_앉을_때_알린_게임별_규칙_버전을_좌석에_적는다():
    rid, people = versioned_room([1, 2, None], host_version=1)
    assert seat_versions(rid) == '1,1,2,null'
    # 이미 앉은 사람이 다시 들어오면(앱을 업데이트한 뒤처럼) 새로 알린 버전으로 고친다.
    assert err(people[2], f"select public.join_room('{rid}', null, true, '{versions(1)}'::jsonb);") == 'OK'
    assert seat_versions(rid) == '1,1,1,null'
    # 초대 수락도 같은 길이다. 방이 차 있으면 한 자리를 비운다.
    assert err(people[3], f"select public.leave_room('{rid}');") == 'OK'
    friend = account_user('초대손님')
    assert err(people[0], f"select public.invite_to_room('{rid}', '{friend}');") == 'OK'
    inv = json.loads(as_user(friend, "select public.my_invites();"))[0]['id']
    assert err(friend, f"select public.respond_invite('{inv}', true, true, '{versions(3)}'::jsonb);") == 'OK'
    assert seat_versions(rid) == '1,1,1,3'
    # 정수가 아닌 버전은 오류 없이 적지 않는다.
    for odd_versions in ['{"omok":"3"}', '{"omok":"abc"}', '{"omok":2.5}', '{"omok":1e40}', '[3]', '7']:
        odd = account_user('이상한앱')
        rid2 = as_user(odd, f"select public.create_room('omok', '둘', 10000, 2::smallint, null, '{odd_versions}'::jsonb);")
        assert seat_versions(rid2) == 'null', odd_versions


def test_대진_판_첫_로그는_빈_수와_선공_없는_정수_규칙_버전만_받는다():
    rid, people = versioned_room([1, 1, 1])
    for bad in ['{"rulesVersion":1,"moves":[{"x":1,"y":1}]}',
                '{"rulesVersion":1,"moves":[],"opening":{"firstSeat":0,"seed":1}}',
                '{"rulesVersion":"1","moves":[]}',
                '{"rulesVersion":1.5,"moves":[]}',
                '{"moves":[]}',
                '{"rulesVersion":1}',
                '[1]']:
        assert 'invalid log' in try_start(people[0], rid, bad), bad
    nothing_started(rid, people)
    # 서버가 읽는 두 키만 남겨 대진 판을 연다.
    assert try_start(people[0], rid, '{"rulesVersion":1,"moves":[],"opening":null,"extra":7}') == 'OK'
    logs = sql("select string_agg(distinct log::text, ' | ') from public.matches where tournament_id is not null")
    assert json.loads(logs) == {'rulesVersion': 1, 'moves': []}, logs
    assert json.loads(sql("select log from public.tournaments"))== {'rulesVersion': 1, 'moves': []}


def test_사람_좌석의_규칙_버전이_첫_로그와_다르면_토너먼트를_시작하지_않는다():
    rid, people = versioned_room([1, 2, 1])
    assert 'rules version mismatch' in try_start(people[0], rid, T_LOG)
    nothing_started(rid, people)
    # 버전을 알리지 않고 앉은 사람도 같다.
    rid2, people2 = versioned_room([1, None, 1])
    assert 'rules version mismatch' in try_start(people2[0], rid2, T_LOG)
    # 다시 들어와 같은 버전을 알리면 시작한다.
    assert err(people[2], f"select public.join_room('{rid}', null, true, '{versions(1)}'::jsonb);") == 'OK'
    assert try_start(people[0], rid, T_LOG) == 'OK'
    assert sql("select stage from public.tournaments") == 'semifinals'


def test_방장이_남이_열_수_없는_로그로_시작하면_거절하고_판돈을_묶지_않는다():
    # 탐침: 다른 셋은 규칙 버전 1인데 방장이 999로 시작하면, 아무도 판을 열지 못한 채 방장만 자리에 있어 방장이 판돈을 모두 가져갔다.
    rid, people = versioned_room([1, 1, 1])
    assert 'rules version mismatch' in try_start(people[0], rid, '{"rulesVersion":999,"moves":[]}')
    nothing_started(rid, people)


def test_사람이_하나면_버전_검사는_첫_로그_모양만_본다():
    rid, people = versioned_room([], host_version=None, bots=3)
    assert 'invalid log' in try_start(people[0], rid, '{"rulesVersion":1,"moves":[1]}')
    assert try_start(people[0], rid, '{"rulesVersion":5,"moves":[]}') == 'OK'


def test_2인_방과_요트_방은_좌석의_규칙_버전을_보지_않는다():
    host = account_user('둘방장')
    rid = as_user(host, f"select public.create_room('archery', '둘', 10000, 2::smallint, null, '{versions(1)}'::jsonb);")
    guest = account_user('둘손님')
    assert err(guest, f"select public.join_room('{rid}', null, true, '{versions(9)}'::jsonb);") == 'OK'
    assert err(guest, f"select public.set_ready('{rid}', true);") == 'OK'
    assert err(host, f"select public.start_room('{rid}', '{T_LOG}'::jsonb);") == 'OK'
    rid, p = group.group_room(humans=3, bots=0)
    assert err(p[1], f"select public.join_room('{rid}', null, true, '{versions(9)}'::jsonb);") == 'OK'
    assert err(p[0], f"select public.start_room('{rid}', '{group.yacht_log(3)}'::jsonb);") == 'OK'


# 첫 수 전에 스스로 나가도 나간 사람이 진다. 상대가 추첨 연출(약 8초) 중이라 아직 접속 소식이 없어도 상대가 올라간다.
def test_첫_수_전에_나가면_상대가_아직_들어오지_않았어도_상대가_올라간다():
    rid, people, tid, t = started4()
    a = t['games'][0]['match']
    present(people[2], a)
    assert err(people[2], f"select public.leave_match('{a}');") == 'OK'
    m = match(a)
    assert (m['status'], m['end_reason'], m['winner_seat']) == ('finished', 'away', 1), m
    assert m['clock']['present'][0] is False
    assert (games(tid)[0]['winner'], games(tid)[0]['how']) == (3, 'played'), games(tid)[0]
    # 가위바위보 전 컴퓨터 판에서 나가도 컴퓨터가 올라간다.
    bot_hands('1:2222')
    rid, people, tid, t = started4(humans=3, bots=1, draw='0,1,2,3')
    b = t['games'][1]['match']
    assert err(people[2], f"select public.leave_match('{b}');") == 'OK'
    assert (games(tid)[1]['winner'], games(tid)[1]['how']) == (3, 'played'), games(tid)[1]


# 앱이 첫 수 전에 대진 판을 끝내면(비김을 거듭 쓰면 재대국이 끝없이 열리고, 가위바위보 전에 이겼다고 쓸 수도 있다) 서버가 거절한다.
def test_대진_판은_첫_수_전에_앱이_끝내지_못한다():
    rid, people, tid, t = started4()
    a = t['games'][0]['match']
    finish = "update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished', winner_seat = {w} where id = '{m}';"
    # 가위바위보 전
    for w in ('null', '0', '1'):
        assert 'match not started' in err(people[2], finish.format(w=w, m=a)), w
    # 가위바위보 뒤 첫 수 전
    opening_to_play(a, 0)
    assert 'match not started' in err(people[2], finish.format(w='null', m=a))
    assert match(a)['status'] == 'playing'
    assert sql(f"select count(*) from public.matches where tournament_id = '{tid}' and bracket_game = 0") == '1'
    # 첫 수 뒤에는 앱이 끝낸다.
    assert move(people[2], a, 1) == 'OK'
    assert err(people[3], finish.format(w='null', m=a)) == 'OK'
    assert sql(f"select count(*) from public.matches where tournament_id = '{tid}' and bracket_game = 0") == '2'
    # 서버가 판정하는 길(첫 수 전 몫 소진의 무효)은 그대로다.
    void_out(t['games'][1]['match'], (True, False))
    assert (games(tid)[1]['winner'], games(tid)[1]['how']) == (0, 'present')
    # 대진 판이 아닌 2인 판은 그대로 끝낼 수 있다.
    host = account_user('둘방장'); guest = account_user('둘손님')
    mid, c = harness.open_room(host, game='archery')
    assert harness.join(guest, c, game='archery') == 'OK'
    harness.start_play(mid, host, guest)
    assert err(host, finish.format(w='0', m=mid)) == 'OK'


if __name__ == '__main__':
    run_tests(dict(globals()))
