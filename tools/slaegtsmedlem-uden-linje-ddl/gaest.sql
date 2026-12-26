-- Slægtens medlemmer uden linje: giver de to kald en gæst og en indlogget uden profil netop de medlemmer uden linje, de selv kan se som personer? Køres af
-- koer-blok.zsh i samme transaktion som blokken og af --efter i en READ ONLY-transaktion. Fejler en kontrol under udrulningen, er intet ændret.
-- Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   SUL_GAEST_TOM      gæsten får ingen medlemmer uden linje, eller ingen person er skjult; intet er prøvet
--   SUL_GAEST_FORSKEL  feltet er ikke de rækker, tabellerne giver, eller de øvrige felter er ikke som ventet
--   SUL_GAEST_SKJULT   svaret nævner en person, kalderen ikke kan se
\set ON_ERROR_STOP on
DO $sul_gaest$
DECLARE v_rolle text; v_alle jsonb; v_ventet jsonb; v_p jsonb; v_k jsonb; v_id bigint; v_personer bigint; v_skjulte bigint; v_n integer; v_udeladt integer;
  v_raekker jsonb; v_synlige bigint[];
BEGIN
  SELECT count(*) INTO v_personer FROM public.person;
  -- Alle medlemmer uden linje, læst som ejer uden funktionen, også dem, gæsten ikke må se.
  SELECT coalesce(jsonb_agg(jsonb_build_object('person_id', m.person_id, 'slaegt_id', m.slaegt_id) ORDER BY m.person_id, m.slaegt_id), '[]') INTO v_alle
    FROM public.person_slaegt_membership m
   WHERE m.membership_kind IN ('agnatic', 'editorial') AND (SELECT s.status FROM public.slaegt s WHERE s.id = m.slaegt_id) IN ('active', 'historical')
     AND NOT m.slaegt_id = ANY (ARRAY(SELECT l.slaegt_id FROM public.lineage l JOIN public.person_lineage_membership pl ON pl.lineage_id = l.id
                                       WHERE pl.person_id = m.person_id AND l.slaegt_id IS NOT NULL));
  FOREACH v_rolle IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    PERFORM set_config('request.jwt.claim.sub', CASE v_rolle WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000000' END, true), set_config('request.jwt.claims', '', true);
    EXECUTE format('SET LOCAL ROLE %I', v_rolle);
    -- Målestokken er kalderens egen læsning af persontabellen. Den læses én gang: synligheden afgøres person for person og tager tid.
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id), array_agg(x.id) INTO v_raekker, v_synlige FROM (SELECT id, visning_navn, visning_fuldt_navn, visning_foedt, visning_doed,
      visning_floruit, visning_titel, koen, privat, levende FROM public.person) x;
    v_skjulte := v_personer - coalesce(cardinality(v_synlige), 0);
    SELECT coalesce(jsonb_agg(x ORDER BY (x->>'person_id')::bigint, (x->>'slaegt_id')::bigint), '[]') INTO v_ventet
      FROM jsonb_array_elements(v_alle) x WHERE (x->>'person_id')::bigint = ANY (v_synlige);
    v_n := jsonb_array_length(v_ventet); v_udeladt := jsonb_array_length(v_alle) - v_n;
    IF v_n = 0 OR v_skjulte = 0 THEN RAISE EXCEPTION 'SUL_GAEST_TOM: der er intet at prøve' USING ERRCODE = '55000'; END IF;
    v_p := public.public_slaegt_personer();
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_p->'slaegter_uden_linje') x WHERE NOT coalesce((x->>'person_id')::bigint = ANY (v_synlige), false)) THEN
      RAISE EXCEPTION 'SUL_GAEST_SKJULT: svaret nævner en person, kalderen ikke kan se' USING ERRCODE = '55000';
    END IF;
    IF v_p->'slaegter_uden_linje' IS DISTINCT FROM v_ventet OR (SELECT count(*) FROM jsonb_object_keys(v_p)) <> 3 OR v_p->>'version' <> '1'
       OR v_p->'personer' IS DISTINCT FROM v_raekker THEN
      RAISE EXCEPTION 'SUL_GAEST_FORSKEL: hele slægtens svar er ikke det ventede' USING ERRCODE = '55000';
    END IF;
    -- Kredsen for op til tyve af dem: feltet er kredsens egne personer, og de seksten øvrige felter er der stadig.
    FOR v_id IN SELECT DISTINCT (x->>'person_id')::bigint FROM jsonb_array_elements(v_ventet) x ORDER BY 1 LIMIT 20 LOOP
      v_k := public.public_person_kreds(v_id);
      IF (SELECT count(*) FROM jsonb_object_keys(v_k)) <> 17 OR v_k->>'version' <> '1' OR v_k->'slaegter_uden_linje' IS DISTINCT FROM
           (SELECT jsonb_agg(x ORDER BY (x->>'person_id')::bigint, (x->>'slaegt_id')::bigint) FROM jsonb_array_elements(v_ventet) x
             WHERE v_k->'personer' @> jsonb_build_array(jsonb_build_object('id', x->'person_id'))) THEN
        RAISE EXCEPTION 'SUL_GAEST_FORSKEL: en kreds er ikke den ventede' USING ERRCODE = '55000';
      END IF;
    END LOOP;
    RESET ROLE;
  END LOOP;
  PERFORM set_config('sulddl.uden_linje', v_n::text, true), set_config('sulddl.udeladt', v_udeladt::text, true), set_config('sulddl.skjulte', v_skjulte::text, true);
END $sul_gaest$;
SELECT format(E'ANTAL gaest_uden_linje %s\nANTAL gaest_uden_linje_skjult %s\nANTAL gaest_skjulte_personer %s\nOK gaest: de to kald giver netop de medlemmer uden linje, kalderen selv kan se, og nævner ingen skjult person',
  current_setting('sulddl.uden_linje'), current_setting('sulddl.udeladt'), current_setting('sulddl.skjulte'));
