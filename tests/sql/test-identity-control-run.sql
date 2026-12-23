-- Trin 5b, Task 6: kontrolkørslen — serverens udvalg, forsegling, status og stikprøveregler.
\set ON_ERROR_STOP on
BEGIN;
\ir fixtures/relation-5b.sql

-- Én kilde med tre ægtefælle-personas, hver med én familie og én egnet rang-1-kandidat.
CREATE FUNCTION pg_temp.f5b_control_world(p_source bigint,p_actor uuid,p_names text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; p jsonb; c jsonb; v_sp uuid; v_ids uuid[]:='{}'; v_in jsonb; v_run uuid; v_cands jsonb:='[]'; i int;
  v_fam bigint; v_fam1 bigint; v_child jsonb;
BEGIN
  s:=pg_temp.f5b_source(p_source);
  FOR i IN 1..3 LOOP
    INSERT INTO person(id,levende,privat,status) VALUES (p_source*10-i*2,false,false,'5b'),(p_source*10-i*2-1,false,false,'5b');
    p:=pg_temp.f5b_post(p_source,s,'C-'||i,'Hoved '||i||'. g. m. Mage '||i||'.'||CASE WHEN i=1 THEN ' Søn To.' ELSE '' END,
       ARRAY['Hoved '||i||'.','g. m. Mage '||i||'.']||CASE WHEN i=1 THEN ARRAY['Søn To.'] ELSE '{}'::text[] END,
       p_source*10-i*2,p_actor);
    c:=pg_temp.f5b_claim(p_source,s,'relation.marriage',(p->'clauses'->>1)::uuid,'g. m. Mage '||i||'.');
    v_sp:=pg_temp.f5b_spouse(p_source,s,p,c,(p->'clauses'->>1)::uuid,'Mage '||i,1);
    v_fam:=pg_temp.f5b_family(p_source*10-i*2,p_source*10-i*2-1,1);
    v_ids:=v_ids||v_sp;
    -- valgfrit navneskema (før kandidatkørslen, da navnene indgår i inputhashen):
    -- 'par' = ægtefælle i og hovedperson i deler navn; 'hoved' = alle hovedpersoner deler navn
    IF p_names='par' THEN UPDATE person SET visning_navn='Par '||i WHERE id IN (p_source*10-i*2,p_source*10-i*2-1);
    ELSIF p_names='hoved' THEN UPDATE person SET visning_navn='Hoved Fælles' WHERE id=p_source*10-i*2; END IF;
    IF i=1 THEN
      -- Et barn med præcis én strukturel kandidat (post C-2's hovedperson er barn i C-1's familie).
      -- Børn er taget ud af del 1 (errata §22.9): påstanden må hverken komme i populationen eller stikprøven.
      v_child:=pg_temp.f5b_claim(p_source,s,'relation.child',(p->'clauses'->>2)::uuid,'Søn To.');
      INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
        VALUES ((v_child->>'key')::uuid,'principal',1,(p->>'principal')::uuid,23,'relation_persona',gen_random_uuid());
      v_fam1:=v_fam;
    END IF;
  END LOOP;
  INSERT INTO family_member(family_id,person_id,rolle) VALUES (v_fam1,p_source*10-4,'barn');
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_in:=red_identity_candidate_input(p_source,'{"mode":"undecided"}');
  FOR i IN 1..3 LOOP
    v_cands:=v_cands||jsonb_build_array(
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*10-i*2-1,'rank',1,'score',0.95,'tier','auto',
        'basis',jsonb_build_object('signals','["name","family_partner"]'::jsonb,'corroboration_eligible',true)),
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*10-i*2,'rank',2,'score',0.4,'tier','none',
        'basis','{"signals":["name"],"corroboration_eligible":false}'::jsonb),
      -- rang 3 og 4 (andre posters personer): mappingen må kun rumme rang 1-3
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*10-((i%3)+1)*2,'rank',3,'score',0.3,'tier','none',
        'basis','{"signals":["name"],"corroboration_eligible":false}'::jsonb),
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*10-((i%3)+1)*2-1,'rank',4,'score',0.2,'tier','none',
        'basis','{"signals":["name"],"corroboration_eligible":false}'::jsonb));
  END LOOP;
  v_run:=red_record_identity_candidates(jsonb_build_object('source_id',p_source,'generator_version','t','config','{}'::jsonb,
    'input_spec','{"mode":"undecided"}'::jsonb,'input_sha256',v_in->>'input_sha256'),v_cands);
  RESET ROLE;
  RETURN jsonb_build_object('run',v_run,'personas',to_jsonb(v_ids),'src',s);
END $$;

-- Afgør én stikprøvesag som på arket (visningsplads → serveren opløser).
CREATE FUNCTION pg_temp.f5b_decide_sample(p_ctl uuid,p_persona uuid,p_pos text,p_sheet text,p_rows text) RETURNS integer LANGUAGE sql AS $$
  SELECT red_afgoer_source_persona(p_persona,0,'same',NULL,'stikprøve',jsonb_build_object('basis','human_sheet',
    'sheet_sha256',p_sheet,'rows_sha256',p_rows,'line',1,'control_run_id',p_ctl,'display_position',p_pos::int));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.f5b_decide_sample(uuid,uuid,text,text,text) TO authenticated;

DO $identity_control_run$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b601';
  w jsonb; v_ctl uuid; v_smp jsonb; v_sheet text:=repeat('a',64); v_rows text:=repeat('b',64); v_pos text; v_st text; v_i int;
  v_persona uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.f5b_control_world(-5601,v_actor);
  IF (SELECT count(*) FROM private.relation_structural_candidates((SELECT interpretation_key FROM private.interpretation_current
        WHERE predicate='relation.child' AND source_id=-5601)))<>1 THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: barnets kandidat mangler';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  IF jsonb_array_length(v_smp->'samples')<>3 OR v_smp->'samples'->0->'mapping' IS NULL OR v_smp->'samples'->0 ? 'expected' THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: stikprøve %',jsonb_array_length(v_smp->'samples');
  END IF;
  -- Codex plan-r2 fund 3: et gentaget registreringskald (tabt svar) returnerer samme kørsel og samme stikprøve.
  IF red_register_identity_control_run((w->>'run')::uuid)<>v_ctl OR red_identity_control_sample(v_ctl)<>v_smp THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: registrering ikke idempotent';
  END IF;
  IF red_evaluate_identity_control_run(v_ctl)<>'not_ready' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: før forsegling'; END IF;
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  BEGIN
    PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: dobbelt forsegling';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_RUN_STATE_INVALID%' THEN RAISE; END IF;
  END;
  v_persona:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  -- klientleveret candidate_id og webkø-basis afvises for en stikprøvesag
  BEGIN
    PERFORM red_afgoer_source_persona(v_persona,0,'same',-56011,'web','{}'::jsonb);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: web på stikprøve';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID%' THEN RAISE; END IF;
  END;
  -- de tre stikprøvesager afgøres som kandidat 1 via visningsplads
  FOR v_i IN 0..2 LOOP
    RESET ROLE;   -- opslaget i private kræver ejer; afgørelsen nedenfor sker som redaktør
    SELECT key INTO v_pos FROM jsonb_each_text(v_smp->'samples'->v_i->'mapping') m
     WHERE m.value=(SELECT c.id::text FROM private.source_persona_identity_candidate c
                     WHERE c.run_id=(w->>'run')::uuid AND c.rank=1
                       AND c.source_persona_id=(v_smp->'samples'->v_i->>'source_persona_id')::uuid);
    SET LOCAL ROLE authenticated;
    PERFORM pg_temp.f5b_decide_sample(v_ctl,(v_smp->'samples'->v_i->>'source_persona_id')::uuid,v_pos,v_sheet,v_rows);
    IF v_i<2 AND red_evaluate_identity_control_run(v_ctl)<>'not_ready' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: not_ready'; END IF;
  END LOOP;
  IF red_evaluate_identity_control_run(v_ctl)<>'passed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: passed'; END IF;
  -- Codex plan-r2 fund 2: arkets afgørelser ændrer ikke kontrolhashen (spouse_identity_version udelades).
  RESET ROLE;
  IF private.control_input_list_sha256((w->>'run')::uuid) IS DISTINCT FROM
     (SELECT input_list_sha256 FROM private.identity_control_run WHERE id=v_ctl) THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: kontrolhash ændret af arkets afgørelser';
  END IF;
  IF (SELECT count(*) FROM private.identity_control_run WHERE candidate_run_id=(w->>'run')::uuid)<>1 THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: mere end én kontrolkørsel';
  END IF;
  SET LOCAL ROLE authenticated;
  -- seneste status er autoritativ: en senere om-afgørelse af en stikprøvesag gør kørslen failed
  PERFORM red_afgoer_source_persona(v_persona,1,'unresolved',NULL,'fortrudt','{}'::jsonb);
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: stale efter passed'; END IF;
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: failed genopstod'; END IF;
  RESET ROLE;
  IF (SELECT array_agg(status ORDER BY seq) FROM private.identity_control_event WHERE control_run_id=v_ctl)<>ARRAY['sealed','passed','failed'] THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: events';
  END IF;
  RAISE NOTICE 'OK: udvalg, idempotent registrering, forsegling, visningsplads, stabil kontrolhash, not_ready → passed → failed, ingen genopstandelse';
END $identity_control_run$;

DO $identity_control_deviation$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b602';
  w jsonb; v_ctl uuid; v_smp jsonb; v_sheet text:=repeat('c',64); v_rows text:=repeat('d',64); v_p uuid; v_person bigint; v_in jsonb;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.f5b_control_world(-5602,v_actor);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  -- Review Focus 4: P <id> med rang-1-personens id tæller som afvigelse
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  RESET ROLE;
  SELECT candidate_person_id INTO v_person FROM private.source_persona_identity_candidate
   WHERE run_id=(w->>'run')::uuid AND source_persona_id=v_p AND rank=1;
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM red_afgoer_source_persona(v_p,0,'same',v_person,'P-token',jsonb_build_object('basis','human_sheet',
      'sheet_sha256',v_sheet,'rows_sha256',v_rows,'line',1,'control_run_id',v_ctl,'display_position',1));
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: P med visningsplads godtaget';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID%' THEN RAISE; END IF;
  END;
  PERFORM red_afgoer_source_persona(v_p,0,'same',v_person,'P-token',jsonb_build_object('basis','human_sheet',
    'sheet_sha256',v_sheet,'rows_sha256',v_rows,'line',1,'control_run_id',v_ctl));
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: P-token bestod'; END IF;
  RESET ROLE;
  -- Codex plan-r1 fund 5: kun pladserne 1-3, selv med fire kandidater
  IF EXISTS (SELECT 1 FROM private.identity_control_sample s, jsonb_object_keys(s.mapping) k
              WHERE s.control_run_id=v_ctl AND s.sample_kind='identity' AND k NOT IN ('1','2','3'))
     OR NOT EXISTS (SELECT 1 FROM private.identity_control_sample s, jsonb_object_keys(s.mapping) k
              WHERE s.control_run_id=v_ctl AND s.sample_kind='identity' AND k='3') THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: mapping uden for 1-3';
  END IF;
  RAISE NOTICE 'OK: P <id> på en stikprøvesag er en afvigelse; mappingen rummer kun pladserne 1-3';
END $identity_control_deviation$;

DO $identity_control_stale_run$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b603';
  w jsonb; v_ctl uuid; v_in jsonb; v_run2 uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.f5b_control_world(-5603,v_actor);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  PERFORM red_seal_identity_control_run(v_ctl,repeat('e',64),repeat('f',64));
  -- Review Focus 5: ny kandidatkørsel efter forsegling
  v_in:=red_identity_candidate_input(-5603,'{"mode":"undecided"}');
  PERFORM red_record_identity_candidates(jsonb_build_object('source_id',-5603,'generator_version','t2','config','{"v":2}'::jsonb,
    'input_spec','{"mode":"undecided"}'::jsonb,'input_sha256',v_in->>'input_sha256'),'[]'::jsonb);
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: forældet kørsel'; END IF;
  RESET ROLE;
  IF (SELECT reason FROM private.identity_control_event WHERE control_run_id=v_ctl ORDER BY seq DESC LIMIT 1)<>'kandidatkoersel_foraeldet' THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: grund';
  END IF;
  -- §23.4 »Efter failed« (final review I2): en ny kontrolkørsel kræver en angivet årsag, som gemmes.
  SELECT id INTO v_run2 FROM private.source_persona_identity_candidate_run WHERE source_id=-5603 ORDER BY run_seq DESC LIMIT 1;
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM red_register_identity_control_run(v_run2);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: ny kontrolkørsel uden årsag efter failed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_PRIOR_FAILED%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM red_register_identity_control_run(v_run2,'   ');
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: blank årsag godtaget';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_PRIOR_FAILED%' THEN RAISE; END IF;
  END;
  v_ctl:=red_register_identity_control_run(v_run2,'generator rettet; decisions 2026-10-11');
  RESET ROLE;
  IF (SELECT cause FROM private.identity_control_run WHERE id=v_ctl)<>'generator rettet; decisions 2026-10-11' THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: årsag ikke gemt';
  END IF;
  RAISE NOTICE 'OK: ny kandidatkørsel gør kontrolkørslen failed; ny kontrolkørsel derefter kun med angivet årsag';
END $identity_control_stale_run$;

-- Codex plan-r1 fund 2: en stikprøvesag kan ikke afgøres, før kørslen er forseglet.
DO $identity_control_unsealed$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b605';
  w jsonb; v_ctl uuid; v_smp jsonb; v_p uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.f5b_control_world(-5605,v_actor);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  BEGIN
    PERFORM red_afgoer_source_persona(v_p,0,'unresolved',NULL,'web før forsegling','{}'::jsonb);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: afgjort før forsegling';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_NOT_SEALED%' THEN RAISE; END IF;
  END;
  RESET ROLE;
  RAISE NOTICE 'OK: stikprøvesag låst før forsegling';
END $identity_control_unsealed$;

-- Codex plan-r1 fund 1: inputdrift før registrering afvises; ændret input efter forsegling → failed.
DO $identity_control_input_drift$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b604';
  w jsonb; v_ctl uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.f5b_control_world(-5604,v_actor);
  INSERT INTO person(id,levende,privat,status) VALUES (-56049,false,false,'5b drift');   -- ny person efter kørslen
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM red_register_identity_control_run((w->>'run')::uuid);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: inputdrift godtaget';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_INPUT_DRIFT%' THEN RAISE; END IF;
  END;
  RESET ROLE;
  DELETE FROM person WHERE id=-56049;
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  PERFORM red_seal_identity_control_run(v_ctl,repeat('1',64),repeat('2',64));
  RESET ROLE;
  INSERT INTO person(id,levende,privat,status) VALUES (-56049,false,false,'5b drift');
  SET LOCAL ROLE authenticated;
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: ændret input bestod'; END IF;
  RESET ROLE;
  IF (SELECT reason FROM private.identity_control_event WHERE control_run_id=v_ctl ORDER BY seq DESC LIMIT 1)<>'kandidatinput_aendret' THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: grund';
  END IF;
  RAISE NOTICE 'OK: inputdrift før registrering afvist; ændret input efter forsegling gør kørslen failed';
END $identity_control_input_drift$;
-- ---------- Spec §23: kontrolkørsel v2 (navnefæller, udelukkelse, projektion, fordeling) ----------
-- Seks hovedposter (hovedperson 1700-1760), hver med én ægtefælle M_i som eneste partner og rang 1:
--   1: M1 1705-1770, ingen andre                  → single_family
--   2: M2 + N2 (samme visningsnavn, 1710-1780)    → navnefaelle, mapping 2 pladser
--   3: M3 død 1363                                 → udelukket rang1_tidsumulig
--   4: M4 + N4a/b/c (samme navn)                   → udelukket navnefaeller_over_3
--   5: M5 uden datoer + X5 død 1363 (andet navn)   → single_family, X5 ikke i mappingen
--   6: M6 + N6 (samme visningsnavn i andet case/mellemrum, fuldt navn NULL) + Q6 (andet navn, fuldt NULL)
--                                                  → navnefaelle via visning_navn alene; Q6 som udfyldning
CREATE FUNCTION pg_temp.f5b_world_v2(p_source bigint,p_actor uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; p jsonb; c jsonb; v_ids uuid[]:='{}'; v_in jsonb; v_run uuid; v_cands jsonb:='[]'; i int; h bigint; m bigint;
  x bigint:=p_source*100; v_extra jsonb;
BEGIN
  s:=pg_temp.f5b_source(p_source);
  FOR i IN 1..6 LOOP
    h:=p_source*10-i*2; m:=h-1;
    INSERT INTO person(id,levende,privat,status) VALUES (h,false,false,'5b'),(m,false,false,'5b');
    p:=pg_temp.f5b_post(p_source,s,'V-'||i,'Hoved '||i||'. g. m. Mage '||i||'.',ARRAY['Hoved '||i||'.','g. m. Mage '||i||'.'],h,p_actor);
    c:=pg_temp.f5b_claim(p_source,s,'relation.marriage',(p->'clauses'->>1)::uuid,'g. m. Mage '||i||'.');
    v_ids:=v_ids||pg_temp.f5b_spouse(p_source,s,p,c,(p->'clauses'->>1)::uuid,'Mage '||i,1);
    PERFORM pg_temp.f5b_family(h,m,1);
    PERFORM pg_temp.f5b_life(h,1700,1760);
  END LOOP;
  INSERT INTO person(id,levende,privat,status) SELECT x-k,false,false,'5b' FROM generate_series(1,7) k;
  PERFORM pg_temp.f5b_life(p_source*10-1*2-1,1705,1770);   -- M1
  PERFORM pg_temp.f5b_life(p_source*10-2*2-1,1705,1770);   -- M2
  PERFORM pg_temp.f5b_life(x-1,1710,1780);                 -- N2
  PERFORM pg_temp.f5b_life(p_source*10-3*2-1,NULL,1363);   -- M3
  PERFORM pg_temp.f5b_life(p_source*10-4*2-1,1705,1770);   -- M4
  PERFORM pg_temp.f5b_life(x-5,NULL,1363);                 -- X5
  -- visningsnavne til sidst (fakta kan regenerere cachen)
  FOR i IN 1..6 LOOP
    UPDATE person SET visning_navn='Mage '||i,visning_fuldt_navn='Mage '||i||' Berg' WHERE id=p_source*10-i*2-1;
  END LOOP;
  UPDATE person SET visning_navn='Mage 2',visning_fuldt_navn='Mage 2 Berg' WHERE id=x-1;
  UPDATE person SET visning_navn='Mage 4',visning_fuldt_navn='Mage 4 Berg' WHERE id IN (x-2,x-3,x-4);
  UPDATE person SET visning_navn='Anden Fem',visning_fuldt_navn='Anden Fem Berg' WHERE id=x-5;
  UPDATE person SET visning_fuldt_navn=NULL WHERE id=p_source*10-6*2-1;
  UPDATE person SET visning_navn=' mage 6',visning_fuldt_navn=NULL WHERE id=x-6;
  UPDATE person SET visning_navn='Anden Seks',visning_fuldt_navn=NULL WHERE id=x-7;
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_in:=red_identity_candidate_input(p_source,'{"mode":"undecided"}');
  FOR i IN 1..6 LOOP
    v_cands:=v_cands||jsonb_build_array(jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*10-i*2-1,
      'rank',1,'score',0.95,'tier','auto','basis',jsonb_build_object('signals','["name","family_partner"]'::jsonb,'corroboration_eligible',true)));
    v_extra:=CASE i WHEN 2 THEN jsonb_build_array(x-1) WHEN 4 THEN jsonb_build_array(x-2,x-3,x-4) WHEN 5 THEN jsonb_build_array(x-5)
                    WHEN 6 THEN jsonb_build_array(x-6,x-7) ELSE '[]'::jsonb END;
    v_cands:=v_cands||coalesce((SELECT jsonb_agg(jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',e::bigint,
      'rank',o+1,'score',0.5,'tier','none','basis','{"signals":["name"],"corroboration_eligible":false}'::jsonb) ORDER BY o)
      FROM jsonb_array_elements_text(v_extra) WITH ORDINALITY t(e,o)),'[]'::jsonb);
  END LOOP;
  v_run:=red_record_identity_candidates(jsonb_build_object('source_id',p_source,'generator_version','t','config','{"topK":10}'::jsonb,
    'input_spec','{"mode":"undecided"}'::jsonb,'input_sha256',v_in->>'input_sha256'),v_cands);
  RESET ROLE;
  RETURN jsonb_build_object('run',v_run,'personas',to_jsonb(v_ids),'x',x);
END $$;

DO $control_v2$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b701';
  w jsonb; v_ctl uuid; v_p uuid[]; x bigint; v_s text:=repeat('a',64); v_r text:=repeat('b',64); smp record; v_pos text;
  v_ctx jsonb; v_fam bigint; v_ord int; v_cid uuid; v_empty text;
BEGIN
  -- ren fordeling og projektion
  IF private.control_allocate('{"single_family":150,"multi_family":42}',20)<>'{"single_family":16,"multi_family":4}'::jsonb
     OR private.control_allocate('{"a":1,"b":100}',3)<>'{"a":1,"b":2}'::jsonb
     OR private.control_allocate('{"a":2,"b":1}',20)<>'{"a":2,"b":1}'::jsonb
     OR private.control_allocate('{"single_family":5,"multi_family":5}',3)<>'{"multi_family":2,"single_family":1}'::jsonb
     OR private.control_allocate('{}',20)<>'{}'::jsonb THEN
    RAISE EXCEPTION 'CONTROL_V2_TEST_FAILED: fordeling';
  END IF;
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.f5b_world_v2(-5701,v_actor);
  v_p:=ARRAY(SELECT jsonb_array_elements_text(w->'personas')::uuid); x:=(w->>'x')::bigint;
  IF private.candidate_impossible(-57012,-57013) OR NOT private.candidate_impossible(-57012,x-5)
     OR private.candidate_impossible(-57021,x-5) THEN     -- M5 (uden datoer) som hovedperson: intet fjernes
    RAISE EXCEPTION 'CONTROL_V2_TEST_FAILED: candidate_impossible';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  RESET ROLE;
  IF (SELECT count(*) FROM private.identity_control_sample WHERE control_run_id=v_ctl)<>4
     OR (SELECT stratum FROM private.identity_control_sample WHERE control_run_id=v_ctl AND source_persona_id=v_p[2])<>'navnefaelle'
     OR (SELECT stratum FROM private.identity_control_sample WHERE control_run_id=v_ctl AND source_persona_id=v_p[6])<>'navnefaelle'
     OR (SELECT stratum FROM private.identity_control_sample WHERE control_run_id=v_ctl AND source_persona_id=v_p[1])<>'single_family'
     OR (SELECT count(*) FROM jsonb_object_keys((SELECT mapping FROM private.identity_control_sample WHERE control_run_id=v_ctl AND source_persona_id=v_p[2])))<>2
     OR (SELECT count(*) FROM jsonb_object_keys((SELECT mapping FROM private.identity_control_sample WHERE control_run_id=v_ctl AND source_persona_id=v_p[6])))<>3
     OR (SELECT count(*) FROM jsonb_object_keys((SELECT mapping FROM private.identity_control_sample WHERE control_run_id=v_ctl AND source_persona_id=v_p[5])))<>1
     OR (SELECT reason FROM private.identity_control_exclusion WHERE control_run_id=v_ctl AND source_persona_id=v_p[3]) IS DISTINCT FROM 'rang1_tidsumulig'
     OR (SELECT reason FROM private.identity_control_exclusion WHERE control_run_id=v_ctl AND source_persona_id=v_p[4]) IS DISTINCT FROM 'navnefaeller_over_3'
     OR (SELECT k_random FROM private.identity_control_run WHERE id=v_ctl)<>20
     OR (SELECT excluded_sha256 FROM private.identity_control_run WHERE id=v_ctl) IS NULL
     OR EXISTS (SELECT 1 FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
                  JOIN private.source_persona_identity_candidate c ON c.id=m.value::uuid
                 WHERE s.control_run_id=v_ctl AND c.candidate_person_id=x-5) THEN
    RAISE EXCEPTION 'CONTROL_V2_TEST_FAILED: udvalg/udelukkelse/projektion';
  END IF;
  -- korrekte afgørelser af de fire stikprøvesager ⇒ passed; bekræftelsen finder 0 (resten er udelukket)
  SET LOCAL ROLE authenticated;
  PERFORM red_seal_identity_control_run(v_ctl,v_s,v_r);
  RESET ROLE;
  FOR smp IN SELECT s.* FROM private.identity_control_sample s WHERE s.control_run_id=v_ctl ORDER BY s.id LOOP
    SELECT m.key INTO v_pos FROM jsonb_each_text(smp.mapping) m WHERE m.value=smp.expected;
    SET LOCAL ROLE authenticated;
    PERFORM pg_temp.f5b_decide_sample(v_ctl,smp.source_persona_id,v_pos,v_s,v_r);
    RESET ROLE;
  END LOOP;
  v_empty:=private.reimport_canonical_json_sha256('[]'::jsonb);   -- som ejer: private er lukket for authenticated
  SET LOCAL ROLE authenticated;
  IF red_evaluate_identity_control_run(v_ctl)<>'passed' THEN RAISE EXCEPTION 'CONTROL_V2_TEST_FAILED: passed'; END IF;
  IF red_corroborate_family_identities(v_ctl,v_empty)<>0 THEN
    RAISE EXCEPTION 'CONTROL_V2_TEST_FAILED: bekræftelse tog udelukkede';
  END IF;
  RESET ROLE;
  RAISE NOTICE 'OK: v2 — fordeling, projektion, navnefæller (også uden fuldt navn), udelukkelse, passed, bekræftelsen springer udelukkede over';
END $control_v2$;
-- Spec §23.4 (errata 2026-10-10): `1=2` — to visningspladser er samme individ (dublet i basen). Kortet tæller som
-- enighed, når maskinens kandidat er blandt de nævnte; identiteten bindes til laveste plads; dubletten gemmes.
CREATE FUNCTION pg_temp.f5b_decide_same(p_ctl uuid,p_persona uuid,p_pos jsonb,p_sheet text,p_rows text,p_first int DEFAULT NULL)
RETURNS integer LANGUAGE sql AS $$
  SELECT red_afgoer_source_persona(p_persona,0,'same',NULL,'dublet',jsonb_build_object('basis','human_sheet',
    'sheet_sha256',p_sheet,'rows_sha256',p_rows,'line',1,'control_run_id',p_ctl,
    'display_position',coalesce(p_first,(p_pos->>0)::int),'display_positions',p_pos));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.f5b_decide_same(uuid,uuid,jsonb,text,text,int) TO authenticated;

DO $same_individual$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b606';
  w jsonb; v_ctl uuid; v_smp jsonb; v_sheet text:=repeat('a',64); v_rows text:=repeat('b',64);
  v_pe int; v_po int; v_p uuid; v_i int; v_bad jsonb; v_ev jsonb; v_person bigint;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  -- Verden A ('par': rang 1 og rang 2 deler navn): kort 0 besvares `pe=po` (maskinens plads + navnefællens), de
  -- øvrige normalt ⇒ passed.
  w:=pg_temp.f5b_control_world(-5606,v_actor,'par');
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  RESET ROLE;
  FOR v_i IN 0..2 LOOP
    v_p:=(v_smp->'samples'->v_i->>'source_persona_id')::uuid;
    SELECT m.key::int INTO v_pe FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
     WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p AND m.value=s.expected;
    IF v_i=0 THEN
      SELECT m.key::int INTO v_po FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
        JOIN private.source_persona_identity_candidate c ON c.id=m.value::uuid
       WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p AND c.rank=2;
      -- ugyldige former afvises: én plads, dubletter, usorteret, plads uden for mappingen, strenge, objekt
      SET LOCAL ROLE authenticated;
      FOREACH v_bad IN ARRAY ARRAY[jsonb_build_array(least(v_pe,v_po)),jsonb_build_array(v_pe,v_pe),
          jsonb_build_array(greatest(v_pe,v_po),least(v_pe,v_po)),'[1,4]'::jsonb,'["1","2"]'::jsonb,'{}'::jsonb] LOOP
        BEGIN
          PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,v_bad,v_sheet,v_rows,least(v_pe,v_po));
          RAISE EXCEPTION 'CONTROL_TEST_FAILED: ugyldig dublet % godtaget',v_bad;
        EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID%' THEN RAISE; END IF;
        END;
      END LOOP;
      BEGIN    -- display_position skal være den laveste
        PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,jsonb_build_array(least(v_pe,v_po),greatest(v_pe,v_po)),v_sheet,v_rows,greatest(v_pe,v_po));
        RAISE EXCEPTION 'CONTROL_TEST_FAILED: display_position ikke laveste godtaget';
      EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID%' THEN RAISE; END IF;
      END;
      BEGIN    -- plads 3 (rang 3) har et andet navn ⇒ ikke en dublet
        PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,'[1,2,3]'::jsonb,v_sheet,v_rows);
        RAISE EXCEPTION 'CONTROL_TEST_FAILED: 1=2=3 uden fælles navn godtaget';
      EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_DUPLICATE_NOT_HOMONYM%' THEN RAISE; END IF;
      END;
      PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,jsonb_build_array(least(v_pe,v_po),greatest(v_pe,v_po)),v_sheet,v_rows);
      RESET ROLE;
      SELECT i.evidence,i.canonical_person_id INTO v_ev,v_person FROM private.source_persona_identity i WHERE i.source_persona_id=v_p;
      -- Dubletreglen (decisions 2026-10-25): maskinens plads (rang 1) står i familien med hovedpersonen, navnefællen
      -- (rang 2, hovedpersonen selv) gør ikke ⇒ bindingen er maskinens plads, uanset om den er den laveste.
      IF v_ev->'display_positions'<>jsonb_build_array(least(v_pe,v_po),greatest(v_pe,v_po))
         OR (v_ev->>'display_position')::int<>v_pe
         OR v_ev->>'duplicate_binding' IS DISTINCT FROM 'family' OR (v_ev->>'duplicate_family_matches')::int<>1
         OR jsonb_array_length(v_ev->'same_individual_person_ids')<>2
         OR v_person<>(SELECT c.candidate_person_id FROM private.identity_control_sample s
                         JOIN private.source_persona_identity_candidate c ON c.id=(s.mapping->>v_pe::text)::uuid
                        WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p) THEN
        RAISE EXCEPTION 'CONTROL_TEST_FAILED: dublet-evidens %',v_ev;
      END IF;
    ELSE
      SET LOCAL ROLE authenticated;
      PERFORM pg_temp.f5b_decide_sample(v_ctl,v_p,v_pe::text,v_sheet,v_rows);
      RESET ROLE;
    END IF;
  END LOOP;
  SET LOCAL ROLE authenticated;
  IF red_evaluate_identity_control_run(v_ctl)<>'passed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: dublet med maskinens plads bestod ikke'; END IF;
  -- dublet-feltet er kun for forseglede stikprøvesager
  BEGIN
    PERFORM red_afgoer_source_persona(gen_random_uuid(),0,'same',1,'web','{"display_positions":[1,2]}'::jsonb);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: dublet uden kontrolkørsel';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID%' AND SQLERRM NOT LIKE 'EVIDENCE_PERSONA_BASIS_REQUIRED%' THEN RAISE; END IF;
  END;
  RESET ROLE;

  -- Verden B (ingen navne): også maskinens plads + en anden afvises, når kandidaterne ikke er navnefæller.
  w:=pg_temp.f5b_control_world(-5607,v_actor);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  RESET ROLE;
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  SELECT m.key::int INTO v_pe FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
   WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p AND m.value=s.expected;
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,jsonb_build_array(least(v_pe,1+v_pe%3),greatest(v_pe,1+v_pe%3)),v_sheet,v_rows);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: dublet uden navne godtaget';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_DUPLICATE_NOT_HOMONYM%' THEN RAISE; END IF;
  END;
  RESET ROLE;

  -- Verden C ('hoved': rang 2 og 3 deler navn, rang 1 ikke): kort 0 besvares med de to pladser UDEN maskinens ⇒ afvigelse.
  w:=pg_temp.f5b_control_world(-5608,v_actor,'hoved');
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  RESET ROLE;
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  SELECT m.key::int INTO v_pe FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
   WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p AND m.value=s.expected;
  SELECT jsonb_agg(k ORDER BY k) INTO v_bad FROM unnest(ARRAY[1,2,3]) k WHERE k<>v_pe;
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,v_bad,v_sheet,v_rows);
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: dublet uden maskinens plads bestod'; END IF;
  RESET ROLE;
  RAISE NOTICE 'OK: 1=2 — kun navnefæller, enighed når maskinens plads er nævnt, binding til familiens post, dublet i evidensen, ugyldige former afvist, afvigelse ellers';
END $same_individual$;

-- Dubletreglen (#151, decisions 2026-10-25): bindingen afhænger ikke af den blandede visningsplads. Kort 0's ægtefælle
-- besvares `rang 1 = rang 3` (navnefæller); familien med hovedpersonen afgør: præcis én partner ⇒ den ('family'),
-- ingen eller begge ⇒ den bedst rangerede ('rank', uafklaret). Hver sag i sin egen verden (personer deles ikke).
CREATE FUNCTION pg_temp.f5b_dup_case(p_source bigint,p_actor uuid,p_case text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE w jsonb; v_ctl uuid; v_smp jsonb; v_p uuid; v_sheet text:=repeat('a',64); v_rows text:=repeat('b',64);
  v_b bigint; v_a bigint; v_x bigint; v_fam bigint; v_pb int; v_px int; v_ev jsonb; v_person bigint; v_state jsonb;
BEGIN
  w:=pg_temp.f5b_control_world(p_source,p_actor,'par');
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  RESET ROLE;
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  SELECT max(c.candidate_person_id) FILTER (WHERE c.rank=1),max(c.candidate_person_id) FILTER (WHERE c.rank=2),
         max(c.candidate_person_id) FILTER (WHERE c.rank=3) INTO v_b,v_a,v_x
    FROM private.source_persona_identity_candidate c WHERE c.run_id=(w->>'run')::uuid AND c.source_persona_id=v_p;
  -- 'principal': dubletsættet er rang 2 (hovedpersonen selv) og rang 3; ellers rang 1 og rang 3
  SELECT max(m.key::int) FILTER (WHERE c.rank=CASE p_case WHEN 'principal' THEN 2 ELSE 1 END),
         max(m.key::int) FILTER (WHERE c.rank=3) INTO v_pb,v_px
    FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
    JOIN private.source_persona_identity_candidate c ON c.id=m.value::uuid
   WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p;
  SELECT fm.family_id INTO v_fam FROM family_member fm WHERE fm.person_id=v_b AND fm.rolle='partner'
     AND EXISTS (SELECT 1 FROM family_member o WHERE o.family_id=fm.family_id AND o.person_id=v_a AND o.rolle='partner');
  IF v_fam IS NULL OR v_pb IS NULL OR v_px IS NULL THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: dubletverden % %',p_case,v_fam; END IF;
  UPDATE person SET visning_navn=(SELECT visning_navn FROM person WHERE id=CASE p_case WHEN 'principal' THEN v_a ELSE v_b END)
   WHERE id=v_x;   -- navnefæller
  IF p_case IN ('family','none','principal') THEN DELETE FROM family_member WHERE family_id=v_fam AND person_id=v_b; END IF;
  IF p_case='family' THEN INSERT INTO family_member(family_id,person_id,rolle) VALUES (v_fam,v_x,'partner'); END IF;
  IF p_case='both' THEN    -- rang 3's post i en anden familie med hovedpersonen (andet ægteskab)
    UPDATE family_member SET ordinal=1 WHERE family_id=v_fam AND person_id=v_a;
    PERFORM pg_temp.f5b_family(v_a,v_x,2);
  END IF;
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,jsonb_build_array(least(v_pb,v_px),greatest(v_pb,v_px)),v_sheet,v_rows);
  RESET ROLE;
  SELECT i.evidence,i.canonical_person_id INTO v_ev,v_person FROM private.source_persona_identity i WHERE i.source_persona_id=v_p;
  -- ægteskabets maskinelle binding: kun når dubletten er afklaret af familien
  SELECT private.relation_binding_state(ic.id) INTO v_state FROM private.interpretation_party_current pc
    JOIN private.interpretation_current ic ON ic.interpretation_key=pc.interpretation_key
   WHERE pc.source_persona_id=v_p AND pc.party_role='spouse';
  RETURN jsonb_build_object('ev',v_ev,'person',v_person,'a',v_a,'b',v_b,'x',v_x,'pb',v_pb,'px',v_px,'state',v_state,
    'ctl',v_ctl,'p',v_p,'samples',v_smp->'samples');
END $$;

DO $duplicate_family$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000005b609'; r jsonb; c text; v_n int; v_want text;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  FOR c, v_n IN SELECT * FROM (VALUES ('family',-5621),('none',-5622),('both',-5623)) t LOOP
    r:=pg_temp.f5b_dup_case(v_n,v_actor,c);
    v_want:=CASE c WHEN 'family' THEN 'x' ELSE 'b' END;   -- rang 3's post kun ved præcis én partner; ellers rang 1
    IF (r->>'person')::bigint<>(r->>v_want)::bigint
       OR (r#>>'{ev,display_position}')::int<>(r->>('p'||v_want))::int
       OR r#>>'{ev,candidate_rank}'<>(CASE c WHEN 'family' THEN '3' ELSE '1' END)
       OR r#>>'{ev,duplicate_binding}'<>(CASE c WHEN 'family' THEN 'family' ELSE 'rank' END)
       OR (r#>>'{ev,duplicate_family_matches}')::int<>(CASE c WHEN 'family' THEN 1 WHEN 'none' THEN 0 ELSE 2 END)
       OR jsonb_array_length(r#>'{ev,same_individual_person_ids}')<>2
       -- ægteskabet: bindes kun ved 'family' (til rang 3's post); ved 'both' står rang 1 i en familie med hovedpersonen,
       -- så uden vagten ville det bindes maskinelt — det skal vente på redaktøren
       OR (c='family' AND (r#>>'{state,counterpart_person_id}')::bigint IS DISTINCT FROM (r->>'x')::bigint)
       OR (c<>'family' AND jsonb_typeof(r->'state') IS DISTINCT FROM 'null' AND r->'state' IS NOT NULL) THEN
      RAISE EXCEPTION 'CONTROL_TEST_FAILED: dubletregel % %',c,r;
    END IF;
  END LOOP;
  -- Hovedpersonen selv vælges aldrig foran en anden post (review fund 3): rang 2 (hovedpersonen) = rang 3, ingen i familien.
  r:=pg_temp.f5b_dup_case(-5624,v_actor,'principal');
  IF (r->>'person')::bigint<>(r->>'x')::bigint OR r#>>'{ev,duplicate_binding}'<>'rank'
     OR (r#>>'{ev,duplicate_family_matches}')::int<>0 OR r->'state' IS NOT NULL AND jsonb_typeof(r->'state')<>'null' THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: dubletregel hovedperson %',r;
  END IF;
  RAISE NOTICE 'OK: dubletreglen — familiens post vinder (også rang 3 og uanset plads) og ægteskabet bindes; ingen eller begge i familien ⇒ bedst rangerede (aldrig hovedpersonen), uafklaret, ægteskabet venter';
END $duplicate_family$;

-- Sagen til redaktøren (review fund 1 og 5). (a) Den uafklarede dublet står i køen (`duplicate_unresolved`);
-- redaktørens nye afgørelse fjerner den og frigiver ægteskabet. (b) Kontrolstatus: en senere afgørelse inden for den
-- dubletmængde, mennesket nævnte, bevarer `passed`; en uden for (en ændret stikprøveafgørelse, §7.2) giver `failed`.
-- (b) bruger en verden uden ændringer efter registreringen (ellers kandidatinput_aendret).
DO $duplicate_resolve$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000005b610'; r jsonb; v_i int; v_q int; v_pos text; v_st jsonb;
  v_sheet text:=repeat('a',64); v_rows text:=repeat('b',64); v_p uuid; w jsonb; v_ctl uuid; v_smp jsonb;
  v_pe int; v_po int; v_a bigint; v_x bigint;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  -- (a)
  r:=pg_temp.f5b_dup_case(-5625,v_actor,'both');
  IF r#>>'{ev,duplicate_binding}'<>'rank' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: forudsætning %',r; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_q FROM red_source_persona_queue('duplicate_unresolved',-5625) q
   WHERE q.source_persona_id=(r->>'p')::uuid AND q.reason='duplicate_unresolved';
  IF v_q<>1 THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: uafklaret dublet ikke i køen'; END IF;
  -- en forseglet kørsel tillader kun arkets afgørelser; redaktøren afgør efter evalueringen (her failed pga. testens
  -- ændringer efter registreringen — uden betydning for (a))
  PERFORM red_evaluate_identity_control_run((r->>'ctl')::uuid);
  PERFORM red_afgoer_source_persona((r->>'p')::uuid,1,'same',(r->>'x')::bigint,'dublet afgjort af redaktøren','{}'::jsonb);
  SELECT count(*) INTO v_q FROM red_source_persona_queue('duplicate_unresolved',-5625) q WHERE q.source_persona_id=(r->>'p')::uuid;
  IF v_q<>0 THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: afgjort dublet stadig i køen'; END IF;
  RESET ROLE;
  SELECT private.relation_binding_state(ic.id) INTO v_st FROM private.interpretation_party_current pc
    JOIN private.interpretation_current ic ON ic.interpretation_key=pc.interpretation_key
   WHERE pc.source_persona_id=(r->>'p')::uuid AND pc.party_role='spouse';
  IF (v_st->>'counterpart_person_id')::bigint IS DISTINCT FROM (r->>'x')::bigint THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: ægteskabet frigives ikke efter rettelsen %',v_st;
  END IF;
  -- (b) verden 'par': kort 0 = rang 1 (familiens post) og rang 2 (navnefælle), øvrige kort med maskinens plads
  w:=pg_temp.f5b_control_world(-5626,v_actor,'par');
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl);
  PERFORM red_seal_identity_control_run(v_ctl,v_sheet,v_rows);
  RESET ROLE;
  FOR v_i IN 0..2 LOOP
    v_p:=(v_smp->'samples'->v_i->>'source_persona_id')::uuid;
    SELECT max(m.key::int) FILTER (WHERE m.value=s.expected),max(m.key::int) FILTER (WHERE c.rank=2),
           max(c.candidate_person_id) FILTER (WHERE c.rank=2),max(c.candidate_person_id) FILTER (WHERE c.rank=3)
      INTO v_pe,v_po,v_a,v_x
      FROM private.identity_control_sample s, jsonb_each_text(s.mapping) m
      JOIN private.source_persona_identity_candidate c ON c.id=m.value::uuid
     WHERE s.control_run_id=v_ctl AND s.source_persona_id=v_p;
    SET LOCAL ROLE authenticated;
    IF v_i=0 THEN
      PERFORM pg_temp.f5b_decide_same(v_ctl,v_p,jsonb_build_array(least(v_pe,v_po),greatest(v_pe,v_po)),v_sheet,v_rows);
    ELSE
      PERFORM pg_temp.f5b_decide_sample(v_ctl,v_p,v_pe::text,v_sheet,v_rows);
    END IF;
    RESET ROLE;
  END LOOP;
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  SELECT max(c.candidate_person_id) FILTER (WHERE c.rank=2),max(c.candidate_person_id) FILTER (WHERE c.rank=3) INTO v_a,v_x
    FROM private.source_persona_identity_candidate c WHERE c.run_id=(w->>'run')::uuid AND c.source_persona_id=v_p;
  SET LOCAL ROLE authenticated;
  IF red_evaluate_identity_control_run(v_ctl)<>'passed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: passed før rettelse'; END IF;
  PERFORM red_afgoer_source_persona(v_p,1,'same',v_a,'dubletten: den anden post','{}'::jsonb);   -- inden for mængden
  IF red_evaluate_identity_control_run(v_ctl)<>'passed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: rettelse inden for dubletmængden væltede kørslen'; END IF;
  PERFORM red_afgoer_source_persona(v_p,2,'same',v_x,'en helt anden person','{}'::jsonb);         -- uden for
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: rettelse uden for dubletmængden bevarede passed'; END IF;
  RESET ROLE;
  RAISE NOTICE 'OK: uafklaret dublet i køen; rettelsen fjerner den og frigiver ægteskabet; inden for dubletmængden bevares passed, uden for ⇒ failed';
END $duplicate_resolve$;

-- Indholds-id (#151, spec 2026-10-21-trin5ab-indholds-id-design.md §3): kontrolkørsel, stikprøve og forældrekort får id
-- af indholdet; stikprøven trækkes og kortene vises efter indhold (-v2). 23 egnede personas i ét stratum, så K=20
-- faktisk vælger (med 3 personas ville alle komme med, og trækningen kunne ikke ses).
CREATE FUNCTION pg_temp.fid_world(p_source bigint,p_actor uuid,p_n int) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; p jsonb; c jsonb; v_sp uuid; v_ids uuid[]:='{}'; v_in jsonb; v_run uuid; v_cands jsonb:='[]'; i int;
  v_fam bigint; v_fam1 bigint;
BEGIN
  s:=pg_temp.f5b_source(p_source);
  FOR i IN 1..p_n LOOP
    INSERT INTO person(id,levende,privat,status) VALUES (p_source*100-i*2,false,false,'5b'),(p_source*100-i*2-1,false,false,'5b');
    p:=pg_temp.f5b_post(p_source,s,'D-'||i,'Hoved '||i||'. g. m. Mage '||i||'.',ARRAY['Hoved '||i||'.','g. m. Mage '||i||'.'],
       p_source*100-i*2,p_actor);
    c:=pg_temp.f5b_claim(p_source,s,'relation.marriage',(p->'clauses'->>1)::uuid,'g. m. Mage '||i||'.');
    v_sp:=pg_temp.f5b_spouse(p_source,s,p,c,(p->'clauses'->>1)::uuid,'Mage '||i,1);
    v_fam:=pg_temp.f5b_family(p_source*100-i*2,p_source*100-i*2-1,1);
    IF i=1 THEN v_fam1:=v_fam; END IF;
    v_ids:=v_ids||v_sp;
  END LOOP;
  -- Et barn i familie 1 med en uafgjort forælderpåstand: ét forældrekort (modparten er hovedperson i D-1).
  INSERT INTO person(id,levende,privat,status) VALUES (p_source*100-99,false,false,'5b');
  INSERT INTO family_member(family_id,person_id,rolle) VALUES (v_fam1,p_source*100-99,'barn');
  p:=pg_temp.f5b_post(p_source,s,'D-barn','Barn Alfa. Søn af Hoved.',ARRAY['Barn Alfa.','Søn af Hoved.'],p_source*100-99,p_actor);
  c:=pg_temp.f5b_claim(p_source,s,'relation.parent',(p->'clauses'->>1)::uuid,'Søn af Hoved.');
  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
    VALUES ((c->>'key')::uuid,'principal',1,(p->>'principal')::uuid,11,'relation_persona',gen_random_uuid());
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_in:=red_identity_candidate_input(p_source,'{"mode":"undecided"}');
  FOR i IN 1..p_n LOOP
    v_cands:=v_cands||jsonb_build_array(
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*100-i*2-1,'rank',1,'score',0.95,'tier','auto',
        'basis',jsonb_build_object('signals','["name","family_partner"]'::jsonb,'corroboration_eligible',true)),
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*100-i*2,'rank',2,'score',0.4,'tier','none',
        'basis','{"signals":["name"],"corroboration_eligible":false}'::jsonb),
      jsonb_build_object('source_persona_id',v_ids[i],'candidate_person_id',p_source*100-((i%p_n)+1)*2-1,'rank',3,'score',0.3,'tier','none',
        'basis','{"signals":["name"],"corroboration_eligible":false}'::jsonb));
  END LOOP;
  v_run:=red_record_identity_candidates(jsonb_build_object('source_id',p_source,'generator_version','t','config','{}'::jsonb,
    'input_spec','{"mode":"undecided"}'::jsonb,'input_sha256',v_in->>'input_sha256'),v_cands);
  RESET ROLE;
  RETURN jsonb_build_object('run',v_run);
END $$;

DO $det_control$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b609'; w jsonb; v_ctl uuid; v_ctl2 uuid; v_run private.source_persona_identity_candidate_run%ROWTYPE;
  v_in jsonb; v_run2 uuid; v_before jsonb;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  w:=pg_temp.fid_world(-5609,v_actor,23);
  SELECT * INTO v_run FROM private.source_persona_identity_candidate_run WHERE id=(w->>'run')::uuid;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run(v_run.id);
  RESET ROLE;
  IF v_ctl IS DISTINCT FROM private.content_uuid('identity-control-run',jsonb_build_object('candidate_run_id',v_run.id)) THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: kontrol-id ikke af indholdet';
  END IF;
  -- Alle kørsler, stikprøver og forældrekort i transaktionen (også de foregående blokkes) har id af indholdet.
  IF EXISTS (SELECT 1 FROM private.identity_control_run r
              WHERE r.id<>private.content_uuid('identity-control-run',jsonb_build_object('candidate_run_id',r.candidate_run_id)))
     OR EXISTS (SELECT 1 FROM private.identity_control_sample s
              WHERE s.id<>private.content_uuid('identity-control-sample',jsonb_build_object('control_run_id',s.control_run_id,
                                                'source_persona_id',s.source_persona_id)))
     OR EXISTS (SELECT 1 FROM private.identity_control_parent_card pc
              WHERE pc.id<>private.content_uuid('identity-control-parent-card',jsonb_build_object('control_run_id',pc.control_run_id,
                                                'interpretation_key',pc.interpretation_key)))
     OR NOT EXISTS (SELECT 1 FROM private.identity_control_parent_card) THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: stikprøve- eller kort-id ikke af indholdet';
  END IF;
  -- Trækningen: de 20 udtrukne er de 20 laveste control-sample-v2-hashes af (input, config, persona_key).
  IF (SELECT count(*) FROM private.identity_control_sample WHERE control_run_id=v_ctl)<>20
     OR (SELECT array_agg(s.source_persona_id::text ORDER BY s.source_persona_id::text COLLATE "C")
           FROM private.identity_control_sample s WHERE s.control_run_id=v_ctl)
        IS DISTINCT FROM
        (SELECT array_agg(pid ORDER BY pid COLLATE "C") FROM (
           SELECT c.source_persona_id::text AS pid FROM private.source_persona_identity_candidate c
             JOIN private.source_persona sp ON sp.id=c.source_persona_id
            WHERE c.run_id=v_run.id AND c.rank=1
            ORDER BY encode(extensions.digest(convert_to('control-sample-v2:'||v_run.input_sha256||':'||v_run.config_sha256||':'||sp.persona_key,
                     'UTF8'),'sha256'),'hex') COLLATE "C" LIMIT 20) q) THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: stikprøven er ikke trukket efter indhold';
  END IF;
  -- Visningen: kortets pladser følger control-display-v2-hashen af (input, config, persona_key, candidate_person_id).
  IF EXISTS (SELECT 1 FROM private.identity_control_sample s JOIN private.source_persona sp ON sp.id=s.source_persona_id
              WHERE s.control_run_id=v_ctl
                AND (SELECT array_agg(m.value ORDER BY m.key::int) FROM jsonb_each_text(s.mapping) m)
                    IS DISTINCT FROM
                    (SELECT array_agg(m.value ORDER BY encode(extensions.digest(convert_to('control-display-v2:'||v_run.input_sha256||':'||
                              v_run.config_sha256||':'||sp.persona_key||':'||c.candidate_person_id::text,'UTF8'),'sha256'),'hex') COLLATE "C")
                       FROM jsonb_each_text(s.mapping) m JOIN private.source_persona_identity_candidate c ON c.id=m.value::uuid)) THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: kortets visning er ikke efter indhold';
  END IF;
  -- Review Focus 3: efter failed giver en ny kandidatkørsel (ny config) med årsag et nyt kontrol-id; den gamle er uændret.
  SELECT jsonb_agg(jsonb_build_array(s.id,s.mapping,s.expected) ORDER BY s.id) INTO v_before
    FROM private.identity_control_sample s WHERE s.control_run_id=v_ctl;
  SET LOCAL ROLE authenticated;
  PERFORM red_seal_identity_control_run(v_ctl,repeat('e',64),repeat('f',64));
  v_in:=red_identity_candidate_input(-5609,'{"mode":"undecided"}');
  v_run2:=red_record_identity_candidates(jsonb_build_object('source_id',-5609,'generator_version','t2','config','{"v":2}'::jsonb,
    'input_spec','{"mode":"undecided"}'::jsonb,'input_sha256',v_in->>'input_sha256'),'[]'::jsonb);
  IF red_evaluate_identity_control_run(v_ctl)<>'failed' THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: forældet kørsel bestod'; END IF;
  v_ctl2:=red_register_identity_control_run(v_run2,'config rettet; test');
  RESET ROLE;
  IF v_ctl2=v_ctl OR v_ctl2 IS DISTINCT FROM private.content_uuid('identity-control-run',jsonb_build_object('candidate_run_id',v_run2))
     OR (SELECT jsonb_agg(jsonb_build_array(s.id,s.mapping,s.expected) ORDER BY s.id) FROM private.identity_control_sample s
          WHERE s.control_run_id=v_ctl) IS DISTINCT FROM v_before THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: ny kontrolkørsel efter failed';
  END IF;
  RAISE NOTICE 'OK: kontrolkørsel, stikprøve og forældrekort med id af indholdet; trækning og visning efter indhold (-v2)';
END $det_control$;

-- import-l1b-rester (e): en importgate-kørsel (generator_version import-gate-*) efter rank-kørslen er aldrig kildens gældende kandidatkørsel. Den gør ikke
-- en forseglet kontrolkørsel failed (control_run_status), kan ikke selv få en kontrolkørsel, og stikprøvevagten (IDENTITY_CONTROL_SAMPLE_NOT_SEALED)
-- gælder stadig for rank-kørslens ikke-forseglede kontrolkørsel.
DO $identity_control_gate$
DECLARE
  v_actor uuid:='11000000-0000-0000-0000-00000005b6a1';
  w jsonb; v_ctl uuid; v_gate uuid; v_stat text; v_w2 jsonb; v_ctl2 uuid; v_smp jsonb; v_p uuid; v_gate2 uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  -- Forseglet kontrolkørsel: status før og efter gatekørslen er den samme (og ikke failed).
  w:=pg_temp.f5b_control_world(-5691,v_actor);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl:=red_register_identity_control_run((w->>'run')::uuid);
  PERFORM red_seal_identity_control_run(v_ctl,repeat('e',64),repeat('f',64));
  v_stat:=red_evaluate_identity_control_run(v_ctl);
  RESET ROLE;
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,
    persona_count,candidate_count,created_by,created_by_name)
    VALUES (-5691,'import-gate-2','{"kandidat":0.6,"sikker":0.9,"led":"A"}',repeat('7',64),'{"mode":"list"}',repeat('6',64),repeat('5',64),0,0,v_actor,'gate')
    RETURNING id INTO v_gate;
  SET LOCAL ROLE authenticated;
  IF v_stat='failed' OR red_evaluate_identity_control_run(v_ctl) IS DISTINCT FROM v_stat THEN
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: gatekørslen ændrede kontrolkørslens status (% -> %)',v_stat,red_evaluate_identity_control_run(v_ctl);
  END IF;
  -- Gatekørslen er ikke gældende: den kan ikke få en kontrolkørsel; rank-kørslens registrering er stadig idempotent.
  BEGIN
    PERFORM red_register_identity_control_run(v_gate);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: kontrolkørsel for en gatekørsel';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CANDIDATE_RUN_STALE%' THEN RAISE; END IF; END;
  IF red_register_identity_control_run((w->>'run')::uuid)<>v_ctl THEN RAISE EXCEPTION 'CONTROL_TEST_FAILED: registrering efter gatekørsel ikke idempotent'; END IF;
  RESET ROLE;
  -- Stikprøvevagten: en ikke-forseglet kontrolkørsel afviser stadig en stikprøveafgørelse, også med en gatekørsel som kildens nyeste kørsel.
  v_w2:=pg_temp.f5b_control_world(-5692,v_actor);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  v_ctl2:=red_register_identity_control_run((v_w2->>'run')::uuid);
  v_smp:=red_identity_control_sample(v_ctl2);
  v_p:=(v_smp->'samples'->0->>'source_persona_id')::uuid;
  RESET ROLE;
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,
    persona_count,candidate_count,created_by,created_by_name)
    VALUES (-5692,'import-gate-2','{"kandidat":0.6,"sikker":0.9,"led":"A"}',repeat('7',64),'{"mode":"list"}',repeat('6',64),repeat('5',64),0,0,v_actor,'gate')
    RETURNING id INTO v_gate2;
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM red_afgoer_source_persona(v_p,0,'unresolved',NULL,'web før forsegling','{}'::jsonb);
    RAISE EXCEPTION 'CONTROL_TEST_FAILED: afgjort før forsegling efter gatekørsel';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'IDENTITY_CONTROL_SAMPLE_NOT_SEALED%' THEN RAISE; END IF; END;
  RESET ROLE;
  RAISE NOTICE 'OK: gatekørsel er aldrig gældende — kontrolstatus uændret, ingen kontrolkørsel for den, stikprøvevagten holder';
END $identity_control_gate$;

ROLLBACK;
