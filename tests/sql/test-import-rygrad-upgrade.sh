#!/usr/bin/env bash
# 7b L1b. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-import-rygrad-upgrade.sh <database-præfiks> <prod-base-commit>
# Basen slutter med biografi-forlaengelse (prod efter 20/12 §99). De to nyoprettede databaser bevares til inspektion.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "IMPORT_RYGRAD_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit skal være en git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbp="${name}_p"
enhed=import-rygrad-l1b
for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$base:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END biografi-forlaengelse' ] ||
  fail "basens db-migrations.sql slutter ikke med biografi-forlaengelse"

udsnit() {
  awk -v fra="$2" -v til="$3" '
    $0==fra { n++; if (n==1) p=1 }
    p { print }
    $0==til && p { p=0; m++ }
    END { if (n!=1 || m!=1) exit 1 }' "$1"
}
udsnit db-migrations.sql "-- BEGIN $enhed" "-- END $enhed" > "$tmp/deploy.sql" ||
  fail "migrationsblokken mangler eller er dubleret"
udsnit db-verify.sql "-- BEGIN-VERIFY $enhed" "-- END-VERIFY $enhed" > "$tmp/unit.sql" ||
  fail "verify-enheden mangler eller er dubleret"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
groen() {
  local out
  out=$(q "$1" -f "$tmp/unit.sql" 2>&1) || { echo "$out" >&2; fail "verify er rød på $1"; }
  grep -q "OK: $enhed — " <<<"$out" || fail "verify nåede ikke sin OK-linje på $1"
}

bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do q "$dbf" -f "$fil" > /dev/null; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"

bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbp" -f "$tmp/base-$fil" > /dev/null; done
out=$(q "$dbp" -f "$tmp/unit.sql" 2>&1) && fail "verify er grøn før blokken"
grep -qF 'VERIFY_FAILED: import-rygrad-l1b — private.kraev_egen_person(uuid,bigint) mangler' <<<"$out" ||
  { echo "$out" >&2; fail "forkert verify-fejl før blokken"; }

q "$dbp" -1 -f "$tmp/deploy.sql"
groen "$dbp"
katalog "$dbp" "$tmp/foerste"
q "$dbp" -1 -f "$tmp/deploy.sql"
groen "$dbp"
katalog "$dbp" "$tmp/anden"
cmp -s "$tmp/foerste" "$tmp/anden" || fail "anden kørsel ændrede kataloget"
# Kataloglighed med den friske base tjekkes først efter fortryd-blokken nedenfor: schema.sql rummer nu begge blokke
# (før PR 3 sammenlignedes "anden" direkte med "frisk").
# 7b L1b PR 3 (Task 15a): schema.sql og den fulde db-verify rummer nu også blokken import-fortryd-l1b; læg den oven på
# rygrad-basen, før de øvrige tests og den fulde verify (kataloget sammenlignes igen med den friske base).
udsnit db-migrations.sql "-- BEGIN import-fortryd-l1b" "-- END import-fortryd-l1b" > "$tmp/deploy-fortryd.sql" ||
  fail "fortryd-blokken mangler eller er dubleret"
q "$dbp" -1 -f "$tmp/deploy-fortryd.sql"
q "$dbp" -1 -f "$tmp/deploy-fortryd.sql"
# schema.sql rummer også red_opret_foraeldrefamilie (blokken red-opret-foraeldrefamilie, lagt efter prods commit); læg den oven på,
# før kataloget sammenlignes med den friske base.
udsnit db-migrations.sql "-- BEGIN red-opret-foraeldrefamilie" "-- END red-opret-foraeldrefamilie" > "$tmp/deploy-foraeldrefamilie.sql" ||
  fail "blokken red-opret-foraeldrefamilie mangler eller er dubleret"
q "$dbp" -1 -f "$tmp/deploy-foraeldrefamilie.sql"
q "$dbp" -1 -f "$tmp/deploy-foraeldrefamilie.sql"
groen "$dbp"
katalog "$dbp" "$tmp/tredje"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/tredje"

# Kun den opgraderede base: katalogparitet mellem frisk og opgraderet base er bevist ovenfor (samme kroppe, ACL og
# kolonner), og CI-trinnet »Reimport writer migration from pre-153 ledger« kører de samme grupper på en tredje vej.
# At køre dem to gange her kostede ~7 min af jobbets tid.
for db in "$dbp"; do
  q "$db" -v gruppe=grundlag -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=udskudt -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=accept -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=person -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=identitet -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=fakta -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=koen -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=aegtefaelle -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=familie -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=medlemskab -f tests/sql/test-import-rygrad.sql
done
for gruppe in register acl; do q "$dbp" -v gruppe="$gruppe" -f tests/sql/test-import-evidens.sql; done
if ! q "$dbp" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1; then
  tail -35 "$tmp/verify.log" >&2
  fail "fuld db-verify fejlede"
fi
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
# Fuldt før/efter-bevis i samme session, så temp-hjælperne overlever de separate transaktioner.
if ! q "$dbp" -f - > "$tmp/sammenlign.log" 2>&1 <<'SQL'
BEGIN;
\i tests/sql/import-kontrol/rygrad-fixture.sql
SELECT pg_temp.rygrad_import('rygrad-sammenlign') AS import_id, pg_temp.rygrad_sha('rygrad-sammenlign') AS pakke \gset
SELECT pg_temp.rygrad_s3(:'import_id', 's3-sammenlign-a', :'pakke') AS s3a \gset
SELECT pg_temp.rygrad_s3(:'import_id', 's3-sammenlign-b', :'pakke') AS s3b \gset
COMMIT;
\set navn rygrad_foer
\i tests/sql/import-kontrol/snapshot.sql
BEGIN;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
SELECT pg_temp.rygrad_godkend(:'import_id','sammenlign',pg_temp.rygrad_payload(:'pakke',:'s3a',:'s3b'));
COMMIT;
\set navn rygrad_efter
\i tests/sql/import-kontrol/snapshot.sql
\set foer rygrad_foer
\set efter rygrad_efter
\i tests/sql/import-kontrol/sammenlign.sql
\i tests/sql/import-kontrol/uberoert.sql
\i tests/sql/import-kontrol/indholdshash.sql
SQL
then
  tail -35 "$tmp/sammenlign.log" >&2
  fail "snapshot, sammenligning eller indholdshash fejlede"
fi
grep -q 'IMPORT_SAMMENLIGNING_OK:' "$tmp/sammenlign.log" || fail "sammenlign.sql nåede ikke sin OK-linje"
grep -qx 'UBEROERT_OK 0' "$tmp/sammenlign.log" || fail "uberoert.sql beviste ikke nul fremmede ændringer"
echo "OK test-import-rygrad-upgrade ($dbf og $dbp)"
