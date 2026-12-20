-- id: K2-03
-- titel: Barn står som barn i to eller flere familier
-- omraade: relationer
-- alvor: hoej
-- paalidelig: ja
SELECT 'p' || fm.person_id AS noegle, fm.person_id, array_agg(DISTINCT fm.family_id ORDER BY fm.family_id) AS andre_ids,
       'barn i ' || count(DISTINCT fm.family_id) || ' familier' AS vaerdi_a,
       'valgt forældrefamilie: ' || coalesce((SELECT string_agg(DISTINCT a.objekt_id::text, ',') FROM pf JOIN public.assertion a ON a.id = pf.assertion_id
                                               WHERE pf.person_id = fm.person_id AND pf.faktatype = 'forældrefamilie'), 'ingen') AS vaerdi_b,
       'redaktionel' AS kilde, 'barn-rækker ordinal: ' || string_agg(coalesce(fm.ordinal::text, '-') || '/' || coalesce(fm.konfidens, '-'), ',') AS detalje
  FROM public.family_member fm JOIN aaben o ON o.pid = fm.person_id
 WHERE fm.rolle = 'barn'
 GROUP BY fm.person_id HAVING count(DISTINCT fm.family_id) > 1
