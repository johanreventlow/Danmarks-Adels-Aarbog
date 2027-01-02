-- Sletning af bogens tekst (#883), fixtur til tests/sql/test-bogtekst.sh. KUN engangsbaser. Committer trin for trin.
-- Alle personer, udgaver og ord er opdigtede. Fødselsårene ligger i 1700-tallet, fordi importens skriver kun opretter
-- personer, der er døde efter profilens grænse; dækningen ser på kildens mærke og personens nøgler, ikke på årstal.
--
-- Familien. Hvert særligt ord findes kun om én person, så et ord, der står tilbage, viser præcis, hvis tekst der er tale om:
--   F  Zfabian    far                         egen post
--   K  Zkirsten   F's hustru                  kun nævnt i F's post
--   A  Zaxaria    F's og K's barn             egen post; desuden nævnt i F's post og i en overskrift. A er den, der slettes.
--   B  Zbodil     F's og K's barn             egen post; samme andet fornavn som A
--   M  Zmogens    A's ægtefælle               kun nævnt i A's post
--   C  Zcelia     A's og M's barn             kun nævnt i A's post
--   AB Zvita      det andet fornavn, som både A og B har: må ikke forsvinde fra B, når A slettes
-- Teksterne har linjeskift og et »é« skrevet som to tegn (e + U+0301), så en forkert regnet position ses med det samme.
--
-- Kilderne (bogtekst_test.id('liste1') osv.):
--   liste2     mærket; hele vejen gennem 7b's import: én import, der er fortrudt, og én, der er udgivet
--   liste1     mærket; reimportens skrivere: hele listen i én godkendelse, klausuler, fortolkninger, relation, identitet,
--              udgivelse, tekstrettelse, genåbnet relation, rettet ægteskabsnummer og kontrolkørsel
--   stamtavle  IKKE mærket; samme personer og samme ord. Intet her må nogensinde ændres.
--
-- Hvad der er sat op direkte, og hvorfor, står ved hvert sted. Hovedreglen: det, der har en skriver, går gennem skriveren.
-- Efter liste 1 er A partner i to familier (fam_A og den tomme fam_gammel), som genåbningen forudsætter.
-- Opslag for testene: bogtekst_test.id(navn), .uid(navn), .ordet(person), .find_ord(ord[]), .slet_person(person).
\set ON_ERROR_STOP on

-- ---------------------------------------------------------------------------------------------------------------------
-- Trin 0: testskemaet.
BEGIN;
CREATE SCHEMA bogtekst_test;
CREATE TABLE bogtekst_test.trin(nr int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, navn text NOT NULL);
CREATE TABLE bogtekst_test.ids(navn text PRIMARY KEY, vaerdi text NOT NULL);
CREATE TABLE bogtekst_test.ord(person text PRIMARY KEY, ord text NOT NULL UNIQUE);
INSERT INTO bogtekst_test.ord VALUES ('F','Zfabian'),('K','Zkirsten'),('A','Zaxaria'),('B','Zbodil'),('M','Zmogens'),('C','Zcelia'),('AB','Zvita');

CREATE FUNCTION bogtekst_test.tekst(p_navn text) RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE v text;
BEGIN
  SELECT vaerdi INTO v FROM bogtekst_test.ids WHERE navn=p_navn;
  IF v IS NULL THEN RAISE EXCEPTION 'BOGTEKST_FIXTUR: ukendt navn %',p_navn; END IF;
  RETURN v;
END $$;
CREATE FUNCTION bogtekst_test.id(p_navn text) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT bogtekst_test.tekst(p_navn)::bigint $$;
CREATE FUNCTION bogtekst_test.uid(p_navn text) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT bogtekst_test.tekst(p_navn)::uuid $$;
CREATE FUNCTION bogtekst_test.gem(p_navn text,p_vaerdi text) RETURNS void LANGUAGE sql AS $$ INSERT INTO bogtekst_test.ids VALUES (p_navn,p_vaerdi) $$;
CREATE FUNCTION bogtekst_test.ordet(p_person text) RETURNS text LANGUAGE sql STABLE AS $$ SELECT ord FROM bogtekst_test.ord WHERE person=p_person $$;

-- Den uafhængige måler: hvor i public og private står et af ordene? Læser kataloget selv og ser i ALLE kolonner som tekst, så den
-- hverken kender registret eller dets kolonneudvalg. Store og små bogstaver er ens, for normaliserede nøgler er skrevet småt.
CREATE FUNCTION bogtekst_test.find_ord(p_ord text[]) RETURNS TABLE(tabel text,kolonne text,antal bigint) LANGUAGE plpgsql AS $$
DECLARE r record; v_n bigint;
BEGIN
  FOR r IN SELECT n.nspname||'.'||c.relname AS t,a.attname::text AS k FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
             JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p','m') AND a.attnum>0 AND NOT a.attisdropped ORDER BY 1,2 LOOP
    EXECUTE format('SELECT count(*) FROM %s WHERE %I::text ~* ANY ($1)',r.t,r.k) INTO v_n USING p_ord;
    IF v_n>0 THEN tabel:=r.t; kolonne:=r.k; antal:=v_n; RETURN NEXT; END IF;
  END LOOP;
END $$;

-- Hel personsletning gennem de rigtige RPC'er som redaktøren. Kald uden for en åben transaktion (én sætning pr. person).
CREATE FUNCTION bogtekst_test.slet_person(p_person text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_id bigint:=bogtekst_test.id(p_person); v_sha text; v_res text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true);
  PERFORM set_config('app.change_set_id','',true),set_config('app.change_seq','',true);
  v_sha:=public.red_slet_person_helt_preview(v_id)->>'sha256';
  v_res:=public.red_slet_person_helt(v_id,v_sha)::text;
  RETURN jsonb_build_object('person',v_id,'resultat',v_res IS NOT NULL);
END $$;
-- Klausulerne som skriveren vil have dem: ingen tekst, kun positioner og hashes (start = helpostens plads i gengivelsen).
CREATE FUNCTION bogtekst_test.klausuler(p_tekst text,p_dele text[],p_start int) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_pos int:=0; v_fra int; v jsonb:='[]'; i int;
BEGIN
  FOR i IN 1..cardinality(p_dele) LOOP
    v_fra:=strpos(substr(p_tekst,v_pos+1),p_dele[i])+v_pos-1;
    IF v_fra<v_pos THEN RAISE EXCEPTION 'BOGTEKST_FIXTUR: klausul % står ikke i teksten',i; END IF;
    v_pos:=v_fra+char_length(p_dele[i]);
    v:=v||jsonb_build_array(jsonb_build_object('ordinal',i,'char_from',v_fra,'char_to',v_pos,'rendition_char_from',p_start+v_fra,
      'rendition_char_to',p_start+v_pos,'classification','record_text','flags','[]'::jsonb,'verbatim_sha256',encode(sha256(convert_to(p_dele[i],'UTF8')),'hex')));
  END LOOP;
  RETURN v;
END $$;

-- Én batch gennem de rigtige skrivere: godkendelse (service_role), begin, ét kald pr. element, finalize (redaktøren). Samme p_tag
-- er samme manifest. Med p_import går den gennem importprogrammets indgange (egen godkendelse, importbatch og importens finalize).
-- p_direkte er en sætning uden om skriverne, kørt i den åbne batch.
-- S3-manifestet, som build_import_proposal_manifest.py skriver det: importens godkendelse af fortolkningsforslag kræver hele teksten.
CREATE FUNCTION bogtekst_test.s3_manifest(p_tag text,p_elementer jsonb,p_kilde bigint,p_profil text,p_import uuid) RETURNS text LANGUAGE sql AS $$
  SELECT jsonb_pretty(jsonb_build_object('source',jsonb_build_object('id',p_kilde,'profile_id',p.profile_id,'profile_sha256',p.profile_sha256),
      'import',jsonb_build_object('id',p_import,'package_sha256',repeat('e',64)),
      'operations',(SELECT coalesce(jsonb_agg(jsonb_build_object('element_id',e.key,'dependency_class','interpretation_proposal','element_key',encode(sha256(convert_to(e.key,'UTF8')),'hex'))||e.value ORDER BY e.key),'[]') FROM jsonb_each(p_elementer) e),
      'expected_counts',jsonb_build_object('person_creates',0,'source_evidence',0,'canonical_delta',0,'interpretation_proposals',(SELECT count(*) FROM jsonb_object_keys(p_elementer))),
      'provenance',jsonb_build_object('generator','fixture'),'manifest_content_sha256',encode(sha256(convert_to('bogtekst:'||p_tag,'UTF8')),'hex')))
    FROM private.reimport_writer_profile p WHERE p.source_id=p_kilde AND p.profile_id=p_profil $$;
CREATE FUNCTION bogtekst_test.batch(p_tag text,p_antal text,p_skriver text,p_elementer jsonb,p_kilde bigint DEFAULT -883001,
  p_profil text DEFAULT 't5-source-text-revision',p_import uuid DEFAULT NULL,p_direkte text DEFAULT NULL) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_m text:=encode(sha256(convert_to('bogtekst:'||p_tag,'UTF8')),'hex'); v_p text:=repeat('7',64); v_auth uuid; v_batch uuid; e record;
  v_prof private.reimport_writer_profile%ROWTYPE; v_db text; v_n jsonb; v_tekst text;
BEGIN
  SELECT * INTO STRICT v_prof FROM private.reimport_writer_profile WHERE source_id=p_kilde AND profile_id=p_profil;
  PERFORM set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true);
  v_db:=jsonb_build_object('database_name',current_database(),'system_identifier',(SELECT system_identifier::text FROM pg_control_system()))::text;
  v_n:='{"person_creates":0,"source_evidence":0}'::jsonb||jsonb_build_object(p_antal,(SELECT count(*) FROM jsonb_object_keys(p_elementer)));
  IF p_import IS NOT NULL AND p_antal='interpretation_proposals' THEN v_tekst:=bogtekst_test.s3_manifest(p_tag,p_elementer,p_kilde,p_profil,p_import); END IF;
  SET LOCAL ROLE service_role;
  IF p_import IS NULL THEN
    v_auth:=public.red_authorize_reimport(v_m,v_p,v_db,p_kilde,v_prof.profile_id,v_prof.profile_sha256,v_n,p_elementer,
      gen_random_uuid(),clock_timestamp()+interval '5 minutes');
  ELSE
    v_auth:=public.red_authorize_import_reimport(v_m,v_p,v_db,p_kilde,v_prof.profile_id,v_prof.profile_sha256,v_n,p_elementer,
      gen_random_uuid(),clock_timestamp()+interval '5 minutes',p_import,NULL,v_tekst);
  END IF;
  SET LOCAL ROLE authenticated;
  v_batch:=CASE WHEN p_import IS NULL THEN public.red_begin_reimport(v_auth,v_m,v_p)
    WHEN p_antal='import_activate' THEN public.red_begin_import_overgang(p_import,v_auth,v_m,v_p)
    ELSE public.red_begin_import_batch(p_import,v_auth,v_m,v_p) END;
  FOR e IN SELECT key,value FROM jsonb_each(p_elementer) ORDER BY key LOOP
    IF p_import IS NOT NULL THEN PERFORM set_config('app.creation_import_element',e.key,true); END IF;
    EXECUTE format('SELECT public.%I($1,$2,$3)',p_skriver) USING v_batch,e.key,e.value;
  END LOOP;
  IF p_direkte IS NOT NULL THEN RESET ROLE; EXECUTE p_direkte; SET LOCAL ROLE authenticated; END IF;
  IF p_import IS NULL THEN PERFORM public.red_finalize_reimport(v_batch); ELSE PERFORM public.red_finalize_import_batch(v_batch); END IF;
  RESET ROLE;
  PERFORM set_config('app.creation_import_batch','',true),set_config('app.creation_import_element','',true);
  RETURN v_batch;
END $$;
-- Opslagene bruges også midt i kald som redaktøren. Kun testskemaet; public og private er urørt.
GRANT USAGE ON SCHEMA bogtekst_test TO authenticated;
GRANT EXECUTE ON FUNCTION bogtekst_test.tekst(text),bogtekst_test.id(text),bogtekst_test.uid(text) TO authenticated;
GRANT SELECT ON bogtekst_test.ids,bogtekst_test.ord TO authenticated;
INSERT INTO bogtekst_test.trin(navn) VALUES ('skema');
COMMIT;

-- ---------------------------------------------------------------------------------------------------------------------
-- Trin 1: liste 2 gennem 7b's import. Hjælperne (rygrad, person, fakta, familie, aktivering, fortrydelse) er importkontrollens egne;
-- de er bundet til kilden -990061, profilen rygrad-relation-v1 og redaktøren …ca03. Kilden er opdigtet (»Malurtens prøvebog«).
-- Direkte opsætning i pf_post: posterne, klausulerne og de første fortolkninger, som S1-S3 ville have skrevet dem; hjælperne
-- skriver dem i en åben, fanget importbatch, så de står på importens skriveliste. Resten går gennem importens skrivere.
BEGIN;
\ir ../import-kontrol/fortryd-alt.sql
SELECT bogtekst_test.gem('redaktoer','11000000-0000-0000-0000-00000000ca03'),bogtekst_test.gem('liste2','-990061') \g /dev/null

-- Familiens tre poster. Børnene står først: et forældrepar henviser til barnets post.
CREATE FUNCTION pg_temp.bt_poster() RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(ARRAY[
    '{"key":"bt-b","text":"Zbodil Zvita Malurthøj, f. 1732.\nKe\u0301mnerske i Nordby.",
      "klausuler":["Zbodil Zvita Malurthøj, f. 1732.","Ke\u0301mnerske i Nordby."],"gate":"ny_person",
      "interps":[["person.name","Zbodil Zvita Malurthøj","accepted"],["person.birth","f. 1732","accepted"]]}'::jsonb,
    '{"key":"bt-a","text":"Zaxaria Zvita Malurthøj, f. 1730, kapte\u0301n i\nVesterby. g. m. Zmogens Timmerdug, f. 1731. Datter: Zcelia, f. 1760.",
      "klausuler":["Zaxaria Zvita Malurthøj, f. 1730, kapte\u0301n i\nVesterby.","g. m. Zmogens Timmerdug, f. 1731.","Datter: Zcelia, f. 1760."],"gate":"ny_person",
      "interps":[["person.name","Zaxaria Zvita Malurthøj","accepted"],["person.birth","f. 1730","accepted"]],
      "aeg":[{"klausul":1,"raw":"g. m. Zmogens Timmerdug, f. 1731.","navn":"Zmogens Timmerdug","aar":"f. 1731","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"bt-f","text":"Zfabian Malurthøj, f. 1700. g. m. Zkirsten Alfa, f. 1702. Børn: Zaxaria Zvita\nog Zbodil Zvita.",
      "klausuler":["Zfabian Malurthøj, f. 1700.","g. m. Zkirsten Alfa, f. 1702.","Børn: Zaxaria Zvita\nog Zbodil Zvita."],"gate":"ny_person",
      "interps":[["person.name","Zfabian Malurthøj","accepted"],["person.birth","f. 1700","accepted"]],
      "aeg":[{"klausul":1,"raw":"g. m. Zkirsten Alfa, f. 1702.","navn":"Zkirsten Alfa","aar":"f. 1702","gate":"ny_person","disp":{"valg":"familie"}}],
      "par":[{"barn":"bt-a","klausul":2,"ref":"2 børn","konfidens":"sikker"},{"barn":"bt-b","klausul":2,"ref":"2 børn","konfidens":"sikker"}]}']::jsonb[])
$$;

-- Hele importen: personer, navne og fødsler, ægtefæller, familier, vielser. Importen ender som »skrevet« (som ak_alt).
CREATE FUNCTION pg_temp.bt_import(p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; p_f jsonb; p_a jsonb; t text:='bt-'||p_nr||'-';
BEGIN
  s:=pg_temp.pf_scenarie(p_nr,0,true,pg_temp.bt_poster()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,t||'s5',ARRAY['bt-b','bt-a','bt-f']);
  PERFORM pg_temp.fk_koer(v_imp,t||'fakta',(SELECT jsonb_agg(pg_temp.fk_payload(s,k,f)) FROM unnest(ARRAY['bt-b','bt-a','bt-f']) k,unnest(ARRAY['navn','fødsel']) f));
  PERFORM pg_temp.fm_s3_flyt(s);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create',t||'sp',jsonb_build_array(pg_temp.ag_create(s,'bt-f#1')));
  v_pers:=v_pers||jsonb_build_object('bt-f#1',pg_temp.bt_ny_person(v_imp,v_pers));
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create',t||'sp2',jsonb_build_array(pg_temp.ag_create(s,'bt-a#1')));
  v_pers:=v_pers||jsonb_build_object('bt-a#1',pg_temp.bt_ny_person(v_imp,v_pers));
  p_f:=pg_temp.fm_payload(s,'bt-f',1,ARRAY['bt-a','bt-b'],2,'bt-f#1');
  p_a:=pg_temp.fm_payload(s,'bt-a',1,'{}',NULL,'bt-a#1');
  PERFORM pg_temp.fm_koer(v_imp,t||'fam',jsonb_build_array(p_f,p_a));
  PERFORM pg_temp.fm_accept(s,t||'acc-f','bt-f#1',p_f);
  PERFORM pg_temp.fm_accept(s,t||'acc-a','bt-a#1',p_a);
  PERFORM pg_temp.fm_vkoer(v_imp,t||'vielser',jsonb_build_array(pg_temp.fm_vpayload(s,'bt-f',1,'bt-f#1'),pg_temp.fm_vpayload(s,'bt-a',1,'bt-a#1')));
  -- Som ak_alt: importens slægts-skriver opretter slægten inaktiv, og red_import_skrevet har sin egen test.
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  RETURN s||jsonb_build_object('personer',v_pers,'fam_f',pg_temp.fm_familie(v_imp,pg_temp.fm_element(p_f)),
                                                'fam_a',pg_temp.fm_familie(v_imp,pg_temp.fm_element(p_a)));
END $$;
-- Personen, den seneste spouse_create oprettede (den eneste på skrivelisten, som ikke allerede er kendt).
CREATE FUNCTION pg_temp.bt_ny_person(p_import uuid,p_kendte jsonb) RETURNS bigint LANGUAGE sql AS $$
  SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
   WHERE w.import_id=p_import AND w.tabel='person' AND w.op='INSERT' AND (w.pk->>'id')::bigint NOT IN (SELECT value::bigint FROM jsonb_each_text(p_kendte))
$$;

DO $liste2$
DECLARE s jsonb; k text;
BEGIN
  -- Første forsøg fortrydes: de slettede rækker (med A's navn) står nu som kopier i importens fortrydelse.
  s:=pg_temp.bt_import(1);
  PERFORM bogtekst_test.gem('import_fortrudt',s->>'import');
  PERFORM pg_temp.fo_fortryd((s->>'import')::uuid,'bt-1-fortryd');
  -- Andet forsøg udgives.
  s:=pg_temp.bt_import(2);
  PERFORM pg_temp.ak_overgang((s->>'import')::uuid,'activate','bt-2-aktiver');
  PERFORM bogtekst_test.gem('import_udgivet',s->>'import'),bogtekst_test.gem('fam_F',s->>'fam_f'),bogtekst_test.gem('fam_A',s->>'fam_a');
  PERFORM bogtekst_test.gem(x.rolle,s->'personer'->>x.noegle),bogtekst_test.gem('persona2_'||x.rolle,s#>>ARRAY['records',x.noegle,'persona'])
     FROM (VALUES ('F','bt-f'),('K','bt-f#1'),('A','bt-a'),('B','bt-b'),('M','bt-a#1')) x(rolle,noegle);
  PERFORM bogtekst_test.gem('record2_'||x.rolle,s#>>ARRAY['records',x.noegle,'record']) FROM (VALUES ('F','bt-f'),('A','bt-a'),('B','bt-b')) x(rolle,noegle);
  -- Direkte: importkontrollens scenarie lægger en fremmed, halvt skrevet import på kilden pr. forsøg. En begyndt import spærrer med vilje
  -- for sletning i en mærket kilde (gruppen slet prøver det for sig), så de to lukkes her.
  UPDATE private.creation_import SET status='fortrudt' WHERE source_id=-990061 AND status='delvist skrevet';
END $liste2$;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste2_fortrudt_og_udgivet');
COMMIT;
\echo BOGTEKST_LISTE2_OK

-- ---------------------------------------------------------------------------------------------------------------------
-- Trin 2: C som person. Listerne nævner C, men har ingen post om barnet, så importen kan ikke oprette personen; C oprettes og
-- knyttes til A og M med redaktionens egne skrivere.
SELECT set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),false) \g /dev/null
BEGIN;
SELECT bogtekst_test.gem('C',public.red_opret_person('Zcelia Timmerdug','kvinde',false)::text) \g /dev/null
SELECT set_config('app.change_set_id','',true),public.red_tilfoej_barn(bogtekst_test.id('fam_A'),bogtekst_test.id('C'),'barn','sikker') \g /dev/null
INSERT INTO bogtekst_test.trin(navn) VALUES ('C');
COMMIT;

-- ---------------------------------------------------------------------------------------------------------------------
-- Trin 3: liste 1 gennem reimportens skrivere.
BEGIN;
\ir relation-5b.sql
\ir relation-2a.sql
\ir source-text-revision.sql
\ir marriage-ordinal-244.sql
SELECT bogtekst_test.gem('liste1','-883001') \g /dev/null

-- Direkte: kilden, dens slægt og inddeling og skriverprofilerne. De findes før enhver import og har ingen skriver i den vej.
INSERT INTO public.source(id,slags,titel,udgave,aar,import_key) VALUES (-883001,'DAA-udgave','Opdigtet præsensliste','liste 1',1900,'bogtekst-liste1');
INSERT INTO public.slaegt(id,navn,sorteringsnavn,slug) VALUES (-883001,'Malurthøj','Malurthøj','malurthoej-883');
INSERT INTO public.lineage_scheme(id,slaegt_id,source_id,kind,label) VALUES (-883001,-883001,-883001,'stamtavle','Liste 1');
INSERT INTO public.lineage_scheme_entry(id,scheme_id,slaegt_id,code,label,sort_order) VALUES (-883001,-883001,-883001,'A','Linje A',1);
-- t5's profil (gengivelsen fixture-r1) bruges af alle operationer, også tekstrettelsen; f5b's relationsprofiler hører til kilden.
SELECT pg_temp.t5_profile(-883001),pg_temp.f5b_relation_profiles(-883001) \g /dev/null

CREATE TEMP TABLE bt_post(rolle text PRIMARY KEY,noegle text,start int,dele text[],mellem text[],tekst text) ON COMMIT DROP;
INSERT INTO bt_post(rolle,noegle,start,dele) VALUES
  ('F','L1#1',1000,ARRAY['Zfabian Malurthøj, f. 1700.','Gift m. Zkirsten Alfa f. 1702.',E'Børn: Zaxaria Zvita\nog Zbodil Zvita.']),
  ('A','L1#2',2000,ARRAY[E'Zaxaria Zvita Malurthøj, f. 1730, kapte\u0301n.','Gift m. Zmogens Timmerdug f. 1731.','Datter: Zcelia.']),
  ('B','L1#3',3000,ARRAY['Zbodil Zvita Malurthøj, f. 1732.',E'Ke\u0301mnerske\ni Nordby.']);
UPDATE bt_post SET tekst=array_to_string(dele,' ');

DO $liste1_evidens$
DECLARE r record; v_run uuid; v_help uuid; v_rec uuid; v_persona uuid; v_mention uuid; v_krav text;
BEGIN
  -- Kildetekst: hele listen i én godkendelse, så én række i reimport_authorization bærer alle posternes tekst.
  PERFORM bogtekst_test.batch('kildetekst','source_evidence','red_apply_reimport_source_evidence',
    (SELECT jsonb_object_agg('source-evidence:'||noegle,jsonb_build_object('source_record_key',noegle,'source_id',-883001,'category','person_post',
       'disposition','retain_source_only','rendition_content_sha256',repeat('2',64),
       'source_span',jsonb_build_object('char_from',start,'char_to',start+char_length(tekst)),'page_evidence','{"page_from":10,"page_to":10}'::jsonb,
       'verbatim_text',tekst,'verbatim_sha256',encode(sha256(convert_to(tekst,'UTF8')),'hex'),'anchor_method','deterministic-segment','segment_version','fixture')) FROM bt_post));
  PERFORM bogtekst_test.batch('klausuler','clause_evidence','red_apply_reimport_clause_evidence',
    (SELECT jsonb_object_agg('clause-evidence:'||noegle,jsonb_build_object('source_record_key',noegle,'rendition_content_sha256',repeat('2',64),
       'parent_verbatim_sha256',encode(sha256(convert_to(tekst,'UTF8')),'hex'),'clause_rules_version','clause-rules-fixture-v1','segmenter_version','clause_segment.py@fixture',
       'ledger_sha256',repeat('d',64),'rendition_projection_sha256',repeat('e',64),'gap_charset','[" "]'::jsonb,
       'clauses',bogtekst_test.klausuler(tekst,dele,start))) FROM bt_post));
  -- Direkte: hovedpersonens persona og omtale. Skriveren for dem (record_persona) kræver profilen og udtrækket fra 2018-20-kæden
  -- og et ark; her tæller kun, at rækkerne har den rigtige form og bærer postens tekst.
  SELECT id INTO STRICT v_run FROM private.extraction_run WHERE source_id=-883001 ORDER BY created_at,id LIMIT 1;
  FOR r IN SELECT * FROM bt_post ORDER BY noegle LOOP
    SELECT id INTO STRICT v_rec FROM private.source_record WHERE source_id=-883001 AND record_key=r.noegle;
    v_help:=private.record_helpost_observation(v_rec,'person_post');
    SELECT id INTO v_mention FROM private.source_mention WHERE observation_id=v_help;
    IF v_mention IS NULL THEN
      INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
        VALUES (v_help,'person_post',0,char_length(r.tekst),r.tekst,v_run) RETURNING id INTO v_mention;
    END IF;
    INSERT INTO private.source_persona(source_id,persona_key,created_run_id) VALUES (-883001,'liste1:'||r.noegle,v_run) RETURNING id INTO v_persona;
    INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal) VALUES (v_persona,v_mention,'primary',1);
    PERFORM bogtekst_test.gem('record1_'||r.rolle,v_rec::text),bogtekst_test.gem('helpost1_'||r.rolle,v_help::text),
            bogtekst_test.gem('persona1_'||r.rolle,v_persona::text);
  END LOOP;
END $liste1_evidens$;

-- Fortolkningerne: maskinens forslag gennem importprogrammets indgange (navn, fødsel og ægteskab for A og F, navn for B). B's post har sit
-- eget manifest: det nævner ingen af A's nøgler. Derefter importens egen godkendelse, som bærer begge manifesters fulde tekst.
DO $liste1_fortolkning$
DECLARE v_el jsonb; v_del jsonb; v_import uuid; v_manifester jsonb:='[]'; v_tag text; v_filter text;
BEGIN
  SELECT jsonb_object_agg('interpretation-proposal:'||p.noegle,jsonb_build_object('source_record_key',p.noegle,'model_version','fixture-model',
           'prompt_version','fixture-prompt','runner_manifest_sha256',repeat('a',64),'claims',c.claims)) INTO v_el
    FROM bt_post p JOIN LATERAL (
      SELECT jsonb_agg(jsonb_build_object('claim_id',x.id,'confidence',0.9,'interpretation_kind',x.art,'persona_role',x.hvem,'predicate',x.praedikat,'value',x.vaerdi,
               'cited_clauses',jsonb_build_array(jsonb_build_object('ordinal',x.klausul,'verbatim_sha256',encode(sha256(convert_to(p.dele[x.klausul],'UTF8')),'hex')))) ORDER BY x.id) AS claims
        FROM (VALUES
          ('F','navn','property','principal','person.name',1,'"Zfabian Malurthøj"'::jsonb),
          ('F','aegteskab','relation','other','relation.marriage',2,'{"raw":"Gift m. Zkirsten Alfa f. 1702.","normalized":"Gift m. Zkirsten Alfa f. 1702."}'),
          ('A','navn','property','principal','person.name',1,'"Zaxaria Zvita Malurthøj"'),
          ('A','foedt','property','principal','person.birth',1,'"f. 1730"'),
          ('A','aegteskab','relation','other','relation.marriage',2,'{"raw":"Gift m. Zmogens Timmerdug f. 1731.","normalized":"Gift m. Zmogens Timmerdug f. 1731."}'),
          ('B','navn','property','principal','person.name',1,'"Zbodil Zvita Malurthøj"')) x(rolle,id,art,hvem,praedikat,klausul,vaerdi)
       WHERE x.rolle=p.rolle) c ON true;
  PERFORM set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true);
  SELECT public.red_create_import('bogtekst-liste1',source_id,jsonb_build_array(jsonb_build_object('profile_id',profile_id,'profile_sha256',profile_sha256))) INTO STRICT v_import
    FROM private.reimport_writer_profile WHERE source_id=-883001 AND profile_id='t5-source-text-revision';
  FOR v_tag,v_filter IN VALUES ('fortolkning','#[12]$'),('fortolkning-b','#3$') LOOP
    SELECT jsonb_object_agg(key,value) INTO v_del FROM jsonb_each(v_el) WHERE key ~ v_filter;
    v_manifester:=v_manifester||jsonb_build_object('batch_id',bogtekst_test.batch(v_tag,'interpretation_proposals','red_apply_reimport_interpretation_proposal',v_del,p_import=>v_import),
      'manifest_text',bogtekst_test.s3_manifest(v_tag,v_del,-883001,'t5-source-text-revision',v_import));
  END LOOP;
  PERFORM bogtekst_test.batch('godkendelse','import_godkendelse','red_apply_reimport_import_godkendelse',jsonb_build_object('import-godkendelse:bogtekst-liste1',
    jsonb_build_object('s3_pakke_sha256',repeat('e',64),'afgoerelse_sha256',repeat('f',64),'s3_manifester',v_manifester,'dispositioner','[]'::jsonb)),p_import=>v_import);
  -- Direkte: resten af listen skrives uden om importen, så den lukkes her. En begyndt import spærrer med vilje for sletning.
  UPDATE private.creation_import SET status='publiceret' WHERE id=v_import;
  PERFORM bogtekst_test.gem('import1',v_import::text);
  -- Direkte: børnelisten i den form, importen skriver (se liste 2). Reimportens skriver kender kun formen raw/normalized, som ikke
  -- nævner børnenes personaer. Listen binder A og B til den tredje klausul i faderens post.
  WITH kilde AS (SELECT i.*,k.id AS klausul FROM private.interpretation i JOIN private.source_observation k ON k.parent_observation_id=bogtekst_test.uid('helpost1_F') AND k.clause_ordinal=3
      WHERE i.source_persona_id=bogtekst_test.uid('persona1_F') AND i.predicate='person.name'),
  ny AS (INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id)
    SELECT gen_random_uuid(),1,source_id,NULL,'relation','relation.child',
        '{"ref":{"sex":null,"count":2,"nr_to":null,"nr_from":null,"section":null,"gen_local":null,"uncertain":false,"gen_through":null},"boern":[{"record_key":"L1#2","persona_key":"liste1:L1#2"},{"record_key":"L1#3","persona_key":"liste1:L1#3"}]}',
        schema_version,derivation_kind,confidence,'proposed',method,model_version,prompt_version,extraction_run_id FROM kilde RETURNING id)
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) SELECT ny.id,kilde.klausul,'supporting',1 FROM ny,kilde;
END $liste1_fortolkning$;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste1_evidens');

-- Relationen: ægtefællens persona gennem den rigtige skriver, og identiteterne gennem redaktørens afgørelse.
DO $liste1_relation$
DECLARE v_i private.interpretation%ROWTYPE; v_obs uuid; v_navn uuid; v_aktoer uuid:=bogtekst_test.uid('redaktoer');
BEGIN
  SELECT * INTO STRICT v_i FROM private.interpretation WHERE source_id=-883001 AND predicate='relation.marriage' AND value->>'raw' LIKE '%Zmogens%';
  SELECT observation_id INTO STRICT v_obs FROM private.interpretation_observation WHERE interpretation_id=v_i.id;
  PERFORM bogtekst_test.gem('aegteskab1_noegle',v_i.interpretation_key::text);
  -- Identiteterne: samme personer som i liste 2. Redaktørens note nævner personen, som den ofte gør. Hovedpersonen skal være
  -- afgjort, før skriveren kan oprette ægtefællens persona.
  PERFORM set_config('request.jwt.claim.sub',v_aktoer::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_afgoer_source_persona(bogtekst_test.uid('persona1_'||r),0,'same',bogtekst_test.id(r),
      CASE r WHEN 'A' THEN 'Zaxaria er den samme i begge lister' ELSE 'Samme person som i liste 2' END,'{"basis":"web_detail"}') FROM unnest(ARRAY['F','A','B']) r;
  RESET ROLE;
  PERFORM pg_temp.f5b_write(-883001,v_aktoer,jsonb_build_object('relation-persona:'||v_i.interpretation_key,
    pg_temp.f5b_payload(NULL,jsonb_build_object('key',v_i.interpretation_key),v_obs,'Gift m. Zmogens Timmerdug f. 1731.','Zmogens Timmerdug')));
  PERFORM bogtekst_test.gem('persona1_M',(SELECT source_persona_id::text FROM private.interpretation_party_current
    WHERE interpretation_key=v_i.interpretation_key AND party_role='spouse'));
  SELECT id INTO STRICT v_navn FROM private.interpretation_current WHERE source_persona_id=bogtekst_test.uid('persona1_A') AND predicate='person.name';
  SET LOCAL ROLE authenticated;
  PERFORM public.red_afgoer_source_persona(bogtekst_test.uid('persona1_M'),0,'same',bogtekst_test.id('M'),'Samme person som i liste 2','{"basis":"web_detail"}');
  -- Navnet afgøres som redaktøren gør det; begrundelsen bærer bogens ord.
  PERFORM public.red_decide_interpretation(v_navn,1,'accepted','{"basis":"fixture","laest":"Zaxaria Zvita Malurthøj"}');
  RESET ROLE;
END $liste1_relation$;
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste1_identitet');

-- Placering og udgivelse. Direkte: overskriften (en egen forekomst før posterne), placeringerne og importens kopier af dem; header- og
-- placeringsskriverne hører til 7b's import og er prøvet dér. Overskriften nævner A, også over B's post: vælger redaktøren den, skal ordet væk fra begge.
DO $liste1_udgivelse$
DECLARE v_run uuid; v_rend uuid; v_hocc uuid; v_hoved uuid; r record; v_rp uuid; v_pp uuid; v_sha text; v_res jsonb; v_overskrift text:='Zaxaria og hans søskende'; v_batch uuid; v_elementer jsonb;
BEGIN
  SELECT id INTO STRICT v_run FROM private.extraction_run WHERE source_id=-883001 ORDER BY created_at,id LIMIT 1;
  SELECT id INTO STRICT v_rend FROM private.source_rendition WHERE source_id=-883001 AND rendition_key='fixture-r1';
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES (v_rend,'hdr-liste1',10,10,900,900+char_length(v_overskrift),v_overskrift,repeat('5',64),repeat('6',64),v_run) RETURNING id INTO v_hocc;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id)
    VALUES (v_hocc,'header_linje',10,10,900,900+char_length(v_overskrift),v_overskrift,'clear','fixture',v_run) RETURNING id INTO v_hoved;
  PERFORM bogtekst_test.gem('overskrift1',v_hoved::text);
  FOR r IN SELECT p.*,bogtekst_test.uid('record1_'||p.rolle) AS record,bogtekst_test.uid('persona1_'||p.rolle) AS persona,bogtekst_test.uid('helpost1_'||p.rolle) AS helpost
             FROM bt_post p ORDER BY p.noegle LOOP
    v_rp:=gen_random_uuid(); v_pp:=gen_random_uuid();
    INSERT INTO private.source_record_placement(id,source_record_id,scheme_entry_id,printed_number,generation_local,generation_label_raw,kuld_label,section_path,header_observation_id,initial_status)
      VALUES (v_rp,r.record,-883001,right(r.noegle,1),CASE r.rolle WHEN 'F' THEN 1 ELSE 2 END,CASE r.rolle WHEN 'F' THEN 'Første led' ELSE v_overskrift END,
              CASE r.rolle WHEN 'F' THEN NULL ELSE 'Zaxarias kuld' END,CASE r.rolle WHEN 'F' THEN ARRAY['Linje A'] ELSE ARRAY['Linje A',v_overskrift] END,v_hoved,'accepted');
    INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name)
      VALUES (v_rp,1,'accepted',jsonb_build_object('basis','fixture','header_ids',jsonb_build_object('linje',v_hoved),'overskrift',v_overskrift),'migration','fixture');
    INSERT INTO private.source_persona_placement(id,source_persona_id,record_placement_id,placement_role,basis_observation_id,initial_status)
      VALUES (v_pp,r.persona,v_rp,'principal_member',r.helpost,'accepted');
    INSERT INTO private.source_persona_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name)
      VALUES (v_pp,1,'accepted','{"basis":"fixture"}','migration','fixture');
    PERFORM set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true),set_config('app.change_set_id','',true);
    v_sha:=private.narrative_record_state(bogtekst_test.id(r.rolle),-883001,r.noegle,true)->>'state_sha256';
    SET LOCAL ROLE authenticated;
    v_res:=public.red_upsert_person_narrative_record(bogtekst_test.id(r.rolle),-883001,r.noegle,r.tekst,false,v_sha);
    PERFORM set_config('app.change_set_id','',true);
    PERFORM public.red_publicer_person_narrative_record(bogtekst_test.id(r.rolle),-883001,r.noegle,v_res->>'state_sha256');
    PERFORM set_config('app.change_set_id','',true);
    RESET ROLE;
  END LOOP;
  -- Kopierne, som header_evidence- og record_placement-skriverne lægger i importens hændelser og godkendelse.
  PERFORM set_config('session_replication_role','replica',true);
  SELECT e.batch_id INTO STRICT v_batch FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id WHERE b.source_id=-883001 AND e.element_id='source-evidence:L1#1';
  SELECT jsonb_object_agg(x.noegle,x.v) INTO v_elementer FROM (
    SELECT 'header-evidence:fixture-hdr:900' AS noegle,jsonb_build_object('run_key','fixture-hdr','rendition_content_sha256',repeat('7',64),'header',jsonb_build_object('kind','header_linje','element_id','header:900','char_from',900,'char_to',900+char_length(v_overskrift),
        'page_from',10,'page_to',10,'verbatim_text',v_overskrift,'verbatim_sha256',encode(sha256(convert_to(v_overskrift,'UTF8')),'hex'))) AS v
    UNION ALL SELECT 'record-placement:'||q.record_key,jsonb_build_object('source_record_key',q.record_key,'slaegt_slug','bt','entry_code','A','printed_number',p.printed_number,'generation_local',p.generation_local,'generation_label_raw',p.generation_label_raw,
        'kuld_label',p.kuld_label,'section_path',to_jsonb(p.section_path),'header_run_key','fixture-hdr','header_char_from',900) FROM private.source_record_placement p JOIN private.source_record q ON q.id=p.source_record_id WHERE q.source_id=-883001) x;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256)
    SELECT v_batch,key,CASE WHEN key LIKE 'header%' THEN 'header_evidence' ELSE 'record_placement' END,value->>'source_record_key',value||jsonb_build_object('result_receipt',jsonb_build_object('status','oprettet')||CASE WHEN key LIKE 'header%' THEN jsonb_build_object('occurrence_id',v_hocc,'observation_id',v_hoved)
        ELSE jsonb_build_object('placement_id',(SELECT p.id FROM private.source_record_placement p JOIN private.source_record q ON q.id=p.source_record_id WHERE q.source_id=-883001 AND q.record_key=value->>'source_record_key')) END),repeat('8',64) FROM jsonb_each(v_elementer);
  INSERT INTO private.reimport_authorization SELECT (jsonb_populate_record(a,jsonb_build_object('id',gen_random_uuid(),'nonce',gen_random_uuid(),'manifest_sha256',repeat('9',64),'authorized_elements',v_elementer))).* FROM private.reimport_authorization a WHERE a.source_id=-883001 AND a.authorized_elements ? 'source-evidence:L1#1';
  PERFORM set_config('session_replication_role','origin',true);
END $liste1_udgivelse$;
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste1_udgivet');

-- Tekstrettelse af F's post (som nævner A): den gamle og den nye læsning står nu begge, hver med sine klausuler. t5's hjælpere kører
-- hele kæden (godkendelse, preflight, begin, skriver, finalize).
DO $liste1_tekstrettelse$
DECLARE v_fx jsonb; v_dele text[]:=ARRAY['Zfabian Malurthøj f. 1700.','Gift m. Zkirsten Alfa f. 1702.',E'Børn: Zaxaria Zvita\nog Zbodil Zvita.'];
BEGIN
  -- Ét komma er væk, så alle ord efter det står én plads længere fremme end i den gamle læsning.
  v_fx:=jsonb_build_object('source',-883001,'record_key','L1#1','helpost',bogtekst_test.tekst('helpost1_F'),'actor',bogtekst_test.tekst('redaktoer'),
    'profile',pg_temp.t5_profile(-883001));
  PERFORM pg_temp.t5_apply(v_fx,pg_temp.t5_payload(v_fx,array_to_string(v_dele,' '),v_dele),'bogtekst-tekstrettelse');
END $liste1_tekstrettelse$;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste1_tekstrettet');

-- Ægteskabet A og M: afgjort og bundet, nummeret rettet, relationen genåbnet og afgjort igen. Forudsætningerne kan ikke opstå
-- gennem dagens skrivere og sættes derfor direkte: (1) partens gamle, forkerte ægteskabsnummer (skrevet før #244), og
-- (2) at parret stod i en anden familie, da relationen blev afgjort. Selve rettelsen og genåbningen er de rigtige RPC'er.
DO $liste1_genaabn$
DECLARE v_noegle uuid:=bogtekst_test.uid('aegteskab1_noegle'); v_fam bigint:=bogtekst_test.id('fam_A'); v_gammel bigint; v_i private.interpretation%ROWTYPE;
  v_aktoer uuid:=bogtekst_test.uid('redaktoer'); v_ctx jsonb:=jsonb_build_object('basis','human_sheet','sheet_sha256',repeat('b',64),'rows_sha256',repeat('c',64),'line',1);
BEGIN
  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,marriage_ordinal,post_offset,origin,origin_ref)
    SELECT interpretation_key,party_role,version+1,source_persona_id,2,post_offset,origin,gen_random_uuid()
      FROM private.interpretation_party_current WHERE interpretation_key=v_noegle AND party_role='spouse';
  PERFORM set_config('request.jwt.claim.sub',v_aktoer::text,true),set_config('app.change_set_id','',true);
  v_gammel:=pg_temp.f5b_family(bogtekst_test.id('A'),bogtekst_test.id('M'),1);
  SET LOCAL session_replication_role=replica;   -- parret flyttes uden historik: tilstanden, som den var før rettelsen
  CREATE TEMP TABLE bt_medlemmer ON COMMIT DROP AS SELECT * FROM public.family_member WHERE family_id=v_fam AND rolle='partner';
  DELETE FROM public.family_member WHERE family_id=v_fam AND rolle='partner';
  SET LOCAL session_replication_role=origin;
  IF pg_temp.f244_decide_and_bind(-883001,v_aktoer)<>1 THEN RAISE EXCEPTION 'BOGTEKST_FIXTUR: ægteskabet blev ikke bundet'; END IF;
  SET LOCAL ROLE authenticated;
  PERFORM public.red_ret_aegteskabsnummer(v_noegle,2,'Zaxaria har kun ét ægteskab i bogen',v_ctx);
  RESET ROLE;
  SET LOCAL session_replication_role=replica;
  DELETE FROM public.family_member WHERE family_id=v_gammel AND person_id=bogtekst_test.id('M');
  INSERT INTO public.family_member SELECT * FROM bt_medlemmer;
  SET LOCAL session_replication_role=origin;
  SELECT * INTO STRICT v_i FROM private.interpretation_current WHERE interpretation_key=v_noegle;
  SET LOCAL ROLE authenticated;
  PERFORM public.red_genaabn_relation_interpretation(v_i.id,v_i.version,'Zaxaria og Zmogens står i den anden familie',v_ctx);
  RESET ROLE;
  IF pg_temp.f244_decide_and_bind(-883001,v_aktoer)<>1 THEN RAISE EXCEPTION 'BOGTEKST_FIXTUR: ægteskabet blev ikke bundet igen'; END IF;
  -- A står herefter som partner i to familier: fam_A (med M og C) og den gamle, hvor M er taget ud.
  PERFORM bogtekst_test.gem('fam_gammel',v_gammel::text);
END $liste1_genaabn$;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste1_nummer_og_genaabning');

-- Kontrolkørsel med fund. Direkte: kandidatkørslen, stikprøven og arkets rækker; registreringen kræver en fuld kandidatpopulation med
-- fast størrelse. Udfaldene skrives af den rigtige hændelsesskriver.
DO $liste1_kontrol$
DECLARE v_kand uuid; v_run uuid; v_kort uuid; v_aktoer uuid:=bogtekst_test.uid('redaktoer');
BEGIN
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,persona_count,candidate_count,created_by,created_by_name)
    VALUES (-883001,'fixture-v1','{"grundlag":"navn"}',repeat('1',64),'{"mode":"list","navne":["Zaxaria Zvita"]}',repeat('2',64),repeat('3',64),1,1,v_aktoer,'fixture') RETURNING id INTO v_kand;
  INSERT INTO private.source_persona_identity_candidate(run_id,source_persona_id,candidate_person_id,rank,score,tier,basis,family_context_sha256)
    VALUES (v_kand,bogtekst_test.uid('persona1_B'),bogtekst_test.id('B'),1,0.9,'review','{"navn":"Zbodil Zvita","soeskende":"Zaxaria"}',repeat('4',64));
  INSERT INTO private.identity_control_run(source_id,candidate_run_id,identity_population_sha256,relation_population_sha256,input_list_sha256,created_by)
    VALUES (-883001,v_kand,repeat('8',64),repeat('9',64),repeat('0',64),v_aktoer) RETURNING id INTO v_run;
  INSERT INTO private.identity_control_sample(control_run_id,sample_kind,stratum,source_persona_id,identity_version,mapping,expected)
    VALUES (v_run,'identity','single_family',bogtekst_test.uid('persona1_A'),1,'{"1":"Zaxaria Zvita","2":"ingen"}','Zaxaria Zvita');
  -- Forælderkortet (F som forælder til B): kortets nøgle er tilfældig, fordi listen ingen forælderfortolkning har; ingen FK kræver den.
  INSERT INTO private.identity_control_parent_card(control_run_id,interpretation_key,interpretation_version,family_id,counterpart_person_id,counterpart_persona_id,partner_ids)
    VALUES (v_run,gen_random_uuid(),1,bogtekst_test.id('fam_F'),bogtekst_test.id('F'),bogtekst_test.uid('persona1_F'),
            ARRAY[bogtekst_test.id('F'),bogtekst_test.id('K')]) RETURNING id INTO v_kort;
  PERFORM private.append_control_event(v_run,'sealed',NULL,repeat('a',64),repeat('b',64));
  PERFORM private.append_parent_card_event(v_kort,'F','Bogen nævner Zaxaria i kuldet; familien i basen passer ikke.',
    jsonb_build_object('sheet_sha256',repeat('a',64),'rows_sha256',repeat('b',64),'line',1));
  PERFORM private.append_control_event(v_run,'failed','Zaxaria er forvekslet i arket');
  PERFORM bogtekst_test.gem('kontrolkoersel',v_run::text);
END $liste1_kontrol$;
INSERT INTO bogtekst_test.trin(navn) VALUES ('liste1_kontrol');
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;
\echo BOGTEKST_LISTE1_OK

-- ---------------------------------------------------------------------------------------------------------------------
-- Trin 4: stamtavlen, som ikke er mærket. Sat op direkte (f5b's hjælpere): den skal kun være der og se rigtig ud, for den prøver, at
-- en umærket kilde med de samme personer og ord aldrig røres. Den har den samme tekst som liste 1 (før rettelsen).
BEGIN;
\ir relation-5b.sql
\ir relation-2a.sql
SELECT bogtekst_test.gem('stamtavle','-883003') \g /dev/null
DO $stamtavle$
DECLARE s jsonb; p jsonb; r record; v_aktoer uuid:=bogtekst_test.uid('redaktoer');
BEGIN
  s:=pg_temp.f5b_source(-883003);
  FOR r IN SELECT * FROM (VALUES
      ('F',ARRAY['Zfabian Malurthøj, f. 1700.','Gift m. Zkirsten Alfa f. 1702.',E'Børn: Zaxaria Zvita\nog Zbodil Zvita.']),
      ('A',ARRAY[E'Zaxaria Zvita Malurthøj, f. 1730, kapte\u0301n.','Gift m. Zmogens Timmerdug f. 1731.','Datter: Zcelia.']),
      ('B',ARRAY['Zbodil Zvita Malurthøj, f. 1732.',E'Ke\u0301mnerske\ni Nordby.'])) x(rolle,dele) LOOP
    p:=pg_temp.f5b_post(-883003,s,'S#'||r.rolle,array_to_string(r.dele,' '),r.dele,bogtekst_test.id(r.rolle),v_aktoer);
    PERFORM pg_temp.f2a_event_for_state((p->>'principal')::uuid);
    PERFORM pg_temp.f5b_claim(-883003,s,'relation.marriage',(p->'clauses'->>1)::uuid,r.dele[2]);
    INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,side,tekst) VALUES ('person',bogtekst_test.id(r.rolle),-883003,'10',array_to_string(r.dele,' '));
    PERFORM bogtekst_test.gem('record3_'||r.rolle,p->>'record'),bogtekst_test.gem('persona3_'||r.rolle,p->>'principal');
  END LOOP;
END $stamtavle$;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO bogtekst_test.trin(navn) VALUES ('stamtavle');
COMMIT;

-- ---------------------------------------------------------------------------------------------------------------------
-- Trin 5: rækker om F og B, der bærer A's ord: hændelsen fra F's biografi, en note, et forslag og en fortælling. De overlever, at A slettes,
-- og historikken (change_event) får kopier af dem. Direkte INSERT: hændelser og noter har ingen skriver i skemaet, og forslagets og
-- fortællingens skrivere lægger intet til, som dækningen ser på. Historikken skrives af de almindelige triggere.
BEGIN;
DO $andre$
DECLARE v_n bigint; v_klausul text:=E'Børn: Zaxaria Zvita\nog Zbodil Zvita.';
BEGIN
  PERFORM set_config('request.jwt.claim.sub',bogtekst_test.tekst('redaktoer'),true);
  PERFORM public.begin_change_set('fixtur','Fixtur: noter om Zaxaria og Zbodil','person',bogtekst_test.id('F'));
  SELECT n.id INTO STRICT v_n FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id
   WHERE n.subjekt_type='person' AND n.subjekt_id=bogtekst_test.id('F') AND b.source_record_id=bogtekst_test.uid('record1_F');
  INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul,kategori,date_raw) VALUES ('person',bogtekst_test.id('F'),v_n,lower(v_klausul),v_klausul,'andet','1730');
  -- To lige lange stykker af samme klausul og et stykke om F selv: dækkes de to helt, bliver deres nøgler ens.
  INSERT INTO public.haendelse(subjekt_type,subjekt_id,narrative_id,noegle,klausul,kategori,date_raw)
    SELECT 'person',bogtekst_test.id('F'),v_n,lower(k),k,'andet',NULL FROM unnest(ARRAY['Zaxaria Zvita','Zbodil Zvita.','Zfabian Malurthøj']) k;
  INSERT INTO public.note(target_type,target_id,indhold) VALUES ('person',bogtekst_test.id('F'),'Bogen nævner Zaxaria før Zbodil.');
  UPDATE public.note SET indhold=indhold||' Set efter.' WHERE target_type='person' AND target_id=bogtekst_test.id('F');
  INSERT INTO public.suggestion(subjekt_type,subjekt_id,art,felt,vaerdi,note,status,payload)
    VALUES ('person',bogtekst_test.id('F'),'rettelse','navn','Zfabian','Se også Zaxaria','afventer','{"tekst":"Zaxaria"}');
  INSERT INTO public.story(subjekt_type,subjekt_id,titel,tekst,status,oprindelse) VALUES ('person',bogtekst_test.id('F'),'Familien','Zfabian fik Zaxaria og Zbodil.','kladde','redaktoer');
END $andre$;
-- Mærket sættes til sidst, som når projektejeren mærker lister, der allerede er importeret. Stamtavlen mærkes ikke.
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (bogtekst_test.id('liste1'),'Opdigtet præsensliste'),(bogtekst_test.id('liste2'),'Opdigtet præsensliste');
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO bogtekst_test.trin(navn) VALUES ('andres_raekker_og_maerker');
COMMIT;

-- Trin 6: et tillæg skriver et erhverv på A fra en del af den første klausul, og et leveår med bogens ord og en læst dato, når basen har
-- formen tekst_dato. Har basen skriveren til godser og embeder, får A også et forhold til et nyt gods og et til et kendt amt, hvis rolle og
-- periode er læst og ikke står i forslaget. Ældre B1-baser har endnu ingen tillægskerne.
SELECT to_regprocedure('private.tillaeg_fakta_flere()') IS NOT NULL AS bt_faktum \gset
SELECT to_regprocedure('private.tillaeg_maal_noegle(text,text)') IS NOT NULL AS bt_forhold \gset
CREATE FUNCTION pg_temp.bt_former() RETURNS TABLE(navn text,praedikat text,vaerdi text,regel text,dato text,forhold jsonb) LANGUAGE sql STABLE AS $$
  SELECT 'faktum','person.occupation',U&'kapte\0301n','person-occupation-v1',NULL,NULL::jsonb
  UNION ALL SELECT 'leveaar','person.floruit',U&'1730, kapte\0301n','person-floruit-v1','1733-02-03',NULL
    WHERE to_regprocedure('private.tekst_dato_matches(jsonb,text,text)') IS NOT NULL
  UNION ALL SELECT x.* FROM (VALUES
    ('gods','person.estate','ejede 1712-31 Zgodsby','person-estate-v1',NULL,'{"rolle":{"kode":"ejer"},"periode":{"char_from":6,"char_to":13}}'::jsonb),
    ('embede','person.office','Zfoged i Zamtet s.å.','person-office-v1',NULL,'{"rolle":{"tekst":"Zherredsfoged"},"periode":{"tekst":"1788"}}')) x
    WHERE to_regprocedure('private.tillaeg_maal_noegle(text,text)') IS NOT NULL
$$;
\if :bt_faktum
BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
\if :bt_forhold
WITH amt AS (INSERT INTO public.organisation(navn,slags) VALUES ('Zamtet','amt') RETURNING id) SELECT bogtekst_test.gem('amt',id::text) FROM amt \g /dev/null
\endif
DO $tillaeg_forbered$
DECLARE v_kilde bigint:=bogtekst_test.id('liste1'); w private.reimport_writer_profile%ROWTYPE;
  v_import uuid; v_config jsonb; f record;
BEGIN
  SELECT * INTO STRICT w FROM private.reimport_writer_profile WHERE source_id=v_kilde AND profile_id='t5-source-text-revision';
  v_config:=w.writer_config||jsonb_build_object('tillaeg',jsonb_build_object('grundlag',NULL,'bogtekst','ny',
    'praedikater',(SELECT jsonb_agg(praedikat ORDER BY navn) FROM pg_temp.bt_former())));
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
    VALUES (v_kilde,'bt-faktum','v1',private.reimport_canonical_json_sha256(v_config),v_config);
  v_import:=public.red_create_import('bt-faktum',v_kilde,jsonb_build_array(
    jsonb_build_object('profile_id','bt-faktum','profile_sha256',private.reimport_canonical_json_sha256(v_config))));
  -- Direkte: A's post har allerede fået sine forslag, og skriveren tager kun ét sæt pr. post. Forslaget skrives i tillæggets egen batch.
  PERFORM bogtekst_test.batch('bt-faktum-s3','interpretation_proposals',NULL,'{}',v_kilde,'bt-faktum',v_import,$direkte$
    WITH navn AS (SELECT * FROM private.interpretation WHERE source_persona_id=bogtekst_test.uid('persona1_A') AND predicate='person.name' AND version=1),
    ny AS (INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
        derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id)
      SELECT gen_random_uuid(),1,source_id,source_persona_id,'property',f.praedikat,to_jsonb(f.vaerdi),schema_version,
        derivation_kind,confidence,'proposed',method,model_version,prompt_version,extraction_run_id FROM navn CROSS JOIN pg_temp.bt_former() f RETURNING id)
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
      SELECT ny.id,c.id,'supporting',1 FROM ny,private.clause_observation_current c
      WHERE c.parent_observation_id=bogtekst_test.uid('helpost1_A') AND c.clause_ordinal=1$direkte$);
  PERFORM bogtekst_test.gem('import_faktum',v_import::text);
  FOR f IN SELECT b.navn,i.interpretation_key FROM pg_temp.bt_former() b JOIN private.interpretation i
      ON i.source_persona_id=bogtekst_test.uid('persona1_A') AND i.predicate=b.praedikat LOOP
    PERFORM bogtekst_test.gem('forslag_'||f.navn,f.interpretation_key::text);
  END LOOP;
  -- Simulér et udløbet fortrydelsesvindue. Efter tillægget genskabes den anden imports tidsstempel til B1's egne vinduesprøver.
  PERFORM bogtekst_test.gem('liste2_udgivet_at',(SELECT publiceret_at::text FROM private.creation_import WHERE id=bogtekst_test.uid('import_udgivet')));
  UPDATE private.creation_import SET publiceret_at=now()-interval '16 days' WHERE id=bogtekst_test.uid('import_udgivet');
END $tillaeg_forbered$;
COMMIT;

BEGIN;
SET LOCAL request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';
DO $tillaeg_udgiv$
DECLARE v_import uuid:=bogtekst_test.uid('import_faktum'); v_kilde bigint:=bogtekst_test.id('liste1');
  v_person bigint:=bogtekst_test.id('A'); f record;
  v_maal jsonb:=jsonb_build_object('personer',jsonb_build_array(v_person),'familier','[]'::jsonb,
    'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder','[]'::jsonb,'fortolkninger',(SELECT jsonb_agg(u ORDER BY u) FROM (SELECT bogtekst_test.uid('forslag_'||navn) AS u FROM pg_temp.bt_former()) x));
  v_sum jsonb; v_batch uuid; v_binding uuid; v_forhold boolean:=to_regprocedure('private.tillaeg_maal_noegle(text,text)') IS NOT NULL; v_nyt text; v_amt bigint;
BEGIN
  IF v_forhold THEN
    v_amt:=bogtekst_test.id('amt'); v_maal:=v_maal||jsonb_build_object('organisationer',jsonb_build_array(v_amt));
    v_nyt:=private.tillaeg_maal_noegle('gods','Zgodsby');
  END IF;
  v_sum:=private.tillaeg_tilstand(v_maal,v_import);
  PERFORM public.red_tillaeg_laas(v_import,'udgiv',jsonb_build_array(jsonb_build_object('source_id',v_kilde,'profile_id','bt-faktum')),
    v_maal,repeat('a',64),v_sum);
  PERFORM bogtekst_test.batch('bt-faktum-ark','tillaeg','red_apply_reimport_tillaeg',
    jsonb_build_object('tillaeg:godkendelse:bt-faktum',jsonb_build_object('ark_sha256',repeat('a',64),
      'tilstand_sha256',v_sum->>'samlet','afgoerelse_sha256',repeat('b',64),'antal',(SELECT jsonb_object_agg(praedikat,1) FROM pg_temp.bt_former()),
      'vielser_i_kilden',NULL,'personer','[]'::jsonb,'dispositioner','[]'::jsonb)||CASE WHEN v_forhold THEN jsonb_build_object('nye_maal',jsonb_build_array(v_nyt)) ELSE '{}' END),v_kilde,'bt-faktum',v_import);
  IF v_forhold THEN
    PERFORM bogtekst_test.batch('bt-nyt-gods','tillaeg','red_apply_reimport_tillaeg',jsonb_build_object('tillaeg:nyt_maal:'||v_nyt,'{"art":"gods","navn":"Zgodsby"}'::jsonb),v_kilde,'bt-faktum',v_import);
    PERFORM bogtekst_test.gem('zgods',(SELECT id::text FROM public.estate WHERE navn='Zgodsby'));
  END IF;
  FOR f IN SELECT b.*,bogtekst_test.uid('forslag_'||b.navn) AS noegle FROM pg_temp.bt_former() b ORDER BY b.navn LOOP
    PERFORM bogtekst_test.batch('bt-'||f.navn||'-accept','tillaeg','red_apply_reimport_tillaeg',
      jsonb_build_object('tillaeg:accept:'||f.noegle,(SELECT jsonb_build_object('version',i.version,'value_sha256',private.reimport_canonical_json_sha256(i.value))
        FROM private.interpretation_current i WHERE i.interpretation_key=f.noegle)),v_kilde,'bt-faktum',v_import);
    v_batch:=bogtekst_test.batch('bt-'||f.navn||'-skriv','tillaeg','red_apply_reimport_tillaeg',
      CASE WHEN f.forhold IS NULL THEN
      jsonb_build_object('tillaeg:faktum:'||f.noegle,jsonb_build_object('person_id',v_person,'rule',f.regel,
        'udfald','nyt','fact_id',NULL,'date_min',f.dato,'date_max',f.dato,'date_qualifier',NULL,
        'date_certainty',NULL,'date_regel',CASE WHEN f.dato IS NOT NULL THEN 'datolaesning-v1' END,'maa_aendre_visning',false))
      ELSE jsonb_build_object('tillaeg:forhold:'||f.noegle,jsonb_build_object('person_id',v_person,'rule',f.regel,'forhold',jsonb_build_array(
        f.forhold||jsonb_build_object('maal',CASE f.navn WHEN 'gods' THEN jsonb_build_object('ny',v_nyt) ELSE jsonb_build_object('id',v_amt) END,
          'naevnt_som',false,'citat',jsonb_build_object('char_from',0,'char_to',length(f.vaerdi)))))) END,v_kilde,'bt-faktum',v_import);
    SELECT coalesce(e.payload#>>'{result_receipt,promotion_id}',e.payload#>>'{result_receipt,forhold,0,promotion_id}')::uuid INTO STRICT v_binding FROM private.reimport_event e WHERE e.batch_id=v_batch;
    IF private.assertion_binding_current(v_binding) IS NOT TRUE THEN RAISE EXCEPTION 'BOGTEKST_FIXTUR: tillæggets binding mangler: %',f.navn; END IF;
    PERFORM bogtekst_test.gem('binding_'||f.navn,v_binding::text);
  END LOOP;
  PERFORM public.red_import_skrevet(v_import);
  PERFORM bogtekst_test.batch('bt-faktum-udgiv','import_activate','red_apply_reimport_import_activate',
    jsonb_build_object('import-activate:bt-faktum',pg_temp.ft_overgang_vaerdi(v_import)),v_kilde,'bt-faktum',v_import);
  PERFORM public.red_tillaeg_afslut(v_import);
END $tillaeg_udgiv$;
UPDATE private.creation_import SET publiceret_at=bogtekst_test.tekst('liste2_udgivet_at')::timestamptz WHERE id=bogtekst_test.uid('import_udgivet');
INSERT INTO bogtekst_test.trin(navn) VALUES ('faktum_tillaeg');
COMMIT;
\endif
\echo BOGTEKST_FIXTUR_OK
