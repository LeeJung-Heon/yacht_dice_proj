"""P20a 섯다 컴퓨터 대전 보상."""
import json
from harness import account_user, as_user, err, run_tests, sql


def ticket(uid, level, ago_seconds):
    t = as_user(uid, f"select public.start_bot_game('seotda', '{level}');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '{ago_seconds} seconds' where id = '{t}';")
    return t


def test_섯다_컴퓨터를_모두_털면_단계별_보상을_받는다():
    me = account_user('섯다봇')
    paid = [json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me, l, 61)}');"))['paid']
            for l in ('easy', 'normal', 'hard')]
    # 섯다는 맞고와 같은 5천·1만 5천·2만 5천 원이다.
    assert paid == [5000, 15000, 25000], paid
    last = json.loads(sql(f"select row_to_json(e) from public.wallet_entries e where uid = '{me}' order by id desc limit 1"))
    assert (last['kind'], last['game'], last['level']) == ('bot', 'seotda', 'hard'), last


def test_섯다는_60초_전에_청구하면_거절한다():
    me = account_user('섯다빨리')
    assert 'too early' in err(me, f"select public.claim_bot_reward('{ticket(me, 'hard', 50)}');")


def test_섯다_보상도_하루_상한_50만_원에_든다():
    me = account_user('섯다상한')
    sql(f"select public.wallet_credit('{me}', 490000, 'bot', 'matgo', null, null, 'hard');")
    out = json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me, 'hard', 61)}');"))
    assert (out['paid'], out['today'], out['cap']) == (10000, 500000, 500000), out


def test_다른_게임의_보상은_그대로다():
    me = account_user('섯다옆')
    matgo = as_user(me, "select public.start_bot_game('matgo', 'hard');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '61 seconds' where id = '{matgo}';")
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{matgo}');"))['paid'] == 25000
    omok = as_user(me, "select public.start_bot_game('omok', 'hard');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '25 seconds' where id = '{omok}';")
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{omok}');"))['paid'] == 40000


def test_모르는_게임의_표는_만들지_못한다():
    me = account_user('없는게임2')
    assert 'check' in err(me, "select public.start_bot_game('snakes', 'easy');")


if __name__ == '__main__':
    run_tests(globals())
