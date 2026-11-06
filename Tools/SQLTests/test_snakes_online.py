"""P21b 서버가 굴리는 뱀주사위 판: 사람은 snakes_roll만 보내고 눈은 서버가 정하며, 기준 수열의 눈을 같은 순서로 넣으면
쓰기마다 판 상태가 Swift 엔진과 같고, 서버 컴퓨터는 같은 쓰기 안에서 사람 차례나 판 끝까지 이어 굴리며, 끝나는 쓰기에서 곧바로 정산한다."""
import json, os
from harness import *
import test_snakes_rooms as rooms

V = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'snakes_vectors.json')))
MAN = 10000
LOG = '{"rulesVersion":1}'


def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if v is not None}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def dice_prefix(dice):
    if not dice:
        return ''
    return f"select set_config('yacht.snakes_dice', $j${json.dumps(dice)}$j$, false) is null;\n"


def server(q):
    sql("select set_config('yacht.clock', 'on', false);\n" + q)


def match(mid):
    return row('matches', f"id = '{mid}'")


def state(mid):
    return match(mid)['log'].get('snakes')


def roll(uid, mid, dice=None, revision=None):
    rev = match(mid)['event_count'] if revision is None else revision
    r = as_user(uid, dice_prefix(dice) + f"select public.snakes_roll('{mid}', {rev})::text;", ok=False)
    if r.returncode:
        return r.stderr.strip().splitlines()[0]
    return json.loads(r.stdout.strip().splitlines()[-1])


def snapshot(uid, mid):
    return json.loads(as_user(uid, f"select public.snakes_state('{mid}')::text;"))


def open_room(kinds, stake=MAN, snakes_map='gym', first=0):
    """kinds는 좌석마다 'h'(사람)·'b'(컴퓨터)이고 좌석 0은 방장이다. 컴퓨터 손은 first 좌석이 이기게 정해 시작한다.
    돌려주는 users는 좌석 순서이고 컴퓨터 좌석은 None이다."""
    host = account_user('방장')
    rid = rooms.make(host, stake, len(kinds), snakes_map=snakes_map)
    users = [host]
    for i, k in enumerate(kinds[1:], start=1):
        if k == 'h':
            u = account_user(f'손님{i}')
            assert rooms.join(u, rid) == 'OK'
            users.append(u)
        else:
            as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
            users.append(None)
    for u in users[1:]:
        if u:
            assert rooms.ready(u, rid) == 'OK'
    hands = ','.join(f"{s}:{'0' if s == first else '2'}" for s, k in enumerate(kinds) if k == 'b')
    pre = f"select set_config('yacht.bot_hands', '{hands}', false) is null;\n" if hands else ''
    m = json.loads(as_user(host, pre + f"select public.start_room('{rid}', '{LOG}'::jsonb)::text;"))['match']
    assert m['game'] == 'snakes' and m['seat_count'] == len(kinds)
    return m['id'], users, rid


def open_play(mid, users, first, clockwise=True, dice=None):
    """사람이 모두 접속하고 first 좌석이 가위바위보를 이겨 선이 되고 방향을 고른다(컴퓨터가 이기면 시계 방향).
    dice는 판을 여는 쓰기(선이 컴퓨터면 이어 굴린다)가 쓸 눈이다."""
    humans = [(s, u) for s, u in enumerate(users) if u]
    for _, u in humans:
        as_user(u, f"select public.match_presence('{mid}', true);")
    if len(users) == 2:
        as_user(users[0], f"select public.rps_throw('{mid}', 0::smallint);")
        as_user(users[1], f"select public.rps_throw('{mid}', 2::smallint);")
        as_user(users[0], dice_prefix(dice) + f"select public.rps_choose('{mid}', {'true' if first == 0 else 'false'});")
        return
    others = [u for s, u in humans if s != first]
    for i, u in enumerate(others):
        last = i == len(others) - 1 and users[first] is None
        as_user(u, (dice_prefix(dice) if last else '') + f"select public.rps_throw('{mid}', 2::smallint);")
    if users[first]:
        as_user(users[first], f"select public.rps_throw('{mid}', 0::smallint);")
        as_user(users[first], dice_prefix(dice) + f"select public.rps_choose_direction('{mid}', {str(clockwise).lower()});")


def started(kinds=('h', 'h'), first=0, clockwise=True, stake=MAN, snakes_map='gym'):
    mid, users, rid = open_room(list(kinds), stake, snakes_map, first)
    open_play(mid, users, first, clockwise)
    assert match(mid)['event_count'] == 1
    return mid, users, rid


def put(mid, **fields):
    """판 상태(log.snakes)의 칸·차례를 서버 권한으로 고치고 차례 좌석과 시계도 맞춘다."""
    s = {**state(mid), **fields}
    server(f"""update public.matches
                 set log = jsonb_set(log, '{{snakes}}', $j${json.dumps(s)}$j$::jsonb), turn_seat = {s['turn']},
                     clock = clock || jsonb_build_object('actors', jsonb_build_array({s['turn']}))
               where id = '{mid}';""")


def wallet(uid):
    return rooms.wallet(uid)


def settlement(mid):
    return sql(f"select state from public.match_settlements where match_id = '{mid}'")


def entries(mid):
    out = sql(f"select uid, amount from public.wallet_entries where match_id = '{mid}' order by amount desc").splitlines()
    return [(u, int(a)) for u, a in (x.split('|') for x in out)]


def eligible(g):
    """방장(좌석 0)이 사람이고 사람이 둘 이상이며, 컴퓨터가 선이면 시계 방향인 판(컴퓨터는 늘 시계 방향을 고른다)."""
    bots = g.get('bots') or [False] * g['players']
    return not bots[0] and bots.count(False) >= 2 and (not bots[g['first']] or g['clockwise'])


def test_기준_수열을_서버_굴림으로_재생하면_쓰기마다_상태가_같다():
    writes = 0
    kinds_seen = set()
    for g in [g for g in V['games'] if eligible(g)]:
        n = g['players']
        bots = g.get('bots') or [False] * n
        kinds = ['b' if b else 'h' for b in bots]
        steps = g['steps']
        stop = next((i for i, st in enumerate(steps) if st.get('leave')), len(steps))
        dice = [[st['dice']['a'], st['dice']['b']] for st in steps[:stop]]

        def chain(i, events, last):
            """steps[i:]의 컴퓨터 걸음을 이어 붙인다. 서버가 더 굴려야 하는데 걸음이 다했으면 None."""
            while i < stop and bots[steps[i]['seat']]:
                events = events + steps[i]['state']['events']
                last = steps[i]['state']
                i += 1
            turn = last.get('turn')
            if last.get('winner') is None and turn is not None and bots[turn]:
                return None
            return i, {**last, 'events': events}

        mid, users, _ = open_room(kinds, snakes_map=g['map'], first=g['first'])
        open_play(mid, users, g['first'], g['clockwise'], dice)
        got = chain(0, g['initial']['events'], g['initial'])
        assert got is not None, g['name']
        i, want = got
        m = match(mid)
        assert m['event_count'] == 1 and strip(m['log']['snakes']) == strip(want), (g['name'], 'begin')
        kinds_seen.add((n, tuple(bots)))
        while i < stop:
            seat = steps[i]['seat']
            nxt = chain(i + 1, steps[i]['state']['events'], steps[i]['state'])
            if nxt is None:
                break
            got = roll(users[seat], mid, dice[i:])
            assert isinstance(got, dict), (g['name'], i, got)
            i, want = nxt
            m = match(mid)
            assert strip(m['log']['snakes']) == strip(want), (g['name'], i)
            assert got['revision'] == m['event_count'] and got['seat'] == seat and strip(got['view']) == strip(want)
            assert m['turn_seat'] == want.get('turn') and m['totals'] == want['positions'], (g['name'], i)
            writes += 1
        if stop == len(steps) and i == stop:
            m = match(mid)
            assert m['status'] == 'finished' and m['winner_seat'] == steps[-1]['state']['winner'], g['name']
    assert writes >= 100, writes
    assert any(n == 2 for n, _ in kinds_seen) and any(b.count(True) == 1 and n == 4 for n, b in kinds_seen), kinds_seen


def test_앱은_뱀주사위_판에_직접_쓰지_못한다():
    mid, users, _ = started()
    host = users[0]
    assert 'server owned match' in err(host, f"""update public.matches set log = log || '{{"moves":[]}}' where id = '{mid}';""")
    assert 'server owned match' in err(host, f"update public.matches set turn_seat = 1 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set status = 'finished', winner_seat = 0 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set event_count = event_count + 1 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set totals = '{{100,1}}' where id = '{mid}';")
    other = account_user('딴방장')
    r = err(other, """insert into public.matches(code, host_uid, host_name, game, log, opening)
                      values ('123456', auth.uid(), '방장', 'snakes', '{"rulesVersion":1,"map":"gym"}', '{"round":1,"thrown":[false,false]}');""")
    assert 'server owned match' in r, r
    assert err(host, "select count(*) from public.snakes_writes;").startswith('ERROR:  permission denied')
    for f in ("public.snakes_write('%s', '{}'::jsonb, null, null, now())" % mid, "public.snakes_begin('%s', 0, true, now())" % mid,
              "public.snakes_bot_chain('{}'::jsonb)", "public.snakes_snapshot('%s', 0)" % mid):
        assert err(host, f"select {f};").startswith('ERROR:  permission denied'), f


def test_낡은_상태_번호·남의_차례·참가자_아님·열리기_전을_거절한다():
    mid, users, _ = open_room(['h', 'h'])
    assert roll(users[0], mid, [[1, 2]]) == 'ERROR:  match not playing'
    open_play(mid, users, 0)
    rev = match(mid)['event_count']
    assert roll(users[0], mid, [[1, 2]], revision=rev - 1) == 'ERROR:  stale revision'
    assert roll(users[1], mid, [[1, 2]]) == 'ERROR:  not your turn'
    stranger = account_user('구경꾼')
    assert roll(stranger, mid, [[1, 2]]) == 'ERROR:  not a participant'
    assert 'not a participant' in err(stranger, f"select public.snakes_state('{mid}');")
    got = roll(users[0], mid, [[1, 2]], revision=rev)
    assert isinstance(got, dict) and got['revision'] == rev + 1 and got['seat'] == 0
    assert roll(users[1], mid, [[1, 2]], revision=rev) == 'ERROR:  stale revision'
    assert match(mid)['event_count'] == rev + 1


def test_컴퓨터는_사람_차례나_판_끝까지_이어_굴리고_한_번에_쓴다():
    mid, users, _ = started(('h', 'h', 'b', 'b'), first=1)
    m = match(mid)
    assert m['turn_seat'] == 1 and state(mid)['bots'] == [False, False, True, True]
    before = m['event_count']
    got = roll(users[1], mid, [[1, 2], [2, 3], [4, 4], [1, 2]])
    assert isinstance(got, dict), got
    m = match(mid)
    s = m['log']['snakes']
    rolled = [(e['seat'], e['dice']) for e in s['events'] if e['type'] == 'rolled']
    assert rolled == [(1, {'a': 1, 'b': 2}), (2, {'a': 2, 'b': 3}), (3, {'a': 4, 'b': 4}), (3, {'a': 1, 'b': 2})], rolled
    assert m['event_count'] == before + 1 and m['turn_seat'] == 0 and s['turn'] == 0 and m['clock']['actors'] == [0]
    assert sql(f"select count(*) from public.snakes_writes where match_id = '{mid}'") == str(before + 1)
    # 컴퓨터가 100에 닿으면 같은 쓰기에서 판이 끝난다.
    put(mid, positions=[1, 4, 97, 1], turn=1)
    got = roll(users[1], mid, [[1, 2], [1, 2]])
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 2 and m['turn_seat'] is None
    assert m['log']['snakes']['winner'] == 2 and m['clock']['actors'] == []
    assert got['revision'] == m['event_count'] == before + 2


def test_더블이면_같은_사람에게_새_30초를_준다():
    mid, users, _ = started()
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() + interval '5 seconds') where id = '{mid}';")
    got = roll(users[0], mid, [[2, 2]])
    assert isinstance(got, dict), got
    m = match(mid)
    assert m['turn_seat'] == 0 and state(mid)['turn'] == 0 and state(mid)['events'][-1] == {'type': 'double', 'seat': 0}
    assert m['clock']['actors'] == [0] and m['clock']['misses'] == [0, 0]
    left = float(sql(f"select extract(epoch from ((clock ->> 'deadline')::timestamptz - now())) from public.matches where id = '{mid}'"))
    assert 28 < left <= 30, left


def test_상태_읽기는_최근_쓰기들의_사건을_함께_준다():
    mid, users, _ = started()
    views = {1: state(mid)['events']}
    for _ in range(2):
        m = match(mid)
        got = roll(users[m['turn_seat']], mid, [[1, 2]])
        views[got['revision']] = state(mid)['events']
    snap = snapshot(users[1], mid)
    assert snap['seat'] == 1 and snap['revision'] == 3 and strip(snap['view']) == strip(state(mid))
    assert [r['revision'] for r in snap['recent']] == [1, 2, 3]
    assert all(r['events'] == views[r['revision']] for r in snap['recent'])
    for _ in range(7):
        m = match(mid)
        roll(users[m['turn_seat']], mid, [[1, 2]])
    snap = snapshot(users[0], mid)
    assert snap['revision'] == 10 and [r['revision'] for r in snap['recent']] == list(range(3, 11))


def test_판이_끝나면_곧바로_정산한다():
    # 2좌석: 이긴 사람이 진 사람의 판돈을 받는다.
    mid, (host, guest), rid = started()
    put(mid, positions=[97, 1], turn=0)
    roll(host, mid, [[1, 2]])
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 0 and settlement(mid) == 'settled'
    assert wallet(host) == (1010000, 0) and wallet(guest) == (990000, 0)
    assert entries(mid) == [(host, 10000), (guest, -10000)]
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'
    # N좌석: 사람이 100에 닿으면 사람 판돈을 모두 받고 컴퓨터에는 돈 줄이 없다.
    mid, (h, g, _, _), rid = started(('h', 'h', 'b', 'b'))
    put(mid, positions=[97, 5, 3, 3], turn=0)
    roll(h, mid, [[1, 2]])
    assert match(mid)['status'] == 'finished' and settlement(mid) == 'settled'
    assert wallet(h) == (1010000, 0) and wallet(g) == (990000, 0)
    assert entries(mid) == [(h, 10000), (g, -10000)]
    assert sum(a for _, a in entries(mid)) == 0
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'
    # 컴퓨터가 이기고 사람이 모두 같은 칸이면 모두 돌려받는다.
    mid, (h, g, _, _), rid = started(('h', 'h', 'b', 'b'))
    put(mid, positions=[10, 7, 97, 1], turn=1)
    roll(g, mid, [[1, 2], [1, 2]])
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 2 and settlement(mid) == 'refunded'
    assert wallet(h) == (1000000, 0) and wallet(g) == (1000000, 0) and entries(mid) == []
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'


def test_N좌석_끝은_엔진_순위를_좌석에_적고_전적이_사람_순위로_센다():
    mid, users, _ = started(('h', 'h', 'h', 'b'))
    put(mid, positions=[20, 50, 30, 97], turn=2)
    roll(users[2], mid, [[1, 2], [1, 2]])
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == 3
    ranks = json.loads(sql(f"select public.snakes_ranks(log -> 'snakes')::text from public.matches where id = '{mid}'"))
    assert ranks == [4, 2, 3, 1] and [s['rank'] for s in m['seats']] == ranks
    assert settlement(mid) == 'settled'
    assert sorted(entries(mid)) == sorted([(users[1], 20000), (users[0], -10000), (users[2], -10000)])
    record = lambda u: json.loads(sql(f"select public.account_game_record('{u}', 'snakes')::text"))
    assert record(users[1]) == {'wins': 1, 'games': 1}
    assert record(users[0]) == {'wins': 0, 'games': 1} and record(users[2]) == {'wins': 0, 'games': 1}


if __name__ == '__main__':
    run_tests(globals())
