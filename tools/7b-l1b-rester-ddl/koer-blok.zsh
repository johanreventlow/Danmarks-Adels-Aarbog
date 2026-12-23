#!/usr/bin/env zsh
# 7b L1b-rester: prod-scriptet for den navngivne blok import-l1b-rester (PR #787). Køres KUN af projektejeren i eget shell, fra et rent
# checkout af det godkendte commit. Runbook: docs/runbooks/2026-12-20-7b-l1b-import-ddl.md afsnit 8.
# Bygget efter tools/7b-l1b-rester-ddl/koer-blok.zsh. Samme script i generalprøven og i prod.
#
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh                                          TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh <maal> --backup                          pg_dump -Fc til ~/.private/7b-l1b-rester/ (0600)
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh lokal:ny --generalproeve <dumpfil>       hele forløbet på en ny LOKAL kopi; rører ikke prod
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh <maal> --foer                            læsende før-kontrol (READ ONLY-transaktion)
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh <maal> --jeg-mener-det                   blokken
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh <maal> --efter                           efterkontrol (verify-enheden; rulles tilbage)
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh <maal> analyze --jeg-mener-det           ANALYZE af public og private (før import_daekning)
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh fortryd-ddl                              TØRLØB for tilbagerulningen
#   zsh tools/7b-l1b-rester-ddl/koer-blok.zsh <maal> fortryd-ddl --jeg-mener-det       tilbagerulning (basens kroppe)
#
# <maal> SKAL skrives og har ingen standardværdi: »prod« eller »lokal:<database>«. »prod« bruger kun SUPABASE_HOST/PORT/USER/PASSWORD/DB/
# SSLMODE fra ~/.Renviron (udskrives aldrig), kræver TLS, en Supabase-vært og prods projekt-id, og glemmer alle PG*-variabler i vinduet.
# »lokal:« bruger kun en lokal unix-socket og stopper, hvis en PG*-variabel peger et andet sted hen.
#
# --jeg-mener-det kører før-kontrollen, blokken og verify-enheden i ÉN transaktion (psql -X -1). Stopper en af dem, er intet ændret.
# fortryd-ddl kører tilbagerulningen og før-kontrollen på samme måde. Tidsgrænserne sættes med SET LOCAL i transaktionen.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét BEGIN/END-par), og de fire SHA-256
# nedenfor skal passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/7b-l1b-rester/
# (0600), fordi en fejltekst fra databasen kan bære data om nulevende.
#
# Test: L1BR_DDL_PRIVAT_ROD=<mappe> lægger filerne dér i stedet for i ~/.private og er kun tilladt med »lokal:«.
# L1BR_DDL_KOPI=<præfiks> navngiver da generalprøvens kopi.
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=dca10dcb529e273078b7d5ac83f0de1c3c0aa086abff7662ec58c8f9d5ee72ea
SHA_FOER=efdf2408f6f128ff21d49a01239e8121e1cc953a71562ed9887b4155166c7ebd
SHA_FORTRYD=39e55aa59b707e28bee271ea39a2ab8979c824f4a223af4f8735263044e49daa
SHA_ENHED=979bef28c4f41a18f81b77040e2640201d9d497e312e77f95b0e0fcf8bf268c6
GRAENSE_BLOK=10000   # ms, selve blokken i generalprøven: over det stopper den. Den låser change_event mod gem, mens indekset bygges
FRI_MB=2048          # mindste fri plads til generalprøven

KALD="zsh tools/7b-l1b-rester-ddl/koer-blok.zsh"
GPDB=''; GP_OK=0; HALV=''; RYDDET=0
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [fortryd-ddl]  |  $KALD <prod | lokal:database> <--backup | --foer | --jeg-mener-det | --efter | analyze --jeg-mener-det | fortryd-ddl --jeg-mener-det>  |  $KALD lokal:ny --generalproeve <dumpfil>"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
TILSTAND=''; DUMP=''; MAAL=''; LOKALDB=''
if (( $# == 0 )); then TILSTAND=toerloeb
elif (( $# == 1 )); then [[ $1 == fortryd-ddl ]] || brug; TILSTAND=fortryd-toerloeb
else
  case $1 in
    prod) MAAL=prod ;;
    lokal:*) MAAL=lokal; LOKALDB=${1#lokal:}; [[ $LOKALDB =~ '^[a-z][a-z0-9_]*$' && $LOKALDB != (postgres|template0|template1) ]] || brug ;;
    *) brug ;;
  esac
  shift
  case "$*" in
    --backup) TILSTAND=backup ;; --foer) TILSTAND=foer ;; --jeg-mener-det) TILSTAND=deploy ;; --efter) TILSTAND=efter ;;
    'analyze --jeg-mener-det') TILSTAND=analyze ;; 'fortryd-ddl --jeg-mener-det') TILSTAND=fortryd ;;
    *) (( $# == 2 )) && [[ $1 == --generalproeve && -n $2 && $2 != -* && $MAAL == lokal && $LOKALDB == ny ]] || brug; TILSTAND=generalproeve; DUMP=$2 ;;
  esac
  [[ $LOKALDB != ny || $TILSTAND == generalproeve ]] || brug
fi

UD=$HOME/.private/7b-l1b-rester
if [[ -n ${L1BR_DDL_PRIVAT_ROD+x} ]]; then
  [[ -n $L1BR_DDL_PRIVAT_ROD && $MAAL != prod ]] || { print -u2 "STOP L1BR_TESTFLAG: L1BR_DDL_PRIVAT_ROD er sat (kun tilladt med lokal:); intet kørt"; exit 2; }
  UD=$L1BR_DDL_PRIVAT_ROD/7b-l1b-rester
fi
[[ -z ${L1BR_DDL_KOPI+x} || ( -n ${L1BR_DDL_PRIVAT_ROD:-} && $L1BR_DDL_KOPI =~ '^[a-z][a-z0-9_]{0,30}$' ) ]] \
  || { print -u2 "STOP L1BR_TESTFLAG: L1BR_DDL_KOPI kræver L1BR_DDL_PRIVAT_ROD og et enkelt navn; intet kørt"; exit 2; }

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/7b-l1b-rester-ddl/koer-blok.zsh ]] \
  || stop L1BR_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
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
    || stop L1BR_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN import-l1b-rester' '-- END import-l1b-rester' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY import-l1b-rester' '-- END-VERIFY import-l1b-rester' $T/enhed.sql
cp $REPO/docs/runbooks/2026-12-21-7b-l1b-rester-foer.sql $T/foer.sql
cp $REPO/docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql $T/fortryd.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD enhed:$SHA_ENHED; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop L1BR_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, enhed ${SHA_ENHED[1,12]}; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kører i ÉN transaktion foer.sql, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og verify-enheden"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det bringer basens funktioner tilbage og fjerner indeksene"
  exit 0
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
if [[ $MAAL == lokal ]]; then
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* && "${(P)v}" != *supabase* ]] || stop L1BR_IKKE_LOKAL "$v peger på Supabase; målet er lokalt"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop L1BR_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop L1BR_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else export PGDATABASE=$LOKALDB; fi
else
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop L1BR_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGHOST" == *.supabase.com || "$PGHOST" == *.supabase.co ]] || stop L1BR_FORBINDELSE "værten er ikke en Supabase-vært"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop L1BR_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
  [[ "$PGSSLMODE" == (require|verify-ca|verify-full) ]] || stop L1BR_FORBINDELSE "forbindelsen kræver ikke TLS"
  [[ "${PGPORT:-5432}" == 5432 ]] || stop L1BR_FORBINDELSE "brug Supabases session pooler (port 5432)"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=l1b-rester-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"
chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose)
MILJOE=prod; PRAEFIKS=daa-prod; MAAL_ARG=prod
[[ $MAAL == prod ]] || { MILJOE="lokal $LOKALDB"; MAAL_ARG=lokal:$LOKALDB; PRAEFIKS=daa-lokal-$LOKALDB; }
[[ $TILSTAND != generalproeve ]] || MILJOE='lokal kopi'
if [[ $TILSTAND == generalproeve ]]; then UKENDT='Det gælder kun kopien'; SE_EFTER='Det gælder kun kopien'
else
  UKENDT='UDFALD UKENDT — kør --foer, før noget køres igen (runbookens afsnit »Hvis noget går galt«)'
  SE_EFTER='Blokken ER lagt på; kør den ikke igen, kør --efter'
fi

# Kun kendte linjeformer når terminalen: tal, OK-linjer, egne koder og SQLSTATE.
tal() { grep -E '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9]+([.][0-9]+)?( ms)?|OK .*)$' "$1" || true; }
koder() {
  grep -oE '(L1B_RESTER_(FOER|FORTRYD)_[A-Z0-9_]+|VERIFY_FAILED: import-l1b-rester)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop L1BR_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
if [[ $MAAL == prod ]]; then [[ -n "${srv%%|*}" ]] || stop L1BR_FORBINDELSE "serveren svarer på en lokal socket, ikke over TCP"
else [[ -z "${srv%%|*}" ]] || stop L1BR_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
LAAS_FORTRYD='^ANTAL laas_AccessExclusiveLock_(change_event|creation_import|creation_import_fortrydelse|creation_import_udskudt) |^ANTAL laas_ShareLock_(source_persona_identity_candidate_run|creation_import_disposition) '
GRAENSER=(-c "SET LOCAL lock_timeout = '2s'" -c "SET LOCAL statement_timeout = '30s'")
START_TID=(-c "SELECT set_config('l1br.start', clock_timestamp()::text, true)")
slut_tid() {  # <navn>: tiden siden START_TID og de låse ud over læsning, der holdes til COMMIT
  SLUT_TID=(-c "SELECT 'MAAL $1 ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('l1br.start')::timestamptz), 1) || ' ms'"
    -c "SELECT 'ANTAL laas_' || l.mode || '_' || c.relname || ' 1' FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY 1")
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL L1BR_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL L1BR_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
enhed() {  # verify-enheden laver en midlertidig tabel, så den kan ikke køre READ ONLY; transaktionen rulles altid tilbage
  local ud=$UD/verify$1-$STEMPEL
  if ! "${P[@]}" -c 'BEGIN' "${GRAENSER[@]}" -f $T/enhed.sql -c 'ROLLBACK' > $ud.txt 2> $ud.fejl.txt; then koder $ud.fejl.txt; return 1; fi
  grep -qF 'OK: import-l1b-rester — ' $ud.fejl.txt || { print -u2 "FEJL L1BR_OK_MANGLER: verify$1 nåede ikke sin OK-linje"; return 1; }
  print "OK verify: enheden import-l1b-rester er grøn"
}
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t=$EPOCHREALTIME
  shift
  trap "print -u2 'STOP L1BR_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  "${P[@]}" -1 "${GRAENSER[@]}" "$@" -c "SELECT 'l1br sidste linje'" > $ud.txt 2> $ud.fejl.txt || rc=$?
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop L1BR_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    stop L1BR_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'l1br sidste linje' $ud.txt || stop L1BR_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: foer.sql, blokken og verify-enheden i én transaktion
  slut_tid blok
  transaktion $1 -f $T/foer.sql "${START_TID[@]}" -f $T/blok.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/enhed.sql
  grep -qF 'OK: import-l1b-rester — ' $UD/$1-$STEMPEL.fejl.txt || stop L1BR_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
}
rul_tilbage() {  # <navn>: tilbagerulningen og foer.sql i én transaktion
  slut_tid fortryd
  transaktion $1 "${START_TID[@]}" -f $T/fortryd.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/foer.sql
  grep -qx 'L1B_RESTER_FOER_OK' $UD/$1-$STEMPEL.txt || stop L1BR_OK_MANGLER "foer.sql nåede ikke sin OK-linje efter $1"
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql L1B_RESTER_FOER_OK || stop L1BR_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    print 'OK foer: alle 21 funktioner har basens krop, intet af blokken findes, og der er 0 gatekørsler'
    a=($UD/$PRAEFIKS-*-foer-import-l1b-rester.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK L1BR_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på (kræves ikke for en lokal base)"
    elif cmp -s $a[1] <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK L1BR_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken import-l1b-rester er i $MILJOE, og verify-enheden er grøn. Næste:"
    print -r -- "$KALD $MAAL_ARG --efter"
    ;;

  efter)
    enhed '' || stop L1BR_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: basens funktioner er tilbage i $MILJOE, og før-kontrollen er grøn igen"
    ;;

  analyze)
    # Uden friske tal om tabellerne kan import_daekning stå i mange minutter. Én tabel ad gangen, så ingen lås holdes længe; rører ingen data.
    "${P[@]}" -c "SET lock_timeout = '5s'" -c "SET statement_timeout = '10min'" -f <(print -r -- "SELECT format('ANALYZE %I.%I', n.nspname, c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname IN ('public', 'private') AND c.relkind IN ('r', 'p') ORDER BY 1 \\gexec
SELECT 'ANTAL analyserede_tabeller ' || count(*) FROM pg_class WHERE relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND relkind IN ('r', 'p');") \
      > $UD/analyze-$STEMPEL.txt 2> $UD/analyze-$STEMPEL.fejl.txt || { koder $UD/analyze-$STEMPEL.fejl.txt; stop L1BR_ANALYZE "ANALYZE blev ikke færdig i $MILJOE; ingen data er ændret, kør den igen"; }
    tal $UD/analyze-$STEMPEL.txt
    print "OK analyze: $MILJOE"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-import-l1b-rester.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop L1BR_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    antal=$("${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" \
      -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" 2> $UD/backup-$STEMPEL.fejl.txt) || stop L1BR_BACKUP "kan ikke tælle ændringssæt; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop L1BR_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop L1BR_BACKUP "dumpet kan ikke læses igen; brug det ikke"
    HALV=''
    chmod 600 "$f"
    print -r -- "$antal" > $f.antal
    print "OK backup: $f"
    print "ANTAL backup_byte $(wc -c < "$f" | tr -d ' ')"
    print "OK backup_sha256: $(sha "$f")"
    print "Næste:"
    print -r -- "$KALD lokal:ny --generalproeve ${(q)f}"
    ;;

  generalproeve)
    [[ -f $DUMP && -r $DUMP ]] || stop L1BR_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop L1BR_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop L1BR_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop L1BR_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop L1BR_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=${L1BR_DDL_KOPI:-l1br_gp}_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop L1BR_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop L1BR_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop L1BR_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når
    # den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop L1BR_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop L1BR_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql L1B_RESTER_FOER_OK || stop L1BR_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    laeg_paa gp-blok
    enhed -gp1 || stop L1BR_GP "verify-enheden er ikke grøn på kopien"
    rul_tilbage gp-fortryd
    print "OK tilbagerulning: kopien har basens funktioner igen"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop L1BR_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    laase=$(cat $gp | grep '^ANTAL laas_' | grep -vE '^ANTAL laas_ShareLock_(change_event|creation_import|creation_import_fortrydelse|creation_import_udskudt) ' | grep -vE "$LAAS_FORTRYD" | sort -u | awk '{printf "%s  ", $2}' || true)
    blok=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_BLOK '$1=="MAAL" && $2=="blok" && $3+0 > g {printf "%s ms  ", $3}')
    [[ -z $laase ]] || print -u2 "STOP L1BR_LAASE: uventede tabeller er låst til COMMIT: $laase"
    [[ -z $blok ]] || print -u2 "STOP L1BR_BLOK_LANGSOM: blokken tog over $GRAENSE_BLOK ms på kopien: $blok"
    [[ -z $laase$blok ]] || exit 1
    GP_OK=1
    print "OK generalproeve: alle trin er grønne; blokken er under $GRAENSE_BLOK ms og låser kun de fire tabeller, der får et indeks"
    ;;
esac
