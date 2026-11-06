"""P20b 섯다 서버 판정이 Swift 엔진과 수마다 같은 답을 내는지 기준 수열(seotda_vectors.json)로 맞춘다."""
import json, os, subprocess
from harness import *

V = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'seotda_vectors.json')))


def strip(x):
    """값이 null인 열쇠를 재귀로 지운다(Swift는 nil 열쇠를 빼고, SQL은 null을 둘 수 있다)."""
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if v is not None}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def lit(value):
    return '$j$' + json.dumps(value, separators=(',', ':'), ensure_ascii=False) + '$j$::jsonb'


def prefix(decks=None, rolls=None):
    out = ''
    if decks:
        out += f"select set_config('yacht.seotda_decks', $j${json.dumps(decks)}$j$, false) is null;\n"
    if rolls:
        out += f"select set_config('yacht.seotda_bot_rolls', $j${json.dumps(rolls)}$j$, false) is null;\n"
    return out


def value(expr, decks=None, rolls=None):
    out = sql(prefix(decks, rolls) + f"select ({expr})::text;")
    line = out.splitlines()[-1] if out else ''
    return None if line == '' else json.loads(line)


def failure(expr):
    r = sql(f"select ({expr})::text;", ok=False)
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


def test_패_20장의_순서와_190쌍_판정이_엔진과_같다():
    ords = value("select json_agg(public.seotda_card_ord(c) order by o) from unnest(public.seotda_deck()) with ordinality u(c, o)")
    assert ords == list(range(20)) and value("to_jsonb(public.seotda_deck())") == V['deck']
    assert value("public.seotda_card_ord('11-gwang')") is None
    got = value(f"""select jsonb_agg(jsonb_build_object('a', p ->> 'a', 'b', p ->> 'b') || public.seotda_evaluate(p ->> 'a', p ->> 'b') order by o)
                    from jsonb_array_elements({lit(V['pairs'])}) with ordinality e(p, o)""")
    assert strip(got) == V['pairs'], diff(strip(got), V['pairs'])
    # 패 순서가 바뀌어도 같은 판정이다.
    assert value("public.seotda_evaluate('07-yeol', '04-yeol')") == {'step': 27, 'name': '암행어사', 'special': 'amhaengeosa'}


def test_공개_판정():
    def resolve(hands):
        return strip(value(f"public.seotda_resolve({lit(hands)})"))
    assert resolve({'0': ['03-gwang', '08-gwang'], '1': ['10-yeol', '10-cheongdan']}) == {'type': 'win', 'seat': 0}
    assert resolve({'0': ['04-yeol', '07-yeol'], '1': ['01-gwang', '08-gwang']}) == {'type': 'win', 'seat': 0, 'caught': 'amhaengeosa'}
    assert resolve({'0': ['03-gwang', '07-yeol'], '2': ['09-yeol', '09-cheongdan']}) == {'type': 'win', 'seat': 0, 'caught': 'ttaengjabi'}
    assert resolve({'0': ['04-chodan', '09-cheongdan'], '1': ['01-gwang', '02-yeol']}) == {'type': 'rematch', 'seats': [0, 1], 'reason': 'gusa'}
    assert resolve({'0': ['04-yeol', '09-yeol'], '1': ['08-gwang', '08-pi-1']}) == {'type': 'rematch', 'seats': [0, 1], 'reason': 'gusa'}
    assert resolve({'1': ['02-yeol', '03-hongdan'], '3': ['06-yeol', '09-cheongdan']}) == {'type': 'rematch', 'seats': [1, 3], 'reason': 'tie'}


def test_판_시작과_수마다_같은_상태_공개_투영_고를_수():
    checked = 0
    for g in V['games']:
        got = value(f"public.seotda_start({lit(g['chips'])}, {g['ante']}, {g['dealer']}, {str(g['clockwise']).lower()}, {lit(g.get('house'))})",
                    decks=[g['deck']])
        assert strip(got) == strip(g['initial']), (g['name'], diff(strip(got), strip(g['initial'])))
        prev = g['initial']
        for i, step in enumerate(g['steps']):
            call = (f"public.seotda_leave({lit(prev)}, {step['seat']})" if step.get('leave')
                    else f"public.seotda_apply({lit(prev)}, {step['seat']}, '{step['move']}')")
            got = value(f"""select json_build_object('s', s, 'v', public.seotda_view(s), 'o', public.seotda_options({lit(prev)}),
                              'd', public.seotda_default_move({lit(prev)}), 'c', public.seotda_current_seat(s))
                            from (select {call} s) t""", decks=step.get('decks'))
            where = f"{g['name']} 수 {i} {step.get('move') or 'leave'}"
            assert strip(got['s']) == strip(step['state']), (where, diff(strip(got['s']), strip(step['state'])))
            assert strip(got['v']) == strip(step['view']), (where, diff(strip(got['v']), strip(step['view'])))
            assert strip(got['o']) == step['options'], (where, got['o'], step['options'])
            assert got['c'] == step['state'].get('turn'), where
            if step.get('timeout'):
                assert got['d'] == step['move'], (where, got['d'])
            prev = step['state']
            checked += 1
    assert checked == sum(len(g['steps']) for g in V['games']) and checked > 500


def some_state(pred):
    for g in V['games']:
        for s in [g['initial']] + [st['state'] for st in g['steps']]:
            if s.get('turn') is not None and pred(s):
                return s
    raise AssertionError('상태가 기준 수열에 없다')


def test_합법이_아닌_수는_패를_드러내지_않고_거절한다():
    s = some_state(lambda s: True)
    turn = s['turn']
    other = next(x for x in range(s['players']) if x != turn)
    for expr in (f"public.seotda_apply({lit(s)}, {other}, 'die')", f"public.seotda_apply({lit(s)}, {turn}, 'fold')"):
        msg = failure(expr)
        assert msg == 'ERROR:  illegal move', msg
    raised = some_state(lambda s: s['raised'][s['turn']])
    assert failure(f"public.seotda_apply({lit(raised)}, {raised['turn']}, 'ttadang')") == 'ERROR:  illegal move'
    assert failure(f"public.seotda_apply({lit(s)}, {turn}, 'die')") == 'OK'
    # 앉지 않은 좌석이나 끝난 판의 나가기는 상태를 바꾸지 않는다.
    over = next(g['steps'][-1]['state'] for g in V['games'])
    assert strip(value(f"public.seotda_leave({lit(over)}, 0)")) == strip(over)


def test_섞기는_20장을_고루_섞는다():
    stats = value("""select json_build_object('first', count(distinct d ->> 0), 'distinct', count(distinct d::text),
                       'whole', bool_and((select count(distinct e) from jsonb_array_elements_text(d) e) = 20 and jsonb_array_length(d) = 20),
                       'repeat', bool_or(d = prev))
                     from (select d, lag(d) over (order by i) prev from (select i, public.seotda_shuffle() d from generate_series(1, 2000) i) a) t""")
    assert stats == {'first': 20, 'distinct': 2000, 'whole': True, 'repeat': False}, stats


def harness_db():
    import harness
    return harness.DB


def test_앱_요청에서는_고정_더미와_굴림을_무시한다():
    good = V['games'][0]['deck']
    assert value("public.seotda_shuffle()", decks=[good]) == good
    assert value("public.seotda_bot_roll()", rolls=[0.25]) == 0.25
    sql("do $$ begin if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login; end if; end $$;")
    sql("grant usage on schema extensions to authenticator; "
        "grant execute on function public.seotda_shuffle(), public.seotda_deck(), public.seotda_bot_roll() to authenticator;")
    cmd = [os.environ['PG_BIN'] + '/psql', '-XAtq', '-h', os.environ['PG_SOCK'], '-p', os.environ['PG_PORT'],
           '-U', 'authenticator', '-d', harness_db(), '-v', 'ON_ERROR_STOP=1']
    q = prefix([good], [0.25] * 20) + "select public.seotda_shuffle()::text;\n" + \
        "select bool_and(public.seotda_bot_roll() <> 0.25)::text from generate_series(1, 20);"
    r = subprocess.run(cmd, input=q.encode(), capture_output=True)
    assert r.returncode == 0, r.stderr.decode()
    lines = r.stdout.decode().strip().splitlines()
    assert json.loads(lines[-2]) != good and lines[-1] == 'true', lines


def test_컴퓨터는_늘_합법이고_자기_패와_공개_정보만_본다():
    table = value("select json_agg(json_build_object('a', a, 'b', b, 'equity', equity) order by public.seotda_card_ord(a), public.seotda_card_ord(b)) from public.seotda_bot_pairs")
    assert table == V['bot']['pairs']
    first = value("select json_agg(json_build_object('card', card, 'equity', equity) order by public.seotda_card_ord(card)) from public.seotda_bot_first")
    assert first == V['bot']['first']
    states = [st['state'] for g in V['games'] for st in g['steps'] if st['state'].get('turn') is not None][:120]
    rolls = [round(0.05 + 0.9 * ((i * 37) % 100) / 100, 4) for i in range(2 * len(states) * 3)]
    got = value(f"""select json_agg(json_build_object('m', public.seotda_bot_move(s, (s ->> 'turn')::integer, l),
                        'legal', public.seotda_options(s)) order by n, l)
                    from jsonb_array_elements({lit(states)}) with ordinality e(s, n), unnest(array['easy', 'normal', 'hard']) l""",
                rolls=rolls)
    assert all(any(o['move'] == x['m'] for o in x['legal']) for x in got), got[:3]
    # 남의 패와 더미만 바꾼 두 상태는 같은 굴림이면 같은 수다.
    for s in states[:40]:
        seat = s['turn']
        other = dict(s)
        swap = [h for i, h in enumerate(s['hands']) if i != seat]
        pool = [c for c in V['deck'] if c not in s['hands'][seat]]
        replaced, k = [], 0
        for i, h in enumerate(s['hands']):
            if i == seat:
                replaced.append(h)
            else:
                replaced.append(pool[k:k + len(h)]); k += len(h)
        other['hands'] = replaced
        other['deck'] = pool[k:k + len(s['deck'])]
        for level in ('easy', 'normal', 'hard'):
            a = value(f"to_jsonb(public.seotda_bot_move({lit(s)}, {seat}, '{level}'))", rolls=[0.3, 0.7])
            b = value(f"to_jsonb(public.seotda_bot_move({lit(other)}, {seat}, '{level}'))", rolls=[0.3, 0.7])
            assert a == b, (level, a, b, swap)


def test_판정_함수는_앱이_부를_수_없다():
    uid = new_user()
    assert err(uid, "select public.seotda_shuffle();").startswith('ERROR:  permission denied')
    assert err(uid, "select public.seotda_apply('{}'::jsonb, 0, 'die');").startswith('ERROR:  permission denied')
    assert err(uid, "select count(*) from public.seotda_bot_pairs;").startswith('ERROR:  permission denied')


run_tests(globals())
