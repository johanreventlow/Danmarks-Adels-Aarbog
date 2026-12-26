#!/usr/bin/env bash
# Forældre, der ikke var gift: blokken ugift-union alene på prods SQL. Blokvagt, før-kontrol, verify rød før og grøn efter, to installationer,
# katalogparitet mod frisk schema, tilbagerulning (også dens afvisninger) og fuld verify på en opgraderet base.
# Adfærden prøves i test-ugift-union.sql, test-person-kreds-622.sh og test-tillid-historik.sql.
# Brug fra repo-roden: test-ugift-union-upgrade.sh <database-præfiks>. Kun lokalt/CI; ingen data ud over én opdigtet familie.
# Ved fejl bliver baserne stående; en ny kørsel med samme præfiks fjerner først netop de fire, scriptet selv opretter (_f/_b/_p/_v).
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
set -euo pipefail
PROD_SQL=ab7ef7eab8a177ed6da0c22e52a158648f4746fa   # main efter PR #945: prods SQL efter §121 (vielse-synlighed og import-dato-omkring)
BLOK=ugift-union
FOER=docs/runbooks/2026-12-26-ugift-union-foer.sql
FORTRYD=docs/runbooks/2026-12-26-ugift-union-ddl-fortryd.sql

fail() { echo "UGIFT_UPGRADE_FAIL: $1" >&2; exit 1; }
name=${1:?database-praefiks}
[[ "$name" =~ ^[a-z][a-z0-9_]*$ && ${#name} -le 61 ]] || fail "ugyldigt databasepræfiks: $name"
dbf="${name}_f"; dbb="${name}_b"; dbp="${name}_p"; dbv="${name}_v"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 0) Blokken står præcis én gang, sidst, uden egen transaktion; HEAD har ingen anden blok, som prods SQL mangler; funktionen er ordret schema.sql's.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $BLOK" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $BLOK" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $BLOK" ] || fail "blokken $BLOK skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $BLOK" "-- END $BLOK" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$PROD_SQL:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $PROD_SQL"
done
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $BLOK" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp -s "$tmp/blokke.head" "$tmp/blokke.base" || { diff "$tmp/blokke.base" "$tmp/blokke.head" >&2 || true; fail "HEAD har en blok, som prods SQL ikke har"; }
# Hver funktion i blokken er ordret den i schema.sql, og hver i tilbagerulningen er ordret prods.
for fn in 'CREATE OR REPLACE FUNCTION red_set_familie_type(p_family_id bigint, p_type text)' 'CREATE OR REPLACE FUNCTION private.historik_handling_regel()' \
          'CREATE OR REPLACE FUNCTION public.public_person_kreds(p_person_id bigint)' 'CREATE OR REPLACE FUNCTION public.public_slaegt_familier()'; do
  skaer schema.sql "$fn" 'END $$;' > "$tmp/fn.schema"; skaer "$tmp/deploy.sql" "$fn" 'END $$;' > "$tmp/fn.blok"
  [ -s "$tmp/fn.schema" ] && cmp -s "$tmp/fn.schema" "$tmp/fn.blok" || fail "blokken er ikke ordret schema.sql: $fn"
  skaer "$tmp/base-schema.sql" "$fn" 'END $$;' > "$tmp/fn.base"; skaer "$FORTRYD" "$fn" 'END $$;' > "$tmp/fn.fortryd"
  cmp -s "$tmp/fn.base" "$tmp/fn.fortryd" || fail "tilbagerulningen er ikke ordret prods: $fn"
done
skaer db-verify.sql "-- BEGIN-VERIFY $BLOK" "-- END-VERIFY $BLOK" > "$tmp/v-unit.sql"
[ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $BLOK" ] || fail "verify-enheden $BLOK mangler"
DDL=tools/ugift-union-ddl/koer-blok.zsh
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$DDL" || fail "SHA_$1 i $DDL er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/v-unit.sql"; bundet FOER "$FOER"; bundet FORTRYD "$FORTRYD"
echo "OK 0 blokken står sidst, er den eneste nye og svarer ordret til schema.sql, og koer-blok.zsh er bundet til filerne"

. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

p() { psql -X -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
q() { p "$1" -q "${@:2}" >/dev/null; }
deploy() { psql -X -1 -v ON_ERROR_STOP=1 -d "$1" "${@:2}" -f "$tmp/deploy.sql"; }
kat() { p "$1" -Atq -f tests/sql/inspect-catalog-parity.sql > "$2"; }
unit() {
  local out
  out=$(p "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -Fq "NOTICE:  OK: $BLOK — " <<<"$out" || fail "verify-enhedens OK-linje mangler på $1"
}
afvis() {
  local fejl=$1 out
  shift
  if out=$("$@" 2>&1); then fail "kaldet gik igennem, forventede fejl: $fejl"; fi
  grep -Fq "$fejl" <<<"$out" || { echo "$out" >&2; fail "kaldet fejlede uden: $fejl"; }
}
foer() { p "$1" -f "$FOER"; }
fortryd() { psql -X -1 -v ON_ERROR_STOP=1 -d "$1" -f "$FORTRYD"; }
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
for d in "$dbf" "$dbb" "$dbp" "$dbv"; do dropdb --if-exists "$d"; done

# 1) Frisk base af HEAD er facit. 2) Prods base: frisk schema og schema + migrationer skal være ens.
build_start "$dbf"; q "$dbf" -f schema.sql -f db-rls.sql; kat "$dbf" "$tmp/kat-frisk.txt"; unit "$dbf"
echo "OK 1 frisk base af HEAD"
build_start "$dbb"; q "$dbb" -f "$tmp/base-schema.sql" -f "$tmp/base-db-rls.sql"; kat "$dbb" "$tmp/kat-base-frisk.txt"
build_start "$dbp"; q "$dbp" -f "$tmp/base-schema.sql" -f "$tmp/base-db-migrations.sql" -f "$tmp/base-db-rls.sql"; kat "$dbp" "$tmp/kat-base.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base-frisk.txt" "$tmp/kat-base.txt"
createdb --template="$dbp" "$dbv"
echo "OK 2 prods base"

# 3) Før blokken: før-kontrollen er grøn, verify-enheden rød, og der er intet at fortryde.
foer "$dbp" > "$tmp/foer.txt"; grep -Fq UGIFT_FOER_OK "$tmp/foer.txt" || fail "før-kontrollen er ikke grøn på prods base"
afvis 'VERIFY_FAILED: ugift-union — public.red_set_familie_type(bigint,text) mangler' p "$dbp" -f "$tmp/v-unit.sql"
afvis UGIFT_FORTRYD_TILSTAND fortryd "$dbp"
echo "OK 3 før-kontrollen er grøn, og verify-enheden er rød før blokken"

# 4) Blokken to gange giver kataloget fra en frisk base.
for n in 1 2; do
  deploy "$dbp" > /dev/null; unit "$dbp"; kat "$dbp" "$tmp/kat-efter$n.txt"
  bash tests/sql/check-catalog-parity.sh "$tmp/kat-frisk.txt" "$tmp/kat-efter$n.txt"
done
afvis UGIFT_FOER_FINDES foer "$dbp"
echo "OK 4 blokken to gange, katalogparitet med en frisk base"

# 5) Tilbagerulningen: kræver én transaktion, giver prods katalog tilbage, kan ikke køres to gange, og blokken kan lægges på igen.
afvis UGIFT_FORTRYD_TRANSAKTION p "$dbp" -f "$FORTRYD"
# En familie, der er sat til ugift, spærrer ikke og bliver stående.
q "$dbp" -c "INSERT INTO family(id,type) VALUES (-72001,'ugift union')"
fortryd "$dbp" > /dev/null; kat "$dbp" "$tmp/kat-fortrudt.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base.txt" "$tmp/kat-fortrudt.txt"
[ "$(p "$dbp" -Atc "SELECT type FROM family WHERE id=-72001")" = 'ugift union' ] || fail "tilbagerulningen rørte data"
foer "$dbp" > /dev/null
afvis UGIFT_FORTRYD_TILSTAND fortryd "$dbp"
deploy "$dbp" > /dev/null; unit "$dbp"
echo "OK 5 tilbagerulningen giver prods katalog, og blokken kan lægges på igen"

# 6) Fuld verify på en base, der er opgraderet med blokken alene.
deploy "$dbv" > /dev/null
PGDATABASE="$dbv" p "$dbv" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede"; }
grep -Fq 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -Fq "NOTICE:  OK: $BLOK — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $BLOK"
echo "OK 6 fuld db-verify"

for d in "$dbf" "$dbb" "$dbp" "$dbv"; do dropdb "$d"; done
echo "OK test-ugift-union-upgrade"
