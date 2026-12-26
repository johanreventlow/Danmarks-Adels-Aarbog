-- Redaktion etape 3 (#552, spec 2026-12-25 afsnit 6): red_seneste_aendringer og red_sted_navneformer_alle. Kør fra repo-roden på en base
-- bygget af schema.sql, db-migrations.sql og db-rls.sql:
--   psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-redaktion-seneste.sql
-- Opdigtede data (negative id'er, »Eksempel«-navne). Alt rulles tilbage. Kun lokalt/CI.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null
SET search_path = public, extensions;
BEGIN;
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO auth.users(id, email) VALUES ('11000000-0000-0000-0000-00000000ca04', 'rs-redaktion2@km.invalid') ON CONFLICT DO NOTHING;
INSERT INTO public.profiles(id, rolle, email) VALUES ('11000000-0000-0000-0000-00000000ca04', 'redaktion', 'rs-redaktion2@km.invalid') ON CONFLICT DO NOTHING;
UPDATE private.narrative_record_contract SET version = 2;

-- Basen kan have sæt og navneformer fra før: de skal ikke med i det, der tælles her.
SET LOCAL session_replication_role = replica;
UPDATE public.change_set SET handling_noegle = NULL WHERE handling_noegle IS NOT NULL;
DELETE FROM public.fact_stedform;
DELETE FROM public.place_navneform;
INSERT INTO public.person(id, levende, visning_navn) VALUES (-55601, false, 'Anna Eksempel'), (-55602, false, 'Bo Eksempel');
INSERT INTO public.family(id, type) SELECT -55610 - g, 'vielse' FROM generate_series(1, 12) g;
INSERT INTO public.source(id, slags, titel) VALUES (-55631, 'bog', 'Eksempelkilden');
INSERT INTO public.place(id, navn) VALUES (-55641, 'Eksempelby'), (-55642, 'Eksempelskov'), (-55643, 'Eksempelmose');
INSERT INTO public.slaegt(id, navn, sorteringsnavn, slug) VALUES (-55671, 'Eksempelslægt', 'Eksempelslægt', 'eksempelslaegt-55671');
INSERT INTO public.lineage(id, source_id, kode, navn) VALUES (-55672, -55631, 'I', 'Eksempellinjen');
INSERT INTO public.coat_of_arms(id) VALUES (-55673);
SET LOCAL session_replication_role = origin;

CREATE FUNCTION pg_temp.rs_noegle(p_n integer) RETURNS uuid LANGUAGE sql IMMUTABLE AS $f$
  SELECT ('00000000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid
$f$;

CREATE FUNCTION pg_temp.rs_lig(p_faktisk text, p_forventet text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p_faktisk IS DISTINCT FROM p_forventet THEN
    RAISE EXCEPTION 'REDAKTION_SENESTE %: fik »%«, forventede »%«', p_hvad, p_faktisk, p_forventet;
  END IF;
END
$f$;

-- Kør p_sql som redaktør (rolle og uid) i et nyt ændringssæt med handlingens nummer p_n (NULL = klienten sendte intet).
CREATE FUNCTION pg_temp.rs_gem(p_n integer, p_sql text, p_bruger text DEFAULT 'ca03') RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.headers', CASE WHEN p_n IS NULL THEN '{}' ELSE jsonb_build_object('x-daa-handling', pg_temp.rs_noegle(p_n))::text END, true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000' || p_bruger, true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '')::bigint;
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs;
END
$f$;

-- Et sæt med nummeret p_n, hvor p_sql's skrivninger logges direkte (til det, der ikke har en enkelt knap).
CREATE FUNCTION pg_temp.rs_syntetisk(p_n integer, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.headers', jsonb_build_object('x-daa-handling', pg_temp.rs_noegle(p_n))::text, true);
  v_cs := public.begin_change_set('eksempel', 'Opsummering-som-ikke-må-ses');
  EXECUTE p_sql;
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs;
END
$f$;

CREATE FUNCTION pg_temp.rs_hent(p_foer bigint DEFAULT NULL, p_limit integer DEFAULT 50, p_n integer DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v := public.red_seneste_aendringer(p_foer, p_limit, CASE WHEN p_n IS NOT NULL THEN ('00000000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid END);
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v;
END
$f$;

-- Rækkerne som tekst: »nummer:antal/fortrudt@sæt«, i svarets rækkefølge.
CREATE FUNCTION pg_temp.rs_kort(p_svar jsonb) RETURNS text LANGUAGE sql AS $f$
  SELECT coalesce(string_agg(format('%s:%s/%s@%s', right(r->>'noegle', 12)::int, r->>'antal', r->>'antal_fortrudt', r#>>'{saet,id}'), ' ' ORDER BY nr), '')
    FROM jsonb_array_elements(p_svar->'raekker') WITH ORDINALITY x(r, nr)
$f$;

-- Kaldet p_sql skal afvises med p_kode for hver af kalderne. Funktionen står i FROM: i SELECT-listen springer count(*) den over.
CREATE FUNCTION pg_temp.rs_afvist(p_kaldere text[], p_sql text, p_kode text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE k text; v_kode text;
BEGIN
  FOREACH k IN ARRAY p_kaldere LOOP
    v_kode := 'intet';
    BEGIN
      PERFORM pg_temp.km_antal(k, p_sql);
    EXCEPTION WHEN OTHERS THEN v_kode := SQLSTATE;
    END;
    PERFORM pg_temp.rs_lig(v_kode, p_kode, p_hvad || ' (' || k || ')');
  END LOOP;
END
$f$;

-- ---------- ingen_saet · gaest_afvist · medlem_afvist · graenser ----------
SELECT pg_temp.rs_lig(pg_temp.rs_hent()::text, '{"raekker": [], "naeste_foer_id": null}', 'ingen_saet');
SELECT pg_temp.rs_afvist(ARRAY['gaest','uden_profil','medlem'], 'SELECT * FROM public.red_seneste_aendringer()', '42501', 'gaest_afvist/medlem_afvist');
SELECT pg_temp.rs_afvist(ARRAY['redaktion'], format('SELECT * FROM public.red_seneste_aendringer(NULL, %s)', g), '22023', 'graenser ' || g) FROM unnest(ARRAY['0','51','NULL']) g;
SELECT pg_temp.rs_lig(pg_temp.km_antal('redaktion', 'SELECT * FROM public.red_seneste_aendringer()')::text, '1', 'redaktion slipper ind');

-- ---------- uden_nummer_ikke_med ----------
SELECT pg_temp.rs_gem(NULL, 'SELECT public.red_set_koen(-55601, ''mand'')') IS NOT NULL AS gemt \gset
SELECT pg_temp.rs_lig(:'gemt', 't', 'uden_nummer_ikke_med (sættet findes)'), pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent()), '', 'uden_nummer_ikke_med');

-- ---------- flettede_handlinger: A, B, A, B giver to rækker, hver på én side; B's andet sæt er en anden redaktørs ----------
SELECT pg_temp.rs_gem(1, 'SELECT public.red_set_koen(-55601, ''kvinde'')') AS a1 \gset
SELECT pg_temp.rs_gem(2, 'SELECT public.red_set_koen(-55602, ''mand'')') AS b1 \gset
SELECT pg_temp.rs_gem(1, 'SELECT public.red_set_koen(-55601, ''mand'')') AS a2 \gset
SELECT pg_temp.rs_gem(2, 'SELECT public.red_set_koen(-55602, ''kvinde'')', 'ca04') AS b2 \gset
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent()), format('2:2/0@%s 1:2/0@%s', :b2, :a2), 'flettede_handlinger');
SELECT pg_temp.rs_lig(pg_temp.rs_kort(s) || ' naeste ' || (s->>'naeste_foer_id'), format('2:2/0@%s naeste %s', :b2, :b2), 'flettede_handlinger (side 1)') FROM pg_temp.rs_hent(NULL, 1) s;
SELECT pg_temp.rs_lig(pg_temp.rs_kort(s) || ' naeste ' || coalesce(s->>'naeste_foer_id', 'null'), format('1:2/0@%s naeste null', :a2), 'flettede_handlinger (side 2)') FROM pg_temp.rs_hent(:b2, 1) s;

-- ---------- udfoldning_viser_alle, også en anden redaktørs, og med egen sidedeling ----------
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent(NULL, 50, 2)), format('2:1/0@%s 2:1/0@%s', :b2, :b1), 'udfoldning_viser_alle');
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent(:b2, 1, 2)), format('2:1/0@%s', :b1), 'udfoldning_viser_alle (side 2)');
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent(NULL, 50, 99)), '', 'udfoldning af et ukendt nummer');

-- ---------- delvist_fortrudt · fortrydelse_ikke_egen_raekke: også når fortrydelsens kald selv bærer et nummer ----------
SELECT pg_temp.rs_gem(3, format('SELECT public.red_fortryd_change_set(%s)', :b2));
SELECT pg_temp.rs_lig((SELECT count(*) FROM public.change_set WHERE reverterer_id = :b2)::text, '1', 'delvist_fortrudt (fortrydelsen er gemt)');
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent()), format('2:2/1@%s 1:2/0@%s', :b2, :a2), 'delvist_fortrudt/fortrydelse_ikke_egen_raekke');
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent(NULL, 50, 2)), format('2:1/1@%s 2:1/0@%s', :b2, :b1), 'delvist_fortrudt (udfoldet)');

-- ---------- familie_og_kilde_i_andre_poster · andre_poster_kun_for_vist_saet ----------
SELECT pg_temp.rs_syntetisk(4, 'UPDATE public.source SET titel = ''Eksempelkilden II'' WHERE id = -55631') AS k1 \gset
SELECT pg_temp.rs_lig(pg_temp.rs_hent(NULL, 1)#>>'{raekker,0,andre_poster}', '[{"id": -55631, "type": "source", "findes": true}]', 'kilde i andre_poster');
SELECT pg_temp.rs_gem(4, 'SELECT public.red_tilfoej_partner(-55611, -55601)') AS f1 \gset
SELECT pg_temp.rs_lig(pg_temp.rs_hent(NULL, 1)#>>'{raekker,0,andre_poster}', '[{"id": -55611, "type": "family", "findes": true}]', 'andre_poster_kun_for_vist_saet');
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent(NULL, 1)), format('4:2/0@%s', :f1), 'familie: to sæt i samme handling');

-- ---------- vaaben_linje_og_slaegt_i_andre_poster · kun_saettets_subjekt (ingen hændelse på posten) ----------
SELECT pg_temp.rs_syntetisk(9, 'UPDATE public.slaegt SET navn = ''Eksempelslægten'' WHERE id = -55671; UPDATE public.lineage SET navn = ''Eksempellinjen II'' WHERE id = -55672; DELETE FROM public.coat_of_arms WHERE id = -55673');
SELECT pg_temp.rs_lig(pg_temp.rs_hent(NULL, 1)#>>'{raekker,0,andre_poster}',
  '[{"id": -55673, "type": "coat_of_arms", "findes": false}, {"id": -55672, "type": "lineage", "findes": true}, {"id": -55671, "type": "slaegt", "findes": true}]', 'vaaben_linje_og_slaegt_i_andre_poster');
SELECT set_config('request.headers', jsonb_build_object('x-daa-handling', pg_temp.rs_noegle(10))::text, true), public.begin_change_set('eksempel', 'Eksempel', 'family', -55612), set_config('app.change_set_id', '', true);
SELECT pg_temp.rs_lig(pg_temp.rs_hent(NULL, 1)#>>'{raekker,0,andre_poster}', '[{"id": -55612, "type": "family", "findes": true}]', 'kun_saettets_subjekt');

-- ---------- slettet_post_findes_falsk ----------
SELECT pg_temp.rs_syntetisk(5, 'DELETE FROM public.family WHERE id = -55622');
SELECT pg_temp.rs_lig(pg_temp.rs_hent(NULL, 1)#>>'{raekker,0,andre_poster}', '[{"id": -55622, "type": "family", "findes": false}]', 'slettet_post_findes_falsk');

-- ---------- hoejst_ti_andre_poster (11 familier og en kilde) · summary_ikke_i_svaret ----------
SELECT pg_temp.rs_syntetisk(6, 'UPDATE public.family SET type = ''samliv'' WHERE id BETWEEN -55621 AND -55611; UPDATE public.source SET titel = ''Eksempelkilden III'' WHERE id = -55631') AS s6 \gset
SELECT pg_temp.rs_lig(jsonb_array_length(pg_temp.rs_hent(NULL, 1)#>'{raekker,0,andre_poster}')::text, '10', 'hoejst_ti_andre_poster');
SELECT pg_temp.rs_lig((SELECT summary FROM public.change_set WHERE id = :s6), 'Opsummering-som-ikke-må-ses', 'summary (står på sættet)'),
       pg_temp.rs_lig((pg_temp.rs_hent()::text ~ 'summary|Opsummering')::text, 'false', 'summary_ikke_i_svaret');

-- ---------- tekstfortrydelse_er_egen_raekke: bogteksten trækkes tilbage, og det fortrydes med tekstens egen funktion ----------
SET LOCAL session_replication_role = replica;
INSERT INTO public.narrative(id, subjekt_type, subjekt_id, source_id, tekst, side, privat) VALUES (-55651, 'person', -55601, -55631, 'Eksempeltekst', '1', false);
INSERT INTO private.narrative_legacy_publication(legacy_publication_ref, narrative_id, source_id, baseline_state, baseline_sha256, status, latest_event_id)
  SELECT pg_temp.rs_noegle(700), -55651, -55631, v, encode(extensions.digest(v::text, 'sha256'), 'hex'), 'grandfathered_publication', NULL
    FROM private.narrative_legacy_candidate_publication_state(-55651, -55631, pg_temp.rs_noegle(700)) v;
SET LOCAL session_replication_role = origin;
-- I prod har authenticated EXECUTE, siden kontrakt v2 blev slået til; en frisk base har den ikke.
GRANT EXECUTE ON FUNCTION public.red_tilbagetraek_legacy_narrative(uuid,text,text), public.red_fortryd_person_narrative_publication_event(uuid,text) TO authenticated;
SELECT pg_temp.rs_gem(7, format('SELECT public.red_tilbagetraek_legacy_narrative(%L, %L, ''Eksempelbegrundelse'')', pg_temp.rs_noegle(700),
         private.narrative_legacy_state(pg_temp.rs_noegle(700), false)->>'state_sha256')) AS t1 \gset
SELECT pg_temp.rs_gem(8, format('SELECT public.red_fortryd_person_narrative_publication_event(%L, %L)', (SELECT id FROM private.narrative_publication_event WHERE change_set_id = :t1),
         private.narrative_legacy_state(pg_temp.rs_noegle(700), false)->>'state_sha256')) AS t2 \gset
SELECT pg_temp.rs_lig(pg_temp.rs_kort(pg_temp.rs_hent(NULL, 2)), format('8:1/0@%s 7:1/0@%s', :t2, :t1), 'tekstfortrydelse_er_egen_raekke');

-- ---------- alle_sider_uden_overlap: siderne giver tilsammen det samme som ét kald, for hver sidestørrelse ----------
DO $alle_sider$
DECLARE v_alle text := pg_temp.rs_kort(pg_temp.rs_hent()); v_sider text; v_foer bigint; v jsonb; n int;
BEGIN
  PERFORM pg_temp.rs_lig(cardinality(string_to_array(v_alle, ' '))::text, '9', 'alle_sider_uden_overlap (handlinger)');
  FOR n IN 1..10 LOOP
    v_sider := ''; v_foer := NULL;
    LOOP
      v := pg_temp.rs_hent(v_foer, n);
      v_sider := concat_ws(' ', nullif(v_sider, ''), nullif(pg_temp.rs_kort(v), ''));
      v_foer := (v->>'naeste_foer_id')::bigint;
      EXIT WHEN v_foer IS NULL;
    END LOOP;
    PERFORM pg_temp.rs_lig(v_sider, v_alle, 'alle_sider_uden_overlap (' || n || ' pr. side)');
  END LOOP;
END
$alle_sider$;

-- ---------- Stedernes navneformer: ingen_navneformer · navneformer_gaest_og_medlem_afvist · navneformer_pr_sted ----------
CREATE FUNCTION pg_temp.rs_former() RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  SET LOCAL ROLE authenticated;
  v := public.red_sted_navneformer_alle()::text;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  RETURN v;
END
$f$;
SELECT pg_temp.rs_lig(pg_temp.rs_former(), '{}', 'ingen_navneformer');
SELECT pg_temp.rs_afvist(ARRAY['gaest','uden_profil','medlem'], 'SELECT * FROM public.red_sted_navneformer_alle()', '42501', 'navneformer_gaest_og_medlem_afvist');
INSERT INTO public.place_navneform(id, place_id, navneform, oprindelse) VALUES (-55662, -55641, 'Exempelbye', 'import'), (-55661, -55641, 'Eksempelbye', 'redaktion'), (-55663, -55642, 'Exempelskov', 'import');
SELECT pg_temp.rs_lig(pg_temp.rs_former()::jsonb::text, '{"-55641": ["Eksempelbye", "Exempelbye"], "-55642": ["Exempelskov"]}', 'navneformer_pr_sted');

\o
\echo OK test-redaktion-seneste
ROLLBACK;
