-- P20b 섯다 서버 판정. Swift 엔진(Packages/GameCore의 Seotda·SeotdaBetting·SeotdaHand·SeotdaShowdown)을 그대로 옮긴
-- 순수 함수 묶음과 서버 컴퓨터(SeotdaBot의 판단식과 승률 표)다. 상태는 SeotdaWire.State 모양의 jsonb(씨앗 난수 없음)이고,
-- 공개 투영은 SeotdaWire.View 모양이다. 두 엔진이 같은 답을 내는지는 Tools/SQLTests/seotda_vectors.json(Swift가 만든 기준
-- 수열)을 수마다 재생해 맞추며, 배열과 사건의 순서도 Swift와 같다. 모든 함수와 표는 서버 안에서만 쓴다.

create extension if not exists pgcrypto with schema extensions;

-- ── 패와 족보 ───────────────────────────────────────────────────────────────────
-- Seotda.deck 순서(1–10월 각 2장).
create or replace function public.seotda_deck()
returns text[] language sql immutable set search_path = '' as $$
  select array['01-gwang','01-hongdan','02-yeol','02-hongdan','03-gwang','03-hongdan','04-yeol','04-chodan',
               '05-yeol','05-chodan','06-yeol','06-cheongdan','07-yeol','07-chodan','08-gwang','08-pi-1',
               '09-yeol','09-cheongdan','10-yeol','10-cheongdan']
$$;

create or replace function public.seotda_card_ord(p_id text)
returns integer language sql immutable set search_path = '' as $$
  select (array_position(public.seotda_deck(), p_id) - 1)
$$;

create or replace function public.seotda_card_month(p_id text)
returns integer language sql immutable set search_path = '' as $$ select substr(p_id, 1, 2)::integer $$;

-- 두 장의 족보 {step, name, special?}. step은 28단계 사다리의 자리(1이 가장 높다)이고 특수패는 밑 족보의 자리를 든다.
create or replace function public.seotda_evaluate(p_a text, p_b text)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare a text; b text; ma integer; mb integer; lo integer; hi integer; v_step integer; v_name text; v_special text; k integer;
begin
  if public.seotda_card_ord(p_a) <= public.seotda_card_ord(p_b) then a := p_a; b := p_b; else a := p_b; b := p_a; end if;
  ma := public.seotda_card_month(a); mb := public.seotda_card_month(b);
  lo := least(ma, mb); hi := greatest(ma, mb);
  if a like '%-gwang' and b like '%-gwang' then
    if lo = 3 and hi = 8 then v_step := 1; v_name := '38광땡';
    else v_step := 2; v_name := case when lo = 1 and hi = 8 then '18광땡' else '13광땡' end; end if;
  elsif ma = mb then
    if ma = 10 then v_step := 3; v_name := '장땡'; else v_step := 13 - ma; v_name := ma || '땡'; end if;
  elsif lo = 1 and hi = 2 then v_step := 13; v_name := '알리';
  elsif lo = 1 and hi = 4 then v_step := 14; v_name := '독사';
  elsif lo = 1 and hi = 9 then v_step := 15; v_name := '구삥';
  elsif lo = 1 and hi = 10 then v_step := 16; v_name := '장삥';
  elsif lo = 4 and hi = 10 then v_step := 17; v_name := '장사';
  elsif lo = 4 and hi = 6 then v_step := 18; v_name := '세륙';
  else
    k := (ma + mb) % 10;
    if k = 9 then v_step := 19; v_name := '갑오';
    elsif k = 0 then v_step := 28; v_name := '망통';
    else v_step := 28 - k; v_name := k || '끗'; end if;
  end if;
  if a = '04-yeol' and b = '07-yeol' then v_special := 'amhaengeosa'; v_name := '암행어사';
  elsif a = '03-gwang' and b = '07-yeol' then v_special := 'ttaengjabi'; v_name := '땡잡이';
  elsif a = '04-yeol' and b = '09-yeol' then v_special := 'meongteongguriGusa'; v_name := '멍텅구리구사';
  elsif lo = 4 and hi = 9 then v_special := 'gusa'; v_name := '구사';
  end if;
  return jsonb_strip_nulls(jsonb_build_object('step', v_step, 'name', v_name, 'special', v_special));
end;
$$;

-- 공개한 좌석들의 판정. p_hands는 {"좌석": [두 장]}이고, 결과는 SeotdaWire.Result 모양이다.
-- 순서: 가장 높은 보통 족보 → 암행어사(18·13광땡)·땡잡이(1–9땡) 잡기 → 구사·멍텅구리구사 재경기 → 단계 비교(같으면 재경기).
create or replace function public.seotda_resolve(p_hands jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare v_seats integer[]; v_eval jsonb := '{}'::jsonb; s integer; v_best integer; v_others integer; v_special text; v_top integer[];
begin
  select array_agg(k::integer order by k::integer) into v_seats from jsonb_object_keys(p_hands) k;
  foreach s in array v_seats loop
    v_eval := v_eval || jsonb_build_object(s::text, public.seotda_evaluate(p_hands -> s::text ->> 0, p_hands -> s::text ->> 1));
  end loop;
  select min((v_eval -> x::text ->> 'step')::integer) into v_best from unnest(v_seats) x;
  if v_best = 2 then
    foreach s in array v_seats loop
      if v_eval -> s::text ->> 'special' = 'amhaengeosa' then return jsonb_build_object('type', 'win', 'seat', s, 'caught', 'amhaengeosa'); end if;
    end loop;
  end if;
  if v_best between 4 and 12 then
    foreach s in array v_seats loop
      if v_eval -> s::text ->> 'special' = 'ttaengjabi' then return jsonb_build_object('type', 'win', 'seat', s, 'caught', 'ttaengjabi'); end if;
    end loop;
  end if;
  foreach s in array v_seats loop
    v_special := v_eval -> s::text ->> 'special';
    continue when v_special is null or v_special not in ('gusa', 'meongteongguriGusa');
    select coalesce(min((v_eval -> x::text ->> 'step')::integer), 28) into v_others from unnest(v_seats) x where x <> s;
    if v_others >= (case when v_special = 'gusa' then 13 else 4 end) then
      return jsonb_build_object('type', 'rematch', 'seats', to_jsonb(v_seats), 'reason', 'gusa');
    end if;
  end loop;
  select array_agg(x order by x) into v_top from unnest(v_seats) x where (v_eval -> x::text ->> 'step')::integer = v_best;
  if array_length(v_top, 1) = 1 then return jsonb_build_object('type', 'win', 'seat', v_top[1]); end if;
  return jsonb_build_object('type', 'rematch', 'seats', to_jsonb(v_seats), 'reason', 'tie');
end;
$$;

-- ── 상태 도우미 ─────────────────────────────────────────────────────────────────
create or replace function public.seotda_n(p_state jsonb) returns integer language sql immutable set search_path = '' as $$
  select (p_state ->> 'players')::integer $$;
create or replace function public.seotda_int(p_state jsonb, p_key text, p_seat integer) returns bigint language sql immutable
  set search_path = '' as $$ select (p_state -> p_key ->> p_seat)::bigint $$;
create or replace function public.seotda_flag(p_state jsonb, p_key text, p_seat integer) returns boolean language sql immutable
  set search_path = '' as $$ select coalesce((p_state -> p_key ->> p_seat)::boolean, false) $$;
create or replace function public.seotda_put(p_state jsonb, p_key text, p_seat integer, p_value jsonb) returns jsonb language sql
  immutable set search_path = '' as $$ select jsonb_set(p_state, array[p_key, p_seat::text], p_value) $$;
create or replace function public.seotda_fill(p_n integer, p_value jsonb) returns jsonb language sql immutable
  set search_path = '' as $$ select coalesce(jsonb_agg(p_value), '[]'::jsonb) from generate_series(1, p_n) $$;
create or replace function public.seotda_event(p_state jsonb, p_event jsonb) returns jsonb language sql immutable
  set search_path = '' as $$ select jsonb_set(p_state, '{events}', coalesce(p_state -> 'events', '[]'::jsonb) || jsonb_build_array(p_event)) $$;
create or replace function public.seotda_is_human(p_state jsonb, p_seat integer) returns boolean language sql immutable
  set search_path = '' as $$ select not coalesce((p_state -> 'house' ->> p_seat)::boolean, false) $$;

-- 선부터 방향대로 모든 좌석.
create or replace function public.seotda_order(p_state jsonb, p_start integer)
returns integer[] language sql immutable set search_path = '' as $$
  select array_agg(case when (p_state ->> 'clockwise')::boolean then (p_start + k) % n else (p_start - k + n) % n end order by k)
    from (select public.seotda_n(p_state) n) c, generate_series(0, c.n - 1) k
$$;

-- 그 좌석 다음부터 방향대로, 열쇠(alive·seated)가 참인 첫 좌석.
create or replace function public.seotda_next(p_state jsonb, p_seat integer, p_key text)
returns integer language sql immutable set search_path = '' as $$
  select x from unnest(public.seotda_order(p_state, p_seat)) with ordinality u(x, o)
   where o > 1 and public.seotda_flag(p_state, p_key, x) order by o limit 1
$$;

create or replace function public.seotda_seats_where(p_state jsonb, p_key text)
returns integer[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(i order by i), '{}') from generate_series(0, public.seotda_n(p_state) - 1) i where public.seotda_flag(p_state, p_key, i)
$$;

-- ── 베팅 ────────────────────────────────────────────────────────────────────────
create or replace function public.seotda_round_up(p_value bigint) returns bigint language sql immutable set search_path = '' as $$
  select case when p_value <= 0 then 0 else (p_value + 9999) / 10000 * 10000 end $$;

create or replace function public.seotda_highest(p_state jsonb) returns bigint language sql immutable set search_path = '' as $$
  select coalesce(max(public.seotda_int(p_state, 'roundBets', i)), 0) from unnest(public.seotda_seats_where(p_state, 'alive')) i $$;

create or replace function public.seotda_call_amount(p_state jsonb, p_seat integer) returns bigint language sql immutable
  set search_path = '' as $$ select greatest(0, public.seotda_highest(p_state) - public.seotda_int(p_state, 'roundBets', p_seat)) $$;

-- 아직 고르지 않았거나 가장 높은 누적에 못 미친 살아 있는 사람(한도에 닿은 사람은 더 고르지 않는다).
create or replace function public.seotda_needs_to_act(p_state jsonb, p_seat integer)
returns boolean language plpgsql immutable set search_path = '' as $$
begin
  if not public.seotda_flag(p_state, 'alive', p_seat) then return false; end if;
  if public.seotda_int(p_state, 'bets', p_seat) >= (p_state ->> 'cap')::bigint and public.seotda_flag(p_state, 'acted', p_seat) then
    return false;
  end if;
  return not public.seotda_flag(p_state, 'acted', p_seat)
      or public.seotda_int(p_state, 'roundBets', p_seat) < public.seotda_highest(p_state);
end;
$$;

-- 지금 차례인 사람이 그 수로 더 낼 돈.
create or replace function public.seotda_amount(p_state jsonb, p_move text)
returns bigint language plpgsql immutable set search_path = '' as $$
declare seat integer := (p_state ->> 'turn')::integer; room bigint; free bigint; hi bigint;
begin
  if seat is null then return 0; end if;
  room := greatest(0, (p_state ->> 'cap')::bigint - public.seotda_int(p_state, 'bets', seat));
  free := public.seotda_call_amount(p_state, seat);
  case p_move
    when 'die', 'check' then return 0;
    when 'call' then return least(free, room);
    when 'ttadang' then
      hi := public.seotda_highest(p_state);
      return least(public.seotda_round_up(case when hi = 0 then (p_state ->> 'ante')::bigint * 2 else hi * 2 end
                                          - public.seotda_int(p_state, 'roundBets', seat)), room);
    when 'half' then
      return least(free + public.seotda_round_up(((p_state ->> 'pot')::bigint + free) / 2), room);
    else return 0;
  end case;
end;
$$;

-- 합법 수(die·check·call·ttadang·half 순서).
create or replace function public.seotda_legal(p_state jsonb)
returns text[] language plpgsql immutable set search_path = '' as $$
declare seat integer := (p_state ->> 'turn')::integer; c bigint; out text[] := '{}';
begin
  if seat is null then return out; end if;
  c := public.seotda_amount(p_state, 'call');
  out := out || 'die'::text;
  if c = 0 then out := out || 'check'::text; end if;
  if c > 0 then out := out || 'call'::text; end if;
  if not public.seotda_flag(p_state, 'raised', seat) and public.seotda_amount(p_state, 'ttadang') > c then out := out || 'ttadang'::text; end if;
  if not public.seotda_flag(p_state, 'raised', seat) and public.seotda_amount(p_state, 'half') > c then out := out || 'half'::text; end if;
  return out;
end;
$$;

create or replace function public.seotda_options(p_state jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('move', m, 'amount', public.seotda_amount(p_state, m)) order by o), '[]'::jsonb)
    from unnest(public.seotda_legal(p_state)) with ordinality u(m, o)
$$;

create or replace function public.seotda_current_seat(p_state jsonb)
returns integer language sql immutable set search_path = '' as $$ select (p_state ->> 'turn')::integer $$;

-- 시간을 넘긴 차례에 서버가 대신 고르는 수: 체크할 수 있으면 체크, 아니면 다이.
create or replace function public.seotda_default_move(p_state jsonb)
returns text language sql immutable set search_path = '' as $$
  select case when 'check' = any(public.seotda_legal(p_state)) then 'check' else 'die' end
$$;

-- ── 섞기 ────────────────────────────────────────────────────────────────────────
-- 서버의 암호학적 난수로 치우침 없이 섞는다. 시험·운영 확인은 DB 설정 yacht.seotda_decks(20장 순서의 JSON 배열들)로
-- 정해 둔 순서를 차례로 넣을 수 있고, 앱 요청(session_user = authenticator)에서는 그 설정을 무시한다.
create or replace function public.seotda_shuffle()
returns jsonb language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.seotda_decks', true); decks jsonb; cards text[] := public.seotda_deck();
  i integer; j integer; tmp text; b bytea; r bigint; lim bigint;
begin
  if coalesce(v, '') <> '' and session_user <> 'authenticator' then
    decks := v::jsonb;
    if jsonb_array_length(decks) > 0 then
      perform set_config('yacht.seotda_decks', (decks - 0)::text, false);
      return decks -> 0;
    end if;
  end if;
  for i in reverse 19..1 loop
    lim := 4294967296 - (4294967296 % (i + 1));
    loop
      b := extensions.gen_random_bytes(4);
      r := (get_byte(b, 0)::bigint << 24) | (get_byte(b, 1)::bigint << 16) | (get_byte(b, 2)::bigint << 8) | get_byte(b, 3)::bigint;
      exit when r < lim;
    end loop;
    j := (r % (i + 1))::integer;
    tmp := cards[i + 1]; cards[i + 1] := cards[j + 1]; cards[j + 1] := tmp;
  end loop;
  return to_jsonb(cards);
end;
$$;

-- ── 판 흐름 ─────────────────────────────────────────────────────────────────────
-- 살아 있는 사람에게 선부터 방향대로 한 장씩 나눈다.
create or replace function public.seotda_deal_one(p_state jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb := p_state; seat integer;
begin
  foreach seat in array public.seotda_order(s, (s ->> 'dealer')::integer) loop
    continue when not public.seotda_flag(s, 'alive', seat);
    s := public.seotda_put(s, 'hands', seat, (s -> 'hands' -> seat) || jsonb_build_array(s -> 'deck' -> 0));
    s := jsonb_set(s, '{deck}', (s -> 'deck') - 0);
    s := public.seotda_event(s, jsonb_build_object('type', 'dealt', 'seat', seat));
  end loop;
  return s;
end;
$$;

create or replace function public.seotda_open_round(p_state jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb := p_state; n integer := public.seotda_n(p_state); d integer := (p_state ->> 'dealer')::integer;
begin
  s := s || jsonb_build_object('roundBets', public.seotda_fill(n, '0'), 'raised', public.seotda_fill(n, 'false'),
                               'acted', public.seotda_fill(n, 'false'));
  return s || jsonb_build_object('turn', case when public.seotda_flag(s, 'alive', d) then d else public.seotda_next(s, d, 'alive') end);
end;
$$;

create or replace function public.seotda_start_rounds(p_state jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select public.seotda_open_round(public.seotda_deal_one(p_state || '{"round": 1}'::jsonb))
$$;

-- 일어날 사람(판 칩 < 앤티)을 일으키고, 앤티를 걷고, 첫 장을 나눠 첫 바퀴를 연다. 더미가 없으면 섞는다.
-- 앉은 사람이 하나 이하이거나, 집 좌석이 있는데 앉은 사람 좌석이 하나 이하이면 경기가 끝난다.
create or replace function public.seotda_begin_hand(p_state jsonb, p_deck jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; n integer := public.seotda_n(p_state); seat integer; v_seated integer[]; v_humans integer[];
  v_ante bigint := (p_state ->> 'ante')::bigint; v_winner integer; d integer;
begin
  s := (s - 'rematch') || jsonb_build_object('handNumber', (s ->> 'handNumber')::integer + 1);
  for seat in 0..n - 1 loop
    if public.seotda_flag(s, 'seated', seat) and public.seotda_int(s, 'chips', seat) < v_ante then
      s := public.seotda_put(s, 'seated', seat, 'false');
      s := public.seotda_event(s, jsonb_build_object('type', 'stoodUp', 'seat', seat));
    end if;
  end loop;
  v_seated := public.seotda_seats_where(s, 'seated');
  select coalesce(array_agg(x order by x), '{}') into v_humans from unnest(v_seated) x where public.seotda_is_human(s, x);
  s := s || jsonb_build_object('alive', s -> 'seated', 'bets', public.seotda_fill(n, '0'), 'hands', public.seotda_fill(n, '[]'));
  if coalesce(array_length(v_seated, 1), 0) <= 1 or (s -> 'house' is not null and jsonb_typeof(s -> 'house') = 'array'
                                                      and coalesce(array_length(v_humans, 1), 0) <= 1) then
    s := s || jsonb_build_object('turn', null, 'alive', public.seotda_fill(n, 'false'), 'deck', to_jsonb(public.seotda_deck()));
    v_winner := coalesce(v_humans[1], v_seated[1]);
    if v_winner is not null then s := public.seotda_event(s, jsonb_build_object('type', 'matchOver', 'winner', v_winner)); end if;
    return s;
  end if;
  d := (s ->> 'dealer')::integer;
  if not public.seotda_flag(s, 'seated', d) then
    s := s || jsonb_build_object('dealer', coalesce(public.seotda_next(s, d, 'seated'), v_seated[1]));
  end if;
  s := s || jsonb_build_object('cap', (select min(public.seotda_int(s, 'chips', x)) from unnest(v_seated) x));
  foreach seat in array v_seated loop
    s := public.seotda_put(s, 'chips', seat, to_jsonb(public.seotda_int(s, 'chips', seat) - v_ante));
    s := public.seotda_put(s, 'bets', seat, to_jsonb(v_ante));
  end loop;
  s := s || jsonb_build_object('pot', v_ante * array_length(v_seated, 1));
  s := public.seotda_event(s, jsonb_build_object('type', 'ante', 'seats', to_jsonb(v_seated), 'amount', v_ante));
  s := s || jsonb_build_object('deck', coalesce(p_deck, public.seotda_shuffle()));
  return public.seotda_start_rounds(s);
end;
$$;

-- 판돈 정산. 집 좌석이 낀 판: 사람이 이기면 사람 몫만 받고 집 몫은 사라진다(vanished). 집이 이기면 사람마다 낸 돈을
-- 돌려받고(refunded) 집 몫만 가져간다. 그 뒤 이긴 사람이 다음 판의 선이다.
create or replace function public.seotda_settle(p_state jsonb, p_winner integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; n integer := public.seotda_n(p_state); seat integer; v_human bigint := 0; v_house bigint; v_pot bigint;
begin
  v_pot := (s ->> 'pot')::bigint;
  if jsonb_typeof(s -> 'house') = 'array' then
    for seat in 0..n - 1 loop
      if public.seotda_is_human(s, seat) then v_human := v_human + public.seotda_int(s, 'bets', seat); end if;
    end loop;
    v_house := v_pot - v_human;
    if not public.seotda_is_human(s, p_winner) then
      for seat in 0..n - 1 loop
        if public.seotda_is_human(s, seat) and public.seotda_int(s, 'bets', seat) > 0 then
          s := public.seotda_put(s, 'chips', seat, to_jsonb(public.seotda_int(s, 'chips', seat) + public.seotda_int(s, 'bets', seat)));
          s := public.seotda_event(s, jsonb_build_object('type', 'refunded', 'seat', seat, 'amount', public.seotda_int(s, 'bets', seat)));
        end if;
      end loop;
      s := public.seotda_event(s, jsonb_build_object('type', 'won', 'seat', p_winner, 'pot', v_house));
      s := public.seotda_put(s, 'chips', p_winner, to_jsonb(public.seotda_int(s, 'chips', p_winner) + v_house));
    else
      s := public.seotda_event(s, jsonb_build_object('type', 'won', 'seat', p_winner, 'pot', v_human));
      s := public.seotda_put(s, 'chips', p_winner, to_jsonb(public.seotda_int(s, 'chips', p_winner) + v_human));
      if v_house > 0 then s := public.seotda_event(s, jsonb_build_object('type', 'vanished', 'amount', v_house)); end if;
    end if;
  else
    s := public.seotda_event(s, jsonb_build_object('type', 'won', 'seat', p_winner, 'pot', v_pot));
    s := public.seotda_put(s, 'chips', p_winner, to_jsonb(public.seotda_int(s, 'chips', p_winner) + v_pot));
  end if;
  s := s || jsonb_build_object('pot', 0, 'dealer', p_winner);
  return public.seotda_begin_hand(s, null);
end;
$$;

create or replace function public.seotda_showdown(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; n integer := public.seotda_n(p_state); v_living integer[]; v_hands jsonb; v_result jsonb; v_order integer[];
begin
  v_living := public.seotda_seats_where(s, 'alive');
  select jsonb_object_agg(x::text, s -> 'hands' -> x) into v_hands from unnest(v_living) x;
  v_result := public.seotda_resolve(v_hands);
  select array_agg(x order by o) into v_order from unnest(public.seotda_order(s, (s ->> 'dealer')::integer)) with ordinality u(x, o)
   where public.seotda_flag(s, 'alive', x);
  s := public.seotda_event(s, jsonb_build_object('type', 'reveal', 'order', to_jsonb(v_order)));
  s := public.seotda_event(s, jsonb_build_object('type', 'showdown', 'hands', v_hands, 'result', v_result));
  if v_result ->> 'type' = 'win' then return public.seotda_settle(s, (v_result ->> 'seat')::integer); end if;
  s := public.seotda_event(s, jsonb_build_object('type', 'rematch', 'seats', v_result -> 'seats', 'reason', v_result -> 'reason'));
  s := s || jsonb_build_object('rematch', v_result -> 'reason',
         'alive', (select jsonb_agg((v_result -> 'seats') @> to_jsonb(i) order by i) from generate_series(0, n - 1) i),
         'hands', public.seotda_fill(n, '[]'), 'deck', public.seotda_shuffle());
  return public.seotda_start_rounds(s);
end;
$$;

-- 그 좌석이 고른 뒤: 혼자 남으면 정산, 더 고를 사람이 있으면 그 사람, 첫 바퀴가 끝났으면 둘째 장, 아니면 공개.
create or replace function public.seotda_advance(p_state jsonb, p_seat integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; v_living integer[] := public.seotda_seats_where(p_state, 'alive'); v_next integer;
begin
  if array_length(v_living, 1) = 1 then
    s := public.seotda_event(s, jsonb_build_object('type', 'uncontested', 'seat', v_living[1]));
    return public.seotda_settle(s, v_living[1]);
  end if;
  select x into v_next from unnest(public.seotda_order(s, p_seat)) with ordinality u(x, o)
   where o > 1 and public.seotda_needs_to_act(s, x) order by o limit 1;
  if v_next is not null then return s || jsonb_build_object('turn', v_next); end if;
  if (s ->> 'round')::integer = 1 then
    s := public.seotda_event(s || '{"round": 2}'::jsonb, '{"type": "secondRound"}'::jsonb);
    return public.seotda_open_round(public.seotda_deal_one(s));
  end if;
  return public.seotda_showdown(s);
end;
$$;

-- 지금 차례의 수를 둔다. 차례가 아니거나 합법이 아니면 'illegal move'(문구에 패를 싣지 않는다).
create or replace function public.seotda_apply(p_state jsonb, p_seat integer, p_move text)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; n integer := public.seotda_n(p_state); v_paid bigint; other integer;
begin
  if (p_state ->> 'turn') is null or (p_state ->> 'turn')::integer is distinct from p_seat
     or not coalesce(p_move = any(public.seotda_legal(p_state)), false) then
    raise exception 'illegal move';
  end if;
  s := s || '{"events": []}'::jsonb;
  v_paid := public.seotda_amount(s, p_move);
  s := public.seotda_put(s, 'chips', p_seat, to_jsonb(public.seotda_int(s, 'chips', p_seat) - v_paid));
  s := public.seotda_put(s, 'bets', p_seat, to_jsonb(public.seotda_int(s, 'bets', p_seat) + v_paid));
  s := public.seotda_put(s, 'roundBets', p_seat, to_jsonb(public.seotda_int(s, 'roundBets', p_seat) + v_paid));
  s := s || jsonb_build_object('pot', (s ->> 'pot')::bigint + v_paid);
  s := public.seotda_put(s, 'acted', p_seat, 'true');
  if p_move = 'die' then s := public.seotda_put(s, 'alive', p_seat, 'false'); end if;
  if p_move in ('ttadang', 'half') then
    s := public.seotda_put(s, 'raised', p_seat, 'true');
    for other in 0..n - 1 loop
      if other <> p_seat and public.seotda_flag(s, 'alive', other) then s := public.seotda_put(s, 'acted', other, 'false'); end if;
    end loop;
  end if;
  s := public.seotda_event(s, jsonb_build_object('type', 'bet', 'seat', p_seat, 'move', p_move, 'amount', v_paid));
  return public.seotda_advance(s, p_seat);
end;
$$;

-- 그 좌석이 경기에서 나간다. 이번 판에 살아 있으면 다이하고(낸 돈은 판돈에 남는다) 일어나며 판 칩은 그대로 둔다.
-- 앉지 않았거나 경기가 끝났으면 상태를 그대로 돌려준다.
create or replace function public.seotda_leave(p_state jsonb, p_seat integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; v_turn integer := (p_state ->> 'turn')::integer;
begin
  if p_seat is null or p_seat < 0 or p_seat >= public.seotda_n(p_state) or not public.seotda_flag(p_state, 'seated', p_seat)
     or v_turn is null then
    return p_state;
  end if;
  s := s || '{"events": []}'::jsonb;
  if public.seotda_flag(s, 'alive', p_seat) then
    s := public.seotda_put(public.seotda_put(s, 'alive', p_seat, 'false'), 'acted', p_seat, 'true');
    s := public.seotda_event(s, jsonb_build_object('type', 'bet', 'seat', p_seat, 'move', 'die', 'amount', 0));
  end if;
  s := public.seotda_event(public.seotda_put(s, 'seated', p_seat, 'false'), jsonb_build_object('type', 'stoodUp', 'seat', p_seat));
  if v_turn = p_seat or not public.seotda_needs_to_act(s, v_turn) or array_length(public.seotda_seats_where(s, 'alive'), 1) = 1 then
    return public.seotda_advance(s, v_turn);
  end if;
  return s;
end;
$$;

-- 첫 판을 연다. p_house는 좌석마다 집(서버 컴퓨터)인지이고, 없으면 null이다.
create or replace function public.seotda_start(p_chips jsonb, p_ante integer, p_dealer integer, p_clockwise boolean, p_house jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare n integer := jsonb_array_length(p_chips); s jsonb;
begin
  if n not between 2 and 4 or (p_house is not null and jsonb_array_length(p_house) <> n) then raise exception 'invalid start'; end if;
  s := jsonb_build_object('players', n, 'ante', p_ante, 'chips', p_chips,
         'seated', (select jsonb_agg((p_chips ->> i)::bigint >= p_ante order by i) from generate_series(0, n - 1) i),
         'dealer', p_dealer, 'clockwise', p_clockwise, 'alive', public.seotda_fill(n, 'false'), 'hands', public.seotda_fill(n, '[]'),
         'deck', '[]'::jsonb, 'pot', 0, 'bets', public.seotda_fill(n, '0'), 'roundBets', public.seotda_fill(n, '0'),
         'raised', public.seotda_fill(n, 'false'), 'acted', public.seotda_fill(n, 'false'), 'cap', 0, 'round', 1, 'turn', null,
         'handNumber', 0, 'events', '[]'::jsonb);
  if p_house is not null then s := s || jsonb_build_object('house', p_house); end if;
  return public.seotda_begin_hand(s, null);
end;
$$;

-- 모두에게 공개하는 판. 패는 공개한 showdown 사건 안에만 있고 각 좌석의 손에는 장수만 있다.
create or replace function public.seotda_view(p_state jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('players', p_state -> 'players', 'ante', p_state -> 'ante', 'chips', p_state -> 'chips',
           'seated', p_state -> 'seated', 'house', p_state -> 'house', 'dealer', p_state -> 'dealer', 'clockwise', p_state -> 'clockwise',
           'alive', p_state -> 'alive',
           'cardCounts', (select coalesce(jsonb_agg(jsonb_array_length(h) order by o), '[]'::jsonb)
                            from jsonb_array_elements(p_state -> 'hands') with ordinality e(h, o)),
           'pot', p_state -> 'pot', 'bets', p_state -> 'bets', 'roundBets', p_state -> 'roundBets', 'raised', p_state -> 'raised',
           'cap', p_state -> 'cap', 'round', p_state -> 'round', 'turn', p_state -> 'turn', 'handNumber', p_state -> 'handNumber',
           'rematch', p_state -> 'rematch'))
         || jsonb_build_object('options', public.seotda_options(p_state), 'events', coalesce(p_state -> 'events', '[]'::jsonb))
$$;

-- ── 서버 컴퓨터 ─────────────────────────────────────────────────────────────────
-- SeotdaBot의 승률 표 그대로다(두 장 190가지마다 남은 18장의 상대 두 장 153가지를 모두 센 확률, 첫 장은 둘째 장 19가지의 평균).
create table if not exists public.seotda_bot_pairs (a text not null, b text not null, equity double precision not null, primary key (a, b));
create table if not exists public.seotda_bot_first (card text primary key, equity double precision not null);
alter table public.seotda_bot_pairs enable row level security;
alter table public.seotda_bot_first enable row level security;
revoke all on public.seotda_bot_pairs from public, anon, authenticated;
revoke all on public.seotda_bot_first from public, anon, authenticated;
delete from public.seotda_bot_pairs;
delete from public.seotda_bot_first;
insert into public.seotda_bot_pairs (a, b, equity) values
  ('01-gwang', '01-hongdan', 0.9248366013071896),
  ('01-gwang', '02-yeol', 0.9248366013071896),
  ('01-gwang', '02-hongdan', 0.9248366013071896),
  ('01-gwang', '03-gwang', 0.9934640522875817),
  ('01-gwang', '03-hongdan', 0.3235294117647059),
  ('01-gwang', '04-yeol', 0.9183006535947712),
  ('01-gwang', '04-chodan', 0.9183006535947712),
  ('01-gwang', '05-yeol', 0.4934640522875817),
  ('01-gwang', '05-chodan', 0.4934640522875817),
  ('01-gwang', '06-yeol', 0.5980392156862745),
  ('01-gwang', '06-cheongdan', 0.5980392156862745),
  ('01-gwang', '07-yeol', 0.6764705882352942),
  ('01-gwang', '07-chodan', 0.6764705882352942),
  ('01-gwang', '08-gwang', 0.9934640522875817),
  ('01-gwang', '08-pi-1', 0.7679738562091504),
  ('01-gwang', '09-yeol', 0.9052287581699346),
  ('01-gwang', '09-cheongdan', 0.9052287581699346),
  ('01-gwang', '10-yeol', 0.8856209150326797),
  ('01-gwang', '10-cheongdan', 0.8856209150326797),
  ('01-hongdan', '02-yeol', 0.9117647058823529),
  ('01-hongdan', '02-hongdan', 0.9117647058823529),
  ('01-hongdan', '03-gwang', 0.3300653594771242),
  ('01-hongdan', '03-hongdan', 0.3202614379084967),
  ('01-hongdan', '04-yeol', 0.9052287581699346),
  ('01-hongdan', '04-chodan', 0.9052287581699346),
  ('01-hongdan', '05-yeol', 0.4869281045751634),
  ('01-hongdan', '05-chodan', 0.4869281045751634),
  ('01-hongdan', '06-yeol', 0.5915032679738562),
  ('01-hongdan', '06-cheongdan', 0.5915032679738562),
  ('01-hongdan', '07-yeol', 0.6699346405228758),
  ('01-hongdan', '07-chodan', 0.6699346405228758),
  ('01-hongdan', '08-gwang', 0.7679738562091504),
  ('01-hongdan', '08-pi-1', 0.7581699346405228),
  ('01-hongdan', '09-yeol', 0.8921568627450981),
  ('01-hongdan', '09-cheongdan', 0.8921568627450981),
  ('01-hongdan', '10-yeol', 0.8725490196078431),
  ('01-hongdan', '10-cheongdan', 0.8725490196078431),
  ('02-yeol', '02-hongdan', 0.9183006535947712),
  ('02-yeol', '03-gwang', 0.369281045751634),
  ('02-yeol', '03-hongdan', 0.3562091503267974),
  ('02-yeol', '04-yeol', 0.4803921568627451),
  ('02-yeol', '04-chodan', 0.4803921568627451),
  ('02-yeol', '05-yeol', 0.5392156862745098),
  ('02-yeol', '05-chodan', 0.5392156862745098),
  ('02-yeol', '06-yeol', 0.6437908496732027),
  ('02-yeol', '06-cheongdan', 0.6437908496732027),
  ('02-yeol', '07-yeol', 0.7189542483660131),
  ('02-yeol', '07-chodan', 0.7189542483660131),
  ('02-yeol', '08-gwang', 0.029411764705882353),
  ('02-yeol', '08-pi-1', 0.029411764705882353),
  ('02-yeol', '09-yeol', 0.08496732026143791),
  ('02-yeol', '09-cheongdan', 0.08496732026143791),
  ('02-yeol', '10-yeol', 0.17973856209150327),
  ('02-yeol', '10-cheongdan', 0.17973856209150327),
  ('02-hongdan', '03-gwang', 0.369281045751634),
  ('02-hongdan', '03-hongdan', 0.3562091503267974),
  ('02-hongdan', '04-yeol', 0.4803921568627451),
  ('02-hongdan', '04-chodan', 0.4803921568627451),
  ('02-hongdan', '05-yeol', 0.5392156862745098),
  ('02-hongdan', '05-chodan', 0.5392156862745098),
  ('02-hongdan', '06-yeol', 0.6437908496732027),
  ('02-hongdan', '06-cheongdan', 0.6437908496732027),
  ('02-hongdan', '07-yeol', 0.7189542483660131),
  ('02-hongdan', '07-chodan', 0.7189542483660131),
  ('02-hongdan', '08-gwang', 0.029411764705882353),
  ('02-hongdan', '08-pi-1', 0.029411764705882353),
  ('02-hongdan', '09-yeol', 0.08496732026143791),
  ('02-hongdan', '09-cheongdan', 0.08496732026143791),
  ('02-hongdan', '10-yeol', 0.17973856209150327),
  ('02-hongdan', '10-cheongdan', 0.17973856209150327),
  ('03-gwang', '03-hongdan', 0.9444444444444444),
  ('03-gwang', '04-yeol', 0.5718954248366013),
  ('03-gwang', '04-chodan', 0.5718954248366013),
  ('03-gwang', '05-yeol', 0.630718954248366),
  ('03-gwang', '05-chodan', 0.630718954248366),
  ('03-gwang', '06-yeol', 0.7320261437908496),
  ('03-gwang', '06-cheongdan', 0.7320261437908496),
  ('03-gwang', '07-yeol', 0.07516339869281045),
  ('03-gwang', '07-chodan', 0.029411764705882353),
  ('03-gwang', '08-gwang', 1),
  ('03-gwang', '08-pi-1', 0.08169934640522876),
  ('03-gwang', '09-yeol', 0.16666666666666666),
  ('03-gwang', '09-cheongdan', 0.16666666666666666),
  ('03-gwang', '10-yeol', 0.25163398692810457),
  ('03-gwang', '10-cheongdan', 0.25163398692810457),
  ('03-hongdan', '04-yeol', 0.5588235294117647),
  ('03-hongdan', '04-chodan', 0.5588235294117647),
  ('03-hongdan', '05-yeol', 0.6176470588235294),
  ('03-hongdan', '05-chodan', 0.6176470588235294),
  ('03-hongdan', '06-yeol', 0.7189542483660131),
  ('03-hongdan', '06-cheongdan', 0.7189542483660131),
  ('03-hongdan', '07-yeol', 0.029411764705882353),
  ('03-hongdan', '07-chodan', 0.029411764705882353),
  ('03-hongdan', '08-gwang', 0.08169934640522876),
  ('03-hongdan', '08-pi-1', 0.0784313725490196),
  ('03-hongdan', '09-yeol', 0.16013071895424835),
  ('03-hongdan', '09-cheongdan', 0.16013071895424835),
  ('03-hongdan', '10-yeol', 0.24509803921568626),
  ('03-hongdan', '10-cheongdan', 0.24509803921568626),
  ('04-yeol', '04-chodan', 0.934640522875817),
  ('04-yeol', '05-yeol', 0.7516339869281046),
  ('04-yeol', '05-chodan', 0.7516339869281046),
  ('04-yeol', '06-yeol', 0.8137254901960784),
  ('04-yeol', '06-cheongdan', 0.8137254901960784),
  ('04-yeol', '07-yeol', 0.09803921568627451),
  ('04-yeol', '07-chodan', 0.08496732026143791),
  ('04-yeol', '08-gwang', 0.16666666666666666),
  ('04-yeol', '08-pi-1', 0.16013071895424835),
  ('04-yeol', '09-yeol', 0.4869281045751634),
  ('04-yeol', '09-cheongdan', 0.46405228758169936),
  ('04-yeol', '10-yeol', 0.8398692810457516),
  ('04-yeol', '10-cheongdan', 0.8398692810457516),
  ('04-chodan', '05-yeol', 0.7516339869281046),
  ('04-chodan', '05-chodan', 0.7516339869281046),
  ('04-chodan', '06-yeol', 0.8137254901960784),
  ('04-chodan', '06-cheongdan', 0.8137254901960784),
  ('04-chodan', '07-yeol', 0.08496732026143791),
  ('04-chodan', '07-chodan', 0.08496732026143791),
  ('04-chodan', '08-gwang', 0.16666666666666666),
  ('04-chodan', '08-pi-1', 0.16013071895424835),
  ('04-chodan', '09-yeol', 0.46405228758169936),
  ('04-chodan', '09-cheongdan', 0.46405228758169936),
  ('04-chodan', '10-yeol', 0.8398692810457516),
  ('04-chodan', '10-cheongdan', 0.8398692810457516),
  ('05-yeol', '05-chodan', 0.9379084967320261),
  ('05-yeol', '06-yeol', 0.10457516339869281),
  ('05-yeol', '06-cheongdan', 0.10457516339869281),
  ('05-yeol', '07-yeol', 0.16666666666666666),
  ('05-yeol', '07-chodan', 0.16666666666666666),
  ('05-yeol', '08-gwang', 0.238562091503268),
  ('05-yeol', '08-pi-1', 0.23202614379084968),
  ('05-yeol', '09-yeol', 0.3006535947712418),
  ('05-yeol', '09-cheongdan', 0.3006535947712418),
  ('05-yeol', '10-yeol', 0.38235294117647056),
  ('05-yeol', '10-cheongdan', 0.38235294117647056),
  ('05-chodan', '06-yeol', 0.10457516339869281),
  ('05-chodan', '06-cheongdan', 0.10457516339869281),
  ('05-chodan', '07-yeol', 0.16666666666666666),
  ('05-chodan', '07-chodan', 0.16666666666666666),
  ('05-chodan', '08-gwang', 0.238562091503268),
  ('05-chodan', '08-pi-1', 0.23202614379084968),
  ('05-chodan', '09-yeol', 0.3006535947712418),
  ('05-chodan', '09-cheongdan', 0.3006535947712418),
  ('05-chodan', '10-yeol', 0.38235294117647056),
  ('05-chodan', '10-cheongdan', 0.38235294117647056),
  ('06-yeol', '06-cheongdan', 0.9444444444444444),
  ('06-yeol', '07-yeol', 0.24509803921568626),
  ('06-yeol', '07-chodan', 0.24509803921568626),
  ('06-yeol', '08-gwang', 0.3006535947712418),
  ('06-yeol', '08-pi-1', 0.29411764705882354),
  ('06-yeol', '09-yeol', 0.3758169934640523),
  ('06-yeol', '09-cheongdan', 0.3758169934640523),
  ('06-yeol', '10-yeol', 0.4738562091503268),
  ('06-yeol', '10-cheongdan', 0.4738562091503268),
  ('06-cheongdan', '07-yeol', 0.24509803921568626),
  ('06-cheongdan', '07-chodan', 0.24509803921568626),
  ('06-cheongdan', '08-gwang', 0.3006535947712418),
  ('06-cheongdan', '08-pi-1', 0.29411764705882354),
  ('06-cheongdan', '09-yeol', 0.3758169934640523),
  ('06-cheongdan', '09-cheongdan', 0.3758169934640523),
  ('06-cheongdan', '10-yeol', 0.4738562091503268),
  ('06-cheongdan', '10-cheongdan', 0.4738562091503268),
  ('07-yeol', '07-chodan', 0.9575163398692811),
  ('07-yeol', '08-gwang', 0.34967320261437906),
  ('07-yeol', '08-pi-1', 0.3431372549019608),
  ('07-yeol', '09-yeol', 0.4411764705882353),
  ('07-yeol', '09-cheongdan', 0.4411764705882353),
  ('07-yeol', '10-yeol', 0.5522875816993464),
  ('07-yeol', '10-cheongdan', 0.5522875816993464),
  ('07-chodan', '08-gwang', 0.34967320261437906),
  ('07-chodan', '08-pi-1', 0.3431372549019608),
  ('07-chodan', '09-yeol', 0.4411764705882353),
  ('07-chodan', '09-cheongdan', 0.4411764705882353),
  ('07-chodan', '10-yeol', 0.5522875816993464),
  ('07-chodan', '10-cheongdan', 0.5522875816993464),
  ('08-gwang', '08-pi-1', 0.9705882352941176),
  ('08-gwang', '09-yeol', 0.5392156862745098),
  ('08-gwang', '09-cheongdan', 0.5392156862745098),
  ('08-gwang', '10-yeol', 0.6503267973856209),
  ('08-gwang', '10-cheongdan', 0.6503267973856209),
  ('08-pi-1', '09-yeol', 0.5326797385620915),
  ('08-pi-1', '09-cheongdan', 0.5326797385620915),
  ('08-pi-1', '10-yeol', 0.6437908496732027),
  ('08-pi-1', '10-cheongdan', 0.6437908496732027),
  ('09-yeol', '09-cheongdan', 0.9673202614379085),
  ('09-yeol', '10-yeol', 0.7516339869281046),
  ('09-yeol', '10-cheongdan', 0.7516339869281046),
  ('09-cheongdan', '10-yeol', 0.7516339869281046),
  ('09-cheongdan', '10-cheongdan', 0.7516339869281046),
  ('10-yeol', '10-cheongdan', 0.9803921568627451);
insert into public.seotda_bot_first (card, equity) values
  ('01-gwang', 0.7793257653938769),
  ('01-hongdan', 0.7242862057103544),
  ('02-yeol', 0.46491228070175433),
  ('02-hongdan', 0.46491228070175433),
  ('03-gwang', 0.4683522531819745),
  ('03-hongdan', 0.37478500171998624),
  ('04-yeol', 0.5853113175094599),
  ('04-chodan', 0.5834193326453389),
  ('05-yeol', 0.42776057791537664),
  ('05-chodan', 0.42776057791537664),
  ('06-yeol', 0.49965600275197797),
  ('06-cheongdan', 0.49965600275197797),
  ('07-yeol', 0.3964568283453732),
  ('07-chodan', 0.39336085311317504),
  ('08-gwang', 0.4401444788441692),
  ('08-pi-1', 0.3751289989680082),
  ('09-yeol', 0.47488820089439293),
  ('09-cheongdan', 0.47368421052631576),
  ('10-yeol', 0.5730994152046783),
  ('10-cheongdan', 0.5730994152046783);

-- 컴퓨터의 굴림 [0, 1). 시험·운영 확인은 DB 설정 yacht.seotda_bot_rolls(수 배열)로 정해 둘 수 있고 앱 요청에서는 무시한다.
create or replace function public.seotda_bot_roll()
returns double precision language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.seotda_bot_rolls', true); rolls jsonb; b bytea; r bigint;
begin
  if coalesce(v, '') <> '' and session_user <> 'authenticator' then
    rolls := v::jsonb;
    if jsonb_array_length(rolls) > 0 then
      perform set_config('yacht.seotda_bot_rolls', (rolls - 0)::text, false);
      return (rolls ->> 0)::double precision;
    end if;
  end if;
  b := extensions.gen_random_bytes(4);
  r := (get_byte(b, 0)::bigint << 24) | (get_byte(b, 1)::bigint << 16) | (get_byte(b, 2)::bigint << 8) | get_byte(b, 3)::bigint;
  return (r % 10000)::double precision / 10000;
end;
$$;

create or replace function public.seotda_bot_pick(p_legal text[], p_preferred text[])
returns text language sql immutable set search_path = '' as $$
  select coalesce((select m from unnest(p_preferred) with ordinality u(m, o) where m = any(p_legal) order by o limit 1),
                  (select m from unnest(p_legal) with ordinality u(m, o) where m in ('check', 'call') order by o limit 1), 'die')
$$;

-- 그 좌석의 수. 자기 패와 공개 정보(판돈·누적 베팅·살아 있음·올린 사람)만 보고, 남의 패와 더미는 읽지 않는다.
-- 자기 패로 한 상대를 이길 확률을 상대 수만큼 거듭제곱하고, 단계(easy·normal·hard)마다 SeotdaBot과 같은 판단을 한다.
create or replace function public.seotda_bot_move(p_state jsonb, p_seat integer, p_level text)
returns text language plpgsql volatile set search_path = '' as $$
declare v_legal text[]; v_others integer; v_hand jsonb; v_eq double precision; p double precision; c bigint; v_odds double precision;
  roll double precision; roll2 double precision; guess double precision; v_raisers integer; n integer := public.seotda_n(p_state);
begin
  if (p_state ->> 'turn')::integer is distinct from p_seat then return 'die'; end if;
  v_legal := public.seotda_legal(p_state);
  select count(*) into v_others from generate_series(0, n - 1) i where i <> p_seat and public.seotda_flag(p_state, 'alive', i);
  v_hand := p_state -> 'hands' -> p_seat;
  v_eq := case jsonb_array_length(v_hand)
            when 1 then (select equity from public.seotda_bot_first where card = v_hand ->> 0)
            when 2 then (select equity from public.seotda_bot_pairs where (a = v_hand ->> 0 and b = v_hand ->> 1) or (a = v_hand ->> 1 and b = v_hand ->> 0))
          end;
  p := power(coalesce(v_eq, 0.5), greatest(1, v_others));
  c := public.seotda_amount(p_state, 'call');
  v_odds := case when c = 0 then 0 else c::double precision / ((p_state ->> 'pot')::bigint + c) end;
  -- 숨은 정보와 상관없이 늘 두 번 굴린다.
  roll := public.seotda_bot_roll();
  roll2 := public.seotda_bot_roll();
  if p_level = 'easy' then
    guess := p + (roll - 0.5) * 0.5;
    if c = 0 then
      return case when guess > 0.7 and roll2 < 0.25 then public.seotda_bot_pick(v_legal, array['ttadang', 'check'])
                  else public.seotda_bot_pick(v_legal, array['check']) end;
    end if;
    if guess < 0.15 and roll2 < 0.5 then return 'die'; end if;
    return case when guess > 0.8 and roll2 < 0.2 then public.seotda_bot_pick(v_legal, array['ttadang', 'call'])
                else public.seotda_bot_pick(v_legal, array['call']) end;
  elsif p_level = 'hard' then
    select count(*) into v_raisers from generate_series(0, n - 1) i
     where i <> p_seat and public.seotda_flag(p_state, 'alive', i) and public.seotda_flag(p_state, 'raised', i);
    p := p * power(0.8, v_raisers);
    if c = 0 then
      if p > 0.55 then
        return public.seotda_bot_pick(v_legal, array[case when p > 0.75 then 'half' else 'ttadang' end, 'ttadang', 'check']);
      end if;
      if (p_state ->> 'round')::integer = 2 and roll < 0.1 then return public.seotda_bot_pick(v_legal, array['ttadang', 'check']); end if;
      return public.seotda_bot_pick(v_legal, array['check']);
    end if;
    if p < v_odds * 0.95 then return 'die'; end if;
    if p > 0.65 then
      return public.seotda_bot_pick(v_legal, array[case when p > 0.8 then 'half' else 'ttadang' end, 'ttadang', 'call']);
    end if;
    return public.seotda_bot_pick(v_legal, array['call']);
  else
    if c = 0 then
      if p > 0.62 then
        return public.seotda_bot_pick(v_legal, array[case when p > 0.8 then 'half' else 'ttadang' end, 'ttadang', 'check']);
      end if;
      return public.seotda_bot_pick(v_legal, array['check']);
    end if;
    if p < v_odds then return 'die'; end if;
    return case when p > 0.72 then public.seotda_bot_pick(v_legal, array['ttadang', 'call'])
                else public.seotda_bot_pick(v_legal, array['call']) end;
  end if;
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname like 'seotda\_%' loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end;
$$;
