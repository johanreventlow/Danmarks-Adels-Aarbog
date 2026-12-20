-- id: K2-02
-- titel: Barn-række uden gældende forældrepåstand
-- omraade: relationer
-- alvor: middel
-- paalidelig: nej
SELECT 'p' || fm.person_id || ':f' || fm.family_id AS noegle, fm.person_id, ARRAY[fm.family_id]::bigint[] AS andre_ids,
       'barn i familie ' || fm.family_id AS vaerdi_a, 'ingen gældende forældrefamilie-påstand' AS vaerdi_b,
       'redaktionel' AS kilde,
       CASE WHEN EXISTS (SELECT 1 FROM pf JOIN gruppe g ON g.pid = pf.person_id
                          WHERE g.gid = o.gid AND pf.faktatype = 'forældrefamilie' AND pf.person_id <> fm.person_id)
            THEN 'andre i samme_som-gruppen har forældrepåstand (kun rådata)'
            ELSE 'ingen i gruppen har forældrepåstand (importen har kun barn-rækken)' END AS detalje
  FROM public.family_member fm JOIN aaben o ON o.pid = fm.person_id
 WHERE fm.rolle = 'barn'
   AND NOT EXISTS (SELECT 1 FROM pf WHERE pf.person_id = fm.person_id AND pf.faktatype = 'forældrefamilie')
