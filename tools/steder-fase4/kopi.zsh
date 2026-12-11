#!/usr/bin/env zsh
# Steder fase 4 (#602): kør psql mod en KOPI af prod (generalprøve, fortryd-prøve, anon-tjek) uden risiko for at ramme prod.
#
#   PGHOST=<lokal socket> PGDATABASE=<kopi> zsh kopi.zsh <udskriftsnavn> <psql-argumenter…>
#
# Forbindelsen skal navngives eksplicit (PGHOST og PGDATABASE). Scriptet afviser, hvis PGHOST/PGUSER indeholder prods
# projekt-id, og hvis serveren ikke er lokal (inet_server_addr() skal være NULL eller loopback). Derefter køres
# `psql -X -At -1 -v ON_ERROR_STOP=1 <argumenter>` med udskriften DIREKTE i en privat fil (~/.private/steder-fase4/<navn>,
# 0600, overskrives aldrig). Intet af udskriften vises; læs bevislinjen med `tail -1 <fil>`.
set -euo pipefail
setopt NO_XTRACE
umask 077
PROD_ID=xjnvdhajfyrcytatnzos
stop() { print -u2 -- "STOP: $1"; exit 1; }
[[ $# -ge 2 ]] || { print -u2 "Brug: PGHOST=… PGDATABASE=… zsh kopi.zsh <udskriftsnavn> <psql-argumenter…>"; exit 2; }
NAVN=$1; shift
[[ "$NAVN" != */* && "$NAVN" != .* ]] || stop "udskriftsnavnet må ikke indeholde sti"
unset PGHOSTADDR PGSERVICE PGSERVICEFILE
# Kun -c/-f/-v med en værdi i næste argument; ingen forbindelsesargumenter (-h/-p/-U/-d, conninfo, URI) og ingen
# psql-metakommandoer i -c (en backslash-kommando som \c ville skifte forbindelse).
args=("$@")
i=1
while (( i <= ${#args} )); do
  case ${args[i]} in
    -c|-f|-v)
      (( i < ${#args} )) || stop "${args[i]} mangler sin værdi"
      if [[ ${args[i]} == -c && ${args[i+1]} == *'\'* ]]; then stop "-c må ikke indeholde metakommandoer (backslash)"; fi
      if [[ ${args[i]} == -f && -f ${args[i+1]} ]] && grep -qE '^[[:space:]]*\\' "${args[i+1]}"; then
        stop "-f-filen ${args[i+1]} indeholder en psql-metakommando (linje med backslash)"
      fi
      i=$(( i + 2 ));;
    *) stop "argumentet ${args[i]} er ikke tilladt (kun -c, -f og -v med værdi; ingen forbindelsesargumenter)";;
  esac
done
[[ -n "${PGHOST:-}" && -n "${PGDATABASE:-}" ]] || stop "PGHOST og PGDATABASE skal være sat eksplicit"
[[ "${PGHOST}${PGUSER:-}" != *$PROD_ID* ]] || stop "PGHOST/PGUSER indeholder prods projekt-id; dette script er kun til kopier"
if [[ "${STEDER_FASE4_PROD_TEST:-}" == 1 && -n "${STEDER_FASE4_PRIVAT_ROD:-}" ]]; then ROD=$STEDER_FASE4_PRIVAT_ROD; else ROD=$HOME/.private; fi
UD=$ROD/steder-fase4
mkdir -p "$UD" && chmod 700 "$UD"
# CI's postgres-service nås på localhost, men serverens adresse er docker-nettets: kun med STEDER_FASE4_PROD_TEST=1 OG
# STEDER_FASE4_CI_TCP=1 (sat alene i CI-trinnet) og en loopback-vært tillades en vilkårlig serveradresse.
CITCP=0
if [[ "${STEDER_FASE4_PROD_TEST:-}" == 1 && "${STEDER_FASE4_CI_TCP:-}" == 1 && "$PGHOST" == (localhost|127.0.0.1|::1) ]]; then CITCP=1; fi
addr=$(psql -X -At -v ON_ERROR_STOP=1 -c "SELECT coalesce(host(inet_server_addr()), 'socket')") || stop "forbindelsen fejlede"
(( CITCP )) || [[ "$addr" == (socket|127.0.0.1|::1) ]] || stop "serveren er ikke lokal ($addr); dette script er kun til lokale kopier"
OUT=$UD/$NAVN
set -o noclobber
rc=0
dbl=${PGDATABASE//\'/\'\'}
ADRVAGT="coalesce(host(inet_server_addr()), 'socket') NOT IN ('socket', '127.0.0.1', '::1') OR "
(( CITCP )) && ADRVAGT=''
VAGT="DO \$\$ BEGIN IF ${ADRVAGT}current_database() <> '$dbl' THEN RAISE EXCEPTION 'STEDER_FASE4_KOPI_IKKE_LOKAL'; END IF; END \$\$"
psql -X -q -At -1 -v ON_ERROR_STOP=1 -c "$VAGT" "$@" > "$OUT" 2>&1 || rc=$?
chmod 600 "$OUT"
print "Udskrift (privat): $OUT  (psql exit $rc)"
exit $rc
