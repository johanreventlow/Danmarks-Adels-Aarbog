-- KØRT i prod 2026-12-20 (ændringssæt 9789-9798). Ti rettelser fra dataauditten 2026-12-20 (docs/reviews/2026-12-20-dataaudit.md).
-- Køres kun gennem tools/dataaudit/rettelser/ti-rettelser.zsh (--backup | --proeve | --jeg-mener-det | --fortryd).
--   1  321   datter f. 1859: fra faderens første ægteskab (familie 211) til det andet (212), som begge bøger siger
--   2  679   Claus Jørgen Schnell: dødsår 1783 (DAA 1939) vælges; 2018-20's trykte 1738 bevares som ikke-valgt påstand
--   3  731   Cai von Rantzau: de to grupper 731 og 753 bliver én person
--   4  1132  Cai: dødssted »Bedstemoderen i Kiel« bliver Kiel
--   5  1045  Mette: begravelse 11. april 1661 trækkes tilbage (ægtefællens)
--   6  108   Benedicte: død ca. 1620 trækkes tilbage (ægtefællens); hændelse 443 skjules i feedet
--   7  108   Benedicte: »levede 1564« trækkes tilbage (ægtefællens)
--   8  116   Cai: bisættelse i Neustadt Kirke trækkes tilbage (ægtefællens)
--   9  1035  Joachim, familie 437: »vielse 1511« trækkes tilbage (året for livgedinget)
--  10  955   godset »Quais« hedder »Quals« (estate 256 og dets sted 1237)
-- Kun red_*-skriverne; importerede faktapåstande ændres ikke. Rettelse 3 sletter kobling 2702 med dens påstand 14800 og opretter den igen mod 731. Ét ændringssæt pr. rettelse, summary »dataaudit-20261220: …«.
-- Filen åbner transaktionen, men afslutter den ikke: wrapperen tilføjer ROLLBACK (prøve) eller COMMIT.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'DA10_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.summary LIKE 'dataaudit-20261220:%'
                AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)) THEN
    RAISE EXCEPTION 'DA10_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

-- PLAN-START (den lokale test bygger sin syntetiske base af disse rækker)
CREATE TEMP TABLE da10_fakta (nr int PRIMARY KEY, fact_id bigint, aid bigint, subjekt_type text, subjekt_id bigint, faktatype text,
                              raa text, dmin date, dmax date, sted bigint, kilde bigint) ON COMMIT DROP;
INSERT INTO da10_fakta VALUES
  (1,  4019,  5008, 'person',  321, 'forældrefamilie', NULL,                        NULL,         NULL,         NULL, 1),
  (2,  2783,  3057, 'person',  679, 'død',             '† 9. marts 1738 s.st.',     '1738-03-09', '1738-03-09', 421,  1),
  (4,  9774, 12176, 'person', 1132, 'død',             '1643',                      '1643-01-01', '1643-12-31', 871,  3),
  (5,  9460, 11862, 'person', 1045, 'begravelse',      '11 Apr. 1661',              '1661-04-11', '1661-04-11', 38,   3),
  (6,   330,   330, 'person',  108, 'død',             '† ca. 1620',                '1620-01-01', '1620-12-31', NULL, 1),
  (7,   329,   329, 'person',  108, 'floruit',         'levede 1564',               '1564-01-01', '1564-12-31', NULL, 1),
  (8,   353,   353, 'person',  116, 'begravelse',      NULL,                        NULL,         NULL,         44,   1),
  (9, 11167, 13635, 'family',  437, 'vielse',          'forskrev hende Gram 1511',  '1511-01-01', '1511-12-31', NULL, 3);
-- PLAN-SLUT

-- Forventede versionerede rækkeændringer pr. ændringssæt (målt i den lokale øvelse; afvigelse i prod stopper kørslen).
CREATE TEMP TABLE da10_ventet (nr int PRIMARY KEY, aendringer text NOT NULL) ON COMMIT DROP;
INSERT INTO da10_ventet VALUES
  (1, 'assertion/INSERT=1 citation/INSERT=1 conclusion/UPDATE=2 family_member/DELETE=1 family_member/INSERT=1 family_member/UPDATE=2'),
  (2, 'assertion/INSERT=1 citation/INSERT=1 conclusion/UPDATE=1'),
  (3, 'assertion/DELETE=1 assertion/INSERT=2 conclusion/DELETE=1 conclusion/INSERT=2 relation/DELETE=1 relation/INSERT=2'),
  (4, 'fact/UPDATE=1'),
  (5, 'conclusion/UPDATE=1'),
  (6, 'conclusion/UPDATE=1 haendelse/UPDATE=1'),
  (7, 'conclusion/UPDATE=1'),
  (8, 'conclusion/UPDATE=1'),
  (9, 'conclusion/UPDATE=1'),
  (10, 'citation/UPDATE=1 estate/UPDATE=1 place/UPDATE=1 place_navneform/INSERT=1');

CREATE TEMP TABLE da10_saet (nr int PRIMARY KEY, cs bigint NOT NULL UNIQUE, hvad text NOT NULL) ON COMMIT DROP;

-- Alle rækker, kørslen kan røre. Bruges før kørslen, til slutkontrollen og til fortryd-testen. person.visning_* er en
-- afledt cache (invariant 4) og kontrolleres for sig.
CREATE FUNCTION pg_temp.da10_billede() RETURNS TABLE (tabel text, id text, raekke jsonb) LANGUAGE sql STABLE AS $$
  WITH rel AS (
    SELECT r.* FROM public.relation r WHERE (r.rolle IN ('samme_som', 'ikke_samme_som') AND r.subjekt_type = 'person'
       AND (r.subjekt_id IN (731, 753, 1577, 1599) OR r.objekt_id IN (731, 753, 1577, 1599))) OR r.id = 2421
  ), ass AS (
    SELECT a.* FROM public.assertion a WHERE (a.target_type = 'fact' AND a.target_id IN (SELECT fact_id FROM pg_temp.da10_fakta))
       OR (a.target_type = 'relation' AND a.target_id IN (SELECT rel.id FROM rel))
  )
  SELECT 'family_member', m.family_id || ':' || m.person_id || ':' || m.rolle, to_jsonb(m) FROM public.family_member m
   WHERE m.family_id IN (211, 212) OR (m.person_id = 321 AND m.rolle = 'barn')
  UNION ALL SELECT 'fact', f.id::text, to_jsonb(f) FROM public.fact f WHERE f.id IN (SELECT fact_id FROM pg_temp.da10_fakta)
  UNION ALL SELECT 'assertion', ass.id::text, to_jsonb(ass) FROM ass
  UNION ALL SELECT 'citation', c.id::text, to_jsonb(c) FROM public.citation c WHERE c.assertion_id IN (SELECT ass.id FROM ass)
  UNION ALL SELECT 'conclusion', c.id::text, to_jsonb(c) FROM public.conclusion c
             WHERE (c.target_type = 'fact' AND c.target_id IN (SELECT fact_id FROM pg_temp.da10_fakta))
                OR (c.target_type = 'relation' AND c.target_id IN (SELECT rel.id FROM rel))
  UNION ALL SELECT 'relation', rel.id::text, to_jsonb(rel) FROM rel
  UNION ALL SELECT 'haendelse', h.id::text, to_jsonb(h) FROM public.haendelse h WHERE h.id = 443
  UNION ALL SELECT 'estate', e.id::text, to_jsonb(e) FROM public.estate e WHERE e.id = 256
  UNION ALL SELECT 'place', p.id::text, to_jsonb(p) FROM public.place p WHERE p.id IN (5, 871, 1237)
  UNION ALL SELECT 'place_navneform', n.id::text, to_jsonb(n) FROM public.place_navneform n WHERE n.place_id IN (5, 871, 1237)
  UNION ALL SELECT 'fact_stedform', s.fact_id::text, to_jsonb(s) FROM public.fact_stedform s
             WHERE s.fact_id IN (SELECT fact_id FROM pg_temp.da10_fakta)
$$;
CREATE TEMP TABLE da10_foer ON COMMIT DROP AS SELECT * FROM pg_temp.da10_billede();

-- Forudsætninger: rækkerne står præcis som målt 2026-12-20. Enhver afvigelse stopper, før noget er skrevet.
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.da10_fakta p
    JOIN public.fact f ON f.id = p.fact_id AND f.subjekt_type = p.subjekt_type AND f.subjekt_id = p.subjekt_id
                      AND f.faktatype = p.faktatype AND f.sted_id IS NOT DISTINCT FROM p.sted
    JOIN public.assertion a ON a.id = p.aid AND a.target_type = 'fact' AND a.target_id = f.id AND a.date_raw IS NOT DISTINCT FROM p.raa
                           AND a.date_min IS NOT DISTINCT FROM p.dmin AND a.date_max IS NOT DISTINCT FROM p.dmax
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.valgt_assertion_id = a.id AND c.status = 'afklaret'
   WHERE (SELECT count(*) FROM public.assertion o WHERE o.target_type = 'fact' AND o.target_id = f.id) = 1
     AND (SELECT array_agg(ci.source_id) FROM public.citation ci WHERE ci.assertion_id = a.id) = ARRAY[p.kilde];
  IF v_n <> 8 THEN RAISE EXCEPTION 'DA10_FORUDSAETNING: % af 8 fakta står som planen — intet skrevet', v_n; END IF;

  IF (SELECT array_agg(m.family_id) FROM public.family_member m WHERE m.person_id = 321 AND m.rolle = 'barn') IS DISTINCT FROM ARRAY[211]::bigint[]
     OR (SELECT a.objekt_id FROM public.assertion a WHERE a.id = 5008 AND a.objekt_type = 'family') IS DISTINCT FROM 211
     OR (SELECT array_agg(m.person_id ORDER BY m.person_id) FROM public.family_member m WHERE m.family_id = 211 AND m.rolle = 'partner')
          IS DISTINCT FROM ARRAY[302, 762]::bigint[]
     OR (SELECT array_agg(m.person_id ORDER BY m.person_id) FROM public.family_member m WHERE m.family_id = 212 AND m.rolle = 'partner')
          IS DISTINCT FROM ARRAY[302, 763]::bigint[] THEN
    RAISE EXCEPTION 'DA10_FORUDSAETNING: familie 211/212 står ikke som planen — intet skrevet';
  END IF;
  IF (SELECT array_agg(r.id || ':' || r.subjekt_id || '>' || r.objekt_id || ':' || r.rolle ORDER BY r.id) FROM public.relation r
       WHERE r.rolle IN ('samme_som', 'ikke_samme_som') AND r.subjekt_type = 'person'
         AND (r.subjekt_id IN (731, 753, 1577, 1599) OR r.objekt_id IN (731, 753, 1577, 1599)))
       IS DISTINCT FROM ARRAY['2702:1599>753:samme_som', '2718:1577>731:samme_som'] THEN
    RAISE EXCEPTION 'DA10_FORUDSAETNING: samme_som for 731/753 står ikke som planen — intet skrevet';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = 5 AND navn = 'Kiel')
     OR NOT EXISTS (SELECT 1 FROM public.estate WHERE id = 256 AND navn = 'Quais' AND slags = 'gård' AND godssted_id = 1237)
     OR NOT EXISTS (SELECT 1 FROM public.place WHERE id = 1237 AND navn = 'Quais' AND type = 'gods' AND parent_id IS NULL)
     OR (SELECT array_agg(r.id) FROM public.relation r WHERE r.objekt_type = 'estate' AND r.objekt_id = 256) IS DISTINCT FROM ARRAY[2421]::bigint[]
     OR NOT EXISTS (SELECT 1 FROM public.haendelse WHERE id = 443 AND fact_id = 330 AND subjekt_id = 108 AND feed_status = 'kandidat') THEN
    RAISE EXCEPTION 'DA10_FORUDSAETNING: sted, gods eller hændelse står ikke som planen — intet skrevet';
  END IF;
  IF EXISTS (SELECT 1 FROM public.note WHERE target_type = 'fact' AND target_id IN (SELECT fact_id FROM pg_temp.da10_fakta))
     OR EXISTS (SELECT 1 FROM public.story WHERE fact_id IN (SELECT fact_id FROM pg_temp.da10_fakta)) THEN
    RAISE EXCEPTION 'DA10_FORUDSAETNING: en note eller historie er siden knyttet til et af fakta — intet skrevet';
  END IF;
  SELECT count(*) INTO v_n FROM public.person pe
   WHERE pe.id IN (321, 302, 762, 763, 679, 731, 753, 1577, 1599, 1132, 1045, 108, 116, 1035, 1514, 955)
     AND pe.levende IS FALSE AND pe.privat IS FALSE AND pe.staged IS FALSE;
  IF v_n <> 16 THEN RAISE EXCEPTION 'DA10_PORT: % af 16 personer er afdøde og offentlige — intet skrevet', v_n; END IF;
END $i$;

CREATE FUNCTION pg_temp.da10_start(p_nr int, p_type text, p_id bigint, p_hvad text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('dataaudit-20261220', 'dataaudit-20261220: ' || p_hvad, p_type, p_id);
  INSERT INTO pg_temp.da10_saet VALUES (p_nr, v_cs, p_hvad);
END $$;

DO $i$
DECLARE v_res jsonb; v_rel bigint;
BEGIN
  PERFORM pg_temp.da10_start(1, 'person', 321, 'person 321 flyttet fra familie 211 til 212 efter DAA 2018-20 nr. 30');
  v_res := public.red_tilfoej_foraeldre_paastand(321, 212, 1, NULL,
             'af andet ægteskab med Asta Georgine friherreinde von dem Bussche‑Ippenburg genannt von Kessel: 30. Datter – * 2. okt. 1859 på Jersbek, † lille.', NULL);
  IF (v_res->>'fact_id')::bigint IS DISTINCT FROM 4019 OR v_res ? 'idempotent' THEN RAISE EXCEPTION 'DA10_1: %', v_res; END IF;
  PERFORM public.red_vaelg_foraeldre((v_res->>'assertion_id')::bigint, NULL);
  PERFORM public.red_set_familie_konfidens(212, 321, 'barn', NULL);

  PERFORM pg_temp.da10_start(2, 'person', 679, 'person 679 død 1783 efter DAA 1939 (2018-20 trykker 1738, før begge vielser)');
  v_res := public.red_tilfoej_oplysning(2783, NULL, DATE '1783-03-09', DATE '1783-03-09', NULL, '9 Marts 1783',
             'f. 5 April 1702 i Christiania † 9 Marts 1783 smst.', 3, '37', true);  -- trykt side 37 = PDF-side 526
  PERFORM public.red_set_konklusion((v_res->>'assertion_id')::bigint);

  PERFORM pg_temp.da10_start(3, 'person', 731, 'person 753 er samme som 731 (bøgernes »se nr. 93« / »se nr. 63«)');
  -- 753 er selv mål for 1599, så den kobling fjernes først og oprettes igen mod 731 (trg_enforce_samme_som, G3/G4).
  PERFORM public.red_fjern_samme_som(2702);
  v_rel := public.red_samme_som(753, 731);
  v_rel := public.red_samme_som(1599, 731);

  PERFORM pg_temp.da10_start(4, 'person', 1132, 'person 1132 dødssted er Kiel (faktum 9774)');
  PERFORM public.red_flyt_fakta_sted(ARRAY[9774]::bigint[], 5);

  PERFORM pg_temp.da10_start(5, 'person', 1045, 'person 1045 begravelse 1661 er ægtefællens (faktum 9460)');
  PERFORM public.red_tilbagetraek_fakta(9460);

  PERFORM pg_temp.da10_start(6, 'person', 108, 'person 108 død ca. 1620 er ægtefællens (faktum 330, hændelse 443)');
  PERFORM public.red_tilbagetraek_fakta(330);
  PERFORM public.red_set_haendelse_status(443, 'skjult');

  PERFORM pg_temp.da10_start(7, 'person', 108, 'person 108 »levede 1564« er ægtefællens (faktum 329)');
  PERFORM public.red_tilbagetraek_fakta(329);

  PERFORM pg_temp.da10_start(8, 'person', 116, 'person 116 bisættelse i Neustadt er ægtefællens (faktum 353)');
  PERFORM public.red_tilbagetraek_fakta(353);

  PERFORM pg_temp.da10_start(9, 'person', 1035, 'familie 437: 1511 er livgedingets år, ikke vielsens (faktum 11167)');
  PERFORM public.red_tilbagetraek_fakta(11167);

  PERFORM pg_temp.da10_start(10, 'estate', 256, 'gods 256 og sted 1237 hedder Quals (trykket, DAA 1939 PDF-side 502)');
  PERFORM public.red_saet_estate(256, 'Quals', 'gård');
  PERFORM public.red_ret_sted(1237, 'Quals', 'gods', NULL);
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol: resultatet, antal rækkeændringer pr. ændringssæt, og at ingen eksisterende påstand er ændret.
DO $i$
DECLARE v_n int; v_afvig text;
BEGIN
  SELECT string_agg(format('%s: ventet %s, fik %s', s.nr, w.aendringer, e.faktisk), ' | ' ORDER BY s.nr) INTO v_afvig
    FROM pg_temp.da10_saet s JOIN pg_temp.da10_ventet w USING (nr)
    CROSS JOIN LATERAL (SELECT string_agg(x.tabel || '/' || x.op || '=' || x.n, ' ' ORDER BY x.tabel, x.op) AS faktisk
                          FROM (SELECT ce.tabel, ce.op, count(*) n FROM public.change_event ce WHERE ce.change_set_id = s.cs GROUP BY 1, 2) x) e
   WHERE e.faktisk IS DISTINCT FROM w.aendringer;
  IF v_afvig IS NOT NULL THEN RAISE EXCEPTION 'DA10_ANTAL: %', v_afvig; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.da10_saet;
  IF v_n <> 10 THEN RAISE EXCEPTION 'DA10_KONTROL: % ændringssæt, forventet 10', v_n; END IF;

  SELECT count(*) INTO v_n FROM pg_temp.da10_foer x WHERE x.tabel = 'assertion' AND x.raekke->>'target_type' = 'fact'
     AND x.raekke IS DISTINCT FROM (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id::text = x.id);
  IF v_n <> 0 THEN RAISE EXCEPTION 'DA10_KONTROL: % importerede påstande er ændret', v_n; END IF;

  IF (SELECT array_agg(m.family_id) FROM public.family_member m WHERE m.person_id = 321 AND m.rolle = 'barn') IS DISTINCT FROM ARRAY[212]::bigint[]
     OR (SELECT a.objekt_id FROM public.conclusion c JOIN public.assertion a ON a.id = c.valgt_assertion_id
          WHERE c.target_type = 'fact' AND c.target_id = 4019 AND c.status = 'afklaret') IS DISTINCT FROM 212 THEN
    RAISE EXCEPTION 'DA10_KONTROL: 321 står ikke i familie 212';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.conclusion c JOIN public.assertion a ON a.id = c.valgt_assertion_id
                   JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id = 3 AND ci.side = '526' AND ci.kvalitet = 'primær'
                  WHERE c.target_type = 'fact' AND c.target_id = 2783 AND c.status = 'afklaret' AND a.date_min = DATE '1783-03-09')
     OR (SELECT visning_doed FROM public.person WHERE id = 679) IS DISTINCT FROM '9 Marts 1783' THEN
    RAISE EXCEPTION 'DA10_KONTROL: 679 viser ikke 1783 med kilde DAA 1939';
  END IF;
  IF (SELECT array_agg(r.subjekt_id || '>' || r.objekt_id ORDER BY r.subjekt_id) FROM public.relation r
       WHERE r.rolle = 'samme_som' AND (r.subjekt_id IN (731, 753, 1577, 1599) OR r.objekt_id IN (731, 753, 1577, 1599)))
       IS DISTINCT FROM ARRAY['753>731', '1577>731', '1599>731'] THEN
    RAISE EXCEPTION 'DA10_KONTROL: gruppen 731/753/1577/1599 er ikke samlet';
  END IF;
  IF (SELECT sted_id FROM public.fact WHERE id = 9774) IS DISTINCT FROM 5 THEN RAISE EXCEPTION 'DA10_KONTROL: 9774 står ikke i Kiel'; END IF;
  SELECT count(*) INTO v_n FROM public.conclusion c
   WHERE c.target_type = 'fact' AND c.target_id IN (9460, 330, 329, 353, 11167) AND c.status = 'tilbagetrukket';
  IF v_n <> 5 THEN RAISE EXCEPTION 'DA10_KONTROL: % af 5 fakta er trukket tilbage', v_n; END IF;
  IF (SELECT feed_status FROM public.haendelse WHERE id = 443) IS DISTINCT FROM 'skjult'
     OR (SELECT visning_doed FROM public.person WHERE id = 108) IS NOT NULL
     OR (SELECT visning_floruit FROM public.person WHERE id = 1045) IS NOT DISTINCT FROM '1661' THEN
    RAISE EXCEPTION 'DA10_KONTROL: 108, 1045 eller hændelse 443 viser stadig ægtefællens data';
  END IF;
  IF (SELECT navn FROM public.estate WHERE id = 256) <> 'Quals' OR (SELECT navn FROM public.place WHERE id = 1237) <> 'Quals' THEN
    RAISE EXCEPTION 'DA10_KONTROL: godset hedder ikke Quals';
  END IF;
END $i$;

-- Som gæst (anon): rettelserne er synlige gennem RLS.
SELECT set_config('request.jwt.claim.sub', '', true) = '' AS anon_claim;
SET LOCAL ROLE anon;
DO $i$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.family_member WHERE person_id = 321 AND family_id = 212 AND rolle = 'barn')
     OR (SELECT visning_doed FROM public.person WHERE id = 679) IS DISTINCT FROM '9 Marts 1783'
     OR (SELECT visning_doed FROM public.person WHERE id = 108) IS NOT NULL THEN
    RAISE EXCEPTION 'DA10_ANON: gæsten ser ikke rettelserne';
  END IF;
END $i$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer_igen;

SELECT s.nr, s.cs AS aendringssaet, s.hvad FROM pg_temp.da10_saet s ORDER BY s.nr;
