-- KUN LÆSNING (#883). Hvad basen selv siger om listen: kilden, mærket, importen, de skrevne manifester og importens egen bogføring. Kun id'er, statusser, summer
-- og antal. Køres af liste.py med noegle, stamtavle, stamtavle_udgave og app (programmets navn i pg_stat_activity).
SET default_transaction_read_only=on;
WITH i AS (SELECT * FROM private.creation_import WHERE import_key=:'noegle'),
s AS (SELECT * FROM public.source WHERE import_key=:'noegle')
SELECT jsonb_build_object(
  'redaktoerer',(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]') FROM public.profiles WHERE rolle='redaktion'),
  'kilde',(SELECT jsonb_build_object('id',s.id,'maerket',EXISTS (SELECT 1 FROM private.bogtekst_sletbar b WHERE b.source_id=s.id)) FROM s),
  'stamtavle',EXISTS (SELECT 1 FROM public.source x WHERE x.id=:'stamtavle'::bigint AND x.udgave=:'stamtavle_udgave'),
  'import',(SELECT jsonb_build_object('id',i.id,'status',i.status,'koersel',i.koersel,'source_id',i.source_id,
     'ark_sha256',(SELECT g.ark_sha256 FROM private.creation_import_godkendelse g WHERE g.import_id=i.id AND g.koersel=i.koersel)) FROM i),
  'manifester',(SELECT coalesce(jsonb_agg(b.manifest_sha256),'[]') FROM i JOIN private.creation_import_batch c ON c.import_id=i.id AND c.import_finaliseret
     JOIN private.reimport_batch b ON b.id=c.batch_id AND b.status='finalized'),
  'bogfoert',(SELECT coalesce(jsonb_object_agg(q.t,q.n),'{}') FROM (SELECT CASE WHEN w.tabel LIKE '%.%' THEN w.tabel ELSE 'public.'||w.tabel END AS t,
     count(*) FILTER (WHERE w.op='INSERT')-count(*) FILTER (WHERE w.op='DELETE') AS n FROM i JOIN private.creation_import_write w ON w.import_id=i.id GROUP BY 1) q),
  -- De skrevne rækker, der stadig står i tabellerne. Bogføringen alene ser ikke, at en række er slettet siden.
  'findes',jsonb_build_object(
    'public.fact',(SELECT count(DISTINCT t.id) FROM i JOIN private.creation_import_write w ON w.import_id=i.id AND w.op='INSERT' AND w.tabel IN ('fact','public.fact') JOIN public.fact t ON t.id=(w.pk->>'id')::bigint),
    'public.assertion',(SELECT count(DISTINCT t.id) FROM i JOIN private.creation_import_write w ON w.import_id=i.id AND w.op='INSERT' AND w.tabel IN ('assertion','public.assertion') JOIN public.assertion t ON t.id=(w.pk->>'id')::bigint),
    'public.conclusion',(SELECT count(DISTINCT t.id) FROM i JOIN private.creation_import_write w ON w.import_id=i.id AND w.op='INSERT' AND w.tabel IN ('conclusion','public.conclusion') JOIN public.conclusion t ON t.id=(w.pk->>'id')::bigint),
    'public.citation',(SELECT count(DISTINCT t.id) FROM i JOIN private.creation_import_write w ON w.import_id=i.id AND w.op='INSERT' AND w.tabel IN ('citation','public.citation') JOIN public.citation t ON t.id=(w.pk->>'id')::bigint)),
  'i_gang',(SELECT count(*) FROM pg_stat_activity WHERE application_name=:'app' AND datname=current_database() AND pid<>pg_backend_pid() AND state IS DISTINCT FROM 'idle')
)::text;
