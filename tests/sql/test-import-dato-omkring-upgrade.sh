#!/usr/bin/env bash
# »o. 1550« og »falden 1500« i importen: blokken import-dato-omkring alene på prods SQL. Blokvagt, før-kontrol, verify rød før og grøn efter,
# to installationer, katalogparitet mod frisk schema, tilbagerulning (også dens afvisninger) og fuld verify på en opgraderet base.
# Selve reglen prøves i test-import-rygrad.sql og test_fact_create.py mod samme eksempelfil.
# Brug fra repo-roden: test-import-dato-omkring-upgrade.sh <database-præfiks>. Kun lokalt/CI; ingen data ud over en opdigtet importrække.
# Ved fejl bliver baserne stående; en ny kørsel med samme præfiks fjerner først netop de fire, scriptet selv opretter (_f/_b/_p/_v).
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
set -euo pipefail
PROD_SQL=af5f411697af463e2221cdd07cce7c64f3c96e4f     # grenen i PR #934: prods SQL efter §121 (vielse-synlighed), før blokken her
BLOK=import-dato-omkring
FOER=docs/runbooks/2026-12-25-import-dato-omkring-foer.sql
FORTRYD=docs/runbooks/2026-12-25-import-dato-omkring-ddl-fortryd.sql

fail() { echo "IMPORT_DATO_UPGRADE_FAIL: $1" >&2; exit 1; }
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
FN='CREATE OR REPLACE FUNCTION private.fact_create_har_sted(p_tekst text)'
skaer schema.sql "$FN" 'END $$;' > "$tmp/fn.schema"; skaer "$tmp/deploy.sql" "$FN" 'END $$;' > "$tmp/fn.blok"
[ -s "$tmp/fn.schema" ] && cmp -s "$tmp/fn.schema" "$tmp/fn.blok" || fail "funktionen i blokken er ikke ordret den i schema.sql"
skaer "$tmp/base-schema.sql" "$FN" 'END $$;' > "$tmp/fn.base"; skaer "$FORTRYD" "$FN" 'END $$;' > "$tmp/fn.fortryd"
[ -s "$tmp/fn.base" ] && cmp -s "$tmp/fn.base" "$tmp/fn.fortryd" || fail "funktionen i tilbagerulningen er ikke ordret prods"
skaer db-verify.sql "-- BEGIN-VERIFY $BLOK" "-- END-VERIFY $BLOK" > "$tmp/v-unit.sql"
[ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $BLOK" ] || fail "verify-enheden $BLOK mangler"
DDL=tools/import-dato-omkring-ddl/koer-blok.zsh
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
foer "$dbp" > "$tmp/foer.txt"; grep -Fq IMPORT_DATO_FOER_OK "$tmp/foer.txt" || fail "før-kontrollen er ikke grøn på prods base"
afvis 'VERIFY_FAILED: import-dato-omkring — fact_create_har_sted mangler eller har afvigende krop' p "$dbp" -f "$tmp/v-unit.sql"
afvis IMPORT_DATO_FORTRYD_TILSTAND fortryd "$dbp"
echo "OK 3 før-kontrollen er grøn, og verify-enheden er rød før blokken"

# 4) Blokken to gange giver kataloget fra en frisk base.
for n in 1 2; do
  deploy "$dbp" > /dev/null; unit "$dbp"; kat "$dbp" "$tmp/kat-efter$n.txt"
  bash tests/sql/check-catalog-parity.sh "$tmp/kat-frisk.txt" "$tmp/kat-efter$n.txt"
done
afvis IMPORT_DATO_FOER_KROP foer "$dbp"
echo "OK 4 blokken to gange, katalogparitet med en frisk base"

# 5) Tilbagerulningen: kræver én transaktion, giver prods katalog tilbage, kan ikke køres to gange, og blokken kan lægges på igen.
afvis IMPORT_DATO_FORTRYD_TRANSAKTION p "$dbp" -f "$FORTRYD"
# En åben import (opdigtet, lagt med triggerne slået fra) spærrer, også når den er delvist skrevet.
import() { q "$dbp" -c "SET session_replication_role=replica; $1"; }
import "INSERT INTO public.source(id,titel,import_key) VALUES (-987655996,'dato A','verify:dato:a');
  INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
  SELECT 'verify-dato',-987655996,p,private.reimport_canonical_json_sha256(p),'11000000-0000-0000-0000-000000005a09'
    FROM (SELECT jsonb_build_array(jsonb_build_object('profile_id','x','profile_sha256',repeat('a',64))) AS p) x"
afvis IMPORT_DATO_FORTRYD_DATA fortryd "$dbp"
import "UPDATE private.creation_import SET status='delvist skrevet' WHERE import_key='verify-dato'"
afvis IMPORT_DATO_FORTRYD_DATA fortryd "$dbp"
import "DELETE FROM private.creation_import WHERE import_key='verify-dato'; DELETE FROM public.source WHERE id=-987655996"
unit "$dbp"
fortryd "$dbp" > /dev/null; kat "$dbp" "$tmp/kat-fortrudt.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base.txt" "$tmp/kat-fortrudt.txt"
foer "$dbp" > /dev/null
afvis IMPORT_DATO_FORTRYD_TILSTAND fortryd "$dbp"
deploy "$dbp" > /dev/null; unit "$dbp"
echo "OK 5 tilbagerulningen giver prods katalog, og blokken kan lægges på igen"

# 6) Fuld verify på en base, der er opgraderet med blokken alene.
deploy "$dbv" > /dev/null
PGDATABASE="$dbv" p "$dbv" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede"; }
grep -Fq 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -Fq "NOTICE:  OK: $BLOK — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $BLOK"
echo "OK 6 fuld db-verify"

for d in "$dbf" "$dbb" "$dbp" "$dbv"; do dropdb "$d"; done
echo "OK test-import-dato-omkring-upgrade"
