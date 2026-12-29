#!/usr/bin/env bash
# Importprogrammet mod en rigtig base (#883 opgave 11a): apply_reimport.R --tillaeg udgiver og fortryder opdigtede tillæg. Brug fra repo-roden på en lokal,
# disponibel PostgreSQL-server (Rscript og python3 på stien):
#   bash tests/sql/test-tillaeg-program.sh <database-præfiks> [prøvernes navne]
# Med TILLAEG_KRAEV_TID=1 skal 800 oplysninger på 137 personer være udgivet på højst 20 sekunder med 30 ms forsinkelse pr. tur; ellers skrives tiden kun ud,
# for den afhænger af, hvad maskinen ellers laver. Antallet af kald prøves altid.
# Med TILLAEG_PROGRAM_SKABELON=<base> bruges en kopi af den i stedet for en frisk base: prøverne skal også være grønne på en base, der er opgraderet fra prods
# SQL (fx <præfiks>_p fra test-tillaeg-kerne-upgrade.sh). Basen læses kun.
# Baser: <præfiks>_ren (skema og rettigheder), _lille, _stor, _grund, _grundny og _nye (de opdigtede tillæg) og _p (én kopi pr. prøve). De droppes efter succes og bevares ved fejl.
# Over TCP (CI) kan --lokal-kopi ikke bruges; de prøver, der kræver en socket, skrives ud som SPRUNGET.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_PROGRAM_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,55}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$1 kunne ikke bygges"; }; }
# Kernens fixtur bruger kilden -990061, som ingen rigtig kilde kan have. Programmet kræver et positivt id, så prøven kører fixturen i en kopi med 990061.
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
findes() { [ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$1'")" = 1 ]; }
for b in ren lille stor grund grundny nye p; do ! findes "${name}_$b" || fail "basen ${name}_$b findes i forvejen; brug et andet præfiks, eller fjern den selv"; done
if [ -n "${TILLAEG_PROGRAM_SKABELON:-}" ]; then
  [ "$(psql -X -At -d "$TILLAEG_PROGRAM_SKABELON" -c "SELECT to_regprocedure('public.red_tillaeg_afslut(uuid)') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM private.creation_import)")" = t ] \
    || fail "TILLAEG_PROGRAM_SKABELON skal være en base med blokken tillaeg-kerne og uden importer"
  createdb -T "$TILLAEG_PROGRAM_SKABELON" "${name}_ren"
else
  createdb "${name}_ren"
  q "${name}_ren" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
fi
for b in lille stor grund grundny nye; do createdb -T "${name}_ren" "${name}_$b"; done
q "${name}_lille" -v gruppe=program -f "$tmp/sql/test-tillaeg-kerne.sql"
q "${name}_stor" -v gruppe=program -v program_stor=1 -f "$tmp/sql/test-tillaeg-kerne.sql"
q "${name}_grund" -v gruppe=program -v program_grundlag=ingen -f "$tmp/sql/test-tillaeg-kerne.sql"
q "${name}_grundny" -v gruppe=program -v program_grundlag=ny -f "$tmp/sql/test-tillaeg-kerne.sql"
q "${name}_nye" -v gruppe=program -v program_nye=1 -f "$tmp/sql/test-tillaeg-kerne.sql"
python3 tests/sql/import-kontrol/tillaeg_program.py "$name" "$tmp" "${@:2}" || fail "en prøve er rød; baserne ${name}_* er bevaret"
for b in p nye grundny grund stor lille ren; do dropdb --if-exists "${name}_$b"; done
echo "OK test-tillaeg-program"
