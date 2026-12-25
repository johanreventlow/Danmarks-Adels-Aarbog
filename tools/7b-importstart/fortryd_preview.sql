-- KUN LÆSNING af data (beregningen bruger en midlertidig tabel; transaktionen rulles altid tilbage). Fortrydelsens tal, sum og payload.
-- Brug: -v import_id=<uuid> -v aktoer=<uuid>
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL statement_timeout = '15min';   -- som TIDSGRAENSE_MIN: vejen tilbage må ikke spærres af en travl server
SELECT set_config('request.jwt.claim.sub', :'aktoer', true) \g /dev/null
WITH v AS (SELECT public.red_fortryd_import_preview(:'import_id'::uuid) AS j), i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid)
SELECT jsonb_build_object('preview_sha256', v.j->>'preview_sha256', 'afvigelser', jsonb_array_length(v.j->'afvigelser'),
  'grunde', (SELECT coalesce(jsonb_object_agg(g, n), '{}'::jsonb) FROM (SELECT coalesce(a->>'grund', 'ukendt') AS g, count(*) AS n FROM jsonb_array_elements(v.j->'afvigelser') a GROUP BY 1) q),
  'payload', jsonb_build_object('status_foer', i.status, 'overgang_nr', (SELECT count(*)::integer FROM private.creation_import_batch c
     JOIN private.reimport_batch b ON b.id = c.batch_id JOIN private.reimport_authorization a ON a.id = b.authorization_id
    WHERE c.import_id = i.id AND a.expected_counts ?| ARRAY['import_activate', 'import_hide', 'import_reverse'])))::text
  FROM v, i;
ROLLBACK;
