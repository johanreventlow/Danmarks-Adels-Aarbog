#!/usr/bin/env bash
# #694: blokken fortryd-d9-694 alene på prods SQL (efter red-opret-foraeldrefamilie, database-current-state §102): verify er rød (målingen
# oplyses) før, blokken to gange, katalogparitet med frisk schema, D-9-adfærden og målingen grønne efter, og fuld
# nutidig db-verify.
# Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-fortryd-d9-upgrade.sh <database-præfiks> 686f65c158feb98fe31d1c6c58135a06403343b6
#   bash tests/sql/test-fortryd-d9-upgrade.sh --blokvagt      (kun den statiske prøve)
# Ved fejl står testbaserne tilbage; en ny kørsel med samme præfiks fjerner først netop scriptets egne baser
# (<præfiks>_f/_p/_m/_a). Eksempeldata er opdigtede.
set -euo pipefail

fail() { echo "FORTRYD_D9_UPGRADE_FAIL: $1" >&2; exit 1; }
BLOK=fortryd-d9-694
ENHED=fortryd-d9-694
FRA="-- BEGIN $BLOK"; TIL="-- END $BLOK"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 0) Præcis én blok, sidst i filen, uden egen transaktion, og ordret schema.sql's krop i den faste ramme.
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(grep -cxF -- "$FRA" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "$TIL" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken $BLOK skal stå præcis én gang, sidst i db-migrations.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
cat > "$tmp/blokvagt.py" <<'PY'
import sys
from pathlib import Path

schema = Path("schema.sql").read_text()
deploy = Path(sys.argv[1]).read_text()
start = schema.index("\nCREATE OR REPLACE FUNCTION red_fortryd_change_set(") + 1
slut = schema.index("\nEND $$;\n", start) + len("\nEND $$;")
krop = schema[start:slut].replace("CREATE OR REPLACE FUNCTION red_", "CREATE OR REPLACE FUNCTION public.red_", 1)
hoved, _, rest = deploy.partition("SET LOCAL lock_timeout = '2s';\n")
forventet = ("SET LOCAL lock_timeout = '2s';\nSET LOCAL statement_timeout = '30s';\n\n" + krop + "\n\n"
             "SET LOCAL lock_timeout TO DEFAULT;\nSET LOCAL statement_timeout TO DEFAULT;\n-- END fortryd-d9-694\n")
if not hoved.startswith("-- BEGIN fortryd-d9-694\n") or any(not l.startswith("-- ") for l in hoved.splitlines()):
    sys.exit("Blokkens hoved må kun rumme kommentarer")
if "SET LOCAL lock_timeout = '2s';\n" + rest != forventet:
    sys.exit("Blokken afviger fra schema.sql eller den faste transaktionsramme")
PY
python3 -I "$tmp/blokvagt.py" "$tmp/deploy.sql" || fail "blokvagten afviste blokken"
awk -v til="$TIL" '$0==til {print "SELECT 1;"} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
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
[ "$base" = 686f65c158feb98fe31d1c6c58135a06403343b6 ] || fail "basen skal være prods SQL 686f65c1 (§102)"
dbf="${name}_f"; dbp="${name}_p"; dbm="${name}_m"; dba="${name}_a"

. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END red-opret-foraeldrefamilie' ] \
  || fail "basens db-migrations.sql slutter ikke med red-opret-foraeldrefamilie"
fra="-- BEGIN-VERIFY $ENHED"; til="-- END-VERIFY $ENHED"
awk -v fra="$fra" -v til="$til" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "$fra" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "$til" ] \
  || fail "verify-enheden $ENHED mangler"

p() { psql -X -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
q() { p "$1" -q "${@:2}" >/dev/null; }
deploy() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" >/dev/null; }
kat() { p "$1" -Atq -f tests/sql/inspect-catalog-parity.sql > "$2"; }
unit() {
  local out
  out=$(p "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -Fq "NOTICE:  OK: $ENHED — " <<<"$out" || fail "verify-enhedens OK-linje mangler på $1"
}
d9() {
  local out
  out=$(p "$1" -v gruppe="$2" -f tests/sql/test-fortryd-d9.sql 2>&1) || { echo "$out" >&2; fail "test-fortryd-d9 $2 er rød på $1"; }
  grep -Fq "OK test-fortryd-d9 $2" <<<"$out" || fail "test-fortryd-d9 $2 nåede ikke sin OK-linje på $1"
  grep -F 'D9 måling' <<<"$out" || true
}
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}

for d in "$dbf" "$dbp" "$dbm" "$dba"; do dropdb --if-exists "$d"; done

# 1) Nutidig frisk reference.
build_start "$dbf"
q "$dbf" -f schema.sql -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
unit "$dbf"
echo "OK 1 nutidig frisk reference"

# 2) Prods SQL: verify-enheden er rød; målingen på en kopi, der kasseres.
build_start "$dbp"
q "$dbp" -f "$tmp/base-schema.sql" -f "$tmp/base-db-migrations.sql" -f "$tmp/base-db-rls.sql"
if out=$(p "$dbp" -f "$tmp/v-unit.sql" 2>&1); then fail "verify-enheden er grøn før blokken"; fi
grep -Fq 'VERIFY_FAILED: fortryd-d9-694 — red_fortryd_change_set har afvigende krop' <<<"$out" \
  || { echo "$out" >&2; fail "forkert verify-fejl før blokken"; }
# Målingen på prods krop er kun en oplysning (tider afhænger af runneren); verify-enhedens md5-pin beviser skiftet.
createdb --template="$dbp" "$dbm"
if out=$(p "$dbm" -v gruppe=maaling -f tests/sql/test-fortryd-d9.sql 2>&1); then
  echo "OBS målingen var under grænsen på prods krop:"
elif ! grep -Fq 'ERROR:  D9_KVADRATISK' <<<"$out"; then
  echo "$out" >&2; fail "målingen fejlede uden D9_KVADRATISK på prods krop"
fi
grep -F 'D9 måling' <<<"$out" || true
dropdb "$dbm"
createdb --template="$dbp" "$dba"
d9 "$dba" adfaerd
dropdb "$dba"
echo "OK 2 prods krop: verify rød, D-9-adfærden grøn"

# 3) Blokken alene, dernæst én genkørsel; kataloget skal svare til frisk schema.
deploy "$dbp"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt"
deploy "$dbp"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "anden blokinstallation ændrede kataloget"
echo "OK 3 blokken to gange, katalogparitet med frisk schema, enheden grøn"

# 4) Samme adfærd og lineær måling efter blokken (hver gruppe på sin egen kopi).
createdb --template="$dbp" "$dba"
d9 "$dba" adfaerd
dropdb "$dba"
createdb --template="$dbp" "$dbm"
d9 "$dbm" maaling
dropdb "$dbm"
echo "OK 4 D-9-adfærden uændret, målingen lineær"

# 5) Fuld nutidig verify på den opgraderede base.
p "$dbp" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld nutidig db-verify fejlede"; }
grep -Fq 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -Fq "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"
echo "OK 5 fuld nutidig db-verify"

for d in "$dbf" "$dbp"; do dropdb "$d"; done
echo "OK test-fortryd-d9-upgrade"
