-- id: K2-08
-- titel: Samme par står som partnere i flere familier
-- omraade: relationer
-- alvor: middel
-- paalidelig: ja
SELECT 'p' || a.person_id || ':' || b.person_id AS noegle, a.person_id, ARRAY[b.person_id]::bigint[] AS andre_ids,
       'familier ' || string_agg(DISTINCT a.family_id::text, ',') AS vaerdi_a,
       'børn pr. familie: ' || string_agg(DISTINCT a.family_id || '=' || (SELECT count(*) FROM public.family_member c WHERE c.family_id = a.family_id AND c.rolle = 'barn'), ',') AS vaerdi_b,
       'redaktionel' AS kilde,
       'to partnere i ' || count(DISTINCT a.family_id) || ' familier: dobbeltfamilie (jf. #240) eller to ægteskaber med samme person' AS detalje
  FROM public.family_member a
  JOIN public.family_member b ON b.family_id = a.family_id AND b.person_id > a.person_id AND b.rolle = 'partner'
  JOIN aaben oa ON oa.pid = a.person_id JOIN aaben ob ON ob.pid = b.person_id
 WHERE a.rolle = 'partner'
 GROUP BY a.person_id, b.person_id HAVING count(DISTINCT a.family_id) > 1
