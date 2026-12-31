-- Opsætning til tests/sql/test-tillaeg-to-sessioner.sh (#883 opgave 11b). Køres i samme psql-session som gruppen `program` i test-tillaeg-kerne.sql,
-- så fixturhjælperne og tillægget pp-lille findes. Lægger de rækker til, som redaktørens rigtige kald har brug for, og udvider arkets mål med dem.
-- Alle navne, datoer og steder er opdigtede. public.to_sessioner_kald har hvert kald, forespørgslen `efter`, der er sand, når det er gemt,
-- og forespørgslen `foer`, der giver den sum, kaldet kræver (:'sum'): redaktøren henter den i sin egen forbindelse, før hun begynder.
CREATE TABLE public.to_sessioner_kald(celle text PRIMARY KEY, sql text NOT NULL, efter text NOT NULL, foer text);
REVOKE ALL ON public.to_sessioner_kald FROM PUBLIC,anon;
GRANT SELECT ON public.to_sessioner_kald TO authenticated;

BEGIN;
-- K2 og K4: to godser i målet. K5: en person uden for målet, som er den samme som en målperson.
INSERT INTO public.estate(id,navn,slags) VALUES (-98041,'Kvastegaard','gård'),(-98042,'Penselgaard','gård');
INSERT INTO public.person(id,levende,privat,staged) VALUES (-98060,false,false,false);
-- Sletning: målpersonen står også i kildens register. Så tager sletningen kildens skrivelåse (P4), men ikke importens egen lås (P0): personens kort er
-- endnu ikke koblet, og P0 tages kun for personer med en kildeperson i en mærket kilde.
INSERT INTO public.person_external_id(person_id,source_id,record_key) VALUES (-98001,-990061,'to-sessioner-98001');
-- K1: endnu en påstand om det faktum, tillægget lægger en påstand til.
INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst) VALUES (-98051,'fact',-98011,'Kvastmester');
INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (-98051,-97091,'8','Prøvebogen s. 8');
-- K3: en importeret påstand om målpersonen -98002 og et forslag, der retter den; det samme uden for målet på tl-ude (-97002) i kilden -97091, så hverken
-- rækken eller kildepersonen ligger i tillæggets låse.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-98012,'person',-98002,'erhverv'),(-98013,'person',-97002,'erhverv');
INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,uforanderlig) VALUES (-98052,'fact',-98012,'Penselmager',true),(-98053,'fact',-98013,'Mosegraver',true);
INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (-98052,-990061,'10','Prøvebogen s. 10'),(-98053,-97091,'11','Prøvebogen s. 11');
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',-98012,-98052,'afklaret'),('fact',-98013,-98053,'afklaret');
SELECT pg_temp.tf_forslag('to-ret-maal',98002,'person.occupation','"Penselmester"') \g /dev/null
DO $$
DECLARE v_run uuid:=gen_random_uuid(); v_rend uuid; v_occ uuid; v_obs uuid; v_persona uuid; v_id uuid:=gen_random_uuid();
BEGIN
  INSERT INTO private.extraction_run(id,source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (v_run,-97091,'to-sessioner','fixture','fixture','fixture',repeat('1',64),'{}');
  INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES (-97091,'to-sessioner','pdf_text_layer',repeat('2',64),'{}') RETURNING id INTO v_rend;
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,
      structural_fingerprint,extraction_run_id)
    VALUES (v_rend,'to-sessioner',11,11,0,10,'Mosemester',repeat('3',64),repeat('4',64),v_run) RETURNING id INTO v_occ;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_occ,'person_post',11,11,0,10,'Mosemester','clear','fixture',v_run) RETURNING id INTO v_obs;
  INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (-97091,'to-ude',v_run) RETURNING id INTO v_persona;
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
    VALUES (v_persona,-97002,'accepted',1,'{"fixture":"to-sessioner"}','11000000-0000-0000-0000-00000000ca03','fixture',clock_timestamp());
  INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
    SELECT source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at
    FROM private.source_persona_identity WHERE source_persona_id=v_persona;
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
      derivation_kind,confidence,status,method,extraction_run_id)
    VALUES (v_id,gen_random_uuid(),1,-97091,v_persona,'property','person.occupation','"Mosemester"','fixture','model_inference',0.9,'proposed','fixture',v_run);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_id,v_obs,'supporting',1);
  INSERT INTO tf_forslag SELECT 'to-ret-ude',interpretation_key,-97002,predicate,value FROM private.interpretation WHERE id=v_id;
END $$;
-- Sletning, mærket kilde: et tillæg på grundlagets egen tekst (bogtekst `ingen`). Kun det kan møde en kildetekst-sletning: et tillæg med ny tekst er »delvist
-- skrevet«, fra dets forslag er gemt, og til det er udgivet, og så længe afviser red_slet_kildetekst (BOGTEKST_IMPORT_AABEN).
SELECT pg_temp.tf_post(98030,pg_temp.tl('tl-fk')) \g /dev/null
SELECT pg_temp.tf_forslag('to-ingen',98030,'person.occupation','"Kvastelærer"') \g /dev/null
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
SELECT i.id,g.s3_batch_ids[1],980030,'private.interpretation',jsonb_build_object('id',x.id),'INSERT','skelet',true
FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
CROSS JOIN tf_forslag f JOIN private.interpretation x ON x.interpretation_key=f.noegle WHERE i.import_key='person-970' AND f.navn='to-ingen';
SELECT pg_temp.ar_profil('to-ingen',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg('person-970','ingen',ARRAY['person.occupation']))) \g /dev/null
SELECT pg_temp.ar_import('to-ingen','to-ingen') \g /dev/null
INSERT INTO pg_plan(navn,imp) VALUES ('to-ingen','to-ingen');
SELECT pg_temp.pp_ark('to-ingen') \g /dev/null
UPDATE public.program_proeve SET ark=jsonb_set(ark,'{personer}','[]') WHERE navn='to-ingen';
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
SELECT set_config('app.change_set_id','',true) \g /dev/null
COMMIT;

-- K4: redaktørens egen rettelse af et gods i målet, som hun så fortryder.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT public.red_saet_estate(-98042,'Penselborg','gård') \g /dev/null
COMMIT;

UPDATE public.program_proeve SET ark=jsonb_set(ark,'{maal,godser}','[-98042,-98041]') WHERE navn='pp-lille';
UPDATE public.program_proeve SET ark=ark||jsonb_build_object('tilstand',private.tillaeg_tilstand(ark->'maal',import_id));

-- Retter en importeret påstand til forslagets værdi, som kortet i redaktionen kalder det.
CREATE FUNCTION pg_temp.ts_ret(p_faktum bigint,p_paastand bigint,p_vaerdi text,p_kilde bigint,p_forslag text) RETURNS text LANGUAGE sql AS $$
  SELECT format('SELECT public.red_ret_paastand(%s,%L,''bogen_har_ret'',%L)',p_paastand,jsonb_build_object('fact_id',p_faktum,'faktatype','erhverv',
    'vaerdi_tekst',p_vaerdi,'date_raw',NULL,'valgt_assertion_id',p_paastand,'citation_sources',jsonb_build_array(p_kilde)),
    (SELECT i.id FROM private.interpretation_current i JOIN tf_forslag f ON f.noegle=i.interpretation_key WHERE f.navn=p_forslag))
$$;
INSERT INTO public.to_sessioner_kald VALUES
  ('K1','SELECT public.red_set_konklusion(-98051)','SELECT valgt_assertion_id=-98051 FROM public.conclusion WHERE target_type=''fact'' AND target_id=-98011'),
  ('K2','SELECT public.red_saet_estate(-98041,''Kvasteborg'',''gård'')','SELECT navn=''Kvasteborg'' FROM public.estate WHERE id=-98041'),
  ('K3',pg_temp.ts_ret(-98012,-98052,'Penselmager',-990061,'to-ret-maal'),'SELECT vaerdi_tekst=''Penselmester'' FROM public.assertion WHERE id=-98052'),
  ('ude',pg_temp.ts_ret(-98013,-98053,'Mosegraver',-97091,'to-ret-ude'),'SELECT vaerdi_tekst=''Mosemester'' FROM public.assertion WHERE id=-98053'),
  ('flyt','SELECT public.red_flyt_barn(-98023,-98022,-98007)','SELECT array_agg(family_id)=''{-98022}'' FROM public.family_member WHERE person_id=-98007 AND rolle=''barn'''),
  ('biografi',(SELECT format('SELECT public.red_revider_publiceret_person_narrative_record(%s,-990061,%L,''Rettet tekst, opdigtet.'',:''sum'')',n.subjekt_id,r.record_key)
     FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id JOIN private.source_record r ON r.id=b.source_record_id
     WHERE b.status='published' AND r.source_id=-990061 ORDER BY n.id DESC LIMIT 1),'SELECT count(*)=1 FROM public.narrative WHERE tekst=''Rettet tekst, opdigtet.'''),
  ('K4',(SELECT format('SELECT public.red_fortryd_change_set(%s)',max(id)) FROM public.change_set WHERE operation='red_saet_estate' AND subjekt_id=-98042),
     'SELECT navn=''Penselgaard'' FROM public.estate WHERE id=-98042'),
  ('K5','SELECT public.red_samme_som(-98060,-98004)','SELECT count(*)=1 FROM public.relation WHERE rolle=''samme_som'' AND -98060 IN (subjekt_id,objekt_id)'),
  ('slet','SELECT public.red_slet_person_helt(-98001,:''sum'')','SELECT count(*)=0 FROM public.person WHERE id=-98001'),
  ('kildetekst',(SELECT format('SELECT public.red_slet_kildetekst(-98060,''{}'',%L,:''svar'',:''sum'')',ARRAY[post->>'record']::uuid[]) FROM tf_poster WHERE nr=98030),
     (SELECT format('SELECT value::text LIKE ''%%█%%'' FROM private.interpretation_current WHERE interpretation_key=%L',noegle) FROM tf_forslag WHERE navn='to-ingen'));
UPDATE public.to_sessioner_kald SET foer=CASE celle
  WHEN 'biografi' THEN 'SELECT state_sha256 AS sum FROM public.red_person_narrative_records('||substring(sql from '\((\d+),')||')'
  WHEN 'slet' THEN 'SELECT public.red_slet_person_helt_preview(-98001)->>''sha256'' AS sum'
  -- Alt, dækningen kræver et svar på, lades stå.
  WHEN 'kildetekst' THEN 'SELECT v->>''sha256'' AS sum,(SELECT coalesce(jsonb_agg(jsonb_build_object(''staar'',l->''noegle'')),''[]'') FROM jsonb_array_elements(v->''skal_besvares'') l) AS svar FROM '
    ||replace(replace(sql,'SELECT public.red_slet_kildetekst(','public.red_slet_kildetekst_preview('),':''svar'',:''sum'')','''[]'')')||' v' END;
\echo 'OK tillaeg-to-sessioner: opsætning'
