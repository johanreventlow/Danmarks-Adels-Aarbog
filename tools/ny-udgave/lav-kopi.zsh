#!/bin/zsh -f
# Laver en LOKAL kopi af databasen af den nyeste sikkerhedskopi, så proeveimport.py har noget at køre på.  Forbinder ikke til prod.
# Kun projektejeren kører den: sikkerhedskopien rummer nulevende og må ikke læses af en model.
#
#   zsh tools/ny-udgave/lav-kopi.zsh                  pakker den nyeste kopi ud (den skal være frisk: sikkerhedskopi.zsh kraev-frisk)
#   zsh tools/ny-udgave/lav-kopi.zsh --dump <fil>     bruger en dumpfil, der allerede ligger uden for repoet
#
# Skærmen viser kun navne på filer og baser, antal og koder.  Fejltekster fra databasen kan bære data og lægges i ~/.private/ny-udgave (0600).
set -euo pipefail
umask 077
FRI_MB=3072
REPO=${0:A:h:h:h}
STEMPEL=$(date -u +%Y%m%d%H%M%S)
BASE=${LAV_KOPI_PRAEFIKS:-nyudg}_$STEMPEL
UD=${LAV_KOPI_UD:-$HOME/.private/ny-udgave}
UDPAKKET=''; HALV=''
stop() { print -u2 -- "STOP $1: $2"; exit 1; }

ryd_op() {
  # Kun den mappe og den base, denne kørsel selv har lavet.
  [[ -z $UDPAKKET ]] || rm -rf -- "$UDPAKKET"
  [[ -z $HALV ]] || dropdb --if-exists "$HALV" 2> /dev/null || print -u2 "HUSK: den halve kopi $HALV ligger på maskinen og rummer oplysninger om nulevende"
}
trap ryd_op EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

DUMP=''
if (( $# == 2 )) && [[ $1 == --dump ]]; then DUMP=${2:A}
elif (( $# )); then print -u2 "Brug: zsh tools/ny-udgave/lav-kopi.zsh [--dump <fil>]"; exit 2; fi

# Kun en lokal socket: intet, der er sat i forvejen, må pege et andet sted hen.
for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z ${(P)v:-} ]] || stop LAVKOPI_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
[[ -z ${PGHOST:-} || ( $PGHOST == /* && $PGHOST != *,* ) ]] || stop LAVKOPI_IKKE_LOKAL "PGHOST skal være tom eller mappen med den lokale socket"
[[ ${PGDATABASE:-} != *[=/:]* ]] || stop LAVKOPI_IKKE_LOKAL "PGDATABASE er en forbindelsesstreng"
unset PGOPTIONS
export PGHOST=${PGHOST:-/tmp} PGDATABASE=postgres
mkdir -p "$UD"; chmod 700 "$UD"
P=(psql -X -q -At -v ON_ERROR_STOP=1)
FEJL=$UD/kopi-$STEMPEL.fejl.txt
vaert=$("${P[@]}" -c "SELECT 'x' || coalesce(host(inet_server_addr()), '')" 2> $FEJL) || stop LAVKOPI_FORBINDELSE "den lokale PostgreSQL svarer ikke i $PGHOST (udskrift $FEJL)"
[[ $vaert == x ]] || stop LAVKOPI_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"
[[ $("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')") == 4 ]] \
  || stop LAVKOPI_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt"
fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
(( fri >= FRI_MB )) || stop LAVKOPI_PLADS "der er $fri MB fri plads; kopien kræver mindst $FRI_MB MB"

if [[ -z $DUMP ]]; then
  frisk=$(zsh "$REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh" kraev-frisk) || stop LAVKOPI_IKKE_FRISK "tag først en ny sikkerhedskopi: zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi"
  fil=$(print -r -- "$frisk" | sed -n 's/^OK kopi_frisk: //p')
  [[ -n $fil ]] || stop LAVKOPI_IKKE_FRISK "sikkerhedskopien oplyser ikke sin fil"
  UDPAKKET=$HOME/daa-udpak-$STEMPEL
  [[ ! -e $UDPAKKET ]] || { UDPAKKET=''; stop LAVKOPI_UDPAK "mappen til udpakning findes allerede"; }
  zsh "$REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh" udpak "${fil:t}" "$UDPAKKET" > $UD/udpak-$STEMPEL.txt || stop LAVKOPI_UDPAK "kopien kunne ikke pakkes ud"
  print "OK udpak: ${fil:t}"
  DUMP=$UDPAKKET/db.dump
fi
[[ -f $DUMP && -r $DUMP ]] || stop LAVKOPI_DUMP "dumpfilen findes ikke"
[[ $DUMP != $REPO/* ]] || stop LAVKOPI_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
pg_restore -l "$DUMP" > /dev/null 2>> $FEJL || stop LAVKOPI_DUMP "filen kan ikke læses som et dump"

createdb "$BASE" 2>> $FEJL || stop LAVKOPI_BASE "basen kunne ikke oprettes (udskrift $FEJL)"
HALV=$BASE
export PGDATABASE=$BASE
# En fejl må ikke skrive data fra kopien i den lokale Postgres-log.  Gælder fra næste forbindelse.
for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
         log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
  "${P[@]}" -c "ALTER DATABASE $BASE SET ${g%%=*} = '${g#*=}'" 2>> $FEJL || stop LAVKOPI_LOG "logningen kunne ikke slås fra på kopien"
done
[[ $("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')") == panicpanicnone ]] \
  || stop LAVKOPI_LOG "logningen kunne ikke slås fra på kopien"
# Supabases egne skemaer giver altid fejl lokalt.  Det er kun en fejl, når den rører public eller private.
r=$UD/gendan-$STEMPEL.fejl.txt; rc=0
LC_ALL=C pg_restore --no-owner -d "$BASE" "$DUMP" > /dev/null 2> $r || rc=$?
(( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $r; } || stop LAVKOPI_GENDAN "pg_restore nåede ikke til ende (udskrift $r)"
! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' $r || stop LAVKOPI_GENDAN "en fejl rører public eller private (udskrift $r)"
"${P[@]}" -c ANALYZE > /dev/null 2>> $FEJL || stop LAVKOPI_BASE "ANALYZE blev ikke færdig (udskrift $FEJL)"
importer=$("${P[@]}" -c "SELECT count(*) FROM private.creation_import WHERE status IN ('skrevet', 'publiceret')" 2>> $FEJL) || stop LAVKOPI_GENDAN "importerne kan ikke tælles (udskrift $FEJL)"
HALV=''
print "OK kopi: $BASE (færdige importer i den: $importer)"
print "HUSK: kopien rummer oplysninger om nulevende.  Slet den, når prøven er færdig:  dropdb -h $PGHOST $BASE"
