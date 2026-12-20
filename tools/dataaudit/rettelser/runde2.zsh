#!/usr/bin/env zsh
# Fem rettelser og seks nye oplysninger, runde 2 efter dataauditten 2026-12-20. Kørt i prod 2026-12-20; kun --fortryd er relevant nu. SQL: docs/runbooks/2026-12-20-dataaudit-runde2.sql.
# Præcis ét flag:
#   --backup        pg_dump -Fc til ~/.private/dataaudit-runde2/ (chmod 600) + sha256
#   --proeve        kørslen + fortryd-test i én transaktion, som rulles tilbage; skal ende med PROEVE_OK
#   --jeg-mener-det kørslen med COMMIT; kræver en backup fra de seneste 24 timer; udskriften gemmes ved backuppen
#   --fortryd       fortryder de 11 ændringssæt baglæns i én transaktion
# Forbindelse fra SUPABASE_* i ~/.Renviron (udskrives aldrig). Ingen `set -x`.
set -euo pipefail
setopt NO_XTRACE
umask 077
HER=${0:A:h}; REPO=${HER:h:h:h}
typeset -A PIN
PIN=(
  $REPO/docs/runbooks/2026-12-20-dataaudit-runde2.sql 9a735d40c252bb2c722d5c911f706aa9667ea98b378e72b16e2c4c3398640d6f
  $REPO/docs/runbooks/2026-12-20-dataaudit-runde2-fortryd-test.sql 6fd44c99f5317355881d27073e8c005a1c74e53353423feb850f0e76822019d8
  $HER/runde2-fortryd.sql b4f03e1d0681f6d718305e82e09fcc3cb2f8620f6383b4614e3955b36adb6de3
)
SQL=$REPO/docs/runbooks/2026-12-20-dataaudit-runde2.sql
TEST=$REPO/docs/runbooks/2026-12-20-dataaudit-runde2-fortryd-test.sql
[[ $# -eq 1 ]] || { echo "Brug præcis ét flag: --backup | --proeve | --jeg-mener-det | --fortryd" >&2; exit 2; }
FLAG=$1
case $FLAG in --backup|--proeve|--jeg-mener-det|--fortryd) ;; *) echo "Ukendt flag: $FLAG" >&2; exit 2;; esac
for f in ${(k)PIN}; do
  [[ "$(shasum -a 256 "$f" | cut -d' ' -f1)" == "$PIN[$f]" ]] || { echo "STOP: ${f:t} er ændret siden godkendelsen" >&2; exit 1; }
done
while IFS='=' read -r k v; do
  v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
  case $k in
    SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
    SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
  esac
done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
: ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
[[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || { echo "STOP: SUPABASE_HOST/USER/PASSWORD mangler" >&2; exit 1; }
unset PGOPTIONS
P=(psql -X -q -v ON_ERROR_STOP=1)
UD=~/.private/dataaudit-runde2
mkdir -p $UD && chmod 700 $UD
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
case $FLAG in
  --backup)
    f=$UD/foer-runde2-$(date -u +%Y%m%d%H%M%SZ).dump
    pg_dump -Fc -f "$f.ufaerdig" && pg_restore -l "$f.ufaerdig" > /dev/null && mv "$f.ufaerdig" "$f" && chmod 600 "$f"
    shasum -a 256 "$f" > "$f.sha256"
    echo "BACKUP_OK: $f  $(wc -c < "$f" | tr -d ' ') B  sha256 $(cut -d' ' -f1 "$f.sha256")"
    ;;
  --proeve|--jeg-mener-det)
    if [[ $FLAG == --proeve ]]; then { cat "$SQL" "$TEST"; echo "ROLLBACK;"; } > "$tmp/k.sql"
    else
      [[ -n "$(find $UD -name '*.dump' -mmin -1440 | head -1)" ]] || { echo "STOP: ingen backup fra de seneste 24 timer; kør --backup" >&2; exit 1; }
      { cat "$SQL"; echo "COMMIT;"; } > "$tmp/k.sql"
    fi
    out=$("${P[@]}" -f "$tmp/k.sql" 2>&1) || { echo "$out"; echo "STOP: kørslen fejlede; kontrollér, at intet er gemt: SELECT count(*) FROM change_set WHERE summary LIKE 'dataaudit-20261220b:%'" >&2; exit 1; }
    echo "$out" | tail -n 14
    if [[ $FLAG == --proeve ]]; then
      echo "$out" | grep -q "FORTRYD_TEST_OK" || { echo "STOP: fortryd-testen gav ikke FORTRYD_TEST_OK" >&2; exit 1; }
      echo "PROEVE_OK: 11 ændringssæt og deres fortrydelse lykkedes, og alt er rullet tilbage"
    else
      f=$UD/udskrift-$(date -u +%Y%m%d%H%M%SZ).txt; echo "$out" > "$f"
      echo "KOERSEL_OK: 11 ændringssæt gemt. Udskrift: $f"
    fi
    ;;
  --fortryd) "${P[@]}" -f "$HER/runde2-fortryd.sql" 2>&1; echo "FORTRYD_OK";;
esac
