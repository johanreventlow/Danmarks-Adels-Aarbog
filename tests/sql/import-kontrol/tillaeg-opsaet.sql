-- Opdigtet fixture til tests/sql/test-import-tillaeg.py (tillægstrinnet gennem den rigtige driver og runner). COMMITter; kør i en kopi af testbasen.
-- Python-testen kører filen (og fixturerne, den læser) i en kopi, hvor kilden -990061 er erstattet af et positivt id: driverens profiler kræver det.
-- Variabler: rygrad_config og relation_config (profilernes writer_config, som driverens profilfiler har dem), rygrad_profil og relation_profil (id'er).
-- Importernes id, pakke-sha og S3-manifest står i public.tillaeg_test(navn, import_id, scenarie).
BEGIN;
\ir rygrad-fixture.sql
\ir hjaelpere.sql
\ir person-fixture.sql
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT -990061,p.id,'tillaeg-fixture-v1',private.reimport_canonical_json_sha256(p.c),p.c
  FROM (VALUES (:'rygrad_profil',:'rygrad_config'::jsonb),(:'relation_profil',:'relation_config'::jsonb)) p(id,c);
INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form)
VALUES (:'relation_config'::jsonb#>>'{rendition_metadata,relation_profile}',-990061,'{"relation.marriage":"v3"}','folded') ON CONFLICT DO NOTHING;
CREATE TEMP TABLE tillaeg_profiler ON COMMIT DROP AS SELECT :'rygrad_profil'::text AS rygrad,:'relation_profil'::text AS relation;
CREATE OR REPLACE FUNCTION pg_temp.rygrad_profil() RETURNS private.reimport_writer_profile LANGUAGE sql AS $$
  SELECT p FROM private.reimport_writer_profile p WHERE p.source_id=-990061 AND p.profile_id=(SELECT rygrad FROM pg_temp.tillaeg_profiler)
$$;
CREATE OR REPLACE FUNCTION pg_temp.rygrad_import(p_key text) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.red_create_import(p_key,-990061,
    (SELECT jsonb_agg(jsonb_build_object('profile_id',p.profile_id,'profile_sha256',p.profile_sha256) ORDER BY p.profile_id)
       FROM private.reimport_writer_profile p JOIN pg_temp.tillaeg_profiler t ON p.profile_id IN (t.rygrad,t.relation) WHERE p.source_id=-990061))
$$;

-- Offentlige, afdøde personer, som findes i forvejen (gatens prod-kandidater): én mulig Bo Betasen og to Jens Julkilde.
INSERT INTO public.person(id,staged,levende,privat) VALUES (990101,false,false,false),(990102,false,false,false),(990103,false,false,false);
-- Fixturernes egne personer har faste id'er; de personer, writerne opretter, skal ligge efter dem.
SELECT setval('public.person_id_seq',990200);
SELECT public.red_upsert_fakta('person',x.id,'navn',x.navn,NULL,NULL,NULL,NULL,'Opdigtet') IS NOT NULL
  FROM (VALUES (990101,'Bo Betasen'),(990102,'Jens Julkilde'),(990103,'Jens Julkilde')) x(id,navn) \g /dev/null
SELECT public.red_upsert_fakta('person',x.id,'fødsel',NULL,make_date(x.aar,1,1),make_date(x.aar,12,31),NULL,x.aar::text,'Opdigtet') IS NOT NULL
  FROM (VALUES (990101,1704),(990102,1712),(990103,1712)) x(id,aar) \g /dev/null

-- En import med posterne i p_specs, som S1-S4 efterlader den: posterne i en fanget setup-batch, fortolkningerne på S3-batchens skriveliste, ingen
-- ægtefællepersonaer (dem skriver trinnet relationspersona) og ingen godkendelse. `vielser` er S3's relation.marriage-forslag uden parter.
CREATE FUNCTION pg_temp.tl_scenarie(p_nr integer,p_specs jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_import uuid:=pg_temp.rygrad_import('tillaeg-'||p_nr); v_pakke text:=pg_temp.rygrad_sha('tillaeg-pakke-'||p_nr);
  v_run uuid:=gen_random_uuid(); v_rend uuid:=gen_random_uuid(); v_src jsonb; v_m text:=pg_temp.rygrad_sha('tillaeg-m-'||p_nr);
  v_p text:=pg_temp.rygrad_sha('tillaeg-p-'||p_nr); v_setup uuid; v_slaegt bigint; v_scheme bigint; v_entry bigint; v_lineage bigint; v_spec jsonb; v_post jsonb;
  v_res jsonb:='{}'; v_v jsonb; v_id uuid; v_s3 jsonb;
BEGIN
  v_setup:=public.red_begin_import_batch(v_import,pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}'),v_m,v_p);
  INSERT INTO private.extraction_run(id,source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (v_run,-990061,'tillaeg-'||p_nr,'fixture','fixture','fixture',repeat('1',64),'{}');
  INSERT INTO private.source_rendition(id,source_id,rendition_key,rendition_kind,content_sha256,metadata)
    VALUES (v_rend,-990061,'tillaeg-r-'||p_nr,'pdf_text_layer',repeat('2',64),'{}');
  v_src:=jsonb_build_object('run',v_run,'rend',v_rend);
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug) VALUES ('Tillægsslægt '||p_nr,'Tillægsslægt '||p_nr,'tillaeg-'||p_nr) RETURNING id INTO v_slaegt;
  INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (v_slaegt,-990061,'stamtavle','tillaeg '||p_nr) RETURNING id INTO v_scheme;
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) VALUES (v_scheme,v_slaegt,'A','Linje A',1) RETURNING id INTO v_entry;
  INSERT INTO public.lineage(slaegt_id,canonical_label,navn) VALUES (v_slaegt,'A. linje','Tillægslinje '||p_nr) RETURNING id INTO v_lineage;   -- som mk_linje: S8
  INSERT INTO public.lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind) VALUES (v_entry,v_lineage,v_slaegt,'canonical');
  FOR v_spec IN SELECT value FROM jsonb_array_elements(p_specs) LOOP
    v_post:=pg_temp.pf_post(v_src,v_entry,v_spec,p_nr);
    FOR v_v IN SELECT value FROM jsonb_array_elements(coalesce(v_spec->'vielser','[]'::jsonb)) LOOP
      v_id:=gen_random_uuid();
      INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
        derivation_kind,confidence,status,method,extraction_run_id)
      VALUES (v_id,gen_random_uuid(),1,-990061,NULL,'relation','relation.marriage',jsonb_build_object('raw',v_v->>'raw','normalized',v_v->>'raw'),
        'fixture','model_inference',0.9,'proposed','fixture',v_run);
      INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
        VALUES (v_id,(v_post#>>ARRAY['clauses',v_v->>'klausul'])::uuid,'supporting',1);
      v_post:=v_post||jsonb_build_object('vielse',private.import_vielse_noegle(v_id),'klausul',v_v->>'raw');
    END LOOP;
    v_res:=v_res||jsonb_build_object(v_spec->>'key',v_post);
  END LOOP;
  PERFORM public.red_finalize_import_batch(v_setup);
  v_s3:=pg_temp.rygrad_s3(v_import,'tillaeg-s3-'||p_nr,v_pakke);
  SET LOCAL session_replication_role=replica;   -- som fm_s3_flyt: fortolkningerne er S3's
  UPDATE private.creation_import_write w SET batch_id=(v_s3->>'batch_id')::uuid
   WHERE w.import_id=v_import AND w.tabel='private.interpretation' AND w.op='INSERT';
  SET LOCAL session_replication_role=origin;
  RETURN jsonb_build_object('import',v_import,'pakke',v_pakke,'s3',v_s3,'records',v_res);
END $$;

CREATE TABLE public.tillaeg_test(navn text PRIMARY KEY, import_id uuid NOT NULL, scenarie jsonb NOT NULL);
-- Posterne (nøgle: hvad ægtefællen eller posten viser). Navnene deler ikke forbogstav, så gaten kun parrer dem, der skal parres.
INSERT INTO public.tillaeg_test
SELECT 'fuld',(s->>'import')::uuid,s FROM pg_temp.tl_scenarie(1,$j$[
  {"key":"va","text":"Vibe Malurthøj, f. 1700, † 1760. g. m. Anna Alfadal, f. 1702.","klausuler":["Vibe Malurthøj, f. 1700, † 1760.","g. m. Anna Alfadal, f. 1702."],
   "interps":[["person.name","Vibe Malurthøj"],["person.birth","f. 1700"],["person.death","† 1760"]],"vielser":[{"klausul":1,"raw":"g. m. Anna Alfadal, f. 1702."}]},
  {"key":"rb","text":"Rim Timmerdug, f. 1703. g. m. Bo Betasen, f. 1704.","klausuler":["Rim Timmerdug, f. 1703.","g. m. Bo Betasen, f. 1704."],
   "interps":[["person.name","Rim Timmerdug"],["person.birth","f. 1703"]],"vielser":[{"klausul":1,"raw":"g. m. Bo Betasen, f. 1704."}]},
  {"key":"dc","text":"Dis Mosegaard, f. 1705. g. m. Cille Gammelholt, f. 1706.","klausuler":["Dis Mosegaard, f. 1705.","g. m. Cille Gammelholt, f. 1706."],
   "interps":[["person.name","Dis Mosegaard"],["person.birth","f. 1705"]],"vielser":[{"klausul":1,"raw":"g. m. Cille Gammelholt, f. 1706."}]},
  {"key":"cg","text":"Cille Gammelholt, f. 1706. g. m. Dis Mosegaard.","klausuler":["Cille Gammelholt, f. 1706.","g. m. Dis Mosegaard."],
   "interps":[["person.name","Cille Gammelholt"],["person.birth","f. 1706"]],"vielser":[{"klausul":1,"raw":"g. m. Dis Mosegaard."}]},
  {"key":"ed","text":"Egil Dybdal, f. 1707. g. m. Fie Fyrreskov, f. 1850.","klausuler":["Egil Dybdal, f. 1707.","g. m. Fie Fyrreskov, f. 1850."],
   "interps":[["person.name","Egil Dybdal"],["person.birth","f. 1707"]],"vielser":[{"klausul":1,"raw":"g. m. Fie Fyrreskov, f. 1850."}]},
  {"key":"gh","text":"Gro Hedelund, f. 1709. g. m. Hans Havnegaard.","klausuler":["Gro Hedelund, f. 1709.","g. m. Hans Havnegaard."],
   "interps":[["person.name","Gro Hedelund"],["person.birth","f. 1709"]],"vielser":[{"klausul":1,"raw":"g. m. Hans Havnegaard."}]},
  {"key":"il","text":"Ib Lundegaard, f. 1711. g. m. Jens Julkilde, f. 1712.","klausuler":["Ib Lundegaard, f. 1711.","g. m. Jens Julkilde, f. 1712."],
   "interps":[["person.name","Ib Lundegaard"],["person.birth","f. 1711"]],"vielser":[{"klausul":1,"raw":"g. m. Jens Julkilde, f. 1712."}]},
  {"key":"kk1","text":"Kai Kornblomst, f. 1708.","klausuler":["Kai Kornblomst, f. 1708."],
   "interps":[["person.name","Kai Kornblomst"],["person.birth","f. 1708"]]},
  {"key":"kk2","text":"Kai Kornblomst, f. 1708, † 1850.","klausuler":["Kai Kornblomst, f. 1708, † 1850."],
   "interps":[["person.name","Kai Kornblomst"],["person.birth","f. 1708"],["person.death","† 1850"]]},
  {"key":"nn","text":"Nis Nordenskov, f. 1710. g. m. NN.","klausuler":["Nis Nordenskov, f. 1710.","g. m. NN."],
   "interps":[["person.name","Nis Nordenskov"],["person.birth","f. 1710"]],"vielser":[{"klausul":1,"raw":"g. m. NN."}]}
]$j$::jsonb) s;
INSERT INTO public.tillaeg_test
SELECT 'tom',(s->>'import')::uuid,s FROM pg_temp.tl_scenarie(2,$j$[
  {"key":"ot","text":"Otto Overgaard, f. 1713.","klausuler":["Otto Overgaard, f. 1713."],"interps":[["person.name","Otto Overgaard"],["person.birth","f. 1713"]]}
]$j$::jsonb) s;
COMMIT;
