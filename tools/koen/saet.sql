-- Sætter det læste køn på bogens personer (issue #1012), ét ændringssæt gennem red_set_koen.  Køres af koer.zsh i én transaktion, før aegtefaeller.sql.
-- Kræver psql-variablen liste: en JSON-liste af {"import_key": ..., "saettes": {persona_key: "mand"|"kvinde"}, "ikke_sat": [persona_key, ...]}.
-- Kun tomt køn og kun afdøde.  Rapporten har antal og person-id'er, aldrig navne.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '10min';
SELECT id AS redaktoer_uid FROM public.profiles WHERE rolle = 'redaktion' \gset
SELECT set_config('request.jwt.claim.sub', :'redaktoer_uid', true) \g /dev/null

CREATE TEMP TABLE koen_navne ON COMMIT DROP AS SELECT id, visning_efternavn, visning_fuldt_navn FROM public.person;
CREATE TEMP TABLE koen_liste ON COMMIT DROP AS
SELECT b->>'import_key' AS import_key, p.key AS persona_key, p.koen, s.canonical_person_id AS person_id
  FROM jsonb_array_elements(:'liste'::jsonb) b LEFT JOIN LATERAL (
         SELECT key, value AS koen FROM jsonb_each_text(b->'saettes') UNION ALL SELECT value, NULL FROM jsonb_array_elements_text(b->'ikke_sat')) p ON true
  LEFT JOIN private.creation_import i ON i.import_key = b->>'import_key'
  LEFT JOIN private.source_persona sp ON sp.source_id = i.source_id AND sp.persona_key = p.key
  LEFT JOIN private.source_persona_identity s ON s.source_persona_id = sp.id AND s.decision_status = 'accepted';

-- Udfald pr. person, beregnet før første skrivning.  Et køn modsiges af samme person i en anden post eller bog og af en ægtefælle med samme køn.
CREATE TEMP TABLE koen_bog ON COMMIT DROP AS
WITH RECURSIVE l AS (SELECT person_id, min(koen) AS koen, count(DISTINCT koen) AS n FROM koen_liste WHERE person_id IS NOT NULL AND koen IS NOT NULL GROUP BY person_id),
 kendt AS (SELECT p.id, coalesce(p.koen, l.koen) AS koen FROM public.person p LEFT JOIN l ON l.person_id = p.id),
 ens AS (SELECT subjekt_id AS a, objekt_id AS b FROM public.relation WHERE rolle = 'samme_som' AND subjekt_type = 'person' AND objekt_type = 'person'),
 par AS (SELECT a, b FROM ens UNION SELECT b, a FROM ens),
 gruppe AS (SELECT l.person_id AS a, l.person_id AS b FROM l UNION SELECT g.a, par.b FROM gruppe g JOIN par ON par.a = g.b)
SELECT l.person_id, l.koen, CASE
    WHEN p.koen IS NOT NULL AND p.koen <> l.koen THEN 'har_andet_koen'
    WHEN p.koen IS NOT NULL THEN 'har_samme_koen'
    WHEN p.levende IS DISTINCT FROM false THEN 'kan_vaere_nulevende'
    WHEN l.n > 1 OR EXISTS (SELECT 1 FROM gruppe g JOIN kendt k ON k.id = g.b WHERE g.a = l.person_id AND k.koen IN ('mand','kvinde') AND k.koen <> l.koen) THEN 'samme_person_modsiger'
    WHEN EXISTS (SELECT 1 FROM public.family_member a JOIN public.family_member b ON b.family_id = a.family_id AND b.rolle = 'partner' AND b.person_id <> a.person_id
                   JOIN kendt k ON k.id = b.person_id WHERE a.person_id = l.person_id AND a.rolle = 'partner' AND k.koen = l.koen) THEN 'aegtefaelle_modsiger'
    ELSE 'saettes' END AS udfald
  FROM l JOIN public.person p ON p.id = l.person_id;

DO $$
DECLARE r record; v_n int;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'KOEN_FEJL: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM koen_liste GROUP BY import_key HAVING count(person_id) = 0) THEN
    RAISE EXCEPTION 'KOEN_FEJL: ingen af en bogs poster findes i databasen; er listen og importnøglen rigtige?'; END IF;
  SELECT count(*) INTO v_n FROM koen_bog WHERE udfald = 'saettes';
  IF v_n > 0 THEN
    PERFORM begin_change_set('red_set_koen', format('Køn læst i bøgerne (%s personer)', v_n), NULL, NULL);
    FOR r IN SELECT person_id, koen FROM koen_bog WHERE udfald = 'saettes' ORDER BY person_id LOOP PERFORM red_set_koen(r.person_id, r.koen); END LOOP;
  END IF;
  IF EXISTS (SELECT 1 FROM koen_bog b JOIN public.person p ON p.id = b.person_id WHERE b.udfald = 'saettes' AND p.koen IS DISTINCT FROM b.koen) THEN
    RAISE EXCEPTION 'KOEN_FEJL: en person fik ikke det ventede køn'; END IF;
END $$;

SELECT jsonb_pretty(jsonb_build_object('change_set_id', nullif(current_setting('app.change_set_id', true), ''),
    'poster_uden_person', (SELECT count(*) FROM koen_liste WHERE person_id IS NULL AND persona_key IS NOT NULL),
    'udfald', (SELECT jsonb_object_agg(udfald, n) FROM (SELECT udfald, count(*) AS n FROM koen_bog GROUP BY 1) t),
    'person_id', (SELECT jsonb_object_agg(udfald, ider) FROM (SELECT udfald, jsonb_agg(person_id ORDER BY person_id) AS ider FROM koen_bog
                    WHERE udfald NOT IN ('saettes', 'har_samme_koen') GROUP BY 1) t))) AS "BOGENS PERSONER";
