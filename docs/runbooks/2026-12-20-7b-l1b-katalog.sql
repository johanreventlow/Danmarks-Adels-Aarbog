-- 7b L1b: læsende katalogsnapshot af public/private til DDL-fortrydens paritetsprøve (generalprøven). Én linje pr. objekt,
-- "art<TAB>nøgle<TAB>værdi": funktioner (md5 af kroppen, search_path, SECURITY DEFINER, ejer, ACL), relationer (art, RLS, ejer,
-- ACL, viewdefinition, reloptions), kolonner, constraints, indeks, triggere, politikker, typer, funktionskommentarer, skema- og
-- standardrettigheder og event-triggere. Kun katalogdata: ingen rækker fra tabellerne. Sorteret, så to baser kan diffes.
\pset format unaligned
\pset tuples_only on
\pset fieldsep '\t'
WITH ns AS (SELECT oid, nspname FROM pg_namespace WHERE nspname IN ('public','private'))
SELECT * FROM (
  SELECT 'fn' AS art, p.oid::regprocedure::text AS noegle,
         concat_ws(' | ', md5(p.prosrc), array_to_string(p.proconfig, ','), p.prosecdef, p.provolatile, p.proleakproof,
                   pg_get_function_result(p.oid), p.proowner::regrole, (SELECT array_agg(a ORDER BY a::text) FROM unnest(coalesce(p.proacl, '{}')) a)) AS v
    FROM pg_proc p JOIN ns ON ns.oid = p.pronamespace
  UNION ALL
  SELECT 'rel', ns.nspname||'.'||c.relname,
         concat_ws(' | ', c.relkind, c.relrowsecurity, c.relforcerowsecurity, c.relowner::regrole,
                   (SELECT array_agg(a ORDER BY a::text) FROM unnest(coalesce(c.relacl, '{}')) a),
                   CASE WHEN c.relkind IN ('v','m') THEN md5(pg_get_viewdef(c.oid)) END, array_to_string(c.reloptions, ','), md5(obj_description(c.oid, 'pg_class')))
    FROM pg_class c JOIN ns ON ns.oid = c.relnamespace WHERE c.relkind IN ('r','v','m','p','S','i','c')
  UNION ALL
  SELECT 'col', ns.nspname||'.'||c.relname||'.'||a.attname,
         concat_ws(' | ', a.attnum, format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid), a.attidentity, a.attgenerated, md5(col_description(c.oid, a.attnum)),
                   (SELECT array_agg(x ORDER BY x::text) FROM unnest(coalesce(a.attacl, '{}')) x))
    FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN ns ON ns.oid = c.relnamespace
    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
   WHERE a.attnum > 0 AND NOT a.attisdropped AND c.relkind IN ('r','v','m','p','c')
  UNION ALL
  SELECT 'con', ns.nspname||'.'||coalesce(c.relname, t.typname)||'.'||co.conname, concat_ws(' | ', co.contype, pg_get_constraintdef(co.oid), co.convalidated)
    FROM pg_constraint co JOIN ns ON ns.oid = co.connamespace LEFT JOIN pg_class c ON c.oid = co.conrelid LEFT JOIN pg_type t ON t.oid = co.contypid
  UNION ALL
  SELECT 'idx', ns.nspname||'.'||ci.relname, pg_get_indexdef(i.indexrelid)
    FROM pg_index i JOIN pg_class ci ON ci.oid = i.indexrelid JOIN ns ON ns.oid = ci.relnamespace
  UNION ALL
  SELECT 'trg', ns.nspname||'.'||c.relname||'.'||tg.tgname, concat_ws(' | ', pg_get_triggerdef(tg.oid), tg.tgenabled)
    FROM pg_trigger tg JOIN pg_class c ON c.oid = tg.tgrelid JOIN ns ON ns.oid = c.relnamespace WHERE NOT tg.tgisinternal
  UNION ALL
  SELECT 'pol', ns.nspname||'.'||c.relname||'.'||po.polname,
         concat_ws(' | ', po.polcmd, po.polpermissive, (SELECT array_agg(r::regrole::text ORDER BY r::regrole::text) FROM unnest(po.polroles) r),
                   pg_get_expr(po.polqual, po.polrelid), pg_get_expr(po.polwithcheck, po.polrelid))
    FROM pg_policy po JOIN pg_class c ON c.oid = po.polrelid JOIN ns ON ns.oid = c.relnamespace
  UNION ALL
  SELECT 'typ', ns.nspname||'.'||t.typname, concat_ws(' | ', t.typtype, (SELECT string_agg(e.enumlabel, ',' ORDER BY e.enumsortorder) FROM pg_enum e WHERE e.enumtypid = t.oid))
    FROM pg_type t JOIN ns ON ns.oid = t.typnamespace WHERE t.typtype IN ('e','d') OR (t.typtype = 'c' AND (SELECT relkind FROM pg_class WHERE oid = t.typrelid) = 'c')
  UNION ALL
  SELECT 'cmt', objoid::regprocedure::text, md5(description) FROM pg_description
   WHERE classoid = 'pg_proc'::regclass AND objoid IN (SELECT p.oid FROM pg_proc p JOIN ns ON ns.oid = p.pronamespace)
  UNION ALL
  SELECT 'nsacl', nspname, (SELECT array_agg(a ORDER BY a::text) FROM unnest(coalesce(n.nspacl, '{}')) a)::text FROM pg_namespace n WHERE nspname IN ('public','private')
  UNION ALL
  SELECT 'defacl', defaclrole::regrole||':'||coalesce(defaclnamespace::regnamespace::text,'-')||':'||defaclobjtype::text, defaclacl::text FROM pg_default_acl
  UNION ALL
  SELECT 'evt', evtname, concat_ws(' | ', evtevent, evtfoid::regproc, evtenabled) FROM pg_event_trigger
) s ORDER BY 1, 2;
