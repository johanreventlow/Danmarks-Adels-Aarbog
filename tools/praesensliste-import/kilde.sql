-- Listens kilde og dens mærke i private.bogtekst_sletbar (#883), i én transaktion. Kan køres igen: findes begge, ændres intet. Mærket kan ikke fjernes, så en
-- kilde genbruges kun, når nøglen og alt indhold er listens eget. Køres af liste.py med noegle, titel, udgave, aar, grund og skriv=0|1. skriv=0 ruller tilbage.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL idle_in_transaction_session_timeout='60s';
SELECT set_config('liste.noegle',:'noegle',true),set_config('liste.titel',:'titel',true),set_config('liste.udgave',:'udgave',true),set_config('liste.aar',:'aar',true),
  set_config('liste.grund',:'grund',true) \g /dev/null
DO $kilde$
DECLARE v_noegle text:=current_setting('liste.noegle'); v_titel text:=current_setting('liste.titel'); v_udgave text:=current_setting('liste.udgave');
  v_aar smallint:=current_setting('liste.aar')::smallint; v public.source%ROWTYPE;
BEGIN
  LOCK TABLE public.source IN SHARE ROW EXCLUSIVE MODE;
  SELECT * INTO v FROM public.source WHERE import_key=v_noegle;
  IF NOT FOUND THEN
    -- En række uden nøgle kan være den samme liste, lagt ind i hånden; den skal et menneske se på. En række med en anden nøgle er en anden slægts liste i samme bind.
    IF EXISTS (SELECT 1 FROM public.source WHERE slags='præsensliste' AND udgave=v_udgave AND import_key IS NULL) THEN RAISE EXCEPTION 'LISTE_KILDE_UDEN_NOEGLE'; END IF;
    INSERT INTO public.source(slags,titel,udgave,aar,ekstern,import_key) VALUES ('præsensliste',v_titel,v_udgave,v_aar,false,v_noegle) RETURNING * INTO v;
  ELSIF (v.slags,v.titel,v.udgave,v.aar,v.ekstern) IS DISTINCT FROM ('præsensliste',v_titel,v_udgave,v_aar,false) THEN
    RAISE EXCEPTION 'LISTE_KILDE_ANDET_INDHOLD';
  END IF;
  INSERT INTO private.bogtekst_sletbar(source_id,grund) SELECT v.id,current_setting('liste.grund')
    WHERE NOT EXISTS (SELECT 1 FROM private.bogtekst_sletbar b WHERE b.source_id=v.id);
END $kilde$;
SELECT jsonb_build_object('kilde_id',s.id,'maerket',EXISTS (SELECT 1 FROM private.bogtekst_sletbar b WHERE b.source_id=s.id))::text FROM public.source s WHERE s.import_key=:'noegle';
\if :skriv
COMMIT;
\else
ROLLBACK;
\endif
