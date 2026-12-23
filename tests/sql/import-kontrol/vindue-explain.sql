-- Måling af fortrydelsesvinduets opslag (7b L1b PR 3, Task 17, B60) på en syntetisk base med mange change_events. Kør på en tom base med skemaet:
--   psql -X -v ON_ERROR_STOP=1 -d <base> -f tests/sql/import-kontrol/vindue-explain.sql
-- Opdigtede data. Alt rulles tilbage. Skriver kun NOTICE-linjer (planen og tiden).
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
\ir fortryd-alt.sql
DO $m$
DECLARE s jsonb; v_imp uuid; v_p bigint; v_t timestamptz; v_lav bigint; v_plan text; v_r text; v_start timestamptz; v_ant bigint:=300000;
  v_cs0 bigint; v_hoej bigint;
BEGIN
  s:=pg_temp.ak_alt(95); v_imp:=(s->>'import')::uuid; v_p:=(s->'personer'->>'fk-a')::bigint;
  -- En million-skala historik EFTER importens skrivning (worst case: hele historikken ligger inden for opslagets interval): 300000 change_sets
  -- med 4 change_events hver (1,2 mio. rækker) på almindelige tabeller, ingen på importens rækker.
  SELECT max(id) INTO v_cs0 FROM public.change_set;
  INSERT INTO public.change_set(id,operation,summary,created_at)
    SELECT v_cs0+g,'syntetisk','opdigtet',clock_timestamp()+(g||' milliseconds')::interval FROM generate_series(1,v_ant) g;
  INSERT INTO public.change_event(change_set_id,seq,tabel,row_pk,op,foer,efter)
    SELECT v_cs0+g,k,(ARRAY['fact','relation','narrative','conclusion'])[k],jsonb_build_object('id',900000000+g*4+k),'UPDATE',
           jsonb_build_object('id',900000000+g*4+k),jsonb_build_object('id',900000000+g*4+k)
      FROM generate_series(1,v_ant) g, generate_series(1,4) k;
  ANALYZE public.change_set; ANALYZE public.change_event;
  RAISE NOTICE 'change_event: % rækker, change_set: % rækker',(SELECT count(*) FROM public.change_event),(SELECT count(*) FROM public.change_set);
  -- Hele vurderingen (worst case: opslagets interval dækker alle de syntetiske sæt).
  v_start:=clock_timestamp();
  PERFORM private.import_vindue_vurder(v_imp,false);
  RAISE NOTICE 'import_vindue_vurder (worst case, intervallet dækker alle sæt): % ms',round(extract(epoch FROM clock_timestamp()-v_start)*1000);
  -- Planen for change_event-opslaget. Funktionen finder (import-l1b-rester b) først kandidater med GIN-indekset ix_change_event_vindue; den
  -- gamle betingelse (PLAN nedenfor, den uændrede gennemgang) kører kun på dem. PLAN0 er kandidatopslaget (én nøgle) med samme interval.
  SELECT min(w.created_at) INTO v_t FROM private.creation_import_write w WHERE w.import_id=v_imp;
  SELECT min(cs.id) INTO v_lav FROM public.change_set cs WHERE cs.created_at>=v_t-interval '1 hour';
  FOR v_plan IN EXECUTE format($q$EXPLAIN (ANALYZE,BUFFERS,COSTS OFF,TIMING OFF) SELECT DISTINCT ON (c.id) c.id FROM public.change_event c
     WHERE (array_remove(ARRAY['t|'||c.tabel,c.tabel||'|'||(coalesce(c.efter,c.foer)->>'id'),
       'person|'||(coalesce(c.efter,c.foer)->>'person_id'),'fact|'||(coalesce(c.efter,c.foer)->>'fact_id'),
       'assertion|'||(coalesce(c.efter,c.foer)->>'assertion_id'),
       lower(coalesce(c.efter,c.foer)->>'subjekt_type')||'|'||(coalesce(c.efter,c.foer)->>'subjekt_id'),
       lower(coalesce(c.efter,c.foer)->>'objekt_type')||'|'||(coalesce(c.efter,c.foer)->>'objekt_id'),
       lower(coalesce(c.efter,c.foer)->>'target_type')||'|'||(coalesce(c.efter,c.foer)->>'target_id'),
       lower(coalesce(c.efter,c.foer)->>'kilde_type')||'|'||(coalesce(c.efter,c.foer)->>'kilde_id'),
       lower(coalesce(c.efter,c.foer)->>'maal_type')||'|'||(coalesce(c.efter,c.foer)->>'maal_id')],NULL)) @> ARRAY['person|1']
       AND c.change_set_id>=%s$q$,v_lav) LOOP
    RAISE NOTICE 'PLAN0: %',v_plan;
  END LOOP;
  -- Planen for den gamle betingelse (samme som i funktionen, med importens grænse).
  SELECT min(w.created_at) INTO v_t FROM private.creation_import_write w WHERE w.import_id=v_imp;
  SELECT min(cs.id) INTO v_lav FROM public.change_set cs WHERE cs.created_at>=v_t-interval '1 hour';
  RAISE NOTICE 'nedre grænse (change_set.id) = %, øvre = %',v_lav,(SELECT max(id) FROM public.change_set);
  FOR v_plan IN EXECUTE format($q$EXPLAIN (ANALYZE,BUFFERS,COSTS OFF,TIMING OFF) SELECT cs.created_at,ce.change_set_id,ce.tabel
      FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
     WHERE ce.change_set_id>=%s AND ce.tabel=ANY(%L::text[])
       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=%L AND w.tabel='change_set' AND w.op='INSERT'
                          AND w.pk=jsonb_build_object('id',ce.change_set_id))
       AND ((ce.tabel||'|'||coalesce(private.creation_import_pk(ce.tabel,coalesce(ce.efter,ce.foer))::text,''))=ANY(%L::text[]))
     ORDER BY cs.created_at,ce.change_set_id LIMIT 1$q$,v_lav,private.import_vindue_persontabeller(),v_imp,ARRAY['person|{"id":1}']) LOOP
    RAISE NOTICE 'PLAN: %',v_plan;
  END LOOP;
  -- Fristen er passeret (Task 17, fix-runde 1): opslaget afgrænses opad til sæt, der er ældre end fristen. (i) Alle de syntetiske sæt ligger EFTER
  -- fristen: intet læses. (ii) De 150000 ældste syntetiske sæt flyttes til før fristen: kun de læses (halvdelen), og planen vises.
  UPDATE private.creation_import_write SET created_at=clock_timestamp()-interval '20 days' WHERE import_id=v_imp;
  UPDATE private.creation_import SET publiceret_at=clock_timestamp()-interval '15 days' WHERE id=v_imp;
  v_start:=clock_timestamp();
  PERFORM private.import_vindue_vurder(v_imp,false);
  RAISE NOTICE '(i) frist passeret, alle sæt efter fristen: % ms',round(extract(epoch FROM clock_timestamp()-v_start)*1000);
  UPDATE public.change_set SET created_at=clock_timestamp()-interval '16 days' WHERE id>v_cs0 AND id<=v_cs0+150000;
  v_start:=clock_timestamp();
  PERFORM private.import_vindue_vurder(v_imp,false);
  RAISE NOTICE '(ii) frist passeret, halvdelen af sættene før fristen: % ms',round(extract(epoch FROM clock_timestamp()-v_start)*1000);
  SELECT max(cs.id) INTO v_hoej FROM public.change_set cs WHERE cs.created_at<clock_timestamp()-interval '1 day';
  SELECT min(cs.id) INTO v_lav FROM public.change_set cs WHERE cs.created_at>=clock_timestamp()-interval '20 days 1 hour';
  RAISE NOTICE 'grænser (ii): % <= change_set_id <= %',v_lav,v_hoej;
  FOR v_plan IN EXECUTE format($q$EXPLAIN (ANALYZE,BUFFERS,COSTS OFF,TIMING OFF) SELECT cs.created_at,ce.change_set_id,ce.tabel
      FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
     WHERE ce.change_set_id>=%s AND ce.change_set_id<=%s AND cs.created_at<clock_timestamp()-interval '1 day'
       AND ce.tabel=ANY(%L::text[])
       AND ((ce.tabel||'|'||coalesce(private.creation_import_pk(ce.tabel,coalesce(ce.efter,ce.foer))::text,''))=ANY(%L::text[]))
     ORDER BY cs.created_at,ce.change_set_id LIMIT 1$q$,v_lav,v_hoej,private.import_vindue_persontabeller(),ARRAY['person|{"id":1}']) LOOP
    RAISE NOTICE 'PLAN2: %',v_plan;
  END LOOP;
  UPDATE private.creation_import SET publiceret_at=NULL WHERE id=v_imp;
  -- Det typiske tilfælde: importen er ung (få sæt efter den): samme vurdering, intervallet er lille.
  DELETE FROM public.change_event WHERE change_set_id>v_cs0 AND change_set_id<=v_cs0+v_ant-100;
  DELETE FROM public.change_set WHERE id>v_cs0 AND id<=v_cs0+v_ant-100;
  v_start:=clock_timestamp();
  PERFORM private.import_vindue_vurder(v_imp,false);
  RAISE NOTICE 'import_vindue_vurder (100 sæt efter importen; tabellerne rummer stadig dødt rum): % ms',round(extract(epoch FROM clock_timestamp()-v_start)*1000);
END $m$;
ROLLBACK;
