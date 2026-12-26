#!/usr/bin/env bash
# Fri tekst på vielser (#883): prøver koer-blok.zsh fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod, en kopi af prod
# eller et rigtigt dump. Fra repo-roden:
#   bash tools/vielse-tekst-ddl/proev-lokalt.sh <nyt præfiks> <ny arbejdsmappe>
# Kræver zsh, python3 og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe). Basen <præfiks>_k er en frisk base af checkoutet,
# hvor tilbagerulningen har fjernet blokken; at det svarer til prods SQL, viser tests/sql/test-vielse-tekst-upgrade.sh. Når alt er grønt, slettes
# netop de to baser, prøven selv har oprettet (<præfiks>_k og generalprøvens <præfiks>_k_gp_<stempel>); ellers bevares de.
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
ddl=tools/vielse-tekst-ddl
fortryd=docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql
rigtig=$PWD/$ddl/koer-blok.zsh
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }

# Stand-in for kraev-frisk; den rigtige nås aldrig i testtilstand.
printf '#!/bin/sh\n[ "$1" = kraev-frisk ] && [ ! -e "%s/gammel-kopi" ]\n' "$mappe" > "$mappe/kraev.sh"
chmod +x "$mappe/kraev.sh"

# En kopi af det, scriptet læser. Hver bevidst fejl lægges i indgreb.zsh, som kopien læser efter SHA-kontrollen og lige før det første trin.
co=$mappe/checkout
mkdir -p "$co/$ddl" "$co/docs/runbooks"
cp db-migrations.sql db-verify.sql "$co/"
cp "$ddl"/*.sql "$co/$ddl/"
cp "$fortryd" "$co/docs/runbooks/"
awk '{print} /^print "OK sha: /{print ". $REPO/indgreb.zsh"; n++} END{exit n!=1}' "$rigtig" > "$co/$ddl/koer-blok.zsh" || fail "scriptets SHA-linje findes ikke præcis én gang"
echo : > "$co/indgreb.zsh"

# koer <ventet exit> <ventet tekst> <argumenter…>. Hver linje skal have en af de tilladte former. En falsk adgangskode ligger i miljøet og må
# aldrig komme ud, og teksterne i basen heller ikke.
n=0; script=$rigtig; miljoe=()
koer() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1))
  env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" VT_DDL_TEST=1 VT_DDL_PRIVAT_ROD="$mappe/privat" VT_DDL_KRAEV="$mappe/kraev.sh" env ${miljoe[@]+"${miljoe[@]}"} \
    zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/vielse-tekst-ddl/koer-blok\.zsh --.*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qE 'falsk-adgangskode|Prøvetekst|f\. 1670' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen eller miljøet"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
skrev_ikke() { ! grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften må ikke have »$1«"; }; }
katalog() { q "$base" -f tests/sql/inspect-catalog-parity.sql > "$1"; }
uden_blok() { katalog "$mappe/nu"; cmp -s "$mappe/kat-foer" "$mappe/nu" || { diff "$mappe/kat-foer" "$mappe/nu" | head -10 >&2; fail "$1: kataloget er ændret"; }; }
med_blok() { katalog "$mappe/nu"; cmp -s "$mappe/kat-blok" "$mappe/nu" || { diff "$mappe/kat-blok" "$mappe/nu" | head -10 >&2; fail "$1: blokken er ikke på plads"; }; }
indgreb() { printf '%s\n' "$1" > "$co/indgreb.zsh"; script=$co/$ddl/koer-blok.zsh; }
ret() {  # <fil i $T> <fra> <til>: erstatter i den kontrollerede kopi; findes teksten ikke, stopper prøven
  printf '%s' "$2" > "$co/fra"; printf '%s' "$3" > "$co/til"
  indgreb "python3 -I -c 'import sys; f, a, b = sys.argv[1:]; s = open(f).read(); a = open(a).read(); assert a in s; open(f, \"w\").write(s.replace(a, open(b).read()))' \$T/$1 \$REPO/fra \$REPO/til"
}
urort() { script=$rigtig; echo : > "$co/indgreb.zsh"; }
OK=(--jeg-mener-det --uden-dato-ok --blaastemplet-ok)

# ---------- Basen ----------
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$base'")" = 0 ] || fail "$base findes; vælg et nyt præfiks"
createdb "$base"
q "$base" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql -f "$fortryd" > "$mappe/byg.log" 2>&1 || { tail -5 "$mappe/byg.log" >&2; fail "basen kunne ikke bygges"; }
q "$base" -v n=2000 -f tests/sql/fixtures/adgangsregel-622-data.sql -f tests/sql/fixtures/vielse-tekst-data.sql -c 'VACUUM ANALYZE' > "$mappe/data.log" 2>&1 || { tail -5 "$mappe/data.log" >&2; fail "testdata kunne ikke lægges ind"; }
katalog "$mappe/kat-foer"

# ---------- 1. Før enhver forbindelse ----------
koer 0 'OK toerloeb: '
koer 0 'OK toerloeb fortryd-ddl: ' fortryd-ddl
for a in '--ukendt' '--foer --blaastemplet-ok' '--jeg-mener-det --uden-dato-ok --uden-dato-ok' '--uden-dato-ok' 'fortryd-ddl --uden-dato-ok' '--generalproeve'; do
  # shellcheck disable=SC2086
  koer 2 'Brug: ' $a
done
miljoe=(VT_DDL_TEST=ja); koer 2 'STOP VT_TESTFLAG' --foer
miljoe=(VT_DDL_TEST=); koer 2 'STOP VT_TESTFLAG' --foer
miljoe=(-u VT_DDL_TEST); koer 2 'STOP VT_TESTFLAG' --foer
miljoe=(VT_DDL_KRAEV=); koer 2 'STOP VT_TESTFLAG' "${OK[@]}"
miljoe=(PGHOST=localhost); koer 1 'STOP VT_IKKE_LOKAL' --foer
miljoe=(PGUSER=postgres.xjnvdhajfyrcytatnzos); koer 1 'STOP VT_IKKE_LOKAL' --foer
miljoe=(PGSERVICE=andet); koer 1 'STOP VT_IKKE_LOKAL' --foer
miljoe=()
urort; script=$co/$ddl/koer-blok.zsh
for fil in db-migrations.sql db-verify.sql "$ddl/foer.sql" "$ddl/gaest.sql" "$ddl/kort.sql" "$fortryd"; do
  cp "$co/$fil" "$mappe/gemt"
  python3 -I -c 'import sys; s = open(sys.argv[1]).read(); i = s.rindex("(#883)") if "(#883)" in s else 0; open(sys.argv[1], "w").write(s[:i] + "-- rettet\n" + s[i:])' "$co/$fil"
  koer 1 'STOP VT_SHA'
  cp "$mappe/gemt" "$co/$fil"
done
urort
touch "$mappe/gammel-kopi"; koer 1 'STOP VT_INGEN_FRISK_KOPI' "${OK[@]}"; koer 1 'STOP VT_INGEN_FRISK_KOPI' fortryd-ddl --jeg-mener-det
mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
uden_blok "trin 1"
echo "OK 1 argumenter, testflag, kun lokal socket, SHA-256 og krav om frisk kopi"

# ---------- 2. Før-kontrol, backup og generalprøve ----------
koer 0 'OK foer: ' --foer
skrev 'BEMÆRK VT_UDEN_DATO'; skrev 'BEMÆRK VT_BLAASTEMPLET'; skrev 'BEMÆRK VT_INGEN_BACKUP'
grep -E '^ANTAL [a-z_]*(vielser|skjules|stempler)' "$mappe/ud-$n.txt" > "$mappe/foer.tal"
koer 0 'OK backup: ' --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' --foer
koer 0 'OK generalproeve: ' --generalproeve "$dump"
gp=$(sed -n 's/^OK kopi_navn: //p' "$mappe/ud-$n.txt")
[[ "$gp" == "${base}_gp_"* ]] || fail "generalprøvens kopi hedder »$gp«"
uden_blok "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve"

# ---------- 3. Udrulningen stopper, og intet er ændret ----------
koer 1 'STOP VT_UDEN_DATO' --jeg-mener-det
koer 1 'STOP VT_UDEN_DATO' --jeg-mener-det --blaastemplet-ok
koer 1 'STOP VT_BLAASTEMPLET' --jeg-mener-det --uden-dato-ok
roed() {  # <ventet kode>: udrulningen er rullet tilbage
  koer 1 "FEJL $1" "${OK[@]}"
  skrev 'STOP VT_RULLET_TILBAGE'; skrev_ikke 'MAAL blok_til_commit'
  uden_blok "$1"
}
AABEN="else public.entitet_offentlig('family', f.subjekt_id) end"
SLUT='END IF;
END
$vielse_tekst_politikker$;'
efter_politikkerne() { ret blok-politikker.sql "$SLUT" "$1
  $SLUT"; }
ret blok-politikker.sql "$AABEN" 'else true end'; roed 'VERIFY_FAILED: vielse-tekst'
# Kun opslaget som gæst er tilbage til at fange den: kontrollen af teksten er taget ud.
indgreb "$(cat "$co/indgreb.zsh")
echo > \$T/enhed-politikker.sql"; roed 'VT_KORT_GAEST'
ret blok-funktion.sql 'BETWEEN 0 AND 100' '< 5000'; roed 'VERIFY_FAILED: vielse-tekst'
efter_politikkerne 'alter policy fact_stedform_laes on public.fact_stedform using (true);'; roed 'VERIFY_FAILED: vielse-tekst'
efter_politikkerne 'create policy ekstra on public.fact_stedform for select to anon using (true);'; roed 'VERIFY_FAILED: vielse-tekst'
efter_politikkerne 'alter table public.fact_stedform disable row level security;'; roed 'VERIFY_FAILED: vielse-tekst'
efter_politikkerne 'perform pg_sleep(1.5);'; roed 'SQLSTATE 57014'
urort
echo "OK 3 udrulningen stopper ved manglende datoer, andre stempler og seks bevidste fejl og en langsom politik; intet er ændret"

# ---------- 4. Afbrudt efter COMMIT: blokken er lagt på, og det må ikke meldes som »intet er ændret« ----------
afbryd() {  # <pg_cancel_backend | pg_terminate_backend>: rammer scriptets forbindelse, mens den sover efter COMMIT
  local i pid
  for i in $(seq 600); do
    pid=$(q postgres -c "SELECT pid FROM pg_stat_activity WHERE datname = '$base' AND application_name = 'vielse-tekst-ddl' AND wait_event = 'PgSleep'")
    if [ -n "$pid" ]; then q postgres -c "SELECT $1($pid)" > "$mappe/afbrudt.txt"; return; fi
    sleep 0.05
  done
}
sover_efter_commit() { # MED_LAASE sættes af med_laase; kopien lægger en pause ind efter COMMIT
  indgreb ':'
  sed 's/^COMMIT;$/COMMIT;\
SELECT pg_sleep(20);/' "$co/$ddl/koer-blok.zsh" > "$mappe/sover.zsh"
  ! cmp -s "$co/$ddl/koer-blok.zsh" "$mappe/sover.zsh" || fail "den sovende udgave er ikke ændret"
  mkdir -p "$mappe/sover/$ddl" "$mappe/sover/docs/runbooks"
  cp "$co"/*.sql "$co/indgreb.zsh" "$mappe/sover/"; cp "$co/$ddl"/*.sql "$mappe/sover/$ddl/"; cp "$co/$fortryd" "$mappe/sover/docs/runbooks/"
  cp "$mappe/sover.zsh" "$mappe/sover/$ddl/koer-blok.zsh"
  script=$mappe/sover/$ddl/koer-blok.zsh
}
for hvad in pg_cancel_backend pg_terminate_backend; do
  sover_efter_commit
  afbryd $hvad & koer 1 'STOP VT_UDFALD_UKENDT' "${OK[@]}"; wait
  skrev_ikke 'intet er ændret'
  [ "$(q "$base" -c "SELECT to_regprocedure('private.er_kun_dato(text)') IS NOT NULL")" = t ] || fail "blokken er ikke på plads efter $hvad"
  afbryd $hvad & koer 1 'STOP VT_UDFALD_UKENDT' fortryd-ddl --jeg-mener-det; wait
  skrev_ikke 'intet er ændret'
  uden_blok "tilbagerulningen afbrudt med $hvad"
done
urort
echo "OK 4 afbrudt efter COMMIT meldes som ukendt udfald, både ved udrulning og tilbagerulning"

# ---------- 5. Udrulningen, mens en læser holder låsen, og tilbagerulningen ----------
q "$base" -c 'BEGIN' -c 'SELECT count(*) FROM public.fact_stedform' -c 'SELECT pg_sleep(3)' -c 'COMMIT' > "$mappe/laeser.txt" & sleep 0.5
koer 0 'OK udrulning: ' "${OK[@]}"; wait
! grep -qx 'ANTAL udrulning_forsoeg 1' "$mappe/ud-$n.txt" || fail "udrulningen ventede ikke på læseren"
vindue=$(sed -n 's/^MAAL blok_til_commit \([0-9]*\).*/\1/p' "$mappe/ud-$n.txt")
[ "$vindue" -lt 300 ] || fail "tabellerne var låst i $vindue ms; målet er højst 300"
katalog "$mappe/kat-blok"
koer 0 'OK efter: ' --efter
# Optællingen efter en import giver samme tal som før-kontrollen, og et tab giver exit 1.
koer 1 'STOP VT_OPTAEL_TAB' --optael
skrev 'FEJL VT_UDEN_DATO'; skrev 'FEJL VT_BLAASTEMPLET'
cmp -s <(grep -E '^ANTAL [a-z_]*(vielser|skjules|stempler)' "$mappe/ud-$n.txt") "$mappe/foer.tal" || fail "--optael tæller andet end --foer"
koer 1 'FEJL VT_FOER_BLOK_FINDES' --foer
koer 1 'FEJL VT_FOER_BLOK_FINDES' "${OK[@]}"
med_blok "anden udrulning"
# Er den fulde kontrol rød, siger scriptet, hvad der skal gøres.
q "$base" -c 'ALTER POLICY fact_stedform_laes ON public.fact_stedform USING (true)'
koer 1 'STOP VT_EFTER' --efter
skrev 'fortryd-ddl --jeg-mener-det'
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
uden_blok "tilbagerulningen"
koer 0 'OK foer: ' --foer
echo "OK 5 udrulning ($vindue ms med låsene), efterkontrol og tilbagerulning"

dropdb "$gp"
dropdb "$base"
echo "OK proev-lokalt: $n kald; arbejdsmappen $mappe bevares"
