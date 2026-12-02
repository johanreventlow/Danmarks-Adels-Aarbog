-- #587 runde 1 (2/12): 1939-importfejl rettet med redaktionens egne skriveveje. Intet fjernes fra bogens tekst.
--   1. Conrad 1198: godset »Kain« (estate 360) er en fejllæsning af »Kalø (1690)« (bogen s. 541; narrativ 867). Lægges
--      sammen i Kalø (estate 167) med red_sammenlaeg_estate; relation 2586 flytter med, citatet »Kain (1690)« bevares.
--   2. Bertram 1014: »o.s.v.« (estate 284) og Gotskalk 924: en hel sætning om en skænkning (estate 230, »bortgivet,
--      ikke i eje«) markeres »ikke et gods« (red_saet_estate); rækkerne og ejerforholdene bliver, men skjules for læserne.
--   3. Heinrich 1183: Kaltenhof står to gange; relation 2576 (importeret, uden periode og citat) fjernes med
--      red_slet_relation. 2577 (»til 1780«, citat »Dänischenhagen Sogn (til 1780)«) bliver.
--   4. Familie 398 (Ghese 988 ⚭ Peter von Ahlefeldt 1479): bogen siger »Peter von Ahlefeldt, der nævnes 1456 † 1483«.
--      Omtaleåret er blevet til både vielse (faktum 11079, »nævnes 1456«) og Peters fødsel (faktum 11077, »1456«).
--      Begge konklusioner trækkes tilbage (red_tilbagetraek_fakta); påstandene bevares (invariant 1), men læsere og
--      visningsfelter bruger kun afklarede konklusioner. Ægteskabet, noten og hans død 1483 bliver.
--   5. Note 1454 »gift efter en Anetavle (kilde-usikker)« står på Hennings ægteskab (familie 395, Henning 960 ⚭
--      Dorothea von Lehsten). Bogen siger det om den ældre Henning (1849): »var efter en Anetavle gift m. Ilsabe von
--      Axekow af Blangow og Varenholz« (s. 507-508). Noten flyttes til deres ægteskab, familie 752.
-- Ét ændringssæt pr. emne (summary »587-runde1: …«), fortrydeligt med red_fortryd_change_set.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'R587_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE '587-runde1:%' ) THEN
    RAISE EXCEPTION 'R587_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

-- Snapshots til slutkontrol og fortryd-test.
CREATE TEMP TABLE r587_saet (nr int PRIMARY KEY, cs bigint NOT NULL UNIQUE, hvad text NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE r587_foer ON COMMIT DROP AS
  SELECT 'relation' AS tabel, r.id::text AS id, to_jsonb(r) AS row FROM public.relation r WHERE r.id IN (2586, 2576, 2577, 2401, 1082)
  UNION ALL SELECT 'estate', e.id::text, to_jsonb(e) FROM public.estate e WHERE e.id IN (360, 167, 284, 230)
  UNION ALL SELECT 'fact', f.id::text, to_jsonb(f) FROM public.fact f WHERE f.id IN (11077, 11079)
  UNION ALL SELECT 'assertion', a.id::text, to_jsonb(a) FROM public.assertion a
             WHERE (a.target_type = 'fact' AND a.target_id IN (11077, 11079)) OR (a.target_type = 'relation' AND a.target_id IN (2586, 2576))
  UNION ALL SELECT 'citation', ci.id::text, to_jsonb(ci) FROM public.citation ci JOIN public.assertion a ON a.id = ci.assertion_id
             WHERE (a.target_type = 'fact' AND a.target_id IN (11077, 11079)) OR (a.target_type = 'relation' AND a.target_id IN (2586, 2576))
  UNION ALL SELECT 'conclusion', c.id::text, to_jsonb(c) FROM public.conclusion c
             WHERE (c.target_type = 'fact' AND c.target_id IN (11077, 11079)) OR (c.target_type = 'relation' AND c.target_id IN (2586, 2576))
  UNION ALL SELECT 'note', n.id::text, to_jsonb(n) FROM public.note n WHERE n.id = 1454
  UNION ALL SELECT 'person', pe.id::text, to_jsonb(pe) FROM public.person pe WHERE pe.id IN (1013, 1014, 924, 1183, 1198, 988, 1479, 960, 1849);

-- Forudsætninger: præcis som målt 2/12 (read-only MCP).
DO $i$
DECLARE v_n int;
BEGIN
  -- 1. Kain: én relation (2586, Conrad 1198, ejer, 1690), ingen andre koblinger; Kalø findes og er ikke sammenlagt.
  IF (SELECT count(*) FROM public.relation r WHERE (r.objekt_type = 'estate' AND r.objekt_id = 360) OR (r.subjekt_type = 'estate' AND r.subjekt_id = 360)) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id = 2586 AND r.subjekt_type = 'person' AND r.subjekt_id = 1198
                     AND r.objekt_type = 'estate' AND r.objekt_id = 360 AND r.rolle = 'ejer')
     OR NOT EXISTS (SELECT 1 FROM public.estate e WHERE e.id = 360 AND e.navn = 'Kain' AND e.slags IS NULL)
     OR NOT EXISTS (SELECT 1 FROM public.estate e WHERE e.id = 167 AND e.navn = 'Kalø' AND e.slags IS DISTINCT FROM 'ikke_gods')
     OR EXISTS (SELECT 1 FROM public.relation r WHERE r.rolle = 'sammenlagt_i' AND r.subjekt_type = 'estate' AND r.subjekt_id IN (360, 167))
     OR EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'person' AND r.subjekt_id = 1198 AND r.objekt_type = 'estate' AND r.objekt_id = 167)
     OR position('Kalø (1690)' IN (SELECT string_agg(n.tekst, ' ') FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = 1198 AND n.source_id = 3)) = 0 THEN
    RAISE EXCEPTION 'R587_FORUDSAETNING: Kain/Kalø står ikke som planen — intet skrevet';
  END IF;
  -- 2. »o.s.v.« og skænkningssætningen: hver én ejer-relation, art ukendt, ikke sammenlagt.
  SELECT count(*) INTO v_n FROM public.estate e
   WHERE ((e.id = 284 AND e.navn = 'o.s.v.') OR (e.id = 230 AND e.navn LIKE 'Skænkede o. 1240-45 %bortgivet, ikke i eje.'))
     AND e.slags IS NULL
     AND (SELECT count(*) FROM public.relation r WHERE r.objekt_type = 'estate' AND r.objekt_id = e.id) = 1
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = e.id);
  IF v_n <> 2 OR NOT EXISTS (SELECT 1 FROM public.relation WHERE id = 1082 AND subjekt_id = 1014 AND objekt_id = 284)
     OR NOT EXISTS (SELECT 1 FROM public.relation WHERE id = 2401 AND subjekt_id = 924 AND objekt_id = 230) THEN
    RAISE EXCEPTION 'R587_FORUDSAETNING: estate 284/230 står ikke som planen — intet skrevet';
  END IF;
  -- 3. Kaltenhof to gange på 1183: 2576 uden periode, én importeret påstand uden citattekst; 2577 bliver.
  IF NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id = 2576 AND r.subjekt_type = 'person' AND r.subjekt_id = 1183
                  AND r.objekt_type = 'estate' AND r.objekt_id = 157 AND r.rolle = 'ejer' AND r.periode_raw IS NULL)
     OR NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id = 2577 AND r.subjekt_id = 1183 AND r.objekt_id = 157 AND r.rolle = 'ejer')
     OR (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = 2576) <> 1
     OR (SELECT count(*) FROM public.citation ci JOIN public.assertion a ON a.id = ci.assertion_id
          WHERE a.target_type = 'relation' AND a.target_id = 2576 AND ci.citat_tekst IS NULL AND ci.source_id = 3) <> 1
     OR EXISTS (SELECT 1 FROM public.note WHERE target_type = 'relation' AND target_id = 2576)
     OR EXISTS (SELECT 1 FROM public.haendelse WHERE relation_id = 2576)
     OR EXISTS (SELECT 1 FROM private.interpretation_promotion pr JOIN public.assertion a ON pr.target_type = 'assertion' AND pr.target_id = a.id
                 WHERE a.target_type = 'relation' AND a.target_id = 2576) THEN
    RAISE EXCEPTION 'R587_FORUDSAETNING: Kaltenhof-dubletten (2576) står ikke som planen — intet skrevet';
  END IF;
  -- 4. Familie 398: vielse 11079 »nævnes 1456« og Peters fødsel 11077 »1456«, hver med én påstand/citation/konklusion.
  SELECT count(*) INTO v_n FROM (VALUES (11079::bigint, 'family', 398::bigint, 'vielse', 13511::bigint, 'nævnes 1456'),
                                        (11077, 'person', 1479, 'fødsel', 13509, '1456')) p(fid, st, sid, ft, aid, raw)
    JOIN public.fact f ON f.id = p.fid AND f.subjekt_type = p.st AND f.subjekt_id = p.sid AND f.faktatype = p.ft
    JOIN public.assertion a ON a.id = p.aid AND a.target_type = 'fact' AND a.target_id = p.fid AND a.date_raw = p.raw AND a.uforanderlig IS TRUE
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = p.fid AND c.valgt_assertion_id = p.aid AND c.status = 'afklaret'
   WHERE (SELECT count(*) FROM public.assertion o WHERE o.target_type = 'fact' AND o.target_id = p.fid) = 1
     AND (SELECT count(*) FROM public.citation o WHERE o.assertion_id = p.aid AND o.source_id = 3) = 1
     AND (SELECT count(*) FROM public.citation o WHERE o.assertion_id = p.aid) = 1
     AND NOT EXISTS (SELECT 1 FROM public.note n WHERE n.target_type = 'fact' AND n.target_id = p.fid)
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE (r.subjekt_type = 'fact' AND r.subjekt_id = p.fid) OR (r.objekt_type = 'fact' AND r.objekt_id = p.fid))
     AND NOT EXISTS (SELECT 1 FROM public.haendelse h WHERE h.fact_id = p.fid)
     AND NOT EXISTS (SELECT 1 FROM public.story s WHERE s.fact_id = p.fid)
     AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion pr WHERE pr.target_type = 'assertion' AND pr.target_id = p.aid);
  IF v_n <> 2 OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id = 398 AND person_id = 988 AND rolle = 'partner')
     OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id = 398 AND person_id = 1479 AND rolle = 'partner')
     OR position('Peter von Ahlefeldt, der nævnes 1456' IN regexp_replace(
          (SELECT string_agg(n.tekst, ' ') FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = 988 AND n.source_id = 3), '\s+', ' ', 'g')) = 0 THEN
    RAISE EXCEPTION 'R587_FORUDSAETNING: familie 398 står ikke som planen — intet skrevet';
  END IF;
  -- 5. Note 1454 på 395; 752 = Henning 1849 ⚭ Ilsabe 1477, uden noter; bogens sætning står i 1849's tekst.
  IF NOT EXISTS (SELECT 1 FROM public.note WHERE id = 1454 AND target_type = 'family' AND target_id = 395
                  AND indhold = 'gift efter en Anetavle (kilde-usikker)')
     OR (SELECT count(*) FROM public.family_member WHERE family_id = 752) <> 2
     OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id = 752 AND person_id = 1849 AND rolle = 'partner')
     OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id = 752 AND person_id = 1477 AND rolle = 'partner')
     OR EXISTS (SELECT 1 FROM public.note WHERE target_type = 'family' AND target_id = 752)
     OR position('efter en Anetavle gift m. Ilsabe von Axekow' IN regexp_replace(
          (SELECT string_agg(n.tekst, ' ') FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = 1849 AND n.source_id = 3), '\s+', ' ', 'g')) = 0 THEN
    RAISE EXCEPTION 'R587_FORUDSAETNING: note 1454 / familie 752 står ikke som planen — intet skrevet';
  END IF;
  -- Port: kun afdøde, offentlige personer.
  SELECT count(*) INTO v_n FROM public.person pe
   WHERE pe.id IN (1013, 1014, 924, 1183, 1198, 988, 1479, 960, 1816, 1849, 1477) AND pe.levende IS FALSE AND pe.privat IS FALSE;
  IF v_n <> 11 THEN RAISE EXCEPTION 'R587_PORT: personerne er ikke alle afdøde og offentlige'; END IF;
END $i$;

-- Ét ændringssæt pr. emne.
DO $i$
DECLARE v_cs bigint; v_res jsonb;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: gods 360 »Kain« (fejllæsning) lagt sammen i 167 »Kalø« (Conrad 1198, 1690)', 'estate', 167);
  v_res := public.red_sammenlaeg_estate(360, 167);
  IF (v_res->>'flyttet_ejer')::int <> 1 THEN RAISE EXCEPTION 'R587_KAIN: %', v_res; END IF;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: Kain'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (1, v_cs, 'Conrad 1198: Kain → Kalø');

  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: gods 284 »o.s.v.« markeret »ikke et gods« (Bertram 1014)', 'estate', 284);
  PERFORM public.red_saet_estate(284, 'o.s.v.', 'ikke_gods');
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: 284'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (2, v_cs, 'Bertram 1014: »o.s.v.« ikke et gods');

  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: gods 230 (skænkningssætning, »bortgivet, ikke i eje«) markeret »ikke et gods« (Gotskalk 924)', 'estate', 230);
  PERFORM public.red_saet_estate(230, (SELECT navn FROM public.estate WHERE id = 230), 'ikke_gods');
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: 230'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (3, v_cs, 'Gotskalk 924: skænkningssætning ikke et gods');

  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: Kaltenhof-dublet (relation 2576, uden periode) fjernet; 2577 »til 1780« bliver', 'person', 1183);
  PERFORM public.red_slet_relation(2576);
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: 2576'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (4, v_cs, 'Heinrich 1183: dobbelt Kaltenhof fjernet');

  -- Familie 398 og Peter 1479: konklusionen trækkes tilbage (red_tilbagetraek_fakta); påstanden bevares (invariant 1).
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: vielse »nævnes 1456« trukket tilbage på familie 398 (omtaleår, ikke vielse)', 'family', 398);
  PERFORM public.red_tilbagetraek_fakta(11079);
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: 11079'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (5, v_cs, 'Familie 398: vielse »nævnes 1456« trukket tilbage');

  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: fødsel »1456« trukket tilbage på Peter von Ahlefeldt 1479 (omtaleår, ikke fødsel)', 'person', 1479);
  PERFORM public.red_tilbagetraek_fakta(11077);
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: 11077'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (6, v_cs, 'Peter 1479: fødsel »1456« trukket tilbage');

  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('587-runde1', '587-runde1: note 1454 »gift efter en Anetavle« flyttet fra familie 395 (Henning 960) til 752 (Henning 1849 ⚭ Ilsabe von Axekow)', 'family', 752);
  UPDATE public.note SET target_id = 752 WHERE id = 1454 AND target_type = 'family' AND target_id = 395;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN RAISE EXCEPTION 'R587_SAET: 1454'; END IF;
  INSERT INTO pg_temp.r587_saet VALUES (7, v_cs, 'Note 1454: familie 395 → 752');
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol.
DO $i$
DECLARE v_n int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.relation WHERE id = 2586 AND objekt_type = 'estate' AND objekt_id = 167 AND subjekt_id = 1198)
     OR NOT EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type = 'estate' AND subjekt_id = 360 AND objekt_type = 'estate' AND objekt_id = 167 AND rolle = 'sammenlagt_i')
     OR (SELECT count(*) FROM public.citation ci JOIN public.assertion a ON a.id = ci.assertion_id
          WHERE a.target_type = 'relation' AND a.target_id = 2586 AND ci.citat_tekst = 'Kain (1690)') <> 2 THEN
    RAISE EXCEPTION 'R587_KONTROL: Kain er ikke lagt sammen i Kalø som planlagt';
  END IF;
  SELECT count(*) INTO v_n FROM public.estate WHERE id IN (284, 230) AND slags = 'ikke_gods';
  IF v_n <> 2 OR NOT EXISTS (SELECT 1 FROM public.relation WHERE id = 1082) OR NOT EXISTS (SELECT 1 FROM public.relation WHERE id = 2401) THEN
    RAISE EXCEPTION 'R587_KONTROL: 284/230 er ikke markeret, eller en relation er forsvundet';
  END IF;
  IF EXISTS (SELECT 1 FROM public.relation WHERE id = 2576) OR EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = 2576)
     OR NOT EXISTS (SELECT 1 FROM public.relation WHERE id = 2577) THEN
    RAISE EXCEPTION 'R587_KONTROL: Kaltenhof står ikke præcis én gang';
  END IF;
  IF (SELECT count(*) FROM public.fact WHERE id IN (11077, 11079)) <> 2
     OR (SELECT count(*) FROM public.assertion WHERE id IN (13509, 13511)) <> 2
     OR (SELECT count(*) FROM public.conclusion WHERE target_type = 'fact' AND target_id IN (11077, 11079) AND status = 'tilbagetrukket') <> 2
     OR (SELECT visning_foedt FROM public.person WHERE id = 1479) IS NOT NULL
     OR (SELECT visning_doed FROM public.person WHERE id = 1479) IS DISTINCT FROM (SELECT row->>'visning_doed' FROM pg_temp.r587_foer WHERE tabel = 'person' AND id = '1479')
     OR (SELECT count(*) FROM public.family_member WHERE family_id = 398) <> 2 THEN
    RAISE EXCEPTION 'R587_KONTROL: familie 398 / Peter 1479 ikke som planlagt';
  END IF;
  -- Læseren selv (anon-RPC'en bag personsiden): Peters fødsel og familie 398's vielse vises ikke længere.
  IF EXISTS (SELECT 1 FROM public.public_person_facts(ARRAY[1479, 988]::bigint[]) x WHERE x.fact_id IN (11077, 11079)) THEN
    RAISE EXCEPTION 'R587_KONTROL: læseren viser stadig 1456-fakta';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.note WHERE id = 1454 AND target_type = 'family' AND target_id = 752)
     OR (SELECT array_agg(id ORDER BY id) FROM public.note WHERE target_type = 'family' AND target_id = 395) IS DISTINCT FROM ARRAY[1557]::bigint[] THEN
    RAISE EXCEPTION 'R587_KONTROL: note 1454 står ikke på familie 752';
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.r587_saet;
  IF v_n <> 7 THEN RAISE EXCEPTION 'R587_KONTROL: % ændringssæt, forventet 7', v_n; END IF;
END $i$;
SELECT s.nr, s.cs AS aendringssaet, s.hvad FROM pg_temp.r587_saet s ORDER BY s.nr;
