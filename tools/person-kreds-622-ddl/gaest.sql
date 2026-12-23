-- #622 trin 4, del B: ser en gæst det samme som før, og rummer kredsen kun det, gæsten selv kan læse? Køres to gange i samme transaktion af
-- koer-blok.zsh: før og efter blokken (eller tilbagerulningen). Første gang gemmes et fingeraftryk af hele koordinatsvaret; anden gang skal
-- det være ens. Er de nye funktioner der anden gang, prøves desuden et fast udsnit af kredse. Fejler en kontrol, er intet ændret.
-- Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   PKR_GAEST_TOM            gæsten får ingen koordinater
--   PKR_GAEST_FORSKEL        koordinatsvaret er ikke ens før og efter
--   PKR_GAEST_UDSNIT         udsnittet har ingen synlige eller skjulte personer, familiemedlemskaber eller koordinater; intet er prøvet
--   PKR_GAEST_SKJULT         en person, gæsten ikke kan se, giver et svar
--   PKR_GAEST_KREDS_MANGLER  en person, gæsten kan se, giver intet svar eller et svar uden personen selv
--   PKR_GAEST_LAEK           en kreds rummer en person, et familiemedlemskab eller en koordinatrække, gæsten ikke selv kan læse
\set ON_ERROR_STOP on
DO $pkr_gaest$
DECLARE
  v_n bigint; v_m text; v_alle bigint[]; v_synlige bigint[]; v_udsnit bigint[]; v_skjulte bigint[]; v_id bigint; v_svar jsonb;
  v_personer jsonb[] := '{}'; v_medlemmer jsonb[] := '{}'; v_koord jsonb[] := '{}';
BEGIN
  -- Alle id'er læses, før rollen skiftes: udsnittet skal også rumme personer, gæsten ikke må se.
  v_alle := ARRAY(SELECT id FROM public.person);
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true);
  SET LOCAL ROLE anon;
  SELECT count(*), md5(coalesce(string_agg(to_jsonb(k)::text, E'\n' ORDER BY k.person_id, k.source_id), '')) INTO v_n, v_m
    FROM public.public_person_source_coordinates() k;
  IF v_n = 0 THEN RAISE EXCEPTION 'PKR_GAEST_TOM: gæsten får ingen koordinater' USING ERRCODE = '55000'; END IF;
  PERFORM set_config('pkrddl.antal', v_n::text, true);
  IF coalesce(current_setting('pkrddl.gaest', true), '') = '' THEN
    PERFORM set_config('pkrddl.gaest', v_m, true);
  ELSE
    IF current_setting('pkrddl.gaest', true) <> v_m THEN
      RAISE EXCEPTION 'PKR_GAEST_FORSKEL: en gæst får ikke det samme før og efter' USING ERRCODE = '55000';
    END IF;
    PERFORM set_config('pkrddl.gaest_ens', 'ja', true);
    IF to_regprocedure('public.public_person_kreds(bigint)') IS NOT NULL THEN
      -- Fast udsnit: 40 synlige og 20 skjulte, ordnet efter md5 af id'et. Synlig = gæsten kan selv læse rækken.
      v_synlige := ARRAY(SELECT id FROM public.person);
      v_udsnit := ARRAY(SELECT i FROM unnest(v_synlige) i ORDER BY md5(i::text) LIMIT 40);
      v_skjulte := ARRAY(SELECT i FROM unnest(v_alle) i WHERE NOT i = ANY(v_synlige) ORDER BY md5(i::text) LIMIT 20);
      IF cardinality(v_udsnit) = 0 OR cardinality(v_skjulte) = 0 THEN
        RAISE EXCEPTION 'PKR_GAEST_UDSNIT: udsnittet mangler synlige eller skjulte personer' USING ERRCODE = '55000';
      END IF;
      FOREACH v_id IN ARRAY v_skjulte LOOP
        IF public.public_person_kreds(v_id) IS NOT NULL THEN
          RAISE EXCEPTION 'PKR_GAEST_SKJULT: en skjult person giver et svar' USING ERRCODE = '55000';
        END IF;
      END LOOP;
      FOREACH v_id IN ARRAY v_udsnit LOOP
        v_svar := public.public_person_kreds(v_id);
        IF v_svar IS NULL OR NOT v_svar->'personer' @> jsonb_build_array(jsonb_build_object('id', v_id)) THEN
          RAISE EXCEPTION 'PKR_GAEST_KREDS_MANGLER: en synlig person mangler i svaret' USING ERRCODE = '55000';
        END IF;
        v_personer := v_personer || ARRAY(SELECT jsonb_array_elements(v_svar->'personer'));
        v_medlemmer := v_medlemmer || ARRAY(SELECT jsonb_array_elements(v_svar->'familiemedlemmer'));
        v_koord := v_koord || ARRAY(SELECT jsonb_array_elements(v_svar->'koordinater'));
      END LOOP;
      IF cardinality(v_medlemmer) = 0 OR cardinality(v_koord) = 0 THEN
        RAISE EXCEPTION 'PKR_GAEST_UDSNIT: udsnittet mangler familiemedlemskaber eller koordinater' USING ERRCODE = '55000';
      END IF;
      -- Målestokken er gæstens egne læsninger. er_barn er regnet ud i funktionen og findes ikke i tabellen.
      IF EXISTS (SELECT u - 'er_barn' FROM unnest(v_personer) u
                 EXCEPT SELECT to_jsonb(x) FROM (SELECT p.id, p.visning_navn, p.visning_fuldt_navn, p.visning_foedt, p.visning_doed,
                   p.visning_floruit, p.visning_titel, p.koen, p.privat, p.levende FROM public.person p) x)
         OR EXISTS (SELECT u FROM unnest(v_medlemmer) u
                 EXCEPT SELECT to_jsonb(x) FROM (SELECT m.family_id, m.person_id, m.rolle, m.ordinal, m.konfidens FROM public.family_member m) x)
         OR EXISTS (SELECT u FROM unnest(v_koord) u
                 EXCEPT SELECT to_jsonb(k) FROM public.public_person_source_coordinates() k) THEN
        RAISE EXCEPTION 'PKR_GAEST_LAEK: en kreds rummer noget, gæsten ikke selv kan læse' USING ERRCODE = '55000';
      END IF;
      PERFORM set_config('pkrddl.kredse', cardinality(v_udsnit)::text, true), set_config('pkrddl.skjulte', cardinality(v_skjulte)::text, true),
        set_config('pkrddl.personer', cardinality(v_personer)::text, true), set_config('pkrddl.medlemmer', cardinality(v_medlemmer)::text, true),
        set_config('pkrddl.koordinater', cardinality(v_koord)::text, true);
    END IF;
  END IF;
  RESET ROLE;
END $pkr_gaest$;
SELECT 'ANTAL gaest_koordinater ' || current_setting('pkrddl.antal');
SELECT 'OK gaest: en gæst får præcis de samme slægtled og bognumre før og efter' WHERE coalesce(current_setting('pkrddl.gaest_ens', true), '') = 'ja';
SELECT format(E'ANTAL gaest_kredse %s\nANTAL gaest_skjulte %s\nANTAL gaest_kreds_personer %s\nANTAL gaest_kreds_medlemmer %s\nANTAL gaest_kreds_koordinater %s\nOK gaest_kreds: kredsene rummer kun det, gæsten selv kan læse, og skjulte personer giver intet svar',
    current_setting('pkrddl.kredse', true), current_setting('pkrddl.skjulte', true), current_setting('pkrddl.personer', true),
    current_setting('pkrddl.medlemmer', true), current_setting('pkrddl.koordinater', true))
  WHERE coalesce(current_setting('pkrddl.kredse', true), '') <> '';
