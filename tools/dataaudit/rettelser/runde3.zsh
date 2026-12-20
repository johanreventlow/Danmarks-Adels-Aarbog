#!/usr/bin/env zsh
# Dataaudit runde 3: 1526's dødsår og person 6's hele biografi, med blokken biografi-forlaengelse. SQL: docs/runbooks/2026-12-20-dataaudit-runde3.sql.
# Præcis ét flag:
#   --backup        pg_dump -Fc til ~/.private/dataaudit-runde3/ (chmod 600) + sha256
#   --proeve        kørslen + fortryd-test i én transaktion, som rulles tilbage; skal ende med PROEVE_OK
#   --jeg-mener-det kørslen med COMMIT; kræver en backup fra de seneste 24 timer; udskriften gemmes ved backuppen
#   --fortryd       fortryder de to dataændringer i én transaktion (funktionerne bliver stående)
# Forbindelse fra SUPABASE_* i ~/.Renviron (udskrives aldrig). Ingen `set -x`.
set -euo pipefail
setopt NO_XTRACE
umask 077
HER=${0:A:h}; REPO=${HER:h:h:h}
typeset -A PIN
PIN=(
  $REPO/docs/runbooks/2026-12-20-dataaudit-runde3.sql e5f1e0cddca6a421018db8b32eac556d89d0c98c06adc2fe19bb413acd30e7dc
  $REPO/docs/runbooks/2026-12-20-dataaudit-runde3-fortryd-test.sql 3ab4c55780adc76588debd13f7572093e1fbe656200d31830946bbf16511200c
  $HER/runde3-fortryd.sql e2cc1c253b8b66df35d6dd3369e071707bbb4155d349a8f276dec05ab4efc273
)
SQL=$REPO/docs/runbooks/2026-12-20-dataaudit-runde3.sql
TEST=$REPO/docs/runbooks/2026-12-20-dataaudit-runde3-fortryd-test.sql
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
UD=~/.private/dataaudit-runde3
mkdir -p $UD && chmod 700 $UD
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# Databasedelen hentes ordret fra db-migrations.sql og sættes ind i runbooken.
BLOK_PIN=064094df01bf184b219490093b5e6f54dd49c3428e7add34325c8cb820a40304
awk '$0=="-- BEGIN biografi-forlaengelse"{p=1} p{print} $0=="-- END biografi-forlaengelse"{p=0}' "$REPO/db-migrations.sql" > "$tmp/blok.sql"
[[ "$(shasum -a 256 "$tmp/blok.sql" | cut -d' ' -f1)" == "$BLOK_PIN" ]] || { echo "STOP: blokken biografi-forlaengelse er ændret siden godkendelsen" >&2; exit 1; }
awk -v b="$tmp/blok.sql" '$0=="-- @@BLOK@@"{while((getline l < b)>0) print l; n++; next} {print} END{exit n!=1}' "$SQL" > "$tmp/koersel.sql" || { echo "STOP: blokkens plads mangler" >&2; exit 1; }
SQL=$tmp/koersel.sql
case $FLAG in
  --backup)
    f=$UD/foer-runde3-$(date -u +%Y%m%d%H%M%SZ).dump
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
    out=$("${P[@]}" -f "$tmp/k.sql" 2>&1) || { echo "$out"; echo "STOP: kørslen fejlede; kontrollér, at intet er gemt: SELECT count(*) FROM change_set WHERE summary LIKE 'dataaudit-20261220c:%'" >&2; exit 1; }
    echo "$out" | tail -n 14
    if [[ $FLAG == --proeve ]]; then
      echo "$out" | grep -q "FORTRYD_TEST_OK" || { echo "STOP: fortryd-testen gav ikke FORTRYD_TEST_OK" >&2; exit 1; }
      echo "PROEVE_OK: blokken, 2 ændringer og deres fortrydelse lykkedes, og alt er rullet tilbage"
    else
      f=$UD/udskrift-$(date -u +%Y%m%d%H%M%SZ).txt; echo "$out" > "$f"
      echo "KOERSEL_OK: blokken og 2 ændringer gemt. Udskrift: $f"
    fi
    ;;
  --fortryd) "${P[@]}" -f "$HER/runde3-fortryd.sql" 2>&1; echo "FORTRYD_OK";;
esac
