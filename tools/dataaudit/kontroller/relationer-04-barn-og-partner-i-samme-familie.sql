-- id: K2-04
-- titel: Person er både barn og partner i samme familie
-- omraade: relationer
-- alvor: hoej
-- paalidelig: ja
SELECT 'p' || b.person_id || ':f' || b.family_id AS noegle, b.person_id, ARRAY[b.family_id]::bigint[] AS andre_ids,
       'barn i familie ' || b.family_id AS vaerdi_a, 'partner i samme familie' AS vaerdi_b, 'redaktionel' AS kilde,
       'barn-konfidens ' || coalesce(b.konfidens, '-') AS detalje
  FROM public.family_member b JOIN public.family_member p ON p.family_id = b.family_id AND p.person_id = b.person_id AND p.rolle = 'partner'
  JOIN aaben o ON o.pid = b.person_id
 WHERE b.rolle = 'barn'
