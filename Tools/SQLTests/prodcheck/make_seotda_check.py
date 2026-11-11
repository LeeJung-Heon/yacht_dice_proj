"""섯다 온라인 운영 확인 SQL(seotda_online.sql)을 기준 수열(../seotda_vectors.json)의 seed-3 판(사람 둘 2좌석)으로 만든다.
사용: python3 Tools/SQLTests/prodcheck/make_seotda_check.py"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
V = json.load(open(os.path.join(HERE, '..', 'seotda_vectors.json')))
g = next(x for x in V['games'] if x['name'] == 'seed-3')
assert g['players'] == 2 and not any(g['house'])
cut = next(i for i, s in enumerate(g['steps']) if s.get('leave') or s.get('timeout'))
steps = [{'seat': s['seat'], 'move': s['move'], 'decks': s.get('decks')} for s in g['steps'][:cut]]
leaver = g['steps'][cut - 1]['state']['turn'] if cut else g['initial']['turn']
assert leaver is not None
chips = g['chips']
stake = g['ante']

SQL = f"""-- 섯다 온라인(20261110·20261111, 기준은 20261117) 운영 확인. make_seotda_check.py가 기준 수열 seed-3으로 만든 파일이다(손으로 고치지 않는다).
-- 계정 셋(새 앱 둘, 빌드 26 하나)을 만들어 판돈 {stake:,}원 2좌석 섯다 방을 열고, 정해 둔 더미로 기준 판을 서버 함수로 {cut}수 둔 뒤
-- 차례인 사람이 나가 경기를 끝내고, 숨김·정산(사람끼리 합 0, 묶음 0)·예전 앱 막기·직접 쓰기 막기를 확인하며, 맨 끝 예외로 모든 쓰기를 되돌린다.
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/seotda_online.sql 2>&1 | grep -o "RESULT[^\\"]*"
-- 기대: RESULT 1:0/0/rules version mismatch 2:{stake * 50},{stake * 50}>match/{stake}/{chips[0]},{chips[1]} 3:1/{g['initial']['turn']}/true 4:{cut}/0 5:finished/settled/0/0,0 6:42501 7:server owned match
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  out text := ''; rid uuid; mid uuid; j jsonb; s jsonb; step jsonb; who uuid; leaked integer := 0; mrow text; shown jsonb := '[]';
  prev_shown jsonb := '[]'; n integer := 0; before bigint; seven text;
  steps jsonb := $v${json.dumps(steps, separators=(',', ':'))}$v$;
  deck text := $v${json.dumps([g['deck']], separators=(',', ':'))}$v$;
  versions jsonb := '{{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1,"seotda":1}}';
  old_versions jsonb := '{{"yacht":2,"omok":3,"cuppong":2,"alkkagi":2,"archery":2,"matgo":1}}';
begin
  insert into auth.users(id, aud, role, is_anonymous)
  values (a, 'authenticated', 'authenticated', false), (b, 'authenticated', 'authenticated', false), (c, 'authenticated', 'authenticated', false);
  insert into auth.identities(user_id, provider, provider_id, identity_data)
  values (a, 'apple', 'schk-' || a, jsonb_build_object('sub', 'schk-' || a)), (b, 'apple', 'schk-' || b, jsonb_build_object('sub', 'schk-' || b)),
         (c, 'apple', 'schk-' || c, jsonb_build_object('sub', 'schk-' || c));
  foreach who in array array[a, b, c] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.ensure_account();
    perform public.set_nickname('섯확' || substr(md5(who::text), 1, 6));
    reset role;
  end loop;
  -- 앉고 시작하려면 판돈 × 50이 있어야 한다(20261117). 시작한 뒤 묶음과 지갑을 기준 판의 판 칩으로 줄인다.
  update public.wallets set balance = {max(chips[0], stake * 50)} where uid = a;
  update public.wallets set balance = {max(chips[1], stake * 50)} where uid = b;
  before := {chips[0] + chips[1]};
  -- 1. 방장(a)이 섯다 방을 만들고 빌드 26(c)을 초대한다. c의 초대 목록(인자 없음·p_matgo)에는 섯다가 없고, c는 섯다 방에 앉지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  rid := public.create_room('seotda', '섯다 확인', {stake}, 2::smallint, null, versions);
  perform public.invite_to_room(rid, c);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  out := out || ' 1:' || jsonb_array_length(public.my_invites()) || '/' || jsonb_array_length(public.my_invites(p_matgo => true));
  begin perform public.join_room(rid, null, true, old_versions); out := out || '/FAIL'; exception when others then out := out || '/' || sqlerrm; end;
  reset role;
  -- 2. 손님(b)이 앉아 준비하고 방장이 시작하면 두 사람 모두 판돈 × 50을 묶는다. 기준 판을 그대로 두려고 패를 나누기 전에
  --    묶음·판 칩·지갑을 기준 판의 판 칩({chips[0]:,}원·{chips[1]:,}원)으로 줄인다.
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
  out := out || ' 2:' || (select string_agg(amount::text, ',' order by seat) from public.stake_holds where match_id = mid) || '>';
  update public.stake_holds set amount = case when uid = a then {chips[0]} else {chips[1]} end where match_id = mid;
  update public.seotda_seats set held = case when uid = a then {chips[0]} else {chips[1]} end where match_id = mid;
  update public.wallets set balance = 0, held = case when uid = a then {chips[0]} else {chips[1]} end where uid in (a, b);
  out := out || (j ->> 'kind') || '/' || (j -> 'match' ->> 'stake')
             || '/' || (select held from public.wallets where uid = a) || ',' || (select held from public.wallets where uid = b);
  -- 3. 가위바위보(a 바위, b 가위)로 a가 고르면 서버가 정해 둔 더미로 나눈다(기준 판의 선은 좌석 {g['dealer']}).
  foreach who in array array[a, b] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.match_presence(mid, true);
    perform public.rps_throw(mid, case when who = a then 0 else 2 end::smallint);
    reset role;
  end loop;
  perform set_config('yacht.seotda_decks', deck, true);
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  perform public.rps_choose(mid, {'true' if g['dealer'] == 0 else 'false'});
  reset role;
  out := out || ' 3:' || (select event_count || '/' || turn_seat || '/' || (log ? 'seotda') from public.matches where id = mid);
  -- 4. 기준 판을 {cut}수 둔다. 수마다 그 시점의 패·더미가 이번과 직전 공개(showdown) 밖에서 판 행에 없는지 본다.
  for step in select value from jsonb_array_elements(steps) loop
    who := case when (step ->> 'seat')::integer = 0 then a else b end;
    if step -> 'decks' is not null and jsonb_typeof(step -> 'decks') = 'array' then
      perform set_config('yacht.seotda_decks', (step -> 'decks')::text, true);
    end if;
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'is_anonymous', false)::text, true);
    set local role authenticated;
    perform public.seotda_move(mid, (select event_count from public.matches where id = mid), step ->> 'move');
    reset role;
    n := n + 1;
    select state into s from public.seotda_secrets where match_id = mid;
    select row_to_json(m)::text into mrow from public.matches m where id = mid;
    prev_shown := shown;
    select coalesce(jsonb_agg(c2), '[]') into shown from public.matches m, jsonb_array_elements(m.log -> 'seotda' -> 'events') e,
           jsonb_each(e -> 'hands') h, jsonb_array_elements_text(h.value) c2 where m.id = mid and e ->> 'type' = 'showdown';
    leaked := leaked + (select count(*) from (select jsonb_array_elements_text(s -> 'deck') h
                                              union all select jsonb_array_elements_text(x) from jsonb_array_elements(s -> 'hands') x) t
                         where mrow like '%"' || t.h || '"%' and not (shown ? t.h) and not (prev_shown ? t.h));
  end loop;
  out := out || ' 4:' || n || '/' || leaked;
  -- 7. 판이 도는 동안 앱은 섯다 판 행(차례·수)을 직접 쓰지 못한다(끝난 판은 다른 막기가 먼저 막으므로 끝나기 전에 본다).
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
  -- 6. 비밀 표는 앱 역할이 읽지 못한다. 7. 앱은 섯다 판 행을 직접 쓰지 못한다.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated', 'is_anonymous', false)::text, true);
  set local role authenticated;
  begin perform 1 from public.seotda_secrets limit 1; out := out || ' 6:FAIL'; exception when others then out := out || ' 6:' || sqlstate; end;
  out := out || ' 7:' || seven;
  reset role;
  raise exception 'RESULT%', out;
end $$;
"""
open(os.path.join(HERE, 'seotda_online.sql'), 'w').write(SQL)
print('seotda_online.sql을 썼다. 기대 RESULT:', SQL.split('-- 기대: ')[1].split('\n')[0])
