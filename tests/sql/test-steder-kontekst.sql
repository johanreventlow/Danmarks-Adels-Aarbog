\set ON_ERROR_STOP on

-- Steder-konteksten: red_sted_brug(bigint) og hjælperen private.sted_kerneord(text) (blok steder-kontekst).
-- Redaktionens læsning af, hvad et sted bruges til: fakta (sorteret efter konklusionens dato), levende-flag, kilder med
-- valgt-flag, bogens ordlyd (citat, ellers biografiuddrag omkring kerneordet), godser med ejere og børnesteder.
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske sted- og personnavne).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

CREATE TEMP TABLE sk_id(k text PRIMARY KEY, v bigint);
CREATE FUNCTION pg_temp.sk_id(p_k text) RETURNS bigint LANGUAGE sql AS $$ SELECT v FROM sk_id WHERE k = p_k $$;

-- Kør p_sql som p_kalder (redaktion | medlem | gaest) og kræv SQLSTATE p_state og (når givet) p_kode forrest i fejlteksten.
CREATE FUNCTION pg_temp.sk_afvist(p_navn text, p_sql text, p_state text, p_kode text, p_kalder text DEFAULT 'redaktion')
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', CASE p_kalder
      WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03'
      WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
    EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS NULL THEN
    RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
  END IF;
  IF v_state <> p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'FEJL: % gav % / %, ventede % med %', p_navn, v_state, v_msg, p_state, coalesce(p_kode, '(vilkårlig tekst)');
  END IF;
END
$f$;

-- Redaktørens kald som jsonb.
CREATE FUNCTION pg_temp.sk_brug(p_id bigint) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v := public.red_sted_brug(p_id);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v;
END
$f$;

-- ---------- 0. Rettigheder og form ----------
DO $t0$
DECLARE f regprocedure; v_rolle text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.red_sted_brug(bigint)'::regprocedure, 'private.sted_kerneord(text)'::regprocedure] LOOP
    FOREACH v_rolle IN ARRAY ARRAY['public','anon','authenticated','service_role'] LOOP
      IF v_rolle = 'public' THEN
        IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    WHERE p.oid = f AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
          RAISE EXCEPTION 'FEJL: % kan kaldes af PUBLIC', f;
        END IF;
      ELSIF v_rolle = 'authenticated' AND f::text NOT LIKE 'private.%' THEN
        IF NOT has_function_privilege(v_rolle, f, 'EXECUTE') THEN
          RAISE EXCEPTION 'FEJL: % kan ikke kaldes af authenticated', f;
        END IF;
      ELSIF has_function_privilege(v_rolle, f, 'EXECUTE') THEN
        RAISE EXCEPTION 'FEJL: % kan kaldes af %', f, v_rolle;
      END IF;
    END LOOP;
  END LOOP;
  IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = 'public.red_sted_brug(bigint)'::regprocedure)
     OR (SELECT p.provolatile FROM pg_proc p WHERE p.oid = 'public.red_sted_brug(bigint)'::regprocedure) <> 's' THEN
    RAISE EXCEPTION 'FEJL: red_sted_brug skal være SECURITY DEFINER og STABLE';
  END IF;
END
$t0$;

-- ---------- 1. Kerneord ----------
DO $t1$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('ved Testby', 'Testby'),
    ('Ved Testby', 'Testby'),
    ('i Testby', 'Testby'),
    ('paa Testgård', 'Testgård'),
    ('på Testgård', 'Testgård'),
    ('fra Testby', 'Testby'),
    ('nær Testby', 'Testby'),
    ('under Testby', 'Testby'),
    ('bisat fra Testby kirke', 'Testby kirke'),
    ('dbt. i Testby', 'Testby'),
    ('Kirkegade s.st.', 'Kirkegade'),
    ('Kirkegade smst.', 'Kirkegade'),
    ('Testby (Testby Sogns kirkebog)', 'Testby'),
    ('Testby, 86 Aar', 'Testby'),
    ('Testby; Testgård', 'Testby'),
    ('Iversby', 'Iversby'),
    ('i By', NULL),
    ('Ål', NULL),
    ('', NULL)
  ) AS x(navn, forventet) LOOP
    IF private.sted_kerneord(r.navn) IS DISTINCT FROM r.forventet THEN
      RAISE EXCEPTION 'FEJL: sted_kerneord(%) gav %, ventede %', r.navn, private.sted_kerneord(r.navn), r.forventet;
    END IF;
  END LOOP;
  IF private.sted_kerneord(NULL) IS NOT NULL THEN RAISE EXCEPTION 'FEJL: sted_kerneord(NULL) skal give NULL'; END IF;
END
$t1$;

-- ---------- 2. Fixtur ----------
-- Stedet »ved Testby« (type by, forælder Testsogn) med to fakta for to opdigtede personer (den ene levende), hvor faktum 1
-- (høj dato) oprettes før faktum 2 (lav dato); faktum 1 har to påstande med hver sin kilde og konklusion, faktum 2 ingen citat
-- men en biografi, der nævner stedet. Et gods på stedet (godssted) med en personejer, et gods med stedet som sted og et barnested.
DO $t2$
DECLARE
  v_sogn bigint; v_sted bigint; v_barn bigint; v_p1 bigint; v_p2 bigint; v_s1 bigint; v_s2 bigint;
  v_f1 bigint; v_f2 bigint; v_a1 bigint; v_a2 bigint; v_a3 bigint; v_gods bigint; v_gods2 bigint; v_gk bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('Testsogn','sogn') RETURNING id INTO v_sogn;
  INSERT INTO public.place(navn,type,parent_id) VALUES ('ved Testby','by',v_sogn) RETURNING id INTO v_sted;
  INSERT INTO public.place(navn,type,parent_id) VALUES ('Testbyhavn','bygning',v_sted) RETURNING id INTO v_barn;
  INSERT INTO public.place(navn,type) VALUES ('Tomby','by') RETURNING id INTO v_gk;
  INSERT INTO public.person(visning_navn, visning_fuldt_navn, levende) VALUES ('Anna', 'Anna Testesen', false) RETURNING id INTO v_p1;
  INSERT INTO public.person(visning_navn, visning_fuldt_navn, levende) VALUES ('Bo', NULL, true) RETURNING id INTO v_p2;
  INSERT INTO public.source(titel, udgave, aar, slags) VALUES ('Testbogen 1900', 'T 1900', 1900, 'bog') RETURNING id INTO v_s1;
  INSERT INTO public.source(titel, udgave, aar, slags) VALUES ('Testbogen 1950', 'T 1950', 1950, 'bog') RETURNING id INTO v_s2;

  -- Faktum 1: høj dato (1850), to påstande, konklusion på den sidst oprettede (a2).
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES ('person',v_p1,'død',v_sted) RETURNING id INTO v_f1;
  INSERT INTO public.assertion(target_type,target_id,date_min,date_max,date_raw) VALUES ('fact',v_f1,'1849-01-01','1849-12-31','1849') RETURNING id INTO v_a1;
  INSERT INTO public.assertion(target_type,target_id,date_min,date_max,date_raw) VALUES ('fact',v_f1,'1850-03-04','1850-03-04','4. marts 1850') RETURNING id INTO v_a2;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (v_a1, v_s1, '12', 'død 1849 ved Testby');
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (v_a2, v_s2, '34', 'død 4. marts 1850 ved Testby');
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_f1,v_a2,'afklaret');

  -- Faktum 2: lav dato (1800), ingen citat; biografien nævner stedet (første narrativ nævner det ikke).
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES ('person',v_p2,'fødsel',v_sted) RETURNING id INTO v_f2;
  INSERT INTO public.assertion(target_type,target_id,date_min,date_max,date_raw) VALUES ('fact',v_f2,'1800-06-01','1800-06-30','juni 1800') RETURNING id INTO v_a3;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst) VALUES (v_a3, v_s1, '7', '   ');
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,side,tekst) VALUES ('person',v_p2,v_s1,'1','Intet om stedet her.');
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,side,tekst)
    VALUES ('person',v_p2,v_s1,'8','Han blev født i juni 1800 paa gaarden ved TESTBY, hvor familien boede i mange år.');

  -- Godser: ét med stedet som godssted og en personejer, ét med stedet som sted og ingen ejere.
  INSERT INTO public.estate(navn,sted_id,godssted_id) VALUES ('Testgods A',v_sogn,v_sted) RETURNING id INTO v_gods;
  INSERT INTO public.estate(navn,sted_id) VALUES ('Testgods B',v_sted) RETURNING id INTO v_gods2;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('person',v_p1,'estate',v_gods,'ejer','1840-1850');
  -- En relation med en rolle uden for ejerlisten tæller ikke med.
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',v_p2,'estate',v_gods,'kreditor');

  INSERT INTO sk_id VALUES ('sogn',v_sogn),('sted',v_sted),('barn',v_barn),('tomt',v_gk),('p1',v_p1),('p2',v_p2),
    ('f1',v_f1),('f2',v_f2),('a1',v_a1),('a2',v_a2),('gods',v_gods),('gods2',v_gods2);
END
$t2$;

-- ---------- 3. Afvisninger ----------
SELECT pg_temp.sk_afvist('brug som gæst', format('SELECT public.red_sted_brug(%s)', pg_temp.sk_id('sted')), '42501', NULL, 'gaest');
SELECT pg_temp.sk_afvist('brug som medlem', format('SELECT public.red_sted_brug(%s)', pg_temp.sk_id('sted')), 'P0001', 'Kun redaktion', 'medlem');
SELECT pg_temp.sk_afvist('ukendt sted', 'SELECT public.red_sted_brug(999999999)', 'P0002', 'KORTRED_STED_UKENDT');

-- ---------- 4. Indhold ----------
DO $t4$
DECLARE v jsonb := pg_temp.sk_brug(pg_temp.sk_id('sted')); v_f jsonb; v_g jsonb;
BEGIN
  IF NOT (v ?& ARRAY['sted','fakta','godser','boern','antal','afkortet']) THEN
    RAISE EXCEPTION 'FEJL: svaret mangler nøgler: %', left(v::text, 300);
  END IF;
  IF v->'sted' <> jsonb_build_object('id', pg_temp.sk_id('sted'), 'navn', 'ved Testby', 'type', 'by',
                                       'parent_id', pg_temp.sk_id('sogn'), 'parent_navn', 'Testsogn') THEN
    RAISE EXCEPTION 'FEJL: sted er forkert: %', v->'sted';
  END IF;

  -- Sortering efter konklusionens dato: faktum 2 (1800) før faktum 1 (1850), selv om faktum 1 har lavest id.
  IF jsonb_array_length(v->'fakta') <> 2
     OR (v->'fakta'->0->>'fact_id')::bigint <> pg_temp.sk_id('f2')
     OR (v->'fakta'->1->>'fact_id')::bigint <> pg_temp.sk_id('f1') THEN
    RAISE EXCEPTION 'FEJL: fakta er ikke sorteret efter dato: %', v->'fakta';
  END IF;
  IF (v->'antal'->>'fakta')::int <> 2 OR (v->'antal'->>'godser')::int <> 2 OR (v->'antal'->>'boern')::int <> 1
     OR (v->>'afkortet')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION 'FEJL: antal/afkortet er forkert: % / %', v->'antal', v->'afkortet';
  END IF;

  -- Faktum 1: afdød person med fuldt navn, dato fra den valgte påstand, to kilder, den valgte først, ingen biografi.
  v_f := v->'fakta'->1;
  IF v_f->>'navn' <> 'Anna Testesen' OR (v_f->>'levende')::boolean IS NOT FALSE OR v_f->>'faktatype' <> 'død'
     OR v_f->>'subjekt_type' <> 'person' OR (v_f->>'subjekt_id')::bigint <> pg_temp.sk_id('p1')
     OR v_f->>'dato_raw' <> '4. marts 1850' OR v_f->>'date_min' <> '1850-03-04' OR v_f->>'date_max' <> '1850-03-04' THEN
    RAISE EXCEPTION 'FEJL: faktum 1 er forkert: %', v_f;
  END IF;
  IF jsonb_array_length(v_f->'kilder') <> 2
     OR (v_f->'kilder'->0->>'assertion_id')::bigint <> pg_temp.sk_id('a2') OR (v_f->'kilder'->0->>'valgt')::boolean IS NOT TRUE
     OR v_f->'kilder'->0->>'kilde' <> 'Testbogen 1950' OR v_f->'kilder'->0->>'side' <> '34'
     OR v_f->'kilder'->0->>'citat' <> 'død 4. marts 1850 ved Testby'
     OR (v_f->'kilder'->1->>'assertion_id')::bigint <> pg_temp.sk_id('a1') OR (v_f->'kilder'->1->>'valgt')::boolean IS NOT FALSE
     OR v_f->'kilder'->1->>'kilde' <> 'Testbogen 1900' THEN
    RAISE EXCEPTION 'FEJL: faktum 1 kilder er forkerte: %', v_f->'kilder';
  END IF;
  IF jsonb_typeof(v_f->'narrativ') <> 'null' THEN
    RAISE EXCEPTION 'FEJL: faktum 1 har citattekst og skal ikke have biografiuddrag: %', v_f->'narrativ';
  END IF;

  -- Faktum 2: levende person uden fuldt navn (visning_navn), kun et blankt citat, så biografiens uddrag bruges.
  v_f := v->'fakta'->0;
  IF v_f->>'navn' <> 'Bo' OR (v_f->>'levende')::boolean IS NOT TRUE OR v_f->>'dato_raw' <> 'juni 1800' THEN
    RAISE EXCEPTION 'FEJL: faktum 2 er forkert: %', v_f;
  END IF;
  IF jsonb_array_length(v_f->'kilder') <> 1 OR (v_f->'kilder'->0->>'valgt')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION 'FEJL: faktum 2 kilder er forkerte (uden konklusion er ingen påstand valgt): %', v_f->'kilder';
  END IF;
  IF jsonb_typeof(v_f->'narrativ') <> 'object' OR v_f->'narrativ'->>'side' <> '8'
     OR v_f->'narrativ'->>'kilde' <> 'Testbogen 1900' OR position('TESTBY' in v_f->'narrativ'->>'uddrag') = 0
     OR position('Intet om stedet' in v_f->'narrativ'->>'uddrag') <> 0 THEN
    RAISE EXCEPTION 'FEJL: faktum 2 biografiuddrag er forkert: %', v_f->'narrativ';
  END IF;

  -- Godser og børn.
  IF jsonb_array_length(v->'godser') <> 2 THEN RAISE EXCEPTION 'FEJL: forventede 2 godser: %', v->'godser'; END IF;
  v_g := v->'godser'->0;
  IF (v_g->>'id')::bigint <> pg_temp.sk_id('gods') OR v_g->>'som' <> 'godssted' OR v_g->>'navn' <> 'Testgods A'
     OR jsonb_array_length(v_g->'ejere') <> 1
     OR (v_g->'ejere'->0->>'person_id')::bigint <> pg_temp.sk_id('p1') OR v_g->'ejere'->0->>'navn' <> 'Anna Testesen'
     OR v_g->'ejere'->0->>'periode_raw' <> '1840-1850' THEN
    RAISE EXCEPTION 'FEJL: gods A er forkert: %', v_g;
  END IF;
  v_g := v->'godser'->1;
  IF (v_g->>'id')::bigint <> pg_temp.sk_id('gods2') OR v_g->>'som' <> 'sted' OR v_g->'ejere' <> '[]'::jsonb THEN
    RAISE EXCEPTION 'FEJL: gods B er forkert: %', v_g;
  END IF;
  IF v->'boern' <> jsonb_build_array(jsonb_build_object('id', pg_temp.sk_id('barn'), 'navn', 'Testbyhavn', 'type', 'bygning')) THEN
    RAISE EXCEPTION 'FEJL: børn er forkerte: %', v->'boern';
  END IF;
END
$t4$;

-- ---------- 5. Tomt sted ----------
DO $t5$
DECLARE v jsonb := pg_temp.sk_brug(pg_temp.sk_id('tomt'));
BEGIN
  IF v->'fakta' <> '[]'::jsonb OR v->'godser' <> '[]'::jsonb OR v->'boern' <> '[]'::jsonb
     OR v->'antal' <> '{"fakta":0,"godser":0,"boern":0}'::jsonb OR (v->>'afkortet')::boolean IS NOT FALSE
     OR jsonb_typeof(v->'sted'->'parent_navn') <> 'null' THEN
    RAISE EXCEPTION 'FEJL: et ubrugt sted skal give tomme lister: %', v;
  END IF;
END
$t5$;

-- ---------- 6. Afkortning ved 500 fakta ----------
DO $t6$
DECLARE v jsonb; v_sted bigint := pg_temp.sk_id('tomt');
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id)
    SELECT 'person', pg_temp.sk_id('p1'), 'død', v_sted FROM generate_series(1, 501);
  v := pg_temp.sk_brug(v_sted);
  IF jsonb_array_length(v->'fakta') <> 500 OR (v->'antal'->>'fakta')::int <> 501 OR (v->>'afkortet')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'FEJL: afkortning ved 500 virker ikke: % fakta, antal %, afkortet %',
      jsonb_array_length(v->'fakta'), v->'antal', v->'afkortet';
  END IF;
END
$t6$;

-- ---------- 7. Faktum på en familie (vielse) og tilbagetrukket konklusion ----------
-- Partnerne følger med (ordinal-orden, navn, levende), levende = en af dem, uddraget søges i partnernes biografi, og
-- konklusionens status følger med. Et barn i familien tæller ikke som partner.
DO $t7$
DECLARE v_sted bigint; v_fam bigint; v_m bigint; v_k bigint; v_b bigint; v_f bigint; v_a bigint; v jsonb; v_f1 jsonb;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('Testkirke','kirke') RETURNING id INTO v_sted;
  INSERT INTO public.person(visning_navn, visning_fuldt_navn, levende) VALUES ('Carl', 'Carl Testesen', false) RETURNING id INTO v_m;
  INSERT INTO public.person(visning_navn, visning_fuldt_navn, levende) VALUES ('Dora', 'Dora Testesen', true) RETURNING id INTO v_k;
  INSERT INTO public.person(visning_navn, levende) VALUES ('Eva', false) RETURNING id INTO v_b;
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_k,'partner',2),(v_fam,v_m,'partner',1),(v_fam,v_b,'barn',NULL);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES ('family',v_fam,'vielse',v_sted) RETURNING id INTO v_f;
  INSERT INTO public.assertion(target_type,target_id,date_raw) VALUES ('fact',v_f,'1880') RETURNING id INTO v_a;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_f,v_a,'tilbagetrukket');
  INSERT INTO public.narrative(subjekt_type,subjekt_id,source_id,side,tekst)
    VALUES ('person',v_m,(SELECT min(id) FROM public.source),'9','Han blev viet i Testkirke 1880.');

  v := pg_temp.sk_brug(v_sted);
  v_f1 := v->'fakta'->0;
  IF v_f1->>'subjekt_type' <> 'family' OR jsonb_typeof(v_f1->'navn') <> 'null'
     OR (v_f1->>'levende')::boolean IS NOT TRUE
     OR v_f1->>'konklusion_status' <> 'tilbagetrukket'
     OR v_f1->'partnere' <> jsonb_build_array(
          jsonb_build_object('person_id', v_m, 'navn', 'Carl Testesen', 'levende', false),
          jsonb_build_object('person_id', v_k, 'navn', 'Dora Testesen', 'levende', true)) THEN
    RAISE EXCEPTION 'FEJL: familiefaktum er forkert: %', v_f1;
  END IF;
  IF jsonb_typeof(v_f1->'narrativ') <> 'object' OR position('Testkirke' in v_f1->'narrativ'->>'uddrag') = 0 THEN
    RAISE EXCEPTION 'FEJL: familiefaktum skal have uddrag fra en partners biografi: %', v_f1->'narrativ';
  END IF;

  -- Et personfaktum har ingen partnere.
  v := pg_temp.sk_brug(pg_temp.sk_id('sted'));
  IF jsonb_typeof(v->'fakta'->0->'partnere') <> 'null' THEN
    RAISE EXCEPTION 'FEJL: personfaktum skal have partnere = null: %', v->'fakta'->0;
  END IF;
  IF jsonb_typeof(v->'fakta'->1->'kilder'->0->'citation_id') <> 'number' THEN
    RAISE EXCEPTION 'FEJL: kilder mangler citation_id: %', v->'fakta'->1->'kilder';
  END IF;
END
$t7$;

ROLLBACK;
\echo 'OK test-steder-kontekst'
