#!/usr/bin/env bash
# #622 trin 4, del B: personens kreds. Prods deploy-form: KUN blokken person-kreds-622 fra db-migrations.sql og verify-enheden i én
# psql-transaktion (-1).
# 1) Frisk reference (schema.sql + db-rls.sql).
# 2) Prod-formet base (2. arg = prods SQL-commit: ba76542d22228f34937307524064fe74b906392e, main efter PR #853, §110) med opdigtede data; verify-enheden er rød før blokken.
# 3) Deploy-transaktionen: kroppe og adgang = frisk, kataloget ændres kun med de to funktioner og indekset, og gæst og medlem får en kreds for netop de
#    personer, de kan se. En gang til ændrer intet. Selve svaret bevises i tests/sql/test-person-kreds-622.sh.
# 4) Hele db-migrations.sql og db-rls.sql oveni ændrer hverken kroppe eller adgang, og fuld db-verify er grøn, på en ens opgraderet base.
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
fail() { echo "PERSON_KREDS_UPGRADE_FAIL: $1" >&2; exit 1; }

awk '$0=="-- BEGIN person-kreds-622" {p=1} p{print} $0=="-- END person-kreds-622" {p=0}' db-migrations.sql > "$tmp/blok.sql"
awk '$0=="-- BEGIN-VERIFY person-kreds-622" {p=1} p{print} $0=="-- END-VERIFY person-kreds-622" {p=0}' db-verify.sql > "$tmp/v.sql"
[ "$(tail -1 "$tmp/blok.sql")" = "-- END person-kreds-622" ] || fail "blokken mangler i db-migrations.sql"
[ "$(tail -1 "$tmp/v.sql")" = "-- END-VERIFY person-kreds-622" ] || fail "verify-enheden mangler i db-verify.sql"
# Indekset og funktionerne står ens, byte for byte, i schema.sql og blokken, og blokken gør ikke andet end at oprette dem og give adgang.
udsnit() { awk '/^-- Personens kreds i ét kald/ && /Design:/ {p=1} p{print} /^GRANT EXECUTE ON FUNCTION public\.public_person_kreds/ {p=0}' "$1"; }
udsnit schema.sql > "$tmp/s.txt"; udsnit "$tmp/blok.sql" > "$tmp/b.txt"
[ -s "$tmp/s.txt" ] && cmp "$tmp/s.txt" "$tmp/b.txt" >&2 || fail "schema.sql og blokken er ikke ens"
indeks='CREATE INDEX IF NOT EXISTS ix_person_kilde_koordinat_stifter ON private.person_kilde_koordinat'
[ "$(grep -cxF "$indeks" "$tmp/blok.sql")" = 1 ] || fail "indekset mangler i blokken"
[ "$(sed -E -e '/^CREATE OR REPLACE FUNCTION /,/^END \$\$;$/d' -e "/^$indeks\$/,/;\$/d" "$tmp/blok.sql" | grep -vE '^(--.*)?$' | awk '{print $1}' | sort | uniq -c | tr -s ' ' | tr '\n' ',')" = " 2 GRANT, 1 NOTIFY, 2 REVOKE," ] \
  || fail "blokken gør andet end at oprette de to funktioner og indekset"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/blok.sql" -f "$tmp/v.sql" 2>&1; }
sha() { a "$1" "SELECT oid::regprocedure::text||'|'||md5(pg_get_functiondef(oid))||'|'||coalesce(array_to_string(ARRAY(SELECT unnest(proacl)::text ORDER BY 1),','),'NULL')
  FROM pg_proc WHERE proname IN ('public_person_kreds','public_person_koordinater_for','public_person_source_coordinates') ORDER BY 1"; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
svar() {  # <base> <rolle>: ser rollen en person, får den en kreds, og ellers ikke
  a "$1" "SELECT set_config('request.jwt.claim.sub','',false); CREATE TEMP TABLE alle AS SELECT id FROM person; GRANT SELECT ON alle TO $2; SET ROLE $2;
    SELECT count(p.id)>=200 AND count(*)>count(p.id) AND bool_and((k.svar IS NOT NULL)=(p.id IS NOT NULL)) FROM alle a LEFT JOIN public.person p ON p.id=a.id
      CROSS JOIN LATERAL (SELECT public.public_person_kreds(a.id) AS svar) k" | tail -1; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"; for f in base-schema.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) og 2): de tre baser bygges samtidig.
( build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql ) & p1=$!
( build_prod "$dbp"; q "$dbp" -v n=300 -f tests/sql/fixtures/adgangsregel-622-data.sql; q "$dbp" -f tests/sql/fixtures/koordinat-gemt-data.sql ) & p2=$!
build_prod "$dbv" & p3=$!
wait $p1; wait $p2; wait $p3
fresh=$(sha "$dbf"); [ "$(wc -l <<<"$fresh")" -eq 3 ] || { echo "$fresh" >&2; fail "referencen har ikke de tre funktioner"; }
[ "$(sha "$dbp" | wc -l | tr -d ' ')" = 1 ] || fail "basen $base har allerede ændringen"
out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v.sql" 2>&1) && fail "verify-enheden er grøn uden blokken"
grep -q 'VERIFY_FAILED: person-kreds-622' <<<"$out" || { echo "$out" >&2; fail "verify-enheden fejler af en anden grund uden blokken"; }
kat "$dbp" "$tmp/kat-foer.txt"

# 3) Deploy-transaktionen.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(sha "$dbp")" = "$fresh" ] || { diff <(echo "$fresh") <(sha "$dbp") >&2 || true; fail "krop eller adgang afviger efter blokken"; }
for r in anon authenticated; do [ "$(svar "$dbp" $r)" = t ] || fail "kredsen som $r"; done
kat "$dbp" "$tmp/kat-efter.txt"
LC_ALL=C comm -3 <(LC_ALL=C sort "$tmp/kat-foer.txt") <(LC_ALL=C sort "$tmp/kat-efter.txt") | sed 's/^\t//' > "$tmp/delta.txt"
[ -s "$tmp/delta.txt" ] || fail "katalog-delta er tomt"
if grep -vE '^(fn\|(public\.)?public_person_(kreds|koordinater_for)\(|idx\|private\.ix_person_kilde_koordinat_stifter\|)' "$tmp/delta.txt" >&2; then fail "katalog-delta rummer andet end de to funktioner og indekset"; fi
[ "$(cut -d'|' -f1 "$tmp/delta.txt" | sort | uniq -c | tr -s ' ' | tr '\n' ',')" = " 2 fn, 1 idx," ] || fail "katalog-delta er ikke to funktioner og ét indeks"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"; cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"

# 4) Hele db-migrations.sql og db-rls.sql oveni og fuld verify på en ens opgraderet base uden testdata: den historiske backfill af
#    linjerne tildeler selv id 1-5 og kan ikke køre oven på fixturens linjer.
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy-transaktionen fejlede på verify-basen"; }
q "$dbv" -f db-migrations.sql; q "$dbv" -1 -f db-rls.sql
[ "$(sha "$dbv")" = "$fresh" ] || fail "hele db-migrations.sql og db-rls.sql oveni ændrer krop eller adgang"
q "$dbv" -f tests/sql/run-db-verify-disposable.sql
dropdb "$dbf"; dropdb "$dbp"; dropdb "$dbv"
echo PERSON_KREDS_UPGRADE_OK
