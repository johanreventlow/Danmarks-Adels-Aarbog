-- Opdigtet præsensliste til tidsprøven (#883, byggeplanens opgave 3). KUN på en lokal engangsbase med
-- tests/sql/reimport-writer-v2-bootstrap.sql indlæst. Alt er opdigtet. Committer.
--   psql -X -q -v ON_ERROR_STOP=1 -v hoveder=100 -v ekstra=150 -d <base> -f tidsproeve-fixtur.sql
-- Person nr. 1 (»P«) er den, der slettes. Hans mærke (Zmk001qx) står i hans egen post og i ni andre posters tekst.
--
-- Gennem de rigtige skrivere: red_authorize_reimport (ÉN godkendelse med hele listen), red_begin_reimport,
-- red_apply_reimport_person_create, red_finalize_reimport; navnene gennem name_completion-kæden (ligeledes én
-- godkendelse); aktiveringen gennem cutover; familierne gennem red_opret_union og red_tilfoej_barn.
-- Sat op direkte (ingen importskriver i denne vej): kilde, skriverprofil, slægt og stamtavleskema, og for hver post
-- record, overskriftsforekomst, anker og en record-placering (person_create kræver den accepterede placering).
\set ON_ERROR_STOP on
SELECT set_config('request.jwt.claim.sub', '15300000-0000-4000-8000-000000000001', false) \g /dev/null

CREATE TEMP TABLE liste(nr int PRIMARY KEY, noegle text, maerke text, navn text, tekst text, persona uuid, placering uuid);
INSERT INTO liste(nr, noegle, maerke, navn, persona)
SELECT i, 'proeve#' || i, 'Zmk' || to_char(i, 'FM000') || 'qx',
       'Testine Zmk' || to_char(i, 'FM000') || 'qx Prøveslægt', gen_random_uuid()
  FROM generate_series(1, :hoveder + :ekstra) i;
-- Posterne: hovedposter ca. 700 tegn, de øvrige ca. 250. P nævnes i ni andre poster (ægtefælle, barn og syv hoveder).
UPDATE liste SET tekst =
  navn || ', f. 1. januar 1700 i Prøveby, købmand. ' ||
  repeat('Opdigtet linje om uddannelse, stillinger og æresbevisninger (é, æ, ø, å). ' || E'\n',
         CASE WHEN nr <= :hoveder THEN 8 ELSE 2 END) ||
  CASE WHEN nr IN (2,3,4,5,6,7,8, :hoveder + 1, 2 * :hoveder + 1)
       THEN 'Gift med eller barn af Testine Zmk001qx Prøveslægt.' ELSE 'Ingen henvisning.' END;

SELECT set_config('tp.hoveder', :'hoveder', false) \g /dev/null

BEGIN;
DO $opsaet$
DECLARE r record; v_cfg jsonb; v_hash text; v_run uuid; v_rendition uuid; v_record uuid; v_occ uuid; v_obs uuid; v_pl uuid;
  v_actor uuid := '15300000-0000-4000-8000-000000000001';
BEGIN
  INSERT INTO public.source(id, titel, udgave, slags) VALUES (-990883, 'Prøvepræsensliste', 'opdigtet', 'DAA-udgave');
  v_cfg := jsonb_build_object('run_key_prefix', 'tp:', 'schema_version', 'fixture-v1', 'extractor_version', 'fixture-v1',
    'rendition_key', 'tp-liste', 'rendition_kind', 'ocr_text', 'rendition_metadata', '{}'::jsonb,
    'observation_extraction_method', 'fixture', 'citation_label_template', 'TP side {page_from}');
  v_hash := private.reimport_canonical_json_sha256(v_cfg);
  INSERT INTO private.reimport_writer_profile(source_id, profile_id, profile_version, profile_sha256, writer_config)
  VALUES (-990883, 'tp-profil', 'fixture-v1', v_hash, v_cfg);
  INSERT INTO public.slaegt(id, navn, sorteringsnavn, slug) VALUES (-990883, 'Prøveslægt', 'Prøveslægt', 'proeveslaegt');
  INSERT INTO public.lineage_scheme(id, slaegt_id, source_id, kind, label) VALUES (-990883, -990883, -990883, 'stamtavle', 'tp');
  INSERT INTO public.lineage_scheme_entry(id, scheme_id, slaegt_id, code, label, sort_order) VALUES (-990883, -990883, -990883, 'A', 'tp', 1);
  INSERT INTO private.extraction_run(source_id, run_key, schema_version, extractor_version, profile_version, input_sha256, manifest)
  VALUES (-990883, 'tp-placering', 'fixture', 'fixture', 'fixture', repeat('d', 64), '{}') RETURNING id INTO v_run;
  INSERT INTO private.source_rendition(source_id, rendition_key, rendition_kind, content_sha256, metadata)
  VALUES (-990883, 'tp-overskrifter', 'ocr_text', repeat('d', 64), '{}') RETURNING id INTO v_rendition;
  FOR r IN SELECT * FROM liste ORDER BY nr LOOP
    INSERT INTO private.source_record(source_id, record_key, record_kind, created_run_id)
    VALUES (-990883, r.noegle, 'person', v_run) RETURNING id INTO v_record;
    INSERT INTO private.source_record_occurrence(rendition_id, occurrence_key, page_from, page_to, char_from, char_to,
      verbatim_text, physical_fingerprint, structural_fingerprint, extraction_run_id)
    VALUES (v_rendition, 'tp-hdr-' || r.nr, 1, 1, 100 * r.nr, 100 * r.nr + 18, 'Overskrift i prøven', repeat('d', 64), repeat('e', 64), v_run)
    RETURNING id INTO v_occ;
    INSERT INTO private.source_record_anchor_event(occurrence_id, source_record_id, decision_status, evidence, version, decided_by, decided_by_name)
    VALUES (v_occ, v_record, 'accepted', jsonb_build_object('fixture', 'tp'), 1, v_actor, 'tidsprøve');
    INSERT INTO private.source_observation(occurrence_id, observation_kind, page_from, page_to, char_from, char_to, verbatim_text,
      quality_status, extraction_method, extraction_run_id)
    VALUES (v_occ, 'header', 1, 1, 100 * r.nr, 100 * r.nr + 18, 'Overskrift i prøven', 'clear', 'fixture', v_run) RETURNING id INTO v_obs;
    v_pl := private.propose_source_record_placement(v_record, -990883, v_obs, jsonb_build_object('fixture', 'tp'), 'tidsprøve');
    PERFORM public.red_decide_source_record_placement(v_pl, 1, 'accepted', jsonb_build_object('fixture', 'tp'));
    UPDATE liste SET placering = v_pl WHERE nr = r.nr;
  END LOOP;
END $opsaet$;
COMMIT;

\echo TP_OPSAET_OK
-- Hele listen i én godkendelse og én batch.
BEGIN;
DO $liste$
DECLARE r record; v_el jsonb := '{}'::jsonb; v_auth uuid; v_batch uuid; v_n int;
  v_hash text := (SELECT profile_sha256 FROM private.reimport_writer_profile WHERE source_id = -990883);
  v_start int := 0;
BEGIN
  FOR r IN SELECT * FROM liste ORDER BY nr LOOP
    v_el := v_el || jsonb_build_object('person-create:' || r.noegle, jsonb_build_object(
      'source_record_key', r.noegle, 'source_id', -990883, 'edition', 'fixture',
      'source_span', jsonb_build_object('char_from', v_start, 'char_to', v_start + char_length(r.tekst)),
      'page_evidence', jsonb_build_object('page_from', 1 + r.nr / 10, 'page_to', 1 + r.nr / 10),
      'verbatim_text', r.tekst, 'verbatim_sha256', encode(extensions.digest(convert_to(r.tekst, 'UTF8'), 'sha256'), 'hex'),
      'source_persona_id', r.persona, 'persona_key', 'tp:' || r.noegle, 'source_record_placement_id', r.placering,
      'placement_role', 'principal_member', 'placement_basis_sha256', repeat('2', 64), 'placement_review_sha256', repeat('3', 64),
      'placement_decision_sha256', repeat('4', 64), 'identity_decision_sha256', repeat('f', 64), 'review_sha256', repeat('1', 64),
      'decision_basis', 'tidsprøve', 'name', r.navn, 'sex', NULL,
      'narrative', jsonb_build_object('text', r.navn || ' er en opdigtet person.', 'source_record_key', r.noegle),
      'source_mentions', '[]'::jsonb, 'persona_mention_links', '[]'::jsonb, 'facts', '[]'::jsonb, 'relations', '[]'::jsonb,
      'families', '[]'::jsonb, 'uncertainties', '[]'::jsonb, 'staged', true, 'rendition_content_sha256', repeat('6', 64)));
    v_start := v_start + char_length(r.tekst) + 1;
  END LOOP;
  SELECT count(*) INTO v_n FROM liste;
  v_auth := public.red_authorize_reimport(repeat('9', 64), repeat('8', 64),
    jsonb_build_object('database_name', current_database(), 'system_identifier', (pg_control_system()).system_identifier::text)::text,
    -990883, 'tp-profil', v_hash, jsonb_build_object('person_creates', v_n, 'source_evidence', 0), v_el,
    gen_random_uuid(), clock_timestamp() + interval '30 minutes');
  v_batch := public.red_begin_reimport(v_auth, repeat('9', 64), repeat('8', 64));
  FOR r IN SELECT * FROM liste ORDER BY nr LOOP
    PERFORM set_config('app.change_set_id', '', true), set_config('app.change_seq', '', true);
    PERFORM public.red_apply_reimport_person_create(v_batch, 'person-create:' || r.noegle, v_el -> ('person-create:' || r.noegle));
  END LOOP;
  IF public.red_finalize_reimport(v_batch) ->> 'status' <> 'finalized' THEN RAISE EXCEPTION 'TP_IKKE_FINALIZED'; END IF;
  PERFORM set_config('tp.batch', v_batch::text, false);
END $liste$;
COMMIT;
\echo TP_LISTE_OK

-- Navnene: name_completion, også hele listen i én godkendelse.
BEGIN;
DO $navne$
DECLARE r record; v_p jsonb := '{}'::jsonb; v_env jsonb; v_auth uuid; v_child uuid; v_n int; v_pay jsonb;
  v_src uuid := current_setting('tp.batch')::uuid;
  v_hash text := (SELECT profile_sha256 FROM private.reimport_writer_profile WHERE source_id = -990883);
  v_auth_src private.reimport_authorization%ROWTYPE;
BEGIN
  SELECT a.* INTO v_auth_src FROM private.reimport_authorization a JOIN private.reimport_batch b ON b.authorization_id = a.id WHERE b.id = v_src;
  FOR r IN SELECT l.*, x.person_id, v_auth_src.authorized_elements -> ('person-create:' || l.noegle) AS payload
             FROM liste l JOIN public.person_external_id x ON x.source_id = -990883 AND x.record_key = l.noegle ORDER BY l.nr LOOP
    v_p := v_p || jsonb_build_object('name-completion:' || r.noegle, jsonb_build_object(
      'source_batch_id', v_src::text, 'source_person_create_element_id', 'person-create:' || r.noegle,
      'person_id', r.person_id::text, 'source_id', -990883, 'edition', 'fixture', 'source_record_key', r.noegle,
      'source_persona_id', r.persona::text, 'name', r.navn, 'source_span', r.payload -> 'source_span',
      'page_evidence', r.payload -> 'page_evidence', 'verbatim_text', r.tekst, 'verbatim_sha256', r.payload ->> 'verbatim_sha256',
      'source_payload_sha256', private.reimport_canonical_json_sha256(r.payload),
      'expected_before', jsonb_build_object('staged', true, 'name_cache_empty', true, 'name_facts', 0),
      'expected_after', jsonb_build_object('name_fact', 1, 'selected_assertion', 1, 'citation', 1, 'conclusion', 1)));
  END LOOP;
  SELECT count(*) INTO v_n FROM liste;
  v_env := public.red_authorize_reimport_name_completion(repeat('7', 64), v_src, repeat('8', 64), repeat('9', 64), -990883,
    'tp-profil', v_hash, jsonb_build_object('name_completions', v_n, 'operations', v_n), v_p);
  v_auth := (v_env ->> 'authorization_id')::uuid;
  PERFORM public.red_preflight_reimport_name_completion(v_auth, v_src, repeat('7', 64), v_p);
  v_child := public.red_begin_reimport_name_completion(v_auth, repeat('7', 64), v_src);
  FOR r IN SELECT * FROM liste ORDER BY nr LOOP
    PERFORM set_config('app.change_set_id', '', true), set_config('app.change_seq', '', true);
    PERFORM public.red_apply_reimport_name_completion(v_child, 'name-completion:' || r.noegle, v_p -> ('name-completion:' || r.noegle));
  END LOOP;
  IF public.red_finalize_reimport_name_completion(v_child) ->> 'status' <> 'finalized' THEN RAISE EXCEPTION 'TP_NAVNE_IKKE_FINALIZED'; END IF;
END $navne$;
COMMIT;
\echo TP_NAVNE_OK

-- Aktivering (personerne bliver synlige). Uden den blokerer personsletningen med »aaben_batch«.
BEGIN;
DO $aktiver$
DECLARE v_batch uuid := current_setting('tp.batch')::uuid; v_auth uuid;
BEGIN
  v_auth := public.red_authorize_reimport_cutover(v_batch, gen_random_uuid(), clock_timestamp() + interval '30 minutes');
  PERFORM set_config('app.change_set_id', '', true), set_config('app.change_seq', '', true);
  IF public.red_activate_reimport_batch(v_batch, v_auth) ->> 'status' <> 'activated' THEN RAISE EXCEPTION 'TP_IKKE_AKTIVERET'; END IF;
END $aktiver$;
COMMIT;
\echo TP_AKTIVERET_OK

-- Familierne: hver hovedperson får en ægtefælle (person hoveder+i), og de første halvtreds et barn.
BEGIN;
DO $familier$
DECLARE i int; v_a bigint; v_b bigint; v_c bigint; v_fam bigint; h int := current_setting('tp.hoveder')::int;
  v_n int := (SELECT count(*) FROM liste);
BEGIN
  FOR i IN 1..h LOOP
    EXIT WHEN h + i > v_n;
    SELECT person_id INTO v_a FROM public.person_external_id WHERE source_id = -990883 AND record_key = 'proeve#' || i;
    SELECT person_id INTO v_b FROM public.person_external_id WHERE source_id = -990883 AND record_key = 'proeve#' || (h + i);
    PERFORM set_config('app.change_set_id', '', true), set_config('app.change_seq', '', true);
    v_fam := public.red_opret_union(v_a, v_b, 'vielse', 1);
    IF 2 * h + i <= v_n THEN
      SELECT person_id INTO v_c FROM public.person_external_id WHERE source_id = -990883 AND record_key = 'proeve#' || (2 * h + i);
      PERFORM set_config('app.change_set_id', '', true), set_config('app.change_seq', '', true);
      PERFORM public.red_tilfoej_barn(v_fam, v_c, 'barn', 'sikker');
    END IF;
  END LOOP;
END $familier$;
COMMIT;
ANALYZE;
\echo TP_FAMILIER_OK
