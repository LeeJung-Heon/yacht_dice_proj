-- P20b 섯다 온라인 대전. 서버가 패를 쥐고(seotda_secrets) 판정·정산하는 2–4인 섯다 방을 연다.
-- 판정 함수와 서버 컴퓨터는 20261110_seotda_engine.sql에 있다. 이 파일은 방·판돈·시작(1부), 서버가 쥐는 판(2부),
-- 시계·나가기·정산·전적(3부)이다. 예전 앱(빌드 ≤26)은 섯다 규칙 버전을 보내지 않으므로 섯다 방에 앉지 못하고,
-- 인자 없는 my_invites()와 my_invites(p_matgo => true)에는 섯다 초대가 없다. 바꾸는 함수는 20261107·20261108의 정의 위에서 고친다.

-- ── 1부: 방과 판돈 ──────────────────────────────────────────────────────────────
-- 섯다 판돈(앤티)은 1만·2만·5만·10만 원이고, 앉고 준비하려면 쓸 수 있는 돈이 판돈 × 10 이상이어야 한다.
create or replace function public.stake_allowed(p_game text, p_stake integer)
returns boolean language sql immutable set search_path = '' as $$
  select case when p_game = 'matgo' then p_stake in (1000, 5000, 10000, 50000)
              when p_game = 'seotda' then p_stake in (10000, 20000, 50000, 100000)
              else p_stake in (10000, 50000, 100000, 500000) end
$$;
revoke execute on function public.stake_allowed(text, integer) from public, anon, authenticated;

create or replace function public.stake_minimum(p_game text, p_stake integer)
returns bigint language sql immutable set search_path = '' as $$
  select case when p_game = 'matgo' then p_stake::bigint * 20 when p_game = 'seotda' then p_stake::bigint * 10 else p_stake::bigint end
$$;
revoke execute on function public.stake_minimum(text, integer) from public, anon, authenticated;

alter table public.matches drop constraint if exists matches_game_check;
alter table public.matches add constraint matches_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda'));
alter table public.matches drop constraint if exists matches_stake_check;
-- 제약은 쓰는 사람의 권한으로 검사되므로 함수 없이 풀어 쓴다(stake_allowed와 같은 목록).
alter table public.matches add constraint matches_stake_check
  check (stake is null or (game = 'matgo' and stake in (1000, 5000, 10000, 50000))
         or (game = 'seotda' and stake in (10000, 20000, 50000, 100000))
         or (game not in ('matgo', 'seotda') and stake in (10000, 50000, 100000, 500000)));
alter table public.rooms drop constraint if exists rooms_game_check;
alter table public.rooms add constraint rooms_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda'));
alter table public.rooms drop constraint if exists rooms_stake_check;
alter table public.rooms add constraint rooms_stake_check
  check ((game = 'matgo' and stake in (1000, 5000, 10000, 50000)) or (game = 'seotda' and stake in (10000, 20000, 50000, 100000))
         or (game not in ('matgo', 'seotda') and stake in (10000, 50000, 100000, 500000)));

-- 맞고·섯다 판의 묶음은 각자의 시작 함수가 좌석마다 정해 묶는다.
create or replace function public.matches_stake_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null and new.seat_count = 2 and new.game not in ('matgo', 'seotda') then
    if not public.is_account(new.host_uid) then raise exception 'account required'; end if;
    perform public.stake_take(new.id, 0::smallint, new.host_uid, new.stake);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_stake_hold() from public, anon, authenticated;

-- 섯다 방은 섯다 규칙 버전 1을 아는 앱만 만들거나 앉고, 쓸 수 있는 돈이 판돈 × 10 이상이어야 한다.
create or replace function public.seotda_room_check(p_game text, p_stake integer, p_uid uuid, p_rules_versions jsonb)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p_game <> 'seotda' then return; end if;
  if public.room_rules_version(p_rules_versions, 'seotda') is distinct from 1 then raise exception 'rules version mismatch'; end if;
  if coalesce((select balance from public.wallets where uid = p_uid), 0) < public.stake_minimum(p_game, p_stake) then
    raise exception 'insufficient funds';
  end if;
end;
$$;
revoke execute on function public.seotda_room_check(text, integer, uuid, jsonb) from public, anon, authenticated;

create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or not public.stake_allowed(p_game, p_stake) then raise exception 'invalid stake'; end if;
  if p_capacity is null or not (p_capacity = 2 or (p_game = 'yacht' and p_capacity between 3 and 4)
                                or (p_game in ('omok', 'alkkagi', 'archery') and p_capacity = 4)
                                or (p_game = 'seotda' and p_capacity between 3 and 4)) then
    raise exception 'invalid capacity';
  end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.matgo_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.seotda_room_check(p_game, p_stake, v_uid, p_rules_versions);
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
  perform public.seotda_room_check(r.game, r.stake, p_uid, p_rules_versions);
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

-- 예전 앱은 인자 없이(빌드 ≤22) 또는 p_matgo => true(빌드 23–26)로 부르므로 섯다 초대를 받지 않는다. 새 앱은 둘 다 참으로 부른다.
drop function if exists public.my_invites(boolean);
create or replace function public.my_invites(p_matgo boolean default false, p_seotda boolean default false)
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
       and (coalesce(p_seotda, false) or r.game <> 'seotda')
       and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null and public.blocked_between(s.uid, v_uid))),
    '[]'::jsonb);
end;
$$;
revoke execute on function public.my_invites(boolean, boolean) from public, anon;
grant execute on function public.my_invites(boolean, boolean) to authenticated;

-- 섯다 판의 사람 좌석마다 묶은 돈(held)과 이미 돌려준 돈(released). 손익(released − held)으로 전적을 센다.
create table public.seotda_seats (
  match_id uuid not null references public.matches(id) on delete cascade,
  seat smallint not null,
  uid uuid not null,
  held bigint not null,
  released bigint not null default 0,
  primary key (match_id, seat)
);
alter table public.seotda_seats enable row level security;
revoke all on public.seotda_seats from public, anon, authenticated;

-- 사람이 둘 이상인 섯다 방을 시작한다. 판 행은 서버가 정한 로그로 만들고(앱의 p_log는 쓰지 않는다), 사람마다
-- min(쓸 수 있는 돈, 판돈 × 50)에서 만 원 아래를 버린 금액을 묶는다. 그 금액이 그 사람의 판 칩이다. 시작하는 순간
-- 쓸 수 있는 돈이 판돈 × 10 미만인 사람이 있으면 아무것도 묶지 않는다. 컴퓨터 좌석은 묶지 않는다.
create or replace function public.seotda_start_room(r public.rooms)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_guest uuid; m public.matches; v_code text; v_uids uuid[]; v_humans uuid[]; v_bots boolean[]; v_seats jsonb; v_actors jsonb;
  v_human record; v_hold bigint;
begin
  select array_agg(uid order by seat), array_agg(uid is null order by seat),
         jsonb_agg(jsonb_build_object(
           'seat', seat, 'uid', uid,
           'name', case when uid is null then public.bot_name(bot_level) else public.account_display_name(uid) end,
           'avatarStyle', (select a.avatar_style from public.accounts a where a.uid = room_seats.uid),
           'bot', bot_level, 'dropped', false, 'rank', null) order by seat),
         jsonb_agg(seat order by seat) filter (where uid is not null),
         array_agg(uid order by seat) filter (where uid is not null)
    into v_uids, v_bots, v_seats, v_actors, v_humans
    from public.room_seats where room_id = r.id;
  perform public.ensure_match_available(v_humans, null, null);
  if exists (select 1 from public.room_seats s left join public.wallets w on w.uid = s.uid
              where s.room_id = r.id and s.uid is not null and coalesce(w.balance, 0) < public.stake_minimum(r.game, r.stake)) then
    raise exception 'insufficient funds';
  end if;
  delete from public.matches where host_uid = r.host_uid and status = 'waiting';
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      if r.capacity = 2 then
        insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count)
        values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'seotda', '{"rulesVersion":1}'::jsonb,
                public.opening_initial(2), r.stake, r.id, 2)
        returning * into m;
      else
        insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, seat_count, seat_uids, seats)
        values (v_code, r.host_uid, public.account_display_name(r.host_uid), 'seotda', '{"rulesVersion":1}'::jsonb,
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
                        s.uid, w.balance
                   from public.room_seats s join public.wallets w on w.uid = s.uid
                  where s.room_id = r.id and s.uid is not null order by 1 loop
    v_hold := floor(least(v_human.balance, r.stake::bigint * 50) / 10000.0)::bigint * 10000;
    perform public.stake_take(m.id, v_human.seat, v_human.uid, v_hold);
    insert into public.seotda_seats(match_id, seat, uid, held) values (m.id, v_human.seat, v_human.uid, v_hold);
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
revoke execute on function public.seotda_start_room(public.rooms) from public, anon, authenticated;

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
  -- 사람이 둘 이상인 섯다는 서버가 패를 쥐는 판이다(자리 둘은 2좌석 행, 셋·넷은 N좌석 행).
  if r.game = 'seotda' then
    return public.seotda_start_room(r);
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
-- 판의 전체 상태(손패·더미 포함, SeotdaWire.State 모양)는 앱이 읽을 수 없는 이 표에만 있다. matches.log.seotda에는 공개 view만 둔다.
create table public.seotda_secrets (
  match_id uuid primary key references public.matches(id) on delete cascade,
  state jsonb not null,
  -- 최근 쓰기 여덟 개의 {revision, events}. 방송을 놓치거나 화면이 잠겨 쓰기를 건너뛴 앱이 그 사이의 공개·정산을 차례대로 재생한다.
  -- 사건은 view의 사건(공개 정보)뿐이다.
  recent jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.seotda_secrets enable row level security;
revoke all on table public.seotda_secrets from public, anon, authenticated;

-- 앱은 섯다 판 행을 만들거나 수·차례·끝을 쓰지 못한다. 수는 seotda_move로만 보낸다.
create or replace function public.matches_guard_seotda()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if tg_op = 'INSERT' then
    if new.game = 'seotda' then raise exception 'server owned match'; end if;
    return new;
  end if;
  if old.game = 'seotda' and (new.log is distinct from old.log or new.event_count is distinct from old.event_count
      or new.turn_seat is distinct from old.turn_seat or new.status is distinct from old.status
      or new.winner_seat is distinct from old.winner_seat or new.totals is distinct from old.totals
      or new.throws is distinct from old.throws or new.game is distinct from old.game) then
    raise exception 'server owned match';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_seotda() from public, anon, authenticated;
create trigger matches_guard_seotda before insert or update on public.matches
  for each row execute function public.matches_guard_seotda();

-- 좌석마다 서버 컴퓨터의 단계(사람 좌석은 null). 2좌석 행은 컴퓨터가 없다.
create or replace function public.seotda_levels(m public.matches)
returns jsonb language sql stable set search_path = '' as $$
  select case when m.seat_count > 2 and m.seats is not null
              then (select jsonb_agg(e -> 'bot' order by o) from jsonb_array_elements(m.seats) with ordinality x(e, o))
              else (select jsonb_agg(null::text) from generate_series(1, m.seat_count)) end
$$;
revoke execute on function public.seotda_levels(public.matches) from public, anon, authenticated;

-- 컴퓨터 차례면 사람 차례가 오거나 경기가 끝날 때까지 이어 두고, 그 사이의 사건을 이어 붙인다(계획에서 정한 것 5).
create or replace function public.seotda_bot_chain(p_state jsonb, p_levels jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; events jsonb := coalesce(p_state -> 'events', '[]'::jsonb); seat integer; guard integer := 0;
begin
  loop
    seat := public.seotda_current_seat(s);
    exit when seat is null or public.seotda_is_human(s, seat) or guard >= 200;
    guard := guard + 1;
    s := public.seotda_apply(s, seat, public.seotda_bot_move(s, seat, coalesce(p_levels ->> seat, 'normal')));
    events := events || (s -> 'events');
  end loop;
  return s || jsonb_build_object('events', events);
end;
$$;
revoke execute on function public.seotda_bot_chain(jsonb, jsonb) from public, anon, authenticated;

-- 판 칩 = 지갑 묶음(계획에서 정한 것 6). 쓰기마다 사람 좌석의 묶음을 (판 칩 + 이번 판에 낸 돈 − 이미 돌려준 돈)에 맞추고,
-- 일어났거나 경기가 끝난 좌석은 이번 판에 낸 돈만 남기고 곧바로 돌려준다. 묶음 변화에서 돌려준 돈을 뺀 차이가 그 쓰기의
-- 손익이고 wallet_entries에 win·loss로 남는다. 사람끼리 오간 돈의 합은 늘 0이다(집 좌석 몫은 엔진이 따로 셈한다).
create or replace function public.seotda_money(p_match uuid, p_state jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare x record; v_total bigint; v_inside bigint; v_new bigint; v_old bigint; v_release bigint; v_win bigint; v_after bigint;
  v_bets bigint; v_over boolean := public.seotda_current_seat(p_state) is null;
begin
  for x in select * from public.seotda_seats where match_id = p_match order by seat for update loop
    v_bets := public.seotda_int(p_state, 'bets', x.seat);
    v_total := public.seotda_int(p_state, 'chips', x.seat) + v_bets;
    v_inside := v_total - x.released;
    if public.seotda_flag(p_state, 'seated', x.seat) and not v_over then
      v_new := v_inside; v_release := 0;
    else
      v_new := v_bets; v_release := v_inside - v_bets;
    end if;
    select amount into v_old from public.stake_holds where match_id = p_match and seat = x.seat for update;
    v_old := coalesce(v_old, 0);
    v_win := v_new - v_old + v_release;
    continue when v_new = v_old and v_release = 0;
    update public.stake_holds set amount = v_new where match_id = p_match and seat = x.seat;
    update public.wallets set held = held + (v_new - v_old), balance = balance + v_release where uid = x.uid
    returning balance + held into v_after;
    if v_win <> 0 then
      insert into public.wallet_entries(uid, amount, balance_after, kind, game, match_id)
      values (x.uid, v_win, v_after, case when v_win > 0 then 'win' else 'loss' end, 'seotda', p_match);
    end if;
    if v_release <> 0 then update public.seotda_seats set released = released + v_release where match_id = p_match and seat = x.seat; end if;
  end loop;
end;
$$;
revoke execute on function public.seotda_money(uuid, jsonb) from public, anon, authenticated;

-- 판 행에 공개 view·차례·시계·끝을 쓰고 돈을 맞춘다. 차례가 있으면 그 좌석에 30초를 새로 채운다(수마다 새 차례다).
-- N좌석은 엔진에서 일어난 사람 좌석을 시계에서 뺀다(까닭 'stood'). 판이 이어지는 동안의 '남은 사람 하나' 끝은 엔진이 정하므로
-- 시계가 먼저 끝내지 않는다(둘째로 마지막인 사람이 판 도중 나가도 그 판은 끝까지 친다, 계획에서 정한 것 7).
create or replace function public.seotda_write(p_match uuid, p_state jsonb, p_clock jsonb, p_mover integer, p_now timestamptz,
                                              p_drops jsonb default '[]')
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; c jsonb := p_clock; nxt integer := public.seotda_current_seat(p_state); over boolean; r jsonb;
  drops jsonb := coalesce(p_drops, '[]'::jsonb); seat integer; reason text; dir integer; g public.matches; v_winner integer; n integer;
begin
  select * into m from public.matches where id = p_match for update;
  over := nxt is null;
  if c -> 'end' ->> 'reason' = 'last' and not over then c := c || '{"end": null}'::jsonb; end if;
  n := m.seat_count;
  dir := coalesce((m.opening ->> 'direction')::integer, 1);
  if c is not null and c ->> 'end' is null and m.seat_count > 2 then
    for seat in 0..n - 1 loop
      continue when not public.seotda_is_human(p_state, seat) or public.seotda_flag(p_state, 'seated', seat)
                    or coalesce((c -> 'dropped' ->> seat)::boolean, false);
      c := public.clock_drop(c, seat, 'stood', dir, p_now, false);
      drops := drops || jsonb_build_array(seat);
      if c -> 'end' ->> 'reason' = 'last' then c := c || '{"end": null}'::jsonb; end if;
    end loop;
  end if;
  if c is not null and c ->> 'end' is null then
    r := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play',
           'actors', case when over then '[]'::jsonb else jsonb_build_array(nxt) end,
           'limitMs', public.turn_limit_ms('seotda'), 'moved', p_mover, 'started', true, 'direction', dir), p_now);
    c := r -> 'clock'; drops := drops || coalesce(r -> 'drops', '[]'::jsonb);
    if c -> 'end' ->> 'reason' = 'last' and not over then c := c || '{"end": null}'::jsonb; end if;
    if over and c ->> 'end' is null then
      c := c || jsonb_build_object('deadline', null, 'leftMs', null, 'actors', '[]'::jsonb,
                                   'awaySince', (select jsonb_agg(null::text) from generate_series(1, n)));
    end if;
  end if;
  reason := c -> 'end' ->> 'reason';
  perform public.seotda_money(p_match, p_state);
  update public.seotda_secrets
     set state = p_state, updated_at = now(),
         recent = (select coalesce(jsonb_agg(e order by o), '[]'::jsonb)
                     from (select e, o from jsonb_array_elements(recent || jsonb_build_array(jsonb_build_object(
                             'revision', m.event_count + 1, 'events', coalesce(p_state -> 'events', '[]'::jsonb))))
                             with ordinality x(e, o) order by o desc limit 8) t)
   where match_id = p_match;
  if over then
    select (e ->> 'winner')::integer into v_winner from jsonb_array_elements(p_state -> 'events') e where e ->> 'type' = 'matchOver' limit 1;
  end if;
  m.log := m.log || jsonb_build_object('seotda', public.seotda_view(p_state));
  m.event_count := m.event_count + 1;
  if m.seat_count > 2 and jsonb_array_length(drops) > 0 then
    g := public.group_drop_row(m, c, drops, m.event_count);
    m.seats := g.seats; m.log := g.log;
  end if;
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set log = m.log, event_count = m.event_count, seats = m.seats,
         turn_seat = case when over or reason is not null then null else nxt end,
         clock = c,
         status = case when reason = 'void' then 'abandoned' when reason is not null or over then 'finished' else status end,
         winner_seat = case when reason is not null then (c -> 'end' ->> 'winner')::smallint
                            when over then v_winner::smallint else winner_seat end,
         end_reason = reason
   where id = p_match;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.seotda_write(uuid, jsonb, jsonb, integer, timestamptz, jsonb) from public, anon, authenticated;

-- 선이 정해지면 서버가 섞어 나눈다. 사람 좌석의 판 칩은 묶은 돈(seotda_seats.held), 컴퓨터 좌석은 판돈 × 50이고 지갑과 무관하다.
-- 섯다는 첫 장을 받는 순간 판이 시작된다(시계 started). 그 뒤의 나가기는 무효가 아니라 그 사람만 다이하고 일어난다.
create or replace function public.seotda_begin(p_match uuid, p_dealer integer, p_clockwise boolean, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_chips jsonb; v_house jsonb; v_levels jsonb; s jsonb;
begin
  select * into m from public.matches where id = p_match for update;
  v_levels := public.seotda_levels(m);
  select jsonb_agg(coalesce((select held from public.seotda_seats x where x.match_id = p_match and x.seat = g), m.stake::bigint * 50) order by g),
         jsonb_agg(v_levels -> g is not null and jsonb_typeof(v_levels -> g) = 'string' order by g)
    into v_chips, v_house from generate_series(0, m.seat_count - 1) g;
  s := public.seotda_bot_chain(public.seotda_start(v_chips, m.stake, p_dealer, p_clockwise, v_house), v_levels);
  insert into public.seotda_secrets(match_id, state) values (p_match, s)
  on conflict (match_id) do update set state = excluded.state, updated_at = now();
  perform public.seotda_write(p_match, s, m.clock, null, p_now);
end;
$$;
revoke execute on function public.seotda_begin(uuid, integer, boolean, timestamptz) from public, anon, authenticated;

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
         turn_seat = case when m.game in ('matgo', 'seotda') then m.turn_seat else v_first end
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  -- 맞고는 공개된 seed를 쓰지 않고 서버의 난수로 섞어 나눈다.
  if m.game = 'matgo' then perform public.matgo_begin(p_match, v_first, p_now); end if;
  -- 섯다 2좌석도 서버의 난수로 섞어 나누고, 방향은 시계 방향이다.
  if m.game = 'seotda' then perform public.seotda_begin(p_match, v_first, true, p_now); end if;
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
         turn_seat = case when m.game = 'seotda' then m.turn_seat else v_chooser end
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  -- 섯다 N좌석은 이긴 사람이 선이고 고른 방향으로 서버가 섞어 나눈다.
  if m.game = 'seotda' then perform public.seotda_begin(p_match, v_chooser, p_clockwise, p_now); end if;
  return v_opening;
end;
$$;
revoke execute on function public.group_rps_choose(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

-- 부른 사람 좌석의 이번 판 패와 공개 view. 나누기 전이면 패가 비고 view가 null이다.
create or replace function public.seotda_snapshot(p_match uuid, p_seat integer)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('seat', p_seat, 'revision', m.event_count, 'view', m.log -> 'seotda',
                            'hand', coalesce(s.state -> 'hands' -> p_seat, '[]'::jsonb), 'recent', coalesce(s.recent, '[]'::jsonb))
    from public.matches m left join public.seotda_secrets s on s.match_id = m.id
   where m.id = p_match;
$$;
revoke execute on function public.seotda_snapshot(uuid, integer) from public, anon, authenticated;

create or replace function public.seotda_seat(p_match uuid)
returns integer language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; s integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match;
  s := case when m.id is null or m.game <> 'seotda' then null else public.seat_in(m, v_uid) end;
  if s is null then raise exception 'not a participant'; end if;
  return s;
end;
$$;
revoke execute on function public.seotda_seat(uuid) from public, anon, authenticated;

create or replace function public.seotda_hand(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  return public.seotda_snapshot(p_match, public.seotda_seat(p_match));
end;
$$;
revoke execute on function public.seotda_hand(uuid) from public, anon;
grant execute on function public.seotda_hand(uuid) to authenticated;

-- 앱이 본 상태 번호(event_count)와 함께 수를 보낸다. 판정·컴퓨터 수·정산·끝은 서버가 정한다.
create or replace function public.seotda_move(p_match uuid, p_revision integer, p_move text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seat integer := public.seotda_seat(p_match); m public.matches; s jsonb; ns jsonb; c jsonb; v_count integer; v_status text;
begin
  select event_count, status into v_count, v_status from public.matches where id = p_match;
  -- 이미 지난 마감이나 자리 비움 소진을 뒤늦은 수로 피하지 못한다.
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match for update;
  -- 시계 확인이 판을 바꿨으면(서버가 대신 골랐거나 끝냈으면) 예외로 되돌리지 않고 최신 상태를 돌려준다.
  if m.event_count is distinct from v_count or m.status is distinct from v_status then
    return public.seotda_snapshot(p_match, v_seat);
  end if;
  if m.status <> 'playing' or not (m.log ? 'seotda') then raise exception 'match not playing'; end if;
  if p_revision is distinct from m.event_count then raise exception 'stale revision'; end if;
  select state into s from public.seotda_secrets where match_id = p_match for update;
  if public.seotda_current_seat(s) is distinct from v_seat then raise exception 'not your turn'; end if;
  ns := public.seotda_bot_chain(public.seotda_apply(s, v_seat, p_move), public.seotda_levels(m));
  -- 차례 주인이 직접 둔 수는 접속 소식이기도 하다.
  insert into public.match_presence(match_id, seat, seen_at) values (p_match, v_seat, now())
  on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
  c := m.clock;
  if c is not null and c ->> 'end' is null then
    c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', v_seat, 'present', true), now()) -> 'clock';
  end if;
  perform public.seotda_write(p_match, ns, c, v_seat, now());
  return public.seotda_snapshot(p_match, v_seat);
end;
$$;
revoke execute on function public.seotda_move(uuid, integer, text) from public, anon;
grant execute on function public.seotda_move(uuid, integer, text) to authenticated;

-- 섯다 판의 끝: 남은 묶음을 돌려주고 정산 행을 남긴다.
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

-- ── 3부: 시계·대신 고르기·나가기·무효·전적 ─────────────────────────────────────
-- 섯다 판의 시계 확인. 마감을 새로 놓친 차례는 서버가 대신 고르고(체크할 수 있으면 체크, 아니면 다이), 세 번 이어 넘긴 사람과
-- 자리 비움 몫이 다한 사람(2좌석은 시계가 끝낸 진 사람)은 그 판을 다이하고 일어난다. 그 뒤 컴퓨터 차례를 이어 두고 한 번에 쓴다.
create or replace function public.seotda_tick(p_match uuid, p_now timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; r jsonb; c jsonb; drops jsonb; leavers integer[]; st jsonb; ns jsonb; ev jsonb := '[]'; chained jsonb;
  seat integer; v_turn integer; missed boolean; changed boolean := false; v_end text; v_exhausted integer[];
  dir integer;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or m.clock is null or not (m.log ? 'seotda') then return; end if;
  r := public.clock_step(m.clock, public.clock_tick_event(m), p_now);
  c := r -> 'clock'; drops := coalesce(r -> 'drops', '[]'::jsonb);
  select coalesce(array_agg(value::integer), '{}') into leavers from jsonb_array_elements_text(drops);
  v_end := c -> 'end' ->> 'reason';
  dir := coalesce((m.opening ->> 'direction')::integer, 1);
  -- 패를 나눈 뒤에는 무효가 없다(설계): 아무도 접속해 있지 않아 시계가 무효로 끝냈으면, 자리 비움 몫이 다한 좌석을 일으키고
  -- 끝은 엔진이 정한다. 2좌석은 남은 사람이 이기는 'away' 끝이고, N좌석은 그 좌석만 빠진다.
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
          if c -> 'end' ->> 'reason' = 'last' then c := c || '{"end": null}'::jsonb; end if;
          drops := drops || jsonb_build_array(seat);
        end loop;
      end if;
      leavers := leavers || v_exhausted;
      v_end := c -> 'end' ->> 'reason';
    end if;
  end if;
  if m.seat_count = 2 and v_end in ('timeout', 'away') then leavers := array[1 - (c -> 'end' ->> 'winner')::integer]; end if;
  missed := c ->> 'phase' = 'play' and coalesce((c ->> 'turnMissed')::boolean, false)
            and not coalesce((m.clock ->> 'turnMissed')::boolean, false);
  select state into st from public.seotda_secrets where match_id = p_match for update;
  v_turn := public.seotda_current_seat(st);
  foreach seat in array leavers loop
    ns := public.seotda_leave(st, seat);
    if ns is distinct from st then ev := ev || (ns -> 'events'); st := ns; changed := true; end if;
  end loop;
  if missed and v_turn is not null and not (v_turn = any(leavers)) and public.seotda_current_seat(st) = v_turn then
    st := public.seotda_apply(st, v_turn, public.seotda_default_move(st));
    ev := ev || (st -> 'events'); changed := true;
  end if;
  if changed then
    chained := public.seotda_bot_chain(st || '{"events": []}'::jsonb, public.seotda_levels(m));
    st := chained || jsonb_build_object('events', ev || (chained -> 'events'));
    perform public.seotda_write(p_match, st, c, null, p_now, drops);
  else
    if v_end = 'last' and public.seotda_current_seat(st) is not null then c := c || '{"end": null}'::jsonb; end if;
    perform public.clock_store_drops(p_match, c, drops);
  end if;
end;
$$;
revoke execute on function public.seotda_tick(uuid, timestamptz) from public, anon, authenticated;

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
  if m.seat_count = 2 and m.tournament_id is null and m.game not in ('matgo', 'seotda') then raise exception 'not a group match'; end if;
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
  if m.seat_count = 2 then
    if m.status = 'playing' and m.clock is not null and m.clock ->> 'end' is null then
      c := jsonb_set(m.clock, array['present', s::text], 'false'::jsonb);
      c := c || jsonb_build_object('deadline', null, 'end',
        case when m.game in ('matgo', 'seotda') and not coalesce((m.clock ->> 'started')::boolean, false)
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

create or replace function public.account_game_record(p_uid uuid, p_game text)
returns jsonb language sql stable security definer set search_path = '' as $$
  with games as (
    select (m.host_uid = p_uid and m.winner_seat = 0) or (m.guest_uid = p_uid and m.winner_seat = 1) as won
      from public.matches m
     where m.status = 'finished' and m.game = p_game and m.seat_count = 2 and m.tournament_id is null
       and p_uid in (m.host_uid, m.guest_uid) and p_game <> 'seotda'
    union all
    select public.group_outcome(m.seats, array_position(m.seat_uids, p_uid) - 1) = 'win'
      from public.matches m
     where m.status = 'finished' and m.game = p_game and m.seat_count > 2 and p_uid = any(m.seat_uids) and p_game <> 'seotda'
    union all
    -- 섯다는 묶은 돈 대비 손익의 부호로 센다(이김 > 0, 비김 = 0, 짐 < 0).
    select x.released - x.held > 0
      from public.seotda_seats x join public.matches m on m.id = x.match_id
     where p_game = 'seotda' and m.game = 'seotda' and m.status = 'finished' and x.uid = p_uid
    union all
    select public.tournament_outcome(t, (e ->> 'seat')::integer) = 'win'
      from public.tournaments t, jsonb_array_elements(t.entrants) e
     where t.stage = 'finished' and t.game = p_game and e ->> 'bot' is null and (e ->> 'uid')::uuid = p_uid)
  select jsonb_build_object('wins', count(*) filter (where won), 'games', count(*)) from games;
$$;
revoke execute on function public.account_game_record(uuid, text) from public, anon, authenticated;

notify pgrst, 'reload schema';
