-- id: K1-06
-- titel: Vielse før partnerens fødsel eller før 12-årsalderen, vielse efter partnerens død, skilsmisse før vielse eller efter en parts død
-- omraade: kronologi
-- alvor: hoej
-- paalidelig: ja
, lev AS (
  SELECT person_id, gid,
         min(date_min) FILTER (WHERE faktatype = 'fødsel') AS fm, max(date_max) FILTER (WHERE faktatype = 'fødsel') AS fx,
         min(date_min) FILTER (WHERE faktatype = 'død')    AS dm, max(date_max) FILTER (WHERE faktatype = 'død')    AS dx,
         max(date_raw) FILTER (WHERE faktatype = 'fødsel') AS fr, max(date_raw) FILTER (WHERE faktatype = 'død') AS dr
    FROM pf GROUP BY person_id, gid
), glev AS (
  SELECT gid, min(fm) AS fm, max(fx) AS fx, min(dm) AS dm, max(dx) AS dx FROM lev GROUP BY gid
), fa AS (
  -- gældende dato pr. familie og type; kun familier, hvor ALLE partnere er åbne
  SELECT f.subjekt_id AS family_id, f.faktatype, a.id AS assertion_id, a.date_raw, a.date_min, a.date_max, ci.source_id, ci.side
    FROM public.fact f
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IN ('afklaret', 'omstridt')
    JOIN public.assertion a ON a.id = c.valgt_assertion_id
    LEFT JOIN LATERAL (SELECT x.source_id, x.side FROM public.citation x WHERE x.assertion_id = a.id
                        ORDER BY x.source_id NULLS LAST, x.id LIMIT 1) ci ON true
   WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse') AND a.date_min IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner'
                        AND NOT EXISTS (SELECT 1 FROM aaben o WHERE o.pid = m.person_id))
), x AS (
  SELECT fa.*, m.person_id AS pid, p.fm AS pfm, p.fx AS pfx, p.dm AS pdm, p.dx AS pdx, p.fr, p.dr,
         g.fm AS gpfm, g.fx AS gpfx, g.dx AS gpdx
    FROM fa JOIN public.family_member m ON m.family_id = fa.family_id AND m.rolle = 'partner'
            JOIN lev p ON p.person_id = m.person_id JOIN glev g ON g.gid = p.gid
), t AS (
  SELECT x.*, v.art, v.l FROM x CROSS JOIN LATERAL (VALUES
    ('vielse_foer_foedsel', x.faktatype = 'vielse' AND x.date_max < x.pfm, x.date_max < x.gpfm),
    ('vielse_foer_12_aar',  x.faktatype = 'vielse' AND x.date_max < x.pfm + interval '12 years' AND NOT x.date_max < x.pfm,
                            x.date_max < x.gpfm + interval '12 years' AND NOT x.date_max < x.gpfm),
    ('vielse_efter_doed',   x.faktatype = 'vielse' AND x.date_min > x.pdx, x.date_min > x.gpdx),
    ('skilsmisse_efter_doed', x.faktatype = 'skilsmisse' AND x.date_min > x.pdx, x.date_min > x.gpdx)
  ) v(art, s, l) WHERE v.s
  UNION ALL
  SELECT x.*, 'skilsmisse_foer_vielse', true
    FROM x JOIN fa v ON v.family_id = x.family_id AND v.faktatype = 'vielse'
   WHERE x.faktatype = 'skilsmisse' AND x.date_max < v.date_min AND x.pid = (SELECT min(person_id) FROM public.family_member WHERE family_id = x.family_id AND rolle = 'partner')
)
SELECT family_id || ':' || pid || ':' || art AS noegle, pid AS person_id, ARRAY[]::bigint[] AS andre_ids,
       CASE WHEN faktatype = 'vielse' THEN 'vielse ' ELSE 'skilsmisse ' END || coalesce(date_raw, date_min::text) AS vaerdi_a,
       CASE WHEN art LIKE '%doed' THEN 'partner død ' || coalesce(dr, pdx::text)
            WHEN art = 'skilsmisse_foer_vielse' THEN 'se familiens vielse'
            ELSE 'partner født ' || coalesce(fr, pfm::text) END AS vaerdi_b,
       CASE source_id WHEN 3 THEN 'DAA 1939 s. ' || coalesce(side, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       art || ', familie ' || family_id || ', alle udgaver umulige: ' || CASE WHEN l THEN 'ja' ELSE 'nej' END AS detalje
  FROM t
