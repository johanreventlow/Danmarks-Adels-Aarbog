\set ON_ERROR_STOP on

-- Slet et ubrugt sted (#746, blok steder-slet): red_slet_sted afviser ved hver henvisningstype, sletter et ubrugt sted med
-- dets navneformer i ét ændringssæt, som red_fortryd_change_set genskaber, og respekterer 7b-låsen.
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske stednavne).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som p_kalder (redaktion | medlem | gaest) og kræv SQLSTATE p_state, p_kode forrest i fejlteksten og (når
-- givet) p_detalje som del af DETAIL.
CREATE FUNCTION pg_temp.ss_afvist(p_navn text, p_sql text, p_state text, p_kode text, p_kalder text DEFAULT 'redaktion',
  p_detalje text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_det text;
BEGIN
  BEGIN
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM set_config('request.jwt.claim.sub', CASE p_kalder
      WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03'
      WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
    EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT, v_det = PG_EXCEPTION_DETAIL;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  IF v_state IS NULL THEN
    RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
  END IF;
  IF v_state <> p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1)
     OR (p_detalje IS NOT NULL AND strpos(coalesce(v_det, ''), p_detalje) = 0) THEN
    RAISE EXCEPTION 'FEJL: % gav % / % / %, ventede % med % og %', p_navn, v_state, v_msg, v_det, p_state,
      coalesce(p_kode, '(vilkårlig tekst)'), coalesce(p_detalje, '(vilkårlig detalje)');
  END IF;
END
$f$;

-- Klientkald som redaktionen; sættets id gemmes i ss.cs.
CREATE FUNCTION pg_temp.ss_kald(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql INTO v;
  RESET ROLE;
  PERFORM set_config('ss.cs', coalesce(current_setting('app.change_set_id', true), ''), true);
  RETURN v;
END
$f$;

-- De udskudte vagter (trg_place_slet_i_brug, trg_fact_stedform_invariant) kører nu; bagefter er alt udskudt igen.
CREATE FUNCTION pg_temp.ss_vagter() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
END
$f$;

-- 7b-lås på én række: en åben import, der har skrevet rækken (indsat som ejer med triggerne slået fra).
CREATE FUNCTION pg_temp.ss_7b(p_tabel text, p_pk jsonb) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE v_imp uuid := gen_random_uuid(); v_src bigint;
  v_p jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'ss-profil', 'profile_sha256', repeat('d', 64)));
BEGIN
  INSERT INTO public.source(titel) VALUES ('Testkilde (steder-slet)') RETURNING id INTO v_src;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
    VALUES (v_imp,'ss-' || v_imp,v_src,v_p,private.reimport_canonical_json_sha256(v_p),'skrevet',gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),1,p_tabel,p_pk,'INSERT','slettes',true);
  SET LOCAL session_replication_role = origin;
  RETURN v_imp;
END
$f$;

-- story.skabt_af defaulter til auth.uid(); giv det en (opdigtet) bruger.
SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', false) IS NOT NULL AS sub;

-- 1. Rettigheder og ukendt sted.
DO $t1$
DECLARE v_x bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Sletteby Ret', 'by') RETURNING id INTO v_x;
  PERFORM pg_temp.ss_afvist('som medlem', format('SELECT public.red_slet_sted(%s)', v_x), 'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.ss_afvist('som gæst', format('SELECT public.red_slet_sted(%s)', v_x), '42501', NULL, 'gaest');
  PERFORM pg_temp.ss_afvist('ukendt sted', 'SELECT public.red_slet_sted(-987654321)', 'P0002', 'PLACE_UKENDT');
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_x) THEN
    RAISE EXCEPTION 'FEJL: et afvist kald slettede stedet';
  END IF;
END
$t1$;

-- 2. Afvisning ved hver henvisningstype: et nyt sted pr. tilfælde med netop én slags henvisning. Stedet står bagefter.
DO $t2$
DECLARE v_pl bigint; v_gods bigint; v_n bigint; v_f bigint; r record;
BEGIN
  INSERT INTO public.estate(navn) VALUES ('Slettegods') RETURNING id INTO v_gods;
  FOR r IN SELECT * FROM (VALUES
      ('fact.sted_id',
       $q$INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('estate', %2$s, 'ss-sted', %1$s)$q$),
      ('estate.sted_id', $q$INSERT INTO public.estate(navn, sted_id) VALUES ('Slettegods sted', %1$s)$q$),
      ('estate.godssted_id', $q$INSERT INTO public.estate(navn, godssted_id) VALUES ('Slettegods godssted', %1$s)$q$),
      ('place.parent_id', $q$INSERT INTO public.place(navn, type, parent_id) VALUES ('Slettebarn', 'bydel', %1$s)$q$),
      ('note.target', $q$INSERT INTO public.note(target_type, target_id, indhold) VALUES ('place', %1$s, 'en note')$q$),
      ('relation.subjekt',
       $q$INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('Place', %1$s, 'estate', %2$s, 'ss-rolle')$q$),
      ('story.tekst-maerke',
       $q$INSERT INTO public.story(subjekt_type, subjekt_id, tekst) VALUES ('estate', %2$s, format('Ved [[place:%1$s|Slettested]] lå et gods.'))$q$)
    ) v(kilde, sql) LOOP
    INSERT INTO public.place(navn, type) VALUES ('Slettested ' || r.kilde, 'by') RETURNING id INTO v_pl;
    INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (v_pl, 'Slettested gl. ' || r.kilde, 'import');
    EXECUTE format(r.sql, v_pl, v_gods);
    PERFORM pg_temp.ss_afvist('henvisning ' || r.kilde, format('SELECT public.red_slet_sted(%s)', v_pl),
      '55000', 'PLACE_HAR_HENVISNINGER', 'redaktion', r.kilde || '=1');
    IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_pl)
       OR NOT EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_pl) THEN
      RAISE EXCEPTION 'FEJL: afvisningen ved % slettede stedet eller formen', r.kilde;
    END IF;
  END LOOP;

  -- En navneform, der er koblet til et faktum, nævnes for sig (ud over faktummets sted_id).
  INSERT INTO public.place(navn, type) VALUES ('Slettested koblet', 'by') RETURNING id INTO v_pl;
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (v_pl, 'Slettested koblet gl.', 'import')
    RETURNING id INTO v_n;
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('estate', v_gods, 'ss-koblet', v_pl)
    RETURNING id INTO v_f;
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (v_f, v_n);
  PERFORM pg_temp.ss_afvist('koblet navneform', format('SELECT public.red_slet_sted(%s)', v_pl),
    '55000', 'PLACE_HAR_HENVISNINGER', 'redaktion', 'fact.sted_id=1, fact_stedform.navneform_id=1');
  PERFORM pg_temp.ss_vagter();
END
$t2$;

-- 3. Sletning af et ubrugt sted med to navneformer (en med detalje og fravalgt opslag), og fortryd genskaber dem.
DO $t3$
DECLARE v_sogn bigint; v_pl bigint; v_r jsonb; v_cs bigint; v_foer text; v_former_foer text; v_efter text;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Slettesogn', 'sogn') RETURNING id INTO v_sogn;
  INSERT INTO public.place(navn, type, parent_id, lat, lon, koord_kilde, koord_sikkerhed)
    VALUES ('Fejludtræk Slettested, Slettesogn', 'by', v_sogn, 55.5, 10.5, 'redaktoer', 'omtrentlig') RETURNING id INTO v_pl;
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (v_pl, 'Fejludtræk Slettested', 'import');
  INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag)
    VALUES (v_pl, 'koret i Fejludtræk', 'koret', 'redaktion', false);
  v_foer := (SELECT to_jsonb(p)::text FROM public.place p WHERE p.id = v_pl);
  v_former_foer := (SELECT string_agg(to_jsonb(n)::text, ',' ORDER BY n.id) FROM public.place_navneform n WHERE n.place_id = v_pl);

  v_r := pg_temp.ss_kald(format('SELECT public.red_slet_sted(%s)', v_pl));
  v_cs := nullif(current_setting('ss.cs'), '')::bigint;
  IF v_r IS DISTINCT FROM jsonb_build_object('id', v_pl, 'navneformer', 2) THEN
    RAISE EXCEPTION 'FEJL: sletningen gav %', v_r;
  END IF;
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_pl) OR EXISTS (SELECT 1 FROM public.place_navneform WHERE place_id = v_pl) THEN
    RAISE EXCEPTION 'FEJL: stedet eller dets navneformer står der stadig';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_sogn) THEN
    RAISE EXCEPTION 'FEJL: sletningen rørte forælderen';
  END IF;
  IF v_cs IS NULL OR NOT EXISTS (SELECT 1 FROM public.change_set c WHERE c.id = v_cs AND c.operation = 'red_slet_sted'
                                    AND c.subjekt_type = 'place' AND c.subjekt_id = v_pl) THEN
    RAISE EXCEPTION 'FEJL: sletningen gav ikke ét red_slet_sted-sæt med stedet som subjekt (sæt %)', v_cs;
  END IF;
  -- Historikken læser sættet som en sletning, ikke som en sammenlægning (begge sletter et sted).
  IF private.historik_handling(v_cs) IS DISTINCT FROM 'red_slet_sted' THEN
    RAISE EXCEPTION 'FEJL: historikken læser sletningen som %', private.historik_handling(v_cs);
  END IF;
  PERFORM pg_temp.ss_vagter();

  v_r := pg_temp.ss_kald(format('SELECT public.red_fortryd_change_set(%s, false)', v_cs));
  PERFORM pg_temp.ss_vagter();
  v_efter := (SELECT to_jsonb(p)::text FROM public.place p WHERE p.id = v_pl);
  IF v_efter IS DISTINCT FROM v_foer THEN
    RAISE EXCEPTION E'FEJL: fortryd genskabte ikke stedet\n  før:   %\n  efter: %', v_foer, v_efter;
  END IF;
  IF (SELECT string_agg(to_jsonb(n)::text, ',' ORDER BY n.id) FROM public.place_navneform n WHERE n.place_id = v_pl)
     IS DISTINCT FROM v_former_foer THEN
    RAISE EXCEPTION 'FEJL: fortryd genskabte ikke navneformerne';
  END IF;
END
$t3$;

-- 4. Et ubrugt relativt sted og et sted uden navn kan også slettes.
DO $t4$
DECLARE v_rel bigint; v_tom bigint; v_r jsonb;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Slettekirke s.st.', 'relativ_henvisning') RETURNING id INTO v_rel;
  INSERT INTO public.place(navn, type) VALUES (NULL, 'by') RETURNING id INTO v_tom;
  v_r := pg_temp.ss_kald(format('SELECT public.red_slet_sted(%s)', v_rel));
  IF v_r IS DISTINCT FROM jsonb_build_object('id', v_rel, 'navneformer', 0) OR EXISTS (SELECT 1 FROM public.place WHERE id = v_rel) THEN
    RAISE EXCEPTION 'FEJL: det relative sted blev ikke slettet (%)', v_r;
  END IF;
  v_r := pg_temp.ss_kald(format('SELECT public.red_slet_sted(%s)', v_tom));
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_tom)
     OR (SELECT c.summary FROM public.change_set c WHERE c.id = current_setting('ss.cs')::bigint) NOT LIKE '%(uden navn)%' THEN
    RAISE EXCEPTION 'FEJL: stedet uden navn blev ikke slettet med en læsbar beskrivelse';
  END IF;
  PERFORM pg_temp.ss_vagter();
END
$t4$;

-- 5. 7b: et sted eller en navneform, som en åben import har skrevet, kan ikke slettes; efter lukket vindue kan det.
DO $t5$
DECLARE v_a bigint; v_b bigint; v_n bigint; v_imp uuid;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Importby', 'by') RETURNING id INTO v_a;
  v_imp := pg_temp.ss_7b('place', jsonb_build_object('id', v_a));
  PERFORM pg_temp.ss_afvist('7b-låst sted', format('SELECT public.red_slet_sted(%s)', v_a), '55000', 'PLACE_7B_LAAST');

  INSERT INTO public.place(navn, type) VALUES ('Formby', 'by') RETURNING id INTO v_b;
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (v_b, 'Formby gl.', 'import') RETURNING id INTO v_n;
  PERFORM pg_temp.ss_7b('place_navneform', jsonb_build_object('id', v_n));
  PERFORM pg_temp.ss_afvist('7b-låst navneform', format('SELECT public.red_slet_sted(%s)', v_b), '55000', 'PLACE_7B_LAAST');
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id IN (v_a, v_b) HAVING count(*) = 2) THEN
    RAISE EXCEPTION 'FEJL: en 7b-afvisning slettede et sted';
  END IF;

  UPDATE private.creation_import SET vindue_lukket_at = clock_timestamp(), vindue_lukket_grund = 'ss-test' WHERE id = v_imp;
  PERFORM pg_temp.ss_kald(format('SELECT public.red_slet_sted(%s)', v_a));
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_a) THEN
    RAISE EXCEPTION 'FEJL: stedet blev ikke slettet efter lukket 7b-vindue';
  END IF;
  PERFORM pg_temp.ss_vagter();
END
$t5$;

-- 6. Låsene slippes ikke for tidligt og tages i rækkefølge: efter et kald holder transaktionen fortryd/slet-låsen delt
-- og strukturlåsen eksklusivt.
DO $t6$
DECLARE v_x bigint;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Laaseby', 'by') RETURNING id INTO v_x;
  PERFORM pg_temp.ss_kald(format('SELECT public.red_slet_sted(%s)', v_x));
  IF NOT EXISTS (SELECT 1 FROM pg_locks l WHERE l.locktype = 'advisory' AND l.pid = pg_backend_pid() AND l.mode = 'ShareLock'
                    AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-fortryd-slet', 0))
     OR NOT EXISTS (SELECT 1 FROM pg_locks l WHERE l.locktype = 'advisory' AND l.pid = pg_backend_pid() AND l.mode = 'ExclusiveLock'
                    AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-steder-struktur', 0)) THEN
    RAISE EXCEPTION 'FEJL: red_slet_sted holder ikke fortryd/slet-låsen delt og strukturlåsen';
  END IF;
END
$t6$;

-- 7. Den udskudte trg_place_slet_i_brug er sidste værn: en henvisning, der opstår efter kaldets tjek i samme transaktion
-- (her indsat uden om notens egen målvagt), afvises ved commit med PLACE_I_BRUG.
DO $t7$
DECLARE v_x bigint; v_state text; v_msg text;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Vaernby', 'by') RETURNING id INTO v_x;
  PERFORM pg_temp.ss_kald(format('SELECT public.red_slet_sted(%s)', v_x));
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('place', v_x, 'Opdigtet note');
  SET LOCAL session_replication_role = origin;
  BEGIN
    SET CONSTRAINTS ALL IMMEDIATE;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  SET CONSTRAINTS ALL DEFERRED;
  IF v_state IS DISTINCT FROM '23503' OR strpos(v_msg, 'PLACE_I_BRUG') <> 1 THEN
    RAISE EXCEPTION 'FEJL: sidste værn gav % / %, ventede 23503 PLACE_I_BRUG', v_state, v_msg;
  END IF;
END
$t7$;

ROLLBACK;

-- 8. Isolationsvagten: under REPEATABLE READ afvises kaldet med PLACE_ISOLATION (0A000), før noget slettes. Egen
-- transaktion (isolationen sættes ved BEGIN).
BEGIN ISOLATION LEVEL REPEATABLE READ;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
DO $t8$
DECLARE v_x bigint; v_state text; v_msg text;
BEGIN
  INSERT INTO public.place(navn, type) VALUES ('Isolationsby', 'by') RETURNING id INTO v_x;
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_slet_sted(v_x);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  RESET ROLE;
  IF v_state IS DISTINCT FROM '0A000' OR strpos(v_msg, 'PLACE_ISOLATION') <> 1 THEN
    RAISE EXCEPTION 'FEJL: red_slet_sted under REPEATABLE READ gav % / %, ventede 0A000 PLACE_ISOLATION', v_state, v_msg;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_x) THEN
    RAISE EXCEPTION 'FEJL: red_slet_sted slettede under REPEATABLE READ';
  END IF;
END
$t8$;
ROLLBACK;
\echo 'OK test-steder-slet'
