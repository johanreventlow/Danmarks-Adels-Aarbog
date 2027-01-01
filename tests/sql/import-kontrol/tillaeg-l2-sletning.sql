-- Rettelser, sletning og bogtekst for de øvrige oplysninger (#883, docs/superpowers/plans/2026-12-31-7b-l2-skriver.md, opgave 4). Læses kun af
-- import-kontrol/tillaeg-l2-skriver.sql, når tillægget l2-ny er udgivet; den giver tl2_sag, tl2_kvittering, tl2_foer og hjælperne.
-- Først »Slet helt« og redaktørens arbejde på det udgivne tillæg, så fortrydelse, genåbning og ny udgivelse med de samme prøver i hver tilstand.
-- Alle navne, steder og datoer er opdigtede.

-- ----- »Slet helt« -----
-- Bogens ord om A og de læste datoer, som de kan stå i en vilkårlig række. Hvert af dem hører kun til hende.
CREATE FUNCTION pg_temp.tl2_ordene() RETURNS TABLE(navn text,udtryk text) LANGUAGE sql STABLE AS $$
  SELECT s.navn,regexp_replace(coalesce(s.ord->>'raw',s.ord#>>'{}'),'([^[:alnum:] ])','\\\1','g') FROM tl2_sag s WHERE s.nr=96101
  UNION SELECT s.navn||' '||d,d FROM tl2_sag s CROSS JOIN LATERAL unnest(ARRAY[s.fra,s.til]) d WHERE s.nr=96101 AND d IS NOT NULL
  UNION SELECT 'a-vielse dato','1625-05-04'
$$;
-- Hver tabel i public og private, ikke kun dem, registret kender: ord eller dato → tabeller med antal rækker. Tomt objekt: intet er tilbage.
CREATE FUNCTION pg_temp.tl2_findes() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_tabel regclass; v jsonb:='{}'; q jsonb;
BEGIN
  FOR v_tabel IN SELECT c.oid::regclass FROM pg_class c WHERE c.relkind IN ('r','p') AND c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY 1 LOOP
    EXECUTE format($q$SELECT jsonb_object_agg(navn,n) FROM (SELECT o.navn,count(*) AS n FROM pg_temp.tl2_ordene() o JOIN %s t ON to_jsonb(t)::text ~* o.udtryk GROUP BY 1) x$q$,v_tabel) INTO q;
    IF q IS NOT NULL THEN v:=v||jsonb_build_object(v_tabel::text,q); END IF;
  END LOOP;
  RETURN v;
END $$;
-- Det, der skal bestå: B's egen række uden »nævnt«-år, hendes fakta, påstande og identitet, og de tre steder.
CREATE FUNCTION pg_temp.tl2_andre() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('person',(SELECT jsonb_agg(to_jsonb(p)-'visning_floruit' ORDER BY id) FROM public.person p WHERE id BETWEEN -96107 AND -96102),
    'fakta',(SELECT jsonb_agg(f ORDER BY id) FROM public.fact f WHERE subjekt_type='person' AND subjekt_id BETWEEN -96107 AND -96102),
    'paastande',(SELECT jsonb_agg(a ORDER BY a.id) FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='person' AND f.subjekt_id BETWEEN -96107 AND -96102),
    'identitet',(SELECT jsonb_agg(i ORDER BY source_persona_id) FROM private.source_persona_identity i WHERE canonical_person_id BETWEEN -96107 AND -96102),
    'fortolkninger',(SELECT jsonb_agg(q ORDER BY q.id) FROM private.interpretation q JOIN private.source_persona_identity i USING(source_persona_id) WHERE i.canonical_person_id BETWEEN -96107 AND -96102),
    'steder',(SELECT jsonb_agg(s ORDER BY id) FROM public.place s))
$$;
CREATE FUNCTION pg_temp.tl2_haengende() RETURNS bigint[] LANGUAGE sql STABLE AS $$
  SELECT ARRAY[(SELECT count(*) FROM public.assertion a WHERE a.target_type='fact' AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.id=a.target_id)),
    (SELECT count(*) FROM public.citation c WHERE NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=c.assertion_id)),
    (SELECT count(*) FROM public.conclusion c WHERE c.target_type='fact' AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.id=c.target_id)),
    (SELECT count(*) FROM private.interpretation_promotion p WHERE p.target_type='assertion' AND NOT EXISTS (SELECT 1 FROM public.assertion a WHERE a.id=p.target_id)),
    (SELECT count(*) FROM public.fact f WHERE f.subjekt_type='family' AND NOT EXISTS (SELECT 1 FROM public.family x WHERE x.id=f.subjekt_id))]
$$;
-- A slettes i en deltransaktion, der rulles tilbage. p_foerst køres før. p_rest er det, der skal stå bagefter, og p_floruit ægtefællens »nævnt«-år.
CREATE FUNCTION pg_temp.tl2_slet_a(p_navn text,p_foerst text DEFAULT NULL,p_rest jsonb DEFAULT '{}',p_floruit text DEFAULT '1640') RETURNS void LANGUAGE plpgsql AS $$
DECLARE j jsonb; v_foer jsonb; v_andre jsonb; v_haeng bigint[]; v jsonb;
BEGIN
  BEGIN
    -- Fixturens anden import på kilden er kun halvt skrevet og ville med rette stoppe sletningen.
    SET LOCAL session_replication_role=replica;
    UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id);
    SET LOCAL session_replication_role=origin;
    IF p_foerst IS NOT NULL THEN EXECUTE p_foerst; PERFORM set_config('app.change_set_id','',true); END IF;
    v_foer:=pg_temp.tl2_findes();
    PERFORM pg_temp.ts_tjek('søgningen finder hvert ord og hver dato før sletningen: '||p_navn,NOT EXISTS (
        SELECT 1 FROM pg_temp.tl2_ordene() o JOIN tl2_sag s ON s.navn=split_part(o.navn,' ',1) WHERE NOT EXISTS (SELECT 1 FROM jsonb_each(v_foer) t WHERE t.value ? o.navn)
          AND (o.navn=s.navn OR EXISTS (SELECT 1 FROM tl2_kvittering k WHERE k.navn=s.navn))),v_foer::text);
    v_andre:=pg_temp.tl2_andre(); v_haeng:=pg_temp.tl2_haengende();
    j:=public.red_slet_person_helt_preview(-96101);
    PERFORM pg_temp.ts_tjek('forhåndsvisningen siger ja: '||p_navn,j->'blokeringer'='[]'::jsonb,j->>'blokeringer');
    PERFORM public.red_slet_person_helt(-96101,j->>'sha256');
    SET CONSTRAINTS ALL IMMEDIATE;
    v:=pg_temp.tl2_findes();
    PERFORM pg_temp.ts_tjek('intet af bogens tekst og ingen af de læste datoer er tilbage nogen steder: '||p_navn,v=p_rest,v::text);
    PERFORM pg_temp.ts_tjek('ægtefællen, de andre personer og stederne er uændrede: '||p_navn,pg_temp.tl2_andre() IS NOT DISTINCT FROM v_andre,
      (SELECT string_agg(k,',') FROM jsonb_object_keys(v_andre) k WHERE pg_temp.tl2_andre()->k IS DISTINCT FROM v_andre->k));
    PERFORM pg_temp.ts_tjek('ægtefællens »nævnt«-år følger hendes egne oplysninger: '||p_navn,(SELECT visning_floruit=p_floruit FROM public.person WHERE id=-96102));
    PERFORM pg_temp.ts_tjek('intet hænger: '||p_navn,pg_temp.tl2_haengende()=v_haeng AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=-96101),pg_temp.tl2_haengende()::text);
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
END $$;
BEGIN;
SELECT pg_temp.tl2_slet_a('udgivet') \g /dev/null
-- Redaktøren har skrevet bogens ord af i sin egen påstand og rettet den; ændringsloggen har dem også.
SELECT pg_temp.tl2_slet_a('med redaktørens arbejde',format('SELECT public.red_edit_oplysning(%s,%L)',
  svar->>'assertion_id','døbt 3. maj 1601 i Kvisteby')) FROM tl2_kvittering WHERE navn='a-daab' \g /dev/null
-- Er der et barn, består familien, og en offentlig persons sletning tager ikke familiens indhold (decisions 2026-11-20, P1+P2). Vielsens dato er også ægtefællens og bliver; bogens ord dækkes.
SELECT pg_temp.tl2_slet_a('familien består','INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-96111,-96107,''barn'',''sikker'')',
  '{"assertion":{"a-vielse dato":1}}','1625–1640') \g /dev/null
ROLLBACK;
\echo 'OK l2_slet_helt'

-- ----- redaktørens eget arbejde og fortrydelsen -----
-- Kernens løfte (gruppen fortryd, frist_egne_raekker) gælder også de nye former: redaktørens påstand på et af tillæggets fakta standser fortrydelsen
-- med en henvisning og lukker ikke fristen; er påstanden væk igen, går fortrydelsen. Har hun valgt om, er fristen lukket.
CREATE FUNCTION pg_temp.tl2_afvigelser(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l2-ny'); v jsonb;
BEGIN
  BEGIN
    IF p_sql IS NOT NULL THEN EXECUTE p_sql; END IF;
    PERFORM set_config('app.change_set_id','',true);
    PERFORM pg_temp.tg_overgang(i,'hide');
    v:=private.import_fortryd_beregn(i)->'afvigelser';
    IF v<>'[]' THEN
      PERFORM pg_temp.ts_tjek('skriveren afviser med de samme afvigelser',
        pg_temp.ts_fejl('fortrydelsen afvises',format('SELECT pg_temp.tg_overgang(%L,%L)',i,'reverse'),'IMPORT_FORTRYD_AFVIGELSE')::jsonb IS NOT DISTINCT FROM v);
    ELSE PERFORM pg_temp.tg_overgang(i,'reverse');
    END IF;
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
  END;
  RETURN (SELECT coalesce(jsonb_agg((x-'fra_pk'-'pk'-'til_pk'-'kolonne') ORDER BY x::text),'[]') FROM jsonb_array_elements(v) x);
END $$;
CREATE FUNCTION pg_temp.tl2_egen(p_fact bigint,p_slet boolean) RETURNS void LANGUAGE plpgsql AS $$
DECLARE a bigint:=(public.red_tilfoej_oplysning(p_fact,'redaktørens egne ord',date '1660-01-01',date '1660-12-31',p_kilde_fritekst=>'opdigtet')->>'assertion_id')::bigint;
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  IF p_slet THEN PERFORM public.red_slet_oplysning(a); END IF;
END $$;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'fortryd') \g /dev/null
SELECT pg_temp.ts_tjek('uden redaktørens arbejde går fortrydelsen',pg_temp.tl2_afvigelser(NULL)='[]') \g /dev/null
SELECT pg_temp.ts_tjek('redaktørens påstand på tillæggets faktum standser fortrydelsen: '||k.navn,x.v='[{"art":"INDGAAENDE_POLYMORF","fra_tabel":"assertion","til_tabel":"fact"}]',x.v::text)
FROM tl2_kvittering k CROSS JOIN LATERAL (SELECT pg_temp.tl2_afvigelser(format('SELECT pg_temp.tl2_egen(%s,false)',k.svar->>'fact_id')) AS v) x
WHERE k.navn IN ('a-floruit','a-daab','a-begravelse','a-orden-1','a-titel') \g /dev/null
SELECT pg_temp.ts_tjek('er hendes påstand slettet igen, går fortrydelsen: '||k.navn,x.v='[]',x.v::text)
FROM tl2_kvittering k CROSS JOIN LATERAL (SELECT pg_temp.tl2_afvigelser(format('SELECT pg_temp.tl2_egen(%s,true)',k.svar->>'fact_id')) AS v) x
WHERE k.navn IN ('a-floruit','a-daab','a-begravelse','a-orden-1','a-titel') \g /dev/null
SELECT pg_temp.ts_tjek('hendes eget nye faktum af samme slags standser intet: '||t,x.v='[]',x.v::text)
FROM unnest(ARRAY['floruit','dåb','begravelse']) t CROSS JOIN LATERAL (SELECT pg_temp.tl2_afvigelser(
  format('SELECT public.red_opret_fakta(''person'',-96101,%L,''redaktørens egne ord'',p_kilde_fritekst=>''opdigtet'')',t)) AS v) x \g /dev/null
SELECT pg_temp.ts_tjek('en rettelse, der vælger om, lukker fristen: '||k.navn,x.v @> '[{"art":"VINDUE_LUKKET","grund":"fremmed_aendring"},{"art":"INDHOLD_AENDRET","tabel":"conclusion"}]',x.v::text)
FROM tl2_kvittering k CROSS JOIN LATERAL (SELECT pg_temp.tl2_afvigelser(format('SELECT public.red_edit_oplysning(%s,''redaktørens ord'')',k.svar->>'assertion_id')) AS v) x
WHERE k.navn IN ('a-floruit','a-daab') \g /dev/null
ROLLBACK;
\echo 'OK l2_fortryd_redaktoer'

-- ----- skjul, fortrydelse, genåbning og ny udgivelse -----
-- Gæstens svar på A og B uden rækkernes numre. Oplysningens navn på tværs af to udgivelser er dens indhold.
CREATE FUNCTION pg_temp.tl2_gaest() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_uid text:=current_setting('request.jwt.claim.sub',true);
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true);
  SET LOCAL ROLE anon;
  SELECT jsonb_build_object('rolle',current_user,'opslag',(SELECT jsonb_agg(x ORDER BY x::text) FROM (SELECT to_jsonb(r)-'fact_id'-'assertion_id' AS x
      FROM public.public_person_facts(ARRAY[-96101,-96102]::bigint[]) r) q),
    'personer',(SELECT jsonb_agg(p ORDER BY id) FROM public.person p WHERE id IN (-96101,-96102)),
    'steder',(SELECT jsonb_agg(jsonb_build_array(f.subjekt_type,f.faktatype,f.sted_id) ORDER BY f.subjekt_type,f.faktatype,f.sted_id) FROM public.fact f
      WHERE (f.subjekt_type='person' AND f.subjekt_id=-96101) OR (f.subjekt_type='family' AND f.subjekt_id=-96111))) INTO v;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',coalesce(v_uid,''),true);
  RETURN v;
END $$;
-- Kernens regnskab: hvert forslag er enten skrevet med gældende binding eller lagt fra med en grund.
CREATE FUNCTION pg_temp.tl2_daekning(p_navn text,p_huller integer) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.ts_tjek('dækningen regner alle ni slags og kildens vielser med, '||p_huller||' huller: '||p_navn,
    count(*)=10 AND min(antal)>=1 AND sum(hul)=p_huller,jsonb_agg(jsonb_build_array(art,antal,daekket,hul))::text) FROM private.tillaeg_daekning(pg_temp.tf_id('l2-ny'))
$$;
SELECT pg_temp.tl2_daekning('udgivet',0) \g /dev/null
CREATE TEMP TABLE tl2_set AS SELECT pg_temp.tl2_gaest() AS j;
SELECT pg_temp.ts_tjek('gæsten ser bogens ord, grænserne og stederne',j->>'rolle'='anon'
  AND EXISTS (SELECT 1 FROM jsonb_array_elements(j->'opslag') x WHERE x->>'faktatype'='floruit' AND x->>'vaerdi_tekst'='nævnes 1612-31 i Prøvelund' AND x->>'date_min'='1612-01-01'
    AND x->>'date_max'='1631-12-31' AND x->'date_raw'='null')
  AND (SELECT count(*) FILTER (WHERE x->>'faktatype'='titel')=2 AND count(*) FILTER (WHERE x->>'faktatype'='tilnavn')=2 AND count(*) FILTER (WHERE x->>'faktatype'='dekoration')=2
    FROM jsonb_array_elements(j->'opslag') x) AND j->'steder' @> '[["person","dåb",-96121],["person","begravelse",-96122]]',j::text) FROM tl2_set \g /dev/null
-- Skjul alene kan ikke gemmes, som for ethvert tillæg.
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l2-ny'),'hide') \g /dev/null
\set ON_ERROR_STOP off
COMMIT;
\set tl2_fejl :LAST_ERROR_MESSAGE
\set ON_ERROR_STOP on
SELECT pg_temp.ts_tjek('skjul alene kan ikke gemmes, og gæsten ser det samme',:'tl2_fejl'='TILLAEG_UDGIVELSE_UFULDSTAENDIG' AND pg_temp.tl2_gaest()=j,:'tl2_fejl') FROM tl2_set \g /dev/null
-- Et skjult tillæg kan heller ikke vises igen i samme transaktion: vejen er skjul og fortryd, genåbn og udgiv igen (designets 6.4).
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tg_overgang(pg_temp.tf_id('l2-ny'),'hide') \g /dev/null
SELECT pg_temp.ts_fejl('skjult kan ikke blot udgives igen',format('SELECT pg_temp.tg_overgang(%L,''activate'')',pg_temp.tf_id('l2-ny')),'TILLAEG_UDEN_LAAS') \g /dev/null
ROLLBACK;
-- Skjules den import, der oprettede personen, sætter den person.staged. Så følger alle de nye former med, også fra familien, og de kommer igen med den.
BEGIN;
UPDATE public.person SET staged=true WHERE id=-96101;
SELECT pg_temp.ts_tjek('er personen skjult af sin egen import, ser gæsten ingen af oplysningerne',NOT j::text ~ '-96101' AND NOT j->'steder' @> '[["person"]]'
  AND NOT EXISTS (SELECT 1 FROM pg_temp.tl2_ordene() o WHERE j::text ~* o.udtryk),j::text) FROM (SELECT pg_temp.tl2_gaest() AS j) g \g /dev/null
UPDATE public.person SET staged=false WHERE id=-96101;
SELECT pg_temp.ts_tjek('vist igen ser gæsten det samme som før',pg_temp.tl2_gaest()=j,pg_temp.tl2_gaest()::text) FROM tl2_set \g /dev/null
ROLLBACK;
CREATE FUNCTION pg_temp.tl2_fortryd() RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l2-ny');
BEGIN
  PERFORM pg_temp.tg_overgang(i,'hide');
  PERFORM pg_temp.tg_overgang(i,'reverse');
  PERFORM public.red_tillaeg_afslut(i);
END $$;
CREATE FUNCTION pg_temp.tl2_som_foer(p_navn text) RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.ts_tjek(p_navn||': »nævnt«-år er som før for alle',pg_temp.tl2_floruit()=(SELECT floruit FROM tl2_foer),pg_temp.tl2_floruit()::text),
    pg_temp.ts_tjek(p_navn||': alle fakta, påstande, konklusioner, citationer, bindinger, steder og personer er som før',
      pg_temp.tl2_raekker() IS NOT DISTINCT FROM (SELECT raekker FROM tl2_foer))
$$;
-- Redaktørens egen påstand på dåben gemmes og slettes igen i hver sin transaktion; hele fortrydelsen med afslutning går derefter.
SELECT pg_temp.tl2_egen((svar->>'fact_id')::bigint,false) FROM tl2_kvittering WHERE navn='a-daab' \g /dev/null
SELECT public.red_slet_oplysning(a.id) FROM tl2_kvittering k JOIN public.assertion a ON a.target_type='fact' AND a.target_id=(k.svar->>'fact_id')::bigint AND NOT a.uforanderlig
 WHERE k.navn='a-daab' \g /dev/null
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl2_fortryd() \g /dev/null
COMMIT;
SELECT pg_temp.tl2_som_foer('fortrudt') \g /dev/null
SELECT pg_temp.tl2_daekning('fortrudt',12) \g /dev/null
-- Kopierne af det slettede bærer bogens ord; »Slet helt« tager dem også.
BEGIN;
SELECT pg_temp.ts_tjek('fortrydelsens kopier har ordene',pg_temp.tl2_findes()->'private.creation_import_fortrydelse_raekke' ?& ARRAY['a-floruit','a-daab','a-orden-1','a-titel']) \g /dev/null
SELECT pg_temp.tl2_slet_a('fortrudt') \g /dev/null
ROLLBACK;
SELECT public.red_genaabn_import(pg_temp.tf_id('l2-ny')) \g /dev/null
CREATE TEMP TABLE tl2_foerste AS SELECT * FROM tl2_kvittering;
TRUNCATE tl2_kvittering;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'udgiv',pg_temp.tl2_maal()) \g /dev/null
SELECT pg_temp.tl2_skriv_alle() \g /dev/null
SELECT pg_temp.tl2_afslut() \g /dev/null
COMMIT;
SELECT pg_temp.tl2_daekning('udgivet igen',0) \g /dev/null
SELECT pg_temp.ts_tjek('udgivet igen ser gæsten det samme',pg_temp.tl2_gaest()=j,pg_temp.tl2_gaest()::text) FROM tl2_set \g /dev/null
SELECT pg_temp.ts_tjek('det er nye rækker med gældende binding',(SELECT count(*)=(SELECT count(*) FROM tl2_foerste) AND bool_and(f.svar->>'fact_id'<>k.svar->>'fact_id'
    AND private.assertion_binding_current((k.svar->>'promotion_id')::uuid)) FROM tl2_kvittering k JOIN tl2_foerste f USING(navn))) \g /dev/null
BEGIN;
SELECT pg_temp.tl2_slet_a('udgivet igen') \g /dev/null
ROLLBACK;
BEGIN;
SELECT pg_temp.ar_laas(pg_temp.tf_id('l2-ny'),'fortryd') \g /dev/null
SELECT pg_temp.tl2_fortryd() \g /dev/null
COMMIT;
SELECT pg_temp.tl2_som_foer('fortrudt anden gang') \g /dev/null
\echo 'OK l2_genudgivelse'
