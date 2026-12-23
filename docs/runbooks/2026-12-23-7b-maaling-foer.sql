-- 7b efter målekørslen: LÆSENDE FØR-KONTROL før blokken `import-maaling` (db-migrations.sql). Blokken overskriver tre funktioner uden selv at kontrollere
-- deres krop; denne fil kræver, at de har præcis basens krop (prod efter PR #858, §111; kroppene er fra import-l1b (§100) og ældre), og at den nye
-- hjælpefunktion ikke findes.
--
-- Køres af tools/7b-maaling-ddl/koer-blok.zsh: alene i en READ ONLY-transaktion (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og
-- efter tilbagerulningen, hvor den skal være grøn igen (fortryd-ddl). Filen åbner derfor ikke selv en transaktion; den læser kun.
-- Grøn: sidste linje er IMPORT_MAALING_FOER_OK. Rød: psql stopper med en af koderne (ERRCODE 55000):
--   IMPORT_MAALING_FOER_FINDES   private.boerneklausul_observation findes allerede (blokken er kørt); prøves først
--   IMPORT_MAALING_FOER_KROP     en af de tre funktioner har ikke basens krop (prods krop er ændret)
\set ON_ERROR_STOP on
DO $import_maaling_foer$
DECLARE v_fejl text;
BEGIN
  IF to_regprocedure('private.boerneklausul_observation(uuid,integer,integer)') IS NOT NULL THEN
    RAISE EXCEPTION 'IMPORT_MAALING_FOER_FINDES: private.boerneklausul_observation findes allerede' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(x.sig, ', ' ORDER BY x.sig) INTO v_fejl
    FROM (VALUES
    ('private.assertion_binding_current(uuid)','a9f1bf5f87bd104c470159fd511a63f4'),
    ('private.foraeldre_par_vaerdi_ok(jsonb)','da787e01d95bb92451eac72c35e4de96'),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)','c583cb7c93f7fd3633562b8ed9c9f3e3')
    ) AS x(sig,md5)
   WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure(x.sig) AND md5(prosrc) = x.md5);
  IF v_fejl IS NOT NULL THEN
    RAISE EXCEPTION 'IMPORT_MAALING_FOER_KROP: har ikke basens krop (eller mangler): %', v_fejl USING ERRCODE = '55000';
  END IF;
END
$import_maaling_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'IMPORT_MAALING_FOER_OK' AS resultat;
