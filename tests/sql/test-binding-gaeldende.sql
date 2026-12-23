-- import-maaling: private.assertion_binding_current(uuid) skal svare præcis som før, men slå promotionens ene fortolkning op i stedet for at sortere
-- hele fortolkningstabellen. Den gamle krop står ordret nedenfor (md5 = prods før blokken) og køres på de samme rækker:
--   udfald    ét svar pr. gren af betingelsen (gældende, forældet, afvist, uden promotion, ukendt id, flere fortolkninger m.fl.), og gammel = ny
--   maengde   gammel = ny for en stikprøve af promotions i en fyldt tabel
--   opslag    ny krop læser få rækker, uanset hvor mange fortolkninger der er (rød mod den gamle krop)
-- Kun opdigtede data. Én transaktion, der rulles tilbage. Kør: psql -v ON_ERROR_STOP=1 -f tests/sql/test-binding-gaeldende.sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL client_min_messages=notice;
CREATE FUNCTION pg_temp.binding_gammel(p_promotion_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE p.id=p_promotion_id AND p.target_type='assertion'
       AND f.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
       AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
  )
$$;
CREATE FUNCTION pg_temp.bg_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'BINDING_TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
SELECT pg_temp.bg_tjek('den gamle krop er prods',(SELECT md5(prosrc) FROM pg_proc WHERE oid='pg_temp.binding_gammel(uuid)'::regprocedure)='a9f1bf5f87bd104c470159fd511a63f4');
CREATE FUNCTION pg_temp.bg_u(p_slags integer,p_n integer) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('13000000-0000-0000-'||lpad(p_slags::text,4,'0')||'-'||lpad(p_n::text,12,'0'))::uuid
$$;

SET LOCAL session_replication_role=replica;   -- fixturen skriver rækkerne direkte
INSERT INTO public.source(id,titel,udgave,aar,slags) VALUES (-7480,'Fixture binding','synthetic','1900','DAA-udgave');
INSERT INTO private.extraction_run(id,source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (pg_temp.bg_u(1,1),-7480,'bg','fixture','fixture','fixture',repeat('1',64),'{}');
-- Én gren: person, persona, faktum med påstand, en eller flere versioner af én fortolkning og promotion(er). o: afvigelserne fra den gyldige gren.
CREATE FUNCTION pg_temp.bg_gren(p_n integer,o jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_p bigint:=-7480000-p_n; v_a bigint:=-7480000-p_n; v_raw text:='1. jan 1800'; v_st text; v_v integer:=0; v_status text[];
BEGIN
  INSERT INTO public.person(id,levende,privat,status) VALUES (v_p,false,false,'bg'),(v_p-500000,false,false,'bg');
  INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) VALUES (pg_temp.bg_u(2,p_n),-7480,'bg:'||p_n,pg_temp.bg_u(1,1));
  IF o->>'identitet' IS DISTINCT FROM 'ingen' THEN
    INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
      VALUES (pg_temp.bg_u(2,p_n),CASE WHEN o->>'identitet'='anden' THEN v_p-500000 ELSE v_p END,'accepted',1,'{"fixture":"bg"}',pg_temp.bg_u(1,2),'fixture',now());
  END IF;
  INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (v_a,'person',v_p,coalesce(o->>'faktatype','fødsel'));
  INSERT INTO public.assertion(id,target_type,target_id,date_raw) VALUES (v_a,coalesce(o->>'paastand','fact'),v_a,coalesce(o->>'vaerdi',v_raw));
  v_status:=ARRAY(SELECT jsonb_array_elements_text(coalesce(o->'versioner','["accepted"]')));
  FOREACH v_st IN ARRAY v_status LOOP
    v_v:=v_v+1;
    INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
        derivation_kind,confidence,status,method,extraction_run_id,supersedes_id,decided_by,decided_by_name,decided_at,decision_evidence)
      SELECT pg_temp.bg_u(2+v_v,p_n),pg_temp.bg_u(8,p_n),v_v,-7480,pg_temp.bg_u(2,p_n),'property','person.birth',to_jsonb(v_raw),'fixture','source_statement',1,
             v_st,'fixture',pg_temp.bg_u(1,1),CASE WHEN v_v>1 THEN pg_temp.bg_u(1+v_v,p_n) END,CASE WHEN v_st<>'proposed' THEN pg_temp.bg_u(1,2) END,
             CASE WHEN v_st<>'proposed' THEN 'fixture' END,CASE WHEN v_st<>'proposed' THEN now() END,
             CASE WHEN v_st<>'proposed' THEN '{"basis":"fixture"}'::jsonb ELSE '{}'::jsonb END;
    -- promoveret: hvilke versioner der har en promotion (standard: den første).
    IF coalesce(o->'promoveret','[1]') @> to_jsonb(v_v) THEN
      INSERT INTO private.interpretation_promotion(id,interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
        VALUES (pg_temp.bg_u(10+v_v,p_n),pg_temp.bg_u(2+v_v,p_n),CASE WHEN o->>'regel'='ingen' THEN NULL ELSE 'person-birth-v1' END,
                CASE WHEN o->>'regel'='ingen' THEN NULL WHEN o->>'regel'='ukendt version' THEN 99 ELSE 1 END,coalesce(o->>'maal','assertion'),v_a,
                '{"fixture":"bg"}',pg_temp.bg_u(1,2),'fixture');
    END IF;
  END LOOP;
END $$;
CREATE TEMP TABLE bg_sag(n integer,navn text,o jsonb,version integer,forventet boolean) ON COMMIT DROP;
INSERT INTO bg_sag VALUES
  (1,'gældende','{}',1,true),
  (2,'gældende: tredje version accepteret','{"versioner":["proposed","superseded","accepted"],"promoveret":[3]}',3,true),
  (3,'forældet: promotion på en ældre version, den nyeste accepteret','{"versioner":["accepted","accepted"],"promoveret":[1,2]}',1,false),
  (3,'flere fortolkninger: samme nøgle, den nyeste version',NULL,2,true),
  (4,'afvist af en nyere version','{"versioner":["accepted","rejected"]}',1,false),
  (5,'afvist selv','{"versioner":["rejected"]}',1,false),
  (6,'forældet (superseded) af en kildetekst-revision','{"versioner":["accepted","superseded"]}',1,false),
  (7,'uafklaret','{"versioner":["accepted","unresolved"]}',1,false),
  (8,'kun foreslået','{"versioner":["proposed"]}',1,false),
  (9,'genåbnet: nyere forslag','{"versioner":["accepted","proposed"]}',1,false),
  (10,'uden promotion (intet id at slå op)','{"promoveret":[]}',1,false),
  (11,'ukendt regelversion','{"regel":"ukendt version"}',1,false),
  (12,'uden regel','{"regel":"ingen"}',1,false),
  (13,'målet er ikke en påstand','{"maal":"person"}',1,false),
  (14,'påstanden hører ikke til et faktum','{"paastand":"relation"}',1,false),
  (15,'forkert faktatype','{"faktatype":"død"}',1,false),
  (16,'identitet mangler','{"identitet":"ingen"}',1,false),
  (17,'identitet på en anden person','{"identitet":"anden"}',1,false),
  (18,'påstandens værdi er rettet','{"vaerdi":"2. jan 1800"}',1,false);
SELECT count(pg_temp.bg_gren(n,o)) AS grene FROM bg_sag WHERE o IS NOT NULL \gset
-- Fyld: 4000 gyldige bindinger med hver to versioner, så en krop, der læser hele tabellen, kan måles.
DO $fyld$
BEGIN
  INSERT INTO public.person(id,levende,privat,status) SELECT -7490000-g,false,false,'bg' FROM generate_series(1,4000) g;
  INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) SELECT pg_temp.bg_u(2,100000+g),-7480,'bg:f'||g,pg_temp.bg_u(1,1) FROM generate_series(1,4000) g;
  INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
    SELECT pg_temp.bg_u(2,100000+g),-7490000-g,'accepted',1,'{"fixture":"bg"}',pg_temp.bg_u(1,2),'fixture',now() FROM generate_series(1,4000) g;
  INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT -7490000-g,'person',-7490000-g,'fødsel' FROM generate_series(1,4000) g;
  INSERT INTO public.assertion(id,target_type,target_id,date_raw) SELECT -7490000-g,'fact',-7490000-g,'f'||g FROM generate_series(1,4000) g;
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
      derivation_kind,confidence,status,method,extraction_run_id,supersedes_id,decided_by,decided_by_name,decided_at,decision_evidence)
    SELECT pg_temp.bg_u(2+v,100000+g),pg_temp.bg_u(8,100000+g),v,-7480,pg_temp.bg_u(2,100000+g),'property','person.birth',to_jsonb('f'||g),'fixture','source_statement',1,
           CASE WHEN g%7=0 AND v=2 THEN 'rejected' ELSE 'accepted' END,'fixture',pg_temp.bg_u(1,1),CASE WHEN v=2 THEN pg_temp.bg_u(3,100000+g) END,pg_temp.bg_u(1,2),'fixture',now(),'{"basis":"fixture"}'
      FROM generate_series(1,4000) g,generate_series(1,2) v;
  INSERT INTO private.interpretation_promotion(id,interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
    SELECT pg_temp.bg_u(10+v,100000+g),pg_temp.bg_u(2+v,100000+g),'person-birth-v1',1,'assertion',-7490000-g,'{"fixture":"bg"}',pg_temp.bg_u(1,2),'fixture'
      FROM generate_series(1,4000) g,generate_series(1,2) v;
END $fyld$;
SET LOCAL session_replication_role=origin;
ANALYZE private.interpretation; ANALYZE private.interpretation_promotion; ANALYZE public.assertion; ANALYZE public.fact; ANALYZE private.source_persona_identity;

-- udfald: hvert svar er det forventede, og den gamle krop svarer det samme.
DO $udfald$
DECLARE r record; v_ny boolean; v_gl boolean;
BEGIN
  FOR r IN SELECT * FROM bg_sag ORDER BY n,version LOOP
    v_ny:=private.assertion_binding_current(pg_temp.bg_u(10+r.version,r.n)); v_gl:=pg_temp.binding_gammel(pg_temp.bg_u(10+r.version,r.n));
    IF v_ny IS DISTINCT FROM r.forventet OR v_gl IS DISTINCT FROM r.forventet THEN
      RAISE EXCEPTION 'BINDING_TEST_FAILED: % (ny %, gammel %, forventet %)',r.navn,v_ny,v_gl,r.forventet;
    END IF;
    RAISE NOTICE 'OK %',r.navn;
  END LOOP;
  PERFORM pg_temp.bg_tjek('ukendt id giver false',private.assertion_binding_current('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false
    AND pg_temp.binding_gammel('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false);
  PERFORM pg_temp.bg_tjek('NULL giver false',private.assertion_binding_current(NULL) IS NOT DISTINCT FROM false AND pg_temp.binding_gammel(NULL) IS NOT DISTINCT FROM false);
END $udfald$;

-- maengde: en fast stikprøve af alle promotions, også dem basen har i forvejen (den gamle krop er for langsom til alle).
DO $maengde$
DECLARE v_n integer; v_uens integer; v_ja integer;
BEGIN
  WITH stik AS (SELECT p.id FROM private.interpretation_promotion p ORDER BY md5(p.id::text) LIMIT 60),
       sv AS (SELECT private.assertion_binding_current(s.id) AS ny,pg_temp.binding_gammel(s.id) AS gl FROM stik s)
  SELECT count(*),count(*) FILTER (WHERE ny IS DISTINCT FROM gl),count(*) FILTER (WHERE ny) INTO v_n,v_uens,v_ja FROM sv;
  PERFORM pg_temp.bg_tjek('stikprøve af 60: gammel = ny, med både ja og nej',v_n=60 AND v_uens=0 AND v_ja BETWEEN 1 AND 59);
END $maengde$;

-- opslag: rækker læst i kroppens egen plan (generisk, som i en SQL-funktion). Den gamle krop læser hele fortolkningstabellen for hvert kald.
-- Målt på en forældet binding: dér kan en læsning i nøgleorden ikke stoppe ved det første fund, så tallet ikke afhænger af, hvilke rækker basen ellers har.
CREATE FUNCTION pg_temp.bg_raekker(p_fn regprocedure,p_id uuid) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_plan json; v_n bigint;
BEGIN
  SET LOCAL plan_cache_mode=force_generic_plan;
  EXECUTE 'PREPARE bg_krop(uuid) AS '||(SELECT regexp_replace(prosrc,'\mp_promotion_id\M','$1','g') FROM pg_proc WHERE oid=p_fn);
  EXECUTE format('EXPLAIN (ANALYZE,FORMAT JSON) EXECUTE bg_krop(%L)',p_id) INTO v_plan;
  DEALLOCATE bg_krop;
  WITH RECURSIVE k(j) AS (SELECT v_plan::jsonb#>'{0,Plan}' UNION ALL SELECT x FROM k,LATERAL jsonb_array_elements(coalesce(k.j->'Plans','[]'::jsonb)) x)
  SELECT sum((j->>'Actual Rows')::numeric*(j->>'Actual Loops')::numeric)::bigint INTO v_n FROM k;
  RETURN v_n;
END $$;
DO $opslag$
DECLARE v_ny bigint:=pg_temp.bg_raekker('private.assertion_binding_current(uuid)'::regprocedure,pg_temp.bg_u(11,100007));
  v_gl bigint:=pg_temp.bg_raekker('pg_temp.binding_gammel(uuid)'::regprocedure,pg_temp.bg_u(11,100007));
BEGIN
  RAISE NOTICE 'rækker i planen for ét kald: gammel %, ny %',v_gl,v_ny;
  PERFORM pg_temp.bg_tjek('den gamle krop læser hele tabellen (målingen kan skelne)',v_gl>=8000);
  PERFORM pg_temp.bg_tjek('ét opslag læser få rækker',v_ny<=60);
END $opslag$;
ROLLBACK;
\echo OK test-binding-gaeldende
