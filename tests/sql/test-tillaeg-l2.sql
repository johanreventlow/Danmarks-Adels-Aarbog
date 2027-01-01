-- Værdiformen tekst_dato og de fire regler (#883, docs/superpowers/plans/2026-12-31-7b-l2-skriver.md, opgave 1, blokken tillaeg-l2). Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-tillaeg-l2.sql
-- tekst_dato: bogens ord står i assertion.vaerdi_tekst, de læste grænser i date_min/date_max, og date_raw er altid NULL.
-- Seks grupper; hver skriver »OK <gruppe>«, og filen slutter med »OK tillaeg-l2 (6)«:
--   l2_regler     de fire regler, CHECK'en, de to kontroller af prædikatet og viewet over de regler, redaktøren kan rette efter
--   l2_vaerdi     værdisammenligningen direkte
--   l2_validator  validatoren for hver af de fire regler, med ét brud ad gangen
--   l2_redaktoer  redaktørens batchvej afviser tekst_dato, og de øvrige regler går igennem som før
--   l2_laesere    enkeltopslaget og public_person_facts er enige, før og efter ét brud ad gangen
--   l2_rettelse   bogens påstand af formen rettes ikke, hverken efter et forslag eller som læsefejl; alt andet kan rettes som før
-- Alle navne og steder er opdigtede. Én transaktion, der rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL client_min_messages=warning;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/person-facts.sql
CREATE TEMP TABLE tl2_ok(gruppe text PRIMARY KEY) ON COMMIT DROP;
CREATE TEMP TABLE tl2_data(navn text PRIMARY KEY, j jsonb) ON COMMIT DROP;

CREATE FUNCTION pg_temp.tl2_tjek(p_navn text,p_ok boolean,p_detalje text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TILLAEG_L2_FAILED: %',p_navn USING DETAIL=coalesce(p_detalje,''); END IF;
END $$;
-- p_sql køres i en delransaktion, der altid rulles tilbage; svaret er p_spoerg bagefter, eller fejlen. Med p_raa går rettelsen uden om triggerne.
CREATE FUNCTION pg_temp.tl2_efter(p_sql text,p_spoerg text,p_raa boolean DEFAULT false) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; n bigint;
BEGIN
  BEGIN
    IF p_raa THEN SET LOCAL session_replication_role=replica; END IF;
    EXECUTE p_sql;
    GET DIAGNOSTICS n=ROW_COUNT;
    IF p_raa AND n=0 THEN RAISE EXCEPTION 'prøven ramte ingen rækker: %',p_sql; END IF;
    EXECUTE p_spoerg INTO v;
    RAISE EXCEPTION 'TL2_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'TL2_RULLET_TILBAGE' THEN v:='fejl: '||SQLERRM; END IF;
  END;
  RETURN coalesce(v,'NULL');
END $$;

-- ===== l2_regler =====
CREATE FUNCTION pg_temp.tl2_raekke(p_noegle text,p_praedikat text,p_slags text,p_type text,p_vaerdi text,p_form text) RETURNS text LANGUAGE sql AS $$
  SELECT format('INSERT INTO private.interpretation_promotion_rule(rule_key,rule_version,predicate,interpretation_kind,target_type,expected_fact_type,'
    'value_kind,status,rule_mode) VALUES (%L,99,%L,%L,''assertion'',%L,%L,''active'',%L)',p_noegle,p_praedikat,p_slags,p_type,p_vaerdi,p_form)
$$;
DO $regler$
DECLARE r record; v text; c_brud constant text:='fejl: new row for relation "interpretation_promotion_rule" violates check constraint "interpretation_promotion_rule_mode_check"';
BEGIN
  SELECT string_agg(concat_ws('|',rule_key,rule_version,predicate,interpretation_kind,target_type,expected_fact_type,value_kind,
           requires_persona_identity,requires_principal_placement,bulk_eligible,status,rule_mode),E'\n' ORDER BY rule_key COLLATE "C") INTO v
    FROM private.interpretation_promotion_rule WHERE rule_key IN ('person-floruit-v1','person-baptism-v1','person-burial-v1','person-decoration-v1');
  PERFORM pg_temp.tl2_tjek('de fire regelrækker',v=
    E'person-baptism-v1|1|person.baptism|property|assertion|dåb|tekst_dato|t|f|f|active|text_assertion\n'
    'person-burial-v1|1|person.burial|property|assertion|begravelse|tekst_dato|t|f|f|active|text_assertion\n'
    'person-decoration-v1|1|person.decoration|property|assertion|dekoration|text|t|f|t|active|text_assertion\n'
    'person-floruit-v1|1|person.floruit|property|assertion|floruit|tekst_dato|t|f|f|active|text_assertion',v);
  -- CHECK'en: hver faktatype har sin form.
  FOR r IN SELECT * FROM (VALUES
    ('floruit som tekst med dato','person.floruit','property','floruit','tekst_dato','text_assertion',true),
    ('dåb som tekst med dato','person.baptism','property','dåb','tekst_dato','text_assertion',true),
    ('begravelse som tekst med dato','person.burial','property','begravelse','tekst_dato','text_assertion',true),
    ('dekoration som tekst','person.decoration','property','dekoration','text','text_assertion',true),
    ('floruit som tekst','person.floruit','property','floruit','text','text_assertion',false),
    ('dåb som dato','person.baptism','property','dåb','date_raw','text_assertion',false),
    ('dekoration som tekst med dato','person.decoration','property','dekoration','tekst_dato','text_assertion',false),
    ('fødsel som tekst med dato','person.birth','property','fødsel','tekst_dato','text_assertion',false),
    ('tekst med dato uden faktatype','person.floruit','property',NULL,'tekst_dato','text_assertion',false),
    ('tekst med dato som familiehændelse','person.floruit','event','vielse','tekst_dato','family_event',false),
    ('tekst med dato som relation','person.floruit','relation',NULL,'tekst_dato','structural_family',false)) x(navn,p,s,t,v,f,ok) LOOP
    v:=pg_temp.tl2_efter(pg_temp.tl2_raekke('tl2-regel',r.p,r.s,r.t,r.v,r.f),'SELECT ''godtaget''',true);
    IF r.ok AND v<>'godtaget' THEN RAISE EXCEPTION 'TILLAEG_L2_FAILED: CHECK: %',r.navn USING DETAIL=v; END IF;
    PERFORM pg_temp.tl2_tjek('CHECK: '||r.navn,v=CASE WHEN r.ok THEN 'godtaget' ELSE c_brud END,v);
  END LOOP;
  -- tekst_dato findes kun hos reglen: prædikatet har stadig date_raw. Prøves i triggeren og i add_interpretation_promotion_rule_version.
  FOR r IN SELECT * FROM (VALUES
    ('tekst med dato for et datoprædikat','person-floruit-v1','person.floruit','property','floruit','tekst_dato','text_assertion','godtaget'),
    ('tekst med dato for et tekstprædikat','person-decoration-v1','person.decoration','property','floruit','tekst_dato','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('tekst med dato for en hændelse','event-marriage-v1','event.marriage','event','floruit','tekst_dato','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('tekst med dato for en relation','relation-marriage-v1','relation.marriage','relation','floruit','tekst_dato','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('tekst med dato i en familieregel','person-floruit-v1','person.floruit','property','floruit','tekst_dato','family_event','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('tekst for et datoprædikat','person-floruit-v1','person.floruit','property','floruit','text','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH')) x(navn,noegle,p,s,t,v,f,vil) LOOP
    v:=pg_temp.tl2_efter(pg_temp.tl2_raekke(r.noegle,r.p,r.s,r.t,r.v,r.f),'SELECT ''godtaget''');
    PERFORM pg_temp.tl2_tjek('triggeren: '||r.navn,v=r.vil,v);
    v:=pg_temp.tl2_efter('SELECT 1',format('SELECT ''godtaget'' FROM private.add_interpretation_promotion_rule_version(%L,%L,%L,''assertion'',%L,%L,true,false,false,''active'',%L)',
      r.noegle,r.p,r.s,r.t,r.v,r.f),true);
    PERFORM pg_temp.tl2_tjek('add_interpretation_promotion_rule_version: '||r.navn,v=r.vil,v);
  END LOOP;
  -- Viewet bestemmer, hvilke faktatyper redaktørens rettelse kan skrive i. Den kender kun formerne text og date_raw.
  SELECT string_agg(expected_fact_type,',' ORDER BY expected_fact_type COLLATE "C") INTO v FROM private.interpretation_predicate_promotable
   WHERE predicate IN ('person.floruit','person.baptism','person.burial','person.decoration');
  PERFORM pg_temp.tl2_tjek('viewet har dekoration og ingen af de tre',v='dekoration',v);
  INSERT INTO tl2_ok VALUES ('l2_regler');
END $regler$;
\echo 'OK l2_regler'

-- ===== l2_vaerdi =====
DO $vaerdi$
DECLARE r record; v boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('samme ord','"nævnes 1612-31"'::jsonb,'nævnes 1612-31',NULL,true),
    ('store bogstaver og mellemrum','"nævnes i Ørum"'::jsonb,'  NÆVNES I ØRUM ',NULL,true),
    ('sammensat og opløst accent','"Andr\u00e9"'::jsonb,U&'Andre\0301',NULL,true),
    ('andre ord','"nævnes 1612-31"'::jsonb,'nævnes 1612-32',NULL,false),
    ('ingen ord i påstanden','"nævnes 1612"'::jsonb,NULL,NULL,false),
    ('tomme ord begge steder','""'::jsonb,'',NULL,false),
    ('kun tegnsætning','"-."'::jsonb,'-.',NULL,false),
    ('ingen værdi og ingen ord',NULL::jsonb,NULL,NULL,false),
    ('værdien null og ingen ord','null'::jsonb,NULL,NULL,false),
    ('værdien er et tal','1701'::jsonb,'1701',NULL,false),
    ('værdien er et objekt','{"raw":"1701"}'::jsonb,'{"raw": "1701"}',NULL,false),
    ('datofelt sat','"nævnes 1612"'::jsonb,'nævnes 1612','1612',false),
    ('datofelt med ordene','"nævnes 1612"'::jsonb,'nævnes 1612','nævnes 1612',false),
    ('tomt datofelt','"nævnes 1612"'::jsonb,'nævnes 1612','',false)) x(navn,i,t,d,vil) LOOP
    v:=private.binding_value_matches('tekst_dato',r.i,r.t,r.d);
    -- IS TRUE/FALSE og ikke IS NOT DISTINCT FROM alene: NULL ville slippe gennem validatorens NOT.
    PERFORM pg_temp.tl2_tjek('værdien: '||r.navn,v IS NOT DISTINCT FROM r.vil,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  PERFORM pg_temp.tl2_tjek('de gamle former',private.binding_value_matches('text','"a"','A','1700') AND private.binding_value_matches('date_raw','"1700"','a','1700')
    AND NOT private.binding_value_matches('ukendt','"a"','a',NULL));
  INSERT INTO tl2_ok VALUES ('l2_vaerdi');
END $vaerdi$;
\echo 'OK l2_vaerdi'

-- ===== fixtur: en person med en udgivet bogpost, og ét faktum pr. regel =====
CREATE FUNCTION pg_temp.tl2_fakta(p_faktatype text,p_praedikat text,p_ord text,p_min date,p_max date,p_actor uuid,p_m jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_person bigint:=(p_m->>'person')::bigint; v_fact bigint; v_ass bigint; v_int uuid:=gen_random_uuid(); v_key uuid:=gen_random_uuid();
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v_person,p_faktatype) RETURNING id INTO v_fact;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_min,date_max,calendar,uforanderlig)
    VALUES ('fact',v_fact,p_ord,p_min,p_max,'gregoriansk',true) RETURNING id INTO v_ass;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,v_ass,'afklaret');
  INSERT INTO public.citation(assertion_id,source_id,side) VALUES (v_ass,(p_m->>'source')::bigint,'10');
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,
      confidence,status,method,extraction_run_id)
    VALUES (v_int,v_key,1,(p_m->>'source')::bigint,(p_m#>>'{post,principal}')::uuid,'property',p_praedikat,to_jsonb(p_ord),'1.0','source_statement',1,'proposed','fixture',
      (p_m#>>'{src,run}')::uuid);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_int,(p_m#>>'{post,clauses,0}')::uuid,'supporting',1);
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  PERFORM set_config('app.change_set_id','',true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_decide_interpretation(v_int,1,'accepted','{"basis":"tl2"}');
  RESET ROLE;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  SELECT ic.id INTO v_int FROM private.interpretation_current ic WHERE ic.interpretation_key=v_key;
  RETURN jsonb_build_object('fact',v_fact,'assertion',v_ass,'interpretation',v_int,'faktatype',p_faktatype,
    'items',jsonb_build_array(jsonb_build_object('interpretation_id',v_int,'target_type','assertion','target_id',v_ass)));
END $$;
DO $fixtur$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000883c2d1'; m jsonb; r record;
BEGIN
  m:=pg_temp.fpf_bound(-88401,v_actor);
  INSERT INTO tl2_data VALUES ('faelles',m||jsonb_build_object('actor',v_actor));
  FOR r IN SELECT * FROM (VALUES
    ('floruit','floruit','person.floruit','nævnes 1612-31 i Lilleby',date '1612-01-01',date '1631-12-31'),
    ('dåb','dåb','person.baptism','døbt 3. maj 1601 i Lilleby',date '1601-05-03',date '1601-05-03'),
    ('begravelse','begravelse','person.burial','begr. i Storeby kirke 1670',date '1670-01-01',date '1670-12-31'),
    ('dekoration','dekoration','person.decoration','Ridder af den opdigtede Stjerne',NULL::date,NULL::date),
    ('erhverv','erhverv','person.occupation','Møller i Lilleby',NULL::date,NULL::date)) x(navn,type,p,ord,dmin,dmax) LOOP
    INSERT INTO tl2_data VALUES (r.navn,pg_temp.tl2_fakta(r.type,r.p,r.ord,r.dmin,r.dmax,v_actor,m));
  END LOOP;
END $fixtur$;
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;

-- Validatorens svar for et item, kaldt som ejer: »eligible« eller reason_code.
CREATE FUNCTION pg_temp.tl2_svar(p_items jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(CASE WHEN v.eligible IS TRUE THEN 'eligible' ELSE coalesce(v.reason_code,'uden grund') END,',' ORDER BY v.item_ordinal),'intet')
    FROM private.validate_interpretation_promotion_items(p_items) v
$$;
-- Bruddene: @a er påstanden, @i fortolkningen. binder: om ordene stadig binder.
CREATE TEMP TABLE tl2_brud(n serial, navn text, sql text, binder boolean) ON COMMIT DROP;
INSERT INTO tl2_brud(navn,sql,binder) VALUES
  ('rigtige ord','SELECT 1',true),
  ('store bogstaver og mellemrum','UPDATE public.assertion SET vaerdi_tekst='' ''||upper(vaerdi_tekst)||'' '' WHERE id=@a',true),
  -- Serveren prøver kun formen: grænserne regnes og kontrolleres, hvor pakken bygges.
  ('andre grænser','UPDATE public.assertion SET date_min=date ''1500-01-01'',date_max=date ''1501-01-01'' WHERE id=@a',true),
  ('andre ord','UPDATE public.assertion SET vaerdi_tekst=vaerdi_tekst||'' og i Storeby'' WHERE id=@a',false),
  ('ingen ord','UPDATE public.assertion SET vaerdi_tekst=NULL WHERE id=@a',false),
  ('tomme ord begge steder','WITH a AS (UPDATE public.assertion SET vaerdi_tekst='''' WHERE id=@a) UPDATE private.interpretation SET value=''""'' WHERE id=@i',false),
  ('datofelt sat','UPDATE public.assertion SET date_raw=''1612'' WHERE id=@a',false),
  ('datofelt med ordene','UPDATE public.assertion SET date_raw=vaerdi_tekst WHERE id=@a',false),
  ('tomt datofelt','UPDATE public.assertion SET date_raw='''' WHERE id=@a',false);
CREATE FUNCTION pg_temp.tl2_brudsql(p_sql text,p_d jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT replace(replace(p_sql,'@a',p_d->>'assertion'),'@i',quote_literal(p_d->>'interpretation'))
$$;

-- ===== l2_validator =====
DO $validator$
DECLARE r record; b record; d jsonb; v text; vil text;
BEGIN
  FOR r IN SELECT x.navn,x.j FROM tl2_data x WHERE x.navn IN ('floruit','dåb','begravelse') ORDER BY x.navn LOOP
    FOR b IN SELECT * FROM tl2_brud ORDER BY n LOOP
      vil:=CASE WHEN b.binder THEN 'eligible' ELSE 'EVIDENCE_PROMOTION_VALUE_MISMATCH' END;
      v:=pg_temp.tl2_efter(pg_temp.tl2_brudsql(b.sql,r.j),format('SELECT pg_temp.tl2_svar(%L)',r.j->'items'),b.sql<>'SELECT 1');
      PERFORM pg_temp.tl2_tjek('validator: '||b.navn,v=vil,format('%s: fik %s, forventede %s',r.navn,v,vil));
    END LOOP;
    v:=pg_temp.tl2_efter(format('UPDATE public.fact SET faktatype=''erhverv'' WHERE id=%s',r.j->>'fact'),format('SELECT pg_temp.tl2_svar(%L)',r.j->'items'),true);
    PERFORM pg_temp.tl2_tjek('validator: en anden faktatype',v='EVIDENCE_PROMOTION_FACT_TYPE_MISMATCH',r.navn||': '||v);
  END LOOP;
  -- Dekoration er en almindelig tekst: datofeltet indgår ikke, som for et erhverv.
  d:=(SELECT x.j FROM tl2_data x WHERE x.navn='dekoration');
  PERFORM pg_temp.tl2_tjek('validator: dekoration',pg_temp.tl2_svar(d->'items')='eligible',pg_temp.tl2_svar(d->'items'));
  v:=pg_temp.tl2_efter(format('UPDATE public.assertion SET vaerdi_tekst=''Kommandør'' WHERE id=%s',d->>'assertion'),format('SELECT pg_temp.tl2_svar(%L)',d->'items'),true);
  PERFORM pg_temp.tl2_tjek('validator: dekoration med andre ord',v='EVIDENCE_PROMOTION_VALUE_MISMATCH',v);
  INSERT INTO tl2_ok VALUES ('l2_validator');
END $validator$;
\echo 'OK l2_validator'

-- ===== l2_redaktoer =====
CREATE FUNCTION pg_temp.tl2_preview(p_items jsonb,p_actor uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  SET LOCAL ROLE authenticated;
  v:=public.red_preview_interpretation_promotions(p_items);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  RETURN v;
END $$;
-- Redaktørens hele vej: preview og derefter promote. Svaret er »bundet« eller fejlens tekst.
CREATE FUNCTION pg_temp.tl2_promote(p_items jsonb,p_actor uuid) RETURNS text LANGUAGE plpgsql AS $$
DECLARE pv jsonb; v text:='bundet';
BEGIN
  pv:=pg_temp.tl2_preview(p_items,p_actor);
  BEGIN
    PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
    PERFORM set_config('app.change_set_id','',true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_promote_interpretations_batch(p_items,pv->>'preview_hash');
    RESET ROLE;
  EXCEPTION WHEN OTHERS THEN v:=SQLERRM;
  END;
  RESET ROLE;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  RETURN v;
END $$;
DO $redaktoer$
DECLARE r record; v jsonb; s text; n bigint; a uuid:=(SELECT (x.j->>'actor')::uuid FROM tl2_data x WHERE x.navn='faelles');
  d jsonb:=(SELECT x.j FROM tl2_data x WHERE x.navn='dekoration'); e jsonb:=(SELECT x.j FROM tl2_data x WHERE x.navn='erhverv');
  f jsonb:=(SELECT x.j FROM tl2_data x WHERE x.navn='floruit');
BEGIN
  SELECT count(*) INTO n FROM private.interpretation_promotion;
  FOR r IN SELECT x.navn,x.j FROM tl2_data x WHERE x.navn IN ('floruit','dåb','begravelse') ORDER BY x.navn LOOP
    v:=pg_temp.tl2_preview(r.j->'items',a)->'items'->0;
    PERFORM pg_temp.tl2_tjek('preview afviser tekst med dato',v->>'eligible'='false' AND v->>'reason_code'='EVIDENCE_PROMOTION_TEXT_DATE_WRITER',r.navn||': '||v::text);
    s:=pg_temp.tl2_promote(r.j->'items',a);
    PERFORM pg_temp.tl2_tjek('promote afviser tekst med dato',s='EVIDENCE_PROMOTION_TEXT_DATE_WRITER',r.navn||': '||s);
  END LOOP;
  -- En anden grund til et nej bliver stående.
  s:=pg_temp.tl2_efter(format('UPDATE public.assertion SET vaerdi_tekst=''noget andet'' WHERE id=%s',f->>'assertion'),
       format('SELECT pg_temp.tl2_preview(%L,%L)#>>''{items,0,reason_code}''',f->'items',a),true);
  PERFORM pg_temp.tl2_tjek('preview beholder en tidligere grund',s='EVIDENCE_PROMOTION_VALUE_MISMATCH',s);
  -- Skriveren kalder validatoren og skal stadig få ja.
  PERFORM pg_temp.tl2_tjek('validatoren siger ja til skriveren',pg_temp.tl2_svar(f->'items')='eligible');
  -- En samling med én tekst_dato skriver ingenting. Reglens bulk_eligible er falsk, og den grund kommer først.
  s:=pg_temp.tl2_promote((d->'items')||(f->'items'),a);
  PERFORM pg_temp.tl2_tjek('en blandet samling afvises',s='EVIDENCE_PROMOTION_BULK_NOT_ELIGIBLE' AND n=(SELECT count(*) FROM private.interpretation_promotion),s);
  -- De øvrige: previewet er validatorens svar, felt for felt, og de bindes.
  FOR r IN SELECT x.navn,x.j FROM tl2_data x WHERE x.navn IN ('dekoration','erhverv') ORDER BY x.navn LOOP
    v:=pg_temp.tl2_preview(r.j->'items',a)->'items';
    PERFORM pg_temp.tl2_tjek('previewet er validatorens svar',v=(SELECT jsonb_agg(to_jsonb(q)-'item_ordinal' ORDER BY q.item_ordinal)
        FROM private.validate_interpretation_promotion_items(r.j->'items') q),r.navn||': '||v::text);
    s:=pg_temp.tl2_promote(r.j->'items',a);
    PERFORM pg_temp.tl2_tjek('redaktøren binder',s='bundet' AND private.assertion_binding_current(
        (SELECT p.id FROM private.interpretation_promotion p WHERE p.target_type='assertion' AND p.target_id=(r.j->>'assertion')::bigint)),r.navn||': '||s);
  END LOOP;
  INSERT INTO tl2_ok VALUES ('l2_redaktoer');
END $redaktoer$;
\echo 'OK l2_redaktoer'

-- ===== l2_laesere =====
-- Binder de tre som skriveren vil gøre det: direkte, uden om redaktørens batchvej.
DO $bind$
DECLARE r record; v uuid; a uuid:=(SELECT (x.j->>'actor')::uuid FROM tl2_data x WHERE x.navn='faelles');
BEGIN
  FOR r IN SELECT x.navn,x.j,CASE x.navn WHEN 'floruit' THEN 'person-floruit-v1' WHEN 'dåb' THEN 'person-baptism-v1' ELSE 'person-burial-v1' END AS regel
             FROM tl2_data x WHERE x.navn IN ('floruit','dåb','begravelse') LOOP
    INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
      VALUES ((r.j->>'interpretation')::uuid,r.regel,1,'assertion',(r.j->>'assertion')::bigint,'{"fixture":"tl2"}',a,'fixture') RETURNING id INTO v;
    UPDATE tl2_data SET j=j||jsonb_build_object('promotion',v) WHERE navn=r.navn;
  END LOOP;
  UPDATE tl2_data x SET j=x.j||jsonb_build_object('promotion',p.id) FROM private.interpretation_promotion p
   WHERE x.navn IN ('dekoration','erhverv') AND p.target_type='assertion' AND p.target_id=(x.j->>'assertion')::bigint;
END $bind$;
-- »enkeltopslaget/læseren«: gælder bindingen, og får en gæst henvisningen til bogposten på netop den påstand?
CREATE FUNCTION pg_temp.tl2_begge(p_d jsonb,p_person bigint) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_enkelt boolean; v_laeser text; v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
BEGIN
  v_enkelt:=private.assertion_binding_current((p_d->>'promotion')::uuid);
  PERFORM set_config('request.jwt.claim.sub','',true);
  SELECT string_agg((r.record_ref IS NOT NULL)::text,',') INTO v_laeser FROM public.public_person_facts(ARRAY[p_person]) r
   WHERE r.assertion_id=(p_d->>'assertion')::bigint;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v_enkelt::text||'/'||coalesce(v_laeser,'ingen række');
END $$;
DO $laesere$
DECLARE r record; b record; v text; vil text; p bigint:=(SELECT (x.j->>'person')::bigint FROM tl2_data x WHERE x.navn='faelles');
BEGIN
  FOR r IN SELECT x.navn,x.j FROM tl2_data x WHERE x.navn IN ('floruit','dåb','begravelse') ORDER BY x.navn LOOP
    FOR b IN SELECT * FROM tl2_brud ORDER BY n LOOP
      vil:=CASE WHEN b.binder THEN 'true/true' ELSE 'false/false' END;
      v:=pg_temp.tl2_efter(pg_temp.tl2_brudsql(b.sql,r.j),format('SELECT pg_temp.tl2_begge(%L,%s)',r.j,p),b.sql<>'SELECT 1');
      PERFORM pg_temp.tl2_tjek('læserne: '||b.navn,v=vil,format('%s: fik %s, forventede %s',r.navn,v,vil));
    END LOOP;
  END LOOP;
  FOR r IN SELECT x.navn,x.j FROM tl2_data x WHERE x.navn IN ('dekoration','erhverv') ORDER BY x.navn LOOP
    v:=pg_temp.tl2_begge(r.j,p);
    PERFORM pg_temp.tl2_tjek('læserne: tekst',v='true/true',r.navn||': '||v);
  END LOOP;
  INSERT INTO tl2_ok VALUES ('l2_laesere');
END $laesere$;
\echo 'OK l2_laesere'

-- ===== l2_rettelse =====
-- En rettelse af ordene ville lade de læste grænser stå og beskrive andre ord. Derfor afvises bogens påstand af formen udtrykkeligt i begge funktioner,
-- også når forslaget har fået en ny version, og bindingen ikke længere gælder.
CREATE FUNCTION pg_temp.tl2_forventet(p_a bigint) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'valgt_assertion_id',c.valgt_assertion_id,
      'citation_sources',(SELECT coalesce(jsonb_agg(DISTINCT x.source_id) FILTER (WHERE x.source_id IS NOT NULL),'[]') FROM public.citation x WHERE x.assertion_id=a.id))
    FROM public.assertion a JOIN public.fact f ON f.id=a.target_id LEFT JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id WHERE a.id=p_a
$$;
-- Hele kaldet som redaktør. Forslaget er altid det gældende.
CREATE FUNCTION pg_temp.tl2_ret(p_vej text,p_d jsonb,p_ny jsonb DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
DECLARE a bigint:=(p_d->>'assertion')::bigint; v_forv jsonb:=pg_temp.tl2_forventet(a); v_int uuid;
BEGIN
  SELECT c.id INTO v_int FROM private.interpretation i JOIN private.interpretation_current c USING (interpretation_key) WHERE i.id=(p_d->>'interpretation')::uuid;
  PERFORM set_config('session_replication_role','origin',true);
  SET LOCAL ROLE authenticated;
  IF p_vej='forslag' THEN PERFORM public.red_ret_paastand(a,v_forv,'bogen_har_ret',v_int,coalesce(p_ny,'{"date_min":null,"date_max":null,"date_qualifier":null}'));
  ELSIF p_vej='tekst' THEN PERFORM public.red_ret_paastand(a,v_forv,'bogen_har_ret',v_int);
  ELSE PERFORM public.red_ret_ocr_paastand(a,v_forv,p_ny); END IF;
  RESET ROLE;
  RETURN (SELECT concat_ws('|',x.vaerdi_tekst,x.date_raw,x.date_min,x.date_max) FROM public.assertion x WHERE x.id=a);
END $$;
-- Forslaget får en ny version med andre ord. Bindingen bliver stående på den gamle og gælder ikke længere.
CREATE FUNCTION pg_temp.tl2_ny_version(p_d jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE i private.interpretation%ROWTYPE;
BEGIN
  SELECT * INTO STRICT i FROM private.interpretation WHERE id=(p_d->>'interpretation')::uuid;
  i.supersedes_id:=i.id; i.id:=gen_random_uuid(); i.version:=i.version+1; i.value:=to_jsonb(replace(replace(replace(i.value#>>'{}','1612','1712'),'1601','1701'),'1670','1770'));
  INSERT INTO private.interpretation SELECT i.*;
  IF private.assertion_binding_current((p_d->>'promotion')::uuid) IS NOT FALSE THEN RAISE EXCEPTION 'bindingen gælder stadig'; END IF;
  RETURN 'ny';
END $$;
-- Viewet over de regler, der kan rettes efter, uden sit filter: afvisningen må ikke hvile på det alene.
CREATE FUNCTION pg_temp.tl2_uden_filter() RETURNS text LANGUAGE plpgsql AS $$
DECLARE d text:=pg_get_viewdef('private.interpretation_predicate_promotable'::regclass); n text:=replace(d,'r.value_kind <> ''tekst_dato''::text','true');
BEGIN
  IF n=d THEN RAISE EXCEPTION 'viewets filter findes ikke'; END IF;
  EXECUTE 'CREATE OR REPLACE VIEW private.interpretation_predicate_promotable WITH (security_invoker=true) AS '||n;
  RETURN 'uden filter';
END $$;
DO $rettelse$
DECLARE r record; t record; d jsonb; v text; w text; x jsonb; a uuid:=(SELECT (z.j->>'actor')::uuid FROM tl2_data z WHERE z.navn='faelles');
  p bigint:=(SELECT (z.j->>'person')::bigint FROM tl2_data z WHERE z.navn='faelles'); s bigint:=(SELECT (z.j->>'source')::bigint FROM tl2_data z WHERE z.navn='faelles');
  c_nej constant text:='fejl: PAASTAND_FAKTATYPE_UGYLDIG'; v_gl bigint; v_egen bigint; v_fact bigint;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  PERFORM set_config('app.change_set_id','',true);
  FOR r IN SELECT z.navn,z.j FROM tl2_data z WHERE z.navn IN ('floruit','dåb','begravelse') ORDER BY z.navn LOOP
    PERFORM pg_temp.tl2_tjek('bindingen gælder før prøven',private.assertion_binding_current((r.j->>'promotion')::uuid),r.navn);
    x:=jsonb_build_object('vaerdi_tekst',(SELECT replace(z.vaerdi_tekst,'16','17') FROM public.assertion z WHERE z.id=(r.j->>'assertion')::bigint));
    FOR t IN SELECT * FROM (VALUES
      ('gældende binding','SELECT 1'),
      ('ny version af forslaget',format('SELECT pg_temp.tl2_ny_version(%L)',r.j)),
      ('ingen binding',format('DELETE FROM private.interpretation_promotion WHERE id=%L',r.j->>'promotion')),
      ('gældende binding, viewet uden filter','SELECT pg_temp.tl2_uden_filter()'),
      ('ny version, viewet uden filter',format('SELECT pg_temp.tl2_uden_filter(),pg_temp.tl2_ny_version(%L)',r.j))) q(navn,sql) LOOP
      v:=pg_temp.tl2_efter(t.sql,format('SELECT pg_temp.tl2_ret(''forslag'',%L)',r.j),true);
      PERFORM pg_temp.tl2_tjek('rettelse efter forslaget afvises: '||t.navn,v=c_nej,r.navn||': '||v);
      v:=pg_temp.tl2_efter(t.sql,format('SELECT pg_temp.tl2_ret(''ocr'',%L,%L)',r.j,x),true);
      PERFORM pg_temp.tl2_tjek('rettelse som læsefejl afvises: '||t.navn,v=c_nej,r.navn||': '||v);
    END LOOP;

    -- Ældre udgaver har de samme typer med datoen i date_raw. Den form skifter grænserne sammen med ordene og kan rettes som læsefejl som hidtil.
    v:=pg_temp.tl2_efter(format('UPDATE public.assertion SET vaerdi_tekst=NULL,date_raw=''3. maj 1601'',date_min=''1601-05-03'',date_max=''1601-05-03'' WHERE id=%s',r.j->>'assertion'),
      format('SELECT pg_temp.tl2_ret(''ocr'',%L,''{"date_raw":"3. maj 1607","date_min":"1607-05-03","date_max":"1607-05-03","date_qualifier":"exact","date_certainty":null}'')',r.j),true);
    PERFORM pg_temp.tl2_tjek('en ældre påstand med datotekst rettes som læsefejl',v='3. maj 1607|1607-05-03|1607-05-03',r.navn||': '||v);
    -- Ældre bøger har også ord helt uden dato, fx en begravelse med kun stedet. Uden grænser er der intet, rettelsen kan efterlade forkert.
    v:=pg_temp.tl2_efter(format('UPDATE public.assertion SET vaerdi_tekst=''Prøvelund'',date_min=NULL,date_max=NULL,date_qualifier=NULL WHERE id=%s',r.j->>'assertion'),
      format('SELECT pg_temp.tl2_ret(''ocr'',%L,''{"vaerdi_tekst":"Pilelund"}'')',r.j),true);
    PERFORM pg_temp.tl2_tjek('en ældre påstand uden grænser rettes som læsefejl',v='Pilelund',r.navn||': '||v);
    -- Én grænse er nok til, at nye ord ville beskrive en forkert tid.
    FOR t IN SELECT * FROM (VALUES ('kun øvre grænse','date_min'),('kun nedre grænse','date_max')) q(navn,kolonne) LOOP
      v:=pg_temp.tl2_efter(format('UPDATE public.assertion SET %I=NULL,date_qualifier=NULL WHERE id=%s',t.kolonne,r.j->>'assertion'),
        format('SELECT pg_temp.tl2_ret(''ocr'',%L,%L)',r.j,jsonb_build_object('vaerdi_tekst','andre ord')),true);
      PERFORM pg_temp.tl2_tjek('rettelse som læsefejl afvises: '||t.navn,v=c_nej,r.navn||': '||v);
    END LOOP;

    -- Redaktørens egne påstande på de samme typer: et nyt faktum, en ny påstand ved siden af bogens og en rettelse af begge.
    x:=public.red_opret_fakta('person',p,r.j->>'faktatype',NULL,date '1605-01-01',date '1605-12-31',NULL,'1605','redaktørens note');
    PERFORM set_config('app.change_set_id','',true);
    v_egen:=(x->>'assertion_id')::bigint;
    x:=public.red_edit_oplysning(v_egen,NULL,'ca. 1606',p_date_min=>date '1605-01-01',p_date_max=>date '1607-12-31',p_date_qualifier=>'about',p_erstat_egen=>true);
    PERFORM set_config('app.change_set_id','',true);
    SELECT concat_ws('|',z.date_raw,z.date_min,z.date_max,z.date_qualifier,z.uforanderlig,z.id=c.valgt_assertion_id) INTO v
      FROM public.assertion z JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=z.target_id WHERE z.id=(x->>'ny_assertion_id')::bigint;
    PERFORM pg_temp.tl2_tjek('redaktørens eget faktum oprettes og rettes',v='ca. 1606|1605-01-01|1607-12-31|about|f|t' AND (x->>'erstattet')::boolean
      AND NOT EXISTS (SELECT 1 FROM public.assertion WHERE id=v_egen),r.navn||': '||coalesce(v,'NULL')||' '||x::text);
    v_fact:=(r.j->>'fact')::bigint;
    x:=public.red_tilfoej_oplysning(v_fact,'redaktørens egne ord',date '1615-01-01',date '1615-12-31',NULL,NULL,'redaktørens note');
    PERFORM set_config('app.change_set_id','',true);
    v_egen:=(x->>'assertion_id')::bigint;
    v:=pg_temp.tl2_efter('SELECT 1',format('SELECT pg_temp.tl2_ret(''ocr'',''{"assertion":%s}'',''{"vaerdi_tekst":"andet"}'')',v_egen));
    PERFORM pg_temp.tl2_tjek('redaktørens påstand er ikke bogens',v LIKE 'fejl: PAASTAND_IKKE_KILDEPAASTAND%',r.navn||': '||v);
    -- Grænser uden datotekst hører til ordene: de følger med, når kun kilden rettes, og falder væk, når ordene ændres uden en dato.
    x:=public.red_edit_oplysning(v_egen,'redaktørens egne ord',p_kilde_fritekst=>'en anden note');
    PERFORM set_config('app.change_set_id','',true);
    v_egen:=(x->>'ny_assertion_id')::bigint;
    SELECT concat_ws('|',z.date_min,z.date_max) INTO v FROM public.assertion z WHERE z.id=v_egen;
    PERFORM pg_temp.tl2_tjek('uændrede ord beholder grænserne',v='1615-01-01|1615-12-31',r.navn||': '||coalesce(v,'NULL'));
    x:=public.red_edit_oplysning(v_egen,'redaktørens bedre ord');
    PERFORM set_config('app.change_set_id','',true);
    SELECT concat_ws('|',z.vaerdi_tekst,num_nonnulls(z.date_min,z.date_max,z.date_qualifier,z.date_certainty),z.uforanderlig) INTO v
      FROM public.assertion z WHERE z.id=(x->>'ny_assertion_id')::bigint;
    PERFORM pg_temp.tl2_tjek('redaktørens påstand på bogens faktum rettes, og de gamle grænser følger ikke med',v='redaktørens bedre ord|0|f',r.navn||': '||coalesce(v,'NULL'));
    x:=public.red_edit_oplysning((r.j->>'assertion')::bigint,'bogens ord, som redaktøren læser dem');
    PERFORM set_config('app.change_set_id','',true);
    SELECT concat_ws('|',c.valgt_assertion_id=(x->>'ny_assertion_id')::bigint,z.vaerdi_tekst=(SELECT i.value#>>'{}' FROM private.interpretation i WHERE i.id=(r.j->>'interpretation')::uuid),
        z.uforanderlig,private.assertion_binding_current((r.j->>'promotion')::uuid)) INTO v
      FROM public.assertion z JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=z.target_id WHERE z.id=(r.j->>'assertion')::bigint;
    PERFORM pg_temp.tl2_tjek('redaktørens rettelse lægger en ny påstand, og bogens står uændret og bundet',v='t|t|t|t',r.navn||': '||coalesce(v,'NULL'));
    SELECT num_nonnulls(z.date_min,z.date_max,z.date_qualifier,z.date_certainty)::text INTO v FROM public.assertion z WHERE z.id=(x->>'ny_assertion_id')::bigint;
    PERFORM pg_temp.tl2_tjek('den nye påstand arver ikke grænserne fra bogens ord',v='0',r.navn||': '||v);
  END LOOP;

  -- Kun en faktatype med en tekst_dato-regel har grænser, der er læst ud af ordene. Et erhvervs periode er sin egen oplysning, og et forhold er aldrig et
  -- faktum, heller ikke når det har samme nummer som et floruit. Hver har sin egen person, så den enes år ikke skjuler, at den andens er væk.
  INSERT INTO public.person(id,levende,privat) VALUES (-88411,false,false),(-88412,false,false),(-88413,false,false);
  FOR r IN SELECT * FROM (VALUES
    ('erhverv',-88411::bigint,'Amtmand i Prøvekøbing 1701-05','Amtmand i Prøvekøbing 1701-05 (rettet stavning)','1701-01-01|1705-12-31|between|1701–1705'),
    ('floruit',-88412,'nævnes i Prøvekøbing 1701-05','nævnes i Prøvekøbing','')) q(type,person,ord,nye_ord,vil) LOOP
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',r.person,r.type) RETURNING id INTO v_fact;
    INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,uforanderlig)
      VALUES ('fact',v_fact,r.ord,'1701-01-01','1705-12-31','between',true) RETURNING id INTO v_gl;
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,v_gl,'afklaret');
    PERFORM public.regen_person_visning(r.person);
    SELECT z.visning_floruit INTO v FROM public.person z WHERE z.id=r.person;
    PERFORM pg_temp.tl2_tjek('årene vises før rettelsen',v='1701–1705',r.type||': '||coalesce(v,'NULL'));
    PERFORM set_config('app.change_set_id','',true);
    x:=public.red_edit_oplysning(v_gl,r.nye_ord);
    SELECT concat_ws('|',z.date_min,z.date_max,z.date_qualifier,y.visning_floruit) INTO v
      FROM public.assertion z, public.person y WHERE z.id=(x->>'ny_assertion_id')::bigint AND y.id=r.person;
    PERFORM pg_temp.tl2_tjek('kun faktatyper med reglen mister grænserne, når ordene rettes',v=r.vil,r.type||': '||coalesce(v,'NULL'));
  END LOOP;
  INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) OVERRIDING SYSTEM VALUE VALUES (v_fact,'person',-88412,'person',-88413,'bekendt_med');
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,uforanderlig)
    VALUES ('relation',v_fact,'bekendt 1701-05','1701-01-01','1705-12-31','between',true) RETURNING id INTO v_gl;
  PERFORM set_config('app.change_set_id','',true);
  x:=public.red_edit_oplysning(v_gl,'bekendt');
  SELECT concat_ws('|',z.target_type,z.date_min,z.date_max,z.date_qualifier) INTO v FROM public.assertion z WHERE z.id=(x->>'ny_assertion_id')::bigint;
  PERFORM pg_temp.tl2_tjek('et forhold beholder sin periode, når ordene rettes',v='relation|1701-01-01|1705-12-31|between',v);
  PERFORM set_config('app.change_set_id','',true);

  -- De øvrige former rettes som hidtil: en dekoration efter forslaget og som læsefejl.
  d:=(SELECT z.j FROM tl2_data z WHERE z.navn='dekoration');
  v:=pg_temp.tl2_efter(format('DELETE FROM private.interpretation_promotion WHERE id=%L',d->>'promotion'),
    format('SELECT pg_temp.tl2_ret(''ocr'',%L,''{"vaerdi_tekst":"Ridder af den opdigtede Krone"}'')',d),true);
  PERFORM pg_temp.tl2_tjek('en dekoration rettes som læsefejl',v='Ridder af den opdigtede Krone',v);
  v:=pg_temp.tl2_efter(format('UPDATE public.assertion SET vaerdi_tekst=''Ridder af den opdigtede Stjærne'' WHERE id=%s',d->>'assertion'),
    format('SELECT pg_temp.tl2_ret(''tekst'',%L)',d),true);
  PERFORM pg_temp.tl2_tjek('en dekoration rettes efter forslaget',v='Ridder af den opdigtede Stjerne',v);
  PERFORM set_config('request.jwt.claim.sub','',true);
  INSERT INTO tl2_ok VALUES ('l2_rettelse');
END $rettelse$;
\echo 'OK l2_rettelse'

SELECT 'OK tillaeg-l2 ('||count(*)||')' AS tl2_svar_linje FROM tl2_ok \gset
\echo :tl2_svar_linje
ROLLBACK;
