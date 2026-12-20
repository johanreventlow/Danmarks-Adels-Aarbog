-- id: K2-14
-- titel: Slægtsmedlem uden forældre i nogen udgave (hverken barn-række, forældrepåstand eller forældre_ukendt)
-- omraade: relationer
-- alvor: lav
-- paalidelig: nej
SELECT 'g' || o.gid AS noegle, min(o.pid) AS person_id, array_agg(o.pid ORDER BY o.pid) AS andre_ids,
       coalesce(min(p.visning_foedt), '?') || ' – ' || coalesce(min(p.visning_doed), '?') AS vaerdi_a,
       'ingen forælder i gruppen' AS vaerdi_b, 'DAA 2018-20 / DAA 1939' AS kilde,
       'medlem af slægt; stamfædre og personer, bogen ikke giver forældre, er bevidste (#536, decisions 2026-12-03)' AS detalje
  FROM aaben o JOIN public.person p ON p.id = o.pid
 GROUP BY o.gid
HAVING bool_or(EXISTS (SELECT 1 FROM public.person_slaegt_membership s WHERE s.person_id = o.pid))
   AND NOT bool_or(EXISTS (SELECT 1 FROM public.family_member b WHERE b.person_id = o.pid AND b.rolle = 'barn'))
   AND NOT bool_or(EXISTS (SELECT 1 FROM public.fact f WHERE f.subjekt_type = 'person' AND f.subjekt_id = o.pid AND f.faktatype IN ('forældrefamilie', 'forældre_ukendt')))
