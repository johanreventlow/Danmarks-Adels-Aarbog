-- #622 trin 3: får en gæst præcis de samme slægtled og bognumre? Køres to gange i samme transaktion af koer-blok.zsh: før og efter
-- blokken (eller tilbagerulningen). Første gang gemmes et fingeraftryk af hele svaret; anden gang skal det være ens, ellers fejler
-- transaktionen med SLG_GAEST_FORSKEL, og intet er ændret. Udskriver kun antal. Blokken ændrer ingen politikker, så gæstens
-- adgang til tabellerne er ikke berørt; at redaktørens svar er ens, bevises på opdigtede data i test-slaegtled-gemt-622-upgrade.sh.
\set ON_ERROR_STOP on
DO $slg_gaest$
DECLARE v_n bigint; v_m text;
BEGIN
  SET LOCAL ROLE anon;
  SELECT count(*), md5(coalesce(string_agg(to_jsonb(k)::text, E'\n' ORDER BY k.person_id, k.source_id), '')) INTO v_n, v_m
    FROM public.public_person_source_coordinates() k;
  RESET ROLE;
  IF v_n = 0 THEN RAISE EXCEPTION 'SLG_GAEST_TOM: gæsten får ingen koordinater' USING ERRCODE = '55000'; END IF;
  IF coalesce(current_setting('slgddl.gaest', true), '') = '' THEN PERFORM set_config('slgddl.gaest', v_m, true);
  ELSIF current_setting('slgddl.gaest', true) <> v_m THEN
    RAISE EXCEPTION 'SLG_GAEST_FORSKEL: en gæst får ikke det samme før og efter' USING ERRCODE = '55000';
  ELSE PERFORM set_config('slgddl.gaest_ens', 'ja', true); END IF;
  PERFORM set_config('slgddl.antal', v_n::text, true);
END $slg_gaest$;
SELECT 'ANTAL gaest_koordinater ' || current_setting('slgddl.antal');
SELECT 'OK gaest: en gæst får præcis de samme slægtled og bognumre før og efter' WHERE coalesce(current_setting('slgddl.gaest_ens', true), '') = 'ja';
