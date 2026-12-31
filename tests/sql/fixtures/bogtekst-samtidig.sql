-- Sletning af bogens tekst (#883), hjælpere til tests/sql/test-bogtekst-samtidig.sh. KUN engangsbaser; indlæses i skabelonen efter
-- fixtures/bogtekst.sql. Alt ligger i skemaet bogtekst_test, så begge sessioner har det. Personer og ord er opdigtede.
\set ON_ERROR_STOP on
BEGIN;

-- Porten: testens session H holder lås 911011, og en sletning med bogtekst_test.pause sat stopper ved det navngivne sted og holder
-- alt, hvad den har taget indtil da.
--   L7    alle importens og posternes låse er taget; planen er endnu ikke regnet
--   DAEK  alle låse er taget, og den første række skal dækkes
-- Sletningens egen låsegrænse på 5 sekunder gælder ikke ventetiden ved porten.
CREATE FUNCTION bogtekst_test.pause() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET lock_timeout='0' AS $$
BEGIN
  IF current_setting('bogtekst_test.pause',true)=TG_ARGV[0] THEN PERFORM pg_advisory_xact_lock(911011); END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER bogtekst_test_l7 AFTER UPDATE ON private.identity_mutation_generation FOR EACH STATEMENT EXECUTE FUNCTION bogtekst_test.pause('L7');
CREATE TRIGGER bogtekst_test_daek AFTER INSERT ON private.bogtekst_tilladelse FOR EACH STATEMENT EXECUTE FUNCTION bogtekst_test.pause('DAEK');

-- Redaktørens valg og den sum, hun så. Uden personaer, poster og fund er valget hele personen.
CREATE TABLE bogtekst_test.valg(navn text PRIMARY KEY,hel_person boolean NOT NULL,person bigint,personaer uuid[] NOT NULL DEFAULT '{}',poster uuid[] NOT NULL DEFAULT '{}',fund jsonb NOT NULL DEFAULT '[]',vis jsonb);
-- Svaret »lad den stå« på alt det, en forhåndsvisning af en dækning kræver svar på (12u).
CREATE FUNCTION bogtekst_test.svar(p_vis jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$ SELECT coalesce(jsonb_agg(jsonb_build_object('staar',l->'noegle')),'[]') FROM jsonb_array_elements(p_vis->'skal_besvares') l $$;
CREATE FUNCTION bogtekst_test.redaktoer() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true),set_config('app.change_set_id','',true),set_config('app.change_seq','',true) $$;
CREATE FUNCTION bogtekst_test.se(p_navn text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v bogtekst_test.valg%ROWTYPE;
BEGIN
  PERFORM bogtekst_test.redaktoer();
  SELECT * INTO STRICT v FROM bogtekst_test.valg WHERE navn=p_navn;
  RETURN CASE WHEN v.hel_person THEN public.red_slet_person_helt_preview(v.person) ELSE public.red_slet_kildetekst_preview(v.person,v.personaer,v.poster,v.fund) END;
END $$;
CREATE FUNCTION bogtekst_test.slet(p_navn text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v bogtekst_test.valg%ROWTYPE;
BEGIN
  PERFORM bogtekst_test.redaktoer();
  SELECT * INTO STRICT v FROM bogtekst_test.valg WHERE navn=p_navn;
  RETURN CASE WHEN v.hel_person THEN public.red_slet_person_helt(v.person,v.vis->>'sha256') ELSE public.red_slet_kildetekst(v.person,v.personaer,v.poster,v.fund||bogtekst_test.svar(v.vis),v.vis->>'sha256') END;
END $$;
CREATE FUNCTION bogtekst_test.post(p_kilde text,p_noegle text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.source_record WHERE source_id=bogtekst_test.id(p_kilde) AND record_key=p_noegle $$;
-- Kildepersonen uden profil: A i den fortrudte import.
CREATE FUNCTION bogtekst_test.ubundet() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT id FROM private.source_persona WHERE source_id=bogtekst_test.id('liste2') AND persona_key='rygrad:bt-a/1' $$;

-- Importprogrammets kørsel (apply_reimport_helpers.R): godkendelsen udstedes for sig; kørslen tager den ydre lås, prøver godkendelsen,
-- begynder batchen, skriver elementerne og slutter. p_ydre=false er et kald uden om programmet, så skriverlåsen prøves for sig.
CREATE TABLE bogtekst_test.koersel(tag text PRIMARY KEY,kilde bigint NOT NULL,profil text NOT NULL,antal text NOT NULL,skriver text NOT NULL,elementer jsonb NOT NULL,import uuid,godkendelse uuid);
CREATE FUNCTION bogtekst_test.manifest(p_tag text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT encode(sha256(convert_to('samtidig:'||p_tag,'UTF8')),'hex') $$;
CREATE FUNCTION bogtekst_test.godkend(p_tag text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE k bogtekst_test.koersel%ROWTYPE; v_sha text; v uuid; v_db text; v_n jsonb; v_m text:=bogtekst_test.manifest(p_tag);
BEGIN
  PERFORM bogtekst_test.redaktoer();
  SELECT * INTO STRICT k FROM bogtekst_test.koersel WHERE tag=p_tag;
  SELECT profile_sha256 INTO STRICT v_sha FROM private.reimport_writer_profile WHERE source_id=k.kilde AND profile_id=k.profil;
  v_db:=jsonb_build_object('database_name',current_database(),'system_identifier',(SELECT system_identifier::text FROM pg_control_system()))::text;
  v_n:='{"person_creates":0,"source_evidence":0}'::jsonb||jsonb_build_object(k.antal,(SELECT count(*) FROM jsonb_object_keys(k.elementer)));
  SET LOCAL ROLE service_role;
  IF k.import IS NULL THEN
    v:=public.red_authorize_reimport(v_m,repeat('7',64),v_db,k.kilde,k.profil,v_sha,v_n,k.elementer,gen_random_uuid(),clock_timestamp()+interval '10 minutes');
  ELSE
    v:=public.red_authorize_import_reimport(v_m,repeat('7',64),v_db,k.kilde,k.profil,v_sha,v_n,k.elementer,gen_random_uuid(),clock_timestamp()+interval '10 minutes',k.import,NULL,NULL);
  END IF;
  RESET ROLE;
  UPDATE bogtekst_test.koersel SET godkendelse=v WHERE tag=p_tag;
  RETURN v;
END $$;
CREATE FUNCTION bogtekst_test.koer(p_tag text,p_ydre boolean DEFAULT true) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE k bogtekst_test.koersel%ROWTYPE; v_m text:=bogtekst_test.manifest(p_tag); v_p text:=repeat('7',64); v_b uuid; e record;
BEGIN
  PERFORM bogtekst_test.redaktoer();
  SELECT * INTO STRICT k FROM bogtekst_test.koersel WHERE tag=p_tag;
  IF p_ydre THEN PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:'||k.kilde||':'||k.profil,0)); END IF;
  PERFORM public.red_preflight_reimport_authorization(k.godkendelse,v_m,v_p);
  v_b:=CASE WHEN k.import IS NULL THEN public.red_begin_reimport(k.godkendelse,v_m,v_p)
            WHEN k.antal IN ('import_activate','import_hide','import_reverse') THEN public.red_begin_import_overgang(k.import,k.godkendelse,v_m,v_p)
            ELSE public.red_begin_import_batch(k.import,k.godkendelse,v_m,v_p) END;
  FOR e IN SELECT key,value FROM jsonb_each(k.elementer) ORDER BY key LOOP
    IF k.import IS NOT NULL THEN PERFORM set_config('app.creation_import_element',e.key,true); END IF;
    EXECUTE format('SELECT public.%I($1,$2,$3)',k.skriver) USING v_b,e.key,e.value;
  END LOOP;
  IF k.import IS NULL THEN PERFORM public.red_finalize_reimport(v_b); ELSE PERFORM public.red_finalize_import_batch(v_b); END IF;
  PERFORM set_config('app.creation_import_batch','',true),set_config('app.creation_import_element','',true);
  RETURN v_b;
END $$;
-- En overgang af en import (aktivér, skjul, fortryd) med sin godkendelse.
CREATE FUNCTION bogtekst_test.ny_overgang(p_tag text,p_import uuid,p_op text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i private.creation_import%ROWTYPE;
BEGIN
  SELECT * INTO STRICT i FROM private.creation_import WHERE id=p_import;
  INSERT INTO bogtekst_test.koersel(tag,kilde,profil,antal,skriver,elementer,import) VALUES (p_tag,i.source_id,i.profiles->0->>'profile_id','import_'||p_op,'red_apply_reimport_import_'||p_op,
    jsonb_build_object('import-'||p_op||':'||i.import_key,jsonb_build_object('status_foer',i.status,'overgang_nr',(SELECT count(*) FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
      JOIN private.reimport_authorization a ON a.id=b.authorization_id WHERE c.import_id=p_import AND a.expected_counts ?| ARRAY['import_activate','import_hide','import_reverse']))),p_import);
  PERFORM bogtekst_test.godkend(p_tag);
END $$;

-- Målingen. Hver række i hver tabel i public og private, læst fra kataloget, så den hverken kender register eller plan. billede, kilder
-- og med_ord er de samme som i tests/sql/test-bogtekst.sql, hvor de kun findes i gruppernes egen session.
CREATE FUNCTION bogtekst_test.kilder(p_tabel text,p_r jsonb) RETURNS SETOF bigint LANGUAGE plpgsql AS $$
DECLARE f record; v_r jsonb;
BEGIN
  IF p_r->>'source_id' IS NOT NULL THEN RETURN NEXT (p_r->>'source_id')::bigint; RETURN; END IF;
  FOR f IN SELECT c.confrelid::regclass::text AS til,string_agg(format('%I::text=%L',m.attname,p_r->>l.attname::text),' AND ') AS hvor
             FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey,c.confkey) k(fra,til)
             JOIN pg_attribute l ON l.attrelid=c.conrelid AND l.attnum=k.fra JOIN pg_attribute m ON m.attrelid=c.confrelid AND m.attnum=k.til
             JOIN pg_class t ON t.oid=c.confrelid
            WHERE c.contype='f' AND c.conrelid=p_tabel::regclass AND c.confrelid<>c.conrelid AND t.relnamespace='private'::regnamespace
            GROUP BY c.oid,c.confrelid LOOP
    CONTINUE WHEN f.hvor IS NULL;
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',f.til,f.hvor) INTO v_r;
    IF v_r IS NOT NULL THEN RETURN QUERY SELECT * FROM bogtekst_test.kilder(f.til,v_r); END IF;
  END LOOP;
END $$;
CREATE FUNCTION bogtekst_test.med_ord(p_ord text) RETURNS TABLE(tabel text,pk jsonb,r jsonb) LANGUAGE plpgsql AS $$
DECLARE t record;
BEGIN
  FOR t IN SELECT n.nspname||'.'||c.relname AS navn,(SELECT string_agg(format('%L,t.%I',a.attname,a.attname),',') FROM pg_constraint k JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=ANY(k.conkey) WHERE k.conrelid=c.oid AND k.contype='p') AS noegle
             FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind='r' ORDER BY 1 LOOP
    RETURN QUERY EXECUTE format($q$SELECT b.* FROM (SELECT %L::text AS tabel,%s AS pk,to_jsonb(t) AS r FROM %s t WHERE t::text ~* $1) b
        WHERE NOT CASE WHEN b.tabel LIKE 'private.%%' THEN EXISTS (SELECT 1 FROM bogtekst_test.kilder(b.tabel,b.r) k WHERE k=bogtekst_test.id('stamtavle'))
                       ELSE bogtekst_test.id('stamtavle')::text=coalesce(b.r->>'source_id',b.r->'efter'->>'source_id',b.r->'foer'->>'source_id','') END$q$,
      t.navn,CASE WHEN t.noegle IS NULL THEN 'to_jsonb(t)' ELSE 'jsonb_build_object('||t.noegle||')' END,t.navn) USING p_ord;
  END LOOP;
END $$;
-- De rækker, hvor A's ord står, når den vindende sletning er kørt alene. Efter kapløbet må ordet ikke stå i andre.
-- Loggenes rækker får nye id'er i hver kørsel og måles på det, de handler om.
CREATE TABLE bogtekst_test.alene(tabel text,noegle jsonb);
CREATE FUNCTION bogtekst_test.noegle(p_tabel text,p_pk jsonb,p_r jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p_tabel WHEN 'private.narrative_publication_event' THEN jsonb_build_array(p_r->'source_record_id') WHEN 'public.change_event' THEN jsonb_build_array(p_r->'tabel',coalesce(p_r->'efter'->'id',p_r->'foer'->'id')) ELSE p_pk END $$;

-- Gør slettearbejdet færdigt som redaktøren: vælg alt på A's kontrolliste, til den er tom, og slet derefter A. Giver de tabeller, hvor
-- A's ord stadig står, ud over redaktørens egne ord. Samme prøve som ingen_steder i gruppen slet i tests/sql/test-bogtekst.sql.
CREATE FUNCTION bogtekst_test.faerdig() RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_vis jsonb; v_fund jsonb; v_pers uuid[]; v jsonb; v_runde int:=0;
BEGIN
  LOOP
    PERFORM bogtekst_test.redaktoer();
    v_vis:=public.red_slet_person_helt_preview(bogtekst_test.id('A'));
    SELECT coalesce(array_agg(DISTINCT (k->>'persona_id')::uuid),'{}') INTO v_pers FROM jsonb_array_elements(v_vis#>'{bogtekst,kontrol}') k WHERE k->>'grund' IN ('ubundet_person','tidligere_koblet');
    SELECT coalesce(jsonb_agg(f),'[]') INTO v_fund FROM (SELECT jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||coalesce(p,'{}') AS f FROM jsonb_array_elements(v_vis#>'{bogtekst,kontrol}') k LEFT JOIN LATERAL jsonb_array_elements(k->'steder') p ON k->>'grund' NOT LIKE 'overskrift%'
      WHERE (k->>'kan_daekkes')::boolean AND k->>'grund' NOT IN ('ubundet_person','tidligere_koblet') AND k->'steder' IS DISTINCT FROM '[]' LIMIT 50) x;
    EXIT WHEN v_fund='[]' AND v_pers='{}';
    v_runde:=v_runde+1;
    IF v_runde>6 THEN RETURN 'listen bliver ved'; END IF;
    v:=public.red_slet_kildetekst_preview(bogtekst_test.id('A'),v_pers,'{}',v_fund);
    v:=public.red_slet_kildetekst(bogtekst_test.id('A'),v_pers,'{}',v_fund||bogtekst_test.svar(v),v->>'sha256');
  END LOOP;
  PERFORM public.red_slet_person_helt(bogtekst_test.id('A'),v_vis->>'sha256');
  RETURN (SELECT string_agg(DISTINCT t.tabel,' ') FROM bogtekst_test.med_ord('Zaxaria') t WHERE NOT CASE t.tabel WHEN 'public.change_event' THEN 'public.'||(t.r->>'tabel') ELSE t.tabel END IN ('public.note','public.story','public.suggestion','public.change_set'));
END $$;

-- Opsætning af de enkelte sager.
-- En udgivet biografi tilbage til kladde med samme tekst, så den kan udgives igen. Giver summen, udgivelsen skal kende.
CREATE FUNCTION bogtekst_test.biografi_sum(p_person text,p_kilde text,p_noegle text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM bogtekst_test.redaktoer();
  RETURN private.narrative_record_state(bogtekst_test.id(p_person),bogtekst_test.id(p_kilde),p_noegle,false)->>'state_sha256';
END $$;
CREATE FUNCTION bogtekst_test.til_kladde(p_person text,p_kilde text,p_noegle text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_id bigint:=bogtekst_test.id(p_person); v_k bigint:=bogtekst_test.id(p_kilde); v_tekst text;
BEGIN
  SELECT n.tekst INTO STRICT v_tekst FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id WHERE b.source_record_id=bogtekst_test.post(p_kilde,p_noegle);
  PERFORM bogtekst_test.redaktoer();
  PERFORM public.red_tilbagetraek_person_narrative_record(v_id,v_k,p_noegle,bogtekst_test.biografi_sum(p_person,p_kilde,p_noegle));
  PERFORM bogtekst_test.redaktoer();
  PERFORM public.red_upsert_person_narrative_record(v_id,v_k,p_noegle,v_tekst,false,bogtekst_test.biografi_sum(p_person,p_kilde,p_noegle));
  RETURN bogtekst_test.biografi_sum(p_person,p_kilde,p_noegle);
END $$;
-- A er ikke koblet i liste 2: hverken hun eller hendes poster fører til listen, kun det sted, redaktøren vælger.
CREATE FUNCTION bogtekst_test.kun_liste1() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid[]:=ARRAY(SELECT i.source_persona_id FROM private.source_persona_identity i JOIN private.source_persona s ON s.id=i.source_persona_id WHERE i.canonical_person_id=bogtekst_test.id('A') AND s.source_id=bogtekst_test.id('liste2'));
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  DELETE FROM private.source_persona_identity_event WHERE source_persona_id=ANY(v);
  DELETE FROM private.source_persona_identity WHERE source_persona_id=ANY(v);
  DELETE FROM private.interpretation_promotion WHERE interpretation_id IN (SELECT id FROM private.interpretation WHERE source_persona_id=ANY(v));
  PERFORM set_config('session_replication_role','origin',true);
END $$;
-- A er kun koblet i liste 1, men hendes tidligere kobling i liste 2 står i en fortrydelses kopi: den liste er kun et spor.
CREATE FUNCTION bogtekst_test.spor_i_liste2() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v uuid:=gen_random_uuid(); v_p uuid;
BEGIN
  SELECT i.source_persona_id INTO STRICT v_p FROM private.source_persona_identity i JOIN private.source_persona s ON s.id=i.source_persona_id WHERE i.canonical_person_id=bogtekst_test.id('A') AND s.source_id=bogtekst_test.id('liste2') ORDER BY 1 LIMIT 1;
  PERFORM bogtekst_test.kun_liste1(),set_config('session_replication_role','replica',true);
  INSERT INTO private.creation_import_fortrydelse(id,import_id,batch_id,change_set_id,preview_sha256,foer_sha256,efter_sha256,antal) VALUES (v,bogtekst_test.uid('import_fortrudt'),gen_random_uuid(),-1,repeat('a',64),repeat('a',64),repeat('a',64),'{}')
    ON CONFLICT DO NOTHING;
  INSERT INTO private.creation_import_fortrydelse_raekke(fortrydelse_id,tabel,pk,person_ids,raekke)
    SELECT f.id,'private.source_persona_identity',jsonb_build_object('source_persona_id',v_p),ARRAY[bogtekst_test.id('A')],jsonb_build_object('source_persona_id',v_p,'canonical_person_id',bogtekst_test.id('A')) FROM private.creation_import_fortrydelse f ORDER BY (f.id=v) DESC LIMIT 1;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
-- En ny import på liste 2 med tekst, der allerede står der fra en fortrudt import (posterne bt-s-a om A og bt-s-f om F). Den anden import
-- er oprettet og godkendt, men ikke begyndt, så den hverken spærrer for en sletning eller er med i den.
CREATE FUNCTION bogtekst_test.ny_import() RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_cfg jsonb:='{"run_key_prefix":"bt-samtidig:","schema_version":"fixture-v1","extractor_version":"fixture-v1","rendition_key":"bt-s","rendition_kind":"ocr_text","rendition_metadata":{},
    "observation_extraction_method":"clause_segment_v1","citation_label_template":"Side {page_from}","helpost_observation_kind":"person_post"}';
  v_sha text:=private.reimport_canonical_json_sha256(v_cfg); v_k bigint:=bogtekst_test.id('liste2'); v_el jsonb; v_profil jsonb; v_imp uuid; v_p text;
BEGIN
  PERFORM bogtekst_test.redaktoer();
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) VALUES (v_k,'bt-samtidig','v1',v_sha,v_cfg);
  v_profil:=jsonb_build_array(jsonb_build_object('profile_id','bt-samtidig','profile_sha256',v_sha));
  SELECT jsonb_object_agg('source-evidence:'||x.noegle,jsonb_build_object('source_record_key',x.noegle,'category','person_post','rendition_content_sha256',repeat('5',64),
      'source_span',jsonb_build_object('char_from',x.fra,'char_to',x.fra+char_length(x.tekst)),'page_evidence','{"page_from":20,"page_to":20}'::jsonb,'verbatim_text',x.tekst)) INTO v_el
    FROM (VALUES ('bt-s-f',1000,'Zfabian Malurthøj, f. 1700. Børn: Zaxaria Zvita og Zbodil Zvita.'),('bt-s-a',2000,'Zaxaria Zvita Malurthøj, f. 1730. Gift m. Zmogens Timmerdug.')) x(noegle,fra,tekst);
  v_imp:=public.red_create_import('bt-samtidig-1',v_k,v_profil);
  INSERT INTO bogtekst_test.koersel(tag,kilde,profil,antal,skriver,elementer,import) VALUES ('import1',v_k,'bt-samtidig','source_evidence','red_apply_reimport_source_evidence',v_el,v_imp);
  PERFORM bogtekst_test.godkend('import1'),bogtekst_test.koer('import1');
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  -- Fortrydelsens godkendelse er bundet til dens egen forhåndsvisning og går derfor ikke gennem koer().
  v_p:=public.red_fortryd_import_preview(v_imp)->>'preview_sha256';
  DECLARE v_e jsonb:='{"import-reverse:bt-samtidig-1":{"status_foer":"skrevet","overgang_nr":0}}'; v_a uuid; v_b uuid; v_m text:=bogtekst_test.manifest('fortryd1');
  BEGIN
    v_a:=public.red_authorize_import_reimport(v_m,v_p,jsonb_build_object('database_name',current_database(),'system_identifier',(SELECT system_identifier::text FROM pg_control_system()))::text,v_k,'bt-samtidig',v_sha,
      '{"person_creates":0,"source_evidence":0,"import_reverse":1}',v_e,gen_random_uuid(),clock_timestamp()+interval '5 minutes',v_imp,NULL,NULL);
    v_b:=public.red_begin_import_overgang(v_imp,v_a,v_m,v_p);
    PERFORM public.red_apply_reimport_import_reverse(v_b,'import-reverse:bt-samtidig-1',v_e->'import-reverse:bt-samtidig-1'),public.red_finalize_import_batch(v_b);
  END;
  PERFORM set_config('app.creation_import_batch','',true),set_config('app.creation_import_element','',true);
  v_imp:=public.red_create_import('bt-samtidig-2',v_k,v_profil);
  INSERT INTO bogtekst_test.koersel(tag,kilde,profil,antal,skriver,elementer,import) VALUES ('import2',v_k,'bt-samtidig','source_evidence','red_apply_reimport_source_evidence',v_el,v_imp);
  PERFORM bogtekst_test.godkend('import2');
END $$;

-- Rettelsen af F's post (stavefejl før stedet om A) med t5's hjælpere, der kun findes i denne session.
\ir relation-5b.sql
\ir relation-2a.sql
\ir source-text-revision.sql
DO $rettelse$
DECLARE v_dele text[]:=ARRAY['Zfabian Malurthøj f 1700.','Gift m. Zkirsten Alfa f. 1702.',E'Børn: Zaxaria Zvita\nog Zbodil Zvita.']; v_fx jsonb;
BEGIN
  v_fx:=jsonb_build_object('source',bogtekst_test.id('liste1'),'record_key','L1#1','helpost',bogtekst_test.tekst('helpost1_F'));
  INSERT INTO bogtekst_test.koersel(tag,kilde,profil,antal,skriver,elementer) VALUES ('rettelse',bogtekst_test.id('liste1'),'t5-source-text-revision','source_text_revision','red_apply_reimport_source_text_revision',
    jsonb_build_object('source-text-revision:L1#1',pg_temp.t5_payload(v_fx,array_to_string(v_dele,' '),v_dele)));
END $rettelse$;

GRANT SELECT ON bogtekst_test.valg,bogtekst_test.koersel TO authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA bogtekst_test TO authenticated;
INSERT INTO bogtekst_test.trin(navn) VALUES ('samtidig');
COMMIT;
