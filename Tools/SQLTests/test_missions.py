"""P22c 오늘의 미션: 목록, 표·판 근거, 하루 한 번, 컴퓨터 상한과의 분리, 권한."""
import json, os, threading, uuid
from harness import (account_user, as_user, claims, err, join, new_user, open_room, row, run_tests, sql)

GAMES = ['yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes', 'apple']
REWARD = {'easy': 5000, 'medium': 20000, 'hard': 50000}
# claim_bot_reward(20261112)와 같은 게임별 최소 진행 시간(초). 사과 게임(20261121)은 기본 분기의 30초다.
MIN_SECONDS = {'yacht': 60, 'omok': 20, 'cuppong': 30, 'alkkagi': 30, 'archery': 30, 'matgo': 60, 'seotda': 60, 'snakes': 30,
               'apple': 30}
HERE = os.path.dirname(os.path.abspath(__file__))


def status(uid):
    return json.loads(as_user(uid, 'select public.wallet_status();'))


def entries(uid, kind='mission'):
    out = sql(f"select coalesce(json_agg(e order by e.id), '[]') from public.wallet_entries e where uid = '{uid}' and kind = '{kind}'")
    return json.loads(out)


def ticket(uid, game='omok', ago_seconds=600):
    """컴퓨터 대전 표. 최소 진행 시간을 지난 것처럼 발급 시각을 당긴다."""
    level = '1' if game == 'snakes' else 'normal'
    t = as_user(uid, f"select public.start_bot_game('{game}', '{level}');")
    sql(f"update public.bot_tickets set issued_at = now() - interval '{ago_seconds} seconds' where id = '{t}';")
    return t


def call(mission, t=None, m=None):
    args = [f"'{mission}'"]
    if t: args.append(f"p_ticket => '{t}'")
    if m: args.append(f"p_match => '{m}'")
    return f"select public.claim_mission({', '.join(args)});"


def claim(uid, mission, t=None, m=None):
    return json.loads(as_user(uid, call(mission, t, m)))


def refuse(uid, mission, t=None, m=None, anonymous=False):
    return err(uid, call(mission, t, m), anonymous=anonymous)


def today(uid):
    return json.loads(as_user(uid, 'select public.missions_today();'))


def server(q):
    """트리거를 끈 서버 쪽 쓰기. 판의 시각과 상태를 시험에 맞게 고친다."""
    sql(f"set session_replication_role = replica; {q} set session_replication_role = origin;")


def aged(mid, created_seconds=600, updated_seconds=0, state=None):
    sets = [f"created_at = now() - interval '{created_seconds} seconds'", f"updated_at = now() - interval '{updated_seconds} seconds'"]
    if state: sets.append(f"status = '{state}'")
    server(f"update public.matches set {', '.join(sets)} where id = '{mid}';")


def omok_match(game='omok'):
    """방장과 손님이 앉아 진행 중인 2좌석 판. 만든 지 10분 지난 것으로 둔다."""
    host = account_user('방장임'); guest = account_user('손님임')
    mid, room_code = open_room(host, game=game)
    assert join(guest, room_code, game=game) == 'OK'
    aged(mid)
    return mid, host, guest


def test_목록은_27줄이고_보상은_단계마다_정해져_있다():
    me = account_user('목록임')
    catalog = json.loads(as_user(me, 'select public.mission_catalog();'))
    assert len(catalog) == 27, len(catalog)
    # 게임은 허브 순서, 단계는 쉬움·보통·어려움 순서다(앱의 Mission.all과 같은 순서).
    assert [x['id'] for x in catalog] == [f'{g}.{t}' for g in GAMES for t in REWARD], catalog
    assert all(set(x) == {'id', 'game', 'tier', 'reward'} for x in catalog), catalog
    assert {x['id'] for x in catalog} == {f'{g}.{t}' for g in GAMES for t in REWARD}
    assert all(x['id'] == f"{x['game']}.{x['tier']}" and x['reward'] == REWARD[x['tier']] for x in catalog), catalog
    assert sum(x['reward'] for x in catalog) == 675000
    # 로그인하지 않은(익명 로그인) 앱도 목록은 읽는다.
    anon = new_user(anonymous=True)
    assert len(json.loads(as_user(anon, 'select public.mission_catalog();', anonymous=True))) == 27


def test_표를_근거로_보상을_받고_지갑과_내역에_남는다():
    me = account_user('미션임')
    assert today(me) == {'done': [], 'day': sql("select to_char((now() at time zone 'Asia/Seoul')::date, 'YYYY-MM-DD')")}
    t = ticket(me)
    r = claim(me, 'omok.easy', t=t)
    assert r == {'paid': 5000, 'balance': 1005000, 'done': ['omok.easy']}, r
    e = entries(me)
    assert len(e) == 1 and (e[0]['amount'], e[0]['balance_after'], e[0]['game'], e[0]['level'], e[0]['match_id']) \
        == (5000, 1005000, 'omok', 'easy', None), e
    c = row('mission_claims', f"uid = '{me}'")
    assert (c['mission'], c['paid'], c['ticket'], c['match_id']) == ('omok.easy', 5000, t, None), c
    assert c['day'] == sql('select public.kst_today()'), c
    assert status(me)['balance'] == 1005000
    assert today(me)['done'] == ['omok.easy']


def test_같은_날_다시_부르면_돈을_주지_않는다():
    me = account_user('두번임')
    t = ticket(me)
    assert claim(me, 'omok.medium', t=t)['paid'] == 20000
    again = claim(me, 'omok.medium', t=t)
    assert again == {'paid': 0, 'balance': 1020000, 'done': ['omok.medium']}, again
    # 다른 표를 가져와도 같은 미션은 하루 한 번이다.
    assert claim(me, 'omok.medium', t=ticket(me))['paid'] == 0
    assert status(me)['balance'] == 1020000 and len(entries(me)) == 1


def test_다음_날에는_다시_받고_오늘_목록에는_오늘_것만_있다():
    me = account_user('내일임')
    assert claim(me, 'yacht.hard', t=ticket(me, 'yacht'))['paid'] == 50000
    sql(f"update public.mission_claims set day = day - 1 where uid = '{me}';")
    assert today(me)['done'] == []
    r = claim(me, 'yacht.hard', t=ticket(me, 'yacht'))
    assert r == {'paid': 50000, 'balance': 1100000, 'done': ['yacht.hard']}, r
    assert sql(f"select count(*) from public.mission_claims where uid = '{me}'") == '2'


def test_한_표로_그_게임의_미션_셋을_모두_받는다():
    me = account_user('셋다임')
    t = ticket(me)
    paid = [claim(me, f'omok.{tier}', t=t)['paid'] for tier in ('easy', 'medium', 'hard')]
    assert paid == [5000, 20000, 50000], paid
    assert sorted(today(me)['done']) == ['omok.easy', 'omok.hard', 'omok.medium']
    assert status(me)['balance'] == 1075000


def test_아홉_게임의_미션을_모두_받으면_67만_5천_원이다():
    me = account_user('전부임')
    for game in GAMES:
        t = ticket(me, game)
        for tier in REWARD:
            assert claim(me, f'{game}.{tier}', t=t)['paid'] == REWARD[tier]
    assert status(me)['balance'] == 1675000
    assert len(today(me)['done']) == 27


def test_다른_게임_표와_남의_표와_없는_표와_24시간_지난_표는_거절한다():
    me = account_user('내표임'); you = account_user('남표임')
    assert 'invalid evidence' in refuse(me, 'omok.easy', t=ticket(me, 'yacht'))
    assert 'invalid evidence' in refuse(me, 'omok.easy', t=ticket(you))
    assert 'invalid evidence' in refuse(me, 'omok.easy', t=uuid.uuid4())
    assert 'invalid evidence' in refuse(me, 'omok.easy', t=ticket(me, ago_seconds=25 * 3600))
    assert status(me)['balance'] == 1000000 and today(me)['done'] == []
    assert sql('select count(*) from public.mission_claims') == '0'


def test_최소_진행_시간은_컴퓨터_보상과_같다():
    me = account_user('빨리임')
    for game, seconds in MIN_SECONDS.items():
        early = ticket(me, game, ago_seconds=seconds - 5)
        assert 'too early' in refuse(me, f'{game}.easy', t=early), game
        assert 'too early' in err(me, f"select public.claim_bot_reward('{early}');"), game
        ok = ticket(me, game, ago_seconds=seconds + 1)
        assert claim(me, f'{game}.easy', t=ok)['paid'] == 5000, game
        assert err(me, f"select public.claim_bot_reward('{ok}');") == 'OK', game


def test_사과_미션은_사과_컴퓨터_표로_받고_내역에_게임과_단계가_남는다():
    me = account_user('사과임')
    t = ticket(me, 'apple')
    paid = [claim(me, f'apple.{tier}', t=t)['paid'] for tier in ('easy', 'medium', 'hard')]
    assert paid == [5000, 20000, 50000], paid
    assert [(e['game'], e['level'], e['amount']) for e in entries(me)] == \
        [('apple', 'easy', 5000), ('apple', 'medium', 20000), ('apple', 'hard', 50000)]
    # 다른 게임의 표, 사과 표로 다른 게임 미션, 없는 판 근거는 거절한다(사과 온라인 판 근거는 test_apple_settle.py가 본다).
    you = account_user('사과남임')
    assert 'invalid evidence' in refuse(you, 'apple.easy', t=ticket(you, 'omok'))
    assert 'invalid evidence' in refuse(you, 'omok.easy', t=ticket(you, 'apple'))
    assert 'invalid evidence' in refuse(you, 'apple.easy', m=uuid.uuid4())
    assert today(you)['done'] == []


def test_컴퓨터_보상을_이미_청구한_표도_받는다():
    me = account_user('청구임')
    t = ticket(me)
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{t}');"))['paid'] == 15000
    r = claim(me, 'omok.hard', t=t)
    assert (r['paid'], r['balance']) == (50000, 1065000), r
    # 미션을 받은 표로 컴퓨터 보상을 받는 순서도 된다.
    t2 = ticket(me, 'yacht')
    assert claim(me, 'yacht.easy', t=t2)['paid'] == 5000
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{t2}');"))['paid'] == 15000


def test_진행_중인_판과_끝난_판을_근거로_받는다():
    mid, host, guest = omok_match()
    r = claim(host, 'omok.easy', m=mid)
    assert r == {'paid': 5000, 'balance': 1005000, 'done': ['omok.easy']}, r
    c = row('mission_claims', f"uid = '{host}'")
    assert (c['ticket'], c['match_id']) == (None, mid), c
    assert entries(host)[0]['match_id'] is None
    aged(mid, state='finished')
    r = claim(guest, 'omok.hard', m=mid)
    assert (r['paid'], r['balance'], r['done']) == (50000, 1050000, ['omok.hard']), r


def test_좌석에_앉지_않은_사람과_다른_게임_판은_거절한다():
    mid, host, guest = omok_match()
    other = account_user('구경꾼')
    assert 'invalid evidence' in refuse(other, 'omok.easy', m=mid)
    assert 'invalid evidence' in refuse(host, 'yacht.easy', m=mid)
    assert 'invalid evidence' in refuse(host, 'omok.easy', m=uuid.uuid4())
    # 대기 방과 버려진 판은 근거가 아니다.
    waiting, _ = open_room(other)
    aged(waiting)
    assert 'invalid evidence' in refuse(other, 'omok.easy', m=waiting)
    aged(mid, state='abandoned')
    assert 'invalid evidence' in refuse(host, 'omok.easy', m=mid)
    assert sql('select count(*) from public.mission_claims') == '0'


def test_판도_최소_진행_시간과_24시간을_본다():
    mid, host, guest = omok_match()
    aged(mid, created_seconds=10)
    assert 'too early' in refuse(host, 'omok.easy', m=mid)
    aged(mid, created_seconds=21)
    assert claim(host, 'omok.easy', m=mid)['paid'] == 5000
    # 마지막으로 움직인 지 24시간이 지난 판은 받지 않는다.
    aged(mid, created_seconds=30 * 3600, updated_seconds=25 * 3600, state='finished')
    assert 'invalid evidence' in refuse(guest, 'omok.easy', m=mid)
    aged(mid, created_seconds=30 * 3600, updated_seconds=23 * 3600, state='finished')
    assert claim(guest, 'omok.easy', m=mid)['paid'] == 5000


def test_3_4좌석_판은_좌석에_앉은_사람만_받는다():
    host = account_user('여럿장')
    rid = as_user(host, "select public.create_room('yacht', '여럿', 10000, 4::smallint, null);")
    people = [host]
    for i in range(2):
        g = account_user(f'손님{i}')
        assert err(g, f"select public.join_room('{rid}', null);") == 'OK'
        assert err(g, f"select public.set_ready('{rid}', true);") == 'OK'
        people.append(g)
    as_user(host, f"select public.add_room_bot('{rid}', 'normal');")
    out = json.loads(as_user(host, f"""select public.start_room('{rid}',
        '{{"formatVersion":1,"rulesVersion":2,"playerCount":4,"events":[]}}'::jsonb);"""))
    m = out['match']
    assert (m['seat_count'], m['guest_uid'], m['seat_uids'][3]) == (4, None, None), m
    aged(m['id'])
    for uid in people:
        assert claim(uid, 'yacht.easy', m=m['id'])['paid'] == 5000, uid
    other = account_user('구경꾼')
    assert 'invalid evidence' in refuse(other, 'yacht.easy', m=m['id'])
    assert 'invalid evidence' in refuse(people[1], 'omok.easy', m=m['id'])


def test_근거가_없거나_둘_다_주면_거절한다():
    mid, host, guest = omok_match()
    t = ticket(host)
    assert 'invalid evidence' in refuse(host, 'omok.easy')
    assert 'invalid evidence' in refuse(host, 'omok.easy', t=t, m=mid)
    assert status(host)['balance'] == 1000000


def test_모르는_미션은_거절한다():
    me = account_user('모름임')
    t = ticket(me)
    for mission in ('chess.easy', 'omok.expert', 'omok.normal', 'omok', 'omok.easy.x', ' omok.easy', 'OMOK.EASY', ''):
        assert 'invalid mission' in refuse(me, mission, t=t), mission
    assert 'invalid mission' in err(me, f"select public.claim_mission(null, '{t}');")
    assert status(me)['balance'] == 1000000


def anon_role(q):
    r = sql('set role anon;\n' + q, ok=False)
    return (r.stderr.strip().splitlines() or ['OK'])[0] if r.returncode else 'OK'


def test_anon_역할은_부르지_못하고_앱은_청구_표와_도우미에_닿지_못한다():
    me = account_user('권한임')
    t = ticket(me)
    for q in ('select public.mission_catalog();', f"select public.claim_mission('omok.easy', '{t}');", 'select public.missions_today();'):
        assert 'permission denied' in anon_role(q), q
    claim(me, 'omok.easy', t=t)
    assert 'permission denied' in err(me, 'select count(*) from public.mission_claims;')
    day = sql('select public.kst_today()')
    assert 'permission denied' in err(me, f"insert into public.mission_claims(uid, mission, day, paid) values ('{me}', 'omok.hard', '{day}', 0);")
    assert 'permission denied' in err(me, f"delete from public.mission_claims where uid = '{me}';")
    assert 'permission denied' in err(me, "select public.mission_reward('omok.easy');")
    assert 'permission denied' in err(me, "select public.mission_min_seconds('omok');")
    assert 'permission denied' in err(me, f"select public.mission_done('{me}', '{day}');")
    assert sql("select relrowsecurity from pg_class where oid = 'public.mission_claims'::regclass") == 't'
    # 앱은 지갑 내역에 미션 줄을 직접 넣지 못한다.
    assert err(me, f"insert into public.wallet_entries(uid, amount, balance_after, kind) values ('{me}', 1, 1, 'mission');") != 'OK'


def test_로그인하지_않은_사람과_지갑_없는_사람은_받지_못한다():
    anon = new_user(anonymous=True)
    assert 'account required' in refuse(anon, 'omok.easy', t=uuid.uuid4(), anonymous=True)
    assert 'account required' in err(anon, 'select public.missions_today();', anonymous=True)
    email = new_user(provider=None)
    assert 'account required' in refuse(email, 'omok.easy', t=uuid.uuid4())
    # Apple 신원은 있어도 계정을 만들지 않아 지갑이 없는 사람.
    fresh = new_user()
    assert 'account required' in refuse(fresh, 'omok.easy', t=uuid.uuid4())
    # 익명으로 앉은 판도 근거가 되지 않는다.
    host = new_user(anonymous=True); guest = new_user(anonymous=True)
    mid, room_code = open_room(host)
    assert join(guest, room_code) == 'OK'
    aged(mid)
    assert 'account required' in refuse(host, 'omok.easy', m=mid, anonymous=True)
    assert sql('select count(*) from public.mission_claims') == '0'


def test_미션_보상은_컴퓨터_하루_상한에_들지_않는다():
    me = account_user('상한임')
    t = ticket(me)
    for tier in REWARD:
        claim(me, f'omok.{tier}', t=t)
    assert status(me)['botToday'] == 0
    r = json.loads(as_user(me, f"select public.claim_bot_reward('{t}');"))
    assert (r['paid'], r['today']) == (15000, 15000), r
    # 컴퓨터 상한이 찬 날에도 미션 보상은 그대로 받는다.
    sql(f"insert into public.wallet_entries(uid, amount, balance_after, kind, game, level) values ('{me}', 485000, 0, 'bot', 'omok', 'hard');")
    assert status(me)['botToday'] == 500000
    assert claim(me, 'yacht.hard', t=ticket(me, 'yacht'))['paid'] == 50000
    assert status(me)['botToday'] == 500000
    assert json.loads(as_user(me, f"select public.claim_bot_reward('{ticket(me)}');"))['paid'] == 0


def test_동시에_불러도_한_번만_준다():
    me = account_user('동시임')
    t = ticket(me)
    count = 4
    barrier = threading.Barrier(count); results = [None] * count
    def go(i):
        barrier.wait()
        results[i] = sql(f"""begin; select set_config('request.jwt.claims', '{claims(me, False)}', true); set local role authenticated;
            select public.claim_mission('omok.hard', '{t}'); select pg_sleep(0.2); commit;""", ok=False)
    threads = [threading.Thread(target=go, args=(i,)) for i in range(count)]
    for th in threads: th.start()
    for th in threads: th.join()
    assert all(r.returncode == 0 for r in results), [r.stderr for r in results]
    paid = sorted(json.loads(next(l for l in r.stdout.splitlines() if l.startswith('{') and 'paid' in l))['paid'] for r in results)
    assert paid == [0, 0, 0, 50000], paid
    assert status(me)['balance'] == 1050000 and len(entries(me)) == 1
    assert sql(f"select count(*) from public.mission_claims where uid = '{me}'") == '1'


def test_계정을_지우면_청구_기록이_남지_않는다():
    me = account_user('탈퇴임'); you = account_user('남는임')
    claim(me, 'omok.easy', t=ticket(me)); claim(you, 'omok.easy', t=ticket(you))
    ghost = new_user()
    sql(f"set role service_role; select public.prepare_account_deletion('{me}', '{ghost}');")
    sql(f"delete from auth.users where id = '{me}';")
    assert sql(f"select count(*) from public.mission_claims where uid = '{me}'") == '0'
    assert sql(f"select count(*) from public.wallet_entries where uid = '{me}'") == '0'
    assert sql('select count(*) from public.mission_claims') == '1'


def test_내역_종류_제약은_예전_값을_그대로_받고_모르는_값을_막는다():
    me = account_user('종류임')
    for kind in ('start', 'attendance', 'bot', 'win', 'loss', 'mission'):
        sql(f"insert into public.wallet_entries(uid, amount, balance_after, kind) values ('{me}', 0, 0, '{kind}');")
    r = sql(f"insert into public.wallet_entries(uid, amount, balance_after, kind) values ('{me}', 0, 0, 'gift');", ok=False)
    assert r.returncode != 0 and 'wallet_entries_kind_check' in r.stderr, r.stderr


def test_운영_확인_SQL이_기대한_결과를_낸다():
    text = open(os.path.join(HERE, 'prodcheck', 'missions.sql')).read()
    expected = 'RESULT' + text.split('-- 기대: RESULT')[1].split('\n')[0]
    before = sql('select count(*) from public.mission_claims') + sql('select count(*) from public.wallet_entries')
    got = sql(text)
    assert got.strip() == expected.strip(), (got, expected)
    # 읽기만 하므로 아무것도 바뀌지 않는다.
    assert sql('select count(*) from public.mission_claims') + sql('select count(*) from public.wallet_entries') == before


if __name__ == '__main__':
    run_tests(globals())
