"""사과 게임 서버 판정(apple_apply)이 Swift 엔진과 걸음마다 같은 결과를 내는지 기준 벡터(apple_vectors.json)로 확인하고,
서버가 만드는 판(apple_cells)의 크기·값·분포와 테스트용 고정 판을 본다."""

import json
import os
import subprocess
from collections import Counter

from harness import err, new_user, run_tests, sql

with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "apple_vectors.json")) as f:
    V = json.load(f)


def lit(value):
    return "$j$" + json.dumps(value, separators=(",", ":")) + "$j$::jsonb"


def value(expr, pre=""):
    out = sql(pre + f"select ({expr})::text;")
    line = out.splitlines()[-1] if out else ""
    return None if line == "" else json.loads(line)


def test_기준_벡터의_걸음마다_칸·지운_수·거절이_같다():
    steps = 0
    for b in V["boards"]:
        ops, prev = [], b["cells"]
        for st in b["steps"]:
            ops.append({"prev": prev, "r": [st["minColumn"], st["minRow"], st["maxColumn"], st["maxRow"]]})
            prev = st["cells"]
        got = value(f"""select jsonb_agg(coalesce(public.apple_apply(op -> 'prev', {b["columns"]}, {b["rows"]},
                            (op -> 'r' ->> 0)::integer, (op -> 'r' ->> 1)::integer, (op -> 'r' ->> 2)::integer, (op -> 'r' ->> 3)::integer),
                            'null'::jsonb) order by o)
                        from jsonb_array_elements({lit(ops)}) with ordinality e(op, o)""")
        assert len(got) == len(b["steps"]), b["name"]
        score = 0
        for i, (r, st) in enumerate(zip(got, b["steps"], strict=True)):
            if st["applied"]:
                assert r is not None, (b["name"], i)
                assert r["cells"] == st["cells"] and r["removed"] == st["removed"], (b["name"], i)
                score += r["removed"]
            else:
                assert r is None, (b["name"], i, r)
            assert score == st["score"], (b["name"], i)
            steps += 1
    assert steps >= 200, steps


def test_빈_인자와_크기가_맞지_않는_판은_거절한다():
    b = V["boards"][0]
    first = next(st for st in b["steps"] if st["applied"])
    r = [first["minColumn"], first["minRow"], first["maxColumn"], first["maxRow"]]
    cells = lit(b["cells"])
    assert value(f"public.apple_apply({cells}, 9, 14, {r[0]}, {r[1]}, {r[2]}, {r[3]})") is not None
    for i in range(4):
        args = [str(x) for x in r]
        args[i] = "null"
        assert value(f"public.apple_apply({cells}, 9, 14, {', '.join(args)})") is None, i
    assert value(f"public.apple_apply(null, 9, 14, {r[0]}, {r[1]}, {r[2]}, {r[3]})") is None
    assert value(f"public.apple_apply({cells}, null, 14, {r[0]}, {r[1]}, {r[2]}, {r[3]})") is None
    assert value(f"public.apple_apply({cells}, 9, 13, {r[0]}, {r[1]}, {r[2]}, {r[3]})") is None
    assert value(f"public.apple_apply('{{}}'::jsonb, 9, 14, {r[0]}, {r[1]}, {r[2]}, {r[3]})") is None


def test_서버_판은_크기만큼_1에서_9가_고르게_나온다():
    boards = value("select jsonb_agg(public.apple_cells(9, 14)) from generate_series(1, 40)")
    assert all(len(cells) == 126 for cells in boards)
    counts = Counter(v for cells in boards for v in cells)
    assert sorted(counts) == list(range(1, 10)) and all(440 <= c <= 680 for c in counts.values()), counts
    assert len({tuple(cells) for cells in boards}) == 40
    assert len(value("public.apple_cells(3, 2)")) == 6
    assert len(value("public.apple_cells(40, 30)")) == 1200


def test_테스트_세션은_고정_판을_쓴다():
    fixed = V["boards"][0]["cells"]
    pre = f"select set_config('yacht.apple_cells', {lit(fixed)}::text, false) is null;\n"
    assert value("public.apple_cells(9, 14)", pre) == fixed
    # 크기가 다르면 고정 판을 쓰지 않는다.
    assert len(value("public.apple_cells(3, 2)", pre)) == 6


def test_앱_요청에서는_고정_판을_무시한다():
    sql(
        "do $$ begin if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login; end if; end $$;"
    )
    sql(
        "grant usage on schema extensions to authenticator; grant execute on function public.apple_cells(integer, integer) to authenticator;"
    )
    cmd = [
        os.environ["PG_BIN"] + "/psql",
        "-XAtq",
        "-h",
        os.environ["PG_SOCK"],
        "-p",
        os.environ["PG_PORT"],
        "-U",
        "authenticator",
        "-d",
        harness_db(),
        "-v",
        "ON_ERROR_STOP=1",
    ]
    q = (
        f"select set_config('yacht.apple_cells', '{json.dumps([1] * 126)}', false) is null;\n"
        + "select bool_or(public.apple_cells(9, 14) <> $j$"
        + json.dumps([1] * 126)
        + "$j$::jsonb)::text from generate_series(1, 5);"
    )
    r = subprocess.run(cmd, input=q.encode(), capture_output=True)
    assert r.returncode == 0, r.stderr.decode()
    assert r.stdout.decode().strip().splitlines()[-1] == "true"


def harness_db():
    import harness

    return harness.DB


def test_판정_함수는_앱이_부를_수_없다():
    uid = new_user()
    assert err(uid, "select public.apple_cells(9, 14);").startswith("ERROR:  permission denied")
    assert err(uid, "select public.apple_apply('[]'::jsonb, 0, 0, 0, 0, 0, 0);").startswith(
        "ERROR:  permission denied"
    )


run_tests(globals())
