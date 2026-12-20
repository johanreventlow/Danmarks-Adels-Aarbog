-- id: K1-10
-- titel: visning_foedt/visning_doed svarer ikke til den gældende påstand (cache ude af trit)
-- omraade: kronologi
-- alvor: middel
-- paalidelig: ja
, c AS (
  SELECT o.pid AS person_id, p.visning_foedt, p.visning_doed,
         (SELECT string_agg(DISTINCT x.date_raw, ' ; ') FROM pf x WHERE x.person_id = o.pid AND x.faktatype = 'fødsel') AS f,
         (SELECT string_agg(DISTINCT x.date_raw, ' ; ') FROM pf x WHERE x.person_id = o.pid AND x.faktatype = 'død') AS d,
         (SELECT max(x.source_id) FROM pf x WHERE x.person_id = o.pid AND x.faktatype IN ('fødsel', 'død')) AS ks,
         (SELECT max(x.side) FROM pf x WHERE x.person_id = o.pid AND x.faktatype IN ('fødsel', 'død')) AS kside
    FROM aaben o JOIN public.person p ON p.id = o.pid
), t AS (
  SELECT c.*, 'foedt' AS art, visning_foedt AS v, f AS g FROM c WHERE visning_foedt IS DISTINCT FROM f
  UNION ALL
  SELECT c.*, 'doed', visning_doed, d FROM c WHERE visning_doed IS DISTINCT FROM d
)
SELECT person_id::text || ':' || art AS noegle, person_id, ARRAY[]::bigint[] AS andre_ids,
       'visning: ' || coalesce(v, '(tom)') AS vaerdi_a, 'gældende: ' || coalesce(g, '(ingen)') AS vaerdi_b,
       CASE ks WHEN 3 THEN 'DAA 1939 s. ' || coalesce(kside, '?') WHEN 1 THEN 'DAA 2018-20' ELSE 'redaktionel' END AS kilde,
       'visning_' || art || ' afviger' AS detalje
  FROM t
