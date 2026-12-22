\set ON_ERROR_STOP on

-- Redaktionens tillid, etape 1 (#552, spec 2026-12-20 afsnit 4): ændringssættet husker klientens handlingsnøgle.
-- begin_change_set gemmer headeren x-daa-handling (en uuid) i change_set.handling_noegle, når sættet oprettes; et genbrugt
-- sæt beholder sin nøgle, og en tom, ugyldig eller manglende værdi bliver NULL uden at stoppe skrivningen.
-- red_min_handling slår redaktørens egne sæt op på nøglen (sidste halvdel). Kør på en base bygget af schema.sql,
-- db-migrations.sql og db-rls.sql. Alt rulles tilbage. Opdigtede data (negative id'er).

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som redaktør med p_headers som request.headers (NULL = rør ikke headeren), i et frisk ændringssæt. Sættets id
-- (tom streng = intet sæt) lægges i tn.cs.
CREATE FUNCTION pg_temp.tn_kald(p_headers text, p_sql text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  IF p_headers IS NOT NULL THEN
    PERFORM set_config('request.headers', p_headers, true);
  END IF;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('tn.cs', coalesce(current_setting('app.change_set_id', true), ''), true);
  PERFORM set_config('app.change_set_id', '', true);
END
$f$;

-- Som tn_kald, men kaldet skal have åbnet et nyt ændringssæt (højere id end p_forrige); sættets id returneres. Uden kravet
-- kunne et genbrugt sæt få en test af en ugyldig header til at bestå uden at prøve noget.
CREATE FUNCTION pg_temp.tn_skriv(p_headers text, p_sql text, p_forrige bigint) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint;
BEGIN
  PERFORM pg_temp.tn_kald(p_headers, p_sql);
  v_cs := nullif(current_setting('tn.cs'), '')::bigint;
  IF v_cs IS NULL OR v_cs <= coalesce(p_forrige, 0) THEN
    RAISE EXCEPTION 'TILLID_NOEGLE: % åbnede intet nyt ændringssæt (fik %, forrige %)', p_sql, v_cs, p_forrige;
  END IF;
  RETURN v_cs;
END
$f$;

CREATE FUNCTION pg_temp.tn_noegle(p_cs bigint) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE v uuid;
BEGIN
  SELECT handling_noegle INTO STRICT v FROM public.change_set WHERE id = p_cs;
  RETURN v;
END
$f$;

INSERT INTO public.person(id, levende) VALUES (-55201, false);

-- ---------- uden_header_null: ingen request.headers i transaktionen → NULL (står først: en sat header kan ikke fjernes) ----------
DO $uden_header_null$
DECLARE v_cs bigint;
BEGIN
  IF current_setting('request.headers', true) IS NOT NULL THEN
    RAISE EXCEPTION 'TILLID_NOEGLE uden_header_null: request.headers er allerede sat';
  END IF;
  v_cs := pg_temp.tn_skriv(NULL, 'SELECT public.red_set_koen(-55201, ''mand'')', NULL);
  IF pg_temp.tn_noegle(v_cs) IS NOT NULL THEN
    RAISE EXCEPTION 'TILLID_NOEGLE uden_header_null: sæt % fik nøglen %', v_cs, pg_temp.tn_noegle(v_cs);
  END IF;
  PERFORM set_config('tn.cs_uden', v_cs::text, true);
END
$uden_header_null$;

-- ---------- noegle_gemmes: headeren gemmes på sættet, writeren åbner ----------
DO $noegle_gemmes$
DECLARE v_cs bigint;
BEGIN
  v_cs := pg_temp.tn_skriv('{"x-daa-handling":"00000000-0000-4000-8000-0000000000e1"}',
                           'SELECT public.red_set_koen(-55201, ''kvinde'')', current_setting('tn.cs_uden')::bigint);
  IF pg_temp.tn_noegle(v_cs) IS DISTINCT FROM '00000000-0000-4000-8000-0000000000e1'::uuid THEN
    RAISE EXCEPTION 'TILLID_NOEGLE noegle_gemmes: sæt % har nøglen %', v_cs, pg_temp.tn_noegle(v_cs);
  END IF;
  IF (SELECT count(*) FROM public.change_event WHERE change_set_id = v_cs AND tabel = 'person') <> 1 THEN
    RAISE EXCEPTION 'TILLID_NOEGLE noegle_gemmes: sættet % rummer ikke ændringen af personen', v_cs;
  END IF;
  PERFORM set_config('tn.cs_e1', v_cs::text, true);
END
$noegle_gemmes$;

-- ---------- genbrugt_saet_beholder_noeglen: det aktive sæt genbruges og beholder den første nøgle ----------
DO $genbrugt_saet_beholder_noeglen$
DECLARE v_a bigint; v_b bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.headers', '{"x-daa-handling":"00000000-0000-4000-8000-0000000000e1"}', true);
  v_a := public.begin_change_set('tillid_noegle_genbrug', 'Eksempel: første kald');
  PERFORM set_config('request.headers', '{"x-daa-handling":"00000000-0000-4000-8000-0000000000e2"}', true);
  v_b := public.begin_change_set('tillid_noegle_genbrug', 'Eksempel: andet kald');
  PERFORM set_config('app.change_set_id', '', true);
  IF v_a IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION 'TILLID_NOEGLE genbrugt_saet_beholder_noeglen: andet kald gav nyt sæt (% <> %)', v_a, v_b;
  END IF;
  IF pg_temp.tn_noegle(v_a) IS DISTINCT FROM '00000000-0000-4000-8000-0000000000e1'::uuid THEN
    RAISE EXCEPTION 'TILLID_NOEGLE genbrugt_saet_beholder_noeglen: sæt % har nøglen %', v_a, pg_temp.tn_noegle(v_a);
  END IF;
  IF (SELECT count(*) FROM public.change_set WHERE operation = 'tillid_noegle_genbrug') <> 1 THEN
    RAISE EXCEPTION 'TILLID_NOEGLE genbrugt_saet_beholder_noeglen: genbruget oprettede et ekstra sæt';
  END IF;
END
$genbrugt_saet_beholder_noeglen$;

-- ---------- ugyldig_noegle_stopper_ikke: hver ugyldig header giver NULL, og skrivningen lykkes ----------
DO $ugyldig_noegle_stopper_ikke$
DECLARE v_h text; v_cs bigint; v_forrige bigint := current_setting('tn.cs_e1')::bigint; v_koen text; v_n int := 0;
BEGIN
  -- \u0000 er gyldig json, men ugyldig jsonb: prøven viser, at strengen overlevede citeringen, og at netop jsonb er valgt.
  IF NOT pg_input_is_valid('{"x-daa-handling":"\u0000"}', 'json') OR pg_input_is_valid('{"x-daa-handling":"\u0000"}', 'jsonb') THEN
    RAISE EXCEPTION 'TILLID_NOEGLE ugyldig_noegle_stopper_ikke: \u0000-prøven er ikke gyldig json og ugyldig jsonb';
  END IF;
  -- De sidste seks: den tomme streng (PostgREST uden headere, og en sat GUC efter transaktionen) og gyldig jsonb, der ikke er
  -- et objekt; ->> på en matrix eller en skalar skal give NULL og ikke fejle.
  FOREACH v_h IN ARRAY ARRAY['{"x-daa-handling":"abc"}', '{"x-daa-handling":""}', '{"x-daa-handling":"\u0000"}',
                             '{"x-daa-handling":5}', '{}', '{"x-daa-handling":null}', 'ikke json',
                             '', '[]', '["x-daa-handling"]', '5', '"x-daa-handling"', 'null'] LOOP
    v_koen := CASE WHEN v_n % 2 = 0 THEN 'ukendt' ELSE 'mand' END;
    v_cs := pg_temp.tn_skriv(v_h, format('SELECT public.red_set_koen(-55201, %L)', v_koen), v_forrige);
    IF pg_temp.tn_noegle(v_cs) IS NOT NULL THEN
      RAISE EXCEPTION 'TILLID_NOEGLE ugyldig_noegle_stopper_ikke: header % gav nøglen %', v_h, pg_temp.tn_noegle(v_cs);
    END IF;
    IF (SELECT koen FROM public.person WHERE id = -55201) IS DISTINCT FROM v_koen THEN
      RAISE EXCEPTION 'TILLID_NOEGLE ugyldig_noegle_stopper_ikke: header % stoppede skrivningen', v_h;
    END IF;
    v_forrige := v_cs;
    v_n := v_n + 1;
  END LOOP;
  IF v_n <> 13 THEN RAISE EXCEPTION 'TILLID_NOEGLE ugyldig_noegle_stopper_ikke: % headere prøvet, forventede 13', v_n; END IF;
  PERFORM set_config('tn.antal_ugyldige', v_n::text, true);
END
$ugyldig_noegle_stopper_ikke$;

-- ---------- uuid_i_andre_former: store bogstaver, krøllede parenteser og ingen bindestreger er samme nøgle, gemt kanonisk ----------
DO $uuid_i_andre_former$
DECLARE v_form text; v_cs bigint; v_n int := 0; v_noegle constant uuid := '00000000-0000-4000-8000-0000000000ea';
BEGIN
  FOREACH v_form IN ARRAY ARRAY['00000000-0000-4000-8000-0000000000EA', '{00000000-0000-4000-8000-0000000000ea}',
                                '000000000000400080000000000000ea'] LOOP
    v_n := v_n + 1;
    v_cs := pg_temp.tn_skriv(jsonb_build_object('x-daa-handling', v_form)::text,
                             format('SELECT public.red_set_koen(-55201, %L)', (ARRAY['kvinde', 'ukendt', 'mand'])[v_n]), NULL);
    IF pg_temp.tn_noegle(v_cs) IS DISTINCT FROM v_noegle THEN
      RAISE EXCEPTION 'TILLID_NOEGLE uuid_i_andre_former: % gav nøglen %', v_form, pg_temp.tn_noegle(v_cs);
    END IF;
  END LOOP;
  IF (SELECT count(*) FROM public.change_set WHERE handling_noegle = v_noegle) <> v_n OR v_n <> 3 THEN
    RAISE EXCEPTION 'TILLID_NOEGLE uuid_i_andre_former: opslaget på den kanoniske nøgle finder ikke de % sæt', v_n;
  END IF;
  PERFORM set_config('tn.antal_former', v_n::text, true);
END
$uuid_i_andre_former$;

-- ---------- fortrydelse_uden_noegle: fortrydelsen opretter sit sæt uden om begin_change_set → NULL ----------
DO $fortrydelse_uden_noegle$
DECLARE v_cs bigint; v_fortryd bigint; v_noegle uuid;
BEGIN
  v_cs := pg_temp.tn_skriv('{"x-daa-handling":"00000000-0000-4000-8000-0000000000e3"}',
                           'SELECT public.red_set_koen(-55201, ''kvinde'')', NULL);
  PERFORM pg_temp.tn_kald('{"x-daa-handling":"00000000-0000-4000-8000-0000000000e4"}',
                          format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  SELECT id, handling_noegle INTO STRICT v_fortryd, v_noegle FROM public.change_set WHERE reverterer_id = v_cs;
  IF v_noegle IS NOT NULL THEN
    RAISE EXCEPTION 'TILLID_NOEGLE fortrydelse_uden_noegle: fortrydelsessæt % fik nøglen %', v_fortryd, v_noegle;
  END IF;
  IF pg_temp.tn_noegle(v_cs) IS DISTINCT FROM '00000000-0000-4000-8000-0000000000e3'::uuid THEN
    RAISE EXCEPTION 'TILLID_NOEGLE fortrydelse_uden_noegle: det fortrudte sæt mistede sin nøgle';
  END IF;
END
$fortrydelse_uden_noegle$;

-- ---------- hist_for_subjekt_uaendret: redaktørens historik giver stadig sættet, og kolonnen følger med ----------
DO $hist_for_subjekt_uaendret$
DECLARE v_cs bigint := current_setting('tn.cs_e1')::bigint; v_noegle uuid; v_fundet boolean; v_antal bigint; v_forvent bigint;
        -- Sættene, afsnittene ovenfor mindst har skrevet på personen: uden_header_null, noegle_gemmes, hver ugyldig header, hver
        -- uuid-form og det fortrudte sæt. Uden grænsen kunne to tomme svar være ens.
        v_mindst constant bigint := 3 + current_setting('tn.antal_ugyldige')::bigint + current_setting('tn.antal_former')::bigint;
BEGIN
  SELECT count(*) INTO v_forvent FROM public.change_set WHERE subjekt_type = 'person' AND subjekt_id = -55201;
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  SELECT h.handling_noegle INTO v_noegle FROM public.hist_for_subjekt('person', -55201) h WHERE h.id = v_cs;
  v_fundet := FOUND;
  SELECT count(*) INTO v_antal FROM public.hist_for_subjekt('person', -55201);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF NOT v_fundet OR v_noegle IS DISTINCT FROM '00000000-0000-4000-8000-0000000000e1'::uuid THEN
    RAISE EXCEPTION 'TILLID_NOEGLE hist_for_subjekt_uaendret: sæt % mangler eller har nøglen %', v_cs, v_noegle;
  END IF;
  IF v_antal <> v_forvent OR v_antal < v_mindst THEN
    RAISE EXCEPTION 'TILLID_NOEGLE hist_for_subjekt_uaendret: % sæt i historikken, forventede % (mindst %)', v_antal, v_forvent, v_mindst;
  END IF;
END
$hist_for_subjekt_uaendret$;

-- =====================================================================================================================
-- red_min_handling: redaktørens egne sæt med nøglen.
-- =====================================================================================================================
INSERT INTO auth.users(id, email) VALUES ('11000000-0000-0000-0000-00000000ca04', 'km-redaktion2@km.invalid');
INSERT INTO public.profiles(id, rolle, email) VALUES ('11000000-0000-0000-0000-00000000ca04', 'redaktion', 'km-redaktion2@km.invalid');

-- Den korte nøgle: tn_n('a1') = 00000000-0000-4000-8000-0000000000a1.
CREATE FUNCTION pg_temp.tn_n(p_hale text) RETURNS uuid LANGUAGE sql AS $f$
  SELECT ('00000000-0000-4000-8000-0000000000' || p_hale)::uuid $f$;
CREATE FUNCTION pg_temp.tn_header(p_hale text) RETURNS text LANGUAGE sql AS $f$
  SELECT jsonb_build_object('x-daa-handling', pg_temp.tn_n(p_hale))::text $f$;

-- red_min_handling som redaktør 1 (ca03), eller som p_uid. Kaldet kræver nøglerne i svaret og højst 20 sæt.
CREATE FUNCTION pg_temp.tn_min(p_noegle uuid, p_uid text DEFAULT '11000000-0000-0000-0000-00000000ca03') RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid, true);
  SET LOCAL ROLE authenticated;
  v := public.red_min_handling(p_noegle);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  IF (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(v) k) IS DISTINCT FROM ARRAY['antal', 'saet']
     OR jsonb_typeof(v->'antal') <> 'number' OR jsonb_array_length(v->'saet') <> least((v->>'antal')::int, 20) THEN
    RAISE EXCEPTION 'TILLID_NOEGLE red_min_handling: uventet form %', v;
  END IF;
  RETURN v;
END
$f$;
CREATE FUNCTION pg_temp.tn_lig(p_fik text, p_forvent text, p_test text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_fik IS DISTINCT FROM p_forvent THEN
    RAISE EXCEPTION 'TILLID_NOEGLE %: fik %, forventede %', p_test, p_fik, p_forvent;
  END IF;
END
$f$;

INSERT INTO public.person(id, levende, visning_navn) VALUES (-55202, false, 'Anna Eksempel');
INSERT INTO public.estate(id, navn, slags) VALUES (-55221, 'Eksempelgård', NULL);
INSERT INTO public.source(id, titel) VALUES (-55231, 'Eksempelkilde');

-- ---------- en_handling_et_saet: sættet fra noegle_gemmes (nøgle e1, red_set_koen). genbrugt_saet_beholder_noeglen har
-- lavet et sæt med samme nøgle uden aktør; det er ikke redaktørens og tæller ikke med ----------
DO $en_handling_et_saet$
DECLARE v jsonb; v_h jsonb; v_cs text := current_setting('tn.cs_e1');
BEGIN
  PERFORM pg_temp.tn_lig((SELECT count(*)::text FROM public.change_set WHERE handling_noegle = pg_temp.tn_n('e1')), '2', 'en_handling_et_saet (fixtur)');
  v := pg_temp.tn_min(pg_temp.tn_n('e1'));
  PERFORM pg_temp.tn_lig(v->>'antal', '1', 'en_handling_et_saet antal');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'id', v_cs, 'en_handling_et_saet id');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'handling', 'red_set_koen', 'en_handling_et_saet handling');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'antal_linjer', '1', 'en_handling_et_saet antal_linjer');
  -- Samme objekt som i historikken (sættet har kun den ene post).
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  SELECT x INTO v_h FROM jsonb_array_elements(public.red_historik('person', -55201)->'saet') x WHERE x->>'id' = v_cs;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM pg_temp.tn_lig((v->'saet'->0)::text, v_h::text, 'en_handling_et_saet samme form som red_historik');
END
$en_handling_et_saet$;

-- ---------- to_faner: et kald uden ændring giver intet sæt; den anden fanes sæt er ikke mit ----------
DO $to_faner$
DECLARE v jsonb; v_cs text;
BEGIN
  PERFORM pg_temp.tn_kald(pg_temp.tn_header('a1'), 'SELECT public.red_saet_estate(-55221, ''Eksempelgård'', NULL)');
  PERFORM pg_temp.tn_lig(current_setting('tn.cs'), '', 'to_faner (fane A åbner intet sæt)');
  PERFORM pg_temp.tn_kald(pg_temp.tn_header('b1'), 'SELECT public.red_saet_estate(-55221, ''Eksempelgården'', NULL)');
  v_cs := current_setting('tn.cs');
  PERFORM pg_temp.tn_lig(pg_temp.tn_min(pg_temp.tn_n('a1'))::text, '{"saet": [], "antal": 0}', 'to_faner a1');
  v := pg_temp.tn_min(pg_temp.tn_n('b1'));
  PERFORM pg_temp.tn_lig(v->>'antal', '1', 'to_faner b1');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'id', v_cs, 'to_faner b1 id');
END
$to_faner$;

-- ---------- to_saet_en_handling: en histories tekst og kilder gemmes i to kald med samme nøgle → 2, nyeste først ----------
DO $to_saet_en_handling$
DECLARE v jsonb; v_tekst text; v_kilder text; v_story bigint;
BEGIN
  PERFORM pg_temp.tn_kald(pg_temp.tn_header('d1'), 'SELECT public.red_opret_story(''person'', -55202, ''Eksempeltekst.'', p_titel => ''Eksempeltitel'')');
  v_tekst := current_setting('tn.cs');
  SELECT id INTO STRICT v_story FROM public.story WHERE subjekt_type = 'person' AND subjekt_id = -55202;
  PERFORM pg_temp.tn_kald(pg_temp.tn_header('d1'), format('SELECT public.red_set_story_kilder(%s, ''[{"source_id": -55231}]'')', v_story));
  v_kilder := current_setting('tn.cs');
  v := pg_temp.tn_min(pg_temp.tn_n('d1'));
  PERFORM pg_temp.tn_lig(v->>'antal', '2', 'to_saet_en_handling antal');
  PERFORM pg_temp.tn_lig((SELECT string_agg(x->>'id', ',' ORDER BY nr) FROM jsonb_array_elements(v->'saet') WITH ORDINALITY a(x, nr)),
    v_kilder || ',' || v_tekst, 'to_saet_en_handling rækkefølge');
END
$to_saet_en_handling$;

-- ---------- anden_redaktoer: redaktør 2's sæt med samme nøgle ses kun af redaktør 2 ----------
DO $anden_redaktoer$
DECLARE v_n uuid := pg_temp.tn_n('f1');
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.headers', pg_temp.tn_header('f1'), true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca04', true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_set_koen(-55202, 'mand');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM pg_temp.tn_lig(pg_temp.tn_min(v_n, '11000000-0000-0000-0000-00000000ca04')->>'antal', '1', 'anden_redaktoer som redaktør 2');
  PERFORM pg_temp.tn_lig(pg_temp.tn_min(v_n)::text, '{"saet": [], "antal": 0}', 'anden_redaktoer som redaktør 1');
END
$anden_redaktoer$;

-- ---------- slettet_post_udelades: sættets subjekt findes ikke; kun posten, der findes, står i poster ----------
DO $slettet_post_udelades$
DECLARE v jsonb; v_cs bigint;
BEGIN
  IF EXISTS (SELECT 1 FROM public.person WHERE id = -999997) THEN RAISE EXCEPTION 'TILLID_NOEGLE slettet_post_udelades: -999997 findes'; END IF;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.headers', pg_temp.tn_header('c1'), true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  v_cs := public.begin_change_set('test_blandet', 'x', 'person', -999997);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_set_koen(-55202, 'kvinde');
  RESET ROLE;
  PERFORM pg_temp.tn_lig(current_setting('app.change_set_id'), v_cs::text, 'slettet_post_udelades (sættet er genbrugt)');
  PERFORM set_config('app.change_set_id', '', true);
  v := pg_temp.tn_min(pg_temp.tn_n('c1'));
  PERFORM pg_temp.tn_lig(v->>'antal', '1', 'slettet_post_udelades antal');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'id', v_cs::text, 'slettet_post_udelades id');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'poster', '[{"id": -55202, "navn": "Anna Eksempel", "type": "person"}]', 'slettet_post_udelades poster');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'antal_poster', '1', 'slettet_post_udelades antal_poster');
  PERFORM pg_temp.tn_lig(v->'saet'->0->>'antal_linjer', '1', 'slettet_post_udelades antal_linjer');
END
$slettet_post_udelades$;

-- ---------- hoejst_20_saet: listen er de 20 nyeste, antal tæller alle ----------
DO $hoejst_20_saet$
DECLARE v jsonb; v_ids bigint[] := '{}';
BEGIN
  PERFORM set_config('request.headers', pg_temp.tn_header('d2'), true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  FOR i IN 1..22 LOOP
    PERFORM set_config('app.change_set_id', '', true);
    v_ids := public.begin_change_set('test_mange', 'x') || v_ids;
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);
  v := pg_temp.tn_min(pg_temp.tn_n('d2'));
  PERFORM pg_temp.tn_lig(v->>'antal', '22', 'hoejst_20_saet antal');
  PERFORM pg_temp.tn_lig((SELECT array_agg((x->>'id')::bigint ORDER BY nr) FROM jsonb_array_elements(v->'saet') WITH ORDINALITY a(x, nr))::text,
    v_ids[1:20]::text, 'hoejst_20_saet de nyeste først');
END
$hoejst_20_saet$;

-- ---------- uden_noegle: NULL og en ukendt nøgle giver intet, selv om redaktøren har sæt uden nøgle ----------
DO $uden_noegle$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.change_set WHERE handling_noegle IS NULL AND actor_id = '11000000-0000-0000-0000-00000000ca03') THEN
    RAISE EXCEPTION 'TILLID_NOEGLE uden_noegle: fixturen har intet sæt uden nøgle';
  END IF;
  PERFORM pg_temp.tn_lig(pg_temp.tn_min(NULL)::text, '{"saet": [], "antal": 0}', 'uden_noegle NULL');
  PERFORM pg_temp.tn_lig(pg_temp.tn_min(pg_temp.tn_n('ff'))::text, '{"saet": [], "antal": 0}', 'uden_noegle ukendt');
END
$uden_noegle$;

-- ---------- roller: anon er lukket ude af rettigheden, medlem og uden_profil af rollegaten; gæst er anon uden uid.
-- En redaktørs uid under anon-rollen åbner den heller ikke, og authenticated uden uid afvises af gaten ----------
DO $roller$
DECLARE k text; v_state text; v_besked text; v_sql text := format('SELECT * FROM public.red_min_handling(%L)', pg_temp.tn_n('e1'));
BEGIN
  FOREACH k IN ARRAY ARRAY['gaest', 'uden_profil', 'medlem', 'anon_med_uid', 'uden_uid'] LOOP
    v_state := NULL; v_besked := NULL;
    BEGIN
      IF k = 'anon_med_uid' THEN
        PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
        SET LOCAL ROLE anon;
        EXECUTE v_sql;
      ELSIF k = 'uden_uid' THEN
        PERFORM set_config('request.jwt.claim.sub', '', true);
        SET LOCAL ROLE authenticated;
        EXECUTE v_sql;
      ELSE
        PERFORM pg_temp.km_antal(k, v_sql);
      END IF;
    EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_besked := SQLERRM;
    END;
    RESET ROLE;
    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM pg_temp.tn_lig(v_state, '42501', 'roller ' || k);
    PERFORM pg_temp.tn_lig((v_besked = 'Kun redaktion')::text, (k NOT IN ('gaest', 'anon_med_uid'))::text, 'roller besked ' || k || ' (' || v_besked || ')');
  END LOOP;
  PERFORM pg_temp.tn_lig(pg_temp.km_antal('redaktion', v_sql)::text, '1', 'roller redaktion');
END
$roller$;

ROLLBACK;
\echo OK test-tillid-noegle
