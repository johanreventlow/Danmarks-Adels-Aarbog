\set ON_ERROR_STOP on

-- Kortredaktøren (#602), del A, task 1: arbejdslisten red_kortredaktoer_liste og writerne red_placer_sted/red_placer_gods
-- (spec docs/superpowers/specs/2026-12-07-kortredaktoer-602-design.md, afsnittet Database). Writerne skriver kun gennem
-- spor 2's kerne i ét ændringssæt (operation kortredaktoer), kræver redaktør og afviser rækker, som en 7b-import med
-- åbent fortrydelsesvindue har skrevet. Alt kaldes som redaktør (rolle authenticated + uid), som klienten gør.
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske stednavne). 7b-fixturen kræver superbruger (session_replication_role), som CI har.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

CREATE TEMP TABLE kr_id(k text PRIMARY KEY, v bigint);

-- Kør p_sql som p_kalder (redaktion | medlem | gaest) og kræv SQLSTATE p_state og (når p_kode er givet) p_kode forrest i
-- fejlteksten. Rolle og uid rulles tilbage med undertransaktionen.
CREATE FUNCTION pg_temp.kr_afvist(p_navn text, p_sql text, p_state text, p_kode text, p_kalder text DEFAULT 'redaktion')
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id', '', true);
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

-- Kør p_sql som redaktør (uden aktivt sæt) og returnér første kolonne som bigint (NULL ved void). Rydder bagefter.
CREATE FUNCTION pg_temp.kr_koer(p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql INTO v;
  RESET ROLE;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v;
END
$f$;

-- Void-udgaven (EXECUTE ... INTO af void giver ikke en bigint).
CREATE FUNCTION pg_temp.kr_koer_void(p_sql text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END
$f$;

-- Redaktørens liste som jsonb.
CREATE FUNCTION pg_temp.kr_liste() RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v := public.red_kortredaktoer_liste();
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v;
END
$f$;

-- Teksten på det senest oprettede kortredaktoer-sæt for (type, id).
CREATE FUNCTION pg_temp.kr_tekst(p_type text, p_id bigint) RETURNS text LANGUAGE sql AS
$$ SELECT summary FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = p_type AND subjekt_id = p_id
    ORDER BY id DESC LIMIT 1 $$;

CREATE FUNCTION pg_temp.kr_id(p_k text) RETURNS bigint LANGUAGE sql AS $$ SELECT v FROM kr_id WHERE k = p_k $$;

-- Antal ændringssæt med operationen kortredaktoer.
CREATE FUNCTION pg_temp.kr_antal_saet() RETURNS integer LANGUAGE sql AS
$$ SELECT count(*)::int FROM public.change_set WHERE operation = 'kortredaktoer' $$;

-- ---------- 0. Rettigheder og form ----------
DO $t0$
DECLARE f regprocedure; v_rolle text; v_def text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.red_kortredaktoer_liste()'::regprocedure,
                           'public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)'::regprocedure,
                           'public.red_placer_gods(bigint,double precision,double precision,text)'::regprocedure,
                           'private.kortred_7b_aaben(text,bigint)'::regprocedure] LOOP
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
    IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = f) THEN
      RAISE EXCEPTION 'FEJL: % er ikke SECURITY DEFINER', f;
    END IF;
  END LOOP;
  IF (SELECT p.provolatile FROM pg_proc p WHERE p.oid = 'public.red_kortredaktoer_liste()'::regprocedure) <> 's' THEN
    RAISE EXCEPTION 'FEJL: red_kortredaktoer_liste er ikke STABLE';
  END IF;
  -- Låserækkefølge: fortryd/slet-låsen delt FØR rækken låses (FOR NO KEY UPDATE) FØR begin_change_set.
  FOREACH f IN ARRAY ARRAY['public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)'::regprocedure,
                           'public.red_placer_gods(bigint,double precision,double precision,text)'::regprocedure] LOOP
    v_def := pg_get_functiondef(f);
    IF strpos(v_def, 'pg_advisory_xact_lock_shared(hashtextextended(''daa-fortryd-slet'',0))') = 0
       OR strpos(v_def, 'FOR NO KEY UPDATE') = 0
       OR strpos(v_def, 'begin_change_set') = 0
       OR strpos(v_def, 'pg_advisory_xact_lock_shared') > strpos(v_def, 'FOR NO KEY UPDATE')
       OR strpos(v_def, 'FOR NO KEY UPDATE') > strpos(v_def, 'begin_change_set(') THEN
      RAISE EXCEPTION 'FEJL: % har ikke låserækkefølgen lås → række → ændringssæt', f;
    END IF;
  END LOOP;
END
$t0$;

-- ---------- 1. Fixtur ----------
-- Testsogn (punkt fra Wikidata), Testgård-sted (uden punkt, i Testsogn, QID), et land, gods A (uden godssted, i Testsogn),
-- gods B (sammenlagt i A) og gods C (ikke_gods).
DO $t1$
DECLARE v_land bigint; v_sogn bigint; v_gaard bigint; v_a bigint; v_b bigint; v_c bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('Testland','land') RETURNING id INTO v_land;
  INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed,wikidata_qid)
    VALUES ('Testsogn','sogn',55.12345678,10.87654321,'wikidata','sikker','Q999002') RETURNING id INTO v_sogn;
  INSERT INTO public.place(navn,type,parent_id,wikidata_qid) VALUES ('Testgård','gods',v_sogn,'Q999001') RETURNING id INTO v_gaard;
  INSERT INTO public.estate(navn,sted_id) VALUES ('Testgods A',v_sogn) RETURNING id INTO v_a;
  INSERT INTO public.estate(navn) VALUES ('Testgods B') RETURNING id INTO v_b;
  INSERT INTO public.estate(navn,slags) VALUES ('Testgods C','ikke_gods') RETURNING id INTO v_c;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
    VALUES ('estate',v_b,'estate',v_a,'sammenlagt_i');
  INSERT INTO kr_id VALUES ('land',v_land),('sogn',v_sogn),('gaard',v_gaard),('a',v_a),('b',v_b),('c',v_c);
END
$t1$;

-- ---------- 2. liste ----------
SELECT pg_temp.kr_afvist('liste som gæst', 'SELECT public.red_kortredaktoer_liste()', '42501', NULL, 'gaest');
SELECT pg_temp.kr_afvist('liste som medlem', 'SELECT public.red_kortredaktoer_liste()', 'P0001', 'Kun redaktion', 'medlem');
DO $t2$
DECLARE v jsonb := pg_temp.kr_liste(); v_sogn jsonb;
BEGIN
  IF jsonb_typeof(v->'steder') <> 'array' OR jsonb_typeof(v->'godser') <> 'array' THEN
    RAISE EXCEPTION 'FEJL: liste skal være {steder:[…],godser:[…]}: %', left(v::text, 200);
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v->'steder') s WHERE (s->>'id')::bigint = pg_temp.kr_id('land')) THEN
    RAISE EXCEPTION 'FEJL: landet er med i listens steder';
  END IF;
  SELECT s INTO v_sogn FROM jsonb_array_elements(v->'steder') s WHERE (s->>'id')::bigint = pg_temp.kr_id('sogn');
  IF v_sogn IS NULL OR (v_sogn->>'godser')::int <> 1 OR (v_sogn->>'laast_7b')::boolean IS NOT FALSE
     OR v_sogn->>'koord_kilde' <> 'wikidata' OR v_sogn->>'wikidata_qid' <> 'Q999002' OR (v_sogn->>'fakta')::int <> 0
     OR NOT (v_sogn ?& ARRAY['id','navn','type','parent_id','lat','lon','koord_kilde','koord_sikkerhed','wikidata_qid','fakta','godser','godssted_for','laast_7b'])
     OR v_sogn->'godssted_for' <> '[]'::jsonb THEN
    RAISE EXCEPTION 'FEJL: Testsogns listepost er forkert: %', v_sogn;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'steder') s WHERE (s->>'id')::bigint = pg_temp.kr_id('gaard')) THEN
    RAISE EXCEPTION 'FEJL: Testgård-stedet mangler i listen';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'godser') g WHERE (g->>'id')::bigint = pg_temp.kr_id('a')
                    AND (g->>'sted_id')::bigint = pg_temp.kr_id('sogn') AND (g->>'ejerforhold')::int = 0
                    AND (g->>'laast_7b')::boolean IS FALSE AND g ?& ARRAY['id','navn','slags','sted_id','ejerforhold','laast_7b']) THEN
    RAISE EXCEPTION 'FEJL: gods A mangler eller er forkert i listens godser';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v->'godser') g
              WHERE (g->>'id')::bigint IN (pg_temp.kr_id('b'), pg_temp.kr_id('c'))) THEN
    RAISE EXCEPTION 'FEJL: sammenlagt gods B eller ikke_gods C er med i listens godser';
  END IF;
END
$t2$;

-- ---------- 3. sted_saet ----------
DO $t3$
DECLARE v_p bigint := pg_temp.kr_id('gaard'); v_cs int; v_r record;
BEGIN
  v_cs := pg_temp.kr_antal_saet();
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.1, 10.2, ''omtrentlig'')', v_p));
  SELECT * INTO v_r FROM public.place WHERE id = v_p;
  IF v_r.lat <> 55.1 OR v_r.lon <> 10.2 OR v_r.koord_kilde <> 'redaktoer' OR v_r.koord_sikkerhed <> 'omtrentlig'
     OR v_r.wikidata_qid <> 'Q999001' OR v_r.type <> 'gods' THEN
    RAISE EXCEPTION 'FEJL: sted_saet gav %', to_jsonb(v_r);
  END IF;
  IF pg_temp.kr_antal_saet() <> v_cs + 1
     OR NOT EXISTS (SELECT 1 FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'place' AND subjekt_id = v_p) THEN
    RAISE EXCEPTION 'FEJL: sted_saet gav ikke ét ændringssæt (kortredaktoer, place, id)';
  END IF;
  IF pg_temp.kr_tekst('place', v_p) NOT LIKE 'Satte punktet for sted %' OR pg_temp.kr_tekst('place', v_p) LIKE '%Wikidata%' THEN
    RAISE EXCEPTION 'FEJL: sted_saet-teksten er forkert: %', pg_temp.kr_tekst('place', v_p);
  END IF;
END
$t3$;

-- ---------- 4. sted_nul: 0 er en gyldig koordinat ----------
DO $t4$
DECLARE v_p bigint; v_r record;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('Testnul','by') RETURNING id INTO v_p;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 0, -0.5, ''sikker'')', v_p));
  SELECT * INTO v_r FROM public.place WHERE id = v_p;
  IF v_r.lat IS DISTINCT FROM 0 OR v_r.lon IS DISTINCT FROM -0.5 OR v_r.koord_kilde <> 'redaktoer' THEN
    RAISE EXCEPTION 'FEJL: sted_nul gemte ikke 0 / -0.5: %', to_jsonb(v_r);
  END IF;
END
$t4$;

-- ---------- 5. sted_kun_sikkerhed og sted_noop ----------
DO $t5$
DECLARE v_p bigint := pg_temp.kr_id('sogn'); v_cs int; v_r record;
BEGIN
  v_cs := pg_temp.kr_antal_saet();
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.123457, 10.876543, ''omtrentlig'')', v_p));
  SELECT * INTO v_r FROM public.place WHERE id = v_p;
  IF v_r.koord_kilde <> 'wikidata' OR v_r.lat <> 55.12345678 OR v_r.lon <> 10.87654321 OR v_r.koord_sikkerhed <> 'omtrentlig' THEN
    RAISE EXCEPTION 'FEJL: sted_kun_sikkerhed ændrede kilde eller punkt: %', to_jsonb(v_r);
  END IF;
  IF pg_temp.kr_antal_saet() <> v_cs + 1 THEN RAISE EXCEPTION 'FEJL: sted_kun_sikkerhed gav ikke ét sæt'; END IF;
  IF pg_temp.kr_tekst('place', v_p) NOT LIKE 'Ændrede sikkerheden for sted %' THEN
    RAISE EXCEPTION 'FEJL: sted_kun_sikkerhed-teksten er forkert: %', pg_temp.kr_tekst('place', v_p);
  END IF;
  -- Samme kald igen: intet at ændre, intet nyt sæt.
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.123457, 10.876543, ''omtrentlig'')', v_p));
  IF pg_temp.kr_antal_saet() <> v_cs + 1 THEN RAISE EXCEPTION 'FEJL: sted_noop oprettede et ændringssæt'; END IF;
  -- Et reelt flyt (over tolerancen) ændrer kilden.
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.12346, 10.87654, ''omtrentlig'')', v_p));
  SELECT * INTO v_r FROM public.place WHERE id = v_p;
  IF v_r.koord_kilde <> 'redaktoer' OR v_r.lat <> 55.12346 THEN
    RAISE EXCEPTION 'FEJL: flyt over tolerancen gav ikke redaktoer-kilde: %', to_jsonb(v_r);
  END IF;
  IF pg_temp.kr_tekst('place', v_p) NOT LIKE 'Flyttede punktet for sted %' THEN
    RAISE EXCEPTION 'FEJL: flyt-teksten er forkert: %', pg_temp.kr_tekst('place', v_p);
  END IF;
END
$t5$;

-- ---------- 6. sted_fjern, sted_fjern_qid ----------
DO $t6$
DECLARE v_p bigint := pg_temp.kr_id('gaard'); v_cs int; v_r record;
BEGIN
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, NULL, NULL, NULL)', v_p));
  SELECT * INTO v_r FROM public.place WHERE id = v_p;
  IF v_r.lat IS NOT NULL OR v_r.lon IS NOT NULL OR v_r.koord_sikkerhed IS NOT NULL OR v_r.koord_kilde <> 'redaktoer'
     OR v_r.wikidata_qid <> 'Q999001' THEN
    RAISE EXCEPTION 'FEJL: sted_fjern gav %', to_jsonb(v_r);
  END IF;
  IF pg_temp.kr_tekst('place', v_p) NOT LIKE 'Fjernede punktet for sted %' OR pg_temp.kr_tekst('place', v_p) LIKE '%Wikidata%' THEN
    RAISE EXCEPTION 'FEJL: sted_fjern-teksten er forkert: %', pg_temp.kr_tekst('place', v_p);
  END IF;
  v_cs := pg_temp.kr_antal_saet();
  -- Fjern igen: intet at ændre.
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, NULL, NULL, NULL)', v_p));
  IF pg_temp.kr_antal_saet() <> v_cs THEN RAISE EXCEPTION 'FEJL: fjern uden punkt oprettede et sæt'; END IF;
  -- Fjern et forkert Wikidata-ID.
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, NULL, NULL, NULL, true)', v_p));
  SELECT * INTO v_r FROM public.place WHERE id = v_p;
  IF v_r.wikidata_qid IS NOT NULL OR v_r.lat IS NOT NULL THEN RAISE EXCEPTION 'FEJL: sted_fjern_qid: %', to_jsonb(v_r); END IF;
  IF pg_temp.kr_antal_saet() <> v_cs + 1 THEN RAISE EXCEPTION 'FEJL: sted_fjern_qid gav ikke ét sæt'; END IF;
  -- Ren QID-fjernelse (stedet har intet punkt): teksten siger det, ikke »Placerede … på kortet«.
  IF pg_temp.kr_tekst('place', v_p) <> format('Fjernede Wikidata-ID for sted %s (Testgård)', v_p) THEN
    RAISE EXCEPTION 'FEJL: sted_fjern_qid-teksten er forkert: %', pg_temp.kr_tekst('place', v_p);
  END IF;
  -- QID allerede NULL og intet andet ændret: no-op.
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, NULL, NULL, NULL, true)', v_p));
  IF pg_temp.kr_antal_saet() <> v_cs + 1 THEN RAISE EXCEPTION 'FEJL: sted_fjern_qid uden QID oprettede et sæt'; END IF;
END
$t6$;

-- ---------- 7. Afvisninger (sted) ----------
DO $t7$
DECLARE v_p bigint := pg_temp.kr_id('sogn'); v_land bigint := pg_temp.kr_id('land'); v_cs int := pg_temp.kr_antal_saet();
BEGIN
  PERFORM pg_temp.kr_afvist('kun lat', format('SELECT public.red_placer_sted(%s, 55, NULL, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('kun lon', format('SELECT public.red_placer_sted(%s, NULL, 10, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('lat 91', format('SELECT public.red_placer_sted(%s, 91, 10, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('lon -181', format('SELECT public.red_placer_sted(%s, 55, -181, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('NaN', format('SELECT public.red_placer_sted(%s, ''NaN''::float8, 10, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('NaN lon', format('SELECT public.red_placer_sted(%s, 55, ''NaN''::float8, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('Infinity', format('SELECT public.red_placer_sted(%s, ''Infinity''::float8, 10, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('-Infinity lon', format('SELECT public.red_placer_sted(%s, 55, ''-Infinity''::float8, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('sikkerhed ca.', format('SELECT public.red_placer_sted(%s, 55, 10, ''ca.'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('sikkerhed mangler ved sæt', format('SELECT public.red_placer_sted(%s, 55, 10, NULL)', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('sikkerhed givet ved fjern', format('SELECT public.red_placer_sted(%s, NULL, NULL, ''sikker'')', v_p), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('landet', format('SELECT public.red_placer_sted(%s, 55, 10, ''sikker'')', v_land), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('ukendt sted', 'SELECT public.red_placer_sted(-987650002, 55, 10, ''sikker'')', 'P0002', 'KORTRED_STED_UKENDT');
  PERFORM pg_temp.kr_afvist('sted som medlem', format('SELECT public.red_placer_sted(%s, 55, 10, ''sikker'')', v_p), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.kr_afvist('sted som gæst', format('SELECT public.red_placer_sted(%s, 55, 10, ''sikker'')', v_p), '42501', NULL, 'gaest');
  IF pg_temp.kr_antal_saet() <> v_cs THEN RAISE EXCEPTION 'FEJL: en afvist placering efterlod et ændringssæt'; END IF;
END
$t7$;

-- ---------- 8. gods_saet, gods_dobbelt, gods_afvist ----------
DO $t8$
DECLARE v_a bigint := pg_temp.kr_id('a'); v_cs int := pg_temp.kr_antal_saet(); v_n int; v_id bigint; v_r record; v_steder int; v_blank bigint;
BEGIN
  SELECT count(*) INTO v_steder FROM public.place;
  v_id := pg_temp.kr_koer(format('SELECT public.red_placer_gods(%s, 55.2, 10.3, ''sikker'')', v_a));
  IF v_id IS NULL THEN RAISE EXCEPTION 'FEJL: red_placer_gods returnerede intet id'; END IF;
  INSERT INTO kr_id VALUES ('nyt_sted', v_id);
  SELECT * INTO v_r FROM public.place WHERE id = v_id;
  IF v_r.navn <> 'Testgods A' OR v_r.type <> 'gods' OR v_r.parent_id IS DISTINCT FROM pg_temp.kr_id('sogn')
     OR v_r.koord_kilde <> 'redaktoer' OR v_r.lat <> 55.2 OR v_r.lon <> 10.3 OR v_r.koord_sikkerhed <> 'sikker' THEN
    RAISE EXCEPTION 'FEJL: gods_saet oprettede forkert sted: %', to_jsonb(v_r);
  END IF;
  IF (SELECT godssted_id FROM public.estate WHERE id = v_a) IS DISTINCT FROM v_id THEN
    RAISE EXCEPTION 'FEJL: gods_saet satte ikke godssted_id';
  END IF;
  IF pg_temp.kr_antal_saet() <> v_cs + 1
     OR NOT EXISTS (SELECT 1 FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'estate' AND subjekt_id = v_a) THEN
    RAISE EXCEPTION 'FEJL: gods_saet gav ikke ét ændringssæt (kortredaktoer, estate, id)';
  END IF;
  -- Godset er nu væk fra listens godser (det har et godssted), og det nye sted er med blandt stederne.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(pg_temp.kr_liste()->'godser') g WHERE (g->>'id')::bigint = v_a)
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(pg_temp.kr_liste()->'steder') s WHERE (s->>'id')::bigint = v_id AND (s->>'godser')::int = 1) THEN
    RAISE EXCEPTION 'FEJL: listen viser ikke det placerede gods via sit nye sted';
  END IF;
  -- Det nye godssted peger tilbage på godset i listen (godssted_for), og sognet gør ikke.
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(pg_temp.kr_liste()->'steder') s
                  WHERE (s->>'id')::bigint = v_id AND s->'godssted_for' = jsonb_build_array(v_a))
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(pg_temp.kr_liste()->'steder') s
                 WHERE (s->>'id')::bigint = pg_temp.kr_id('sogn') AND s->'godssted_for' <> '[]'::jsonb) THEN
    RAISE EXCEPTION 'FEJL: godssted_for er forkert for det nye godssted eller sognet';
  END IF;
  -- gods_dobbelt
  PERFORM pg_temp.kr_afvist('gods dobbelt', format('SELECT public.red_placer_gods(%s, 55.3, 10.4, ''sikker'')', v_a), '55000', 'KORTRED_HAR_GODSSTED');
  SELECT count(*) INTO v_n FROM public.place;
  IF v_n <> v_steder + 1 OR pg_temp.kr_antal_saet() <> v_cs + 1 THEN RAISE EXCEPTION 'FEJL: gods_dobbelt oprettede et sted eller sæt mere'; END IF;
  -- gods_afvist
  PERFORM pg_temp.kr_afvist('sammenlagt gods', format('SELECT public.red_placer_gods(%s, 55, 10, ''sikker'')', pg_temp.kr_id('b')), '23514', 'ESTATE_ER_SAMMENLAGT');
  PERFORM pg_temp.kr_afvist('ikke_gods', format('SELECT public.red_placer_gods(%s, 55, 10, ''sikker'')', pg_temp.kr_id('c')), '22023', 'KORTRED_IKKE_GODS');
  PERFORM pg_temp.kr_afvist('ukendt gods', 'SELECT public.red_placer_gods(-987650003, 55, 10, ''sikker'')', 'P0002', 'KORTRED_GODS_UKENDT');
  INSERT INTO public.estate(navn) VALUES ('Testgods D') RETURNING id INTO v_id;
  INSERT INTO kr_id VALUES ('d', v_id);
  -- Blankt godsnavn afvises med KORTRED_UGYLDIG før et ændringssæt oprettes.
  INSERT INTO public.estate(navn) VALUES ('   ') RETURNING id INTO v_blank;
  PERFORM pg_temp.kr_afvist('blankt godsnavn', format('SELECT public.red_placer_gods(%s, 55, 10, ''sikker'')', v_blank), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('NULL-punkt', format('SELECT public.red_placer_gods(%s, NULL, NULL, NULL)', v_id), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('gods lat 91', format('SELECT public.red_placer_gods(%s, 91, 10, ''sikker'')', v_id), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('gods NaN', format('SELECT public.red_placer_gods(%s, ''NaN''::float8, 10, ''sikker'')', v_id), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('gods sikkerhed', format('SELECT public.red_placer_gods(%s, 55, 10, ''ca.'')', v_id), '22023', 'KORTRED_UGYLDIG');
  PERFORM pg_temp.kr_afvist('gods som medlem', format('SELECT public.red_placer_gods(%s, 55, 10, ''sikker'')', v_id), 'P0001', 'Kun redaktion', 'medlem');
  IF pg_temp.kr_antal_saet() <> v_cs + 1 OR (SELECT count(*) FROM public.place) <> v_steder + 1 THEN
    RAISE EXCEPTION 'FEJL: afvist gods-placering efterlod sæt eller sted';
  END IF;
END
$t8$;

-- ---------- 9. fortryd ----------
DO $t9$
DECLARE v_a bigint := pg_temp.kr_id('a'); v_nyt bigint := pg_temp.kr_id('nyt_sted'); v_cs bigint; v_res jsonb; v_sogn bigint := pg_temp.kr_id('sogn'); v_foer record;
BEGIN
  -- Gods-sættet: fortryd uden force → stedet væk, godssted_id NULL.
  SELECT id INTO v_cs FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'estate' AND subjekt_id = v_a;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v_res := public.red_fortryd_change_set(v_cs, false);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af gods-sættet gav divergenser: %', v_res; END IF;
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_nyt) OR (SELECT godssted_id FROM public.estate WHERE id = v_a) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: fortryd af gods-sættet fjernede ikke stedet / godssted_id';
  END IF;
  -- Sted-sættet: et friskt sted med Wikidata-punkt og QID flyttes → fortryd → førtilstanden (kilde wikidata, punkt, QID).
  INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed,wikidata_qid)
    VALUES ('Testby (fortryd)','by',55.5,10.5,'wikidata','sikker','Q999003') RETURNING id INTO v_sogn;
  SELECT * INTO v_foer FROM public.place WHERE id = v_sogn;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 56.5, 11.5, ''sikker'')', v_sogn));
  IF (SELECT koord_kilde FROM public.place WHERE id = v_sogn) <> 'redaktoer' THEN RAISE EXCEPTION 'FEJL: flyt gav ikke redaktoer'; END IF;
  SELECT id INTO v_cs FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'place' AND subjekt_id = v_sogn
   ORDER BY id DESC LIMIT 1;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v_res := public.red_fortryd_change_set(v_cs, false);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af sted-sættet gav divergenser: %', v_res; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place p WHERE p.id = v_sogn AND p.lat IS NOT DISTINCT FROM v_foer.lat
                    AND p.lon IS NOT DISTINCT FROM v_foer.lon AND p.koord_kilde IS NOT DISTINCT FROM v_foer.koord_kilde
                    AND p.koord_sikkerhed IS NOT DISTINCT FROM v_foer.koord_sikkerhed
                    AND p.wikidata_qid IS NOT DISTINCT FROM v_foer.wikidata_qid
                    AND p.koord_kilde = 'wikidata' AND p.lat = 55.5 AND p.lon = 10.5 AND p.wikidata_qid = 'Q999003') THEN
    RAISE EXCEPTION 'FEJL: fortryd af sted-sættet gav ikke førtilstanden tilbage';
  END IF;
END
$t9$;

-- ---------- 9c. fjernet_punkt_fortrydes (redaktion-etape1, #552) ----------
-- Fjernelsen af et punkt fortrydes uden force, og punkt, sikkerhed, kilde og QID er som før: både et punkt, redaktøren selv
-- satte, og et Wikidata-punkt (hvor fjernelsen også skiftede kilden).
DO $t9c$
DECLARE v_red bigint; v_wd bigint; v_p bigint; v_cs bigint; v_foer record; v_r record;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('Eksempelby (fjernet punkt)','by') RETURNING id INTO v_red;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.5, 10.5, ''sikker'')', v_red));
  INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed,wikidata_qid)
    VALUES ('Eksempelby (fjernet Wikidata-punkt)','by',55.5,10.5,'wikidata','sikker','Q999004') RETURNING id INTO v_wd;
  FOREACH v_p IN ARRAY ARRAY[v_red, v_wd] LOOP
    SELECT lat, lon, koord_kilde, koord_sikkerhed, wikidata_qid INTO v_foer FROM public.place WHERE id = v_p;
    IF v_foer.lat IS DISTINCT FROM 55.5 OR v_foer.lon IS DISTINCT FROM 10.5 THEN
      RAISE EXCEPTION 'FEJL: fjernet_punkt_fortrydes: udgangspunktet er forkert: %', v_foer;
    END IF;
    PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, NULL, NULL, NULL)', v_p));
    IF (SELECT lat IS NOT NULL OR lon IS NOT NULL OR koord_sikkerhed IS NOT NULL OR koord_kilde IS DISTINCT FROM 'redaktoer'
          FROM public.place WHERE id = v_p) THEN
      RAISE EXCEPTION 'FEJL: fjernet_punkt_fortrydes: punktet blev ikke fjernet';
    END IF;
    SELECT id INTO v_cs FROM public.change_set WHERE operation = 'kortredaktoer' AND subjekt_type = 'place' AND subjekt_id = v_p
     ORDER BY id DESC LIMIT 1;
    IF pg_temp.kr_koer(format('SELECT (public.red_fortryd_change_set(%s, false)->>''divergenser'')::bigint', v_cs)) IS DISTINCT FROM 0 THEN
      RAISE EXCEPTION 'FEJL: fjernet_punkt_fortrydes: fortryd gav divergenser';
    END IF;
    SELECT lat, lon, koord_kilde, koord_sikkerhed, wikidata_qid INTO v_r FROM public.place WHERE id = v_p;
    IF v_r IS DISTINCT FROM v_foer THEN
      RAISE EXCEPTION 'FEJL: fjernet_punkt_fortrydes gav %, ventede %', v_r, v_foer;
    END IF;
  END LOOP;
END
$t9c$;

-- ---------- 9d. sted_aendret_imens (versionsvagten, redaktion-etape1, #552) ----------
DO $t9d$
DECLARE v_p bigint; v_q bigint; v_cs int; v_kald text;
  v_imens CONSTANT text := 'STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det';
BEGIN
  INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed)
    VALUES ('Eksempelby (ændret imens)','by',55.6,10.5,'redaktoer','sikker') RETURNING id INTO v_p;
  INSERT INTO public.place(navn,type,wikidata_qid) VALUES ('Eksempelby (kun QID)','by','Q999005') RETURNING id INTO v_q;
  v_cs := pg_temp.kr_antal_saet();
  -- Kaldet har altid en forventning: %1$s sted, %2$s–%5$s forventet lat, lon, sikkerhed og QID.
  v_kald := 'SELECT public.red_placer_sted(%1$s, 56.1, 11.1, ''omtrentlig'', p_forventet_lat => %2$L, p_forventet_lon => %3$L,'
         || ' p_forventet_sikkerhed => %4$L, p_forventet_qid => %5$L)';
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: bredden', format(v_kald, v_p, 55.5, 10.5, 'sikker', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: længden', format(v_kald, v_p, 55.6, 10.4, 'sikker', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: over tolerancen', format(v_kald, v_p, 55.6 + 1e-8, 10.5, 'sikker', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: NaN', format(v_kald, v_p, 'NaN', 10.5, 'sikker', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: sikkerheden', format(v_kald, v_p, 55.6, 10.5, 'omtrentlig', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: sikkerheden ikke forventet', format(v_kald, v_p, 55.6, 10.5, NULL, NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: QID mod intet', format(v_kald, v_p, 55.6, 10.5, 'sikker', 'Q1'), '40001', v_imens);
  -- Netop én side er NULL: punktet er sat imens, fjernet imens, eller kun den ene koordinat er forventet.
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: kun bredden forventet', format(v_kald, v_p, 55.6, NULL, 'sikker', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: kun længden forventet', format(v_kald, v_p, NULL, 10.5, 'sikker', NULL), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: punktet er fjernet', format(v_kald, v_q, 55.6, 10.5, NULL, 'Q999005'), '40001', v_imens);
  -- Også et kald, der intet ville ændre, afvises, når forventningen er forældet.
  PERFORM pg_temp.kr_afvist('sted_aendret_imens: uden ændring',
    format('SELECT public.red_placer_sted(%s, 55.6, 10.5, ''sikker'', p_forventet_lat => 55.5, p_forventet_lon => 10.5, p_forventet_sikkerhed => ''sikker'')', v_p),
    '40001', v_imens);
  IF pg_temp.kr_antal_saet() <> v_cs
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p AND lat = 55.6 AND lon = 10.5 AND koord_sikkerhed = 'sikker')
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_q AND lat IS NULL AND wikidata_qid = 'Q999005') THEN
    RAISE EXCEPTION 'FEJL: sted_aendret_imens: et afvist kald ændrede stedet eller efterlod et sæt';
  END IF;
  -- Inden for tolerancen (prod udskriver double med 15 cifre): lykkes og gemmer den nye værdi.
  UPDATE public.place SET lat = 55.5 WHERE id = v_p;
  PERFORM pg_temp.kr_koer_void(format(v_kald, v_p, (55.5::float8 + 1e-10::float8)::text, 10.5, 'sikker', NULL));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p AND lat = 56.1 AND lon = 11.1 AND koord_sikkerhed = 'omtrentlig')
     OR pg_temp.kr_antal_saet() <> v_cs + 1 THEN
    RAISE EXCEPTION 'FEJL: sted_aendret_imens: en forventning inden for tolerancen blev ikke gennemført i ét sæt';
  END IF;
  -- Et sted uden punkt, men med QID: forventningen er QID'et alene.
  PERFORM pg_temp.kr_koer_void(format(v_kald, v_q, NULL, NULL, NULL, 'Q999005'));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_q AND lat = 56.1 AND lon = 11.1 AND wikidata_qid = 'Q999005') THEN
    RAISE EXCEPTION 'FEJL: sted_aendret_imens: et sted med kun QID kunne ikke placeres med den rette forventning';
  END IF;
END
$t9d$;

-- ---------- 9e. forventet_tom og gammelt_kald_virker (redaktion-etape1, #552) ----------
DO $t9e$
DECLARE v_p bigint; v_q bigint; v_tom bigint; v_fj bigint; v_cs int; k text;
  v_imens CONSTANT text := 'STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det';
  v_modstrid CONSTANT text := 'STED_FORVENTNING_MODSTRIDENDE: p_forventet_tom udelukker p_forventet_lat/lon/sikkerhed/qid';
BEGIN
  INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed)
    VALUES ('Eksempelby (med punkt)','by',55.5,10.5,'redaktoer','sikker') RETURNING id INTO v_p;
  INSERT INTO public.place(navn,type,wikidata_qid) VALUES ('Eksempelby (QID uden punkt)','by','Q1') RETURNING id INTO v_q;
  INSERT INTO public.place(navn,type) VALUES ('Eksempelby (tom)','by') RETURNING id INTO v_tom;
  -- Et sted, hvis punkt redaktøren har fjernet, er også tomt (kilden »redaktoer« tæller ikke).
  INSERT INTO public.place(navn,type,koord_kilde) VALUES ('Eksempelby (fjernet)','by','redaktoer') RETURNING id INTO v_fj;
  v_cs := pg_temp.kr_antal_saet();
  PERFORM pg_temp.kr_afvist('forventet_tom: stedet har et punkt',
    format('SELECT public.red_placer_sted(%s, 56.1, 11.1, ''sikker'', p_forventet_tom => true)', v_p), '40001', v_imens);
  PERFORM pg_temp.kr_afvist('forventet_tom: stedet har kun et QID',
    format('SELECT public.red_placer_sted(%s, 56.1, 11.1, ''sikker'', p_forventet_tom => true)', v_q), '40001', v_imens);
  FOREACH k IN ARRAY ARRAY['p_forventet_lat => 55.5', 'p_forventet_lon => 10.5', 'p_forventet_sikkerhed => ''sikker''',
                           'p_forventet_qid => ''Q1'''] LOOP
    PERFORM pg_temp.kr_afvist('forventet_tom: modstridende med ' || k,
      format('SELECT public.red_placer_sted(%s, 56.1, 11.1, ''sikker'', %s, p_forventet_tom => true)', v_tom, k), '22023', v_modstrid);
  END LOOP;
  IF pg_temp.kr_antal_saet() <> v_cs
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p AND lat = 55.5 AND lon = 10.5)
     OR EXISTS (SELECT 1 FROM public.place WHERE id IN (v_q, v_tom) AND lat IS NOT NULL) THEN
    RAISE EXCEPTION 'FEJL: forventet_tom: et afvist kald ændrede et sted eller efterlod et sæt';
  END IF;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.5, 10.5, ''sikker'', p_forventet_tom => true)', v_tom));
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.5, 10.5, ''sikker'', p_forventet_tom => true)', v_fj));
  IF (SELECT count(*) FROM public.place WHERE id IN (v_tom, v_fj) AND lat = 55.5 AND lon = 10.5 AND koord_sikkerhed = 'sikker') <> 2
     OR pg_temp.kr_antal_saet() <> v_cs + 2 THEN
    RAISE EXCEPTION 'FEJL: forventet_tom: et tomt sted blev ikke placeret i ét sæt';
  END IF;
  -- NULL læses som false: ingen kontrol.
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 56.1, 11.1, ''sikker'', p_forventet_tom => NULL)', v_p));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p AND lat = 56.1 AND lon = 11.1) THEN
    RAISE EXCEPTION 'FEJL: forventet_tom => NULL gennemførte ikke placeringen';
  END IF;

  -- gammelt_kald_virker: den gamle signatur findes ikke, og et kald uden forventning lykkes som før.
  IF to_regprocedure('public.red_placer_sted(bigint,double precision,double precision,text,boolean)') IS NOT NULL
     OR (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'red_placer_sted') <> 1 THEN
    RAISE EXCEPTION 'FEJL: gammelt_kald_virker: red_placer_sted findes i mere end én udgave (PostgREST kan ikke vælge)';
  END IF;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.5, 10.5, ''sikker'')', v_q));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_q AND lat = 55.5 AND lon = 10.5 AND koord_sikkerhed = 'sikker' AND wikidata_qid = 'Q1') THEN
    RAISE EXCEPTION 'FEJL: gammelt_kald_virker: kaldet med fire argumenter satte ikke punktet';
  END IF;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, NULL, NULL, NULL, true)', v_q));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_q AND lat IS NULL AND lon IS NULL AND koord_sikkerhed IS NULL AND wikidata_qid IS NULL) THEN
    RAISE EXCEPTION 'FEJL: gammelt_kald_virker: kaldet med fem argumenter fjernede ikke punkt og QID';
  END IF;
END
$t9e$;

-- ---------- 10. 7b: åbent vindue låser, lukket vindue tillader ----------
-- Den mindste lovlige fixtur: en creation_import og en creation_import_write for Testgård (place) og gods D (estate).
-- FK-kæden (source, writer-profil, autorisation, batch) springes over med session_replication_role = replica (kræver
-- superbruger; CHECK'erne gælder stadig).
DO $t10$
DECLARE v_gaard bigint := pg_temp.kr_id('gaard'); v_d bigint := pg_temp.kr_id('d'); v_imp uuid := gen_random_uuid(); v_src bigint; v_p7 bigint; v_e bigint;
  v_p jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'kr-profil', 'profile_sha256', repeat('a', 64)));
BEGIN
  INSERT INTO public.source(titel) VALUES ('Testkilde (kortredaktør)') RETURNING id INTO v_src;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
    VALUES (v_imp,'kortred-test-import',v_src,v_p,private.reimport_canonical_json_sha256(v_p),'skrevet',gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),1,'place',jsonb_build_object('id',v_gaard),'INSERT','slettes',true);
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),2,'estate',jsonb_build_object('id',v_d),'INSERT','slettes',true);
  -- En skriverække med uuid som pk-id (som private.reimport_batch): prædikatet må ikke kaste 22P02 på den.
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),3,'private.reimport_batch',jsonb_build_object('id',gen_random_uuid()),'INSERT','audit',true);
  -- M2: et gods, hvis sted en åben 7b-import har skrevet.
  INSERT INTO public.place(navn,type) VALUES ('Teststed (7b)','by') RETURNING id INTO v_p7;
  INSERT INTO public.estate(navn,sted_id) VALUES ('Testgods E',v_p7) RETURNING id INTO v_e;
  INSERT INTO kr_id VALUES ('e',v_e);
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),4,'place',jsonb_build_object('id',v_p7),'INSERT','slettes',true);
  SET LOCAL session_replication_role = origin;
  PERFORM set_config('kr.import', v_imp::text, true);
  IF NOT private.kortred_7b_aaben('place', v_gaard) OR NOT private.kortred_7b_aaben('estate', v_d)
     OR private.kortred_7b_aaben('place', pg_temp.kr_id('sogn')) OR private.kortred_7b_aaben('estate', -1) OR private.kortred_7b_aaben('sted', v_gaard) THEN
    RAISE EXCEPTION 'FEJL: kortred_7b_aaben giver forkert svar for åbent vindue';
  END IF;
END
$t10$;
SELECT pg_temp.kr_afvist('sted i åben 7b', format('SELECT public.red_placer_sted(%s, 55.5, 10.5, ''sikker'')', pg_temp.kr_id('gaard')), '55000', 'KORTRED_7B_AABEN');
SELECT pg_temp.kr_afvist('gods i åben 7b', format('SELECT public.red_placer_gods(%s, 55.5, 10.5, ''sikker'')', pg_temp.kr_id('d')), '55000', 'KORTRED_7B_AABEN');
SELECT pg_temp.kr_afvist('gods på 7b-skrevet sted', format('SELECT public.red_placer_gods(%s, 55.5, 10.5, ''sikker'')', pg_temp.kr_id('e')), '55000', 'KORTRED_7B_AABEN');
-- Med uuid-rækken i skriveloggen virker en placering af et uberørt sted stadig (ingen 22P02).
SELECT pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.7, 10.7, ''sikker'')', pg_temp.kr_id('sogn')));
DO $t10b$
DECLARE v jsonb := pg_temp.kr_liste();
BEGIN
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'steder') s WHERE (s->>'id')::bigint = pg_temp.kr_id('gaard') AND (s->>'laast_7b')::boolean)
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'godser') g WHERE (g->>'id')::bigint = pg_temp.kr_id('d') AND (g->>'laast_7b')::boolean)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v->'steder') s WHERE (s->>'id')::bigint = pg_temp.kr_id('sogn') AND (s->>'laast_7b')::boolean) THEN
    RAISE EXCEPTION 'FEJL: listen viser ikke laast_7b = true for de skrevne rækker (og kun dem)';
  END IF;
  -- Lukket vindue: tilladt.
  UPDATE private.creation_import SET vindue_lukket_at = clock_timestamp(), vindue_lukket_grund = 'kr-test'
   WHERE id = current_setting('kr.import')::uuid;
  IF private.kortred_7b_aaben('place', pg_temp.kr_id('gaard')) THEN RAISE EXCEPTION 'FEJL: lukket vindue regnes stadig som åbent'; END IF;
  PERFORM pg_temp.kr_koer_void(format('SELECT public.red_placer_sted(%s, 55.5, 10.5, ''sikker'')', pg_temp.kr_id('gaard')));
  IF (SELECT lat FROM public.place WHERE id = pg_temp.kr_id('gaard')) <> 55.5 THEN RAISE EXCEPTION 'FEJL: placering ved lukket vindue virkede ikke'; END IF;
  -- Fortrudt import: tilladt, selv om vinduet står åbent.
  UPDATE private.creation_import SET vindue_lukket_at = NULL, vindue_lukket_grund = NULL, status = 'fortrudt'
   WHERE id = current_setting('kr.import')::uuid;
  IF private.kortred_7b_aaben('estate', pg_temp.kr_id('d')) THEN RAISE EXCEPTION 'FEJL: fortrudt import regnes stadig som åben'; END IF;
END
$t10b$;

ROLLBACK;
\echo 'OK test-kortredaktoer'
