-- id: K1-11
-- titel: Barn og forælder umulige, når udgaverne kombineres på tværs af samme_som-grupperne (udgaveuenighed)
-- omraade: kronologi
-- alvor: lav
-- paalidelig: nej
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr,
         max(source_id) FILTER (WHERE faktatype = 'fødsel') AS fs
    FROM pf GROUP BY person_id, gid
), par AS (
  SELECT fb.family_id, fb.person_id AS cid, fp.person_id AS pid, pe.koen
    FROM public.family_member fb
    JOIN public.family_member fp ON fp.family_id = fb.family_id AND fp.rolle = 'partner'
    JOIN public.person pe ON pe.id = fp.person_id
   WHERE fb.rolle = 'barn'
), x AS (
  -- barnets gruppe mod forælderens gruppe: alle par af rækker, hvor mindst én række ikke er familiens egen
  SELECT par.family_id, par.cid, par.pid, par.koen, c2.person_id AS c2id, p2.person_id AS p2id,
         c2.fm AS cfm, c2.fx AS cfx, c2.fr AS cfr, c2.fs AS cfs, p2.fm AS pfm, p2.fx AS pfx, p2.dx AS pdx, p2.fr AS pfr, p2.dr AS pdr, p2.fs AS pfs
    FROM par JOIN lev c ON c.person_id = par.cid JOIN lev p ON p.person_id = par.pid
         JOIN lev c2 ON c2.gid = c.gid JOIN lev p2 ON p2.gid = p.gid
   WHERE (c2.person_id, p2.person_id) <> (par.cid, par.pid)
), t AS (
  SELECT x.*, v.art FROM x CROSS JOIN LATERAL (VALUES
    ('barn_foer_foraelder', x.cfx < x.pfm),
    ('foraelder_under_12', x.cfx < x.pfm + interval '12 years' AND NOT x.cfx < x.pfm),
    ('foedt_efter_moders_doed', x.koen = 'kvinde' AND x.cfm > x.pdx),
    ('foedt_over_10mdr_efter_fars_doed', x.koen = 'mand' AND x.cfm > x.pdx + interval '10 months')
  ) v(art, s) WHERE v.s
)
SELECT DISTINCT family_id || ':' || c2id || ':' || p2id || ':' || art AS noegle, c2id AS person_id, ARRAY[p2id]::bigint[] AS andre_ids,
       'barn født ' || coalesce(cfr, cfx::text) || ' (kilde ' || coalesce(cfs::text, '?') || ')' AS vaerdi_a,
       'forælder født ' || coalesce(pfr, pfx::text) || CASE WHEN pdr IS NOT NULL THEN ', død ' || pdr ELSE '' END || ' (kilde ' || coalesce(pfs::text, '?') || ')' AS vaerdi_b,
       'udgaveuenighed' AS kilde, art || ', familie ' || family_id AS detalje
  FROM t
