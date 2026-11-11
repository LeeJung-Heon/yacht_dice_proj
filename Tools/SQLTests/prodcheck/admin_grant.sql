-- 관리자 지급(20261119) 운영 확인. 읽기만 한다.
-- 1 anon·authenticated는 admin_grant를 부르지 못한다  2 내역 종류 제약에 grant가 들어 있고 mission·예전 값도 그대로다
-- 3 admin_grant가 SECURITY DEFINER이고 search_path가 비어 있다
-- 운영: supabase db query --linked -f Tools/SQLTests/prodcheck/admin_grant.sql 2>&1 | grep -o "RESULT[^\"]*"
-- 기대: RESULT 1:f,f 2:t/t 3:t/t
select 'RESULT'
  || ' 1:' || (select string_agg(case when has_function_privilege(r, 'public.admin_grant(integer, bigint, text)', 'execute') then 't' else 'f' end, ',' order by r)
                 from unnest(array['anon', 'authenticated']) as y(r))
  || ' 2:' || (select case when pg_get_constraintdef(k.oid) like '%''grant''%' then 't' else 'f' end
                 from pg_constraint k where k.conname = 'wallet_entries_kind_check')
           || '/' || (select case when pg_get_constraintdef(k.oid) like '%''mission''%' and pg_get_constraintdef(k.oid) like '%''start''%'
                                   and pg_get_constraintdef(k.oid) like '%''loss''%' then 't' else 'f' end
                        from pg_constraint k where k.conname = 'wallet_entries_kind_check')
  || ' 3:' || (select case when p.prosecdef then 't' else 'f' end || '/' || case when p.proconfig @> array['search_path=""'] then 't' else 'f' end
                 from pg_proc p where p.oid = 'public.admin_grant(integer, bigint, text)'::regprocedure) as result;
