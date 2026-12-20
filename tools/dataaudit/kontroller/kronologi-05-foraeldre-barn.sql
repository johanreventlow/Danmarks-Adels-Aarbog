-- id: K1-05
-- titel: Barn og forælder umulige i forhold til hinanden (barn før forælder, forælder under 12, efter mors død, mere end 10 mdr. efter fars død, mor over 55, far over 85)
-- omraade: kronologi
-- alvor: hoej
-- paalidelig: ja
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr,
         max(source_id) FILTER (WHERE faktatype = 'fødsel') AS fs, max(side) FILTER (WHERE faktatype = 'fødsel') AS fside
    FROM pf GROUP BY person_id, gid
), glev AS (
  -- mest tilgivende grænser over hele samme_som-gruppen (alle udgaver)
  SELECT gid, min(fm) AS fm, max(fx) AS fx, min(dm) AS dm, max(dx) AS dx FROM lev GROUP BY gid
), par AS (
  SELECT fb.family_id, fb.person_id AS cid, fp.person_id AS pid, pe.koen, fb.konfidens AS kb, fp.konfidens AS kp
    FROM public.family_member fb
    JOIN public.family_member fp ON fp.family_id = fb.family_id AND fp.rolle = 'partner'
    JOIN public.person pe ON pe.id = fp.person_id
   WHERE fb.rolle = 'barn'
), x AS (
  SELECT par.*, c.gid AS cgid, p.gid AS pgid,
         c.fm AS cfm, c.fx AS cfx, p.fm AS pfm, p.fx AS pfx, p.dx AS pdx, c.fr AS cfr, p.fr AS pfr, p.dr AS pdr, c.fs, c.fside,
         gc.fm AS gcfm, gc.fx AS gcfx, gp.fm AS gpfm, gp.fx AS gpfx, gp.dx AS gpdx
    FROM par JOIN lev c ON c.person_id = par.cid JOIN lev p ON p.person_id = par.pid
         JOIN glev gc ON gc.gid = c.gid JOIN glev gp ON gp.gid = p.gid
), t AS (
  SELECT x.*, v.art, v.l
    FROM x CROSS JOIN LATERAL (VALUES
      ('barn_foer_foraelder',  x.cfx < x.pfm,                                            x.gcfx < x.gpfm),
      ('foraelder_under_12',   x.cfx < x.pfm + interval '12 years' AND NOT x.cfx < x.pfm, x.gcfx < x.gpfm + interval '12 years' AND NOT x.gcfx < x.gpfm),
      ('foedt_efter_moders_doed', x.koen = 'kvinde' AND x.cfm > x.pdx,                    x.koen = 'kvinde' AND x.gcfm > x.gpdx),
      ('foedt_over_10mdr_efter_fars_doed', x.koen = 'mand' AND x.cfm > x.pdx + interval '10 months', x.koen = 'mand' AND x.gcfm > x.gpdx + interval '10 months'),
      ('moder_over_55', x.koen = 'kvinde' AND x.cfm > x.pfx + interval '55 years',        x.koen = 'kvinde' AND x.gcfm > x.gpfx + interval '55 years'),
      ('fader_over_85', x.koen = 'mand' AND x.cfm > x.pfx + interval '85 years',          x.koen = 'mand' AND x.gcfm > x.gpfx + interval '85 years')
    ) v(art, s, l)
   WHERE v.s
)
SELECT family_id || ':' || cid || ':' || pid || ':' || art AS noegle, cid AS person_id, ARRAY[pid]::bigint[] AS andre_ids,
       'barn født ' || coalesce(cfr, cfx::text) AS vaerdi_a,
       'forælder født ' || coalesce(pfr, pfx::text) || CASE WHEN pdr IS NOT NULL THEN ', død ' || pdr ELSE '' END AS vaerdi_b,
       CASE fs WHEN 3 THEN 'DAA 1939 s. ' || coalesce(fside, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       art || ', familie ' || family_id || ', alle udgaver umulige: ' || CASE WHEN l THEN 'ja' ELSE 'nej' END
         || ', konfidens ' || coalesce(kb, '-') || '/' || coalesce(kp, '-') AS detalje
  FROM t
