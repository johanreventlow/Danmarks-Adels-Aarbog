#!/usr/bin/env bash
# Et tillæg og en redaktør på samme tid (#883 opgave 11b). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server (Rscript og python3 på stien):
#   bash tests/sql/test-tillaeg-to-sessioner.sh <database-præfiks> [cellernes navne]
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_TO_SESSIONER_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,24}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
# Standsepunkterne må aldrig nå en rigtig base.
! grep -l daa_teststop schema.sql db-migrations.sql db-rls.sql db-verify.sql || fail "et standsepunkt står i en fil til den rigtige base"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$1 kunne ikke bygges"; }; }
[ -z "$(psql -X -At -d postgres -c "SELECT 1 FROM pg_database WHERE starts_with(datname,'${name}_') LIMIT 1")" ] || fail "der findes baser med præfikset $name; brug et andet, eller fjern dem selv"
# Programmet kræver en kilde med positivt id, så fixturen køres i en kopi med 990061 (som i test-tillaeg-program.sh).
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
createdb "${name}_to"
q "${name}_to" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
q "${name}_to" -v gruppe=program -f "$tmp/sql/test-tillaeg-kerne.sql" -f "$tmp/sql/import-kontrol/tillaeg-to-sessioner-opsaet.sql" -f "$tmp/sql/import-kontrol/tillaeg-to-sessioner-stop.sql"
# Fixturens fremmede, halve import i samme kilde er ikke en del af prøven; den ville selv spærre for sletningerne. Skabelonen `ingen` har kun tillægget
# på grundlagets tekst, fordi et åbent tillæg med ny tekst også spærrer.
luk="SET session_replication_role=replica; UPDATE private.creation_import SET status='fortrudt' WHERE import_key="
q "${name}_to" -c "$luk'person-970-fremmed'"
createdb -T "${name}_to" "${name}_ingen"
q "${name}_ingen" -c "$luk'pp-lille'" -c "DELETE FROM public.program_proeve WHERE navn<>'to-ingen'"
q "${name}_to" -c "DELETE FROM public.program_proeve WHERE navn<>'pp-lille'"
python3 tests/sql/import-kontrol/tillaeg_to_sessioner.py "$name" "$tmp" "${@:2}" || fail "en prøve er rød; de røde cellers baser ${name}_c_* er bevaret"
for b in to_udgivet ingen_udgivet ingen to; do dropdb --if-exists "${name}_$b"; done
echo "OK test-tillaeg-to-sessioner"
