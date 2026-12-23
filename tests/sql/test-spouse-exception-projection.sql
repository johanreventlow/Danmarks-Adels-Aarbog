-- Trin 5b 2b-i Task 3 (spec §5.1, §5.4): arkets projektion og ordinal_beholdt.
\set ON_ERROR_STOP on
BEGIN;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/relation-2bi.sql
DO $spouse_projection$
DECLARE v_actor uuid:='11000000-0000-0000-0000-0000002b0301'; s jsonb; a jsonb; b jsonb; c jsonb; d jsonb; o jsonb; pv jsonb;
  v_run uuid; v_proj jsonb; v_oid uuid; v_err text; v_unres uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  INSERT INTO person(id,levende,privat,status,visning_navn) SELECT g,false,false,'2bi','P'||abs(g) FROM generate_series(-21340,-21301) g;
  s:=pg_temp.f5b_source(-21301);
  -- a: uafgjort ægtefælle, kandidat nr. 1 = partneren ⇒ i s_rows
  a:=pg_temp.f2bi_open_marriage(-21301,s,'S-1',-21301,-21302,v_actor,1,1);
  -- b: uafgjort ægtefælle, kandidat nr. 1 er ikke partneren ⇒ ikke i s_rows
  b:=pg_temp.f2bi_open_marriage(-21301,s,'S-2',-21303,-21304,v_actor,1,1);
  -- d: uafgjort, men afgjort unresolved i køen ⇒ ikke i s_rows (Review Focus 5, test unresolved_udelades)
  d:=pg_temp.f2bi_open_marriage(-21301,s,'S-3',-21305,-21306,v_actor,1,1);
  -- o: accepteret og bundet med ordinal-afvigelse ⇒ i o_rows
  o:=pg_temp.f2a_marriage(-21301,s,'O-1',-21307,-21308,v_actor,2,1);
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  pv:=red_preview_relation_decisions(-21301);       -- kun o er egnet (a/b/d har uafgjort ægtefælle)
  PERFORM red_decide_relation_interpretations(-21301,pv->>'set_sha256');
  PERFORM red_afgoer_source_persona((d->>'spouse_persona')::uuid,0,'unresolved',NULL,'test','{}');
  RESET ROLE;
  v_run:=pg_temp.f2bi_candidates(-21301,v_actor,jsonb_build_array(
    jsonb_build_object('persona',a->>'spouse_persona','person',-21302,'rank',1),
    jsonb_build_object('persona',a->>'spouse_persona','person',-21321,'rank',2),
    jsonb_build_object('persona',b->>'spouse_persona','person',-21320,'rank',1),
    jsonb_build_object('persona',d->>'spouse_persona','person',-21306,'rank',1)));

  v_proj:=private.spouse_exception_projection(-21301);
  -- Indholds-id (#151, spec §4 pkt. 1): v2 nøgler O-rækken på fortolkningsnøgle og version, uden tilfældigt
  -- afgørelsesversions-id og uden tilstandshash (ligheden tjekkes fortsat i projektionen).
  IF v_proj->>'contract'<>'spouse-exception-rows-v2'
     OR v_proj#>>'{o_rows,0,interpretation_key}' IS DISTINCT FROM o->'claim'->>'key'
     OR (v_proj#>>'{o_rows,0,interpretation_version}')::int IS DISTINCT FROM
        (SELECT version FROM private.interpretation_current WHERE interpretation_key=(o->'claim'->>'key')::uuid)
     OR v_proj->'o_rows'->0 ? 'interpretation_id' OR v_proj->'o_rows'->0 ? 'state_sha256' THEN
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: v2-kontrakt %', v_proj->'o_rows';
  END IF;
  IF jsonb_array_length(v_proj->'s_rows')<>1
     OR v_proj#>>'{s_rows,0,source_persona_id}'<>a->>'spouse_persona'
     OR (v_proj#>>'{s_rows,0,candidate_count}')::int<>2 OR (v_proj#>>'{s_rows,0,identity_version}')::int<>0
     OR (v_proj#>>'{s_rows,0,family_id}')::bigint<>(a->>'family')::bigint
     OR jsonb_array_length(v_proj->'o_rows')<>1 OR (v_proj#>>'{o_rows,0,book_ordinal}')::int<>2
     OR (v_proj#>>'{o_rows,0,family_ordinal}')::int<>1 THEN
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: %', v_proj;
  END IF;
  -- deterministisk: to kald giver samme tekst
  IF private.spouse_exception_projection(-21301)::text<>v_proj::text THEN RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: ikke deterministisk'; END IF;
  -- import-l1b-rester (e): en importgate-kørsel (import-gate-*) efter rank-kørslen er aldrig kildens gældende kørsel; arket (rækker og hash) er uændret.
  -- Gatekørslen står ved i resten af blokken, så også kontrolstikprøve-afvisningen nedenfor prøves med den til stede.
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,persona_count,candidate_count,created_by,created_by_name)
    VALUES (-21301,'import-gate-2','{"kandidat":0.6,"sikker":0.9,"led":"A"}',repeat('7',64),'{"mode":"list"}',repeat('6',64),repeat('5',64),0,0,v_actor,'gate');
  IF private.spouse_exception_projection(-21301)::text<>v_proj::text THEN RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: gatekørslen ændrede arket'; END IF;

  -- ordinal_beholdt godtages og fjerner rækken fra o_rows (gældende klassifikation er den seneste)
  SELECT id INTO v_oid FROM private.interpretation_current WHERE interpretation_key=(o->'claim'->>'key')::uuid;
  PERFORM private.append_relation_classification(v_oid,'ordinal_beholdt','{"line":1,"note":"test"}');
  IF jsonb_array_length(private.spouse_exception_projection(-21301)->'o_rows')<>0 THEN
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: beholdt ordinal stadig i o_rows';
  END IF;
  -- en historisk afvigelse, hvis tilstand er ændret, kommer ikke med (Codex r2 #7)
  PERFORM private.append_relation_classification(v_oid,'ordinal_afvigelse','{"line":1,"note":"test"}');
  IF jsonb_array_length(private.spouse_exception_projection(-21301)->'o_rows')<>1 THEN RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: gældende afvigelse'; END IF;
  UPDATE family_member SET konfidens='sandsynlig' WHERE family_id=(o->>'family')::bigint AND person_id=-21307 AND rolle='partner';
  IF jsonb_array_length(private.spouse_exception_projection(-21301)->'o_rows')<>0 THEN
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: historisk afvigelse genoplivet';
  END IF;
  -- en ukendt klassifikation afvises stadig
  BEGIN
    PERFORM private.append_relation_classification(v_oid,'ordinal_noget','{"line":1}');
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: ukendt klassifikation godtaget';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  -- kontrolstikprøve ⇒ fejl
  INSERT INTO private.identity_control_run(source_id,candidate_run_id,identity_population_sha256,relation_population_sha256,
    input_list_sha256,k_random,created_by)
    VALUES (-21301,v_run,repeat('a',64),repeat('b',64),repeat('c',64),1,v_actor);
  INSERT INTO private.identity_control_sample(control_run_id,sample_kind,stratum,source_persona_id,identity_version,mapping,expected)
    SELECT id,'identity','single_family',(a->>'spouse_persona')::uuid,0,
           jsonb_build_object('1',(SELECT c.id::text FROM private.source_persona_identity_candidate c WHERE c.run_id=v_run AND c.rank=1
                                     AND c.source_persona_id=(a->>'spouse_persona')::uuid)),'1'
      FROM private.identity_control_run WHERE source_id=-21301;
  BEGIN
    PERFORM private.spouse_exception_projection(-21301);
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: kontrolstikprøve godtaget';
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_err=MESSAGE_TEXT;
    IF v_err NOT LIKE 'SPOUSE_SHEET_CONTROL_SAMPLE%' THEN RAISE; END IF;
  END;
  -- ingen grants
  IF has_function_privilege('authenticated','private.spouse_exception_projection(bigint)','EXECUTE')
     OR has_function_privilege('anon','private.spouse_exception_projection(bigint)','EXECUTE')
     OR has_function_privilege('service_role','private.spouse_exception_projection(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: grants';
  END IF;
  RAISE NOTICE 'OK: arkets projektion';
END $spouse_projection$;
ROLLBACK;

-- ---------- #248 rute A (spec §3.3): post_rivals — kandidat nr. 1 deles med en anden ægtefælle i posten ----------
BEGIN;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/relation-2bi.sql
DO $post_rivals$
DECLARE v_actor uuid:='11000000-0000-0000-0000-000000248071'; s jsonb; p jsonb; c1 jsonb; c2 jsonb; sp1 uuid; sp2 uuid; e jsonb;
  v_proj jsonb; r jsonb;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  INSERT INTO person(id,levende,privat,status,visning_navn) SELECT g,false,false,'248','P'||abs(g) FROM generate_series(-24880,-24871) g;
  s:=pg_temp.f5b_source(-24871);
  -- én post med to ægteskaber; begge ægtefællers kandidat nr. 1 er den samme person (#248's navnefælle)
  p:=pg_temp.f5b_post(-24871,s,'R-1','Hoved R. g. 1° m. Navnefælle. g. 2° m. Navnefælle.',
     ARRAY['Hoved R.','g. 1° m. Navnefælle.','g. 2° m. Navnefælle.'],-24871,v_actor);
  PERFORM pg_temp.f2a_event_for_state((p->>'principal')::uuid);
  c1:=pg_temp.f5b_claim(-24871,s,'relation.marriage',(p->'clauses'->>1)::uuid,'g. 1° m. Navnefælle.');
  c2:=pg_temp.f5b_claim(-24871,s,'relation.marriage',(p->'clauses'->>2)::uuid,'g. 2° m. Navnefælle.');
  sp1:=pg_temp.f5b_spouse(-24871,s,p,c1,(p->'clauses'->>1)::uuid,'Navnefælle',1);
  sp2:=pg_temp.f5b_spouse(-24871,s,p,c2,(p->'clauses'->>2)::uuid,'Navnefælle',2);
  PERFORM pg_temp.f5b_family(-24871,-24872,1); PERFORM pg_temp.f5b_family(-24871,-24873,2);
  -- kontrol: en ægtefælle i en anden post med SAMME kandidat nr. 1 tæller ikke (kun samme post)
  e:=pg_temp.f2bi_open_marriage(-24871,s,'R-2',-24874,-24875,v_actor,1,1);
  PERFORM pg_temp.f5b_family(-24874,-24872,2);
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  PERFORM pg_temp.f2bi_candidates(-24871,v_actor,jsonb_build_array(
    jsonb_build_object('persona',sp1,'person',-24872,'rank',1),jsonb_build_object('persona',sp1,'person',-24873,'rank',2),
    jsonb_build_object('persona',sp2,'person',-24872,'rank',1),jsonb_build_object('persona',sp2,'person',-24873,'rank',2),
    jsonb_build_object('persona',e->>'spouse_persona','person',-24872,'rank',1)));
  v_proj:=private.spouse_exception_projection(-24871);
  IF jsonb_array_length(v_proj->'s_rows')<>3 THEN RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: post_rivals rækker %',v_proj; END IF;
  FOR r IN SELECT x FROM jsonb_array_elements(v_proj->'s_rows') x LOOP
    IF (r->>'post_rivals') IS NULL
       OR (r->>'post_rivals')::int<>(CASE WHEN (r->>'source_persona_id')::uuid=ANY(ARRAY[sp1,sp2]) THEN 1 ELSE 0 END) THEN
      RAISE EXCEPTION 'SPOUSE_PROJECTION_TEST_FAILED: post_rivals %',r;
    END IF;
  END LOOP;
  RAISE NOTICE 'OK: post_rivals';
END $post_rivals$;
ROLLBACK;
