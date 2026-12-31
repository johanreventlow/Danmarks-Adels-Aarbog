#!/usr/bin/env bash
# Ti år efter dødsfaldet (#909): prøver koer-blok.zsh fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod, en kopi af prod eller et
# rigtigt dump. Fra repo-roden:
#   bash tools/ti-aar-ddl/proev-lokalt.sh <nyt præfiks> <ny arbejdsmappe>
# Kræver zsh og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe). Basen <præfiks>_k er en frisk base af checkoutet, hvor
# tilbagerulningen har fjernet blokken; at det svarer til prods SQL, viser tests/sql/test-ti-aar-efter-doeden-upgrade.sh. Baserne (<præfiks>_k og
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
  env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" TI_AAR_DDL_TEST=1 TI_AAR_DDL_PRIVAT_ROD="$mappe/privat" TI_AAR_DDL_KRAEV="$mappe/kraev.sh" \
    env ${miljoe[@]+"${miljoe[@]}"} zsh tools/ti-aar-ddl/koer-blok.zsh "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/ti-aar-ddl/koer-blok\.zsh --.*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qE 'falsk-adgangskode|Eksempelperson' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen eller miljøet"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E '^(MAAL|ANTAL (personer|skjul|familier|gaest|svartid|laas))' "$mappe/ud-$n.txt" | sed 's/^/    /'; }
katalog() { q "$base" -f tests/sql/inspect-catalog-parity.sql > "$1"; }
ens() { katalog "$mappe/nu"; cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | head -10 >&2; fail "$2: kataloget er ændret"; }; }

# Basen: 2.000 opdigtede personer i 1.000 ægteskaber; hver hundrede døde for tre år siden, resten for længst.
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$base'")" = 0 ] || fail "$base findes; vælg et nyt præfiks"
createdb "$base"
q "$base" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT \
  > "$mappe/byg.log" 2>&1 || { tail -5 "$mappe/byg.log" >&2; fail "basen kunne ikke bygges"; }
katalog "$mappe/kat-head"
q "$base" -1 -f docs/runbooks/2026-12-28-ti-aar-efter-doeden-ddl-fortryd.sql > /dev/null
q "$base" > "$mappe/data.log" 2>&1 <<'SQL' || { tail -5 "$mappe/data.log" >&2; fail "testdata kunne ikke lægges ind"; }
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO public.person(id,levende,privat,staged,visning_navn) SELECT 900000+n,false,false,false,'Eksempelperson '||n FROM generate_series(1,2000) n;
INSERT INTO public.family(id,type) SELECT 900000+n,'ægteskab' FROM generate_series(1,1000) n;
INSERT INTO public.family_member(family_id,person_id,rolle) SELECT 900000+(n+1)/2,900000+n,'partner' FROM generate_series(1,2000) n;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT 900000+n,'person',900000+n,'død' FROM generate_series(1,2000) n;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT 910000+n,'family',900000+n,'vielse' FROM generate_series(1,1000) n;
INSERT INTO public.assertion(id,target_type,target_id,date_min,date_max,date_raw)
  SELECT id,'fact',id,d,d,extract(year FROM d)::text FROM (SELECT f.id, CASE WHEN f.subjekt_type='person' AND f.id%100=0 THEN current_date-interval '3 years' ELSE date '1850-01-01' END::date AS d FROM public.fact f WHERE f.id>900000) x;
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact',id,id,'afklaret' FROM public.fact WHERE id>900000;
COMMIT;
VACUUM ANALYZE;
SQL
katalog "$mappe/kat-foer"

# 1. Før enhver forbindelse
koer 0 'OK toerloeb: '
koer 0 'OK toerloeb fortryd-ddl: ' fortryd-ddl
koer 2 'Brug: ' --ukendt
miljoe=(PGHOST=localhost); koer 1 'STOP TA_IKKE_LOKAL' --foer; miljoe=()
touch "$mappe/gammel-kopi"; koer 1 'STOP TA_INGEN_FRISK_KOPI' --jeg-mener-det; mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
ens "$mappe/kat-foer" "trin 1"
echo "OK 1 argumenter, tørløb, kun lokal socket og krav om frisk kopi"

# 2. Før-kontrol, backup og generalprøve
koer 0 'ANTAL skjules_doed_inden_for_ti_aar 20' --foer; vis
koer 0 'OK backup: ' --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' --foer
koer 0 'OK generalproeve: ' --generalproeve "$dump"; vis
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve"

# 3. En åben import stopper alt; udrulning, efterkontrol og tilbagerulning
import() { q "$base" -c 'BEGIN' -c 'SET LOCAL session_replication_role = replica' -c "$1" -c COMMIT > /dev/null; }
import "INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'open','{}',1,'px',repeat('a',64))"
koer 1 'FEJL TA_FOER_IMPORT' --jeg-mener-det
import "DELETE FROM private.reimport_batch WHERE profile_id = 'px'"
ens "$mappe/kat-foer" "udrulning under en import"
koer 0 'OK udrulning: ' --jeg-mener-det; vis
ens "$mappe/kat-head" "udrulningen"
koer 1 'FEJL TA_FOER_FINDES' --jeg-mener-det
koer 0 'ANTAL skjulte_af_ti_aars_reglen 20' --efter; vis
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
ens "$mappe/kat-foer" "tilbagerulningen"
koer 0 'OK foer: ' --foer
echo "OK 3 stop ved en åben import, udrulning, genkørsel, efterkontrol og tilbagerulning"
echo "Baserne bevares: $base og ${base}_gp_*"
echo "OK proev-lokalt"
