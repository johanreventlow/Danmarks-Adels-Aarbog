-- id: K3-11
-- titel: Faktummet har et sted, men bogens tekst nævner intet sted efter datoen
-- omraade: udgaver
-- alvor: middel
-- paalidelig: nej
-- Kun fulde datoer (dag, måned, år). Findes datoen ordret i postens tekst fra samme udgave og følges den straks af »m.«/»med«, »;«, »,«, »†« eller en ny sætning,
-- er stedet hentet et andet sted i posten (fx ægtefællens embedsby). »smst.«/»s.st.« og et sted før datoen giver falske træf.
, tekst AS (
  SELECT n.subjekt_id AS pid, n.source_id AS s, regexp_replace(n.tekst, '[[:space:]\u00A0]+', ' ', 'g') AS t
    FROM public.narrative n JOIN aaben o ON n.subjekt_type = 'person' AND o.pid = n.subjekt_id WHERE n.source_id IN (1, 3)
), emne AS (
  SELECT p.person_id AS pid, p.person_id AS hoved, p.fact_id, p.faktatype, p.sted_id, p.source_id AS s, p.side, regexp_replace(btrim(p.date_raw), '\s+', ' ', 'g') AS raa
    FROM pf p WHERE p.sted_id IS NOT NULL AND p.faktatype IN ('fødsel', 'død') AND p.source_id IN (1, 3) AND p.date_raw ~ '^\d{1,2}\.? [[:alpha:]]+\.? \d{4}$'
  UNION ALL
  SELECT fm.person_id, min(fm.person_id) OVER (PARTITION BY f.id), f.id, f.faktatype, f.sted_id, ci.source_id, ci.side, regexp_replace(btrim(a.date_raw), '\s+', ' ', 'g')
    FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IN ('afklaret', 'omstridt')
    JOIN public.assertion a ON a.id = c.valgt_assertion_id JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id IN (1, 3)
    JOIN public.family_member fm ON fm.family_id = f.subjekt_id AND fm.rolle = 'partner' JOIN aaben o ON o.pid = fm.person_id
   WHERE f.subjekt_type = 'family' AND f.faktatype = 'vielse' AND f.sted_id IS NOT NULL AND a.date_raw ~ '^\d{1,2}\.? [[:alpha:]]+\.? \d{4}$'
     AND NOT EXISTS (SELECT 1 FROM public.family_member m LEFT JOIN aaben ao ON ao.pid = m.person_id
                      WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner' AND ao.pid IS NULL)
), fund AS (
  SELECT e.fact_id, e.hoved, e.faktatype, e.sted_id, e.s, e.side, e.raa, substr(t.t, strpos(t.t, e.raa) + length(e.raa), 40) AS efter
    FROM emne e JOIN tekst t ON t.pid = e.pid AND t.s = e.s AND strpos(t.t, e.raa) > 0
), ud AS (
  SELECT fu.fact_id::text AS noegle, min(fu.hoved)::bigint AS person_id, ARRAY[]::bigint[] AS andre_ids, pl.navn AS vaerdi_a, min(fu.raa || fu.efter) AS vaerdi_b,
         CASE fu.s WHEN 1 THEN 'DAA 2018-20' ELSE 'DAA 1939 s. ' || coalesce(min(fu.side), '?') END AS kilde, fu.faktatype || ', sted ' || fu.sted_id AS detalje
    FROM fund fu JOIN public.place pl ON pl.id = fu.sted_id
   GROUP BY fu.fact_id, fu.s, fu.faktatype, fu.sted_id, pl.navn
  HAVING bool_and(fu.efter ~ '^(\)?[.,;]| ?†| med? | m\. )' AND fu.efter !~* '(smst|s\.st)')
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
