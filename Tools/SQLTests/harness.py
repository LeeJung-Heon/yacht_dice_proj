"""로컬 PostgreSQL 위에서 Supabase 마이그레이션을 시험하는 도구. run.sh가 띄운 서버에만 붙는다(운영 접속 없음)."""
import json, os, subprocess, sys, traceback, uuid

PSQL = [os.environ['PG_BIN'] + '/psql', '-XAtq', '-h', os.environ['PG_SOCK'], '-p', os.environ['PG_PORT'],
        '-U', 'postgres', '-v', 'ON_ERROR_STOP=1']
DB = None
# 클라이언트 메시지와 인코딩도 고정해 출력이 늘 UTF-8 영어다.
ENV = {**os.environ, 'LC_ALL': 'C', 'LANG': 'C', 'PGCLIENTENCODING': 'UTF8'}


def fresh(name):
    """템플릿에서 새 DB를 만들어 이후 호출의 대상으로 삼는다."""
    global DB
    subprocess.run(PSQL + ['-d', 'postgres', '-c', f'drop database if exists {name}'], capture_output=True)
    r = subprocess.run(PSQL + ['-d', 'postgres', '-c', f'create database {name} template base'], capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    DB = name


def sql(q, ok=True):
    r = subprocess.run(PSQL + ['-d', DB], input=q.encode(), capture_output=True, env=ENV)
    r.stdout = r.stdout.decode('utf-8', 'replace'); r.stderr = r.stderr.decode('utf-8', 'replace')
    if ok and r.returncode:
        raise RuntimeError(r.stderr.strip())
    return r.stdout.strip() if ok else r


def claims(uid, anonymous):
    return json.dumps({'sub': str(uid), 'role': 'authenticated', 'is_anonymous': anonymous})


def as_user(uid, q, anonymous=False, ok=True):
    """운영 PostgREST처럼 authenticated 역할과 JWT 내용을 설정한 채 실행한다."""
    prefix = f"select set_config('request.jwt.claims', '{claims(uid, anonymous)}', false);\nset role authenticated;\n"
    r = sql(prefix + q, ok)
    if ok:
        return r.splitlines()[-1] if r else ''
    return r


def err(uid, q, anonymous=False):
    """성공하면 'OK', 실패하면 첫 오류 줄."""
    r = as_user(uid, q, anonymous, ok=False)
    return (r.stderr.strip().splitlines() or ['OK'])[0] if r.returncode else 'OK'


def new_user(anonymous=False, provider='apple'):
    """익명이 아니면 기본으로 Sign in with Apple 신원을 붙인다. provider=None이면 신원 없는(예: 이메일) 사용자다."""
    uid = str(uuid.uuid4())
    sql(f"insert into auth.users(id, is_anonymous) values ('{uid}', {str(anonymous).lower()});")
    if not anonymous and provider:
        sql(f"insert into auth.identities(user_id, provider) values ('{uid}', '{provider}');")
    return uid


def row(table, where):
    out = sql(f"select row_to_json(t) from public.{table} t where {where}")
    return json.loads(out) if out else None


def run_tests(namespace):
    """이 모듈의 test_* 함수를 각자 새 DB에서 돌린다. 실패가 있으면 1로 끝낸다."""
    failed = 0
    tests = [(n, f) for n, f in namespace.items() if n.startswith('test_') and callable(f)]
    # 한글 시험 이름은 63바이트 이름 제한에서 글자 중간이 잘리므로 DB 이름은 번호로 둔다.
    for index, (name, fn) in enumerate(tests):
        fresh(f't{index}')
        try:
            fn()
            print(f'PASS {name}')
        except Exception:
            failed += 1
            print(f'FAIL {name}')
            traceback.print_exc()
    sys.exit(1 if failed else 0)


# --- 경기 도우미 ---------------------------------------------------------------
import random


def code():
    return f'{random.randint(0, 999999):06d}'


def account_user(nickname):
    """닉네임을 정한 계정 사용자."""
    uid = new_user()
    as_user(uid, 'select public.ensure_account();')
    as_user(uid, f"select public.set_nickname('{nickname}');")
    return uid


def open_room(host, game='omok', version=3, anonymous=None, room_code=None, stake=None):
    """방장이 대기 방을 만든다. anonymous가 None이면 auth.users의 값을 따른다."""
    if anonymous is None:
        anonymous = sql(f"select is_anonymous from auth.users where id = '{host}'") == 't'
    room_code = room_code or code()
    log = ('{"formatVersion":1,"rulesVersion":2,"playerCount":2,"events":[]}' if game == 'yacht'
           else f'{{"rulesVersion":{version},"moves":[]}}')
    mid = as_user(host, f"""insert into public.matches(code, host_uid, host_name, game, log, opening, stake)
        values ('{room_code}', '{host}', '방장', '{game}', '{log}', '{{"round":1,"thrown":[false,false]}}', {stake or 'null'}) returning id;""",
                  anonymous=anonymous)
    return mid, room_code


def join(guest, room_code, game='omok', version=3, anonymous=None, stakes=False):
    if anonymous is None:
        anonymous = sql(f"select is_anonymous from auth.users where id = '{guest}'") == 't'
    v = 2 if game == 'yacht' else version
    # 새 앱은 참가 확인 카드에서 본 판돈을 함께 보낸다.
    seen = sql(f"select coalesce(stake::text, 'null') from public.matches where code = '{room_code}' and status = 'waiting'") or 'null'
    tail = f', true, {seen}' if stakes else ''
    return err(guest, f"select 1 from public.join_match('{room_code}', '손님', null, {v}, '{game}'{tail});", anonymous=anonymous)


def start_play(mid, host, guest):
    """양쪽이 화면에 있고 방장이 바위, 손님이 가위를 내 방장이 먼저 둔다."""
    for u in (host, guest):
        anon = sql(f"select is_anonymous from auth.users where id = '{u}'") == 't'
        as_user(u, f"select public.match_presence('{mid}', true);", anonymous=anon)
    ha = sql(f"select is_anonymous from auth.users where id = '{host}'") == 't'
    ga = sql(f"select is_anonymous from auth.users where id = '{guest}'") == 't'
    as_user(host, f"select public.rps_throw('{mid}', 0::smallint);", anonymous=ha)
    as_user(guest, f"select public.rps_throw('{mid}', 2::smallint);", anonymous=ga)
    as_user(host, f"select public.rps_choose('{mid}', true);", anonymous=ha)
    m = row('matches', f"id = '{mid}'")
    assert m['turn_seat'] == 0 and m['clock']['phase'] == 'play', m
