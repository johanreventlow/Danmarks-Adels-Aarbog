-- Måler læserens svartid på databasen, som den er: public.public_person_facts for op til 200 personer, som gæsten kan se, dem med flest bindinger først
-- (blokken tillaeg-binding ændrer netop bindingstjekket). Op til tre kørsler til opvarmning, derefter den hurtigste af mindst 5 og højst 40: mange,
-- når tiderne er små og støjen stor, men efter cirka 10 sekunder stopper den, så målingen holder sig under scriptets grænse på 30 sekunder. Køres af koer-blok.zsh i en READ ONLY-
-- transaktion, før og efter blokken. Udskriver kun antal og tid; aldrig id'er eller navne. request.* sættes ikke, så loftet på 20 id'er gælder ikke.
\set ON_ERROR_STOP on
DO $maal$
DECLARE v_ids bigint[]; v_start timestamptz; v_fra timestamptz; v_ms numeric; v_bedst numeric; v_raekker bigint; v_koersler integer := 0;
BEGIN
  SELECT coalesce(array_agg(s.id), '{}') INTO v_ids FROM (
    SELECT p.id FROM public.person p
      LEFT JOIN (SELECT f.subjekt_id AS id, count(*) AS n FROM private.interpretation_promotion pr
                   JOIN public.assertion a ON a.id = pr.target_id AND a.target_type = 'fact'
                   JOIN public.fact f ON f.id = a.target_id AND f.subjekt_type = 'person'
                  WHERE pr.target_type = 'assertion' GROUP BY f.subjekt_id) b ON b.id = p.id
     WHERE public.entitet_offentlig('person', p.id)
     ORDER BY coalesce(b.n, 0) DESC, p.id LIMIT 200) s;
  v_fra := clock_timestamp();
  FOR i IN 1..3 LOOP
    SELECT count(*) INTO v_raekker FROM public.public_person_facts(v_ids);
    EXIT WHEN clock_timestamp() - v_fra > interval '2 seconds';
  END LOOP;
  v_fra := clock_timestamp();
  FOR i IN 1..40 LOOP
    v_start := clock_timestamp();
    SELECT count(*) INTO v_raekker FROM public.public_person_facts(v_ids);
    v_ms := 1000 * extract(epoch FROM clock_timestamp() - v_start);
    v_bedst := least(v_bedst, v_ms);
    v_koersler := i;
    EXIT WHEN i >= 5 AND clock_timestamp() - v_fra > interval '10 seconds';
  END LOOP;
  PERFORM set_config('tbmaal.koersler', v_koersler::text, true);
  PERFORM set_config('tbmaal.ms', round(v_bedst, 2)::text, true);
  PERFORM set_config('tbmaal.personer', cardinality(v_ids)::text, true);
  PERFORM set_config('tbmaal.raekker', v_raekker::text, true);
END
$maal$;
SELECT 'ANTAL svartid_personer ' || current_setting('tbmaal.personer');
SELECT 'ANTAL svartid_raekker ' || current_setting('tbmaal.raekker');
SELECT 'ANTAL svartid_koersler ' || current_setting('tbmaal.koersler');
SELECT 'MAAL person_facts ' || current_setting('tbmaal.ms') || ' ms';
SELECT 'OK maal: læserens funktion svarede';
