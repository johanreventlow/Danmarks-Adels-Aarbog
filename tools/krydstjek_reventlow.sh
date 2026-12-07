#!/bin/zsh
# Reventlow-regression for krydstjekket (7b L1b, PR 1, Task 2). LOKAL, kører ikke i CI.
#
# Mål: krydstjek_placering.krydstjek (samme funktion som 5c-1's tjek) over 5c-1's legacy-eksport skal give præcis de
# 11 afvigere, som 5c-1 lod stå, og 0 af de 580 placerede. Valgfrit: parkilden (foraeldre_par.udled_par) på
# Reventlows egen tekst måles mod de gamle par (genfundet / forkert / tvetydig).
#
# Brug:  tools/krydstjek_reventlow.sh <databasenavn> <ud-mappe> [<kilde-id>=1]
#   <databasenavn>  en LOKAL kopi (ikke prod); psql kører mod socket-kataloget /tmp (-h /tmp)
#   <ud-mappe>      findes allerede, ligger UDEN FOR repoet (fx ~/.private/krydstjek); skrives med chmod 600
#   <kilde-id>      source.id for den gamle Reventlow-kilde (standard 1)
#
# Parkildemålingen kræver, at du selv har lagt <ud-mappe>/foraeldre_par_eksport.json (output fra
# foraeldre_par_eksport.sql for en import, der rummer Reventlows records og S3-navne); findes den ikke, springes
# målingen over. Scriptet skriver kun TAL på stdout; legacy-eksporten (med record_keys) ligger kun i <ud-mappe>.
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "brug: $0 <databasenavn> <ud-mappe> [<kilde-id>]" >&2
  exit 64
fi
db="$1"
ud="$2"
kilde="${3:-1}"

her="${0:A:h}"
rod="${her:h}"
scripts="$rod/.claude/skills/daa-extract/scripts"

if [[ ! -d "$ud" ]]; then
  echo "ud-mappen findes ikke: $ud" >&2
  exit 66
fi
case "${ud:A}" in
  "${rod:A}"|"${rod:A}"/*)
    echo "ud-mappen skal ligge uden for repoet (legacy-eksporten rummer personnøgler)" >&2
    exit 65
    ;;
esac
if [[ ! "$kilde" =~ '^[0-9]+$' ]]; then
  echo "kilde-id skal være et heltal" >&2
  exit 64
fi

umask 077
legacy="$ud/legacy.json"

psql -h /tmp -d "$db" -X -At -q -v ON_ERROR_STOP=1 -v src="$kilde" \
  -f "$scripts/fix_150_eksport.sql" > "$legacy"
chmod 600 "$legacy"

args=(reventlow --legacy "$legacy")
if [[ -f "$ud/foraeldre_par_eksport.json" ]]; then
  args+=(--eksport "$ud/foraeldre_par_eksport.json")
else
  echo "(parkildemåling springes over: $ud/foraeldre_par_eksport.json findes ikke)" >&2
fi

/usr/bin/env python3 "$scripts/krydstjek_placering.py" "${args[@]}"
