#!/usr/bin/env zsh
# Kører dataauditten mod prod, kun læsning (READ ONLY-transaktioner; se audit.py). Køres af projektejeren efter hver import:
#   tools/dataaudit/audit.zsh [--kun K1-01,…]
# Forbindelse fra SUPABASE_* i ~/.Renviron (udskrives aldrig). Fund skrives til ~/.private/dataaudit/<tid>/ (kun afdøde).
set -euo pipefail
setopt NO_XTRACE
while IFS='=' read -r k v; do
  v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
  case $k in
    SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
    SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
  esac
done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
: ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
[[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || { echo "STOP: SUPABASE_HOST/USER/PASSWORD mangler" >&2; exit 2; }
umask 077
# Seneste fuldførte kørsel (med oversigt.json) er sammenligningsgrundlag for kandidatlisterne.
FORRIGE=(~/.private/dataaudit/*/oversigt.json(N)); ARG=()
(( $#FORRIGE )) && ARG=(--forrige "${FORRIGE[-1]:h}")
UD=~/.private/dataaudit/$(date -u +%Y%m%d%H%M%SZ)
python3 "${0:A:h}/audit.py" --ud "$UD" "${ARG[@]}" "$@" && rc=0 || rc=$?
echo "Fund: $UD"
exit $rc
