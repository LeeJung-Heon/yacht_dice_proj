"""운영 확인 SQL(prodcheck/funds_rules.sql)이 로컬 대역에서 기대한 RESULT를 내는지 본다. 운영에서 돌리기 전의 확인이다."""
import os
from harness import *

HERE = os.path.dirname(os.path.abspath(__file__))
SQL = open(os.path.join(HERE, 'prodcheck', 'funds_rules.sql')).read()
EXPECTED = 'RESULT' + SQL.split('-- 기대: RESULT')[1].split('\n')[0]


def counts():
    return sql("""select (select count(*) from public.rooms) || '/' || (select count(*) from public.room_notices) || '/'
                         || (select count(*) from public.wallets) || '/' || (select count(*) from auth.users)""")


def test_운영_확인_SQL이_로컬_대역에서_기대한_결과를_낸다():
    before = counts()
    r = sql(SQL, ok=False)
    line = next((l for l in r.stderr.splitlines() if 'RESULT' in l), r.stderr)
    got = 'RESULT' + line.split('RESULT', 1)[1] if 'RESULT' in line else line
    assert got.strip() == EXPECTED.strip(), (got, EXPECTED)
    assert counts() == before


def test_운영_확인_SQL은_읽기만_한다():
    # 읽기 전용 트랜잭션에서도 같은 결과를 낸다(쓰기가 하나라도 있으면 읽기 전용 오류가 먼저 난다).
    r = sql("begin transaction read only;\n" + SQL, ok=False)
    assert 'RESULT' in r.stderr and 'read-only' not in r.stderr, r.stderr


def test_권한이_풀리면_운영_확인이_알아챈다():
    sql("grant execute on function public.room_enforce_funds(uuid) to authenticated; grant select on public.room_notices to authenticated;")
    r = sql(SQL, ok=False)
    assert 'room_enforce_funds=-A' in r.stderr and 'grants=1' in r.stderr, r.stderr


def test_반영_전후_md5_표의_뒤_값이_지금_정의와_같고_이름마다_정의가_하나다():
    rows = [l.lstrip('- ').split() for l in SQL.splitlines() if l.startswith('--   ') and len(l.split()) == 4 and len(l.split()[-1]) == 32]
    assert len(rows) == 8, rows
    table = {name: after for name, before, after in rows}
    got = dict(l.split('|') for l in sql("""select p.oid::regprocedure::text, md5(p.prosrc) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname in ('stake_minimum', 'create_room', 'room_take_seat', 'set_room_stake',
              'room_reopen', 'rooms_sweep', 'matgo_settle', 'seotda_leave') order by 1""").splitlines())
    assert got == table, (got, table)
    assert all(before != after for name, before, after in rows)


if __name__ == '__main__':
    run_tests(globals())
