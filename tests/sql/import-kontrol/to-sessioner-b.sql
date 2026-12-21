-- 7b L1b PR 3, Task 15b (fix 1, N4/I2): session B i to-sessionstesten. Kør som: psql -v runde=1|2 -v kald=<navn> -f to-sessioner-b.sql (efter A's flagfil
-- klarN). Scriptet starter ét kald pr. psql-proces, så de rigtige redaktørwritere kører SAMTIDIG med hinanden og med A's aktivering/skjul.
-- B er en rigtig redaktør (rolle authenticated, redaktionsprofil) og kalder writerne på importens personer og record. Kaldet logges som
-- B_RESULT <navn> <ok|fejl:SQLSTATE> <millisekunder>; en 40P01 er en testfejl (scriptet).
\set ON_ERROR_STOP on
CREATE FUNCTION pg_temp.b_kald(p_navn text,p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE t0 timestamptz:=clock_timestamp(); st text:='ok';
BEGIN
  BEGIN
    PERFORM set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
    SET LOCAL ROLE authenticated;
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN st:='fejl:'||SQLSTATE;
  END;
  RAISE NOTICE 'B_RESULT % % %',p_navn,st,round(extract(epoch from clock_timestamp()-t0)*1000);
END $$;
SELECT (SELECT array_agg((pk->>'id')::bigint ORDER BY id) FROM private.creation_import_write WHERE tabel='person' AND op='INSERT') AS ids \gset
SELECT (:'ids'::bigint[])[1] AS pa, (:'ids'::bigint[])[2] AS pb \gset
SELECT n.source_id AS ns, sr.record_key AS nk FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id
  JOIN private.source_record sr ON sr.id=b.source_record_id WHERE n.subjekt_type='person' AND n.subjekt_id=:pb LIMIT 1 \gset
SELECT (:'kald'='koen') AS k_koen, (:'kald'='privat') AS k_privat, (:'kald'='samme_som') AS k_samme, (:'kald'='narrativ') AS k_narr,
       (:runde=1) AS r1 \gset
\if :k_koen
  \if :r1
    SELECT pg_temp.b_kald('koen',format('SELECT public.red_set_koen(%s,''mand'')',:pa));
  \else
    SELECT pg_temp.b_kald('koen',format('SELECT public.red_set_koen(%s,''kvinde'')',:pa));
  \endif
\endif
\if :k_privat
  SELECT pg_temp.b_kald('privat',format('SELECT public.red_set_privat(%s,false)',:pb));
\endif
\if :k_samme
  SELECT pg_temp.b_kald('samme_som',format('SELECT public.red_samme_som(%s,-990951)',:pb));
\endif
\if :k_narr
  -- En narrativ-writer på importens record med en forkert state-sha: venter på A's recordlås og afvises bagefter med en forretningsfejl
  -- (aldrig 40P01 eller låsetimeout).
  SELECT pg_temp.b_kald('narrativ',format('SELECT public.red_publicer_person_narrative_record(%s,%s,%L,%L)',:pb,:ns,:'nk',repeat('0',64)));
\endif
