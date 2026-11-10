-- P22: 관리자 지급. 운영자가 SQL로 계정에 돈을 넣고, 지갑 내역에는 종류 'grant'("관리자 지급")로 남긴다.
-- 앱 역할(anon·authenticated)은 부를 수 없고 운영 DB에 직접 붙은 관리자만 부른다.
-- 사용: select public.admin_grant(9553, 1000000);              -- 번호만으로(같은 번호가 둘 이상이면 거절)
--       select public.admin_grant(9553, 1000000, '닉네임');    -- 닉네임까지

alter table public.wallet_entries drop constraint wallet_entries_kind_check;
alter table public.wallet_entries add constraint wallet_entries_kind_check
  check (kind in ('start', 'attendance', 'bot', 'win', 'loss', 'mission', 'grant'));

create or replace function public.admin_grant(p_tag integer, p_amount bigint, p_nickname text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid; v_nickname text; v_count integer; v_balance bigint;
begin
  if p_amount is null or p_amount < 1 or p_amount > 100000000 then raise exception 'invalid amount'; end if;
  select count(*) into v_count from public.accounts a
   where a.tag = p_tag and (p_nickname is null or a.nickname = p_nickname);
  if v_count = 0 then raise exception 'account not found'; end if;
  if v_count > 1 then raise exception 'ambiguous tag'; end if;
  select a.uid, a.nickname into v_uid, v_nickname from public.accounts a
   where a.tag = p_tag and (p_nickname is null or a.nickname = p_nickname);
  v_balance := public.wallet_credit(v_uid, p_amount, 'grant');
  return jsonb_build_object('uid', v_uid, 'nickname', v_nickname, 'tag', p_tag, 'amount', p_amount, 'balance', v_balance);
end;
$$;
revoke execute on function public.admin_grant(integer, bigint, text) from public, anon, authenticated;
