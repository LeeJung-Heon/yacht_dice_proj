-- P22a 돈 규칙. 보유금 기준을 한 판에서 잃을 수 있는 가장 큰 돈으로 올리고(1부), 대기 방에서 기준보다 적은 사람을 까닭과 함께
-- 빼며(2부), 나간 사람이 그 판의 최대 금액을 내게 하고(3부), 판 멤버가 서로의 보유금을 읽게 한다(4부).
-- 설계: docs/superpowers/specs/2026-11-10-p22-money-rules-emoji-missions-design.md 1–4절.
-- 바꾸는 함수는 가장 마지막 정의(20261104·20261107·20261110·20261111·20261114) 위에서 필요한 줄만 고친다.

-- ── 1부: 보유금 기준 ────────────────────────────────────────────────────────────
-- 기준은 한 판에서 잃을 수 있는 가장 큰 돈이다: 맞고 점당 × 100, 섯다 판돈 × 50, 그 밖은 판돈 그대로.
-- 이 함수를 쓰는 set_ready·lobby_rooms·matgo_room_check·seotda_room_check·matgo_start_room·seotda_start_room·snakes_start_room의
-- 기준이 함께 바뀌고, 맞고·섯다의 묶음(min(쓸 수 있는 돈, 최대 금액))은 늘 최대 금액이 된다.
create or replace function public.stake_minimum(p_game text, p_stake integer)
returns bigint language sql immutable set search_path = '' as $$
  select case when p_game = 'matgo' then p_stake::bigint * 100 when p_game = 'seotda' then p_stake::bigint * 50 else p_stake::bigint end
$$;
revoke execute on function public.stake_minimum(text, integer) from public, anon, authenticated;

-- 모든 게임에서 쓸 수 있는 돈이 기준보다 적으면 방을 만들지 못한다. 규칙 버전 거절(예전 앱)이 먼저다.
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
  if coalesce((select balance from public.wallets where uid = v_uid), 0) < public.stake_minimum(p_game, p_stake) then
    raise exception 'insufficient funds';
  end if;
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

-- 앉을 때도 모든 게임에서 기준을 본다. 이미 앉은 사람이 다시 들어오는 갈래는 보지 않는다(모자라면 2부의 추방이 다룬다).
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

-- 판돈이 바뀌면 모두가 바뀐 판돈을 보고 다시 준비하도록 준비를 푼다. 방장은 자기 돈이 새 판돈의 기준보다 적으면 바꾸지 못한다.
create or replace function public.set_room_stake(p_room uuid, p_stake integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public.require_room_host(p_room);
begin
  if p_stake is null or not public.stake_allowed(r.game, p_stake) then raise exception 'invalid stake'; end if;
  if coalesce((select balance from public.wallets where uid = r.host_uid), 0) < public.stake_minimum(r.game, p_stake) then
    raise exception 'insufficient funds';
  end if;
  update public.rooms set stake = p_stake where id = p_room;
  update public.room_seats set ready = false where room_id = p_room and uid is not null;
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.set_room_stake(uuid, integer) from public, anon;
grant execute on function public.set_room_stake(uuid, integer) to authenticated;

notify pgrst, 'reload schema';
