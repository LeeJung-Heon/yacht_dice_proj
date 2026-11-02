-- P19b 뒤 작은 고침(최종 검토 Minor).
-- 1. 마감이 지난 뒤 보낸 수는 그 호출의 시계 확인이 일으킨 대신 두기·시간 초과를 예외로 되돌리지 않고 최신 상태를 돌려준다.
-- 2. 후 총통 판에서 선에게 헛 차례 알림이 가지 않게, 맞고는 선을 정할 때 차례를 쓰지 않고 나눌 때 한 번만 쓴다.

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
         turn_seat = case when m.game = 'matgo' then m.turn_seat else v_first end
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  perform set_config('yacht.clock', 'off', true);
  -- 맞고는 공개된 seed를 쓰지 않고 서버의 난수로 섞어 나눈다.
  if m.game = 'matgo' then perform public.matgo_begin(p_match, v_first, p_now); end if;
  return v_opening;
end;
$$;
revoke execute on function public.rps_choose_as(uuid, boolean, smallint, timestamptz) from public, anon, authenticated;

create or replace function public.matgo_move(p_match uuid, p_revision integer, p_move jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seat integer := public.matgo_seat(p_match); m public.matches; s jsonb; ns jsonb; c jsonb;
  v_count integer; v_status text;
begin
  select event_count, status into v_count, v_status from public.matches where id = p_match;
  -- 이미 지난 세 번째 마감이나 자리 비움 소진을 뒤늦은 수로 피하지 못한다.
  perform public.clock_tick_as(p_match, now());
  select * into m from public.matches where id = p_match for update;
  -- 시계 확인이 판을 바꿨으면(서버가 대신 두었거나 끝냈으면) 예외로 그 결과까지 되돌리지 않고 최신 상태를 돌려준다.
  -- 앱은 상태 번호가 오른 것을 보고 그 판을 그린다.
  if m.event_count is distinct from v_count or m.status is distinct from v_status then
    return public.matgo_snapshot(p_match, v_seat);
  end if;
  if m.status <> 'playing' or not (m.log ? 'matgo') then raise exception 'match not playing'; end if;
  if p_revision is distinct from m.event_count then raise exception 'stale revision'; end if;
  select state into s from public.matgo_secrets where match_id = p_match for update;
  if public.matgo_current_seat(s) is distinct from v_seat then raise exception 'not your turn'; end if;
  ns := public.matgo_apply(s, v_seat, p_move);
  -- 차례 주인이 직접 둔 수는 접속 소식이기도 하다.
  insert into public.match_presence(match_id, seat, seen_at) values (p_match, v_seat, now())
  on conflict (match_id, seat) do update set seen_at = excluded.seen_at;
  c := m.clock;
  if c is not null and c ->> 'end' is null then
    c := public.clock_step(c, jsonb_build_object('type', 'presence', 'seat', v_seat, 'present', true), now()) -> 'clock';
  end if;
  perform public.matgo_write(p_match, ns, c, v_seat, now());
  return public.matgo_snapshot(p_match, v_seat);
end;
$$;
revoke execute on function public.matgo_move(uuid, integer, jsonb) from public, anon;
grant execute on function public.matgo_move(uuid, integer, jsonb) to authenticated;
