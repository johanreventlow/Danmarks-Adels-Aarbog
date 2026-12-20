-- id: K2-09
-- titel: Partnere i samme familie har samme registrerede køn
-- omraade: relationer
-- alvor: middel
-- paalidelig: ja
SELECT 'f' || a.family_id || ':' || a.person_id || '/' || b.person_id AS noegle, a.person_id, ARRAY[b.person_id, a.family_id]::bigint[] AS andre_ids,
       'person ' || a.person_id || ' ' || pa.koen AS vaerdi_a, 'person ' || b.person_id || ' ' || pb.koen AS vaerdi_b,
       'redaktionel' AS kilde, 'andre_ids = [anden partner, familie-id]; køn er arbejdsværdi på personen (red_set_koen)' AS detalje
  FROM public.family_member a
  JOIN public.family_member b ON b.family_id = a.family_id AND b.person_id > a.person_id AND b.rolle = 'partner'
  JOIN public.person pa ON pa.id = a.person_id JOIN public.person pb ON pb.id = b.person_id
  JOIN aaben oa ON oa.pid = a.person_id JOIN aaben ob ON ob.pid = b.person_id
 WHERE a.rolle = 'partner' AND pa.koen IN ('mand', 'kvinde') AND pa.koen = pb.koen
