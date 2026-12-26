-- Tilbagerulning af blokken slet-spaerring (#860 R39-56): red_slet_person og red_slet_person_preview får kroppene fra før, og
-- hjælpefunktionen fjernes. Ingen data røres. Skal køres i ÉN transaktion (psql -1). Apps, der kender `spaerring`, virker stadig.
CREATE OR REPLACE FUNCTION red_slet_person(p_person_id bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_facts bigint[]; v_rels bigint[]; v_contract_version integer; v_aarsag text;
BEGIN
  -- #152: serialize with the atomic narrative-record cutover before every
  -- existing delete lock. Publication history is append-only, so whole-person
  -- hard delete stays fail-closed until the retention/tombstone design exists.
  PERFORM pg_advisory_xact_lock_shared(
    hashtextextended('daa-narrative-record-contract',0)
  );
  v_contract_version:=public.narrative_record_contract_version();
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Review 37 D9: fortryd/slet-låsen (delt) lige efter kontraktlåsen og før alle andre låse, i samme orden som
  -- red_fortryd_change_set (kontrakt → fortryd/slet).
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  IF EXISTS (
    SELECT 1
      FROM private.narrative_publication_event event
      JOIN public.narrative narrative ON narrative.id=event.narrative_id
     WHERE narrative.subjekt_type='person'
       AND narrative.subjekt_id=p_person_id
  ) THEN
    RAISE EXCEPTION 'PERSON_HAR_NARRATIVE_PUBLICATION_HISTORY';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM private.guard_identity_mutation_snapshot();

  -- 2026-08-20: private.source_persona_identity(_event).canonical_person_id har FK mod person
  -- uden ON DELETE, og _event er append-only (kun BEFORE INSERT-trigger). Har personen én gang
  -- været mål for en ACCEPTERET kilde-identifikation, bærer den historiske event stadig id'et,
  -- og sletningen kan aldrig lykkes — heller ikke efter en tilbagetrækning. Vi afviser derfor
  -- tidligt med en forståelig fejl i stedet for at lade en rå FK-violation slippe ud midt i
  -- en halvt udført sletning. Den varige løsning er et arkitekturvalg; se docs/decisions.md.
  IF EXISTS (SELECT 1 FROM private.source_persona_identity_event
               WHERE canonical_person_id = p_person_id)
     OR EXISTS (SELECT 1 FROM private.source_persona_identity
               WHERE canonical_person_id = p_person_id) THEN
    RAISE EXCEPTION 'PERSON_HAR_KILDEIDENTITET: personen er mål for en accepteret kilde-identifikation, og beslutningssporet er uforanderligt. Sletning er ikke mulig — se docs/decisions.md om tombstone-valget.';
  END IF;

  PERFORM begin_change_set('red_slet_person', format('Slettede person %s', p_person_id), 'person', p_person_id);

  -- Fælles skriveorden med OCR-rettelsen: source/external-id → person → evidens.
  -- Sletningen må vente her, før den tager citation/assertion, ellers kan to transaktioner
  -- danne cyklussen external-id→citation / citation→external-id.
  PERFORM 1 FROM source s JOIN person_external_id pei ON pei.source_id=s.id
    WHERE pei.person_id=p_person_id ORDER BY s.id,pei.source_id FOR UPDATE OF s,pei;
  -- Review 37 R37P11-3 (ceremoni 2): lås hele samme_som-gruppen (stigende id, i ét kald), ikke kun P. Om P er offentlig,
  -- afhænger også af de andre medlemmers levende/privat (person_gruppe_skjult); uden låsen kunne red_set_privat på et
  -- medlem committe mellem tjekket og sletningen. Kanterne er stabile under samme_som_mutation-låsen ovenfor. Kun
  -- medlemmer, der findes: en kant til en manglende person gør gruppen skjult, og så afvises sletningen nedenfor.
  PERFORM private.lock_identity_people(ARRAY(
    WITH RECURSIVE grp(pid) AS (
      SELECT p_person_id
      UNION
      SELECT n.pid FROM grp g CROSS JOIN LATERAL (
        SELECT r.objekt_id FROM public.relation r
         WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=g.pid
        UNION ALL
        SELECT r.subjekt_id FROM public.relation r
         WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.objekt_id=g.pid
      ) n(pid))
    SELECT g.pid FROM grp g WHERE g.pid=p_person_id OR EXISTS (SELECT 1 FROM public.person p WHERE p.id=g.pid)));

  -- Review 37 P11: kun en offentlig person kan slettes, så det kan fortrydes. En offentlig person indgår ikke i nogen
  -- skjul-regel (family_offentlig skjuler for et IKKE-offentligt medlem, media_afbilder_skjult for en ikke-offentlig
  -- afbildet person eller familie, media_afbilder_privat for et privat medlem, person_gruppe_skjult for et levende
  -- eller privat gruppemedlem), så at fjerne den kan ikke gøre noget skjult offentligt: dens familier, billeder og
  -- samme_som-gruppe bliver højst mere skjulte. Fjernes derimod en ikke-offentlig person, bliver en familie med en
  -- offentlig partner offentlig (vielsen), et fællesbillede mister sin skjul-kobling, og en ældre udgaves registrering
  -- af samme nulevende bliver synlig. Og en ikke-offentlig persons oplysninger skal alligevel slettes helt
  -- (red_slet_person_helt): change_event-historikken, som gør denne sletning fortrydelig, bevarer dem ellers.
  -- Efter rollegaten (intet orakel for ikke-redaktører) og efter låsene: personrækkerne i hele samme_som-gruppen er
  -- låst FOR UPDATE (lock_identity_people, red_set_privat venter), og samme_som-mutationerne venter på advisory-låsen.
  -- Undtagelsen ruller også change_set'et tilbage.
  v_aarsag:=private.person_slet_aarsag(p_person_id);
  IF v_aarsag IS NOT NULL THEN
    RAISE EXCEPTION 'SLET_KRAEVER_SLET_HELT: % — personen er ikke offentlig, så den skal slettes helt (»Slet helt«), og det kan ikke fortrydes', v_aarsag
      USING ERRCODE='P0001';
  END IF;

  SELECT coalesce(array_agg(id),'{}') INTO v_facts FROM fact
    WHERE subjekt_type='person' AND subjekt_id=p_person_id;
  SELECT coalesce(array_agg(id),'{}') INTO v_rels FROM relation
    WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
       OR (objekt_type='person'  AND objekt_id=p_person_id)
       -- Task 8a: relationer til P's fakta skal også have evidensen ryddet før faktasletning.
       OR (subjekt_type='fact' AND subjekt_id = ANY(v_facts))
       OR (objekt_type='fact' AND objekt_id = ANY(v_facts));

  UPDATE profiles SET reventlow_person_id = NULL WHERE reventlow_person_id = p_person_id;

  DELETE FROM citation WHERE assertion_id IN (
    SELECT id FROM assertion WHERE (target_type='fact'     AND target_id = ANY(v_facts))
                                OR (target_type='relation' AND target_id = ANY(v_rels)));
  DELETE FROM conclusion WHERE (target_type='fact'     AND target_id = ANY(v_facts))
                            OR (target_type='relation' AND target_id = ANY(v_rels));
  DELETE FROM assertion  WHERE (target_type='fact'     AND target_id = ANY(v_facts))
                            OR (target_type='relation' AND target_id = ANY(v_rels));

  DELETE FROM note WHERE (target_type='person'   AND target_id=p_person_id)
                      OR (target_type='fact'     AND target_id = ANY(v_facts))
                      OR (target_type='relation' AND target_id = ANY(v_rels));

  -- 2026-08-20: private.narrative_record_publication har FK mod narrative(id) UDEN ON DELETE,
  -- så den blokerede sletningen for alle 551 narrativ-bundne 1939-personer. Bindingen siger
  -- »dette narrativ stammer fra denne kilderecord« — når narrativet går, er udsagnet
  -- meningsløst, så bindingen skal med. private.source_record røres derimod ALDRIG: at
  -- teksten står på siden er stadig sandt. Skema-kvalificeret, fordi SET search_path=public.
  DELETE FROM private.narrative_record_publication WHERE narrative_id IN (
    SELECT id FROM narrative WHERE subjekt_type='person' AND subjekt_id=p_person_id);
  DELETE FROM narrative          WHERE subjekt_type='person' AND subjekt_id=p_person_id;
  -- 2026-08-20: haendelse.relation_id/fact_id har FK uden ON DELETE. relation_id er en PÅVIST
  -- blokering: red_slet_person samler relationer hvor personen er subjekt ELLER objekt, mens
  -- hændelses-loaderen forankrer efter subjekt alene — en relation Q→P kan derfor bære en
  -- hændelse under Q's narrativ, som overlever når P slettes. fact_id tages med for symmetri
  -- (loaderen filtrerer i dag fakta til narrativets egen person, så den sti er ikke påvist).
  -- Hændelseslaget er regenererbart, og begge kolonner er skip-cols i versioneringen, så vi
  -- løsner ankeret i stedet for at slette en anden persons hændelse.
  UPDATE haendelse SET relation_id = NULL WHERE relation_id = ANY(v_rels);
  UPDATE haendelse SET fact_id     = NULL WHERE fact_id     = ANY(v_facts);

  DELETE FROM relation           WHERE id = ANY(v_rels);
  DELETE FROM fact               WHERE id = ANY(v_facts);
  DELETE FROM person_external_id WHERE person_id = p_person_id;
  DELETE FROM family_member      WHERE person_id = p_person_id;
  -- review 19 H2: slaegtsnavn_karantaene.person_id har ingen ON DELETE CASCADE — uden denne linje
  -- fejler sletningen for enhver person der har >1 distinkt effektivt efternavn (fan-out).
  DELETE FROM slaegtsnavn_karantaene WHERE person_id = p_person_id;
  -- 2026-08-20: samme klasse som H2 ovenfor — person_id er NOT NULL uden ON DELETE CASCADE,
  -- så et medlemskab blokerer sletningen. Et medlemskab uden sin person er meningsløst.
  DELETE FROM person_slaegt_membership   WHERE person_id = p_person_id;
  DELETE FROM person_lineage_membership  WHERE person_id = p_person_id;
  DELETE FROM person             WHERE id = p_person_id;
END $$;

CREATE OR REPLACE FUNCTION red_slet_person_preview(p_person_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE
  v_rels jsonb;
  v_nfacts int;
  v_nnarr int;
  v_nbind int;
  v_nmedlem int;
  v_nevents int;
  v_aarsag text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Review 37 P11: samme regel som afvisningen i red_slet_person, så klienten kan vælge vej før klikket.
  v_aarsag:=private.person_slet_aarsag(p_person_id);
  SELECT count(*) INTO v_nfacts FROM fact
    WHERE subjekt_type='person' AND subjekt_id=p_person_id;
  -- 2026-08-20: preview rapporterede kun fakta og relationer, så redaktøren kunne ikke se at
  -- en biografi og dens kildebinding fulgte med. Skema-kvalificeret (SET search_path=public).
  SELECT count(*) INTO v_nnarr FROM narrative
    WHERE subjekt_type='person' AND subjekt_id=p_person_id;
  SELECT count(*) INTO v_nbind FROM private.narrative_record_publication p
    JOIN narrative n ON n.id = p.narrative_id
    WHERE n.subjekt_type='person' AND n.subjekt_id=p_person_id;
  SELECT count(*) INTO v_nevents
    FROM private.narrative_publication_event event
    JOIN narrative n ON n.id=event.narrative_id
   WHERE n.subjekt_type='person' AND n.subjekt_id=p_person_id;
  SELECT (SELECT count(*) FROM person_slaegt_membership  WHERE person_id=p_person_id)
       + (SELECT count(*) FROM person_lineage_membership WHERE person_id=p_person_id)
    INTO v_nmedlem;
  SELECT coalesce(jsonb_agg(r), '[]'::jsonb) INTO v_rels FROM (
    SELECT rolle,
           CASE WHEN subjekt_type='person' AND subjekt_id=p_person_id
                THEN 'ud' ELSE 'ind' END AS retning,
           CASE WHEN subjekt_type='person' AND subjekt_id=p_person_id
                THEN objekt_id ELSE subjekt_id END AS modpart_id
    FROM relation
    WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
       OR (objekt_type='person'  AND objekt_id=p_person_id)
  ) r;
  RETURN jsonb_build_object(
    'antal_relationer', jsonb_array_length(v_rels),
    'antal_facts', v_nfacts,
    'antal_narrativer', v_nnarr,
    'antal_bindinger', v_nbind,
    'antal_medlemskaber', v_nmedlem,
    'antal_publication_events', v_nevents,
    'sletning_blokeret', v_nevents>0,
    -- Review 37 P11: kan_fortrydes = public.person_offentlig; ellers aarsag (private.person_slet_aarsag) og »Slet helt«.
    'kan_fortrydes', v_aarsag IS NULL,
    'aarsag', v_aarsag,
    'relationer', v_rels);
END $$;
DROP FUNCTION IF EXISTS private.person_slet_spaerring(bigint);
