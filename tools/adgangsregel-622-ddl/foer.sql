-- #622: står databasen, som adgangsreglens tre blokke forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer), lige før blokkene i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal være grøn igen.
--
-- Læser kun. Udskriver to tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   ADG_FOER_MANGLER        en af de tre funktioner findes ikke
--   ADG_FOER_BLOK_FINDES    alle tre kroppe er allerede blokkenes
--   ADG_FOER_MD5            en krop er hverken blokkens eller prods fra før; blokken ville overskrive en ukendt rettelse
--   ADG_FOER_INDSTILLINGER  ikke STABLE SECURITY DEFINER med search_path=public
--   ADG_FOER_RETTIGHEDER    EXECUTE er ikke som forventet (person/entitet: anon og authenticated; family: ingen af dem)
\set ON_ERROR_STOP on
DO $adg_foer$
DECLARE r record; v_ny int := 0;
BEGIN
  FOR r IN SELECT f.navn, f.gl, f.ny, f.aaben, to_regprocedure('public.'||f.navn) AS oid FROM (VALUES
      ('person_offentlig(bigint)','af950ed1210df3460f03273982eded1f','cc2eeeac252946b3c8396ffb49a1b65d',true),
      ('family_offentlig(bigint)','d61e81212275febb56c34692ba14034a','1470daf924eed125fa0a157e39cd48df',false),
      ('entitet_offentlig(text,bigint)','3e77f9ef73f8145ce4c6f6a02dd3ec6b','bf0812854691eb7d2abd5859df6c55fa',true)) f(navn,gl,ny,aaben) LOOP
    IF r.oid IS NULL THEN RAISE EXCEPTION 'ADG_FOER_MANGLER: public.% findes ikke', r.navn USING ERRCODE = '55000'; END IF;
    IF (SELECT md5(prosrc) FROM pg_proc WHERE pg_proc.oid = r.oid) = r.ny THEN v_ny := v_ny + 1;
    ELSIF (SELECT md5(prosrc) FROM pg_proc WHERE pg_proc.oid = r.oid) <> r.gl THEN
      RAISE EXCEPTION 'ADG_FOER_MD5: % har en ukendt krop', r.navn USING ERRCODE = '55000';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = r.oid AND p.prosecdef AND p.provolatile = 's' AND array_to_string(p.proconfig, ', ') = 'search_path=public') THEN
      RAISE EXCEPTION 'ADG_FOER_INDSTILLINGER: % er ikke STABLE SECURITY DEFINER med search_path=public', r.navn USING ERRCODE = '55000';
    END IF;
    IF has_function_privilege('anon', r.oid, 'EXECUTE') <> r.aaben OR has_function_privilege('authenticated', r.oid, 'EXECUTE') <> r.aaben
       OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                   WHERE p.oid = r.oid AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
      RAISE EXCEPTION 'ADG_FOER_RETTIGHEDER: EXECUTE på % er ikke som forventet', r.navn USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF v_ny = 3 THEN RAISE EXCEPTION 'ADG_FOER_BLOK_FINDES: de tre regler har allerede blokkenes kroppe' USING ERRCODE = '55000';
  ELSIF v_ny > 0 THEN RAISE EXCEPTION 'ADG_FOER_MD5: kun % af de tre regler har blokkenes krop', v_ny USING ERRCODE = '55000'; END IF;
END $adg_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: de tre synlighedsregler har prods kendte kroppe, og rettighederne er som forventet';
