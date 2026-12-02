-- Importfejl 2 (2/12, §77): godser og børn, der står hos den forkerte person eller i det forkerte ægteskab.
--   Godser: relation 2402-2406 og 3885 (Tønder Slot, Holm, Schmoel, Bentfeld, Honnigsee, Barkau) står på 925 Hr. Hartvig
--     (ridder 1257); alle seks navne står i 1766 Hartvigs (nævnt 1410) 1939-tekst og ingen i 925's. Relationerne flyttes
--     til 1766 med deres påstande og citater uændrede (2018-20-tvillingen 66 har de samme godser).
--   Børn (red_flyt_barn, redaktionens egen skrivevej; flytter også forældrefamilie-slottet):
--     1939 1005 Magdalene 411 → 410: »Ditlev Reventlows Børn af første Ægteskab m. Anna Rantzau: … 2. Magdalene« (begge
--       1939-OCR'er). 2018-20 har hende under andet ægteskab; 2018-20-personen 120 røres ikke (projektejeren: hver udgave
--       sin egen mor).
--     1939 1047 Margrethe, 1048 Bertram 444 → 443 og 2018-20 133 Margaretha, 134 Bartram 99 → 98: begge udgaver siger
--       Ivens børn med Anna Pogwisch; Dorothea Pogwisch (familie 444/99) er født 1609 og gift med Iven 1625.
--     Opstået ved change_set 858 (1/8, flyt_boern_moerloes_familie); de øvrige 61 af dens børn er efterprøvet (3 var
--     allerede rettet senere).
-- Ét ændringssæt pr. person (summary »importfejl-2: …«), fortrydeligt med red_fortryd_change_set eller i historikken.
-- Beslutning: docs/decisions.md 2026-12-02 (importeret påstand hæftet på forkert person).
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
LOCK TABLE public.relation, public.family_member, public.fact, public.assertion, public.conclusion, public.citation
  IN SHARE ROW EXCLUSIVE MODE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'IMPF2_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE 'importfejl-2:%') THEN
    RAISE EXCEPTION 'IMPF2_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

CREATE TEMP TABLE impf2_rel (rid bigint PRIMARY KEY, estate bigint, rolle text, ord text) ON COMMIT DROP;
INSERT INTO pg_temp.impf2_rel VALUES
  (2402,  23, 'panthaver', 'Tønder Slot'), (2403,  21, 'ejer', 'Holm'), (2404,  19, 'ejer', 'Schmoel'),
  (2405,  25, 'ejer', 'Bentvelde'), (2406, 235, 'ejer', 'Honnigsee'), (3885, 465, 'ejer', 'Barkau');
CREATE TEMP TABLE impf2_barn (nr int PRIMARY KEY, barn bigint, fra bigint, til bigint, far bigint, mor_til bigint) ON COMMIT DROP;
INSERT INTO pg_temp.impf2_barn VALUES
  (1, 1005, 411, 410,  998, 1489),
  (2, 1047, 444, 443, 1040, 1520),
  (3, 1048, 444, 443, 1040, 1520),
  (4,  133,  99,  98,  125,  656),
  (5,  134,  99,  98,  125,  656);
CREATE TEMP TABLE impf2_saet (pid bigint PRIMARY KEY, cs bigint NOT NULL UNIQUE) ON COMMIT DROP;
-- Snapshots til slutkontrol og fortryd-test.
CREATE TEMP TABLE impf2_rel_foer ON COMMIT DROP AS
  SELECT r.id, to_jsonb(r) row FROM public.relation r WHERE r.id IN (SELECT rid FROM pg_temp.impf2_rel);
CREATE TEMP TABLE impf2_fm_foer ON COMMIT DROP AS
  SELECT b.barn, (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.family_id, m.rolle) FROM public.family_member m WHERE m.person_id = b.barn) rows,
         (SELECT c.valgt_assertion_id FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
           WHERE f.subjekt_type = 'person' AND f.subjekt_id = b.barn AND f.faktatype = 'forældrefamilie') slot_valgt
    FROM pg_temp.impf2_barn b;

-- Forudsætninger.
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.impf2_rel x JOIN public.relation r ON r.id = x.rid
   WHERE r.subjekt_type = 'person' AND r.subjekt_id = 925 AND r.objekt_type = 'estate' AND r.objekt_id = x.estate AND r.rolle = x.rolle
     AND position(x.ord IN (SELECT string_agg(n.tekst, ' ') FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = 1766 AND n.source_id = 3)) > 0
     AND position(x.ord IN coalesce((SELECT string_agg(n.tekst, ' ') FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = 925 AND n.source_id = 3), '')) = 0
     AND NOT EXISTS (SELECT 1 FROM public.relation o WHERE o.subjekt_type = 'person' AND o.subjekt_id = 1766 AND o.objekt_type = 'estate' AND o.objekt_id = x.estate);
  IF v_n <> 6 THEN RAISE EXCEPTION 'IMPF2_FORUDSAETNING: % af 6 godsrelationer står som planen — intet skrevet', v_n; END IF;

  SELECT count(*) INTO v_n FROM pg_temp.impf2_barn b
   WHERE EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = b.fra AND m.person_id = b.barn AND m.rolle = 'barn')
     AND (SELECT count(*) FROM public.family_member m WHERE m.person_id = b.barn AND m.rolle <> 'partner') = 1
     AND EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = b.til AND m.person_id = b.far AND m.rolle = 'partner')
     AND EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = b.til AND m.person_id = b.mor_til AND m.rolle = 'partner')
     AND (SELECT count(*) FROM public.family_member m WHERE m.family_id = b.til AND m.rolle = 'partner') = 2
     AND EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = b.fra AND m.person_id = b.far AND m.rolle = 'partner');
  IF v_n <> 5 THEN RAISE EXCEPTION 'IMPF2_FORUDSAETNING: % af 5 børn står som planen — intet skrevet', v_n; END IF;

  SELECT count(*) INTO v_n FROM public.person pe
   WHERE pe.id IN (925, 1766, 1005, 1047, 1048, 133, 134) AND pe.levende IS FALSE AND pe.privat IS FALSE;
  IF v_n <> 7 THEN RAISE EXCEPTION 'IMPF2_PORT: ikke alle personer er afdøde og offentlige'; END IF;
END $i$;

-- Godserne: ét ændringssæt for 1766.
DO $i$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('importfejl-2',
            'importfejl-2: person 1766 — 6 godsrelationer (Tønder Slot m.fl.) flyttet fra person 925', 'person', 1766);
  UPDATE public.relation r SET subjekt_id = 1766 FROM pg_temp.impf2_rel x WHERE r.id = x.rid AND r.subjekt_id = 925;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'IMPF2_SAET: godserne skrev ikke i ændringssættet';
  END IF;
  INSERT INTO pg_temp.impf2_saet VALUES (1766, v_cs);
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Børnene: red_flyt_barn, ét ændringssæt pr. barn.
DO $i$
DECLARE v_b record; v_cs bigint;
BEGIN
  FOR v_b IN SELECT * FROM pg_temp.impf2_barn ORDER BY nr LOOP
    PERFORM set_config('app.change_set_id', '', true);
    v_cs := public.begin_change_set('importfejl-2',
              format('importfejl-2: person %s — barn flyttet fra familie %s til %s (bogens ægteskab)', v_b.barn, v_b.fra, v_b.til),
              'person', v_b.barn);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_flyt_barn(v_b.fra, v_b.til, v_b.barn, 'barn');
    RESET ROLE;
    IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
      RAISE EXCEPTION 'IMPF2_SAET: barn % skrev ikke i sit ændringssæt', v_b.barn;
    END IF;
    INSERT INTO pg_temp.impf2_saet VALUES (v_b.barn, v_cs);
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol.
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.impf2_rel x JOIN public.relation r ON r.id = x.rid AND r.subjekt_id = 1766;
  IF v_n <> 6 THEN RAISE EXCEPTION 'IMPF2_KONTROL: % af 6 godsrelationer står på 1766', v_n; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf2_barn b
   WHERE EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = b.til AND m.person_id = b.barn AND m.rolle = 'barn')
     AND NOT EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id = b.fra AND m.person_id = b.barn)
     AND (SELECT a.objekt_id FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
            JOIN public.assertion a ON a.id = c.valgt_assertion_id
           WHERE f.subjekt_type = 'person' AND f.subjekt_id = b.barn AND f.faktatype = 'forældrefamilie' AND c.status = 'afklaret') = b.til;
  IF v_n <> 5 THEN RAISE EXCEPTION 'IMPF2_KONTROL: % af 5 børn står i det rigtige ægteskab med forældreslot', v_n; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf2_saet;
  IF v_n <> 6 THEN RAISE EXCEPTION 'IMPF2_KONTROL: % ændringssæt, forventet 6', v_n; END IF;
END $i$;
SELECT s.pid AS person, s.cs AS aendringssaet,
       CASE WHEN s.pid = 1766 THEN '6 godser fra 925'
            ELSE (SELECT format('familie %s → %s', b.fra, b.til) FROM pg_temp.impf2_barn b WHERE b.barn = s.pid) END AS rettelse
  FROM pg_temp.impf2_saet s ORDER BY s.cs;
