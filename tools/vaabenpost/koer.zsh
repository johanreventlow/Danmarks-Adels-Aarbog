#!/usr/bin/env zsh
# Giv en slægt en tom våbenpost, så dens våben kan lægges op i Redaktionen (der er ingen knap til at oprette posten).
#
#   zsh tools/vaabenpost/koer.zsh <slug>                    PRØVE: hele ændringen i prod, rullet tilbage igen
#   zsh tools/vaabenpost/koer.zsh <slug> --jeg-mener-det    ændringen gemmes; kræver en frisk sikkerhedskopi
#
# Forbindelsen: SUPABASE_* i ~/.Renviron (udskrives aldrig), certifikatet kontrolleres.
# Test: VAABENPOST_TEST=1 bruger PG*-miljøet mod en lokal unix-socket og springer sikkerhedskopien over.
set -euo pipefail
PROD_ID=xjnvdhajfyrcytatnzos
HER=${0:A:h}; REPO=${HER:h:h}
stop() { print -u2 -- "STOP: $1"; exit 1; }

SLUTNING=ROLLBACK
case "$#:${2:-}" in
  1:) ;;
  2:--jeg-mener-det) SLUTNING=COMMIT ;;
  *) print -u2 "Brug: zsh tools/vaabenpost/koer.zsh <slug> [--jeg-mener-det]"; exit 2 ;;
esac
SLUG=$1

if [[ ${VAABENPOST_TEST:-} == 1 ]]; then
  [[ ${PGHOST:-} == /* && -n ${PGDATABASE:-} ]] || stop "testtilstand kræver PGHOST som socket-mappe og PGDATABASE"
else
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    export PG${k#SUPABASE_}=$v
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD)=' ~/.Renviron)
  export PGDATABASE=postgres PGSSLMODE=verify-full PGSSLROOTCERT=$REPO/tools/sikkerhedskopi/supabase-ca.crt PGCONNECT_TIMEOUT=20
  [[ "${PGUSER:-}${PGHOST:-}" == *$PROD_ID* ]] || stop "forbindelsen nævner ikke prods projekt-id; intet kørt"
  if [[ $SLUTNING == COMMIT ]]; then
    zsh "$REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh" kraev-frisk || stop "tag en frisk kopi først; intet er ændret i prod"
  fi
fi

# Fejler noget før COMMIT, er intet gemt.
psql -X -q -At -v ON_ERROR_STOP=1 -v slug="$SLUG" -c BEGIN -f "$HER/opret.sql" -c $SLUTNING \
  || stop "ikke gennemført. Kør prøven igen: siger den VAABENPOST_FINDES_ALLEREDE, nåede ændringen at blive gemt"
if [[ $SLUTNING == COMMIT ]]; then print "GEMT i databasen"; else print "PRØVE: rullet tilbage, intet er gemt"; fi
