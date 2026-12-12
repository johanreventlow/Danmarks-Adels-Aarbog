#!/usr/bin/env bash
# Steder #602: blokken alene på fase 3, hel genkørsel og DDL-fortryd.
# Brug: test-steder-navneform-detalje-upgrade.sh <database-præfiks> 7e712234
# Brug --blokvagt til den statiske prøve alene. Kør fra repo-roden.
# Eksempeldata er opdigtede. Kun lokalt/CI. Ved fejl står de oprettede testbaser tilbage.
set -euo pipefail

fail() { echo "STEDER_NAVNEFORM_DETALJE_UPGRADE_FAIL: $1" >&2; exit 1; }
BLOK=steder-navneform-detalje
ENHED=steder-navneform
FRA="-- BEGIN $BLOK"; TIL="-- END $BLOK"
LAASE=docs/runbooks/2026-12-12-steder-navneform-detalje-laase.sql
EKSKLUSIV=docs/runbooks/2026-12-12-steder-navneform-detalje-eksklusiv.sql
FOER=docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql
FORTRYD=docs/runbooks/2026-12-12-steder-navneform-detalje-ddl-fortryd.sql
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 0) Præcis én blok, sidst i filen. Hver sætning bindes til schema.sql eller den faste transaktionsramme.
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(grep -cxF -- "$FRA" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "$TIL" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "$TIL" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "blokken $BLOK skal stå præcis én gang, sidst i db-migrations.sql"
cat > "$tmp/blokvagt.py" <<'PY'
import re
import sys
from pathlib import Path

schema = Path("schema.sql").read_bytes()
deploy = Path(sys.argv[1]).read_bytes()


def afsnit(fra, til):
    start = schema.index(b"\n" + fra) + 1
    slut = schema.index(b"\n" + til, start) + len(til) + 1
    return schema[start:slut]


def funktion(navn):
    start = re.search(rb"^CREATE OR REPLACE FUNCTION " + re.escape(navn) + rb"\(", schema, re.M).start()
    aabning = re.search(rb" AS (\$[a-z_0-9]*\$)\n", schema[start:])
    tag = aabning[1]
    slut = schema.index(tag + b";\n", start + aabning.end()) + len(tag) + 1
    return schema[start:slut]


forventet = b"\n\n".join([
    b"-- BEGIN steder-navneform-detalje\n"
    b"SET LOCAL lock_timeout = '2s';\n"
    b"SET LOCAL statement_timeout = '30s';\n"
    b"SET LOCAL search_path TO public;",
    re.search(rb"^ALTER TABLE public\.place_navneform ADD COLUMN IF NOT EXISTS detalje_redaktion .*;$", schema, re.M)[0],
    afsnit(b"-- En umarkeret detalje", b"$place_navneform_detalje_data$;"),
    afsnit(b"-- Redaktionens liste over et steds navneformer",
           b"GRANT EXECUTE ON FUNCTION public.red_sted_navneformer(bigint) TO authenticated;"),
    afsnit(b"-- ===== steder-navneform-detalje: ret og fjern detalje",
           b"-- ===== slut: steder-navneform-detalje: ret og fjern detalje ====="),
    afsnit("-- ===== steder-navneform: sammenlægning".encode(),
           "-- ===== slut: steder-navneform: sammenlægning =====".encode()),
    afsnit(b"-- ===== steder-navneform: flyt fakta mellem steder",
           b"-- ===== slut: steder-navneform: flyt fakta ====="),
    funktion(b"red_fortryd_change_set"),
    funktion(b"private.person_purge_undtagelser"),
    b"SET LOCAL search_path TO DEFAULT;\n"
    b"SET LOCAL lock_timeout TO DEFAULT;\n"
    b"SET LOCAL statement_timeout TO DEFAULT;\n"
    b"NOTIFY pgrst, 'reload schema';\n"
    b"-- END steder-navneform-detalje\n",
])
if deploy != forventet:
    sys.exit("Blokken afviger fra schema.sql eller den faste transaktionsramme")
PY
python3 -I "$tmp/blokvagt.py" "$tmp/deploy.sql" || fail "blokvagten afviste blokken"
awk '/^NOTIFY pgrst/ {print "SELECT 1;"} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
if python3 -I "$tmp/blokvagt.py" "$tmp/deploy-ekstra.sql" >/dev/null 2>&1; then
  fail "blokvagten accepterede en ekstra sætning"
fi
echo "OK 0 blokken står sidst og svarer ordret til schema.sql og transaktionsrammen"
if [ "${1:-}" = --blokvagt ]; then
  exit 0
fi

name=${1:?database-praefiks}
base=${2:?base-commit}
[[ "$name" =~ ^[a-z][a-z0-9_]*$ && ${#name} -le 61 ]] || fail "ugyldigt databasepræfiks: $name"
[ "$base" = 7e712234 ] || fail "fase 3-basen skal være 7e712234"
dbf="${name}_f"; dbb="${name}_b"; dbp="${name}_p"; dbu="${name}_u"
dbh="${name}_h"; dbv="${name}_v"; dbr="${name}_r"; dbs="${name}_s"

. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END steder-navneform' ] \
  || fail "basens db-migrations.sql slutter ikke med steder-navneform"

fra="-- BEGIN-VERIFY $ENHED"; til="-- END-VERIFY $ENHED"
awk -v fra="$fra" -v til="$til" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "$fra" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "$til" ] \
  || fail "verify-enheden $ENHED mangler"

p() { psql -X -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
q() { p "$1" -q "${@:2}" >/dev/null; }
a() { p "$1" -Atq -c "$2"; }
deploy() { psql -X -1 -v ON_ERROR_STOP=1 -d "$1" "${@:2}" -f "$LAASE" -f "$FOER" -f "$EKSKLUSIV" -f "$tmp/deploy.sql"; }
kat() { p "$1" -Atq -f tests/sql/inspect-catalog-parity.sql > "$2"; }
unit() {
  local out
  out=$(p "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -Fq "NOTICE:  OK: $ENHED — " <<<"$out" || fail "verify-enhedens OK-linje mangler på $1"
}
afvis() {
  local fejl=$1 out
  shift
  if out=$("$@" 2>&1); then
    fail "kaldet gik igennem, forventede fejl: $fejl"
  fi
  grep -Fq "ERROR:  $fejl" <<<"$out" || { echo "$out" >&2; fail "kaldet fejlede uden: $fejl"; }
}
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}

# 1) Nutidig frisk reference til katalogparitet og verify.
build_start "$dbf"
q "$dbf" -f schema.sql -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
unit "$dbf"
echo "OK 1 nutidig frisk reference"

# 2a) Bind fase 3-kataloget mod en frisk reference fra samme commit.
build_start "$dbb"
q "$dbb" -f "$tmp/base-schema.sql" -f "$tmp/base-db-rls.sql"
kat "$dbb" "$tmp/kat-fase3.txt"
build_start "$dbp"
q "$dbp" -f "$tmp/base-schema.sql" -f "$tmp/base-db-migrations.sql" -f "$tmp/base-db-rls.sql"
kat "$dbp" "$tmp/kat-base.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fase3.txt" "$tmp/kat-base.txt"
createdb --template="$dbp" "$dbv"
createdb --template="$dbp" "$dbr"

# 2b) Fase 3-writeren flytter bogens form til målet og logger både før- og efterbillede.
editor_uid=11000000-0000-0000-0000-00000000ca03
jwt="SELECT set_config('request.jwt.claim.sub', '$editor_uid', true)"
rolle='SET LOCAL ROLE authenticated'
q "$dbp" -1 -f tests/sql/fixtures/kalder-matrix.sql -c 'SELECT pg_temp.km_kaldere()' -f - <<'SQL'
INSERT INTO public.place(id, navn, type) VALUES (-9510, 'Klintedal', 'by'), (-9511, 'Toftevang', 'by');
INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse)
VALUES (-9510, -9510, 'Klintedal Kirke', 'Kirke', 'import');
SQL
q "$dbp" -1 -c "$jwt" -c "$rolle" -c 'SELECT public.red_sammenlaeg_sted(-9510, -9511, NULL, true)'
kvittering=$(a "$dbp" "SELECT id FROM public.change_set WHERE operation = 'steder' AND subjekt_type = 'place' AND subjekt_id = -9511")
[[ "$kvittering" =~ ^[0-9]+$ ]] || fail "sammenlægningen gav ikke én fase 3-kvittering"

efterbillede="SELECT e.efter FROM public.change_event e
                WHERE e.change_set_id = $kvittering AND e.tabel = 'place_navneform' AND e.row_pk = '{\"id\":-9510}'
                  AND e.op = 'UPDATE' AND NOT (e.efter ? 'detalje_redaktion')
                  AND e.foer @> '{\"place_id\":-9510,\"detalje\":\"Kirke\"}'
                  AND e.efter @> '{\"place_id\":-9511,\"detalje\":\"Kirke\"}'"
[ "$(a "$dbp" "SELECT ($efterbillede) = to_jsonb(n) FROM public.place_navneform n WHERE n.id = -9510")" = t ] \
  || fail "fase 3-kvitteringens efterbillede mangler eller matcher ikke den form, der skal rettes"

createdb --template="$dbp" "$dbu"
createdb --template="$dbp" "$dbh"
createdb --template="$dbp" "$dbs"
roed='VERIFY_FAILED: steder-navneform — detalje_redaktion skal være boolean NOT NULL DEFAULT false'
afvis "$roed" p "$dbp" -f "$tmp/v-unit.sql"

# 2c) Førfilen på fase 3. Én gemt efterhash skal standse kæden før deploy, også ved et lukket 7b-vindue.
foer_log=$(p "$dbp" -f "$FOER" 2>&1) || { echo "$foer_log" >&2; fail "førfilen fejlede på fase 3"; }
grep -Fq '7b-efterhash på eksisterende navneformer: 0' <<<"$foer_log" || fail "førfilen viste ikke 0 efterhashes"
q "$dbh" -1 -f - <<'SQL'
-- Syntetisk 7b-ledger med virkelige FK'er og hash beregnet på fase 3-rækken.
INSERT INTO public.source(id, titel, slags, import_key)
VALUES (-9510, 'Toftevangs prøvebog', 'test', 'detalje-upgrade-7b');

DO $fixture_7b$
DECLARE
  v_actor uuid := '11000000-0000-0000-0000-00000000ca03';
  v_cfg jsonb := '{"writer_kind":"structure","structure_profile_version":"fixture-v1"}';
  v_profil_sha text := private.reimport_canonical_json_sha256(v_cfg);
  v_profiler jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'fixture-7b', 'profile_sha256', v_profil_sha));
  v_import uuid;
  v_auth uuid;
  v_batch uuid;
  v_pk jsonb := '{"id":-9510}';
BEGIN
  INSERT INTO private.reimport_writer_profile(source_id, profile_id, profile_version, profile_sha256, writer_config)
  VALUES (-9510, 'fixture-7b', 'fixture-v1', v_profil_sha, v_cfg);
  INSERT INTO private.creation_import(import_key, source_id, profiles, profiles_sha256, status, principal_id,
    vindue_lukket_at, vindue_lukket_grund)
  VALUES ('detalje-upgrade-7b', -9510, v_profiler, private.reimport_canonical_json_sha256(v_profiler), 'skrevet', v_actor,
    now(), 'Syntetisk lukket fortrydelsesvindue')
  RETURNING id INTO v_import;
  INSERT INTO private.reimport_authorization(operation, manifest_sha256, preview_sha256, database_identity,
    source_id, expected_counts, authorized_elements, principal_id, nonce, expires_at, status, consumed_at, profile_id, profile_sha256)
  VALUES ('reimport', repeat('a',64), repeat('b',64), current_database(), -9510, '{}', '{}', v_actor, gen_random_uuid(),
    now() + interval '1 day', 'consumed', now(), 'fixture-7b', v_profil_sha)
  RETURNING id INTO v_auth;
  INSERT INTO private.reimport_batch(authorization_id, manifest_sha256, preview_sha256, principal_id, status,
    expected_counts, observed_counts, finalized_at, source_id, profile_id, profile_sha256)
  VALUES (v_auth, repeat('a',64), repeat('b',64), v_actor, 'finalized', '{}', '{}', now(), -9510, 'fixture-7b', v_profil_sha)
  RETURNING id INTO v_batch;
  INSERT INTO private.creation_import_batch(batch_id, import_id, begin_xid, import_finaliseret)
  VALUES (v_batch, v_import, pg_current_xact_id(), true);
  INSERT INTO private.creation_import_write(import_id, batch_id, seq, tabel, pk, op, klasse, egen, after_sha256)
  VALUES (v_import, v_batch, 1, 'place_navneform', v_pk, 'INSERT', 'slettes', true,
          private.creation_import_after_sha('place_navneform', v_pk));
END
$fixture_7b$;
SQL
afvis 'STEDER_NAVNEFORM_DETALJE_7B_HASH: 1 gemte efterhashes for eksisterende navneformer' \
  deploy "$dbh"
kat "$dbh" "$tmp/kat-hash-afvist.txt"
cmp -s "$tmp/kat-base.txt" "$tmp/kat-hash-afvist.txt" || fail "7b-nulvagten standsede ikke før DDL"
echo "OK 2a–c fase 3-katalog, verify rød og 7b-nulvagt med 0 og 1 efterhash"

# 2d) Én ugyldig før-side uden markørnøgle. Den nuværende bogdetalje er stadig gyldig.
q "$dbs" -1 -f - <<'SQL'
INSERT INTO public.change_set(id, operation, summary) VALUES (-9510, 'steder', 'Syntetisk ugyldigt før-snapshot');
INSERT INTO public.change_event(id, change_set_id, seq, tabel, row_pk, op, foer, efter)
SELECT -9510, -9510, 1, 'place_navneform', jsonb_build_object('id', n.id), 'UPDATE',
       to_jsonb(n) || '{"detalje":"søndre sidegang"}'::jsonb, to_jsonb(n)
  FROM public.place_navneform n WHERE n.id = -9510;
SQL
[ "$(a "$dbs" "SELECT ($efterbillede) = to_jsonb(n) FROM public.place_navneform n WHERE n.id = -9510")" = t ] \
  || fail "snapshotprøven skal have den gyldige fase 3-række"
afvis '55000: STEDER_NAVNEFORM_DETALJE_FOER_SNAPSHOT: foer_ugyldige_detaljer=1, efter_ugyldige_detaljer=0' \
  deploy "$dbs" -v VERBOSITY=verbose
[ "$(a "$dbs" "SELECT count(*) FROM pg_attribute WHERE attrelid = 'public.place_navneform'::regclass
                 AND attname = 'detalje_redaktion' AND NOT attisdropped")" = 0 ] \
  || fail "snapshotvagten standsede ikke før DDL"
kat "$dbs" "$tmp/kat-snapshot-afvist.txt"
cmp -s "$tmp/kat-base.txt" "$tmp/kat-snapshot-afvist.txt" || fail "snapshotvagten ændrede fase 3-kataloget"
echo "OK 2d ugyldigt før-snapshot afviser deploy med 55000 og bevarer fase 3-kataloget"

# 2e) Nutidens blok alene, dernæst én genkørsel.
deploy "$dbp"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt"
[ "$(a "$dbp" "SELECT ($efterbillede) || '{\"detalje_redaktion\":false}'::jsonb = to_jsonb(n)
                  FROM public.place_navneform n WHERE n.id = -9510")" = t ] || fail "bogdetaljen blev ændret ved deploy"
deploy "$dbp"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "anden blokinstallation ændrede kataloget"

# 2f) Samme fase 3-kvittering på to baser. Første fortrydelse genskaber den umarkerede form.
fortryd_merge="SELECT public.red_fortryd_change_set($kvittering, false)"
q "$dbp" -1 -c "$jwt" -c "$rolle" -c "$fortryd_merge"
[ "$(a "$dbp" "SELECT place_id = -9510 AND detalje = 'Kirke' AND NOT detalje_redaktion
                  FROM public.place_navneform WHERE id = -9510")" = t ] || fail "fortryd genskabte ikke bogdetaljen"
[ "$(a "$dbp" "SELECT count(*) FROM public.change_set WHERE reverterer_id = $kvittering")" = 1 ] \
  || fail "fortryd registrerede ikke én kvittering"

deploy "$dbu"
q "$dbu" -1 -c "$jwt" -c "$rolle" -c "SELECT public.red_ret_navneform_detalje(-9510, 'nordre våbenhus')"
q "$dbu" -1 -c "$jwt" -c "$rolle" -c "SELECT public.red_ret_navneform_detalje(-9510, 'Kirke')"
q "$dbu" -f "$FOER" # Begge snapshotsider med markeret fri tekst accepteres.
[ "$(a "$dbu" "SELECT ($efterbillede) || '{\"detalje_redaktion\":true}'::jsonb = to_jsonb(n)
                  FROM public.place_navneform n WHERE n.id = -9510")" = t ] || fail "rettelserne ændrede andet end markøren"
afvis 'FEJL: nyere ændring rører place_navneform/{"id": -9510} — afvist (brug force)' \
  q "$dbu" -1 -c "$jwt" -c "$rolle" -c "$fortryd_merge"
[ "$(a "$dbu" "SELECT count(*) FROM public.change_set WHERE reverterer_id = $kvittering")" = 0 ] \
  || fail "den afviste fortrydelse registrerede en kvittering"
[ "$(a "$dbu" "SELECT ($efterbillede) || '{\"detalje_redaktion\":true}'::jsonb = to_jsonb(n)
                  FROM public.place_navneform n WHERE n.id = -9510")" = t ] || fail "den afviste fortrydelse ændrede formen"
echo "OK 2e–f enkeltblok to gange og fase 3-kvittering med og uden senere rettelse"

# 3) Hel genkørsel to gange. Efter første kørsel lægges fri tekst og en fjernet detalje ind.
q "$dbp" -f db-migrations.sql
unit "$dbp"
q "$dbp" -1 -f - <<'SQL'
INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse, detalje_redaktion) VALUES
  (-9512, -9511, 'Toftevangs tårn', 'søndre sidegang', 'import', true),
  (-9513, -9511, 'Toftevangs klokke', NULL, 'import', true);
SQL
markeringer="SELECT id, detalje, detalje_redaktion FROM public.place_navneform WHERE id IN (-9512, -9513) ORDER BY id"
gemt=$(a "$dbp" "$markeringer")
[ "$gemt" = $'-9513||t\n-9512|søndre sidegang|t' ] || fail "prøverækkerne blev ikke gemt som forventet"
q "$dbp" -f db-migrations.sql -f db-rls.sql
unit "$dbp"
[ "$(a "$dbp" "$markeringer")" = "$gemt" ] || fail "genkørslen ændrede markeret fri detalje eller markeret NULL"
foer_log=$(p "$dbp" -f "$FOER" 2>&1) || { echo "$foer_log" >&2; fail "førfilen fejlede efter DDL"; }
grep -Fq 'Markerede navneformer: 2' <<<"$foer_log" || fail "førfilen viste ikke 2 markerede navneformer efter DDL"
kat "$dbp" "$tmp/kat-hel.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-hel.txt"
echo "OK 3 hele filen to gange, ordrette detaljer og markører, nutidig katalogparitet"

# 4) Fuld nutidig verify på en særskilt fase 3-base opgraderet med blokken alene.
deploy "$dbv"
PGDATABASE="$dbv" p "$dbv" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld nutidig db-verify fejlede"; }
grep -Fq 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -Fq "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"
echo "OK 4 fuld nutidig db-verify"

# 5) DDL-fortryd. Katalogudtrækket ser bort fra layout, så prosrc sammenlignes også.
kroppe() {
  a "$1" "SELECT oid::regprocedure::text, md5(prosrc) FROM pg_proc
           WHERE pronamespace IN ('public'::regnamespace,'private'::regnamespace)
             AND prokind IN ('f','p','w') ORDER BY oid::regprocedure::text COLLATE \"C\"" > "$2"
}
data_og_historik() {
  p "$1" -Atq -f - > "$2" <<'SQL'
SELECT to_jsonb(n) FROM public.place_navneform n ORDER BY id;
SELECT to_jsonb(p) FROM public.place p ORDER BY id;
SELECT to_jsonb(s) FROM public.fact_stedform s ORDER BY fact_id;
SELECT to_jsonb(c) FROM public.change_set c ORDER BY id;
SELECT to_jsonb(e) FROM public.change_event e ORDER BY id;
SQL
}
ddl_afvis() {
  kat "$dbr" "$tmp/kat-for-vagt.txt"
  kroppe "$dbr" "$tmp/kroppe-for-vagt.txt"
  data_og_historik "$dbr" "$tmp/data-for-vagt.txt"
  afvis "STEDER_NAVNEFORM_DETALJE_FORTRYD_$1:" p "$dbr" -1 -f "$FORTRYD"
  kat "$dbr" "$tmp/kat-efter-vagt.txt"
  kroppe "$dbr" "$tmp/kroppe-efter-vagt.txt"
  data_og_historik "$dbr" "$tmp/data-efter-vagt.txt"
  for del in kat kroppe data; do
    cmp -s "$tmp/$del-for-vagt.txt" "$tmp/$del-efter-vagt.txt" || fail "afvist DDL-fortryd ($1) ændrede $del"
  done
}

q "$dbr" -1 -f - <<'SQL'
INSERT INTO public.place(id, navn, type) VALUES (-9520, 'Klintelunde', 'by');
INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse)
VALUES (-9520, -9520, 'Klintelunde Kapel', 'Kapel', 'import');
SQL
kat "$dbr" "$tmp/kat-for-ddl.txt"
kroppe "$dbr" "$tmp/kroppe-for-ddl.txt"
data_og_historik "$dbr" "$tmp/data-for-ddl.txt"
ddl_afvis IKKE_DEPLOYET

deploy "$dbr"
# En markeret række uden snapshots med markørnøglen.
q "$dbr" -c 'UPDATE public.place_navneform SET detalje_redaktion = true WHERE id = -9520'
[ "$(a "$dbr" 'SELECT count(*) FROM public.change_event')" = 0 ] || fail "dataprøven har historik"
ddl_afvis DATA

# Nu kun historik: ingen rækker er markeret. Selv en false-værdi i et snapshot er nok.
q "$dbr" -1 -f - <<'SQL'
UPDATE public.place_navneform SET detalje_redaktion = false WHERE id = -9520;
INSERT INTO public.change_set(id, operation, summary) VALUES (-9520, 'steder', 'Syntetisk snapshotprøve');
INSERT INTO public.change_event(id, change_set_id, seq, tabel, row_pk, op, foer, efter)
SELECT -9520, -9520, 1, 'place_navneform', jsonb_build_object('id', n.id), 'UPDATE',
       to_jsonb(n) - 'detalje_redaktion', to_jsonb(n)
  FROM public.place_navneform n WHERE n.id = -9520;
SQL
[ "$(a "$dbr" 'SELECT count(*) FROM public.place_navneform WHERE detalje_redaktion')" = 0 ] \
  || fail "historikprøven har markerede rækker"
ddl_afvis HISTORIK

# Fjern kun testens egen kunstige historik, og sammenlign derefter med fase 3 før DDL.
q "$dbr" -1 -c 'DELETE FROM public.change_event WHERE id = -9520 AND change_set_id = -9520' \
              -c 'DELETE FROM public.change_set WHERE id = -9520'
q "$dbr" -1 -f "$FORTRYD"
kat "$dbr" "$tmp/kat-fortrudt.txt"
kroppe "$dbr" "$tmp/kroppe-fortrudt.txt"
data_og_historik "$dbr" "$tmp/data-fortrudt.txt"
for del in kat kroppe data; do
  cmp -s "$tmp/$del-for-ddl.txt" "$tmp/$del-fortrudt.txt" || fail "DDL-fortryd genskabte ikke $del fra fase 3"
done
afvis "$roed" p "$dbr" -f "$tmp/v-unit.sql"
deploy "$dbr"
unit "$dbr"
kat "$dbr" "$tmp/kat-geninstalleret.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-geninstalleret.txt"
echo "OK 5 afvisninger uden ændringer, DDL-fortryd til fase 3 og geninstallation"

for d in "$dbf" "$dbb" "$dbp" "$dbu" "$dbh" "$dbv" "$dbr" "$dbs"; do dropdb "$d"; done
echo "OK test-steder-navneform-detalje-upgrade"
