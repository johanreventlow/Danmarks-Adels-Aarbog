-- KUN LÆSNING (7b L1b, tillægstrinnet). Kontrol af kort_samme-svarenes målpersoner, før en godkendelse eller et tillæg fryses.
-- Importen omfatter kun afdøde: serveren binder kun en persona til en person, der selv er registreret som afdød (levende=false). Godkendelsen
-- kan ikke ændres bagefter, så svaret skal afvises, før det skrives.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v personer=<json-array af person-id'er> -f maalperson_kontrol.sql
-- Output: ÉT JSON-objekt {"ikke_afdoede": [person_id, ...]}: personer, der er levende, uafklarede eller ikke findes. Ingen navne.
\set QUIET on
BEGIN READ ONLY;
SELECT jsonb_build_object('ikke_afdoede', coalesce(jsonb_agg(q.id ORDER BY q.id), '[]'::jsonb))::text
  FROM (SELECT DISTINCT v::bigint AS id FROM jsonb_array_elements_text(:'personer'::jsonb) v) q
 WHERE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id = q.id AND p.levende = false);
ROLLBACK;
