-- LÆSENDE FØR-KONTROL før blokken `ugift-union` (db-migrations.sql). Blokken overskriver tre funktioner uden selv at kontrollere kroppene;
-- denne fil kræver, at de har præcis basens kroppe (prods SQL efter §121), og at red_set_familie_type ikke findes. Den åbner ingen
-- transaktion og læser kun. Grøn: sidste linje er UGIFT_FOER_OK. Rød (ERRCODE 55000): UGIFT_FOER_KROP eller UGIFT_FOER_FINDES.
\set ON_ERROR_STOP on
DO $ugift_foer$
DECLARE v_r record;
BEGIN
  IF to_regprocedure('public.red_set_familie_type(bigint,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'UGIFT_FOER_FINDES: red_set_familie_type findes allerede (blokken er kørt)' USING ERRCODE = '55000';
  END IF;
  FOR v_r IN SELECT * FROM (VALUES
      ('private.historik_handling_regel()','2b7f41af6078f380b5cf5de40baab4bd'),
      ('public.public_person_kreds(bigint)','30f9a2be8d637122ae67bcf54a4d8cd4'),
      ('public.public_slaegt_familier()','3ae6424d5e4182ba5ab2f39ce4bda4d6')) AS t(f,krop) LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure(v_r.f) AND md5(prosrc) = v_r.krop) THEN
      RAISE EXCEPTION 'UGIFT_FOER_KROP: % har ikke basens krop', v_r.f USING ERRCODE = '55000';
    END IF;
  END LOOP;
END
$ugift_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL ugifte_familier ' || count(*) FROM public.family WHERE type = 'ugift union';
SELECT 'OK foer: UGIFT_FOER_OK' AS resultat;
