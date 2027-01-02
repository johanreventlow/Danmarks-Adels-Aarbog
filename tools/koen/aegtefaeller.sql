-- Ægtefællerne til bogens personer, efter novemberreglen (docs/runbooks/2026-11-27-koen-ingifte.sql): kun afdøde uden køn, og alle deres ægtefæller skal have samme, kendte køn.
-- Kører efter saet.sql i samme transaktion og får sit eget ændringssæt.  En person, der selv er en post i listerne, sættes ikke her: dér gælder listen.
SELECT set_config('app.change_set_id', '', true) \g /dev/null

CREATE TEMP TABLE koen_gift ON COMMIT DROP AS
WITH par AS (SELECT DISTINCT a.person_id AS kandidat, b.person_id AS modpart FROM public.family_member a
               JOIN public.family_member b ON b.family_id = a.family_id AND b.rolle = 'partner' AND b.person_id <> a.person_id
              WHERE a.rolle = 'partner')
SELECT p.id AS person_id, CASE
    WHEN p.levende IS DISTINCT FROM false THEN 'kan_vaere_nulevende'
    WHEN count(*) FILTER (WHERE m.koen = 'mand') = count(*) THEN 'kvinde'
    WHEN count(*) FILTER (WHERE m.koen = 'kvinde') = count(*) THEN 'mand'
    WHEN count(*) FILTER (WHERE m.koen IN ('mand','kvinde')) < count(*) THEN 'aegtefaelle_uden_koen'
    ELSE 'aegtefaeller_af_begge_koen' END AS udfald
  FROM public.person p JOIN par ON par.kandidat = p.id JOIN public.person m ON m.id = par.modpart
 WHERE p.koen IS NULL AND NOT EXISTS (SELECT 1 FROM koen_liste l WHERE l.person_id = p.id)
   AND EXISTS (SELECT 1 FROM par x JOIN koen_liste l ON l.person_id = x.modpart WHERE x.kandidat = p.id)
 GROUP BY p.id;

DO $$
DECLARE r record; v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM koen_gift WHERE udfald IN ('mand','kvinde');
  IF v_n > 0 THEN
    PERFORM begin_change_set('red_set_koen', format('Køn for ægtefæller til bøgernes personer (%s personer)', v_n), NULL, NULL);
    FOR r IN SELECT person_id, udfald FROM koen_gift WHERE udfald IN ('mand','kvinde') ORDER BY person_id LOOP PERFORM red_set_koen(r.person_id, r.udfald); END LOOP;
  END IF;
END $$;

SELECT jsonb_pretty(jsonb_build_object('change_set_id', nullif(current_setting('app.change_set_id', true), ''),
    'udfald', (SELECT jsonb_object_agg(udfald, n) FROM (SELECT udfald, count(*) AS n FROM koen_gift GROUP BY 1) t),
    'person_id', (SELECT jsonb_object_agg(udfald, ider) FROM (SELECT udfald, jsonb_agg(person_id ORDER BY person_id) AS ider FROM koen_gift
                    WHERE udfald NOT IN ('mand', 'kvinde') GROUP BY 1) t))) AS "ÆGTEFÆLLER";
