-- id: K2-01
-- titel: Valgt forældrepåstand peger på en familie, hvor barnet ikke står som barn
-- omraade: relationer
-- alvor: hoej
-- paalidelig: ja
, fp AS (
  SELECT pf.person_id, pf.gid, pf.fact_id, pf.assertion_id, a.objekt_id AS fam, pf.source_id, pf.side
    FROM pf JOIN public.assertion a ON a.id = pf.assertion_id
   WHERE pf.faktatype = 'forældrefamilie' AND a.objekt_type = 'family'
)
SELECT 'p' || fp.person_id || ':f' || fp.fam AS noegle, fp.person_id, ARRAY[fp.fam]::bigint[] AS andre_ids,
       'forældrepåstand -> familie ' || fp.fam AS vaerdi_a,
       coalesce((SELECT 'barn i familie ' || string_agg(fm.family_id::text, ',') FROM public.family_member fm
                  WHERE fm.person_id = fp.person_id AND fm.rolle = 'barn'), 'ingen barn-række') AS vaerdi_b,
       CASE fp.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' || coalesce(' s. ' || fp.side, '') ELSE 'redaktionel' END AS kilde,
       'fact ' || fp.fact_id || ', assertion ' || fp.assertion_id
       || CASE WHEN EXISTS (SELECT 1 FROM public.family_member fm JOIN gruppe g ON g.pid = fm.person_id
                             WHERE g.gid = fp.gid AND fm.family_id = fp.fam AND fm.rolle = 'barn' AND fm.person_id <> fp.person_id)
                THEN '; samme_som-rækken står som barn i familien (læseren ser barnet via foldning)'
                ELSE '; ingen i samme_som-gruppen står som barn i familien (synligt for læseren: forældre mangler)' END AS detalje
  FROM fp
 WHERE NOT EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.family_id = fp.fam AND fm.person_id = fp.person_id AND fm.rolle = 'barn')
