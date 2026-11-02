"""P19b 뒤 작은 고침: 늦은 수가 서버의 대신 두기·시간 초과를 되돌리지 않고, 후 총통 판에서 선에게 헛 차례 알림이 가지 않는다."""
import json
from harness import *
import test_matgo_online as online
import test_matgo_settle as settle

V = online.V


def test_마감이_지나_서버가_대신_둔_뒤의_늦은_수는_그_결과를_남기고_최신_상태를_돌려준다():
    g = V['games'][0]
    rid, mid, host, guest = settle.play_until(g, 0)
    seat = g['dealer']
    users = [host, guest]
    settle.expire(mid)
    got = online.move(users[seat], mid, g['steps'][0]['move'], revision=1)
    assert isinstance(got, dict), got
    m = online.match(mid)
    assert m['event_count'] == 2 and got['revision'] == 2 and m['turn_seat'] == 1 - seat
    assert m['clock']['misses'][seat] == 1


def test_세_번째_초과_뒤의_늦은_수는_끝난_판을_남긴다():
    g = V['games'][0]
    rid, mid, host, guest = settle.play_until(g, 0)
    seat = g['dealer']
    misses = [0, 0]
    misses[seat] = 2
    settle.expire(mid, misses)
    got = online.move([host, guest][seat], mid, g['steps'][0]['move'], revision=1)
    assert isinstance(got, dict), got
    m = online.match(mid)
    assert m['status'] == 'finished' and m['end_reason'] == 'timeout' and m['winner_seat'] == 1 - seat
    assert settle.settlement(mid) == 'settled'


def test_후_총통_판은_선에게_헛_차례_알림을_보내지_않는다():
    mid, host, guest = online.started_match()
    online.open_play(mid, host, guest, online.chongtong_deck())
    seats = sql(f"""select coalesce(string_agg(body -> 'record' ->> 'turn_seat', ',' order by id), '')
                    from net.calls where body -> 'record' ->> 'id' = '{mid}' and body -> 'record' ->> 'turn_seat' is not null""")
    assert seats == '1', seats


if __name__ == '__main__':
    run_tests(globals())
