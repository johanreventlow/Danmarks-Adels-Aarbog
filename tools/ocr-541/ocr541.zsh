#!/usr/bin/env zsh
# #541 rest (2/12): OCR-rettelse »Dillev« → »Ditlev« i tre 1939-navnepåstande. Præcis ét flag:
#   --backup        pg_dump -Fc til ~/.private/ocr-541/ (chmod 600) + sha256
#   --proeve        hele kørslen + fortryd-test i én transaktion, som rulles tilbage (intet gemmes); skal ende med PROEVE_OK
#   --jeg-mener-det hele kørslen i én transaktion med COMMIT; udskriften gemmes i ~/.private/ocr-541/
#   --fortryd       fortryder kørslens ændringssæt (summary »ocr-541: …«) baglæns i én transaktion
# Kør fra repo-roden (eller hvor som helst): SQL-filerne findes relativt til dette script og pinnes på sha256.
# Forbindelse fra SUPABASE_HOST/PORT/USER/PASSWORD/DB/SSLMODE i ~/.Renviron (udskrives aldrig). Ingen `set -x`.
set -euo pipefail
setopt NO_XTRACE

ROD=${0:A:h:h:h}
SQL=$ROD/docs/runbooks/2026-12-02-ocr-ditlev-541.sql
SQL_SHA=5096f333aea68f0702db718331d660f4c1e71c9c606b9e1eb83466ce236d5092
FORTRYD=$ROD/docs/runbooks/2026-12-02-ocr-ditlev-541-fortryd-test.sql
FORTRYD_SHA=2df14bf50100d5cc99ee4903ac3d5d3f1c163cd9c5ef2cb96b5cce63431e387f
ANTAL=3

[[ $# -eq 1 ]] || { echo "Brug præcis ét flag: --backup | --proeve | --jeg-mener-det | --fortryd" >&2; exit 2; }
FLAG=$1
case $FLAG in --backup|--proeve|--jeg-mener-det|--fortryd) ;; *) echo "Ukendt flag: $FLAG" >&2; exit 2;; esac

sha=$(shasum -a 256 "$SQL" | cut -d' ' -f1)
[[ "$sha" == "$SQL_SHA" ]] || { echo "STOP: kørslens sha256 er $sha, forventet $SQL_SHA" >&2; exit 1; }
fsha=$(shasum -a 256 "$FORTRYD" | cut -d' ' -f1)
[[ "$fsha" == "$FORTRYD_SHA" ]] || { echo "STOP: fortryd-testens sha256 er $fsha, forventet $FORTRYD_SHA" >&2; exit 1; }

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
echo "Forbindelse: $PGUSER @ $PGHOST:${PGPORT:-5432}/$PGDATABASE (sslmode=$PGSSLMODE) · kørsel-sha OK · flag $FLAG"

UD=~/.private/ocr-541
mkdir -p $UD && chmod 700 $UD
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

case $FLAG in
  --backup)
    f=$UD/daa-prod-$(date -u +%Y%m%d%H%M%SZ)-foer-ocr-541.dump
    pg_dump -Fc -f "$f" && chmod 600 "$f"
    echo "BACKUP_OK: $f  $(stat -f %z "$f") B  sha256 $(shasum -a 256 "$f" | cut -d' ' -f1)"
    ;;
  --proeve|--jeg-mener-det)
    slut=ROLLBACK; [[ $FLAG == --jeg-mener-det ]] && slut=COMMIT
    if [[ $FLAG == --proeve ]]; then { cat "$SQL"; cat "$FORTRYD"; echo "$slut;"; } > "$tmp/k.sql"
    else { cat "$SQL"; echo "$slut;"; } > "$tmp/k.sql"; fi
    out=$("${P[@]}" -f "$tmp/k.sql" 2>&1) || { echo "$out"; echo "STOP: kørslen fejlede — intet er gemt (transaktionen er rullet tilbage)" >&2; exit 1; }
    n=$(echo "$out" | grep -cE '^ +[0-9]+ \| +[0-9]+ \| +[0-9]+ \| +[0-9]+ \|' || true)
    echo "$out" | tail -n 15
    [[ "$n" -eq $ANTAL ]] || { echo "STOP: $n resultatlinjer, forventet $ANTAL" >&2; exit 1; }
    if [[ $FLAG == --proeve ]]; then
      echo "$out" | grep -q "FORTRYD_TEST_OK" || { echo "STOP: fortryd-testen gav ikke FORTRYD_TEST_OK" >&2; exit 1; }
      echo "PROEVE_OK: alle $ANTAL rettelser og deres fortrydelse lykkedes i prøven, og alt er rullet tilbage"
    else
      f=$UD/udskrift-$(date -u +%Y%m%d%H%M%SZ).txt; echo "$out" > "$f"; chmod 600 "$f"
      echo "DEPLOY_OK: $ANTAL rettelser gemt i prod. Udskrift: $f"
    fi
    ;;
  --fortryd)
    cat > "$tmp/f.sql" <<'EOF'
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
DO $f$
DECLARE v_id bigint; v_n int := 0;
BEGIN
  FOR v_id IN SELECT cs.id FROM public.change_set cs
               WHERE cs.summary LIKE 'ocr-541:%'
                 AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)
               ORDER BY cs.id DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_id, false);
    RESET ROLE;
    v_n := v_n + 1;
  END LOOP;
  RAISE NOTICE 'FORTRUDT: % ændringssæt', v_n;
END $f$;
COMMIT;
EOF
    "${P[@]}" -f "$tmp/f.sql" 2>&1
    echo "FORTRYD_KOERT"
    ;;
esac
