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
[[ -n "${PGHOST:-}" && -n "${PGDATABASE:-}" ]] || stop "PGHOST og PGDATABASE skal være sat eksplicit"
[[ "${PGHOST}${PGUSER:-}" != *$PROD_ID* ]] || stop "PGHOST/PGUSER indeholder prods projekt-id; dette script er kun til kopier"
if [[ "${STEDER_FASE4_PROD_TEST:-}" == 1 && -n "${STEDER_FASE4_PRIVAT_ROD:-}" ]]; then ROD=$STEDER_FASE4_PRIVAT_ROD; else ROD=$HOME/.private; fi
UD=$ROD/steder-fase4
mkdir -p "$UD" && chmod 700 "$UD"
addr=$(psql -X -At -v ON_ERROR_STOP=1 -c "SELECT coalesce(host(inet_server_addr()), 'socket')") || stop "forbindelsen fejlede"
[[ "$addr" == (socket|127.0.0.1|::1) ]] || stop "serveren er ikke lokal ($addr); dette script er kun til lokale kopier"
OUT=$UD/$NAVN
set -o noclobber
rc=0
psql -X -At -1 -v ON_ERROR_STOP=1 "$@" > "$OUT" 2>&1 || rc=$?
chmod 600 "$OUT"
print "Udskrift (privat): $OUT  (psql exit $rc)"
exit $rc
