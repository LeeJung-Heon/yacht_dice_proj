-- P16a: Sign in with Apple 계정과 닉네임#번호. 운영 반영은 Claude가 한다. 익명 로그인은 예전 앱을 위해 계속 받는다.

create table public.accounts (
  uid uuid primary key references auth.users(id) on delete cascade,
  nickname text,
  tag smallint constraint accounts_tag_check check (tag between 1 and 9999),
  avatar_style smallint not null default floor(random() * 8)::smallint check (avatar_style between 0 and 7),
  nickname_changed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (nickname, tag)
);
alter table public.accounts enable row level security;
revoke all on public.accounts from anon;
grant select on public.accounts to authenticated;
-- 이름과 아바타는 남에게 보이는 것이 목적이다. 쓰기는 아래 RPC만 한다.
create policy accounts_read on public.accounts for select to authenticated using (true);

create table public.banned_words (word text primary key);
alter table public.banned_words enable row level security;
revoke all on public.banned_words from public, anon, authenticated;
insert into public.banned_words(word) values
  ('씨발'), ('시발'), ('병신'), ('좆'), ('개새'), ('새끼'), ('존나'), ('지랄'), ('섹스'), ('보지'), ('자지'),
  ('fuck'), ('shit'), ('bitch'), ('sex'), ('admin'), ('관리자'), ('운영자'), ('탈퇴한');

create or replace function public.is_account(p_uid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.users u where u.id = p_uid and not coalesce(u.is_anonymous, false));
$$;
revoke execute on function public.is_account(uuid) from public, anon, authenticated;

create or replace function public.account_display_name(p_uid uuid)
returns text language sql stable security definer set search_path = '' as $$
  select a.nickname || '#' || lpad(a.tag::text, 4, '0') from public.accounts a
   where a.uid = p_uid and a.nickname is not null and a.tag is not null;
$$;
revoke execute on function public.account_display_name(uuid) from public, anon;
grant execute on function public.account_display_name(uuid) to authenticated;

-- 요청 토큰이 익명이 아닌 로그인일 때만 계정 RPC를 받는다.
create or replace function public.require_account()
returns uuid language plpgsql stable set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'account required';
  end if;
  return v_uid;
end;
$$;
revoke execute on function public.require_account() from public, anon, authenticated;

create or replace function public.ensure_account()
returns public.accounts language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); a public.accounts;
begin
  insert into public.accounts(uid) values (v_uid) on conflict (uid) do nothing;
  select * into a from public.accounts where uid = v_uid;
  return a;
end;
$$;
revoke execute on function public.ensure_account() from public, anon;
grant execute on function public.ensure_account() to authenticated;

create or replace function public.set_nickname(p_nickname text)
returns public.accounts language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := public.require_account();
  a public.accounts;
  v_tag smallint;
begin
  if p_nickname is null or p_nickname !~ '^[가-힣A-Za-z0-9]{2,10}$' then raise exception 'invalid nickname'; end if;
  if exists (select 1 from public.banned_words w where position(w.word in lower(p_nickname)) > 0) then
    raise exception 'banned nickname';
  end if;
  select * into a from public.accounts where uid = v_uid for update;
  if a.uid is null then raise exception 'account required'; end if;
  if a.nickname is not distinct from p_nickname then return a; end if;
  -- 처음 정하기는 세지 않는다.
  if a.nickname is not null and a.nickname_changed_at > now() - interval '1 day' then
    raise exception 'nickname cooldown';
  end if;
  -- 같은 닉네임끼리 번호를 고르는 동안 다른 요청이 같은 번호를 잡지 않도록 닉네임마다 잠근다.
  perform pg_advisory_xact_lock(hashtextextended('nickname:' || p_nickname, 0));
  if a.tag is null then
    select t into v_tag from generate_series(1, 9999) t
     where not exists (select 1 from public.accounts x where x.nickname = p_nickname and x.tag = t)
     order by random() limit 1;
    if v_tag is null then raise exception 'nickname full'; end if;
  else
    if exists (select 1 from public.accounts x where x.nickname = p_nickname and x.tag = a.tag and x.uid <> v_uid) then
      raise exception 'nickname taken';
    end if;
    v_tag := a.tag;
  end if;
  update public.accounts
     set nickname = p_nickname, tag = v_tag,
         nickname_changed_at = case when a.nickname is null then nickname_changed_at else now() end
   where uid = v_uid returning * into a;
  return a;
end;
$$;
revoke execute on function public.set_nickname(text) from public, anon;
grant execute on function public.set_nickname(text) to authenticated;
