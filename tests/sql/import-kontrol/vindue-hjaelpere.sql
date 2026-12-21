-- Opdigtede hjælpere til 7b L1b PR 3 (Task 17): fortrydelsesvinduet og genåbning af en import. Kræver rygrad-, hjælpere-,
-- fortryd-hjælpere-, aktiver- og fortryd-import-fixturen (fortryd-alt.sql).

-- En redaktørs ændring af en person i et almindeligt change_set (et »fremmed« sæt: det står ikke på nogen imports skriveliste).
-- Giver sættets id. Sættet logger en change_event på personen (køn vendes: arbejdsværdien står uden for publiceringsreglerne), og
-- change_set-indstillingen nulstilles bagefter.
CREATE FUNCTION pg_temp.vi_fremmed(p_person bigint) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_cs bigint;
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  v_cs:=public.begin_change_set('vindue_test','opdigtet redaktørsæt');
  UPDATE public.person SET koen=CASE WHEN koen='ukendt' THEN 'mand' ELSE 'ukendt' END WHERE id=p_person;
  PERFORM set_config('app.change_set_id','',true);
  RETURN v_cs;
END $$;

-- Redaktørens tilbageføring af et fremmed sæt (red_fortryd_change_set med force).
CREATE FUNCTION pg_temp.vi_tilbagefoer(p_cs bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.red_fortryd_change_set(p_cs,true);
  PERFORM set_config('app.change_set_id','',true);
END $$;

-- Vinduesafvigelsens grund i et preview (NULL: ingen VINDUE_LUKKET).
CREATE FUNCTION pg_temp.vi_grund(p_preview jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT a->>'grund' FROM jsonb_array_elements(p_preview->'afvigelser') a WHERE a->>'art'='VINDUE_LUKKET' LIMIT 1
$$;

-- Importens registrerede vindue (kolonnerne) som jsonb.
CREATE FUNCTION pg_temp.vi_kolonner(p_import uuid) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('lukket',vindue_lukket_at IS NOT NULL,'grund',vindue_lukket_grund,'status',status,'koersel',koersel,
    'publiceret',publiceret_at IS NOT NULL) FROM private.creation_import WHERE id=p_import
$$;

-- ak_alt's skrivetrin (S5-personer, ægtefælle, familie, accept, vielse, fakta) kørt igen under en ny kørsel, efter en fortrydelse og en
-- genåbning (Task 17). Nøglerne (poster, personaer, vielser) er scenariets egne; det er godkendelsen og batchene, der er nye.
CREATE FUNCTION pg_temp.vi_alt_igen(s jsonb,p_tryk text,p_boern text[] DEFAULT ARRAY['fm-c1','fm-c2']) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_imp uuid:=(s->>'import')::uuid; v_pers jsonb; p jsonb; v_fam bigint;
BEGIN
  v_pers:=pg_temp.fk_personer(s,p_tryk||'-s5',ARRAY['fm-c1','fm-c2','fm-a','fk-a']);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create',p_tryk||'-sp',jsonb_build_array(pg_temp.ag_create(s,'fm-a#1')));
  p:=pg_temp.fm_payload(s,'fm-a',1,p_boern,2,'fm-a#1');
  PERFORM pg_temp.fm_koer(v_imp,p_tryk||'-f',jsonb_build_array(p));
  SELECT (w.pk->>'id')::bigint INTO v_fam FROM private.creation_import_write w
   WHERE w.import_id=v_imp AND w.tabel='family' AND w.op='INSERT' AND w.element_id=pg_temp.fm_element(p) ORDER BY w.id DESC LIMIT 1;
  PERFORM pg_temp.fm_accept(s,p_tryk||'-acc','fm-a#1',p);
  PERFORM pg_temp.fm_vkoer(v_imp,p_tryk||'-v',jsonb_build_array(pg_temp.fm_vpayload(s,'fm-a',1,'fm-a#1')));
  PERFORM pg_temp.fk_koer(v_imp,p_tryk||'-fk',jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn'),pg_temp.fk_payload(s,'fk-a','fødsel')));
  RETURN jsonb_build_object('personer',v_pers,'familie',v_fam);
END $$;
