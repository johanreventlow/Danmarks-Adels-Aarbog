\set ON_ERROR_STOP on

-- Redaktionens tillid, etape 1 (#552, spec 2026-12-20 afsnit 4): ændringssættet husker klientens handlingsnøgle.
-- begin_change_set gemmer headeren x-daa-handling (en uuid) i change_set.handling_noegle, når sættet oprettes; et genbrugt
-- sæt beholder sin nøgle, og en tom, ugyldig eller manglende værdi bliver NULL uden at stoppe skrivningen. Kør på en base
-- bygget af schema.sql, db-migrations.sql og db-rls.sql. Alt rulles tilbage. Opdigtede data (negative id'er).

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
  FOREACH v_h IN ARRAY ARRAY['{"x-daa-handling":"abc"}', '{"x-daa-handling":""}', '{"x-daa-handling":"\u0000"}',
                             '{"x-daa-handling":5}', '{}', '{"x-daa-handling":null}', 'ikke json'] LOOP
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
  IF v_n <> 7 THEN RAISE EXCEPTION 'TILLID_NOEGLE ugyldig_noegle_stopper_ikke: % headere prøvet, forventede 7', v_n; END IF;
END
$ugyldig_noegle_stopper_ikke$;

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
  IF v_antal <> v_forvent OR v_antal < 10 THEN
    RAISE EXCEPTION 'TILLID_NOEGLE hist_for_subjekt_uaendret: % sæt i historikken, forventede %', v_antal, v_forvent;
  END IF;
END
$hist_for_subjekt_uaendret$;

ROLLBACK;
\echo OK test-tillid-noegle
