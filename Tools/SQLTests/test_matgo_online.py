"""P19b 서버가 쥐는 맞고 판: 두 계정이 matgo_move로 기준 수열을 두면 공개 투영이 수마다 같고, 손패·더미는 어디에도 새지 않는다."""
import json, os
from harness import *
import test_matgo_rooms as rooms

V = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'matgo_vectors.json')))
IDS = [c['id'] for c in V['cards']]


def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if v is not None}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def decks_prefix(decks):
    return f"select set_config('yacht.matgo_decks', $j${json.dumps(decks)}$j$, false);\n" if decks else ''


def started_match(stake=1000):
    rid, host, guest = rooms.pair(stake)
    assert rooms.ready(guest, rid) == 'OK'
    mid = json.loads(rooms.start(host, rid))['match']['id']
    return mid, host, guest


def open_play(mid, host, guest, deck, dealer=0):
    """둘 다 접속하고 방장 바위·손님 가위로 방장이 이겨, 정한 더미로 dealer 좌석이 선이 되게 고른다."""
    for u in (host, guest):
        as_user(u, f"select public.match_presence('{mid}', true);")
    as_user(host, f"select public.rps_throw('{mid}', 0::smallint);")
    as_user(guest, f"select public.rps_throw('{mid}', 2::smallint);")
    as_user(host, decks_prefix([deck]) + f"select public.rps_choose('{mid}', {'true' if dealer == 0 else 'false'});")


def match(mid):
    return row('matches', f"id = '{mid}'")


def secret(mid):
    out = sql(f"select state::text from public.matgo_secrets where match_id = '{mid}'")
    return json.loads(out) if out else None


def move(uid, mid, mv, revision=None, decks=None):
    rev = match(mid)['event_count'] if revision is None else revision
    q = decks_prefix(decks) + f"select public.matgo_move('{mid}', {rev}, $j${json.dumps(mv)}$j$::jsonb)::text;"
    r = as_user(uid, q, ok=False)
    if r.returncode:
        return r.stderr.strip().splitlines()[0]
    return json.loads(r.stdout.strip().splitlines()[-1])


def hand(uid, mid):
    return json.loads(as_user(uid, f"select public.matgo_hand('{mid}')::text;"))


def server(q):
    sql("select set_config('yacht.clock', 'on', false);\n" + q)


def clear_sent():
    """나가리 전 판의 공개 패가 새 손패와 겹쳐 보이지 않게, 수마다 그 수가 낳은 방송·알림만 본다."""
    sql("delete from realtime.sent; delete from net.calls;")


def cards_in(text):
    return {c for c in IDS if f'"{c}"' in text}


def assert_hidden(mid, before=''):
    """그 시점 비밀 표의 두 손패와 더미에 있는 패가 행·방송·알림 본문에 없다. 흔들어 보인 패는 규칙상 공개다.
    나가리로 다시 나눈 수는 지난 판의 공개 패(직전 행과 이번 사건)가 새 손패와 겹칠 수 있으므로 그것만 뺀다."""
    s = secret(mid)
    hidden = set(s['hands'][0] + s['hands'][1] + s['deck']) - set(s['shown'][0] + s['shown'][1])
    if any(e['type'] == 'nagari' for e in s['events']):
        view = match(mid)['log']['matgo']
        hidden -= cards_in(before) | cards_in(json.dumps(view['events']))
    texts = [sql(f"select row_to_json(m)::text from public.matches m where id = '{mid}'"),
             sql(f"select coalesce(string_agg(rec::text, ' '), '') from realtime.sent where topic = 'match:{mid}'"),
             sql("select coalesce(string_agg(body::text, ' '), '') from net.calls")]
    for text in texts:
        leaked = hidden & cards_in(text)
        assert not leaked, f'{sorted(leaked)}이 새어 나간다'


def game(pred):
    return next(g for g in V['games'] if pred(g))


def replay(g):
    mid, host, guest = started_match()
    open_play(mid, host, guest, g['deck'], g['dealer'])
    m = match(mid)
    assert m['event_count'] == 1 and strip(m['log']['matgo']) == strip(view_of(g['initial']))
    users = [host, guest]
    for i, step in enumerate(g['steps']):
        uid = users[step['seat']]
        before = sql(f"select row_to_json(m)::text from public.matches m where id = '{mid}'")
        clear_sent()
        got = move(uid, mid, step['move'], decks=[step['redeal']] if step.get('redeal') else None)
        assert isinstance(got, dict), (g['name'], i, got)
        m = match(mid)
        assert strip(m['log']['matgo']) == strip(step['view']), (g['name'], i)
        assert got['revision'] == m['event_count'] == i + 2 and got['seat'] == step['seat']
        assert got['hand'] == step['state']['hands'][step['seat']]
        assert strip(secret(mid)) == strip(step['state']), (g['name'], i)
        assert sql(f"select count(*) from realtime.sent where topic = 'match:{mid}'") != '0'
        assert_hidden(mid, before)
        other = 1 - step['seat']
        assert hand(users[other], mid)['hand'] == step['state']['hands'][other]
    m = match(mid)
    assert m['status'] == 'finished' and m['winner_seat'] == g['result']['winner'] and m['turn_seat'] is None
    return mid, host, guest


def view_of(state):
    v = {k: val for k, val in state.items() if k not in ('hands', 'deck', 'pending')}
    v['handCounts'] = [len(state['hands'][0]), len(state['hands'][1])]
    v['deckCount'] = len(state['deck'])
    if v['phase']['type'] == 'chongtong':
        v['phase'] = {k: val for k, val in v['phase'].items() if k != 'month'}
    return v


def test_기준_수열_세_판을_서버_판으로_끝까지_두면_수마다_같다():
    replay(V['games'][0])
    replay(game(lambda g: any(s.get('redeal') for s in g['steps'])))
    replay(game(lambda g: any(s['move'] == {'type': 'chongtong', 'win': False} for s in g['steps'])))


def first_play(mid, uid):
    s = secret(mid)
    return {'type': 'play', 'card': s['hands'][s['turn']][0], 'shake': False}


def test_stale_revision():
    mid, host, guest = started_match()
    open_play(mid, host, guest, V['games'][0]['deck'])
    mv = first_play(mid, host)
    assert isinstance(move(host, mid, mv, revision=1), dict)
    assert move(host, mid, mv, revision=1) == 'ERROR:  stale revision'
    assert move(guest, mid, first_play(mid, guest), revision=1) == 'ERROR:  stale revision'


def test_차례가_아니거나_합법이_아닌_수는_거절하고_패를_말하지_않는다():
    mid, host, guest = started_match()
    g = V['games'][0]
    open_play(mid, host, guest, g['deck'])
    s = secret(mid)
    theirs = s['hands'][1][0]
    assert move(guest, mid, {'type': 'play', 'card': theirs, 'shake': False}) == 'ERROR:  not your turn'
    assert move(host, mid, {'type': 'play', 'card': theirs, 'shake': False}) == 'ERROR:  illegal move'
    assert move(host, mid, {'type': 'go'}) == 'ERROR:  illegal move'
    stranger = account_user('구경꾼')
    assert move(stranger, mid, first_play(mid, host)) == 'ERROR:  not a participant'
    assert 'not a participant' in err(stranger, f"select public.matgo_hand('{mid}');")
    assert err(host, "select state from public.matgo_secrets;").startswith('ERROR:  permission denied')
    assert hand(host, mid)['hand'] == s['hands'][0] and hand(guest, mid)['hand'] == s['hands'][1]


def test_앱은_맞고_판_행을_직접_쓰지_못한다():
    mid, host, guest = started_match()
    open_play(mid, host, guest, V['games'][0]['deck'])
    assert 'server owned match' in err(host, f"""update public.matches set log = log || '{{"moves":[]}}' where id = '{mid}';""")
    assert 'server owned match' in err(host, f"update public.matches set turn_seat = 1 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set status = 'finished', winner_seat = 0 where id = '{mid}';")
    assert 'server owned match' in err(host, f"update public.matches set event_count = event_count + 1 where id = '{mid}';")
    other = account_user('딴방장')
    r = err(other, """insert into public.matches(code, host_uid, host_name, game, log, opening)
                      values ('123456', auth.uid(), '방장', 'matgo', '{"rulesVersion":1,"moves":[]}', '{"round":1,"thrown":[false,false]}');""")
    assert 'server owned match' in r, r


def test_같은_차례의_물음은_마감을_그대로_두고_차례가_넘어가면_90초로_채운다():
    g = game(lambda g: any(s['state']['phase']['type'] == 'chooseFloor' and s['state']['phase']['seat'] == s['seat']
                           for s in g['steps']))
    mid, host, guest = started_match()
    open_play(mid, host, guest, g['deck'], g['dealer'])
    assert match(mid)['clock']['limitMs'] == 90000
    users = [host, guest]
    for step in g['steps']:
        before = match(mid)['clock']
        move(users[step['seat']], mid, step['move'], decks=[step['redeal']] if step.get('redeal') else None)
        after = match(mid)['clock']
        ph = step['state']['phase']
        if ph['type'] in ('chooseFloor', 'gukjin', 'goStop') and ph['seat'] == step['seat']:
            assert after['deadline'] == before['deadline'] and after['actors'] == [step['seat']]
            return
        assert after['actors'] == [match(mid)['turn_seat']]
        left = float(sql(f"select extract(epoch from ((clock ->> 'deadline')::timestamptz - now())) from public.matches where id = '{mid}'"))
        assert 85 < left <= 90.5, left
    raise AssertionError('같은 차례 물음이 없다')


def test_마감_1초_뒤에_둔_수는_제때로_친다():
    mid, host, guest = started_match()
    open_play(mid, host, guest, V['games'][0]['deck'])
    server(f"update public.matches set clock = clock || jsonb_build_object('deadline', now() - interval '1 second') where id = '{mid}';")
    assert isinstance(move(host, mid, first_play(mid, host)), dict)
    assert match(mid)['clock']['misses'] == [0, 0]


def chongtong_deck():
    """후(좌석 1)의 손패에만 1월 넉 장이 있는 더미."""
    by_month = {m: [c for c in IDS if int(c[:2]) == m] for m in range(1, 13)}
    dealer = [by_month[m][0] for m in range(2, 12)]
    second = by_month[1] + [by_month[m][1] for m in range(2, 8)]
    rest = [c for c in IDS if c not in dealer and c not in second]
    return dealer + second + rest


def test_chongtong_on_second_seat():
    mid, host, guest = started_match()
    open_play(mid, host, guest, chongtong_deck())
    m = match(mid)
    assert m['turn_seat'] == 1 and m['clock']['actors'] == [1]
    assert m['log']['matgo']['phase'] == {'type': 'chongtong', 'seat': 1}
    assert set(IDS[0:4]) <= set(hand(guest, mid)['hand'])
    assert move(host, mid, {'type': 'chongtong', 'win': False}) == 'ERROR:  not your turn'
    assert isinstance(move(guest, mid, {'type': 'chongtong', 'win': False}), dict)
    m = match(mid)
    assert m['turn_seat'] == 0 and m['clock']['actors'] == [0] and m['log']['matgo']['phase'] == {'type': 'play'}


def test_나누기_전에는_손패가_비어_있다():
    mid, host, guest = started_match()
    h = hand(host, mid)
    assert h['hand'] == [] and h['view'] is None and h['seat'] == 0


if __name__ == '__main__':
    run_tests(globals())
