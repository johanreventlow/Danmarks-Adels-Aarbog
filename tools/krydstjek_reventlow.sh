#!/bin/zsh
# Reventlow-regression for krydstjekket (7b L1b, PR 1, Task 2). LOKAL, kører ikke i CI.
#
# Mål: krydstjek_placering.krydstjek (samme funktion som 5c-1's tjek) over 5c-1's legacy-eksport skal give præcis de
# 11 afvigere, som 5c-1 lod stå, og 0 af de 580 placerede (afviger_blandt_uplacerede = 11, afviger_blandt_placerede = 0).
# Desuden måles parkilden (foraeldre_par.udled_par) på kildens egen tekst mod de gamle par (genfundet/forkert/tvetydig).
#
# Brug:  tools/krydstjek_reventlow.sh <databasenavn> <ud-mappe> [<kilde-id>=1]
#   <databasenavn>  en LOKAL kopi (ikke prod); psql kører mod socket-kataloget /tmp (-h /tmp)
#   <ud-mappe>      findes allerede og ligger UDEN FOR repoet, fx ~/daa-krydstjek (filerne rummer record_keys)
#   <kilde-id>      source.id for den gamle Reventlow-kilde (standard 1)
#
# Skriver til <ud-mappe>: legacy.json (5c-1), placerede.json (records med placering), foraeldre_par_eksport.json
# (klausuler og S3-navne for hele kilden, undtagen nye import-records). Stdout: kun TAL.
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
    echo "ud-mappen skal ligge uden for repoet (filerne rummer personnøgler)" >&2
    exit 65
    ;;
esac
if [[ ! "$kilde" =~ '^[0-9]+$' ]]; then
  echo "kilde-id skal være et heltal" >&2
  exit 64
fi

umask 077

psql -h /tmp -d "$db" -X -At -q -v ON_ERROR_STOP=1 -v src="$kilde" \
  -f "$scripts/fix_150_eksport.sql" > "$ud/legacy.json"
psql -h /tmp -d "$db" -X -At -q -v ON_ERROR_STOP=1 -v src="$kilde" \
  -f "$scripts/krydstjek_placerede_eksport.sql" > "$ud/placerede.json"
psql -h /tmp -d "$db" -X -At -q -v ON_ERROR_STOP=1 -v source_id="$kilde" \
  -f "$scripts/foraeldre_par_eksport.sql" > "$ud/foraeldre_par_eksport.json"
chmod 600 "$ud/legacy.json" "$ud/placerede.json" "$ud/foraeldre_par_eksport.json"

/usr/bin/env python3 "$scripts/krydstjek_placering.py" reventlow \
  --legacy "$ud/legacy.json" --placerede "$ud/placerede.json" --eksport "$ud/foraeldre_par_eksport.json"
