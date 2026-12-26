-- Fri tekst på vielser: ét opslag som gæst, mens tabellerne er låst. Køres kun af koer-blok.zsh, i samme besked til serveren som politikkerne, så den må
-- kun rumme SQL. Påstandene er valgt af foer.sql. Den fulde kontrol er gaest.sql (--efter). Fejlkoder (ERRCODE 55000), og intet er da ændret:
--   VT_KORT_TOM    der er ingen påstand at slå op
--   VT_KORT_GAEST  gæsten ser ikke netop de påstande, reglen giver
DO $vt_kort$
DECLARE v_ses bigint[] := current_setting('vtddl.ses')::bigint[]; v_skjules bigint[] := current_setting('vtddl.skjules')::bigint[]; v_alle bigint[] := v_ses || v_skjules; v_fik bigint[];
BEGIN
  IF cardinality(v_ses) = 0 THEN RAISE EXCEPTION 'VT_KORT_TOM: ingen påstand at slå op' USING ERRCODE = '55000'; END IF;
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true);
  SET LOCAL ROLE anon;
  v_fik := ARRAY(SELECT a.id FROM public.assertion a WHERE a.id = ANY (v_alle));
  RESET ROLE;
  IF NOT (v_fik @> v_ses AND v_fik <@ v_ses) THEN
    RAISE EXCEPTION 'VT_KORT_GAEST: gæsten ser % af %, der skal ses, og % af %, der skal skjules',
      (SELECT count(*) FROM unnest(v_fik) i WHERE i = ANY (v_ses)), cardinality(v_ses), (SELECT count(*) FROM unnest(v_fik) i WHERE i = ANY (v_skjules)), cardinality(v_skjules) USING ERRCODE = '55000';
  END IF;
END $vt_kort$;
