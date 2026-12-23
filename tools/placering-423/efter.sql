-- #423 punkt 13: læsende kontrol efter COMMIT. Udskriver kun tal; `FIX423_EFTER tilstand=placeret|uplaceret|blandet`.
\set QUIET on
\set ON_ERROR_STOP on
\set m `cat :'poster_path'`
BEGIN READ ONLY;
SET LOCAL statement_timeout = '15min';
WITH m AS (SELECT :'m'::jsonb AS m), f AS (
  SELECT pe.person_id, pe.source_id, pe.record_key,
         EXISTS (SELECT 1 FROM private.legacy_placement_disposition_current d WHERE d.person_id=pe.person_id
                    AND d.source_id=pe.source_id AND d.disposition='mapped' AND d.is_current) AS mapped,
         (SELECT k.provenance_kind='placement' FROM private.person_kilde_koordinat k
           WHERE k.person_id=pe.person_id AND k.source_id=pe.source_id) AS gemt,
         EXISTS (SELECT 1 FROM private.membership_current_set() c WHERE c.person_id=pe.person_id) AS medlem
    FROM m, public.person_external_id pe
   WHERE pe.source_id=(m.m->>'source_id')::bigint
     AND pe.record_key IN (SELECT p->>'record_key' FROM jsonb_array_elements(m.m->'poster') p)
), t AS (
  SELECT count(*) AS n, count(*) FILTER (WHERE mapped) AS mapped, count(*) FILTER (WHERE gemt) AS gemt,
         count(*) FILTER (WHERE medlem) AS medlem,
         (SELECT jsonb_array_length(m.m->'poster') FROM m) AS ventet,
         (SELECT count(*) FROM private.koordinat_foraeldet) AS maerker,
         (SELECT count(*) FROM public.person_external_id pe, m,
                 LATERAL private.narrative_record_state(pe.person_id,pe.source_id,pe.record_key) s
           WHERE pe.source_id=(m.m->>'source_id')::bigint AND pe.record_key IS NOT NULL
             AND s->>'publication_status'='stale_published') AS foraeldet
    FROM f)
SELECT format('ANTAL poster=%s mapped=%s medlem=%s gemte_koordinater=%s koordinat_maerker=%s foraeldede=%s', n, mapped, medlem,
              gemt, maerker, foraeldet)
       ||E'\nFIX423_EFTER tilstand='||CASE
         WHEN n<>ventet OR maerker<>0 OR foraeldet<>0 THEN 'blandet'
         WHEN mapped=n AND medlem=n AND gemt=n THEN 'placeret'
         WHEN mapped=0 AND medlem=0 AND gemt=0 THEN 'uplaceret'
         ELSE 'blandet' END
  FROM t;
COMMIT;
