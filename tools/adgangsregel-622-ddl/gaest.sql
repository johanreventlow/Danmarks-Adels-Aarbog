-- #622: ser en gæst præcis det samme? Køres to gange i samme transaktion af koer-blok.zsh: før og efter blokkene (eller
-- tilbagerulningen). Første gang gemmes et fingeraftryk af de id'er, anon kan læse i hver tabel; anden gang skal det være ens,
-- ellers fejler transaktionen med ADG_GAEST_FORSKEL, og intet er ændret. Udskriver kun antal, aldrig rækker.
-- assertion, conclusion, citation og text_mention følger fact og relation gennem de samme politikker og tælles ikke.
\set ON_ERROR_STOP on
-- Optællingen låser ingen læsere ude, så den må tage længere tid end blokkene.
SET LOCAL statement_timeout = '120s';
DO $adg_gaest$
DECLARE v_t text; v_n bigint; v_m text; v_antal text := ''; v_alt text := '';
BEGIN
  SET LOCAL ROLE anon;
  FOREACH v_t IN ARRAY ARRAY['person','family_member','fact','relation','narrative','note','haendelse','media','story'] LOOP
    EXECUTE format('SELECT count(*), md5(coalesce(string_agg(%1$s, '','' ORDER BY %1$s COLLATE "C"), '''')) FROM public.%2$I',
      CASE v_t WHEN 'family_member' THEN 'family_id||''/''||person_id||''/''||rolle' ELSE 'id::text' END, v_t) INTO v_n, v_m;
    v_antal := v_antal || v_t || ' ' || v_n || E'\n'; v_alt := v_alt || v_t || v_m;
  END LOOP;
  RESET ROLE;
  IF coalesce(current_setting('adgddl.gaest', true), '') = '' THEN PERFORM set_config('adgddl.gaest', v_alt, true);
  ELSIF current_setting('adgddl.gaest', true) <> v_alt THEN
    RAISE EXCEPTION 'ADG_GAEST_FORSKEL: en gæst ser ikke det samme før og efter' USING ERRCODE = '55000';
  ELSE PERFORM set_config('adgddl.gaest_ens', 'ja', true); END IF;
  PERFORM set_config('adgddl.antal', v_antal, true);
END $adg_gaest$;
SELECT 'ANTAL gaest_' || x FROM regexp_split_to_table(rtrim(current_setting('adgddl.antal'), E'\n'), E'\n') x;
SELECT 'OK gaest: en gæst ser præcis de samme rækker før og efter' WHERE coalesce(current_setting('adgddl.gaest_ens', true), '') = 'ja';
SET LOCAL statement_timeout = '30s';
