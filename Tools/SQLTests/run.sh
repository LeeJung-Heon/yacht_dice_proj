#!/bin/zsh
# 마이그레이션을 임시 로컬 PostgreSQL 17에 올려 Tools/SQLTests/test_*.py를 돌린다. 운영에는 닿지 않는다.
# 사용: Tools/SQLTests/run.sh [test_파일이름.py ...]
set -u
ROOT=${0:A:h:h:h}
export PYTHONDONTWRITEBYTECODE=1
export PG_BIN=${PG_BIN:-/opt/homebrew/opt/postgresql@17/bin}
export PG_PORT=${PG_PORT:-55490}
WORK=$(mktemp -d /private/tmp/yacht-sqltests.XXXXXX)
export PG_SOCK=$WORK/sock
mkdir -p $PG_SOCK
cleanup() { $PG_BIN/pg_ctl -D $WORK/data stop -m fast >/dev/null 2>&1; rm -rf $WORK; }
trap cleanup EXIT
$PG_BIN/initdb -D $WORK/data -U postgres --locale=C --encoding=UTF8 >/dev/null 2>&1 || { echo "initdb 실패"; exit 1; }
$PG_BIN/pg_ctl -D $WORK/data -o "-p $PG_PORT -k $PG_SOCK -c listen_addresses='' -c lc_messages=C" -l $WORK/log start -w >/dev/null || { cat $WORK/log; exit 1; }
P=($PG_BIN/psql -XAtq -h $PG_SOCK -p $PG_PORT -U postgres -v ON_ERROR_STOP=1)
$P -d postgres -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;" -c "create database base" >/dev/null || exit 1
$P -d base -f $ROOT/Tools/SQLTests/stub.sql >/dev/null 2>$WORK/err || { cat $WORK/err; exit 1; }
for f in $ROOT/supabase/migrations/*.sql(on); do
  # 확장은 대역이 스키마로 대신한다.
  grep -v '^create extension' $f | $P -d base >/dev/null 2>$WORK/err || { echo "마이그레이션 실패: ${f:t}"; cat $WORK/err; exit 1; }
done
$P -d base -f $ROOT/Tools/SQLTests/seed.sql >/dev/null 2>$WORK/err || { cat $WORK/err; exit 1; }
tests=("$@"); [ ${#tests[@]} -eq 0 ] && tests=($ROOT/Tools/SQLTests/test_*.py(N:t))
failed=0
for t in $tests; do
  echo "== $t"
  ( cd $ROOT/Tools/SQLTests && python3 $t ) || failed=1
done
[ $failed -eq 0 ] && echo "SQL TESTS PASS" || { echo "SQL TESTS FAIL"; exit 1; }
