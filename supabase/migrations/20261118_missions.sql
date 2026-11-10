-- P22c 오늘의 미션. 게임 여덟 개에 쉬움·보통·어려움 미션이 하나씩(24개) 있고, 미션마다 한국 시간 하루에 한 번 보상을 준다.
-- 판정은 기기의 게임 로직이 하고(컴퓨터 대전 보상과 같은 신뢰 수준), 서버는 미션 id, 근거가 되는 표나 판, 하루 한 번만 확인한다.
-- 설계: docs/superpowers/specs/2026-11-10-p22-money-rules-emoji-missions-design.md 7절
-- 이미 있는 함수는 다시 정의하지 않는다. wallet_credit은 kind를 검사하지 않고, 컴퓨터 보상의 하루 상한은 kind = 'bot'만 더하므로
-- 미션 보상(kind = 'mission')은 상한에 들지 않는다.

-- ── 지갑 내역의 종류 ─────────────────────────────────────────────────────────
-- 예전 앱(빌드 31 이하)은 모르는 종류가 든 내역을 읽지 못할 수 있고, 설계가 이것을 받아들였다.
-- 관리자 지급(20261119)이 먼저 운영에 반영되었으므로 'grant'도 함께 둔다(빼면 이미 있는 관리자 지급 줄 때문에 실패한다).
alter table public.wallet_entries drop constraint wallet_entries_kind_check;
alter table public.wallet_entries add constraint wallet_entries_kind_check
  check (kind in ('start', 'attendance', 'bot', 'win', 'loss', 'mission', 'grant'));

-- ── 목록 ─────────────────────────────────────────────────────────────────────
-- id는 <game>.<easy|medium|hard>다. 이름과 조건 문구는 앱이 가지고, 서버는 id와 보상만 안다.
create or replace function public.mission_catalog()
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_agg(jsonb_build_object('id', g.game || '.' || t.tier, 'game', g.game, 'tier', t.tier, 'reward', t.reward)
                   order by g.ord, t.ord)
    from unnest(array['yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes']) with ordinality as g(game, ord)
   cross join (values ('easy', 5000, 1), ('medium', 20000, 2), ('hard', 50000, 3)) as t(tier, reward, ord);
$$;
revoke execute on function public.mission_catalog() from public, anon;
grant execute on function public.mission_catalog() to authenticated;

-- 모르는 id면 null이다.
create or replace function public.mission_reward(p_mission text)
returns integer language sql immutable set search_path = '' as $$
  select (e ->> 'reward')::integer from jsonb_array_elements(public.mission_catalog()) e where e ->> 'id' = p_mission;
$$;
revoke execute on function public.mission_reward(text) from public, anon, authenticated;

-- 근거가 되는 판이 시작한 뒤 지나야 하는 시간(초). claim_bot_reward(20261112)의 게임별 최소 진행 시간과 같은 값이어야 한다
-- (Tools/SQLTests/test_missions.py가 두 함수를 같은 표로 견준다).
create or replace function public.mission_min_seconds(p_game text)
returns integer language sql immutable set search_path = '' as $$
  select case p_game when 'yacht' then 60 when 'matgo' then 60 when 'seotda' then 60 when 'snakes' then 30 when 'omok' then 20 else 30 end;
$$;
revoke execute on function public.mission_min_seconds(text) from public, anon, authenticated;

-- ── 청구 기록 ────────────────────────────────────────────────────────────────
-- 기본키가 미션마다 하루 한 번만 통과시킨다. 그날 받은 목록을 uid·day로 읽으므로 열 순서를 (uid, day, mission)으로 둔다.
-- ticket·match_id는 근거를 남기는 칸이라 외래 키를 두지 않는다(판이 지워져도 기록이 남아야 같은 날 다시 받지 못한다).
-- 계정을 지우면 지갑이 cascade로 지워지며 함께 지워진다(attendance·bot_tickets와 같은 방식).
create table public.mission_claims (
  uid uuid not null references public.wallets(uid) on delete cascade,
  mission text not null,
  day date not null,
  paid integer not null,
  ticket uuid,
  match_id uuid,
  created_at timestamptz not null default now(),
  primary key (uid, day, mission)
);
alter table public.mission_claims enable row level security;
revoke all on public.mission_claims from public, anon, authenticated;

-- 그날 받은 미션 id를 받은 순서로 준다.
create or replace function public.mission_done(p_uid uuid, p_day date)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(c.mission order by c.created_at, c.mission), '[]'::jsonb)
    from public.mission_claims c where c.uid = p_uid and c.day = p_day;
$$;
revoke execute on function public.mission_done(uuid, date) from public, anon, authenticated;

-- ── 청구 ─────────────────────────────────────────────────────────────────────
-- 근거는 표(컴퓨터 대전)나 판(온라인 대전) 가운데 정확히 하나다.
--   표: 내 표이고 미션의 게임과 같으며 받은 지 24시간 안이다. 컴퓨터 보상을 이미 청구한 표여도 받는다.
--   판: 내가 좌석에 앉은 그 게임의 진행 중이거나 끝난 판이고(섯다는 손 단위로 이루므로 끝나기를 기다리지 않는다) 마지막 변화가 24시간 안이다.
-- 둘 다 시작한 지 컴퓨터 보상과 같은 최소 시간이 지나야 한다. 오류: 'account required', 'invalid mission', 'invalid evidence', 'too early'.
-- 이미 받은 미션은 오류 없이 paid 0으로 돌려준다.
create or replace function public.claim_mission(p_mission text, p_ticket uuid default null, p_match uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := public.require_account();
  v_day date := public.kst_today();
  v_reward integer := public.mission_reward(p_mission);
  v_game text; v_tier text; v_started timestamptz;
  t public.bot_tickets; m public.matches;
  v_paid integer := 0; v_balance bigint;
begin
  -- 같은 사람의 청구가 겹쳐도 한 줄로 서도록 지갑을 잠근다(claim_bot_reward와 같은 잠금이다).
  select w.balance into v_balance from public.wallets w where w.uid = v_uid for update;
  if not found then raise exception 'account required'; end if;
  if v_reward is null then raise exception 'invalid mission'; end if;
  v_game := split_part(p_mission, '.', 1);
  v_tier := split_part(p_mission, '.', 2);
  if (p_ticket is null) = (p_match is null) then raise exception 'invalid evidence'; end if;
  if p_ticket is not null then
    select * into t from public.bot_tickets where id = p_ticket;
    if t.id is null or t.uid is distinct from v_uid or t.game is distinct from v_game
       or t.issued_at < now() - interval '24 hours' then
      raise exception 'invalid evidence';
    end if;
    v_started := t.issued_at;
  else
    select * into m from public.matches where id = p_match;
    if m.id is null or m.game is distinct from v_game or m.status not in ('playing', 'finished')
       or public.seat_in(m, v_uid) is null or m.updated_at < now() - interval '24 hours' then
      raise exception 'invalid evidence';
    end if;
    v_started := m.created_at;
  end if;
  if now() - v_started < make_interval(secs => public.mission_min_seconds(v_game)) then
    raise exception 'too early';
  end if;
  insert into public.mission_claims(uid, mission, day, paid, ticket, match_id)
  values (v_uid, p_mission, v_day, v_reward, p_ticket, p_match)
  on conflict do nothing;
  if found then
    v_paid := v_reward;
    -- 내역의 game 칸에 게임, level 칸에 단계를 남긴다. match_id 칸은 비워 둔다(판의 승패 내역을 match_id로 찾는 곳과 섞이지 않게).
    v_balance := public.wallet_credit(v_uid, v_reward, 'mission', v_game, null, null, v_tier);
  end if;
  return jsonb_build_object('paid', v_paid, 'balance', v_balance, 'done', public.mission_done(v_uid, v_day));
end;
$$;
revoke execute on function public.claim_mission(text, uuid, uuid) from public, anon;
grant execute on function public.claim_mission(text, uuid, uuid) to authenticated;

-- 오늘(한국 시간) 받은 미션 id와 그 날짜.
create or replace function public.missions_today()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := public.require_account(); v_day date := public.kst_today();
begin
  return jsonb_build_object('done', public.mission_done(v_uid, v_day), 'day', to_char(v_day, 'YYYY-MM-DD'));
end;
$$;
revoke execute on function public.missions_today() from public, anon;
grant execute on function public.missions_today() to authenticated;

-- 새 함수를 PostgREST가 읽게 한다.
notify pgrst, 'reload schema';
