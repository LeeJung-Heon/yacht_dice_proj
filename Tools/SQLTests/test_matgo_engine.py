"""P19b 맞고 서버 판정이 Swift 엔진과 수마다 같은 답을 내는지 기준 수열(matgo_vectors.json)로 맞춘다."""
import json, os, subprocess
from harness import *

V = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'matgo_vectors.json')))


def strip(x):
    """값이 null인 열쇠를 재귀로 지운다(Swift는 nil 열쇠를 빼고, SQL은 null을 둘 수 있다)."""
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if v is not None}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def lit(value):
    return '$j$' + json.dumps(value, separators=(',', ':'), ensure_ascii=False) + '$j$::jsonb'


def decks_prefix(decks):
    return f"select set_config('yacht.matgo_decks', $j${json.dumps(decks)}$j$, false);\n" if decks else ''


def value(expr, decks=None):
    out = sql(decks_prefix(decks) + f"select ({expr})::text;")
    line = out.splitlines()[-1] if out else ''
    return None if line == '' else json.loads(line)


def failure(expr, decks=None):
    r = sql(decks_prefix(decks) + f"select ({expr})::text;", ok=False)
    return r.stderr.strip().splitlines()[0] if r.returncode else 'OK'


def diff(a, b, path=''):
    """처음 다른 곳의 경로."""
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b)):
            if a.get(k) != b.get(k):
                return diff(a.get(k), b.get(k), f'{path}.{k}')
    if isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)):
            if x != y:
                return diff(x, y, f'{path}[{i}]')
    return f'{path}: SQL {json.dumps(a, ensure_ascii=False)} / Swift {json.dumps(b, ensure_ascii=False)}'


def test_카드_표가_엔진과_같다():
    got = value("""select json_agg(json_build_object('id', c, 'ord', public.matgo_card_ord(c), 'month', public.matgo_card_month(c),
                     'kind', public.matgo_card_kind(c), 'dan', public.matgo_card_dan(c)) order by public.matgo_card_ord(c))
                   from unnest(public.matgo_card_ids()) c""")
    assert strip(got) == V['cards'], diff(strip(got), V['cards'])


def test_점수표():
    def score(cards, as_pi=False):
        return value(f"public.matgo_score({lit(cards)}, {str(as_pi).lower()})")
    assert score(['01-gwang', '03-gwang', '08-gwang'])['gwang'] == 3
    assert score(['01-gwang', '03-gwang', '12-gwang'])['gwang'] == 2
    assert score(['01-gwang', '03-gwang', '08-gwang', '11-gwang', '12-gwang'])['gwang'] == 15
    pis = ['01-pi-1', '01-pi-2', '02-pi-1', '02-pi-2', '03-pi-1', '03-pi-2', '04-pi-1', '04-pi-2']
    assert score(pis + ['11-ssangpi'])['pi'] == 1 and score(pis + ['11-ssangpi'])['piCount'] == 10
    assert score(pis + ['09-yeol'], as_pi=True)['piCount'] == 10 and score(pis + ['09-yeol'])['piCount'] == 8
    s = score(['02-yeol', '04-yeol', '08-yeol'])
    assert s['godori'] == 5 and s['sets'] == ['godori'] and s['total'] == 5
    s = score(['01-hongdan', '02-hongdan', '03-hongdan', '12-tti'])
    assert s['dan'] == 3 and s['sets'] == ['hongdan'] and s['ttiCount'] == 4
    assert score(['04-chodan', '05-chodan', '07-chodan', '06-cheongdan', '09-cheongdan', '10-cheongdan'])['total'] == 8  # 초단 3 + 청단 3 + 띠 6장 2


def test_나누기가_기준과_같다():
    for g in V['games']:
        got = value(f"public.matgo_deal({lit(g['deck'])}, {g['dealer']}, 1)")
        assert strip(got) == strip(g['initial']), (g['name'], diff(strip(got), strip(g['initial'])))


def test_수마다_같은_상태와_공개_투영과_점수():
    checked = 0
    for g in V['games']:
        prev = g['initial']
        for i, step in enumerate(g['steps']):
            decks = [step['redeal']] if step.get('redeal') else None
            got = value(f"""select json_build_object('s', s, 'v', public.matgo_view(s),
                              'legal', jsonb_array_length(public.matgo_legal({lit(prev)})),
                              'scores', jsonb_build_array(public.matgo_seat_score(s, 0) -> 'total', public.matgo_seat_score(s, 1) -> 'total'))
                            from (select public.matgo_apply({lit(prev)}, {step['seat']}, {lit(step['move'])}) s) t""", decks)
            where = f"{g['name']} 수 {i} {step['move']}"
            assert got['legal'] == step['legalCount'], (where, got['legal'], step['legalCount'])
            assert strip(got['s']) == strip(step['state']), (where, diff(strip(got['s']), strip(step['state'])))
            assert strip(got['v']) == strip(step['view']), (where, diff(strip(got['v']), strip(step['view'])))
            assert got['scores'] == step['scores'], (where, got['scores'], step['scores'])
            prev = step['state']
            checked += 1
        assert strip(prev.get('result')) == strip(g['result']), g['name']
    assert checked == sum(len(g['steps']) for g in V['games']) and checked > 400


def state_at(phase_type, pred=lambda s: True):
    for g in V['games']:
        for step in [{'state': g['initial']}] + g['steps']:
            s = step['state']
            if s['phase']['type'] == phase_type and pred(s):
                return s
    raise AssertionError(f'{phase_type} 상태가 기준 수열에 없다')


def test_합법이_아닌_수는_거절한다():
    s = state_at('play', lambda s: s['drawOnly'][s['turn']] == 0)
    turn = s['turn']
    mine, theirs = s['hands'][turn][0], s['hands'][1 - turn][0]
    assert failure(f"public.matgo_apply({lit(s)}, {1 - turn}, {lit({'type': 'play', 'card': theirs, 'shake': False})})") \
        == 'ERROR:  illegal move'
    assert failure(f"public.matgo_apply({lit(s)}, {turn}, {lit({'type': 'play', 'card': theirs, 'shake': False})})") \
        == 'ERROR:  illegal move'
    assert failure(f"public.matgo_apply({lit(s)}, {turn}, {lit({'type': 'go'})})") == 'ERROR:  illegal move'
    assert failure(f"public.matgo_apply({lit(s)}, {turn}, {lit({'type': 'choose', 'card': mine})})") == 'ERROR:  illegal move'
    assert failure(f"public.matgo_apply({lit(s)}, {turn}, {lit({'type': 'play', 'card': mine})})") == 'ERROR:  illegal move'
    assert failure(f"public.matgo_apply({lit(s)}, {turn}, {lit({'type': 'play', 'card': mine, 'shake': False})})") == 'OK'
    c = state_at('chooseFloor')
    seat = c['phase']['seat']
    other = next(x for x in V['cards'] if x['id'] not in c['phase']['options'])['id']
    assert failure(f"public.matgo_apply({lit(c)}, {seat}, {lit({'type': 'choose', 'card': other})})") == 'ERROR:  illegal move'


def test_바닥_넉_장이면_다음_순서로_나눈다():
    ids = [c['id'] for c in V['cards']]
    january = ids[0:4]
    rest = ids[4:]
    bad = rest[:20] + january + rest[20:]
    good = V['games'][0]['deck']
    assert value(f"public.matgo_deal({lit(bad)}, 0, 1)") is None
    assert value("public.matgo_new_deal(0, 1)", decks=[bad, good]) == value(f"public.matgo_deal({lit(good)}, 0, 1)")
    assert failure(f"public.matgo_deal({lit(good[:47])}, 0, 1)") == 'ERROR:  invalid deck'


def test_섞기는_48장을_고루_섞는다():
    stats = value("""select json_build_object('first', count(distinct d ->> 0), 'distinct', count(distinct d::text),
                       'whole', bool_and((select count(distinct e) from jsonb_array_elements_text(d) e) = 48 and jsonb_array_length(d) = 48))
                     from (select public.matgo_shuffle() d from generate_series(1, 2000)) t""")
    assert stats == {'first': 48, 'distinct': 2000, 'whole': True}, stats


def test_앱_요청에서는_고정_더미를_무시한다():
    good = V['games'][0]['deck']
    assert value("public.matgo_shuffle()", decks=[good]) == good
    sql("do $$ begin if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login; end if; end $$;")
    sql("grant usage on schema extensions to authenticator; grant execute on function public.matgo_shuffle(), public.matgo_card_ids() to authenticator;")
    cmd = [os.environ['PG_BIN'] + '/psql', '-XAtq', '-h', os.environ['PG_SOCK'], '-p', os.environ['PG_PORT'],
           '-U', 'authenticator', '-d', harness_db(), '-v', 'ON_ERROR_STOP=1']
    q = decks_prefix([good]) + "select public.matgo_shuffle()::text;"
    r = subprocess.run(cmd, input=q.encode(), capture_output=True)
    assert r.returncode == 0, r.stderr.decode()
    assert json.loads(r.stdout.decode().strip().splitlines()[-1]) != good


def harness_db():
    import harness
    return harness.DB


def test_대신_두는_수():
    play = state_at('play', lambda s: s['drawOnly'][s['turn']] == 0)
    order = [c['id'] for c in V['cards']]
    lowest = min(play['hands'][play['turn']], key=order.index)
    assert value(f"public.matgo_default_move({lit(play)})") == {'type': 'play', 'card': lowest, 'shake': False}
    assert value(f"public.matgo_default_move({lit(state_at('play', lambda s: s['drawOnly'][s['turn']] > 0))})") == {'type': 'flip'}
    c = state_at('chooseFloor')
    assert value(f"public.matgo_default_move({lit(c)})") == {'type': 'choose', 'card': c['phase']['options'][0]}
    assert value(f"public.matgo_default_move({lit(state_at('gukjin'))})") == {'type': 'gukjin', 'asPi': False}
    assert value(f"public.matgo_default_move({lit(state_at('goStop'))})") == {'type': 'stop'}
    assert value(f"public.matgo_default_move({lit(state_at('chongtong'))})") == {'type': 'chongtong', 'win': False}
    assert value(f"public.matgo_default_move({lit(V['games'][0]['steps'][-1]['state'])})") is None
    for s in (play, c, state_at('goStop')):
        assert value(f"public.matgo_legal({lit(s)}) @> jsonb_build_array(public.matgo_default_move({lit(s)}))") is True


def test_판정_함수는_앱이_부를_수_없다():
    uid = new_user()
    assert err(uid, "select public.matgo_shuffle();").startswith('ERROR:  permission denied')
    assert err(uid, f"select public.matgo_apply('{{}}'::jsonb, 0, '{{}}'::jsonb);").startswith('ERROR:  permission denied')


run_tests(globals())
