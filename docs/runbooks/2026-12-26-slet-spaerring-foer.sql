-- LÆSENDE FØR-KONTROL før blokken `slet-spaerring` (db-migrations.sql, #860 R39-56). Blokken overskriver red_slet_person og
-- red_slet_person_preview uden selv at kontrollere kroppene; denne fil kræver, at de er prods SQL efter §120, og at blokken ikke er lagt på.
-- Den åbner ingen transaktion og læser kun. Rød (ERRCODE 55000): SLET_SPAERRING_FOER_FINDES eller SLET_SPAERRING_FOER_KROP.
\set ON_ERROR_STOP on
DO $slet_spaerring_foer$
DECLARE r record;
BEGIN
  IF to_regprocedure('private.person_slet_spaerring(bigint)') IS NOT NULL THEN
    RAISE EXCEPTION 'SLET_SPAERRING_FOER_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  FOR r IN SELECT * FROM (VALUES ('public.red_slet_person(bigint)','d7a24177a7aeb9041f47afcdb9353f2c'),
                                 ('public.red_slet_person_preview(bigint)','e1eceee6b064025ce017f754c22710a7')) f(sig,krop) LOOP
    IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure(r.sig)) IS DISTINCT FROM r.krop THEN
      RAISE EXCEPTION 'SLET_SPAERRING_FOER_KROP: % har ikke basens krop', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
END
$slet_spaerring_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: SLET_SPAERRING_FOER_OK' AS resultat;
