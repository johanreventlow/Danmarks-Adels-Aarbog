#!/usr/bin/env bash
# Slægtens medlemmer uden linje (blokken slaegtsmedlem-uden-linje). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-slaegtsmedlem-uden-linje-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og
# testen skal være grønne. Tilbagerulningen tools/slaegtsmedlem-uden-linje-ddl/fortryd.sql skal give basens katalog igen.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls · <præfiks>_p prods base med blokken
#   · <præfiks>_v hele db-verify med blokken · <præfiks>_i prods base, hvor bogtekst-sletning, ugift-union, slet-spaerring, vielse-synlighed, import-dato-omkring, redaktion-etape3, fakta-laeseregel og import-maaling er rullet tilbage.
set -euo pipefail
PROD_SQL=18909d9d74abf4e1e881f4be4cb5127eeadcb92c     # det commit, hvis SQL er i prod (efter 26/12 §124, PR #943, bogtekst-sletning)

name=${1:?database-praefiks}
fail() { echo "SLAEGTSMEDLEM_UDEN_LINJE_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"
blok=slaegtsmedlem-uden-linje
ddl=tools/slaegtsmedlem-uden-linje-ddl
fortryd=$ddl/fortryd.sql

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst uden egen transaktionsstyring, verify-enheden står sidst i db-verify.sql, HEAD har
#    ingen anden blok, som basen mangler, de tre funktioner står ordret i schema.sql, tilbagerulningen har prods kroppe ordret, og koer-blok.zsh
#    er bundet til netop disse filer.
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
# Hver funktion fra CREATE til »$$;«, byte for byte.
funk() { awk -v fra="CREATE OR REPLACE FUNCTION public.$2(" 'index($0, fra)==1 {p=1} p{print} p && /\$\$;$/ {exit}' "$1"; }
for f in public_slaegtsmedlemmer_uden_linje public_person_kreds public_slaegt_personer; do
  funk schema.sql "$f" > "$tmp/$f.schema"; funk "$tmp/deploy.sql" "$f" > "$tmp/$f.blok"
  [ -s "$tmp/$f.schema" ] && cmp "$tmp/$f.schema" "$tmp/$f.blok" >&2 || fail "$f er ikke ens i schema.sql og blokken"
done
for f in public_person_kreds public_slaegt_personer; do
  funk "$tmp/base-schema.sql" "$f" > "$tmp/$f.base"; funk "$fortryd" "$f" > "$tmp/$f.fortryd"
  [ -s "$tmp/$f.base" ] && cmp "$tmp/$f.base" "$tmp/$f.fortryd" >&2 || fail "$f i tilbagerulningen er ikke prods"
done
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet FORTRYD "$fortryd"; bundet GAEST "$ddl/gaest.sql"
echo "OK 0 blokken er ens med schema.sql, tilbagerulningen er prods kroppe, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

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
ren_test() { q "$1" -f tests/sql/test-slaegtsmedlem-uden-linje.sql 2>&1; }

# 1) Frisk base af HEAD i begge katalogrækkefølger.
bootstrap "$dbf"
for fil in schema.sql db-rls.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk.kat"
bootstrap "$dbm"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbm" "$fil"; done
groen "$dbm"
paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base: enheden og testen er røde, før blokken er kørt.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done
roed "$dbp"
if out=$(ren_test "$dbp"); then fail "testen er grøn på prods base uden blokken"; fi
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn på prods base"
echo "OK 2 verify-enheden og testen er røde på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
deploy "$dbp"
groen "$dbp"
paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "anden kørsel af blokken ændrer kataloget"
out=$(q "$dbp" -At -f "$ddl/foer.sql" 2>&1) && fail "foer.sql er grøn med blokken"
grep -qF SUL_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden SUL_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn"

# 4) Testen på den opgraderede base.
out=$(ren_test "$dbp") || { echo "$out" | tail -20 >&2; fail "testen fejlede på den opgraderede base"; }
grep -q 'SLAEGTSMEDLEM_UDEN_LINJE_OK' <<<"$out" || fail "testen nåede ikke sin OK-linje"
echo "OK 4 testen er grøn på den opgraderede base"

# 5) Tilbagerulningen giver basens katalog, og blokken kan lægges på igen.
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn efter tilbagerulningen"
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
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
rul bogtekst-sletning docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql tools/bogtekst-sletning-ddl/foer.sql '^OK foer: '
rul ugift-union docs/runbooks/2026-12-26-ugift-union-ddl-fortryd.sql docs/runbooks/2026-12-26-ugift-union-foer.sql '^OK foer: '
rul slet-spaerring docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql docs/runbooks/2026-12-26-slet-spaerring-foer.sql '^OK foer: '
rul vielse-synlighed docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql tools/vielse-synlighed-ddl/foer.sql '^OK foer: '
rul import-dato-omkring docs/runbooks/2026-12-25-import-dato-omkring-ddl-fortryd.sql docs/runbooks/2026-12-25-import-dato-omkring-foer.sql IMPORT_DATO_FOER_OK
rul redaktion-etape3 docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql tools/redaktion-etape3-ddl/foer.sql '^OK foer: '
rul fakta-laeseregel docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql tools/fakta-laeseregel-ddl/foer.sql '^OK foer: '
rul import-maaling docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql docs/runbooks/2026-12-23-7b-maaling-foer.sql '^IMPORT_MAALING_FOER_OK$'
echo "OK 7 tilbagerulningerne af bogtekst-sletning, ugift-union, slet-spaerring, vielse-synlighed, import-dato-omkring, redaktion-etape3, fakta-laeseregel og import-maaling virker på prods base"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv og $dbi"
echo "OK test-slaegtsmedlem-uden-linje-upgrade"
