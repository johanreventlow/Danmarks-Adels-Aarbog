#!/usr/bin/env bash
# Redaktion etape 3 (#552, blokken redaktion-etape3). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-redaktion-etape3-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og
# testen skal være grønne. Tilbagerulningen skal give basens katalog igen.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_p prods base med blokken · <præfiks>_v hele db-verify med blokken
#   · <præfiks>_i prods base, hvor blokkene fakta-laeseregel og import-maaling er rullet tilbage.
set -euo pipefail
PROD_SQL=b8da7946846fb09c0bced966ce5cf67157b25285     # det commit, hvis SQL er i prod (efter 26/12 §115, fakta-laeseregel)

name=${1:?database-praefiks}
fail() { echo "REDAKTION_ETAPE3_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"
blok=redaktion-etape3
ddl=tools/redaktion-etape3-ddl
fortryd=docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst uden egen transaktionsstyring, verify-enheden står sidst i db-verify.sql, HEAD har
#    ingen anden blok, som basen mangler, funktionerne står ordret i schema.sql, og koer-blok.zsh er bundet til netop disse filer.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp -s "$tmp/blokke.head" "$tmp/blokke.base" || { diff "$tmp/blokke.base" "$tmp/blokke.head" >&2 || true
  fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL til prods nuværende SQL"; }
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
funk() { awk '/^-- ---------- REDAKTION ETAPE 3 / {p=1} p{print} p && /^GRANT EXECUTE ON FUNCTION public\.red_sted_navneformer_alle/ {exit}' "$1"; }
funk schema.sql > "$tmp/funk.schema"; funk "$tmp/deploy.sql" > "$tmp/funk.blok"
[ -s "$tmp/funk.schema" ] && cmp "$tmp/funk.schema" "$tmp/funk.blok" >&2 || fail "funktionerne er ikke ens i schema.sql og blokken"
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet EFTER "$ddl/efter.sql"; bundet FORTRYD "$fortryd"
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
laes_ind() { q "$1" -f "$2" > "$tmp/ind.log" 2>&1 || { tail -5 "$tmp/ind.log" >&2; fail "$2 kunne ikke indlæses i $1"; }; }
enhed() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/enhed.sql" 2>&1; }
groen() {
  local out
  out=$(enhed "$1") || { echo "$out" >&2; fail "verify-enheden $blok er rød på $1"; }
  grep -qF "OK: $blok — " <<<"$out" || { echo "$out" >&2; fail "verify-enheden $blok nåede ikke sin OK-linje på $1"; }
}
roed() {
  local out
  if out=$(enhed "$1"); then fail "verify-enheden $blok er grøn på $1 uden blokken"; fi
  grep -qF "VERIFY_FAILED: $blok — " <<<"$out" || { echo "$out" >&2; fail "forkert fejl fra $blok på $1 uden blokken"; }
}
deploy() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" > "$tmp/deploy.log" 2>&1 || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }; }
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" || fail "$3"; }
ren_test() { q "$1" -f tests/sql/test-redaktion-seneste.sql 2>&1; }

# 1) Frisk base af HEAD.
bootstrap "$dbf"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk.kat"
echo "OK 1 frisk base af HEAD"

# 2) Prods base: enheden og testen er røde, før blokken er kørt.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done
roed "$dbp"
if out=$(ren_test "$dbp"); then fail "testen er grøn på prods base uden blokken"; fi
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn på prods base"
# Nye funktioner i public får i prod EXECUTE til service_role fra postgres' standardrettigheder; prøven giver alle tre klientroller den.
q "$dbp" -c 'ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role'
echo "OK 2 verify-enheden og testen er røde på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
deploy "$dbp"
q "$dbp" -c 'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM anon, authenticated, service_role'
groen "$dbp"
paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "anden kørsel af blokken ændrer kataloget"
out=$(q "$dbp" -At -f "$ddl/foer.sql" 2>&1) && fail "foer.sql er grøn med blokken"
grep -qF E3_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden E3_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn"

# 4) Testen på den opgraderede base.
out=$(ren_test "$dbp") || { echo "$out" | tail -20 >&2; fail "testen fejlede på den opgraderede base"; }
grep -qx 'OK test-redaktion-seneste' <<<"$out" || fail "testen nåede ikke sin OK-linje"
echo "OK 4 testen er grøn på den opgraderede base"

# 5) Tilbagerulningen giver basens katalog, og blokken kan lægges på igen.
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"
roed "$dbp"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 5 tilbagerulning = basens katalog; blokken igen = som første gang"

# 6) Hele db-verify er grøn på den opgraderede base, og hele db-migrations.sql og db-rls.sql oveni giver samme katalog.
createdb -T "$dbp" "$dbv"
for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbv" "$fil"; done
paritet "$tmp/frisk.kat" "$dbv" "hele migrationen oven på blokken afviger fra en frisk base"
out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
if grep -q 'VERIFY_FAILED' <<<"$out"; then grep 'VERIFY_FAILED' <<<"$out" >&2; fail "db-verify melder fejl på den opgraderede base"; fi
grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden på den opgraderede base"
echo "OK 6 hele db-verify er grøn på den opgraderede base"

# 7) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql -f tools/fakta-laeseregel-ddl/foer.sql 2>&1) \
  || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af fakta-laeseregel fejlede på prods base"; }
grep -q '^OK foer: ' <<<"$out" || fail "før-kontrollen af fakta-laeseregel er ikke grøn efter tilbagerulningen"
out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql -f docs/runbooks/2026-12-23-7b-maaling-foer.sql 2>&1) \
  || { tail -5 <<<"$out" >&2; fail "7b's tilbagerulning fejlede på prods base"; }
grep -qx IMPORT_MAALING_FOER_OK <<<"$out" || fail "7b's før-kontrol er ikke grøn efter tilbagerulningen"
echo "OK 7 tilbagerulningerne af fakta-laeseregel og import-maaling virker på prods base"

echo "Baserne bevares: $dbf, $dbp, $dbv og $dbi"
echo "OK test-redaktion-etape3-upgrade"
