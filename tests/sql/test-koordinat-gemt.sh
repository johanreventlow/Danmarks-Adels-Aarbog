#!/usr/bin/env bash
# #622 trin 3 (R38-25): de gemte slægtled og bognumre er altid rigtige, også når genopbygningen ikke kan køre.
#   bash tests/sql/test-koordinat-gemt.sh <databasepræfiks>
# Bygger <præfiks>_kg (bootstrap + schema.sql + db-rls.sql) med opdigtede data og bruger RIGTIGE commits: den udskudte trigger kører ikke ved
# ROLLBACK. Basen slettes til sidst; scriptet nægter at køre, hvis den findes i forvejen.
set -euo pipefail
cd "$(dirname "$0")/../.."
pfx=${1:?brug: test-koordinat-gemt.sh <databasepræfiks>}
[[ $pfx =~ ^[a-z][a-z0-9_]{0,40}$ ]] || { echo "KOORDINAT_GEMT_FEJL: ugyldigt præfiks" >&2; exit 1; }
db="${pfx}_kg"; tmp=$(mktemp -d); oprettet=0
fail() { echo "KOORDINAT_GEMT_FEJL: $*" >&2; exit 1; }
cleanup() { rc=$?; wait 2>/dev/null || true; [ "$oprettet" = 0 ] || dropdb "$db" 2>/dev/null || true; rm -rf "$tmp"; exit $rc; }
trap cleanup EXIT
createdb "$db" || fail "basen $db kan ikke oprettes"; oprettet=1
p() { env -u PGOPTIONS psql -Xq -v ON_ERROR_STOP=1 -d "$db" "$@"; }
a() { p -At -c "$1"; }
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do
  p -f "$f" > /dev/null 2> "$tmp/err" || { grep -v NOTICE "$tmp/err" | tail -5 >&2; fail "$f"; }
done
p -v n=300 -f tests/sql/fixtures/adgangsregel-622-data.sql > /dev/null 2> "$tmp/err" || { tail -5 "$tmp/err" >&2; fail "data"; }
p -f tests/sql/fixtures/koordinat-gemt-data.sql > /dev/null 2> "$tmp/err" || { grep -v NOTICE "$tmp/err" | tail -5 >&2; fail "placeringer"; }

# Svaret for rollen i sessionen mod en ny beregning med samme synlighed. Gæst, medlem og redaktør.
cat > "$tmp/facit.sql" <<'SQL'
CREATE SCHEMA kg;
CREATE FUNCTION kg.ens() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT (SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY person_id,source_id),'[]') FROM public.public_person_source_coordinates() r)
       = (SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY person_id,source_id),'[]') FROM private.person_kilde_koordinat_beregn() r
           WHERE public.current_rolle()='redaktion' OR public.entitet_offentlig('person',r.person_id)) $$;
CREATE FUNCTION kg.gemt() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT NOT EXISTS (SELECT * FROM private.person_kilde_koordinat EXCEPT ALL SELECT * FROM private.person_kilde_koordinat_beregn())
     AND NOT EXISTS (SELECT * FROM private.person_kilde_koordinat_beregn() EXCEPT ALL SELECT * FROM private.person_kilde_koordinat) $$;
CREATE FUNCTION kg.maerker() RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT count(*) FROM private.koordinat_foraeldet $$;
-- kræv(navn, mærker, gemt): svaret skal ALTID være rigtigt; mærker og tabellens tilstand som angivet (NULL = ligegyldigt).
CREATE FUNCTION kg.kraev(p_navn text,p_maerker bigint,p_gemt boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF NOT kg.ens() THEN RAISE EXCEPTION 'TEST_FAILED %: forkert svar',p_navn; END IF;
  IF p_maerker IS NOT NULL AND kg.maerker()<>p_maerker THEN RAISE EXCEPTION 'TEST_FAILED %: % mærker, ventede %',p_navn,kg.maerker(),p_maerker; END IF;
  IF p_gemt IS NOT NULL AND kg.gemt()<>p_gemt THEN RAISE EXCEPTION 'TEST_FAILED %: gemt=beregnet er %',p_navn,kg.gemt(); END IF;
END $$;
GRANT USAGE ON SCHEMA kg TO anon,authenticated;
CREATE TABLE kg.v AS SELECT person_id p,source_id k FROM private.person_kilde_koordinat
  WHERE provenance_kind='legacy_external_id' AND public.entitet_offentlig('person',person_id) ORDER BY 1,2 LIMIT 1;
CREATE FUNCTION kg.ret(n int) RETURNS void LANGUAGE sql AS $$ UPDATE public.person_external_id SET nr=n FROM kg.v WHERE person_id=v.p AND source_id=v.k $$;
CREATE FUNCTION kg.nr() RETURNS int LANGUAGE sql STABLE AS $$ SELECT printed_number FROM public.public_person_source_coordinates(),kg.v WHERE person_id=v.p AND source_id=v.k $$;
SQL
p -f "$tmp/facit.sql" > /dev/null

[ "$(a "SELECT count(*)>=20 AND count(*) FILTER (WHERE provenance_kind='placement')>=20 FROM private.person_kilde_koordinat")" = t ] || fail "for få rækker i data"
[ "$(a "SELECT count(*)>0 FROM private.person_kilde_koordinat WHERE NOT public.entitet_offentlig('person',person_id)")" = t ] || fail "data mangler skjulte personer"
red="SELECT set_config('request.jwt.claim.sub','a1500000-0000-0000-0000-000000000150',false)"
a "SELECT kg.kraev('gæst',0,true)" > /dev/null
p -At -c "$red" -c "SELECT kg.kraev('redaktør',0,true)" > /dev/null
[ "$(p -At -c "$red" -c "SELECT count(*)=(SELECT count(*) FROM private.person_kilde_koordinat) FROM public.public_person_source_coordinates()" | tail -1)" = t ] || fail "redaktøren ser ikke alle"
[ "$(p -At -c "SET ROLE anon" -c "SELECT count(*) FROM public.public_person_source_coordinates()")" = "$(a "SELECT count(*) FROM private.person_kilde_koordinat WHERE public.entitet_offentlig('person',person_id)")" ] || fail "gæstens antal"
echo "OK svar_ens_for_gaest_og_redaktoer"

# Hver tabel: mærket sættes i transaktionen, svaret er rigtigt, og commit bygger om.
for t in person_external_id person_lineage_membership person_slaegt_membership lineage_scheme_entry lineage_scheme_entry_lineage \
  private.source_persona_placement private.source_persona_placement_decision private.source_record_placement \
  private.source_record_placement_decision private.source_persona_identity private.source_record private.source_record_occurrence \
  private.source_record_anchor_event private.narrative_record_publication narrative source; do
  # INSERT, UPDATE og TRUNCATE dækkes af tgtype i verify-enheden slaegtled-gemt-622.
  p > /dev/null 2> "$tmp/err" <<SQL || { cat "$tmp/err" >&2; fail "tabellen $t"; }
BEGIN; DELETE FROM $t WHERE false; SELECT kg.kraev('$t',1,NULL); COMMIT; SELECT kg.kraev('$t efter commit',0,true);
SQL
done
echo "OK alle_16_tabeller_saetter_maerket"

p > /dev/null <<'SQL'
-- En rettelse, der ændrer svaret: rigtig i samme transaktion og efter commit.
BEGIN; SELECT kg.ret(9001); SELECT kg.kraev('rettelse',1,false); COMMIT; SELECT kg.kraev('rettelse efter',0,true);
-- Rollback til savepoint tager mærket med.
BEGIN; SAVEPOINT s; SELECT kg.ret(9002); ROLLBACK TO s; SELECT kg.kraev('savepoint',0,true); COMMIT;
-- Synligheden afgøres ved læsning: en person, der markeres levende, er væk med det samme.
BEGIN; UPDATE person SET levende=true FROM kg.v WHERE id=v.p;
DO $$ BEGIN IF kg.nr() IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED levende vises'; END IF; END $$; ROLLBACK;
-- En ren biografirettelse sætter intet mærke; et ændret privat gør. Samme kolonner som red_upsert_narrativ skriver.
BEGIN; UPDATE narrative SET tekst=coalesce(tekst,'')||' x',privat=privat; SELECT kg.kraev('biografi',0,true);
UPDATE narrative SET privat=NOT coalesce(privat,false); SELECT kg.kraev('privat',1,NULL); ROLLBACK;
UPDATE narrative SET source_id=source_id,tekst=tekst; -- uændrede felter er intet mærke
BEGIN; INSERT INTO source(id,titel) VALUES(622001,'prøve'); COMMIT;
BEGIN; UPDATE narrative SET source_id=622001 WHERE id=(SELECT min(id) FROM narrative); SELECT kg.kraev('biografiens kilde',1,NULL); ROLLBACK;
BEGIN; UPDATE source SET titel='x'; SELECT kg.kraev('kildens titel',0,true);
UPDATE source SET sidekort='[{"pdf_fra":1,"pdf_til":2,"trykt_fra":5}]' WHERE id=622001; SELECT kg.kraev('kildens sidekort',1,NULL); ROLLBACK;
-- En session, der springer almindelige triggere over, sætter også mærket og bygger om.
BEGIN; SET LOCAL session_replication_role=replica; SELECT kg.ret(9005);
SELECT kg.kraev('replica',1,NULL); COMMIT; SELECT kg.kraev('replica efter commit',0,true);
-- Bygget med en anden beregning: forfra, selv om intet mærke står, og tabellen har en forkert værdi.
BEGIN; UPDATE private.koordinat_tilstand SET version='x'; UPDATE private.person_kilde_koordinat k SET printed_number=777777 FROM kg.v WHERE k.person_id=v.p;
SELECT kg.kraev('forkert version',0,false);
DO $$ BEGIN IF kg.nr() IS NOT DISTINCT FROM 777777 THEN RAISE EXCEPTION 'TEST_FAILED forkert version: gammelt svar'; END IF; END $$; ROLLBACK;
-- En hjælpefunktion er omdøbt, og versionslisten er glemt: forfra, ikke en fejl hos læseren.
BEGIN; ALTER FUNCTION private.record_key_uden_bognoegle(text) RENAME TO proeve_omdoebt;
CREATE FUNCTION private.record_key_uden_bognoegle(text,boolean DEFAULT true) RETURNS boolean LANGUAGE sql AS 'SELECT private.proeve_omdoebt($1)';
UPDATE private.person_kilde_koordinat k SET printed_number=777777 FROM kg.v WHERE k.person_id=v.p;
DO $$ BEGIN IF private.koordinat_version() IS NOT NULL OR kg.nr() IS NOT DISTINCT FROM 777777 THEN
  RAISE EXCEPTION 'TEST_FAILED manglende hjælpefunktion'; END IF; END $$; ROLLBACK;
-- Aldrig bygget eller tom: forfra, aldrig et tomt svar.
BEGIN; DELETE FROM private.person_kilde_koordinat; DELETE FROM private.koordinat_tilstand; SELECT kg.kraev('aldrig bygget',0,false); ROLLBACK;
-- Uden for READ COMMITTED bygges der ikke om; mærket står.
BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT kg.ret(9003); COMMIT; SELECT kg.kraev('repeatable read',1,false);
SELECT kg.ret(9004); SELECT kg.kraev('næste rettelse bygger om',0,true);
SQL
echo "OK rettelser_savepoint_synlighed_isolation"

# Fejl og afbrydelse i genopbygningen: rettelsen gemmes, og læseren får den nye værdi.
p > /dev/null 2> "$tmp/fejl" <<'SQL'
ALTER TABLE private.person_kilde_koordinat ADD CONSTRAINT proeve CHECK (printed_number<>9006);
SELECT kg.ret(9006); SELECT kg.kraev('fejl',1,false);
DO $$ BEGIN IF kg.nr()<>9006 THEN RAISE EXCEPTION 'TEST_FAILED fejl: værdien'; END IF; END $$;
ALTER TABLE private.person_kilde_koordinat DROP CONSTRAINT proeve;
CREATE FUNCTION kg.sov() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_sleep(5); RETURN NULL; END $$;
CREATE TRIGGER sov BEFORE DELETE ON private.koordinat_foraeldet FOR EACH STATEMENT EXECUTE FUNCTION kg.sov();
BEGIN; SELECT kg.ret(9007); SET LOCAL statement_timeout='300ms'; SET CONSTRAINTS ALL IMMEDIATE; SET LOCAL statement_timeout=0; COMMIT;
DROP TRIGGER sov ON private.koordinat_foraeldet;
SELECT kg.kraev('afbrudt',NULL,false);
SELECT kg.ret(9008); SELECT kg.kraev('bygger om igen',0,true);
SQL
grep -q 'KOORDINAT_GENOPBYG_FEJL 23514' "$tmp/fejl" || fail "fejlen blev aldrig udløst"
grep -q 'KOORDINAT_GENOPBYG_FEJL 57014' "$tmp/fejl" || fail "afbrydelsen blev aldrig udløst"
echo "OK fejl_og_afbrydelse_vaelter_ikke_rettelsen"

# Under en import står hverken mærket eller koordinaterne på skrivelisten, og importens indstilling er uændret bagefter.
p > /dev/null <<'SQL'
BEGIN; SELECT set_config('app.creation_import_batch','x',true);
CREATE TEMP TABLE foer AS SELECT count(*) n FROM private.creation_import_write;
INSERT INTO private.koordinat_foraeldet SELECT pg_current_xact_id() WHERE false;
DELETE FROM person_slaegt_membership WHERE false; SET CONSTRAINTS ALL IMMEDIATE;
DO $$ BEGIN
  IF current_setting('app.creation_import_batch')<>'x' OR (SELECT count(*) FROM private.creation_import_write)<>(SELECT n FROM foer) OR kg.maerker()<>0 THEN
    RAISE EXCEPTION 'TEST_FAILED skriveliste'; END IF; END $$; ROLLBACK;
SQL
echo "OK uden_om_importens_skriveliste"

# Styret samtidighed. En rådgivende lås (6220) holder genopbygningen fast mellem mærkernes sletning og beregningen.
vent() { for _ in $(seq 1 300); do [ "$(a "$1")" = t ] && return 0; sleep 0.1; done; return 1; }
laas="EXISTS (SELECT 1 FROM pg_locks WHERE locktype='advisory' AND objid=6220"
forloeb() {  # $1 = ventende antal mærker bagefter
  p -c "BEGIN; SELECT pg_advisory_xact_lock(6220); SELECT pg_sleep(60)" > /dev/null 2>&1 & local h=$!
  vent "SELECT $laas AND granted)" || fail "holderen startede ikke"
  p -c "SELECT kg.ret($2)" > "$tmp/s1" 2>&1 & local s1=$!
  vent "SELECT $laas AND NOT granted)" || fail "genopbygningen nåede ikke pausen"
  p -c "UPDATE public.person_external_id x SET slaegtled_lokal=$2 FROM kg.v WHERE x.person_id<>v.p AND x.source_id=v.k" > "$tmp/s2" 2>&1 || fail "samtidig rettelse"
  a "SELECT kg.kraev('mens der bygges',NULL,NULL)" > /dev/null
  a "SELECT pg_terminate_backend(pid) FROM pg_locks WHERE locktype='advisory' AND objid=6220 AND granted" > /dev/null
  wait $h 2>/dev/null || true; wait $s1 || { cat "$tmp/s1" >&2; fail "rettelsen under bygning"; }
}
a "SELECT pg_get_functiondef('private.koordinat_genopbyg()'::regprocedure)" > "$tmp/rigtig.sql"
grep -q 'DELETE FROM private.koordinat_foraeldet;' "$tmp/rigtig.sql" || fail "genopbygningens krop er ændret; ret testen"
sed 's/DELETE FROM private.koordinat_foraeldet;/& PERFORM pg_advisory_xact_lock(6220);/' "$tmp/rigtig.sql" > "$tmp/pause.sql"
p -f "$tmp/pause.sql" > /dev/null
forloeb 1 9009
a "SELECT kg.kraev('rettet under bygning',1,NULL)" > /dev/null
# Modprøve: slettes mærkerne EFTER beregningen, går den samtidige rettelse tabt. Fanger testen det ikke, er den for svag.
python3 - "$tmp/rigtig.sql" "$tmp/omvendt.sql" <<'PY'
import sys
s=open(sys.argv[1]).read(); d='DELETE FROM private.koordinat_foraeldet;'
s=s.replace(d,''); a='WHEN NOT MATCHED BY SOURCE THEN DELETE;'; assert s.count(a)==1
open(sys.argv[2],'w').write(s.replace(a,a+' PERFORM pg_advisory_xact_lock(6220); '+d))
PY
p -f "$tmp/omvendt.sql" > /dev/null; forloeb 0 9010
[ "$(a "SELECT kg.ens()")" = f ] || fail "modprøven med omvendt rækkefølge blev ikke fanget"
p -f "$tmp/rigtig.sql" -c "SELECT private.koordinat_genopbyg()" > /dev/null; a "SELECT kg.kraev('rigtig igen',0,true)" > /dev/null
echo "OK samtidig_rettelse_beholder_sit_maerke"
echo "KOORDINAT_GEMT_OK"
