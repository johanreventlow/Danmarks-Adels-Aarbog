#!/usr/bin/env zsh
# Viser projektejeren, hvilke personsider etape 2c ændrer (#552). Læser kun, som gæst. Se README.md.
#   zsh tools/maal-redaktionens-oplysninger/koer.zsh
# Skærmen viser kun antal. Listen skrives til ~/.private/redaktionens-oplysninger/liste.html (0600).
# Adressen og den offentlige nøgle: VITE_SUPABASE_URL og VITE_SUPABASE_ANON_KEY, ellers hjemmesidens egne filer (udskrives aldrig).
# Test: OPLYSNINGER_TEST=<mappe> læser <mappe>/data.jsonl i stedet for at hente og skriver til <mappe>/ud; findes
# <mappe>/side/index.html, prøves også opslaget af adresse og nøgle på den. Testen bruger intet netværk.
set -euo pipefail
setopt NO_XTRACE
umask 077
stop() { print -u2 -- "STOP: $1"; exit 1; }
(( $# == 0 )) || stop "kommandoen tager ingen argumenter"
PROD=https://xjnvdhajfyrcytatnzos.supabase.co
HER=${0:A:h}
REPO=${HER:h:h}
TEST=${OPLYSNINGER_TEST:-}
if [[ -n $TEST ]]; then
  [[ $TEST == /* && -f $TEST/data.jsonl ]] || stop "testen kræver en absolut mappe med data.jsonl"
  UD=$TEST/ud
  SIDE=file://$TEST/side
  unset VITE_SUPABASE_URL VITE_SUPABASE_ANON_KEY
else
  UD=$HOME/.private/redaktionens-oplysninger
  SIDE=https://danmarks-adels-aarbog.vercel.app
fi
[[ -d $REPO/node_modules/vite ]] || stop "pakkerne mangler. Kør »npm ci« i $REPO"
mkdir -p "$UD"
chmod 700 "$UD"
LOG=$UD/fejl.txt
# en gammel liste må ikke forveksles med den nye
rm -f "$UD/liste.html" "$UD/antal.txt" "$LOG"
: > "$LOG"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/redaktionens-oplysninger.XXXXXX")
BARN=
# Datafilen slettes altid. Ved en afbrydelse stoppes programmet først, så det ikke skriver videre i mappen.
ryd() {
  if [[ -n $BARN ]]; then kill $BARN 2>/dev/null || true; wait $BARN 2>/dev/null || true; BARN=; fi
  rm -rf -- "$TMP"
}
trap ryd EXIT
for signal in INT:130 TERM:143 HUP:129; do
  trap "trap - EXIT; ryd; print -u2 -- 'STOP: afbrudt; intet er ændret'; exit ${signal#*:}" ${signal%:*}
done

# Præcis ét forskelligt fund på stdin, ellers fejl.
enkelt() {
  local fund
  fund=$(grep -oE -- "$1" | sort -u) || return 1
  [[ $fund != *$'\n'* ]] || return 1
  print -r -- "$fund"
}

# Adressen og nøglen står i de filer, enhver besøgendes browser henter.
find_adgang() {
  local fil
  curl -fsS --max-time 30 "$SIDE/index.html" > "$TMP/index.html" 2>> "$LOG" || return 1
  for fil in ${(f)"$(grep -oE '/assets/[A-Za-z0-9_.-]+\.js' "$TMP/index.html" | sort -u)"}; do
    curl -fsS --max-time 60 "$SIDE$fil" >> "$TMP/side.js" 2>> "$LOG" || return 1
  done
  [[ -s $TMP/side.js ]] || return 1
  VITE_SUPABASE_URL=$(enkelt 'https://[a-z0-9]{20}\.supabase\.co' < "$TMP/side.js") || return 1
  VITE_SUPABASE_ANON_KEY=$(enkelt 'sb_publishable_[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{20,}' < "$TMP/side.js") || return 1
}
if [[ -z $TEST || -f $TEST/side/index.html ]]; then
  if [[ -z ${VITE_SUPABASE_URL:-} || -z ${VITE_SUPABASE_ANON_KEY:-} ]]; then
    find_adgang || stop "hjemmesidens adresse og offentlige nøgle kunne ikke findes (se $LOG)"
  fi
  [[ ${VITE_SUPABASE_URL%/} == $PROD ]] || stop "adressen er ikke hjemmesidens database"
  export VITE_SUPABASE_URL VITE_SUPABASE_ANON_KEY
fi

# Alt, programmerne skriver, går til fil: en fejltekst kan bære data.
# I baggrunden med wait, så en afbrydelse virker med det samme.
koer() {
  local kode=0
  VITE_MELLEMLAGER=$TMP/vite node "$HER/start.mjs" "$@" >> "$LOG" 2>&1 &
  BARN=$!
  wait $BARN || kode=$?
  BARN=
  return $kode
}

mkdir "$TMP/foer"
BASE=$(git -C "$REPO" merge-base origin/main HEAD 2>> "$LOG") || stop "den gamle version kunne ikke findes (se $LOG)"
{ git -C "$REPO" archive "$BASE" packages/core | tar -x -C "$TMP/foer"; } 2>> "$LOG" || stop "den gamle version kunne ikke pakkes ud (se $LOG)"

if [[ -n $TEST ]]; then
  cp "$TEST/data.jsonl" "$TMP/data.jsonl"
else
  print "Henter personsiderne som gæst. Det tager nogle minutter, og intet ændres."
  koer "$REPO/tools/maal-ensartede-datoer/maal.ts" --hent "$TMP/data.jsonl" || stop "siderne kunne ikke hentes; intet er ændret (fejlen står i $LOG)"
fi

kode=0
koer "$HER/maal.ts" --sammenlign "$TMP/data.jsonl" --foer "$TMP/foer" --ud "$UD" || kode=$?
[[ -s $UD/antal.txt && -s $UD/liste.html ]] || stop "sammenligningen fejlede (fejlen står i $LOG)"
cat "$UD/antal.txt"
if (( kode == 0 )); then rm -f "$LOG"; fi
print "Åbn listen med:"
print -r -- "open ${(q-)UD}/liste.html"
exit $kode
