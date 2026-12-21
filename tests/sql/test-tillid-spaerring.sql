\set ON_ERROR_STOP on
SET search_path = public, extensions;

-- Redaktionens tillid, etape 1 (#552, spec 2026-12-20 afsnit 3 og 3b, decisions 2026-12-20): bogens udsagn kan ikke
-- slettes, men et ejerforhold, som redaktionen selv har tilføjet med red_tilfoej_ejerforhold, kan trækkes tilbage.
-- red_slet_relation afviser med RELATION_BOGENS_UDSAGN (23514), når relationen går fra en person til en organisation, et
-- gods eller en historisk begivenhed, eller fra et gods til et gods, og private.relation_oprindelse svarer 'bog'.
-- Oprindelsen udledes af change_event: en uforanderlig påstand er redaktionens, når ét sæt med operationen
-- red_tilfoej_ejerforhold rummer (1) påstandens INSERT, (2) relationens INSERT og (3) INSERT af relationens konklusion med
-- blaastemplet_af 'Redaktør (ejerforhold)'. Alt andet er bogens.
-- Kør fra repo-roden på en base bygget af schema.sql, db-migrations.sql og db-rls.sql, med dblink i extensions (som
-- run-db-verify-disposable.sql). Første del rulles tilbage; samtidighedsdelen til sidst committer sine fixturer gennem en
-- tredje forbindelse (dblink-sessionerne kan ikke se ucommittede rækker) og fjerner dem igen, også ved fejl. Opdigtede
-- data (negative id'er, »Eksempel«-navne). Kun lokalt/CI.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som redaktør (rolle OG uid, som kalder-matrix) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.ts_som(p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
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

-- Kald p_expr (et udtryk, der giver et bigint) som redaktør; returnér værdien og ændringssættets id.
CREATE FUNCTION pg_temp.ts_kald(p_expr text, OUT id bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  cs := pg_temp.ts_som(format('SELECT set_config(%L, (%s)::text, true)', 'ts.id', p_expr));
  id := nullif(current_setting('ts.id'), '')::bigint;
END
$f$;

-- Kræv SQLSTATE p_state og p_tekst i fejlen, når p_sql køres som redaktør; intet ændringssæt må stå tilbage.
CREATE FUNCTION pg_temp.ts_afvist(p_sql text, p_state text, p_tekst text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_foer bigint; v_efter bigint;
BEGIN
  SELECT count(*) INTO v_foer FROM public.change_set;
  BEGIN
    PERFORM pg_temp.ts_som(p_sql);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR strpos(v_msg, p_tekst) = 0 THEN
    RAISE EXCEPTION 'TILLID_SPAERRING: % blev ikke afvist med % »%« (fik %, %)', p_hvad, p_state, p_tekst, v_state, v_msg;
  END IF;
  SELECT count(*) INTO v_efter FROM public.change_set;
  IF v_efter <> v_foer THEN
    RAISE EXCEPTION 'TILLID_SPAERRING: % efterlod % nye ændringssæt', p_hvad, v_efter - v_foer;
  END IF;
  IF current_user <> session_user THEN
    RAISE EXCEPTION 'TILLID_SPAERRING: rollen blev ikke nulstillet efter %', p_hvad;
  END IF;
END
$f$;

CREATE FUNCTION pg_temp.ts_spaerret(p_rel bigint, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.ts_afvist(format('SELECT public.red_slet_relation(%s)', p_rel), '23514',
    'RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.', p_hvad);
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = p_rel) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING: % — relation % er væk efter afvisningen', p_hvad, p_rel;
  END IF;
END
$f$;

CREATE FUNCTION pg_temp.ts_oprindelse(p_rel bigint, p_forventet text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF private.relation_oprindelse(p_rel) IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TILLID_SPAERRING: % — relation % har oprindelsen %, forventede %',
      p_hvad, p_rel, private.relation_oprindelse(p_rel), p_forventet;
  END IF;
END
$f$;

-- Bogens udsagn, som importen skriver det: relation, én uforanderlig påstand (kolonnens default), én afklaret konklusion og
-- én citation, alt uden ændringssæt. p_stempel er konklusionens blaastemplet_af.
CREATE FUNCTION pg_temp.ts_bog(p_st text, p_sid bigint, p_ot text, p_oid bigint, p_rolle text, p_stempel text DEFAULT 'Import')
RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_rel bigint; v_ass bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES (p_st, p_sid, p_ot, p_oid, p_rolle) RETURNING id INTO v_rel;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', v_rel, p_rolle) RETURNING id INTO v_ass;
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('relation', v_rel, v_ass, 'afklaret', p_stempel, current_date);
  INSERT INTO public.citation(assertion_id, source_id, side, citat_tekst, kvalitet) VALUES (v_ass, -55341, '7', NULL, 'primær');
  RETURN v_rel;
END
$f$;

-- Redaktionens ejerforhold (red_tilfoej_ejerforhold) person -55301 → p_estate; returnér relationen og sættet.
CREATE FUNCTION pg_temp.ts_tilfoej(p_estate bigint, p_periode text, OUT id bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  SELECT k.id, k.cs INTO id, cs FROM pg_temp.ts_kald(format(
    'public.red_tilfoej_ejerforhold(-55301, %s, %L, %L, -55341, NULL, %L)', p_estate, 'ejer', p_periode,
    'Eksempelgård, købt ' || p_periode)) k;
  IF id IS NULL OR cs IS NULL THEN
    RAISE EXCEPTION 'TILLID_SPAERRING: red_tilfoej_ejerforhold til gods % gav ingen relation eller intet sæt', p_estate;
  END IF;
END
$f$;

CREATE FUNCTION pg_temp.ts_evidens(p_rel bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT format('%s/%s/%s/%s',
    (SELECT count(*) FROM public.relation WHERE id = p_rel),
    (SELECT count(*) FROM public.assertion WHERE target_type = 'relation' AND target_id = p_rel),
    (SELECT count(*) FROM public.conclusion WHERE target_type = 'relation' AND target_id = p_rel),
    (SELECT count(*) FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
      WHERE a.target_type = 'relation' AND a.target_id = p_rel));
$f$;

-- Fixturer: en person, godser, en organisation, en historisk begivenhed og en opdigtet kilde.
INSERT INTO public.source(id, slags, titel) VALUES (-55341, 'bog', 'Eksempelkilden');
INSERT INTO public.person(id, levende) VALUES (-55301, false), (-55302, false);
INSERT INTO public.organisation(id, navn, slags) VALUES (-55321, 'Eksempelorden', 'ridderorden');
INSERT INTO public.historical_event(id, navn) VALUES (-55331, 'Eksempelslaget');
INSERT INTO public.estate(id, navn, slags)
  SELECT -55310 - g, 'Eksempelgård ' || g, 'gård' FROM generate_series(1, 30) g;
INSERT INTO public.estate(id, navn, slags) VALUES (-55363, 'Eksempeltoft', 'gård'), (-55364, 'Eksempelkær', 'gård');
INSERT INTO public.estate(id, navn, slags) VALUES (-55361, 'Eksempelgrevskabet', 'grevskab'), (-55362, 'Eksempelbaroniet', 'baroni');

-- ---------- bog_afvises: importerede udsagn i de fire retninger kan ikke slettes ----------
DO $bog_afvises$
DECLARE r bigint; v_spor text;
BEGIN
  FOR r IN SELECT x FROM (VALUES
      (pg_temp.ts_bog('person', -55301, 'estate', -55311, 'ejer')),
      (pg_temp.ts_bog('person', -55301, 'organisation', -55321, 'medlem')),
      (pg_temp.ts_bog('person', -55301, 'historical_event', -55331, 'deltog')),
      (pg_temp.ts_bog('estate', -55312, 'estate', -55361, 'hører_under'))) v(x) LOOP
    PERFORM pg_temp.ts_oprindelse(r, 'bog', 'bog_afvises');
    v_spor := pg_temp.ts_evidens(r);
    PERFORM pg_temp.ts_spaerret(r, format('bog_afvises (relation %s)', r));
    IF pg_temp.ts_evidens(r) IS DISTINCT FROM '1/1/1/1' OR v_spor <> '1/1/1/1' THEN
      RAISE EXCEPTION 'TILLID_SPAERRING bog_afvises: relation % har evidensen % efter afvisningen', r, pg_temp.ts_evidens(r);
    END IF;
  END LOOP;
END
$bog_afvises$;

-- ---------- redaktionens_kan_traekkes_tilbage: tilføj, træk tilbage, fortryd, stadig redaktionens, træk tilbage igen ----------
DO $redaktionens_kan_traekkes_tilbage$
DECLARE r bigint; v_cs bigint; v_slet bigint;
BEGIN
  SELECT t.id, t.cs INTO r, v_cs FROM pg_temp.ts_tilfoej(-55313, '1700-1710') t;
  PERFORM pg_temp.ts_oprindelse(r, 'redaktion', 'redaktionens_kan_traekkes_tilbage før');
  v_slet := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  IF v_slet IS NULL OR pg_temp.ts_evidens(r) <> '0/0/0/0' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING redaktionens_kan_traekkes_tilbage: sletningen gav sæt % og evidensen %', v_slet, pg_temp.ts_evidens(r);
  END IF;
  PERFORM pg_temp.ts_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_slet, 'divergenser'));
  IF current_setting('ts.id') <> '0' OR pg_temp.ts_evidens(r) <> '1/1/1/1' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING redaktionens_kan_traekkes_tilbage: fortryd gav % divergenser og evidensen %',
      current_setting('ts.id'), pg_temp.ts_evidens(r);
  END IF;
  PERFORM pg_temp.ts_oprindelse(r, 'redaktion', 'redaktionens_kan_traekkes_tilbage efter fortryd');
  v_slet := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  IF v_slet IS NULL OR pg_temp.ts_evidens(r) <> '0/0/0/0' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING redaktionens_kan_traekkes_tilbage: anden sletning gav sæt % og evidensen %', v_slet, pg_temp.ts_evidens(r);
  END IF;
END
$redaktionens_kan_traekkes_tilbage$;

-- ---------- kendt_rest_dublet: træk tilbage, tilføj igen, fortryd tilbagetrækningen → to ens ejerforhold ----------
DO $kendt_rest_dublet$
DECLARE r bigint; r2 bigint; v_cs bigint; v_slet bigint; v_n int;
BEGIN
  SELECT t.id INTO r FROM pg_temp.ts_tilfoej(-55314, '1720-1730') t;
  v_slet := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  SELECT t.id INTO r2 FROM pg_temp.ts_tilfoej(-55314, '1720-1730') t;
  IF r2 = r THEN RAISE EXCEPTION 'TILLID_SPAERRING kendt_rest_dublet: den nye tilføjelse fik samme id %', r; END IF;
  PERFORM pg_temp.ts_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_slet, 'divergenser'));
  SELECT count(*) INTO v_n FROM public.relation
   WHERE subjekt_type = 'person' AND subjekt_id = -55301 AND objekt_type = 'estate' AND objekt_id = -55314
     AND rolle = 'ejer' AND periode_raw = '1720-1730';
  IF v_n <> 2 THEN RAISE EXCEPTION 'TILLID_SPAERRING kendt_rest_dublet: % ens ejerforhold, forventede 2', v_n; END IF;
  PERFORM pg_temp.ts_oprindelse(r, 'redaktion', 'kendt_rest_dublet (det genskabte)');
  PERFORM pg_temp.ts_oprindelse(r2, 'redaktion', 'kendt_rest_dublet (det nye)');
END
$kendt_rest_dublet$;

-- ---------- kopi_og_hoerer_under_er_bog: red_kopier_ejerforhold og red_hoerer_under gengiver bogen ----------
DO $kopi_og_hoerer_under_er_bog$
DECLARE rb bigint; rk bigint; rh bigint;
BEGIN
  rb := pg_temp.ts_bog('person', -55301, 'estate', -55315, 'ejer');
  SELECT k.id INTO rk FROM pg_temp.ts_kald(format('public.red_kopier_ejerforhold(%s, %s, %L)', rb, -55316,
    'Eksempelgård og Eksempelmark')) k;
  PERFORM pg_temp.ts_oprindelse(rk, 'bog', 'kopi_og_hoerer_under_er_bog (kopien)');
  PERFORM pg_temp.ts_spaerret(rk, 'kopi_og_hoerer_under_er_bog (kopien)');
  SELECT k.id INTO rh FROM pg_temp.ts_kald(format('public.red_hoerer_under(%s, %s, %L, %s, %L)', -55317, -55361,
    '1700-1750', -55341, 'under Eksempelgrevskabet')) k;
  PERFORM pg_temp.ts_oprindelse(rh, 'bog', 'kopi_og_hoerer_under_er_bog (hører under)');
  PERFORM pg_temp.ts_spaerret(rh, 'kopi_og_hoerer_under_er_bog (hører under)');
END
$kopi_og_hoerer_under_er_bog$;

-- ---------- kopi_i_genbrugt_saet_er_bog: en kopi i et genbrugt red_tilfoej_ejerforhold-sæt forbliver bogens (krav 3) ----------
DO $kopi_i_genbrugt_saet_er_bog$
DECLARE rb bigint; r1 bigint; r2 bigint; v_cs bigint;
BEGIN
  rb := pg_temp.ts_bog('person', -55301, 'estate', -55318, 'ejer');
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  r1 := public.red_tilfoej_ejerforhold(-55301, -55319, 'ejer', '1730-1740', -55341, NULL, 'Eksempelgård, købt 1730');
  r2 := public.red_kopier_ejerforhold(rb, -55320, 'Eksempelgård og Eksempelholm');
  RESET ROLE;
  v_cs := nullif(current_setting('app.change_set_id', true), '')::bigint;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  -- Forudsætningen: kopiens relation og påstand står i sættet fra red_tilfoej_ejerforhold, men dens konklusion bærer
  -- godsoprydningens stempel; kun krav 3 skiller den fra redaktionens egen.
  IF (SELECT operation FROM public.change_set WHERE id = v_cs) IS DISTINCT FROM 'red_tilfoej_ejerforhold'
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'relation' AND op = 'INSERT'
                     AND row_pk = jsonb_build_object('id', r2))
     OR NOT EXISTS (SELECT 1 FROM public.change_event ce JOIN public.assertion a ON ce.row_pk = jsonb_build_object('id', a.id)
                     WHERE ce.change_set_id = v_cs AND ce.tabel = 'assertion' AND ce.op = 'INSERT'
                       AND a.target_type = 'relation' AND a.target_id = r2)
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'conclusion' AND op = 'INSERT'
                     AND efter->>'target_id' = r2::text AND efter->>'blaastemplet_af' = 'Redaktør (godsoprydning)') THEN
    RAISE EXCEPTION 'TILLID_SPAERRING kopi_i_genbrugt_saet_er_bog: kopien % står ikke i det genbrugte sæt %', r2, v_cs;
  END IF;
  PERFORM pg_temp.ts_oprindelse(r1, 'redaktion', 'kopi_i_genbrugt_saet_er_bog (R1)');
  PERFORM pg_temp.ts_oprindelse(r2, 'bog', 'kopi_i_genbrugt_saet_er_bog (R2)');
  PERFORM pg_temp.ts_spaerret(r2, 'kopi_i_genbrugt_saet_er_bog (R2)');
END
$kopi_i_genbrugt_saet_er_bog$;

-- ---------- genbrugt_saet_er_bog: en bogpåstand indsat i et genbrugt sæt gør relationen til bogens (krav 2) ----------
DO $genbrugt_saet_er_bog$
DECLARE r0 bigint; r1 bigint; a0 bigint; v_cs bigint;
BEGIN
  SELECT k.id INTO r0 FROM pg_temp.ts_kald('public.red_tilfoej_relation(-55301, ''estate'', -55321, ''ejer'', NULL)') k;
  PERFORM pg_temp.ts_oprindelse(r0, 'ingen', 'genbrugt_saet_er_bog før');
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  r1 := public.red_tilfoej_ejerforhold(-55301, -55322, 'ejer', '1740-1750', -55341, NULL, 'Eksempelgård, købt 1740');
  RESET ROLE;
  -- Påstanden og en konklusion med redaktionens stempel logges i det genbrugte sæt; kun krav 2 (relationens INSERT i
  -- samme sæt) skiller den fra redaktionens egen.
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r0, 'ejer') RETURNING id INTO a0;
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('relation', r0, a0, 'afklaret', 'Redaktør (ejerforhold)', current_date);
  v_cs := nullif(current_setting('app.change_set_id', true), '')::bigint;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (SELECT operation FROM public.change_set WHERE id = v_cs) IS DISTINCT FROM 'red_tilfoej_ejerforhold'
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'assertion' AND op = 'INSERT'
                     AND row_pk = jsonb_build_object('id', a0))
     OR NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'conclusion' AND op = 'INSERT'
                     AND efter->>'target_id' = r0::text AND efter->>'blaastemplet_af' = 'Redaktør (ejerforhold)')
     OR EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'relation'
                 AND row_pk = jsonb_build_object('id', r0)) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING genbrugt_saet_er_bog: påstanden % og konklusionen står ikke alene i det genbrugte sæt %', a0, v_cs;
  END IF;
  PERFORM pg_temp.ts_oprindelse(r1, 'redaktion', 'genbrugt_saet_er_bog (den nye)');
  PERFORM pg_temp.ts_oprindelse(r0, 'bog', 'genbrugt_saet_er_bog (den første)');
  PERFORM pg_temp.ts_spaerret(r0, 'genbrugt_saet_er_bog');
END
$genbrugt_saet_er_bog$;

-- ---------- importeret_paastand_goer_bog: en importeret påstand på redaktionens relation gør den til bogens ----------
DO $importeret_paastand_goer_bog$
DECLARE r bigint;
BEGIN
  SELECT t.id INTO r FROM pg_temp.ts_tilfoej(-55323, '1750-1760') t;
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'ejer');
  PERFORM pg_temp.ts_oprindelse(r, 'bog', 'importeret_paastand_goer_bog');
  PERFORM pg_temp.ts_spaerret(r, 'importeret_paastand_goer_bog');
END
$importeret_paastand_goer_bog$;

-- ---------- uden_logget_oprettelse_er_bog: uden logget oprettelse er det bogens, også med redaktionens stempel ----------
DO $uden_logget_oprettelse_er_bog$
DECLARE r bigint;
BEGIN
  r := pg_temp.ts_bog('person', -55301, 'estate', -55324, 'ejer', 'Redaktør (ejerforhold)');
  PERFORM pg_temp.ts_oprindelse(r, 'bog', 'uden_logget_oprettelse_er_bog');
  PERFORM pg_temp.ts_spaerret(r, 'uden_logget_oprettelse_er_bog');
END
$uden_logget_oprettelse_er_bog$;

-- ---------- syvb_paastand_er_bog: relation og påstand fra et 7b-sæt (operationen import_skriv) er bogens ----------
DO $syvb_paastand_er_bog$
DECLARE r bigint; a bigint; v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('import_skriv', 'Eksempel: 7b-skrivning');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('person', -55301, 'estate', -55325, 'ejer') RETURNING id INTO r;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'ejer') RETURNING id INTO a;
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('relation', r, a, 'afklaret', 'Redaktør (ejerforhold)', current_date);
  PERFORM set_config('app.change_set_id', '', true);
  IF (SELECT count(*) FROM public.change_event WHERE change_set_id = v_cs AND op = 'INSERT'
        AND ((tabel = 'relation' AND row_pk = jsonb_build_object('id', r))
          OR (tabel = 'assertion' AND row_pk = jsonb_build_object('id', a)))) <> 2 THEN
    RAISE EXCEPTION 'TILLID_SPAERRING syvb_paastand_er_bog: relationens og påstandens INSERT står ikke i 7b-sættet %', v_cs;
  END IF;
  PERFORM pg_temp.ts_oprindelse(r, 'bog', 'syvb_paastand_er_bog');
  PERFORM pg_temp.ts_spaerret(r, 'syvb_paastand_er_bog');
END
$syvb_paastand_er_bog$;

-- ---------- foranderlig_paastand_taeller_ikke: uforanderlig=false tæller ikke; en rettelse ændrer ikke oprindelsen ----------
DO $foranderlig_paastand_taeller_ikke$
DECLARE r bigint; ra bigint; v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('person', -55301, 'estate', -55326, 'ejer') RETURNING id INTO r;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst, uforanderlig) VALUES ('relation', r, 'ejer', false);
  PERFORM pg_temp.ts_oprindelse(r, 'ingen', 'foranderlig_paastand_taeller_ikke');
  v_cs := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  IF v_cs IS NULL OR EXISTS (SELECT 1 FROM public.relation WHERE id = r) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING foranderlig_paastand_taeller_ikke: relation % blev ikke slettet', r;
  END IF;
  SELECT t.id INTO ra FROM pg_temp.ts_tilfoej(-55327, '1760-1770') t;
  PERFORM pg_temp.ts_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', ra, 'medejer', '1760-1770'));
  IF NOT EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = ra AND uforanderlig = false) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING foranderlig_paastand_taeller_ikke: rettelsen gav ingen foranderlig påstand';
  END IF;
  PERFORM pg_temp.ts_oprindelse(ra, 'redaktion', 'foranderlig_paastand_taeller_ikke (efter red_ret_ejerforhold)');
END
$foranderlig_paastand_taeller_ikke$;

-- ---------- kopi_af_rettet_er_ingen: kopien arver rettelsens foranderlige påstand og har ingen uforanderlig (decisions
-- 2026-12-20): 'ingen', så den kan slettes og sletningen fortrydes; bogens eget forhold er stadig spærret ----------
DO $kopi_af_rettet_er_ingen$
DECLARE rb bigint; rk bigint; v_slet bigint;
BEGIN
  rb := pg_temp.ts_bog('person', -55301, 'estate', -55363, 'ejer');
  PERFORM pg_temp.ts_kald(format('public.red_ret_ejerforhold(%s, %L, %L)', rb, 'medejer', '1765-1775'));
  PERFORM pg_temp.ts_oprindelse(rb, 'bog', 'kopi_af_rettet_er_ingen (det rettede)');
  SELECT k.id INTO rk FROM pg_temp.ts_kald(format('public.red_kopier_ejerforhold(%s, %s, %L)', rb, -55364,
    'Eksempeltoft og Eksempelkær')) k;
  IF rk IS NULL OR rk = rb OR pg_temp.ts_evidens(rk) <> '1/1/1/1'
     OR (SELECT uforanderlig FROM public.assertion WHERE target_type = 'relation' AND target_id = rk) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'TILLID_SPAERRING kopi_af_rettet_er_ingen: kopien % har evidensen % eller en uforanderlig påstand', rk, pg_temp.ts_evidens(rk);
  END IF;
  PERFORM pg_temp.ts_oprindelse(rk, 'ingen', 'kopi_af_rettet_er_ingen (kopien)');
  v_slet := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', rk));
  IF v_slet IS NULL OR pg_temp.ts_evidens(rk) <> '0/0/0/0' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING kopi_af_rettet_er_ingen: sletningen gav sæt % og evidensen %', v_slet, pg_temp.ts_evidens(rk);
  END IF;
  PERFORM pg_temp.ts_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_slet, 'divergenser'));
  IF current_setting('ts.id') <> '0' OR pg_temp.ts_evidens(rk) <> '1/1/1/1' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING kopi_af_rettet_er_ingen: fortryd gav % divergenser og evidensen %', current_setting('ts.id'), pg_temp.ts_evidens(rk);
  END IF;
  PERFORM pg_temp.ts_oprindelse(rk, 'ingen', 'kopi_af_rettet_er_ingen (efter fortryd)');
  PERFORM pg_temp.ts_spaerret(rb, 'kopi_af_rettet_er_ingen (det rettede)');
END
$kopi_af_rettet_er_ingen$;

-- ---------- ikke_ramt: billeder, samme person, tilføjelser uden påstand og ukendte id'er slettes som før ----------
DO $ikke_ramt$
DECLARE md bigint; r bigint; v_cs bigint; v_foer bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.media(slags, titel) VALUES ('portræt', 'Eksempelportræt') RETURNING id INTO md;
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('person', -55301, 'media', md, 'afbildet') RETURNING id INTO r;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'afbildet');
  v_cs := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  IF v_cs IS NULL OR EXISTS (SELECT 1 FROM public.relation WHERE id = r) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING ikke_ramt: billedkoblingen % blev ikke slettet', r;
  END IF;

  SELECT k.id INTO r FROM pg_temp.ts_kald('public.red_samme_som(-55302, -55301)') k;
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = r AND rolle = 'samme_som')
     OR NOT EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = r AND uforanderlig IS NOT FALSE) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING ikke_ramt: red_samme_som gav ingen samme_som med uforanderlig påstand (%)', r;
  END IF;
  v_cs := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  IF v_cs IS NULL OR EXISTS (SELECT 1 FROM public.relation WHERE id = r) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING ikke_ramt: samme_som % blev ikke slettet', r;
  END IF;

  SELECT k.id INTO r FROM pg_temp.ts_kald('public.red_tilfoej_relation(-55301, ''estate'', -55328, ''ejer'', NULL)') k;
  PERFORM pg_temp.ts_oprindelse(r, 'ingen', 'ikke_ramt (uden påstand)');
  v_cs := pg_temp.ts_som(format('SELECT public.red_slet_relation(%s)', r));
  IF v_cs IS NULL OR EXISTS (SELECT 1 FROM public.relation WHERE id = r) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING ikke_ramt: tilføjelsen uden påstand % blev ikke slettet', r;
  END IF;

  PERFORM pg_temp.ts_oprindelse(-999999, 'ingen', 'ikke_ramt (ukendt id)');
  SELECT count(*) INTO v_foer FROM public.relation;
  PERFORM pg_temp.ts_som('SELECT public.red_slet_relation(-999999)');
  IF (SELECT count(*) FROM public.relation) <> v_foer THEN
    RAISE EXCEPTION 'TILLID_SPAERRING ikke_ramt: sletningen af et ukendt id ændrede relationerne';
  END IF;
END
$ikke_ramt$;

-- ---------- invariant_1_uaendret: redaktionens påstand kan stadig ikke slettes alene ----------
DO $invariant_1_uaendret$
DECLARE r bigint; a bigint;
BEGIN
  SELECT t.id INTO r FROM pg_temp.ts_tilfoej(-55329, '1770-1780') t;
  SELECT id INTO STRICT a FROM public.assertion WHERE target_type = 'relation' AND target_id = r;
  PERFORM pg_temp.ts_afvist(format('SELECT public.red_slet_oplysning(%s)', a), 'P0001', 'Kildepåstande slettes ikke',
    'invariant_1_uaendret');
  IF pg_temp.ts_evidens(r) <> '1/1/1/1' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING invariant_1_uaendret: evidensen er % efter afvisningen', pg_temp.ts_evidens(r);
  END IF;
END
$invariant_1_uaendret$;

-- ---------- oprettelse_kan_fortrydes: en kopis og en tilføjelses oprettelse fortrydes helt ----------
DO $oprettelse_kan_fortrydes$
DECLARE rb bigint; rk bigint; v_cs bigint; v_kilde_cit bigint; r bigint;
BEGIN
  -- (a) Kopien er bogens og kan ikke slettes, men dens oprettelse kan fortrydes. Kildecitationens citat_tekst er NULL før
  -- kopien, så kopien skriver den, og fortrydelsen sætter den tilbage.
  rb := pg_temp.ts_bog('person', -55301, 'estate', -55330, 'ejer');
  SELECT c.id INTO STRICT v_kilde_cit FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
   WHERE a.target_type = 'relation' AND a.target_id = rb AND c.citat_tekst IS NULL;
  SELECT k.id, k.cs INTO rk, v_cs FROM pg_temp.ts_kald(format('public.red_kopier_ejerforhold(%s, %s, %L)', rb, -55331,
    'Eksempelgård og Eksempelvang')) k;
  PERFORM pg_temp.ts_oprindelse(rk, 'bog', 'oprettelse_kan_fortrydes (a)');
  PERFORM pg_temp.ts_spaerret(rk, 'oprettelse_kan_fortrydes (a)');
  IF (SELECT citat_tekst FROM public.citation WHERE id = v_kilde_cit) IS DISTINCT FROM 'Eksempelgård og Eksempelvang' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING oprettelse_kan_fortrydes: kopien skrev ikke kildens citat_tekst';
  END IF;
  PERFORM pg_temp.ts_kald(format('(public.red_fortryd_change_set(%s, false)->>%L)::bigint', v_cs, 'divergenser'));
  IF current_setting('ts.id') <> '0' OR pg_temp.ts_evidens(rk) <> '0/0/0/0'
     OR (SELECT citat_tekst FROM public.citation WHERE id = v_kilde_cit) IS NOT NULL
     OR pg_temp.ts_evidens(rb) <> '1/1/1/1' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING oprettelse_kan_fortrydes (a): divergenser %, kopien %, kilden %, kildens citat %',
      current_setting('ts.id'), pg_temp.ts_evidens(rk), pg_temp.ts_evidens(rb),
      (SELECT citat_tekst FROM public.citation WHERE id = v_kilde_cit);
  END IF;
  -- (b) Redaktionens tilføjelse uden senere påstande fortrydes med al sin evidens.
  SELECT t.id, t.cs INTO r, v_cs FROM pg_temp.ts_tilfoej(-55332, '1780-1790') t;
  PERFORM pg_temp.ts_kald(format('(public.red_fortryd_change_set(%s, false)->>%L)::bigint', v_cs, 'divergenser'));
  IF current_setting('ts.id') <> '0' OR pg_temp.ts_evidens(r) <> '0/0/0/0' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING oprettelse_kan_fortrydes (b): divergenser %, evidensen %', current_setting('ts.id'), pg_temp.ts_evidens(r);
  END IF;
END
$oprettelse_kan_fortrydes$;

-- ---------- oprettelse_med_bogpaastand_fortrydes_ikke: en senere bogpåstand spærrer fortrydelsen af oprettelsen ----------
-- Fortrydelsen sletter kun sættets egne rækker; bogpåstanden står ikke i sættet, så guard_relation_evidence_delete afviser
-- sletningen af relationen. red_fortryd_change_set ændres ikke (md5-pin).
DO $oprettelse_med_bogpaastand_fortrydes_ikke$
DECLARE r bigint; v_cs bigint; a bigint; f boolean;
BEGIN
  SELECT t.id, t.cs INTO r, v_cs FROM pg_temp.ts_tilfoej(-55333, '1790-1800') t;
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'ejer') RETURNING id INTO a;
  INSERT INTO public.citation(assertion_id, source_id, side, citat_tekst, kvalitet) VALUES (a, -55341, '9', NULL, 'primær');
  PERFORM pg_temp.ts_oprindelse(r, 'bog', 'oprettelse_med_bogpaastand_fortrydes_ikke');
  PERFORM pg_temp.ts_spaerret(r, 'oprettelse_med_bogpaastand_fortrydes_ikke');
  FOREACH f IN ARRAY ARRAY[false, true] LOOP
    PERFORM pg_temp.ts_afvist(format('SELECT public.red_fortryd_change_set(%s, %L::boolean)', v_cs, f), 'P0001',
      'har evidens og kan ikke slettes direkte', format('oprettelse_med_bogpaastand_fortrydes_ikke (force %s)', f));
  END LOOP;
  IF pg_temp.ts_evidens(r) <> '1/2/1/2' OR EXISTS (SELECT 1 FROM public.change_set WHERE reverterer_id = v_cs) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING oprettelse_med_bogpaastand_fortrydes_ikke: evidensen er % eller fortrydelsen blev registreret',
      pg_temp.ts_evidens(r);
  END IF;
END
$oprettelse_med_bogpaastand_fortrydes_ikke$;

-- ---------- laesefunktion: red_relation_oprindelse giver oprindelsen for redaktionen og afviser alle andre ----------
DO $laesefunktion$
DECLARE r_bog bigint; r_red bigint; r_ingen bigint; v_svar text; v_state text; k text; v_ids bigint[];
BEGIN
  r_bog := pg_temp.ts_bog('person', -55301, 'estate', -55334, 'ejer');
  SELECT t.id INTO r_red FROM pg_temp.ts_tilfoej(-55335, '1800-1810') t;
  SELECT k2.id INTO r_ingen FROM pg_temp.ts_kald('public.red_tilfoej_relation(-55301, ''estate'', -55336, ''ejer'', NULL)') k2;
  v_ids := ARRAY[r_bog, r_red, r_ingen, -999999, r_bog];
  PERFORM set_config('ts.ids', v_ids::text, true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  SELECT string_agg(o.relation_id::text || '=' || o.oprindelse, ',' ORDER BY o.relation_id) INTO v_svar
    FROM public.red_relation_oprindelse(current_setting('ts.ids')::bigint[]) o;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF v_svar IS DISTINCT FROM (SELECT string_agg(x.i::text || '=' || x.o, ',' ORDER BY x.i)
                                FROM (VALUES (r_bog, 'bog'), (r_red, 'redaktion'), (r_ingen, 'ingen')) x(i, o)) THEN
    RAISE EXCEPTION 'TILLID_SPAERRING laesefunktion: svaret er %', v_svar;
  END IF;

  -- Over 500 id'er afvises med 22023 (500 er tilladt).
  PERFORM set_config('ts.ids', (SELECT array_agg(-2000000 - g)::text FROM generate_series(1, 500) g), true);
  IF pg_temp.km_antal('redaktion', 'SELECT * FROM public.red_relation_oprindelse(current_setting(''ts.ids'')::bigint[])') <> 0 THEN
    RAISE EXCEPTION 'TILLID_SPAERRING laesefunktion: 500 ukendte id''er gav rækker';
  END IF;
  PERFORM set_config('ts.ids', (SELECT array_agg(-2000000 - g)::text FROM generate_series(1, 501) g), true);
  v_state := NULL;
  BEGIN
    PERFORM pg_temp.km_antal('redaktion', 'SELECT * FROM public.red_relation_oprindelse(current_setting(''ts.ids'')::bigint[])');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
  END;
  IF v_state IS DISTINCT FROM '22023' THEN
    RAISE EXCEPTION 'TILLID_SPAERRING laesefunktion: 501 id''er gav SQLSTATE %, forventede 22023', v_state;
  END IF;

  -- Gæst (anon), authenticated uden profil og medlem afvises med 42501.
  PERFORM set_config('ts.ids', ARRAY[r_bog, r_red]::text, true);
  FOREACH k IN ARRAY ARRAY['gaest', 'uden_profil', 'medlem'] LOOP
    v_state := NULL;
    BEGIN
      PERFORM pg_temp.km_antal(k, 'SELECT * FROM public.red_relation_oprindelse(current_setting(''ts.ids'')::bigint[])');
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    END;
    IF v_state IS DISTINCT FROM '42501' THEN
      RAISE EXCEPTION 'TILLID_SPAERRING laesefunktion: % fik SQLSTATE %, forventede 42501', k, v_state;
    END IF;
  END LOOP;
  IF pg_temp.km_antal('redaktion', 'SELECT * FROM public.red_relation_oprindelse(current_setting(''ts.ids'')::bigint[])') <> 2 THEN
    RAISE EXCEPTION 'TILLID_SPAERRING laesefunktion: redaktionen fik ikke to rækker';
  END IF;
  IF has_function_privilege('anon', 'public.red_relation_oprindelse(bigint[])', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.relation_oprindelse(bigint)', 'EXECUTE')
     OR has_function_privilege('anon', 'private.relation_oprindelse(bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'TILLID_SPAERRING laesefunktion: forkerte EXECUTE-rettigheder';
  END IF;
END
$laesefunktion$;

ROLLBACK;

-- ---------- Samtidighed (dblink): spærringen afgøres under låsen ----------
--   samtidig_sletning_foerst:    A sletter redaktionens ejerforhold og holder; B indsætter en bogpåstand og venter;
--                                efter A's COMMIT fejler B (relationen er væk).
--   samtidig_ny_paastand_foerst: B indsætter en bogpåstand og holder; A's sletning venter ved relationens rækkelås;
--                                efter B's COMMIT afvises A med RELATION_BOGENS_UDSAGN. Ingen af dem giver 40P01.
-- Barrieren er adfærd, ikke tid: den ventende skal stå i pg_blocking_pids bag den anden. lock_timeout i dblink-sessionerne
-- gør en hængning til en fejl.
CREATE FUNCTION pg_temp.tsd_proev_def() RETURNS text LANGUAGE sql AS $f$ SELECT $d$
CREATE FUNCTION pg_temp.proev(p_sql text) RETURNS text LANGUAGE plpgsql AS $p$
DECLARE v text;
BEGIN
  BEGIN
    EXECUTE p_sql INTO v;
    RETURN 'OK:' || coalesce(v, '');
  EXCEPTION WHEN OTHERS THEN
    RETURN 'ERR:' || SQLSTATE || ':' || SQLERRM;
  END;
END $p$
$d$ $f$;

CREATE FUNCTION pg_temp.tsd_conn() RETURNS text LANGUAGE sql AS $f$
  SELECT format('dbname=%s port=%s host=%s', current_database(), current_setting('port'),
                split_part(current_setting('unix_socket_directories'), ',', 1));
$f$;

-- Fjern alt, samtidighedsdelen kan have skrevet (også efter en afbrudt kørsel). Kører uden triggere (replica), så de
-- uforanderlige påstande og ændringssættene kan fjernes; rækkefølgen respekterer fremmednøglerne. Ændringssættene findes
-- gennem testens egen redaktør (sletningens sæt har intet subjekt).
CREATE FUNCTION pg_temp.tsd_ryd_sql() RETURNS text LANGUAGE sql AS $f$ SELECT $r$
DO $ryd$
BEGIN
  PERFORM set_config('session_replication_role', 'replica', true);
  CREATE TEMP TABLE tsd_rel ON COMMIT DROP AS SELECT r.id FROM public.relation r
   WHERE r.subjekt_type = 'person' AND r.subjekt_id = -55391;
  CREATE TEMP TABLE tsd_ass ON COMMIT DROP AS SELECT a.id FROM public.assertion a
   WHERE a.target_type = 'relation' AND a.target_id IN (SELECT id FROM tsd_rel);
  CREATE TEMP TABLE tsd_cs ON COMMIT DROP AS SELECT cs.id FROM public.change_set cs
   WHERE cs.actor_id = '00000000-0000-0000-0000-000000553901';
  DELETE FROM public.change_event WHERE change_set_id IN (SELECT id FROM tsd_cs);
  DELETE FROM public.change_set WHERE id IN (SELECT id FROM tsd_cs);
  DELETE FROM public.citation WHERE assertion_id IN (SELECT id FROM tsd_ass);
  DELETE FROM public.conclusion WHERE target_type = 'relation' AND target_id IN (SELECT id FROM tsd_rel);
  DELETE FROM public.assertion WHERE id IN (SELECT id FROM tsd_ass);
  DELETE FROM public.relation WHERE id IN (SELECT id FROM tsd_rel);
  DELETE FROM public.estate WHERE id IN (-55392, -55393);
  DELETE FROM public.person WHERE id = -55391;
  DELETE FROM public.source WHERE id = -55391;
  DELETE FROM public.profiles WHERE id = '00000000-0000-0000-0000-000000553901';
  DELETE FROM auth.users WHERE id = '00000000-0000-0000-0000-000000553901';
END $ryd$
$r$ $f$;

CREATE FUNCTION pg_temp.tsd_q(p_conn text, p_sql text) RETURNS text LANGUAGE sql AS $f$
  SELECT r FROM dblink(p_conn, format('SELECT pg_temp.proev(%L)', p_sql)) AS t(r text);
$f$;

CREATE FUNCTION pg_temp.tsd_begynd(p_conn text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM dblink_exec(p_conn, 'BEGIN');
  PERFORM dblink_exec(p_conn, 'SET LOCAL lock_timeout = ''5s''');
  PERFORM dblink_exec(p_conn, 'SET LOCAL statement_timeout = ''20s''');
END
$f$;

-- Vent til den ventende (p_conn_v, pid p_pid_v) står bag den holdende (p_pid_h) i låsekøen.
CREATE FUNCTION pg_temp.tsd_vent(p_hvad text, p_conn_v text, p_pid_h int, p_pid_v int) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_frist timestamptz := clock_timestamp() + interval '5 seconds'; v_r text;
BEGIN
  LOOP
    EXIT WHEN p_pid_h = ANY(pg_blocking_pids(p_pid_v));
    IF dblink_is_busy(p_conn_v) = 0 THEN
      SELECT r INTO v_r FROM dblink_get_result(p_conn_v) AS t(r text);
      PERFORM * FROM dblink_get_result(p_conn_v) AS t(r text);
      RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: % — den anden session ventede ikke (svar: %)', p_hvad, v_r;
    END IF;
    IF clock_timestamp() > v_frist THEN
      RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: % — den anden session stod ikke i låsekøen efter 5 s', p_hvad;
    END IF;
    PERFORM pg_sleep(0.02);
  END LOOP;
END
$f$;

CREATE FUNCTION pg_temp.tsd_hent(p_hvad text, p_conn text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_frist timestamptz := clock_timestamp() + interval '15 seconds'; v_r text;
BEGIN
  WHILE dblink_is_busy(p_conn) = 1 LOOP
    IF clock_timestamp() > v_frist THEN RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: % — blev ikke færdig efter 15 s', p_hvad; END IF;
    PERFORM pg_sleep(0.02);
  END LOOP;
  SELECT r INTO v_r FROM dblink_get_result(p_conn) AS t(r text);
  PERFORM * FROM dblink_get_result(p_conn) AS t(r text);
  RETURN v_r;
END
$f$;

DO $tsd$
DECLARE
  v_uid text := '00000000-0000-0000-0000-000000553901';
  pa int; pb int; ra text; rb text; r1 bigint; r2 bigint; c text; v_fejl text;
BEGIN
  IF to_regprocedure('dblink_connect(text,text)') IS NULL THEN
    RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: dblink mangler (CREATE EXTENSION dblink WITH SCHEMA extensions)';
  END IF;
  BEGIN
    PERFORM dblink_connect('tsd_setup', pg_temp.tsd_conn() || ' application_name=tsd_setup');
    PERFORM dblink_exec('tsd_setup', pg_temp.tsd_ryd_sql());
    PERFORM dblink_exec('tsd_setup', format($s$
      INSERT INTO auth.users(id, email) VALUES (%1$L, 'tsd@eksempel.invalid');
      INSERT INTO public.profiles(id, rolle, email) VALUES (%1$L, 'redaktion', 'tsd@eksempel.invalid');
      INSERT INTO public.source(id, slags, titel) VALUES (-55391, 'bog', 'Eksempelkilden (samtidighed)');
      INSERT INTO public.person(id, levende) VALUES (-55391, false);
      INSERT INTO public.estate(id, navn, slags) VALUES (-55392, 'Eksempelgård (samtidighed A)', 'gård'),
                                                        (-55393, 'Eksempelgård (samtidighed B)', 'gård');
    $s$, v_uid));
    -- Redaktionens to ejerforhold, committet gennem opsætningsforbindelsen som redaktør.
    PERFORM * FROM dblink('tsd_setup', format('SELECT set_config(''request.jwt.claim.sub'', %L, false)', v_uid)) AS t(v text);
    SELECT x INTO r1 FROM dblink('tsd_setup',
      'SELECT public.red_tilfoej_ejerforhold(-55391, -55392, ''ejer'', ''1700-1710'', -55391, NULL, ''Eksempelgård, købt 1700'')')
      AS t(x bigint);
    SELECT x INTO r2 FROM dblink('tsd_setup',
      'SELECT public.red_tilfoej_ejerforhold(-55391, -55393, ''ejer'', ''1710-1720'', -55391, NULL, ''Eksempelgård, købt 1710'')')
      AS t(x bigint);
    PERFORM * FROM dblink('tsd_setup', 'SELECT set_config(''request.jwt.claim.sub'', '''', false)') AS t(v text);
    IF r1 IS NULL OR r2 IS NULL THEN RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: fixturernes ejerforhold mangler'; END IF;

    FOREACH c IN ARRAY ARRAY['tsd_a', 'tsd_b'] LOOP
      PERFORM dblink_connect(c, pg_temp.tsd_conn() || ' application_name=' || c);
      PERFORM dblink_exec(c, pg_temp.tsd_proev_def());
    END LOOP;
    PERFORM * FROM dblink('tsd_a', format('SELECT set_config(''request.jwt.claim.sub'', %L, false)', v_uid)) AS t(v text);
    SELECT pid INTO pa FROM dblink('tsd_a', 'SELECT pg_backend_pid()') AS t(pid int);
    SELECT pid INTO pb FROM dblink('tsd_b', 'SELECT pg_backend_pid()') AS t(pid int);

    -- samtidig_sletning_foerst
    PERFORM pg_temp.tsd_begynd('tsd_a');
    ra := pg_temp.tsd_q('tsd_a', format('SELECT public.red_slet_relation(%s)::text', r1));
    IF ra NOT LIKE 'OK:%' THEN RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: samtidig_sletning_foerst — A fejlede: %', ra; END IF;
    PERFORM pg_temp.tsd_begynd('tsd_b');
    PERFORM dblink_send_query('tsd_b', format('SELECT pg_temp.proev(%L)', format(
      'INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES (''relation'', %s, ''ejer'') RETURNING id::text', r1)));
    PERFORM pg_temp.tsd_vent('samtidig_sletning_foerst', 'tsd_b', pa, pb);
    PERFORM dblink_exec('tsd_a', 'COMMIT');
    rb := pg_temp.tsd_hent('samtidig_sletning_foerst', 'tsd_b');
    PERFORM dblink_exec('tsd_b', 'COMMIT');
    IF rb NOT LIKE 'ERR:%' OR rb LIKE 'ERR:40P01%' OR strpos(rb, 'kræver eksisterende relation') = 0 THEN
      RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: samtidig_sletning_foerst — bogpåstanden efter sletningen gav %', rb;
    END IF;
    IF EXISTS (SELECT 1 FROM public.relation WHERE id = r1)
       OR EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = r1) THEN
      RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: samtidig_sletning_foerst — relation % eller en påstand står tilbage', r1;
    END IF;

    -- samtidig_ny_paastand_foerst
    PERFORM pg_temp.tsd_begynd('tsd_b');
    rb := pg_temp.tsd_q('tsd_b', format(
      'INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES (''relation'', %s, ''ejer'') RETURNING id::text', r2));
    IF rb NOT LIKE 'OK:%' THEN RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: samtidig_ny_paastand_foerst — B fejlede: %', rb; END IF;
    PERFORM pg_temp.tsd_begynd('tsd_a');
    PERFORM dblink_send_query('tsd_a', format('SELECT pg_temp.proev(%L)', format('SELECT public.red_slet_relation(%s)::text', r2)));
    PERFORM pg_temp.tsd_vent('samtidig_ny_paastand_foerst', 'tsd_a', pb, pa);
    PERFORM dblink_exec('tsd_b', 'COMMIT');
    ra := pg_temp.tsd_hent('samtidig_ny_paastand_foerst', 'tsd_a');
    PERFORM dblink_exec('tsd_a', 'COMMIT');
    IF ra NOT LIKE 'ERR:23514:RELATION_BOGENS_UDSAGN:%' THEN
      RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: samtidig_ny_paastand_foerst — sletningen efter bogpåstanden gav %', ra;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = r2)
       OR (SELECT count(*) FROM public.assertion WHERE target_type = 'relation' AND target_id = r2) <> 2 THEN
      RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: samtidig_ny_paastand_foerst — relation % mistede evidens', r2;
    END IF;

    FOREACH c IN ARRAY ARRAY['tsd_a', 'tsd_b'] LOOP PERFORM dblink_disconnect(c); END LOOP;
    PERFORM dblink_exec('tsd_setup', pg_temp.tsd_ryd_sql());
    PERFORM dblink_disconnect('tsd_setup');
  EXCEPTION WHEN OTHERS THEN
    v_fejl := SQLERRM;
    FOREACH c IN ARRAY ARRAY['tsd_a', 'tsd_b'] LOOP
      IF c = ANY(coalesce(dblink_get_connections(), ARRAY[]::text[])) THEN
        BEGIN PERFORM dblink_cancel_query(c); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN PERFORM dblink_disconnect(c); EXCEPTION WHEN OTHERS THEN NULL; END;
      END IF;
    END LOOP;
    IF 'tsd_setup' = ANY(coalesce(dblink_get_connections(), ARRAY[]::text[])) THEN
      BEGIN
        PERFORM pg_sleep(0.2);
        PERFORM dblink_exec('tsd_setup', pg_temp.tsd_ryd_sql());
      EXCEPTION WHEN OTHERS THEN v_fejl := v_fejl || ' [oprydning fejlede: ' || SQLERRM || ']';
      END;
      PERFORM dblink_disconnect('tsd_setup');
    END IF;
    RAISE EXCEPTION '%', v_fejl;
  END;

  -- Intet står tilbage: hverken fixturer eller sessioner (pg_stat_activity fryses i transaktionen; ryd snapshottet).
  FOR i IN 1..50 LOOP
    PERFORM pg_stat_clear_snapshot();
    EXIT WHEN NOT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND application_name LIKE 'tsd\_%');
    PERFORM pg_sleep(0.1);
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND application_name LIKE 'tsd\_%') THEN
    RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: en dblink-session stod tilbage efter 5 s';
  END IF;
  IF EXISTS (SELECT 1 FROM public.person WHERE id = -55391)
     OR EXISTS (SELECT 1 FROM public.estate WHERE id IN (-55392, -55393))
     OR EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type = 'person' AND subjekt_id = -55391)
     OR EXISTS (SELECT 1 FROM public.change_set WHERE actor_id = '00000000-0000-0000-0000-000000553901') THEN
    RAISE EXCEPTION 'TILLID_SAMTIDIG_FAIL: fixturer stod tilbage efter oprydningen';
  END IF;
END
$tsd$;

\echo OK test-tillid-spaerring
