-- P18a 로비·대기실·초대. 방은 여러 판을 거치며 남고, 방장이 시작하면 기존 2좌석 matches 행이 방에 딸려 열린다.
-- 설계: docs/superpowers/specs/2026-10-28-p18-rooms-lobby-design.md

-- ── 방과 좌석 ────────────────────────────────────────────────────────────────
create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  game text not null check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery')),
  title text not null check (char_length(title) between 1 and 20),
  capacity smallint not null check (capacity between 2 and 4),
  stake integer not null check (stake in (10000, 50000, 100000, 500000)),
  password_salt text,
  password_hash text,
  host_uid uuid not null references public.accounts(uid) on delete cascade,
  status text not null default 'waiting' check (status in ('waiting', 'playing')),
  current_match uuid references public.matches(id) on delete set null,
  created_at timestamptz not null default now()
);
create index rooms_game_created on public.rooms(game, created_at desc);
alter table public.rooms enable row level security;
revoke all on public.rooms from public, anon, authenticated;

create table public.room_seats (
  room_id uuid references public.rooms(id) on delete cascade,
  seat smallint check (seat between 0 and 3),
  uid uuid references public.accounts(uid) on delete cascade,
  bot_level text check (bot_level in ('easy', 'normal', 'hard')),
  ready boolean not null default false,
  seen_at timestamptz not null default now(),
  primary key (room_id, seat),
  unique (room_id, uid),
  check ((uid is null) <> (bot_level is null))
);
create index room_seats_uid on public.room_seats(uid);
alter table public.room_seats enable row level security;
revoke all on public.room_seats from public, anon, authenticated;

-- 대기실 화면이 Realtime으로 자기 방의 변화를 받도록 앉은 사람에게만 읽기를 연다. 비밀번호 열은 열지 않는다.
create or replace function public.is_room_member(p_room uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid = (select auth.uid()));
$$;
revoke execute on function public.is_room_member(uuid) from public, anon;
grant execute on function public.is_room_member(uuid) to authenticated;
grant select (id, game, title, capacity, stake, host_uid, status, current_match, created_at) on public.rooms to authenticated;
create policy rooms_read_member on public.rooms for select to authenticated using (public.is_room_member(id));
grant select on public.room_seats to authenticated;
create policy room_seats_read_member on public.room_seats for select to authenticated using (public.is_room_member(room_id));

create or replace function public.room_password_hash(p_salt text, p_password text)
returns text language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(p_salt || p_password, 'UTF8')), 'hex');
$$;
revoke execute on function public.room_password_hash(text, text) from public, anon, authenticated;

-- 그 게임의 계정 전적. 다른 사람의 판은 앱이 읽을 수 없으므로 서버가 센다.
create or replace function public.account_game_record(p_uid uuid, p_game text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'wins', count(*) filter (where (m.host_uid = p_uid and m.winner_seat = 0) or (m.guest_uid = p_uid and m.winner_seat = 1)),
    'games', count(*))
    from public.matches m
   where m.status = 'finished' and m.game = p_game and p_uid in (m.host_uid, m.guest_uid);
$$;
revoke execute on function public.account_game_record(uuid, text) from public, anon, authenticated;

-- 두 사람 사이에 어느 쪽이든 차단이 있는가.
create or replace function public.blocked_between(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.blocks b where (b.blocker = p_a and b.blocked = p_b) or (b.blocker = p_b and b.blocked = p_a));
$$;
revoke execute on function public.blocked_between(uuid, uuid) from public, anon, authenticated;

create or replace function public.require_room_player()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  if exists (select 1 from public.accounts a where a.uid = v_uid and a.suspended) then raise exception 'account suspended'; end if;
  if public.account_display_name(v_uid) is null then raise exception 'nickname required'; end if;
  return v_uid;
end;
$$;
revoke execute on function public.require_room_player() from public, anon, authenticated;

-- 좌석을 비운다. 방장이 나가면 남은 사람 중 가장 위 좌석이 방장이 되고, 사람이 없으면 방을 지운다.
create or replace function public.room_remove_seat(p_room uuid, p_uid uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_next uuid;
begin
  delete from public.room_seats where room_id = p_room and uid = p_uid;
  select s.uid into v_next from public.room_seats s where s.room_id = p_room and s.uid is not null order by s.seat limit 1;
  if v_next is null then
    delete from public.rooms where id = p_room;
  elsif (select host_uid from public.rooms where id = p_room) = p_uid then
    update public.rooms set host_uid = v_next where id = p_room;
  end if;
end;
$$;
revoke execute on function public.room_remove_seat(uuid, uuid) from public, anon, authenticated;

-- 한 사람은 한 방에만 앉는다. 다른 방에 앉거나 방을 만들면 앉아 있던 대기 방(또는 컴퓨터 판 중인 방)에서 먼저 나온다.
create or replace function public.room_leave_others(p_uid uuid, p_keep uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_room uuid;
begin
  for v_room in select s.room_id from public.room_seats s join public.rooms r on r.id = s.room_id
                 where s.uid = p_uid and s.room_id is distinct from p_keep and r.current_match is null loop
    perform public.room_remove_seat(v_room, p_uid);
  end loop;
end;
$$;
revoke execute on function public.room_leave_others(uuid, uuid) from public, anon, authenticated;

create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or p_stake not in (10000, 50000, 100000, 500000) then raise exception 'invalid stake'; end if;
  -- 18a는 모든 게임이 2인이다. 18b(요트 3–4인)와 18c(4인 토너먼트)가 넓힌다.
  if p_capacity is distinct from 2::smallint then raise exception 'invalid capacity'; end if;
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
revoke execute on function public.create_room(text, text, integer, smallint, text) from public, anon;
grant execute on function public.create_room(text, text, integer, smallint, text) to authenticated;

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
revoke execute on function public.room_state(uuid) from public, anon;
grant execute on function public.room_state(uuid) to authenticated;

-- 앱을 다시 연 사람이 앉아 있던 대기실로 돌아간다. 여러 방에 앉아 있으면 가장 최근에 소식을 보낸 방이고, 없으면 null이다.
create or replace function public.my_room()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); v_room uuid;
begin
  select s.room_id into v_room from public.room_seats s where s.uid = v_uid order by s.seen_at desc nulls last limit 1;
  if v_room is null then return null; end if;
  return public.room_state(v_room);
end;
$$;
revoke execute on function public.my_room() from public, anon;
grant execute on function public.my_room() to authenticated;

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
       and (p_max_stake is null or r.stake <= p_max_stake)
     order by r.created_at desc
     limit 60) x;
$$;
revoke execute on function public.lobby_rooms(text, boolean, boolean, integer) from public, anon;
grant execute on function public.lobby_rooms(text, boolean, boolean, integer) to authenticated;

-- 좌석을 하나 준다. 방 행을 잠가 마지막 빈자리에 동시에 들어온 두 사람 중 한 사람만 앉는다.
create or replace function public.room_take_seat(p_room uuid, p_uid uuid, p_password text, p_check_password boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v_seat smallint;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.id is null or r.status <> 'waiting'
     or exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid is not null and public.blocked_between(s.uid, p_uid)) then
    raise exception 'room not found';
  end if;
  if exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid = p_uid) then
    return public.room_state(p_room);
  end if;
  if p_check_password and r.password_hash is not null
     and (p_password is null or public.room_password_hash(r.password_salt, p_password) <> r.password_hash) then
    raise exception 'wrong password';
  end if;
  select min(g.n)::smallint into v_seat from generate_series(0, r.capacity - 1) g(n)
   where not exists (select 1 from public.room_seats s where s.room_id = p_room and s.seat = g.n);
  if v_seat is null then raise exception 'room full'; end if;
  perform public.room_leave_others(p_uid, p_room);
  insert into public.room_seats(room_id, seat, uid) values (p_room, v_seat, p_uid);
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.room_take_seat(uuid, uuid, text, boolean) from public, anon, authenticated;

create or replace function public.join_room(p_room uuid, p_password text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  return public.room_take_seat(p_room, public.require_room_player(), p_password, true);
end;
$$;
revoke execute on function public.join_room(uuid, text) from public, anon;
grant execute on function public.join_room(uuid, text) to authenticated;

create or replace function public.leave_room(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  perform 1 from public.rooms where id = p_room for update;
  perform public.room_remove_seat(p_room, v_uid);
end;
$$;
revoke execute on function public.leave_room(uuid) from public, anon;
grant execute on function public.leave_room(uuid) to authenticated;

-- ── 준비·판돈·컴퓨터·접속 소식 ───────────────────────────────────────────────
create or replace function public.require_room_seat(p_room uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  if not exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid = v_uid) then raise exception 'room not found'; end if;
  return v_uid;
end;
$$;
revoke execute on function public.require_room_seat(uuid) from public, anon, authenticated;

create or replace function public.require_room_host(p_room uuid)
returns public.rooms language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room); r public.rooms;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.host_uid <> v_uid then raise exception 'not host'; end if;
  if r.status <> 'waiting' then raise exception 'room is playing'; end if;
  return r;
end;
$$;
revoke execute on function public.require_room_host(uuid) from public, anon, authenticated;

-- 쓸 수 있는 돈이 판돈보다 적으면 준비할 수 없다. 판돈은 시작할 때 묶는다.
create or replace function public.set_ready(p_room uuid, p_ready boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room); r public.rooms;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.status <> 'waiting' then raise exception 'room is playing'; end if;
  if p_ready and coalesce((select balance from public.wallets where uid = v_uid), 0) < r.stake then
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
  if p_stake is null or p_stake not in (10000, 50000, 100000, 500000) then raise exception 'invalid stake'; end if;
  update public.rooms set stake = p_stake where id = p_room;
  update public.room_seats set ready = false where room_id = p_room and uid is not null;
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.set_room_stake(uuid, integer) from public, anon;
grant execute on function public.set_room_stake(uuid, integer) to authenticated;

create or replace function public.add_room_bot(p_room uuid, p_level text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public.require_room_host(p_room); v_seat smallint;
begin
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

create or replace function public.remove_room_bot(p_room uuid, p_seat smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public.require_room_host(p_room);
begin
  delete from public.room_seats where room_id = p_room and seat = p_seat and uid is null;
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.remove_room_bot(uuid, smallint) from public, anon;
grant execute on function public.remove_room_bot(uuid, smallint) to authenticated;

-- 앱이 방에 앉아 있는 동안 15초마다 보낸다. 60초 넘게 소식이 없으면 쓸기가 자리를 비운다.
create or replace function public.room_heartbeat(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room);
begin
  update public.room_seats set seen_at = now() where room_id = p_room and uid = v_uid;
end;
$$;
revoke execute on function public.room_heartbeat(uuid) from public, anon;
grant execute on function public.room_heartbeat(uuid) to authenticated;

-- 대기 방과 컴퓨터 판 중인 방(판 행 없이 진행 중)에서 끊긴 사람을 뺀다. 사람끼리 판이 진행 중인 방은 판의 시계가
-- 자리 비움을 다루므로 건드리지 않는다. 사람이 하나도 앉지 않은 방(좌석이 비었거나 컴퓨터만 남은 방)은 지운다.
create or replace function public.rooms_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare v record;
begin
  for v in select s.room_id, s.uid from public.room_seats s join public.rooms r on r.id = s.room_id
            where r.current_match is null and s.uid is not null and s.seen_at < now() - interval '60 seconds' loop
    begin
      perform 1 from public.rooms where id = v.room_id for update;
      perform public.room_remove_seat(v.room_id, v.uid);
    exception when others then
      raise warning 'room % sweep failed: %', v.room_id, sqlerrm;
    end;
  end loop;
  delete from public.rooms r where not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null);
end;
$$;
revoke execute on function public.rooms_sweep() from public, anon, authenticated;
select cron.schedule('rooms-sweep', '15 seconds', $$select public.rooms_sweep()$$);

-- ── 시작과 대기실로 돌아오기 ─────────────────────────────────────────────────
-- 판이 어느 방에서 열렸는지 적는 꼬리표다. 외래 키를 걸지 않는다: 방이 지워질 때 `on delete set null`이
-- 끝난 판을 고치려 들면 판 보호 트리거(matches_guard_seats)가 막아 방을 지울 수 없게 된다.
alter table public.matches add column room_id uuid;

-- 판의 방 꼬리표는 서버(start_room)만 붙인다. 앱이 넣거나 바꾸면 남의 방을 대기로 되돌리거나 자기 방을 진행 중에 묶을 수 있다.
create or replace function public.matches_guard_room_id()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated'
     and ((tg_op = 'INSERT' and new.room_id is not null) or (tg_op = 'UPDATE' and new.room_id is distinct from old.room_id)) then
    raise exception 'room is fixed';
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_room_id() from public, anon, authenticated;
create trigger matches_guard_room_id before insert or update of room_id on public.matches
  for each row execute function public.matches_guard_room_id();
create index matches_room on public.matches(room_id) where room_id is not null;

-- 방장이 시작한다. 사람이 모두 준비·접속 중이고 자리가 다 차야 하며, 판돈은 이 순간 사람마다 묶인다.
-- 첫 로그는 게임마다 규칙 버전이 달라 방장의 앱이 지금처럼 만들어 보낸다. 컴퓨터가 앉은 2인 방은 방장 기기의
-- 로컬 컴퓨터 판으로 열고 돈은 오가지 않는다.
create or replace function public.start_room(p_room uuid, p_log jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.rooms := public.require_room_host(p_room);
  v_guest uuid; v_bot text; v_filled integer; m public.matches; v_code text;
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
  select s.bot_level into v_bot from public.room_seats s where s.room_id = p_room and s.uid is null order by s.seat limit 1;
  if v_bot is not null then
    update public.rooms set status = 'playing', current_match = null where id = p_room;
    return jsonb_build_object('kind', 'bot', 'level', v_bot);
  end if;
  select s.uid into v_guest from public.room_seats s where s.room_id = p_room and s.uid <> r.host_uid order by s.seat limit 1;
  perform public.ensure_match_available(array[r.host_uid, v_guest], null, null);
  -- 예전 방 코드로 열어 둔 대기 판이 있으면 한 사람 한 대기 판 규칙에 걸리므로 먼저 닫는다(묶인 판돈은 풀린다).
  delete from public.matches where host_uid = r.host_uid and status = 'waiting';
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id)
      values (v_code, r.host_uid, public.account_display_name(r.host_uid), r.game, p_log,
              '{"round":1,"thrown":[false,false]}'::jsonb, r.stake, p_room)
      returning * into m;
      exit;
    exception when unique_violation then
      if sqlerrm not like '%code%' then raise; end if;
    end;
  end loop;
  perform public.stake_take(m.id, 1::smallint, v_guest, r.stake);
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = public.clock_step(null,
           '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock',
         guest_uid = v_guest, guest_name = public.account_display_name(v_guest), status = 'playing'
   where id = m.id
   returning * into m;
  perform set_config('yacht.clock', 'off', true);
  update public.rooms set status = 'playing', current_match = m.id where id = p_room;
  return jsonb_build_object('kind', 'match', 'match', to_jsonb(m));
end;
$$;
revoke execute on function public.start_room(uuid, jsonb) from public, anon;
grant execute on function public.start_room(uuid, jsonb) to authenticated;

-- 판이 끝나면 방을 대기로 되돌리고 모두의 준비를 푼다. 대기실로 돌아올 시간을 주려고 접속 시각도 새로 둔다.
create or replace function public.room_reopen(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.rooms set status = 'waiting', current_match = null where id = p_room;
  update public.room_seats set ready = false, seen_at = now() where room_id = p_room and uid is not null;
end;
$$;
revoke execute on function public.room_reopen(uuid) from public, anon, authenticated;

create or replace function public.rooms_match_ended()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.room_id is not null and new.status in ('finished', 'abandoned')
     and exists (select 1 from public.rooms r where r.id = new.room_id and r.current_match = new.id) then
    perform public.room_reopen(new.room_id);
  end if;
  return null;
end;
$$;
revoke execute on function public.rooms_match_ended() from public, anon, authenticated;
create trigger rooms_match_ended after update on public.matches
  for each row when (old.status is distinct from new.status) execute function public.rooms_match_ended();

create or replace function public.finish_room_bot(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room); r public.rooms;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.status = 'playing' and r.current_match is null then perform public.room_reopen(p_room); end if;
end;
$$;
revoke execute on function public.finish_room_bot(uuid) from public, anon;
grant execute on function public.finish_room_bot(uuid) to authenticated;

-- ── 계정 검색과 초대 ─────────────────────────────────────────────────────────
-- 닉네임 앞부분이 같은 계정을 찾는다. 나와 차단 관계인 사람과 신고로 가려진 닉네임은 보이지 않는다.
create or replace function public.search_accounts(p_query text, p_game text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); v_q text := btrim(coalesce(p_query, ''));
begin
  if char_length(v_q) not between 1 and 10 then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('uid', a.uid, 'nickname', a.nickname, 'tag', a.tag, 'avatarStyle', a.avatar_style)
                     || public.account_game_record(a.uid, p_game) order by a.nickname, a.tag)
      from (select * from public.accounts a
             where a.nickname is not null and a.tag is not null and not a.nickname_hidden and a.uid <> v_uid
               and starts_with(a.nickname, v_q) and not public.blocked_between(a.uid, v_uid)
             order by a.nickname, a.tag limit 20) a), '[]'::jsonb);
end;
$$;
revoke execute on function public.search_accounts(text, text) from public, anon;
grant execute on function public.search_accounts(text, text) to authenticated;

create table public.room_invites (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  from_uid uuid not null references public.accounts(uid) on delete cascade,
  to_uid uuid not null references public.accounts(uid) on delete cascade,
  created_at timestamptz not null default now(),
  unique (room_id, to_uid)
);
alter table public.room_invites enable row level security;
revoke all on public.room_invites from public, anon, authenticated;
-- 초대가 생기면 notify-turn이 받은 사람의 기기로 "초대가 왔어요"를 보낸다. 형식은 신고 웹훅과 같다.
create trigger room_invites_webhook after insert on public.room_invites
  for each row execute function public.reports_admin_webhook();

create or replace function public.invite_to_room(p_room uuid, p_to uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room); r public.rooms;
begin
  select * into r from public.rooms where id = p_room;
  if p_to = v_uid or not public.is_account(p_to) or public.account_display_name(p_to) is null
     or exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid is not null and public.blocked_between(s.uid, p_to)) then
    raise exception 'account not found';
  end if;
  if r.status <> 'waiting' or (select count(*) from public.room_seats s where s.room_id = p_room) >= r.capacity then
    raise exception 'room full';
  end if;
  if exists (select 1 from public.room_seats s where s.room_id = p_room and s.uid = p_to) then return; end if;
  insert into public.room_invites(room_id, from_uid, to_uid) values (p_room, v_uid, p_to)
  on conflict (room_id, to_uid) do update set from_uid = excluded.from_uid, created_at = now();
end;
$$;
revoke execute on function public.invite_to_room(uuid, uuid) from public, anon;
grant execute on function public.invite_to_room(uuid, uuid) to authenticated;

-- 아직 들어갈 수 있는 방의 초대만 보인다. 방이 시작되거나 차거나 닫히면 사라진다.
create or replace function public.my_invites()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', i.id, 'roomId', r.id, 'fromName', public.account_display_name(i.from_uid), 'title', r.title, 'game', r.game,
             'seated', (select count(*) from public.room_seats s where s.room_id = r.id), 'capacity', r.capacity, 'stake', r.stake)
             order by i.created_at desc)
      from public.room_invites i join public.rooms r on r.id = i.room_id
     where i.to_uid = v_uid and r.status = 'waiting'
       and (select count(*) from public.room_seats s where s.room_id = r.id) < r.capacity
       and not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null and public.blocked_between(s.uid, v_uid))),
    '[]'::jsonb);
end;
$$;
revoke execute on function public.my_invites() from public, anon;
grant execute on function public.my_invites() to authenticated;

-- 수락하면 비밀번호 없이 앉는다. 거절하면 초대를 지운다.
create or replace function public.respond_invite(p_invite uuid, p_accept boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); i public.room_invites; v_state jsonb;
begin
  select * into i from public.room_invites where id = p_invite and to_uid = v_uid;
  if i.id is null then raise exception 'room not found'; end if;
  if not p_accept then
    delete from public.room_invites where id = p_invite;
    return null;
  end if;
  v_state := public.room_take_seat(i.room_id, v_uid, null, false);
  delete from public.room_invites where id = p_invite;
  return v_state;
end;
$$;
revoke execute on function public.respond_invite(uuid, boolean) from public, anon;
grant execute on function public.respond_invite(uuid, boolean) to authenticated;
