-- Opdigtede hjælpere til 7b L1b PR 3 (Task 15b): aktivér og skjul gennem de rigtige writere. Indlæses efter rygrad-fixture.sql,
-- hjaelpere.sql, person-fixture.sql og fortryd-hjaelpere.sql (og udskudt-fixture.sql, hvis ak_scenarie skal have en udskudt partner).
--
-- ak_scenarie(nr, poster): en import (pf_scenarie) hvor de angivne poster er skrevet af den rigtige person_from_persona-writer
-- (staged personer med kladde-narrativer; en post uden koordinat får ingen narrativ), og importen sættes til status »skrevet«
-- (genvej som de øvrige tests; red_import_skrevet har sin egen test). Giver pf_scenarie's JSON plus {personer: {nøgle: person_id}}.
CREATE FUNCTION pg_temp.ak_scenarie(p_nr integer,p_poster text[] DEFAULT ARRAY['a','b']) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; v_import uuid; v_res jsonb; v_k text; v_pers jsonb:='{}'::jsonb;
BEGIN
  s:=pg_temp.pf_scenarie(p_nr); v_import:=(s->>'import')::uuid;
  FOREACH v_k IN ARRAY p_poster LOOP
    -- Poster uden koordinat (c*, t) har eget slægtskort og ingen record-placering (person-fixturens specifikation).
    v_res:=pg_temp.pf_koer(v_import,'ak-'||p_nr||'-'||v_k,jsonb_build_array(
      CASE WHEN v_k ~ '^(c|t)' THEN pg_temp.pf_payload(s,v_k,jsonb_build_object('art','uden_koordinat','slaegt_id',(s->>'slaegt')::bigint,
                                     'noegle',s#>>ARRAY['records',v_k,'key']))
           ELSE pg_temp.pf_payload(s,v_k) END));
    v_pers:=v_pers||jsonb_build_object(v_k,(v_res#>>'{kvitteringer,0}')::bigint);
  END LOOP;
  -- Importens egen slægt oprettes inaktiv (importens slægt-writer; fixturen opretter den med standardstatus): sættes uden fangst.
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_import;
  RETURN s||jsonb_build_object('personer',v_pers);
END $$;

-- En overgang gennem de rigtige writere: autorisation, red_begin_import_overgang, writeren (elementet er autorisationens), finalize.
-- p_op: 'activate' | 'hide'. Giver writerens kvittering. Skal køre som redaktør i en READ COMMITTED-transaktion uden åben importbatch.
CREATE FUNCTION pg_temp.ak_overgang(p_import uuid,p_op text,p_tryk text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_op text:='import_'||p_op; v_key text:=(SELECT import_key FROM private.creation_import WHERE id=p_import);
  v_auth uuid; v_batch uuid; v_el text:=replace(v_op,'_','-')||':'||v_key; v_payload jsonb; v_res jsonb;
BEGIN
  v_auth:=pg_temp.ft_overgang_auth(p_import,v_op,p_tryk);
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(p_import,v_auth,pg_temp.ft_m(p_tryk),pg_temp.ft_p(p_tryk));
  IF p_op='activate' THEN
    v_res:=public.red_apply_reimport_import_activate(v_batch,v_el,v_payload);
  ELSE
    v_res:=public.red_apply_reimport_import_hide(v_batch,v_el,v_payload);
  END IF;
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN v_res;
END $$;

-- Som ak_overgang, men fejlen opsamles i en delransaktion, der rulles tilbage: giver fejlteksten (eller OK, hvis den lykkedes).
CREATE FUNCTION pg_temp.ak_forsoeg(p_import uuid,p_op text,p_tryk text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    PERFORM pg_temp.ak_overgang(p_import,p_op,p_tryk);
    RAISE EXCEPTION 'AK_RULLET_TILBAGE';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='AK_RULLET_TILBAGE' THEN RETURN 'OK'; END IF;
    RETURN SQLERRM;
  END;
END $$;

-- Hvad en læser (anon) kan se af importens personer: personer, publicerede biografiversioner og familiekilder.
CREATE FUNCTION pg_temp.ak_synligt(p_personer bigint[]) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true);
  SET LOCAL ROLE anon;
  SELECT jsonb_build_object(
    'person',(SELECT count(*) FROM public.person WHERE id=ANY(p_personer)),
    'offentlig',(SELECT count(*) FROM public.person WHERE id=ANY(p_personer) AND public.person_offentlig(id)),
    'bio',(SELECT count(*) FROM public.public_person_bio_source_versions(p_personer)),
    'fakta',(SELECT count(*) FROM public.public_person_facts(p_personer)),
    'narrative',(SELECT count(*) FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=ANY(p_personer))
  ) INTO v_res;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v_res;
END $$;

-- Bindingernes status for personernes record-narrativer (stigende person-id, kommasepareret); '' uden narrativer.
CREATE FUNCTION pg_temp.ak_status(p_personer bigint[]) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(b.status,',' ORDER BY n.subjekt_id,n.id),'')
    FROM public.narrative n JOIN private.narrative_record_publication b ON b.narrative_id=n.id
   WHERE n.subjekt_type='person' AND n.subjekt_id=ANY(p_personer)
$$;
-- Antal publiceringsevents (alle typer) for personernes narrativer.
CREATE FUNCTION pg_temp.ak_events(p_personer bigint[]) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM private.narrative_publication_event e JOIN public.narrative n ON n.id=e.narrative_id
   WHERE n.subjekt_type='person' AND n.subjekt_id=ANY(p_personer)
$$;

-- En importbatch med en udskudt ægtefælle (udskudt-fixturen) gjort til en skrevet import: udskyd_partner, batchen finaliseres,
-- importen sættes til »skrevet«. Giver udskudt_scenarie's JSON. Kræver udskudt-fixture.sql.
CREATE FUNCTION pg_temp.ak_udskudt(p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb;
BEGIN
  s:=pg_temp.udskudt_scenarie(p_nr);
  PERFORM private.udskyd_partner((s->>'fam')::bigint,(s->>'a')::bigint,1,'sikker',(s->>'int')::uuid);
  PERFORM public.red_finalize_import_batch((s->>'batch')::uuid);
  UPDATE private.creation_import SET status='skrevet' WHERE id=(s->>'import')::uuid;
  RETURN s;
END $$;

-- Task 15b fix 1 (B62): et scenarie med ALT en læser kan se: personer, narrativer, personfakta, en familie med børn, ægtefælle og vielse (family_marriage),
-- samt en personpost med navn og fødsel (fakta). Kræver fixturerne rygrad, hjaelpere, person, identitet, fakta, aegtefaelle, accept, familie,
-- fortryd-hjaelpere og denne fil. Importen sættes til »skrevet«, slægten til inaktiv. Giver s || {personer: {nøgle: id}, familie: id}.
-- p_boern: familiens børn (som standard to); et tomt array giver en familie med kun de to ægtefæller (16b fix 3, B63a).
CREATE FUNCTION pg_temp.ak_alt(p_nr integer,p_boern text[] DEFAULT ARRAY['fm-c1','fm-c2']) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; v_imp uuid; v_pers jsonb; p jsonb; v_fam bigint;
BEGIN
  s:=pg_temp.pf_scenarie(p_nr,0,true,pg_temp.fm_extra()||pg_temp.fk_extra()); v_imp:=(s->>'import')::uuid;
  v_pers:=pg_temp.fk_personer(s,'alt-s5-'||p_nr,ARRAY['fm-c1','fm-c2','fm-a','fk-a']);
  PERFORM pg_temp.fm_s3_flyt(s);
  PERFORM pg_temp.ag_koer(v_imp,'spouse_create','alt-sp-'||p_nr,jsonb_build_array(pg_temp.ag_create(s,'fm-a#1')));
  p:=pg_temp.fm_payload(s,'fm-a',1,p_boern,2,'fm-a#1');
  PERFORM pg_temp.fm_koer(v_imp,'alt-f-'||p_nr,jsonb_build_array(p));
  v_fam:=pg_temp.fm_familie(v_imp,pg_temp.fm_element(p));
  PERFORM pg_temp.fm_accept(s,'alt-acc-'||p_nr,'fm-a#1',p);
  PERFORM pg_temp.fm_vkoer(v_imp,'alt-v-'||p_nr,jsonb_build_array(pg_temp.fm_vpayload(s,'fm-a',1,'fm-a#1')));
  PERFORM pg_temp.fk_koer(v_imp,'alt-fk-'||p_nr,jsonb_build_array(pg_temp.fk_payload(s,'fk-a','navn'),pg_temp.fk_payload(s,'fk-a','fødsel')));
  UPDATE public.slaegt SET status='inactive' WHERE id=(s->>'slaegt')::bigint;
  UPDATE private.creation_import SET status='skrevet' WHERE id=v_imp;
  -- Ægtefællen fra spouse_create er importens eneste person, som S5 ikke har oprettet: tages med i personsættet (B62).
  v_pers:=v_pers||jsonb_build_object('fm-a#1',(SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
     WHERE w.import_id=v_imp AND w.tabel='person' AND w.op='INSERT'
       AND (w.pk->>'id')::bigint NOT IN (SELECT value::bigint FROM jsonb_each_text(v_pers)) LIMIT 1));
  RETURN s||jsonb_build_object('personer',v_pers,'familie',v_fam);
END $$;

-- Hvad en læser (anon) kan se af ALT importen har skrevet. Giver tællinger; slaegt og family er referencerækker (B62: offentlige efter design); det er også lineage, lineage_scheme og lineage_scheme_entry for slægten.
-- Familiefakta (fakta_familie) skriver L1b's writere ikke: tælleren er 0 i alle tilstande.
CREATE FUNCTION pg_temp.ak_flade(p_slaegt bigint,p_familie bigint,p_personer bigint[],p_anon boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true);
  IF p_anon THEN SET LOCAL ROLE anon; END IF;
  SELECT jsonb_build_object(
    'slaegt',(SELECT count(*) FROM public.slaegt WHERE id=p_slaegt),
    'family',(SELECT count(*) FROM public.family WHERE id=p_familie),
    'lineage',(SELECT count(*) FROM public.lineage WHERE slaegt_id=p_slaegt),
    'lineage_scheme',(SELECT count(*) FROM public.lineage_scheme WHERE slaegt_id=p_slaegt),
    'lineage_scheme_entry',(SELECT count(*) FROM public.lineage_scheme_entry WHERE slaegt_id=p_slaegt),
    'person',(SELECT count(*) FROM public.person WHERE id=ANY(p_personer)),
    'family_member',(SELECT count(*) FROM public.family_member WHERE family_id=p_familie OR person_id=ANY(p_personer)),
    'fakta_person',(SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=ANY(p_personer)),
    'fakta_familie',(SELECT count(*) FROM public.fact WHERE subjekt_type='family' AND subjekt_id=p_familie),
    'relation',(SELECT count(*) FROM public.relation WHERE (subjekt_type='person' AND subjekt_id=ANY(p_personer))
                  OR (objekt_type='person' AND objekt_id=ANY(p_personer))
                  OR (subjekt_type='family' AND subjekt_id=p_familie) OR (objekt_type='family' AND objekt_id=p_familie)),
    'narrative',(SELECT count(*) FROM public.narrative WHERE subjekt_type='person' AND subjekt_id=ANY(p_personer)),
    'haendelse',(SELECT count(*) FROM public.haendelse WHERE subjekt_type='person' AND subjekt_id=ANY(p_personer))
  ) INTO v_res;
  IF p_anon THEN RESET ROLE; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN v_res;
END $$;
