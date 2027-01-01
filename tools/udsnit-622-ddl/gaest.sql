-- #622 punkt 1b, trin 1: er der noget at prøve, og holder »Er vi i familie?« sig til det, gæsten selv kan se? Køres af koer-blok.zsh i samme transaktion
-- som blokken og af --efter i en READ ONLY-transaktion. Slægtsudsnittene, navnelisten og besiddelserne sammenlignes med tabellerne af verify-enheden.
-- Udskriver kun antal. Fejlkoder (ERRCODE 55000):
--   UDS_GAEST_TOM     ingen synlige eller skjulte personer, udgivne slægter eller sammenkædede poster; så har heller ikke verify-enheden prøvet noget
--   UDS_GAEST_KREDS   en synlig person giver intet svar eller et svar uden personen selv
--   UDS_GAEST_SKJULT  en skjult person giver et svar, eller svaret nævner en person, gæsten ikke kan se
\set ON_ERROR_STOP on
DO $uds_gaest$
DECLARE v_alle bigint[]; v_synlige bigint[]; v_skjulte bigint[]; v_par bigint[]; v_j jsonb; v_i integer; v_id bigint; v_proevet integer:=0;
BEGIN
  -- Alle id'er læses, før rollen skiftes: kontrollen skal kende de personer, gæsten ikke må se.
  v_alle:=ARRAY(SELECT id FROM public.person);
  PERFORM set_config('request.jwt.claim.sub','',true),set_config('request.jwt.claims','',true);
  SET LOCAL ROLE anon;
  v_synlige:=ARRAY(SELECT id FROM public.person ORDER BY id);
  v_skjulte:=ARRAY(SELECT x FROM (SELECT unnest(v_alle) EXCEPT SELECT unnest(v_synlige)) y(x) ORDER BY x);
  IF cardinality(v_synlige)<2 OR cardinality(v_skjulte)=0 OR NOT EXISTS (SELECT 1 FROM public.slaegt WHERE status IN ('active','historical'))
     OR jsonb_array_length(public.public_navneliste(0)->'samme_som')=0 THEN
    RAISE EXCEPTION 'UDS_GAEST_TOM: der er intet at prøve' USING ERRCODE='55000';
  END IF;
  -- 20 par fordelt over alle synlige personer.
  FOR v_i IN 0..19 LOOP
    v_par:=ARRAY[v_synlige[1+v_i*(cardinality(v_synlige)-1)/20],v_synlige[cardinality(v_synlige)-v_i*(cardinality(v_synlige)-1)/20]];
    v_j:=public.public_ane_kreds(v_par);
    IF v_j IS NULL OR EXISTS (SELECT unnest(v_par) EXCEPT SELECT (x->>'id')::bigint FROM jsonb_array_elements(v_j->'personer') x) THEN
      RAISE EXCEPTION 'UDS_GAEST_KREDS: en synlig person mangler i sit eget svar' USING ERRCODE='55000';
    END IF;
    IF EXISTS ((SELECT (x->>'id')::bigint FROM jsonb_array_elements(v_j->'personer') x UNION SELECT (x->>'person_id')::bigint FROM jsonb_array_elements(v_j->'familiemedlemmer') x
        UNION SELECT e.v::bigint FROM jsonb_array_elements(v_j->'samme_som') x, jsonb_each_text(x) e(k,v) UNION SELECT (x->>'person_id')::bigint FROM jsonb_array_elements(v_j->'koordinater') x)
        EXCEPT SELECT unnest(v_synlige)) THEN
      RAISE EXCEPTION 'UDS_GAEST_SKJULT: svaret nævner en person, gæsten ikke kan se' USING ERRCODE='55000';
    END IF;
  END LOOP;
  -- Op til 50 skjulte, fordelt over dem alle: intet svar, heller ikke sammen med en synlig.
  FOR v_i IN 0..least(cardinality(v_skjulte),50)-1 LOOP
    v_id:=v_skjulte[1+(v_i::bigint*cardinality(v_skjulte)/least(cardinality(v_skjulte),50))::integer]; v_proevet:=v_proevet+1;
    IF public.public_slaegt_udsnit(p_person_id=>v_id) IS NOT NULL OR public.public_slaegt_udsnit_grundlag(NULL,v_id) IS NOT NULL
       OR public.public_ane_kreds(ARRAY[v_id]) IS NOT NULL OR public.public_ane_kreds(ARRAY[v_synlige[1],v_id]) IS NOT NULL THEN
      RAISE EXCEPTION 'UDS_GAEST_SKJULT: en skjult person giver et svar' USING ERRCODE='55000';
    END IF;
  END LOOP;
  PERFORM set_config('udsddl.personer',cardinality(v_synlige)::text,true),set_config('udsddl.skjulte',cardinality(v_skjulte)::text,true),set_config('udsddl.proevet',v_proevet::text,true);
  RESET ROLE;
END $uds_gaest$;
SELECT format(E'ANTAL gaest_personer %s\nANTAL gaest_skjulte %s\nANTAL proevede_par 20\nANTAL proevede_skjulte %s\nOK gaest: svarene nævner ingen skjult person, og en skjult person giver intet svar',
  current_setting('udsddl.personer'),current_setting('udsddl.skjulte'),current_setting('udsddl.proevet'));
