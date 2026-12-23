\set ON_ERROR_STOP on
SET search_path = public, extensions;

-- Redaktion etape 2 (#552): redaktionens egne embeder (person → organisation) med kilde: red_tilfoej_embede, og fjernelsen med
-- red_slet_relation, som kun rammer redaktionens egne. Kør fra repo-roden på en base bygget af schema.sql, db-migrations.sql og
-- db-rls.sql, med dblink i extensions. Første del rulles tilbage; samtidighedsdelen til sidst committer sine rækker gennem en
-- tredje forbindelse og fjerner dem igen, også ved fejl. Opdigtede data. Kun lokalt/CI.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som p_kalder (rolle OG uid) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.em_som(p_kalder text, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs text;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', CASE p_kalder WHEN 'gaest' THEN ''
    WHEN 'uden_profil' THEN '11000000-0000-0000-0000-00000000ca01'
    WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02'
    WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END, true);
  EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs::bigint;
END
$f$;

-- Kald p_expr (et udtryk, der giver et tal) som redaktør.
CREATE FUNCTION pg_temp.em_kald(p_expr text, OUT id bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  cs := pg_temp.em_som('redaktion', format('SELECT set_config(%L, (%s)::text, true)', 'em.id', p_expr));
  id := nullif(current_setting('em.id'), '')::bigint;
END
$f$;

-- Kaldet af red_tilfoej_embede som tekst, med person, organisation og kilde fra testens fixturer som standard.
CREATE FUNCTION pg_temp.em_udtryk(p_rolle text, p_periode text DEFAULT NULL, p_naevnt boolean DEFAULT false, p_kilde bigint DEFAULT -57941,
  p_side text DEFAULT NULL, p_citat text DEFAULT 'Eksempelcitat', p_person bigint DEFAULT -57901, p_org bigint DEFAULT -57921)
RETURNS text LANGUAGE sql AS $f$
  SELECT format('public.red_tilfoej_embede(%L::bigint, %L::bigint, %L, %L, %L::boolean, %L::bigint, %L, %L)',
                p_person, p_org, p_rolle, p_periode, p_naevnt, p_kilde, p_side, p_citat);
$f$;

CREATE FUNCTION pg_temp.em_lig(p_fik text, p_forventet text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_fik IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'EMBEDER %: fik »%«, forventede »%«', p_hvad, coalesce(p_fik, '<NULL>'), coalesce(p_forventet, '<NULL>');
  END IF;
END
$f$;

-- Kræv SQLSTATE og en tekst forrest i fejlen; hverken ændringssæt eller relation må stå tilbage.
CREATE FUNCTION pg_temp.em_afvist(p_kalder text, p_expr text, p_state text, p_kode text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_cs bigint; v_rel bigint;
BEGIN
  SELECT count(*) INTO v_cs FROM public.change_set;
  SELECT count(*) INTO v_rel FROM public.relation;
  BEGIN
    PERFORM pg_temp.em_som(p_kalder, 'SELECT ' || p_expr);
    -- Et ændringssæt, der åbnes før fejlen, rulles tilbage med den; her fanges kun et kald, der lykkes.
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'EMBEDER %: som % ventede % %, fik % %', p_hvad, p_kalder, p_state, p_kode, v_state, v_msg;
  END IF;
  PERFORM pg_temp.em_lig((SELECT count(*)::text FROM public.change_set), v_cs::text, p_hvad || ' (ændringssæt efter afvisning)');
  PERFORM pg_temp.em_lig((SELECT count(*)::text FROM public.relation), v_rel::text, p_hvad || ' (relationer efter afvisning)');
END
$f$;

-- relation/påstande/konklusioner/citationer på forholdet.
CREATE FUNCTION pg_temp.em_evidens(p_rel bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT format('%s/%s/%s/%s',
    (SELECT count(*) FROM public.relation WHERE id = p_rel),
    (SELECT count(*) FROM public.assertion WHERE target_type = 'relation' AND target_id = p_rel),
    (SELECT count(*) FROM public.conclusion WHERE target_type = 'relation' AND target_id = p_rel),
    (SELECT count(*) FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
      WHERE a.target_type = 'relation' AND a.target_id = p_rel));
$f$;

-- Alle rækkers indhold på forholdet, så en fortrydelse kan sammenlignes ord for ord.
CREATE FUNCTION pg_temp.em_billede(p_rel bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT concat_ws(' | ', (SELECT to_jsonb(r)::text FROM public.relation r WHERE r.id = p_rel),
    (SELECT string_agg(to_jsonb(a)::text, ',' ORDER BY a.id) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = p_rel),
    (SELECT to_jsonb(k)::text FROM public.conclusion k WHERE k.target_type = 'relation' AND k.target_id = p_rel),
    (SELECT string_agg(to_jsonb(c)::text, ',' ORDER BY c.id) FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id
      WHERE a.target_type = 'relation' AND a.target_id = p_rel));
$f$;

INSERT INTO public.source(id, slags, titel, udgave, aar, sidekort) VALUES
  (-57941, 'DAA-udgave', 'Eksempelårbog', 'Eksempelårbog 1700', 1700, '[{"pdf_fra":40,"pdf_til":60,"trykt_fra":12}]'),
  (-57942, 'bog', 'Eksempelbog', NULL, NULL, NULL);
INSERT INTO public.person(id, levende) VALUES (-57901, false), (-57902, false);
INSERT INTO public.organisation(id, navn, slags) VALUES (-57921, 'Eksempelregimentet', 'regiment'), (-57922, 'Eksempelhoffet', 'hof');
INSERT INTO public.estate(id, navn, slags) VALUES (-57931, 'Eksempelgård', 'gård'), (-57932, 'Eksempelholm', 'gård');

-- ---------- tilfoej_skriver_alt og summary_uden_rolle ----------
DO $tilfoej$
DECLARE k record; r record;
BEGIN
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('  Oberst ', ' 1708-1712 ', false, -57941, ' 12 ', '  Oberst ved Eksempelregimentet 1708-12  '));
  IF k.id IS NULL OR k.cs IS NULL THEN RAISE EXCEPTION 'EMBEDER tilfoej_skriver_alt: intet id eller intet ændringssæt'; END IF;
  PERFORM pg_temp.em_lig(pg_temp.em_evidens(k.id), '1/1/1/1', 'tilfoej_skriver_alt (rækker)');
  SELECT * INTO r FROM public.relation WHERE id = k.id;
  PERFORM pg_temp.em_lig(concat_ws('/', r.subjekt_type, r.subjekt_id, r.objekt_type, r.objekt_id, r.rolle, r.periode_raw, coalesce(r.period_type, 'ingen'),
    coalesce(r.start_min::text, 'ingen'), coalesce(r.ejerperiode_type, 'ingen')),
    'person/-57901/organisation/-57921/Oberst/1708-1712/ingen/ingen/ingen', 'tilfoej_skriver_alt (relationen)');
  SELECT * INTO r FROM public.assertion WHERE target_type = 'relation' AND target_id = k.id;
  PERFORM pg_temp.em_lig(concat_ws('/', r.vaerdi_tekst, r.date_raw, r.uforanderlig, coalesce(r.date_qualifier, 'ingen')), 'Oberst/1708-1712/t/ingen', 'tilfoej_skriver_alt (påstanden)');
  SELECT c.* INTO r FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id WHERE a.target_type = 'relation' AND a.target_id = k.id;
  PERFORM pg_temp.em_lig(concat_ws('/', r.source_id, r.side, r.kvalitet, r.citat_tekst), '-57941/40/primær/Oberst ved Eksempelregimentet 1708-12', 'tilfoej_skriver_alt (citationen)');
  SELECT c.*, a.target_id AS valgt_for INTO r FROM public.conclusion c JOIN public.assertion a ON a.id = c.valgt_assertion_id WHERE c.target_type = 'relation' AND c.target_id = k.id;
  PERFORM pg_temp.em_lig(concat_ws('/', r.status, r.blaastemplet_af, r.blaastemplet_naar = current_date, r.valgt_for = k.id), 'afklaret/Redaktør (embede)/t/t', 'tilfoej_skriver_alt (konklusionen)');
  PERFORM pg_temp.em_lig((SELECT string_agg(ce.tabel || ':' || ce.op, ' ' ORDER BY ce.tabel) FROM public.change_event ce WHERE ce.change_set_id = k.cs),
    'assertion:INSERT citation:INSERT conclusion:INSERT relation:INSERT', 'tilfoej_skriver_alt (hændelserne)');
  PERFORM pg_temp.em_lig(private.historik_handling(k.cs), 'red_tilfoej_embede', 'tilfoej_skriver_alt (handlingen)');
  PERFORM pg_temp.em_lig(private.relation_oprindelse(k.id), 'redaktion', 'tilfoej_skriver_alt (oprindelsen)');
  SELECT * INTO r FROM public.change_set WHERE id = k.cs;
  PERFORM pg_temp.em_lig(concat_ws('/', r.operation, r.subjekt_type, r.subjekt_id, r.summary),
    'red_tilfoej_embede/person/-57901/Tilføjede embede: person -57901 → organisation -57921', 'summary_uden_rolle');
  -- En anden bog end en DAA-udgave er altid sekundær.
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Oberst', '1720', false, -57942));
  PERFORM pg_temp.em_lig((SELECT c.kvalitet FROM public.citation c JOIN public.assertion a ON a.id = c.assertion_id WHERE a.target_type = 'relation' AND a.target_id = k.id),
    'sekundær', 'tilfoej_skriver_alt (anden bog)');
END
$tilfoej$;

-- ---------- naevnt_som_begge_steder og periode_tom_ok ----------
DO $naevnt$
DECLARE k record; k2 record;
BEGIN
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Kaptajn', '1701', true));
  PERFORM pg_temp.em_lig((SELECT concat_ws('/', r.period_type, a.date_qualifier) FROM public.relation r JOIN public.assertion a ON a.target_type = 'relation' AND a.target_id = r.id WHERE r.id = k.id),
    'floruit/floruit', 'naevnt_som_begge_steder');
  -- period_type skrives med det samme, ikke i en senere rettelse.
  PERFORM pg_temp.em_lig((SELECT string_agg(ce.op || ':' || coalesce(ce.efter->>'period_type', 'ingen'), ' ') FROM public.change_event ce WHERE ce.change_set_id = k.cs AND ce.tabel = 'relation'),
    'INSERT:floruit', 'naevnt_som_begge_steder (samme indsættelse)');
  -- Samme embede uden »nævnt som« er et andet udsagn; NULL er det samme som nej.
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Kaptajn', '1701', NULL));
  IF k2.id = k.id OR k2.cs IS NULL THEN RAISE EXCEPTION 'EMBEDER naevnt_som_begge_steder: forskellen på »nævnt som« blev overset'; END IF;
  PERFORM pg_temp.em_lig((SELECT concat_ws('/', coalesce(r.period_type, 'ingen'), coalesce(a.date_qualifier, 'ingen')) FROM public.relation r JOIN public.assertion a ON a.target_type = 'relation' AND a.target_id = r.id WHERE r.id = k2.id),
    'ingen/ingen', 'naevnt_som_begge_steder (NULL)');
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Kaptajn', '1701', false));
  PERFORM pg_temp.em_lig(concat_ws('/', k.id = k2.id, k.cs IS NULL), 't/t', 'naevnt_som_begge_steder (falsk er NULL)');

  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Kammerjunker', '   '));
  PERFORM pg_temp.em_lig((SELECT concat_ws('/', r.periode_raw IS NULL, a.date_raw IS NULL) FROM public.relation r JOIN public.assertion a ON a.target_type = 'relation' AND a.target_id = r.id WHERE r.id = k.id),
    't/t', 'periode_tom_ok');
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Kammerjunker', NULL));
  PERFORM pg_temp.em_lig(concat_ws('/', k2.id = k.id, k2.cs IS NULL), 't/t', 'periode_tom_ok (tom er NULL)');
END
$naevnt$;

-- ---------- gentaget_kald_samme_id og anden_kilde_ny_relation ----------
DO $gentaget$
DECLARE k record; k2 record; v_foer bigint; v_o bigint; a_o bigint;
BEGIN
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Major', '1713-1715', true, -57941, '12', 'Major'));
  SELECT count(*) INTO v_foer FROM public.change_set;
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk(' Major ', ' 1713-1715', true, -57941, NULL, 'Major, andet uddrag'));
  PERFORM pg_temp.em_lig(concat_ws('/', k2.id = k.id, k2.cs IS NULL, (SELECT count(*) FROM public.change_set) = v_foer, pg_temp.em_evidens(k.id)), 't/t/t/1/1/1/1', 'gentaget_kald_samme_id');
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Major', '1713-1715', true, -57942));
  PERFORM pg_temp.em_lig(concat_ws('/', k2.id <> k.id, k2.cs IS NOT NULL), 't/t', 'anden_kilde_ny_relation');
  -- Hvert af de øvrige led skiller: rolle, periode, person og organisation.
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('major', '1713-1715', true));
  PERFORM pg_temp.em_lig((k2.id <> k.id)::text, 'true', 'gentaget_kald_samme_id (anden rolle)');
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Major', '1713', true));
  PERFORM pg_temp.em_lig((k2.id <> k.id)::text, 'true', 'gentaget_kald_samme_id (anden periode)');
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Major', '1713-1715', true, p_person => -57902));
  PERFORM pg_temp.em_lig((k2.id <> k.id)::text, 'true', 'gentaget_kald_samme_id (anden person)');
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Major', '1713-1715', true, p_org => -57922));
  PERFORM pg_temp.em_lig((k2.id <> k.id)::text, 'true', 'gentaget_kald_samme_id (anden organisation)');
  -- Bogens embede med en anden periodetype er ikke »nævnt som« og genkendes som det samme.
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw, period_type)
    VALUES ('person', -57901, 'organisation', -57922, 'Hofmarskal', '1730-', 'open_end') RETURNING id INTO v_o;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', v_o, 'Hofmarskal') RETURNING id INTO a_o;
  INSERT INTO public.citation(assertion_id, source_id) VALUES (a_o, -57941);
  SELECT * INTO k2 FROM pg_temp.em_kald(pg_temp.em_udtryk('Hofmarskal', '1730-', false, p_org => -57922));
  PERFORM pg_temp.em_lig(concat_ws('/', k2.id = v_o, k2.cs IS NULL), 't/t', 'gentaget_kald_samme_id (bogens, anden periodetype)');
END
$gentaget$;

-- ---------- fejlkoderne, reserveret_rolle_afvises, periode_saa_afvises ----------
DO $afvist$
DECLARE v text;
BEGIN
  FOREACH v IN ARRAY ARRAY[NULL, '', '   '] LOOP
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk(v), '22023', 'EMBEDE_ROLLE', format('rolle_tom (%L)', v));
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_citat => v), '22023', 'EMBEDE_CITAT_TOMT', format('citat_tomt (%L)', v));
  END LOOP;
  FOREACH v IN ARRAY ARRAY['afbildet', 'samme_som', 'ikke_samme_som', 'hører_under', 'sammenlagt_i', 'gren_af', 'henviser_til', 'fejlpost_af', 'Afbildet', ' AFBILDET '] LOOP
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk(v), '22023', 'EMBEDE_ROLLE', format('reserveret_rolle_afvises (%s)', v));
  END LOOP;
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', 's.å.'), '22023', 'EMBEDE_PERIODE', 'periode_saa_afvises');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', '1745-1712'), '22023', 'EMBEDE_PERIODE', 'periode_omvendt');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_kilde => NULL), '22023', 'KILDE_UKENDT', 'kilde_mangler');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_kilde => NULL, p_side => '12'), '22023', 'KILDE_UKENDT', 'kilde_mangler (med side)');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_kilde => -57999), '22023', 'KILDE_UKENDT', 'kilde_ukendt');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_side => '999'), '22023', 'KILDE_SIDE_UDEN_FOR_SIDEKORT', 'side_uden_for_sidekort');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_org => -57999), 'P0002', 'ORGANISATION_FINDES_IKKE', 'organisation_ukendt');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_org => NULL), 'P0002', 'ORGANISATION_FINDES_IKKE', 'organisation_mangler');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_person => -57999), 'P0002', 'PERSON_FINDES_IKKE', 'person_ukendt');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_udtryk('Oberst', p_person => NULL), 'P0002', 'PERSON_FINDES_IKKE', 'person_mangler');
  -- Et embedes navn må gerne rumme et af systemets ord.
  IF (SELECT k.id FROM pg_temp.em_kald(pg_temp.em_udtryk('afbildet kansler')) k) IS NULL THEN RAISE EXCEPTION 'EMBEDER reserveret_rolle_afvises: »afbildet kansler« blev afvist'; END IF;
END
$afvist$;

-- ---------- kun_redaktion ----------
DO $kun_redaktion$
BEGIN
  PERFORM pg_temp.em_afvist('gaest', pg_temp.em_udtryk('Oberst'), '42501', NULL, 'kun_redaktion');
  PERFORM pg_temp.em_afvist('uden_profil', pg_temp.em_udtryk('Oberst'), 'P0001', 'Kun redaktion', 'kun_redaktion');
  PERFORM pg_temp.em_afvist('medlem', pg_temp.em_udtryk('Oberst'), 'P0001', 'Kun redaktion', 'kun_redaktion');
END
$kun_redaktion$;

-- ---------- eget_kan_fjernes, fortryd_fjern og fortryd_tilfoej ----------
DO $fjern$
DECLARE k record; v_slet bigint; v_foer text; v_ass bigint;
BEGIN
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Generalmajor', '1740-1745', true, -57941, '12'));
  v_foer := pg_temp.em_billede(k.id);
  v_slet := pg_temp.em_som('redaktion', format('SELECT public.red_slet_relation(%s)', k.id));
  PERFORM pg_temp.em_lig(concat_ws(' ', v_slet IS NOT NULL, pg_temp.em_evidens(k.id)), 't 0/0/0/0', 'eget_kan_fjernes');
  PERFORM pg_temp.em_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_slet, 'divergenser'));
  PERFORM pg_temp.em_lig(current_setting('em.id'), '0', 'fortryd_fjern (divergenser)');
  PERFORM pg_temp.em_lig(pg_temp.em_billede(k.id), v_foer, 'fortryd_fjern');
  -- Det genskabte er stadig redaktionens og kan fjernes igen.
  PERFORM pg_temp.em_lig(private.relation_oprindelse(k.id), 'redaktion', 'fortryd_fjern (oprindelsen)');
  PERFORM pg_temp.em_som('redaktion', format('SELECT public.red_slet_relation(%s)', k.id));
  PERFORM pg_temp.em_lig(pg_temp.em_evidens(k.id), '0/0/0/0', 'fortryd_fjern (fjernet igen)');

  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Generalløjtnant', '1746'));
  SELECT a.id INTO STRICT v_ass FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = k.id;
  PERFORM pg_temp.em_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', k.cs, 'divergenser'));
  PERFORM pg_temp.em_lig(concat_ws(' ', current_setting('em.id'), pg_temp.em_evidens(k.id), (SELECT count(*) FROM public.citation WHERE assertion_id = v_ass)), '0 0/0/0/0 0', 'fortryd_tilfoej');
END
$fjern$;

-- ---------- bogens_kan_ikke_fjernes ----------
DO $bogens$
DECLARE r bigint; a bigint; k record;
BEGIN
  -- Som importen skriver det: uden ændringssæt, også selv om stemplet er redaktionens.
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -57901, 'organisation', -57922, 'Kammerherre') RETURNING id INTO r;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'Kammerherre') RETURNING id INTO a;
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af) VALUES ('relation', r, a, 'afklaret', 'Redaktør (embede)');
  INSERT INTO public.citation(assertion_id, source_id, kvalitet) VALUES (a, -57941, 'primær');
  PERFORM pg_temp.em_lig(private.relation_oprindelse(r), 'bog', 'bogens_kan_ikke_fjernes (oprindelsen)');
  PERFORM pg_temp.em_afvist('redaktion', format('public.red_slet_relation(%s)', r), '23514', 'RELATION_BOGENS_UDSAGN', 'bogens_kan_ikke_fjernes');
  PERFORM pg_temp.em_lig(pg_temp.em_evidens(r), '1/1/1/1', 'bogens_kan_ikke_fjernes (evidensen)');
  -- Kommer der senere en importeret påstand på redaktionens embede, er det også bogens.
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Overkammerherre'));
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', k.id, 'Overkammerherre');
  PERFORM pg_temp.em_afvist('redaktion', format('public.red_slet_relation(%s)', k.id), '23514', 'RELATION_BOGENS_UDSAGN', 'bogens_kan_ikke_fjernes (senere påstand)');
END
$bogens$;

-- ---------- forkert_stempel_er_bogens og ejerforhold_uaendret ----------
-- Relation, påstand og konklusion i et sæt, som den ene funktion åbnede. Kun stemplet skiller de to rækker i hvert sæt.
DO $stempel$
DECLARE v record; v_cs bigint; r bigint; a bigint; v_nr int := 0; k record; v_org bigint;
BEGIN
  FOR v IN SELECT * FROM (VALUES
      ('red_tilfoej_embede', 'Redaktør (embede)', 'redaktion'), ('red_tilfoej_embede', 'Redaktør (ejerforhold)', 'bog'),
      ('red_tilfoej_ejerforhold', 'Redaktør (ejerforhold)', 'redaktion'), ('red_tilfoej_ejerforhold', 'Redaktør (embede)', 'bog')) x(operation, stempel, forventet) LOOP
    v_nr := v_nr + 1;
    PERFORM set_config('app.change_set_id', '', true);
    v_cs := public.begin_change_set(v.operation, 'Eksempel: genbrugt sæt');
    INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -57902, 'organisation', -57922, 'Eksempelrolle ' || v_nr) RETURNING id INTO r;
    INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'Eksempelrolle ' || v_nr) RETURNING id INTO a;
    INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af) VALUES ('relation', r, a, 'afklaret', v.stempel);
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM pg_temp.em_lig((SELECT count(*)::text FROM public.change_event ce WHERE ce.change_set_id = v_cs AND ce.op = 'INSERT'), '3', 'forkert_stempel_er_bogens (forudsætning)');
    PERFORM pg_temp.em_lig(private.relation_oprindelse(r), v.forventet, format('forkert_stempel_er_bogens (%s med %s)', v.operation, v.stempel));
    IF v.forventet = 'bog' THEN
      PERFORM pg_temp.em_afvist('redaktion', format('public.red_slet_relation(%s)', r), '23514', 'RELATION_BOGENS_UDSAGN', format('forkert_stempel_er_bogens (%s)', v.operation));
    END IF;
  END LOOP;

  -- Ejerforhold svarer som før, også når de spørges sammen med embeder.
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Ritmester', '1750'));
  v_org := k.id;
  SELECT * INTO k FROM pg_temp.em_kald('public.red_tilfoej_ejerforhold(-57901, -57931, ''ejer'', ''1700-1710'', -57941, ''12'', ''Eksempelgård, købt 1700'')');
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -57901, 'estate', -57932, 'ejer') RETURNING id INTO r;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'ejer');
  PERFORM pg_temp.em_lig((SELECT string_agg(CASE o.relation_id WHEN v_org THEN 'embede' WHEN k.id THEN 'eget gods' WHEN r THEN 'bogens gods' ELSE 'ukendt' END || '=' || o.oprindelse, ' ' ORDER BY o.oprindelse, o.relation_id = v_org)
      FROM private.relationers_oprindelse(ARRAY[v_org, k.id, r, -57999]) o),
    'bogens gods=bog ukendt=ingen eget gods=redaktion embede=redaktion', 'ejerforhold_uaendret');
  PERFORM pg_temp.em_afvist('redaktion', format('public.red_slet_relation(%s)', r), '23514', 'RELATION_BOGENS_UDSAGN', 'ejerforhold_uaendret (bogens)');
  PERFORM pg_temp.em_som('redaktion', format('SELECT public.red_slet_relation(%s)', k.id));
  PERFORM pg_temp.em_lig(pg_temp.em_evidens(k.id), '0/0/0/0', 'ejerforhold_uaendret (eget fjernes)');
END
$stempel$;

ROLLBACK;

-- ---------- to_samtidige_kald (dblink): B venter på A og får A's embede; ét sæt og én relation ----------
-- Barrieren er adfærd: B skal stå i pg_blocking_pids bag A. lock_timeout gør en hængning til en fejl.
CREATE FUNCTION pg_temp.ems_conn() RETURNS text LANGUAGE sql AS $f$
  SELECT format('dbname=%s port=%s host=%s', current_database(), current_setting('port'), split_part(current_setting('unix_socket_directories'), ',', 1));
$f$;

-- Kører uden triggere (replica), så uforanderlige påstande og ændringssæt kan fjernes.
CREATE FUNCTION pg_temp.ems_ryd_sql() RETURNS text LANGUAGE sql AS $f$ SELECT $r$
DO $ryd$
BEGIN
  PERFORM set_config('session_replication_role', 'replica', true);
  CREATE TEMP TABLE ems_rel ON COMMIT DROP AS SELECT id FROM public.relation WHERE subjekt_type = 'person' AND subjekt_id = -57991;
  CREATE TEMP TABLE ems_ass ON COMMIT DROP AS SELECT id FROM public.assertion WHERE target_type = 'relation' AND target_id IN (SELECT id FROM ems_rel);
  CREATE TEMP TABLE ems_cs ON COMMIT DROP AS SELECT id FROM public.change_set WHERE actor_id = '00000000-0000-0000-0000-000000579901';
  DELETE FROM public.change_event WHERE change_set_id IN (SELECT id FROM ems_cs);
  DELETE FROM public.change_set WHERE id IN (SELECT id FROM ems_cs);
  DELETE FROM public.citation WHERE assertion_id IN (SELECT id FROM ems_ass);
  DELETE FROM public.conclusion WHERE target_type = 'relation' AND target_id IN (SELECT id FROM ems_rel);
  DELETE FROM public.assertion WHERE id IN (SELECT id FROM ems_ass);
  DELETE FROM public.relation WHERE id IN (SELECT id FROM ems_rel);
  DELETE FROM public.organisation WHERE id = -57991;
  DELETE FROM public.person WHERE id = -57991;
  DELETE FROM public.source WHERE id = -57991;
  DELETE FROM public.profiles WHERE id = '00000000-0000-0000-0000-000000579901';
  DELETE FROM auth.users WHERE id = '00000000-0000-0000-0000-000000579901';
END $ryd$
$r$ $f$;

DO $ems$
DECLARE
  v_uid text := '00000000-0000-0000-0000-000000579901';
  v_kald text := 'SELECT public.red_tilfoej_embede(-57991, -57991, ''Oberst'', ''1700'', false, -57991, NULL, ''Oberst 1700'')';
  pa int; pb int; ra bigint; rb bigint; c text; v_fejl text; v_ventede boolean := false; v_antal text;
BEGIN
  BEGIN
    PERFORM dblink_connect('ems_setup', pg_temp.ems_conn());
    PERFORM dblink_exec('ems_setup', pg_temp.ems_ryd_sql());
    PERFORM dblink_exec('ems_setup', format($s$
      INSERT INTO auth.users(id, email) VALUES (%1$L, 'ems@eksempel.invalid');
      INSERT INTO public.profiles(id, rolle, email) VALUES (%1$L, 'redaktion', 'ems@eksempel.invalid');
      INSERT INTO public.source(id, slags, titel) VALUES (-57991, 'bog', 'Eksempelkilden (samtidighed)');
      INSERT INTO public.person(id, levende) VALUES (-57991, false);
      INSERT INTO public.organisation(id, navn, slags) VALUES (-57991, 'Eksempelregimentet (samtidighed)', 'regiment');
    $s$, v_uid));
    FOREACH c IN ARRAY ARRAY['ems_a', 'ems_b'] LOOP
      PERFORM dblink_connect(c, pg_temp.ems_conn());
      PERFORM * FROM dblink(c, format('SELECT set_config(''request.jwt.claim.sub'', %L, false)', v_uid)) AS t(v text);
      PERFORM dblink_exec(c, 'BEGIN');
      PERFORM dblink_exec(c, 'SET LOCAL lock_timeout = ''5s''');
      PERFORM dblink_exec(c, 'SET LOCAL ROLE authenticated');
    END LOOP;
    SELECT pid INTO pa FROM dblink('ems_a', 'SELECT pg_backend_pid()') AS t(pid int);
    SELECT pid INTO pb FROM dblink('ems_b', 'SELECT pg_backend_pid()') AS t(pid int);
    SELECT x INTO ra FROM dblink('ems_a', v_kald) AS t(x bigint);
    PERFORM dblink_send_query('ems_b', v_kald);
    -- Højst 5 s.
    FOR i IN 1..250 LOOP
      v_ventede := pa = ANY (pg_blocking_pids(pb));
      EXIT WHEN v_ventede OR dblink_is_busy('ems_b') = 0;
      PERFORM pg_sleep(0.02);
    END LOOP;
    PERFORM dblink_exec('ems_a', 'COMMIT');
    SELECT x INTO rb FROM dblink_get_result('ems_b') AS t(x bigint);
    PERFORM * FROM dblink_get_result('ems_b') AS t(x bigint);
    PERFORM dblink_exec('ems_b', 'COMMIT');
    SELECT concat_ws('/', (SELECT count(*) FROM public.relation WHERE subjekt_type = 'person' AND subjekt_id = -57991),
                          (SELECT count(*) FROM public.change_set WHERE actor_id = v_uid::uuid)) INTO v_antal;
    IF NOT v_ventede OR ra IS NULL OR rb IS DISTINCT FROM ra OR v_antal <> '1/1' THEN
      RAISE EXCEPTION 'EMBEDER to_samtidige_kald: B ventede: %, A fik %, B fik %, relationer/ændringssæt %', v_ventede, ra, rb, v_antal;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_fejl := SQLERRM;
  END;
  FOREACH c IN ARRAY ARRAY['ems_a', 'ems_b'] LOOP
    IF c = ANY (coalesce(dblink_get_connections(), ARRAY[]::text[])) THEN
      BEGIN PERFORM dblink_cancel_query(c); EXCEPTION WHEN OTHERS THEN NULL; END;
      PERFORM dblink_disconnect(c);
    END IF;
  END LOOP;
  IF 'ems_setup' = ANY (coalesce(dblink_get_connections(), ARRAY[]::text[])) THEN
    BEGIN
      PERFORM dblink_exec('ems_setup', 'SET lock_timeout = ''5s''');
      PERFORM dblink_exec('ems_setup', pg_temp.ems_ryd_sql());
    EXCEPTION WHEN OTHERS THEN v_fejl := concat_ws(' ', v_fejl, '[oprydning fejlede: ' || SQLERRM || ']');
    END;
    PERFORM dblink_disconnect('ems_setup');
  END IF;
  IF v_fejl IS NOT NULL THEN RAISE EXCEPTION '%', v_fejl; END IF;
  IF EXISTS (SELECT 1 FROM public.person WHERE id = -57991) OR EXISTS (SELECT 1 FROM public.organisation WHERE id = -57991)
     OR EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type = 'person' AND subjekt_id = -57991)
     OR EXISTS (SELECT 1 FROM public.change_set WHERE actor_id = v_uid::uuid) THEN
    RAISE EXCEPTION 'EMBEDER to_samtidige_kald: rækker stod tilbage efter oprydningen';
  END IF;
END
$ems$;
\echo OK test-redaktion-embeder
