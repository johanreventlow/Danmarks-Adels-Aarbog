-- SKRIVER KUN PLANNER-STATISTIK, ingen data (7b L1b). Kaldes af driveren med --apply før en tung læsning, når der er skrevet siden sidst.
-- Hvorfor: private.import_daekning (dækningsgaten og red_import_skrevet) gik i stå i over 5 minutter på en base uden statistik lige efter store
-- indsættelser og tog sekunder efter ANALYZE; prods statement_timeout er 2 minutter, og autovacuum når det ikke altid.
-- Samme liste rækker til udvælgerne: efter S5 med 1.380 poster gav udvaelg_fact_create.sql ikke svar på 55 minutter uden statistik og på 6 sekunder med.
-- Rettigheder: rollen skal eje tabellerne (i prod postgres, som også kører udvælgerne) eller være superuser. Uden dem springer ANALYZE kun over
-- med en WARNING; derfor kontrolleres ejerskabet først, og kæden stopper (KAEDE_ANALYSE_FEJL). Ét udsagn pr. tabel, så tidsgrænsen gælder pr. tabel.
-- Listen er basistabellerne bag import_daekning; tests/sql/test-import-udvaelg.py holder den mod funktionens krop.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -f rygrad_analyse.sql   Output: {"analyseret": <antal tabeller>}
\set QUIET on
SELECT string_to_array('private.creation_import private.creation_import_batch private.creation_import_disposition private.creation_import_udskudt private.creation_import_write private.interpretation private.interpretation_observation private.interpretation_party private.reimport_event private.source_mention private.source_observation private.source_persona_identity private.source_persona_mention private.source_record private.source_record_anchor_event private.source_record_occurrence public.relation', ' ')::text AS tabeller \gset
SELECT coalesce(string_agg(t, ', '), '') AS mangler FROM unnest(:'tabeller'::text[]) t JOIN pg_catalog.pg_class c ON c.oid = t::regclass
 WHERE NOT pg_catalog.pg_has_role(c.relowner, 'USAGE') \gset
SELECT :'mangler' <> '' AS stop \gset
\if :stop
DO $$ BEGIN RAISE EXCEPTION 'ANALYSE_RETTIGHED_MANGLER: rollen % ejer ikke dækningens tabeller', current_user; END $$;
\endif
SELECT format('ANALYZE %s', t::regclass) FROM unnest(:'tabeller'::text[]) t \gexec
SELECT jsonb_build_object('analyseret', cardinality(:'tabeller'::text[]))::text;
