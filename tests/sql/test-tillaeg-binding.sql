-- Tillægskernens bindinger (#883, docs/superpowers/plans/2026-12-26-tillaegskerne.md, opgave 3, blokken tillaeg-binding). Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-tillaeg-binding.sql
-- Seks grupper; hver skriver »OK <gruppe>«, og filen slutter med »OK tillaeg-binding (6)«:
--   binding_familie      reglerne, og en vielse eller skilsmisse, der gælder, til ét af kravene brydes (ét ad gangen)
--   binding_erhverv      et erhverv bindes ad den almindelige vej, som en titel
--   binding_uaendret     alle bindinger i fixtures/binding-gaeldende.sql svarer som før
--   laesere_uaendret     gæst og medlem ser det samme, og revisionen og bogtekstens sletning godtager de nye former
--   vaerktoejer_uaendret kontrolarkets tre værktøjer giver ikke nye kort i gamle kilder
--   binding_kun_skriver  redaktionens almindelige vej afviser en vielse
-- Alle navne og steder er opdigtede. Én transaktion, der rulles tilbage.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL client_min_messages=warning;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
\ir fixtures/person-facts.sql
\ir fixtures/kalder-matrix.sql
\ir fixtures/public_person_facts_reference.sql
CREATE TEMP TABLE tb_ok(gruppe text PRIMARY KEY) ON COMMIT DROP;
CREATE TEMP TABLE tb_data(navn text PRIMARY KEY, j jsonb) ON COMMIT DROP;

CREATE FUNCTION pg_temp.tb_tjek(p_navn text,p_ok boolean,p_detalje text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TILLAEG_BINDING_FAILED: %',p_navn USING DETAIL=coalesce(p_detalje,''); END IF;
END $$;
-- p_sql køres i en delransaktion, der altid rulles tilbage; svaret er p_spoerg bagefter, eller fejlen. Med p_raa går rettelsen uden om triggerne,
-- som om den var sket på en vej, prøven ikke kender.
CREATE FUNCTION pg_temp.tb_efter(p_sql text,p_spoerg text,p_raa boolean DEFAULT false) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; n bigint;
BEGIN
  BEGIN
    IF p_raa THEN SET LOCAL session_replication_role=replica; END IF;
    EXECUTE p_sql;
    GET DIAGNOSTICS n=ROW_COUNT;
    IF p_raa AND n=0 THEN RAISE EXCEPTION 'prøven ramte ingen rækker: %',p_sql; END IF;
    EXECUTE p_spoerg INTO v;
    RAISE EXCEPTION 'TB_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'TB_RULLET_TILBAGE' THEN v:='fejl: '||SQLERRM; END IF;
  END;
  RETURN coalesce(v,'NULL');
END $$;

-- ===== binding_familie: reglerne =====
-- Regelrækkerne, som CHECK'en og de to kontroller af prædikatet skal godtage og afvise. ny: rækken må findes.
CREATE FUNCTION pg_temp.tb_raekke(p_praedikat text,p_slags text,p_type text,p_vaerdi text,p_form text) RETURNS text LANGUAGE sql AS $$
  SELECT format('INSERT INTO private.interpretation_promotion_rule(rule_key,rule_version,predicate,interpretation_kind,target_type,expected_fact_type,'
    'value_kind,status,rule_mode) VALUES (%L,99,%L,%L,''assertion'',%L,%L,''active'',%L)','tb-regel',p_praedikat,p_slags,p_type,p_vaerdi,p_form)
$$;
DO $check$
DECLARE r record; v text; c_brud constant text:='fejl: new row for relation "interpretation_promotion_rule" violates check constraint "interpretation_promotion_rule_mode_check"';
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('vielse','event.marriage','event','vielse','date_span','family_event',true),
    ('skilsmisse','event.divorce','event','skilsmisse','date_span','family_event',true),
    ('erhverv','person.occupation','property','erhverv','text','text_assertion',true),
    ('titel som før','person.title','property','titel','text','text_assertion',true),
    ('vielse som tekst','event.marriage','event','vielse','text','family_event',false),
    ('vielse som almindelig regel','event.marriage','event','vielse','date_span','text_assertion',false),
    ('vielse uden faktatype','event.marriage','event',NULL,'date_span','family_event',false),
    ('familiehændelse med en anden faktatype','event.marriage','event','titel','date_span','family_event',false),
    ('familiehændelse, der er en egenskab','person.occupation','property','vielse','date_span','family_event',false),
    ('ukendt faktatype som tekst','person.occupation','property','embede','text','text_assertion',false),
    ('ukendt form','person.occupation','property','erhverv','text','andet',false)) x(navn,p,s,t,v,f,ok) LOOP
    v:=pg_temp.tb_efter(pg_temp.tb_raekke(r.p,r.s,r.t,r.v,r.f),'SELECT ''godtaget''',true);
    IF r.ok AND v<>'godtaget' THEN RAISE EXCEPTION '%',substr(v,7) USING DETAIL='CHECK: '||r.navn; END IF;
    PERFORM pg_temp.tb_tjek('CHECK: '||r.navn,v=CASE WHEN r.ok THEN 'godtaget' ELSE c_brud END,v);
  END LOOP;
END $check$;
DO $praedikat$
DECLARE r record; v text; v_sql text; k text;
BEGIN
  -- Prædikatets value_kind skal være reglens; eneste undtagelse er event med date_span i family_event. Prøves på den direkte vej (triggeren)
  -- og gennem add_interpretation_promotion_rule_version.
  FOR r IN SELECT * FROM (VALUES
    ('vielse','event-marriage-v1','event.marriage','event','vielse','date_span','family_event','godtaget'),
    ('tekst for et event','event-marriage-v1','event.marriage','event','vielse','text','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('event som value_kind','event-marriage-v1','event.marriage','event','vielse','event','family_event','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('date_span i en almindelig regel','event-marriage-v1','event.marriage','event','vielse','date_span','text_assertion','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('date_span for en tekst','person-occupation-v1','person.occupation','property','erhverv','date_span','family_event','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('date_span for en dato','person-birth-v1','person.birth','property','fødsel','date_span','family_event','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('date_span for en relation','relation-marriage-v1','relation.marriage','relation','vielse','date_span','family_event','fejl: EVIDENCE_PROMOTION_RULE_VALUE_KIND_MISMATCH'),
    ('erhverv','person-occupation-v1','person.occupation','property','erhverv','text','text_assertion','godtaget')) x(navn,noegle,p,s,t,v,f,vil) LOOP
    v:=pg_temp.tb_efter(replace(pg_temp.tb_raekke(r.p,r.s,r.t,r.v,r.f),'''tb-regel''',quote_literal(r.noegle)),'SELECT ''godtaget''');
    PERFORM pg_temp.tb_tjek('triggeren: '||r.navn,v=r.vil,v);
    v:=pg_temp.tb_efter('SELECT 1',format('SELECT ''godtaget'' FROM private.add_interpretation_promotion_rule_version(%L,%L,%L,''assertion'',%L,%L,true,false,false,''active'',%L)',
      r.noegle,r.p,r.s,r.t,r.v,r.f),true);
    -- Uden triggeren (som ellers giver samme svar) er det funktionens egen kontrol, der skal afvise.
    PERFORM pg_temp.tb_tjek('add_interpretation_promotion_rule_version: '||r.navn,v=r.vil,v);
  END LOOP;
  -- De tre regler er i kraft, og de øvrige er de samme otte som før. De fire fra tillaeg-l2 og de syv fra tillaeg-l3 har deres egne prøver.
  SELECT string_agg(concat_ws('|',rule_key,rule_version,predicate,interpretation_kind,target_type,expected_fact_type,value_kind,
           requires_persona_identity,requires_principal_placement,bulk_eligible,status,rule_mode),E'\n' ORDER BY rule_key COLLATE "C") INTO v
    FROM private.interpretation_promotion_rule WHERE rule_key IN ('person-occupation-v1','event-marriage-v1','event-divorce-v1');
  PERFORM pg_temp.tb_tjek('de tre regelrækker',v=
    E'event-divorce-v1|1|event.divorce|event|assertion|skilsmisse|date_span|t|f|f|active|family_event\n'
    'event-marriage-v1|1|event.marriage|event|assertion|vielse|date_span|t|f|f|active|family_event\n'
    'person-occupation-v1|1|person.occupation|property|assertion|erhverv|text|t|f|t|active|text_assertion',v);
  SELECT string_agg(rule_key,',' ORDER BY rule_key COLLATE "C") INTO k FROM private.interpretation_promotion_rule
   WHERE rule_key NOT LIKE 'verify-%' AND rule_key NOT IN ('person-occupation-v1','event-marriage-v1','event-divorce-v1',
     'person-floruit-v1','person-baptism-v1','person-burial-v1','person-decoration-v1') AND rule_mode<>'structural_relation';
  PERFORM pg_temp.tb_tjek('de otte gamle regler',k='person-birth-v1,person-byname-v1,person-death-v1,person-name-v1,person-title-v1,relation-child-v1,relation-marriage-v1,relation-parent-v1',k);
END $praedikat$;

-- ===== fælles fixtur: en post, to ægtefæller og en vielse skrevet, som kernens skriver gør det =====
-- Faktum, påstand, konklusion, citation og en accepteret fortolkning; med p_bind også bindingen. p_vaerdi: hele påstandens værdi.
CREATE FUNCTION pg_temp.tb_fakta(p_slags text,p_id bigint,p_faktatype text,p_post jsonb,p_kilde bigint,p_actor uuid,p_praedikat text,p_ord jsonb,
  p_tekst text,p_dato text,p_regel text,p_status text DEFAULT 'accepted',p_bind boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_fact bigint; v_ass bigint; v_int uuid:=gen_random_uuid(); v_key uuid:=gen_random_uuid(); v_prom uuid;
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES (p_slags,p_id,p_faktatype) RETURNING id INTO v_fact;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,calendar,uforanderlig) VALUES ('fact',v_fact,p_tekst,p_dato,'gregoriansk',true) RETURNING id INTO v_ass;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,v_ass,'afklaret');
  INSERT INTO public.citation(assertion_id,source_id,side) VALUES (v_ass,p_kilde,'10');
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,
      confidence,status,method,extraction_run_id)
    VALUES (v_int,v_key,1,p_kilde,(p_post->>'principal')::uuid,split_part(p_regel,'/',2),p_praedikat,p_ord,'1.0','source_statement',1,'proposed','fixture',(p_post#>>'{src,run}')::uuid);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_int,(p_post->'clauses'->>0)::uuid,'supporting',1);
  IF p_status='accepted' THEN
    PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
    PERFORM set_config('app.change_set_id','',true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_decide_interpretation(v_int,1,'accepted','{"basis":"tb"}');
    RESET ROLE;
    PERFORM set_config('app.change_set_id','',true);
    SELECT ic.id INTO v_int FROM private.interpretation_current ic WHERE ic.interpretation_key=v_key;
  END IF;
  IF p_bind THEN
    INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
      VALUES (v_int,split_part(p_regel,'/',1),1,'assertion',v_ass,'{"fixture":"tb"}',p_actor,'fixture') RETURNING id INTO v_prom;
  END IF;
  RETURN jsonb_build_object('fact',v_fact,'assertion',v_ass,'interpretation',v_int,'key',v_key,'promotion',v_prom,
    'items',jsonb_build_array(jsonb_build_object('interpretation_id',v_int,'target_type','assertion','target_id',v_ass)));
END $$;
DO $fixtur$
DECLARE v_actor uuid:='11000000-0000-0000-0000-00000883b1d1'; s jsonb; post jsonb; v_fam bigint; v_anden bigint; v_ord text:='g. 4. maj 1712 i Lilleby m. Bo Beta, skilt 1720/21.';
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  PERFORM pg_temp.km_kaldere();
  INSERT INTO public.person(id,levende,privat,status) SELECT -88300-n,false,false,'tb' FROM generate_series(1,5) n;
  s:=pg_temp.f5b_source(-88300);
  UPDATE public.source SET udgave='DAA tb' WHERE id=-88300;
  post:=pg_temp.f5b_post(-88300,s,'TB1','Anna Alfa, '||v_ord,ARRAY['Anna Alfa, '||v_ord],-88301,v_actor)||jsonb_build_object('src',s);
  PERFORM pg_temp.f2a_event_for_state((post->>'principal')::uuid);
  v_fam:=pg_temp.f5b_family(-88301,-88302,1);
  v_anden:=pg_temp.f5b_family(-88304,-88305,1);
  INSERT INTO tb_data VALUES ('faelles',jsonb_build_object('actor',v_actor,'post',post,'fam',v_fam,'anden',v_anden)),
    ('vielse',pg_temp.tb_fakta('family',v_fam,'vielse',post,-88300,v_actor,'event.marriage',jsonb_build_object('raw',v_ord),NULL,'4. maj 1712','event-marriage-v1/event')),
    ('skilsmisse',pg_temp.tb_fakta('family',v_fam,'skilsmisse',post,-88300,v_actor,'event.divorce',jsonb_build_object('raw',v_ord),NULL,'1720/21','event-divorce-v1/event'));
  PERFORM set_config('request.jwt.claim.sub','',true);
END $fixtur$;
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;

-- ===== binding_familie: ét krav ad gangen =====
DO $familie$
DECLARE r record; v text; d jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='vielse'); sk jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='skilsmisse');
  g jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='faelles'); v_sql text;
BEGIN
  PERFORM pg_temp.tb_tjek('en ny vielse er gældende',private.assertion_binding_current((d->>'promotion')::uuid));
  PERFORM pg_temp.tb_tjek('en ny skilsmisse er gældende',private.assertion_binding_current((sk->>'promotion')::uuid));
  PERFORM pg_temp.tb_tjek('begge gennem krogen',private.family_event_binding_ok((d->>'promotion')::uuid) AND private.family_event_binding_ok((sk->>'promotion')::uuid));
  PERFORM pg_temp.tb_tjek('ukendt id og NULL',NOT private.family_event_binding_ok(gen_random_uuid()) AND NOT private.family_event_binding_ok(NULL)
    AND NOT private.assertion_binding_current(gen_random_uuid()) AND NOT private.assertion_binding_current(NULL));
  FOR r IN SELECT * FROM (VALUES
    -- fortolkningen
    ('nyt forslag i kø','@ny proposed',false),('ny version godkendt','@ny accepted',false),('ny version afvist','@ny rejected',false),
    ('den bundne version er ikke længere godkendt','UPDATE private.interpretation SET status=''rejected'' WHERE id=@i',false),
    -- datoen: NULL, når bogen kun nævner stedet
    ('ingen dato','UPDATE public.assertion SET date_raw=NULL WHERE id=@a',true),
    ('en anden dato','UPDATE public.assertion SET date_raw=''5. maj 1712'' WHERE id=@a',false),
    ('året alene står i bogen','UPDATE public.assertion SET date_raw=''1712'' WHERE id=@a',true),
    ('et halvt årstal','UPDATE public.assertion SET date_raw=''171'' WHERE id=@a',false),
    ('halen af et årstal','UPDATE public.assertion SET date_raw=''712'' WHERE id=@a',false),
    ('en halv dato, der ligner en hel','UPDATE public.assertion SET date_raw=''1720'' WHERE id=@a',false),
    ('dato med sted','UPDATE public.assertion SET date_raw=''4. maj 1712 i Lilleby'' WHERE id=@a',false),
    ('ikke en dato, men bogens ord','UPDATE public.assertion SET date_raw=''Lilleby'' WHERE id=@a',false),
    ('andre bogstaver end bogens','UPDATE public.assertion SET date_raw=''4. MAJ 1712'' WHERE id=@a',false),
    ('tom dato','UPDATE public.assertion SET date_raw='''' WHERE id=@a',false),
    -- resten af påstanden
    ('fri tekst','UPDATE public.assertion SET vaerdi_tekst=''g. m. Bo Beta'' WHERE id=@a',false),
    ('tom fri tekst','UPDATE public.assertion SET vaerdi_tekst='''' WHERE id=@a',false),
    ('et objekt','UPDATE public.assertion SET objekt_type=''person'',objekt_id=-88302 WHERE id=@a',false),
    ('en objektart uden objekt','UPDATE public.assertion SET objekt_type=''person'' WHERE id=@a',false),
    ('et objekt uden art','UPDATE public.assertion SET objekt_id=-88302 WHERE id=@a',false),
    ('påstanden hører ikke til et faktum','UPDATE public.assertion SET target_type=''relation'' WHERE id=@a',false),
    -- faktum
    ('en anden faktatype','UPDATE public.fact SET faktatype=''skilsmisse'' WHERE id=@f',false),
    ('en anden familie','UPDATE public.fact SET subjekt_id=@anden WHERE id=@f',false),
    ('en person og ikke en familie','UPDATE public.fact SET subjekt_type=''person'',subjekt_id=-88301 WHERE id=@f',false),
    ('en person med familiens nummer','UPDATE public.fact SET subjekt_type=''person'' WHERE id=@f',false),
    -- familien
    ('bogpostens person er ikke længere partner','DELETE FROM public.family_member WHERE family_id=@fam AND person_id=-88301',false),
    ('bogpostens person er barn','UPDATE public.family_member SET rolle=''barn'' WHERE family_id=@fam AND person_id=-88301',false),
    ('den anden partner er fjernet','DELETE FROM public.family_member WHERE family_id=@fam AND person_id=-88302',true),
    -- identiteten, også gennem samme_som i begge retninger
    ('identiteten trukket tilbage','UPDATE private.source_persona_identity SET decision_status=''unresolved'',canonical_person_id=NULL WHERE source_persona_id=@p',false),
    ('en fremmed','UPDATE private.source_persona_identity SET canonical_person_id=-88304 WHERE source_persona_id=@p',false),
    ('samme person under et andet nummer','WITH s AS (INSERT INTO public.relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES (''person'',-88303,''samme_som'',''person'',-88301))
       UPDATE private.source_persona_identity SET canonical_person_id=-88303 WHERE source_persona_id=@p',true),
    ('uden samme_som er nummeret en fremmed','UPDATE private.source_persona_identity SET canonical_person_id=-88303 WHERE source_persona_id=@p',false),
    -- bindingen
    ('en anden regel','UPDATE private.interpretation_promotion SET rule_key=''event-divorce-v1'' WHERE id=@b',false),
    ('uden regel','UPDATE private.interpretation_promotion SET rule_key=NULL,rule_version=NULL WHERE id=@b',false),
    ('målet er ikke en påstand','UPDATE private.interpretation_promotion SET target_type=''fact'' WHERE id=@b',false),
    -- bogens ord
    ('fortolkningen har ingen ord','UPDATE private.interpretation SET value=''{}'' WHERE id=@i',false),
    ('bogens ord er et tal','UPDATE private.interpretation SET value=''{"raw":1712}'' WHERE id=@i',false),
    ('datoen står først som en del af et andet tal','WITH a AS (UPDATE public.assertion SET date_raw=''1712'' WHERE id=@a)
       UPDATE private.interpretation SET value=''{"raw":"nr. 17123, g. 1712"}'' WHERE id=@i',true),
    ('ingen ord og ingen dato','WITH a AS (UPDATE public.assertion SET date_raw=NULL WHERE id=@a) UPDATE private.interpretation SET value=''{}'' WHERE id=@i',false),
    ('bogens ord er årets tal','WITH a AS (UPDATE public.assertion SET date_raw=''1712'' WHERE id=@a) UPDATE private.interpretation SET value=''{"raw":1712}'' WHERE id=@i',false),
    -- Slettes bogens tekst, dækkes ord og dato med ens tegn. Det er ikke en dato, så bindingen gælder ikke mere.
    ('bogens ord og datoen er dækket','WITH a AS (UPDATE public.assertion SET date_raw=repeat(''█'',4) WHERE id=@a) UPDATE private.interpretation SET value=''{"raw":"██ ████"}'' WHERE id=@i',false),
    ('en dagsperiode som én dag','WITH a AS (UPDATE public.assertion SET date_raw=''5. maj 1712'' WHERE id=@a) UPDATE private.interpretation SET value=''{"raw":"g. 4.-5. maj 1712"}'' WHERE id=@i',false),
    ('tom bogtekst uden dato','WITH a AS (UPDATE public.assertion SET date_raw=NULL WHERE id=@a) UPDATE private.interpretation SET value=''{"raw":""}'' WHERE id=@i',false),
    ('bogens ord er andre','UPDATE private.interpretation SET value=''{"raw":"g. 1713"}'' WHERE id=@i',false)) x(navn,sql,vil) LOOP
    v_sql:=r.sql;
    IF v_sql LIKE '@ny %' THEN
      v_sql:='INSERT INTO private.interpretation SELECT (jsonb_populate_record(i,jsonb_build_object(''id'',gen_random_uuid(),''version'',i.version+1,''supersedes_id'',i.id,''status'','
             ||quote_literal(substr(v_sql,5))||')'||CASE WHEN v_sql='@ny proposed' THEN
               '||''{"decided_by":null,"decided_by_name":null,"decided_at":null,"decision_evidence":{}}''' ELSE '' END||')).* FROM private.interpretation i WHERE i.id=@i';
    END IF;
    v_sql:=replace(replace(replace(replace(replace(replace(replace(v_sql,'@anden',g->>'anden'),'@fam',g->>'fam'),'@a',d->>'assertion'),'@f',d->>'fact'),
      '@p',quote_literal(g#>>'{post,principal}')),'@b',quote_literal(d->>'promotion')),'@i',quote_literal(d->>'interpretation'));
    v:=pg_temp.tb_efter(v_sql,format('SELECT private.assertion_binding_current(%L)::text',d->>'promotion'),true);
    PERFORM pg_temp.tb_tjek('vielsen: '||r.navn,v=r.vil::text,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  PERFORM pg_temp.tb_tjek('prøverne ændrede intet',private.assertion_binding_current((d->>'promotion')::uuid));
  -- Datoen mod bogens ord, direkte: en periode klippes ikke, og tom bogtekst binder intet.
  FOR r IN SELECT * FROM (VALUES
    ('en dagsperiode bliver ikke til én dag','g. 4.-5. maj 1712','5. maj 1712',false),
    ('heller ikke med mellemrum','g. 4. - 5. maj 1712','5. maj 1712',false),
    ('hele perioden','g. 4.-5. maj 1712','4.-5. maj 1712',true),
    ('et halvt årstal med mellemrum','g. 1670 - 71','1670',false),
    ('et halvt årstal med linjeskift',E'g. 1670-\n71','1670',false),
    ('tom bogtekst uden dato','',NULL,false),
    ('kun mellemrum uden dato',E'  \t\n ',NULL,false),
    ('kun hårdt mellemrum, nulbredde og VT uden dato',U&'\00A0\200B\000B',NULL,false),
    ('ord uden dato','g. i Lilleby',NULL,true)) x(navn,ord,dato,vil) LOOP
    PERFORM pg_temp.tb_tjek('datoen: '||r.navn,private.date_span_matches(jsonb_build_object('raw',r.ord),NULL,r.dato) IS NOT DISTINCT FROM r.vil);
  END LOOP;
  INSERT INTO tb_ok VALUES ('binding_familie');
END $familie$;
\echo 'OK binding_familie'

-- ===== binding_erhverv: ad den almindelige vej =====
DO $erhverv$
DECLARE g jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='faelles'); m jsonb; e jsonb; r record; v text; f jsonb; v_foer text; v_efter text;
  c_laes constant text:='SELECT string_agg(concat_ws(''|'',r.faktatype,r.vaerdi_tekst,r.source_label,r.record_ref IS NOT NULL),'','' ORDER BY r.fact_id) FROM public.public_person_facts(ARRAY[-88321]) r';
BEGIN
  m:=pg_temp.fpf_bound(-88321,(g->>'actor')::uuid);
  e:=pg_temp.tb_fakta('person',-88321,'erhverv',(m->'post')||jsonb_build_object('src',m->'src'),-88321,(g->>'actor')::uuid,'person.occupation','"Møller i Lilleby"','Møller i Lilleby',NULL,
       'person-occupation-v1/property','accepted',false);
  PERFORM set_config('request.jwt.claim.sub',g->>'actor',true);
  SET LOCAL ROLE authenticated;
  f:=public.red_preview_interpretation_promotions(e->'items');
  PERFORM public.red_promote_interpretations_batch(e->'items',f->>'preview_hash');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  SELECT id::text INTO v FROM private.interpretation_promotion WHERE interpretation_id=(e->>'interpretation')::uuid;
  e:=e||jsonb_build_object('promotion',v);
  PERFORM pg_temp.tb_tjek('erhvervet er bundet',private.assertion_binding_current(v::uuid) AND NOT private.family_event_binding_ok(v::uuid));
  FOR r IN SELECT * FROM (VALUES
    ('en anden tekst','UPDATE public.assertion SET vaerdi_tekst=''Bager i Lilleby'' WHERE id=@a',false),
    ('store bogstaver som for en titel','UPDATE public.assertion SET vaerdi_tekst='' møller i lilleby'' WHERE id=@a',true),
    ('en anden faktatype','UPDATE public.fact SET faktatype=''titel'' WHERE id=@f',false),
    ('en anden person','UPDATE public.fact SET subjekt_id=-88302 WHERE id=@f',false),
    ('en familie, personen er partner i','WITH m AS (INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (@fam,-88321,''partner''))
       UPDATE public.fact SET subjekt_type=''family'',subjekt_id=@fam WHERE id=@f',false)) x(navn,sql,vil) LOOP
    v:=pg_temp.tb_efter(replace(replace(replace(r.sql,'@fam',g->>'fam'),'@a',e->>'assertion'),'@f',e->>'fact'),
         format('SELECT private.assertion_binding_current(%L)::text',e->>'promotion'),true);
    PERFORM pg_temp.tb_tjek('erhvervet: '||r.navn,v=r.vil::text,format('fik %s, forventede %s',v,r.vil));
  END LOOP;
  -- Læseren: teksten er den samme før og efter; det nye er linket til bogposten, som ved en titel.
  v_foer:=pg_temp.tb_efter(format('DELETE FROM private.interpretation_promotion WHERE id=%L',e->>'promotion'),c_laes,true);
  EXECUTE c_laes INTO v_efter;
  PERFORM pg_temp.tb_tjek('læserens erhverv',replace(v_foer,'Møller i Lilleby|DAA fpf|f','Møller i Lilleby|DAA fpf|t')=v_efter AND v_foer<>v_efter,v_foer||' / '||v_efter);
  INSERT INTO tb_data VALUES ('erhverv',e),('doed',m);
  INSERT INTO tb_ok VALUES ('binding_erhverv');
END $erhverv$;
\echo 'OK binding_erhverv'

-- ===== binding_uaendret =====
\o /dev/null
\ir fixtures/binding-gaeldende.sql
\o
-- Værdisammenligningen fra før tillaeg-binding, ordret.
CREATE FUNCTION pg_temp.tb_vaerdi_gammel(p_value_kind text, p_interpretation_value jsonb,
  p_vaerdi_tekst text, p_date_raw text)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT CASE p_value_kind
           WHEN 'text' THEN lower(btrim(normalize(p_interpretation_value #>> '{}',NFC)))
                            IS NOT DISTINCT FROM lower(btrim(normalize(p_vaerdi_tekst,NFC)))
           WHEN 'date_raw' THEN lower(btrim(normalize(p_interpretation_value #>> '{}',NFC)))
                            IS NOT DISTINCT FROM lower(btrim(normalize(p_date_raw,NFC)))
           ELSE false
         END
$$;
DO $uaendret$
DECLARE r record; v_ny boolean; v_gl boolean; v_uens integer; v_ja integer; n integer; v_krop text; v_sprog text; t0 timestamptz; t1 timestamptz; v_med interval; v_uden interval;
BEGIN
  PERFORM pg_temp.tb_tjek('den gamle sammenligning er prods',(SELECT md5(prosrc)='ed0340a723a5a17600e7e18a1776c792' FROM pg_proc WHERE oid='pg_temp.tb_vaerdi_gammel(text,jsonb,text,text)'::regprocedure));
  FOR r IN SELECT * FROM bg_sag ORDER BY n,version LOOP
    v_ny:=private.assertion_binding_current(pg_temp.bg_u(10+r.version,r.n)); v_gl:=pg_temp.binding_gammel(pg_temp.bg_u(10+r.version,r.n));
    PERFORM pg_temp.tb_tjek('binding: '||r.navn,v_ny IS NOT DISTINCT FROM r.forventet AND v_gl IS NOT DISTINCT FROM r.forventet,format('ny %s, gammel %s',v_ny,v_gl));
    PERFORM pg_temp.tb_tjek('krogen svarer nej: '||r.navn,private.family_event_binding_ok(pg_temp.bg_u(10+r.version,r.n)) IS NOT DISTINCT FROM false);
  END LOOP;
  -- Fyldet: version 2 gælder, når den ikke er afvist (hver syvende), og version 1 aldrig.
  SELECT count(*) FILTER (WHERE private.assertion_binding_current(p.id) IS DISTINCT FROM (v=2 AND g%7<>0)),count(*) FILTER (WHERE private.assertion_binding_current(p.id)),count(*)
    INTO v_uens,v_ja,n FROM generate_series(1,4000) g CROSS JOIN generate_series(1,2) v JOIN private.interpretation_promotion p ON p.id=pg_temp.bg_u(10+v,100000+g);
  PERFORM pg_temp.tb_tjek('de 8.000 bindinger i fyldet',n=8000 AND v_uens=0 AND v_ja=3429,format('%s bindinger, %s uens, %s gældende',n,v_uens,v_ja));
  SELECT count(*) INTO n FROM unnest(ARRAY['text','date_raw','relation','event',NULL]) k
    CROSS JOIN unnest(ARRAY['"1712"','" 4. Maj 1712"','"MØLLER"','""','{"raw":"1712"}','null',NULL]::jsonb[]) i
    CROSS JOIN unnest(ARRAY['1712','4. maj 1712 ','møller','',NULL]) t CROSS JOIN unnest(ARRAY['1712','4. maj 1712','',NULL]) d
   WHERE private.binding_value_matches(k,i,t,d) IS DISTINCT FROM pg_temp.tb_vaerdi_gammel(k,i,t,d);
  PERFORM pg_temp.tb_tjek('tekst og dato sammenlignes som før',n=0,n||' forskelle');
  -- Krogen må ikke gøre de gamle bindinger langsomme: som SQL-funktion blev den planlagt ved hvert kald, og et tjek tog 35 gange så lang tid.
  -- Målt mod den samme krop uden krog; den rigtige forskel er 10-25 %, så grænsen er rummelig nok til en travl maskine.
  -- Uden tillægskernen er kroppen sql, med den plpgsql.
  SELECT replace(replace(replace(p.prosrc,' OR private.relation_binding_ok(p_promotion_id)',''),'OR private.family_event_binding_ok(p_promotion_id)',''),'RETURN private.family_event_binding_ok(p_promotion_id);','RETURN false;'),l.lanname
    INTO v_krop,v_sprog FROM pg_proc p JOIN pg_language l ON l.oid=p.prolang WHERE p.oid='private.assertion_binding_current(uuid)'::regprocedure;
  EXECUTE format('CREATE FUNCTION pg_temp.tb_uden_krog(p_promotion_id uuid) RETURNS boolean LANGUAGE %I STABLE SET search_path=pg_catalog AS %L',v_sprog,v_krop);
  FOR r IN SELECT x FROM generate_series(1,3) x LOOP
    t0:=clock_timestamp();
    PERFORM count(*) FILTER (WHERE private.assertion_binding_current(p.id)) FROM (SELECT id FROM private.interpretation_promotion ORDER BY id LIMIT 1000) p;
    t1:=clock_timestamp();
    EXECUTE 'SELECT count(*) FILTER (WHERE pg_temp.tb_uden_krog(p.id)) FROM (SELECT id FROM private.interpretation_promotion ORDER BY id LIMIT 1000) p' INTO n;
    v_med:=least(v_med,t1-t0); v_uden:=least(v_uden,clock_timestamp()-t1);
  END LOOP;
  PERFORM pg_temp.tb_tjek('krogen koster ikke tid for de gamle bindinger',v_krop NOT LIKE '%family_event%' AND v_krop NOT LIKE '%relation_binding%' AND v_med<5*v_uden,format('med krog %s, uden %s',v_med,v_uden));
  INSERT INTO tb_ok VALUES ('binding_uaendret');
END $uaendret$;
\echo 'OK binding_uaendret'

-- ===== laesere_uaendret =====
CREATE FUNCTION pg_temp.tb_uid(p_kalder text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p_kalder WHEN 'gaest' THEN '' WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END
$$;
-- Rækkerne, p_kalder får af p_sql, som én tekst. Med p_ejer køres forespørgslen af testens ejer med kalderens uid (til den frosne reference).
CREATE FUNCTION pg_temp.tb_som(p_kalder text,p_sql text,p_ejer boolean DEFAULT false) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',pg_temp.tb_uid(p_kalder),true);
  IF NOT p_ejer THEN EXECUTE format('SET LOCAL ROLE %I',CASE WHEN p_kalder='gaest' THEN 'anon' ELSE 'authenticated' END); END IF;
  EXECUTE 'SELECT coalesce(string_agg(q::text,E''\n'' ORDER BY q::text COLLATE "C"),''intet'') FROM ('||p_sql||') q' INTO v;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub','',true);
  RETURN v;
END $$;
\set bevis_samlet `sed -n '/^WITH m_b AS MATERIALIZED (/,/AS samlet \\gset/p' tools/7b-maaling-ddl/bevis.sql | sed 's/ \\gset$//'`
\set bevis_gaeldende `sed -n '/^SELECT count(\*) AS promotions/,/\\gset$/p' tools/7b-maaling-ddl/bevis.sql | sed 's/ \\gset$//'`
INSERT INTO tb_data VALUES ('bevis',jsonb_build_object('samlet',:'bevis_samlet','gaeldende',:'bevis_gaeldende'));
DO $laesere$
DECLARE g jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='faelles'); d jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='vielse'); s jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='skilsmisse');
  e jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='erhverv'); m jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='doed');
  sk jsonb; k text; q text; v_spoerg text[]; v_nu text; v_uden text; v_slet text; v_plan text; v_saet text;
  c_facts constant text:='SELECT * FROM %s(ARRAY[-88301,-88302,-88321])';
BEGIN
  v_spoerg:=ARRAY[format(c_facts,'public.public_person_facts'),
    format('SELECT f.* FROM public.fact f WHERE f.id IN (%s,%s,%s)',d->>'fact',s->>'fact',e->>'fact'),
    format('SELECT a.* FROM public.assertion a WHERE a.id IN (%s,%s,%s)',d->>'assertion',s->>'assertion',e->>'assertion'),
    format('SELECT * FROM public.public_family_sources(ARRAY[%s]::bigint[])',g->>'fam')];
  v_slet:=format('DELETE FROM private.interpretation_promotion WHERE id IN (%L,%L)',d->>'promotion',s->>'promotion');
  FOREACH k IN ARRAY ARRAY['gaest','medlem'] LOOP
    -- Med og uden de to bindinger på familien: præcis de samme rækker.
    FOREACH q IN ARRAY v_spoerg LOOP
      v_nu:=pg_temp.tb_som(k,q);
      v_uden:=pg_temp.tb_efter(v_slet,format('SELECT pg_temp.tb_som(%L,%L)',k,q),true);
      PERFORM pg_temp.tb_tjek('familiens bindinger ændrer intet for '||k,v_nu=v_uden,q);
    END LOOP;
    PERFORM pg_temp.tb_tjek('prøven rammer noget, '||k||' ser',strpos(pg_temp.tb_som(k,v_spoerg[1]),'Møller i Lilleby')>0 AND strpos(pg_temp.tb_som(k,v_spoerg[3]),'4. maj 1712')>0);
    v_nu:=pg_temp.tb_som(k,v_spoerg[1]);
    v_uden:=pg_temp.tb_som(k,format(c_facts,'pg_temp.public_person_facts_ref'),true);
    PERFORM pg_temp.tb_tjek('public_person_facts svarer som den frosne reference for '||k,v_nu=v_uden,v_nu||E'\n--\n'||v_uden);
  END LOOP;
  -- En familieregel på en persons eget faktum: læserens tjek og enkeltopslaget er enige om, at den ikke gælder, så gæsten får ingen henvisning.
  sk:=pg_temp.tb_fakta('person',-88321,'vielse',(m->'post')||jsonb_build_object('src',m->'src'),-88321,(g->>'actor')::uuid,'event.marriage','{"raw":"g. 1722"}',NULL,'1722','event-marriage-v1/event');
  v_nu:=pg_temp.tb_som('gaest','SELECT r.faktatype,r.record_ref IS NOT NULL AS henvisning FROM public.public_person_facts(ARRAY[-88321]) r');
  PERFORM pg_temp.tb_tjek('en familieregel på en person giver ingen henvisning',NOT private.assertion_binding_current((sk->>'promotion')::uuid)
    AND v_nu=E'(død,t)\n(erhverv,t)\n(vielse,f)',v_nu);
  -- Ingen klient kan nå reglerne, bindingerne eller deres funktioner.
  SELECT string_agg(r||' '||f,', ') INTO v_nu FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY['private.date_span_matches(jsonb,text,text)',
      'private.family_event_binding_ok(uuid)','private.tillaeg_har_ordtegn(text)','private.assertion_binding_current(uuid)','private.binding_value_matches(text,jsonb,text,text)',
      'private.validate_interpretation_promotion_items(jsonb,boolean)']) f WHERE has_function_privilege(r,f,'EXECUTE');
  PERFORM pg_temp.tb_tjek('ingen klient kan kalde funktionerne',v_nu IS NULL,v_nu);
  SELECT string_agg(r||' '||t,', ') INTO v_nu FROM unnest(ARRAY['anon','authenticated','service_role']) r
    CROSS JOIN unnest(ARRAY['private.interpretation_promotion_rule','private.interpretation_promotion','private.interpretation_promotion_rule_line']) t WHERE has_table_privilege(r,t,'SELECT');
  PERFORM pg_temp.tb_tjek('ingen klient kan læse tabellerne',v_nu IS NULL,v_nu);
  -- Revisionen af bogens tekst: gamle bindinger svarer som før, og de nye former er med og afvises ikke.
  v_saet:='SELECT string_agg(target_type||'' ''||promotion_id,'','' ORDER BY promotion_id) FROM private.text_revision_binding_set(ARRAY[%s]::uuid[])';
  EXECUTE format(v_saet,quote_literal(m->>'interpretation_key')) INTO v_nu;
  PERFORM pg_temp.tb_tjek('text_revision_binding_set: den gamle nøgle',v_nu='assertion '||(m->>'promotion'),v_nu);
  EXECUTE format(v_saet,concat_ws(',',quote_literal(m->>'interpretation_key'),quote_literal(d->>'key'),quote_literal(s->>'key'),quote_literal(e->>'key'))) INTO v_nu;
  SELECT string_agg('assertion '||x,',' ORDER BY x::uuid) INTO v_uden FROM unnest(ARRAY[m->>'promotion',d->>'promotion',s->>'promotion',e->>'promotion']) x;
  PERFORM pg_temp.tb_tjek('text_revision_binding_set: også de nye',v_nu=v_uden,v_nu);
  -- Sletningen af bogens tekst: de samme biografier er gyldige med og uden de nye bindinger, og der er mindst én.
  SELECT jsonb_agg(jsonb_build_object('tabel','private.narrative_publication_event','pk',jsonb_build_object('id',v.id)) ORDER BY v.id)::text INTO v_plan
    FROM private.narrative_publication_event v JOIN public.narrative n ON n.id=v.narrative_id WHERE n.subjekt_type='person' AND n.subjekt_id=-88321;
  v_nu:=private.bogtekst_gyldige_udgivelser(v_plan::jsonb)::text;
  v_uden:=pg_temp.tb_efter(format('DELETE FROM private.interpretation_promotion WHERE id IN (%L,%L,%L)',d->>'promotion',s->>'promotion',e->>'promotion'),
            format('SELECT private.bogtekst_gyldige_udgivelser(%L)::text',v_plan),true);
  PERFORM pg_temp.tb_tjek('bogtekst_gyldige_udgivelser',v_nu=v_uden AND cardinality(v_nu::uuid[])=1,v_nu||' / '||v_uden);
  -- Målingens bevis (tools/7b-maaling-ddl/bevis.sql): de to tal er ens, også når et erhverv og en vielse er bundet. Forespørgslerne læses fra filen.
  EXECUTE format('SELECT samlet::text FROM (%s) x',(SELECT j->>'samlet' FROM tb_data WHERE navn='bevis')) INTO v_nu;
  EXECUTE format('SELECT gaeldende::text FROM (%s) x',(SELECT j->>'gaeldende' FROM tb_data WHERE navn='bevis')) INTO v_uden;
  PERFORM pg_temp.tb_tjek('bevis.sql: de to tal er ens',v_nu=v_uden AND v_nu::integer>0,v_nu||' / '||v_uden);
  INSERT INTO tb_ok VALUES ('laesere_uaendret');
END $laesere$;
\echo 'OK laesere_uaendret'

-- ===== vaerktoejer_uaendret =====
-- En gammel kilde med ét forslag og én godkendt fortolkning af fødsel og død. Bagefter får den også forslag og godkendte fortolkninger for de tre nye
-- regler, hver med et faktum, der passer. Kontrolarket må ikke få kort for dem.
DO $kilde$
DECLARE g jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='faelles'); s jsonb; post jsonb; v_fam bigint; n integer;
BEGIN
  INSERT INTO public.person(id,levende,privat,status) VALUES (-88341,false,false,'tb'),(-88342,false,false,'tb');
  s:=pg_temp.f5b_source(-88340);
  post:=pg_temp.f5b_post(-88340,s,'TB2','Cecilie Celsius, f. 1701, d. 1770, bager, g. 1722, skilt 1730.',ARRAY['Cecilie Celsius, f. 1701, d. 1770, bager, g. 1722, skilt 1730.'],-88341,(g->>'actor')::uuid)
        ||jsonb_build_object('src',s);
  PERFORM pg_temp.f2a_event_for_state((post->>'principal')::uuid);
  v_fam:=pg_temp.f5b_family(-88341,-88342,1);
  PERFORM pg_temp.tb_fakta('person',-88341,'fødsel',post,-88340,(g->>'actor')::uuid,'person.birth','"1701"',NULL,'1701','person-birth-v1/property','proposed',false);
  PERFORM pg_temp.tb_fakta('person',-88341,'død',post,-88340,(g->>'actor')::uuid,'person.death','"1770"',NULL,'1770','person-death-v1/property','accepted',false);
  INSERT INTO tb_data VALUES ('kilde',jsonb_build_object('post',post,'fam',v_fam));
END $kilde$;
CREATE TEMP TABLE tb_vaerktoej(runde integer, omfang text, klasser text, maal text, kort jsonb) ON COMMIT DROP;
-- Kortrækkerne udskrives kun, så forespørgslen læses fra filen og pakkes ind.
\set kortsql `sed '$ s/;[[:space:]]*$//' .claude/skills/daa-extract/scripts/interpretation_control_rows.sql`
\o /dev/null
SELECT set_config('daa.control_src','-88340',true);
\ir ../../.claude/skills/daa-extract/scripts/interpretation_control_classification.sql
\ir ../../.claude/skills/daa-extract/scripts/interpretation_promotion_targets.sql
INSERT INTO tb_vaerktoej SELECT 1,'kilden',current_setting('daa.control_result'),current_setting('daa.targets_result'),NULL;
SELECT set_config('daa.control_src','',true);
\ir ../../.claude/skills/daa-extract/scripts/interpretation_control_classification.sql
\ir ../../.claude/skills/daa-extract/scripts/interpretation_promotion_targets.sql
INSERT INTO tb_vaerktoej SELECT 1,'alle',current_setting('daa.control_result'),current_setting('daa.targets_result'),NULL;
CREATE FUNCTION pg_temp.tb_nye(st text) RETURNS void LANGUAGE plpgsql AS $nye$
DECLARE g jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='faelles'); x jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='kilde'); r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('person.occupation','erhverv','property','"bager"','bager',NULL,'person-occupation-v1'),
      ('event.marriage','vielse','event','{"raw":"g. 1722"}',NULL,'1722','event-marriage-v1'),('event.divorce','skilsmisse','event','{"raw":"skilt 1730"}',NULL,'1730','event-divorce-v1')) v(p,t,slags,ord,tekst,dato,regel) LOOP
    PERFORM pg_temp.tb_fakta('person',-88341,r.t,x->'post',-88340,(g->>'actor')::uuid,r.p,r.ord::jsonb,r.tekst,r.dato,r.regel||'/'||r.slags,st,false);
    IF r.slags='event' THEN
      PERFORM pg_temp.tb_fakta('family',(x->>'fam')::bigint,r.t,x->'post',-88340,(g->>'actor')::uuid,r.p,r.ord::jsonb,r.tekst,r.dato,r.regel||'/'||r.slags,st,false);
    END IF;
  END LOOP;
END $nye$;
-- Kortrækkerne måles med kun forslagene: et rettelsesmål kræver, at personen har præcis én påstand af slagsen.
SELECT pg_temp.tb_nye('proposed');
SELECT set_config('daa.control_src','-88340',true);
INSERT INTO tb_vaerktoej SELECT 2,'kort',NULL,NULL,(:kortsql);
-- faktaforslag_maal.sql (rettelsesmål for navngivne forslag): samme forespørgsel, læst fra filen uden dens egen transaktion.
\set faktasql `sed -n '/^WITH ids AS (/,/^  FROM rows;/p' .claude/skills/daa-extract/scripts/faktaforslag_maal.sql | sed '$ s/;$//'`
SELECT set_config('daa.faktaforslag_ids',(SELECT jsonb_agg(id)::text FROM private.interpretation WHERE source_id=-88340),true);
\set src -88340
INSERT INTO tb_vaerktoej SELECT 2,'fakta',NULL,NULL,(:faktasql)->'forslag';
SELECT pg_temp.tb_nye('accepted');
SELECT set_config('daa.control_src','-88340',true);
\ir ../../.claude/skills/daa-extract/scripts/interpretation_control_classification.sql
\ir ../../.claude/skills/daa-extract/scripts/interpretation_promotion_targets.sql
INSERT INTO tb_vaerktoej SELECT 2,'kilden',current_setting('daa.control_result'),current_setting('daa.targets_result'),NULL;
SELECT set_config('daa.control_src','',true);
\ir ../../.claude/skills/daa-extract/scripts/interpretation_control_classification.sql
\ir ../../.claude/skills/daa-extract/scripts/interpretation_promotion_targets.sql
INSERT INTO tb_vaerktoej SELECT 2,'alle',current_setting('daa.control_result'),current_setting('daa.targets_result'),NULL;
\o
DO $vaerktoej$
DECLARE r record; n integer; v text;
BEGIN
  FOR r IN SELECT a.omfang,a.klasser AS k1,b.klasser AS k2,a.maal AS m1,b.maal AS m2 FROM tb_vaerktoej a JOIN tb_vaerktoej b USING (omfang) WHERE a.runde=1 AND b.runde=2 LOOP
    PERFORM pg_temp.tb_tjek('klassifikationen er ens: '||r.omfang,r.k1=r.k2,r.k2);
    PERFORM pg_temp.tb_tjek('målfindingen er ens: '||r.omfang,r.m1=r.m2,r.m2);
  END LOOP;
  SELECT (SELECT count(*) FROM jsonb_array_elements(klasser::jsonb->'items')) INTO n FROM tb_vaerktoej WHERE runde=1 AND omfang='kilden';
  PERFORM pg_temp.tb_tjek('klassifikationen ser fødslen',n=1,n::text);
  SELECT (SELECT count(*) FROM jsonb_array_elements(maal::jsonb->'items')) INTO n FROM tb_vaerktoej WHERE runde=1 AND omfang='kilden';
  PERFORM pg_temp.tb_tjek('målfindingen ser døden',n=1,n::text);
  -- Kortrækkerne viser alle forslag, også dem uden regel, men et rettelsesmål må kun de gamle få.
  SELECT count(*),string_agg(DISTINCT x->>'predicate',',') FILTER (WHERE x->>'rettelse_maal' IS NOT NULL) INTO n,v FROM tb_vaerktoej t,jsonb_array_elements(t.kort) x WHERE omfang='kort';
  PERFORM pg_temp.tb_tjek('kun de gamle forslag har et rettelsesmål',n=6 AND v='person.birth',n||' '||coalesce(v,'ingen'));
  SELECT string_agg(DISTINCT x->>'predicate',',') FILTER (WHERE x->>'rettelse_maal' IS NOT NULL),count(*) INTO v,n FROM tb_vaerktoej t,jsonb_array_elements(t.kort) x WHERE omfang='fakta';
  PERFORM pg_temp.tb_tjek('faktaforslag_maal: kun de gamle forslag har et mål',n>=5 AND v='person.birth,person.death',n||' '||coalesce(v,'ingen'));
  INSERT INTO tb_ok VALUES ('vaerktoejer_uaendret');
END $vaerktoej$;
\echo 'OK vaerktoejer_uaendret'

-- ===== binding_kun_skriver =====
DO $skriver$
DECLARE g jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='faelles'); x jsonb:=(SELECT x.j FROM tb_data x WHERE x.navn='kilde'); u jsonb; f jsonb; v text; n bigint; r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES ('en familie','family',(x->>'fam')::bigint,'event.marriage','vielse','g. 1722','1722'),('en skilsmisse','family',(x->>'fam')::bigint,'event.divorce','skilsmisse','skilt 1730','1730'),
      ('en person','person',-88341,'event.marriage','vielse','g. 1722','1722'),('en familie med andre ord','family',(x->>'fam')::bigint,'event.marriage','vielse','g. 1722','1999')) v(navn,slags,id,p,t,ord,dato) LOOP
    u:=pg_temp.tb_fakta(r.slags,r.id,r.t,x->'post',-88340,(g->>'actor')::uuid,r.p,jsonb_build_object('raw',r.ord),NULL,r.dato,'-/event','accepted',false);
    SELECT count(*) INTO n FROM private.interpretation_promotion;
    PERFORM set_config('request.jwt.claim.sub',g->>'actor',true);
    SET LOCAL ROLE authenticated;
    f:=public.red_preview_interpretation_promotions(u->'items');
    v:='ingen fejl';
    BEGIN
      PERFORM public.red_promote_interpretations_batch(u->'items',f->>'preview_hash');
    EXCEPTION WHEN raise_exception THEN v:=SQLERRM;
    END;
    RESET ROLE;
    PERFORM set_config('request.jwt.claim.sub','',true);
    PERFORM pg_temp.tb_tjek('redaktionens vej afviser '||r.navn,v='EVIDENCE_PROMOTION_FAMILY_EVENT_WRITER' AND f#>>'{items,0,reason_code}'=v AND (f#>>'{items,0,eligible}')='false',v||' '||f::text);
    PERFORM pg_temp.tb_tjek('intet er skrevet',n=(SELECT count(*) FROM private.interpretation_promotion));
  END LOOP;
  INSERT INTO tb_ok VALUES ('binding_kun_skriver');
END $skriver$;
\echo 'OK binding_kun_skriver'
SET CONSTRAINTS ALL IMMEDIATE;
\pset format unaligned
\pset tuples_only on
SELECT 'OK tillaeg-binding ('||count(*)||')' FROM tb_ok;
ROLLBACK;
