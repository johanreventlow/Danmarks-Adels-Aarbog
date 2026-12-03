-- #609 (3/12): seks børn i 1939's fynske linje flyttes fra en familie med kun faderen til det ægteskab, bogen
-- nævner. Beslutning: docs/decisions.md 2026-12-03 (#609).
--   Årsag: load_daa.R parkerer bevidst børn på en union med kun forælderen, når forælderen har 2+ ægteskaber og
--   barnets ægteskabskontekst ikke kunne matches (ingen tavse fejl-links, review 11). Bogen siger her, hvilket
--   ægteskab børnene kommer fra (PDF-side 594-595).
--   Vej pr. barn: red_tilfoej_foraeldre_paastand (kilde 3, PDF-side, bogens ordlyd) giver en konflikt med
--   importens påstand (konklusion og barn-række bliver »omstridt«); red_vaelg_foraeldre vælger den nye påstand og
--   flytter barnet (red_flyt_barn); red_set_familie_konfidens sætter barn-rækkens konfidens tilbage til NULL som
--   før og som søskendenes (red_flyt_barn tager »omstridt« med fra den gamle række). Importens påstand bevares
--   som ikke-valgt (invariant 1), og der skrives ingen »(kilde mangler)«-påstand.
--   Ove Tagesens børn (734) bliver: bogen siger ikke, hvilket ægteskab de er fra. 732, 733 og 735 står tilbage med
--   kun faderen; læseren viser dem ikke, og importens påstande peger på dem (projektejeren 3/12: lad dem stå).
--   Børnerækkefølgen (1939's koordinater) er ikke med; den hører til #604.
-- Ét ændringssæt pr. barn (summary »609: …«), fortrydeligt med red_fortryd_change_set. Efter en rigtig --fortryd
-- står de oprindelige »609:«-sæt stadig, så R609_ALLEREDE spærrer en genkørsel; den kræver et nyt summary-præfiks.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'R609_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE '609:%') THEN
    RAISE EXCEPTION 'R609_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

-- Planen (målt i prod 3/12, read-only MCP): barn, fra-familie (kun faderen), til-familie (far + mor), importens
-- påstand på slottet, PDF-side og bogens ordlyd.
CREATE TEMP TABLE r609_plan (nr int PRIMARY KEY, barn bigint NOT NULL UNIQUE, navn text NOT NULL, fra bigint NOT NULL,
  til bigint NOT NULL, far bigint NOT NULL, mor bigint NOT NULL, fakta bigint NOT NULL UNIQUE, gammel bigint NOT NULL UNIQUE,
  side text NOT NULL, citat text NOT NULL) ON COMMIT DROP;
INSERT INTO r609_plan VALUES
  (1, 1441, 'Henrik Tagesen', 732, 673, 1439, 1741, 12023, 14701, '594',
   'Hr. Tage Henriksens Børn af første Ægteskab med Elsif Kerkendorp: 1. Henrik Tagesen til Bjørnholm (Sønder Dyrs H.) sammen med Broderen Ove …'),
  (2, 1442, 'Ove Tagesen', 732, 673, 1439, 1741, 12024, 14702, '594',
   'Hr. Tage Henriksens Børn af første Ægteskab med Elsif Kerkendorp: … 2. Ove Tagesen til Vingegaard (Sønder Dyrs H.) og Bjørnsholm …'),
  (3, 1443, 'Knud Joachimsen', 733, 676, 1440, 1743, 12027, 14705, '594',
   'Hr. Joachim Henriksens Børn af første Ægteskab med Alhed Moltke: 1. Knud Joachimsen til Søbo (1468) …'),
  (4, 1444, 'Ingeborg', 733, 677, 1440, 1744, 12028, 14706, '594',
   'Hr. Joachim Henriksens Børn … af andet Ægteskab med Cathrine Frille: 2. Ingeborg, fik 1487 med sin Ægtefælle Eskebjerg paa Livstid …'),
  (5, 1453, 'Anders Jakobsen', 735, 686, 1448, 1751, 12046, 14733, '595',
   'Jakob Knudsens Børn af første Ægteskab m. Anne Andersdatter (Flemming): 1. Anders Jakobsen til Søbo …'),
  (6, 1454, 'Agathe (Agnete)', 735, 686, 1448, 1751, 12047, 14734, '595',
   'Jakob Knudsens Børn af første Ægteskab m. Anne Andersdatter (Flemming): … 2. Agathe (Agnete) til Søbo † 27 Marts 1568 …');

-- Snapshots til slutkontrol og fortryd-test.
CREATE TEMP TABLE r609_saet (nr int PRIMARY KEY, cs bigint NOT NULL UNIQUE, hvad text NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE r609_foer ON COMMIT DROP AS
  -- person uden visning_*: cachen genberegnes ved fortrydelse (invariant 4), så den sammenlignes ikke byte for byte.
  SELECT 'person' AS tabel, pe.id::text AS id,
         (SELECT jsonb_object_agg(k, v) FROM jsonb_each(to_jsonb(pe)) e(k, v) WHERE k NOT LIKE 'visning\_%') AS row
    FROM public.person pe
   WHERE pe.id IN (SELECT barn FROM r609_plan UNION SELECT far FROM r609_plan UNION SELECT mor FROM r609_plan)
  UNION ALL SELECT 'family_member', fm.family_id || ':' || fm.person_id || ':' || fm.rolle, to_jsonb(fm) FROM public.family_member fm
   WHERE fm.family_id IN (SELECT fra FROM r609_plan UNION SELECT til FROM r609_plan UNION SELECT 734)
      OR fm.person_id IN (SELECT barn FROM r609_plan)
  UNION ALL SELECT 'fact', f.id::text, to_jsonb(f) FROM public.fact f WHERE f.id IN (SELECT fakta FROM r609_plan)
  UNION ALL SELECT 'assertion', a.id::text, to_jsonb(a) FROM public.assertion a
   WHERE a.target_type = 'fact' AND a.target_id IN (SELECT fakta FROM r609_plan)
  UNION ALL SELECT 'citation', ci.id::text, to_jsonb(ci) FROM public.citation ci
   WHERE ci.assertion_id IN (SELECT gammel FROM r609_plan)
  UNION ALL SELECT 'conclusion', c.id::text, to_jsonb(c) FROM public.conclusion c
   WHERE c.target_type = 'fact' AND c.target_id IN (SELECT fakta FROM r609_plan);

-- Forudsætninger: præcis som målt 3/12.
DO $i$
DECLARE v_n int;
BEGIN
  -- Børnene: afdøde, offentlige, rigtigt navn; præcis én ikke-partner-række: barn i fra-familien uden konfidens.
  SELECT count(*) INTO v_n FROM r609_plan p JOIN public.person pe ON pe.id = p.barn
   WHERE pe.levende IS FALSE AND pe.privat IS FALSE AND pe.visning_navn = p.navn
     AND (SELECT count(*) FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.rolle <> 'partner') = 1
     AND EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.family_id = p.fra
                  AND fm.rolle = 'barn' AND fm.konfidens IS NULL)
     AND NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.subjekt_type = 'person' AND f.subjekt_id = p.barn
                      AND f.faktatype = 'forældre_ukendt');
  IF v_n <> 6 THEN RAISE EXCEPTION 'R609_FORUDSAETNING: % af 6 børn står som planen — intet skrevet', v_n; END IF;
  -- Slottet: ét forældrefamilie-fakta med én påstand (importens, kilde 3, peger på fra), valgt og afklaret.
  SELECT count(*) INTO v_n FROM r609_plan p
    JOIN public.fact f ON f.id = p.fakta AND f.subjekt_type = 'person' AND f.subjekt_id = p.barn AND f.faktatype = 'forældrefamilie'
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret' AND c.valgt_assertion_id = p.gammel
    JOIN public.assertion a ON a.id = p.gammel AND a.objekt_type = 'family' AND a.objekt_id = p.fra AND a.uforanderlig IS TRUE
   WHERE (SELECT count(*) FROM public.assertion o WHERE o.target_type = 'fact' AND o.target_id = f.id) = 1
     AND (SELECT array_agg(ci.source_id) FROM public.citation ci WHERE ci.assertion_id = p.gammel) = ARRAY[3]::bigint[]
     AND (SELECT count(*) FROM public.fact o WHERE o.subjekt_type = 'person' AND o.subjekt_id = p.barn AND o.faktatype = 'forældrefamilie') = 1;
  IF v_n <> 6 THEN RAISE EXCEPTION 'R609_FORUDSAETNING: % af 6 forældrefamilie-slots står som planen — intet skrevet', v_n; END IF;
  -- Fra-familierne: kun faderen som part; til-familierne: præcis far og mor (afdøde, offentlige) og ingen børn.
  SELECT count(*) INTO v_n FROM (SELECT DISTINCT fra, til, far, mor FROM r609_plan) p
   WHERE (SELECT array_agg(fm.person_id) FROM public.family_member fm WHERE fm.family_id = p.fra AND fm.rolle = 'partner') = ARRAY[p.far]
     AND (SELECT array_agg(fm.person_id ORDER BY fm.person_id) FROM public.family_member fm
           WHERE fm.family_id = p.til AND fm.rolle = 'partner') = (SELECT array_agg(x ORDER BY x) FROM unnest(ARRAY[p.far, p.mor]) x)
     AND NOT EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.family_id = p.til AND fm.rolle <> 'partner')
     AND (SELECT count(*) FROM public.person pe WHERE pe.id IN (p.far, p.mor) AND pe.levende IS FALSE AND pe.privat IS FALSE) = 2;
  IF v_n <> 4 THEN RAISE EXCEPTION 'R609_FORUDSAETNING: % af 4 familiepar står som planen — intet skrevet', v_n; END IF;
  -- Fra-familierne rummer kun faderen og planens børn.
  SELECT count(*) INTO v_n FROM public.family_member fm
   WHERE fm.family_id IN (SELECT fra FROM r609_plan) AND fm.rolle <> 'partner'
     AND fm.person_id NOT IN (SELECT barn FROM r609_plan);
  IF v_n <> 0 THEN RAISE EXCEPTION 'R609_FORUDSAETNING: % uventede børn i fra-familierne — intet skrevet', v_n; END IF;
END $i$;

-- Ét ændringssæt pr. barn.
DO $i$
DECLARE v_p record; v_cs bigint; v_res jsonb; v_aid bigint;
BEGIN
  FOR v_p IN SELECT * FROM r609_plan ORDER BY nr LOOP
    PERFORM set_config('app.change_set_id', '', true);
    v_cs := public.begin_change_set('609-barn-flyt',
      format('609: %s (%s) flyttet fra familie %s til %s efter bogen (DAA 1939, PDF-side %s)', v_p.navn, v_p.barn, v_p.fra, v_p.til, v_p.side),
      'person', v_p.barn);
    v_res := public.red_tilfoej_foraeldre_paastand(v_p.barn, v_p.til, 3, v_p.side, v_p.citat, NULL);
    IF (v_res->>'konflikt')::boolean IS DISTINCT FROM true OR v_res ? 'idempotent'
       OR (v_res->>'fact_id')::bigint IS DISTINCT FROM v_p.fakta THEN
      RAISE EXCEPTION 'R609_PAASTAND: % gav %', v_p.barn, v_res;
    END IF;
    v_aid := (v_res->>'assertion_id')::bigint;
    PERFORM public.red_vaelg_foraeldre(v_aid, NULL);
    PERFORM public.red_set_familie_konfidens(v_p.til, v_p.barn, 'barn', NULL);
    IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
      RAISE EXCEPTION 'R609_SAET: %', v_p.barn;
    END IF;
    INSERT INTO pg_temp.r609_saet VALUES (v_p.nr, v_cs, format('%s %s: familie %s → %s', v_p.navn, v_p.barn, v_p.fra, v_p.til));
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol.
DO $i$
DECLARE v_n int;
BEGIN
  -- Hvert barn: præcis én ikke-partner-række, barn i til-familien, uden konfidens (som før og som søskende).
  SELECT count(*) INTO v_n FROM r609_plan p
   WHERE (SELECT count(*) FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.rolle <> 'partner') = 1
     AND EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.family_id = p.til
                  AND fm.rolle = 'barn' AND fm.konfidens IS NULL);
  IF v_n <> 6 THEN RAISE EXCEPTION 'R609_KONTROL: % af 6 børn står i til-familien', v_n; END IF;
  -- Slottet: to påstande (importens + den nye), den nye valgt og afklaret, kildebunden (kilde 3, side, citat, primær).
  SELECT count(*) INTO v_n FROM r609_plan p
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = p.fakta AND c.status = 'afklaret'
    JOIN public.assertion a ON a.id = c.valgt_assertion_id AND a.id <> p.gammel AND a.target_type = 'fact'
                           AND a.target_id = p.fakta AND a.objekt_type = 'family' AND a.objekt_id = p.til
    JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id = 3 AND ci.side = p.side
                           AND ci.citat_tekst = p.citat AND ci.kvalitet = 'primær'
   WHERE (SELECT count(*) FROM public.assertion o WHERE o.target_type = 'fact' AND o.target_id = p.fakta) = 2
     AND (SELECT count(*) FROM public.citation o WHERE o.assertion_id = a.id) = 1
     AND (SELECT count(*) FROM public.fact o WHERE o.subjekt_type = 'person' AND o.subjekt_id = p.barn AND o.faktatype = 'forældrefamilie') = 1;
  IF v_n <> 6 THEN RAISE EXCEPTION 'R609_KONTROL: % af 6 nye påstande er valgt og kildebundne som planlagt', v_n; END IF;
  -- Importens påstande og citater er urørte (invariant 1).
  SELECT count(*) INTO v_n FROM pg_temp.r609_foer x
   WHERE (x.tabel = 'assertion' AND x.row IS DISTINCT FROM (SELECT to_jsonb(a) FROM public.assertion a WHERE a.id::text = x.id))
      OR (x.tabel = 'citation' AND x.row IS DISTINCT FROM (SELECT to_jsonb(ci) FROM public.citation ci WHERE ci.id::text = x.id));
  IF v_n <> 0 THEN RAISE EXCEPTION 'R609_KONTROL: % af importens påstande/citater er ændret', v_n; END IF;
  -- Fra-familierne rummer kun faderen; 734 og alle partner-rækker er urørte.
  SELECT count(*) INTO v_n FROM public.family_member fm
   WHERE fm.family_id IN (SELECT fra FROM r609_plan) AND fm.rolle <> 'partner';
  IF v_n <> 0 THEN RAISE EXCEPTION 'R609_KONTROL: % børn står stadig i fra-familierne', v_n; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.r609_foer x
   WHERE x.tabel = 'family_member' AND (split_part(x.id, ':', 3) = 'partner' OR split_part(x.id, ':', 1) = '734')
     AND x.row IS DISTINCT FROM (SELECT to_jsonb(fm) FROM public.family_member fm
                                  WHERE fm.family_id || ':' || fm.person_id || ':' || fm.rolle = x.id);
  IF v_n <> 0 THEN RAISE EXCEPTION 'R609_KONTROL: % partner-rækker eller rækker i 734 ændret', v_n; END IF;
  -- Ingen strukturel »(kilde mangler)«-påstand på børnene.
  IF EXISTS (SELECT 1 FROM public.assertion a JOIN public.citation ci ON ci.assertion_id = a.id
              WHERE a.target_type = 'fact' AND a.target_id IN (SELECT fakta FROM r609_plan) AND ci.source_id IS NULL) THEN
    RAISE EXCEPTION 'R609_KONTROL: en kildeløs påstand er kommet til';
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.r609_saet;
  IF v_n <> 6 THEN RAISE EXCEPTION 'R609_KONTROL: % ændringssæt, forventet 6', v_n; END IF;
END $i$;

-- Læseren som anon: børnene er synlige i til-familien. (Fraværet i fra-familien er bevist som postgres ovenfor; her
-- kunne RLS skjule en række, så den del er kun en ekstra sikring.)
SELECT set_config('request.jwt.claim.sub', '', true) = '' AS anon_claim;
SET LOCAL ROLE anon;
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n
    FROM (VALUES (1441::bigint, 732::bigint, 673::bigint), (1442, 732, 673), (1443, 733, 676), (1444, 733, 677),
                 (1453, 735, 686), (1454, 735, 686)) p(barn, fra, til)
   WHERE EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.family_id = p.til AND fm.rolle = 'barn')
     AND NOT EXISTS (SELECT 1 FROM public.family_member fm WHERE fm.person_id = p.barn AND fm.family_id = p.fra);
  IF v_n <> 6 THEN RAISE EXCEPTION 'R609_ANON: anon ser % af 6 børn i det rette ægteskab', v_n; END IF;
END $i$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer_igen;

SELECT s.nr, s.cs AS aendringssaet, s.hvad FROM pg_temp.r609_saet s ORDER BY s.nr;
