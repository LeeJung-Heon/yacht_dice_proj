-- 미룬 작은 문제(11-09): 섯다·뱀주사위 판에서 차례가 아닌 사람이 나가면(또는 차례가 그대로인 다른 쓰기) 차례인 사람의
-- 30초가 새로 차던 것을 고친다. 두 쓰기 함수(20261111·20261114)를 그대로 다시 정의하고, 누구도 두지 않았고(p_mover null)
-- 차례가 시계의 actors와 같으며 놓친 차례가 아니면 clock_step을 건너뛰어 마감을 그대로 둔다. 시계 함수는 다른 게임이 쓰므로 바꾸지 않는다.

create or replace function public.seotda_write(p_match uuid, p_state jsonb, p_clock jsonb, p_mover integer, p_now timestamptz,
                                              p_drops jsonb default '[]')
returns void language plpgsql security definer set search_path = '' as $$
declare m public.matches; c jsonb := p_clock; nxt integer := public.seotda_current_seat(p_state); over boolean; r jsonb;
  drops jsonb := coalesce(p_drops, '[]'::jsonb); seat integer; reason text; dir integer; g public.matches; v_winner integer; n integer; v_prev jsonb;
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
  -- 차례 밖 좌석의 나감처럼 누구도 두지 않았고 같은 판·같은 바퀴에서 차례도 그대로인 쓰기는 차례인 사람의 마감을 새로 채우지 않는다.
  -- 판을 여는 쓰기(started 전), 서버가 놓친 차례를 대신 둔 쓰기(turnMissed), 시계가 차례를 넘긴 쓰기(이번 쓰기 전 시계와 actors가
  -- 다르다), 새 판·새 바퀴·재경기가 열린 쓰기(앞 상태와 handNumber·round·rematch가 다르다)는 새 마감을 받는다.
  select state into v_prev from public.seotda_secrets where match_id = p_match;
  if c is not null and c ->> 'end' is null and p_mover is null and not over and c ->> 'phase' = 'play'
     and coalesce((c ->> 'started')::boolean, false) and c -> 'actors' = jsonb_build_array(nxt)
     and c -> 'actors' = m.clock -> 'actors' and not coalesce((c ->> 'turnMissed')::boolean, false)
     and p_state -> 'handNumber' = v_prev -> 'handNumber' and p_state -> 'round' = v_prev -> 'round'
     and (p_state -> 'rematch') is not distinct from (v_prev -> 'rematch') then
    null;
  elsif c is not null and c ->> 'end' is null then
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
  -- 차례 밖 좌석의 나감처럼 누구도 두지 않았고 굴림도 없었으며 차례도 그대로인 쓰기는 차례인 사람의 마감을 새로 채우지 않는다.
  -- 판을 여는 쓰기(started 전), 서버가 놓친 차례를 대신 굴린 쓰기(turnMissed·rolls), 시계가 차례를 넘긴 쓰기(이번 쓰기 전 시계와
  -- actors가 다르다)는 새 마감을 받는다.
  if c is not null and c ->> 'end' is null and p_mover is null and not over and c ->> 'phase' = 'play'
     and coalesce((c ->> 'started')::boolean, false) and c -> 'actors' = jsonb_build_array(nxt)
     and c -> 'actors' = m.clock -> 'actors' and not coalesce((c ->> 'turnMissed')::boolean, false)
     and p_state -> 'rolls' = m.log -> 'snakes' -> 'rolls' then
    null;
  elsif c is not null and c ->> 'end' is null then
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
