-- id: K3-08
-- titel: Navn: hver udgave har mindst ét for- eller efternavn, som den anden ikke har
-- omraade: udgaver
-- alvor: lav
-- paalidelig: nej
-- Titler, »til <gods>«, parenteser og slægtsnavnet Reventlow tælles ikke. Skrivemåder foldes (Hinrich/Henrik, Detlef/Ditlev,
-- Nicolaus/Claus, w/v, c/k ...), og to navneord regnes som ens, når de tre første foldede bogstaver er ens.
, navneord AS (
  SELECT DISTINCT p.gid, p.person_id, p.source_id AS s, p.side, p.vaerdi_tekst AS navn, w.ord,
         left(CASE WHEN w.ord ~ '^(hinrich|hein?rich|henrich|hen?rik)$' THEN 'henrik' WHEN w.ord ~ '^(det|dit|tiel)h?l' THEN 'ditlev'
                   WHEN w.ord ~ '^(nicol|klaus|claus)' THEN 'klaus' WHEN w.ord ~ '^fr(ie?|e)de?r|^fritz$' THEN 'frederik' WHEN w.ord ~ '^[ei]lsabe' THEN 'elsabe'
                   WHEN w.ord ~ '^(curt|kurt)' THEN 'kurt' WHEN w.ord ~ '^(jaspar|jesper)' THEN 'jesper' WHEN w.ord ~ '^bert?r' OR w.ord = 'bartram' THEN 'bertram'
                   WHEN w.ord ~ '^i[wv]en|^iwan' THEN 'iven' WHEN w.ord ~ '^l(ou|ov|u)i?s' THEN 'louise' WHEN w.ord ~ '^ed[uv]ard' THEN 'edvard' WHEN w.ord ~ '^(wulf|volf)' THEN 'volf'
                   WHEN w.ord ~ '^(jochen|joa[ck])' THEN 'joachim' WHEN w.ord ~ '^id[ae]$' THEN 'ida' WHEN w.ord ~ '^ott[eo]$' THEN 'otto' WHEN w.ord ~ '^sieg?f|^sigf' THEN 'sigfred'
                   ELSE regexp_replace(replace(replace(replace(replace(replace(replace(translate(w.ord, 'zyüäöéj', 'siiæøei'), 'ch', 'k'), 'gh', 'g'), 'ph', 'f'), 'th', 't'), 'aa', 'å'), 'ae', 'æ'), '(.)\1+', '\1', 'g') END, 3) AS n0
    FROM pa p CROSS JOIN LATERAL regexp_split_to_table(
           regexp_replace(lower(p.vaerdi_tekst), '\([^)]*\)|\[[^]]*\]|\mtil .*$|,.*$', ' ', 'g'), '[^[:alpha:]]+') AS w(ord)
   WHERE p.faktatype = 'navn' AND p.source_id IN (1, 3) AND length(w.ord) > 2
     AND w.ord !~ '^(von|der|den|und|van|zu|af|de|til|dansk|grosserer|infanteriet|datter|søn|unavngivet|reventl.*|.*(grev?e?(inde)?|herreinde|herre|nesse|tesse|junker|mester|raad|råd|major|mand|løjtnant|lieutenant|general|oberst|konge?|baron|hertug|adel))$'
), kun AS (
  SELECT a.gid, a.s, min(a.person_id) AS pid, array_agg(DISTINCT a.person_id) AS pids, min(a.side) AS side, string_agg(DISTINCT a.navn, ' // ') AS navn, string_agg(DISTINCT a.ord, ' ') AS ord
    FROM navneord a WHERE NOT EXISTS (SELECT 1 FROM navneord b WHERE b.gid = a.gid AND b.s <> a.s AND translate(b.n0, 'cw', 'kv') = translate(a.n0, 'cw', 'kv')) GROUP BY a.gid, a.s
), ud AS (
  SELECT x.gid || ':navn' AS noegle, x.pid::bigint AS person_id, y.pids::bigint[] AS andre_ids, 'DAA 2018-20: ' || x.navn AS vaerdi_a, 'DAA 1939: ' || y.navn AS vaerdi_b,
         'DAA 2018-20 / DAA 1939 s. ' || coalesce(y.side, '?') AS kilde, 'kun 2018-20: ' || x.ord || ' · kun 1939: ' || y.ord AS detalje
    FROM kun x JOIN kun y ON y.gid = x.gid AND x.s = 1 AND y.s = 3
)
SELECT noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje FROM ud ORDER BY noegle
