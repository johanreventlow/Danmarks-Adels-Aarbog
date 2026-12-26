#!/usr/bin/env bash
# #860 R39-56 (blokken slet-spaerring). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-slet-spaerring-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og
# testen skal være grønne. Tilbagerulningen docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql skal give basens katalog igen.
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
# Baserne bevares til inspektion: <præfiks>_f frisk HEAD · <præfiks>_p prods base med blokken · <præfiks>_v hele db-verify.
set -euo pipefail
PROD_SQL=9bd43fed68203b48aef2f7616195df02bf739643     # main efter PR #896: prods SQL efter 26/12 §120 (import-dato-omkring)

name=${1:?database-praefiks}
fail() { echo "SLET_SPAERRING_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"; blok=slet-spaerring
fortryd=docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql
for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokken står sidst, uden egen transaktion; HEAD har ingen anden blok, som basen mangler; funktionerne er ordret som i schema.sql.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] \
  || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then fail "blokken må ikke have egen BEGIN/COMMIT"; fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp "$tmp/blokke.head" "$tmp/blokke.base" >&2 || fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
for f in 'private.person_slet_spaerring' 'red_slet_person' 'red_slet_person_preview'; do
  krop() { awk -v f="CREATE OR REPLACE FUNCTION $f(" 'index($0,f)==1 {p=1} p {print} p && /^(END )?\$[a-z_]*\$;/ {exit}' "$1"; }
  krop schema.sql > "$tmp/a"; krop "$tmp/deploy.sql" > "$tmp/b"
  [ -s "$tmp/a" ] && cmp "$tmp/a" "$tmp/b" >&2 || fail "$f er ikke ens i schema.sql og blokken"
done
echo "OK 0 blokken er ens med schema.sql, og basen har alle andre blokke"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
laes_ind() { q "$1" -f "$2" > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$2 kunne ikke indlæses i $1"; }; }
enhed() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/enhed.sql" 2>&1; }
groen() { local out; out=$(enhed "$1") && grep -qF "OK: $blok — " <<<"$out" || { echo "$out" >&2; fail "verify-enheden er ikke grøn på $1"; }; }
roed() { local out; if out=$(enhed "$1"); then fail "verify-enheden er grøn på $1 uden blokken"; fi
  grep -qF "VERIFY_FAILED: $blok — " <<<"$out" || { echo "$out" >&2; fail "forkert fejl på $1"; }; }
deploy() { q "$1" -1 -f "$tmp/deploy.sql" > "$tmp/deploy.log" 2>&1 || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }; }
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" || fail "$3"; }
ren_test() { q "$1" -f tests/sql/test-slet-spaerring.sql 2>&1; }

# 1) Frisk base af HEAD og prods base, samtidig (uafhængige).
byg_f() { bootstrap "$dbf"; for fil in schema.sql db-rls.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done; }
byg_p() { bootstrap "$dbp"; for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done; }
byg_f & pid=$!; byg_p; wait "$pid" || fail "den friske base kunne ikke bygges"
groen "$dbf"; katalog "$dbf" "$tmp/frisk.kat"
ren_test "$dbf" | grep -qx 'OK test-slet-spaerring' || fail "testen er ikke grøn på den friske base"
echo "OK 1 frisk base af HEAD"

# 2) Prods base er rød: enheden, og testen med netop den fejl, blokken retter.
roed "$dbp"
if out=$(ren_test "$dbp"); then fail "testen er grøn på prods base uden blokken"; fi
grep -q 'SLET_SPAERRING_FAILED: forhåndsvisningen for' <<<"$out" || { echo "$out" >&2; fail "testen er rød af en anden grund"; }
katalog "$dbp" "$tmp/base.kat"
echo "OK 2 enheden og testen er røde på prods base ($PROD_SQL)"

# 3) Blokken to gange, testen, og hele db-verify på en kopi.
deploy "$dbp"; groen "$dbp"; paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"; paritet "$tmp/blok.kat" "$dbp" "anden kørsel ændrer kataloget"
ren_test "$dbp" | grep -qx 'OK test-slet-spaerring' || fail "testen er ikke grøn på den opgraderede base"
createdb -T "$dbp" "$dbv"
out=$(q "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
! grep 'VERIFY_FAILED' <<<"$out" >&2 && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden"
echo "OK 3 blokken to gange, katalogparitet, testen og hele db-verify"

# 4) Tilbagerulningen giver basens katalog, og blokken kan lægges på igen.
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"; roed "$dbp"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 4 tilbagerulning = basens katalog; blokken igen = som første gang"
echo "OK test-slet-spaerring-upgrade"
