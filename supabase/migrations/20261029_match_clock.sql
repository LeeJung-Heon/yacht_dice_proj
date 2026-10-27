-- P15b: 운영 반영은 Claude가 한다. 이전 방(opening null)은 시계를 만들지 않는다.
alter table public.matches add column if not exists clock jsonb;
alter table public.matches add column if not exists end_reason text
  check (end_reason in ('timeout', 'away', 'void'));
-- 좌석 밖 차례는 시계 배열을 엉뚱하게 읽고 승자 좌석 검사를 깨 쓸기 전체를 멈추므로, 새로 쓰는 값부터 막는다.
alter table public.matches add constraint matches_turn_seat_check
  check (turn_seat is null or turn_seat in (0, 1)) not valid;
create table public.match_presence (
  match_id uuid not null references public.matches(id) on delete cascade,
  seat smallint not null check (seat in (0, 1)),
  seen_at timestamptz not null,
  primary key (match_id, seat)
);
alter table public.match_presence enable row level security;
revoke all on table public.match_presence from public, anon, authenticated;

create or replace function public.turn_limit_ms(p_game text)
returns integer language sql immutable set search_path = '' as $$
  select case when p_game = 'yacht' then 60000 else 30000 end;
$$;
revoke execute on function public.turn_limit_ms(text) from public, anon;
grant execute on function public.turn_limit_ms(text) to authenticated;

-- 표를 읽지 않는다. 같은 시계·사건·시각은 항상 같은 결과를 낸다.
create or replace function public.clock_step(p_clock jsonb, p_event jsonb, p_now timestamptz)
returns jsonb language plpgsql stable set search_path = '' set timezone = 'UTC' as $$
declare
  c jsonb := coalesce(p_clock, '{"phase":"opening","actors":[],"limitMs":8000,"deadline":null,"leftMs":null,"turnMissed":false,"misses":[0,0],"present":[false,false],"seen":[null,null],"awayUsedMs":[0,0],"awaySince":[null,null],"started":false,"end":null}'::jsonb);
  expired jsonb := '[]';
  kind text := p_event ->> 'type';
  s integer; i integer; moved integer; actor integer; chosen_seat integer;
  on_screen boolean; was_present boolean;
  actors jsonb; deadline timestamptz; since_at timestamptz; seen_at timestamptz;
  next_at timestamptz; candidate timestamptz; chosen text;
  used bigint; left_ms bigint; missed integer; limit_ms integer;
begin
  if c ->> 'end' is not null then return jsonb_build_object('clock', c, 'expired', expired); end if;
  if kind = 'presence' then
    s := (p_event ->> 'seat')::integer;
    on_screen := (p_event ->> 'present')::boolean;
    if s is null or s not in (0, 1) or on_screen is null then raise exception 'invalid presence'; end if;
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
    if moved is not null and not (c ->> 'turnMissed')::boolean then
      deadline := (c ->> 'deadline')::timestamptz;
      missed := case when deadline is not null and p_now <= deadline + interval '1500 milliseconds'
                     then 0 else (c -> 'misses' ->> moved)::integer + 1 end;
      c := jsonb_set(c, array['misses', moved::text], to_jsonb(missed));
      if missed >= 3 then
        c := c || jsonb_build_object('end', jsonb_build_object('reason', 'timeout', 'winner', 1 - moved), 'deadline', null);
        return jsonb_build_object('clock', c, 'expired', expired);
      end if;
    end if;
    actors := p_event -> 'actors';
    limit_ms := (p_event ->> 'limitMs')::integer;
    for s in 0..1 loop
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
    for s in 0..1 loop
      seen_at := greatest((c -> 'seen' ->> s)::timestamptz, (p_event -> 'seen' ->> s)::timestamptz);
      c := jsonb_set(c, array['seen', s::text], coalesce(to_jsonb(seen_at), 'null'::jsonb));
    end loop;
    loop
      next_at := null; chosen := null; chosen_seat := null;
      -- 동시 사건은 나감 → 몫 소진 → 마감 순서다. 실제로 먼저인 사건이 언제나 우선이다.
      for s in 0..1 loop
        if (c -> 'present' ->> s)::boolean then
          candidate := (c -> 'seen' ->> s)::timestamptz + interval '25 seconds';
          if candidate <= p_now and (next_at is null or candidate < next_at) then
            next_at := candidate; chosen := 'absence'; chosen_seat := s;
          end if;
        end if;
      end loop;
      for s in 0..1 loop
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
        if (c ->> 'started')::boolean and (c -> 'present' ->> (1 - chosen_seat))::boolean then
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
        missed := (c -> 'misses' ->> actor)::integer + 1;
        c := jsonb_set(c, array['misses', actor::text], to_jsonb(missed));
        c := c || jsonb_build_object('turnMissed', true,
          'deadline', (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
        if missed >= 3 then
          c := c || jsonb_build_object('end', jsonb_build_object('reason', 'timeout', 'winner', 1 - actor), 'deadline', null);
        end if;
      end if;
      exit when c ->> 'end' is not null;
    end loop;
  else
    raise exception 'invalid clock event';
  end if;
  return jsonb_build_object('clock', c, 'expired', expired);
end;
$$;
revoke execute on function public.clock_step(jsonb, jsonb, timestamptz) from public, anon;
grant execute on function public.clock_step(jsonb, jsonb, timestamptz) to authenticated;

-- 아래 함수는 서버 감싸개끼리만 부른다. 공개 RPC에서 참가자를 확인한다.
create or replace function public.clock_seen(p_match uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_array(
    (select seen_at from public.match_presence where match_id = p_match and seat = 0),
    (select seen_at from public.match_presence where match_id = p_match and seat = 1));
$$;
revoke execute on function public.clock_seen(uuid) from public, anon, authenticated;

create or replace function public.matches_guard_clock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.clock is not null or new.end_reason is not null then raise exception 'clock is server-owned'; end if;
  else
    if old.clock is not null and old.status = 'abandoned' then raise exception 'match is over'; end if;
    if current_setting('yacht.clock', true) is distinct from 'on' then
      -- 시계가 붙은 판은 앱이 끝냄으로만 상태를 바꾼다. 대기로 되돌려 지우거나 한 경기 제한을 피하지 못한다.
      if new.clock is distinct from old.clock or new.end_reason is distinct from old.end_reason
         or (old.clock is not null and new.status is distinct from old.status and new.status <> 'finished')
         or (new.opening is not null and old.status = 'waiting' and new.status = 'playing') then raise exception 'clock is server-owned'; end if;
    end if;
  end if;
  return new;
end;
$$;
create trigger matches_guard_clock before insert or update on public.matches for each row execute function public.matches_guard_clock();
revoke execute on function public.matches_guard_clock() from public, anon, authenticated;

-- 요트를 서버가 시간 초과나 나감으로 끝낼 때 두 사람의 총점이 같으면 무승부다(사용자 결정). 총점은 앱이 쓴 값을 믿는다.
create or replace function public.clock_settle(p_clock jsonb, p_game text, p_totals integer[])
returns jsonb language sql immutable set search_path = '' as $$
  select case when p_game = 'yacht' and p_clock -> 'end' ->> 'reason' in ('timeout', 'away')
                   and array_length(p_totals, 1) = 2 and p_totals[1] = p_totals[2]
              then jsonb_set(p_clock, '{end,winner}', 'null'::jsonb) else p_clock end;
$$;
revoke execute on function public.clock_settle(jsonb, text, integer[]) from public, anon, authenticated;

create or replace function public.clock_store(p_match uuid, p_clock jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; reason text := p_clock -> 'end' ->> 'reason';
begin
  select * into m from public.matches where id = p_match for update;
  if m.status <> 'playing' or m.clock is null then return; end if;
  p_clock := public.clock_settle(p_clock, m.game, m.totals);
  -- 살아 있음만 바뀐 경우에는 matches를 쓰지 않아 브로드캐스트가 늘지 않는다.
  if (m.clock - 'seen') is not distinct from (p_clock - 'seen') then return; end if;
  perform set_config('yacht.clock', 'on', true);
  update public.matches set clock = p_clock,
    status = case when reason = 'void' then 'abandoned' when reason is not null then 'finished' else status end,
    winner_seat = case when reason is not null then (p_clock -> 'end' ->> 'winner')::smallint else winner_seat end,
    end_reason = reason
    where id = p_match;
  perform set_config('yacht.clock', 'off', true);
end;
$$;
revoke execute on function public.clock_store(uuid, jsonb) from public, anon, authenticated;

create or replace function public.matches_tick_turn()
returns trigger language plpgsql security definer set search_path = '' as $$
declare c jsonb; reason text; mover integer;
begin
  if old.clock is null or old.opening ->> 'firstSeat' is null or old.status <> 'playing'
     or current_setting('yacht.clock', true) = 'on' then return new; end if;
  -- 차례가 빈 진행 판은 마감도 몫 소진도 없어 영원히 남으므로, 끝내는 쓰기만 차례를 비운다.
  if new.status = 'playing' and new.turn_seat is null then raise exception 'turn seat required'; end if;
  if new.turn_seat is distinct from old.turn_seat or (new.game <> 'yacht' and new.event_count > old.event_count)
     or new.event_count > old.event_count or new.status = 'finished' then
    -- 쓸기가 늦어져도 이미 지난 세 번째 마감이나 몫 소진을 뒤늦은 수로 피하지 못한다.
    c := public.clock_step(old.clock, jsonb_build_object('type', 'tick', 'seen', public.clock_seen(old.id)), now()) -> 'clock';
    -- 차례 주인이 직접 둔 수는 접속 소식이기도 하다. 심장 박동 하나를 놓쳐 나감으로 보인 사이의 수를 놓친 수로 세지 않는다.
    mover := case (select auth.uid()) when old.host_uid then 0 when old.guest_uid then 1 end;
    if c ->> 'end' is null and mover is not null and c -> 'actors' @> jsonb_build_array(mover) then
      insert into public.match_presence(match_id, seat, seen_at) values (old.id, mover, now())
        on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
      c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', mover, 'present', true), now()) -> 'clock';
    end if;
    if new.turn_seat is distinct from old.turn_seat or new.game <> 'yacht' or new.status = 'finished' then
      c := public.clock_step(c, jsonb_build_object('type', 'step', 'phase', 'play',
        'actors', case when new.turn_seat is null then '[]'::jsonb else jsonb_build_array(new.turn_seat) end,
        'limitMs', public.turn_limit_ms(new.game), 'moved', old.turn_seat, 'started', true), now()) -> 'clock';
    elsif c ->> 'end' is null then
      -- 요트의 굴림·고정도 첫 수다. 차례 주인이 그대로이면 마감은 새로 채우지 않는다.
      c := c || '{"started":true}'::jsonb;
    end if;
    c := public.clock_settle(c, new.game, new.totals);
    reason := c -> 'end' ->> 'reason';
    if reason is not null then
      new.status := case when reason = 'void' then 'abandoned' else 'finished' end;
      new.winner_seat := (c -> 'end' ->> 'winner')::smallint;
      new.end_reason := reason;
    elsif new.status = 'finished' then
      c := c || '{"deadline":null,"leftMs":null,"actors":[],"awaySince":[null,null]}'::jsonb;
    end if;
    new.clock := c;
  end if;
  return new;
end;
$$;
create trigger matches_tick_turn before update on public.matches for each row execute function public.matches_tick_turn();
revoke execute on function public.matches_tick_turn() from public, anon, authenticated;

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
  else
    select coalesce(jsonb_agg(s order by s), '[]'::jsonb) into actors
      from generate_series(0, 1) s where not (p_opening -> 'thrown' ->> s)::boolean;
  end if;
  return public.clock_step(p_clock, jsonb_build_object('type', 'step', 'phase', phase,
    'actors', actors, 'limitMs', limit_ms, 'started', false), p_now) -> 'clock';
end;
$$;
revoke execute on function public.opening_clock(jsonb, jsonb, text, timestamptz) from public, anon, authenticated;

create or replace function public.rps_throw_as(p_match uuid, p_hand smallint, p_seat smallint, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  m public.matches;
  v_seat integer := p_seat;
  v_round integer;
  v_opening jsonb;
  v_hands integer[];
  v_winner integer;
begin
  if p_seat is null or p_seat not in (0, 1) then raise exception 'invalid seat'; end if;
  if p_hand is null or p_hand not in (0, 1, 2) then raise exception 'invalid hand'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if m.status <> 'playing' or m.opening is null then raise exception 'opening unavailable'; end if;
  if m.opening ->> 'winner' is not null or m.opening ->> 'firstSeat' is not null then
    raise exception 'opening is decided';
  end if;
  v_round := (m.opening ->> 'round')::integer;
  if exists (select 1 from public.match_rps where match_id = p_match and round = v_round and seat = v_seat) then
    raise exception 'already thrown';
  end if;
  insert into public.match_rps(match_id, round, seat, hand) values (p_match, v_round, v_seat, p_hand);
  v_opening := jsonb_set(m.opening, array['thrown', v_seat::text], 'true'::jsonb);
  select array_agg(hand::integer order by seat) into v_hands from public.match_rps
   where match_id = p_match and round = v_round;
  if array_length(v_hands, 1) = 2 then
    v_opening := v_opening || jsonb_build_object('last', jsonb_build_object('round', v_round, 'hands', v_hands));
    if v_hands[1] = v_hands[2] then
      v_opening := v_opening || jsonb_build_object('round', v_round + 1, 'thrown', jsonb_build_array(false, false), 'winner', null);
    else
      v_winner := case when (v_hands[1] - v_hands[2] + 3) % 3 = 1 then 0 else 1 end;
      v_opening := v_opening || jsonb_build_object('winner', v_winner);
    end if;
  end if;
  perform set_config('yacht.opening', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches set clock = public.opening_clock(m.clock, v_opening, m.game, p_now), opening = v_opening where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  return v_opening;
end;
$$;
revoke execute on function public.rps_throw_as(uuid, smallint, smallint, timestamptz) from public, anon, authenticated;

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
  return v_opening;
end;
$$;
revoke execute on function public.rps_choose_as(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

-- 같은 참가자의 동시 입장도 한 경기만 허용한다. 좌석 둘을 같은 순서로 잠근다.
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
                and (m.host_uid = any(p_uids) or m.guest_uid = any(p_uids))) then
    -- 바쁜 쪽이 방을 연 사람뿐이면 들어오는 사람에게는 그 방이 없는 것과 같다.
    if p_self is not null and not exists (select 1 from public.matches m
              where m.status = 'playing' and m.clock is not null
                and (p_exclude is null or m.id <> p_exclude)
                and (m.host_uid = p_self or m.guest_uid = p_self)) then
      raise exception 'room not found';
    end if;
    raise exception 'match in progress';
  end if;
end;
$$;
revoke execute on function public.ensure_match_available(uuid[], uuid, uuid) from public, anon, authenticated;

create or replace function public.join_match(
  p_code text, p_name text, p_player text default null,
  p_rules_version integer default 1, p_game text default null
)
returns public.matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_rules_version integer;
  m public.matches;
begin
  if v_uid is null then
    raise exception 'not signed in';
  end if;
  if p_name is null or char_length(p_name) not between 1 and 20 then
    raise exception 'invalid name';
  end if;
  if p_player is not null
     and not exists (select 1 from public.profiles p where p.player = p_player and p.uid = v_uid) then
    raise exception 'player is not linked';
  end if;

  -- 버전 확인과 자리 배정을 같은 행 잠금 안에서 처리해 검사 사이에 다른 게스트가 들어올 수 없다.
  select * into m from public.matches
   where code = p_code and status = 'waiting' and guest_uid is null and host_uid <> v_uid
   for update;
  if m.id is null then
    raise exception 'room not found';
  end if;
  if p_game is not null and p_game is distinct from m.game then
    raise exception 'game mismatch';
  end if;
  v_rules_version := coalesce((m.log ->> 'rulesVersion')::integer, 1);
  if p_rules_version is distinct from v_rules_version then
    raise exception 'rules version mismatch';
  end if;
  perform public.ensure_match_available(array[m.host_uid, v_uid], m.id, v_uid);
  -- 들어온 사람이 열어 둔 대기 방은 닫는다. 남겨 두면 그 방에 들어오는 사람이 엉뚱한 오류를 받는다.
  -- 같은 순간 그 방에 들어오려고 잠근 요청과 교착하지 않도록 잠긴 방은 건너뛴다. 남은 방은 위 확인이 방 없음으로 돌려보낸다.
  delete from public.matches where id in (
    select id from public.matches where host_uid = v_uid and status = 'waiting' and id <> m.id for update skip locked);
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = case when opening is not null then public.clock_step(null,
           '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock' else null end,
         guest_uid = v_uid, guest_name = p_name, guest_player = p_player, status = 'playing'
   where id = m.id
   returning * into m;
  perform set_config('yacht.clock', 'off', true);
  return m;
end;
$$;

-- 이미 행을 잠근 감싸개와 쓸기에서 쓰는 내부 판정이다.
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
      r := (m.opening ->> 'round')::integer; winner := (m.opening ->> 'winner')::integer;
      if winner is not null then
        perform public.rps_choose_as(p_match, true, winner::smallint, p_now);
      else
        for s in select value::integer from jsonb_array_elements_text(expired) loop
          select * into m from public.matches where id = p_match;
          if m.status = 'playing' and (m.opening ->> 'round')::integer = r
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

create or replace function public.match_tick(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if v_uid is distinct from m.host_uid and v_uid is distinct from m.guest_uid then raise exception 'not a participant'; end if;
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
  if v_uid = m.host_uid then s := 0;
  elsif v_uid = m.guest_uid then s := 1;
  else raise exception 'not a participant'; end if;
  -- 새 소식으로 오래 끊긴 구간을 지우지 않도록 이전 소식부터 먼저 판정한다.
  result := public.clock_tick_as(p_match, now());
  c := result -> 'clock';
  if c = 'null'::jsonb or c ->> 'end' is not null or result ->> 'status' <> 'playing' then return result; end if;
  insert into public.match_presence(match_id, seat, seen_at) values(p_match, s, now())
    on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
  c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', s, 'present', p_present), now()) -> 'clock';
  perform public.clock_store(p_match, c);
  return public.clock_tick_as(p_match, now());
end;
$$;
revoke execute on function public.match_presence(uuid, boolean) from public, anon;
grant execute on function public.match_presence(uuid, boolean) to authenticated;

-- 공개 가위바위보 RPC는 본인 좌석을 구한 뒤 같은 서버 판정을 거친다.
create or replace function public.rps_throw(p_match uuid, p_hand smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; previous_round integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if v_uid = m.host_uid then s := 0; elsif v_uid = m.guest_uid then s := 1; else raise exception 'not a participant'; end if;
  if p_hand is null or p_hand not in (0, 1, 2) then raise exception 'invalid hand'; end if;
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
create or replace function public.rps_choose(p_match uuid, p_first boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if v_uid = m.host_uid then s := 0; elsif v_uid = m.guest_uid then s := 1; else raise exception 'not a participant'; end if;
  if p_first is null then raise exception 'invalid choice'; end if;
  if m.opening ->> 'firstSeat' is not null then raise exception 'opening is decided'; end if;
  if (m.opening ->> 'winner')::integer is distinct from s then raise exception 'only winner can choose'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  if m.clock ->> 'end' is not null or m.opening ->> 'firstSeat' is not null then return m.opening; end if;
  return public.rps_choose_as(p_match, p_first, s, now());
end;
$$;
revoke execute on function public.rps_throw(uuid, smallint), public.rps_choose(uuid, boolean) from public, anon;
grant execute on function public.rps_throw(uuid, smallint), public.rps_choose(uuid, boolean) to authenticated;

create or replace function public.clock_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; seen jsonb; due boolean; s integer;
begin
  for m in select * from public.matches where status = 'playing' and clock is not null loop
    seen := public.clock_seen(m.id);
    due := coalesce((m.clock ->> 'deadline')::timestamptz + interval '1500 milliseconds' <= now(), false);
    for s in 0..1 loop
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
select cron.schedule('match-clock-sweep', '15 seconds', $$select public.clock_sweep()$$);

-- 이전 방만 기존 3일 방치 규칙을 따른다.
create or replace function public.mark_abandoned_matches()
returns integer language sql security definer set search_path = '' as $$
  with updated as (
    update public.matches set status = 'abandoned'
      where status = 'playing' and opening is null and updated_at < now() - interval '3 days'
      returning 1)
  select count(*)::integer from updated;
$$;
revoke execute on function public.mark_abandoned_matches() from public, anon, authenticated;
notify pgrst, 'reload schema';

-- RPC 밖의 이전 방 입장도 확인한다. 평소 수·시계 갱신은 이 잠금을 잡지 않는다.
create or replace function public.matches_guard_active()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    perform public.ensure_match_available(array[new.host_uid, new.guest_uid], new.id);
  elsif (new.status = 'playing' and old.status <> 'playing')
        or (new.guest_uid is not null and new.guest_uid is distinct from old.guest_uid) then
    perform public.ensure_match_available(array[new.host_uid, new.guest_uid], new.id);
  end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_active() from public, anon, authenticated;
create trigger matches_guard_active before insert or update on public.matches
  for each row execute function public.matches_guard_active();

create or replace function public.matches_guard_delete()
returns trigger language plpgsql set search_path = '' as $$
begin
  -- 계정 삭제가 이어 지우는 행은 막지 않는다. 앱의 직접 삭제만 대기·무효 방으로 제한한다.
  if pg_trigger_depth() > 1 then return old; end if;
  if old.status = 'finished' or (old.status = 'playing' and old.clock is not null) then
    raise exception 'match cannot be deleted';
  end if;
  return old;
end;
$$;
revoke execute on function public.matches_guard_delete() from public, anon, authenticated;
create trigger matches_guard_delete before delete on public.matches
  for each row execute function public.matches_guard_delete();
