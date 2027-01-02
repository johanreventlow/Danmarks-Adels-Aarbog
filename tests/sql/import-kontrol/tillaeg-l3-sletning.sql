-- »Slet helt« af en person med godser og embeder (#883, docs/superpowers/plans/2027-01-01-7b-l3-skriver.md, opgave 5). Fixturen er tillaeg-l3-faelles.sql.
-- tests/sql/test-tillaeg-l3-afslut.sh kører gruppen på sin egen base:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=l3_slet -f tests/sql/test-tillaeg-kerne.sql
-- A (-95101) har et delt forslag om to godser, et køb og et delt forslag om to embeder. B (-95103) har et embede, hun er »nævnt« i, og de læste ord: en rolle
-- (»Generalmajors Rang«) og en periode (»1691«), der ikke står på stedet i bogen. Begge har et forhold til det nye gods, og B til den nye organisation.
-- Alle navne, steder og datoer er opdigtede.

-- Bogens ord, hvert felt i forholdene og de læste ord, som de kan stå i en vilkårlig række. Hvert af dem hører kun til den ene person.
CREATE FUNCTION pg_temp.tl3_ordene(p_person bigint) RETURNS TABLE(navn text,udtryk text) LANGUAGE sql STABLE AS $$
  SELECT s.navn,regexp_replace(pg_temp.tl3_tekst(s.navn),'([^[:alnum:] ])','\\\1','g') FROM tl3_sag s WHERE s.nr=-p_person
  UNION ALL SELECT x.navn,x.udtryk FROM (VALUES
    (-95101,'rollen Oberst','\mOberst\M'),(-95101,'rollen Amtmand','\mAmtmand\M'),(-95101,'perioden 1712-31','1712-31'),(-95101,'perioden 1715','\m1715\M'),(-95101,'perioden 1716','\m1716\M'),
    (-95101,'redaktørens periode','1713-31'),
    (-95103,'rollen Hofjunker','\mHofjunker\M'),(-95103,'rollen Ritmester','\mRitmester\M'),(-95103,'perioden 1688','\m1688\M'),(-95103,'perioden 1690','\m1690\M(?!-92)'),(-95103,'perioden 1695','\m1695\M'),
    (-95103,'den læste rolle','Generalmajors Rang'),(-95103,'den læste periode','\m1691\M'),
    (-95103,'redaktørens rolle','Herredsfoged'),(-95103,'redaktørens periode','1690-92')) x(person,navn,udtryk) WHERE x.person=p_person
$$;
-- Hver tabel i public og private, ikke kun dem, registret kender: tabel → ord med antal rækker. Tomt objekt: intet er tilbage.
-- Rækkens eget løbenummer og alle uuid'er springes over, for deres tal kan ligne et årstal.
CREATE FUNCTION pg_temp.tl3_findes(p_person bigint) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_tabel regclass; v jsonb:='{}'; q jsonb;
BEGIN
  FOR v_tabel IN SELECT c.oid::regclass FROM pg_class c WHERE c.relkind IN ('r','p') AND c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY 1 LOOP
    EXECUTE format($q$SELECT jsonb_object_agg(navn,n) FROM (SELECT o.navn,count(*) AS n FROM pg_temp.tl3_ordene(%s) o JOIN %s t ON regexp_replace((to_jsonb(t)-'id')::text,'[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}','','g') ~ o.udtryk GROUP BY 1) x$q$,p_person,v_tabel) INTO q;
    IF q IS NOT NULL THEN v:=v||jsonb_build_object(v_tabel::text,q); END IF;
  END LOOP;
  RETURN v;
END $$;
-- Det, der skal bestå: alle godser og organisationer, også de nye, og de andre personer med deres forhold, påstande, citater, konklusioner, bindinger, identitet og forslag.
CREATE FUNCTION pg_temp.tl3_andre(p_person bigint) RETURNS jsonb LANGUAGE sql STABLE AS $$
  WITH r AS MATERIALIZED (SELECT * FROM public.relation WHERE (subjekt_type='person' AND subjekt_id=p_person OR objekt_type='person' AND objekt_id=p_person) IS NOT TRUE),
    a AS MATERIALIZED (SELECT x.* FROM public.assertion x JOIN r ON x.target_type='relation' AND x.target_id=r.id)
  SELECT jsonb_build_object('godser',(SELECT jsonb_agg(e ORDER BY id) FROM public.estate e),'organisationer',(SELECT jsonb_agg(o ORDER BY id) FROM public.organisation o),
    'personer',(SELECT jsonb_agg(p ORDER BY id) FROM public.person p WHERE id<>p_person),'forhold',(SELECT jsonb_agg(r ORDER BY id) FROM r),'påstande',(SELECT jsonb_agg(a ORDER BY id) FROM a),
    'citater',(SELECT jsonb_agg(c ORDER BY c.id) FROM public.citation c JOIN a ON a.id=c.assertion_id),'konklusioner',(SELECT jsonb_agg(c ORDER BY c.id) FROM public.conclusion c JOIN r ON c.target_type='relation' AND c.target_id=r.id),
    'bindinger',(SELECT jsonb_agg(p ORDER BY p.id) FROM private.interpretation_promotion p JOIN a ON p.target_type='assertion' AND p.target_id=a.id),
    'identiteter',(SELECT jsonb_agg(i ORDER BY source_persona_id) FROM private.source_persona_identity i WHERE canonical_person_id<>p_person),
    'forslag',(SELECT jsonb_agg(q ORDER BY q.id) FROM private.interpretation q JOIN private.source_persona_identity i USING (source_persona_id) WHERE i.canonical_person_id<>p_person))
$$;
CREATE FUNCTION pg_temp.tl3_haengende() RETURNS bigint[] LANGUAGE sql STABLE AS $$
  SELECT ARRAY[(SELECT count(*) FROM public.assertion a WHERE a.target_type='relation' AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id=a.target_id)),
    (SELECT count(*) FROM public.citation c WHERE NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=c.assertion_id)),
    (SELECT count(*) FROM public.conclusion c WHERE c.target_type='relation' AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id=c.target_id)),
    (SELECT count(*) FROM private.interpretation_promotion p WHERE p.target_type='assertion' AND NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=p.target_id)),
    (SELECT count(*) FROM public.relation r WHERE r.subjekt_type='person' AND NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id=r.subjekt_id))]
$$;
-- De nye mål i autorisationen, hændelserne og fortrydelsens kopier: kun art og navn, og intet om, hvem de er oprettet for.
CREATE FUNCTION pg_temp.tl3_nye_i_basen() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('autorisation',(SELECT jsonb_object_agg(e.key,e.value) FROM private.reimport_authorization a CROSS JOIN LATERAL jsonb_each(a.authorized_elements) e WHERE e.key LIKE 'tillaeg:nyt\_maal:%'),
    'hændelser',(SELECT jsonb_agg(to_jsonb(e) ORDER BY e.id) FROM private.reimport_event e WHERE e.element_id LIKE 'tillaeg:nyt\_maal:%'),
    'kopier',(SELECT jsonb_agg(to_jsonb(k) ORDER BY k.tabel,k.pk) FROM private.creation_import_fortrydelse_raekke k WHERE k.tabel IN ('estate','organisation')))
$$;
-- Rækkerne, fortrydelsen savner eller standses af, som »art:tabel:grund«.
CREATE FUNCTION pg_temp.tl3_afvigelser() RETURNS text[] LANGUAGE sql AS $$
  SELECT ARRAY(SELECT DISTINCT concat_ws(':',e->>'art',e->>'tabel',e->>'grund') COLLATE "C" FROM jsonb_array_elements(private.import_fortryd_beregn(pg_temp.tf_id('l3-ny'))->'afvigelser') e ORDER BY 1)
$$;
CREATE FUNCTION pg_temp.tl3_mindst() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  -- Fixturens anden import på kilden er kun halvt skrevet og ville med rette stoppe sletningen.
  PERFORM pg_temp.tl3_uden_vagt('UPDATE private.creation_import SET status=''fortrudt'' WHERE private.bogtekst_import_aaben(id)');
END $$;
-- Personen slettes i en deltransaktion, der rulles tilbage. p_foerst køres før. p_rest: ordene, der skal stå bagefter.
-- p_afv: det, fortrydelsen siger bagefter; NULL: importen er allerede fortrudt. p_lukket: grunden til, at fristen er lukket.
CREATE FUNCTION pg_temp.tl3_slet(p_navn text,p_person bigint,p_foerst text DEFAULT NULL,p_rest jsonb DEFAULT '{}',p_afv text[] DEFAULT NULL,p_lukket text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE j jsonb; v_foer jsonb; v_andre jsonb; v_nye jsonb; v_haeng bigint[]; v jsonb; v_red boolean:=p_foerst ~ 'red_ret_';
BEGIN
  p_navn:=p_navn||' '||p_person;
  BEGIN
    PERFORM pg_temp.tl3_mindst();
    IF p_foerst IS NOT NULL THEN EXECUTE p_foerst; PERFORM set_config('app.change_set_id','',true); END IF;
    v_foer:=pg_temp.tl3_findes(p_person);
    PERFORM pg_temp.ts_tjek('søgningen finder hvert ord før sletningen: '||p_navn,NOT EXISTS (SELECT 1 FROM pg_temp.tl3_ordene(p_person) o
        WHERE (v_red IS TRUE OR o.navn !~ '^redaktørens') AND NOT EXISTS (SELECT 1 FROM jsonb_each(v_foer) t WHERE t.value ? o.navn)),v_foer::text);
    v_andre:=pg_temp.tl3_andre(p_person); v_haeng:=pg_temp.tl3_haengende(); v_nye:=pg_temp.tl3_nye_i_basen();
    PERFORM pg_temp.ts_tjek('før sletningen har de andre også rækker: '||p_navn,NOT EXISTS (SELECT 1 FROM jsonb_each(v_andre) x WHERE x.value='null' AND p_afv IS NOT NULL));
    j:=public.red_slet_person_helt_preview(p_person);
    PERFORM pg_temp.ts_tjek('forhåndsvisningen siger ja: '||p_navn,j->'blokeringer'='[]'::jsonb,j->>'blokeringer');
    PERFORM public.red_slet_person_helt(p_person,j->>'sha256');
    SET CONSTRAINTS ALL IMMEDIATE;
    v:=pg_temp.tl3_findes(p_person);
    PERFORM pg_temp.ts_tjek('det, der står tilbage af ordene: '||p_navn,v=p_rest,v::text);
    PERFORM pg_temp.ts_tjek('alle godser, organisationer og andre personer er uændrede, også de nye: '||p_navn,pg_temp.tl3_andre(p_person) IS NOT DISTINCT FROM v_andre,
      (SELECT string_agg(k,',') FROM jsonb_object_keys(v_andre) k WHERE pg_temp.tl3_andre(p_person)->k IS DISTINCT FROM v_andre->k));
    PERFORM pg_temp.ts_tjek('de nye mål har intet om personen og røres ikke: '||p_navn,pg_temp.tl3_nye_i_basen()=v_nye,pg_temp.tl3_nye_i_basen()::text);
    PERFORM pg_temp.ts_tjek('intet hænger: '||p_navn,pg_temp.tl3_haengende()=v_haeng AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person),pg_temp.tl3_haengende()::text);
    PERFORM pg_temp.ts_tjek('fristen: '||p_navn,(SELECT vindue_lukket_grund IS NOT DISTINCT FROM p_lukket FROM private.creation_import WHERE id=pg_temp.tf_id('l3-ny')),
      (SELECT vindue_lukket_grund FROM private.creation_import WHERE id=pg_temp.tf_id('l3-ny')));
    IF p_afv IS NOT NULL THEN PERFORM pg_temp.ts_tjek('fortrydelsen bagefter: '||p_navn,pg_temp.tl3_afvigelser()=ARRAY(SELECT x COLLATE "C" FROM unnest(p_afv) x ORDER BY 1),pg_temp.tl3_afvigelser()::text); END IF;
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
END $$;

BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SELECT pg_temp.tl3_udgiv() \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny')) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('et nyt mål er kun art og navn, og hændelsen nævner ingen person',(SELECT count(*)=2 AND bool_and(e.value=jsonb_build_object('art',n.art,'navn',n.navn))
    FROM jsonb_each(j->'autorisation') e LEFT JOIN tl3_nye n ON e.value->>'navn'=n.navn)
  AND (SELECT count(*)=2 AND bool_and(e->'canonical_person_id'='null' AND (e->'payload')-ARRAY['trin','authorized_payload_sha256','result_receipt']='{}' AND (e#>'{payload,result_receipt}')-ARRAY['status','tabel','maal_id']='{}') FROM jsonb_array_elements(j->'hændelser') e),j::text)
FROM (SELECT pg_temp.tl3_nye_i_basen() AS j) x \g /dev/null

\set umaerket 'SELECT pg_temp.tl3_uden_vagt(''DELETE FROM private.bogtekst_sletbar WHERE source_id=-990061'')'
\set udloebet 'SELECT pg_temp.tl3_uden_vagt(''UPDATE private.creation_import SET publiceret_at=publiceret_at-interval ''''15 days'''' WHERE import_key=''''l3-ny'''''')'
\set rest_a '{"private.interpretation":{"gods":2,"koeb":2,"embede":2,"perioden 1715":2,"perioden 1716":2,"rollen Oberst":2,"rollen Amtmand":2,"perioden 1712-31":2}}'
\set rest_b '{"private.interpretation":{"hof":2,"krig":2,"rang":2,"naevnt":2,"nyt-gods":2,"perioden 1688":2,"perioden 1690":2,"perioden 1695":2,"rollen Hofjunker":2,"rollen Ritmester":2},"private.reimport_authorization":{"den læste rolle":1,"den læste periode":1}}'
\set vaek 'STATUS,RAEKKE_VAEK:assertion,RAEKKE_VAEK:citation,RAEKKE_VAEK:conclusion,RAEKKE_VAEK:private.interpretation_promotion,RAEKKE_VAEK:relation'
-- Redaktøren har rettet en rolle og en periode på et af personens forhold, før hun slettes.
SELECT format('SELECT public.red_ret_ejerforhold(%s,''medejer'',''1713-31'')',pg_temp.tl3_k('gods',0,'relation_id')) AS ret_a,
  format('SELECT public.red_ret_embede(%1$s,''Herredsfoged'',''1690-92'',false,(SELECT jsonb_build_object(''rolle'',rolle,''periode_raw'',periode_raw,''period_type'',period_type,''valgt_assertion_id'',%2$s) FROM public.relation WHERE id=%1$s))',
    pg_temp.tl3_k('naevnt',0,'relation_id'),pg_temp.tl3_k('naevnt',0,'assertion_id')) AS ret_b \gset

-- ===== udgivet =====
BEGIN;
-- Mærket kilde: alt er dækket eller slettet, og fristen lukkes, for fortrydelsen ville savne rækkerne.
SELECT pg_temp.tl3_slet('mærket',p,NULL,'{}',string_to_array(:'vaek'||',VINDUE_LUKKET:bogtekst_daekket',','),'bogtekst_daekket') FROM unnest(ARRAY[-95101,-95103]) p \g /dev/null
SELECT pg_temp.tl3_slet('mærket, efter fristen',p,:'udloebet','{}',string_to_array(:'vaek'||',VINDUE_LUKKET:bogtekst_daekket',','),'bogtekst_daekket') FROM unnest(ARRAY[-95101,-95103]) p \g /dev/null
SELECT pg_temp.tl3_slet('mærket, rettet af redaktøren',p,f,'{}',string_to_array(:'vaek'||',VINDUE_LUKKET:'||g,','),g) FROM (VALUES (-95101,:'ret_a','bogtekst_daekket'),(-95103,:'ret_b','bogtekst_daekket')) x(p,f,g) \g /dev/null
-- Umærket kilde: de offentlige rækker er væk, men forslagene står med bogens ord, og de læste ord står i autorisationen. Fristen er ikke lukket i importens egen række, men de manglende rækker lukker den.
SELECT pg_temp.tl3_slet('umærket',p,:'umaerket',r::jsonb,string_to_array(:'vaek'||',VINDUE_LUKKET:fremmed_aendring',',')) FROM (VALUES (-95101,:'rest_a'),(-95103,:'rest_b')) x(p,r) \g /dev/null
SELECT pg_temp.tl3_slet('umærket, efter fristen',p,:'umaerket'||';'||:'udloebet',r::jsonb,string_to_array(:'vaek'||',VINDUE_LUKKET:14_dage',',')) FROM (VALUES (-95101,:'rest_a'),(-95103,:'rest_b')) x(p,r) \g /dev/null
SELECT pg_temp.tl3_slet('umærket, rettet af redaktøren',p,:'umaerket'||';'||f,r::jsonb,string_to_array(:'vaek'||',VINDUE_LUKKET:fremmed_aendring',',')) FROM (VALUES (-95101,:'ret_a',:'rest_a'),(-95103,:'ret_b',:'rest_b')) x(p,f,r) \g /dev/null
ROLLBACK;
\echo 'OK l3_slet_udgivet'

-- ===== fortrudt: rækkerne er væk, men fortrydelsen har gemt dem =====
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-ny'),'hide') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-ny'),'reverse') \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny')) \g /dev/null
COMMIT;
SELECT pg_temp.ts_tjek('kopierne har bogens ord og de læste ord før sletningen',pg_temp.tl3_findes(-95101)->'private.creation_import_fortrydelse_raekke' ?& ARRAY['gods','rollen Oberst','perioden 1712-31']
  AND pg_temp.tl3_findes(-95103)->'private.creation_import_fortrydelse_raekke' ?& ARRAY['naevnt','den læste rolle','den læste periode'],concat_ws(' ',pg_temp.tl3_findes(-95101),pg_temp.tl3_findes(-95103))) \g /dev/null
SELECT pg_temp.ts_tjek('kopien af et nyt mål er ikke knyttet til nogen person',(SELECT count(*)=2 AND bool_and(k->'person_ids'='[]') FROM jsonb_array_elements(pg_temp.tl3_nye_i_basen()->'kopier') k),(pg_temp.tl3_nye_i_basen()->'kopier')::text) \g /dev/null
BEGIN;
SELECT pg_temp.tl3_slet('mærket, fortrudt',p) FROM unnest(ARRAY[-95101,-95103]) p \g /dev/null
-- Også uden mærke går kopierne, for de bærer personens nummer.
SELECT pg_temp.tl3_slet('umærket, fortrudt',p,:'umaerket',r::jsonb) FROM (VALUES (-95101,:'rest_a'),(-95103,:'rest_b')) x(p,r) \g /dev/null
ROLLBACK;
\echo 'OK l3_slet_fortrudt'

-- ===== udgivet igen: sletningen gemmes, og fortrydelsen afvises =====
SELECT public.red_genaabn_import(pg_temp.tf_id('l3-ny')) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'udgiv',pg_temp.tl3_maal()) \g /dev/null
SELECT pg_temp.tl3_udgiv() \g /dev/null
SELECT public.red_tillaeg_afslut(pg_temp.tf_id('l3-ny')) \g /dev/null
COMMIT;
SELECT pg_temp.tl3_mindst() \g /dev/null
SELECT public.red_slet_person_helt_preview(-95103)->>'sha256' AS sha \gset
SELECT public.red_slet_person_helt(-95103,:'sha') \g /dev/null
SELECT pg_temp.ts_tjek('efter to kørsler er heller intet tilbage',pg_temp.tl3_findes(-95103)='{}',pg_temp.tl3_findes(-95103)::text) \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl3_andre(-95103) AS foer \gset
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l3-ny'),'hide') \g /dev/null
SELECT pg_temp.ts_tjek('fortrydelsen nævner hver slags række, der mangler, og den lukkede frist',pg_temp.tl3_afvigelser()=ARRAY(SELECT x COLLATE "C" FROM unnest(string_to_array(:'vaek'||',VINDUE_LUKKET:bogtekst_daekket',',')) x WHERE x<>'STATUS' ORDER BY 1),pg_temp.tl3_afvigelser()::text) \g /dev/null
SELECT pg_temp.ts_fejl('fortrydelsen efter sletningen',format('SELECT pg_temp.tg_overgang(%L,%L)',pg_temp.tf_id('l3-ny'),'reverse'),'IMPORT_FORTRYD_AFVIGELSE') \g /dev/null
SELECT pg_temp.ts_tjek('den afviste fortrydelse har intet rørt',pg_temp.tl3_andre(-95103)=:'foer'::jsonb) \g /dev/null
ROLLBACK;
-- Den sidste person slettes også. De nye mål står tilbage uden forhold, og der er intet tilbage at fortryde.
SELECT public.red_slet_person_helt_preview(-95101)->>'sha256' AS sha \gset
SELECT public.red_slet_person_helt(-95101,:'sha') \g /dev/null
SELECT pg_temp.ts_tjek('de nye mål bliver stående uden forhold',count(*)=2 AND bool_and(r.id IS NULL),string_agg(concat_ws(' ',m.art,m.navn,r.id),', '))
  FROM (SELECT 'estate' AS art,id,navn FROM public.estate UNION ALL SELECT 'organisation',id,navn FROM public.organisation) m JOIN tl3_nye USING (navn)
  LEFT JOIN public.relation r ON r.objekt_type=m.art AND r.objekt_id=m.id OR r.subjekt_type=m.art AND r.subjekt_id=m.id \g /dev/null
SELECT pg_temp.ts_tjek('intet er tilbage af nogen af de to',pg_temp.tl3_findes(-95101)='{}' AND pg_temp.tl3_findes(-95103)='{}',concat_ws(' ',pg_temp.tl3_findes(-95101),pg_temp.tl3_findes(-95103))) \g /dev/null
\set ON_ERROR_STOP off
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l3-ny'),'fortryd') \g /dev/null
\set tl3_fejl :LAST_ERROR_MESSAGE
ROLLBACK;
\set ON_ERROR_STOP on
SELECT pg_temp.ts_tjek('uden personer kan låsen til fortrydelsen ikke tages',:'tl3_fejl'='TILLAEG_FORTRYD_MAAL_MANGLER' AND (SELECT status='publiceret' FROM private.creation_import WHERE import_key='l3-ny'),:'tl3_fejl') \g /dev/null
\echo 'OK l3_slet_bagefter'
\echo 'OK tillaeg-kerne: l3_slet (1)'
