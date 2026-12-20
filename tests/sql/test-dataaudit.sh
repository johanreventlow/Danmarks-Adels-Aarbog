#!/usr/bin/env bash
# Prøver tools/dataaudit på en frisk, syntetisk base: ren base giver 0 fund; hver pålidelig kontrol finder præcis sin
# plantede fejl; ingen kontrol (heller ikke kandidatlisterne) viser en levende, ukendt, privat eller staged person.
# Basen oprettes og droppes af testen selv; ikke-lokal PGHOST afvises.
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${PGHOST:-}" in ""|localhost|127.0.0.1|/*) ;; *) echo "DATAAUDIT_TEST: afviser ikke-lokal PGHOST" >&2; exit 2;; esac
unset PGOPTIONS
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
db="dataaudit_test_$$_$RANDOM"
fail() { echo "DATAAUDIT_TEST_FAIL: $1 (base $db står tilbage)" >&2; exit 1; }
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" >/dev/null 2>"$tmpd/err" || { tail -8 "$tmpd/err" >&2; fail "opsætning: $*"; }; }
python3 tools/dataaudit/audit.py --tjek
createdb "$db"
q -f tests/sql/evidence-promotion-bootstrap.sql
q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
q -f schema.sql; q -f db-rls.sql

createdb -T "$db" "${db}_ren"
psql -X -q -v ON_ERROR_STOP=1 -d "${db}_ren" -f tests/sql/fixtures/dataaudit-plantet.sql >/dev/null || fail "ren fixture"
PGDATABASE="${db}_ren" python3 tools/dataaudit/audit.py --ud "$tmpd/ren" > "$tmpd/ren.txt" || { cat "$tmpd/ren.txt"; fail "ren base skal give exit 0"; }

q -v plant=1 -f tests/sql/fixtures/dataaudit-plantet.sql
rc=0; PGDATABASE="$db" python3 tools/dataaudit/audit.py --ud "$tmpd/ud" > "$tmpd/ud.txt" || rc=$?
[ "$rc" = 1 ] || { cat "$tmpd/ud.txt"; fail "plantede fejl skal give exit 1, fik $rc"; }
psql -X -At -F, -d "$db" -c "SELECT kontrol, noegle FROM dataaudit_forventet" > "$tmpd/forventet.csv"
psql -X -At -d "$db" -c "SELECT pid FROM dataaudit_lukket" > "$tmpd/lukket.txt"
python3 tests/sql/fixtures/dataaudit-sammenlign.py "$tmpd" || fail "fund afviger fra det ventede"
dropdb "$db"; dropdb "${db}_ren"
echo "DATAAUDIT_TEST_OK"
