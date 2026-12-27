-- Opdigtet fixture til tillægskernen (#883, docs/superpowers/plans/2026-12-26-tillaegskerne.md). Indlæses i en disponibel base.
-- Prøvegruppen styrer fixturtransaktionen. Alle navne, datoer og steder er opdigtede.
--
-- Grundlaget: en import skrevet af de rigtige writere, udgivet, og med fristen registreret lukket. Den har fem døde (tl-fm-a og hustruen
-- tl-hustru med to børn, og tl-fk med navn og fødsel). Oven på den står det, databasen »ellers kender«:
--   tl-alias   død; samme person som tl-fk (en post i en ældre udgave)
--   tl-eva     nulevende; medlem af to linjer med hver sit slægtsnavn; gift med tl-finn; ejer godset
--   tl-finn    nulevende   tl-gro  nulevende; barn af tl-eva og tl-finn   tl-hans  nulevende; gift med tl-c1 (importens barn)
--   tl-fam     importens familie   tl-fam-eva, tl-fam-hans  vielser med dato, kilde og konklusion
--   tl-gods, tl-org, tl-sted og et af hver uden for målet (tl-gods-ude, tl-org-ude, tl-sted-ude); tl-ude er en person uden for målet,
--   der også ejer tl-gods og har familien tl-fam-ude.
-- pg_temp.tl(navn) giver id'et. pg_temp.tl_maal() giver målet, som et ark ville have det: kun det, arket selv nævner. tl-alias, familierne
-- tl-fam-eva og tl-fam-hans, medlemsrækkerne og alt under personerne skal serveren selv finde.
\ir fortryd-alt.sql
CREATE TEMP TABLE tl_id(navn text PRIMARY KEY, id bigint NOT NULL);
CREATE FUNCTION pg_temp.tl(p_navn text) RETURNS bigint LANGUAGE plpgsql STABLE AS $$
DECLARE v bigint;
BEGIN
  SELECT id INTO STRICT v FROM pg_temp.tl_id WHERE navn=p_navn;
  RETURN v;
END $$;

SELECT pg_temp.ak_alt(970) AS tl_s \gset
SELECT set_config('tl.import',:'tl_s'::jsonb->>'import',true) IS NOT NULL AS tl_sat \gset
INSERT INTO tl_id
  SELECT CASE key WHEN 'fm-a' THEN 'tl-fm-a' WHEN 'fm-a#1' THEN 'tl-hustru' WHEN 'fm-c1' THEN 'tl-c1' WHEN 'fm-c2' THEN 'tl-c2' ELSE 'tl-fk' END, value::bigint
    FROM jsonb_each_text(:'tl_s'::jsonb->'personer')
  UNION ALL SELECT 'tl-fam',(:'tl_s'::jsonb->>'familie')::bigint;
DO $tl_udgiv$
DECLARE v_import uuid:=current_setting('tl.import')::uuid;
BEGIN
  PERFORM pg_temp.ak_overgang(v_import,'activate','tl-udgiv');
  -- Fristen lukkes, som den blev i 7b: en redaktør har rettet en af importens personer.
  PERFORM pg_temp.vi_fremmed(pg_temp.tl('tl-fk'));
  PERFORM public.red_luk_import_vindue(v_import);
  IF NOT EXISTS (SELECT 1 FROM private.creation_import WHERE id=v_import AND status='publiceret' AND vindue_lukket_at IS NOT NULL) THEN
    RAISE EXCEPTION 'TILLAEG_FIXTUR: grundlaget er ikke udgivet med lukket frist';
  END IF;
END $tl_udgiv$;

INSERT INTO tl_id VALUES ('tl-alias',-97001),('tl-ude',-97002),('tl-eva',-97011),('tl-finn',-97012),('tl-gro',-97013),('tl-hans',-97014),
  ('tl-fam-eva',-97021),('tl-fam-hans',-97022),('tl-fam-ude',-97023),('tl-gods',-97031),('tl-gods-ude',-97032),('tl-org',-97041),('tl-org-ude',-97042),
  ('tl-sted',-97051),('tl-sted-ude',-97052);
INSERT INTO public.source(id,titel,udgave,slags,import_key) VALUES (-97091,'Malurtens ældre prøvebog','fixture-tillaeg','DAA-udgave','tillaeg-fixture');
-- En ny årgang uden import: dens bogtekst må slettes igen, som et tillæg med ny bogtekst kræver.
INSERT INTO public.source(id,titel,udgave,slags,import_key) VALUES (-97092,'Malurtens nyeste prøvebog','fixture-tillaeg-ny','DAA-udgave','tillaeg-fixture-ny');
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-97092,'opdigtet kilde til prøverne');
INSERT INTO public.slaegt(id,navn,sorteringsnavn,slug) VALUES (-97081,'Pilekvist','Pilekvist','tillaeg-pilekvist');
INSERT INTO public.lineage(id,source_id,kode,navn,slaegtsnavn) VALUES (-97082,-97091,'A','Den ældre linje','Pilekvist'),(-97083,-97091,'B','Den yngre linje','Birkekvist');
INSERT INTO public.person(id,staged,levende,privat,koen) VALUES (-97001,false,false,false,'mand'),(-97002,false,false,false,'mand'),
  (-97011,false,true,false,'kvinde'),(-97012,false,true,false,'mand'),(-97013,false,true,false,'kvinde'),(-97014,false,true,false,'mand');
INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (-97011,-97082,'member'),(-97011,-97083,'member');
INSERT INTO public.place(id,navn,type,lat,lon,koord_kilde,koord_sikkerhed) VALUES (-97051,'Pilekær','by',55.123456789012345,10.1,'redaktoer','sikker'),
  (-97052,'Birkemose','by',NULL,NULL,NULL,NULL);
INSERT INTO public.estate(id,navn,slags) VALUES (-97031,'Pilegaard','gård'),(-97032,'Birkegaard','stamhus');
INSERT INTO public.organisation(id,navn,slags) VALUES (-97041,'Prøveregimentet','regiment'),(-97042,'Prøveamtet','amt');
INSERT INTO public.family(id,type) VALUES (-97021,'vielse'),(-97022,'vielse'),(-97023,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (-97021,-97011,'partner',1),(-97021,-97012,'partner',1),
  (-97021,-97013,'barn',NULL),(-97022,pg_temp.tl('tl-c1'),'partner',1),(-97022,-97014,'partner',1),(-97023,-97002,'partner',1);

-- Et faktum eller en relation med én påstand, én citation og én konklusion.
CREATE FUNCTION pg_temp.tl_evidens(p_maaltype text,p_maal bigint,p_tekst text,p_dato text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max)
  VALUES (p_maaltype,p_maal,p_tekst,p_dato,make_date(p_dato::integer,1,1),make_date(p_dato::integer,12,31)) RETURNING id INTO v;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (v,-97091,'7','Prøvebogen s. 7');
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_naar) VALUES (p_maaltype,p_maal,v,'afklaret','2026-12-01');
END $$;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype,sted_id) VALUES (-97101,'person',-97001,'navn',NULL),(-97102,'person',-97011,'navn',NULL),
  (-97103,'person',-97012,'navn',NULL),(-97104,'person',-97013,'fødsel',-97051),(-97105,'family',-97021,'vielse',NULL),(-97106,'family',-97022,'vielse',-97051),
  (-97107,'person',-97002,'navn',NULL);
SELECT pg_temp.tl_evidens('fact',x.id,x.tekst,x.dato) IS NULL AS tl_f FROM (VALUES (-97101,'Testo Prøve',NULL),(-97102,'Eva Prøve',NULL),(-97103,'Finn Prøve',NULL),
  (-97104,NULL,'1990'),(-97105,NULL,'1985'),(-97106,NULL,'1988'),(-97107,'Ude Prøve',NULL)) x(id,tekst,dato) \g /dev/null
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES
  (-97201,'person',-97001,'person',pg_temp.tl('tl-fk'),'samme_som',NULL),(-97202,'person',-97011,'estate',-97031,'ejer','1986-1999'),
  (-97203,'person',-97011,'organisation',-97041,'embede','1987'),(-97204,'person',-97002,'estate',-97031,'ejer','1970-1986');
SELECT pg_temp.tl_evidens('relation',x.id,x.tekst,NULL) IS NULL AS tl_r FROM (VALUES (-97202,'1986-1999'),(-97203,'1987'),(-97204,'1970-1986')) x(id,tekst) \g /dev/null
SELECT set_config('app.change_set_id','',true) IS NOT NULL AS tl_nulstillet \gset

CREATE FUNCTION pg_temp.tl_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'personer',(SELECT jsonb_agg(id ORDER BY id) FROM pg_temp.tl_id WHERE navn IN ('tl-fm-a','tl-hustru','tl-c1','tl-c2','tl-fk','tl-eva','tl-finn','tl-gro','tl-hans')),
    'familier',jsonb_build_array(pg_temp.tl('tl-fam')),'godser',jsonb_build_array(pg_temp.tl('tl-gods')),
    'organisationer',jsonb_build_array(pg_temp.tl('tl-org')),'steder',jsonb_build_array(pg_temp.tl('tl-sted')),
    'fortolkninger','["00000000-0000-4000-8000-000000000097"]'::jsonb)
$$;

-- Prøvernes to tjek.
CREATE FUNCTION pg_temp.ts_tjek(p_navn text,p_ok boolean,p_detalje text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'TILLAEG_KERNE_FAILED: %',p_navn USING DETAIL=coalesce(p_detalje,''); END IF;
END $$;
-- Kaldet p_sql skal give fejlen p_kode; giver DETAIL.
CREATE FUNCTION pg_temp.ts_fejl(p_navn text,p_sql text,p_kode text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_besked text:='ingen fejl'; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_besked=MESSAGE_TEXT, v_detail=PG_EXCEPTION_DETAIL;
  END;
  PERFORM pg_temp.ts_tjek(p_navn,v_besked=p_kode,v_besked);
  -- Et ændret vist felt nævnes med person og feltnavn. Indholdet må aldrig stå i en fejl: det kan være om et nulevende menneske.
  IF p_kode='TILLAEG_VISNING_AENDRET' THEN
    PERFORM pg_temp.ts_tjek(p_navn||': person og felt, intet indhold',coalesce(v_detail,'') ~ '^(element=[a-z0-9:-]+ )?person_id=-?[0-9]+ felt=visning_[a-z_]+(,visning_[a-z_]+)*$',v_detail);
  END IF;
  RETURN v_detail;
END $$;
