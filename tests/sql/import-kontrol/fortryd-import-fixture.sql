-- Opdigtede hjælpere til 7b L1b PR 3 (Task 16b): fortrydelse af en hel import gennem de rigtige writere.
-- Kræver rygrad-, hjælpere-, fortryd-hjælpere- og aktiver-fixturen.

-- Previewet for importen (public.red_fortryd_import_preview), som redaktør.
CREATE FUNCTION pg_temp.fo_preview(p_import uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN RETURN public.red_fortryd_import_preview(p_import); END $$;

-- Autorisation til fortrydelsen med et valgt previewhash (importens tilstand lige nu i overgangselementet).
CREATE FUNCTION pg_temp.fo_auth(p_import uuid,p_tryk text,p_preview text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import);
BEGIN
  RETURN pg_temp.rygrad_autoriser(pg_temp.ft_m(p_tryk),p_preview,
    jsonb_build_object('person_creates',0,'source_evidence',0,'import_reverse',1),
    jsonb_build_object('import-reverse:'||v_key,pg_temp.ft_overgang_vaerdi(p_import)),p_import);
END $$;

-- Hele fortrydelsen: preview (eller et givet previewhash), autorisation, begin, writer, finalize. Giver writerens kvittering.
CREATE FUNCTION pg_temp.fo_fortryd(p_import uuid,p_tryk text,p_preview text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import); v_p text;
  v_auth uuid; v_batch uuid; v_el text; v_payload jsonb; v_res jsonb;
BEGIN
  -- m11 (16b fix-runde 3): fixturens ventende udskudte kontroller køres nu, så kun fortrydelsens egne står tilbage til »IMMEDIATE« før ROLLBACK.
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  v_p:=coalesce(p_preview,public.red_fortryd_import_preview(p_import)->>'preview_sha256');
  v_el:='import-reverse:'||v_key;
  v_auth:=pg_temp.fo_auth(p_import,p_tryk,v_p);
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(p_import,v_auth,pg_temp.ft_m(p_tryk),v_p);
  v_res:=public.red_apply_reimport_import_reverse(v_batch,v_el,v_payload);
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN v_res;
END $$;

-- Som fo_fortryd, men fejlen opsamles i en delransaktion, der altid rulles tilbage: giver OK eller fejlteksten.
CREATE FUNCTION pg_temp.fo_forsoeg(p_import uuid,p_tryk text,p_preview text DEFAULT NULL) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    PERFORM pg_temp.fo_fortryd(p_import,p_tryk,p_preview);
    RAISE EXCEPTION 'FO_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='FO_RULLET_TILBAGE' THEN RETURN 'OK'; END IF;
    RETURN SQLERRM;
  END;
END $$;

-- udskudt-fixturen skriver identitetsrækkerne for importens personer (p, p2) uden fangst; de føres på importens skriveliste, som
-- person_from_persona ville have gjort, så de hører til fortrydelsessættet. Kræver ak_udskudt's JSON.
CREATE FUNCTION pg_temp.fo_identitet_paa_liste(s jsonb) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen,after_sha256)
  SELECT (s->>'import')::uuid,(s->>'batch')::uuid,
         (SELECT max(seq) FROM private.creation_import_write WHERE batch_id=(s->>'batch')::uuid)+row_number() OVER (),
         x.tabel,x.pk,'INSERT','slettes',true,private.creation_import_after_sha(x.tabel,x.pk)
    FROM (SELECT 'private.source_persona_identity' AS tabel,jsonb_build_object('source_persona_id',i.source_persona_id) AS pk
            FROM private.source_persona_identity i WHERE i.canonical_person_id IN ((s->>'p')::bigint,(s->>'p2')::bigint)
          UNION ALL
          SELECT 'private.source_persona_identity_event',jsonb_build_object('id',e.id)
            FROM private.source_persona_identity_event e WHERE e.canonical_person_id IN ((s->>'p')::bigint,(s->>'p2')::bigint)) x;
END $$;

-- Antal rækker pr. tabel i importens nettosæt, som de står i databasen nu (til før/efter-sammenligning).
CREATE FUNCTION pg_temp.fo_antal(p_import uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN
  RETURN (SELECT coalesce(jsonb_object_agg(tabel,n),'{}'::jsonb)
    FROM (SELECT s.tabel,count(*) n FROM private.import_fortryd_saet(p_import) s WHERE s.raekke IS NOT NULL GROUP BY s.tabel) q);
END $$;

-- Antal logrækker af en op og en tabel på importens skriveliste.
CREATE FUNCTION pg_temp.fo_skriv(p_import uuid,p_tabel text,p_op text) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM private.creation_import_write w WHERE w.import_id=p_import AND w.tabel=p_tabel AND w.op=p_op
$$;

-- Afvigelsernes arter i et preview (sorteret, kommasepareret).
CREATE FUNCTION pg_temp.fo_arter(p_preview jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(DISTINCT a->>'art',',' ORDER BY a->>'art'),'') FROM jsonb_array_elements(p_preview->'afvigelser') a
$$;

-- Et sted og en navneform, som importen »har skrevet« (uden fangst, men ført på skrivelisten), til gruppernes indgående henvisninger.
CREATE FUNCTION pg_temp.fo_ejet_sted(p_import uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_batch uuid; v_pl bigint; v_nf bigint; v_seq bigint;
BEGIN
  SELECT w.batch_id,max(w.seq) INTO v_batch,v_seq FROM private.creation_import_write w WHERE w.import_id=p_import GROUP BY w.batch_id ORDER BY max(w.id) DESC LIMIT 1;
  INSERT INTO public.place(navn) VALUES ('Opdigtet Sted') RETURNING id INTO v_pl;
  INSERT INTO public.place_navneform(place_id,navneform,oprindelse) VALUES (v_pl,'Opdigtet Sted','import') RETURNING id INTO v_nf;
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen,after_sha256)
  VALUES (p_import,v_batch,v_seq+1,'place',jsonb_build_object('id',v_pl),'INSERT','slettes',true,
          private.creation_import_after_sha('place',jsonb_build_object('id',v_pl))),
         (p_import,v_batch,v_seq+2,'place_navneform',jsonb_build_object('id',v_nf),'INSERT','slettes',true,
          private.creation_import_after_sha('place_navneform',jsonb_build_object('id',v_nf)));
  RETURN jsonb_build_object('place',v_pl,'navneform',v_nf);
END $$;
