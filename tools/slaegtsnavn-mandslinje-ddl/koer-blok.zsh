#!/usr/bin/env zsh
# Prod-scriptet for blokken slaegtsnavn-mandslinje i db-migrations.sql. Køres efter projektejerens ja, fra et rent checkout af det godkendte commit.
# Runbook: docs/runbooks/2026-12-31-slaegtsnavn-mandslinje-ddl.md. Bygget efter tools/navneformer-ddl/koer-blok.zsh; blokken ændrer ingen viste navne.
#
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --backup                       pg_dump -Fc af prod til ~/.private/slaegtsnavn-mandslinje/ (0600)
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod (READ ONLY-transaktion)
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod; kræver en frisk sikkerhedskopi (kraev-frisk)
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod (verify-enheden)
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod
#
# --jeg-mener-det kører foer.sql, blokken og verify-enheden i ÉN transaktion (psql -X -1). Stopper en af dem, er intet ændret. fortryd-ddl kører
# tilbagerulningen på samme måde.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét par hver), og de fem SHA-256 nedenfor
# skal passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet skrives til filer i ~/.private/slaegtsnavn-mandslinje/
# (0600), fordi det kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB/SSLMODE i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id. Test: NM_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under NM_DDL_PRIVAT_ROD og kalder
# NM_DDL_KRAEV i stedet for kopiværktøjet.
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=c0136b37ee84a6b37381b59dbc98d517bcb80f7fb8a47309bc99a54f16bdd4ef
SHA_FOER=2810343e26d1056e4dcc23d4511898856b9f7a356de455823fc248c04fdf0258
SHA_FORTRYD=d7ecc9d641aaa9019281916982f01d2293d8b5bab7974b2ceb73bd76d9138263
SHA_SOEGEORD=163d30de3e5ab89469945b5878e3f0307478933e84f4318b0d52bbd2ef17b160
SHA_ENHED=d4bf3fcfe8730b007b63adcebad3c53e352828809573ac4a318556b40bd67bee
GRAENSE_NAVN=4000    # ms, et nyt navn til op til 300 efterkommere i generalprøven; redaktøren har højst 8 sekunder
GRAENSE_BLOK=2000    # ms, blokken i generalprøven: over det stopper den; så længe venter en gemning i Redaktionen
FRI_MB=2048          # mindste fri plads til generalprøven

KALD="zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh"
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
if [[ -n ${NM_DDL_TEST+x} ]]; then
  [[ $NM_DDL_TEST == 1 ]] || { print -u2 "STOP NM_TESTFLAG: NM_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${NM_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP NM_TESTFLAG: testtilstand kræver NM_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${NM_DDL_KRAEV:-} ]] || { print -u2 "STOP NM_TESTFLAG: testtilstand kræver NM_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$NM_DDL_PRIVAT_ROD/slaegtsnavn-mandslinje
else
  [[ -z ${NM_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP NM_TESTFLAG: NM_DDL_PRIVAT_ROD er sat uden NM_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${NM_DDL_KRAEV+x} ]] || { print -u2 "STOP NM_TESTFLAG: NM_DDL_KRAEV er sat uden NM_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/slaegtsnavn-mandslinje
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh ]] \
  || stop NM_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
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
    || stop NM_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN slaegtsnavn-mandslinje' '-- END slaegtsnavn-mandslinje' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY slaegtsnavn-mandslinje' '-- END-VERIFY slaegtsnavn-mandslinje' $T/enhed.sql
cp $REPO/tools/slaegtsnavn-mandslinje-ddl/foer.sql $T/foer.sql
cp $REPO/tools/slaegtsnavn-mandslinje-ddl/fortryd.sql $T/fortryd.sql
cp $REPO/tools/navneformer-ddl/soegeord.sql $T/soegeord.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD soegeord:$SHA_SOEGEORD enhed:$SHA_ENHED; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop NM_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, soegeord ${SHA_SOEGEORD[1,12]}, enhed ${SHA_ENHED[1,12]}; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion foer.sql, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og verify-enheden"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det giver funktionerne deres gamle kroppe"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $NM_DDL_KRAEV kraev-frisk || stop NM_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop NM_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop NM_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop NM_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop NM_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop NM_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
else
  for v in PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE PGSSLROOTCERT PGPASSFILE; do unset $v; done
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop NM_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop NM_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=slaegtsnavn-mandslinje-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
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
  grep -oE '((NM_(FOER|FORTRYD)|NF_SOEGEORD)_[A-Z0-9_]+|VERIFY_FAILED: slaegtsnavn-mandslinje)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop NM_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop NM_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '2s'" -c "SET LOCAL statement_timeout = '30s'")
START_TID=(-c "SELECT set_config('nmddl.start', clock_timestamp()::text, true)")
slut_tid() {  # <navn>: tiden siden START_TID og låse, der spærrer for læsning; der må ingen være i blokken
  SLUT_TID=(-c "SELECT 'MAAL $1 ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('nmddl.start')::timestamptz), 1) || ' ms'"
    -c "SELECT 'ANTAL laas_' || l.mode || '_' || c.relname || ' 1' FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode = 'AccessExclusiveLock'
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY 1")
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL NM_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL NM_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
enhed() { laes verify$1 $T/enhed.sql 'OK: slaegtsnavn-mandslinje — ' && print "OK verify: enheden slaegtsnavn-mandslinje er grøn"; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t=$EPOCHREALTIME
  shift
  trap "print -u2 'STOP NM_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  "${P[@]}" -1 "${GRAENSER[@]}" "$@" -c "SELECT 'nm sidste linje'" > $ud.txt 2> $ud.fejl.txt || rc=$?
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop NM_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    stop NM_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'nm sidste linje' $ud.txt || stop NM_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: foer.sql, blokken og verify-enheden i én transaktion
  slut_tid blok
  transaktion $1 -f $T/foer.sql "${START_TID[@]}" -f $T/blok.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/enhed.sql
  grep -qF 'OK: slaegtsnavn-mandslinje — ' $UD/$1-$STEMPEL.fejl.txt || stop NM_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
}
rul_tilbage() {  # <navn>: tilbagerulningen, og at før-kontrollen passer igen (funktioner og navne), i én transaktion
  slut_tid fortryd
  transaktion $1 "${START_TID[@]}" -f $T/fortryd.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/foer.sql
  grep -qF 'OK foer: ' $UD/$1-$STEMPEL.txt || stop NM_OK_MANGLER "før-kontrollens OK-linje mangler i $1"
}
soegeord() {  # <foer|efter>: kun på kopien
  "${P[@]}" -v trin=$1 -c "SET statement_timeout = '15min'" -f $T/soegeord.sql > $UD/gp-soegeord-$1-$STEMPEL.txt 2> $UD/gp-soegeord-$1-$STEMPEL.fejl.txt \
    || { koder $UD/gp-soegeord-$1-$STEMPEL.fejl.txt; stop NM_GP "kontrollen af søgeordene fejlede (udskrift $UD/gp-soegeord-$1-$STEMPEL.fejl.txt)"; }
  tal $UD/gp-soegeord-$1-$STEMPEL.txt
}
nyt_navn() {  # et opdigtet slægtsnavn, som redaktør, på den person, der har flest efterkommere, dog højst 300; rulles tilbage. Tiden er skriverens
  local ud=$UD/gp-navn-$STEMPEL ms
  "${P[@]}" -c BEGIN -c "SELECT set_config('request.jwt.claim.sub', (SELECT id::text FROM public.profiles WHERE rolle = 'redaktion' LIMIT 1), true)" \
    -c "SET LOCAL statement_timeout = '5min'" -c "WITH RECURSIVE ned(rod, id) AS (
          SELECT p.id, p.id FROM public.person p WHERE p.koen = 'mand' AND (SELECT s.antal FROM private.person_slaegtsnavn(p.id) s) = 1
          UNION SELECT n.rod, b.person_id FROM ned n JOIN public.family_member f ON f.person_id = n.id AND f.rolle = 'partner' JOIN public.family_member b ON b.family_id = f.family_id AND b.rolle = 'barn')
        SELECT set_config('nmddl.person', rod::text, true), 'ANTAL efterkommere ' || count(*) - 1 FROM ned GROUP BY rod HAVING count(*) <= 301 ORDER BY count(*) DESC, rod LIMIT 1" \
    -c "SELECT set_config('nmddl.t', clock_timestamp()::text, true)" \
    -c "SELECT public.red_opret_fakta('person', current_setting('nmddl.person')::bigint, 'slægtsnavn', 'Prøvefleth')" \
    -c "SELECT 'MAAL nyt_navn ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('nmddl.t')::timestamptz)) || ' ms'" \
    -c "SELECT 'ANTAL navne_skiftet ' || count(*) FROM public.person WHERE visning_efternavn = 'Prøvefleth'" -f $T/enhed.sql -c ROLLBACK > $ud.raa.txt 2> $ud.fejl.txt \
    || { koder $ud.fejl.txt; stop NM_GP "et nyt navn kunne ikke oprettes på kopien (udskrift $ud.fejl.txt)"; }
  sed 's/^[0-9-]*|ANTAL/ANTAL/' $ud.raa.txt > $ud.txt
  tal $ud.txt
  ms=$(awk '$2=="nyt_navn" {print $3}' $ud.txt)
  [[ $ms == <-> ]] && (( ms <= GRAENSE_NAVN )) || stop NM_NAVN_LANGSOM "et nyt navn tog ${ms:-ukendt} ms; grænsen er $GRAENSE_NAVN"
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop NM_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    a=($UD/$PRAEFIKS-*-foer-slaegtsnavn-mandslinje.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK NM_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s $a[1] <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK NM_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken slaegtsnavn-mandslinje er i $MILJOE, og verify-enheden er grøn. Næste:"
    print -r -- "$KALD --efter"
    ;;

  efter)
    enhed '' || stop NM_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    print "OK efter: blokken er på plads i $MILJOE, og alle viste navne følger reglen"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: funktionerne er som før blokken i $MILJOE"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-slaegtsnavn-mandslinje.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop NM_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop NM_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$("${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" \
      -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" 2> $UD/backup-$STEMPEL.fejl.txt) || stop NM_BACKUP "kan ikke tælle ændringssæt; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop NM_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop NM_BACKUP "dumpet kan ikke læses igen; brug det ikke"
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
    [[ -f $DUMP && -r $DUMP ]] || stop NM_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop NM_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop NM_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop NM_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop NM_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=nm_gp_$STEMPEL; (( ! TEST )) || navn=nm_gptest_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop NM_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop NM_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop NM_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når
    # den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop NM_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop NM_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop NM_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || stop NM_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    soegeord foer
    laeg_paa gp-blok
    enhed -gp1 || stop NM_GP "verify-enheden er ikke grøn på kopien"
    soegeord efter
    nyt_navn
    rul_tilbage gp-fortryd
    laes gp-foer-igen $T/foer.sql 'OK foer: ' || stop NM_GP "tilbagerulningen gav ikke kopien funktionerne og navnene fra før"
    print "OK tilbagerulning: kopien står som før blokken"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop NM_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    gp=($UD/gp-(blok|blok-igen)-$STEMPEL.txt)
    laase=$(cat $gp | awk '$1=="ANTAL" && $2 ~ /^laas_/ && !set[$2]++ {printf "%s  ", $2}')
    blok=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_BLOK '$1=="MAAL" && $2=="blok" && $3+0 > g {printf "%s ms  ", $3}')
    [[ -z $laase ]] || print -u2 "STOP NM_LAASE: tabeller er spærret for læsning til COMMIT: $laase"
    [[ -z $blok ]] || print -u2 "STOP NM_BLOK_LANGSOM: blokken tog over $GRAENSE_BLOK ms på kopien: $blok"
    [[ -z $laase$blok ]] || exit 1
    GP_OK=1
    print "OK generalproeve: alle trin er grønne; blokken er under $GRAENSE_BLOK ms og spærrer ikke for læsning, og et nyt navn er under $GRAENSE_NAVN ms"
    ;;
esac
