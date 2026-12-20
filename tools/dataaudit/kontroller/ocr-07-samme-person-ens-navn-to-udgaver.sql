-- id: K5-07
-- titel: Samme person i to udgaver med næsten ens navn (ét bogstav adskiller, ikke en kendt stavevariant)
-- omraade: ocr
-- alvor: middel
-- paalidelig: nej
-- Sammenligner ord i gældende navne på tværs af udgaver i samme samme_som-gruppe. Systematiske ortografivarianter (a/e sidst i ordet,
-- c/k, v/w, f/v, d/t, i/y, s/z, ü/y, u/ü, o/ö, e/é) udelukkes; resten er enten OCR-fejl i den ene udgave eller en bevidst anden stavemåde.
, vok AS (
  SELECT f.subjekt_id AS pid, g.gid, ci.source_id, a.id AS aid, a.vaerdi_tekst AS navn, t
    FROM public.fact f
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status IN ('afklaret', 'omstridt')
    JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id AND a.id = c.valgt_assertion_id
    JOIN aaben g ON g.pid = f.subjekt_id
    LEFT JOIN LATERAL (SELECT x.source_id FROM public.citation x WHERE x.assertion_id = a.id ORDER BY x.id LIMIT 1) ci ON true
   CROSS JOIN LATERAL regexp_split_to_table(regexp_replace(a.vaerdi_tekst, '[\[\]()]', ' ', 'g'), '[\s,;.\-]+') t
   WHERE f.subjekt_type = 'person' AND f.faktatype = 'navn' AND length(t) >= 4 AND t ~ '^[A-ZÆØÅ][a-zæøåéü]+$'
), par AS (
  SELECT a.gid, a.pid AS pid_a, b.pid AS pid_b, a.t AS ta, b.t AS tb, a.navn AS na, b.navn AS nb, a.source_id AS sa, b.source_id AS sb, a.aid AS aid_a, b.aid AS aid_b,
         (SELECT min(i) FROM generate_series(1, length(a.t)) i WHERE substr(a.t, i, 1) <> substr(b.t, i, 1)) AS pos
    FROM vok a JOIN vok b ON a.gid = b.gid AND a.t < b.t AND length(a.t) = length(b.t) AND a.source_id IS DISTINCT FROM b.source_id
   WHERE (SELECT count(*) FROM generate_series(1, length(a.t)) i WHERE substr(a.t, i, 1) <> substr(b.t, i, 1)) = 1
     AND NOT EXISTS (SELECT 1 FROM vok c WHERE c.gid = a.gid AND c.source_id IS NOT DISTINCT FROM b.source_id AND c.t = a.t)
     AND NOT EXISTS (SELECT 1 FROM vok c WHERE c.gid = a.gid AND c.source_id IS NOT DISTINCT FROM a.source_id AND c.t = b.t)
), filt AS (
  SELECT p.*, lower(substr(ta, pos, 1)) AS x, lower(substr(tb, pos, 1)) AS y
    FROM par p
)
SELECT 'grp:' || gid || ':' || ta || '/' || tb, pid_a::bigint, ARRAY[pid_b]::bigint[], na, nb,
       'DAA 2018-20 / DAA 1939', 'ord ' || ta || ' mod ' || tb || '; assertion ' || aid_a || ' og ' || aid_b
  FROM filt
 WHERE NOT (least(x, y) || greatest(x, y) IN ('ck', 'vw', 'fv', 'dt', 'iy', 'sz', 'üy', 'uü', 'oö', 'eé', 'ij', 'gk')
            OR (least(x, y) = 'a' AND greatest(x, y) = 'e' AND pos = length(ta)))
