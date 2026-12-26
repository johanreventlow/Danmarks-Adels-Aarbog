#!/usr/bin/env bash
# Fri tekst på vielser (blokken vielse-tekst, #883). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-vielse-tekst-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og
# testen skal være grønne. Tilbagerulningen docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql skal give basens katalog igen.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har. Trin 7 skal da
# rulle den nye ændring tilbage i stedet, og dens egen upgrade-test pensioneres (tests/ikke-i-ci.txt).
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls · <præfiks>_p prods base med blokken
#   · <præfiks>_v hele db-verify med blokken · <præfiks>_i prods base, hvor blokken slet-spaerring er rullet tilbage
#   · <præfiks>_d prods base med opdigtede data, før og efter blokken.
set -euo pipefail
PROD_SQL=3132ed118d1862c9a3692773facf5c9760c44d11     # det commit, hvis SQL er i prod (efter 26/12 §122, slet-spaerring; hele id'et)

name=${1:?database-praefiks}
fail() { echo "VIELSE_TEKST_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"; dbd="${name}_d"
blok=vielse-tekst
ddl=tools/vielse-tekst-ddl
fortryd=docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql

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
funk() { awk '/^-- Er teksten kun en dato \(#883\)\?/ {p=1} p{print} p && /^GRANT EXECUTE ON FUNCTION private\.er_kun_dato/ {exit}' "$1"; }
funk schema.sql > "$tmp/funk.schema"; funk "$tmp/deploy.sql" > "$tmp/funk.blok"
[ -s "$tmp/funk.schema" ] && cmp "$tmp/funk.schema" "$tmp/funk.blok" >&2 || fail "funktionen er ikke ens i schema.sql og blokken"
# foer.sql tæller, før funktionen findes, og bruger derfor dens navngivne led og dens udtryk ordret.
python3 -I - "$tmp/funk.schema" "$ddl/foer.sql" <<'PY' || fail "foer.sql bruger ikke funktionens led og udtryk ordret"
import sys
funk, foer = (open(p, encoding="utf-8").read() for p in sys.argv[1:])
led = funk.split("DECLARE\n")[1].split("BEGIN\n")[0]
udtryk = funk.split("  RETURN ")[1].split(";\nEND $$;")[0]
sys.exit(0 if min(len(led), len(udtryk)) > 500 and foer.count(led) == 1 and foer.count(udtryk) == 1 else 1)
PY
# Prod-scriptet deler blokken ved politikkerne og enheden i tre led. Alt før politikkerne køres uden låse på tabellerne; det efterprøves i trin 3.
[ "$(grep -cxF 'DO $vielse_tekst_politikker$' "$tmp/deploy.sql")" = 1 ] || fail "politikkerne skal stå i præcis én DO-blok"
awk '$0=="DO $vielse_tekst_politikker$" {exit} {print}' "$tmp/deploy.sql" > "$tmp/foer-politikker.sql"
for led in funktion politikker gaest; do
  [ "$(grep -cxF "DO \$verify_vielse_tekst_$led\$" "$tmp/enhed.sql")" = 1 ] || fail "enhedens led $led skal stå præcis én gang"
done
if grep -v '^--' "$tmp/deploy.sql" | grep -Eiq 'drop[[:space:]]+trigger'; then fail "blokken må ikke fjerne triggere: det låser tabellen helt i prod"; fi
# Politikkerne: hver »create policy«-sætning, uden indrykning.
pol() { awk '{sub(/^[[:space:]]+/, "")} /^create policy ((anon|auth)_read on public\.assertion|(fact_stedform_laes|redaktion_read) on public\.fact_stedform) / {p=1} p{print} p && /;$/ {p=0}' "$1"; }
pol db-rls.sql | LC_ALL=C sort > "$tmp/pol.rls"; pol "$tmp/deploy.sql" | LC_ALL=C sort > "$tmp/pol.blok"   # rækkefølgen er forskellig
[ "$(grep -c '^create policy' "$tmp/pol.blok")" = 4 ] && cmp "$tmp/pol.rls" "$tmp/pol.blok" >&2 || fail "politikkerne er ikke ens i db-rls.sql og blokken"
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet FORTRYD "$fortryd"; bundet GAEST "$ddl/gaest.sql"; bundet KORT "$ddl/kort.sql"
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
ren_test() { q "$1" -f tests/sql/test-vielse-tekst.sql 2>&1; }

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
q "$dbp" -At -1 -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn på prods base"
echo "OK 2 verify-enheden og testen er røde på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
LAASE="SELECT DISTINCT 'laas ' || c.oid::regclass || ' ' || l.mode
    FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm')
     AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock') AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace)"
out=$(psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -c BEGIN -f "$tmp/foer-politikker.sql" -c "$LAASE" -c ROLLBACK 2>&1) && [ -z "$out" ] \
  || { echo "$out" >&2; fail "delen før politikkerne fejler eller låser en tabel"; }
psql -X -1 -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/deploy.sql" -c "$LAASE" \
  2> "$tmp/deploy.log" > "$tmp/laase.txt" || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $dbp"; }
LC_ALL=C sort "$tmp/laase.txt" > "$tmp/laase.sorteret"     # basens egen sortering skifter fra maskine til maskine
diff - "$tmp/laase.sorteret" >&2 <<'LAASE' || fail "blokken tager andre låse, end runbooken lover"
laas assertion AccessExclusiveLock
laas fact_stedform AccessExclusiveLock
LAASE
groen "$dbp"
paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "anden kørsel af blokken ændrer kataloget"
out=$(q "$dbp" -At -f "$ddl/foer.sql" 2>&1) && fail "foer.sql er grøn med blokken"
grep -qF VT_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden VT_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn, kun de ventede låse, og ingen før politikkerne"

# 4) Testen på den opgraderede base.
out=$(ren_test "$dbp") || { echo "$out" | tail -20 >&2; fail "testen fejlede på den opgraderede base"; }
grep -qx 'OK test-vielse-tekst' <<<"$out" || fail "testen nåede ikke sin OK-linje"
# Verify-enheden og testen fanger en mangelfuld regel. Enhedens prøver rulles tilbage; efter testens lægges blokken på igen.
enhed_fanger() {  # <ventet tekst> <sql>
  local out
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$dbp" -c "$2" -f "$tmp/enhed.sql" 2>&1 >/dev/null); then fail "enheden er grøn efter: $2"; fi
  grep -F "VERIFY_FAILED: $blok — " <<<"$out" | grep -qF -- "$1" || { echo "$out" >&2; fail "enheden fejler ikke med »$1« efter: $2"; }
}
krop() { echo "CREATE OR REPLACE FUNCTION private.er_kun_dato(p_tekst text) RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = '' AS 'SELECT $1'"; }
enhed_fanger 'er væk' 'DROP POLICY auth_read ON public.assertion'
enhed_fanger 'andre politikker' 'CREATE POLICY ekstra ON public.assertion FOR SELECT TO anon USING (true)'
enhed_fanger 'auth_read på assertion' "ALTER POLICY auth_read ON public.assertion USING (EXISTS (SELECT 1 FROM public.fact f WHERE f.id = target_id))"
enhed_fanger 'redaktion_read på fact_stedform' 'ALTER POLICY redaktion_read ON public.fact_stedform TO anon'
enhed_fanger 'ingen andre' 'GRANT EXECUTE ON FUNCTION private.er_kun_dato(text) TO service_role'
enhed_fanger 'ingen andre' 'REVOKE EXECUTE ON FUNCTION private.er_kun_dato(text) FROM anon'
enhed_fanger 'SECURITY DEFINER' 'ALTER FUNCTION private.er_kun_dato(text) SECURITY INVOKER'
enhed_fanger 'regnes for kun en dato' "$(krop true)"
enhed_fanger 'genkendes ikke' "$(krop false)"
enhed_fanger '»f. 1670«' "$(krop 'p_tekst IS NOT NULL AND (p_tekst ~ $q$^f. 1670$$q$ OR p_tekst ~ $q$[0-9]$q$ AND NOT private.fact_create_har_sted($q$† $q$ || p_tekst) OR p_tekst IN ($q$Gift ca. 1670$q$, $q$4. novbr. 1712$q$))')"
enhed_fanger '»18/11 1670 3/5 2010«' "$(krop 'p_tekst IS NOT NULL AND (p_tekst ~ $q$[0-9]$q$ AND NOT private.fact_create_har_sted($q$† $q$ || p_tekst) OR p_tekst IN ($q$Gift ca. 1670$q$, $q$4. novbr. 1712$q$))')"
enhed_fanger 'citation har andre politikker' 'CREATE POLICY ekstra ON public.citation FOR SELECT TO anon USING (true)'
enhed_fanger 'fact har andre politikker' 'CREATE POLICY ekstra ON public.fact FOR SELECT TO authenticated USING (true)'
enhed_fanger 'fact_stedform_laes på fact_stedform' 'ALTER POLICY fact_stedform_laes ON public.fact_stedform USING (true)'
enhed_fanger 'fact_stedform har andre politikker' 'CREATE POLICY ekstra ON public.fact_stedform FOR SELECT TO anon USING (true)'
enhed_fanger 'slået fra på fact_stedform' 'ALTER TABLE public.fact_stedform DISABLE ROW LEVEL SECURITY'
enhed_fanger 'slået fra på assertion' 'ALTER TABLE public.assertion DISABLE ROW LEVEL SECURITY'
paritet "$tmp/blok.kat" "$dbp" "prøverne ændrede kataloget"
test_fanger() {  # <ventet tekst> <sql>
  local out
  q "$dbp" -c "$2"
  if out=$(ren_test "$dbp"); then fail "testen er grøn efter: $2"; fi
  grep -qF -- "$1" <<<"$out" || { echo "$out" >&2; fail "testen fejler ikke med »$1« efter: $2"; }
  deploy "$dbp"
}
KAL="(calendar IS NULL OR calendar IN ('gregoriansk', 'juliansk'))"
FAMILIE="f.subjekt_type = 'family' AND $KAL AND vaerdi_tekst IS NULL AND objekt_type IS NULL AND objekt_id IS NULL"
FAELLES="EXISTS (SELECT 1 FROM public.fact f WHERE f.id = target_id AND (f.subjekt_type <> 'family' OR public.entitet_offentlig('family', f.subjekt_id)"
test_fanger 'vielse, skjult barn · værdi · assertion som gaest' "ALTER POLICY anon_read ON public.assertion USING (EXISTS (SELECT 1 FROM public.fact f WHERE f.id = target_id))"
test_fanger 'vielse, skjult barn · værdi · assertion som uden_profil' "ALTER POLICY auth_read ON public.assertion USING (EXISTS (SELECT 1 FROM public.fact f WHERE f.id = target_id))"
test_fanger 'vielse, skjult barn · dato · assertion som gaest: 0' "ALTER POLICY anon_read ON public.assertion USING ($FAELLES)))"
test_fanger 'dato med ord · assertion som gaest' "ALTER POLICY anon_read ON public.assertion USING ($FAELLES OR $FAMILIE)))"
test_fanger 'henvisning · assertion som gaest' "ALTER POLICY anon_read ON public.assertion USING ($FAELLES OR vaerdi_tekst IS NULL AND $KAL AND (date_raw IS NULL OR private.er_kun_dato(date_raw)))))"
RESTEN="(date_raw IS NULL OR private.er_kun_dato(date_raw)))))"
test_fanger 'kun henvisningens id · assertion som gaest' "ALTER POLICY anon_read ON public.assertion USING ($FAELLES OR $KAL AND vaerdi_tekst IS NULL AND objekt_type IS NULL AND $RESTEN"
test_fanger 'kun kalender · assertion som gaest' "ALTER POLICY anon_read ON public.assertion USING ($FAELLES OR vaerdi_tekst IS NULL AND objekt_type IS NULL AND objekt_id IS NULL AND $RESTEN"
test_fanger 'fact_stedform som gaest' "ALTER POLICY fact_stedform_laes ON public.fact_stedform USING (EXISTS (SELECT 1 FROM public.fact f WHERE f.id = fact_stedform.fact_id))"
test_fanger 'fact_stedform som redaktion: 0' 'DROP POLICY redaktion_read ON public.fact_stedform'
test_fanger 'relation som gaest' "ALTER POLICY anon_read ON public.assertion USING ($FAELLES OR $FAMILIE AND (date_raw IS NULL OR private.er_kun_dato(date_raw)))))"
paritet "$tmp/blok.kat" "$dbp" "testens prøver ændrede kataloget"
echo "OK 4 testen er grøn på den opgraderede base; enheden fanger 17 bevidste fejl og testen 10"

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

# 7) Blokken slet-spaerring, hvis egen upgrade-test er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base.
out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql -f docs/runbooks/2026-12-26-slet-spaerring-foer.sql 2>&1) \
  || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af slet-spaerring fejlede på prods base"; }
grep -qx 'OK foer: SLET_SPAERRING_FOER_OK' <<<"$out" || fail "før-kontrollen for slet-spaerring er ikke grøn efter tilbagerulningen"
echo "OK 7 tilbagerulningen af slet-spaerring virker på prods base"

# 8) Med opdigtede data: gæst og medlem mister præcis de ventede påstande og steddetaljer. Intet kommer til, og redaktøren ser det samme som før.
q "$dbd" -v n=2000 -f tests/sql/fixtures/adgangsregel-622-data.sql > "$tmp/data.log" 2>&1 || { tail -5 "$tmp/data.log" >&2; fail "testdata kunne ikke lægges ind"; }
q "$dbd" <<'SQL'
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE fact SET faktatype = CASE WHEN id % 60 = 0 THEN 'skilsmisse' ELSE 'vielse' END WHERE subjekt_type = 'family' AND id % 100 <> 0;
UPDATE conclusion SET status = 'tilbagetrukket' WHERE target_type = 'fact' AND target_id % 140 = 0;
-- Hver familie får ni påstande: seks rene datoer og tre med anden tekst eller et mærke.
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst, objekt_type, objekt_id, date_raw)
  SELECT 100000 + f.id * 10 + x.nr, 'fact', f.id, x.v, x.ot, x.oi, x.r FROM fact f, (VALUES (1, NULL, NULL, NULL::bigint, '18/11 1670'), (2, NULL, NULL, NULL, 'ca. 1670'),
    (3, NULL, NULL, NULL, NULL), (4, 'Prøvetekst', NULL, NULL, '1670'), (5, NULL, 'person', 1, '1670'), (6, NULL, NULL, NULL, 'Gift ca. 1670'), (7, NULL, NULL, NULL, 'f. 1670'),
    (8, NULL, NULL, NULL, 'før 1670'), (9, NULL, NULL, NULL, 'mellem 1670 og 1675')) x(nr, v, ot, oi, r)
   WHERE f.subjekt_type = 'family';
-- Nogle vælger en påstand, der skjules: de mister deres dato.
UPDATE conclusion c SET valgt_assertion_id = 100000 + c.target_id * 10 + 7 FROM fact f WHERE c.target_type = 'fact' AND f.id = c.target_id AND f.subjekt_type = 'family' AND f.id % 80 = 0;
-- Stemplerne på familiernes fakta: hver tredje berørte får en af fem andre tekster, resten en af de ti faste (også årbogens navn og intet stempel).
UPDATE conclusion c SET blaastemplet_af = CASE WHEN x.nr % 3 = 0 THEN (ARRAY['Prøvetekst','DAA 1939 Prøvetekst','Redaktør Prøvetekst','DAA 1939-1','redaktør'])[1 + x.nr / 3 % 5]
    ELSE (ARRAY['Redaktør','Redaktør (strukturel)','Redaktør (korroboration)','fact-create-v1','relation-person-create-v1','Opus-escalated','DAA 2018-20','DAA 2012-2014','DAA 1939',NULL])[1 + (x.nr - x.nr / 3) % 10] END
  FROM (SELECT k.id, row_number() OVER (PARTITION BY f.faktatype IN ('vielse', 'skilsmisse') AND k.status IS DISTINCT FROM 'tilbagetrukket' AND NOT family_offentlig(f.subjekt_id)
      AND private.family_par_offentligt(f.subjekt_id) ORDER BY k.id) AS nr FROM fact f JOIN conclusion k ON k.target_type = 'fact' AND k.target_id = f.id WHERE f.subjekt_type = 'family') x
 WHERE c.id = x.id;
INSERT INTO place(id, navn, type) VALUES (-1, 'Prøveby', 'by');
INSERT INTO place_navneform(id, place_id, navneform, detalje, oprindelse) SELECT -id, -1, 'Prøveby ' || id, 'gade ' || id, 'redaktion' FROM fact WHERE subjekt_type = 'family' OR id % 9 = 0;
INSERT INTO fact_stedform(fact_id, navneform_id) SELECT id, -id FROM fact WHERE subjekt_type = 'family' OR id % 9 = 0;
INSERT INTO auth.users(id, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'km-redaktion@km.invalid');
INSERT INTO profiles(id, rolle, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'redaktion', 'km-redaktion@km.invalid') ON CONFLICT (id) DO UPDATE SET rolle = 'redaktion';
COMMIT;
SQL
ider() { q "$dbd" -At -v rolle="$1" -v uid="$2" -f tests/sql/fixtures/vielse-synlighed-ider.sql; }
MEDLEM=00000000-0000-0000-0000-000000000001; REDAKTION=11000000-0000-0000-0000-00000000ca03
ider anon '' > "$tmp/anon.foer"; ider authenticated "$MEDLEM" > "$tmp/medlem.foer"; ider authenticated "$REDAKTION" > "$tmp/redaktion.foer"
q "$dbd" -At > "$tmp/ventet" <<'SQL'
WITH nye AS (SELECT f.id FROM fact f JOIN family g ON g.id = f.subjekt_id WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse')
  AND NOT family_offentlig(g.id) AND NOT EXISTS (SELECT 1 FROM conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket')
  AND (SELECT count(*) >= 2 AND bool_and(person_offentlig(m.person_id)) FROM family_member m WHERE m.family_id = g.id AND m.rolle = 'partner'))
SELECT l FROM (SELECT 'assertion|' || a.id AS l FROM assertion a JOIN nye ON a.target_type = 'fact' AND a.target_id = nye.id
    WHERE a.vaerdi_tekst IS NOT NULL OR a.objekt_type IS NOT NULL OR a.date_raw = 'f. 1670'
  UNION ALL SELECT 'uden_dato|' || nye.id FROM nye JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = nye.id AND c.valgt_assertion_id = 100000 + nye.id * 10 + 7
  UNION ALL SELECT 'stempel|' || nye.id FROM nye JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = nye.id
    WHERE c.blaastemplet_af IN ('Prøvetekst','DAA 1939 Prøvetekst','Redaktør Prøvetekst','DAA 1939-1','redaktør')
  UNION ALL SELECT 'fact_stedform|' || id FROM nye UNION ALL SELECT 'place_navneform|' || -id FROM nye) x ORDER BY l COLLATE "C";
SQL
uden=$(grep -c '^uden_dato|' "$tmp/ventet" || true); stempler=$(grep -c '^stempel|' "$tmp/ventet" || true)
grep -vE '^(uden_dato|stempel)\|' "$tmp/ventet" > "$tmp/ventet.alt"; mv "$tmp/ventet.alt" "$tmp/ventet"
antal=$(grep -c '^assertion|' "$tmp/ventet" || true); steder=$(grep -c '^fact_stedform|' "$tmp/ventet" || true)
[ "$steder" -ge 10 ] || fail "testdata giver kun $steder berørte vielser og skilsmisser; prøven beviser for lidt"
q "$dbd" -At -1 -f "$ddl/foer.sql" > "$tmp/foer.txt"
grep -qx "ANTAL paastande_skjules $antal" "$tmp/foer.txt" && grep -qx "ANTAL steddetaljer_skjules $steder" "$tmp/foer.txt" || { cat "$tmp/foer.txt" >&2; fail "foer.sql tæller ikke $antal påstande og $steder steddetaljer"; }
# Udrulningen stopper, når en vielse ville miste sin dato, og når et stempel har en anden tekst end de faste, hver med sit eget flag. Teksten nævnes aldrig.
[ "$uden" -gt 0 ] && grep -qx "ANTAL vielser_uden_dato $uden" "$tmp/foer.txt" || fail "foer.sql tæller ikke $uden vielser uden dato"
[ "$stempler" -eq 5 ] && grep -qx "ANTAL andre_stempler $stempler" "$tmp/foer.txt" || { cat "$tmp/foer.txt" >&2; fail "foer.sql tæller ikke $stempler stempler med anden tekst"; }
foer() { q "$dbd" -At -1 -c "SELECT set_config('vtddl.uden_dato', '$1', true), set_config('vtddl.blaastemplet', '$2', true)" -f "$ddl/foer.sql" 2>&1; }
stopper() {  # <uden_dato> <blaastemplet> <meldingens begyndelse>
  if out=$(foer "$1" "$2"); then fail "foer.sql stopper ikke med $3"; fi
  grep -qF "$3" <<<"$out" && ! grep -qE 'f[.] 1670|Prøvetekst|DAA 1939' <<<"$out" || { echo "$out" >&2; fail "foer.sql stopper ikke med $3 og kun et antal"; }
}
stopper stop stop "VT_FOER_UDEN_DATO: $uden vielser"
stopper stop ok "VT_FOER_UDEN_DATO: $uden vielser"
stopper ok stop "VT_FOER_BLAASTEMPLET: $stempler vielser"
foer ok ok | grep -q '^OK foer: ' || fail "foer.sql stopper, selv om begge dele er godtaget"
# Den korte kontrol, som prod-scriptet kører med låsene: rød uden politikkerne, grøn med dem.
if out=$(q "$dbd" -1 -f "$ddl/foer.sql" -f "$tmp/foer-politikker.sql" -f "$ddl/kort.sql" 2>&1); then fail "kort.sql er grøn uden politikkerne"; fi
grep -qF 'VT_KORT_GAEST: gæsten ser 2 af 2, der skal ses, og 1 af 1, der skal skjules' <<<"$out" || { echo "$out" >&2; fail "kort.sql fejler ikke med VT_KORT_GAEST uden politikkerne"; }
out=$(psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbd" -c BEGIN -f "$ddl/foer.sql" -f "$tmp/deploy.sql" -f "$ddl/kort.sql" -c ROLLBACK 2>&1) || { tail -5 <<<"$out" >&2; fail "kort.sql er rød med politikkerne"; }
deploy "$dbd"
groen "$dbd"
ider anon '' > "$tmp/anon.efter"; ider authenticated "$MEDLEM" > "$tmp/medlem.efter"; ider authenticated "$REDAKTION" > "$tmp/redaktion.efter"
for k in anon medlem; do
  { LC_ALL=C comm -23 "$tmp/$k.foer" "$tmp/$k.efter" | cmp - "$tmp/ventet"; } >&2 || fail "$k mister ikke præcis de ventede rækker"
  [ -z "$(LC_ALL=C comm -13 "$tmp/$k.foer" "$tmp/$k.efter")" ] || fail "rækker er kommet til for $k"
done
grep -q '^fact_stedform|' "$tmp/redaktion.foer" && cmp "$tmp/redaktion.foer" "$tmp/redaktion.efter" >&2 || fail "redaktøren ser ikke det samme som før"
q "$dbd" -At -1 -f "$ddl/gaest.sql" | grep -q "^ANTAL vielser_og_skilsmisser_trods_skjult_barn $steder$" || fail "gaest.sql er ikke grøn med data"
echo "OK 8 gæst og medlem mister præcis $antal påstande og $steder steddetaljer; redaktøren ser det samme; udrulningen stopper ved $uden vielser uden dato og ved $stempler andre stempler"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv, $dbi og $dbd"
echo "OK test-vielse-tekst-upgrade"
