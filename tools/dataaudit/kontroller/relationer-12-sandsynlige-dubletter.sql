-- id: K2-12
-- titel: Sandsynlige dubletter: samme første+sidste navneord og forenelige datoer, uden samme_som og ikke_samme_som
-- omraade: relationer
-- alvor: middel
-- paalidelig: nej
, nm0 AS (
  SELECT o.gid, o.pid, regexp_split_to_array(trim(lower(regexp_replace(translate(coalesce(p.visning_fuldt_navn, p.visning_navn), '-‑', '  '), '[^[:alpha:] ]', '', 'g'))), ' +') AS ord
    FROM aaben o JOIN public.person p ON p.id = o.pid
   WHERE coalesce(p.visning_fuldt_navn, p.visning_navn) IS NOT NULL
), nm AS (
  -- nøgle = første og sidste ord i navnet (mellemnavne ignoreres)
  SELECT gid, pid, ord[1] || ' ' || ord[array_length(ord, 1)] AS navn FROM nm0 WHERE array_length(ord, 1) >= 2
), nmg AS (
  SELECT gid, navn, min(pid) AS rep FROM nm WHERE navn ~ ' ' GROUP BY gid, navn
), dt AS (
  SELECT pf.gid,
         min(pf.date_min) FILTER (WHERE pf.faktatype = 'fødsel') AS f_min, max(pf.date_max) FILTER (WHERE pf.faktatype = 'fødsel') AS f_max,
         min(pf.date_min) FILTER (WHERE pf.faktatype = 'død') AS d_min, max(pf.date_max) FILTER (WHERE pf.faktatype = 'død') AS d_max
    FROM pf WHERE pf.faktatype IN ('fødsel', 'død') GROUP BY pf.gid
), kand AS (
  SELECT a.navn, a.gid AS ga, b.gid AS gb, a.rep AS pa_, b.rep AS pb_,
         da.f_min AS afmin, da.f_max AS afmax, db.f_min AS bfmin, db.f_max AS bfmax, da.d_min AS admin, da.d_max AS admax, db.d_min AS bdmin, db.d_max AS bdmax
    FROM nmg a JOIN nmg b ON b.navn = a.navn AND b.gid > a.gid
    LEFT JOIN dt da ON da.gid = a.gid LEFT JOIN dt db ON db.gid = b.gid
   WHERE NOT EXISTS (SELECT 1 FROM public.family_member x JOIN gruppe g ON g.pid = x.person_id AND g.gid = a.gid
                      JOIN public.family_member y ON y.family_id = x.family_id AND y.rolle <> x.rolle JOIN gruppe h ON h.pid = y.person_id AND h.gid = b.gid)
     AND NOT EXISTS (SELECT 1 FROM public.relation r JOIN gruppe g1 ON g1.pid = r.subjekt_id JOIN gruppe g2 ON g2.pid = r.objekt_id
                      WHERE r.rolle = 'ikke_samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'
                        AND ((g1.gid = a.gid AND g2.gid = b.gid) OR (g1.gid = b.gid AND g2.gid = a.gid)))
)
SELECT 'g' || ga || ':g' || gb AS noegle, pa_ AS person_id, ARRAY[pb_]::bigint[] AS andre_ids,
       'navn "' || navn || '", født ' || coalesce(afmin::text, '?') || '..' || coalesce(afmax::text, '?') || ', død ' || coalesce(admin::text, '?') || '..' || coalesce(admax::text, '?') AS vaerdi_a,
       'født ' || coalesce(bfmin::text, '?') || '..' || coalesce(bfmax::text, '?') || ', død ' || coalesce(bdmin::text, '?') || '..' || coalesce(bdmax::text, '?') AS vaerdi_b,
       'DAA 2018-20 / DAA 1939' AS kilde,
       CASE WHEN EXISTS (SELECT 1 FROM public.family_member x JOIN gruppe g ON g.pid = x.person_id AND g.gid = ga
                          JOIN public.family_member y ON y.family_id = x.family_id AND y.rolle = x.rolle JOIN gruppe h ON h.pid = y.person_id AND h.gid = gb)
            THEN 'begge i samme familie som søskende/medpartnere (samme navn: søskende eller ægtefælle?)' ELSE 'forskellige familier' END
            || '; navnenøgle = første + sidste ord; forælder-barn-par er udeladt' AS detalje
  FROM kand
 WHERE (afmin IS NULL OR bfmin IS NULL OR (afmin <= bfmax AND bfmin <= afmax))
   AND (admin IS NULL OR bdmin IS NULL OR (admin <= bdmax AND bdmin <= admax))
   AND ((afmin IS NOT NULL AND bfmin IS NOT NULL) OR (admin IS NOT NULL AND bdmin IS NOT NULL))
