-- P18c: 활쏘기·오목·알까기 4인 토너먼트. 토너먼트 하나는 tournaments 한 행이 대진·판돈·진행 단계를 들고,
-- 대진 판(준결승 둘·결승·비겨서 다시 두는 판)은 판돈 없는 지금의 2좌석 matches 행이라 P15 시계와 가위바위보를 그대로 탄다.
-- 2좌석 판(방 코드 join_match, 18a start_room의 2인)과 18b 3–4좌석 판의 행·시계·가위바위보 JSON 모양은 그대로 둔다.
-- 설계: docs/superpowers/specs/2026-10-28-p18-rooms-lobby-design.md("4인 토너먼트 (18c)", "돈")

-- ── 컴퓨터 좌석 2좌석 판 ─────────────────────────────────────────────────────────
-- 손님 좌석이 컴퓨터인 대진 판은 guest_uid가 비고 컴퓨터 단계를 guest_bot에 둔다. 컴퓨터 수는 사람 기기가 올린다.
alter table public.matches add column guest_bot text
  constraint matches_guest_bot_check check (guest_bot in ('easy', 'normal', 'hard'));
-- 대진 판의 토너먼트 꼬리표. room_id와 같은 까닭으로 외래 키를 두지 않는다(토너먼트가 지워져도 판 기록은 남는다).
alter table public.matches add column tournament_id uuid;
-- 0 준결승 A, 1 준결승 B, 2 결승.
alter table public.matches add column bracket_game smallint
  constraint matches_bracket_game_check check (bracket_game between 0 and 2);
create index matches_tournament on public.matches(tournament_id) where tournament_id is not null;

-- 앱은 컴퓨터 좌석과 토너먼트 꼬리표를 넣거나 바꾸지 못하고, 컴퓨터 좌석에 사람을 앉히지 못한다.
create or replace function public.matches_guard_tournament()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated'
     and ((tg_op = 'INSERT' and (new.guest_bot is not null or new.tournament_id is not null or new.bracket_game is not null))
          or (tg_op = 'UPDATE' and (new.guest_bot is distinct from old.guest_bot or new.tournament_id is distinct from old.tournament_id
                                    or new.bracket_game is distinct from old.bracket_game))) then
    raise exception 'tournament is fixed';
  end if;
  if new.guest_bot is not null and new.guest_uid is not null then raise exception 'tournament is fixed'; end if;
  return new;
end;
$$;
drop trigger if exists matches_guard_tournament on public.matches;
create trigger matches_guard_tournament before insert or update on public.matches
  for each row execute function public.matches_guard_tournament();

-- 컴퓨터 차례의 마감이 지나도 컴퓨터는 놓침을 세지 않는다. 컴퓨터 수를 올릴 기기가 사람 하나뿐이므로
-- 사람이 접속해 있으면 마감만 늘리고, 없으면 사람의 자리 비움 몫을 흘려 다 쓰면 컴퓨터가 이긴다(첫 수 전이면 무효).
create or replace function public.clock_step(p_clock jsonb, p_event jsonb, p_now timestamptz)
returns jsonb language plpgsql stable set search_path = '' set "TimeZone" = 'UTC' as $$
declare
  c jsonb := coalesce(p_clock, '{"phase":"opening","actors":[],"limitMs":8000,"deadline":null,"leftMs":null,"turnMissed":false,"misses":[0,0],"present":[false,false],"seen":[null,null],"awayUsedMs":[0,0],"awaySince":[null,null],"started":false,"end":null}'::jsonb);
  expired jsonb := '[]';
  drops jsonb := '[]';
  kind text := p_event ->> 'type';
  grp boolean;
  n integer;
  dir integer := coalesce((p_event ->> 'direction')::integer, 1);
  s integer; i integer; moved integer; actor integer; chosen_seat integer;
  on_screen boolean; was_present boolean;
  actors jsonb; deadline timestamptz; since_at timestamptz; seen_at timestamptz;
  next_at timestamptz; candidate timestamptz; chosen text;
  used bigint; left_ms bigint; missed integer; limit_ms integer;
begin
  grp := c ? 'dropped';
  n := jsonb_array_length(c -> 'present');
  if c ->> 'end' is not null then
    return jsonb_build_object('clock', c, 'expired', expired) || case when grp then jsonb_build_object('drops', drops) else '{}'::jsonb end;
  end if;
  if kind = 'presence' then
    s := (p_event ->> 'seat')::integer;
    on_screen := (p_event ->> 'present')::boolean;
    if s is null or s < 0 or s >= n or on_screen is null then raise exception 'invalid presence'; end if;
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
    if moved is not null and not (c ->> 'turnMissed')::boolean
       and not coalesce((c -> 'bots' ->> moved)::boolean, false) and not coalesce((c -> 'dropped' ->> moved)::boolean, false) then
      deadline := (c ->> 'deadline')::timestamptz;
      missed := case when deadline is not null and p_now <= deadline + interval '1500 milliseconds'
                     then 0 else (c -> 'misses' ->> moved)::integer + 1 end;
      c := jsonb_set(c, array['misses', moved::text], to_jsonb(missed));
      if missed >= 3 then
        if grp then
          c := public.clock_drop(c, moved, 'timeout', dir, p_now, false);
          if (c -> 'dropped' ->> moved)::boolean then drops := drops || jsonb_build_array(moved); end if;
          if c ->> 'end' is not null then
            return jsonb_build_object('clock', c, 'expired', expired, 'drops', drops);
          end if;
        else
          c := c || jsonb_build_object('end', jsonb_build_object('reason', 'timeout', 'winner', 1 - moved), 'deadline', null);
          return jsonb_build_object('clock', c, 'expired', expired);
        end if;
      end if;
    end if;
    actors := p_event -> 'actors';
    limit_ms := (p_event ->> 'limitMs')::integer;
    for s in 0..n - 1 loop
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
    for s in 0..n - 1 loop
      seen_at := greatest((c -> 'seen' ->> s)::timestamptz, (p_event -> 'seen' ->> s)::timestamptz);
      c := jsonb_set(c, array['seen', s::text], coalesce(to_jsonb(seen_at), 'null'::jsonb));
    end loop;
    loop
      next_at := null; chosen := null; chosen_seat := null;
      -- 동시 사건은 나감 → 몫 소진 → 마감 순서다. 실제로 먼저인 사건이 언제나 우선이다.
      for s in 0..n - 1 loop
        if (c -> 'present' ->> s)::boolean and not coalesce((c -> 'bots' ->> s)::boolean, false)
           and not coalesce((c -> 'dropped' ->> s)::boolean, false) then
          candidate := (c -> 'seen' ->> s)::timestamptz + interval '25 seconds';
          if candidate <= p_now and (next_at is null or candidate < next_at) then
            next_at := candidate; chosen := 'absence'; chosen_seat := s;
          end if;
        end if;
      end loop;
      for s in 0..n - 1 loop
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
        if grp then
          -- 다른 남은 사람이 접속해 있으면 몫을 다 쓴 사람만 빠진다. 아무도 없으면 무효다.
          if (c ->> 'started')::boolean and exists (
               select 1 from generate_series(0, n - 1) o
                where o <> chosen_seat and (c -> 'present' ->> o)::boolean
                  and not (c -> 'bots' ->> o)::boolean and not (c -> 'dropped' ->> o)::boolean) then
            c := public.clock_drop(c, chosen_seat, 'away', dir, next_at, true);
            drops := drops || jsonb_build_array(chosen_seat);
          else
            c := c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
          end if;
        elsif (c ->> 'started')::boolean and (c -> 'present' ->> (1 - chosen_seat))::boolean then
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
        if grp and (c -> 'bots' ->> actor)::boolean then
          -- 컴퓨터 차례는 운전 기기의 다음 쓰기를 기다린다. 대신 둘 사람이 아무도 접속해 있지 않으면 무효다.
          if exists (select 1 from generate_series(0, n - 1) o
                      where (c -> 'present' ->> o)::boolean and not (c -> 'bots' ->> o)::boolean
                        and not (c -> 'dropped' ->> o)::boolean) then
            c := c || jsonb_build_object('deadline',
              (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
          else
            c := c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
          end if;
        elsif coalesce((c -> 'bots' ->> actor)::boolean, false) then
          -- 컴퓨터 좌석 2좌석 판의 컴퓨터 차례: 놓침을 세지 않는다. 사람이 없으면 그때부터 사람의 자리 비움 몫이 흐른다.
          if not (c -> 'present' ->> (1 - actor))::boolean and c -> 'awaySince' ->> (1 - actor) is null then
            c := jsonb_set(c, array['awaySince', (1 - actor)::text], to_jsonb(next_at));
          end if;
          c := c || jsonb_build_object('deadline',
            (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
        else
          missed := (c -> 'misses' ->> actor)::integer + 1;
          c := jsonb_set(c, array['misses', actor::text], to_jsonb(missed));
          c := c || jsonb_build_object('turnMissed', true,
            'deadline', (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
          if missed >= 3 then
            if grp then
              c := public.clock_drop(c, actor, 'timeout', dir, next_at, true);
              if (c -> 'dropped' ->> actor)::boolean then drops := drops || jsonb_build_array(actor); end if;
            else
              c := c || jsonb_build_object('end', jsonb_build_object('reason', 'timeout', 'winner', 1 - actor), 'deadline', null);
            end if;
          end if;
        end if;
      end if;
      exit when c ->> 'end' is not null;
    end loop;
  else
    raise exception 'invalid clock event';
  end if;
  return jsonb_build_object('clock', c, 'expired', expired) || case when grp then jsonb_build_object('drops', drops) else '{}'::jsonb end;
end;
$$;

-- 컴퓨터 손님의 가위바위보: 판마다 서버가 먼저 내고, 컴퓨터가 이기면 "먼저"를 고른다.
-- 2좌석 판의 같은 길(rps_throw_as·rps_choose_as)로 넣어 판정·시계가 사람끼리 판과 같게 움직인다.
create or replace function public.pair_bot_rps(p_match uuid, p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches;
begin
  select * into m from public.matches where id = p_match for update;
  if m.id is null or m.guest_bot is null or m.status <> 'playing' or m.opening is null
     or m.opening ->> 'firstSeat' is not null then
    return m.opening;
  end if;
  if m.opening ->> 'winner' is null then
    if not (m.opening -> 'thrown' ->> 1)::boolean then
      return public.rps_throw_as(p_match, public.group_bot_hand((m.opening ->> 'round')::integer, 1), 1::smallint, p_now);
    end if;
  elsif (m.opening ->> 'winner')::integer = 1 then
    return public.rps_choose_as(p_match, true, 1::smallint, p_now);
  end if;
  return m.opening;
end;
$$;
revoke execute on function public.pair_bot_rps(uuid, timestamptz) from public, anon, authenticated;

-- P15 rps_throw_as를 옮겨 와 컴퓨터 손님 판이면 끝에서 컴퓨터의 다음 손이나 선택을 잇는다(사람끼리 갈래는 그대로).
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
  if m.guest_bot is not null then return public.pair_bot_rps(p_match, p_now); end if;
  return v_opening;
end;
$$;

-- 서버가 여는 2좌석 대진 판. p_guest와 p_guest_bot 가운데 하나만 있다. 판돈은 토너먼트에 묶이므로 stake는 null이다.
-- 사람끼리는 18a start_room 2인과 같은 시계로, 컴퓨터 상대는 bots 키만 더한 2좌석 시계로 시작한다.
create or replace function public.open_pair_match(p_game text, p_log jsonb, p_host uuid, p_guest uuid, p_guest_bot text,
                                                  p_room uuid, p_tournament uuid, p_bracket_game smallint)
returns public.matches language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_code text; v_clock jsonb;
begin
  if p_host is null or (p_guest is null) = (p_guest_bot is null) then raise exception 'invalid seat'; end if;
  -- 대진 판을 여는 동안은 토너먼트의 한 사람 한 경기 검사(결승을 기다리는 사람)를 건너뛴다.
  perform set_config('yacht.tournament', 'on', true);
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    begin
      insert into public.matches(code, host_uid, host_name, game, log, opening, stake, room_id, guest_bot, tournament_id, bracket_game)
      values (v_code, p_host, public.account_display_name(p_host), p_game, p_log, public.opening_initial(2), null,
              p_room, p_guest_bot, p_tournament, p_bracket_game)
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
  perform set_config('yacht.clock', 'off', true);
  if p_guest_bot is not null then perform public.pair_bot_rps(m.id, now()); end if;
  perform set_config('yacht.tournament', 'off', true);
  select * into m from public.matches where id = m.id;
  return m;
end;
$$;
revoke execute on function public.open_pair_match(text, jsonb, uuid, uuid, text, uuid, uuid, smallint) from public, anon, authenticated;
