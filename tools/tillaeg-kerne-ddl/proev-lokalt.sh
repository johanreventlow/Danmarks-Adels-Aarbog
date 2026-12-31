#!/usr/bin/env bash
# Tillægskernens bindinger (#883): prøver koer-blok.zsh tillaeg-binding fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod, en
# kopi af prod eller et rigtigt dump. Fra repo-roden:
#   bash tools/tillaeg-kerne-ddl/proev-lokalt.sh <nyt præfiks> <ny arbejdsmappe>
# Kræver zsh og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe). Basen <præfiks>_k er en frisk base af checkoutet, hvor
# tilbagerulningerne har fjernet tillaeg-kerne og blokken; at det svarer til prods SQL, viser tests/sql/test-tillaeg-binding-upgrade.sh. Baserne (<præfiks>_k og
# generalprøvens <præfiks>_k_gp_<stempel>) bevares; prøven sletter ingen baser.
set -euo pipefail
navn=${1:?nyt præfiks}
mappe=${2:?ny arbejdsmappe}
fail() { echo "PROEV_FEJL: $1" >&2; exit 1; }
[[ "$navn" =~ ^[a-z][a-z0-9_]{0,30}$ ]] || fail "ugyldigt præfiks"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=../../tests/sql/import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
# shellcheck source=proev-tid.sh
. tools/tillaeg-kerne-ddl/proev-tid.sh
lokal_miljoe socket
export PSQLRC=/dev/null
lokal_server postgres
[ ! -e "$mappe" ] || fail "$mappe findes allerede"
mkdir -p "$mappe"
mappe=$(cd "$mappe" && pwd)
base="${navn}_k"
ddl=tools/tillaeg-kerne-ddl
fortryd=docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }

# Stand-in for kraev-frisk; den rigtige nås aldrig i testtilstand.
printf '#!/bin/sh\n[ "$1" = kraev-frisk ] && [ ! -e "%s/gammel-kopi" ]\n' "$mappe" > "$mappe/kraev.sh"
chmod +x "$mappe/kraev.sh"

# koer <ventet exit> <ventet tekst> <argumenter…>. Hver linje skal have en af de tilladte former. En falsk adgangskode ligger i miljøet og må
# aldrig komme ud, og teksterne i basen heller ikke.
n=0; script=$PWD/$ddl/koer-blok.zsh; miljoe=()
koer() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1))
  env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" TILLAEG_DDL_TEST=1 TILLAEG_DDL_PRIVAT_ROD="$mappe/privat" TILLAEG_DDL_KRAEV="$mappe/kraev.sh" \
    env ${miljoe[@]+"${miljoe[@]}"} zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  udskrift_ok "$*"
}
udskrift_ok() {
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/tillaeg-kerne-ddl/koer-blok\.zsh tillaeg-.*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$1« skrev en linje uden for de tilladte former"
  fi
  ! grep -qE 'falsk-adgangskode|Fixture binding|1\. jan 1800' "$mappe/ud-$n.txt" || fail "»$1« skrev data fra basen eller miljøet"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E "$1" "$mappe/ud-$n.txt" | sed 's/^/    /'; }
katalog() { q "$base" -f tests/sql/inspect-catalog-parity.sql > "$1"; }
ens() { katalog "$mappe/nu"; cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | head -10 >&2; fail "$2: kataloget er ændret"; }; }

# ---------- Basen: opdigtede bindinger (fixtures/binding-gaeldende.sql) med konklusioner, så læseren har noget at svare på ----------
# Fixturens ene binding til en regelversion, der ikke findes, fjernes igen: et dump kan ikke gendannes med den (fremmednøglen).
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$base'")" = 0 ] || fail "$base findes; vælg et nyt præfiks"
createdb "$base"
q "$base" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT \
  > "$mappe/byg.log" 2>&1 || { tail -5 "$mappe/byg.log" >&2; fail "basen kunne ikke bygges"; }
# Checkoutet har også blokken tillaeg-kerne, og tillaeg-binding kan kun rulles tilbage, når den er væk.
q "$base" -1 -f docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql >> "$mappe/byg.log" 2>&1 || { tail -5 "$mappe/byg.log" >&2; fail "tillaeg-kerne kunne ikke rulles tilbage"; }
q "$base" -c 'BEGIN' -f tests/sql/fixtures/binding-gaeldende.sql -c 'SET LOCAL session_replication_role = replica' \
  -c "INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact', -7490000-g, -7490000-g, 'afklaret' FROM generate_series(1,4000) g" \
  -c "DELETE FROM private.interpretation_promotion WHERE rule_version = 99" \
  -c COMMIT > "$mappe/data.log" 2>&1 || { tail -5 "$mappe/data.log" >&2; fail "testdata kunne ikke lægges ind"; }
katalog "$mappe/kat-head"
q "$base" -1 -f "$fortryd" > /dev/null
q "$base" -c 'VACUUM ANALYZE' > /dev/null
katalog "$mappe/kat-foer"

# ---------- 1. Før enhver forbindelse ----------
koer 0 'OK toerloeb: ' tillaeg-binding
koer 0 'OK toerloeb fortryd-ddl: ' tillaeg-binding fortryd-ddl
koer 0 'OK toerloeb: ' tillaeg-status
koer 2 'kendte blokke: tillaeg-status, tillaeg-binding' tillaeg-ukendt
koer 2 'Brug: ' tillaeg-binding --ukendt
miljoe=(PGHOST=localhost); koer 1 'STOP TILLAEG_IKKE_LOKAL' tillaeg-binding --foer
miljoe=(TILLAEG_TID_FAKTOR=3); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-binding --foer
miljoe=()
touch "$mappe/gammel-kopi"; koer 1 'STOP TILLAEG_INGEN_FRISK_KOPI' tillaeg-binding --jeg-mener-det
mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
ens "$mappe/kat-foer" "trin 1"
echo "OK 1 argumenter, tørløb for begge blokke, kun lokal socket og krav om frisk kopi"

# ---------- 2. Før-kontrol, backup og generalprøve ----------
koer 0 'OK foer: ' tillaeg-binding --foer
# Blokken tillaeg-status virker uændret: basen har den, og dens før-kontrol siger det.
koer 1 'FEJL TILLAEG_STATUS_FOER_FINDES' tillaeg-status --foer
koer 0 'OK backup: ' tillaeg-binding --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' tillaeg-binding --foer
n=$((n + 1)); rc=0
env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" TILLAEG_DDL_TEST=1 TILLAEG_DDL_PRIVAT_ROD="$mappe/privat" TILLAEG_DDL_KRAEV="$mappe/kraev.sh" zsh "$script" tillaeg-binding --generalproeve "$dump" \
  > "$mappe/ud-$n.txt" 2>&1 || rc=$?
[ "$rc" = 0 ] || svartid_godtaget "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "generalprøven blev ikke grøn"; }
udskrift_ok generalproeve
vis '^(MAAL|ANTAL svartid)'
grep -qx 'ANTAL svartid_koersler 40' "$mappe/ud-$n.txt" || fail "målingen nåede ikke sine 40 kørsler på den lille base"
grep -q '^ANTAL svartid_raekker [1-9]' "$mappe/ud-$n.txt" || fail "målingen fik ingen rækker tilbage; den måler ingenting"
# Grænsen for svartiden stopper generalprøven: en kopi af scriptet, hvor intet er hurtigt nok.
co=$mappe/checkout
mkdir -p "$co/$ddl" "$co/docs/runbooks"
cp db-migrations.sql db-verify.sql "$co/"; cp "$ddl"/*.sql "$co/$ddl/"; cp "$fortryd" "$co/docs/runbooks/"
sed 's/^GRAENSE_SVARTID=10 /GRAENSE_SVARTID=-99 /' "$ddl/koer-blok.zsh" > "$co/$ddl/koer-blok.zsh"
! cmp -s "$ddl/koer-blok.zsh" "$co/$ddl/koer-blok.zsh" || fail "den strenge udgave er ikke ændret"
script=$co/$ddl/koer-blok.zsh
koer 1 'STOP TILLAEG_SVARTID' tillaeg-binding --generalproeve "$dump"
script=$PWD/$ddl/koer-blok.zsh
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup, generalprøve og stop ved for langsom læsning"

# ---------- 3. Udrulningen, mens en læser holder reglernes tabel, efterkontrol og tilbagerulning ----------
# Læseren holder i 7 s: længere, end scriptet er om at nå låsen på en belastet maskine, og kortere end dets ti forsøg (ca. 13 s).
q "$base" -c 'BEGIN' -c 'SELECT count(*) FROM private.interpretation_promotion_rule' -c 'SELECT pg_sleep(7)' -c 'COMMIT' > "$mappe/laeser.txt" & sleep 0.5
koer 0 'OK udrulning: ' tillaeg-binding --jeg-mener-det; wait
! grep -qx 'ANTAL udrulning_forsoeg 1' "$mappe/ud-$n.txt" || fail "udrulningen ventede ikke på læseren"
vis '^(MAAL|ANTAL (udrulning|laas))'
ens "$mappe/kat-head" "udrulningen"
koer 1 'FEJL TB_FOER_FINDES' tillaeg-binding --foer
koer 1 'FEJL TB_FOER_FINDES' tillaeg-binding --jeg-mener-det
ens "$mappe/kat-head" "anden udrulning"
koer 0 'OK efter: ' tillaeg-binding --efter
vis '^MAAL'
# Er der ingen synlige personer, er svartiden ikke målt på noget, og så må svaret ikke være OK.
personer() { q "$base" -c 'BEGIN' -c 'SET LOCAL session_replication_role = replica' -c "$1" -c 'COMMIT' > /dev/null; }
personer 'CREATE TABLE public.proeve_staged AS SELECT id, staged FROM public.person' ; personer 'UPDATE public.person SET staged = true'
koer 1 'FEJL TILLAEG_MAAL_TOM' tillaeg-binding --efter
personer 'UPDATE public.person p SET staged = s.staged FROM public.proeve_staged s WHERE s.id = p.id'; personer 'DROP TABLE public.proeve_staged'
# Efterkontrollen for tillaeg-status går samme vej gennem scriptet som før.
koer 0 'OK efter: ' tillaeg-status --efter
vis '^MAAL tilstand'
q "$base" -c 'BEGIN' -c 'SELECT count(*) FROM private.interpretation_promotion_rule' -c 'SELECT pg_sleep(7)' -c 'COMMIT' > "$mappe/laeser2.txt" & sleep 0.5
koer 0 'OK fortryd-ddl: ' tillaeg-binding fortryd-ddl --jeg-mener-det; wait
vis '^(MAAL|ANTAL (fortryd|laas))'
! grep -qx 'ANTAL fortryd_ddl_forsoeg 1' "$mappe/ud-$n.txt" && grep -qx 'ANTAL fortryd_ddl_forsoeg [2-9]' "$mappe/ud-$n.txt" || fail "tilbagerulningen prøvede ikke igen, mens en læser holdt låsen"
ens "$mappe/kat-foer" "tilbagerulningen"
koer 0 'OK foer: ' tillaeg-binding --foer
echo "OK 3 udrulning og tilbagerulning mens en læser holder låsen, genkørsel og efterkontrol"
echo "Baserne bevares: $base og ${base}_gp_*"
echo "OK proev-lokalt"
