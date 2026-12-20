-- id: K4-10
-- titel: Barnets nummer ligger uden for de numre, forælderens tekst henviser til
-- omraade: tilskrivning
-- alvor: hoej
-- paalidelig: ja
-- 2018-20: »8 børn: Tiende slægtled, I, nr. 18-25.« Barnet i familien skal have et nummer i intervallet.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), sp AS MATERIALIZED (
  SELECT pid, min(x[1]::int) AS lo, max(coalesce(x[2], x[1])::int) AS hi, string_agg(x[1] || '-' || coalesce(x[2], x[1]), ', ') AS numre
    FROM (SELECT tx.pid, regexp_matches(tx.raa, '[0-9]+ b[øo]rn?:[^.]{0,60}?nr\. ?([0-9]+)(?:\s?[-–‑]\s?([0-9]+))?', 'g') AS x FROM tx WHERE tx.source_id = 1) z
   GROUP BY pid
)
SELECT m.family_id || '/' || m.person_id AS noegle, m.person_id, ARRAY[sp.pid] AS andre_ids, x.linje || ' nr. ' || x.nr AS vaerdi_a, 'nr. ' || sp.numre AS vaerdi_b,
       'DAA 2018-20'::text AS kilde, 'familie ' || m.family_id AS detalje
  FROM sp JOIN public.family_member f ON f.person_id = sp.pid AND f.rolle = 'partner'
  JOIN public.family_member m ON m.family_id = f.family_id AND m.rolle = 'barn'
  JOIN aaben o ON o.pid = m.person_id
  JOIN public.person_external_id x ON x.person_id = m.person_id AND x.source_id = 1
 WHERE x.nr NOT BETWEEN sp.lo AND sp.hi
 ORDER BY m.family_id, m.person_id
