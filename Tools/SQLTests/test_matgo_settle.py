"""P19b 맞고 대신 두기·나가기·정산: 서버가 점수 × 점당 × 배수(묶음 한도 안)로 곧바로 정산하고, 시간 초과는 대신 둔다.
나가기·세 번째 시간 초과·자리 비움으로 진 사람은 그 판의 최대 금액인 점당 × 100을 낸다(P22a, 예전에는 점당 × 7 × 나가리 배수)."""
import json
from harness import *
import test_matgo_online as online
import test_matgo_rooms as rooms

V = online.V
IDS = online.IDS


def game(name):
    return next(g for g in V['games'] if g['name'] == name)


def wallet(uid):
    return rooms.wallet(uid)


def play_until(g, stop, guest_hold=None, stake=1000):
    """기준 판을 stop 수 앞까지 둔다(stop=None이면 끝까지). guest_hold가 있으면 손님의 묶음과 지갑을 그만큼으로 줄여 둔다
    (기준이 점당 × 100이라 묶음은 늘 점당 × 100이고, 그보다 적은 묶음은 시험이 직접 만든다)."""
    rid, host, guest = rooms.pair(stake)
    assert rooms.ready(guest, rid) == 'OK'
    mid = json.loads(rooms.start(host, rid))['match']['id']
    if guest_hold is not None:
        sql(f"""update public.stake_holds set amount = {guest_hold} where match_id = '{mid}' and uid = '{guest}';
                update public.wallets set balance = 0, held = {guest_hold} where uid = '{guest}';""")
    online.open_play(mid, host, guest, g['deck'], g['dealer'])
    users = [host, guest]
    for step in g['steps'][:stop]:
        got = online.move(users[step['seat']], mid, step['move'], decks=[step['redeal']] if step.get('redeal') else None)
        assert isinstance(got, dict), got
    return rid, mid, host, guest


def expire(mid, misses=None, seconds=2):
    """지금 차례의 마감을 지나게 하고 상대가 시계를 깨운다."""
    extra = f", 'misses', '{json.dumps(misses)}'::jsonb" if misses is not None else ''
    online.server(f"""update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '{seconds} seconds'{extra})
                      where id = '{mid}';""")


def tick(uid, mid):
    return json.loads(as_user(uid, f"select public.match_tick('{mid}')::text;"))


def settlement(mid):
    return sql(f"select state from public.match_settlements where match_id = '{mid}'")


def money(uid, mid):
    return json.loads(as_user(uid, f"select public.match_money('{mid}')::text;"))


def test_끝난_판은_점수_곱하기_점당을_진_사람이_낸다():
    g = game('seed-2')
    rid, mid, host, guest = play_until(g, None)
    pay = g['result']['points'] * 1000
    assert g['result']['winner'] == 0
    assert wallet(host) == (1000000 + pay, 0) and wallet(guest) == (1000000 - pay, 0)
    assert settlement(mid) == 'settled'
    assert money(host, mid)['amount'] == pay and money(guest, mid)['amount'] == -pay
    assert sql("select sum(amount) from public.wallet_entries where kind in ('win', 'loss') and match_id = '" + mid + "'") == '0'
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'


def test_settle_capped_by_hold():
    g = game('seed-4')
    assert g['result']['points'] * 1000 > 30000 and g['result']['winner'] == 0
    rid, mid, host, guest = play_until(g, None, guest_hold=30000)
    assert wallet(guest) == (0, 0) and wallet(host) == (1030000, 0)


def test_시간_초과는_서버가_대신_두고_놓친_수로_센다():
    g = V['games'][0]
    rid, mid, host, guest = play_until(g, 0)
    seat = g['dealer']
    users = [host, guest]
    before = online.secret(mid)
    expected = json.loads(sql(f"select public.matgo_apply($j${json.dumps(before)}$j$::jsonb, {seat}, public.matgo_default_move($j${json.dumps(before)}$j$::jsonb))::text"))
    expire(mid)
    tick(users[1 - seat], mid)
    m = online.match(mid)
    misses = [0, 0]
    misses[seat] = 1
    assert m['clock']['misses'] == misses and m['event_count'] == 2 and m['turn_seat'] == 1 - seat
    assert online.secret(mid)['hands'] == expected['hands']
    assert m['log']['matgo']['events'] == expected['events']
    assert isinstance(online.move(users[1 - seat], mid, online.first_play(mid, users[1 - seat])), dict)


def chain_deck():
    """선의 가장 앞 패(1월 광)가 바닥의 1월 홍단·1월 피와 짝이라 고르기가 필요한 더미."""
    by_month = {m: [c for c in IDS if int(c[:2]) == m] for m in range(1, 13)}
    dealer = ['01-gwang'] + [by_month[m][0] for m in range(4, 13)]
    floor = ['01-hongdan', '01-pi-1'] + [by_month[m][1] for m in range(4, 10)]
    # 후의 손패에 같은 월 넉 장(총통)이 생기지 않게 남은 패를 월마다 한 장씩 돌려 담는다.
    rem = [c for c in IDS if c not in dealer + floor]
    pool = list(rem)
    rem.sort(key=lambda c: ([x for x in pool if x[:2] == c[:2]].index(c), IDS.index(c)))
    return dealer + rem[:10] + floor + rem[10:]


def test_substitute_chain_events():
    rid, host, guest = rooms.pair(1000)
    assert rooms.ready(guest, rid) == 'OK'
    mid = json.loads(rooms.start(host, rid))['match']['id']
    online.open_play(mid, host, guest, chain_deck())
    expire(mid)
    tick(guest, mid)
    m = online.match(mid)
    events = m['log']['matgo']['events']
    assert m['event_count'] == 2 and m['turn_seat'] == 1
    assert events[0] == {'type': 'played', 'seat': 0, 'cards': ['01-gwang']}
    assert {'type': 'captured', 'seat': 0, 'cards': ['01-gwang', '01-hongdan']} in events
    assert any(e['type'] == 'flipped' for e in events)


def test_세_번째_연속_초과는_대신_두지_않고_진다_7점_이상이어도():
    g = game('seed-2')
    goStop = next(i for i, s in enumerate(g['steps']) if s['state']['phase']['type'] == 'goStop')
    seat = g['steps'][goStop]['state']['phase']['seat']
    rid, mid, host, guest = play_until(g, goStop + 1)
    m = online.match(mid)
    assert m['turn_seat'] == seat and json.loads(sql(f"select public.matgo_seat_score(state, {seat})::text from public.matgo_secrets where match_id = '{mid}'"))['total'] >= 7
    count = m['event_count']
    misses = [0, 0]
    misses[seat] = 2
    expire(mid, misses)
    tick([host, guest][1 - seat], mid)
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'timeout' and m['winner_seat'] == 1 - seat
    assert m['event_count'] == count
    loser, winner = [host, guest][seat], [host, guest][1 - seat]
    assert wallet(loser) == (1000000 - 100000, 0) and wallet(winner) == (1000000 + 100000, 0)
    assert money(loser, mid)['amount'] == -100000 and money(winner, mid)['amount'] == 100000


def test_제때_둔_수는_놓친_수를_지운다():
    g = V['games'][0]
    rid, mid, host, guest = play_until(g, 0)
    misses = [0, 0]
    misses[g['dealer']] = 1
    online.server(f"""update public.matches set clock = clock || '{{"misses":{json.dumps(misses)}}}'::jsonb where id = '{mid}';""")
    assert isinstance(online.move([host, guest][g['dealer']], mid, g['steps'][0]['move']), dict)
    assert online.match(mid)['clock']['misses'] == [0, 0]


def test_나가리_다음_판은_2배이고_시간_초과로_지면_나가리_배수와_상관없이_점당_100배를_낸다():
    g = game('seed-11')
    redeal = next(i for i, s in enumerate(g['steps']) if s.get('redeal'))
    rid, mid, host, guest = play_until(g, redeal + 1)
    m = online.match(mid)
    view = m['log']['matgo']
    assert view['nagari'] == 2 and view['dealer'] == g['dealer'] and m['turn_seat'] == online.secret(mid)['turn']
    seat = m['turn_seat']
    misses = [0, 0]
    misses[seat] = 2
    expire(mid, misses)
    tick([host, guest][1 - seat], mid)
    loser = [host, guest][seat]
    winner = [host, guest][1 - seat]
    assert online.match(mid)['end_reason'] == 'timeout'
    assert wallet(loser) == (1000000 - 100000, 0) and wallet(winner) == (1000000 + 100000, 0)


def test_가위바위보_중에_나가면_무효로_돌려받는다():
    rid, host, guest = rooms.pair(1000)
    assert rooms.ready(guest, rid) == 'OK'
    mid = json.loads(rooms.start(host, rid))['match']['id']
    as_user(host, f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'abandoned' and m['end_reason'] == 'void'
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0) and settlement(mid) == 'refunded'


def test_패를_받은_뒤_첫_수_전에_나가도_점당_100배를_낸다():
    # 맞고는 첫 수 전에 손패를 이미 받으므로, 패를 보고 공짜로 판을 깨지 못하게 나눈 순간부터 판이 시작된다(사용자 결정 10-31).
    rid, mid, host, guest = play_until(V['games'][0], 0)
    assert online.match(mid)['clock']['started'] is True
    as_user(host, f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'away' and m['winner_seat'] == 1
    assert wallet(host) == (1000000 - 100000, 0) and wallet(guest) == (1000000 + 100000, 0) and settlement(mid) == 'settled'
    assert sql(f"select string_agg(kind || ':' || amount, ',' order by amount) from public.wallet_entries where match_id = '{mid}'") == 'loss:-100000,win:100000'


def test_첫_수_뒤에_나가면_점당_100배를_낸다():
    rid, mid, host, guest = play_until(V['games'][0], 1)
    as_user(guest, f"select public.leave_match('{mid}');")
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'away' and m['winner_seat'] == 0
    assert wallet(guest) == (1000000 - 100000, 0) and wallet(host) == (1000000 + 100000, 0)
    assert row('rooms', f"id = '{rid}'")['status'] == 'waiting'


def test_점당이_커도_나가면_점당_100배이고_묶음이_모자라면_묶음까지만_낸다():
    rid, mid, host, guest = play_until(V['games'][0], 1, stake=5000)
    assert wallet(host) == (500000, 500000) and wallet(guest) == (500000, 500000)
    as_user(host, f"select public.leave_match('{mid}');")
    assert wallet(host) == (500000, 0) and wallet(guest) == (1500000, 0)
    # 묶음이 점당 × 100보다 적은 판(예전 기준으로 시작한 판)은 진 사람의 묶음까지만 옮긴다.
    rid, mid, host, guest = play_until(V['games'][0], 1, guest_hold=30000)
    as_user(guest, f"select public.leave_match('{mid}');")
    assert wallet(guest) == (0, 0) and wallet(host) == (1030000, 0)
    assert sql(f"select sum(amount) from public.wallet_entries where kind in ('win', 'loss') and match_id = '{mid}'") == '0'


def test_자리_비움_몫이_다하면_away로_정산한다():
    rid, mid, host, guest = play_until(V['games'][0], 1)
    online.server(f"""update public.matches set clock = clock || jsonb_build_object(
                        'present', '[true,false]'::jsonb, 'awaySince', jsonb_build_array(null, now() - interval '301 seconds'),
                        'awayUsedMs', '[0,0]'::jsonb) where id = '{mid}';""")
    tick(host, mid)
    m = online.match(mid)
    assert m['end_reason'] == 'away' and m['winner_seat'] == 0
    assert wallet(guest) == (1000000 - 100000, 0) and wallet(host) == (1000000 + 100000, 0)


if __name__ == '__main__':
    run_tests(globals())
