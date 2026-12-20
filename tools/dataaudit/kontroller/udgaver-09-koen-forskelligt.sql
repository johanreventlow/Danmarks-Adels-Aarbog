-- id: K3-09
-- titel: Samme person har forskelligt køn i to poster
-- omraade: udgaver
-- alvor: hoej
-- paalidelig: ja
, ud AS (
  SELECT a.pid || '-' || b.pid AS noegle, a.pid::bigint AS person_id, ARRAY[b.pid]::bigint[] AS andre_ids, pa1.koen::text AS vaerdi_a, pb.koen::text AS vaerdi_b,
         'arbejdsværdi på personen'::text AS kilde, 'gruppe ' || a.gid AS detalje
    FROM aaben a JOIN aaben b ON b.gid = a.gid AND b.pid > a.pid JOIN public.person pa1 ON pa1.id = a.pid JOIN public.person pb ON pb.id = b.pid
   WHERE pa1.koen <> pb.koen
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
