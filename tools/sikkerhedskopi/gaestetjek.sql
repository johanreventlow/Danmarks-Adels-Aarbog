-- Hvad kan en gæst og et almindeligt medlem se? Læser kun. Skriver antal, aldrig navne eller id'er, og fejler, hvis noget
-- skjult kan ses. Bruges ved gendannelse (docs/runbooks/gendan-fra-sikkerhedskopi.md, trin 6).
--
-- PRØVER: rækker, der i DENNE base selv er markeret som skjult (nulevende eller uden svar, private, kladder), og det, der
-- hænger direkte på dem: fakta, forbindelser, familiepladser, tekster, noter, historier, hændelser, billeder og steder i
-- bogen. Og at ingen tabel i public eller private uden læseregel kan læses, heller ikke når adgangen kun gælder en kolonne;
-- en regel, der kun gælder skrivning, tæller ikke. Prøver som gæst, som login uden profil og som et medlem med profil.
--
-- PRØVER IKKE: om nogen burde være skjult, men ikke er markeret; personer, der kun er skjult gennem samme_som eller en
-- familie; påstande, konklusioner og citater; views og andre funktioner; filer i lageret; et medlems egne bogmærker, forslag
-- og profil; redaktørers adgang; og om en læseregel, der findes, er for åben på en tabel, der ikke er nævnt ovenfor.
\set ON_ERROR_STOP on
BEGIN TRANSACTION READ ONLY;
DO $tjek$
DECLARE
  v_rolle text; v_skjult bigint[]; v_medier bigint[]; v_tekster bigint[]; v_n bigint; v_synlige bigint; v_lukkede text[]; v_medlem text; v_sub text; r record;
BEGIN
  SELECT coalesce(array_agg(id), '{}') INTO v_skjult FROM public.person WHERE levende IS DISTINCT FROM false OR privat OR staged;
  SELECT coalesce(array_agg(id), '{}') INTO v_medier FROM public.media
   WHERE NOT maa_publiceres OR upload_status <> 'klar' OR id IN (SELECT objekt_id FROM public.relation
     WHERE rolle = 'afbildet' AND subjekt_type = 'person' AND objekt_type = 'media' AND subjekt_id = ANY(v_skjult));
  SELECT coalesce(array_agg(id), '{}') INTO v_tekster FROM public.narrative
   WHERE privat OR (subjekt_type = 'person' AND subjekt_id = ANY(v_skjult));
  SELECT min(id::text) INTO v_medlem FROM public.profiles WHERE rolle IS DISTINCT FROM 'redaktion';
  -- Tabeller uden en læseregel må ingen af de to kunne læse.
  SELECT coalesce(array_agg(c.oid::regclass::text), '{}') INTO v_lukkede FROM pg_class c
   WHERE c.relkind IN ('r', 'p', 'm') AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace)
     AND (NOT c.relrowsecurity OR NOT EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid AND p.polcmd IN ('r', '*')))
     AND (has_any_column_privilege('anon', c.oid, 'SELECT') OR has_any_column_privilege('authenticated', c.oid, 'SELECT'));
  IF cardinality(v_lukkede) > 0 THEN
    RAISE EXCEPTION 'STOP GAEST: % tabeller uden læseregel kan læses af gæster eller medlemmer', cardinality(v_lukkede);
  END IF;
  FOREACH v_rolle IN ARRAY ARRAY['anon', 'authenticated', 'medlem'] LOOP
    IF v_rolle = 'medlem' AND v_medlem IS NULL THEN
      RAISE NOTICE 'BEMÆRK medlem: basen har intet almindeligt medlem at prøve med';
      CONTINUE;
    END IF;
    -- Gæsten har slet intet login, »authenticated« et uden profil, og »medlem« er et rigtigt medlem fra basen.
    v_sub := CASE v_rolle WHEN 'anon' THEN '' WHEN 'medlem' THEN v_medlem ELSE '00000000-0000-0000-0000-000000000000' END;
    PERFORM set_config('request.jwt.claims', CASE v_sub WHEN '' THEN '' ELSE json_build_object('sub', v_sub)::text END, true),
            set_config('request.jwt.claim.sub', v_sub, true);
    EXECUTE format('SET LOCAL ROLE %I', CASE v_rolle WHEN 'anon' THEN 'anon' ELSE 'authenticated' END);
    SELECT count(*) INTO v_synlige FROM public.person;
    FOR r IN
      SELECT 'nulevende' AS navn, count(*) AS n FROM public.person WHERE levende IS DISTINCT FROM false
      UNION ALL SELECT 'skjulte personer', count(*) FROM public.person WHERE id = ANY(v_skjult)
      UNION ALL SELECT 'fakta om dem', count(*) FROM public.fact WHERE subjekt_type = 'person' AND subjekt_id = ANY(v_skjult)
      UNION ALL SELECT 'forbindelser til dem', count(*) FROM public.relation
        WHERE subjekt_type = 'person' AND subjekt_id = ANY(v_skjult) OR objekt_type = 'person' AND objekt_id = ANY(v_skjult)
      UNION ALL SELECT 'familiepladser', count(*) FROM public.family_member WHERE person_id = ANY(v_skjult)
      UNION ALL SELECT 'tekster', count(*) FROM public.narrative WHERE id = ANY(v_tekster)
      UNION ALL SELECT 'noter', count(*) FROM public.note WHERE privat OR target_type = 'person' AND target_id = ANY(v_skjult)
      UNION ALL SELECT 'historier', count(*) FROM public.story
        WHERE privat OR status <> 'publiceret' OR subjekt_type = 'person' AND subjekt_id = ANY(v_skjult)
      UNION ALL SELECT 'hændelser', count(*) FROM public.haendelse
        WHERE feed_status = 'skjult' OR narrative_id = ANY(v_tekster) OR subjekt_type = 'person' AND subjekt_id = ANY(v_skjult)
      UNION ALL SELECT 'billeder', count(*) FROM public.media WHERE id = ANY(v_medier)
      UNION ALL SELECT 'steder i bogen', count(*) FROM public.public_person_source_coordinates() k WHERE k.person_id = ANY(v_skjult)
    LOOP
      IF r.n > 0 THEN
        RAISE EXCEPTION 'STOP GAEST: % kan se % af det skjulte: %', v_rolle, r.n, r.navn;
      END IF;
    END LOOP;
    RESET ROLE;
    IF v_synlige = 0 THEN
      RAISE EXCEPTION 'STOP GAEST: % ser slet ingen personer, så kontrollen beviser intet', v_rolle;
    END IF;
    RAISE NOTICE 'OK %: ser % personer, 0 nulevende og intet af det skjulte', v_rolle, v_synlige;
  END LOOP;
END
$tjek$;
ROLLBACK;
