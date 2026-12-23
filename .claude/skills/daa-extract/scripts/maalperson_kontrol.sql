-- KUN LÆSNING (7b L1b, tillægstrinnet). Kontrol af kort_samme-svarenes målpersoner, før en godkendelse eller et tillæg fryses.
-- Importen omfatter kun afdøde: serveren binder kun en persona til en person, der selv er registreret som afdød (levende=false). Godkendelsen
-- kan ikke ændres bagefter, så svaret skal afvises, før det skrives.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v personer=<json-array af person-id'er> -f maalperson_kontrol.sql
-- Output: ÉT JSON-objekt {"ikke_afdoede": [person_id, ...], "skjulte": [person_id, ...]}. Ingen navne.
--   * ikke_afdoede: personer, der er levende, uafklarede eller ikke findes.
--   * skjulte: de afdøde, læserne ikke kan se (public.person_offentlig; samme regel som `aegtefaelle_fremmed` i udvaelg_familie.sql). En ægtefælle må
--     ikke bindes til dem: serveren afviser at ændre en skjult prod-persons familie (IMPORT_PERSON_FREMMED).
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('ikke_afdoede', coalesce(jsonb_agg(q.id ORDER BY q.id) FILTER (WHERE NOT q.afdoed), '[]'::jsonb),
                          'skjulte', coalesce(jsonb_agg(q.id ORDER BY q.id) FILTER (WHERE q.afdoed AND NOT public.person_offentlig(q.id)), '[]'::jsonb))::text
  FROM (SELECT v.id, EXISTS (SELECT 1 FROM public.person p WHERE p.id = v.id AND p.levende = false) AS afdoed
          FROM (SELECT DISTINCT x::bigint AS id FROM jsonb_array_elements_text(:'personer'::jsonb) x) v) q;
ROLLBACK;
