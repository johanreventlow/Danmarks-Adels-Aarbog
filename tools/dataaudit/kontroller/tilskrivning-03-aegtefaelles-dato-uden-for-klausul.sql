-- id: K4-03
-- titel: Ægtefælles dato står ikke i det ægteskab, teksten giver hende eller ham
-- omraade: tilskrivning
-- alvor: middel
-- paalidelig: nej
-- Ægtefæller uden egen post: datoen (dag-måned-år, ellers årstal) skal stå i partnerens tekst, uden for parenteser (en
-- parentes er tredjemand, »(gift 2° med …, † 1783)«) og i samme ægteskabsstykke som ægtefællens efternavn.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), stykke AS MATERIALIZED (
  SELECT pid, source_id, nr, regexp_replace(lower(s), '[^a-z0-9æøåäöüé]','','g') AS t
    FROM (SELECT tx.*, regexp_replace(regexp_replace(regexp_replace(raa, '\([^()]*\)', ' ', 'g'), '\([^()]*\)', ' ', 'g'), '\([^()]*\)', ' ', 'g') AS flad FROM tx) z,
         regexp_split_to_table(flad, '(^|[\s–—,;.])([Gg]ift|[Gg]\.|(?=[2-5]\s?[°?]))') WITH ORDINALITY AS x(s, nr)
), v AS MATERIALIZED (
  SELECT pf.*, pe.visning_navn AS navn,
         regexp_replace(lower(coalesce(substring(date_raw from '[0-9]{1,2}\.?\s+[[:alpha:]]+\.?\s+[0-9]{4}'), substring(date_raw from '[0-9]{4}'))), '[^a-z0-9æøåäöüé]','','g') AS d,
         regexp_replace(lower(substring(btrim(regexp_replace(coalesce(pe.visning_fuldt_navn, pe.visning_navn), '\(.*\)|,.*| til .*', '', 'g')) from '[^ ]+$')), '[^a-z0-9æøåäöüé]','','g') AS enavn
    FROM pf JOIN public.person pe ON pe.id = pf.person_id
   WHERE pf.uforanderlig AND pf.source_id IN (1, 3) AND pf.faktatype IN ('fødsel', 'død', 'begravelse', 'dåb', 'floruit') AND pf.date_raw ~ '[0-9]{4}'
     AND NOT EXISTS (SELECT 1 FROM tx WHERE tx.pid = pf.person_id AND tx.source_id = pf.source_id)
), r AS MATERIALIZED (
  SELECT v.*, par.person_id AS partner, m.family_id,
         (SELECT array_agg(nr) FROM stykke s WHERE s.pid = par.person_id AND s.source_id = v.source_id AND strpos(s.t, v.d) > 0) AS datonr,
         (SELECT array_agg(nr) FROM stykke s WHERE s.pid = par.person_id AND s.source_id = v.source_id AND strpos(s.t, v.enavn) > 0) AS navnnr
    FROM v JOIN public.family_member m ON m.person_id = v.person_id AND m.rolle = 'partner'
    JOIN public.family_member par ON par.family_id = m.family_id AND par.rolle = 'partner' AND par.person_id <> v.person_id
   WHERE EXISTS (SELECT 1 FROM tx WHERE tx.pid = par.person_id AND tx.source_id = v.source_id)
)
SELECT r.assertion_id::text AS noegle, r.person_id, array_agg(DISTINCT r.partner) AS andre_ids, r.date_raw AS vaerdi_a,
       (SELECT left(regexp_replace(tx.raa, '^.*?(?=([Gg]ift|[Gg]\. ))', ''), 300) FROM tx WHERE tx.pid = min(r.partner) AND tx.source_id = r.source_id) AS vaerdi_b,
       CASE r.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END AS kilde,
       r.navn || ': ' || r.faktatype || CASE WHEN min(r.datonr) IS NULL THEN ' findes ikke i partnerens tekst uden for parenteser'
         ELSE ' står i et andet stykke end ægtefællens navn' END || '; faktum ' || r.fact_id AS detalje
  FROM r
 GROUP BY r.assertion_id, r.person_id, r.date_raw, r.source_id, r.navn, r.faktatype, r.fact_id
HAVING bool_and(r.datonr IS NULL OR (r.navnnr IS NOT NULL AND NOT r.datonr && r.navnnr))
 ORDER BY r.person_id, r.assertion_id
