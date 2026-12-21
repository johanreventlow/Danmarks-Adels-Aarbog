-- Redaktionens tillid, etape 1 (#552, spec 2026-12-20 afsnit 1): red_historik. Kør fra repo-roden på en base bygget af
-- schema.sql, db-migrations.sql og db-rls.sql:
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=<navn> -f tests/sql/test-tillid-historik.sql
-- Grupper: find (hvilke ændringssæt der hører til en post, side og cursor, roller og grænser). Hver gruppe kører i sin egen
-- transaktion, som rulles tilbage. Opdigtede data (negative id'er, »Eksempel«-navne). Kun lokalt/CI.
\set ON_ERROR_STOP on
\if :{?gruppe}
\else
  \echo 'TILLID_HISTORIK_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('find') AS gruppe_kendt, :'gruppe' = 'find' AS g_find \gset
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

-- ---------- alle_25_kaldesteder: ét sæt fra hvert kaldested uden subjekt eller id findes på den rette post ----------
CREATE TEMP TABLE th_kaldested(navn text PRIMARY KEY, cs bigint UNIQUE NOT NULL, post_type text, post_id bigint);
DO $alle_25$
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

  INSERT INTO th_kaldested VALUES ('red_publicer_udgave', pg_temp.th_som('SELECT public.red_publicer_udgave(-55442)'), 'person', -55404);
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

  IF (SELECT count(*) FROM th_kaldested) <> 25 THEN
    RAISE EXCEPTION 'TILLID_HISTORIK alle_25_kaldesteder: % kaldesteder prøvet, forventede 25', (SELECT count(*) FROM th_kaldested);
  END IF;
  FOR r IN SELECT k.*, cs.subjekt_type, cs.subjekt_id, cs.operation FROM th_kaldested k JOIN public.change_set cs ON cs.id = k.cs ORDER BY k.navn LOOP
    -- Præmissen: kaldestedet har intet id. Får det et senere, siger testen ikke længere noget om udledningen.
    IF r.subjekt_id IS NOT NULL THEN
      RAISE EXCEPTION 'TILLID_HISTORIK alle_25_kaldesteder: % har subjektet %/%', r.navn, r.subjekt_type, r.subjekt_id;
    END IF;
    v_operation := CASE WHEN r.navn LIKE 'red_slet_relation%' THEN 'red_slet_relation' WHEN r.navn = 'red_opret_sted' THEN 'steder'
      WHEN r.navn = 'red_promote_placement_memberships' THEN 'placement_membership'
      WHEN r.navn = 'red_apply_reimport_import_reverse' THEN 'creation_import_fortryd' ELSE r.navn END;
    PERFORM pg_temp.th_lig(r.operation, v_operation, 'alle_25_kaldesteder (operation) ' || r.navn);
    IF r.post_type IS NULL THEN
      IF EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = r.cs) OR pg_temp.th_poster(r.cs) <> ''
         OR (private.historik_saet_json(r.cs, NULL, NULL)->>'antal_poster') <> '0' THEN
        RAISE EXCEPTION 'TILLID_HISTORIK alle_25_kaldesteder: % har hændelser eller poster', r.navn;
      END IF;
    ELSE
      v_saet := pg_temp.th_saet(r.cs, r.post_type, r.post_id, 'alle_25_kaldesteder ' || r.navn);
      PERFORM pg_temp.th_lig(v_saet->>'operation', r.operation, 'alle_25_kaldesteder (svaret) ' || r.navn);
    END IF;
  END LOOP;
  -- Et feedkort på en familie.
  v_cs := pg_temp.th_som(format('SELECT public.red_set_feed_pin(%L, %L)', 'forbundet:-55411', 'skjul'));
  PERFORM pg_temp.th_saet(v_cs, 'family', -55411, 'alle_25_kaldesteder (feedkort på en familie)');
END
$alle_25$;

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
DECLARE v_cs bigint; v_ev uuid := gen_random_uuid(); v_saet jsonb;
BEGIN
  v_cs := pg_temp.th_syntetisk('narrative_record_contract_cutover', 'SELECT 1');
  -- En opdigtet publiceringshændelse (triggere og fremmednøgler er slået fra, mens rækken indsættes).
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.narrative_publication_event(id, change_set_id, stream_ref, stream_version, event_type, narrative_id, source_id,
    legacy_publication_ref, decision_basis, before_state, after_state, before_state_sha256, after_state_sha256, decided_by_name)
  VALUES (v_ev, v_cs, v_ev, 1, 'baseline', -55513, -55441, v_ev, 'eksempel', '{}', '{}', repeat('a',64), repeat('b',64), 'Eksempel');
  SET LOCAL session_replication_role = origin;
  v_saet := pg_temp.th_saet(v_cs, 'person', -55402, 'publicering');
  PERFORM pg_temp.th_lig(v_saet->>'poster', '[{"id": -55402, "navn": "Bo Eksempel", "type": "person"}]', 'publicering (poster)');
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
    'aktoer,antal_linjer,antal_poster,handling,id,linjer,operation,poster,reverterer_id,reverteret_af,tekstpublicering,tidspunkt', 'antal_poster (nøgler)');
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

-- ---------- side_og_cursor: 7 sæt, 3 ad gangen ----------
DO $side_og_cursor$
DECLARE v_alle bigint[] := '{}'; v_set bigint[] := '{}'; v_foer bigint; h jsonb; v_antal int[] := '{}'; i int;
BEGIN
  INSERT INTO public.person(id, levende, koen) VALUES (-55410, false, 'ukendt');
  FOR i IN 1..7 LOOP
    v_alle := pg_temp.th_som(format('SELECT public.red_set_koen(-55410, %L)', CASE WHEN i % 2 = 1 THEN 'mand' ELSE 'kvinde' END)) || v_alle;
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

ROLLBACK;
\echo OK test-tillid-historik :gruppe
