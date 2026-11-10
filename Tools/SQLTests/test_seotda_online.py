"""P20b 서버가 쥐는 섯다 판: 사람들이 seotda_move로 기준 수열을 두면 공개 view가 수마다 같고, 패·더미는 어디에도 새지 않으며,
서버 컴퓨터가 낀 판에서도 사람끼리 오간 돈의 합은 0이다."""
import json, os
from harness import *
import test_seotda_rooms as rooms

V = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'seotda_vectors.json')))
IDS = V['deck']


def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if v is not None}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def prefix(decks=None, rolls=None, bot_hands=None):
    out = ''
    if decks:
        out += f"select set_config('yacht.seotda_decks', $j${json.dumps(decks)}$j$, false) is null;\n"
    if rolls:
        out += f"select set_config('yacht.seotda_bot_rolls', $j${json.dumps(rolls)}$j$, false) is null;\n"
    if bot_hands:
        out += f"select set_config('yacht.bot_hands', '{bot_hands}', false) is null;\n"
    return out


def match(mid):
    return row('matches', f"id = '{mid}'")


def secret(mid):
    out = sql(f"select state::text from public.seotda_secrets where match_id = '{mid}'")
    return json.loads(out) if out else None


def move(uid, mid, mv, revision=None, decks=None, rolls=None):
    rev = match(mid)['event_count'] if revision is None else revision
    r = as_user(uid, prefix(decks, rolls) + f"select public.seotda_move('{mid}', {rev}, '{mv}')::text;", ok=False)
    if r.returncode:
        return r.stderr.strip().splitlines()[0]
    return json.loads(r.stdout.strip().splitlines()[-1])


def hand(uid, mid):
    return json.loads(as_user(uid, f"select public.seotda_hand('{mid}')::text;"))


def money(uids):
    return sum(sum(rooms.wallet(u)) for u in uids)


def cards_in(text):
    return {c for c in IDS if f'"{c}"' in text}


def shown_in(view):
    """view의 showdown 사건에서 공개한 패."""
    out = set()
    for e in (view or {}).get('events', []):
        if e['type'] == 'showdown':
            for pair in e['hands'].values():
                out |= set(pair)
    return out


def assert_hidden(mid, before=None):
    """그 시점 비밀 표의 패와 더미가, 이번 view와 직전 view(알림 본문에 옛 행이 함께 실린다)에서 공개한 showdown 패를 빼면
    행·방송·알림 본문에 없다. 새로 섞은 판의 패가 지난 공개 패와 같은 장일 수 있어 그것만 뺀다."""
    s = secret(mid)
    shown = shown_in(match(mid)['log']['seotda']) | shown_in(before)
    hidden = (set(s['deck']) | {c for h in s['hands'] for c in h}) - shown
    texts = [sql(f"select row_to_json(m)::text from public.matches m where id = '{mid}'"),
             sql(f"select coalesce(string_agg(rec::text, ' '), '') from realtime.sent where topic = 'match:{mid}'"),
             sql("select coalesce(string_agg(body::text, ' '), '') from net.calls")]
    for where, text in zip(('row', 'broadcast', 'notify'), texts):
        leaked = hidden & cards_in(text)
        if leaked:
            c = sorted(leaked)[0]
            k = text.index(f'"{c}"')
            raise AssertionError(f'{sorted(leaked)}이 {where}에 새어 나간다: …{text[max(0, k - 300):k + 80]}…')


def open_room(chips, stake, bots=()):
    """좌석 0(방장)부터 사람 좌석이 chips 만큼의 판 칩으로 시작하게 하고, 뒤 좌석에 컴퓨터를 넣어 시작한다.
    앉고 시작하려면 판돈 × 50이 있어야 해서(P22a) 그만큼 들고 시작한 뒤, 패를 나누기 전에 묶음과 지갑을 chips로 줄인다.
    엔진은 판 칩이 서로 다른 판도 다루므로 기준 수열의 여러 칩을 그대로 재생한다."""
    capacity = len(chips) + len(bots)
    need = stake * 50
    host = account_user('방장')
    rooms.balance(host, max(chips[0], need))
    rid = rooms.make(host, stake, capacity)
    users = [host]
    for i, amount in enumerate(chips[1:], start=1):
        u = account_user(f'손님{i}')
        rooms.balance(u, max(amount, need))
        assert rooms.join(u, rid) == 'OK'
        users.append(u)
    for level in bots:
        as_user(host, f"select public.add_room_bot('{rid}', '{level}');")
    for u in users[1:]:
        assert rooms.ready(u, rid) == 'OK'
    hands = ','.join(f'{len(chips) + i}:2222' for i in range(len(bots)))
    m = json.loads(as_user(host, prefix(bot_hands=hands or None)
                           + f"""select public.start_room('{rid}', '{{"rulesVersion":1}}'::jsonb)::text;"""))['match']
    for u, amount in zip(users, chips):
        hold = min(amount, need) // 10000 * 10000
        sql(f"""update public.stake_holds set amount = {hold} where match_id = '{m['id']}' and uid = '{u}';
                update public.seotda_seats set held = {hold} where match_id = '{m['id']}' and uid = '{u}';
                update public.wallets set balance = {amount - hold}, held = {hold} where uid = '{u}';""")
    return m['id'], users


def open_play(mid, users, dealer, clockwise, deck):
    """모두 접속하고 dealer 좌석이 바위, 나머지가 가위를 내 dealer가 선이 되게 하고, 정한 더미로 나눈다."""
    for u in users:
        as_user(u, f"select public.match_presence('{mid}', true);")
    if len(users) == 2 and match(mid)['seat_count'] == 2:
        as_user(users[0], f"select public.rps_throw('{mid}', 0::smallint);")
        as_user(users[1], f"select public.rps_throw('{mid}', 2::smallint);")
        as_user(users[0], prefix([deck]) + f"select public.rps_choose('{mid}', {'true' if dealer == 0 else 'false'});")
        return
    for seat, u in enumerate(users):
        if seat != dealer:
            as_user(u, f"select public.rps_throw('{mid}', 2::smallint);")
    as_user(users[dealer], f"select public.rps_throw('{mid}', 0::smallint);")
    as_user(users[dealer], prefix([deck]) + f"select public.rps_choose_direction('{mid}', {str(clockwise).lower()});")


def no_house(g):
    return not any(g.get('house') or [])


def test_기준_수열을_사람들이_서버_판으로_두면_수마다_같고_패가_새지_않는다():
    checked = 0
    for g in [g for g in V['games'] if no_house(g)]:
        mid, users = open_room(g['chips'], g['ante'])
        start_money = money(users)
        open_play(mid, users, g['dealer'], g['clockwise'], g['deck'])
        m = match(mid)
        assert m['event_count'] == 1 and strip(m['log']['seotda']) == strip({**viewish(g['initial'])}), g['name']
        assert strip(secret(mid)) == strip(g['initial']), g['name']
        for i, step in enumerate(g['steps']):
            if step.get('leave') or step.get('timeout'):
                break
            sql("delete from realtime.sent; delete from net.calls;")
            before = match(mid)['log'].get('seotda')
            got = move(users[step['seat']], mid, step['move'], decks=step.get('decks'))
            assert isinstance(got, dict), (g['name'], i, got)
            m = match(mid)
            assert strip(m['log']['seotda']) == strip(step['view']), (g['name'], i)
            assert strip(secret(mid)) == strip(step['state']), (g['name'], i)
            assert got['revision'] == m['event_count'] == i + 2 and got['seat'] == step['seat']
            assert got['hand'] == step['state']['hands'][step['seat']]
            assert m['turn_seat'] == step['state'].get('turn')
            assert_hidden(mid, before)
            assert money(users) == start_money, (g['name'], i)
            for seat, u in enumerate(users):
                assert hand(u, mid)['hand'] == step['state']['hands'][seat]
            checked += 1
    assert checked >= 20, checked


def diff_hint(a, b, path=''):
    """처음 다른 곳의 경로."""
    a, b = strip(a), strip(b)
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b)):
            if a.get(k) != b.get(k):
                return diff_hint(a.get(k), b.get(k), f'{path}.{k}')
    if isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)):
            if x != y:
                return diff_hint(x, y, f'{path}[{i}]')
    return f'{path}: SQL {json.dumps(a, ensure_ascii=False)[:300]} / Swift {json.dumps(b, ensure_ascii=False)[:300]}'


def viewish(state):
    """초기 상태의 공개 view(엔진 seotda_view와 같은 꼴)."""
    return json.loads(sql(f"select public.seotda_view($j${json.dumps(state)}$j$::jsonb)::text"))


def play_until_over(mid, users, limit=600):
    """사람 차례마다 view의 고를 수 가운데 하나를 고르며(번갈아 콜·체크·다이·올리기) 끝까지 둔다. 수마다 돈을 확인한다."""
    before = money(users)
    for i in range(limit):
        m = match(mid)
        if m['status'] != 'playing':
            break
        turn = m['turn_seat']
        options = [o['move'] for o in m['log']['seotda']['options']]
        pick = [x for x in (['call', 'check'] if i % 3 == 0 else ['half', 'ttadang', 'call', 'check']) if x in options] or options
        rolls = [((i * 37 + k * 11) % 100) / 100 for k in range(40)]
        got = move(users[turn], mid, pick[0], rolls=rolls)
        assert isinstance(got, dict), (i, got)
        s = secret(mid)
        assert money(users) == before, i
        for x in sql(f"select seat, uid, held, released from public.seotda_seats where match_id = '{mid}'").splitlines():
            seat, uid, held, released = x.split('|')
            hold = sql(f"select coalesce(sum(amount), 0) from public.stake_holds where match_id = '{mid}' and seat = {seat}")
            if m['status'] == 'playing' and s['seated'][int(seat)]:
                assert int(hold) == s['chips'][int(seat)] + s['bets'][int(seat)] - int(released), (i, seat)
        for u in users:
            held = sql(f"select held from public.wallets where uid = '{u}'")
            holds = sql(f"select coalesce(sum(amount), 0) from public.stake_holds where uid = '{u}'")
            assert held == holds, (i, u)
    return match(mid)


def test_house_money_zero_sum():
    mid, users = open_room([300000, 300000], 10000, bots=('easy', 'hard'))
    before = money(users)
    m = match(mid)
    for u in users:
        as_user(u, f"select public.match_presence('{mid}', true);")
    as_user(users[0], f"select public.rps_throw('{mid}', 0::smallint);")
    as_user(users[1], f"select public.rps_throw('{mid}', 2::smallint);")
    m = match(mid)
    assert m['opening'].get('chooser') == 0, m['opening']
    as_user(users[0], prefix(rolls=[0.5] * 40) + f"select public.rps_choose_direction('{mid}', true);")
    m = match(mid)
    assert m['log']['seotda']['house'] == [False, False, True, True]
    assert m['turn_seat'] in (0, 1)
    m = play_until_over(mid, users)
    assert m['status'] == 'finished', m['status']
    assert money(users) == before
    assert all(rooms.wallet(u)[1] == 0 for u in users)
    entries = sql(f"select uid, sum(amount) from public.wallet_entries where match_id = '{mid}' group by uid").splitlines()
    assert entries, '판마다의 손익 내역이 없다'
    for line in entries:
        uid, total = line.split('|')
        assert int(total) == rooms.wallet(uid)[0] - 300000, line
    seats = sql(f"select held, released from public.seotda_seats where match_id = '{mid}' order by seat").splitlines()
    assert [s.split('|')[0] for s in seats] == ['300000', '300000']
    assert sum(int(s.split('|')[1]) for s in seats) == 600000
    # 사람이 이긴 판은 컴퓨터 칩만큼 받지 않는다: 사람 둘의 지갑 합은 처음 그대로다.
    events = [e for e in secret(mid)['events']]
    assert any(e['type'] == 'matchOver' for e in events) or m['status'] == 'finished'


def started(chips=(300000, 300000), stake=10000):
    mid, users = open_room(list(chips), stake)
    g = next(g for g in V['games'] if g['players'] == 2)
    open_play(mid, users, 0, True, g['deck'])
    return mid, users


def test_stale_revision():
    mid, users = started()
    turn = match(mid)['turn_seat']
    rev = match(mid)['event_count']
    assert move(users[turn], mid, 'check', revision=rev - 1) == 'ERROR:  stale revision'
    got = move(users[turn], mid, 'check', revision=rev)
    assert isinstance(got, dict) and got['revision'] == rev + 1
    assert move(users[turn], mid, 'check', revision=rev) == 'ERROR:  stale revision'


def test_차례가_아니거나_합법이_아닌_수는_거절하고_패를_말하지_않는다():
    mid, users = started()
    turn = match(mid)['turn_seat']
    other = 1 - turn
    assert move(users[other], mid, 'check') == 'ERROR:  not your turn'
    msg = move(users[turn], mid, 'fold')
    assert msg == 'ERROR:  illegal move' and not cards_in(msg)
    stranger = account_user('구경꾼')
    assert move(stranger, mid, 'check') == 'ERROR:  not a participant'
    assert 'not a participant' in err(stranger, f"select public.seotda_hand('{mid}');")
    mine = hand(users[other], mid)
    assert mine['seat'] == other and mine['hand'] == secret(mid)['hands'][other]


def test_앱은_섯다_판_행을_직접_쓰지_못한다():
    mid, users = started()
    host = users[0]
    assert 'server owned match' in err(host, f"""update public.matches set log = log || '{{"moves":[]}}' where id = '{mid}';""")
    assert 'server owned match' in err(host, f"update public.matches set turn_seat = 1 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set status = 'finished', winner_seat = 0 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set event_count = event_count + 1 where id = '{mid}';")
    assert err(host, "select count(*) from public.seotda_secrets;").startswith('ERROR:  permission denied')


def test_내_패_읽기는_최근_쓰기들의_사건을_함께_주어_놓친_공개를_이어_볼_수_있다():
    g = next(g for g in V['games'] if g['players'] == 2)
    mid, users = open_room(g['chips'], g['ante'])
    open_play(mid, users, g['dealer'], g['clockwise'], g['deck'])
    views = {1: match(mid)['log']['seotda']['events']}
    for step in g['steps'][:4]:
        got = move(users[step['seat']], mid, step['move'], decks=step.get('decks'))
        assert isinstance(got, dict), got
        views[got['revision']] = match(mid)['log']['seotda']['events']
    recent = hand(users[0], mid)['recent']
    assert [r['revision'] for r in recent] == sorted(views) and all(strip(r['events']) == strip(views[r['revision']]) for r in recent)
    # 오래된 것은 여덟 쓰기까지만 둔다.
    for step in g['steps'][4:12]:
        if step.get('leave') or step.get('timeout'):
            break
        move(users[step['seat']], mid, step['move'], decks=step.get('decks'))
    assert len(hand(users[1], mid)['recent']) <= 8


def test_나누기_전에는_패가_비고_view가_없다():
    mid, users = open_room([300000, 300000], 10000)
    got = hand(users[0], mid)
    assert got['hand'] == [] and got.get('view') is None


if __name__ == '__main__':
    run_tests(globals())
