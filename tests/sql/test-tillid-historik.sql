-- Redaktionens tillid, etape 1 (#552, spec 2026-12-20 afsnit 1): red_historik. Kør fra repo-roden på en base bygget af
-- schema.sql, db-migrations.sql og db-rls.sql:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=<navn> -f tests/sql/test-tillid-historik.sql
-- Grupper: find (hvilke ændringssæt der hører til en post, side og cursor, roller og grænser), linjer (hvad der blev
-- ændret, som strukturerede værdier og aldrig som fritekst) og handling (hvilken handling et sæt er, tekstpubliceringer og
-- skæringen af lange postlister). Hver gruppe kører i sin egen transaktion, som rulles tilbage. Opdigtede data (negative
-- id'er, »Eksempel«-navne). Kun lokalt/CI.
\set ON_ERROR_STOP on
\if :{?gruppe}
\else
  \echo 'TILLID_HISTORIK_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('find','linjer','handling') AS gruppe_kendt, :'gruppe' = 'find' AS g_find, :'gruppe' = 'linjer' AS g_linjer,
  :'gruppe' = 'handling' AS g_handling \gset
\if :gruppe_kendt
\else
  \echo 'TILLID_HISTORIK_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

SET search_path = public, extensions;
BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som redaktør (rolle OG uid, som kalder-matrix) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.th_som(p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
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

-- Kald p_expr (et udtryk, der giver en værdi) som redaktør; returnér værdien som tekst og ændringssættets id.
CREATE FUNCTION pg_temp.th_kald(p_expr text, OUT svar text, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  cs := pg_temp.th_som(format('SELECT set_config(%L, coalesce((%s)::text, %L), true)', 'th.svar', p_expr, ''));
  svar := nullif(current_setting('th.svar'), '');
END
$f$;

-- Et syntetisk sæt: operationen p_operation og de hændelser, p_sql's rigtige DML logger, uden subjekt.
CREATE FUNCTION pg_temp.th_syntetisk(p_operation text, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set(p_operation, 'syntetisk');
  EXECUTE p_sql;
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs;
END
$f$;

-- red_historik som redaktør.
CREATE FUNCTION pg_temp.th_hist(p_type text, p_id bigint, p_foer bigint DEFAULT NULL, p_limit integer DEFAULT 200)
RETURNS jsonb LANGUAGE plpgsql AS $f$
BEGIN
  RETURN (SELECT k.svar::jsonb FROM pg_temp.th_kald(format('public.red_historik(%L, %L, %L, %L)', p_type, p_id, p_foer, p_limit)) k);
END
$f$;

CREATE FUNCTION pg_temp.th_ids(p_hist jsonb) RETURNS bigint[] LANGUAGE sql AS $f$
  SELECT coalesce(array_agg((x.s->>'id')::bigint ORDER BY x.nr), '{}') FROM jsonb_array_elements(p_hist->'saet') WITH ORDINALITY x(s, nr);
$f$;

-- Sætobjektet for p_cs i postens historik; fejler, når sættet ikke står der præcis én gang.
CREATE FUNCTION pg_temp.th_saet(p_cs bigint, p_type text, p_id bigint, p_hvad text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb; n int;
BEGIN
  SELECT count(*), max(x::text)::jsonb INTO n, v FROM jsonb_array_elements(pg_temp.th_hist(p_type, p_id)->'saet') x
   WHERE (x->>'id')::bigint = p_cs;
  IF p_cs IS NULL OR n <> 1 THEN
    RAISE EXCEPTION 'TILLID_HISTORIK %: sæt % står % gange i historikken for %/%, forventede 1', p_hvad, p_cs, n, p_type, p_id;
  END IF;
  RETURN v;
END
$f$;

CREATE FUNCTION pg_temp.th_ikke(p_cs bigint, p_type text, p_id bigint, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_cs IS NULL OR p_cs = ANY (pg_temp.th_ids(pg_temp.th_hist(p_type, p_id))) THEN
    RAISE EXCEPTION 'TILLID_HISTORIK %: sæt % må ikke stå i historikken for %/%', p_hvad, p_cs, p_type, p_id;
  END IF;
END
$f$;

-- Posterne, et sæts hændelser vedrører, som »type:id« (sorteret).
CREATE FUNCTION pg_temp.th_poster(p_cs bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT coalesce(string_agg(q.p, ' ' ORDER BY q.p COLLATE "C"), '')
    FROM (SELECT DISTINCT h.post_type || ':' || h.post_id AS p FROM private.historik_event_poster(ARRAY[p_cs]) h
           WHERE h.change_set_id = p_cs) q;
$f$;

CREATE FUNCTION pg_temp.th_lig(p_faktisk text, p_forventet text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'TILLID_HISTORIK %: fik »%«, forventede »%«', p_hvad, p_faktisk, p_forventet;
  END IF;
END
$f$;

-- Fixturer, uden ændringssæt (som importen).
INSERT INTO public.source(id, slags, titel) VALUES (-55441, 'bog', 'Eksempelkilden'), (-55442, 'bog', 'Eksempeludgaven');
INSERT INTO public.person(id, levende, staged) VALUES (-55401, false, false), (-55402, false, false), (-55403, false, false),
  (-55404, false, true), (-55405, false, true), (-55406, false, false), (-55407, false, false), (-55408, false, false),
  (-55409, false, false);
INSERT INTO public.person_external_id(person_id, source_id) VALUES (-55404, -55442);
INSERT INTO public.family(id, type) VALUES (-55411, 'vielse');
INSERT INTO public.organisation(id, navn) VALUES (-55421, 'Eksempelorden');
INSERT INTO public.place(id, navn) VALUES (-55431, 'Eksempelby'), (-55432, 'Eksempelstrand'), (-55433, 'Eksempelskov'), (-55434, 'Eksempelmose');
INSERT INTO public.estate(id, navn, slags, sted_id, godssted_id) VALUES (-55451, 'Eksempelgård', 'gård', NULL, NULL),
  (-55452, 'Eksempelholm', 'gård', -55431, NULL), (-55453, 'Eksempellund', 'gård', NULL, -55431), (-55454, 'Eksempeldal', 'gård', NULL, NULL);
INSERT INTO public.media(id, slags, titel) VALUES (-55461, 'portræt', 'Eksempelportræt');
INSERT INTO public.slaegt(id, navn, sorteringsnavn, slug) VALUES (-55471, 'Eksempelslægt', 'Eksempelslægt', 'eksempelslaegt-55471');
INSERT INTO public.lineage(id, source_id, kode, navn) VALUES (-55472, -55441, 'I', 'Eksempellinjen');
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55481, 'person', -55401, 'titel'), (-55482, 'person', -55402, 'titel');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES
  (-55491, 'fact', -55481, 'eksempeltitel', false), (-55492, 'fact', -55481, 'anden eksempeltitel', false),
  (-55493, 'fact', -55482, 'eksempeltitel', false);
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES
  (-55501, 'fact', -55481, -55491, 'afklaret'), (-55502, 'fact', -55482, -55493, 'afklaret');
-- Navnene (visningscachen regenereres af konklusionerne).
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55485, 'person', -55401, 'navn'), (-55486, 'person', -55402, 'navn');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55496, 'fact', -55485, 'Anna Eksempel'), (-55497, 'fact', -55486, 'Bo Eksempel');
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES
  (-55503, 'fact', -55485, -55496, 'afklaret'), (-55504, 'fact', -55486, -55497, 'afklaret');

\if :g_find

-- ---------- alle_24_kaldesteder: ét sæt fra hvert kaldested uden subjekt eller id findes på den rette post ----------
CREATE TEMP TABLE th_kaldested(navn text PRIMARY KEY, cs bigint UNIQUE NOT NULL, post_type text, post_id bigint);
DO $alle_24$
DECLARE r record; v_rel bigint; v_id bigint; v_cs bigint; v_saet jsonb; v_operation text;
BEGIN
  -- De rigtige skrivere.
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_sted(%L, NULL)->>%L', 'Eksempelvig', 'id'));
  INSERT INTO th_kaldested VALUES ('red_opret_sted', r.cs, 'place', r.svar::bigint);

  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, erhvervelsesmaade)
    VALUES ('person', -55401, 'estate', -55451, 'ejer', 'født/arvet') RETURNING id INTO v_rel;
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_nulstil_erhvervelsesmaade(ARRAY[%s]::bigint[])', v_rel));
  INSERT INTO th_kaldested VALUES ('red_nulstil_erhvervelsesmaade', r.cs, 'estate', -55451);

  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_tilfoej_oplysning(-55481, %L)->>%L', 'tredje eksempeltitel', 'assertion_id'));
  INSERT INTO th_kaldested VALUES ('red_tilfoej_oplysning', r.cs, 'person', -55401);
  v_id := r.svar::bigint;
  INSERT INTO th_kaldested VALUES ('red_set_konklusion', pg_temp.th_som('SELECT public.red_set_konklusion(-55492)'), 'person', -55401);
  INSERT INTO th_kaldested VALUES ('red_edit_oplysning',
    pg_temp.th_som(format('SELECT public.red_edit_oplysning(-55492, %L)', 'rettet eksempeltitel')), 'person', -55401);
  INSERT INTO th_kaldested VALUES ('red_slet_oplysning', pg_temp.th_som(format('SELECT public.red_slet_oplysning(%s)', v_id)), 'person', -55401);
  INSERT INTO th_kaldested VALUES ('red_tilbagetraek_fakta', pg_temp.th_som('SELECT public.red_tilbagetraek_fakta(-55482)'), 'person', -55402);

  INSERT INTO th_kaldested VALUES ('red_set_feed_pin',
    pg_temp.th_som(format('SELECT public.red_set_feed_pin(%L, %L)', 'portrait:-55401', 'pin')), 'person', -55401);
  INSERT INTO th_kaldested VALUES ('red_fjern_feed_pin',
    pg_temp.th_som(format('SELECT public.red_fjern_feed_pin(%L)', 'portrait:-55401')), 'person', -55401);

  -- red_slet_relation har to kald: identitetsgrenen (samme_som) og den almindelige.
  SELECT * INTO r FROM pg_temp.th_kald('public.red_samme_som(-55406, -55407)');
  INSERT INTO th_kaldested VALUES ('red_slet_relation (identitet)',
    pg_temp.th_som(format('SELECT public.red_slet_relation(%s)', r.svar)), 'person', -55406);
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('person', -55401, 'organisation', -55421, 'medlem') RETURNING id INTO v_rel;
  INSERT INTO th_kaldested VALUES ('red_slet_relation (almindelig)',
    pg_temp.th_som(format('SELECT public.red_slet_relation(%s)', v_rel)), 'organisation', -55421);

  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('person', -55401, 'media', -55461, 'afbildet') RETURNING id INTO v_rel;
  INSERT INTO th_kaldested VALUES ('red_slet_medierelation_uden_evidens',
    pg_temp.th_som(format('SELECT public.red_slet_medierelation_uden_evidens(%s)', v_rel)), 'media', -55461);

  SELECT * INTO r FROM pg_temp.th_kald('public.red_samme_som(-55406, -55407)');
  INSERT INTO th_kaldested VALUES ('red_fjern_samme_som',
    pg_temp.th_som(format('SELECT public.red_fjern_samme_som(%s)', r.svar)), 'person', -55407);
  SELECT * INTO r FROM pg_temp.th_kald('public.red_ikke_samme_som(-55406, -55407)');
  INSERT INTO th_kaldested VALUES ('red_fjern_ikke_samme_som',
    pg_temp.th_som(format('SELECT public.red_fjern_ikke_samme_som(%s)', r.svar)), 'person', -55407);

  INSERT INTO th_kaldested VALUES ('red_publicer_personer',
    pg_temp.th_som('SELECT public.red_publicer_personer(ARRAY[-55405]::bigint[])'), 'person', -55405);

  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_person(%L)', 'Carl Eksempel'));
  INSERT INTO th_kaldested VALUES ('red_opret_person', r.cs, 'person', r.svar::bigint);
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_estate(%L)', 'Eksempelborg'));
  INSERT INTO th_kaldested VALUES ('red_opret_estate', r.cs, 'estate', r.svar::bigint);
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_kilde(%L)', 'Ny eksempelkilde'));
  INSERT INTO th_kaldested VALUES ('red_opret_kilde', r.cs, 'source', r.svar::bigint);
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_organisation(%L)', 'Eksempelregimentet'));
  INSERT INTO th_kaldested VALUES ('red_opret_organisation', r.cs, 'organisation', r.svar::bigint);
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_media(%L, %L)', 'portræt', 'Nyt eksempelportræt'));
  INSERT INTO th_kaldested VALUES ('red_opret_media', r.cs, 'media', r.svar::bigint);

  -- Syntetisk: skriverens operation og den hændelsesform, dens krop logger (rigtig DML under sættet).
  INSERT INTO th_kaldested VALUES ('red_upload_media', pg_temp.th_syntetisk('red_upload_media', $q$
    INSERT INTO public.media(id, slags, titel) VALUES (-55462, 'portræt', 'Uploadet eksempelportræt');
    INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -55402, 'media', -55462, 'afbildet')
    $q$), 'person', -55402);
  INSERT INTO th_kaldested VALUES ('red_promote_placement_memberships', pg_temp.th_syntetisk('placement_membership', $q$
    INSERT INTO public.person_lineage_membership(person_id, lineage_id, role) VALUES (-55403, -55472, 'member');
    INSERT INTO public.person_slaegt_membership(person_id, slaegt_id, membership_kind) VALUES (-55403, -55471, 'agnatic')
    $q$), 'person', -55403);
  INSERT INTO th_kaldested VALUES ('red_apply_reimport_cases', pg_temp.th_syntetisk('red_apply_reimport_cases', $q$
    INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (-55511, 'person', -55403, -55441, 'Eksempeltekst');
    INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55521, 'person', -55403, 'person', -55402, 'ikke_samme_som');
    INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55494, 'relation', -55521, 'ikke_samme_som');
    INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation', -55521, -55494, 'afklaret')
    $q$), 'person', -55403);
  -- red_apply_reimport_import_reverse nulstiller app.change_set_id lige efter begin_change_set: sættet har kun en
  -- overskrift, ingen hændelser og intet subjekt (test-import-fortryd: historik_header_alene). Det hører derfor til ingen
  -- post, og dem, fortrydelsen slettede, findes ikke længere.
  INSERT INTO th_kaldested VALUES ('red_apply_reimport_import_reverse',
    pg_temp.th_syntetisk('creation_import_fortryd', 'SELECT 1'), NULL, NULL);

  IF (SELECT count(*) FROM th_kaldested) <> 24 THEN
    RAISE EXCEPTION 'TILLID_HISTORIK alle_24_kaldesteder: % kaldesteder prøvet, forventede 24', (SELECT count(*) FROM th_kaldested);
  END IF;
  FOR r IN SELECT k.*, cs.subjekt_type, cs.subjekt_id, cs.operation FROM th_kaldested k JOIN public.change_set cs ON cs.id = k.cs ORDER BY k.navn LOOP
    -- Præmissen: kaldestedet har intet id. Får det et senere, siger testen ikke længere noget om udledningen.
    IF r.subjekt_id IS NOT NULL THEN
      RAISE EXCEPTION 'TILLID_HISTORIK alle_24_kaldesteder: % har subjektet %/%', r.navn, r.subjekt_type, r.subjekt_id;
    END IF;
    v_operation := CASE WHEN r.navn LIKE 'red_slet_relation%' THEN 'red_slet_relation' WHEN r.navn = 'red_opret_sted' THEN 'steder'
      WHEN r.navn = 'red_promote_placement_memberships' THEN 'placement_membership'
      WHEN r.navn = 'red_apply_reimport_import_reverse' THEN 'creation_import_fortryd' ELSE r.navn END;
    PERFORM pg_temp.th_lig(r.operation, v_operation, 'alle_24_kaldesteder (operation) ' || r.navn);
    IF r.post_type IS NULL THEN
      IF EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = r.cs) OR pg_temp.th_poster(r.cs) <> ''
         OR (private.historik_saet_json(r.cs, NULL, NULL)->>'antal_poster') <> '0' THEN
        RAISE EXCEPTION 'TILLID_HISTORIK alle_24_kaldesteder: % har hændelser eller poster', r.navn;
      END IF;
    ELSE
      v_saet := pg_temp.th_saet(r.cs, r.post_type, r.post_id, 'alle_24_kaldesteder ' || r.navn);
      PERFORM pg_temp.th_lig(v_saet->>'operation', r.operation, 'alle_24_kaldesteder (svaret) ' || r.navn);
    END IF;
  END LOOP;
  -- Et feedkort på en familie.
  v_cs := pg_temp.th_som(format('SELECT public.red_set_feed_pin(%L, %L)', 'forbundet:-55411', 'skjul'));
  PERFORM pg_temp.th_saet(v_cs, 'family', -55411, 'alle_24_kaldesteder (feedkort på en familie)');
END
$alle_24$;

-- ---------- tabellen: hver række i specens tabel, også de tabeller, kaldestederne ikke rammer ----------
DO $tabellen$
DECLARE v_cs bigint; v_cs2 bigint;
BEGIN
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55483, 'person', -55401, 'fødsel', -55432);
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel', 'UPDATE public.fact SET sted_id = -55433 WHERE id = -55483')),
    'person:-55401 place:-55432 place:-55433', 'tabellen fact (stedet før og efter)');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    'UPDATE public.estate SET sted_id = -55432, godssted_id = -55433 WHERE id = -55454')),
    'estate:-55454 place:-55432 place:-55433', 'tabellen estate (sted_id og godssted_id)');
  -- Godset flyttes igen: begge steder, både før og efter.
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    'UPDATE public.estate SET sted_id = NULL, godssted_id = -55434 WHERE id = -55454')),
    'estate:-55454 place:-55432 place:-55433 place:-55434', 'tabellen estate (før og efter)');
  UPDATE public.estate SET sted_id = NULL, godssted_id = NULL WHERE id = -55454;

  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    $q$INSERT INTO public.place_navneform(id, place_id, navneform, oprindelse) VALUES (-55531, -55433, 'Eksempelskoven', 'redaktion')$q$)),
    'place:-55433', 'tabellen place_navneform');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    'INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (-55483, -55531)')),
    'person:-55401 place:-55433', 'tabellen fact_stedform');
  -- Koblingen, navneformen og faktaet slettes i ét sæt: målene slås op i deres egne hændelser.
  v_cs := pg_temp.th_syntetisk('eksempel', 'DELETE FROM public.fact_stedform WHERE fact_id = -55483');
  PERFORM pg_temp.th_syntetisk('eksempel', 'DELETE FROM public.place_navneform WHERE id = -55531; DELETE FROM public.fact WHERE id = -55483');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'person:-55401 place:-55433', 'tabellen fact_stedform (slettede mål)');

  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (-55512, 'family', -55411, -55441, 'Eksempeltekst')$q$);
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'family:-55411', 'tabellen narrative');
  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    INSERT INTO public.story(id, subjekt_type, subjekt_id, tekst, skabt_af)
      VALUES (-55541, 'estate', -55451, 'Eksempelhistorie', '11000000-0000-0000-0000-00000000ca03')$q$);
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'estate:-55451', 'tabellen story');
  v_cs := pg_temp.th_syntetisk('eksempel', 'INSERT INTO public.story_kilde(story_id, source_id) VALUES (-55541, -55441)');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), '', 'tabellen story_kilde tæller ikke med');

  -- haendelse: den levende rækkes subjekt; subjektet står ikke i foer/efter.
  INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (-55513, 'person', -55402, -55441, 'Eksempeltekst');
  INSERT INTO public.haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, klausul) VALUES (-55551, 'person', -55402, -55513, 'eks', 'Eksempelklausul');
  v_cs := pg_temp.th_syntetisk('eksempel', $q$UPDATE public.haendelse SET feed_status = 'skjult' WHERE id = -55551$q$);
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'person:-55402', 'tabellen haendelse (levende)');
  v_cs2 := pg_temp.th_som(format('SELECT public.red_set_haendelse_status(-55551, %L)', 'interessant'));
  DELETE FROM public.haendelse WHERE id = -55551;
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), '', 'tabellen haendelse (slettet, sættet uden subjekt)');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs2), 'person:-55402', 'tabellen haendelse (slettet: sættets eget subjekt)');

  INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55522, 'person', -55402, 'estate', -55451, 'panthaver');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel', 'UPDATE public.relation SET objekt_id = -55454 WHERE id = -55522')),
    'estate:-55451 estate:-55454 person:-55402', 'tabellen relation (begge ender, før og efter)');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    $q$INSERT INTO public.note(id, target_type, target_id, indhold) VALUES (-55561, 'relation', -55522, 'Eksempelnote')$q$)),
    'estate:-55454 person:-55402', 'tabellen note på en relation');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    $q$INSERT INTO public.note(id, target_type, target_id, indhold) VALUES (-55562, 'fact', -55482, 'Eksempelnote')$q$)),
    'person:-55402', 'tabellen note på et faktum');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    $q$INSERT INTO public.note(id, target_type, target_id, indhold) VALUES (-55563, 'family', -55411, 'Eksempelnote')$q$)),
    'family:-55411', 'tabellen note på posten selv');

  -- citation: via påstanden til målet, også når påstand, konklusion og relation er slettet i et senere sæt.
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55495, 'relation', -55522, 'panthaver');
  v_cs := pg_temp.th_syntetisk('eksempel', 'INSERT INTO public.citation(id, assertion_id, source_id) VALUES (-55571, -55495, -55441)');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'estate:-55454 person:-55402', 'tabellen citation (kilden tæller ikke med)');
  PERFORM pg_temp.th_syntetisk('eksempel', $q$DELETE FROM public.note WHERE target_type = 'relation' AND target_id = -55522;
    DELETE FROM public.citation WHERE id = -55571; DELETE FROM public.assertion WHERE id = -55495;
    DELETE FROM public.relation WHERE id = -55522$q$);
  -- Relationen flyttede fra -55451 til -55454: et slettet mål læses fra både foer og efter, så begge godser er med.
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'estate:-55451 estate:-55454 person:-55402', 'tabellen citation (slettet påstand og relation)');

  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    $q$INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55411, -55402, 'partner')$q$)),
    'family:-55411 person:-55402', 'tabellen family_member');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    'INSERT INTO public.person_external_id(person_id, source_id) VALUES (-55402, -55441)')),
    'person:-55402', 'tabellen person_external_id');
  PERFORM pg_temp.th_lig(pg_temp.th_poster((SELECT cs FROM th_kaldested WHERE navn = 'red_promote_placement_memberships')),
    'person:-55403', 'tabellen person_*_membership');
  PERFORM pg_temp.th_lig(pg_temp.th_poster(pg_temp.th_syntetisk('eksempel',
    $q$UPDATE public.lineage SET navn = 'Eksempellinjen II' WHERE id = -55472; UPDATE public.slaegt SET status = 'inactive' WHERE id = -55471;
       INSERT INTO public.coat_of_arms(id, blasonering) VALUES (-55581, 'Eksempelskjold')$q$)),
    'coat_of_arms:-55581 lineage:-55472 slaegt:-55471', 'tabellen postens egen tabel');
  -- Hver af de ti posttyper kan slås op.
  PERFORM pg_temp.th_saet((SELECT max(change_set_id) FROM public.change_event WHERE tabel = 'coat_of_arms'), t.ty, t.id, 'tabellen (opslag)')
    FROM (VALUES ('coat_of_arms', -55581::bigint), ('lineage', -55472), ('slaegt', -55471)) t(ty, id);
END
$tabellen$;

-- ---------- publicering: et sæt med kun en publicering af personens biografi (uden subjekt og hændelser) ----------
DO $publicering$
DECLARE v_cs bigint; v_ev uuid := gen_random_uuid(); v_saet jsonb; v_state jsonb;
BEGIN
  v_cs := pg_temp.th_syntetisk('narrative_record_contract_cutover', 'SELECT 1');
  -- En opdigtet publiceringshændelse med sin række over udgivne tekster (triggere og fremmednøgler er slået fra, mens rækkerne indsættes).
  SET LOCAL session_replication_role = replica;
  v_state := private.narrative_legacy_candidate_publication_state(-55513, -55441, v_ev);
  INSERT INTO private.narrative_legacy_publication(legacy_publication_ref, narrative_id, source_id, baseline_state, baseline_sha256, status, latest_event_id)
    VALUES (v_ev, -55513, -55441, v_state, encode(extensions.digest(v_state::text, 'sha256'), 'hex'), 'grandfathered_publication', v_ev);
  INSERT INTO private.narrative_publication_event(id, change_set_id, stream_ref, stream_version, event_type, narrative_id, source_id,
    legacy_publication_ref, decision_basis, before_state, after_state, before_state_sha256, after_state_sha256, decided_by_name)
  VALUES (v_ev, v_cs, v_ev, 1, 'baseline', -55513, -55441, v_ev, 'eksempel', '{}', '{}', repeat('a',64), repeat('b',64), 'Eksempel');
  SET LOCAL session_replication_role = origin;
  v_saet := pg_temp.th_saet(v_cs, 'person', -55402, 'publicering');
  PERFORM pg_temp.th_lig(v_saet->>'poster', '[{"id": -55402, "navn": "Bo Eksempel", "type": "person"}]', 'publicering (poster)');
  PERFORM pg_temp.th_lig(v_saet#>>'{tekstpublicering,0,event_id}', v_ev::text, 'publicering (tekstpublicering)');
  PERFORM pg_temp.th_ikke(v_cs, 'person', -55401, 'publicering');
END
$publicering$;

-- ---------- ejerforhold_begge_ender ----------
DO $ejerforhold$
DECLARE r record; v_slet bigint; v_cs bigint; v_foerst boolean := true;
BEGIN
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_tilfoej_ejerforhold(-55408, -55451, %L, %L, -55441, NULL, %L)',
    'ejer', '1700-1710', 'Eksempelgård, købt 1700'));
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_relation(%s)', r.svar));
  IF EXISTS (SELECT 1 FROM public.relation WHERE id = r.svar::bigint) THEN RAISE EXCEPTION 'TILLID_HISTORIK ejerforhold: relationen står endnu'; END IF;
  FOREACH v_cs IN ARRAY ARRAY[r.cs, v_slet] LOOP
    PERFORM pg_temp.th_saet(v_cs, 'person', -55408, 'ejerforhold_begge_ender');
    PERFORM pg_temp.th_lig(pg_temp.th_saet(v_cs, 'estate', -55451, 'ejerforhold_begge_ender')->>'antal_poster', '2', 'ejerforhold_begge_ender (antal)');
  END LOOP;
END
$ejerforhold$;

-- ---------- slettet_faktum: oplysningen og bagefter faktaet slettes; sættene findes stadig på personen ----------
DO $slettet_faktum$
DECLARE r record; v_tilfoej bigint; v_slet bigint; v_fakta bigint; v_cs bigint;
BEGIN
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55484, 'person', -55403, 'erhverv');
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_tilfoej_oplysning(-55484, %L)->>%L', 'eksempelerhverv', 'assertion_id'));
  v_tilfoej := r.cs;
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_oplysning(%s)', r.svar));
  v_fakta := pg_temp.th_syntetisk('eksempel', 'DELETE FROM public.fact WHERE id = -55484');
  IF EXISTS (SELECT 1 FROM public.fact WHERE id = -55484) THEN RAISE EXCEPTION 'TILLID_HISTORIK slettet_faktum: faktaet står endnu'; END IF;
  FOREACH v_cs IN ARRAY ARRAY[v_tilfoej, v_slet, v_fakta] LOOP
    PERFORM pg_temp.th_saet(v_cs, 'person', -55403, 'slettet_faktum');
  END LOOP;
END
$slettet_faktum$;

-- ---------- fortrydelse_foelger: fortrydelsen af et sæt uden subjekt står på samme post med samme poster ----------
DO $fortrydelse$
DECLARE r record; v_fortryd bigint; v_orig jsonb; v_ny jsonb;
BEGIN
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_tilfoej_oplysning(-55481, %L)->>%L', 'fjerde eksempeltitel', 'assertion_id'));
  IF pg_temp.th_saet(r.cs, 'person', -55401, 'fortrydelse_foelger')->>'reverteret_af' IS NOT NULL THEN
    RAISE EXCEPTION 'TILLID_HISTORIK fortrydelse_foelger: reverteret_af er sat før fortrydelsen';
  END IF;
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', r.cs));
  SELECT id INTO STRICT v_fortryd FROM public.change_set WHERE reverterer_id = r.cs AND subjekt_id IS NULL;
  v_orig := pg_temp.th_saet(r.cs, 'person', -55401, 'fortrydelse_foelger (originalen)');
  v_ny := pg_temp.th_saet(v_fortryd, 'person', -55401, 'fortrydelse_foelger (fortrydelsen)');
  PERFORM pg_temp.th_lig(v_orig->>'reverteret_af', v_fortryd::text, 'fortrydelse_foelger (reverteret_af)');
  PERFORM pg_temp.th_lig(v_ny->>'reverterer_id', r.cs::text, 'fortrydelse_foelger (reverterer_id)');
  PERFORM pg_temp.th_lig(v_ny->>'poster', v_orig->>'poster', 'fortrydelse_foelger (poster)');
  PERFORM pg_temp.th_lig(v_ny->>'antal_poster', '1', 'fortrydelse_foelger (antal)');
END
$fortrydelse$;

-- ---------- sted_med_gods: godsernes sæt findes på stedet (sted_id og godssted_id), andre godsers ikke ----------
DO $sted_med_gods$
DECLARE v_a bigint; v_b bigint; v_c bigint;
BEGIN
  -- Et faktum på godset: hverken sættets subjekt eller dets hændelser nævner stedet.
  v_a := pg_temp.th_som(format('SELECT public.red_opret_fakta(%L, -55452, %L, %L)', 'estate', 'note', 'eksempel'));
  v_b := pg_temp.th_som(format('SELECT public.red_opret_fakta(%L, -55453, %L, %L)', 'estate', 'note', 'eksempel'));
  v_c := pg_temp.th_som(format('SELECT public.red_opret_fakta(%L, -55451, %L, %L)', 'estate', 'note', 'eksempel'));
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_a), 'estate:-55452', 'sted_med_gods (præmis)');
  PERFORM pg_temp.th_saet(v_a, 'place', -55431, 'sted_med_gods (sted_id)');
  PERFORM pg_temp.th_saet(v_b, 'place', -55431, 'sted_med_gods (godssted_id)');
  PERFORM pg_temp.th_ikke(v_c, 'place', -55431, 'sted_med_gods (et andet gods)');
  PERFORM pg_temp.th_ikke(v_a, 'place', -55434, 'sted_med_gods (et andet sted)');
END
$sted_med_gods$;

-- ---------- antal_poster: to personer, ét gods og én familie i ét sæt; familien tæller ikke med ----------
DO $antal_poster$
DECLARE v_cs bigint; v_saet jsonb;
BEGIN
  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES
      ('person', -55401, 'note'), ('estate', -55451, 'note'), ('person', -55402, 'note'), ('family', -55411, 'note')$q$);
  -- navn = visning_fuldt_navn, ellers visning_navn.
  UPDATE public.person SET visning_fuldt_navn = 'Anna Eksempel Eksempelsen' WHERE id = -55401;
  UPDATE public.person SET visning_fuldt_navn = NULL WHERE id = -55402;
  v_saet := pg_temp.th_saet(v_cs, 'family', -55411, 'antal_poster');
  PERFORM pg_temp.th_lig(v_saet->>'antal_poster', '3', 'antal_poster');
  PERFORM pg_temp.th_lig(v_saet->>'poster', '[{"id": -55451, "navn": "Eksempelgård", "type": "estate"}, '
    || '{"id": -55402, "navn": "Bo Eksempel", "type": "person"}, {"id": -55401, "navn": "Anna Eksempel Eksempelsen", "type": "person"}]',
    'antal_poster (poster)');
  -- Kontraktens nøgler, præcis disse; resuméet er ikke med.
  PERFORM pg_temp.th_lig((SELECT string_agg(k, ',' ORDER BY k COLLATE "C") FROM jsonb_object_keys(v_saet) k),
    'aktoer,antal_linjer,antal_poster,handling,id,linjer,operation,poster,renset,reverterer_id,reverteret_af,tekstpublicering,tidspunkt', 'antal_poster (nøgler)');
END
$antal_poster$;

-- ---------- slettet_post_udelades ----------
DO $slettet_post$
DECLARE v_tom bigint; v_blandet bigint; v_haend bigint; v_slet bigint; v_saet jsonb;
BEGIN
  INSERT INTO public.change_set(operation, actor_navn, subjekt_type, subjekt_id) VALUES ('eksempel', 'Eksempel', 'person', -999999) RETURNING id INTO v_tom;
  PERFORM pg_temp.th_lig(pg_temp.th_hist('person', -999999)::text, '{"saet": [], "naeste_foer_id": null}', 'slettet_post_udelades (tomt)');

  INSERT INTO public.change_set(operation, actor_navn, subjekt_type, subjekt_id) VALUES ('eksempel', 'Eksempel', 'person', -999998) RETURNING id INTO v_blandet;
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter) VALUES (v_blandet, 1, 'fact', '{"id": -999001}', 'INSERT', NULL,
    '{"id": -999001, "subjekt_type": "person", "subjekt_id": -55401, "faktatype": "note", "sted_id": null}');
  v_saet := pg_temp.th_saet(v_blandet, 'person', -55401, 'slettet_post_udelades (blandet)');
  PERFORM pg_temp.th_lig(v_saet->>'antal_poster', '1', 'slettet_post_udelades (antal)');
  IF strpos(v_saet->>'poster', '-999998') > 0 THEN RAISE EXCEPTION 'TILLID_HISTORIK slettet_post_udelades: -999998 står i poster'; END IF;
  PERFORM pg_temp.th_lig(pg_temp.th_hist('person', -999998)->>'saet', '[]', 'slettet_post_udelades (blandet, det slettede subjekt)');

  -- En slettet hændelse arver sættets eget subjekt, men kun når det findes: ellers var et slettet id igen en vej til sættet.
  INSERT INTO public.change_set(operation, actor_navn, subjekt_type, subjekt_id) VALUES ('eksempel', 'Eksempel', 'person', -999997) RETURNING id INTO v_haend;
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter) VALUES (v_haend, 1, 'haendelse', '{"id": -999002}', 'UPDATE',
    '{"id": -999002, "feed_status": "kandidat"}', '{"id": -999002, "feed_status": "skjult"}');
  PERFORM pg_temp.th_lig(pg_temp.th_hist('person', -999997)->>'saet', '[]', 'slettet_post_udelades (hændelse)');

  -- En almindelig sletning logger person-DELETE: sættet findes stadig via hændelsen, men personen står ikke i poster.
  v_slet := pg_temp.th_som('SELECT public.red_slet_person(-55409)');
  IF NOT EXISTS (SELECT 1 FROM public.change_event WHERE change_set_id = v_slet AND tabel = 'person' AND op = 'DELETE')
     OR EXISTS (SELECT 1 FROM public.person WHERE id = -55409) THEN
    RAISE EXCEPTION 'TILLID_HISTORIK slettet_post_udelades: red_slet_person loggede ingen person-DELETE';
  END IF;
  PERFORM pg_temp.th_lig(pg_temp.th_saet(v_slet, 'person', -55409, 'slettet_post_udelades (sletningen)')->>'poster', '[]',
    'slettet_post_udelades (sletningens poster)');
END
$slettet_post$;

-- ---------- side_og_cursor: 7 sæt, 3 ad gangen; det næstældste er en fortrydelse og cursoren til sidste side ----------
DO $side_og_cursor$
DECLARE v_alle bigint[] := '{}'; v_set bigint[] := '{}'; v_foer bigint; h jsonb; v_antal int[] := '{}'; i int;
BEGIN
  INSERT INTO public.person(id, levende, koen) VALUES (-55410, false, 'ukendt');
  FOR i IN 1..7 LOOP
    IF i = 2 THEN
      PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_alle[1]));
      v_alle := (SELECT cs.id FROM public.change_set cs WHERE cs.reverterer_id = v_alle[1]) || v_alle;
    ELSE
      v_alle := pg_temp.th_som(format('SELECT public.red_set_koen(-55410, %L)', CASE WHEN i % 2 = 1 THEN 'mand' ELSE 'kvinde' END)) || v_alle;
    END IF;
  END LOOP;
  LOOP
    h := pg_temp.th_hist('person', -55410, v_foer, 3);
    v_antal := v_antal || jsonb_array_length(h->'saet');
    v_set := v_set || pg_temp.th_ids(h);
    v_foer := (h->>'naeste_foer_id')::bigint;
    EXIT WHEN v_foer IS NULL OR cardinality(v_antal) > 5;
    PERFORM pg_temp.th_lig(v_foer::text, v_set[cardinality(v_set)]::text, 'side_og_cursor (cursoren er sidens sidste id)');
  END LOOP;
  PERFORM pg_temp.th_lig(v_antal::text, '{3,3,1}', 'side_og_cursor (sider)');
  PERFORM pg_temp.th_lig(v_set::text, v_alle::text, 'side_og_cursor (faldende, uden dubletter og huller)');
  -- En fuld sidste side har ingen næste.
  PERFORM pg_temp.th_lig(pg_temp.th_hist('person', -55410, NULL, 7)->>'naeste_foer_id', NULL, 'side_og_cursor (præcis 7)');
END
$side_og_cursor$;

-- ---------- graenser_og_roller ----------
DO $graenser_og_roller$
DECLARE k text; v_sql text; v_state text; f text; ro text;
BEGIN
  FOR v_sql IN SELECT x FROM (VALUES ('SELECT public.red_historik(''person'', -55401, NULL, 0)'), ('SELECT public.red_historik(''person'', -55401, NULL, 201)'),
      ('SELECT public.red_historik(''person'', -55401, NULL, NULL)'), ('SELECT public.red_historik(''fact'', -55481)'),
      ('SELECT public.red_historik(NULL, -55401)'), ('SELECT public.red_historik(''person'', NULL)')) t(x) LOOP
    v_state := NULL;
    BEGIN PERFORM pg_temp.th_som(v_sql); EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; END;
    PERFORM pg_temp.th_lig(v_state, '22023', 'graenser_og_roller ' || v_sql);
  END LOOP;
  -- Kaldet står i FROM: km_antal tæller rækker, og et STABLE-kald i SELECT-listen ville aldrig blive udført.
  FOREACH k IN ARRAY ARRAY['gaest','uden_profil','medlem'] LOOP
    v_state := NULL;
    BEGIN PERFORM pg_temp.km_antal(k, 'SELECT * FROM public.red_historik(''person'', -55401)'); EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; END;
    PERFORM pg_temp.th_lig(v_state, '42501', 'graenser_og_roller som ' || k);
  END LOOP;
  -- authenticated uden uid (auth.uid() er NULL).
  v_state := NULL;
  BEGIN
    SET LOCAL ROLE authenticated;
    PERFORM public.red_historik('person', -55401);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; END;
  RESET ROLE;
  PERFORM pg_temp.th_lig(v_state, '42501', 'graenser_og_roller uden uid');
  PERFORM pg_temp.th_lig(pg_temp.km_antal('redaktion', 'SELECT * FROM public.red_historik(''person'', -55401)')::text, '1', 'graenser_og_roller som redaktion');
  -- Hjælperne er lukket for alle klientroller; anon kan heller ikke kalde den offentlige funktion.
  FOREACH ro IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    FOR f IN SELECT p.oid::regprocedure::text FROM pg_proc p WHERE p.pronamespace = 'private'::regnamespace AND p.proname LIKE 'historik\_%' LOOP
      IF has_function_privilege(ro, f, 'EXECUTE') THEN RAISE EXCEPTION 'TILLID_HISTORIK graenser_og_roller: % kan kalde %', ro, f; END IF;
    END LOOP;
  END LOOP;
END
$graenser_og_roller$;

-- ---------- saet_for_post_facit: de fundne sæt er dem, historik_event_poster kender ----------
-- Opslaget går fra posten til dens hændelser og har derfor sin egen udgave af reglerne. Her holdes det for hver post i
-- loggen og i tabellerne op mod reglerne læst den anden vej: alle hændelsers poster.
DO $saet_for_post_facit$
DECLARE v_forskel text; v_antal int; v_cs bigint;
BEGIN
  -- To opslag, der ellers kun prøves på slettede rækker: en levende hændelse i et sæt uden subjekt, og feedkort, hvis person
  -- eller familie først kendes gennem historien (story:) eller hændelsen (arkiv:).
  INSERT INTO public.haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, klausul) VALUES (-55552, 'person', -55402, -55513, 'eks2', 'Eksempelklausul');
  INSERT INTO public.story(id, subjekt_type, subjekt_id, tekst, skabt_af)
    VALUES (-55542, 'family', -55411, 'Eksempelhistorie', '11000000-0000-0000-0000-00000000ca03');
  v_cs := pg_temp.th_syntetisk('eksempel', $q$UPDATE public.haendelse SET feed_status = 'skjult' WHERE id = -55552$q$);
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'person:-55402', 'saet_for_post_facit (levende hændelse, sæt uden subjekt)');
  v_cs := pg_temp.th_som(format('SELECT public.red_set_feed_pin(%L, %L)', 'story:-55542', 'pin'));
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'family:-55411', 'saet_for_post_facit (story:-kort)');
  v_cs := pg_temp.th_som(format('SELECT public.red_set_feed_pin(%L, %L)', 'arkiv:-55552', 'pin'));
  PERFORM pg_temp.th_lig(pg_temp.th_poster(v_cs), 'person:-55402', 'saet_for_post_facit (arkiv:-kort)');
  -- Familien og hændelsen mangler ellers i loggen.
  PERFORM pg_temp.th_syntetisk('eksempel', $q$UPDATE public.family SET type = 'forbindelse' WHERE id = -55411$q$);
  -- Mindst én hændelse i hver af de 26 kortlagte tabeller, ellers siger ligheden nedenfor intet om tabellen.
  PERFORM pg_temp.th_lig((SELECT string_agg(t.x, ' ' ORDER BY t.x) FROM unnest(ARRAY['person','estate','family','organisation','place',
      'source','coat_of_arms','media','lineage','slaegt','haendelse','fact','narrative','story','relation','assertion','conclusion','note',
      'citation','fact_stedform','place_navneform','family_member','person_external_id','person_slaegt_membership',
      'person_lineage_membership','feed_pin']) t(x) WHERE NOT EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.tabel = t.x)),
    NULL, 'saet_for_post_facit (tabeller uden hændelser)');
  -- Uden de slettede mål ville sammenligningen ikke prøve den svære del.
  PERFORM pg_temp.th_lig((SELECT string_agg(DISTINCT ce.tabel, ' ' ORDER BY ce.tabel) FROM public.change_event ce
    WHERE ce.op = 'DELETE' AND ce.tabel IN ('fact','relation','place_navneform','assertion','haendelse','citation')),
    'assertion citation fact place_navneform relation', 'saet_for_post_facit (slettede mål)');
  WITH RECURSIVE ep AS MATERIALIZED (
    SELECT DISTINCT h.change_set_id AS cs, h.post_type AS t, h.post_id AS i FROM private.historik_event_poster(NULL) h
  ), alle AS MATERIALIZED (
    SELECT ep.t, ep.i FROM ep
    UNION SELECT cs.subjekt_type, cs.subjekt_id FROM public.change_set cs WHERE cs.subjekt_id IS NOT NULL
    UNION SELECT 'person', x.id FROM public.person x UNION SELECT 'estate', x.id FROM public.estate x UNION SELECT 'place', x.id FROM public.place x
  ), post AS (
    SELECT a.t, a.i, a.t AS pt, a.i AS pi, private.historik_post_findes(a.t, a.i) AS findes FROM alle a
    UNION ALL
    SELECT a.t, a.i, 'estate', e.id, true FROM alle a JOIN public.estate e ON a.t = 'place' AND a.i IN (e.sted_id, e.godssted_id)
  ), facit(t, i, cs) AS (
    (SELECT post.t, post.i, ep.cs FROM post JOIN ep ON ep.t = post.pt AND ep.i = post.pi
     UNION
     SELECT post.t, post.i, cs.id FROM post JOIN public.change_set cs ON cs.subjekt_type = post.pt AND cs.subjekt_id = post.pi WHERE post.findes
     UNION
     SELECT 'person', n.subjekt_id, ev.change_set_id FROM private.narrative_publication_event ev JOIN public.narrative n ON n.id = ev.narrative_id
      WHERE n.subjekt_type = 'person')
    UNION
    SELECT facit.t, facit.i, f.id FROM facit JOIN public.change_set f ON f.reverterer_id = facit.cs
  ), fundet AS (
    SELECT a.t, a.i, h.change_set_id AS cs FROM alle a CROSS JOIN LATERAL private.historik_saet_for_post(a.t, a.i) h
  )
  SELECT string_agg(format('%s:%s sæt %s %s', coalesce(facit.t, fundet.t), coalesce(facit.i, fundet.i), coalesce(facit.cs, fundet.cs),
           CASE WHEN fundet.cs IS NULL THEN 'mangler' ELSE 'er for meget' END), ', ') FILTER (WHERE facit.cs IS NULL OR fundet.cs IS NULL),
         count(*) FILTER (WHERE facit.cs = fundet.cs)
    INTO v_forskel, v_antal
    FROM facit FULL JOIN fundet ON fundet.t = facit.t AND fundet.i = facit.i AND fundet.cs = facit.cs;
  PERFORM pg_temp.th_lig(v_forskel, NULL, 'saet_for_post_facit');
  IF v_antal < 50 THEN RAISE EXCEPTION 'TILLID_HISTORIK saet_for_post_facit: kun % fund at sammenligne', v_antal; END IF;
END
$saet_for_post_facit$;

-- ---------- ingen_dataaendring: 20 kald ændrer hverken katalog, ændringssæt eller hændelser ----------
CREATE FUNCTION pg_temp.th_tilstand() RETURNS text LANGUAGE sql AS $f$
  SELECT concat_ws('/',
    (SELECT md5(string_agg(concat_ws(' ', c.oid, c.relname, c.relkind), ',' ORDER BY c.oid)) FROM pg_class c),
    (SELECT md5(string_agg(concat_ws(' ', p.oid, p.proname, md5(p.prosrc), p.proacl), ',' ORDER BY p.oid)) FROM pg_proc p),
    (SELECT count(*) || md5(string_agg(cs::text, ',' ORDER BY cs.id)) FROM public.change_set cs),
    (SELECT count(*) || md5(string_agg(ce::text, ',' ORDER BY ce.id)) FROM public.change_event ce));
$f$;
DO $ingen_dataaendring$
DECLARE v_foer text := pg_temp.th_tilstand(); i int;
BEGIN
  FOR i IN 1..10 LOOP
    PERFORM pg_temp.th_hist('person', -55401);
    PERFORM pg_temp.th_hist('place', -55431, NULL, 5);
  END LOOP;
  PERFORM pg_temp.th_lig(pg_temp.th_tilstand(), v_foer, 'ingen_dataaendring');
END
$ingen_dataaendring$;

\endif

\if :g_linjer

-- Linjerne som tekst: »slags OP felt: foer → efter«, adskilt af » | «; ∅ er null.
CREATE FUNCTION pg_temp.th_tekst(p_linjer jsonb) RETURNS text LANGUAGE sql AS $f$
  SELECT coalesce(string_agg(format('%s %s %s: %s → %s', x.l->>'slags', x.l->>'op', x.l->>'felt', coalesce(x.l->>'foer', '∅'), coalesce(x.l->>'efter', '∅')),
                             ' | ' ORDER BY x.nr), '')
    FROM jsonb_array_elements(p_linjer) WITH ORDINALITY x(l, nr);
$f$;

-- Hvad linjerne handler om: »om/modpart«, adskilt af » | «; ∅ er null.
CREATE FUNCTION pg_temp.th_om(p_linjer jsonb) RETURNS text LANGUAGE sql AS $f$
  SELECT coalesce(string_agg(format('%s/%s', coalesce(x.l->>'om', '∅'), coalesce(x.l->>'modpart', '∅')), ' | ' ORDER BY x.nr), '')
    FROM jsonb_array_elements(p_linjer) WITH ORDINALITY x(l, nr);
$f$;

-- Et sæts linjer, som posten viser dem i red_historik; antal_linjer skal passe, og private.historik_linjer skal svare det samme.
-- Hver linje har præcis Kontraktens nøgler, og en linje om en oplysning eller en relation siger altid, hvad den handler om.
CREATE FUNCTION pg_temp.th_linjer(p_cs bigint, p_type text, p_id bigint, p_forventet text, p_hvad text, p_om text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v jsonb := pg_temp.th_saet(p_cs, p_type, p_id, p_hvad); l jsonb;
BEGIN
  FOR l IN SELECT x FROM jsonb_array_elements(v->'linjer') x LOOP
    PERFORM pg_temp.th_lig((SELECT string_agg(k, ',' ORDER BY k COLLATE "C") FROM jsonb_object_keys(l) k), 'efter,felt,foer,modpart,om,op,slags', p_hvad || ' (nøgler)');
    IF l->>'slags' IN ('oplysning','relation') AND l->>'om' IS NULL THEN RAISE EXCEPTION 'TILLID_HISTORIK %: linjen siger ikke, hvad den handler om: %', p_hvad, l; END IF;
  END LOOP;
  IF p_om IS NOT NULL THEN PERFORM pg_temp.th_lig(pg_temp.th_om(v->'linjer'), p_om, p_hvad || ' (om/modpart)'); END IF;
  PERFORM pg_temp.th_lig(pg_temp.th_tekst(v->'linjer'), p_forventet, p_hvad);
  PERFORM pg_temp.th_lig(v->>'antal_linjer', jsonb_array_length(v->'linjer')::text, p_hvad || ' (antal)');
  PERFORM pg_temp.th_lig(private.historik_linjer(p_cs, p_type, p_id)::text,
    jsonb_build_object('linjer', v->'linjer', 'antal_linjer', v->'antal_linjer')::text, p_hvad || ' (historik_linjer)');
END
$f$;

-- »Ret læsefejl« med den rigtige skriver; det forventede billede læses af rækken, som skærmen viser den.
CREATE FUNCTION pg_temp.th_ocr(p_id bigint, p_ny jsonb) RETURNS text LANGUAGE sql AS $f$
  SELECT format('SELECT public.red_ret_ocr_paastand(%s, %L::jsonb, %L::jsonb);', a.id, jsonb_build_object('fact_id', f.id, 'faktatype', f.faktatype,
           'vaerdi_tekst', a.vaerdi_tekst, 'date_raw', a.date_raw, 'valgt_assertion_id', (SELECT c.valgt_assertion_id FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id),
           'citation_sources', (SELECT jsonb_agg(DISTINCT ci.source_id) FROM public.citation ci WHERE ci.assertion_id = a.id)), p_ny)
    FROM public.assertion a JOIN public.fact f ON a.target_type = 'fact' AND f.id = a.target_id WHERE a.id = p_id;
$f$;
CREATE FUNCTION pg_temp.th_dato(p_raw text, p_min date, p_max date) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('date_raw', p_raw, 'date_min', p_min, 'date_max', p_max, 'date_qualifier', NULL, 'date_certainty', NULL);
$f$;

INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55601, 'person', -55403, 'død'), (-55602, 'person', -55403, 'erhverv'),
  (-55603, 'person', -55403, 'titel');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_min, date_max, date_raw, uforanderlig) VALUES
  (-55611, 'fact', -55601, '1760', '1760-01-01', '1760-12-31', '1760', true), (-55612, 'fact', -55602, 'eksempelerhverv', NULL, NULL, NULL, true),
  (-55613, 'fact', -55603, 'eksempeltitel', NULL, NULL, NULL, true);
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-55621, 'fact', -55601, -55611, 'afklaret'),
  (-55622, 'fact', -55602, -55612, 'afklaret'), (-55623, 'fact', -55603, -55613, 'afklaret');
INSERT INTO public.citation(assertion_id, source_id) VALUES (-55611, -55441), (-55612, -55441), (-55613, -55441);

-- ---------- historik_dato ----------
DO $historik_dato$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('1760-01-01'::date, '1760-12-31'::date, NULL::text, '1760'), ('1761-03-04', '1761-03-04', NULL, '1761-03-04'),
      ('1761-03-04', '1761-05-06', NULL, '1761-03-04–1761-05-06'), ('1761-03-04', '1761-05-06', 'between', '1761-03-04–1761-05-06'),
      ('1760-01-01', '1760-12-31', 'about', 'ca. 1760'), ('1760-01-01', '1760-12-31', 'before', 'før 1760'),
      ('1760-01-01', '1760-12-31', 'after', 'efter 1760'), ('1760-01-01', '1760-12-31', 'floruit', 'fl. 1760'),
      ('1760-01-01', '1760-12-31', 'exact', '1760'), (NULL, NULL, 'about', NULL), (NULL, NULL, NULL, NULL),
      -- Flere hele år, og åbne sider (»før 1261« har ingen nedre grænse).
      ('1760-01-01', '1762-12-31', NULL, '1760–1762'), ('1760-01-01', '1762-11-30', NULL, '1760-01-01–1762-11-30'),
      (NULL, '1261-12-31', 'before', 'før 1261'), (NULL, '1261-07-26', 'before', 'før 1261-07-26'), ('1261-01-01', NULL, 'after', 'efter 1261'),
      ('1700-01-01', NULL, 'open_end', '1700–'), (NULL, '1710-12-31', 'open_start', '–1710'), ('0900-01-01', '0900-12-31', NULL, '900')
    ) t(mi, ma, q, forventet) LOOP
    PERFORM pg_temp.th_lig(private.historik_dato(r.mi, r.ma, r.q), r.forventet, format('historik_dato(%s, %s, %s)', r.mi, r.ma, r.q));
  END LOOP;
END
$historik_dato$;

-- ---------- doedsaar: ny påstand, citation og flyttet konklusion giver præcis én linje ----------
DO $doedsaar$
DECLARE v_cs bigint; v_slet bigint; v_ny bigint; r record;
BEGIN
  SELECT * INTO r FROM pg_temp.th_kald($q$public.red_edit_oplysning(-55611, '1761', p_date_raw => '1761', p_date_min => '1761-01-01', p_date_max => '1761-12-31')->>'ny_assertion_id'$q$);
  v_cs := r.cs; v_ny := r.svar::bigint;
  PERFORM pg_temp.th_lig((pg_temp.th_saet(v_cs, 'person', -55403, 'doedsaar')->'linjer')::text,
    '[{"om": "død", "op": "UPDATE", "felt": "død", "foer": "1760", "efter": "1761", "slags": "oplysning", "modpart": null}]', 'doedsaar');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55403, 'oplysning UPDATE død: 1760 → 1761', 'doedsaar');
  -- Rettes bogens påstand siden på stedet, siger det gamle sæt stadig, hvad der stod dengang.
  PERFORM pg_temp.th_linjer(pg_temp.th_som(pg_temp.th_ocr(-55611, pg_temp.th_dato('1759', '1759-01-01', '1759-12-31'))),
    'person', -55403, 'oplysning UPDATE dato: 1760 → 1759', 'doedsaar (rettet på stedet)', 'død/∅');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55403, 'oplysning UPDATE død: 1760 → 1761', 'doedsaar (bagefter)');
  -- Slettes den valgte, viser sættet både, hvad der nu gælder, og hvad der blev slettet.
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_oplysning(%s)', v_ny));
  PERFORM pg_temp.th_linjer(v_slet, 'person', -55403, 'oplysning UPDATE død: 1761 → 1759 | oplysning DELETE død: 1761 → ∅', 'doedsaar (slettet)', 'død/∅ | død/∅');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55403, 'oplysning UPDATE død: 1760 → 1761', 'doedsaar (påstanden er slettet)');
  -- En fortrydelse logger ingen hændelser og har ingen linjer selv.
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_slet));
  PERFORM pg_temp.th_linjer((SELECT id FROM public.change_set WHERE reverterer_id = v_slet), 'person', -55403, '', 'doedsaar (fortrydelsen)');
END
$doedsaar$;

-- ---------- oplysninger: hele skrivere og de typer, hvis tekst må vises ----------
DO $oplysninger$
DECLARE r record; v_type text;
BEGIN
  -- Et nyt faktum er én linje, ikke tre.
  FOREACH v_type IN ARRAY ARRAY['navn','tilnavn','titel','fødenavn','adelsnavn'] LOOP
    PERFORM pg_temp.th_linjer(pg_temp.th_som(format('SELECT public.red_opret_fakta(%L, -55407, %L, %L)', 'person', v_type, 'Eksempelværdi')),
      'person', -55407, format('oplysning INSERT %s: ∅ → Eksempelværdi', v_type), 'oplysninger ' || v_type);
  END LOOP;
  PERFORM pg_temp.th_linjer(pg_temp.th_som($q$SELECT public.red_opret_fakta('person', -55407, 'erhverv', 'eksempelerhverv')$q$),
    'person', -55407, 'oplysning INSERT erhverv: ∅ → ∅', 'oplysninger (erhverv er fritekst)');
  -- En oplysning, der ikke vælges.
  SELECT * INTO r FROM pg_temp.th_kald($q$public.red_tilfoej_oplysning(-55603, 'anden eksempeltitel')->>'assertion_id'$q$);
  PERFORM pg_temp.th_linjer(r.cs, 'person', -55403, 'oplysning INSERT titel: ∅ → anden eksempeltitel', 'oplysninger (kandidat)');
  PERFORM pg_temp.th_linjer(pg_temp.th_som(format('SELECT public.red_set_konklusion(%s)', r.svar)),
    'person', -55403, 'oplysning UPDATE titel: eksempeltitel → anden eksempeltitel', 'oplysninger (valgt)');
  PERFORM pg_temp.th_linjer(pg_temp.th_som('SELECT public.red_tilbagetraek_fakta(-55603)'),
    'person', -55403, 'oplysning UPDATE status: afklaret → tilbagetrukket', 'oplysninger (tilbagetrukket)', 'titel/∅');
  -- »Ret læsefejl« i ét sæt: titlen vises, som den står nu, men ikke læsefejlen; erhvervet er kun »tekst ændret«, ligesom den rå dato alene.
  PERFORM pg_temp.th_linjer(pg_temp.th_som(pg_temp.th_ocr(-55613, '{"vaerdi_tekst": "rettet titel"}') || pg_temp.th_ocr(-55612, '{"vaerdi_tekst": "rettet erhverv"}')
      || pg_temp.th_ocr(-55611, pg_temp.th_dato('aar 1759', '1759-01-01', '1759-12-31'))),
    'person', -55403, 'oplysning UPDATE titel: ∅ → rettet titel | oplysning UPDATE tekst: ∅ → ∅ | oplysning UPDATE tekst: ∅ → ∅', 'oplysninger (på stedet)',
    'titel/∅ | erhverv/∅ | død/∅');
  -- Faktaets sted, og en faktatype, der ændres: erhvervets gamle tekst bliver ikke synlig af, at typen siden hedder titel.
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.fact SET sted_id = -55431 WHERE id = -55601$q$),
    'person', -55403, 'oplysning UPDATE død: ∅ → Eksempelby', 'oplysninger (sted)');
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.fact SET sted_id = -55432 WHERE id = -55601$q$),
    'place', -55432, 'oplysning UPDATE død: Eksempelby → Eksempelstrand', 'oplysninger (set fra stedet)');
  r.cs := pg_temp.th_syntetisk('eksempel', $q$UPDATE public.conclusion SET valgt_assertion_id = NULL WHERE id = -55622$q$);
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.fact SET faktatype = 'titel' WHERE id = -55602$q$),
    'person', -55403, 'oplysning UPDATE faktatype: erhverv → titel', 'oplysninger (faktatype)');
  PERFORM pg_temp.th_linjer(r.cs, 'person', -55403, 'oplysning UPDATE erhverv: ∅ → ∅', 'oplysninger (typen dengang)');
  -- Faktaet er slettet, før dets påstand slettes: typen læses i faktaets sidste hændelse. En vagt forbyder rækkefølgen nu, men
  -- historikken kan rumme den, så hændelserne skrives i hånden.
  INSERT INTO public.change_set(operation, actor_navn) VALUES ('eksempel', 'Eksempel') RETURNING id INTO r.cs;
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter) VALUES
    (r.cs, 1, 'fact', '{"id": -55604}', 'DELETE', '{"id": -55604, "subjekt_type": "person", "subjekt_id": -55403, "faktatype": "tilnavn"}', NULL);
  INSERT INTO public.change_set(operation, actor_navn) VALUES ('eksempel', 'Eksempel') RETURNING id INTO r.cs;
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter) VALUES
    (r.cs, 1, 'assertion', '{"id": -55614}', 'DELETE', '{"id": -55614, "target_type": "fact", "target_id": -55604, "vaerdi_tekst": "den Eksemplariske"}', NULL);
  PERFORM pg_temp.th_linjer(r.cs, 'person', -55403, 'oplysning DELETE tekst: ∅ → ∅', 'oplysninger (faktaet slettet først)', 'tilnavn/∅');
END
$oplysninger$;

-- ---------- slettet_ejerforhold og modpart_slettet ----------
DO $slettet_ejerforhold$
DECLARE r record; v_opret bigint; v_slet bigint;
BEGIN
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_tilfoej_ejerforhold(-55408, -55454, %L, %L, -55441, NULL, %L)', 'ejer', '1700-1710', 'Eksempeldal, købt 1700'));
  v_opret := r.cs;
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_relation(%s)', r.svar));
  PERFORM pg_temp.th_linjer(v_opret, 'person', -55408, 'relation INSERT ejer: ∅ → Eksempeldal', 'slettet_ejerforhold (oprettet)');
  PERFORM pg_temp.th_lig((pg_temp.th_saet(v_slet, 'person', -55408, 'slettet_ejerforhold')->'linjer')::text,
    '[{"om": "ejer", "op": "DELETE", "felt": "ejer", "foer": "Eksempeldal", "efter": null, "slags": "relation", "modpart": "Eksempeldal"}]', 'slettet_ejerforhold');
  -- Fra godset er modparten personen, som ikke har noget navn: null, ikke »en slettet post«.
  PERFORM pg_temp.th_linjer(v_slet, 'estate', -55454, 'relation DELETE ejer: ∅ → ∅', 'slettet_ejerforhold (fra godset, uden navn)');
  UPDATE public.person SET visning_navn = 'Dan Eksempel', visning_fuldt_navn = NULL WHERE id = -55408;
  PERFORM pg_temp.th_linjer(v_slet, 'estate', -55454, 'relation DELETE ejer: Dan Eksempel → ∅', 'slettet_ejerforhold (fra godset)');
  PERFORM pg_temp.th_lig(pg_temp.th_tekst(private.historik_linjer(v_slet, NULL, NULL)->'linjer'), 'relation DELETE ejer: Eksempeldal → ∅', 'slettet_ejerforhold (alle poster)');

  DELETE FROM public.estate WHERE id = -55454;
  PERFORM pg_temp.th_linjer(v_slet, 'person', -55408, 'relation DELETE ejer: en slettet post → ∅', 'modpart_slettet', 'ejer/en slettet post');
  PERFORM pg_temp.th_linjer(v_opret, 'person', -55408, 'relation INSERT ejer: ∅ → en slettet post', 'modpart_slettet (oprettelsen)');
  -- En ukendt posttype er ikke en slettet post; en historisk begivenhed slås op.
  INSERT INTO public.historical_event(id, navn) VALUES (-55631, 'Eksempelslaget');
  v_opret := pg_temp.th_syntetisk('eksempel', $q$
    INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -55408, 'historical_event', -55631, 'deltager'),
      ('person', -55408, 'historical_event', -55632, 'deltager'), ('person', -55408, 'eksempeltype', -1, 'panthaver')$q$);
  PERFORM pg_temp.th_linjer(v_opret, 'person', -55408,
    'relation INSERT deltager: ∅ → Eksempelslaget | relation INSERT deltager: ∅ → en slettet post | relation INSERT panthaver: ∅ → ∅', 'modpart_slettet (typer)',
    'deltager/Eksempelslaget | deltager/en slettet post | panthaver/∅');
END
$slettet_ejerforhold$;

-- ---------- flyttet_forhold: hver ende ser sin egen side af flytningen ----------
DO $flyttet_forhold$
DECLARE v_cs bigint;
BEGIN
  UPDATE public.person SET visning_navn = 'Eva Eksempel' WHERE id = -55406;
  INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55641, 'person', -55406, 'estate', -55451, 'ejer');
  v_cs := pg_temp.th_syntetisk('eksempel', 'UPDATE public.relation SET objekt_id = -55452 WHERE id = -55641');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55406, 'relation UPDATE ejer: Eksempelgård → Eksempelholm', 'flyttet_forhold (personen)', 'ejer/Eksempelholm');
  PERFORM pg_temp.th_linjer(v_cs, 'estate', -55451, 'relation UPDATE ejer: Eva Eksempel → ∅', 'flyttet_forhold (det gamle gods)', 'ejer/Eva Eksempel');
  PERFORM pg_temp.th_linjer(v_cs, 'estate', -55452, 'relation UPDATE ejer: ∅ → Eva Eksempel', 'flyttet_forhold (det nye gods)', 'ejer/Eva Eksempel');
  -- Godset -55452 står på stedet -55431: stedet viser godsets linjer, som det viser dets sæt.
  PERFORM pg_temp.th_linjer(v_cs, 'place', -55431, 'relation UPDATE ejer: Eksempelgård → Eksempelholm', 'flyttet_forhold (godsets sted)', 'ejer/Eksempelholm');
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', 'UPDATE public.relation SET subjekt_id = -55401 WHERE id = -55641'), 'place', -55431,
    'relation UPDATE ejer: Eva Eksempel → Anna Eksempel', 'flyttet_forhold (kun subjektet, set udefra)', 'ejer/Anna Eksempel');
  -- Rolle, periode, sikkerhed og erhvervelse; periodens råtekst er kun »tekst ændret«.
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.relation SET rolle = 'medejer', start_min = '1700-01-01', start_max = '1700-12-31',
      end_min = '1710-01-01', end_max = '1710-12-31', period_type = 'closed', konfidens = 'sikker', erhvervelsesmaade = 'tildelt', periode_raw = '1700-10' WHERE id = -55641$q$),
    'estate', -55452, 'relation UPDATE rolle: ejer → medejer | relation UPDATE periode: ∅ → 1700–1710 | relation UPDATE konfidens: ∅ → sikker | '
    || 'relation UPDATE erhvervelsesmaade: ∅ → tildelt | relation UPDATE tekst: ∅ → ∅', 'flyttet_forhold (felterne)', 'medejer/Anna Eksempel | medejer/Anna Eksempel | medejer/Anna Eksempel | medejer/Anna Eksempel | medejer/Anna Eksempel');
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.relation SET end_min = NULL, end_max = NULL, period_type = 'ongoing' WHERE id = -55641$q$),
    'estate', -55452, 'relation UPDATE periode: 1700–1710 → 1700–', 'flyttet_forhold (åben periode)', 'medejer/Anna Eksempel');
END
$flyttet_forhold$;

-- ---------- titel_med_dato: teksten først, datoen i parentes; en rettet tekst må ikke se ud som »1760 → 1760« ----------
DO $titel_med_dato$
DECLARE r record; v_a bigint;
BEGIN
  SELECT * INTO r FROM pg_temp.th_kald($q$public.red_opret_fakta('person', -55407, 'titel', 'greve', p_date_raw => '1760', p_date_min => '1760-01-01', p_date_max => '1760-12-31')->>'assertion_id'$q$);
  PERFORM pg_temp.th_linjer(r.cs, 'person', -55407, 'oplysning INSERT titel: ∅ → greve (1760)', 'titel_med_dato (ny)', 'titel/∅');
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_edit_oplysning(%s, %L)->>%L', r.svar, 'lensgreve', 'ny_assertion_id'));
  PERFORM pg_temp.th_linjer(r.cs, 'person', -55407, 'oplysning UPDATE titel: greve (1760) → lensgreve (1760)', 'titel_med_dato (rettet)', 'titel/∅');
  v_a := r.svar::bigint;
  PERFORM pg_temp.th_linjer(pg_temp.th_som(format('SELECT public.red_edit_oplysning(%s, %L, p_date_raw => %L)', v_a, 'lensgreve', 'ulæselig')),
    'person', -55407, 'oplysning UPDATE titel: lensgreve (1760) → lensgreve', 'titel_med_dato (datoen blev ikke forstået)');
  -- Uden tekst vises datoen.
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55605, 'person', -55407, 'titel');
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$INSERT INTO public.assertion(id, target_type, target_id, date_min, date_max)
      VALUES (-55615, 'fact', -55605, '1770-01-01', '1770-12-31')$q$), 'person', -55407, 'oplysning INSERT titel: ∅ → 1770', 'titel_med_dato (uden tekst)');
  -- Tekst og dato i samme hændelse er én linje: titlen med sin dato, og for andre typer kun datoen (ikke også »tekst ændret«).
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.assertion SET vaerdi_tekst = 'baron', date_min = '1771-01-01', date_max = '1771-12-31' WHERE id = -55615$q$),
    'person', -55407, 'oplysning UPDATE titel: 1770 → baron (1771)', 'titel_med_dato (begge)', 'titel/∅');
  PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', $q$UPDATE public.assertion SET vaerdi_tekst = '1758', date_raw = '1758', date_min = '1758-01-01', date_max = '1758-12-31' WHERE id = -55611$q$),
    'person', -55403, 'oplysning UPDATE dato: 1759 → 1758', 'titel_med_dato (død, begge)', 'død/∅');
END
$titel_med_dato$;

-- ---------- skjult_tekst: et navn eller en fritekst vises kun, når netop den tekst står i en levende række ----------
-- change_event kan nævne en person, der siden er slettet helt; personsletningens forhåndsvisning ser kun de levende rækker.
DO $skjult_tekst$
DECLARE r record; v_opret bigint; v_ret bigint; v_slet bigint; v_a bigint; v_b bigint; v_navn text; K constant text := 'enke efter Eksempel Slettesen';
BEGIN
  INSERT INTO public.person(id, levende) VALUES (-55720, false);
  -- En almindelig titelrettelse: begge påstande findes, så begge tekster vises.
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_fakta(%L, -55720, %L, %L)->>%L', 'person', 'titel', K, 'assertion_id'));
  v_opret := r.cs; v_a := r.svar::bigint;
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_edit_oplysning(%s, %L, p_date_raw => %L, p_date_min => %L, p_date_max => %L)->>%L', v_a, 'enkefrue', '1770', '1770-01-01', '1770-12-31', 'ny_assertion_id'));
  v_ret := r.cs; v_b := r.svar::bigint;
  PERFORM pg_temp.th_linjer(v_opret, 'person', -55720, format('oplysning INSERT titel: ∅ → %s', K), 'skjult_tekst (oprettet)');
  PERFORM pg_temp.th_linjer(v_ret, 'person', -55720, format('oplysning UPDATE titel: %s → enkefrue (1770)', K), 'skjult_tekst (begge påstande findes)');
  -- Den gamle påstand slettes: kun den levende side vises, og oprettelsen er »tekst ændret«.
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_oplysning(%s)', v_a));
  PERFORM pg_temp.th_linjer(v_opret, 'person', -55720, 'oplysning INSERT tekst: ∅ → ∅', 'skjult_tekst (oprettelsen af den slettede)', 'titel/∅');
  PERFORM pg_temp.th_linjer(v_ret, 'person', -55720, 'oplysning UPDATE titel: ∅ → enkefrue (1770)', 'skjult_tekst (kun foer er skjult)', 'titel/∅');
  PERFORM pg_temp.th_linjer(v_slet, 'person', -55720, 'oplysning DELETE tekst: ∅ → ∅', 'skjult_tekst (sletningen)', 'titel/∅');
  -- Den nye rettes på stedet: læsefejlen vises ikke, datoen gør.
  UPDATE public.assertion SET uforanderlig = true WHERE id = v_b;
  UPDATE public.citation SET source_id = -55441 WHERE assertion_id = v_b;
  v_slet := pg_temp.th_som(pg_temp.th_ocr(v_b, '{"vaerdi_tekst": "enkefru"}'));
  PERFORM pg_temp.th_linjer(v_ret, 'person', -55720, 'oplysning UPDATE titel: ∅ → 1770', 'skjult_tekst (stavefejlen, fra rettelsen)', 'titel/∅');
  PERFORM pg_temp.th_linjer(v_slet, 'person', -55720, 'oplysning UPDATE titel: 1770 → enkefru (1770)', 'skjult_tekst (rettet på stedet)', 'titel/∅');
  -- Fortrydes sletningen, står påstanden der igen, og teksten kan vises.
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_fakta(%L, -55720, %L, %L)->>%L', 'person', 'tilnavn', K, 'assertion_id'));
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_oplysning(%s)', r.svar));
  PERFORM pg_temp.th_linjer(v_slet, 'person', -55720, 'oplysning DELETE tekst: ∅ → ∅', 'skjult_tekst (tilnavnet slettet)');
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_slet));
  PERFORM pg_temp.th_linjer(r.cs, 'person', -55720, format('oplysning INSERT tilnavn: ∅ → %s', K), 'skjult_tekst (sletningen er fortrudt)');

  -- En type og en rolle er også fritekst i basen. De vises kun, når ordet er kendt; rollen også, når en levende påstand har den.
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_opret_fakta(%L, -55720, %L, %L, %L, %L)->>%L', 'person', K, 'x', '1770-01-01', '1770-12-31', 'assertion_id'));
  v_opret := r.cs;
  v_slet := pg_temp.th_som(format('SELECT public.red_slet_oplysning(%s)', r.svar));
  PERFORM pg_temp.th_lig((pg_temp.th_saet(v_opret, 'person', -55720, 'skjult_tekst (typen)')->'linjer')::text,
    '[{"om": null, "op": "INSERT", "felt": "tekst", "foer": null, "efter": null, "slags": "oplysning", "modpart": null}]', 'skjult_tekst (typen, oprettet)');
  IF (pg_temp.th_saet(v_slet, 'person', -55720, 'skjult_tekst (typen)'))::text LIKE '%Slettesen%' THEN RAISE EXCEPTION 'TILLID_HISTORIK skjult_tekst: typen står i sletningen'; END IF;
  SELECT * INTO r FROM pg_temp.th_kald(format('public.red_tilfoej_relation(-55720, %L, -55421, %L)', 'organisation', K));
  v_opret := r.cs;
  v_ret := pg_temp.th_syntetisk('eksempel', format('UPDATE public.relation SET rolle = %L, konfidens = %L WHERE id = %s', 'medlem', 'sikker', r.svar));
  PERFORM pg_temp.th_linjer(v_ret, 'person', -55720, 'relation UPDATE rolle: ∅ → medlem | relation UPDATE konfidens: ∅ → sikker', 'skjult_tekst (rollen rettet)');
  PERFORM pg_temp.th_lig((pg_temp.th_saet(v_opret, 'person', -55720, 'skjult_tekst (rollen)')->'linjer')::text,
    '[{"om": null, "op": "INSERT", "felt": "tekst", "foer": null, "efter": null, "slags": "relation", "modpart": "Eksempelorden"}]', 'skjult_tekst (rollen, oprettet)');
  INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55721, 'person', -55720, 'organisation', -55421, K);
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', -55721, K);
  PERFORM pg_temp.th_linjer(v_opret, 'person', -55720, format('relation INSERT %s: ∅ → Eksempelorden', K), 'skjult_tekst (rollen står i en levende påstand)', K || '/Eksempelorden');

  -- Et navn på en post: det gamle vises ikke, og er posten slettet, vises heller ikke det sidste.
  FOR r IN SELECT * FROM (VALUES ('estate', 'gods', 'navn', 'INSERT INTO public.estate(id, navn, slags) VALUES (-55722, %L, ''gård'')'),
      ('organisation', 'organisation', 'navn', 'INSERT INTO public.organisation(id, navn) VALUES (-55722, %L)'),
      ('place', 'sted', 'navn', 'INSERT INTO public.place(id, navn) VALUES (-55722, %L)'),
      ('place_navneform', 'sted', 'navneform', 'INSERT INTO public.place_navneform(id, place_id, navneform, oprindelse) VALUES (-55722, -55433, %L, ''redaktion'')'),
      ('lineage', 'linje', 'navn', 'INSERT INTO public.lineage(id, source_id, kode, navn) VALUES (-55722, -55441, ''IX'', %L)'),
      ('slaegt', 'slaegt', 'navn', 'INSERT INTO public.slaegt(id, navn, sorteringsnavn, slug) VALUES (-55722, %L, ''Eksempel'', ''eksempelslaegt-55722'')'),
      ('source', 'kilde', 'titel', 'INSERT INTO public.source(id, slags, titel) VALUES (-55722, ''bog'', %L)')) t(tab, slags, kol, dml) LOOP
    v_opret := pg_temp.th_syntetisk('eksempel', format(r.dml, K));
    v_navn := pg_temp.th_tekst(private.historik_linjer(v_opret, NULL, NULL)->'linjer');
    PERFORM pg_temp.th_lig(v_navn, format('%s INSERT %s: ∅ → %s', r.slags, r.kol, K), format('skjult_tekst (%s, oprettet)', r.tab));
    v_ret := pg_temp.th_syntetisk('eksempel', format('UPDATE public.%I SET %I = %L WHERE id = -55722', r.tab, r.kol, 'Eksempelnavnet'));
    PERFORM pg_temp.th_lig(pg_temp.th_tekst(private.historik_linjer(v_opret, NULL, NULL)->'linjer'), format('%s INSERT tekst: ∅ → ∅', r.slags), format('skjult_tekst (%s, omdøbt siden)', r.tab));
    PERFORM pg_temp.th_lig(pg_temp.th_tekst(private.historik_linjer(v_ret, NULL, NULL)->'linjer'), format('%s UPDATE %s: ∅ → Eksempelnavnet', r.slags, r.kol), format('skjult_tekst (%s, omdøbningen)', r.tab));
    v_slet := pg_temp.th_syntetisk('eksempel', format('DELETE FROM public.%I WHERE id = -55722', r.tab));
    PERFORM pg_temp.th_lig(pg_temp.th_tekst(private.historik_linjer(v_ret, NULL, NULL)->'linjer') || ' | ' || pg_temp.th_tekst(private.historik_linjer(v_slet, NULL, NULL)->'linjer'),
      format('%1$s UPDATE tekst: ∅ → ∅ | %1$s DELETE tekst: ∅ → ∅', r.slags), format('skjult_tekst (%s, slettet)', r.tab));
  END LOOP;
END
$skjult_tekst$;

-- ---------- om_og_modpart: linjerne kan skelnes, også når felt er et kolonnenavn ----------
DO $om_og_modpart$
DECLARE r record; v_cs bigint; v_union bigint; v_barn bigint; v_slet bigint;
BEGIN
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55606, 'person', -55403, 'fødsel');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_min, date_max, date_raw, uforanderlig)
    VALUES (-55616, 'fact', -55606, '1700', '1700-01-01', '1700-12-31', '1700', true);
  INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-55626, 'fact', -55606, -55616, 'afklaret');
  INSERT INTO public.citation(assertion_id, source_id) VALUES (-55616, -55441);
  PERFORM pg_temp.th_linjer(pg_temp.th_som(pg_temp.th_ocr(-55611, pg_temp.th_dato('1757', '1757-01-01', '1757-12-31')) || pg_temp.th_ocr(-55616, pg_temp.th_dato('1701', '1701-01-01', '1701-12-31'))),
    'person', -55403, 'oplysning UPDATE dato: 1758 → 1757 | oplysning UPDATE dato: 1700 → 1701', 'om_og_modpart (læsefejl i død og fødsel)', 'død/∅ | fødsel/∅');

  -- Ét af to ejerforhold (ingen skriver retter konfidens på en relation i dag, så rettelsen er syntetisk).
  INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, konfidens) VALUES
    (-55642, 'person', -55407, 'estate', -55451, 'ejer', 'formodet'), (-55643, 'person', -55407, 'estate', -55452, 'ejer', 'formodet');
  v_cs := pg_temp.th_syntetisk('eksempel', $q$UPDATE public.relation SET konfidens = 'sikker' WHERE id = -55643$q$);
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55407, 'relation UPDATE konfidens: formodet → sikker', 'om_og_modpart (ejerforhold)', 'ejer/Eksempelholm');
  PERFORM pg_temp.th_linjer(v_cs, 'place', -55431, 'relation UPDATE konfidens: formodet → sikker', 'om_og_modpart (godsets sted)', 'ejer/Eksempelholm');
  -- En konklusion om et forhold har også modparten, set fra hver ende.
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55617, 'relation', -55643, 'ejer');
  INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-55627, 'relation', -55643, -55617, 'afklaret');
  UPDATE public.person SET visning_navn = 'Finn Eksempel', visning_fuldt_navn = NULL WHERE id = -55407;
  v_cs := pg_temp.th_syntetisk('eksempel', $q$UPDATE public.conclusion SET status = 'tilbagetrukket' WHERE id = -55627$q$);
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55407, 'relation UPDATE status: afklaret → tilbagetrukket', 'om_og_modpart (konklusion)', 'ejer/Eksempelholm');
  PERFORM pg_temp.th_linjer(v_cs, 'estate', -55452, 'relation UPDATE status: afklaret → tilbagetrukket', 'om_og_modpart (konklusion fra godset)', 'ejer/Finn Eksempel');

  -- En ny union: fra personen er modparten partneren, fra familien personen.
  UPDATE public.person SET visning_navn = 'Gerda Eksempel', visning_fuldt_navn = NULL WHERE id = -55408;
  SELECT * INTO r FROM pg_temp.th_kald($q$public.red_opret_union(-55407, -55408, 'vielse')$q$);
  v_union := r.svar::bigint; v_cs := r.cs;
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55407, 'familie INSERT partner: ∅ → ∅', 'om_og_modpart (union)', 'partner/Gerda Eksempel');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55408, 'familie INSERT partner: ∅ → ∅', 'om_og_modpart (union fra partneren)', 'partner/Finn Eksempel');
  PERFORM pg_temp.th_linjer(v_cs, 'family', v_union, 'familie INSERT type: ∅ → vielse | familie INSERT partner: ∅ → Finn Eksempel | familie INSERT partner: ∅ → Gerda Eksempel',
    'om_og_modpart (union fra familien)', '∅/∅ | partner/Finn Eksempel | partner/Gerda Eksempel');
  PERFORM pg_temp.th_linjer(pg_temp.th_som(format('SELECT public.red_set_familie_konfidens(%s, -55407, %L, %L)', v_union, 'partner', 'formodet')),
    'person', -55407, 'familie UPDATE konfidens: ∅ → formodet', 'om_og_modpart (familiens konfidens)', 'partner/Gerda Eksempel');
  -- Et barn: modparten er forældrene.
  INSERT INTO public.person(id, levende, staged) VALUES (-55664, false, false);
  v_barn := pg_temp.th_syntetisk('eksempel', format($q$INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (%s, -55664, 'barn')$q$, v_union));
  PERFORM pg_temp.th_linjer(v_barn, 'person', -55664, 'familie INSERT barn: ∅ → ∅', 'om_og_modpart (barn)', 'barn/Finn Eksempel og Gerda Eksempel');
  -- Begge pladser slettes i ét sæt: sættet viser den partner, der var; en tredje partner, der kommer til senere, hører ikke til.
  v_slet := pg_temp.th_syntetisk('eksempel', format($q$DELETE FROM public.family_member WHERE family_id = %1$s AND person_id = -55408;
    DELETE FROM public.family_member WHERE family_id = %1$s AND person_id = -55407$q$, v_union));
  PERFORM pg_temp.th_syntetisk('eksempel', format($q$INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (%s, -55401, 'partner')$q$, v_union));
  PERFORM pg_temp.th_linjer(v_slet, 'person', -55407, 'familie DELETE partner: ∅ → ∅', 'om_og_modpart (slettet union)', 'partner/Gerda Eksempel');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55407, 'familie INSERT partner: ∅ → ∅', 'om_og_modpart (union, slettet siden)', 'partner/Gerda Eksempel');
  -- Er partneren selv slettet, står der ikke noget navn.
  PERFORM pg_temp.th_som('SELECT public.red_slet_person(-55408)');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55407, 'familie INSERT partner: ∅ → ∅', 'om_og_modpart (partneren er slettet)', 'partner/en slettet post');
  PERFORM pg_temp.th_linjer(v_barn, 'person', -55664, 'familie INSERT barn: ∅ → ∅', 'om_og_modpart (barn, én forælder slettet)', 'barn/Finn Eksempel og en slettet post');
END
$om_og_modpart$;

-- ---------- fortrudt_partner: en fortrydelse logger ingen hændelse, men partneren var der kun, til den kom ----------
DO $fortrudt_partner$
DECLARE v_b bigint; v_a0 bigint; v_c bigint; v_k bigint; v_a1 bigint; v_slet bigint; v_a2 bigint; v_a3 bigint; v_a4 bigint; v_b2 bigint; v_i int;
  v_konf constant text := 'SELECT public.red_set_familie_konfidens(-55711, -55701, ''partner'', %L)';
  v_fortryd constant text := 'SELECT public.red_fortryd_change_set(%s)';
BEGIN
  INSERT INTO public.person(id, levende, staged) VALUES (-55701, false, false), (-55702, false, false), (-55703, false, false), (-55704, false, false);
  UPDATE public.person p SET visning_navn = n.navn, visning_fuldt_navn = NULL
    FROM (VALUES (-55701, 'A Eksempel'), (-55702, 'B Eksempel'), (-55703, 'C Eksempel'), (-55704, 'K Eksempel')) n(id, navn) WHERE p.id = n.id;
  INSERT INTO public.family(id, type) VALUES (-55711, 'vielse');
  INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55711, -55701, 'partner');

  v_b := pg_temp.th_som('SELECT public.red_tilfoej_partner(-55711, -55702)');
  v_a0 := pg_temp.th_som(format(v_konf, 'formodet'));
  PERFORM pg_temp.th_som(format(v_fortryd, v_b));
  v_c := pg_temp.th_som('SELECT public.red_tilfoej_partner(-55711, -55703)');
  v_k := pg_temp.th_som('SELECT public.red_tilfoej_barn(-55711, -55704)');
  v_a1 := pg_temp.th_som(format(v_konf, 'sandsynlig'));
  v_slet := pg_temp.th_som('SELECT public.red_slet_familie_link(-55711, -55703, ''partner'')');
  v_a2 := pg_temp.th_som(format(v_konf, 'sikker'));
  -- Tre gange: straks, når sletningen og derefter tilføjelsen af C også er fortrudt, og når B er tilføjet igen. Intet af det ændrer de ældre linjer.
  FOR v_i IN 1..3 LOOP
    IF v_i = 2 THEN
      PERFORM pg_temp.th_som(format(v_fortryd, v_slet));
      v_a3 := pg_temp.th_som(format(v_konf, 'omstridt'));
      PERFORM pg_temp.th_som(format(v_fortryd, v_c));
      v_a4 := pg_temp.th_som(format(v_konf, 'formodet'));
    ELSIF v_i = 3 THEN
      v_b2 := pg_temp.th_som('SELECT public.red_tilfoej_partner(-55711, -55702)');
    END IF;
    -- Fra før fortrydelsen: B var partneren dengang.
    PERFORM pg_temp.th_linjer(v_b, 'person', -55702, 'familie INSERT partner: ∅ → ∅', format('fortrudt_partner %s (B tilføjet)', v_i), 'partner/A Eksempel');
    PERFORM pg_temp.th_linjer(v_a0, 'person', -55701, 'familie UPDATE konfidens: ∅ → formodet', format('fortrudt_partner %s (før fortrydelsen)', v_i), 'partner/B Eksempel');
    -- Efter den: B tæller ikke med.
    PERFORM pg_temp.th_linjer(v_c, 'person', -55703, 'familie INSERT partner: ∅ → ∅', format('fortrudt_partner %s (C tilføjet)', v_i), 'partner/A Eksempel');
    PERFORM pg_temp.th_lig(pg_temp.th_saet(v_k, 'person', -55704, 'fortrudt_partner')->'linjer'->0->>'modpart', 'A Eksempel og C Eksempel', format('fortrudt_partner %s (barnet)', v_i));
    PERFORM pg_temp.th_linjer(v_a1, 'person', -55701, 'familie UPDATE konfidens: formodet → sandsynlig', format('fortrudt_partner %s (konfidens på A)', v_i), 'partner/C Eksempel');
    PERFORM pg_temp.th_linjer(v_slet, 'person', -55703, 'familie DELETE partner: ∅ → ∅', format('fortrudt_partner %s (C slettet)', v_i), 'partner/A Eksempel');
    PERFORM pg_temp.th_linjer(v_a2, 'person', -55701, 'familie UPDATE konfidens: sandsynlig → sikker', format('fortrudt_partner %s (A alene)', v_i), 'partner/∅');
    IF v_i > 1 THEN
      -- Den fortrudte sletning gav C tilbage, indtil også tilføjelsen blev fortrudt.
      PERFORM pg_temp.th_linjer(v_a3, 'person', -55701, 'familie UPDATE konfidens: sikker → omstridt', format('fortrudt_partner %s (C er tilbage)', v_i), 'partner/C Eksempel');
      PERFORM pg_temp.th_linjer(v_a4, 'person', -55701, 'familie UPDATE konfidens: omstridt → formodet', format('fortrudt_partner %s (C fortrudt)', v_i), 'partner/∅');
    END IF;
  END LOOP;
  PERFORM pg_temp.th_linjer(v_b2, 'person', -55702, 'familie INSERT partner: ∅ → ∅', 'fortrudt_partner (B igen)', 'partner/A Eksempel');
  -- En partner uden hændelser (importeret) læses af den levende række.
  INSERT INTO public.family(id, type) VALUES (-55712, 'vielse');
  INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55712, -55702, 'partner'), (-55712, -55703, 'partner');
  PERFORM pg_temp.th_linjer(pg_temp.th_som('SELECT public.red_set_familie_konfidens(-55712, -55702, ''partner'', ''sikker'')'), 'person', -55702,
    'familie UPDATE konfidens: ∅ → sikker', 'fortrudt_partner (uden hændelser)', 'partner/C Eksempel');
  -- Fortrudt med tvang: B's plads er rettet efter tilføjelsen, men fortrydelsen af tilføjelsen fjernede den alligevel.
  INSERT INTO public.family(id, type) VALUES (-55713, 'vielse');
  INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55713, -55701, 'partner');
  v_b := pg_temp.th_som('SELECT public.red_tilfoej_partner(-55713, -55702)');
  v_b2 := pg_temp.th_som('SELECT public.red_set_familie_konfidens(-55713, -55702, ''partner'', ''formodet'')');
  v_a0 := pg_temp.th_som('SELECT public.red_set_familie_konfidens(-55713, -55701, ''partner'', ''formodet'')');
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s, true)', v_b));
  v_a1 := pg_temp.th_som('SELECT public.red_set_familie_konfidens(-55713, -55701, ''partner'', ''sikker'')');
  PERFORM pg_temp.th_linjer(v_a0, 'person', -55701, 'familie UPDATE konfidens: ∅ → formodet', 'fortrudt_partner (før tvangen)', 'partner/B Eksempel');
  PERFORM pg_temp.th_linjer(v_b2, 'person', -55702, 'familie UPDATE konfidens: ∅ → formodet', 'fortrudt_partner (B rettet)', 'partner/A Eksempel');
  PERFORM pg_temp.th_linjer(v_a1, 'person', -55701, 'familie UPDATE konfidens: formodet → sikker', 'fortrudt_partner (efter tvangen)', 'partner/∅');
END
$fortrudt_partner$;

-- ---------- fortrudt_vaerdi: en påstand vises, som den var ved linjen, også når rettelsen af den siden er fortrudt ----------
DO $fortrudt_vaerdi$
DECLARE v_ocr bigint; v_ocr2 bigint; v_saet bigint; v_x0 bigint; v_x1 bigint; v_x2 bigint; v_x3 bigint; v_x4 bigint; v_x5 bigint; v_fortryd constant text := 'SELECT public.red_fortryd_change_set(%s)';
BEGIN
  INSERT INTO public.person(id, levende, staged) VALUES (-55705, false, false);
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55721, 'person', -55705, 'død');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_min, date_max, date_raw, uforanderlig) VALUES
    (-55731, 'fact', -55721, '1760', '1760-01-01', '1760-12-31', '1760', true), (-55732, 'fact', -55721, '1762', '1762-01-01', '1762-12-31', '1762', true);
  INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-55741, 'fact', -55721, -55731, 'afklaret');
  INSERT INTO public.citation(assertion_id, source_id) VALUES (-55731, -55441), (-55732, -55442);

  v_x0 := pg_temp.th_som('SELECT public.red_set_konklusion(-55732)');
  PERFORM pg_temp.th_som('SELECT public.red_set_konklusion(-55731)');
  v_ocr := pg_temp.th_som(pg_temp.th_ocr(-55731, pg_temp.th_dato('1759', '1759-01-01', '1759-12-31')));
  v_x1 := pg_temp.th_som('SELECT public.red_set_konklusion(-55732)');
  PERFORM pg_temp.th_som(format(v_fortryd, v_ocr));
  PERFORM pg_temp.th_linjer(v_x1, 'person', -55705, 'oplysning UPDATE død: 1759 → 1762', 'fortrudt_vaerdi (rettelsen fortrudt)', 'død/∅');
  v_x2 := pg_temp.th_som('SELECT public.red_set_konklusion(-55731)');
  -- Rettet igen: den næste hændelses foer er værdien efter fortrydelsen, ikke værdien ved x1.
  v_ocr2 := pg_temp.th_som(pg_temp.th_ocr(-55731, pg_temp.th_dato('1758', '1758-01-01', '1758-12-31')));
  PERFORM pg_temp.th_linjer(v_x1, 'person', -55705, 'oplysning UPDATE død: 1759 → 1762', 'fortrudt_vaerdi (rettet igen)', 'død/∅');
  PERFORM pg_temp.th_linjer(v_x2, 'person', -55705, 'oplysning UPDATE død: 1762 → 1760', 'fortrudt_vaerdi (efter fortrydelsen)', 'død/∅');
  -- To rettelser oven på hinanden, fortrudt én ad gangen; linjen står mellem de to fortrydelser.
  v_ocr := pg_temp.th_som(pg_temp.th_ocr(-55731, pg_temp.th_dato('1757', '1757-01-01', '1757-12-31')));
  PERFORM pg_temp.th_som(format(v_fortryd, v_ocr));
  v_x3 := pg_temp.th_som('SELECT public.red_set_konklusion(-55732)');
  PERFORM pg_temp.th_som(format(v_fortryd, v_ocr2));
  PERFORM pg_temp.th_linjer(v_x3, 'person', -55705, 'oplysning UPDATE død: 1758 → 1762', 'fortrudt_vaerdi (mellem to fortrydelser)', 'død/∅');
  -- Et sæt, der retter to gange, fortrydes til værdien før den første; bagefter fortrydes rettelsen før det.
  v_ocr := pg_temp.th_som(pg_temp.th_ocr(-55731, pg_temp.th_dato('1756', '1756-01-01', '1756-12-31')));
  v_saet := pg_temp.th_syntetisk('eksempel', $q$UPDATE public.assertion SET date_min = '1755-01-01', date_max = '1755-12-31' WHERE id = -55731;
    UPDATE public.assertion SET date_min = '1754-01-01', date_max = '1754-12-31' WHERE id = -55731$q$);
  PERFORM pg_temp.th_som(format(v_fortryd, v_saet));
  v_x4 := pg_temp.th_som('SELECT public.red_set_konklusion(-55731)');
  PERFORM pg_temp.th_som(format(v_fortryd, v_ocr));
  PERFORM pg_temp.th_linjer(v_x4, 'person', -55705, 'oplysning UPDATE død: 1762 → 1756', 'fortrudt_vaerdi (to rettelser i sættet)', 'død/∅');
  -- Rettet efter en fortrydelse: den ældre fortrydelse gælder ikke den nye rettelse.
  v_ocr := pg_temp.th_som(pg_temp.th_ocr(-55731, pg_temp.th_dato('1753', '1753-01-01', '1753-12-31')));
  v_x5 := pg_temp.th_som('SELECT public.red_set_konklusion(-55732)');
  PERFORM pg_temp.th_som(format(v_fortryd, v_ocr));
  PERFORM pg_temp.th_linjer(v_x5, 'person', -55705, 'oplysning UPDATE død: 1753 → 1762', 'fortrudt_vaerdi (rettet efter en fortrydelse)', 'død/∅');
  PERFORM pg_temp.th_linjer(v_x0, 'person', -55705, 'oplysning UPDATE død: 1760 → 1762', 'fortrudt_vaerdi (før alle rettelser)', 'død/∅');
  PERFORM pg_temp.th_linjer(v_x1, 'person', -55705, 'oplysning UPDATE død: 1759 → 1762', 'fortrudt_vaerdi (til sidst)', 'død/∅');
  PERFORM pg_temp.th_linjer(v_x2, 'person', -55705, 'oplysning UPDATE død: 1762 → 1760', 'fortrudt_vaerdi (til sidst, efter fortrydelsen)', 'død/∅');
END
$fortrudt_vaerdi$;

-- ---------- flyttet_siden: forholdet flyttes efter linjen; set fra det nye gods er modparten personen, ikke det gamle gods ----------
DO $flyttet_siden$
DECLARE r record; v_x bigint; v_h bigint; v_flyt bigint; v_linje constant text := 'relation UPDATE %s: ∅ → ∅';
BEGIN
  INSERT INTO public.person(id, levende, staged) VALUES (-55706, false, false);
  UPDATE public.person SET visning_navn = 'Hans Eksempel', visning_fuldt_navn = NULL WHERE id = -55706;
  INSERT INTO public.estate(id, navn, slags) VALUES (-55751, 'Eksempelvig', 'gård'), (-55752, 'Eksempelnæs', 'gård'), (-55753, 'Eksempelborg', 'gård'),
    (-55754, 'Eksempelhede', 'grevskab'), (-55755, 'Eksempelkær', 'grevskab');
  SELECT * INTO r FROM pg_temp.th_kald('public.red_tilfoej_ejerforhold(-55706, -55751, ''ejer'', ''1700-1710'', -55441, NULL, ''Eksempelvig, købt 1700'')');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES (-55733, 'relation', r.svar::bigint, 'ejer', false);
  v_x := pg_temp.th_som('SELECT public.red_set_konklusion(-55733)');
  PERFORM pg_temp.th_linjer(v_x, 'estate', -55751, format(v_linje, 'ejer'), 'flyttet_siden (før)', 'ejer/Hans Eksempel');
  v_flyt := pg_temp.th_som(format('SELECT public.red_flyt_estate_relation(%s, -55752)', r.svar));
  PERFORM pg_temp.th_linjer(v_x, 'estate', -55752, format(v_linje, 'ejer'), 'flyttet_siden (flyttet)', 'ejer/Hans Eksempel');
  PERFORM pg_temp.th_linjer(v_x, 'person', -55706, format(v_linje, 'ejer'), 'flyttet_siden (personen ser godset dengang)', 'ejer/Eksempelvig');
  -- Fortrydes flytningen, står linjen på det gamle gods igen, og ikke på det nye.
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_flyt));
  PERFORM pg_temp.th_linjer(v_x, 'estate', -55751, format(v_linje, 'ejer'), 'flyttet_siden (flytningen fortrudt)', 'ejer/Hans Eksempel');
  PERFORM pg_temp.th_ikke(v_x, 'estate', -55752, 'flyttet_siden (flytningen fortrudt)');
  PERFORM pg_temp.th_som('SELECT public.red_sammenlaeg_estate(-55751, -55752)');
  PERFORM pg_temp.th_linjer(v_x, 'estate', -55752, format(v_linje, 'ejer'), 'flyttet_siden (sammenlagt)', 'ejer/Hans Eksempel');
  -- Begge ender er godser: den ende, posten har nu, afgør det.
  SELECT * INTO r FROM pg_temp.th_kald('public.red_hoerer_under(-55753, -55754, NULL, -55441, ''Eksempelborg under Eksempelhede'')');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES (-55734, 'relation', r.svar::bigint, 'hører_under', false);
  v_h := pg_temp.th_som('SELECT public.red_set_konklusion(-55734)');
  PERFORM pg_temp.th_som('SELECT public.red_sammenlaeg_estate(-55754, -55755)');
  PERFORM pg_temp.th_linjer(v_h, 'estate', -55755, format(v_linje, 'hører_under'), 'flyttet_siden (majoratet sammenlagt)', 'hører_under/Eksempelborg');
  PERFORM pg_temp.th_linjer(v_h, 'estate', -55753, format(v_linje, 'hører_under'), 'flyttet_siden (gården)', 'hører_under/Eksempelhede');
  PERFORM pg_temp.th_som('SELECT public.red_sammenlaeg_estate(-55753, -55752)');
  PERFORM pg_temp.th_linjer(v_h, 'estate', -55752, format(v_linje, 'hører_under'), 'flyttet_siden (gården sammenlagt)', 'hører_under/Eksempelhede');
  -- Er forholdet siden slettet, afgør typen det.
  PERFORM pg_temp.th_syntetisk('eksempel', 'DELETE FROM public.conclusion WHERE target_type = ''relation'' AND valgt_assertion_id = -55733;
    DELETE FROM public.citation WHERE assertion_id IN (SELECT a.id FROM public.assertion a JOIN public.relation x ON a.target_type = ''relation'' AND a.target_id = x.id WHERE x.subjekt_type = ''person'' AND x.subjekt_id = -55706);
    DELETE FROM public.assertion WHERE target_type = ''relation'' AND target_id IN (SELECT x.id FROM public.relation x WHERE x.subjekt_type = ''person'' AND x.subjekt_id = -55706);
    DELETE FROM public.relation WHERE subjekt_type = ''person'' AND subjekt_id = -55706');
  PERFORM pg_temp.th_syntetisk('eksempel', format('DELETE FROM public.conclusion WHERE target_type = ''relation'' AND target_id = %1$s;
    DELETE FROM public.citation WHERE assertion_id IN (SELECT a.id FROM public.assertion a WHERE a.target_type = ''relation'' AND a.target_id = %1$s);
    DELETE FROM public.assertion WHERE target_type = ''relation'' AND target_id = %1$s; DELETE FROM public.relation WHERE id = %1$s', r.svar));
  PERFORM pg_temp.th_linjer(v_h, 'estate', -55754, format(v_linje, 'hører_under'), 'flyttet_siden (slettet, det gamle majorat)', 'hører_under/Eksempelborg');
  PERFORM pg_temp.th_linjer(v_x, 'estate', -55752, format(v_linje, 'ejer'), 'flyttet_siden (slettet)', 'ejer/Hans Eksempel');
  PERFORM pg_temp.th_linjer(v_x, 'person', -55706, format(v_linje, 'ejer'), 'flyttet_siden (slettet, fra personen)', 'ejer/Eksempelvig');
END
$flyttet_siden$;

-- ---------- feltliste: hver tabel på listen, præcis de linjer, den må give (et navn kun, når rækken hedder det nu) ----------
DO $feltliste$
DECLARE r record;
BEGIN
  INSERT INTO public.coat_of_arms(id, blasonering) VALUES (-55651, 'Eksempelskjold');
  INSERT INTO public.organisation(id, navn) VALUES (-55652, 'Eksempelhof');
  INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (-55653, 'person', -55402, -55441, 'Eksempeltekst');
  INSERT INTO public.haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, klausul) VALUES (-55654, 'person', -55402, -55653, 'eks', 'Eksempelklausul');
  FOR r IN SELECT * FROM (VALUES
    (1, 'person', -55405::bigint, $q$UPDATE public.person SET levende = true, privat = true, staged = false, koen = 'kvinde', status = 'eksempelstatus' WHERE id = -55405$q$,
      'person UPDATE levende: false → true | person UPDATE privat: false → true | person UPDATE staged: true → false | person UPDATE koen: ∅ → kvinde | person UPDATE tekst: ∅ → ∅'),
    (2, 'person', -55660, $q$INSERT INTO public.person(id, levende, privat, staged, koen) VALUES (-55660, false, true, false, 'mand')$q$,
      'person INSERT privat: ∅ → true | person INSERT koen: ∅ → mand'),
    (3, 'person', -55402, $q$INSERT INTO public.person_external_id(person_id, source_id, linje, nr, slaegtled_lokal) VALUES (-55402, -55441, 'I', 7, 3)$q$,
      'person INSERT linje: ∅ → I | person INSERT nr: ∅ → 7'),
    (4, 'person', -55402, $q$UPDATE public.person_external_id SET linje = 'II', nr = 8, slaegtled_lokal = 4, slaegtled_gennem = 9, kuld = 'II', record_key = 'eksempel' WHERE person_id = -55402 AND source_id = -55441$q$,
      'person UPDATE linje: I → II | person UPDATE nr: 7 → 8 | person UPDATE slaegtled_lokal: 3 → 4 | person UPDATE slaegtled_gennem: ∅ → 9'),
    (5, 'person', -55402, $q$INSERT INTO public.person_slaegt_membership(person_id, slaegt_id, membership_kind) VALUES (-55402, -55471, 'agnatic');
      INSERT INTO public.person_lineage_membership(person_id, lineage_id, role) VALUES (-55402, -55472, 'member')$q$,
      'person INSERT slaegt_id: ∅ → Eksempelslægt | person INSERT lineage_id: ∅ → Eksempellinjen'),
    (6, 'family', -55411, $q$UPDATE public.family SET type = 'partnerskab' WHERE id = -55411$q$, 'familie UPDATE type: vielse → partnerskab'),
    (7, 'family', -55411, $q$INSERT INTO public.family_member(family_id, person_id, rolle, ordinal) VALUES (-55411, -55402, 'partner', 1)$q$,
      'familie INSERT partner: ∅ → Bo Eksempel'),
    (8, 'family', -55411, $q$UPDATE public.family_member SET ordinal = 2, konfidens = 'formodet' WHERE family_id = -55411 AND person_id = -55402$q$,
      'familie UPDATE ordinal: 1 → 2 | familie UPDATE konfidens: ∅ → formodet'),
    (9, 'person', -55402, $q$DELETE FROM public.family_member WHERE family_id = -55411 AND person_id = -55402$q$, 'familie DELETE partner: ∅ → ∅'),
    (10, 'place', -55432, $q$UPDATE public.place SET navn = 'Eksempelstranden', type = 'by', lat = 55.5, lon = 10.25, koord_kilde = 'redaktoer', koord_sikkerhed = 'sikker',
      wikidata_qid = 'Q1', parent_id = -55431 WHERE id = -55432$q$, NULL),
    (11, 'place', -55432, $q$INSERT INTO public.place_navneform(id, place_id, navneform, detalje, detalje_redaktion, oprindelse) VALUES (-55661, -55432, 'Ved Eksempelstrand', 'eksempeldetalje', true, 'redaktion')$q$,
      'sted INSERT navneform: ∅ → Ved Eksempelstrand'),
    (12, 'place', -55432, $q$UPDATE public.place_navneform SET navneform = 'Eksempelstrand', detalje = 'anden' WHERE id = -55661$q$,
      'sted UPDATE navneform: ∅ → Eksempelstrand | sted UPDATE tekst: ∅ → ∅'),
    (13, 'estate', -55453, $q$UPDATE public.estate SET navn = 'Eksempellunden', slags = 'stamhus', sted_id = -55433, godssted_id = -55434 WHERE id = -55453$q$,
      'gods UPDATE navn: ∅ → Eksempellunden | gods UPDATE slags: gård → stamhus | gods UPDATE sted_id: ∅ → Eksempelskov | gods UPDATE godssted_id: Eksempelby → Eksempelmose'),
    (14, 'organisation', -55652, $q$UPDATE public.organisation SET navn = 'Eksempelhoffet', slags = 'hof' WHERE id = -55652$q$, 'organisation UPDATE navn: ∅ → Eksempelhoffet'),
    (15, 'lineage', -55472, $q$UPDATE public.lineage SET navn = 'Eksempellinjen II', status = 'eksempel' WHERE id = -55472$q$, 'linje UPDATE navn: ∅ → Eksempellinjen II'),
    (16, 'slaegt', -55471, $q$UPDATE public.slaegt SET navn = 'Eksempelslægten', status = 'inactive' WHERE id = -55471$q$, 'slaegt UPDATE navn: ∅ → Eksempelslægten'),
    (17, 'source', -55441, $q$UPDATE public.source SET titel = 'Eksempelkilden II', udgave = 'eksempel' WHERE id = -55441$q$,
      'kilde UPDATE titel: ∅ → Eksempelkilden II | kilde UPDATE tekst: ∅ → ∅'),
    (18, 'media', -55461, $q$UPDATE public.media SET slags = 'segl', titel = 'Nyt eksempelportræt', kunstner = 'Eksempel' WHERE id = -55461$q$, NULL),
    (19, 'coat_of_arms', -55651, $q$UPDATE public.coat_of_arms SET blasonering = 'Andet eksempelskjold', note = 'eksempel' WHERE id = -55651$q$, 'vaaben UPDATE tekst: ∅ → ∅'),
    (20, 'person', -55402, $q$UPDATE public.haendelse SET feed_status = 'skjult' WHERE id = -55654$q$, 'tekst UPDATE status: kandidat → skjult'),
    (21, 'person', -55402, $q$UPDATE public.narrative SET tekst = 'Ny eksempeltekst' WHERE id = -55653$q$, 'tekst UPDATE tekst: ∅ → ∅'),
    (22, 'person', -55402, $q$UPDATE public.narrative SET privat = true WHERE id = -55653$q$, 'tekst UPDATE privat: false → true'),
    (23, 'person', -55402, $q$INSERT INTO public.story(id, subjekt_type, subjekt_id, titel, tekst, skabt_af) VALUES (-55662, 'person', -55402, 'Eksempel', 'Eksempelhistorie', '11000000-0000-0000-0000-00000000ca03')$q$,
      'tekst INSERT tekst: ∅ → ∅'),
    -- Tæller med til at finde sættet, men giver ingen linje.
    (24, 'person', -55402, $q$INSERT INTO public.note(target_type, target_id, indhold) VALUES ('person', -55402, 'Eksempelnote');
      INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55493, -55441, 'Eksempelcitat')$q$, ''),
    (25, 'place', -55432, $q$INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55663, 'person', -55402, 'fødsel', -55432);
      INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (-55663, -55661)$q$, 'oplysning INSERT fødsel: ∅ → Eksempelstranden'),
    (26, 'person', -55402, $q$UPDATE public.story SET tekst = 'Ny eksempelhistorie' WHERE id = -55662$q$, 'tekst UPDATE tekst: ∅ → ∅'),
    (27, 'person', -55402, $q$UPDATE public.story SET titel = 'Nyt eksempel' WHERE id = -55662$q$, 'tekst UPDATE tekst: ∅ → ∅'),
    (28, 'person', -55402, $q$UPDATE public.story SET date_raw = '1700' WHERE id = -55662$q$, 'tekst UPDATE tekst: ∅ → ∅'),
    (29, 'person', -55402, $q$DELETE FROM public.story WHERE id = -55662$q$, 'tekst DELETE tekst: ∅ → ∅')
    ) t(nr, ty, id, dml, forventet) ORDER BY nr LOOP
    IF r.nr = 10 THEN
      r.forventet := 'sted UPDATE navn: ∅ → Eksempelstranden | sted UPDATE type: ∅ → by | sted UPDATE lat: ∅ → 55.5 | sted UPDATE lon: ∅ → 10.25 | '
        || 'sted UPDATE koord_sikkerhed: ∅ → sikker | sted UPDATE wikidata_qid: ∅ → Q1 | sted UPDATE parent_id: ∅ → Eksempelby';
    ELSIF r.nr = 18 THEN
      r.forventet := 'billede UPDATE slags: portræt → segl | billede UPDATE tekst: ∅ → ∅';
    END IF;
    PERFORM pg_temp.th_linjer(pg_temp.th_syntetisk('eksempel', r.dml), r.ty, r.id, r.forventet, 'feltliste ' || r.nr);
  END LOOP;
  -- Historiens status med dens egen skriver.
  SELECT * INTO r FROM pg_temp.th_kald($q$public.red_opret_story('person', -55402, 'Eksempelhistorie')$q$);
  PERFORM pg_temp.th_linjer(pg_temp.th_som(format('SELECT public.red_set_story_status(%s, %L)', r.svar, 'klar')),
    'person', -55402, 'tekst UPDATE status: kladde → klar', 'feltliste (historiens status)', '∅/∅');
END
$feltliste$;

-- ---------- hoejst_ti: 14 linjer for posten i seq-orden; andres hændelser i sættet tæller ikke med ----------
DO $hoejst_ti$
DECLARE v_cs bigint; v jsonb;
BEGIN
  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) SELECT 'person', CASE WHEN g % 2 = 0 THEN -55402 ELSE -55401 END,
             (ARRAY['navn','titel','fødsel','død','dåb','erhverv','embede','bopæl','floruit','adling'])[1 + (g / 2) % 10]
      FROM generate_series(1, 28) g ORDER BY g$q$);
  v := pg_temp.th_saet(v_cs, 'person', -55402, 'hoejst_ti');
  PERFORM pg_temp.th_lig(v->>'antal_linjer', '14', 'hoejst_ti (antal)');
  PERFORM pg_temp.th_lig((SELECT string_agg(x.l->>'felt', ',' ORDER BY x.nr) FROM jsonb_array_elements(v->'linjer') WITH ORDINALITY x(l, nr)),
    'titel,fødsel,død,dåb,erhverv,embede,bopæl,floruit,adling,navn', 'hoejst_ti (de første ti)');
  PERFORM pg_temp.th_lig(private.historik_linjer(v_cs, NULL, NULL)->>'antal_linjer', '28', 'hoejst_ti (alle poster)');
  PERFORM pg_temp.th_lig(private.historik_linjer(-999999, 'person', -55402)::text, NULL, 'hoejst_ti (ukendt sæt)');
END
$hoejst_ti$;

-- ---------- kanarie: fritekst fra foer/efter og resuméet når aldrig svaret ----------
DO $kanarie$
DECLARE v_svar text; v_tekst int; v_antal int; v_sql text; v_cs bigint; K constant text := '§KANARIE§';
BEGIN
  INSERT INTO public.person(id, levende) VALUES (-55670, false);
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55671, 'person', -55670, 'erhverv'), (-55672, 'person', -55670, 'fødsel');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55673, 'fact', -55671, 'eksempelerhverv');
  INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-55674, 'fact', -55671, -55673, 'afklaret');
  INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55675, 'person', -55670, 'estate', -55451, 'ejer'),
    (-55676, 'person', -55670, 'place', -55433, 'eksempel');
  FOREACH v_sql IN ARRAY ARRAY[
      format($q$INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst) VALUES (-55677, 'person', -55670, -55441, %L)$q$, K),
      $q$UPDATE public.narrative SET tekst = 'Eksempel' WHERE id = -55677$q$,
      format($q$INSERT INTO public.story(id, subjekt_type, subjekt_id, titel, tekst, date_raw, skabt_af) VALUES (-55678, 'person', -55670, %1$L, %1$L, %1$L, '11000000-0000-0000-0000-00000000ca03')$q$, K),
      format($q$INSERT INTO public.note(target_type, target_id, indhold) VALUES ('person', -55670, %L)$q$, K),
      format($q$INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55673, -55441, %L)$q$, K),
      -- Datoens råtekst uden grænser, erhvervets tekst som ny kandidat, som valgt og rettet på stedet.
      format($q$INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw) VALUES (-55679, 'fact', -55672, %1$L, %1$L)$q$, K),
      format($q$UPDATE public.assertion SET date_raw = %L, date_min = '1700-01-01', date_max = '1700-12-31' WHERE id = -55679$q$, K || '2'),
      format($q$INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55680, 'fact', -55671, %L)$q$, K),
      $q$UPDATE public.conclusion SET valgt_assertion_id = -55680 WHERE id = -55674$q$,
      format($q$UPDATE public.assertion SET vaerdi_tekst = %L WHERE id = -55680$q$, K || '2'),
      format($q$UPDATE public.relation SET periode_raw = %L WHERE id = -55675$q$, K),
      format($q$INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', -55675, %L)$q$, K),
      format($q$UPDATE public.person SET status = %L WHERE id = -55670$q$, K)] LOOP
    PERFORM set_config('app.change_set_id', '', true);
    v_cs := public.begin_change_set('eksempel', K || ' i resuméet');
    EXECUTE v_sql;
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM pg_temp.th_saet(v_cs, 'person', -55670, 'kanarie (sættet er på personen)');
  END LOOP;
  -- Modparten er en person, hvis navn kun står i loggen: slettet med red_slet_person, efter at forholdet og unionen blev logget.
  INSERT INTO public.person(id, levende) VALUES (-55682, false);
  INSERT INTO public.family(id, type) VALUES (-55683, 'vielse');
  PERFORM pg_temp.th_som(format('SELECT public.red_opret_fakta(%L, -55682, %L, %L)', 'person', 'navn', K || ' Eksempel'));
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id = -55682 AND visning_navn LIKE K || '%') THEN RAISE EXCEPTION 'TILLID_HISTORIK kanarie (præmis): modparten har ikke kanarien som navn'; END IF;
  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55683, -55670, 'partner'), (-55683, -55682, 'partner');
    INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -55670, 'person', -55682, 'deltager')$q$);
  PERFORM pg_temp.th_som('SELECT public.red_slet_person(-55682)');
  PERFORM pg_temp.th_linjer(v_cs, 'person', -55670, 'familie INSERT partner: ∅ → ∅ | relation INSERT deltager: ∅ → en slettet post', 'kanarie (slettet modpart)',
    'partner/en slettet post | deltager/en slettet post');
  -- Alt på én gang, også navneformens detalje, i ét blandet sæt.
  v_cs := pg_temp.th_syntetisk('eksempel', format($q$
    INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', -55670, 'note', -55433);
    INSERT INTO public.place_navneform(id, place_id, navneform, detalje, detalje_redaktion, oprindelse) VALUES (-55681, -55433, 'Eksempelskoven', %1$L, true, 'redaktion');
    UPDATE public.place_navneform SET detalje = %2$L WHERE id = -55681;
    UPDATE public.person SET status = %2$L WHERE id = -55670$q$, K, K || '3'));

  SELECT count(*) INTO v_antal FROM public.change_event ce WHERE concat(ce.foer, ce.efter) LIKE '%' || K || '%';
  IF v_antal < 15 OR (SELECT count(*) FROM public.change_set cs WHERE cs.summary LIKE K || '%') <> 13 THEN
    RAISE EXCEPTION 'TILLID_HISTORIK kanarie (præmis): kun % hændelser bærer kanarien', v_antal;
  END IF;
  FOREACH v_svar IN ARRAY ARRAY[pg_temp.th_hist('person', -55670)::text, pg_temp.th_hist('place', -55433)::text, pg_temp.th_hist('estate', -55451)::text,
      private.historik_saet_json(v_cs, NULL, NULL)::text] LOOP
    IF v_svar LIKE '%KANARIE%' THEN RAISE EXCEPTION 'TILLID_HISTORIK kanarie: fritekst i svaret: %', substring(v_svar FROM '.{0,120}KANARIE.{0,60}'); END IF;
  END LOOP;
  SELECT count(*) INTO v_tekst FROM jsonb_array_elements(pg_temp.th_hist('person', -55670)->'saet') s, jsonb_array_elements(s->'linjer') l
   WHERE l->>'felt' = 'tekst' AND l->'foer' = 'null'::jsonb AND l->'efter' = 'null'::jsonb;
  IF v_tekst < 5 THEN RAISE EXCEPTION 'TILLID_HISTORIK kanarie: kun % linjer med felt = tekst', v_tekst; END IF;
END
$kanarie$;

-- ---------- lukket_liste: hver tekstkolonne i hver logget tabel, og en kolonne, der ikke findes endnu ----------
-- Kun kolonnerne i v_vist må give en værdi. En ny kolonne eller en ny logget tabel får kanarien, uden at testen ændres.
DO $lukket_liste$
DECLARE r record; v_cs bigint; v_foer jsonb; v_efter jsonb; v_ids bigint[]; v_svar text; v_tabeller int := 0;
  v_pk constant jsonb := '{"id": -55691, "person_id": -55693, "family_id": -55691, "rolle": "partner"}';
  v_vist constant text[] := ARRAY['person.koen','person_external_id.linje','fact.faktatype','conclusion.status','relation.rolle','relation.konfidens',
    'relation.erhvervelsesmaade','family.type','family_member.rolle','family_member.konfidens','place.navn','place.type','place.koord_sikkerhed',
    'place.wikidata_qid','place_navneform.navneform','estate.navn','estate.slags','organisation.navn','lineage.navn','slaegt.navn','source.titel',
    'media.slags','haendelse.feed_status','story.status'];
BEGIN
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55691, 'person', -55402, 'erhverv');
  FOR r IN SELECT DISTINCT c.oid, c.relname::text AS tab FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_proc p ON p.oid = t.tgfoid
            WHERE p.proname = 'log_change' AND c.relnamespace = 'public'::regnamespace ORDER BY 2 LOOP
    v_tabeller := v_tabeller + 1;
    SELECT jsonb_object_agg(a.attname, CASE
             WHEN r.tab || '.' || a.attname = ANY (v_vist) THEN 'vist'
             WHEN a.attname IN ('subjekt_type','objekt_type') THEN 'person'
             WHEN a.attname = 'target_type' THEN 'fact'
             ELSE '§KANARIE§' END) INTO v_foer
      FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid IN ('text'::regtype, 'varchar'::regtype, 'jsonb'::regtype);
    v_foer := coalesce(v_foer, '{}') || '{"id": -55691, "target_id": -55691, "subjekt_id": -55691, "objekt_id": -55692, "person_id": -55691, "family_id": -55691, "ny_kolonne": "§KANARIE§", "ny_liste": ["§KANARIE§"]}';
    SELECT jsonb_object_agg(e.key, CASE WHEN e.value = '"§KANARIE§"' THEN '"§KANARIE§2"'::jsonb WHEN e.value = '"vist"' THEN '"vist2"'::jsonb ELSE e.value END)
      INTO v_efter FROM jsonb_each(v_foer) e;
    INSERT INTO public.change_set(operation, actor_navn) VALUES ('eksempel', 'Eksempel') RETURNING id INTO v_cs;
    WITH ny AS (INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter) VALUES
      (v_cs, 1, r.tab, v_pk, 'INSERT', NULL, v_foer), (v_cs, 2, r.tab, v_pk, 'UPDATE', v_foer, v_efter),
      (v_cs, 3, r.tab, v_pk, 'DELETE', v_efter, NULL) RETURNING id)
    SELECT array_agg(id) INTO v_ids FROM ny;
    v_svar := concat((SELECT string_agg(l.linjer::text, ' ') FROM private.historik_linjer_for(v_ids, NULL, NULL) l),
                     (SELECT string_agg(l.linjer::text, ' ') FROM private.historik_linjer_for(v_ids, 'person', -55691) l));
    IF v_svar LIKE '%KANARIE%' THEN RAISE EXCEPTION 'TILLID_HISTORIK lukket_liste: % viser en kolonne uden for listen: %', r.tab, v_svar; END IF;
  END LOOP;
  IF v_tabeller < 25 THEN RAISE EXCEPTION 'TILLID_HISTORIK lukket_liste: kun % loggede tabeller', v_tabeller; END IF;
  -- En tabel, der ikke står på listen, giver ingen linje.
  INSERT INTO public.change_set(operation, actor_navn) VALUES ('eksempel', 'Eksempel') RETURNING id INTO v_cs;
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter)
    VALUES (v_cs, 1, 'ny_tabel', '{"id": -1}', 'INSERT', NULL, '{"id": -1, "navn": "§KANARIE§"}') RETURNING ARRAY[id] INTO v_ids;
  IF EXISTS (SELECT 1 FROM private.historik_linjer_for(v_ids, NULL, NULL)) THEN RAISE EXCEPTION 'TILLID_HISTORIK lukket_liste: ny_tabel giver linjer'; END IF;
END
$lukket_liste$;

\endif

\if :g_handling

-- Fixturer til gruppen handling (uden ændringssæt).
CREATE TEMP TABLE th_proeve(nr int GENERATED ALWAYS AS IDENTITY, handling text NOT NULL, gren text NOT NULL, cs bigint UNIQUE NOT NULL, fortrydelse text);

-- Kald den rigtige skriver som redaktør, kræv præcis p_handling af dens ændringssæt, og gem beviset; returnér skriverens svar.
CREATE FUNCTION pg_temp.th_h(p_handling text, p_gren text, p_expr text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r record; e record; v_fase text; v_res text;
BEGIN
  SELECT * INTO r FROM pg_temp.th_kald(p_expr);
  IF r.cs IS NULL THEN RAISE EXCEPTION 'TILLID_HISTORIK alle_handlinger % (%): skriveren åbnede intet ændringssæt', p_handling, p_gren; END IF;
  PERFORM pg_temp.th_lig(private.historik_handling(r.cs), p_handling, format('alle_handlinger %s (%s), tabeller %s', p_handling, p_gren,
    (SELECT string_agg(DISTINCT ce.tabel || ':' || ce.op, ' ') FROM public.change_event ce WHERE ce.change_set_id = r.cs)));
  -- Beviset for fortrydelsen: prøv red_fortryd_change_set(cs, false) som redaktør i en undertransaktion, der altid rulles tilbage.
  -- Hver række i sættet skal bagefter være, som den var før sættets første hændelse (begge NULL, når sættet oprettede den).
  -- Resultatet (ok eller fejlteksten) gemmes uden for undertransaktionen. Beviset gælder kun de grene, testen prøver.
  BEGIN
    v_fase := 'data';
    SET CONSTRAINTS ALL IMMEDIATE;
    v_fase := 'fortryd';
    SET CONSTRAINTS ALL DEFERRED;
    PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s, false)', r.cs));
    SET CONSTRAINTS ALL IMMEDIATE;
    v_fase := 'maalt';
    FOR e IN SELECT DISTINCT ON (ce.tabel, ce.row_pk::text) ce.tabel, ce.row_pk, ce.foer FROM public.change_event ce
              WHERE ce.change_set_id = r.cs ORDER BY ce.tabel, ce.row_pk::text, ce.seq LOOP
      IF public._version_current_row(e.tabel, e.row_pk) IS DISTINCT FROM e.foer THEN
        RAISE EXCEPTION 'rækken % % er ikke som før sættet', e.tabel, e.row_pk;
      END IF;
    END LOOP;
    v_res := 'ok';
    RAISE EXCEPTION 'TH_RUL_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'TH_RUL_TILBAGE' THEN NULL;
    ELSIF v_fase = 'data' THEN
      RAISE EXCEPTION 'TILLID_HISTORIK alle_handlinger % (%): testens egne data bryder en udskudt begrænsning: %', p_handling, p_gren, SQLERRM;
    ELSE v_res := v_fase || ': ' || SQLSTATE || ' ' || SQLERRM;
    END IF;
  END;
  INSERT INTO th_proeve(handling, gren, cs, fortrydelse) VALUES (p_handling, p_gren, r.cs, v_res);
  RETURN r.svar;
END
$f$;

-- Mere DML i et sæt, der allerede findes (som når en anden writer kaldes i et genbrugt sæt).
CREATE FUNCTION pg_temp.th_mere(p_cs bigint, p_sql text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id', p_cs::text, true);
  EXECUTE p_sql;
  PERFORM set_config('app.change_set_id', '', true);
END
$f$;

INSERT INTO public.person(id, levende, staged) SELECT -g, false, false FROM generate_series(55601, 55640) g;
INSERT INTO public.source(id, slags, titel, udgave, import_key) VALUES (-55641, 'bog', 'Eksempelimport', NULL, 'eksempel:55641'),
  (-55642, 'bog', 'Eksempeludgave med fire', NULL, NULL), (-55643, 'bog', 'Eksempeludgave med tolv', NULL, NULL),
  (-55644, 'DAA-udgave', 'Eksempelårbog', 'Eksempelårbog 1900', NULL);
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55601, 'person', -55601, 'titel'), (-55602, 'person', -55602, 'titel'),
  (-55603, 'person', -55603, 'erhverv'), (-55604, 'person', -55603, 'uddannelse');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw, uforanderlig) VALUES
  (-55601, 'fact', -55601, 'eksempeltitel', NULL, false), (-55602, 'fact', -55602, 'eksempeltitel', NULL, false),
  (-55603, 'fact', -55603, 'exempel', NULL, true), (-55604, 'fact', -55604, 'eksempel', '17OO', true);
INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55603, -55441, 'Eksempelcitat'), (-55604, -55441, 'Eksempelcitat');
INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', -55601, -55601, 'afklaret'),
  ('fact', -55602, -55602, 'afklaret'), ('fact', -55603, -55603, 'afklaret'), ('fact', -55604, -55604, 'afklaret');

-- ---------- alle_handlinger: hver af de 71 handlinger fra et rigtigt kald af skriveren (ingen er syntetiske) ----------
-- Skriverne til medier rører kun rækker, ikke filerne i Storage, så også de kaldes rigtigt. Grenene dækker de skrivninger,
-- der kun sker af og til: til sidst skal tabellerne i historik_handling_regel() være præcis dem, kaldene faktisk ramte.
DO $oplysninger$
DECLARE v_a text; v_ny text; v_f text; v_ctx text := 'Eksempelcitat'; v_key text := 'eksempel:55641';
BEGIN
  v_a := pg_temp.th_h('red_tilfoej_oplysning', 'ny', format('public.red_tilfoej_oplysning(-55601, %L)->>%L', 'anden eksempeltitel', 'assertion_id'));
  PERFORM pg_temp.th_h('red_set_konklusion', 'skift', format('public.red_set_konklusion(%s)', v_a));
  v_ny := pg_temp.th_h('red_edit_oplysning', 'valgt', format('public.red_edit_oplysning(%s, %L)->>%L', v_a, 'rettet eksempeltitel', 'ny_assertion_id'));
  -- En erstatning rører to påstande, men er stadig én handling (loftet tæller kun den nye).
  PERFORM pg_temp.th_lig(pg_temp.th_h('red_edit_oplysning', 'erstatter',
    format('public.red_edit_oplysning(%s, %L, p_erstat_egen => true)->>%L', v_ny, 'erstattet eksempeltitel', 'erstattet')), 'true', 'alle_handlinger (erstatter)');
  PERFORM pg_temp.th_h('red_slet_oplysning', 'ikke valgt', format('public.red_slet_oplysning(%s)', v_a));
  PERFORM pg_temp.th_h('red_slet_oplysning', 'valgt og alene', 'public.red_slet_oplysning(-55602)');
  v_f := pg_temp.th_h('red_opret_fakta', 'ny', format('public.red_opret_fakta(%L, -55604, %L, %L)->>%L', 'person', 'erhverv', 'eksempelerhverv', 'fact_id'));
  PERFORM pg_temp.th_h('red_tilbagetraek_fakta', 'afklaret', format('public.red_tilbagetraek_fakta(%s)', v_f));
  INSERT INTO public.lineage(id, source_id, kode, navn, slaegtsnavn) VALUES (-55673, -55441, 'NF', 'Eksempelgrenen', 'Eksempelsen');
  PERFORM pg_temp.th_h('red_tilfoej_navneform', 'ny', format('public.red_tilfoej_navneform(-55673, %L, -55441)', 'Exempelsen'));
  PERFORM pg_temp.th_h('red_tilfoej_navneform', 'findes', format('public.red_tilfoej_navneform(-55673, %L, -55441)', 'Exempelsen'));
  PERFORM pg_temp.th_h('red_upsert_fakta', 'nyt faktum', format('public.red_upsert_fakta(%L, -55604, %L, %L)', 'person', 'uddannelse', 'eksempelskole'));
  PERFORM pg_temp.th_h('red_upsert_fakta', 'findes', format('public.red_upsert_fakta(%L, -55604, %L, %L)', 'person', 'uddannelse', 'anden eksempelskole'));

  PERFORM pg_temp.th_h('red_ret_ocr_paastand', 'tekst', format('public.red_ret_ocr_paastand(-55603, %L, %L)',
    jsonb_build_object('fact_id', -55603, 'faktatype', 'erhverv', 'vaerdi_tekst', 'exempel', 'date_raw', NULL, 'valgt_assertion_id', -55603,
      'citation_sources', jsonb_build_array(-55441)), '{"vaerdi_tekst": "eksempel"}'));
  PERFORM pg_temp.th_h('red_ret_ocr_paastand', 'dato', format('public.red_ret_ocr_paastand(-55604, %L, %L)',
    jsonb_build_object('fact_id', -55604, 'faktatype', 'uddannelse', 'vaerdi_tekst', 'eksempel', 'date_raw', '17OO', 'valgt_assertion_id', -55604,
      'citation_sources', jsonb_build_array(-55441)),
    '{"date_raw": "1700", "date_min": "1700-01-01", "date_max": "1700-12-31", "date_qualifier": "exact", "date_certainty": "certain"}'));

  INSERT INTO public.person_external_id(person_id, source_id, record_key) VALUES (-55605, -55641, 'P1');
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55605, 'person', -55605, 'navn'), (-55606, 'person', -55605, 'død');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw) VALUES (-55605, 'fact', -55605, 'Dorte Exempel', NULL), (-55606, 'fact', -55606, NULL, '17O1');
  INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55605, -55641, v_ctx), (-55606, -55641, v_ctx);
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', -55605, -55605, 'afklaret'), ('fact', -55606, -55606, 'afklaret');
  PERFORM pg_temp.th_h('red_ret_ocr_felt', 'navn', format('public.red_ret_ocr_felt(-55605, %L, %L, %L, %L, %L)', v_key, 'P1', 'navn',
    public.ocr_input_fingerprint(v_key, 'P1', 'navn', '{"value": "Dorte Exempel"}', v_ctx), '{"value": "Dorte Eksempel"}'));
  PERFORM pg_temp.th_h('red_ret_ocr_felt', 'køn', format('public.red_ret_ocr_felt(-55605, %L, %L, %L, %L, %L)', v_key, 'P1', 'koen',
    public.ocr_input_fingerprint(v_key, 'P1', 'koen', '{"value": null}', NULL), '{"value": "kvinde"}'));
  PERFORM pg_temp.th_h('red_ret_ocr_felt', 'udskudt', format('public.red_ret_ocr_felt(-55605, %L, %L, %L, %L, NULL, %L)', v_key, 'P1', 'doed',
    public.ocr_input_fingerprint(v_key, 'P1', 'doed', '{"raw": "17O1", "min": null, "max": null, "qualifier": null, "certainty": null}', v_ctx), 'udskudt'));
END
$oplysninger$;

DO $personen$
DECLARE v_p text; v_n text;
BEGIN
  v_p := pg_temp.th_h('red_opret_person', 'alt udfyldt', format('public.red_opret_person(%L, %L, false, %L, %L, %L)', 'Erik Eksempel', 'mand', '1700', '1750', 'eksempeltitel'));
  PERFORM pg_temp.th_h('red_set_koen', 'mand', format('public.red_set_koen(-55606, %L)', 'mand'));
  PERFORM pg_temp.th_h('red_set_levende', 'sand', 'public.red_set_levende(-55606, true)');
  PERFORM pg_temp.th_h('red_set_privat', 'sand', 'public.red_set_privat(-55606, true)');
  PERFORM pg_temp.th_h('red_set_feed_pin', 'pin', format('public.red_set_feed_pin(%L, %L)', 'portrait:-55607', 'pin'));
  PERFORM pg_temp.th_h('red_fjern_feed_pin', 'pin', format('public.red_fjern_feed_pin(%L)', 'portrait:-55607'));
  v_n := pg_temp.th_h('red_upsert_narrativ', 'ny', format('public.red_upsert_narrativ(%L, -55607, %L, false, -55441)', 'person', 'Eksempeltekst'));
  PERFORM pg_temp.th_h('red_upsert_narrativ', 'ret', format('public.red_upsert_narrativ(%L, -55607, %L, false, -55441)', 'person', 'Rettet eksempeltekst'));
  INSERT INTO public.haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, klausul) VALUES (-55601, 'person', -55607, v_n::bigint, 'eks', 'Eksempelklausul');
  PERFORM pg_temp.th_h('red_set_haendelse_status', 'skjult', format('public.red_set_haendelse_status(-55601, %L)', 'skjult'));
  PERFORM pg_temp.th_h('red_opret_kilde', 'ny', format('public.red_opret_kilde(%L)', 'Eksempelkilde nummer to'));
  INSERT INTO public.person(id, levende, staged) VALUES (-55645, false, true);
  PERFORM pg_temp.th_h('red_publicer_personer', 'én', 'public.red_publicer_personer(ARRAY[-55645]::bigint[])');
END
$personen$;

DO $familien$
DECLARE v_f1 text; v_f2 text; v_f3 text; v_a text;
BEGIN
  v_f1 := pg_temp.th_h('red_opret_union', 'ny', format('public.red_opret_union(-55608, -55609, %L, 1)', 'vielse'));
  v_f2 := pg_temp.th_h('red_opret_union', 'ny', format('public.red_opret_union(-55608, -55610, %L, 2)', 'vielse'));
  -- Redaktionens eget, tomme forhold kan fjernes igen (#552).
  v_f3 := pg_temp.th_h('red_opret_union', 'ny', format('public.red_opret_union(-55608, -55611, %L)', 'vielse'));
  PERFORM pg_temp.th_h('red_slet_familie', 'med to partnere', format('public.red_slet_familie(%s)', v_f3));
  INSERT INTO public.family(id, type) VALUES (-55601, 'vielse');
  v_f3 := '-55601';
  PERFORM pg_temp.th_h('red_tilfoej_partner', 'ny', format('public.red_tilfoej_partner(%s, -55611)', v_f3));
  PERFORM pg_temp.th_h('red_tilfoej_barn', 'uden forældreslot', format('public.red_tilfoej_barn(%s, -55612)', v_f1));
  PERFORM pg_temp.th_h('red_tilfoej_barn', 'adopteret', format('public.red_tilfoej_barn(%s, -55613, %L)', v_f1, 'adopteret_barn'));
  PERFORM pg_temp.th_h('red_set_familie_ordinal', 'barn', format('public.red_set_familie_ordinal(%s, -55612, %L, 2)', v_f1, 'barn'));
  PERFORM pg_temp.th_h('red_set_familie_type', 'ugift', format('public.red_set_familie_type(%s, %L)', v_f1, 'ugift union'));
  PERFORM pg_temp.th_h('red_set_familie_konfidens', 'barn', format('public.red_set_familie_konfidens(%s, -55612, %L, %L)', v_f1, 'barn', 'formodet'));
  PERFORM pg_temp.th_h('red_flyt_barn', 'med forældreslot', format('public.red_flyt_barn(%s, %s, -55612)', v_f1, v_f2));
  -- Et barn fra importen uden forældreslot: slottet (faktummet) oprettes ved flytningen.
  INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (v_f1::bigint, -55627, 'barn');
  PERFORM pg_temp.th_h('red_flyt_barn', 'uden forældreslot', format('public.red_flyt_barn(%s, %s, -55627)', v_f1, v_f2));
  -- En anden kildes påstand: konflikten skriver på konklusionen og familielinket; så vælges den, og barnet flyttes med.
  v_a := pg_temp.th_h('red_tilfoej_foraeldre_paastand', 'konflikt', format('public.red_tilfoej_foraeldre_paastand(-55612, %s, -55441)->>%L', v_f1, 'assertion_id'));
  PERFORM pg_temp.th_h('red_vaelg_foraeldre', 'flytter barnet', format('public.red_vaelg_foraeldre(%s, %L)', v_a, 'sikker'));
  v_a := pg_temp.th_h('red_tilfoej_foraeldre_paastand', 'første', format('public.red_tilfoej_foraeldre_paastand(-55614, %s, -55441)->>%L', v_f2, 'assertion_id'));
  PERFORM pg_temp.th_h('red_vaelg_foraeldre', 'barnet uden familie', format('public.red_vaelg_foraeldre(%s)', v_a));
  PERFORM pg_temp.th_h('red_slet_familie_link', 'barn', format('public.red_slet_familie_link(%s, -55614, %L)', v_f2, 'barn'));
  PERFORM pg_temp.th_h('red_tilfoej_barn', 'slottet er tilbagetrukket', format('public.red_tilfoej_barn(%s, -55614)', v_f1));
END
$familien$;

DO $relationer$
DECLARE v_r text;
BEGIN
  INSERT INTO public.organisation(id, navn) VALUES (-55601, 'Eksempelakademiet');
  v_r := pg_temp.th_h('red_relation', 'ny', format('public.red_relation(%L, -55615, %L, -55601, %L)', 'person', 'organisation', 'medlem'));
  -- Relationens note og evidens slettes med.
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('relation', v_r::bigint, 'Eksempelnote');
  INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES (-55607, 'relation', v_r::bigint, 'medlem', false);
  INSERT INTO public.citation(assertion_id, source_id) VALUES (-55607, -55441);
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation', v_r::bigint, -55607, 'afklaret');
  PERFORM pg_temp.th_h('red_slet_relation', 'med note', format('public.red_slet_relation(%s)', v_r));
  v_r := pg_temp.th_h('red_tilfoej_relation', 'ny', format('public.red_tilfoej_relation(-55615, %L, -55601, %L)', 'organisation', 'medlem'));
  v_r := pg_temp.th_h('red_tilfoej_embede', 'nævnt som', format('public.red_tilfoej_embede(-55615, -55601, %L, %L, true, -55441, NULL, %L)', 'præses', '1700', 'nævnt som præses 1700'));
  PERFORM pg_temp.th_h('red_ret_embede', 'rolle og nævnt som', (SELECT format('public.red_ret_embede(%s, %L, %L, false, %L)', r.id, 'medlem', '1700',
    jsonb_build_object('rolle', r.rolle, 'periode_raw', r.periode_raw, 'period_type', r.period_type, 'valgt_assertion_id', k.valgt_assertion_id))
    FROM public.relation r JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id WHERE r.id = v_r::bigint));
  PERFORM pg_temp.th_h('red_slet_relation', 'eget embede', format('public.red_slet_relation(%s)', v_r));

  -- Samme person og forskellige personer; markeringen får noter og kilder, før den fjernes.
  v_r := pg_temp.th_h('red_samme_som', 'ny', 'public.red_samme_som(-55616, -55617)');
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('relation', v_r::bigint, 'Eksempelnote');
  INSERT INTO public.citation(assertion_id, source_id) SELECT a.id, -55441 FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_r::bigint;
  PERFORM pg_temp.th_h('red_fjern_samme_som', 'med note', format('public.red_fjern_samme_som(%s)', v_r));
  v_r := pg_temp.th_h('red_ikke_samme_som', 'ny', 'public.red_ikke_samme_som(-55616, -55617)');
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('relation', v_r::bigint, 'Eksempelnote');
  INSERT INTO public.citation(assertion_id, source_id) SELECT a.id, -55441 FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_r::bigint;
  PERFORM pg_temp.th_h('red_fjern_ikke_samme_som', 'med note', format('public.red_fjern_ikke_samme_som(%s)', v_r));
END
$relationer$;

DO $fortaellinger$
DECLARE v_s text;
BEGIN
  v_s := pg_temp.th_h('red_opret_story', 'ny', format('public.red_opret_story(%L, -55618, %L, %L)', 'person', 'Eksempelfortælling', 'Eksempel'));
  PERFORM pg_temp.th_h('red_rediger_story', 'tekst', format('public.red_rediger_story(%s, %L, %L)', v_s, 'Rettet eksempelfortælling', 'Eksempel'));
  PERFORM pg_temp.th_h('red_set_story_kilder', 'nye', format('public.red_set_story_kilder(%s, %L)', v_s, '[{"source_id": -55441, "side": "1"}]'));
  PERFORM pg_temp.th_h('red_set_story_kilder', 'erstat', format('public.red_set_story_kilder(%s, %L)', v_s, '[{"source_id": -55442, "side": "2"}]'));
  PERFORM pg_temp.th_h('red_set_story_kilder', 'mange', format('public.red_set_story_kilder(%s, %L)', v_s,
    '[{"source_id": -55441, "side": "1"}, {"source_id": -55441, "side": "2"}, {"source_id": -55442, "side": "3"}, {"source_id": -55442, "side": "4"}]'));
  PERFORM pg_temp.th_h('red_set_story_status', 'publiceret', format('public.red_set_story_status(%s, %L)', v_s, 'publiceret'));
  -- Kun en kladde, der aldrig har været publiceret, kan slettes (her uden kilder; med kilder: kaskade_kan_fortrydes).
  v_s := pg_temp.th_h('red_opret_story', 'kladde', format('public.red_opret_story(%L, -55618, %L)', 'person', 'Anden eksempelfortælling'));
  PERFORM pg_temp.th_h('red_slet_story', 'uden kilder', format('public.red_slet_story(%s)', v_s));
END
$fortaellinger$;

DO $godser$
DECLARE v_e text; v_r text; v_r2 text;
BEGIN
  INSERT INTO public.estate(id, navn, slags, sted_id, godssted_id) VALUES (-55601, 'Eksempelhus', 'gård', NULL, NULL),
    (-55602, 'Eksempelhuus', 'gård', NULL, NULL), (-55603, 'Eksempelgrevskabet', 'grevskab', NULL, NULL);
  INSERT INTO public.place(id, navn, type) VALUES (-55601, 'Eksempelhus', 'gods');
  v_e := pg_temp.th_h('red_opret_estate', 'ny', format('public.red_opret_estate(%L)', 'Eksempelbro'));
  -- Navnet gemmes som kildens ordlyd på ejerforholdenes citationer uden citat.
  v_r := pg_temp.th_h('red_tilfoej_ejerforhold', 'med kilde', format('public.red_tilfoej_ejerforhold(-55619, -55602, %L, %L, -55441, NULL, %L)', 'ejer', '1700-1710', 'til Eksempelhuus'));
  UPDATE public.citation c SET citat_tekst = NULL FROM public.assertion a WHERE a.id = c.assertion_id AND a.target_type = 'relation' AND a.target_id = v_r::bigint;
  PERFORM pg_temp.th_h('red_saet_estate', 'nyt navn', format('public.red_saet_estate(-55602, %L, %L)', 'Eksempelhuset', 'gård'));
  PERFORM pg_temp.th_h('red_ret_ejerforhold', 'rolle og periode', format('public.red_ret_ejerforhold(%s, %L, %L)', v_r, 'medejer', '1700-1712'));
  v_r2 := pg_temp.th_h('red_tilfoej_ejerforhold', 'med kilde', format('public.red_tilfoej_ejerforhold(-55620, -55602, %L, %L, -55441, NULL, %L)', 'ejer', '1720', 'til Eksempelhuset'));
  UPDATE public.citation c SET citat_tekst = NULL FROM public.assertion a WHERE a.id = c.assertion_id AND a.target_type = 'relation' AND a.target_id = v_r2::bigint;
  PERFORM pg_temp.th_h('red_kopier_ejerforhold', 'med citat', format('public.red_kopier_ejerforhold(%s, -55601, %L)', v_r2, 'til Eksempelhuset med Eksempelhus'));
  v_r2 := pg_temp.th_h('red_tilfoej_ejerforhold', 'med kilde', format('public.red_tilfoej_ejerforhold(-55621, -55602, %L, %L, -55441, NULL, %L)', 'ejer', '1730', 'til Eksempelhuset'));
  UPDATE public.citation c SET citat_tekst = NULL FROM public.assertion a WHERE a.id = c.assertion_id AND a.target_type = 'relation' AND a.target_id = v_r2::bigint;
  PERFORM pg_temp.th_h('red_hoerer_under', 'ny', format('public.red_hoerer_under(-55602, -55603, %L, -55441, %L)', '1710-1720', 'under Eksempelgrevskabet'));
  UPDATE public.estate SET sted_id = -55431, godssted_id = -55601 WHERE id = -55602;
  PERFORM pg_temp.th_h('red_opret_vaaben', 'ny', format('public.red_opret_vaaben(%L, %L)', 'Eksempelstjerne', 'Eksempelnote'));
  PERFORM pg_temp.th_h('red_sammenlaeg_estate', 'med ejer og sted', 'public.red_sammenlaeg_estate(-55602, -55601)');
END
$godser$;

DO $medier$
DECLARE v_m text; v_m2 text; v_r bigint;
BEGIN
  INSERT INTO public.coat_of_arms(id, blasonering) VALUES (-55601, 'Eksempelskjold'), (-55602, 'Andet eksempelskjold');
  -- red_upload_media skriver mediet og dets koblinger; filen selv lægger klienten i Storage, før skriveren kaldes.
  v_m := pg_temp.th_h('red_upload_media', 'med person', format('public.red_upload_media(%L, %L, %L, %L, p_afbildet_person_id => -55622, p_sha256 => %L)',
    'portræt', 'Eksempelfoto', 'eksempel/55601.jpg', 'image/jpeg', repeat('a', 64)));
  PERFORM pg_temp.th_h('red_bekraeft_media_upload', 'klar', format('public.red_bekraeft_media_upload(%s, 10, %L)', v_m, repeat('a', 64)));
  PERFORM pg_temp.th_h('red_opdater_media', 'titel', format('public.red_opdater_media(%s, %L)', v_m, 'Rettet eksempelfoto'));
  PERFORM pg_temp.th_h('red_erstat_media_fil', 'ny fil', format('public.red_erstat_media_fil(%s, %L, %L, 11, 10, 10, %L, NULL, %L)', v_m, 'eksempel/55602.jpg', 'image/jpeg', repeat('b', 64),
    '[{"tier": "thumb", "storage_path": "eksempel/55602-t.jpg", "mime": "image/jpeg"}]'));
  PERFORM pg_temp.th_h('red_set_media_rettigheder', 'med licens', format('public.red_set_media_rettigheder(%s, %L, true, %L)', v_m, 'fri', 'Eksempellicens'));
  PERFORM pg_temp.th_h('red_saet_portraet', 'sæt', format('public.red_saet_portraet(-55622, %s)', v_m));
  -- Status og flag er uændrede, så mediets række logges ikke: kun de tre oplysninger.
  PERFORM pg_temp.th_h('red_set_media_rettigheder', 'kun oplysninger', format('public.red_set_media_rettigheder(%s, %L, true, %L, %L, %L)', v_m, 'fri', 'Anden eksempellicens', 'Eksempelhenvisning', 'Eksempeltilladelse'));
  -- Et skift rører begge portrætters relationer, men kun én person.
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -55622, 'media', -55461, 'afbildet');
  PERFORM pg_temp.th_h('red_saet_portraet', 'skift', 'public.red_saet_portraet(-55622, -55461)');
  PERFORM pg_temp.th_h('red_saet_portraet', 'ryd', 'public.red_saet_portraet(-55622)');
  SELECT r.id INTO v_r FROM public.relation r WHERE r.subjekt_type = 'person' AND r.subjekt_id = -55622 AND r.objekt_type = 'media' AND r.objekt_id = v_m::bigint;
  PERFORM pg_temp.th_h('red_slet_medierelation_uden_evidens', 'afbildet', format('public.red_slet_medierelation_uden_evidens(%s)', v_r));

  v_m2 := pg_temp.th_h('red_upload_media', 'med våben', format('public.red_upload_media(%L, %L, %L, %L, p_objekt_type => %L, p_objekt_id => -55601, p_sha256 => %L)',
    'våben', 'Eksempelvåben', 'eksempel/55603.jpg', 'image/jpeg', 'coat_of_arms', repeat('c', 64)));
  PERFORM pg_temp.th_h('red_saet_vaabenmaerke', 'sæt', format('public.red_saet_vaabenmaerke(-55601, %s)', v_m2));
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('media', -55461, 'coat_of_arms', -55601, 'afbildet');
  PERFORM pg_temp.th_h('red_saet_vaabenmaerke', 'skift', 'public.red_saet_vaabenmaerke(-55601, -55461)');
  PERFORM pg_temp.th_h('red_saet_vaaben', 'sæt', format('public.red_saet_vaaben(%L, -55471, -55601)', 'slaegt'));
  PERFORM pg_temp.th_h('red_saet_vaaben', 'skift', format('public.red_saet_vaaben(%L, -55471, -55602)', 'slaegt'));

  PERFORM pg_temp.th_h('red_fjern_media', 'blødt', format('public.red_fjern_media(%s)', v_m));
  PERFORM pg_temp.th_h('red_genopret_media', 'igen', format('public.red_genopret_media(%s)', v_m));
  INSERT INTO public.media(id, slags, titel, upload_status) VALUES (-55601, 'portræt', 'Fjernet eksempelfoto', 'fjernet');
  PERFORM pg_temp.th_h('red_udrens_media', 'fjernet', 'public.red_udrens_media(-55601)');
END
$medier$;

DO $steder$
DECLARE v_s1 text; v_s2 text; v_f bigint; v_cs bigint;
BEGIN
  v_s1 := pg_temp.th_h('sted_opret', 'by', format('public.red_opret_sted(%L, %L)->>%L', 'Eksempelhavn', 'by', 'id'));
  v_s2 := pg_temp.th_h('sted_opret', 'by', format('public.red_opret_sted(%L, %L)->>%L', 'Eksempelhaven', 'by', 'id'));
  PERFORM pg_temp.th_h('sted_ret', 'nyt navn', format('public.red_ret_sted(%s, %L, %L, NULL)', v_s1, 'Eksempelhamn', 'by'));
  PERFORM pg_temp.th_h('sted_ret', 'kun type', format('public.red_ret_sted(%s, %L, %L, NULL)', v_s1, 'Eksempelhamn', 'bydel'));

  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55611, 'person', -55623, 'fødsel', -55432), (-55612, 'person', -55624, 'fødsel', -55432);
  PERFORM pg_temp.th_h('sted_flyt_fakta', 'med ny navneform', format('public.red_flyt_fakta_sted(ARRAY[-55611, -55612]::bigint[], %s, %L, %L)', v_s1, 'Eksempelhavnen ved Stranden', 'ved Stranden'));
  SELECT n.id INTO v_f FROM public.place_navneform n WHERE n.place_id = v_s1::bigint AND n.navneform = 'Eksempelhavnen ved Stranden';
  PERFORM pg_temp.th_h('sted_navneform_detalje', 'fjern', format('public.red_ret_navneform_detalje(%s, NULL)', v_f));
  PERFORM pg_temp.th_h('sted_flyt_fakta', 'uden navneform', format('public.red_flyt_fakta_sted(ARRAY[-55612]::bigint[], %s)', v_s2));

  -- Sammenlægning af et sted med fakta (ét uden navneform, som kobles til det gamle navn), navneformer, et gods og et barnested.
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55614, 'person', -55628, 'fødsel', v_s1::bigint);
  INSERT INTO public.place(id, navn, type, parent_id) VALUES (-55602, 'Eksempelkirke', 'kirke', v_s1::bigint);
  INSERT INTO public.estate(id, navn, slags, sted_id) VALUES (-55604, 'Eksempelgaarden', 'gård', v_s1::bigint);
  PERFORM pg_temp.th_h('sted_sammenlaeg', 'med det hele', format('public.red_sammenlaeg_sted(%s, %s, %L)', v_s1, v_s2, 'hamn'));

  INSERT INTO public.estate(id, navn, slags) VALUES (-55605, 'Eksempelnæs', 'gård');
  v_s1 := pg_temp.th_h('kort_placer_gods', 'nyt godssted', format('public.red_placer_gods(-55605, 55.5, 10.5, %L)', 'sikker'));
  PERFORM pg_temp.th_h('kort_placer_sted', 'flyt', format('public.red_placer_sted(%s, 55.6, 10.6, %L)', v_s1, 'omtrentlig'));

  -- Flyttes de sidste fakta fra relative henvisninger (»sammesteds«), slettes de. Det er en flytning og ikke en sammenlægning,
  -- også når flere slettes i samme kald, og den kan fortrydes.
  INSERT INTO public.place(id, navn, type) VALUES (-55603, 'sammesteds', 'relativ_henvisning'), (-55604, 'samme kirke', 'relativ_henvisning');
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55613, 'person', -55623, 'død', -55603), (-55615, 'person', -55624, 'død', -55604);
  PERFORM pg_temp.th_h('sted_flyt_fakta', 'fra relative henvisninger', format('public.red_flyt_fakta_sted(ARRAY[-55613, -55615]::bigint[], %s)', v_s2));
  SELECT p.cs INTO v_cs FROM th_proeve p WHERE p.handling = 'sted_flyt_fakta' AND p.gren = 'fra relative henvisninger';
  PERFORM pg_temp.th_lig((SELECT count(*)::text FROM public.change_event ce WHERE ce.change_set_id = v_cs AND ce.tabel = 'place' AND ce.op = 'DELETE'), '2', 'flyt_fra_relativ_henvisning (slettede)');
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.th_lig((SELECT string_agg(f.sted_id::text, ' ' ORDER BY f.id DESC) FROM public.fact f WHERE f.id IN (-55613, -55615)), '-55603 -55604', 'flyt_fra_relativ_henvisning (fortrudt)');

  -- Står faktaene allerede på stedet, kobles de kun til en navneform: først en ny, så en, der findes.
  INSERT INTO public.place_navneform(id, place_id, navneform, oprindelse, opslag) VALUES (-55601, v_s2::bigint, 'Eksempelhaverne', 'redaktion', true);
  PERFORM pg_temp.th_h('sted_flyt_fakta', 'kun ny navneform', format('public.red_flyt_fakta_sted(ARRAY[-55611, -55612]::bigint[], %s, %L)', v_s2, 'Eksempelhavens Kirke'));
  PERFORM pg_temp.th_h('sted_flyt_fakta', 'skift af navneform', format('public.red_flyt_fakta_sted(ARRAY[-55611, -55612]::bigint[], %s, %L)', v_s2, 'Eksempelhaverne'));

  -- Sletning af et ubrugt sted (#746): et sted med en navneform og en ubrugt relativ henvisning. Det er ikke en sammenlægning.
  INSERT INTO public.place(id, navn, type) VALUES (-55606, 'Eksempeltorp', 'by'), (-55607, 'sammesteds', 'relativ_henvisning');
  INSERT INTO public.place_navneform(place_id, navneform, oprindelse) VALUES (-55606, 'Eksempeltorpe', 'redaktion');
  PERFORM pg_temp.th_h('red_slet_sted', 'med navneform', 'public.red_slet_sted(-55606)');
  PERFORM pg_temp.th_h('red_slet_sted', 'relativ henvisning', 'public.red_slet_sted(-55607)');
END
$steder$;

-- ---------- kaskade_kan_fortrydes: sletningen skrev også på en fortælling (#784) ----------
-- Peger en fortælling på den slettede relation, mister den sit link (ON DELETE SET NULL), og slettes en fortælling med kilder,
-- slettes kilderne med (CASCADE). Databasen logger kaskaden efter rækken, der udløste den; red_fortryd_change_set genskaber den
-- derfor lige efter sin forælder. Sættet er en handling, og fortrydelsen giver fortællingerne og kilderne igen, uændrede.
CREATE FUNCTION pg_temp.th_fortaellinger() RETURNS text LANGUAGE sql AS $f$
  SELECT concat((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.id) FROM public.story s), (SELECT jsonb_agg(to_jsonb(k) ORDER BY k.id) FROM public.story_kilde k),
                (SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.relation r));
$f$;
CREATE FUNCTION pg_temp.th_kaskade(p_handling text, p_expr text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint; v_foer text := pg_temp.th_fortaellinger();
BEGIN
  PERFORM pg_temp.th_h(p_handling, 'med fortælling', p_expr);
  SELECT p.cs INTO v_cs FROM th_proeve p WHERE p.handling = p_handling AND p.gren = 'med fortælling';
  IF NOT EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = v_cs AND ce.tabel IN ('story','story_kilde')) THEN
    RAISE EXCEPTION 'TILLID_HISTORIK kaskade_kan_fortrydes: % rørte ingen fortælling', p_handling;
  END IF;
  -- En nyere ændring på fortællingen afvises stadig. For red_slet_story er fortællingen væk, så der er intet at ændre.
  IF p_handling <> 'red_slet_story' THEN
    BEGIN
      UPDATE public.story s SET tekst = 'Nyere eksempelhistorie' FROM public.change_event ce
       WHERE ce.change_set_id = v_cs AND ce.tabel = 'story' AND s.id = (ce.row_pk->>'id')::bigint;
      PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_cs));
      RAISE EXCEPTION 'TILLID_HISTORIK kaskade_kan_fortrydes: % overskrev en nyere ændring', p_handling USING ERRCODE = 'TH002';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM NOT LIKE 'FEJL: nyere ændring rører story/%' THEN RAISE; END IF;
    END;
  END IF;
  -- Er sletningens egen hændelse fjernet fra loggen (fuld personsletning), er resten ingen handling.
  BEGIN
    DELETE FROM public.change_event ce WHERE ce.change_set_id = v_cs AND ce.op = 'DELETE' AND ce.tabel <> 'story_kilde';
    PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'kaskade_kan_fortrydes (kun kaskaden tilbage) ' || p_handling);
    RAISE EXCEPTION 'rul tilbage' USING ERRCODE = 'TH003';
  EXCEPTION WHEN SQLSTATE 'TH003' THEN NULL;
  END;
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.th_lig(pg_temp.th_fortaellinger(), v_foer, 'kaskade_kan_fortrydes ' || p_handling);
END
$f$;
DO $kaskade$
DECLARE v_r bigint; v_cs bigint; v_foer text;
BEGIN
  INSERT INTO public.story(id, subjekt_type, subjekt_id, tekst, skabt_af) SELECT -g, 'person', -55629, 'Eksempelhistorie', '11000000-0000-0000-0000-00000000ca03' FROM generate_series(55601, 55609) g;
  INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55601, 'person', -55629, 'organisation', -55601, 'medlem'),
    (-55602, 'person', -55629, 'media', -55461, 'afbildet'), (-55603, 'lineage', -55472, 'coat_of_arms', -55601, 'vaaben'),
    (-55607, 'person', -55629, 'organisation', -55601, 'stifter');
  UPDATE public.story SET relation_id = id WHERE id BETWEEN -55603 AND -55601;
  PERFORM pg_temp.th_kaskade('red_slet_relation', 'public.red_slet_relation(-55601)');
  PERFORM pg_temp.th_kaskade('red_slet_medierelation_uden_evidens', 'public.red_slet_medierelation_uden_evidens(-55602)');
  PERFORM pg_temp.th_kaskade('red_saet_vaaben', format('public.red_saet_vaaben(%L, -55472, -55602)', 'lineage'));
  v_r := (pg_temp.th_kald('public.red_samme_som(-55616, -55617)')).svar::bigint;
  UPDATE public.story SET relation_id = v_r WHERE id = -55604;
  PERFORM pg_temp.th_kaskade('red_fjern_samme_som', format('public.red_fjern_samme_som(%s)', v_r));
  PERFORM pg_temp.th_som(format('SELECT public.red_fjern_samme_som(%s)', v_r));
  v_r := (pg_temp.th_kald('public.red_ikke_samme_som(-55616, -55617)')).svar::bigint;
  UPDATE public.story SET relation_id = v_r WHERE id = -55605;
  PERFORM pg_temp.th_kaskade('red_fjern_ikke_samme_som', format('public.red_fjern_ikke_samme_som(%s)', v_r));
  INSERT INTO public.story_kilde(story_id, source_id) VALUES (-55606, -55441), (-55606, -55442);
  PERFORM pg_temp.th_kaskade('red_slet_story', 'public.red_slet_story(-55606)');

  -- Samme fortælling rørt før, under og efter kaskaden, og to forældre slettet i én sætning: hver rækkes egne hændelser
  -- fortrydes stadig baglæns.
  INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55691, 'person', -55629, 'fødsel', -55431), (-55692, 'person', -55629, 'død', -55431);
  INSERT INTO public.place_navneform(id, place_id, navneform, oprindelse) VALUES (-55691, -55431, 'Eksempelkaskaden', 'redaktion');
  INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (-55691, -55691);
  UPDATE public.story SET relation_id = -55607, fact_id = -55691 WHERE id = -55607;
  UPDATE public.story SET fact_id = -55692 WHERE id = -55608;
  v_foer := pg_temp.th_fortaellinger() || (SELECT jsonb_agg(to_jsonb(f) ORDER BY f.id)::text FROM public.fact f) || (SELECT jsonb_agg(to_jsonb(f) ORDER BY f.fact_id)::text FROM public.fact_stedform f);
  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    UPDATE public.story SET tekst = 'Rettet før' WHERE id = -55607;
    DELETE FROM public.relation WHERE id = -55607;
    UPDATE public.story SET tekst = 'Rettet imellem' WHERE id = -55607;
    DELETE FROM public.fact WHERE id IN (-55691, -55692);
    UPDATE public.story SET tekst = 'Rettet efter' WHERE id = -55607$q$);
  PERFORM pg_temp.th_lig((SELECT string_agg(ce.tabel || ':' || ce.op, ' ' ORDER BY (ce.tabel || ':' || ce.op) COLLATE "C") FROM public.change_event ce WHERE ce.change_set_id = v_cs),
    'fact:DELETE fact:DELETE fact_stedform:DELETE relation:DELETE story:UPDATE story:UPDATE story:UPDATE story:UPDATE story:UPDATE story:UPDATE', 'kaskade_kan_fortrydes (hændelserne)');
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.th_lig(pg_temp.th_fortaellinger() || (SELECT jsonb_agg(to_jsonb(f) ORDER BY f.id)::text FROM public.fact f) || (SELECT jsonb_agg(to_jsonb(f) ORDER BY f.fact_id)::text FROM public.fact_stedform f),
    v_foer, 'kaskade_kan_fortrydes (blandet sæt)');

  -- En forælder, der er genskabt, før henvisningen nulstilles, er ikke slettet: nulstillingen er en almindelig ændring og
  -- beholder sin plads i rækkefølgen, også når forælderen siden slettes igen.
  UPDATE public.story SET relation_id = NULL WHERE id = -55609;
  v_foer := pg_temp.th_fortaellinger();
  v_cs := pg_temp.th_syntetisk('eksempel', $q$
    DELETE FROM public.relation WHERE id = -55602;
    INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55602, 'person', -55629, 'media', -55461, 'afbildet');
    UPDATE public.story SET relation_id = -55602 WHERE id = -55609;
    UPDATE public.story SET relation_id = NULL WHERE id = -55609;
    DELETE FROM public.relation WHERE id = -55602$q$);
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.th_lig(pg_temp.th_fortaellinger(), v_foer, 'kaskade_kan_fortrydes (genskabt forælder)');

  -- Med force får fortællingen kun sit link igen: en nyere status, privat-markering og tekst består, og en fortælling, der
  -- er slettet siden, kommer ikke tilbage sammen med forbindelsen.
  UPDATE public.story SET relation_id = -55602, status = 'publiceret' WHERE id IN (-55609, -55608);
  v_cs := pg_temp.th_som('SELECT public.red_slet_medierelation_uden_evidens(-55602)');
  UPDATE public.story SET status = 'arkiveret', privat = true, tekst = 'Nyere tekst' WHERE id = -55609;
  DELETE FROM public.story WHERE id = -55608;
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s, true)', v_cs));
  PERFORM pg_temp.th_lig((SELECT string_agg(concat_ws(' ', s.id, s.relation_id, s.status, s.privat, s.tekst), ' | ') FROM public.story s WHERE s.id IN (-55609, -55608)),
    '-55609 -55602 arkiveret t Nyere tekst', 'kaskade_kan_fortrydes (force)');

  -- Kontrollen for døde links gælder også en genskabt fortælling med kilder, også med force.
  INSERT INTO public.person(id, levende, staged) VALUES (784699, false, false);
  UPDATE public.story SET tekst = 'Eksempel: [[person:784699|Eksempel]]' WHERE id = -55609;
  INSERT INTO public.story_kilde(story_id, source_id) VALUES (-55609, -55441);
  v_cs := pg_temp.th_som('SELECT public.red_slet_story(-55609)');
  DELETE FROM public.person WHERE id = 784699;
  BEGIN
    PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s, true)', v_cs));
    RAISE EXCEPTION 'TILLID_HISTORIK kaskade_kan_fortrydes: et dødt link blev genskabt';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'FORTRYD_DOED_LINK: person %' THEN RAISE; END IF;
  END;
END
$kaskade$;

-- ---------- publicering_taeller_personer ----------
DO $publicering$
DECLARE v_cs bigint; v_saet jsonb; v_id bigint;
BEGIN
  INSERT INTO public.person(id, levende, staged) SELECT -g, false, true FROM generate_series(55651, 55654) g;
  INSERT INTO public.person_external_id(person_id, source_id) SELECT -g, -55642 FROM generate_series(55651, 55654) g;
  PERFORM pg_temp.th_h('red_publicer_udgave', 'fire personer', 'public.red_publicer_udgave(-55642)');
  SELECT p.cs INTO v_cs FROM th_proeve p WHERE p.handling = 'red_publicer_udgave';
  PERFORM pg_temp.th_lig((SELECT cs.subjekt_type || ':' || cs.subjekt_id FROM public.change_set cs WHERE cs.id = v_cs), 'source:-55642', 'publicering_taeller_personer (subjekt)');
  v_saet := pg_temp.th_saet(v_cs, 'source', -55642, 'publicering_taeller_personer (kilden)');
  PERFORM pg_temp.th_lig(v_saet->>'handling', 'red_publicer_udgave', 'publicering_taeller_personer (handling)');
  PERFORM pg_temp.th_lig(v_saet->>'antal_poster', '4', 'publicering_taeller_personer (antal)');
  PERFORM pg_temp.th_lig(jsonb_array_length(v_saet->'poster')::text, '4', 'publicering_taeller_personer (poster)');
  FOR v_id IN SELECT -g FROM generate_series(55651, 55654) g LOOP
    PERFORM pg_temp.th_lig(pg_temp.th_saet(v_cs, 'person', v_id, 'publicering_taeller_personer')->>'handling', 'red_publicer_udgave', 'publicering_taeller_personer (personen)');
  END LOOP;
END
$publicering$;

-- ---------- alle_handlinger, opgørelsen: 71 handlinger, og hver regels tabeller er præcis de ramte ----------
DO $opgoerelse$
DECLARE r record; v_cs bigint; v_n int;
  -- Fire mediehandlinger, hvor databasen kan genskabe rækken, men ikke filen i Storage: klienten tilbyder ikke »Fortryd«.
  v_filer text[] := ARRAY['red_bekraeft_media_upload','red_erstat_media_fil','red_udrens_media','red_upload_media'];
  -- Handlinger, hvor alle prøvede grene bestod fortrydelsesbeviset (ekskl. v_filer). Læses af packages/core (drifttest).
  v_kan text[] := ARRAY[
    'kort_placer_gods', 'kort_placer_sted', 'red_edit_oplysning', 'red_fjern_feed_pin', 'red_fjern_ikke_samme_som',
    'red_fjern_media', 'red_fjern_samme_som', 'red_flyt_barn', 'red_genopret_media', 'red_hoerer_under', 'red_ikke_samme_som',
    'red_kopier_ejerforhold', 'red_opdater_media', 'red_opret_estate', 'red_opret_fakta', 'red_opret_kilde',
    'red_opret_person', 'red_opret_story', 'red_opret_union', 'red_opret_vaaben', 'red_publicer_personer', 'red_publicer_udgave',
    'red_rediger_story', 'red_relation', 'red_ret_ejerforhold', 'red_ret_embede', 'red_ret_ocr_felt', 'red_ret_ocr_paastand',
    'red_saet_estate', 'red_saet_portraet', 'red_saet_vaaben', 'red_saet_vaabenmaerke', 'red_samme_som', 'red_sammenlaeg_estate',
    'red_set_familie_konfidens', 'red_set_familie_ordinal', 'red_set_familie_type', 'red_set_feed_pin', 'red_set_haendelse_status',
    'red_set_koen', 'red_set_konklusion', 'red_set_levende', 'red_set_media_rettigheder', 'red_set_privat',
    'red_set_story_kilder', 'red_set_story_status', 'red_slet_familie', 'red_slet_familie_link', 'red_slet_medierelation_uden_evidens',
    'red_slet_oplysning', 'red_slet_relation', 'red_slet_sted', 'red_slet_story', 'red_tilbagetraek_fakta', 'red_tilfoej_barn',
    'red_tilfoej_ejerforhold', 'red_tilfoej_embede', 'red_tilfoej_foraeldre_paastand', 'red_tilfoej_navneform', 'red_tilfoej_oplysning', 'red_tilfoej_partner',
    'red_tilfoej_relation', 'red_upsert_fakta', 'red_upsert_narrativ', 'red_vaelg_foraeldre', 'sted_flyt_fakta',
    'sted_navneform_detalje', 'sted_opret', 'sted_ret', 'sted_sammenlaeg'];
  v_maalt text[];
BEGIN
  SELECT count(DISTINCT h.handling) INTO v_n FROM private.historik_handling_regel() h;
  PERFORM pg_temp.th_lig(v_n::text, '74', 'alle_handlinger (reglens handlinger)');
  PERFORM pg_temp.th_lig(
    (SELECT string_agg(DISTINCT p.handling, ' ' ORDER BY p.handling) FROM th_proeve p),
    (SELECT string_agg(DISTINCT h.handling, ' ' ORDER BY h.handling) FROM private.historik_handling_regel() h), 'alle_handlinger (prøvede og regel)');
  -- En handling med flere rækker dækker de tabeller, rækkerne har tilsammen. En slettet relativ henvisning har sit eget navn i reglen.
  FOR r IN SELECT h.handling, (SELECT string_agg(DISTINCT t COLLATE "C", ' ' ORDER BY t COLLATE "C") FROM private.historik_handling_regel() x CROSS JOIN unnest(x.tabeller) t WHERE x.handling = h.handling) AS regel,
                  (SELECT string_agg(DISTINCT m.tabel COLLATE "C", ' ' ORDER BY m.tabel COLLATE "C") FROM th_proeve p JOIN public.change_event ce ON ce.change_set_id = p.cs
                     CROSS JOIN LATERAL (SELECT CASE WHEN ce.tabel = 'place' AND ce.op = 'DELETE' AND ce.foer->>'type' = 'relativ_henvisning' THEN 'relativ_henvisning' ELSE ce.tabel END AS tabel) m
                    WHERE p.handling = h.handling) AS maalt
             FROM (SELECT DISTINCT x.handling FROM private.historik_handling_regel() x) h ORDER BY h.handling LOOP
    PERFORM pg_temp.th_lig(r.maalt, r.regel, format('alle_handlinger (tabellerne for %s)', r.handling));
  END LOOP;
  -- Siden giver det samme som opslaget pr. sæt.
  IF EXISTS (SELECT 1 FROM private.historik_side_json((SELECT array_agg(p.cs) FROM th_proeve p), 'person', -55601) j JOIN th_proeve p ON p.cs = j.change_set_id
              WHERE j.saet->>'handling' IS DISTINCT FROM p.handling)
     OR (SELECT count(*) FROM private.historik_side_json((SELECT array_agg(p.cs) FROM th_proeve p), 'person', -55601)) <> (SELECT count(*) FROM th_proeve) THEN
    RAISE EXCEPTION 'TILLID_HISTORIK alle_handlinger: siden og opslaget pr. sæt er uenige';
  END IF;
  -- Fortrydelsesbeviset: fejlene udskrives med deres tekst, de beståede kun som antal.
  FOR r IN SELECT p.handling, p.gren, p.fortrydelse FROM th_proeve p WHERE p.fortrydelse <> 'ok' ORDER BY p.handling, p.nr LOOP
    RAISE NOTICE 'FORTRYDELSE_FEJL % (%): %', r.handling, r.gren, r.fortrydelse;
  END LOOP;
  SELECT coalesce(array_agg(t.handling ORDER BY t.handling COLLATE "C"), ARRAY[]::text[]) INTO v_maalt
    FROM (SELECT p.handling FROM th_proeve p GROUP BY p.handling HAVING bool_and(p.fortrydelse = 'ok')) t WHERE NOT t.handling = ANY (v_filer);
  RAISE NOTICE 'FORTRYDELSE_OK % handlinger ud over dem med filer', cardinality(v_maalt);
  PERFORM pg_temp.th_lig((SELECT string_agg(x, ' ' ORDER BY x COLLATE "C") FROM unnest(v_kan) x),
    (SELECT string_agg(x, ' ' ORDER BY x COLLATE "C") FROM unnest(v_maalt) x), 'alle_handlinger (fortrydelsesbeviset: v_kan er de målte ok minus v_filer)');
  -- Én hændelse i en tabel uden for reglen gør hvert af sættene til ingen handling.
  FOR v_cs IN SELECT p.cs FROM th_proeve p LOOP
    INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter)
      VALUES (v_cs, 1000000, 'historical_event', '{"id": -55699}', 'INSERT', NULL, '{"id": -55699}');
    PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'alle_handlinger (en fremmed hændelse)');
  END LOOP;
END
$opgoerelse$;

-- ---------- ceremoni_uden_handling: samme skriver på to forskellige mål i én transaktion er ikke én brugerhandling ----------
-- begin_change_set genbruger transaktionens sæt, så en ceremoni med mange kald giver ét sæt med skriverens operation og tabeller.
-- Hver handling med et loft har mindst én række: først fixturerne (opsaet, uden ændringssæt), så de to kald. Hvert kald alene
-- skal give handlingen, begge i ét sæt ingen. Alt rulles tilbage efter hver række.
CREATE FUNCTION pg_temp.th_loft(p_handling text, p_gren text, p_opsaet text, p_kald1 text, p_kald2 text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_kald text; v_cs bigint;
BEGIN
  IF p_opsaet IS NOT NULL THEN EXECUTE p_opsaet; END IF;
  FOREACH v_kald IN ARRAY ARRAY[p_kald1, p_kald2] LOOP
    BEGIN
      v_cs := pg_temp.th_som('SELECT public.' || v_kald);
      PERFORM pg_temp.th_lig(private.historik_handling(v_cs), p_handling, format('ceremoni_uden_handling %s (%s), alene: %s', p_handling, p_gren, v_kald));
      RAISE EXCEPTION 'rul tilbage' USING ERRCODE = 'TH001';
    EXCEPTION WHEN SQLSTATE 'TH001' THEN NULL;
    END;
  END LOOP;
  v_cs := pg_temp.th_som('SELECT public.' || p_kald1 || '; SELECT public.' || p_kald2);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, format('ceremoni_uden_handling %s (%s), to mål i ét sæt', p_handling, p_gren));
  RAISE EXCEPTION 'rul tilbage' USING ERRCODE = 'TH001';
EXCEPTION WHEN SQLSTATE 'TH001' THEN NULL;
END
$f$;

INSERT INTO public.person(id, levende, staged) SELECT -g, false, false FROM generate_series(55801, 55840) g;
INSERT INTO public.person_external_id(person_id, source_id, record_key) VALUES (-55807, -55641, 'P7'), (-55808, -55641, 'P8');
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-55801, 'person', -55801, 'titel'), (-55802, 'person', -55802, 'titel'),
  (-55803, 'person', -55805, 'erhverv'), (-55804, 'person', -55806, 'erhverv'), (-55805, 'person', -55813, 'forældrefamilie'), (-55806, 'person', -55814, 'forældrefamilie');
INSERT INTO public.family(id, type) SELECT -g, 'vielse' FROM generate_series(55801, 55804) g;
INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55801, -55823, 'partner'), (-55802, -55824, 'partner'), (-55801, -55813, 'barn'), (-55801, -55814, 'barn');
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, objekt_type, objekt_id, uforanderlig) VALUES
  (-55801, 'fact', -55801, 'eksempeltitel', NULL, NULL, false), (-55802, 'fact', -55802, 'eksempeltitel', NULL, NULL, false),
  (-55811, 'fact', -55801, 'anden eksempeltitel', NULL, NULL, false), (-55812, 'fact', -55802, 'anden eksempeltitel', NULL, NULL, false),
  (-55803, 'fact', -55803, 'exempel', NULL, NULL, true), (-55804, 'fact', -55804, 'exempel', NULL, NULL, true),
  (-55805, 'fact', -55805, 'barn', 'family', -55801, true), (-55806, 'fact', -55806, 'barn', 'family', -55801, true),
  (-55815, 'fact', -55805, 'barn', 'family', -55802, true), (-55816, 'fact', -55806, 'barn', 'family', -55802, true);
INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55803, -55441, 'Eksempelcitat'), (-55804, -55441, 'Eksempelcitat');
INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) SELECT 'fact', -g, -g, 'afklaret' FROM generate_series(55801, 55806) g;
INSERT INTO public.narrative(id, subjekt_type, subjekt_id, tekst, privat) VALUES (-55801, 'person', -55801, 'Eksempeltekst', false);
INSERT INTO public.haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, klausul) VALUES (-55801, 'person', -55801, -55801, 'a', 'Eksempelklausul'), (-55802, 'person', -55801, -55801, 'b', 'Eksempelklausul');
INSERT INTO public.story(id, subjekt_type, subjekt_id, tekst, skabt_af) SELECT -g, 'person', -55801, 'Eksempelhistorie', '11000000-0000-0000-0000-00000000ca03' FROM generate_series(55801, 55802) g;
INSERT INTO public.estate(id, navn, slags) VALUES (-55801, 'Eksempelå', 'gård'), (-55802, 'Eksempelås', 'gård'), (-55803, 'Eksempelbjerg', 'gård'), (-55804, 'Eksempelkrog', 'gård'), (-55805, 'Eksempelbaroniet', 'baroni');
INSERT INTO public.coat_of_arms(id, blasonering) VALUES (-55801, 'Eksempelskjold'), (-55802, 'Andet eksempelskjold');
-- En slægt og en linje med samme id: loftet for våben tæller ejerens type og id.
INSERT INTO public.slaegt(id, navn, sorteringsnavn, slug) VALUES (-55801, 'Eksempelslægten', 'Eksempelslægten', 'eksempelslaegt-55801');
INSERT INTO public.lineage(id, source_id, kode, navn) VALUES (-55801, -55441, 'II', 'Anden eksempellinje');
INSERT INTO public.media(id, slags, titel, upload_status) SELECT -g, 'portræt', 'Eksempelfoto', 'klar' FROM generate_series(55801, 55804) g;
INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw) VALUES
  (-55801, 'person', -55801, 'estate', -55801, 'ejer', '1700'), (-55802, 'person', -55802, 'estate', -55802, 'ejer', '1710'),
  (-55803, 'person', -55801, 'organisation', -55601, 'medlem', NULL), (-55804, 'person', -55802, 'organisation', -55601, 'medlem', NULL),
  (-55805, 'person', -55801, 'media', -55801, 'afbildet', NULL), (-55806, 'person', -55802, 'media', -55802, 'afbildet', NULL),
  (-55807, 'person', -55801, 'media', -55803, 'afbildet', NULL),
  (-55808, 'media', -55801, 'coat_of_arms', -55801, 'afbildet', NULL), (-55809, 'media', -55802, 'coat_of_arms', -55802, 'afbildet', NULL),
  (-55810, 'media', -55803, 'coat_of_arms', -55801, 'afbildet', NULL);
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw) VALUES (-55821, 'relation', -55801, 'ejer', '1700'), (-55822, 'relation', -55802, 'ejer', '1710');
INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55821, -55441, 'til Eksempelå'), (-55822, -55441, 'til Eksempelås');
INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation', -55801, -55821, 'afklaret'), ('relation', -55802, -55822, 'afklaret');
INSERT INTO public.place(id, navn, type) VALUES (-55801, 'Eksempelvad', 'by'), (-55802, 'Eksempelvang', 'by'), (-55803, 'Eksempelhøj', 'by'), (-55804, 'Eksempelmark', 'by');
INSERT INTO public.place(id, navn, type) SELECT -g, 'sammesteds ' || g, 'relativ_henvisning' FROM generate_series(55811, 55813) g;
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-55831, 'person', -55801, 'fødsel', -55801), (-55832, 'person', -55802, 'fødsel', -55802),
  (-55841, 'person', -55803, 'død', -55811), (-55842, 'person', -55804, 'død', -55812), (-55843, 'person', -55805, 'død', -55813);
INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse, opslag) VALUES (-55801, -55801, 'Eksempelvadet ved åen', 'ved åen', 'redaktion', true), (-55802, -55802, 'Eksempelvangen ved åen', 'ved åen', 'redaktion', true);

CREATE TEMP TABLE th_loft_proeve(nr int GENERATED ALWAYS AS IDENTITY, handling text, gren text, opsaet text, kald1 text, kald2 text);
INSERT INTO th_loft_proeve(handling, gren, opsaet, kald1, kald2) VALUES
  ('red_edit_oplysning', 'to fakta', NULL, $q$red_edit_oplysning(-55801, 'rettet')$q$, $q$red_edit_oplysning(-55802, 'rettet')$q$),
  ('red_edit_oplysning', 'to fakta, erstatter', NULL, $q$red_edit_oplysning(-55801, 'rettet', p_erstat_egen => true)$q$, $q$red_edit_oplysning(-55802, 'rettet', p_erstat_egen => true)$q$),
  ('red_tilfoej_oplysning', 'to fakta', NULL, $q$red_tilfoej_oplysning(-55801, 'tredje')$q$, $q$red_tilfoej_oplysning(-55802, 'tredje')$q$),
  ('red_set_konklusion', 'to fakta', NULL, 'red_set_konklusion(-55811)', 'red_set_konklusion(-55812)'),
  ('red_slet_oplysning', 'to fakta', NULL, 'red_slet_oplysning(-55811)', 'red_slet_oplysning(-55812)'),
  ('red_tilbagetraek_fakta', 'to fakta', NULL, 'red_tilbagetraek_fakta(-55801)', 'red_tilbagetraek_fakta(-55802)'),
  ('red_upsert_fakta', 'to personer', NULL, $q$red_upsert_fakta('person', -55801, 'titel', 'ny')$q$, $q$red_upsert_fakta('person', -55802, 'titel', 'ny')$q$),
  ('red_tilfoej_navneform', 'to former', $q$INSERT INTO public.lineage(id, source_id, kode, navn, slaegtsnavn) VALUES (-55873, -55441, 'NFL', 'Eksempelgrenen', 'Eksempelholt')$q$,
    $q$red_tilfoej_navneform(-55873, 'Exempelholt', -55441)$q$, $q$red_tilfoej_navneform(-55873, 'Eksempelhold', -55441)$q$),
  ('red_opret_fakta', 'to personer', NULL, $q$red_opret_fakta('person', -55803, 'erhverv', 'ny')$q$, $q$red_opret_fakta('person', -55804, 'erhverv', 'ny')$q$),
  ('red_ret_ocr_paastand', 'to fakta', NULL,
    $q$red_ret_ocr_paastand(-55803, '{"fact_id": -55803, "faktatype": "erhverv", "vaerdi_tekst": "exempel", "date_raw": null, "valgt_assertion_id": -55803, "citation_sources": [-55441]}', '{"vaerdi_tekst": "eksempel"}')$q$,
    $q$red_ret_ocr_paastand(-55804, '{"fact_id": -55804, "faktatype": "erhverv", "vaerdi_tekst": "exempel", "date_raw": null, "valgt_assertion_id": -55804, "citation_sources": [-55441]}', '{"vaerdi_tekst": "eksempel"}')$q$),
  ('red_ret_ocr_felt', 'to personer', NULL,
    format($q$red_ret_ocr_felt(-55807, 'eksempel:55641', 'P7', 'koen', %L, '{"value": "kvinde"}')$q$, public.ocr_input_fingerprint('eksempel:55641', 'P7', 'koen', '{"value": null}', NULL)),
    format($q$red_ret_ocr_felt(-55808, 'eksempel:55641', 'P8', 'koen', %L, '{"value": "kvinde"}')$q$, public.ocr_input_fingerprint('eksempel:55641', 'P8', 'koen', '{"value": null}', NULL))),
  ('red_set_koen', 'to personer', NULL, $q$red_set_koen(-55801, 'mand')$q$, $q$red_set_koen(-55802, 'mand')$q$),
  ('red_set_levende', 'to personer', NULL, 'red_set_levende(-55801, true)', 'red_set_levende(-55802, true)'),
  ('red_set_privat', 'to personer', NULL, 'red_set_privat(-55801, true)', 'red_set_privat(-55802, true)'),
  ('red_set_feed_pin', 'to kort', NULL, $q$red_set_feed_pin('portrait:-55801', 'pin')$q$, $q$red_set_feed_pin('portrait:-55802', 'pin')$q$),
  ('red_fjern_feed_pin', 'to kort', $q$INSERT INTO public.feed_pin(kort_noegle, handling, oprettet_af) SELECT 'portrait:' || -g, 'pin', '11000000-0000-0000-0000-00000000ca03' FROM generate_series(55801, 55802) g$q$,
    $q$red_fjern_feed_pin('portrait:-55801')$q$, $q$red_fjern_feed_pin('portrait:-55802')$q$),
  ('red_set_haendelse_status', 'to hændelser', NULL, $q$red_set_haendelse_status(-55801, 'skjult')$q$, $q$red_set_haendelse_status(-55802, 'skjult')$q$),
  ('red_relation', 'to personer', NULL, $q$red_relation('person', -55803, 'organisation', -55601, 'medlem')$q$, $q$red_relation('person', -55804, 'organisation', -55601, 'medlem')$q$),
  ('red_tilfoej_relation', 'to personer', NULL, $q$red_tilfoej_relation(-55803, 'organisation', -55601, 'medlem')$q$, $q$red_tilfoej_relation(-55804, 'organisation', -55601, 'medlem')$q$),
  ('red_slet_relation', 'to relationer', NULL, 'red_slet_relation(-55803)', 'red_slet_relation(-55804)'),
  ('red_tilfoej_ejerforhold', 'to personer', NULL, $q$red_tilfoej_ejerforhold(-55803, -55801, 'ejer', '1720', -55441, NULL, 'til Eksempelå')$q$, $q$red_tilfoej_ejerforhold(-55804, -55802, 'ejer', '1720', -55441, NULL, 'til Eksempelås')$q$),
  ('red_tilfoej_embede', 'to personer', NULL, $q$red_tilfoej_embede(-55803, -55601, 'medlem', '1720', false, -55441, NULL, 'medlem 1720')$q$, $q$red_tilfoej_embede(-55804, -55601, 'medlem', '1720', false, -55441, NULL, 'medlem 1720')$q$),
  ('red_ret_embede', 'to embeder', $q$INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-55823, 'relation', -55803, 'medlem'), (-55824, 'relation', -55804, 'medlem');
      INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (-55823, -55441, 'medlem'), (-55824, -55441, 'medlem');
      INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation', -55803, -55823, 'afklaret'), ('relation', -55804, -55824, 'afklaret')$q$,
    $q$red_ret_embede(-55803, 'præses', NULL, false, '{"rolle": "medlem", "periode_raw": null, "period_type": null, "valgt_assertion_id": -55823}')$q$,
    $q$red_ret_embede(-55804, 'præses', NULL, false, '{"rolle": "medlem", "periode_raw": null, "period_type": null, "valgt_assertion_id": -55824}')$q$),
  ('red_kopier_ejerforhold', 'to ejerforhold', NULL, $q$red_kopier_ejerforhold(-55801, -55803, 'med Eksempelbjerg')$q$, $q$red_kopier_ejerforhold(-55802, -55803, 'med Eksempelbjerg')$q$),
  ('red_ret_ejerforhold', 'to ejerforhold', NULL, $q$red_ret_ejerforhold(-55801, 'medejer', '1700')$q$, $q$red_ret_ejerforhold(-55802, 'medejer', '1710')$q$),
  ('red_hoerer_under', 'to gårde', NULL, $q$red_hoerer_under(-55801, -55805, NULL, -55441, 'under Eksempelbaroniet')$q$, $q$red_hoerer_under(-55802, -55805, NULL, -55441, 'under Eksempelbaroniet')$q$),
  ('red_saet_estate', 'to godser', NULL, $q$red_saet_estate(-55803, 'Eksempelbjerget', 'gård')$q$, $q$red_saet_estate(-55804, 'Eksempelkrogen', 'gård')$q$),
  ('red_sammenlaeg_estate', 'to par', NULL, 'red_sammenlaeg_estate(-55801, -55803)', 'red_sammenlaeg_estate(-55802, -55804)'),
  ('red_sammenlaeg_estate', 'to godser ind i samme', NULL, 'red_sammenlaeg_estate(-55801, -55803)', 'red_sammenlaeg_estate(-55802, -55803)'),
  ('red_opret_estate', 'to godser', NULL, $q$red_opret_estate('Eksempelsø')$q$, $q$red_opret_estate('Eksempelsøen')$q$),
  ('red_opret_kilde', 'to kilder', NULL, $q$red_opret_kilde('Eksempelkilde nummer tre')$q$, $q$red_opret_kilde('Eksempelkilde nummer fire')$q$),
  ('red_opret_person', 'to personer', NULL, $q$red_opret_person('Hans Eksempel', 'mand', false)$q$, $q$red_opret_person('Grete Eksempel', 'kvinde', false)$q$),
  ('red_opret_vaaben', 'to våben', NULL, $q$red_opret_vaaben('Eksempelstjerne')$q$, $q$red_opret_vaaben('Eksempellilje')$q$),
  ('red_opret_union', 'to par', NULL, $q$red_opret_union(-55803, -55804, 'vielse')$q$, $q$red_opret_union(-55805, -55806, 'vielse')$q$),
  ('red_tilfoej_barn', 'to børn', NULL, 'red_tilfoej_barn(-55801, -55809)', 'red_tilfoej_barn(-55801, -55810)'),
  ('red_tilfoej_partner', 'to familier', NULL, 'red_tilfoej_partner(-55803, -55811)', 'red_tilfoej_partner(-55804, -55812)'),
  ('red_flyt_barn', 'to børn', NULL, 'red_flyt_barn(-55801, -55802, -55813)', 'red_flyt_barn(-55801, -55802, -55814)'),
  ('red_slet_familie', 'to forhold', $q$INSERT INTO public.family(id, type) VALUES (-55861, 'vielse'), (-55862, 'vielse');
      INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (-55861, -55803, 'partner'), (-55862, -55804, 'partner');
      WITH c AS (INSERT INTO public.change_set(actor_navn, actor_rolle, operation) VALUES ('Eksempel', 'redaktion', 'red_opret_union') RETURNING id)
      INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op) SELECT c.id, v.n, 'family', jsonb_build_object('id', v.f), 'INSERT' FROM c, (VALUES (1, -55861), (2, -55862)) v(n, f)$q$,
    'red_slet_familie(-55861)', 'red_slet_familie(-55862)'),
  ('red_slet_familie_link', 'to børn', NULL, $q$red_slet_familie_link(-55801, -55813, 'barn')$q$, $q$red_slet_familie_link(-55801, -55814, 'barn')$q$),
  ('red_set_familie_ordinal', 'to børn', NULL, $q$red_set_familie_ordinal(-55801, -55813, 'barn', 1)$q$, $q$red_set_familie_ordinal(-55801, -55814, 'barn', 2)$q$),
  ('red_set_familie_type', 'to familier', NULL, $q$red_set_familie_type(-55801, 'ugift union')$q$, $q$red_set_familie_type(-55802, 'ugift union')$q$),
  ('red_set_familie_konfidens', 'to børn', NULL, $q$red_set_familie_konfidens(-55801, -55813, 'barn', 'formodet')$q$, $q$red_set_familie_konfidens(-55801, -55814, 'barn', 'formodet')$q$),
  ('red_vaelg_foraeldre', 'to børn', NULL, 'red_vaelg_foraeldre(-55815)', 'red_vaelg_foraeldre(-55816)'),
  ('red_tilfoej_foraeldre_paastand', 'to børn', NULL, 'red_tilfoej_foraeldre_paastand(-55815, -55801, -55441)', 'red_tilfoej_foraeldre_paastand(-55816, -55801, -55441)'),
  ('red_samme_som', 'to par', NULL, 'red_samme_som(-55817, -55818)', 'red_samme_som(-55819, -55820)'),
  ('red_ikke_samme_som', 'to par', NULL, 'red_ikke_samme_som(-55817, -55818)', 'red_ikke_samme_som(-55819, -55820)'),
  ('red_fjern_samme_som', 'to par', $q$INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55821, 'person', -55817, 'person', -55818, 'samme_som'), (-55822, 'person', -55819, 'person', -55820, 'samme_som')$q$,
    'red_fjern_samme_som(-55821)', 'red_fjern_samme_som(-55822)'),
  ('red_fjern_ikke_samme_som', 'to par', $q$INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-55821, 'person', -55818, 'person', -55817, 'ikke_samme_som'), (-55822, 'person', -55820, 'person', -55819, 'ikke_samme_som')$q$,
    'red_fjern_ikke_samme_som(-55821)', 'red_fjern_ikke_samme_som(-55822)'),
  ('red_opret_story', 'to personer', NULL, $q$red_opret_story('person', -55801, 'Eksempel')$q$, $q$red_opret_story('person', -55802, 'Eksempel')$q$),
  ('red_rediger_story', 'to fortællinger', NULL, $q$red_rediger_story(-55801, 'Rettet')$q$, $q$red_rediger_story(-55802, 'Rettet')$q$),
  ('red_slet_story', 'to fortællinger', NULL, 'red_slet_story(-55801)', 'red_slet_story(-55802)'),
  ('red_set_story_status', 'to fortællinger', 'INSERT INTO public.story_kilde(story_id, source_id) VALUES (-55801, -55441), (-55802, -55441)', $q$red_set_story_status(-55801, 'publiceret')$q$, $q$red_set_story_status(-55802, 'publiceret')$q$),
  ('red_set_story_kilder', 'to fortællinger', NULL, $q$red_set_story_kilder(-55801, '[{"source_id": -55441}]')$q$, $q$red_set_story_kilder(-55802, '[{"source_id": -55441}]')$q$),
  ('red_upsert_narrativ', 'to personer', NULL, $q$red_upsert_narrativ('person', -55821, 'Eksempel', false, -55441)$q$, $q$red_upsert_narrativ('person', -55822, 'Eksempel', false, -55441)$q$),
  ('red_saet_portraet', 'to personers første portræt', NULL, 'red_saet_portraet(-55801, -55801)', 'red_saet_portraet(-55802, -55802)'),
  ('red_saet_vaaben', 'en slægt og en linje', NULL, $q$red_saet_vaaben('slaegt', -55801, -55801)$q$, $q$red_saet_vaaben('lineage', -55801, -55801)$q$),
  ('red_saet_vaabenmaerke', 'to våbens første mærke', NULL, 'red_saet_vaabenmaerke(-55801, -55801)', 'red_saet_vaabenmaerke(-55802, -55802)'),
  ('red_opdater_media', 'to billeder', NULL, $q$red_opdater_media(-55801, 'Rettet')$q$, $q$red_opdater_media(-55802, 'Rettet')$q$),
  ('red_fjern_media', 'to billeder', NULL, 'red_fjern_media(-55801)', 'red_fjern_media(-55802)'),
  ('red_genopret_media', 'to billeder', $q$UPDATE public.media SET upload_status = 'fjernet' WHERE id IN (-55801, -55802)$q$, 'red_genopret_media(-55801)', 'red_genopret_media(-55802)'),
  ('red_set_media_rettigheder', 'to billeder', NULL, $q$red_set_media_rettigheder(-55801, 'fri', true, 'Eksempellicens')$q$, $q$red_set_media_rettigheder(-55802, 'fri', true, 'Eksempellicens')$q$),
  ('red_set_media_rettigheder', 'to billeder, kun oplysninger', NULL, $q$red_set_media_rettigheder(-55801, NULL, NULL, 'a', 'b', 'c')$q$, $q$red_set_media_rettigheder(-55802, NULL, NULL, 'a', 'b', 'c')$q$),
  ('red_erstat_media_fil', 'to billeder', NULL, $q$red_erstat_media_fil(-55801, 'eksempel/55801.jpg', 'image/jpeg', 11, 10, 10, repeat('d', 64), NULL, '[{"tier": "thumb", "storage_path": "eksempel/55801-t.jpg", "mime": "image/jpeg"}]')$q$,
    $q$red_erstat_media_fil(-55802, 'eksempel/55802b.jpg', 'image/jpeg', 11, 10, 10, repeat('e', 64), NULL, '[{"tier": "thumb", "storage_path": "eksempel/55802b-t.jpg", "mime": "image/jpeg"}]')$q$),
  ('red_upload_media', 'to billeder', NULL, $q$red_upload_media('portræt', 'Eksempelfoto', 'eksempel/55811.jpg', 'image/jpeg', p_sha256 => repeat('f', 64))$q$,
    $q$red_upload_media('portræt', 'Eksempelfoto', 'eksempel/55812.jpg', 'image/jpeg', p_sha256 => repeat('0', 64))$q$),
  ('red_bekraeft_media_upload', 'to billeder', $q$UPDATE public.media SET upload_status = 'kladde' WHERE id IN (-55801, -55802)$q$,
    $q$red_bekraeft_media_upload(-55801, 10, repeat('d', 64))$q$, $q$red_bekraeft_media_upload(-55802, 10, repeat('e', 64))$q$),
  ('red_udrens_media', 'to billeder', $q$INSERT INTO public.media(id, slags, titel, upload_status) VALUES (-55811, 'portræt', 'Eksempelfoto', 'fjernet'), (-55812, 'portræt', 'Eksempelfoto', 'fjernet')$q$,
    'red_udrens_media(-55811)', 'red_udrens_media(-55812)'),
  ('red_slet_medierelation_uden_evidens', 'to relationer', NULL, 'red_slet_medierelation_uden_evidens(-55805)', 'red_slet_medierelation_uden_evidens(-55806)'),
  ('sted_sammenlaeg', 'to par', NULL, 'red_sammenlaeg_sted(-55801, -55803)', 'red_sammenlaeg_sted(-55802, -55804)'),
  ('sted_sammenlaeg', 'to steder ind i samme', NULL, 'red_sammenlaeg_sted(-55801, -55803)', 'red_sammenlaeg_sted(-55802, -55803)'),
  ('sted_opret', 'to steder', NULL, $q$red_opret_sted('Eksempelkilen', 'by')$q$, $q$red_opret_sted('Eksempelkjærene', 'by')$q$),
  ('red_slet_sted', 'to ubrugte steder', $q$INSERT INTO public.place(id, navn, type) VALUES (-55851, 'Eksempelmose', 'by'), (-55852, 'Eksempelkær', 'by')$q$,
    'red_slet_sted(-55851)', 'red_slet_sted(-55852)'),
  ('sted_flyt_fakta', 'til to steder', NULL, 'red_flyt_fakta_sted(ARRAY[-55831]::bigint[], -55803)', 'red_flyt_fakta_sted(ARRAY[-55832]::bigint[], -55804)'),
  ('sted_flyt_fakta', 'fra to relative henvisninger til to steder', NULL, 'red_flyt_fakta_sted(ARRAY[-55841]::bigint[], -55803)', 'red_flyt_fakta_sted(ARRAY[-55842]::bigint[], -55804)'),
  ('sted_flyt_fakta', 'kun navneform, to steder', NULL, $q$red_flyt_fakta_sted(ARRAY[-55831]::bigint[], -55801, 'Eksempelvadestedet')$q$, $q$red_flyt_fakta_sted(ARRAY[-55832]::bigint[], -55802, 'Eksempelvangene')$q$),
  ('sted_flyt_fakta', 'skift af navneform, to steder', 'INSERT INTO public.fact_stedform(fact_id, navneform_id) VALUES (-55831, -55801), (-55832, -55802)',
    $q$red_flyt_fakta_sted(ARRAY[-55831]::bigint[], -55801, 'Eksempelvadestedet')$q$, $q$red_flyt_fakta_sted(ARRAY[-55832]::bigint[], -55802, 'Eksempelvangene')$q$),
  ('sted_navneform_detalje', 'to navneformer', NULL, 'red_ret_navneform_detalje(-55801, NULL)', 'red_ret_navneform_detalje(-55802, NULL)'),
  ('sted_ret', 'to steder', NULL, $q$red_ret_sted(-55801, 'Eksempelvadet', 'by', NULL)$q$, $q$red_ret_sted(-55802, 'Eksempelvangen', 'by', NULL)$q$),
  ('kort_placer_gods', 'to godser', NULL, $q$red_placer_gods(-55803, 55.5, 10.5, 'sikker')$q$, $q$red_placer_gods(-55804, 55.6, 10.6, 'sikker')$q$),
  ('kort_placer_sted', 'to steder', NULL, $q$red_placer_sted(-55801, 55.5, 10.5, 'sikker')$q$, $q$red_placer_sted(-55802, 55.6, 10.6, 'sikker')$q$);

DO $loft$
DECLARE r record; v_cs bigint; v_saet jsonb;
BEGIN
  -- Hver handling med et loft er prøvet, og kun publicering af personer og udgaver har intet.
  PERFORM pg_temp.th_lig((SELECT string_agg(DISTINCT p.handling, ' ' ORDER BY p.handling) FROM th_loft_proeve p),
    (SELECT string_agg(DISTINCT h.handling, ' ' ORDER BY h.handling) FROM private.historik_handling_regel() h WHERE h.maks IS NOT NULL), 'ceremoni_uden_handling (prøvede og regel)');
  PERFORM pg_temp.th_lig((SELECT string_agg(h.handling || '=' || coalesce(h.hovedtabel || ':' || h.maks, 'intet'), ' ' ORDER BY h.handling) FROM private.historik_handling_regel() h WHERE h.maks IS DISTINCT FROM 1 OR h.hovedtabel IS NULL),
    'red_flyt_barn=family_member:2 red_publicer_personer=intet red_publicer_udgave=intet red_set_media_rettigheder=assertion:3', 'ceremoni_uden_handling (lofterne)');
  FOR r IN SELECT * FROM th_loft_proeve ORDER BY nr LOOP
    PERFORM pg_temp.th_loft(r.handling, r.gren, r.opsaet, r.kald1, r.kald2);
  END LOOP;

  -- To af formerne fra prod: 30 personers køn og 7 familiers skilsmisse i ét sæt.
  v_cs := pg_temp.th_som($q$SELECT public.red_set_koen(-g, 'mand') FROM generate_series(55801, 55830) g$q$);
  v_saet := pg_temp.th_saet(v_cs, 'person', -55801, 'ceremoni_uden_handling (30 personers køn)');
  PERFORM pg_temp.th_lig(concat_ws('/', coalesce(v_saet->>'handling', 'ingen'), v_saet->>'antal_poster', jsonb_array_length(v_saet->'poster')), 'ingen/30/10', 'ceremoni_uden_handling (30 personers køn)');
  INSERT INTO public.family(id, type) SELECT -g, 'vielse' FROM generate_series(55811, 55817) g;
  v_cs := pg_temp.th_som($q$SELECT public.red_upsert_fakta('family', -g, 'skilsmisse', 'eksempel') FROM generate_series(55811, 55817) g$q$);
  PERFORM pg_temp.th_lig((SELECT count(*)::text FROM public.change_event ce WHERE ce.change_set_id = v_cs AND ce.tabel = 'fact'), '7', 'ceremoni_uden_handling (7 familier, fakta)');
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'ceremoni_uden_handling (7 familier)');

  -- Falder et sæt på loftet i én række, må det ikke gribes af en anden række med samme operation.
  FOR r IN SELECT * FROM (VALUES
      ('sted_opret + sted_ret', $q$SELECT public.red_opret_sted('Eksempelkilen', 'by'); SELECT public.red_ret_sted(-55804, 'Eksempelmarken', 'by', NULL)$q$),
      ('sted_opret + sted_flyt_fakta', $q$SELECT public.red_opret_sted('Eksempelkjærene', 'by'); SELECT public.red_flyt_fakta_sted(ARRAY[-55841]::bigint[], -55803)$q$),
      ('sted_sammenlaeg + sted_flyt_fakta', $q$SELECT public.red_sammenlaeg_sted(-55802, -55803); SELECT public.red_flyt_fakta_sted(ARRAY[-55842]::bigint[], -55803)$q$),
      ('kort_placer_gods + kort_placer_sted', $q$SELECT public.red_placer_gods(-55804, 55.5, 10.5, 'sikker'); SELECT public.red_placer_sted(-55801, 55.6, 10.6, 'sikker')$q$)) v(gren, kald) LOOP
    v_cs := pg_temp.th_som(r.kald);  -- for sig: i samme udtryk ville opslaget se basen før skrivningen og altid svare NULL
    PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, format('ceremoni_uden_handling (%s)', r.gren));
  END LOOP;
END
$loft$;

-- ---------- ingen handling: fremmede tabeller, blandede sæt, fortrydelser, tomme sæt og ukendte operationer ----------
DO $ingen$
DECLARE v_cs bigint; v_fortryd bigint; v_saet jsonb;
BEGIN
  v_cs := pg_temp.th_som(format('SELECT public.red_edit_oplysning(-55601, %L)', 'tredje eksempeltitel'));
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), 'red_edit_oplysning', 'fremmed_tabel_null (før)');
  PERFORM pg_temp.th_mere(v_cs, $q$UPDATE public.place SET navn = 'Eksempelmosen' WHERE id = -55434$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'fremmed_tabel_null');
  PERFORM pg_temp.th_lig(pg_temp.th_saet(v_cs, 'person', -55601, 'fremmed_tabel_null')->>'handling', NULL, 'fremmed_tabel_null (siden)');

  v_cs := pg_temp.th_som(format('SELECT public.red_set_koen(-55625, %L)', 'mand'));
  PERFORM pg_temp.th_mere(v_cs, $q$UPDATE public.estate SET navn = 'Eksempeldalen' WHERE id = -55454$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'blandet_saet_null');

  v_cs := pg_temp.th_som(format('SELECT public.red_set_koen(-55626, %L)', 'mand'));
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  SELECT cs.id INTO v_fortryd FROM public.change_set cs WHERE cs.reverterer_id = v_cs;
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), 'red_set_koen', 'fortrydelse_null (det fortrudte sæt beholder sin handling)');
  v_saet := pg_temp.th_saet(v_fortryd, 'person', -55626, 'fortrydelse_null');
  PERFORM pg_temp.th_lig(coalesce(private.historik_handling(v_fortryd), v_saet->>'handling'), NULL, 'fortrydelse_null');
  -- Også når sættet bærer hændelser og en operation, der ellers har en handling: reverterer_id eller operationen fortryd er nok.
  v_cs := pg_temp.th_syntetisk('red_set_koen', $q$UPDATE public.person SET koen = 'kvinde' WHERE id = -55626$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), 'red_set_koen', 'fortrydelse_null (uden reverterer_id)');
  UPDATE public.change_set SET reverterer_id = v_fortryd WHERE id = v_cs;
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'fortrydelse_null (reverterer_id)');
  v_cs := pg_temp.th_syntetisk('fortryd', $q$UPDATE public.person SET koen = 'mand' WHERE id = -55626$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'fortrydelse_null (operationen)');

  v_cs := pg_temp.th_syntetisk('red_set_koen', 'SELECT 1');
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'tomt_saet_null');
  v_cs := pg_temp.th_syntetisk('test_ukendt', $q$UPDATE public.person SET koen = 'kvinde' WHERE id = -55626$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'ukendt_operation_null');
  -- Passer flere rækker, vinder den første: et sted, der både slettes og rettes, er en sammenlægning og ikke en rettelse.
  v_cs := pg_temp.th_syntetisk('steder', $q$INSERT INTO public.place(id, navn) VALUES (-55691, 'Eksempelsund');
    UPDATE public.place SET navn = 'Eksempelsundet' WHERE id = -55691$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), 'sted_opret', 'prioritet (oprettet og rettet)');
  v_cs := pg_temp.th_syntetisk('steder', $q$UPDATE public.place SET navn = 'Eksempelmose' WHERE id = -55434; DELETE FROM public.place WHERE id = -55691$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), 'sted_sammenlaeg', 'prioritet (rettet og slettet)');
  -- En delt operation uden den krævede hændelse.
  v_cs := pg_temp.th_syntetisk('kortredaktoer', $q$UPDATE public.estate SET navn = 'Eksempeldal' WHERE id = -55454$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'delt_operation_uden_krav_null');
  PERFORM pg_temp.th_lig(private.historik_handling(-55699), NULL, 'ukendt sæt');
END
$ingen$;

-- ---------- poster_skaeres_uden_handling ----------
DO $skaeres$
DECLARE v_cs bigint; v_saet jsonb;
BEGIN
  INSERT INTO public.person(id, levende, staged) SELECT -g, false, true FROM generate_series(55661, 55672) g;
  INSERT INTO public.person_external_id(person_id, source_id) SELECT -g, -55643 FROM generate_series(55661, 55672) g;
  v_cs := pg_temp.th_syntetisk('test_ukendt', $q$UPDATE public.person SET status = 'eksempel' WHERE id BETWEEN -55672 AND -55661$q$);
  v_saet := pg_temp.th_saet(v_cs, 'person', -55661, 'poster_skaeres_uden_handling');
  PERFORM pg_temp.th_lig(v_saet->>'antal_poster', '12', 'poster_skaeres_uden_handling (antal)');
  -- De ti første i den rækkefølge, posterne altid står i.
  PERFORM pg_temp.th_lig((SELECT string_agg(x.p->>'id', ' ' ORDER BY x.nr) FROM jsonb_array_elements(v_saet->'poster') WITH ORDINALITY x(p, nr)),
    (SELECT string_agg((-g)::text, ' ' ORDER BY -g) FROM generate_series(55663, 55672) g), 'poster_skaeres_uden_handling (poster)');
  v_cs := pg_temp.th_som('SELECT public.red_publicer_udgave(-55643)');
  v_saet := pg_temp.th_saet(v_cs, 'person', -55661, 'poster_skaeres_uden_handling');
  PERFORM pg_temp.th_lig(concat_ws('/', v_saet->>'handling', v_saet->>'antal_poster', jsonb_array_length(v_saet->'poster')), 'red_publicer_udgave/12/12', 'poster_skaeres_uden_handling (med handling)');
END
$skaeres$;

-- ---------- tekstpublicering og faelles_cursor ----------
-- Udgivelsesreglerne (kontrakt v2) er slået til i prod; en frisk base står i v1 med skriverne lukket, så testen slår dem til her
-- (rulles tilbage med resten).
UPDATE private.narrative_record_contract SET version = 2 WHERE version = 1;
GRANT EXECUTE ON FUNCTION public.red_tilbagetraek_legacy_narrative(uuid,text,text), public.red_fortryd_person_narrative_publication_event(uuid,text) TO authenticated;
-- En udgivet tekst fra før udgivelsesreglerne (samme form som testen af reglerne selv).
CREATE FUNCTION pg_temp.th_udgivet_tekst(p_narrative_id bigint, p_person_id bigint, p_ref uuid) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst, side, privat)
    VALUES (p_narrative_id, 'person', p_person_id, -55644, 'Hemmeligordet står i eksempelteksten', '1', false);
  v := private.narrative_legacy_candidate_publication_state(p_narrative_id, -55644, p_ref);
  INSERT INTO private.narrative_legacy_publication(legacy_publication_ref, narrative_id, source_id, baseline_state, baseline_sha256, status)
    VALUES (p_ref, p_narrative_id, -55644, v, encode(extensions.digest(v::text, 'sha256'), 'hex'), 'grandfathered_publication');
END
$f$;

DO $tekst$
DECLARE v_ref uuid := md5('eksempel-55601')::uuid; v_ref2 uuid := md5('eksempel-55602')::uuid; v_cs bigint; v_cs2 bigint; v_saet jsonb; v_event uuid;
  v_hist jsonb; v_alle bigint[]; v_side bigint[]; v_faaet bigint[] := '{}'; v_antal text := ''; v_foer bigint;
BEGIN
  PERFORM pg_temp.th_udgivet_tekst(-55601, -55630, v_ref);
  PERFORM pg_temp.th_udgivet_tekst(-55602, -55630, v_ref2);
  PERFORM pg_temp.th_som(format('SELECT public.red_set_koen(-55630, %L)', 'mand'));
  v_cs := pg_temp.th_som(format('SELECT public.red_tilbagetraek_legacy_narrative(%L, %L, %L)', v_ref, private.narrative_legacy_state(v_ref, false)->>'state_sha256', 'Eksempelbegrundelse'));
  SELECT ev.id INTO v_event FROM private.narrative_publication_event ev WHERE ev.change_set_id = v_cs;
  v_saet := pg_temp.th_saet(v_cs, 'person', -55630, 'tekstpublicering');
  PERFORM pg_temp.th_lig(v_saet->>'handling', NULL, 'tekstpublicering (handling)');
  PERFORM pg_temp.th_lig(v_saet->>'tekstpublicering', jsonb_build_array(jsonb_build_object('event_id', v_event, 'event_type', 'legacy_withdrawn',
    'source_record_ref', NULL, 'legacy_publication_ref', v_ref, 'kan_fortrydes', true, 'blokering', NULL))::text, 'tekstpublicering');
  IF v_saet::text ~* 'hemmeligordet|eksempelteksten|Eksempelbegrundelse' THEN RAISE EXCEPTION 'TILLID_HISTORIK tekstpublicering: teksten står i svaret'; END IF;
  -- Uden en valgt post (red_min_handling): den samme publicering, for sættets egne personer.
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  PERFORM pg_temp.th_lig(private.historik_saet_json(v_cs, NULL, NULL)->>'tekstpublicering', v_saet->>'tekstpublicering', 'tekstpublicering (uden post)');
  PERFORM set_config('request.jwt.claim.sub', '', true);
  -- Bærer sættet også en hændelse, der ellers gav en handling, er publiceringen nok til, at det ikke er en.
  UPDATE public.change_set SET operation = 'red_set_koen' WHERE id = v_cs;
  PERFORM pg_temp.th_mere(v_cs, $q$UPDATE public.person SET koen = 'kvinde' WHERE id = -55630$q$);
  PERFORM pg_temp.th_lig(private.historik_handling(v_cs), NULL, 'tekstpublicering (blandet sæt)');

  -- En publicering, der allerede er fortrudt, kan ikke fortrydes igen, og grunden følger med.
  PERFORM pg_temp.th_som(format('SELECT public.red_set_privat(-55630, %L)', true));
  PERFORM pg_temp.th_som(format('SELECT public.red_set_privat(-55630, %L)', false));
  v_cs2 := pg_temp.th_som(format('SELECT public.red_tilbagetraek_legacy_narrative(%L, %L, %L)', v_ref2, private.narrative_legacy_state(v_ref2, false)->>'state_sha256', 'Eksempelbegrundelse'));
  PERFORM pg_temp.th_som(format('SELECT public.red_fortryd_person_narrative_publication_event(%L, %L)', (SELECT ev.id FROM private.narrative_publication_event ev WHERE ev.change_set_id = v_cs2),
    private.narrative_legacy_state(v_ref2, false)->>'state_sha256'));
  v_saet := pg_temp.th_saet(v_cs2, 'person', -55630, 'tekstpublicering (fortrudt)');
  PERFORM pg_temp.th_lig(concat_ws('/', v_saet#>>'{tekstpublicering,0,kan_fortrydes}', v_saet#>>'{tekstpublicering,0,blokering}'),
    'false/NARRATIVE_PUBLICATION_EVENT_ALREADY_REVERSED', 'tekstpublicering (allerede fortrudt)');
  -- En baseline (teksten, som den stod, da udgivelsesreglerne blev slået til) kan aldrig fortrydes.
  v_cs2 := pg_temp.th_syntetisk('narrative_record_baseline', 'SELECT 1');
  PERFORM pg_temp.th_udgivet_tekst(-55605, -55630, md5('eksempel-55605')::uuid);
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.narrative_publication_event(id, change_set_id, stream_ref, stream_version, event_type, narrative_id, source_id, legacy_publication_ref,
    decision_basis, before_state, after_state, before_state_sha256, after_state_sha256, decided_by_name)
    SELECT p.legacy_publication_ref, v_cs2, p.legacy_publication_ref, 1, 'baseline', p.narrative_id, p.source_id, p.legacy_publication_ref, 'eksempel', '{}', '{}', repeat('a', 64), repeat('b', 64), 'Eksempel'
      FROM private.narrative_legacy_publication p WHERE p.narrative_id = -55605;
  UPDATE private.narrative_legacy_publication SET latest_event_id = legacy_publication_ref WHERE narrative_id = -55605;
  SET LOCAL session_replication_role = origin;
  v_saet := pg_temp.th_saet(v_cs2, 'person', -55630, 'tekstpublicering (baseline)');
  PERFORM pg_temp.th_lig(concat_ws('/', v_saet#>>'{tekstpublicering,0,event_type}', v_saet#>>'{tekstpublicering,0,kan_fortrydes}', v_saet#>>'{tekstpublicering,0,blokering}'),
    'baseline/false/NARRATIVE_PUBLICATION_EVENT_BASELINE_NOT_REVERSIBLE', 'tekstpublicering (baseline)');

  -- faelles_cursor: på en anden person 3 almindelige sæt og 2 publiceringssæt, to ad gangen, i faldende id-orden.
  PERFORM pg_temp.th_udgivet_tekst(-55603, -55631, md5('eksempel-55603')::uuid);
  PERFORM pg_temp.th_udgivet_tekst(-55604, -55631, md5('eksempel-55604')::uuid);
  v_alle := ARRAY[pg_temp.th_som(format('SELECT public.red_set_koen(-55631, %L)', 'mand'))];
  v_alle := pg_temp.th_som(format('SELECT public.red_tilbagetraek_legacy_narrative(%L, %L, %L)', md5('eksempel-55603')::uuid, private.narrative_legacy_state(md5('eksempel-55603')::uuid, false)->>'state_sha256', 'Eksempel')) || v_alle;
  v_alle := pg_temp.th_som(format('SELECT public.red_set_koen(-55631, %L)', 'kvinde')) || v_alle;
  v_alle := pg_temp.th_som(format('SELECT public.red_tilbagetraek_legacy_narrative(%L, %L, %L)', md5('eksempel-55604')::uuid, private.narrative_legacy_state(md5('eksempel-55604')::uuid, false)->>'state_sha256', 'Eksempel')) || v_alle;
  v_alle := pg_temp.th_som(format('SELECT public.red_set_koen(-55631, %L)', 'ukendt')) || v_alle;
  LOOP
    v_hist := pg_temp.th_hist('person', -55631, v_foer, 2);
    v_side := pg_temp.th_ids(v_hist);
    v_antal := concat_ws(' ', nullif(v_antal, ''), cardinality(v_side));
    v_faaet := v_faaet || v_side;
    v_foer := (v_hist->>'naeste_foer_id')::bigint;
    EXIT WHEN v_foer IS NULL;
  END LOOP;
  PERFORM pg_temp.th_lig(v_antal, '2 2 1', 'faelles_cursor (sidernes antal)');
  PERFORM pg_temp.th_lig(v_faaet::text, v_alle::text, 'faelles_cursor (rækkefølgen)');
  -- En person uden publiceringer og en anden posttype har en tom liste.
  PERFORM pg_temp.th_lig((SELECT string_agg(DISTINCT x->>'tekstpublicering', ' ') FROM jsonb_array_elements(pg_temp.th_hist('source', -55643)->'saet') x), '[]', 'tekstpublicering (kilden)');
END
$tekst$;

\endif

ROLLBACK;
\echo OK test-tillid-historik :gruppe
