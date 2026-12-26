#!/usr/bin/env zsh
# Redaktion etape 3 (#552): prod-scriptet for blokken redaktion-etape3 i db-migrations.sql (to læsefunktioner). Køres KUN af projektejeren i
# eget shell, fra et rent checkout af det godkendte commit. Runbook: docs/runbooks/2026-12-26-redaktion-etape3-ddl.md.
# Bygget efter tools/fakta-laeseregel-ddl/koer-blok.zsh.
#
#   zsh tools/redaktion-etape3-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/redaktion-etape3-ddl/koer-blok.zsh --generalproeve                blok, tilbage og blok på en LOKAL kopi (PG*-miljøet); rører ikke prod
#   zsh tools/redaktion-etape3-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod
#   zsh tools/redaktion-etape3-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod
#   zsh tools/redaktion-etape3-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod: verify-enhed, adgang og svartid
#   zsh tools/redaktion-etape3-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod
#
# --jeg-mener-det og fortryd-ddl kræver en frisk sikkerhedskopi (kraev-frisk). Hver kører i ÉN transaktion: stopper et led, er intet ændret.
# Udskrift: kun OK-, MAAL- og ANTAL-linjer og koder. Alt andet, psql siger, skrives til filer i ~/.private/redaktion-etape3/ (0600),
# fordi en fejltekst fra databasen kan bære data om nulevende.
# Forbindelsen til prod: SUPABASE_* i ~/.Renviron (udskrives aldrig), med kontrolleret certifikat (verify-full).
# Test: E3_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under E3_DDL_PRIVAT_ROD og springer kraev-frisk over.
set -euo pipefail
setopt NO_XTRACE
umask 077

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=73e00d54d50a87547152c6944e698ec5fb8f3abe80b03b3317463d5713aa3579
SHA_ENHED=78f0e25e1e1862ceeffe76f6743ba430f4cea68a7a465e169da4de72aeb48e13
SHA_FOER=2799527df72046fc95b6f335d1da2f2c3255b6e8ce9dc6e40e2b4933a44f3948
SHA_EFTER=60f7a0faa3fea3a60f95b5c292e5a0130963eabbef638a0b97b39373b97696b3
SHA_FORTRYD=cab63538a551cac7fecbbc559cffbdc5a3e5ab2a89ee9eebb9b9ac3ff05aef35
GRAENSE_FOERSTE=2000   # ms, første kald i en ny forbindelse (projektejeren 25/12)
GRAENSE_MEDIAN=700     # ms, de næste kald

KALD="zsh tools/redaktion-etape3-ddl/koer-blok.zsh"
UKENDT='UDFALD UKENDT — kør --foer, før noget køres igen (runbookens afsnit »Hvis noget går galt«)'
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--generalproeve | --foer | --jeg-mener-det | --efter | fortryd-ddl --jeg-mener-det]"; exit 2; }

(( $# <= 2 )) || brug
case "$#:${1:-}:${2:-}" in
  0::) TILSTAND=toerloeb ;;
  1:--generalproeve:) TILSTAND=generalproeve ;;
  1:--foer:) TILSTAND=foer ;;
  1:--jeg-mener-det:) TILSTAND=deploy ;;
  1:--efter:) TILSTAND=efter ;;
  2:fortryd-ddl:--jeg-mener-det) TILSTAND=fortryd ;;
  *) brug ;;
esac

# Testflaget skal være præcis 1 eller helt usat; alt andet er en fejl, aldrig et fald til prod.
TEST=0; UD=$HOME/.private/redaktion-etape3
if [[ -n ${E3_DDL_TEST+x} ]]; then
  [[ $E3_DDL_TEST == 1 && -n ${E3_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP E3_TESTFLAG: E3_DDL_TEST=1 kræver E3_DDL_PRIVAT_ROD; intet kørt"; exit 2; }
  TEST=1; UD=$E3_DDL_PRIVAT_ROD/redaktion-etape3
elif [[ -n ${E3_DDL_PRIVAT_ROD+x} ]]; then
  print -u2 "STOP E3_TESTFLAG: E3_DDL_PRIVAT_ROD er sat uden E3_DDL_TEST=1 — test eller prod?"; exit 2
fi

# --- 1. udtræk og SHA-256 før enhver forbindelse; der køres kun de kontrollerede kopier -------------------------------------
REPO=${0:A:h:h:h}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
faelder() { trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP; }
faelder
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop E3_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN redaktion-etape3' '-- END redaktion-etape3' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY redaktion-etape3' '-- END-VERIFY redaktion-etape3' $T/enhed.sql
cp $REPO/tools/redaktion-etape3-ddl/{foer,efter}.sql $T/
cp $REPO/docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql $T/fortryd.sql
for par in blok:$SHA_BLOK enhed:$SHA_ENHED foer:$SHA_FOER efter:$SHA_EFTER fortryd:$SHA_FORTRYD; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop E3_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
print "OK sha: de fem filer er de godkendte (blok ${SHA_BLOK[1,12]}); checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"
if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører før-kontrol, blok, verify-enhed og adgangskontrol i ÉN transaktion"
  exit 0
fi

# Frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine).
if (( ! TEST )) && [[ $TILSTAND == (deploy|fortryd) ]]; then
  zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk \
    || stop E3_INGEN_FRISK_KOPI "intet er ændret. Kør: zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi"
fi

# --- 2. forbindelsen --------------------------------------------------------------------------------------------------------
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  MILJOE='lokal base'
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop E3_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop E3_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ "${PGHOST:-}" == /* && "$PGHOST" != *,* ]] || stop E3_IKKE_LOKAL "PGHOST skal være en socket-mappe"
  [[ -n "${PGDATABASE:-}" ]] || stop E3_IKKE_LOKAL "PGDATABASE skal være sat"
else
  MILJOE=prod
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done   # intet arvet må pege et andet sted hen
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB)=' ~/.Renviron)
  export PGDATABASE=${PGDATABASE:-postgres} PGSSLMODE=verify-full PGSSLROOTCERT=$REPO/tools/sikkerhedskopi/supabase-ca.crt
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop E3_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop E3_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=redaktion-etape3-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"; chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)-$$
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose)
srv=$("${P[@]}" -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop E3_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
[[ $MILJOE == prod || -z "${srv%%|*}" ]] || stop E3_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"
print "OK forbindelse: $MILJOE, rolle ${srv##*|}"

# --- 3. byggestenene --------------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '2s'" -c "SET LOCAL statement_timeout = '30s'")
# Kun kendte linjeformer når terminalen: tal, OK-linjer, egne koder (deres tekst nævner kun funktioner og roller) og SQLSTATE.
tal() { grep -E '^((MAAL|ANTAL) [a-z_]+ [0-9]+([.][0-9]+)?( ms)?|OK .*)$' "$1" || true; }
koder() {
  grep -oE '(E3_(FOER|EFTER)_|VERIFY_FAILED: redaktion-etape3 ).*' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
laes() {  # <fil uden .sql> <tekst, der skal være med>: én fil i sin egen forbindelse og READ ONLY-transaktion
  local ud=$UD/$TILSTAND-$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' "${GRAENSER[@]}" -f $T/$1.sql > $ud.txt 2> $ud.fejl.txt; then
    koder $ud.fejl.txt; stop E3_KONTROL "$1 er ikke grøn i $MILJOE; kontrollen har intet ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qhF -- "$2" $ud.txt $ud.fejl.txt || stop E3_OK_MANGLER "$1 nåede ikke sin OK-linje (udskrift $ud.fejl.txt)"
  tal $ud.txt
}
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0
  shift
  trap "print -u2 'STOP E3_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; exit 1" INT TERM HUP
  "${P[@]}" -1 "${GRAENSER[@]}" "$@" -c "SELECT 'e3 sidste linje'" > $ud.txt 2> $ud.fejl.txt || rc=$?
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if (( rc == 2 || rc > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' $ud.fejl.txt; then
      stop E3_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    stop E3_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'e3 sidste linje' $ud.txt || stop E3_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt | grep -v '^MAAL ' || true   # svartiden måles i --efter, i en ny forbindelse
}
laeg_paa() { transaktion $1 -f $T/foer.sql -f $T/blok.sql "${GRAENSER[@]}" -f $T/enhed.sql -f $T/efter.sql; print "OK $1: blokken er lagt på i $MILJOE, og verify-enhed og adgangskontrol er grønne"; }
rul_tilbage() { transaktion $1 -f $T/fortryd.sql \
    -c "SELECT 1 / (to_regprocedure('public.red_seneste_aendringer(bigint,integer,uuid)') IS NULL AND to_regprocedure('public.red_sted_navneformer_alle()') IS NULL)::int"; print "OK $1: de to funktioner er fjernet fra $MILJOE"; }
efterkontrol() {
  local over
  laes efter 'OK efter: '   # først, så det første kald måles i en helt ny forbindelse
  over=$(LC_ALL=C awk -v f=$GRAENSE_FOERSTE -v m=$GRAENSE_MEDIAN '$1=="MAAL" && (($2=="seneste_foerste_kald" && $3+0>f) || ($2=="seneste_median" && $3+0>m)) {printf "%s %s ms  ", $2, $3}' $UD/$TILSTAND-efter-$STEMPEL.txt)
  # Prods pooler kan give en forbindelse, der har været brugt før; så er første kald ikke målt koldt.
  if awk '$1=="MAAL" && $2=="forbindelsens_alder" && $3+0>10000 {f=1} END{exit !f}' $UD/$TILSTAND-efter-$STEMPEL.txt; then print "BEMÆRK E3_VARM_FORBINDELSE: databasens forbindelse var genbrugt, så første kald er ikke målt i en ny. Vent ti minutter, og kør --efter igen"; fi
  laes enhed 'OK: redaktion-etape3 — '
  print "OK verify: enheden redaktion-etape3 er grøn"
  if [[ -n $over ]]; then print "BEMÆRK E3_LANGSOM: $over— over kravet på $GRAENSE_FOERSTE ms (første kald) eller $GRAENSE_MEDIAN ms (de næste). Funktionerne må blive, men Overblik bygges ikke, før det er afgjort"
  else print "OK svartid: kravet er overholdt"; fi
}

# --- 4. tilstandene ---------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer) laes foer 'OK foer: ' ;;
  deploy) laeg_paa udrulning; print "Næste:"; print -r -- "$KALD --efter" ;;
  efter) efterkontrol; print "OK efterkontrol: blokken er på plads i $MILJOE" ;;
  fortryd) rul_tilbage fortryd-ddl ;;
  generalproeve) laeg_paa proeve-blok; rul_tilbage proeve-tilbage; laeg_paa proeve-blok-igen; efterkontrol; print "OK generalproeve: blok, tilbagerulning og blok igen er grønne på den lokale kopi. Prod er ikke rørt" ;;
esac
