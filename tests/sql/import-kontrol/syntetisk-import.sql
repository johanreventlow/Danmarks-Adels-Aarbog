-- tests/sql/import-kontrol/syntetisk-import.sql — den syntetiske imports tre batches (7b L0 Task 5), delt af
-- test-creation-import.sql (gruppe syntetisk) og test-import-sammenligning.sh (Task 8). Kræver syntetisk-hjaelpere.sql,
-- redaktørens uid og l0s.import, l0s.link og l0s.placering_* (fra syntetisk-fixture.sql) i transaktionen. Sætter
-- l0s.b1-3, l0s.res1-3, l0s.persona1-2, l0s.person1-2 og l0s.sha_b2 transaktionslokalt. Committes ikke her.
-- Batch 1 (kilde): to source_evidence-elementer.
DO $t$
DECLARE v_b uuid; v_el jsonb; v_key text; v_res jsonb;
BEGIN
  SELECT jsonb_object_agg('source-evidence:'||k,jsonb_build_object('disposition','retain_source_only','source_record_key',k,
           'source_span',jsonb_build_object('char_from',0,'char_to',20),'page_evidence',jsonb_build_object('page_from',p,'page_to',p),
           'verbatim_text','testslaegt-s kildepost '||p,'rendition_content_sha256',repeat('5',64)))
    INTO v_el FROM (VALUES ('testslaegt-s-k1',1),('testslaegt-s-k2',2)) v(k,p);
  v_b:=pg_temp.ny_batch('s-kilde','{"person_creates":0,"source_evidence":2}'::jsonb,v_el);
  PERFORM set_config('l0s.b1',v_b::text,true);
  FOR v_key IN SELECT key FROM jsonb_object_keys(v_el) key ORDER BY key LOOP
    PERFORM pg_temp.writer(v_key,format('SELECT public.red_apply_reimport_source_evidence(%L,%L,%L::jsonb)::text',
                                        v_b,v_key,v_el->v_key));
  END LOOP;
  v_res:=public.red_finalize_import_batch(v_b);
  PERFORM set_config('l0s.res1',v_res::text,true);
END $t$;

-- Batch 2 (personer): to person_create-elementer i samme transaktion. Person 1's narrativ linker til den fremmede
-- person ([[person:<id>|…]], parse_mentions' grammatik). Navnene er 'testperson s1'/'s2', medmindre transaktionen har
-- sat l0s.navn (test-import.sql -v navn=…; L1a Task 3, kun_navn_aendret_opdages): så '<l0s.navn>1'/'2'. Ligeså er
-- placement_basis_sha256 '2'×64, medmindre l0s.basis er sat (-v basis=<64 hex>; fix-runde 1, kun_basis_aendret_opdages).
DO $t$
DECLARE v_b uuid; v_el jsonb:='{}'::jsonb; v_key text; v_n integer; v_payload jsonb; v_p bigint; v_res jsonb; v_tekst text;
BEGIN
  FOR v_n IN 1..2 LOOP
    v_key:='testslaegt-s-p'||v_n;
    v_tekst:=CASE v_n WHEN 1 THEN format('testslaegt-s person 1 er nævnt sammen med [[person:%s|en testperson]].',
                                         current_setting('l0s.link'))
                      ELSE 'testslaegt-s person 2 uden link.' END;
    v_payload:=jsonb_build_object('source_record_key',v_key,'source_id',-990031,
      'source_span',jsonb_build_object('char_from',0,'char_to',15),'page_evidence',jsonb_build_object('page_from',1,'page_to',1),
      'verbatim_text',v_key,'rendition_content_sha256',repeat('5',64),
      'source_persona_id',gen_random_uuid(),'persona_key','l0s:'||v_key,
      'source_record_placement_id',current_setting('l0s.placering_'||replace(v_key,'-','_'))::uuid,'placement_role','principal_member',
      'placement_basis_sha256',coalesce(nullif(current_setting('l0s.basis',true),''),repeat('2',64)),'placement_review_sha256',repeat('3',64),'placement_decision_sha256',repeat('4',64),
      'name',coalesce(nullif(current_setting('l0s.navn',true),''),'testperson s')||v_n,
      'narrative',jsonb_build_object('text',v_tekst));
    v_el:=v_el||jsonb_build_object('person-create:'||v_key,v_payload);
    PERFORM set_config('l0s.persona'||v_n,v_payload->>'source_persona_id',true);
  END LOOP;
  v_b:=pg_temp.ny_batch('s-personer','{"person_creates":2,"source_evidence":0}'::jsonb,v_el);
  PERFORM set_config('l0s.b2',v_b::text,true);
  FOR v_n IN 1..2 LOOP
    v_key:='person-create:testslaegt-s-p'||v_n;
    v_p:=pg_temp.writer(v_key,format('SELECT public.red_apply_reimport_person_create(%L,%L,%L::jsonb)::text',
                                     v_b,v_key,v_el->v_key))::bigint;
    PERFORM set_config('l0s.person'||v_n,v_p::text,true);
    -- Som gatewayen efter person_create (Codex fund 3).
    PERFORM set_config('app.change_set_id','',true);
  END LOOP;
  v_res:=public.red_finalize_import_batch(v_b);
  PERFORM set_config('l0s.res2',v_res::text,true);
END $t$;

-- Batch 3 (identitet): et særskilt menneskeligt afgørelseskald på person 1's persona (version 1 → 2, samme person).
DO $t$
DECLARE v_b uuid; v_res jsonb;
BEGIN
  -- Batch 2's seneste listerække for identitetsnøglen og dens efterbillede, før batch 3 (Ruling 14).
  PERFORM set_config('l0s.sha_b2',(SELECT w.after_sha256 FROM private.creation_import_write w
     WHERE w.batch_id=current_setting('l0s.b2')::uuid AND w.tabel='private.source_persona_identity'
       AND w.pk=jsonb_build_object('source_persona_id',current_setting('l0s.persona1')) ORDER BY w.seq DESC LIMIT 1),true);
  v_b:=pg_temp.ny_batch('s-identitet','{"person_creates":0,"source_evidence":0}'::jsonb,'{}'::jsonb);
  PERFORM set_config('l0s.b3',v_b::text,true);
  PERFORM pg_temp.writer('identitet:testslaegt-s-p1',format(
    $q$SELECT private.decide_source_persona_identity(%L,%s,1,'accepted','{"basis":"human_sheet","note":"l0s"}'::jsonb,'human')::text$q$,
    current_setting('l0s.persona1'),current_setting('l0s.person1')));
  v_res:=public.red_finalize_import_batch(v_b);
  PERFORM set_config('l0s.res3',v_res::text,true);
END $t$;
