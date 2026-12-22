-- import-l1b-rester (b): private.import_vindue_vurder med kandidatopslag via ix_change_event_vindue giver SAMME svar som basens krop (a76db943), og
-- tiden følger importens størrelse, ikke historikkens. Kør fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -f tests/sql/test-import-vindue-hurtig.sql
-- Alt er opdigtet og står i én transaktion, som rulles tilbage. Referencen (private.import_vindue_vurder_ref) er den gamle krop ordret;
-- hvert scenarie indsætter ét fremmed change_set med én hændelse, kræver ref = ny og det forventede udfald og fjerner det igen.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL client_min_messages = warning;
\ir import-kontrol/fortryd-alt.sql
SET LOCAL client_min_messages = notice;
CREATE FUNCTION private.import_vindue_vurder_ref(p_import_id uuid, p_fra_temp boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC' AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_t0 timestamptz; v_lav bigint; v_hoej bigint; v_noegler text[]; v_tabeller text[]; v_personer bigint[];
  v_vaek boolean; v_hit record; v_hit2 record; v_frem_t timestamptz; v_frist timestamptz; v_detalje jsonb:='{}'::jsonb;
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_FORTRYD_IMPORT_UKENDT'; END IF;
  IF v_import.vindue_lukket_at IS NOT NULL THEN
    RETURN jsonb_build_object('lukket',true,'grund',v_import.vindue_lukket_grund,'tidspunkt',v_import.vindue_lukket_at,'registreret',true);
  END IF;
  SELECT NULL::timestamptz AS t,NULL::bigint AS cs_id,NULL::text AS tabel INTO v_hit;
  SELECT NULL::timestamptz AS t,NULL::bigint AS cs_id INTO v_hit2;
  -- Sættets nøgler (offentlige tabeller, hvor change_event findes) og om en række i sættet er væk (en purge udefra: den skriver intet change_set).
  EXECUTE format('SELECT coalesce(array_agg(s.tabel||%L||s.pk::text) FILTER (WHERE s.tabel NOT LIKE %L),%L::text[]),
                         coalesce(array_agg(DISTINCT s.tabel) FILTER (WHERE s.tabel NOT LIKE %L),%L::text[]),
                         coalesce(bool_or(s.raekke IS NULL AND s.tabel NOT IN (%L,%L)),false)
                    FROM %s s','|','private.%','{}','private.%','{}','text_mention','slaegtsnavn_karantaene',
                 CASE WHEN p_fra_temp THEN 'pg_temp.ik_saet' ELSE 'private.import_fortryd_saet($1)' END)
    INTO v_noegler,v_tabeller,v_vaek USING p_import_id;
  v_personer:=private.import_personer(p_import_id);
  -- Fristen: 14 dage efter første publicering, også mens importen er skjult. Den beregnes FØR opslagene, fordi den begrænser dem opad: en
  -- fremmed ændring efter fristen kan ikke ændre udfaldet (grunden er 14_dage, hvad den end finder), så change_event læses kun frem til fristen.
  IF v_import.publiceret_at IS NOT NULL AND v_import.publiceret_at+interval '14 days'<=clock_timestamp() THEN
    v_frist:=v_import.publiceret_at+interval '14 days';
    SELECT max(cs.id) INTO v_hoej FROM public.change_set cs WHERE cs.created_at<v_frist;
  END IF;
  -- Nedre grænse for opslaget i change_set-id (B60). Ankeret er det LAVESTE change_set.id, hvis created_at ligger højst en time før importens
  -- første skrivning i den NUVÆRENDE kørsel (en genåbnet import har sine egne skrivninger fra den nye kørsel; kørsel 1's rækker er slettet af
  -- fortrydelsen). Planens »importens første egne change_set« er ikke et brugbart anker: begynder importen med batches, der ikke skriver
  -- et change_set (poster uden narrativ), ligger en redaktørs rettelse før det første egne sæt og ville blive overset. change_set.created_at er
  -- now() ved transaktionens begyndelse, skrivelistens created_at er clock_timestamp() på skrivetidspunktet, så sættet kan være ældre end
  -- skrivningen med hele transaktionens levetid; en time dækker det rigeligt (PostgREST's statement_timeout på 2 minutter gør en åben
  -- transaktion over en time umulig via API'et). change_set har ikke indeks på created_at, men tabellen er lille; change_event gennemsøges
  -- kun fra grænsen via indekset (change_set_id, seq).
  SELECT min(w.created_at) INTO v_t0 FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
   WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel;
  IF v_t0 IS NOT NULL THEN
    SELECT min(cs.id) INTO v_lav FROM public.change_set cs WHERE cs.created_at>=v_t0-interval '1 hour';
  END IF;
  IF v_lav IS NOT NULL AND (v_frist IS NULL OR v_hoej IS NOT NULL) THEN
    -- En fremmed change_event på en række i sættet, eller på en række, der hører til en af importens personer (et faktum, en relation, et
    -- medlemskab ...). Importens egne sæt (INSERT på change_set på skrivelisten, også skjulets reversaler) tæller ikke.
    SELECT cs.created_at AS t,ce.change_set_id AS cs_id,ce.tabel AS tabel INTO v_hit
      FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
     WHERE ce.change_set_id>=v_lav AND (v_hoej IS NULL OR ce.change_set_id<=v_hoej) AND (v_frist IS NULL OR cs.created_at<v_frist)
       AND ce.tabel=ANY(v_tabeller||private.import_vindue_persontabeller())
       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=p_import_id AND w.tabel='change_set' AND w.op='INSERT'
                          AND w.pk=jsonb_build_object('id',ce.change_set_id))
       AND ((ce.tabel||'|'||coalesce(private.creation_import_pk(ce.tabel,coalesce(ce.efter,ce.foer))::text,'')) = ANY(v_noegler)
            OR (ce.tabel=ANY(private.import_vindue_persontabeller())
                AND v_personer && private.import_fortryd_personer(ce.tabel,coalesce(ce.efter,ce.foer))))
     ORDER BY cs.created_at,ce.change_set_id LIMIT 1;
    -- En redaktørs narrativfortrydelse (eller anden publiceringshændelse) på en af importens narrativer under et sæt, importen ikke ejer.
    SELECT cs.created_at AS t,e.change_set_id AS cs_id INTO v_hit2
      FROM private.narrative_publication_event e JOIN public.change_set cs ON cs.id=e.change_set_id
     WHERE e.change_set_id>=v_lav AND (v_hoej IS NULL OR e.change_set_id<=v_hoej) AND (v_frist IS NULL OR cs.created_at<v_frist)
       AND e.narrative_id IN (SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
                               WHERE w.import_id=p_import_id AND w.tabel='narrative' AND w.op='INSERT')
       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=p_import_id AND w.tabel='change_set' AND w.op='INSERT'
                          AND w.pk=jsonb_build_object('id',e.change_set_id))
     ORDER BY cs.created_at,e.change_set_id LIMIT 1;
  END IF;
  v_frem_t:=least(v_hit.t,v_hit2.t,CASE WHEN v_vaek THEN clock_timestamp() END);
  IF v_hit.cs_id IS NOT NULL THEN v_detalje:=jsonb_build_object('change_set_id',v_hit.cs_id,'tabel',v_hit.tabel);
  ELSIF v_hit2.cs_id IS NOT NULL THEN v_detalje:=jsonb_build_object('change_set_id',v_hit2.cs_id,'tabel','private.narrative_publication_event');
  ELSIF v_vaek THEN v_detalje:=jsonb_build_object('raekke_vaek',true);
  END IF;
  IF v_frem_t IS NULL AND v_frist IS NULL THEN
    RETURN jsonb_build_object('lukket',false,'registreret',false);
  END IF;
  IF v_frist IS NOT NULL AND (v_frem_t IS NULL OR v_frist<v_frem_t) THEN
    RETURN jsonb_build_object('lukket',true,'grund','14_dage','tidspunkt',v_frist,'registreret',false,'detalje',jsonb_build_object('publiceret_at',v_import.publiceret_at));
  END IF;
  RETURN jsonb_build_object('lukket',true,'grund','fremmed_aendring','tidspunkt',v_frem_t,'registreret',false,'detalje',v_detalje);
END $$;
CREATE FUNCTION pg_temp.vd(p_imp uuid,p_navn text,p_tabel text,p_row jsonb,p_forvent boolean,p_egen boolean DEFAULT false) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE v_cs bigint; a jsonb; b jsonb;
BEGIN
  INSERT INTO public.change_set(operation,summary,created_at) VALUES ('syntetisk',p_navn,clock_timestamp()+interval '1 minute') RETURNING id INTO v_cs;
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer,efter) VALUES (v_cs,1,p_tabel,'{}','UPDATE',p_row,CASE WHEN p_navn LIKE '%foer' THEN NULL ELSE p_row END);
  IF p_egen THEN
    INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
    SELECT w.import_id,w.batch_id,'x',(SELECT max(seq)+1 FROM private.creation_import_write w2 WHERE w2.batch_id=w.batch_id),'change_set',jsonb_build_object('id',v_cs),'INSERT','audit',true
      FROM private.creation_import_write w WHERE w.import_id=p_imp ORDER BY w.id LIMIT 1;
  END IF;
  a:=private.import_vindue_vurder_ref(p_imp,false); b:=private.import_vindue_vurder(p_imp,false);
  IF a IS DISTINCT FROM b OR (p_forvent IS NOT NULL AND (a->>'lukket')::boolean IS DISTINCT FROM p_forvent) THEN
    RAISE EXCEPTION 'DIFF %: ref=% ny=% forvent=%',p_navn,a,b,p_forvent;
  END IF;
  RAISE NOTICE 'ens % lukket=% detalje=%',p_navn,a->>'lukket',a->'detalje';
  DELETE FROM public.change_event WHERE change_set_id=v_cs;
  IF p_egen THEN DELETE FROM private.creation_import_write WHERE tabel='change_set' AND pk=jsonb_build_object('id',v_cs); END IF;
  DELETE FROM public.change_set WHERE id=v_cs;
END $f$;
DO $m$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_fact bigint; v_ass bigint; v_fam bigint; v_nar bigint; v_start timestamptz; v_cs0 bigint;
  a jsonb; b jsonb; v_t1 numeric; v_t2 numeric; v_antal integer;
BEGIN
  s:=pg_temp.ak_alt(95); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  SELECT id INTO v_fact FROM public.fact WHERE lower(subjekt_type)='person' AND subjekt_id=v_p LIMIT 1;
  SELECT id INTO v_ass FROM public.assertion WHERE lower(target_type)='fact' AND target_id=v_fact LIMIT 1;
  SELECT family_id INTO v_fam FROM public.family_member WHERE person_id=v_p LIMIT 1;
  RAISE NOTICE 'p=% fact=% ass=% fam=% saet=% personer=%',v_p,v_fact,v_ass,v_fam,(SELECT count(*) FROM private.import_fortryd_saet(v_imp)),cardinality(private.import_personer(v_imp));
  a:=private.import_vindue_vurder_ref(v_imp,false); b:=private.import_vindue_vurder(v_imp,false);
  IF a IS DISTINCT FROM b THEN RAISE EXCEPTION 'DIFF start: % %',a,b; END IF;
  RAISE NOTICE 'ens start %',a;
  PERFORM pg_temp.vd(v_imp,'person_egen_raekke','person',jsonb_build_object('id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'person_egen_raekke_foer','person',jsonb_build_object('id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'fremmed_person','person',jsonb_build_object('id',-5),false);
  PERFORM pg_temp.vd(v_imp,'nyt_faktum_paa_importperson','fact',jsonb_build_object('id',888888801,'subjekt_type','person','subjekt_id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'nyt_faktum_type_med_stort','fact',jsonb_build_object('id',888888802,'subjekt_type','Person','subjekt_id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'faktum_fremmed_person','fact',jsonb_build_object('id',888888803,'subjekt_type','person','subjekt_id',-5),false);
  PERFORM pg_temp.vd(v_imp,'faktum_i_saettet','fact',jsonb_build_object('id',v_fact),true);
  PERFORM pg_temp.vd(v_imp,'ny_paastand_paa_importfaktum','assertion',jsonb_build_object('id',888888804,'target_type','fact','target_id',v_fact),true);
  PERFORM pg_temp.vd(v_imp,'ny_konklusion_paa_importfaktum','conclusion',jsonb_build_object('id',888888805,'target_type','fact','target_id',v_fact),true);
  IF v_ass IS NOT NULL THEN
    PERFORM pg_temp.vd(v_imp,'nyt_citat_paa_importpaastand','citation',jsonb_build_object('id',888888806,'assertion_id',v_ass),true);
    PERFORM pg_temp.vd(v_imp,'konklusion_paa_paastand','conclusion',jsonb_build_object('id',888888816,'target_type','assertion','target_id',v_ass),true);
  END IF;
  PERFORM pg_temp.vd(v_imp,'citat_fremmed','citation',jsonb_build_object('id',888888807,'assertion_id',-7),false);
  IF v_fam IS NOT NULL THEN
    PERFORM pg_temp.vd(v_imp,'familie_med_importperson','family',jsonb_build_object('id',v_fam),true);
    PERFORM pg_temp.vd(v_imp,'faktum_paa_familie','fact',jsonb_build_object('id',888888808,'subjekt_type','family','subjekt_id',v_fam),true);
  END IF;
  PERFORM pg_temp.vd(v_imp,'medlemskab_ny_familie','family_member',jsonb_build_object('family_id',-9,'person_id',v_p,'rolle','barn'),true);
  PERFORM pg_temp.vd(v_imp,'eksternt_id','person_external_id',jsonb_build_object('person_id',v_p,'source_id',-3),true);
  PERFORM pg_temp.vd(v_imp,'relation_objekt','relation',jsonb_build_object('id',888888809,'subjekt_type','estate','subjekt_id',-4,'objekt_type','person','objekt_id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'relation_fremmed','relation',jsonb_build_object('id',888888810,'subjekt_type','estate','subjekt_id',-4,'objekt_type','person','objekt_id',-5),false);
  PERFORM pg_temp.vd(v_imp,'omtale_maal','text_mention',jsonb_build_object('kilde_type','narrative','kilde_id',-11,'maal_type','person','maal_id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'stedform_importfaktum','fact_stedform',jsonb_build_object('fact_id',v_fact),true);
  PERFORM pg_temp.vd(v_imp,'narrativ_paa_importperson','narrative',jsonb_build_object('id',888888811,'subjekt_type','person','subjekt_id',v_p),true);
  PERFORM pg_temp.vd(v_imp,'egen_change_set_taeller_ikke','fact',jsonb_build_object('id',888888812,'subjekt_type','person','subjekt_id',v_p),false,true);
  PERFORM pg_temp.vd(v_imp,'tabel_uden_for_listen','estate',jsonb_build_object('id',888888813),false);
  -- narrativ med omtale af importpersonen (levende text_mention): fremmed narrativ, fremmed subjekt.
  SELECT n.id INTO v_nar FROM public.narrative n WHERE NOT (lower(n.subjekt_type)='person' AND n.subjekt_id=ANY(private.import_personer(v_imp))) LIMIT 1;
  IF v_nar IS NULL THEN
    RAISE NOTICE 'ingen fremmed narrativ i fixturen: narrativ-omtale springes over';
  ELSE
    PERFORM pg_temp.vd(v_imp,'fremmed_narrativ_uden_omtale','narrative',jsonb_build_object('id',v_nar,'subjekt_type','estate','subjekt_id',-4),false);
    SET LOCAL session_replication_role=replica;
    INSERT INTO public.text_mention(kilde_type,kilde_id,maal_type,maal_id) VALUES ('narrative',v_nar,'person',v_p);
    SET LOCAL session_replication_role=origin;
    PERFORM pg_temp.vd(v_imp,'fremmed_narrativ_med_omtale','narrative',jsonb_build_object('id',v_nar,'subjekt_type','estate','subjekt_id',-4),true);
  END IF;
  SET LOCAL session_replication_role=replica;
  INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (-77,v_p,'barn');
  INSERT INTO public.text_mention(kilde_type,kilde_id,maal_type,maal_id) VALUES ('narrative',-88,'person',v_p);
  SET LOCAL session_replication_role=origin;
  a:=private.import_vindue_vurder_ref(v_imp,false); b:=private.import_vindue_vurder(v_imp,false);
  IF a IS DISTINCT FROM b THEN RAISE EXCEPTION 'DIFF efter levende rækker: % %',a,b; END IF;
  RAISE NOTICE 'ens efter levende rækker %',a;
  IF NOT (a->>'lukket')::boolean THEN
    PERFORM pg_temp.vd(v_imp,'familie_med_importperson','family',jsonb_build_object('id',-77),true);
    PERFORM pg_temp.vd(v_imp,'familie_uden_importperson','family',jsonb_build_object('id',-78),false);
    PERFORM pg_temp.vd(v_imp,'faktum_paa_familie','fact',jsonb_build_object('id',888888808,'subjekt_type','family','subjekt_id',-77),true);
    PERFORM pg_temp.vd(v_imp,'fremmed_narrativ_med_omtale','narrative',jsonb_build_object('id',-88,'subjekt_type','estate','subjekt_id',-4),true);
    PERFORM pg_temp.vd(v_imp,'fremmed_narrativ_uden_omtale','narrative',jsonb_build_object('id',-89,'subjekt_type','estate','subjekt_id',-4),false);
    PERFORM pg_temp.vd(v_imp,'omtale_kilde_narrativ','text_mention',jsonb_build_object('kilde_type','narrative','kilde_id',-88,'maal_type','estate','maal_id',-4),NULL);
  END IF;
  -- Skala: først 50.000 sæt, så 200.000 sæt (fire hændelser pr. sæt, ingen træf), alle efter importen. ANALYZE change_set FØR hændelserne
  -- indsættes: ellers genbruger fremmednøglekontrollen en plan fra den tomme tabel.
  SELECT max(id) INTO v_cs0 FROM public.change_set;
  ANALYZE public.change_set;
  FOR v_antal IN SELECT unnest(ARRAY[50000,150000]) LOOP
    INSERT INTO public.change_set(id,operation,summary,created_at)
      SELECT v_cs0+g,'syntetisk','opdigtet',clock_timestamp()+(g||' milliseconds')::interval FROM generate_series(1,v_antal) g;
    INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer,efter)
      SELECT v_cs0+g,k,(ARRAY['fact','relation','narrative','conclusion'])[k],jsonb_build_object('id',900000000+g*4+k),'UPDATE',
             jsonb_build_object('id',900000000+g*4+k),jsonb_build_object('id',900000000+g*4+k)
        FROM generate_series(1,v_antal) g, generate_series(1,4) k;
    ANALYZE public.change_set; ANALYZE public.change_event;
    v_cs0:=v_cs0+v_antal;
    b:=private.import_vindue_vurder(v_imp,false);   -- varm op (planen)
    v_start:=clock_timestamp(); b:=private.import_vindue_vurder(v_imp,false);
    IF v_t1 IS NULL THEN v_t1:=extract(epoch FROM clock_timestamp()-v_start); ELSE v_t2:=extract(epoch FROM clock_timestamp()-v_start); END IF;
    IF (b->>'lukket')::boolean THEN RAISE EXCEPTION 'TEST_FAILED: skala_ingen_traef — vinduet er lukket: %',b; END IF;
  END LOOP;
  RAISE NOTICE 'vindue_skala: 50.000 sæt % s, 200.000 sæt % s',round(v_t1,2),round(v_t2,2);
  IF v_t2>=10 OR v_t2>3*v_t1+1 THEN
    RAISE EXCEPTION 'TEST_FAILED: vindue_tid_foelger_ikke_historikken — 50.000 sæt % s, 200.000 sæt % s',v_t1,v_t2;
  END IF;
  RAISE NOTICE 'OK vindue_tid_foelger_ikke_historikken';
  -- Et træf sidst i historikken: samme svar som referencen (fremmed_aendring med netop det sæt).
  INSERT INTO public.change_set(id,operation,summary,created_at) VALUES (v_cs0+1,'syntetisk','traef',clock_timestamp()+interval '2 hours');
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer,efter)
    VALUES (v_cs0+1,1,'assertion','{}','INSERT',NULL,jsonb_build_object('id',888888820,'target_type','fact','target_id',v_fact));
  b:=private.import_vindue_vurder(v_imp,false); a:=private.import_vindue_vurder_ref(v_imp,false);
  IF a IS DISTINCT FROM b OR b->>'grund' IS DISTINCT FROM 'fremmed_aendring' OR (b#>>'{detalje,change_set_id}')::bigint IS DISTINCT FROM v_cs0+1 THEN
    RAISE EXCEPTION 'TEST_FAILED: vindue_traef_sidst — ref % ny %',a,b;
  END IF;
  RAISE NOTICE 'OK vindue_traef_sidst';
END $m$;
ROLLBACK;
