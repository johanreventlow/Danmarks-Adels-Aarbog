#!/usr/bin/env bash
# Byejendom og ejerforhold med kilde: blokken byejendom-ejerforhold alene på prods SQL (to installationer af blokken, katalogparitet mod frisk schema)
# og fuld verify på en base opgraderet med blokken alene.
# Brug: test-byejendom-ejerforhold-upgrade.sh <database-præfiks> a5deb404
# Brug --blokvagt til den statiske prøve alene. Kør fra repo-roden.
# Eksempeldata er opdigtede. Kun lokalt/CI. Ved fejl står de oprettede testbaser tilbage; en ny kørsel med samme
# præfiks fjerner først netop de fire baser, scriptet selv opretter (<præfiks>_f/_b/_p/_v).
set -euo pipefail

fail() { echo "BYEJENDOM_EJERFORHOLD_UPGRADE_FAIL: $1" >&2; exit 1; }
BLOK=byejendom-ejerforhold
ENHED=byejendom-ejerforhold
FRA="-- BEGIN $BLOK"; TIL="-- END $BLOK"
BASE_SIDSTE_BLOK='-- END steder-navneform-detalje'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 0) Præcis én blok, sidst i filen. Hver sætning bindes til schema.sql eller den faste transaktionsramme.
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(grep -cxF -- "$FRA" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "$TIL" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "$TIL" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "blokken $BLOK skal stå præcis én gang, sidst i db-migrations.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
cat > "$tmp/blokvagt.py" <<'PY'
import sys
from pathlib import Path

schema = Path("schema.sql").read_bytes()
deploy = Path(sys.argv[1]).read_bytes()


def afsnit(fra, til):
    start = schema.index(b"\n" + fra) + 1
    slut = schema.index(b"\n" + til, start) + len(til) + 1
    return schema[start:slut]


VOCAB = (
    "-- Ejendomsarten byejendom (spec 2026-12-20): en by-ejendom, der kan høre under et majorat som en gård.\n"
    "INSERT INTO vocab (scheme, code, label) VALUES\n"
    "  ('estate_slags','byejendom','Byejendom')\n"
    "ON CONFLICT (scheme, code) DO NOTHING;"
).encode()

forventet = b"\n\n".join([
    b"-- BEGIN byejendom-ejerforhold\n"
    b"SET LOCAL lock_timeout = '2s';\n"
    b"SET LOCAL statement_timeout = '30s';\n"
    b"SET LOCAL search_path TO public;",
    VOCAB,
    afsnit(b"-- Alle skriveveje til estate.slags",
           b"REVOKE ALL ON FUNCTION private.validate_estate_slags() FROM PUBLIC,anon,authenticated,service_role;"),
    afsnit(b"CREATE OR REPLACE FUNCTION private.validate_estate_relation()",
           b"REVOKE ALL ON FUNCTION private.validate_estate_relation() FROM PUBLIC,anon,authenticated,service_role;"),
    afsnit(b"-- Ejerforhold med kilde og bogens ord (spec 2026-12-20)",
           b"GRANT EXECUTE ON FUNCTION public.red_tilfoej_ejerforhold(bigint,bigint,text,text,bigint,text,text) TO authenticated;"),
    b"SET LOCAL search_path TO DEFAULT;\n"
    b"SET LOCAL lock_timeout TO DEFAULT;\n"
    b"SET LOCAL statement_timeout TO DEFAULT;\n"
    b"NOTIFY pgrst, 'reload schema';\n"
    b"-- END byejendom-ejerforhold\n",
])
if deploy != forventet:
    sys.exit("Blokken afviger fra schema.sql eller den faste transaktionsramme")
PY
python3 -I "$tmp/blokvagt.py" "$tmp/deploy.sql" || fail "blokvagten afviste blokken"
awk '/^NOTIFY pgrst/ {print "SELECT 1;"} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
if python3 -I "$tmp/blokvagt.py" "$tmp/deploy-ekstra.sql" >/dev/null 2>&1; then
  fail "blokvagten accepterede en ekstra sætning"
fi
echo "OK 0 blokken står sidst og svarer ordret til schema.sql og transaktionsrammen"
if [ "${1:-}" = --blokvagt ]; then
  exit 0
fi

name=${1:?database-praefiks}
base=${2:?base-commit}
[[ "$name" =~ ^[a-z][a-z0-9_]*$ && ${#name} -le 61 ]] || fail "ugyldigt databasepræfiks: $name"
[ "$base" = a5deb404 ] || fail "basen skal være prods SQL a5deb404"
dbf="${name}_f"; dbb="${name}_b"; dbp="${name}_p"; dbv="${name}_v"

. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = "$BASE_SIDSTE_BLOK" ] \
  || fail "basens db-migrations.sql slutter ikke med steder-navneform-detalje"

fra="-- BEGIN-VERIFY $ENHED"; til="-- END-VERIFY $ENHED"
awk -v fra="$fra" -v til="$til" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "$fra" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "$til" ] \
  || fail "verify-enheden $ENHED mangler"

p() { psql -X -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
q() { p "$1" -q "${@:2}" >/dev/null; }
deploy() { psql -X -1 -v ON_ERROR_STOP=1 -d "$1" "${@:2}" -f "$tmp/deploy.sql"; }
kat() { p "$1" -Atq -f tests/sql/inspect-catalog-parity.sql > "$2"; }
unit() {
  local out
  out=$(p "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -Fq "NOTICE:  OK: $ENHED — " <<<"$out" || fail "verify-enhedens OK-linje mangler på $1"
}
afvis() {
  local fejl=$1 out
  shift
  if out=$("$@" 2>&1); then
    fail "kaldet gik igennem, forventede fejl: $fejl"
  fi
  grep -Fq "ERROR:  $fejl" <<<"$out" || { echo "$out" >&2; fail "kaldet fejlede uden: $fejl"; }
}
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}

# Kun scriptets egne fire baser (præfiks + _f/_b/_p/_v) ryddes, hvis en tidligere kørsel brød af.
for d in "$dbf" "$dbb" "$dbp" "$dbv"; do dropdb --if-exists "$d"; done

# 1) Nutidig frisk reference til katalogparitet.
build_start "$dbf"
q "$dbf" -f schema.sql -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
unit "$dbf"
echo "OK 1 nutidig frisk reference"

# 2) Prods base: katalog fra frisk schema skal svare til schema + migrations (prods tilstand).
build_start "$dbb"
q "$dbb" -f "$tmp/base-schema.sql" -f "$tmp/base-db-rls.sql"
kat "$dbb" "$tmp/kat-base-fresh.txt"
build_start "$dbp"
q "$dbp" -f "$tmp/base-schema.sql" -f "$tmp/base-db-migrations.sql" -f "$tmp/base-db-rls.sql"
kat "$dbp" "$tmp/kat-base.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base-fresh.txt" "$tmp/kat-base.txt"
createdb --template="$dbp" "$dbv"

# 3) Enheden er rød på prods base: arten byejendom findes ikke.
roed='VERIFY_FAILED: byejendom-ejerforhold — vocab estate_slags/byejendom mangler'
afvis "$roed" p "$dbp" -f "$tmp/v-unit.sql"
[ "$(p "$dbp" -Atq -c "SELECT to_regprocedure('public.red_tilfoej_ejerforhold(bigint,bigint,text,text,bigint,text,text)') IS NULL")" = t ] \
  || fail "red_tilfoej_ejerforhold findes allerede på prods base"
echo "OK 3 verify-enheden er rød på prods base"

# 4) Blokken alene, dernæst én genkørsel; kataloget skal svare til frisk schema.
deploy "$dbp"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt"
deploy "$dbp"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "anden blokinstallation ændrede kataloget"
[ "$(p "$dbp" -Atq -c "SELECT count(*) FROM vocab WHERE scheme = 'estate_slags' AND code = 'byejendom'")" = 1 ] \
  || fail "vocab-rækken byejendom står ikke præcis én gang efter to kørsler"
echo "OK 4 blokken to gange, katalogparitet med frisk schema, enheden grøn"

# 5) Fuld nutidig verify på en særskilt base opgraderet med blokken alene.
deploy "$dbv"
PGDATABASE="$dbv" p "$dbv" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld nutidig db-verify fejlede"; }
grep -Fq 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -Fq "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"
echo "OK 5 fuld nutidig db-verify"

for d in "$dbf" "$dbb" "$dbp" "$dbv"; do dropdb "$d"; done
echo "OK test-byejendom-ejerforhold-upgrade"
