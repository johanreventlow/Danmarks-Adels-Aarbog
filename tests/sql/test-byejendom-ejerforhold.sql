\set ON_ERROR_STOP on

-- Byejendom og ejerforhold med kilde (spec 2026-12-20): red_tilfoej_ejerforhold. Kør på en frisk base efter schema.sql,
-- db-rls.sql og db-migrations.sql. Alt rulles tilbage. Opdigtede kilder, personer og godser.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som p_kalder (rolle OG uid, som kalder-matrix) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.bye_som(p_kalder text, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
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

-- Kald p_expr (et udtryk, der giver et id) som redaktør; id'et lægges i bye.id, ændringssættets id returneres.
CREATE FUNCTION pg_temp.bye_kald(p_expr text) RETURNS bigint LANGUAGE plpgsql AS $f$
BEGIN
  RETURN pg_temp.bye_som('redaktion', format('SELECT set_config(%L, (%s)::text, true)', 'bye.id', p_expr));
END
$f$;

CREATE FUNCTION pg_temp.bye_id() RETURNS bigint LANGUAGE sql AS $f$ SELECT current_setting('bye.id')::bigint $f$;

-- Kræv en bestemt SQLSTATE og (valgfrit) en tekst forrest i fejlen, når p_sql køres som p_kalder.
CREATE FUNCTION pg_temp.bye_afvist(p_kalder text, p_sql text, p_state text, p_kode text, p_hvad text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    PERFORM pg_temp.bye_som(p_kalder, p_sql);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'BYEJENDOM_T: % som % blev ikke afvist med % % (fik %, %)', p_hvad, p_kalder, p_state, p_kode, v_state, v_msg;
  END IF;
  IF current_user <> session_user THEN
    RAISE EXCEPTION 'BYEJENDOM_T: rollen blev ikke nulstillet efter %', p_hvad;
  END IF;
END
$f$;

-- ---------- 1-4 + 8-9: skrivning, idempotens, afvisninger, tom periode ----------
DO $t1$
DECLARE
  src bigint := -39701; src2 bigint := -39702; p bigint; p2 bigint; e bigint; e_ikke bigint; e_fra bigint; e_til bigint;
  v_id bigint; v_id2 bigint; v_cs bigint; v_cs2 bigint; v_n bigint; v_antal_cs bigint; r record; v_txt text;
BEGIN
  INSERT INTO public.source(id, slags, titel, udgave, aar, sidekort) VALUES
    (src, 'DAA-udgave', 'Opdigtet årbog', 'DAA T1700', 1700, '[{"pdf_fra":40,"pdf_til":60,"trykt_fra":12}]'),
    (src2, 'bog', 'Opdigtet bog', NULL, NULL, NULL);
  INSERT INTO public.person(levende) VALUES (false) RETURNING id INTO p;
  INSERT INTO public.person(levende) VALUES (false) RETURNING id INTO p2;
  INSERT INTO public.estate(navn, slags) VALUES ('__bye_palaeet__', 'byejendom') RETURNING id INTO e;
  INSERT INTO public.estate(navn, slags) VALUES ('__bye_ikke__', 'ikke_gods') RETURNING id INTO e_ikke;
  INSERT INTO public.estate(navn, slags) VALUES ('__bye_fra__', NULL) RETURNING id INTO e_fra;
  INSERT INTO public.estate(navn, slags) VALUES ('__bye_til__', NULL) RETURNING id INTO e_til;

  -- (1) skriver relation + én påstand + én citation + konklusion; trykt side 12 er PDF-side 40.
  v_cs := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, %L, %L)', p, e, 'ejer', '1708-†', src, '12', 'Palæet, købt 1708'));
  v_id := pg_temp.bye_id();
  IF v_cs IS NULL THEN RAISE EXCEPTION 'BYEJENDOM_T1: intet ændringssæt'; END IF;
  SELECT * INTO r FROM public.relation WHERE id = v_id;
  IF r.subjekt_type <> 'person' OR r.subjekt_id <> p OR r.objekt_type <> 'estate' OR r.objekt_id <> e OR r.rolle <> 'ejer'
     OR r.periode_raw IS DISTINCT FROM '1708-†' THEN
    RAISE EXCEPTION 'BYEJENDOM_T1: relationen er forkert: %', to_jsonb(r);
  END IF;
  IF r.ejerperiode_start_min IS NULL OR r.ejerperiode_type IS NULL THEN
    RAISE EXCEPTION 'BYEJENDOM_T1: ejerperiode_* blev ikke udfyldt for »1708-†«: %', to_jsonb(r);
  END IF;
  SELECT count(*) INTO v_n FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id
     AND a.uforanderlig IS TRUE AND a.vaerdi_tekst = 'ejer' AND a.date_raw = '1708-†';
  IF v_n <> 1 OR (SELECT count(*) FROM public.assertion WHERE target_type = 'relation' AND target_id = v_id) <> 1 THEN
    RAISE EXCEPTION 'BYEJENDOM_T1: forventede præcis én uforanderlig påstand (fandt % passende)', v_n;
  END IF;
  SELECT c.* INTO r FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
   WHERE a.target_type = 'relation' AND a.target_id = v_id;
  IF NOT FOUND OR r.source_id <> src OR r.side IS DISTINCT FROM '40' OR r.kvalitet IS DISTINCT FROM 'primær'
     OR r.citat_tekst IS DISTINCT FROM 'Palæet, købt 1708' THEN
    RAISE EXCEPTION 'BYEJENDOM_T1: citationen er forkert: %', to_jsonb(r);
  END IF;
  IF (SELECT count(*) FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
       WHERE a.target_type = 'relation' AND a.target_id = v_id) <> 1 THEN
    RAISE EXCEPTION 'BYEJENDOM_T1: forventede én citation';
  END IF;
  SELECT count(*) INTO v_n FROM public.conclusion k JOIN public.assertion a ON a.id = k.valgt_assertion_id
   WHERE k.target_type = 'relation' AND k.target_id = v_id AND k.status = 'afklaret'
     AND k.blaastemplet_af = 'Redaktør (ejerforhold)' AND a.target_id = v_id;
  IF v_n <> 1 THEN RAISE EXCEPTION 'BYEJENDOM_T1: konklusionen er ikke afklaret og bundet til påstanden'; END IF;

  -- (9) ændringssættets tekst rummer kun id'er
  SELECT cs.summary, cs.operation, cs.subjekt_type, cs.subjekt_id INTO r FROM public.change_set cs WHERE cs.id = v_cs;
  IF r.operation <> 'red_tilfoej_ejerforhold' OR r.subjekt_type <> 'estate' OR r.subjekt_id <> e
     OR r.summary !~ '^Tilføjede ejerforhold ejer: person [0-9]+ → gods [0-9]+$' THEN
    RAISE EXCEPTION 'BYEJENDOM_T9: ændringssættet er forkert: %', to_jsonb(r);
  END IF;

  -- (2) samme kald igen: samme id, intet nyt ændringssæt
  SELECT count(*) INTO v_antal_cs FROM public.change_set WHERE operation = 'red_tilfoej_ejerforhold';
  v_cs2 := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, %L, %L)', p, e, 'ejer', '  1708-†  ', src, ' 12 ', 'Palæet, købt 1708'));
  IF pg_temp.bye_id() <> v_id OR v_cs2 IS NOT NULL
     OR (SELECT count(*) FROM public.change_set WHERE operation = 'red_tilfoej_ejerforhold') <> v_antal_cs THEN
    RAISE EXCEPTION 'BYEJENDOM_T2: gentaget kald gav id % (forventet %) eller et nyt ændringssæt (%)', pg_temp.bye_id(), v_id, v_cs2;
  END IF;
  -- en anden kildes udsagn om samme forhold er et nyt forhold
  v_cs2 := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, NULL, %L)', p, e, 'ejer', '1708-†', src2, 'Samme, anden bog'));
  IF pg_temp.bye_id() = v_id OR v_cs2 IS NULL THEN RAISE EXCEPTION 'BYEJENDOM_T2: en anden kilde skulle give et nyt forhold'; END IF;
  SELECT c.kvalitet INTO v_txt FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
   WHERE a.target_type = 'relation' AND a.target_id = pg_temp.bye_id();
  IF v_txt IS DISTINCT FROM 'sekundær' THEN RAISE EXCEPTION 'BYEJENDOM_T2: en anden bundet kilde skulle være sekundær (fik %)', v_txt; END IF;

  -- (4) periode NULL tilladt; tom periode '' er NULL og matcher et NULL-kald
  v_cs := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, NULL, %s, NULL, %L)', p2, e, 'forpagter', src, 'Forpagtet'));
  v_id2 := pg_temp.bye_id();
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = v_id2 AND periode_raw IS NULL AND ejerperiode_type IS NULL) THEN
    RAISE EXCEPTION 'BYEJENDOM_T4: et forhold uden periode skulle have periode_raw NULL';
  END IF;
  v_cs2 := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, NULL, %L)', p2, e, 'forpagter', '   ', src, 'Forpagtet'));
  IF pg_temp.bye_id() <> v_id2 OR v_cs2 IS NOT NULL THEN
    RAISE EXCEPTION 'BYEJENDOM_T4: tom periode skulle matche NULL-kaldet (id % mod %)', pg_temp.bye_id(), v_id2;
  END IF;

  -- (8) red_kopier_ejerforhold for samme person + gods + kilde returnerer det eksisterende id
  v_cs2 := pg_temp.bye_kald(format('public.red_kopier_ejerforhold(%s, %s, %L)', v_id, e, 'Palæet, købt 1708'));
  IF pg_temp.bye_id() <> v_id OR v_cs2 IS NOT NULL THEN
    RAISE EXCEPTION 'BYEJENDOM_T8: red_kopier_ejerforhold gav % (forventet %)', pg_temp.bye_id(), v_id;
  END IF;

  -- (7) den nye påstand er uforanderlig og kan ikke slettes
  PERFORM pg_temp.bye_afvist('redaktion',
    format('SELECT public.red_slet_oplysning(%s)', (SELECT a.id FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id)),
    'P0001', 'Kildepåstande', 'sletning af den nye påstand');

  -- (3) afvisninger
  SELECT count(*) INTO v_antal_cs FROM public.change_set WHERE operation = 'red_tilfoej_ejerforhold';
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', src, '12', ''),
    '22023', 'EJERFORHOLD_CITAT_TOMT', 'tomt citat');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', src, '12', '   '),
    '22023', 'EJERFORHOLD_CITAT_TOMT', 'blankt citat');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,NULL)', p, e, 'ejer', '1700', src, '12'),
    '22023', 'EJERFORHOLD_CITAT_TOMT', 'NULL-citat');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejermand', '1700', src, '12', 'x'),
    '23514', 'EJERFORHOLD_ROLLE', 'ukendt rolle');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,NULL,%L,%s,%L,%L)', p, e, '1700', src, '12', 'x'),
    '23514', 'EJERFORHOLD_ROLLE', 'rolle NULL');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1745-1712', src, '12', 'x'),
    '22023', 'EJERFORHOLD_PERIODE', 'omvendt periode');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', 'ca.', src, '12', 'x'),
    '22023', 'EJERFORHOLD_PERIODE', 'periode uden årstal');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e_ikke, 'ejer', '1700', src, '12', 'x'),
    '23514', 'ESTATE_IKKE_GODS', 'ikke_gods');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', -888888, e, 'ejer', '1700', src, '12', 'x'),
    'P0002', 'PERSON_FINDES_IKKE', 'ukendt person');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, -888888, 'ejer', '1700', src, '12', 'x'),
    'P0002', 'ESTATE_FINDES_IKKE', 'ukendt gods');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', -888888, '12', 'x'),
    '22023', 'KILDE_UKENDT', 'ukendt kilde');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,NULL,NULL,%L)', p, e, 'ejer', '1700', 'x'),
    '22023', 'KILDE_UKENDT', 'kilde NULL');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', src, '999', 'x'),
    '22023', 'KILDE_SIDE_UDEN_FOR_SIDEKORT', 'side uden for sidekort');
  -- sammenlagt gods afvises af relationsvagten
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('estate', e_fra, 'estate', e_til, 'sammenlagt_i');
  PERFORM pg_temp.bye_afvist('redaktion', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e_fra, 'ejer', '1700', src, '12', 'x'),
    '23514', 'ESTATE_ER_SAMMENLAGT', 'sammenlagt gods');
  -- ikke-redaktører
  PERFORM pg_temp.bye_afvist('gaest', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', src, '12', 'x'),
    '42501', NULL, 'anon');
  PERFORM pg_temp.bye_afvist('uden_profil', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', src, '12', 'x'),
    'P0001', 'Kun redaktion', 'authenticated uden profil');
  PERFORM pg_temp.bye_afvist('medlem', format('SELECT public.red_tilfoej_ejerforhold(%s,%s,%L,%L,%s,%L,%L)', p, e, 'ejer', '1700', src, '12', 'x'),
    'P0001', 'Kun redaktion', 'medlem');
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'red_tilfoej_ejerforhold') <> v_antal_cs THEN
    RAISE EXCEPTION 'BYEJENDOM_T3: et afvist kald efterlod et ændringssæt';
  END IF;
  IF EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type = 'person' AND subjekt_id = p AND objekt_id IN (e_ikke, e_fra)) THEN
    RAISE EXCEPTION 'BYEJENDOM_T3: et afvist kald efterlod en relation';
  END IF;
END
$t1$;

-- ---------- 5-6: fortryd ----------
DO $t5$
DECLARE
  src bigint := -39711; p bigint; e bigint; v_id bigint; v_cs bigint; v_cs_ret bigint; v_a bigint; r record; v_n bigint;
BEGIN
  INSERT INTO public.source(id, slags, titel) VALUES (src, 'bog', 'Opdigtet bog 2');
  INSERT INTO public.person(levende) VALUES (false) RETURNING id INTO p;
  INSERT INTO public.estate(navn, slags) VALUES ('__bye_fortryd__', 'byejendom') RETURNING id INTO e;

  -- (5) fortryd fjerner relation, påstand, citation og konklusion
  v_cs := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, NULL, %L)', p, e, 'ejer', '1708-1720', src, 'Ejer'));
  v_id := pg_temp.bye_id();
  SELECT a.id INTO v_a FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id;
  IF v_a IS NULL THEN RAISE EXCEPTION 'BYEJENDOM_T5: påstanden blev ikke oprettet, så citationstjekket ville være tomt'; END IF;
  PERFORM pg_temp.bye_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  IF EXISTS (SELECT 1 FROM public.relation WHERE id = v_id)
     OR EXISTS (SELECT 1 FROM public.assertion WHERE id = v_a OR (target_type = 'relation' AND target_id = v_id))
     OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = v_a)
     OR EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'relation' AND target_id = v_id) THEN
    RAISE EXCEPTION 'BYEJENDOM_T5: fortryd efterlod rækker';
  END IF;

  -- (6) red_ret_ejerforhold på det nye forhold; fortryd rettelsens sæt, så tilføjelsens sæt → intet tilbage
  v_cs := pg_temp.bye_kald(format('public.red_tilfoej_ejerforhold(%s, %s, %L, %L, %s, NULL, %L)', p, e, 'ejer', '1708-1720', src, 'Ejer'));
  v_id := pg_temp.bye_id();
  SELECT a.id INTO v_a FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id;
  IF v_a IS NULL THEN RAISE EXCEPTION 'BYEJENDOM_T6: påstanden blev ikke oprettet, så citationstjekket ville være tomt'; END IF;
  v_cs_ret := pg_temp.bye_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', v_id, 'medejer', '1708-1720'));
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = v_id AND rolle = 'medejer') THEN
    RAISE EXCEPTION 'BYEJENDOM_T6: red_ret_ejerforhold rettede ikke rollen';
  END IF;
  PERFORM pg_temp.bye_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs_ret));
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = v_id AND rolle = 'ejer') THEN
    RAISE EXCEPTION 'BYEJENDOM_T6: fortryd af rettelsen genskabte ikke rollen';
  END IF;
  PERFORM pg_temp.bye_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  SELECT count(*) INTO v_n FROM public.relation WHERE id = v_id;
  IF v_n <> 0 OR EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = v_id)
     OR EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'relation' AND target_id = v_id)
     OR EXISTS (SELECT 1 FROM public.assertion WHERE id = v_a)
     OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = v_a) THEN
    RAISE EXCEPTION 'BYEJENDOM_T6: der er rester efter fortryd af begge sæt';
  END IF;
END
$t5$;

ROLLBACK;
\echo OK test-byejendom-ejerforhold
