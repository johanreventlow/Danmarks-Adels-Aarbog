-- id: K3-01
-- titel: Fødsel, dåb, død eller begravelse: de to udgavers datoer kan ikke begge være rigtige
-- omraade: udgaver
-- alvor: middel
-- paalidelig: nej
-- Ingen af DAA 1939's datointervaller overlapper et af DAA 2018-20's. Begge påstande bevares (invariant 1): et træf er en
-- uenighed, ikke en fejl. To cirka-år med højst 2 års afstand er udeladt (skrivemåde). K3-03 tager datoer uden grænser.
, egne AS (
  SELECT p.gid, p.person_id, p.faktatype, p.assertion_id, p.source_id AS s, p.side, p.date_min, p.date_max, p.date_qualifier,
         regexp_replace(concat_ws(' | ', p.vaerdi_tekst, nullif(p.date_raw, p.vaerdi_tekst)), '\s+', ' ', 'g') AS tekst
    FROM pa p
   WHERE p.source_id IN (1, 3) AND p.faktatype IN ('fødsel', 'dåb', 'død', 'begravelse')
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'person' AND r.subjekt_id = p.person_id
                        AND r.rolle IN ('fejlpost_af', 'henviser_til'))
)
, par AS (
  SELECT x.gid, x.faktatype,
         min(x.person_id) AS p1, array_agg(DISTINCT y.person_id) AS p3,
         string_agg(DISTINCT x.tekst, ' // ') AS v1, string_agg(DISTINCT y.tekst, ' // ') AS v3,
         string_agg(DISTINCT y.side, ', ') AS side3,
         bool_or(daterange(x.date_min, x.date_max, '[]') && daterange(y.date_min, y.date_max, '[]')) AS forenelig,
         bool_and(x.tekst ~* '\m(ca|o|omkr)\.' AND y.tekst ~* '\m(ca|o|omkr)\.'
                  AND abs(extract(year FROM x.date_min) - extract(year FROM y.date_min)) <= 2) AS kun_cirka,
         min(least(abs(x.date_min - y.date_max), abs(y.date_min - x.date_max))) AS dage
    FROM egne x JOIN egne y ON y.gid = x.gid AND y.faktatype = x.faktatype AND x.s = 1 AND y.s = 3
   WHERE x.date_min IS NOT NULL AND x.date_max IS NOT NULL AND y.date_min IS NOT NULL AND y.date_max IS NOT NULL
   GROUP BY x.gid, x.faktatype
), ud AS (
  SELECT gid || ':' || faktatype AS noegle, p1::bigint AS person_id, p3::bigint[] AS andre_ids, 'DAA 2018-20: ' || v1 AS vaerdi_a,
         'DAA 1939: ' || v3 AS vaerdi_b, 'DAA 2018-20 / DAA 1939 s. ' || coalesce(side3, '?') AS kilde,
         faktatype || ', mindste afstand ' || dage || ' dage' AS detalje
    FROM par WHERE NOT forenelig AND NOT kun_cirka
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
