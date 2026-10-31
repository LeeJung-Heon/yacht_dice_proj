-- P19b 맞고 온라인 대전. 서버가 패를 쥐고(matgo_secrets) 판정·정산하는 2인 맞고 방을 연다.
-- 판정 함수는 20261106_matgo_engine.sql에 있다. 이 파일은 방·점당(1부), 서버가 쥐는 판(2부), 대신 두기·나가기·정산(3부)이다.
-- 예전 앱(빌드 ≤22)은 맞고 규칙 버전을 보내지 않으므로 맞고 방에 앉지 못하고, 인자 없는 my_invites()에는 맞고 초대가 없다.

-- ── 1부: 방과 점당 ──────────────────────────────────────────────────────────────
-- 맞고는 판돈 열에 점당 금액(1천·5천·1만·5만 원)을 두고, 앉고 준비하려면 쓸 수 있는 돈이 점당 × 20 이상이어야 한다.
create or replace function public.stake_allowed(p_game text, p_stake integer)
returns boolean language sql immutable set search_path = '' as $$
  select case when p_game = 'matgo' then p_stake in (1000, 5000, 10000, 50000)
              else p_stake in (10000, 50000, 100000, 500000) end
$$;
revoke execute on function public.stake_allowed(text, integer) from public, anon, authenticated;

create or replace function public.stake_minimum(p_game text, p_stake integer)
returns bigint language sql immutable set search_path = '' as $$
  select case when p_game = 'matgo' then p_stake::bigint * 20 else p_stake::bigint end
$$;
revoke execute on function public.stake_minimum(text, integer) from public, anon, authenticated;

alter table public.matches drop constraint if exists matches_game_check;
alter table public.matches add constraint matches_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo'));
alter table public.matches drop constraint if exists matches_stake_check;
-- 제약은 쓰는 사람의 권한으로 검사되므로 함수 없이 풀어 쓴다(stake_allowed와 같은 목록).
alter table public.matches add constraint matches_stake_check
  check (stake is null or (game = 'matgo' and stake in (1000, 5000, 10000, 50000))
         or (game <> 'matgo' and stake in (10000, 50000, 100000, 500000)));
alter table public.rooms drop constraint if exists rooms_game_check;
alter table public.rooms add constraint rooms_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo'));
alter table public.rooms drop constraint if exists rooms_stake_check;
alter table public.rooms add constraint rooms_stake_check
  check ((game = 'matgo' and stake in (1000, 5000, 10000, 50000)) or (game <> 'matgo' and stake in (10000, 50000, 100000, 500000)));

create or replace function public.matches_stake_check()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- 판돈 판은 서버 시계가 끝을 정하도록 가위바위보가 있는 방만 허락한다.
  if new.stake is not null and (not public.stake_allowed(new.game, new.stake) or new.opening is null) then
    raise exception 'invalid stake';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_stake_check() from public, anon, authenticated;

-- 맞고 판의 묶음은 matgo_start_room이 좌석마다 min(쓸 수 있는 돈, 점당 × 100)으로 묶는다.
create or replace function public.matches_stake_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null and new.seat_count = 2 and new.game <> 'matgo' then
    if not public.is_account(new.host_uid) then raise exception 'account required'; end if;
    perform public.stake_take(new.id, 0::smallint, new.host_uid, new.stake);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_stake_hold() from public, anon, authenticated;

-- 맞고 방은 맞고 규칙 버전 1을 아는 앱만 만들거나 앉는다.
create or replace function public.matgo_room_check(p_game text, p_stake integer, p_uid uuid, p_rules_versions jsonb)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p_game <> 'matgo' then return; end if;
  if public.room_rules_version(p_rules_versions, 'matgo') is distinct from 1 then raise exception 'rules version mismatch'; end if;
  if coalesce((select balance from public.wallets where uid = p_uid), 0) < public.stake_minimum(p_game, p_stake) then
    raise exception 'insufficient funds';
  end if;
end;
$$;
revoke execute on function public.matgo_room_check(text, integer, uuid, jsonb) from public, anon, authenticated;

create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or not public.stake_allowed(p_game, p_stake) then raise exception 'invalid stake'; end if;
  if p_capacity is null or not (p_capacity = 2 or (p_game = 'yacht' and p_capacity between 3 and 4)
                                or (p_game in ('omok', 'alkkagi', 'archery') and p_capacity = 4)) then
    raise exception 'invalid capacity';
  end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.matgo_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.room_leave_others(v_uid, null);
  if p_password is not null then v_salt := gen_random_uuid()::text; end if;
  insert into public.rooms(game, title, capacity, stake, password_salt, password_hash, host_uid)
  values (p_game, v_title, p_capacity, p_stake, v_salt,
          case when p_password is null then null else public.room_password_hash(v_salt, p_password) end, v_uid)
  returning id into v_id;
  insert into public.room_seats(room_id, seat, uid, rules_version)
  values (v_id, 0, v_uid, public.room_rules_version(p_rules_versions, p_game));
  return v_id;
end;
$$;
revoke execute on function public.create_room(text, text, integer, smallint, text, jsonb) from public, anon;
grant execute on function public.create_room(text, text, integer, smallint, text, jsonb) to authenticated;

create or replace function public.room_take_seat(p_room uuid, p_uid uuid, p_password text, p_check_password boolean, p_tournaments boolean,
                                                 p_rules_versions jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v_seat smallint;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.id is null or r.status <> 'waiting'
     or exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid is not null and public.blocked_between(s.uid, p_uid)) then
    raise exception 'room not found';
  end if;
  if exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid = p_uid) then
    -- 이미 앉은 사람이 다시 들어오면(앱을 업데이트한 뒤처럼) 새로 알린 버전으로 고친다.
    if p_rules_versions is not null then
      update public.room_seats set rules_version = public.room_rules_version(p_rules_versions, r.game)
       where room_id = p_room and uid = p_uid;
    end if;
    return public.room_state(p_room);
  end if;
  if r.capacity = 4 and r.game in ('omok', 'alkkagi', 'archery') and not coalesce(p_tournaments, false) then
    raise exception 'rules version mismatch';
  end if;
  perform public.matgo_room_check(r.game, r.stake, p_uid, p_rules_versions);
  if p_check_password and r.password_hash is not null
     and (p_password is null or public.room_password_hash(r.password_salt, p_password) <> r.password_hash) then
    raise exception 'wrong password';
  end if;
  select min(g.n)::smallint into v_seat from generate_series(0, r.capacity - 1) g(n)
   where not exists (select 1 from public.room_seats s where s.room_id = p_room and s.seat = g.n);
  if v_seat is null then raise exception 'room full'; end if;
  perform public.room_leave_others(p_uid, p_room);
  insert into public.room_seats(room_id, seat, uid, rules_version)
  values (p_room, v_seat, p_uid, public.room_rules_version(p_rules_versions, r.game));
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.room_take_seat(uuid, uuid, text, boolean, boolean, jsonb) from public, anon, authenticated;

create or replace function public.set_ready(p_room uuid, p_ready boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room); r public.rooms;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.status <> 'waiting' then raise exception 'room is playing'; end if;
  if p_ready and coalesce((select balance from public.wallets where uid = v_uid), 0) < public.stake_minimum(r.game, r.stake) then
    raise exception 'insufficient funds';
  end if;
  update public.room_seats set ready = p_ready, seen_at = now() where room_id = p_room and uid = v_uid;
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.set_ready(uuid, boolean) from public, anon;
grant execute on function public.set_ready(uuid, boolean) to authenticated;

-- 판돈이 바뀌면 모두가 바뀐 판돈을 보고 다시 준비하도록 준비를 푼다.
create or replace function public.set_room_stake(p_room uuid, p_stake integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public.require_room_host(p_room);
begin
  if p_stake is null or not public.stake_allowed(r.game, p_stake) then raise exception 'invalid stake'; end if;
  update public.rooms set stake = p_stake where id = p_room;
  update public.room_seats set ready = false where room_id = p_room and uid is not null;
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.set_room_stake(uuid, integer) from public, anon;
grant execute on function public.set_room_stake(uuid, integer) to authenticated;

-- 앱은 쓸 수 있는 돈을 p_max_stake로 보낸다. 맞고 방은 점당 × 20과 견준다.
create or replace function public.lobby_rooms(p_game text, p_open_seat boolean default false, p_no_password boolean default false,
                                              p_max_stake integer default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.item order by x.created_at desc), '[]'::jsonb) from (
    select r.created_at, jsonb_build_object(
             'id', r.id, 'title', r.title, 'capacity', r.capacity, 'stake', r.stake, 'locked', r.password_hash is not null,
             'status', r.status, 'seated', (select count(*) from public.room_seats s where s.room_id = r.id)) as item
      from public.rooms r
     where r.game = p_game
       and public.is_account((select auth.uid()))
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null
                         and public.blocked_between(s.uid, (select auth.uid())))
       and (not p_open_seat or (r.status = 'waiting' and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity))
       and (not p_no_password or r.password_hash is null)
       and (p_max_stake is null or public.stake_minimum(r.game, r.stake) <= p_max_stake)
     order by r.created_at desc
     limit 60) x;
$$;
revoke execute on function public.lobby_rooms(text, boolean, boolean, integer) from public, anon;
grant execute on function public.lobby_rooms(text, boolean, boolean, integer) to authenticated;

-- 예전 앱은 인자 없이 부르므로 맞고 초대를 받지 않는다. 새 앱은 p_matgo => true로 부른다.
drop function if exists public.my_invites();
create or replace function public.my_invites(p_matgo boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', i.id, 'roomId', r.id, 'fromName', public.account_display_name(i.from_uid), 'title', r.title, 'game', r.game,
             'seated', (select count(*) from public.room_seats s where s.room_id = r.id), 'capacity', r.capacity, 'stake', r.stake)
             order by i.created_at desc)
      from public.room_invites i join public.rooms r on r.id = i.room_id
     where i.to_uid = v_uid and r.status = 'waiting' and (coalesce(p_matgo, false) or r.game <> 'matgo')
       and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null and public.blocked_between(s.uid, v_uid))),
    '[]'::jsonb);
end;
$$;
revoke execute on function public.my_invites(boolean) from public, anon;
grant execute on function public.my_invites(boolean) to authenticated;

-- 사람 둘의 맞고 방을 시작한다. 판 행은 서버가 정한 로그로 만들고(앱의 p_log는 쓰지 않는다), 좌석마다
-- min(쓸 수 있는 돈, 점당 × 100)을 묶는다. 시작하는 순간 쓸 수 있는 돈이 점당 × 20 미만인 사람이 있으면 아무것도 묶지 않는다.
create or replace function public.matgo_start_room(r public.rooms)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_guest uuid; m public.matches; v_code text; v_host_balance bigint; v_guest_balance bigint;
begin
  select s.uid into v_guest from public.room_seats s where s.room_id = r.id and s.uid <> r.host_uid order by s.seat limit 1;
  perform public.ensure_match_available(array[r.host_uid, v_guest], null, null);
  select balance into v_host_balance from public.wallets where uid = r.host_uid;
  select balance into v_guest_balance from public.wallets where uid = v_guest;
  if coalesce(v_host_balance, 0) < public.stake_minimum(r.game, r.stake)
     or coalesce(v_guest_balance, 0) < public.stake_minimum(r.game, r.stake) then
    raise exception 'insufficient funds';
  end if;
  delete from public.matches where host_uid = r.host_uid and status = 'waiting';
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count)
      values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'matgo', '{"rulesVersion":1}'::jsonb,
              public.opening_initial(2), r.stake, r.id, 2)
      returning * into m;
      exit;
    exception when unique_violation then
      if sqlerrm not like '%code%' then raise; end if;
    end;
  end loop;
  perform public.stake_take(m.id, 0::smallint, r.host_uid, least(v_host_balance, r.stake::bigint * 100));
  perform public.stake_take(m.id, 1::smallint, v_guest, least(v_guest_balance, r.stake::bigint * 100));
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = public.clock_step(null,
           '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock',
         guest_uid = v_guest, guest_name = public.account_display_name(v_guest), status = 'playing'
   where id = m.id
   returning * into m;
  perform set_config('yacht.clock', 'off', true);
  update public.rooms set status = 'playing', current_match = m.id where id = r.id;
  return jsonb_build_object('kind', 'match', 'match', to_jsonb(m));
end;
$$;
revoke execute on function public.matgo_start_room(public.rooms) from public, anon, authenticated;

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
  -- 4인 활쏘기·오목·알까기는 곧 토너먼트다. 사람이 하나여도 서버에서 대진을 연다(돈은 묶지 않는다).
  if r.capacity = 4 and r.game in ('omok', 'alkkagi', 'archery') then
    return public.tournament_start(r, p_log);
  end if;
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
  -- 사람 둘의 맞고는 서버가 패를 쥐는 판이다.
  if r.game = 'matgo' then
    return public.matgo_start_room(r);
  end if;

  if r.capacity = 2 then
    select s.uid into v_guest from public.room_seats s where s.room_id = p_room and s.uid <> r.host_uid order by s.seat limit 1;
    perform public.ensure_match_available(array[r.host_uid, v_guest], null, null);
  else
    -- 18b 20261103과 같다: 앱은 첫 로그의 playerCount로 좌석을 재생한다. 방 인원과 다르면 아무도 두지 못하는 판이 열린다.
    -- 토너먼트(위에서 tournament_start로 갈라진 4인 활쏘기·오목·알까기)와 사람 하나뿐인 컴퓨터 판은 여기에 오지 않는다.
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

-- ── 2부: 서버가 쥐는 판 ─────────────────────────────────────────────────────────
-- 판의 전체 상태(손패·더미 포함)는 앱이 읽을 수 없는 이 표에만 있다. matches.log.matgo에는 공개 투영만 둔다.
create table public.matgo_secrets (
  match_id uuid primary key references public.matches(id) on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.matgo_secrets enable row level security;
revoke all on table public.matgo_secrets from public, anon, authenticated;

-- 앱은 맞고 판 행을 만들거나 수·차례·끝을 쓰지 못한다. 수는 matgo_move로만 보낸다.
create or replace function public.matches_guard_matgo()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if tg_op = 'INSERT' then
    if new.game = 'matgo' then raise exception 'server owned match'; end if;
    return new;
  end if;
  if old.game = 'matgo' and (new.log is distinct from old.log or new.event_count is distinct from old.event_count
      or new.turn_seat is distinct from old.turn_seat or new.status is distinct from old.status
      or new.winner_seat is distinct from old.winner_seat or new.totals is distinct from old.totals
      or new.throws is distinct from old.throws or new.game is distinct from old.game) then
    raise exception 'server owned match';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_matgo() from public, anon, authenticated;
create trigger matches_guard_matgo before insert or update on public.matches
  for each row execute function public.matches_guard_matgo();

-- 맞고 한 차례(내기와 그 차례의 고르기·국진·고/스톱까지)는 90초다.
create or replace function public.turn_limit_ms(p_game text)
returns integer language sql immutable set search_path = '' as $$
  select case when p_game = 'yacht' then 60000 when p_game = 'matgo' then 90000 else 30000 end;
$$;
revoke execute on function public.turn_limit_ms(text) from public, anon;
grant execute on function public.turn_limit_ms(text) to authenticated;

-- 판 행에 공개 투영·차례·시계·끝을 쓴다. 차례 좌석이 바뀌거나 새로 나눴거나 끝났을 때만 시계를 step하고,
-- 같은 차례 안의 물음은 마감을 새로 채우지 않는다(matches_tick_turn의 2좌석 갈래와 같다).
create or replace function public.matgo_write(p_match uuid, p_state jsonb, p_clock jsonb, p_mover integer, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare c jsonb := p_clock; nxt integer := public.matgo_current_seat(p_state);
  finished boolean := p_state -> 'phase' ->> 'type' = 'finished';
  new_deal boolean := exists (select 1 from jsonb_array_elements(p_state -> 'events') e where e ->> 'type' = 'nagari');
  reason text;
begin
  if c is not null and c ->> 'end' is null then
    if finished then
      c := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play', 'actors', '[]'::jsonb,
        'limitMs', public.turn_limit_ms('matgo'), 'moved', p_mover, 'started', true), p_now) -> 'clock';
      if c ->> 'end' is null then
        c := c || '{"deadline":null,"leftMs":null,"actors":[],"awaySince":[null,null]}'::jsonb;
      end if;
    elsif nxt is distinct from p_mover or new_deal then
      c := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play', 'actors', jsonb_build_array(nxt),
        'limitMs', public.turn_limit_ms('matgo'), 'moved', p_mover, 'started', true), p_now) -> 'clock';
    else
      c := c || '{"started":true}'::jsonb;
    end if;
  end if;
  reason := c -> 'end' ->> 'reason';
  update public.matgo_secrets set state = p_state, updated_at = now() where match_id = p_match;
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set log = log || jsonb_build_object('matgo', public.matgo_view(p_state)),
         event_count = event_count + 1,
         turn_seat = case when finished or reason is not null then null else nxt end,
         clock = c,
         status = case when reason = 'void' then 'abandoned' when reason is not null or finished then 'finished' else status end,
         winner_seat = case when reason is not null then (c -> 'end' ->> 'winner')::smallint
                            when finished then (p_state -> 'phase' ->> 'winner')::smallint else winner_seat end,
         end_reason = reason
   where id = p_match;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.matgo_write(uuid, jsonb, jsonb, integer, timestamptz) from public, anon, authenticated;

-- 선이 정해지면 서버가 섞어 나눈다. 총통 물음이 후에게 있으면 시계도 그 좌석의 차례로 다시 건다.
-- 맞고는 첫 수 전에 손패를 이미 받으므로 나누는 순간 판이 시작된다(시계 started). 그 뒤의 나가기·자리 비움은 무효가 아니라
-- 남은 사람의 승리라서, 패를 보고 공짜로 판을 깨지 못한다(사용자 결정 2026-10-31).
create or replace function public.matgo_begin(p_match uuid, p_dealer integer, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare s jsonb := public.matgo_new_deal(p_dealer, 1); m public.matches; v_seat integer; c jsonb;
begin
  insert into public.matgo_secrets(match_id, state) values (p_match, s)
  on conflict (match_id) do update set state = excluded.state, updated_at = now();
  select * into m from public.matches where id = p_match for update;
  v_seat := public.matgo_current_seat(s);
  c := m.clock;
  if v_seat is distinct from p_dealer and c is not null then
    c := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play', 'actors', jsonb_build_array(v_seat),
      'limitMs', public.turn_limit_ms('matgo'), 'started', false), p_now) -> 'clock';
  end if;
  if c is not null then c := c || '{"started":true}'::jsonb; end if;
  perform set_config('yacht.clock', 'on', true);
  update public.matches set log = log || jsonb_build_object('matgo', public.matgo_view(s)), event_count = 1, turn_seat = v_seat, clock = c
   where id = p_match;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.matgo_begin(uuid, integer, timestamptz) from public, anon, authenticated;

create or replace function public.rps_choose_as(p_match uuid, p_first boolean, p_seat smallint, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  m public.matches;
  v_seat integer := p_seat;
  v_winner integer;
  v_first integer;
  v_seed bigint;
  v_opening jsonb;
begin
  if p_seat is null or p_seat not in (0, 1) then raise exception 'invalid seat'; end if;
  if p_first is null then raise exception 'invalid choice'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if m.status <> 'playing' or m.opening is null then raise exception 'opening unavailable'; end if;
  if m.opening ->> 'firstSeat' is not null then raise exception 'opening is decided'; end if;
  v_winner := (m.opening ->> 'winner')::integer;
  if v_winner is distinct from v_seat then raise exception 'only winner can choose'; end if;
  v_first := case when p_first then v_winner else 1 - v_winner end;
  v_seed := floor(random() * 4294967296)::bigint;
  v_opening := m.opening || jsonb_build_object('firstSeat', v_first, 'seed', v_seed);
  perform set_config('yacht.opening', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = public.opening_clock(m.clock, v_opening, m.game, p_now), opening = v_opening,
         log = jsonb_set(log, '{opening}', jsonb_build_object('firstSeat', v_first, 'seed', v_seed)),
         turn_seat = v_first
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  -- 맞고는 공개된 seed를 쓰지 않고 서버의 난수로 섞어 나눈다.
  if m.game = 'matgo' then perform public.matgo_begin(p_match, v_first, p_now); end if;
  return v_opening;
end;
$$;
revoke execute on function public.rps_choose_as(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

-- 부른 사람 좌석의 손패와 공개 투영. 나누기 전이면 손패가 비고 view가 null이다.
create or replace function public.matgo_snapshot(p_match uuid, p_seat integer)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('seat', p_seat, 'revision', m.event_count, 'view', m.log -> 'matgo',
                            'hand', coalesce(s.state -> 'hands' -> p_seat, '[]'::jsonb))
    from public.matches m left join public.matgo_secrets s on s.match_id = m.id
   where m.id = p_match;
$$;
revoke execute on function public.matgo_snapshot(uuid, integer) from public, anon, authenticated;

create or replace function public.matgo_seat(p_match uuid)
returns integer language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; s integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match;
  s := case when m.id is null or m.game <> 'matgo' then null else public.seat_in(m, v_uid) end;
  if s is null then raise exception 'not a participant'; end if;
  return s;
end;
$$;
revoke execute on function public.matgo_seat(uuid) from public, anon, authenticated;

create or replace function public.matgo_hand(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  return public.matgo_snapshot(p_match, public.matgo_seat(p_match));
end;
$$;
revoke execute on function public.matgo_hand(uuid) from public, anon;
grant execute on function public.matgo_hand(uuid) to authenticated;

-- 앱이 본 상태 번호(event_count)와 함께 수를 보낸다. 판정·뒤집기·점수·끝은 서버가 정한다.
create or replace function public.matgo_move(p_match uuid, p_revision integer, p_move jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seat integer := public.matgo_seat(p_match); m public.matches; s jsonb; ns jsonb; c jsonb;
begin
  -- 이미 지난 세 번째 마감이나 자리 비움 소진을 뒤늦은 수로 피하지 못한다.
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or not (m.log ? 'matgo') then raise exception 'match not playing'; end if;
  if p_revision is distinct from m.event_count then raise exception 'stale revision'; end if;
  select state into s from public.matgo_secrets where match_id = p_match for update;
  if public.matgo_current_seat(s) is distinct from v_seat then raise exception 'not your turn'; end if;
  ns := public.matgo_apply(s, v_seat, p_move);
  -- 차례 주인이 직접 둔 수는 접속 소식이기도 하다.
  insert into public.match_presence(match_id, seat, seen_at) values (p_match, v_seat, now())
  on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
  c := m.clock;
  if c is not null and c ->> 'end' is null then
    c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', v_seat, 'present', true), now()) -> 'clock';
  end if;
  perform public.matgo_write(p_match, ns, c, v_seat, now());
  return public.matgo_snapshot(p_match, v_seat);
end;
$$;
revoke execute on function public.matgo_move(uuid, integer, jsonb) from public, anon;
grant execute on function public.matgo_move(uuid, integer, jsonb) to authenticated;

-- ── 3부: 대신 두기·나가기·정산 ──────────────────────────────────────────────────
-- 시간이 넘은 차례는 서버가 정한 수(matgo_default_move)로 차례 좌석이 바뀌거나 새로 나누거나 끝날 때까지 이어 두고,
-- 그 사이의 사건을 이어 붙여 행 하나로 쓴다. 이미 놓친 차례라 시계는 다시 세지 않는다.
create or replace function public.matgo_substitute(p_match uuid, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; s jsonb; seat integer; events jsonb := '[]'; i integer := 0;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or not (m.log ? 'matgo') then return; end if;
  select state into s from public.matgo_secrets where match_id = p_match for update;
  seat := public.matgo_current_seat(s);
  if seat is null then return; end if;
  loop
    s := public.matgo_apply(s, seat, public.matgo_default_move(s));
    events := events || (s -> 'events');
    i := i + 1;
    exit when public.matgo_current_seat(s) is distinct from seat or s -> 'phase' ->> 'type' = 'finished'
           or exists (select 1 from jsonb_array_elements(s -> 'events') e where e ->> 'type' = 'nagari') or i >= 20;
  end loop;
  perform public.matgo_write(p_match, s || jsonb_build_object('events', events), m.clock, seat, p_now);
end;
$$;
revoke execute on function public.matgo_substitute(uuid, timestamptz) from public, anon, authenticated;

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
    -- 맞고는 차례 주인 기기가 대신 두지 않고 서버가 둔다. 세 번째 초과는 tick이 이미 끝냈다.
    if m.game = 'matgo' and m.log ? 'matgo' and c ->> 'end' is null and c ->> 'phase' = 'play'
       and (c ->> 'turnMissed')::boolean and not coalesce((m.clock ->> 'turnMissed')::boolean, false) then
      perform public.matgo_substitute(p_match, p_now);
    end if;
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
  return jsonb_build_object('clock', m.clock, 'now', p_now, 'status', m.status,
    'winnerSeat', m.winner_seat, 'eventCount', m.event_count, 'revision', m.updated_at);
end;
$$;
revoke execute on function public.clock_tick_as(uuid, timestamptz) from public, anon, authenticated;

-- 2좌석 맞고 판도 나갈 수 있다. 패를 나누기 전(가위바위보 중)이면 무효로 모두 돌려받고, 그 뒤면 남은 사람이 이긴다.
create or replace function public.leave_match(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; c jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if m.seat_count = 2 and m.tournament_id is null and m.game <> 'matgo' then raise exception 'not a group match'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  if m.seat_count = 2 then
    if m.status = 'playing' and m.clock is not null and m.clock ->> 'end' is null then
      c := jsonb_set(m.clock, array['present', s::text], 'false'::jsonb);
      c := c || jsonb_build_object('deadline', null, 'end',
        case when m.game = 'matgo' and not coalesce((m.clock ->> 'started')::boolean, false)
             then jsonb_build_object('reason', 'void', 'winner', null)
             else jsonb_build_object('reason', 'away', 'winner', 1 - s) end);
      perform public.clock_store(p_match, c);
    end if;
    return public.clock_tick_as(p_match, now());
  end if;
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

-- 진 사람 묶음에서 min(금액, 묶음)만 이긴 사람에게 옮기고 나머지와 이긴 사람 묶음은 돌려준다(settle_pay와 같은 내역).
create or replace function public.matgo_settle_pay(p_match uuid, p_winner smallint, p_amount bigint)
returns text language plpgsql security definer set search_path = '' as $$
declare hw public.stake_holds; hl public.stake_holds; v_pay bigint; v_loser_balance bigint;
begin
  if p_winner is not null then
    select * into hw from public.stake_holds where match_id = p_match and seat = p_winner;
    select * into hl from public.stake_holds where match_id = p_match and seat = 1 - p_winner;
  end if;
  if hw.match_id is null or hl.match_id is null or coalesce(p_amount, 0) <= 0 then
    perform public.stake_release(p_match);
    return 'refunded';
  end if;
  v_pay := least(p_amount, hl.amount);
  delete from public.stake_holds where match_id = p_match;
  update public.wallets set held = held - hw.amount, balance = balance + hw.amount where uid = hw.uid;
  update public.wallets set held = held - hl.amount, balance = balance + (hl.amount - v_pay) where uid = hl.uid
  returning balance + held into v_loser_balance;
  perform public.wallet_credit(hw.uid, v_pay, 'win', 'matgo', p_match, public.account_display_name(hl.uid));
  insert into public.wallet_entries(uid, amount, balance_after, kind, game, match_id, opponent)
  values (hl.uid, -v_pay, v_loser_balance, 'loss', 'matgo', p_match, public.account_display_name(hw.uid));
  return 'settled';
end;
$$;
revoke execute on function public.matgo_settle_pay(uuid, smallint, bigint) from public, anon, authenticated;

-- 점수는 서버가 계산했으므로 결과 보고·다툼 없이 곧바로 정산한다. 서버가 끝낸 판(나가기·시간 초과·자리 비움)은
-- 점당 × 7 × 그때의 나가리 배수, 그 밖은 결과 점수 × 점당이다.
create or replace function public.matgo_settle(p_match uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare m public.matches; s jsonb; v_amount bigint;
begin
  select * into m from public.matches where id = p_match;
  if m.status = 'abandoned' or m.winner_seat is null then
    perform public.stake_release(p_match);
    return 'refunded';
  end if;
  select state into s from public.matgo_secrets where match_id = p_match;
  if m.end_reason in ('timeout', 'away', 'last') then
    v_amount := m.stake::bigint * 7 * coalesce((s ->> 'nagari')::integer, 1);
  else
    v_amount := (s -> 'result' ->> 'points')::bigint * m.stake;
  end if;
  return public.matgo_settle_pay(p_match, m.winner_seat, v_amount);
end;
$$;
revoke execute on function public.matgo_settle(uuid) from public, anon, authenticated;

create or replace function public.matches_stake_settle()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is null or old.status not in ('waiting', 'playing') or new.status not in ('finished', 'abandoned')
     or exists (select 1 from public.match_settlements s where s.match_id = new.id) then
    return null;
  end if;
  if new.game = 'matgo' then
    insert into public.match_settlements(match_id, state, resolved_at) values (new.id, public.matgo_settle(new.id), now());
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
