-- 방과 판의 사로는 null이면 기존 씨앗 규칙을 따른다.
alter table public.rooms add column archery_venue text;
alter table public.rooms add constraint rooms_archery_venue_check check (
  archery_venue is null or (game = 'archery' and archery_venue in ('dusk','forest','snow','coast','random')));
alter table public.matches add column archery_venue text;
alter table public.matches add constraint matches_archery_venue_check check (
  archery_venue is null or (game = 'archery' and archery_venue in ('dusk','forest','snow','coast','random')));

-- 인자가 늘어난 이전 함수를 지워 PostgREST의 기본 인자 호출이 모호해지지 않게 한다.
drop function public.create_room(text, text, integer, smallint, text, jsonb, text);


create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null, p_snakes_map text default null, p_archery_venue text default null)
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
  if p_game = 'archery' and p_archery_venue is not null and p_archery_venue not in ('dusk','forest','snow','coast','random') then raise exception 'invalid venue'; end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.matgo_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.seotda_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.snakes_room_check(p_game, p_rules_versions);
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

revoke execute on function public.create_room(text,text,integer,smallint,text,jsonb,text,text) from public, anon;
grant execute on function public.create_room(text,text,integer,smallint,text,jsonb,text,text) to authenticated;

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
    'currentTournament', r.current_tournament, 'snakesMap', r.snakes_map, 'archeryVenue', r.archery_venue,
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
             'snakesMap', r.snakes_map, 'archeryVenue', r.archery_venue) as item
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

create or replace function public.my_invites(p_matgo boolean default false, p_seotda boolean default false, p_snakes boolean default false)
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
       and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null and public.blocked_between(s.uid, v_uid))),
    '[]'::jsonb);
end;
$$;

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

create or replace function public.tournament_start(r public.rooms, p_log jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments; v_uids uuid[]; v_entrants jsonb; v_bracket smallint[]; v_human record; v_humans integer;
  v_version integer := public.tournament_log_version(p_log);
begin
  if v_version is null then raise exception 'invalid log'; end if;
  if exists (select 1 from public.room_seats s
              where s.room_id = r.id and s.uid is not null and s.uid <> r.host_uid and s.rules_version is distinct from v_version) then
    raise exception 'rules version mismatch';
  end if;
  select array_agg(uid order by seat) filter (where uid is not null), count(*) filter (where uid is not null),
         jsonb_agg(jsonb_build_object(
           'seat', seat, 'uid', uid,
           'name', case when uid is null then public.bot_name(bot_level) else public.account_display_name(uid) end,
           'avatarStyle', (select a.avatar_style from public.accounts a where a.uid = room_seats.uid),
           'bot', bot_level) order by seat)
    into v_uids, v_humans, v_entrants
    from public.room_seats where room_id = r.id;
  perform public.ensure_match_available(v_uids, null, null);
  -- 예전 방 코드로 열어 둔 대기 판은 한 사람 한 대기 판 규칙에 걸리므로 먼저 닫는다(묶인 판돈은 풀린다).
  delete from public.matches where host_uid = any(v_uids) and status = 'waiting';
  v_bracket := public.tournament_draw();
  insert into public.tournaments(room_id, game, stake, log, entrants, bracket, games, money)
  values (r.id, r.game, case when v_humans >= 2 then r.stake end,
          jsonb_build_object('rulesVersion', v_version, 'moves', '[]'::jsonb)
            || case when r.game = 'archery' and r.archery_venue is not null then jsonb_build_object('archeryVenue', r.archery_venue) else '{}'::jsonb end, v_entrants, v_bracket, '[]'::jsonb,
          case when v_humans >= 2 then 'held' else 'none' end)
  returning * into t;
  t.games := jsonb_build_array(
    jsonb_build_object('players', public.tournament_pair(t, v_bracket[1], v_bracket[2]), 'match', null, 'winner', null, 'how', null),
    jsonb_build_object('players', public.tournament_pair(t, v_bracket[3], v_bracket[4]), 'match', null, 'winner', null, 'how', null),
    jsonb_build_object('players', '[null,null]'::jsonb, 'match', null, 'winner', null, 'how', null));
  update public.tournaments set games = t.games where id = t.id;
  if v_humans >= 2 then
    for v_human in select seat, uid from public.room_seats where room_id = r.id and uid is not null order by seat loop
      perform public.tournament_hold_take(t.id, v_human.seat, v_human.uid, r.stake);
    end loop;
  end if;
  update public.rooms set status = 'playing', current_match = null, current_tournament = t.id where id = r.id;
  perform public.tournament_advance(t.id);
  return jsonb_build_object('kind', 'tournament', 'tournament', public.tournament_state(t.id));
end;
$$;

create or replace function public.open_pair_match(p_game text, p_log jsonb, p_host uuid, p_guest uuid, p_guest_bot text,
                                                  p_room uuid, p_tournament uuid, p_bracket_game smallint)
returns public.matches language plpgsql security definer set search_path = '' as $$
declare
  m public.matches; v_code text; v_clock jsonb;
  -- 판 끝 트리거(계정 삭제의 끝내기 포함)에서도 불리므로 바깥 쓰기의 설정을 끝에서 그대로 되돌린다.
  v_prev_clock text := current_setting('yacht.clock', true);
  v_prev_opening text := current_setting('yacht.opening', true);
  v_prev_tournament text := current_setting('yacht.tournament', true);
begin
  if p_host is null or (p_guest is null) = (p_guest_bot is null) then raise exception 'invalid seat'; end if;
  -- 대진 판을 여는 동안은 토너먼트의 한 사람 한 경기 검사(결승을 기다리는 사람)를 건너뛴다.
  perform set_config('yacht.tournament', 'on', true);
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, guest_bot, tournament_id, bracket_game, archery_venue)
      values (v_code, p_host, public.account_display_name(p_host), p_game, p_log - 'archeryVenue', public.opening_initial(2), null,
              p_room, p_guest_bot, p_tournament, p_bracket_game, case when p_game = 'archery' then p_log ->> 'archeryVenue' end)
      returning * into m;
      exit;
    exception when unique_violation then
      if sqlerrm not like '%code%' then raise; end if;
    end;
  end loop;
  if p_guest is not null then
    v_clock := public.clock_step(null,
      '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock';
  else
    v_clock := public.clock_initial(array[false, true]) - 'dropped' - 'dropReasons';
  end if;
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = v_clock, guest_uid = p_guest, status = 'playing',
         guest_name = case when p_guest is null then public.bot_name(p_guest_bot) else public.account_display_name(p_guest) end
   where id = m.id
   returning * into m;
  if p_guest_bot is not null then perform public.pair_bot_rps(m.id, now()); end if;
  perform set_config('yacht.clock', coalesce(v_prev_clock, ''), true);
  perform set_config('yacht.opening', coalesce(v_prev_opening, ''), true);
  perform set_config('yacht.tournament', coalesce(v_prev_tournament, ''), true);
  select * into m from public.matches where id = m.id;
  return m;
end;
$$;

-- 판의 사로는 서버에서만 정한다.
create or replace function public.matches_guard_archery_venue()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated' and
    ((tg_op = 'INSERT' and new.archery_venue is not null) or
     (tg_op = 'UPDATE' and new.archery_venue is distinct from old.archery_venue)) then
    raise exception 'archery venue is server only';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_archery_venue() from public, anon, authenticated;
create trigger matches_guard_archery_venue before insert or update of archery_venue on public.matches
for each row execute function public.matches_guard_archery_venue();
