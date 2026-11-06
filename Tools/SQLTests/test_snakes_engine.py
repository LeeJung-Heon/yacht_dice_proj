"""P21b 뱀주사위 서버 판정이 Swift 엔진과 걸음마다 같은 답을 내는지 기준 수열(snakes_vectors.json)로 맞추고, 서버 눈과 맵 고르기를 본다."""
import json, os, subprocess
from collections import Counter
from harness import *

V = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'snakes_vectors.json')))
MAPS = ['gym', 'ice', 'pool', 'workshop', 'moon']


def strip(x):
    """값이 null인 열쇠를 재귀로 지운다(Swift는 nil 열쇠를 빼고, SQL은 null을 둘 수 있다)."""
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if v is not None}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def lit(value):
    return '$j$' + json.dumps(value, separators=(',', ':'), ensure_ascii=False) + '$j$::jsonb'


def value(expr, dice=None):
    pre = f"select set_config('yacht.snakes_dice', $j${json.dumps(dice)}$j$, false) is null;\n" if dice is not None else ''
    out = sql(pre + f"select ({expr})::text;")
    line = out.splitlines()[-1] if out else ''
    return None if line == '' else json.loads(line)


def diff(a, b, path=''):
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b)):
            if a.get(k) != b.get(k):
                return diff(a.get(k), b.get(k), f'{path}.{k}')
    if isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)):
            if x != y:
                return diff(x, y, f'{path}[{i}]')
    return f'{path}: SQL {json.dumps(a, ensure_ascii=False)} / Swift {json.dumps(b, ensure_ascii=False)}'


def test_다섯_맵과_걸음이_엔진과_같다():
    got = value(f"select jsonb_agg(public.snakes_map(m) order by o) from unnest(array{MAPS}::text[]) with ordinality u(m, o)")
    assert strip(got) == V['maps'], diff(strip(got), V['maps'])
    assert value("public.snakes_map('nope')") is None
    walks = value(f"""select jsonb_agg(public.snakes_walk((w ->> 'from')::integer, (w ->> 'steps')::integer) order by o)
                      from jsonb_array_elements({lit(V['walks'])}) with ordinality e(w, o)""")
    assert walks == [w['path'] for w in V['walks']]


def test_판_시작과_굴림·나가기마다_같은_상태와_순위():
    for g in V['games']:
        bots = 'null' if g.get('bots') is None else lit(g['bots'])
        start = value(f"public.snakes_start('{g['map']}', {g['players']}, {g['first']}, {str(g['clockwise']).lower()}, {bots})")
        assert strip(start) == strip(g['initial']), (g['name'], diff(strip(start), strip(g['initial'])))
        ops = []
        prev = g['initial']
        for st in g['steps']:
            ops.append({'prev': prev, 'seat': st['seat'], 'leave': bool(st.get('leave')),
                        'a': (st.get('dice') or {}).get('a'), 'b': (st.get('dice') or {}).get('b')})
            prev = st['state']
        got = value(f"""select jsonb_agg(jsonb_build_object('state', x.s, 'ranks', public.snakes_ranks(x.s),
                            'seat', public.snakes_current_seat(x.s), 'bot', public.snakes_is_bot(x.s, (op ->> 'seat')::integer)) order by o)
                        from jsonb_array_elements({lit(ops)}) with ordinality e(op, o),
                        lateral (select case when (op ->> 'leave')::boolean then public.snakes_leave(op -> 'prev', (op ->> 'seat')::integer)
                                             else public.snakes_apply(op -> 'prev', (op ->> 'a')::integer, (op ->> 'b')::integer) end as s) x""")
        for i, (row, st) in enumerate(zip(got, g['steps'])):
            assert strip(row['state']) == strip(st['state']), (g['name'], i, diff(strip(row['state']), strip(st['state'])))
            assert row['ranks'] == st['ranks'], (g['name'], i, row['ranks'], st['ranks'])
            assert row['seat'] == st['state'].get('turn'), (g['name'], i)
            assert row['bot'] == bool((g.get('bots') or [False] * g['players'])[st['seat']]), (g['name'], i)


def test_끝난_판이나_1에서_6이_아닌_눈은_그대로다():
    g = V['games'][0]
    done, mid = g['steps'][-1]['state'], g['steps'][0]['state']
    assert strip(value(f"public.snakes_apply({lit(done)}, 1, 2)")) == strip(done)
    assert strip(value(f"public.snakes_leave({lit(done)}, 0)")) == strip(done)
    for a, b in ((0, 3), (7, 1), (3, -1)):
        assert strip(value(f"public.snakes_apply({lit(mid)}, {a}, {b})")) == strip(mid), (a, b)
    assert strip(value(f"public.snakes_leave({lit(mid)}, 9)")) == strip(mid)


def test_서버_눈은_고르게_나온다():
    dice = value("select jsonb_agg(public.snakes_dice()) from generate_series(1, 3000)")
    counts = Counter([d['a'] for d in dice] + [d['b'] for d in dice])
    assert sorted(counts) == [1, 2, 3, 4, 5, 6] and all(800 <= c <= 1200 for c in counts.values()), counts
    assert value("public.snakes_dice()", dice=[[3, 5], [2, 2]]) == {'a': 3, 'b': 5}


def harness_db():
    import harness
    return harness.DB


def test_앱_요청에서는_고정_눈을_무시한다():
    sql("do $$ begin if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login; end if; end $$;")
    sql("grant usage on schema extensions to authenticator; grant execute on function public.snakes_dice() to authenticator;")
    cmd = [os.environ['PG_BIN'] + '/psql', '-XAtq', '-h', os.environ['PG_SOCK'], '-p', os.environ['PG_PORT'],
           '-U', 'authenticator', '-d', harness_db(), '-v', 'ON_ERROR_STOP=1']
    q = f"select set_config('yacht.snakes_dice', $j${json.dumps([[1, 1]] * 20)}$j$, false) is null;\n" + \
        "select bool_or(public.snakes_dice() <> '{\"a\":1,\"b\":1}'::jsonb)::text from generate_series(1, 20);"
    r = subprocess.run(cmd, input=q.encode(), capture_output=True)
    assert r.returncode == 0, r.stderr.decode()
    assert r.stdout.decode().strip().splitlines()[-1] == 'true'


def test_무작위_맵은_다섯_가운데_하나다():
    picked = value("select jsonb_agg(public.snakes_pick_map('random')) from generate_series(1, 500)")
    assert set(picked) == set(MAPS)
    assert [value(f"to_jsonb(public.snakes_pick_map('{m}'))") for m in MAPS] == MAPS
    r = sql("select public.snakes_pick_map('nope');", ok=False)
    assert r.returncode != 0 and 'invalid map' in r.stderr


def test_판정_함수는_앱이_부를_수_없다():
    uid = new_user()
    assert err(uid, "select public.snakes_dice();").startswith('ERROR:  permission denied')
    assert err(uid, "select public.snakes_apply('{}'::jsonb, 1, 2);").startswith('ERROR:  permission denied')
    assert err(uid, "select public.snakes_pick_map('random');").startswith('ERROR:  permission denied')


run_tests(globals())
