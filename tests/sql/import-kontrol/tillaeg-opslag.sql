-- presens_kendte.sql må kun genkende en person, når stamtavlens post siger det entydigt (#883 opgave 12t). Alt er opdigtet, og alt rulles tilbage.
--   psql -X -q -At -v ON_ERROR_STOP=1 -v kendte=<sti til presens_kendte.sql> -d <base med schema.sql og db-rls.sql> -f tests/sql/import-kontrol/tillaeg-opslag.sql
-- Svaret er opslagets eget JSON: kun A (post med en omtalt ægtefælle) og E (en dublet, der viser hen til sin person) må være kendt.  Svaret prøves af
-- tillaeg_ende_til_ende.py.  B har to hovedpersoner, C's anker og D's kobling er afvist, og F findes ikke.
BEGIN;
SET LOCAL session_replication_role=replica;
CREATE FUNCTION pg_temp.omtale(p_post text,p_occ uuid,p_rolle text,p_person bigint,p_status text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_obs uuid; v_omtale uuid; v_persona uuid;
BEGIN
  SELECT id INTO STRICT v_obs FROM private.source_observation WHERE occurrence_id=p_occ;
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id) VALUES (v_obs,'person_post',0,5,'Prøve',gen_random_uuid()) RETURNING id INTO v_omtale;
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (-98390,p_post||'/'||v_omtale,gen_random_uuid()) RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_persona,v_omtale,p_rolle,1);
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
    VALUES (v_persona,CASE WHEN p_status='accepted' THEN p_person END,p_status,1,'{"fixture":"opslag"}',gen_random_uuid(),'fixture',clock_timestamp());
END $$;
CREATE FUNCTION pg_temp.post(p_post text,p_person bigint,p_anker text DEFAULT 'accepted',p_status text DEFAULT 'accepted') RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_run uuid:=gen_random_uuid(); v_post uuid; v_occ uuid;
BEGIN
  INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id) VALUES (-98390,p_post,'person_post',v_run) RETURNING id INTO v_post;
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES (gen_random_uuid(),'occ-'||p_post,10,10,0,5,'Prøve',repeat('3',64),repeat('4',64),v_run) RETURNING id INTO v_occ;
  INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name) VALUES (v_occ,v_post,'accepted','{"fixture":"opslag"}',1,gen_random_uuid(),'fixture');
  IF p_anker<>'accepted' THEN
    INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name) VALUES (v_occ,v_post,p_anker,'{"fixture":"opslag"}',2,gen_random_uuid(),'fixture');
  END IF;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_occ,'person_post',10,10,0,5,'Prøve','clear','fixture',v_run);
  PERFORM pg_temp.omtale(p_post,v_occ,'primary',p_person,p_status);
  RETURN v_occ;
END $$;
INSERT INTO public.person(id,levende,privat,staged) SELECT -98390-n,false,false,false FROM generate_series(1,6) n;
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',-98395,'person',-98394,'samme_som');
SELECT pg_temp.post('A',-98391) AS a \gset
SELECT pg_temp.omtale('A',:'a','spouse',-98392,'accepted') \g /dev/null
SELECT pg_temp.post('B',-98392) AS b \gset
SELECT pg_temp.omtale('B',:'b','primary',-98393,'accepted') \g /dev/null
SELECT pg_temp.post('C',-98393,p_anker=>'rejected'),pg_temp.post('D',-98393,p_status=>'rejected'),pg_temp.post('E',-98395) \g /dev/null
SELECT set_config('session_replication_role','origin',true) \g /dev/null
\set stamtavle -98390
\set noder '{"a":"st#A","b":"st#B","c":"st#C","d":"st#D","e":"st#E","f":"st#F"}'
\i :kendte
ROLLBACK;
