-- id: K3-05
-- titel: Fødsel, dåb, død eller begravelse: udgaverne angiver steder, der modsiger hinanden
-- omraade: udgaver
-- alvor: middel
-- paalidelig: nej
-- Samme regel som læserfladens stederForenelige (packages/core/src/stedForenelighed.ts): samme sted, forælderkæde eller navn i
-- navn regnes som forenelige. Dobbelte steder og stavevarianter er med, til de er lagt sammen.
, kaede(id, over, led) AS (
  SELECT id, id, 0 FROM public.place
  UNION
  SELECT k.id, p.parent_id, k.led + 1 FROM kaede k JOIN public.place p ON p.id = k.over WHERE p.parent_id IS NOT NULL AND k.led < 6
)
, personsted AS (
  SELECT p.gid, p.person_id, p.fact_id, p.faktatype, p.sted_id, p.source_id AS s, p.side,
         regexp_replace(coalesce(p.date_raw, p.vaerdi_tekst, 'uden dato'), '\s+', ' ', 'g') AS tekst
    FROM pf p JOIN public.place pl ON pl.id = p.sted_id
   WHERE p.source_id IN (1, 3) AND p.faktatype IN ('fødsel', 'dåb', 'død', 'begravelse', 'bisættelse')
     AND btrim(coalesce(pl.navn, '')) <> '' AND pl.type IS DISTINCT FROM 'relativ_henvisning'
), stedpar AS (
  SELECT x.fact_id AS f1, y.fact_id AS f3, x.person_id::bigint AS person_id, ARRAY[y.person_id]::bigint[] AS andre_ids, x.faktatype,
         x.sted_id AS s1, y.sted_id AS s3, a.navn AS n1, b.navn AS n3, x.tekst AS t1, y.tekst AS t3, y.side,
CASE WHEN x.sted_id = y.sted_id THEN 'samme'
              WHEN EXISTS (SELECT 1 FROM kaede k WHERE (k.id, k.over) IN ((x.sted_id, y.sted_id), (y.sted_id, x.sted_id))) THEN 'over/under'
              WHEN ' ' || regexp_replace(lower(a.navn), '[^[:alnum:]]+', ' ', 'g') || ' ' LIKE '% ' || trim(regexp_replace(lower(b.navn), '[^[:alnum:]]+', ' ', 'g')) || ' %'
                OR ' ' || regexp_replace(lower(b.navn), '[^[:alnum:]]+', ' ', 'g') || ' ' LIKE '% ' || trim(regexp_replace(lower(a.navn), '[^[:alnum:]]+', ' ', 'g')) || ' %' THEN 'navn i navn'
              ELSE 'modsiger' END AS klasse
    FROM personsted x JOIN personsted y ON y.gid = x.gid AND y.faktatype = x.faktatype AND x.s = 1 AND y.s = 3
    JOIN public.place a ON a.id = x.sted_id JOIN public.place b ON b.id = y.sted_id
)
, ud AS (
  SELECT f1 || '-' || f3 AS noegle, person_id, andre_ids, 'DAA 2018-20: ' || n1 || ' (' || t1 || ')' AS vaerdi_a,
         'DAA 1939: ' || n3 || ' (' || t3 || ')' AS vaerdi_b, 'DAA 2018-20 / DAA 1939 s. ' || coalesce(side, '?') AS kilde,
         faktatype || ', ' || klasse || ', sted ' || s1 || ' / ' || s3 AS detalje
    FROM stedpar WHERE klasse = 'modsiger'
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
