-- id: K3-02
-- titel: Samme udgave giver samme person to uforenelige datoer
-- omraade: udgaver
-- alvor: hoej
-- paalidelig: nej
-- To påstande fra SAMME udgave om samme samme_som-gruppe og samme faktatype, uden overlap. Tegn på forkert samme_som, på en
-- fejllæst oplysning eller på, at bogen selv nævner personen to steder med hver sin dato.
, egne AS (
  SELECT p.gid, p.person_id, p.faktatype, p.assertion_id, p.source_id AS s, p.side, p.date_min, p.date_max, p.date_qualifier,
         regexp_replace(concat_ws(' | ', p.vaerdi_tekst, nullif(p.date_raw, p.vaerdi_tekst)), '\s+', ' ', 'g') AS tekst
    FROM pa p
   WHERE p.source_id IN (1, 3) AND p.faktatype IN ('fødsel', 'dåb', 'død', 'begravelse')
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'person' AND r.subjekt_id = p.person_id
                        AND r.rolle IN ('fejlpost_af', 'henviser_til'))
)
, ud AS (
  SELECT least(x.assertion_id, y.assertion_id) || '-' || greatest(x.assertion_id, y.assertion_id) AS noegle,
         x.person_id::bigint AS person_id, ARRAY[y.person_id]::bigint[] AS andre_ids, x.tekst AS vaerdi_a, y.tekst AS vaerdi_b,
         CASE x.s WHEN 1 THEN 'DAA 2018-20' ELSE 'DAA 1939 s. ' || coalesce(x.side, '?') || ' / s. ' || coalesce(y.side, '?') END AS kilde,
         x.faktatype || CASE WHEN x.person_id = y.person_id THEN ', samme post' ELSE ', to poster i gruppe ' || x.gid END AS detalje
    FROM egne x JOIN egne y ON y.gid = x.gid AND y.faktatype = x.faktatype AND y.s = x.s AND y.assertion_id > x.assertion_id
   WHERE NOT daterange(x.date_min, x.date_max, '[]') && daterange(y.date_min, y.date_max, '[]')
     AND x.date_min IS NOT NULL AND x.date_max IS NOT NULL AND y.date_min IS NOT NULL AND y.date_max IS NOT NULL
     AND NOT (x.tekst ~* '\m(ca|o|omkr)\.' AND y.tekst ~* '\m(ca|o|omkr)\.' AND abs(extract(year FROM x.date_min) - extract(year FROM y.date_min)) <= 2)
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
