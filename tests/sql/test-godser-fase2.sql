\set ON_ERROR_STOP on

-- Godsernes oprydning, fase 2 (#471). Kør på en frisk base efter schema.sql, db-rls.sql og db-migrations.sql.
-- Alt rulles tilbage. Senere delopgaver tilføjer deres afsnit FØR den afsluttende OK-linje.
-- Eksempeldata er opdigtede (navne og årstal).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som p_kalder (rolle OG uid, som kalder-matrix) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.g471_som(p_kalder text, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_uid text; v_cs text;
BEGIN
  v_uid := CASE p_kalder WHEN 'gaest' THEN ''
                         WHEN 'uden_profil' THEN '11000000-0000-0000-0000-00000000ca01'
                         WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02'
                         WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', v_uid, true);
  EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs::bigint;
END
$f$;

-- Kræv en bestemt SQLSTATE og (valgfrit) en tekst forrest i fejlen, når p_sql køres som p_kalder.
CREATE FUNCTION pg_temp.g471_afvist_som(p_kalder text, p_sql text, p_state text, p_kode text, p_hvad text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM pg_temp.g471_som(p_kalder, p_sql);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'GODSER_F2: % som % blev ikke afvist med % % (fik %, %)', p_hvad, p_kalder, p_state, p_kode, v_state, v_msg;
  END IF;
  IF current_user <> session_user THEN
    RAISE EXCEPTION 'GODSER_F2: rollen blev ikke nulstillet efter %', p_hvad;
  END IF;
END
$f$;

-- Kald p_expr (et udtryk, der giver et bigint) som redaktion; returnér værdien og ændringssættets id.
CREATE FUNCTION pg_temp.g471_kald(p_expr text, OUT id bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  cs := pg_temp.g471_som('redaktion', format('SELECT set_config(%L, (%s)::text, true)', 'g471.id', p_expr));
  id := nullif(current_setting('g471.id'), '')::bigint;
END
$f$;

-- En relation med al dens evidens (påstande, konklusioner, citationer), som jsonb.
CREATE FUNCTION pg_temp.g471_evidens(p_rel bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object(
    'relation',   (SELECT to_jsonb(r) FROM public.relation r WHERE r.id = p_rel),
    'assertion',  (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.assertion a
                    WHERE a.target_type = 'relation' AND a.target_id = p_rel),
    'conclusion', (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.conclusion c
                    WHERE c.target_type = 'relation' AND c.target_id = p_rel),
    'citation',   (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.citation c
                    JOIN public.assertion a ON a.id = c.assertion_id
                   WHERE a.target_type = 'relation' AND a.target_id = p_rel));
$f$;

-- Et importeret ejerforhold person → gods: relation, én uforanderlig påstand, én citation og én afklaret konklusion.
CREATE FUNCTION pg_temp.g471_ejerforhold(p_person bigint, p_estate bigint, p_rolle text, p_periode text, p_source bigint,
                                         p_side text, p_citat text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_rel bigint; v_ass bigint;
BEGIN
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('person',p_person,'estate',p_estate,p_rolle,p_periode) RETURNING id INTO v_rel;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,uforanderlig)
    VALUES ('relation',v_rel,p_rolle,p_periode,true) RETURNING id INTO v_ass;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,kvalitet)
    VALUES (v_ass,p_source,p_side,p_citat,'primær');
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
    VALUES ('relation',v_rel,v_ass,'afklaret','Import',current_date);
  RETURN v_rel;
END
$f$;

-- ---------- 1. Rollerne i vocab og red_ret_ejerforhold ----------
DO $t1$
DECLARE
  src bigint; eg bigint; ex bigint; p bigint; r bigint; r2 bigint; r3 bigint; r4 bigint; r5 bigint; r6 bigint; r7 bigint;
  v_ny bigint; v_ny2 bigint; v_cs bigint; v_cs2 bigint; v_foer jsonb; v_gammel bigint; v_k text; v_n int;
  v_rel public.relation; v_ass public.assertion; v_cit public.citation; v_kon public.conclusion;
  v_rel2 bigint; v_ass2 bigint; rd bigint; re bigint; v_e0 jsonb; v_e20 jsonb; v_seq bigint;
BEGIN
  -- Vocab: de fire nye roller.
  SELECT count(*) INTO v_n FROM public.vocab v WHERE v.scheme = 'rolle' AND v.code IN ('medejer','panthaver','forpagter','lejer');
  IF v_n <> 4 THEN RAISE EXCEPTION 'GODSER_F2_T1: vocab rolle har % af de fire nye roller', v_n; END IF;

  INSERT INTO public.source(slags, titel) VALUES ('bog', '__f2_kilde__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2_Egeholm__', 'gård') RETURNING id INTO eg;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2_Ikkegods__', 'ikke_gods') RETURNING id INTO ex;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2_Anden__', 'grevskab');
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;

  -- ===== (a) Rolle og periode rettes; ny påstand, gammel uændret =====
  r := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1431-1500', src, '41', '__f2_Egeholm (pantsat 1431)__');
  SELECT a.id INTO v_gammel FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = r;
  SELECT * INTO v_ass FROM public.assertion WHERE id = v_gammel;
  v_e0 := pg_temp.g471_evidens(r);
  SELECT id, cs INTO v_ny, v_cs FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r, 'panthaver', '1431–'));
  IF v_ny IS NULL OR v_cs IS NULL THEN RAISE EXCEPTION 'GODSER_F2_T1: (a) ingen påstand/sæt (%, %)', v_ny, v_cs; END IF;
  SELECT * INTO v_rel FROM public.relation WHERE id = r;
  IF v_rel.rolle IS DISTINCT FROM 'panthaver' OR v_rel.periode_raw IS DISTINCT FROM '1431–' THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) relationen er %/%', v_rel.rolle, v_rel.periode_raw;
  END IF;
  SELECT count(*) INTO v_n FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = r;
  IF v_n <> 2 THEN RAISE EXCEPTION 'GODSER_F2_T1: (a) % påstande, ventede 2', v_n; END IF;
  IF (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id = v_gammel) IS DISTINCT FROM to_jsonb(v_ass) OR v_ass.uforanderlig IS NOT TRUE THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) den gamle påstand blev ændret';
  END IF;
  SELECT * INTO v_ass FROM public.assertion WHERE id = v_ny;
  IF v_ass.vaerdi_tekst IS DISTINCT FROM 'panthaver' OR v_ass.date_raw IS DISTINCT FROM '1431–' OR v_ass.uforanderlig IS DISTINCT FROM false
     OR v_ass.date_min IS NOT NULL OR v_ass.date_max IS NOT NULL OR v_ass.date_qualifier IS NOT NULL
     OR v_ass.target_type <> 'relation' OR v_ass.target_id <> r THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) den nye påstand er forkert (%)', to_jsonb(v_ass);
  END IF;
  SELECT * INTO v_kon FROM public.conclusion WHERE target_type = 'relation' AND target_id = r;
  IF v_kon.valgt_assertion_id IS DISTINCT FROM v_ny OR v_kon.status IS DISTINCT FROM 'afklaret'
     OR v_kon.blaastemplet_af IS DISTINCT FROM 'Redaktør (godsoprydning fase 2)' THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) konklusionen er forkert (%)', to_jsonb(v_kon);
  END IF;
  IF (SELECT count(*) FROM public.conclusion WHERE target_type = 'relation' AND target_id = r) <> 1 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) flere end én konklusion';
  END IF;
  SELECT count(*) INTO v_n FROM public.citation c WHERE c.assertion_id = v_ny;
  SELECT * INTO v_cit FROM public.citation c WHERE c.assertion_id = v_ny;
  IF v_n <> 1 OR v_cit.source_id IS DISTINCT FROM src OR v_cit.side IS DISTINCT FROM '41' OR v_cit.kvalitet IS DISTINCT FROM 'primær'
     OR v_cit.citat_tekst IS DISTINCT FROM '__f2_Egeholm (pantsat 1431)__' THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) den nye citation er forkert (% stk, %)', v_n, to_jsonb(v_cit);
  END IF;
  IF (SELECT count(*) FROM public.citation c WHERE c.assertion_id = v_gammel) <> 1 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) den gamle citation blev rørt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.id = v_cs AND cs.operation = 'red_ret_ejerforhold'
                  AND cs.subjekt_type = 'estate' AND cs.subjekt_id = eg) THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (a) ændringssættet er forkert';
  END IF;

  -- ===== (e) Fortryd rettelsen: rolle, periode, konklusion er som før; påstand og citation er væk =====
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  SELECT * INTO v_rel FROM public.relation WHERE id = r;
  IF v_rel.rolle IS DISTINCT FROM 'ejer' OR v_rel.periode_raw IS DISTINCT FROM '1431-1500'
     OR (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type = 'relation' AND target_id = r) IS DISTINCT FROM v_gammel
     OR (SELECT status FROM public.conclusion WHERE target_type = 'relation' AND target_id = r) IS DISTINCT FROM 'afklaret'
     OR EXISTS (SELECT 1 FROM public.assertion WHERE id = v_ny)
     OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = v_ny)
     OR (SELECT count(*) FROM public.assertion WHERE target_type = 'relation' AND target_id = r) <> 1
     OR (SELECT count(*) FROM public.citation WHERE assertion_id = v_gammel) <> 1 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (e) fortryd af rettelsen gav %', pg_temp.g471_evidens(r);
  END IF;
  IF pg_temp.g471_evidens(r) IS DISTINCT FROM v_e0 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (e) rækken er ikke præcis som før (før %, efter %)', v_e0, pg_temp.g471_evidens(r);
  END IF;

  -- ===== (d) To rettelser i træk; den anden kopierer fra den første rettelses citation =====
  rd := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1500-1520', src, '50', '__f2_d original__');
  SELECT id INTO v_ny FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', rd, 'medejer', '1500'));
  -- Gør den første rettelses citation kendelig, så kopiens oprindelse kan ses.
  UPDATE public.citation SET citat_tekst = '__f2_første rettelses citat__', side = '51' WHERE assertion_id = v_ny;
  SELECT id INTO v_ny2 FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', rd, 'ejer', NULL));
  SELECT * INTO v_rel FROM public.relation WHERE id = rd;
  IF v_rel.rolle IS DISTINCT FROM 'ejer' OR v_rel.periode_raw IS NOT NULL THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (d) relationen er %/%', v_rel.rolle, v_rel.periode_raw;
  END IF;
  SELECT * INTO v_cit FROM public.citation c WHERE c.assertion_id = v_ny2;
  IF v_cit.citat_tekst IS DISTINCT FROM '__f2_første rettelses citat__' OR v_cit.side IS DISTINCT FROM '51'
     OR v_cit.source_id IS DISTINCT FROM src OR (SELECT count(*) FROM public.citation c WHERE c.assertion_id = v_ny2) <> 1 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (d) den anden rettelse kopierede ikke fra den første (%)', to_jsonb(v_cit);
  END IF;
  IF (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = rd) <> 3
     OR (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type = 'relation' AND target_id = rd) <> v_ny2 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (d) påstande/konklusion efter to rettelser er forkerte';
  END IF;

  -- ===== (e2) To rettelser fortrydes i omvendt rækkefølge, trin for trin =====
  re := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1600-1620', src, '60', '__f2_e2 original__');
  v_e20 := pg_temp.g471_evidens(re);
  SELECT id, cs INTO v_ny, v_cs FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', re, 'panthaver', '1600'));
  SELECT id, cs INTO v_ny2, v_cs2 FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', re, 'lejer', '1600–1610'));
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs2));
  SELECT * INTO v_rel FROM public.relation WHERE id = re;
  IF v_rel.rolle IS DISTINCT FROM 'panthaver' OR v_rel.periode_raw IS DISTINCT FROM '1600'
     OR (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type = 'relation' AND target_id = re) IS DISTINCT FROM v_ny
     OR EXISTS (SELECT 1 FROM public.assertion WHERE id = v_ny2) OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = v_ny2) THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (e2) fortryd af den anden rettelse gav %', pg_temp.g471_evidens(re);
  END IF;
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  SELECT * INTO v_rel FROM public.relation WHERE id = re;
  IF v_rel.rolle IS DISTINCT FROM 'ejer' OR v_rel.periode_raw IS DISTINCT FROM '1600-1620'
     OR (SELECT count(*) FROM public.assertion WHERE target_type = 'relation' AND target_id = re) <> 1 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (e2) fortryd af den første rettelse gav %', pg_temp.g471_evidens(re);
  END IF;
  IF pg_temp.g471_evidens(re) IS DISTINCT FROM v_e20 THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (e2) rækken er ikke præcis som før (før %, efter %)', v_e20, pg_temp.g471_evidens(re);
  END IF;

  -- ===== (b) Hver fejlkode =====
  v_foer := pg_temp.g471_evidens(r);
  v_seq := coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set', 'id')::regclass), 0);
  -- 1: Kun redaktion (gæst: anon har ikke EXECUTE → 42501; øvrige: P0001).
  PERFORM pg_temp.g471_afvist_som('gaest', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'medejer', '1700'),
    '42501', NULL, 'red_ret_ejerforhold');
  FOREACH v_k IN ARRAY ARRAY['uden_profil','medlem'] LOOP
    PERFORM pg_temp.g471_afvist_som(v_k, format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'medejer', '1700'),
      'P0001', 'Kun redaktion', 'red_ret_ejerforhold');
  END LOOP;
  -- 3: relationen findes ikke.
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(-987650001, %L, %L)', 'ejer', '1700'),
    'P0002', 'RELATION_FINDES_IKKE', 'ukendt relation');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(NULL, %L, %L)', 'ejer', '1700'),
    'P0002', 'RELATION_FINDES_IKKE', 'NULL som relation');
  -- 4: ny rolle uden for de fem; nuværende rolle uden for de fem; ikke person → gods.
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'forlenet', '1700'),
    '23514', 'EJERFORHOLD_ROLLE', 'ny rolle forlenet');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, NULL, %L)', r, '1700'),
    '23514', 'EJERFORHOLD_ROLLE', 'NULL som rolle');
  r2 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1600', src, '7', '__f2_andet__');
  UPDATE public.relation SET rolle = 'forlenet' WHERE id = r2;
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r2, 'ejer', '1601'),
    '23514', 'EJERFORHOLD_ROLLE', 'nuværende rolle uden for de fem');
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('estate',eg,'estate',(SELECT id FROM public.estate WHERE navn = '__f2_Anden__'),'hører_under','1600') RETURNING id INTO r3;
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r3, 'ejer', '1601'),
    '23514', 'EJERFORHOLD_ROLLE', 'gods → gods');
  -- 6: ikke_gods.
  r4 := pg_temp.g471_ejerforhold(p, ex, 'ejer', '1650', src, '9', '__f2_ikke gods__');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r4, 'medejer', '1650'),
    '23514', 'ESTATE_IKKE_GODS', 'gods markeret ikke_gods');
  -- 7: periode uden årstal og med start efter slut.
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', 'omkring dengang'),
    '22023', 'EJERFORHOLD_PERIODE', 'periode uden årstal');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1738–1712'),
    '22023', 'EJERFORHOLD_PERIODE', 'start efter slut');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1738-12'),
    '22023', 'EJERFORHOLD_PERIODE', 'start efter 2-cifret slut');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1738—1712'),
    '22023', 'EJERFORHOLD_PERIODE', 'start efter slut (em-dash)');
  -- 8: uændret (rolle + periode; NULL = NULL).
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '1431-1500'),
    '22023', 'EJERFORHOLD_UAENDRET', 'uændret');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '  1431-1500 '),
    '22023', 'EJERFORHOLD_UAENDRET', 'uændret efter btrim');
  UPDATE public.relation SET periode_raw = NULL WHERE id = r;
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'ejer', '   '),
    '22023', 'EJERFORHOLD_UAENDRET', 'uændret NULL = tom');
  UPDATE public.relation SET periode_raw = '1431-1500' WHERE id = r;
  -- 9: ingen afklaret konklusion; valgt påstand uden citation; med to citationer.
  r5 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1700', src, '1', '__f2_x__');
  UPDATE public.conclusion SET status = 'omstridt' WHERE target_type = 'relation' AND target_id = r5;
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r5, 'medejer', '1700'),
    '23514', 'EJERFORHOLD_KILDE_UKLAR', 'ingen afklaret konklusion');
  r6 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1710', src, '1', '__f2_y__');
  DELETE FROM public.citation WHERE assertion_id = (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type = 'relation' AND target_id = r6);
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r6, 'medejer', '1710'),
    '23514', 'EJERFORHOLD_KILDE_UKLAR', 'valgt påstand uden citation');
  r7 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1720', src, '1', '__f2_z__');
  INSERT INTO public.citation(assertion_id, source_id, side, citat_tekst)
    SELECT valgt_assertion_id, src, '2', '__f2_z2__' FROM public.conclusion WHERE target_type = 'relation' AND target_id = r7;
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r7, 'medejer', '1720'),
    '23514', 'EJERFORHOLD_KILDE_UKLAR', 'valgt påstand med to citationer');
  IF pg_temp.g471_evidens(r) IS DISTINCT FROM v_foer THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (b) afviste kald ændrede relationen';
  END IF;
  -- Intet af de afviste kald nåede til begin_change_set: en sekvens rulles ikke tilbage, så et forbrugt id ville vise sig her
  -- (tælling af change_set-rækker kan ikke, for de afviste kald kører i undertransaktioner, der rulles tilbage).
  IF coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set', 'id')::regclass), 0) <> v_seq THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (b) afviste kald åbnede et ændringssæt';
  END IF;

  -- ===== (c) Rolleskift: gæst og medlem kan ikke kalde; fanget ovenfor med rolle OG uid =====
  -- Tillad også at alle fem roller kan sættes og at året alene er en gyldig periode.
  v_rel2 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1800', src, '3', '__f2_alle__');
  FOREACH v_k IN ARRAY ARRAY['medejer','panthaver','forpagter','lejer','ejer'] LOOP
    PERFORM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', v_rel2, v_k, '1755–'));
    IF (SELECT rolle FROM public.relation WHERE id = v_rel2) IS DISTINCT FROM v_k THEN
      RAISE EXCEPTION 'GODSER_F2_T1: (c) rollen % blev ikke sat', v_k;
      END IF;
    PERFORM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', v_rel2, v_k, '–1643'));
  END LOOP;
  IF (SELECT periode_raw FROM public.relation WHERE id = v_rel2) IS DISTINCT FROM '–1643' THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (c) slutår-perioden blev ikke sat';
  END IF;
  PERFORM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', v_rel2, 'ejer', '1712–38'));
  IF (SELECT periode_raw FROM public.relation WHERE id = v_rel2) IS DISTINCT FROM '1712–38' THEN
    RAISE EXCEPTION 'GODSER_F2_T1: (c) bogens 2-cifrede slutår blev ikke bevaret';
  END IF;
END
$t1$;


-- ---------- 2. Konklusionen skal pege på en påstand, der hører til relationen ----------
DO $t2$
DECLARE src bigint; eg bigint; p bigint; r bigint; ra bigint; v_foer jsonb; v_andens bigint;
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__f2b_kilde__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2b_Gaard__', 'gård') RETURNING id INTO eg;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  r  := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1500-1510', src, '1', '__f2b_r__');
  ra := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1520-1530', src, '2', '__f2b_ra__');
  SELECT valgt_assertion_id INTO v_andens FROM public.conclusion WHERE target_type = 'relation' AND target_id = ra;
  -- Korrupt konklusion: r's konklusion vælger en påstand, der hører til en anden relation (med præcis én citation).
  UPDATE public.conclusion SET valgt_assertion_id = v_andens WHERE target_type = 'relation' AND target_id = r;
  v_foer := pg_temp.g471_evidens(r);
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_ret_ejerforhold(%s, %L, %L)', r, 'medejer', '1500'),
    '23514', 'EJERFORHOLD_KILDE_UKLAR', 'konklusion peger på en anden relations påstand');
  IF pg_temp.g471_evidens(r) IS DISTINCT FROM v_foer THEN
    RAISE EXCEPTION 'GODSER_F2_T2: korrupt konklusion: afvist kald ændrede relationen';
  END IF;
END
$t2$;

-- ---------- 3. red_nulstil_erhvervelsesmaade ----------
-- Påstande, konklusioner og citationer (uden relationsrækken selv) for en række relationer.
CREATE FUNCTION pg_temp.g471_evidens_alt(p_ids bigint[]) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object(
    'assertion',  (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.assertion a
                    WHERE a.target_type = 'relation' AND a.target_id = ANY(p_ids)),
    'conclusion', (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.conclusion c
                    WHERE c.target_type = 'relation' AND c.target_id = ANY(p_ids)),
    'citation',   (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.citation c
                    JOIN public.assertion a ON a.id = c.assertion_id
                   WHERE a.target_type = 'relation' AND a.target_id = ANY(p_ids)));
$f$;
DO $t3$
DECLARE
  src bigint; eg bigint; eg2 bigint; p bigint; r1 bigint; r2 bigint; r3 bigint; rg bigint; rn bigint;
  v_n int; v_cs bigint; v_cs2 bigint; v_sets bigint; v_kald bigint;
  v_a bigint; v_b bigint; v_c bigint; s0 jsonb; sa jsonb; sb jsonb;
  v_ret bigint; v_ev jsonb;
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__f2c_kilde__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2c_Gaard__', 'gård') RETURNING id INTO eg;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2c_Anden__', 'gård') RETURNING id INTO eg2;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2c_Greve__', 'grevskab');
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  r1 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1600-1610', src, '1', '__f2c_1__');
  r2 := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1620-1630', src, '2', '__f2c_2__');
  r3 := pg_temp.g471_ejerforhold(p, eg2, 'ejer', '1640-1650', src, '3', '__f2c_3__');
  UPDATE public.relation SET erhvervelsesmaade = 'født/arvet' WHERE id IN (r1, r2, r3);

  -- ===== (f) tre rækker nulstilles i ét sæt; andet kald ændrer intet og åbner intet sæt =====
  v_ev := pg_temp.g471_evidens_alt(ARRAY[r1, r2, r3]);
  SELECT id, cs INTO v_ret, v_cs FROM pg_temp.g471_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s,%s,%s]::bigint[])', r1, r2, r3, r1));
  IF v_ret <> 3 THEN RAISE EXCEPTION 'GODSER_F2_T3: (f) returnerede % (ventede 3; dubletid tælles én gang)', v_ret; END IF;
  IF v_cs IS NULL THEN RAISE EXCEPTION 'GODSER_F2_T3: (f) intet ændringssæt'; END IF;
  IF (SELECT count(*) FROM public.relation WHERE id IN (r1, r2, r3) AND erhvervelsesmaade IS NOT NULL) <> 0 THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (f) ikke alle er NULL';
  END IF;
  -- Ingen ny påstand, konklusion eller citation: kun relation.erhvervelsesmaade er ændret.
  IF pg_temp.g471_evidens_alt(ARRAY[r1, r2, r3]) IS DISTINCT FROM v_ev
     OR (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id IN (r1, r2, r3)) <> 3 THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (f) nulstillingen ændrede påstande, konklusioner eller citationer';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.id = v_cs AND cs.operation = 'red_nulstil_erhvervelsesmaade'
                  AND cs.subjekt_type IS NULL AND cs.subjekt_id IS NULL) THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (f) ændringssættet er forkert';
  END IF;
  IF (SELECT count(*) FROM public.change_event ce WHERE ce.change_set_id = v_cs) <> 3 THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (f) ventede 3 hændelser i sættet';
  END IF;
  SELECT count(*) INTO v_sets FROM public.change_set;
  SELECT id, cs INTO v_ret, v_cs2 FROM pg_temp.g471_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s,%s]::bigint[])', r1, r2, r3));
  IF v_ret <> 0 OR v_cs2 IS NOT NULL OR (SELECT count(*) FROM public.change_set) <> v_sets THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (f) andet kald gav % / sæt % / % nye sæt', v_ret, v_cs2, (SELECT count(*) FROM public.change_set) - v_sets;
  END IF;
  -- Blandet: kun den ene har en værdi → 1.
  UPDATE public.relation SET erhvervelsesmaade = 'købt' WHERE id = r2;
  SELECT id INTO v_ret FROM pg_temp.g471_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s,%s]::bigint[])', r1, r2, r3));
  IF v_ret <> 1 THEN RAISE EXCEPTION 'GODSER_F2_T3: (f) blandet gav %', v_ret; END IF;

  -- ===== (g) Review Focus 1: nulstil (A), ret to rækker (B, C); fortryd C, B, A uden force =====
  UPDATE public.relation SET erhvervelsesmaade = 'født/arvet' WHERE id IN (r1, r2, r3);
  s0 := jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3));
  SELECT cs INTO v_a FROM pg_temp.g471_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s,%s]::bigint[])', r1, r2, r3));
  sa := jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3));
  SELECT cs INTO v_b FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r1, 'panthaver', '1600'));
  sb := jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3));
  SELECT cs INTO v_c FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r2, 'medejer', '1620–'));
  IF v_a IS NULL OR v_b IS NULL OR v_c IS NULL OR v_a >= v_b OR v_b >= v_c THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (g) sæt % % %', v_a, v_b, v_c;
  END IF;
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_c));
  IF jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3)) IS DISTINCT FROM sb THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (g) fortryd af C gav ikke tilstanden efter B';
  END IF;
  IF (pg_temp.g471_evidens(r2)) IS DISTINCT FROM sa->1 THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (g) række 2 er ikke som efter A (% mod %)', pg_temp.g471_evidens(r2), sa->1;
  END IF;
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_b));
  IF jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3)) IS DISTINCT FROM sa THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (g) fortryd af B gav ikke tilstanden efter A';
  END IF;
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_a));
  IF jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3)) IS DISTINCT FROM s0 THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (g) fortryd af A gav ikke udgangspunktet (før %, efter %)', s0,
      jsonb_build_array(pg_temp.g471_evidens(r1), pg_temp.g471_evidens(r2), pg_temp.g471_evidens(r3));
  END IF;

  -- ===== (h) Fortryd af A før C afvises: rækkesættet rører den nulstillede række =====
  SELECT cs INTO v_a FROM pg_temp.g471_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s]::bigint[])', r1, r2));
  SELECT cs INTO v_c FROM pg_temp.g471_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', r1, 'lejer', '1601'));
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_a),
    'P0001', 'FEJL: nyere ændring rører relation/', 'fortryd af A før C');
  -- ... og rækkefølgen C, så A, lykkes.
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_c));
  PERFORM pg_temp.g471_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_a));
  IF (SELECT count(*) FROM public.relation WHERE id IN (r1, r2) AND erhvervelsesmaade = 'født/arvet') <> 2 THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (h) erhvervelsesmåden kom ikke tilbage';
  END IF;

  -- ===== (i) Afvisninger =====
  v_n := (SELECT count(*) FROM public.relation WHERE erhvervelsesmaade IS NOT NULL);
  v_kald := coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set', 'id')::regclass), 0);
  PERFORM pg_temp.g471_afvist_som('redaktion', 'SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[]::bigint[])',
    '22023', 'ERHVERV_ANTAL', 'tom liste');
  PERFORM pg_temp.g471_afvist_som('redaktion', 'SELECT public.red_nulstil_erhvervelsesmaade(NULL)',
    '22023', 'ERHVERV_ANTAL', 'NULL-liste');
  PERFORM pg_temp.g471_afvist_som('redaktion',
    'SELECT public.red_nulstil_erhvervelsesmaade(ARRAY(SELECT g FROM generate_series(1,2001) g)::bigint[])',
    '22023', 'ERHVERV_ANTAL', '2001 id''er');
  -- 2000 id'er (grænsen) er et gyldigt antal, men id'erne findes ikke → EJERFORHOLD_ROLLE, ikke ERHVERV_ANTAL.
  PERFORM pg_temp.g471_afvist_som('redaktion',
    'SELECT public.red_nulstil_erhvervelsesmaade(ARRAY(SELECT -g FROM generate_series(1,2000) g)::bigint[])',
    '23514', 'EJERFORHOLD_ROLLE', '2000 ukendte id''er');
  PERFORM pg_temp.g471_afvist_som('gaest', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s]::bigint[])', r1),
    '42501', NULL, 'anon');
  PERFORM pg_temp.g471_afvist_som('uden_profil', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s]::bigint[])', r1),
    'P0001', 'Kun redaktion', 'uden profil');
  PERFORM pg_temp.g471_afvist_som('medlem', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s]::bigint[])', r1),
    'P0001', 'Kun redaktion', 'medlem');
  -- Id'er, der ikke er person → gods med en gods-rolle: alt eller intet.
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,erhvervelsesmaade)
    VALUES ('estate',eg,'estate',(SELECT id FROM public.estate WHERE navn = '__f2c_Greve__'),'hører_under','1600','født/arvet')
    RETURNING id INTO rg;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,erhvervelsesmaade)
    VALUES ('person',p,'estate',eg,'forlenet','1600','født/arvet') RETURNING id INTO rn;
  v_n := v_n + 2;
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s]::bigint[])', r1, rg),
    '23514', 'EJERFORHOLD_ROLLE', 'gods → gods iblandet');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s,%s]::bigint[])', r1, rn),
    '23514', 'EJERFORHOLD_ROLLE', 'rolle uden for de fem iblandet');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s,-987650002]::bigint[])', r1),
    '23514', 'EJERFORHOLD_ROLLE', 'ukendt id iblandet');
  PERFORM pg_temp.g471_afvist_som('redaktion', format('SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[%s,NULL]::bigint[])', r1),
    '23514', 'EJERFORHOLD_ROLLE', 'NULL-element iblandet');
  IF (SELECT count(*) FROM public.relation WHERE erhvervelsesmaade IS NOT NULL) <> v_n THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (i) afviste kald ændrede erhvervelsesmåder';
  END IF;
  IF coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set', 'id')::regclass), 0) <> v_kald THEN
    RAISE EXCEPTION 'GODSER_F2_T3: (i) afviste kald åbnede et ændringssæt';
  END IF;
END
$t3$;

-- ---------- 4. Fase 1's sammenlæg tæller en lejer som ejerforhold ----------
DO $t4$
DECLARE f bigint; t bigint; p bigint; v_res jsonb; v_cs bigint;
BEGIN
  INSERT INTO public.estate(navn, slags) VALUES ('__f2d_fra__', 'gård') RETURNING id INTO f;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2d_til__', 'gård') RETURNING id INTO t;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',p,'estate',f,'lejer');
  v_cs := pg_temp.g471_som('redaktion',
    format('SELECT set_config(%L, public.red_sammenlaeg_estate(%s, %s)::text, true)', 'g471.res', f, t));
  v_res := current_setting('g471.res')::jsonb;
  IF v_cs IS NULL OR (v_res->>'flyttet_ejer')::int <> 1 OR (v_res->>'flyttet_afbildet')::int <> 0
     OR NOT EXISTS (SELECT 1 FROM public.relation WHERE subjekt_id = p AND objekt_type = 'estate' AND objekt_id = t AND rolle = 'lejer') THEN
    RAISE EXCEPTION 'GODSER_F2_T4: sammenlæg af et gods med en lejer gav % (ventede flyttet_ejer 1, flyttet_afbildet 0)', v_res;
  END IF;
END
$t4$;

-- ---------- 5. Verify-enhedens assert: relationens rolle og periode følger den valgte påstand ----------
-- Enheden hentes fra db-verify.sql (kør fra repo-roden) og køres som tekst; en direkte UPDATE af rollen (som en
-- ejer-rolle) skal få den til at fejle med den aftalte tekst.
\set unit `awk '$0=="-- BEGIN-VERIFY godser-fase2" {p=1} p{print} $0=="-- END-VERIFY godser-fase2" {p=0}' db-verify.sql`
CREATE FUNCTION pg_temp.g471_enhed(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    RETURN SQLERRM;
  END;
  RETURN NULL;
END
$f$;
SELECT set_config('g471.unit', :'unit', true) IS NOT NULL AS enhed_hentet \gset
DO $t5$
DECLARE
  unit text := current_setting('g471.unit'); src bigint; eg bigint; p bigint; r bigint; v_msg text; v_n0 bigint;
BEGIN
  IF unit NOT LIKE '-- BEGIN-VERIFY godser-fase2%' THEN RAISE EXCEPTION 'GODSER_F2_T5: verify-enheden blev ikke hentet'; END IF;
  -- Afsnit 1-3 efterlader med vilje relationer, der afviger fra deres påstand (hostile fixtures): tæl dem som basislinje.
  SELECT count(*) INTO v_n0 FROM public.relation r
    JOIN public.conclusion c ON c.target_type = 'relation' AND c.target_id = r.id AND c.status = 'afklaret'
    JOIN public.assertion a ON a.id = c.valgt_assertion_id
   WHERE r.subjekt_type = 'person' AND r.objekt_type = 'estate'
     AND (r.rolle IS DISTINCT FROM a.vaerdi_tekst OR r.periode_raw IS DISTINCT FROM a.date_raw);
  INSERT INTO public.source(slags, titel) VALUES ('bog', '__f2e_kilde__') RETURNING id INTO src;
  INSERT INTO public.estate(navn, slags) VALUES ('__f2e_gods__', 'gård') RETURNING id INTO eg;
  INSERT INTO public.person DEFAULT VALUES RETURNING id INTO p;
  r := pg_temp.g471_ejerforhold(p, eg, 'ejer', '1700-1720', src, '1', 'opdigtet citat');
  v_msg := pg_temp.g471_enhed(unit);
  IF v_msg IS DISTINCT FROM (CASE WHEN v_n0 = 0 THEN NULL::text
       ELSE format('VERIFY_FAILED: godser-fase2 — %s ejerforhold, hvor relationen ikke stemmer med den valgte påstand', v_n0) END) THEN
    RAISE EXCEPTION 'GODSER_F2_T5: et konsistent ejerforhold ændrede enhedens udfald (basislinje %): %', v_n0, v_msg;
  END IF;
  UPDATE public.relation SET rolle = 'lejer' WHERE id = r;
  v_msg := pg_temp.g471_enhed(unit);
  IF v_msg IS DISTINCT FROM format('VERIFY_FAILED: godser-fase2 — %s ejerforhold, hvor relationen ikke stemmer med den valgte påstand', v_n0 + 1) THEN
    RAISE EXCEPTION 'GODSER_F2_T5: rolle ≠ påstand gav ikke den ventede fejl: %', v_msg;
  END IF;
  UPDATE public.relation SET rolle = 'ejer', periode_raw = '1700-1721' WHERE id = r;
  v_msg := pg_temp.g471_enhed(unit);
  IF v_msg IS DISTINCT FROM format('VERIFY_FAILED: godser-fase2 — %s ejerforhold, hvor relationen ikke stemmer med den valgte påstand', v_n0 + 1) THEN
    RAISE EXCEPTION 'GODSER_F2_T5: periode ≠ påstand gav ikke den ventede fejl: %', v_msg;
  END IF;
END
$t5$;

-- NY AFSNIT TILFØJES HER (før OK-linjen).
ROLLBACK;
\echo OK test-godser-fase2
