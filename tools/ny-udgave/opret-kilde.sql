-- Kilderækken til en ny udgave (spec 2026-12-24, pkt. 1). Kan køres igen: findes nøglen med samme indhold, ændres intet.
--   psql … -v import_key=… -v titel=… -v udgave=… -v aar=… -v sidekort_fil=… -f tools/ny-udgave/opret-kilde.sql
-- I prod kun af projektejeren og først efter et særskilt ja.
\set ON_ERROR_STOP on
\set sidekort `cat :'sidekort_fil'`
BEGIN;
SELECT set_config('ny_udgave.noegle',:'import_key',true) IS NOT NULL AND set_config('ny_udgave.titel',:'titel',true) IS NOT NULL
   AND set_config('ny_udgave.udgave',:'udgave',true) IS NOT NULL AND set_config('ny_udgave.aar',:'aar',true) IS NOT NULL
   AND set_config('ny_udgave.sidekort',:'sidekort',true) IS NOT NULL AS sat \gset
DO $kilde$
DECLARE v_noegle text:=current_setting('ny_udgave.noegle'); v_titel text:=current_setting('ny_udgave.titel');
  v_udgave text:=current_setting('ny_udgave.udgave'); v_aar smallint:=current_setting('ny_udgave.aar')::smallint;
  v_sidekort jsonb:=current_setting('ny_udgave.sidekort')::jsonb; v public.source%ROWTYPE;
BEGIN
  IF btrim(v_noegle)='' OR btrim(v_titel)='' OR btrim(v_udgave)='' OR v_aar NOT BETWEEN 1884 AND 2100 THEN
    RAISE EXCEPTION 'KILDE_UGYLDIG';
  END IF;
  -- private.sidekort_gyldigt godtager NULL (sider er trykte sider); en ny udgave skal have sit sidekort.
  IF v_sidekort IS NULL OR jsonb_typeof(v_sidekort)='null' OR NOT private.sidekort_gyldigt(v_sidekort) THEN
    RAISE EXCEPTION 'KILDE_SIDEKORT_UGYLDIGT';
  END IF;
  LOCK TABLE public.source IN SHARE ROW EXCLUSIVE MODE;
  SELECT * INTO v FROM public.source WHERE import_key=v_noegle;
  IF NOT FOUND THEN
    INSERT INTO public.source(slags,titel,udgave,aar,ekstern,import_key,sidekort)
    VALUES ('DAA-udgave',v_titel,v_udgave,v_aar,false,v_noegle,v_sidekort);
  ELSIF (v.slags,v.titel,v.udgave,v.aar,v.ekstern,v.sidekort) IS DISTINCT FROM ('DAA-udgave',v_titel,v_udgave,v_aar,false,v_sidekort) THEN
    RAISE EXCEPTION 'KILDE_FINDES_MED_ANDET_INDHOLD';
  END IF;
END $kilde$;
SELECT id AS kilde_id FROM public.source WHERE import_key=:'import_key';
COMMIT;
