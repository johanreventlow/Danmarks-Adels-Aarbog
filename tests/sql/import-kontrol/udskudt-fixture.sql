-- Opdigtet 7b L1b-fixture til gruppen udskudt (Task 4). Indlæses efter rygrad-fixture.sql og hjaelpere.sql.
-- Hvert scenarie er en ny import med en åben L0-batch, en ny (staged) importperson P, en eksisterende offentlig
-- prodperson A, et vielsesforhold P-A (påstand afgjort, begge identiteter accepteret) og en vielsesfamilie, der kun har
-- P som partner (S8 opretter familien og den nye persons medlemsrække med det samme; A's række udskydes).
\ir ../fixtures/relation-5b.sql
\ir ../fixtures/relation-2a.sql

CREATE FUNCTION pg_temp.udskudt_scenarie(p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_base bigint:=-991000-p_nr*10;
  v_a bigint:=v_base-1; v_p bigint:=v_base-2; v_p2 bigint:=v_base-3; v_f bigint:=v_base-4;
  v_h bigint:=v_base-5; v_b bigint:=v_base-6; v_src bigint:=-992000-p_nr;
  v_actor uuid:='11000000-0000-0000-0000-00000000c4a1';
  v_m text:=pg_temp.rygrad_sha('udskudt-m-'||p_nr); v_pv text:=pg_temp.rygrad_sha('udskudt-p-'||p_nr);
  v_import uuid; v_auth uuid; v_batch uuid; s jsonb; m jsonb; v_fam bigint; v_int uuid;
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
  PERFORM pg_temp.f5b_actor(v_actor);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  -- Rækker, der var der før importen (ingen fangst): A er offentlig, F er en fremmed staged person, H er levende
  -- (skjuler en samme_som-gruppe), B er en offentlig alias.
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_a,false,false,false),(v_f,false,false,true),
    (v_h,true,false,false),(v_b,false,false,false);
  v_import:=pg_temp.rygrad_import('udskudt-'||p_nr);
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_pv,'{"person_creates":0,"source_evidence":0}','{}');
  v_batch:=public.red_begin_import_batch(v_import,v_auth,v_m,v_pv);
  -- Importens egne personer: INSERT fanges af triggeren (positivt ejerskab, kraev_egen_person).
  INSERT INTO public.person(id,levende,privat,staged) VALUES (v_p,false,false,true),(v_p2,false,false,true);
  -- S8 opretter familien og den nye persons medlemsrække under fangst: familien er importens egen (INSERT på skrivelisten).
  v_fam:=pg_temp.f5b_family(v_p,NULL,1);
  -- Resten af fixturen skrives uden fangst.
  PERFORM set_config('app.creation_import_batch','',true);
  s:=pg_temp.f5b_source(v_src);
  m:=pg_temp.f2a_marriage(v_src,s,'UDS-'||p_nr,v_p,v_a,v_actor,1,1,false);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_decide_interpretation((m->'claim'->>'id')::uuid,1,'accepted',
    jsonb_build_object('note','udskudt-fixture','family_id',v_fam));
  RESET ROLE;
  SELECT id INTO v_int FROM private.interpretation_current WHERE interpretation_key=(m->'claim'->>'key')::uuid;
  PERFORM set_config('app.creation_import_batch',v_batch::text,true);
  PERFORM set_config('app.creation_import_element','udskudt:fixture-'||p_nr,true);
  RETURN jsonb_build_object('import',v_import,'batch',v_batch,'a',v_a,'p',v_p,'p2',v_p2,'f',v_f,'h',v_h,'b',v_b,
    'fam',v_fam,'int',v_int,'source',v_src);
END $$;

-- Kører en sætning og giver SQLERRM, eller 'INGEN_FEJL'. Subtransaktionen ruller sætningens skrivninger tilbage.
CREATE FUNCTION pg_temp.udskudt_fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'INGEN_FEJL';
EXCEPTION WHEN OTHERS THEN
  RETURN SQLERRM;
END $$;

-- En samme_som-kobling uden fangst og uden at identitetstriggeren tager lås. Den simulerer en samtidig redaktørs
-- gruppeændring: dens commit er sket, så lockene er sluppet, før det testede kald begynder.
CREATE FUNCTION pg_temp.udskudt_samme_som(p_alias bigint,p_kanonisk bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_guc text:=current_setting('app.creation_import_batch',true);
BEGIN
  PERFORM set_config('app.creation_import_batch','',true);
  ALTER TABLE public.relation DISABLE TRIGGER trg_enforce_samme_som;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
    VALUES ('person',p_alias,'person',p_kanonisk,'samme_som');
  ALTER TABLE public.relation ENABLE TRIGGER trg_enforce_samme_som;
  PERFORM set_config('app.creation_import_batch',v_guc,true);
END $$;

-- Skrivesporing, der ikke rulles tilbage med en fanget fejl: en sekvens er ikke transaktionel. Triggerne tæller hver
-- INSERT i family_member, interpretation_promotion og køen, så en test kan se, om en fejlet funktion nåede at skrive,
-- selv om subtransaktionen bagefter ruller rækkerne tilbage.
CREATE TEMP SEQUENCE udskudt_probe_seq;
CREATE FUNCTION pg_temp.udskudt_probe_fn() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN PERFORM nextval('pg_temp.udskudt_probe_seq'); RETURN NEW; END $$;
CREATE TRIGGER a_udskudt_probe BEFORE INSERT ON public.family_member
  FOR EACH ROW EXECUTE FUNCTION pg_temp.udskudt_probe_fn();
CREATE TRIGGER a_udskudt_probe BEFORE INSERT ON private.interpretation_promotion
  FOR EACH ROW EXECUTE FUNCTION pg_temp.udskudt_probe_fn();
CREATE TRIGGER a_udskudt_probe BEFORE INSERT ON private.creation_import_udskudt
  FOR EACH ROW EXECUTE FUNCTION pg_temp.udskudt_probe_fn();
CREATE FUNCTION pg_temp.udskudt_probe() RETURNS bigint LANGUAGE sql AS $$
  SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM pg_temp.udskudt_probe_seq $$;

-- Som udskudt_fejl, men giver også antallet af INSERT-forsøg i de sporede tabeller, som sætningen nåede (0 = intet
-- forsøgt skrevet, uanset rollbacken).
CREATE FUNCTION pg_temp.udskudt_fejl_probe(p_sql text,OUT fejl text,OUT skrivninger bigint) LANGUAGE plpgsql AS $$
DECLARE v_foer bigint:=pg_temp.udskudt_probe();
BEGIN
  fejl:=pg_temp.udskudt_fejl(p_sql);
  skrivninger:=pg_temp.udskudt_probe()-v_foer;
END $$;

-- En nyere, endnu ikke afgjort version af fortolkningens nøgle (som test-evidence-promotion): den gamle version er ikke
-- længere den gældende. Skrives uden fangst af kalderen.
CREATE FUNCTION pg_temp.udskudt_ny_version(p_int uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_id uuid:=gen_random_uuid();
BEGIN
  INSERT INTO private.interpretation(id,interpretation_key,version,supersedes_id,source_id,source_persona_id,
    interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
  SELECT v_id,ic.interpretation_key,ic.version+1,ic.id,ic.source_id,ic.source_persona_id,ic.interpretation_kind,
         ic.predicate,ic.value,ic.schema_version,ic.derivation_kind,ic.confidence,'proposed',ic.method,ic.extraction_run_id
    FROM private.interpretation_current ic WHERE ic.id=p_int;
  RETURN v_id;
END $$;
