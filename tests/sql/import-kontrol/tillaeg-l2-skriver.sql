-- Trinnet faktum for de øvrige oplysninger (#883, docs/superpowers/plans/2026-12-31-7b-l2-skriver.md, opgave 2). Læses kun af gruppen l2 i
-- tests/sql/test-tillaeg-kerne.sql, som giver hjælperne (ar_*, tf_*, tg_*, tl_*); tests/sql/test-tillaeg-l2.sh kører den på sin egen base:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=l2 -f tests/sql/test-tillaeg-kerne.sql
-- Alle navne, steder og datoer er opdigtede. Fixturen committes, så låsekaldet kan stå først i sin transaktion.
--   -96101 A  død; får leveår, dåb, begravelse, to tilnavne, to ordener og vielsen     -96102 B  død; As ægtefælle
--   -96103 C  død med fødselsår (får aldrig »nævnt«-år)                               -96104 D  død; dubletten -96105 har leveår
--   -96106 E  død; har i forvejen leveår, dåb uden sted og begravelse med sted
--   -96107 F  død uden familie; får kun leveår
CREATE TEMP TABLE tl2_sag(navn text PRIMARY KEY, nr integer NOT NULL, praedikat text NOT NULL, ord jsonb NOT NULL,
  fra text, til text, kval text, sikker text, regel text, sted bigint);
CREATE TEMP TABLE tl2_kvittering(navn text PRIMARY KEY, payload jsonb NOT NULL, svar jsonb NOT NULL);
INSERT INTO public.person(id,levende,privat,staged) VALUES
  (-96101,false,false,false),(-96102,false,false,false),(-96103,false,false,false),(-96104,false,false,false),(-96105,false,false,false),
  (-96106,false,false,false),(-96107,false,false,false);
INSERT INTO public.family(id,type) VALUES (-96111,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-96111,-96101,'partner','sikker'),(-96111,-96102,'partner','sikker');
INSERT INTO public.place(id,navn,type) VALUES (-96123,'Kvisteby','by'),(-96122,'Skyggeslette','by'),(-96121,'Prøvelund','by');
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-96141,'person',-96105,'person',-96104,'samme_som');
-- Det, databasen kender i forvejen. A og B har hver ét dateret faktum, så deres »nævnt«-år kan ses komme tilbage efter en fortrydelse.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype,sted_id) VALUES
  (-96131,'person',-96101,'erhverv',NULL),(-96132,'person',-96102,'erhverv',NULL),(-96133,'person',-96103,'fødsel',NULL),
  (-96134,'person',-96105,'floruit',NULL),(-96135,'person',-96106,'floruit',NULL),(-96136,'person',-96106,'dåb',NULL),
  (-96137,'person',-96106,'begravelse',-96121);
SELECT pg_temp.tl_evidens('fact',x.id,x.tekst,x.dato) IS NULL AS tl2_f FROM (VALUES (-96131,'Møller','1615'),(-96132,'Væver','1640'),
  (-96133,NULL,'1700'),(-96134,'nævnes i Kvisteby',NULL),(-96135,'nævnes i Kvisteby',NULL),(-96136,'døbt i Kvisteby',NULL),
  (-96137,'begr. i Prøvelund',NULL)) x(id,tekst,dato) \g /dev/null
-- Også et tilbagetrukket leveår på dubletten er et leveår.
UPDATE public.conclusion SET status='tilbagetrukket' WHERE target_type='fact' AND target_id=-96134;
SELECT pg_temp.tf_post(96100+n,-96100-n) FROM unnest(ARRAY[1,2,3,4,6,7]) n \g /dev/null
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s JOIN tf_poster p ON s.source_persona_id=(p.post->>'principal')::uuid;

INSERT INTO tl2_sag VALUES
  ('a-floruit',96101,'person.floruit','"nævnes 1612-31 i Prøvelund"','1612-01-01','1631-12-31','floruit',NULL,'datolaesning-v1',NULL),
  ('a-floruit-2',96101,'person.floruit','"nævnes 1650"','1650-01-01','1650-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('a-daab',96101,'person.baptism','"døbt 3. maj 1601"','1601-05-03','1601-05-03',NULL,NULL,'datolaesning-v1',-96121),
  ('a-begravelse',96101,'person.burial','"begr. 25. s.m."','1670-06-25','1670-06-25',NULL,'uncertain','datolaesning-sammenhaeng-v1',-96122),
  ('a-tilnavn-1',96101,'person.byname','"den Lange"',NULL,NULL,NULL,NULL,NULL,NULL),
  ('a-tilnavn-2',96101,'person.byname','"Kvasten"',NULL,NULL,NULL,NULL,NULL,NULL),
  ('a-orden-1',96101,'person.decoration','"Ridder af den opdigtede Stjerne"',NULL,NULL,NULL,NULL,NULL,NULL),
  ('a-orden-2',96101,'person.decoration','"Den opdigtede Fortjenstmedalje"',NULL,NULL,NULL,NULL,NULL,NULL),
  ('a-titel',96101,'person.title','"baron"',NULL,NULL,NULL,NULL,NULL,NULL),
  ('a-erhverv',96101,'person.occupation','"Kvastbinder"',NULL,NULL,NULL,NULL,NULL,NULL),
  ('a-foedsel',96101,'person.birth','"1599"','1599-01-01','1599-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('a-vielse',96101,'event.marriage','{"raw":"g. 4. maj 1625 i Prøvelund"}',NULL,NULL,NULL,NULL,NULL,NULL),
  ('c-floruit',96103,'person.floruit','"nævnes 1731"','1731-01-01','1731-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('d-floruit',96104,'person.floruit','"nævnes 1688"','1688-01-01','1688-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('e-floruit',96106,'person.floruit','"nævnes 1699"','1699-01-01','1699-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('e-daab',96106,'person.baptism','"døbt 1680"','1680-01-01','1680-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('e-begravelse',96106,'person.burial','"begr. 1702"','1702-01-01','1702-12-31',NULL,NULL,'datolaesning-v1',NULL),
  ('f-floruit',96107,'person.floruit','"nævnes 1720"','1720-01-01','1720-12-31',NULL,NULL,'datolaesning-v1',NULL);

SELECT pg_temp.ar_profil('l2-ny',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.floruit','person.baptism','person.burial',
  'person.byname','person.decoration','person.title','person.occupation','person.birth','event.marriage']))) \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til prøven af de øvrige oplysninger');
SELECT pg_temp.ar_import('l2-ny','l2-ny') \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('l2-ny'),$q$
  SELECT pg_temp.tf_forslag(s.navn,s.nr,s.praedikat,s.ord) FROM tl2_sag s ORDER BY s.navn COLLATE "C"
$q$) \g /dev/null

-- Payloaden, som pakken skriver den: sted_id kun, når der er et sted.
CREATE FUNCTION pg_temp.tl2_payload(p_navn text,p_maal bigint DEFAULT NULL) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('person_id',p.person_id,'rule','person-'||split_part(s.praedikat,'.',2)||'-v1',
    'udfald',CASE WHEN p_maal IS NULL THEN 'nyt' ELSE 'paastand' END,'fact_id',p_maal,'maa_aendre_visning',false,
    'date_min',s.fra,'date_max',s.til,'date_qualifier',s.kval,'date_certainty',s.sikker,'date_regel',s.regel)
    ||CASE WHEN s.sted IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('sted_id',s.sted) END
  FROM tl2_sag s JOIN tf_poster p ON p.nr=s.nr WHERE s.navn=p_navn
$$;
CREATE FUNCTION pg_temp.tl2_vielse() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('family_id',-96111,'bevis',jsonb_build_object('art','persona','persona_id',pg_temp.tf_persona(96102)),'sted_id',NULL,
    'dato',jsonb_build_object('char_from',3,'char_to',14,'date_min','1625-05-04','date_max','1625-05-04','date_qualifier',NULL,
      'date_certainty',NULL,'date_regel','datolaesning-v1'))
$$;
CREATE FUNCTION pg_temp.tl2_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tf_maal()||'{"familier":[-96111],"steder":[-96123,-96122,-96121]}'::jsonb
$$;
CREATE FUNCTION pg_temp.tl2_ark(p_import uuid,p_med text[],p_disp jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_ark(p_import,p_med,p_disp)||jsonb_build_object('vielser_i_kilden',
    (SELECT count(*) FROM tf_forslag WHERE navn=ANY(p_med) AND praedikat='event.marriage'))
$$;
CREATE FUNCTION pg_temp.tl2_skriv(p_import uuid,p_navn text,p_payload jsonb,p_replay boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_beslut(p_import,CASE WHEN praedikat LIKE 'event.%' THEN 'vielse' ELSE 'faktum' END,noegle::text,p_payload,p_replay)
  FROM tf_forslag WHERE navn=p_navn
$$;
-- Alt, trinnet skriver i, og de rækker, det kan tænkes at røre.
CREATE FUNCTION pg_temp.tl2_raekker() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(f ORDER BY id) FROM public.fact f),(SELECT jsonb_agg(a ORDER BY id) FROM public.assertion a),
    (SELECT jsonb_agg(c ORDER BY id) FROM public.conclusion c),(SELECT jsonb_agg(c ORDER BY id) FROM public.citation c),
    (SELECT jsonb_agg(p ORDER BY id) FROM private.interpretation_promotion p),(SELECT jsonb_agg(s ORDER BY id) FROM public.place s),
    (SELECT jsonb_agg(p ORDER BY id) FROM public.person p))
$$;
CREATE FUNCTION pg_temp.tl2_floruit() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_object_agg(id,visning_floruit) FROM public.person WHERE id BETWEEN -96107 AND -96101
$$;
CREATE TEMP TABLE tl2_foer AS SELECT pg_temp.tl2_raekker() AS raekker,pg_temp.tl2_floruit() AS floruit;
SELECT pg_temp.ts_tjek('»nævnt«-år før tillægget',floruit='{"-96101":"1615","-96102":"1640","-96103":null,"-96104":null,"-96105":null,"-96106":null,"-96107":null}',floruit::text)
  FROM tl2_foer \g /dev/null
SELECT pg_temp.ts_tjek('C har et fødselsår',(SELECT visning_foedt='1700' FROM public.person WHERE id=-96103)) \g /dev/null
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

-- Ét forslag: godkend, accepter (p_foerst skrives først i samme udgivelse), og prøv kaldet. Alt rulles tilbage. p_kode NULL: kaldet skal lykkes.
CREATE FUNCTION pg_temp.tl2_proev(p_tjek text,p_navn text,p_payload jsonb,p_kode text,p_foerst text DEFAULT NULL,p_sql text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l2-ny'); v_foer jsonb; v_detail text; q jsonb;
BEGIN
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l2-ny',pg_temp.tl2_ark(i,array_remove(ARRAY[p_navn,p_foerst],NULL)));
  IF p_foerst IS NOT NULL THEN
    PERFORM pg_temp.tf_accept(i,p_foerst);
    PERFORM pg_temp.tl2_skriv(i,p_foerst,pg_temp.tl2_payload(p_foerst));
  END IF;
  PERFORM pg_temp.tf_accept(i,p_navn);
  IF p_sql IS NOT NULL THEN
    PERFORM set_config('session_replication_role','replica',true);
    EXECUTE p_sql;
    PERFORM set_config('session_replication_role','origin',true);
  END IF;
  v_foer:=pg_temp.tl2_raekker();
  IF p_kode IS NULL THEN
    q:=pg_temp.tl2_skriv(i,p_navn,p_payload);
    PERFORM pg_temp.ts_tjek(p_tjek||': skrevet, kvitteringen har de samme syv ord',q->>'status'='skrevet'
      AND (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(q) k)
          =ARRAY['assertion_id','citation_id','conclusion_id','fact_id','promotion_id','status','udfald'],q::text);
    IF q->>'udfald'='paastand' THEN
      PERFORM pg_temp.ts_tjek(p_tjek||': faktummet og dets sted er urørt',(SELECT to_jsonb(f) FROM public.fact f WHERE f.id=(q->>'fact_id')::bigint)
        =(SELECT to_jsonb(x) FROM jsonb_array_elements(v_foer->0) x WHERE x->'id'=q->'fact_id'));
    END IF;
  ELSE
    v_detail:=pg_temp.ts_fejl(p_tjek,format('SELECT pg_temp.tl2_skriv(%L,%L,%L)',i,p_navn,p_payload),p_kode);
    PERFORM pg_temp.ts_tjek(p_tjek||': fejlen nævner kun elementet',coalesce(v_detail,'') ~ '^($|element=tillaeg:faktum:[0-9a-f-]{36}$)',v_detail);
    PERFORM pg_temp.ts_tjek(p_tjek||': intet skrevet',pg_temp.tl2_raekker() IS NOT DISTINCT FROM v_foer);
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'udgiv',pg_temp.tl2_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
-- Dato: tekst_dato kræver en kendt regel, gyldige grænser i orden og mindst én grænse. Hver for sig.
SELECT pg_temp.tl2_proev('dato: '||x.navn,'a-floruit',pg_temp.tl2_payload('a-floruit')||x.d,'TILLAEG_DATO_UGYLDIG')
FROM (VALUES
  ('ukendt regel','{"date_regel":"datolaesning-v2"}'::jsonb),('ingen regel','{"date_regel":null}'),('reglen som liste','{"date_regel":["datolaesning-v1"]}'),
  ('ingen grænser','{"date_min":null,"date_max":null}'),('grænserne byttet','{"date_min":"1632-01-01"}'),
  ('dag, der ikke findes','{"date_min":"1612-02-31"}'),('kun et år','{"date_min":"1612"}'),('grænsen som tal','{"date_max":1631}'),
  ('kvalifikatoren exact','{"date_qualifier":"exact"}'),('ukendt kvalifikator','{"date_qualifier":"Prøvespire"}'),
  ('sikkerheden certain','{"date_certainty":"certain"}'),('sikkerheden ambiguous','{"date_certainty":"ambiguous"}')) x(navn,d) \g /dev/null
SELECT pg_temp.tl2_proev('floruit hører kun til leveår: dåb','a-daab',pg_temp.tl2_payload('a-daab')||'{"date_qualifier":"floruit"}','TILLAEG_DATO_UGYLDIG') \g /dev/null
SELECT pg_temp.tl2_proev('floruit hører kun til leveår: begravelse','a-begravelse',pg_temp.tl2_payload('a-begravelse')||'{"date_qualifier":"floruit"}',
  'TILLAEG_DATO_UGYLDIG') \g /dev/null
SELECT pg_temp.tl2_proev('en ren dato tager ikke reglen for sammenhængen','a-foedsel',
  pg_temp.tl2_payload('a-foedsel')||'{"date_regel":"datolaesning-sammenhaeng-v1"}','TILLAEG_DATO_UGYLDIG') \g /dev/null
SELECT pg_temp.tl2_proev('en titel har ingen dato: '||x.d::text,'a-titel',pg_temp.tl2_payload('a-titel')||x.d,'TILLAEG_DATO_UGYLDIG')
FROM (VALUES ('{"date_min":"1612-01-01"}'::jsonb),('{"date_regel":"datolaesning-sammenhaeng-v1"}')) x(d) \g /dev/null
-- Lovligt: de fire andre kvalifikatorer og en åben grænse.
SELECT pg_temp.tl2_proev('leveår '||x.navn,'a-floruit',pg_temp.tl2_payload('a-floruit')||x.d,NULL)
FROM (VALUES ('before','{"date_qualifier":"before","date_min":null}'::jsonb),('after','{"date_qualifier":"after","date_max":null}'),
  ('between','{"date_qualifier":"between"}'),('about','{"date_qualifier":"about"}')) x(navn,d) \g /dev/null

-- Sted: kun dåb og begravelse, og kun et sted i målet, som findes.
SELECT pg_temp.tl2_proev('sted: forkert form '||x.v,'a-daab',jsonb_set(pg_temp.tl2_payload('a-daab'),'{sted_id}',x.v::jsonb),'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG')
FROM unnest(ARRAY['"-96121"','1.5','999999999999999999999','[-96121]','true']) x(v) \g /dev/null
SELECT pg_temp.tl2_proev('sted på '||x.navn,x.navn,pg_temp.tl2_payload(x.navn)||'{"sted_id":-96121}','TILLAEG_FAKTUM_PAYLOAD_UGYLDIG')
FROM unnest(ARRAY['a-titel','a-floruit','a-orden-1','a-tilnavn-1','a-erhverv','a-foedsel']) x(navn) \g /dev/null
SELECT pg_temp.tl2_proev('sted: null er intet sted','a-erhverv',pg_temp.tl2_payload('a-erhverv')||'{"sted_id":null}',NULL) \g /dev/null
SELECT pg_temp.tl2_proev('dåb uden sted','a-daab',pg_temp.tl2_payload('a-daab')-'sted_id',NULL) \g /dev/null
SELECT pg_temp.tl2_proev('sted uden for målet','a-daab',pg_temp.tl2_payload('a-daab'),'TILLAEG_STED_UKENDT',
  p_sql=>$q$UPDATE private.tillaeg_udgivelse SET maal=maal||'{"steder":[-96123,-96122]}'$q$) \g /dev/null
SELECT pg_temp.tl2_proev('stedet findes ikke','a-daab',pg_temp.tl2_payload('a-daab')||'{"sted_id":-96123}','TILLAEG_STED_UKENDT',
  p_sql=>'DELETE FROM public.place WHERE id=-96123') \g /dev/null

-- En påstand på et faktum, der findes: stedet må ikke være et andet end faktummets, og faktummet rettes aldrig.
SELECT pg_temp.tl2_proev('påstand: faktummet har intet sted','e-daab',pg_temp.tl2_payload('e-daab',-96136)||'{"sted_id":-96121}','TILLAEG_FAKTUM_MAAL') \g /dev/null
SELECT pg_temp.tl2_proev('påstand: faktummet har et andet sted','e-begravelse',pg_temp.tl2_payload('e-begravelse',-96137)||'{"sted_id":-96122}',
  'TILLAEG_FAKTUM_MAAL') \g /dev/null
SELECT pg_temp.tl2_proev('påstand: samme sted','e-begravelse',pg_temp.tl2_payload('e-begravelse',-96137)||'{"sted_id":-96121}',NULL) \g /dev/null
SELECT pg_temp.tl2_proev('påstand: intet sted i payloaden','e-begravelse',pg_temp.tl2_payload('e-begravelse',-96137),NULL) \g /dev/null

-- Én værdi pr. person: leveår, dåb og begravelse. Også et, der står på dubletten, og et, tillægget selv lige har skrevet.
SELECT pg_temp.tl2_proev('leveår nr. to','e-floruit',pg_temp.tl2_payload('e-floruit'),'TILLAEG_FAKTUM_FINDES') \g /dev/null
SELECT pg_temp.tl2_proev('leveår på dubletten','d-floruit',pg_temp.tl2_payload('d-floruit'),'TILLAEG_FAKTUM_FINDES') \g /dev/null
SELECT pg_temp.tl2_proev('to leveår i samme tillæg','a-floruit-2',pg_temp.tl2_payload('a-floruit-2'),'TILLAEG_FAKTUM_FINDES','a-floruit') \g /dev/null
SELECT pg_temp.tl2_proev('dåb nr. to','e-daab',pg_temp.tl2_payload('e-daab'),'TILLAEG_FAKTUM_FINDES') \g /dev/null
SELECT pg_temp.tl2_proev('begravelse nr. to','e-begravelse',pg_temp.tl2_payload('e-begravelse'),'TILLAEG_FAKTUM_FINDES') \g /dev/null
ROLLBACK;

-- Hele udgivelsen: tre daterede oplysninger på A, to tilnavne, to ordener, leveår på C og F og vielsen mellem A og B.
CREATE FUNCTION pg_temp.tl2_skriv_alle() RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l2-ny'); d jsonb; v_navn text; v jsonb; q jsonb;
  v_med constant text[]:=ARRAY['a-daab','a-begravelse','a-floruit','a-tilnavn-1','a-tilnavn-2','a-orden-1','a-orden-2','c-floruit','f-floruit','a-vielse'];
BEGIN
  SELECT jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat)) INTO d
  FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE NOT f.navn=ANY(v_med);
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l2-ny',pg_temp.tl2_ark(i,ARRAY(SELECT navn FROM tf_forslag),d));
  FOREACH v_navn IN ARRAY v_med LOOP
    PERFORM pg_temp.tf_accept(i,v_navn);
    v:=CASE WHEN v_navn='a-vielse' THEN pg_temp.tl2_vielse() ELSE pg_temp.tl2_payload(v_navn) END;
    q:=pg_temp.tl2_skriv(i,v_navn,v,true);
    INSERT INTO tl2_kvittering VALUES (v_navn,v,q);
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.tl2_afslut() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l2-ny');
BEGIN
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
  RETURN public.red_tillaeg_afslut(i);
END $$;

-- »Nævnt«-år prøves én gang, i afslutningen: et forkert årsspænd hos en modtager eller hos en, tillægget ikke skrev til, standser den.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'udgiv',pg_temp.tl2_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tl2_skriv_alle() \g /dev/null
SELECT public.red_import_skrevet(pg_temp.tf_id('l2-ny')) \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l2-ny'),'activate') \g /dev/null
SELECT pg_temp.ts_fejl('forkert »nævnt«-år hos '||x.hvem,format('UPDATE public.person SET visning_floruit=''1555'' WHERE id=%s; '
    'SELECT public.red_tillaeg_afslut(%L)',x.id,pg_temp.tf_id('l2-ny')),'TILLAEG_VISNING_AENDRET')
FROM (VALUES ('personen',-96101),('ægtefællen',-96102),('en uden familie',-96107),('en, der intet fik',-96106)) x(hvem,id) \g /dev/null
ROLLBACK;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'udgiv',pg_temp.tl2_maal()) \g /dev/null
SET LOCAL lock_timeout='1ms';
SELECT pg_temp.tl2_skriv_alle() \g /dev/null
SELECT pg_temp.tl2_afslut() AS tl2_slut \gset
COMMIT;
SELECT pg_temp.ts_tjek('ni nye fakta på personer og ét på familien',:'tl2_slut'::jsonb#>'{antal,fact}'='10'::jsonb,:'tl2_slut') \g /dev/null
SELECT pg_temp.ts_tjek('»nævnt«-år er ændret for parret og for F, ikke for C',:'tl2_slut'::jsonb->'visning_aendret'
  ='[{"person_id":-96107,"felt":"visning_floruit"},{"person_id":-96102,"felt":"visning_floruit"},{"person_id":-96101,"felt":"visning_floruit"}]'::jsonb,:'tl2_slut') \g /dev/null
SELECT pg_temp.ts_tjek('»nævnt«-år efter tillægget: C med fødselsår får intet',
  pg_temp.tl2_floruit()='{"-96101":"1601–1670","-96102":"1625–1640","-96103":null,"-96104":null,"-96105":null,"-96106":null,"-96107":"1720"}',
  pg_temp.tl2_floruit()::text) \g /dev/null
SELECT pg_temp.ts_tjek('bogens ord i vaerdi_tekst, ingen datotekst, grænser, kvalifikator, sikkerhed, kalender, sted og gældende binding: '||s.navn,EXISTS (
  SELECT 1 FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
  JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.valgt_assertion_id=a.id AND c.status='afklaret'
  WHERE f.id=(k.svar->>'fact_id')::bigint AND f.subjekt_type='person' AND f.subjekt_id=p.person_id AND f.sted_id IS NOT DISTINCT FROM s.sted
    AND a.vaerdi_tekst=s.ord#>>'{}' AND a.date_raw IS NULL AND a.uforanderlig
    AND (a.date_min,a.date_max,a.date_qualifier,a.date_certainty,a.calendar) IS NOT DISTINCT FROM
        (s.fra::date,s.til::date,s.kval,s.sikker,CASE WHEN s.regel IS NOT NULL THEN 'gregoriansk' END)
    AND private.assertion_binding_current((k.svar->>'promotion_id')::uuid)))
FROM tl2_kvittering k JOIN tl2_sag s ON s.navn=k.navn JOIN tf_poster p ON p.nr=s.nr WHERE k.navn<>'a-vielse' \g /dev/null
SELECT pg_temp.ts_tjek('to tilnavne og to ordener på samme person',(SELECT count(*) FILTER (WHERE faktatype='tilnavn')=2
  AND count(*) FILTER (WHERE faktatype='dekoration')=2 FROM public.fact WHERE subjekt_type='person' AND subjekt_id=-96101)) \g /dev/null
SELECT pg_temp.ts_tjek('hændelserne bærer hverken bogens ord eller andet end kvittering og sum',
  (SELECT count(*)=10 AND bool_and((SELECT array_agg(x ORDER BY x COLLATE "C") FROM jsonb_object_keys(e.payload) x)
       =ARRAY['authorized_payload_sha256','result_receipt','trin'])
     AND NOT bool_or(EXISTS (SELECT 1 FROM tl2_sag s WHERE strpos(e.payload::text,coalesce(s.ord->>'raw',s.ord#>>'{}'))>0))
   FROM tl2_kvittering k JOIN private.reimport_event e ON e.payload->'result_receipt'=k.svar)) \g /dev/null

-- Fortrydelsen tager det hele tilbage, også begges »nævnt«-år.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l2-ny'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l2-ny'),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l2-ny')) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('»nævnt«-år er som før for alle',pg_temp.tl2_floruit()=(SELECT floruit FROM tl2_foer),pg_temp.tl2_floruit()::text) \g /dev/null
SELECT pg_temp.ts_tjek('alle fakta, påstande, konklusioner, citationer, bindinger, steder og personer er som før',
  pg_temp.tl2_raekker() IS NOT DISTINCT FROM (SELECT raekker FROM tl2_foer)) \g /dev/null
\echo 'OK tillaeg-kerne: l2 (1)'
