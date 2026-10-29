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
-- 대진 판은 첫 수 전에 앱이 끝내지 못한다. 가위바위보 전에 비김을 거듭 쓰면 재대국이 끝없이 열리고 이겼다고 쓸 수도 있다.
-- 시간 초과·나감·무효 같은 서버 판정은 security definer 함수의 시계 쓰기라 이 검사에 걸리지 않는다.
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
  if current_user = 'authenticated' and tg_op = 'UPDATE' and old.tournament_id is not null and old.status = 'playing'
     and new.status is distinct from old.status and not coalesce((old.clock ->> 'started')::boolean, false) then
    raise exception 'match not started';
  end if;
  return new;
end;
$$;
drop trigger if exists matches_guard_tournament on public.matches;
create trigger matches_guard_tournament before insert or update on public.matches
  for each row execute function public.matches_guard_tournament();

-- 컴퓨터 차례의 마감이 지나도 컴퓨터는 놓침을 세지 않는다. 컴퓨터 수를 올릴 기기가 사람 하나뿐이므로
-- 사람이 접속해 있으면 마감만 늘리고, 없으면 사람의 자리 비움 몫을 흘려 다 쓰면 컴퓨터가 이긴다(첫 수 전이면 무효).
-- 18b 20261103의 N좌석 갈래(컴퓨터 차례에 남은 사람이 아무도 없으면 남은 사람마다 자리 비움 몫을 쓰고, 누구든 돌아오면
-- 모두의 몫이 멈추며, 모두의 몫이 다해야 무효)는 이 재정의가 지우지 않도록 그대로 옮겨 둔다.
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
        -- 컴퓨터 차례에 모두 자리를 비워 함께 쓰던 몫은 누구든 돌아오면 모두 멈춘다. 돌아온 기기가 컴퓨터를 둔다.
        if grp and c ->> 'phase' = 'play' and coalesce((c -> 'bots' ->> (c -> 'actors' ->> 0)::integer)::boolean, false) then
          for i in 0..n - 1 loop
            since_at := (c -> 'awaySince' ->> i)::timestamptz;
            if since_at is not null then
              used := (c -> 'awayUsedMs' ->> i)::bigint + greatest(0, floor(extract(epoch from (p_now - since_at)) * 1000)::bigint);
              c := jsonb_set(c, array['awayUsedMs', i::text], to_jsonb(used));
              c := jsonb_set(c, array['awaySince', i::text], 'null');
            end if;
          end loop;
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
          actor := (c -> 'actors' ->> 0)::integer;
          if c ->> 'phase' = 'play' and coalesce((c -> 'bots' ->> actor)::boolean, false) then
            -- 컴퓨터 차례에 함께 쓰던 몫이 다한 사람은 몫을 접는다. 접속해 있거나 몫이 남은 사람이 없으면 무효다.
            since_at := (c -> 'awaySince' ->> chosen_seat)::timestamptz;
            used := (c -> 'awayUsedMs' ->> chosen_seat)::bigint
              + greatest(0, floor(extract(epoch from (next_at - since_at)) * 1000)::bigint);
            c := jsonb_set(c, array['awayUsedMs', chosen_seat::text], to_jsonb(used));
            c := jsonb_set(c, array['awaySince', chosen_seat::text], 'null');
            if not exists (select 1 from generate_series(0, n - 1) o
                            where not (c -> 'bots' ->> o)::boolean and not (c -> 'dropped' ->> o)::boolean
                              and ((c -> 'present' ->> o)::boolean or c -> 'awaySince' ->> o is not null)) then
              c := c || jsonb_build_object('end', jsonb_build_object('reason', 'void', 'winner', null), 'deadline', null);
            end if;
          -- 다른 남은 사람이 접속해 있으면 몫을 다 쓴 사람만 빠진다. 아무도 없으면 무효다.
          elsif (c ->> 'started')::boolean and exists (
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
          -- 컴퓨터 차례는 운전 기기의 다음 쓰기를 기다리며 마감만 늘린다. 대신 둘 사람이 아무도 접속해 있지 않으면
          -- 이때부터 남은 사람마다 P15의 자리 비움 몫을 쓰고, 모두의 몫이 다하면 무효다(위 몫 소진).
          if not exists (select 1 from generate_series(0, n - 1) o
                          where (c -> 'present' ->> o)::boolean and not (c -> 'bots' ->> o)::boolean
                            and not (c -> 'dropped' ->> o)::boolean) then
            for i in 0..n - 1 loop
              if not (c -> 'bots' ->> i)::boolean and not (c -> 'dropped' ->> i)::boolean and c -> 'awaySince' ->> i is null then
                c := jsonb_set(c, array['awaySince', i::text], to_jsonb(next_at));
              end if;
            end loop;
          end if;
          c := c || jsonb_build_object('deadline',
            (c ->> 'deadline')::timestamptz + interval '1 millisecond' * (c ->> 'limitMs')::integer);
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
  if p_guest_bot is not null then perform public.pair_bot_rps(m.id, now()); end if;
  perform set_config('yacht.clock', coalesce(v_prev_clock, ''), true);
  perform set_config('yacht.opening', coalesce(v_prev_opening, ''), true);
  perform set_config('yacht.tournament', coalesce(v_prev_tournament, ''), true);
  select * into m from public.matches where id = m.id;
  return m;
end;
$$;
revoke execute on function public.open_pair_match(text, jsonb, uuid, uuid, text, uuid, uuid, smallint) from public, anon, authenticated;

-- ── 토너먼트 표 ──────────────────────────────────────────────────────────────────
-- entrants: 방 좌석 순서 네 칸 [{seat, uid, name, avatarStyle, bot}]. bracket: 칸 순서의 방 좌석 넷(준결승 A = 칸 0·1, B = 칸 2·3).
-- games: 세 칸 [{players:[좌석 0의 참가자, 좌석 1의 참가자], match, winner, how}](2가 결승, 정해지기 전 players는 [null,null]).
-- how: played(판대로) | random(컴퓨터끼리) | present(자리에 있던 쪽) | bothOut(둘 다 떨어짐) | walkover(부전승) | null.
create table public.tournaments (
  id uuid primary key default gen_random_uuid(),
  room_id uuid,
  game text not null check (game in ('omok', 'alkkagi', 'archery')),
  stake integer check (stake is null or stake in (10000, 50000, 100000, 500000)),
  log jsonb not null,
  entrants jsonb not null,
  bracket smallint[] not null,
  games jsonb not null,
  stage text not null default 'semifinals' check (stage in ('semifinals', 'final', 'finished', 'void')),
  champion smallint,
  money text not null check (money in ('none', 'held', 'pending', 'settled', 'refunded', 'disputed')),
  money_due timestamptz,
  forfeit bigint not null default 0,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);
create index tournaments_active on public.tournaments(stage) where stage in ('semifinals', 'final');
alter table public.tournaments enable row level security;
revoke all on public.tournaments from public, anon, authenticated;

-- 사람 참가자인가. 계정을 지운 참가자는 대리 계정으로 바뀌어 더는 참가자가 아니다.
create or replace function public.is_tournament_entrant(p_tournament uuid, p_uid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_uid is not null and exists (
    select 1 from public.tournaments t, jsonb_array_elements(t.entrants) e
     where t.id = p_tournament and e ->> 'bot' is null and (e ->> 'uid')::uuid = p_uid);
$$;
revoke execute on function public.is_tournament_entrant(uuid, uuid) from public, anon;
grant execute on function public.is_tournament_entrant(uuid, uuid) to authenticated;

-- 쓰기는 함수만 한다. 읽기는 사람 참가자만이다(전적 뷰가 이 읽기를 쓴다).
grant select on public.tournaments to authenticated;
create policy tournaments_read_entrant on public.tournaments for select to authenticated
  using (public.is_tournament_entrant(id, (select auth.uid())));

-- 토너먼트 판돈은 대진 판 하나가 아니라 토너먼트에 묶인다(stake_holds는 판 하나에 매여 세 판을 담지 못한다).
create table public.tournament_holds (
  tournament_id uuid references public.tournaments(id) on delete cascade,
  seat smallint check (seat between 0 and 3),
  uid uuid not null references public.wallets(uid) on delete cascade,
  amount bigint not null,
  primary key (tournament_id, seat)
);
alter table public.tournament_holds enable row level security;
revoke all on public.tournament_holds from public, anon, authenticated;

create or replace function public.tournament_hold_take(p_tournament uuid, p_seat smallint, p_uid uuid, p_amount bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare w public.wallets;
begin
  select * into w from public.wallets where uid = p_uid for update;
  if w.uid is null then raise exception 'account required'; end if;
  if w.balance < p_amount then raise exception 'insufficient funds'; end if;
  update public.wallets set balance = balance - p_amount, held = held + p_amount where uid = p_uid;
  insert into public.tournament_holds(tournament_id, seat, uid, amount) values (p_tournament, p_seat, p_uid, p_amount);
end;
$$;
revoke execute on function public.tournament_hold_take(uuid, smallint, uuid, bigint) from public, anon, authenticated;

create or replace function public.tournament_hold_release(p_tournament uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare h public.tournament_holds;
begin
  for h in delete from public.tournament_holds where tournament_id = p_tournament returning * loop
    update public.wallets set balance = balance + h.amount, held = held - h.amount where uid = h.uid;
  end loop;
end;
$$;
revoke execute on function public.tournament_hold_release(uuid) from public, anon, authenticated;

-- 대진 뽑기와 동전. 시험은 설정(yacht.tournament_draw = '2,3,0,1', yacht.tournament_coin = '1')으로 고정한다.
create or replace function public.tournament_draw()
returns smallint[] language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.tournament_draw', true);
begin
  if v is not null and v <> '' then return string_to_array(v, ',')::smallint[]; end if;
  return (select array_agg(s::smallint order by random()) from generate_series(0, 3) s);
end;
$$;
revoke execute on function public.tournament_draw() from public, anon, authenticated;

create or replace function public.tournament_coin()
returns integer language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.tournament_coin', true);
begin
  if v is not null and v <> '' then return v::integer; end if;
  return floor(random() * 2)::integer;
end;
$$;
revoke execute on function public.tournament_coin() from public, anon, authenticated;

-- 대진 판의 좌석 순서: 컴퓨터가 끼면 사람이 좌석 0이고, 사람끼리는 대진 칸 순서 그대로다.
create or replace function public.tournament_pair(t public.tournaments, p_a smallint, p_b smallint)
returns jsonb language sql immutable set search_path = '' as $$
  select case when t.entrants -> p_a::integer ->> 'bot' is not null and t.entrants -> p_b::integer ->> 'bot' is null
              then jsonb_build_array(p_b, p_a) else jsonb_build_array(p_a, p_b) end;
$$;
revoke execute on function public.tournament_pair(public.tournaments, smallint, smallint) from public, anon, authenticated;

-- 대진 판 하나를 연다. players는 방 좌석 둘이고 좌석 0이 사람이다.
create or replace function public.tournament_open_game(t public.tournaments, p_game integer, p_players jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare a jsonb := t.entrants -> (p_players ->> 0)::integer; b jsonb := t.entrants -> (p_players ->> 1)::integer;
begin
  return (public.open_pair_match(t.game, t.log, (a ->> 'uid')::uuid, (b ->> 'uid')::uuid, b ->> 'bot',
                                 t.room_id, t.id, p_game::smallint)).id;
end;
$$;
revoke execute on function public.tournament_open_game(public.tournaments, integer, jsonb) from public, anon, authenticated;

-- 대진 진행(작업 3이 넓힌다): 정해지지 않은 준결승마다 컴퓨터끼리면 동전으로 정하고, 아니면 판을 연다.
create or replace function public.tournament_advance(p_tournament uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare t public.tournaments; g jsonb; i integer; p jsonb;
begin
  select * into t from public.tournaments where id = p_tournament for update;
  if t.id is null or t.stage not in ('semifinals', 'final') then return; end if;
  for i in 0..1 loop
    g := t.games -> i; p := g -> 'players';
    continue when g ->> 'winner' is not null or g ->> 'how' is not null or g ->> 'match' is not null;
    if t.entrants -> (p ->> 0)::integer ->> 'bot' is not null and t.entrants -> (p ->> 1)::integer ->> 'bot' is not null then
      g := g || jsonb_build_object('winner', p -> public.tournament_coin(), 'how', 'random');
    else
      g := g || jsonb_build_object('match', public.tournament_open_game(t, i, p));
    end if;
    t.games := jsonb_set(t.games, array[i::text], g);
  end loop;
  update public.tournaments set games = t.games where id = p_tournament;
end;
$$;
revoke execute on function public.tournament_advance(uuid) from public, anon, authenticated;

-- 사람 참가자가 읽는 토너먼트 상태. money의 amount·balanceAfter는 정산 뒤 부른 사람의 줄이다(작업 4).
create or replace function public.tournament_state(p_tournament uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare t public.tournaments;
begin
  select * into t from public.tournaments where id = p_tournament;
  if t.id is null or not public.is_tournament_entrant(t.id, (select auth.uid())) then raise exception 'tournament not found'; end if;
  return jsonb_build_object(
    'id', t.id, 'roomId', t.room_id, 'game', t.game, 'stake', t.stake,
    'pot', coalesce(t.stake, 0) * (select count(*) from jsonb_array_elements(t.entrants) e where e ->> 'bot' is null),
    'stage', t.stage, 'bracket', to_jsonb(t.bracket), 'entrants', t.entrants, 'games', t.games, 'champion', t.champion,
    'money', jsonb_build_object('state', t.money, 'amount', null, 'balanceAfter', null));
end;
$$;
revoke execute on function public.tournament_state(uuid) from public, anon;
grant execute on function public.tournament_state(uuid) to authenticated;

-- ── 방과 토너먼트 ────────────────────────────────────────────────────────────────
alter table public.rooms add column current_tournament uuid references public.tournaments(id) on delete set null;
grant select (current_tournament) on public.rooms to authenticated;

-- 앉은 앱이 알린 그 방 게임의 규칙 버전. 대진 판은 방장 앱이 보낸 첫 로그로 열리므로, 토너먼트 시작은 사람 좌석의 버전이
-- 모두 첫 로그와 같아야 한다(다르면 다른 사람 앱이 판을 열지 못해 접속 소식이 없고, 방장만 자리에 있어 판돈을 가져간다).
-- 2인 방과 요트 방은 적기만 하고 보지 않는다(열지 못한 판은 무효로 돌려받는다). 알리지 않은 예전 앱의 좌석은 null이다.
alter table public.room_seats add column rules_version integer;

-- 앱이 알린 {게임: 규칙 버전} 가운데 그 키의 정수. 없거나 정수가 아니면 null이다.
create or replace function public.room_rules_version(p_versions jsonb, p_key text)
returns integer language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p_versions -> p_key) = 'number'
                   and (p_versions ->> p_key)::numeric = trunc((p_versions ->> p_key)::numeric)
                   and (p_versions ->> p_key)::numeric between -2147483648 and 2147483647
              then (p_versions ->> p_key)::integer end;
$$;
revoke execute on function public.room_rules_version(jsonb, text) from public, anon, authenticated;

-- 대진 판의 첫 로그: 수가 비었고 선공이 없으며 규칙 버전이 정수다. 맞으면 그 버전, 아니면 null이다.
create or replace function public.tournament_log_version(p_log jsonb)
returns integer language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p_log) = 'object' and p_log -> 'moves' = '[]'::jsonb
                   and coalesce(p_log -> 'opening', 'null'::jsonb) = 'null'::jsonb
              then public.room_rules_version(p_log, 'rulesVersion') end;
$$;
revoke execute on function public.tournament_log_version(jsonb) from public, anon, authenticated;

-- 활쏘기·오목·알까기는 인원 2 또는 4(4는 곧 토너먼트), 요트는 2–4, 컵퐁은 2다.
-- p_rules_versions는 앱의 게임별 규칙 버전({"archery":2,…})이다. 방장 좌석에 그 방 게임의 것을 적는다.
drop function if exists public.create_room(text, text, integer, smallint, text);
create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or p_stake not in (10000, 50000, 100000, 500000) then raise exception 'invalid stake'; end if;
  if p_capacity is null or not (p_capacity = 2 or (p_game = 'yacht' and p_capacity between 3 and 4)
                                or (p_game in ('omok', 'alkkagi', 'archery') and p_capacity = 4)) then
    raise exception 'invalid capacity';
  end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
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
    'currentTournament', r.current_tournament,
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

create or replace function public.room_reopen(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.rooms set status = 'waiting', current_match = null, current_tournament = null where id = p_room;
  update public.room_seats set ready = false, seen_at = now() where room_id = p_room and uid is not null;
end;
$$;

-- 토너먼트 중인 방은 준결승에서 진 사람이 대기실을 떠나 있어도 끝날 때까지 좌석을 그대로 둔다.
create or replace function public.rooms_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare v record;
begin
  for v in select s.room_id, s.uid from public.room_seats s join public.rooms r on r.id = s.room_id
            where r.current_match is null and r.current_tournament is null
              and s.uid is not null and s.seen_at < now() - interval '60 seconds' loop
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

create or replace function public.room_leave_others(p_uid uuid, p_keep uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_room uuid;
begin
  for v_room in select s.room_id from public.room_seats s join public.rooms r on r.id = s.room_id
                 where s.uid = p_uid and s.room_id is distinct from p_keep
                   and r.current_match is null and r.current_tournament is null loop
    perform public.room_remove_seat(v_room, p_uid);
  end loop;
end;
$$;

create or replace function public.finish_room_bot(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_seat(p_room); r public.rooms;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.status = 'playing' and r.current_match is null and r.current_tournament is null then perform public.room_reopen(p_room); end if;
end;
$$;

-- 예전 앱(토너먼트를 모르는 빌드)은 토너먼트 방(인원 4의 활쏘기·오목·알까기)에 앉지 못하고 업데이트 안내를 받는다.
-- 앉는 앱은 게임별 규칙 버전(p_rules_versions)을 알리고, 좌석에 그 방 게임의 것을 적는다.
drop function if exists public.join_room(uuid, text);
drop function if exists public.join_room(uuid, text, boolean);
drop function if exists public.respond_invite(uuid, boolean);
drop function if exists public.respond_invite(uuid, boolean, boolean);
drop function if exists public.room_take_seat(uuid, uuid, text, boolean);
drop function if exists public.room_take_seat(uuid, uuid, text, boolean, boolean);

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

create or replace function public.join_room(p_room uuid, p_password text default null, p_tournaments boolean default false,
                                            p_rules_versions jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  return public.room_take_seat(p_room, public.require_room_player(), p_password, true, p_tournaments, p_rules_versions);
end;
$$;
revoke execute on function public.join_room(uuid, text, boolean, jsonb) from public, anon;
grant execute on function public.join_room(uuid, text, boolean, jsonb) to authenticated;

create or replace function public.respond_invite(p_invite uuid, p_accept boolean, p_tournaments boolean default false,
                                                 p_rules_versions jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); i public.room_invites; v_state jsonb;
begin
  select * into i from public.room_invites where id = p_invite and to_uid = v_uid;
  if i.id is null then raise exception 'room not found'; end if;
  if not p_accept then
    delete from public.room_invites where id = p_invite;
    return null;
  end if;
  v_state := public.room_take_seat(i.room_id, v_uid, null, false, p_tournaments, p_rules_versions);
  delete from public.room_invites where id = p_invite;
  return v_state;
end;
$$;
revoke execute on function public.respond_invite(uuid, boolean, boolean, jsonb) from public, anon;
grant execute on function public.respond_invite(uuid, boolean, boolean, jsonb) to authenticated;

-- 4인 활쏘기·오목·알까기 방을 시작하면 서버가 대진을 뽑아 두 준결승을 연다.
-- 사람이 둘 이상이면 사람마다 방 판돈을 토너먼트에 묶고(하나라도 모자라면 아무것도 묶이지 않는다), 하나면 돈 없이 연다.
-- 세 대진 판은 방장 앱이 보낸 첫 로그로 열리므로 그 모양(빈 수·선공 없음·정수 규칙 버전)을 보고, 방장 아닌 사람 좌석이
-- 알린 버전이 모두 그 버전과 같아야 한다. 판 행에는 서버가 읽는 두 키만 남긴 로그를 담는다.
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
          jsonb_build_object('rulesVersion', v_version, 'moves', '[]'::jsonb), v_entrants, v_bracket, '[]'::jsonb,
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
revoke execute on function public.tournament_start(public.rooms, jsonb) from public, anon, authenticated;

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

-- ── 읽기 권한 ───────────────────────────────────────────────────────────────────
-- 사람 참가자는 모든 대진 판을 읽고 그 판의 브로드캐스트를 받는다. 수정과 보내기는 그 판의 두 사람만이다
-- (관전자가 match:<id>에 쓰면 수의 빠른 길을 위조할 수 있어 반응은 tournament:<id>로 보낸다).
drop policy if exists matches_select_members on public.matches;
create policy matches_select_members on public.matches for select to authenticated
  using ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid or (select auth.uid()) = any(seat_uids)
         or (tournament_id is not null and public.is_tournament_entrant(tournament_id, (select auth.uid()))));

drop policy if exists "participants receive match broadcasts" on realtime.messages;
create policy "participants receive match broadcasts" on realtime.messages
  for select to authenticated
  using (
    realtime.messages.extension in ('broadcast', 'presence')
    and exists (
      select 1 from public.matches m
      where 'match:' || m.id::text = (select realtime.topic())
        and ((select auth.uid()) in (m.host_uid, m.guest_uid) or (select auth.uid()) = any(m.seat_uids)
             or (m.tournament_id is not null and public.is_tournament_entrant(m.tournament_id, (select auth.uid()))))));

drop policy if exists "tournament entrants receive cheers" on realtime.messages;
create policy "tournament entrants receive cheers" on realtime.messages
  for select to authenticated
  using (
    realtime.messages.extension = 'broadcast'
    and exists (
      select 1 from public.tournaments t
      where 'tournament:' || t.id::text = (select realtime.topic())
        and public.is_tournament_entrant(t.id, (select auth.uid()))));
drop policy if exists "tournament entrants send cheers" on realtime.messages;
create policy "tournament entrants send cheers" on realtime.messages
  for insert to authenticated
  with check (
    realtime.messages.extension = 'broadcast'
    and exists (
      select 1 from public.tournaments t
      where 'tournament:' || t.id::text = (select realtime.topic())
        and public.is_tournament_entrant(t.id, (select auth.uid()))));

-- ── 대진 진행 ───────────────────────────────────────────────────────────────────
-- 돈 판정(작업 4가 넓힌다): 무효 토너먼트는 묶음을 모두 돌려준다.
create or replace function public.tournament_money_evaluate(p_tournament uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare t public.tournaments;
begin
  select * into t from public.tournaments where id = p_tournament for update;
  if t.money not in ('held', 'pending') then return t.money; end if;
  if t.stage = 'void' then
    perform public.tournament_hold_release(p_tournament);
    update public.tournaments set money = 'refunded' where id = p_tournament;
    return 'refunded';
  end if;
  return t.money;
end;
$$;
revoke execute on function public.tournament_money_evaluate(uuid) from public, anon, authenticated;

-- 토너먼트 행을 잠그고 바뀐 것이 없을 때까지 대진을 진행한 뒤 행을 한 번만 쓴다(여러 번 불러도 같다).
-- 정해지지 않은 판: 컴퓨터끼리면 동전, 판이 없으면 열고(한쪽이 계정을 지웠으면 다른 쪽이 올라간다),
-- 판이 끝났으면 승자, 비겼으면 같은 두 사람의 새 판, 무효면 자리에 있던 쪽(없으면 둘 다 떨어진다).
create or replace function public.tournament_advance(p_tournament uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments; v_stage text; v_games jsonb; v_champion smallint;
  g jsonb; p jsonb; a jsonb; b jsonb; m public.matches; i integer; changed boolean;
  wa jsonb; wb jsonb; here jsonb;
begin
  select * into t from public.tournaments where id = p_tournament for update;
  if t.id is null or t.stage not in ('semifinals', 'final') then return; end if;
  v_stage := t.stage; v_games := t.games; v_champion := t.champion;
  loop
    changed := false;
    for i in 0..2 loop
      g := t.games -> i; p := g -> 'players';
      continue when g ->> 'winner' is not null or g ->> 'how' is not null or p ->> 0 is null;
      a := t.entrants -> (p ->> 0)::integer; b := t.entrants -> (p ->> 1)::integer;
      if a ->> 'bot' is not null and b ->> 'bot' is not null then
        g := g || jsonb_build_object('winner', p -> public.tournament_coin(), 'how', 'random');
      elsif g ->> 'match' is null then
        if coalesce((a ->> 'left')::boolean, false) and coalesce((b ->> 'left')::boolean, false) then
          g := g || jsonb_build_object('winner', null, 'how', 'bothOut');
        elsif coalesce((a ->> 'left')::boolean, false) then
          g := g || jsonb_build_object('winner', p -> 1, 'how', 'present');
        elsif coalesce((b ->> 'left')::boolean, false) then
          g := g || jsonb_build_object('winner', p -> 0, 'how', 'present');
        else
          g := g || jsonb_build_object('match', public.tournament_open_game(t, i, p));
        end if;
      else
        select * into m from public.matches where id = (g ->> 'match')::uuid;
        if m.status = 'finished' and m.winner_seat is not null then
          g := g || jsonb_build_object('winner', p -> m.winner_seat::integer, 'how', 'played');
        elsif m.status = 'finished' then
          -- 비기면 같은 두 사람이 가위바위보부터 새 판으로 다시 둔다.
          g := g || jsonb_build_object('match', public.tournament_open_game(t, i, p));
        elsif m.status = 'abandoned' then
          here := coalesce(m.clock -> 'present', '[false,false]'::jsonb);
          if (here ->> 0)::boolean and not (here ->> 1)::boolean then
            g := g || jsonb_build_object('winner', p -> 0, 'how', 'present');
          elsif (here ->> 1)::boolean and not (here ->> 0)::boolean then
            g := g || jsonb_build_object('winner', p -> 1, 'how', 'present');
          elsif (here ->> 0)::boolean then
            -- 둘 다 자리에 있는데 깨진 판은 비긴 판처럼 다시 둔다.
            g := g || jsonb_build_object('match', public.tournament_open_game(t, i, p));
          else
            g := g || jsonb_build_object('winner', null, 'how', 'bothOut');
          end if;
        end if;
      end if;
      if g is distinct from t.games -> i then
        t.games := jsonb_set(t.games, array[i::text], g);
        changed := true;
      end if;
    end loop;
    if t.stage = 'semifinals' and (t.games -> 0 ->> 'how') is not null and (t.games -> 1 ->> 'how') is not null then
      wa := t.games -> 0 -> 'winner'; wb := t.games -> 1 -> 'winner';
      if wa <> 'null'::jsonb and wb <> 'null'::jsonb then
        t.games := jsonb_set(t.games, '{2,players}', public.tournament_pair(t, (wa #>> '{}')::smallint, (wb #>> '{}')::smallint));
        t.stage := 'final';
      elsif wa <> 'null'::jsonb or wb <> 'null'::jsonb then
        -- 한 준결승만 둘 다 떨어지면 다른 준결승 승자가 부전승으로 우승한다.
        t.games := jsonb_set(t.games, '{2}', jsonb_build_object(
          'players', jsonb_build_array(case when wa <> 'null'::jsonb then wa else wb end, null), 'match', null,
          'winner', case when wa <> 'null'::jsonb then wa else wb end, 'how', 'walkover'));
        t.stage := 'final';
      else
        t.stage := 'void';
      end if;
      changed := true;
    end if;
    if t.stage = 'final' and (t.games -> 2 ->> 'how') is not null then
      if t.games -> 2 ->> 'winner' is not null then
        t.champion := (t.games -> 2 ->> 'winner')::smallint;
        t.stage := 'finished';
      else
        t.stage := 'void';
      end if;
      changed := true;
    end if;
    exit when not changed or t.stage in ('finished', 'void');
  end loop;
  if t.games is not distinct from v_games and t.stage = v_stage and t.champion is not distinct from v_champion then return; end if;
  update public.tournaments
     set games = t.games, stage = t.stage, champion = t.champion,
         finished_at = case when t.stage in ('finished', 'void') then now() else finished_at end
   where id = p_tournament;
  if t.stage in ('finished', 'void') then
    if exists (select 1 from public.rooms r where r.id = t.room_id and r.current_tournament = t.id) then
      perform public.room_reopen(t.room_id);
    end if;
    perform public.tournament_money_evaluate(p_tournament);
  end if;
end;
$$;
revoke execute on function public.tournament_advance(uuid) from public, anon, authenticated;

-- 대진 판이 끝나면 대진을 잇는다. 진행이 실패해도 판 끝 쓰기는 막지 않는다(15초 쓸기가 다시 잇는다).
create or replace function public.tournaments_match_ended()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  begin
    perform public.tournament_advance(new.tournament_id);
  exception when others then
    raise warning 'tournament % advance failed: %', new.tournament_id, sqlerrm;
  end;
  return null;
end;
$$;
revoke execute on function public.tournaments_match_ended() from public, anon, authenticated;
drop trigger if exists tournaments_match_ended on public.matches;
create trigger tournaments_match_ended after update on public.matches
  for each row when (old.status is distinct from new.status and new.tournament_id is not null and new.status in ('finished', 'abandoned'))
  execute function public.tournaments_match_ended();

create or replace function public.tournament_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  for v_id in select id from public.tournaments where stage in ('semifinals', 'final') loop
    -- 한 토너먼트의 오류가 같은 쓸기에서 처리한 다른 토너먼트까지 되돌리지 않도록 따로 묶는다.
    begin
      perform public.tournament_advance(v_id);
    exception when others then
      raise warning 'tournament_sweep %: %', v_id, sqlerrm;
    end;
  end loop;
end;
$$;
revoke execute on function public.tournament_sweep() from public, anon, authenticated;
select cron.schedule('tournament-sweep', '15 seconds', $$select public.tournament_sweep()$$);

-- 진행 중 토너먼트에서 아직 둘 판이 남은 사람(정해지지 않은 판의 사람, 준결승을 이기고 결승을 기다리는 사람)인가.
create or replace function public.tournament_busy(p_uids uuid[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.tournaments t
     cross join lateral (
       select (g ->> 'winner')::integer as seat
         from jsonb_array_elements(t.games) with ordinality x(g, k)
        where t.stage = 'semifinals' and k <= 2 and g ->> 'winner' is not null
       union all
       select pl::integer
         from jsonb_array_elements(t.games) g, jsonb_array_elements_text(g -> 'players') pl
        where g ->> 'winner' is null and g ->> 'how' is null and pl is not null
     ) s
     where t.stage in ('semifinals', 'final')
       and (t.entrants -> s.seat ->> 'uid')::uuid = any(p_uids));
$$;
revoke execute on function public.tournament_busy(uuid[]) from public, anon, authenticated;

-- 한 사람 한 경기: 결승을 기다리는 사람도 다른 판을 열지 못한다. 대진 판을 여는 동안(yacht.tournament)만 건너뛴다.
-- 18b 20261103과 같이 N좌석 판은 빠지지 않은 좌석만 센다(match_holds). 대진 판은 2좌석이라 방장과 손님을 그대로 센다.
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
                and (m.host_uid = any(p_uids) or m.guest_uid = any(p_uids) or m.seat_uids && p_uids)
                and public.match_holds(m, p_uids)) then
    -- 바쁜 쪽이 방을 연 사람뿐이면 들어오는 사람에게는 그 방이 없는 것과 같다.
    if p_self is not null and not exists (select 1 from public.matches m
              where m.status = 'playing' and m.clock is not null
                and (p_exclude is null or m.id <> p_exclude)
                and (m.host_uid = p_self or m.guest_uid = p_self or p_self = any(m.seat_uids))
                and public.match_holds(m, array[p_self])) then
      raise exception 'room not found';
    end if;
    raise exception 'match in progress';
  end if;
  if current_setting('yacht.tournament', true) is distinct from 'on' and public.tournament_busy(p_uids) then
    if p_self is not null and not public.tournament_busy(array[p_self]) then raise exception 'room not found'; end if;
    raise exception 'match in progress';
  end if;
end;
$$;

-- 대진 판에서 스스로 나가면 첫 수 전이어도 바로 진다. 상대가 아직 추첨 연출 중이라 접속 소식이 없어도 상대가 올라간다
-- (판돈은 토너먼트에 묶여 판 자체에는 돈이 없다). "둘 다 없으면 둘 다 떨어진다"는 서버가 판정한 몫 소진에만 남는다.
-- 일반 2좌석 판은 이어하기로 남는다.
create or replace function public.leave_match(p_match uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_uid uuid := (select auth.uid()); s smallint; c jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  s := public.seat_in(m, v_uid);
  if s is null then raise exception 'not a participant'; end if;
  if m.seat_count = 2 and m.tournament_id is null then raise exception 'not a group match'; end if;
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match;
  if m.seat_count = 2 then
    if m.status = 'playing' and m.clock is not null and m.clock ->> 'end' is null then
      c := jsonb_set(m.clock, array['present', s::text], 'false'::jsonb);
      c := c || jsonb_build_object('deadline', null, 'end', jsonb_build_object('reason', 'away', 'winner', 1 - s));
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

-- ── 토너먼트 판돈과 결과 확인 ─────────────────────────────────────────────────────
-- 단계 순위: 우승 1, 결승의 다른 쪽 2, 나머지(준결승 탈락·둘 다 없어 떨어진 사람) 3.
create or replace function public.tournament_ranks(t public.tournaments)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_agg(jsonb_build_object('seat', s, 'rank',
           case when s = t.champion then 1
                when t.games -> 2 -> 'players' @> jsonb_build_array(s) then 2
                else 3 end) order by s)
    from generate_series(0, 3) s;
$$;
revoke execute on function public.tournament_ranks(public.tournaments) from public, anon, authenticated;

-- 사람만 센 1등들이 묶음 합과 계정을 지운 사람이 남긴 forfeit을 똑같이 나누고, 남는 원은 방 좌석 순서대로 준다.
-- 사람이 모두 같은 순위이거나 1등의 묶음이 없으면 모두 돌려준다(18b settle_ranked와 같은 조건). 합은 언제나 0이다.
create or replace function public.tournament_settle(p_tournament uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments; v_ranks jsonb; v_best integer; v_winners integer[]; v_pot bigint; v_k integer;
  v_share bigint; v_rest bigint; h public.tournament_holds; i integer := 0; v_got bigint; v_balance bigint;
begin
  select * into t from public.tournaments where id = p_tournament for update;
  v_ranks := public.tournament_ranks(t);
  with humans as (
    select (r ->> 'seat')::integer seat, (r ->> 'rank')::integer rnk from jsonb_array_elements(v_ranks) r
     where t.entrants -> (r ->> 'seat')::integer ->> 'bot' is null)
  select min(rnk) into v_best from humans;
  with humans as (
    select (r ->> 'seat')::integer seat, (r ->> 'rank')::integer rnk from jsonb_array_elements(v_ranks) r
     where t.entrants -> (r ->> 'seat')::integer ->> 'bot' is null)
  select array_agg(seat order by seat) into v_winners from humans where rnk = v_best;
  if v_winners is null
     or (select count(*) from public.tournament_holds where tournament_id = p_tournament and seat = any(v_winners)) <> array_length(v_winners, 1)
     or not exists (select 1 from jsonb_array_elements(v_ranks) r
                     where t.entrants -> (r ->> 'seat')::integer ->> 'bot' is null and (r ->> 'rank')::integer <> v_best) then
    perform public.tournament_hold_release(p_tournament);
    update public.tournaments set money = 'refunded', money_due = null where id = p_tournament;
    return 'refunded';
  end if;
  select coalesce(sum(amount), 0) + t.forfeit into v_pot from public.tournament_holds where tournament_id = p_tournament;
  v_k := array_length(v_winners, 1);
  v_share := v_pot / v_k;
  v_rest := v_pot % v_k;
  for h in select * from public.tournament_holds where tournament_id = p_tournament order by seat loop
    if h.seat = any(v_winners) then
      i := i + 1;
      v_got := v_share + case when i <= v_rest then 1 else 0 end;
      update public.wallets set held = held - h.amount, balance = balance + h.amount where uid = h.uid;
      perform public.wallet_credit(h.uid, v_got - h.amount, 'win', t.game, p_tournament, '4인 토너먼트');
    else
      update public.wallets set held = held - h.amount where uid = h.uid returning balance + held into v_balance;
      insert into public.wallet_entries(uid, amount, balance_after, kind, game, match_id, opponent)
      values (h.uid, -h.amount, v_balance, 'loss', t.game, p_tournament, '4인 토너먼트');
    end if;
  end loop;
  delete from public.tournament_holds where tournament_id = p_tournament;
  update public.tournaments set money = 'settled', money_due = null where id = p_tournament;
  return 'settled';
end;
$$;
revoke execute on function public.tournament_settle(uuid) from public, anon, authenticated;

-- 서버가 끝낸 대진 판(timeout·away·void)은 그대로 믿는다. 앱이 끝낸 판(finished·end_reason null)은 그 판의 사람 좌석
-- 보고가 모두 판과 같아야 정산하고, 하나라도 다르면 묶음을 모두 돌려주고 관리자에게 알린다(대진은 이어진다).
-- 끝났는데 보고가 모자라면 10분을 기다린다(tournament_money_force).
create or replace function public.tournament_money_evaluate(p_tournament uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare t public.tournaments; v_bad uuid;
begin
  select * into t from public.tournaments where id = p_tournament for update;
  if t.id is null or t.money not in ('held', 'pending') then return t.money; end if;
  select m.id into v_bad
    from public.matches m join public.match_reports r on r.match_id = m.id
   where m.tournament_id = p_tournament and m.status = 'finished' and m.end_reason is null
     and (not r.finished or r.winner is distinct from m.winner_seat)
   order by m.created_at limit 1;
  if v_bad is not null then
    perform public.tournament_hold_release(p_tournament);
    update public.tournaments set money = 'disputed', money_due = null where id = p_tournament;
    insert into public.wallet_disputes(match_id) values (v_bad);
    return 'disputed';
  end if;
  if t.stage = 'void' then
    perform public.tournament_hold_release(p_tournament);
    update public.tournaments set money = 'refunded', money_due = null where id = p_tournament;
    return 'refunded';
  end if;
  if t.stage <> 'finished' then return t.money; end if;
  if not exists (
       select 1 from public.matches m, generate_series(0, case when m.guest_bot is null then 1 else 0 end) s
        where m.tournament_id = p_tournament and m.status = 'finished' and m.end_reason is null
          and not exists (select 1 from public.match_reports r where r.match_id = m.id and r.seat = s)) then
    return public.tournament_settle(p_tournament);
  end if;
  update public.tournaments set money = 'pending', money_due = coalesce(money_due, now() + interval '10 minutes')
   where id = p_tournament;
  return 'pending';
end;
$$;
revoke execute on function public.tournament_money_evaluate(uuid) from public, anon, authenticated;

-- 다툼이 없으면 보고가 모자라도 대진대로 정산한다.
create or replace function public.tournament_money_force(p_tournament uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if public.tournament_money_evaluate(p_tournament) = 'pending' then
    perform public.tournament_settle(p_tournament);
  end if;
end;
$$;
revoke execute on function public.tournament_money_force(uuid) from public, anon, authenticated;

create or replace function public.tournament_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  for v_id in select id from public.tournaments where stage in ('semifinals', 'final') loop
    -- 한 토너먼트의 오류가 같은 쓸기에서 처리한 다른 토너먼트까지 되돌리지 않도록 따로 묶는다.
    begin
      perform public.tournament_advance(v_id);
    exception when others then
      raise warning 'tournament_sweep %: %', v_id, sqlerrm;
    end;
  end loop;
  for v_id in select id from public.tournaments where money = 'pending' and money_due < now() loop
    begin
      perform public.tournament_money_force(v_id);
    exception when others then
      raise warning 'tournament money %: %', v_id, sqlerrm;
    end;
  end loop;
end;
$$;

-- 토너먼트 대진 판(stake null)의 보고도 사람 좌석이면 저장하고 토너먼트 돈을 다시 판정한다.
create or replace function public.report_match_result(p_match uuid, p_finished boolean, p_winner smallint)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches; v_seat smallint;
begin
  select * into m from public.matches where id = p_match;
  v_seat := public.seat_in(m, v_uid);
  if v_uid is null or v_seat is null then raise exception 'not a player'; end if;
  if m.stake is null and m.tournament_id is null then return; end if;
  if m.seat_count > 2 and (m.seats -> v_seat::integer ->> 'dropped')::boolean then return; end if;
  insert into public.match_reports(match_id, seat, finished, winner) values (p_match, v_seat, p_finished, p_winner)
  on conflict (match_id, seat) do update set finished = excluded.finished, winner = excluded.winner, reported_at = now();
  if m.tournament_id is not null then
    perform public.tournament_money_evaluate(m.tournament_id);
  else
    perform public.settlement_evaluate(p_match);
  end if;
end;
$$;

-- 사람 참가자의 이 토너먼트 돈 줄(정산 전이면 null)을 싣는다.
create or replace function public.tournament_state(p_tournament uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare t public.tournaments; v_uid uuid := (select auth.uid()); e public.wallet_entries;
begin
  select * into t from public.tournaments where id = p_tournament;
  if t.id is null or not public.is_tournament_entrant(t.id, v_uid) then raise exception 'tournament not found'; end if;
  select * into e from public.wallet_entries
   where match_id = t.id and uid = v_uid and kind in ('win', 'loss') order by id desc limit 1;
  return jsonb_build_object(
    'id', t.id, 'roomId', t.room_id, 'game', t.game, 'stake', t.stake,
    'pot', coalesce(t.stake, 0) * (select count(*) from jsonb_array_elements(t.entrants) x where x ->> 'bot' is null),
    'stage', t.stage, 'bracket', to_jsonb(t.bracket), 'entrants', t.entrants, 'games', t.games, 'champion', t.champion,
    'money', jsonb_build_object('state', t.money, 'amount', e.amount, 'balanceAfter', e.balance_after));
end;
$$;

-- ── 계정 삭제 ───────────────────────────────────────────────────────────────────
-- 지갑이 지워지기 전에 보고를 기다리던 토너먼트를 대진대로 정산한다.
create or replace function public.tournament_force_for(p_uid uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  for v_id in select t.id from public.tournaments t
               where t.money = 'pending'
                 and exists (select 1 from public.tournament_holds h where h.tournament_id = t.id and h.uid = p_uid) loop
    perform public.tournament_money_force(v_id);
  end loop;
end;
$$;
revoke execute on function public.tournament_force_for(uuid) from public, anon, authenticated;

-- 계정을 지운 참가자: 묶음은 지갑이 지워지기 전에 토너먼트로 옮겨(forfeit) 1등에게 가게 하고,
-- 참가자 칸은 대리 계정 "탈퇴한 사용자"로 바꿔 left로 둔다(아직 열리지 않은 판은 상대가 올라간다).
create or replace function public.tournament_leave_deleted(p_tournament uuid, p_uid uuid, p_ghost uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare t public.tournaments; s integer; h public.tournament_holds;
begin
  select * into t from public.tournaments where id = p_tournament for update;
  select (e ->> 'seat')::integer into s from jsonb_array_elements(t.entrants) e where (e ->> 'uid')::uuid = p_uid;
  if s is null then return; end if;
  delete from public.tournament_holds where tournament_id = p_tournament and seat = s returning * into h;
  if h.tournament_id is not null then
    update public.wallets set held = held - h.amount where uid = h.uid;
  end if;
  update public.tournaments
     set forfeit = forfeit + coalesce(h.amount, 0),
         entrants = jsonb_set(entrants, array[s::text],
           entrants -> s || jsonb_build_object('uid', p_ghost, 'name', '탈퇴한 사용자', 'avatarStyle', null, 'left', true))
   where id = p_tournament;
  perform public.tournament_advance(p_tournament);
end;
$$;
revoke execute on function public.tournament_leave_deleted(uuid, uuid, uuid) from public, anon, authenticated;

-- 18b prepare_account_deletion을 옮겨 와 settlement_force_for 다음에 토너먼트 정산과 참가자 바꾸기를 더한다.
create or replace function public.prepare_account_deletion(p_uid uuid, p_ghost uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_match uuid;
begin
  if p_uid is null or p_ghost is null or p_uid = p_ghost then raise exception 'invalid deletion'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_uid::text, 0));
  -- 지갑이 지워지기 전에 보고를 기다리던 판돈 판을 판대로 정산해 상대가 판돈을 받는다.
  perform public.settlement_force_for(p_uid);
  -- 토너먼트도 보고를 기다리던 것을 먼저 정산하고, 묶음은 토너먼트로 옮겨 참가자 칸을 "탈퇴한 사용자"로 바꾼다.
  -- 그 사람의 진행 중 대진 판은 아래의 2좌석 갈래가 상대 승리로 끝내고, 그 끝 트리거가 대진을 잇는다.
  perform public.tournament_force_for(p_uid);
  for v_match in select t.id from public.tournaments t
                  where exists (select 1 from jsonb_array_elements(t.entrants) e where (e ->> 'uid')::uuid = p_uid) loop
    perform public.tournament_leave_deleted(v_match, p_uid, p_ghost);
  end loop;
  -- N좌석 판은 지우는 사람만 빠지고 이어진다.
  for v_match in select m.id from public.matches m
                  where m.status = 'playing' and m.clock is not null and m.seat_count > 2 and p_uid = any(m.seat_uids) loop
    perform public.group_leave_deleted(v_match, p_uid);
  end loop;
  perform set_config('yacht.transfer', 'on', true);
  perform set_config('yacht.clock', 'on', true);
  update public.matches m
     set status = 'finished',
         winner_seat = case when m.host_uid = p_uid then 1 else 0 end,
         end_reason = 'away',
         clock = m.clock || jsonb_build_object('end', jsonb_build_object('reason', 'away', 'winner', case when m.host_uid = p_uid then 1 else 0 end), 'deadline', null)
   where m.status = 'playing' and m.clock is not null and m.seat_count = 2 and p_uid in (m.host_uid, m.guest_uid);
  delete from public.matches where host_uid = p_uid and status = 'waiting';
  update public.matches set host_uid = p_ghost, host_name = '탈퇴한 사용자', host_player = null where host_uid = p_uid;
  update public.matches set guest_uid = p_ghost, guest_name = '탈퇴한 사용자', guest_player = null where guest_uid = p_uid;
  -- N좌석 판의 좌석도 대리 계정 "탈퇴한 사용자"로 바꿔 남은 사람들의 판과 전적에 남긴다.
  update public.matches m
     set seat_uids = array_replace(m.seat_uids, p_uid, p_ghost),
         seats = (select jsonb_agg(case when e ->> 'uid' = p_uid::text
                                        then e || jsonb_build_object('uid', p_ghost, 'name', '탈퇴한 사용자', 'avatarStyle', null)
                                        else e end order by (e ->> 'seat')::integer)
                    from jsonb_array_elements(m.seats) e)
   where p_uid = any(m.seat_uids);
  -- 예전 익명 uid로 둔 좌석에 남은 내 Game Center 식별자도 지운다. 남겨 두면 연결을 지운 뒤 누구나 그 식별자를 이어 그 판을 읽는다.
  update public.matches set host_player = null where host_player in (select player from public.profiles where uid = p_uid);
  update public.matches set guest_player = null where guest_player in (select player from public.profiles where uid = p_uid);
  perform set_config('yacht.clock', 'off', true);
  perform set_config('yacht.transfer', 'off', true);
  delete from public.profiles where uid = p_uid;
  delete from public.cuppong_designs where owner_uid = p_uid;
  delete from public.device_tokens where uid = p_uid;
  delete from public.blocks where blocker = p_uid or blocked = p_uid;
  delete from public.reports where reporter = p_uid or target = p_uid;
  delete from public.account_photos where uid = p_uid;
end;
$$;
revoke execute on function public.prepare_account_deletion(uuid, uuid) from public, anon, authenticated;
grant execute on function public.prepare_account_deletion(uuid, uuid) to service_role;

-- ── 전적과 결승 알림 ─────────────────────────────────────────────────────────────
-- 토너먼트 하나를 한 판으로 센다: 사람만 센 순위가 1이면 승, 사람이 모두 같은 순위면 무승부, 나머지 패.
-- 대진 판을 따로 세면 우승자가 한 토너먼트로 2승이 된다. 무효 토너먼트는 세지 않는다.
create or replace function public.tournament_outcome(t public.tournaments, p_seat integer)
returns text language sql immutable set search_path = '' as $$
  with h as (select (r ->> 'seat')::integer as seat, (r ->> 'rank')::integer as rank
               from jsonb_array_elements(public.tournament_ranks(t)) r
              where t.entrants -> (r ->> 'seat')::integer ->> 'bot' is null)
  select case when (select count(*) from h where rank = (select min(rank) from h)) = (select count(*) from h) then 'draw'
              when (select rank from h where seat = p_seat) = (select min(rank) from h) then 'win'
              else 'loss' end;
$$;
revoke execute on function public.tournament_outcome(public.tournaments, integer) from public, anon;
-- 호출자 권한으로 도는 account_records 뷰가 부른다(tournament_ranks도 함께).
grant execute on function public.tournament_outcome(public.tournaments, integer) to authenticated;
grant execute on function public.tournament_ranks(public.tournaments) to authenticated;

-- 예전 앱(빌드 18)이 읽는 records는 대진 판을 세지 않는다.
create or replace view public.records with (security_invoker = true) as
with seats as (
  select game, coalesce(host_player, host_uid::text) as player, 0 as seat, winner_seat from public.matches
   where status = 'finished' and seat_count = 2 and tournament_id is null
  union all
  select game, coalesce(guest_player, guest_uid::text), 1, winner_seat from public.matches
   where status = 'finished' and seat_count = 2 and guest_uid is not null and tournament_id is null
)
select player, game,
       count(*) filter (where winner_seat = seat) as wins,
       count(*) filter (where winner_seat is not null and winner_seat <> seat) as losses,
       count(*) filter (where winner_seat is null) as draws
from seats group by player, game;
grant select on public.records to authenticated;

create or replace view public.account_records with (security_invoker = true) as
with seats as (
  select m.game, coalesce(p.uid, m.host_uid) as uid,
         case when m.winner_seat is null then 'draw' when m.winner_seat = 0 then 'win' else 'loss' end as outcome
    from public.matches m left join public.profiles p on p.player = m.host_player
   where m.status = 'finished' and m.seat_count = 2 and m.tournament_id is null
  union all
  select m.game, coalesce(p.uid, m.guest_uid),
         case when m.winner_seat is null then 'draw' when m.winner_seat = 1 then 'win' else 'loss' end
    from public.matches m left join public.profiles p on p.player = m.guest_player
   where m.status = 'finished' and m.seat_count = 2 and m.guest_uid is not null and m.tournament_id is null
  union all
  select m.game, m.seat_uids[s + 1], public.group_outcome(m.seats, s)
    from public.matches m, generate_series(0, m.seat_count - 1) s
   where m.status = 'finished' and m.seat_count > 2 and m.seat_uids[s + 1] is not null
  union all
  select t.game, (e ->> 'uid')::uuid, public.tournament_outcome(t, (e ->> 'seat')::integer)
    from public.tournaments t, jsonb_array_elements(t.entrants) e
   where t.stage = 'finished' and e ->> 'bot' is null
)
select uid, game,
       count(*) filter (where outcome = 'win') as wins,
       count(*) filter (where outcome = 'loss') as losses,
       count(*) filter (where outcome = 'draw') as draws
from seats group by uid, game;
revoke all on public.account_records from anon;
grant select on public.account_records to authenticated;

create or replace function public.account_game_record(p_uid uuid, p_game text)
returns jsonb language sql stable security definer set search_path = '' as $$
  with games as (
    select (m.host_uid = p_uid and m.winner_seat = 0) or (m.guest_uid = p_uid and m.winner_seat = 1) as won
      from public.matches m
     where m.status = 'finished' and m.game = p_game and m.seat_count = 2 and m.tournament_id is null
       and p_uid in (m.host_uid, m.guest_uid)
    union all
    select public.group_outcome(m.seats, array_position(m.seat_uids, p_uid) - 1) = 'win'
      from public.matches m
     where m.status = 'finished' and m.game = p_game and m.seat_count > 2 and p_uid = any(m.seat_uids)
    union all
    select public.tournament_outcome(t, (e ->> 'seat')::integer) = 'win'
      from public.tournaments t, jsonb_array_elements(t.entrants) e
     where t.stage = 'finished' and t.game = p_game and e ->> 'bot' is null and (e ->> 'uid')::uuid = p_uid)
  select jsonb_build_object('wins', count(*) filter (where won), 'games', count(*)) from games;
$$;
revoke execute on function public.account_game_record(uuid, text) from public, anon, authenticated;

-- 결승 판이 열리면(semifinals → final) 행 전체를 notify-turn에 보내 사람 결승 진출자에게 "결승이 열렸어요"를 알린다.
-- 결승이 곧바로 정해지는 경우(컴퓨터끼리·부전승)는 semifinals → finished 한 번 쓰기라 보내지 않는다.
drop trigger if exists tournaments_final_webhook on public.tournaments;
create trigger tournaments_final_webhook after update of stage on public.tournaments
  for each row when (old.stage = 'semifinals' and new.stage = 'final')
  execute function public.matches_turn_webhook();

notify pgrst, 'reload schema';
