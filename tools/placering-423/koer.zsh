#!/usr/bin/env zsh
# #423 punkt 13: prod-scriptet for placeringen af V-82..V-92. Køres KUN af projektejeren i eget shell, fra et rent checkout
# af det godkendte commit. Runbook: docs/runbooks/2026-12-23-placering-423.md. Bygget efter tools/slaegtled-622-ddl.
#
#   zsh tools/placering-423/koer.zsh                               TØRLØB: SHA-256-kontrol; ingen forbindelse
#   zsh tools/placering-423/koer.zsh --backup                      pg_dump -Fc af prod til ~/.private/placering-423/ (0600)
#   zsh tools/placering-423/koer.zsh --generalproeve <dumpfil>     hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/placering-423/koer.zsh --efter                       læsende kontrol mod prod (kan også køres før)
#   zsh tools/placering-423/koer.zsh --jeg-mener-det               placeringen i prod, i én transaktion
#   zsh tools/placering-423/koer.zsh fortryd --jeg-mener-det       fortrydelse i prod, i én transaktion
#
# Udskrift: kun OK-/ANTAL-linjer og FIX423-koder. Alt andet, psql siger, skrives til filer i ~/.private/placering-423/ (0600),
# fordi en fejltekst fra databasen kan bære persondata.
# Forbindelsen til prod: SUPABASE_* i ~/.Renviron (udskrives aldrig); brugeren eller værten skal nævne prods projekt-id.
# Før de to trin, der skriver i prod, kræves en frisk sikkerhedskopi (tools/sikkerhedskopi, kraev-frisk).
# Test: PLC423_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket, skriver under PLC423_PRIVAT_ROD og læser PLC423_POSTER.
set -euo pipefail
setopt NO_XTRACE
umask 077

PROD_ID=xjnvdhajfyrcytatnzos
typeset -A SHA=(
  poster.json  f23df765cd614a8e69816ea10eb7195218d451d40dd37d794f6fcb36b3c63903
  indlaes.sql  80b03d087bdc1adfa4e29cf5d8fedeedaf2dc482d1eaa6e4167e912bc5062dae
  skriv.sql    4bc0e04dd7cf0db9d37ca028fdf44faf43738321884b667d8463e8174ad3a30c
  fortryd.sql  b5aed75e5f91a9179d00420d9805943fcbaf16aa9a4fd220c39be13419d46fff
  efter.sql    674b1750cd666a78f38b4c6fd8bdb4acc04a632020897341b513c9e358dd0e71
)
FRI_MB=2048
KALD="zsh tools/placering-423/koer.zsh"
GPDB=''; GP_OK=0; HALV=''
UKENDT='Vent et minut, og kør --efter to gange, før noget køres igen (runbookens afsnit »Hvis noget går galt«)'
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--backup | --generalproeve <dumpfil> | --efter | --jeg-mener-det | fortryd --jeg-mener-det]"; exit 2; }

TILSTAND=''; DUMP=''
case "$#:${1:-}:${2:-}" in
  0::) TILSTAND=toerloeb ;;
  1:--backup:) TILSTAND=backup ;;
  1:--efter:) TILSTAND=efter ;;
  1:--jeg-mener-det:) TILSTAND=skriv ;;
  2:fortryd:--jeg-mener-det) TILSTAND=fortryd ;;
  2:--generalproeve:?*) [[ $2 != -* ]] || brug; TILSTAND=generalproeve; DUMP=$2 ;;
  *) brug ;;
esac

HER=${0:A:h}; REPO=${HER:h:h}
TEST=0; UD=$HOME/.private/placering-423
if [[ -n ${PLC423_TEST+x} ]]; then
  [[ $PLC423_TEST == 1 && -n ${PLC423_PRIVAT_ROD:-} && -f ${PLC423_POSTER:-} ]] \
    || { print -u2 "STOP PLC_TESTFLAG: PLC423_TEST=1 kræver PLC423_PRIVAT_ROD og PLC423_POSTER; intet kørt"; exit 2; }
  TEST=1; UD=$PLC423_PRIVAT_ROD/placering-423
elif [[ -n ${PLC423_PRIVAT_ROD+x} || -n ${PLC423_POSTER+x} ]]; then
  print -u2 "STOP PLC_TESTFLAG: testvariabler er sat uden PLC423_TEST=1 — test eller prod?"; exit 2
fi

# --- 1. SHA-256 før enhver forbindelse; der køres kun de kontrollerede kopier ---------------------------------------------
T=$(mktemp -d)
ryd_op() {
  trap '' INT TERM HUP
  rm -rf "$T"
  if [[ -n $HALV && -e $HALV ]]; then
    mv -f "$HALV" "$HALV.ufuldstaendig"
    print -- "HUSK: backuppen blev ikke færdig. Den halve fil hedder nu $HALV.ufuldstaendig og rummer persondata. Brug den ikke"
  fi
  [[ $TILSTAND != generalproeve ]] || (( GP_OK )) || print -u2 -- "STOP generalproeve: prod er ikke rørt. Kør IKKE i prod. Vis linjerne"
  [[ -z $GPDB ]] || print -- "HUSK: kopien ligger stadig på maskinen og rummer persondata. Slet den nu:
dropdb -h /tmp $GPDB"
}
trap ryd_op EXIT
faelder() { trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP; }
faelder
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
for f in ${(k)SHA}; do
  cp "$HER/$f" "$T/$f" || stop PLC_CHECKOUT "$f mangler i checkoutet"
  [[ "$(sha "$T/$f")" == ${SHA[$f]} ]] || stop PLC_SHA "$f har sha256 $(sha "$T/$f"), godkendt ${SHA[$f]}; intet kørt"
done
(( ! TEST )) || cp "$PLC423_POSTER" "$T/poster.json"
print "OK sha: de fem filer er de godkendte; checkout $(cd "$REPO" && git rev-parse --short=12 HEAD 2> /dev/null || print ukendt)"
if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det placerer filens poster i ÉN transaktion"; exit 0
fi

# Fælles regel for prod-ændringer (docs/runbooks/sikkerhedskopi.md): en hel, frisk sikkerhedskopi, før der skrives.
if (( ! TEST )) && [[ $TILSTAND == (skriv|fortryd) ]]; then
  zsh "$REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh" kraev-frisk \
    || stop PLC_KOPI "der er ingen frisk sikkerhedskopi; intet kørt. Kør: zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi"
fi

# --- 2. forbindelsen ------------------------------------------------------------------------------------------------------
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop PLC_IKKE_LOKAL "$v nævner prods projekt-id"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop PLC_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop PLC_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop PLC_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
  MILJOE='lokal base'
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
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop PLC_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop PLC_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
  [[ "${PGPORT:-5432}" == 5432 ]] || stop PLC_FORBINDELSE "kræver Supabases session pooler (port 5432)"
  MILJOE=prod
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=placering-423 PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"; chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -v poster_path=$T/poster.json -v "poster_sha=$(sha "$T/poster.json")")
srv=$("${P[@]}" -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000" 2> "$UD/forbindelse-$STEMPEL.fejl.txt") \
  || stop PLC_FORBINDELSE "kan ikke forbinde (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f "$UD/forbindelse-$STEMPEL.fejl.txt"
[[ $MILJOE == prod || -z "${srv%%|*}" ]] || stop PLC_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"
print "OK forbindelse: $MILJOE, PostgreSQL ${srv#*|}"

# --- 3. byggestenene ------------------------------------------------------------------------------------------------------
# <navn> <COMMIT|ROLLBACK> <sql-filer…>: én transaktion. En fejl før COMMIT ruller alt tilbage.
transaktion() {
  local navn=$1 slut=$2 ud=$UD/$1-$STEMPEL rc=0 a=() x; shift 2
  # En afbrydelse kan ramme COMMIT, så den må aldrig se ud, som om intet er sket.
  trap "print -u2 'STOP PLC_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; exit 1" INT TERM HUP
  for x in "$@"; do a+=(-f "$T/$x.sql"); done
  "${P[@]}" -f "$T/indlaes.sql" "${a[@]}" -c "$slut" -c "SELECT 'plc sidste linje'" > "$ud.txt" 2> "$ud.fejl.txt" || rc=$?
  faelder
  if (( rc )); then
    grep -oE 'FIX423_[A-Z_]+( [a-z_,]+)?|KOORDINAT_GENOPBYG_FEJL [0-9A-Z]{5}' "$ud.fejl.txt" | sort -u | sed 's/^/FEJL /' >&2 \
      || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$ud.fejl.txt" | sort -u >&2
    if (( rc == 2 || rc > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|SSL SYSCALL|SSL connection|could not receive data' "$ud.fejl.txt"; then
      stop PLC_UDFALD_UKENDT "psql eller forbindelsen døde under $navn. $UKENDT"
    fi
    stop PLC_RULLET_TILBAGE "$navn er ikke gennemført, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'plc sidste linje' "$ud.txt" || stop PLC_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  grep -E '^FIX423_(SKREVET|FORTRUDT) ' "$ud.txt" | sed "s/\$/ ($slut)/"
}
tilstand() {  # <ventet> [<hvad der allerede er gemt>]: læsende kontrol; tom = vis kun
  local ud=$UD/efter-$STEMPEL gemt=${2:-}
  "${P[@]}" -f "$T/efter.sql" > "$ud.txt" 2> "$ud.fejl.txt" || stop PLC_EFTER "${gemt}kontrollen kunne ikke køre (udskrift $ud.fejl.txt)"
  grep -E '^(ANTAL|FIX423_EFTER) ' "$ud.txt"
  [[ -z $1 ]] || grep -qx "FIX423_EFTER tilstand=$1" "$ud.txt" || stop PLC_EFTER "${gemt}tilstanden er ikke »$1« — se runbookens afsnit »Hvis noget går galt«"
}

# --- 4. tilstandene -------------------------------------------------------------------------------------------------------
case $TILSTAND in
  efter) tilstand '' ;;

  skriv)
    d=($UD/daa-*-foer-423.dump(Nmh-12))
    (( $#d )) || stop PLC_BACKUP "der er ingen backup fra --backup inden for 12 timer; intet kørt"
    tilstand uplaceret
    transaktion placering COMMIT skriv
    tilstand placeret 'placeringen ER gemt; kør den ikke igen, kør --efter. '
    print "OK placering: posterne er placeret i $MILJOE" ;;

  fortryd)
    tilstand placeret
    transaktion fortryd COMMIT fortryd
    tilstand uplaceret 'fortrydelsen ER gemt; kør den ikke igen, kør --efter. '
    print "OK fortryd: posterne står uafklarede igen i $MILJOE. Kørslen kan ikke gentages med samme fil" ;;

  backup)
    maj=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( maj >= ${srv#*|} )) || stop PLC_BACKUP "pg_dump er version $maj, serveren ${srv#*|}"
    f=$UD/daa-$([[ $MILJOE == prod ]] && print prod || print test)-$STEMPEL-foer-423.dump; HALV=$f.del
    pg_dump -Fc -f "$HALV" 2> "$UD/backup-$STEMPEL.fejl.txt" || stop PLC_BACKUP "pg_dump fejlede (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$HALV" > /dev/null 2>> "$UD/backup-$STEMPEL.fejl.txt" || stop PLC_BACKUP "dumpet kan ikke læses igen; brug det ikke"
    chmod 600 "$HALV"; mv "$HALV" "$f"; HALV=''
    print "OK backup: $f"; print "ANTAL backup_byte $(wc -c < "$f" | tr -d ' ')"; print "OK backup_sha256: $(sha "$f")"
    print -r -- "Næste:
$KALD --generalproeve ${(q)f}" ;;

  generalproeve)
    [[ -f $DUMP && -r $DUMP ]] || stop PLC_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}; [[ $DUMP != $REPO/* ]] || stop PLC_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2>&1 || stop PLC_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    (( fri >= FRI_MB )) || stop PLC_GP_PLADS "kræver mindst $FRI_MB MB fri disk, der er $fri"
    navn=plc423_gp_$STEMPEL; GPDB=$navn
    createdb $navn 2> "$UD/gp-createdb-$STEMPEL.fejl.txt" || { GPDB=''; stop PLC_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log; prods statement_timeout gælder også på kopien.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 statement_timeout=2min; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" || stop PLC_GP_LOG "indstillingerne kunne ikke sættes på kopien"
    done
    # Et Supabase-dump giver fejl i Supabases egne skemaer; det er kun en fejl, når den rører public eller private.
    f=$UD/gp-restore-$STEMPEL.fejl.txt; rc=0
    LC_ALL=C PGOPTIONS='-c statement_timeout=0' pg_restore --no-owner -d $navn "$DUMP" > /dev/null 2> "$f" || rc=$?
    (( rc <= 1 )) || stop PLC_GP_RESTORE "pg_restore nåede ikke til ende (udskrift $f)"
    ! grep -E '^pg_restore: error:|Command was' "$f" | grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' \
      || stop PLC_GP_RESTORE "kopien er ikke hel: en fejl rører public eller private (udskrift $f)"
    PGOPTIONS='-c statement_timeout=0' "${P[@]}" -c 'ANALYZE' 2>> "$f" || stop PLC_GP_RESTORE "ANALYZE fejlede"
    print "OK kopi: $navn er indlæst"
    tilstand uplaceret
    transaktion gp-proeve ROLLBACK skriv fortryd
    tilstand uplaceret
    transaktion gp-placering COMMIT skriv
    tilstand placeret
    transaktion gp-fortryd COMMIT fortryd
    tilstand uplaceret
    GP_OK=1
    print "OK generalproeve: placering og fortrydelse er grønne på kopien" ;;
esac
