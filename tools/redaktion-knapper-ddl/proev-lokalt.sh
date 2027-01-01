#!/usr/bin/env bash
# »Fjern forholdet« og »+ Nyt våben« (#552, #555): prøver koer-blok.zsh fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod, en kopi af
# prod eller et rigtigt dump. Fra repo-roden:
#   bash tools/redaktion-knapper-ddl/proev-lokalt.sh <nyt præfiks> <ny arbejdsmappe>
# Kræver zsh og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe). Basen <præfiks>_k er en frisk base af checkoutet, hvor
# tilbagerulningen har fjernet blokken; at det svarer til prods SQL, viser tests/sql/test-redaktion-knapper-upgrade.sh. Baserne (<præfiks>_k og generalprøvernes
# knap_gptest_<stempel>) bevares; prøven sletter ingen baser.
set -euo pipefail
navn=${1:?nyt præfiks}
mappe=${2:?ny arbejdsmappe}
fail() { echo "PROEV_FEJL: $1" >&2; exit 1; }
[[ "$navn" =~ ^[a-z][a-z0-9_]{0,30}$ ]] || fail "ugyldigt præfiks"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=../../tests/sql/import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe socket
export PSQLRC=/dev/null
lokal_server postgres
[ ! -e "$mappe" ] || fail "$mappe findes allerede"
mkdir -p "$mappe"
mappe=$(cd "$mappe" && pwd)
base="${navn}_k"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }

# Stand-in for kraev-frisk; den rigtige nås aldrig i testtilstand.
printf '#!/bin/sh\n[ "$1" = kraev-frisk ] && [ ! -e "%s/gammel-kopi" ]\n' "$mappe" > "$mappe/kraev.sh"
chmod +x "$mappe/kraev.sh"

# koer <ventet exit> <ventet tekst> <argumenter…>. Hver linje skal have en af de tilladte former, og hverken adgangskoden i miljøet eller basens
# tekster må komme ud.
n=0; miljoe=()
koer() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1))
  env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" KNAPPER_DDL_TEST=1 KNAPPER_DDL_PRIVAT_ROD="$mappe/privat" KNAPPER_DDL_KRAEV="$mappe/kraev.sh" \
    env ${miljoe[@]+"${miljoe[@]}"} zsh tools/redaktion-knapper-ddl/koer-blok.zsh "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/redaktion-knapper-ddl/koer-blok\.zsh --.*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qE 'falsk-adgangskode|Prøvefleth' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen eller miljøet"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E '^(MAAL|ANTAL (fri_disk|laas))' "$mappe/ud-$n.txt" | sed 's/^/    /'; }
katalog() { q "$base" -f tests/sql/inspect-catalog-parity.sql > "$1"; }
ens() { katalog "$mappe/nu"; cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | head -10 >&2; fail "$2: kataloget er ændret"; }; }

# Basen: opdigtede personer og slægter.
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$base'")" = 0 ] || fail "$base findes; vælg et nyt præfiks"
createdb "$base"
q "$base" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql -f tests/sql/fixtures/person-kreds-622-data.sql \
  -c "ALTER DATABASE \"$base\" SET jit = off" > "$mappe/byg.log" 2>&1 || { tail -5 "$mappe/byg.log" >&2; fail "basen kunne ikke bygges"; }
# Testdataene har med vilje et barn i to fødselsfamilier. Det forbyder basen, så et dump med det kan ikke indlæses; her bliver kun den første tilbage.
q "$base" -c "SET session_replication_role = replica" -c "DELETE FROM public.family_member a USING public.family_member b
  WHERE a.rolle = 'barn' AND b.rolle = 'barn' AND a.person_id = b.person_id AND a.family_id > b.family_id"
katalog "$mappe/kat-head"
q "$base" -1 -f tools/redaktion-knapper-ddl/fortryd.sql > /dev/null
q "$base" -c 'VACUUM ANALYZE'
katalog "$mappe/kat-foer"

# 1. Før enhver forbindelse
koer 0 'OK toerloeb: '
koer 0 'OK toerloeb fortryd-ddl: ' fortryd-ddl
koer 2 'Brug: ' --ukendt
koer 2 'Brug: ' --jeg-mener-det fortryd-ddl
miljoe=(PGHOST=localhost); koer 1 'STOP KNAP_IKKE_LOKAL' --foer
miljoe=(KNAPPER_DDL_TEST=0); koer 2 'STOP KNAP_TESTFLAG' --jeg-mener-det; miljoe=()
touch "$mappe/gammel-kopi"; koer 1 'STOP KNAP_INGEN_FRISK_KOPI' --jeg-mener-det; mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
ens "$mappe/kat-foer" "trin 1"
echo "OK 1 argumenter, tørløb, testflag, kun lokal socket og krav om frisk kopi"

# 2. Før-kontrol, backup og generalprøve
koer 0 'BEMÆRK KNAP_INGEN_BACKUP' --foer
koer 0 'OK backup: ' --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' --foer
koer 0 'OK generalproeve: ' --generalproeve "$dump"; vis
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve"

# 3. En åben import stopper alt; derefter udrulning, efterkontrol og tilbagerulning
sql() { q "$base" -c 'BEGIN' -c 'SET LOCAL session_replication_role = replica' -c "$1" -c COMMIT > /dev/null; }
sql "INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'open','{}',1,'px',repeat('a',64))"
koer 1 'FEJL KNAP_FOER_IMPORT' --jeg-mener-det
skrev 'STOP KNAP_RULLET_TILBAGE'
sql "DELETE FROM private.reimport_batch WHERE profile_id = 'px'"
ens "$mappe/kat-foer" "de afviste udrulninger"
koer 0 'OK udrulning: ' --jeg-mener-det; vis
ens "$mappe/kat-head" "udrulningen"
koer 1 'FEJL KNAP_FOER_FINDES' --jeg-mener-det
koer 0 'OK efter: ' --efter
echo "OK 3 stop ved en åben import, udrulning, genkørsel og efterkontrol"

# 4. Efterkontrollen er vågen: kan en gæst kalde en af funktionerne, skal den stoppe
q "$base" -c "GRANT EXECUTE ON FUNCTION public.red_opret_vaaben(text,text) TO anon"
koer 1 'STOP KNAP_EFTER' --efter
q "$base" -c "REVOKE EXECUTE ON FUNCTION public.red_opret_vaaben(text,text) FROM anon"
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
ens "$mappe/kat-foer" "tilbagerulningen"
koer 0 'OK foer: ' --foer
echo "OK 4 efterkontrollen fanger en åben funktion, og tilbagerulningen giver kataloget fra før"
echo "Baserne bevares: $base og knap_gptest_*"
echo "OK proev-lokalt"
