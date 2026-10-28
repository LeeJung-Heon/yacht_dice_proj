"""P17 판돈: 묶기, 판돈 방 참가, 방 엿보기, 정산."""
import json
from harness import (account_user, as_user, err, join, new_user, open_room, row, run_tests, sql, start_play)


def wallet(uid):
    w = row('wallets', f"uid = '{uid}'")
    return (w['balance'], w['held'])


def set_balance(uid, amount):
    sql(f"update public.wallets set balance = {amount} where uid = '{uid}';")


def open_err(host, stake, anonymous=False):
    return err(host, f"""insert into public.matches(code, host_uid, host_name, game, log, opening, stake)
        values ('{abs(hash(host)) % 1000000:06d}', '{host}', '방장', 'omok', '{{"rulesVersion":3,"moves":[]}}',
                '{{"round":1,"thrown":[false,false]}}', {stake});""", anonymous=anonymous)


def holds(mid):
    return sql(f"select coalesce(json_agg(json_build_array(seat, amount) order by seat), '[]') from public.stake_holds where match_id = '{mid}'")


def test_판돈_방을_만들면_방장의_판돈이_묶인다():
    host = account_user('방장임')
    mid, _ = open_room(host, stake=100000)
    assert wallet(host) == (900000, 100000)
    assert json.loads(holds(mid)) == [[0, 100000]]


def test_쓸_수_있는_돈보다_큰_판돈의_방은_만들_수_없다():
    host = account_user('가난함')
    set_balance(host, 40000)
    assert 'insufficient funds' in open_err(host, 50000)
    assert wallet(host) == (40000, 0)
    assert open_err(host, 10000) == 'OK'
    assert wallet(host) == (30000, 10000)


def test_목록에_없는_판돈은_거절한다():
    host = account_user('이상함')
    assert 'invalid stake' in open_err(host, 20000)
    assert 'invalid stake' in open_err(host, 0)
    assert wallet(host) == (1000000, 0)


def test_판돈은_만든_뒤_바꿀_수_없다():
    host = account_user('고정함')
    mid, _ = open_room(host, stake=100000)
    assert 'stake is fixed' in err(host, f"update public.matches set stake = 10000 where id = '{mid}';")
    assert 'stake is fixed' in err(host, f"update public.matches set stake = null where id = '{mid}';")


def test_대기_방을_지우거나_새_방을_만들면_묶인_돈이_풀린다():
    host = account_user('지움임')
    mid, _ = open_room(host, stake=500000)
    assert wallet(host) == (500000, 500000)
    assert err(host, f"delete from public.matches where id = '{mid}';") == 'OK'
    assert wallet(host) == (1000000, 0)
    assert sql(f"select count(*) from public.stake_holds where uid = '{host}'") == '0'


def test_참가하면_손님의_판돈이_묶이고_모자라면_거절한다():
    host = account_user('주인임'); guest = account_user('손님임'); poor = account_user('빈손임')
    mid, room = open_room(host, stake=100000)
    set_balance(poor, 50000)
    assert 'insufficient funds' in join(poor, room, stakes=True)
    assert wallet(poor) == (50000, 0)
    assert join(guest, room, stakes=True) == 'OK'
    assert wallet(guest) == (900000, 100000)
    assert json.loads(holds(mid)) == [[0, 100000], [1, 100000]]


def test_예전_앱은_판돈_방에_들어오지_못한다():
    host = account_user('새앱임'); guest = account_user('옛앱임')
    _, room = open_room(host, stake=10000)
    assert 'rules version mismatch' in join(guest, room)
    assert wallet(guest) == (1000000, 0)


def test_판돈_없는_방은_예전처럼_돈_없이_둔다():
    host = account_user('친선임'); guest = account_user('친구임'); other = account_user('또친구'); newapp = account_user('새앱손님')
    mid, room = open_room(host)
    assert join(guest, room) == 'OK'
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0)
    assert json.loads(holds(mid)) == []
    # 새 앱도 판돈 없는 방에는 돈 없이 들어간다.
    mid2, room2 = open_room(other)
    assert join(newapp, room2, stakes=True) == 'OK'
    assert wallet(newapp) == (1000000, 0) and json.loads(holds(mid2)) == []


def test_방_엿보기는_대기_방의_게임과_방장과_판돈만_보인다():
    host = account_user('엿봄임'); guest = account_user('보는임')
    mid, room = open_room(host, stake=50000)
    peek = json.loads(as_user(guest, f"select public.peek_room('{room}');"))
    assert peek == {'game': 'omok', 'hostName': sql(f"select public.account_display_name('{host}')"), 'stake': 50000}, peek
    m = row('matches', f"id = '{mid}'")
    assert m['status'] == 'waiting' and m['guest_uid'] is None
    assert 'room not found' in err(guest, "select public.peek_room('999999');")
    assert 'room not found' in err(host, f"select public.peek_room('{room}');")
    free_host = account_user('무료임')
    _, free_room = open_room(free_host)
    assert json.loads(as_user(guest, f"select public.peek_room('{free_room}');"))['stake'] is None


def test_다른_방에_참가하면_내_대기_방의_묶인_돈이_풀린다():
    host = account_user('큰방임'); guest = account_user('작은방')
    _, room = open_room(host, stake=100000)
    open_room(guest, stake=50000)
    assert wallet(guest) == (950000, 50000)
    assert join(guest, room, stakes=True) == 'OK'
    assert wallet(guest) == (900000, 100000)


def test_익명은_판돈_방을_만들지_못한다():
    anon = new_user(anonymous=True)
    assert 'account required' in open_err(anon, 10000, anonymous=True)


# --- 정산 ---------------------------------------------------------------------
def server(q):
    return sql("set yacht.clock = 'on'; set yacht.opening = 'on';\n" + q)


def staked_match(stake=100000, game='omok', names=('갑돌이', '을순이')):
    host = account_user(names[0]); guest = account_user(names[1])
    mid, room = open_room(host, game=game, stake=stake)
    assert join(guest, room, game=game, stakes=True) == 'OK'
    start_play(mid, host, guest)
    return mid, host, guest


def server_timeout(mid, guest):
    """방장(좌석 0)이 세 번째 마감을 넘겨 서버가 손님(좌석 1)의 승으로 끝낸다."""
    server(f"update public.matches set clock = clock || jsonb_build_object('misses', '[2,0]'::jsonb, 'deadline', now() - interval '2 seconds') where id = '{mid}';")
    as_user(guest, f"select public.match_tick('{mid}');")


def client_finish(mid, uid, winner):
    w = 'null' if winner is None else winner
    return err(uid, f"update public.matches set event_count = event_count + 1, turn_seat = null, status = 'finished', winner_seat = {w} where id = '{mid}';")


def report(uid, mid, finished=True, winner=None):
    w = 'null' if winner is None else winner
    return err(uid, f"select public.report_match_result('{mid}', {str(finished).lower()}, {w}::smallint);")


def settlement(mid):
    r = row('match_settlements', f"match_id = '{mid}'")
    return r and r['state']


def results(uid, mid):
    out = sql(f"select coalesce(json_agg(json_build_array(kind, amount, opponent, game) order by id), '[]') from public.wallet_entries where uid = '{uid}' and match_id = '{mid}'")
    return json.loads(out)


def name(uid):
    return sql(f"select public.account_display_name('{uid}')")


def test_서버가_시간_초과로_끝낸_판은_바로_승자에게_판돈이_간다():
    mid, host, guest = staked_match()
    server_timeout(mid, guest)
    m = row('matches', f"id = '{mid}'")
    assert m['end_reason'] == 'timeout' and m['winner_seat'] == 1, m
    assert wallet(guest) == (1100000, 0) and wallet(host) == (900000, 0)
    assert results(guest, mid) == [['win', 100000, name(host), 'omok']]
    assert results(host, mid) == [['loss', -100000, name(guest), 'omok']]
    assert settlement(mid) == 'settled'


def test_서버가_끝낸_요트_동점과_무효는_돌려준다():
    mid, host, guest = staked_match(game='yacht')
    assert err(host, f"update public.matches set event_count = event_count + 1, totals = '{{10,10}}' where id = '{mid}';") == 'OK'
    server_timeout(mid, guest)
    m = row('matches', f"id = '{mid}'")
    assert m['end_reason'] == 'timeout' and m['winner_seat'] is None, m
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0)
    assert results(host, mid) == [] and settlement(mid) == 'refunded'
    mid2, host2, guest2 = staked_match(names=('무효갑', '무효을'))
    server(f"update public.matches set status = 'abandoned', end_reason = 'void' where id = '{mid2}';")
    assert wallet(host2) == (1000000, 0) and wallet(guest2) == (1000000, 0)
    assert settlement(mid2) == 'refunded'


def test_앱이_끝낸_판은_두_보고가_판과_같으면_정산한다():
    mid, host, guest = staked_match()
    assert client_finish(mid, host, 0) == 'OK'
    assert settlement(mid) == 'pending'
    assert report(host, mid, True, 0) == 'OK'
    assert settlement(mid) == 'pending' and wallet(host) == (900000, 100000)
    assert report(guest, mid, True, 0) == 'OK'
    assert settlement(mid) == 'settled'
    assert wallet(host) == (1100000, 0) and wallet(guest) == (900000, 0)
    # 앱이 끝낸 무승부도 두 보고가 같으면 돌려준다.
    mid2, h2, g2 = staked_match(names=('비김갑', '비김을'))
    assert client_finish(mid2, h2, None) == 'OK'
    report(h2, mid2, True, None); report(g2, mid2, True, None)
    assert settlement(mid2) == 'refunded' and wallet(h2) == (1000000, 0)


def test_판과_다른_보고가_하나라도_오면_다툼으로_돌려주고_관리자에게_알린다():
    mid, host, guest = staked_match()
    assert client_finish(mid, host, 0) == 'OK'
    assert report(guest, mid, True, 1) == 'OK'
    assert settlement(mid) == 'disputed'
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0)
    assert sql(f"select count(*) from public.wallet_disputes where match_id = '{mid}'") == '1'
    assert sql("select count(*) from net.calls where body ->> 'table' = 'wallet_disputes'") == '1'
    # 늦게 온 같은 보고는 다툼을 되돌리지 않는다.
    assert report(host, mid, True, 0) == 'OK'
    assert settlement(mid) == 'disputed' and wallet(host) == (1000000, 0)
    mid2, h2, g2 = staked_match(names=('미완갑', '미완을'))
    assert client_finish(mid2, h2, 0) == 'OK'
    assert report(g2, mid2, False, None) == 'OK'
    assert settlement(mid2) == 'disputed' and wallet(g2) == (1000000, 0)


def test_같은_보고_하나만_있으면_10분_뒤_판대로_정산한다():
    mid, host, guest = staked_match()
    assert client_finish(mid, host, 0) == 'OK'
    assert report(host, mid, True, 0) == 'OK'
    sql('select public.settlement_sweep();')
    assert settlement(mid) == 'pending'
    sql(f"update public.match_settlements set due_at = now() - interval '1 second' where match_id = '{mid}';")
    sql('select public.settlement_sweep();')
    assert settlement(mid) == 'settled' and wallet(host) == (1100000, 0) and wallet(guest) == (900000, 0)


def test_아무도_보고하지_않아도_10분_뒤_판대로_정산한다():
    mid, host, guest = staked_match()
    assert client_finish(mid, guest, 1) == 'OK'
    sql(f"update public.match_settlements set due_at = now() - interval '1 second' where match_id = '{mid}';")
    sql('select public.settlement_sweep();')
    assert settlement(mid) == 'settled' and wallet(guest) == (1100000, 0)
    assert sql("select count(*) from cron.jobs where name = 'wallet-settlement-sweep'") == '1'


def test_판에_앉지_않은_사람은_보고하지_못한다():
    mid, host, guest = staked_match()
    outsider = account_user('구경만함')
    assert client_finish(mid, host, 0) == 'OK'
    assert 'not a player' in report(outsider, mid, True, 1)
    assert settlement(mid) == 'pending'


def test_판돈_판의_돈_보기는_내_좌석_기준이다():
    mid, host, guest = staked_match()
    money = lambda u: json.loads(as_user(u, f"select public.match_money('{mid}');"))
    assert money(host) == {'state': 'pending', 'stake': 100000, 'amount': 0, 'balanceAfter': None}
    server_timeout(mid, guest)
    assert money(guest) == {'state': 'settled', 'stake': 100000, 'amount': 100000, 'balanceAfter': 1100000}
    assert money(host) == {'state': 'settled', 'stake': 100000, 'amount': -100000, 'balanceAfter': 900000}
    free_host = account_user('무료방장'); free_guest = account_user('무료손님')
    fid, froom = open_room(free_host)
    assert join(free_guest, froom) == 'OK'
    assert as_user(free_host, f"select public.match_money('{fid}') is null;") == 't'
    assert 'not a player' in err(account_user('남의돈'), f"select public.match_money('{mid}');")


def test_계정을_지우면_진행_중_판과_보고_대기_판을_먼저_정산한다():
    # 지울 사람 X가 앞서 Y에게 진 판은 보고를 기다리는 중이고, 지금은 Z와 두는 중이다.
    b, x, y = staked_match(names=('지울사람', '앞상대'))
    assert client_finish(b, y, 1) == 'OK'
    z = account_user('지금상대')
    a, room = open_room(z, stake=50000)
    assert join(x, room, stakes=True) == 'OK'
    start_play(a, z, x)
    ghost = new_user()
    sql(f"select public.prepare_account_deletion('{x}', '{ghost}');")
    assert settlement(b) == 'settled' and wallet(y) == (1100000, 0)
    assert settlement(a) == 'settled' and wallet(z) == (1050000, 0)


def test_버려진_판은_돌려준다():
    mid, host, guest = staked_match()
    # 갱신 시각 트리거를 끄고 사흘 넘게 멈춘 예전 방식(가위바위보 없는) 판을 만든다.
    sql(f"set session_replication_role = replica; update public.matches set opening = null, clock = null, updated_at = now() - interval '4 days' where id = '{mid}'; set session_replication_role = origin;")
    sql('select public.mark_abandoned_matches();')
    assert row('matches', f"id = '{mid}'")['status'] == 'abandoned'
    assert wallet(host) == (1000000, 0) and wallet(guest) == (1000000, 0)



# --- 최종 검토 ------------------------------------------------------------------
def test_판돈_방의_상태는_앱이_되돌리거나_버릴_수_없다():
    host = account_user('되돌림'); guest = account_user('당하는이')
    mid, room = open_room(host, stake=10000)
    for status in ('abandoned', 'finished', 'playing'):
        # 대기 → 진행은 기존 시계 가드가 먼저 다른 문구로 막는다. 어느 쪽이든 거절되고 대기로 남는다.
        assert err(host, f"update public.matches set status = '{status}' where id = '{mid}';") != 'OK', status
        assert row('matches', f"id = '{mid}'")['status'] == 'waiting'
    assert 'invalid status' in err(host, f"update public.matches set status = 'abandoned' where id = '{mid}';")
    assert join(guest, room, stakes=True) == 'OK'
    start_play(mid, host, guest)
    # 시계 판은 기존 시계 가드가 먼저 막을 수 있어 문구 대신 거절과 상태로 본다.
    for status in ('abandoned', 'waiting'):
        assert err(host, f"update public.matches set status = '{status}' where id = '{mid}';") != 'OK', status
        assert row('matches', f"id = '{mid}'")['status'] == 'playing'
    assert client_finish(mid, host, 0) == 'OK'
    assert err(host, f"update public.matches set status = 'playing', turn_seat = 0 where id = '{mid}';") != 'OK'
    assert row('matches', f"id = '{mid}'")['status'] == 'finished'
    # 끝난 판은 서버도 되돌리지 못하므로(기존 좌석 가드) 정산 기록은 하나뿐이다.
    assert sql(f"select count(*) from public.match_settlements where match_id = '{mid}'") == '1'


def test_판돈_방은_가위바위보_없이_만들_수_없다():
    host = account_user('시계없음')
    assert 'invalid stake' in err(host, f"""insert into public.matches(code, host_uid, host_name, game, log, stake)
        values ('424242', '{host}', '방장', 'omok', '{{"rulesVersion":3,"moves":[]}}', 10000);""")


def test_상태를_빼고_끝내도_시간_초과면_정산된다():
    mid, host, guest = staked_match()
    server(f"update public.matches set clock = clock || jsonb_build_object('misses', '[2,0]'::jsonb, 'deadline', now() - interval '2 seconds') where id = '{mid}';")
    assert err(host, f"update public.matches set event_count = event_count + 1 where id = '{mid}';") == 'OK'
    m = row('matches', f"id = '{mid}'")
    assert m['status'] == 'finished' and m['end_reason'] == 'timeout', m
    assert settlement(mid) == 'settled' and wallet(guest) == (1100000, 0) and wallet(host) == (900000, 0)


def test_엿본_판돈과_다르면_참가하지_못한다():
    host = account_user('바꿔치기'); guest = account_user('속을뻔')
    _, room = open_room(host, stake=500000)
    assert 'stake changed' in err(guest, f"select 1 from public.join_match('{room}', '손님', null, 3, 'omok', true, 10000);")
    assert wallet(guest) == (1000000, 0)
    assert err(guest, f"select 1 from public.join_match('{room}', '손님', null, 3, 'omok', true, 500000);") == 'OK'


def test_내역의_잔액은_묶인_돈까지_더한_전체다():
    host = account_user('묶인채로')
    open_room(host, stake=500000)
    as_user(host, 'select public.claim_attendance();')
    last = json.loads(sql(f"select row_to_json(e) from public.wallet_entries e where uid = '{host}' order by id desc limit 1"))
    assert (last['kind'], last['balance_after']) == ('attendance', 1100000), last
    mid, h2, g2 = staked_match(names=('전체갑', '전체을'))
    server_timeout(mid, g2)
    open_room(account_user('딴방장'), stake=10000)
    assert results(h2, mid) == [['loss', -100000, name(g2), 'omok']]
    assert json.loads(as_user(g2, f"select public.match_money('{mid}');"))['balanceAfter'] == 1100000


def test_한_시간_넘은_판돈_대기_방은_쓸기가_지우고_돌려준다():
    host = account_user('잊은방장')
    mid, _ = open_room(host, stake=100000)
    fresh_host = account_user('새방장')
    fresh, _ = open_room(fresh_host, stake=10000)
    sql(f"set session_replication_role = replica; update public.matches set created_at = now() - interval '61 minutes' where id = '{mid}'; set session_replication_role = origin;")
    sql('select public.settlement_sweep();')
    assert row('matches', f"id = '{mid}'") is None and wallet(host) == (1000000, 0)
    assert row('matches', f"id = '{fresh}'") is not None and wallet(fresh_host) == (990000, 10000)


def test_쓸기는_한_판이_실패해도_나머지를_정산한다():
    bad, b_host, b_guest = staked_match(names=('깨진갑', '깨진을'))
    good, g_host, g_guest = staked_match(names=('멀쩡갑', '멀쩡을'))
    assert client_finish(bad, b_host, 0) == 'OK' and client_finish(good, g_host, 0) == 'OK'
    # 묶인 돈 기록이 어긋난 판은 정산 중 check에 걸린다.
    sql(f"update public.wallets set held = 0 where uid = '{b_guest}';")
    sql("update public.match_settlements set due_at = now() - interval '1 second';")
    sql('select public.settlement_sweep();')
    assert settlement(good) == 'settled' and wallet(g_host) == (1100000, 0)
    assert settlement(bad) == 'pending'


if __name__ == '__main__':
    run_tests(globals())
