-- 사과 게임 오늘의 미션: 목록에 사과 게임의 쉬움·보통·어려움(5천·2만·5만 원)을 더해 27개가 된다.
-- 근거는 컴퓨터 대전의 표뿐이다(혼자 하기는 표가 없고, 온라인 판 근거는 온라인 작업 때 붙인다). 표는 20261121부터 받는다.
-- mission_min_seconds('apple')는 기본 분기로 30초라 claim_bot_reward의 사과 최소 진행 시간과 같으므로 다시 정의하지 않는다.
-- mission_reward·claim_mission은 목록을 읽어 사과 id를 그대로 받는다. 바꾸는 것은 목록의 게임 배열뿐이다.

create or replace function public.mission_catalog()
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_agg(jsonb_build_object('id', g.game || '.' || t.tier, 'game', g.game, 'tier', t.tier, 'reward', t.reward)
                   order by g.ord, t.ord)
    from unnest(array['yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes', 'apple']) with ordinality as g(game, ord)
   cross join (values ('easy', 5000, 1), ('medium', 20000, 2), ('hard', 50000, 3)) as t(tier, reward, ord);
$$;
revoke execute on function public.mission_catalog() from public, anon;
grant execute on function public.mission_catalog() to authenticated;
