-- #587 runde 2 (3/12): manifestet til record_persona for Claus (935), DAA 1939 s. 499. KUN LÆSNING (transaktionen
-- rulles tilbage). Køres af tools/587r2-2026-12-03/587r2.zsh --manifest som ejer, fordi foldningen
-- (private.relation_fold_raw_text) og helpost-opslaget ikke kan kaldes gennem den læsende MCP.
-- Skriver intet i basen (BEGIN … ROLLBACK; en temp-tabel kræver en skrivbar transaktion). Skriver to filer: :'ud_manifest' (én JSONL-linje i record_persona_ceremoni.sql's kontrakt) og :'ud_foldet' (den
-- foldede posttekst, som bliver kladden; til kortarket). Alle id'er nedenfor er målt i prod 3/12 og efterprøves her;
-- ceremonien efterprøver dem igen under lås (T_RP_PRE_MANIFEST).
\set QUIET on
\set ON_ERROR_STOP on
\if :{?ud_manifest}
\else
DO $$ BEGIN RAISE EXCEPTION 'R587B_ARGS: -v ud_manifest mangler'; END $$;
\endif
\if :{?ud_foldet}
\else
DO $$ BEGIN RAISE EXCEPTION 'R587B_ARGS: -v ud_foldet mangler'; END $$;
\endif
BEGIN;

CREATE TEMP TABLE r587b ON COMMIT DROP AS
WITH prof AS (
  SELECT writer_config FROM private.reimport_writer_profile
   WHERE source_id=3 AND profile_id='daa-1939-publication-v1'
     AND profile_sha256='dfca126f95f027eb787d8df629728f9d920193ecf9627032d0e7998763692e83'
), rec AS (
  SELECT sr.id, sr.record_key FROM private.source_record sr
   WHERE sr.source_id=3 AND sr.record_key='record-c0e8f5ad-1b06-4b7e-aea5-5aaf7738f968'
), hp AS (
  SELECT rec.id AS record_id, rec.record_key,
         private.record_helpost_observation(rec.id, private.writer_config_helpost_kind(prof.writer_config)) AS obs
    FROM rec, prof
)
SELECT hp.record_id, hp.record_key, hp.obs, o.occurrence_id, occ.verbatim_text AS occ_text,
       m.id AS mention_id, m.verbatim_text AS mention_text,
       btrim((private.relation_fold_raw_text(occ.verbatim_text)).folded) AS foldet
  FROM hp
  JOIN private.source_observation o ON o.id=hp.obs
  JOIN private.source_record_occurrence occ ON occ.id=o.occurrence_id
  JOIN private.source_mention m ON m.observation_id=hp.obs;

DO $g$
DECLARE r record; v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM r587b;
  IF v_n<>1 THEN RAISE EXCEPTION 'R587B_FORUDSAETNING: % rækker for posten (forventet 1: én helpost, én mention)', v_n; END IF;
  SELECT * INTO r FROM r587b;
  IF r.obs<>'bd598402-0052-44dc-b201-f8124fc6a24f'::uuid OR r.occurrence_id<>'25da9c75-27ba-4d38-9e96-5d1c7bc31c83'::uuid
     OR r.mention_id<>'6d15926b-df21-4734-84d6-186973431c94'::uuid THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: helpost/forekomst/mention er ikke de målte';
  END IF;
  IF coalesce(r.foldet,'')='' OR r.foldet NOT LIKE 'Hr. Claus, var 1320 Foged%' THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: den foldede tekst er ikke Claus'' post';
  END IF;
  IF EXISTS (SELECT 1 FROM private.narrative_record_publication WHERE source_record_id=r.record_id)
     OR EXISTS (SELECT 1 FROM private.source_record_placement WHERE source_record_id=r.record_id) THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: posten har allerede en binding eller placering';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=935 AND levende IS FALSE)
     OR (SELECT count(*) FROM public.person_external_id WHERE person_id=935 AND source_id=3)<>1 THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: person 935 er ikke afdød med én 1939-id';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
                  AND subjekt_id=935 AND objekt_id=13) THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: 935 samme_som 13 mangler';
  END IF;
  IF EXISTS (SELECT 1 FROM public.narrative n JOIN private.narrative_legacy_publication l ON l.narrative_id=n.id
              WHERE n.subjekt_type='person' AND n.subjekt_id=935 AND l.source_id=3) THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: 935 har en legacy-tekst i 1939 (manifestet siger ingen)';
  END IF;
  IF EXISTS (SELECT 1 FROM private.source_persona sp WHERE sp.source_id=3 AND sp.persona_key='1939:'||r.record_key)
     OR EXISTS (SELECT 1 FROM private.source_persona_mention WHERE mention_id=r.mention_id) THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: posten har allerede en persona';
  END IF;
  -- Placementen som Henriks (934, §32) og Volrads (932): linjeoverskrift + slægtled »III.« fra header-1939-v1.
  IF (SELECT count(*) FROM private.source_observation o JOIN private.extraction_run er ON er.id=o.extraction_run_id
        JOIN private.source_record_occurrence occ ON occ.id=o.occurrence_id
       WHERE er.source_id=3 AND er.run_key='header-1939-v1'
         AND occ.rendition_id=(SELECT rendition_id FROM private.source_record_occurrence WHERE id=r.occurrence_id)
         AND ((o.id='967348dc-9229-55d0-bcb1-4c9ac31e1319' AND o.observation_kind='header_linje')
           OR (o.id='cb704b22-bd22-57b3-b6b3-efe26fbe3fe4' AND o.observation_kind='header_slaegtled')))<>2 THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: overskrifterne er ikke de målte';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.lineage_scheme s JOIN public.lineage_scheme_entry e ON e.scheme_id=s.id
                  WHERE s.source_id=3 AND s.kind='stamtavle' AND e.id=57) THEN
    RAISE EXCEPTION 'R587B_FORUDSAETNING: linjeskemaets entry 57 findes ikke i 1939';
  END IF;
END $g$;

\pset format unaligned
\pset tuples_only on
\o :ud_manifest
SELECT jsonb_build_object(
  'alias_person_id', 13,
  'foldet_sha256', encode(sha256(convert_to(foldet,'UTF8')),'hex'),
  'helpost_observation_id', obs,
  'kort', 'K1',
  'legacy_narrative_id', NULL,
  'legacy_status_foer', NULL,
  'linje', 1,
  'mention_id', mention_id,
  'mention_text_sha256', encode(sha256(convert_to(mention_text,'UTF8')),'hex'),
  'person_id', 935,
  'placement', jsonb_build_object(
    'generation_label_raw', 'III',
    'generation_local', 3,
    'header_ids', jsonb_build_object('linje','967348dc-9229-55d0-bcb1-4c9ac31e1319',
                                     'slaegtled','cb704b22-bd22-57b3-b6b3-efe26fbe3fe4'),
    'human_header_levels', '[]'::jsonb,
    'kuld_label', NULL,
    'section_path', jsonb_build_array('header:21','header:2490'),
    'scheme_entry_id', 57),
  'record_key', record_key)::text
FROM r587b;
\o :ud_foldet
SELECT foldet FROM r587b;
\o
ROLLBACK;
