-- KUN på generalprøvens lokale kopi; skriver, og rulles altid tilbage af koer-blok.zsh. Er visningscachen (person.visning_*) det, basen selv regner ud?
-- Et tillæg genberegner den for de personer, det rører, og stopper med TILLAEG_VISNING_AENDRET, hvis noget andet ændrer sig end det, arket viste. Er en
-- gammel række ude af trit, stopper udgivelsen derfor på noget, tillægget ikke har del i. Udskriver kun antal, aldrig navne, datoer eller id'er.
--   TK_GP_IKKE_KOPI  filen er kørt mod andet end generalprøvens kopi
--   TK_GP_VISNING    så mange personer får en anden visning, når den regnes ud igen
\set ON_ERROR_STOP on
DO $tk_visning$
DECLARE v_fejl integer; v_navn integer; v_dato integer; v_floruit integer; v_alle integer;
BEGIN
  IF inet_server_addr() IS NOT NULL OR current_database() !~ '_gp_[0-9]{14}$' THEN RAISE EXCEPTION 'TK_GP_IKKE_KOPI' USING ERRCODE = '55000'; END IF;
  CREATE TEMP TABLE tk_foer ON COMMIT DROP AS SELECT p.id, (SELECT jsonb_object_agg(e.key, e.value) FROM jsonb_each(to_jsonb(p)) e WHERE e.key LIKE 'visning\_%') AS v FROM public.person p;
  PERFORM public.regen_person_visning(id) FROM public.person;
  WITH x AS (SELECT f.v, (SELECT jsonb_object_agg(e.key, e.value) FROM jsonb_each(to_jsonb(p)) e WHERE e.key LIKE 'visning\_%') AS n FROM tk_foer f JOIN public.person p USING (id))
  SELECT count(*), count(*) FILTER (WHERE v IS DISTINCT FROM n),
         count(*) FILTER (WHERE (v->'visning_foedt', v->'visning_doed') IS DISTINCT FROM (n->'visning_foedt', n->'visning_doed')),
         count(*) FILTER (WHERE v->'visning_floruit' IS DISTINCT FROM n->'visning_floruit'),
         count(*) FILTER (WHERE v - ARRAY['visning_foedt', 'visning_doed', 'visning_floruit'] IS DISTINCT FROM n - ARRAY['visning_foedt', 'visning_doed', 'visning_floruit'])
    INTO v_alle, v_fejl, v_dato, v_floruit, v_navn FROM x;
  PERFORM set_config('tkddl.visning', format(E'ANTAL visning_personer %s\nANTAL visning_afviger %s\nANTAL visning_afviger_livsdatoer %s\nANTAL visning_afviger_floruit %s\nANTAL visning_afviger_navn_titel %s',
    v_alle, v_fejl, v_dato, v_floruit, v_navn), true);
END
$tk_visning$;
SELECT current_setting('tkddl.visning');
DO $tk_visning_dom$
BEGIN
  IF current_setting('tkddl.visning') !~ 'ANTAL visning_afviger 0\n' THEN
    RAISE EXCEPTION 'TK_GP_VISNING: %', substring(current_setting('tkddl.visning') FROM 'visning_afviger ([0-9]+)') USING ERRCODE = '55000'; END IF;
END
$tk_visning_dom$;
SELECT 'OK visning: cachen er den samme, når den regnes ud igen';
