#!/usr/bin/env bash
# To opdigtede tillæg i samme base, hele vejen med de rigtige programmer (#883 opgave 12b): et uden ny bogtekst oven på en almindelig import (som 7b) og en
# opdigtet præsensliste om nulevende fra tekst til base. Udgives, læses som gæst og medlem; en omtalt person slettes helt, og det første tillæg fortrydes.
# Brug fra repo-roden på en lokal, disponibel PostgreSQL-server (Rscript og python3 på stien):
#   bash tests/sql/test-tillaeg-ende-til-ende.sh <database-præfiks>
# Derefter to præsenslister efter hinanden, der opretter nye personer (#883 opgave 12, tillaeg_to_lister.py): fire sager, hver i sin egen base.
# Baser: <præfiks>_grund (skabelonen), <præfiks>_p og <præfiks>_{a,b,c,d}_p. De droppes efter succes og bevares ved fejl. Prøven kører også over TCP (CI);
# dér springes målingen af de nye bånds virkning over, for den kræver en socket.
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
baser="grund p a_p b_p c_p d_p"
for b in $baser; do
  [ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='${name}_$b'")" = 0 ] || fail "basen ${name}_$b findes i forvejen; brug et andet præfiks, eller fjern den selv"
done
# Som test-tillaeg-program.sh: programmet kræver en kilde med et positivt id, så fixturen kører i en kopi, hvor -990061 er 990061.
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
q() { psql -X -q -v ON_ERROR_STOP=1 -d "${name}_grund" "$@" > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "${name}_grund kunne ikke bygges"; }; }
createdb "${name}_grund"
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
q -v gruppe=program -v program_grundlag=ingen -v ende_til_ende=1 -f "$tmp/sql/test-tillaeg-kerne.sql"
# De fire sager med to lister er uafhængige og kører samtidig med den første prøve, højst tre ad gangen. Baserne kopieres, før nogen af dem bruger skabelonen.
for b in a b c d; do createdb -T "${name}_grund" "${name}_${b}_p"; done
sag() {  # $1: basens bogstav, $2: sagen
  mkdir "$tmp/$1"
  python3 tests/sql/import-kontrol/tillaeg_to_lister.py "${name}_$1" "$tmp/$1" "$2" > "$tmp/$1.log" 2>&1
}
ee() { python3 tests/sql/import-kontrol/tillaeg_ende_til_ende.py "$name" "$tmp" > "$tmp/ee.log" 2>&1; }
roed=""
vent() {  # $1: pid, $2: navn, $3: loggen
  if wait "$1"; then cat "$3"; else cat "$3" >&2; roed="$roed $2"; fi
}
ee & p0=$!
sag a to_lister & p1=$!
sag b liste1_alene & p2=$!
vent "$p0" ende-til-ende "$tmp/ee.log"
sag c liste2_foer_liste1_udgivet & p3=$!
vent "$p2" liste1_alene "$tmp/b.log"
sag d redaktoer_foerst & p4=$!
vent "$p1" to_lister "$tmp/a.log"
vent "$p3" liste2_foer_liste1_udgivet "$tmp/c.log"
vent "$p4" redaktoer_foerst "$tmp/d.log"
[ -z "$roed" ] || fail "rød:$roed; baserne ${name}_* er bevaret"
for b in $baser; do dropdb "${name}_$b"; done
echo "OK test-tillaeg-ende-til-ende"
