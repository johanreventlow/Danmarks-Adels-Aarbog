-- #622: alt, hvad gæster (anon) og medlemmer (authenticated uden rolle) kan se i de tabeller, reglerne styrer, som ét
-- fingeraftryk pr. tabel, og de tre funktioners svar for alle id'er, ukendte typer og NULL. psql -At.
SELECT 'person_offentlig|'||count(*) FILTER (WHERE v)||'|'||count(*) FILTER (WHERE NOT v)||'|'||md5(string_agg(i||':'||coalesce(v::text,'NULL'),',' ORDER BY i))
  FROM (SELECT i,public.person_offentlig(i) v FROM generate_series(-1,(SELECT max(id)+3 FROM person)) i) x;
SELECT 'family_offentlig|'||count(*) FILTER (WHERE v)||'|'||count(*) FILTER (WHERE NOT v)||'|'||md5(string_agg(i||':'||coalesce(v::text,'NULL'),',' ORDER BY i))
  FROM (SELECT i,public.family_offentlig(i) v FROM generate_series(-1,(SELECT max(id)+3 FROM family)) i) x;
SELECT 'entitet_offentlig '||t||'|'||count(*) FILTER (WHERE v)||'|'||count(*) FILTER (WHERE NOT v)||'|'||md5(string_agg(i||':'||coalesce(v::text,'NULL'),',' ORDER BY i))
  FROM (SELECT t,i,public.entitet_offentlig(t,i) v FROM unnest(ARRAY['person','Person',' person','family','media','estate','place','coat_of_arms','slaegt',
          'lineage','organisation','historical_event','source','repository','fact','relation','assertion','conclusion','citation','narrative','note','haendelse',
          'story','text_mention','media_variant','entity_description','ukendt','']) t, generate_series(-1,600) i) x GROUP BY t ORDER BY t;
SELECT 'null|'||concat_ws('|',coalesce(public.person_offentlig(NULL)::text,'NULL'),coalesce(public.family_offentlig(NULL)::text,'NULL'),
  coalesce(public.entitet_offentlig(NULL,1)::text,'NULL'),coalesce(public.entitet_offentlig('person',NULL)::text,'NULL'),
  coalesce(public.entitet_offentlig('estate',NULL)::text,'NULL'));
-- media og story har adgang pr. kolonne, så de sammenlignes på id; resten på hele rækken.
SELECT format('SET ROLE %1$s; SELECT %3$L||count(*)||%4$L||coalesce(md5(string_agg(%7$s,%5$L ORDER BY %7$s COLLATE "C")),%6$L) FROM public.%2$I x; RESET ROLE',
              r,t,r||' '||t||'|','|',',','tom',CASE WHEN t IN ('media','story') THEN 'x.id::text' ELSE 'to_jsonb(x)::text' END)
  FROM unnest(ARRAY['anon','authenticated']) r,
       unnest(ARRAY['person','person_external_id','family_member','fact','relation','narrative','haendelse','note','assertion','conclusion','citation',
                    'media','story','entity_description']) t ORDER BY 1 \gexec
