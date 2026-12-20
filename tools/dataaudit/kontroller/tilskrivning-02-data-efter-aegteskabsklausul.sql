-- id: K4-02
-- titel: Livsdato, titel eller orden står kun efter ægteskabsklausulen (ægtefællens data)
-- omraade: tilskrivning
-- alvor: hoej
-- paalidelig: ja
-- #476: efter »Gift med X (F.: …),« (2018-20) og »g. m. X,« (1939) følger ægtefællens egne data. Træf = oplysningen
-- findes i personens egen tekst, men kun efter den første ægteskabsklausul.
, tx AS MATERIALIZED (
  SELECT o.gid, n.subjekt_id AS pid, n.source_id, string_agg(n.tekst, ' ' ORDER BY n.id) AS raa,
         string_agg(regexp_replace(lower(n.tekst), '[^a-z0-9æøåäöüé]','','g'), '|' ORDER BY n.id) AS t
    FROM public.narrative n JOIN aaben o ON o.pid = n.subjekt_id
   WHERE n.subjekt_type = 'person' GROUP BY 1, 2, 3
), del AS MATERIALIZED (
  SELECT pid, source_id, raa, m, regexp_replace(lower(left(raa, m - 1)), '[^a-z0-9æøåäöüé]','','g') AS foer,
         regexp_replace(lower(substr(raa, m)), '[^a-z0-9æøåäöüé]','','g') AS efter
    FROM (SELECT tx.*, regexp_instr(raa, '(^|[\s(–—,;.])([Gg]ift|[Gg]\.)\s+([0-9]|m\.|med |o\.|ca\.|før|efter|ifølge|i |paa |på )') AS m FROM tx) z WHERE m > 0
), v AS MATERIALIZED (
  SELECT pf.*, regexp_replace(lower(coalesce(citat_tekst, date_raw)), '[^a-z0-9æøåäöüé]','','g') AS q
    FROM pf WHERE source_id IN (1, 3) AND faktatype NOT IN ('forældrefamilie', 'navn')
)
SELECT v.assertion_id::text AS noegle, v.person_id,
       (SELECT array_agg(DISTINCT b.person_id) FROM public.family_member a
          JOIN public.family_member b ON b.family_id = a.family_id AND b.rolle = 'partner' AND b.person_id <> a.person_id
          JOIN aaben o ON o.pid = b.person_id WHERE a.person_id = v.person_id AND a.rolle = 'partner') AS andre_ids,
       coalesce(v.citat_tekst, v.date_raw) AS vaerdi_a, substr(d.raa, greatest(1, d.m - 40), 340) AS vaerdi_b,
       CASE v.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939' ELSE 'redaktionel' END || coalesce(' s. ' || v.side, '') AS kilde,
       v.faktatype || ' står kun efter ægteskabsklausulen; faktum ' || v.fact_id AS detalje
  FROM v JOIN del d ON d.pid = v.person_id AND d.source_id = v.source_id
 WHERE length(v.q) >= 4 AND strpos(d.foer, v.q) = 0 AND strpos(d.efter, v.q) > 0
 ORDER BY v.person_id, v.assertion_id
