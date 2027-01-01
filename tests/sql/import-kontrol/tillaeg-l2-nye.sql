-- En NY person i et tillæg (#883, blokken tillaeg-nye-personer) får også de øvrige oplysninger (blokken tillaeg-l2): »nævnt«, dåb og begravelse med sted
-- og en dekoration. Læses kun af gruppen nye_l2 i tests/sql/test-tillaeg-kerne.sql, som har udgivelsen (pg_temp.nu), personernes egne poster (ns_post) og
-- de fire ekstra forslag i nu_f. Alle navne, steder og datoer er opdigtede.
INSERT INTO public.place(id,navn,type) VALUES (-97400,'Ørslevby','by'),(-97401,'Uden for målet','by');
CREATE OR REPLACE FUNCTION pg_temp.nu_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('personer','[-97305,-97304,-97303,-97302,-97301]'::jsonb,'familier','[-97313,-97312]'::jsonb,'godser','[]'::jsonb,'organisationer','[]'::jsonb,
    'steder','[-97400]'::jsonb,'fortolkninger',ARRAY(SELECT noegle::text COLLATE "C" FROM nu_f ORDER BY 1))
$$;
-- Pakkens payload for de nye oplysninger: id'et er null, og sted og læste grænser lægges på. p_ret lægges sidst på ét element.
CREATE FUNCTION pg_temp.nl_payload(p_kort text DEFAULT NULL,p_ret jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_object_agg(e.kort,e.payload||x.felter||CASE WHEN e.kort=p_kort THEN p_ret ELSE '{}'::jsonb END)
  FROM pg_temp.nu_elementer('{"kendt-titel":"afvist"}','{}') e JOIN (VALUES
    ('faktum:b1-daab','{"sted_id":-97400}'::jsonb),('faktum:b1-orden','{}'),('faktum:b2-begravet','{"sted_id":-97400}'),
    ('faktum:b3-naevnt','{"date_min":"2009-03-02","date_max":"2011-11-17","date_qualifier":"floruit"}')) x(kort,felter) USING(kort)
$$;
SELECT pg_temp.ts_tjek('de fire oplysninger har id null, og reglerne er tillaeg-l2''s',
  (SELECT count(*)=4 AND bool_and(v->'person_id'='null' AND v->>'rule' IN ('person-floruit-v1','person-baptism-v1','person-burial-v1','person-decoration-v1'))
     FROM jsonb_each(pg_temp.nl_payload()) x(k,v))) \g /dev/null

CALL pg_temp.nu('ny person: et sted, der ikke er et tal','faktum:b1-daab TILLAEG_FAKTUM_PAYLOAD_UGYLDIG',p_payload=>pg_temp.nl_payload('faktum:b1-daab','{"sted_id":"x"}'));
CALL pg_temp.nu('ny person: et sted uden for målet','faktum:b1-daab TILLAEG_STED_UKENDT',p_payload=>pg_temp.nl_payload('faktum:b1-daab','{"sted_id":-97401}'));
CALL pg_temp.nu('ny person: »nævnt« har intet sted','faktum:b3-naevnt TILLAEG_FAKTUM_PAYLOAD_UGYLDIG',p_payload=>pg_temp.nl_payload('faktum:b3-naevnt','{"sted_id":-97400}'));
CALL pg_temp.nu('ny person: dåb uden navnet på datoreglen','faktum:b1-daab TILLAEG_DATO_UGYLDIG',p_payload=>pg_temp.nl_payload('faktum:b1-daab','{"date_regel":null}'));
CALL pg_temp.nu('ny person: udgivelsen med de øvrige oplysninger','ok',p_payload=>pg_temp.nl_payload(),p_gem=>true);

CREATE TEMP TABLE nl_ider AS SELECT noegle,id FROM pg_temp.nu_nye();
SELECT pg_temp.ts_tjek('hver oplysning står på sin nye person med bogens ord, grænserne, stedet og en gældende binding',count(*)=4 AND bool_and(x.ok),string_agg(x.navn||'='||x.ok,' ' ORDER BY x.navn))
FROM (
  SELECT q.navn,f.subjekt_type='person' AND f.subjekt_id=n.id AND f.faktatype=v.faktatype AND f.sted_id IS NOT DISTINCT FROM v.sted
      AND a.vaerdi_tekst=q.vaerdi#>>'{}' AND a.date_raw IS NULL AND a.date_min IS NOT DISTINCT FROM v.fra AND a.date_max IS NOT DISTINCT FROM v.til
      AND a.date_qualifier IS NOT DISTINCT FROM v.kval AND a.calendar IS NOT DISTINCT FROM v.kalender AND private.assertion_binding_current(m.id) AS ok
  FROM (VALUES ('b1-daab','dåb',-97400::bigint,date '1983-09-04',date '1983-09-04',NULL::text,'gregoriansk'::text),
      ('b1-orden','dekoration',NULL,NULL,NULL,NULL,NULL),('b2-begravet','begravelse',-97400,date '2019-03-07',date '2019-03-07',NULL,'gregoriansk'),
      ('b3-naevnt','floruit',NULL,date '2009-03-02',date '2011-11-17','floruit','gregoriansk')) v(navn,faktatype,sted,fra,til,kval,kalender)
  JOIN nu_f q USING(navn) JOIN nl_ider n ON n.noegle=q.persona JOIN private.interpretation i ON i.interpretation_key=q.noegle
  JOIN private.interpretation_promotion m ON m.interpretation_id=i.id AND m.target_type='assertion' JOIN public.assertion a ON a.id=m.target_id JOIN public.fact f ON f.id=a.target_id) x \g /dev/null
SELECT pg_temp.ts_tjek('den nye uden andre datoer har fået sit »nævnt«-år',(SELECT p.visning_floruit LIKE '%2009%' FROM public.person p JOIN nl_ider n USING(id) WHERE n.noegle='nu-b3'),
  (SELECT p.visning_floruit FROM public.person p JOIN nl_ider n USING(id) WHERE n.noegle='nu-b3')) \g /dev/null

-- ----- de nye er levende og private: gæsten ser hverken personerne eller oplysningerne -----
CREATE FUNCTION pg_temp.nl_laes(p_gaest boolean) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_uid text:=current_setting('request.jwt.claim.sub',true); v_ids bigint[]:=ARRAY(SELECT id FROM nl_ider ORDER BY id);
  v_paa bigint[]:=ARRAY(SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
    WHERE f.subjekt_type='person' AND f.subjekt_id=ANY(v_ids) AND f.faktatype IN ('floruit','dåb','begravelse','dekoration'));
BEGIN
  IF p_gaest THEN PERFORM set_config('request.jwt.claim.sub','',true); SET LOCAL ROLE anon; END IF;
  SELECT jsonb_build_object('rolle',current_user,
    'fakta',(SELECT count(*) FROM public.public_person_facts(v_ids) r WHERE r.faktatype IN ('floruit','dåb','begravelse','dekoration')),
    'personer',(SELECT count(*) FROM public.person WHERE id=ANY(v_ids)),
    'raekker',(SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=ANY(v_ids)),
    'paastande',(SELECT count(*) FROM public.assertion WHERE id=ANY(v_paa)),
    'citater',(SELECT count(*) FROM public.citation WHERE assertion_id=ANY(v_paa))) INTO v;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',coalesce(v_uid,''),true);
  RETURN v;
END $$;
SELECT pg_temp.ts_tjek('målestok: redaktøren finder de fire oplysninger',(x->>'fakta')::integer=4 AND (x->>'personer')::integer=5 AND (x->>'raekker')::integer>=4 AND (x->>'paastande')::integer=4 AND (x->>'citater')::integer=4,x::text)
  FROM (SELECT pg_temp.nl_laes(false) AS x) y \g /dev/null
SELECT pg_temp.ts_tjek('gæsten ser intet om de nye',x='{"rolle":"anon","fakta":0,"personer":0,"raekker":0,"paastande":0,"citater":0}'::jsonb,x::text)
  FROM (SELECT pg_temp.nl_laes(true) AS x) y \g /dev/null

-- ----- »Slet helt« af hver af de tre nye -----
-- Bogens ord og de læste grænser, og hvem de hører til. Stedet er ikke bogens tekst og bliver.
CREATE TEMP TABLE nl_ord(noegle text,udtryk text);
INSERT INTO nl_ord VALUES ('nu-b1','døbt 4\. september 1983 i Ørslevby Kirke'),('nu-b1','1983-09-04'),('nu-b1','Ridder af Kvastordenen'),
  ('nu-b2','begravet 7\. marts 2019 paa Ørslevby Kirkegaard'),('nu-b2','2019-03-07'),
  ('nu-b3','nævnt 2009 til 2011 i Ørslevby'),('nu-b3','2009-03-02'),('nu-b3','2011-11-17');
-- Hver tabel i public og private: udtryk → tabeller med antal rækker.
CREATE FUNCTION pg_temp.nl_findes(p_noegle text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_tabel regclass; v jsonb:='{}'; q jsonb;
BEGIN
  FOR v_tabel IN SELECT c.oid::regclass FROM pg_class c WHERE c.relkind IN ('r','p') AND c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY 1 LOOP
    EXECUTE format($q$SELECT jsonb_object_agg(udtryk,n) FROM (SELECT o.udtryk,count(*) AS n FROM nl_ord o JOIN %s t ON to_jsonb(t)::text ~* o.udtryk WHERE o.noegle=%L GROUP BY 1) x$q$,v_tabel,p_noegle) INTO q;
    IF q IS NOT NULL THEN v:=v||jsonb_build_object(v_tabel::text,q); END IF;
  END LOOP;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.nl_slet(p_noegle text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_id bigint:=(SELECT id FROM nl_ider WHERE noegle=p_noegle); v jsonb; v_foer jsonb:=pg_temp.nl_findes(p_noegle); v_andre jsonb;
BEGIN
  PERFORM pg_temp.ts_tjek('søgningen finder hvert ord og hver grænse før sletningen: '||p_noegle,
    NOT EXISTS (SELECT 1 FROM nl_ord o WHERE o.noegle=p_noegle AND NOT EXISTS (SELECT 1 FROM jsonb_each(v_foer) t WHERE t.value ? o.udtryk))
    AND v_foer ?& ARRAY['assertion','private.interpretation'],v_foer::text);
  SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) INTO v_andre FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
    WHERE f.subjekt_type='person' AND f.subjekt_id IN (SELECT id FROM nl_ider WHERE noegle<>p_noegle);
  v:=public.red_slet_person_helt_preview(v_id);
  PERFORM pg_temp.ts_tjek('forhåndsvisningen siger ja: '||p_noegle,v->'blokeringer'='[]'::jsonb,v->>'blokeringer');
  PERFORM public.red_slet_person_helt(v_id,v->>'sha256');
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  PERFORM pg_temp.ts_tjek('personen er væk: '||p_noegle,NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_id));
  PERFORM pg_temp.ts_tjek('hverken bogens ord eller de læste grænser er tilbage nogen steder: '||p_noegle,pg_temp.nl_findes(p_noegle)='{}',pg_temp.nl_findes(p_noegle)::text);
  PERFORM pg_temp.ts_tjek('de andre nyes oplysninger er uændrede: '||p_noegle,v_andre IS NOT NULL AND v_andre IS NOT DISTINCT FROM (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id)
    FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='person' AND f.subjekt_id IN (SELECT id FROM nl_ider WHERE noegle<>p_noegle)));
END $$;
-- Fixturens halvt skrevne importer på kilden ville med rette stoppe sletningen (BOGTEKST_IMPORT_AABEN).
BEGIN;
SELECT pg_temp.nu_raat(format('UPDATE private.creation_import SET status=''fortrudt'' WHERE private.bogtekst_import_aaben(id) AND id<>%L',pg_temp.nu_import())) \g /dev/null
SELECT pg_temp.nl_slet('nu-b1') \g /dev/null
SELECT pg_temp.nl_slet('nu-b2') \g /dev/null
SELECT pg_temp.nl_slet('nu-b3') \g /dev/null
ROLLBACK;
\echo 'OK tillaeg-kerne: nye_l2 (1)'
