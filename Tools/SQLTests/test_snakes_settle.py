"""P21b 뱀주사위 시계·대신 굴리기·나가기·판돈 넘기기: 30초를 넘기면 서버가 대신 굴려 놓침을 세고(더블이어도 놓침은 이어진다),
세 번 이어 넘기거나 자리 비움 몫이 다하거나 스스로 나가거나 계정을 지운 사람은 엔진에서도 나가 판돈을 잃으며,
사람이 하나 남거나 누가 100에 닿는 쓰기에서 사람 1등들이 나간 사람 몫까지 사람 판돈 합을 똑같이 나눈다."""
import json
from harness import *
import test_snakes_online as online
import test_snakes_rooms as rooms

MAN = 10000
match, state, roll, put, server = online.match, online.state, online.roll, online.put, online.server
wallet, settlement, entries = online.wallet, online.settlement, online.entries


def expire(mid, misses=None, seconds=2):
    """지금 차례의 마감을 지나게 한다."""
    extra = f", 'misses', '{json.dumps(misses)}'::jsonb" if misses is not None else ''
    server(f"""update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '{seconds} seconds'{extra})
               where id = '{mid}';""")


def tick(uid, mid, dice=None):
    return json.loads(as_user(uid, online.dice_prefix(dice) + f"select public.match_tick('{mid}')::text;"))


def leave(uid, mid, dice=None):
    return as_user(uid, online.dice_prefix(dice) + f"select public.leave_match('{mid}')::text;")


def money(uid, mid):
    return json.loads(as_user(uid, f"select public.match_money('{mid}')::text;"))


def other_than(users, *seats):
    return next(u for k, u in enumerate(users) if u and k not in seats)


def test_마감을_넘기면_서버가_대신_굴리고_놓침을_센다():
    mid, users, _ = online.started()
    turn = match(mid)['turn_seat']
    before = match(mid)['event_count']
    expire(mid)
    tick(users[1 - turn], mid, [[1, 2]])
    m = match(mid)
    assert m['event_count'] == before + 1 and m['clock']['misses'][turn] == 1
    assert state(mid)['events'][0] == {'type': 'rolled', 'seat': turn, 'dice': {'a': 1, 'b': 2}}
    assert m['turn_seat'] == 1 - turn and state(mid)['positions'][turn] == 4


def test_제때_굴리면_놓침이_0으로_돌아간다():
    mid, users, _ = online.started()
    turn = match(mid)['turn_seat']
    server(f"""update public.matches set clock = clock || '{{"misses": [1, 1]}}'::jsonb where id = '{mid}';""")
    assert isinstance(roll(users[turn], mid, [[1, 2]]), dict)
    m = match(mid)
    assert m['clock']['misses'][turn] == 0 and m['clock']['misses'][1 - turn] == 1


def test_대신_굴린_더블은_같은_사람에게_새_30초를_주고_놓침을_이어_센다():
    for kinds in (('h', 'h', 'h'), ('h', 'h')):
        mid, users, _ = online.started(kinds)
        turn = match(mid)['turn_seat']
        watcher = other_than(users, turn)
        for k in (1, 2):
            expire(mid)
            tick(watcher, mid, [[3, 3], [3, 3], [2, 5]])
            m = match(mid)
            assert m['status'] == 'playing' and m['turn_seat'] == turn and m['clock']['actors'] == [turn], (kinds, k)
            assert m['clock']['misses'][turn] == k and state(mid)['events'][-1] == {'type': 'double', 'seat': turn}, (kinds, k)
            left = float(sql(f"select extract(epoch from ((clock ->> 'deadline')::timestamptz - now())) from public.matches where id = '{mid}'"))
            assert 28 < left <= 30, left
        expire(mid)
        tick(watcher, mid, [[2, 5]])
        m = match(mid)
        assert turn in state(mid).get('left', []), kinds
        if len(kinds) > 2:
            assert m['status'] == 'playing' and m['seats'][turn]['dropped'] and m['seats'][turn]['dropReason'] == 'timeout'
            assert m['turn_seat'] != turn
        else:
            assert m['status'] == 'finished' and m['end_reason'] == 'timeout' and m['winner_seat'] == 1 - turn
            assert state(mid)['winner'] == 1 - turn and settlement(mid) == 'settled'


def test_세_번_이어_놓친_사람은_나가고_판돈을_곧바로_잃는다():
    mid, users, _ = online.started(('h', 'h', 'h'))
    turn = match(mid)['turn_seat']
    misses = [0, 0, 0]; misses[turn] = 2
    expire(mid, misses)
    tick(other_than(users, turn), mid)
    m = match(mid)
    assert m['status'] == 'playing' and m['seats'][turn]['dropped'] and m['seats'][turn]['forfeit'] == MAN
    assert turn in state(mid)['left'] and m['turn_seat'] != turn
    assert wallet(users[turn]) == (1000000 - MAN, 0)
    got = money(users[turn], mid)
    assert got['state'] == 'settled' and got['amount'] == -MAN and got['balanceAfter'] == 1000000 - MAN
    assert money(other_than(users, turn), mid)['state'] == 'pending'
    assert entries(mid) == [(users[turn], -MAN)]


def test_차례_밖에서_나가면_말이_빠지고_차례는_그대로다():
    mid, users, _ = online.started(('h', 'h', 'h'))
    m = match(mid)
    turn = m['turn_seat']
    leaver = (turn + 1) % 3
    before = m['event_count']
    leave(users[leaver], mid)
    m = match(mid)
    s = state(mid)
    assert m['event_count'] == before + 1 and m['turn_seat'] == turn and s['turn'] == turn
    assert s['left'] == [leaver] and s['events'] == [{'type': 'left', 'seat': leaver}]
    assert m['seats'][leaver]['dropped'] and m['seats'][leaver]['dropReason'] == 'left'
    assert wallet(users[leaver]) == (1000000 - MAN, 0) and money(users[leaver], mid)['amount'] == -MAN


def test_차례_밖에서_나가도_차례인_사람의_마감은_새로_차지_않는다():
    mid, users, _ = online.started(('h', 'h', 'h'))
    turn = match(mid)['turn_seat']
    leaver = (turn + 1) % 3
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() + interval '7 seconds') where id = '{mid}';")
    deadline = match(mid)['clock']['deadline']
    leave(users[leaver], mid)
    m = match(mid)
    assert m['turn_seat'] == turn and m['clock']['actors'] == [turn] and state(mid)['left'] == [leaver]
    assert m['clock']['deadline'] == deadline, (m['clock']['deadline'], deadline)


def test_차례에_나가면_다음_남은_사람에게_간다():
    mid, users, _ = online.started(('h', 'h', 'h', 'h'), first=1, clockwise=False)
    # 차례 순서는 1·0·3·2이다.
    assert match(mid)['turn_seat'] == 1
    leave(users[1], mid)
    m = match(mid)
    assert m['turn_seat'] == 0 and state(mid)['turn'] == 0 and m['clock']['actors'] == [0]
    assert state(mid)['events'] == [{'type': 'left', 'seat': 1}, {'type': 'turn', 'seat': 0}]


def test_2좌석에서_나가면_남은_사람이_이긴다():
    mid, (host, guest), rid = online.started()
    leave(guest, mid)
    m = match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'away' and m['winner_seat'] == 0
    assert state(mid)['winner'] == 0 and state(mid)['events'][-1] == {'type': 'lastStanding', 'seat': 0}
    assert settlement(mid) == 'settled' and wallet(host) == (1000000 + MAN, 0) and wallet(guest) == (1000000 - MAN, 0)
    assert money(guest, mid)['amount'] == -MAN and money(host, mid)['amount'] == MAN
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'


def test_사람이_하나_남으면_컴퓨터가_있어도_곧바로_끝나고_모든_판돈을_받는다():
    mid, users, _ = online.started(('h', 'h', 'h', 'b'))
    put(mid, positions=[2, 3, 4, 90], turn=0)
    leave(users[1], mid)
    assert match(mid)['status'] == 'playing'
    leave(users[2], mid)
    m = match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'last' and m['winner_seat'] == 0
    s = state(mid)
    assert s['winner'] == 0 and s['events'][-1] == {'type': 'lastStanding', 'seat': 0}
    assert [x['rank'] for x in m['seats']] == [1, 4, 3, 2]
    assert settlement(mid) == 'settled'
    assert wallet(users[0]) == (1000000 + 2 * MAN, 0) and wallet(users[1]) == wallet(users[2]) == (1000000 - MAN, 0)
    assert sum(a for _, a in entries(mid)) == 0


def test_컴퓨터가_이기고_사람_1등이_같은_칸이면_나간_사람_판돈까지_똑같이_나눈다():
    mid, users, _ = online.started(('h', 'b', 'h', 'h'))
    assert match(mid)['turn_seat'] == 0
    leave(users[3], mid)
    assert wallet(users[3]) == (1000000 - MAN, 0)
    put(mid, positions=[37, 98, 40, 12], turn=0)
    roll(users[0], mid, [[1, 2], [1, 1]])
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 1 and state(mid)['winner'] == 1
    assert state(mid)['positions'][0] == 40 and [x['rank'] for x in m['seats']] == [2, 1, 2, 4]
    assert settlement(mid) == 'settled'
    assert wallet(users[0]) == wallet(users[2]) == (1000000 + MAN // 2, 0)
    assert sorted(entries(mid)) == sorted([(users[0], MAN // 2), (users[2], MAN // 2), (users[3], -MAN)])
    assert sum(a for _, a in entries(mid)) == 0


def test_가위바위보_중_나가기는_무효로_모두_돌려받는다():
    for kinds in (('h', 'h'), ('h', 'h', 'b')):
        mid, users, _ = online.open_room(list(kinds))
        for u in users:
            if u:
                as_user(u, f"select public.match_presence('{mid}', true);")
        leave(users[1], mid)
        m = match(mid)
        assert m['status'] == 'abandoned' and settlement(mid) == 'refunded', kinds
        assert all(wallet(u) == (1000000, 0) for u in users if u)
        assert money(users[0], mid)['state'] == 'refunded'


def test_판을_연_뒤_첫_굴림_전에_나가도_판돈을_잃는다():
    mid, (host, guest), _ = online.started()
    assert match(mid)['clock']['started'] and state(mid)['rolls'] == 0
    leave(host, mid)
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 1 and settlement(mid) == 'settled'
    assert wallet(host) == (1000000 - MAN, 0) and wallet(guest) == (1000000 + MAN, 0)
    mid, users, _ = online.started(('h', 'h', 'h'))
    leave(users[2], mid)
    assert match(mid)['status'] == 'playing' and wallet(users[2]) == (1000000 - MAN, 0)


def away_all(mid, seat, seats):
    """모두 접속이 끊겼고 그 좌석의 자리 비움 몫(300초)이 다했다."""
    since = ', '.join("now() - interval '301 seconds'" if k == seat else 'null' for k in range(seats))
    server(f"""update public.matches set clock = clock || jsonb_build_object(
                 'present', (select jsonb_agg(false) from generate_series(1, {seats})), 'awaySince', jsonb_build_array({since}),
                 'awayUsedMs', (select jsonb_agg(0) from generate_series(1, {seats}))) where id = '{mid}';""")
    sql(f"select public.clock_tick_as('{mid}', now());")


def test_판을_연_뒤에는_모두_자리를_비워도_무효가_아니고_몫이_다한_사람이_나간다():
    mid, users, _ = online.started()
    turn = match(mid)['turn_seat']
    away_all(mid, turn, 2)
    m = match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'away' and m['winner_seat'] == 1 - turn, (m['status'], m['end_reason'])
    assert state(mid)['winner'] == 1 - turn and settlement(mid) == 'settled'
    assert wallet(users[turn]) == (1000000 - MAN, 0) and wallet(users[1 - turn]) == (1000000 + MAN, 0)
    # N좌석: 몫이 다한 사람만 나가고 남은 사람이 이어 굴린다.
    mid, users, _ = online.started(('h', 'h', 'h'))
    turn = match(mid)['turn_seat']
    away_all(mid, turn, 3)
    m = match(mid)
    assert m['status'] == 'playing' and m['seats'][turn]['dropped'] and m['seats'][turn]['dropReason'] == 'away', (m['status'], m['seats'])
    assert turn in state(mid)['left'] and m['turn_seat'] != turn
    assert wallet(users[turn]) == (1000000 - MAN, 0)


def test_계정을_지운_사람은_엔진에서도_나가고_판돈은_1등에게_간다():
    mid, users, _ = online.started(('h', 'h', 'h', 'b'))
    ghost = new_user()
    sql(f"set role service_role; select public.prepare_account_deletion('{users[2]}', '{ghost}');")
    m = match(mid)
    assert m['status'] == 'playing' and m['seats'][2]['dropped'] and m['seats'][2]['dropReason'] == 'deleted'
    assert m['seats'][2]['forfeit'] == MAN
    sql(f"delete from auth.users where id = '{users[2]}';")
    tick(users[0], mid)
    assert 2 in state(mid)['left'], state(mid)
    put(mid, positions=[5, 97, state(mid)['positions'][2], 3], turn=1)
    roll(users[1], mid, [[1, 2]])
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 1 and settlement(mid) == 'settled'
    assert wallet(users[1]) == (1000000 + 2 * MAN, 0) and wallet(users[0]) == (1000000 - MAN, 0)


if __name__ == '__main__':
    run_tests(globals())
