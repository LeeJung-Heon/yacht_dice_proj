-- 맞고 온라인(20261106·20261107) 운영 확인. make_matgo_check.py가 기준 수열 seed-2로 만든 파일이다(손으로 고치지 않는다).
-- 계정 셋(새 앱 둘, 예전 앱 하나)을 만들어 점당 1,000원 맞고 방을 열고, 정해 둔 더미로 기준 판을 서버 함수로 끝까지 둔 뒤
-- 정산·숨김·예전 앱 막기·직접 쓰기 막기를 확인하고, 맨 끝 예외로 모든 쓰기를 되돌린다. 결과는 RESULT 한 줄이다.
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/matgo_online.sql 2>&1 | grep -o "RESULT[^\"]*"
-- 기대: RESULT 1:0/1/rules version mismatch 2:match/1000/100000,100000 3:1/0/true 4:finished/0/0 5:settled/14000/-14000/0,0 6:42501 7:server owned match
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  out text := ''; rid uuid; mid uuid; j jsonb; s jsonb; step jsonb; who uuid; leaked integer := 0; mrow text;
  steps jsonb := $v$[{"seat":0,"move":{"card":"03-gwang","shake":false,"type":"play"}},{"seat":1,"move":{"card":"05-yeol","shake":false,"type":"play"}},{"seat":0,"move":{"card":"05-chodan","shake":false,"type":"play"}},{"seat":1,"move":{"card":"08-yeol","shake":false,"type":"play"}},{"seat":0,"move":{"card":"04-chodan","shake":false,"type":"play"}},{"seat":1,"move":{"card":"05-pi-2","shake":false,"type":"play"}},{"seat":0,"move":{"card":"08-gwang","shake":false,"type":"play"}},{"seat":1,"move":{"card":"10-pi-1","shake":false,"type":"play"}},{"seat":0,"move":{"card":"02-yeol","shake":false,"type":"play"}},{"seat":1,"move":{"card":"09-pi-1","shake":false,"type":"play"}},{"seat":0,"move":{"card":"10-cheongdan","shake":false,"type":"play"}},{"seat":0,"move":{"type":"stop"}}]$v$;
  deck text := $v$[["06-cheongdan","05-chodan","10-cheongdan","04-chodan","09-cheongdan","05-pi-1","02-yeol","09-yeol","03-gwang","08-gwang","03-hongdan","11-pi-2","05-pi-2","11-ssangpi","08-pi-2","09-pi-1","08-yeol","05-yeol","10-pi-1","12-ssangpi","07-chodan","09-pi-2","11-gwang","10-pi-2","06-pi-1","03-pi-2","02-pi-1","02-pi-2","12-yeol","04-pi-1","07-pi-2","02-hongdan","01-gwang","07-yeol","01-pi-2","01-hongdan","10-yeol","01-pi-1","06-yeol","03-pi-1","12-gwang","12-tti","11-pi-1","06-pi-2","04-yeol","08-pi-1","07-pi-1","04-pi-2"]]$v$;
  versions jsonb := '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1}';
  old_versions jsonb := '{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2}';
begin
  insert into auth.users(id, aud, role, is_anonymous)
  values (a, 'authenticated', 'authenticated', false), (b, 'authenticated', 'authenticated', false), (c, 'authenticated', 'authenticated', false);
  insert into auth.identities(user_id, provider, provider_id, identity_data)
  values (a, 'apple', 'mchk-' || a, jsonb_build_object('sub', 'mchk-' || a)), (b, 'apple', 'mchk-' || b, jsonb_build_object('sub', 'mchk-' || b)),
         (c, 'apple', 'mchk-' || c, jsonb_build_object('sub', 'mchk-' || c));
  foreach who in array array[a, b, c] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.ensure_account();
    perform public.set_nickname('맞확' || substr(md5(who::text), 1, 6));
    reset role;
  end loop;
  -- 1. 방장(a)이 맞고 방을 만들고 예전 앱(c)을 초대한다. c의 인자 없는 초대 목록에는 맞고가 없고, c는 맞고 방에 앉지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  rid := public.create_room('matgo', '맞고 확인', 1000, 2::smallint, null, versions);
  perform public.invite_to_room(rid, c);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  out := out || ' 1:' || jsonb_array_length(public.my_invites()) || '/' || jsonb_array_length(public.my_invites(true));
  begin perform public.join_room(rid, null, true, old_versions); out := out || '/FAIL'; exception when others then out := out || '/' || sqlerrm; end;
  reset role;
  -- 2. 손님(b)이 앉아 준비하고 방장이 시작하면 두 사람 모두 점당 × 100을 묶는다.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.join_room(rid, null, true, versions);
  perform public.room_heartbeat(rid);
  perform public.set_ready(rid, true);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  j := public.start_room(rid, '{"rulesVersion":1,"moves":[]}'::jsonb);
  mid := (j -> 'match' ->> 'id')::uuid;
  reset role;
  out := out || ' 2:' || (j ->> 'kind') || '/' || (j -> 'match' ->> 'stake')
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 3. 가위바위보(a 바위, b 가위)로 a가 선을 고르면 서버가 정해 둔 더미로 나눈다.
  foreach who in array array[a, b] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.match_presence(mid, true);
    perform public.rps_throw(mid, case when who = a then 0 else 2 end::smallint);
    reset role;
  end loop;
  perform set_config('yacht.matgo_decks', deck, true);
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.rps_choose(mid, true);
  reset role;
  out := out || ' 3:' || (select event_count || '/' || turn_seat || '/' || (log ? 'matgo') from public.matches where id = mid);
  -- 4. 기준 판을 끝까지 둔다. 수마다 그 시점의 두 손패·더미 패가 판 행에 없는지 본다(흔들어 보인 패는 공개).
  for step in select value from jsonb_array_elements(steps) loop
    who := case when (step ->> 'seat')::integer = 0 then a else b end;
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.matgo_move(mid, (select event_count from public.matches where id = mid), step -> 'move');
    reset role;
    select state into s from public.matgo_secrets where match_id = mid;
    select row_to_json(m)::text into mrow from public.matches m where id = mid;
    leaked := leaked + (select count(*) from jsonb_array_elements_text((s -> 'hands' -> 0) || (s -> 'hands' -> 1) || (s -> 'deck')) h
                         where mrow like '%"' || h || '"%' and not ((s -> 'shown' -> 0) || (s -> 'shown' -> 1)) ? h);
  end loop;
  out := out || ' 4:' || (select status || '/' || winner_seat from public.matches where id = mid) || '/' || leaked;
  -- 5. 서버가 곧바로 정산한다(진 사람이 점수 × 점당을 낸다).
  out := out || ' 5:' || (select state from public.match_settlements where match_id = mid)
             || '/' || (select balance - 1000000 from public.wallets where uid = a) || '/' || (select balance - 1000000 from public.wallets where uid = b)
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 6. 비밀 표는 앱 역할이 읽지 못한다. 7. 앱은 맞고 판 행을 직접 쓰지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  begin perform 1 from public.matgo_secrets limit 1; out := out || ' 6:FAIL'; exception when others then out := out || ' 6:' || sqlstate; end;
  begin update public.matches set turn_seat = 1 where id = mid; out := out || ' 7:FAIL'; exception when others then out := out || ' 7:' || sqlerrm; end;
  reset role;
  raise exception 'RESULT%', out;
end $$;
