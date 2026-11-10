"""P20b 섯다 시계·대신 고르기·나가기·무효·전적: 30초를 넘기면 서버가 체크(아니면 다이)로 대신 고르고, 세 번 이어 넘기거나
자리 비움 몫이 다하면 그 판을 다이하고 일어나 판 칩을 돌려받으며, 판 도중 나간 사람이 그 판에 낸 돈은 판이 끝나 정해진다."""
import json
from harness import *
import test_seotda_online as online
import test_seotda_rooms as rooms

V = online.V
MAN = 10000


def server(q):
    sql("select set_config('yacht.clock', 'on', false);\n" + q)


def expire(mid, misses=None, seconds=2):
    """지금 차례의 마감을 지나게 한다."""
    extra = f", 'misses', '{json.dumps(misses)}'::jsonb" if misses is not None else ''
    server(f"""update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '{seconds} seconds'{extra})
               where id = '{mid}';""")


def tick(uid, mid):
    return json.loads(as_user(uid, f"select public.match_tick('{mid}')::text;"))


def money(uid, mid):
    return json.loads(as_user(uid, f"select public.match_money('{mid}')::text;"))


def settlement(mid):
    return sql(f"select state from public.match_settlements where match_id = '{mid}'")


def deck(prefix):
    return prefix + [c for c in V['deck'] if c not in prefix]


def two(prefix=None, chips=(300000, 300000)):
    """사람 둘 2좌석 판. 좌석 0이 선이고, prefix로 첫 판의 패를 정한다(나누는 순서 0·1·0·1)."""
    mid, users = online.open_room(list(chips), MAN)
    online.open_play(mid, users, 0, True, deck(prefix or []))
    return mid, users


def three(prefix=None, chips=(300000, 300000, 300000), bots=()):
    mid, users = online.open_room(list(chips), MAN, bots=bots)
    n = len(chips) + len(bots)
    for u in users:
        as_user(u, f"select public.match_presence('{mid}', true);")
    for seat, u in enumerate(users):
        if seat:
            as_user(u, f"select public.rps_throw('{mid}', 2::smallint);")
    as_user(users[0], f"select public.rps_throw('{mid}', 0::smallint);")
    as_user(users[0], online.prefix([deck(prefix or [])], rolls=[0.5] * 200) + f"select public.rps_choose_direction('{mid}', true);")
    assert online.match(mid)['seat_count'] == n
    return mid, users


def view(mid):
    return online.match(mid)['log']['seotda']


def test_시간_초과는_체크_아니면_다이로_대신_고르고_놓친_수로_센다():
    mid, users = two()
    m = online.match(mid)
    turn = m['turn_seat']
    expire(mid)
    tick(users[1 - turn], mid)
    m = online.match(mid)
    assert m['event_count'] == 2 and m['clock']['misses'][turn] == 1
    assert view(mid)['events'][0] == {'type': 'bet', 'seat': turn, 'move': 'check', 'amount': 0}
    # 따당을 받은 차례는 체크가 안 되므로 다이다.
    mid, users = two()
    turn = online.match(mid)['turn_seat']
    assert isinstance(online.move(users[turn], mid, 'ttadang'), dict)
    other = 1 - turn
    expire(mid)
    tick(users[turn], mid)
    assert any(e == {'type': 'bet', 'seat': other, 'move': 'die', 'amount': 0} for e in view(mid)['events'])


def test_제때_고르면_놓친_수를_지운다():
    mid, users = two()
    turn = online.match(mid)['turn_seat']
    server(f"""update public.matches set clock = clock || '{{"misses": [1, 1]}}'::jsonb where id = '{mid}';""")
    assert isinstance(online.move(users[turn], mid, 'check'), dict)
    assert online.match(mid)['clock']['misses'][turn] == 0


def test_2좌석에서_세_번_이어_넘기면_다이하고_일어나_경기가_끝난다():
    mid, users = two()
    turn = online.match(mid)['turn_seat']
    other = 1 - turn
    misses = [0, 0]; misses[turn] = 2
    expire(mid, misses)
    tick(users[other], mid)
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'timeout' and m['winner_seat'] == other
    # 넘긴 사람은 앤티 1만 원만 잃고 판 칩은 돌려받는다.
    assert rooms.wallet(users[turn]) == (300000 - MAN, 0) and rooms.wallet(users[other]) == (300000 + MAN, 0)
    assert settlement(mid) == 'settled'
    assert money(users[turn], mid)['amount'] == -MAN and money(users[other], mid)['amount'] == MAN


def test_N좌석에서_세_번_이어_넘긴_사람은_빠지고_남은_사람이_이어_친다():
    mid, users = three()
    turn = online.match(mid)['turn_seat']
    misses = [0, 0, 0]; misses[turn] = 2
    expire(mid, misses)
    tick(users[(turn + 1) % 3], mid)
    m = online.match(mid)
    assert m['status'] == 'playing' and m['seats'][turn]['dropped']
    s = online.secret(mid)
    assert not s['seated'][turn] and not s['alive'][turn]
    # 판 칩은 곧바로 돌려받고, 이번 판에 낸 앤티만 묶여 있다.
    assert rooms.wallet(users[turn]) == (300000 - MAN, MAN)
    assert m['turn_seat'] != turn
    assert money(users[turn], mid)['state'] == 'pending'


def test_leave_mid_hand():
    mid, users = three()
    m = online.match(mid)
    turn = m['turn_seat']
    leaver = (turn + 1) % 3
    before = m['event_count']
    as_user(users[leaver], f"select public.leave_match('{mid}');")
    m = online.match(mid)
    s = online.secret(mid)
    assert m['event_count'] == before + 1 and m['turn_seat'] == turn
    assert not s['seated'][leaver] and m['seats'][leaver]['dropped']
    assert view(mid)['events'][:2] == [{'type': 'bet', 'seat': leaver, 'move': 'die', 'amount': 0}, {'type': 'stoodUp', 'seat': leaver}]
    assert rooms.wallet(users[leaver]) == (300000 - MAN, MAN)


def finish_hand(mid, users, pick=('check', 'call'), limit=40):
    """그 판이 끝날 때까지(handNumber가 오를 때까지) 사람 차례에 체크·콜을 고른다."""
    hand_no = view(mid)['handNumber']
    for _ in range(limit):
        m = online.match(mid)
        if m['status'] != 'playing' or view(mid)['handNumber'] != hand_no:
            return
        options = [o['move'] for o in view(mid)['options']]
        mv = next(x for x in pick + tuple(options) if x in options)
        got = online.move(users[m['turn_seat']], mid, mv, rolls=[0.5] * 40)
        assert isinstance(got, dict), got
    raise AssertionError('판이 끝나지 않는다')


def test_leaver_bets_settle_after_hand():
    # 사람 0·1과 컴퓨터 2. 나간 좌석 1에는 둘째 장을 나누지 않으므로 더미는 0·1·2·0·2 순서다.
    # 첫 판에 컴퓨터가 38광땡이면 나간 사람도 앤티를 돌려받는다.
    mid, users = three(['01-hongdan', '02-yeol', '03-gwang', '04-chodan', '08-gwang'], chips=(300000, 300000), bots=('normal',))
    turn = online.match(mid)['turn_seat']
    leaver = 1 if turn != 1 else 0
    as_user(users[leaver], f"select public.leave_match('{mid}');")
    finish_hand(mid, users)
    events = online.secret(mid)['events']
    entries = sql(f"select uid, amount, kind from public.wallet_entries where match_id = '{mid}' order by id")
    assert rooms.wallet(users[leaver]) == (300000, 0), (rooms.wallet(users[leaver]), leaver, turn, events, entries, users)
    # 사람이 하나 남아 경기가 끝났고, 남은 사람도 앤티를 돌려받아 처음과 같다.
    m = online.match(mid)
    assert m['status'] == 'finished' and settlement(mid) == 'settled'
    assert rooms.wallet(users[1 - leaver]) == (300000, 0)
    assert money(users[leaver], mid) | {'balanceAfter': None} == {'state': 'settled', 'stake': MAN, 'amount': 0, 'held': 300000,
                                                                   'released': 300000, 'balanceAfter': None}
    # 사람이 38광땡이면 나간 사람은 앤티를 잃는다.
    mid, users = three(['03-gwang', '02-yeol', '01-hongdan', '08-gwang', '04-chodan'], chips=(300000, 300000), bots=('normal',))
    turn = online.match(mid)['turn_seat']
    leaver = 1
    as_user(users[leaver], f"select public.leave_match('{mid}');")
    finish_hand(mid, users)
    assert rooms.wallet(users[leaver]) == (300000 - MAN, 0), rooms.wallet(users[leaver])
    assert rooms.wallet(users[0])[0] + rooms.wallet(users[0])[1] == 300000 + MAN


def test_둘째로_마지막인_사람이_나가면_그_판을_끝까지_치고_끝난다():
    mid, users = three(chips=(300000, 300000), bots=('easy', 'easy'))
    turn = online.match(mid)['turn_seat']
    leaver = 1 - turn if turn in (0, 1) else 1
    as_user(users[leaver], f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'playing', '남은 사람과 컴퓨터가 그 판을 끝까지 친다'
    finish_hand(mid, users)
    m = online.match(mid)
    assert m['status'] == 'finished' and m['turn_seat'] is None
    assert all(rooms.wallet(u)[1] == 0 for u in users)
    assert sum(sum(rooms.wallet(u)) for u in users) == 600000
    # 방은 대기로 돌아온다. 이 시험의 두 사람은 판돈 × 50보다 적게 들고 있어 곧바로 까닭 알림과 함께 방에서 빠지고(P22a)
    # 사람이 없어진 방도 사라진다.
    rid = sql(f"select room_id from public.matches where id = '{mid}'")
    assert row('rooms', f"id = '{rid}'") is None
    assert sql(f"select count(*) from public.room_notices where room_id = '{rid}' and reason = 'funds'") == '2'


def test_차례_밖에서_나가도_차례인_사람의_마감은_새로_차지_않는다():
    mid, users = three()
    turn = online.match(mid)['turn_seat']
    leaver = (turn + 1) % 3
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() + interval '7 seconds') where id = '{mid}';")
    deadline = online.match(mid)['clock']['deadline']
    as_user(users[leaver], f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'playing' and m['turn_seat'] == turn and m['clock']['actors'] == [turn]
    assert m['clock']['deadline'] == deadline, (m['clock']['deadline'], deadline)


def test_차례_밖에서_나가_새_판이_열려도_차례인_사람은_새_30초를_받는다():
    mid, users = three()
    a = online.match(mid)['turn_seat']
    # a는 체크하고 다음 사람은 다이, 그다음 사람은 하프로 올려 a 차례로 돌아오게 한다.
    for mv in ('check', 'die', 'half'):
        m = online.match(mid)
        options = [o['move'] for o in view(mid)['options']]
        got = online.move(users[m['turn_seat']], mid, mv if mv in options else 'call', rolls=[0.5] * 40)
        assert isinstance(got, dict), got
    m = online.match(mid)
    alive = [s for s, x in enumerate(view(mid)['alive']) if x]
    assert m['turn_seat'] == a and len(alive) == 2, (m['turn_seat'], a, alive)
    other = next(s for s in alive if s != a)
    hand_no = view(mid)['handNumber']
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() + interval '3 seconds') where id = '{mid}';")
    as_user(users[other], online.prefix(rolls=[0.5] * 40) + f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'playing' and view(mid)['handNumber'] == hand_no + 1
    turn = m['turn_seat']
    left = float(sql(f"select extract(epoch from ((clock ->> 'deadline')::timestamptz - now())) from public.matches where id = '{mid}'"))
    assert m['clock']['actors'] == [turn] and 25 < left <= 30, (turn, a, left)


def test_가위바위보_중에_나가면_무효로_돌려받는다():
    mid, users = online.open_room([300000, 300000], MAN)
    for u in users:
        as_user(u, f"select public.match_presence('{mid}', true);")
    as_user(users[1], f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'abandoned' and settlement(mid) == 'refunded'
    assert all(rooms.wallet(u) == (300000, 0) for u in users)
    assert money(users[0], mid)['state'] == 'refunded'


def test_자리_비움_몫이_다하면_그_사람이_일어나고_2좌석은_끝난다():
    mid, users = two()
    server(f"""update public.matches set clock = clock || jsonb_build_object(
                 'present', '[true,false]'::jsonb, 'awaySince', jsonb_build_array(null, now() - interval '301 seconds'),
                 'awayUsedMs', '[0,0]'::jsonb) where id = '{mid}';""")
    tick(users[0], mid)
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'away' and m['winner_seat'] == 0
    assert rooms.wallet(users[1]) == (300000 - MAN, 0) and rooms.wallet(users[0]) == (300000 + MAN, 0)


def away_all(mid, seat, seats):
    """모두 접속이 끊겼고 그 좌석의 자리 비움 몫(300초)이 다했다."""
    since = ', '.join("now() - interval '301 seconds'" if k == seat else 'null' for k in range(seats))
    server(f"""update public.matches set clock = clock || jsonb_build_object(
                 'present', (select jsonb_agg(false) from generate_series(1, {seats})), 'awaySince', jsonb_build_array({since}),
                 'awayUsedMs', (select jsonb_agg(0) from generate_series(1, {seats}))) where id = '{mid}';""")
    sql(f"select public.clock_tick_as('{mid}', now());")


def test_패를_나눈_뒤에는_모두_자리를_비워도_무효가_아니고_몫이_다한_사람이_일어난다():
    mid, users = two()
    turn = online.match(mid)['turn_seat']
    away_all(mid, turn, 2)
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'away' and m['winner_seat'] == 1 - turn, (m['status'], m['end_reason'])
    assert settlement(mid) == 'settled'
    assert rooms.wallet(users[turn]) == (300000 - MAN, 0) and rooms.wallet(users[1 - turn]) == (300000 + MAN, 0)
    # N좌석: 몫이 다한 사람만 일어나고 남은 사람이 이어 친다.
    mid, users = three()
    turn = online.match(mid)['turn_seat']
    away_all(mid, turn, 3)
    m = online.match(mid)
    assert m['status'] == 'playing' and m['seats'][turn]['dropped'], (m['status'], m['seats'][turn])
    assert not online.secret(mid)['seated'][turn]
    assert rooms.wallet(users[turn]) == (300000 - MAN, MAN)


def test_전적은_손익_부호로_센다():
    mid, users = two()
    turn = online.match(mid)['turn_seat']
    as_user(users[turn], f"select public.leave_match('{mid}');")
    loser, winner = users[turn], users[1 - turn]
    def record(uid):
        return json.loads(sql(f"select public.account_game_record('{uid}', 'seotda')::text"))
    assert record(winner) == {'wins': 1, 'games': 1}
    assert record(loser) == {'wins': 0, 'games': 1}
    assert money(winner, mid)['amount'] == MAN and money(loser, mid)['amount'] == -MAN


def test_나가기와_시간_초과가_섞인_기준_수열을_서버_판으로_끝까지_두면_수마다_같다():
    checked = 0
    for g in [g for g in V['games'] if online.no_house(g)]:
        mid, users = online.open_room(g['chips'], g['ante'])
        start_money = online.money(users)
        online.open_play(mid, users, g['dealer'], g['clockwise'], g['deck'])
        for i, step in enumerate(g['steps']):
            where = f"{g['name']} 수 {i} {step.get('move') or 'leave'}"
            before = online.match(mid)['event_count']
            if step.get('leave'):
                as_user(users[step['seat']], online.prefix(step.get('decks')) + f"select public.leave_match('{mid}');")
            elif step.get('timeout'):
                # 기준 수열은 대신 고르기만 본다. 세 번 이어 넘겨 빠지는 규칙은 따로 시험하므로 놓친 수를 비운다.
                server(f"""update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '2 seconds',
                             'misses', (select jsonb_agg(0) from generate_series(1, seat_count))) where id = '{mid}';""")
                other = next(u for k, u in enumerate(users) if k != step['seat'])
                as_user(other, online.prefix(step.get('decks')) + f"select public.match_tick('{mid}');")
            else:
                got = online.move(users[step['seat']], mid, step['move'], decks=step.get('decks'))
                assert isinstance(got, dict), (where, got)
            m = online.match(mid)
            assert m['event_count'] == before + 1, where
            assert online.strip(m['log']['seotda']) == online.strip(step['view']), (where, online.diff_hint(m['log']['seotda'], step['view']))
            assert online.strip(online.secret(mid)) == online.strip(step['state']), where
            assert online.money(users) == start_money, where
            checked += 1
        m = online.match(mid)
        assert m['status'] == 'finished' and all(rooms.wallet(u)[1] == 0 for u in users), g['name']
        assert online.money(users) == start_money
    assert checked == sum(len(g['steps']) for g in V['games'] if online.no_house(g))


if __name__ == '__main__':
    run_tests(globals())
