#!/usr/bin/env zsh
# Prod-scriptet for blokken tillaeg-l3 i db-migrations.sql (7b L3, docs/superpowers/plans/2027-01-01-7b-l3-skriver.md, opgave 9). Køres efter
# projektejerens ja, fra et rent checkout af det godkendte commit. Runbook: docs/runbooks/2027-01-02-tillaeg-l3-ddl.md.
# Bygget efter tools/tillaeg-l2-ddl/koer-blok.zsh.
#
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh --backup                       pg_dump -Fc af prod til ~/.private/tillaeg-l3/ (0600)
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod (READ ONLY-transaktion)
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod; kræver en frisk sikkerhedskopi (kraev-frisk)
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod: verify-enheden og svartiden
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/tillaeg-l3-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod; kræver også en frisk sikkerhedskopi
#
# --jeg-mener-det kører i ÉN transaktion: foer.sql og blokkens funktioner, som ikke låser noget, og så som én besked til serveren den låsende del, verify-enheden
# og COMMIT. Mens den besked kører, venter gæsternes opslag af personfakta. fortryd-ddl er delt på samme måde. Stopper noget før COMMIT, er intet ændret; kommer
# fejlen under eller efter COMMIT, siger scriptet, at udfaldet er ukendt. Er en lås optaget i over 300 ms, rulles alt tilbage og prøves igen, højst 10 gange.
#
# Før enhver forbindelse udtrækkes blokken og verify-enheden af checkoutet (præcis ét par hver), og de seks SHA-256 nedenfor skal passe; byg.py skriver dem.
# Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet skrives til filer i ~/.private/tillaeg-l3/ (0600), fordi det kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB i ~/.Renviron (udskrives aldrig); brugeren eller værten skal nævne prods projekt-id, og
# certifikatet kontrolleres (verify-full). Test: L3_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under L3_DDL_PRIVAT_ROD og kalder
# L3_DDL_KRAEV i stedet for kopiværktøjet.
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=1380ec80cfcd7992173f2fb0e521d6eadfd9f4b359ffec80bc5f46a8df387699
SHA_ENHED=ea10ff2c3e1e199cd7d3b149c6c41580951ebd05e30ab260facbb2efc998f28d
SHA_FOER=78afb28305ee9fbdec4e4c893136da0069b26d146e582b7ab0e3ce0ec973f7a9
SHA_FORTRYD=3208340f4fd1d3e4788fc6bcdd8c4bf658fa34b2cfd4a15a5adb022935e5bedb
SHA_MAAL=6f55a5f380f354f0a51783ed12d8731c2eb2bab385176ad9468bf559a4ec3261
SHA_KATALOG=7555d8310a8d5a8add569f59cfdf61e3dc8e8fbe6e8f897e1b97608254eb76d1
GRAENSE_LAAS=1000    # ms, fra første lås til lige før COMMIT i generalprøven
GRAENSE_SVARTID=10   # procent, så meget langsommere må public_person_facts højst blive i generalprøven
FORSOEG=10           # så mange gange prøves en transaktion, der ikke fik sine låse
FRI_MB=2048          # mindste fri plads til generalprøven
# De eneste låse ud over almindelig læsning og skrivning, blokken og tilbagerulningen må tage. Reglernes tabel låses helt af begge; resten kun af tilbagerulningen.
VENTEDE_LAASE='laas_AccessExclusiveLock_interpretation_promotion_rule
laas_AccessExclusiveLock_interpretation_promotion_rule_line laas_ShareRowExclusiveLock_interpretation_promotion_rule laas_ShareRowExclusiveLock_interpretation_promotion_rule_line
laas_ShareRowExclusiveLock_creation_import laas_ShareRowExclusiveLock_creation_import_batch'

KALD="zsh tools/tillaeg-l3-ddl/koer-blok.zsh"
GPDB=''; GP_OK=0; HALV=''; RYDDET=0
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--backup | --generalproeve <dumpfil> | --foer | --jeg-mener-det | --efter | fortryd-ddl [--jeg-mener-det]]"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
TILSTAND=''; DUMP=''
if (( $# == 0 )); then TILSTAND=toerloeb
elif (( $# == 1 )); then
  case $1 in
    --backup) TILSTAND=backup ;; --foer) TILSTAND=foer ;; --efter) TILSTAND=efter ;; --jeg-mener-det) TILSTAND=deploy ;;
    fortryd-ddl) TILSTAND=fortryd-toerloeb ;;
    *) brug ;;
  esac
elif (( $# == 2 )); then
  if [[ $1 == fortryd-ddl && $2 == --jeg-mener-det ]]; then TILSTAND=fortryd
  elif [[ $1 == --generalproeve && -n $2 && $2 != -* ]]; then TILSTAND=generalproeve; DUMP=$2
  else brug; fi
else brug; fi

# Testflaget skal være præcis 1 eller helt usat; alt andet er en fejl, aldrig et fald til prod.
TEST=0
if [[ -n ${L3_DDL_TEST+x} ]]; then
  [[ $L3_DDL_TEST == 1 ]] || { print -u2 "STOP L3_TESTFLAG: L3_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${L3_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP L3_TESTFLAG: testtilstand kræver L3_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${L3_DDL_KRAEV:-} ]] || { print -u2 "STOP L3_TESTFLAG: testtilstand kræver L3_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$L3_DDL_PRIVAT_ROD/tillaeg-l3
else
  [[ -z ${L3_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP L3_TESTFLAG: L3_DDL_PRIVAT_ROD er sat uden L3_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${L3_DDL_KRAEV+x} ]] || { print -u2 "STOP L3_TESTFLAG: L3_DDL_KRAEV er sat uden L3_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/tillaeg-l3
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/tillaeg-l3-ddl/koer-blok.zsh ]] \
  || stop L3_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
T=$(mktemp -d)
ryd_op() {  # [<exitkoden>]
  local rc=${1:-$?} f
  (( ! RYDDET )) || return 0
  RYDDET=1
  trap '' INT TERM HUP
  rm -rf "$T"
  if [[ -n $HALV && -e $HALV ]]; then
    mv -f "$HALV" "$HALV.ufuldstaendig"
    print -- "HUSK: backuppen blev ikke færdig. Den halve fil hedder nu $HALV.ufuldstaendig og kan rumme oplysninger om nulevende. Brug den ikke"
  fi
  [[ $TILSTAND != generalproeve ]] || (( GP_OK )) || print -u2 -- "STOP generalproeve: prod er ikke rørt. Udrul IKKE. Vis linjerne${GPDB:+, og slet kopien}"
  # En fejltekst fra databasen kan citere rækker om nulevende. Efter en grøn kørsel er der intet at bruge filerne til.
  f=(); [[ -z ${STEMPEL:-} ]] || f=($UD/*-$STEMPEL.fejl.txt(N))
  if (( rc == 0 )); then (( ! $#f )) || rm -f -- $f
  else f=(${^f}(NL+0)); (( ! $#f )) || print -- "HUSK: disse fejlfiler kan rumme oplysninger om nulevende. Slet dem, når årsagen er fundet: $f"; fi
  [[ -z $GPDB ]] || print -- "HUSK: kopien $GPDB ligger stadig på maskinen og rummer oplysninger om nulevende. Slet den nu:
dropdb $GPDB"
}
afbrudt() { ryd_op $1; trap - EXIT; exit $1; }
faelder() { trap 'afbrudt 130' INT; trap 'afbrudt 143' TERM; trap 'afbrudt 129' HUP; }
trap ryd_op EXIT
faelder

# --- 1. udtræk og SHA-256 (før enhver forbindelse); der køres kun de kontrollerede kopier -----------------------------------
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop L3_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
del() {  # <fil uden .sql> <linjen, hvor låsene begynder>: de to dele er tilsammen filen, hvis sum lige er kontrolleret
  awk -v m="$2" -v a=$T/$1-1.sql -v b=$T/$1-2.sql '$0==m{n++} {print > (n ? b : a)} END{if(n!=1) exit 1}' $T/$1.sql && cat $T/$1-1.sql $T/$1-2.sql | cmp -s - $T/$1.sql \
    || stop L3_UDTRAEK "linjen, hvor $1 begynder at låse, findes ikke præcis én gang; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN tillaeg-l3' '-- END tillaeg-l3' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY tillaeg-l3' '-- END-VERIFY tillaeg-l3' $T/enhed.sql
cp $REPO/tools/tillaeg-l3-ddl/foer.sql $T/foer.sql
cp $REPO/tools/tillaeg-l3-ddl/fortryd.sql $T/fortryd.sql
cp $REPO/tools/tillaeg-kerne-ddl/maal-tillaeg-binding.sql $T/maal.sql
cp $REPO/tools/tillaeg-kerne-ddl/katalog.sql $T/katalog.sql
for par in blok:$SHA_BLOK enhed:$SHA_ENHED foer:$SHA_FOER fortryd:$SHA_FORTRYD maal:$SHA_MAAL katalog:$SHA_KATALOG; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop L3_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
del blok '-- Herfra låses der.'
del fortryd '-- Herfra låses der til COMMIT.'
print "OK sha: blok ${SHA_BLOK[1,12]}, enhed ${SHA_ENHED[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, maal ${SHA_MAAL[1,12]}, katalog ${SHA_KATALOG[1,12]}; checkout $(cd $REPO && git rev-parse --verify -q HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion foer.sql, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og verify-enheden"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det giver de tolv funktioner prods kroppe og fjerner de ti nye funktioner, de syv regler og regeltypen"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $L3_DDL_KRAEV kraev-frisk || stop L3_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop L3_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop L3_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop L3_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop L3_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  TESTBASE=${PGDATABASE:-tillaeg_l3}
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop L3_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
else
  for v in PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE PGSSLROOTCERT PGPASSFILE; do unset $v; done
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; export PGDATABASE
  # Som sikkerhedskopien: serveren skal bevise med Supabases eget rodcertifikat, at den er den rigtige. ~/.Renviron kan ikke slække på det.
  export PGSSLMODE=verify-full PGSSLROOTCERT=$REPO/tools/sikkerhedskopi/supabase-ca.crt
  [[ -r $PGSSLROOTCERT ]] || stop L3_FORBINDELSE "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler"
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop L3_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop L3_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=tillaeg-l3-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"
chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose)
MILJOE=prod; (( TEST )) && MILJOE=testbase; [[ $TILSTAND != generalproeve ]] || MILJOE='lokal kopi'
PRAEFIKS=daa-prod; (( TEST )) && PRAEFIKS=daa-test
if [[ $TILSTAND == generalproeve ]]; then UKENDT='Det gælder kun kopien'; SE_EFTER='Det gælder kun kopien'
else
  UKENDT='UDFALD UKENDT — kør --foer, før noget køres igen (runbookens afsnit »Hvis noget går galt«)'
  SE_EFTER='Blokken ER lagt på; kør den ikke igen, kør --efter'
  [[ $TILSTAND != fortryd ]] || SE_EFTER='Blokken ER fjernet; kør --foer'
fi

# Kun kendte linjeformer når terminalen: tal, OK-linjer, egne koder og SQLSTATE. Efter en L3_-kode må det stå, som filerne selv skriver: tekniske navne, id'er og antal.
tal() { grep -E '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9]+([.][0-9]+)?( ms)?|OK .*)$' "$1" || true; }
koder() {
  grep -oE '(L3_(FOER|FORTRYD)_[A-Z0-9_]+(: ([A-Za-z0-9_.,()=/: -]|\[\])+)?|VERIFY_FAILED: tillaeg-l3)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
  ! grep -q 'L3_FOER_BLOK_FINDES' "$1" || print "BEMÆRK L3_BLOK_FINDES: blokken er allerede lagt på. Kør den ikke igen; kør --efter"
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop L3_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
SRV_MAJOR=${${srv#*|}%%|*}
# Ældre psql viser kun det sidste svar på en besked med flere sætninger; så ville tiden og låsene mangle.
KLIENT=$(psql --version | awk '{split($3, v, "."); print v[1]}')
(( KLIENT >= 15 )) || stop L3_FORBINDELSE "psql er version $KLIENT; der kræves mindst 15"
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop L3_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# Efter en tabt forbindelse kan databasen stadig være i gang med COMMIT. Så længe er basens tilstand ikke afgjort. Kun denne base, og ikke forbindelser, der bare
# står åbne (pooleren gemmer dem).
ingen_anden() {
  local n i
  for i in {1..6}; do
    n=$("${P[@]}" -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$PGAPPNAME' AND datname = current_database() AND pid <> pg_backend_pid() AND state IS DISTINCT FROM 'idle'" 2> /dev/null) \
      || stop L3_FORBINDELSE "kan ikke se, om en tidligere kørsel stadig er i gang; intet er ændret"
    [[ $n != 0 ]] || return 0
    sleep 1
  done
  stop L3_STADIG_I_GANG "$n anden forbindelse med dette scripts navn arbejder stadig i basen, så udfaldet af den er ikke afgjort. Vent et par minutter, og kør --foer igen. Intet er ændret"
}
[[ $TILSTAND != (foer|deploy|fortryd) ]] || ingen_anden

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
# Navnet sættes også i transaktionen, for pooleren giver det ikke altid videre. Falder nettet mellem to beskeder, slipper databasen låsene efter ét minut.
NAVN=(-c "SET LOCAL application_name = '$PGAPPNAME'" -c "SET LOCAL idle_in_transaction_session_timeout = '60s'")
GRAENSER=(-c "SET LOCAL lock_timeout = '300ms'" -c "SET LOCAL statement_timeout = '30s'")
# Alt fra den første låsende sætning til og med COMMIT er én besked, for i prod koster hver besked en tur over nettet, mens låsene holdes.
med_laase() {  # <navn> <filer…>: MED_LAASE = tidtagning, filerne, tid og låse, COMMIT. Filerne må kun rumme SQL
  local navn=$1 f
  shift
  MED_LAASE="SELECT set_config('l3ddl.start', clock_timestamp()::text, true);"$'\n'
  # Filerne kan sætte grænserne tilbage til sidst, så de gives igen før hver. Grænsen på 1 sekund gælder hver sætning for sig.
  for f; do MED_LAASE+="SET LOCAL lock_timeout = '300ms'; SET LOCAL statement_timeout = '1s';"$'\n'"$(<$f)"$'\n'; done
  # Tiden fra lige før den første sætning, og låse på tabeller og views ud over almindelig læsning og skrivning.
  MED_LAASE+="SET LOCAL statement_timeout = '1s';
SELECT 'MAAL $navn ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('l3ddl.start')::timestamptz), 1) || ' ms'
    || coalesce((SELECT string_agg(DISTINCT E'\\nANTAL laas_' || l.mode || '_' || c.relname || ' 1', '') FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm')), '');
COMMIT;
SELECT 'l3 sidste linje'"
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL L3_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL L3_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
enhed() { laes verify$1 $T/enhed.sql 'OK: tillaeg-l3 — ' && print "OK verify: enheden tillaeg-l3 er grøn"; }
svartid() {  # læserens svartid. Uden rækker er tiden målt på ingenting og må ikke tælle som grøn
  laes maal$1 $T/maal.sql 'OK maal: ' || return 1
  grep -qE '^ANTAL svartid_raekker [1-9]' $UD/maal$1-$STEMPEL.txt || { print -u2 "FEJL L3_MAAL_TOM: læserens funktion gav ingen rækker, så svartiden er ikke målt på noget"; return 1; }
}
andre() {  # <fil>: en glemt transaktion eller en andens backup stopper intet her, men skal ses: den kan stå i vejen for det næste
  ! grep -qE '^ANTAL (glemte_transaktioner|backup_i_gang) [1-9]' $1 \
    || print "BEMÆRK L3_ANDRE: en anden forbindelse har en gammel, åben transaktion, eller en backup er i gang. Se runbookens afsnit »Er andre i vejen?«, før du går videre"
}
svartid_tal() { LC_ALL=C awk '$1=="MAAL" && $2=="person_facts" {print $3}' $UD/maal$1-$STEMPEL.txt; }
# Linjen med tiden er det sidste før COMMIT. Står den der, kan COMMIT være gennemført, selv om psql melder en fejl.
ved_commit() { grep -qE '^MAAL (laas_til_commit|fortryd) ' $1; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet. Argumenterne køres først; til sidst MED_LAASE, som selv slutter med COMMIT
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t n
  shift
  trap "print -u2 'STOP L3_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  for (( n = 1; ; n++ )); do
    rc=0; t=$EPOCHREALTIME
    "${P[@]}" -c 'BEGIN ISOLATION LEVEL READ COMMITTED' "${NAVN[@]}" "${GRAENSER[@]}" "$@" -c "$MED_LAASE" > $ud.txt 2> $ud.fejl.txt || rc=$?
    # 55P03: låsen kom ikke i tide; 40P01: databasen afbrød os. Begge dele er rullet helt tilbage, når COMMIT ikke var nået.
    (( (rc == 1 || rc == 3) && n < FORSOEG )) && ! ved_commit $ud.txt && grep -qE 'ERROR: +(55P03|40P01):' $ud.fejl.txt || break
    sleep 1
  done
  print "ANTAL ${navn//-/_}_forsoeg $n"
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop L3_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    if ved_commit $ud.txt; then
      stop L3_UDFALD_UKENDT "$navn fejlede under eller efter COMMIT, så ændringen kan være gennemført. $UKENDT"
    fi
    stop L3_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'l3 sidste linje' $ud.txt || stop L3_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  # Herfra er ændringen gemt. En afbrydelse skal sige det, indtil tilstanden selv har sagt det.
  trap "print -u2 'STOP L3_AFBRUDT_EFTER: afbrudt, efter at $navn var gemt. $SE_EFTER'; afbrudt 1" INT TERM HUP
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: foer.sql og funktionerne, og så den låsende del, verify-enheden og COMMIT
  med_laase laas_til_commit $T/blok-2.sql $T/enhed.sql
  transaktion $1 -f $T/foer.sql "${GRAENSER[@]}" -f $T/blok-1.sql
  grep -qF 'OK: tillaeg-l3 — ' $UD/$1-$STEMPEL.fejl.txt || stop L3_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
  [[ $TILSTAND != generalproeve ]] || faelder
}
rul_tilbage() {  # <navn>: de gamle kroppe, og så låsene, kontrollen af brug, resten og COMMIT
  med_laase fortryd $T/fortryd-2.sql
  transaktion $1 -f $T/fortryd-1.sql
  [[ $TILSTAND != generalproeve ]] || faelder
}

# --- 3b. kun generalprøven -------------------------------------------------------------------------------------------------
# Antal rækker i hver tabel i public og private. De to første linjer er dem, --foer sammenligner med.
raekketal() {
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" \
    -c "SELECT 'ANTAL raekker_' || n.nspname || '.' || c.relname || ' ' || (xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
          FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname IN ('public', 'private') AND c.relkind = 'r' ORDER BY n.nspname COLLATE \"C\", c.relname COLLATE \"C\""
}
maal_kopi() {  # <navn>: kataloget og rækketallene, som de er nu
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -f $T/katalog.sql > $T/katalog-$1 2> $UD/gp-katalog-$STEMPEL.fejl.txt \
    && (( $(grep -c '^fn|' $T/katalog-$1) >= 100 )) && raekketal > $T/antal-$1 2>> $UD/gp-katalog-$STEMPEL.fejl.txt || stop L3_GP "kataloget eller rækketallene på kopien kunne ikke læses"
}
kun_ventet() {  # efter blokken: præcis de 22 funktioner og reglens CHECK er anderledes, og kun de fjorten regelrækker er nye
  { grep -oE '^CREATE OR REPLACE FUNCTION (public|private)\.[a-z0-9_]+' $T/blok.sql | sed -E 's/^.* (public\.)?/fn|/'
    print 'con|private.interpretation_promotion_rule.interpretation_promotion_rule_mode_check'; } | LC_ALL=C sort > $T/skal-aendres
  LC_ALL=C comm -3 $T/katalog-foer $T/katalog-blok | sed $'s/^\t//' | cut -d'|' -f1,2 | sed 's/(.*$//' | LC_ALL=C sort -u > $T/aendret
  print "ANTAL katalog_aendret $(wc -l < $T/aendret | tr -d ' ')"
  cmp -s $T/skal-aendres $T/aendret || stop L3_GP_KATALOG "blokken ændrer andet end ventet i kataloget: $(LC_ALL=C comm -3 $T/skal-aendres $T/aendret | tr -d '\t' | paste -sd' ' -)"
  awk '$2 ~ /^raekker_private\.interpretation_promotion_rule(_line)?$/ {$3 += 7} {print}' $T/antal-foer | cmp -s - $T/antal-blok \
    || stop L3_GP_DATA "blokken ændrer antallet af rækker i andet end reglernes to tabeller (syv i hver)"
  print "OK kun_ventet: blokken ændrer tolv funktioner og en regel, tilføjer ti funktioner og giver fjorten nye regelrækker. Ingen ændringssæt og ingen hændelser i loggen"
}
samme() {  # <a> <b> <hvad>: kataloget og rækketallene er de samme to gange
  cmp -s $T/katalog-$1 $T/katalog-$2 && cmp -s $T/antal-$1 $T/antal-$2 && return 0
  print "ANTAL katalog_linjer_der_afviger $(LC_ALL=C comm -3 $T/katalog-$1 $T/katalog-$2 | wc -l | tr -d ' ')"
  stop L3_GP_RUNDTUR "$3"
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop L3_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    andre $UD/foer-$STEMPEL.txt
    a=($UD/$PRAEFIKS-*-foer-tillaeg-l3.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK L3_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s <(grep '^ANTAL change_' $a[1]) <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK L3_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken tillaeg-l3 er i $MILJOE, og verify-enheden er grøn. Næste:"
    faelder
    print -r -- "$KALD --efter"
    ;;

  efter)
    enhed '' || stop L3_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    svartid '' || stop L3_MAAL "målingen svarede ikke, eller den var tom (udskrift $UD/maal-$STEMPEL.fejl.txt)"
    "${P[@]}" -c "SELECT 'ANTAL glemte_transaktioner ' || count(*) FILTER (WHERE state LIKE 'idle in transaction%' AND xact_start < clock_timestamp() - interval '10 seconds')
        || E'\\nANTAL backup_i_gang ' || count(*) FILTER (WHERE application_name ILIKE '%dump%' OR state = 'active' AND query ILIKE 'COPY %TO stdout%')
      FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid()" > $UD/andre-$STEMPEL.txt 2> $UD/andre-$STEMPEL.fejl.txt \
      || stop L3_FORBINDELSE "kan ikke se, om andre er i gang. Blokken er på plads, og verify-enheden er grøn"
    tal $UD/andre-$STEMPEL.txt; andre $UD/andre-$STEMPEL.txt
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: de tolv funktioner er som før blokken i $MILJOE, og resten af blokken er væk. Næste:"
    faelder
    print -r -- "$KALD --foer"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-tillaeg-l3.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop L3_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop L3_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$(raekketal 2> $UD/backup-$STEMPEL.fejl.txt) || stop L3_BACKUP "kan ikke tælle rækkerne; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop L3_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop L3_BACKUP "dumpet kan ikke læses igen; brug det ikke"
    # Tallene skal være dumpets: er der gemt noget imens, passer de måske ikke, og så ville generalprøven stoppe på det.
    [[ "$(raekketal 2>> $UD/backup-$STEMPEL.fejl.txt)" == "$antal" ]] || stop L3_BACKUP "der blev gemt noget i basen, mens dumpet blev taget; tag et nyt"
    HALV=''
    chmod 600 "$f"
    print -r -- "$antal" > $f.antal
    print "OK backup: $f"
    print "ANTAL backup_byte $(wc -c < "$f" | tr -d ' ')"
    print "OK backup_sha256: $(sha "$f")"
    print "Næste:"
    print -r -- "$KALD --generalproeve ${(q)f}"
    ;;

  generalproeve)
    [[ -f $DUMP && -r $DUMP ]] || stop L3_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop L3_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop L3_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop L3_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt"
    # Tallene fra --backup er det eneste, der kan vise, at alle rækker kom med.
    [[ -s $DUMP.antal ]] && grep -q '^ANTAL raekker_' $DUMP.antal || stop L3_GP_ANTAL "ved siden af dumpet mangler $DUMP.antal med antallet af rækker i hver tabel; tag et nyt dump med --backup"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop L3_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=tillaeg_l3_gp_$STEMPEL; (( ! TEST )) || navn=${TESTBASE}_gp_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop L3_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop L3_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop L3_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når den rører public eller private,
    # eller når en tabel der ikke har lige så mange rækker som i basen, dumpet er taget af.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop L3_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop L3_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    raekketal > $T/antal 2>> $f || stop L3_GP_ANTAL "rækkerne på kopien kunne ikke tælles"
    cmp -s $T/antal $DUMP.antal || stop L3_GP_ANTAL "kopien har ikke lige så mange rækker som dumpet, så den er ikke hel"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop L3_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, alle $(grep -c '^ANTAL raekker_' $T/antal) tabeller har lige så mange rækker som i dumpet, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || stop L3_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    maal_kopi foer
    svartid -gp-foer || stop L3_GP "målingen svarede ikke på kopien før blokken, eller den var tom (udskrift $UD/maal-gp-foer-$STEMPEL.fejl.txt)"
    laeg_paa gp-blok
    enhed -gp1 || stop L3_GP "verify-enheden er ikke grøn på kopien"
    maal_kopi blok; kun_ventet
    svartid -gp || stop L3_GP "målingen svarede ikke på kopien, eller den var tom (udskrift $UD/maal-gp-$STEMPEL.fejl.txt)"
    rul_tilbage gp-fortryd
    laes gp-foer-igen $T/foer.sql 'OK foer: ' || stop L3_GP "før-kontrollen er ikke grøn efter tilbagerulningen (udskrift $UD/gp-foer-igen-$STEMPEL.fejl.txt)"
    maal_kopi fortrudt; samme foer fortrudt "tilbagerulningen gav ikke kopien præcis kataloget og rækkerne fra før blokken"
    print "OK tilbagerulning: kataloget er præcis som før blokken"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop L3_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    maal_kopi igen; samme blok igen "blokken gav ikke det samme anden gang"

    t_foer=$(svartid_tal -gp-foer); t_efter=$(svartid_tal -gp)
    [[ -n $t_foer && -n $t_efter ]] || stop L3_GP "svartiden mangler i målingen"
    print "MAAL person_facts_foer $t_foer ms"
    print "MAAL person_facts_efter $t_efter ms"
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    laase=$(cat $gp | awk -v v="${VENTEDE_LAASE//$'\n'/ }" 'BEGIN{split(v,x," "); for(i in x) ok[x[i]]=1} $1=="ANTAL" && $2 ~ /^laas_/ && !($2 in ok) && !set[$2]++ {printf "%s  ", $2}')
    laas=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_LAAS '$1=="MAAL" && ($2=="laas_til_commit" || $2=="fortryd") && $3+0 > g {printf "%s %s ms  ", $2, $3}')
    langsom=$(LC_ALL=C awk -v a=$t_foer -v b=$t_efter -v g=$GRAENSE_SVARTID 'BEGIN{if (b+0 > a*(1+g/100)) printf "%s ms før, %s ms efter", a, b}')
    [[ -z $laase ]] || print -u2 "STOP L3_LAASE: uventede låse til COMMIT: $laase"
    [[ -z $laas ]] || print -u2 "STOP L3_LAAS_LANG: låsene blev holdt i over $GRAENSE_LAAS ms: $laas. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $langsom ]] || print -u2 "STOP L3_SVARTID: public_person_facts er over $GRAENSE_SVARTID % langsommere: $langsom. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $laase$laas$langsom ]] || exit 1
    GP_OK=1
    print "BEMÆRK L3_IKKE_PROEVET: en kopi kan ikke vise ventetiden med rigtige besøgende, nettet og pooleren, funktionernes ejer i prod (kopien har kun én ejer) eller PostgREST's genindlæsning. Prods server er langsommere, så låsetiden dér kan være længere"
    print "OK generalproeve: alle trin er grønne; låsene holdes under $GRAENSE_LAAS ms, og personfakta er højst $GRAENSE_SVARTID % langsommere"
    ;;
esac
