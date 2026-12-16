-- 사과 게임 온라인 대전. 서버가 판을 만들고 지우기를 판정하며 끝 시각과 정산을 정하는 2–4인 사과 방을 연다.
-- 판정 함수와 서버 판은 20261123_apple_engine.sql에 있다. 이 파일은 방·시작(1부), 지우기·신고·끝(2부), 시계·나가기·정산(3부)이다.
-- 예전 앱(빌드 ≤35)은 사과 규칙 버전을 보내지 않으므로 사과 방에 앉지 못하고, p_apple 없이 부르는 my_invites에는 사과 초대가 없다.
-- 바꾸는 기존 함수는 가장 마지막 정의(20261102·20261107·20261114·20261117·20261120) 위에서 필요한 줄만 고친다.
-- 설계: docs/superpowers/specs/2026-12-17-apple-online-design.md.

-- ── 1부: 방·시작 ─────────────────────────────────────────────────────────────────
-- 사과 판돈은 기본 분기(1만·5만·10만·50만 원)이고 쓸 수 있는 돈이 판돈 이상이어야 한다(stake_allowed·stake_minimum 그대로).
alter table public.matches drop constraint if exists matches_game_check;
alter table public.matches add constraint matches_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes', 'apple'));
alter table public.rooms drop constraint if exists rooms_game_check;
alter table public.rooms add constraint rooms_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes', 'apple'));

-- 좌석마다의 서버 판(행 우선 columns × rows 칸, 0은 빈 칸, 1–9는 사과). 모든 좌석이 같은 판에서 시작해 각자 지운다.
-- 판 행(matches.log.apple)은 지울 때마다 모든 좌석에 방송되므로 판은 여기에 두고 앱에는 닫는다. 앱은 apple_state·apple_clear의
-- 응답으로 자기 판만 받는다.
create table public.apple_boards (
  match_id uuid not null references public.matches(id) on delete cascade,
  seat smallint not null,
  cells jsonb not null,
  primary key (match_id, seat)
);
alter table public.apple_boards enable row level security;
revoke all on table public.apple_boards from public, anon, authenticated;

-- 사과 판은 가위바위보(opening)가 없는 판돈 판이다. 판 행은 서버만 만들므로(matches_guard_apple) 앱이 가위바위보 없는 판돈 판을
-- 만들지는 못한다.
create or replace function public.matches_stake_check()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- 판돈 판은 서버 시계가 끝을 정하도록 가위바위보가 있는 방만 허락한다. 사과 판은 가위바위보 없이 서버의 끝 시각이 끝을 정한다.
  if new.stake is not null and (not public.stake_allowed(new.game, new.stake) or (new.opening is null and new.game <> 'apple')) then
    raise exception 'invalid stake';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_stake_check() from public, anon, authenticated;

-- 맞고·섯다·뱀주사위·사과 판의 판돈은 각자의 시작 함수가 좌석마다 정해 묶는다.
create or replace function public.matches_stake_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null and new.seat_count = 2 and new.game not in ('matgo', 'seotda', 'snakes', 'apple') then
    if not public.is_account(new.host_uid) then raise exception 'account required'; end if;
    perform public.stake_take(new.id, 0::smallint, new.host_uid, new.stake);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_stake_hold() from public, anon, authenticated;

-- 사과 방은 사과 규칙 버전 1을 아는 앱만 만들거나 앉는다.
create or replace function public.apple_room_check(p_game text, p_rules_versions jsonb)
returns void language plpgsql immutable set search_path = '' as $$
begin
  if p_game <> 'apple' then return; end if;
  if public.room_rules_version(p_rules_versions, 'apple') is distinct from 1 then raise exception 'rules version mismatch'; end if;
end;
$$;
revoke execute on function public.apple_room_check(text, jsonb) from public, anon, authenticated;

-- 사과 방은 2–4인이다. 시그니처가 그대로라 지우지 않는다.
create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null, p_snakes_map text default null, p_archery_venue text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes', 'apple') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or not public.stake_allowed(p_game, p_stake) then raise exception 'invalid stake'; end if;
  if p_capacity is null or not (p_capacity = 2 or (p_game = 'yacht' and p_capacity between 3 and 4)
                                or (p_game in ('omok', 'alkkagi', 'archery') and p_capacity = 4)
                                or (p_game in ('seotda', 'snakes', 'apple') and p_capacity between 3 and 4)) then
    raise exception 'invalid capacity';
  end if;
  if p_game = 'snakes' and (p_snakes_map is null or p_snakes_map not in ('gym', 'ice', 'pool', 'workshop', 'moon', 'random')) then
    raise exception 'invalid map';
  end if;
  if p_game = 'archery' and p_archery_venue is not null and p_archery_venue not in ('dusk','forest','snow','coast','random') then raise exception 'invalid venue'; end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.matgo_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.seotda_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.snakes_room_check(p_game, p_rules_versions);
  perform public.apple_room_check(p_game, p_rules_versions);
  if coalesce((select balance from public.wallets where uid = v_uid), 0) < public.stake_minimum(p_game, p_stake) then
    raise exception 'insufficient funds';
  end if;
  perform public.room_leave_others(v_uid, null);
  if p_password is not null then v_salt := gen_random_uuid()::text; end if;
  insert into public.rooms(game, title, capacity, stake, password_salt, password_hash, host_uid, snakes_map, archery_venue)
  values (p_game, v_title, p_capacity, p_stake, v_salt,
          case when p_password is null then null else public.room_password_hash(v_salt, p_password) end, v_uid,
          case when p_game = 'snakes' then p_snakes_map end, case when p_game = 'archery' then p_archery_venue end)
  returning id into v_id;
  insert into public.room_seats(room_id, seat, uid, rules_version)
  values (v_id, 0, v_uid, public.room_rules_version(p_rules_versions, p_game));
  return v_id;
end;
$$;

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
  perform public.seotda_room_check(r.game, r.stake, p_uid, p_rules_versions);
  perform public.snakes_room_check(r.game, p_rules_versions);
  perform public.apple_room_check(r.game, p_rules_versions);
  if coalesce((select balance from public.wallets where uid = p_uid), 0) < public.stake_minimum(r.game, r.stake) then
    raise exception 'insufficient funds';
  end if;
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

-- 서버가 컴퓨터를 실시간으로 움직일 장치가 없으므로 사과 방에는 컴퓨터 좌석을 두지 않는다.
create or replace function public.add_room_bot(p_room uuid, p_level text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public.require_room_host(p_room); v_seat smallint;
begin
  if r.game = 'apple' then raise exception 'bots not allowed'; end if;
  if p_level not in ('easy', 'normal', 'hard') then raise exception 'invalid level'; end if;
  select min(g.n)::smallint into v_seat from generate_series(0, r.capacity - 1) g(n)
   where not exists (select 1 from public.room_seats s where s.room_id = p_room and s.seat = g.n);
  if v_seat is null then raise exception 'room full'; end if;
  insert into public.room_seats(room_id, seat, bot_level, ready) values (p_room, v_seat, p_level, true);
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.add_room_bot(uuid, text) from public, anon;
grant execute on function public.add_room_bot(uuid, text) to authenticated;

-- 예전 앱은 p_apple 없이(0–3인자) 부르므로 사과 초대를 받지 않는다. 새 앱은 넷 다 참으로 부른다.
drop function if exists public.my_invites(boolean, boolean, boolean);
create or replace function public.my_invites(p_matgo boolean default false, p_seotda boolean default false, p_snakes boolean default false,
                                             p_apple boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', i.id, 'roomId', r.id, 'fromName', public.account_display_name(i.from_uid), 'title', r.title, 'game', r.game,
             'seated', (select count(*) from public.room_seats s where s.room_id = r.id), 'capacity', r.capacity, 'stake', r.stake,
             'snakesMap', r.snakes_map, 'archeryVenue', r.archery_venue)
             order by i.created_at desc)
      from public.room_invites i join public.rooms r on r.id = i.room_id
     where i.to_uid = v_uid and r.status = 'waiting' and (coalesce(p_matgo, false) or r.game <> 'matgo')
       and (coalesce(p_seotda, false) or r.game <> 'seotda')
       and (coalesce(p_snakes, false) or r.game <> 'snakes')
       and (coalesce(p_apple, false) or r.game <> 'apple')
       and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null and public.blocked_between(s.uid, v_uid))),
    '[]'::jsonb);
end;
$$;
revoke execute on function public.my_invites(boolean, boolean, boolean, boolean) from public, anon;
grant execute on function public.my_invites(boolean, boolean, boolean, boolean) to authenticated;

-- 앱은 사과 판 행을 만들거나 로그·점수·상태를 쓰지 못한다. 지우기는 apple_clear, 신고는 apple_done으로만 보낸다.
create or replace function public.matches_guard_apple()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if tg_op = 'INSERT' then
    if new.game = 'apple' then raise exception 'server owned match'; end if;
    return new;
  end if;
  if old.game = 'apple' and (new.log is distinct from old.log or new.event_count is distinct from old.event_count
      or new.turn_seat is distinct from old.turn_seat or new.status is distinct from old.status
      or new.winner_seat is distinct from old.winner_seat or new.totals is distinct from old.totals
      or new.game is distinct from old.game) then
    raise exception 'server owned match';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_apple() from public, anon, authenticated;
create trigger matches_guard_apple before insert or update on public.matches
  for each row execute function public.matches_guard_apple();

-- 사람 둘 이상(컴퓨터 없음)의 사과 방을 시작한다. 서버가 판 하나를 만들어 좌석마다 같은 판을 apple_boards에 두고, 시작 시각(지금 + 5초)과
-- 끝 시각(시작 + 90초)을 log.apple에 적으며(앱의 p_log는 쓰지 않는다), 사람마다 판돈 그대로 묶는다. 시작하는 순간 쓸 수 있는 돈이
-- 판돈보다 적은 사람이 있으면 아무것도 묶지 않는다. 시계는 턴이 없는 시계(actors = [], deadline = 끝 시각, started = true)라서
-- 앱의 서버 시각 동기화·접속 표시·끝 시각의 match_tick과 clock_sweep을 그대로 쓰고, 시작 뒤 나가기가 무효가 되지 않는다.
create or replace function public.apple_start_room(r public.rooms)
returns jsonb language plpgsql security definer set search_path = '' set timezone = 'UTC' as $$
declare m public.matches; v_code text; v_uids uuid[]; v_seats jsonb; v_human record; v_guest uuid; v_cells jsonb; v_clock jsonb; v_log jsonb;
  v_n integer := r.capacity; v_starts timestamptz := now() + interval '5 seconds'; v_ends timestamptz;
begin
  if exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is null) then raise exception 'bots not allowed'; end if;
  v_ends := v_starts + interval '90 seconds';
  select array_agg(s.uid order by s.seat),
         jsonb_agg(jsonb_build_object(
           'seat', s.seat, 'uid', s.uid, 'name', public.account_display_name(s.uid),
           'avatarStyle', (select a.avatar_style from public.accounts a where a.uid = s.uid),
           'bot', null, 'dropped', false, 'rank', null) order by s.seat)
    into v_uids, v_seats
    from public.room_seats s where s.room_id = r.id;
  perform public.ensure_match_available(v_uids, null, null);
  if exists (select 1 from public.room_seats s left join public.wallets w on w.uid = s.uid
              where s.room_id = r.id and coalesce(w.balance, 0) < public.stake_minimum(r.game, r.stake)) then
    raise exception 'insufficient funds';
  end if;
  delete from public.matches where host_uid = r.host_uid and status = 'waiting';
  v_log := jsonb_build_object('apple', jsonb_build_object(
    'rulesVersion', 1, 'columns', 9, 'rows', 14, 'startsAt', v_starts, 'endsAt', v_ends,
    'scores', (select jsonb_agg(0) from generate_series(1, v_n)),
    'done', (select jsonb_agg(false) from generate_series(1, v_n)),
    'left', (select jsonb_agg(false) from generate_series(1, v_n)),
    'ending', null));
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      if v_n = 2 then
        insert into public.matches(code, host_uid, host_name, game, log, stake, room_id, seat_count, totals)
        values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'apple', v_log, r.stake, r.id, 2, array[0, 0])
        returning * into m;
      else
        insert into public.matches(code, host_uid, host_name, game, log, stake, room_id, seat_count, seat_uids, seats, totals)
        values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'apple', v_log, r.stake, r.id, v_n, v_uids, v_seats,
                array_fill(0, array[v_n]))
        returning * into m;
      end if;
      exit;
    exception when unique_violation then
      if sqlerrm not like '%code%' then raise; end if;
    end;
  end loop;
  v_cells := public.apple_cells(9, 14);
  insert into public.apple_boards(match_id, seat, cells) select m.id, g, v_cells from generate_series(0, v_n - 1) g;
  -- 판 좌석: 2좌석 행은 seat_in대로 방장이 0, 손님이 1이다. N좌석 행은 방 좌석 번호가 곧 판 좌석이다.
  for v_human in select case when v_n = 2 then (case when s.uid = r.host_uid then 0 else 1 end) else s.seat end::smallint as seat,
                        s.uid
                   from public.room_seats s
                  where s.room_id = r.id order by 1 loop
    perform public.stake_take(m.id, v_human.seat, v_human.uid, r.stake);
  end loop;
  v_clock := public.clock_step(case when v_n > 2 then public.clock_initial(array_fill(false, array[v_n])) end,
               '{"type":"step","phase":"play","actors":[],"limitMs":90000,"started":true}'::jsonb, now()) -> 'clock';
  v_clock := v_clock || jsonb_build_object('deadline', v_ends);
  perform set_config('yacht.clock', 'on', true);
  if v_n = 2 then
    select s.uid into v_guest from public.room_seats s where s.room_id = r.id and s.uid <> r.host_uid order by s.seat limit 1;
    update public.matches
       set clock = v_clock, guest_uid = v_guest, guest_name = public.account_display_name(v_guest), status = 'playing'
     where id = m.id
     returning * into m;
  else
    update public.matches set clock = v_clock, status = 'playing' where id = m.id returning * into m;
  end if;
  perform set_config('yacht.clock', 'off', true);
  update public.rooms set status = 'playing', current_match = m.id where id = r.id;
  return jsonb_build_object('kind', 'match', 'match', to_jsonb(m));
end;
$$;
revoke execute on function public.apple_start_room(public.rooms) from public, anon, authenticated;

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
  -- 사과 게임은 서버가 판을 만들고 끝 시각을 정하는 판이다(컴퓨터 좌석은 없다).
  if r.game = 'apple' then
    return public.apple_start_room(r);
  end if;
  select count(*) into v_humans from public.room_seats where room_id = p_room and uid is not null;
  select s.bot_level into v_bot from public.room_seats s where s.room_id = p_room and s.uid is null order by s.seat limit 1;
  -- 사람 하나의 뱀주사위 기기 판은 서버가 맵을 정해 준다(무작위 방은 판마다 다시 뽑는다).
  if r.capacity = 2 and v_bot is not null then
    update public.rooms set status = 'playing', current_match = null where id = p_room;
    return jsonb_build_object('kind', 'bot', 'level', v_bot)
      || case when r.game = 'archery' then jsonb_build_object('archeryVenue', r.archery_venue) else '{}'::jsonb end
      || case when r.game = 'snakes' then jsonb_build_object('map', public.snakes_pick_map(r.snakes_map)) else '{}'::jsonb end;
  end if;
  if r.capacity > 2 and v_humans = 1 then
    update public.rooms set status = 'playing', current_match = null where id = p_room;
    return jsonb_build_object('kind', 'bot', 'level', v_bot,
      'bots', (select jsonb_agg(bot_level order by seat) from public.room_seats where room_id = p_room and uid is null))
      || case when r.game = 'snakes' then jsonb_build_object('map', public.snakes_pick_map(r.snakes_map)) else '{}'::jsonb end;
  end if;
  -- 사람 둘의 맞고는 서버가 패를 쥐는 판이다.
  if r.game = 'matgo' then
    return public.matgo_start_room(r);
  end if;
  -- 사람이 둘 이상인 섯다는 서버가 패를 쥐는 판이다(자리 둘은 2좌석 행, 셋·넷은 N좌석 행).
  if r.game = 'seotda' then
    return public.seotda_start_room(r);
  end if;
  -- 사람이 둘 이상인 뱀주사위는 서버가 굴리는 판이다(자리 둘은 2좌석 행, 셋·넷은 N좌석 행).
  if r.game = 'snakes' then
    return public.snakes_start_room(r);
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
      insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count, seat_uids, seats, archery_venue)
      values (v_code, r.host_uid, public.account_display_name(r.host_uid), r.game, p_log,
              public.opening_initial(r.capacity), r.stake, p_room, r.capacity, v_uids, v_seats, r.archery_venue)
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

notify pgrst, 'reload schema';
