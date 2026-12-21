#!/usr/bin/env bash
# Redaktion etape 1, PR 2 (#552). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-redaktion-etape1-upgrade.sh <database-præfiks> <prod-base-commit (40 hex-tegn)>
# Basen er prods SQL efter 20/12 §100 (7b L1b, a76db943). Blokken redaktion-etape1 lægges oven på og køres to gange;
# kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og testene nedenfor skal være grønne.
# De to nyoprettede databaser (<præfiks>_f og <præfiks>_p) bevares til inspektion; scriptet sletter ingen baser.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "REDAKTION_ETAPE1_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
[[ "$base" =~ ^[0-9a-f]{40}$ ]] || fail "base-commit skal være en fuld git-hash (40 hex-tegn)"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbp="${name}_p"
blok=redaktion-etape1

# Testene, der skal være grønne på den opgraderede base (hver fil slutter med »OK <filnavn uden .sql>«). Task 2-9 føjer
# deres nye testfiler til listen i samme commit. »fil:gruppe« kører filen med -v gruppe=<gruppe> og kræver »OK <fil> <gruppe>«.
tests=(test-tillid-noegle test-tillid-spaerring test-kortredaktoer test-godser-fase1 test-tillid-historik:find test-tillid-historik:linjer test-tillid-historik:handling)

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst i db-migrations.sql uden egen transaktionsstyring, præcis én
#    verify-enhed, og hver funktion i blokken står byte for byte ens i schema.sql.
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
awk -v fra="-- BEGIN $blok" -v til="-- END $blok" '$0==fra {p=1} p {print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "-- BEGIN $blok" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "-- END $blok" ] \
  || fail "blokken $blok kunne ikke skæres ud"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
[ "$(grep -cxF -- "-- BEGIN-VERIFY $blok" db-verify.sql)" = 1 ] && [ "$(grep -cxF -- "-- END-VERIFY $blok" db-verify.sql)" = 1 ] \
  || fail "verify-enheden $blok skal findes præcis én gang"
awk -v fra="-- BEGIN-VERIFY $blok" -v til="-- END-VERIFY $blok" '$0==fra {p=1} p {print} $0==til {p=0}' db-verify.sql > "$tmp/unit.sql"
cat > "$tmp/funktionsvagt.py" <<'PY'
import re
import sys
from pathlib import Path

schema = Path("schema.sql").read_text()
deploy = Path(sys.argv[1]).read_text()
antal = 0
for m in re.finditer(r"^CREATE OR REPLACE FUNCTION ", deploy, re.M):
    tag = re.compile(r"\bAS (\$[A-Za-z0-9_]*\$)").search(deploy, m.start())
    if tag is None:
        sys.exit(f"ingen dollar-citering efter position {m.start()}")
    slut = deploy.index(tag.group(1), tag.end())
    slut = deploy.index("\n", slut)
    funktion = deploy[m.start():slut + 1]
    if funktion not in schema:
        sys.exit("funktionen afviger fra schema.sql: " + funktion.splitlines()[0])
    antal += 1
if antal == 0:
    sys.exit("blokken rummer ingen funktioner")
print(f"OK 0 {antal} funktioner i blokken står ordret i schema.sql")
PY
python3 -I "$tmp/funktionsvagt.py" "$tmp/deploy.sql" || fail "funktionsvagten afviste blokken"

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$base:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END import-fortryd-l1b' ] ||
  fail "basens db-migrations.sql slutter ikke med import-fortryd-l1b (prods SQL efter §100)"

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
  out=$(q "$1" -f "$tmp/unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -qF "OK: $blok — " <<<"$out" || fail "verify-enheden nåede ikke sin OK-linje på $1"
}
deploy() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" > /dev/null; }

# 1) Frisk base af HEAD: reference for kataloget.
bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do q "$dbf" -f "$fil" > /dev/null; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"
echo "OK 1 frisk base af HEAD"

# 2) Prods base; enheden er rød, før blokken er kørt.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbp" -f "$tmp/base-$fil" > /dev/null; done
if out=$(q "$dbp" -f "$tmp/unit.sql" 2>&1); then fail "verify-enheden er grøn før blokken"; fi
grep -qF "VERIFY_FAILED: $blok" <<<"$out" || { echo "$out" >&2; fail "forkert verify-fejl før blokken"; }
echo "OK 2 verify-enheden er rød på prods base"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
deploy "$dbp"
groen "$dbp"
katalog "$dbp" "$tmp/foerste"
deploy "$dbp"
groen "$dbp"
katalog "$dbp" "$tmp/anden"
cmp -s "$tmp/foerste" "$tmp/anden" || fail "anden kørsel ændrede kataloget"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/anden" || fail "kataloget afviger fra en frisk base af HEAD"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn"

# 4) Testene på den opgraderede base.
for t in "${tests[@]}"; do
  fil=${t%%:*}; gruppe=""; ok="OK $fil"
  if [ "$fil" != "$t" ]; then gruppe=${t#*:}; ok="OK $fil $gruppe"; fi
  # Variablen gives kun, når filen har grupper (bash 3.2: ingen tom matrix under set -u).
  out=$(q "$dbp" ${gruppe:+-v "gruppe=$gruppe"} -f "tests/sql/$fil.sql" 2>&1) \
    || { echo "$out" | tail -20 >&2; fail "$t fejlede på den opgraderede base"; }
  grep -qx "$ok" <<<"$out" || fail "$t nåede ikke sin OK-linje på den opgraderede base"
done
echo "OK 4 ${#tests[@]} test(s) grønne på den opgraderede base"

echo "OK test-redaktion-etape1-upgrade ($dbf og $dbp)"
