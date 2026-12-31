#!/usr/bin/env bash
# Kørescriptet tools/praesensliste-import/liste.py hele vejen med den opdigtede præsensliste fra test-tillaeg-ende-til-ende.sh (#883): hvert trin uden flag, med
# flag og igen, med brudt forbindelse, forkert base, ændret plan og en person, der ville blive synlig; udgivet, efterset og fortrudt. Prod-vejen prøves mod en lokal base.
# Brug fra repo-roden på en lokal, disponibel PostgreSQL-server over en unix-socket, som superbruger (Rscript og python3 på stien):
#   bash tests/sql/test-praesensliste-import.sh <database-præfiks>
# Baser: <præfiks>_grund (skabelonen), <præfiks>_p og <præfiks>_prod. De droppes efter succes og bevares ved fejl. TCP kan ikke bruges: --kopi kræver en socket.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "PRAESENSLISTE_IMPORT_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,55}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe socket
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for b in grund p prod; do
  [ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='${name}_$b'")" = 0 ] || fail "basen ${name}_$b findes i forvejen; brug et andet præfiks, eller fjern den selv"
done
# Som test-tillaeg-program.sh: programmet kræver en kilde med et positivt id, så fixturen kører i en kopi, hvor -990061 er 990061.
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
q() { psql -X -q -v ON_ERROR_STOP=1 -d "${name}_grund" "$@" > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "${name}_grund kunne ikke bygges"; }; }
createdb "${name}_grund"
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
q -v gruppe=program -v program_grundlag=ingen -v ende_til_ende=1 -f "$tmp/sql/test-tillaeg-kerne.sql"
python3 tests/sql/import-kontrol/praesensliste_import.py "$name" "$tmp" || fail "prøven er rød; baserne ${name}_* er bevaret"
for b in p prod grund; do dropdb "${name}_$b"; done
echo "OK test-praesensliste-import"
