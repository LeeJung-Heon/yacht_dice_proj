"""P18b 요트 3–4인: 좌석 수만큼 넓힌 판, 여럿이 내는 가위바위보, 빠짐, 순위 정산, 전적·알림."""
import json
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


if __name__ == '__main__':
    run_tests(globals())
