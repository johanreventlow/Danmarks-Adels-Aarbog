#!/usr/bin/env bash
# Lokal øvelse af docs/runbooks/2026-12-20-dataaudit-runde3.sql på en syntetisk base med prods SQL (ikke prod, ikke i CI).
# Basen bygges fra e17adaac (før blokken biografi-forlaengelse), så wrapperen prøver både blokken og data. Prøver: prøve +
# fortryd + ROLLBACK, stop ved ændret forudsætning og ved funktionsdrift, backup-krav, kørsel, afvist gentagelse og fortryd.
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${PGHOST:-}" in ""|localhost|127.0.0.1|/*) ;; *) echo "DAR3_TEST: afviser ikke-lokal PGHOST" >&2; exit 2;; esac
unset PGOPTIONS
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
db="dar3_test_$$_$RANDOM"; W=tools/dataaudit/rettelser/runde3.zsh; BASE=e17adaac
fail() { echo "DAR3_TEST_FAIL: $1 (base $db står tilbage)" >&2; tail -5 "$tmpd/ud" >&2 || true; exit 1; }
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" >/dev/null 2>"$tmpd/ud" || fail "opsætning"; }
a() { psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
createdb "$db"
q -f tests/sql/evidence-promotion-bootstrap.sql
q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
for f in schema.sql db-rls.sql; do git show "$BASE:$f" > "$tmpd/$f"; q -f "$tmpd/$f"; done
{ cat tests/sql/fixtures/kalder-matrix.sql; echo "SELECT pg_temp.km_kaldere();"; } > "$tmpd/km.sql"; q -f "$tmpd/km.sql"
{
  echo "BEGIN;"
  # Kontrakttestens frøfunktioner for en kildepost med identitet og publiceret tekst, her på kilde 1.
  sed -n '/^CREATE FUNCTION pg_temp.task2_seed_record(/,/^\$task2_seed_binding_event\$;/p' tests/sql/test-narrative-record-contract.sql | sed 's/-91521001/1/g'
  cat <<'SQL'
INSERT INTO auth.users(id, email) VALUES ('15200000-0000-0000-0000-000000000001', 'dar3@test.invalid') ON CONFLICT DO NOTHING;
INSERT INTO source(id, slags, titel, udgave, aar) VALUES (1, 'DAA-udgave', 'Ny', 'Ny', 2020), (3, 'DAA-udgave', 'Gammel', 'Gammel', 1939)
  ON CONFLICT (id) DO UPDATE SET slags = 'DAA-udgave';
UPDATE source SET sidekort = '[{"pdf_fra":490,"pdf_til":545,"trykt_fra":1}]' WHERE id = 3;
INSERT INTO person(id, levende) SELECT x, false FROM unnest(ARRAY[6, 662, 1045, 1526]) x;
INSERT INTO change_set(id, operation, summary) VALUES (1, 'prøve', 'opdigtet grundlinje');
INSERT INTO private.extraction_run(id, source_id, run_key, schema_version, extractor_version, profile_version, input_sha256, manifest)
  VALUES ('15210000-0000-0000-0000-000000000002', 1, 'dar3', '1', 'dar3', 'dar3', repeat('1', 64), '{}');
INSERT INTO private.source_rendition(id, source_id, rendition_key, rendition_kind, content_sha256, metadata)
  VALUES ('15210000-0000-0000-0000-000000000003', 1, 'dar3', 'text_layer', repeat('2', 64), '{}');
INSERT INTO slaegt(id, navn, sorteringsnavn, slug) VALUES (91, 'Opdigtet', 'Opdigtet', 'opdigtet-dar3');
INSERT INTO lineage_scheme(id, slaegt_id, source_id, kind, label) VALUES (91, 91, 1, 'stamtavle', 'Opdigtet');
INSERT INTO lineage_scheme_entry(id, scheme_id, slaegt_id, code, label, sort_order) VALUES (91, 91, 91, 'A', 'Linje A', 1);
SELECT pg_temp.task2_seed_record('15230000-0000-0000-0000-000000000001', 'I-103', '15230000-0000-0000-0000-000000000002',
  '15230000-0000-0000-0000-000000000003', '15230000-0000-0000-0000-000000000004', 115);
SELECT pg_temp.task2_seed_identity('15230000-0000-0000-0000-000000000001', '15230000-0000-0000-0000-000000000004',
  '15230000-0000-0000-0000-000000000005', '15230000-0000-0000-0000-000000000006', '15230000-0000-0000-0000-000000000007',
  '15230000-0000-0000-0000-000000000008', '15230000-0000-0000-0000-000000000009', 6, 'principal_member', 91);
SELECT pg_temp.task2_seed_binding_event(6, 'I-103', '15230000-0000-0000-0000-00000000000a', 6, 'published',
  '15230000-0000-0000-0000-00000000000b', 'published', rpad('Detlef til Lammershagen, opdigtet resten', 377, '.') || 'Gift 1673', NULL);
INSERT INTO haendelse(subjekt_type, subjekt_id, narrative_id, noegle, span_start, span_laengde, klausul)
  SELECT 'person', 6, 6, 'h' || x, x, 9, substr((SELECT tekst FROM narrative WHERE id = 6), x + 1, 9) FROM unnest(ARRAY[0, 10, 20, 30, 40, 50, 377]) x;
INSERT INTO relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', 1526, 'person', 662, 'samme_som');
INSERT INTO narrative(id, subjekt_type, subjekt_id, source_id, tekst)
  VALUES (714, 'person', 1045, 3, 'Opdigtet, g. m. Henning Pogwisch til Grünholz (Grønholt) † 1660, bgr. 11 Apr. 1661.');
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype) VALUES (11199, 'person', 1526, 'navn'), (12906, 'person', 1526, 'begravelse');
SELECT setval(pg_get_serial_sequence('public.' || t, 'id'), 900000) FROM unnest(ARRAY['fact', 'assertion', 'citation', 'conclusion', 'change_set']) t;
COMMIT;
SQL
} > "$tmpd/fix.sql"
# Skriverne kræver kontrakt 2, som prod har; den syntetiske base har ingen cutover-kvittering.
q -c "CREATE OR REPLACE FUNCTION public.narrative_record_contract_version() RETURNS integer LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS 'SELECT 2'"
q -f "$tmpd/fix.sql"
aftryk() { a "SELECT md5(string_agg(t, '|' ORDER BY t)) FROM (SELECT to_jsonb(x)::text t FROM conclusion x UNION ALL SELECT to_jsonb(x)::text FROM assertion x
  UNION ALL SELECT to_jsonb(x)::text FROM citation x UNION ALL SELECT to_jsonb(x)::text FROM fact x UNION ALL SELECT to_jsonb(x)::text FROM relation x
  UNION ALL SELECT to_jsonb(x)::text FROM person x UNION ALL SELECT to_jsonb(x)::text FROM haendelse x UNION ALL SELECT to_jsonb(x)::text FROM narrative x
  UNION ALL SELECT to_jsonb(x)::text FROM private.narrative_record_publication x) z"; }
funktioner() { a "SELECT md5(string_agg(p.oid::regprocedure::text || md5(p.prosrc), '|' ORDER BY p.oid::regprocedure::text)) FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)"; }
foer=$(aftryk); ffoer=$(funktioner)
mkdir "$tmpd/hjem"  # wrapperen læser ~/.Renviron; her en falsk, der peger på testbasen
printf 'SUPABASE_HOST=%s\nSUPABASE_USER=%s\nSUPABASE_PASSWORD=%s\nSUPABASE_DB=%s\nSUPABASE_SSLMODE=disable\n' "$(a 'SHOW unix_socket_directories' | cut -d, -f1)" "$(a 'SELECT current_user')" "${PGPASSWORD:-ubrugt}" "$db" > "$tmpd/hjem/.Renviron"
w() { HOME="$tmpd/hjem" zsh $W "$1" > "$tmpd/ud" 2>&1; }
uroert() { [ "$(aftryk)" = "$1" ] && [ "$(funktioner)" = "$ffoer" ] || fail "$2"; }
w --proeve || fail "prøven fejlede"
grep -q PROEVE_OK "$tmpd/ud" || fail "ingen PROEVE_OK"
uroert "$foer" "prøven ændrede data eller funktioner"
q -c "UPDATE haendelse SET span_start = 1 WHERE noegle = 'h0'"; midt=$(aftryk)
if w --proeve; then fail "ændret forudsætning skulle stoppe"; fi
grep -q DAR3_FORUDSAETNING "$tmpd/ud" || fail "forkert stopgrund"; uroert "$midt" "stoppet kørsel skrev"
q -c "UPDATE haendelse SET span_start = 0 WHERE noegle = 'h0'"; [ "$(aftryk)" = "$foer" ] || fail "testens egen tilbagestilling"
a "SELECT pg_get_functiondef('private.reverse_narrative_publication_event(uuid,text)'::regprocedure)" > "$tmpd/f.sql"
sed 's/^BEGIN$/BEGIN -- drift/' "$tmpd/f.sql" > "$tmpd/drift.sql"; q -f "$tmpd/drift.sql"
if w --proeve; then fail "funktionsdrift skulle stoppe"; fi
grep -q DAR3_DRIFT "$tmpd/ud" || fail "forkert stopgrund ved drift"
q -f "$tmpd/f.sql"; uroert "$foer" "testens egen tilbagestilling af funktionen"
if w --jeg-mener-det; then fail "kørsel uden backup skulle stoppe"; fi; grep -q "ingen backup" "$tmpd/ud" || fail "forkert stopgrund uden backup"
w --backup && grep -q BACKUP_OK "$tmpd/ud" || fail "backup"
w --jeg-mener-det || fail "kørslen fejlede"
[ "$(grep -cE '^ +[0-9]+ \| +[0-9]+ \|' "$tmpd/ud")" = 2 ] || fail "forventede 2 resultatlinjer"
[ "$(a "SELECT right(tekst, 12) FROM narrative WHERE id = 6")" = "nr. 109-118." ] || fail "biografien er ikke hel"
if w --jeg-mener-det; then fail "gentagelsen skulle stoppe"; fi
grep -q DAR3_ALLEREDE "$tmpd/ud" || fail "forkert stopgrund ved gentagelse"
w --fortryd || fail "fortryd fejlede"
grep -q "FORTRUDT: runde 3" "$tmpd/ud" || fail "fortrød ikke begge"
[ "$(aftryk)" = "$foer" ] || fail "fortryd genskabte ikke alt"
w --jeg-mener-det || fail "ny kørsel efter fortryd fejlede"
w --fortryd || fail "fortryd af den anden kørsel fejlede"
[ "$(aftryk)" = "$foer" ] || fail "anden fortryd genskabte ikke alt"
# Er biografien fortrudt for sig og forlænget af en anden siden, må --fortryd kun tage 1526 med.
w --jeg-mener-det || fail "tredje kørsel fejlede"
red="SELECT set_config('request.jwt.claim.sub', (SELECT id::text FROM profiles WHERE rolle = 'redaktion' ORDER BY id LIMIT 1), false)"
hash="(SELECT private.narrative_record_state(6, 1, 'I-103', false) ->> 'state_sha256')"
q -c "$red" -c "SELECT red_fortryd_person_narrative_publication_event((SELECT id FROM private.narrative_publication_event WHERE narrative_id = 6 AND event_type = 'published_revision' ORDER BY change_set_id DESC LIMIT 1), $hash)"
q -c "$red" -c "SELECT red_revider_publiceret_person_narrative_record(6, 1, 'I-103', (SELECT tekst || ', en andens tekst.' FROM narrative WHERE id = 6), $hash)"
w --fortryd || fail "fortryd efter en andens rettelse fejlede"
[ "$(a "SELECT right(tekst, 16) FROM narrative WHERE id = 6")" = "en andens tekst." ] || fail "fortryd fjernede en andens tekst"
[ "$(a "SELECT count(*) FROM fact WHERE subjekt_id = 1526 AND faktatype = 'død'")" = 0 ] || fail "1526 blev ikke fortrudt"
dropdb "$db"
echo "DAR3_TEST_OK: prøve uændret, stop ved afvigelse og drift, kørsel, gentagelse afvist, fortryd præcis, ny kørsel mulig"
