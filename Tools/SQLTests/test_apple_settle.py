"""사과 판의 돈·전적·미션: 2좌석은 점수가 높은 사람이 상대 판돈을 받고 동점이면 돌려받으며, 3–4좌석은 사람 1등들이
도중에 나간 사람의 판돈까지 사람 판돈 합을 나누고 모두 1등이면 돌려받는다. 무효는 모두 돌려받는다.
전적은 끝난 판만 세고, 오늘의 미션은 사과 판(진행 중이거나 끝난 판)을 근거로 받는다."""

import json

import test_apple_online as online
import test_apple_rooms as rooms
from harness import account_user, as_user, err, run_tests, sql

MAN = online.MAN
START = 1000000
started, done, leave, match = online.started, online.done, online.leave, online.match
settlement, entries = online.settlement, online.entries


def scores(mid, values):
    """좌석 점수를 서버 권한으로 정한다(판 기록의 점수와 totals를 같이)."""
    online.server(f"""update public.matches
                         set log = jsonb_set(log, '{{apple,scores}}', '{json.dumps(values)}'::jsonb),
                             totals = '{{{",".join(map(str, values))}}}'
                       where id = '{mid}';""")


def finish(mid, users):
    for u in users:
        assert done(u, mid)["applied"] is True
    assert match(mid)["status"] == "finished"


def money(uid, mid):
    return json.loads(as_user(uid, f"select public.match_money('{mid}')::text;"))


def record(uid):
    return json.loads(sql(f"select public.account_game_record('{uid}', 'apple')::text"))


def by_amount(pairs):
    return sorted(pairs, key=lambda x: (-x[1], x[0]))


def test_2좌석은_점수가_높은_사람이_상대_판돈을_받고_동점이면_돌려받는다():
    mid, (host, guest), _ = started()
    scores(mid, [30, 50])
    finish(mid, [host, guest])
    assert match(mid)["winner_seat"] == 1 and settlement(mid) == "settled"
    assert entries(mid) == [(guest, MAN), (host, -MAN)]
    assert rooms.wallet(guest) == (START + MAN, 0) and rooms.wallet(host) == (START - MAN, 0)
    assert money(guest, mid) == {"state": "settled", "stake": MAN, "amount": MAN, "balanceAfter": START + MAN}
    assert money(host, mid) == {"state": "settled", "stake": MAN, "amount": -MAN, "balanceAfter": START - MAN}
    mid, (host, guest), _ = started()
    scores(mid, [40, 40])
    finish(mid, [host, guest])
    assert match(mid)["winner_seat"] is None and settlement(mid) == "refunded" and entries(mid) == []
    assert all(rooms.wallet(u) == (START, 0) for u in (host, guest))
    assert money(host, mid) == {"state": "refunded", "stake": MAN, "amount": 0, "balanceAfter": START}


def test_N좌석은_사람_1등들이_나간_사람_판돈까지_나눈다():
    # 4인: 3번이 도중에 나가 판돈을 잃고, 0·1번이 공동 1등으로 사람 판돈 합 4만 원을 나눈다.
    mid, users, _ = started(4)
    assert leave(users[3], mid) == "OK"
    assert money(users[3], mid) == {
        "state": "settled",
        "stake": MAN,
        "amount": -MAN,
        "balanceAfter": START - MAN,
    }
    assert money(users[0], mid) == {"state": "pending", "stake": MAN, "amount": 0, "balanceAfter": None}
    scores(mid, [50, 50, 20, 0])
    finish(mid, users[:3])
    assert [s["rank"] for s in match(mid)["seats"]] == [1, 1, 3, 4] and settlement(mid) == "settled"
    assert entries(mid) == by_amount([(users[0], MAN), (users[1], MAN), (users[2], -MAN), (users[3], -MAN)])
    assert [money(u, mid)["amount"] for u in users] == [MAN, MAN, -MAN, -MAN]
    assert [rooms.wallet(u) for u in users] == [(START + MAN, 0)] * 2 + [(START - MAN, 0)] * 2
    # 3인: 2번이 나가고 남은 둘이 같은 점수면 나간 사람의 판돈만 나눈다(모두 1등이 아니므로 돌려받지 않는다).
    mid, users, _ = started(3)
    assert leave(users[2], mid) == "OK"
    scores(mid, [30, 30, 40])
    finish(mid, users[:2])
    assert [s["rank"] for s in match(mid)["seats"]] == [1, 1, 3] and settlement(mid) == "settled"
    assert entries(mid) == by_amount([(users[0], MAN // 2), (users[1], MAN // 2), (users[2], -MAN)])
    assert sum(a for _, a in entries(mid)) == 0
    # 3인이 모두 같은 점수면 모두 1등이라 돌려받는다.
    mid, users, _ = started(3)
    scores(mid, [10, 10, 10])
    finish(mid, users)
    assert [s["rank"] for s in match(mid)["seats"]] == [1, 1, 1] and settlement(mid) == "refunded"
    assert entries(mid) == [] and all(rooms.wallet(u) == (START, 0) for u in users)
    assert money(users[1], mid) == {"state": "refunded", "stake": MAN, "amount": 0, "balanceAfter": START}


def test_무효는_모두_돌려받는다():
    for n in (2, 4):
        mid, users, _ = started(n, begun=False)
        assert leave(users[0], mid) == "OK"
        assert match(mid)["status"] == "abandoned" and settlement(mid) == "refunded" and entries(mid) == []
        for u in users:
            assert rooms.wallet(u) == (START, 0)
            assert money(u, mid) == {"state": "refunded", "stake": MAN, "amount": 0, "balanceAfter": START}


def test_전적은_끝난_판만_세고_2좌석은_이긴_좌석으로_N좌석은_순위로_센다():
    mid, (host, guest), _ = started()
    scores(mid, [30, 10])
    finish(mid, [host, guest])
    assert record(host) == {"wins": 1, "games": 1} and record(guest) == {"wins": 0, "games": 1}
    mid, (host, guest), _ = started()
    scores(mid, [20, 20])
    finish(mid, [host, guest])
    assert record(host) == {"wins": 0, "games": 1} and record(guest) == {"wins": 0, "games": 1}
    mid, users, _ = started(3)
    assert leave(users[2], mid) == "OK"
    assert all(record(u) == {"wins": 0, "games": 0} for u in users)
    scores(mid, [40, 40, 90])
    finish(mid, users[:2])
    assert [record(u) for u in users] == [{"wins": 1, "games": 1}] * 2 + [{"wins": 0, "games": 1}]
    mid, (host, guest), _ = started(begun=False)
    assert leave(guest, mid) == "OK"
    assert record(host) == {"wins": 0, "games": 0} and record(guest) == {"wins": 0, "games": 0}


def aged(mid, seconds=600):
    online.server(
        f"update public.matches set created_at = now() - interval '{seconds} seconds' where id = '{mid}';"
    )


def claim(uid, mission, mid):
    return as_user(uid, f"select public.claim_mission('{mission}', p_match => '{mid}');", ok=False)


def paid(uid, mission, mid):
    r = claim(uid, mission, mid)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout.strip().splitlines()[-1])["paid"]


def refused(uid, mission, mid):
    return err(uid, f"select public.claim_mission('{mission}', p_match => '{mid}');")


def test_사과_판을_근거로_오늘의_미션을_받는다():
    mid, (host, guest), _ = started()
    assert "too early" in refused(host, "apple.easy", mid)
    aged(mid)
    assert [paid(host, f"apple.{t}", mid) for t in ("easy", "medium", "hard")] == [5000, 20000, 50000]
    assert rooms.wallet(host) == (START - MAN + 75000, MAN)
    # 끝난 판도 근거가 된다. 판에 없는 사람과 다른 게임의 미션은 거절한다.
    scores(mid, [30, 10])
    finish(mid, [host, guest])
    assert paid(guest, "apple.easy", mid) == 5000
    assert "invalid evidence" in refused(guest, "snakes.easy", mid)
    assert "invalid evidence" in refused(account_user("구경꾼"), "apple.easy", mid)
    # 3좌석 판은 좌석에 앉은 사람이 받는다.
    mid, users, _ = started(3)
    aged(mid)
    assert paid(users[2], "apple.medium", mid) == 20000
    # 무효가 된 판은 근거가 되지 않는다.
    mid, (host, guest), _ = started(begun=False)
    aged(mid)
    assert leave(guest, mid) == "OK"
    assert "invalid evidence" in refused(host, "apple.easy", mid)


if __name__ == "__main__":
    run_tests(globals())
