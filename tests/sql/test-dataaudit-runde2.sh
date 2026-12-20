#!/usr/bin/env bash
# Lokal øvelse af docs/runbooks/2026-12-20-dataaudit-runde2.sql på en frisk, syntetisk base (ikke prod, ikke i CI).
# Basen rummer kun runbookens egne id'er; navne er opdigtede. Prøver: prøve + fortryd + ROLLBACK, kørsel + COMMIT,
# afvist gentagelse, fortryd af en committet kørsel, og at en ændret forudsætning stopper uden skrivning.
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${PGHOST:-}" in ""|localhost|127.0.0.1|/*) ;; *) echo "DAR2_TEST: afviser ikke-lokal PGHOST" >&2; exit 2;; esac
unset PGOPTIONS
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
db="dar2_test_$$_$RANDOM"; K=docs/runbooks/2026-12-20-dataaudit-runde2.sql
fail() { echo "DAR2_TEST_FAIL: $1 (base $db står tilbage)" >&2; exit 1; }
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" >/dev/null 2>"$tmpd/err" || { tail -8 "$tmpd/err" >&2; fail "opsætning"; }; }
a() { psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
createdb "$db"
q -f tests/sql/evidence-promotion-bootstrap.sql
q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
q -f schema.sql; q -f db-rls.sql
{ cat tests/sql/fixtures/kalder-matrix.sql; echo "SELECT pg_temp.km_kaldere();"; } > "$tmpd/km.sql"; q -f "$tmpd/km.sql"
cat > "$tmpd/fix.sql" <<'SQL'
BEGIN;
INSERT INTO source(id, slags, titel, udgave) VALUES (3, 'DAA-udgave', 'Gammel', 'Gammel') ON CONFLICT (id) DO NOTHING;
UPDATE source SET slags = 'DAA-udgave', sidekort = '[{"pdf_fra":490,"pdf_til":545,"trykt_fra":1}]' WHERE id = 3;
INSERT INTO source(id, slags, titel, udgave) VALUES (1, 'DAA-udgave', 'Ny', 'Ny') ON CONFLICT (id) DO UPDATE SET slags = 'DAA-udgave', sidekort = NULL;
INSERT INTO person(id, levende) SELECT x, false FROM unnest(ARRAY[948, 1116, 1129, 1406, 1727, 1047, 108, 637, 1000, 1492, 116, 645, 1038, 1518, 1045, 1526, 662]) x;
INSERT INTO relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', 1492, 'person', 637, 'samme_som'),
  ('person', 1518, 'person', 645, 'samme_som'), ('person', 1526, 'person', 662, 'samme_som');
INSERT INTO place(id, navn, type) VALUES (134, 'Bordesholm', 'by'), (38, 'Egernførde', 'by'), (43, 'Neustadt', NULL), (44, 'Neustadt Kirke', NULL);
INSERT INTO family(id) VALUES (659), (79), (414), (87), (441), (450);
INSERT INTO family_member(family_id, person_id, rolle) VALUES (659, 1406, 'partner'), (659, 1727, 'partner'), (79, 108, 'partner'), (79, 637, 'partner'), (414, 1000, 'partner'),
  (414, 1492, 'partner'), (87, 116, 'partner'), (87, 645, 'partner'), (441, 1038, 'partner'), (441, 1518, 'partner'), (450, 1045, 'partner'), (450, 1526, 'partner');
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (9327, 'person', 948, 'død', NULL), (9727, 'person', 1116, 'titel', NULL),
  (9764, 'person', 1129, 'titel', NULL), (11985, 'family', 659, 'vielse', 134), (9464, 'person', 1047, 'navn', NULL),
  (329, 'person', 108, 'floruit', NULL), (330, 'person', 108, 'død', NULL), (353, 'person', 116, 'begravelse', 44), (9460, 'person', 1045, 'begravelse', 38);
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max) VALUES
  (11729, 'fact', 9327, NULL, 'afgik 1746 - uklart om fratrædelse eller dødsfald', '1746-01-01', '1746-12-31'),
  (12129, 'fact', 9727, E'hert.\nmeklenborg-schwerinsk Landraad', NULL, NULL, NULL), (12166, 'fact', 9764, E'Ritmester i Rauchs\ngev. Rytterreg.', NULL, NULL, NULL),
  (14656, 'fact', 11985, NULL, '4 Sept. 1862', '1862-09-04', '1862-09-04'), (11866, 'fact', 9464, 'Margrethe', NULL, NULL, NULL);
INSERT INTO citation(id, assertion_id, source_id, citat_tekst) VALUES (1, 11729, 3, NULL), (2, 12129, 3, NULL), (3, 12166, 3, NULL), (4, 14656, 3, NULL),
  (11104, 11866, 3, rpad('Opdigtet citat fra en anden post', 198, '.'));
INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', 9327, 11729, 'afklaret'), ('fact', 9727, 12129, 'afklaret'),
  ('fact', 9764, 12166, 'afklaret'), ('fact', 11985, 14656, 'afklaret'), ('fact', 9464, 11866, 'afklaret'),
  ('fact', 329, NULL, 'tilbagetrukket'), ('fact', 330, NULL, 'tilbagetrukket'), ('fact', 353, NULL, 'tilbagetrukket'), ('fact', 9460, NULL, 'tilbagetrukket');
INSERT INTO narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (716, 'person', 1047, 3, 'Margrethe, f. 1609 † 1632; opdigtet resten.'),
  (948, 'person', 948, 3, 'afgik 1746 som Hofdame i Plön'), (108, 'person', 108, 1, 'Opdigtet, levede 1564, † ca. 1620.'),
  (669, 'person', 1000, 3, 'Opdigtet † o. 1625.'), (116, 'person', 116, 1, 'Opdigtet, bisat i Neustadt Kirke.'),
  (707, 'person', 1038, 3, 'Opdigtet, bgr. i Neustadt.'), (714, 'person', 1045, 3, 'Opdigtet, bgr. 11 Apr. 1661 i Ekernförde.');
INSERT INTO haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, span_start, span_laengde, klausul, kategori, date_raw, fact_id, pass_version)
  VALUES (2541, 'person', 948, 948, 'prøve', 0, 29, 'afgik 1746 som Hofdame i Plön', 'personligt', '1746', 9327, 'prøve');
SELECT setval(pg_get_serial_sequence('public.'||t,'id'), 900000) FROM unnest(ARRAY['fact','assertion','citation','conclusion']) t;
COMMIT;
SQL
q -f "$tmpd/fix.sql"
koer() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$1" > "$tmpd/ud" 2>&1; }
{ cat $K; echo "COMMIT;"; } > "$tmpd/koersel.sql"
aftryk() { a "SELECT md5(string_agg(t, '|' ORDER BY t)) FROM (SELECT to_jsonb(x)::text t FROM conclusion x UNION ALL SELECT to_jsonb(x)::text FROM assertion x
  UNION ALL SELECT to_jsonb(x)::text FROM citation x UNION ALL SELECT to_jsonb(x)::text FROM fact x UNION ALL SELECT to_jsonb(x)::text FROM relation x
  UNION ALL SELECT to_jsonb(x)::text FROM family_member x UNION ALL SELECT to_jsonb(x)::text FROM person x UNION ALL SELECT to_jsonb(x)::text FROM place x
  UNION ALL SELECT to_jsonb(x)::text FROM place_navneform x UNION ALL SELECT to_jsonb(x)::text FROM estate x UNION ALL SELECT to_jsonb(x)::text FROM haendelse x) z"; }
foer=$(aftryk)
W=tools/dataaudit/rettelser/runde2.zsh
mkdir "$tmpd/hjem"  # wrapperen læser ~/.Renviron; her en falsk, der peger på testbasen
printf 'SUPABASE_HOST=%s\nSUPABASE_USER=%s\nSUPABASE_PASSWORD=%s\nSUPABASE_DB=%s\nSUPABASE_SSLMODE=disable\n' "$(a 'SHOW unix_socket_directories' | cut -d, -f1)" "$(a 'SELECT current_user')" "${PGPASSWORD:-ubrugt}" "$db" > "$tmpd/hjem/.Renviron"
w() { HOME="$tmpd/hjem" zsh $W "$1" > "$tmpd/ud" 2>&1; }
w --proeve || { tail -5 "$tmpd/ud"; fail "prøven fejlede"; }
grep -q PROEVE_OK "$tmpd/ud" || fail "ingen PROEVE_OK"
[ "$(aftryk)" = "$foer" ] || fail "prøven ændrede data"
[ "$(a "SELECT count(*) FROM change_set WHERE summary LIKE 'dataaudit-20261220b:%'")" = 0 ] || fail "prøven efterlod ændringssæt"
q -c "UPDATE fact SET sted_id = NULL WHERE id = 11985"; midt=$(aftryk)
if koer "$tmpd/koersel.sql"; then fail "ændret forudsætning skulle stoppe"; fi
grep -q DAR2_FORUDSAETNING "$tmpd/ud" || fail "forkert stopgrund"; [ "$(aftryk)" = "$midt" ] || fail "stoppet kørsel skrev"
q -c "UPDATE fact SET sted_id = 134 WHERE id = 11985"; [ "$(aftryk)" = "$foer" ] || fail "testens egen tilbagestilling"
if w --jeg-mener-det; then fail "kørsel uden backup skulle stoppe"; fi; grep -q "ingen backup" "$tmpd/ud" || fail "forkert stopgrund uden backup"
w --backup && grep -q BACKUP_OK "$tmpd/ud" || fail "backup"
w --jeg-mener-det || { tail -5 "$tmpd/ud"; fail "kørslen fejlede"; }
[ "$(grep -cE '^ +[0-9]+ \| +[0-9]+ \|' "$tmpd/ud")" = 11 ] || fail "forventede 11 resultatlinjer"
if koer "$tmpd/koersel.sql"; then fail "gentagelsen skulle stoppe"; fi
grep -q DAR2_ALLEREDE "$tmpd/ud" || fail "forkert stopgrund ved gentagelse"
w --fortryd || { tail -5 "$tmpd/ud"; fail "fortryd fejlede"; }
grep -q "FORTRUDT: 11" "$tmpd/ud" || fail "fortrød ikke 11 sæt"
[ "$(aftryk)" = "$foer" ] || fail "fortryd genskabte ikke alt"
dropdb "$db"
echo "DAR2_TEST_OK: prøve uændret, stop ved afvigelse, kørsel, gentagelse afvist, fortryd præcis"
