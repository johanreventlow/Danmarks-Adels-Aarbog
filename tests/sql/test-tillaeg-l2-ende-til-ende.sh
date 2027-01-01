#!/usr/bin/env bash
# Skriveren til øvrige oplysninger ende til ende (7b L2, opgave 5): en opdigtet, udgivet grundbog gennem de RIGTIGE programmer, fra udtræk til udgivelse,
# læst som gæst med sidens egne funktioner, fortrudt, udgivet igen og skjult. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server med
# unix-socket (python3, Rscript og node 22.15+ på stien):
#   PGHOST=<socket-mappe> bash tests/sql/test-tillaeg-l2-ende-til-ende.sh <database-præfiks>
# Kopiprogrammerne (faktatillaeg.py og faktatillaeg_binding.py) forbinder kun over en socket, så TCP afvises her.
# Baser: <præfiks>_grund (grundbogen), <præfiks>_p (arbejdskopien) og <præfiks>_k (den friske kopi til fornyet binding).
# Alle droppes efter succes og bevares ved fejl.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_L2_EE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,55}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe socket
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "${name}_grund" "$@" > "$tmp/grund.log" 2>&1 || { tail -15 "$tmp/grund.log" >&2; fail "${name}_grund kunne ikke bygges"; }; }
# Kernens fixtur bruger kilden -990061. Programmerne kræver et positivt id, så fixturen køres i en kopi med 990061.
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
findes() { [ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$1'")" = 1 ]; }
for b in grund p k; do ! findes "${name}_$b" || fail "basen ${name}_$b findes i forvejen; brug et andet præfiks, eller fjern den selv"; done
createdb "${name}_grund"
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
q -v gruppe=program -v program_l2=1 -f "$tmp/sql/test-tillaeg-kerne.sql"
python3 tests/sql/import-kontrol/tillaeg_l2_ende_til_ende.py "$name" "$tmp" || fail "prøven er rød; baserne ${name}_* er bevaret"
for b in grund p k; do dropdb --if-exists "${name}_$b"; done
echo "OK test-tillaeg-l2-ende-til-ende"
