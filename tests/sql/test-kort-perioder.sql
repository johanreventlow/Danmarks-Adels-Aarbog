\set ON_ERROR_STOP on

-- Kortets ejerperioder, spor 3: triggeren trg_relation_periode, skip_cols for relation, red_ret_ejerforhold's validering
-- og CHECK'erne relation_period_type_chk, relation_ejerperiode_type_chk og relation_ejerperiode_orden (spec
-- docs/superpowers/specs/2026-12-02-kort-spor3-perioder-design.md, afsnit B-C og F). På et ejerforhold (objekt_type
-- 'estate', rolle ejer/medejer/panthaver/forpagter/lejer) er de fem relation.ejerperiode_* altid læsningen af periode_raw;
-- på alle andre relationer er de NULL. start_*/end_*/period_type er redaktionelle felter (#530): triggeren rører dem
-- aldrig, og de versioneres. Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter
-- db-migrations.sql). Alt rulles tilbage. Eksempeldata er opdigtede (generiske navne og årstal).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som redaktion (rolle OG uid, som kalder-matrix) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.kp_som(p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs text;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs::bigint;
END
$f$;

-- Kald p_expr (et udtryk, der giver et bigint) som redaktion; returnér værdien og ændringssættets id.
CREATE FUNCTION pg_temp.kp_kald(p_expr text, OUT id bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  cs := pg_temp.kp_som(format('SELECT set_config(%L, (%s)::text, true)', 'kp.id', p_expr));
  id := nullif(current_setting('kp.id'), '')::bigint;
END
$f$;

-- Kræv SQLSTATE p_state, koden p_kode forrest i fejlen og p_tekst et sted i den, når p_sql køres som redaktion.
CREATE FUNCTION pg_temp.kp_afvist(p_sql text, p_state text, p_kode text, p_tekst text, p_hvad text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM pg_temp.kp_som(p_sql);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR strpos(v_msg, p_kode) <> 1 OR strpos(v_msg, p_tekst) = 0 THEN
    RAISE EXCEPTION 'KORT_PERIODER: % blev ikke afvist med % % »%« (fik %, %)', p_hvad, p_state, p_kode, p_tekst, v_state, v_msg;
  END IF;
  IF current_user <> session_user THEN
    RAISE EXCEPTION 'KORT_PERIODER: rollen blev ikke nulstillet efter %', p_hvad;
  END IF;
END
$f$;

-- Relationens fem ejerperiode_* som jsonb (nøglerne er læserens: start_min … period_type), og som forventning.
CREATE FUNCTION pg_temp.kp_felter(p_rel bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('start_min', r.ejerperiode_start_min, 'start_max', r.ejerperiode_start_max,
                            'end_min', r.ejerperiode_end_min, 'end_max', r.ejerperiode_end_max,
                            'period_type', r.ejerperiode_type)
    FROM public.relation r WHERE r.id = p_rel;
$f$;
-- Relationens fem redaktionelle felter (start_min/start_max/end_min/end_max/period_type) som jsonb.
CREATE FUNCTION pg_temp.kp_red(p_rel bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('start_min', r.start_min, 'start_max', r.start_max, 'end_min', r.end_min,
                            'end_max', r.end_max, 'period_type', r.period_type)
    FROM public.relation r WHERE r.id = p_rel;
$f$;
CREATE FUNCTION pg_temp.kp_fem(p_smin text, p_smax text, p_emin text, p_emax text, p_type text) RETURNS jsonb
LANGUAGE sql AS $f$
  SELECT jsonb_build_object('start_min', p_smin::date, 'start_max', p_smax::date, 'end_min', p_emin::date,
                            'end_max', p_emax::date, 'period_type', p_type);
$f$;
CREATE FUNCTION pg_temp.kp_tom() RETURNS jsonb LANGUAGE sql AS $f$
  SELECT pg_temp.kp_fem(NULL, NULL, NULL, NULL, NULL);
$f$;
-- Læserens fem felter for en tekst.
CREATE FUNCTION pg_temp.kp_laest(p_tekst text) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('start_min', l.start_min, 'start_max', l.start_max, 'end_min', l.end_min,
                            'end_max', l.end_max, 'period_type', l.period_type)
    FROM private.laes_periode(p_tekst) l;
$f$;
CREATE FUNCTION pg_temp.kp_forvent(p_rel bigint, p_forventet jsonb, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF pg_temp.kp_felter(p_rel) IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'KORT_PERIODER: % — relation % har ejerperiode_* %, forventede %', p_hvad, p_rel, pg_temp.kp_felter(p_rel), p_forventet;
  END IF;
END
$f$;
CREATE FUNCTION pg_temp.kp_forvent_red(p_rel bigint, p_forventet jsonb, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF pg_temp.kp_red(p_rel) IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'KORT_PERIODER: % — relation % har de redaktionelle felter %, forventede %', p_hvad, p_rel, pg_temp.kp_red(p_rel), p_forventet;
  END IF;
END
$f$;

-- Et importeret ejerforhold person → gods: relation, én uforanderlig påstand, én citation og én afklaret konklusion.
CREATE FUNCTION pg_temp.kp_ejerforhold(p_person bigint, p_estate bigint, p_rolle text, p_periode text, p_source bigint)
RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_rel bigint; v_ass bigint;
BEGIN
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('person',p_person,'estate',p_estate,p_rolle,p_periode) RETURNING id INTO v_rel;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,uforanderlig)
    VALUES ('relation',v_rel,p_rolle,p_periode,true) RETURNING id INTO v_ass;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,kvalitet)
    VALUES (v_ass,p_source,'7','__kp_citat__','primær');
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
    VALUES ('relation',v_rel,v_ass,'afklaret','Import',current_date);
  RETURN v_rel;
END
$f$;

-- Sæt ejerperiode_* uden om triggeren (kun som ejer; til at fremstille rækker med forkerte eller manglende felter).
CREATE FUNCTION pg_temp.kp_skriv_uden_trigger(p_rel bigint, p_felter jsonb) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode;
  UPDATE public.relation SET ejerperiode_start_min = (p_felter->>'start_min')::date,
         ejerperiode_start_max = (p_felter->>'start_max')::date,
         ejerperiode_end_min = (p_felter->>'end_min')::date, ejerperiode_end_max = (p_felter->>'end_max')::date,
         ejerperiode_type = p_felter->>'period_type'
   WHERE id = p_rel;
  ALTER TABLE public.relation ENABLE TRIGGER trg_relation_periode;
  IF pg_temp.kp_felter(p_rel) IS DISTINCT FROM p_felter THEN
    RAISE EXCEPTION 'KORT_PERIODER: forudsætning — ejerperiode_* på relation % blev ikke skrevet uden om triggeren', p_rel;
  END IF;
END
$f$;

-- Verify-enheden kort-spor3-perioder, læst ordret fra db-verify.sql (kør fra repo-roden). kp_enhed() kører den og giver
-- fejlteksten tilbage (NULL = grøn).
\set enhed `sed -n '/^-- BEGIN-VERIFY kort-spor3-perioder$/,/^-- END-VERIFY kort-spor3-perioder$/p' db-verify.sql`
CREATE TEMP TABLE kp_enhed AS SELECT :'enhed'::text AS sql_tekst;
CREATE FUNCTION pg_temp.kp_enhed() RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_sql text := (SELECT regexp_replace(sql_tekst, ';\s*-- END-VERIFY kort-spor3-perioder\s*$', '') FROM kp_enhed);
        v_msg text;
BEGIN
  IF position('DO $verify_kort_spor3_perioder$' IN coalesce(v_sql, '')) = 0 THEN
    RAISE EXCEPTION 'KORT_PERIODER: verify-enheden kort-spor3-perioder blev ikke fundet i db-verify.sql';
  END IF;
  BEGIN
    EXECUTE v_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    RETURN v_msg;
  END;
  RETURN NULL;
END
$f$;

-- ---------- 0. Verify-enheden er grøn på basen, før testen skriver ----------
DO $t0$
BEGIN
  IF pg_temp.kp_enhed() IS NOT NULL THEN
    RAISE EXCEPTION 'KORT_PERIODER: (0) verify-enheden er rød før testen: %', pg_temp.kp_enhed();
  END IF;
END
$t0$;

-- ---------- 1. Direkte skrivning (som ejer); rolle ud af de fem; de redaktionelle felter røres aldrig ----------
DO $t1$
DECLARE p bigint; ea bigint; eb bigint; o bigint; r bigint; r_est bigint; r_beboer bigint; r_org bigint;
  v_red jsonb := pg_temp.kp_fem('1500-01-01','1500-12-31','1600-01-01','1600-12-31','closed');
BEGIN
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_a__', 'gård') RETURNING id INTO ea;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_b__', 'gård') RETURNING id INTO eb;
  INSERT INTO public.organisation(navn) VALUES ('__kp_org__') RETURNING id INTO o;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;

  -- INSERT med forkerte eksplicitte ejerperiode_* og eksplicitte redaktionelle felter: ejerperiode_* bliver læsningen,
  -- de redaktionelle står, som de blev skrevet.
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,
                              start_min,start_max,end_min,end_max,period_type,
                              ejerperiode_start_min,ejerperiode_start_max,ejerperiode_end_min,ejerperiode_end_max,ejerperiode_type)
    VALUES ('person',p,'estate',ea,'ejer','1700-†','1500-01-01','1500-12-31','1600-01-01','1600-12-31','closed',
            '1400-01-01','1400-12-31','1450-01-01','1450-12-31','closed')
    RETURNING id INTO r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1700-01-01','1700-12-31',NULL,NULL,'until_event'), '(1) INSERT med forkerte felter');
  PERFORM pg_temp.kp_forvent_red(r, v_red, '(1) INSERT: de redaktionelle felter');
  -- UPDATE af kun ejerperiode_*: overskrives igen.
  UPDATE public.relation SET ejerperiode_start_min = '1650-01-01', ejerperiode_type = 'floruit' WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1700-01-01','1700-12-31',NULL,NULL,'until_event'), '(1) UPDATE af ejerperiode_*');
  -- UPDATE af de redaktionelle felter på et ejerforhold: de står; ejerperiode_* uændret.
  UPDATE public.relation SET start_min = '1450-01-01', period_type = 'floruit' WHERE id = r;
  v_red := pg_temp.kp_fem('1450-01-01','1500-12-31','1600-01-01','1600-12-31','floruit');
  PERFORM pg_temp.kp_forvent_red(r, v_red, '(1) UPDATE af de redaktionelle felter');
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1700-01-01','1700-12-31',NULL,NULL,'until_event'), '(1) UPDATE af de redaktionelle felter, ejerperiode_*');
  -- UPDATE af teksten: læses igen (2-cifret slutår får startens århundrede; U+2013).
  UPDATE public.relation SET periode_raw = '1712–38' WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1712-01-01','1712-12-31','1738-01-01','1738-12-31','closed'), '(1) UPDATE af teksten');
  UPDATE public.relation SET periode_raw = 'ca. 1700' WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_tom(), '(1) ulæst tekst');
  UPDATE public.relation SET periode_raw = NULL WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_tom(), '(1) ingen tekst');
  UPDATE public.relation SET periode_raw = '1690-1712' WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_laest('1690-1712'), '(1) tilbage til læst tekst');
  PERFORM pg_temp.kp_forvent_red(r, v_red, '(1) teksten skiftede: de redaktionelle felter');

  -- Rolle ud af de fem (en rolle, relationens vagter tillader på person → gods): fem NULL. Tilbage: læsningen igen.
  UPDATE public.relation SET rolle = 'beboer' WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_tom(), '(1) rolle ejer → beboer');
  PERFORM pg_temp.kp_forvent_red(r, v_red, '(1) rolle ejer → beboer: de redaktionelle felter');
  UPDATE public.relation SET rolle = 'lejer' WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_laest('1690-1712'), '(1) rolle beboer → lejer');
  -- Objektet skifter fra gods til organisation: fem NULL.
  UPDATE public.relation SET objekt_type = 'organisation', objekt_id = o WHERE id = r;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_tom(), '(1) gods → organisation');
  PERFORM pg_temp.kp_forvent_red(r, v_red, '(1) gods → organisation: de redaktionelle felter');

  -- Uanset subjekt: et gods som ejer er også et ejerforhold.
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('estate',eb,'estate',ea,'panthaver','1700') RETURNING id INTO r_est;
  PERFORM pg_temp.kp_forvent(r_est, pg_temp.kp_fem('1700-01-01','1700-12-31','1700-01-01','1700-12-31','floruit'), '(1) gods → gods');

  -- Andre relationer: eksplicitte ejerperiode_* bliver NULL (INSERT og UPDATE); de redaktionelle felter står.
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,
                              start_min,start_max,end_min,end_max,period_type,ejerperiode_start_min,ejerperiode_type)
    VALUES ('person',p,'estate',ea,'beboer','1700-1710','1690-01-01','1690-12-31','1720-01-01','1720-12-31','floruit',
            '1690-01-01','floruit')
    RETURNING id INTO r_beboer;
  PERFORM pg_temp.kp_forvent(r_beboer, pg_temp.kp_tom(), '(1) beboer: ejerperiode_* NULL');
  PERFORM pg_temp.kp_forvent_red(r_beboer, pg_temp.kp_fem('1690-01-01','1690-12-31','1720-01-01','1720-12-31','floruit'), '(1) beboer: de redaktionelle felter');
  UPDATE public.relation SET periode_raw = '1701', ejerperiode_end_max = '1701-12-31' WHERE id = r_beboer;
  PERFORM pg_temp.kp_forvent(r_beboer, pg_temp.kp_tom(), '(1) beboer efter UPDATE: ejerperiode_* NULL');
  PERFORM pg_temp.kp_forvent_red(r_beboer, pg_temp.kp_fem('1690-01-01','1690-12-31','1720-01-01','1720-12-31','floruit'), '(1) beboer efter UPDATE: de redaktionelle felter');
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,start_min,period_type,
                              ejerperiode_start_min,ejerperiode_type)
    VALUES ('person',p,'organisation',o,'ejer','1700-1710','1690-01-01','open_end','1690-01-01','open_end') RETURNING id INTO r_org;
  PERFORM pg_temp.kp_forvent(r_org, pg_temp.kp_tom(), '(1) organisation: ejerperiode_* NULL');
  PERFORM pg_temp.kp_forvent_red(r_org, pg_temp.kp_fem('1690-01-01',NULL,NULL,NULL,'open_end'), '(1) organisation: de redaktionelle felter');
END
$t1$;

-- ---------- 1b. Verify-enheden: grøn med redaktionelle felter overalt; rød for ejerperiode_* uden for ejerforhold ----------
-- Afsnit 1 skrev redaktionelle felter på relationer i og uden for ejerforhold: enheden er grøn (start_*/end_*/period_type
-- er igen redaktionelle). ejerperiode_* på en relation uden for ejerforhold (kun mulig uden om triggeren) gør den rød.
DO $t1b$
DECLARE v_msg text; v_id bigint;
BEGIN
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS NOT NULL THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1b) verify-enheden er rød med redaktionelle felter sat: %', v_msg;
  END IF;
  SELECT min(id) INTO v_id FROM public.relation WHERE rolle = 'beboer';
  ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode;
  UPDATE public.relation SET ejerperiode_start_min = '1700-01-01' WHERE id = v_id;
  ALTER TABLE public.relation ENABLE TRIGGER trg_relation_periode;
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS DISTINCT FROM format('FEJL: kort-spor3-perioder — 1 relationer uden for ejerforhold har ejerperiode_* sat (fx relation %s)', v_id) THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1b) ejerperiode_start_min på relation % uden for ejerforhold gav ikke enhedens fejl (fik %)', v_id, v_msg;
  END IF;
  -- En almindelig skrivning (med triggeren) rydder feltet igen.
  UPDATE public.relation SET periode_raw = periode_raw WHERE id = v_id;
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS NOT NULL THEN RAISE EXCEPTION 'KORT_PERIODER: (1b) verify-enheden er rød efter oprydning: %', v_msg; END IF;
END
$t1b$;

-- ---------- 1c. skip_cols-vagten (mutationer, rulles tilbage i afsnittet) ----------
-- Står period_type (eller et andet redaktionelt felt) i skip_cols for relation, ville #530's markering ikke blive
-- versioneret: enheden skal være rød. Mangler en ejerperiode_*-kolonne, er den også rød.
DO $t1c$
DECLARE v_msg text; v_gl text[];
BEGIN
  SELECT skip_cols INTO v_gl FROM public.version_pk_registry WHERE tabel = 'relation';
  UPDATE public.version_pk_registry SET skip_cols = skip_cols || ARRAY['period_type'] WHERE tabel = 'relation';
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS NULL OR v_msg NOT LIKE 'FEJL: kort-spor3-perioder — skip\_cols for relation (%) nævner de redaktionelle felter start\_*/end\_*/period\_type; de skal versioneres (#530)' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1c) period_type i skip_cols gav ikke enhedens fejl (fik %)', v_msg;
  END IF;
  UPDATE public.version_pk_registry SET skip_cols = v_gl || ARRAY['start_min'] WHERE tabel = 'relation';
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS NULL OR v_msg NOT LIKE 'FEJL: kort-spor3-perioder — skip\_cols for relation (%) nævner de redaktionelle felter %' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1c) start_min i skip_cols gav ikke enhedens fejl (fik %)', v_msg;
  END IF;
  UPDATE public.version_pk_registry SET skip_cols = v_gl[1:4] WHERE tabel = 'relation';
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS NULL OR v_msg NOT LIKE 'FEJL: kort-spor3-perioder — version\_pk\_registry for relation har skip\_cols % (forventet præcis de fem ejerperiode\_*-kolonner)' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1c) fire af de fem i skip_cols gav ikke enhedens fejl (fik %)', v_msg;
  END IF;
  UPDATE public.version_pk_registry SET skip_cols = v_gl WHERE tabel = 'relation';
  v_msg := pg_temp.kp_enhed();
  IF v_msg IS NOT NULL THEN RAISE EXCEPTION 'KORT_PERIODER: (1c) verify-enheden er rød efter tilbagerulning: %', v_msg; END IF;
END
$t1c$;

-- ---------- 1d. Et #530-formet embede: period_type 'floruit' på en organisation-relation står og versioneres ----------
-- (a) triggeren lader period_type stå og sætter ejerperiode_* NULL; (b) en UPDATE af period_type under et ændringssæt
-- står i change_event med nøglen period_type i efter-snapshottet (og uden ejerperiode_*).
DO $t1d$
DECLARE p bigint; o bigint; r bigint; v_cs bigint; v_n int;
BEGIN
  INSERT INTO public.organisation(navn) VALUES ('__kp_org_530__') RETURNING id INTO o;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,period_type,
                              ejerperiode_start_min,ejerperiode_type)
    VALUES ('person',p,'organisation',o,'kaptajn','1677 (11. febr.)','floruit','1677-01-01','floruit') RETURNING id INTO r;
  IF (SELECT period_type FROM public.relation WHERE id = r) IS DISTINCT FROM 'floruit' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1d) triggeren ændrede period_type på et embede';
  END IF;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_tom(), '(1d) embede: ejerperiode_* NULL');
  UPDATE public.relation SET periode_raw = '1677' WHERE id = r;
  IF (SELECT period_type FROM public.relation WHERE id = r) IS DISTINCT FROM 'floruit' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (1d) triggeren ændrede period_type på et embede ved en UPDATE af teksten';
  END IF;

  v_cs := public.begin_change_set('kp_test', 'kort spor 3: period_type versioneres', NULL, NULL);
  UPDATE public.relation SET period_type = NULL WHERE id = r;
  UPDATE public.relation SET period_type = 'floruit' WHERE id = r;
  PERFORM set_config('app.change_set_id', '', true);
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = v_cs AND ce.tabel = 'relation' AND ce.op = 'UPDATE'
     AND ce.efter ? 'period_type' AND ce.foer ? 'period_type'
     AND NOT (ce.efter ?| ARRAY['ejerperiode_start_min','ejerperiode_start_max','ejerperiode_end_min','ejerperiode_end_max','ejerperiode_type']);
  IF v_n <> 2 THEN RAISE EXCEPTION 'KORT_PERIODER: (1d) % UPDATE-events med period_type (uden ejerperiode_*), ventede 2', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = v_cs AND ce.foer->>'period_type' = 'floruit' AND ce.efter->'period_type' = 'null'::jsonb;
  IF v_n <> 1 THEN RAISE EXCEPTION 'KORT_PERIODER: (1d) UPDATE floruit → NULL står ikke i change_event (%)', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = v_cs AND ce.foer->'period_type' = 'null'::jsonb AND ce.efter->>'period_type' = 'floruit';
  IF v_n <> 1 THEN RAISE EXCEPTION 'KORT_PERIODER: (1d) UPDATE NULL → floruit står ikke i change_event (%)', v_n; END IF;
END
$t1d$;

-- ---------- 2. red_relation og red_tilfoej_relation ----------
DO $t2$
DECLARE p bigint; ea bigint; eb bigint; o bigint; v_id bigint; v_cs bigint; v_n int;
BEGIN
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_c__', 'gård') RETURNING id INTO ea;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_d__', NULL) RETURNING id INTO eb;
  INSERT INTO public.organisation(navn) VALUES ('__kp_org2__') RETURNING id INTO o;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;

  SELECT id, cs INTO v_id, v_cs FROM pg_temp.kp_kald(format('public.red_relation(%L,%s,%L,%s,%L,%L)', 'person', p, 'estate', ea, 'ejer', '1712-38'));
  PERFORM pg_temp.kp_forvent(v_id, pg_temp.kp_fem('1712-01-01','1712-12-31','1738-01-01','1738-12-31','closed'), '(2) red_relation ejer');
  -- Ændringssættet logger relationen uden ejerperiode_* (skip_cols), men med de redaktionelle felter.
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = v_cs AND ce.tabel = 'relation' AND ce.op = 'INSERT'
     AND ce.efter->>'periode_raw' = '1712-38'
     AND NOT (ce.efter ?| ARRAY['ejerperiode_start_min','ejerperiode_start_max','ejerperiode_end_min','ejerperiode_end_max','ejerperiode_type'])
     AND ce.efter ?& ARRAY['start_min','start_max','end_min','end_max','period_type'];
  IF v_n <> 1 THEN RAISE EXCEPTION 'KORT_PERIODER: (2) red_relation logger % INSERT uden ejerperiode_* og med de redaktionelle felter, ventede 1', v_n; END IF;

  SELECT id INTO v_id FROM pg_temp.kp_kald(format('public.red_tilfoej_relation(%s,%L,%s,%L,%L)', p, 'estate', eb, 'medejer', '1745-'));
  PERFORM pg_temp.kp_forvent(v_id, pg_temp.kp_fem('1745-01-01','1745-12-31',NULL,NULL,'open_end'), '(2) red_tilfoej_relation medejer');

  SELECT id INTO v_id FROM pg_temp.kp_kald(format('public.red_relation(%L,%s,%L,%s,%L,%L)', 'person', p, 'estate', ea, 'beboer', '1712-38'));
  PERFORM pg_temp.kp_forvent(v_id, pg_temp.kp_tom(), '(2) red_relation beboer');
  SELECT id INTO v_id FROM pg_temp.kp_kald(format('public.red_tilfoej_relation(%s,%L,%s,%L,%L)', p, 'estate', eb, 'beboer', '1745-'));
  PERFORM pg_temp.kp_forvent(v_id, pg_temp.kp_tom(), '(2) red_tilfoej_relation beboer');
  SELECT id INTO v_id FROM pg_temp.kp_kald(format('public.red_relation(%L,%s,%L,%s,%L,%L)', 'person', p, 'organisation', o, 'ejer', '1712-38'));
  PERFORM pg_temp.kp_forvent(v_id, pg_temp.kp_tom(), '(2) red_relation organisation');
  SELECT id INTO v_id FROM pg_temp.kp_kald(format('public.red_tilfoej_relation(%s,%L,%s,%L,%L)', p, 'organisation', o, 'ejer', '1745-'));
  PERFORM pg_temp.kp_forvent(v_id, pg_temp.kp_tom(), '(2) red_tilfoej_relation organisation');
END
$t2$;

-- ---------- 3. red_ret_ejerforhold: validering med læseren ----------
DO $t3$
DECLARE src bigint; p bigint; e bigint; r bigint; v_ny bigint; v_rel public.relation;
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__kp_kilde__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_e__', 'gård') RETURNING id INTO e;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  r := pg_temp.kp_ejerforhold(p, e, 'ejer', '1700-1720', src);
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_laest('1700-1720'), '(3) udgangspunkt');

  -- Afvist: slutter før start (også H-formen) og uden årstal.
  PERFORM pg_temp.kp_afvist(format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1745-1712'),
    '22023', 'EJERFORHOLD_PERIODE', 'slutter før den starter', '»1745-1712«');
  PERFORM pg_temp.kp_afvist(format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '-1745-1712'),
    '22023', 'EJERFORHOLD_PERIODE', 'slutter før den starter', '»-1745-1712«');
  PERFORM pg_temp.kp_afvist(format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1745' || chr(8209) || '12'),
    '22023', 'EJERFORHOLD_PERIODE', 'slutter før den starter', '»1745‑12« (U+2011, 2-cifret slut)');
  PERFORM pg_temp.kp_afvist(format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', 'ingen tal'),
    '22023', 'EJERFORHOLD_PERIODE', 'indeholder intet årstal', '»ingen tal«');
  SELECT * INTO v_rel FROM public.relation WHERE id = r;
  IF v_rel.periode_raw IS DISTINCT FROM '1700-1720' OR v_rel.rolle IS DISTINCT FROM 'ejer' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (3) en afvist rettelse ændrede relationen (%/%)', v_rel.rolle, v_rel.periode_raw;
  END IF;

  -- »-†«: intet årstal, men læst (klasse J) → accepteret.
  SELECT id INTO v_ny FROM pg_temp.kp_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '-†'));
  IF v_ny IS NULL OR (SELECT periode_raw FROM public.relation WHERE id = r) IS DISTINCT FROM '-†' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (3) »-†« blev ikke gemt';
  END IF;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem(NULL,NULL,NULL,NULL,'until_event'), '(3) »-†«');

  -- »1745‑†« med U+2011 (ikke-brydende bindestreg): accepteret og læst med start 1745.
  PERFORM pg_temp.kp_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1745' || chr(8209) || '†'));
  IF (SELECT periode_raw FROM public.relation WHERE id = r) IS DISTINCT FROM '1745' || chr(8209) || '†' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (3) »1745‑†« blev ikke gemt ordret';
  END IF;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1745-01-01','1745-12-31',NULL,NULL,'until_event'), '(3) »1745‑†«');

  -- Rolle ejer → medejer med samme tekst: læsningen beholdes.
  PERFORM pg_temp.kp_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r, 'medejer', '1745' || chr(8209) || '†'));
  IF (SELECT rolle FROM public.relation WHERE id = r) IS DISTINCT FROM 'medejer' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (3) rollen blev ikke medejer';
  END IF;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1745-01-01','1745-12-31',NULL,NULL,'until_event'), '(3) ejer → medejer');

  -- To perioder i én tekst: ulæst, men har årstal → accepteret som bogens tekst; fem NULL.
  PERFORM pg_temp.kp_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r, 'medejer', '1690-1712 og 1744-†'));
  IF (SELECT periode_raw FROM public.relation WHERE id = r) IS DISTINCT FROM '1690-1712 og 1744-†' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (3) »1690-1712 og 1744-†« blev ikke gemt';
  END IF;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_tom(), '(3) to perioder i én tekst');
  -- Rettelserne rører aldrig de redaktionelle felter.
  PERFORM pg_temp.kp_forvent_red(r, pg_temp.kp_tom(), '(3) de redaktionelle felter efter rettelserne');
END
$t3$;

-- ---------- 4. red_kopier_ejerforhold fra en kilde med forkerte ejerperiode_* ----------
DO $t4$
DECLARE src bigint; p bigint; ea bigint; eb bigint; rk bigint; v_ny bigint;
  v_forkert jsonb := pg_temp.kp_fem('1600-01-01','1600-12-31','1650-01-01','1650-12-31','closed');
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__kp_kilde4__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_f__', 'gård') RETURNING id INTO ea;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_g__', 'gård') RETURNING id INTO eb;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  rk := pg_temp.kp_ejerforhold(p, ea, 'ejer', '1700-1720', src);
  -- Et redaktionelt felt på kilden kopieres som hidtil.
  UPDATE public.relation SET start_min = '1690-01-01' WHERE id = rk;
  PERFORM pg_temp.kp_skriv_uden_trigger(rk, v_forkert);

  SELECT id INTO v_ny FROM pg_temp.kp_kald(format('public.red_kopier_ejerforhold(%s, %s, %L)', rk, eb, '__kp_gaard_f med gaard_g__'));
  IF v_ny IS NULL OR v_ny = rk THEN RAISE EXCEPTION 'KORT_PERIODER: (4) ingen kopi (%)', v_ny; END IF;
  PERFORM pg_temp.kp_forvent(v_ny, pg_temp.kp_fem('1700-01-01','1700-12-31','1720-01-01','1720-12-31','closed'), '(4) kopien har læsningen');
  PERFORM pg_temp.kp_forvent_red(v_ny, pg_temp.kp_fem('1690-01-01',NULL,NULL,NULL,NULL), '(4) kopien har kildens redaktionelle felter');
  PERFORM pg_temp.kp_forvent(rk, v_forkert, '(4) kilden er urørt af kopien');
END
$t4$;

-- ---------- 5. red_flyt_estate_relation og red_sammenlaeg_estate; engangsberegningen bagefter ----------
DO $t5$
DECLARE src bigint; p bigint; ec bigint; ed bigint; ee bigint; ef bigint; rf bigint; rs bigint;
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__kp_kilde5__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_h__', 'gård') RETURNING id INTO ec;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_i__', 'gård') RETURNING id INTO ed;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_j__', 'gård') RETURNING id INTO ee;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_k__', 'gård') RETURNING id INTO ef;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  rf := pg_temp.kp_ejerforhold(p, ec, 'ejer', '1712-38', src);
  rs := pg_temp.kp_ejerforhold(p, ee, 'forpagter', '-1353-', src);

  PERFORM pg_temp.kp_som(format('SELECT public.red_flyt_estate_relation(%s, %s)', rf, ed));
  IF (SELECT objekt_id FROM public.relation WHERE id = rf) IS DISTINCT FROM ed THEN
    RAISE EXCEPTION 'KORT_PERIODER: (5) red_flyt_estate_relation flyttede ikke';
  END IF;
  PERFORM pg_temp.kp_forvent(rf, pg_temp.kp_fem('1712-01-01','1712-12-31','1738-01-01','1738-12-31','closed'), '(5) flyttet');

  PERFORM pg_temp.kp_som(format('SELECT public.red_sammenlaeg_estate(%s, %s)', ee, ef));
  IF (SELECT objekt_id FROM public.relation WHERE id = rs) IS DISTINCT FROM ef THEN
    RAISE EXCEPTION 'KORT_PERIODER: (5) red_sammenlaeg_estate flyttede ikke ejerforholdet';
  END IF;
  PERFORM pg_temp.kp_forvent(rs, pg_temp.kp_fem('1353-01-01','1353-12-31','1353-01-01','1353-12-31','floruit'), '(5) sammenlagt');

  -- Review Focus 4: blokkens engangsberegning (samme sætning) på ejerperiode_* uden læsning (som i prod før blokken), med
  -- et ejerforhold på et gods, der har overtaget en sammenlagt række. trg_estate_relation_vagt fyrer og må ikke afvise.
  PERFORM pg_temp.kp_skriv_uden_trigger(rf, pg_temp.kp_tom());
  PERFORM pg_temp.kp_skriv_uden_trigger(rs, pg_temp.kp_tom());
  UPDATE public.relation SET periode_raw = periode_raw
   WHERE objekt_type = 'estate' AND rolle IN ('ejer','medejer','panthaver','forpagter','lejer');
  PERFORM pg_temp.kp_forvent(rf, pg_temp.kp_laest('1712-38'), '(5) engangsberegning, flyttet');
  PERFORM pg_temp.kp_forvent(rs, pg_temp.kp_laest('-1353-'), '(5) engangsberegning, sammenlagt');
  IF EXISTS (SELECT 1 FROM public.relation r
              WHERE r.objekt_type = 'estate' AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer')
                AND pg_temp.kp_felter(r.id) IS DISTINCT FROM pg_temp.kp_laest(r.periode_raw)) THEN
    RAISE EXCEPTION 'KORT_PERIODER: (5) efter engangsberegningen har et ejerforhold ejerperiode_*, der ikke er læsningen';
  END IF;
END
$t5$;

-- ---------- 6. skip_cols: en ren genberegning logger intet; de redaktionelle felter logges ----------
DO $t6$
DECLARE src bigint; p bigint; e bigint; r bigint; v_cs bigint; v_n int;
BEGIN
  IF (SELECT ARRAY(SELECT unnest(skip_cols) ORDER BY 1) FROM public.version_pk_registry WHERE tabel = 'relation')
     IS DISTINCT FROM ARRAY['ejerperiode_end_max','ejerperiode_end_min','ejerperiode_start_max','ejerperiode_start_min','ejerperiode_type'] THEN
    RAISE EXCEPTION 'KORT_PERIODER: (6) version_pk_registry for relation har skip_cols %',
      (SELECT skip_cols FROM public.version_pk_registry WHERE tabel = 'relation');
  END IF;
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__kp_kilde6__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_l__', 'gård') RETURNING id INTO e;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  r := pg_temp.kp_ejerforhold(p, e, 'ejer', '1700-1720', src);
  PERFORM pg_temp.kp_skriv_uden_trigger(r, pg_temp.kp_tom());

  v_cs := public.begin_change_set('kp_test', 'kort spor 3: ren genberegning', 'estate', e);
  UPDATE public.relation SET periode_raw = periode_raw WHERE id = r;                 -- ejerperiode_* NULL → læsningen
  UPDATE public.relation SET ejerperiode_start_min = '1600-01-01' WHERE id = r;      -- overskrives straks tilbage
  SELECT count(*) INTO v_n FROM public.change_event WHERE change_set_id = v_cs;
  IF v_n <> 0 THEN
    PERFORM set_config('app.change_set_id', '', true);
    RAISE EXCEPTION 'KORT_PERIODER: (6) en ren genberegning loggede % change_events', v_n;
  END IF;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_laest('1700-1720'), '(6) genberegnet');
  -- Et redaktionelt felt på samme ejerforhold logges.
  UPDATE public.relation SET start_min = '1700-01-01' WHERE id = r;
  PERFORM set_config('app.change_set_id', '', true);
  SELECT count(*) INTO v_n FROM public.change_event
   WHERE change_set_id = v_cs AND tabel = 'relation' AND op = 'UPDATE'
     AND foer->'start_min' = 'null'::jsonb AND efter->>'start_min' = '1700-01-01';
  IF v_n <> 1 THEN RAISE EXCEPTION 'KORT_PERIODER: (6) start_min på et ejerforhold blev logget % gange, ventede 1', v_n; END IF;
END
$t6$;

-- ---------- 7. red_ret_ejerforhold + fortryd (uden force); også et sæt fra før blokken ----------
DO $t7$
DECLARE src bigint; p bigint; e bigint; eh bigint; rr bigint; rq bigint; v_cs bigint; v_cs_n bigint; v_n int; v_res jsonb;
  v_rel public.relation;
  v_ejerp constant text[] := ARRAY['ejerperiode_start_min','ejerperiode_start_max','ejerperiode_end_min','ejerperiode_end_max','ejerperiode_type'];
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__kp_kilde7__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_m__', 'gård') RETURNING id INTO e;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_n__', 'gård') RETURNING id INTO eh;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;

  -- (a) Efter blokken: ændringssættet bærer ikke ejerperiode_*; fortryd giver tekst og felter tilbage.
  rr := pg_temp.kp_ejerforhold(p, e, 'ejer', '1700-1720', src);
  SELECT cs INTO v_cs FROM pg_temp.kp_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', rr, 'medejer', '1745-†'));
  PERFORM pg_temp.kp_forvent(rr, pg_temp.kp_fem('1745-01-01','1745-12-31',NULL,NULL,'until_event'), '(7a) efter rettelsen');
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = v_cs AND ce.tabel = 'relation' AND ce.op = 'UPDATE'
     AND ce.foer->>'periode_raw' = '1700-1720' AND ce.efter->>'periode_raw' = '1745-†'
     AND NOT (ce.foer ?| v_ejerp) AND NOT (ce.efter ?| v_ejerp)
     AND ce.foer ? 'period_type' AND ce.efter ? 'period_type';
  IF v_n <> 1 THEN RAISE EXCEPTION 'KORT_PERIODER: (7a) rettelsens relation-event uden ejerperiode_* og med period_type: %, ventede 1', v_n; END IF;
  PERFORM pg_temp.kp_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_cs, 'divergenser'));
  IF current_setting('kp.id') <> '0' THEN RAISE EXCEPTION 'KORT_PERIODER: (7a) fortryd gav % divergenser', current_setting('kp.id'); END IF;
  SELECT * INTO v_rel FROM public.relation WHERE id = rr;
  IF v_rel.periode_raw IS DISTINCT FROM '1700-1720' OR v_rel.rolle IS DISTINCT FROM 'ejer' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (7a) fortryd gav %/%', v_rel.rolle, v_rel.periode_raw;
  END IF;
  PERFORM pg_temp.kp_forvent(rr, pg_temp.kp_fem('1700-01-01','1700-12-31','1720-01-01','1720-12-31','closed'), '(7a) efter fortryd');

  -- (b) Review Focus 1: to sæt skrevet FØR blokken (ingen trigger, skip_cols '{}', ejerperiode_* NULL; i prod fandtes
  -- kolonnerne ikke, se upgrade-testen): red_nulstil_erhvervelsesmaade og så red_ret_ejerforhold. Så blokken (trigger,
  -- skip_cols, engangsberegning), og fortryd af begge i omvendt rækkefølge uden force; felterne følger den genskabte tekst.
  rq := pg_temp.kp_ejerforhold(p, eh, 'ejer', '1700-1720', src);
  UPDATE public.relation SET erhvervelsesmaade = 'født/arvet' WHERE id = rq;
  ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode;
  UPDATE public.version_pk_registry SET skip_cols = '{}' WHERE tabel = 'relation';
  UPDATE public.relation SET ejerperiode_start_min = NULL, ejerperiode_start_max = NULL, ejerperiode_end_min = NULL,
         ejerperiode_end_max = NULL, ejerperiode_type = NULL WHERE id = rq;
  SELECT cs INTO v_cs_n FROM pg_temp.kp_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s]::bigint[])', rq));
  SELECT cs INTO v_cs FROM pg_temp.kp_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', rq, 'medejer', '1712-38'));
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id IN (v_cs, v_cs_n) AND ce.tabel = 'relation' AND ce.efter ? 'ejerperiode_start_min';
  IF v_n <> 2 THEN RAISE EXCEPTION 'KORT_PERIODER: (7b) forudsætning — % sæt fra før blokken bærer ejerperiode_*, ventede 2', v_n; END IF;
  ALTER TABLE public.relation ENABLE TRIGGER trg_relation_periode;
  UPDATE public.version_pk_registry SET skip_cols = v_ejerp WHERE tabel = 'relation';
  UPDATE public.relation SET periode_raw = periode_raw
   WHERE objekt_type = 'estate' AND rolle IN ('ejer','medejer','panthaver','forpagter','lejer');
  PERFORM pg_temp.kp_forvent(rq, pg_temp.kp_fem('1712-01-01','1712-12-31','1738-01-01','1738-12-31','closed'), '(7b) efter blokken');

  PERFORM pg_temp.kp_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_cs, 'divergenser'));
  IF current_setting('kp.id') <> '0' THEN RAISE EXCEPTION 'KORT_PERIODER: (7b) fortryd af rettelsen gav % divergenser', current_setting('kp.id'); END IF;
  SELECT * INTO v_rel FROM public.relation WHERE id = rq;
  IF v_rel.periode_raw IS DISTINCT FROM '1700-1720' OR v_rel.rolle IS DISTINCT FROM 'ejer' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (7b) fortryd af rettelsen gav %/%', v_rel.rolle, v_rel.periode_raw;
  END IF;
  PERFORM pg_temp.kp_forvent(rq, pg_temp.kp_laest('1700-1720'), '(7b) efter fortryd af rettelsen');
  PERFORM pg_temp.kp_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_cs_n, 'divergenser'));
  IF current_setting('kp.id') <> '0' THEN RAISE EXCEPTION 'KORT_PERIODER: (7b) fortryd af nulstillingen gav % divergenser', current_setting('kp.id'); END IF;
  SELECT * INTO v_rel FROM public.relation WHERE id = rq;
  IF v_rel.erhvervelsesmaade IS DISTINCT FROM 'født/arvet' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (7b) fortryd af nulstillingen gav erhvervelsesmaade %', v_rel.erhvervelsesmaade;
  END IF;
  PERFORM pg_temp.kp_forvent(rq, pg_temp.kp_laest('1700-1720'), '(7b) efter fortryd af nulstillingen');
END
$t7$;

-- ---------- 7c. Et slettet ejerforhold (red_slet_relation) fortrydes uden force; rækken får læsningen igen ----------
-- Sletningens relation-event bærer ikke ejerperiode_* (skip_cols); fortrydelsen genindsætter rækken, og triggeren læser
-- periode_raw igen. Ejerforholdet er redaktionens eget (red_tilfoej_ejerforhold): bogens udsagn kan ikke slettes (#552).
DO $t7c$
DECLARE src bigint; p bigint; e bigint; rs bigint; v_cs bigint; v_n int; v_rel public.relation;
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__kp_kilde7c__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_s__', 'gård') RETURNING id INTO e;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  SELECT k.id INTO rs FROM pg_temp.kp_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, NULL, %L)',
    p, e, 'ejer', '1745-1760', src, '__kp_citat__')) k;
  PERFORM pg_temp.kp_forvent(rs, pg_temp.kp_fem('1745-01-01','1745-12-31','1760-01-01','1760-12-31','closed'), '(7c) før sletningen');

  v_cs := pg_temp.kp_som(format('SELECT public.red_slet_relation(%s)', rs));
  IF v_cs IS NULL THEN RAISE EXCEPTION 'KORT_PERIODER: (7c) red_slet_relation gav intet ændringssæt'; END IF;
  IF EXISTS (SELECT 1 FROM public.relation WHERE id = rs) THEN
    RAISE EXCEPTION 'KORT_PERIODER: (7c) relation % findes stadig efter red_slet_relation', rs;
  END IF;
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = v_cs AND ce.tabel = 'relation' AND ce.op = 'DELETE'
     AND ce.foer->>'periode_raw' = '1745-1760'
     AND NOT (ce.foer ?| ARRAY['ejerperiode_start_min','ejerperiode_start_max','ejerperiode_end_min','ejerperiode_end_max','ejerperiode_type']);
  IF v_n <> 1 THEN RAISE EXCEPTION 'KORT_PERIODER: (7c) sletningens relation-event uden ejerperiode_*: %, ventede 1', v_n; END IF;

  PERFORM pg_temp.kp_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_cs, 'divergenser'));
  IF current_setting('kp.id') <> '0' THEN RAISE EXCEPTION 'KORT_PERIODER: (7c) fortryd af sletningen gav % divergenser', current_setting('kp.id'); END IF;
  SELECT * INTO v_rel FROM public.relation WHERE id = rs;
  IF NOT FOUND OR v_rel.periode_raw IS DISTINCT FROM '1745-1760' OR v_rel.rolle IS DISTINCT FROM 'ejer' THEN
    RAISE EXCEPTION 'KORT_PERIODER: (7c) fortryd af sletningen gav ikke ejerforholdet tilbage (%/%)', v_rel.rolle, v_rel.periode_raw;
  END IF;
  PERFORM pg_temp.kp_forvent(rs, pg_temp.kp_laest('1745-1760'), '(7c) efter fortryd af sletningen');
  PERFORM pg_temp.kp_forvent(rs, pg_temp.kp_fem('1745-01-01','1745-12-31','1760-01-01','1760-12-31','closed'), '(7c) efter fortryd af sletningen');
  IF NOT EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'relation' AND target_id = rs AND status = 'afklaret') THEN
    RAISE EXCEPTION 'KORT_PERIODER: (7c) fortryd af sletningen gav ikke konklusionen tilbage';
  END IF;
END
$t7c$;

-- ---------- 8. CHECK'erne ----------
-- relation_period_type_chk på det redaktionelle period_type; relation_ejerperiode_type_chk og relation_ejerperiode_orden
-- på ejerperiode_* (kun nåelige uden om triggeren, som altid skriver læsningen eller NULL).
CREATE FUNCTION pg_temp.kp_check(p_sql text, p_con text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_con text;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_con = CONSTRAINT_NAME;
  END;
  IF v_state IS DISTINCT FROM '23514' OR v_con IS DISTINCT FROM p_con THEN
    RAISE EXCEPTION 'KORT_PERIODER: (8) % blev ikke afvist af % (fik %, %)', p_hvad, p_con, v_state, v_con;
  END IF;
END
$f$;
DO $t8$
DECLARE p bigint; o bigint; e bigint;
BEGIN
  INSERT INTO public.organisation(navn) VALUES ('__kp_org8__') RETURNING id INTO o;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_q__', 'gård') RETURNING id INTO e;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  PERFORM pg_temp.kp_check(format($s$INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,period_type)
      VALUES ('person',%s,'organisation',%s,'medlem','foo')$s$, p, o), 'relation_period_type_chk', 'period_type »foo«');
  -- Triggeren slås fra inden for den undertransaktion, kp_check ruller tilbage.
  PERFORM pg_temp.kp_check(format($s$ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode;
      INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,ejerperiode_type)
      VALUES ('person',%s,'estate',%s,'ejer','1700','foo')$s$, p, e), 'relation_ejerperiode_type_chk', 'ejerperiode_type »foo«');
  PERFORM pg_temp.kp_check(format($s$ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode;
      INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,ejerperiode_start_min,ejerperiode_end_max)
      VALUES ('person',%s,'estate',%s,'ejer','1700','1760-01-01','1750-12-31')$s$, p, e), 'relation_ejerperiode_orden', 'ejerperiode start efter slut');
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.relation'::regclass AND tgname = 'trg_relation_periode'
                    AND tgenabled = 'O') THEN
    RAISE EXCEPTION 'KORT_PERIODER: (8) trg_relation_periode blev ikke slået til igen';
  END IF;
END
$t8$;

-- ---------- 9. En rolle uden adgang til skemaet private kan skrive et ejerforhold (triggeren er DEFINER) ----------
-- En midlertidig rolle (rulles tilbage) med kun INSERT/SELECT på relation og BYPASSRLS (som service_role); ingen USAGE
-- på private og ingen EXECUTE på læseren.
CREATE ROLE kp_uden_private NOLOGIN BYPASSRLS;
GRANT USAGE ON SCHEMA public TO kp_uden_private;
GRANT INSERT, SELECT ON public.relation TO kp_uden_private;
DO $t9$
DECLARE p bigint; e bigint; r bigint;
BEGIN
  IF has_schema_privilege('kp_uden_private', 'private', 'USAGE')
     OR has_function_privilege('kp_uden_private', 'private.laes_periode(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'KORT_PERIODER: (9) forudsætning — kp_uden_private har adgang til private';
  END IF;
  INSERT INTO public.estate(navn, slags) VALUES ('__kp_gaard_o__', 'gård') RETURNING id INTO e;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  PERFORM set_config('app.change_set_id', '', true);
  SET LOCAL ROLE kp_uden_private;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('person',p,'estate',e,'ejer','1712-38') RETURNING id INTO r;
  RESET ROLE;
  PERFORM pg_temp.kp_forvent(r, pg_temp.kp_fem('1712-01-01','1712-12-31','1738-01-01','1738-12-31','closed'), '(9) rolle uden private');
END
$t9$;

ROLLBACK;
\echo 'OK test-kort-perioder'
