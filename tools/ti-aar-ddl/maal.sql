-- Måler, hvor hurtigt en gæst får svar, på databasen som den er: hele personlisten, og public.public_person_facts for op til 200 synlige personer. Køres
-- af koer-blok.zsh i en READ ONLY-transaktion, før og efter blokken. Den hurtigste af 5 kørsler efter én til opvarmning; højst cirka 10 sekunder pr. mål.
-- Udskriver kun antal og tid; aldrig id'er eller navne.
\set ON_ERROR_STOP on
DO $maal$
DECLARE v_ids bigint[]; v_start timestamptz; v_fra timestamptz; v_ms numeric; v_liste numeric; v_fakta numeric; v_personer bigint; v_raekker bigint;
BEGIN
  v_ids := ARRAY(SELECT p.id FROM public.person p WHERE public.person_offentlig(p.id) ORDER BY p.id LIMIT 200);
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true);
  SET LOCAL ROLE anon;
  v_fra := clock_timestamp();
  FOR i IN 0..5 LOOP
    v_start := clock_timestamp();
    SELECT count(p.visning_navn) INTO v_personer FROM public.person p;
    v_ms := 1000 * extract(epoch FROM clock_timestamp() - v_start);
    IF i > 0 THEN v_liste := least(v_liste, v_ms); END IF;
    EXIT WHEN i > 0 AND clock_timestamp() - v_fra > interval '10 seconds';
  END LOOP;
  RESET ROLE;
  -- Uden for gæstens rolle, for der er loftet 20 id'er pr. kald; funktionen spørger selv, om personen må ses.
  v_fra := clock_timestamp();
  FOR i IN 0..5 LOOP
    v_start := clock_timestamp();
    SELECT count(*) INTO v_raekker FROM public.public_person_facts(v_ids);
    v_ms := 1000 * extract(epoch FROM clock_timestamp() - v_start);
    IF i > 0 THEN v_fakta := least(v_fakta, v_ms); END IF;
    EXIT WHEN i > 0 AND clock_timestamp() - v_fra > interval '10 seconds';
  END LOOP;
  PERFORM set_config('tamaal.ud', format(E'ANTAL gaestens_navne %s\nANTAL svartid_raekker %s\nMAAL personliste %s ms\nMAAL person_facts %s ms',
    v_personer, v_raekker, round(v_liste, 1), round(v_fakta, 1)), true);
END
$maal$;
SELECT current_setting('tamaal.ud');
SELECT 'OK maal: listen og læserens funktion svarede';
