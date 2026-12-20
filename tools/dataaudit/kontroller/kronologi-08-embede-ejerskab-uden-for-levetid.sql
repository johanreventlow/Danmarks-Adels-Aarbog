-- id: K1-08
-- titel: Embede, ejerskab eller begivenhedsdeltagelse (relation) helt uden for levetiden
-- omraade: kronologi
-- alvor: lav
-- paalidelig: nej
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr
    FROM pf GROUP BY person_id, gid
), r AS (
  SELECT r.id, r.subjekt_id AS pid, r.objekt_type, r.rolle, r.periode_raw,
         CASE WHEN r.rolle IN ('ejer', 'medejer', 'panthaver', 'forpagter') THEN r.ejerperiode_start_min ELSE r.start_min END AS s_min,
         CASE WHEN r.rolle IN ('ejer', 'medejer', 'panthaver', 'forpagter') THEN r.ejerperiode_start_max ELSE r.start_max END AS s_max,
         CASE WHEN r.rolle IN ('ejer', 'medejer', 'panthaver', 'forpagter') THEN r.ejerperiode_end_max ELSE r.end_max END AS e_max
    FROM public.relation r
   WHERE r.subjekt_type = 'person' AND r.objekt_type IN ('organisation', 'estate', 'historical_event')
     AND r.rolle NOT IN ('samme_som', 'ikke_samme_som', 'henviser_til', 'fejlpost_af', 'afbildet')
), t AS (
  SELECT r.*, l.fm, l.dx, l.fr, l.dr,
         CASE WHEN r.s_min > l.dx THEN 'starter_efter_doed' ELSE 'slutter_foer_foedsel' END AS art
    FROM r JOIN lev l ON l.person_id = r.pid
   WHERE r.s_min > l.dx OR coalesce(r.e_max, r.s_max) < l.fm
)
SELECT id::text || ':' || art AS noegle, pid AS person_id, ARRAY[]::bigint[] AS andre_ids,
       left(rolle, 60) || ' (' || objekt_type || ') ' || coalesce(periode_raw, s_min::text) AS vaerdi_a,
       CASE WHEN art = 'starter_efter_doed' THEN 'død ' || coalesce(dr, dx::text, '?') ELSE 'født ' || coalesce(fr, fm::text) END AS vaerdi_b,
       'redaktionel' AS kilde, art || ', relation ' || id AS detalje
  FROM t
