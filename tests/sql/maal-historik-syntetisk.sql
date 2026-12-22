-- Redaktion etape 1 (#552): syntetisk last til målingen af historikkens hastighed. Kør fra repo-roden på en NY, lokal testbase
-- bygget af schema.sql, db-migrations.sql og db-rls.sql:
--   psql -X -v ON_ERROR_STOP=1 -d <testbase> -f tests/sql/maal-historik-syntetisk.sql
-- Filen GEMMER sine data (målingen sker i nye forbindelser) og ender med at køre tools/redaktion-etape1-ddl/maal.sql. Mål
-- igen med maal.sql alene. Den afviser en base, der ikke er lokal, eller som allerede har personer eller historik. Kræver
-- superbruger. Alle data er opdigtede (negative id'er, »Eksempel«-navne).
--
-- Størrelse som prod (20/12: 6.720 sæt, 21.538 hændelser): 6.000 sæt og 25.000 hændelser, lavet med de rigtige skrivere og
-- triggere, så foer/efter har den form, prod har. Heraf:
--   person -1  3.000 hændelser; på side 1 står desuden 20 tekstpubliceringer, cutover-sættet, udgavesættet og kønssættet
--   gods -1    500 af bogens ejerforhold, nogle rettet; 100 mere er flyttet til et andet gods og halvdelen siden slettet
--   sted -1    200 flytninger af fakta, og fem godser på stedet
--   brede sæt  udgaven med 800 personer (har en handling), køn på 614 personer, erhvervelsesmåden på 745 ejerforhold, 1.680
--              skjulte hændelser og cutoveren med 1.200 tekstpubliceringer på 1.200 personer (de fire uden handling)
--   250 sæt fra red_tilfoej_ejerforhold, som red_relation_oprindelse holder hvert af bogens forhold op mod
\set ON_ERROR_STOP on
\set QUIET on
\pset pager off
SET client_min_messages = warning;
SET search_path = public, extensions;

DO $vagt$
BEGIN
  IF inet_server_addr() IS NOT NULL AND NOT inet_server_addr() <<= '127.0.0.0/8'::inet AND inet_server_addr() <> '::1'::inet THEN
    RAISE EXCEPTION 'MAAL_SYNTETISK: serveren er ikke lokal';
  END IF;
  IF EXISTS (SELECT 1 FROM public.person) OR EXISTS (SELECT 1 FROM public.change_set) THEN
    RAISE EXCEPTION 'MAAL_SYNTETISK: basen er ikke en ny testbase (den har personer eller historik)';
  END IF;
END
$vagt$;

BEGIN;
-- ---------- Grunddata, som importen lægger dem: uden ændringssæt ----------
SET LOCAL session_replication_role = replica;
INSERT INTO auth.users(id, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'km-redaktion@km.invalid') ON CONFLICT DO NOTHING;
INSERT INTO public.profiles(id, rolle, email) VALUES ('11000000-0000-0000-0000-00000000ca03', 'redaktion', 'km-redaktion@km.invalid') ON CONFLICT DO NOTHING;
INSERT INTO public.source(id, slags, titel) VALUES (-1, 'bog', 'Eksempelkilden'), (-2, 'bog', 'Eksempeludgaven'), (-3, 'bog', 'Eksempelnoterne');
INSERT INTO public.source(id, slags, titel, udgave, aar) VALUES (-7, 'DAA-udgave', 'Eksempelårbogen', 'Eksempelårbogen', 1900), (-8, 'DAA-udgave', 'Eksempelårbogen II', 'Eksempelårbogen II', 1901);
INSERT INTO public.person(id, levende, privat, staged, koen, visning_navn, visning_fuldt_navn)
  SELECT -g, false, false, g <= 800, CASE WHEN g % 2 = 0 THEN 'kvinde' ELSE 'mand' END, 'Eksempel ' || g, 'Eksempel ' || g || ' Eksempelsen' FROM generate_series(1, 1900) g;
INSERT INTO public.person_external_id(person_id, source_id) SELECT -g, -2 FROM generate_series(1, 800) g;
INSERT INTO public.place(id, navn, type) SELECT -g, 'Eksempelby ' || g, NULL FROM generate_series(1, 800) g;
INSERT INTO public.estate(id, navn, slags, sted_id) SELECT -g, 'Eksempelgård ' || g, 'gård', CASE WHEN g <= 5 THEN -1 WHEN g % 3 = 0 THEN -(g + 10) END FROM generate_series(1, 300) g;
-- 12.500 fakta med påstand, citat og konklusion; person -1 har 100.
INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id)
  SELECT -g, 'person', CASE WHEN g <= 100 THEN -1 ELSE -(1 + g % 1900) END, (ARRAY['navn','titel','erhverv','fødsel','død','bopæl','embede','dekoration'])[1 + g % 8],
         CASE WHEN g % 3 = 0 THEN -(2 + g % 798) END FROM generate_series(1, 12500) g;
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_min, date_max, date_raw)
  SELECT -g, 'fact', -g, 'eksempelværdi ' || g, make_date(1600 + g % 300, 1, 1), make_date(1600 + g % 300, 12, 31), (1600 + g % 300)::text FROM generate_series(1, 12500) g;
-- 3.500 ejerforhold; de første 600 på gods -1 (100 af dem flyttes siden).
INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, erhvervelsesmaade, periode_raw)
  SELECT -g, 'person', -(1 + g % 1900), 'estate', CASE WHEN g <= 600 THEN -1 ELSE -(2 + g % 298) END, 'ejer', CASE WHEN g <= 795 THEN 'født/arvet' END,
         (1600 + g % 300) || '-' || (1605 + g % 300) FROM generate_series(1, 3500) g;
INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, date_raw)
  SELECT -20000 - g, 'relation', -g, 'ejer', (1600 + g % 300) || '-' || (1605 + g % 300) FROM generate_series(1, 3500) g;
INSERT INTO public.citation(id, assertion_id, source_id, side, citat_tekst) SELECT a.id, a.id, -1, '12', 'Eksempelcitat fra bogen om posten' FROM public.assertion a;
INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) SELECT a.id, a.target_type, a.target_id, a.id, 'afklaret' FROM public.assertion a;
INSERT INTO public.family(id, type) SELECT -g, 'vielse' FROM generate_series(1, 400) g;
INSERT INTO public.family_member(family_id, person_id, rolle, ordinal, konfidens)
  SELECT -g, -(g * 2 - 1), 'partner', NULL::int, 'sikker' FROM generate_series(1, 400) g UNION ALL SELECT -g, -(g * 2), 'partner', NULL, 'sikker' FROM generate_series(1, 400) g
  UNION ALL SELECT -g, -(800 + g), 'barn', 1, 'sikker' FROM generate_series(1, 400) g;
-- Biografier på ca. 1.500 tegn, og hændelser udledt af dem.
INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst, privat)
  SELECT -g, 'person', -g, -3, (SELECT string_agg('Eksempelsætning ' || md5((g * i)::text) || '.', ' ') FROM generate_series(1, 30) i), false FROM generate_series(1, 1900) g;
INSERT INTO public.haendelse(id, subjekt_type, subjekt_id, narrative_id, noegle, klausul, kategori, date_raw)
  SELECT -g, 'person', -(1 + g % 1900), -(1 + g % 1900), 'eks-' || g, 'Eksempelklausul nummer ' || g || ' om en opdigtet begivenhed', 'eksempel', '1700' FROM generate_series(1, 3900) g;
SET LOCAL session_replication_role = origin;
ANALYZE;

-- ---------- Hjælpere: hvert kald får sit eget sæt med redaktøren som aktør ----------
SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true) AS uid \gset
CREATE FUNCTION pg_temp.ms_red(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  EXECUTE 'SELECT (' || p_sql || ')::text' INTO v;
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v;
END
$f$;
CREATE FUNCTION pg_temp.ms_saet(p_operation text, p_type text, p_id bigint, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v := public.begin_change_set(p_operation, 'Eksempel: syntetisk last', p_type, p_id);
  EXECUTE p_sql;
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v;
END
$f$;
CREATE FUNCTION pg_temp.ms_fakta(p_person bigint, p_nr int) RETURNS void LANGUAGE sql AS $f$
  SELECT pg_temp.ms_red(format('public.red_upsert_fakta(''person'', %s, %L, %L, %L, %L, NULL, %L, %L)', p_person,
    (ARRAY['titel','erhverv','fødsel','død','bopæl','embede','dekoration','navn'])[1 + p_nr % 8], 'ny eksempelværdi ' || p_nr,
    make_date(1600 + p_nr % 300, 1, 1), make_date(1600 + p_nr % 300, 12, 31), 1600 + p_nr % 300, 'Eksempelnote')) $f$;

-- ---------- Person -1, gods -1 og sted -1 ----------
DO $poster$
DECLARE g int; v_id bigint; v_ny bigint[] := '{}'; v_forhold bigint[] := '{}';
BEGIN
  FOR g IN 1..300 LOOP PERFORM pg_temp.ms_fakta(-1, g); END LOOP;
  FOR g IN 1..150 LOOP
    SELECT c.valgt_assertion_id INTO v_id FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
     WHERE f.subjekt_type = 'person' AND f.subjekt_id = -1 ORDER BY f.id DESC OFFSET g % 40 LIMIT 1;
    v_ny := v_ny || (pg_temp.ms_red(format('public.red_edit_oplysning(%s, %L, %L)', v_id, 'rettet eksempelværdi ' || g, (1650 + g)::text))::jsonb->>'ny_assertion_id')::bigint;
  END LOOP;
  -- Slettede påstande: ældre sæt peger nu på mål, der ikke findes.
  FOR g IN 1..60 LOOP PERFORM pg_temp.ms_red(format('public.red_slet_oplysning(%s)', v_ny[g * 2])); END LOOP;
  FOR g IN 1..60 LOOP
    v_forhold := v_forhold || pg_temp.ms_red(format('public.red_tilfoej_ejerforhold(-1, %s, ''ejer'', %L, -1, NULL, ''Eksempelcitat'')', -(g % 30 + 1), 1700 + g))::bigint;
  END LOOP;
  FOR g IN 1..30 LOOP PERFORM pg_temp.ms_red(format('public.red_slet_relation(%s)', v_forhold[g * 2])); END LOOP;
  FOR g IN 1..40 LOOP
    PERFORM pg_temp.ms_red(format('public.red_upsert_narrativ(''person'', -1, %L, false, -3)', (SELECT string_agg('Ny eksempelsætning ' || md5((g * i)::text) || '.', ' ') FROM generate_series(1, 30) i)));
  END LOOP;

  FOR g IN 1..200 LOOP
    PERFORM pg_temp.ms_red(format('public.red_ret_ejerforhold(%s, %L, %L)', -(g % 100 + 1), 'ejer', (1700 + g) || '-' || (1710 + g)));
  END LOOP;
  -- Ejerforhold, der flyttes fra gods -1 til -2 og siden slettes (en samlet oprydning; bogens udsagn kan ikke slettes af skriveren).
  FOR g IN 401..500 LOOP
    PERFORM pg_temp.ms_saet('red_flyt_estate_relation', 'estate', -1, format('UPDATE public.relation SET objekt_id = -2 WHERE id = %s', -g));
  END LOOP;
  FOR g IN 451..500 LOOP
    PERFORM pg_temp.ms_saet('godsoprydning', NULL, NULL, format('SELECT public._delete_relation_evidence(%s)', -g));
  END LOOP;
  FOR g IN 1..190 LOOP
    PERFORM pg_temp.ms_red(format('public.red_tilfoej_ejerforhold(%s, %s, ''ejer'', %L, -1, NULL, ''Eksempelcitat'')', -(g + 1), -(g % 100 + 1), 1500 + g));
  END LOOP;

  FOR g IN 1..200 LOOP
    PERFORM pg_temp.ms_saet('steder', 'place', -1, format('UPDATE public.fact SET sted_id = -1 WHERE id BETWEEN %s AND %s', -(200 + g * 3), -(198 + g * 3)));
  END LOOP;
END
$poster$;

-- ---------- Resten af redaktionens arbejde, spredt over alle personer ----------
DO $andre$
DECLARE g int;
BEGIN
  FOR g IN 1..683 LOOP
    PERFORM pg_temp.ms_saet('red_ret_datolaesning', 'person', -(g + 2), format('UPDATE public.assertion SET date_max = date_max + 1 WHERE target_type = ''fact'' AND target_id IN (SELECT id FROM public.fact WHERE subjekt_type = ''person'' AND subjekt_id = %s ORDER BY id LIMIT 3)', -(g + 2)));
  END LOOP;
  FOR g IN 1..100 LOOP PERFORM pg_temp.ms_red(format('public.red_set_haendelse_status(%s, ''interessant'')', -g)); END LOOP;
  FOR g IN 1..300 LOOP PERFORM pg_temp.ms_red(format('public.red_set_familie_konfidens(%s, %s, ''partner'', ''sandsynlig'')', -g, -(g * 2))); END LOOP;
  FOR g IN 1..50 LOOP PERFORM pg_temp.ms_red(format('public.red_opret_story(''person'', %s, %L, p_titel => %L)', -g, repeat('Eksempeltekst. ', 40), 'Eksempeltitel')); END LOOP;
  FOR g IN 1..50 LOOP PERFORM pg_temp.ms_red(format('public.red_set_feed_pin(%L, ''pin'')', 'portrait:-' || g)); END LOOP;
  FOR g IN 1..200 LOOP PERFORM pg_temp.ms_red(format('public.red_upsert_narrativ(''person'', %s, %L, false, -3)', -(g + 1), repeat('Ny eksempeltekst. ', 80) || g)); END LOOP;
  -- To samlede rettelser uden handling.
  PERFORM pg_temp.ms_red(format('public.red_nulstil_erhvervelsesmaade(%L)', (SELECT array_agg(r.id) FROM public.relation r WHERE r.erhvervelsesmaade IS NOT NULL)));
  PERFORM pg_temp.ms_saet('feed_oprydning', NULL, NULL, 'UPDATE public.haendelse SET feed_status = ''skjult'' WHERE id >= -1680');
  -- Fortrydelser: et sæt uden hændelser, der peger på det fortrudte.
  FOR g IN 1..40 LOOP
    PERFORM pg_temp.ms_fakta(-(1000 + g), g);
    PERFORM pg_temp.ms_red(format('public.red_fortryd_change_set(%s)', (SELECT max(cs.id) FROM public.change_set cs)));
  END LOOP;
END
$andre$;

-- ---------- Fyld op, så hele lasten ender på 6.000 sæt og 25.000 hændelser, og person -1 på 3.000 ----------
-- Efter dette trin følger 24 sæt med 1.417 hændelser: nøglesættet (3), køn (614), udgaven (800), cutoveren (0) og 20
-- tilbagetrukne tekster (0). De fem af hændelserne ligger på person -1.
DO $fyld$
DECLARE v_saet int; v_haend int; v_k int; g int; v_person int;
BEGIN
  SELECT count(DISTINCT h.event_id) INTO v_person FROM private.historik_event_poster(NULL) h WHERE h.post_type = 'person' AND h.post_id = -1;
  FOR g IN 1..(3000 - 5 - 70 * 12 - v_person) LOOP
    PERFORM pg_temp.ms_red(format('public.red_set_koen(-1, %L)', CASE WHEN g % 2 = 1 THEN 'kvinde' ELSE 'mand' END));
  END LOOP;
  -- Brede sæt på én person (som datolæsningen og håndrettelserne): 12 påstande ad gangen. De står på side 1 og 2.
  FOR g IN 0..69 LOOP
    PERFORM pg_temp.ms_saet('red_ret_datolaesning', 'person', -1, format('UPDATE public.assertion SET date_max = date_max + %s WHERE id BETWEEN %s AND %s',
      g + 1, -(g % 8 * 12 + 12), -(g % 8 * 12 + 1)));
  END LOOP;
  SELECT 6000 - 24 - count(*) INTO v_saet FROM public.change_set;
  SELECT 25000 - 1417 - count(*) INTO v_haend FROM public.change_event;
  FOR g IN 1..v_saet LOOP
    v_k := least(greatest(round(v_haend::numeric / (v_saet - g + 1))::int, 1), 6);
    IF v_k = 3 THEN PERFORM pg_temp.ms_fakta(-(2 + g % 1899), g);
    ELSE PERFORM pg_temp.ms_saet('red_ret_datolaesning', 'person', -(2 + g % 1899), format('UPDATE public.assertion SET date_max = date_max + 1 WHERE id IN
      (SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type = ''fact'' AND a.target_id = f.id
        WHERE f.subjekt_type = ''person'' AND f.subjekt_id = %s AND a.date_max IS NOT NULL ORDER BY a.id LIMIT %s)', -(2 + g % 1899), v_k));
    END IF;
    v_haend := v_haend - current_setting('app.change_seq')::int;
  END LOOP;
END
$fyld$;

-- ---------- Det nyeste på person -1: et almindeligt sæt med en handlingsnøgle, de brede sæt og 20 tekstpubliceringer ----------
SELECT set_config('request.headers', '{"x-daa-handling":"00000000-0000-4000-8000-0000000000e1"}', true) AS headers \gset
SELECT pg_temp.ms_fakta(-1, 999) \g /dev/null
SELECT set_config('request.headers', '', true) AS headers \gset
SELECT pg_temp.ms_saet('red_set_koen', NULL, NULL, $q$UPDATE public.person SET koen = 'ukendt' WHERE id >= -614$q$) \g /dev/null
SELECT pg_temp.ms_red('public.red_publicer_udgave(-2)') \g /dev/null

-- Cutoveren: teksterne, som de stod, da udgivelsesreglerne blev slået til (én hændelse pr. tekst, ét sæt).
CREATE FUNCTION pg_temp.ms_udgivet_tekst(p_narrative_id bigint, p_person_id bigint, p_source_id bigint, p_ref uuid, p_event uuid) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst, side, privat)
    VALUES (p_narrative_id, 'person', p_person_id, p_source_id, repeat('Eksempeltekst fra årbogen. ', 60) || p_narrative_id, '1', false);
  v := private.narrative_legacy_candidate_publication_state(p_narrative_id, p_source_id, p_ref);
  INSERT INTO private.narrative_legacy_publication(legacy_publication_ref, narrative_id, source_id, baseline_state, baseline_sha256, status, latest_event_id)
    VALUES (p_ref, p_narrative_id, p_source_id, v, encode(extensions.digest(v::text, 'sha256'), 'hex'), 'grandfathered_publication', p_event);
END
$f$;
SELECT pg_temp.ms_saet('narrative_record_contract_cutover', NULL, NULL, 'SELECT 1') AS cutover \gset
SET LOCAL session_replication_role = replica;
SELECT count(pg_temp.ms_udgivet_tekst(-700000 - g, -g, -7, md5('eksempel-' || g)::uuid, md5('eksempel-' || g)::uuid)) AS n FROM generate_series(1, 1200) g \gset
INSERT INTO private.narrative_publication_event(id, change_set_id, stream_ref, stream_version, event_type, narrative_id, source_id, legacy_publication_ref,
    decision_basis, before_state, after_state, before_state_sha256, after_state_sha256, decided_by_name)
  SELECT p.legacy_publication_ref, :cutover, p.legacy_publication_ref, 1, 'baseline', p.narrative_id, p.source_id, p.legacy_publication_ref, 'eksempel',
         p.baseline_state, p.baseline_state, p.baseline_sha256, p.baseline_sha256, 'Eksempel'
    FROM private.narrative_legacy_publication p WHERE p.source_id = -7;
SELECT count(pg_temp.ms_udgivet_tekst(-800000 - g, -1, -8, md5('eksempel-tekst-' || g)::uuid, NULL)) AS n FROM generate_series(1, 20) g \gset
SET LOCAL session_replication_role = origin;
-- 20 rigtige publiceringer: tekster, redaktøren har trukket tilbage. Udgivelsesreglerne (kontrakt v2) er slået til i prod.
UPDATE private.narrative_record_contract SET version = 2 WHERE version = 1;
SELECT count(pg_temp.ms_red(format('public.red_tilbagetraek_legacy_narrative(%L, %L, %L)', r.ref, private.narrative_legacy_state(r.ref, false)->>'state_sha256', 'Eksempelbegrundelse'))) AS n
  FROM (SELECT md5('eksempel-tekst-' || g)::uuid AS ref FROM generate_series(1, 20) g) r \gset

-- Lasten er, som hovedet siger; ellers er målingen af noget andet.
DO $kontrol$
DECLARE v text;
BEGIN
  SELECT concat_ws('/', (SELECT count(*) FROM public.change_set), (SELECT count(*) FROM public.change_event),
    (SELECT count(DISTINCT h.event_id) FROM private.historik_event_poster(NULL) h WHERE h.post_type = 'person' AND h.post_id = -1),
    (SELECT count(*) FROM private.narrative_publication_event), (SELECT count(*) FROM public.change_set WHERE operation = 'red_tilfoej_ejerforhold')) INTO v;
  IF v <> '6000/25000/3000/1220/250' THEN
    RAISE EXCEPTION 'MAAL_SYNTETISK: sæt/hændelser/på person -1/publiceringer/tilføjede ejerforhold er %, forventede 6000/25000/3000/1220/250', v;
  END IF;
END
$kontrol$;
COMMIT;
ANALYZE;

\ir ../../tools/redaktion-etape1-ddl/maal.sql
