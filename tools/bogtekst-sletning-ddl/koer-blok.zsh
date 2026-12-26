#!/usr/bin/env zsh
# Sletning af bogens tekst (#883): prod-scriptet for blokken bogtekst-sletning i db-migrations.sql. Køres efter projektejerens ja, fra et
# rent checkout af det godkendte commit. Runbook: docs/runbooks/bogtekst-sletning-prod.md. Bygget efter tools/fakta-laeseregel-ddl/koer-blok.zsh.
#
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --backup                       pg_dump -Fc af prod til ~/.private/bogtekst-sletning/ (0600)
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --foer                         læsende før-kontrol mod prod (READ ONLY-transaktion)
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --jeg-mener-det                blokken i prod
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --efter                        læsende efterkontrol mod prod (verify-enheden)
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/bogtekst-sletning-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    tilbagerulning i prod (nægter, når en kilde er mærket)
#
# --jeg-mener-det kræver først en frisk sikkerhedskopi (kraev-frisk, docs/runbooks/sikkerhedskopi.md) og kører derefter foer.sql,
# blokken og verify-enheden i ÉN transaktion (psql -X -1). Stopper en af dem, er intet ændret. fortryd-ddl kræver også en
# frisk kopi og kører tilbagerulningen på samme måde.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét par hver), og de fire SHA-256 nedenfor
# skal passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/bogtekst-sletning/
# (0600), fordi en fejltekst fra databasen kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id. Test: BT_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under BT_DDL_PRIVAT_ROD og kalder
# BT_DDL_KRAEV i stedet for kraev-frisk (den rigtige nås aldrig i testtilstand).
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=42b47426a962adf6ac525d099aa579d6b0d3c928cf2b3d20401bd4ce7673a0a7
SHA_FOER=7bc7713907a4fef19be8458200d27c36dae0ae019d79595027f7bb84cb79191a
SHA_FORTRYD=7ba4240e8d2939b0e4d240f4c13f4b0076ab173f66421d8533a79e1f33d3d204
SHA_ENHED=39702d62ac9527bd05ea359a01d2beca2296bb324a442d3079dd840d69308f70
GRAENSE_BLOK=5000    # ms, fra blokkens start til lige før COMMIT i generalprøven: så længe kan redaktionen vente med at gemme
GRAENSE_LAAS=1000    # ms, tilbagerulningen i generalprøven: så længe kan læsere vente, og gæsten har 3 s pr. kald
# De eksisterende tabeller, der låses til COMMIT. Blokken spærrer kun for skrivning (ShareRowExclusiveLock, indekset ShareLock); tilbagerulningen
# låser de samme helt (AccessExclusiveLock), fordi triggere, indeks og fremmednøglen fjernes. Alt andet er uventet.
LAASTE=(source haendelse lineage lineage_scheme lineage_scheme_entry interpretation_observation reimport_authorization
  source_observation source_observation_text source_record_anchor_event source_record_placement)
FRI_MB=2048          # mindste fri plads til generalprøven

KALD="zsh tools/bogtekst-sletning-ddl/koer-blok.zsh"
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
if [[ -n ${BT_DDL_TEST+x} ]]; then
  [[ $BT_DDL_TEST == 1 ]] || { print -u2 "STOP BT_TESTFLAG: BT_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${BT_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP BT_TESTFLAG: testtilstand kræver BT_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${BT_DDL_KRAEV:-} ]] || { print -u2 "STOP BT_TESTFLAG: testtilstand kræver BT_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$BT_DDL_PRIVAT_ROD/bogtekst-sletning
else
  [[ -z ${BT_DDL_KRAEV+x} ]] || { print -u2 "STOP BT_TESTFLAG: BT_DDL_KRAEV er sat uden BT_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${BT_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP BT_TESTFLAG: BT_DDL_PRIVAT_ROD er sat uden BT_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/bogtekst-sletning
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/bogtekst-sletning-ddl/koer-blok.zsh ]] \
  || stop BT_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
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
    || stop BT_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql '-- BEGIN bogtekst-sletning' '-- END bogtekst-sletning' $T/blok.sql
udtraek $REPO/db-verify.sql '-- BEGIN-VERIFY bogtekst-sletning' '-- END-VERIFY bogtekst-sletning' $T/enhed.sql
cp $REPO/tools/bogtekst-sletning-ddl/foer.sql $T/foer.sql
cp $REPO/docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql $T/fortryd.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD enhed:$SHA_ENHED; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop BT_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, enhed ${SHA_ENHED[1,12]}; checkout $(cd $REPO && git rev-parse HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion foer.sql, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og verify-enheden"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det sætter prods gamle funktioner tilbage og nægter, hvis en kilde er mærket"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $BT_DDL_KRAEV kraev-frisk || stop BT_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop BT_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop BT_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop BT_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop BT_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop BT_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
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
  # Serverens certifikat kontrolleres, så adgangskoden ikke kan sendes til en anden.
  export PGSSLMODE=verify-full PGSSLROOTCERT=$REPO/tools/sikkerhedskopi/supabase-ca.crt
  [[ -f $PGSSLROOTCERT ]] || stop BT_FORBINDELSE "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler"
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop BT_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop BT_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=bogtekst-sletning-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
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
  grep -oE '(BT_(FOER|FORTRYD)_[A-Z0-9_]+|VERIFY_FAILED: bogtekst-sletning)' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop BT_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop BT_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
GRAENSER=(-c "SET LOCAL lock_timeout = '2s'" -c "SET LOCAL statement_timeout = '30s'")
START_TID=(-c "SELECT set_config('btddl.start', clock_timestamp()::text, true)")
slut_tid() {  # <navn>: tiden siden START_TID og låse på eksisterende tabeller ud over almindelig læsning og skrivning
  SLUT_TID=(-c "SELECT 'MAAL $1 ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('btddl.start')::timestamptz), 1) || ' ms'"
    -c "SELECT 'ANTAL laas_' || l.mode || '_' || c.relname || ' 1' FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm') AND c.relname NOT LIKE 'bogtekst\_%' ORDER BY 1")
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  if ! "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL BT_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL BT_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
enhed() { laes verify$1 $T/enhed.sql 'OK: bogtekst-sletning — ' && print "OK verify: enheden bogtekst-sletning er grøn"; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t=$EPOCHREALTIME
  shift
  trap "print -u2 'STOP BT_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  "${P[@]}" -1 "${GRAENSER[@]}" "$@" -c "SELECT 'bt sidste linje'" > $ud.txt 2> $ud.fejl.txt || rc=$?
  faelder
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop BT_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    stop BT_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'bt sidste linje' $ud.txt || stop BT_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: foer.sql, blokken og verify-enheden i én transaktion
  slut_tid blok
  # Låsene holdes til COMMIT, altså også mens verify-enheden kører: blok_til_commit er tiden, redaktionen kan vente.
  transaktion $1 -f $T/foer.sql "${START_TID[@]}" -f $T/blok.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/enhed.sql \
    -c "SELECT 'MAAL blok_til_commit ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('btddl.start')::timestamptz), 1) || ' ms'"
  grep -qF 'OK: bogtekst-sletning — ' $UD/$1-$STEMPEL.fejl.txt || stop BT_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
}
rul_tilbage() {  # <navn>: tilbagerulningen, og at alt nyt er væk, i én transaktion. foer.sql er derefter den fulde kontrol
  slut_tid fortryd
  transaktion $1 "${START_TID[@]}" -f $T/fortryd.sql "${GRAENSER[@]}" "${SLUT_TID[@]}" -f $T/foer.sql
  grep -qF 'OK foer: ' $UD/$1-$STEMPEL.txt || stop BT_OK_MANGLER "databasen står ikke som før blokken efter $1"
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop BT_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    a=($UD/$PRAEFIKS-*-foer-bogtekst-sletning.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK BT_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s $a[1] <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK BT_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken bogtekst-sletning er i $MILJOE, og verify-enheden er grøn. Næste:"
    print -r -- "$KALD --efter"
    ;;

  efter)
    enhed '' || stop BT_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: funktionerne fra før gælder i $MILJOE"
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-bogtekst-sletning.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop BT_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop BT_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$("${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" \
      -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" 2> $UD/backup-$STEMPEL.fejl.txt) || stop BT_BACKUP "kan ikke tælle ændringssæt; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop BT_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop BT_BACKUP "dumpet kan ikke læses igen; brug det ikke"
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
    [[ -f $DUMP && -r $DUMP ]] || stop BT_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop BT_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop BT_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop BT_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop BT_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"

    navn=bt_gp_$STEMPEL; (( ! TEST )) || navn=bt_gptest_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop BT_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop BT_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop BT_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Det er kun en fejl, når
    # den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    LC_ALL=C pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop BT_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    ! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $f || stop BT_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop BT_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || stop BT_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    laeg_paa gp-blok
    enhed -gp1 || stop BT_GP "verify-enheden er ikke grøn på kopien"
    rul_tilbage gp-fortryd
    print "OK tilbagerulning: kopien står som før blokken"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop BT_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    uventet() { awk -v v="$1" 'BEGIN{split(v,x," "); for(i in x) ok[x[i]]=1} $1=="ANTAL" && $2 ~ /^laas_/ && !($2 in ok) && !set[$2]++ {printf "%s  ", $2}' ${@:2}; }
    laase=$(uventet "laas_ShareLock_source_observation $(printf 'laas_ShareRowExclusiveLock_%s ' $LAASTE)" $UD/gp-(blok|blok-igen)-$STEMPEL.txt)
    laase+=$(uventet "$(printf 'laas_AccessExclusiveLock_%s ' $LAASTE)" $UD/gp-fortryd-$STEMPEL.txt)
    blok=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_BLOK '$1=="MAAL" && $2=="blok_til_commit" && $3+0 > g {printf "%s ms  ", $3}')
    laas=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_LAAS '$1=="MAAL" && $2=="fortryd" && $3+0 > g {printf "%s %s ms  ", $2, $3}')
    [[ -z $laase ]] || print -u2 "STOP BT_LAASE: uventede låse til COMMIT: $laase"
    [[ -z $blok ]] || print -u2 "STOP BT_BLOK_LANGSOM: blokken tog over $GRAENSE_BLOK ms på kopien: $blok"
    [[ -z $laas ]] || print -u2 "STOP BT_LAAS_LANG: læsning af linjer og hændelser ville være spærret i over $GRAENSE_LAAS ms ved en tilbagerulning: $laas. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $laase$blok$laas ]] || exit 1
    GP_OK=1
    print "OK generalproeve: alle trin er grønne; blokken spærrer for skrivning i under $GRAENSE_BLOK ms og aldrig for læsning, tilbagerulningen spærrer for læsning i under $GRAENSE_LAAS ms, og begge tager kun de ventede låse"
    ;;
esac
