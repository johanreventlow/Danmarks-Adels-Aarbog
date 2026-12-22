-- Opdigtet 7b L1b-fixture til udvælgertesten (Task 20g). Bygger flere importer på forskellige trin i ÉN transaktion og COMMITter,
-- fordi udvælgerne (psql -f i egne forbindelser) kun ser committede data. Kør i en kopi af testdatabasen (createdb -T), aldrig i
-- den delte. Importernes id står i public.udvaelg_test(navn, import_id).
--   godkendelse  import uden godkendelse (S3-batch og poster)       aeg-forud  som godkendelse, men med godkendelse og dispositioner
--   accept       S3-forslag klar til pakke-accept                    kaede      S5 kørt for et udsnit, ægtefæller oprettet, marriage i S3
--   tom          oprettet import uden en eneste post                 genaabnet  S5 og medlemskab i kørsel 1, fortrudt, genåbnet og
--                                                                               S5 igen i kørsel 2 (egne transaktioner efter COMMIT)
BEGIN;
\ir rygrad-fixture.sql
\ir hjaelpere.sql
\ir person-fixture.sql
\ir identitet-fixture.sql
\ir fakta-fixture.sql
\ir koen-fixture.sql
\ir aegtefaelle-fixture.sql
\ir accept-fixture.sql
\ir familie-fixture.sql
\ir fortryd-hjaelpere.sql
\ir aktiver-fixture.sql
\ir fortryd-import-fixture.sql
\ir vindue-hjaelpere.sql
\ir medlemskab-fixture.sql
-- V2 (slutreview): den rigtige import har to profiler med persona_key_prefix (persona-profilen uden dødsgrænse sorterer før rygradsprofilen).
-- Alle importer her får begge, så en udvælger, der tager »den første med præfiks«, giver dødsgrænsen null; driveren sender rygradsprofilens id.
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT p.source_id,'rygrad-persona-v1','rygrad-fixture-v1',private.reimport_canonical_json_sha256(c),c
FROM pg_temp.rygrad_profil() p CROSS JOIN LATERAL (SELECT (p.writer_config-'doedsgraense')||'{"run_key_prefix":"rygrad-fixture-persona:"}'::jsonb AS c) x;
CREATE OR REPLACE FUNCTION pg_temp.rygrad_import(p_key text) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_create_import(p_key, p.source_id,
    jsonb_build_array(jsonb_build_object('profile_id',p.profile_id,'profile_sha256',p.profile_sha256),
                      jsonb_build_object('profile_id',q.profile_id,'profile_sha256',q.profile_sha256)))
  FROM pg_temp.rygrad_profil() p
  JOIN private.reimport_writer_profile q ON q.source_id=p.source_id AND q.profile_id='rygrad-persona-v1'
$$;
CREATE TABLE public.udvaelg_test(navn text PRIMARY KEY, import_id uuid NOT NULL, scenarie jsonb NOT NULL);
DO $$
DECLARE v_s jsonb; v_ex jsonb:=pg_temp.fk_extra()||pg_temp.kn_extra()||pg_temp.ag_extra()||pg_temp.fm_extra(); v_n text; v_pl jsonb:='[]';
BEGIN
  -- Klyngebarnet: fm-k1 er medlem af k's klynge (bindes af identity_rule) og barn i fm-k's B14-par; dets titelord findes kun på medlemmet.
  v_ex:=v_ex||to_jsonb(ARRAY[
    '{"key":"fm-k1","interps":[["person.birth","f. 1700"],["person.title","greve"]],"gate":"klynge_andet"}'::jsonb,
    '{"key":"fm-k","text":"Kai Malurthøj, f. 1700. Søn: Kim.","klausuler":["Kai Malurthøj, f. 1700.","Søn: Kim."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person","par":[{"barn":"fm-k1","klausul":1,"ref":"Søn"}]}'::jsonb]);
  v_s:=pg_temp.pf_scenarie(901,0,false,v_ex);
  INSERT INTO public.udvaelg_test VALUES ('godkendelse',(v_s->>'import')::uuid,v_s);
  v_s:=pg_temp.pf_scenarie(902,0,true,v_ex);
  INSERT INTO public.udvaelg_test VALUES ('forud',(v_s->>'import')::uuid,v_s);
  v_s:=pg_temp.accept_scenarie(903);
  INSERT INTO public.udvaelg_test VALUES ('accept',(v_s->>'import')::uuid,v_s);
  -- Alt sker i én transaktion uden autovacuum: uden statistik bliver finalize's skrivelisteopslag kvadratisk ved den fjerde import.
  ANALYZE private.creation_import_write; ANALYZE private.creation_import_batch;
  -- 904: godkendelsen skrives her, fordi fm-k1's klynge skal pege på k (klynge med sig selv som oprettelsespost; serveren kræver det).
  v_s:=pg_temp.pf_scenarie(904,0,false,v_ex);
  v_s:=jsonb_set(v_s,'{payload,dispositioner}',(SELECT jsonb_agg(CASE WHEN d->>'art'='identitet' AND d->>'noegle'=v_s#>>'{records,fm-k1,persona_key}'
          THEN jsonb_set(d,'{vaerdi,oprettelsespost}',v_s#>'{records,k,persona_key}') ELSE d END)
        FROM jsonb_array_elements(v_s#>'{payload,dispositioner}') d));
  PERFORM pg_temp.rygrad_godkend((v_s->>'import')::uuid,'person-godkend-904',v_s->'payload');
  PERFORM pg_temp.fk_personer(v_s,'u-s5',ARRAY['fk-a','fk-b','kn-a','kn-b','ag-a','ag-b','fm-a','fm-b','fm-c','fm-c1','fm-c2','fm-c3','fm-c4','a','k','fm-k']);
  PERFORM pg_temp.idf_koer((v_s->>'import')::uuid,'u-ident',jsonb_build_array(pg_temp.idf_payload(
    jsonb_set(v_s,'{records,fm-k1,klynge}',to_jsonb(pg_temp.rygrad_sha('klynge-904'))),'fm-k1')));
  -- En titel, redaktøren accepterer UDEN for importen: den nye version står ikke på skrivelisten, men nøglen gør (serveren, B35g).
  PERFORM private.decide_interpretation_core(i.id,i.version,'accepted',jsonb_build_object('fixture','udvaelg'),
      '11000000-0000-0000-0000-00000000ca03','fixture')
    FROM private.interpretation_current i WHERE i.source_persona_id=(v_s#>>'{records,kn-a,persona}')::uuid AND i.predicate='person.title';
  PERFORM pg_temp.ag_koer((v_s->>'import')::uuid,'spouse_create','u-sp',jsonb_build_array(pg_temp.ag_create(v_s,'ag-a#1'),
    pg_temp.ag_create(v_s,'fm-a#1')));
  PERFORM pg_temp.fk_accept((v_s->>'import')::uuid,'u-acc',(SELECT id FROM private.interpretation WHERE predicate='person.birth'
    AND source_persona_id=(v_s#>>'{records,ag-a#1,persona}')::uuid));
  PERFORM pg_temp.fm_s3_flyt(v_s);
  INSERT INTO public.udvaelg_test VALUES ('kaede',(v_s->>'import')::uuid,v_s);
  INSERT INTO public.udvaelg_test VALUES ('tom',pg_temp.rygrad_import('tom-906'),'{}');
END $$;
-- accept-fixturen skriver en persona-identitet uden hændelse (en genvej, testgrupperne ruller tilbage); den udskudte kontrol fanger det
-- ved COMMIT, så hændelsen tilføjes her, ligesom i de rigtige skrivere.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,
  decided_by_name,decided_at)
SELECT i.source_persona_id,i.canonical_person_id,i.decision_status,i.version,i.evidence,i.decided_by,i.decided_by_name,i.decided_at
  FROM private.source_persona_identity i
 WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=i.source_persona_id);
COMMIT;

-- Kørsel 2 (genaabnet): fortrydelsen og genåbningen kræver egne transaktioner; pg_temp-funktionerne lever i hele sessionen.
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',false) \g /dev/null
BEGIN;
DO $$
DECLARE v_s jsonb:=pg_temp.mk_scenarie(905);
BEGIN
  PERFORM pg_temp.fk_personer(v_s,'g-k1-s5',ARRAY['a','b']);
  PERFORM pg_temp.mk_koer((v_s->>'import')::uuid,'g-k1-mk',jsonb_build_array(pg_temp.mk_payload(v_s,'a'),pg_temp.mk_payload(v_s,'b')));
  INSERT INTO public.udvaelg_test VALUES ('genaabnet',(v_s->>'import')::uuid,v_s);
END $$;
COMMIT;
BEGIN;
SELECT pg_temp.fo_fortryd(import_id,'g-f1') FROM public.udvaelg_test WHERE navn='genaabnet' \g /dev/null
COMMIT;
BEGIN;
SELECT public.red_genaabn_import(import_id) FROM public.udvaelg_test WHERE navn='genaabnet' \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.rygrad_godkend(import_id,'g-k2-godkend',scenarie->'payload') FROM public.udvaelg_test WHERE navn='genaabnet' \g /dev/null
COMMIT;
BEGIN;
SELECT pg_temp.fk_personer(scenarie,'g-k2-s5',ARRAY['a','b']) FROM public.udvaelg_test WHERE navn='genaabnet' \g /dev/null
COMMIT;
