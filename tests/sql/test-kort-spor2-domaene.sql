\set ON_ERROR_STOP on

-- Kortets koordinater, spor 2 (Wikidata), task 1: stedernes koordinat-proveniens (place.koord_kilde, koord_sikkerhed,
-- wikidata_qid), stedtyper som kontrolleret vokabular (place_type), de fem CHECK'er på place, domænetriggeren
-- trg_place_domaene (vocab-koder + cykel i parent_id) og godssted-triggeren trg_estate_godssted (estate.godssted_id må
-- ikke pege på et sogn, herred, amt eller land). Spec docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md, afsnit A.
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske stednavne).

BEGIN;

-- Kør p_sql og forvent en fejl med SQLSTATE 23514 hvis p_kode er en CHECK-/trigger-kode: p_fragment skal indgå i
-- meddelelsen (trigger-koder) eller i constraintnavnet (CHECK).
CREATE FUNCTION pg_temp.afvist(p_navn text, p_sql text, p_fragment text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_con text;
BEGIN
  EXECUTE p_sql;
  RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn;
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT, v_con = CONSTRAINT_NAME;
  IF v_msg LIKE 'FEJL: % blev ikke afvist' THEN RAISE; END IF;
  IF v_state <> '23514' OR (coalesce(v_msg,'') NOT LIKE '%' || p_fragment || '%' AND coalesce(v_con,'') <> p_fragment) THEN
    RAISE EXCEPTION 'FEJL: % gav % / % (constraint %), ventede 23514 med %', p_navn, v_state, v_msg, v_con, p_fragment;
  END IF;
END
$f$;

-- Vokabularet findes (labels på dansk, ikke tomme).
DO $t$
BEGIN
  IF (SELECT count(*) FROM public.vocab WHERE scheme = 'place_type'
        AND code IN ('gods','kirke','bygning','gade','bydel','by','sogn','herred','amt','land','region','andet')
        AND coalesce(label,'') <> '') <> 12 THEN
    RAISE EXCEPTION 'FEJL: place_type mangler koder';
  END IF;
  IF (SELECT count(*) FROM public.vocab WHERE scheme = 'koord_kilde' AND code IN ('wikidata','redaktoer','tng','ukendt')) <> 4 THEN
    RAISE EXCEPTION 'FEJL: koord_kilde mangler koder';
  END IF;
  IF (SELECT count(*) FROM public.vocab WHERE scheme = 'koord_sikkerhed' AND code IN ('sikker','omtrentlig')) <> 2 THEN
    RAISE EXCEPTION 'FEJL: koord_sikkerhed mangler koder';
  END IF;
END
$t$;

-- CHECK'erne.
SELECT pg_temp.afvist('lat uden lon', $$INSERT INTO public.place(navn,type,lat,koord_kilde,koord_sikkerhed) VALUES ('t-a','by',55.5,'tng','sikker')$$, 'place_latlon_par');
SELECT pg_temp.afvist('lat/lon uden kilde', $$INSERT INTO public.place(navn,type,lat,lon) VALUES ('t-b','by',55.5,12.5)$$, 'place_koord_proveniens');
SELECT pg_temp.afvist('lat/lon uden sikkerhed', $$INSERT INTO public.place(navn,type,lat,lon,koord_kilde) VALUES ('t-b2','by',55.5,12.5,'tng')$$, 'place_koord_proveniens');
SELECT pg_temp.afvist('land med koordinat',
  $$INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed) VALUES ('t-c','land',55.5,12.5,'tng','sikker')$$, 'place_omraade_uden_koord');
SELECT pg_temp.afvist('region med koordinat',
  $$INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed) VALUES ('t-c2','region',55.5,12.5,'tng','sikker')$$, 'place_omraade_uden_koord');
SELECT pg_temp.afvist('QID Q0', $$INSERT INTO public.place(navn,type,wikidata_qid) VALUES ('t-f','by','Q0')$$, 'place_qid_form');
SELECT pg_temp.afvist('QID uden tal', $$INSERT INTO public.place(navn,type,wikidata_qid) VALUES ('t-f2','by','Qabc')$$, 'place_qid_form');
SELECT pg_temp.afvist('QID med foranstillet nul', $$INSERT INTO public.place(navn,type,wikidata_qid) VALUES ('t-f3','by','Q012')$$, 'place_qid_form');

-- Domænetriggeren: vocab-koder.
SELECT pg_temp.afvist('type slot', $$INSERT INTO public.place(navn,type) VALUES ('t-d','slot')$$, 'PLACE_TYPE_UKENDT');
SELECT pg_temp.afvist('koord_kilde osm',
  $$INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed) VALUES ('t-e','by',55.5,12.5,'osm','sikker')$$, 'KOORD_KILDE_UKENDT');
SELECT pg_temp.afvist('koord_sikkerhed ca',
  $$INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed) VALUES ('t-e2','by',55.5,12.5,'tng','ca')$$, 'KOORD_SIKKERHED_UKENDT');

-- parent_id = id (CHECK) og cyklus (trigger).
DO $t$
DECLARE v_a bigint; v_b bigint; v_c bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('t-pa','sogn') RETURNING id INTO v_a;
  -- Triggeren (BEFORE) fanger egen-forælder som cyklus før CHECK'en; CHECK'en place_ikke_egen_foraelder er rygraden under.
  PERFORM pg_temp.afvist('parent_id = id', format('UPDATE public.place SET parent_id = id WHERE id = %s', v_a), 'PLACE_PARENT_CYKEL');
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.place'::regclass AND conname = 'place_ikke_egen_foraelder') THEN
    RAISE EXCEPTION 'FEJL: place_ikke_egen_foraelder mangler';
  END IF;
  -- CHECK'en for alvor: uden triggeren afvises parent_id = id af CHECK'en selv.
  ALTER TABLE public.place DISABLE TRIGGER trg_place_domaene;
  PERFORM pg_temp.afvist('CHECK parent_id = id', format('UPDATE public.place SET parent_id = id WHERE id = %s', v_a), 'place_ikke_egen_foraelder');
  ALTER TABLE public.place ENABLE TRIGGER trg_place_domaene;
  -- INSERT med cykel: forælderen er rækkens eget (eksplicitte) nye id.
  PERFORM pg_temp.afvist('INSERT-cykel', $q$INSERT INTO public.place(id,navn,parent_id) VALUES (900001,'t-cyk',900001)$q$, 'PLACE_PARENT_CYKEL');
  INSERT INTO public.place(navn,type,parent_id) VALUES ('t-pb','by',v_a) RETURNING id INTO v_b;
  INSERT INTO public.place(navn,type,parent_id) VALUES ('t-pc','bydel',v_b) RETURNING id INTO v_c;
  PERFORM pg_temp.afvist('A->B->A', format('UPDATE public.place SET parent_id = %s WHERE id = %s', v_b, v_a), 'PLACE_PARENT_CYKEL');
  PERFORM pg_temp.afvist('A->B->C->A', format('UPDATE public.place SET parent_id = %s WHERE id = %s', v_c, v_a), 'PLACE_PARENT_CYKEL');
  -- Et gyldigt skifte af forælder passerer.
  UPDATE public.place SET parent_id = v_a WHERE id = v_c;
END
$t$;

-- Godssted: sogn/herred/amt/land afvises, alt andet passerer.
DO $t$
DECLARE v_sogn bigint; v_herred bigint; v_gods bigint; v_est bigint; v_amt bigint; v_land bigint; v_reg bigint; v_by bigint; v_nul bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('t-sogn','sogn') RETURNING id INTO v_sogn;
  INSERT INTO public.place(navn,type) VALUES ('t-herred','herred') RETURNING id INTO v_herred;
  INSERT INTO public.place(navn,type) VALUES ('t-gods','gods') RETURNING id INTO v_gods;
  INSERT INTO public.estate(navn) VALUES ('t-estate') RETURNING id INTO v_est;
  PERFORM pg_temp.afvist('godssted sogn', format('UPDATE public.estate SET godssted_id = %s WHERE id = %s', v_sogn, v_est), 'ESTATE_GODSSTED_ART');
  PERFORM pg_temp.afvist('godssted herred', format('UPDATE public.estate SET godssted_id = %s WHERE id = %s', v_herred, v_est), 'ESTATE_GODSSTED_ART');
  PERFORM pg_temp.afvist('godssted ved INSERT', format('INSERT INTO public.estate(navn,godssted_id) VALUES (''t-e2'',%s)', v_sogn), 'ESTATE_GODSSTED_ART');
  UPDATE public.estate SET godssted_id = v_gods WHERE id = v_est;
  IF (SELECT godssted_id FROM public.estate WHERE id = v_est) <> v_gods THEN RAISE EXCEPTION 'FEJL: godssted ikke sat'; END IF;
  UPDATE public.estate SET godssted_id = NULL WHERE id = v_est;
  -- amt og land afvises; region, by og NULL-type accepteres.
  INSERT INTO public.place(navn,type) VALUES ('t-amt','amt') RETURNING id INTO v_amt;
  INSERT INTO public.place(navn,type) VALUES ('t-land2','land') RETURNING id INTO v_land;
  PERFORM pg_temp.afvist('godssted amt', format('UPDATE public.estate SET godssted_id = %s WHERE id = %s', v_amt, v_est), 'ESTATE_GODSSTED_ART');
  PERFORM pg_temp.afvist('godssted land', format('UPDATE public.estate SET godssted_id = %s WHERE id = %s', v_land, v_est), 'ESTATE_GODSSTED_ART');
  INSERT INTO public.place(navn,type) VALUES ('t-region','region') RETURNING id INTO v_reg;
  INSERT INTO public.place(navn,type) VALUES ('t-by','by') RETURNING id INTO v_by;
  INSERT INTO public.place(navn) VALUES ('t-nultype') RETURNING id INTO v_nul;
  UPDATE public.estate SET godssted_id = v_reg WHERE id = v_est;
  UPDATE public.estate SET godssted_id = v_by WHERE id = v_est;
  UPDATE public.estate SET godssted_id = v_nul WHERE id = v_est;
  -- Omvendt retning: et sted, et gods peger på, kan ikke blive sogn/herred/amt/land (kun ved UPDATE af type) ...
  PERFORM pg_temp.afvist('type -> sogn på godssted', format('UPDATE public.place SET type = ''sogn'' WHERE id = %s', v_nul), 'ESTATE_GODSSTED_ART');
  PERFORM pg_temp.afvist('type -> land på godssted', format('UPDATE public.place SET type = ''land'' WHERE id = %s', v_nul), 'ESTATE_GODSSTED_ART');
  -- ... men et sted uden gods kan, og andre typeskift på et godssted passerer.
  UPDATE public.place SET type = 'herred' WHERE id = v_gods;
  UPDATE public.place SET type = 'bygning' WHERE id = v_nul;
  UPDATE public.estate SET godssted_id = NULL WHERE id = v_est;
END
$t$;

-- Gyldig række accepteres, og kolonnerne er gemt.
DO $t$
DECLARE v_id bigint;
BEGIN
  INSERT INTO public.place(navn,type,lat,lon,koord_kilde,koord_sikkerhed,wikidata_qid)
    VALUES ('t-gyldig','gods',55.5,12.5,'wikidata','sikker','Q123') RETURNING id INTO v_id;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_id AND koord_kilde = 'wikidata' AND koord_sikkerhed = 'sikker'
                    AND wikidata_qid = 'Q123' AND lat = 55.5 AND lon = 12.5) THEN
    RAISE EXCEPTION 'FEJL: gyldig række ikke gemt';
  END IF;
  -- Område uden koordinat med type land er fint; NULL-type og NULL-koder er tilladt.
  INSERT INTO public.place(navn,type) VALUES ('t-land','land');
  INSERT INTO public.place(navn) VALUES ('t-uden-type');
END
$t$;

-- Kernens rettigheder: triggerfunktionerne er ikke klientkaldbare.
DO $t$
BEGIN
  IF has_function_privilege('anon', 'private.validate_place_domaene()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.validate_place_domaene()', 'EXECUTE')
     OR has_function_privilege('anon', 'private.validate_estate_godssted()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.validate_estate_godssted()', 'EXECUTE') THEN
    RAISE EXCEPTION 'FEJL: triggerfunktionerne er klientkaldbare';
  END IF;
  IF to_regclass('public.estate_godssted_id_idx') IS NULL THEN
    RAISE EXCEPTION 'FEJL: estate_godssted_id_idx mangler';
  END IF;
END
$t$;

ROLLBACK;
\echo 'OK test-kort-spor2-domaene'
