-- #860 R39-56: forhåndsvisningen siger det samme som den fortrydelige sletning. For hver spærring: forhåndsvisningen giver
-- sletning_blokeret og årsagen, sletningen afviser med en kendt kode, og intet ændres. En person uden spærring kan slettes.
-- Rækkerne er opdigtede og lægges ind med session_replication_role=replica (kræver superbruger), så hele evidenskæden ikke
-- skal bygges; selve sletningen kører med fremmednøglerne slået til. Alt rulles tilbage. Forvent: OK test-slet-spaerring.
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-slet-spaerring.sql
\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('00000000-0000-0000-0000-000000008601','slet860@test.invalid');
INSERT INTO public.profiles(id,rolle,email) VALUES ('00000000-0000-0000-0000-000000008601','redaktion','slet860@test.invalid')
  ON CONFLICT (id) DO UPDATE SET rolle='redaktion';
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000008601',true) \g /dev/null
INSERT INTO public.person(id,levende,privat,staged)
  SELECT -860560-g,false,false,false FROM generate_series(1,9) g;
SET LOCAL session_replication_role=replica;
INSERT INTO public.narrative(id,subjekt_type,subjekt_id,tekst) VALUES (-860571,'person',-860561,'Opdigtet'),(-860572,'person',-860562,'Opdigtet');
INSERT INTO private.narrative_publication_event(change_set_id,stream_ref,stream_version,event_type,narrative_id,source_id,
    legacy_publication_ref,decision_basis,before_state,after_state,before_state_sha256,after_state_sha256,decided_by_name)
  SELECT -1,r,1,'baseline',-860571,-1,r,'test','{}','{}',repeat('a',64),repeat('a',64),'test' FROM (SELECT gen_random_uuid() r) x;
INSERT INTO private.narrative_legacy_publication(legacy_publication_ref,narrative_id,source_id,baseline_state,baseline_sha256,status)
  VALUES (gen_random_uuid(),-860572,-1,'{}',repeat('a',64),'withdrawn');
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  VALUES (gen_random_uuid(),-860563,'accepted',1,'{"a":1}',gen_random_uuid(),'test',now());
INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  VALUES (gen_random_uuid(),-860564,'accepted',1,'{"a":1}',gen_random_uuid(),'test',now());
INSERT INTO private.source_persona_identity_candidate(run_id,source_persona_id,candidate_person_id,rank,score,tier,basis)
  VALUES (gen_random_uuid(),gen_random_uuid(),-860565,1,0.5,'review','{"a":1}');
INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  VALUES (gen_random_uuid(),1,'prod_person','x','{}',-860566,repeat('a',64),gen_random_uuid());
INSERT INTO private.creation_import_udskudt(import_id,batch_id,element_id,family_id,person_id,person_sha256,interpretation_id,interpretation_version)
  VALUES (gen_random_uuid(),gen_random_uuid(),'x',-1,-860567,repeat('a',64),gen_random_uuid(),1);
SET LOCAL session_replication_role=origin;
SELECT set_config('app.change_set_id','',true) \g /dev/null

DO $t$
DECLARE r record; v_pv jsonb; v_msg text; v_n bigint;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      (-860561::bigint,'publicering','PERSON_HAR_NARRATIVE_PUBLICATION_HISTORY%'),(-860562,'publicering','PERSON_SLET_SPAERRET: publicering %'),
      (-860563,'kildeidentitet','PERSON_HAR_KILDEIDENTITET: %'),(-860564,'kildeidentitet','PERSON_HAR_KILDEIDENTITET: %'),
      (-860565,'kandidat','PERSON_SLET_SPAERRET: kandidat %'),(-860566,'import','PERSON_SLET_SPAERRET: import %'),
      (-860567,'import','PERSON_SLET_SPAERRET: import %')) x(pid,spaerring,fejl) LOOP
    v_pv:=public.red_slet_person_preview(r.pid);
    IF v_pv->'kan_fortrydes' IS DISTINCT FROM 'true'::jsonb OR v_pv->'sletning_blokeret' IS DISTINCT FROM 'true'::jsonb
       OR v_pv->>'spaerring' IS DISTINCT FROM r.spaerring THEN
      RAISE EXCEPTION 'SLET_SPAERRING_FAILED: forhåndsvisningen for % er %, ventede %', r.pid, v_pv, r.spaerring; END IF;
    SELECT count(*) INTO v_n FROM public.change_set;
    v_msg:=NULL;
    BEGIN PERFORM public.red_slet_person(r.pid); EXCEPTION WHEN OTHERS THEN v_msg:=SQLERRM; END;
    PERFORM set_config('app.change_set_id','',true);
    IF v_msg IS NULL OR v_msg NOT LIKE r.fejl THEN
      RAISE EXCEPTION 'SLET_SPAERRING_FAILED: sletningen af % gav «%», ventede «%»', r.pid, coalesce(v_msg,'ingen fejl'), r.fejl; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=r.pid) OR (SELECT count(*) FROM public.change_set)<>v_n THEN
      RAISE EXCEPTION 'SLET_SPAERRING_FAILED: den afviste sletning af % ændrede noget', r.pid; END IF;
  END LOOP;

  -- Uden spærring: forhåndsvisningen lover, og sletningen holder.
  v_pv:=public.red_slet_person_preview(-860568);
  IF v_pv->'sletning_blokeret' IS DISTINCT FROM 'false'::jsonb OR v_pv->'spaerring' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION 'SLET_SPAERRING_FAILED: en person uden spærring vises som %', v_pv; END IF;
  PERFORM public.red_slet_person(-860568);
  PERFORM set_config('app.change_set_id','',true);
  IF EXISTS (SELECT 1 FROM public.person WHERE id=-860568) THEN RAISE EXCEPTION 'SLET_SPAERRING_FAILED: personen blev ikke slettet'; END IF;

  -- En ikke-offentlig person afvises stadig med sin egen årsag, også når der er en spærring.
  UPDATE public.person SET privat=true WHERE id=-860565;
  v_msg:=NULL;
  BEGIN PERFORM public.red_slet_person(-860565); EXCEPTION WHEN OTHERS THEN v_msg:=SQLERRM; END;
  IF v_msg IS NULL OR v_msg NOT LIKE 'SLET_KRAEVER_SLET_HELT: privat %' THEN
    RAISE EXCEPTION 'SLET_SPAERRING_FAILED: den private gav «%»', v_msg; END IF;
END $t$;
ROLLBACK;
\echo OK test-slet-spaerring
