-- KUN LÆSNING (7b L3, opgave 6). Finder på den lokale kopi det, serveren ville stoppe på i trinnene nyt_maal, person og forhold om målene, forslaget, personen
-- og selve forholdet, og svarer med hele listen på én gang. Køres af faktatillaeg_ark.py --leverance L3. Felter, perioder og navneformer læses af serverens
-- egne funktioner; de øvrige betingelser er de samme som i private.tillaeg_trin_nyt_maal og private.tillaeg_trin_forhold, og
-- tests/sql/test-tillaeg-l3-pakke.sh holder dem op mod de rigtige trin.
-- Listen er ikke alt. Ikke med: det, pakken selv stopper (målets lister, dækningen, forslagenes kilde og slags), det, der først findes under udgivelsen
-- (godkendelse, accept, lås og vækst), og serverens værn mod en fejl i dens egne rækker (binding, side på støtten, ændret person). Prøvekørslen fanger dem.
-- Variabel: fil = en privat JSON-fil {import_key, maal, tilstand, nye_maal:[{noegle,art,navn}], forhold:[{noegle,person_id,rule,forhold:[…]}]}.
-- Svaret rummer bogens ord: {konflikter:[{konflikt,noegle,nr,…}], linjer:[{noegle,nr,person_id,maal,rolle,periode,naevnt_som,citat}]}.
\set ON_ERROR_STOP on
\set ind `cat :'fil'`
BEGIN READ ONLY;
SELECT set_config('l3.ind',:'ind',true) \g /dev/null
DO $l3$
DECLARE
  v_ind jsonb:=current_setting('l3.ind')::jsonb; v_import private.creation_import%ROWTYPE; v_ud jsonb:='[]'; v_linjer jsonb:='[]';
  m jsonb; r jsonb; f jsonb; p jsonb; x record; v_nr integer; v_art text; v_maal bigint; v_maalnoegle text; v_navn text; v_tekst text; v_forslag record;
  v_rolle text; v_periode text; v_citat text; v_laest record; v_ider jsonb; v_gruppe bigint[]; v_planlagt jsonb:='[]'; v_her jsonb; v_grundlag text; v_kode text; v_poster uuid[];
  c_streg constant text:=U&'[\2010-\2015\2212]';   -- som i trinnet: i en periode regnes streger for ens
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE import_key=v_ind->>'import_key';
  IF NOT FOUND THEN RAISE EXCEPTION 'FAKTATILLAEG_ARK_KOPI_UENIG'; END IF;
  -- Kopien skal være den, bindingen er taget på.
  IF private.tillaeg_tilstand(v_ind->'maal',v_import.id)->>'samlet' IS DISTINCT FROM v_ind->>'tilstand' THEN RAISE EXCEPTION 'FAKTATILLAEG_ARK_KOPI_UENIG'; END IF;
  v_grundlag:=private.import_tillaeg_config(v_import.id)->>'grundlag';

  FOR m IN SELECT e FROM jsonb_array_elements(v_ind->'nye_maal') e LOOP
    v_navn:=m->>'navn';
    IF private.tillaeg_kort_tekst_ok(v_navn) IS NOT TRUE THEN
      v_ud:=v_ud||jsonb_build_object('konflikt','NYT_MAAL_NAVN_UGYLDIGT','art',m->'art','navn',v_navn);
    ELSIF m->>'noegle' IS DISTINCT FROM private.tillaeg_maal_noegle(m->>'art',v_navn) THEN
      v_ud:=v_ud||jsonb_build_object('konflikt','NYT_MAAL_NOEGLE','art',m->'art','navn',v_navn);
    END IF;
    SELECT jsonb_agg(y.id ORDER BY y.id) INTO v_ider FROM (SELECT 'gods' AS art,e.id,e.navn FROM public.estate e UNION ALL SELECT 'organisation',o.id,o.navn FROM public.organisation o) y
      WHERE y.art=m->>'art' AND private.tillaeg_maal_navneform(y.navn)=private.tillaeg_maal_navneform(v_navn);
    IF v_ider IS NOT NULL THEN v_ud:=v_ud||jsonb_build_object('konflikt','NYT_MAAL_FINDES','art',m->'art','navn',v_navn,'findes',v_ider); END IF;
    IF NOT jsonb_path_exists(v_ind->'forhold','$[*].forhold[*].maal.ny ? (@==$n)',jsonb_build_object('n',m->'noegle')) THEN
      v_ud:=v_ud||jsonb_build_object('konflikt','NYT_MAAL_UDEN_FORHOLD','art',m->'art','navn',v_navn);
    END IF;
  END LOOP;
  SELECT v_ud||coalesce(jsonb_agg(jsonb_build_object('konflikt','NYE_MAAL_SAMME_NAVN','art',y.art,'navne',y.navne)),'[]') INTO v_ud FROM (
    SELECT e->>'art' AS art,jsonb_agg(e->'navn') AS navne FROM jsonb_array_elements(v_ind->'nye_maal') e
    GROUP BY e->>'art',private.tillaeg_maal_navneform(e->>'navn') HAVING count(*)>1) y;

  FOR r IN SELECT e FROM jsonb_array_elements(v_ind->'forhold') e LOOP
    v_her:=jsonb_build_object('noegle',r->'noegle','person_id',r->'person_id');
    SELECT i.interpretation_kind,i.predicate,i.value,i.status,i.id,i.source_persona_id INTO v_forslag FROM private.interpretation_current i WHERE i.interpretation_key=(r->>'noegle')::uuid;
    v_tekst:=private.forhold_tekst(v_forslag.interpretation_kind,v_forslag.value);
    SELECT CASE g.value_kind WHEN 'forhold_gods' THEN 'estate' ELSE 'organisation' END INTO v_art FROM private.interpretation_promotion_rule_current g
      WHERE g.rule_key=r->>'rule' AND g.predicate=v_forslag.predicate AND g.interpretation_kind=v_forslag.interpretation_kind AND g.status='active'
        AND g.rule_mode='structural_relation' AND g.target_type='assertion';
    -- Forslaget og personen: det første, der er galt, siger nok.
    SELECT CASE
        WHEN v_tekst IS NULL THEN 'FORSLAG_VAERDI'
        WHEN v_art IS NULL THEN 'FORSLAG_REGEL'
        WHEN v_forslag.status='rejected' THEN 'FORSLAG_AFVIST'
        WHEN strpos(v_forslag.value::text,'█')>0 OR EXISTS (SELECT 1 FROM private.interpretation_promotion b WHERE b.interpretation_id=v_forslag.id
          AND b.target_type='assertion' AND private.assertion_binding_current(b.id)) THEN 'FORSLAG_DAEKKET'
        WHEN NOT EXISTS (SELECT 1 FROM public.person q WHERE q.id=(r->>'person_id')::bigint AND q.staged IS FALSE) THEN 'PERSON_UKENDT'
        WHEN EXISTS (SELECT 1 FROM public.person q WHERE q.id=(r->>'person_id')::bigint AND q.levende IS DISTINCT FROM false) THEN 'PERSON_IKKE_AFDOED'
        WHEN EXISTS (SELECT 1 FROM public.relation s WHERE s.subjekt_type='person' AND s.subjekt_id=(r->>'person_id')::bigint AND s.objekt_type='person'
          AND s.rolle='samme_som') THEN 'PERSON_ALIAS'
        WHEN v_grundlag IS NOT NULL AND NOT EXISTS (SELECT 1 FROM private.creation_import i JOIN private.creation_import_write w ON w.import_id=i.id
          WHERE i.import_key=v_grundlag AND w.tabel='person' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',r->'person_id')) THEN 'PERSON_FREMMED'
        -- En persona uden kobling til personen får et persontrin, og det tager kun tillæggets egne (TILLAEG_PERSONA_FREMMED).
        WHEN NOT EXISTS (SELECT 1 FROM private.source_persona_identity n WHERE n.source_persona_id=v_forslag.source_persona_id AND n.decision_status='accepted'
            AND n.canonical_person_id=(r->>'person_id')::bigint)
          AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import.id AND w.tabel='private.source_persona' AND w.op='INSERT'
            AND w.pk=jsonb_build_object('id',v_forslag.source_persona_id)) THEN 'PERSONA_FREMMED' END INTO v_kode;
    -- Støtten skal være forankret til personaens egen, ene post (TILLAEG_FORSLAG_FREMMED): samme opslag som i trinnet. Et anker, der er trukket tilbage, tæller ikke.
    IF v_kode IS NULL THEN
      SELECT ARRAY(SELECT DISTINCT q.id FROM private.source_persona_mention pm
        JOIN private.source_mention sm ON sm.id=pm.mention_id
        JOIN private.source_observation om ON om.id=sm.observation_id
        JOIN LATERAL (SELECT a.source_record_id FROM private.source_record_anchor_current a
                       WHERE a.occurrence_id=om.occurrence_id AND a.decision_status='accepted' OFFSET 0) a ON true
        JOIN private.source_record q ON q.id=a.source_record_id AND q.source_id=v_import.source_id
        WHERE pm.persona_id=v_forslag.source_persona_id AND pm.mention_role='primary') INTO v_poster;
      IF cardinality(v_poster) IS DISTINCT FROM 1 OR EXISTS (
        SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
         WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' AND (
           SELECT ao.decision_status FROM private.source_record_anchor_event ao
            WHERE ao.source_record_id=v_poster[1] AND ao.occurrence_id=o.occurrence_id ORDER BY ao.version DESC LIMIT 1) IS DISTINCT FROM 'accepted') THEN
        v_kode:='FORSLAG_FREMMED';
      END IF;
    END IF;
    IF v_kode IS NOT NULL THEN v_ud:=v_ud||(v_her||jsonb_build_object('konflikt',v_kode)); END IF;
    CONTINUE WHEN v_tekst IS NULL OR v_art IS NULL;
    v_gruppe:=ARRAY(SELECT g.pid FROM public._samme_som_gruppe((r->>'person_id')::bigint) g);

    FOR f,v_nr IN SELECT e,nr FROM jsonb_array_elements(r->'forhold') WITH ORDINALITY z(e,nr) ORDER BY nr LOOP
      v_her:=jsonb_build_object('noegle',r->'noegle','person_id',r->'person_id','nr',v_nr-1);
      v_maal:=(f#>>'{maal,id}')::bigint; v_maalnoegle:=coalesce(f#>>'{maal,ny}',v_art||':'||v_maal);
      IF v_maal IS NULL THEN
        SELECT e->>'navn' INTO v_navn FROM jsonb_array_elements(v_ind->'nye_maal') e WHERE e->>'noegle'=v_maalnoegle LIMIT 1;
        IF v_navn IS NULL THEN v_ud:=v_ud||(v_her||'{"konflikt":"NYT_MAAL_MANGLER"}'); END IF;
      ELSE
        IF v_art='estate' THEN SELECT e.navn INTO v_navn FROM public.estate e WHERE e.id=v_maal; ELSE SELECT o.navn INTO v_navn FROM public.organisation o WHERE o.id=v_maal; END IF;
        v_kode:=CASE
          WHEN NOT FOUND OR (v_ind#>ARRAY['maal',CASE v_art WHEN 'estate' THEN 'godser' ELSE 'organisationer' END] @> to_jsonb(v_maal)) IS NOT TRUE THEN 'MAAL_UKENDT'
          WHEN v_art='estate' AND EXISTS (SELECT 1 FROM public.estate e WHERE e.id=v_maal AND e.slags='ikke_gods') THEN 'MAAL_IKKE_GODS'
          WHEN v_art='estate' AND EXISTS (SELECT 1 FROM public.relation s WHERE s.subjekt_type='estate' AND s.subjekt_id=v_maal AND s.rolle='sammenlagt_i') THEN 'MAAL_SAMMENLAGT'
          WHEN EXISTS (SELECT 1 FROM private.creation_import_write w JOIN private.creation_import i ON i.id=w.import_id
            WHERE w.tabel=v_art AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_maal) AND i.id<>v_import.id AND i.status<>'fortrudt'
              AND i.vindue_lukket_at IS NULL AND (i.publiceret_at IS NULL OR i.publiceret_at+interval '14 days'>clock_timestamp())) THEN 'MAAL_I_ANDEN_IMPORT' END;
        IF v_kode IS NOT NULL THEN v_ud:=v_ud||(v_her||jsonb_build_object('konflikt',v_kode,'maal',v_maal,'navn',v_navn)); END IF;
      END IF;

      -- Ordene klippes af serverens egen funktion; et nej er dens kode.
      BEGIN
        v_kode:='ROLLE'; v_rolle:=CASE WHEN v_art='estate' THEN f#>>'{rolle,kode}' ELSE private.tillaeg_forhold_felt(f->'rolle',v_tekst) END;
        v_kode:='PERIODE'; v_periode:=CASE WHEN f->'periode'<>'null' THEN private.tillaeg_forhold_felt(f->'periode',v_tekst) END;
        v_kode:='CITAT'; v_citat:=private.tillaeg_forhold_felt(f->'citat',v_tekst);
      EXCEPTION WHEN raise_exception THEN
        v_ud:=v_ud||(v_her||jsonb_build_object('konflikt','FELT_'||v_kode,'server',SQLERRM));
        CONTINUE;
      END;
      v_linjer:=v_linjer||(v_her||jsonb_build_object('maal',coalesce(to_jsonb(v_maal),'"nyt"'),'navn',v_navn,'rolle',v_rolle,'periode',v_periode,'naevnt_som',f->'naevnt_som','citat',v_citat,'tekst',v_tekst));
      IF v_art='organisation' AND lower(v_rolle)=ANY(ARRAY['afbildet','samme_som','ikke_samme_som','hører_under','sammenlagt_i','gren_af','henviser_til','fejlpost_af'])
         OR v_art='estate' AND (v_rolle=ANY(ARRAY['ejer','medejer','panthaver','forpagter','lejer'])) IS NOT TRUE THEN
        v_ud:=v_ud||(v_her||jsonb_build_object('konflikt','ROLLE_UGYLDIG','rolle',v_rolle));
      END IF;
      SELECT * INTO v_laest FROM private.laes_periode(v_periode);
      IF v_periode IS NOT NULL AND (v_laest.status='omvendt' OR (v_laest.status IS DISTINCT FROM 'laest' AND v_periode !~ '[0-9]{3,4}')) THEN
        v_ud:=v_ud||(v_her||jsonb_build_object('konflikt','PERIODE_UGYLDIG','periode',v_periode));
      END IF;

      -- Det samme forhold: det, basen har (rollen og perioden nu, og hver påstands), og det, arket selv allerede har. Én og samme sammenligning.
      FOR x IN
        SELECT y.art,jsonb_agg(DISTINCT y.hvor) AS hvor FROM (
          SELECT 'FORHOLD_FINDES' AS art,to_jsonb(s.id) AS hvor,e.rolle,e.periode
            FROM public.relation s CROSS JOIN LATERAL (SELECT s.rolle,s.periode_raw
              UNION ALL SELECT coalesce(a.vaerdi_tekst,s.rolle),a.date_raw FROM public.assertion a WHERE a.target_type='relation' AND a.target_id=s.id) e(rolle,periode)
            WHERE s.subjekt_type='person' AND s.subjekt_id=ANY(v_gruppe) AND s.objekt_type=v_art AND s.objekt_id=v_maal
          UNION ALL SELECT 'FORHOLD_DOBBELT',e->'her',e->>'rolle',e->>'periode' FROM jsonb_array_elements(v_planlagt) e
            WHERE e->>'maal'=v_maalnoegle AND (e->>'person')::bigint=ANY(v_gruppe)) y
        WHERE private.tillaeg_maal_navneform(y.rolle)=private.tillaeg_maal_navneform(v_rolle)
          AND (coalesce(private.tillaeg_maal_navneform(regexp_replace(y.periode,c_streg,'-','g')),'')=coalesce(private.tillaeg_maal_navneform(regexp_replace(v_periode,c_streg,'-','g')),'')
            OR (v_laest.status='laest' AND EXISTS (SELECT 1 FROM private.laes_periode(y.periode) l WHERE l.status='laest'
              AND (l.start_min,l.start_max,l.end_min,l.end_max) IS NOT DISTINCT FROM (v_laest.start_min,v_laest.start_max,v_laest.end_min,v_laest.end_max))))
        GROUP BY y.art
      LOOP
        v_ud:=v_ud||(v_her||jsonb_build_object('konflikt',x.art,'navn',v_navn,'rolle',v_rolle,'periode',v_periode,'findes',x.hvor));
      END LOOP;
      v_planlagt:=v_planlagt||jsonb_build_object('maal',v_maalnoegle,'person',r->'person_id','rolle',v_rolle,'periode',v_periode,
        'her',jsonb_build_object('noegle',r->'noegle','nr',v_nr-1));
    END LOOP;
  END LOOP;
  PERFORM set_config('l3.svar',jsonb_build_object('konflikter',v_ud,'linjer',v_linjer)::text,true);
END $l3$;
SELECT current_setting('l3.svar');
ROLLBACK;
