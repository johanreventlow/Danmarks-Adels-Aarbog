-- id: K4-04
-- titel: Gods eller embede uden belæg i personens egen tekst
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Træf = et årstal i perioden mangler i egen tekst, eller hverken godsets navn eller citatets første led står der.
-- andre_ids = personer i samme kilde, hvis tekst har både navnet og alle årstal (højst 5).
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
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
), z AS MATERIALIZED (
  SELECT r.*, coalesce((SELECT bool_and(strpos(tx.t, x) > 0) FROM unnest(r.aar) x), true) AS aar_ok,
         (r.objekt_type <> 'estate' OR (r.en <> '' AND strpos(tx.t, r.en) > 0) OR (length(r.q) >= 4 AND strpos(tx.t, r.q) > 0)) AS navn_ok
    FROM r JOIN tx ON tx.pid = r.pid AND tx.source_id = r.source_id
)
SELECT z.rid::text AS noegle, z.pid AS person_id,
       (SELECT (array_agg(tx.pid ORDER BY tx.pid))[1:5] FROM tx WHERE z.objekt_type = 'estate' AND tx.source_id = z.source_id AND tx.gid <> z.gid AND length(z.en) >= 4
           AND strpos(tx.t, z.en) > 0 AND cardinality(z.aar) > 0 AND (SELECT bool_and(strpos(tx.t, x) > 0) FROM unnest(z.aar) x)) AS andre_ids,
       z.rolle || ' ' || z.obj || coalesce(' (' || z.periode_raw || ')', '') AS vaerdi_a, z.citat_tekst AS vaerdi_b,
       CASE z.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde,
       CASE WHEN NOT z.aar_ok THEN 'årstallet mangler i egen tekst' ELSE 'godsnavnet mangler i egen tekst (stavemåde eller forkert person)' END AS detalje
  FROM z WHERE NOT (z.aar_ok AND z.navn_ok)
 ORDER BY z.pid, z.rid
