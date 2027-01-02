-- Regeltypen structural_relation og dens binding (#883, docs/superpowers/plans/2027-01-01-7b-l3-skriver.md, opgave 1, blokken tillaeg-l3). Kør fra
-- repo-roden:  psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-tillaeg-l3.sql
-- Et udsagn om et gods eller et embede bindes til påstanden på et forhold. Bindingens evidence siger, hvor ordene står, og rummer dem aldrig.
-- Otte grupper; hver skriver »OK <gruppe>«, og filen slutter med »OK tillaeg-l3 (8)«:
--   l3_regler     de syv regler, CHECK'en, de to kontroller af prædikatet og viewet, som er uændret
--   l3_tekst      teksten, der klippes i
--   l3_binding    rigtige ord binder; hvert brud på forslag, påstand eller forhold binder ikke
--   l3_evidence   et skævt evidence giver false, aldrig NULL eller en fejl
--   l3_grupper    fakta og forhold kan ikke bindes med hinandens regler, heller ikke når de har samme id
--   l3_validator  validatoren prøver form, person og målart, og kun det
--   l3_redaktoer  redaktørens batchvej afviser formen
--   l3_navneform  et nyt måls navneform og nøgle er de samme som i faktatillaeg_opslag.py (tests/fixtures/maal-navneform-cases.json)
-- Trinnene nyt_maal og forhold skriver gennem en udgivelse og prøves i gruppen l3 i tests/sql/test-tillaeg-kerne.sql.
-- Alle navne og steder er opdigtede. Én transaktion, der rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL client_min_messages=warning;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/person-facts.sql
CREATE TEMP TABLE tl3_ok(gruppe text PRIMARY KEY) ON COMMIT DROP;
CREATE TEMP TABLE tl3_data(navn text PRIMARY KEY, j jsonb) ON COMMIT DROP;

CREATE FUNCTION pg_temp.tl3_tjek(p_navn text,p_ok boolean,p_detalje text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TILLAEG_L3_FAILED: %',p_navn USING DETAIL=coalesce(p_detalje,''); END IF;
END $$;
-- p_sql køres i en delransaktion, der altid rulles tilbage; svaret er p_spoerg bagefter, eller fejlen. Med p_raa går rettelsen uden om triggerne.
CREATE FUNCTION pg_temp.tl3_efter(p_sql text,p_spoerg text,p_raa boolean DEFAULT false) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; n bigint;
BEGIN
  BEGIN
    IF p_raa THEN SET LOCAL session_replication_role=replica; END IF;
    EXECUTE p_sql;
    GET DIAGNOSTICS n=ROW_COUNT;
    IF p_raa AND n=0 THEN RAISE EXCEPTION 'prøven ramte ingen rækker: %',p_sql; END IF;
    EXECUTE p_spoerg INTO v;
    RAISE EXCEPTION 'TL3_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'TL3_RULLET_TILBAGE' THEN v:='fejl: '||SQLERRM; END IF;
  END;
  RETURN coalesce(v,'NULL');
END $$;
CREATE FUNCTION pg_temp.tl3_sum(p_ord text) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(convert_to(p_ord,'UTF8')),'hex') $$;

-- ===== l3_regler =====
CREATE FUNCTION pg_temp.tl3_raekke(p_noegle text,p_praedikat text,p_slags text,p_maal text,p_type text,p_vaerdi text,p_form text) RETURNS text LANGUAGE sql AS $$
  SELECT format('INSERT INTO private.interpretation_promotion_rule(rule_key,rule_version,predicate,interpretation_kind,target_type,expected_fact_type,'
    'value_kind,status,rule_mode) VALUES (%L,99,%L,%L,%L,%L,%L,''active'',%L)',p_noegle,p_praedikat,p_slags,p_maal,p_type,p_vaerdi,p_form)
$$;
DO $regler$
DECLARE r record; v text; c_brud constant text:='fejl: new row for relation "interpretation_promotion_rule" violates check constraint "interpretation_promotion_rule_mode_check"';
BEGIN
  SELECT string_agg(concat_ws('|',rule_key,rule_version,predicate,interpretation_kind,target_type,coalesce(expected_fact_type,'-'),value_kind,
           requires_persona_identity,requires_principal_placement,bulk_eligible,status,rule_mode),E'\n' ORDER BY rule_key COLLATE "C") INTO v
    FROM private.interpretation_promotion_rule WHERE rule_key IN ('person-estate-v1','event-acquisition-v1','event-appointment-v1','person-office-v1',
      'person-court-office-v1','person-rank-v1','person-military-service-v1') OR rule_mode='structural_relation';
  PERFORM pg_temp.tl3_tjek('de syv regelrækker',v=
    E'event-acquisition-v1|1|event.acquisition|event|assertion|-|forhold_gods|t|f|f|active|structural_relation\n'
    'event-appointment-v1|1|event.appointment|event|assertion|-|forhold_embede|t|f|f|active|structural_relation\n'
    'person-court-office-v1|1|person.court_office|property|assertion|-|forhold_embede|t|f|f|active|structural_relation\n'
    'person-estate-v1|1|person.estate|property|assertion|-|forhold_gods|t|f|f|active|structural_relation\n'
    'person-military-service-v1|1|person.military_service|property|assertion|-|forhold_embede|t|f|f|active|structural_relation\n'
    'person-office-v1|1|person.office|property|assertion|-|forhold_embede|t|f|f|active|structural_relation\n'
    'person-rank-v1|1|person.rank|property|assertion|-|forhold_embede|t|f|f|active|structural_relation',v);
  FOR r IN SELECT * FROM (VALUES
    ('et gods som egenskab','person.estate','property','assertion',NULL,'forhold_gods','structural_relation',true),
    ('et gods som hændelse','event.acquisition','event','assertion',NULL,'forhold_gods','structural_relation',true),
    ('et embede som egenskab','person.office','property','assertion',NULL,'forhold_embede','structural_relation',true),
    ('et embede som hændelse','event.appointment','event','assertion',NULL,'forhold_embede','structural_relation',true),
    ('et forhold med faktatype','person.office','property','assertion','titel','forhold_embede','structural_relation',false),
    ('et forhold på en familie','person.office','property','family',NULL,'forhold_embede','structural_relation',false),
    ('et forhold som relation','person.office','relation','assertion',NULL,'forhold_embede','structural_relation',false),
    ('et forhold som tekst','person.office','property','assertion',NULL,'text','structural_relation',false),
    ('en tredje målart','person.office','property','assertion',NULL,'forhold_sted','structural_relation',false),
    ('formen i en faktaregel','person.office','property','assertion','titel','forhold_embede','text_assertion',false),
    ('formen i en faktaregel uden faktatype','person.office','property','assertion',NULL,'forhold_embede','text_assertion',false),
    ('formen i en familieregel','event.appointment','event','assertion','vielse','forhold_embede','family_event',false),
    ('formen som slægtskab','relation.marriage','relation','family',NULL,'forhold_gods','structural_family',false)) x(navn,p,s,m,t,v,f,ok) LOOP
    v:=pg_temp.tl3_efter(pg_temp.tl3_raekke('tl3-regel',r.p,r.s,r.m,r.t,r.v,r.f),'SELECT ''godtaget''',true);
    PERFORM pg_temp.tl3_tjek('CHECK: '||r.navn,v=CASE WHEN r.ok THEN 'godtaget' ELSE c_brud END,v);
  END LOOP;
  -- Formen findes kun hos reglen: prædikatet er stadig text eller event. Prøves i triggeren og i add_interpretation_promotion_rule_version.
  FOR r IN SELECT * FROM (VALUES
    ('en egenskab med tekst','person-office-v1','person.office','property',NULL,'forhold_embede','structural_relation','godtaget'),
    ('en hændelse','event-acquisition-v1','event.acquisition','event',NULL,'forhold_gods','structural_relation','godtaget'),
    ('et datoprædikat','person-birth-v1','person.birth','property',NULL,'forhold_embede','structural_relation','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('et slægtskab','relation-marriage-v1','relation.marriage','relation',NULL,'forhold_gods','structural_relation','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('en egenskab som hændelse','person-office-v1','person.office','event',NULL,'forhold_embede','structural_relation','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('en hændelse som egenskab','event-acquisition-v1','event.acquisition','property',NULL,'forhold_gods','structural_relation','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('ren tekst','person-office-v1','person.office','property',NULL,'text','structural_relation','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('formen i en faktaregel','person-office-v1','person.office','property','titel','forhold_embede','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH')
    ) x(navn,noegle,p,s,t,v,f,vil) LOOP
    v:=pg_temp.tl3_efter(pg_temp.tl3_raekke(r.noegle,r.p,r.s,'assertion',r.t,r.v,r.f),'SELECT ''godtaget''');
    PERFORM pg_temp.tl3_tjek('triggeren: '||r.navn,v=r.vil,v);
    v:=pg_temp.tl3_efter('SELECT 1',format('SELECT ''godtaget'' FROM private.add_interpretation_promotion_rule_version(%L,%L,%L,''assertion'',%L,%L,true,false,false,''active'',%L)',
      r.noegle,r.p,r.s,r.t,r.v,r.f),true);
    PERFORM pg_temp.tl3_tjek('add_interpretation_promotion_rule_version: '||r.navn,v=r.vil,v);
  END LOOP;
  SELECT string_agg(concat_ws('|',predicate,interpretation_kind,coalesce(category,'-'),value_kind,rule_key,rule_version,expected_fact_type),E'\n' ORDER BY predicate COLLATE "C") INTO v
    FROM private.interpretation_predicate_promotable;
  PERFORM pg_temp.tl3_tjek('viewet er det samme som før',v=
    E'person.birth|property|-|date_raw|person-birth-v1|1|fødsel\n'
    'person.byname|property|-|text|person-byname-v1|1|tilnavn\n'
    'person.death|property|-|date_raw|person-death-v1|1|død\n'
    'person.decoration|property|dekoration|text|person-decoration-v1|1|dekoration\n'
    'person.name|property|-|text|person-name-v1|1|navn\n'
    'person.occupation|property|erhverv|text|person-occupation-v1|1|erhverv\n'
    'person.title|property|titel|text|person-title-v1|1|titel',v);
  INSERT INTO tl3_ok VALUES ('l3_regler');
END $regler$;
\echo 'OK l3_regler'

-- ===== l3_tekst =====
DO $tekst$
DECLARE r record; v text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('en streng','property','"Amtmand i Lilleby"'::jsonb,'Amtmand i Lilleby'),
    ('en hændelse','event','{"raw":"udnævnt 1712","normalized":"1712"}'::jsonb,'udnævnt 1712'),
    ('en streng som hændelse','event','"Amtmand i Lilleby"'::jsonb,NULL),
    ('et objekt som egenskab','property','{"raw":"udnævnt 1712"}'::jsonb,NULL),
    ('en hændelse uden ord','event','{"normalized":"1712"}'::jsonb,NULL),
    ('en hændelse med et tal','event','{"raw":1712}'::jsonb,NULL),
    ('en hændelse i en liste','event','[{"raw":"udnævnt 1712"}]'::jsonb,NULL),
    ('et tal','property','1712'::jsonb,NULL),
    ('null','property','null'::jsonb,NULL),
    ('ingen værdi','property',NULL::jsonb,NULL),
    ('kun tegnsætning','property','"-."'::jsonb,NULL),
    ('dækket tekst','property','"Amtmand i ███████"'::jsonb,NULL),
    ('et slægtskab','relation','"Amtmand i Lilleby"'::jsonb,NULL),
    ('ingen slags',NULL,'"Amtmand i Lilleby"'::jsonb,NULL)) x(navn,k,i,vil) LOOP
    v:=private.forhold_tekst(r.k,r.i);
    PERFORM pg_temp.tl3_tjek('teksten: '||r.navn,v IS NOT DISTINCT FROM r.vil,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  INSERT INTO tl3_ok VALUES ('l3_tekst');
END $tekst$;
\echo 'OK l3_tekst'

-- ===== fixtur: en person med en udgivet bogpost, og ét forhold pr. regel, skrevet og bundet, som skriveren vil gøre det =====
CREATE FUNCTION pg_temp.tl3_forhold(p_m jsonb,p_regel text,p_praedikat text,p_vaerdi jsonb,p_maaltype text,p_rolle text,p_periode text,p_naevnt boolean,
  p_rolle_ev jsonb,p_periode_ev jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_rel bigint; v_ass bigint; v_prom uuid; v_int uuid:=gen_random_uuid(); v_key uuid:=gen_random_uuid(); v_maal bigint; v_actor uuid:=(p_m->>'actor')::uuid;
  v_kval text:=CASE WHEN p_naevnt THEN 'floruit' END;
BEGIN
  IF p_maaltype='estate' THEN INSERT INTO public.estate(navn) VALUES ('Lilleborg') RETURNING id INTO v_maal;
  ELSE INSERT INTO public.organisation(navn) VALUES ('Lilleby Amt') RETURNING id INTO v_maal; END IF;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,period_type)
    VALUES ('person',(p_m->>'person')::bigint,p_maaltype,v_maal,p_rolle,p_periode,v_kval) RETURNING id INTO v_rel;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_qualifier,calendar,uforanderlig)
    VALUES ('relation',v_rel,p_rolle,p_periode,v_kval,'gregoriansk',true) RETURNING id INTO v_ass;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('relation',v_rel,v_ass,'afklaret');
  INSERT INTO public.citation(assertion_id,source_id,side) VALUES (v_ass,(p_m->>'source')::bigint,'10');
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,
      confidence,status,method,extraction_run_id)
    VALUES (v_int,v_key,1,(p_m->>'source')::bigint,(p_m#>>'{post,principal}')::uuid,CASE WHEN p_praedikat LIKE 'event.%' THEN 'event' ELSE 'property' END,
      p_praedikat,p_vaerdi,'1.0','source_statement',1,'proposed','fixture',(p_m#>>'{src,run}')::uuid);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_int,(p_m#>>'{post,clauses,0}')::uuid,'supporting',1);
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  PERFORM set_config('app.change_set_id','',true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_decide_interpretation(v_int,1,'accepted','{"basis":"tl3"}');
  RESET ROLE;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  SELECT ic.id INTO v_int FROM private.interpretation_current ic WHERE ic.interpretation_key=v_key;
  INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
    VALUES (v_int,p_regel,1,'assertion',v_ass,jsonb_build_object('operation','tillaeg','batch_id',gen_random_uuid(),'maal_id',v_maal,
      'rolle',p_rolle_ev,'periode',p_periode_ev,'naevnt_som',p_naevnt),v_actor,'fixture') RETURNING id INTO v_prom;
  RETURN jsonb_build_object('relation',v_rel,'assertion',v_ass,'interpretation',v_int,'promotion',v_prom,
    'items',jsonb_build_array(jsonb_build_object('interpretation_id',v_int,'target_type','assertion','target_id',v_ass)));
END $$;
-- Positionerne af p_ord i p_tekst.
CREATE FUNCTION pg_temp.tl3_pos(p_tekst text,p_ord text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('char_from',strpos(p_tekst,p_ord)-1,'char_to',strpos(p_tekst,p_ord)-1+length(p_ord))
$$;
DO $fixtur$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000883d3d1'; m jsonb;
  e text:='Amtmand i Lilleby 1701-09'; h text:='udnævnt 1712 til Kaptajn ved Lilleby Regiment'; k text:='Ritmester 1699'; s text:='Sekondløjtnant ved Storeby Dragoner';
BEGIN
  m:=pg_temp.fpf_bound(-88501,v_actor)||jsonb_build_object('actor',v_actor);
  INSERT INTO tl3_data VALUES ('faelles',m),
    ('embede',pg_temp.tl3_forhold(m,'person-office-v1','person.office',to_jsonb(e),'organisation','Amtmand','1701-09',false,pg_temp.tl3_pos(e,'Amtmand'),pg_temp.tl3_pos(e,'1701-09'))),
    ('udnævnelse',pg_temp.tl3_forhold(m,'event-appointment-v1','event.appointment',jsonb_build_object('raw',h),'organisation','Kaptajn','1712',false,pg_temp.tl3_pos(h,'Kaptajn'),pg_temp.tl3_pos(h,'1712'))),
    ('læst',pg_temp.tl3_forhold(m,'person-court-office-v1','person.court_office','"kaldes 1655 og 56 hofm. i Storeby"','organisation','Hofmester','1655-56',true,
      jsonb_build_object('sha256',pg_temp.tl3_sum('Hofmester')),jsonb_build_object('sha256',pg_temp.tl3_sum('1655-56')))),
    ('rang',pg_temp.tl3_forhold(m,'person-rank-v1','person.rank',to_jsonb(k),'organisation','Ritmester','1699',false,pg_temp.tl3_pos(k,'Ritmester'),pg_temp.tl3_pos(k,'1699'))),
    ('tjeneste',pg_temp.tl3_forhold(m,'person-military-service-v1','person.military_service',to_jsonb(s),'organisation','Sekondløjtnant',NULL,false,pg_temp.tl3_pos(s,'Sekondløjtnant'),'null')),
    ('gods',pg_temp.tl3_forhold(m,'person-estate-v1','person.estate','"til Lilleborg og Storeborg"','estate','ejer',NULL,false,'{"kode":"ejer"}','null')),
    ('køb',pg_temp.tl3_forhold(m,'event-acquisition-v1','event.acquisition','{"raw":"købte 1701 Lilleborg"}','estate','medejer','1701',false,'{"kode":"medejer"}','{"char_from":6,"char_to":10}'));
END $fixtur$;
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;

-- @a påstanden, @r forholdet, @i fortolkningen, @b bindingen.
CREATE FUNCTION pg_temp.tl3_brudsql(p_sql text,p_d jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT replace(replace(replace(replace(p_sql,'@a',p_d->>'assertion'),'@r',p_d->>'relation'),'@i',quote_literal(p_d->>'interpretation')),'@b',quote_literal(p_d->>'promotion'))
$$;
CREATE FUNCTION pg_temp.tl3_binder(p_navn text,p_sql text) RETURNS text LANGUAGE sql AS $$
  SELECT pg_temp.tl3_efter(pg_temp.tl3_brudsql(p_sql,x.j),format('SELECT private.assertion_binding_current(%L)',x.j->>'promotion'),true) FROM tl3_data x WHERE x.navn=p_navn
$$;

-- ===== l3_binding =====
DO $binding$
DECLARE r record; v text;
  -- En ny version af forslaget med samme ord; kun nummeret er nyt.
  c_ny constant text:='INSERT INTO private.interpretation SELECT (jsonb_populate_record(i,jsonb_build_object(''id'',gen_random_uuid(),''version'',i.version+1,''supersedes_id'',i.id))).* FROM private.interpretation i WHERE i.id=@i';
BEGIN
  FOR r IN SELECT x.navn,x.j FROM tl3_data x WHERE x.navn<>'faelles' ORDER BY x.navn LOOP
    v:=private.assertion_binding_current((r.j->>'promotion')::uuid)::text;
    PERFORM pg_temp.tl3_tjek('rigtige ord binder: '||r.navn,v='true',v);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    -- Forholdets egne felter følger redaktøren, og målet må flyttes inden for arten.
    ('forholdet rettet af redaktøren','embede','UPDATE public.relation SET rolle=''Stiftamtmand'',periode_raw=''1702'',period_type=''floruit'',objekt_id=objekt_id+1 WHERE id=@r','true'),
    ('en gammel forslagsversion','embede',c_ny,'false'),
    ('et forslag, der ikke er accepteret','embede','UPDATE private.interpretation SET status=''rejected'' WHERE id=@i','false'),
    ('et andet prædikat','embede','UPDATE private.interpretation SET predicate=''person.rank'' WHERE id=@i','false'),
    ('forkert målart for et embede','embede','UPDATE public.relation SET objekt_type=''estate'' WHERE id=@r','false'),
    ('forkert målart for et gods','gods','UPDATE public.relation SET objekt_type=''organisation'' WHERE id=@r','false'),
    ('forkert person','embede','UPDATE public.relation SET subjekt_id=-88502 WHERE id=@r','false'),
    ('forholdet er ikke en persons','embede','UPDATE public.relation SET subjekt_type=''family'' WHERE id=@r','false'),
    ('personaen har ingen person','embede','DELETE FROM private.source_persona_identity WHERE source_persona_id=(SELECT source_persona_id FROM private.interpretation WHERE id=@i)','false'),
    ('forholdet er slettet','embede','DELETE FROM public.relation WHERE id=@r','false'),
    ('påstanden er slettet','embede','DELETE FROM public.assertion WHERE id=@a','false'),
    ('en datogrænse, fra','embede','UPDATE public.assertion SET date_min=date ''1701-01-01'' WHERE id=@a','false'),
    ('en datogrænse, til','embede','UPDATE public.assertion SET date_max=date ''1709-12-31'' WHERE id=@a','false'),
    ('påstanden peger på noget','embede','UPDATE public.assertion SET objekt_type=''person'',objekt_id=-88502 WHERE id=@a','false'),
    ('»nævnt som« uden at bindingen siger det','embede','UPDATE public.assertion SET date_qualifier=''floruit'' WHERE id=@a','false'),
    ('»nævnt som« mangler','læst','UPDATE public.assertion SET date_qualifier=NULL WHERE id=@a','false'),
    ('en anden kvalifikator','læst','UPDATE public.assertion SET date_qualifier=''about'' WHERE id=@a','false'),
    ('en anden rolle','embede','UPDATE public.assertion SET vaerdi_tekst=''Stiftamtmand'' WHERE id=@a','false'),
    ('rollen med andre bogstaver','embede','UPDATE public.assertion SET vaerdi_tekst=''amtmand'' WHERE id=@a','false'),
    ('ingen rolle','embede','UPDATE public.assertion SET vaerdi_tekst=NULL WHERE id=@a','false'),
    ('en anden rolle på en hændelse','udnævnelse','UPDATE public.assertion SET vaerdi_tekst=''Major'' WHERE id=@a','false'),
    ('en anden ejerrolle','gods','UPDATE public.assertion SET vaerdi_tekst=''lejer'' WHERE id=@a','false'),
    ('en anden periode','embede','UPDATE public.assertion SET date_raw=''1701-10'' WHERE id=@a','false'),
    ('ingen periode','embede','UPDATE public.assertion SET date_raw=NULL WHERE id=@a','false'),
    ('tom periode','embede','UPDATE public.assertion SET date_raw='''' WHERE id=@a','false'),
    ('en periode, bindingen ikke har','gods','UPDATE public.assertion SET date_raw=''1701'' WHERE id=@a','false'),
    ('en tom periode, bindingen ikke har','gods','UPDATE public.assertion SET date_raw='''' WHERE id=@a','false'),
    ('en anden læst rolle','læst','UPDATE public.assertion SET vaerdi_tekst=''Hofmarskal'' WHERE id=@a','false'),
    ('en anden læst periode','læst','UPDATE public.assertion SET date_raw=''1655-57'' WHERE id=@a','false'),
    ('en anden tekst i forslaget','embede','UPDATE private.interpretation SET value=''"Som Amtmand i Lilleby 1701-09"'' WHERE id=@i','false'),
    -- B1 dækker med lige mange tegn: uden vagten ville ordene stadig være ens.
    ('dækket tekst i forslaget','tjeneste','UPDATE private.interpretation SET value=''"Sekondløjtnant ved ███████ ████████"'' WHERE id=@i','false'),
    ('dækket tekst i et godsforslag','gods','UPDATE private.interpretation SET value=''"███ █████████ ██ █████████"'' WHERE id=@i','false'),
    ('dækket tekst i en hændelse','køb','UPDATE private.interpretation SET value=''{"raw":"█████ 1701 █████████"}'' WHERE id=@i','false'),
    ('dækket tekst kun i hændelsens normaliserede form','køb','UPDATE private.interpretation SET value=value||''{"normalized":{"sted":"█████████"}}'' WHERE id=@i','false'),
    ('et forslag uden et eneste ord','gods','UPDATE private.interpretation SET value=''"– ."'' WHERE id=@i','false'),
    ('dækket rolle, og summen passer','læst','WITH a AS (UPDATE public.assertion SET vaerdi_tekst=''████'' WHERE id=@a)
       UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,''{rolle,sha256}'',to_jsonb(pg_temp.tl3_sum(''████''))) WHERE id=@b','false'),
    ('dækket periode, og summen passer','læst','WITH a AS (UPDATE public.assertion SET date_raw=''████'' WHERE id=@a)
       UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,''{periode,sha256}'',to_jsonb(pg_temp.tl3_sum(''████''))) WHERE id=@b','false')
    ) x(navn,paa,sql,vil) LOOP
    v:=pg_temp.tl3_binder(r.paa,r.sql);
    PERFORM pg_temp.tl3_tjek('binding: '||r.navn,v=r.vil,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  PERFORM pg_temp.tl3_tjek('en binding, der ikke findes',private.relation_binding_ok(gen_random_uuid()) IS FALSE AND private.relation_binding_ok(NULL) IS FALSE);
  INSERT INTO tl3_ok VALUES ('l3_binding');
END $binding$;
\echo 'OK l3_binding'

-- ===== l3_evidence =====
-- p_ud: udtrykket, der bliver til det nye evidence; e er det gamle.
DO $evidence$
DECLARE r record; v text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('uændret','embede','e','true'),
    ('et andet mål-id','embede','e||''{"maal_id":7}''','true'),
    ('en ukendt nøgle','embede','e||''{"note":1}''','false'),
    ('ingen nøgler fra formen','embede','''{"operation":"tillaeg"}''::jsonb','false'),
    ('uden operation','embede','e-''operation''','false'),
    ('uden batch_id','embede','e-''batch_id''','false'),
    ('uden maal_id','embede','e-''maal_id''','false'),
    ('uden rolle','embede','e-''rolle''','false'),
    ('uden periode','embede','e-''periode''','false'),
    ('uden periode, hvor der ingen er','gods','e-''periode''','false'),
    ('uden naevnt_som','embede','e-''naevnt_som''','false'),
    ('en anden operation','embede','e||''{"operation":"andet"}''','false'),
    ('operation null','embede','e||''{"operation":null}''','false'),
    ('batch_id er ikke en uuid','embede','e||''{"batch_id":"x"}''','false'),
    ('batch_id null','embede','e||''{"batch_id":null}''','false'),
    ('maal_id null','embede','e||''{"maal_id":null}''','false'),
    ('maal_id som tekst','embede','e||''{"maal_id":"7"}''','false'),
    ('maal_id med komma','embede','e||''{"maal_id":7.5}''','false'),
    ('naevnt_som null','embede','e||''{"naevnt_som":null}''','false'),
    ('naevnt_som som tekst','embede','e||''{"naevnt_som":"false"}''','false'),
    ('naevnt_som vendt om','embede','e||''{"naevnt_som":true}''','false'),
    ('rolle null','embede','e||''{"rolle":null}''','false'),
    ('rolle som tekst','embede','e||''{"rolle":"Amtmand"}''','false'),
    ('rolle som liste','embede','e||''{"rolle":[0,7]}''','false'),
    ('rolle tom','embede','e||''{"rolle":{}}''','false'),
    ('rolle med kode på et embede','embede','e||''{"rolle":{"kode":"Amtmand"}}''','false'),
    ('periode tom','embede','e||''{"periode":{}}''','false'),
    ('periode med kode','embede','e||''{"periode":{"kode":"1701-09"}}''','false'),
    ('periode null, men påstanden har en','embede','e||''{"periode":null}''','false'),
    ('positioner for en periode, påstanden ikke har','tjeneste','e||''{"periode":{"char_from":0,"char_to":14}}''','false'),
    ('en ukendt nøgle ved positionerne','embede','jsonb_set(e,''{rolle,ord}'',''1'')','false'),
    ('positioner og sum på én gang','embede','jsonb_set(e,''{rolle,sha256}'',to_jsonb(pg_temp.tl3_sum(''Amtmand'')))','false'),
    ('kun start','embede','e||''{"rolle":{"char_from":0}}''','false'),
    ('kun slut','embede','e||''{"rolle":{"char_to":7}}''','false'),
    ('start null','embede','e||''{"rolle":{"char_from":null,"char_to":7}}''','false'),
    ('positioner som tekst (start)','embede','e||''{"rolle":{"char_from":"0","char_to":7}}''','false'),
    ('positioner som tekst (slut)','embede','e||''{"rolle":{"char_from":0,"char_to":"7"}}''','false'),
    ('positioner med komma','embede','e||''{"rolle":{"char_from":0,"char_to":7.0}}''','false'),
    ('negativ start','embede','e||''{"rolle":{"char_from":-1,"char_to":7}}''','false'),
    ('omvendte positioner','embede','e||''{"rolle":{"char_from":7,"char_to":0}}''','false'),
    ('tomt udsnit','embede','e||''{"rolle":{"char_from":0,"char_to":0}}''','false'),
    ('uden for teksten','embede','e||''{"rolle":{"char_from":0,"char_to":900}}''','false'),
    ('et kæmpetal','embede','e||''{"rolle":{"char_from":0,"char_to":99999999999999999999}}''','false'),
    ('andre ord i teksten','embede','e||''{"rolle":{"char_from":10,"char_to":17}}''','false'),
    ('forkert sum','læst','jsonb_set(e,''{rolle,sha256}'',to_jsonb(pg_temp.tl3_sum(''hofmester'')))','false'),
    ('sum med store bogstaver','læst','jsonb_set(e,''{rolle,sha256}'',to_jsonb(upper(e#>>''{rolle,sha256}'')))','false'),
    ('sum null','læst','e||''{"rolle":{"sha256":null}}''','false'),
    ('kode null på et gods','gods','e||''{"rolle":{"kode":null}}''','false'),
    ('ukendt nøgle ved koden','gods','e||''{"rolle":{"kode":"ejer","ord":1}}''','false'),
    ('sum på et gods','gods','e||jsonb_build_object(''rolle'',jsonb_build_object(''sha256'',pg_temp.tl3_sum(''ejer'')))','false')) x(navn,paa,ud,vil) LOOP
    v:=pg_temp.tl3_binder(r.paa,format('UPDATE private.interpretation_promotion SET evidence=(SELECT %s FROM (SELECT evidence) AS q(e)) WHERE id=@b',r.ud));
    PERFORM pg_temp.tl3_tjek('evidence: '||r.navn,v=r.vil,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  -- Her passer påstanden til det skæve, så kun formen siger nej.
  FOR r IN SELECT * FROM (VALUES
    ('midt i et ord','embede','vaerdi_tekst=''Amt''','e||''{"rolle":{"char_from":0,"char_to":3}}'''),
    ('midt i en periode','embede','date_raw=''1701''','e||''{"periode":{"char_from":18,"char_to":22}}'''),
    ('kun tegnsætning','embede','date_raw=''-''','e||''{"periode":{"char_from":22,"char_to":23}}'''),
    ('ingen rolle nogen steder','embede','vaerdi_tekst=NULL','e||''{"rolle":null}'''),
    ('sum af en tom rolle','læst','vaerdi_tekst=''''','jsonb_set(e,''{rolle,sha256}'',to_jsonb(pg_temp.tl3_sum('''')))'),
    ('sum af tegnsætning','læst','date_raw=''-''','jsonb_set(e,''{periode,sha256}'',to_jsonb(pg_temp.tl3_sum(''-'')))'),
    ('et ord, der ikke er en ejerrolle','gods','vaerdi_tekst=''herre''','e||''{"rolle":{"kode":"herre"}}'''),
    ('»nævnt som« på et gods','gods','date_qualifier=''floruit''','e||''{"naevnt_som":true}''')) x(navn,paa,saet,ud) LOOP
    v:=pg_temp.tl3_binder(r.paa,format('WITH a AS (UPDATE public.assertion SET %s WHERE id=@a) UPDATE private.interpretation_promotion SET evidence=(SELECT %s FROM (SELECT evidence) AS q(e)) WHERE id=@b',r.saet,r.ud));
    PERFORM pg_temp.tl3_tjek('evidence: '||r.navn,v='false',v);
  END LOOP;
  INSERT INTO tl3_ok VALUES ('l3_evidence');
END $evidence$;
\echo 'OK l3_evidence'

-- ===== l3_grupper =====
-- Et faktum med SAMME id som forholdet, samme person og samme ord: kun target_type skiller dem.
-- Samme forslag og evidence, bundet med en anden regel, og påstanden lagt på et forhold eller et faktum. Rettelsen bliver i den kaldende delransaktion.
CREATE FUNCTION pg_temp.tl3_ombundet(p_binding uuid,p_regel text,p_maal text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  UPDATE private.interpretation_promotion SET rule_key=p_regel WHERE id=p_binding;
  UPDATE public.assertion SET target_type=p_maal WHERE id=(SELECT target_id FROM private.interpretation_promotion WHERE id=p_binding);
  RETURN private.assertion_binding_current(p_binding)::text;
END $$;
DO $grupper$
DECLARE d jsonb; m jsonb; v text; v_rel bigint;
BEGIN
  SELECT x.j INTO m FROM tl3_data x WHERE x.navn='faelles';
  SELECT x.j INTO d FROM tl3_data x WHERE x.navn='tjeneste';
  v_rel:=(d->>'relation')::bigint;
  -- Ordene i forslaget gøres lig rollen, så en titel ville binde på dem.
  v:=pg_temp.tl3_efter(format('WITH i AS (UPDATE private.interpretation SET value=''"Sekondløjtnant"'' WHERE id=%L) INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype)
      OVERRIDING SYSTEM VALUE VALUES (%s,''person'',%s,''titel'') ON CONFLICT (id) DO UPDATE SET subjekt_type=''person'',subjekt_id=excluded.subjekt_id,faktatype=''titel''',d->>'interpretation',v_rel,m->>'person'),
    format($q$SELECT concat_ws('/',private.assertion_binding_current(%1$L)::text,pg_temp.tl3_ombundet(%1$L,'person-title-v1','relation'),
      pg_temp.tl3_ombundet(%1$L,'person-military-service-v1','fact'),pg_temp.tl3_ombundet(%1$L,'person-title-v1','fact'))$q$,d->>'promotion'),true);
  -- forholdet med sin regel · forholdet med titlens · faktaet med forholdets · faktaet med titlens
  PERFORM pg_temp.tl3_tjek('samme id: kun den rigtige regel binder',v='true/false/false/true',v);
  v:=pg_temp.tl3_efter(format('UPDATE private.interpretation_promotion SET rule_key=''event-marriage-v1'' WHERE id=%L',d->>'promotion'),format('SELECT private.assertion_binding_current(%L)',d->>'promotion'),true);
  PERFORM pg_temp.tl3_tjek('et forhold binder ikke med vielsens regel',v='false',v);
  INSERT INTO tl3_ok VALUES ('l3_grupper');
END $grupper$;
\echo 'OK l3_grupper'

-- ===== l3_validator =====
-- Validatorens svar for et item, kaldt som ejer: »eligible« eller reason_code. Bindingerne fra fixturen fjernes i prøven.
CREATE FUNCTION pg_temp.tl3_svar(p_items jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(CASE WHEN v.eligible IS TRUE THEN 'eligible' ELSE coalesce(v.reason_code,'uden grund') END,',' ORDER BY v.item_ordinal),'intet')
    FROM private.validate_interpretation_promotion_items(p_items) v
$$;
DO $validator$
DECLARE r record; v text; c_uden constant text:='DELETE FROM private.interpretation_promotion WHERE id=@b'; a jsonb; b jsonb; v_ass bigint;
BEGIN
  FOR r IN SELECT x.navn,x.j FROM tl3_data x WHERE x.navn<>'faelles' ORDER BY x.navn LOOP
    v:=pg_temp.tl3_efter(pg_temp.tl3_brudsql(c_uden,r.j),format('SELECT pg_temp.tl3_svar(%L)',r.j->'items'),true);
    PERFORM pg_temp.tl3_tjek('validator: '||r.navn,v='eligible',v);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    ('andre ord hører til bindingen','embede','UPDATE public.assertion SET vaerdi_tekst=''Stiftamtmand'',date_raw=NULL,date_qualifier=''floruit'' WHERE id=@a','eligible'),
    ('forkert målart for et embede','embede','UPDATE public.relation SET objekt_type=''estate'' WHERE id=@r','EVIDENCE_PROMOTION_RELATION_TARGET_MISMATCH'),
    ('forkert målart for et gods','gods','UPDATE public.relation SET objekt_type=''organisation'' WHERE id=@r','EVIDENCE_PROMOTION_RELATION_TARGET_MISMATCH'),
    ('forkert person','embede','UPDATE public.relation SET subjekt_id=-88502 WHERE id=@r','EVIDENCE_PROMOTION_IDENTITY_MISMATCH'),
    ('forholdet er ikke en persons','embede','UPDATE public.relation SET subjekt_type=''family'' WHERE id=@r','EVIDENCE_PROMOTION_IDENTITY_MISMATCH'),
    ('personaen har ingen person','embede','DELETE FROM private.source_persona_identity WHERE source_persona_id=(SELECT source_persona_id FROM private.interpretation WHERE id=@i)','EVIDENCE_PROMOTION_IDENTITY_REQUIRED'),
    ('forholdet findes ikke','embede','DELETE FROM public.relation WHERE id=@r','EVIDENCE_PROMOTION_TARGET_NOT_FOUND'),
    ('påstanden findes ikke','embede','DELETE FROM public.assertion WHERE id=@a','EVIDENCE_PROMOTION_TARGET_NOT_FOUND'),
    ('påstanden er på en familie','embede','UPDATE public.assertion SET target_type=''family'' WHERE id=@a','EVIDENCE_PROMOTION_TARGET_NOT_FOUND'),
    ('forslaget er et tal','embede','UPDATE private.interpretation SET value=''1701'' WHERE id=@i','EVIDENCE_PROMOTION_VALUE_MISMATCH'),
    ('hændelsen har ingen ord','udnævnelse','UPDATE private.interpretation SET value=''{"normalized":"1712"}'' WHERE id=@i','EVIDENCE_PROMOTION_VALUE_MISMATCH'),
    ('forslaget er dækket','embede','UPDATE private.interpretation SET value=''"███████ i ███████ ███████"'' WHERE id=@i','EVIDENCE_PROMOTION_VALUE_MISMATCH'),
    ('forslaget er ikke accepteret','embede','UPDATE private.interpretation SET status=''rejected'' WHERE id=@i','EVIDENCE_INTERPRETATION_NOT_ACCEPTED')
    ) x(navn,paa,sql,vil) LOOP
    SELECT x.j INTO a FROM tl3_data x WHERE x.navn=r.paa;
    v:=pg_temp.tl3_efter(pg_temp.tl3_brudsql(r.sql,a),format('SELECT pg_temp.tl3_svar(%L)',a->'items'),true);
    PERFORM pg_temp.tl3_tjek('validator: '||r.navn,v=CASE WHEN r.vil='eligible' THEN 'EVIDENCE_PROMOTION_ALREADY_PROMOTED' ELSE r.vil END,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  -- To forhold i én samling, og et andet forslag mod en påstand, der er bundet.
  SELECT x.j INTO a FROM tl3_data x WHERE x.navn='embede'; SELECT x.j INTO b FROM tl3_data x WHERE x.navn='rang';
  v:=pg_temp.tl3_efter(format('DELETE FROM private.interpretation_promotion WHERE id IN (%L,%L)',a->>'promotion',b->>'promotion'),format('SELECT pg_temp.tl3_svar(%L)',(a->'items')||(b->'items')),true);
  PERFORM pg_temp.tl3_tjek('validator: to i én samling',v='EVIDENCE_PROMOTION_BULK_NOT_ELIGIBLE,EVIDENCE_PROMOTION_BULK_NOT_ELIGIBLE',v);
  v:=pg_temp.tl3_svar(jsonb_build_array(jsonb_build_object('interpretation_id',b->>'interpretation','target_type','assertion','target_id',(a->>'assertion')::bigint)));
  PERFORM pg_temp.tl3_tjek('validator: påstanden er bundet af et andet forslag',v='ALREADY_BOUND_OTHER',v);
  -- Forslaget om et embede mod en påstand på et faktum om den samme person.
  SELECT p.target_id INTO v_ass FROM private.interpretation_promotion p WHERE p.rule_key='person-death-v1';
  v:=pg_temp.tl3_svar(jsonb_build_array(jsonb_build_object('interpretation_id',a->>'interpretation','target_type','assertion','target_id',v_ass)));
  PERFORM pg_temp.tl3_tjek('validator: en faktumpåstand for et embede',v='EVIDENCE_PROMOTION_TARGET_NOT_FOUND',v);
  -- Og et dødsfald mod forholdets påstand, når forholdets id også er et faktums: dødsreglen godtager kun en påstand på et faktum.
  v:=pg_temp.tl3_efter(format('WITH f AS (INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) OVERRIDING SYSTEM VALUE VALUES (%s,''person'',-88501,''død'')
      ON CONFLICT (id) DO UPDATE SET subjekt_type=''person'',subjekt_id=-88501,faktatype=''død'') UPDATE public.assertion SET date_raw=''1850'' WHERE id=%s',a->>'relation',a->>'assertion'),
    format('SELECT pg_temp.tl3_svar(%L)',(SELECT jsonb_build_array(jsonb_build_object('interpretation_id',p.interpretation_id,'target_type','assertion','target_id',(a->>'assertion')::bigint))
      FROM private.interpretation_promotion p WHERE p.rule_key='person-death-v1')),true);
  PERFORM pg_temp.tl3_tjek('validator: et dødsfald mod et forhold',v='EVIDENCE_PROMOTION_TARGET_NOT_FOUND',v);
  INSERT INTO tl3_ok VALUES ('l3_validator');
END $validator$;
\echo 'OK l3_validator'

-- ===== l3_redaktoer =====
-- Redaktørens hele vej: preview og derefter promote. Svaret er grunden fra previewet og fejlen fra promote.
CREATE FUNCTION pg_temp.tl3_promote(p_items jsonb,p_actor uuid) RETURNS text LANGUAGE plpgsql AS $$
DECLARE pv jsonb; v text:='bundet';
BEGIN
  SET LOCAL session_replication_role=origin;
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  PERFORM set_config('app.change_set_id','',true);
  SET LOCAL ROLE authenticated;
  pv:=public.red_preview_interpretation_promotions(p_items);
  BEGIN
    PERFORM public.red_promote_interpretations_batch(p_items,pv->>'preview_hash');
  EXCEPTION WHEN OTHERS THEN v:=SQLERRM;
  END;
  RESET ROLE;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  RETURN concat_ws('/',pv#>>'{items,0,eligible}',pv#>>'{items,0,reason_code}',v);
END $$;
DO $redaktoer$
DECLARE r record; v text; a text:=(SELECT x.j->>'actor' FROM tl3_data x WHERE x.navn='faelles');
BEGIN
  FOR r IN SELECT x.navn,x.j FROM tl3_data x WHERE x.navn<>'faelles' ORDER BY x.navn LOOP
    v:=pg_temp.tl3_efter(pg_temp.tl3_brudsql('DELETE FROM private.interpretation_promotion WHERE id=@b',r.j),format('SELECT pg_temp.tl3_promote(%L,%L)',r.j->'items',a),true);
    PERFORM pg_temp.tl3_tjek('batchvejen afviser formen',v='false/EVIDENCE_PROMOTION_RELATION_WRITER/EVIDENCE_PROMOTION_RELATION_WRITER',r.navn||': '||v);
  END LOOP;
  -- En anden grund til et nej bliver stående.
  SELECT x.j INTO r FROM tl3_data x WHERE x.navn='embede';
  v:=pg_temp.tl3_efter(pg_temp.tl3_brudsql('UPDATE public.relation SET objekt_type=''estate'' WHERE id=@r',r.j),format('SELECT pg_temp.tl3_promote(%L,%L)',r.j->'items',a),true);
  PERFORM pg_temp.tl3_tjek('previewet beholder en tidligere grund',v='false/EVIDENCE_PROMOTION_RELATION_TARGET_MISMATCH/EVIDENCE_PROMOTION_RELATION_TARGET_MISMATCH',v);
  INSERT INTO tl3_ok VALUES ('l3_redaktoer');
END $redaktoer$;
\echo 'OK l3_redaktoer'

-- ===== l3_navneform =====
\set former `cat tests/fixtures/maal-navneform-cases.json`
SELECT set_config('tl3.former',:'former',true) IS NOT NULL AS tl3_sat \gset
DO $navneform$
DECLARE f jsonb:=current_setting('tl3.former')::jsonb; x jsonb; v text; n integer:=0;
BEGIN
  FOR x IN SELECT jsonb_array_elements(f->'navne') LOOP
    v:=private.tillaeg_maal_navneform(x->>'navn'); n:=n+1;
    PERFORM pg_temp.tl3_tjek('navneform nr. '||n,v IS NOT DISTINCT FROM x->>'form',format('%s gav »%s«, forventede »%s«',x->'navn',v,x->>'form'));
  END LOOP;
  PERFORM pg_temp.tl3_tjek('eksempelfilen er læst',n>=18);
  FOR x IN SELECT jsonb_array_elements(f->'noegler') LOOP
    PERFORM pg_temp.tl3_tjek('nøglen på et nyt mål',private.tillaeg_maal_noegle(x->>'art',x->>'navn')=x->>'noegle',x::text);
  END LOOP;
  -- Hvert blanktegn i listen og parenteserne.
  PERFORM pg_temp.tl3_tjek('navneform: alle blanktegn',private.tillaeg_maal_navneform('a'||chr(c)||'b')='a b',c::text)
    FROM unnest(ARRAY[9,10,11,12,13,32,133,160,5760,8192,8193,8194,8195,8196,8197,8198,8199,8200,8201,8202,8232,8233,8239,8287,12288,40,41]) c;
  PERFORM pg_temp.tl3_tjek('navneform: usynlige tegn',private.tillaeg_maal_navneform('a'||chr(c)||'b')='ab',c::text)
    FROM unnest(ARRAY[173,8203,8204,8205,8206,8207,8234,8235,8236,8237,8238,8288,8289,8290,8291,8292,65279]) c;
  -- Sådan må et navn og et læst ord skrives. maal_navn_ok i faktatillaeg_opslag.py er den samme regel.
  FOR x IN SELECT jsonb_array_elements(f->'skrives') LOOP
    PERFORM pg_temp.tl3_tjek('skrives: '||(x->>'navn'),private.tillaeg_kort_tekst_ok(x->>'navn')=(x->'ok')::boolean,x::text);
  END LOOP;
  PERFORM pg_temp.tl3_tjek('skrives: tegn '||c,private.tillaeg_kort_tekst_ok('Prøve'||chr(c)||'lund') IS FALSE)
    FROM (SELECT generate_series(1,31) UNION ALL SELECT generate_series(127,160) UNION ALL SELECT generate_series(8192,8207) UNION ALL SELECT generate_series(8232,8239)
      UNION ALL SELECT generate_series(8287,8303) UNION ALL SELECT unnest(ARRAY[173,5760,9608,12288,65279])) x(c);
  PERFORM pg_temp.tl3_tjek('skrives: længden',private.tillaeg_kort_tekst_ok(repeat('ø',200)) AND NOT private.tillaeg_kort_tekst_ok(repeat('ø',201)));
  PERFORM pg_temp.tl3_tjek('skrives: NULL',private.tillaeg_kort_tekst_ok(NULL) IS FALSE);
  PERFORM pg_temp.tl3_tjek('navneform: NULL',private.tillaeg_maal_navneform(NULL) IS NULL);
  INSERT INTO tl3_ok VALUES ('l3_navneform');
END $navneform$;
\echo 'OK l3_navneform'

SELECT 'OK tillaeg-l3 ('||count(*)||')' AS tl3_svar_linje FROM tl3_ok \gset
\echo :tl3_svar_linje
ROLLBACK;
