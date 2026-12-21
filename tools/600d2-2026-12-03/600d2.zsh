#!/usr/bin/env zsh
# #600 del 2, delvis (3/12): bløde orddelinger fjernes i 4 narrativer uden hændelser (247, 571 publicerede; 384, 478
# kladder) og i navnet på person 1819 (påstand 14764), via de almindelige redaktørskrivere.
# Ceremonien: docs/runbooks/2026-12-03-600-del2-orddeling.sql. Præcis ét flag, i denne rækkefølge:
#   --backup        pg_dump -Fc til ~/.private/600d2-2026-12-03/ (chmod 600) + sha256
#   --krydstjek     KUN LÆSNING: den ægte rensOrddeling (packages/core/src/orddeling.ts) på de 4 tekster giver præcis
#                   ceremoniens fastlåste md5'er; udskriver kun id + md5
#   --maal          KUN LÆSNING: forhåndsvagten (skal ende med »MÅL OK:«)
#   --anonfoer      KUN LÆSNING: gæstelæsningerne virker på dagens data (skal ende med »ANON OK:«, fase anonfoer)
#   --proeve        hele ceremonien, rullet tilbage (skal ende med »PRØVE OK:«)
#   --jeg-mener-det ceremonien med COMMIT (kræver backup, KRYDSTJEK_OK, ANON-FØR OK og PRØVE OK på samme SQL)
#   --anon          efter --jeg-mener-det: læserbevis som gæst (skal ende med »ANON OK:«)
# Fortryd: se ceremoniens hoved (red_fortryd_* med id'erne fra SKRIV-rapporten), ellers restore af backuppen.
# Forbindelse fra SUPABASE_HOST/PORT/USER/PASSWORD/DB/SSLMODE i ~/.Renviron (udskrives aldrig). Ingen `set -x`.
set -euo pipefail
setopt NO_XTRACE

REPO=/Users/johanreventlow/TypeScript/danmarksadelsaarbog/.claude/worktrees/feat-564-datograenser-web
SQL=$REPO/docs/runbooks/2026-12-03-600-del2-orddeling.sql
SQL_SHA=b900d9d816a9c70c927629fc4229b1745e1d074addddc915a64d68efb0ff3405
KRYDS=$REPO/tools/600d2-2026-12-03/krydstjek.mjs
ORDDELING=$REPO/packages/core/src/orddeling.ts

[[ $# -eq 1 ]] || { echo "Brug præcis ét flag: --backup | --krydstjek | --maal | --anonfoer | --proeve | --jeg-mener-det | --anon" >&2; exit 2; }
FLAG=$1
case $FLAG in --backup|--krydstjek|--maal|--anonfoer|--proeve|--jeg-mener-det|--anon) ;; *) echo "Ukendt flag: $FLAG" >&2; exit 2;; esac

sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
[[ "$(sha256 $SQL)" == "$SQL_SHA" ]] || { echo "STOP: ceremoniens sha256 er $(sha256 $SQL), forventet $SQL_SHA" >&2; exit 1; }

while IFS='=' read -r k v; do
  [[ "$k" == SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE) ]] || continue
  v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
  case $k in
    SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
    SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
  esac
done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
: ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
[[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || { echo "STOP: SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron" >&2; exit 1; }
unset PGOPTIONS
echo "Forbindelse: $PGUSER @ $PGHOST:${PGPORT:-5432}/$PGDATABASE (sslmode=$PGSSLMODE) · SQL-sha OK · flag $FLAG"

UD=~/.private/600d2-2026-12-03
mkdir -p $UD && chmod 700 $UD
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# Kører et trin; MÅL, PRØVE og ANON slutter med en fejl, der bærer »<forventet>«, SKRIV med exit 0.
koer() {
  local trin=$1 forventet=$2 out rc=0
  out=$(psql -X -At -v ON_ERROR_STOP=1 -v trin=$trin -f "$SQL" 2>&1) || rc=$?
  local f=$UD/udskrift-$trin-$(date -u +%Y%m%d%H%M%SZ).txt; echo "$out" > "$f"; chmod 600 "$f"
  if [[ $trin == skriv ]]; then
    [[ $rc -eq 0 ]] || { echo "$out" | grep -E 'O600_|ERROR' | head -5 || true; echo "STOP: SKRIV fejlede — intet er gemt (udskrift: $f)" >&2; exit 1; }
    echo "$out" | tail -1
  else
    echo "$out" | grep -oE "$forventet.*" | head -1 | grep -q . \
      || { echo "$out" | grep -E 'O600_|ERROR' | head -5 || true; echo "STOP: trinnet sluttede ikke med »$forventet« (udskrift: $f)" >&2; exit 1; }
    echo "$out" | grep -oE "$forventet.*" | head -1
  fi
}

case $FLAG in
  --backup)
    f=$UD/daa-prod-$(date -u +%Y%m%d%H%M%SZ)-foer-600d2.dump
    pg_dump -Fc -f "$f" && chmod 600 "$f"
    echo "BACKUP_OK: $f  $(stat -f %z "$f") B  sha256 $(sha256 "$f")"
    ;;
  --krydstjek)
    psql -X -At -v ON_ERROR_STOP=1 -F $'\t' \
      -c "SELECT id, translate(encode(convert_to(tekst,'UTF8'),'base64'), E'\n', '') FROM public.narrative WHERE id IN (247,571,384,478) ORDER BY id" \
      > $tmp/tekster.tsv
    node --experimental-strip-types --no-warnings $KRYDS $tmp/tekster.tsv $ORDDELING
    echo "$SQL_SHA" > $UD/krydstjek-ok && chmod 600 $UD/krydstjek-ok
    ;;
  --maal)
    koer maal 'MÅL OK:'
    ;;
  --anonfoer)
    koer anonfoer 'ANON OK:'
    echo "$SQL_SHA" > $UD/anonfoer-ok && chmod 600 $UD/anonfoer-ok
    ;;
  --proeve)
    ls $UD/*-foer-600d2.dump >/dev/null 2>&1 || { echo "STOP: ingen backup endnu — kør --backup først" >&2; exit 1; }
    [[ -f $UD/krydstjek-ok && "$(cat $UD/krydstjek-ok)" == "$SQL_SHA" ]] || { echo "STOP: kør --krydstjek først" >&2; exit 1; }
    koer proeve 'PRØVE OK:'
    echo "$SQL_SHA" > $UD/proeve-ok && chmod 600 $UD/proeve-ok
    echo "PROEVE_OK — alt er rullet tilbage"
    ;;
  --jeg-mener-det)
    [[ -f $UD/proeve-ok && "$(cat $UD/proeve-ok)" == "$SQL_SHA" ]] || { echo "STOP: ingen PRØVE OK på denne SQL" >&2; exit 1; }
    [[ -f $UD/anonfoer-ok && "$(cat $UD/anonfoer-ok)" == "$SQL_SHA" ]] || { echo "STOP: kør --anonfoer først" >&2; exit 1; }
    koer skriv ''
    echo "DEPLOY_OK: #600 del 2 (delvis) kørt i prod. Kør nu --anon."
    ;;
  --anon)
    koer anon 'ANON OK:'
    ;;
esac
