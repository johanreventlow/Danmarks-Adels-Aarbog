-- #541 rest (2/12): bogens navnepåstand »Dillev …« hos tre 1939-personer er en OCR-læsefejl for »Ditlev …« (udtrækket
-- noterede selv OCR 'D i 1 1 e v', tallet 1 læst som l). Rettes med kvalitetsarkets OCR-rettelse red_ret_ocr_felt (B12's
-- OCR-undtagelse): samme påstand, originalen i import_korrektion og change_event. Personerne har ét stabilt importanker i
-- DAA 1939, så red_ret_ocr_paastand ville henvise hertil (PAASTAND_BRUG_KVALITETSARK).
-- Virkning (målt 2/12 med personsidens egen kode som anon): 1939-visningen af 27, 232 og 242 går fra to navnelinjer til
-- én; redaktørens ældre »Ditlev …«-faktum (uden kilde) og bogens rettede påstand lægges sammen.
--
-- Kørsel KUN via tools/ocr-541/ocr541.zsh (præcis ét flag; afslutter med ROLLBACK eller COMMIT). Ét ændringssæt pr. person
-- (summary »ocr-541: …«); fortryd i personens historik eller med --fortryd.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $o$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'OCR541_AKTOER: aktøren er ikke redaktion'; END IF;
  IF (SELECT count(*) FROM public.profiles WHERE rolle = 'redaktion') <> 1 THEN
    RAISE EXCEPTION 'OCR541_AKTOER: forventede præcis én redaktørprofil';
  END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE 'ocr-541:%') THEN
    RAISE EXCEPTION 'OCR541_ALLEREDE: kørslen har allerede været kørt (ændringssæt findes) — intet skrevet';
  END IF;
END $o$;
CREATE TEMP TABLE ocr541 (nr int PRIMARY KEY, person bigint NOT NULL, aid bigint NOT NULL, cs bigint NOT NULL, vaerdi text NOT NULL)
  ON COMMIT DROP;

CREATE FUNCTION pg_temp.ret(p_nr int, p_person bigint, p_fact bigint, p_aid bigint, p_record text, p_foer text, p_efter text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint; v_fp text; v_obs jsonb; v_ctx text;
BEGIN
  -- forudsætning: påstanden står præcis som målt 2/12
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = p_aid AND f.id = p_fact AND f.subjekt_type = 'person' AND f.subjekt_id = p_person
       AND f.faktatype = 'navn' AND a.uforanderlig IS TRUE AND a.vaerdi_tekst = p_foer AND a.date_raw IS NULL
       AND c.status = 'afklaret' AND c.valgt_assertion_id = p_aid
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[3]::bigint[]) THEN
    RAISE EXCEPTION 'OCR541_FORUDSAETNING: påstand % (person %) står ikke som målt — intet skrevet', p_aid, p_person;
  END IF;
  IF (SELECT count(*) FROM public.person_external_id pei JOIN public.source s ON s.id = pei.source_id
       WHERE pei.person_id = p_person AND s.import_key IS NOT NULL AND pei.record_key IS NOT NULL) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.person_external_id pei JOIN public.source s ON s.id = pei.source_id
                     WHERE pei.person_id = p_person AND s.id = 3 AND s.import_key = 'daa:1939' AND pei.record_key = p_record) THEN
    RAISE EXCEPTION 'OCR541_ANKER: person % har ikke præcis ankeret daa:1939/% — intet skrevet', p_person, p_record;
  END IF;
  IF EXISTS (SELECT 1 FROM public.import_korrektion k WHERE k.import_key = 'daa:1939' AND k.record_key = p_record AND k.felt = 'navn') THEN
    RAISE EXCEPTION 'OCR541_JOURNAL: person % har allerede en navnerettelse i journalen — intet skrevet', p_person;
  END IF;
  -- fingeraftrykket regnes som red_ret_ocr_felt selv gør det (importens værdi + kildens citattekst)
  SELECT private.ocr_importeret('navn', a.vaerdi_tekst, a.date_raw, a.date_min, a.date_max, a.date_qualifier, a.calendar, a.date_certainty),
         ci.citat_tekst
    INTO v_obs, v_ctx
    FROM public.assertion a JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id = 3
   WHERE a.id = p_aid ORDER BY ci.id LIMIT 1;
  v_fp := private.ocr_fingerprint('daa:1939', p_record, 'navn', v_obs, v_ctx);

  v_cs := public.begin_change_set('red_ret_ocr_felt', format('ocr-541: navn person %s »%s« → »%s«', p_person, p_foer, p_efter), 'person', p_person);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_ret_ocr_felt(p_person, 'daa:1939', p_record, 'navn', v_fp, jsonb_build_object('value', p_efter), 'rettet');
  RESET ROLE;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'OCR541_SAET: rettelsen for person % skrev ikke i personens ændringssæt', p_person;
  END IF;
  -- efterkontrol: samme påstand, ny værdi, stadig valgt og importeret; journal med original og rettelse
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = p_aid AND a.vaerdi_tekst = p_efter AND a.uforanderlig IS TRUE
                    AND c.valgt_assertion_id = p_aid AND c.status = 'afklaret') THEN
    RAISE EXCEPTION 'OCR541_RESULTAT: påstand % har ikke den rettede værdi', p_aid;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.import_korrektion k
                  WHERE k.import_key = 'daa:1939' AND k.record_key = p_record AND k.felt = 'navn' AND k.status = 'rettet'
                    AND k.importeret->>'value' = p_foer AND k.korrigeret->>'value' = p_efter) THEN
    RAISE EXCEPTION 'OCR541_RESULTAT: journalen for person % mangler original eller rettelse', p_person;
  END IF;
  INSERT INTO pg_temp.ocr541 VALUES (p_nr, p_person, p_aid, v_cs, p_efter);
  PERFORM set_config('app.change_set_id', '', true);
END $f$;

SELECT pg_temp.ret(1, 1073, 9549, 11951, '5e0dcb53-44fb-4960-9539-97bbf2219f93', 'Dillev Christian', 'Ditlev Christian');
SELECT pg_temp.ret(2, 1117, 9728, 12130, 'd0393a6c-17be-4d35-a760-bfa6a866d8ba', 'Dillev', 'Ditlev');
SELECT pg_temp.ret(3, 1123, 9740, 12142, '16a59f2f-9ca0-4e05-936d-9b95887d9470', 'Dillev', 'Ditlev');

SELECT nr, person, aid, cs, vaerdi FROM pg_temp.ocr541 ORDER BY nr;
