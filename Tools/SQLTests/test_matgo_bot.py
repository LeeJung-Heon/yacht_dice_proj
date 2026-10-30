"""P19a 맞고 컴퓨터 대전 보상."""
import json
from harness import account_user, as_user, err, run_tests, sql


def ticket(uid, level, ago_seconds):
    t = as_user(uid, f"select public.start_bot_game('matgo', '{level}');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '{ago_seconds} seconds' where id = '{t}';")
    return t


def test_맞고_컴퓨터를_이기면_난이도별_보상을_받는다():
    me = account_user('맞고봇')
    paid = [json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me, l, 61)}');"))['paid']
            for l in ('easy', 'normal', 'hard')]
    # 맞고 어려움은 보통보다 아주 조금만 세서 2만 5천 원이다.
    assert paid == [5000, 15000, 25000], paid
    last = json.loads(sql(f"select row_to_json(e) from public.wallet_entries e where uid = '{me}' order by id desc limit 1"))
    assert (last['kind'], last['game'], last['level']) == ('bot', 'matgo', 'hard'), last
    # 다른 게임의 어려움 보상은 그대로 4만 원이다.
    omok = as_user(me, "select public.start_bot_game('omok', 'hard');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '25 seconds' where id = '{omok}';")
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{omok}');"))['paid'] == 40000


def test_맞고는_60초_전에_청구하면_거절한다():
    me = account_user('맞고빨리')
    early = ticket(me, 'hard', 50)
    assert 'too early' in err(me, f"select public.claim_bot_reward('{early}');")
    # 다른 게임의 최소 시간은 그대로다(오목 20초).
    omok = as_user(me, "select public.start_bot_game('omok', 'easy');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '25 seconds' where id = '{omok}';")
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{omok}');"))['paid'] == 5000


def test_모르는_게임의_표는_만들지_못한다():
    me = account_user('없는게임')
    assert 'check' in err(me, "select public.start_bot_game('seotda', 'easy');")


if __name__ == '__main__':
    run_tests(globals())
