"""P21a 뱀주사위 컴퓨터 대전 보상: 단계 대신 컴퓨터 수(1·2·3명)로 5천·1만·1만 5천 원이고 최소 30초다."""
import json
from harness import account_user, as_user, err, run_tests, sql


def ticket(uid, game, level, ago_seconds):
    t = as_user(uid, f"select public.start_bot_game('{game}', '{level}');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '{ago_seconds} seconds' where id = '{t}';")
    return t


def test_뱀주사위는_컴퓨터_수만큼_보상을_받는다():
    me = account_user('뱀봇')
    paid = [json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me, 'snakes', n, 31)}');"))['paid'] for n in ('1', '2', '3')]
    assert paid == [5000, 10000, 15000], paid
    last = json.loads(sql(f"select row_to_json(e) from public.wallet_entries e where uid = '{me}' order by id desc limit 1"))
    assert (last['kind'], last['game'], last['level']) == ('bot', 'snakes', '3'), last


def test_뱀주사위는_30초_전에_청구하면_거절한다():
    me = account_user('뱀빨리')
    assert 'too early' in err(me, f"select public.claim_bot_reward('{ticket(me, 'snakes', '2', 25)}');")


def test_뱀주사위는_단계_대신_컴퓨터_수만_받는다():
    me = account_user('뱀단계')
    for game, level in (('snakes', 'hard'), ('snakes', '4'), ('snakes', '0'), ('seotda', '2')):
        assert 'check' in err(me, f"select public.start_bot_game('{game}', '{level}');"), (game, level)


def test_뱀주사위_보상도_하루_상한_50만_원에_든다():
    me = account_user('뱀상한')
    sql(f"select public.wallet_credit('{me}', 490000, 'bot', 'matgo', null, null, 'hard');")
    out = json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me, 'snakes', '3', 31)}');"))
    assert (out['paid'], out['today'], out['cap']) == (10000, 500000, 500000), out


def test_다른_게임의_보상은_그대로다():
    me = account_user('뱀옆')
    for game, level, ago, want in (('seotda', 'hard', 61, 25000), ('matgo', 'easy', 61, 5000), ('omok', 'hard', 25, 40000)):
        got = json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me, game, level, ago)}');"))['paid']
        assert got == want, (game, got)


def test_모르는_게임의_표는_만들지_못한다():
    me = account_user('없는게임3')
    assert 'check' in err(me, "select public.start_bot_game('baduk', 'easy');")


if __name__ == '__main__':
    run_tests(globals())
