-- id: K3-03
-- titel: Datoer uden grænser: dag eller måned er forskellig i de to udgaver
-- omraade: udgaver
-- alvor: lav
-- paalidelig: nej
-- For dåb, begravelse m.m., hvor mindst én udgave mangler date_min (»s.å.«, »s.m.«, »12 (17) Febr.«), sammenlignes første dag
-- og måned i teksten. »s.m.« giver kun dagen. Nævner en tekst flere datoer, bruges kun den første: kandidatliste.
, egne AS (
  SELECT p.gid, p.person_id, p.faktatype, p.assertion_id, p.source_id AS s, p.side, p.date_min, p.date_max, p.date_qualifier,
         regexp_replace(concat_ws(' | ', p.vaerdi_tekst, nullif(p.date_raw, p.vaerdi_tekst)), '\s+', ' ', 'g') AS tekst
    FROM pa p
   WHERE p.source_id IN (1, 3) AND p.faktatype IN ('fødsel', 'dåb', 'død', 'begravelse')
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'person' AND r.subjekt_id = p.person_id
                        AND r.rolle IN ('fejlpost_af', 'henviser_til'))
)
, dele AS (
  SELECT e.*, (regexp_match(e.tekst, '\m([0-3]?[0-9])\.? ?(?:\(\d+\) ?)?(?:jan|feb|mar|apr|maj|jun|jul|aug|sep|okt|nov|dec|s\. ?m)', 'i'))[1]::int AS dag,
         lower((regexp_match(e.tekst, '\m[0-3]?[0-9]\.? ?(?:\(\d+\) ?)?(jan|feb|mar|apr|maj|jun|jul|aug|sep|okt|nov|dec)', 'i'))[1]) AS md,
         (regexp_match(e.tekst, '\m(1[0-9]{3})\M'))[1]::int AS aar
    FROM egne e
), par AS (
  SELECT x.gid, x.faktatype, min(x.person_id) AS p1, array_agg(DISTINCT y.person_id) AS p3, string_agg(DISTINCT x.tekst, ' // ') AS v1,
         string_agg(DISTINCT y.tekst, ' // ') AS v3, string_agg(DISTINCT y.side, ', ') AS side3,
         bool_and(x.dag IS DISTINCT FROM y.dag OR (x.md IS NOT NULL AND y.md IS NOT NULL AND x.md <> y.md)
                  OR (x.aar IS NOT NULL AND y.aar IS NOT NULL AND x.aar <> y.aar)) AS uens
    FROM dele x JOIN dele y ON y.gid = x.gid AND y.faktatype = x.faktatype AND x.s = 1 AND y.s = 3
   WHERE (x.date_min IS NULL OR y.date_min IS NULL)
     AND ((x.dag IS NOT NULL AND y.dag IS NOT NULL) OR (x.aar IS NOT NULL AND y.aar IS NOT NULL))
   GROUP BY x.gid, x.faktatype
), ud AS (
  SELECT gid || ':' || faktatype AS noegle, p1::bigint AS person_id, p3::bigint[] AS andre_ids, 'DAA 2018-20: ' || v1 AS vaerdi_a,
         'DAA 1939: ' || v3 AS vaerdi_b, 'DAA 2018-20 / DAA 1939 s. ' || coalesce(side3, '?') AS kilde, faktatype AS detalje
    FROM par WHERE uens
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
