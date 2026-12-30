-- Måler dagens tre kald og slægtsudsnittene skiftevis som gæst, ni runder, i én transaktion, der rulles tilbage. Kun en lokal kopi:
--   psql -h /tmp -d <kopi> -X -q -f tools/udsnit-622/maal.sql
\set ON_ERROR_STOP 1
SELECT inet_server_addr() IS NULL AS lokal \gset
\if :lokal
\else
  \echo 'Kun en lokal kopi over unix-socket.'
  \quit
\endif
SET jit=off; SET random_page_cost=1.1; SET work_mem='2184kB'; SET max_parallel_workers_per_gather=0;
BEGIN;
\ir prototype.sql
CREATE TEMP TABLE maaling(orden int,navn text,ms numeric); GRANT ALL ON maaling TO anon;
SET LOCAL ROLE anon;
DO $$
DECLARE s record; f text; t timestamptz; j jsonb; samlet numeric; m numeric;
BEGIN
  FOR i IN 1..9 LOOP
    samlet:=0;
    FOREACH f IN ARRAY ARRAY['public_slaegt_personer','public_slaegt_familier','public_person_source_coordinates_samlet'] LOOP
      t:=clock_timestamp(); EXECUTE 'SELECT public.'||f||'()' INTO j; m:=extract(epoch FROM clock_timestamp()-t)*1000; samlet:=samlet+m;
      INSERT INTO maaling VALUES (1,f,m);
    END LOOP;
    INSERT INTO maaling VALUES (0,'I DAG, de tre tilsammen',samlet);
    FOR s IN SELECT id,slug FROM public.slaegt WHERE status IN ('active','historical') LOOP
      t:=clock_timestamp(); j:=public.udsnit_proto(s.id); INSERT INTO maaling VALUES (2,s.slug,extract(epoch FROM clock_timestamp()-t)*1000);
      t:=clock_timestamp(); j:=public.udsnit_proto_grundlag(s.id); INSERT INTO maaling VALUES (3,s.slug||', heraf grundlaget',extract(epoch FROM clock_timestamp()-t)*1000);
    END LOOP;
  END LOOP;
END $$;
SELECT navn,round(min(ms),1) AS bedste,round((percentile_cont(0.5) WITHIN GROUP (ORDER BY ms))::numeric,1) AS midterste,
       round(100*min(ms)/(SELECT min(ms) FROM maaling WHERE orden=0)) AS "% af i dag"
  FROM maaling GROUP BY orden,navn ORDER BY orden,bedste DESC;
ROLLBACK;
