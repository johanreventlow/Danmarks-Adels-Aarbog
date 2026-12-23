-- #622 trin 4, del C: rummer de to samlede kald præcis de rækker, en gæst selv kan læse i tabellerne? Køres af koer-blok.zsh i samme
-- transaktion som blokken og af --efter i en READ ONLY-transaktion. Fejler en kontrol under udrulningen, er intet ændret.
-- Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   SSA_GAEST_TOM      gæsten får ingen personer, familier eller sammenkædede poster, eller ingen person er skjult; intet er prøvet
--   SSA_GAEST_FORSKEL  svaret er ikke præcis gæstens egne rækker
--   SSA_GAEST_SKJULT   svaret nævner en person, gæsten ikke kan se
\set ON_ERROR_STOP on
DO $ssa_gaest$
DECLARE v_alle bigint[]; v_synlige bigint[]; v_p jsonb; v_f jsonb; v_naevnt bigint[]; v_skjulte bigint;
BEGIN
  -- Alle id'er læses, før rollen skiftes: kontrollen skal kende de personer, gæsten ikke må se.
  v_alle := ARRAY(SELECT id FROM public.person);
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true);
  SET LOCAL ROLE anon;
  v_p := public.public_slaegt_personer(); v_f := public.public_slaegt_familier();
  v_synlige := ARRAY(SELECT id FROM public.person);
  v_skjulte := cardinality(v_alle) - cardinality(v_synlige);
  IF jsonb_array_length(v_p->'personer') = 0 OR jsonb_array_length(v_f->'familiemedlemmer') = 0 OR jsonb_array_length(v_f->'samme_som') = 0 OR v_skjulte = 0 THEN
    RAISE EXCEPTION 'SSA_GAEST_TOM: der er intet at prøve' USING ERRCODE = '55000';
  END IF;
  -- Målestokken er gæstens egne læsninger, række for række og i samme orden.
  IF v_p->'personer' IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM (SELECT id, visning_navn, visning_fuldt_navn, visning_foedt,
         visning_doed, visning_floruit, visning_titel, koen, privat, levende FROM public.person) x)
     OR v_f->'familiemedlemmer' IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.family_id, x.person_id, x.rolle) FROM (
         SELECT family_id, person_id, rolle, ordinal, konfidens FROM public.family_member) x)
     OR v_f->'samme_som' IS DISTINCT FROM (SELECT jsonb_agg(jsonb_build_object('alias', r.subjekt_id, 'canonical', r.objekt_id) ORDER BY r.id) FROM public.relation r
         WHERE r.rolle = 'samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'
           AND EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = r.id AND c.status = 'afklaret')) THEN
    RAISE EXCEPTION 'SSA_GAEST_FORSKEL: svaret er ikke gæstens egne rækker' USING ERRCODE = '55000';
  END IF;
  v_naevnt := ARRAY(SELECT (x->>'id')::bigint FROM jsonb_array_elements(v_p->'personer') x
    UNION SELECT (x->>'person_id')::bigint FROM jsonb_array_elements(v_f->'familiemedlemmer') x
    UNION SELECT v::bigint FROM jsonb_array_elements(v_f->'samme_som') x, jsonb_each_text(x) e(k, v)
    UNION SELECT (x->>k)::bigint FROM jsonb_array_elements(v_f->'postmarkeringer') x, unnest(ARRAY['subjekt_id', 'objekt_id']) k
    UNION SELECT (x->>'subjekt_id')::bigint FROM unnest(ARRAY['foedenavne', 'foraeldre_ukendt']) k, jsonb_array_elements(v_f->k->'fakta') x);
  IF EXISTS (SELECT unnest(v_naevnt) EXCEPT SELECT unnest(v_synlige)) THEN
    RAISE EXCEPTION 'SSA_GAEST_SKJULT: svaret nævner en person, gæsten ikke kan se' USING ERRCODE = '55000';
  END IF;
  PERFORM set_config('ssaddl.personer', cardinality(v_synlige)::text, true), set_config('ssaddl.skjulte', v_skjulte::text, true),
    set_config('ssaddl.medlemmer', jsonb_array_length(v_f->'familiemedlemmer')::text, true), set_config('ssaddl.samme_som', jsonb_array_length(v_f->'samme_som')::text, true);
  RESET ROLE;
END $ssa_gaest$;
SELECT format(E'ANTAL gaest_personer %s\nANTAL gaest_skjulte %s\nANTAL gaest_medlemmer %s\nANTAL gaest_samme_som %s\nOK gaest: de to kald rummer præcis det, gæsten selv kan læse, og nævner ingen skjult person',
  current_setting('ssaddl.personer'), current_setting('ssaddl.skjulte'), current_setting('ssaddl.medlemmer'), current_setting('ssaddl.samme_som'));
