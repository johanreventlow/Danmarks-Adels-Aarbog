-- id: K3-06
-- titel: Vielsessted: udgaverne modsiger hinanden (skjult for læseren, #737)
-- omraade: udgaver
-- alvor: middel
-- paalidelig: nej
-- Samme stedregel som K3-05. Familieblokken viser intet vielsessted, og kortet viser kun nyeste udgaves (decisions 2026-12-19).
, aegtepar AS (
  -- familier med præcis to parter, begge åbne; nøglen er de to samme_som-grupper
  SELECT fm.family_id, min(o.gid) AS g1, max(o.gid) AS g2, array_agg(fm.person_id ORDER BY fm.person_id) AS pids,
         (SELECT min(ci.source_id) FROM public.fact f JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
            JOIN public.citation ci ON ci.assertion_id = a.id
           WHERE f.subjekt_type = 'family' AND f.subjekt_id = fm.family_id AND ci.source_id IN (1, 3)) AS s
    FROM public.family_member fm LEFT JOIN aaben o ON o.pid = fm.person_id
   WHERE fm.rolle = 'partner' GROUP BY fm.family_id HAVING count(*) = 2 AND count(o.pid) = 2
), famfakta AS (
  SELECT ap.*, f.id AS fact_id, f.faktatype, f.sted_id, a.id AS assertion_id, a.date_min, a.date_max, ci.side, ci.source_id,
         regexp_replace(coalesce(a.date_raw, a.vaerdi_tekst, ''), '\s+', ' ', 'g') AS tekst
    FROM aegtepar ap JOIN public.fact f ON f.subjekt_type = 'family' AND f.subjekt_id = ap.family_id AND f.faktatype IN ('vielse', 'skilsmisse')
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IN ('afklaret', 'omstridt')
    JOIN public.assertion a ON a.id = c.valgt_assertion_id
    LEFT JOIN LATERAL (SELECT x.source_id, x.side FROM public.citation x WHERE x.assertion_id = a.id ORDER BY x.source_id NULLS LAST, x.id LIMIT 1) ci ON true
)
, kaede(id, over, led) AS (
  SELECT id, id, 0 FROM public.place
  UNION
  SELECT k.id, p.parent_id, k.led + 1 FROM kaede k JOIN public.place p ON p.id = k.over WHERE p.parent_id IS NOT NULL AND k.led < 6
)
, stedpar AS (
  SELECT x.fact_id AS f1, y.fact_id AS f3, x.pids[1]::bigint AS person_id, (x.pids[2:] || y.pids)::bigint[] AS andre_ids, x.faktatype,
         x.sted_id AS s1, y.sted_id AS s3, a.navn AS n1, b.navn AS n3, x.tekst AS t1, y.tekst AS t3, y.side,
CASE WHEN x.sted_id = y.sted_id THEN 'samme'
              WHEN EXISTS (SELECT 1 FROM kaede k WHERE (k.id, k.over) IN ((x.sted_id, y.sted_id), (y.sted_id, x.sted_id))) THEN 'over/under'
              WHEN ' ' || regexp_replace(lower(a.navn), '[^[:alnum:]]+', ' ', 'g') || ' ' LIKE '% ' || trim(regexp_replace(lower(b.navn), '[^[:alnum:]]+', ' ', 'g')) || ' %'
                OR ' ' || regexp_replace(lower(b.navn), '[^[:alnum:]]+', ' ', 'g') || ' ' LIKE '% ' || trim(regexp_replace(lower(a.navn), '[^[:alnum:]]+', ' ', 'g')) || ' %' THEN 'navn i navn'
              ELSE 'modsiger' END AS klasse
    FROM famfakta x JOIN famfakta y ON (y.g1, y.g2, y.faktatype) = (x.g1, x.g2, x.faktatype) AND x.source_id = 1 AND y.source_id = 3 AND x.faktatype = 'vielse'
    JOIN public.place a ON a.id = x.sted_id JOIN public.place b ON b.id = y.sted_id
   WHERE btrim(coalesce(a.navn, '')) <> '' AND btrim(coalesce(b.navn, '')) <> '' AND 'relativ_henvisning' NOT IN (coalesce(a.type, ''), coalesce(b.type, ''))
)
, ud AS (
  SELECT f1 || '-' || f3 AS noegle, person_id, andre_ids, 'DAA 2018-20: ' || n1 || ' (' || t1 || ')' AS vaerdi_a,
         'DAA 1939: ' || n3 || ' (' || t3 || ')' AS vaerdi_b, 'DAA 2018-20 / DAA 1939 s. ' || coalesce(side, '?') AS kilde,
         faktatype || ', ' || klasse || ', sted ' || s1 || ' / ' || s3 AS detalje
    FROM stedpar WHERE klasse = 'modsiger'
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
