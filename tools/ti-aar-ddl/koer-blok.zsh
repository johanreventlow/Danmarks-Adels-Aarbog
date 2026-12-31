#!/usr/bin/env zsh
# Ti år efter dødsfaldet (#909): prod-scriptet for blokken ti-aar-efter-doeden. Køres efter projektejerens ja, fra et rent checkout af det godkendte
# commit, og aldrig mens en import er i gang. Runbook: docs/runbooks/2026-12-28-ti-aar-efter-doeden-ddl.md. Bygget efter tools/tillaeg-kerne-ddl/koer-blok.zsh.
#
#   zsh tools/ti-aar-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/ti-aar-ddl/koer-blok.zsh --backup                       pg_dump -Fc af prod til ~/.private/ti-aar/ (0600)
#   zsh tools/ti-aar-ddl/koer-blok.zsh --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi med farten før og efter; rører ikke prod
#   zsh tools/ti-aar-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod: hvor mange personer skjules
#   zsh tools/ti-aar-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod
#   zsh tools/ti-aar-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod: verify-enhed, gæstens syn og svartid
#   zsh tools/ti-aar-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/ti-aar-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod
#
# --jeg-mener-det kræver først en frisk sikkerhedskopi (kraev-frisk, docs/runbooks/sikkerhedskopi.md) og kører derefter i ÉN transaktion:
#   foer.sql, som kun læser
#   som én besked til serveren: blokken, verify-enheden og COMMIT
# Stopper en af dem før COMMIT, er intet ændret. Kommer fejlen under eller efter COMMIT, siger scriptet, at udfaldet er ukendt. Er en lås optaget i
# over 300 ms, rulles alt tilbage og prøves igen, højst 10 gange. fortryd-ddl kræver også en frisk kopi og kører tilbagerulningen på samme måde.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét par hver), og de seks SHA-256 nedenfor skal passe. Ukendte
# eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/ti-aar/ (0600), fordi en fejltekst fra
# databasen kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id, og certifikatet kontrolleres (verify-full). Test: TI_AAR_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket,
# skriver under TI_AAR_DDL_PRIVAT_ROD og kalder TI_AAR_DDL_KRAEV i stedet for kraev-frisk (den rigtige nås aldrig i testtilstand).
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=457be433a980299f3cd700d048223e2d8539f676010cda1f04ebd945013d6acf
SHA_FOER=78c870354a91e69dac4aa775fc4076265615b183165baece68dee1c60357f22f
SHA_FORTRYD=aedced3f828ee760c3b01b5cb5cbb709b559ec61ec6067301bf3f1334a3f3f87
SHA_ENHED=7a0562dad059aeb62d896cd47af3e44580fc55fc9779ba2da8a87ce79e403833
SHA_MAAL=e1abd02db167441bf8e82ff31676bfc4ededf94938ffe5270c2d299bbb319d65
SHA_GAEST=cc4d7a1fcb1d66994d068cca49892c55d4703d2cac74ad3ba7f2a3dbdff39a67
GRAENSE_AABEN=5000   # ms, fra blokkens start til lige før COMMIT i generalprøven; ingen tabel låses imens
GRAENSE_SVARTID=500  # ms, personlisten og fakta må højst blive så meget langsommere (planen, opgave 6)
FORSOEG=10           # så mange gange prøves en transaktion, der ikke fik sine låse
FRI_MB=2048          # mindste fri plads til generalprøven

BLOK=ti-aar-efter-doeden
F_FOER=tools/ti-aar-ddl/foer.sql; F_MAAL=tools/ti-aar-ddl/maal.sql; F_GAEST=tools/ti-aar-ddl/gaest.sql
F_FORTRYD=docs/runbooks/2026-12-28-ti-aar-efter-doeden-ddl-fortryd.sql
KALD="zsh tools/ti-aar-ddl/koer-blok.zsh"
GPDB=''; GP_OK=0; HALV=''; RYDDET=0
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--backup | --generalproeve <dumpfil> | --foer | --jeg-mener-det | --efter | fortryd-ddl [--jeg-mener-det]]"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
TILSTAND=''; DUMP=''
if (( $# == 0 )); then TILSTAND=toerloeb
elif (( $# == 1 )); then
  case $1 in
    --backup) TILSTAND=backup ;; --foer) TILSTAND=foer ;; --jeg-mener-det) TILSTAND=deploy ;; --efter) TILSTAND=efter ;;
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
if [[ -n ${TI_AAR_DDL_TEST+x} ]]; then
  [[ $TI_AAR_DDL_TEST == 1 ]] || { print -u2 "STOP TA_TESTFLAG: TI_AAR_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${TI_AAR_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP TA_TESTFLAG: testtilstand kræver TI_AAR_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${TI_AAR_DDL_KRAEV:-} ]] || { print -u2 "STOP TA_TESTFLAG: testtilstand kræver TI_AAR_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$TI_AAR_DDL_PRIVAT_ROD/ti-aar
else
  [[ -z ${TI_AAR_DDL_KRAEV+x} ]] || { print -u2 "STOP TA_TESTFLAG: TI_AAR_DDL_KRAEV er sat uden TI_AAR_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${TI_AAR_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP TA_TESTFLAG: TI_AAR_DDL_PRIVAT_ROD er sat uden TI_AAR_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/ti-aar
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/ti-aar-ddl/koer-blok.zsh ]] \
  || stop TA_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
T=$(mktemp -d)
ryd_op() {
  (( ! RYDDET )) || return 0
  RYDDET=1
  trap '' INT TERM HUP
  rm -rf "$T"
  if [[ -n $HALV && -e $HALV ]]; then
    mv -f "$HALV" "$HALV.ufuldstaendig"
    print -- "HUSK: backuppen blev ikke færdig. Den halve fil hedder nu $HALV.ufuldstaendig og kan rumme oplysninger om nulevende. Brug den ikke"
  fi
  [[ $TILSTAND != generalproeve ]] || (( GP_OK )) || print -u2 -- "STOP generalproeve: prod er ikke rørt. Udrul IKKE. Vis linjerne${GPDB:+, og slet kopien}"
  [[ -z $GPDB ]] || print -- "HUSK: kopien $GPDB ligger stadig på maskinen og rummer oplysninger om nulevende. Slet den nu:
dropdb $GPDB"
}
afbrudt() { ryd_op; trap - EXIT; exit $1; }
faelder() { trap 'afbrudt 130' INT; trap 'afbrudt 143' TERM; trap 'afbrudt 129' HUP; }
trap ryd_op EXIT
faelder

# --- 1. udtræk og SHA-256 (før enhver forbindelse); der køres kun de kontrollerede kopier -----------------------------------
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop TA_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql "-- BEGIN $BLOK" "-- END $BLOK" $T/blok.sql
udtraek $REPO/db-verify.sql "-- BEGIN-VERIFY $BLOK" "-- END-VERIFY $BLOK" $T/enhed.sql
cp $REPO/$F_FOER $T/foer.sql
cp $REPO/$F_FORTRYD $T/fortryd.sql
cp $REPO/$F_MAAL $T/maal.sql
cp $REPO/$F_GAEST $T/gaest.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD enhed:$SHA_ENHED maal:$SHA_MAAL gaest:$SHA_GAEST; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop TA_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
# Tilbagerulningen lægges ind i én -c-besked, og der virker psql's egne \-kommandoer ikke; transaktionen og stop ved fejl står scriptet selv for.
grep -v '^\\set ' $T/fortryd.sql > $T/fortryd-ind.sql
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, enhed ${SHA_ENHED[1,12]}, maal ${SHA_MAAL[1,12]}, gaest ${SHA_GAEST[1,12]}; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion før-kontrollen, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og verify-enheden"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det sætter de gamle funktioner tilbage, så de skjulte personer kan ses igen"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $TI_AAR_DDL_KRAEV kraev-frisk || stop TA_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop TA_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop TA_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop TA_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop TA_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  TESTBASE=${PGDATABASE:-ti_aar}
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop TA_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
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
  [[ -r $PGSSLROOTCERT ]] || stop TA_FORBINDELSE "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler"
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop TA_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop TA_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=ti-aar-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"
chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose)
MILJOE=prod; (( TEST )) && MILJOE=testbase; [[ $TILSTAND != generalproeve ]] || MILJOE='lokal kopi'
PRAEFIKS=daa-prod; (( TEST )) && PRAEFIKS=daa-test
if [[ $TILSTAND == generalproeve ]]; then UKENDT='Det gælder kun kopien'; SE_EFTER='Det gælder kun kopien'
else
  UKENDT='UDFALD UKENDT — kør --foer, før noget køres igen (runbookens afsnit »Hvis noget går galt«; en udrulning og en tilbagerulning læses forskelligt)'
  SE_EFTER='Blokken ER lagt på; kør den ikke igen, kør --efter'
fi

# Kun kendte linjeformer når terminalen: tal, OK-linjer, egne koder og SQLSTATE.
tal() { grep -E '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9]+([.][0-9]+)?( ms)?|OK .*)$' "$1" || true; }
koder() {
  grep -oE '(TA_(FOER|FORTRYD|GAEST|MAAL)_[A-Z0-9_]+|VERIFY_FAILED: ti-aar-efter-doeden)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop TA_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
# Ældre psql viser kun det sidste svar på en besked med flere sætninger; så ville tiden og låsene mangle.
KLIENT=$(psql --version | awk '{split($3, v, "."); print v[1]}')
(( KLIENT >= 15 )) || stop TA_FORBINDELSE "psql er version $KLIENT; der kræves mindst 15"
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop TA_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '300ms'" -c "SET LOCAL statement_timeout = '30s'")
# Alt fra blokkens første sætning til og med COMMIT sendes som én besked, for i prod koster hver besked en tur over nettet. Blokken låser ingen
# tabeller; kun rækker for ægtefæller, hvis »Nævnes«-årstal ændres.
med_laase() {  # <navn> <filer…>: MED_LAASE = tidtagning, filerne, tid og låse, COMMIT. Filerne må kun rumme SQL
  local navn=$1 f
  shift
  MED_LAASE="SELECT set_config('tiaarddl.start', clock_timestamp()::text, true);"$'\n'
  # Filerne kan sætte grænserne tilbage til sidst, så de gives igen før hver. Grænsen på 10 sekunder gælder hver sætning for sig.
  for f; do MED_LAASE+="SET LOCAL lock_timeout = '300ms'; SET LOCAL statement_timeout = '10s';"$'\n'"$(<$f)"$'\n'; done
  # Tiden fra lige før den første sætning, og låse på eksisterende tabeller ud over almindelig læsning og skrivning.
  MED_LAASE+="SET LOCAL statement_timeout = '10s';
SELECT 'MAAL $navn ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('tiaarddl.start')::timestamptz), 1) || ' ms'
    || coalesce((SELECT string_agg(DISTINCT E'\\nANTAL laas_' || l.mode || '_' || c.relname || ' 1', '') FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm')), '');
COMMIT;
SELECT 'ti-aar sidste linje'"
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL TA_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL TA_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
enhed() { laes verify$1 $T/enhed.sql "OK: $BLOK — " && print "OK verify: enheden $BLOK er grøn"; }
gaest() { laes gaest$1 $T/gaest.sql 'OK gaest: '; }
svartid() {  # farten på basens egne data; uden rækker er tiden målt på ingenting og må ikke tælle som grøn
  laes maal$1 $T/maal.sql 'OK maal: ' || return 1
  grep -qE '^ANTAL svartid_raekker [1-9]' $UD/maal$1-$STEMPEL.txt \
    || { print -u2 "FEJL TA_MAAL_TOM: læserens funktion gav ingen rækker, så svartiden er ikke målt på noget"; return 1; }
}
svartid_tal() { LC_ALL=C awk -v n=$2 '$1=="MAAL" && $2==n {print $3}' $UD/maal$1-$STEMPEL.txt; }
# Linjen med tiden er det sidste før COMMIT. Står den der, kan COMMIT være gennemført, selv om psql melder en fejl.
ved_commit() { grep -qE '^MAAL (blok_til_commit|fortryd) ' $1; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet. Argumenterne køres først; til sidst MED_LAASE, som selv slutter med COMMIT
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t n
  shift
  trap "print -u2 'STOP TA_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  for (( n = 1; ; n++ )); do
    rc=0; t=$EPOCHREALTIME
    "${P[@]}" -c 'BEGIN ISOLATION LEVEL READ COMMITTED' "${GRAENSER[@]}" "$@" -c "$MED_LAASE" > $ud.txt 2> $ud.fejl.txt || rc=$?
    # 55P03: låsen kom ikke i tide; 40P01: databasen afbrød os. Begge dele er rullet helt tilbage, når COMMIT ikke var nået.
    (( (rc == 1 || rc == 3) && n < FORSOEG )) && ! ved_commit $ud.txt && grep -qE 'ERROR: +(55P03|40P01):' $ud.fejl.txt || break
    sleep 1
  done
  print "ANTAL ${navn//-/_}_forsoeg $n"
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop TA_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    if ved_commit $ud.txt; then
      stop TA_UDFALD_UKENDT "$navn fejlede under eller efter COMMIT, så ændringen kan være gennemført. $UKENDT"
    fi
    stop TA_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'ti-aar sidste linje' $ud.txt || stop TA_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: før-kontrollen, og så blokken og verify-enheden i samme transaktion
  med_laase blok_til_commit $T/blok.sql $T/enhed.sql
  transaktion $1 -f $T/foer.sql
  grep -qF "OK: $BLOK — " $UD/$1-$STEMPEL.fejl.txt || stop TA_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
}
rul_tilbage() {  # <navn>: tilbagerulningen, og at blokken er væk, i én transaktion
  print -r -- "SELECT 'OK vaek: blokken er fjernet' WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname IN ('person_nyligt_doed', 'person_grundregel', 'regen_gruppens_familier')
    AND pronamespace IN ('public'::regnamespace, 'private'::regnamespace));" > $T/fortryd-vaek.sql
  med_laase fortryd $T/fortryd-ind.sql $T/fortryd-vaek.sql
  transaktion $1
  grep -qF 'OK vaek: ' $UD/$1-$STEMPEL.txt || stop TA_OK_MANGLER "blokken er der stadig efter $1"
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop TA_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    a=($UD/$PRAEFIKS-*-foer-$BLOK.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK TA_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s $a[1] <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK TA_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken $BLOK er i $MILJOE, og verify-enheden er grøn. Næste:"
    print -r -- "$KALD --efter"
    ;;

  efter)
    enhed '' || stop TA_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    gaest '' || stop TA_EFTER "gæstens syn er ikke som ventet i $MILJOE (udskrift $UD/gaest-$STEMPEL.fejl.txt)"
    svartid '' || stop TA_MAAL "målingen svarede ikke, eller den var tom (udskrift $UD/maal-$STEMPEL.fejl.txt)"
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: de gamle funktioner er tilbage i $MILJOE, og de skjulte personer kan ses igen"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-$BLOK.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop TA_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop TA_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$("${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" \
      -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" 2> $UD/backup-$STEMPEL.fejl.txt) || stop TA_BACKUP "kan ikke tælle ændringssæt; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop TA_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop TA_BACKUP "dumpet kan ikke læses igen; brug det ikke"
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
    [[ -f $DUMP && -r $DUMP ]] || stop TA_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop TA_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop TA_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop TA_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop TA_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=ti_aar_gp_$STEMPEL; (( ! TEST )) || navn=${TESTBASE}_gp_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop TA_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop TA_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop TA_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når
    # den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop TA_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop TA_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop TA_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || stop TA_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    svartid -gp-foer || stop TA_GP "målingen svarede ikke på kopien før blokken, eller den var tom (udskrift $UD/maal-gp-foer-$STEMPEL.fejl.txt)"
    laeg_paa gp-blok
    enhed -gp1 || stop TA_GP "verify-enheden er ikke grøn på kopien"
    gaest -gp || stop TA_GP "gæstens syn er ikke som ventet på kopien (udskrift $UD/gaest-gp-$STEMPEL.fejl.txt)"
    svartid -gp || stop TA_GP "målingen svarede ikke på kopien, eller den var tom (udskrift $UD/maal-gp-$STEMPEL.fejl.txt)"
    langsom=''
    for m in personliste person_facts; do
      t_foer=$(svartid_tal -gp-foer $m); t_efter=$(svartid_tal -gp $m)
      [[ -n $t_foer && -n $t_efter ]] || stop TA_GP "svartiden mangler i målingen"
      print "MAAL ${m}_foer $t_foer ms"
      print "MAAL ${m}_efter $t_efter ms"
      LC_ALL=C awk -v a=$t_foer -v b=$t_efter -v g=$GRAENSE_SVARTID 'BEGIN{exit !(b-a > g)}' && langsom+="$m: $t_foer ms før, $t_efter ms efter  "
    done
    rul_tilbage gp-fortryd
    print "OK tilbagerulning: kopien er som før blokken"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop TA_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    laase=$(cat $gp | awk '$1=="ANTAL" && $2 ~ /^laas_/ && !set[$2]++ {printf "%s  ", $2}')
    laas=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_AABEN '$1=="MAAL" && ($2=="blok_til_commit" || $2=="fortryd") && $3+0 > g {printf "%s %s ms  ", $2, $3}')
    [[ -z $laase ]] || print -u2 "STOP TA_LAASE: uventede låse til COMMIT: $laase"
    [[ -z $laas ]] || print -u2 "STOP TA_LANG: transaktionen var åben i over $GRAENSE_AABEN ms: $laas. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $langsom ]] || print -u2 "STOP TA_SVARTID: over $GRAENSE_SVARTID ms langsommere: $langsom. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $laase$laas$langsom ]] || exit 1
    GP_OK=1
    print "OK generalproeve: alle trin er grønne; blokken er under $GRAENSE_AABEN ms om det hele og låser ingen tabeller"
    ;;
esac
