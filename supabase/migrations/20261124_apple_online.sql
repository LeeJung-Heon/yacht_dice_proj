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

-- ── 2부: 지우기·신고·끝 ──────────────────────────────────────────────────────────
-- 판 행에 서버가 바꾼 열을 한 번에 쓴다. 받아들인 지우기, 신고, 나가기는 판 행을 이 쓰기 한 번으로만 바꾼다.
create or replace function public.apple_store(m public.matches)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set log = m.log, event_count = m.event_count, totals = m.totals, status = m.status, winner_seat = m.winner_seat,
         seats = m.seats, clock = m.clock, end_reason = m.end_reason
   where id = m.id;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.apple_store(public.matches) from public, anon, authenticated;

-- 판 행을 끝난 모양으로 바꾼다(쓰지는 않는다). log.apple.ending에 끝난 이유(time·done)를 적고 마감을 지운다. 2좌석은 점수가 높은
-- 좌석이 이기고(같으면 승자 없음), N좌석은 남은 좌석의 순위를 점수로 채우고 승자는 사람 1등 중 가장 낮은 좌석이다
-- (group_drop_row의 "앱이 끝낸 판"과 같은 규칙). end_reason은 시계가 끝낸 판에만 쓰므로 비워 둔다.
create or replace function public.apple_finished(m public.matches, p_ending text)
returns public.matches language plpgsql stable set search_path = '' as $$
declare x record;
begin
  m.status := 'finished';
  m.log := jsonb_set(m.log, '{apple,ending}', to_jsonb(p_ending));
  m.clock := m.clock || '{"deadline":null,"leftMs":null}'::jsonb;
  m.event_count := m.event_count + 1;
  m.end_reason := null;
  if m.seat_count > 2 then
    for x in select (e ->> 'seat')::integer as seat, (e ->> 'rank')::integer as r from jsonb_array_elements(public.group_ranking(m)) e loop
      m.seats := jsonb_set(m.seats, array[x.seat::text, 'rank'], to_jsonb(x.r));
    end loop;
    m.winner_seat := (public.group_winners(m))[1];
  else
    m.winner_seat := case when m.totals[1] > m.totals[2] then 0 when m.totals[1] < m.totals[2] then 1 end;
  end if;
  return m;
end;
$$;
revoke execute on function public.apple_finished(public.matches, text) from public, anon, authenticated;

-- 진행 중인 판을 time(끝 시각 + 1초가 지남)이나 done(나가지 않은 좌석이 모두 막힘 신고)으로 끝낸다. 상태가 바뀌면
-- rooms_match_ended가 방을 대기로 되돌리고 matches_stake_settle이 곧바로 정산한다.
create or replace function public.apple_finish(p_match uuid, p_ending text)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or not (m.log ? 'apple') then return; end if;
  perform public.apple_store(public.apple_finished(m, p_ending));
end;
$$;
revoke execute on function public.apple_finish(uuid, text) from public, anon, authenticated;

-- 로그인한 사람의 판 좌석. 2좌석은 방장 0·손님 1, N좌석은 seat_uids의 좌석이다(나간 사람도 자기 좌석을 읽는다).
create or replace function public.apple_seat(p_match uuid)
returns integer language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; s integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match;
  s := case when m.id is null or m.game <> 'apple' or not (m.log ? 'apple') then null else public.seat_in(m, v_uid) end;
  if s is null then raise exception 'not a participant'; end if;
  return s;
end;
$$;
revoke execute on function public.apple_seat(uuid) from public, anon, authenticated;

-- 부른 좌석의 스냅샷(앱과 서버가 만나는 경계, 설계 2.4). board는 그 좌석의 서버 판이고 AppleGame.State의 Codable 모양이다.
-- ending은 log.apple.ending(time·done)이 있으면 그것, 없으면 시계의 끝(away·last·void)이고 진행 중이면 null이다.
-- ranks는 finished일 때만 있다: N좌석은 seats[].rank, 2좌석은 점수로 정하되(같으면 [1, 1]) 나가기로 끝난 판은 이긴 좌석이 1이다.
create or replace function public.apple_snapshot(p_match uuid, p_seat integer)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
           'seat', p_seat, 'revision', m.event_count, 'status', m.status,
           'board', jsonb_build_object('columns', m.log -> 'apple' -> 'columns', 'rows', m.log -> 'apple' -> 'rows', 'cells', b.cells,
                                       'score', m.log -> 'apple' -> 'scores' -> p_seat),
           'scores', m.log -> 'apple' -> 'scores', 'done', m.log -> 'apple' -> 'done', 'left', m.log -> 'apple' -> 'left',
           'startsAt', m.log -> 'apple' -> 'startsAt', 'endsAt', m.log -> 'apple' -> 'endsAt',
           'ending', case when m.status <> 'playing'
                          then coalesce(nullif(m.log -> 'apple' -> 'ending', 'null'::jsonb), m.clock -> 'end' -> 'reason', 'null'::jsonb) end,
           'ranks', case when m.status <> 'finished' then null
                         when m.seat_count > 2 then (select jsonb_agg(e -> 'rank' order by (e ->> 'seat')::integer) from jsonb_array_elements(m.seats) e)
                         when m.clock -> 'end' ->> 'reason' is not null and m.winner_seat is not null
                           then case m.winner_seat when 0 then '[1, 2]'::jsonb else '[2, 1]'::jsonb end
                         when m.totals[1] > m.totals[2] then '[1, 2]'::jsonb
                         when m.totals[1] < m.totals[2] then '[2, 1]'::jsonb
                         else '[1, 1]'::jsonb end)
    from public.matches m
    left join public.apple_boards b on b.match_id = m.id and b.seat = p_seat
   where m.id = p_match;
$$;
revoke execute on function public.apple_snapshot(uuid, integer) from public, anon, authenticated;

create or replace function public.apple_state(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  return public.apple_snapshot(p_match, public.apple_seat(p_match));
end;
$$;
revoke execute on function public.apple_state(uuid) from public, anon;
grant execute on function public.apple_state(uuid) to authenticated;

-- 지우기 하나. 판 행을 잠가 여러 좌석의 동시 지우기를 한 줄로 세우고, 끝 시각은 시계를 다시 쓰지 않고 직접 본다(설계 1.2):
-- 끝 시각 + 1초가 지났으면 곧바로 time으로 끝낸다. 시작 시각 ≤ 지금 < 끝 시각 + 1초이고 그 좌석이 신고·나가기 전이며
-- 서버 판에서 합이 10이면 그 좌석의 판과 점수를 바꿔 판 행을 한 번 쓴다. 그 밖의 거절은 아무것도 쓰지 않는다.
-- 같은 사각형을 두 번 보내면 두 번째는 합이 0이라 거절되므로 재전송이 안전하다.
create or replace function public.apple_clear(p_match uuid, p_min_column integer, p_min_row integer, p_max_column integer, p_max_row integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seat integer := public.apple_seat(p_match); m public.matches; a jsonb; v_now timestamptz := now(); v_cells jsonb; r jsonb;
  v_score integer;
begin
  select * into m from public.matches where id = p_match for update;
  a := m.log -> 'apple';
  if m.status = 'playing' and v_now >= (a ->> 'endsAt')::timestamptz + interval '1 second' then
    perform public.apple_finish(p_match, 'time');
    return public.apple_snapshot(p_match, v_seat) || '{"applied":false}'::jsonb;
  end if;
  if m.status <> 'playing' or v_now < (a ->> 'startsAt')::timestamptz
     or (a -> 'done' ->> v_seat)::boolean or (a -> 'left' ->> v_seat)::boolean then
    return public.apple_snapshot(p_match, v_seat) || '{"applied":false}'::jsonb;
  end if;
  select cells into v_cells from public.apple_boards where match_id = p_match and seat = v_seat;
  r := public.apple_apply(v_cells, (a ->> 'columns')::integer, (a ->> 'rows')::integer, p_min_column, p_min_row, p_max_column, p_max_row);
  if r is null then
    return public.apple_snapshot(p_match, v_seat) || '{"applied":false}'::jsonb;
  end if;
  update public.apple_boards set cells = r -> 'cells' where match_id = p_match and seat = v_seat;
  v_score := (a -> 'scores' ->> v_seat)::integer + (r ->> 'removed')::integer;
  m.log := jsonb_set(m.log, array['apple', 'scores', v_seat::text], to_jsonb(v_score));
  m.totals[v_seat + 1] := v_score;
  m.event_count := m.event_count + 1;
  perform public.apple_store(m);
  return public.apple_snapshot(p_match, v_seat) || '{"applied":true}'::jsonb;
end;
$$;
revoke execute on function public.apple_clear(uuid, integer, integer, integer, integer) from public, anon;
grant execute on function public.apple_clear(uuid, integer, integer, integer, integer) to authenticated;

-- "더 지울 수 없음" 신고. 서버는 검증하지 않고(거짓 신고는 본인만 손해다) 그 좌석의 지우기를 더 받지 않는다. 끝 시각은
-- apple_clear처럼 직접 보고, 나가지 않은 좌석이 모두 신고했으면 같은 쓰기에서 done으로 끝낸다. 이미 신고했으면 쓰지 않는다.
create or replace function public.apple_done(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seat integer := public.apple_seat(p_match); m public.matches; a jsonb; v_now timestamptz := now();
begin
  select * into m from public.matches where id = p_match for update;
  a := m.log -> 'apple';
  if m.status = 'playing' and v_now >= (a ->> 'endsAt')::timestamptz + interval '1 second' then
    perform public.apple_finish(p_match, 'time');
    return public.apple_snapshot(p_match, v_seat) || '{"applied":false}'::jsonb;
  end if;
  if m.status <> 'playing' or v_now < (a ->> 'startsAt')::timestamptz
     or (a -> 'done' ->> v_seat)::boolean or (a -> 'left' ->> v_seat)::boolean then
    return public.apple_snapshot(p_match, v_seat) || '{"applied":false}'::jsonb;
  end if;
  m.log := jsonb_set(m.log, array['apple', 'done', v_seat::text], 'true'::jsonb);
  m.event_count := m.event_count + 1;
  if not exists (select 1 from generate_series(0, m.seat_count - 1) s
                  where not (m.log -> 'apple' -> 'done' ->> s)::boolean and not (m.log -> 'apple' -> 'left' ->> s)::boolean) then
    m := public.apple_finished(m, 'done');
  end if;
  perform public.apple_store(m);
  return public.apple_snapshot(p_match, v_seat) || '{"applied":true}'::jsonb;
end;
$$;
revoke execute on function public.apple_done(uuid) from public, anon;
grant execute on function public.apple_done(uuid) to authenticated;

-- ── 3부: 시계·나가기·정산 ────────────────────────────────────────────────────────
-- 사과 판의 시계 확인(match_tick·match_presence·clock_sweep·leave_match가 clock_tick_as로 부른다). 끝 시각 + 1초가 지났으면 time으로
-- 끝내고, 아니면 접속 끊김만 판정한다. 시계의 deadline은 사과만 쓰는 끝 시각이라 tick에는 빼고 넘겨(턴 주인이 없는 시계에서
-- 마감 분기가 놓침을 세지 않게) 결과에 되돌린다. 접속 소식만 바뀌면 clock_store_drops가 판 행을 쓰지 않는다.
create or replace function public.apple_tick(p_match uuid, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; r jsonb;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or m.clock is null or not (m.log ? 'apple') then return; end if;
  if p_now >= (m.log -> 'apple' ->> 'endsAt')::timestamptz + interval '1 second' then
    perform public.apple_finish(p_match, 'time');
    return;
  end if;
  r := public.clock_step(m.clock || '{"deadline":null}'::jsonb, public.clock_tick_event(m), p_now);
  perform public.clock_store_drops(p_match, (r -> 'clock') || jsonb_build_object('deadline', m.clock -> 'deadline'),
                                   coalesce(r -> 'drops', '[]'::jsonb));
end;
$$;
revoke execute on function public.apple_tick(uuid, timestamptz) from public, anon, authenticated;

-- 스스로 나가기. 이미 나갔거나 끝난 판이면 그대로다.
-- 시작 시각 전: 판이 무효(void)이고 모두 돌려받는다.
-- 2좌석, 시작 뒤: 남은 사람이 곧바로 이긴다(away). 정산이 나간 사람의 판돈을 넘긴다.
-- N좌석, 시작 뒤: 나간 사람은 그 순간 판돈을 잃고(snakes_forfeit) 순위에서 빠진다. 사람이 하나 남으면 그 사람이 1등으로 끝나고(last),
-- 남은 사람이 모두 이미 신고했으면 같은 쓰기에서 done으로 끝난다.
create or replace function public.apple_leave(p_match uuid, p_seat integer, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; c jsonb;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or not (m.log ? 'apple') or (m.log -> 'apple' -> 'left' ->> p_seat)::boolean then return; end if;
  if m.seat_count > 2 and p_now >= (m.log -> 'apple' ->> 'startsAt')::timestamptz then
    perform public.snakes_forfeit(p_match, p_seat);
    select * into m from public.matches where id = p_match;
  end if;
  m.log := jsonb_set(m.log, array['apple', 'left', p_seat::text], 'true'::jsonb);
  m.event_count := m.event_count + 1;
  c := m.clock;
  if p_now < (m.log -> 'apple' ->> 'startsAt')::timestamptz then
    c := c || jsonb_build_object('deadline', null, 'end', jsonb_build_object('reason', 'void', 'winner', null));
    m.clock := c; m.status := 'abandoned'; m.winner_seat := null; m.end_reason := 'void';
    m.event_count := m.event_count + 1;
  elsif m.seat_count = 2 then
    c := jsonb_set(c, array['present', p_seat::text], 'false'::jsonb)
         || jsonb_build_object('deadline', null, 'end', jsonb_build_object('reason', 'away', 'winner', 1 - p_seat));
    m.clock := c; m.status := 'finished'; m.winner_seat := 1 - p_seat; m.end_reason := 'away';
    m.event_count := m.event_count + 1;
  else
    c := public.clock_drop(c, p_seat, 'left', 1, p_now, false);
    m := public.group_drop_row(m, c, jsonb_build_array(p_seat), m.event_count);
    if m.status <> 'playing' then
      m.event_count := m.event_count + 1;
    elsif not exists (select 1 from generate_series(0, m.seat_count - 1) s
                       where not (m.log -> 'apple' -> 'done' ->> s)::boolean and not (m.log -> 'apple' -> 'left' ->> s)::boolean) then
      m := public.apple_finished(m, 'done');
    end if;
  end if;
  perform public.apple_store(m);
end;
$$;
revoke execute on function public.apple_leave(uuid, integer, timestamptz) from public, anon, authenticated;

create or replace function public.clock_tick_as(p_match uuid, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; result jsonb; c jsonb; expired jsonb; s integer; r integer; winner integer;
begin
  select * into m from public.matches where id = p_match for update;
  -- 섯다 판(패를 나눈 뒤)은 섯다 시계 확인이 대신 고르기·일어나기까지 맡는다.
  if m.game = 'seotda' and m.status = 'playing' and m.clock is not null and m.log ? 'seotda' then
    perform public.seotda_tick(p_match, p_now);
    select * into m from public.matches where id = p_match;
    return jsonb_build_object('clock', m.clock, 'now', p_now, 'status', m.status,
      'winnerSeat', m.winner_seat, 'eventCount', m.event_count, 'revision', m.updated_at);
  end if;
  -- 뱀주사위 판(판을 연 뒤)은 뱀주사위 시계 확인이 대신 굴리기·나가기까지 맡는다.
  if m.game = 'snakes' and m.status = 'playing' and m.clock is not null and m.log ? 'snakes' then
    perform public.snakes_tick(p_match, p_now);
    select * into m from public.matches where id = p_match;
    return jsonb_build_object('clock', m.clock, 'now', p_now, 'status', m.status,
      'winnerSeat', m.winner_seat, 'eventCount', m.event_count, 'revision', m.updated_at);
  end if;
  -- 사과 판은 사과 시계 확인이 끝 시각의 끝과 접속 끊김 판정을 맡는다.
  if m.game = 'apple' and m.status = 'playing' and m.clock is not null and m.log ? 'apple' then
    perform public.apple_tick(p_match, p_now);
    select * into m from public.matches where id = p_match;
    return jsonb_build_object('clock', m.clock, 'now', p_now, 'status', m.status,
      'winnerSeat', m.winner_seat, 'eventCount', m.event_count, 'revision', m.updated_at);
  end if;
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

create or replace function public.leave_match(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; c jsonb; st jsonb; ns jsonb; chained jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if m.seat_count = 2 and m.tournament_id is null and m.game not in ('matgo', 'seotda', 'snakes', 'apple') then raise exception 'not a group match'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  -- 섯다는 패를 나눈 뒤면 그 사람만 그 판을 다이하고 일어나 판 칩을 곧바로 돌려받는다(낸 돈은 그 판이 끝나 정해진다).
  -- 2좌석은 경기가 끝나고, N좌석은 남은 사람들이 이어 친다(둘째로 마지막인 사람이면 그 판 뒤 끝난다).
  if m.game = 'seotda' and m.log ? 'seotda' then
    if m.status = 'playing' then
      select state into st from public.seotda_secrets where match_id = p_match for update;
      ns := public.seotda_leave(st, s);
      if ns is distinct from st then
        c := m.clock;
        if c is not null and c ->> 'end' is null then
          if m.seat_count = 2 then
            c := jsonb_set(c, array['present', s::text], 'false'::jsonb)
                 || jsonb_build_object('deadline', null, 'end', jsonb_build_object('reason', 'away', 'winner', 1 - s));
          elsif not coalesce((c -> 'dropped' ->> s::integer)::boolean, false) then
            c := public.clock_drop(c, s, 'left', coalesce((m.opening ->> 'direction')::integer, 1), now(), false);
          end if;
        end if;
        chained := public.seotda_bot_chain(ns || '{"events": []}'::jsonb, public.seotda_levels(m));
        ns := chained || jsonb_build_object('events', (ns -> 'events') || (chained -> 'events'));
        perform public.seotda_write(p_match, ns, c, null, now(),
                                    case when m.seat_count > 2 then jsonb_build_array(s) else '[]'::jsonb end);
      end if;
    end if;
    return public.clock_tick_as(p_match, now());
  end if;
  -- 뱀주사위는 판을 연 뒤면(첫 굴림 전이어도) 그 사람만 나가 말이 빠지고 판돈을 잃는다. 2좌석은 남은 사람이 곧바로 이기고,
  -- N좌석은 남은 사람들이 이어 굴린다(사람이 하나 남으면 컴퓨터가 있어도 그 사람이 1등으로 끝난다).
  if m.game = 'snakes' and m.log ? 'snakes' then
    if m.status = 'playing' then
      st := m.log -> 'snakes';
      ns := public.snakes_leave(st, s);
      if ns is distinct from st then
        c := m.clock;
        if c is not null and c ->> 'end' is null then
          if m.seat_count = 2 then
            c := jsonb_set(c, array['present', s::text], 'false'::jsonb)
                 || jsonb_build_object('deadline', null, 'end', jsonb_build_object('reason', 'away', 'winner', 1 - s));
          elsif not coalesce((c -> 'dropped' ->> s::integer)::boolean, false) then
            c := public.clock_drop(c, s, 'left', coalesce((m.opening ->> 'direction')::integer, 1), now(), false);
          end if;
        end if;
        chained := public.snakes_bot_chain(ns || '{"events": []}'::jsonb);
        ns := chained || jsonb_build_object('events', (ns -> 'events') || (chained -> 'events'));
        perform public.snakes_write(p_match, ns, c, null, now(),
                                    case when m.seat_count > 2 then jsonb_build_array(s) else '[]'::jsonb end);
      end if;
    end if;
    return public.clock_tick_as(p_match, now());
  end if;
  -- 사과는 시작 전에 나가면 판이 무효이고(모두 돌려받는다), 시작 뒤에 나가면 그 사람만 판돈을 잃는다. 2좌석은 남은 사람이
  -- 곧바로 이기고, N좌석은 남은 사람들이 이어 지운다(사람이 하나 남으면 그 사람이 1등으로 끝난다).
  if m.game = 'apple' and m.log ? 'apple' then
    perform public.apple_leave(p_match, s, now());
    return public.clock_tick_as(p_match, now());
  end if;
  if m.seat_count = 2 then
    if m.status = 'playing' and m.clock is not null and m.clock ->> 'end' is null then
      c := jsonb_set(m.clock, array['present', s::text], 'false'::jsonb);
      c := c || jsonb_build_object('deadline', null, 'end',
        case when m.game in ('matgo', 'seotda', 'snakes') and not coalesce((m.clock ->> 'started')::boolean, false)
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

-- 사과 판의 끝 정산은 뱀주사위와 같다: 무효는 모두 환불, 끝이면 2좌석은 이긴 좌석이 진 좌석의 판돈을(같은 점수면 환불),
-- N좌석은 사람 1등들이 사람 판돈 합(도중에 나간 사람의 판돈 포함)을 나눈다.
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
  -- 섯다는 판마다 서버가 이미 손익을 옮겼다(seotda_money). 끝나면 남은 묶음을 모두 돌려준다. 무효는 모두 환불이다.
  if new.game = 'seotda' then
    update public.seotda_seats x
       set released = released + coalesce((select h.amount from public.stake_holds h where h.match_id = x.match_id and h.seat = x.seat), 0)
     where x.match_id = new.id;
    perform public.stake_release(new.id);
    insert into public.match_settlements(match_id, state, resolved_at)
    values (new.id, case when new.status = 'abandoned' then 'refunded' else 'settled' end, now());
    return null;
  end if;
  if new.game in ('snakes', 'apple') then
    if new.status = 'abandoned' then
      perform public.stake_release(new.id);
      insert into public.match_settlements(match_id, state, resolved_at) values (new.id, 'refunded', now());
    else
      insert into public.match_settlements(match_id, state, resolved_at)
      values (new.id, case when new.seat_count > 2 then public.settle_ranked(new.id)
                           else public.settle_pay(new.id, new.winner_seat) end, now());
    end if;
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

-- 사과 N좌석에서 판 도중 나간 사람도 나가는 쓰기에서 판돈을 잃었으므로 판이 이어져도 그 줄로 정해진다.
create or replace function public.match_money(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; st text; e public.wallet_entries; x public.seotda_seats; v_hold bigint;
begin
  select * into m from public.matches where id = p_match;
  if v_uid is null or (case when m.seat_count > 2 then public.seat_in(m, v_uid) is null
                            else v_uid not in (m.host_uid, m.guest_uid) end) then
    raise exception 'not a player';
  end if;
  if m.stake is null then return null; end if;
  -- 섯다는 판마다 손익이 옮겨지므로, 경기가 끝났거나 일어난 뒤 그 판까지 끝나 묶음이 없으면 묶은 돈 대비 손익으로 정해진다.
  if m.game = 'seotda' then
    select * into x from public.seotda_seats where match_id = p_match and uid = v_uid;
    select coalesce(sum(amount), 0) into v_hold from public.stake_holds where match_id = p_match and uid = v_uid;
    if x.match_id is null then return null; end if;
    if m.status in ('finished', 'abandoned') or (v_hold = 0 and not coalesce((
         select (state -> 'seated' ->> x.seat)::boolean from public.seotda_secrets where match_id = p_match), true)) then
      return jsonb_build_object('state', case when m.status = 'abandoned' then 'refunded' else 'settled' end, 'stake', m.stake,
        'amount', x.released - x.held, 'held', x.held, 'released', x.released,
        'balanceAfter', (select balance + held from public.wallets where uid = v_uid));
    end if;
    return jsonb_build_object('state', 'pending', 'stake', m.stake, 'amount', 0, 'held', x.held, 'released', x.released,
                              'balanceAfter', null);
  end if;
  -- 뱀주사위 N좌석에서 판 도중 빠진 사람은 빠지는 쓰기에서 판돈을 잃었으므로 판이 이어져도 그 줄로 정해진다.
  if m.game in ('snakes', 'apple') and m.seat_count > 2 and m.status = 'playing'
     and coalesce((m.seats -> public.seat_in(m, v_uid) ->> 'dropped')::boolean, false) then
    select * into e from public.wallet_entries where match_id = p_match and uid = v_uid and kind in ('win', 'loss');
    if found then
      return jsonb_build_object('state', 'settled', 'stake', m.stake, 'amount', e.amount, 'balanceAfter', e.balance_after);
    end if;
  end if;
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

notify pgrst, 'reload schema';
