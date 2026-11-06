-- P21a 뱀주사위 컴퓨터 대전: 컴퓨터 보상 표에 뱀주사위를 더한다. 뱀주사위는 고를 것이 없는 운 게임이라 컴퓨터 단계가 없고,
-- 표의 level에 컴퓨터 수('1'·'2'·'3')를 적어 5,000원 × 컴퓨터 수(5천·1만·1만 5천 원)를 주며 최소 진행 시간은 30초다.
-- 예전 앱은 이 게임 이름을 보내지 않으므로 영향이 없다. claim_bot_reward는 20261109의 본문 위에서 고친다.

alter table public.bot_tickets drop constraint bot_tickets_game_check;
alter table public.bot_tickets add constraint bot_tickets_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes'));
alter table public.bot_tickets drop constraint bot_tickets_level_check;
alter table public.bot_tickets add constraint bot_tickets_level_check
  check (case when game = 'snakes' then level in ('1', '2', '3') else level in ('easy', 'normal', 'hard') end);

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
  -- 정직하게 가장 빨리 이기는 판보다 짧게 잡는다. 맞고는 20차례에 고·스톱까지 있어 60초, 섯다는 여러 판을 쳐 컴퓨터를 모두 털어야 해 60초,
  -- 뱀주사위는 가장 빠른 판이 내 굴림 네 번이라 30초다(앱은 서버가 거절하면 31초 뒤 다시 청구한다).
  if now() - t.issued_at < make_interval(secs => case t.game when 'yacht' then 60 when 'matgo' then 60 when 'seotda' then 60 when 'snakes' then 30 when 'omok' then 20 else 30 end) then
    raise exception 'too early';
  end if;
  -- 같은 사람의 청구가 겹쳐도 상한 계산이 한 줄로 서도록 지갑을 잠근다.
  perform 1 from public.wallets where uid = v_uid for update;
  -- 맞고 어려움은 보통보다 아주 조금만 세서(400판 51%) 2만 5천 원으로 두고, 섯다도 맞고와 같은 금액이다.
  -- 뱀주사위는 고를 것이 없는 운 게임이라 단계 대신 컴퓨터 수(level '1'·'2'·'3')로 5,000원 × 컴퓨터 수를 준다.
  v_reward := case when t.game = 'snakes' then 5000 * t.level::bigint
                   else case t.level when 'easy' then 5000 when 'normal' then 15000
                          else case when t.game in ('matgo', 'seotda') then 25000 else 40000 end end end;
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
