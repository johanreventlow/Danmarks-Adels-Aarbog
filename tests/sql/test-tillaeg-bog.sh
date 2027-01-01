#!/usr/bin/env bash
# En bog, der er ført ind og udgivet før blokken tillaeg-nye-personer (#883), kan stadig skjules og fortrydes efter den. Prøven af det samme for tillaeg-kerne
# var grøn, før den kom i prod (§136). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server over en socket (npm, Rscript og python3 på stien; tager over en halv time):
#   bash tests/sql/test-tillaeg-bog.sh <database-præfiks>
# Basen bygges af prods SQL (PROD_SQL), og bogen føres ind med programmerne fra BOG_COMMIT, begge fra tools/tillaeg-kerne-ddl/udgangspunkt.sh; programmerne
# lægges i en midlertidig klon. Resten står i tests/sql/tillaeg_bog.py. BEHOLD=<navn> bevarer en base med bogen udgivet på prods SQL, som
# tools/tillaeg-kerne-ddl/proev-lokalt-nye.sh bruger. Prøvens egne baser slettes. Er TMPDIR for lang en sti til programmernes socket, bruges /tmp til bogens
# private mappe; et præfiks på højst 30 tegn passer altid dér.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_BOG_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe socket
lokal_server postgres
# shellcheck source=../../tools/tillaeg-kerne-ddl/udgangspunkt.sh
. tools/tillaeg-kerne-ddl/udgangspunkt.sh
rod=$PWD
# Programmerne starter tsx, som laver en socket i <mappen>/…/tmp, og en sockets sti må højst være 103 tegn på macOS. Prøves her og ikke først efter en halv time.
kort_mappe() {
  local m sti
  for m in "${TMPDIR:-/tmp}" /tmp; do
    m=$(cd "$m" 2> /dev/null && pwd -P) || continue
    sti="$m/tmpXXXXXXXX/privat/px/lokal-${name}_rigtig/tmp/tsx-$(id -u)/99999.pipe"
    if [ "${#sti}" -le 103 ]; then echo "$m"; return; fi
  done
  return 1
}
kort=$(kort_mappe) || fail "stien til programmernes socket bliver over 103 tegn, også under /tmp; vælg et kortere præfiks end $name"
tmp=$(mktemp -d)   # programmernes klon og byggelogs; mappen bliver liggende, og systemet rydder den selv
for fil in schema.sql db-migrations.sql db-rls.sql; do git show "$PROD_SQL:$fil" > "$tmp/$fil" || fail "$fil mangler ved $PROD_SQL"; done
awk '$0=="-- BEGIN tillaeg-nye-personer" {p=1} p {print} $0=="-- END tillaeg-nye-personer" {p=0}' db-migrations.sql > "$tmp/blok.sql"
[ -s "$tmp/blok.sql" ] || fail "blokken mangler"
git clone -q --shared --no-checkout . "$tmp/bog" && git -C "$tmp/bog" checkout -q "$BOG_COMMIT" || fail "BOG_COMMIT $BOG_COMMIT kan ikke hentes frem"
(cd "$tmp/bog" && npm ci -w @daa/identity-candidates --ignore-scripts > "$tmp/npm.log" 2>&1) || { tail -5 "$tmp/npm.log" >&2; fail "npm ci fejlede"; }
createdb "${name}_prod"
for fil in "$rod/tests/sql/evidence-promotion-bootstrap.sql" "$tmp/schema.sql" "$tmp/db-migrations.sql" "$tmp/db-rls.sql"; do
  psql -X -q -v ON_ERROR_STOP=1 -d "${name}_prod" -f "$fil" > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "prods base kunne ikke bygges"; }
done
TMPDIR=$kort python3 tests/sql/tillaeg_bog.py "$tmp/bog" "${name}_prod" "$name" "$tmp/blok.sql" tools/tillaeg-kerne-ddl/foer-tillaeg-nye-personer.sql ${BEHOLD:+"$BEHOLD"} || fail "prøven er rød"
dropdb "${name}_prod"
echo "OK test-tillaeg-bog (bogen fra ${BOG_COMMIT:0:9}, basen fra ${PROD_SQL:0:9})"
