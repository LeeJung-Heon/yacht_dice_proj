"""사과 게임 컴퓨터 대전 보상: 단계마다 5천·1만 5천·4만 원이고(컴퓨터 수는 금액에 들지 않는다) 최소 진행 시간은 30초다."""
import json
from harness import account_user, as_user, err, run_tests, sql


def ticket(uid, level, ago_seconds, game='apple'):
    t = as_user(uid, f"select public.start_bot_game('{game}', '{level}');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '{ago_seconds} seconds' where id = '{t}';")
    return t


def claim(uid, t):
    return json.loads(as_user(uid, f"select public.claim_bot_reward('{t}');"))


def test_사과_컴퓨터를_이기면_단계별_보상을_받고_내역에_남는다():
    me = account_user('사과봇')
    paid = [claim(me, ticket(me, level, 31))['paid'] for level in ('easy', 'normal', 'hard')]
    assert paid == [5000, 15000, 40000], paid
    last = json.loads(sql(f"select row_to_json(e) from public.wallet_entries e where uid = '{me}' order by id desc limit 1"))
    assert (last['kind'], last['game'], last['level'], last['amount']) == ('bot', 'apple', 'hard', 40000), last


def test_사과는_30초_전에_청구하면_거절하고_30초가_지나면_받는다():
    me = account_user('사과빨리')
    early = ticket(me, 'normal', 25)
    assert 'too early' in err(me, f"select public.claim_bot_reward('{early}');")
    # 거절한 표는 쓰지 않은 채 남아 시간이 지나면 받는다.
    sql(f"update public.bot_tickets set issued_at = now() - interval '31 seconds' where id = '{early}';")
    assert claim(me, early)['paid'] == 15000


def test_같은_표로_두_번_청구하면_거절한다():
    me = account_user('사과두번')
    t = ticket(me, 'hard', 31)
    assert claim(me, t)['paid'] == 40000
    assert 'invalid ticket' in err(me, f"select public.claim_bot_reward('{t}');")
    assert sql(f"select count(*) from public.wallet_entries where uid = '{me}' and kind = 'bot'") == '1'


def test_남의_표로는_청구하지_못한다():
    me = account_user('사과내표'); you = account_user('사과남표')
    t = ticket(you, 'hard', 31)
    assert 'invalid ticket' in err(me, f"select public.claim_bot_reward('{t}');")
    assert sql(f"select count(*) from public.wallet_entries where uid = '{me}' and kind = 'bot'") == '0'
    # 표 주인은 그대로 받는다.
    assert claim(you, t)['paid'] == 40000


def test_사과_보상도_하루_상한_50만_원에_든다():
    me = account_user('사과상한')
    sql(f"select public.wallet_credit('{me}', 490000, 'bot', 'matgo', null, null, 'hard');")
    out = claim(me, ticket(me, 'hard', 31))
    assert (out['paid'], out['today'], out['cap']) == (10000, 500000, 500000), out
    full = claim(me, ticket(me, 'easy', 31))
    assert (full['paid'], full['today']) == (0, 500000), full


def test_사과_표는_컴퓨터_수가_아니라_단계만_받는다():
    me = account_user('사과단계')
    for level in ('1', '2', '3', 'expert', ''):
        assert 'check' in err(me, f"select public.start_bot_game('apple', '{level}');"), level


def test_다른_게임의_보상은_그대로다():
    me = account_user('사과옆')
    for game, level, ago, want in (('omok', 'hard', 25, 40000), ('snakes', '2', 31, 10000), ('seotda', 'hard', 61, 25000)):
        assert claim(me, ticket(me, level, ago, game=game))['paid'] == want, game


if __name__ == '__main__':
    run_tests(globals())
