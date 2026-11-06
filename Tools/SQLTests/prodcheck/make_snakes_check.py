"""뱀주사위 온라인 운영 확인 SQL(snakes_online.sql)을 기준 수열(../snakes_vectors.json)의 첫 2좌석 판으로 만든다.
사용: python3 Tools/SQLTests/prodcheck/make_snakes_check.py"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
V = json.load(open(os.path.join(HERE, '..', 'snakes_vectors.json')))
def first_leave(game):
    return next((i for i, s in enumerate(game['steps']) if s.get('leave')), len(game['steps']))


# 첫 나가기 전에 굴림이 여섯 번 이상 있는 첫 2좌석 판(컴퓨터 없음)이다.
g = next(x for x in V['games'] if x['players'] == 2 and not x.get('bots') and first_leave(x) >= 6)
cut = 6
steps = [{'seat': s['seat'], 'a': s['dice']['a'], 'b': s['dice']['b'], 'positions': s['state']['positions']} for s in g['steps'][:cut]]
leaver = g['steps'][cut - 1]['state']['turn'] if cut else g['initial']['turn']
assert leaver is not None
stake = 50_000

SQL = f"""-- 뱀주사위 온라인(20261113·20261114) 운영 확인. make_snakes_check.py가 기준 수열 {g['name']}으로 만든 파일이다(손으로 고치지 않는다).
-- 계정 셋(새 앱 둘, 빌드 28 하나)을 만들어 판돈 {stake:,}원 2좌석 뱀주사위 방({g['map']})을 열고, 기준 판의 눈으로 서버 함수를 {cut}번 굴려 칸이 기준과 같은지 본 뒤
-- 차례인 사람이 나가 경기를 끝내고, 정산(사람끼리 합 0, 묶음 0)·예전 앱 막기·기록 표 막기·직접 쓰기 막기를 확인하며, 맨 끝 예외로 모든 쓰기를 되돌린다.
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/snakes_online.sql 2>&1 | grep -o "RESULT[^\\"]*"
-- 기대: RESULT 1:0/0/rules version mismatch 2:match/{stake}/{stake},{stake} 3:1/{g['first']}/true 4:{cut}/{cut} 5:finished/settled/0/0,0 6:42501 7:server owned match
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  out text := ''; rid uuid; mid uuid; j jsonb; step jsonb; who uuid; n integer := 0; same integer := 0; before bigint; seven text;
  steps jsonb := $v${json.dumps(steps, separators=(',', ':'))}$v$;
  versions jsonb := '{{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1,"snakes":1}}';
  old_versions jsonb := '{{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1}}';
begin
  insert into auth.users(id, aud, role, is_anonymous)
  values (a, 'authenticated', 'authenticated', false), (b, 'authenticated', 'authenticated', false), (c, 'authenticated', 'authenticated', false);
  insert into auth.identities(user_id, provider, provider_id, identity_data)
  values (a, 'apple', 'nchk-' || a, jsonb_build_object('sub', 'nchk-' || a)), (b, 'apple', 'nchk-' || b, jsonb_build_object('sub', 'nchk-' || b)),
         (c, 'apple', 'nchk-' || c, jsonb_build_object('sub', 'nchk-' || c));
  foreach who in array array[a, b, c] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.ensure_account();
    perform public.set_nickname('뱀확' || substr(md5(who::text), 1, 6));
    reset role;
  end loop;
  update public.wallets set balance = 300000 where uid in (a, b);
  before := 600000;
  -- 1. 방장(a)이 뱀주사위 방을 만들고 빌드 28(c)을 초대한다. c의 초대 목록(예전 꼴)에는 뱀주사위가 없고, c는 뱀주사위 방에 앉지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  rid := public.create_room('snakes', '뱀주사위 확인', {stake}, 2::smallint, null, versions, '{g['map']}');
  perform public.invite_to_room(rid, c);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  out := out || ' 1:' || jsonb_array_length(public.my_invites()) || '/' || jsonb_array_length(public.my_invites(p_matgo => true, p_seotda => true));
  begin perform public.join_room(rid, null, true, old_versions); out := out || '/FAIL'; exception when others then out := out || '/' || sqlerrm; end;
  reset role;
  -- 2. 손님(b)이 앉아 준비하고 방장이 시작하면 두 사람 모두 판돈 그대로를 묶는다.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.join_room(rid, null, true, versions);
  perform public.room_heartbeat(rid);
  perform public.set_ready(rid, true);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  j := public.start_room(rid, '{{"rulesVersion":1}}'::jsonb);
  mid := (j -> 'match' ->> 'id')::uuid;
  reset role;
  out := out || ' 2:' || (j ->> 'kind') || '/' || (j -> 'match' ->> 'stake')
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 3. 가위바위보(a 바위, b 가위)로 a가 고르면 서버가 판을 연다(기준 판의 선은 좌석 {g['first']}).
  foreach who in array array[a, b] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.match_presence(mid, true);
    perform public.rps_throw(mid, case when who = a then 0 else 2 end::smallint);
    reset role;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.rps_choose(mid, {'true' if g['first'] == 0 else 'false'});
  reset role;
  out := out || ' 3:' || (select event_count || '/' || turn_seat || '/' || (log ? 'snakes') from public.matches where id = mid);
  -- 4. 기준 판의 눈으로 {cut}번 굴린다. 굴림마다 판의 칸이 기준과 같은지 본다.
  for step in select value from jsonb_array_elements(steps) loop
    who := case when (step ->> 'seat')::integer = 0 then a else b end;
    perform set_config('yacht.snakes_dice', jsonb_build_array(jsonb_build_array((step ->> 'a')::integer, (step ->> 'b')::integer))::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.snakes_roll(mid, (select event_count from public.matches where id = mid));
    reset role;
    n := n + 1;
    if (select log -> 'snakes' -> 'positions' from public.matches where id = mid) = step -> 'positions' then same := same + 1; end if;
  end loop;
  out := out || ' 4:' || n || '/' || same;
  -- 7. 판이 도는 동안 앱은 뱀주사위 판 행(차례·로그)을 직접 쓰지 못한다(끝난 판은 다른 막기가 먼저 막으므로 끝나기 전에 본다).
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  begin update public.matches set turn_seat = 1 - turn_seat where id = mid; seven := 'FAIL'; exception when others then seven := sqlerrm; end;
  reset role;
  -- 5. 차례인 사람(좌석 {leaver})이 나가면 2좌석 판이 끝나고, 사람끼리 오간 돈의 합은 0이며 묶음이 모두 풀린다.
  perform set_config('request.jwt.claims', json_build_object('sub', {'a' if leaver == 0 else 'b'}, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.leave_match(mid);
  reset role;
  out := out || ' 5:' || (select status from public.matches where id = mid) || '/' || (select state from public.match_settlements where match_id = mid)
             || '/' || ((select balance + held from public.wallets where uid = a) + (select balance + held from public.wallets where uid = b) - before)
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 6. 쓰기 기록 표는 앱 역할이 읽지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  begin perform 1 from public.snakes_writes limit 1; out := out || ' 6:FAIL'; exception when others then out := out || ' 6:' || sqlstate; end;
  out := out || ' 7:' || seven;
  reset role;
  raise exception 'RESULT%', out;
end $$;
"""
open(os.path.join(HERE, 'snakes_online.sql'), 'w').write(SQL)
print('snakes_online.sql을 썼다. 기대 RESULT:', SQL.split('-- 기대: ')[1].split('\n')[0])
