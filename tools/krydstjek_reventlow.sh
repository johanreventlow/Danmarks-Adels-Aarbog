#!/bin/zsh
# Reventlow-regression for krydstjekket (7b L1b, PR 1, Task 2). LOKAL, kører ikke i CI.
#
# Mål: krydstjek_placering.krydstjek (samme funktion som 5c-1's tjek) over 5c-1's legacy-eksport skal give præcis de
# 11 afvigere, som 5c-1 lod stå (V-82..V-92). De er afgjort og placeret siden 2026-12-26 (#423 punkt 13,
# docs/database-historik.md §118), så på en kopi af prod fra efter den dato forventes på stdout:
#   placerede_population = 591, afviger_blandt_placerede = 11, afviger_blandt_uplacerede = 0,
#   afvigersaet_lig_uplacerede = false, uplacerede = 0 (kun bool og tal udskrives).
# På en ældre kopi: 580, 0, 11, true og 11.
# Desuden måles parkilden (foraeldre_par.udled_par) på kildens egen tekst mod de gamle par (genfundet/forkert/tvetydig).
#
# Brug:  tools/krydstjek_reventlow.sh <databasenavn> <ud-mappe> [<kilde-id>=1]
#   <databasenavn>  en LOKAL kopi (ikke prod); psql kører mod socket-kataloget /tmp (-h /tmp)
#   <ud-mappe>      findes allerede og ligger UDEN FOR repoet, fx ~/daa-krydstjek (filerne rummer record_keys)
#   <kilde-id>      source.id for den gamle Reventlow-kilde (standard 1)
#
# Skriver til <ud-mappe>: legacy.json (5c-1), placerede.json (records med placering), foraeldre_par_eksport.json
# (klausuler og S3-navne for hele kilden, undtagen nye import-records). Hver fil skrives først til en tempfil i
# ud-mappen (umask 077: aldrig læsbar for andre, heller ikke kortvarigt) og flyttes derefter på plads. Er et mål et
# symlink, afvises kørslen. Stdout: kun TAL og bools.
set -euo pipefail
umask 077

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

legacy="$ud/legacy.json"
placerede="$ud/placerede.json"
eksport="$ud/foraeldre_par_eksport.json"
for maal in "$legacy" "$placerede" "$eksport"; do
  if [[ -L "$maal" ]]; then
    echo "målet er et symlink, afvist: ${maal:t}" >&2
    exit 65
  fi
done

# eksporter <sql-fil> <mål> <psql-variabel>...: psql til en privat tempfil i ud-mappen, derefter mv på plads.
eksporter() {
  local sql="$1" maal="$2"
  shift 2
  local tmp
  tmp="$(mktemp "$ud/.${maal:t}.XXXXXX")"
  if ! psql -h /tmp -d "$db" -X -At -q -v ON_ERROR_STOP=1 "$@" -f "$scripts/$sql" > "$tmp"; then
    rm -f -- "$tmp"
    echo "psql fejlede: $sql" >&2
    exit 1
  fi
  if [[ -L "$maal" ]]; then
    rm -f -- "$tmp"
    echo "målet er et symlink, afvist: ${maal:t}" >&2
    exit 65
  fi
  mv -f -- "$tmp" "$maal"
}

eksporter fix_150_eksport.sql "$legacy" -v src="$kilde"
eksporter krydstjek_placerede_eksport.sql "$placerede" -v src="$kilde"
eksporter foraeldre_par_eksport.sql "$eksport" -v source_id="$kilde"

/usr/bin/env python3 "$scripts/krydstjek_placering.py" reventlow \
  --legacy "$legacy" --placerede "$placerede" --eksport "$eksport"
