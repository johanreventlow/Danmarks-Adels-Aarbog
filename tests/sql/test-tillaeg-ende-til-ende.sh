#!/usr/bin/env bash
# To opdigtede tillæg i samme base, hele vejen med de rigtige programmer (#883 opgave 12b): et uden ny bogtekst oven på en almindelig import (som 7b) og en
# opdigtet præsensliste om nulevende fra tekst til base. Udgives, læses som gæst og medlem; en omtalt person slettes helt, og det første tillæg fortrydes.
# Brug fra repo-roden på en lokal, disponibel PostgreSQL-server (Rscript og python3 på stien):
#   bash tests/sql/test-tillaeg-ende-til-ende.sh <database-præfiks>
# Baser: <præfiks>_grund (skabelonen) og <præfiks>_p. De droppes efter succes og bevares ved fejl. Prøven kører også over TCP (CI).
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_ENDE_TIL_ENDE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,55}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for b in grund p; do
  [ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='${name}_$b'")" = 0 ] || fail "basen ${name}_$b findes i forvejen; brug et andet præfiks, eller fjern den selv"
done
# Som test-tillaeg-program.sh: programmet kræver en kilde med et positivt id, så fixturen kører i en kopi, hvor -990061 er 990061.
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
q() { psql -X -q -v ON_ERROR_STOP=1 -d "${name}_grund" "$@" > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "${name}_grund kunne ikke bygges"; }; }
createdb "${name}_grund"
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
q -v gruppe=program -v program_grundlag=ingen -v ende_til_ende=1 -f "$tmp/sql/test-tillaeg-kerne.sql"
python3 tests/sql/import-kontrol/tillaeg_ende_til_ende.py "$name" "$tmp" || fail "prøven er rød; baserne ${name}_grund og ${name}_p er bevaret"
for b in p grund; do dropdb "${name}_$b"; done
echo "OK test-tillaeg-ende-til-ende"
