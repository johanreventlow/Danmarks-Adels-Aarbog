-- Kortlægning af steder, triggere og læsere af bogens tekst (#883, byggeplanens opgave 3). KUN LÆSNING.
-- Kør mod en lokal base bygget fra repoets SQL (se README.md), aldrig mod prod:
--   psql -X -q -v ON_ERROR_STOP=1 -v ud=<mappe> -d <base> -f kortlaeg.sql
-- Skriver triggere.tsv, kolonner.tsv og laesere.tsv i <mappe> og udskriver adgangskravet og afvigelserne.
\set ON_ERROR_STOP on
\if :{?ud}
\else
  \set ud .
\endif
SET search_path = pg_catalog;
\set fil_kolonner :ud '/kolonner.tsv'
\set fil_triggere :ud '/triggere.tsv'
\set fil_laesere :ud '/laesere.tsv'
\ir kolonnevalg.sql

-- Designets afsnit 3: de steder, det nævner. kolonne NULL = enhver private-kolonne med det navn (de generelle
-- »identitets-, anker-, revisions-, placerings-, promotions-, klausul-, kontrol- og genåbningsrækker«).
CREATE TEMP TABLE afsnit3(tabel text, kolonne text NOT NULL);
INSERT INTO afsnit3 VALUES
  ('private.source_record_occurrence', 'verbatim_text'),
  ('private.source_observation', 'verbatim_text'),
  ('private.source_observation_text', 'verbatim_text'),
  ('private.source_mention', 'verbatim_text'),
  ('private.interpretation', 'value'),
  ('private.interpretation', 'decision_evidence'),
  ('private.reimport_event', 'payload'),
  ('private.reimport_authorization', 'authorized_elements'),
  ('private.reimport_authorization', 'import_metadata'),
  ('private.creation_import_disposition', 'noegle'),
  ('private.creation_import_disposition', 'vaerdi'),
  ('private.creation_import_fortrydelse_raekke', 'raekke'),
  (NULL, 'evidence'), (NULL, 'context'), (NULL, 'basis'), (NULL, 'note'), (NULL, 'mapping'), (NULL, 'expected'),
  (NULL, 'clause_flags');

CREATE TEMP VIEW kolonner_afsnit3 AS
SELECT k.*, EXISTS (SELECT 1 FROM afsnit3 a WHERE a.kolonne = k.kolonne
                     AND (a.tabel = k.tabel OR (a.tabel IS NULL AND k.tabel LIKE 'private.%'))) AS i_afsnit3
  FROM bogtekst_kolonnevalg k;

-- ---------------------------------------------------------------------------------------------- kolonner.tsv
\o :fil_kolonner
COPY (SELECT tabel, kolonne, type, relkind, genereret FROM bogtekst_kolonnevalg
       ORDER BY tabel COLLATE "C", kolonne COLLATE "C") TO STDOUT WITH (FORMAT text, HEADER);
\o

-- ---------------------------------------------------------------------------------------------- triggere.tsv
-- Alle tabeller med mindst én kolonne i kolonner.tsv. trigger_art:
--   vaern_append_only  private.reject_evidence_mutation   (de to værn)
--   vaern_reimport     private.reject_reimport_writer_mutation (de to værn)
--   andet_vaern        fyrer ved UPDATE, er BEFORE eller en constraint-trigger, og funktionen kan rejse en fejl
--   fangst             private.creation_import_capture (AFTER; skriver skrivelisten, kan afvise uklassificerede tabeller)
--   intet_vaern        alle andre (historik, cache, AFTER uden afvisning, eller fyrer ikke ved UPDATE)
CREATE TEMP VIEW triggere AS
SELECT k.tabel, k.oid AS relid, t.tgname::text AS trigger,
       n.nspname || '.' || p.proname AS funktion,
       CASE WHEN t.tgname IS NULL THEN NULL WHEN t.tgtype::int & 64 <> 0 THEN 'INSTEAD OF'
            WHEN t.tgtype::int & 2 <> 0 THEN 'BEFORE' ELSE 'AFTER' END AS tidspunkt,
       CASE WHEN t.tgname IS NOT NULL THEN concat_ws(',',
            CASE WHEN t.tgtype::int & 4 <> 0 THEN 'INSERT' END,
            CASE WHEN t.tgtype::int & 16 <> 0 THEN 'UPDATE' || coalesce('(' || (SELECT string_agg(a.attname, ' ' ORDER BY a.attnum)
                   FROM pg_attribute a WHERE a.attrelid = t.tgrelid AND a.attnum = ANY (t.tgattr::int2[])) || ')', '') END,
            CASE WHEN t.tgtype::int & 8 <> 0 THEN 'DELETE' END,
            CASE WHEN t.tgtype::int & 32 <> 0 THEN 'TRUNCATE' END) END AS haendelser,
       CASE WHEN t.tgname IS NULL THEN NULL WHEN t.tgtype::int & 1 <> 0 THEN 'ROW' ELSE 'STATEMENT' END AS niveau,
       t.tgenabled::text AS enabled,
       CASE WHEN t.tgdeferrable THEN 'ja' WHEN t.tgname IS NOT NULL THEN 'nej' END AS deferrable,
       CASE WHEN t.tginitdeferred THEN 'ja' WHEN t.tgname IS NOT NULL THEN 'nej' END AS udskudt,
       CASE
         WHEN t.tgname IS NULL THEN NULL
         WHEN t.tgtype::int & 16 = 0 THEN 'intet_vaern'
         WHEN n.nspname || '.' || p.proname = 'private.reject_evidence_mutation' THEN 'vaern_append_only'
         WHEN n.nspname || '.' || p.proname = 'private.reject_reimport_writer_mutation' THEN 'vaern_reimport'
         WHEN n.nspname || '.' || p.proname = 'private.creation_import_capture' THEN 'fangst'
         WHEN (t.tgtype::int & 2 <> 0 OR t.tgconstraint <> 0) AND p.prosrc ~* 'raise\s+exception' THEN 'andet_vaern'
         ELSE 'intet_vaern'
       END AS trigger_art
  FROM (SELECT DISTINCT v.tabel, to_regclass(v.tabel)::oid AS oid FROM bogtekst_kolonnevalg v) k
  LEFT JOIN pg_trigger t ON t.tgrelid = k.oid AND NOT t.tgisinternal
  LEFT JOIN pg_proc p ON p.oid = t.tgfoid
  LEFT JOIN pg_namespace n ON n.oid = p.pronamespace;

CREATE TEMP VIEW tabelgruppe AS
SELECT tabel,
       CASE WHEN bool_or(trigger_art IN ('vaern_append_only', 'vaern_reimport') AND haendelser LIKE '%UPDATE%') THEN 'de to værn'
            WHEN bool_or(trigger_art = 'andet_vaern') THEN 'andet værn'
            ELSE 'intet værn' END AS tabelgruppe
  FROM triggere GROUP BY tabel;

\o :fil_triggere
COPY (SELECT t.tabel,
             CASE WHEN EXISTS (SELECT 1 FROM kolonner_afsnit3 k WHERE k.tabel = t.tabel AND k.i_afsnit3) THEN 'ja' ELSE 'nej' END AS i_afsnit3,
             g.tabelgruppe, t.trigger, t.funktion, t.tidspunkt, t.haendelser, t.niveau, t.enabled, t.deferrable, t.udskudt, t.trigger_art
        FROM triggere t JOIN tabelgruppe g USING (tabel)
       ORDER BY t.tabel COLLATE "C", t.trigger COLLATE "C") TO STDOUT WITH (FORMAT text, HEADER);
\o

-- ---------------------------------------------------------------------------------------------- laesere.tsv
-- En funktion er med, hvis prosrc nævner et af ordene (delstreng, uden forskel på store og små bogstaver: hellere for
-- mange). Kolonnerne pr. ord er helordstræf (p_payload tæller ikke som payload); kun_delstreng=ja betyder, at der ingen
-- helordstræf er. sammenligner er en GROV mekanisk markering af, at gemt tekst eller JSON sættes op mod noget andet:
--   tekst     verbatim_text indgår i en sammenligning, strpos/substr eller en kontrolsum
--   manifest  payload/authorized_elements/decision_evidence sammenlignes (IS [NOT] DISTINCT FROM, <>)
CREATE TEMP VIEW laesere AS
SELECT p.oid::regprocedure::text AS signatur, l.lanname::text AS sprog, x.src
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  JOIN pg_language l ON l.oid = p.prolang
  CROSS JOIN LATERAL (SELECT regexp_replace(p.prosrc, '--[^\n]*', '', 'g') AS src) x
 WHERE n.nspname NOT IN ('pg_catalog', 'information_schema') AND n.nspname NOT LIKE 'pg\_%'
   AND (x.src ~* 'payload|authorized_elements|verbatim_text|decision_evidence|interpretation\.value'
        OR (x.src ~* 'interpretation' AND x.src ~* '\mvalue\M'));

\o :fil_laesere
COPY (SELECT signatur, sprog,
             CASE WHEN src ~* '\mpayload\M' THEN 'ja' ELSE 'nej' END AS payload,
             CASE WHEN src ~* '\mauthorized_elements\M' THEN 'ja' ELSE 'nej' END AS authorized_elements,
             CASE WHEN src ~* '\mverbatim_text\M' THEN 'ja' ELSE 'nej' END AS verbatim_text,
             CASE WHEN src ~* '\mdecision_evidence\M' THEN 'ja' ELSE 'nej' END AS decision_evidence,
             CASE WHEN src ~* 'interpretation\.value' OR (src ~* '\minterpretation(_current)?\M' AND src ~* '\mvalue\M') THEN 'ja' ELSE 'nej' END AS interpretation_value,
             CASE WHEN src !~* '\m(payload|authorized_elements|verbatim_text|decision_evidence)\M|interpretation\.value'
                   AND NOT (src ~* '\minterpretation(_current)?\M' AND src ~* '\mvalue\M') THEN 'ja' ELSE 'nej' END AS kun_delstreng,
             concat_ws('+',
               CASE WHEN src ~* '(strpos|substr|substring|digest|sha256|convert_to)\s*\([^;]{0,120}verbatim_text'
                      OR src ~* '\mverbatim_text\M[^;,]{0,60}(is\s+(not\s+)?distinct\s+from|<>)'
                      OR src ~* '(is\s+(not\s+)?distinct\s+from|<>)[^;,]{0,60}\mverbatim_text\M'
                      OR src ~* '\mverbatim_text\M\s*=\s*[a-z_]+\.|=\s*[a-z_]+\.verbatim_text\M' THEN 'tekst' END,
               CASE WHEN src ~* '(\mpayload|\mauthorized_elements|\mdecision_evidence)\M[^;]{0,120}(is\s+(not\s+)?distinct\s+from|<>)'
                      OR src ~* '(is\s+(not\s+)?distinct\s+from|<>)[^;]{0,120}(\mpayload|\mauthorized_elements|\mdecision_evidence)\M' THEN 'manifest' END
             ) AS sammenligner
        FROM laesere ORDER BY signatur COLLATE "C") TO STDOUT WITH (FORMAT text, HEADER);
\o

-- ---------------------------------------------------------------------------------------------- adgangskravet
\echo '== Trin 1: de ti funktioner (navn | antal overbelastninger | signatur -> returtype)'
\pset tuples_only on
\pset format unaligned
SELECT f.navn, count(p.oid), string_agg(p.oid::regprocedure::text || ' -> ' || pg_get_function_result(p.oid), ' ; ')
  FROM unnest(ARRAY['private.reject_evidence_mutation','private.reject_reimport_writer_mutation','private.person_purge_inventar',
         'private.person_purge_kandidatkolonner','private.person_purge_laasemaengder','private.person_purge_preview_fra_plan',
         'private.ensure_reimport_source_evidence','public.red_authorize_reimport','private.navn_i_log_navne',
         'private.navn_i_log_traef']) WITH ORDINALITY f(navn, nr)
  LEFT JOIN (pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace) ON n.nspname || '.' || p.proname = f.navn
 GROUP BY f.navn, f.nr ORDER BY f.nr;

\echo '== Tal'
SELECT 'kolonner=' || count(*) || ' i_afsnit3=' || count(*) FILTER (WHERE i_afsnit3) || ' tabeller=' || count(DISTINCT tabel) FROM kolonner_afsnit3;
SELECT 'tabelgruppe ' || tabelgruppe || '=' || count(*) FROM tabelgruppe GROUP BY tabelgruppe ORDER BY 1;
SELECT 'afsnit3-tabel ' || g.tabel || ' | ' || g.tabelgruppe FROM tabelgruppe g
 WHERE EXISTS (SELECT 1 FROM kolonner_afsnit3 k WHERE k.tabel = g.tabel AND k.i_afsnit3) ORDER BY g.tabel COLLATE "C";

\echo '== Afsnit 3 nævner, men kolonnen findes ikke'
SELECT a.tabel || '.' || a.kolonne FROM afsnit3 a WHERE a.tabel IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM bogtekst_kolonnevalg k WHERE k.tabel = a.tabel AND k.kolonne = a.kolonne);

\echo '== Personsletningens inventar/undtagelser har (private eller narrative), afsnit 3 nævner ikke'
CREATE TEMP VIEW inventar_kolonner AS
SELECT CASE WHEN i.tabel LIKE '%.%' THEN i.tabel ELSE 'public.' || i.tabel END AS tabel, k AS kolonne, i.handling
  FROM private.person_purge_inventar() i CROSS JOIN unnest(i.kolonner) k
UNION ALL
SELECT CASE WHEN u.tabel LIKE '%.%' THEN u.tabel ELSE 'public.' || u.tabel END, u.kolonne, 'undtagelse'
  FROM private.person_purge_undtagelser() u;
SELECT k.tabel || '.' || k.kolonne || ' [' || string_agg(DISTINCT i.handling, ',') || ']'
  FROM kolonner_afsnit3 k JOIN inventar_kolonner i ON i.tabel = k.tabel AND (i.kolonne = k.kolonne OR i.kolonne = '*')
 WHERE NOT k.i_afsnit3 AND k.tabel LIKE 'private.%'
   AND k.type IN ('jsonb', 'json', 'text[]', 'text')
 GROUP BY k.tabel, k.kolonne ORDER BY 1;

\echo '== Private JSON-kolonner uden for afsnit 3'
SELECT tabel || '.' || kolonne FROM kolonner_afsnit3 WHERE NOT i_afsnit3 AND tabel LIKE 'private.%' AND type IN ('jsonb','json') ORDER BY 1;

\echo '== Kolonner i afsnit 3s generelle navne (private)'
SELECT tabel || '.' || kolonne FROM kolonner_afsnit3 WHERE i_afsnit3 ORDER BY 1;

\echo '== kolonner.tsv mod person_purge_kandidatkolonner()'
SELECT 'i kolonner.tsv, ikke kandidatkolonne=' || count(*) FROM bogtekst_kolonnevalg k
 WHERE NOT EXISTS (SELECT 1 FROM private.person_purge_kandidatkolonner() p
   WHERE CASE WHEN p.tabel LIKE '%.%' THEN p.tabel ELSE 'public.' || p.tabel END = k.tabel AND p.kolonne = k.kolonne);
SELECT 'kandidatkolonne-arter: ' || string_agg(art || '=' || n, ' ' ORDER BY art)
  FROM (SELECT p.art, count(*) n FROM private.person_purge_kandidatkolonner() p
         WHERE EXISTS (SELECT 1 FROM bogtekst_kolonnevalg k WHERE k.tabel = CASE WHEN p.tabel LIKE '%.%' THEN p.tabel ELSE 'public.' || p.tabel END AND k.kolonne = p.kolonne)
         GROUP BY p.art) a;

\echo '== Andre typer, der kan bære tekst, men ikke er med'
SELECT coalesce(string_agg(DISTINCT format_type(a.atttypid, NULL), ', '), 'ingen')
  FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace JOIN pg_type t ON t.oid = a.atttypid
 WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p','m') AND a.attnum > 0 AND NOT a.attisdropped
   AND (t.typtype IN ('c','r','m') OR t.typname IN ('tsvector','xml','hstore','char'));

\echo '== Views og politikker, der nævner ordene'
SELECT 'view ' || schemaname || '.' || viewname FROM pg_views WHERE schemaname IN ('public','private')
   AND definition ~* 'payload|authorized_elements|verbatim_text|decision_evidence|interpretation' ORDER BY 1;
SELECT 'politik ' || schemaname || '.' || tablename || ' ' || policyname FROM pg_policies
 WHERE coalesce(qual,'') || coalesce(with_check,'') ~* 'payload|authorized_elements|verbatim_text|decision_evidence|interpretation' ORDER BY 1;
