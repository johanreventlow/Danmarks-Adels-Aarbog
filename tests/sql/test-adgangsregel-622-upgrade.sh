#!/usr/bin/env bash
# #622 (R38-26): person_offentlig, family_offentlig og entitet_offentlig bliver plpgsql med samme indhold. Prods
# deploy-form: KUN de tre DO-blokke fra db-rls.sql (ikke hele filen, som tager ACCESS EXCLUSIVE på læsernes tabeller) i
# én psql-transaktion (-1).
# 1) Frisk reference (schema.sql + db-rls.sql).
# 2) Prod-formet base (2. arg = prods SQL-commit) med opdigtede data; verify-enheden er RØD på den. Facit = alt, hvad
#    gæster og medlemmer kan se (fixtures/adgangsregel-622-facit.sql).
# 3) Deploy-transaktionen: krop/ACL = frisk, katalog-delta = præcis de tre funktioner, facit og data uændret. Det hele en
#    gang til ændrer intet; hele db-migrations.sql og hele db-rls.sql oveni ændrer hverken kroppe, ACL eller facit.
# 4) Enheden er GRØN; fuld db-verify på en anden, ens opgraderet base.
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage, og
# næste kørsel skal have et andet præfiks.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "ADGANGSREGEL_622_FAIL: $1" >&2; exit 1; }

: > "$tmp/rls.sql"
for b in adgangsregel_622_person review37_s3_tom_familie adgangsregel_622_entitet; do
  awk -v b="$b" '$0=="DO $" b "$" {p=1} p{print} $0=="$" b "$;" {p=0}' db-rls.sql > "$tmp/$b.sql"
  [ "$(head -1 "$tmp/$b.sql")" = "DO \$$b\$" ] && [ "$(tail -1 "$tmp/$b.sql")" = "\$$b\$;" ] || fail "DO-blokken $b mangler i db-rls.sql"
  [ "$(grep -ciE '^create or replace function' "$tmp/$b.sql")" -eq 1 ] || fail "DO-blokken $b skal rumme præcis én funktion"
  cat "$tmp/$b.sql" >> "$tmp/rls.sql"
done
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/rls.sql" 2>&1; }
awk '$0=="-- BEGIN-VERIFY adgangsregel-622" {p=1} p{print} $0=="-- END-VERIFY adgangsregel-622" {p=0}' db-verify.sql > "$tmp/v.sql"
[ -s "$tmp/v.sql" ] || fail "verify-enheden adgangsregel-622 mangler"
sha() { a "$1" "SELECT p.oid::regprocedure::text||'|'||md5(pg_get_functiondef(p.oid))||'|'||coalesce(p.proacl::text,'NULL') FROM pg_proc p
  WHERE p.oid IN ('public.person_offentlig(bigint)'::regprocedure,'public.family_offentlig(bigint)'::regprocedure,
                  'public.entitet_offentlig(text,bigint)'::regprocedure) ORDER BY 1"; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
facit() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/fixtures/adgangsregel-622-facit.sql > "$2"; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"; for f in base-schema.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) og 2): de tre baser bygges samtidig.
( build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql ) & p1=$!
build_prod "$dbp" & p2=$!
build_prod "$dbv" & p3=$!
wait $p1; wait $p2; wait $p3
fresh=$(sha "$dbf"); [ "$(wc -l <<<"$fresh")" -eq 3 ] || fail "referencen mangler en af funktionerne"
[ "$(sha "$dbp")" != "$fresh" ] || fail "basen $base har allerede ændringen"
q "$dbp" -v n=1200 -f tests/sql/fixtures/adgangsregel-622-data.sql
if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v.sql" 2>&1); then fail "verify-enheden er grøn på basen"; fi
grep -qF "skal være plpgsql" <<<"$out" || { echo "$out" >&2; fail "verify-enheden fejlede af en anden grund"; }
facit "$dbp" "$tmp/facit-foer.txt"; kat "$dbp" "$tmp/kat-foer.txt"
# Facit skal bide: hver regel har både synlige og skjulte, og hver tabel har rækker for gæsten.
for r in person_offentlig family_offentlig 'entitet_offentlig person' 'entitet_offentlig family' 'entitet_offentlig media'; do
  awk -F'|' -v r="$r" '$1==r && $2>0 && $3>0 {ok=1} END {exit !ok}' "$tmp/facit-foer.txt" || fail "facit for $r har ikke både synlige og skjulte"
done
[ "$(grep -cE '^(anon|authenticated) [a-z_]+\|[1-9]' "$tmp/facit-foer.txt")" -eq 28 ] || { cat "$tmp/facit-foer.txt" >&2; fail "en tabel har ingen synlige rækker i facit"; }

# 3) Deploy-transaktionen.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(sha "$dbp")" = "$fresh" ] || { diff <(echo "$fresh") <(sha "$dbp") >&2 || true; fail "krop/ACL afviger efter blokkene"; }
facit "$dbp" "$tmp/facit-efter.txt"
diff "$tmp/facit-foer.txt" "$tmp/facit-efter.txt" >&2 || fail "synligheden er ændret"
kat "$dbp" "$tmp/kat-efter.txt"
delta=$(LC_ALL=C comm -3 <(LC_ALL=C sort "$tmp/kat-foer.txt") <(LC_ALL=C sort "$tmp/kat-efter.txt") | sed 's/^\t//' | cut -d'|' -f1,2 | LC_ALL=C sort -u)
[ "$delta" = "$(printf 'fn|entitet_offentlig(text,bigint)\nfn|family_offentlig(bigint)\nfn|person_offentlig(bigint)')" ] \
  || { echo "$delta" >&2; fail "katalog-delta er ikke præcis de tre funktioner"; }
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"; cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokkene to gange ændrer kataloget"
# Kopien i db-migrations.sql må ikke tilbageføre reglen, uanset hvilken fil der køres sidst.
kropnoegle() { a "$1" "SELECT md5(regexp_replace(regexp_replace(prosrc,'--[^\n]*','','g'),'\s+',' ','g'))||prolang FROM pg_proc WHERE oid='public.entitet_offentlig(text,bigint)'::regprocedure"; }
k=$(kropnoegle "$dbp"); q "$dbp" -f db-migrations.sql
[ "$(kropnoegle "$dbp")" = "$k" ] || fail "kopien i db-migrations.sql er ikke den samme regel"
facit "$dbp" "$tmp/facit-mig.txt"; diff "$tmp/facit-foer.txt" "$tmp/facit-mig.txt" >&2 || fail "db-migrations.sql oveni ændrer synligheden"
q "$dbp" -1 -f db-rls.sql; [ "$(sha "$dbp")" = "$fresh" ] || fail "hele db-rls.sql oveni ændrer krop/ACL"

# 4) Verify.
q "$dbp" -f "$tmp/v.sql" 2>/dev/null || fail "verify-enheden fejlede efter blokkene"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy-transaktionen fejlede på verify-basen"; }
q "$dbv" -f tests/sql/run-db-verify-disposable.sql
dropdb "$dbf"; dropdb "$dbp"; dropdb "$dbv"
echo ADGANGSREGEL_622_OK
