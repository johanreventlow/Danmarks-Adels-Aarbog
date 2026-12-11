\set ON_ERROR_STOP on

-- Kortets koordinater, spor 2 (Wikidata), task 2: kernefunktionerne private.saet_stedkoordinat og private.opret_godssted
-- (spec docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md, A-C). Begge skriver kun i et aktivt ændringssæt
-- (KORT_SPOR2_INTET_SAET), kræver strukturlåsen (indgangen tager den) og skriver koordinat og proveniens i én UPDATE. Testen dækker
-- også fortrydelsen: kernens eget sæt fortrydes uden force, et ældre estate-sæt (H2) fortrydes uden force og lader
-- godssted_id stå, og et sæt, der vil slette et sted i brug som godssted, afvises af FK'en (23503), også med force.
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske stednavne).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql og kræv SQLSTATE p_state og (når p_kode er givet) p_kode forrest i fejlteksten.
CREATE FUNCTION pg_temp.k2_afvist(p_navn text, p_sql text, p_state text, p_kode text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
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

-- Åbn et frisk ændringssæt som redaktøren (ejerrollen kalder private.*; uid'en giver sættets aktør). Returnerer sættets id.
-- Tager først låsene som en indgang (steder fase 3): fortryd/slet-låsen delt, så strukturlåsen — hjælperne asserter kun.
-- Låsene er transaktionslokale og holdes derefter resten af filen (re-entrante ved næste kald).
CREATE FUNCTION pg_temp.k2_saet() RETURNS bigint LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  RETURN public.begin_change_set('kort_spor2_test', 'Testsæt (kort spor 2)', 'place', NULL);
END
$f$;

-- Luk sættet: intet aktivt sæt og ingen uid bagefter (begin_change_set genbruger ellers det aktive sæt).
CREATE FUNCTION pg_temp.k2_slut() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END
$f$;

-- Fortryd et sæt som redaktøren (rolle OG uid, som kalder-matrix). Fejler fortrydelsen, rulles rolle og uid tilbage med
-- undertransaktionen hos kalderen (k2_afvist).
CREATE FUNCTION pg_temp.k2_fortryd(p_cs bigint, p_force boolean) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v := public.red_fortryd_change_set(p_cs, p_force);
  RESET ROLE;
  PERFORM pg_temp.k2_slut();
  RETURN v;
END
$f$;

-- ---------- 0. Rettigheder og form ----------
DO $t0$
DECLARE f regprocedure; v_rolle text; v_def text;
BEGIN
  FOREACH f IN ARRAY ARRAY['private.saet_stedkoordinat(bigint,double precision,double precision,text,text,text,text)'::regprocedure,
                           'private.opret_godssted(bigint[],text,bigint,text,bigint)'::regprocedure] LOOP
    FOREACH v_rolle IN ARRAY ARRAY['public','anon','authenticated','service_role'] LOOP
      IF v_rolle = 'public' THEN
        IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    WHERE p.oid = f AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
          RAISE EXCEPTION 'FEJL: % kan kaldes af PUBLIC', f;
        END IF;
      ELSIF has_function_privilege(v_rolle, f, 'EXECUTE') THEN
        RAISE EXCEPTION 'FEJL: % kan kaldes af %', f, v_rolle;
      END IF;
    END LOOP;
    IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = f) THEN
      RAISE EXCEPTION 'FEJL: % er ikke SECURITY DEFINER', f;
    END IF;
    IF NOT (SELECT 'search_path=pg_catalog, public, private' = ANY(p.proconfig) FROM pg_proc p WHERE p.oid = f) THEN
      RAISE EXCEPTION 'FEJL: % har ikke search_path = pg_catalog, public, private', f;
    END IF;
    v_def := pg_get_functiondef(f);
    -- Steder fase 3: hjælperne tager ingen låse selv; de asserter strukturlåsen (indgangen tager låsene i rækkefølge).
    IF strpos(v_def, 'private.assert_steder_struktur()') = 0 OR strpos(v_def, 'pg_advisory_xact_lock') > 0 THEN
      RAISE EXCEPTION 'FEJL: % asserter ikke strukturlåsen (eller tager selv en advisory-lås)', f;
    END IF;
  END LOOP;
END
$t0$;

-- ---------- 1. Uden aktivt sæt: afvist, intet skrevet ----------
DO $t1$
DECLARE v_pl bigint; v_est bigint; v_cs_foer bigint; v_ev_foer bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('t-k2-intet','by') RETURNING id INTO v_pl;
  INSERT INTO public.estate(navn) VALUES ('t-k2-intet-gods') RETURNING id INTO v_est;
  SELECT count(*) INTO v_cs_foer FROM public.change_set;
  SELECT count(*) INTO v_ev_foer FROM public.change_event;
  PERFORM pg_temp.k2_slut();
  PERFORM pg_temp.k2_afvist('saet_stedkoordinat uden sæt',
    format($q$SELECT private.saet_stedkoordinat(%s, 55.1, 12.1, 'wikidata', 'Q42', 'sikker', NULL)$q$, v_pl),
    '55000', 'KORT_SPOR2_INTET_SAET');
  PERFORM pg_temp.k2_afvist('opret_godssted uden sæt',
    format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], 't-k2-intet-nyt', NULL, 'gods', NULL)$q$, v_est),
    '55000', 'KORT_SPOR2_INTET_SAET');
  IF (SELECT lat FROM public.place WHERE id = v_pl) IS NOT NULL
     OR (SELECT godssted_id FROM public.estate WHERE id = v_est) IS NOT NULL
     OR EXISTS (SELECT 1 FROM public.place WHERE navn = 't-k2-intet-nyt')
     OR (SELECT count(*) FROM public.change_set) <> v_cs_foer
     OR (SELECT count(*) FROM public.change_event) <> v_ev_foer THEN
    RAISE EXCEPTION 'FEJL: kald uden sæt skrev noget';
  END IF;
  -- Ingen fortryd/slet-lås før første gennemførte kald (afsnit 2 tjekker, at den så holdes delt).
  IF EXISTS (SELECT 1 FROM pg_locks l WHERE l.locktype = 'advisory' AND l.pid = pg_backend_pid() AND l.objsubid = 1
                AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-fortryd-slet',0)) THEN
    RAISE EXCEPTION 'FEJL: fortryd/slet-låsen holdes allerede før afsnit 2';
  END IF;
END
$t1$;

-- ---------- 2. saet_stedkoordinat i et sæt: én place-UPDATE med alle fem felter ----------
DO $t2$
DECLARE v_pl bigint; v_cs bigint; v_cs2 bigint; v_ev public.change_event; v_n int;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('t-k2-by','by') RETURNING id INTO v_pl;
  v_cs := pg_temp.k2_saet();
  PERFORM private.saet_stedkoordinat(v_pl, 55.1, 12.1, 'wikidata', 'Q42', 'omtrentlig', NULL);
  -- Fortryd/slet-låsen (taget af k2_saet som en indgang) holdes delt resten af transaktionen.
  IF NOT EXISTS (SELECT 1 FROM pg_locks l WHERE l.locktype = 'advisory' AND l.pid = pg_backend_pid() AND l.objsubid = 1
                    AND l.mode = 'ShareLock' AND l.granted
                    AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-fortryd-slet',0)) THEN
    RAISE EXCEPTION 'FEJL: saet_stedkoordinat holder ikke fortryd/slet-låsen delt';
  END IF;
  PERFORM pg_temp.k2_slut();
  SELECT count(*) INTO v_n FROM public.change_event WHERE change_set_id = v_cs;
  IF v_n <> 1 THEN RAISE EXCEPTION 'FEJL: saet_stedkoordinat gav % events, ventede 1', v_n; END IF;
  SELECT * INTO v_ev FROM public.change_event WHERE change_set_id = v_cs;
  IF v_ev.tabel <> 'place' OR v_ev.op <> 'UPDATE' OR (v_ev.row_pk->>'id')::bigint <> v_pl
     OR (v_ev.efter->>'lat')::float8 <> 55.1 OR (v_ev.efter->>'lon')::float8 <> 12.1
     OR v_ev.efter->>'koord_kilde' IS DISTINCT FROM 'wikidata' OR v_ev.efter->>'wikidata_qid' IS DISTINCT FROM 'Q42'
     OR v_ev.efter->>'koord_sikkerhed' IS DISTINCT FROM 'omtrentlig' OR v_ev.efter->>'type' IS DISTINCT FROM 'by'
     OR v_ev.foer->>'lat' IS NOT NULL OR v_ev.foer->>'koord_kilde' IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: place-eventet er forkert: % / % → %', v_ev.op, v_ev.foer, v_ev.efter;
  END IF;

  -- Med p_type sættes typen i samme UPDATE (stadig ét event).
  v_cs2 := pg_temp.k2_saet();
  PERFORM private.saet_stedkoordinat(v_pl, 55.2, 12.2, 'redaktoer', NULL, 'sikker', 'kirke');
  PERFORM pg_temp.k2_slut();
  SELECT count(*) INTO v_n FROM public.change_event WHERE change_set_id = v_cs2;
  IF v_n <> 1 THEN RAISE EXCEPTION 'FEJL: saet_stedkoordinat med type gav % events, ventede 1', v_n; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_pl AND type = 'kirke' AND lat = 55.2 AND lon = 12.2
                    AND koord_kilde = 'redaktoer' AND wikidata_qid IS NULL AND koord_sikkerhed = 'sikker') THEN
    RAISE EXCEPTION 'FEJL: saet_stedkoordinat med type gemte ikke rækken';
  END IF;

  -- Fejl i et aktivt sæt: ukendt sted, og tabellens domæner gælder også kernen.
  PERFORM pg_temp.k2_saet();
  PERFORM pg_temp.k2_afvist('ukendt sted',
    $q$SELECT private.saet_stedkoordinat(-1, 55.1, 12.1, 'wikidata', 'Q42', 'sikker', NULL)$q$, 'P0002', 'KORT_SPOR2_STED_UKENDT');
  PERFORM pg_temp.k2_afvist('koordinat uden kilde',
    format($q$SELECT private.saet_stedkoordinat(%s, 55.1, 12.1, NULL, NULL, 'sikker', NULL)$q$, v_pl), '23514', NULL);
  PERFORM pg_temp.k2_afvist('ukendt kilde',
    format($q$SELECT private.saet_stedkoordinat(%s, 55.1, 12.1, 'osm', NULL, 'sikker', NULL)$q$, v_pl), '23514', 'KOORD_KILDE_UKENDT');
  PERFORM pg_temp.k2_slut();

  -- Fortryd i omvendt orden uden force: koordinat og proveniens ryger tilbage sammen.
  PERFORM pg_temp.k2_fortryd(v_cs2, false);
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_pl AND type = 'by' AND lat = 55.1 AND koord_kilde = 'wikidata'
                    AND wikidata_qid = 'Q42' AND koord_sikkerhed = 'omtrentlig') THEN
    RAISE EXCEPTION 'FEJL: fortryd af andet koordinatsæt genskabte ikke første';
  END IF;
  PERFORM pg_temp.k2_fortryd(v_cs, false);
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_pl AND type = 'by' AND lat IS NULL AND lon IS NULL
                    AND koord_kilde IS NULL AND wikidata_qid IS NULL AND koord_sikkerhed IS NULL) THEN
    RAISE EXCEPTION 'FEJL: fortryd af første koordinatsæt efterlod koordinat eller proveniens';
  END IF;
END
$t2$;

-- ---------- 3. opret_godssted med nyt sted og to godser; fortryd uden force ----------
DO $t3$
DECLARE v_sogn bigint; v_e1 bigint; v_e2 bigint; v_e3 bigint; v_cs bigint; v_pl bigint; v_n int; v_res jsonb;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('t-k2-sogn','sogn') RETURNING id INTO v_sogn;
  INSERT INTO public.estate(navn) VALUES ('t-k2-gods-a') RETURNING id INTO v_e1;
  INSERT INTO public.estate(navn) VALUES ('t-k2-gods-b') RETURNING id INTO v_e2;
  INSERT INTO public.estate(navn) VALUES ('t-k2-gods-c') RETURNING id INTO v_e3;

  v_cs := pg_temp.k2_saet();
  v_pl := private.opret_godssted(ARRAY[v_e1, v_e2], 't-k2-godssted', NULL, 'gods', v_sogn);
  PERFORM pg_temp.k2_slut();
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_pl AND navn = 't-k2-godssted' AND type = 'gods' AND parent_id = v_sogn) THEN
    RAISE EXCEPTION 'FEJL: opret_godssted oprettede ikke stedet';
  END IF;
  IF (SELECT count(*) FROM public.estate WHERE id IN (v_e1, v_e2) AND godssted_id = v_pl) <> 2
     OR (SELECT godssted_id FROM public.estate WHERE id = v_e3) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: opret_godssted satte ikke godssted_id på præcis de to godser';
  END IF;
  SELECT count(*) INTO v_n FROM public.change_event WHERE change_set_id = v_cs;
  IF v_n <> 3
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND seq = 1 AND tabel = 'place'
                       AND op = 'INSERT' AND (row_pk->>'id')::bigint = v_pl)
     OR (SELECT count(*) FROM public.change_event WHERE change_set_id = v_cs AND seq > 1 AND tabel = 'estate' AND op = 'UPDATE'
            AND (row_pk->>'id')::bigint IN (v_e1, v_e2) AND (efter->>'godssted_id')::bigint = v_pl
            AND foer ? 'godssted_id' AND foer->>'godssted_id' IS NULL) <> 2 THEN
    RAISE EXCEPTION 'FEJL: opret_godssted skulle give én place-INSERT og to estate-UPDATE (fik % events)', v_n;
  END IF;

  -- Fejl i et aktivt sæt.
  PERFORM pg_temp.k2_saet();
  PERFORM pg_temp.k2_afvist('type by',
    format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], 't-k2-x', NULL, 'by', NULL)$q$, v_e3), '22023', 'KORT_SPOR2_GODSSTED_TYPE');
  PERFORM pg_temp.k2_afvist('type NULL',
    format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], 't-k2-x', NULL, NULL, NULL)$q$, v_e3), '22023', 'KORT_SPOR2_GODSSTED_TYPE');
  PERFORM pg_temp.k2_afvist('tomt array',
    $q$SELECT private.opret_godssted(ARRAY[]::bigint[], 't-k2-x', NULL, 'gods', NULL)$q$, '22023', 'KORT_SPOR2_INGEN_GODSER');
  PERFORM pg_temp.k2_afvist('NULL-array',
    $q$SELECT private.opret_godssted(NULL::bigint[], 't-k2-x', NULL, 'gods', NULL)$q$, '22023', 'KORT_SPOR2_INGEN_GODSER');
  PERFORM pg_temp.k2_afvist('ukendt gods',
    format($q$SELECT private.opret_godssted(ARRAY[%s,-1]::bigint[], 't-k2-x', NULL, 'gods', NULL)$q$, v_e3), 'P0002', 'KORT_SPOR2_GODS_UKENDT');
  PERFORM pg_temp.k2_afvist('NULL-gods',
    format($q$SELECT private.opret_godssted(ARRAY[%s,NULL]::bigint[], 't-k2-x', NULL, 'gods', NULL)$q$, v_e3), 'P0002', 'KORT_SPOR2_GODS_UKENDT');
  PERFORM pg_temp.k2_afvist('ukendt sted',
    format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], 't-k2-x', -1, 'gods', NULL)$q$, v_e3), 'P0002', 'KORT_SPOR2_STED_UKENDT');
  PERFORM pg_temp.k2_afvist('nyt sted uden navn',
    format($q$SELECT private.opret_godssted(ARRAY[%s]::bigint[], '  ', NULL, 'gods', NULL)$q$, v_e3), '22023', 'KORT_SPOR2_NAVN_TOMT');
  PERFORM pg_temp.k2_slut();
  IF EXISTS (SELECT 1 FROM public.place WHERE navn = 't-k2-x') OR (SELECT godssted_id FROM public.estate WHERE id = v_e3) IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: et afvist opret_godssted skrev noget';
  END IF;

  -- Fortryd af kernens sæt uden force: godserne slippes først (seq DESC), derefter slettes stedet.
  v_res := pg_temp.k2_fortryd(v_cs, false);
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: fortryd af kernesættet gav divergenser: %', v_res; END IF;
  IF EXISTS (SELECT 1 FROM public.place WHERE id = v_pl)
     OR EXISTS (SELECT 1 FROM public.estate WHERE id IN (v_e1, v_e2) AND godssted_id IS NOT NULL) THEN
    RAISE EXCEPTION 'FEJL: fortryd af kernesættet efterlod stedet eller godssted_id';
  END IF;
END
$t3$;

-- ---------- 4. Genbrug af et eksisterende sted ----------
DO $t4$
DECLARE v_a bigint; v_s bigint; v_p bigint; v_q bigint; v_r bigint; v_e bigint; v_cs bigint; v_ud bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('t-k2-forael','sogn') RETURNING id INTO v_a;
  INSERT INTO public.place(navn,type) VALUES ('t-k2-sogn2','sogn') RETURNING id INTO v_s;
  INSERT INTO public.place(navn,type,parent_id) VALUES ('t-k2-med-foraelder','by',v_a) RETURNING id INTO v_p;
  INSERT INTO public.place(navn,type) VALUES ('t-k2-uden-foraelder','by') RETURNING id INTO v_q;
  INSERT INTO public.place(navn,type) VALUES ('t-k2-tom-foraelder','andet') RETURNING id INTO v_r;
  INSERT INTO public.estate(navn) VALUES ('t-k2-gods-d') RETURNING id INTO v_e;

  -- Eksisterende forælder røres ikke; typen bliver gods; navnet røres ikke.
  v_cs := pg_temp.k2_saet();
  v_ud := private.opret_godssted(ARRAY[v_e], 'ignoreret navn', v_p, 'gods', v_s);
  PERFORM pg_temp.k2_slut();
  IF v_ud <> v_p
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_p AND parent_id = v_a AND type = 'gods' AND navn = 't-k2-med-foraelder')
     OR (SELECT godssted_id FROM public.estate WHERE id = v_e) <> v_p THEN
    RAISE EXCEPTION 'FEJL: genbrug med eksisterende forælder';
  END IF;
  IF EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'place' AND op <> 'UPDATE') THEN
    RAISE EXCEPTION 'FEJL: genbrug skulle kun opdatere stedet';
  END IF;

  -- p_parent_id = p_place_id: forælderen forbliver NULL.
  PERFORM pg_temp.k2_saet();
  PERFORM private.opret_godssted(ARRAY[v_e], NULL, v_q, 'gods', v_q);
  PERFORM pg_temp.k2_slut();
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_q AND parent_id IS NULL AND type = 'gods')
     OR (SELECT godssted_id FROM public.estate WHERE id = v_e) <> v_q THEN
    RAISE EXCEPTION 'FEJL: genbrug med p_parent_id = p_place_id';
  END IF;

  -- NULL-forælder udfyldes; region er tilladt som godsstedstype.
  PERFORM pg_temp.k2_saet();
  PERFORM private.opret_godssted(ARRAY[v_e], NULL, v_r, 'region', v_s);
  PERFORM pg_temp.k2_slut();
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_r AND parent_id = v_s AND type = 'region') THEN
    RAISE EXCEPTION 'FEJL: genbrug med NULL-forælder og region';
  END IF;
END
$t4$;

-- ---------- 5. H2-regression: et ældre estate-sæt fortrydes og lader godssted_id stå (uden og med force) ----------
-- Prods ældre estate-sæt (fx #471's omdøbninger) er logget før kort-spor2-DDL'en: deres snapshots har ingen
-- godssted_id-nøgle. Fortrydelsen sammenligner og skriver kun nøgler, der står på begge sider (review 37 D2). På en frisk
-- base har kolonnen altid eksisteret, så det ægte red_saet_estate-sæt herunder får nøglen fjernet fra foer/efter for at
-- stå for et sæt fra før DDL'en. (Et estate-sæt logget EFTER DDL'en, men før godsstedet sættes, bærer
-- godssted_id: null og divergerer bagefter: kræver force. Kendt; rapporteret i task 2.)
-- Opsætning: gods p_navn omdøbes af redaktøren (ældre sæt, nøglen fjernet), derefter sætter kernen godsstedet i sit eget
-- sæt. Returnerer {gods, ældre sæt, sted}.
CREATE FUNCTION pg_temp.k2_h2_opsaet(p_navn text) RETURNS bigint[] LANGUAGE plpgsql AS $f$
DECLARE v_e bigint; v_cs_gl bigint; v_pl bigint;
BEGIN
  INSERT INTO public.estate(navn) VALUES (p_navn) RETURNING id INTO v_e;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_saet_estate(v_e, p_navn || '-ny', NULL);
  RESET ROLE;
  v_cs_gl := nullif(current_setting('app.change_set_id', true), '')::bigint;
  PERFORM pg_temp.k2_slut();
  IF v_cs_gl IS NULL OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs_gl AND tabel = 'estate') THEN
    RAISE EXCEPTION 'FEJL: red_saet_estate gav intet estate-event';
  END IF;
  UPDATE public.change_event SET foer = foer - 'godssted_id', efter = efter - 'godssted_id'
   WHERE change_set_id = v_cs_gl AND tabel = 'estate';
  IF EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs_gl AND (foer ? 'godssted_id' OR efter ? 'godssted_id')) THEN
    RAISE EXCEPTION 'FEJL: det ældre sæts snapshot har stadig godssted_id';
  END IF;
  PERFORM pg_temp.k2_saet();
  v_pl := private.opret_godssted(ARRAY[v_e], p_navn || '-sted', NULL, 'gods', NULL);
  PERFORM pg_temp.k2_slut();
  RETURN ARRAY[v_e, v_cs_gl, v_pl];
END
$f$;

-- 5a. Uden force.
DO $t5$
DECLARE v bigint[]; v_res jsonb;
BEGIN
  v := pg_temp.k2_h2_opsaet('t-k2-h2-a');
  v_res := pg_temp.k2_fortryd(v[2], false);
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: H2-fortryd gav divergenser: %', v_res; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.estate WHERE id = v[1] AND navn = 't-k2-h2-a' AND godssted_id = v[3]) THEN
    RAISE EXCEPTION 'FEJL: H2-fortryd genskabte ikke navnet eller rørte godssted_id';
  END IF;
END
$t5$;

-- 5b. Med force (eget gods og eget sæt): force skriver kun snapshottets nøgler, så godssted_id står stadig.
DO $t5b$
DECLARE v bigint[]; v_res jsonb;
BEGIN
  v := pg_temp.k2_h2_opsaet('t-k2-h2-b');
  v_res := pg_temp.k2_fortryd(v[2], true);
  IF (v_res->>'divergenser')::int <> 0 THEN RAISE EXCEPTION 'FEJL: H2-fortryd med force gav divergenser: %', v_res; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.estate WHERE id = v[1] AND navn = 't-k2-h2-b' AND godssted_id = v[3]) THEN
    RAISE EXCEPTION 'FEJL: H2-fortryd med force genskabte ikke navnet eller rørte godssted_id';
  END IF;
END
$t5b$;

-- ---------- 6. FK: fortryd, der vil slette et sted i brug som godssted, afvises (23503), også med force ----------
-- Ruling 2: ingen writer indsætter steder, så sættet bygges syntetisk (begin_change_set + rå INSERT som redaktør).
-- Fejlen skal være netop FK'en estate.godssted_id → place (ikke en vilkårlig 23503).
CREATE FUNCTION pg_temp.k2_fk_afvist(p_navn text, p_sql text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_con text; v_tab text;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT, v_con = CONSTRAINT_NAME, v_tab = TABLE_NAME;
  END;
  IF v_state IS NULL THEN
    RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
  END IF;
  IF v_state <> '23503' OR v_con IS DISTINCT FROM 'estate_godssted_id_fkey' OR strpos(v_msg, 'estate_godssted_id_fkey') = 0 THEN
    RAISE EXCEPTION 'FEJL: % gav % / % (constraint %, tabel %), ventede 23503 på estate_godssted_id_fkey',
      p_navn, v_state, v_msg, v_con, v_tab;
  END IF;
END
$f$;
DO $t6$
DECLARE v_e bigint; v_cs bigint; v_pl bigint;
BEGIN
  INSERT INTO public.estate(navn) VALUES ('t-k2-fk-gods') RETURNING id INTO v_e;
  v_cs := pg_temp.k2_saet();
  INSERT INTO public.place(navn,type) VALUES ('t-k2-fk-sted','gods') RETURNING id INTO v_pl;
  PERFORM pg_temp.k2_slut();
  IF NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'place' AND op = 'INSERT'
                    AND (row_pk->>'id')::bigint = v_pl) THEN
    RAISE EXCEPTION 'FEJL: det syntetiske sæt loggede ikke stedets INSERT';
  END IF;
  -- Uden for sættet: godset får stedet som godssted.
  UPDATE public.estate SET godssted_id = v_pl WHERE id = v_e;

  PERFORM pg_temp.k2_fk_afvist('fortryd uden force', format('SELECT pg_temp.k2_fortryd(%s, false)', v_cs));
  PERFORM pg_temp.k2_fk_afvist('fortryd med force', format('SELECT pg_temp.k2_fortryd(%s, true)', v_cs));
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_pl)
     OR (SELECT godssted_id FROM public.estate WHERE id = v_e) <> v_pl
     OR EXISTS (SELECT 1 FROM public.change_set WHERE reverterer_id = v_cs) THEN
    RAISE EXCEPTION 'FEJL: en afvist fortrydelse efterlod spor';
  END IF;
END
$t6$;

ROLLBACK;
\echo 'OK test-kort-spor2-kerne'
