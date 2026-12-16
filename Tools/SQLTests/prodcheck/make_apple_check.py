"""사과 게임 온라인 운영 확인 SQL(apple_online.sql)을 기준 벡터(../apple_vectors.json)의 첫 9×14 판으로 만든다.
사용: python3 Tools/SQLTests/prodcheck/make_apple_check.py"""

import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "..", "apple_vectors.json")) as f:
    V = json.load(f)
board = next(b for b in V["boards"] if (b["columns"], b["rows"]) == (9, 14))
cut = 5
applied = [s for s in board["steps"] if s["applied"]][:cut]
steps = [
    {"rect": [s["minColumn"], s["minRow"], s["maxColumn"], s["maxRow"]], "cells": s["cells"]} for s in applied
]
score = sum(s["removed"] for s in applied)
stake = 50_000
first = ", ".join(map(str, steps[0]["rect"]))


def compact(x):
    return json.dumps(x, separators=(",", ":"))


SQL = f"""-- 사과 게임 온라인(20261123·20261124) 운영 확인. make_apple_check.py가 기준 벡터 {board["name"]}으로 만든 파일이다(손으로 고치지 않는다).
-- 계정 셋(새 앱 둘, 빌드 35 하나)을 만들어 판돈 {stake:,}원 2좌석 사과 방을 열고, 서버 판을 기준 판으로 고정해 서버 함수로 {cut}번 지워
-- 판과 점수가 기준과 같은지 본 뒤 손님이 나가 경기를 끝내고, 정산(사람끼리 합 0, 묶인 돈 0)·예전 앱 막기·판 표 막기·직접 쓰기 막기를 확인하며,
-- 맨 끝 예외로 모든 쓰기를 되돌린다.
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/apple_online.sql 2>&1 | grep -o "RESULT[^\\"]*"
-- 기대: RESULT 1:0/1/rules version mismatch 2:match/{stake}/{stake},{stake} 3:true/true/2 4:{cut}/{cut}/{score} 5:false/{cut} 6:finished/away/settled/0/0,0 7:42501 8:server owned match
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  out text := ''; rid uuid; mid uuid; j jsonb; step jsonb; who uuid; n integer := 0; same integer := 0; before bigint; eight text;
  fixed jsonb := $v${compact(board["cells"])}$v$;
  steps jsonb := $v${compact(steps)}$v$;
  versions jsonb := '{{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1,"apple":1}}';
  old_versions jsonb := '{{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1}}';
begin
  insert into auth.users(id, aud, role, is_anonymous)
  values (a, 'authenticated', 'authenticated', false), (b, 'authenticated', 'authenticated', false), (c, 'authenticated', 'authenticated', false);
  insert into auth.identities(user_id, provider, provider_id, identity_data)
  values (a, 'apple', 'achk-' || a, jsonb_build_object('sub', 'achk-' || a)), (b, 'apple', 'achk-' || b, jsonb_build_object('sub', 'achk-' || b)),
         (c, 'apple', 'achk-' || c, jsonb_build_object('sub', 'achk-' || c));
  foreach who in array array[a, b, c] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.ensure_account();
    perform public.set_nickname('사과확' || substr(md5(who::text), 1, 6));
    reset role;
  end loop;
  update public.wallets set balance = 300000 where uid in (a, b);
  before := 600000;
  -- 1. 방장(a)이 사과 방을 만들고 빌드 35(c)를 초대한다. c의 초대 목록(예전 꼴)에는 사과가 없고 p_apple을 보내야 보이며, c는 사과 방에 앉지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  rid := public.create_room('apple', '사과 확인', {stake}, 2::smallint, null, versions);
  perform public.invite_to_room(rid, c);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  out := out || ' 1:' || jsonb_array_length(public.my_invites(p_matgo => true, p_seotda => true, p_snakes => true))
             || '/' || jsonb_array_length(public.my_invites(p_matgo => true, p_seotda => true, p_snakes => true, p_apple => true));
  begin perform public.join_room(rid, null, true, old_versions); out := out || '/FAIL'; exception when others then out := out || '/' || sqlerrm; end;
  reset role;
  -- 2. 손님(b)이 앉아 준비하고 방장이 시작하면 두 사람 모두 판돈 그대로를 묶는다. 서버 판은 기준 판으로 고정한다.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.join_room(rid, null, true, versions);
  perform public.room_heartbeat(rid);
  perform public.set_ready(rid, true);
  reset role;
  perform set_config('yacht.apple_cells', fixed::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  j := public.start_room(rid, '{{"rulesVersion":1}}'::jsonb);
  mid := (j -> 'match' ->> 'id')::uuid;
  reset role;
  out := out || ' 2:' || (j ->> 'kind') || '/' || (j -> 'match' ->> 'stake')
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 3. 판 행은 가위바위보 없이 사과 기록만 갖고, 시계의 마감은 끝 시각이며, 두 좌석의 서버 판이 기준 판이다.
  out := out || ' 3:' || (select (log ? 'apple' and opening is null)::text || '/' || (clock ->> 'deadline' = log -> 'apple' ->> 'endsAt')::text
                            from public.matches where id = mid)
             || '/' || (select count(*) from public.apple_boards x where x.match_id = mid and x.cells = fixed);
  -- 4. 한 트랜잭션 안에서는 now()가 그대로이므로 시작 시각을 1초 전으로 옮긴 뒤(서버 쓰기), 방장이 기준 판의 사각형으로 {cut}번 지운다.
  -- 지울 때마다 받아들였는지와 방장 판이 기준과 같은지, 끝에 방장 점수를 본다.
  perform set_config('yacht.clock', 'on', true);
  update public.matches set log = jsonb_set(log, '{{apple,startsAt}}', to_jsonb(now() - interval '1 second')) where id = mid;
  perform set_config('yacht.clock', 'off', true);
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  for step in select value from jsonb_array_elements(steps) loop
    j := public.apple_clear(mid, (step -> 'rect' ->> 0)::integer, (step -> 'rect' ->> 1)::integer,
                            (step -> 'rect' ->> 2)::integer, (step -> 'rect' ->> 3)::integer);
    if (j ->> 'applied')::boolean then n := n + 1; end if;
    if j -> 'board' -> 'cells' = step -> 'cells' then same := same + 1; end if;
  end loop;
  out := out || ' 4:' || n || '/' || same || '/' || (j -> 'scores' ->> 0);
  -- 5. 이미 지운 사각형을 다시 보내면 거절하고 판 행을 쓰지 않는다.
  out := out || ' 5:' || (public.apple_clear(mid, {first}) ->> 'applied')
             || '/' || (select event_count from public.matches where id = mid);
  -- 8. 판이 도는 동안 앱은 사과 판 행(점수)을 직접 쓰지 못한다(끝난 판은 다른 막기가 먼저 막으므로 끝나기 전에 본다).
  begin update public.matches set totals = '{{999,0}}' where id = mid; eight := 'FAIL'; exception when others then eight := sqlerrm; end;
  reset role;
  -- 6. 손님이 나가면 2좌석 판이 away로 끝나 방장이 이기고, 사람끼리 오간 돈의 합은 0이며 묶인 돈이 모두 풀린다.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.leave_match(mid);
  reset role;
  out := out || ' 6:' || (select status || '/' || end_reason from public.matches where id = mid)
             || '/' || (select state from public.match_settlements where match_id = mid)
             || '/' || ((select balance + held from public.wallets where uid = a) + (select balance + held from public.wallets where uid = b) - before)
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 7. 서버 판 표는 앱 역할이 읽지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  begin perform 1 from public.apple_boards limit 1; out := out || ' 7:FAIL'; exception when others then out := out || ' 7:' || sqlstate; end;
  out := out || ' 8:' || eight;
  reset role;
  raise exception 'RESULT%', out;
end $$;
"""
with open(os.path.join(HERE, "apple_online.sql"), "w") as f:
    f.write(SQL)
print("apple_online.sql을 썼다. 기대 RESULT:", SQL.split("-- 기대: ")[1].split("\n")[0])
