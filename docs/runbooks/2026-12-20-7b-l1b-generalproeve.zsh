#!/usr/bin/env zsh
# Generalprøve for 7b L1b (Task 19): begge blokke i rækkefølge på en LOKAL kopi af prod. Runbook: 2026-12-20-7b-l1b-import-ddl.md.
#
#   zsh docs/runbooks/2026-12-20-7b-l1b-generalproeve.zsh <database> <udmappe>
#
# <database>  en lokal restore (frisk, uændret prod-kopi), på en lokal unix-socket. Blokkene COMMITTES i den; brug en ny kopi
#             til hver prøve.
# <udmappe>   privat mappe UDEN for checkoutet til de fulde udskrifter (oprettes 0700, filer 0600). Kun resuméet vises.
#
# Scriptet ændrer kun <database>. Det forbinder aldrig til prod: PGHOST skal være tom eller en socket-mappe, serveren skal svare
# over unix-socket, og prods projekt-id må ikke stå i miljøet. Det udtrækker blokkene fra checkoutet, som scriptet ligger i,
# og stopper, hvis blokkenes, før-filens, låserapportens eller målingens SHA-256 afviger fra de værdier, prod-scriptet
# (tools/7b-l1b-ddl/koer-blok.zsh) er bundet til.
#
# Trin: (1) ANALYZE (en restore har ingen planner-statistik), (2) før-målingen læsende, (3) PR 2's blok i én transaktion med
# før-målingen og låserapporten (som i prod), (4) verify-enheden import-rygrad-l1b, (5) PR 3's blok på samme måde, (6) før-
# målingen igen (tilstand efter), (7) verify-enhederne, (8) målingen af overgangene og vinduesopslaget på en opdigtet import
# (rulles tilbage). Resuméet har kun tider, tilstande, tællinger og OK-linjer.
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_RYGRAD=7cec394a3ec238fb0e5990472b6564113cae8330671595bbba32228d0100e1f3
SHA_FORTRYD=569834e81ce6d7c8a63fee70c0998318f97417ac768af79da0d0aaa8a15ef5bd
SHA_FOER=38819b259e3a13d1d0812dc0725aaa31c15bd1b209a58b10e9c669a4a79f97ec
SHA_LAASE=6090a21789bf2769fc7c7f1b25e52f03449456d48a32dbcddafd75bfdf5cf467
SHA_MAAL=13386cc61aedf578e03d48715475882ff237099c33b6a470495781cdd61640f9

stop() { print -u2 -- "STOP: $1"; exit 1; }

[[ $# -eq 2 ]] || { print -u2 "Brug: zsh 2026-12-20-7b-l1b-generalproeve.zsh <database> <udmappe>"; exit 2; }
DB=$1; UD=$2
[[ "$DB" =~ '^[A-Za-z_][A-Za-z0-9_]{0,62}$' ]] || stop "ugyldigt databasenavn"
REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql ]] || stop "scriptet ligger ikke i et checkout (fandt ikke $REPO/db-migrations.sql)"
UD=${UD:A}
[[ "$UD" != "$REPO" && "$UD" != "$REPO"/* ]] || stop "udmappen må ikke ligge i checkoutet"

# --- kun lokalt ---------------------------------------------------------------------------------------------------------
[[ "$(env)" != *$PROD_ID* ]] || stop "prods projekt-id står i miljøet; generalprøven kører kun lokalt"
for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop "$v er sat; kun en lokal socket er tilladt"; done
[[ -z "${PGHOST:-}" || "${PGHOST:-}" == /* ]] || stop "PGHOST skal være tom eller en socket-mappe (fik ${PGHOST})"
unset PGOPTIONS PGDATABASE
export PGAPPNAME=7b-l1b-generalproeve

F_FOER=$REPO/docs/runbooks/2026-12-20-7b-l1b-import-foer.sql
F_LAASE=$REPO/docs/runbooks/2026-12-20-7b-l1b-laase-rapport.sql
F_MAAL=$REPO/docs/runbooks/2026-12-20-7b-l1b-maaling.sql
F_VINDUE=$REPO/tests/sql/import-kontrol/vindue-explain.sql
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

mkdir -p "$UD" && chmod 700 "$UD"
T=$(mktemp -d "$UD/tmp.XXXXXX")
trap 'rm -rf "$T"' EXIT

# Udtræk præcis ét BEGIN/END-par fra checkoutets fil.
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop "${2#-- } findes ikke præcis én gang i ${1:t}"
}
udtraek $REPO/db-migrations.sql '-- BEGIN import-rygrad-l1b' '-- END import-rygrad-l1b' $T/rygrad.sql
udtraek $REPO/db-migrations.sql '-- BEGIN import-fortryd-l1b' '-- END import-fortryd-l1b' $T/fortryd.sql
[[ "$(sha $T/rygrad.sql)" == $SHA_RYGRAD ]] || stop "import-rygrad-l1b har sha256 $(sha $T/rygrad.sql), forventet $SHA_RYGRAD"
[[ "$(sha $T/fortryd.sql)" == $SHA_FORTRYD ]] || stop "import-fortryd-l1b har sha256 $(sha $T/fortryd.sql), forventet $SHA_FORTRYD"
[[ "$(sha $F_FOER)" == $SHA_FOER ]] || stop "før-filen har sha256 $(sha $F_FOER), forventet $SHA_FOER"
[[ "$(sha $F_LAASE)" == $SHA_LAASE ]] || stop "låserapporten har sha256 $(sha $F_LAASE), forventet $SHA_LAASE"
[[ "$(sha $F_MAAL)" == $SHA_MAAL ]] || stop "målingen har sha256 $(sha $F_MAAL), forventet $SHA_MAAL"
ENHEDER=(import-rygrad-l1b import-fortryd-l1b import-evidens-l1a creation-import-l0 kortredaktoer-602 steder-kontekst steder-navneform)
for e in $ENHEDER; do udtraek $REPO/db-verify.sql "-- BEGIN-VERIFY $e" "-- END-VERIFY $e" $T/v-$e.sql; done

P=(psql -X -v ON_ERROR_STOP=1 -d "$DB")
srv=$("${P[@]}" -At -c "SELECT coalesce(host(inet_server_addr()),'')") || stop "kan ikke forbinde til $DB"
[[ -z "$srv" ]] || stop "serveren svarer over TCP ($srv), ikke unix-socket"

typeset -a RES
res() { RES+=("$1"); print -- "$1"; }
ms_siden() { printf '%.0f' $(( (EPOCHREALTIME - $1) * 1000 )); }
# Sum og største enkeltsætning fra \timing-linjer (komma eller punktum som decimaltegn).
timing() { awk '/^[A-Za-z]+: [0-9]+[.,][0-9]+ ms/{v=$2; gsub(",",".",v); s+=v; if(v>m)m=v} END{printf "sum %.0f ms, største sætning %.0f ms", s, m}' "$1"; }

print "Generalprøve 7b L1b på $DB (checkout $(cd $REPO && git rev-parse --short HEAD)); udskrifter i $UD"

# (1) ANALYZE
t=$EPOCHREALTIME
"${P[@]}" -q -c 'ANALYZE' > $UD/01-analyze.txt 2>&1 || stop "ANALYZE fejlede"
res "ANALYZE: $(ms_siden $t) ms"

# (2) før-måling, læsende
foer() {
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -f $F_FOER > $1 2>&1 || { grep -E 'L1B_|ERROR' $1 >&2; stop "før-målingen fejlede (se $1)"; }
  grep -q "L1B_FOER_OK: tilstand $2" $1 || stop "før-målingen gav ikke tilstand $2 (se $1)"
  res "Før-måling: tilstand $2; $(grep -oE 'L1B_(GRAENSER|OPERATIONER|AABNE_BATCHES|IMPORTER|ANDRE_SESSIONER): .*' $1 | tr '\n' ' ')"
}
foer $UD/02-foer.txt foer
grep -E '^ (public|private)\.' $UD/02-foer.txt | sed 's/^/   /' || true

# (3)/(5) en blok som i prod: før-måling (forvent) + \timing + blok + låserapport i ÉN transaktion
blok() {
  local navn=$1 fil=$2 forvent=$3 ud=$4 t
  t=$EPOCHREALTIME
  if ! "${P[@]}" -1 -v forvent=$forvent -f $F_FOER -c '\timing on' -f $fil -f $F_LAASE > $ud 2>&1; then
    grep -E 'ERROR|L1B_' $ud >&2 || true
    stop "$navn fejlede og er rullet tilbage (se $ud)"
  fi
  grep -q L1B_LAASE_RAPPORT_OK $ud || stop "$navn: låserapporten mangler"
  res "$navn: $(ms_siden $t) ms i alt (før-måling + blok + rapport); blokkens sætninger: $(timing $ud)"
  res "$navn låse til COMMIT: $(awk -F'|' '$1 ~ /Lock *$/{gsub(/ /,"",$1); gsub(/ /,"",$2); printf "%s=%s ", $1, $2}' $ud)"
  res "$navn andre låse til COMMIT: $(awk -F'|' '$2 ~ /Lock *$/ && $1 !~ /Lock/{gsub(/ /,"",$1); gsub(/ /,"",$2); gsub(/ /,"",$3); printf "%s/%s=%s ", $1, $2, $3}' $ud)"
  awk -F'|' '$1 ~ /Lock *$/ && $1 !~ /AccessShareLock/{gsub(/^ +| +$/,"",$1); gsub(/^ +| +$/,"",$3); print $1 " på: " $3}' $ud \
    | while read -r l; do res "$navn $l"; done
}
enhed() {
  local e=$1 ud=$UD/v-$1.txt
  if "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -f $T/v-$e.sql > $ud 2>&1 && grep -q "OK: $e" $ud; then
    res "Verify $e: OK"
  else
    res "Verify $e: FEJL — $(grep -m1 -oE '(VERIFY_FAILED|FEJL|ERROR).*' $ud | cut -c1-200)"
    return 1
  fi
}

blok 'PR 2 (import-rygrad-l1b)' $T/rygrad.sql foer $UD/03-rygrad.txt
enhed import-rygrad-l1b || stop "import-rygrad-l1b er rød efter PR 2's blok"
blok 'PR 3 (import-fortryd-l1b)' $T/fortryd.sql mellem $UD/05-fortryd.txt
foer $UD/06-efter.txt efter

# (7) verify-enhederne (hver i sin læsende transaktion)
fejl=0
for e in $ENHEDER; do enhed $e || fejl=1; done

# (8) målinger på en opdigtet import (rulles tilbage)
t=$EPOCHREALTIME
if "${P[@]}" -f $F_MAAL > $UD/08-maaling.txt 2>&1 && grep -q L1B_MAAL_OK $UD/08-maaling.txt; then
  grep -oE 'L1B_MAAL [^$]*' $UD/08-maaling.txt | while read -r l; do res "  $l"; done
else
  res "Måling af overgange: FEJLEDE — $(grep -m1 -oE 'ERROR.*' $UD/08-maaling.txt | cut -c1-200) (se $UD/08-maaling.txt)"
  fejl=1
fi
if (cd $REPO/tests/sql/import-kontrol && "${P[@]}" -f vindue-explain.sql) > $UD/09-vindue-explain.txt 2>&1; then
  grep -oE '(import_vindue_vurder|\(i\)|\(ii\)|change_event:|nedre grænse|grænser).*' $UD/09-vindue-explain.txt | while read -r l; do res "  vindue: $l"; done
  grep -oE 'PLAN2?: .*' $UD/09-vindue-explain.txt | head -40 | while read -r l; do res "    $l"; done
else
  res "Vinduets EXPLAIN: FEJLEDE — $(grep -m1 -oE 'ERROR.*' $UD/09-vindue-explain.txt | cut -c1-200)"
  fejl=1
fi
res "Målinger i alt: $(ms_siden $t) ms"

{ print "Generalprøve 7b L1b — resumé (ingen persondata)"; print -l -- $RES; } > $UD/00-resume.txt
if (( fejl )); then print -u2 "GENERALPROEVE_FEJL: se ovenfor og $UD"; exit 1; fi
print "GENERALPROEVE_OK: begge blokke lagt på $DB; resumé i $UD/00-resume.txt"
