#!/usr/bin/env bash
# apply_reimport.R --luk-frist hele vejen gennem en pseudoterminal mod en rigtig base (#883). Brug fra repo-roden på en lokal, disponibel
# PostgreSQL-server (Rscript og python3 på stien):
#   bash tests/sql/test-luk-frist-terminal.sh <database-præfiks>
# Basen <præfiks>_t bygges af schema.sql, db-rls.sql og kernens gruppe frist_terminal. Den droppes efter succes og bevares ved fejl.
# Uden en server eller uden Rscript springes prøven tydeligt over; i CI er det en fejl.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "LUK_FRIST_TERMINAL_FAIL: $1" >&2; exit 1; }
spring() { [ -z "${CI:-}" ] || fail "$1"; echo "SPRUNGET test-luk-frist-terminal: $1"; exit 0; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,55}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
command -v Rscript > /dev/null || spring "Rscript findes ikke"
command -v psql > /dev/null || spring "psql findes ikke"
psql -X -At -d postgres -c "SELECT 1" > /dev/null 2>&1 || spring "ingen lokal PostgreSQL-server"
lokal_server postgres
export PGHOST="${PGHOST:-$(psql -X -At -d postgres -c "SELECT split_part(current_setting('unix_socket_directories'),',',1)")}"
export PGPORT="${PGPORT:-5432}"
unset DAA_REIMPORT_ACTOR_ID
base="${name}_t"
[ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$base'")" = 0 ] || fail "basen $base findes i forvejen; brug et andet præfiks"
createdb "$base"
ud=$(psql -X -q -v ON_ERROR_STOP=1 -d "$base" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql 2>&1) || { printf '%s\n' "$ud" | tail -5 >&2; fail "$base kunne ikke bygges"; }
ud=$(psql -X -q -v ON_ERROR_STOP=1 -d "$base" -v gruppe=frist_terminal -f tests/sql/test-tillaeg-kerne.sql 2>&1) || { printf '%s\n' "$ud" | tail -5 >&2; fail "fixturen i $base fejlede"; }
python3 tests/sql/import-kontrol/luk_frist_terminal.py "$base" || fail "en prøve er rød; basen $base er bevaret"
dropdb "$base"
echo "OK test-luk-frist-terminal"
