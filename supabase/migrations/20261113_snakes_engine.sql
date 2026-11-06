-- P21b 뱀주사위 서버 판정. Swift 엔진(Packages/GameCore의 Snakes·SnakesMap·SnakesTurn)을 그대로 옮긴 순수 함수 묶음이다.
-- 상태는 SnakesWire.State 모양의 jsonb(씨앗 없음)이고, 사건 순서·배열 순서도 Swift와 같다. 두 엔진이 같은 답을 내는지는
-- Tools/SQLTests/snakes_vectors.json(Swift가 만든 기준 수열)의 눈을 걸음마다 넣어 맞춘다. 눈은 굴릴 때마다 서버가
-- gen_random_bytes로 정하고 씨앗을 두지 않아 앞으로의 눈을 누구도 미리 계산하지 못한다. 모든 함수는 서버 안에서만 쓴다.

create extension if not exists pgcrypto with schema extensions;

-- ── 맵과 걸음 ────────────────────────────────────────────────────────────────────

-- 맵 다섯의 오르는 길·내려가는 길([칸, 도착]), 빙판, 물 구역([처음, 끝]), 컨베이어, 분화구. 모르는 맵이면 null이다.
create or replace function public.snakes_map(p_map text)
returns jsonb language sql immutable set search_path = '' as $$
  select case p_map
    when 'gym' then '{"conveyors":[],"craters":[],"downs":[[30,9],[39,18],[67,48],[80,57],[96,76]],"iceRuns":[],"id":"gym","ups":[[6,27],[12,35],[42,65],[54,74],[72,94]],"water":[]}'::jsonb
    when 'ice' then '{"conveyors":[],"craters":[],"downs":[[29,10],[40,19],[62,45],[79,59],[95,77]],"iceRuns":[[27,28,29],[53,54],[84,85,86]],"id":"ice","ups":[[7,25],[16,38],[43,64],[52,73],[75,97]],"water":[]}'::jsonb
    when 'pool' then '{"conveyors":[],"craters":[],"downs":[[28,5],[37,17],[66,46],[82,60],[98,75]],"iceRuns":[],"id":"pool","ups":[[8,26],[14,36],[44,63],[55,78],[71,92]],"water":[[21,40],[61,80]]}'::jsonb
    when 'workshop' then '{"conveyors":[32,56,83],"craters":[],"downs":[[26,4],[40,20],[68,47],[81,61],[99,78]],"iceRuns":[],"id":"workshop","ups":[[9,31],[15,34],[41,62],[58,79],[74,93]],"water":[]}'::jsonb
    when 'moon' then '{"conveyors":[],"craters":[33,57,86],"downs":[[27,7],[38,16],[69,49],[84,63],[97,73]],"iceRuns":[],"id":"moon","ups":[[10,32],[13,33],[45,64],[53,72],[76,95]],"water":[]}'::jsonb
  end
$$;

-- 그 칸에서 걸음 수만큼 간 칸들. 100칸에 닿으면 남은 걸음만큼 되돌아온다.
create or replace function public.snakes_walk(p_from integer, p_steps integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare at integer := p_from; fwd boolean := true; out jsonb := '[]'::jsonb; i integer;
begin
  for i in 1..greatest(0, p_steps) loop
    if fwd and at = 100 then fwd := false; end if;
    at := at + case when fwd then 1 else -1 end;
    out := out || to_jsonb(at);
  end loop;
  return out;
end;
$$;

-- 그 칸에서 시작하는 길: {to, up}. 오르는 길을 먼저 본다.
create or replace function public.snakes_path_at(p_map jsonb, p_cell integer)
returns jsonb language sql immutable set search_path = '' as $$
  select coalesce(
    (select jsonb_build_object('to', (e ->> 1)::integer, 'up', true) from jsonb_array_elements(p_map -> 'ups') e where (e ->> 0)::integer = p_cell),
    (select jsonb_build_object('to', (e ->> 1)::integer, 'up', false) from jsonb_array_elements(p_map -> 'downs') e where (e ->> 0)::integer = p_cell))
$$;

-- 그 칸을 담은 첫 빙판.
create or replace function public.snakes_ice_run(p_map jsonb, p_cell integer)
returns jsonb language sql immutable set search_path = '' as $$
  select r from jsonb_array_elements(p_map -> 'iceRuns') with ordinality x(r, o) where r @> to_jsonb(p_cell) order by o limit 1
$$;

create or replace function public.snakes_is_water(p_map jsonb, p_cell integer)
returns boolean language sql immutable set search_path = '' as $$
  select exists (select 1 from jsonb_array_elements(p_map -> 'water') w where p_cell between (w ->> 0)::integer and (w ->> 1)::integer)
$$;

-- ── 좌석과 순위 ──────────────────────────────────────────────────────────────────

-- 선부터 방향대로 모든 좌석.
create or replace function public.snakes_order(p_state jsonb)
returns integer[] language sql immutable set search_path = '' as $$
  select array_agg(case when (p_state ->> 'clockwise')::boolean then (f + k) % n else (f - k + n) % n end order by k)
    from (select (p_state ->> 'first')::integer f, (p_state ->> 'players')::integer n) c, generate_series(0, (p_state ->> 'players')::integer - 1) k
$$;

create or replace function public.snakes_left(p_state jsonb)
returns integer[] language sql immutable set search_path = '' as $$
  select coalesce(array(select (x #>> '{}')::integer from jsonb_array_elements(coalesce(p_state -> 'left', '[]'::jsonb)) with ordinality e(x, o) order by o), '{}')
$$;

-- 선부터 방향대로, 나간 좌석을 뺀 좌석.
create or replace function public.snakes_active(p_state jsonb)
returns integer[] language sql immutable set search_path = '' as $$
  select coalesce(array(select s from unnest(public.snakes_order(p_state)) with ordinality u(s, o)
                         where not (s = any(public.snakes_left(p_state))) order by o), '{}')
$$;

create or replace function public.snakes_is_bot(p_state jsonb, p_seat integer)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce((p_state -> 'bots' ->> p_seat)::boolean, false)
$$;

create or replace function public.snakes_current_seat(p_state jsonb)
returns integer language sql immutable set search_path = '' as $$
  select (p_state ->> 'turn')::integer
$$;

-- 순위: 이긴 좌석이 1등, 남은 다른 좌석은 1 + (이긴 좌석이 있으면 1) + (이긴 좌석 밖에서 칸이 더 높은 남은 좌석 수),
-- i번째(0부터)로 나간 좌석은 players − i등이다.
create or replace function public.snakes_ranks(p_state jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare n integer := (p_state ->> 'players')::integer; lft integer[] := public.snakes_left(p_state);
  w integer := (p_state ->> 'winner')::integer; ranks integer[] := array_fill(0, array[n]); i integer; seat integer;
  remaining integer[];
begin
  for i in 1..coalesce(cardinality(lft), 0) loop ranks[lft[i] + 1] := n - (i - 1); end loop;
  remaining := array(select x from generate_series(0, n - 1) x where not (x = any(lft)) order by x);
  foreach seat in array remaining loop
    if seat = w then ranks[seat + 1] := 1; continue; end if;
    ranks[seat + 1] := 1 + case when w is null then 0 else 1 end
      + (select count(*) from unnest(remaining) x where x is distinct from w
          and (p_state -> 'positions' ->> x)::integer > (p_state -> 'positions' ->> seat)::integer);
  end loop;
  return to_jsonb(ranks);
end;
$$;

-- ── 판 진행 ──────────────────────────────────────────────────────────────────────

-- 첫 판. 모든 말이 1칸에서 함께 출발하고 선부터 굴린다. 컴퓨터 좌석을 모르면 p_bots가 null이다.
create or replace function public.snakes_start(p_map text, p_players integer, p_first integer, p_clockwise boolean, p_bots jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('map', p_map, 'players', p_players, 'first', p_first, 'clockwise', p_clockwise,
           'positions', (select jsonb_agg(1) from generate_series(1, p_players)), 'turn', p_first, 'rounds', 0, 'rolls', 0,
           'events', jsonb_build_array(jsonb_build_object('type', 'turn', 'seat', p_first)), 'bots', p_bots))
$$;

-- 더블이 아닌 굴림(또는 차례인 좌석이 나감) 뒤 다음 남은 좌석으로 넘긴다. 다음 좌석의 order 자리가 지금보다 앞이거나 같으면
-- 바퀴가 끝나고, 물놀이장은 세 바퀴마다 물 구역의 남은 말을 한 칸씩 뒤로 민다.
create or replace function public.snakes_advance(p_state jsonb, p_seat integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb := p_state; ord integer[] := public.snakes_order(p_state); n integer := cardinality(ord);
  lft integer[] := public.snakes_left(p_state); from_idx integer := coalesce(array_position(ord, p_seat), 1) - 1;
  nxt integer; k integer; cand integer; ev jsonb := p_state -> 'events'; rounds integer; m jsonb; pushes jsonb := '[]'::jsonb;
  other integer; pos integer;
begin
  for k in 1..n loop
    cand := ord[((from_idx + k) % n) + 1];
    if not (cand = any(lft)) then nxt := cand; exit; end if;
  end loop;
  if nxt is null then return s; end if;
  if array_position(ord, nxt) - 1 <= from_idx then
    rounds := (s ->> 'rounds')::integer + 1;
    s := s || jsonb_build_object('rounds', rounds);
    ev := ev || jsonb_build_array(jsonb_build_object('type', 'roundEnded', 'round', rounds));
    if s ->> 'map' = 'pool' and rounds % 3 = 0 then
      m := public.snakes_map('pool');
      for other in 0..(s ->> 'players')::integer - 1 loop
        pos := (s -> 'positions' ->> other)::integer;
        if not (other = any(lft)) and public.snakes_is_water(m, pos) then
          pushes := pushes || jsonb_build_array(jsonb_build_object('seat', other, 'from', pos, 'to', pos - 1));
        end if;
      end loop;
      for k in 0..jsonb_array_length(pushes) - 1 loop
        s := jsonb_set(s, array['positions', pushes -> k ->> 'seat'], to_jsonb((pushes -> k ->> 'to')::integer));
      end loop;
      ev := ev || jsonb_build_array(jsonb_build_object('type', 'wave', 'pushes', pushes));
    end if;
  end if;
  return s || jsonb_build_object('turn', nxt, 'events', ev || jsonb_build_array(jsonb_build_object('type', 'turn', 'seat', nxt)));
end;
$$;

-- 정한 두 눈으로 지금 차례를 굴린다. 판이 끝났거나 눈이 1–6이 아니면 그대로다.
-- 순서: 굴림·걸음(100을 넘치면 되돌아옴) → 정확히 100이면 이김 → 착지(얼음 빙판 끝까지 미끄러짐, 길, 길·빙판이 없을 때만
-- 공방 컨베이어·달 분화구) → 겹침 → 더블이면 같은 사람, 아니면 다음 사람과 바퀴·파도.
create or replace function public.snakes_apply(p_state jsonb, p_a integer, p_b integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb := p_state; m jsonb; seat integer; total integer; start integer; path jsonb; cell integer; ev jsonb;
  moved boolean := false; run jsonb; idx integer; slide jsonb := '[]'::jsonb; route jsonb; together integer[]; k integer;
begin
  if (s ->> 'winner') is not null or (s ->> 'turn') is null or p_a is null or p_b is null
     or p_a not between 1 and 6 or p_b not between 1 and 6 then return p_state; end if;
  m := public.snakes_map(s ->> 'map');
  seat := (s ->> 'turn')::integer;
  total := p_a + p_b;
  ev := jsonb_build_array(jsonb_build_object('type', 'rolled', 'seat', seat, 'dice', jsonb_build_object('a', p_a, 'b', p_b)));
  s := s || jsonb_build_object('dice', jsonb_build_object('a', p_a, 'b', p_b), 'rolls', (s ->> 'rolls')::integer + 1);
  start := (s -> 'positions' ->> seat)::integer;
  path := public.snakes_walk(start, total);
  cell := (path ->> (jsonb_array_length(path) - 1))::integer;
  ev := ev || jsonb_build_array(jsonb_build_object('type', 'walked', 'seat', seat, 'path', path));
  if start + total > 100 then ev := ev || jsonb_build_array(jsonb_build_object('type', 'bounced', 'seat', seat)); end if;
  s := jsonb_set(s, array['positions', seat::text], to_jsonb(cell));
  if cell = 100 then
    ev := ev || jsonb_build_array(jsonb_build_object('type', 'won', 'seat', seat));
    return (s - 'turn') || jsonb_build_object('winner', seat, 'events', ev);
  end if;

  -- 착지.
  run := public.snakes_ice_run(m, cell);
  if run is not null and (run ->> (jsonb_array_length(run) - 1))::integer <> cell then
    select o - 1 into idx from jsonb_array_elements(run) with ordinality x(c, o) where (c #>> '{}')::integer = cell order by o limit 1;
    for k in idx + 1..jsonb_array_length(run) - 1 loop slide := slide || (run -> k); end loop;
    ev := ev || jsonb_build_array(jsonb_build_object('type', 'iceSlid', 'seat', seat, 'path', slide));
    cell := (run ->> (jsonb_array_length(run) - 1))::integer;
    moved := true;
  end if;
  route := public.snakes_path_at(m, cell);
  if route is not null then
    ev := ev || jsonb_build_array(jsonb_build_object('type', case when (route ->> 'up')::boolean then 'climbed' else 'descended' end,
                                                     'seat', seat, 'from', cell, 'to', (route ->> 'to')::integer));
    cell := (route ->> 'to')::integer;
    moved := true;
  end if;
  if not moved then
    if (m -> 'conveyors') @> to_jsonb(cell) and total % 2 = 0 then
      ev := ev || jsonb_build_array(jsonb_build_object('type', 'conveyed', 'seat', seat, 'path', jsonb_build_array(cell + 1, cell + 2)));
      cell := cell + 2;
    elsif (m -> 'craters') @> to_jsonb(cell) and total % 2 = 1 then
      ev := ev || jsonb_build_array(jsonb_build_object('type', 'cratered', 'seat', seat, 'from', cell, 'to', cell - 1));
      cell := cell - 1;
    end if;
  end if;
  s := jsonb_set(s, array['positions', seat::text], to_jsonb(cell));

  together := array(select x from unnest(public.snakes_active(s)) x where (s -> 'positions' ->> x)::integer = cell order by x);
  if cardinality(together) > 1 then
    ev := ev || jsonb_build_array(jsonb_build_object('type', 'stacked', 'cell', cell, 'seats', to_jsonb(together)));
  end if;

  if p_a = p_b then
    return s || jsonb_build_object('events', ev || jsonb_build_array(jsonb_build_object('type', 'double', 'seat', seat)));
  end if;
  return public.snakes_advance(s || jsonb_build_object('events', ev), seat);
end;
$$;

-- 그 좌석이 판에서 나간다. 끝난 판·이미 나간 좌석·없는 좌석이면 그대로다. 남은 사람(컴퓨터 좌석을 모르면 남은 좌석)이 하나 이하면
-- 그 좌석(없으면 남은 첫 좌석)이 이기고 끝나며, 아니고 그의 차례였으면 더블이 아닌 굴림처럼 다음 남은 좌석으로 넘긴다.
create or replace function public.snakes_leave(p_state jsonb, p_seat integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb; remaining integer[]; humans integer[]; last integer;
begin
  if (p_state ->> 'winner') is not null or (p_state ->> 'turn') is null or p_seat is null
     or p_seat not between 0 and (p_state ->> 'players')::integer - 1 or p_seat = any(public.snakes_left(p_state)) then
    return p_state;
  end if;
  s := p_state || jsonb_build_object('events', jsonb_build_array(jsonb_build_object('type', 'left', 'seat', p_seat)),
                                     'left', coalesce(p_state -> 'left', '[]'::jsonb) || to_jsonb(p_seat));
  remaining := public.snakes_active(s);
  humans := array(select x from unnest(remaining) with ordinality u(x, o) where not public.snakes_is_bot(s, x) order by o);
  if coalesce(cardinality(humans), 0) <= 1 then
    last := coalesce(humans[1], remaining[1]);
    if last is not null then
      return (s - 'turn') || jsonb_build_object('winner', last,
               'events', (s -> 'events') || jsonb_build_array(jsonb_build_object('type', 'lastStanding', 'seat', last)));
    end if;
  end if;
  if (s ->> 'turn')::integer = p_seat then return public.snakes_advance(s, p_seat); end if;
  return s;
end;
$$;

-- ── 서버 눈과 맵 고르기 ──────────────────────────────────────────────────────────

-- 두 눈 {a, b}. 시험(앱 요청이 아닌 세션)은 yacht.snakes_dice([[a, b], …])의 첫 쌍을 쓰고, 그 밖에는 서버가 고르게 뽑는다.
create or replace function public.snakes_dice()
returns jsonb language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.snakes_dice', true); d jsonb; a integer; b integer; r integer;
begin
  if coalesce(v, '') <> '' and session_user <> 'authenticator' then
    d := v::jsonb;
    if jsonb_array_length(d) > 0 then
      perform set_config('yacht.snakes_dice', (d - 0)::text, false);
      return jsonb_build_object('a', (d -> 0 ->> 0)::integer, 'b', (d -> 0 ->> 1)::integer);
    end if;
  end if;
  loop r := get_byte(extensions.gen_random_bytes(1), 0); exit when r < 252; end loop;
  a := 1 + r % 6;
  loop r := get_byte(extensions.gen_random_bytes(1), 0); exit when r < 252; end loop;
  b := 1 + r % 6;
  return jsonb_build_object('a', a, 'b', b);
end;
$$;

-- 방장이 고른 맵. 다섯 맵은 그대로이고 random은 서버가 다섯 가운데 하나를 고르게 뽑는다.
create or replace function public.snakes_pick_map(p_choice text)
returns text language plpgsql volatile set search_path = '' as $$
declare maps text[] := array['gym', 'ice', 'pool', 'workshop', 'moon']; r integer;
begin
  if p_choice = any(maps) then return p_choice; end if;
  if p_choice = 'random' then
    loop r := get_byte(extensions.gen_random_bytes(1), 0); exit when r < 250; end loop;
    return maps[r % 5 + 1];
  end if;
  raise exception 'invalid map';
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname like 'snakes\_%' loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end;
$$;
