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

-- ── 2부: 서버가 굴리는 판·컴퓨터 사슬·끝 정산 ───────────────────────────────────
-- 숨길 것이 없어 판 상태(SnakesWire.State 모양, 씨앗 없음)는 matches.log.snakes에 둔다. 쓰기마다의 사건은 앱이 읽지 못하는
-- 이 표에 남겨 서버가 굴린 눈의 기록이 되고, 방송을 놓치거나 화면이 잠겨 쓰기를 건너뛴 앱이 최근 여덟 쓰기를 차례대로 재생한다.
create table public.snakes_writes (
  match_id uuid not null references public.matches(id) on delete cascade,
  revision integer not null,
  events jsonb not null,
  at timestamptz not null default now(),
  primary key (match_id, revision)
);
alter table public.snakes_writes enable row level security;
revoke all on table public.snakes_writes from public, anon, authenticated;

-- 앱은 뱀주사위 판 행을 만들거나 칸·차례·끝을 쓰지 못한다. 굴림은 snakes_roll로만 보낸다.
create or replace function public.matches_guard_snakes()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if tg_op = 'INSERT' then
    if new.game = 'snakes' then raise exception 'server owned match'; end if;
    return new;
  end if;
  if old.game = 'snakes' and (new.log is distinct from old.log or new.event_count is distinct from old.event_count
      or new.turn_seat is distinct from old.turn_seat or new.status is distinct from old.status
      or new.winner_seat is distinct from old.winner_seat or new.totals is distinct from old.totals
      or new.throws is distinct from old.throws or new.game is distinct from old.game) then
    raise exception 'server owned match';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_snakes() from public, anon, authenticated;
create trigger matches_guard_snakes before insert or update on public.matches
  for each row execute function public.matches_guard_snakes();

-- 좌석마다 서버 컴퓨터인지. 2좌석 행은 사람 둘이라 엔진에 컴퓨터 좌석을 알리지 않는다(null).
create or replace function public.snakes_bots(m public.matches)
returns jsonb language sql stable set search_path = '' as $$
  select case when m.seat_count > 2 and m.seats is not null
              then (select jsonb_agg(jsonb_typeof(e -> 'bot') = 'string' order by o) from jsonb_array_elements(m.seats) with ordinality x(e, o))
         end
$$;
revoke execute on function public.snakes_bots(public.matches) from public, anon, authenticated;

-- 컴퓨터 차례면 서버 눈으로 사람 차례가 오거나 판이 끝날 때까지 이어 굴리고, 그 사이의 사건을 이어 붙인다(계획에서 정한 것 9).
create or replace function public.snakes_bot_chain(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; events jsonb := coalesce(p_state -> 'events', '[]'::jsonb); seat integer; d jsonb; guard integer := 0;
begin
  loop
    seat := public.snakes_current_seat(s);
    exit when seat is null or not public.snakes_is_bot(s, seat) or guard >= 300;
    guard := guard + 1;
    d := public.snakes_dice();
    s := public.snakes_apply(s, (d ->> 'a')::integer, (d ->> 'b')::integer);
    events := events || (s -> 'events');
  end loop;
  return s || jsonb_build_object('events', events);
end;
$$;
revoke execute on function public.snakes_bot_chain(jsonb) from public, anon, authenticated;

-- 판 행에 상태·차례·시계·끝을 쓴다. 차례가 있으면 그 좌석에 30초를 새로 채우고(더블이면 같은 사람에게 새 30초),
-- 놓침은 p_mover(차례 주인이 직접 굴렸을 때)만 되돌린다. 엔진에 이긴 사람이 생기면 끝이고 이긴 좌석은 엔진이 정한다(컴퓨터일 수 있다).
-- 시계가 끝낸 쓰기(2좌석 시간 초과·자리 비움, N좌석 남은 사람 하나)는 부르는 쪽이 끝낸 좌석을 먼저 엔진에서 내보내 엔진도 끝나 있다.
create or replace function public.snakes_write(p_match uuid, p_state jsonb, p_clock jsonb, p_mover integer, p_now timestamptz,
                                               p_drops jsonb default '[]')
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; c jsonb := p_clock; nxt integer := public.snakes_current_seat(p_state); over boolean; r jsonb;
  drops jsonb := coalesce(p_drops, '[]'::jsonb); reason text; dir integer; g public.matches; v_winner integer; n integer;
  v_ranks jsonb; seat integer;
begin
  select * into m from public.matches where id = p_match for update;
  v_winner := (p_state ->> 'winner')::integer;
  over := v_winner is not null;
  n := m.seat_count;
  dir := coalesce((m.opening ->> 'direction')::integer, 1);
  if c is not null and c ->> 'end' is null then
    r := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play',
           'actors', case when over then '[]'::jsonb else jsonb_build_array(nxt) end,
           'limitMs', public.turn_limit_ms('snakes'), 'moved', p_mover, 'started', true, 'direction', dir), p_now);
    c := r -> 'clock'; drops := drops || coalesce(r -> 'drops', '[]'::jsonb);
    if over and c ->> 'end' is null then
      c := c || jsonb_build_object('deadline', null, 'leftMs', null, 'actors', '[]'::jsonb,
                                   'awaySince', (select jsonb_agg(null::text) from generate_series(1, n)));
    end if;
  end if;
  reason := c -> 'end' ->> 'reason';
  -- 이번 쓰기로 빠진 N좌석 사람은 판돈을 곧바로 잃는다(묶음을 판으로 옮겨 정산이 1등에게 준다). 판을 끝내는 update보다 먼저다.
  if n > 2 and jsonb_array_length(drops) > 0 then
    for seat in select distinct value::integer from jsonb_array_elements_text(drops) loop
      continue when jsonb_typeof(m.seats -> seat -> 'bot') = 'string';
      perform public.snakes_forfeit(p_match, seat);
    end loop;
    select x.seats into m.seats from public.matches x where x.id = p_match;
  end if;
  m.log := m.log || jsonb_build_object('snakes', p_state);
  m.event_count := m.event_count + 1;
  insert into public.snakes_writes(match_id, revision, events)
  values (p_match, m.event_count, coalesce(p_state -> 'events', '[]'::jsonb));
  if n > 2 and jsonb_array_length(drops) > 0 then
    g := public.group_drop_row(m, c, drops, m.event_count);
    m.seats := g.seats; m.log := g.log;
  end if;
  -- N좌석 끝: 좌석 순위를 엔진 순위로 적는다(전적·정산이 이 순위를 쓴다).
  if over and n > 2 then
    v_ranks := public.snakes_ranks(p_state);
    for seat in 0..n - 1 loop
      m.seats := jsonb_set(m.seats, array[seat::text, 'rank'], v_ranks -> seat);
    end loop;
  end if;
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set log = m.log, event_count = m.event_count, seats = m.seats,
         totals = (select array_agg((x #>> '{}')::integer order by o) from jsonb_array_elements(p_state -> 'positions') with ordinality e(x, o)),
         turn_seat = case when over or reason is not null then null else nxt end,
         clock = c,
         status = case when reason = 'void' then 'abandoned' when reason is not null or over then 'finished' else status end,
         winner_seat = case when over then v_winner::smallint
                            when reason is not null then (c -> 'end' ->> 'winner')::smallint else winner_seat end,
         end_reason = reason
   where id = p_match;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.snakes_write(uuid, jsonb, jsonb, integer, timestamptz, jsonb) from public, anon, authenticated;

-- 선이 정해지면 서버가 판을 연다. 맵은 시작할 때 정해 둔 log.map이고, 선이 컴퓨터면 사람 차례까지 이어 굴린다.
-- 판의 시작은 이 순간이다(시계 started): 그 뒤의 나가기는 무효가 아니라 그 사람만 나가 판돈을 잃는다(계획에서 정한 것 8).
create or replace function public.snakes_begin(p_match uuid, p_first integer, p_clockwise boolean, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; s jsonb;
begin
  select * into m from public.matches where id = p_match for update;
  s := public.snakes_bot_chain(public.snakes_start(m.log ->> 'map', m.seat_count, p_first, p_clockwise, public.snakes_bots(m)));
  perform public.snakes_write(p_match, s, m.clock, null, p_now);
end;
$$;
revoke execute on function public.snakes_begin(uuid, integer, boolean, timestamptz) from public, anon, authenticated;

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
         -- 맞고는 나누는 순간(matgo_begin) 첫 물음의 좌석으로 한 번만 쓴다. 여기서 선으로 먼저 쓰면 후 총통 판에서 선에게 헛 차례 알림이 간다.
         -- 섯다·뱀주사위도 판을 여는 쓰기가 차례를 한 번만 쓴다.
         turn_seat = case when m.game in ('matgo', 'seotda', 'snakes') then m.turn_seat else v_first end
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  -- 맞고는 공개된 seed를 쓰지 않고 서버의 난수로 섞어 나눈다.
  if m.game = 'matgo' then perform public.matgo_begin(p_match, v_first, p_now); end if;
  -- 섯다 2좌석도 서버의 난수로 섞어 나누고, 방향은 시계 방향이다.
  if m.game = 'seotda' then perform public.seotda_begin(p_match, v_first, true, p_now); end if;
  -- 뱀주사위 2좌석은 서버가 판을 열고 눈을 굴린다(방향은 시계 방향).
  if m.game = 'snakes' then perform public.snakes_begin(p_match, v_first, true, p_now); end if;
  return v_opening;
end;
$$;
revoke execute on function public.rps_choose_as(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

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
         turn_seat = case when m.game in ('seotda', 'snakes') then m.turn_seat else v_chooser end
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  -- 섯다 N좌석은 이긴 사람이 선이고 고른 방향으로 서버가 섞어 나눈다.
  if m.game = 'seotda' then perform public.seotda_begin(p_match, v_chooser, p_clockwise, p_now); end if;
  -- 뱀주사위 N좌석도 이긴 사람이 선이고 고른 방향으로 서버가 판을 연다.
  if m.game = 'snakes' then perform public.snakes_begin(p_match, v_chooser, p_clockwise, p_now); end if;
  return v_opening;
end;
$$;
revoke execute on function public.group_rps_choose(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

-- 부른 사람의 좌석·상태 번호·판 상태와 최근 여덟 쓰기의 사건(오름차순). 판을 열기 전이면 view가 null이다.
create or replace function public.snakes_snapshot(p_match uuid, p_seat integer)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('seat', p_seat, 'revision', m.event_count, 'view', m.log -> 'snakes',
           'recent', coalesce((select jsonb_agg(jsonb_build_object('revision', w.revision, 'events', w.events) order by w.revision)
                                 from (select revision, events from public.snakes_writes
                                        where match_id = p_match order by revision desc limit 8) w), '[]'::jsonb))
    from public.matches m
   where m.id = p_match;
$$;
revoke execute on function public.snakes_snapshot(uuid, integer) from public, anon, authenticated;

create or replace function public.snakes_seat(p_match uuid)
returns integer language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; s integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match;
  s := case when m.id is null or m.game <> 'snakes' then null else public.seat_in(m, v_uid) end;
  if s is null then raise exception 'not a participant'; end if;
  return s;
end;
$$;
revoke execute on function public.snakes_seat(uuid) from public, anon, authenticated;

create or replace function public.snakes_state(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  return public.snakes_snapshot(p_match, public.snakes_seat(p_match));
end;
$$;
revoke execute on function public.snakes_state(uuid) from public, anon;
grant execute on function public.snakes_state(uuid) to authenticated;

-- 앱이 본 상태 번호(event_count)와 함께 굴림을 보낸다. 눈·판정·컴퓨터 굴림·끝·정산은 서버가 정한다.
create or replace function public.snakes_roll(p_match uuid, p_revision integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seat integer := public.snakes_seat(p_match); m public.matches; s jsonb; ns jsonb; c jsonb; d jsonb;
  v_count integer; v_status text;
begin
  select event_count, status into v_count, v_status from public.matches where id = p_match;
  -- 이미 지난 마감이나 자리 비움 소진을 뒤늦은 굴림으로 피하지 못한다.
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match for update;
  -- 시계 확인이 판을 바꿨으면(서버가 대신 굴렸거나 끝냈으면) 예외로 되돌리지 않고 최신 상태를 돌려준다.
  if m.event_count is distinct from v_count or m.status is distinct from v_status then
    return public.snakes_snapshot(p_match, v_seat);
  end if;
  if m.status <> 'playing' or not (m.log ? 'snakes') then raise exception 'match not playing'; end if;
  if p_revision is distinct from m.event_count then raise exception 'stale revision'; end if;
  s := m.log -> 'snakes';
  if public.snakes_current_seat(s) is distinct from v_seat then raise exception 'not your turn'; end if;
  d := public.snakes_dice();
  ns := public.snakes_bot_chain(public.snakes_apply(s, (d ->> 'a')::integer, (d ->> 'b')::integer));
  -- 차례 주인이 직접 굴린 것은 접속 소식이기도 하다.
  insert into public.match_presence(match_id, seat, seen_at) values (p_match, v_seat, now())
  on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
  c := m.clock;
  if c is not null and c ->> 'end' is null then
    c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', v_seat, 'present', true), now()) -> 'clock';
  end if;
  perform public.snakes_write(p_match, ns, c, v_seat, now());
  return public.snakes_snapshot(p_match, v_seat);
end;
$$;
revoke execute on function public.snakes_roll(uuid, integer) from public, anon;
grant execute on function public.snakes_roll(uuid, integer) to authenticated;

-- 판의 끝. 섯다는 남은 묶음을 돌려주고, 뱀주사위는 끝나는 쓰기에서 곧바로 정산한다(보고를 기다리지 않는다):
-- 무효는 모두 환불, 끝이면 2좌석은 이긴 좌석이 진 좌석의 판돈을, N좌석은 사람 1등들이 사람 판돈 합을 나눈다.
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
  if new.game = 'snakes' then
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

-- ── 3부: 시계·대신 굴리기·나가기·판돈 넘기기 ───────────────────────────────────
-- 판 도중 빠진 N좌석 사람의 묶음을 지워 seats[s].forfeit에 옮기고 그 자리에서 판돈만큼 잃은 줄을 남긴다. 정산(settle_ranked)은
-- forfeit을 사람 판돈 합에 넣어 1등들에게 나눈다. 묶음이 없으면(이미 넘겼거나 계정을 지운 사람) 그대로다. 2좌석은 판이 곧 끝나 정산이 맡는다.
create or replace function public.snakes_forfeit(p_match uuid, p_seat integer)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; h public.stake_holds; v_balance bigint;
begin
  select * into m from public.matches where id = p_match;
  if m.id is null or m.seat_count <= 2 then return; end if;
  delete from public.stake_holds where match_id = p_match and seat = p_seat returning * into h;
  if h.match_id is null then return; end if;
  update public.wallets set held = held - h.amount where uid = h.uid returning balance + held into v_balance;
  insert into public.wallet_entries(uid, amount, balance_after, kind, game, match_id, opponent)
  values (h.uid, -h.amount, v_balance, 'loss', m.game, p_match, (m.seat_count - 1)::text || '명과의 판');
  perform set_config('yacht.clock', 'on', true);
  update public.matches set seats = jsonb_set(seats, array[p_seat::text, 'forfeit'], to_jsonb(h.amount)) where id = p_match;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.snakes_forfeit(uuid, integer) from public, anon, authenticated;

-- 뱀주사위 판의 시계 확인. 시계에서 빠진 좌석(계정 삭제처럼 먼저 빠진 좌석, 이번에 세 번 이어 넘긴 좌석, 판을 연 뒤 모두 자리를 비워
-- 몫이 다한 좌석)과 2좌석 시계가 끝낸 진 사람은 엔진에서도 나가고, 마감을 새로 놓친 차례는 서버가 대신 굴린다(놓침은 이어진다).
-- 그 뒤 컴퓨터 차례를 이어 굴리고 한 번에 쓴다. 판을 연 뒤에는 무효가 없다(계획에서 정한 것 8).
create or replace function public.snakes_tick(p_match uuid, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; r jsonb; c jsonb; drops jsonb; leavers integer[]; st jsonb; ns jsonb; ev jsonb := '[]'; chained jsonb;
  seat integer; v_turn integer; missed boolean; changed boolean := false; v_end text; v_exhausted integer[]; dir integer; d jsonb;
  v_left integer[];
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or m.clock is null or not (m.log ? 'snakes') then return; end if;
  st := m.log -> 'snakes';
  r := public.clock_step(m.clock, public.clock_tick_event(m), p_now);
  c := r -> 'clock'; drops := coalesce(r -> 'drops', '[]'::jsonb);
  dir := coalesce((m.opening ->> 'direction')::integer, 1);
  v_left := public.snakes_left(st);
  -- 시계에서 이미 빠졌지만 엔진에서 나가지 않은 좌석을 먼저, 이번에 빠진 좌석을 그다음에 내보낸다.
  select coalesce(array_agg(x order by x), '{}') into leavers from generate_series(0, m.seat_count - 1) x
   where coalesce((m.clock -> 'dropped' ->> x)::boolean, false) and not (x = any(v_left));
  leavers := leavers || coalesce((select array_agg(value::integer) from jsonb_array_elements_text(drops)), '{}');
  v_end := c -> 'end' ->> 'reason';
  -- 아무도 접속해 있지 않아 시계가 무효로 끝냈으면 자리 비움 몫이 다한 좌석을 내보내고 끝은 엔진이 정한다.
  -- 2좌석은 남은 사람이 이기는 'away' 끝이고, N좌석은 그 좌석만 빠진다(사람이 하나 남으면 'last' 끝).
  if v_end = 'void' and coalesce((m.clock ->> 'started')::boolean, false) then
    select array_agg(x order by x) into v_exhausted from generate_series(0, m.seat_count - 1) x
     where not coalesce((m.clock -> 'bots' ->> x)::boolean, false) and not coalesce((m.clock -> 'dropped' ->> x)::boolean, false)
       and m.clock -> 'awaySince' ->> x is not null
       and (m.clock -> 'awaySince' ->> x)::timestamptz
           + interval '1 millisecond' * greatest(0, 300000 - coalesce((m.clock -> 'awayUsedMs' ->> x)::bigint, 0)) <= p_now;
    if v_exhausted is not null then
      c := c || '{"end": null}'::jsonb;
      if m.seat_count = 2 then
        c := c || jsonb_build_object('end', jsonb_build_object('reason', 'away', 'winner', 1 - v_exhausted[1]), 'deadline', null);
      else
        foreach seat in array v_exhausted loop
          c := public.clock_drop(c, seat, 'away', dir, p_now, false);
          if coalesce((c -> 'dropped' ->> seat)::boolean, false) then
            drops := drops || jsonb_build_array(seat);
            leavers := leavers || seat;
          end if;
        end loop;
      end if;
      v_end := c -> 'end' ->> 'reason';
    end if;
  end if;
  if m.seat_count = 2 and v_end in ('timeout', 'away') then leavers := array[1 - (c -> 'end' ->> 'winner')::integer]; end if;
  missed := c ->> 'phase' = 'play' and coalesce((c ->> 'turnMissed')::boolean, false)
            and not coalesce((m.clock ->> 'turnMissed')::boolean, false);
  v_turn := public.snakes_current_seat(st);
  foreach seat in array leavers loop
    ns := public.snakes_leave(st, seat);
    if ns is distinct from st then ev := ev || (ns -> 'events'); st := ns; changed := true; end if;
  end loop;
  if missed and v_turn is not null and not (v_turn = any(leavers)) and public.snakes_current_seat(st) = v_turn then
    d := public.snakes_dice();
    st := public.snakes_apply(st, (d ->> 'a')::integer, (d ->> 'b')::integer);
    ev := ev || (st -> 'events'); changed := true;
  end if;
  if changed then
    chained := public.snakes_bot_chain(st || '{"events": []}'::jsonb);
    st := chained || jsonb_build_object('events', ev || (chained -> 'events'));
    perform public.snakes_write(p_match, st, c, null, p_now, drops);
  else
    perform public.clock_store_drops(p_match, c, drops);
  end if;
end;
$$;
revoke execute on function public.snakes_tick(uuid, timestamptz) from public, anon, authenticated;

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
  if m.seat_count = 2 and m.tournament_id is null and m.game not in ('matgo', 'seotda', 'snakes') then raise exception 'not a group match'; end if;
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
  if m.game = 'snakes' and m.seat_count > 2 and m.status = 'playing'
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
