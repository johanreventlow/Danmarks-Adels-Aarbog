-- id: K5-06
-- titel: Enestående navneord én redigering fra et hyppigt navneord (mulig OCR-/skrivefejl)
-- omraade: ocr
-- alvor: lav
-- paalidelig: nej
-- Ord i gældende navne for åbne personer med forekomst i netop én samme_som-gruppe, hvor ét tegn adskiller det fra et ord med
-- forekomst i mindst 4 grupper. Historiske former (Ditlew, Henrich, Margretha) giver støj: kandidatliste, kræver kildetjek.
-- Ingen fuzzystrmatch i prod; erstattet af tegnvis sammenligning af ord med samme længde (substitution).
, tok AS MATERIALIZED (
  SELECT f.subjekt_id AS pid, g.gid, a.id AS aid, a.vaerdi_tekst AS navn, t
    FROM public.fact f JOIN public.assertion a ON a.target_type = 'fact' AND a.target_id = f.id
    JOIN gruppe g ON g.pid = f.subjekt_id
   CROSS JOIN LATERAL regexp_split_to_table(regexp_replace(a.vaerdi_tekst, '[\[\]()]', ' ', 'g'), '[\s,;.\-–—/:]+') t
   WHERE f.subjekt_type = 'person' AND f.faktatype IN ('navn', 'fødenavn') AND length(t) >= 4
     AND t ~ '^[A-ZÆØÅÄÖÜ][a-zæøåäöüéèßñ]+$'
), freq AS MATERIALIZED (
  SELECT t, count(DISTINCT gid) AS n FROM tok GROUP BY t
), par AS (
  SELECT r.t AS rar, c.t AS almindelig, c.n
    FROM freq r JOIN freq c ON c.n >= 4 AND length(c.t) = length(r.t) AND c.t <> r.t
   WHERE r.n = 1
     AND (SELECT count(*) FROM generate_series(1, length(r.t)) i WHERE substr(r.t, i, 1) <> substr(c.t, i, 1)) = 1
)
SELECT 'ord:' || p.rar || ':' || tk.pid, tk.pid::bigint, '{}'::bigint[], tk.navn, p.rar || ' ~ ' || p.almindelig || ' (' || p.n || ' grupper)',
       'redaktionel', 'assertion ' || tk.aid
  FROM par p JOIN tok tk ON tk.t = p.rar JOIN aaben o ON o.pid = tk.pid
