-- Steder fase 4: før-udtrækket (foer.json). Read-only; kør som ejer og send udskriften direkte til en privat fil:
--   psql -X -At -v ON_ERROR_STOP=1 -f tools/steder-fase4/foer.sql > ~/.private/steder-fase4/foer-<UTC>.json
-- Én række pr. sted, navneform, kobling, faktum med sted og gods med sted eller godssted. Ingen tekster om personer:
-- fakta giver kun id, sted, subjekt-type/-id og offentlig (public.entitet_offentlig for subjektet). norm er
-- private.stedform_norm(...), som generatoren bruger i stedet for sin egen normalisering (regel 9).
SELECT json_build_object(
  'taget', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
  'steder', coalesce((
    SELECT json_agg(json_build_object('id', p.id, 'navn', p.navn, 'type', p.type, 'parent_id', p.parent_id,
                                      'lat', p.lat, 'lon', p.lon, 'wikidata_qid', p.wikidata_qid,
                                      'norm', private.stedform_norm(p.navn)) ORDER BY p.id)
      FROM public.place p), '[]'::json),
  'fakta', coalesce((
    SELECT json_agg(json_build_object('id', f.id, 'sted_id', f.sted_id, 'subjekt_type', f.subjekt_type,
                                      'subjekt_id', f.subjekt_id,
                                      'offentlig', public.entitet_offentlig(f.subjekt_type, f.subjekt_id)) ORDER BY f.id)
      FROM public.fact f WHERE f.sted_id IS NOT NULL), '[]'::json),
  'godser', coalesce((
    SELECT json_agg(json_build_object('id', e.id, 'sted_id', e.sted_id, 'godssted_id', e.godssted_id) ORDER BY e.id)
      FROM public.estate e WHERE e.sted_id IS NOT NULL OR e.godssted_id IS NOT NULL), '[]'::json),
  'navneformer', coalesce((
    SELECT json_agg(json_build_object('id', n.id, 'place_id', n.place_id, 'navneform', n.navneform,
                                      'detalje', n.detalje, 'opslag', n.opslag,
                                      'norm', private.stedform_norm(n.navneform)) ORDER BY n.id)
      FROM public.place_navneform n), '[]'::json),
  'koblinger', coalesce((
    SELECT json_agg(json_build_object('fact_id', s.fact_id, 'navneform_id', s.navneform_id) ORDER BY s.fact_id)
      FROM public.fact_stedform s), '[]'::json)
) AS foer;
