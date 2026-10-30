-- P19b 맞고 서버 판정. Swift 엔진(Packages/GameCore의 Matgo·MatgoTurn·MatgoScore·MatgoResult)을 그대로 옮긴
-- 순수 함수 묶음이다. 상태는 MatgoWire.State 모양의 jsonb이고, 손패·더미를 뺀 공개 투영은 MatgoWire.View 모양이다.
-- 두 엔진이 같은 답을 내는지는 Tools/SQLTests/matgo_vectors.json(Swift가 만든 기준 수열)을 수마다 재생해 맞춘다.
-- 목록에 패를 넣고 빼는 순서도 Swift와 같다(기준 수열이 배열 순서까지 본다). 모든 함수는 서버 안에서만 쓴다.

create extension if not exists pgcrypto with schema extensions;

-- ── 패 ──────────────────────────────────────────────────────────────────────────
-- HwatuCard.allCases 순서. 고르기 선택지·흔들기 석 장·상대 피 가져오기가 이 순서를 쓴다.
create or replace function public.matgo_card_ids()
returns text[] language sql immutable set search_path = '' as $$
  select array['01-gwang','01-hongdan','01-pi-1','01-pi-2','02-yeol','02-hongdan','02-pi-1','02-pi-2',
               '03-gwang','03-hongdan','03-pi-1','03-pi-2','04-yeol','04-chodan','04-pi-1','04-pi-2',
               '05-yeol','05-chodan','05-pi-1','05-pi-2','06-yeol','06-cheongdan','06-pi-1','06-pi-2',
               '07-yeol','07-chodan','07-pi-1','07-pi-2','08-gwang','08-yeol','08-pi-1','08-pi-2',
               '09-yeol','09-cheongdan','09-pi-1','09-pi-2','10-yeol','10-cheongdan','10-pi-1','10-pi-2',
               '11-gwang','11-ssangpi','11-pi-1','11-pi-2','12-gwang','12-yeol','12-tti','12-ssangpi']
$$;

create or replace function public.matgo_card_ord(p_id text)
returns integer language sql immutable set search_path = '' as $$
  select array_position(public.matgo_card_ids(), p_id) - 1
$$;

create or replace function public.matgo_card_month(p_id text)
returns integer language sql immutable set search_path = '' as $$
  select left(p_id, 2)::integer
$$;

create or replace function public.matgo_card_kind(p_id text)
returns text language sql immutable set search_path = '' as $$
  select case when substr(p_id, 4) = 'gwang' then 'gwang' when substr(p_id, 4) = 'yeol' then 'yeol'
              when substr(p_id, 4) = 'ssangpi' then 'ssangpi' when substr(p_id, 4) like 'pi%' then 'pi' else 'tti' end
$$;

create or replace function public.matgo_card_dan(p_id text)
returns text language sql immutable set search_path = '' as $$
  select case substr(p_id, 4) when 'hongdan' then 'hong' when 'cheongdan' then 'cheong' when 'chodan' then 'cho' end
$$;

-- ── 목록 도우미 ─────────────────────────────────────────────────────────────────
create or replace function public.matgo_arr(p jsonb)
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(e order by i), '{}'::text[]) from jsonb_array_elements_text(coalesce(p, '[]'::jsonb)) with ordinality t(e, i)
$$;

create or replace function public.matgo_ordered(p_cards text[])
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(c order by public.matgo_card_ord(c)), '{}'::text[]) from unnest(p_cards) c
$$;

create or replace function public.matgo_of_month(p_cards text[], p_month integer)
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(c order by i), '{}'::text[]) from unnest(p_cards) with ordinality t(c, i)
   where public.matgo_card_month(c) = p_month
$$;

create or replace function public.matgo_without(p_cards text[], p_remove text[])
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(c order by i), '{}'::text[]) from unnest(p_cards) with ordinality t(c, i) where not (c = any(p_remove))
$$;

create or replace function public.matgo_cards(p_state jsonb, p_key text, p_seat integer)
returns text[] language sql immutable set search_path = '' as $$
  select public.matgo_arr(p_state -> p_key -> p_seat)
$$;

create or replace function public.matgo_int(p_state jsonb, p_key text, p_seat integer)
returns integer language sql immutable set search_path = '' as $$
  select (p_state -> p_key ->> p_seat)::integer
$$;

create or replace function public.matgo_put(p_state jsonb, p_key text, p_seat integer, p_value jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_set(p_state, array[p_key, p_seat::text], p_value)
$$;

create or replace function public.matgo_event(p_state jsonb, p_event jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_set(p_state, '{events}', (p_state -> 'events') || jsonb_build_array(p_event))
$$;

-- ── 점수 ────────────────────────────────────────────────────────────────────────
-- MatgoScore.score와 같다. 국진은 p_gukjin_as_pi면 쌍피로만, 아니면 열끗으로만 센다.
create or replace function public.matgo_score(p_cards jsonb, p_gukjin_as_pi boolean)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare c text; gw integer := 0; bi boolean := false; yeol integer := 0; tti integer := 0; pic integer := 0;
  birds integer := 0; hong integer := 0; cheong integer := 0; cho integer := 0;
  g integer; y integer; t integer; p integer; god integer := 0; dan integer := 0; sets text[] := '{}';
begin
  foreach c in array public.matgo_arr(p_cards) loop
    case public.matgo_card_kind(c)
      when 'gwang' then gw := gw + 1; if c = '12-gwang' then bi := true; end if;
      when 'yeol' then
        if c = '09-yeol' and p_gukjin_as_pi then pic := pic + 2;
        else
          yeol := yeol + 1;
          if c in ('02-yeol', '04-yeol', '08-yeol') then birds := birds + 1; end if;
        end if;
      when 'tti' then
        tti := tti + 1;
        case public.matgo_card_dan(c) when 'hong' then hong := hong + 1; when 'cheong' then cheong := cheong + 1;
          when 'cho' then cho := cho + 1; else null; end case;
      when 'ssangpi' then pic := pic + 2;
      else pic := pic + 1;
    end case;
  end loop;
  g := case when gw = 3 then case when bi then 2 else 3 end when gw = 4 then 4 when gw >= 5 then 15 else 0 end;
  y := greatest(0, yeol - 4);
  t := greatest(0, tti - 4);
  p := greatest(0, pic - 9);
  if hong = 3 then dan := dan + 3; sets := sets || 'hongdan'::text; end if;
  if cheong = 3 then dan := dan + 3; sets := sets || 'cheongdan'::text; end if;
  if cho = 3 then dan := dan + 3; sets := sets || 'chodan'::text; end if;
  if birds = 3 then god := 5; sets := sets || 'godori'::text; end if;
  return jsonb_build_object('gwang', g, 'yeol', y, 'tti', t, 'pi', p, 'godori', god, 'dan', dan,
    'total', g + y + t + p + god + dan, 'gwangCount', gw, 'yeolCount', yeol, 'ttiCount', tti, 'piCount', pic,
    'sets', to_jsonb(sets));
end;
$$;

create or replace function public.matgo_seat_score(p_state jsonb, p_seat integer)
returns jsonb language sql immutable set search_path = '' as $$
  select public.matgo_score(p_state -> 'captured' -> p_seat, (p_state -> 'gukjinAsPi' ->> p_seat)::boolean)
$$;

-- ── 나누기 ──────────────────────────────────────────────────────────────────────
-- 주어진 좌석 순서대로 손패에 같은 월 넉 장이 있는 사람을 찾는다(월이 여럿이면 낮은 월).
create or replace function public.matgo_chongtong_phase(p_state jsonb, p_seats integer[])
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s integer; m integer;
begin
  foreach s in array p_seats loop
    for m in 1..12 loop
      if cardinality(public.matgo_of_month(public.matgo_cards(p_state, 'hands', s), m)) = 4 then
        return jsonb_build_object('type', 'chongtong', 'seat', s, 'month', m);
      end if;
    end loop;
  end loop;
  return null;
end;
$$;

-- 선에게 앞 10장, 상대에게 다음 10장, 바닥 8장, 나머지는 더미다. 바닥에 같은 월 넉 장이면 null(다시 섞는다).
create or replace function public.matgo_deal(p_order jsonb, p_dealer integer, p_nagari integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare o text[] := public.matgo_arr(p_order); s jsonb; ph jsonb;
begin
  if cardinality(o) <> 48 or (select count(distinct c) from unnest(o) c where public.matgo_card_ord(c) is not null) <> 48 then
    raise exception 'invalid deck';
  end if;
  if exists (select 1 from unnest(o[21:28]) c group by public.matgo_card_month(c) having count(*) = 4) then return null; end if;
  s := jsonb_build_object('dealer', p_dealer, 'turn', p_dealer,
    'hands', case when p_dealer = 0 then jsonb_build_array(to_jsonb(o[1:10]), to_jsonb(o[11:20]))
                  else jsonb_build_array(to_jsonb(o[11:20]), to_jsonb(o[1:10])) end,
    'floor', to_jsonb(o[21:28]), 'deck', to_jsonb(o[29:48]), 'captured', '[[],[]]'::jsonb,
    'gukjinAsPi', '[false,false]'::jsonb, 'phase', '{"type":"play"}'::jsonb, 'goCount', '[0,0]'::jsonb,
    'goScore', '[0,0]'::jsonb, 'shakes', '[0,0]'::jsonb, 'bombs', '[0,0]'::jsonb, 'drawOnly', '[0,0]'::jsonb,
    'ppeok', '[]'::jsonb, 'shown', '[[],[]]'::jsonb, 'nagari', p_nagari, 'events', '[]'::jsonb);
  ph := public.matgo_chongtong_phase(s, array[p_dealer, 1 - p_dealer]);
  if ph is not null then s := s || jsonb_build_object('phase', ph); end if;
  return s;
end;
$$;

-- 서버의 암호학적 난수로 치우침 없이 섞는다. 시험·운영 확인은 DB 설정 yacht.matgo_decks(48장 순서의 JSON 배열들)로
-- 정해 둔 순서를 차례로 넣을 수 있고, 앱 요청(session_user = authenticator)에서는 그 설정을 무시한다.
create or replace function public.matgo_shuffle()
returns jsonb language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.matgo_decks', true); decks jsonb; cards text[] := public.matgo_card_ids();
  i integer; j integer; tmp text; b bytea; r bigint; lim bigint;
begin
  if coalesce(v, '') <> '' and session_user <> 'authenticator' then
    decks := v::jsonb;
    if jsonb_array_length(decks) > 0 then
      perform set_config('yacht.matgo_decks', (decks - 0)::text, false);
      return decks -> 0;
    end if;
  end if;
  for i in reverse 47..1 loop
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

create or replace function public.matgo_new_deal(p_dealer integer, p_nagari integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb; tries integer := 0;
begin
  loop
    s := public.matgo_deal(public.matgo_shuffle(), p_dealer, p_nagari);
    exit when s is not null;
    tries := tries + 1;
    if tries > 100 then raise exception 'cannot deal'; end if;
  end loop;
  return s;
end;
$$;

-- ── 차례와 합법 수 ──────────────────────────────────────────────────────────────
create or replace function public.matgo_current_seat(p_state jsonb)
returns integer language sql immutable set search_path = '' as $$
  select case p_state -> 'phase' ->> 'type' when 'play' then (p_state ->> 'turn')::integer when 'finished' then null
              else (p_state -> 'phase' ->> 'seat')::integer end
$$;

-- Matgo.legalMoves와 같은 순서다.
create or replace function public.matgo_legal(p_state jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare seat integer := (p_state ->> 'turn')::integer; hand text[]; fl text[]; c text; m integer; out jsonb := '[]';
begin
  case p_state -> 'phase' ->> 'type'
    when 'chongtong' then return '[{"type":"chongtong","win":true},{"type":"chongtong","win":false}]';
    when 'chooseFloor' then
      return coalesce((select jsonb_agg(jsonb_build_object('type', 'choose', 'card', e) order by i)
                         from jsonb_array_elements(p_state -> 'phase' -> 'options') with ordinality t(e, i)), '[]');
    when 'gukjin' then return '[{"type":"gukjin","asPi":false},{"type":"gukjin","asPi":true}]';
    when 'goStop' then return '[{"type":"go"},{"type":"stop"}]';
    when 'finished' then return '[]';
    else null;
  end case;
  if public.matgo_int(p_state, 'drawOnly', seat) > 0 then return '[{"type":"flip"}]'; end if;
  hand := public.matgo_cards(p_state, 'hands', seat);
  fl := public.matgo_arr(p_state -> 'floor');
  foreach c in array hand loop
    out := out || jsonb_build_array(jsonb_build_object('type', 'play', 'card', c, 'shake', false));
    if cardinality(public.matgo_of_month(hand, public.matgo_card_month(c))) >= 3
       and cardinality(public.matgo_of_month(fl, public.matgo_card_month(c))) = 0 then
      out := out || jsonb_build_array(jsonb_build_object('type', 'play', 'card', c, 'shake', true));
    end if;
  end loop;
  for m in select distinct public.matgo_card_month(x) from unnest(hand) x order by 1 loop
    if cardinality(public.matgo_of_month(hand, m)) = 3 and cardinality(public.matgo_of_month(fl, m)) = 1 then
      out := out || jsonb_build_array(jsonb_build_object('type', 'bomb', 'month', m));
    end if;
  end loop;
  return out;
end;
$$;

-- ── 한 차례(MatgoTurn) ──────────────────────────────────────────────────────────
-- 차례 중간 값(pending)은 상태의 'pending' 열쇠에 두고 바로 고친다. Swift의 지역 변수 p와 같은 때에 같은 값이다.

-- 같은 월 두 장의 종류·단이 같으면 어느 쪽을 가져와도 같으므로 묻지 않는다.
create or replace function public.matgo_needs_choice(p_cards text[])
returns boolean language sql immutable set search_path = '' as $$
  select public.matgo_card_kind(p_cards[1]) <> public.matgo_card_kind(p_cards[2])
      or public.matgo_card_dan(p_cards[1]) is distinct from public.matgo_card_dan(p_cards[2])
      or (p_cards[1] = '09-yeol') <> (p_cards[2] = '09-yeol')
$$;

-- 바닥에 있는 것은 바닥에서 빼고 모두 지금 차례의 먹은 패로 옮긴다.
create or replace function public.matgo_capture(p_state jsonb, p_cards text[])
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb := p_state; seat integer := (p_state ->> 'turn')::integer;
begin
  s := s || jsonb_build_object('floor', to_jsonb(public.matgo_without(public.matgo_arr(s -> 'floor'), p_cards)));
  s := public.matgo_put(s, 'captured', seat, to_jsonb(public.matgo_cards(s, 'captured', seat) || p_cards));
  s := public.matgo_event(s, jsonb_build_object('type', 'captured', 'seat', seat, 'cards', to_jsonb(p_cards)));
  if '09-yeol' = any(p_cards) then s := jsonb_set(s, '{pending,tookGukjin}', 'true'); end if;
  return s;
end;
$$;

create or replace function public.matgo_add_steal(p_state jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_set(p_state, '{pending,steals}', to_jsonb((p_state -> 'pending' ->> 'steals')::integer + 1))
$$;

-- 상대의 먹은 패에서 일반 피, 없으면 쌍피, 없으면 쌍피로 쓴 국진을 한 장 가져온다(같은 종류는 패 순서가 앞선 것).
create or replace function public.matgo_steal_pi(p_state jsonb, p_seat integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare s jsonb := p_state; f integer := 1 - p_seat; theirs text[] := public.matgo_cards(p_state, 'captured', 1 - p_seat); pick text;
begin
  select c into pick from unnest(theirs) c where public.matgo_card_kind(c) = 'pi' order by public.matgo_card_ord(c) limit 1;
  if pick is null then
    select c into pick from unnest(theirs) c where public.matgo_card_kind(c) = 'ssangpi' order by public.matgo_card_ord(c) limit 1;
  end if;
  if pick is null and (s -> 'gukjinAsPi' ->> f)::boolean and '09-yeol' = any(theirs) then pick := '09-yeol'; end if;
  if pick is null then return s; end if;
  s := public.matgo_put(s, 'captured', f, to_jsonb(public.matgo_without(theirs, array[pick])));
  s := public.matgo_put(s, 'captured', p_seat, to_jsonb(public.matgo_cards(s, 'captured', p_seat) || pick));
  if pick = '09-yeol' then s := public.matgo_put(s, 'gukjinAsPi', p_seat, 'true'); end if;
  return public.matgo_event(s, jsonb_build_object('type', 'stolePi', 'from', f, 'card', pick));
end;
$$;

-- 아무도 스톱하지 못했다. 같은 선이 다시 섞어 나누고 다음 판은 2배(8배에서 멈춤)다.
create or replace function public.matgo_nagari(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare multiplier integer := least((p_state ->> 'nagari')::integer * 2, 8); events jsonb; s jsonb;
begin
  events := (p_state -> 'events') || jsonb_build_array(jsonb_build_object('type', 'nagari', 'multiplier', multiplier));
  s := public.matgo_new_deal((p_state ->> 'dealer')::integer, multiplier);
  return s || jsonb_build_object('events', events);
end;
$$;

create or replace function public.matgo_next_turn(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
begin
  if jsonb_array_length(p_state -> 'deck') = 0 then return public.matgo_nagari(p_state); end if;
  return p_state || jsonb_build_object('turn', 1 - (p_state ->> 'turn')::integer, 'phase', '{"type":"play"}'::jsonb);
end;
$$;

create or replace function public.matgo_check_score(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare seat integer := (p_state ->> 'turn')::integer; score integer := (public.matgo_seat_score(p_state, seat) ->> 'total')::integer;
begin
  if score >= 7 and (public.matgo_int(p_state, 'goCount', seat) = 0 or score > public.matgo_int(p_state, 'goScore', seat)) then
    return p_state || jsonb_build_object('phase', case when jsonb_array_length(p_state -> 'deck') = 0
      then jsonb_build_object('type', 'finished', 'winner', seat, 'chongtong', false)
      else jsonb_build_object('type', 'goStop', 'seat', seat) end);
  end if;
  return public.matgo_next_turn(p_state);
end;
$$;

-- 쓸과 상대 피를 처리하고 국진·고/스톱을 묻는다.
create or replace function public.matgo_finish(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; p jsonb := p_state -> 'pending'; seat integer := (p_state ->> 'turn')::integer; steals integer; i integer;
begin
  if p is null then return s; end if;
  steals := (p ->> 'steals')::integer;
  if jsonb_array_length(s -> 'floor') = 0 and jsonb_array_length(s -> 'deck') > 0 then
    steals := steals + 1;
    s := public.matgo_event(s, jsonb_build_object('type', 'sseul', 'seat', seat));
  end if;
  for i in 1..steals loop s := public.matgo_steal_pi(s, seat); end loop;
  s := s - 'pending';
  if (p ->> 'tookGukjin')::boolean then
    return s || jsonb_build_object('phase', jsonb_build_object('type', 'gukjin', 'seat', seat));
  end if;
  return public.matgo_check_score(s);
end;
$$;

-- 더미 맨 위를 뒤집어 처리한다.
create or replace function public.matgo_flip(p_state jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; p jsonb := p_state -> 'pending'; seat integer := (p_state ->> 'turn')::integer;
  deck text[] := public.matgo_arr(p_state -> 'deck'); drawn text; played text; target text; k integer; mo integer; matches text[];
begin
  if p is null or cardinality(deck) = 0 then return s; end if;
  drawn := deck[1];
  mo := public.matgo_card_month(drawn);
  s := s || jsonb_build_object('deck', to_jsonb(deck[2:]));
  s := public.matgo_event(s, jsonb_build_object('type', 'flipped', 'seat', seat, 'card', drawn));
  played := p ->> 'played';
  k := (p ->> 'floorMatches')::integer;
  if played is not null and k is not null and mo = public.matgo_card_month(played) then
    s := jsonb_set(s, '{pending}', (p - 'played' - 'floorMatches' - 'target'));
    if k = 0 then
      s := public.matgo_capture(s, array[played, drawn]);
      s := public.matgo_add_steal(s);
      s := public.matgo_event(s, jsonb_build_object('type', 'jjok', 'seat', seat));
    elsif k = 1 then
      s := s || jsonb_build_object('floor', to_jsonb(public.matgo_arr(s -> 'floor') || array[played, drawn]),
                                   'ppeok', (s -> 'ppeok') || to_jsonb(mo));
      s := public.matgo_event(s, jsonb_build_object('type', 'ppeok', 'seat', seat, 'month', mo));
    else
      s := public.matgo_capture(s, public.matgo_of_month(public.matgo_arr(s -> 'floor'), mo) || array[played, drawn]);
      s := public.matgo_add_steal(s);
      s := public.matgo_event(s, jsonb_build_object('type', 'ttadak', 'seat', seat));
    end if;
    return public.matgo_finish(s);
  end if;
  if played is not null then
    target := p ->> 'target';
    if target is not null then
      s := public.matgo_capture(s, array[played, target]);
    else
      s := s || jsonb_build_object('floor', to_jsonb(public.matgo_arr(s -> 'floor') || played));
    end if;
    s := jsonb_set(s, '{pending}', ((s -> 'pending') - 'played' - 'floorMatches' - 'target'));
  end if;
  matches := public.matgo_ordered(public.matgo_of_month(public.matgo_arr(s -> 'floor'), mo));
  if cardinality(matches) = 0 then
    s := s || jsonb_build_object('floor', to_jsonb(public.matgo_arr(s -> 'floor') || drawn));
  elsif cardinality(matches) = 1 then
    s := public.matgo_capture(s, array[drawn, matches[1]]);
  elsif cardinality(matches) = 2 then
    if public.matgo_needs_choice(matches) then
      s := jsonb_set(s, '{pending}', (s -> 'pending') || jsonb_build_object('stage', 'flipped', 'flipped', drawn));
      return s || jsonb_build_object('phase',
        jsonb_build_object('type', 'chooseFloor', 'seat', seat, 'played', drawn, 'options', to_jsonb(matches)));
    end if;
    s := public.matgo_capture(s, array[drawn, matches[1]]);
  else
    s := public.matgo_capture(s, matches || drawn);
    if (s -> 'ppeok') @> to_jsonb(mo) then
      s := s || jsonb_build_object('ppeok', coalesce((select jsonb_agg(e) from jsonb_array_elements(s -> 'ppeok') e
                                                      where e <> to_jsonb(mo)), '[]'::jsonb));
      s := public.matgo_add_steal(s);
    end if;
  end if;
  return public.matgo_finish(s);
end;
$$;

create or replace function public.matgo_play(p_state jsonb, p_card text, p_shake boolean)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; seat integer := (p_state ->> 'turn')::integer; mo integer := public.matgo_card_month(p_card);
  hand text[] := public.matgo_cards(p_state, 'hands', (p_state ->> 'turn')::integer); cards text[]; matches text[];
begin
  if p_shake then
    cards := public.matgo_ordered(public.matgo_of_month(hand, mo));
    s := public.matgo_put(s, 'shown', seat, to_jsonb(public.matgo_cards(s, 'shown', seat) || cards));
    s := public.matgo_put(s, 'shakes', seat, to_jsonb(public.matgo_int(s, 'shakes', seat) + 1));
    s := public.matgo_event(s, jsonb_build_object('type', 'shake', 'seat', seat, 'cards', to_jsonb(cards)));
  end if;
  s := public.matgo_put(s, 'hands', seat, to_jsonb(public.matgo_without(hand, array[p_card])));
  s := public.matgo_event(s, jsonb_build_object('type', 'played', 'seat', seat, 'cards', jsonb_build_array(p_card)));
  s := s || jsonb_build_object('pending', jsonb_build_object('stage', 'played', 'played', p_card, 'steals', 0, 'tookGukjin', false));
  matches := public.matgo_ordered(public.matgo_of_month(public.matgo_arr(s -> 'floor'), mo));
  if cardinality(matches) = 0 then
    s := jsonb_set(s, '{pending,floorMatches}', '0');
  elsif cardinality(matches) = 1 then
    s := jsonb_set(s, '{pending}', (s -> 'pending') || jsonb_build_object('floorMatches', 1, 'target', matches[1]));
  elsif cardinality(matches) = 2 then
    s := jsonb_set(s, '{pending,floorMatches}', '2');
    if public.matgo_needs_choice(matches) then
      return s || jsonb_build_object('phase',
        jsonb_build_object('type', 'chooseFloor', 'seat', seat, 'played', p_card, 'options', to_jsonb(matches)));
    end if;
    s := jsonb_set(s, '{pending,target}', to_jsonb(matches[1]));
  else
    -- 바닥 석 장: 넉 장을 모두 가져온다. 뻑으로 묶인 석 장이면 상대 피 한 장.
    s := jsonb_set(s, '{pending}', (s -> 'pending') - 'played');
    s := public.matgo_capture(s, matches || p_card);
    if (s -> 'ppeok') @> to_jsonb(mo) then
      s := s || jsonb_build_object('ppeok', coalesce((select jsonb_agg(e) from jsonb_array_elements(s -> 'ppeok') e
                                                      where e <> to_jsonb(mo)), '[]'::jsonb));
      s := public.matgo_add_steal(s);
    end if;
  end if;
  return public.matgo_flip(s);
end;
$$;

create or replace function public.matgo_bomb(p_state jsonb, p_month integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; seat integer := (p_state ->> 'turn')::integer;
  hand text[] := public.matgo_cards(p_state, 'hands', (p_state ->> 'turn')::integer); mine text[];
begin
  mine := public.matgo_of_month(hand, p_month);
  s := public.matgo_put(s, 'hands', seat, to_jsonb(public.matgo_without(hand, mine)));
  s := public.matgo_event(s, jsonb_build_object('type', 'played', 'seat', seat, 'cards', to_jsonb(mine)));
  s := public.matgo_event(s, jsonb_build_object('type', 'bomb', 'seat', seat, 'month', p_month));
  s := s || jsonb_build_object('pending', jsonb_build_object('stage', 'played', 'steals', 0, 'tookGukjin', false));
  s := public.matgo_capture(s, mine || public.matgo_of_month(public.matgo_arr(s -> 'floor'), p_month));
  s := public.matgo_add_steal(s);
  s := public.matgo_put(s, 'bombs', seat, to_jsonb(public.matgo_int(s, 'bombs', seat) + 1));
  s := public.matgo_put(s, 'drawOnly', seat, to_jsonb(public.matgo_int(s, 'drawOnly', seat) + 2));
  return public.matgo_flip(s);
end;
$$;

-- ── 결과 ────────────────────────────────────────────────────────────────────────
-- seat이 지금 스톱하면 받을 결과(Matgo.stopPreview). points = (base + goAdd) × goMultiplier × 2^배수 × nagari.
create or replace function public.matgo_stop_preview(p_state jsonb, p_seat integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare mine jsonb := public.matgo_seat_score(p_state, p_seat); theirs jsonb := public.matgo_seat_score(p_state, 1 - p_seat);
  mult text[] := '{}'; i integer; go integer := public.matgo_int(p_state, 'goCount', p_seat); base integer; go_add integer; go_mult integer;
  nagari integer := (p_state ->> 'nagari')::integer;
begin
  if (mine ->> 'pi')::integer > 0 and (theirs ->> 'piCount')::integer <= 7 then mult := mult || 'piBak'::text; end if;
  if (mine ->> 'gwang')::integer > 0 and (theirs ->> 'gwangCount')::integer = 0 then mult := mult || 'gwangBak'::text; end if;
  if (mine ->> 'yeolCount')::integer >= 7 then mult := mult || 'meongTta'::text; end if;
  for i in 1..public.matgo_int(p_state, 'shakes', p_seat) loop mult := mult || 'shake'::text; end loop;
  for i in 1..public.matgo_int(p_state, 'bombs', p_seat) loop mult := mult || 'bomb'::text; end loop;
  if public.matgo_int(p_state, 'goCount', 1 - p_seat) > 0 then mult := mult || 'goBak'::text; end if;
  base := (mine ->> 'total')::integer;
  go_add := least(go, 2);
  go_mult := case when go >= 3 then 1 << (go - 2) else 1 end;
  return jsonb_build_object('winner', p_seat, 'base', base, 'goAdd', go_add, 'goMultiplier', go_mult,
    'multipliers', to_jsonb(mult), 'nagari', nagari, 'chongtong', false,
    'points', (base + go_add) * go_mult * (1 << cardinality(mult)) * nagari);
end;
$$;

create or replace function public.matgo_result(p_state jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare ph jsonb := p_state -> 'phase'; nagari integer := (p_state ->> 'nagari')::integer;
begin
  if ph ->> 'type' <> 'finished' then return null; end if;
  if (ph ->> 'chongtong')::boolean then
    return jsonb_build_object('winner', (ph ->> 'winner')::integer, 'base', 10, 'goAdd', 0, 'goMultiplier', 1,
      'multipliers', '[]'::jsonb, 'nagari', nagari, 'chongtong', true, 'points', 10 * nagari);
  end if;
  return public.matgo_stop_preview(p_state, (ph ->> 'winner')::integer);
end;
$$;

-- ── 수 적용 ─────────────────────────────────────────────────────────────────────
-- 차례 좌석이 아니거나 합법 수가 아니면 'illegal move'(오류에 패 이름을 넣지 않는다). 끝나면 result를 채운다.
create or replace function public.matgo_apply(p_state jsonb, p_seat integer, p_move jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; mv jsonb := jsonb_strip_nulls(p_move); ph jsonb := p_state -> 'phase'; seat integer; p jsonb;
  card text := mv ->> 'card'; flipped text;
begin
  if public.matgo_current_seat(s) is distinct from p_seat
     or not exists (select 1 from jsonb_array_elements(public.matgo_legal(s)) e where e = mv) then
    raise exception 'illegal move';
  end if;
  s := s || '{"events":[]}'::jsonb;
  case mv ->> 'type'
    when 'chongtong' then
      seat := (ph ->> 'seat')::integer;
      if (mv ->> 'win')::boolean then
        s := s || jsonb_build_object('phase', jsonb_build_object('type', 'finished', 'winner', seat, 'chongtong', true));
      else
        s := s || jsonb_build_object('turn', s -> 'dealer', 'phase', coalesce(
          case when seat = (s ->> 'dealer')::integer
               then public.matgo_chongtong_phase(s, array[1 - (s ->> 'dealer')::integer]) end, '{"type":"play"}'::jsonb));
      end if;
    when 'play' then s := public.matgo_play(s, card, (mv ->> 'shake')::boolean);
    when 'bomb' then s := public.matgo_bomb(s, (mv ->> 'month')::integer);
    when 'flip' then
      seat := (s ->> 'turn')::integer;
      s := public.matgo_put(s, 'drawOnly', seat, to_jsonb(public.matgo_int(s, 'drawOnly', seat) - 1));
      s := s || jsonb_build_object('pending', jsonb_build_object('stage', 'played', 'steals', 0, 'tookGukjin', false));
      s := public.matgo_flip(s);
    when 'choose' then
      p := s -> 'pending';
      s := s || '{"phase":{"type":"play"}}'::jsonb;
      if p ->> 'stage' = 'played' then
        s := jsonb_set(s, '{pending,target}', to_jsonb(card));
        s := public.matgo_flip(s);
      elsif p ->> 'flipped' is not null then
        flipped := p ->> 'flipped';
        s := jsonb_set(s, '{pending}', (p - 'flipped') || '{"stage":"played"}'::jsonb);
        s := public.matgo_capture(s, array[flipped, card]);
        s := public.matgo_finish(s);
      end if;
    when 'gukjin' then
      seat := (ph ->> 'seat')::integer;
      s := public.matgo_put(s, 'gukjinAsPi', seat, to_jsonb((mv ->> 'asPi')::boolean));
      s := public.matgo_check_score(s);
    when 'go' then
      seat := (s ->> 'turn')::integer;
      s := public.matgo_put(s, 'goCount', seat, to_jsonb(public.matgo_int(s, 'goCount', seat) + 1));
      s := public.matgo_put(s, 'goScore', seat, public.matgo_seat_score(s, seat) -> 'total');
      s := public.matgo_event(s, jsonb_build_object('type', 'go', 'seat', seat, 'count', public.matgo_int(s, 'goCount', seat)));
      s := public.matgo_next_turn(s);
    when 'stop' then
      s := s || jsonb_build_object('phase', jsonb_build_object('type', 'finished', 'winner', (s ->> 'turn')::integer, 'chongtong', false));
  end case;
  if s -> 'phase' ->> 'type' = 'finished' then s := s || jsonb_build_object('result', public.matgo_result(s)); end if;
  return s;
end;
$$;

-- 두 앱이 함께 보는 공개 투영(MatgoWire.view). 손패는 장수만, 더미는 남은 장수만, 총통 물음의 월은 없다.
create or replace function public.matgo_view(p_state jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select (p_state - 'hands' - 'deck' - 'pending')
    || jsonb_build_object('handCounts', jsonb_build_array(jsonb_array_length(p_state -> 'hands' -> 0), jsonb_array_length(p_state -> 'hands' -> 1)),
                          'deckCount', jsonb_array_length(p_state -> 'deck'),
                          'phase', case when p_state -> 'phase' ->> 'type' = 'chongtong' then (p_state -> 'phase') - 'month'
                                        else p_state -> 'phase' end)
$$;

-- 시간 초과로 서버가 대신 두는 수: 손패 가운데 판정 순서상 가장 앞 패를 흔들지 않고 내고, 폭탄 뒤 차례는 뒤집기,
-- 바닥 고르기는 첫 선택지, 국진은 열끗, 고/스톱은 스톱, 총통은 계속이다.
create or replace function public.matgo_default_move(p_state jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare seat integer := (p_state ->> 'turn')::integer;
begin
  case p_state -> 'phase' ->> 'type'
    when 'chongtong' then return '{"type":"chongtong","win":false}';
    when 'chooseFloor' then return jsonb_build_object('type', 'choose', 'card', p_state -> 'phase' -> 'options' -> 0);
    when 'gukjin' then return '{"type":"gukjin","asPi":false}';
    when 'goStop' then return '{"type":"stop"}';
    when 'play' then
      if public.matgo_int(p_state, 'drawOnly', seat) > 0 then return '{"type":"flip"}'; end if;
      return jsonb_build_object('type', 'play', 'shake', false, 'card',
        (public.matgo_ordered(public.matgo_cards(p_state, 'hands', seat)))[1]);
    else return null;
  end case;
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname like 'matgo\_%' and p.proname not in ('matgo_hand', 'matgo_move') loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end;
$$;
