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


if __name__ == '__main__':
    run_tests(dict(globals()))
