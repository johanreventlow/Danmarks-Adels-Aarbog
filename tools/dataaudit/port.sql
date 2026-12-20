-- Fælles port for alle kontroller i tools/dataaudit/kontroller/*.sql. Køres aldrig alene: runneren sætter denne fil
-- foran kontrollens fil, som begynder med et komma (flere CTE'er) eller direkte med SELECT.
--
-- Kun SELECT. Porten er fail-closed (invariant 8): en person er kun med i `aaben`, når ingen i dens samme_som-gruppe er
-- levende/ukendt, privat eller staged, og når den ikke kan være levende uden dødsevidens (født 1906+, eller ukendt
-- fødsel i en familie med en skjult part, en part født 1906+ eller en vielse 1930+).
-- ENHVER person, en kontrol viser (også ægtefælle, barn, forælder), skal slås op i `aaben`.
--
--   gruppe(pid, gid)  alle personer med deres samme_som-gruppe (gid = mindste id)
--   aaben(pid, gid)   personer, der må vises i et fund
--   pf                gældende (afklaret/omstridt) personfakta for åbne personer, valgt påstand + dens citation
--   pa                ALLE påstande på åbne personers gældende fakta (valgt = sand for den valgte), med citation
WITH RECURSIVE kant AS (
  SELECT subjekt_id AS a, objekt_id AS b FROM public.relation
   WHERE rolle = 'samme_som' AND subjekt_type = 'person' AND objekt_type = 'person'
  UNION
  SELECT objekt_id, subjekt_id FROM public.relation
   WHERE rolle = 'samme_som' AND subjekt_type = 'person' AND objekt_type = 'person'
), naaet(pid, m) AS (
  SELECT id, id FROM public.person
  UNION
  SELECT n.pid, k.b FROM naaet n JOIN kant k ON k.a = n.m
), gruppe AS MATERIALIZED (
  SELECT pid, min(m) AS gid FROM naaet GROUP BY pid
), evidens AS MATERIALIZED (
  SELECT g.gid,
         bool_or(p.levende IS DISTINCT FROM false OR coalesce(p.privat, false) OR coalesce(p.staged, false)) AS skjult,
         bool_or(EXISTS (SELECT 1 FROM public.fact f
                           JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
                                                   AND c.status IN ('afklaret', 'omstridt')
                          WHERE f.subjekt_type = 'person' AND f.subjekt_id = p.id
                            AND f.faktatype IN ('død', 'begravelse'))) AS doed,
         max((SELECT max(extract(year FROM coalesce(a.date_max, a.date_min)))
                FROM public.fact f JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
               WHERE f.subjekt_type = 'person' AND f.subjekt_id = p.id AND f.faktatype IN ('fødsel', 'dåb'))) AS foedt_aar
    FROM gruppe g JOIN public.person p ON p.id = g.pid
   GROUP BY g.gid
), nyere_familie AS MATERIALIZED (
  SELECT DISTINCT fm.family_id
    FROM public.family_member fm JOIN gruppe g ON g.pid = fm.person_id JOIN evidens e ON e.gid = g.gid
   WHERE e.skjult OR e.foedt_aar >= 1906
  UNION
  SELECT f.subjekt_id FROM public.fact f JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
   WHERE f.subjekt_type = 'family' AND f.faktatype = 'vielse' AND coalesce(a.date_max, a.date_min) >= DATE '1930-01-01'
), lukket AS MATERIALIZED (
  SELECT e.gid FROM evidens e
   WHERE e.skjult
      OR (NOT e.doed AND e.foedt_aar >= 1906)
      OR (NOT e.doed AND e.foedt_aar IS NULL
          AND EXISTS (SELECT 1 FROM gruppe g JOIN public.family_member fm ON fm.person_id = g.pid
                        JOIN nyere_familie nf ON nf.family_id = fm.family_id WHERE g.gid = e.gid))
), aaben AS MATERIALIZED (
  SELECT g.pid, g.gid FROM gruppe g WHERE NOT EXISTS (SELECT 1 FROM lukket l WHERE l.gid = g.gid)
), pa AS MATERIALIZED (
  SELECT f.subjekt_id AS person_id, o.gid, f.id AS fact_id, f.faktatype, f.sted_id, c.status,
         a.id AS assertion_id, (a.id = c.valgt_assertion_id) AS valgt, a.uforanderlig,
         a.vaerdi_tekst, a.date_raw, a.date_min, a.date_max, a.date_qualifier,
         ci.source_id, ci.side, ci.citat_tekst
    FROM public.fact f
    JOIN aaben o ON f.subjekt_type = 'person' AND o.pid = f.subjekt_id
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IN ('afklaret', 'omstridt')
    JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
    LEFT JOIN LATERAL (SELECT x.source_id, x.side, x.citat_tekst FROM public.citation x
                        WHERE x.assertion_id = a.id ORDER BY x.source_id NULLS LAST, x.id LIMIT 1) ci ON true
), pf AS MATERIALIZED (
  SELECT * FROM pa WHERE valgt
), nar AS (
  -- Eneste vej til fri tekst: private narrativer udelades, også når personen selv er åben.
  SELECT * FROM public.narrative WHERE NOT coalesce(privat, false)
)
