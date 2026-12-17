-- 7b L1b PR 3, Task 16b: session B i fortrydelsens to-sessionstest. Kør som: psql -v runde=1|3 -v kald=<navn> -f fortryd-to-sessioner-b.sql
-- (efter A's flagfil klarN). Ét kald pr. psql-proces, så de rigtige redaktørwritere kører samtidigt med hinanden og med A's overgang.
-- Logger B_RESULT <navn> <ok|fejl:SQLSTATE> <millisekunder>; 40P01 og 55P03 er testfejl (scriptet).
--   samme_som: red_fortryd_change_set på et samme_som-sæt (runde 1: cs1 under A's aktivering; runde 3: cs2 under A's fortrydelse)
--   kaploeb:   en anden redaktørs fortrydelse af SAMME import (egen autorisation) blokeres af A og afvises bagefter
--   slet:      red_slet_person_helt på en af importens personer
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
SELECT (:'kald'='samme_som') AS k_samme, (:'kald'='kaploeb') AS k_kap, (:'kald'='slet') AS k_slet, (:'kald'='pre') AS k_pre,
       (:'runde'='1') AS r1 \gset
\if :k_pre
  -- pre (runde p): personsletning af en FREMMED person (uden for importen) og red_decide_relation_interpretations på importens kilde,
  -- begge FØR A's fortrydelse tager sine låse; låsene holdes i to sekunder (flagfilen pre3 siger til A, at de er taget).
  SELECT (SELECT ci.source_id FROM private.creation_import ci WHERE ci.id=(v->>'import')::uuid) AS src FROM public.t2f_ctx WHERE navn='s' \gset
  BEGIN;
  SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
  SELECT private.relation_decision_set(:src)->>'set_sha256' AS h \gset
  SET LOCAL ROLE authenticated;
  SELECT public.red_decide_relation_interpretations(:src,:'h') AS decide_n;
  SELECT public.red_slet_person_helt(-990955,(public.red_slet_person_helt_preview(-990955))->>'sha256') IS NOT NULL AS slettet_fremmed;
  \set sig `touch "$T2S_F.pre3"`
  SELECT pg_sleep(2);
  COMMIT;
  SELECT 'B_RESULT pre ok 2000' AS res;
\endif
\if :k_samme
  \if :r1
    SELECT (SELECT v::text FROM public.t2f_ctx WHERE navn='cs1') AS cs \gset
  \else
    SELECT (SELECT v::text FROM public.t2f_ctx WHERE navn='cs2') AS cs \gset
  \endif
  SELECT pg_temp.b_kald('samme_som',format('SELECT public.red_fortryd_change_set(%s,false)',:'cs'));
\endif
\if :k_kap
  SELECT (v->>'auth') AS au,(v->>'m') AS mm,(v->>'p') AS pp,(v->>'el') AS el FROM public.t2f_ctx WHERE navn='b' \gset
  SELECT (v->>'import') AS imp FROM public.t2f_ctx WHERE navn='s' \gset
  SELECT pg_temp.b_kald('kaploeb',format('SELECT public.red_begin_import_overgang(%L::uuid,%L::uuid,%L,%L)',:'imp',:'au',:'mm',:'pp'));
\endif
\if :k_slet
  SELECT (v->'personer'->>'a')::bigint AS pa FROM public.t2f_ctx WHERE navn='s' \gset
  SELECT pg_temp.b_kald('slet',format('SELECT public.red_slet_person_helt(%s,(public.red_slet_person_helt_preview(%s))->>''sha256'')',:pa,:pa));
\endif
