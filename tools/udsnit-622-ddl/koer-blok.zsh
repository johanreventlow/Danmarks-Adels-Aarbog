#!/usr/bin/env zsh
# Udsnit af registret: prod-scriptet for blokken udsnit-622 i db-migrations.sql (#622 punkt 1b, trin 1). Køres efter projektejerens ja, fra et rent checkout
# af det godkendte commit. Runbook: docs/runbooks/2027-01-01-udsnit-622-ddl.md. Bygget efter tools/nyeste-visninger-ddl/koer-blok.zsh; gæstemålingen efter
# tools/slaegt-samlet-622-ddl/koer-blok.zsh. Prøves af tools/udsnit-622-ddl/proev-lokalt.sh.
#
#   zsh tools/udsnit-622-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/udsnit-622-ddl/koer-blok.zsh --backup                       pg_dump -Fc af prod til ~/.private/udsnit-622/ (0600)
#   zsh tools/udsnit-622-ddl/koer-blok.zsh --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/udsnit-622-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod (READ ONLY-transaktion)
#   zsh tools/udsnit-622-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod
#   zsh tools/udsnit-622-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod (verify-enheden, gæsten og svartiden)
#   zsh tools/udsnit-622-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/udsnit-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod (funktionerne fjernes)
#
# --jeg-mener-det kræver først en frisk sikkerhedskopi (kraev-frisk, docs/runbooks/sikkerhedskopi.md) og kører derefter før-kontrollen,
# blokken, verify-enheden og gæstekontrollen i ÉN transaktion (psql -X -1). Stopper en af dem, er intet ændret. fortryd-ddl kræver også en frisk kopi.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét par hver), og de fem SHA-256 nedenfor
# skal passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/udsnit-622/
# (0600), fordi en fejltekst fra databasen kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id, og certifikatet kontrolleres (verify-full). Test: UDSNIT_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under UDSNIT_DDL_PRIVAT_ROD og kalder
# UDSNIT_DDL_KRAEV i stedet for kraev-frisk (den rigtige nås aldrig i testtilstand).
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=af9028e255820ff732889db4bf0098e14f6f32f0aef43890800214545c7f07fe
SHA_FOER=5b436fd4863acba1f4a1267f77ebfc5eaa9fc3b8c188c4b89f5f845ddc2fd8f9
SHA_FORTRYD=2dfc105f63629c91854b7b24fed79fad172423a0f43c261f98bdd6903e194fea
SHA_ENHED=90e8df4c6e2c02f3ca1537e82c82cfb698b3f2fe18cb80c3e885d9ca72438ff0
SHA_GAEST=59168b5c4c088d38ff78060113cbc2a453f31c7214a9e99fcab3cc914a6c4acb
GRAENSE_BLOK=2000    # ms, selve blokken i generalprøven: over det stopper den
GRAENSE_KALD=1500    # ms, hvert kald som gæst; gæstens egen grænse er 3 sekunder
FRI_MB=2048          # mindste fri plads til generalprøven

KALD="zsh tools/udsnit-622-ddl/koer-blok.zsh"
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
if [[ -n ${UDSNIT_DDL_TEST+x} ]]; then
  [[ $UDSNIT_DDL_TEST == 1 ]] || { print -u2 "STOP UDS_TESTFLAG: UDSNIT_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${UDSNIT_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP UDS_TESTFLAG: testtilstand kræver UDSNIT_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${UDSNIT_DDL_KRAEV:-} ]] || { print -u2 "STOP UDS_TESTFLAG: testtilstand kræver UDSNIT_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$UDSNIT_DDL_PRIVAT_ROD/udsnit-622
else
  [[ -z ${UDSNIT_DDL_KRAEV+x} ]] || { print -u2 "STOP UDS_TESTFLAG: UDSNIT_DDL_KRAEV er sat uden UDSNIT_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${UDSNIT_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP UDS_TESTFLAG: UDSNIT_DDL_PRIVAT_ROD er sat uden UDSNIT_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/udsnit-622
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/udsnit-622-ddl/koer-blok.zsh ]] \
  || stop UDS_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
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
    || stop UDS_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN udsnit-622' '-- END udsnit-622' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY udsnit-622' '-- END-VERIFY udsnit-622' $T/enhed.sql
for f in foer fortryd gaest; do cp $REPO/tools/udsnit-622-ddl/$f.sql $T/$f.sql; done
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD enhed:$SHA_ENHED gaest:$SHA_GAEST; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop UDS_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, enhed ${SHA_ENHED[1,12]}, gaest ${SHA_GAEST[1,12]}; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion før-kontrollen, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer), verify-enheden og gæstekontrollen"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det fjerner de ni funktioner"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $UDSNIT_DDL_KRAEV kraev-frisk || stop UDS_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop UDS_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop UDS_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop UDS_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop UDS_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop UDS_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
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
  [[ -r $PGSSLROOTCERT ]] || stop UDS_FORBINDELSE "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler"
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop UDS_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop UDS_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=udsnit-622-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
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
  grep -oE '(UDS_(FOER|GAEST)_[A-Z0-9_]+|VERIFY_FAILED: udsnit-622)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop UDS_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop UDS_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '2s'" -c "SET LOCAL statement_timeout = '30s'")
# Kontrollerne læser hver slægt helt og holder ingen lås på en tabel. De får længere tid: prods server svarer ujævnt.
KONTROLTID=(-c "SET LOCAL statement_timeout = '300s'")
START_TID=(-c "SELECT set_config('udsddl.start', clock_timestamp()::text, true)")
slut_tid() {  # <navn>: tiden siden START_TID og låse på eksisterende tabeller ud over almindelig læsning og skrivning; der må ingen være
  SLUT_TID=(-c "SELECT 'MAAL $1 ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('udsddl.start')::timestamptz), 1) || ' ms'"
    -c "SELECT 'ANTAL laas_' || l.mode || '_' || c.relname || ' 1' FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY 1")
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL rc=0
  "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" "${KONTROLTID[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt || rc=$?
  if (( rc )); then
    # En læsning, der blev afbrudt, siger intet om databasen.
    if tabt $rc $ud.fejl.txt; then stop UDS_FORBINDELSE_TABT "forbindelsen gik tabt under $1. Der er kun læst; kør samme kommando igen"; fi
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL UDS_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL UDS_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
proevet() { sed -nE 's/^.*OK: udsnit-622 — ([0-9]+) slægter, ([0-9]+) personer og ([0-9]+) besiddelser tæt på en skjult.*$/ANTAL verify_slaegter \1\nANTAL verify_personer_ved_skjult \2\nANTAL verify_besiddelser \3/p' "$1" | sed 's/\\n/\n/g'; }
enhed() { laes verify$1 $T/enhed.sql 'OK: udsnit-622 — ' && proevet $UD/verify$1-$STEMPEL.fejl.txt && print "OK verify: enheden udsnit-622 er grøn"; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t=$EPOCHREALTIME
  shift
  trap "print -u2 'STOP UDS_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  # Ét øjebliksbillede: gemmer redaktionen imens, må kontrollerne ikke se halvdelen af det.
  "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ' "${GRAENSER[@]}" "$@" -c "SELECT 'udsnit sidste linje'" > $ud.txt 2> $ud.fejl.txt || rc=$?
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop UDS_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    stop UDS_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'udsnit sidste linje' $ud.txt || stop UDS_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: før-kontrollen, blokken, verify-enheden og gæstekontrollen i én transaktion
  slut_tid blok
  transaktion $1 -f $T/foer.sql "${START_TID[@]}" -f $T/blok.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" "${KONTROLTID[@]}" -f $T/enhed.sql -f $T/gaest.sql
  grep -qF 'OK: udsnit-622 — ' $UD/$1-$STEMPEL.fejl.txt || stop UDS_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
  proevet $UD/$1-$STEMPEL.fejl.txt
  grep -qF 'OK gaest: ' $UD/$1-$STEMPEL.txt || stop UDS_OK_MANGLER "gæstekontrollens OK-linje mangler i $1. $SE_EFTER"
}
rul_tilbage() {  # <navn>: tilbagerulningen, og at alle ni funktioner er væk, i én transaktion. Må gerne køre, mens en import er åben
  slut_tid fortryd
  transaktion $1 "${START_TID[@]}" -f $T/fortryd.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" \
    -c "SELECT 'OK vaek: de ni funktioner findes ikke længere' WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('public_slaegt_udsnit', 'public_slaegt_udsnit_grundlag', 'public_ane_kreds', 'public_navneliste', 'public_besiddelse_slaegter')
          OR pronamespace = 'private'::regnamespace AND proname IN ('udsnit_poster', 'udsnit_linjer', 'udsnit_egne_slaegter', 'udsnit_grupper'))"
  grep -qF 'OK vaek: ' $UD/$1-$STEMPEL.txt || stop UDS_OK_MANGLER "en af funktionerne findes stadig efter $1"
}
gaest_kald() {  # <navn> <forsøg> [venter]: hvert kald som gæst på sin egen, nye forbindelse. Serverens tid uden netværk; svaret udskrives ikke
  # Med »venter« (kun på kopien) venter tabellen med slægtled på at blive bygget om, som lige efter en gemning. Det rulles tilbage.
  # Første forsøg tæller på kopien. I prod tages det bedste af flere, fordi serveren svarer ujævnt; det første vises altid.
  local ud=$UD/$1-$STEMPEL forsoeg=$2 venter=${3:-} k navn sql i ms bedst foerst max=0 n=0; local -a start
  GAEST=(-c "SELECT set_config('request.jwt.claims', '', true)" -c 'SET LOCAL ROLE anon')
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' "${GRAENSER[@]}" "${GAEST[@]}" \
    -c "SELECT format('slaegt_%s|public.public_slaegt_udsnit(%s)', id, id) FROM public.slaegt WHERE status IN ('active', 'historical') ORDER BY id" \
    -c "SELECT format('navneliste_%s|public.public_navneliste(%s)', d, d) FROM generate_series(0, least((public.public_navneliste(0)->>'dele')::int, 999)) d" \
    -c "SELECT 'besiddelser|public.public_besiddelse_slaegter()'" \
    -c "SELECT format('aner|public.public_ane_kreds(%L)', array_agg(person_id)) FROM (SELECT person_id FROM public.public_person_source_coordinates() GROUP BY person_id ORDER BY max(generation_local) DESC NULLS LAST, person_id LIMIT 2) x" \
    > $ud-liste.txt 2> $ud-liste.fejl.txt || { koder $ud-liste.fejl.txt; return 1; }
  start=(-c 'BEGIN READ ONLY'); [[ -z $venter ]] || start=(-c BEGIN -c 'INSERT INTO private.koordinat_foraeldet DEFAULT VALUES')
  while IFS='|' read -r navn sql; do
    [[ $navn == (slaegt_<->|navneliste_<->|besiddelser|aner) && -n $sql ]] || continue
    bedst=''; foerst=''
    for (( i = 1; i <= forsoeg; i++ )); do
      "${P[@]}" "${start[@]}" "${GRAENSER[@]}" "${GAEST[@]}" \
        -c "DO \$\$ DECLARE t timestamptz := clock_timestamp(); n int; BEGIN n := length($sql::text);
              IF n IS NULL THEN RAISE EXCEPTION 'UDS_GAEST_INTET_SVAR: $navn' USING ERRCODE = '55000'; END IF;
              PERFORM set_config('udsddl.ms', round(1000 * extract(epoch FROM clock_timestamp() - t))::text, true), set_config('udsddl.tegn', n::text, true); END \$\$" \
        -c "SELECT 'ms ' || current_setting('udsddl.ms') || E'\nANTAL tegn_$navn ' || current_setting('udsddl.tegn')" -c ROLLBACK > $ud-$navn.txt 2> $ud-$navn.fejl.txt < /dev/null \
        || { koder $ud-$navn.fejl.txt; return 1; }
      ms=$(awk '$1=="ms" {print $2}' $ud-$navn.txt)
      [[ $ms == <-> ]] || { print -u2 "FEJL UDS_OK_MANGLER: kaldet $navn gav ingen tid"; return 1; }
      [[ -n $foerst ]] || foerst=$ms
      [[ -n $bedst ]] && (( bedst <= ms )) || bedst=$ms
    done
    n=$((n + 1)); (( bedst <= max )) || max=$bedst
    print "MAAL kald${venter:+_$venter}_$navn $foerst ms"
    (( forsoeg == 1 )) || print "MAAL kald${venter:+_$venter}_${navn}_bedste $bedst ms"
    [[ -n $venter ]] || tal $ud-$navn.txt
    (( bedst <= GRAENSE_KALD )) || LANGSOMME+=($navn)
  done < $ud-liste.txt
  (( n >= 5 )) || { print -u2 "FEJL UDS_OK_MANGLER: kun $n kald blev målt"; return 1; }
  print "ANTAL kald_maalt${venter:+_$venter} $n"
  print "MAAL kald${venter:+_$venter}_langsomste $max ms"
}
LANGSOMME=()

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop UDS_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    a=($UD/$PRAEFIKS-*-foer-udsnit-622.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK UDS_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s $a[1] <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK UDS_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken udsnit-622 er i $MILJOE, og verify-enheden er grøn. Næste:"
    print -r -- "$KALD --efter"
    ;;

  efter)
    enhed '' || stop UDS_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    laes gaest $T/gaest.sql 'OK gaest: ' || stop UDS_EFTER "gæstekontrollen er ikke grøn i $MILJOE (udskrift $UD/gaest-$STEMPEL.fejl.txt)"
    gaest_kald kald 3 || stop UDS_EFTER "et kald som gæst fejler i $MILJOE"
    # Ingen side bruger opslagene endnu, så et langsomt svar skader ingen. Det er en oplysning til næste trin, ikke en grund til at rulle tilbage.
    (( ! $#LANGSOMME )) || print "BEMÆRK UDS_KALD_LANGSOMT: over $GRAENSE_KALD ms i alle tre forsøg: $LANGSOMME. Rul ikke tilbage af den grund; vis linjerne"
    print "OK efter: blokken er på plads i $MILJOE, og alle kald svarer"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: de ni funktioner er fjernet i $MILJOE"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-udsnit-622.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop UDS_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop UDS_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$("${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" \
      -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" 2> $UD/backup-$STEMPEL.fejl.txt) || stop UDS_BACKUP "kan ikke tælle ændringssæt; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop UDS_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop UDS_BACKUP "dumpet kan ikke læses igen; brug det ikke"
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
    [[ -f $DUMP && -r $DUMP ]] || stop UDS_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop UDS_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop UDS_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop UDS_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop UDS_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=uds_gp_$STEMPEL; (( ! TEST )) || navn=uds_gptest_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop UDS_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop UDS_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop UDS_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når
    # den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop UDS_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop UDS_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop UDS_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || stop UDS_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    laeg_paa gp-blok
    enhed -gp1 || stop UDS_GP "verify-enheden er ikke grøn på kopien"
    gaest_kald gp-kald 1 || stop UDS_GP "et kald som gæst fejler på kopien"
    gaest_kald gp-venter 1 venter || stop UDS_GP "et kald som gæst fejler på kopien, mens slægtled venter"
    (( ! $#LANGSOMME )) || stop UDS_KALD_LANGSOMT "over $GRAENSE_KALD ms på kopien: $LANGSOMME. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    rul_tilbage gp-fortryd
    laes gp-foer-igen $T/foer.sql 'OK foer: ' || stop UDS_GP "tilbagerulningen gav ikke kopien som før"
    print "OK tilbagerulning: funktionerne er fjernet fra kopien igen"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop UDS_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    laase=$(cat $gp | awk '$1=="ANTAL" && $2 ~ /^laas_/ && !set[$2]++ {printf "%s  ", $2}')
    blok=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_BLOK '$1=="MAAL" && $2=="blok" && $3+0 > g {printf "%s ms  ", $3}')
    [[ -z $laase ]] || print -u2 "STOP UDS_LAASE: tabeller er låst til COMMIT: $laase"
    [[ -z $blok ]] || print -u2 "STOP UDS_BLOK_LANGSOM: blokken tog over $GRAENSE_BLOK ms på kopien: $blok"
    [[ -z $laase$blok ]] || exit 1
    GP_OK=1
    print "OK generalproeve: alle trin er grønne; blokken er under $GRAENSE_BLOK ms og låser ingen tabel, og hvert kald er under $GRAENSE_KALD ms, også mens slægtled venter"
    ;;
esac
