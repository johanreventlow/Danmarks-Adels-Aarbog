#!/usr/bin/env bash
# Sletning af bogens tekst (#883): opgraderingen af prod med blokken bogtekst-sletning. Brug fra repo-roden på en lokal, disponibel server:
#   bash tests/sql/test-bogtekst-upgrade.sh <database-præfiks>
# Blokken lægges på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD, verify-enheden skal være grøn, og
# personsletningen skal dække bogens tekst på den opgraderede base. Tilbagerulningen skal give basens katalog igen og nægte, når en kilde er
# mærket eller noget er dækket.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes, og kun her: tools/bogtekst-sletning-ddl/synk.py læser linjen og
# skriver tilbagerulningens gamle kroppe og før-kontrollens summer om. Kør det bagefter; trin 0 stopper, hvis noget mangler.
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls · <præfiks>_p prods base med blokken
#   · <præfiks>_v hele db-verify med blokken · <præfiks>_i prods base, hvor blokken import-dato-omkring er rullet tilbage
#   · <præfiks>_t_… testgrupperne fra test-bogtekst.sh på den opgraderede base.
set -euo pipefail
PROD_SQL=9bd43fed68203b48aef2f7616195df02bf739643     # det commit, hvis SQL er i prod (hele id'et)

name=${1:?database-praefiks}
fail() { echo "BOGTEKST_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"
blok=bogtekst-sletning
ddl=tools/bogtekst-sletning-ddl
fortryd=docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql
forrige=import-dato-omkring        # blokken før denne; dens egen upgrade-test kører ikke længere

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blok, verify-enhed, før-kontrol, tilbagerulning og kørescript er ens med schema.sql byte for byte; blokken står præcis én gang og
#    sidst, uden egen transaktionsstyring; verify-enheden står sidst i db-verify.sql; og HEAD har ingen anden blok, som basen mangler.
python3 -I "$ddl/synk.py" --tjek || fail "blokken er ikke ens med schema.sql"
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
# Tilbagerulningen skal nægte med en bestemt kode og ikke ændre noget.
naegter() {  # <base> <kode> [<sql før tilbagerulningen, i samme transaktion>]
  local out
  katalog "$1" "$tmp/naegt.kat"
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -c "${3:-SELECT 1}" -f "$fortryd" 2>&1 >/dev/null); then fail "tilbagerulningen nægtede ikke ($2)"; fi
  grep -qF "$2" <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen fejlede uden $2"; }
  paritet "$tmp/naegt.kat" "$1" "tilbagerulningen nægtede, men ændrede kataloget"
}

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

# 2) Prods base: enheden er rød, før blokken er kørt, og før-kontrollen er grøn.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done
roed "$dbp"
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn på prods base"
echo "OK 2 verify-enheden er rød og før-kontrollen grøn på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base. Første gang spærrer den ikke for læsning
#    af en eneste tabel, der fandtes i forvejen, og for skrivning kun i de elleve, runbooken nævner.
psql -X -1 -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/deploy.sql" -c "SELECT DISTINCT 'laas ' || c.oid::regclass || ' ' || (l.mode = 'AccessExclusiveLock')
    FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm')
     AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock') AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace)
     AND c.relname NOT LIKE 'bogtekst_%'" 2> "$tmp/deploy.log" > "$tmp/laase.txt" || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $dbp"; }
LC_ALL=C sort "$tmp/laase.txt" > "$tmp/laase.sorteret"     # basens egen sortering skifter fra maskine til maskine
diff - "$tmp/laase.sorteret" >&2 <<'LAASE' || fail "blokken tager andre låse, end runbooken lover"
laas haendelse false
laas lineage false
laas lineage_scheme false
laas lineage_scheme_entry false
laas private.interpretation_observation false
laas private.reimport_authorization false
laas private.source_observation false
laas private.source_observation_text false
laas private.source_record_anchor_event false
laas private.source_record_placement false
laas source false
LAASE
groen "$dbp"
paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "anden kørsel af blokken ændrer kataloget"
out=$(q "$dbp" -At -f "$ddl/foer.sql" 2>&1) && fail "foer.sql er grøn med blokken"
grep -qF BT_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden BT_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn, kun de ventede låse"

# 4) Verify-enheden fanger en mangelfuld blok: hver fejl lægges ind i en transaktion, som enheden afbryder.
fanger() {  # <ventet tekst> <sql>
  local out
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$dbp" -c "$2" -f "$tmp/enhed.sql" 2>&1 >/dev/null); then fail "enheden er grøn efter: $2"; fi
  grep -F "VERIFY_FAILED: $blok — " <<<"$out" | grep -qF -- "$1" || { echo "$out" >&2; fail "enheden fejler ikke med »$1« efter: $2"; }
}
fanger 'bogtekst_normal(text) mangler' 'DROP FUNCTION private.bogtekst_normal(text)'
fanger 'afvigende krop' "CREATE OR REPLACE FUNCTION private.bogtekst_steder() RETURNS TABLE(tabel text, kolonne text, handling text, begrundelse text) LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS 'SELECT NULL::text,NULL::text,NULL::text,NULL::text'"
fanger 'afvigende krop' 'ALTER FUNCTION private.bogtekst_udfoer(jsonb) SECURITY INVOKER'
fanger 'afvigende EXECUTE' 'GRANT EXECUTE ON FUNCTION private.bogtekst_udfoer(jsonb) TO authenticated'
fanger 'afvigende EXECUTE' 'GRANT EXECUTE ON FUNCTION public.red_slet_kildetekst_uddrag(jsonb) TO anon'
fanger 'afvigende EXECUTE' 'REVOKE EXECUTE ON FUNCTION public.red_slet_kildetekst_uddrag(jsonb) FROM authenticated'
fanger 'mere end én form' "CREATE FUNCTION private.person_purge_preview_fra_plan(bigint,jsonb) RETURNS jsonb LANGUAGE sql AS 'SELECT NULL::jsonb'"
fanger 'ukendte funktioner' "CREATE FUNCTION private.bogtekst_ekstra() RETURNS int LANGUAGE sql AS 'SELECT 1'"
fanger 'andre end bogtekst_udfoer' "CREATE FUNCTION private.giv_lov() RETURNS void LANGUAGE sql AS 'DELETE FROM private.bogtekst_tilladelse'"
fanger 'skriver i private.bogtekst_sletbar' "CREATE FUNCTION public.maerk(bigint) RETURNS void LANGUAGE sql AS 'INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (\$1,''x'')'"
fanger 'præcis de seks værn' "CREATE FUNCTION private.vaern_nr_syv() RETURNS boolean LANGUAGE sql AS 'SELECT private.bogtekst_daekning_tilladt(NULL,NULL,NULL)'"
fanger 'forkert RLS eller rettigheder' 'ALTER TABLE private.bogtekst_sletbar DISABLE ROW LEVEL SECURITY'
fanger 'forkert RLS eller rettigheder' 'GRANT SELECT ON private.bogtekst_tilladelse TO service_role'
fanger 'triggerne på private.bogtekst_sletbar' 'DROP TRIGGER trg_bogtekst_sletbar_append_only ON private.bogtekst_sletbar'
fanger 'triggerne på private.bogtekst_tilladelse' 'ALTER TABLE private.bogtekst_tilladelse DISABLE TRIGGER trg_creation_import'
fanger 'er ikke tom' "INSERT INTO private.bogtekst_tilladelse VALUES (pg_current_xact_id(),pg_backend_pid(),'public.note','{\"id\":1}')"
fanger 'de ti tabeller' 'DROP TRIGGER trg_bogtekst_indsaet ON public.haendelse'
fanger 'trg_reimport_authorization_tekst' 'DROP TRIGGER trg_reimport_authorization_tekst ON private.reimport_authorization'
fanger 'ix_source_observation_occurrence' 'DROP INDEX private.ix_source_observation_occurrence'
paritet "$tmp/blok.kat" "$dbp" "prøverne ændrede kataloget"
echo "OK 4 verify-enheden fanger 19 bevidste fejl"

# 5) Personsletningen på den OPGRADEREDE base: testgrupperne fra test-bogtekst.sh kører på en kopi af den i stedet for på en frisk base.
#    slet dækker bogens tekst om personen og sammenligner alle andre før og efter; kildetekst gør det for en post uden profil.
#    laesere kalder hver læser af teksten før og efter.
createdb -T "$dbp" "$dbv"
BOGTEKST_BASE=$dbv bash tests/sql/test-bogtekst.sh "${name}_t" register vaern slet kildetekst laesere > "$tmp/grupper.log" 2>&1 \
  || { tail -20 "$tmp/grupper.log" >&2; fail "en testgruppe fejlede på den opgraderede base"; }
grep -qx BOGTEKST_OK "$tmp/grupper.log" || fail "testgrupperne nåede ikke til enden"
n=$(q "${name}_t_slet" -At -c "SELECT count(*) FROM private.source_record_occurrence WHERE strpos(verbatim_text, '█') > 0")
[ "$n" -gt 0 ] || fail "personsletningen dækkede ingen tekst på den opgraderede base"
echo "OK 5 personsletningen dækker bogens tekst på den opgraderede base ($n poster med dækning)"

# 6) Tilbagerulningen nægter, når en kilde er mærket, og når noget er dækket. Ellers giver den basens katalog, og blokken kan lægges på igen.
naegter "${name}_t_tmpl" BT_FORTRYD_MAERKET
naegter "${name}_t_slet" BT_FORTRYD_DAEKKET 'ALTER TABLE private.bogtekst_sletbar DISABLE TRIGGER USER; DELETE FROM private.bogtekst_sletbar'
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"
roed "$dbp"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn efter tilbagerulningen"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 6 tilbagerulningen nægter, når den skal; ellers giver den basens katalog, og blokken kan lægges på igen"

# 7) Hele db-migrations.sql og db-rls.sql oveni giver samme katalog (ældre blokke sætter gamle kroppe tilbage undervejs), og hele db-verify er grøn.
for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbv" "$fil"; done
paritet "$tmp/frisk.kat" "$dbv" "hele migrationen oven på blokken afviger fra en frisk base"
out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
if grep -q 'VERIFY_FAILED' <<<"$out"; then grep 'VERIFY_FAILED' <<<"$out" >&2; fail "db-verify melder fejl på den opgraderede base"; fi
grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden på den opgraderede base"
echo "OK 7 hele db-verify er grøn på den opgraderede base"

# 8) Den forrige blok kan stadig rulles tilbage på prods base; dens egen upgrade-test kører ikke længere (tests/ikke-i-ci.txt).
out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "docs/runbooks/2026-12-25-$forrige-ddl-fortryd.sql" -f "docs/runbooks/2026-12-25-$forrige-foer.sql" 2>&1) \
  || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $forrige fejlede på prods base"; }
grep -q '^OK foer: ' <<<"$out" || fail "før-kontrollen for $forrige er ikke grøn efter tilbagerulningen"
echo "OK 8 tilbagerulningen af $forrige virker på prods base"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv, $dbi og ${name}_t_*"
echo "OK test-bogtekst-upgrade"
