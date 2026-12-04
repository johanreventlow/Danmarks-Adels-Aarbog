#!/usr/bin/env bash
# 7b L1a PR 2: deploy-blokken import-evidens-l1a oven på prods SQL-base.
# Brug: bash tests/sql/test-import-evidens-upgrade.sh <db-præfiks> <base-commit>
# Scriptet opretter kun <præfiks>_f, <præfiks>_p og <præfiks>_v. De droppes ved succes og bevares ved fejl.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "IMPORT_EVIDENS_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] \
  || fail "præfiks='$name' er ikke et rent basenavn (^[a-z][a-z0-9_]*$)"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit='$base' er ikke en ren git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "$D/lokal-forbindelse.sh mangler (kør fra repo-roden)"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres

dbf="${name}_f"
dbp="${name}_p"
dbv="${name}_v"
FRA='-- BEGIN import-evidens-l1a'
TIL='-- END import-evidens-l1a'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END kort-spor2-koordinater' ] \
  || fail "basens db-migrations.sql slutter ikke med kort-spor2-koordinater"

q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }

# Præcis den blok, prod-ceremonien kører. Den skal stå sidst.
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] \
  || fail "blokken import-evidens-l1a skal stå sidst i db-migrations.sql"

# Blokken opretter ingen tabeller og har ingen direkte ALTER. Den eneste katalogændring af en eksisterende tabel er
# kaldet til ensure_reimport_operations, som udvider reimport_event_operation_check. 15 funktionsdefinitioner og de tre
# navngivne DO-blokke er den låste deploy-overflade.
blokvagt() {
  local fil=$1
  ! grep -Eq '^[[:space:]]*CREATE[[:space:]]+TABLE' "$fil" || return 1
  ! grep -Eq '^[[:space:]]*ALTER[[:space:]]+TABLE' "$fil" || return 1
  [ "$(grep -c 'PERFORM private.ensure_reimport_operations' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^DO \$import_evidens_drift\$$' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^DO \$import_evidens_operations\$$' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^DO \$import_evidens_l1a_seed\$$' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^CREATE OR REPLACE FUNCTION ' "$fil")" = 15 ] || return 1
  for fn in structure_create record_persona_create header_evidence record_placement; do
    grep -Fq "REVOKE ALL ON FUNCTION public.red_apply_reimport_${fn}(uuid,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;" "$fil" || return 1
    grep -Fq "GRANT EXECUTE ON FUNCTION public.red_apply_reimport_${fn}(uuid,text,jsonb) TO authenticated;" "$fil" || return 1
  done
}
blokvagt "$tmp/deploy.sql" || fail "blokvagten afviste deploy-blokken"
cp "$tmp/deploy.sql" "$tmp/deploy-mutant.sql"
printf '\nCREATE TABLE private.import_evidens_mutant(id integer);\n' >> "$tmp/deploy-mutant.sql"
! blokvagt "$tmp/deploy-mutant.sql" || fail "blokvagten afviste ikke CREATE TABLE-mutanten"

# Verify-enheden bruges både til før- og efterbeviset.
awk '$0=="-- BEGIN-VERIFY import-evidens-l1a" {p=1} p{print} $0=="-- END-VERIFY import-evidens-l1a" {p=0}' \
  db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = '-- BEGIN-VERIFY import-evidens-l1a' ] \
  && [ "$(tail -1 "$tmp/v-unit.sql")" = '-- END-VERIFY import-evidens-l1a' ] \
  || fail "verify-enheden import-evidens-l1a mangler i db-verify.sql"

unit_groen() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) \
    || { echo "$out" >&2; fail "verify-enheden er rød på $1 ($2)"; }
  [ "$(grep -c 'NOTICE:  OK: import-evidens-l1a — ' <<<"$out")" = 1 ] \
    || { echo "$out" >&2; fail "verify-enheden gav ikke præcis én OK-linje på $1 ($2)"; }
}
unit_roed() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) \
    && { echo "$out" >&2; fail "verify-enheden er grøn på basen uden blokken"; }
  grep -q 'FEJL: import-evidens-l1a ' <<<"$out" \
    || { echo "$out" >&2; fail "verify-enheden fejlede uden sin egen FEJL-kode"; }
}

deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() {
  bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
    || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }
}
nye() { a "$1" "SELECT
  (SELECT count(*) FROM pg_proc p WHERE p.pronamespace='public'::regnamespace
    AND p.proname IN ('red_apply_reimport_structure_create','red_apply_reimport_record_persona_create',
                      'red_apply_reimport_header_evidence','red_apply_reimport_record_placement'))||','||
  (SELECT count(*) FROM pg_proc p WHERE p.pronamespace='private'::regnamespace
    AND p.proname IN ('write_structure_create','write_record_persona_create','record_placement_semantik',
                      'record_placement_plan','record_placement_preview','write_header_evidence_import',
                      'write_record_placement_import'))||','||
  (SELECT count(*) FROM private.vocab WHERE scheme='observation_kind' AND code='slaegt_tekst')||','||
  (SELECT count(*) FROM private.interpretation_predicate WHERE introduced_in='trin7b-l1a')"; }
konfiguration() { a "$1" "SELECT jsonb_build_object(
  'vocab',(SELECT to_jsonb(v)-'created_at' FROM private.vocab v
            WHERE scheme='observation_kind' AND code='slaegt_tekst'),
  'predicates',(SELECT jsonb_agg(to_jsonb(p)-'created_at' ORDER BY p.predicate COLLATE \"C\")
                  FROM private.interpretation_predicate p WHERE introduced_in='trin7b-l1a'))::text"; }
grupper() { local g out
  for g in register struktur persona placering; do
    out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v gruppe="$g" -d "$1" \
      -f tests/sql/test-import-evidens.sql 2>&1) \
      || { echo "$out" | tail -20 >&2; fail "test-import-evidens.sql gruppe $g fejlede på $1"; }
  done
}
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
build_base() {
  build_start "$1"
  q "$1" -f "$tmp/base-schema.sql"
  q "$1" -f "$tmp/base-db-migrations.sql"
  q "$1" -f "$tmp/base-db-rls.sql"
}

# Frisk reference til katalog og forventet L1a-overflade.
build_start "$dbf"
q "$dbf" -f schema.sql
q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(nye "$dbf")" = '4,7,1,7' ] || fail "frisk schema.sql har L1a-overfladen $(nye "$dbf"), forventet 4,7,1,7"
unit_groen "$dbf" frisk

# Prod-formet base ved base-commit: schema.sql + db-migrations.sql (+ ACL), verify rød før blokken.
build_base "$dbp"
[ "$(nye "$dbp")" = '0,0,0,0' ] || fail "basen $base har allerede L1a-overfladen: $(nye "$dbp")"
unit_roed "$dbp"

# Deploy-blokken to gange, derefter verify, writergrupper og katalogparitet mod frisk schema.sql.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "første deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-once.txt"
konfiguration_once=$(konfiguration "$dbp")
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-twice.txt"
cmp -s "$tmp/kat-once.txt" "$tmp/kat-twice.txt" || fail "anden kørsel ændrede kataloget"
[ "$(konfiguration "$dbp")" = "$konfiguration_once" ] || fail "anden kørsel ændrede vocab/prædikat-konfigurationen"
unit_groen "$dbp" 'efter blokken to gange'
[ "$(nye "$dbp")" = '4,7,1,7' ] || fail "efter blokken to gange er L1a-overfladen $(nye "$dbp"), forventet 4,7,1,7"
grupper "$dbp"
paritet "$tmp/kat-twice.txt" "kataloget efter blokken to gange ≠ frisk schema.sql"

# Fuld db-verify på en separat, ens opgraderet base.
build_base "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "første deploy på verify-basen fejlede"; }
out=$(deploy "$dbv") || { echo "$out" >&2; fail "anden deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 \
  -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" \
  || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q 'NOTICE:  OK: import-evidens-l1a — ' "$tmp/verify.log" \
  || fail "fuld db-verify kørte ikke enheden import-evidens-l1a"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo IMPORT_EVIDENS_UPGRADE_OK
