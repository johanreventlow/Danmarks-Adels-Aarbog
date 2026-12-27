-- Alle gemte kolonner i public og private, der kan bære fri tekst: tekst- og JSON-typer, bytea og arrays af dem
-- (domæner opløses til grundtypen). Læst direkte i pg_attribute. Bruges af kortlaeg.sql (kolonner.tsv) og skal bruges
-- af testen register_daekker_katalog (opgave 4): \ir denne fil, og sammenlign med private.bogtekst_steder().
CREATE TEMP VIEW bogtekst_kolonnevalg AS
WITH RECURSIVE grundtype(start_oid, oid, er_array) AS (
  SELECT t.oid, t.oid, false FROM pg_catalog.pg_type t
  UNION ALL
  SELECT g.start_oid,
         CASE WHEN t.typtype = 'd' THEN t.typbasetype ELSE t.typelem END,
         g.er_array OR t.typtype <> 'd'
    FROM grundtype g
    JOIN pg_catalog.pg_type t ON t.oid = g.oid
   WHERE t.typtype = 'd' OR (t.typcategory = 'A' AND t.typelem <> 0)
)
SELECT n.nspname || '.' || c.relname                    AS tabel,
       a.attname::text                                  AS kolonne,
       pg_catalog.format_type(a.atttypid, a.atttypmod)  AS type,
       c.relkind::text                                  AS relkind,
       CASE WHEN a.attgenerated = '' THEN 'nej' ELSE 'ja' END AS genereret
  FROM pg_catalog.pg_attribute a
  JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname IN ('public', 'private')
   AND c.relkind IN ('r', 'p', 'm')
   AND a.attnum > 0 AND NOT a.attisdropped
   AND EXISTS (SELECT 1 FROM grundtype g JOIN pg_catalog.pg_type b ON b.oid = g.oid
                WHERE g.start_oid = a.atttypid
                  AND b.typname IN ('text', 'varchar', 'bpchar', 'name', 'citext', 'json', 'jsonb', 'bytea'));
