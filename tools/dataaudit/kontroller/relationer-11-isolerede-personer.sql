-- id: K2-11
-- titel: Person uden familie, forældrepåstand eller relation
-- omraade: relationer
-- alvor: lav
-- paalidelig: nej
SELECT 'p' || o.pid AS noegle, o.pid AS person_id, NULL::bigint[] AS andre_ids,
       'ingen family_member-række' AS vaerdi_a, 'ingen relation, ingen forældrepåstand' AS vaerdi_b, 'redaktionel' AS kilde,
       'samme_som-gruppe ' || o.gid || CASE WHEN o.pid <> o.gid THEN ' (rækken er alias; foldes i læsningen)' ELSE '' END AS detalje
  FROM aaben o
 WHERE NOT EXISTS (SELECT 1 FROM public.family_member m WHERE m.person_id = o.pid)
   AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE (r.subjekt_type = 'person' AND r.subjekt_id = o.pid) OR (r.objekt_type = 'person' AND r.objekt_id = o.pid))
   AND NOT EXISTS (SELECT 1 FROM pf WHERE pf.person_id = o.pid AND pf.faktatype = 'forældrefamilie')
