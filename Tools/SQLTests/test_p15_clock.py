"""P15 서버 시계 회귀: 최종 검토에서 고친 좌석·쓸기·대기 되돌리기·제때 수·가위바위보 남은 시간·삭제·요트 무승부."""
import json
from harness import (as_user, err, join, new_user, open_room, row, run_tests, sql, start_play)


def anon_match(game='omok'):
    a = new_user(anonymous=True); b = new_user(anonymous=True)
    mid, c = open_room(a, game=game)
    assert join(b, c, game=game) == 'OK'
    start_play(mid, a, b)
    return mid, a, b


def move(uid, mid, turn, status='playing'):
    m = row('matches', f"id = '{mid}'")
    ts = 'null' if turn is None else turn
    return err(uid, f"update public.matches set event_count = {m['event_count'] + 1}, turn_seat = {ts}, status = '{status}' where id = '{mid}';", anonymous=True)


def server(q):
    return sql("set yacht.clock = 'on'; set yacht.opening = 'on';\n" + q)


def test_좌석_밖_차례와_진행_중_빈_차례는_거부하고_끝내기는_받는다():
    mid, a, b = anon_match()
    assert 'matches_turn_seat_check' in move(a, mid, -1)
    assert 'matches_turn_seat_check' in move(a, mid, 2)
    assert 'turn seat required' in move(a, mid, None)
    assert move(a, mid, 1) == 'OK'
    assert move(b, mid, None, 'finished') == 'OK' and row('matches', f"id = '{mid}'")['status'] == 'finished'


def test_쓸기는_깨진_판을_건너뛰고_정직한_판을_끝낸다():
    bad, _, _ = anon_match(); honest, _, _ = anon_match()
    sql(f"""set session_replication_role = replica;
    update public.matches set clock = jsonb_set(jsonb_set(clock, '{{actors}}', '["x"]'), '{{deadline}}', to_jsonb(now() - interval '10 seconds')) where id = '{bad}';
    update public.matches set clock = clock || jsonb_build_object('present', '[false,true]'::jsonb, 'awaySince', jsonb_build_array(now() - interval '301 seconds', null), 'started', true, 'deadline', null, 'leftMs', 30000) where id = '{honest}';
    insert into public.match_presence values ('{honest}', 1, now()) on conflict (match_id, seat) do update set seen_at = excluded.seen_at;""")
    r = sql('select public.clock_sweep();', ok=False)
    assert r.returncode == 0, r.stderr
    h = row('matches', f"id = '{honest}'")
    assert h['status'] == 'finished' and h['end_reason'] == 'away' and h['winner_seat'] == 1, h
    assert row('matches', f"id = '{bad}'")['status'] == 'playing'


def test_시계_판은_대기로_되돌리거나_지울_수_없다():
    mid, a, _ = anon_match()
    assert 'clock is server-owned' in err(a, f"update public.matches set status = 'waiting' where id = '{mid}';", anonymous=True)
    assert 'match cannot be deleted' in err(a, f"delete from public.matches where id = '{mid}';", anonymous=True)


def test_나감으로_보인_차례_주인의_제때_수는_놓친_수가_아니다():
    mid, a, _ = anon_match()
    server(f"update public.matches set clock = clock || jsonb_build_object('present', '[false,true]'::jsonb, 'awaySince', jsonb_build_array(now() - interval '2 seconds', null), 'deadline', null, 'leftMs', 20000) where id = '{mid}';")
    assert move(a, mid, 1) == 'OK'
    c = row('matches', f"id = '{mid}'")['clock']
    assert c['misses'] == [0, 0] and c['present'][0] is True and c['actors'] == [1], c


def step(c, e, t):
    arg = 'null' if c is None else "'" + json.dumps(c).replace("'", "''") + "'::jsonb"
    return json.loads(sql(f"select public.clock_step({arg}, '{json.dumps(e)}'::jsonb, timestamptz '2026-01-01 00:00:00+00' + interval '{t} seconds');"))


def test_혼자_남은_가위바위보는_남은_시간을_잇고_함께_내는_마감은_그대로다():
    c = step(None, {'type': 'step', 'phase': 'opening', 'actors': [1], 'limitMs': 8000, 'started': False}, 0)['clock']
    c = step(c, {'type': 'presence', 'seat': 1, 'present': True}, 0)['clock']
    assert c['deadline'].startswith('2026-01-01T00:00:08')
    c = step(c, {'type': 'presence', 'seat': 1, 'present': False}, 7.9)['clock']
    assert c['deadline'] is None and c['leftMs'] == 100, c
    r = step(c, {'type': 'tick', 'seen': [None, None]}, 9.5)
    assert r['expired'] == []
    c = step(r['clock'], {'type': 'presence', 'seat': 1, 'present': True}, 11)['clock']
    assert c['deadline'].startswith('2026-01-01T00:00:11.1'), c
    both = step(None, {'type': 'step', 'phase': 'opening', 'actors': [0, 1], 'limitMs': 8000, 'started': False}, 0)['clock']
    for s in (0, 1):
        both = step(both, {'type': 'presence', 'seat': s, 'present': True}, 0)['clock']
    both = step(both, {'type': 'presence', 'seat': 1, 'present': False}, 3)['clock']
    assert both['deadline'].startswith('2026-01-01T00:00:08') and both['leftMs'] is None, both


def test_앱의_직접_삭제는_막고_계정_삭제의_연쇄는_받는다():
    mid, a, b = anon_match()
    move(a, mid, None, 'finished')
    assert 'match cannot be deleted' in err(a, f"delete from public.matches where id = '{mid}';", anonymous=True)
    r = sql(f"delete from auth.users where id = '{a}';", ok=False)
    assert r.returncode == 0, r.stderr


def timeout_with(game, totals, path):
    mid, a, b = anon_match(game)
    tot = 'null' if totals is None else "'{%d,%d}'" % tuple(totals)
    assert err(a, f"update public.matches set event_count = event_count + 1, totals = {tot} where id = '{mid}';", anonymous=True) == 'OK'
    server(f"update public.matches set clock = clock || jsonb_build_object('misses', '[2,0]'::jsonb, 'deadline', now() - interval '2 seconds') where id = '{mid}';")
    if path == 'tick':
        as_user(b, f"select public.match_tick('{mid}');", anonymous=True)
    else:
        err(a, f"update public.matches set event_count = event_count + 1, turn_seat = 1 where id = '{mid}';", anonymous=True)
    return row('matches', f"id = '{mid}'")


def test_서버가_끝낸_요트는_동점이면_무승부다():
    for path in ('tick', 'move'):
        m = timeout_with('yacht', [12, 12], path)
        assert m['status'] == 'finished' and m['end_reason'] == 'timeout' and m['winner_seat'] is None and m['clock']['end']['winner'] is None, (path, m)
        m = timeout_with('yacht', [12, 7], path)
        assert m['winner_seat'] == 1 and m['clock']['end']['winner'] == 1, (path, m)
    assert timeout_with('omok', None, 'tick')['winner_seat'] == 1


if __name__ == '__main__':
    run_tests(globals())
