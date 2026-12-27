#!/usr/bin/env zsh
# Fri tekst på vielser: prod-scriptet for blokken vielse-tekst i db-migrations.sql. Vielsesreglen (§121) skal være i prod
# først. Køres efter projektejerens ja, fra et rent checkout af det godkendte commit. Runbook: docs/runbooks/2026-12-26-vielse-tekst-ddl.md.
# Bygget efter tools/vielse-synlighed-ddl/koer-blok.zsh; forbindelsen efter tools/import-dato-omkring-ddl/koer-blok.zsh.
#
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --backup                       pg_dump -Fc af prod til ~/.private/vielse-tekst/ (0600)
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod (READ ONLY-transaktion)
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --jeg-mener-det --uden-dato-ok  det samme, selv om nogle vielser fremover vises uden dato
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --jeg-mener-det --blaastemplet-ok  det samme, selv om nogle stempler har en anden tekst end de faste (flagene kan bruges sammen)
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod (verify-enhed og gæstekontrol)
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael                       efter hver import: læsende optælling mod prod, samme tal som --foer; exit 1 ved et tab
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/vielse-tekst-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod (reglen fra før)
#
# Læsning af assertion og fact_stedform er spærret, mens blokken kører. En gæst, der læser imens, kan låse sig fast med udrulningen. Databasen
# afbryder da den, der har ventet i 1 sekund. Scriptet venter højst 300 ms på hver af de to låse, giver altså op først, og prøver igen, højst 10 gange (tilbagerulningen 100).
#
# --jeg-mener-det kræver først en frisk sikkerhedskopi (kraev-frisk, docs/runbooks/sikkerhedskopi.md) og kører derefter i ÉN transaktion:
#   uden låse på tabellerne: foer.sql, blokkens funktion og verify-enhedens kontrol af funktionen
#   med låsene, som én besked til serveren: politikkerne, verify-enhedens kontrol af deres tekst, ét opslag som gæst (kort.sql) og COMMIT
# Tager de tilsammen over ca. 2 sekunder, rulles alt tilbage. Stopper noget, er intet ændret. Hele verify-enheden og gaest.sql køres af --efter, som skal køres
# med det samme; er den rød, er svaret fortryd-ddl. fortryd-ddl kræver også en frisk kopi og kører tilbagerulningen på samme måde.
# Ville en vielse miste sin dato, stopper udrulningen (VT_FOER_UDEN_DATO), medmindre --uden-dato-ok er givet; tallet står i --foer og generalprøven (ANTAL vielser_uden_dato). Det samme gælder et stempel (blaastemplet_af) med en
# anden tekst end de faste: VT_FOER_BLAASTEMPLET, --blaastemplet-ok og ANTAL andre_stempler.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét par hver), og de seks SHA-256 nedenfor
# skal passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/vielse-tekst/
# (0600), fordi en fejltekst fra databasen kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id, og certifikatet kontrolleres (verify-full). Test: VT_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under VT_DDL_PRIVAT_ROD og kalder
# VT_DDL_KRAEV i stedet for kraev-frisk (den rigtige nås aldrig i testtilstand).
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=532efc2ec617a085797d3973467c9253dfe5967b69275f3ae6536d18ae385671
SHA_FOER=4e4beb40d4ffd39884bb9d1dfc12841cae9aa560d036385a58a19e5b6dd8ffc4
SHA_FORTRYD=1114f550cb3c52a462af3499c17149aa018554a148c285b4f834197d871f7c94
SHA_GAEST=8605c20795ab711dd5d70090bba591176e6f445ebce9e5533403525d4409585d
SHA_KORT=a99ca58af08ce133349528f272ce9a5ffc9284c278bbf376acb2660389b59910
SHA_ENHED=ee8d50cf02f3af308eb6c24ba9fcfbec3d96210eb7c4a5f3ee1e4610d0740b80
GRAENSE_LAAS=1000    # ms, fra blokkens start til lige før COMMIT i generalprøven: så længe kan læsere vente, og gæsten har 3 s
VENTEDE_LAASE='laas_AccessExclusiveLock_assertion laas_AccessExclusiveLock_fact_stedform'
FORSOEG=10           # så mange gange prøves en transaktion, der ikke fik sine låse; tilbagerulningen prøver i op til et par minutter
FRI_MB=2048          # mindste fri plads til generalprøven

KALD="zsh tools/vielse-tekst-ddl/koer-blok.zsh"
GPDB=''; GP_OK=0; HALV=''; RYDDET=0
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--backup | --generalproeve <dumpfil> | --foer | --jeg-mener-det [--uden-dato-ok] [--blaastemplet-ok] | --efter | --optael | fortryd-ddl [--jeg-mener-det]]"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
TILSTAND=''; DUMP=''; UDEN_DATO=stop; BLAASTEMPLET=stop
if (( $# == 0 )); then TILSTAND=toerloeb
elif (( $# == 1 )); then
  case $1 in
    --backup) TILSTAND=backup ;; --foer) TILSTAND=foer ;; --jeg-mener-det) TILSTAND=deploy ;; --efter) TILSTAND=efter ;; --optael) TILSTAND=optael ;;
    fortryd-ddl) TILSTAND=fortryd-toerloeb ;;
    *) brug ;;
  esac
elif (( $# == 2 )); then
  if [[ $1 == fortryd-ddl && $2 == --jeg-mener-det ]]; then TILSTAND=fortryd
  elif [[ $1 == --jeg-mener-det && $2 == --uden-dato-ok ]]; then TILSTAND=deploy; UDEN_DATO=ok
  elif [[ $1 == --jeg-mener-det && $2 == --blaastemplet-ok ]]; then TILSTAND=deploy; BLAASTEMPLET=ok
  elif [[ $1 == --generalproeve && -n $2 && $2 != -* ]]; then TILSTAND=generalproeve; DUMP=$2; UDEN_DATO=ok; BLAASTEMPLET=ok
  else brug; fi
elif (( $# == 3 )) && [[ "$*" == ('--jeg-mener-det --uden-dato-ok --blaastemplet-ok'|'--jeg-mener-det --blaastemplet-ok --uden-dato-ok') ]]; then
  TILSTAND=deploy; UDEN_DATO=ok; BLAASTEMPLET=ok
else brug; fi

# Testflaget skal være præcis 1 eller helt usat; alt andet er en fejl, aldrig et fald til prod.
TEST=0
if [[ -n ${VT_DDL_TEST+x} ]]; then
  [[ $VT_DDL_TEST == 1 ]] || { print -u2 "STOP VT_TESTFLAG: VT_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${VT_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP VT_TESTFLAG: testtilstand kræver VT_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${VT_DDL_KRAEV:-} ]] || { print -u2 "STOP VT_TESTFLAG: testtilstand kræver VT_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$VT_DDL_PRIVAT_ROD/vielse-tekst
else
  [[ -z ${VT_DDL_KRAEV+x} ]] || { print -u2 "STOP VT_TESTFLAG: VT_DDL_KRAEV er sat uden VT_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${VT_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP VT_TESTFLAG: VT_DDL_PRIVAT_ROD er sat uden VT_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/vielse-tekst
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/vielse-tekst-ddl/koer-blok.zsh ]] \
  || stop VT_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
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
    || stop VT_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN vielse-tekst' '-- END vielse-tekst' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY vielse-tekst' '-- END-VERIFY vielse-tekst' $T/enhed.sql
cp $REPO/tools/vielse-tekst-ddl/foer.sql $T/foer.sql
cp $REPO/docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql $T/fortryd.sql
cp $REPO/tools/vielse-tekst-ddl/gaest.sql $T/gaest.sql
cp $REPO/tools/vielse-tekst-ddl/kort.sql $T/kort.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD gaest:$SHA_GAEST kort:$SHA_KORT enhed:$SHA_ENHED; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop VT_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
# Blokken deles ved politikkerne: det før dem låser ingen tabeller. Af enheden bruges to af de tre led under udrulningen.
awk '$0=="DO $vielse_tekst_politikker$"{exit} {print}' $T/blok.sql > $T/blok-funktion.sql
awk '$0=="DO $vielse_tekst_politikker$"{p=1} p{print}' $T/blok.sql > $T/blok-politikker.sql
[[ -s $T/blok-politikker.sql ]] || stop VT_UDTRAEK "politikkerne findes ikke i blokken; intet kørt"
for led in funktion politikker; do
  udtraek $T/enhed.sql "DO \$verify_vielse_tekst_$led\$" "\$verify_vielse_tekst_$led\$;" $T/enhed-$led.sql
done
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, gaest ${SHA_GAEST[1,12]}, kort ${SHA_KORT[1,12]}, enhed ${SHA_ENHED[1,12]}; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion foer.sql, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og en kort kontrol. Kør --efter med det samme bagefter"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det sætter reglen fra før"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $VT_DDL_KRAEV kraev-frisk || stop VT_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop VT_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop VT_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop VT_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop VT_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  TESTBASE=${PGDATABASE:-vt}
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop VT_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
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
  [[ -r $PGSSLROOTCERT ]] || stop VT_FORBINDELSE "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler"
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop VT_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop VT_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=vielse-tekst-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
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
  grep -oE '(VT_(FOER|GAEST|KORT)_[A-Z0-9_]+|VERIFY_FAILED: vielse-tekst)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop VT_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
# Ældre psql viser kun det sidste svar på en besked med flere sætninger; så ville tiden og låsene mangle.
KLIENT=$(psql --version | awk '{split($3, v, "."); print v[1]}')
(( KLIENT >= 15 )) || stop VT_FORBINDELSE "psql er version $KLIENT; der kræves mindst 15"
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop VT_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '300ms'" -c "SET LOCAL statement_timeout = '30s'")
# Med låsene: alt fra den første lås til og med COMMIT sendes som én besked, for i prod koster hver besked en tur over nettet, mens læserne venter.
# En gæst har 3 sekunder i alt. Grænserne giver derfor højst 1 + 3 x 0,4 = 2,2 sekunder; ellers rulles alt tilbage.
med_laase() {  # <navn> <fil, der låser> [flere filer]: MED_LAASE = tidtagning, filerne, tid og låse, COMMIT. Filerne må kun rumme SQL
  local navn=$1 f graense=1s
  shift
  MED_LAASE="SELECT set_config('vtddl.start', clock_timestamp()::text, true);"$'\n'
  # Filerne kan sætte grænserne tilbage til sidst, så de gives igen før hver.
  for f; do
    MED_LAASE+="SET LOCAL lock_timeout = '300ms'; SET LOCAL statement_timeout = '$graense';"$'\n'"$(<$f)"$'\n'
    graense=400ms
  done
  # Tiden fra lige før den første lås, og låse på eksisterende tabeller ud over almindelig læsning og skrivning.
  MED_LAASE+="SET LOCAL statement_timeout = '400ms';
SELECT 'MAAL $navn ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('vtddl.start')::timestamptz), 1) || ' ms'
    || coalesce((SELECT string_agg(DISTINCT E'\\nANTAL laas_' || l.mode || '_' || c.relname || ' 1', '') FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm')), '');
COMMIT;
SELECT 'vt sidste linje'"
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL VT_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL VT_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
enhed() { laes verify$1 $T/enhed.sql 'OK: vielse-tekst — ' && print "OK verify: enheden vielse-tekst er grøn"; }
# Linjen med tiden er det sidste før COMMIT. Står den der, kan COMMIT være gennemført, selv om psql melder en fejl.
ved_commit() { grep -qE '^MAAL (blok_til_commit|fortryd) ' $1; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet. Argumenterne køres uden låse; til sidst MED_LAASE, som selv slutter med COMMIT
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t n
  shift
  trap "print -u2 'STOP VT_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  # Ét øjebliksbillede: gemmer redaktionen imens, må gæstekontrollen ikke se halvdelen af det.
  for (( n = 1; ; n++ )); do
    rc=0; t=$EPOCHREALTIME
    "${P[@]}" -c 'BEGIN ISOLATION LEVEL REPEATABLE READ' "${GRAENSER[@]}" "$@" -c "$MED_LAASE" > $ud.txt 2> $ud.fejl.txt || rc=$?
    # 55P03: låsen kom ikke i tide; 40P01: databasen afbrød os. Begge dele er rullet helt tilbage, når COMMIT ikke var nået.
    (( (rc == 1 || rc == 3) && n < FORSOEG )) && ! ved_commit $ud.txt && grep -qE 'ERROR: +(55P03|40P01):' $ud.fejl.txt || break
    sleep 1
  done
  print "ANTAL ${navn//-/_}_forsoeg $n"
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if grep -qF 'VT_FOER_UDEN_DATO:' $ud.fejl.txt; then
      grep -E '^ANTAL (paastande_skjules|vielser_uden_dato) [0-9]+$' $ud.txt || true
      stop VT_UDEN_DATO "så mange vielser ville miste deres dato; intet er ændret. Se datoerne efter i Redaktionen, eller tilføj --uden-dato-ok"
    fi
    if grep -qF 'VT_FOER_BLAASTEMPLET:' $ud.fejl.txt; then
      grep -E '^ANTAL andre_stempler [0-9]+$' $ud.txt || true
      stop VT_BLAASTEMPLET "så mange vielser og skilsmisser har en anden tekst i blaastemplet_af end de faste; intet er ændret. Se dem efter i databasen, eller tilføj --blaastemplet-ok"
    fi
    if tabt $rc $ud.fejl.txt; then
      stop VT_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    if ved_commit $ud.txt; then
      stop VT_UDFALD_UKENDT "$navn fejlede under eller efter COMMIT, så ændringen kan være gennemført. $UKENDT"
    fi
    stop VT_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'vt sidste linje' $ud.txt || stop VT_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: foer.sql og funktionen uden låse, så politikkerne og den korte kontrol med låsene, i én transaktion
  med_laase blok_til_commit $T/blok-politikker.sql $T/enhed-politikker.sql $T/kort.sql
  transaktion $1 -c "SELECT set_config('vtddl.uden_dato', '$UDEN_DATO', true), set_config('vtddl.blaastemplet', '$BLAASTEMPLET', true)" -f $T/foer.sql \
    -f $T/blok-funktion.sql "${GRAENSER[@]}" -f $T/enhed-funktion.sql
}
rul_tilbage() {  # <navn>: tilbagerulningen, og at funktionen er væk, i én transaktion. Må gerne køre, mens en import er åben
  local FORSOEG=100
  # Som én sætning, så grænsen gælder dem alle tilsammen.
  print -r -- "DO \$vt_fortryd\$ BEGIN
$(<$T/fortryd.sql)
END \$vt_fortryd\$;" > $T/fortryd-samlet.sql
  print -r -- "SELECT 'OK vaek: funktionen findes ikke længere' WHERE to_regprocedure('private.er_kun_dato(text)') IS NULL;" > $T/fortryd-vaek.sql
  med_laase fortryd $T/fortryd-samlet.sql $T/fortryd-vaek.sql
  transaktion $1
  grep -qF 'OK vaek: ' $UD/$1-$STEMPEL.txt || stop VT_OK_MANGLER "funktionen findes stadig efter $1"
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop VT_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    grep -qx 'ANTAL vielser_uden_dato 0' $UD/foer-$STEMPEL.txt || print "BEMÆRK VT_UDEN_DATO: udrulningen stopper, medmindre --uden-dato-ok er givet; se datoerne efter i Redaktionen først"
    grep -qx 'ANTAL andre_stempler 0' $UD/foer-$STEMPEL.txt || print "BEMÆRK VT_BLAASTEMPLET: udrulningen stopper, medmindre --blaastemplet-ok er givet; se teksterne i blaastemplet_af efter først"
    a=($UD/$PRAEFIKS-*-foer-vielse-tekst.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK VT_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s $a[1] <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK VT_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken vielse-tekst er i $MILJOE, og den korte kontrol er grøn. Kør den fulde kontrol NU:"
    print -r -- "$KALD --efter"
    ;;

  efter)
    RUL="Rul tilbage nu: $KALD fortryd-ddl --jeg-mener-det"
    enhed '' || stop VT_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt). $RUL"
    laes gaest $T/gaest.sql 'OK gaest: ' || stop VT_EFTER "gæstekontrollen er ikke grøn i $MILJOE (udskrift $UD/gaest-$STEMPEL.fejl.txt). $RUL"
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  optael)
    # Optællingen er foer.sql's egen, så tallene betyder det samme; foer.sql selv stopper, når blokken findes.
    udtraek $T/foer.sql 'DO $vt_foer_antal$' "SELECT 'ANTAL andre_stempler ' || current_setting('vtddl.antal_andre_stempler');" $T/optael.sql
    print -r -- "SELECT 'OK optael: talt';" >> $T/optael.sql
    laes optael $T/optael.sql 'OK optael: ' || stop VT_OPTAEL "optællingen kunne ikke gennemføres; intet er ændret (udskrift $UD/optael-$STEMPEL.fejl.txt)"
    tab=0
    grep -qx 'ANTAL vielser_uden_dato 0' $UD/optael-$STEMPEL.txt || { tab=1; print -u2 "FEJL VT_UDEN_DATO: så mange vielser og skilsmisser har en dato, gæster ikke ser; se datoerne efter i Redaktionen"; }
    grep -qx 'ANTAL andre_stempler 0' $UD/optael-$STEMPEL.txt || { tab=1; print -u2 "FEJL VT_BLAASTEMPLET: så mange stempler har en anden tekst end de faste; se teksterne i blaastemplet_af efter"; }
    (( ! tab )) || stop VT_OPTAEL_TAB "tallene skal være 0; intet er ændret (runbookens afsnit »Efter hver import«)"
    print "OK optael: ingen vielse eller skilsmisse mangler sin dato, og alle stempler er faste, i $MILJOE"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: reglen fra før gælder i $MILJOE"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-vielse-tekst.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop VT_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop VT_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$("${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" \
      -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" 2> $UD/backup-$STEMPEL.fejl.txt) || stop VT_BACKUP "kan ikke tælle ændringssæt; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop VT_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop VT_BACKUP "dumpet kan ikke læses igen; brug det ikke"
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
    [[ -f $DUMP && -r $DUMP ]] || stop VT_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop VT_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop VT_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop VT_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop VT_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=vt_gp_$STEMPEL; (( ! TEST )) || navn=${TESTBASE}_gp_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop VT_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop VT_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop VT_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når
    # den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop VT_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop VT_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop VT_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || stop VT_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    laeg_paa gp-blok
    enhed -gp1 || stop VT_GP "verify-enheden er ikke grøn på kopien"
    laes gp-gaest $T/gaest.sql 'OK gaest: ' || stop VT_GP "den fulde gæstekontrol er ikke grøn på kopien (udskrift $UD/gp-gaest-$STEMPEL.fejl.txt)"
    rul_tilbage gp-fortryd
    print "OK tilbagerulning: kopien har reglen fra før igen"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop VT_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    laes gp-gaest-igen $T/gaest.sql 'OK gaest: ' || stop VT_GP "den fulde gæstekontrol er ikke grøn efter blok, tilbagerulning og blok (udskrift $UD/gp-gaest-igen-$STEMPEL.fejl.txt)"
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    # Ventet: blokken og tilbagerulningen låser assertion og fact_stedform helt.
    laase=$(cat $gp | awk -v v="$VENTEDE_LAASE" 'BEGIN{split(v,x," "); for(i in x) ok[x[i]]=1} $1=="ANTAL" && $2 ~ /^laas_/ && !($2 in ok) && !set[$2]++ {printf "%s  ", $2}')
    laas=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_LAAS '$1=="MAAL" && ($2=="blok_til_commit" || $2=="fortryd") && $3+0 > g {printf "%s %s ms  ", $2, $3}')
    [[ -z $laase ]] || print -u2 "STOP VT_LAASE: uventede låse til COMMIT: $laase"
    [[ -z $laas ]] || print -u2 "STOP VT_LAAS_LANG: læsning af assertion og fact_stedform ville være spærret i over $GRAENSE_LAAS ms: $laas. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $laase$laas ]] || exit 1
    GP_OK=1
    print "OK generalproeve: alle trin er grønne; blokken holder låsene under $GRAENSE_LAAS ms og tager kun de ventede låse på assertion og fact_stedform"
    ;;
esac
