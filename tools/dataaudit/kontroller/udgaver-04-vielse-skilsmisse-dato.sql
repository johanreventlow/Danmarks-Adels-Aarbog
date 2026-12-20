-- id: K3-04
-- titel: Vielse eller skilsmisse: udgavernes datoer for samme par er uforenelige (vises ikke som uenighed)
-- omraade: udgaver
-- alvor: middel
-- paalidelig: nej
-- Parret findes på de to parters samme_som-gruppe. Familieblokken viser kun én dato pr. par og ingen note
-- (web PersonSide.tsx: den mest præcise vinder, ved lige præcision den første familie), så læseren ser aldrig uenigheden.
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
, ud AS (
  SELECT x.fact_id || '-' || y.fact_id AS noegle, x.pids[1]::bigint AS person_id, (x.pids[2:] || y.pids)::bigint[] AS andre_ids,
         'DAA 2018-20: ' || x.tekst AS vaerdi_a, 'DAA 1939: ' || y.tekst AS vaerdi_b,
         'DAA 2018-20 / DAA 1939 s. ' || coalesce(y.side, '(ingen kildehenvisning)') AS kilde,
         x.faktatype || ', familie ' || x.family_id || ' / ' || y.family_id AS detalje
    FROM famfakta x JOIN famfakta y ON (y.g1, y.g2, y.faktatype) = (x.g1, x.g2, x.faktatype) AND x.s = 1 AND y.s = 3
   WHERE x.date_min IS NOT NULL AND x.date_max IS NOT NULL AND y.date_min IS NOT NULL AND y.date_max IS NOT NULL
     AND NOT daterange(x.date_min, x.date_max, '[]') && daterange(y.date_min, y.date_max, '[]')
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
