#!/usr/bin/env bash
# #622 trin 3 (R38-25): slægtled og bognumre gemmes færdigberegnet. Prods deploy-form: KUN blokken slaegtled-gemt-622 fra
# db-migrations.sql og verify-enheden i én psql-transaktion (-1).
# 1) Frisk reference (schema.sql + db-rls.sql).
# 2) Prod-formet base (2. arg = prods SQL-commit, efter trin 2) med opdigtede data. Facit = koordinatsvaret for gæst, medlem og
#    redaktør + alt, hvad gæster og medlemmer kan se (fixtures/adgangsregel-622-facit.sql).
# 3) Deploy-transaktionen: kroppe/ACL = frisk, katalog-delta = kun de ventede objekter, facit uændret. En gang til ændrer intet, heller
#    ikke i en transaktion, der allerede har skrevet i tabellerne.
# 4) Hele db-migrations.sql og db-rls.sql oveni ændrer hverken kroppe eller ACL, og fuld db-verify er grøn, på en ens opgraderet base.
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage, og
# næste kørsel skal have et andet præfiks.
set -euo pipefail
cd "$(dirname "$0")/../.."
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "SLAEGTLED_622_FAIL: $1" >&2; exit 1; }

awk '$0=="-- BEGIN slaegtled-gemt-622" {p=1} p{print} $0=="-- END slaegtled-gemt-622" {p=0}' db-migrations.sql > "$tmp/blok.sql"
awk '$0=="-- BEGIN-VERIFY slaegtled-gemt-622" {p=1} p{print} $0=="-- END-VERIFY slaegtled-gemt-622" {p=0}' db-verify.sql > "$tmp/v.sql"
[ "$(tail -1 "$tmp/blok.sql")" = "-- END slaegtled-gemt-622" ] || fail "blokken mangler i db-migrations.sql"
[ "$(tail -1 "$tmp/v.sql")" = "-- END-VERIFY slaegtled-gemt-622" ] || fail "verify-enheden mangler i db-verify.sql"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" "${@:2}" -f "$tmp/blok.sql" -f "$tmp/v.sql" 2>&1; }
fns="'person_kilde_koordinat_beregn','koordinat_version','koordinat_genopbyg','koordinat_maerk','koordinat_ved_commit',
  'public_person_source_coordinates','creation_import_tabelklasse','creation_import_projektion','person_purge_undtagelser','red_slet_person_helt'"
sha() { a "$1" "SELECT oid::regprocedure::text||'|'||md5(pg_get_functiondef(oid))||'|'||coalesce(array_to_string(ARRAY(SELECT unnest(proacl)::text ORDER BY 1),','),'NULL')
  FROM pg_proc WHERE proname IN ($fns) AND pronamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY 1"; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
facit() {
  env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/fixtures/adgangsregel-622-facit.sql > "$2"
  local r
  for r in anon authenticated redaktion; do
    env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" >> "$2" <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub',CASE '$r' WHEN 'redaktion' THEN 'a1500000-0000-0000-0000-000000000150' ELSE '' END,true) \g /dev/null
SET LOCAL ROLE $([ "$r" = anon ] && echo anon || echo authenticated);
SELECT 'koordinater $r|'||count(*)||'|'||md5(string_agg(to_jsonb(k)::text,E'\n' ORDER BY person_id,source_id)) FROM public.public_person_source_coordinates() k;
ROLLBACK;
SQL
  done; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"; for f in base-schema.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) og 2): de tre baser bygges samtidig.
( build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql ) & p1=$!
build_prod "$dbp" & p2=$!
build_prod "$dbv" & p3=$!
wait $p1; wait $p2; wait $p3
fresh=$(sha "$dbf"); [ "$(wc -l <<<"$fresh")" -eq 10 ] || { echo "$fresh" >&2; fail "referencen har ikke de ti funktioner"; }
[ -z "$(a "$dbp" "SELECT to_regclass('private.person_kilde_koordinat')")" ] || fail "basen $base har allerede ændringen"
q "$dbp" -v n=1200 -f tests/sql/fixtures/adgangsregel-622-data.sql
q "$dbp" -f tests/sql/fixtures/koordinat-gemt-data.sql
facit "$dbp" "$tmp/facit-foer.txt"; kat "$dbp" "$tmp/kat-foer.txt"
# Facit skal bide: rækker for alle tre, og redaktøren ser flere end gæsten.
awk -F'|' '/^koordinater /{n[$1]=$2} END {exit !(n["koordinater anon"]>=20 && n["koordinater authenticated"]>=20 && n["koordinater redaktion"]>n["koordinater anon"])}' \
  "$tmp/facit-foer.txt" || { grep '^koordinater' "$tmp/facit-foer.txt" >&2; fail "facit for koordinaterne er for svagt"; }

# 3) Deploy-transaktionen.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(sha "$dbp")" = "$fresh" ] || { diff <(echo "$fresh") <(sha "$dbp") >&2 || true; fail "krop/ACL afviger efter blokken"; }
facit "$dbp" "$tmp/facit-efter.txt"; diff "$tmp/facit-foer.txt" "$tmp/facit-efter.txt" >&2 || fail "synligheden eller koordinaterne er ændret"
kat "$dbp" "$tmp/kat-efter.txt"
LC_ALL=C comm -3 <(LC_ALL=C sort "$tmp/kat-foer.txt") <(LC_ALL=C sort "$tmp/kat-efter.txt") | sed 's/^\t//' > "$tmp/delta.txt"
[ -s "$tmp/delta.txt" ] || fail "katalog-delta er tomt"
if grep -vE 'koordinat|^fn\|(public_person_source_coordinates|red_slet_person_helt|private\.(creation_import_tabelklasse|creation_import_projektion|person_purge_undtagelser))\(' "$tmp/delta.txt" >&2; then
  fail "katalog-delta rummer andet end de ventede objekter"; fi
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
# Første udgave af blokken fejlede her: de udskudte triggere fra skrivningen ventede stadig.
out=$(deploy "$dbp" -c "UPDATE public.person_external_id SET nr=nr WHERE person_id=(SELECT min(person_id) FROM public.person_external_id)") \
  || { echo "$out" >&2; fail "blokken kan ikke køre efter en skrivning i samme transaktion"; }
kat "$dbp" "$tmp/kat-efter2.txt"; cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken flere gange ændrer kataloget"
facit "$dbp" "$tmp/facit-igen.txt"; diff "$tmp/facit-foer.txt" "$tmp/facit-igen.txt" >&2 || fail "blokken flere gange ændrer svaret"

# 4) Hele db-migrations.sql og db-rls.sql oveni og fuld verify på en ens opgraderet base uden testdata: den historiske backfill af
#    linjerne tildeler selv id 1-5 og kan ikke køre oven på fixturens linjer.
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy-transaktionen fejlede på verify-basen"; }
q "$dbv" -f db-migrations.sql; q "$dbv" -1 -f db-rls.sql
[ "$(sha "$dbv")" = "$fresh" ] || fail "hele db-migrations.sql og db-rls.sql oveni ændrer krop/ACL"
q "$dbv" -f tests/sql/run-db-verify-disposable.sql
dropdb "$dbf"; dropdb "$dbp"; dropdb "$dbv"
echo SLAEGTLED_622_OK
