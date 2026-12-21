\set ON_ERROR_STOP on
-- DDL-fortryd for steder-navneform-detalje. Genskaber fase 3's definitioner fra 7e712234:schema.sql.
-- Første linje stopper psql ved første fejl, også uden -v ON_ERROR_STOP=1 og -1, så forældet-vagten nedenfor ikke kan
-- springes over af en autocommit-kørsel (review af L1b's DDL-fortryd, fund 5).
-- Kør på den installerede detaljeblok i én transaktion med psql -X -1 -v ON_ERROR_STOP=1 -f <denne fil>.
-- Filen afviser markerede detaljer eller historik med detalje_redaktion. 7b-førmålingen ligger i
-- 2026-12-12-steder-navneform-detalje-foer.sql.
--
-- FORÆLDET, så snart 7b L1b er i basen (20/12, docs/runbooks/2026-12-20-7b-l1b-import-ddl.md afsnit 7.3): filen har ingen
-- md5-driftvagt og ville lægge 7e712234's krop af red_fortryd_change_set og person_purge_undtagelser oven på L1b's (B52a og
-- importvagten forsvinder). Vagten nedenfor stopper derfor med STEDER_NAVNEFORM_DETALJE_FORTRYD_FORAELDET, når en af L1b's
-- blokke er i basen (PR 2's private.kraev_egen_person, PR 3's private.import_fortryd_beregn eller kolonnen
-- private.creation_import.koersel). Før L1b virker filen som hidtil (tests/sql/test-steder-navneform-detalje-upgrade.sh).
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path TO public;

DO $fortryd_detalje_foraeldet$
BEGIN
  IF pg_catalog.to_regprocedure('private.kraev_egen_person(uuid,bigint)') IS NOT NULL
     OR pg_catalog.to_regprocedure('private.import_fortryd_beregn(uuid)') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_catalog.pg_attribute a
                 WHERE a.attrelid = pg_catalog.to_regclass('private.creation_import')
                   AND a.attname = 'koersel' AND NOT a.attisdropped) THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_DETALJE_FORTRYD_FORAELDET: 7b L1b er i basen; filen ville overskrive L1b''s red_fortryd_change_set og person_purge_undtagelser — intet fortrudt'
      USING ERRCODE = '55000',
            HINT = 'Brug 2026-12-20-7b-l1b-import-ddl-fortryd.sql først (afsnit 7.2 i L1b-runbooken), eller skriv en ny fortryd med md5-vagt.';
  END IF;
END
$fortryd_detalje_foraeldet$;

-- Fortryd/slet og strukturlås i fælles rækkefølge før tabellåsene, som også spærrer direkte skrivninger.
SELECT pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('daa-fortryd-slet', 0));
SELECT private.steder_struktur_laas();
LOCK TABLE public.place_navneform, public.change_event IN SHARE ROW EXCLUSIVE MODE NOWAIT;

DO $fortryd_detalje_vagt$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute a
                  WHERE a.attrelid = 'public.place_navneform'::regclass
                    AND a.attname = 'detalje_redaktion' AND NOT a.attisdropped) THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_DETALJE_FORTRYD_IKKE_DEPLOYET: detalje_redaktion mangler'
      USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.place_navneform WHERE detalje_redaktion) THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_DETALJE_FORTRYD_DATA: der er markerede navneformer'
      USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM public.change_event
              WHERE tabel = 'place_navneform'
                AND (foer ? 'detalje_redaktion' OR efter ? 'detalje_redaktion')) THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_DETALJE_FORTRYD_HISTORIK: et snapshot indeholder detalje_redaktion'
      USING ERRCODE = '55000';
  END IF;
END
$fortryd_detalje_vagt$;

LOCK TABLE public.place_navneform IN ACCESS EXCLUSIVE MODE NOWAIT;

CREATE OR REPLACE FUNCTION private.validate_place_navneform_detalje()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $place_navneform_detalje$
BEGIN
  IF NEW.detalje IS NOT NULL AND private.stedform_norm(NEW.detalje) = '' THEN
    RAISE EXCEPTION 'PLACE_DETALJE_TOM: en navneforms detalje må ikke være tom (kun blanktegn eller blød bindestreg)'
      USING ERRCODE = '23514', DETAIL = format('place_navneform %s', NEW.id);
  END IF;
  IF NEW.detalje IS NOT NULL
     AND position(private.stedform_norm(NEW.detalje) IN private.stedform_norm(NEW.navneform)) = 0 THEN
    RAISE EXCEPTION 'PLACE_DETALJE_UDENFOR_ORDLYD: en navneforms detalje skal stå i navneformens egen ordlyd'
      USING ERRCODE = '23514', DETAIL = format('place_navneform %s', NEW.id);
  END IF;
  IF TG_OP = 'UPDATE'
     AND private.stedform_norm(NEW.navneform) IS DISTINCT FROM private.stedform_norm(OLD.navneform)
     AND EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.navneform_id = OLD.id) THEN
    RAISE EXCEPTION 'PLACE_NAVNEFORM_LAAST: en navneforms tekst kan ikke ændres, mens formen er koblet til et faktum'
      USING ERRCODE = '23514', DETAIL = format('place_navneform %s', OLD.id);
  END IF;
  RETURN NEW;
END
$place_navneform_detalje$;

CREATE OR REPLACE TRIGGER trg_place_navneform_detalje BEFORE INSERT OR UPDATE OF navneform, detalje ON public.place_navneform
  FOR EACH ROW EXECUTE FUNCTION private.validate_place_navneform_detalje();

CREATE OR REPLACE FUNCTION public.red_sted_navneformer(p_place_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $red_sted_navneformer$
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place p WHERE p.id = p_place_id) THEN
    RAISE EXCEPTION 'PLACE_UKENDT: sted % findes ikke', p_place_id USING ERRCODE = 'P0002';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
             'id', n.id, 'navneform', n.navneform, 'detalje', n.detalje, 'oprindelse', n.oprindelse, 'opslag', n.opslag,
             'antal_fakta', (SELECT count(*) FROM public.fact_stedform s WHERE s.navneform_id = n.id))
           ORDER BY n.navneform, n.id)
    FROM public.place_navneform n WHERE n.place_id = p_place_id), '[]'::jsonb);
END
$red_sted_navneformer$;

CREATE OR REPLACE FUNCTION public.red_sammenlaeg_sted(p_fra bigint, p_til bigint, p_detalje text DEFAULT NULL,
  p_opslag boolean DEFAULT true)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $red_sammenlaeg_sted$
DECLARE v_fra public.place%ROWTYPE; v_til public.place%ROWTYPE; v_detalje text; v_navn text; v_henv text;
  v_tabel text; v_pk jsonb; v_km numeric; v_f record; v_g_id bigint; v_g_det text; v_x bigint;
  v_form_id bigint; v_form_det text; v_ny_det boolean; v_set bigint[] := '{}'; v_form_opslag boolean;
  v_opslag_fra boolean := false; v_g_opslag boolean; v_opslag_aendret boolean := false;
  v_navneformer int := 0; v_fakta int; v_godser int; v_boern int;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM private.steder_isolation_vagt('red_sammenlaeg_sted');
  IF p_fra = p_til THEN
    RAISE EXCEPTION 'PLACE_SAMME: sted % kan ikke lægges sammen med sig selv', p_fra USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
  PERFORM 1 FROM public.estate e WHERE e.sted_id = p_fra OR e.godssted_id = p_fra ORDER BY e.id FOR NO KEY UPDATE;
  PERFORM 1 FROM public.place p WHERE p.id IN (p_fra, p_til) OR p.parent_id = p_fra ORDER BY p.id FOR UPDATE;
  PERFORM 1 FROM public.fact f WHERE f.sted_id = p_fra ORDER BY f.id FOR NO KEY UPDATE;
  SELECT * INTO v_fra FROM public.place p WHERE p.id = p_fra;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PLACE_UKENDT: sted % findes ikke', p_fra USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO v_til FROM public.place p WHERE p.id = p_til;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PLACE_UKENDT: sted % findes ikke', p_til USING ERRCODE = 'P0002';
  END IF;
  IF v_fra.type = 'relativ_henvisning' OR v_til.type = 'relativ_henvisning' THEN
    RAISE EXCEPTION 'PLACE_RELATIV: sted % er en relativ henvisning og kan ikke lægges sammen',
      CASE WHEN v_fra.type = 'relativ_henvisning' THEN p_fra ELSE p_til END USING ERRCODE = '22023';
  END IF;
  -- Målet må ikke ligge under kilden (børnene ville få deres egen efterkommer som forælder). Kæden over målet gås helt op
  -- med et besøgt-sæt, som i trg_place_domaene: en eksisterende cyklus afvises (PLACE_PARENT_CYKEL), og en kæde, der ikke
  -- ender i en rod inden for 1000 led, afvises (PLACE_FORAELDER_DYB).
  v_x := v_til.parent_id;
  WHILE v_x IS NOT NULL LOOP
    IF v_x = p_fra THEN
      RAISE EXCEPTION 'PLACE_EFTERKOMMER: sted % ligger under sted % og kan ikke være målet', p_til, p_fra USING ERRCODE = '22023';
    END IF;
    IF v_x = ANY (v_set) THEN
      RAISE EXCEPTION 'PLACE_PARENT_CYKEL: forfædrekæden over sted % har en cyklus (sted %)', p_til, v_x USING ERRCODE = '23514';
    END IF;
    IF cardinality(v_set) >= 1000 THEN
      RAISE EXCEPTION 'PLACE_FORAELDER_DYB: forfædrekæden over sted % er dybere end 1000 led og kan ikke valideres', p_til
        USING ERRCODE = '23514';
    END IF;
    v_set := v_set || v_x;
    SELECT p.parent_id INTO v_x FROM public.place p WHERE p.id = v_x;
  END LOOP;
  SELECT string_agg(h.kilde || '=' || h.antal, ', ' ORDER BY h.kilde COLLATE "C") INTO v_henv
    FROM private.place_henvisninger(p_fra) h
   WHERE h.kilde NOT IN ('fact.sted_id', 'estate.sted_id', 'estate.godssted_id', 'place.parent_id', 'place_navneform.place_id');
  IF v_henv IS NOT NULL THEN
    RAISE EXCEPTION 'PLACE_HAR_HENVISNINGER: sted % har henvisninger, som en sammenlægning ikke flytter (%)', p_fra, v_henv
      USING ERRCODE = '55000', DETAIL = v_henv, HINT = 'Flyt eller fjern henvisningerne først.';
  END IF;
  IF (v_fra.lat IS NOT NULL AND v_til.lat IS NULL) OR (v_fra.wikidata_qid IS NOT NULL AND v_til.wikidata_qid IS NULL) THEN
    RAISE EXCEPTION 'PLACE_PLACER_MAAL_FOERST: sted % har et punkt eller QID, som sted % mangler; placér målet først', p_fra, p_til
      USING ERRCODE = '55000';
  END IF;
  IF v_fra.wikidata_qid IS DISTINCT FROM v_til.wikidata_qid AND v_fra.wikidata_qid IS NOT NULL THEN
    RAISE EXCEPTION 'PLACE_QID_KONFLIKT: sted % (%) og sted % (%) har forskellige QID''er', p_fra, v_fra.wikidata_qid, p_til, v_til.wikidata_qid
      USING ERRCODE = '55000';
  END IF;
  IF v_fra.lat IS NOT NULL THEN  -- begge har et punkt (ellers afvist ovenfor): målets beholdes, afstanden meldes
    v_km := round((2 * 6371.0088 * asin(sqrt(
              power(sin(radians(v_til.lat - v_fra.lat) / 2), 2)
              + cos(radians(v_fra.lat)) * cos(radians(v_til.lat)) * power(sin(radians(v_til.lon - v_fra.lon) / 2), 2))))::numeric, 3);
  END IF;
  v_detalje := nullif(btrim(p_detalje), '');
  v_navn := nullif(btrim(v_fra.navn), '');
  IF v_navn IS NULL AND v_detalje IS NOT NULL THEN
    RAISE EXCEPTION 'PLACE_DETALJE_UDEN_FORM: sted % har intet navn, som detaljen »%« kan høre til', p_fra, v_detalje USING ERRCODE = '22023';
  END IF;
  -- 7b: de låste rækker og kildens former.
  SELECT x.tabel, x.pk INTO v_tabel, v_pk
    FROM (SELECT 'place'::text AS tabel, jsonb_build_object('id', p.id) AS pk, p.id AS ord
            FROM public.place p WHERE p.id IN (p_fra, p_til) OR p.parent_id = p_fra
          UNION ALL SELECT 'fact', jsonb_build_object('id', f.id), f.id FROM public.fact f WHERE f.sted_id = p_fra
          UNION ALL SELECT 'estate', jsonb_build_object('id', e.id), e.id FROM public.estate e
                     WHERE e.sted_id = p_fra OR e.godssted_id = p_fra
          UNION ALL SELECT 'place_navneform', jsonb_build_object('id', n.id), n.id FROM public.place_navneform n
                     WHERE n.place_id = p_fra) x
   WHERE private.kortred_7b_aaben(x.tabel, x.pk)
   ORDER BY x.tabel, x.ord LIMIT 1;
  IF v_tabel IS NOT NULL THEN
    RAISE EXCEPTION 'PLACE_7B_LAAST: % % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_tabel, v_pk USING ERRCODE = '55000';
  END IF;

  PERFORM begin_change_set('steder',
    format('Lagde sted %s (%s) sammen i sted %s (%s)', p_fra, coalesce(v_fra.navn, '(uden navn)'), p_til, coalesce(v_til.navn, '(uden navn)')),
    'place', p_til);
  -- Kildens former: flyttes, eller lægges sammen med målets form med samme normaliserede tekst.
  FOR v_f IN SELECT n.id, n.navneform, n.detalje, n.opslag FROM public.place_navneform n WHERE n.place_id = p_fra ORDER BY n.id LOOP
    v_navneformer := v_navneformer + 1;
    v_g_id := NULL; v_g_det := NULL; v_g_opslag := NULL;
    SELECT g.id, g.detalje, g.opslag INTO v_g_id, v_g_det, v_g_opslag FROM public.place_navneform g
     WHERE g.place_id = p_til AND private.stedform_norm(g.navneform) = private.stedform_norm(v_f.navneform);
    IF v_g_id IS NULL THEN
      UPDATE public.place_navneform SET place_id = p_til WHERE id = v_f.id;
    ELSE
      IF v_g_det IS NOT NULL AND v_f.detalje IS NOT NULL AND v_g_det <> v_f.detalje THEN
        RAISE EXCEPTION 'PLACE_DETALJE_KONFLIKT: formen »%« findes på sted % med detaljen »%«, ikke »%«', v_f.navneform, p_til, v_g_det, v_f.detalje
          USING ERRCODE = '23505', DETAIL = format('navneform_id=%s', v_g_id);
      END IF;
      -- Den tomme side må ikke have egne koblinger, når den anden side har en detalje: de koblede fakta ville få en
      -- detalje, der kom fra andre fakta (Codex-review PR 1, runde 2).
      IF (v_g_det IS NULL AND v_f.detalje IS NOT NULL AND EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.navneform_id = v_g_id))
         OR (v_f.detalje IS NULL AND v_g_det IS NOT NULL AND EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.navneform_id = v_f.id)) THEN
        RAISE EXCEPTION 'PLACE_DETALJE_KONFLIKT: formen »%« er delt med andre fakta på den side, hvis detalje er tom; læg ikke de to former sammen her', v_f.navneform
          USING ERRCODE = '23505', DETAIL = format('navneform_id=%s,%s; formen er delt', v_f.id, v_g_id);
      END IF;
      IF (EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.navneform_id = v_f.id) OR (v_g_det IS NULL AND v_f.detalje IS NOT NULL)
          OR (v_g_opslag AND NOT v_f.opslag))
         AND private.kortred_7b_aaben('place_navneform', v_g_id) THEN
        RAISE EXCEPTION 'PLACE_7B_LAAST: place_navneform % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_g_id USING ERRCODE = '55000';
      END IF;
      SELECT s.fact_id INTO v_x FROM public.fact_stedform s
       WHERE s.navneform_id = v_f.id AND private.kortred_7b_aaben('fact_stedform', jsonb_build_object('fact_id', s.fact_id))
       ORDER BY s.fact_id LIMIT 1;
      IF v_x IS NOT NULL THEN
        RAISE EXCEPTION 'PLACE_7B_LAAST: fact_stedform % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_x USING ERRCODE = '55000';
      END IF;
      UPDATE public.fact_stedform SET navneform_id = v_g_id WHERE navneform_id = v_f.id;
      IF v_g_det IS NULL AND v_f.detalje IS NOT NULL THEN
        UPDATE public.place_navneform SET detalje = v_f.detalje WHERE id = v_g_id;
      END IF;
      -- Et opslagsfravalg vinder ved sammenfald (runde 2): er kildens form uden opslag, bliver den overlevende det også.
      IF v_g_opslag AND NOT v_f.opslag THEN
        UPDATE public.place_navneform SET opslag = false WHERE id = v_g_id;
        v_opslag_aendret := true;
      END IF;
      DELETE FROM public.place_navneform WHERE id = v_f.id;
    END IF;
  END LOOP;
  -- Kildens navn som form på målet (ny eller eksisterende).
  IF v_navn IS NOT NULL THEN
    SELECT g.id, g.detalje, g.opslag INTO v_form_id, v_form_det, v_form_opslag FROM public.place_navneform g
     WHERE g.place_id = p_til AND private.stedform_norm(g.navneform) = private.stedform_norm(v_navn);
    IF v_form_id IS NULL THEN
      INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag)
      VALUES (p_til, v_navn, v_detalje, 'redaktion', coalesce(p_opslag, true)) RETURNING id, detalje INTO v_form_id, v_form_det;
    ELSE
      IF v_form_det IS NOT NULL AND v_detalje IS NOT NULL AND v_form_det <> v_detalje THEN
        RAISE EXCEPTION 'PLACE_DETALJE_KONFLIKT: formen »%« findes på sted % med detaljen »%«, ikke »%«', v_navn, p_til, v_form_det, v_detalje
          USING ERRCODE = '23505', DETAIL = format('navneform_id=%s', v_form_id);
      END IF;
      v_ny_det := v_form_det IS NULL AND v_detalje IS NOT NULL;
      -- En delt form (koblinger til andre fakta end kildens, som kaldet genkobler) får ikke p_detalje (runde 2).
      IF v_ny_det AND EXISTS (SELECT 1 FROM public.fact_stedform s JOIN public.fact f ON f.id = s.fact_id
                               WHERE s.navneform_id = v_form_id AND f.sted_id IS DISTINCT FROM p_fra) THEN
        RAISE EXCEPTION 'PLACE_DETALJE_KONFLIKT: formen »%« på sted % er delt med andre fakta; dens tomme detalje kan ikke udfyldes her', v_navn, p_til
          USING ERRCODE = '23505', DETAIL = format('navneform_id=%s; formen er delt', v_form_id);
      END IF;
      v_form_det := coalesce(v_form_det, v_detalje);
      -- Redaktørens fravalg (p_opslag = false) slår et eksisterende opslag fra; p_opslag = true slår aldrig et fravalg til.
      v_opslag_fra := p_opslag IS FALSE AND v_form_opslag;
      IF (v_ny_det OR v_opslag_fra OR (v_form_det IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.fact f WHERE f.sted_id = p_fra
               AND NOT EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.fact_id = f.id))))
         AND private.kortred_7b_aaben('place_navneform', v_form_id) THEN
        RAISE EXCEPTION 'PLACE_7B_LAAST: place_navneform % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_form_id USING ERRCODE = '55000';
      END IF;
      IF v_ny_det OR v_opslag_fra THEN
        UPDATE public.place_navneform SET detalje = v_form_det, opslag = opslag AND NOT v_opslag_fra WHERE id = v_form_id;
      END IF;
    END IF;
  END IF;
  -- Fakta: ukoblede fakta kobles til navnets form, når den har en detalje; så flyttes alle til målet.
  IF v_form_det IS NOT NULL THEN
    v_x := NULL;
    SELECT f.id INTO v_x FROM public.fact f
     WHERE f.sted_id = p_fra AND NOT EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.fact_id = f.id)
       AND private.kortred_7b_aaben('fact_stedform', jsonb_build_object('fact_id', f.id))
     ORDER BY f.id LIMIT 1;
    IF v_x IS NOT NULL THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: fact_stedform % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_x USING ERRCODE = '55000';
    END IF;
    INSERT INTO public.fact_stedform(fact_id, navneform_id)
      SELECT f.id, v_form_id FROM public.fact f
       WHERE f.sted_id = p_fra AND NOT EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.fact_id = f.id)
       ORDER BY f.id;
  END IF;
  UPDATE public.fact SET sted_id = p_til WHERE sted_id = p_fra;
  GET DIAGNOSTICS v_fakta = ROW_COUNT;
  -- Godser og børn.
  SELECT count(*) INTO v_godser FROM public.estate e WHERE e.sted_id = p_fra OR e.godssted_id = p_fra;
  UPDATE public.estate SET sted_id = p_til WHERE sted_id = p_fra;
  UPDATE public.estate SET godssted_id = p_til WHERE godssted_id = p_fra;
  UPDATE public.place SET parent_id = p_til WHERE parent_id = p_fra;
  GET DIAGNOSTICS v_boern = ROW_COUNT;
  DELETE FROM public.place WHERE id = p_fra;
  RETURN jsonb_build_object('flyttet_fakta', v_fakta, 'flyttet_godser', v_godser, 'flyttet_boern', v_boern,
    'flyttet_maerker', 0, 'navneformer', v_navneformer, 'navneform_id', v_form_id,
    'koordinat', CASE WHEN v_km IS NULL THEN NULL ELSE jsonb_build_object('afstand_km', v_km) END)
    || CASE WHEN v_opslag_fra OR v_opslag_aendret THEN jsonb_build_object('opslag_aendret', true) ELSE '{}'::jsonb END;
END
$red_sammenlaeg_sted$;

CREATE OR REPLACE FUNCTION public.red_flyt_fakta_sted(p_fact_ids bigint[], p_til bigint, p_navneform text DEFAULT NULL,
  p_detalje text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $red_flyt_fakta_sted$
DECLARE v_til public.place%ROWTYPE; v_navn text; v_detalje text; v_ids bigint[]; v_kilder bigint[]; v_kilder2 bigint[];
  v_form_id bigint; v_form_det text; v_ny_form boolean := false; v_ny_det boolean := false; v_slet bigint[] := '{}';
  v_tabel text; v_pk jsonb; v_x bigint; v_flyttet int;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM private.steder_isolation_vagt('red_flyt_fakta_sted');
  IF cardinality(p_fact_ids) > 200 THEN
    RAISE EXCEPTION 'PLACE_FOR_MANGE_FAKTA: højst 200 fakta pr. kald (fik %)', cardinality(p_fact_ids) USING ERRCODE = '22023';
  END IF;
  IF coalesce(cardinality(p_fact_ids), 0) = 0 THEN
    RAISE EXCEPTION 'PLACE_FAKTA_UKENDT: ingen fakta angivet' USING ERRCODE = 'P0002';
  END IF;
  v_navn := nullif(btrim(p_navneform), '');
  v_detalje := nullif(btrim(p_detalje), '');
  IF v_detalje IS NOT NULL AND v_navn IS NULL THEN
    RAISE EXCEPTION 'PLACE_DETALJE_UDEN_FORM: detaljen »%« kræver en navneform', v_detalje USING ERRCODE = '22023';
  END IF;
  IF v_navn IS NOT NULL AND private.er_relativ_ordlyd(v_navn) THEN
    RAISE EXCEPTION 'PLACE_NAVNEFORM_RELATIV: »%« er en relativ henvisning og kan ikke være en navneform', v_navn USING ERRCODE = '22023';
  END IF;
  SELECT array_agg(DISTINCT i ORDER BY i) INTO v_ids FROM unnest(p_fact_ids) i;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
  SELECT array_agg(DISTINCT f.sted_id ORDER BY f.sted_id) INTO v_kilder FROM public.fact f WHERE f.id = ANY (v_ids) AND f.sted_id IS NOT NULL;
  PERFORM 1 FROM public.place p WHERE p.id = p_til OR p.id = ANY (coalesce(v_kilder, '{}')) ORDER BY p.id FOR UPDATE;
  PERFORM 1 FROM public.fact f WHERE f.id = ANY (v_ids) ORDER BY f.id FOR NO KEY UPDATE;
  IF (SELECT count(*) FROM public.fact f WHERE f.id = ANY (v_ids)) <> cardinality(v_ids) THEN
    SELECT i INTO v_x FROM unnest(v_ids) i WHERE NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.id = i) ORDER BY i LIMIT 1;
    RAISE EXCEPTION 'PLACE_FAKTA_UKENDT: faktum % findes ikke', v_x USING ERRCODE = 'P0002';
  END IF;
  SELECT array_agg(DISTINCT f.sted_id ORDER BY f.sted_id) INTO v_kilder2 FROM public.fact f WHERE f.id = ANY (v_ids) AND f.sted_id IS NOT NULL;
  IF v_kilder2 IS DISTINCT FROM v_kilder THEN
    RAISE EXCEPTION 'faktaenes steder skiftede under kaldet; prøv igen' USING ERRCODE = '40001';
  END IF;
  SELECT * INTO v_til FROM public.place p WHERE p.id = p_til;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PLACE_UKENDT: sted % findes ikke', p_til USING ERRCODE = 'P0002';
  END IF;
  IF v_til.type = 'relativ_henvisning' THEN
    RAISE EXCEPTION 'PLACE_RELATIV: sted % er en relativ henvisning og kan ikke være mål', p_til USING ERRCODE = '22023';
  END IF;
  -- Relative kildesteder, som intet peger på efter flytningen (ingen anden henvisning og ingen fakta uden for udvalget).
  SELECT coalesce(array_agg(p.id ORDER BY p.id), '{}') INTO v_slet
    FROM public.place p
   WHERE p.id = ANY (coalesce(v_kilder, '{}')) AND p.id <> p_til AND p.type = 'relativ_henvisning'
     AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.sted_id = p.id AND NOT (f.id = ANY (v_ids)))
     AND NOT EXISTS (SELECT 1 FROM private.place_henvisninger(p.id) h WHERE h.kilde <> 'fact.sted_id');
  -- Målform (genkendt på den normaliserede tekst).
  IF v_navn IS NOT NULL THEN
    SELECT g.id, g.detalje INTO v_form_id, v_form_det FROM public.place_navneform g
     WHERE g.place_id = p_til AND private.stedform_norm(g.navneform) = private.stedform_norm(v_navn) FOR NO KEY UPDATE;
    IF v_form_id IS NULL THEN
      v_ny_form := true;
    ELSE
      IF v_form_det IS NOT NULL AND v_detalje IS NOT NULL AND v_form_det <> v_detalje THEN
        RAISE EXCEPTION 'PLACE_DETALJE_KONFLIKT: formen »%« findes på sted % med detaljen »%«, ikke »%«', v_navn, p_til, v_form_det, v_detalje
          USING ERRCODE = '23505', DETAIL = format('navneform_id=%s', v_form_id);
      END IF;
      v_ny_det := v_form_det IS NULL AND v_detalje IS NOT NULL;
      -- En delt form (koblinger til andre fakta end dem, kaldet genkobler) får ikke en detalje her: den ville straks læses
      -- via de andre fakta, fx en detalje fra et skjult faktum via et offentligt (Codex-review PR 1, runde 2).
      IF v_ny_det AND EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.navneform_id = v_form_id AND NOT (s.fact_id = ANY (v_ids))) THEN
        RAISE EXCEPTION 'PLACE_DETALJE_KONFLIKT: formen »%« på sted % er delt med andre fakta; dens tomme detalje kan ikke udfyldes her', v_navn, p_til
          USING ERRCODE = '23505', DETAIL = format('navneform_id=%s; formen er delt', v_form_id);
      END IF;
    END IF;
  END IF;
  -- 7b.
  SELECT x.tabel, x.pk INTO v_tabel, v_pk
    FROM (SELECT 'fact'::text AS tabel, jsonb_build_object('id', f.id) AS pk, f.id AS ord FROM public.fact f WHERE f.id = ANY (v_ids)
          UNION ALL SELECT 'fact_stedform', jsonb_build_object('fact_id', f.id), f.id FROM public.fact f
                     WHERE f.id = ANY (v_ids) AND (v_navn IS NOT NULL OR EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.fact_id = f.id))
          UNION ALL SELECT 'place', jsonb_build_object('id', p_til), p_til
          UNION ALL SELECT 'place', jsonb_build_object('id', s), s FROM unnest(v_slet) s
          UNION ALL SELECT 'place_navneform', jsonb_build_object('id', v_form_id), v_form_id WHERE v_form_id IS NOT NULL) x
   WHERE private.kortred_7b_aaben(x.tabel, x.pk)
   ORDER BY x.tabel, x.ord LIMIT 1;
  IF v_tabel IS NOT NULL THEN
    RAISE EXCEPTION 'PLACE_7B_LAAST: % % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_tabel, v_pk USING ERRCODE = '55000';
  END IF;

  PERFORM begin_change_set('steder',
    format('Flyttede %s fakta til sted %s (%s)', cardinality(v_ids), p_til, coalesce(v_til.navn, '(uden navn)')), 'place', p_til);
  IF v_ny_form THEN
    INSERT INTO public.place_navneform(place_id, navneform, detalje, oprindelse, opslag)
    VALUES (p_til, v_navn, v_detalje, 'redaktion', true) RETURNING id INTO v_form_id;
  ELSIF v_ny_det THEN
    UPDATE public.place_navneform SET detalje = v_detalje WHERE id = v_form_id;
  END IF;
  IF v_form_id IS NULL THEN
    -- Uden ny form: koblingerne hører til det gamle sted og slettes (faktaene, der allerede står på målet, beholder deres).
    DELETE FROM public.fact_stedform s USING public.fact f
     WHERE s.fact_id = f.id AND f.id = ANY (v_ids) AND f.sted_id IS DISTINCT FROM p_til;
  END IF;
  UPDATE public.fact SET sted_id = p_til WHERE id = ANY (v_ids) AND sted_id IS DISTINCT FROM p_til;
  GET DIAGNOSTICS v_flyttet = ROW_COUNT;
  IF v_form_id IS NOT NULL THEN
    INSERT INTO public.fact_stedform(fact_id, navneform_id)
      SELECT f.id, v_form_id FROM public.fact f WHERE f.id = ANY (v_ids) ORDER BY f.id
    ON CONFLICT (fact_id) DO UPDATE SET navneform_id = EXCLUDED.navneform_id WHERE public.fact_stedform.navneform_id <> EXCLUDED.navneform_id;
  END IF;
  IF cardinality(v_slet) > 0 THEN
    DELETE FROM public.place WHERE id = ANY (v_slet);
  END IF;
  RETURN jsonb_build_object('flyttet', v_flyttet, 'navneform_id', v_form_id, 'slettet_relativt', to_jsonb(v_slet));
END
$red_flyt_fakta_sted$;

CREATE OR REPLACE FUNCTION red_fortryd_change_set(p_change_set_id bigint, p_force boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE
  ev change_event; v_new_cs bigint; v_orig change_set;
  v_link_rows jsonb := '{}'; v_link_row record; v_link record; v_link_cols text[];
  v_cur jsonb; v_pids bigint[] := '{}'; v_narr bigint[] := '{}'; v_notes bigint[] := '{}';
  v_div int := 0; pid bigint; v_forventet jsonb; v_contract_version integer; v_lock record; v_pin_maal record;
  v_cur_cmp jsonb; v_forv_cmp jsonb;
  v_ref_kandidater jsonb; v_ref_rows jsonb := '{}'; v_ref_row record; v_ref_foer jsonb; v_sted record; v_ref_tabel record;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  v_contract_version:=public.narrative_record_contract_version();
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Review 37 D9: fortrydelsen låser sættets rækker i sin egen faste orden (person → … → assertion → citation →
  -- conclusion → … → relation), mens slette-RPC'erne følger FK-ordenen (conclusion/relation før assertion). De to
  -- kunne derfor låse hinanden fast. Den fælles fortryd/slet-lås serialiserer dem: fortrydelsen tager den eksklusivt,
  -- slette-RPC'erne delt (de låser ikke hinanden ud). Den tages lige efter kontraktlåsen (som forbliver den første,
  -- narrativ-kontraktens Task 6) og før alle rækkelåse; slette-RPC'erne uden kontraktlås tager den først, og
  -- red_slet_person tager den også lige efter kontraktlåsen. Cutoveren tager aldrig fortryd/slet-låsen: ingen cyklus.
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0));
  -- Steder fase 3: stedstrukturen skrives serielt. Rører sættet place, place_navneform eller fact_stedform, tages
  -- strukturlåsen her — efter fortryd/slet-låsen og før alle tabel- og rækkelåse (låserækkefølgen ved alle indgange).
  IF EXISTS (SELECT 1 FROM change_event ce WHERE ce.change_set_id=p_change_set_id
              AND ce.tabel IN ('place','place_navneform','fact_stedform')) THEN
    PERFORM private.steder_struktur_laas();
  END IF;
  -- Publication writers hold ACCESS EXCLUSIVE while allocating their audit
  -- set and appending its event. Take the weakest conflicting table lock before
  -- the dedicated-routing predicate so the predicate cannot race an uncommitted
  -- event. ACCESS SHARE remains compatible with ordinary legacy writers and
  -- preserves their identity-advisory -> change_set ordering.
  LOCK TABLE public.change_set IN ACCESS SHARE MODE;
  IF EXISTS (
    SELECT 1
    FROM private.narrative_publication_event
    WHERE change_set_id = p_change_set_id
  ) OR (
    v_contract_version >= 2
    AND EXISTS (
      SELECT 1
      FROM public.change_event ce
      WHERE ce.change_set_id = p_change_set_id
        AND ce.tabel = 'narrative'
        AND ce.row_pk ? 'id'
        AND (
          EXISTS (
            SELECT 1
            FROM private.narrative_publication_event npe
            WHERE npe.narrative_id = (ce.row_pk->>'id')::bigint
          )
          OR EXISTS (
            SELECT 1
            FROM private.narrative_legacy_publication nlp
            WHERE nlp.narrative_id = (ce.row_pk->>'id')::bigint
          )
        )
    )
  ) THEN
    RAISE EXCEPTION 'NARRATIVE_RECORD_DEDICATED_REVERSAL_REQUIRED';
  END IF;
  -- K5: lås sættets række, så to samtidige fortrydelser af samme sæt serialiseres; den anden ser bagefter
  -- (nyt snapshot pr. sætning) den førstes reversal nedenfor og afvises — også med p_force.
  SELECT * INTO v_orig FROM change_set WHERE id=p_change_set_id FOR UPDATE;
  IF v_orig.id IS NULL THEN RAISE EXCEPTION 'FEJL: change_set % findes ikke', p_change_set_id; END IF;
  -- Review 37 R37C2-1: en fortrydelse kan ikke selv fortrydes. Fortrydelsessættet logger ingen events (inverse-DML
  -- kører med app.change_set_id nullet, se nedenfor), så en ny fortrydelse ville melde succes og skrive »Fortrød:
  -- Fortrød: …« uden at ændre noget. Afvis i stedet, også med p_force. Kun denne funktion opretter sæt med
  -- operation 'fortryd' eller reverterer_id, så de to kendetegn falder sammen; begge tjekkes.
  IF v_orig.operation = 'fortryd' OR v_orig.reverterer_id IS NOT NULL THEN
    RAISE EXCEPTION 'FORTRYD_AF_FORTRYDELSE'
      USING DETAIL = format('change_set %s er selv en fortrydelse og kan ikke fortrydes.', p_change_set_id),
            HINT = 'Gentag i stedet den oprindelige ændring.';
  END IF;
  -- allerede reverteret? (reversal-kæde; M3)
  IF EXISTS (SELECT 1 FROM change_set WHERE reverterer_id=p_change_set_id) THEN
    RAISE EXCEPTION 'FEJL: change_set % er allerede fortrudt', p_change_set_id;
  END IF;

  -- Forudscan HELE sættet før reversal-audit eller inverse DML. Hvis nogen inverse
  -- operation kan indsætte, opdatere eller slette en identitetsrelation, tages den
  -- fælles advisory+generation-protokol én gang i den globale rækkefølge.
  IF EXISTS (
    SELECT 1 FROM change_event ce
    WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND (
      p_force OR CASE ce.op
        WHEN 'INSERT' THEN ce.efter->>'rolle' IN ('samme_som','ikke_samme_som')
        WHEN 'DELETE' THEN ce.foer->>'rolle' IN ('samme_som','ikke_samme_som')
        WHEN 'UPDATE' THEN ce.foer->>'rolle' IN ('samme_som','ikke_samme_som')
                            OR ce.efter->>'rolle' IN ('samme_som','ikke_samme_som')
        ELSE false
      END)
  ) THEN
    PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
    PERFORM private.guard_identity_mutation_snapshot();
  END IF;

  -- åbn reversal-sæt (re-entrant: triggere fanger ikke restore-DML ind under DET, da vi
  -- bevidst NULLER app.change_set_id under selve inverse — se nedenfor). Vi logger restore
  -- som ÉT change_set uden child-events for ikke at dobbelt-logge; reversal-kæden er sporet.
  PERFORM set_config('app.change_set_id','',true);  -- undgå at inverse-DML re-logges
  IF pg_get_serial_sequence('public.change_set','id') IS NULL THEN
    RAISE EXCEPTION 'CHANGE_SET_SEQUENCE_MISSING';
  ELSE
    INSERT INTO change_set(actor_id, actor_navn, actor_rolle, operation, summary,
                           subjekt_type, subjekt_id, subjekt_synlighed, reverterer_id)
      VALUES (auth.uid(),
              coalesce((SELECT coalesce(p.navn, p.email, auth.uid()::text) FROM profiles p WHERE p.id=auth.uid()), 'ukendt'),
              current_rolle(), 'fortryd',
              format('Fortrød: %s', coalesce(v_orig.summary,'(uden tekst)')),
              v_orig.subjekt_type, v_orig.subjekt_id, v_orig.subjekt_synlighed, p_change_set_id)
      RETURNING id INTO v_new_cs;
  END IF;

  -- K5 (kodereview 36): verifikationen nedenfor læser uden lås og skriver bagefter; uden låse kunne en samtidig
  -- redigering (T2 gemmer mellem T1's tjek og skrivning) blive overskrevet uden divergens. Lås derfor ALLE berørte,
  -- eksisterende rækker FOR UPDATE før første tjek, i en fast rækkefølge efter change_set (som writerne): først
  -- personer i stigende id (sættets personrækker og personmål fra relationer/pins — samme orden som
  -- identitetsprotokollen og red_saet_portraet), derefter pin-familier og resten efter (tabel, numerisk
  -- id, row_pk). En samtidig writer venter nu på fortrydelsen, eller fortrydelsen venter på writeren og ser bagefter
  -- dens committede værdi (nyt snapshot pr. sætning under READ COMMITTED) og afviser den som divergens. En række, som
  -- sættet slettede (og fortrydelsen genindsætter), findes ikke og kan ikke låses.
  PERFORM 1 FROM person lp
   WHERE lp.id IN (
     SELECT (ce.row_pk->>'id')::bigint FROM change_event ce
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='person'
     UNION
     SELECT (x.r->>'subjekt_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND x.r->>'subjekt_type'='person'
     UNION
     SELECT (x.r->>'objekt_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND x.r->>'objekt_type'='person'
     UNION
     -- R6: også pins i foer/efter, før K5 låser pin-rækken. Ellers kan en
     -- inverse genindsætte P's pin efter sletningen eller danne pin→person-cyklus.
     SELECT m.id FROM change_event ce
       CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
       CROSS JOIN LATERAL private.feed_pin_maal(x.r->>'kort_noegle') m
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='feed_pin' AND m.typ='person'
     UNION
     -- Review 37 R37B-1: linjemedlemskabets person. trg_lineage_membership_regen opdaterer personen, og medlemskabets
     -- writere (promotion, red_reverse_placement_membership, personsletningerne) låser personen FØR medlemskabet. Uden
     -- denne linje låste fortrydelsen medlemskabet i K5 og fik personen sent via triggeren: deadlock mod en writer.
     -- (conclusion og person_external_id får personen sent via triggeren i de almindelige writeres orden: conclusion →
     -- person og external-id → person, så de låses IKKE her. Personsletningen, som låser personen først, er en
     -- slette-RPC og venter på fortryd/slet-låsen.)
     SELECT (x.r->>'person_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='person_lineage_membership')
   ORDER BY lp.id FOR UPDATE;
  -- Familier følger personerne, stadig før K5's øvrige rækker. Samme parser
  -- som red_set_feed_pin; ingen ny nøglegrammatik eller sen rækkelås i restore-helperen.
  PERFORM 1 FROM family lf WHERE lf.id IN (
    SELECT m.id FROM change_event ce
      CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      CROSS JOIN LATERAL private.feed_pin_maal(x.r->>'kort_noegle') m
     WHERE ce.change_set_id=p_change_set_id AND ce.tabel='feed_pin' AND m.typ='family')
   ORDER BY lf.id FOR KEY SHARE;
  FOR v_lock IN
    SELECT d.tabel, d.row_pk
      FROM (SELECT DISTINCT ce.tabel, ce.row_pk FROM change_event ce WHERE ce.change_set_id=p_change_set_id) d
     ORDER BY d.tabel COLLATE "C",
              CASE WHEN d.row_pk->>'id' ~ '^-?[0-9]{1,18}$' THEN (d.row_pk->>'id')::bigint END,
              d.row_pk::text COLLATE "C"
  LOOP
    PERFORM _version_lock_row(v_lock.tabel, v_lock.row_pk);
  END LOOP;

  -- Steder fase 3: rækker, som en inverse kan give en stedhenvisning — en hændelse i sættet, hvis foer har en (et polymorft
  -- par fra private.place_henvisning_par() med type 'place', eller fact.sted_id, estate.sted_id/godssted_id,
  -- place.parent_id). Kun de rækker fastholdes til slutkontrollen nedenfor (en inverse skriver altid et foer). Alle
  -- tabellerne har pk id. Fastholdelsen sker her, før første inverse, mængdevis pr. tabel (lineært; ingen jsonb, der
  -- vokser række for række): v_ref_rows = nøgle → rækken, som den står før fortrydelsen (mangler = rækken findes ikke).
  SELECT coalesce(jsonb_object_agg(k, jsonb_build_object('tabel',tabel,'pk',row_pk)), '{}') INTO v_ref_kandidater
    FROM (SELECT DISTINCT ce.tabel||':'||ce.row_pk::text AS k, ce.tabel, ce.row_pk FROM change_event ce
           WHERE ce.change_set_id=p_change_set_id AND ce.foer IS NOT NULL AND ce.row_pk ? 'id'
             AND (EXISTS (SELECT 1 FROM private.place_henvisning_par() p
                           WHERE p.tabel = ce.tabel AND lower(btrim(ce.foer->>p.type_kol)) = 'place'
                             AND ce.foer->>p.id_kol IS NOT NULL)
                  OR EXISTS (SELECT 1 FROM (VALUES ('fact','sted_id'),('estate','sted_id'),('estate','godssted_id'),
                                                   ('place','parent_id')) f(tabel,kol)
                              WHERE f.tabel = ce.tabel AND ce.foer->>f.kol IS NOT NULL))) x;
  FOR v_ref_tabel IN
    SELECT v.value->>'tabel' AS tabel, array_agg((v.value->'pk'->>'id')::bigint) AS ids
      FROM jsonb_each(v_ref_kandidater) v GROUP BY 1 ORDER BY 1
  LOOP
    EXECUTE format($q$SELECT coalesce(jsonb_object_agg(%L||':'||jsonb_build_object('id',t.id)::text, to_jsonb(t)), '{}')
                        FROM public.%I t WHERE t.id = ANY ($1)$q$, v_ref_tabel.tabel, v_ref_tabel.tabel)
      INTO v_ref_foer USING v_ref_tabel.ids;
    v_ref_rows := v_ref_rows || v_ref_foer;
  END LOOP;

  -- inverse-apply i OMVENDT seq-orden, alt i denne ene transaktion
  FOR ev IN SELECT * FROM change_event WHERE change_set_id=p_change_set_id ORDER BY seq DESC LOOP
    -- optimistisk verifikation (B9): nuværende tilstand skal matche hvad sættet efterlod
    v_cur := _version_current_row(ev.tabel, ev.row_pk);
    -- B9-divergens for ALLE op-typer (review09 H1): DELETE efterlod række ABSENT (NULL),
    -- INSERT/UPDATE efterlod ev.efter. Lukker blind PK-overskrivning ved DELETE-inverse.
    v_forventet := CASE WHEN ev.op='DELETE' THEN NULL ELSE ev.efter END;
    -- Review 37 D2: sammenlign kun på kolonner, der står i BÅDE den nuværende række og snapshottet. En kolonne
    -- tilføjet efter sættet (fx relation.kvalifikator) mangler i ev.efter, og en droppet kolonne mangler i v_cur;
    -- ingen af dem er en nyere ændring. Kendt rest (accepteret): når fortrydelsen sletter en række, sættet
    -- indsatte, går en værdi i en senere tilføjet kolonne tabt — kun relevant, hvis en nyere ændring rørte netop
    -- den kolonne. En række, der mangler på den ene side, sammenlignes stadig helt (NULL ≠ række).
    IF v_cur IS NOT NULL AND v_forventet IS NOT NULL THEN
      v_cur_cmp  := v_cur - ARRAY(SELECT k FROM jsonb_object_keys(v_cur) k WHERE NOT v_forventet ? k);
      v_forv_cmp := v_forventet - ARRAY(SELECT k FROM jsonb_object_keys(v_forventet) k WHERE NOT v_cur ? k);
    ELSE
      v_cur_cmp := v_cur; v_forv_cmp := v_forventet;
    END IF;
    IF v_cur_cmp IS DISTINCT FROM v_forv_cmp THEN
      v_div := v_div + 1;
      IF NOT p_force THEN
        RAISE EXCEPTION 'FEJL: nyere ændring rører %/% — afvist (brug force)', ev.tabel, ev.row_pk;
      END IF;
    END IF;
    -- Steder fase 3 (Codex-review PR 1): inversen af en faktaoprettelse sletter faktummet og via ON DELETE CASCADE dets
    -- kobling i fact_stedform. Sættets egne koblingshændelser har højere seq og er allerede fortrudt her; en kobling, der
    -- står endnu, er derfor en nyere ændring og afvises som divergens (med p_force slettes den med faktummet).
    IF ev.op='INSERT' AND ev.tabel='fact'
       AND EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.fact_id = (ev.row_pk->>'id')::bigint) THEN
      v_div := v_div + 1;
      IF NOT p_force THEN
        RAISE EXCEPTION 'FEJL: nyere ændring rører %/% — afvist (brug force)', 'fact_stedform',
          jsonb_build_object('fact_id', (ev.row_pk->>'id')::bigint);
      END IF;
    END IF;
    -- Efter K5-låsene: en inverse, der efterlader en pin, skal have eksisterende
    -- mål, også med force. Kun eksistenskontrol her; mållåsene blev taget før
    -- pin-rækken. INSERT-inverse fjerner pinnen og behøver ikke et levende mål.
    IF ev.tabel='feed_pin' AND ev.op IN ('DELETE','UPDATE') THEN
      FOR v_pin_maal IN SELECT m.typ,m.id FROM private.feed_pin_maal(ev.foer->>'kort_noegle') m LOOP
        IF v_pin_maal.typ='person' THEN
          PERFORM 1 FROM public.person WHERE id=v_pin_maal.id;
        ELSIF v_pin_maal.typ='family' THEN
          PERFORM 1 FROM public.family WHERE id=v_pin_maal.id;
        ELSE
          RAISE EXCEPTION 'POLYMORF_SUBJEKT_FINDES_IKKE: % %',v_pin_maal.typ,v_pin_maal.id;
        END IF;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'POLYMORF_SUBJEKT_FINDES_IKKE: % %',v_pin_maal.typ,v_pin_maal.id;
        END IF;
      END LOOP;
    END IF;
    -- D-9: fasthold v_cur før rækkens FØRSTE inverse. Et sæt kan røre samme
    -- række flere gange; kun sluttilstandens indførte links skal kontrolleres.
    -- Ingen mållåse her eller i slutkontrollen: K5/R33's prelock er uændret.
    IF ev.tabel IN ('narrative','note','story','entity_description')
       AND NOT (v_link_rows ? (ev.tabel||':'||(ev.row_pk->>'id'))) THEN
      v_link_rows := v_link_rows || jsonb_build_object(ev.tabel||':'||(ev.row_pk->>'id'),
        jsonb_build_object('tabel',ev.tabel,'pk',ev.row_pk,'foer',v_cur));
    END IF;
    -- Steder fase 3, stedvagten (FK-del): fact.sted_id, estate.sted_id/godssted_id (hårde FK'er) og place.parent_id
    -- (trg_place_domaene) afviser et dødt sted, idet inversen skrives — før slutkontrollen. Tjek derfor her, med samme
    -- betingelse som FK'en/triggeren (kun en ny eller ændret værdi), så fejlen bliver FORTRYD_DOED_LINK og ikke rå
    -- 23503/P0002; også med p_force. Kendt begrænsning: et sæt, der slettede en forælder FØR dens barn (kun muligt uden om
    -- writerne, da trg_place_slet_i_brug først kører ved commit), afvises, fordi barnet genskabes først.
    IF ev.op <> 'INSERT' AND ev.tabel IN ('fact','estate','place') THEN
      FOR v_sted IN
        SELECT DISTINCT (ev.foer->>k.kol)::bigint AS id
          FROM (VALUES ('fact','sted_id'),('estate','sted_id'),('estate','godssted_id'),('place','parent_id')) k(tabel,kol)
         WHERE k.tabel = ev.tabel AND ev.foer->>k.kol IS NOT NULL
           AND (ev.foer->>k.kol) IS DISTINCT FROM (v_cur->>k.kol)
           AND NOT (k.kol = 'parent_id' AND ev.foer->>'parent_id' = ev.foer->>'id')
         ORDER BY 1
      LOOP
        IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_sted.id) THEN
          RAISE EXCEPTION 'FORTRYD_DOED_LINK: place %', v_sted.id;
        END IF;
      END LOOP;
    END IF;
    -- anvend inverse
    IF ev.op='INSERT' THEN
      PERFORM _version_delete_row(ev.tabel, ev.row_pk);
    ELSE  -- DELETE eller UPDATE: genskab foer-tilstand
      PERFORM _version_upsert_row(ev.tabel, ev.foer);
    END IF;
    -- saml berørte for cache/indeks-regen
    IF ev.tabel='person'    THEN v_pids := v_pids || (ev.row_pk->>'id')::bigint; END IF;
    IF ev.tabel='conclusion' THEN
      SELECT f.subjekt_id INTO pid FROM fact f
        WHERE f.id=(coalesce(ev.foer,ev.efter)->>'target_id')::bigint AND f.subjekt_type='person';
      IF pid IS NOT NULL THEN v_pids := v_pids || pid; END IF;
    END IF;
    IF ev.tabel='narrative' THEN v_narr := v_narr || (ev.row_pk->>'id')::bigint; END IF;
    IF ev.tabel='note'      THEN v_notes := v_notes || (ev.row_pk->>'id')::bigint; END IF;
  END LOOP;

  -- D-9: EFTER alle inverser, så et mål genskabt i samme sæt nu findes.
  -- Sammenlign (type,id) pr. tekstkolonne, ikke visningstekst eller hele strengen.
  -- Eksisterende døde links må blive stående; p_force omgår aldrig denne kontrol.
  FOR v_link_row IN SELECT value AS r FROM jsonb_each(v_link_rows) LOOP
    v_cur := _version_current_row(v_link_row.r->>'tabel',v_link_row.r->'pk');
    v_link_cols := CASE v_link_row.r->>'tabel'
      WHEN 'narrative' THEN ARRAY['tekst'] WHEN 'note' THEN ARRAY['indhold']
      WHEN 'story' THEN ARRAY['titel','tekst'] WHEN 'entity_description' THEN ARRAY['tekst'] END;
    FOR v_link IN
      SELECT DISTINCT m.maal_type,m.maal_id
        FROM jsonb_each_text(v_cur) t
        CROSS JOIN LATERAL private.parse_mentions_klikbare(t.value) m
       WHERE t.key=ANY(v_link_cols) AND m.maal_type IN ('person','family','media','place')
         AND NOT EXISTS (SELECT 1 FROM private.parse_mentions_klikbare(v_link_row.r->'foer'->>t.key) old_m
           WHERE (old_m.maal_type,old_m.maal_id)=(m.maal_type,m.maal_id))
       ORDER BY m.maal_type,m.maal_id
    LOOP
      IF (v_link.maal_type='person' AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_link.maal_id))
         OR (v_link.maal_type='family' AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_link.maal_id))
         OR (v_link.maal_type='media' AND NOT EXISTS (SELECT 1 FROM public.media WHERE id=v_link.maal_id))
         OR (v_link.maal_type='place' AND NOT EXISTS (SELECT 1 FROM public.place WHERE id=v_link.maal_id)) THEN
        RAISE EXCEPTION 'FORTRYD_DOED_LINK: % %',v_link.maal_type,v_link.maal_id;
      END IF;
    END LOOP;
  END LOOP;
  -- Steder fase 3, stedvagten (slutkontrol): EFTER alle inverser skal hver stedhenvisning, som fortrydelsen indførte i en
  -- genskabt eller ændret række, pege på et sted, der findes — de polymorfe par fra private.place_henvisning_par() med
  -- type 'place' (sammenlignet som lower(btrim(type))) og FK-kolonnerne ovenfor. Eksisterende døde henvisninger må blive
  -- stående; p_force omgår aldrig kontrollen.
  FOR v_ref_row IN SELECT key, value->>'tabel' AS tabel, value->'pk' AS pk FROM jsonb_each(v_ref_kandidater) ORDER BY key LOOP
    v_ref_foer := v_ref_rows->v_ref_row.key;
    EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE t.id = $1', v_ref_row.tabel)
      INTO v_cur USING (v_ref_row.pk->>'id')::bigint;
    CONTINUE WHEN v_cur IS NULL;
    FOR v_sted IN
      SELECT DISTINCT (v_cur->>k.id_kol)::bigint AS id
        FROM (SELECT p.type_kol, p.id_kol FROM private.place_henvisning_par() p WHERE p.tabel = v_ref_row.tabel
              UNION ALL
              SELECT NULL, f.kol
                FROM (VALUES ('fact','sted_id'),('estate','sted_id'),('estate','godssted_id'),('place','parent_id')) f(tabel,kol)
               WHERE f.tabel = v_ref_row.tabel) k
       WHERE v_cur->>k.id_kol IS NOT NULL
         AND (k.type_kol IS NULL OR lower(btrim(v_cur->>k.type_kol)) = 'place')
         AND NOT ((v_ref_foer->>k.id_kol) IS NOT DISTINCT FROM (v_cur->>k.id_kol)
                  AND (k.type_kol IS NULL OR lower(btrim(v_ref_foer->>k.type_kol)) = 'place'))
       ORDER BY 1
    LOOP
      IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_sted.id) THEN
        RAISE EXCEPTION 'FORTRYD_DOED_LINK: place %', v_sted.id;
      END IF;
    END LOOP;
  END LOOP;

  -- regenerér afledte projektioner ÉN gang (B8 + hyperlinks)
  FOR pid IN SELECT DISTINCT unnest(v_pids) LOOP
    PERFORM regen_person_visning(pid);
  END LOOP;
  -- text_mention regenereres af mention-trigger ved narrativ/note-skrivning (Task 10);
  -- ved restore kalder vi den eksplicit (funktion tilføjes i Task 10):
  PERFORM _regen_mentions_for('narrative', n) FROM unnest(v_narr) n;
  PERFORM _regen_mentions_for('note', n)      FROM unnest(v_notes) n;

  IF v_div > 0 THEN
    UPDATE change_set SET summary = summary || format(' [%s divergenser tvunget]', v_div) WHERE id=v_new_cs;
  END IF;
  RETURN jsonb_build_object('reversal_change_set', v_new_cs, 'divergenser', v_div);
END $$;

CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
RETURNS TABLE(tabel text, kolonne text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_undtagelser$
  SELECT u.tabel, k.kolonne, u.begrundelse
    FROM (VALUES
    -- Hele tabeller (kolonne '*'): kun bogens lag og rene opslagstabeller uden P-sti.
    -- Bogens lag (Global Constraints; slettes aldrig). P's spor her er bogtekst og bevares; de steder, der læser dem
    -- (S46, S50, S58, NY-C), står i inventaret.
    ('private.source_record', ARRAY['*'], 'bogens lag'),
    ('private.source_record_occurrence', ARRAY['*'], 'bogens lag'),
    ('private.source_record_anchor_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement_decision', ARRAY['*'], 'bogens lag (underordnet source_record); evidence er S58'),
    ('private.source_record_revision_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_observation', ARRAY['*'], 'bogens lag'),
    ('private.source_observation_text', ARRAY['*'], 'bogens lag (underordnet source_observation)'),
    ('private.source_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_rendition', ARRAY['*'], 'bogens lag'),
    ('private.extraction_run', ARRAY['*'], 'bogens lag'),
    ('private.source_persona', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement_decision', ARRAY['*'], 'bogens lag; evidence er S58'),
    ('private.interpretation', ARRAY['*'], 'bogens lag; value/decision_evidence er S58'),
    ('private.interpretation_observation', ARRAY['*'], 'bogens lag'),
    ('private.interpretation_party', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_run', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_sample', ARRAY['*'], 'bogens lag; mapping/expected er S46'),
    ('private.identity_control_event', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_exclusion', ARRAY['*'], 'bogens lag; source_persona_id er NY-C'),
    ('private.reimport_writer_profile', ARRAY['*'], 'bogens lag (skriverprofil)'),
    ('private.narrative_record_cutover_receipt', ARRAY['*'], 'bogens lag; result er S50'),
    ('private.clause_disposition', ARRAY['*'], 'bogens lag (slettegraf §3.2: vocab/clause_disposition, schema l. 1125-1135)'),
    -- Opslagstabeller uden P-sti (slettegraf §2.3 »øvrige«).
    ('source', ARRAY['*'], 'opslag: kilder/udgaver; ingen P-sti (slettegraf §2.3)'),
    ('place', ARRAY['*'], 'opslag: steder; ingen P-sti (slettegraf §2.3)'),
    ('estate', ARRAY['*'], 'opslag: ejendomme; ingen P-sti (slettegraf §2.3)'),
    ('organisation', ARRAY['*'], 'opslag: organisationer; ingen P-sti (slettegraf §2.3)'),
    ('lineage', ARRAY['*'], 'opslag: linjer; ingen P-sti (slettegraf §2.3)'),
    ('slaegt', ARRAY['*'], 'opslag: slægter; ingen P-sti (slettegraf §2.3)'),
    ('vocab', ARRAY['*'], 'opslag: kontrolleret vokabular (slettegraf §2.3)'),
    ('private.vocab', ARRAY['*'], 'opslag: kontrolleret vokabular for bogens lag (slettegraf §2.3, §3.2)'),

    -- Kolonne for kolonne. Faste begrundelser: egen nøgle · FK/reference til en ikke-person-tabel · kontrolleret
    -- værdi/status · hash/tælling · aktør (redaktør/bruger; brugerkonti er uden for scope, R15) · mål/teknik ·
    -- beskriver kun rækkens egen person/genstand (findes via inventarkolonnen og følger dens sted).
    -- public
    ('assertion', ARRAY['id'], 'egen nøgle; P''s påstande findes via target (S15)'),
    ('assertion', ARRAY['date_qualifier','date_certainty','calendar'], 'kontrolleret værdi'),
    ('bookmark', ARRAY['id'], 'egen nøgle'),
    ('bookmark', ARRAY['user_id'], 'aktør: brugerkonto (auth.users), uden for scope (R15)'),
    ('change_event', ARRAY['id','seq'], 'egen nøgle/rækkefølge'),
    ('change_event', ARRAY['change_set_id'], 'reference til change_set; sættet afgøres af S52-S55 (§2.4)'),
    ('change_event', ARRAY['op'], 'kontrolleret værdi'),
    ('change_set', ARRAY['id'], 'egen nøgle'),
    ('change_set', ARRAY['actor_id','actor_navn','actor_rolle'], 'aktør: redaktør, uden for scope (R15)'),
    ('change_set', ARRAY['operation','subjekt_synlighed'], 'kontrolleret værdi'),
    ('citation', ARRAY['id'], 'egen nøgle'),
    ('citation', ARRAY['source_id'], 'reference til opslag (source)'),
    ('citation', ARRAY['side','citat_dato'], 'kildens side/rå dato; beskriver kun citatet, intet person-id'),
    ('citation', ARRAY['kvalitet'], 'kontrolleret værdi'),
    ('coat_of_arms', ARRAY['id'], 'egen nøgle'),
    ('coat_of_arms', ARRAY['blasonering','note'], 'opslag: våbnets egen beskrivelse; ingen P-sti (våben er en entitet som place/estate, §2.3); ikke i §4.1''s scanliste'),
    ('conclusion', ARRAY['id'], 'egen nøgle'),
    ('conclusion', ARRAY['status'], 'kontrolleret værdi'),
    ('conclusion', ARRAY['blaastemplet_af'], 'proveniens (udgave eller ''Redaktør''), intet person-id'),
    ('entity_description', ARRAY['id','version'], 'egen nøgle/version'),
    ('entity_description', ARRAY['kind','language_code','status'], 'kontrolleret værdi'),
    ('entity_description', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('fact', ARRAY['id'], 'egen nøgle; P''s fakta findes via subjekt (S13)'),
    ('fact', ARRAY['faktatype'], 'kontrolleret værdi (vocab)'),
    ('fact', ARRAY['sted_id'], 'reference til opslag (place)'),
    ('fact_stedform', ARRAY['navneform_id'], 'steddata: reference til opslag (place_navneform)'),
    ('family', ARRAY['type'], 'kontrolleret værdi'),
    ('family_member', ARRAY['rolle','ordinal','konfidens'], 'beskriver kun rækkens eget medlemskab (S3)'),
    ('feed_pin', ARRAY['id'], 'egen nøgle'),
    ('feed_pin', ARRAY['handling'], 'kontrolleret værdi'),
    ('feed_pin', ARRAY['oprettet_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('haendelse', ARRAY['id'], 'egen nøgle'),
    ('haendelse', ARRAY['noegle','span_start','span_laengde'], 'position i rækkens eget narrativ (S25)'),
    ('haendelse', ARRAY['kategori','date_qualifier','feed_status'], 'kontrolleret værdi'),
    ('haendelse', ARRAY['date_raw'], 'rå dato fra rækkens egen klausul; intet person-id'),
    ('haendelse', ARRAY['pass_version'], 'udtræksversion (teknik)'),
    ('historical_event', ARRAY['id'], 'egen nøgle'),
    ('historical_event', ARRAY['navn'], 'opslag: historisk begivenhed; ingen P-sti'),
    ('import_korrektion', ARRAY['id'], 'egen nøgle'),
    ('import_korrektion', ARRAY['felt','status'], 'kontrolleret værdi'),
    ('import_korrektion', ARRAY['input_fingerprint'], 'hash'),
    ('import_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('lineage_scheme', ARRAY['id'], 'egen nøgle'),
    ('lineage_scheme', ARRAY['slaegt_id','source_id'], 'reference til opslag (slaegt/source)'),
    ('lineage_scheme', ARRAY['kind','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry', ARRAY['id','sort_order'], 'egen nøgle/rækkefølge'),
    ('lineage_scheme_entry', ARRAY['scheme_id','slaegt_id'], 'reference til opslag (lineage_scheme/slaegt)'),
    ('lineage_scheme_entry', ARRAY['code','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry_lineage', ARRAY['entry_id','lineage_id','slaegt_id'], 'reference til opslag (linjeskema/lineage/slaegt)'),
    ('lineage_scheme_entry_lineage', ARRAY['relation_kind'], 'kontrolleret værdi'),
    ('media', ARRAY['slags','upload_status','rettigheder_status','mime_type'], 'kontrolleret værdi'),
    ('media', ARRAY['bucket'], 'lagerspand (teknik); stien er S37'),
    ('media', ARRAY['datering'], 'mediets rå dato; intet person-id'),
    ('media', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('media', ARRAY['sha256'], 'hash'),
    ('media_variant', ARRAY['id'], 'egen nøgle'),
    ('media_variant', ARRAY['tier','mime_type'], 'kontrolleret værdi'),
    ('media_variant', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('narrative', ARRAY['id'], 'egen nøgle; P''s narrativer findes via subjekt (S21)'),
    ('narrative', ARRAY['source_id'], 'reference til opslag (source)'),
    ('narrative', ARRAY['side'], 'kildens side'),
    ('note', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['grund'], 'kontrolleret værdi (bogen_har_ret, linjeskift-v1)'),
    ('paastand_korrektion', ARRAY['interpretation_id'], 'reference til bogens lag (interpretation)'),
    ('paastand_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('person_external_id', ARRAY['linje','nr','slaegtled_lokal','slaegtled_gennem','kuld'], 'beskriver kun rækkens egen person (S2)'),
    ('person_lineage_membership', ARRAY['lineage_id'], 'reference til opslag (lineage)'),
    ('person_lineage_membership', ARRAY['role'], 'kontrolleret værdi'),
    ('person_lineage_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S8)'),
    ('place_navneform', ARRAY['id','place_id','navneform','detalje','oprindelse','opslag'], 'steddata, intet person-id: stedets skrivemåder og præciseringer; ingen P-sti'),
    ('person_slaegt_membership', ARRAY['slaegt_id'], 'reference til opslag (slaegt)'),
    ('person_slaegt_membership', ARRAY['membership_kind'], 'kontrolleret værdi'),
    ('person_slaegt_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S7)'),
    ('profiles', ARRAY['id','rolle','email','navn'], 'brugerkonto, uden for scope (R15; spec §3)'),
    ('relation', ARRAY['id'], 'egen nøgle; P''s relationer findes via enderne (S14/S19)'),
    ('relation', ARRAY['rolle','erhvervelsesmaade','period_type','konfidens','ejerperiode_type'], 'kontrolleret værdi'),
    ('relation', ARRAY['periode_raw'], 'rå periodetekst for rækkens egen relation; intet person-id'),
    ('relation', ARRAY['kvalifikator'], 'rollekvalifikation (fx primaer, bbox); intet person-id'),
    ('repository', ARRAY['id'], 'egen nøgle'),
    ('repository', ARRAY['navn','adresse'], 'opslag: arkiv; ingen P-sti'),
    ('slaegtsnavn_karantaene', ARRAY['n_distinct'], 'tælling'),
    ('story', ARRAY['id'], 'egen nøgle'),
    ('story', ARRAY['historical_event_id'], 'reference til opslag (historical_event)'),
    ('story', ARRAY['date_qualifier','status','oprindelse'], 'kontrolleret værdi'),
    ('story', ARRAY['date_raw'], 'rå dato for rækkens egen historie; intet person-id'),
    ('story', ARRAY['llm_model','llm_promptversion'], 'teknik'),
    ('story', ARRAY['skabt_af','godkendt_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('story_kilde', ARRAY['id'], 'egen nøgle'),
    ('story_kilde', ARRAY['source_id'], 'reference til opslag (source)'),
    ('story_kilde', ARRAY['side'], 'kildens side'),
    ('suggestion', ARRAY['id'], 'egen nøgle'),
    ('suggestion', ARRAY['status','art','felt'], 'kontrolleret værdi'),
    ('suggestion', ARRAY['forslagsstiller'], 'aktør: bruger, uden for scope (R15)'),
    ('suggestion', ARRAY['kilde_source_id'], 'reference til opslag (source)'),
    ('version_pk_registry', ARRAY['tabel','pk_cols','skip_cols'], 'metadata om versionerede tabeller; ingen rækkedata'),
    -- private
    ('private.person_purge_udbakke', ARRAY['bucket','sti'],
      'indholdsadresseret Storage-udbakke; ingen personreference eller klientadgang (Task 8a)'),
    ('private.person_purge_manifest', ARRAY['xid','backend_pid','person_id','tabel','pk','grund','forrige_version'],
      'internt transaktionsmanifest; tømmes af sletningen, ingen klientadgang (Task 5)'),
    ('private.entity_description_source', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.feed_cursor_noegle', ARRAY['noegle'], 'teknik: feedets krypteringsnøgle til bladremærker (review 37 Y3); ingen P-sti'),
    ('private.identity_control_parent_card', ARRAY['id','interpretation_key','interpretation_version'], 'egen nøgle/fortolkningsnøgle'),
    ('private.identity_control_parent_card', ARRAY['control_run_id','counterpart_persona_id'], 'reference til bogens lag'),
    ('private.identity_control_parent_event', ARRAY['seq','line'], 'egen rækkefølge/arklinje'),
    ('private.identity_control_parent_event', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.identity_control_parent_event', ARRAY['sheet_sha256','rows_sha256'], 'hash'),
    ('private.identity_control_parent_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.identity_mutation_generation', ARRAY['generation','guard_backend_pid'], 'teknik: generationstæller og backend'),
    ('private.identity_relation_update_prelock', ARRAY['backend_pid'], 'teknik: backend (transient, S51)'),
    ('private.interpretation_predicate', ARRAY['predicate','interpretation_kind','category','value_kind','status','introduced_in'], 'opslag: prædikatkatalog; ingen P-sti'),
    ('private.interpretation_promotion', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion', ARRAY['rule_key','rule_version','batch_id'], 'reference til regelkatalog/batch'),
    ('private.interpretation_promotion', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_batch', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion_batch', ARRAY['rule_profile_hash','preview_hash','items_sha256'], 'hash'),
    ('private.interpretation_promotion_batch', ARRAY['requested_count'], 'tælling'),
    ('private.interpretation_promotion_batch', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_rule', ARRAY['rule_key','rule_version','predicate','interpretation_kind','target_type','expected_fact_type','value_kind','status','rule_mode'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.interpretation_promotion_rule_line', ARRAY['rule_key','predicate'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.legacy_placement_disposition', ARRAY['source_id','placement_id'], 'reference til opslag/bogens lag'),
    ('private.legacy_placement_disposition', ARRAY['version'], 'egen version'),
    ('private.legacy_placement_disposition', ARRAY['disposition'], 'kontrolleret værdi'),
    ('private.legacy_placement_disposition', ARRAY['legacy_sha256'], 'hash'),
    ('private.legacy_placement_disposition', ARRAY['decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.marriage_ordinal_correction', ARRAY['id','interpretation_key'], 'egen nøgle/fortolkningsnøgle'),
    ('private.marriage_ordinal_correction', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.marriage_ordinal_correction', ARRAY['party_version_from','party_version_to','ordinal_from','ordinal_to'], 'versions- og ordenstal'),
    ('private.marriage_ordinal_correction', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_legacy_publication', ARRAY['legacy_publication_ref'], 'egen nøgle'),
    ('private.narrative_legacy_publication', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.narrative_legacy_publication', ARRAY['baseline_sha256'], 'hash'),
    ('private.narrative_legacy_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['id','stream_ref','stream_version'], 'egen nøgle/strøm'),
    ('private.narrative_publication_event', ARRAY['binding_id','legacy_publication_ref','reversed_event_id','source_record_id','source_id'], 'reference til publiceringstilstand/bogens lag/opslag; P''s rækker findes via narrative_id (S23)'),
    ('private.narrative_publication_event', ARRAY['event_type'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['before_state_sha256','after_state_sha256'], 'hash'),
    ('private.narrative_publication_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_record_contract', ARRAY['version'], 'kontraktversion (teknik)'),
    ('private.narrative_record_publication', ARRAY['id','record_ref'], 'egen nøgle/reference'),
    ('private.narrative_record_publication', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.narrative_record_publication', ARRAY['record_label','citation_label'], 'bogens etiketter for posten; intet person-id'),
    ('private.narrative_record_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_authorization', ARRAY['operation','status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_authorization', ARRAY['database_identity'], 'teknik: databaseidentitet'),
    ('private.reimport_authorization', ARRAY['source_id','profile_id'], 'reference til opslag/skriverprofil'),
    ('private.reimport_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_batch', ARRAY['authorization_id','source_id','profile_id'], 'reference til autorisation/opslag/skriverprofil'),
    ('private.reimport_batch', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_batch', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    -- 7b L0: importenheden. Importen er en kørsel (kilde + skriverprofiler + vindue), ikke en persons data; den
    -- peger aldrig på en person (decisions 2026-12-02 pkt. 8).
    ('private.creation_import', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import', ARRAY['import_key'], 'egen nøgle (importens navn); intet person-id'),
    ('private.creation_import', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.creation_import', ARRAY['profiles'], 'skriverprofiler (profil-id + hash); intet person-id'),
    ('private.creation_import', ARRAY['profiles_sha256'], 'hash'),
    ('private.creation_import', ARRAY['status'], 'kontrolleret værdi'),
    ('private.creation_import', ARRAY['vindue_lukket_grund'], 'teknik: redaktørens grund til at lukke vinduet; beskriver importen, intet person-id'),
    ('private.creation_import', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_batch', ARRAY['batch_id'], 'egen nøgle/reference til reimport_batch (teknik)'),
    ('private.creation_import_batch', ARRAY['import_id'], 'reference til creation_import (teknik)'),
    -- Skrivelisten (designvalg 8, decisions 2026-12-02 pkt. 8): undtagelse med begrundelse, ikke på inventaret.
    ('private.creation_import_write', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import_write', ARRAY['import_id','batch_id'], 'reference til creation_import/reimport_batch (teknik)'),
    ('private.creation_import_write', ARRAY['element_id'], 'teknik: afgørelsespakkens element-nøgle; intet person-id'),
    ('private.creation_import_write', ARRAY['seq'], 'egen rækkefølge'),
    ('private.creation_import_write', ARRAY['tabel','op','klasse'], 'kontrolleret værdi'),
    ('private.creation_import_write', ARRAY['after_sha256'], 'hash'),
    ('private.creation_import_write', ARRAY['pk','kolonner','foer','efter'],
      'skrivelisten (designvalg 8): primærnøgler (herunder person-id''er), navne på ændrede kolonner og før/efter-værdier kun for skeletprojektioner (slaegt.status); ingen navne eller tekst; purge af en importperson gør rækkerne stale, og L1b''s fortrydelse stopper med manuel disposition (spec §6.2 pkt. 2)'),
    ('private.reimport_case_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_case_authorization', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_authorization', ARRAY['manifest_sha256','preview_sha256','approval_sha256','decisions_sha256','state_sha256','text_bundle_sha256'], 'hash'),
    ('private.reimport_case_authorization', ARRAY['database_name','system_identifier'], 'teknik: databaseidentitet'),
    ('private.reimport_case_authorization', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.reimport_case_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_batch', ARRAY['authorization_id','reversal_batch_id','source_id'], 'reference til autorisation/batch/opslag'),
    ('private.reimport_case_batch', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_batch', ARRAY['manifest_sha256','preview_sha256'], 'hash'),
    ('private.reimport_case_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_event', ARRAY['batch_id','source_id'], 'reference til batch/opslag'),
    ('private.reimport_case_event', ARRAY['phase','payload_schema_version'], 'kontrolleret værdi'),
    ('private.reimport_case_event', ARRAY['element_id'], 'elementnøgle afledt af bogens record-nøgle; intet person-id'),
    ('private.reimport_case_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_event', ARRAY['batch_id'], 'reference til batch'),
    ('private.reimport_event', ARRAY['operation'], 'kontrolleret værdi'),
    ('private.reimport_event', ARRAY['element_id','source_record_key'], 'elementnøgle/record-nøgle fra bogens lag; intet person-id'),
    ('private.reimport_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_name_completion_result', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_name_completion_result', ARRAY['batch_id','source_batch_id'], 'reference til batch'),
    ('private.reimport_name_completion_result', ARRAY['element_id'], 'elementnøgle fra bogens lag; intet person-id'),
    ('private.reimport_name_completion_result', ARRAY['source_record_id','source_persona_id'], 'reference til bogens lag'),
    ('private.reimport_name_completion_result', ARRAY['payload_sha256','result_sha256'], 'hash'),
    ('private.relation_classification_event', ARRAY['interpretation_key','seq','interpretation_version'], 'fortolkningsnøgle/rækkefølge'),
    ('private.relation_classification_event', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.relation_classification_event', ARRAY['classification'], 'kontrolleret værdi'),
    ('private.relation_classification_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.relation_reopen', ARRAY['interpretation_key'], 'fortolkningsnøgle'),
    ('private.relation_reopen', ARRAY['to_interpretation_id','from_interpretation_id','spouse_source_persona_id'], 'reference til bogens lag'),
    ('private.relation_reopen', ARRAY['spouse_identity_version'], 'versionstal'),
    ('private.relation_reopen', ARRAY['reopened_by','reopened_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_candidate', ARRAY['id'], 'egen nøgle (kandidat-uuid; S46 refererer den)'),
    ('private.source_persona_identity_candidate', ARRAY['run_id','source_persona_id'], 'reference til kandidatkørsel/bogens lag'),
    ('private.source_persona_identity_candidate', ARRAY['rank','tier'], 'rang/kontrolleret værdi'),
    ('private.source_persona_identity_candidate_run', ARRAY['id','run_seq'], 'egen nøgle'),
    ('private.source_persona_identity_candidate_run', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.source_persona_identity_candidate_run', ARRAY['generator_version'], 'teknik'),
    ('private.source_persona_identity_candidate_run', ARRAY['config'], 'generatorindstillinger (fx topK); kildeniveau, intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['input_spec'], 'input-spec (mode, persona-uuid''er fra bogens lag; identity_candidate_input); intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['config_sha256','input_sha256','candidates_sha256'], 'hash (bliver forældet, M2; slettegraf §3.5)'),
    ('private.source_persona_identity_candidate_run', ARRAY['persona_count','candidate_count'], 'tælling'),
    ('private.source_persona_identity_candidate_run', ARRAY['created_by','created_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_event', ARRAY['id'], 'egen nøgle (indholdsafledt af persona og version, Q7)'),
    ('private.source_persona_identity_event', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity_event', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.text_revision_reconciliation', ARRAY['id'], 'egen nøgle'),
    ('private.text_revision_reconciliation', ARRAY['old_interpretation_key','new_interpretation_key'], 'fortolkningsnøgle'),
    ('private.text_revision_reconciliation', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.text_revision_reconciliation', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)')
    ) u(tabel, kolonner, begrundelse)
    CROSS JOIN LATERAL unnest(u.kolonner) AS k(kolonne)
$purge_undtagelser$;

DROP FUNCTION public.red_ret_navneform_detalje(bigint,text);
ALTER TABLE public.place_navneform DROP COLUMN detalje_redaktion;

SET LOCAL search_path TO DEFAULT;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
