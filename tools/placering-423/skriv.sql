-- #423 punkt 13: placerer posterne fra poster.json. Køres efter indlaes.sql i samme transaktion.
DO $pre$
DECLARE m jsonb:=current_setting('fix423.m')::jsonb; v_src bigint:=(m->>'source_id')::bigint; o record; v_n bigint;
BEGIN
  IF m->>'header_rule_version' IS DISTINCT FROM 'header-2018-20-v1' THEN RAISE EXCEPTION 'FIX423_PRE_REGEL'; END IF;
  -- Aldrig placeret før (genkørsel og kørsel efter en fortrydelse stopper her).
  IF EXISTS (SELECT 1 FROM fix423_post WHERE rp IS NOT NULL OR pp IS NOT NULL) THEN RAISE EXCEPTION 'FIX423_PRE_FASE'; END IF;
  IF (SELECT count(*) FROM private.source_rendition WHERE source_id=v_src AND content_sha256=m->>'rendition_sha256')<>1 THEN
    RAISE EXCEPTION 'FIX423_PRE_RENDITION'; END IF;
  SELECT * INTO o FROM fix423_oevrige_foer;
  IF o.antal<>(m#>>'{eksisterende,antal}')::bigint OR o.sha IS DISTINCT FROM m#>>'{eksisterende,sha256}' THEN
    RAISE EXCEPTION 'FIX423_PRE_EKSISTERENDE n=%', o.antal; END IF;
  -- Filen er præcis kildens uafklarede poster.
  SELECT count(*) INTO v_n FROM (
    SELECT person_id FROM private.legacy_placement_disposition_current WHERE source_id=v_src AND disposition='unresolved' AND is_current
    EXCEPT SELECT person_id FROM fix423_post) x;
  IF v_n<>0 OR EXISTS (SELECT 1 FROM fix423_post f WHERE NOT EXISTS (
       SELECT 1 FROM private.legacy_placement_disposition_current d WHERE d.source_id=v_src AND d.person_id=f.person_id
          AND d.disposition='unresolved' AND d.is_current)) THEN
    RAISE EXCEPTION 'FIX423_PRE_LEDGER'; END IF;
  IF EXISTS (SELECT 1 FROM public.person_lineage_membership l JOIN fix423_post f USING (person_id))
     OR EXISTS (SELECT 1 FROM public.person_slaegt_membership l JOIN fix423_post f USING (person_id)) THEN
    RAISE EXCEPTION 'FIX423_PRE_MEDLEMSKAB'; END IF;
  -- Hver overskrift findes med niveauets type.
  IF EXISTS (SELECT 1 FROM fix423_post f, jsonb_each_text(f.p->'header_ids') h
              WHERE NOT EXISTS (SELECT 1 FROM private.source_rendition rd
                JOIN private.source_observation ob ON ob.id=private.header_observation_uuid(rd.id,m->>'header_rule_version',
                                                                 split_part(h.value,':',2)::integer)
               WHERE rd.source_id=v_src AND rd.content_sha256=m->>'rendition_sha256' AND ob.observation_kind='header_'||h.key)) THEN
    RAISE EXCEPTION 'FIX423_PRE_OVERSKRIFT'; END IF;
  -- Felterne, som skrivefunktionen ellers tavst ville lade stå tomme: afsnitsstien er overskrifterne i niveauorden, og
  -- slægtledets trykte betegnelse er begyndelsen af overskriftens tekst.
  IF EXISTS (SELECT 1 FROM fix423_post f WHERE coalesce(f.p->>'printed_number','')='' OR coalesce(f.p->>'generation_label_raw','')=''
        OR f.p->'section_path' IS DISTINCT FROM (SELECT jsonb_agg(f.p->'header_ids'->>u.niveau ORDER BY u.nr)
             FROM unnest(ARRAY['linje','slaegtled','kuld','aegteskab']) WITH ORDINALITY u(niveau,nr) WHERE f.p->'header_ids' ? u.niveau)
        OR NOT EXISTS (SELECT 1 FROM private.source_rendition rd
             JOIN private.source_observation ob ON ob.id=private.header_observation_uuid(rd.id,m->>'header_rule_version',
                                                              split_part(f.p#>>'{header_ids,slaegtled}',':',2)::integer)
            WHERE rd.source_id=v_src AND rd.content_sha256=m->>'rendition_sha256'
              AND starts_with(ob.verbatim_text,f.p->>'generation_label_raw'))) THEN
    RAISE EXCEPTION 'FIX423_PRE_FELTER'; END IF;
  -- Kildens medlemskaber er i ro, så promotionen nedenfor kun kan omfatte posterne.
  IF private.placement_membership_not_current()<>0 OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(private.placement_membership_set(v_src)->'items') i
        WHERE i->>'reason_code' IN ('eligible','conflict')) THEN RAISE EXCEPTION 'FIX423_PRE_PREVIEW'; END IF;
END $pre$;

DO $skriv$
DECLARE m jsonb:=current_setting('fix423.m')::jsonb; v_src bigint:=(m->>'source_id')::bigint; v_regel text:=m->>'header_rule_version';
  v_rend uuid; r record; v_ids jsonb; v_rp uuid; v_pp uuid; v_faelles jsonb;
BEGIN
  SELECT id INTO v_rend FROM private.source_rendition WHERE source_id=v_src AND content_sha256=m->>'rendition_sha256';
  v_faelles:=jsonb_build_object('manifest_sha256',current_setting('fix423.sha'),'decided_by_name','#423 punkt 13');
  FOR r IN SELECT * FROM fix423_post ORDER BY record_key COLLATE "C" LOOP
    SELECT jsonb_object_agg(h.key, private.header_observation_uuid(v_rend,v_regel,split_part(h.value,':',2)::integer))
      INTO v_ids FROM jsonb_each_text(r.p->'header_ids') h;
    v_rp:=private.write_record_placement(r.record_id,r.entry_id,r.p,(v_ids->>'linje')::uuid,
      v_faelles||jsonb_build_object('rule_version',v_regel,'header_ids',v_ids,'basis','machine','record_key',r.record_key));
    v_pp:=private.write_persona_placement(r.persona_id,v_rp,r.basis_obs,
      v_faelles||jsonb_build_object('rule_version','placement-membership-v1','record_placement_id',v_rp));
    PERFORM private.record_legacy_disposition(r.person_id,v_src,'mapped',v_rp,
      v_faelles||jsonb_build_object('rule_version','placement-membership-v1'));
    UPDATE fix423_post SET rp=v_rp, pp=v_pp WHERE record_key=r.record_key;
  END LOOP;
END $skriv$;

-- Medlemskaber gennem redaktørens preview/promote (eget ændringssæt). Præcis posterne må være egnede.
SET LOCAL ROLE authenticated;
SELECT public.red_preview_placement_memberships(:src)::text AS pv \gset
RESET ROLE;
SELECT set_config('fix423.pv', :'pv', true) \g /dev/null
DO $mid$
DECLARE v jsonb:=current_setting('fix423.pv')::jsonb;
BEGIN
  IF (SELECT array_agg((i->>'persona_placement_id')::uuid ORDER BY i->>'persona_placement_id')
        FROM jsonb_array_elements(v->'items') i WHERE (i->>'eligible')::boolean)
       IS DISTINCT FROM (SELECT array_agg(pp ORDER BY pp::text) FROM fix423_post)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v->'items') i WHERE i->>'reason_code'='conflict') THEN
    RAISE EXCEPTION 'FIX423_MID_PREVIEW'; END IF;
END $mid$;
SET LOCAL ROLE authenticated;
SELECT public.red_promote_placement_memberships(:src, :'pv'::jsonb->>'preview_sha256') AS n_medlem \gset
RESET ROLE;

-- Revalidering: kun posterne må være blevet forældede, og kun dem, der var publiceret.
CREATE TEMP TABLE fix423_reval ON COMMIT DROP AS SELECT * FROM pg_temp.fix423_publicering() WHERE status='stale_published';
DO $mid2$ BEGIN
  IF EXISTS (SELECT 1 FROM fix423_reval WHERE record_key NOT IN (SELECT record_key FROM fix423_post)) THEN
    RAISE EXCEPTION 'FIX423_MID_ANDRE_FORAELDET'; END IF;
END $mid2$;
SELECT count(*) AS n_reval FROM fix423_reval \gset
GRANT SELECT ON fix423_reval TO authenticated;
SET LOCAL ROLE authenticated;
\o /dev/null
SELECT format('SELECT set_config(%L,%L,true), public.red_revalider_person_narrative_record(%s,%s,%L,%L)',
              'app.change_set_id','',person_id,:src,record_key,sha) FROM fix423_reval ORDER BY record_key COLLATE "C" \gexec
\o
RESET ROLE;
SELECT set_config('app.change_set_id','',true) \g /dev/null
SELECT pg_temp.fix423_laesere('efter') \g /dev/null

DO $post$
DECLARE m jsonb:=current_setting('fix423.m')::jsonb; v_src bigint:=(m->>'source_id')::bigint; v_uens text;
BEGIN
  IF (SELECT x::text FROM pg_temp.fix423_oevrige() x) IS DISTINCT FROM (SELECT x::text FROM fix423_oevrige_foer x) THEN
    RAISE EXCEPTION 'FIX423_POST_EKSISTERENDE'; END IF;
  IF EXISTS (SELECT 1 FROM fix423_pub_foer f FULL JOIN pg_temp.fix423_publicering() x USING (record_key,person_id)
              WHERE (f.status,f.eligibility,f.blokeret) IS DISTINCT FROM (x.status,x.eligibility,x.blokeret)) THEN
    RAISE EXCEPTION 'FIX423_POST_PUBLICERING'; END IF;
  IF EXISTS (SELECT 1 FROM private.legacy_placement_disposition_current WHERE source_id=v_src AND disposition='unresolved')
     OR EXISTS (SELECT 1 FROM fix423_post f WHERE NOT EXISTS (
          SELECT 1 FROM private.legacy_placement_disposition_current d WHERE d.source_id=v_src AND d.person_id=f.person_id
             AND d.disposition='mapped' AND d.is_current AND d.placement_id=f.rp)) THEN
    RAISE EXCEPTION 'FIX423_POST_LEDGER'; END IF;
  IF (SELECT count(*) FROM public.person_lineage_membership l JOIN fix423_post f USING (person_id)
       WHERE private.membership_is_current(l.person_id,l.lineage_id))<>(SELECT count(*) FROM fix423_post)
     OR private.placement_membership_not_current()<>0 THEN RAISE EXCEPTION 'FIX423_POST_MEDLEMSKAB'; END IF;
  IF private.placement_header_violations(v_src)<>0 THEN RAISE EXCEPTION 'FIX423_POST_OVERSKRIFT'; END IF;
  IF (SELECT count(*) FROM private.person_kilde_koordinat_beregn() k JOIN fix423_post f USING (person_id)
       WHERE k.source_id=v_src AND k.provenance_kind='placement')<>(SELECT count(*) FROM fix423_post) THEN
    RAISE EXCEPTION 'FIX423_POST_KOORDINAT'; END IF;
  -- Identitetskomponenter: uændret uden for posternes, og ingen ny linjekonflikt.
  IF EXISTS (SELECT 1 FROM (
        (SELECT k::text t, k.members, k.state FROM private.membership_component_states() k
          EXCEPT SELECT k::text, k.members, k.state FROM fix423_komp_foer k)
        UNION ALL
        (SELECT k::text, k.members, 'fjernet' FROM fix423_komp_foer k
          EXCEPT SELECT k::text, k.members, 'fjernet' FROM private.membership_component_states() k)) x
      WHERE x.state='conflict' OR NOT x.members && (SELECT array_agg(person_id) FROM fix423_post)) THEN
    RAISE EXCEPTION 'FIX423_POST_KOMPONENT'; END IF;
  v_uens:=pg_temp.fix423_uens('foer','efter');
  IF v_uens IS NOT NULL THEN RAISE EXCEPTION 'FIX423_POST_LAESERE %', v_uens; END IF;
END $post$;
SELECT count(*) AS n_post FROM fix423_post \gset
\echo FIX423_SKREVET poster=:n_post medlemskaber=:n_medlem revalideret=:n_reval
