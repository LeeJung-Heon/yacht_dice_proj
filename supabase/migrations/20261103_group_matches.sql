-- P18b: 요트 3–4좌석 판. 판은 지금의 matches 한 행에 두고 좌석 수·좌석별 계정·표시 정보를 더한다.
-- 2좌석 판(방 코드 join_match, 18a start_room의 2인)은 행·시계·가위바위보 JSON 모양을 그대로 둔다:
-- 빌드 18의 MatchClock·OpeningStatus 디코더가 2칸이 아니면 거절하기 때문이다.

-- ── 좌석 열 ──────────────────────────────────────────────────────────────────
alter table public.matches add column seat_count smallint not null default 2
  constraint matches_seat_count_check check (seat_count between 2 and 4);
-- 좌석 번호 순서의 사람 계정. 컴퓨터 좌석은 null이다. 2좌석 판은 null(host·guest 열을 쓴다).
alter table public.matches add column seat_uids uuid[];
-- 서버만 쓰는 좌석 표시 정보: [{seat, uid, name, avatarStyle, bot, dropped, rank, ...}]. 2좌석 판은 null.
alter table public.matches add column seats jsonb;

alter table public.matches drop constraint if exists matches_winner_seat_check;
alter table public.matches add constraint matches_winner_seat_check
  check (winner_seat is null or winner_seat between 0 and seat_count - 1);
alter table public.matches drop constraint if exists matches_turn_seat_check;
alter table public.matches add constraint matches_turn_seat_check
  check (turn_seat is null or turn_seat between 0 and seat_count - 1) not valid;
alter table public.stake_holds drop constraint if exists stake_holds_seat_check;
alter table public.stake_holds add constraint stake_holds_seat_check check (seat between 0 and 3);
alter table public.match_reports drop constraint if exists match_reports_seat_check;
alter table public.match_reports add constraint match_reports_seat_check check (seat between 0 and 3);
alter table public.match_rps drop constraint if exists match_rps_seat_check;
alter table public.match_rps add constraint match_rps_seat_check check (seat between 0 and 3);
alter table public.match_presence drop constraint if exists match_presence_seat_check;
alter table public.match_presence add constraint match_presence_seat_check check (seat between 0 and 3);

-- 좌석 열은 서버(start_room·시계)만 쓴다. 앱이 넣거나 바꾸면 남의 판에 앉거나 좌석 수를 바꿀 수 있다.
-- 부른 역할을 봐야 하므로 SECURITY DEFINER로 두지 않는다.
create or replace function public.matches_guard_group_seats()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated'
     and ((tg_op = 'INSERT' and (new.seat_count <> 2 or new.seat_uids is not null or new.seats is not null))
          or (tg_op = 'UPDATE' and (new.seat_count is distinct from old.seat_count or new.seat_uids is distinct from old.seat_uids
                                    or new.seats is distinct from old.seats))) then
    raise exception 'seats are fixed';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_group_seats() from public, anon, authenticated;
create trigger matches_guard_group_seats before insert or update of seat_count, seat_uids, seats on public.matches
  for each row execute function public.matches_guard_group_seats();

-- 행 하나에서 그 계정의 좌석을 찾는다. 2좌석은 방장 0·손님 1, N좌석은 seat_uids의 자리다.
create or replace function public.seat_in(m public.matches, p_uid uuid)
returns integer language sql immutable set search_path = '' as $$
  select case when p_uid is null then null
              when m.seat_count > 2 then array_position(m.seat_uids, p_uid) - 1
              when p_uid = m.host_uid then 0
              when p_uid = m.guest_uid then 1 end;
$$;
revoke execute on function public.seat_in(public.matches, uuid) from public, anon, authenticated;

create or replace function public.match_seat_of(p_match uuid, p_uid uuid)
returns smallint language sql stable security definer set search_path = '' as $$
  select public.seat_in(m, p_uid)::smallint from public.matches m where m.id = p_match;
$$;
revoke execute on function public.match_seat_of(uuid, uuid) from public, anon, authenticated;

create or replace function public.is_match_member(p_match uuid, p_uid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select public.seat_in(m, p_uid) is not null from public.matches m where m.id = p_match), false);
$$;
revoke execute on function public.is_match_member(uuid, uuid) from public, anon, authenticated;

-- ── 읽기·쓰기 권한 ─────────────────────────────────────────────────────────────
-- 셋째·넷째 좌석의 사람도 판을 읽고 수를 쓰며 그 판의 Realtime 토픽을 주고받는다.
drop policy if exists matches_select_members on public.matches;
create policy matches_select_members on public.matches for select to authenticated
  using ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid or (select auth.uid()) = any(seat_uids));
drop policy if exists matches_update_members on public.matches;
create policy matches_update_members on public.matches for update to authenticated
  using ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid or (select auth.uid()) = any(seat_uids))
  with check ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid or (select auth.uid()) = any(seat_uids));

drop policy if exists "participants receive match broadcasts" on realtime.messages;
create policy "participants receive match broadcasts" on realtime.messages
  for select to authenticated
  using (
    realtime.messages.extension in ('broadcast', 'presence')
    and exists (
      select 1 from public.matches m
      where 'match:' || m.id::text = (select realtime.topic())
        and ((select auth.uid()) in (m.host_uid, m.guest_uid) or (select auth.uid()) = any(m.seat_uids))));
drop policy if exists "participants send broadcast and presence" on realtime.messages;
create policy "participants send broadcast and presence" on realtime.messages
  for insert to authenticated
  with check (
    realtime.messages.extension in ('broadcast', 'presence')
    and exists (
      select 1 from public.matches m
      where 'match:' || m.id::text = (select realtime.topic())
        and ((select auth.uid()) in (m.host_uid, m.guest_uid) or (select auth.uid()) = any(m.seat_uids))));

-- ── 한 사람 한 경기 ────────────────────────────────────────────────────────────
-- 셋째·넷째 좌석의 사람도 다른 판을 함께 두지 못한다.
create or replace function public.ensure_match_available(p_uids uuid[], p_exclude uuid default null, p_self uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare person uuid;
begin
  for person in select distinct u from unnest(p_uids) as ids(u) where u is not null order by u loop
    perform pg_advisory_xact_lock(hashtextextended(person::text, 0));
  end loop;
  if exists (select 1 from public.matches m
              where m.status = 'playing' and m.clock is not null
                and (p_exclude is null or m.id <> p_exclude)
                and (m.host_uid = any(p_uids) or m.guest_uid = any(p_uids) or m.seat_uids && p_uids)) then
    -- 바쁜 쪽이 방을 연 사람뿐이면 들어오는 사람에게는 그 방이 없는 것과 같다.
    if p_self is not null and not exists (select 1 from public.matches m
              where m.status = 'playing' and m.clock is not null
                and (p_exclude is null or m.id <> p_exclude)
                and (m.host_uid = p_self or m.guest_uid = p_self or p_self = any(m.seat_uids))) then
      raise exception 'room not found';
    end if;
    raise exception 'match in progress';
  end if;
end;
$$;
revoke execute on function public.ensure_match_available(uuid[], uuid, uuid) from public, anon, authenticated;

create or replace function public.matches_guard_active()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if current_setting('yacht.transfer', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    perform public.ensure_match_available(array[new.host_uid, new.guest_uid] || coalesce(new.seat_uids, '{}'::uuid[]), new.id);
  elsif (new.status = 'playing' and old.status <> 'playing')
        or (new.guest_uid is not null and new.guest_uid is distinct from old.guest_uid) then
    perform public.ensure_match_available(array[new.host_uid, new.guest_uid] || coalesce(new.seat_uids, '{}'::uuid[]), new.id);
  end if;
  return new;
end;
$$;

-- ── 처음 상태 ──────────────────────────────────────────────────────────────────
-- 2좌석은 지금의 리터럴 그대로, N좌석은 모두가 함께 내는 첫 판이다.
create or replace function public.opening_initial(p_seats integer)
returns jsonb language sql immutable set search_path = '' as $$
  select case when p_seats = 2 then '{"round":1,"thrown":[false,false]}'::jsonb
    else jsonb_build_object(
      'round', 1,
      'active', (select jsonb_agg(s order by s) from generate_series(0, p_seats - 1) s),
      'thrown', (select jsonb_agg(false) from generate_series(1, p_seats))) end;
$$;
revoke execute on function public.opening_initial(integer) from public, anon;
-- 판 보호 트리거(matches_guard_opening)가 앱의 역할로 부른다.
grant execute on function public.opening_initial(integer) to authenticated;

create or replace function public.matches_guard_opening()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if (new.opening is not null and new.opening <> public.opening_initial(new.seat_count))
       or new.log ? 'opening' then
      raise exception 'opening is fixed';
    end if;
  elsif (new.opening is distinct from old.opening
         or new.log -> 'opening' is distinct from old.log -> 'opening')
        and current_setting('yacht.opening', true) is distinct from 'on' then
    raise exception 'opening is fixed';
  end if;
  return new;
end;
$$;

-- N좌석 시계: 배열이 좌석 수만큼이고 dropped(빠짐)·bots(컴퓨터)·dropReasons를 더한다. 컴퓨터는 늘 접속 중이다.
create or replace function public.clock_initial(p_bots boolean[])
returns jsonb language sql immutable set search_path = '' as $$
  with seats as (select s, p_bots[s + 1] as bot from generate_series(0, array_length(p_bots, 1) - 1) s)
  select jsonb_build_object(
    'phase', 'opening', 'actors', '[]'::jsonb, 'limitMs', 8000, 'deadline', null, 'leftMs', null, 'turnMissed', false,
    'misses', (select jsonb_agg(0 order by s) from seats),
    'present', (select jsonb_agg(bot order by s) from seats),
    'seen', (select jsonb_agg(null::text order by s) from seats),
    'awayUsedMs', (select jsonb_agg(0 order by s) from seats),
    'awaySince', (select jsonb_agg(null::text order by s) from seats),
    'started', false, 'end', null,
    'dropped', (select jsonb_agg(false order by s) from seats),
    'bots', (select jsonb_agg(bot order by s) from seats),
    'dropReasons', (select jsonb_agg(null::text order by s) from seats));
$$;
revoke execute on function public.clock_initial(boolean[]) from public, anon, authenticated;

-- N좌석 판의 방장 판돈은 start_room이 좌석마다 묶는다(방장이 좌석 0이 아닐 수 있다).
create or replace function public.matches_stake_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null and new.seat_count = 2 then
    if not public.is_account(new.host_uid) then raise exception 'account required'; end if;
    perform public.stake_take(new.id, 0::smallint, new.host_uid, new.stake);
  end if;
  return null;
end;
$$;

-- ── 방 만들기와 시작 ───────────────────────────────────────────────────────────
create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or p_stake not in (10000, 50000, 100000, 500000) then raise exception 'invalid stake'; end if;
  -- 18b는 요트만 2–4인이다. 18c(4인 토너먼트)가 활쏘기·오목·알까기의 4인을 더한다.
  if p_capacity is null or p_capacity not between 2 and (case when p_game = 'yacht' then 4 else 2 end) then
    raise exception 'invalid capacity';
  end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.room_leave_others(v_uid, null);
  if p_password is not null then v_salt := gen_random_uuid()::text; end if;
  insert into public.rooms(game, title, capacity, stake, password_salt, password_hash, host_uid)
  values (p_game, v_title, p_capacity, p_stake, v_salt,
          case when p_password is null then null else public.room_password_hash(v_salt, p_password) end, v_uid)
  returning id into v_id;
  insert into public.room_seats(room_id, seat, uid) values (v_id, 0, v_uid);
  return v_id;
end;
$$;

create or replace function public.bot_name(p_level text)
returns text language sql immutable set search_path = '' as $$
  select '컴퓨터 (' || case p_level when 'easy' then '쉬움' when 'hard' then '어려움' else '보통' end || ')';
$$;
revoke execute on function public.bot_name(text) from public, anon, authenticated;

-- 방장이 시작한다. 사람이 모두 준비·접속 중이고 자리가 다 차야 하며, 판돈은 이 순간 사람마다 묶인다.
-- 첫 로그는 게임마다 규칙 버전이 달라 방장의 앱이 지금처럼 만들어 보낸다. 컴퓨터가 앉은 2인 방과 사람이 하나인
-- N인 방은 방장 기기의 로컬 컴퓨터 판으로 열고 돈은 오가지 않는다. 사람이 둘 이상인 요트 3–4인 방은 컴퓨터가
-- 앉아 있어도 온라인 판을 열고, 컴퓨터 좌석은 판돈을 묶지 않는다.
create or replace function public.start_room(p_room uuid, p_log jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.rooms := public.require_room_host(p_room);
  v_guest uuid; v_bot text; v_filled integer; m public.matches; v_code text;
  v_humans integer; v_uids uuid[]; v_seats jsonb; v_bots boolean[]; v_actors jsonb; v_human record;
begin
  select count(*) into v_filled from public.room_seats where room_id = p_room;
  if v_filled < r.capacity or exists (
       select 1 from public.room_seats s where s.room_id = p_room and s.uid is not null and s.uid <> r.host_uid
          and (not s.ready or s.seen_at <= now() - interval '30 seconds')) then
    raise exception 'not ready';
  end if;
  update public.room_seats set seen_at = now() where room_id = p_room and uid = r.host_uid;
  -- 시작한 방의 초대는 무효다. 판이 끝나 대기로 돌아와도 옛 초대가 되살아나지 않는다.
  delete from public.room_invites where room_id = p_room;
  select count(*) into v_humans from public.room_seats where room_id = p_room and uid is not null;
  select s.bot_level into v_bot from public.room_seats s where s.room_id = p_room and s.uid is null order by s.seat limit 1;
  if r.capacity = 2 and v_bot is not null then
    update public.rooms set status = 'playing', current_match = null where id = p_room;
    return jsonb_build_object('kind', 'bot', 'level', v_bot);
  end if;
  if r.capacity > 2 and v_humans = 1 then
    update public.rooms set status = 'playing', current_match = null where id = p_room;
    return jsonb_build_object('kind', 'bot', 'level', v_bot,
      'bots', (select jsonb_agg(bot_level order by seat) from public.room_seats where room_id = p_room and uid is null));
  end if;

  if r.capacity = 2 then
    select s.uid into v_guest from public.room_seats s where s.room_id = p_room and s.uid <> r.host_uid order by s.seat limit 1;
    perform public.ensure_match_available(array[r.host_uid, v_guest], null, null);
  else
    select array_agg(uid order by seat), array_agg(uid is null order by seat),
           jsonb_agg(jsonb_build_object(
             'seat', seat, 'uid', uid,
             'name', case when uid is null then public.bot_name(bot_level) else public.account_display_name(uid) end,
             'avatarStyle', (select a.avatar_style from public.accounts a where a.uid = room_seats.uid),
             'bot', bot_level, 'dropped', false, 'rank', null) order by seat),
           jsonb_agg(seat order by seat) filter (where uid is not null)
      into v_uids, v_bots, v_seats, v_actors
      from public.room_seats where room_id = p_room;
    perform public.ensure_match_available(v_uids, null, null);
  end if;
  -- 예전 방 코드로 열어 둔 대기 판이 있으면 한 사람 한 대기 판 규칙에 걸리므로 먼저 닫는다(묶인 판돈은 풀린다).
  delete from public.matches where host_uid = r.host_uid and status = 'waiting';
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count, seat_uids, seats)
      values (v_code, r.host_uid, public.account_display_name(r.host_uid), r.game, p_log,
              public.opening_initial(r.capacity), r.stake, p_room, r.capacity, v_uids, v_seats)
      returning * into m;
      exit;
    exception when unique_violation then
      if sqlerrm not like '%code%' then raise; end if;
    end;
  end loop;
  perform set_config('yacht.clock', 'on', true);
  if r.capacity = 2 then
    perform public.stake_take(m.id, 1::smallint, v_guest, r.stake);
    update public.matches
       set clock = public.clock_step(null,
             '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock',
           guest_uid = v_guest, guest_name = public.account_display_name(v_guest), status = 'playing'
     where id = m.id
     returning * into m;
  else
    for v_human in select seat, uid from public.room_seats where room_id = p_room and uid is not null order by seat loop
      perform public.stake_take(m.id, v_human.seat, v_human.uid, r.stake);
    end loop;
    update public.matches
       set clock = public.clock_step(public.clock_initial(v_bots),
             jsonb_build_object('type', 'step', 'phase', 'opening', 'actors', v_actors, 'limitMs', 8000, 'started', false), now()) -> 'clock',
           status = 'playing'
     where id = m.id
     returning * into m;
  end if;
  perform set_config('yacht.clock', 'off', true);
  update public.rooms set status = 'playing', current_match = m.id where id = p_room;
  return jsonb_build_object('kind', 'match', 'match', to_jsonb(m));
end;
$$;
revoke execute on function public.start_room(uuid, jsonb) from public, anon;
grant execute on function public.start_room(uuid, jsonb) to authenticated;
