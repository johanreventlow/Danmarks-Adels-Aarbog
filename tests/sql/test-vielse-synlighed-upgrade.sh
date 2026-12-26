#!/usr/bin/env bash
# Vielsesreglen (blokken vielse-synlighed, #883 B0). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-vielse-synlighed-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og
# testen skal være grønne. Tilbagerulningen docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql skal give basens katalog igen.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls · <præfiks>_p prods base med blokken
#   · <præfiks>_v hele db-verify med blokken · <præfiks>_i prods base, hvor blokkene redaktion-etape3, fakta-laeseregel og import-maaling er rullet tilbage
#   · <præfiks>_d prods base med opdigtede data, før og efter blokken.
set -euo pipefail
PROD_SQL=ccb99b26e     # det commit, hvis SQL er i prod (efter 26/12 §119, redaktion-etape3)

name=${1:?database-praefiks}
fail() { echo "VIELSE_SYNLIGHED_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"; dbd="${name}_d"
blok=vielse-synlighed
ddl=tools/vielse-synlighed-ddl
fortryd=docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst uden egen transaktionsstyring, verify-enheden står sidst i db-verify.sql, HEAD har
#    ingen anden blok, som basen mangler, funktionen står ordret i schema.sql, politikkerne ordret i db-rls.sql, og koer-blok.zsh er
#    bundet til netop disse filer.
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
# Funktionen: fra kommentaren til GRANT, byte for byte som i schema.sql.
funk() { awk '/^-- Vielse og skilsmisse skjules ikke af et barn: må de ses/ {p=1} p{print} p && /^GRANT EXECUTE ON FUNCTION private\.family_par_offentligt/ {exit}' "$1"; }
funk schema.sql > "$tmp/funk.schema"; funk "$tmp/deploy.sql" > "$tmp/funk.blok"
[ -s "$tmp/funk.schema" ] && cmp "$tmp/funk.schema" "$tmp/funk.blok" >&2 || fail "funktionen er ikke ens i schema.sql og blokken"
# Politikkerne: hver »create policy«-sætning, uden indrykning.
pol() { awk '{sub(/^[[:space:]]+/, "")} /^create policy (anon|auth)_read on public\.(fact|citation|note) / {p=1} p{print} p && /;$/ {p=0}' "$1"; }
pol db-rls.sql | sort > "$tmp/pol.rls"; pol "$tmp/deploy.sql" | sort > "$tmp/pol.blok"   # rækkefølgen er forskellig
[ "$(grep -c '^create policy' "$tmp/pol.blok")" = 6 ] && cmp "$tmp/pol.rls" "$tmp/pol.blok" >&2 || fail "politikkerne er ikke ens i db-rls.sql og blokken"
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet FORTRYD "$fortryd"; bundet GAEST "$ddl/gaest.sql"; bundet FRITEKST "$ddl/fritekst.sql"
echo "OK 0 blokken er ens med schema.sql og db-rls.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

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
ren_test() { q "$1" -f tests/sql/test-vielse-synlighed.sql 2>&1; }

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
createdb -T "$dbp" "$dbd"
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
grep -qF VS_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden VS_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn"

# 4) Testen på den opgraderede base.
out=$(ren_test "$dbp") || { echo "$out" | tail -20 >&2; fail "testen fejlede på den opgraderede base"; }
grep -qx 'OK test-vielse-synlighed' <<<"$out" || fail "testen nåede ikke sin OK-linje"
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
for par in 2026-12-26-redaktion-etape3-ddl-fortryd:redaktion-etape3-ddl 2026-12-25-fakta-laeseregel-ddl-fortryd:fakta-laeseregel-ddl; do
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "docs/runbooks/${par%%:*}.sql" -f "tools/${par#*:}/foer.sql" 2>&1) \
    || { tail -5 <<<"$out" >&2; fail "tilbagerulningen ${par%%:*} fejlede på prods base"; }
  grep -q '^OK foer: ' <<<"$out" || fail "før-kontrollen i tools/${par#*:} er ikke grøn efter tilbagerulningen"
done
out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql -f docs/runbooks/2026-12-23-7b-maaling-foer.sql 2>&1) \
  || { tail -5 <<<"$out" >&2; fail "7b's tilbagerulning fejlede på prods base"; }
grep -qx IMPORT_MAALING_FOER_OK <<<"$out" || fail "7b's før-kontrol er ikke grøn efter tilbagerulningen"
echo "OK 7 tilbagerulningerne af redaktion-etape3, fakta-laeseregel og import-maaling virker på prods base"

# 8) Med opdigtede data: gæst og medlem ser præcis de nye vielser og skilsmisser med påstand, konklusion og stedets navneform. Intet andet
#    kommer til, og intet forsvinder.
q "$dbd" -v n=2000 -f tests/sql/fixtures/adgangsregel-622-data.sql > "$tmp/data.log" 2>&1 || { tail -5 "$tmp/data.log" >&2; fail "testdata kunne ikke lægges ind"; }
q "$dbd" <<'SQL'
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE fact SET faktatype = CASE WHEN id % 60 = 0 THEN 'skilsmisse' ELSE 'vielse' END WHERE subjekt_type = 'family' AND id % 100 <> 0;
UPDATE conclusion SET status = 'tilbagetrukket' WHERE target_type = 'fact' AND target_id % 140 = 0;
INSERT INTO place(id, navn, type) VALUES (-1, 'Prøveby', 'by');
INSERT INTO place_navneform(id, place_id, navneform, oprindelse) SELECT -id, -1, 'Prøveby ' || id, 'redaktion' FROM fact WHERE subjekt_type = 'family';
INSERT INTO fact_stedform(fact_id, navneform_id) SELECT id, -id FROM fact WHERE subjekt_type = 'family';
INSERT INTO note(id, target_type, target_id, indhold, privat) SELECT -id, 'fact', id, 'Prøvenote', false FROM fact WHERE subjekt_type = 'family';
INSERT INTO text_mention(kilde_type, kilde_id, maal_type, maal_id) SELECT 'note', id, 'person', 1 FROM note WHERE id < 0;
COMMIT;
SQL
ider() { q "$dbd" -At -v rolle="$1" -v uid="$2" -f tests/sql/fixtures/vielse-synlighed-ider.sql; }
MEDLEM=00000000-0000-0000-0000-000000000001
ider anon '' > "$tmp/anon.foer"; ider authenticated "$MEDLEM" > "$tmp/medlem.foer"
q "$dbd" -At > "$tmp/ventet" <<'SQL'
WITH nye AS (SELECT f.id FROM fact f JOIN family g ON g.id = f.subjekt_id WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse')
  AND NOT family_offentlig(g.id) AND NOT EXISTS (SELECT 1 FROM conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket')
  AND (SELECT count(*) >= 2 AND bool_and(person_offentlig(m.person_id)) FROM family_member m WHERE m.family_id = g.id AND m.rolle = 'partner'))
SELECT l FROM (SELECT 'fact|' || id AS l FROM nye UNION ALL SELECT 'assertion|' || a.id FROM assertion a JOIN nye ON a.target_type = 'fact' AND a.target_id = nye.id
  UNION ALL SELECT 'conclusion|fact' || c.target_id FROM conclusion c JOIN nye ON c.target_type = 'fact' AND c.target_id = nye.id
  UNION ALL SELECT 'fact_stedform|' || id FROM nye UNION ALL SELECT 'place_navneform|' || -id FROM nye) x ORDER BY l COLLATE "C";
SQL
antal=$(grep -c '^fact|' "$tmp/ventet" || true)
[ "$antal" -ge 10 ] || fail "testdata giver kun $antal nye vielser og skilsmisser; prøven beviser for lidt"
[ "$(q "$dbd" -At -f "$ddl/foer.sql" | sed -nE 's/^ANTAL nye_(vielser|skilsmisser) //p' | awk '{s+=$1} END {print s}')" = "$antal" ] || fail "foer.sql tæller ikke $antal nye"
[ "$(q "$dbd" -At -f "$ddl/fritekst.sql" | wc -l | tr -d ' ')" = "$antal" ] || fail "fritekst.sql giver ikke $antal poster"
deploy "$dbd"
groen "$dbd"
ider anon '' > "$tmp/anon.efter"; ider authenticated "$MEDLEM" > "$tmp/medlem.efter"
for k in anon medlem; do
  { LC_ALL=C comm -13 "$tmp/$k.foer" "$tmp/$k.efter" | cmp - "$tmp/ventet"; } >&2 || fail "$k ser ikke præcis de ventede nye rækker"
  [ -z "$(LC_ALL=C comm -23 "$tmp/$k.foer" "$tmp/$k.efter")" ] || fail "rækker er forsvundet for $k"
done
q "$dbd" -At -1 -f "$ddl/gaest.sql" | grep -q "^ANTAL vielser_og_skilsmisser_trods_skjult_barn $antal$" || fail "gaest.sql er ikke grøn med data"
echo "OK 8 gæst og medlem ser $antal nye vielser og skilsmisser, og ellers præcis det samme"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv, $dbi og $dbd"
echo "OK test-vielse-synlighed-upgrade"
