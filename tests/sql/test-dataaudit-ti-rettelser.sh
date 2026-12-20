#!/usr/bin/env bash
# Lokal øvelse af docs/runbooks/2026-12-20-dataaudit-ti-rettelser.sql på en frisk, syntetisk base (ikke prod, ikke i CI).
# Basen rummer kun runbookens egne id'er; navne er opdigtede. Prøver: prøve + fortryd + ROLLBACK, kørsel + COMMIT,
# afvist gentagelse, fortryd af en committet kørsel, og at en ændret forudsætning stopper uden skrivning.
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${PGHOST:-}" in ""|localhost|127.0.0.1|/*) ;; *) echo "DA10_TEST: afviser ikke-lokal PGHOST" >&2; exit 2;; esac
unset PGOPTIONS
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
db="da10_test_$$_$RANDOM"; K=docs/runbooks/2026-12-20-dataaudit-ti-rettelser.sql
fail() { echo "DA10_TEST_FAIL: $1 (base $db står tilbage)" >&2; exit 1; }
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" >/dev/null 2>"$tmpd/err" || { tail -8 "$tmpd/err" >&2; fail "opsætning"; }; }
a() { psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
createdb "$db"
q -f tests/sql/evidence-promotion-bootstrap.sql
q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
q -f schema.sql; q -f db-rls.sql
{ cat tests/sql/fixtures/kalder-matrix.sql; echo "SELECT pg_temp.km_kaldere();"; } > "$tmpd/km.sql"; q -f "$tmpd/km.sql"
{ echo "BEGIN;"; sed -n '/^-- PLAN-START/,/^-- PLAN-SLUT/p' $K; cat <<'SQL'
INSERT INTO source(id, slags, titel, udgave, sidekort) VALUES (1, 'DAA-udgave', 'Ny', 'Ny', NULL),
  (3, 'DAA-udgave', 'Gammel', 'Gammel', '[{"pdf_fra": 490, "pdf_til": 545, "trykt_fra": 1}]') ON CONFLICT (id) DO NOTHING;
INSERT INTO person(id, levende) SELECT x, false FROM unnest(ARRAY[321,302,762,763,679,731,753,1577,1599,1132,1045,108,116,1035,1514,955,318,319]) x;
INSERT INTO place(id, navn, type) VALUES (5,'Kiel','by'), (38,'Prøveby','by'), (44,'Prøvekirke',NULL), (421,'Prøvestad','by'),
  (871,'Bedstemoderen i Kiel',NULL), (1237,'Quais','gods');
INSERT INTO family(id) VALUES (211), (212), (437);
INSERT INTO family_member(family_id, person_id, rolle, ordinal) VALUES (211,302,'partner',1), (211,762,'partner',1), (212,302,'partner',2),
  (212,763,'partner',2), (211,321,'barn',NULL), (211,318,'barn',NULL), (211,319,'barn',NULL), (437,1035,'partner',1), (437,1514,'partner',1);
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype, sted_id) SELECT fact_id, subjekt_type, subjekt_id, faktatype, sted FROM da10_fakta ON CONFLICT DO NOTHING;
INSERT INTO assertion(id, target_type, target_id, date_raw, date_min, date_max, objekt_type, objekt_id, vaerdi_tekst)
  SELECT aid, 'fact', fact_id, raa, dmin, dmax, CASE WHEN nr = 1 THEN 'family' END, CASE WHEN nr = 1 THEN 211 END, CASE WHEN nr = 1 THEN 'barn' END FROM da10_fakta;
INSERT INTO citation(assertion_id, source_id) SELECT aid, kilde FROM da10_fakta;
INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) SELECT 'fact', fact_id, aid, 'afklaret' FROM da10_fakta;
INSERT INTO relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES
  (2702,'person',1599,'person',753,'samme_som'), (2718,'person',1577,'person',731,'samme_som');
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst) VALUES (14800,'relation',2702,'samme_som'), (14815,'relation',2718,'samme_som');
INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation',2702,14800,'afklaret'), ('relation',2718,14815,'afklaret');
INSERT INTO estate(id, navn, slags, godssted_id) VALUES (256,'Quais','gård',1237);
INSERT INTO relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (2421,'person',955,'estate',256,'ejer');
INSERT INTO assertion(id, target_type, target_id) VALUES (13493,'relation',2421);
INSERT INTO citation(assertion_id, source_id, kvalitet) VALUES (13493,3,'primær');
INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation',2421,13493,'afklaret');
INSERT INTO narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (108,'person',108,1,'Opdigtet prøvetekst.');
INSERT INTO haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, span_start, span_laengde, klausul, kategori, date_raw, fact_id, pass_version)
  VALUES (443,'person',108,108,'prøve',0,8,'Opdigtet','personligt','ca. 1620',330,'prøve');
SELECT setval(pg_get_serial_sequence('public.'||t,'id'), 900000) FROM unnest(ARRAY['fact','assertion','citation','conclusion','relation','place_navneform']) t;
COMMIT;
SQL
} > "$tmpd/fix.sql"; q -f "$tmpd/fix.sql"
koer() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$1" > "$tmpd/ud" 2>&1; }
{ cat $K; echo "COMMIT;"; } > "$tmpd/koersel.sql"
aftryk() { a "SELECT md5(string_agg(t, '|' ORDER BY t)) FROM (SELECT to_jsonb(x)::text t FROM conclusion x UNION ALL SELECT to_jsonb(x)::text FROM assertion x
  UNION ALL SELECT to_jsonb(x)::text FROM citation x UNION ALL SELECT to_jsonb(x)::text FROM fact x UNION ALL SELECT to_jsonb(x)::text FROM relation x
  UNION ALL SELECT to_jsonb(x)::text FROM family_member x UNION ALL SELECT to_jsonb(x)::text FROM person x UNION ALL SELECT to_jsonb(x)::text FROM place x
  UNION ALL SELECT to_jsonb(x)::text FROM place_navneform x UNION ALL SELECT to_jsonb(x)::text FROM estate x UNION ALL SELECT to_jsonb(x)::text FROM haendelse x) z"; }
foer=$(aftryk)
W=tools/dataaudit/rettelser/ti-rettelser.zsh
mkdir "$tmpd/hjem"  # wrapperen læser ~/.Renviron; her en falsk, der peger på testbasen
printf 'SUPABASE_HOST=%s\nSUPABASE_USER=%s\nSUPABASE_PASSWORD=%s\nSUPABASE_DB=%s\nSUPABASE_SSLMODE=disable\n' "$(a 'SHOW unix_socket_directories' | cut -d, -f1)" "$(a 'SELECT current_user')" "${PGPASSWORD:-ubrugt}" "$db" > "$tmpd/hjem/.Renviron"
w() { HOME="$tmpd/hjem" zsh $W "$1" > "$tmpd/ud" 2>&1; }
w --proeve || { tail -5 "$tmpd/ud"; fail "prøven fejlede"; }
grep -q PROEVE_OK "$tmpd/ud" || fail "ingen PROEVE_OK"
[ "$(aftryk)" = "$foer" ] || fail "prøven ændrede data"
[ "$(a "SELECT count(*) FROM change_set WHERE summary LIKE 'dataaudit-20261220:%'")" = 0 ] || fail "prøven efterlod ændringssæt"
q -c "UPDATE estate SET navn = 'Andet' WHERE id = 256"; midt=$(aftryk)
if koer "$tmpd/koersel.sql"; then fail "ændret forudsætning skulle stoppe"; fi
grep -q DA10_FORUDSAETNING "$tmpd/ud" || fail "forkert stopgrund"; [ "$(aftryk)" = "$midt" ] || fail "stoppet kørsel skrev"
q -c "UPDATE estate SET navn = 'Quais' WHERE id = 256"; [ "$(aftryk)" = "$foer" ] || fail "testens egen tilbagestilling"
if w --jeg-mener-det; then fail "kørsel uden backup skulle stoppe"; fi; grep -q "ingen backup" "$tmpd/ud" || fail "forkert stopgrund uden backup"
w --backup && grep -q BACKUP_OK "$tmpd/ud" || fail "backup"
w --jeg-mener-det || { tail -5 "$tmpd/ud"; fail "kørslen fejlede"; }
[ "$(grep -cE '^ +[0-9]+ \| +[0-9]+ \|' "$tmpd/ud")" = 10 ] || fail "forventede ti resultatlinjer"
if koer "$tmpd/koersel.sql"; then fail "gentagelsen skulle stoppe"; fi
grep -q DA10_ALLEREDE "$tmpd/ud" || fail "forkert stopgrund ved gentagelse"
w --fortryd || { tail -5 "$tmpd/ud"; fail "fortryd fejlede"; }
grep -q "FORTRUDT: 10" "$tmpd/ud" || fail "fortrød ikke ti sæt"
[ "$(aftryk)" = "$foer" ] || fail "fortryd genskabte ikke alt"
dropdb "$db"
echo "DA10_TEST_OK: prøve uændret, stop ved afvigelse, kørsel, gentagelse afvist, fortryd præcis"
