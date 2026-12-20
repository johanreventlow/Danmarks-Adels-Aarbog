-- id: K1-04
-- titel: Fødsel efter død eller levealder over 100 år, når rækkerne kommer fra forskellige udgaver i samme samme_som-gruppe
-- omraade: kronologi
-- alvor: lav
-- paalidelig: nej
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr,
         max(source_id) FILTER (WHERE faktatype = 'fødsel') AS fs, max(source_id) FILTER (WHERE faktatype = 'død') AS ds
    FROM pf GROUP BY person_id, gid
), t AS (
  SELECT f.gid, f.person_id AS fpid, d.person_id AS dpid,
         CASE WHEN f.fm > d.dx THEN 'foedt_efter_doed' ELSE 'over100' END AS art,
         f.fr, f.fm, d.dr, d.dm, f.fs, d.ds
    FROM lev f JOIN lev d ON d.gid = f.gid AND d.person_id <> f.person_id
   WHERE f.fm > d.dx OR d.dm > f.fx + interval '100 years'
)
SELECT gid::text || ':' || fpid || ':' || dpid || ':' || art AS noegle, fpid AS person_id, ARRAY[dpid]::bigint[] AS andre_ids,
       'født ' || coalesce(fr, fm::text) || ' (kilde ' || coalesce(fs::text, '?') || ')' AS vaerdi_a,
       'død ' || coalesce(dr, dm::text) || ' (kilde ' || coalesce(ds::text, '?') || ')' AS vaerdi_b,
       'udgaveuenighed' AS kilde, art || ', gruppe ' || gid AS detalje
  FROM t
