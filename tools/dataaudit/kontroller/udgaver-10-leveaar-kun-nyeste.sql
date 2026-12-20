-- id: K3-10
-- titel: Leveår ved navnet følger kun nyeste udgave, og en ældre udgave siger andet eller mere
-- omraade: udgaver
-- alvor: lav
-- paalidelig: nej
-- Lister, stamtræ, søgning og overskrift viser ét sæt leveår: nyeste posts (collapseSameAs.ts, »harDatoUdsagn«). Træf: årstal
-- i den ældre post uden for den nyestes årstal, eller et år, som kun den ældre post har. Forskellen ses kun i faktalisten på personsiden.
, aar AS (
  SELECT o.gid, o.pid, e.source_id AS s, p.visning_foedt, p.visning_doed,
         (SELECT int4range(min(m[1]::int), max(m[1]::int), '[]') FROM regexp_matches(p.visning_foedt, '\d{3,4}', 'g') m) AS f,
         (SELECT int4range(min(m[1]::int), max(m[1]::int), '[]') FROM regexp_matches(p.visning_doed, '\d{3,4}', 'g') m) AS d
    FROM aaben o JOIN public.person p ON p.id = o.pid
    JOIN LATERAL (SELECT min(c.source_id) AS source_id FROM public.fact f JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
                    JOIN public.citation c ON c.assertion_id = a.id WHERE f.subjekt_type = 'person' AND f.subjekt_id = o.pid AND c.source_id IN (1, 3)) e ON true
   WHERE NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'person' AND r.subjekt_id = o.pid AND r.rolle IN ('fejlpost_af', 'henviser_til'))
), ud AS (
  SELECT x.pid || '-' || y.pid || ':' || k.slags AS noegle, x.pid::bigint AS person_id, ARRAY[y.pid]::bigint[] AS andre_ids,
         'DAA 2018-20: ' || coalesce(k.v1, '(intet)') AS vaerdi_a, 'DAA 1939: ' || k.v3 AS vaerdi_b, 'DAA 2018-20 / DAA 1939'::text AS kilde,
         k.slags || CASE WHEN k.a1 IS NULL OR k.a1 = int4range(NULL, NULL) THEN ': kun den ældre udgave har et årstal' ELSE ': andet årstal' END AS detalje
    FROM aar x JOIN aar y ON y.gid = x.gid AND x.s = 1 AND y.s = 3
    CROSS JOIN LATERAL (VALUES ('født', x.visning_foedt, y.visning_foedt, x.f, y.f), ('død', x.visning_doed, y.visning_doed, x.d, y.d)) k(slags, v1, v3, a1, a3)
   WHERE k.a3 <> int4range(NULL, NULL) AND (k.a1 IS NULL OR k.a1 = int4range(NULL, NULL) OR NOT k.a1 && k.a3)
     AND (x.visning_foedt IS NOT NULL OR x.visning_doed IS NOT NULL)
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
