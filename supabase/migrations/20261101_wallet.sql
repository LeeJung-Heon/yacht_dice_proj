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

select public.wallet_backfill();
