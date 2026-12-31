-- Navneformer: genberegn de viste navne efter blokken, i samme transaktion. -v forventet=<antal>, eller -v forventet=maal i generalprøven.
-- Rammer de personer, hvis gemte navn ikke følger den nye regel, og kræver bagefter, at netop de har mistet det tilføjede slægtsnavn, at intet andet på
-- nogen person er ændret, og at antallet er det ventede. Ellers fejler den, og alt rulles tilbage.
--   NF_GENBEREGN_INDHOLD  en person er ændret på en anden måde end ventet
--   NF_GENBEREGN_LOG      ændringsloggen er ændret
--   NF_GENBEREGN_ANTAL    antallet er et andet end det ventede
-- LISTE-linjerne bærer navne, måske på nulevende: koer-blok.zsh skriver dem kun til filen i ~/.private.
\set ON_ERROR_STOP on
SELECT set_config('nf.forventet', :'forventet', true) AS forventet;
CREATE TEMP TABLE nf_foer ON COMMIT DROP AS SELECT p.id, to_jsonb(p) AS r FROM public.person p;
CREATE TEMP TABLE nf_log ON COMMIT DROP AS SELECT (SELECT count(*) FROM public.change_set) AS saet, (SELECT count(*) FROM public.change_event) AS poster;
CREATE TEMP TABLE nf_ramt ON COMMIT DROP AS
  SELECT p.id FROM public.person p CROSS JOIN LATERAL private.person_slaegtsnavn(p.id) s
   WHERE p.visning_efternavn IS NOT NULL AND private.slaegtsnavn_i_navn(p.visning_navn, s.former);
DO $nf_genberegn$
DECLARE v_id bigint; v_n int; v_forventet text := current_setting('nf.forventet');
BEGIN
  FOR v_id IN SELECT id FROM nf_ramt ORDER BY id LOOP PERFORM public.regen_person_visning(v_id); END LOOP;
  SELECT count(*) INTO v_n FROM nf_foer f FULL JOIN public.person p USING (id) LEFT JOIN nf_ramt k USING (id)
   WHERE to_jsonb(p) IS DISTINCT FROM CASE WHEN k.id IS NULL THEN f.r
           ELSE f.r || jsonb_build_object('visning_efternavn', NULL, 'visning_fuldt_navn', f.r->'visning_navn') END;
  IF v_n > 0 THEN RAISE EXCEPTION 'NF_GENBEREGN_INDHOLD: % personer er ændret på en anden måde end ventet', v_n USING ERRCODE = '55000'; END IF;
  IF (SELECT (saet, poster) FROM nf_log) IS DISTINCT FROM ((SELECT count(*) FROM public.change_set), (SELECT count(*) FROM public.change_event)) THEN
    RAISE EXCEPTION 'NF_GENBEREGN_LOG: ændringsloggen er ændret' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM nf_ramt;
  IF v_forventet <> 'maal' AND v_n <> v_forventet::int THEN RAISE EXCEPTION 'NF_GENBEREGN_ANTAL: % personer, ventet %', v_n, v_forventet USING ERRCODE = '55000'; END IF;
END $nf_genberegn$;
SELECT 'LISTE ' || f.id || ' | ' || (f.r->>'visning_fuldt_navn') || ' | ' || p.visning_fuldt_navn FROM nf_ramt JOIN nf_foer f USING (id) JOIN public.person p USING (id) ORDER BY f.id;
SELECT 'ANTAL genberegnet ' || count(*) FROM nf_ramt;
SELECT 'OK genberegn: kun de viste navne er ændret, og de har kun mistet gentagelsen';
