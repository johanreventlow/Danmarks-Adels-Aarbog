-- UDKAST, ikke kørt mod prod. Fem rettelser, runde 2 efter dataauditten 2026-12-20 (docs/reviews/2026-12-20-dataaudit.md).
-- Køres kun gennem tools/dataaudit/rettelser/runde2.zsh (--backup | --proeve | --jeg-mener-det | --fortryd).
--   1  948   dødsfaktum »afgik 1746« trækkes tilbage: bogen siger »afgik 1746 som Hofdame i Plön« (et embede). Biografien og
--            hændelse 2541 beholder bogens ord; hændelsen vises ikke i feedet, hverken før eller efter (den har et fact_id). Ændrer afgørelsen 2026-11-16 (projektejeren 2026-12-20).
--   2  1116  linjeskift i titlen (påstand 12129) bliver mellemrum
--   3  1129  linjeskift i titlen (påstand 12166) bliver mellemrum
--   4  1406  familie 659's vielse (faktum 11985): stedet Bordesholm fjernes; det er mandens embedssted, bogen nævner intet
--   5  1047  navnets kildecitat (citation 11104) er fra en anden post; erstattes af begyndelsen af hendes egen
-- 1-3 går gennem red_*-skriverne. 4 og 5 har ingen skriver og rettes direkte i et ændringssæt, så de er versionerede og kan
-- fortrydes (samme vej som runbook 2026-12-02-importfejl-forkert-person).
-- Filen åbner transaktionen, men afslutter den ikke: wrapperen tilføjer ROLLBACK (prøve) eller COMMIT.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'DAR2_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.summary LIKE 'dataaudit-20261220b:%'
                AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)) THEN
    RAISE EXCEPTION 'DAR2_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
END $i$;

CREATE TEMP TABLE dar2_ventet (nr int PRIMARY KEY, aendringer text NOT NULL) ON COMMIT DROP;
INSERT INTO dar2_ventet VALUES
  (1, 'conclusion/UPDATE=1'), (2, 'assertion/UPDATE=1'), (3, 'assertion/UPDATE=1'), (4, 'fact/UPDATE=1'), (5, 'citation/UPDATE=1');
CREATE TEMP TABLE dar2_saet (nr int PRIMARY KEY, cs bigint NOT NULL UNIQUE, hvad text NOT NULL) ON COMMIT DROP;

CREATE FUNCTION pg_temp.dar2_billede() RETURNS TABLE (tabel text, id text, raekke jsonb) LANGUAGE sql STABLE AS $$
  SELECT 'fact', f.id::text, to_jsonb(f) FROM public.fact f WHERE f.id IN (9327, 9727, 9764, 11985, 9464)
  UNION ALL SELECT 'assertion', a.id::text, to_jsonb(a) FROM public.assertion a WHERE a.target_type = 'fact' AND a.target_id IN (9327, 9727, 9764, 11985, 9464)
  UNION ALL SELECT 'conclusion', c.id::text, to_jsonb(c) FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id IN (9327, 9727, 9764, 11985, 9464)
  UNION ALL SELECT 'citation', ci.id::text, to_jsonb(ci) FROM public.citation ci JOIN public.assertion a ON a.id = ci.assertion_id
             WHERE a.target_type = 'fact' AND a.target_id IN (9327, 9727, 9764, 11985, 9464)
  UNION ALL SELECT 'haendelse', h.id::text, to_jsonb(h) FROM public.haendelse h WHERE h.id = 2541
$$;
CREATE TEMP TABLE dar2_foer ON COMMIT DROP AS SELECT * FROM pg_temp.dar2_billede();

-- Forudsætninger: rækkerne står præcis som målt 2026-12-20.
DO $i$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM (VALUES
      (9327, 'person', 948, 'død', 11729, NULL, 'afgik 1746 - uklart om fratrædelse eller dødsfald', NULL::bigint),
      (9727, 'person', 1116, 'titel', 12129, E'hert.\nmeklenborg-schwerinsk Landraad', NULL, NULL),
      (9764, 'person', 1129, 'titel', 12166, E'Ritmester i Rauchs\ngev. Rytterreg.', NULL, NULL),
      (11985, 'family', 659, 'vielse', 14656, NULL, '4 Sept. 1862', 134),
      (9464, 'person', 1047, 'navn', 11866, 'Margrethe', NULL, NULL)) p(fid, st, sid, ft, aid, vaerdi, raa, sted)
    JOIN public.fact f ON f.id = p.fid AND f.subjekt_type = p.st AND f.subjekt_id = p.sid AND f.faktatype = p.ft
    JOIN public.assertion a ON a.id = p.aid AND a.target_type = 'fact' AND a.target_id = f.id
                           AND a.vaerdi_tekst IS NOT DISTINCT FROM p.vaerdi AND a.date_raw IS NOT DISTINCT FROM p.raa
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.valgt_assertion_id = a.id AND c.status = 'afklaret'
   WHERE (p.st = 'person' AND p.ft <> 'død' OR f.sted_id IS NOT DISTINCT FROM p.sted)
     AND (SELECT array_agg(DISTINCT ci.source_id) FROM public.citation ci WHERE ci.assertion_id = a.id) = ARRAY[3]::bigint[];
  IF v_n <> 5 THEN RAISE EXCEPTION 'DAR2_FORUDSAETNING: % af 5 fakta står som planen — intet skrevet', v_n; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = 134 AND navn = 'Bordesholm')
     OR EXISTS (SELECT 1 FROM public.fact_stedform WHERE fact_id = 11985)
     OR NOT EXISTS (SELECT 1 FROM public.haendelse WHERE id = 2541 AND subjekt_id = 948 AND fact_id = 9327 AND klausul = 'afgik 1746 som Hofdame i Plön' AND feed_status = 'kandidat')
     OR NOT EXISTS (SELECT 1 FROM public.citation ci JOIN public.narrative n ON n.id = 716  -- 198 tegn, der ikke står i hendes egen post
                     WHERE ci.id = 11104 AND ci.assertion_id = 11866 AND length(ci.citat_tekst) = 198 AND strpos(n.tekst, ci.citat_tekst) = 0)
     OR NOT EXISTS (SELECT 1 FROM public.narrative WHERE id = 716 AND subjekt_type = 'person' AND subjekt_id = 1047 AND source_id = 3
                       AND starts_with(tekst, 'Margrethe, f. 1609 † 1632')) THEN
    RAISE EXCEPTION 'DAR2_FORUDSAETNING: sted, hændelse, citat eller tekst står ikke som planen — intet skrevet';
  END IF;
  IF (SELECT count(*) FROM public.assertion WHERE target_type = 'fact' AND target_id IN (9327, 9727, 9764, 11985, 9464)) <> 5
     OR EXISTS (SELECT 1 FROM public.note WHERE target_type = 'fact' AND target_id IN (9327, 9727, 9764, 11985, 9464))
     OR EXISTS (SELECT 1 FROM public.story WHERE fact_id IN (9327, 9727, 9764, 11985, 9464))
     OR (SELECT array_agg(person_id ORDER BY person_id) FROM public.family_member WHERE family_id = 659 AND rolle = 'partner') IS DISTINCT FROM ARRAY[1406, 1727]::bigint[] THEN
    RAISE EXCEPTION 'DAR2_FORUDSAETNING: nye påstande, noter, historier eller andre partnere siden målingen — intet skrevet';
  END IF;
  SELECT count(*) INTO v_n FROM public.person WHERE id IN (948, 1116, 1129, 1406, 1727, 1047) AND levende IS FALSE AND privat IS FALSE AND staged IS FALSE;
  IF v_n <> 6 THEN RAISE EXCEPTION 'DAR2_PORT: % af 6 personer er afdøde og offentlige — intet skrevet', v_n; END IF;
END $i$;

CREATE FUNCTION pg_temp.dar2_start(p_nr int, p_type text, p_id bigint, p_hvad text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_cs := public.begin_change_set('dataaudit-20261220b', 'dataaudit-20261220b: ' || p_hvad, p_type, p_id);
  INSERT INTO pg_temp.dar2_saet VALUES (p_nr, v_cs, p_hvad);
END $$;

DO $i$
BEGIN
  PERFORM pg_temp.dar2_start(1, 'person', 948, 'person 948 »afgik 1746« er et embede, ikke et dødsfald (faktum 9327)');
  PERFORM public.red_tilbagetraek_fakta(9327);

  PERFORM pg_temp.dar2_start(2, 'person', 1116, 'person 1116 linjeskift i titlen (påstand 12129)');
  PERFORM public.red_ret_ocr_paastand(12129, jsonb_build_object('fact_id', 9727, 'faktatype', 'titel',
            'vaerdi_tekst', E'hert.\nmeklenborg-schwerinsk Landraad', 'date_raw', NULL, 'valgt_assertion_id', 12129, 'citation_sources', jsonb_build_array(3)),
            jsonb_build_object('vaerdi_tekst', 'hert. meklenborg-schwerinsk Landraad'));

  PERFORM pg_temp.dar2_start(3, 'person', 1129, 'person 1129 linjeskift i titlen (påstand 12166)');
  PERFORM public.red_ret_ocr_paastand(12166, jsonb_build_object('fact_id', 9764, 'faktatype', 'titel',
            'vaerdi_tekst', E'Ritmester i Rauchs\ngev. Rytterreg.', 'date_raw', NULL, 'valgt_assertion_id', 12166, 'citation_sources', jsonb_build_array(3)),
            jsonb_build_object('vaerdi_tekst', 'Ritmester i Rauchs gev. Rytterreg.'));

  PERFORM pg_temp.dar2_start(4, 'family', 659, 'familie 659 vielsen har intet sted i bogen; Bordesholm er mandens embedssted (faktum 11985)');
  UPDATE public.fact SET sted_id = NULL WHERE id = 11985 AND sted_id = 134;

  PERFORM pg_temp.dar2_start(5, 'person', 1047, 'person 1047 navnets kildecitat er fra en anden post (citation 11104)');
  UPDATE public.citation SET citat_tekst = 'Margrethe, f. 1609 † 1632' WHERE id = 11104;
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol
DO $i$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(format('%s: ventet %s, fik %s', w.nr, w.aendringer, e.faktisk), ' | ' ORDER BY w.nr) INTO v_afvig
    FROM pg_temp.dar2_ventet w LEFT JOIN pg_temp.dar2_saet s USING (nr)
    CROSS JOIN LATERAL (SELECT string_agg(x.tabel || '/' || x.op || '=' || x.n, ' ' ORDER BY x.tabel, x.op) AS faktisk
                          FROM (SELECT ce.tabel, ce.op, count(*) n FROM public.change_event ce WHERE ce.change_set_id = s.cs GROUP BY 1, 2) x) e
   WHERE e.faktisk IS DISTINCT FROM w.aendringer;
  IF v_afvig IS NOT NULL THEN RAISE EXCEPTION 'DAR2_ANTAL: %', v_afvig; END IF;
  IF (SELECT status FROM public.conclusion WHERE target_type = 'fact' AND target_id = 9327) IS DISTINCT FROM 'tilbagetrukket'
     OR (SELECT visning_doed FROM public.person WHERE id = 948) IS NOT NULL
     OR (SELECT vaerdi_tekst FROM public.assertion WHERE id = 12129) IS DISTINCT FROM 'hert. meklenborg-schwerinsk Landraad'
     OR (SELECT vaerdi_tekst FROM public.assertion WHERE id = 12166) IS DISTINCT FROM 'Ritmester i Rauchs gev. Rytterreg.'
     OR EXISTS (SELECT 1 FROM public.person WHERE id IN (1116, 1129) AND strpos(visning_titel, E'\n') > 0)
     OR (SELECT sted_id FROM public.fact WHERE id = 11985) IS NOT NULL
     OR (SELECT citat_tekst FROM public.citation WHERE id = 11104) IS DISTINCT FROM 'Margrethe, f. 1609 † 1632' THEN
    RAISE EXCEPTION 'DAR2_KONTROL: resultatet er ikke som planen';
  END IF;
END $i$;

SELECT s.nr, s.cs AS aendringssaet, s.hvad FROM pg_temp.dar2_saet s ORDER BY s.nr;
