-- P15a: 손은 비공개 표에, 공개 결과와 확정 선공만 matches에 둔다.
-- 운영 반영은 Claude의 별도 작업이다. 이전 방은 opening = null로 유지한다.
alter table public.matches add column if not exists opening jsonb;

create table public.match_rps (
  match_id uuid not null references public.matches(id) on delete cascade,
  round integer not null check (round > 0),
  seat smallint not null check (seat in (0, 1)),
  hand smallint not null check (hand in (0, 1, 2)),
  thrown_at timestamptz not null default now(),
  primary key (match_id, round, seat)
);
alter table public.match_rps enable row level security;
-- 정책을 만들지 않는다. authenticated도 한 손을 읽거나 고칠 수 없다.
revoke all on table public.match_rps from public, anon, authenticated;

create or replace function public.matches_guard_opening()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if (new.opening is not null and new.opening <> '{"round":1,"thrown":[false,false]}'::jsonb)
       or new.log ? 'opening' then
      raise exception 'opening is fixed';
    end if;
  elsif (new.opening is distinct from old.opening
         or new.log -> 'opening' is distinct from old.log -> 'opening')
        and current_setting('yacht.opening', true) is distinct from 'on' then
    raise exception 'opening is fixed';
  end if;
  return new;
end;
$$;
create trigger matches_guard_opening before insert or update on public.matches
  for each row execute function public.matches_guard_opening();
revoke execute on function public.matches_guard_opening() from public, anon, authenticated;

create or replace function public.rps_throw(p_match uuid, p_hand smallint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  m public.matches;
  v_seat integer;
  v_round integer;
  v_opening jsonb;
  v_hands integer[];
  v_winner integer;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  if p_hand is null or p_hand not in (0, 1, 2) then raise exception 'invalid hand'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if v_uid = m.host_uid then v_seat := 0;
  elsif v_uid = m.guest_uid then v_seat := 1;
  else raise exception 'not a participant'; end if;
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
  update public.matches set opening = v_opening where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  return v_opening;
end;
$$;

create or replace function public.rps_choose(p_match uuid, p_first boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  m public.matches;
  v_seat integer;
  v_winner integer;
  v_first integer;
  v_seed bigint;
  v_opening jsonb;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  if p_first is null then raise exception 'invalid choice'; end if;
  select * into m from public.matches where id = p_match for update;
  if m.id is null then raise exception 'match not found'; end if;
  if v_uid = m.host_uid then v_seat := 0;
  elsif v_uid = m.guest_uid then v_seat := 1;
  else raise exception 'not a participant'; end if;
  if m.status <> 'playing' or m.opening is null then raise exception 'opening unavailable'; end if;
  if m.opening ->> 'firstSeat' is not null then raise exception 'opening is decided'; end if;
  v_winner := (m.opening ->> 'winner')::integer;
  if v_winner is distinct from v_seat then raise exception 'only winner can choose'; end if;
  v_first := case when p_first then v_winner else 1 - v_winner end;
  v_seed := floor(random() * 4294967296)::bigint;
  v_opening := m.opening || jsonb_build_object('firstSeat', v_first, 'seed', v_seed);
  perform set_config('yacht.opening', 'on', true);
  update public.matches
     set opening = v_opening,
         log = jsonb_set(log, '{opening}', jsonb_build_object('firstSeat', v_first, 'seed', v_seed)),
         turn_seat = v_first
   where id = p_match;
  perform set_config('yacht.opening', 'off', true);
  return v_opening;
end;
$$;
revoke execute on function public.rps_throw(uuid, smallint), public.rps_choose(uuid, boolean) from public, anon;
grant execute on function public.rps_throw(uuid, smallint), public.rps_choose(uuid, boolean) to authenticated;

-- 요트도 자체 rulesVersion을 가진다. 구형 방의 누락 값은 계속 1이다.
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
  update public.matches
     set guest_uid = v_uid, guest_name = p_name, guest_player = p_player, status = 'playing'
   where id = m.id
   returning * into m;
  return m;
end;
$$;
revoke execute on function public.join_match(text, text, text, integer, text) from public, anon;
grant execute on function public.join_match(text, text, text, integer, text) to authenticated;


create or replace function public.matches_guard_rules_version()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if coalesce(old.log ->> 'rulesVersion', '1') is distinct from coalesce(new.log ->> 'rulesVersion', '1') then
    raise exception 'rules version is fixed';
  end if;
  return new;
end;
$$;
drop trigger if exists matches_guard_rules_version on public.matches;
create trigger matches_guard_rules_version before update on public.matches
  for each row execute function public.matches_guard_rules_version();

revoke execute on function public.matches_guard_rules_version() from public, anon, authenticated;

notify pgrst, 'reload schema';
