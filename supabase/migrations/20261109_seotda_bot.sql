-- P20a 섯다 컴퓨터 대전: 컴퓨터 보상 표에 섯다를 더하고(쉬움 5천·보통 1만 5천·어려움 2만 5천 원, 맞고와 같음)
-- 섯다의 최소 진행 시간을 60초로 둔다. 온라인 섯다(matches·rooms의 게임 목록)는 20b에서 더한다.

alter table public.bot_tickets drop constraint bot_tickets_game_check;
alter table public.bot_tickets add constraint bot_tickets_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda'));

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
  -- 정직하게 가장 빨리 이기는 판보다 짧게 잡는다. 맞고는 20차례에 고·스톱까지 있어 60초, 섯다는 여러 판을 쳐 컴퓨터를 모두 털어야 해 60초다.
  if now() - t.issued_at < make_interval(secs => case t.game when 'yacht' then 60 when 'matgo' then 60 when 'seotda' then 60 when 'omok' then 20 else 30 end) then
    raise exception 'too early';
  end if;
  -- 같은 사람의 청구가 겹쳐도 상한 계산이 한 줄로 서도록 지갑을 잠근다.
  perform 1 from public.wallets where uid = v_uid for update;
  -- 맞고 어려움은 보통보다 아주 조금만 세서(400판 51%) 2만 5천 원으로 두고, 섯다도 맞고와 같은 금액이다.
  v_reward := case t.level when 'easy' then 5000 when 'normal' then 15000
                else case when t.game in ('matgo', 'seotda') then 25000 else 40000 end end;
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
