-- #541 rest: fortryd-test til prøven (tools/ocr-541/ocr541.zsh --proeve). Kører i SAMME transaktion efter
-- 2026-12-02-ocr-ditlev-541.sql og rulles tilbage af wrapperen: fortryder de tre »ocr-541:«-sæt baglæns og hævder, at bogens
-- påstande igen står som før, og at journalen ingen rettelse har.
DO $t$
DECLARE v_id bigint; v_n int := 0;
BEGIN
  FOR v_id IN SELECT cs.id FROM public.change_set cs
               WHERE cs.summary LIKE 'ocr-541:%'
                 AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)
               ORDER BY cs.id DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_id, false);
    RESET ROLE;
    v_n := v_n + 1;
  END LOOP;
  IF v_n <> 3 THEN RAISE EXCEPTION 'OCR541_FORTRYD: % ændringssæt fortrudt, forventet 3', v_n; END IF;
  IF (SELECT count(*) FROM public.assertion WHERE (id, vaerdi_tekst) IN
        ((11951, 'Dillev Christian'), (12130, 'Dillev'), (12142, 'Dillev'))) <> 3 THEN
    RAISE EXCEPTION 'OCR541_FORTRYD: bogens påstande står ikke som før';
  END IF;
  IF EXISTS (SELECT 1 FROM public.import_korrektion k WHERE k.import_key = 'daa:1939' AND k.felt = 'navn' AND k.status = 'rettet'
               AND k.record_key IN ('5e0dcb53-44fb-4960-9539-97bbf2219f93', 'd0393a6c-17be-4d35-a760-bfa6a866d8ba',
                                    '16a59f2f-9ca0-4e05-936d-9b95887d9470')) THEN
    RAISE EXCEPTION 'OCR541_FORTRYD: journalen har stadig en rettelse';
  END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: % ændringssæt fortrudt', v_n;
END $t$;
