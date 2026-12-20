-- id: K4-11
-- titel: Ægtefællens efternavn nævnes ikke i personens tekst
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Samme kilde for ægtefællens navn og for teksten. Fanger ægteskaber fra en forkert post; stavemåder og afkortede tekster er støj.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), e AS MATERIALIZED (
  SELECT DISTINCT a.family_id, a.person_id AS pid, v.person_id AS ep, v.source_id, coalesce(p.visning_fuldt_navn, p.visning_navn) AS navn,
         regexp_replace(lower(substring(btrim(regexp_replace(coalesce(p.visning_fuldt_navn, p.visning_navn), '\(.*\)|,.*| til .*', '', 'g')) from '[^ ]+$')), '[^a-z0-9æøåäöüé]','','g') AS en
    FROM public.family_member a
    JOIN public.family_member b ON b.family_id = a.family_id AND b.rolle = 'partner' AND b.person_id <> a.person_id
    JOIN pf v ON v.person_id = b.person_id AND v.faktatype = 'navn' AND v.source_id IN (1, 3) JOIN public.person p ON p.id = b.person_id
   WHERE a.rolle = 'partner'
)
SELECT e.family_id || '/' || e.ep AS noegle, e.pid AS person_id, ARRAY[e.ep] AS andre_ids, e.navn AS vaerdi_a, right(tx.raa, 200) AS vaerdi_b,
       CASE e.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde, 'familie ' || e.family_id AS detalje
  FROM e JOIN tx ON tx.pid = e.pid AND tx.source_id = e.source_id
 WHERE length(e.en) > 2 AND strpos(tx.t, e.en) = 0
 ORDER BY e.family_id
