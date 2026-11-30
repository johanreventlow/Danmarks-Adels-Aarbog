-- #422: måling af publiceringsgaten og brugerne af placement-viewene, før og efter blokken publiceringsgate-opslag.
-- KUN LÆSNING (read only-transaktion, rulles tilbage). Udskriver kun tider og antal — ingen personværdier.
-- Kør: psql -X -v ON_ERROR_STOP=1 [-v intern=0] -d <base> -f tests/sql/maal-publiceringsgate.sql
-- Hver måling køres 3 gange; tallet er EXPLAIN ANALYZE's »Execution Time« (server-tid, uden netværk).
-- intern=1 (standard) måler også de interne hel-scan-brugere (membership_set, headerkontrol, personadetalje), som er
-- tunge (headerkontrollen ~30 s pr. kørsel); i prod køres med -v intern=0.
\set ON_ERROR_STOP on
\if :{?intern}
\else
\set intern 1
\endif
BEGIN READ ONLY;
SET LOCAL statement_timeout = '900s';
SELECT set_config('daa.maal_intern', :'intern', true);

DO $maal$
DECLARE
  v_n bigint; v_ids text; v_bid text; v_kilde bigint; v_persona uuid; v_red uuid;
  v_plan json; v_ms numeric[]; i int;
  m record;
  v_maal text[][] := '{}';   -- rækker af {navn, rolle ('' = ejer), sql}
BEGIN
  SELECT count(*) INTO v_n FROM public.narrative n
    JOIN private.narrative_record_publication b ON b.narrative_id=n.id AND b.status='published'
   WHERE n.subjekt_type='person';
  RAISE NOTICE 'MAAL publicerede person-narrativer: %', v_n;

  -- Id-mængderne bestemmes som anon (det, en gæst ser).
  SET LOCAL ROLE anon;
  SELECT 'ARRAY['||coalesce(string_agg(id::text, ',' ORDER BY id),'')||']::bigint[]' INTO v_ids FROM public.person;
  SELECT 'ARRAY['||coalesce(string_agg(p, ','),'')||']::bigint[]' INTO v_bid
    FROM (SELECT DISTINCT n.subjekt_id::text AS p FROM public.narrative n WHERE n.subjekt_type='person'
           ORDER BY 1 LIMIT 50) s;
  RESET ROLE;

  v_maal := v_maal || ARRAY[
    ARRAY['gate: alle publicerede narrativer', '',
      'SELECT count(public.person_daa_narrative_publication_allowed(n.id)) FROM public.narrative n
         JOIN private.narrative_record_publication b ON b.narrative_id=n.id AND b.status=''published''
        WHERE n.subjekt_type=''person'''],
    ARRAY['anon: bio_v2, alle synlige personer', 'anon',
      format('SELECT count(*) FROM public.public_person_bio_source_versions_v2(%s)', v_ids)],
    ARRAY['anon: bio_v2, 50 personer med narrativ', 'anon',
      format('SELECT count(*) FROM public.public_person_bio_source_versions_v2(%s)', v_bid)],
    ARRAY['anon: haendelse_feed, første side', 'anon',
      'SELECT public.public_haendelse_feed(NULL, 150, 1000) IS NOT NULL'],
    ARRAY['anon: koordinater samlet', 'anon',
      'SELECT jsonb_array_length(public.public_person_source_coordinates_samlet())'],
    ARRAY['anon: person_facts, 50 personer', 'anon',
      format('SELECT count(*) FROM public.public_person_facts(%s)', v_bid)]];
  IF current_setting('daa.maal_intern') = '1' THEN
  FOR v_kilde IN SELECT s.id FROM public.source s WHERE s.slags='DAA-udgave' ORDER BY s.id LOOP
    v_maal := v_maal || ARRAY[
      ARRAY[format('membership_set kilde %s', v_kilde), '', format('SELECT private.placement_membership_set(%s)', v_kilde)],
      ARRAY[format('header_violations kilde %s', v_kilde), '',
            format('SELECT count(*) FROM private.placement_header_violations(%s)', v_kilde)]];
  END LOOP;

  -- Persona med flest accepterede placements; som redaktør (rollegaten kræver jwt.claim.sub).
  SELECT pp.source_persona_id INTO v_persona FROM private.source_persona_placement_current pp
   WHERE pp.decision_status='accepted' GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1;
  SELECT p.id INTO v_red FROM public.profiles p WHERE p.rolle='redaktion' ORDER BY p.id LIMIT 1;
  IF v_persona IS NOT NULL AND v_red IS NOT NULL THEN
    PERFORM set_config('request.jwt.claim.sub', v_red::text, true);
    v_maal := v_maal || ARRAY[ARRAY['redaktør: source_persona_detail', 'authenticated',
      format('SELECT public.red_source_persona_detail(%L::uuid)', v_persona)]];
  ELSE
    RAISE NOTICE 'MAAL redaktør: source_persona_detail | sprunget over (ingen persona eller redaktør)';
  END IF;
  END IF;

  FOR m IN SELECT v_maal[k][1] AS navn, v_maal[k][2] AS rolle, v_maal[k][3] AS sql
             FROM generate_subscripts(v_maal, 1) k LOOP
    v_ms := '{}';
    FOR i IN 1..3 LOOP
      IF m.rolle <> '' THEN EXECUTE format('SET LOCAL ROLE %I', m.rolle); END IF;
      EXECUTE 'EXPLAIN (ANALYZE, TIMING OFF, FORMAT JSON) ' || m.sql INTO v_plan;
      RESET ROLE;
      v_ms := v_ms || round((v_plan->0->>'Execution Time')::numeric, 1);
    END LOOP;
    RAISE NOTICE 'MAAL % | % ms', rpad(m.navn, 40), array_to_string(v_ms, ' / ');
  END LOOP;
END $maal$;

ROLLBACK;
