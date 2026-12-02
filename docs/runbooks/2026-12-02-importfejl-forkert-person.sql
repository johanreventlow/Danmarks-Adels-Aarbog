-- Importfejl 2/12: oplysninger, som 1939-importen hæftede på en forkert person, fjernes.
-- Årsag: 1939-efterudtrækket koblede Calamari-teksten på den forkerte post (samme løbenummer i et andet slægtled, en
-- uplaceret post eller en linjeoverskrift) og udtrak fakta af den. Personens egen tekst er senere rettet; fakta blev
-- ikke udtrukket igen.
--   1070 Christian Albrecht: fødsel 1745, død »s. A.«, begravelse 24 Dec.  ← Magdalene Sophie (1079)
--   1808 Hr. Otto:           død 12 Nov. 1587, begravelse 17 Dec.          ← Anne til Søbo (1462)
--   1813 Carl von Carlstein: død »kort før 1761, 25 Juli«                  ← Engelke Westphalen (951)
--   1109 Ditlev:             ægteskab (familie 722, kun ham som part)      ← Henning Reventlow (960), hvis ægteskab med
--                            Dorothea von Lehsten står rigtigt som familie 395. Familie 722's note (hendes forældre)
--                            flyttes til familie 395.
--   Navnenes citater hos 1070, 1808 og 1813 (donorens tekst) sættes til personens egen tekst; navnene er uændrede.
-- Hver datopåstand findes ordret i donorens egen tekst, ikke i personens. Hvert faktum har kun den ene påstand, så
-- faktum, konklusion, citation og påstand fjernes. Ét ændringssæt pr. person (summary »importfejl-forkert-person: …«),
-- fortrydeligt med red_fortryd_change_set eller i personens historik.
-- Beslutning: docs/decisions.md 2026-12-02 (importeret påstand hæftet på forkert person).
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
LOCK TABLE public.fact, public.assertion, public.conclusion, public.citation, public.family, public.family_member, public.note
  IN SHARE ROW EXCLUSIVE MODE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'IMPF_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE 'importfejl-forkert-person:%') THEN
    RAISE EXCEPTION 'IMPF_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

CREATE TEMP TABLE impf_plan (nr int PRIMARY KEY, pid bigint, donor bigint, fact_id bigint, aid bigint, cit_id bigint,
                             faktatype text, date_raw text, citat text) ON COMMIT DROP;
INSERT INTO pg_temp.impf_plan VALUES
  (1, 1070, 1079,  9535, 11937, 11175, 'fødsel',     '1745',                     'f. 1745 i Randers'),
  (2, 1070, 1079,  9536, 11938, 11176, 'død',        's. A.',                    '† s. A.'),
  (3, 1070, 1079,  9537, 11939, 11177, 'begravelse', '24 Dec.',                  'bgr. 24 Dec.'),
  (4, 1808, 1462, 11040, 13442, 12680, 'død',        E'12 Nov.\n1587',           E'† 12 Nov.\n1587 paa Søbo'),
  (5, 1808, 1462, 11041, 13443, 12681, 'begravelse', '17 Dec.',                  'bgr. 17 Dec. i Jordløse K.'),
  (6, 1813,  951, 11047, 13449, 12687, 'død',        E'kort\nfør 1761, 25 Juli', E'† kort\nfør 1761, 25 Juli');
-- Navnets citat gengiver donorens tekst (navnet selv er rigtigt): citatet sættes til personens egen tekst
-- (projektejeren 2/12: »ret også citaterne«).
CREATE TEMP TABLE impf_cit (pid bigint PRIMARY KEY, cit_id bigint NOT NULL, gammel_md5 text NOT NULL, ny text NOT NULL) ON COMMIT DROP;
INSERT INTO pg_temp.impf_cit VALUES
  (1070, 11174, '5ddf53fba3913837e6708063cafc3a4b', 'Christian Albrecht, skrives 1729 til Brunsholm og kaldes Kapitain'),
  (1808, 12679, '325cfe1befcef836241514fd4ecc19a4', 'Hr. Otto, 1350 Vidne ved Johan I''s Forlening til St. Johannes Klostret i Lübeck (Otto de Reuetlo miles)'),
  (1813, 12686, '2c9cadac5bda79cd603a0dca271e0541', 'blev i Altona 4 Juli 1695 døbt Carl von Carlstein, filius naturalis af J. N. Reventlau');
CREATE TEMP TABLE impf_cit_foer ON COMMIT DROP AS
  SELECT x.pid, to_jsonb(ci) citation_row FROM pg_temp.impf_cit x JOIN public.citation ci ON ci.id = x.cit_id;
CREATE TEMP TABLE impf_saet (pid bigint PRIMARY KEY, cs bigint NOT NULL UNIQUE) ON COMMIT DROP;
-- Snapshots til slutkontrol og fortryd-test.
CREATE TEMP TABLE impf_foer ON COMMIT DROP AS
  SELECT p.nr, to_jsonb(f) fact_row, to_jsonb(a) assertion_row, to_jsonb(ci) citation_row, to_jsonb(c) conclusion_row
    FROM pg_temp.impf_plan p JOIN public.fact f ON f.id = p.fact_id JOIN public.assertion a ON a.id = p.aid
    JOIN public.citation ci ON ci.id = p.cit_id JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = p.fact_id;
CREATE TEMP TABLE impf_fam_foer ON COMMIT DROP AS
  SELECT (SELECT to_jsonb(f) FROM public.family f WHERE f.id = 722) family_row,
         (SELECT to_jsonb(m) FROM public.family_member m WHERE m.family_id = 722) member_row,
         (SELECT to_jsonb(n) FROM public.note n WHERE n.id = 1557) note_row;
CREATE TEMP TABLE impf_visning_foer ON COMMIT DROP AS
  SELECT id, visning_foedt, visning_doed FROM public.person WHERE id IN (1070, 1808, 1813, 1109);

-- Forudsætninger: præcis som målt 2/12, og beviset for forkert person.
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.impf_plan p
    JOIN public.fact f ON f.id = p.fact_id AND f.subjekt_type = 'person' AND f.subjekt_id = p.pid AND f.faktatype = p.faktatype
    JOIN public.assertion a ON a.id = p.aid AND a.target_type = 'fact' AND a.target_id = p.fact_id AND a.uforanderlig IS TRUE
     AND a.date_raw = p.date_raw
    JOIN public.citation ci ON ci.id = p.cit_id AND ci.assertion_id = p.aid AND ci.source_id = 3 AND ci.citat_tekst = p.citat
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = p.fact_id AND c.valgt_assertion_id = p.aid
   WHERE (SELECT count(*) FROM public.assertion o WHERE o.target_type = 'fact' AND o.target_id = p.fact_id) = 1
     AND (SELECT count(*) FROM public.citation o WHERE o.assertion_id = p.aid) = 1
     AND NOT EXISTS (SELECT 1 FROM public.note n WHERE n.target_type = 'fact' AND n.target_id = p.fact_id)
     AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE (r.subjekt_type = 'fact' AND r.subjekt_id = p.fact_id)
                                                     OR (r.objekt_type = 'fact' AND r.objekt_id = p.fact_id))
     AND NOT EXISTS (SELECT 1 FROM public.haendelse h WHERE h.fact_id = p.fact_id)
     AND NOT EXISTS (SELECT 1 FROM public.story s WHERE s.fact_id = p.fact_id)
     AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion pr WHERE pr.target_type = 'assertion' AND pr.target_id = p.aid)
     AND position(regexp_replace(lower(p.citat), '[^a-z0-9æøåäöüé]', '', 'g') IN
          (SELECT regexp_replace(lower(string_agg(n.tekst, ' ')), '[^a-z0-9æøåäöüé]', '', 'g')
             FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = p.donor AND n.source_id = 3)) > 0
     AND position(regexp_replace(lower(p.citat), '[^a-z0-9æøåäöüé]', '', 'g') IN
          coalesce((SELECT regexp_replace(lower(string_agg(n.tekst, ' ')), '[^a-z0-9æøåäöüé]', '', 'g')
             FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = p.pid AND n.source_id = 3), '')) = 0;
  IF v_n <> 6 THEN RAISE EXCEPTION 'IMPF_FORUDSAETNING: % af 6 påstande står som planen — intet skrevet', v_n; END IF;

  -- Familie 722: kun Ditlev (1109) som part, intet andet end én note; Hennings ægteskab (395) findes med Dorothea.
  IF (SELECT count(*) FROM public.family_member WHERE family_id = 722) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id = 722 AND person_id = 1109 AND rolle = 'partner')
     OR EXISTS (SELECT 1 FROM public.fact WHERE subjekt_type = 'family' AND subjekt_id = 722)
     OR EXISTS (SELECT 1 FROM public.assertion WHERE (target_type = 'family' AND target_id = 722) OR (objekt_type = 'family' AND objekt_id = 722))
     OR EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'family' AND target_id = 722)
     OR EXISTS (SELECT 1 FROM public.relation WHERE (subjekt_type = 'family' AND subjekt_id = 722) OR (objekt_type = 'family' AND objekt_id = 722))
     OR EXISTS (SELECT 1 FROM public.narrative WHERE subjekt_type = 'family' AND subjekt_id = 722)
     OR EXISTS (SELECT 1 FROM public.haendelse WHERE subjekt_type = 'family' AND subjekt_id = 722)
     OR EXISTS (SELECT 1 FROM public.story WHERE subjekt_type = 'family' AND subjekt_id = 722)
     OR EXISTS (SELECT 1 FROM public.suggestion WHERE subjekt_type = 'family' AND subjekt_id = 722)
     OR EXISTS (SELECT 1 FROM public.entity_description WHERE subjekt_type = 'family' AND subjekt_id = 722)
     OR EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE target_type = 'family' AND target_id = 722)
     OR EXISTS (SELECT 1 FROM private.identity_control_parent_card WHERE family_id = 722)
     OR EXISTS (SELECT 1 FROM private.marriage_ordinal_correction WHERE family_id = 722)
     OR EXISTS (SELECT 1 FROM private.relation_reopen WHERE from_family_id = 722 OR to_family_id = 722)
     OR (SELECT count(*) FROM public.note WHERE target_type = 'family' AND target_id = 722) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.note WHERE id = 1557 AND target_type = 'family' AND target_id = 722
                     AND indhold = 'Henning v. L. til Gottin og Catharine von der Lühe')
     OR NOT EXISTS (SELECT 1 FROM public.family_member a JOIN public.family_member b ON b.family_id = a.family_id
                     WHERE a.family_id = 395 AND a.person_id = 960 AND a.rolle = 'partner' AND b.person_id = 1816 AND b.rolle = 'partner')
     OR (SELECT array_agg(id ORDER BY id) FROM public.note WHERE target_type = 'family' AND target_id = 395)
          IS DISTINCT FROM ARRAY[1454]::bigint[] THEN
    RAISE EXCEPTION 'IMPF_FORUDSAETNING: familie 722/395 står ikke som planen — intet skrevet';
  END IF;

  SELECT count(*) INTO v_n FROM pg_temp.impf_cit x
    JOIN public.citation ci ON ci.id = x.cit_id AND md5(ci.citat_tekst) = x.gammel_md5 AND ci.source_id = 3
    JOIN public.assertion a ON a.id = ci.assertion_id
    JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact' AND f.subjekt_type = 'person' AND f.subjekt_id = x.pid
     AND f.faktatype = 'navn'
   WHERE position(regexp_replace(lower(x.ny), '[^a-z0-9æøåäöüé]', '', 'g') IN
          (SELECT regexp_replace(lower(string_agg(n.tekst, ' ')), '[^a-z0-9æøåäöüé]', '', 'g')
             FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = x.pid AND n.source_id = 3)) > 0;
  IF v_n <> 3 THEN RAISE EXCEPTION 'IMPF_FORUDSAETNING: % af 3 navnecitater står som planen — intet skrevet', v_n; END IF;

  SELECT count(*) INTO v_n FROM public.person pe WHERE pe.id IN (1070, 1808, 1813, 1109) AND pe.levende IS FALSE AND pe.privat IS FALSE;
  IF v_n <> 4 THEN RAISE EXCEPTION 'IMPF_PORT: personerne er ikke alle afdøde og offentlige'; END IF;
END $i$;

-- Datopåstandene: ét ændringssæt pr. person; rækkefølge konklusion → citation → påstand → faktum.
DO $i$
DECLARE v_pid bigint; v_cs bigint; v_donor bigint;
BEGIN
  FOR v_pid, v_donor IN SELECT DISTINCT pid, donor FROM pg_temp.impf_plan ORDER BY pid LOOP
    PERFORM set_config('app.change_set_id', '', true);
    v_cs := public.begin_change_set('importfejl-forkert-person',
              format('importfejl-forkert-person: person %s — 1939-påstande fra person %s fjernet', v_pid, v_donor),
              'person', v_pid);
    DELETE FROM public.conclusion c USING pg_temp.impf_plan p WHERE p.pid = v_pid AND c.target_type = 'fact' AND c.target_id = p.fact_id;
    DELETE FROM public.citation ci USING pg_temp.impf_plan p WHERE p.pid = v_pid AND ci.id = p.cit_id;
    DELETE FROM public.assertion a USING pg_temp.impf_plan p WHERE p.pid = v_pid AND a.id = p.aid;
    DELETE FROM public.fact f USING pg_temp.impf_plan p WHERE p.pid = v_pid AND f.id = p.fact_id;
    UPDATE public.citation ci SET citat_tekst = x.ny FROM pg_temp.impf_cit x WHERE x.pid = v_pid AND ci.id = x.cit_id;
    IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
      RAISE EXCEPTION 'IMPF_SAET: person % skrev ikke i sit ændringssæt', v_pid;
    END IF;
    INSERT INTO pg_temp.impf_saet VALUES (v_pid, v_cs);
  END LOOP;
  -- Familie 722 (Ditlev): noten til Hennings ægteskab, derefter medlemskab og familie.
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('importfejl-forkert-person',
            'importfejl-forkert-person: person 1109 — ægteskab (familie 722) fra person 960 fjernet; note flyttet til familie 395',
            'person', 1109);
  UPDATE public.note SET target_id = 395 WHERE id = 1557 AND target_type = 'family' AND target_id = 722;
  DELETE FROM public.family_member WHERE family_id = 722 AND person_id = 1109 AND rolle = 'partner';
  DELETE FROM public.family WHERE id = 722;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'IMPF_SAET: person 1109 skrev ikke i sit ændringssæt';
  END IF;
  INSERT INTO pg_temp.impf_saet VALUES (1109, v_cs);
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol, inkl. personernes visningsfelter (læses af personsiden og listerne).
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.impf_plan p
   WHERE EXISTS (SELECT 1 FROM public.fact f WHERE f.id = p.fact_id) OR EXISTS (SELECT 1 FROM public.assertion a WHERE a.id = p.aid)
      OR EXISTS (SELECT 1 FROM public.citation ci WHERE ci.id = p.cit_id)
      OR EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = p.fact_id);
  IF v_n <> 0 THEN RAISE EXCEPTION 'IMPF_KONTROL: % af 6 står der stadig', v_n; END IF;
  IF EXISTS (SELECT 1 FROM public.family WHERE id = 722) OR EXISTS (SELECT 1 FROM public.family_member WHERE family_id = 722)
     OR NOT EXISTS (SELECT 1 FROM public.note WHERE id = 1557 AND target_type = 'family' AND target_id = 395) THEN
    RAISE EXCEPTION 'IMPF_KONTROL: familie 722 er ikke fjernet, eller noten står ikke på familie 395';
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf_cit x JOIN public.citation ci ON ci.id = x.cit_id AND ci.citat_tekst = x.ny;
  IF v_n <> 3 THEN RAISE EXCEPTION 'IMPF_KONTROL: % af 3 navnecitater rettet', v_n; END IF;
  SELECT count(*) INTO v_n FROM pg_temp.impf_saet;
  IF v_n <> 4 THEN RAISE EXCEPTION 'IMPF_KONTROL: % ændringssæt, forventet 4', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.person WHERE id IN (1070, 1808, 1813) AND (visning_foedt IS NOT NULL OR visning_doed IS NOT NULL);
  IF v_n <> 0 THEN RAISE EXCEPTION 'IMPF_KONTROL: % personer viser stadig en fødsels- eller dødsdato', v_n; END IF;
  IF (SELECT visning_doed FROM public.person WHERE id = 1109) IS DISTINCT FROM '1547' THEN
    RAISE EXCEPTION 'IMPF_KONTROL: Ditlevs dødsår (1547) er ændret';
  END IF;
END $i$;
SELECT f.id AS person, s.cs AS aendringssaet, f.visning_foedt AS foedt_foer, f.visning_doed AS doed_foer,
       pe.visning_foedt AS foedt_efter, pe.visning_doed AS doed_efter
  FROM pg_temp.impf_visning_foer f JOIN pg_temp.impf_saet s ON s.pid = f.id JOIN public.person pe ON pe.id = f.id
 ORDER BY f.id;
