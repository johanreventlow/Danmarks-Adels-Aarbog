\set ON_ERROR_STOP on
SET search_path = public, extensions;

-- Redaktion etape 2 (#552): embeder (person → organisation). red_tilfoej_embede tilføjer redaktionens egne med kilde,
-- red_ret_embede retter en læsefejl mod bogen, og red_slet_relation fjerner kun redaktionens egne. Kør fra repo-roden på en base bygget af schema.sql, db-migrations.sql og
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

-- Kræv SQLSTATE og en tekst forrest i fejlen; hverken ændringssæt eller relation må stå tilbage. Et sæt, der åbnes før fejlen,
-- rulles tilbage med den, men sekvensen gør ikke: står den stille, blev intet sæt åbnet før valideringen.
-- Det kræves kun af embedernes to funktioner: red_slet_relation åbner sit sæt, før den afviser bogens udsagn.
CREATE FUNCTION pg_temp.em_afvist(p_kalder text, p_expr text, p_state text, p_kode text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text; v_cs bigint; v_rel bigint; v_sekvens text;
BEGIN
  SELECT concat_ws('/', last_value, is_called) INTO v_sekvens FROM public.change_set_id_seq;
  SELECT count(*) INTO v_cs FROM public.change_set;
  SELECT count(*) INTO v_rel FROM public.relation;
  BEGIN
    PERFORM pg_temp.em_som(p_kalder, 'SELECT ' || p_expr);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'EMBEDER %: som % ventede % %, fik % %', p_hvad, p_kalder, p_state, p_kode, v_state, v_msg;
  END IF;
  IF p_expr ~ '^public\.red_(tilfoej|ret)_embede\(' THEN
    PERFORM pg_temp.em_lig((SELECT concat_ws('/', last_value, is_called) FROM public.change_set_id_seq), v_sekvens, p_hvad || ' (ændringssæt åbnet før valideringen)');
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

-- ==================== red_ret_embede ====================

-- Tilstanden, som redaktørens formular læste den.
CREATE FUNCTION pg_temp.em_tilstand(p_rel bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('rolle', r.rolle, 'periode_raw', r.periode_raw, 'period_type', r.period_type, 'valgt_assertion_id',
    (SELECT k.valgt_assertion_id FROM public.conclusion k WHERE k.target_type = 'relation' AND k.target_id = r.id))
  FROM public.relation r WHERE r.id = p_rel;
$f$;

-- Kaldet af red_ret_embede som tekst; den forventede tilstand er den nuværende, medmindre andet gives.
CREATE FUNCTION pg_temp.em_ret(p_rel bigint, p_rolle text, p_periode text DEFAULT NULL, p_naevnt boolean DEFAULT false, p_forventet jsonb DEFAULT NULL)
RETURNS text LANGUAGE sql AS $f$
  SELECT format('public.red_ret_embede(%L::bigint, %L, %L, %L::boolean, %L::jsonb)', p_rel, p_rolle, p_periode, p_naevnt,
                coalesce(p_forventet, pg_temp.em_tilstand(p_rel)));
$f$;

-- Et embede, som importen skriver det: uden ændringssæt, med uforanderlig påstand, konklusion og p_citationer citationer.
-- open_start og closed findes kun som periodetype, ikke som påstandens kvalifikator.
CREATE FUNCTION pg_temp.em_bog(p_rolle text, p_periode text DEFAULT NULL, p_type text DEFAULT NULL, p_citationer int DEFAULT 1,
  p_status text DEFAULT 'afklaret', p_objekt_type text DEFAULT 'organisation', p_objekt bigint DEFAULT -57922) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r bigint; a bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw, period_type)
    VALUES ('person', -57902, p_objekt_type, p_objekt, p_rolle, p_periode, p_type) RETURNING id INTO r;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, date_qualifier, date_certainty)
    VALUES ('relation', r, p_rolle, p_periode, '1705-01-01', '1706-12-31',
            CASE WHEN p_type NOT IN ('open_start', 'closed') THEN p_type END, 'uncertain') RETURNING id INTO a;
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af) VALUES ('relation', r, a, p_status, 'Eksempelårbog 1700');
  INSERT INTO public.citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    SELECT a, -57941, '41', 'Eksempelcitat ' || n, 'primær' FROM generate_series(1, p_citationer) n;
  RETURN r;
END
$f$;

-- Relationen og den valgte påstand: rolle/periode/periodetype | værdi/periode/kvalifikator/fra/til/læsesikkerhed/uforanderlig.
CREATE FUNCTION pg_temp.em_valgt(p_rel bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT format('%s/%s/%s | %s/%s/%s/%s/%s/%s/%s', r.rolle, coalesce(r.periode_raw, '-'), coalesce(r.period_type, '-'), a.vaerdi_tekst, coalesce(a.date_raw, '-'),
                coalesce(a.date_qualifier, '-'), coalesce(a.date_min::text, '-'), coalesce(a.date_max::text, '-'), coalesce(a.date_certainty, '-'), a.uforanderlig)
    FROM public.relation r JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id JOIN public.assertion a ON a.id = k.valgt_assertion_id
   WHERE r.id = p_rel;
$f$;

-- ---------- rolle_rettet_bogens_paastand_uaendret, periode_rettet og fortryd_ret ----------
DO $ret$
DECLARE k record; r record; v_rel bigint; v_gl bigint; v_paastand text; v_foer text;
BEGIN
  v_rel := pg_temp.em_bog('Oberts', '1705-06');
  UPDATE public.assertion SET calendar = 'juliansk' WHERE target_type = 'relation' AND target_id = v_rel;
  UPDATE public.citation SET citat_dato = 'eksempeldato' WHERE assertion_id IN (SELECT id FROM public.assertion WHERE target_type = 'relation' AND target_id = v_rel);
  v_foer := pg_temp.em_billede(v_rel);
  SELECT a.id, concat_ws(' ', to_jsonb(a), to_jsonb(c)) INTO STRICT v_gl, v_paastand
    FROM public.assertion a JOIN public.citation c ON c.assertion_id = a.id WHERE a.target_type = 'relation' AND a.target_id = v_rel;
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_ret(v_rel, '  Oberst ', ' 1705-06 '));
  PERFORM pg_temp.em_lig((SELECT concat_ws(' ', to_jsonb(a), to_jsonb(c)) FROM public.assertion a JOIN public.citation c ON c.assertion_id = a.id WHERE a.id = v_gl),
    v_paastand, 'rolle_rettet_bogens_paastand_uaendret');
  PERFORM pg_temp.em_lig(pg_temp.em_evidens(v_rel), '1/2/1/2', 'rolle_rettet_bogens_paastand_uaendret (rækker)');
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Oberst/1705-06/- | Oberst/1705-06/-/1705-01-01/1706-12-31/uncertain/f', 'rolle_rettet_bogens_paastand_uaendret (det nye)');
  SELECT c.* INTO STRICT r FROM public.citation c WHERE c.assertion_id = k.id;
  PERFORM pg_temp.em_lig(concat_ws('/', r.source_id, r.side, r.kvalitet, r.citat_tekst, r.citat_dato, (SELECT a.calendar FROM public.assertion a WHERE a.id = k.id)), '-57941/41/primær/Eksempelcitat 1/eksempeldato/juliansk', 'rolle_rettet_bogens_paastand_uaendret (citationen)');
  SELECT * INTO r FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_rel;
  PERFORM pg_temp.em_lig(concat_ws('/', r.valgt_assertion_id = k.id, r.status, r.blaastemplet_af, r.blaastemplet_naar = current_date), 't/afklaret/Redaktør (embede rettet)/t', 'rolle_rettet_bogens_paastand_uaendret (konklusionen)');
  SELECT * INTO r FROM public.change_set WHERE id = k.cs;
  PERFORM pg_temp.em_lig(concat_ws('/', r.operation, r.subjekt_type, r.subjekt_id, r.summary, private.historik_handling(k.cs)),
    'red_ret_embede/person/-57902/Rettede embede ' || v_rel || '/red_ret_embede', 'summary_uden_rolle (ret)');
  PERFORM pg_temp.em_lig((SELECT string_agg(ce.tabel || ':' || ce.op, ' ' ORDER BY ce.tabel) FROM public.change_event ce WHERE ce.change_set_id = k.cs),
    'assertion:INSERT citation:INSERT conclusion:UPDATE relation:UPDATE', 'rolle_rettet_bogens_paastand_uaendret (hændelserne)');

  PERFORM pg_temp.em_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', k.cs, 'divergenser'));
  PERFORM pg_temp.em_lig(current_setting('em.id'), '0', 'fortryd_ret (divergenser)');
  PERFORM pg_temp.em_lig(pg_temp.em_billede(v_rel), v_foer, 'fortryd_ret');

  -- En ny periode får ikke den gamle læsnings datoer.
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Oberts', '1707'));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Oberts/1707/- | Oberts/1707/-/-/-/-/f', 'periode_rettet');
  PERFORM pg_temp.em_lig((SELECT a.calendar FROM public.assertion a WHERE a.id = k.id), 'gregoriansk', 'periode_rettet (kalenderen)');
  -- Vælges bogens påstand igen, siger relationen stadig 1707, og bogens læsning af 1705-06 hører ikke til den periode.
  PERFORM pg_temp.em_som('redaktion', format('SELECT public.red_set_konklusion(%s)', v_gl));
  PERFORM pg_temp.em_lig((SELECT concat_ws('/', rel.periode_raw, kon.valgt_assertion_id = v_gl) FROM public.relation rel JOIN public.conclusion kon ON kon.target_type = 'relation' AND kon.target_id = rel.id WHERE rel.id = v_rel),
    '1707/t', 'rolle_rettet_efter_omvalg (forudsætning)');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Oberts', '1707'), '22023', 'EMBEDE_UAENDRET', 'rolle_rettet_efter_omvalg (uændret)');
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Oberst', '1707'));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel) || ' ' || (SELECT a.calendar FROM public.assertion a WHERE a.id = k.id), 'Oberst/1707/- | Oberst/1707/-/-/-/-/f gregoriansk', 'rolle_rettet_efter_omvalg');
  -- En rettelse kan selv rettes, også til ingen periode.
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Oberst', '  '));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel) || ' ' || pg_temp.em_evidens(v_rel), 'Oberst/-/- | Oberst/-/-/-/-/-/f 1/4/1/4', 'periode_rettet (fjernet)');
END
$ret$;

-- ---------- naevnt_som_til_og_fra, anden_periodetype_bevares, relativ_periode_ok og uden_periode_kan_rettes ----------
DO $ret_periode$
DECLARE v_rel bigint; v text;
BEGIN
  v_rel := pg_temp.em_bog('Kaptajn', '1705-06');
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Kaptajn', '1705-06', true));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Kaptajn/1705-06/floruit | Kaptajn/1705-06/floruit/1705-01-01/1706-12-31/uncertain/f', 'naevnt_som_til_og_fra (til)');
  -- Allerede »nævnt som«: rollen rettes, og mærket bliver stående.
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Major', '1705-06', true));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Major/1705-06/floruit | Major/1705-06/floruit/1705-01-01/1706-12-31/uncertain/f', 'naevnt_som_til_og_fra (bliver)');
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Major', '1705-06', false));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Major/1705-06/- | Major/1705-06/-/1705-01-01/1706-12-31/uncertain/f', 'naevnt_som_til_og_fra (fra)');
  -- NULL er nej.
  v_rel := pg_temp.em_bog('Kaptajn', '1705-06', 'floruit');
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Kaptajn', '1705-06', NULL));
  PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Kaptajn/1705-06/- | Kaptajn/1705-06/-/1705-01-01/1706-12-31/uncertain/f', 'naevnt_som_til_og_fra (NULL)');

  FOREACH v IN ARRAY ARRAY['open_end', 'open_start', 'closed'] LOOP
    v_rel := pg_temp.em_bog('Hofmarskalk', '1705-', v);
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Hofmarskalk', '1705-', false), '22023', 'EMBEDE_UAENDRET', format('anden_periodetype_bevares (%s, uændret)', v));
    PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Hofmarskal', '1705-', false));
    PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), format('Hofmarskal/1705-/%s | Hofmarskal/1705-/%s/1705-01-01/1706-12-31/uncertain/f', v,
      CASE v WHEN 'open_end' THEN v ELSE '-' END), format('anden_periodetype_bevares (%s)', v));
    -- Også når perioden rettes; kvalifikatoren hører til den gamle læsning af datoen og følger ikke med.
    PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Hofmarskal', '1706-', false));
    PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), format('Hofmarskal/1706-/%s | Hofmarskal/1706-/-/-/-/-/f', v), format('anden_periodetype_bevares (%s, ny periode)', v));
  END LOOP;

  FOREACH v IN ARRAY ARRAY['s.å.', 's.m.'] LOOP
    v_rel := pg_temp.em_bog('Kammerherre', '1705');
    PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Kammerherre', v));
    PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), format('Kammerherre/%1$s/- | Kammerherre/%1$s/-/-/-/-/f', v), format('relativ_periode_ok (%s)', v));
    PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Kammerherrer', v));
  END LOOP;

  -- Uden periode i basen: formularen kan have læst den som NULL eller tom tekst, og basen kan selv have tom tekst.
  FOREACH v IN ARRAY ARRAY[NULL, '', '  '] LOOP
    v_rel := pg_temp.em_bog('Kammerjunkr');
    PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Kammerjunker', v, false, pg_temp.em_tilstand(v_rel) || jsonb_build_object('periode_raw', v, 'period_type', v)));
    PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Kammerjunker/-/- | Kammerjunker/-/-/1705-01-01/1706-12-31/uncertain/f', format('uden_periode_kan_rettes (%L)', v));
    v_rel := pg_temp.em_bog('Kammerjunkr', '');
    PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Kammerjunker', v, false, pg_temp.em_tilstand(v_rel) || jsonb_build_object('periode_raw', v)));
    PERFORM pg_temp.em_lig(pg_temp.em_valgt(v_rel), 'Kammerjunker/-/- | Kammerjunker/-/-/1705-01-01/1706-12-31/uncertain/f', format('uden_periode_kan_rettes (tom i basen, %L)', v));
  END LOOP;
END
$ret_periode$;

-- ---------- fejlkoderne for ret; intet ændres ----------
DO $ret_afvist$
DECLARE v text; v_rel bigint; v_foer text; r bigint; f jsonb; v_x record;
BEGIN
  v_rel := pg_temp.em_bog('Oberst', '1705-06');
  v_foer := pg_temp.em_billede(v_rel);
  f := pg_temp.em_tilstand(v_rel);
  FOREACH v IN ARRAY ARRAY[NULL, '', '   ', 'afbildet', 'samme_som', 'ikke_samme_som', 'hører_under', 'sammenlagt_i', 'gren_af', 'henviser_til', 'fejlpost_af', 'Afbildet', ' AFBILDET '] LOOP
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, v, '1705-06'), '22023', 'EMBEDE_ROLLE', format('reserveret_rolle_afvises (ret, %L)', v));
  END LOOP;
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Oberst', '1745-1712'), '22023', 'EMBEDE_PERIODE', 'periode_omvendt (ret)');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, ' Oberst ', ' 1705-06 '), '22023', 'EMBEDE_UAENDRET', 'uaendret');

  -- aendret_imens: hver nøgle for sig, med en værdi, der ikke er et tal, og med JSON-null.
  FOR v_x IN SELECT * FROM (VALUES ('rolle', '"Major"'::jsonb), ('rolle', 'null'), ('periode_raw', '"1705"'), ('periode_raw', 'null'), ('period_type', '"floruit"'),
      ('valgt_assertion_id', '-57999'), ('valgt_assertion_id', 'null'), ('valgt_assertion_id', '"eksempel"')) x(noegle, vaerdi) LOOP
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Oberstløjtnant', '1705-06', false, f || jsonb_build_object(v_x.noegle, v_x.vaerdi)),
      'PT409', 'EMBEDE_AENDRET_IMENS', format('aendret_imens (%s = %s)', v_x.noegle, v_x.vaerdi));
  END LOOP;
  -- Ændret i basen siden: også når den anden allerede har skrevet det samme.
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Oberst', '1705-06', false, f || '{"rolle": "Oberts"}'), 'PT409', 'EMBEDE_AENDRET_IMENS', 'aendret_imens (før uændret)');

  FOREACH v IN ARRAY ARRAY['rolle', 'periode_raw', 'period_type', 'valgt_assertion_id'] LOOP
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Major', '1705-06', false, f - v), '22023', 'EMBEDE_FORVENTNING_MANGLER', format('forventning_mangler (%s)', v));
  END LOOP;
  FOREACH v IN ARRAY ARRAY['{}', 'null', '["rolle", "periode_raw", "period_type", "valgt_assertion_id"]'] LOOP
    PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(v_rel, 'Major', '1705-06', false, v::jsonb), '22023', 'EMBEDE_FORVENTNING_MANGLER', format('forventning_mangler (%s)', v));
  END LOOP;
  PERFORM pg_temp.em_afvist('redaktion', format('public.red_ret_embede(%s, %L, NULL, false, NULL)', v_rel, 'Major'), '22023', 'EMBEDE_FORVENTNING_MANGLER', 'forventning_mangler (NULL)');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(-57999, 'Major', p_forventet => f), 'P0002', 'RELATION_FINDES_IKKE', 'relation_ukendt');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(NULL, 'Major', p_forventet => f), 'P0002', 'RELATION_FINDES_IKKE', 'relation_mangler');

  -- kun_redaktion
  PERFORM pg_temp.em_afvist('gaest', pg_temp.em_ret(v_rel, 'Major', '1705-06'), '42501', NULL, 'kun_redaktion (ret)');
  PERFORM pg_temp.em_afvist('uden_profil', pg_temp.em_ret(v_rel, 'Major', '1705-06'), 'P0001', 'Kun redaktion', 'kun_redaktion (ret)');
  PERFORM pg_temp.em_afvist('medlem', pg_temp.em_ret(v_rel, 'Major', '1705-06'), 'P0001', 'Kun redaktion', 'kun_redaktion (ret)');
  PERFORM pg_temp.em_lig(pg_temp.em_billede(v_rel), v_foer, 'afvisningerne ændrer intet');

  -- uden_kilde_afvises: ingen eller flere citationer, ingen afklaret konklusion, eller en konklusion, der vælger en andens påstand.
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(pg_temp.em_bog('Oberts', p_citationer => 0), 'Oberst'), '23514', 'EMBEDE_KILDE_UKLAR', 'uden_kilde_afvises');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(pg_temp.em_bog('Oberts', p_citationer => 2), 'Oberst'), '23514', 'EMBEDE_KILDE_UKLAR', 'uden_kilde_afvises (to citationer)');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(pg_temp.em_bog('Oberts', p_status => 'omstridt'), 'Oberst'), '23514', 'EMBEDE_KILDE_UKLAR', 'uden_kilde_afvises (omstridt)');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', -57902, 'organisation', -57922, 'Oberts') RETURNING id INTO r;
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(r, 'Oberst'), '23514', 'EMBEDE_KILDE_UKLAR', 'uden_kilde_afvises (uden påstand)');
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('relation', r, (f->>'valgt_assertion_id')::bigint, 'afklaret');
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(r, 'Oberst'), '23514', 'EMBEDE_KILDE_UKLAR', 'uden_kilde_afvises (en andens påstand)');

  -- gods_afvises, og den omvendte retning.
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(pg_temp.em_bog('ejer', '1705-06', p_objekt_type => 'estate', p_objekt => -57932), 'medejer', '1705-06'), '23514', 'EMBEDE_FORKERT_SLAGS', 'gods_afvises');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('organisation', -57922, 'person', -57902, 'medlem') RETURNING id INTO r;
  PERFORM pg_temp.em_afvist('redaktion', pg_temp.em_ret(r, 'Oberst'), '23514', 'EMBEDE_FORKERT_SLAGS', 'gods_afvises (organisation → person)');
END
$ret_afvist$;

-- ---------- rettet_eget_kan_fjernes og rettet_bogens_kan_ikke_fjernes ----------
DO $ret_fjern$
DECLARE k record; v_rel bigint; v_foer text; v_slet bigint;
BEGIN
  SELECT * INTO k FROM pg_temp.em_kald(pg_temp.em_udtryk('Oberts', '1760', true));
  v_rel := k.id;
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Oberst', '1761', false));
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Oberst', '1762', true));
  PERFORM pg_temp.em_lig(private.relation_oprindelse(v_rel), 'redaktion', 'rettet_eget_kan_fjernes (oprindelsen)');
  v_foer := pg_temp.em_billede(v_rel);
  v_slet := pg_temp.em_som('redaktion', format('SELECT public.red_slet_relation(%s)', v_rel));
  PERFORM pg_temp.em_lig(pg_temp.em_evidens(v_rel), '0/0/0/0', 'rettet_eget_kan_fjernes');
  PERFORM pg_temp.em_kald(format('(public.red_fortryd_change_set(%s)->>%L)::bigint', v_slet, 'divergenser'));
  PERFORM pg_temp.em_lig(pg_temp.em_billede(v_rel), v_foer, 'rettet_eget_kan_fjernes (fortrudt)');

  v_rel := pg_temp.em_bog('Oberts', '1705-06');
  PERFORM pg_temp.em_kald(pg_temp.em_ret(v_rel, 'Oberst', '1705-06'));
  PERFORM pg_temp.em_lig(private.relation_oprindelse(v_rel), 'bog', 'rettet_bogens_kan_ikke_fjernes (oprindelsen)');
  v_foer := pg_temp.em_billede(v_rel);
  PERFORM pg_temp.em_afvist('redaktion', format('public.red_slet_relation(%s)', v_rel), '23514', 'RELATION_BOGENS_UDSAGN', 'rettet_bogens_kan_ikke_fjernes');
  PERFORM pg_temp.em_lig(pg_temp.em_billede(v_rel), v_foer, 'rettet_bogens_kan_ikke_fjernes (evidensen)');
END
$ret_fjern$;

ROLLBACK;

-- ---------- to_samtidige_kald (dblink): B venter på A og får A's embede; ét sæt og én relation ----------
-- ---------- samtidig_ret: A og B retter det samme embede ud fra samme tilstand; B venter og får EMBEDE_AENDRET_IMENS ----------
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
  v_ret text; v_svar text; v_x record;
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

    -- A er først en rettelse og derefter en skriver, der kun rører den ene af de to rækker (uden triggere, så intet logges).
    FOR v_x IN SELECT * FROM (VALUES ('rettelse', NULL), ('kun relationen', 'UPDATE public.relation SET periode_raw = ''1701'' WHERE id = %s'),
        ('kun konklusionen', 'UPDATE public.conclusion SET valgt_assertion_id = (SELECT min(id) FROM public.assertion WHERE target_type = ''relation'' AND target_id = %1$s) WHERE target_type = ''relation'' AND target_id = %1$s')) x(gren, skriv) LOOP
      SELECT format('SELECT public.red_ret_embede(%s, %%L, %L, false, %L)', r.id, r.periode_raw, jsonb_build_object('rolle', r.rolle,
               'periode_raw', r.periode_raw, 'period_type', r.period_type, 'valgt_assertion_id', k.valgt_assertion_id))
        INTO STRICT v_ret FROM public.relation r JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id WHERE r.id = ra;
      FOREACH c IN ARRAY ARRAY['ems_a', 'ems_b'] LOOP
        PERFORM dblink_exec(c, 'BEGIN');
        PERFORM dblink_exec(c, 'SET LOCAL lock_timeout = ''5s''');
      END LOOP;
      PERFORM dblink_exec('ems_b', 'SET LOCAL ROLE authenticated');
      IF v_x.skriv IS NULL THEN
        PERFORM dblink_exec('ems_a', 'SET LOCAL ROLE authenticated');
        PERFORM * FROM dblink('ems_a', format(v_ret, 'Major')) AS t(x bigint);
      ELSE
        PERFORM dblink_exec('ems_a', 'SET LOCAL session_replication_role = replica');
        PERFORM dblink_exec('ems_a', format(v_x.skriv, ra));
      END IF;
      PERFORM dblink_send_query('ems_b', format(v_ret, 'Kaptajn'));
      v_ventede := false;
      FOR i IN 1..250 LOOP
        v_ventede := pa = ANY (pg_blocking_pids(pb));
        EXIT WHEN v_ventede OR dblink_is_busy('ems_b') = 0;
        PERFORM pg_sleep(0.02);
      END LOOP;
      PERFORM dblink_exec('ems_a', 'COMMIT');
      BEGIN
        SELECT 'lykkedes med ' || x INTO v_svar FROM dblink_get_result('ems_b') AS t(x bigint);
      EXCEPTION WHEN OTHERS THEN v_svar := SQLSTATE || ' ' || split_part(SQLERRM, ':', 1);
      END;
      PERFORM * FROM dblink_get_result('ems_b') AS t(x bigint);
      PERFORM dblink_exec('ems_b', 'ROLLBACK');
      SELECT concat_ws('/', r.rolle, (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = ra),
                            (SELECT count(*) FROM public.change_set WHERE actor_id = v_uid::uuid)) INTO v_antal FROM public.relation r WHERE r.id = ra;
      IF NOT v_ventede OR v_svar IS DISTINCT FROM 'PT409 EMBEDE_AENDRET_IMENS' OR v_antal <> 'Major/2/2' THEN
        RAISE EXCEPTION 'EMBEDER samtidig_ret (%): B ventede: %, B fik »%«, rolle/påstande/ændringssæt %', v_x.gren, v_ventede, v_svar, v_antal;
      END IF;
    END LOOP;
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
    RAISE EXCEPTION 'EMBEDER samtidighed: rækker stod tilbage efter oprydningen';
  END IF;
END
$ems$;
\echo OK test-redaktion-embeder
