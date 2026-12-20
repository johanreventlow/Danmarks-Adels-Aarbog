-- id: K5-08
-- titel: Gældende navnepåstand indeholder titel, stilling eller gods (»… til <gods> (årstal)«)
-- omraade: ocr
-- alvor: middel
-- paalidelig: nej
-- visning_navn viser hele påstandsteksten, så titel/gods bliver en del af navnet i appen. Titel er ikke navn; »til <gods>« er ikke navn.
-- Kandidatliste (1939-ægtefæller): kendt tema fra 1939-kortene »titel i navn« (decisions); skrivevej red_ret_ocr_felt/red_ret_ocr_paastand.
SELECT 'ass:' || pf.assertion_id, pf.person_id::bigint, '{}'::bigint[], pf.vaerdi_tekst, p.visning_navn,
       CASE pf.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(pf.side, '?') ELSE 'redaktionel' END,
       'fact ' || pf.fact_id || '; længde ' || length(pf.vaerdi_tekst)
  FROM pf JOIN public.person p ON p.id = pf.person_id
 WHERE pf.faktatype = 'navn'
   AND (pf.vaerdi_tekst ~ '\m(til|ved) [A-ZÆØÅ]' OR pf.vaerdi_tekst ~ ','
        OR pf.vaerdi_tekst ~ '^(dansk|bayersk|preussisk|hert\.|General|Kammer|Geheime|Borgmester|Overjægermester|Comtesse|Grosserer|Kong |Biskop)'
        OR length(pf.vaerdi_tekst) > 70)
