-- P22a 돈 규칙. 보유금 기준을 한 판에서 잃을 수 있는 가장 큰 돈으로 올리고(1부), 대기 방에서 기준보다 적은 사람을 까닭과 함께
-- 빼며(2부), 나간 사람이 그 판의 최대 금액을 내게 하고(3부), 판 멤버가 서로의 보유금을 읽게 한다(4부).
-- 설계: docs/superpowers/specs/2026-11-10-p22-money-rules-emoji-missions-design.md 1–4절.
-- 바꾸는 함수는 가장 마지막 정의(20261104·20261107·20261110·20261111·20261114) 위에서 필요한 줄만 고친다.

-- ── 1부: 보유금 기준 ────────────────────────────────────────────────────────────
-- 기준은 한 판에서 잃을 수 있는 가장 큰 돈이다: 맞고 점당 × 100, 섯다 판돈 × 50, 그 밖은 판돈 그대로.
-- 이 함수를 쓰는 set_ready·lobby_rooms·matgo_room_check·seotda_room_check·matgo_start_room·seotda_start_room·snakes_start_room의
-- 기준이 함께 바뀌고, 맞고·섯다의 묶음(min(쓸 수 있는 돈, 최대 금액))은 늘 최대 금액이 된다.
create or replace function public.stake_minimum(p_game text, p_stake integer)
returns bigint language sql immutable set search_path = '' as $$
  select case when p_game = 'matgo' then p_stake::bigint * 100 when p_game = 'seotda' then p_stake::bigint * 50 else p_stake::bigint end
$$;
revoke execute on function public.stake_minimum(text, integer) from public, anon, authenticated;

-- 모든 게임에서 쓸 수 있는 돈이 기준보다 적으면 방을 만들지 못한다. 규칙 버전 거절(예전 앱)이 먼저다.
create or replace function public.create_room(p_game text, p_title text, p_stake integer, p_capacity smallint, p_password text default null,
                                              p_rules_versions jsonb default null, p_snakes_map text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_room_player(); v_id uuid; v_salt text; v_title text := btrim(coalesce(p_title, ''));
begin
  if p_game not in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes') then raise exception 'invalid game'; end if;
  if char_length(v_title) not between 1 and 20 then raise exception 'invalid title'; end if;
  if p_stake is null or not public.stake_allowed(p_game, p_stake) then raise exception 'invalid stake'; end if;
  if p_capacity is null or not (p_capacity = 2 or (p_game = 'yacht' and p_capacity between 3 and 4)
                                or (p_game in ('omok', 'alkkagi', 'archery') and p_capacity = 4)
                                or (p_game in ('seotda', 'snakes') and p_capacity between 3 and 4)) then
    raise exception 'invalid capacity';
  end if;
  if p_game = 'snakes' and (p_snakes_map is null or p_snakes_map not in ('gym', 'ice', 'pool', 'workshop', 'moon', 'random')) then
    raise exception 'invalid map';
  end if;
  if p_password is not null and p_password !~ '^[0-9]{4,8}$' then raise exception 'invalid password'; end if;
  perform public.matgo_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.seotda_room_check(p_game, p_stake, v_uid, p_rules_versions);
  perform public.snakes_room_check(p_game, p_rules_versions);
  if coalesce((select balance from public.wallets where uid = v_uid), 0) < public.stake_minimum(p_game, p_stake) then
    raise exception 'insufficient funds';
  end if;
  perform public.room_leave_others(v_uid, null);
  if p_password is not null then v_salt := gen_random_uuid()::text; end if;
  insert into public.rooms(game, title, capacity, stake, password_salt, password_hash, host_uid, snakes_map)
  values (p_game, v_title, p_capacity, p_stake, v_salt,
          case when p_password is null then null else public.room_password_hash(v_salt, p_password) end, v_uid,
          case when p_game = 'snakes' then p_snakes_map end)
  returning id into v_id;
  insert into public.room_seats(room_id, seat, uid, rules_version)
  values (v_id, 0, v_uid, public.room_rules_version(p_rules_versions, p_game));
  return v_id;
end;
$$;
revoke execute on function public.create_room(text, text, integer, smallint, text, jsonb, text) from public, anon;
grant execute on function public.create_room(text, text, integer, smallint, text, jsonb, text) to authenticated;

-- 앉을 때도 모든 게임에서 기준을 본다. 이미 앉은 사람이 다시 들어오는 갈래는 보지 않는다(모자라면 2부의 추방이 다룬다).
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
  perform public.snakes_room_check(r.game, p_rules_versions);
  if coalesce((select balance from public.wallets where uid = p_uid), 0) < public.stake_minimum(r.game, r.stake) then
    raise exception 'insufficient funds';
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

-- ── 2부: 추방과 이유 알림 ───────────────────────────────────────────────────────
-- 방에서 빠진 까닭을 그 사람의 앱이 한 번 읽어 팝업으로 보인다. 방이 지워진 뒤에도 남도록 방의 제목·게임·판돈을 함께 적는다.
-- 표는 앱에 닫혀 있고 take_room_notice()만 자기 것을 읽어 지운다.
create table public.room_notices (
  id bigint generated always as identity primary key,
  uid uuid not null references public.accounts(uid) on delete cascade,
  room_id uuid,
  reason text not null,
  game text,
  title text,
  stake integer,
  required bigint,
  balance bigint,
  created_at timestamptz not null default now()
);
create index room_notices_uid on public.room_notices(uid, id desc);
alter table public.room_notices enable row level security;
revoke all on public.room_notices from public, anon, authenticated;

-- 대기 중인 방(판·토너먼트·컴퓨터 판이 돌고 있지 않은 방)에서 쓸 수 있는 돈이 그 방의 기준보다 적은 사람을 알림 한 줄과 함께 뺀다.
-- 그 사람의 돈이 이 방의 판이나 토너먼트에 아직 묶여 있으면(정산 대기) 건너뛴다: 이긴 사람이 받을 돈 때문에 빠지면 안 되므로
-- 정산이 끝난 뒤의 훑기가 본다. 컴퓨터 좌석은 보지 않고, 방장이 빠지면 room_remove_seat가 다음 좌석을 방장으로 삼는다.
create or replace function public.room_enforce_funds(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v record; v_need bigint;
begin
  select * into r from public.rooms where id = p_room for update;
  if r.id is null or r.status <> 'waiting' or r.current_match is not null or r.current_tournament is not null then return; end if;
  v_need := public.stake_minimum(r.game, r.stake);
  for v in select s.uid, coalesce(w.balance, 0) as balance
             from public.room_seats s left join public.wallets w on w.uid = s.uid
            where s.room_id = p_room and s.uid is not null and coalesce(w.balance, 0) < v_need
              and not exists (select 1 from public.stake_holds h join public.matches m on m.id = h.match_id
                               where m.room_id = p_room and h.uid = s.uid)
              and not exists (select 1 from public.tournament_holds h join public.tournaments t on t.id = h.tournament_id
                               where t.room_id = p_room and h.uid = s.uid)
            order by s.seat loop
    insert into public.room_notices(uid, room_id, reason, game, title, stake, required, balance)
    values (v.uid, p_room, 'funds', r.game, r.title, r.stake, v_need, v.balance);
    perform public.room_remove_seat(p_room, v.uid);
  end loop;
end;
$$;
revoke execute on function public.room_enforce_funds(uuid) from public, anon, authenticated;

-- 부른 사람의 가장 새 알림을 돌려주고 그 사람의 알림을 모두 지운다. 없으면 null이다.
create or replace function public.take_room_notice()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select jsonb_build_object('reason', n.reason, 'game', n.game, 'title', n.title, 'stake', n.stake,
                            'required', n.required, 'balance', n.balance)
    into v from public.room_notices n where n.uid = v_uid order by n.id desc limit 1;
  delete from public.room_notices where uid = v_uid;
  return v;
end;
$$;
revoke execute on function public.take_room_notice() from public, anon;
grant execute on function public.take_room_notice() to authenticated;

-- 판돈이 바뀌면 모두가 바뀐 판돈을 보고 다시 준비하도록 준비를 풀고, 새 기준보다 적은 손님을 뺀다. 방장은 자기 돈이 새 판돈의
-- 기준보다 적으면 바꾸지 못한다.
create or replace function public.set_room_stake(p_room uuid, p_stake integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public.require_room_host(p_room);
begin
  if p_stake is null or not public.stake_allowed(r.game, p_stake) then raise exception 'invalid stake'; end if;
  if coalesce((select balance from public.wallets where uid = r.host_uid), 0) < public.stake_minimum(r.game, p_stake) then
    raise exception 'insufficient funds';
  end if;
  update public.rooms set stake = p_stake where id = p_room;
  update public.room_seats set ready = false where room_id = p_room and uid is not null;
  perform public.room_enforce_funds(p_room);
  return public.room_state(p_room);
end;
$$;
revoke execute on function public.set_room_stake(uuid, integer) from public, anon;
grant execute on function public.set_room_stake(uuid, integer) to authenticated;

-- 판이 끝나면 방을 대기로 되돌리고 모두의 준비를 푼 뒤, 기준보다 적은 사람을 뺀다. 이 함수는 판 끝 트리거 안에서 불리므로
-- 빼기가 실패해도 판의 끝과 정산을 막지 않게 감싼다(못 뺀 사람은 다음 훑기가 본다).
create or replace function public.room_reopen(p_room uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.rooms set status = 'waiting', current_match = null, current_tournament = null where id = p_room;
  update public.room_seats set ready = false, seen_at = now() where room_id = p_room and uid is not null;
  begin
    perform public.room_enforce_funds(p_room);
  exception when others then
    raise warning 'room % funds check failed: %', p_room, sqlerrm;
  end;
end;
$$;
revoke execute on function public.room_reopen(uuid) from public, anon, authenticated;

-- 끊긴 사람을 빼는 지금의 훑기에 더해, 대기 중인 방에서 기준보다 적은 사람을 빼고 하루 지난 알림을 지운다.
-- 한 방의 실패가 다른 방을 막지 않게 방마다 따로 감싼다.
create or replace function public.rooms_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare v record; v_room uuid;
begin
  for v in select s.room_id, s.uid from public.room_seats s join public.rooms r on r.id = s.room_id
            where r.current_match is null and r.current_tournament is null
              and s.uid is not null and s.seen_at < now() - interval '60 seconds' loop
    begin
      -- 사용자 쪽 함수가 잡고 있는 방은 기다리지 않고 다음 훑기에 맡긴다(서로 기다리는 교착을 만들지 않는다).
      perform 1 from public.rooms where id = v.room_id for update skip locked;
      continue when not found;
      perform public.room_remove_seat(v.room_id, v.uid);
    exception when others then
      raise warning 'room % sweep failed: %', v.room_id, sqlerrm;
    end;
  end loop;
  for v_room in select distinct s.room_id
                  from public.room_seats s join public.rooms r on r.id = s.room_id left join public.wallets w on w.uid = s.uid
                 where r.status = 'waiting' and r.current_match is null and r.current_tournament is null
                   and s.uid is not null and coalesce(w.balance, 0) < public.stake_minimum(r.game, r.stake) loop
    begin
      perform 1 from public.rooms where id = v_room for update skip locked;
      continue when not found;
      perform public.room_enforce_funds(v_room);
    exception when others then
      raise warning 'room % funds check failed: %', v_room, sqlerrm;
    end;
  end loop;
  delete from public.rooms r where not exists (select 1 from public.room_seats s where s.room_id = r.id and s.uid is not null);
  delete from public.room_notices where created_at < now() - interval '1 day';
end;
$$;
revoke execute on function public.rooms_sweep() from public, anon, authenticated;

-- ── 3부: 나간 사람은 그 판의 최대 금액을 낸다 ──────────────────────────────────
-- 스스로 나감·시간 초과(놓침 3번)·자리 비움(5분)을 모두 같게 다룬다. 패를 나누기 전의 무효와 환불은 그대로다.

-- 맞고: 점수는 서버가 계산했으므로 결과 보고·다툼 없이 곧바로 정산한다. 서버가 끝낸 판(나가기·시간 초과·자리 비움)은
-- 진 사람이 점당 × 100을 내고(나가리 배수와 상관없고, matgo_settle_pay가 진 사람 묶음까지로 자른다), 그 밖은 결과 점수 × 점당이다.
create or replace function public.matgo_settle(p_match uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare m public.matches; s jsonb; v_amount bigint;
begin
  select * into m from public.matches where id = p_match;
  if m.status = 'abandoned' or m.winner_seat is null then
    perform public.stake_release(p_match);
    return 'refunded';
  end if;
  select state into s from public.matgo_secrets where match_id = p_match;
  if m.end_reason in ('timeout', 'away', 'last') then
    v_amount := m.stake::bigint * 100;
  else
    v_amount := (s -> 'result' ->> 'points')::bigint * m.stake;
  end if;
  return public.matgo_settle_pay(p_match, m.winner_seat, v_amount);
end;
$$;
revoke execute on function public.matgo_settle(uuid) from public, anon, authenticated;

-- 섯다: 그 좌석이 경기에서 나간다. 이번 판에 살아 있으면 그 판의 상한(cap)까지 채워 판돈에 넣고 다이한 뒤 일어난다.
-- 더 낸 돈은 지금 있는 bet 사건(move die)의 amount에 싣는다(예전 앱이 모르는 사건 종류를 만들지 않는다). 이미 다이한
-- 판이면 더 내지 않고, 남은 판 칩은 그대로 둔다. 앉지 않았거나 경기가 끝났으면 상태를 그대로 돌려준다.
-- 집이 낀 판의 정산(seotda_settle)은 그대로라 집이 이기면 채워 낸 돈도 돌아온다. Swift 엔진 Seotda.leave와 같다.
create or replace function public.seotda_leave(p_state jsonb, p_seat integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare s jsonb := p_state; v_turn integer := (p_state ->> 'turn')::integer; v_extra bigint;
begin
  if p_seat is null or p_seat < 0 or p_seat >= public.seotda_n(p_state) or not public.seotda_flag(p_state, 'seated', p_seat)
     or v_turn is null then
    return p_state;
  end if;
  s := s || '{"events": []}'::jsonb;
  if public.seotda_flag(s, 'alive', p_seat) then
    v_extra := greatest(0, least((s ->> 'cap')::bigint - public.seotda_int(s, 'bets', p_seat), public.seotda_int(s, 'chips', p_seat)));
    s := public.seotda_put(s, 'chips', p_seat, to_jsonb(public.seotda_int(s, 'chips', p_seat) - v_extra));
    s := public.seotda_put(s, 'bets', p_seat, to_jsonb(public.seotda_int(s, 'bets', p_seat) + v_extra));
    s := s || jsonb_build_object('pot', (s ->> 'pot')::bigint + v_extra);
    s := public.seotda_put(public.seotda_put(s, 'alive', p_seat, 'false'), 'acted', p_seat, 'true');
    s := public.seotda_event(s, jsonb_build_object('type', 'bet', 'seat', p_seat, 'move', 'die', 'amount', v_extra));
  end if;
  s := public.seotda_event(public.seotda_put(s, 'seated', p_seat, 'false'), jsonb_build_object('type', 'stoodUp', 'seat', p_seat));
  if v_turn = p_seat or not public.seotda_needs_to_act(s, v_turn) or array_length(public.seotda_seats_where(s, 'alive'), 1) = 1 then
    return public.seotda_advance(s, v_turn);
  end if;
  return s;
end;
$$;
revoke execute on function public.seotda_leave(jsonb, integer) from public, anon, authenticated;

-- ── 4부: 판 멤버의 보유금 읽기 ──────────────────────────────────────────────────
-- 그 판의 사람 좌석마다 보유금(쓸 수 있는 돈 + 묶인 돈)을 준다. 판 도중에는 판돈이 묶여 있어 쓸 수 있는 돈만 보이면 줄어 보인다.
-- 부를 수 있는 사람은 그 판의 좌석에 앉은 사람과, 그 판이 토너먼트 대진이면 그 토너먼트의 사람 참가자뿐이다.
-- 좌석 번호는 판 행의 좌석이다(2좌석은 방장 0·손님 1, N좌석은 seat_uids 순서). 컴퓨터 좌석과 지갑 없는 좌석(익명)은 뺀다.
-- 서로 차단한 사이면 상대 좌석은 빠진다. 지갑 표의 RLS(자기 것만 읽는다)는 그대로 둔다.
create or replace function public.match_balances(p_match uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); m public.matches;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches where id = p_match;
  if m.id is null or not (public.seat_in(m, v_uid) is not null
                          or (m.tournament_id is not null and public.is_tournament_entrant(m.tournament_id, v_uid))) then
    raise exception 'not a member';
  end if;
  -- 끝난 판은 정산을 다시 읽을 10분 동안만 준다(한 번 같이 둔 사람의 잔액을 기한 없이 엿보지 못하게).
  if m.status not in ('waiting', 'playing') and m.updated_at < now() - interval '10 minutes' then
    raise exception 'not a member';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('seat', x.seat, 'money', w.balance + w.held) order by x.seat)
      from (select (o - 1)::integer as seat, u as uid
              from unnest(case when m.seat_count > 2 then m.seat_uids else array[m.host_uid, m.guest_uid] end) with ordinality t(u, o)) x
      join public.wallets w on w.uid = x.uid
     where x.uid = v_uid or not public.blocked_between(v_uid, x.uid)), '[]'::jsonb);
end;
$$;
revoke execute on function public.match_balances(uuid) from public, anon;
grant execute on function public.match_balances(uuid) to authenticated;

notify pgrst, 'reload schema';
