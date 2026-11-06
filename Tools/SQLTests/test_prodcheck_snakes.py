"""운영 확인 SQL(prodcheck/snakes_online.sql)이 로컬 대역에서 기대한 RESULT를 내는지 본다. 운영에서 돌리기 전의 확인이다."""
import os
from harness import *

HERE = os.path.dirname(os.path.abspath(__file__))
SQL = open(os.path.join(HERE, 'prodcheck', 'snakes_online.sql')).read()
EXPECTED = 'RESULT' + SQL.split('-- 기대: RESULT')[1].split('\n')[0]


def test_운영_확인_SQL이_로컬_대역에서_기대한_결과를_낸다():
    r = sql(SQL, ok=False)
    line = next((l for l in r.stderr.splitlines() if 'RESULT' in l), r.stderr)
    got = 'RESULT' + line.split('RESULT', 1)[1] if 'RESULT' in line else line
    assert got.strip() == EXPECTED.strip(), (got, EXPECTED)
    # 맨 끝 예외로 모든 쓰기가 되돌아가 계정·방·판이 남지 않는다.
    assert sql("select count(*) from public.rooms where title = '뱀주사위 확인'") == '0'
    assert sql("select count(*) from public.matches where game = 'snakes'") == '0'


if __name__ == '__main__':
    run_tests(globals())
