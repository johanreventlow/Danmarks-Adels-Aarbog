-- #536 (3/12): seks 1939-kvinder, som bogen nævner som døtre, får deres forældrefamilie med bogen som kilde, og
-- Magdalenes mand får sit navn fra bogen (OCR »Hoick« → »Holck«). Beslutning: docs/decisions.md 2026-12-03 (#536).
--   Vej pr. datter: red_tilfoej_foraeldre_paastand (kilde 3 = DAA 1939, PDF-siden hvor bogens linje står, bogens
--   ordlyd som citat) og red_vaelg_foraeldre, som vælger påstanden og lægger barnet i familien (red_tilfoej_barn).
--   Påstanden er kildebunden som søskendenes; der skrives ingen »(kilde mangler)«-påstand.
--   1828: red_ret_ocr_paastand på navnepåstand 14787 (intet importanker, så ikke red_ret_ocr_felt). Den gamle
--   stavning står i paastand_korrektion (grund 'ocr') og change_event.
-- Ét ændringssæt pr. person (summary »536: …«), fortrydeligt med red_fortryd_change_set. Flytningerne af børn ud af
-- familier med kun faderen er ikke med (#609). Efter en rigtig --fortryd står de oprindelige »536:«-sæt stadig, så
-- R536_ALLEREDE spærrer en genkørsel; den kræver et nyt summary-præfiks.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'R536_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE '536:%') THEN
    RAISE EXCEPTION 'R536_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

-- Planen: datter → forældrefamilie (to parter, målt i prod 3/12), PDF-side og bogens ordlyd.
CREATE TEMP TABLE r536_plan (nr int PRIMARY KEY, barn bigint NOT NULL UNIQUE, navn text NOT NULL, fam bigint NOT NULL,
  far bigint NOT NULL, mor bigint NOT NULL, side text NOT NULL, citat text NOT NULL) ON COMMIT DROP;
INSERT INTO r536_plan VALUES
  (1, 1797, 'Anna', 672, 1437, 1740, '593',
   'Hr. Henrik Jensen … gift m. Ingeborg … Børn: Andet Slægtled. … 3. Anna; g. m. Niels Thomsen (Lange) til Lydom.'),
  (2, 1798, 'Kirsten', 682, 1443, 1747, '595',
   'Knud Joachimsens Børn med Margrethe Urne: … 4. Kirsten til Brolykke (Bjerre H.); g. m. Høvedsmand paa Annisse Tønne Palnesen (Viffert).'),
  (3, 1799, 'Margrethe', 682, 1443, 1747, '595',
   'Knud Joachimsens Børn med Margrethe Urne: … 6. Margrethe, g. m. Folmer Knob.'),
  (4, 1800, 'Mette', 687, 1448, 1752, '596',
   'Jakob Knudsens Børn … af andet Ægteskab m. Elsebe Ulfeld: 3. Mette † som Fæstemø.'),
  (5, 1801, 'Magdalene', 692, 1453, 1756, '596',
   'Anders Jakobsens Børn med Sidsel Nielsdatter (Lange): … 8. Magdalene til Søbo, levede 1602; g. 1546 m. øverste Sekretær i Kancelliet Henrik Holck til Rønhave …'),
  (6, 947, 'Hedevig Maria', 385, 946, 1467, '598',
   'Gift 16 Febr. 1669 i Slesvig (St. Michaels K.) m. Anna Margarethe von der Lieth (F.: kgl. Forvalter Gert v. d. L.). Datter: Hedevig Maria, f. 1671 i Glückstadt …');

-- Snapshots til slutkontrol og fortryd-test.
CREATE TEMP TABLE r536_saet (nr int PRIMARY KEY, cs bigint NOT NULL UNIQUE, hvad text NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE r536_foer ON COMMIT DROP AS
  -- person uden visning_*: cachen genberegnes ved fortrydelse (invariant 4), så den sammenlignes ikke byte for byte.
  SELECT 'person' AS tabel, pe.id::text AS id,
         (SELECT jsonb_object_agg(k, v) FROM jsonb_each(to_jsonb(pe)) e(k, v) WHERE k NOT LIKE 'visning\_%') AS row
    FROM public.person pe
   WHERE pe.id IN (SELECT barn FROM r536_plan UNION SELECT far FROM r536_plan UNION SELECT mor FROM r536_plan UNION SELECT 1828)
  UNION ALL SELECT 'family_member', fm.family_id || ':' || fm.person_id || ':' || fm.rolle, to_jsonb(fm) FROM public.family_member fm
   WHERE fm.family_id IN (SELECT fam FROM r536_plan) OR fm.person_id IN (SELECT barn FROM r536_plan)
  UNION ALL SELECT 'assertion', a.id::text, to_jsonb(a) FROM public.assertion a WHERE a.id = 14787
  UNION ALL SELECT 'citation', ci.id::text, to_jsonb(ci) FROM public.citation ci WHERE ci.assertion_id = 14787
  UNION ALL SELECT 'conclusion', c.id::text, to_jsonb(c) FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = 12091;

-- Forudsætninger: præcis som målt 3/12 (read-only MCP).
DO $i$
DECLARE v_n int;
BEGIN
  -- Døtrene: afdøde, offentlige, rigtigt navn, ingen barn-række, intet forældrefamilie-/forældre_ukendt-fakta.
  SELECT count(*) INTO v_n FROM r536_plan p JOIN public.person pe ON pe.id = p.barn
   WHERE pe.levende IS FALSE AND pe.privat IS FALSE AND pe.visning_navn = p.navn
     AND NOT EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.rolle <> 'partner')
     AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.subjekt_type = 'person' AND f.subjekt_id = p.barn
                      AND f.faktatype IN ('forældrefamilie', 'forældre_ukendt'));
  IF v_n <> 6 THEN RAISE EXCEPTION 'R536_FORUDSAETNING: % af 6 døtre står som planen — intet skrevet', v_n; END IF;
  -- Forældrefamilierne: præcis de to parter (far, mor), begge afdøde og offentlige; datteren er ikke part i den.
  SELECT count(*) INTO v_n FROM r536_plan p
   WHERE (SELECT array_agg(fm.person_id ORDER BY fm.person_id) FROM public.family_member fm
           WHERE fm.family_id = p.fam AND fm.rolle = 'partner') = (SELECT array_agg(x ORDER BY x) FROM unnest(ARRAY[p.far, p.mor]) x)
     AND (SELECT count(*) FROM public.person pe WHERE pe.id IN (p.far, p.mor) AND pe.levende IS FALSE AND pe.privat IS FALSE) = 2;
  IF v_n <> 6 THEN RAISE EXCEPTION 'R536_FORUDSAETNING: % af 6 forældrefamilier står som planen — intet skrevet', v_n; END IF;
  -- Holck: navnepåstand 14787 på fakta 12091, valgt og afklaret, kun kilde 3, ingen tidligere korrektion.
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
                  JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
                  WHERE a.id = 14787 AND f.id = 12091 AND f.subjekt_type = 'person' AND f.subjekt_id = 1828
                    AND f.faktatype = 'navn' AND a.vaerdi_tekst = 'Henrik Hoick' AND a.date_raw IS NULL
                    AND a.uforanderlig IS TRUE AND c.valgt_assertion_id = 14787 AND c.status = 'afklaret')
     OR (SELECT array_agg(DISTINCT ci.source_id) FROM public.citation ci WHERE ci.assertion_id = 14787) IS DISTINCT FROM ARRAY[3]::bigint[]
     OR EXISTS (SELECT 1 FROM public.citation ci WHERE ci.assertion_id = 14787 AND ci.source_id IS NULL)
     OR EXISTS (SELECT 1 FROM public.paastand_korrektion k WHERE k.assertion_id = 14787)
     OR NOT EXISTS (SELECT 1 FROM public.person pe WHERE pe.id = 1828 AND pe.visning_navn = 'Henrik Hoick'
                     AND pe.levende IS FALSE AND pe.privat IS FALSE)
     OR NOT EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.family_id = 747 AND fm.person_id = 1828 AND fm.rolle = 'partner') THEN
    RAISE EXCEPTION 'R536_FORUDSAETNING: Henrik Hoick (1828, påstand 14787) står ikke som planen — intet skrevet';
  END IF;
END $i$;

-- Ét ændringssæt pr. person.
DO $i$
DECLARE v_p record; v_cs bigint; v_res jsonb; v_aid bigint;
BEGIN
  FOR v_p IN SELECT * FROM r536_plan ORDER BY nr LOOP
    PERFORM set_config('app.change_set_id', '', true);
    v_cs := public.begin_change_set('536-barn-kobling',
      format('536: %s (%s) koblet som barn i familie %s (DAA 1939, PDF-side %s)', v_p.navn, v_p.barn, v_p.fam, v_p.side),
      'person', v_p.barn);
    v_res := public.red_tilfoej_foraeldre_paastand(v_p.barn, v_p.fam, 3, v_p.side, v_p.citat, NULL);
    IF (v_res->>'konflikt')::boolean IS DISTINCT FROM false OR v_res ? 'idempotent' THEN
      RAISE EXCEPTION 'R536_PAASTAND: % gav %', v_p.barn, v_res;
    END IF;
    v_aid := (v_res->>'assertion_id')::bigint;
    PERFORM public.red_vaelg_foraeldre(v_aid, NULL);
    IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
      RAISE EXCEPTION 'R536_SAET: %', v_p.barn;
    END IF;
    INSERT INTO pg_temp.r536_saet VALUES (v_p.nr, v_cs, format('%s %s → familie %s', v_p.navn, v_p.barn, v_p.fam));
  END LOOP;

  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('536-ocr-holck',
    '536: navnet »Henrik Hoick« (1828, påstand 14787) rettet til bogens »Henrik Holck« (OCR, DAA 1939, PDF-side 596)',
    'person', 1828);
  v_res := public.red_ret_ocr_paastand(14787,
    jsonb_build_object('fact_id', 12091, 'faktatype', 'navn', 'vaerdi_tekst', 'Henrik Hoick', 'date_raw', NULL,
                       'valgt_assertion_id', 14787, 'citation_sources', jsonb_build_array(3)),
    jsonb_build_object('vaerdi_tekst', 'Henrik Holck'));
  IF (v_res->>'change_set_id')::bigint IS DISTINCT FROM v_cs OR current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'R536_SAET: Holck %', v_res;
  END IF;
  INSERT INTO pg_temp.r536_saet VALUES (7, v_cs, 'Henrik 1828: Hoick → Holck');
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol.
DO $i$
DECLARE v_n int;
BEGIN
  -- Hver datter: præcis én barn-række, i den planlagte familie, uden konfidens (som søstrene).
  SELECT count(*) INTO v_n FROM r536_plan p
   WHERE (SELECT count(*) FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.rolle <> 'partner') = 1
     AND EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.family_id = p.fam
                  AND fm.rolle = 'barn' AND fm.konfidens IS NULL);
  IF v_n <> 6 THEN RAISE EXCEPTION 'R536_KONTROL: % af 6 døtre har barn-rækken', v_n; END IF;
  -- Forældrefamilie-slottet: én påstand, valgt og afklaret, kildebunden (kilde 3, planens side og citat, primær).
  SELECT count(*) INTO v_n FROM r536_plan p
    JOIN public.fact f ON f.subjekt_type = 'person' AND f.subjekt_id = p.barn AND f.faktatype = 'forældrefamilie'
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
    JOIN public.assertion a ON a.id = c.valgt_assertion_id AND a.objekt_type = 'family' AND a.objekt_id = p.fam
    JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id = 3 AND ci.side = p.side
                           AND ci.citat_tekst = p.citat AND ci.kvalitet = 'primær'
   WHERE (SELECT count(*) FROM public.assertion o WHERE o.target_type = 'fact' AND o.target_id = f.id) = 1
     AND (SELECT count(*) FROM public.citation o WHERE o.assertion_id = a.id) = 1
     AND (SELECT count(*) FROM public.fact o WHERE o.subjekt_type = 'person' AND o.subjekt_id = p.barn AND o.faktatype = 'forældrefamilie') = 1;
  IF v_n <> 6 THEN RAISE EXCEPTION 'R536_KONTROL: % af 6 forældre-påstande er kildebundne som planlagt', v_n; END IF;
  -- Forældrefamiliernes øvrige rækker er urørte (kun de nye barn-rækker er kommet til).
  SELECT count(*) INTO v_n FROM pg_temp.r536_foer x
   WHERE x.tabel = 'family_member' AND NOT EXISTS (SELECT 1 FROM public.family_member fm
           WHERE fm.family_id || ':' || fm.person_id || ':' || fm.rolle = x.id AND to_jsonb(fm) = x.row);
  IF v_n <> 0 THEN RAISE EXCEPTION 'R536_KONTROL: % eksisterende familie-rækker ændret', v_n; END IF;
  -- Holck: påstanden og visningsnavnet følger bogen; journalen har den gamle stavning.
  IF NOT EXISTS (SELECT 1 FROM public.assertion WHERE id = 14787 AND vaerdi_tekst = 'Henrik Holck')
     OR NOT EXISTS (SELECT 1 FROM public.person WHERE id = 1828 AND visning_navn = 'Henrik Holck')
     OR NOT EXISTS (SELECT 1 FROM public.paastand_korrektion k WHERE k.assertion_id = 14787 AND k.grund = 'ocr'
                     AND k.foer->>'vaerdi_tekst' = 'Henrik Hoick' AND k.efter->>'vaerdi_tekst' = 'Henrik Holck') THEN
    RAISE EXCEPTION 'R536_KONTROL: Holck-rettelsen står ikke som planlagt';
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.r536_saet;
  IF v_n <> 7 THEN RAISE EXCEPTION 'R536_KONTROL: % ændringssæt, forventet 7', v_n; END IF;
END $i$;

-- Læseren som anon: barn-rækkerne er synlige, og Holck vises med bogens navn.
SELECT set_config('request.jwt.claim.sub', '', true) = '' AS anon_claim;
SET LOCAL ROLE anon;
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n
    FROM (VALUES (1797::bigint, 672::bigint), (1798, 682), (1799, 682), (1800, 687), (1801, 692), (947, 385)) p(barn, fam)
   WHERE EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.family_id = p.fam AND fm.rolle = 'barn');
  IF v_n <> 6 THEN RAISE EXCEPTION 'R536_ANON: anon ser % af 6 barn-rækker', v_n; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id = 1828 AND visning_navn = 'Henrik Holck') THEN
    RAISE EXCEPTION 'R536_ANON: anon ser ikke »Henrik Holck«';
  END IF;
END $i$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer_igen;

SELECT s.nr, s.cs AS aendringssaet, s.hvad FROM pg_temp.r536_saet s ORDER BY s.nr;
