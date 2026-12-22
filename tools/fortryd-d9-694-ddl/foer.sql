-- #694: står databasen, som blokken fortryd-d9-694 forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer),
-- lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal være grøn igen (fortryd-ddl).
--
-- Læser kun. Udskriver to tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   D9_FOER_MANGLER      public.red_fortryd_change_set(bigint,boolean) findes ikke
--   D9_FOER_BLOK_FINDES  kroppen er allerede blokkens (md5 15b08f7d…)
--   D9_FOER_MD5          kroppen er hverken blokkens eller import-fortryd-l1b's (a0f40381…); blokken ville overskrive en ukendt rettelse
--   D9_FOER_INDSTILLINGER  ikke SECURITY DEFINER, eller search_path er ikke public
--   D9_FOER_RETTIGHEDER  EXECUTE er ikke kun for authenticated (verify-enheden ville blive rød bagefter)
\set ON_ERROR_STOP on
DO $d9_foer$
DECLARE v_proc oid := to_regprocedure('public.red_fortryd_change_set(bigint,boolean)'); v_md5 text; v_acl text[];
BEGIN
  IF v_proc IS NULL THEN
    RAISE EXCEPTION 'D9_FOER_MANGLER: public.red_fortryd_change_set(bigint,boolean) findes ikke' USING ERRCODE = '55000';
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = v_proc;
  IF v_md5 = '15b08f7d238a35d472ce415ebf029c38' THEN
    RAISE EXCEPTION 'D9_FOER_BLOK_FINDES: red_fortryd_change_set har allerede blokkens krop' USING ERRCODE = '55000';
  ELSIF v_md5 <> 'a0f403813c2c8899e98440b8f346e624' THEN
    RAISE EXCEPTION 'D9_FOER_MD5: red_fortryd_change_set har en ukendt krop (md5 %)', v_md5 USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_proc AND prosecdef AND array_to_string(proconfig, ', ') = 'search_path=public') THEN
    RAISE EXCEPTION 'D9_FOER_INDSTILLINGER: red_fortryd_change_set er ikke SECURITY DEFINER med search_path=public' USING ERRCODE = '55000';
  END IF;
  SELECT ARRAY(SELECT rol FROM unnest(ARRAY['anon','authenticated','service_role']) rol
                WHERE has_function_privilege(rol, v_proc, 'EXECUTE')) INTO v_acl;
  IF v_acl IS DISTINCT FROM ARRAY['authenticated']
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                 WHERE p.oid = v_proc AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION 'D9_FOER_RETTIGHEDER: EXECUTE på red_fortryd_change_set er ikke kun for authenticated' USING ERRCODE = '55000';
  END IF;
END $d9_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: red_fortryd_change_set har import-fortryd-l1b''s krop (a0f40381), og rettighederne er som forventet';
