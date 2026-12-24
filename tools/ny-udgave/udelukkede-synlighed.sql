-- Efter aktivering: kan en gæst eller et medlem se noget om dem i importen, der kan leve i dag?  Viser kun antal.
-- Brug: psql -X -v import_key=… -v antal=<antal udelukkede på positivlisten> -v medlem=<uuid for et almindeligt medlem> -f tools/ny-udgave/udelukkede-synlighed.sql
-- Fejler, hvis bare én række om dem kan ses, og også, hvis de afdøde ikke kan ses: så er importen ikke aktiveret, og nul beviser intet.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SELECT set_config('us.key',:'import_key',true),set_config('us.antal',:'antal',true),set_config('us.medlem',:'medlem',true) \g /dev/null
DO $us$
DECLARE v_id uuid:=(SELECT id FROM private.creation_import WHERE import_key=current_setting('us.key')); v_alle bigint[]; v_l bigint[]; v_d bigint[]; v_rolle text; v_syn bigint; v_doede bigint; v_n bigint; x record;
BEGIN
  IF v_id IS NULL THEN RAISE EXCEPTION 'UDELUKKEDE_IMPORT_UKENDT'; END IF;
  v_alle:=private.import_personer(v_id);
  SELECT coalesce(array_agg(id) FILTER (WHERE levende),'{}'),coalesce(array_agg(id) FILTER (WHERE NOT levende),'{}') INTO v_l,v_d FROM public.person WHERE id=ANY(v_alle);
  IF cardinality(v_l)<>current_setting('us.antal')::integer THEN RAISE EXCEPTION 'UDELUKKEDE_ANTAL_AFVIGER: % levende i importen',cardinality(v_l); END IF;
  FOREACH v_rolle IN ARRAY ARRAY['anon','authenticated'] LOOP
    PERFORM set_config('request.jwt.claim.sub',CASE v_rolle WHEN 'anon' THEN '' ELSE current_setting('us.medlem') END,true);
    PERFORM set_config('request.jwt.claims','',true);
    EXECUTE format('SET LOCAL ROLE %I',v_rolle);
    v_syn:=(SELECT count(*) FROM public.public_person_bio_source_versions(v_l))+(SELECT count(*) FROM public.public_person_facts(v_l))
         +(SELECT count(*) FROM public.public_person_source_coordinates() c WHERE c.person_id=ANY(v_l));
    FOR x IN SELECT * FROM (VALUES ('person','id=ANY($1)'),('person_external_id','person_id=ANY($1)'),('person_slaegt_membership','person_id=ANY($1)'),
        ('person_lineage_membership','person_id=ANY($1)'),('family_member','person_id=ANY($1)'),('fact','subjekt_type=''person'' AND subjekt_id=ANY($1)'),
        ('narrative','subjekt_type=''person'' AND subjekt_id=ANY($1)'),('assertion','objekt_type=''person'' AND objekt_id=ANY($1)'),
        ('relation','(subjekt_type=''person'' AND subjekt_id=ANY($1)) OR (objekt_type=''person'' AND objekt_id=ANY($1))')) y(tabel,hvor) LOOP
      -- En tabel, rollen slet ikke må læse, viser intet; får den senere adgang, tæller den med her.
      IF has_table_privilege('public.'||x.tabel,'SELECT') THEN
        EXECUTE format('SELECT count(*) FROM public.%I WHERE %s',x.tabel,x.hvor) INTO v_n USING v_l;
        v_syn:=v_syn+v_n;
      END IF;
    END LOOP;
    v_doede:=(SELECT count(*) FROM public.person WHERE id=ANY(v_d));
    RESET ROLE;
    IF v_syn>0 THEN RAISE EXCEPTION 'UDELUKKEDE_SYNLIGE: % ser % rækker',v_rolle,v_syn; END IF;
    IF v_doede=0 THEN RAISE EXCEPTION 'UDELUKKEDE_IKKE_AKTIVERET: % ser ingen afdøde',v_rolle; END IF;
    RAISE NOTICE 'UDELUKKEDE_SYNLIGHED_OK % levende=% synlige=0 afdoede_synlige=%',v_rolle,cardinality(v_l),v_doede;
  END LOOP;
END $us$;
ROLLBACK;
