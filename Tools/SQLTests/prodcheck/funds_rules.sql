-- 돈 규칙(20261117_funds_rules.sql) 운영 확인. 읽기만 한다: 카탈로그의 권한·RLS·함수 본문과 stake_minimum 값만 보고 아무것도 쓰지 않는다.
-- 결과는 다른 운영 확인과 같이 맨 끝 예외의 RESULT 한 줄이다(쓴 것이 없어 되돌릴 것도 없다).
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/funds_rules.sql 2>&1 | grep -o "RESULT[^\"]*"
-- 기대: RESULT 1:take_room_notice=-A,match_balances=-A,create_room=-A,set_room_stake=-A,room_enforce_funds=--,stake_minimum=--,room_take_seat=--,room_reopen=--,rooms_sweep=--,matgo_settle=--,seotda_leave=-- 2:rls=true/policies=0/grants=0 3:matgo=100000,500000,1000000,5000000/seotda=500000,1000000,2500000,5000000/others=10000,50000,100000,500000 4:9/9
-- 1. 함수마다 anon·authenticated가 부를 수 있는가(부를 수 있으면 a·A, 아니면 -). 새 RPC 둘과 방 만들기·판돈 바꾸기만 authenticated에 열려 있다.
-- 2. room_notices: RLS가 켜져 있고 정책이 없으며 anon·authenticated에 준 표 권한이 없다.
-- 3. stake_minimum: 맞고 점당 × 100, 섯다 판돈 × 50, 그 밖(요트·오목·컵퐁·알까기·활쏘기·뱀주사위)은 판돈 그대로.
-- 4. 다시 정의한 함수 아홉 개의 본문에 이번 변경이 들어 있다(기준 검사, 추방 부르기, 점당 × 100, 상한까지 채우기).
do $$
declare
  out text := ''; f record; n integer := 0; ok integer := 0;
begin
  out := out || ' 1:' || (
    select string_agg(x.name || '=' || case when has_function_privilege('anon', x.sig, 'execute') then 'a' else '-' end
                             || case when has_function_privilege('authenticated', x.sig, 'execute') then 'A' else '-' end, ',' order by x.o)
      from (values (1, 'take_room_notice', 'public.take_room_notice()'),
                   (2, 'match_balances', 'public.match_balances(uuid)'),
                   (3, 'create_room', 'public.create_room(text, text, integer, smallint, text, jsonb, text)'),
                   (4, 'set_room_stake', 'public.set_room_stake(uuid, integer)'),
                   (5, 'room_enforce_funds', 'public.room_enforce_funds(uuid)'),
                   (6, 'stake_minimum', 'public.stake_minimum(text, integer)'),
                   (7, 'room_take_seat', 'public.room_take_seat(uuid, uuid, text, boolean, boolean, jsonb)'),
                   (8, 'room_reopen', 'public.room_reopen(uuid)'),
                   (9, 'rooms_sweep', 'public.rooms_sweep()'),
                   (10, 'matgo_settle', 'public.matgo_settle(uuid)'),
                   (11, 'seotda_leave', 'public.seotda_leave(jsonb, integer)')) x(o, name, sig));
  out := out || ' 2:rls=' || (select relrowsecurity from pg_class where oid = 'public.room_notices'::regclass)
             || '/policies=' || (select count(*) from pg_policies where schemaname = 'public' and tablename = 'room_notices')
             || '/grants=' || (select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) p
                                where has_table_privilege(r, 'public.room_notices', p));
  out := out || ' 3:matgo=' || (select string_agg(public.stake_minimum('matgo', s)::text, ',' order by s) from unnest(array[1000, 5000, 10000, 50000]) s)
             || '/seotda=' || (select string_agg(public.stake_minimum('seotda', s)::text, ',' order by s) from unnest(array[10000, 20000, 50000, 100000]) s)
             || '/others=' || (select string_agg(v, ',' order by s) from (
                                 select s, case when count(distinct public.stake_minimum(g, s)) = 1 then min(public.stake_minimum(g, s))::text else 'DIFF' end v
                                   from unnest(array[10000, 50000, 100000, 500000]) s,
                                        unnest(array['yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'snakes']) g group by s) t);
  for f in select * from (values
             ('public.create_room(text, text, integer, smallint, text, jsonb, text)', '%public.stake_minimum(p_game, p_stake)%'),
             ('public.room_take_seat(uuid, uuid, text, boolean, boolean, jsonb)', '%public.stake_minimum(r.game, r.stake)%'),
             ('public.set_room_stake(uuid, integer)', '%public.stake_minimum(r.game, p_stake)%public.room_enforce_funds(p_room)%'),
             ('public.room_reopen(uuid)', '%public.room_enforce_funds(p_room)%'),
             ('public.rooms_sweep()', '%public.room_enforce_funds(v_room)%delete from public.room_notices%'),
             ('public.matgo_settle(uuid)', '%m.stake::bigint * 100;%'),
             ('public.seotda_leave(jsonb, integer)', '%''move'', ''die'', ''amount'', v_extra%'),
             ('public.stake_minimum(text, integer)', '%p_stake::bigint * 100%p_stake::bigint * 50%'),
             ('public.set_ready(uuid, boolean)', '%public.stake_minimum(r.game, r.stake)%')) x(sig, pattern) loop
    n := n + 1;
    if (select prosrc from pg_proc where oid = f.sig::regprocedure) like f.pattern then ok := ok + 1; end if;
  end loop;
  out := out || ' 4:' || ok || '/' || n;
  raise exception 'RESULT%', out;
end $$;

-- 반영 전 확인(읽기 전용). 이 마이그레이션은 이미 운영에 있는 함수 여덟 개를 다시 정의한다. 올리기 전에 운영의 지금 정의가
-- 저장소의 마지막 정의(20261104·20261107·20261110·20261111·20261114)와 같은지 아래 질의의 md5(prosrc)로 본다.
-- 다르면 운영에서 누가 고친 것이므로 올리지 말고 그 차이를 먼저 본다. 같은 질의를 반영 뒤에 돌리면 '뒤' 값이 나와야 한다.
--   select p.oid::regprocedure::text, md5(p.prosrc) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--    where n.nspname = 'public' and p.proname in ('stake_minimum', 'create_room', 'room_take_seat', 'set_room_stake',
--          'room_reopen', 'rooms_sweep', 'matgo_settle', 'seotda_leave') order by 1;
--   함수(인자)                                                  앞(반영 전)                        뒤(반영 뒤)
--   create_room(text,text,integer,smallint,text,jsonb,text)     4b9e245ebb9dcde04a6809fd9ad8786c   13332bf0e24f55c3df8611a3391b7ea6
--   matgo_settle(uuid)                                          0f79f850ddc3a231fb469ee97fa775f8   adb42fd16565cee588d838c21e0a0577
--   room_reopen(uuid)                                           8253bcafc7dd4d08e3bf51b7b0a03d04   08403120c863e6a48745d3c950aea522
--   room_take_seat(uuid,uuid,text,boolean,boolean,jsonb)        c4ca65b5a369189a0c5b97f7aa60d883   79c7667302b678773cdb00cd253f2e5c
--   rooms_sweep()                                               9643c8f652869157e953dea26ca03516   62171439e5093d2511692d5a08126de1
--   seotda_leave(jsonb,integer)                                 94bc52c414be0e345b7891f54dcefd79   944bd562206da1115de422e99e78b3a1
--   set_room_stake(uuid,integer)                                076d5620ed0fb87b2d2dee0972e211f6   870f48a15344ee537ce72a19ff0a2612
--   stake_minimum(text,integer)                                 092dbb94a0f0cd40848754911d5dcc68   7fdda9b06f738f7a27599e5cb4589701
-- 여덟 이름마다 줄이 하나씩만 나와야 한다(인자 목록이 다른 옛 정의가 남아 있으면 줄이 더 나온다).
