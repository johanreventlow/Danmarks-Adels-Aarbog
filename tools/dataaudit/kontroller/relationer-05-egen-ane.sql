-- id: K2-05
-- titel: Person er sin egen ane (kredsløb i barn-forælder-kanter, på samme_som-gruppen)
-- omraade: relationer
-- alvor: hoej
-- paalidelig: ja
, op AS (
  SELECT DISTINCT gc.gid AS c, gp.gid AS p
    FROM public.family_member b JOIN gruppe gc ON gc.pid = b.person_id
    JOIN public.family_member pm ON pm.family_id = b.family_id AND pm.rolle = 'partner'
    JOIN gruppe gp ON gp.pid = pm.person_id
   WHERE b.rolle = 'barn'
), anc(start, cur, d, path) AS (
  SELECT c, p, 1, ARRAY[c, p] FROM op
  UNION ALL
  SELECT a.start, u.p, a.d + 1, a.path || u.p
    FROM anc a JOIN op u ON u.c = a.cur
   WHERE a.d < 40 AND a.cur <> a.start AND (u.p = a.start OR u.p <> ALL (a.path))
)
SELECT 'g' || a.start AS noegle, a.start AS person_id, a.path[2:array_length(a.path, 1)] AS andre_ids,
       'kredsløb af længde ' || a.d AS vaerdi_a, array_to_string(a.path, ' -> ') AS vaerdi_b, 'redaktionel' AS kilde,
       'gruppe-id (gid) = mindste person-id i samme_som-gruppen; kanter via barn-rækker og familiens partnere' AS detalje
  FROM anc a JOIN aaben o ON o.pid = a.start AND o.gid = a.start
 WHERE a.cur = a.start
 ORDER BY a.d
