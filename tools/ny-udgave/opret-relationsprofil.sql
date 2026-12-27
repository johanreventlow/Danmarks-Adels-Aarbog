-- Relationsprofilen til en ny udgave (spec 2026-12-24, D5 og D7): hvilke forhold importen læser, og kildens tekst- og sprogform.
-- Kræver kolonnen vielsesform (blokken klassisk-import). Kan køres igen: findes profilen med samme indhold, ændres intet.
--   psql … -v import_key=… -v profil=… -v tekstform=raw -v vielsesform=klassisk -f tools/ny-udgave/opret-relationsprofil.sql
-- I prod kun af projektejeren og først efter et særskilt ja.
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('ny_udgave.noegle',:'import_key',true) IS NOT NULL AND set_config('ny_udgave.profil',:'profil',true) IS NOT NULL
   AND set_config('ny_udgave.tekstform',:'tekstform',true) IS NOT NULL AND set_config('ny_udgave.vielsesform',:'vielsesform',true) IS NOT NULL AS sat \gset
DO $profil$
DECLARE v_profil text:=current_setting('ny_udgave.profil'); v_tekstform text:=current_setting('ny_udgave.tekstform');
  v_vielsesform text:=current_setting('ny_udgave.vielsesform'); v_former jsonb:='{"relation.marriage":"v3"}'; v_kilde bigint;
  v private.relation_persona_profile%ROWTYPE;
BEGIN
  SELECT id INTO v_kilde FROM public.source WHERE import_key=current_setting('ny_udgave.noegle');
  IF NOT FOUND THEN RAISE EXCEPTION 'RELATIONSPROFIL_KILDE_MANGLER'; END IF;
  IF btrim(v_profil)='' OR v_tekstform NOT IN ('folded','raw') OR v_vielsesform NOT IN ('moderne','klassisk') THEN
    RAISE EXCEPTION 'RELATIONSPROFIL_UGYLDIG';
  END IF;
  LOCK TABLE private.relation_persona_profile IN SHARE ROW EXCLUSIVE MODE;
  -- Tekst- og sprogform gælder hele kilden: to profiler, der er uenige, ville give forskellige svar på samme vielse.
  IF EXISTS (SELECT 1 FROM private.relation_persona_profile WHERE source_id=v_kilde AND (text_form,vielsesform) IS DISTINCT FROM (v_tekstform,v_vielsesform)) THEN
    RAISE EXCEPTION 'RELATIONSPROFIL_FINDES_MED_ANDET_INDHOLD';
  END IF;
  SELECT * INTO v FROM private.relation_persona_profile WHERE profile=v_profil AND source_id=v_kilde;
  IF NOT FOUND THEN
    INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form,vielsesform)
    VALUES (v_profil,v_kilde,v_former,v_tekstform,v_vielsesform);
  ELSIF v.predicate_forms IS DISTINCT FROM v_former THEN
    RAISE EXCEPTION 'RELATIONSPROFIL_FINDES_MED_ANDET_INDHOLD';
  END IF;
END $profil$;
COMMIT;
