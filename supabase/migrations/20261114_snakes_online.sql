-- P21b 뱀주사위 온라인 대전. 서버가 눈을 굴리고 판정·정산하는 2–4인 뱀주사위 방을 연다.
-- 판정 함수와 서버 눈은 20261113_snakes_engine.sql에 있다. 이 파일은 방·맵·시작(1부), 서버가 굴리는 판·컴퓨터 사슬·끝 정산(2부),
-- 시계·대신 굴리기·나가기·판돈 넘기기(3부)이다. 예전 앱(빌드 ≤28)은 뱀주사위 규칙 버전을 보내지 않으므로 뱀주사위 방에
-- 앉지 못하고, 예전 꼴 my_invites에는 뱀주사위 초대가 없다. 바꾸는 함수는 20261104·20261107·20261111의 정의 위에서 고친다.

-- ── 1부: 방·맵·시작 ─────────────────────────────────────────────────────────────
-- 뱀주사위 판돈은 기본 갈래(1만·5만·10만·50만 원)이고 쓸 수 있는 돈이 판돈 이상이어야 한다(stake_allowed·stake_minimum 그대로).
alter table public.matches drop constraint if exists matches_game_check;
alter table public.matches add constraint matches_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes'));
alter table public.rooms drop constraint if exists rooms_game_check;
alter table public.rooms add constraint rooms_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes'));

-- 방장이 고른 맵. 방을 만들 때 적고 바꾸지 않으며, random은 시작하는 순간 서버가 정해 판 로그(log.map)에 적는다.
alter table public.rooms add column snakes_map text;
alter table public.rooms add constraint rooms_snakes_map_check
  check ((game = 'snakes') = (snakes_map is not null)
         and (snakes_map is null or snakes_map in ('gym', 'ice', 'pool', 'workshop', 'moon', 'random')));

-- 맞고·섯다·뱀주사위 판의 묶음은 각자의 시작 함수가 좌석마다 정해 묶는다.
create or replace function public.matches_stake_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null and new.seat_count = 2 and new.game not in ('matgo', 'seotda', 'snakes') then
    if not public.is_account(new.host_uid) then raise exception 'account required'; end if;
    perform public.stake_take(new.id, 0::smallint, new.host_uid, new.stake);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_stake_hold() from public, anon, authenticated;

-- 뱀주사위 방은 뱀주사위 규칙 버전 1을 아는 앱만 만들거나 앉는다.
create or replace function public.snakes_room_check(p_game text, p_rules_versions jsonb)
returns void language plpgsql immutable set search_path = '' as $$
begin
  if p_game <> 'snakes' then return; end if;
  if public.room_rules_version(p_rules_versions, 'snakes') is distinct from 1 then raise exception 'rules version mismatch'; end if;
end;
$$;
revoke execute on function public.snakes_room_check(text, jsonb) from public, anon, authenticated;

-- 끝에 맵 인자를 더한다. 예전 앱은 맵 없이 부르고(기본값 null) 다른 게임은 맵을 버린다.
drop function if exists public.create_room(text, text, integer, smallint, text, jsonb);
create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null, p_snakes_map text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or not public.stake_allowed(p_game, p_stake) then raise exception 'invalid stake'; end if;
  if p_capacity is null or not (p_capacity = 2 or (p_game = 'yacht' and p_capacity between 3 and 4)
                                or (p_game in ('omok', 'alkkagi', 'archery') and p_capacity = 4)
                                or (p_game in ('seotda', 'snakes') and p_capacity between 3 and 4)) then
    raise exception 'invalid capacity';
  end if;
  if p_game = 'snakes' and (p_snakes_map is null or p_snakes_map not in ('gym', 'ice', 'pool', 'workshop', 'moon', 'random')) then
    raise exception 'invalid map';
  end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.matgo_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.seotda_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.snakes_room_check(p_game, p_rules_versions);
  perform public.room_leave_others(v_uid, null);
  if p_password is not null then v_salt := gen_random_uuid()::text; end if;
  insert into public.rooms(game, title, capacity, stake, password_salt, password_hash, host_uid, snakes_map)
  values (p_game, v_title, p_capacity, p_stake, v_salt,
          case when p_password is null then null else public.room_password_hash(v_salt, p_password) end, v_uid,
          case when p_game = 'snakes' then p_snakes_map end)
  returning id into v_id;
  insert into public.room_seats(room_id, seat, uid, rules_version)
  values (v_id, 0, v_uid, public.room_rules_version(p_rules_versions, p_game));
  return v_id;
end;
$$;
revoke execute on function public.create_room(text, text, integer, smallint, text, jsonb, text) from public, anon;
grant execute on function public.create_room(text, text, integer, smallint, text, jsonb, text) to authenticated;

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

create or replace function public.room_state(p_room uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); r public.rooms;
begin
  select * into r from public.rooms where id = p_room;
  if r.id is null or not exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid = v_uid) then
    raise exception 'room not found';
  end if;
  return jsonb_build_object(
    'id', r.id, 'game', r.game, 'title', r.title, 'capacity', r.capacity, 'stake', r.stake,
    'locked', r.password_hash is not null, 'status', r.status, 'hostUid', r.host_uid, 'currentMatch', r.current_match,
    'currentTournament', r.current_tournament, 'snakesMap', r.snakes_map,
    'seats', coalesce((
      select jsonb_agg(jsonb_build_object(
               'seat', s.seat, 'uid', s.uid,
               'nickname', case when a.nickname_hidden then '플레이어' else a.nickname end, 'tag', a.tag, 'avatarStyle', a.avatar_style,
               'botLevel', s.bot_level, 'ready', s.uid is null or s.ready,
               'present', s.uid is null or s.seen_at > now() - interval '30 seconds')
             || coalesce(public.account_game_record(s.uid, r.game), '{"wins":0,"games":0}'::jsonb)
             order by s.seat)
        from public.room_seats s left join public.accounts a on a.uid = s.uid
       where s.room_id = p_room), '[]'::jsonb));
end;
$$;

create or replace function public.lobby_rooms(p_game text, p_open_seat boolean default false, p_no_password boolean default false,
                                              p_max_stake integer default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.item order by x.created_at desc), '[]'::jsonb) from (
    select r.created_at, jsonb_build_object(
             'id', r.id, 'title', r.title, 'capacity', r.capacity, 'stake', r.stake, 'locked', r.password_hash is not null,
             'status', r.status, 'seated', (select count(*) from public.room_seats s where s.room_id = r.id),
             'snakesMap', r.snakes_map) as item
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

-- 예전 앱은 인자 없이(빌드 ≤22), p_matgo => true(빌드 23–26), 또는 둘 다 참(빌드 27–28)으로 부르므로 뱀주사위 초대를 받지 않는다.
-- 새 앱은 셋 다 참으로 부른다.
drop function if exists public.my_invites(boolean, boolean);
create or replace function public.my_invites(p_matgo boolean default false, p_seotda boolean default false, p_snakes boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', i.id, 'roomId', r.id, 'fromName', public.account_display_name(i.from_uid), 'title', r.title, 'game', r.game,
             'seated', (select count(*) from public.room_seats s where s.room_id = r.id), 'capacity', r.capacity, 'stake', r.stake,
             'snakesMap', r.snakes_map)
             order by i.created_at desc)
      from public.room_invites i join public.rooms r on r.id = i.room_id
     where i.to_uid = v_uid and r.status = 'waiting' and (coalesce(p_matgo, false) or r.game <> 'matgo')
       and (coalesce(p_seotda, false) or r.game <> 'seotda')
       and (coalesce(p_snakes, false) or r.game <> 'snakes')
       and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null and public.blocked_between(s.uid, v_uid))),
    '[]'::jsonb);
end;
$$;
revoke execute on function public.my_invites(boolean, boolean, boolean) from public, anon;
grant execute on function public.my_invites(boolean, boolean, boolean) to authenticated;

-- 사람이 둘 이상인 뱀주사위 방을 시작한다. 판 행은 서버가 정한 로그({rulesVersion, map})로 만들고(앱의 p_log는 쓰지 않는다),
-- 사람마다 판돈 그대로 묶는다. 시작하는 순간 쓸 수 있는 돈이 판돈보다 적은 사람이 있으면 아무것도 묶지 않는다.
-- 컴퓨터 좌석은 묶지도 받지도 않고, 이름은 하나면 "컴퓨터", 여럿이면 좌석 순으로 "컴퓨터 1"…이다(21a와 같다).
create or replace function public.snakes_start_room(r public.rooms)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_guest uuid; m public.matches; v_code text; v_uids uuid[]; v_humans uuid[]; v_bots boolean[]; v_seats jsonb; v_actors jsonb;
  v_human record; v_log jsonb;
begin
  select array_agg(x.uid order by x.seat), array_agg(x.uid is null order by x.seat),
         jsonb_agg(jsonb_build_object(
           'seat', x.seat, 'uid', x.uid,
           'name', case when x.uid is not null then public.account_display_name(x.uid)
                        when x.bot_count = 1 then '컴퓨터' else '컴퓨터 ' || x.bot_index end,
           'avatarStyle', (select a.avatar_style from public.accounts a where a.uid = x.uid),
           'bot', x.bot_level, 'dropped', false, 'rank', null) order by x.seat),
         jsonb_agg(x.seat order by x.seat) filter (where x.uid is not null),
         array_agg(x.uid order by x.seat) filter (where x.uid is not null)
    into v_uids, v_bots, v_seats, v_actors, v_humans
    from (select s.seat, s.uid, s.bot_level,
                 count(*) filter (where s.uid is null) over () as bot_count,
                 count(*) filter (where s.uid is null) over (order by s.seat) as bot_index
            from public.room_seats s where s.room_id = r.id) x;
  perform public.ensure_match_available(v_humans, null, null);
  if exists (select 1 from public.room_seats s left join public.wallets w on w.uid = s.uid
              where s.room_id = r.id and s.uid is not null and coalesce(w.balance, 0) < public.stake_minimum(r.game, r.stake)) then
    raise exception 'insufficient funds';
  end if;
  delete from public.matches where host_uid = r.host_uid and status = 'waiting';
  v_log := jsonb_build_object('rulesVersion', 1, 'map', public.snakes_pick_map(r.snakes_map));
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      if r.capacity = 2 then
        insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count)
        values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'snakes', v_log,
                public.opening_initial(2), r.stake, r.id, 2)
        returning * into m;
      else
        insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count, seat_uids, seats)
        values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'snakes', v_log,
                public.opening_initial(r.capacity), r.stake, r.id, r.capacity, v_uids, v_seats)
        returning * into m;
      end if;
      exit;
    exception when unique_violation then
      if sqlerrm not like '%code%' then raise; end if;
    end;
  end loop;
  -- 판 좌석: 2좌석 행은 seat_in대로 방장이 0, 손님이 1이다(방장이 나가 남은 사람이 1번 방 자리에서 방장이 될 수 있어
  -- 방 자리 번호를 쓰면 돈의 주인이 바뀐다). N좌석 행은 방 자리 번호가 곧 판 좌석이다.
  for v_human in select case when r.capacity = 2 then (case when s.uid = r.host_uid then 0 else 1 end) else s.seat end::smallint as seat,
                        s.uid
                   from public.room_seats s
                  where s.room_id = r.id and s.uid is not null order by 1 loop
    perform public.stake_take(m.id, v_human.seat, v_human.uid, r.stake);
  end loop;
  perform set_config('yacht.clock', 'on', true);
  if r.capacity = 2 then
    select s.uid into v_guest from public.room_seats s where s.room_id = r.id and s.uid <> r.host_uid order by s.seat limit 1;
    update public.matches
       set clock = public.clock_step(null,
             '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock',
           guest_uid = v_guest, guest_name = public.account_display_name(v_guest), status = 'playing'
     where id = m.id
     returning * into m;
  else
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
  update public.rooms set status = 'playing', current_match = m.id where id = r.id;
  return jsonb_build_object('kind', 'match', 'match', to_jsonb(m));
end;
$$;
revoke execute on function public.snakes_start_room(public.rooms) from public, anon, authenticated;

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
  -- 사람 하나의 뱀주사위 기기 판은 서버가 맵을 정해 준다(무작위 방은 판마다 다시 뽑는다).
  if r.capacity = 2 and v_bot is not null then
    update public.rooms set status = 'playing', current_match = null where id = p_room;
    return jsonb_build_object('kind', 'bot', 'level', v_bot)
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

notify pgrst, 'reload schema';
