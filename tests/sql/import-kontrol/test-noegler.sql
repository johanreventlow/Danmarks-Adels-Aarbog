-- tests/sql/import-kontrol/test-noegler.sql — opdigtede ændringer efter den syntetiske import til L1a Task 2's tilfælde i
-- test-import-sammenligning.sh (stabile nøgler for tilhørsforhold i indholdshash.sql). Kun på testscriptets engangsbaser
-- (kloner af _ha/_hb efter test-import.sql). Alt er opdigtet. Skrives som superbruger med
-- session_replication_role = replica, så hverken fangsten eller writernes vagter affyres: tilfældene prøver hashen, ikke
-- writerne. -v trin=…:
--   bytte          byttede_tilhoersforhold_opdages: de to importpersoners identitetsreferencer byttes
--                  (source_persona_identity og _event.canonical_person_id: persona p1 → person p2 og omvendt). Rækkerne,
--                  listen og alt id-frit indhold er uændret; kun hvem identiteten peger på, er byttet.
--   observationer  flere_observationer_samme_element: to klausulobservationer under samme element (person p1's
--                  forekomst og overskriftsobservation), id-frit ens bortset fra klausulsættet (clause_set_seq NULL og 2,
--                  begge clause_ordinal 1), og én omtale (source_mention) på hver, id-frit ens bortset fra observationen.
--                  De fire rækker føres på importens liste som opdigtede INSERT-rækker (klasse skelet) i den seneste
--                  batch; observationernes id'er gemmes i import_kontrol_test.indstilling (noegle_obs_a/_b).
--   tvilling       ens_eksisterende_rækker_tvetydige: en eksisterende person uden eksterne id'er (ikke på listen) ved
--                  siden af fixturens linkperson, som importens text_mention peger på. Person-reglens nøgle (de eksterne
--                  id'er) kan ikke skille de to; id'et gemmes i indstilling (noegle_tvilling).
--   levende_p1 /   egne_felter_byttet_opdages (fix-runde 1): importperson p1 (henholdsvis p2) får levende=true; den
--   levende_p2     anden forbliver false. Alt andet er ens, så de to kloner adskiller sig kun i, HVILKEN person der er
--                  levende.
--   bytte_obs      byttet_gennem_sorteringsnoegle (fix-runde 1): de to importpersonaers placeringer bytter
--                  basis_observation_id (persona p1's placering peger på p2's overskriftsobservation og omvendt). Målet er
--                  private.source_observation, hvis nøgle er en sorteringsnøgle (ikke et anker).
\set ON_ERROR_STOP on
\set QUIET on
\if :{?trin}
\else
  \echo 'TEST_NOEGLER_VARIABEL_MANGLER: angiv -v trin=bytte|observationer|tvilling|levende_p1|levende_p2|bytte_obs'
  SELECT 1/0 AS trin_mangler;
\endif
SELECT :'trin'='bytte' AS t_bytte, :'trin'='observationer' AS t_obs, :'trin'='tvilling' AS t_tvilling,
       :'trin' IN ('levende_p1','levende_p2') AS t_levende, :'trin'='bytte_obs' AS t_bytte_obs,
       :'trin' IN ('bytte','observationer','tvilling','levende_p1','levende_p2','bytte_obs') AS t_kendt \gset
\if :t_kendt
\else
  \echo 'TEST_NOEGLER_TRIN_UKENDT:' :trin
  SELECT 1/0 AS trin_ukendt;
\endif
BEGIN;
SET LOCAL session_replication_role = replica;
\if :t_bytte
DO $t$
DECLARE v_p1 bigint; v_p2 bigint; v_n integer; v_e integer;
BEGIN
  SELECT person_id INTO v_p1 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p1';
  SELECT person_id INTO v_p2 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p2';
  IF v_p1 IS NULL OR v_p2 IS NULL OR v_p1=v_p2 THEN RAISE EXCEPTION 'TEST_FAILED: bytte — importpersonerne findes ikke'; END IF;
  UPDATE private.source_persona_identity SET canonical_person_id=CASE canonical_person_id WHEN v_p1 THEN v_p2 ELSE v_p1 END
   WHERE canonical_person_id IN (v_p1,v_p2);
  GET DIAGNOSTICS v_n=ROW_COUNT;
  UPDATE private.source_persona_identity_event SET canonical_person_id=CASE canonical_person_id WHEN v_p1 THEN v_p2 ELSE v_p1 END
   WHERE canonical_person_id IN (v_p1,v_p2);
  GET DIAGNOSTICS v_e=ROW_COUNT;
  IF v_n<>2 OR v_e<>3 THEN
    RAISE EXCEPTION 'TEST_FAILED: bytte ramte % identiteter og % hændelser, forventede 2 og 3',v_n,v_e;
  END IF;
END $t$;
\endif
\if :t_obs
DO $t$
DECLARE v_imp uuid; v_batch uuid; v_seq integer; v_p private.source_observation%ROWTYPE; v_klasse text;
  v_a uuid; v_b uuid; v_ma uuid; v_mb uuid;
BEGIN
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  SELECT max(seq) INTO v_seq FROM private.creation_import_write WHERE batch_id=v_batch;
  SELECT o.* INTO v_p FROM private.source_observation o
    JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  IF v_p.id IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: observationer — person p1''s overskriftsobservation findes ikke'; END IF;
  SELECT min(code) INTO v_klasse FROM private.vocab WHERE scheme='clause_classification';
  -- Samme forekomst, forælder, art, side, spænd, tekst og clause_ordinal; kun klausulsættet skiller (NULL = sæt 1, og 2).
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,NULL) RETURNING id INTO v_a;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,2) RETURNING id INTO v_b;
  -- To omtaler, id-frit ens bortset fra observationen.
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
  VALUES (v_a,'person',v_p.char_from,v_p.char_to,v_p.verbatim_text,v_p.extraction_run_id) RETURNING id INTO v_ma;
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
  VALUES (v_b,'person',v_p.char_from,v_p.char_to,v_p.verbatim_text,v_p.extraction_run_id) RETURNING id INTO v_mb;
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT v_imp,v_batch,'opdigtet',v_seq+v.n,v.t,jsonb_build_object('id',v.x),'INSERT','skelet',true
    FROM (VALUES (1,'private.source_observation',v_a),(2,'private.source_observation',v_b),
                 (3,'private.source_mention',v_ma),(4,'private.source_mention',v_mb)) v(n,t,x);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('noegle_obs_a',v_a::text),('noegle_obs_b',v_b::text);
END $t$;
\endif
\if :t_tvilling
DO $t$
DECLARE v_t bigint;
BEGIN
  IF (SELECT count(*) FROM public.person p WHERE NOT EXISTS (SELECT 1 FROM public.person_external_id e WHERE e.person_id=p.id))<>1 THEN
    RAISE EXCEPTION 'TEST_FAILED: tvilling — forventede præcis én person uden eksterne id''er (fixturens linkperson) før';
  END IF;
  INSERT INTO public.person(staged) VALUES (false) RETURNING id INTO v_t;
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('noegle_tvilling',v_t::text);
END $t$;
\endif
\if :t_levende
SELECT set_config('test_noegler.record_key','testslaegt-s-'||right(:'trin',2),true) IS NOT NULL AS rk_sat \gset
DO $t$
DECLARE v_n integer;
BEGIN
  UPDATE public.person p SET levende=true
    FROM public.person_external_id e
   WHERE e.person_id=p.id AND e.source_id=-990031 AND e.record_key=current_setting('test_noegler.record_key')
     AND NOT p.levende;
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: levende ramte % personer, forventede 1',v_n; END IF;
  IF (SELECT count(*) FROM public.person p JOIN public.person_external_id e ON e.person_id=p.id
       WHERE e.source_id=-990031 AND e.record_key IN ('testslaegt-s-p1','testslaegt-s-p2') AND p.levende)<>1 THEN
    RAISE EXCEPTION 'TEST_FAILED: levende — forventede præcis én levende importperson';
  END IF;
END $t$;
\endif
\if :t_bytte_obs
DO $t$
DECLARE v_o1 uuid; v_o2 uuid; v_n integer;
BEGIN
  SELECT o.id INTO v_o1 FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  SELECT o.id INTO v_o2 FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p2' AND o.parent_observation_id IS NULL;
  IF v_o1 IS NULL OR v_o2 IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: bytte_obs — overskriftsobservationerne findes ikke'; END IF;
  UPDATE private.source_persona_placement SET basis_observation_id=CASE basis_observation_id WHEN v_o1 THEN v_o2 ELSE v_o1 END
   WHERE basis_observation_id IN (v_o1,v_o2);
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>2 THEN RAISE EXCEPTION 'TEST_FAILED: bytte_obs ramte % placeringer, forventede 2',v_n; END IF;
END $t$;
\endif
COMMIT;
\echo 'TEST_NOEGLER_OK:' :trin
