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
-- N좌석 판에는 손님 칸이 없다. 앱이 채우면 앉지 않은 사람이 판을 읽고 그 사람의 다른 판이 막히므로 함께 막는다.
-- 부른 역할을 봐야 하므로 SECURITY DEFINER로 두지 않는다.
create or replace function public.matches_guard_group_seats()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated'
     and ((tg_op = 'INSERT' and (new.seat_count <> 2 or new.seat_uids is not null or new.seats is not null))
          or (tg_op = 'UPDATE' and (new.seat_count is distinct from old.seat_count or new.seat_uids is distinct from old.seat_uids
                                    or new.seats is distinct from old.seats
                                    or (old.seat_count > 2 and (new.guest_uid is distinct from old.guest_uid
                                        or new.guest_name is distinct from old.guest_name
                                        or new.guest_player is distinct from old.guest_player))))) then
    raise exception 'seats are fixed';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_group_seats() from public, anon, authenticated;
create trigger matches_guard_group_seats
  before insert or update of seat_count, seat_uids, seats, guest_uid, guest_name, guest_player on public.matches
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
-- 읽기는 빠진 사람도 지금처럼 하지만, 보내기는 N좌석 판의 빠지지 않은 좌석만 한다. 빠진 사람(방장 포함)이 보낸
-- 수·반응이 남은 사람들의 판에 섞이지 않게 한다. 2좌석 판은 지금처럼 방장과 손님이 보낸다.
drop policy if exists "participants send broadcast and presence" on realtime.messages;
create policy "participants send broadcast and presence" on realtime.messages
  for insert to authenticated
  with check (
    realtime.messages.extension in ('broadcast', 'presence')
    and exists (
      select 1 from public.matches m
      where 'match:' || m.id::text = (select realtime.topic())
        and case when m.seat_count > 2
                 then coalesce(not (m.seats -> (array_position(m.seat_uids, (select auth.uid())) - 1) ->> 'dropped')::boolean, false)
                 else (select auth.uid()) in (m.host_uid, m.guest_uid) end));

-- ── 한 사람 한 경기 ────────────────────────────────────────────────────────────
-- 이 판이 그 사람들 가운데 누군가를 붙잡고 있는가. N좌석 판은 빠지지 않은 좌석만 센다(빠진 방장도 host_uid로 세지
-- 않는다). 2좌석 판은 방장과 손님이다.
create or replace function public.match_holds(m public.matches, p_uids uuid[])
returns boolean language sql immutable set search_path = '' as $$
  select case when m.seat_count > 2 then exists (
           select 1 from unnest(m.seat_uids) with ordinality as u(uid, i)
            where u.uid = any(p_uids) and not coalesce((m.seats -> (u.i::integer - 1) ->> 'dropped')::boolean, false))
         else coalesce(m.host_uid = any(p_uids) or m.guest_uid = any(p_uids), false) end;
$$;
revoke execute on function public.match_holds(public.matches, uuid[]) from public, anon, authenticated;

-- 셋째·넷째 좌석의 사람도 다른 판을 함께 두지 못한다. N좌석 판에서 빠진 사람은 다른 판을 연다.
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
                and (m.host_uid = any(p_uids) or m.guest_uid = any(p_uids) or m.seat_uids && p_uids)
                and public.match_holds(m, p_uids)) then
    -- 바쁜 쪽이 방을 연 사람뿐이면 들어오는 사람에게는 그 방이 없는 것과 같다.
    if p_self is not null and not exists (select 1 from public.matches m
              where m.status = 'playing' and m.clock is not null
                and (p_exclude is null or m.id <> p_exclude)
                and (m.host_uid = p_self or m.guest_uid = p_self or p_self = any(m.seat_uids))
                and public.match_holds(m, array[p_self])) then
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
-- 첫 로그는 게임마다 규칙 버전이 달라 방장의 앱이 지금처럼 만들어 보낸다(온라인 3–4좌석 판은 playerCount가 방 인원과
-- 같아야 한다). 컴퓨터가 앉은 2인 방과 사람이 하나인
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
    -- 앱은 첫 로그의 playerCount로 좌석을 재생한다. 방 인원과 다르면 아무도 두지 못하는 판이 열린다.
    if p_log -> 'playerCount' is distinct from to_jsonb(r.capacity::integer) then raise exception 'log seats mismatch'; end if;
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
  if r.capacity > 2 then
    -- 컴퓨터는 첫 판의 손을 바로 낸다.
    perform public.group_rps_settle(m.id, now());
    select * into m from public.matches where id = m.id;
  end if;
  update public.rooms set status = 'playing', current_match = m.id where id = p_room;
  return jsonb_build_object('kind', 'match', 'match', to_jsonb(m));
end;
$$;
revoke execute on function public.start_room(uuid, jsonb) from public, anon;
grant execute on function public.start_room(uuid, jsonb) to authenticated;

-- ── 여럿이 함께 내는 가위바위보 ───────────────────────────────────────────────
-- opening: {round, active, thrown(n), lastHands(n, 직전 판의 공개 손), redo("allSame"|"allThree"|null), chooser}
-- 선공이 정해지면 firstSeat·seed·direction(1 시계 방향 = 좌석 번호가 커지는 쪽, -1 반시계)이 붙는다.

-- 컴퓨터의 손은 서버가 무작위로 정한다. 시험은 데이터베이스 설정 yacht.bot_hands('좌석:판마다의 손'을 쉼표로,
-- 예 '3:012')로 고정한다.
create or replace function public.group_bot_hand(p_round integer, p_seat integer)
returns smallint language plpgsql volatile set search_path = '' as $$
declare v_spec text := current_setting('yacht.bot_hands', true); v_part text; v_hands text;
begin
  if v_spec is not null and v_spec <> '' then
    foreach v_part in array string_to_array(v_spec, ',') loop
      if split_part(v_part, ':', 1) = p_seat::text then
        v_hands := split_part(v_part, ':', 2);
        if char_length(v_hands) >= p_round then return substr(v_hands, p_round, 1)::smallint; end if;
      end if;
    end loop;
  end if;
  return floor(random() * 3)::smallint;
end;
$$;
revoke execute on function public.group_bot_hand(integer, integer) from public, anon, authenticated;

-- 이긴 손: a가 b를 이기면 (a - b + 3) % 3 = 1 이다(바위 0, 보 1, 가위 2).
create or replace function public.rps_beats(p_a integer, p_b integer)
returns boolean language sql immutable set search_path = '' as $$ select (p_a - p_b + 3) % 3 = 1 $$;
revoke execute on function public.rps_beats(integer, integer) from public, anon, authenticated;

-- 이번 판에 아직 안 낸 컴퓨터의 손을 넣고, 모두 냈으면 판정한다. 다시 내는 판에서도 컴퓨터는 바로 낸다.
-- 한 사람이 남으면 chooser를 정하고, 그 사람이 컴퓨터면 시계 방향으로 바로 고른다. 행은 부른 쪽이 잠갔다.
create or replace function public.group_rps_settle(p_match uuid, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  m public.matches; o jsonb; v_round integer; v_active integer[]; v_bots jsonb; s integer; n integer;
  v_hands integer[]; v_distinct integer; v_win integer; v_winners integer[]; v_last jsonb; v_guard integer := 0;
begin
  select * into m from public.matches where id = p_match;
  o := m.opening; n := m.seat_count; v_bots := m.clock -> 'bots';
  loop
    v_guard := v_guard + 1;
    exit when v_guard > 50 or o ? 'chooser' or o ? 'firstSeat';
    v_round := (o ->> 'round')::integer;
    select array_agg(value::integer order by value::integer) into v_active from jsonb_array_elements_text(o -> 'active');
    foreach s in array v_active loop
      if (v_bots ->> s)::boolean and not (o -> 'thrown' ->> s)::boolean then
        insert into public.match_rps(match_id, round, seat, hand) values (p_match, v_round, s, public.group_bot_hand(v_round, s))
          on conflict do nothing;
        o := jsonb_set(o, array['thrown', s::text], 'true'::jsonb);
      end if;
    end loop;
    exit when exists (select 1 from unnest(v_active) a where not (o -> 'thrown' ->> a)::boolean);
    select array_agg(hand::integer order by seat) into v_hands from public.match_rps
     where match_id = p_match and round = v_round and seat = any(v_active);
    select count(distinct h) into v_distinct from unnest(v_hands) h;
    select jsonb_agg((select r.hand from public.match_rps r where r.match_id = p_match and r.round = v_round
                       and r.seat = g and g = any(v_active)) order by g)
      into v_last from generate_series(0, n - 1) g;
    o := o || jsonb_build_object('lastHands', v_last);
    if v_distinct <> 2 then
      o := o || jsonb_build_object('round', v_round + 1, 'redo', case when v_distinct = 1 then 'allSame' else 'allThree' end,
        'thrown', (select jsonb_agg(false) from generate_series(1, n)));
    else
      select h into v_win from unnest(v_hands) h
       where exists (select 1 from unnest(v_hands) h2 where public.rps_beats(h, h2)) limit 1;
      select array_agg(r.seat::integer order by r.seat) into v_winners from public.match_rps r
       where r.match_id = p_match and r.round = v_round and r.seat = any(v_active) and r.hand = v_win;
      if array_length(v_winners, 1) = 1 then
        o := o || jsonb_build_object('redo', null, 'chooser', v_winners[1]);
      else
        o := o || jsonb_build_object('round', v_round + 1, 'redo', null, 'active', to_jsonb(v_winners),
          'thrown', (select jsonb_agg(false) from generate_series(1, n)));
      end if;
    end if;
  end loop;
  perform set_config('yacht.opening', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches set opening = o, clock = public.opening_clock(m.clock, o, m.game, p_now) where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  if o ? 'chooser' and not o ? 'firstSeat' and (v_bots ->> (o ->> 'chooser')::integer)::boolean then
    return public.group_rps_choose(p_match, true, (o ->> 'chooser')::smallint, p_now);
  end if;
  return o;
end;
$$;
revoke execute on function public.group_rps_settle(uuid, timestamptz) from public, anon, authenticated;

create or replace function public.group_rps_throw(p_match uuid, p_hand smallint, p_seat smallint, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_round integer;
begin
  if p_hand is null or p_hand not in (0, 1, 2) then raise exception 'invalid hand'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if m.status <> 'playing' or m.opening is null then raise exception 'opening unavailable'; end if;
  if m.opening ? 'chooser' or m.opening ? 'firstSeat' then raise exception 'opening is decided'; end if;
  if p_seat is null or not m.opening -> 'active' @> to_jsonb(p_seat::integer) then raise exception 'not active'; end if;
  if (m.opening -> 'thrown' ->> p_seat::integer)::boolean then raise exception 'already thrown'; end if;
  v_round := (m.opening ->> 'round')::integer;
  insert into public.match_rps(match_id, round, seat, hand) values (p_match, v_round, p_seat, p_hand);
  perform set_config('yacht.opening', 'on', true);
  update public.matches set opening = jsonb_set(opening, array['thrown', p_seat::text], 'true'::jsonb) where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  return public.group_rps_settle(p_match, p_now);
end;
$$;
revoke execute on function public.group_rps_throw(uuid, smallint, smallint, timestamptz) from public, anon, authenticated;

create or replace function public.group_rps_choose(p_match uuid, p_clockwise boolean, p_seat smallint, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_seed bigint; v_dir integer; v_opening jsonb; v_chooser integer;
begin
  if p_clockwise is null then raise exception 'invalid choice'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if m.status <> 'playing' or m.opening is null then raise exception 'opening unavailable'; end if;
  if m.opening ? 'firstSeat' then raise exception 'opening is decided'; end if;
  v_chooser := (m.opening ->> 'chooser')::integer;
  if v_chooser is distinct from p_seat::integer then raise exception 'only winner can choose'; end if;
  v_dir := case when p_clockwise then 1 else -1 end;
  v_seed := floor(random() * 4294967296)::bigint;
  v_opening := m.opening || jsonb_build_object('firstSeat', v_chooser, 'seed', v_seed, 'direction', v_dir);
  perform set_config('yacht.opening', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = public.opening_clock(m.clock, v_opening, m.game, p_now), opening = v_opening,
         log = jsonb_set(log, '{opening}', jsonb_build_object('firstSeat', v_chooser, 'seed', v_seed, 'direction', v_dir)),
         turn_seat = v_chooser
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  return v_opening;
end;
$$;
revoke execute on function public.group_rps_choose(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

-- 가위바위보 시계: N좌석은 고를 사람(chooser) 또는 active 가운데 아직 안 낸 사람 좌석이 actors다(컴퓨터는 이미 냈다).
create or replace function public.opening_clock(p_clock jsonb, p_opening jsonb, p_game text, p_now timestamptz)
returns jsonb language plpgsql stable set search_path = '' as $$
declare actors jsonb; phase text := 'opening'; limit_ms integer := 8000;
begin
  if p_clock is null then return null; end if;
  if p_opening ->> 'firstSeat' is not null then
    actors := jsonb_build_array((p_opening ->> 'firstSeat')::integer);
    phase := 'play'; limit_ms := public.turn_limit_ms(p_game);
  elsif p_opening ->> 'winner' is not null then
    actors := jsonb_build_array((p_opening ->> 'winner')::integer);
  elsif p_opening ->> 'chooser' is not null then
    actors := jsonb_build_array((p_opening ->> 'chooser')::integer);
  elsif p_opening ? 'active' then
    select coalesce(jsonb_agg(a order by a), '[]'::jsonb) into actors
      from (select value::integer a from jsonb_array_elements_text(p_opening -> 'active')) x
     where not (p_opening -> 'thrown' ->> a)::boolean;
  else
    select coalesce(jsonb_agg(s order by s), '[]'::jsonb) into actors
      from generate_series(0, 1) s where not (p_opening -> 'thrown' ->> s)::boolean;
  end if;
  return public.clock_step(p_clock, jsonb_build_object('type', 'step', 'phase', phase,
    'actors', actors, 'limitMs', limit_ms, 'started', false), p_now) -> 'clock';
end;
$$;
revoke execute on function public.opening_clock(jsonb, jsonb, text, timestamptz) from public, anon, authenticated;

-- 공개 가위바위보 RPC는 본인 좌석을 구한 뒤 같은 서버 판정을 거친다. 2좌석은 지금 그대로다.
create or replace function public.rps_throw(p_match uuid, p_hand smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; previous_round integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if p_hand is null or p_hand not in (0, 1, 2) then raise exception 'invalid hand'; end if;
  if m.seat_count > 2 then
    if m.opening ? 'chooser' or m.opening ? 'firstSeat' then raise exception 'opening is decided'; end if;
    if not m.opening -> 'active' @> to_jsonb(s::integer) then raise exception 'not active'; end if;
    if (m.opening -> 'thrown' ->> s::integer)::boolean then raise exception 'already thrown'; end if;
    previous_round := (m.opening ->> 'round')::integer;
    perform public.clock_tick_as(p_match, now());
    select * into m from public.matches where id = p_match;
    if m.clock ->> 'end' is not null or m.opening ? 'chooser' or (m.opening ->> 'round')::integer <> previous_round
       or (m.opening -> 'thrown' ->> s::integer)::boolean then return m.opening; end if;
    return public.group_rps_throw(p_match, p_hand, s, now());
  end if;
  if m.opening ->> 'winner' is not null or m.opening ->> 'firstSeat' is not null then raise exception 'opening is decided'; end if;
  if (m.opening -> 'thrown' ->> s)::boolean then raise exception 'already thrown'; end if;
  previous_round := (m.opening ->> 'round')::integer;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  -- 이 요청 안에서 넣은 자동 손·선택을 중복 제출 예외로 롤백하지 않는다.
  if m.clock ->> 'end' is not null or m.opening ->> 'winner' is not null
     or (m.opening ->> 'round')::integer <> previous_round or (m.opening -> 'thrown' ->> s)::boolean then return m.opening; end if;
  return public.rps_throw_as(p_match, p_hand, s, now());
end;
$$;

-- 2좌석의 먼저·나중 고르기. N좌석은 rps_choose_direction을 쓴다.
create or replace function public.rps_choose(p_match uuid, p_first boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if m.seat_count > 2 then raise exception 'invalid choice'; end if;
  if p_first is null then raise exception 'invalid choice'; end if;
  if m.opening ->> 'firstSeat' is not null then raise exception 'opening is decided'; end if;
  if (m.opening ->> 'winner')::integer is distinct from s then raise exception 'only winner can choose'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  if m.clock ->> 'end' is not null or m.opening ->> 'firstSeat' is not null then return m.opening; end if;
  return public.rps_choose_as(p_match, p_first, s, now());
end;
$$;

-- N좌석에서 마지막에 남은 사람이 자기부터의 차례 방향을 고른다(참이면 시계 방향 = 좌석 번호가 커지는 쪽).
create or replace function public.rps_choose_direction(p_match uuid, p_clockwise boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if m.seat_count = 2 or p_clockwise is null then raise exception 'invalid choice'; end if;
  if m.opening ? 'firstSeat' then raise exception 'opening is decided'; end if;
  if (m.opening ->> 'chooser')::integer is distinct from s::integer then raise exception 'only winner can choose'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  if m.clock ->> 'end' is not null or m.opening ? 'firstSeat' then return m.opening; end if;
  return public.group_rps_choose(p_match, p_clockwise, s, now());
end;
$$;
revoke execute on function public.rps_throw(uuid, smallint), public.rps_choose(uuid, boolean),
  public.rps_choose_direction(uuid, boolean) from public, anon;
grant execute on function public.rps_throw(uuid, smallint), public.rps_choose(uuid, boolean),
  public.rps_choose_direction(uuid, boolean) to authenticated;

-- 이미 행을 잠근 감싸개와 쓸기에서 쓰는 내부 판정이다. 마감이 지난 가위바위보는 접속 중인 사람의 손을 대신 내고,
-- 고를 사람이 고르지 않으면 2좌석은 "먼저", N좌석은 시계 방향으로 정한다.
create or replace function public.clock_tick_as(p_match uuid, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; result jsonb; c jsonb; expired jsonb; s integer; r integer; winner integer;
begin
  select * into m from public.matches where id = p_match for update;
  c := m.clock;
  if m.status = 'playing' and c is not null then
    result := public.clock_step(c, jsonb_build_object('type', 'tick', 'seen', public.clock_seen(p_match)), p_now);
    c := result -> 'clock'; expired := result -> 'expired';
    perform public.clock_store(p_match, c);
    if c ->> 'end' is null and jsonb_array_length(expired) > 0 then
      r := (m.opening ->> 'round')::integer;
      winner := coalesce((m.opening ->> 'winner')::integer, (m.opening ->> 'chooser')::integer);
      if winner is not null and m.seat_count > 2 then
        perform public.group_rps_choose(p_match, true, winner::smallint, p_now);
      elsif winner is not null then
        perform public.rps_choose_as(p_match, true, winner::smallint, p_now);
      else
        for s in select value::integer from jsonb_array_elements_text(expired) loop
          select * into m from public.matches where id = p_match;
          if m.seat_count > 2 then
            if m.status = 'playing' and (m.opening ->> 'round')::integer = r and not m.opening ? 'chooser'
               and m.opening -> 'active' @> to_jsonb(s) and not (m.opening -> 'thrown' ->> s)::boolean then
              perform public.group_rps_throw(p_match, floor(random() * 3)::smallint, s::smallint, p_now);
            end if;
          elsif m.status = 'playing' and (m.opening ->> 'round')::integer = r
             and m.opening ->> 'winner' is null and not (m.opening -> 'thrown' ->> s)::boolean then
            perform public.rps_throw_as(p_match, floor(random() * 3)::smallint, s::smallint, p_now);
          end if;
        end loop;
      end if;
      select * into m from public.matches where id = p_match;
      c := m.clock;
    end if;
  end if;
  select * into m from public.matches where id = p_match;
  return jsonb_build_object('clock', c, 'now', p_now, 'status', m.status,
    'winnerSeat', m.winner_seat, 'eventCount', m.event_count, 'revision', m.updated_at);
end;
$$;
revoke execute on function public.clock_tick_as(uuid, timestamptz) from public, anon, authenticated;

-- ── N좌석 서버 시계와 빠짐 ─────────────────────────────────────────────────────
-- N좌석 판은 한 사람이 빠져도 끝나지 않는다. 빠진 좌석은 시계의 dropped·dropReasons, 좌석 정보의 dropped·rank·
-- dropReason, 로그의 drops([{seat, at}], at은 빠진 순간의 사건 수)에 남고, 그 좌석 차례였으면 방향대로 다음 남은
-- 좌석으로 넘어간다. 사람이 하나 남으면 그 사람이 1등으로 끝나고(last), 첫 수 전에 깨지거나 남은 사람이 모두
-- 자리를 비우면 무효(void)다. 2좌석 시계에는 dropped 키가 없고 지금 규칙(상대 승리로 끝)을 그대로 따른다.
alter table public.matches drop constraint if exists matches_end_reason_check;
alter table public.matches add constraint matches_end_reason_check
  check (end_reason in ('timeout', 'away', 'void', 'last'));

-- from 다음의 남은 좌석. 방향 1은 좌석 번호가 커지는 쪽(시계 방향), -1은 반대다. 컴퓨터는 빠지지 않으므로 남는다.
create or replace function public.group_next_seat(p_dropped jsonb, p_from integer, p_direction integer)
returns integer language sql immutable set search_path = '' as $$
  select ((p_from + p_direction * k) % x.n + x.n) % x.n
    from (select jsonb_array_length(p_dropped) as n) x, generate_series(1, x.n) k
   where not (p_dropped ->> (((p_from + p_direction * k) % x.n + x.n) % x.n))::boolean
   order by k limit 1;
$$;
revoke execute on function public.group_next_seat(jsonb, integer, integer) from public, anon;
grant execute on function public.group_next_seat(jsonb, integer, integer) to authenticated;

-- N좌석 시계에서 한 좌석을 뺀다. 표를 읽지 않는다. p_advance가 참이고 그 좌석 차례였으면 다음 남은 좌석의 차례로
-- 넘긴다(시각은 빠진 순간). 수를 둔 뒤의 늦음으로 빠질 때는 부른 쪽이 새 차례를 주므로 넘기지 않는다.
create or replace function public.clock_drop(p_clock jsonb, p_seat integer, p_reason text, p_direction integer,
                                             p_now timestamptz, p_advance boolean)
returns jsonb language plpgsql stable set search_path = '' set timezone = 'UTC' as $$
declare c jsonb := p_clock; n integer := jsonb_array_length(p_clock -> 'present'); remaining integer[]; nxt integer;
begin
  if c ->> 'end' is not null or (c -> 'dropped' ->> p_seat)::boolean then return c; end if;
  -- 첫 수 전에 깨진 판은 사람 수와 상관없이 무효다(P15의 무효와 같다).
  if not (c ->> 'started')::boolean then
    return c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
  end if;
  c := jsonb_set(c, array['dropped', p_seat::text], 'true'::jsonb);
  c := jsonb_set(c, array['dropReasons', p_seat::text], to_jsonb(p_reason));
  c := jsonb_set(c, array['awaySince', p_seat::text], 'null'::jsonb);
  select array_agg(s order by s) into remaining from generate_series(0, n - 1) s
   where not (c -> 'bots' ->> s)::boolean and not (c -> 'dropped' ->> s)::boolean;
  -- 컴퓨터는 세지 않는다. 사람이 하나 남으면 그 사람이 1등이다.
  if coalesce(array_length(remaining, 1), 0) <= 1 then
    return c || jsonb_build_object('end', jsonb_build_object('reason', 'last', 'winner', remaining[1]), 'deadline', null);
  end if;
  if p_advance and c -> 'actors' @> jsonb_build_array(p_seat) then
    nxt := public.group_next_seat(c -> 'dropped', p_seat, coalesce(p_direction, 1));
    c := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', c ->> 'phase', 'actors', jsonb_build_array(nxt),
      'limitMs', (c ->> 'limitMs')::integer), p_now) -> 'clock';
  end if;
  return c;
end;
$$;
revoke execute on function public.clock_drop(jsonb, integer, text, integer, timestamptz, boolean) from public, anon;
grant execute on function public.clock_drop(jsonb, integer, text, integer, timestamptz, boolean) to authenticated;

-- 시계 배열을 좌석 수만큼 돈다. N좌석(dropped 키가 있는 시계)은 결과에 이번에 빠진 좌석 drops를 더하고,
-- tick 사건의 direction으로 다음 차례를 고른다. 컴퓨터 좌석은 늘 접속 중이고 놓침을 세지 않으며, 컴퓨터 차례의
-- 마감이 지나면 마감만 늘린다. 그때 대신 둘 사람이 아무도 접속해 있지 않으면 남은 사람마다 자리 비움 몫을 쓰고,
-- 누구든 돌아오면 모두의 몫이 멈추며, 남은 사람의 몫이 모두 다하면 무효다.
create or replace function public.clock_step(p_clock jsonb, p_event jsonb, p_now timestamptz)
returns jsonb language plpgsql stable set search_path = '' set timezone = 'UTC' as $$
declare
  c jsonb := coalesce(p_clock, '{"phase":"opening","actors":[],"limitMs":8000,"deadline":null,"leftMs":null,"turnMissed":false,"misses":[0,0],"present":[false,false],"seen":[null,null],"awayUsedMs":[0,0],"awaySince":[null,null],"started":false,"end":null}'::jsonb);
  expired jsonb := '[]';
  drops jsonb := '[]';
  kind text := p_event ->> 'type';
  grp boolean;
  n integer;
  dir integer := coalesce((p_event ->> 'direction')::integer, 1);
  s integer; i integer; moved integer; actor integer; chosen_seat integer;
  on_screen boolean; was_present boolean;
  actors jsonb; deadline timestamptz; since_at timestamptz; seen_at timestamptz;
  next_at timestamptz; candidate timestamptz; chosen text;
  used bigint; left_ms bigint; missed integer; limit_ms integer;
begin
  grp := c ? 'dropped';
  n := jsonb_array_length(c -> 'present');
  if c ->> 'end' is not null then
    return jsonb_build_object('clock', c, 'expired', expired) || case when grp then jsonb_build_object('drops', drops) else '{}'::jsonb end;
  end if;
  if kind = 'presence' then
    s := (p_event ->> 'seat')::integer;
    on_screen := (p_event ->> 'present')::boolean;
    if s is null or s < 0 or s >= n or on_screen is null then raise exception 'invalid presence'; end if;
    was_present := (c -> 'present' ->> s)::boolean;
    c := jsonb_set(c, array['seen', s::text], to_jsonb(p_now));
    if was_present is distinct from on_screen then
      c := jsonb_set(c, array['present', s::text], to_jsonb(on_screen));
      if on_screen then
        since_at := (c -> 'awaySince' ->> s)::timestamptz;
        if since_at is not null then
          used := (c -> 'awayUsedMs' ->> s)::bigint + greatest(0, floor(extract(epoch from (p_now - since_at)) * 1000)::bigint);
          c := jsonb_set(c, array['awayUsedMs', s::text], to_jsonb(used));
          c := jsonb_set(c, array['awaySince', s::text], 'null');
        end if;
        -- 컴퓨터 차례에 모두 자리를 비워 함께 쓰던 몫은 누구든 돌아오면 모두 멈춘다. 돌아온 기기가 컴퓨터를 둔다.
        if grp and c ->> 'phase' = 'play' and coalesce((c -> 'bots' ->> (c -> 'actors' ->> 0)::integer)::boolean, false) then
          for i in 0..n - 1 loop
            since_at := (c -> 'awaySince' ->> i)::timestamptz;
            if since_at is not null then
              used := (c -> 'awayUsedMs' ->> i)::bigint + greatest(0, floor(extract(epoch from (p_now - since_at)) * 1000)::bigint);
              c := jsonb_set(c, array['awayUsedMs', i::text], to_jsonb(used));
              c := jsonb_set(c, array['awaySince', i::text], 'null');
            end if;
          end loop;
        end if;
        if c -> 'actors' @> jsonb_build_array(s) then
          -- 혼자 두는 차례는 가위바위보에서도 남은 시간을 이어 받는다. 마감 직전에 나갔다 돌아와 새 시간을 받지 못한다.
          if jsonb_array_length(c -> 'actors') = 1 then
            left_ms := coalesce((c ->> 'leftMs')::bigint, (c ->> 'limitMs')::bigint);
            c := c || jsonb_build_object('deadline', p_now + interval '1 millisecond' * left_ms, 'leftMs', null);
          elsif c ->> 'deadline' is null then
            c := c || jsonb_build_object('deadline', p_now + interval '1 millisecond' * (c ->> 'limitMs')::integer);
          end if;
        end if;
      elsif c -> 'actors' @> jsonb_build_array(s) then
        c := jsonb_set(c, array['awaySince', s::text], to_jsonb(p_now));
        if jsonb_array_length(c -> 'actors') = 1 then
          deadline := (c ->> 'deadline')::timestamptz;
          left_ms := greatest(0, floor(extract(epoch from (deadline - p_now)) * 1000)::bigint);
          c := c || jsonb_build_object('leftMs', left_ms, 'deadline', null);
        end if;
      end if;
    end if;
  elsif kind = 'step' then
    moved := (p_event ->> 'moved')::integer;
    if moved is not null and not (c ->> 'turnMissed')::boolean
       and not coalesce((c -> 'bots' ->> moved)::boolean, false) and not coalesce((c -> 'dropped' ->> moved)::boolean, false) then
      deadline := (c ->> 'deadline')::timestamptz;
      missed := case when deadline is not null and p_now <= deadline + interval '1500 milliseconds'
                     then 0 else (c -> 'misses' ->> moved)::integer + 1 end;
      c := jsonb_set(c, array['misses', moved::text], to_jsonb(missed));
      if missed >= 3 then
        if grp then
          c := public.clock_drop(c, moved, 'timeout', dir, p_now, false);
          if (c -> 'dropped' ->> moved)::boolean then drops := drops || jsonb_build_array(moved); end if;
          if c ->> 'end' is not null then
            return jsonb_build_object('clock', c, 'expired', expired, 'drops', drops);
          end if;
        else
          c := c || jsonb_build_object('end', jsonb_build_object('reason', 'timeout', 'winner', 1 - moved), 'deadline', null);
          return jsonb_build_object('clock', c, 'expired', expired);
        end if;
      end if;
    end if;
    actors := p_event -> 'actors';
    limit_ms := (p_event ->> 'limitMs')::integer;
    for s in 0..n - 1 loop
      since_at := (c -> 'awaySince' ->> s)::timestamptz;
      if since_at is not null and not actors @> jsonb_build_array(s) then
        used := (c -> 'awayUsedMs' ->> s)::bigint + greatest(0, floor(extract(epoch from (p_now - since_at)) * 1000)::bigint);
        c := jsonb_set(c, array['awayUsedMs', s::text], to_jsonb(used));
        c := jsonb_set(c, array['awaySince', s::text], 'null');
      end if;
    end loop;
    c := c || jsonb_build_object('phase', p_event ->> 'phase', 'actors', actors, 'limitMs', limit_ms,
      'turnMissed', false, 'deadline', null, 'leftMs', null,
      'started', (c ->> 'started')::boolean or coalesce((p_event ->> 'started')::boolean, false));
    for actor in select value::integer from jsonb_array_elements_text(actors) loop
      if (c -> 'present' ->> actor)::boolean then
        c := c || jsonb_build_object('deadline', p_now + interval '1 millisecond' * limit_ms);
      else
        if c -> 'awaySince' ->> actor is null then c := jsonb_set(c, array['awaySince', actor::text], to_jsonb(p_now)); end if;
        if jsonb_array_length(actors) = 1 then c := c || jsonb_build_object('leftMs', limit_ms); end if;
      end if;
    end loop;
  elsif kind = 'tick' then
    for s in 0..n - 1 loop
      seen_at := greatest((c -> 'seen' ->> s)::timestamptz, (p_event -> 'seen' ->> s)::timestamptz);
      c := jsonb_set(c, array['seen', s::text], coalesce(to_jsonb(seen_at), 'null'::jsonb));
    end loop;
    loop
      next_at := null; chosen := null; chosen_seat := null;
      -- 동시 사건은 나감 → 몫 소진 → 마감 순서다. 실제로 먼저인 사건이 언제나 우선이다.
      for s in 0..n - 1 loop
        if (c -> 'present' ->> s)::boolean and not coalesce((c -> 'bots' ->> s)::boolean, false)
           and not coalesce((c -> 'dropped' ->> s)::boolean, false) then
          candidate := (c -> 'seen' ->> s)::timestamptz + interval '25 seconds';
          if candidate <= p_now and (next_at is null or candidate < next_at) then
            next_at := candidate; chosen := 'absence'; chosen_seat := s;
          end if;
        end if;
      end loop;
      for s in 0..n - 1 loop
        candidate := (c -> 'awaySince' ->> s)::timestamptz
          + interval '1 millisecond' * greatest(0, 300000 - (c -> 'awayUsedMs' ->> s)::bigint);
        if candidate <= p_now and (next_at is null or candidate < next_at) then
          next_at := candidate; chosen := 'away'; chosen_seat := s;
        end if;
      end loop;
      candidate := (c ->> 'deadline')::timestamptz + interval '1500 milliseconds';
      if candidate <= p_now and (next_at is null or candidate < next_at) then next_at := candidate; chosen := 'deadline'; end if;
      exit when chosen is null;
      if chosen = 'absence' then
        c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', chosen_seat, 'present', false), next_at) -> 'clock';
      elsif chosen = 'away' then
        if grp then
          actor := (c -> 'actors' ->> 0)::integer;
          if c ->> 'phase' = 'play' and coalesce((c -> 'bots' ->> actor)::boolean, false) then
            -- 컴퓨터 차례에 함께 쓰던 몫이 다한 사람은 몫을 접는다. 접속해 있거나 몫이 남은 사람이 없으면 무효다.
            since_at := (c -> 'awaySince' ->> chosen_seat)::timestamptz;
            used := (c -> 'awayUsedMs' ->> chosen_seat)::bigint
              + greatest(0, floor(extract(epoch from (next_at - since_at)) * 1000)::bigint);
            c := jsonb_set(c, array['awayUsedMs', chosen_seat::text], to_jsonb(used));
            c := jsonb_set(c, array['awaySince', chosen_seat::text], 'null');
            if not exists (select 1 from generate_series(0, n - 1) o
                            where not (c -> 'bots' ->> o)::boolean and not (c -> 'dropped' ->> o)::boolean
                              and ((c -> 'present' ->> o)::boolean or c -> 'awaySince' ->> o is not null)) then
              c := c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
            end if;
          -- 다른 남은 사람이 접속해 있으면 몫을 다 쓴 사람만 빠진다. 아무도 없으면 무효다.
          elsif (c ->> 'started')::boolean and exists (
               select 1 from generate_series(0, n - 1) o
                where o <> chosen_seat and (c -> 'present' ->> o)::boolean
                  and not (c -> 'bots' ->> o)::boolean and not (c -> 'dropped' ->> o)::boolean) then
            c := public.clock_drop(c, chosen_seat, 'away', dir, next_at, true);
            drops := drops || jsonb_build_array(chosen_seat);
          else
            c := c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
          end if;
        elsif (c ->> 'started')::boolean and (c -> 'present' ->> (1 - chosen_seat))::boolean then
          c := c || jsonb_build_object('end', jsonb_build_object('reason', 'away', 'winner', 1 - chosen_seat), 'deadline', null);
        else
          c := c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
        end if;
      elsif c ->> 'phase' = 'opening' then
        for actor in select value::integer from jsonb_array_elements_text(c -> 'actors') loop
          if (c -> 'present' ->> actor)::boolean then expired := expired || jsonb_build_array(actor); end if;
        end loop;
        c := c || '{"deadline":null}'::jsonb;
      else
        actor := (c -> 'actors' ->> 0)::integer;
        if grp and (c -> 'bots' ->> actor)::boolean then
          -- 컴퓨터 차례는 운전 기기의 다음 쓰기를 기다리며 마감만 늘린다. 대신 둘 사람이 아무도 접속해 있지 않으면
          -- 이때부터 남은 사람마다 P15의 자리 비움 몫을 쓰고, 모두의 몫이 다하면 무효다(위 몫 소진).
          if not exists (select 1 from generate_series(0, n - 1) o
                          where (c -> 'present' ->> o)::boolean and not (c -> 'bots' ->> o)::boolean
                            and not (c -> 'dropped' ->> o)::boolean) then
            for i in 0..n - 1 loop
              if not (c -> 'bots' ->> i)::boolean and not (c -> 'dropped' ->> i)::boolean and c -> 'awaySince' ->> i is null then
                c := jsonb_set(c, array['awaySince', i::text], to_jsonb(next_at));
              end if;
            end loop;
          end if;
          c := c || jsonb_build_object('deadline',
            (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
        else
          missed := (c -> 'misses' ->> actor)::integer + 1;
          c := jsonb_set(c, array['misses', actor::text], to_jsonb(missed));
          c := c || jsonb_build_object('turnMissed', true,
            'deadline', (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
          if missed >= 3 then
            if grp then
              c := public.clock_drop(c, actor, 'timeout', dir, next_at, true);
              if (c -> 'dropped' ->> actor)::boolean then drops := drops || jsonb_build_array(actor); end if;
            else
              c := c || jsonb_build_object('end', jsonb_build_object('reason', 'timeout', 'winner', 1 - actor), 'deadline', null);
            end if;
          end if;
        end if;
      end if;
      exit when c ->> 'end' is not null;
    end loop;
  else
    raise exception 'invalid clock event';
  end if;
  return jsonb_build_object('clock', c, 'expired', expired) || case when grp then jsonb_build_object('drops', drops) else '{}'::jsonb end;
end;
$$;

-- 좌석 수만큼의 마지막 접속 소식. 2좌석은 지금과 같은 두 칸이다.
create or replace function public.clock_seen(p_match uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_agg((select p.seen_at from public.match_presence p where p.match_id = p_match and p.seat = s) order by s)
    from generate_series(0, coalesce((select m.seat_count from public.matches m where m.id = p_match), 2) - 1) s;
$$;
revoke execute on function public.clock_seen(uuid) from public, anon, authenticated;

-- 판 행 하나의 tick 사건. N좌석은 빠진 차례를 넘길 방향을 함께 준다.
create or replace function public.clock_tick_event(m public.matches)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('type', 'tick', 'seen', public.clock_seen(m.id))
    || case when m.seat_count > 2 then jsonb_build_object('direction', coalesce((m.opening ->> 'direction')::integer, 1))
            else '{}'::jsonb end;
$$;
revoke execute on function public.clock_tick_event(public.matches) from public, anon, authenticated;

-- 시계가 뺀 좌석을 판 행에 옮긴다(표를 쓰지 않고 고친 행을 돌려준다). 좌석 정보에 빠짐·순위·까닭을, 로그에
-- {seat, at}을 더하고, 차례가 넘어갔으면 turn_seat을 맞추며, 끝났으면 상태·승자·까닭과 남은 좌석의 순위를 채운다.
create or replace function public.group_drop_row(m public.matches, p_clock jsonb, p_drops jsonb, p_at integer)
returns public.matches language plpgsql stable set search_path = '' as $$
declare s integer; v_rank integer; v_winner integer; x record; reason text := p_clock -> 'end' ->> 'reason';
begin
  for s in select value::integer from jsonb_array_elements_text(coalesce(p_drops, '[]'::jsonb)) loop
    continue when (m.seats -> s ->> 'dropped')::boolean;
    -- 꼴찌부터 채운다: 빠지는 순간 아직 남아 있던 좌석 수(자기 포함)가 그 좌석의 순위다.
    select count(*) into v_rank from jsonb_array_elements(m.seats) e where not (e ->> 'dropped')::boolean;
    m.seats := jsonb_set(m.seats, array[s::text], (m.seats -> s)
      || jsonb_build_object('dropped', true, 'rank', v_rank, 'dropReason', p_clock -> 'dropReasons' -> s));
    m.log := jsonb_set(m.log, '{drops}', coalesce(m.log -> 'drops', '[]'::jsonb)
      || jsonb_build_array(jsonb_build_object('seat', s, 'at', p_at)));
  end loop;
  if reason = 'last' then
    v_winner := (p_clock -> 'end' ->> 'winner')::integer;
    m.seats := jsonb_set(m.seats, array[v_winner::text, 'rank'], '1'::jsonb);
    -- 남은 컴퓨터는 그 아래에 총점 순으로 선다(같으면 같은 순위).
    for x in select g as seat, 1 + rank() over (order by coalesce(m.totals[g + 1], 0) desc) as r
               from generate_series(0, m.seat_count - 1) g
              where g <> v_winner and not (m.seats -> g ->> 'dropped')::boolean loop
      m.seats := jsonb_set(m.seats, array[x.seat::text, 'rank'], to_jsonb(x.r));
    end loop;
  end if;
  m.clock := p_clock;
  if reason is not null then
    m.status := case when reason = 'void' then 'abandoned' else 'finished' end;
    m.winner_seat := (p_clock -> 'end' ->> 'winner')::smallint;
    m.end_reason := reason;
  elsif m.status = 'finished' then
    -- 앱이 끝낸 판: 남은 좌석의 순위를 총점으로 채우고, 승자는 사람 1등 가운데 가장 낮은 좌석이다.
    for x in select (e ->> 'seat')::integer as seat, (e ->> 'rank')::integer as r
               from jsonb_array_elements(public.group_ranking(m)) e loop
      m.seats := jsonb_set(m.seats, array[x.seat::text, 'rank'], to_jsonb(x.r));
    end loop;
    m.winner_seat := (public.group_winners(m))[1];
  elsif jsonb_array_length(coalesce(p_drops, '[]'::jsonb)) > 0 and p_clock ->> 'phase' = 'play'
        and jsonb_array_length(p_clock -> 'actors') = 1 then
    m.turn_seat := (p_clock -> 'actors' ->> 0)::smallint;
  end if;
  return m;
end;
$$;
revoke execute on function public.group_drop_row(public.matches, jsonb, jsonb, integer) from public, anon, authenticated;

-- clock_store에 이번에 빠진 좌석을 함께 넘긴다. 2좌석은 지금과 같게 쓴다.
create or replace function public.clock_store_drops(p_match uuid, p_clock jsonb, p_drops jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; reason text := p_clock -> 'end' ->> 'reason';
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or m.clock is null then return; end if;
  p_clock := public.clock_settle(p_clock, m.game, m.totals);
  -- 살아 있음만 바뀐 경우에는 matches를 쓰지 않아 브로드캐스트가 늘지 않는다.
  if (m.clock - 'seen') is not distinct from (p_clock - 'seen') then return; end if;
  perform set_config('yacht.clock', 'on', true);
  if m.seat_count > 2 then
    m := public.group_drop_row(m, p_clock, p_drops, m.event_count);
    update public.matches set clock = m.clock, status = m.status, winner_seat = m.winner_seat, end_reason = m.end_reason,
      seats = m.seats, log = m.log, turn_seat = m.turn_seat
      where id = p_match;
  else
    update public.matches set clock = p_clock,
      status = case when reason = 'void' then 'abandoned' when reason is not null then 'finished' else status end,
      winner_seat = case when reason is not null then (p_clock -> 'end' ->> 'winner')::smallint else winner_seat end,
      end_reason = reason
      where id = p_match;
  end if;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.clock_store_drops(uuid, jsonb, jsonb) from public, anon, authenticated;

create or replace function public.clock_store(p_match uuid, p_clock jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.clock_store_drops(p_match, p_clock, '[]'::jsonb);
end;
$$;
revoke execute on function public.clock_store(uuid, jsonb) from public, anon, authenticated;

-- 앱의 수 쓰기. 2좌석은 지금과 같고, N좌석은 시계가 뺀 좌석을 행에 옮기고 빠진 사람의 기기가 더 두지 못하게 한다.
create or replace function public.matches_tick_turn()
returns trigger language plpgsql security definer set search_path = '' as $$
declare c jsonb; r jsonb; reason text; mover integer; drops jsonb := '[]'; g public.matches; grp boolean := old.seat_count > 2;
begin
  if old.clock is null or old.opening ->> 'firstSeat' is null or old.status <> 'playing'
     or current_setting('yacht.clock', true) = 'on' then return new; end if;
  -- 차례가 빈 진행 판은 마감도 몫 소진도 없어 영원히 남으므로, 끝내는 쓰기만 차례를 비운다.
  if new.status = 'playing' and new.turn_seat is null then raise exception 'turn seat required'; end if;
  mover := public.seat_in(old, (select auth.uid()));
  -- 빠진 사람의 기기가 뒤늦게 쓴 수가 로그에 섞이면 남은 사람들의 차례가 어긋난다.
  if grp and mover is not null and (old.seats -> mover ->> 'dropped')::boolean then raise exception 'seat dropped'; end if;
  if new.turn_seat is distinct from old.turn_seat or (new.game <> 'yacht' and new.event_count > old.event_count)
     or new.event_count > old.event_count or new.status = 'finished' then
    -- 쓸기가 늦어져도 이미 지난 세 번째 마감이나 몫 소진을 뒤늦은 수로 피하지 못한다.
    r := public.clock_step(old.clock, public.clock_tick_event(old), now());
    c := r -> 'clock'; drops := coalesce(r -> 'drops', '[]'::jsonb);
    -- 차례 주인이 직접 둔 수는 접속 소식이기도 하다. 심장 박동 하나를 놓쳐 나감으로 보인 사이의 수를 놓친 수로 세지 않는다.
    if c ->> 'end' is null and mover is not null and c -> 'actors' @> jsonb_build_array(mover) then
      insert into public.match_presence(match_id, seat, seen_at) values (old.id, mover, now())
        on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
      c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', mover, 'present', true), now()) -> 'clock';
    end if;
    if new.turn_seat is distinct from old.turn_seat or new.game <> 'yacht' or new.status = 'finished' then
      -- 앱이 아직 모르는 빠짐으로 빠진 좌석에 차례를 넘기면 방향대로 다음 남은 좌석으로 고친다.
      if grp and new.turn_seat is not null and (c -> 'dropped' ->> new.turn_seat::integer)::boolean then
        new.turn_seat := public.group_next_seat(c -> 'dropped', new.turn_seat, coalesce((old.opening ->> 'direction')::integer, 1));
      end if;
      r := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play',
        'actors', case when new.turn_seat is null then '[]'::jsonb else jsonb_build_array(new.turn_seat) end,
        'limitMs', public.turn_limit_ms(new.game), 'moved', old.turn_seat, 'started', true), now());
      c := r -> 'clock'; drops := drops || coalesce(r -> 'drops', '[]'::jsonb);
    elsif c ->> 'end' is null then
      -- 요트의 굴림·고정도 첫 수다. 차례 주인이 그대로이면 마감은 새로 채우지 않는다.
      c := c || '{"started":true}'::jsonb;
    end if;
    c := public.clock_settle(c, new.game, new.totals);
    reason := c -> 'end' ->> 'reason';
    if grp then
      if reason is null and new.status = 'finished' then
        c := c || jsonb_build_object('deadline', null, 'leftMs', null, 'actors', '[]'::jsonb,
          'awaySince', (select jsonb_agg(null::text) from generate_series(1, old.seat_count)));
      end if;
      -- 이 쓰기의 수까지가 빠진 사람의 수다(늦게 둔 세 번째 수도 받아 들인 뒤 뺀다).
      g := public.group_drop_row(new, c, drops, new.event_count);
      new.seats := g.seats; new.log := g.log; new.turn_seat := g.turn_seat; new.clock := g.clock;
      new.status := g.status; new.winner_seat := g.winner_seat; new.end_reason := g.end_reason;
    else
      if reason is not null then
        new.status := case when reason = 'void' then 'abandoned' else 'finished' end;
        new.winner_seat := (c -> 'end' ->> 'winner')::smallint;
        new.end_reason := reason;
      elsif new.status = 'finished' then
        c := c || '{"deadline":null,"leftMs":null,"actors":[],"awaySince":[null,null]}'::jsonb;
      end if;
      new.clock := c;
    end if;
  end if;
  return new;
end;
$$;

-- 앱은 PostgREST로 로그 전체를 덮어쓰므로, 서버가 적은 빠짐 기록을 지우거나 바꾸지 못하게 한다. 빠짐을 아직
-- 모르는 기기의 쓰기도 여기서 걸러져 다시 읽게 된다. 부른 역할을 봐야 하므로 SECURITY DEFINER로 두지 않는다.
create or replace function public.matches_guard_drops()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated'
     and ((tg_op = 'INSERT' and new.log ? 'drops')
          or (tg_op = 'UPDATE' and coalesce(new.log -> 'drops', '[]'::jsonb) is distinct from coalesce(old.log -> 'drops', '[]'::jsonb))) then
    raise exception 'drops are fixed';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_drops() from public, anon, authenticated;
create trigger matches_guard_drops before insert or update of log on public.matches
  for each row execute function public.matches_guard_drops();

-- 이미 행을 잠근 감싸개와 쓸기에서 쓰는 내부 판정이다. 마감이 지난 가위바위보는 접속 중인 사람의 손을 대신 내고,
-- 고를 사람이 고르지 않으면 2좌석은 "먼저", N좌석은 시계 방향으로 정한다. N좌석에서 시계가 뺀 좌석은 행에 옮긴다.
create or replace function public.clock_tick_as(p_match uuid, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; result jsonb; c jsonb; expired jsonb; s integer; r integer; winner integer;
begin
  select * into m from public.matches where id = p_match for update;
  c := m.clock;
  if m.status = 'playing' and c is not null then
    result := public.clock_step(c, public.clock_tick_event(m), p_now);
    c := result -> 'clock'; expired := result -> 'expired';
    perform public.clock_store_drops(p_match, c, coalesce(result -> 'drops', '[]'::jsonb));
    if c ->> 'end' is null and jsonb_array_length(expired) > 0 then
      r := (m.opening ->> 'round')::integer;
      winner := coalesce((m.opening ->> 'winner')::integer, (m.opening ->> 'chooser')::integer);
      if winner is not null and m.seat_count > 2 then
        perform public.group_rps_choose(p_match, true, winner::smallint, p_now);
      elsif winner is not null then
        perform public.rps_choose_as(p_match, true, winner::smallint, p_now);
      else
        for s in select value::integer from jsonb_array_elements_text(expired) loop
          select * into m from public.matches where id = p_match;
          if m.seat_count > 2 then
            if m.status = 'playing' and (m.opening ->> 'round')::integer = r and not m.opening ? 'chooser'
               and m.opening -> 'active' @> to_jsonb(s) and not (m.opening -> 'thrown' ->> s)::boolean then
              perform public.group_rps_throw(p_match, floor(random() * 3)::smallint, s::smallint, p_now);
            end if;
          elsif m.status = 'playing' and (m.opening ->> 'round')::integer = r
             and m.opening ->> 'winner' is null and not (m.opening -> 'thrown' ->> s)::boolean then
            perform public.rps_throw_as(p_match, floor(random() * 3)::smallint, s::smallint, p_now);
          end if;
        end loop;
      end if;
      select * into m from public.matches where id = p_match;
      c := m.clock;
    end if;
  end if;
  select * into m from public.matches where id = p_match;
  return jsonb_build_object('clock', c, 'now', p_now, 'status', m.status,
    'winnerSeat', m.winner_seat, 'eventCount', m.event_count, 'revision', m.updated_at);
end;
$$;
revoke execute on function public.clock_tick_as(uuid, timestamptz) from public, anon, authenticated;

-- 공개 시계 RPC는 셋째·넷째 좌석의 사람도 부른다.
create or replace function public.match_tick(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if public.seat_in(m, v_uid) is null then raise exception 'not a participant'; end if;
  return public.clock_tick_as(p_match, now());
end;
$$;
revoke execute on function public.match_tick(uuid) from public, anon;
grant execute on function public.match_tick(uuid) to authenticated;

create or replace function public.match_presence(p_match uuid, p_present boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; result jsonb; c jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  if p_present is null then raise exception 'invalid presence'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  -- 새 소식으로 오래 끊긴 구간을 지우지 않도록 이전 소식부터 먼저 판정한다.
  result := public.clock_tick_as(p_match, now());
  c := result -> 'clock';
  if c = 'null'::jsonb or c ->> 'end' is not null or result ->> 'status' <> 'playing' then return result; end if;
  -- 빠진 사람의 접속 소식은 남은 사람들의 접속으로 치지 않는다.
  if coalesce((c -> 'dropped' ->> s::integer)::boolean, false) then return result; end if;
  insert into public.match_presence(match_id, seat, seen_at) values(p_match, s, now())
    on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
  c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', s, 'present', p_present), now()) -> 'clock';
  perform public.clock_store(p_match, c);
  return public.clock_tick_as(p_match, now());
end;
$$;
revoke execute on function public.match_presence(uuid, boolean) from public, anon;
grant execute on function public.match_presence(uuid, boolean) to authenticated;

create or replace function public.clock_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; seen jsonb; due boolean; s integer;
begin
  for m in select * from public.matches where status = 'playing' and clock is not null loop
    seen := public.clock_seen(m.id);
    due := coalesce((m.clock ->> 'deadline')::timestamptz + interval '1500 milliseconds' <= now(), false);
    for s in 0..m.seat_count - 1 loop
      continue when coalesce((m.clock -> 'dropped' ->> s)::boolean, false);
      due := due or coalesce((m.clock -> 'awaySince' ->> s)::timestamptz
        + interval '1 millisecond' * greatest(0, 300000 - (m.clock -> 'awayUsedMs' ->> s)::bigint) <= now(), false)
        or ((m.clock -> 'present' ->> s)::boolean and coalesce(greatest((m.clock -> 'seen' ->> s)::timestamptz,
          (seen ->> s)::timestamptz) + interval '25 seconds' <= now(), false));
    end loop;
    -- 한 판의 오류가 같은 쓸기에서 처리한 다른 판까지 되돌리지 않도록 판마다 따로 묶는다.
    if due then
      begin
        perform public.clock_tick_as(m.id, now());
      exception when others then
        raise warning 'clock_sweep %: %', m.id, sqlerrm;
      end;
    end if;
  end loop;
end;
$$;
revoke execute on function public.clock_sweep() from public, anon, authenticated;

-- N좌석 판에서 스스로 나가면 바로 빠진다(첫 수 전이면 판 전체가 무효다). 2좌석은 지금의 기권 흐름을 쓴다.
create or replace function public.leave_match(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; c jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if m.seat_count = 2 then raise exception 'not a group match'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  if m.status = 'playing' and m.clock is not null and m.clock ->> 'end' is null
     and not (m.seats -> s::integer ->> 'dropped')::boolean then
    c := public.clock_drop(m.clock, s, 'left', coalesce((m.opening ->> 'direction')::integer, 1), now(), true);
    perform public.clock_store_drops(p_match, c,
      case when (c -> 'dropped' ->> s::integer)::boolean then jsonb_build_array(s) else '[]'::jsonb end);
  end if;
  return public.clock_tick_as(p_match, now());
end;
$$;
revoke execute on function public.leave_match(uuid) from public, anon;
grant execute on function public.leave_match(uuid) to authenticated;

-- ── 사람만 센 순위로 1등 독식 정산 ─────────────────────────────────────────────
-- 좌석마다의 순위. 남은 좌석은 총점 큰 순(같으면 같은 순위), 빠진 좌석은 그 아래에서 늦게 빠질수록 위다(빠질 때
-- 매긴 순위). 끝난 판은 채워 둔 순위를 그대로 쓴다. 총점은 앱이 쓴 값을 믿는다.
create or replace function public.group_ranking(m public.matches)
returns jsonb language sql stable set search_path = '' as $$
  with s as (
    select (e ->> 'seat')::integer as seat, (e ->> 'dropped')::boolean as dropped, (e ->> 'rank')::integer as kept,
           coalesce(m.totals[(e ->> 'seat')::integer + 1], 0) as total
      from jsonb_array_elements(m.seats) e)
  select jsonb_agg(jsonb_build_object('seat', s.seat, 'rank',
           coalesce(s.kept, 1 + (select count(*) from s o where not o.dropped and o.total > s.total))) order by s.seat)
    from s;
$$;
revoke execute on function public.group_ranking(public.matches) from public, anon, authenticated;

-- 돈의 1등: 사람 좌석만 보고 그 가운데 가장 높은 순위의 좌석들(동점이면 여럿, 좌석 순서).
create or replace function public.group_winners(m public.matches)
returns integer[] language sql stable set search_path = '' as $$
  with r as (
    select (x ->> 'seat')::integer as seat, (x ->> 'rank')::integer as rank
      from jsonb_array_elements(public.group_ranking(m)) x
     where (m.seats -> (x ->> 'seat')::integer ->> 'bot') is null)
  select array_agg(seat order by seat) from r where rank = (select min(rank) from r);
$$;
revoke execute on function public.group_winners(public.matches) from public, anon, authenticated;

-- 결과 화면용 순위 [{seat, rank}]. 2좌석 판은 null이다.
create or replace function public.match_ranking(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.matches;
begin
  select * into m from public.matches where id = p_match;
  if m.id is null or public.seat_in(m, (select auth.uid())) is null then raise exception 'not a player'; end if;
  if m.seat_count = 2 then return null; end if;
  return public.group_ranking(m);
end;
$$;
revoke execute on function public.match_ranking(uuid) from public, anon;
grant execute on function public.match_ranking(uuid) to authenticated;

-- N좌석 정산: 사람 좌석의 판돈(계정을 지운 사람이 남긴 판돈 포함)을 모두 합쳐 사람 1등들이 똑같이 나누고, 나누어
-- 떨어지지 않는 원은 좌석 순서대로 1원씩 준다. 컴퓨터 좌석에는 묶음도 돈 줄도 없다. 사람이 모두 1등이거나 1등의
-- 묶음이 없으면 모두 돌려준다. 2좌석은 settle_pay를 그대로 쓴다.
create or replace function public.settle_ranked(p_match uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare
  m public.matches; v_winners integer[]; v_pot bigint; v_k integer; v_share bigint; v_rest bigint;
  h public.stake_holds; i integer := 0; v_got bigint; v_balance bigint; v_vs text;
begin
  select * into m from public.matches where id = p_match;
  if m.seat_count = 2 then return public.settle_pay(p_match, m.winner_seat); end if;
  v_winners := public.group_winners(m);
  if v_winners is null
     or (select count(*) from public.stake_holds where match_id = p_match and seat = any(v_winners)) <> array_length(v_winners, 1)
     or not exists (select 1 from jsonb_array_elements(m.seats) e
                     where e ->> 'bot' is null and not ((e ->> 'seat')::integer = any(v_winners))) then
    perform public.stake_release(p_match);
    return 'refunded';
  end if;
  select coalesce(sum(amount), 0) into v_pot from public.stake_holds where match_id = p_match;
  v_pot := v_pot + coalesce((select sum((e ->> 'forfeit')::bigint) from jsonb_array_elements(m.seats) e), 0);
  v_k := array_length(v_winners, 1);
  v_share := v_pot / v_k;
  v_rest := v_pot % v_k;
  v_vs := (m.seat_count - 1)::text || '명과의 판';
  for h in select * from public.stake_holds where match_id = p_match order by seat loop
    if h.seat = any(v_winners) then
      i := i + 1;
      v_got := v_share + case when i <= v_rest then 1 else 0 end;
      update public.wallets set held = held - h.amount, balance = balance + h.amount where uid = h.uid;
      perform public.wallet_credit(h.uid, v_got - h.amount, 'win', m.game, p_match, v_vs);
    else
      update public.wallets set held = held - h.amount where uid = h.uid returning balance + held into v_balance;
      insert into public.wallet_entries(uid, amount, balance_after, kind, game, match_id, opponent)
      values (h.uid, -h.amount, v_balance, 'loss', m.game, p_match, v_vs);
    end if;
  end loop;
  delete from public.stake_holds where match_id = p_match;
  return 'settled';
end;
$$;
revoke execute on function public.settle_ranked(uuid) from public, anon, authenticated;

-- N좌석은 빠지지 않은 사람 좌석의 보고가 모두 사람 1등 가운데 가장 낮은 좌석과 같을 때 정산한다. 2좌석은 그대로다.
create or replace function public.settlement_evaluate(p_match uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare st public.match_settlements; m public.matches; v_expected integer; v_need integer;
begin
  select * into st from public.match_settlements where match_id = p_match for update;
  if st.match_id is null or st.state <> 'pending' then return st.state; end if;
  select * into m from public.matches where id = p_match;
  if m.seat_count > 2 then
    v_expected := (public.group_winners(m))[1];
    if exists (select 1 from public.match_reports r
                where r.match_id = p_match and not (m.seats -> r.seat::integer ->> 'dropped')::boolean
                  and (not r.finished or r.winner is distinct from v_expected)) then
      perform public.stake_release(p_match);
      perform public.settlement_resolve(p_match, 'disputed');
      insert into public.wallet_disputes(match_id) values (p_match);
      return 'disputed';
    end if;
    select count(*) into v_need from jsonb_array_elements(m.seats) e
     where e ->> 'bot' is null and not (e ->> 'dropped')::boolean;
    if (select count(*) from public.match_reports r
         where r.match_id = p_match and not (m.seats -> r.seat::integer ->> 'dropped')::boolean) >= v_need then
      perform public.settlement_resolve(p_match, public.settle_ranked(p_match));
    end if;
    return (select state from public.match_settlements where match_id = p_match);
  end if;
  if exists (select 1 from public.match_reports r
              where r.match_id = p_match and (not r.finished or r.winner is distinct from m.winner_seat)) then
    perform public.stake_release(p_match);
    perform public.settlement_resolve(p_match, 'disputed');
    insert into public.wallet_disputes(match_id) values (p_match);
    return 'disputed';
  end if;
  if (select count(*) from public.match_reports r where r.match_id = p_match) = 2 then
    perform public.settlement_resolve(p_match, public.settle_pay(p_match, m.winner_seat));
  end if;
  return (select state from public.match_settlements where match_id = p_match);
end;
$$;
revoke execute on function public.settlement_evaluate(uuid) from public, anon, authenticated;

-- 반박 없이 기한이 지난 판은 판에 적힌 대로(N좌석은 순위대로) 정산한다.
create or replace function public.settlement_force(p_match uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if public.settlement_evaluate(p_match) = 'pending' then
    perform public.settlement_resolve(p_match, public.settle_ranked(p_match));
  end if;
end;
$$;
revoke execute on function public.settlement_force(uuid) from public, anon, authenticated;

-- 서버가 끝낸 판은 바로 정산한다. N좌석의 last는 순위대로 나눈다.
create or replace function public.matches_stake_settle()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is null or old.status not in ('waiting', 'playing') or new.status not in ('finished', 'abandoned')
     or exists (select 1 from public.match_settlements s where s.match_id = new.id) then
    return null;
  end if;
  if new.status = 'abandoned' then
    perform public.stake_release(new.id);
    insert into public.match_settlements(match_id, state, resolved_at) values (new.id, 'refunded', now());
  elsif new.end_reason in ('timeout', 'away', 'last') then
    insert into public.match_settlements(match_id, state, resolved_at)
    values (new.id, case when new.seat_count > 2 then public.settle_ranked(new.id)
                         else public.settle_pay(new.id, new.winner_seat) end, now());
  else
    insert into public.match_settlements(match_id, state, due_at) values (new.id, 'pending', now() + interval '10 minutes');
    perform public.settlement_evaluate(new.id);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_stake_settle() from public, anon, authenticated;

-- 셋째·넷째 좌석의 사람도 보고한다. 빠진 사람은 판을 끝까지 보지 못했으므로 그 보고는 받지 않는다.
create or replace function public.report_match_result(p_match uuid, p_finished boolean, p_winner smallint)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; v_seat smallint;
begin
  select * into m from public.matches where id = p_match;
  v_seat := public.seat_in(m, v_uid);
  if v_uid is null or v_seat is null then raise exception 'not a player'; end if;
  if m.stake is null then return; end if;
  if m.seat_count > 2 and (m.seats -> v_seat::integer ->> 'dropped')::boolean then return; end if;
  insert into public.match_reports(match_id, seat, finished, winner) values (p_match, v_seat, p_finished, p_winner)
  on conflict (match_id, seat) do update set finished = excluded.finished, winner = excluded.winner, reported_at = now();
  perform public.settlement_evaluate(p_match);
end;
$$;
revoke execute on function public.report_match_result(uuid, boolean, smallint) from public, anon;
grant execute on function public.report_match_result(uuid, boolean, smallint) to authenticated;

-- 결과 카드용. 판돈 없는 판은 null이다. N좌석은 seat_uids로 앉은 사람을 본다.
create or replace function public.match_money(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; st text; e public.wallet_entries;
begin
  select * into m from public.matches where id = p_match;
  if v_uid is null or (case when m.seat_count > 2 then public.seat_in(m, v_uid) is null
                            else v_uid not in (m.host_uid, m.guest_uid) end) then
    raise exception 'not a player';
  end if;
  if m.stake is null then return null; end if;
  select state into st from public.match_settlements where match_id = p_match;
  st := coalesce(st, 'pending');
  if st = 'settled' then
    select * into e from public.wallet_entries where match_id = p_match and uid = v_uid and kind in ('win', 'loss');
    return jsonb_build_object('state', st, 'stake', m.stake, 'amount', e.amount, 'balanceAfter', e.balance_after);
  end if;
  return jsonb_build_object('state', st, 'stake', m.stake, 'amount', 0,
    'balanceAfter', case when st = 'pending' then null else (select balance + held from public.wallets where uid = v_uid) end);
end;
$$;
revoke execute on function public.match_money(uuid) from public, anon;
grant execute on function public.match_money(uuid) to authenticated;

-- 계정을 지우는 사람을 진행 중 N좌석 판에서 뺀다. 그 사람의 판돈은 지갑이 지워지기 전에 판으로 옮겨(seats[].forfeit)
-- 1등에게 가게 하고, 판은 남은 사람들끼리 이어진다(첫 수 전이면 무효로 돌려준다).
create or replace function public.group_leave_deleted(p_match uuid, p_uid uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; s integer; h public.stake_holds; c jsonb;
begin
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match for update;
  s := public.seat_in(m, p_uid);
  if m.status <> 'playing' or s is null then return; end if;
  delete from public.stake_holds where match_id = p_match and seat = s returning * into h;
  if h.match_id is not null then
    update public.wallets set held = held - h.amount where uid = h.uid;
    perform set_config('yacht.clock', 'on', true);
    update public.matches set seats = jsonb_set(seats, array[s::text, 'forfeit'], to_jsonb(h.amount)) where id = p_match;
    perform set_config('yacht.clock', 'off', true);
  end if;
  if not (m.seats -> s ->> 'dropped')::boolean and m.clock ->> 'end' is null then
    c := public.clock_drop(m.clock, s, 'deleted', coalesce((m.opening ->> 'direction')::integer, 1), now(), true);
    perform public.clock_store_drops(p_match, c,
      case when (c -> 'dropped' ->> s)::boolean then jsonb_build_array(s) else '[]'::jsonb end);
  end if;
end;
$$;
revoke execute on function public.group_leave_deleted(uuid, uuid) from public, anon, authenticated;

create or replace function public.prepare_account_deletion(p_uid uuid, p_ghost uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_match uuid;
begin
  if p_uid is null or p_ghost is null or p_uid = p_ghost then raise exception 'invalid deletion'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_uid::text, 0));
  -- 지갑이 지워지기 전에 보고를 기다리던 판돈 판을 판대로 정산해 상대가 판돈을 받는다.
  perform public.settlement_force_for(p_uid);
  -- N좌석 판은 지우는 사람만 빠지고 이어진다.
  for v_match in select m.id from public.matches m
                  where m.status = 'playing' and m.clock is not null and m.seat_count > 2 and p_uid = any(m.seat_uids) loop
    perform public.group_leave_deleted(v_match, p_uid);
  end loop;
  perform set_config('yacht.transfer', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches m
     set status = 'finished',
         winner_seat = case when m.host_uid = p_uid then 1 else 0 end,
         end_reason = 'away',
         clock = m.clock || jsonb_build_object('end', jsonb_build_object('reason', 'away', 'winner', case when m.host_uid = p_uid then 1 else 0 end), 'deadline', null)
   where m.status = 'playing' and m.clock is not null and m.seat_count = 2 and p_uid in (m.host_uid, m.guest_uid);
  delete from public.matches where host_uid = p_uid and status = 'waiting';
  update public.matches set host_uid = p_ghost, host_name = '탈퇴한 사용자', host_player = null where host_uid = p_uid;
  update public.matches set guest_uid = p_ghost, guest_name = '탈퇴한 사용자', guest_player = null where guest_uid = p_uid;
  -- N좌석 판의 좌석도 대리 계정 "탈퇴한 사용자"로 바꿔 남은 사람들의 판과 전적에 남긴다.
  update public.matches m
     set seat_uids = array_replace(m.seat_uids, p_uid, p_ghost),
         seats = (select jsonb_agg(case when e ->> 'uid' = p_uid::text
                                        then e || jsonb_build_object('uid', p_ghost, 'name', '탈퇴한 사용자', 'avatarStyle', null)
                                        else e end order by (e ->> 'seat')::integer)
                    from jsonb_array_elements(m.seats) e)
   where p_uid = any(m.seat_uids);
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

-- ── 전적 ─────────────────────────────────────────────────────────────────────
-- 예전 앱(빌드 18)이 읽는 records는 2좌석 판만 센다. N좌석 판의 방장 좌석만 세면 전적이 어긋난다.
create or replace view public.records with (security_invoker = true) as
with seats as (
  select game, coalesce(host_player, host_uid::text) as player, 0 as seat, winner_seat from public.matches
   where status = 'finished' and seat_count = 2
  union all
  select game, coalesce(guest_player, guest_uid::text), 1, winner_seat from public.matches
   where status = 'finished' and seat_count = 2 and guest_uid is not null
)
select player, game,
       count(*) filter (where winner_seat = seat) as wins,
       count(*) filter (where winner_seat is not null and winner_seat <> seat) as losses,
       count(*) filter (where winner_seat is null) as draws
from seats group by player, game;
grant select on public.records to authenticated;

-- N좌석 판에서 한 좌석의 결과: 사람만 센 순위가 1이면 승, 아니면 패, 사람이 모두 1등으로 같으면 무승부다.
create or replace function public.group_outcome(p_seats jsonb, p_seat integer)
returns text language sql immutable set search_path = '' as $$
  with h as (select (e ->> 'seat')::integer as seat, (e ->> 'rank')::integer as rank
               from jsonb_array_elements(p_seats) e where e ->> 'bot' is null)
  select case when (select count(*) from h where rank = (select min(rank) from h)) = (select count(*) from h) then 'draw'
              when (select rank from h where seat = p_seat) = (select min(rank) from h) then 'win'
              else 'loss' end;
$$;
revoke execute on function public.group_outcome(jsonb, integer) from public, anon;
-- 호출자 권한으로 도는 account_records 뷰가 부른다.
grant execute on function public.group_outcome(jsonb, integer) to authenticated;

create or replace view public.account_records with (security_invoker = true) as
with seats as (
  select m.game, coalesce(p.uid, m.host_uid) as uid,
         case when m.winner_seat is null then 'draw' when m.winner_seat = 0 then 'win' else 'loss' end as outcome
    from public.matches m left join public.profiles p on p.player = m.host_player
   where m.status = 'finished' and m.seat_count = 2
  union all
  select m.game, coalesce(p.uid, m.guest_uid),
         case when m.winner_seat is null then 'draw' when m.winner_seat = 1 then 'win' else 'loss' end
    from public.matches m left join public.profiles p on p.player = m.guest_player
   where m.status = 'finished' and m.seat_count = 2 and m.guest_uid is not null
  union all
  select m.game, m.seat_uids[s + 1], public.group_outcome(m.seats, s)
    from public.matches m, generate_series(0, m.seat_count - 1) s
   where m.status = 'finished' and m.seat_count > 2 and m.seat_uids[s + 1] is not null
)
select uid, game,
       count(*) filter (where outcome = 'win') as wins,
       count(*) filter (where outcome = 'loss') as losses,
       count(*) filter (where outcome = 'draw') as draws
from seats group by uid, game;
revoke all on public.account_records from anon;
grant select on public.account_records to authenticated;

create or replace function public.account_game_record(p_uid uuid, p_game text)
returns jsonb language sql stable security definer set search_path = '' as $$
  with games as (
    select (m.host_uid = p_uid and m.winner_seat = 0) or (m.guest_uid = p_uid and m.winner_seat = 1) as won
      from public.matches m
     where m.status = 'finished' and m.game = p_game and m.seat_count = 2 and p_uid in (m.host_uid, m.guest_uid)
    union all
    select public.group_outcome(m.seats, array_position(m.seat_uids, p_uid) - 1) = 'win'
      from public.matches m
     where m.status = 'finished' and m.game = p_game and m.seat_count > 2 and p_uid = any(m.seat_uids))
  select jsonb_build_object('wins', count(*) filter (where won), 'games', count(*)) from games;
$$;
revoke execute on function public.account_game_record(uuid, text) from public, anon, authenticated;
