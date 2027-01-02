#!/usr/bin/env bash
# Blokken tillaeg-l3 på en base, hvor L2 og et tillæg med nye personer allerede er udgivet (7b L3, opgave 9). Basen bygges af prods SQL (PROD_SQL i
# test-tillaeg-l3-upgrade.sh); programmer og opsætning er checkoutets. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server med unix-socket
# (python3, Rscript og node 22.15+ på stien):
#   PGHOST=<socket-mappe> bash tests/sql/test-tillaeg-l3-opgradering.sh <database-præfiks>
# Baser: <præfiks>_ren (prods SQL), <præfiks>_l2 og <præfiks>_nye (de to opsætninger) <præfiks>_p (arbejdskopien) og <præfiks>_gem (en
# kopi af den undervejs). Droppes efter succes og bevares ved fejl.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_L3_OPGRADERING_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,55}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe socket
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" > "$tmp/$1.log" 2>&1 || { tail -15 "$tmp/$1.log" >&2; fail "$1 kunne ikke bygges"; }; }
prod=$(sed -nE 's/^PROD_SQL=([0-9a-f]{40}).*/\1/p' tests/sql/test-tillaeg-l3-upgrade.sh)
for fil in schema.sql db-rls.sql; do git show "$prod:$fil" > "$tmp/prod-$fil" || fail "$fil mangler ved $prod"; done
awk '$0=="-- BEGIN tillaeg-l3" {p=1} p {print} $0=="-- END tillaeg-l3" {p=0}' db-migrations.sql > "$tmp/deploy.sql"
awk '$0=="-- BEGIN-VERIFY tillaeg-l3" {p=1} p {print} $0=="-- END-VERIFY tillaeg-l3" {p=0}' db-verify.sql > "$tmp/enhed.sql"
[ -s "$tmp/deploy.sql" ] && [ -s "$tmp/enhed.sql" ] || fail "blokken eller verify-enheden mangler"
# Kernens fixtur bruger kilden -990061. Programmerne kræver et positivt id, så fixturen køres i en kopi med 990061.
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
findes() { [ "$(psql -X -At -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$1'")" = 1 ]; }
for b in ren l2 nye p gem; do ! findes "${name}_$b" || fail "basen ${name}_$b findes i forvejen; brug et andet præfiks, eller fjern den selv"; done
createdb "${name}_ren"
q "${name}_ren" -f tests/sql/evidence-promotion-bootstrap.sql -f "$tmp/prod-schema.sql" -f "$tmp/prod-db-rls.sql"
for b in l2 nye; do
  createdb -T "${name}_ren" "${name}_$b"
  q "${name}_$b" -v gruppe=program -v "program_$b=1" -f "$tmp/sql/test-tillaeg-kerne.sql"
done
python3 tests/sql/import-kontrol/tillaeg_l3_opgradering.py "$name" "$tmp" || fail "prøven er rød; baserne ${name}_* er bevaret"
for b in p nye l2 ren; do dropdb --if-exists "${name}_$b"; done
echo "OK test-tillaeg-l3-opgradering"
