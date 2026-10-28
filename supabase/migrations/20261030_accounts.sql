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

-- 계정은 Sign in with Apple 신원이 있는 사용자만이다. 이메일 등 다른 제공자나 삭제용 대리 계정은 계정이 아니다.
create or replace function public.is_account(p_uid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.users u where u.id = p_uid and not coalesce(u.is_anonymous, false))
     and exists (select 1 from auth.identities i where i.user_id = p_uid and i.provider = 'apple');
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
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) or not public.is_account(v_uid) then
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

-- ── 방: 계정끼리·익명끼리, 좌석 이름은 서버가 정한다 ──────────────────────────
-- 예전 앱(익명)과 새 앱(계정)이 한 방에 앉으면 차단·신고·닉네임 규칙을 적용할 수 없으므로 서로 들이지 않는다.
create or replace function public.matches_account_seat()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  if public.is_account(new.host_uid) then
    v_name := public.account_display_name(new.host_uid);
    if v_name is null then raise exception 'nickname required'; end if;
    new.host_name := v_name;
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_account_seat() from public, anon, authenticated;
create trigger matches_account_seat before insert on public.matches
  for each row execute function public.matches_account_seat();

create or replace function public.join_match(
  p_code text, p_name text, p_player text default null,
  p_rules_version integer default 1, p_game text default null
)
returns public.matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_account boolean := public.is_account((select auth.uid()));
  v_name text := p_name;
  v_rules_version integer;
  m public.matches;
begin
  if v_uid is null then
    raise exception 'not signed in';
  end if;
  if p_name is null or char_length(p_name) not between 1 and 20 then
    raise exception 'invalid name';
  end if;
  if v_account then
    v_name := public.account_display_name(v_uid);
    if v_name is null then raise exception 'nickname required'; end if;
  end if;
  if p_player is not null
     and not exists (select 1 from public.profiles p where p.player = p_player and p.uid = v_uid) then
    raise exception 'player is not linked';
  end if;

  -- 버전 확인과 자리 배정을 같은 행 잠금 안에서 처리해 검사 사이에 다른 게스트가 들어올 수 없다.
  select * into m from public.matches
   where code = p_code and status = 'waiting' and guest_uid is null and host_uid <> v_uid
   for update;
  if m.id is null or public.is_account(m.host_uid) is distinct from v_account then
    raise exception 'room not found';
  end if;
  if p_game is not null and p_game is distinct from m.game then
    raise exception 'game mismatch';
  end if;
  v_rules_version := coalesce((m.log ->> 'rulesVersion')::integer, 1);
  if p_rules_version is distinct from v_rules_version then
    raise exception 'rules version mismatch';
  end if;
  perform public.ensure_match_available(array[m.host_uid, v_uid], m.id, v_uid);
  -- 들어온 사람이 열어 둔 대기 방은 닫는다. 남겨 두면 그 방에 들어오는 사람이 엉뚱한 오류를 받는다.
  -- 같은 순간 그 방에 들어오려고 잠근 요청과 교착하지 않도록 잠긴 방은 건너뛴다. 남은 방은 위 확인이 방 없음으로 돌려보낸다.
  delete from public.matches where id in (
    select id from public.matches where host_uid = v_uid and status = 'waiting' and id <> m.id for update skip locked);
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = case when opening is not null then public.clock_step(null,
           '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock' else null end,
         guest_uid = v_uid, guest_name = v_name, guest_player = p_player, status = 'playing'
   where id = m.id
   returning * into m;
  perform set_config('yacht.clock', 'off', true);
  return m;
end;
$$;
revoke execute on function public.join_match(text, text, text, integer, text) from public, anon;
grant execute on function public.join_match(text, text, text, integer, text) to authenticated;

-- ── 계정 전적. 예전 앱이 읽는 records는 그대로 두고 계정 기준으로 따로 센다 ─────
-- 좌석의 주인은 이어진 Game Center 플레이어가 있으면 그 주인, 없으면 좌석 uid다.
create or replace view public.account_records with (security_invoker = true) as
with seats as (
  select m.game, coalesce(p.uid, m.host_uid) as uid, 0 as seat, m.winner_seat
    from public.matches m left join public.profiles p on p.player = m.host_player
   where m.status = 'finished'
  union all
  select m.game, coalesce(p.uid, m.guest_uid), 1, m.winner_seat
    from public.matches m left join public.profiles p on p.player = m.guest_player
   where m.status = 'finished' and m.guest_uid is not null
)
select uid, game,
       count(*) filter (where winner_seat = seat) as wins,
       count(*) filter (where winner_seat is not null and winner_seat <> seat) as losses,
       count(*) filter (where winner_seat is null) as draws
from seats group by uid, game;
revoke all on public.account_records from anon;
grant select on public.account_records to authenticated;

-- ── 익명 기록 옮기기 ────────────────────────────────────────────────────────
-- 익명 세션을 가진 기기만 표를 받으므로 남의 익명 uid를 아는 것만으로는 옮길 수 없다.
create table public.account_transfers (
  token uuid primary key default gen_random_uuid(),
  anon_uid uuid not null references auth.users(id) on delete cascade,
  expires_at timestamptz not null,
  used_at timestamptz
);
alter table public.account_transfers enable row level security;
revoke all on public.account_transfers from public, anon, authenticated;

create or replace function public.begin_account_transfer()
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_token uuid;
begin
  if v_uid is null or not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) or public.is_account(v_uid) then
    raise exception 'transfer invalid';
  end if;
  delete from public.account_transfers where anon_uid = v_uid and used_at is null;
  insert into public.account_transfers(anon_uid, expires_at) values (v_uid, now() + interval '10 minutes')
  returning token into v_token;
  return v_token;
end;
$$;
revoke execute on function public.begin_account_transfer() from public, anon;
grant execute on function public.begin_account_transfer() to authenticated;

create or replace function public.complete_account_transfer(p_token uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  t public.account_transfers;
  n_host integer; n_guest integer; n_profiles integer; n_designs integer := 0; n_tokens integer;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) or not public.is_account(v_uid) then
    raise exception 'transfer invalid';
  end if;
  select * into t from public.account_transfers where token = p_token for update;
  if t.token is null or t.used_at is not null or t.expires_at <= now() or t.anon_uid = v_uid or public.is_account(t.anon_uid) then
    raise exception 'transfer invalid';
  end if;
  -- 방 입장과 같은 사람 잠금을 같은 순서로 잡아 옮기는 사이 새 경기가 끼어들지 않는다.
  perform pg_advisory_xact_lock(hashtextextended(u::text, 0)) from unnest(array[t.anon_uid, v_uid]) u order by u;
  -- 익명이 열어 둔 대기 방은 닫는다. 계정에도 대기 방이 있으면 방장당 하나 규칙에 걸리고, 익명이 적은 이름으로 계정 방이 되기 때문이다.
  delete from public.matches where host_uid = t.anon_uid and status = 'waiting';
  perform set_config('yacht.transfer', 'on', true);
  update public.matches set host_uid = v_uid where host_uid = t.anon_uid; get diagnostics n_host = row_count;
  update public.matches set guest_uid = v_uid where guest_uid = t.anon_uid; get diagnostics n_guest = row_count;
  update public.profiles set uid = v_uid where uid = t.anon_uid; get diagnostics n_profiles = row_count;
  -- 계정에 이미 디자인이 있으면 계정의 것을 남긴다. 기기는 다음에 자기 디자인을 다시 올린다.
  if exists (select 1 from public.cuppong_designs where owner_uid = v_uid) then
    delete from public.cuppong_designs where owner_uid = t.anon_uid;
  else
    update public.cuppong_designs set owner_uid = v_uid where owner_uid = t.anon_uid; get diagnostics n_designs = row_count;
  end if;
  update public.device_tokens set uid = v_uid where uid = t.anon_uid; get diagnostics n_tokens = row_count;
  perform set_config('yacht.transfer', 'off', true);
  update public.account_transfers set used_at = now() where token = p_token;
  return jsonb_build_object('matches', n_host + n_guest, 'profiles', n_profiles, 'designs', n_designs, 'tokens', n_tokens);
end;
$$;
revoke execute on function public.complete_account_transfer(uuid) from public, anon;
grant execute on function public.complete_account_transfer(uuid) to authenticated;

-- 옮기기는 좌석을 바꾸므로 좌석 고정과 한 경기 제한을 지나되, 끝난 판의 수정 시각은 그대로 둔다.
create or replace function public.matches_guard_seats()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_setting('yacht.transfer', true) = 'on' then return new; end if;
  if new.host_uid is distinct from old.host_uid then
    raise exception 'host seat is fixed';
  end if;
  if old.guest_uid is not null and new.guest_uid is distinct from old.guest_uid then
    raise exception 'guest seat is fixed';
  end if;
  if new.game is distinct from old.game then
    raise exception 'game is fixed';
  end if;
  if old.host_player is not null and new.host_player is distinct from old.host_player then
    raise exception 'host player is fixed';
  end if;
  if old.guest_player is not null and new.guest_player is distinct from old.guest_player then
    raise exception 'guest player is fixed';
  end if;
  if new.host_player is not null and new.host_player is distinct from old.host_player
     and not exists (select 1 from public.profiles p where p.player = new.host_player and p.uid = new.host_uid) then
    raise exception 'host player is not linked';
  end if;
  if new.guest_player is not null and new.guest_player is distinct from old.guest_player
     and not exists (select 1 from public.profiles p where p.player = new.guest_player and p.uid = new.guest_uid) then
    raise exception 'guest player is not linked';
  end if;
  if old.status = 'finished' then
    raise exception 'match is finished';
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.matches_guard_active()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if current_setting('yacht.transfer', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    perform public.ensure_match_available(array[new.host_uid, new.guest_uid], new.id);
  elsif (new.status = 'playing' and old.status <> 'playing')
        or (new.guest_uid is not null and new.guest_uid is distinct from old.guest_uid) then
    perform public.ensure_match_available(array[new.host_uid, new.guest_uid], new.id);
  end if;
  return new;
end;
$$;

-- ── Game Center 연결의 주인 규칙 ─────────────────────────────────────────────
-- Game Center 서명은 좌석의 gamePlayerID를 증명하지 못하므로, 한 번 이어진 식별자는 그 주인만 갖고
-- 익명에 이어진 식별자는 옮기기로만 계정에 간다. 예전 앱을 지웠다 깔면 연결이 끊기고 player 없이 둔다.
create or replace function public.link_profile(p_player text, p_name text)
returns public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  existing public.profiles;
  result public.profiles;
begin
  if v_uid is null then
    raise exception 'not signed in';
  end if;
  if p_player is null or char_length(p_player) not between 1 and 200 then
    raise exception 'invalid player';
  end if;
  if p_name is null or char_length(p_name) not between 1 and 40 then
    raise exception 'invalid name';
  end if;
  -- 이미 이어진 식별자는 주인만 다시 잇는다. 익명끼리 다시 잇기를 허용하면 남의 식별자를 익명으로 잇고 옮겨 가로챌 수 있다.
  select * into existing from public.profiles where player = p_player for update;
  if existing.player is not null and existing.uid <> v_uid then
    raise exception 'player is linked to another account';
  end if;
  insert into public.profiles (player, uid, name, updated_at)
  values (p_player, v_uid, p_name, now())
  on conflict (player) do update set uid = excluded.uid, name = excluded.name, updated_at = now()
  returning * into result;
  return result;
end;
$$;
revoke execute on function public.link_profile(text, text) from public, anon;
grant execute on function public.link_profile(text, text) to authenticated;

-- 시계 가드는 무효로 끝난 판(abandoned)의 모든 갱신을 막으므로, 옮기기와 삭제 준비가 좌석만 바꿀 때는 지나게 한다.
create or replace function public.matches_guard_clock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_setting('yacht.transfer', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    if new.clock is not null or new.end_reason is not null then raise exception 'clock is server-owned'; end if;
  else
    if old.clock is not null and old.status = 'abandoned' then raise exception 'match is over'; end if;
    if current_setting('yacht.clock', true) is distinct from 'on' then
      -- 시계가 붙은 판은 앱이 끝냄으로만 상태를 바꾼다. 대기로 되돌려 지우거나 한 경기 제한을 피하지 못한다.
      if new.clock is distinct from old.clock or new.end_reason is distinct from old.end_reason
         or (old.clock is not null and new.status is distinct from old.status and new.status <> 'finished')
         or (new.opening is not null and old.status = 'waiting' and new.status = 'playing') then raise exception 'clock is server-owned'; end if;
    end if;
  end if;
  return new;
end;
$$;
