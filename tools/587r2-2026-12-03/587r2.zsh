#!/usr/bin/env zsh
# #587 runde 2 (3/12): Claus (935) får sin egen 1939-tekst (s. 499) som kladde via record_persona (§32's ceremoni,
# record_persona_ceremoni.sql, uændret fra main). Præcis ét flag:
#   --manifest      KUN LÆSNING: bygger manifestet (én post) + den foldede tekst til kortarket
#   --backup        pg_dump -Fc til ~/.private/587r2-2026-12-03/ (chmod 600) + sha256
#   --proeve        hele ceremonien med ROLLBACK i stedet for COMMIT (intet gemmes); skal ende med PROEVE_OK
#   --jeg-mener-det ceremonien med COMMIT (kræver en PROEVE_OK på samme manifest, svar og ceremoni)
# Ingen --fortryd: ceremoniens evidensrækker er append-only; fortrydelse = restore af backuppen (runbook §32).
# Forbindelse fra SUPABASE_HOST/PORT/USER/PASSWORD/DB/SSLMODE i ~/.Renviron (udskrives aldrig). Ingen `set -x`.
set -euo pipefail
setopt NO_XTRACE

REPO=/Users/johanreventlow/TypeScript/danmarksadelsaarbog/.claude/worktrees/feat-564-datograenser-web
MANSQL=$REPO/docs/runbooks/2026-12-03-587-runde2-manifest.sql
MANSQL_SHA=a3db1833f1328ed4fdf870c0098127773e89550171a7846208c86941a8db82ee
CER=$REPO/.claude/skills/daa-extract/scripts/record_persona_ceremoni.sql
CER_SHA=c4cb4fdf6dbbb3420ad1ed5115d4c9a24d37237e0bb117e96b90c2b5b416a947
# Fastlåses efter --manifest (manifestets indhold) og efter kortarket er bygget.
MANIFEST_SHA=9f2b275ea7e27a0279787866637c7bc33138f957c6390056e305860c2416a4af
KORTARK=/private/tmp/claude-501/-Users-johanreventlow-TypeScript-danmarksadelsaarbog--claude-worktrees-feat-564-datograenser-web/d5bb083c-141a-4b71-bfa9-9f442c147665/scratchpad/587r2/kortark-claus-935.html
KORTARK_SHA=ee85d61de1d3d90f45035b808ae8ac945cc2e625934dfd84b5721fd19ab173b4
SVAR_DL=~/Downloads/587r2-kort-svar.txt
SP=/private/tmp/claude-501/-Users-johanreventlow-TypeScript-danmarksadelsaarbog--claude-worktrees-feat-564-datograenser-web/d5bb083c-141a-4b71-bfa9-9f442c147665/scratchpad/587r2
PROFIL=daa-1939-publication-v1
PROFIL_SHA=dfca126f95f027eb787d8df629728f9d920193ecf9627032d0e7998763692e83
REGEL=header-1939-v1
KVIT='T_RP_OK personas=1 identiteter=1 placements=1 medlemskab=1 kladder=1'

[[ $# -eq 1 ]] || { echo "Brug præcis ét flag: --manifest | --backup | --proeve | --jeg-mener-det" >&2; exit 2; }
FLAG=$1
case $FLAG in --manifest|--backup|--proeve|--jeg-mener-det) ;; *) echo "Ukendt flag: $FLAG" >&2; exit 2;; esac

sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
[[ "$(sha256 $MANSQL)" == "$MANSQL_SHA" ]] || { echo "STOP: manifest-SQL'ens sha256 er $(sha256 $MANSQL), forventet $MANSQL_SHA" >&2; exit 1; }
[[ "$(sha256 $CER)" == "$CER_SHA" ]] || { echo "STOP: ceremoniens sha256 er $(sha256 $CER), forventet $CER_SHA" >&2; exit 1; }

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
P=(psql -X -q -v ON_ERROR_STOP=1)
echo "Forbindelse: $PGUSER @ $PGHOST:${PGPORT:-5432}/$PGDATABASE (sslmode=$PGSSLMODE) · SQL-sha OK · flag $FLAG"

UD=~/.private/587r2-2026-12-03
mkdir -p $UD && chmod 700 $UD
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

case $FLAG in
  --manifest)
    "${P[@]}" -v ud_manifest="$UD/kortmanifest.jsonl" -v ud_foldet="$UD/foldet.txt" -f "$MANSQL"
    chmod 600 $UD/kortmanifest.jsonl $UD/foldet.txt
    [[ $(grep -c . $UD/kortmanifest.jsonl) -eq 1 ]] || { echo "STOP: manifestet har ikke præcis én linje" >&2; exit 1; }
    # Kopi til kortarkets bygning (kun bogtekst om en person død 1353 og id'er; ingen levende).
    cp $UD/kortmanifest.jsonl $UD/foldet.txt $SP/
    echo "MANIFEST_OK: manifest sha256 $(sha256 $UD/kortmanifest.jsonl), foldet tekst $(wc -c < $UD/foldet.txt | tr -d ' ') B"
    ;;
  --backup)
    f=$UD/daa-prod-$(date -u +%Y%m%d%H%M%SZ)-foer-587r2.dump
    pg_dump -Fc -f "$f" && chmod 600 "$f"
    echo "BACKUP_OK: $f  $(stat -f %z "$f") B  sha256 $(sha256 "$f")"
    ;;
  --proeve|--jeg-mener-det)
    [[ -n "$MANIFEST_SHA" && -n "$KORTARK_SHA" ]] || { echo "STOP: manifest/kortark er ikke fastlåst i wrapperen endnu" >&2; exit 1; }
    [[ "$(sha256 $UD/kortmanifest.jsonl)" == "$MANIFEST_SHA" ]] || { echo "STOP: manifestet er ikke det fastlåste" >&2; exit 1; }
    [[ "$(sha256 $KORTARK)" == "$KORTARK_SHA" ]] || { echo "STOP: kortarket er ikke det fastlåste" >&2; exit 1; }
    ls $UD/*-foer-587r2.dump >/dev/null 2>&1 || { echo "STOP: ingen backup endnu — kør --backup først" >&2; exit 1; }
    if [[ $FLAG == --proeve ]]; then
      [[ -f $SVAR_DL ]] || { echo "STOP: $SVAR_DL findes ikke — gem svarfilen fra kortarket" >&2; exit 1; }
      cp $SVAR_DL $UD/kort-svar.txt && chmod 600 $UD/kort-svar.txt
    fi
    SVAR_SHA=$(sha256 $UD/kort-svar.txt)
    head -1 $UD/kort-svar.txt | grep -q "manifest_sha256=$MANIFEST_SHA" || { echo "STOP: svarfilen er ikke til dette manifest" >&2; exit 1; }
    BIND="$MANIFEST_SHA $SVAR_SHA $CER_SHA $KORTARK_SHA"
    if [[ $FLAG == --jeg-mener-det ]]; then
      [[ -f $UD/proeve-ok && "$(cat $UD/proeve-ok)" == "$BIND" ]] || { echo "STOP: ingen PROEVE_OK på dette manifest, svar og ceremoni" >&2; exit 1; }
    fi
    aktoer=$("${P[@]}" -At -c "SELECT id FROM public.profiles WHERE rolle='redaktion'")
    [[ $(echo "$aktoer" | grep -cE '^[0-9a-f-]{36}$') -eq 1 && $(echo "$aktoer" | grep -c .) -eq 1 ]] || { echo "STOP: ikke præcis én redaktionsprofil" >&2; exit 1; }
    aaben=$("${P[@]}" -At -c "SELECT count(*) FROM private.creation_import WHERE status IN ('forberedt','delvist skrevet')")
    [[ "$aaben" == 0 ]] || { echo "STOP: en 7b-import står åben ($aaben) — vent til den er lukket" >&2; exit 1; }
    if [[ $FLAG == --proeve ]]; then
      [[ $(grep -c '^COMMIT;$' $CER) -eq 1 ]] || { echo "STOP: ceremonien har ikke præcis én COMMIT-linje" >&2; exit 1; }
      sed 's/^COMMIT;$/ROLLBACK;/' $CER > $tmp/c.sql
      [[ $(grep -c '^ROLLBACK;$' $tmp/c.sql) -eq 1 && $(grep -c '^COMMIT;$' $tmp/c.sql) -eq 0 ]] || { echo "STOP: prøvekopien er forkert" >&2; exit 1; }
      CF=$tmp/c.sql
    else
      CF=$CER
    fi
    out=$(psql -X -At -v ON_ERROR_STOP=1 -v actor="$aktoer" -v src=3 -v profile_id=$PROFIL -v profile_sha=$PROFIL_SHA \
          -v header_rule_version=$REGEL -v manifest_path="$UD/kortmanifest.jsonl" -v manifest_sha=$MANIFEST_SHA \
          -v svar_path="$UD/kort-svar.txt" -v svar_sha=$SVAR_SHA -f "$CF" 2>&1) \
      || { echo "$out" | grep -E 'T_RP_|ERROR|FEJL' | head -5; echo "STOP: ceremonien fejlede — intet er gemt (rullet tilbage)" >&2; exit 1; }
    f=$UD/udskrift-${FLAG#--}-$(date -u +%Y%m%d%H%M%SZ).txt; echo "$out" > "$f"; chmod 600 "$f"
    echo "$out" | grep -qxF "$KVIT" || { echo "$out" | tail -5; echo "STOP: kvitteringen er ikke '$KVIT' (udskrift: $f)" >&2; exit 1; }
    if [[ $FLAG == --proeve ]]; then
      echo "$BIND" > $UD/proeve-ok && chmod 600 $UD/proeve-ok
      echo "PROEVE_OK: $KVIT — alt er rullet tilbage (svar sha256 $SVAR_SHA)"
    else
      echo "DEPLOY_OK: #587 runde 2 kørt i prod — Claus (935) har sin 1939-tekst som kladde. Udskrift: $f"
    fi
    ;;
esac
