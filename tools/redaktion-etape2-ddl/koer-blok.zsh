#!/usr/bin/env zsh
# Redaktion etape 2 (#552): prod-scriptet for blokken redaktion-etape2 i db-migrations.sql (tilføj, ret og fjern embeder; erstat egen
# oplysning). Køres KUN af projektejeren i eget shell, fra et rent checkout af det godkendte commit.
# Runbook: docs/runbooks/2026-12-23-redaktion-etape2-ddl.md. Bygget efter etape 1's og trin 4's scripts.
#
#   zsh tools/redaktion-etape2-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/redaktion-etape2-ddl/koer-blok.zsh --foer                         læsende før-måling mod prod (READ ONLY-transaktioner)
#   zsh tools/redaktion-etape2-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod, med før- og eftermåling
#   zsh tools/redaktion-etape2-ddl/koer-blok.zsh --efter                        læsende eftermåling mod prod, også af historikkens hastighed
#   zsh tools/redaktion-etape2-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/redaktion-etape2-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod (først når web er rullet tilbage)
#
# --jeg-mener-det tager først før-målingen og en kopi af de fire funktioner, blokken erstatter (definition, ejer og rettigheder), i
# ~/.private/redaktion-etape2/ (0600). Så kører foer.sql, maal.sql, blokken, maal.sql og de seks verify-enheder i ÉN transaktion
# (psql -X -1). Stopper en af dem, eller skifter en relation oprindelse, er intet ændret. fortryd-ddl gør det samme den anden vej.
# Blokken ændrer kun funktioner, ingen data; derfor har scriptet hverken pg_dump eller en prøve på en kopi af prod.
#
# Hele db-verify.sql kan ikke køres mod prod (den skriver prøvedata). Her køres de seks enheder, der nævner blokkens funktioner; de
# læser kun. To er røde før blokken, alle seks grønne efter. Hele db-verify prøves af opgraderingstesten på lokale baser.
#
# Før enhver forbindelse: blokken og enhederne udtrækkes fra checkoutet (præcis ét par hver), og de seks SHA-256 nedenfor skal
# passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/redaktion-etape2/
# (0600), fordi en fejltekst fra databasen kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB/SSLMODE i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id. Test: E2_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket og skriver under E2_DDL_PRIVAT_ROD.
# Lokal prøve af det hele: tools/redaktion-etape2-ddl/proev-lokalt.sh.
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_SQL=6207b77d    # det commit, hvis SQL er i prod; skiftes sammen med de andre filer (runbookens afsnit 7)
PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=bfd0fe123c0481b0935c0d4182441bb4b15bdddf1389eb494aca4f2b80ff79bb
SHA_FOER=a16bd794e09cf3934a4ea50adef92a1f72a2893e38d7fac4529e7d0a1d1ad922
SHA_FORTRYD=3bdd1a745ba6ded1859ec1330ee2c77652e488eeaa7e790df1d380de03819081
SHA_ENHEDER=0c8a04cd03a6912cb3f4f2744e0327492e50086c18e139ffc4f6615abb24ea89
SHA_HISTORIK=b9be60905c8518152076c673321448e1ef4ff629f7b2b5a7a03800a8a38d0191
SHA_MAAL=c49321c9c4832eb34f8943bb99dae280bad27f83880bb313ab4d35473ceb39f3
ENHEDER=(kildevaelger-389 datograenser-564 redaktion-etape1 steder-slet fortryd-kaskade redaktion-etape2)
# Skal være røde, før blokken er kørt, og netop af denne grund; enhver anden grund er en afvigelse.
typeset -A ROED_GRUND=(
  redaktion-etape1 'private.relationers_oprindelse(bigint[]) mangler, afviger eller kan kaldes af klienterne'
  redaktion-etape2 'public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean) mangler'
)
GRAENSE_PROD=1000    # ms, median af historikken i --efter; samme grænse som i etape 1

KALD="zsh tools/redaktion-etape2-ddl/koer-blok.zsh"
RYDDET=0
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--foer | --jeg-mener-det | --efter | fortryd-ddl [--jeg-mener-det]]"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
TILSTAND=''
if (( $# == 0 )); then TILSTAND=toerloeb
elif (( $# == 1 )); then
  case $1 in
    --foer) TILSTAND=foer ;; --jeg-mener-det) TILSTAND=deploy ;; --efter) TILSTAND=efter ;;
    fortryd-ddl) TILSTAND=fortryd-toerloeb ;;
    *) brug ;;
  esac
elif (( $# == 2 )) && [[ $1 == fortryd-ddl && $2 == --jeg-mener-det ]]; then TILSTAND=fortryd
else brug; fi

# Testflaget skal være præcis 1 eller helt usat; alt andet er en fejl, aldrig et fald til prod.
TEST=0
if [[ -n ${E2_DDL_TEST+x} ]]; then
  [[ $E2_DDL_TEST == 1 ]] || { print -u2 "STOP E2_TESTFLAG: E2_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${E2_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP E2_TESTFLAG: testtilstand kræver E2_DDL_PRIVAT_ROD"; exit 2; }
  TEST=1; UD=$E2_DDL_PRIVAT_ROD/redaktion-etape2
else
  [[ -z ${E2_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP E2_TESTFLAG: E2_DDL_PRIVAT_ROD er sat uden E2_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/redaktion-etape2
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/redaktion-etape2-ddl/koer-blok.zsh ]] \
  || stop E2_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
T=$(mktemp -d)
ryd_op() {
  (( ! RYDDET )) || return 0
  RYDDET=1
  trap '' INT TERM HUP
  rm -rf "$T"
}
afbrudt() { ryd_op; trap - EXIT; exit $1; }
faelder() { trap 'afbrudt 130' INT; trap 'afbrudt 143' TERM; trap 'afbrudt 129' HUP; }
trap ryd_op EXIT
faelder

# --- 1. udtræk og SHA-256 (før enhver forbindelse); der køres kun de kontrollerede kopier -----------------------------------
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop E2_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN redaktion-etape2' '-- END redaktion-etape2' $T/blok.sql
for e in $ENHEDER; do
  udtraek $REPO/db-verify.sql "-- BEGIN-VERIFY $e" "-- END-VERIFY $e" $T/v-$e.sql
  cat $T/v-$e.sql >> $T/enheder.sql
done
cp $REPO/tools/redaktion-etape2-ddl/foer.sql $T/foer.sql
cp $REPO/tools/redaktion-etape2-ddl/maal.sql $T/maal.sql
cp $REPO/tools/redaktion-etape1-ddl/maal.sql $T/historik.sql
cp $REPO/docs/runbooks/2026-12-23-redaktion-etape2-ddl-fortryd.sql $T/fortryd.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD enheder:$SHA_ENHEDER maal:$SHA_MAAL historik:$SHA_HISTORIK; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop E2_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, enheder ${SHA_ENHEDER[1,12]}, maal ${SHA_MAAL[1,12]}, historik ${SHA_HISTORIK[1,12]}; prods SQL $PROD_SQL; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kører i ÉN transaktion foer.sql, maal.sql, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer), maal.sql og ${#ENHEDER} verify-enheder"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. Web skal være rullet tilbage, FØR fortryd-ddl --jeg-mener-det køres"
  exit 0
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop E2_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop E2_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop E2_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )); then
  kun_lokalt
  [[ -n "${PGDATABASE:-}" ]] || stop E2_IKKE_LOKAL "testtilstand kræver PGDATABASE"
else
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done   # intet arvet må pege et andet sted hen
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop E2_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop E2_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=redaktion-etape2-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"
chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose)
MILJOE=prod; (( ! TEST )) || MILJOE=testbase
UKENDT='UDFALD UKENDT — kør --foer, før noget køres igen (runbookens afsnit »Hvis noget går galt«)'

# Kun kendte linjeformer når terminalen: tal, OK-linjer, egne koder (deres tekst nævner kun funktioner, roller og antal) og SQLSTATE.
tal() { grep -E '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9]+([.][0-9]+)?( ms)?|OK .*)$' "$1" || true; }
koder() {
  grep -oE '(E2_(FOER|OPRINDELSE)|REDAKTION_ETAPE2_FORTRYD_|VERIFY_FAILED: redaktion-etape[12] ).*|VERIFY_FAILED: [a-z0-9-]+' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop E2_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
[[ $MILJOE == prod || -z "${srv%%|*}" ]] || stop E2_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL ${${srv#*|}%%|*}"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '2s'" -c "SET LOCAL statement_timeout = '30s'")
START_TID=(-c "SELECT set_config('e2ddl.start', clock_timestamp()::text, true)")
slut_tid() {  # <navn>: tiden siden START_TID og låse på eksisterende tabeller ud over almindelig læsning og skrivning; blokken tager ingen
  SLUT_TID=(-c "SELECT 'MAAL $1 ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('e2ddl.start')::timestamptz), 1) || ' ms'"
    -c "SELECT 'ANTAL laas_' || l.mode || '_' || c.relname || ' 1' FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY 1")
}
laes() {  # <navn> <sql-fil> <linje, der skal være med>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -c "\\set maerke $1" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL E2_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL E2_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
alle_enheder() {  # hver enhed i sin egen READ ONLY-transaktion
  local e
  for e in $ENHEDER; do
    laes verify-$e $T/v-$e.sql "OK: $e — " || return 1
    print "OK verify: enheden $e er grøn"
  done
}
enheder_foer() {  # uden blokken er præcis de to i ROED_GRUND røde, og grunden er den ventede
  local e ud
  for e in $ENHEDER; do
    if [[ -z ${ROED_GRUND[$e]:-} ]]; then
      laes verify-$e $T/v-$e.sql "OK: $e — " || return 1
      print "OK verify_foer: enheden $e er grøn"
      continue
    fi
    ud=$UD/verify-$e-$STEMPEL
    if laes verify-$e $T/v-$e.sql "OK: $e — " > /dev/null 2>&1; then print -u2 "FEJL E2_FOER_GROEN: enheden $e er grøn uden blokken"; return 1; fi
    grep -oE "VERIFY_FAILED: $e — .*" $ud.fejl.txt | grep -qxF "VERIFY_FAILED: $e — ${ROED_GRUND[$e]}" \
      || { koder $ud.fejl.txt; print -u2 "FEJL E2_FOER_GRUND: enheden $e er rød af en anden grund end den ventede"; return 1; }
    print "OK verify_foer: enheden $e er rød, som den skal være før blokken: ${ROED_GRUND[$e]}"
  done
}
foermaaling() {
  laes foer $T/foer.sql 'OK foer: ' || stop E2_FOER "før-målingen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
  laes foertal $T/maal.sql 'ANTAL foertal_saet_ret_embede ' || stop E2_FOER "optællingen stoppede; intet er ændret (udskrift $UD/foertal-$STEMPEL.fejl.txt)"
  enheder_foer || stop E2_FOER "verify-enhederne er ikke, som de skal være før blokken; intet er ændret (udskrifter $UD/verify-*-$STEMPEL.fejl.txt)"
}
gem_funktioner() {  # de fire funktioner, som de er nu; foer.sql i transaktionen kræver bagefter, at det stadig er dem
  local f=$UD/funktioner-foer-$STEMPEL.sql
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c 'SET LOCAL search_path = pg_catalog' -c "SELECT format(E'-- %s · ejer %s · proacl %s\n%s;\n', p.oid::regprocedure, p.proowner::regrole, coalesce(p.proacl::text, 'NULL'), pg_get_functiondef(p.oid))
      FROM pg_proc p WHERE p.oid IN (to_regprocedure('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)'), to_regprocedure('private.historik_handling_regel()'),
        to_regprocedure('private.historik_linjer_for(bigint[],text,bigint)'), to_regprocedure('private.relationers_oprindelse(bigint[])')) ORDER BY 1" > $f 2> $f.fejl.txt \
    && [[ "$(grep -c '^CREATE OR REPLACE FUNCTION ' $f)" == 4 ]] || stop E2_BACKUP "de fire funktioner kunne ikke gemmes; intet er ændret (udskrift $f.fejl.txt)"
  rm -f $f.fejl.txt
  print "OK backup: de fire funktioner, blokken erstatter, ligger i $f"
  print "OK backup_sha256: $(sha $f)"
}
historik_tid() {  # etape 1's læsende måling (sine egne to READ ONLY-transaktioner); kun tiderne vises, og en langsom historik er en BEMÆRK
  local ud=$UD/historik-$STEMPEL langsom
  if ! psql -X -f $T/historik.sql > $ud.txt 2> $ud.fejl.txt; then
    ! grep -q 'no rows returned for' $ud.fejl.txt || print -u2 "FEJL E2_MAAL_TOM: målingen fandt ingen redaktør i databasen"
    koder $ud.fejl.txt; return 1
  fi
  grep -q '^MAAL historik_person_side1_median ' $ud.txt || { print -u2 "FEJL E2_OK_MANGLER: målingen af historikken er ikke hel"; return 1; }
  tal $ud.txt | grep '^MAAL '
  langsom=$(LC_ALL=C awk -v g=$GRAENSE_PROD '$1=="MAAL" && $2 ~ /^historik_.*_median$/ && $3+0 > g {printf "%s %s ms  ", $2, $3}' $ud.txt)
  if [[ -n $langsom ]]; then print "BEMÆRK E2_LANGSOM: over $GRAENSE_PROD ms: ${langsom}— blokken bliver stående, men web merges ikke, før det er afgjort (runbookens afsnit 3)"
  else print "OK historik: alle medianer er højst $GRAENSE_PROD ms"; fi
}
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t=$EPOCHREALTIME
  shift
  trap "print -u2 'STOP E2_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  "${P[@]}" -1 "${GRAENSER[@]}" "$@" -c "SELECT 'e2 sidste linje'" > $ud.txt 2> $ud.fejl.txt || rc=$?
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop E2_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    stop E2_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'e2 sidste linje' $ud.txt || stop E2_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
# Ingen eksisterende relation må skifte oprindelse (bogens eller redaktionens): det afgør, hvad der kan fjernes.
SAMME_OPRINDELSE=(-c "DO \$o\$ BEGIN IF current_setting('e2ddl.foer') IS DISTINCT FROM current_setting('e2ddl.efter') THEN
  RAISE EXCEPTION 'E2_OPRINDELSE: en relation har skiftet oprindelse, eller nogen gemte imens; intet ændret' USING ERRCODE = '55000'; END IF; END \$o\$")
MAAL_FOER=(-c '\set maerke foer' -f $T/maal.sql)
MAAL_EFTER=(-c '\set maerke efter' -f $T/maal.sql)

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    foermaaling
    print "OK foer_samlet: $MILJOE står, som blokken forventer; intet er ændret"
    ;;

  deploy)
    foermaaling
    gem_funktioner
    slut_tid blok
    transaktion udrulning -f $T/foer.sql "${MAAL_FOER[@]}" "${START_TID[@]}" -f $T/blok.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" "${MAAL_EFTER[@]}" "${SAMME_OPRINDELSE[@]}" -f $T/enheder.sql
    for e in $ENHEDER; do
      grep -qF "OK: $e — " $UD/udrulning-$STEMPEL.fejl.txt || stop E2_OK_MANGLER "enheden $e's OK-linje mangler. Blokken ER lagt på; kør den ikke igen, kør --efter"
    done
    print "OK udrulning: blokken redaktion-etape2 er i $MILJOE, og alle ${#ENHEDER} verify-enheder er grønne. Næste:"
    print -r -- "$KALD --efter"
    ;;

  efter)
    laes eftertal $T/maal.sql 'ANTAL eftertal_saet_ret_embede ' || stop E2_EFTER "optællingen stoppede (udskrift $UD/eftertal-$STEMPEL.fejl.txt)"
    alle_enheder || stop E2_EFTER "en verify-enhed er ikke grøn i $MILJOE (udskrifter $UD/verify-*-$STEMPEL.fejl.txt)"
    historik_tid || stop E2_EFTER "målingen af historikken stoppede; enhederne ovenfor er grønne, og intet er ændret (udskrift $UD/historik-$STEMPEL.fejl.txt)"
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  fortryd)
    slut_tid fortryd
    transaktion fortryd-ddl "${MAAL_FOER[@]}" "${START_TID[@]}" -f $T/fortryd.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/foer.sql "${MAAL_EFTER[@]}" "${SAMME_OPRINDELSE[@]}"
    n=$(awk '$1=="ANTAL" && $2 ~ /^efter_saet_(ret_embede|erstat_egen)$/ {n += $3} END {print n + 0}' $UD/fortryd-ddl-$STEMPEL.txt)
    (( n == 0 )) || print "BEMÆRK E2_UDEN_FORTRYD: $n gemte rettelser ses stadig i historikken, men uden »Fortryd«, til blokken lægges på igen (runbookens afsnit 6)"
    n=$(awk '$1=="ANTAL" && $2=="efter_saet_fjernet_embede" {print $3}' $UD/fortryd-ddl-$STEMPEL.txt)
    (( n == 0 )) || print "BEMÆRK E2_FJERNEDE_EMBEDER: $n fjernede embeder må ikke genskabes med »Fortryd«, før blokken er lagt på igen (runbookens afsnit 6)"
    print "OK fortryd-ddl: blokken er fjernet fra $MILJOE; foer.sql er grøn igen ($PROD_SQL)"
    ;;
esac
