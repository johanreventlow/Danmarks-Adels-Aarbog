#!/usr/bin/env bash
# Udsnit af registret (#622 punkt 1b, trin 1): prøver koer-blok.zsh fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod, en kopi af
# prod eller et rigtigt dump. Fra repo-roden:
#   bash tools/udsnit-622-ddl/proev-lokalt.sh <nyt præfiks> <ny arbejdsmappe>
# Kræver zsh og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe). Basen <præfiks>_k er en frisk base af checkoutet, hvor
# tilbagerulningen har fjernet blokken; at det svarer til prods SQL, viser tests/sql/test-udsnit-622-upgrade.sh. Baserne (<præfiks>_k og generalprøvernes
# uds_gptest_<stempel>) bevares; prøven sletter ingen baser.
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
  env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" UDSNIT_DDL_TEST=1 UDSNIT_DDL_PRIVAT_ROD="$mappe/privat" UDSNIT_DDL_KRAEV="$mappe/kraev.sh" \
    env ${miljoe[@]+"${miljoe[@]}"} zsh tools/udsnit-622-ddl/koer-blok.zsh "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/udsnit-622-ddl/koer-blok\.zsh --.*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qE 'falsk-adgangskode|Prøvefleth' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen eller miljøet"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E '^(MAAL|ANTAL (gaest|proevede|kald|laas))' "$mappe/ud-$n.txt" | sed 's/^/    /'; }
katalog() { q "$base" -f tests/sql/inspect-catalog-parity.sql > "$1"; }
ens() { katalog "$mappe/nu"; cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | head -10 >&2; fail "$2: kataloget er ændret"; }; }

# Basen: de samme opdigtede slægter, skjulte personer og dobbelte poster som i tests/sql/test-udsnit-622.sh.
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$base'")" = 0 ] || fail "$base findes; vælg et nyt præfiks"
createdb "$base"
q "$base" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql -f tests/sql/fixtures/person-kreds-622-data.sql -f tests/sql/fixtures/udsnit-622-data.sql \
  -c "ALTER DATABASE \"$base\" SET jit = off" > "$mappe/byg.log" 2>&1 || { tail -5 "$mappe/byg.log" >&2; fail "basen kunne ikke bygges"; }
# Testdataene har med vilje et barn i to fødselsfamilier. Det forbyder basen, så et dump med det kan ikke indlæses; her bliver kun den første tilbage.
q "$base" -c "SET session_replication_role = replica" -c "DELETE FROM public.family_member a USING public.family_member b
  WHERE a.rolle = 'barn' AND b.rolle = 'barn' AND a.person_id = b.person_id AND a.family_id > b.family_id"
katalog "$mappe/kat-head"
q "$base" -1 -f tools/udsnit-622-ddl/fortryd.sql > /dev/null
q "$base" -c 'VACUUM ANALYZE'
katalog "$mappe/kat-foer"

# 1. Før enhver forbindelse
koer 0 'OK toerloeb: '
koer 0 'OK toerloeb fortryd-ddl: ' fortryd-ddl
koer 2 'Brug: ' --ukendt
koer 2 'Brug: ' --jeg-mener-det fortryd-ddl
miljoe=(PGHOST=localhost); koer 1 'STOP UDS_IKKE_LOKAL' --foer
miljoe=(UDSNIT_DDL_TEST=0); koer 2 'STOP UDS_TESTFLAG' --jeg-mener-det; miljoe=()
touch "$mappe/gammel-kopi"; koer 1 'STOP UDS_INGEN_FRISK_KOPI' --jeg-mener-det; mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
ens "$mappe/kat-foer" "trin 1"
echo "OK 1 argumenter, tørløb, testflag, kun lokal socket og krav om frisk kopi"

# 2. Før-kontrol, backup og generalprøve; en generalprøve med et skjult læk skal stoppe
koer 0 'BEMÆRK UDS_INGEN_BACKUP' --foer
koer 0 'OK backup: ' --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' --foer
koer 0 'OK generalproeve: ' --generalproeve "$dump"; vis
skrev 'MAAL kald_venter_besiddelser '
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve"

# 3. En åben import, et taget navn og en base uden skjulte personer stopper alt; derefter udrulning, efterkontrol og tilbagerulning
sql() { q "$base" -c 'BEGIN' -c 'SET LOCAL session_replication_role = replica' -c "$1" -c COMMIT > /dev/null; }
sql "INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'open','{}',1,'px',repeat('a',64))"
koer 1 'FEJL UDS_FOER_IMPORT' --jeg-mener-det
skrev 'STOP UDS_RULLET_TILBAGE'
sql "DELETE FROM private.reimport_batch WHERE profile_id = 'px'"
sql "CREATE TABLE public.gemt AS SELECT id, levende, privat, staged FROM public.person"
q "$base" -c "UPDATE public.person SET levende = false, privat = false, staged = false" > /dev/null
if [ "$(q "$base" -c "SELECT count(*) FROM public.person WHERE NOT public.entitet_offentlig('person', id)")" = 0 ]; then koer 1 'FEJL UDS_GAEST_TOM' --jeg-mener-det
else echo "BEMÆRK: nogle prøvepersoner er skjult af en anden grund; UDS_GAEST_TOM er ikke prøvet"; fi
q "$base" -c "UPDATE public.person p SET levende = g.levende, privat = g.privat, staged = g.staged FROM public.gemt g WHERE g.id = p.id" -c "DROP TABLE public.gemt" > /dev/null
ens "$mappe/kat-foer" "de afviste udrulninger"
koer 0 'OK udrulning: ' --jeg-mener-det; vis
ens "$mappe/kat-head" "udrulningen"
koer 1 'FEJL UDS_FOER_FINDES' --jeg-mener-det
koer 0 'OK efter: ' --efter; vis
skrev 'MAAL kald_besiddelser_bedste '
skrev 'ANTAL verify_slaegter 4'
# Afbrydes forbindelsen under læsningen, må det ikke ligne et forkert svar.
( for _ in $(seq 400); do [ "$(q postgres -c "SELECT count(pg_terminate_backend(pid)) FROM pg_stat_activity WHERE datname = '$base' AND application_name = 'udsnit-622-ddl' AND query LIKE '%verify_udsnit_622%'")" = 0 ] || break; done ) &
koer 1 'STOP UDS_FORBINDELSE_TABT' --efter; wait
echo "OK 3 stop ved en åben import, udrulning, genkørsel og efterkontrol"

# 4. Efterkontrollen er vågen: gør en hjælper blind for synlighed, skal den stoppe
q "$base" -c "SELECT pg_get_functiondef('private.udsnit_poster(bigint[],bigint[],boolean)'::regprocedure)" > "$mappe/ret.sql"
sed "s/public\.entitet_offentlig('person',[a-z.]*id)/true/g" "$mappe/ret.sql" > "$mappe/laek.sql"
! cmp -s "$mappe/ret.sql" "$mappe/laek.sql" || fail "lækket kunne ikke laves"
q "$base" -f "$mappe/laek.sql"
koer 1 'STOP UDS_EFTER' --efter
q "$base" -f "$mappe/ret.sql"
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
ens "$mappe/kat-foer" "tilbagerulningen"
koer 0 'OK foer: ' --foer
echo "OK 4 efterkontrollen fanger et læk, og tilbagerulningen giver kataloget fra før"
echo "Baserne bevares: $base og uds_gptest_*"
echo "OK proev-lokalt"
