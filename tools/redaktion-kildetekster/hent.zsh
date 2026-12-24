#!/usr/bin/env zsh
# Henter listen over kildetekster til projektejerens gennemsyn (#552, etape 2c). Læser kun. Se README.md.
#   zsh tools/redaktion-kildetekster/hent.zsh
# Skærmen viser kun et antal. Listen skrives til ~/.private/redaktion-kildetekster/kildetekster.html (0600).
# Forbindelsen: SUPABASE_* i ~/.Renviron (udskrives aldrig). Test: KILDETEKSTER_TEST=<mappe> bruger PG*-miljøet mod en lokal socket.
set -euo pipefail
setopt NO_XTRACE
umask 077
stop() { print -u2 -- "STOP: $1"; exit 1; }
(( $# == 0 )) || stop "kommandoen tager ingen argumenter"
PROD_ID=xjnvdhajfyrcytatnzos
SQL=${0:A:h}/hent.sql
if [[ -n ${KILDETEKSTER_TEST:-} ]]; then
  [[ ${PGHOST:-} == /* && -n ${PGDATABASE:-} && -z ${PGHOSTADDR:-} && -z ${PGSERVICE:-} ]] || stop "testen kræver PGHOST som lokal socket-mappe og PGDATABASE"
  UD=$KILDETEKSTER_TEST
else
  UD=$HOME/.private/redaktion-kildetekster
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
  [[ "${PGUSER:-}${PGHOST:-}" == *$PROD_ID* ]] || stop "forbindelsen nævner ikke prods projekt-id"
fi
export PGCONNECT_TIMEOUT=20 PGCLIENTENCODING=UTF8
mkdir -p "$UD"
FIL=$UD/kildetekster.html
{
  print '<!doctype html><html lang="da"><meta charset="utf-8"><title>Kildetekster til gennemsyn</title>'
  print '<style>body{font:16px system-ui;margin:2em}td,th{padding:.4em .8em;text-align:left;vertical-align:top}table{border-collapse:collapse}</style>'
  print '<h1>Kildetekster til gennemsyn</h1><p>Må ikke deles. Kan nævne nulevende.</p>'
  # en fejltekst kan bære data; derfor til fil
  psql -X -q -H -P footer=off -f "$SQL" 2> "$UD/fejl.txt" || stop "listen kunne ikke hentes; intet er ændret (fejlen står i $UD/fejl.txt)"
} > "$FIL"
rm -f "$UD/fejl.txt"
print "OK: $(( $(grep -c '<tr' "$FIL") - 1 )) forskellige kildetekster. Åbn listen med:"
print -r -- "open $FIL"
