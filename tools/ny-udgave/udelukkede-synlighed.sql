-- Efter aktivering: kan en gæst eller et medlem se noget om dem i importen, der kan leve i dag?  Viser kun antal og navne på tabeller og funktioner.
-- Brug: psql -X -v import_key=… -v antal=<antal, der kan leve, efter bogens låste private liste> -v medlem=<uuid for et almindeligt medlem> -f tools/ny-udgave/udelukkede-synlighed.sql
-- Fejler, hvis bare én række om dem kan ses, og også, hvis de afdøde ikke kan ses: så er importen ikke aktiveret, og nul beviser intet.
--
-- Tabellerne findes i kataloget, ikke på en liste: hver tabel og visning i public, rollen må læse, og hver kolonne, der peger på en person, et
-- faktum, en relation, en påstand, en familie eller en biografi (fremmednøgle, `person_id` eller et par `<navn>_type`/`<navn>_id`).  Om dem er
-- deres egne rækker og de familier, de selv er gift i.  Læserfunktionerne kaldes hver for sig; kommer der en ny til, stopper tjekket.
-- Undtaget er rækken i `family`, som alle kan se for enhver familie (den har kun id og art), og den afdøde ægtefælles egen plads i den: ingen af dem
-- nævner den levende.  Alt andet om familien tæller med: vielsen, dens kilder og forbindelser.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SELECT set_config('us.key',:'import_key',true),set_config('us.antal',:'antal',true),set_config('us.medlem',:'medlem',true) \g /dev/null
DO $us$
DECLARE v_id uuid:=(SELECT id FROM private.creation_import WHERE import_key=current_setting('us.key')); v_alle bigint[]; v_l bigint[]; v_d bigint[]; v_rolle text; v_doede bigint; v_n bigint;
  v_om jsonb; v_fam bigint[]; v_fakta bigint[]; v_rel bigint[]; v_paa bigint[]; v_nar bigint[]; v_sql text[]; v_set text; v_fund text[]; v_ny text; v_side text; v_feed jsonb;
  c_kendte constant text[]:=ARRAY['public_family_sources','public_haendelse_feed','public_person_bio_source_versions','public_person_bio_source_versions_v2','public_person_facts',
    'public_ane_kreds','public_besiddelse_slaegter','public_navneliste','public_personvaaben','public_slaegt_udsnit','public_slaegt_udsnit_grundlag',
    'public_person_koordinater_for','public_person_kreds','public_person_source_coordinates','public_person_source_coordinates_samlet','public_slaegt_familier','public_slaegt_personer','public_slaegtsmedlemmer_uden_linje'];
BEGIN
  IF v_id IS NULL THEN RAISE EXCEPTION 'UDELUKKEDE_IMPORT_UKENDT'; END IF;
  v_alle:=private.import_personer(v_id);
  SELECT coalesce(array_agg(id) FILTER (WHERE levende),'{}'),coalesce(array_agg(id) FILTER (WHERE NOT levende),'{}') INTO v_l,v_d FROM public.person WHERE id=ANY(v_alle);
  IF cardinality(v_l)<>current_setting('us.antal')::integer THEN RAISE EXCEPTION 'UDELUKKEDE_ANTAL_AFVIGER: % levende i importen',cardinality(v_l); END IF;
  v_fam:=ARRAY(SELECT DISTINCT family_id FROM public.family_member WHERE person_id=ANY(v_l) AND lower(rolle)='partner');
  v_fakta:=ARRAY(SELECT id FROM public.fact WHERE (subjekt_type='person' AND subjekt_id=ANY(v_l)) OR (subjekt_type='family' AND subjekt_id=ANY(v_fam)));
  v_rel:=ARRAY(SELECT id FROM public.relation WHERE (subjekt_type='person' AND subjekt_id=ANY(v_l)) OR (objekt_type='person' AND objekt_id=ANY(v_l))
                                                 OR (subjekt_type='family' AND subjekt_id=ANY(v_fam)) OR (objekt_type='family' AND objekt_id=ANY(v_fam)));
  v_paa:=ARRAY(SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id=ANY(v_fakta)) OR (target_type='relation' AND target_id=ANY(v_rel)));
  v_nar:=ARRAY(SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=ANY(v_l)) OR (subjekt_type='family' AND subjekt_id=ANY(v_fam)));
  v_om:=jsonb_build_object('person',to_jsonb(v_l),'family',to_jsonb(v_fam),'fact',to_jsonb(v_fakta),'relation',to_jsonb(v_rel),'assertion',to_jsonb(v_paa),'narrative',to_jsonb(v_nar));

  FOREACH v_rolle IN ARRAY ARRAY['anon','authenticated'] LOOP
    SELECT string_agg(p.proname,', ') INTO v_ny FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname LIKE 'public\_%'
       AND has_function_privilege(v_rolle,p.oid,'EXECUTE') AND NOT p.proname=ANY(c_kendte);
    IF v_ny IS NOT NULL THEN RAISE EXCEPTION 'UDELUKKEDE_FUNKTION_UKENDT: %',v_ny; END IF;

    -- Én optælling pr. tabel; kun kolonner, rollen må læse.
    WITH tab AS (SELECT c.oid,c.relname FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind IN ('r','v','m','p')),
    kol AS (SELECT t.oid,t.relname,a.attname,a.attnum FROM tab t JOIN pg_attribute a ON a.attrelid=t.oid AND a.attnum>0 AND NOT a.attisdropped AND a.atttypid IN (20,23)
             WHERE has_column_privilege(v_rolle,t.oid,a.attnum,'SELECT')),
    peger AS (
      SELECT k.relname,format('%I=ANY(ARRAY(SELECT jsonb_array_elements_text($1->%L)::bigint))',k.attname,k.relname) AS h FROM kol k WHERE k.attname='id' AND v_om ? k.relname AND k.relname<>'family'
      UNION SELECT k.relname,format('%I=ANY(ARRAY(SELECT jsonb_array_elements_text($1->%L)::bigint))',k.attname,f.relname) FROM kol k
        JOIN pg_constraint x ON x.contype='f' AND x.conrelid=k.oid AND x.conkey=ARRAY[k.attnum] JOIN pg_class f ON f.oid=x.confrelid AND f.relnamespace='public'::regnamespace AND v_om ? f.relname
        AND NOT (k.relname='family_member' AND f.relname='family')
      UNION SELECT k.relname,format('%I=ANY(ARRAY(SELECT jsonb_array_elements_text($1->''person'')::bigint))',k.attname) FROM kol k WHERE k.attname='person_id'
      UNION SELECT k.relname,format('(%I IN (''person'',''family'',''fact'',''relation'',''assertion'',''narrative'') AND $1->(%I::text) @> to_jsonb(%I))',b.attname,b.attname,k.attname)
        FROM kol k JOIN pg_attribute b ON b.attrelid=k.oid AND b.attname=regexp_replace(k.attname,'_id$','_type') AND k.attname LIKE '%\_id' AND has_column_privilege(v_rolle,k.oid,b.attnum,'SELECT'))
    SELECT array_agg(format('SELECT count(*) FROM public.%I WHERE %s',relname,h) ORDER BY relname),string_agg(relname,',' ORDER BY relname) INTO v_sql,v_set
      FROM (SELECT relname,string_agg(h,' OR ' ORDER BY h) AS h FROM peger GROUP BY 1) y;

    PERFORM set_config('request.jwt.claim.sub',CASE v_rolle WHEN 'anon' THEN '' ELSE current_setting('us.medlem') END,true);
    PERFORM set_config('request.jwt.claims','',true);
    EXECUTE format('SET LOCAL ROLE %I',v_rolle);
    v_fund:='{}';
    FOR i IN 1..coalesce(cardinality(v_sql),0) LOOP
      EXECUTE v_sql[i] INTO v_n USING v_om;
      IF v_n>0 THEN v_fund:=v_fund||format('%s=%s',split_part(v_set,',',i),v_n); END IF;
    END LOOP;
    FOR v_ny,v_n IN
      SELECT 'person_offentlig()',(SELECT count(*) FROM unnest(v_l) l WHERE public.person_offentlig(l))
      UNION ALL SELECT 'entitet_offentlig()',(SELECT count(*) FROM unnest(v_l) l WHERE public.entitet_offentlig('person',l))
      UNION ALL SELECT 'person_daa_narrative_publication_allowed()',(SELECT count(*) FROM unnest(v_nar) l WHERE public.person_daa_narrative_publication_allowed(l) AND public.person_offentlig((SELECT n.subjekt_id FROM public.narrative n WHERE n.id=l)))
      UNION ALL SELECT 'public_person_bio_source_versions()',(SELECT count(*) FROM public.public_person_bio_source_versions(v_l))
      UNION ALL SELECT 'public_person_bio_source_versions_v2()',(SELECT count(*) FROM public.public_person_bio_source_versions_v2(v_l))
      UNION ALL SELECT 'public_person_facts()',(SELECT count(*) FROM public.public_person_facts(v_l))
      UNION ALL SELECT 'public_person_koordinater_for()',(SELECT count(*) FROM public.public_person_koordinater_for(v_l) x WHERE x.person_id=ANY(v_l))   -- sender også hver linjes synlige stifter med
      UNION ALL SELECT 'public_family_sources()',(SELECT count(*) FROM public.public_family_sources(v_fam))
      UNION ALL SELECT 'public_family_sources().counterpart',(SELECT count(*) FROM public.public_family_sources(ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_d))) x WHERE x.counterpart_person_id=ANY(v_l))
      UNION ALL SELECT 'public_person_source_coordinates()',(SELECT count(*) FROM public.public_person_source_coordinates() x WHERE x.person_id=ANY(v_l))
      UNION ALL SELECT 'public_person_source_coordinates_samlet()',(SELECT count(*) FROM jsonb_array_elements(public.public_person_source_coordinates_samlet()) x WHERE (x->>'person_id')::bigint=ANY(v_l))
      UNION ALL SELECT 'public_personvaaben()',(SELECT count(*) FROM (SELECT public.public_personvaaben() AS j) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.baerere[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.arvinger[*][0]') x) y WHERE y.x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_slaegt_personer()',(SELECT count(*) FROM jsonb_path_query(public.public_slaegt_personer(),'$.personer[*].id') x WHERE x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_slaegtsmedlemmer_uden_linje()',(SELECT count(*) FROM public.public_slaegtsmedlemmer_uden_linje() x WHERE x.person_id=ANY(v_l))
      UNION ALL SELECT 'public_slaegtsmedlemmer_uden_linje(levende)',(SELECT count(*) FROM public.public_slaegtsmedlemmer_uden_linje(v_l) x WHERE x.person_id=ANY(v_l))
      UNION ALL SELECT 'public_slaegt_personer().slaegter_uden_linje',(SELECT count(*) FROM jsonb_path_query(public.public_slaegt_personer(),'$.slaegter_uden_linje[*].person_id') x WHERE x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_slaegt_familier()',(SELECT count(*) FROM (SELECT public.public_slaegt_familier() AS j) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.familiemedlemmer[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.samme_som[*].*') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foedenavne.fakta[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foraeldre_ukendt.fakta[*].subjekt_id') x) y
          WHERE y.x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_person_kreds(levende)',(SELECT count(*) FROM unnest(v_l) l WHERE public.public_person_kreds(l) IS NOT NULL)
      UNION ALL SELECT 'public_person_kreds(afdoede)',(SELECT count(*) FROM (SELECT public.public_person_kreds(d) AS j FROM unnest(v_d) d) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.personer[*].id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.familiemedlemmer[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.koordinater[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.samme_som[*].*') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.slaegter_uden_linje[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foedenavne.fakta[*].subjekt_id') x) y WHERE y.x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_slaegt_udsnit()',(SELECT count(*) FROM (SELECT public.public_slaegt_udsnit(id) AS j FROM public.slaegt) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.personer[*].id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.familiemedlemmer[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.koordinater[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.samme_som[*].*') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.slaegter_uden_linje[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kant[*]') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.ider[*]') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kontrolraekker[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].objekt_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foedenavne.fakta[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foraeldre_ukendt.fakta[*].subjekt_id') x) y
          WHERE y.x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_slaegt_udsnit_grundlag()',(SELECT count(*) FROM (SELECT public.public_slaegt_udsnit_grundlag(id,NULL) AS j FROM public.slaegt) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.personer[*].id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.familiemedlemmer[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.koordinater[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.samme_som[*].*') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.slaegter_uden_linje[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kant[*]') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.ider[*]') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kontrolraekker[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].objekt_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foedenavne.fakta[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foraeldre_ukendt.fakta[*].subjekt_id') x) y
          WHERE y.x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_slaegt_udsnit(levende)',(SELECT count(*) FROM unnest(v_l) l WHERE public.public_slaegt_udsnit(p_person_id=>l) IS NOT NULL OR public.public_slaegt_udsnit_grundlag(NULL,l) IS NOT NULL)
      UNION ALL SELECT 'public_ane_kreds(levende)',(SELECT count(*) FROM unnest(v_l) l WHERE public.public_ane_kreds(ARRAY[l]) IS NOT NULL)
      UNION ALL SELECT 'public_ane_kreds(afdoede)',(SELECT count(*) FROM (SELECT public.public_ane_kreds(ARRAY[d]) AS j FROM unnest(v_d) d) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.personer[*].id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.familiemedlemmer[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.koordinater[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.samme_som[*].*') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.slaegter_uden_linje[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kant[*]') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.ider[*]') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kontrolraekker[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].objekt_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foedenavne.fakta[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foraeldre_ukendt.fakta[*].subjekt_id') x) y
          WHERE y.x::text::bigint=ANY(v_l))
      UNION ALL SELECT 'public_navneliste()',(SELECT count(*) FROM (SELECT public.public_navneliste(n) AS j FROM generate_series(0,(public.public_navneliste(0)->>'dele')::integer) n) s
          CROSS JOIN LATERAL (SELECT x FROM jsonb_path_query(s.j,'$.personer[*].id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.familiemedlemmer[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.koordinater[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.samme_som[*].*') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.slaegter_uden_linje[*].person_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kant[*]') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.ider[*]') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.kontrolraekker[*].person_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.postmarkeringer[*].objekt_id') x
            UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foedenavne.fakta[*].subjekt_id') x UNION ALL SELECT x FROM jsonb_path_query(s.j,'$.foraeldre_ukendt.fakta[*].subjekt_id') x) y
          WHERE y.x::text::bigint=ANY(v_l))
      -- public_besiddelse_slaegter() nævner kun besiddelser og slægter; en skjult ejer giver en tom liste (tests/sql/test-udsnit-622.sh).
    LOOP
      IF v_n>0 THEN v_fund:=v_fund||format('%s=%s',v_ny,v_n); END IF;
    END LOOP;
    v_side:=NULL; v_n:=0;
    LOOP   -- feedet hentes side for side som i appen
      v_feed:=public.public_haendelse_feed(v_side,200,2000);
      v_n:=v_n+(SELECT count(*) FROM jsonb_path_query(v_feed,'$.rows[*].subjekt_id') x WHERE x::text::bigint=ANY(v_l));
      v_side:=v_feed->>'naeste'; EXIT WHEN v_side IS NULL;
    END LOOP;
    IF v_n>0 THEN v_fund:=v_fund||format('public_haendelse_feed()=%s',v_n); END IF;
    v_doede:=(SELECT count(*) FROM public.person WHERE id=ANY(v_d));
    RESET ROLE;
    IF v_fund<>'{}' THEN RAISE EXCEPTION 'UDELUKKEDE_SYNLIGE: % ser: %',v_rolle,array_to_string(v_fund,', '); END IF;
    IF v_doede=0 THEN RAISE EXCEPTION 'UDELUKKEDE_IKKE_AKTIVERET: % ser ingen afdøde',v_rolle; END IF;
    RAISE NOTICE 'UDELUKKEDE_SYNLIGHED_OK % levende=% synlige=0 afdoede_synlige=% tabeller=% (%)',v_rolle,cardinality(v_l),v_doede,cardinality(v_sql),v_set;
  END LOOP;
END $us$;
ROLLBACK;
