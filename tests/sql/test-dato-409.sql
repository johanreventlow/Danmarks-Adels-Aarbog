\set ON_ERROR_STOP on

-- 1939's datoer får læste grænser (#409, spec docs/superpowers/specs/2026-12-01-dato-409-design.md §B).
-- red_ret_datolaesning sætter date_min/date_max/date_qualifier/date_certainty på en importeret 1939-datopåstand (samme
-- id), journalført i paastand_korrektion (grund 'datolaesning-v1') og fortrydelig. Kør på en frisk base efter
-- schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage. Eksempeldata er opdigtede.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kalderens uid (kalder-matrix' fire kaldere; 'tom' = authenticated uden uid).
CREATE FUNCTION pg_temp.d409_uid(p_kalder text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$
  SELECT CASE p_kalder WHEN 'gaest' THEN '' WHEN 'tom' THEN ''
                       WHEN 'uden_profil' THEN '11000000-0000-0000-0000-00000000ca01'
                       WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02'
                       WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END
$f$;

-- p_forventet præcis som runbooken bygger den (planens foer + topniveaufelterne).
CREATE FUNCTION pg_temp.d409_forventet(p_a bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,
           'date_min',a.date_min,'date_max',a.date_max,'date_qualifier',a.date_qualifier,
           'date_certainty',a.date_certainty,'valgt_assertion_id',c.valgt_assertion_id,
           'citation_sources',(SELECT coalesce(jsonb_agg(DISTINCT ci.source_id ORDER BY ci.source_id)
                                                 FILTER (WHERE ci.source_id IS NOT NULL),'[]'::jsonb)
                                 FROM public.citation ci WHERE ci.assertion_id=a.id))
    FROM public.assertion a JOIN public.fact f ON f.id=a.target_id
    LEFT JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
   WHERE a.id=p_a
$f$;

-- Gyldigt kald som redaktør i et frisk ændringssæt; returnerer kvitteringen.
CREATE FUNCTION pg_temp.d409_ret(p_a bigint, p_forv jsonb, p_dato jsonb) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub',pg_temp.d409_uid('redaktion'),true);
  SET LOCAL ROLE authenticated;
  r := public.red_ret_datolaesning(p_a,p_forv,p_dato);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('app.change_set_id','',true);
  RETURN r;
END
$f$;

-- Forventet afvisning: fejlteksten begynder med p_kode (og DETAIL er p_detalje, når den er givet); påstanden, journalen
-- og ændringssættene er uændrede, og rollen er nulstillet.
CREATE FUNCTION pg_temp.d409_fejl(p_hvad text, p_kode text, p_detalje text, p_kalder text, p_a bigint, p_forv jsonb,
                                  p_dato jsonb) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_foer jsonb; v_n_k bigint; v_n_cs bigint; v_msg text; v_detail text;
BEGIN
  SELECT to_jsonb(a) INTO v_foer FROM public.assertion a WHERE a.id=p_a;
  SELECT count(*) INTO v_n_k FROM public.paastand_korrektion;
  SELECT count(*) INTO v_n_cs FROM public.change_set;
  BEGIN
    PERFORM set_config('app.change_set_id','',true);
    PERFORM set_config('request.jwt.claim.sub',pg_temp.d409_uid(p_kalder),true);
    EXECUTE format('SET LOCAL ROLE %I',CASE WHEN p_kalder='gaest' THEN 'anon' ELSE 'authenticated' END);
    PERFORM public.red_ret_datolaesning(p_a,p_forv,p_dato);
    RESET ROLE;
    RAISE EXCEPTION 'D409_TEST_INGEN_FEJL: % (forventede %)',p_hvad,p_kode;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_detail = PG_EXCEPTION_DETAIL;
    IF v_msg LIKE 'D409_TEST_INGEN_FEJL%' THEN RAISE; END IF;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('app.change_set_id','',true);
  IF strpos(v_msg,p_kode)<>1 OR (p_detalje IS NOT NULL AND v_detail IS DISTINCT FROM p_detalje) THEN
    RAISE EXCEPTION 'D409_TEST_FORKERT_FEJL: % forventede % [%], fik % [%]',p_hvad,p_kode,p_detalje,v_msg,v_detail;
  END IF;
  IF (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id=p_a) IS DISTINCT FROM v_foer
     OR (SELECT count(*) FROM public.paastand_korrektion)<>v_n_k
     OR (SELECT count(*) FROM public.change_set)<>v_n_cs THEN
    RAISE EXCEPTION 'D409_TEST_SIDEEFFEKT: %',p_hvad;
  END IF;
  IF current_user<>session_user THEN RAISE EXCEPTION 'D409_TEST_ROLLE: % nulstillede ikke rollen',p_hvad; END IF;
END
$f$;

-- Et afklaret faktum med én importeret datopåstand citeret af p_sources (NULL-element = citation uden kilde).
CREATE FUNCTION pg_temp.d409_fakta(p_type text, p_subj bigint, p_faktatype text, p_raw text, p_min date, p_max date,
                                   p_qual text, p_sources bigint[], p_vaerdi text DEFAULT NULL) RETURNS bigint
LANGUAGE plpgsql AS $f$
DECLARE v_fact bigint; v_a bigint; s bigint;
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (p_type,p_subj,p_faktatype) RETURNING id INTO v_fact;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max,date_qualifier,calendar,
                               uforanderlig)
    VALUES ('fact',v_fact,p_vaerdi,p_raw,p_min,p_max,p_qual,'gregoriansk',true) RETURNING id INTO v_a;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,v_a,'afklaret');
  FOREACH s IN ARRAY p_sources LOOP
    INSERT INTO public.citation(assertion_id,source_id,citat_tekst,side) VALUES (v_a,s,'d409','1');
  END LOOP;
  RETURN v_a;
END
$f$;

-- 0) Funktionen findes, er SECURITY DEFINER med fast search_path, og kun authenticated kan kalde den.
DO $d409_acl$
DECLARE f text := 'public.red_ret_datolaesning(bigint,jsonb,jsonb)';
BEGIN
  IF to_regprocedure(f) IS NULL THEN RAISE EXCEPTION 'D409_TEST_MANGLER: %',f; END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid=to_regprocedure(f))
     OR NOT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c WHERE p.oid=to_regprocedure(f)
                     AND c='search_path=pg_catalog, public, private')
     OR has_function_privilege('anon',f,'EXECUTE') OR NOT has_function_privilege('authenticated',f,'EXECUTE')
     OR has_function_privilege('service_role',f,'EXECUTE') THEN
    RAISE EXCEPTION 'D409_TEST_ACL';
  END IF;
  IF pg_get_constraintdef((SELECT oid FROM pg_constraint WHERE conname='paastand_korrektion_grund_check'
                            AND conrelid='public.paastand_korrektion'::regclass)) NOT LIKE '%datolaesning-v1%' THEN
    RAISE EXCEPTION 'D409_TEST_CHECK: grunden datolaesning-v1 mangler i paastand_korrektion_grund_check';
  END IF;
END
$d409_acl$;

-- Fixtur: kilde -4091 (»1939«) og -4092; to afdøde personer, gift i familie -4091.
INSERT INTO public.source(id,slags,titel,udgave,aar) VALUES
  (-4091,'DAA-udgave','d409 fixtur','syntetisk',1939),
  (-4092,'DAA-udgave','d409 anden','syntetisk',1950);
INSERT INTO public.person(id,levende,privat,status) VALUES (-4091,false,false,'d409'),(-4092,false,false,'d409');
INSERT INTO public.family(id,type) VALUES (-4091,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-4091,-4091,'partner'),(-4091,-4092,'partner');

DO $d409$
DECLARE
  s bigint := -4091;
  a_foed bigint; a_doed bigint; a_daab bigint; a_begr bigint; a_vielse bigint; a_titel bigint; a_modsig bigint;
  a_aaben bigint; a_ff bigint; a_navn bigint; a_uden_raw bigint; a_vagt bigint;
  v_forv jsonb; v_forv_doed jsonb; v_forv_begr jsonb; v_ok jsonb := '{"date_min":"1773-03-12","date_max":"1773-03-12","date_qualifier":null}';
  r jsonb; r2 jsonb; v_cs bigint; a record; k record; h record; v_konk jsonb; v_cache jsonb; v_n bigint; v_msg text;
  v_state text; nogle text;
BEGIN
  a_foed   := pg_temp.d409_fakta('person',-4091,'fødsel','12 Marts 1773','1773-01-01','1773-12-31',NULL,ARRAY[s]);
  a_doed   := pg_temp.d409_fakta('person',-4091,'død','1790','1790-01-01','1790-12-31',NULL,ARRAY[s]);
  a_daab   := pg_temp.d409_fakta('person',-4091,'dåb','14 Marts 1773',NULL,NULL,NULL,ARRAY[s]);
  a_begr   := pg_temp.d409_fakta('person',-4091,'begravelse','før 1791',NULL,'1790-12-31','before',ARRAY[s]);
  a_vielse := pg_temp.d409_fakta('family',-4091,'vielse','4 Maj 1795',NULL,NULL,NULL,ARRAY[s]);
  a_titel  := pg_temp.d409_fakta('person',-4092,'titel','1799','1799-01-01','1799-12-31',NULL,ARRAY[s],'Kammerjunker');
  a_modsig := pg_temp.d409_fakta('person',-4092,'fødsel','3 Febr 1773','1773-01-01','1773-12-31',NULL,ARRAY[s]);
  a_aaben  := pg_temp.d409_fakta('person',-4092,'død','før 1820',NULL,'1819-12-31','before',ARRAY[s]);
  a_ff     := pg_temp.d409_fakta('person',-4092,'forældrefamilie','1770',NULL,NULL,NULL,ARRAY[s],'x');
  a_navn   := pg_temp.d409_fakta('person',-4092,'navn','1771',NULL,NULL,NULL,ARRAY[s],'Opdigtet');
  a_uden_raw := pg_temp.d409_fakta('person',-4092,'dåb',NULL,NULL,NULL,NULL,ARRAY[s]);
  a_vagt   := pg_temp.d409_fakta('person',-4092,'begravelse','8 Juni 1830',NULL,NULL,NULL,ARRAY[s]);

  -- 1) Rolle: anon har ikke EXECUTE (ACL, 42501); authenticated uden uid, uden profil og som medlem → rollegaten.
  -- (Forventningen beregnes som ejer, før rollen skiftes: klientrollerne kan ikke læse tabellerne.)
  v_forv := pg_temp.d409_forventet(a_foed);
  BEGIN
    PERFORM set_config('request.jwt.claim.sub','',true);
    SET LOCAL ROLE anon;
    PERFORM public.red_ret_datolaesning(a_foed,v_forv,v_ok);
    RAISE EXCEPTION 'D409_TEST_INGEN_FEJL: gæst';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  RESET ROLE;
  IF v_state IS DISTINCT FROM '42501' THEN RAISE EXCEPTION 'D409_TEST_GAEST: fik % %',v_state,v_msg; END IF;
  PERFORM pg_temp.d409_fejl('uden uid','PAASTAND_ROLLE_FORBUDT',NULL,'tom',a_foed,pg_temp.d409_forventet(a_foed),v_ok);
  PERFORM pg_temp.d409_fejl('uden profil','PAASTAND_ROLLE_FORBUDT',NULL,'uden_profil',a_foed,
                            pg_temp.d409_forventet(a_foed),v_ok);
  PERFORM pg_temp.d409_fejl('medlem','PAASTAND_ROLLE_FORBUDT',NULL,'medlem',a_foed,pg_temp.d409_forventet(a_foed),v_ok);

  -- 2) Drift: hver forventet-nøgle afviger for sig; en manglende eller ekstra nøgle; et ukendt id.
  v_forv := pg_temp.d409_forventet(a_foed);
  FOREACH nogle IN ARRAY ARRAY['fact_id','faktatype','vaerdi_tekst','date_raw','date_min','date_max','date_qualifier',
                                'date_certainty','valgt_assertion_id','citation_sources'] LOOP
    PERFORM pg_temp.d409_fejl('drift i '||nogle,'PAASTAND_DRIFT','forventet','redaktion',a_foed,
      jsonb_set(v_forv,ARRAY[nogle],CASE nogle
        WHEN 'fact_id' THEN to_jsonb((v_forv->>'fact_id')::bigint+1)
        WHEN 'faktatype' THEN '"død"'::jsonb
        WHEN 'vaerdi_tekst' THEN '"Opdigtet"'::jsonb
        WHEN 'date_raw' THEN '"12 Marts 1778"'::jsonb
        WHEN 'date_min' THEN '"1773-01-02"'::jsonb
        WHEN 'date_max' THEN 'null'::jsonb
        WHEN 'date_qualifier' THEN '"about"'::jsonb
        WHEN 'date_certainty' THEN '"uncertain"'::jsonb
        WHEN 'valgt_assertion_id' THEN to_jsonb(a_doed)
        WHEN 'citation_sources' THEN '[-4092]'::jsonb END),v_ok);
  END LOOP;
  PERFORM pg_temp.d409_fejl('manglende nøgle','PAASTAND_DRIFT','forventet','redaktion',a_foed,v_forv-'date_certainty',v_ok);
  PERFORM pg_temp.d409_fejl('ekstra nøgle','PAASTAND_DRIFT','forventet','redaktion',a_foed,v_forv||'{"id":1}',v_ok);
  PERFORM pg_temp.d409_fejl('forventet NULL','PAASTAND_DRIFT','forventet','redaktion',a_foed,NULL,v_ok);
  PERFORM pg_temp.d409_fejl('ukendt påstand','PAASTAND_DRIFT','maal','redaktion',-1,v_forv,v_ok);

  -- 3) Påstanden selv: ikke uforanderlig, to kilder, en citation uden kilde, ingen date_raw → drift (forventet passer).
  UPDATE public.assertion SET uforanderlig=false WHERE id=a_foed;
  PERFORM pg_temp.d409_fejl('ikke uforanderlig','PAASTAND_DRIFT','uforanderlig','redaktion',a_foed,
                            pg_temp.d409_forventet(a_foed),v_ok);
  UPDATE public.assertion SET uforanderlig=NULL WHERE id=a_foed;
  PERFORM pg_temp.d409_fejl('uforanderlig NULL','PAASTAND_DRIFT','uforanderlig','redaktion',a_foed,
                            pg_temp.d409_forventet(a_foed),v_ok);
  UPDATE public.assertion SET uforanderlig=true WHERE id=a_foed;
  INSERT INTO public.citation(assertion_id,source_id,citat_tekst,side) VALUES (a_foed,-4092,'d409','2');
  PERFORM pg_temp.d409_fejl('to kilder (forventet som i dag)','PAASTAND_DRIFT','kilde','redaktion',a_foed,
                            pg_temp.d409_forventet(a_foed),v_ok);
  PERFORM pg_temp.d409_fejl('to kilder (forventet én)','PAASTAND_DRIFT','forventet','redaktion',a_foed,v_forv,v_ok);
  DELETE FROM public.citation WHERE assertion_id=a_foed AND source_id=-4092;
  INSERT INTO public.citation(assertion_id,source_id,citat_tekst,side) VALUES (a_foed,NULL,'d409','3');
  PERFORM pg_temp.d409_fejl('citation uden kilde','PAASTAND_DRIFT','kilde','redaktion',a_foed,
                            pg_temp.d409_forventet(a_foed),v_ok);
  DELETE FROM public.citation WHERE assertion_id=a_foed AND source_id IS NULL;
  IF pg_temp.d409_forventet(a_foed) IS DISTINCT FROM v_forv THEN RAISE EXCEPTION 'D409_TEST_FIXTUR_GENDANNET'; END IF;
  PERFORM pg_temp.d409_fejl('ingen date_raw','PAASTAND_DRIFT','date_raw','redaktion',a_uden_raw,
                            pg_temp.d409_forventet(a_uden_raw),v_ok);

  -- 4) Faktatype og p_dato's form → PAASTAND_FAKTATYPE_UGYLDIG.
  PERFORM pg_temp.d409_fejl('forældrefamilie','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_ff,
                            pg_temp.d409_forventet(a_ff),'{"date_min":"1770-01-01","date_max":"1770-12-31","date_qualifier":null}');
  PERFORM pg_temp.d409_fejl('navn','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_navn,
                            pg_temp.d409_forventet(a_navn),'{"date_min":"1771-01-01","date_max":"1771-12-31","date_qualifier":null}');
  PERFORM pg_temp.d409_fejl('ekstra p_dato-nøgle','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            v_ok||'{"date_raw":"12 Marts 1773"}');
  PERFORM pg_temp.d409_fejl('manglende p_dato-nøgle','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            v_ok-'date_qualifier');
  PERFORM pg_temp.d409_fejl('min > max','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":"1773-03-13","date_max":"1773-03-12","date_qualifier":null}');
  PERFORM pg_temp.d409_fejl('begge grænser NULL','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_daab,
                            pg_temp.d409_forventet(a_daab),'{"date_min":null,"date_max":null,"date_qualifier":"about"}');
  PERFORM pg_temp.d409_fejl('ukendt kvalifikator','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":"1773-03-12","date_max":"1773-03-12","date_qualifier":"circa"}');
  PERFORM pg_temp.d409_fejl('exact er ikke parserens','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":"1773-03-12","date_max":"1773-03-12","date_qualifier":"exact"}');
  PERFORM pg_temp.d409_fejl('ugyldig dato','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":"1773-02-30","date_max":"1773-03-12","date_qualifier":null}');
  PERFORM pg_temp.d409_fejl('dato som tal','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":1773,"date_max":"1773-03-12","date_qualifier":null}');
  PERFORM pg_temp.d409_fejl('certainty certain','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                            v_ok||'{"date_certainty":"certain"}');
  PERFORM pg_temp.d409_fejl('p_dato som array','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,'[]');
  PERFORM pg_temp.d409_fejl('p_dato NULL','PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,NULL);
  -- Kun strenge ISO-datoer: specialværdier og korte former afvises i p_dato (form) og i p_forventet (drift), også
  -- når castet ville have givet en gyldig forfinelse ('1773-3-2') eller en dato ('epoch').
  FOREACH nogle IN ARRAY ARRAY['infinity','-infinity','epoch','1773-3-2'] LOOP
    PERFORM pg_temp.d409_fejl('p_dato.date_min '||nogle,'PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                              jsonb_build_object('date_min',nogle,'date_max','1773-03-12','date_qualifier',NULL));
    PERFORM pg_temp.d409_fejl('p_dato.date_max '||nogle,'PAASTAND_FAKTATYPE_UGYLDIG',NULL,'redaktion',a_foed,v_forv,
                              jsonb_build_object('date_min','1773-03-02','date_max',nogle,'date_qualifier',NULL));
    PERFORM pg_temp.d409_fejl('p_forventet.date_min '||nogle,'PAASTAND_DRIFT','forventet','redaktion',a_foed,
                              jsonb_set(v_forv,'{date_min}',to_jsonb(nogle)),v_ok);
    PERFORM pg_temp.d409_fejl('p_forventet.date_max '||nogle,'PAASTAND_DRIFT','forventet','redaktion',a_foed,
                              jsonb_set(v_forv,'{date_max}',to_jsonb(nogle)),v_ok);
  END LOOP;
  -- Samme dato i kort form i p_forventet er også drift (planen skriver altid ISO).
  PERFORM pg_temp.d409_fejl('p_forventet kort form af samme dato','PAASTAND_DRIFT','forventet','redaktion',a_foed,
                            jsonb_set(v_forv,'{date_min}','"1773-1-1"'),v_ok);

  -- 5) Uændret (alle fire kolonner ens, også med date_certainty udeladt = NULL).
  PERFORM pg_temp.d409_fejl('uændret','PAASTAND_VAERDI_UAENDRET',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":"1773-01-01","date_max":"1773-12-31","date_qualifier":null,"date_certainty":null}');
  PERFORM pg_temp.d409_fejl('uændret uden certainty','PAASTAND_VAERDI_UAENDRET',NULL,'redaktion',a_foed,v_forv,
                            '{"date_min":"1773-01-01","date_max":"1773-12-31","date_qualifier":null}');

  -- 6) Forfinelse: årsgrænser 1773 og en ny dag i 1774; en sat grænse, der bliver NULL; ens grænser med en anden
  --    kvalifikator end den gamle → PAASTAND_DATO_MODSIGER.
  PERFORM pg_temp.d409_fejl('ny dag uden for året','PAASTAND_DATO_MODSIGER',NULL,'redaktion',a_modsig,
                            pg_temp.d409_forventet(a_modsig),'{"date_min":"1774-02-03","date_max":"1774-02-03","date_qualifier":null}');
  PERFORM pg_temp.d409_fejl('ny dag før året','PAASTAND_DATO_MODSIGER',NULL,'redaktion',a_modsig,
                            pg_temp.d409_forventet(a_modsig),'{"date_min":"1772-12-31","date_max":"1773-02-03","date_qualifier":"between"}');
  PERFORM pg_temp.d409_fejl('gammel min sat, ny NULL','PAASTAND_DATO_MODSIGER',NULL,'redaktion',a_modsig,
                            pg_temp.d409_forventet(a_modsig),'{"date_min":null,"date_max":"1773-02-03","date_qualifier":"before"}');
  PERFORM pg_temp.d409_fejl('gammel max sat, ny NULL','PAASTAND_DATO_MODSIGER',NULL,'redaktion',a_aaben,
                            pg_temp.d409_forventet(a_aaben),'{"date_min":"1815-01-01","date_max":null,"date_qualifier":"after"}');
  PERFORM pg_temp.d409_fejl('ens grænser, anden kvalifikator','PAASTAND_DATO_MODSIGER',NULL,'redaktion',a_aaben,
                            pg_temp.d409_forventet(a_aaben),'{"date_min":null,"date_max":"1819-12-31","date_qualifier":"about"}');
  PERFORM pg_temp.d409_fejl('ens grænser, kvalifikator fjernet','PAASTAND_DATO_MODSIGER',NULL,'redaktion',a_aaben,
                            pg_temp.d409_forventet(a_aaben),'{"date_min":null,"date_max":"1819-12-31","date_qualifier":null}');

  -- 7) Gyldig rettelse på et personfaktum (fødsel): de fire kolonner sat, resten uændret, én journalrække.
  SELECT to_jsonb(c) INTO v_konk FROM public.conclusion c WHERE c.target_type='fact'
     AND c.target_id=(SELECT target_id FROM public.assertion WHERE id=a_foed);
  SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) INTO v_cache FROM public.person p WHERE p.id IN (-4091,-4092);
  r := pg_temp.d409_ret(a_foed,v_forv,v_ok||'{"date_certainty":"uncertain"}');
  IF (SELECT array_agg(n ORDER BY n) FROM jsonb_object_keys(r) n) IS DISTINCT FROM ARRAY['assertion_id','change_set_id']
     OR (r->>'assertion_id')::bigint<>a_foed THEN
    RAISE EXCEPTION 'D409_TEST_KVITTERING: %',r;
  END IF;
  v_cs := (r->>'change_set_id')::bigint;
  SELECT * INTO a FROM public.assertion WHERE id=a_foed;
  IF a.date_min<>'1773-03-12' OR a.date_max<>'1773-03-12' OR a.date_qualifier IS NOT NULL
     OR a.date_certainty IS DISTINCT FROM 'uncertain' OR a.date_raw<>'12 Marts 1773' OR a.vaerdi_tekst IS NOT NULL
     OR a.calendar<>'gregoriansk' OR a.uforanderlig IS NOT TRUE THEN
    RAISE EXCEPTION 'D409_TEST_PERSON: %',to_jsonb(a);
  END IF;
  IF (SELECT to_jsonb(c) FROM public.conclusion c WHERE c.id=(v_konk->>'id')::bigint) IS DISTINCT FROM v_konk THEN
    RAISE EXCEPTION 'D409_TEST_KONKLUSION_AENDRET';
  END IF;
  IF (SELECT count(*) FROM public.assertion WHERE target_type='fact' AND target_id=a.target_id)<>1 THEN
    RAISE EXCEPTION 'D409_TEST_NY_PAASTAND';
  END IF;
  IF (SELECT visning_foedt FROM public.person WHERE id=-4091) IS DISTINCT FROM '12 Marts 1773'
     OR (SELECT e->>'visning_foedt' FROM jsonb_array_elements(v_cache) e WHERE (e->>'id')::bigint=-4091)
          IS DISTINCT FROM '12 Marts 1773' THEN
    RAISE EXCEPTION 'D409_TEST_CACHE_FOEDT';
  END IF;
  SELECT count(*) INTO v_n FROM public.paastand_korrektion WHERE assertion_id=a_foed;
  SELECT * INTO k FROM public.paastand_korrektion WHERE assertion_id=a_foed;
  IF v_n<>1 OR k.grund<>'datolaesning-v1' OR k.interpretation_id IS NOT NULL OR k.change_set_id<>v_cs
     OR k.actor_id<>pg_temp.d409_uid('redaktion')::uuid
     OR k.foer<>'{"date_raw":"12 Marts 1773","date_min":"1773-01-01","date_max":"1773-12-31","date_qualifier":null,"date_certainty":null}'
     OR k.efter<>'{"date_raw":"12 Marts 1773","date_min":"1773-03-12","date_max":"1773-03-12","date_qualifier":null,"date_certainty":"uncertain"}' THEN
    RAISE EXCEPTION 'D409_TEST_JOURNAL: % %',v_n,to_jsonb(k);
  END IF;
  IF (SELECT operation FROM public.change_set WHERE id=v_cs)<>'red_ret_datolaesning'
     OR (SELECT summary FROM public.change_set WHERE id=v_cs)<>format('Paastand %s: datolaesning-v1',a_foed)
     OR (SELECT (subjekt_type,subjekt_id)::text FROM public.change_set WHERE id=v_cs)<>'(person,-4091)'
     OR NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.change_set_id=v_cs AND e.tabel='assertion') THEN
    RAISE EXCEPTION 'D409_TEST_AENDRINGSSAET: %',(SELECT to_jsonb(c) FROM public.change_set c WHERE c.id=v_cs);
  END IF;
  -- Samme påstand igen med den gamle forventning → drift; med den nye → uændret.
  PERFORM pg_temp.d409_fejl('gammel forventning','PAASTAND_DRIFT','forventet','redaktion',a_foed,v_forv,v_ok);
  PERFORM pg_temp.d409_fejl('igen','PAASTAND_VAERDI_UAENDRET',NULL,'redaktion',a_foed,pg_temp.d409_forventet(a_foed),
                            v_ok||'{"date_certainty":"uncertain"}');

  -- 8) Gyldig rettelse på et familiefaktum (vielse): ændringssættets emne er familien.
  r := pg_temp.d409_ret(a_vielse,pg_temp.d409_forventet(a_vielse),
                        '{"date_min":"1795-05-04","date_max":"1795-05-04","date_qualifier":null}');
  SELECT * INTO a FROM public.assertion WHERE id=a_vielse;
  IF a.date_min<>'1795-05-04' OR a.date_max<>'1795-05-04' OR a.date_qualifier IS NOT NULL OR a.date_raw<>'4 Maj 1795'
     OR (SELECT (subjekt_type,subjekt_id)::text FROM public.change_set WHERE id=(r->>'change_set_id')::bigint)
          <>'(family,-4091)'
     OR (SELECT count(*) FROM public.paastand_korrektion WHERE assertion_id=a_vielse AND grund='datolaesning-v1')<>1 THEN
    RAISE EXCEPTION 'D409_TEST_FAMILIE: % %',to_jsonb(a),r;
  END IF;

  -- 9) Gyldig rettelse på et titelfaktum: vaerdi_tekst bevares.
  r := pg_temp.d409_ret(a_titel,pg_temp.d409_forventet(a_titel),
                        '{"date_min":"1799-06-01","date_max":"1799-06-30","date_qualifier":"between"}');
  SELECT * INTO a FROM public.assertion WHERE id=a_titel;
  IF a.date_min<>'1799-06-01' OR a.date_max<>'1799-06-30' OR a.date_qualifier<>'between' OR a.date_raw<>'1799'
     OR a.vaerdi_tekst<>'Kammerjunker' THEN
    RAISE EXCEPTION 'D409_TEST_TITEL: %',to_jsonb(a);
  END IF;

  -- 10) Kun kvalifikatoren ændret (NULL → about, samme grænser) er en gyldig ændring; et åbent 'before' kan forfines
  --     til en dag inden for. To kald i samme aktive ændringssæt (som runbooken: begin_change_set først) deler sættet.
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub',pg_temp.d409_uid('redaktion'),true);
  v_cs := public.begin_change_set('d409-test','to kald i ét sæt','person',-4091);
  v_forv_doed := pg_temp.d409_forventet(a_doed);
  v_forv_begr := pg_temp.d409_forventet(a_begr);
  SET LOCAL ROLE authenticated;
  r := public.red_ret_datolaesning(a_doed,v_forv_doed,
                                   '{"date_min":"1790-01-01","date_max":"1790-12-31","date_qualifier":"about"}');
  r2 := public.red_ret_datolaesning(a_begr,v_forv_begr,
                                    '{"date_min":"1790-11-20","date_max":"1790-11-20","date_qualifier":null}');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('app.change_set_id','',true);
  IF (r->>'change_set_id')::bigint<>v_cs OR (r2->>'change_set_id')::bigint<>v_cs
     OR (SELECT count(*) FROM public.paastand_korrektion WHERE change_set_id=v_cs)<>2
     OR (SELECT date_qualifier FROM public.assertion WHERE id=a_doed)<>'about'
     OR (SELECT (date_min,date_max)::text FROM public.assertion WHERE id=a_doed)<>'(1790-01-01,1790-12-31)'
     OR (SELECT (date_min,date_max,date_qualifier)::text FROM public.assertion WHERE id=a_begr)
          <>'(1790-11-20,1790-11-20,)' THEN
    RAISE EXCEPTION 'D409_TEST_SAMME_SAET: % % %',v_cs,r,r2;
  END IF;

  -- 11) Efterkontrollen: ændrer noget date_raw under skrivningen, afvises rettelsen (PAASTAND_BINDING_BRYDES).
  CREATE FUNCTION pg_temp.d409_sabotage() RETURNS trigger LANGUAGE plpgsql AS $t$
  BEGIN NEW.date_raw := NEW.date_raw||' (rettet)'; RETURN NEW; END $t$;
  EXECUTE format('CREATE TRIGGER d409_sabotage BEFORE UPDATE ON public.assertion FOR EACH ROW WHEN (NEW.id=%s) '
                 'EXECUTE FUNCTION pg_temp.d409_sabotage()',a_vagt);
  PERFORM pg_temp.d409_fejl('date_raw ændret under skrivning','PAASTAND_BINDING_BRYDES',NULL,'redaktion',a_vagt,
                            pg_temp.d409_forventet(a_vagt),'{"date_min":"1830-06-08","date_max":"1830-06-08","date_qualifier":null}');
  DROP TRIGGER d409_sabotage ON public.assertion;

  -- 12) Fortryd: red_fortryd_change_set giver de gamle værdier og visningscachen tilbage; journalrækken står og vises
  --     som fortrudt i red_paastand_historik.
  FOR h IN SELECT DISTINCT change_set_id AS cs FROM public.paastand_korrektion
            WHERE assertion_id IN (a_foed,a_vielse,a_titel,a_doed,a_begr) ORDER BY 1 DESC LOOP
    PERFORM set_config('app.change_set_id','',true);
    PERFORM set_config('request.jwt.claim.sub',pg_temp.d409_uid('redaktion'),true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(h.cs);
    RESET ROLE;
    PERFORM set_config('request.jwt.claim.sub','',true);
    PERFORM set_config('app.change_set_id','',true);
  END LOOP;
  SELECT * INTO a FROM public.assertion WHERE id=a_foed;
  IF a.date_min<>'1773-01-01' OR a.date_max<>'1773-12-31' OR a.date_qualifier IS NOT NULL OR a.date_certainty IS NOT NULL
     OR pg_temp.d409_forventet(a_foed) IS DISTINCT FROM v_forv THEN
    RAISE EXCEPTION 'D409_TEST_FORTRYD_PERSON: %',to_jsonb(a);
  END IF;
  IF (SELECT (date_min,date_max,date_qualifier)::text FROM public.assertion WHERE id=a_vielse)<>'(,,)'
     OR (SELECT (date_min,date_max,date_qualifier)::text FROM public.assertion WHERE id=a_titel)<>'(1799-01-01,1799-12-31,)'
     OR (SELECT (date_min,date_max,date_qualifier)::text FROM public.assertion WHERE id=a_doed)<>'(1790-01-01,1790-12-31,)'
     OR (SELECT (date_min,date_max,date_qualifier)::text FROM public.assertion WHERE id=a_begr)<>'(,1790-12-31,before)' THEN
    RAISE EXCEPTION 'D409_TEST_FORTRYD_OEVRIGE';
  END IF;
  IF (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.person p WHERE p.id IN (-4091,-4092)) IS DISTINCT FROM v_cache THEN
    RAISE EXCEPTION 'D409_TEST_FORTRYD_CACHE';
  END IF;
  IF (SELECT count(*) FROM public.paastand_korrektion WHERE grund='datolaesning-v1')<>5 THEN
    RAISE EXCEPTION 'D409_TEST_JOURNAL_FORSVANDT';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',pg_temp.d409_uid('redaktion'),true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n FROM public.red_paastand_historik(a_foed) x
   WHERE x.grund='datolaesning-v1' AND x.fortrudt AND x.korrektion_id=k.id;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  IF v_n<>1 THEN RAISE EXCEPTION 'D409_TEST_HISTORIK: %',v_n; END IF;
  -- Efter fortrydelsen kan samme rettelse skrives igen med den oprindelige forventning.
  r := pg_temp.d409_ret(a_foed,v_forv,v_ok);
  IF (SELECT count(*) FROM public.paastand_korrektion WHERE assertion_id=a_foed)<>2 THEN
    RAISE EXCEPTION 'D409_TEST_IGEN_EFTER_FORTRYD';
  END IF;
END
$d409$;

-- 13) Visningscachen: regen_person_floruit læser date_min/date_max (ikke fødsel/død; vielser i offentlige familier),
--     så for personer uden livsdatoer flytter rettelsen visning_floruit, og fortrydelsen flytter den tilbage.
INSERT INTO public.person(id,levende,privat,status) VALUES (-4093,false,false,'d409'),(-4094,false,false,'d409');
INSERT INTO public.family(id,type) VALUES (-4092,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-4092,-4093,'partner'),(-4092,-4094,'partner');
DO $d409_floruit$
DECLARE a_titel bigint; a_vielse bigint; r jsonb; v_forv jsonb; v_cs bigint;
BEGIN
  a_titel := pg_temp.d409_fakta('person',-4093,'titel','1801','1801-01-01','1801-12-31',NULL,ARRAY[-4091::bigint],'Hofjunker');
  a_vielse := pg_temp.d409_fakta('family',-4092,'vielse','3 Febr 1805',NULL,NULL,NULL,ARRAY[-4091::bigint]);
  IF (SELECT visning_floruit FROM public.person WHERE id=-4093) IS DISTINCT FROM '1801'
     OR (SELECT visning_floruit FROM public.person WHERE id=-4094) IS NOT NULL THEN
    RAISE EXCEPTION 'D409_TEST_FLORUIT_FOER: % %',(SELECT visning_floruit FROM public.person WHERE id=-4093),
      (SELECT visning_floruit FROM public.person WHERE id=-4094);
  END IF;
  r := pg_temp.d409_ret(a_vielse,pg_temp.d409_forventet(a_vielse),
                        '{"date_min":"1805-02-03","date_max":"1805-02-03","date_qualifier":null}');
  v_cs := (r->>'change_set_id')::bigint;
  IF (SELECT visning_floruit FROM public.person WHERE id=-4093) IS DISTINCT FROM '1801–1805'
     OR (SELECT visning_floruit FROM public.person WHERE id=-4094) IS DISTINCT FROM '1805' THEN
    RAISE EXCEPTION 'D409_TEST_FLORUIT_EFTER: % %',(SELECT visning_floruit FROM public.person WHERE id=-4093),
      (SELECT visning_floruit FROM public.person WHERE id=-4094);
  END IF;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub',pg_temp.d409_uid('redaktion'),true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_fortryd_change_set(v_cs);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('app.change_set_id','',true);
  IF (SELECT visning_floruit FROM public.person WHERE id=-4093) IS DISTINCT FROM '1801'
     OR (SELECT visning_floruit FROM public.person WHERE id=-4094) IS NOT NULL THEN
    RAISE EXCEPTION 'D409_TEST_FLORUIT_FORTRYD: % %',(SELECT visning_floruit FROM public.person WHERE id=-4093),
      (SELECT visning_floruit FROM public.person WHERE id=-4094);
  END IF;
END
$d409_floruit$;

ROLLBACK;
\echo 'OK test-dato-409'
