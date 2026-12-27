-- Måler læserens svartid på databasen, som den er: public.public_person_facts for op til 200 personer, som gæsten kan se, dem med flest bindinger først
-- (blokken tillaeg-binding ændrer netop bindingstjekket). Tre kørsler til opvarmning, derefter den hurtigste af 40 (tiderne er små, og støjen stor). Køres af koer-blok.zsh i en READ ONLY-
-- transaktion, før og efter blokken. Udskriver kun antal og tid; aldrig id'er eller navne. request.* sættes ikke, så loftet på 20 id'er gælder ikke.
\set ON_ERROR_STOP on
DO $maal$
DECLARE v_ids bigint[]; v_start timestamptz; v_ms numeric; v_bedst numeric; v_raekker bigint;
BEGIN
  SELECT coalesce(array_agg(s.id), '{}') INTO v_ids FROM (
    SELECT p.id FROM public.person p
      LEFT JOIN (SELECT f.subjekt_id AS id, count(*) AS n FROM private.interpretation_promotion pr
                   JOIN public.assertion a ON a.id = pr.target_id AND a.target_type = 'fact'
                   JOIN public.fact f ON f.id = a.target_id AND f.subjekt_type = 'person'
                  WHERE pr.target_type = 'assertion' GROUP BY f.subjekt_id) b ON b.id = p.id
     WHERE public.entitet_offentlig('person', p.id)
     ORDER BY coalesce(b.n, 0) DESC, p.id LIMIT 200) s;
  FOR i IN 1..3 LOOP
    SELECT count(*) INTO v_raekker FROM public.public_person_facts(v_ids);
  END LOOP;
  FOR i IN 1..40 LOOP
    v_start := clock_timestamp();
    SELECT count(*) INTO v_raekker FROM public.public_person_facts(v_ids);
    v_ms := 1000 * extract(epoch FROM clock_timestamp() - v_start);
    v_bedst := least(v_bedst, v_ms);
  END LOOP;
  PERFORM set_config('tbmaal.ms', round(v_bedst, 2)::text, true);
  PERFORM set_config('tbmaal.personer', cardinality(v_ids)::text, true);
  PERFORM set_config('tbmaal.raekker', v_raekker::text, true);
END
$maal$;
SELECT 'ANTAL svartid_personer ' || current_setting('tbmaal.personer');
SELECT 'ANTAL svartid_raekker ' || current_setting('tbmaal.raekker');
SELECT 'MAAL person_facts ' || current_setting('tbmaal.ms') || ' ms';
SELECT 'OK maal: læserens funktion svarede';
