#!/usr/bin/env zsh
# Sæt det køn, der er læst i bøgerne, og derefter ægtefællernes (issue #1012).  To ændringssæt i én transaktion.
#
#   zsh tools/koen/koer.zsh <liste.json> [<liste.json> …]                    PRØVE: hele ændringen i prod, rullet tilbage igen
#   zsh tools/koen/koer.zsh <liste.json> [<liste.json> …] --jeg-mener-det    ændringen gemmes; kræver en frisk sikkerhedskopi
#
# Listerne er koen/*-saettes.json i det private kilderepo.  Et køn, der står i databasen, ændres aldrig, og nulevende sættes aldrig.
# Forbindelsen: SUPABASE_* i ~/.Renviron (udskrives aldrig), certifikatet kontrolleres.
# Test: KOEN_TEST=1 bruger PG*-miljøet mod en lokal unix-socket og springer sikkerhedskopien over.
set -euo pipefail
PROD_ID=xjnvdhajfyrcytatnzos
HER=${0:A:h}; REPO=${HER:h:h}
stop() { print -u2 -- "STOP: $1"; exit 1; }

SLUTNING=ROLLBACK
if [[ ${@[-1]:-} == --jeg-mener-det ]]; then SLUTNING=COMMIT; shift -p; fi
(( $# )) || { print -u2 "Brug: zsh tools/koen/koer.zsh <liste.json> [<liste.json> …] [--jeg-mener-det]"; exit 2; }
for f in "$@"; do [[ -f $f ]] || stop "kan ikke finde filen $f"; done
LISTE="[$(cat -- "$1")"; for f in "${@:2}"; do LISTE+=",$(cat -- "$f")"; done; LISTE+="]"

if [[ ${KOEN_TEST:-} == 1 ]]; then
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
psql -X -q -v ON_ERROR_STOP=1 -v liste="$LISTE" -c BEGIN -f "$HER/saet.sql" -f "$HER/aegtefaeller.sql" -f "$HER/efter.sql" -c $SLUTNING \
  || stop "ikke gennemført, se fejlen ovenfor. Før COMMIT er intet gemt. Kør prøven igen, hvis forbindelsen blev afbrudt: har alle nu »har_samme_koen«, blev ændringen gemt"
if [[ $SLUTNING == COMMIT ]]; then print "GEMT i databasen"; else print "PRØVE: rullet tilbage, intet er gemt"; fi
