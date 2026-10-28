"""P16a 작업 2: 계정끼리·익명끼리 방, 서버가 정하는 좌석 이름, 계정 전적."""
import re
from harness import (account_user, as_user, err, join, new_user, open_room, row, run_tests, sql)


def test_계정_방장의_좌석_이름은_서버가_표시_이름으로_정한다():
    host = account_user('주사위')
    mid, _ = open_room(host)
    assert re.fullmatch(r'주사위#\d{4}', row('matches', f"id = '{mid}'")['host_name'])
    nameless = new_user(); as_user(nameless, 'select public.ensure_account();')
    r = as_user(nameless, f"insert into public.matches(code, host_uid, host_name, game, log) values ('654321', '{nameless}', 'x', 'omok', '{{\"rulesVersion\":3,\"moves\":[]}}');", ok=False)
    assert r.returncode and 'nickname required' in r.stderr, r.stderr


def test_계정_방과_익명_방은_서로_들어갈_수_없다():
    host = account_user('방장님'); anon = new_user(anonymous=True)
    _, c = open_room(host)
    assert 'room not found' in join(anon, c)
    anon_host = new_user(anonymous=True); guest = account_user('손님임')
    _, c2 = open_room(anon_host)
    assert 'room not found' in join(guest, c2)
    other_anon = new_user(anonymous=True)
    assert join(other_anon, c2) == 'OK'


def test_계정_손님의_좌석_이름도_표시_이름이다():
    host = account_user('하나둘'); guest = account_user('셋넷')
    mid, c = open_room(host)
    assert join(guest, c) == 'OK'
    assert re.fullmatch(r'셋넷#\d{4}', row('matches', f"id = '{mid}'")['guest_name'])


def test_닉네임_없는_계정은_들어갈_수_없다():
    host = account_user('기다림'); nameless = new_user(); as_user(nameless, 'select public.ensure_account();')
    _, c = open_room(host)
    assert 'nickname required' in join(nameless, c)


def test_계정_전적은_좌석_uid와_이어진_플레이어를_한_번씩_센다():
    me = account_user('전적왕'); foe = account_user('상대편'); old_me = new_user(anonymous=True)
    sql(f"insert into public.profiles(player, uid, name) values ('G:me', '{me}', 'me');")
    sql(f"""set session_replication_role = replica;
    insert into public.matches(code, host_uid, guest_uid, host_name, guest_name, game, log, status, winner_seat, host_player) values
      ('200001', '{me}', '{foe}', 'a', 'b', 'omok', '{{}}', 'finished', 0, 'G:me'),
      ('200002', '{old_me}', '{foe}', 'a', 'b', 'omok', '{{}}', 'finished', 1, 'G:me'),
      ('200003', '{foe}', '{me}', 'a', 'b', 'yacht', '{{}}', 'finished', null, null),
      ('200004', '{me}', '{foe}', 'a', 'b', 'omok', '{{}}', 'playing', null, null);""")
    out = sql(f"""select set_config('request.jwt.claims', '{{"sub":"{me}","role":"authenticated","is_anonymous":false}}', false);
                 set role authenticated;
                 select game, wins, losses, draws from public.account_records where uid = '{me}' order by game;""")
    lines = [l for l in out.splitlines() if '|' in l]
    assert lines == ['omok|1|1|0', 'yacht|0|0|1'], lines


def concurrent_joins(pairs):
    """여러 손님이 동시에 들어온다. 각 요청은 잠금을 잡은 채 잠깐 머문 뒤 끝낸다."""
    import threading
    from harness import claims, sql as run
    barrier = threading.Barrier(len(pairs)); results = [None] * len(pairs)
    def go(i, guest, room_code):
        barrier.wait()
        anon = run(f"select is_anonymous from auth.users where id = '{guest}'") == 't'
        results[i] = run(f"""begin; select set_config('request.jwt.claims', '{claims(guest, anon)}', true); set local role authenticated;
            select public.join_match('{room_code}', '손님', null, 3, 'omok'); select pg_sleep(0.2); commit;""", ok=False)
    threads = [threading.Thread(target=go, args=(i, g, c)) for i, (g, c) in enumerate(pairs)]
    for t in threads: t.start()
    for t in threads: t.join()
    return [(r.stderr.strip().splitlines() or ['OK'])[0] if r.returncode else 'OK' for r in results]


def test_서로의_방에_동시에_들어가도_교착하지_않고_한쪽만_된다():
    h = new_user(anonymous=True); g = new_user(anonymous=True)
    _, a = open_room(h); _, b = open_room(g)
    results = concurrent_joins([(g, a), (h, b)])
    assert results.count('OK') == 1, results
    assert all(r == 'OK' or 'match in progress' in r or 'room not found' in r for r in results), results


if __name__ == '__main__':
    run_tests(globals())
