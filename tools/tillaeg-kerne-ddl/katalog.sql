-- Kataloget for public og private uden den tolerance, tests/sql/inspect-catalog-parity.sql har: funktionernes tekst tegn for tegn, ejere, ALLE modtagere af en
-- rettighed og kommentarer. Bruges til ét formål: er alt præcis, som det var, når blokken tillaeg-kerne er lagt på og rullet tilbage? Læser kun; én linje pr.
-- objekt, uden data. Rækkefølgen i en rettighedsliste tæller ikke, og en kolonne, der er fjernet, tæller ikke med. Udvidelsers egne objekter er udeladt.
\set ON_ERROR_STOP on
WITH ns AS (SELECT oid, nspname FROM pg_namespace WHERE nspname IN ('public', 'private')),
ext AS (SELECT classid, objid FROM pg_depend WHERE deptype = 'e'),
rel AS (SELECT c.* FROM pg_class c JOIN ns ON ns.oid = c.relnamespace WHERE NOT EXISTS (SELECT 1 FROM ext e WHERE e.classid = 'pg_class'::regclass AND e.objid = c.oid)),
linjer(art, noegle, detalje) AS (
  SELECT 'fn', p.oid::regprocedure::text, concat_ws('|', md5(pg_get_functiondef(p.oid)), md5(p.prosrc), p.proowner::regrole, obj_description(p.oid, 'pg_proc'),
           (SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) a))
    FROM pg_proc p JOIN ns ON ns.oid = p.pronamespace
   WHERE p.prokind IN ('f', 'p', 'w') AND NOT EXISTS (SELECT 1 FROM ext e WHERE e.classid = 'pg_proc'::regclass AND e.objid = p.oid)
  UNION ALL
  SELECT 'rel', c.oid::regclass::text, concat_ws('|', c.relkind, c.relrowsecurity, c.relforcerowsecurity, c.relpersistence, c.relowner::regrole, array_to_string(c.reloptions, ','),
           obj_description(c.oid, 'pg_class'), CASE WHEN c.relkind IN ('v', 'm') THEN md5(pg_get_viewdef(c.oid)) END,
           (SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(coalesce(c.relacl, acldefault(CASE WHEN c.relkind = 'S' THEN 's' ELSE 'r' END::"char", c.relowner))) a))
    FROM rel c WHERE c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
  UNION ALL
  SELECT 'col', c.oid::regclass || '.' || a.attname, concat_ws('|', format_type(a.atttypid, a.atttypmod), a.attnotnull, pg_get_expr(d.adbin, d.adrelid), a.attidentity, a.attgenerated,
           a.attcollation, a.attstorage, a.attstattarget, col_description(c.oid, a.attnum), (SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE "C") FROM unnest(a.attacl) x))
    FROM pg_attribute a JOIN rel c ON c.oid = a.attrelid LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
   WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f') AND a.attnum > 0 AND NOT a.attisdropped
  UNION ALL
  SELECT 'con', coalesce(c.conrelid::regclass::text, c.contypid::regtype::text) || '.' || c.conname, concat_ws('|', c.contype, c.condeferrable, c.condeferred, c.convalidated, pg_get_constraintdef(c.oid))
    FROM pg_constraint c JOIN ns ON ns.oid = c.connamespace
  UNION ALL
  SELECT 'idx', c.oid::regclass::text, concat_ws('|', i.indisvalid, i.indisreplident, i.indisclustered, c.relowner::regrole, pg_get_indexdef(c.oid)) FROM pg_index i JOIN rel c ON c.oid = i.indexrelid
  UNION ALL
  SELECT 'trg', c.oid::regclass || '.' || t.tgname, concat_ws('|', t.tgenabled, t.tgtype, pg_get_triggerdef(t.oid)) FROM pg_trigger t JOIN rel c ON c.oid = t.tgrelid WHERE NOT t.tgisinternal
  UNION ALL
  SELECT 'regel', c.oid::regclass || '.' || r.rulename, concat_ws('|', r.ev_enabled, pg_get_ruledef(r.oid)) FROM pg_rewrite r JOIN rel c ON c.oid = r.ev_class WHERE r.rulename <> '_RETURN'
  UNION ALL
  SELECT 'evt', e.evtname, concat_ws('|', e.evtevent, e.evtenabled, e.evtowner::regrole, array_to_string(e.evttags, ','), e.evtfoid::regprocedure) FROM pg_event_trigger e
  UNION ALL
  SELECT 'pol', p.polrelid::regclass || '.' || p.polname, concat_ws('|', p.polcmd, p.polpermissive, (SELECT string_agg(r::regrole::text, ',' ORDER BY r::regrole::text COLLATE "C") FROM unnest(p.polroles) r),
           pg_get_expr(p.polqual, p.polrelid), pg_get_expr(p.polwithcheck, p.polrelid)) FROM pg_policy p JOIN rel c ON c.oid = p.polrelid
  UNION ALL
  SELECT 'typ', t.oid::regtype::text, concat_ws('|', t.typtype, t.typowner::regrole, (SELECT string_agg(e.enumlabel, ',' ORDER BY e.enumsortorder) FROM pg_enum e WHERE e.enumtypid = t.oid))
    FROM pg_type t JOIN ns ON ns.oid = t.typnamespace WHERE t.typtype IN ('e', 'd')
  UNION ALL
  SELECT 'skema', n.nspname, concat_ws('|', o.nspowner::regrole, (SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(o.nspacl) a)) FROM ns n JOIN pg_namespace o ON o.oid = n.oid
)
SELECT x.linje FROM (SELECT art || '|' || noegle || '|' || replace(detalje, E'\n', ' ') AS linje FROM linjer) x ORDER BY x.linje COLLATE "C";
