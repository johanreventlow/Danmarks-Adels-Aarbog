-- id: K4-07
-- titel: Biografiteksten begynder ikke med personens navn
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Første navneord (5 tegn) skal stå blandt tekstens første 130 tegn. Fanger forkert tekst og tekster skåret midt i en post.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
)
SELECT tx.pid || '/' || tx.source_id AS noegle, tx.pid AS person_id, NULL::bigint[] AS andre_ids, p.visning_navn AS vaerdi_a, left(tx.raa, 130) AS vaerdi_b,
       CASE tx.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde, 'navnet står ikke i tekstens begyndelse' AS detalje
  FROM tx JOIN public.person p ON p.id = tx.pid
 WHERE p.visning_navn IS NOT NULL
   AND strpos(left(tx.t, 130), left(regexp_replace(lower(split_part(p.visning_navn, ' ', 1)), '[^a-z0-9æøåäöüé]','','g'), 5)) = 0
 ORDER BY tx.pid
