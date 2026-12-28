-- import-maaling: private.assertion_binding_current(uuid) skal svare præcis som før, men slå promotionens ene fortolkning op i stedet for at sortere
-- hele fortolkningstabellen. Den gamle krop står ordret i fixtures/binding-gaeldende.sql (md5 = prods før blokken) og køres på de samme rækker:
--   udfald    ét svar pr. gren af betingelsen (gældende, forældet, afvist, uden promotion, ukendt id, flere fortolkninger m.fl.), og gammel = ny
--   maengde   gammel = ny for en stikprøve af promotions i en fyldt tabel
--   opslag    ny krop læser få rækker, uanset hvor mange fortolkninger der er (rød mod den gamle krop)
-- Kun opdigtede data. Én transaktion, der rulles tilbage. Kør: psql -v ON_ERROR_STOP=1 -f tests/sql/test-binding-gaeldende.sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL client_min_messages=notice;
\ir fixtures/binding-gaeldende.sql

-- udfald: hvert svar er det forventede, og den gamle krop svarer det samme.
DO $udfald$
DECLARE r record; v_ny boolean; v_gl boolean;
BEGIN
  FOR r IN SELECT * FROM bg_sag ORDER BY n,version LOOP
    v_ny:=private.assertion_binding_current(pg_temp.bg_u(10+r.version,r.n)); v_gl:=pg_temp.binding_gammel(pg_temp.bg_u(10+r.version,r.n));
    IF v_ny IS DISTINCT FROM r.forventet OR v_gl IS DISTINCT FROM r.forventet THEN
      RAISE EXCEPTION 'BINDING_TEST_FAILED: % (ny %, gammel %, forventet %)',r.navn,v_ny,v_gl,r.forventet;
    END IF;
    RAISE NOTICE 'OK %',r.navn;
  END LOOP;
  PERFORM pg_temp.bg_tjek('ukendt id giver false',private.assertion_binding_current('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false
    AND pg_temp.binding_gammel('00000000-0000-0000-0000-00000000dead') IS NOT DISTINCT FROM false);
  PERFORM pg_temp.bg_tjek('NULL giver false',private.assertion_binding_current(NULL) IS NOT DISTINCT FROM false AND pg_temp.binding_gammel(NULL) IS NOT DISTINCT FROM false);
END $udfald$;

-- maengde: en fast stikprøve af alle promotions, også dem basen har i forvejen (den gamle krop er for langsom til alle).
DO $maengde$
DECLARE v_n integer; v_uens integer; v_ja integer;
BEGIN
  WITH stik AS (SELECT p.id FROM private.interpretation_promotion p ORDER BY md5(p.id::text) LIMIT 60),
       sv AS (SELECT private.assertion_binding_current(s.id) AS ny,pg_temp.binding_gammel(s.id) AS gl FROM stik s)
  SELECT count(*),count(*) FILTER (WHERE ny IS DISTINCT FROM gl),count(*) FILTER (WHERE ny) INTO v_n,v_uens,v_ja FROM sv;
  PERFORM pg_temp.bg_tjek('stikprøve af 60: gammel = ny, med både ja og nej',v_n=60 AND v_uens=0 AND v_ja BETWEEN 1 AND 59);
END $maengde$;

-- opslag: rækker læst i kroppens egen plan (generisk, som i en SQL-funktion). Den gamle krop læste hele fortolkningstabellen for hvert kald, fordi
-- visningen brugte DISTINCT ON. Den form er væk siden blokken nyeste-visninger, så kontrollen måles mod en kopi af den gamle visning.
CREATE TEMP VIEW bg_current_foer AS SELECT DISTINCT ON (interpretation_key) * FROM private.interpretation ORDER BY interpretation_key,version DESC,created_at DESC,id DESC;
-- Målt på en forældet binding: dér kan en læsning i nøgleorden ikke stoppe ved det første fund, så tallet ikke afhænger af, hvilke rækker basen ellers har.
CREATE FUNCTION pg_temp.bg_raekker(p_fn regprocedure,p_id uuid,p_visning text DEFAULT 'private.interpretation_current') RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_plan json; v_n bigint;
BEGIN
  SET LOCAL plan_cache_mode=force_generic_plan;
  EXECUTE 'PREPARE bg_krop(uuid) AS '||(SELECT replace(regexp_replace(prosrc,'\mp_promotion_id\M','$1','g'),'private.interpretation_current',p_visning) FROM pg_proc WHERE oid=p_fn);
  EXECUTE format('EXPLAIN (ANALYZE,FORMAT JSON) EXECUTE bg_krop(%L)',p_id) INTO v_plan;
  DEALLOCATE bg_krop;
  WITH RECURSIVE k(j) AS (SELECT v_plan::jsonb#>'{0,Plan}' UNION ALL SELECT x FROM k,LATERAL jsonb_array_elements(coalesce(k.j->'Plans','[]'::jsonb)) x)
  SELECT sum((j->>'Actual Rows')::numeric*(j->>'Actual Loops')::numeric)::bigint INTO v_n FROM k;
  RETURN v_n;
END $$;
DO $opslag$
DECLARE v_ny bigint:=pg_temp.bg_raekker('private.assertion_binding_current(uuid)'::regprocedure,pg_temp.bg_u(11,100007));
  v_gl bigint:=pg_temp.bg_raekker('pg_temp.binding_gammel(uuid)'::regprocedure,pg_temp.bg_u(11,100007),'pg_temp.bg_current_foer');
BEGIN
  RAISE NOTICE 'rækker i planen for ét kald: gammel %, ny %',v_gl,v_ny;
  PERFORM pg_temp.bg_tjek('den gamle krop med den gamle visning læser hele tabellen (målingen kan skelne)',v_gl>=8000);
  PERFORM pg_temp.bg_tjek('ét opslag læser få rækker',v_ny<=60);
END $opslag$;
ROLLBACK;
\echo OK test-binding-gaeldende
