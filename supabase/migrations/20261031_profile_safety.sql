-- P16b: 프로필 사진·차단·신고 자동 가림·관리자 처리·계정 삭제 준비. 운영 반영은 Claude가 한다.

alter table public.accounts
  add column photo_hidden boolean not null default false,
  add column nickname_hidden boolean not null default false,
  add column cuppong_hidden boolean not null default false,
  add column moderation_hold boolean not null default false,
  add column suspended boolean not null default false;

-- 신고로 가려진 닉네임은 번호만 남긴다.
create or replace function public.account_display_name(p_uid uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when a.nickname_hidden then '플레이어' else a.nickname end || '#' || lpad(a.tag::text, 4, '0')
    from public.accounts a
   where a.uid = p_uid and a.nickname is not null and a.tag is not null;
$$;

create table public.app_admins (uid uuid primary key references auth.users(id) on delete cascade);
alter table public.app_admins enable row level security;
revoke all on public.app_admins from public, anon, authenticated;

create table public.app_config (key text primary key, value text not null);
alter table public.app_config enable row level security;
revoke all on public.app_config from public, anon, authenticated;

create or replace function public.am_i_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.app_admins a where a.uid = (select auth.uid()))
     and not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
$$;
revoke execute on function public.am_i_admin() from public, anon;
grant execute on function public.am_i_admin() to authenticated;

-- ── 차단 ────────────────────────────────────────────────────────────────────
create table public.blocks (
  blocker uuid not null references auth.users(id) on delete cascade,
  blocked uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
alter table public.blocks enable row level security;
revoke all on public.blocks from anon;
grant select, insert, delete on public.blocks to authenticated;
create policy blocks_own_read on public.blocks for select to authenticated using (blocker = (select auth.uid()));
create policy blocks_own_insert on public.blocks for insert to authenticated
  with check (blocker = (select auth.uid()) and not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false));
create policy blocks_own_delete on public.blocks for delete to authenticated using (blocker = (select auth.uid()));

-- ── 프로필 사진 ──────────────────────────────────────────────────────────────
create table public.account_photos (
  uid uuid primary key references public.accounts(uid) on delete cascade,
  image text not null,
  updated_at timestamptz not null default now()
);
alter table public.account_photos enable row level security;
revoke all on public.account_photos from anon;
grant select on public.account_photos to authenticated;
-- 로그인한 계정만 읽고, 가려졌거나 내가 차단한 사람의 사진은 내주지 않는다. 내 사진은 늘 읽는다.
create policy account_photos_read on public.account_photos for select to authenticated using (
  uid = (select auth.uid()) or (
    not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false)
    and not exists (select 1 from public.accounts a where a.uid = account_photos.uid and a.photo_hidden)
    and not exists (select 1 from public.blocks b where b.blocker = (select auth.uid()) and b.blocked = account_photos.uid)));

create or replace function public.set_photo(p_image text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); a public.accounts; bytes bytea;
begin
  select * into a from public.accounts where uid = v_uid for update;
  if a.uid is null then raise exception 'account required'; end if;
  if a.moderation_hold then raise exception 'moderation hold'; end if;
  if p_image is null then
    delete from public.account_photos where uid = v_uid;
    return;
  end if;
  -- 256px JPEG 한 장(64KB 이하)만 받는다.
  begin
    bytes := decode(p_image, 'base64');
  exception when others then raise exception 'invalid photo';
  end;
  if length(bytes) > 65536 or length(bytes) < 4 or substring(bytes from 1 for 3) <> decode('ffd8ff', 'hex') then
    raise exception 'invalid photo';
  end if;
  insert into public.account_photos(uid, image, updated_at) values (v_uid, p_image, now())
  on conflict (uid) do update set image = excluded.image, updated_at = excluded.updated_at;
end;
$$;
revoke execute on function public.set_photo(text) from public, anon;
grant execute on function public.set_photo(text) to authenticated;

-- 컵퐁 공유 사진도 가림과 차단을 따른다.
drop policy cuppong_designs_read on public.cuppong_designs;
create policy cuppong_designs_read on public.cuppong_designs for select to authenticated using (
  owner_uid = (select auth.uid()) or (
    exists (
      select 1 from public.matches m
      where m.game = 'cuppong'
        and (select auth.uid()) in (m.host_uid, m.guest_uid)
        and cuppong_designs.owner_uid in (m.host_uid, m.guest_uid))
    and not exists (select 1 from public.accounts a where a.uid = cuppong_designs.owner_uid and a.cuppong_hidden)
    and not exists (select 1 from public.blocks b where b.blocker = (select auth.uid()) and b.blocked = cuppong_designs.owner_uid)));

-- ── 신고 ────────────────────────────────────────────────────────────────────
create table public.reports (
  id bigint generated always as identity primary key,
  reporter uuid not null references auth.users(id) on delete cascade,
  target uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('photo', 'nickname', 'cuppong', 'other')),
  note text check (char_length(note) <= 200),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  unique (reporter, target, kind)
);
alter table public.reports enable row level security;
revoke all on public.reports from anon;
grant select on public.reports to authenticated;
create policy reports_own_read on public.reports for select to authenticated using (reporter = (select auth.uid()));

create or replace function public.report_account(p_target uuid, p_kind text, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  if p_target is null or p_target = v_uid or not public.is_account(p_target)
     or p_kind is null or p_kind not in ('photo', 'nickname', 'cuppong', 'other')
     or char_length(coalesce(p_note, '')) > 200 then
    raise exception 'invalid report';
  end if;
  -- 같은 사람이 같은 종류로 다시 신고하면 한 번으로 센다. 해결된 뒤 다시 신고하면 새로 센다.
  insert into public.reports(reporter, target, kind, note) values (v_uid, p_target, p_kind, p_note)
  on conflict (reporter, target, kind) do update set note = excluded.note, created_at = now(), resolved_at = null
    where public.reports.resolved_at is not null;
end;
$$;
revoke execute on function public.report_account(uuid, text, text) from public, anon;
grant execute on function public.report_account(uuid, text, text) to authenticated;

-- 서로 다른 세 사람의 해결되지 않은 같은 종류 신고가 모이면 모두에게 가리고 확인 전까지 묶는다.
create or replace function public.reports_hide()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.kind <> 'other' and (select count(distinct r.reporter) from public.reports r
                               where r.target = new.target and r.kind = new.kind and r.resolved_at is null) >= 3 then
    update public.accounts
       set photo_hidden = photo_hidden or new.kind = 'photo',
           nickname_hidden = nickname_hidden or new.kind = 'nickname',
           cuppong_hidden = cuppong_hidden or new.kind = 'cuppong',
           moderation_hold = true
     where uid = new.target;
  end if;
  return null;
end;
$$;
revoke execute on function public.reports_hide() from public, anon, authenticated;
create trigger reports_hide after insert or update on public.reports
  for each row when (new.resolved_at is null) execute function public.reports_hide();

-- 신고가 들어오면 notify-turn이 관리자 기기에 "신고가 들어왔어요"를 보낸다. 형식은 matches_turn_webhook과 같다.
create or replace function public.reports_admin_webhook()
returns trigger language plpgsql security definer set search_path = '' as $$
declare secret text;
begin
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'webhook_secret';
  if secret is null then return null; end if;
  perform net.http_post(
    url := 'https://lkernselwouldtuialjh.supabase.co/functions/v1/notify-turn',
    headers := jsonb_build_object('Content-Type', 'application/json', 'X-Webhook-Secret', secret),
    body := jsonb_build_object('type', tg_op, 'table', tg_table_name, 'record', to_jsonb(new), 'old_record', null),
    timeout_milliseconds := 5000);
  return null;
end;
$$;
revoke execute on function public.reports_admin_webhook() from public, anon, authenticated;
create trigger reports_admin_webhook after insert on public.reports
  for each row execute function public.reports_admin_webhook();

-- ── 관리자 ──────────────────────────────────────────────────────────────────
create or replace function public.require_admin()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.am_i_admin() then raise exception 'not admin'; end if;
end;
$$;
revoke execute on function public.require_admin() from public, anon, authenticated;

create or replace function public.admin_reports()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'target', g.target, 'kind', g.kind, 'count', g.n, 'latest', g.latest, 'notes', g.notes,
             'displayName', public.account_display_name(g.target), 'nickname', a.nickname,
             'photo', (select p.image from public.account_photos p where p.uid = g.target),
             'suspended', a.suspended) order by g.latest desc)
      from (select r.target, r.kind, count(distinct r.reporter) as n, max(r.created_at) as latest,
                   jsonb_agg(r.note) filter (where r.note is not null) as notes
              from public.reports r where r.resolved_at is null group by r.target, r.kind) g
      join public.accounts a on a.uid = g.target), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_reports() from public, anon;
grant execute on function public.admin_reports() to authenticated;

create or replace function public.admin_resolve(p_target uuid, p_action text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_kinds text[];
begin
  perform public.require_admin();
  case p_action
    when 'restore' then
      update public.accounts set photo_hidden = false, nickname_hidden = false, cuppong_hidden = false, moderation_hold = false
       where uid = p_target;
      v_kinds := array['photo', 'nickname', 'cuppong', 'other'];
    when 'remove_photo' then
      delete from public.account_photos where uid = p_target;
      update public.accounts set photo_hidden = false where uid = p_target;
      v_kinds := array['photo'];
    when 'remove_cuppong' then
      delete from public.cuppong_designs where owner_uid = p_target;
      update public.accounts set cuppong_hidden = false where uid = p_target;
      v_kinds := array['cuppong'];
    when 'reset_nickname' then
      update public.accounts set nickname = null, nickname_hidden = false where uid = p_target;
      v_kinds := array['nickname'];
    when 'suspend' then
      update public.accounts set suspended = true where uid = p_target;
      return;
    when 'unsuspend' then
      update public.accounts set suspended = false where uid = p_target;
      return;
    else
      raise exception 'invalid action';
  end case;
  update public.reports set resolved_at = now() where target = p_target and kind = any(v_kinds) and resolved_at is null;
  -- 남은 가림이 없으면 묶음을 푼다.
  update public.accounts set moderation_hold = false
   where uid = p_target and not (photo_hidden or nickname_hidden or cuppong_hidden);
end;
$$;
revoke execute on function public.admin_resolve(uuid, text) from public, anon;
grant execute on function public.admin_resolve(uuid, text) to authenticated;

-- ── 정지·차단을 따르는 방 규칙과, 묶인 계정의 닉네임 변경 금지 ────────────────────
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
  -- 신고로 가려진 계정은 관리자가 확인하기 전까지 닉네임을 바꿀 수 없다. 관리자가 비운 닉네임은 다시 정할 수 있다.
  if a.moderation_hold and a.nickname is not null then raise exception 'moderation hold'; end if;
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
  v_account boolean := not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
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
    if exists (select 1 from public.accounts a where a.uid = v_uid and a.suspended) then raise exception 'account suspended'; end if;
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
  if m.id is null or public.is_account(m.host_uid) is distinct from v_account
     or exists (select 1 from public.blocks b where (b.blocker = m.host_uid and b.blocked = v_uid)
                                               or (b.blocker = v_uid and b.blocked = m.host_uid)) then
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

create or replace function public.matches_account_seat()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  if public.is_account(new.host_uid) then
    if exists (select 1 from public.accounts a where a.uid = new.host_uid and a.suspended) then raise exception 'account suspended'; end if;
    v_name := public.account_display_name(new.host_uid);
    if v_name is null then raise exception 'nickname required'; end if;
    new.host_name := v_name;
  end if;
  return new;
end;
$$;
revoke execute on function public.join_match(text, text, text, integer, text) from public, anon;
grant execute on function public.join_match(text, text, text, integer, text) to authenticated;

-- ── 계정 삭제 준비(delete-account 함수가 서비스 역할로 부른다) ─────────────────────
-- 끝난 판은 상대 전적에 남도록 좌석을 대리 계정 "탈퇴한 사용자"로 바꾸고, 진행 중 시간 경기는 지우는 사람의 패로 끝낸다.
-- 끝난 까닭은 예전 빌드가 읽을 수 있는 기존 값 away를 쓴다.
create or replace function public.prepare_account_deletion(p_uid uuid, p_ghost uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_uid is null or p_ghost is null or p_uid = p_ghost then raise exception 'invalid deletion'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_uid::text, 0));
  perform set_config('yacht.transfer', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches m
     set status = 'finished',
         winner_seat = case when m.host_uid = p_uid then 1 else 0 end,
         end_reason = 'away',
         clock = m.clock || jsonb_build_object('end', jsonb_build_object('reason', 'away', 'winner', case when m.host_uid = p_uid then 1 else 0 end), 'deadline', null)
   where m.status = 'playing' and m.clock is not null and p_uid in (m.host_uid, m.guest_uid);
  delete from public.matches where host_uid = p_uid and status = 'waiting';
  update public.matches set host_uid = p_ghost, host_name = '탈퇴한 사용자', host_player = null where host_uid = p_uid;
  update public.matches set guest_uid = p_ghost, guest_name = '탈퇴한 사용자', guest_player = null where guest_uid = p_uid;
  -- 예전 익명 uid로 둔 좌석에 남은 내 Game Center 식별자도 지운다. 남겨 두면 연결을 지운 뒤 누구나 그 식별자를 이어 그 판을 읽는다.
  update public.matches set host_player = null where host_player in (select player from public.profiles where uid = p_uid);
  update public.matches set guest_player = null where guest_player in (select player from public.profiles where uid = p_uid);
  perform set_config('yacht.clock', 'off', true);
  perform set_config('yacht.transfer', 'off', true);
  delete from public.profiles where uid = p_uid;
  delete from public.cuppong_designs where owner_uid = p_uid;
  delete from public.device_tokens where uid = p_uid;
  delete from public.blocks where blocker = p_uid or blocked = p_uid;
  delete from public.reports where reporter = p_uid or target = p_uid;
  delete from public.account_photos where uid = p_uid;
end;
$$;
revoke execute on function public.prepare_account_deletion(uuid, uuid) from public, anon, authenticated;
grant execute on function public.prepare_account_deletion(uuid, uuid) to service_role;

-- 푸시 토큰은 기기의 것이므로, 다른 계정이 이 기기에서 로그인하면 토큰의 주인을 그 계정으로 바꾼다.
-- RLS로 직접 upsert하면 남의 행을 고칠 수 없어 실패하고, 로그아웃한 기기에 예전 계정의 푸시가 계속 간다.
create or replace function public.register_device_token(p_token text, p_platform text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  if p_token is null or char_length(p_token) not between 1 and 200 or p_platform is null or char_length(p_platform) > 20 then
    raise exception 'invalid token';
  end if;
  insert into public.device_tokens(uid, token, platform, updated_at) values (v_uid, p_token, p_platform, now())
  on conflict (token) do update set uid = excluded.uid, platform = excluded.platform, updated_at = excluded.updated_at;
end;
$$;
revoke execute on function public.register_device_token(text, text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;
