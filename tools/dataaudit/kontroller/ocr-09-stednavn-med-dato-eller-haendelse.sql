-- id: K5-09
-- titel: Stednavn brugt af åbne personers fakta indeholder dato, døbt/død-ord eller afsluttende tegnsætning
-- omraade: ocr
-- alvor: middel
-- paalidelig: ja
-- Eksempel på fejltype: »Glückstadt, dbt. 1 Marts« (sted med dato). Kun steder, der faktisk bruges af et åbent persons-faktum, tælles;
-- uanvendte rå stedstrenge (antal_fakta = 0) ses ikke af læseren.
SELECT 'sted:' || pl.id || ':' || pf.fact_id, pf.person_id::bigint, '{}'::bigint[], pl.navn, pf.faktatype,
       CASE pf.source_id WHEN 1 THEN 'DAA 2018-20' WHEN 3 THEN 'DAA 1939 s. ' || coalesce(pf.side, '?') ELSE 'redaktionel' END,
       'place ' || pl.id || ' type ' || coalesce(pl.type, '-') || '; fact ' || pf.fact_id
  FROM pf JOIN public.place pl ON pl.id = pf.sted_id
 WHERE pl.type IS DISTINCT FROM 'relativ_henvisning'
   AND (pl.navn ~ '(dbt\.|døbt|†|\mf\. |[0-9]{3,}|\mg\. m\.|[,;(-]\s*$|^\s|\s$|\n)' OR pl.navn ~ '[|{}~¦]')
