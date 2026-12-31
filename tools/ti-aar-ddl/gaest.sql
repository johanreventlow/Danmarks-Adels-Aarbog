-- Ti år efter dødsfaldet: får gæst og medlem alle de personer, de må se, og intet om de skjulte? Køres af koer-blok.zsh --efter og i generalprøven, i en
-- READ ONLY-transaktion. Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   TA_GAEST_TOM      kalderen ser ingen personer; intet er prøvet
--   TA_GAEST_FORSKEL  kalderen ser ikke præcis de personer, reglen giver
--   TA_GAEST_LAEK     kalderen kan læse et faktum, en forbindelse, en biografi, en hændelse eller en vielse om en skjult person
\set ON_ERROR_STOP on
DO $ta_gaest$
DECLARE v_skjult bigint[]; v_ventet bigint; v_kalder text; v_ser bigint; v_laek bigint;
BEGIN
  -- Læses, før rollen skiftes: kontrollen skal kende det, kalderen ikke må se.
  v_skjult := ARRAY(SELECT p.id FROM public.person p WHERE private.person_nyligt_doed(p.id));
  SELECT count(*) INTO v_ventet FROM public.person p WHERE private.person_grundregel(p.id) AND p.id <> ALL (v_skjult);
  FOREACH v_kalder IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'anon' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true),
      set_config('request.jwt.claims', '', true);
    EXECUTE format('SET LOCAL ROLE %I', v_kalder);
    SELECT count(*) INTO v_ser FROM public.person;
    SELECT (SELECT count(*) FROM public.person WHERE id = ANY (v_skjult))
         + (SELECT count(*) FROM public.fact WHERE subjekt_type = 'person' AND subjekt_id = ANY (v_skjult))
         + (SELECT count(*) FROM public.relation WHERE (subjekt_type = 'person' AND subjekt_id = ANY (v_skjult)) OR (objekt_type = 'person' AND objekt_id = ANY (v_skjult)))
         + (SELECT count(*) FROM public.family_member WHERE person_id = ANY (v_skjult))
         + (SELECT count(*) FROM public.narrative WHERE subjekt_type = 'person' AND subjekt_id = ANY (v_skjult))
         + (SELECT count(*) FROM public.haendelse WHERE subjekt_type = 'person' AND subjekt_id = ANY (v_skjult)) INTO v_laek;
    RESET ROLE;
    IF v_ser = 0 THEN RAISE EXCEPTION 'TA_GAEST_TOM: % ser ingen personer', v_kalder USING ERRCODE = '55000'; END IF;
    IF v_ser <> v_ventet THEN RAISE EXCEPTION 'TA_GAEST_FORSKEL: % ser % personer, ventet %', v_kalder, v_ser, v_ventet USING ERRCODE = '55000'; END IF;
    IF v_laek <> 0 THEN RAISE EXCEPTION 'TA_GAEST_LAEK: % læser % rækker om skjulte personer', v_kalder, v_laek USING ERRCODE = '55000'; END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('tagaest.ud', format(E'ANTAL gaest_personer %s\nANTAL skjulte_af_ti_aars_reglen %s', v_ventet,
    (SELECT count(*) FROM unnest(v_skjult) x WHERE private.person_grundregel(x))), true);
END $ta_gaest$;
SELECT current_setting('tagaest.ud');
SELECT 'OK gaest: gæst og medlem ser de rigtige personer og intet om de skjulte';
