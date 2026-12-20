-- id: K4-05
-- titel: Gods eller embede står kun efter ægteskabsklausulen
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Samme fejltype som K4-02 for relationer. I 1939 kan teksten fortsætte om hovedpersonen efter klausulen: kræver øjne.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), del AS MATERIALIZED (
  SELECT pid, source_id, raa, m, regexp_replace(lower(left(raa, m - 1)), '[^a-z0-9æøåäöüé]','','g') AS foer, t
    FROM (SELECT tx.*, regexp_instr(raa, '(^|[\s(–—,;.])([Gg]ift|[Gg]\.)\s+([0-9]|m\.|med |o\.|ca\.|før|efter|ifølge|i |paa |på )') AS m FROM tx) z WHERE m > 0
), r AS MATERIALIZED (
  SELECT r.id AS rid, r.subjekt_id AS pid, o.gid, r.rolle, r.periode_raw, ci.source_id, ci.citat_tekst, coalesce(e.navn, og.navn, h.navn) AS obj, r.objekt_type,
         regexp_replace(lower(split_part(btrim(coalesce(ci.citat_tekst, '')), ' (', 1)), '[^a-z0-9æøåäöüé]','','g') AS q,
         regexp_replace(lower(substring(btrim(regexp_replace(coalesce(e.navn, ''), '\(.*', '')) from '[^ ]+$')), '[^a-z0-9æøåäöüé]','','g') AS en,
         ARRAY(SELECT DISTINCT x[1] FROM regexp_matches(coalesce(r.periode_raw, ''), '([0-9]{4})', 'g') x) AS aar
    FROM public.relation r JOIN aaben o ON o.pid = r.subjekt_id
    JOIN LATERAL (SELECT x.source_id, x.citat_tekst FROM public.assertion a JOIN public.citation x ON x.assertion_id = a.id AND x.source_id IN (1, 3)
                   WHERE a.target_type = 'relation' AND a.target_id = r.id ORDER BY x.citat_tekst IS NULL, x.id LIMIT 1) ci ON true
    LEFT JOIN public.estate e ON r.objekt_type = 'estate' AND e.id = r.objekt_id
    LEFT JOIN public.organisation og ON r.objekt_type = 'organisation' AND og.id = r.objekt_id
    LEFT JOIN public.historical_event h ON r.objekt_type = 'historical_event' AND h.id = r.objekt_id
   WHERE r.subjekt_type = 'person' AND r.objekt_type IN ('estate', 'organisation', 'historical_event') AND coalesce(e.slags, '') <> 'ikke_gods'
)
SELECT r.rid::text AS noegle, r.pid AS person_id,
       (SELECT array_agg(DISTINCT b.person_id) FROM public.family_member a
          JOIN public.family_member b ON b.family_id = a.family_id AND b.rolle = 'partner' AND b.person_id <> a.person_id
          JOIN aaben o ON o.pid = b.person_id WHERE a.person_id = r.pid AND a.rolle = 'partner') AS andre_ids,
       r.rolle || ' ' || r.obj || coalesce(' (' || r.periode_raw || ')', '') AS vaerdi_a, substr(d.raa, greatest(1, d.m - 60), 340) AS vaerdi_b,
       CASE r.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde, 'navn, embede eller årstal står kun efter den første ægteskabsklausul' AS detalje
  FROM r JOIN del d ON d.pid = r.pid AND d.source_id = r.source_id
 WHERE ((r.objekt_type = 'estate' AND length(r.en) >= 4 AND strpos(d.t, r.en) > 0 AND strpos(d.foer, r.en) = 0
         AND NOT (length(r.q) >= 4 AND strpos(d.foer, r.q) > 0))
     OR (r.objekt_type <> 'estate' AND length(r.rolle) >= 5 AND strpos(d.t, regexp_replace(lower(r.rolle), '[^a-z0-9æøåäöüé]','','g')) > 0
         AND strpos(d.foer, regexp_replace(lower(r.rolle), '[^a-z0-9æøåäöüé]','','g')) = 0)
     OR (cardinality(r.aar) > 0 AND (SELECT bool_and(strpos(d.t, x) > 0) FROM unnest(r.aar) x)
         AND (SELECT bool_and(strpos(d.foer, x) = 0) FROM unnest(r.aar) x)))
 ORDER BY r.pid, r.rid
