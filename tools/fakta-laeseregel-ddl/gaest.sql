-- Læsereglen for fakta: virker de fem tabeller for gæst og medlem, og er de tilbagetrukne fakta væk? Køres af koer-blok.zsh i samme
-- transaktion som blokken og af --efter i en READ ONLY-transaktion. Fejler en kontrol under udrulningen, er intet ændret.
-- En tabt EXECUTE-ret viser sig her som »permission denied for function«. Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   FL_GAEST_TOM      kalderen ser ingen fakta; intet er prøvet
--   FL_GAEST_FORSKEL  kalderen ser ikke præcis de synlige fakta, der ikke er trukket tilbage
--   FL_GAEST_LAEK     kalderen kan læse noget om et tilbagetrukket faktum
\set ON_ERROR_STOP on
DO $fl_gaest$
DECLARE v_skjult bigint[]; v_paastande bigint[]; v_ventet bigint; v_kalder text; v_fakta bigint; v_laek bigint;
BEGIN
  -- Læses, før rollen skiftes: kontrollen skal kende det, kalderen ikke må se.
  v_skjult := ARRAY(SELECT target_id FROM public.conclusion WHERE target_type = 'fact' AND status = 'tilbagetrukket');
  v_paastande := ARRAY(SELECT id FROM public.assertion WHERE target_type = 'fact' AND target_id = ANY (v_skjult));
  SELECT count(*) INTO v_ventet FROM public.fact f WHERE public.entitet_offentlig(f.subjekt_type, f.subjekt_id) AND NOT f.id = ANY (v_skjult);
  FOREACH v_kalder IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true),
      set_config('request.jwt.claims', '', true);
    EXECUTE format('SET LOCAL ROLE %I', v_kalder);
    SELECT count(*) INTO v_fakta FROM public.fact;
    SELECT (SELECT count(*) FROM public.fact WHERE id = ANY (v_skjult))
         + (SELECT count(*) FROM public.assertion WHERE target_type = 'fact' AND target_id = ANY (v_skjult))
         + (SELECT count(*) FROM public.conclusion WHERE target_type = 'fact' AND target_id = ANY (v_skjult))
         + (SELECT count(*) FROM public.citation WHERE assertion_id = ANY (v_paastande))
         + (SELECT count(*) FROM public.note WHERE target_type = 'fact' AND target_id = ANY (v_skjult)) INTO v_laek;
    RESET ROLE;
    IF v_fakta = 0 THEN RAISE EXCEPTION 'FL_GAEST_TOM: % ser ingen fakta', v_kalder USING ERRCODE = '55000'; END IF;
    IF v_laek <> 0 THEN RAISE EXCEPTION 'FL_GAEST_LAEK: % læser % rækker om tilbagetrukne fakta', v_kalder, v_laek USING ERRCODE = '55000'; END IF;
    IF v_fakta <> v_ventet THEN RAISE EXCEPTION 'FL_GAEST_FORSKEL: % ser % fakta, ventet %', v_kalder, v_fakta, v_ventet USING ERRCODE = '55000'; END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('flddl.synlige', v_ventet::text, true), set_config('flddl.skjulte', cardinality(v_skjult)::text, true);
END $fl_gaest$;
SELECT format(E'ANTAL gaest_fakta %s\nANTAL tilbagetrukne_fakta %s\nOK gaest: gæst og medlem læser de fem tabeller og intet om tilbagetrukne fakta',
  current_setting('flddl.synlige'), current_setting('flddl.skjulte'));
