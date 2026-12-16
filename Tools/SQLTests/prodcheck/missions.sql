-- 오늘의 미션(20261118) 운영 확인. 읽기만 한다(계정을 만들지 않고 아무것도 쓰지 않는다).
-- 1 anon은 새 RPC 셋을 부르지 못한다  2 authenticated는 부른다  3 안쪽 도우미 셋은 앱 역할(anon·authenticated)에 닫혀 있다
-- 4 mission_claims의 RLS가 켜져 있고 / 정책이 없고 / 앱 역할에 표 권한이 없다  5 내역 종류 제약에 mission이 들어 있고 예전 값도 그대로다
-- 6 목록 줄 수 / 보상 합 / 단계별 보상(사과 게임 미션 20261122 뒤에는 27줄)  7 청구·오늘 목록 함수가 SECURITY DEFINER이고 search_path가 비어 있다
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/missions.sql 2>&1 | grep -o "RESULT[^\"]*"
-- 기대: RESULT 1:f,f,f 2:t,t,t 3:f,f,f,f,f,f 4:t/0/f 5:t/t 6:27/675000/5000,20000,50000 7:t,t/t,t
select 'RESULT'
  || ' 1:' || (select string_agg(case when has_function_privilege('anon', f, 'execute') then 't' else 'f' end, ',' order by n)
                 from unnest(array['public.mission_catalog()', 'public.claim_mission(text, uuid, uuid)', 'public.missions_today()']) with ordinality as x(f, n))
  || ' 2:' || (select string_agg(case when has_function_privilege('authenticated', f, 'execute') then 't' else 'f' end, ',' order by n)
                 from unnest(array['public.mission_catalog()', 'public.claim_mission(text, uuid, uuid)', 'public.missions_today()']) with ordinality as x(f, n))
  || ' 3:' || (select string_agg(case when has_function_privilege(r, f, 'execute') then 't' else 'f' end, ',' order by n, r)
                 from unnest(array['public.mission_reward(text)', 'public.mission_min_seconds(text)', 'public.mission_done(uuid, date)']) with ordinality as x(f, n)
                cross join unnest(array['anon', 'authenticated']) as y(r))
  || ' 4:' || (select case when c.relrowsecurity then 't' else 'f' end from pg_class c where c.oid = 'public.mission_claims'::regclass)
           || '/' || (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = 'mission_claims')
           || '/' || (select case when bool_or(has_table_privilege(r, 'public.mission_claims', p)) then 't' else 'f' end
                        from unnest(array['anon', 'authenticated']) as y(r)
                       cross join unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) as z(p))
  || ' 5:' || (select case when pg_get_constraintdef(k.oid) like '%''mission''%' then 't' else 'f' end
                      || '/' || case when (select bool_and(pg_get_constraintdef(k.oid) like '%''' || v || '''%')
                                             from unnest(array['start', 'attendance', 'bot', 'win', 'loss']) as o(v)) then 't' else 'f' end
                 from pg_constraint k where k.conrelid = 'public.wallet_entries'::regclass and k.conname = 'wallet_entries_kind_check')
  || ' 6:' || (select count(*) || '/' || sum((e ->> 'reward')::integer) from jsonb_array_elements(public.mission_catalog()) e)
           || '/' || (select string_agg(distinct_reward::text, ',' order by distinct_reward)
                        from (select distinct (e ->> 'reward')::integer as distinct_reward from jsonb_array_elements(public.mission_catalog()) e) d)
  || ' 7:' || (select string_agg(case when p.prosecdef then 't' else 'f' end, ',' order by p.proname)
                      || '/' || string_agg(case when p.proconfig @> array['search_path=""'] then 't' else 'f' end, ',' order by p.proname)
                 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('claim_mission', 'missions_today'));
