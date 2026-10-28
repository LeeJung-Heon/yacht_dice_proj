-- P17 원화 지갑. 돈은 계정만 갖고, 모든 변화는 이 파일의 SECURITY DEFINER 함수와 트리거만 일으킨다.
-- 설계: docs/superpowers/specs/2026-10-28-p17-wallet-design.md

-- ── 지갑과 내역 ──────────────────────────────────────────────────────────────
-- balance는 쓸 수 있는 돈, held는 판에 묶인 돈이다. 둘을 더한 것이 가진 돈 전체다.
create table public.wallets (
  uid uuid primary key references public.accounts(uid) on delete cascade,
  balance bigint not null check (balance >= 0),
  held bigint not null default 0 check (held >= 0)
);
alter table public.wallets enable row level security;
revoke all on public.wallets from public, anon, authenticated;
grant select on public.wallets to authenticated;
create policy wallets_read_own on public.wallets for select to authenticated using (uid = (select auth.uid()));

create table public.wallet_entries (
  id bigserial primary key,
  uid uuid not null references public.wallets(uid) on delete cascade,
  amount bigint not null,
  balance_after bigint not null,
  kind text not null check (kind in ('start', 'attendance', 'bot', 'win', 'loss')),
  game text,
  match_id uuid,
  opponent text,
  level text,
  created_at timestamptz not null default now()
);
create index wallet_entries_uid_id on public.wallet_entries(uid, id desc);
alter table public.wallet_entries enable row level security;
revoke all on public.wallet_entries from public, anon, authenticated;
grant select on public.wallet_entries to authenticated;
create policy wallet_entries_read_own on public.wallet_entries for select to authenticated using (uid = (select auth.uid()));

-- 출석과 컴퓨터 보상 상한은 한국 시간 날짜로 센다.
create or replace function public.kst_today()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Asia/Seoul')::date;
$$;

-- 쓸 수 있는 돈에 더하고(빼고) 내역 한 줄을 남긴다. 잔액이 0 아래로 가면 check가 막는다.
create or replace function public.wallet_credit(
  p_uid uuid, p_amount bigint, p_kind text, p_game text default null, p_match uuid default null,
  p_opponent text default null, p_level text default null
)
returns bigint language plpgsql security definer set search_path = '' as $$
declare v_balance bigint;
begin
  update public.wallets set balance = balance + p_amount where uid = p_uid returning balance into v_balance;
  if v_balance is null then raise exception 'account required'; end if;
  insert into public.wallet_entries(uid, amount, balance_after, kind, game, match_id, opponent, level)
  values (p_uid, p_amount, v_balance, p_kind, p_game, p_match, p_opponent, p_level);
  return v_balance;
end;
$$;
revoke execute on function public.wallet_credit(uuid, bigint, text, text, uuid, text, text) from public, anon, authenticated;

-- 계정이 생기면 시작 금액 100만 원이 든 지갑을 만든다. 이미 지갑이 있으면 아무것도 하지 않는다.
create or replace function public.wallet_open(p_uid uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.wallets(uid, balance) values (p_uid, 0) on conflict (uid) do nothing;
  if found then perform public.wallet_credit(p_uid, 1000000, 'start'); end if;
end;
$$;
revoke execute on function public.wallet_open(uuid) from public, anon, authenticated;

create or replace function public.accounts_open_wallet()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform public.wallet_open(new.uid);
  return null;
end;
$$;
revoke execute on function public.accounts_open_wallet() from public, anon, authenticated;
create trigger accounts_open_wallet after insert on public.accounts
  for each row execute function public.accounts_open_wallet();

-- 지갑이 생기기 전에 있던 계정도 한 번 시작 금액을 받는다. 여러 번 불러도 한 번만 준다.
create or replace function public.wallet_backfill()
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid;
begin
  for v_uid in select a.uid from public.accounts a where not exists (select 1 from public.wallets w where w.uid = a.uid) loop
    perform public.wallet_open(v_uid);
  end loop;
end;
$$;
revoke execute on function public.wallet_backfill() from public, anon, authenticated;

-- ── 출석 ─────────────────────────────────────────────────────────────────────
create table public.attendance (
  uid uuid references public.wallets(uid) on delete cascade,
  day date,
  primary key (uid, day)
);
alter table public.attendance enable row level security;
revoke all on public.attendance from public, anon, authenticated;

create or replace function public.wallet_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); w public.wallets;
begin
  select * into w from public.wallets where uid = v_uid;
  if w.uid is null then raise exception 'account required'; end if;
  return jsonb_build_object(
    'balance', w.balance, 'held', w.held,
    'attendanceToday', exists (select 1 from public.attendance a where a.uid = v_uid and a.day = public.kst_today()),
    'botToday', coalesce((select sum(e.amount) from public.wallet_entries e
                           where e.uid = v_uid and e.kind = 'bot'
                             and (e.created_at at time zone 'Asia/Seoul')::date = public.kst_today()), 0),
    'botCap', 500000);
end;
$$;
revoke execute on function public.wallet_status() from public, anon;
grant execute on function public.wallet_status() to authenticated;

-- 같은 날 두 기기가 동시에 눌러도 기본키가 한 번만 통과시킨다.
create or replace function public.claim_attendance()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); v_claimed boolean;
begin
  insert into public.attendance(uid, day) values (v_uid, public.kst_today()) on conflict do nothing;
  v_claimed := found;
  if v_claimed then perform public.wallet_credit(v_uid, 100000, 'attendance'); end if;
  return public.wallet_status() || jsonb_build_object('claimed', v_claimed);
end;
$$;
revoke execute on function public.claim_attendance() from public, anon;
grant execute on function public.claim_attendance() to authenticated;

-- ── 컴퓨터 보상 ──────────────────────────────────────────────────────────────
-- 컴퓨터 대전은 기기에서만 돌아 서버가 승리를 검증할 수 없다. 시작 표, 게임별 최소 진행 시간,
-- 하루 상한이 고친 앱의 거짓 승리 보고를 하루 50만 원으로 묶는다.
create table public.bot_tickets (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references public.wallets(uid) on delete cascade,
  game text not null check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery')),
  level text not null check (level in ('easy', 'normal', 'hard')),
  issued_at timestamptz not null default now(),
  claimed_at timestamptz,
  paid bigint
);
alter table public.bot_tickets enable row level security;
revoke all on public.bot_tickets from public, anon, authenticated;

create or replace function public.start_bot_game(p_game text, p_level text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); v_id uuid;
begin
  insert into public.bot_tickets(uid, game, level) values (v_uid, p_game, p_level) returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function public.start_bot_game(text, text) from public, anon;
grant execute on function public.start_bot_game(text, text) to authenticated;

create or replace function public.claim_bot_reward(p_ticket uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := public.require_account();
  t public.bot_tickets;
  v_reward bigint; v_today bigint; v_paid bigint; v_balance bigint;
begin
  select * into t from public.bot_tickets where id = p_ticket for update;
  if t.id is null or t.uid <> v_uid or t.claimed_at is not null or t.issued_at < now() - interval '24 hours' then
    raise exception 'invalid ticket';
  end if;
  -- 정직하게 가장 빨리 이기는 판보다 짧게 잡는다.
  if now() - t.issued_at < make_interval(secs => case t.game when 'yacht' then 60 when 'omok' then 20 else 30 end) then
    raise exception 'too early';
  end if;
  -- 같은 사람의 청구가 겹쳐도 상한 계산이 한 줄로 서도록 지갑을 잠근다.
  perform 1 from public.wallets where uid = v_uid for update;
  v_reward := case t.level when 'easy' then 5000 when 'normal' then 15000 else 40000 end;
  select coalesce(sum(e.amount), 0) into v_today from public.wallet_entries e
   where e.uid = v_uid and e.kind = 'bot' and (e.created_at at time zone 'Asia/Seoul')::date = public.kst_today();
  v_paid := greatest(0, least(v_reward, 500000 - v_today));
  update public.bot_tickets set claimed_at = now(), paid = v_paid where id = t.id;
  if v_paid > 0 then
    v_balance := public.wallet_credit(v_uid, v_paid, 'bot', t.game, null, null, t.level);
  else
    select balance into v_balance from public.wallets where uid = v_uid;
  end if;
  return jsonb_build_object('paid', v_paid, 'today', v_today + v_paid, 'cap', 500000, 'balance', v_balance);
end;
$$;
revoke execute on function public.claim_bot_reward(uuid) from public, anon;
grant execute on function public.claim_bot_reward(uuid) to authenticated;

-- ── 판돈 묶기 ────────────────────────────────────────────────────────────────
-- 방장의 판돈은 방을 만들 때, 손님의 판돈은 참가할 때 묶여 다른 방에 다시 걸 수 없다.
-- 예전 앱이 만든 방은 stake가 없어 돈 없이 둔다.
alter table public.matches add column stake integer
  constraint matches_stake_check check (stake is null or stake in (10000, 50000, 100000, 500000));

create table public.stake_holds (
  match_id uuid references public.matches(id) on delete cascade,
  seat smallint check (seat in (0, 1)),
  uid uuid not null references public.wallets(uid) on delete cascade,
  amount bigint not null,
  primary key (match_id, seat)
);
alter table public.stake_holds enable row level security;
revoke all on public.stake_holds from public, anon, authenticated;

-- 쓸 수 있는 돈에서 판에 묶인 돈으로 옮긴다. 내역은 남기지 않는다(결과 한 줄만 남긴다).
create or replace function public.stake_take(p_match uuid, p_seat smallint, p_uid uuid, p_amount bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare w public.wallets;
begin
  select * into w from public.wallets where uid = p_uid for update;
  if w.uid is null then raise exception 'account required'; end if;
  if w.balance < p_amount then raise exception 'insufficient funds'; end if;
  update public.wallets set balance = balance - p_amount, held = held + p_amount where uid = p_uid;
  insert into public.stake_holds(match_id, seat, uid, amount) values (p_match, p_seat, p_uid, p_amount);
end;
$$;
revoke execute on function public.stake_take(uuid, smallint, uuid, bigint) from public, anon, authenticated;

-- 판에 남은 묶음을 모두 쓸 수 있는 돈으로 되돌린다.
create or replace function public.stake_release(p_match uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare h public.stake_holds;
begin
  for h in delete from public.stake_holds where match_id = p_match returning * loop
    update public.wallets set balance = balance + h.amount, held = held - h.amount where uid = h.uid;
  end loop;
end;
$$;
revoke execute on function public.stake_release(uuid) from public, anon, authenticated;

-- 목록 밖의 판돈은 check보다 먼저 앱이 알아볼 문구로 거절한다.
create or replace function public.matches_stake_check()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null and new.stake not in (10000, 50000, 100000, 500000) then raise exception 'invalid stake'; end if;
  return new;
end;
$$;
revoke execute on function public.matches_stake_check() from public, anon, authenticated;
create trigger matches_stake_check before insert on public.matches
  for each row execute function public.matches_stake_check();

create or replace function public.matches_stake_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is not null then
    if not public.is_account(new.host_uid) then raise exception 'account required'; end if;
    perform public.stake_take(new.id, 0::smallint, new.host_uid, new.stake);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_stake_hold() from public, anon, authenticated;
create trigger matches_stake_hold after insert on public.matches
  for each row execute function public.matches_stake_hold();

create or replace function public.matches_guard_stake()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.stake is distinct from old.stake then raise exception 'stake is fixed'; end if;
  return new;
end;
$$;
revoke execute on function public.matches_guard_stake() from public, anon, authenticated;
create trigger matches_guard_stake before update of stake on public.matches
  for each row execute function public.matches_guard_stake();

-- 묶음 행이 cascade로 먼저 지워지면 돌려줄 돈을 알 수 없으므로 판이 지워지기 전에 돌려준다.
create or replace function public.matches_stake_release()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform public.stake_release(old.id);
  return old;
end;
$$;
revoke execute on function public.matches_stake_release() from public, anon, authenticated;
create trigger matches_stake_release before delete on public.matches
  for each row execute function public.matches_stake_release();

-- 판돈을 아는 새 앱만 p_stakes를 참으로 보낸다. 판돈 방에 예전 앱이 들어오면 판돈을 본 적 없는 사람의
-- 돈이 묶이므로 지금의 "두 기기 모두 업데이트" 안내로 돌려보낸다.
drop function public.join_match(text, text, text, integer, text);
create function public.join_match(
  p_code text, p_name text, p_player text default null,
  p_rules_version integer default 1, p_game text default null, p_stakes boolean default false
)
returns public.matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_account boolean := not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
  v_name text := p_name;
  v_rules_version integer;
  m public.matches;
begin
  if v_uid is null then
    raise exception 'not signed in';
  end if;
  if p_name is null or char_length(p_name) not between 1 and 20 then
    raise exception 'invalid name';
  end if;
  if v_account then
    if exists (select 1 from public.accounts a where a.uid = v_uid and a.suspended) then raise exception 'account suspended'; end if;
    v_name := public.account_display_name(v_uid);
    if v_name is null then raise exception 'nickname required'; end if;
  end if;
  if p_player is not null
     and not exists (select 1 from public.profiles p where p.player = p_player and p.uid = v_uid) then
    raise exception 'player is not linked';
  end if;

  -- 버전 확인과 자리 배정을 같은 행 잠금 안에서 처리해 검사 사이에 다른 게스트가 들어올 수 없다.
  select * into m from public.matches
   where code = p_code and status = 'waiting' and guest_uid is null and host_uid <> v_uid
   for update;
  if m.id is null or public.is_account(m.host_uid) is distinct from v_account
     or exists (select 1 from public.blocks b where (b.blocker = m.host_uid and b.blocked = v_uid)
                                               or (b.blocker = v_uid and b.blocked = m.host_uid)) then
    raise exception 'room not found';
  end if;
  if p_game is not null and p_game is distinct from m.game then
    raise exception 'game mismatch';
  end if;
  v_rules_version := coalesce((m.log ->> 'rulesVersion')::integer, 1);
  if p_rules_version is distinct from v_rules_version or (m.stake is not null and not p_stakes) then
    raise exception 'rules version mismatch';
  end if;
  perform public.ensure_match_available(array[m.host_uid, v_uid], m.id, v_uid);
  -- 들어온 사람이 열어 둔 대기 방은 닫는다. 남겨 두면 그 방에 들어오는 사람이 엉뚱한 오류를 받는다.
  -- 같은 순간 그 방에 들어오려고 잠근 요청과 교착하지 않도록 잠긴 방은 건너뛴다. 남은 방은 위 확인이 방 없음으로 돌려보낸다.
  -- 닫는 방에 묶였던 판돈은 지우기 트리거가 풀어 주므로 아래 손님 판돈 확인에 쓸 수 있다.
  delete from public.matches where id in (
    select id from public.matches where host_uid = v_uid and status = 'waiting' and id <> m.id for update skip locked);
  if m.stake is not null then
    perform public.stake_take(m.id, 1::smallint, v_uid, m.stake);
  end if;
  perform set_config('yacht.clock', 'on', true);
  update public.matches
     set clock = case when opening is not null then public.clock_step(null,
           '{"type":"step","phase":"opening","actors":[0,1],"limitMs":8000,"started":false}'::jsonb, now()) -> 'clock' else null end,
         guest_uid = v_uid, guest_name = v_name, guest_player = p_player, status = 'playing'
   where id = m.id
   returning * into m;
  perform set_config('yacht.clock', 'off', true);
  return m;
end;
$$;
revoke execute on function public.join_match(text, text, text, integer, text, boolean) from public, anon;
grant execute on function public.join_match(text, text, text, integer, text, boolean) to authenticated;

-- 참가 확인 카드용. 참가시키지 않고 대기 방의 게임·방장·판돈만 돌려주며, 들어갈 수 없는 방은 없는 방과 같게 보인다.
create or replace function public.peek_room(p_code text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_account boolean := not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
  m public.matches;
begin
  if v_uid is null then raise exception 'not signed in'; end if;
  select * into m from public.matches
   where code = p_code and status = 'waiting' and guest_uid is null and host_uid <> v_uid;
  if m.id is null or public.is_account(m.host_uid) is distinct from v_account
     or exists (select 1 from public.blocks b where (b.blocker = m.host_uid and b.blocked = v_uid)
                                               or (b.blocker = v_uid and b.blocked = m.host_uid)) then
    raise exception 'room not found';
  end if;
  return jsonb_build_object('game', m.game, 'hostName', coalesce(public.account_display_name(m.host_uid), m.host_name),
                            'stake', m.stake);
end;
$$;
revoke execute on function public.peek_room(text) from public, anon;
grant execute on function public.peek_room(text) to authenticated;

select public.wallet_backfill();
