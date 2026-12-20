"""Genererer docs/runbooks/2026-12-20-7b-l1b-import-ddl-fortryd.sql ud fra to LOKALE, syntetiske baser (aldrig prod):
  argv[1] = base bygget fra 65725957 (tilstand foer), argv[2] = samme base med begge L1b-blokke (tilstand efter),
  argv[3] = udfil.
Kun katalogdata læses (pg_proc/pg_get_functiondef/pg_get_viewdef); ingen persondata."""
import subprocess, sys, json

FOER, EFTER, UD = sys.argv[1], sys.argv[2], sys.argv[3]

def q(db, sql):
    r = subprocess.run(["psql", "-X", "-At", "-v", "ON_ERROR_STOP=1", "-d", db, "-c", sql],
                       capture_output=True, text=True, check=True)
    return r.stdout

FN_SQL = """SELECT coalesce(json_agg(json_build_object('sig', p.oid::regprocedure::text, 'md5', md5(p.prosrc),
              'cfg', coalesce(array_to_string(p.proconfig, ', '), '')) ORDER BY p.oid::regprocedure::text), '[]')
            FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)"""
foer = {f["sig"]: f for f in json.loads(q(FOER, FN_SQL))}
efter = {f["sig"]: f for f in json.loads(q(EFTER, FN_SQL))}
assert set(foer) <= set(efter), "en funktion forsvinder i blokkene"
nye = sorted(set(efter) - set(foer))
aendrede = sorted(s for s in foer if (foer[s]["md5"], foer[s]["cfg"]) != (efter[s]["md5"], efter[s]["cfg"]))
assert len(nye) == 64 and len(aendrede) == 25, (len(nye), len(aendrede))

# Ingen anden genstand må afhænge af de nye funktioner (ellers fejler DROP uden CASCADE).
dep = q(EFTER, """SELECT count(*) FROM pg_depend d JOIN pg_proc p ON p.oid = d.refobjid
                 WHERE d.refclassid = 'pg_proc'::regclass AND d.deptype = 'n'
                   AND p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
                   AND p.oid::regprocedure::text = ANY (%s)""" % ("ARRAY[" + ",".join("'%s'" % s for s in nye) + "]::text[]")).strip()
assert dep == "0", "noget afhænger af en ny funktion: " + dep

defs = []
for s in aendrede:
    d = q(FOER, "SELECT pg_get_functiondef('%s'::regprocedure)" % s.replace("'", "''"))
    d = d.rstrip("\n")
    assert d.startswith("CREATE OR REPLACE FUNCTION"), s
    defs.append("-- %s\n%s;\n" % (s, d))

view = q(FOER, "SELECT pg_get_viewdef('private.reimport_1939_authorization'::regclass)").rstrip("\n")
op_check_foer = q(FOER, "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'reimport_event_operation_check' AND conrelid = 'private.reimport_event'::regclass").strip()
op_check_efter = q(EFTER, "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'reimport_event_operation_check' AND conrelid = 'private.reimport_event'::regclass").strip()
view_md5_foer = q(FOER, "SELECT md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass))").strip()
view_md5_efter = q(EFTER, "SELECT md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass))").strip()
nye_ops = sorted(set(json.loads(q(EFTER, "SELECT json_agg(x) FROM pg_constraint c, unnest(regexp_split_to_array(substring(pg_get_constraintdef(c.oid) from '\\{([^}]*)\\}'), ',')) x WHERE c.conname='reimport_event_operation_check'")))
              - set(json.loads(q(FOER, "SELECT json_agg(x) FROM pg_constraint c, unnest(regexp_split_to_array(substring(pg_get_constraintdef(c.oid) from '\\{([^}]*)\\}'), ',')) x WHERE c.conname='reimport_event_operation_check'"))))
assert len(nye_ops) == 14, nye_ops

def lit(s): return "'" + s.replace("'", "''") + "'"

rows_aendr = ",\n".join("    (%s, %s, %s, %s, %s)" % (lit(s), lit(efter[s]["md5"]), lit(efter[s]["cfg"]), lit(foer[s]["md5"]), lit(foer[s]["cfg"])) for s in aendrede)
rows_nye = ",\n".join("    (%s, %s, %s)" % (lit(s), lit(efter[s]["md5"]), lit(efter[s]["cfg"])) for s in nye)
drops = "\n".join("DROP FUNCTION %s;" % s for s in nye)

NYE_TABELLER = ["creation_import_disposition", "creation_import_fortrydelse_raekke", "creation_import_fortrydelse",
                "creation_import_godkendelse", "creation_import_slettetilladelse", "creation_import_udskudt"]
TOMME = ["creation_import", "creation_import_batch", "creation_import_write"] + NYE_TABELLER

out = []
w = out.append
w("""-- 7b L1b: forberedt DDL-fortryd for blokkene import-fortryd-l1b (PR 3) og import-rygrad-l1b (PR 2), i den rækkefølge.
-- Projektejerens valg (b), review-fund 6, 20/12. Bringer kataloget tilbage til 65725957 (prods stand efter §97) for alt, de to
-- blokke rører: de 25 erstattede funktioners kroppe, 64 nye funktioner, seks nye tabeller, fem nye kolonner, viewet
-- private.reimport_1939_authorization og reimport_event's operations-CHECK.
--
-- GENERERET af tools/7b-l1b-ddl/gen-ddl-fortryd.py fra en lokal base bygget fra 65725957 og samme base med begge blokke
-- (python3 -I gen-ddl-fortryd.py <foer-base> <efter-base> <udfil>); redigér ikke i hånden.
-- Køres KUN via tools/7b-l1b-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det (hash-bundet, psql -X -1 -v ON_ERROR_STOP=1),
-- efter før-filen med -v forvent=efter i samme transaktion. Én transaktion: enhver fejl ruller alt tilbage.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   L1B_DDL_FORTRYD_TILSTAND  ikke alle 64 nye funktioner findes (blokkene er ikke begge i basen, eller fortryd er kørt)
--   L1B_DDL_FORTRYD_DRIFT     en af de 89 berørte funktioner, viewet eller operations-CHECK'en afviger fra blokkenes
--   L1B_DDL_FORTRYD_DATA      blokkenes tabeller/kolonner eller creation_import* rummer data, som ville gå tabt
--   L1B_DDL_FORTRYD_ACL       viewets ejer eller rettigheder kunne ikke genskabes præcist
--   L1B_DDL_FORTRYD_SLUT      slutkontrollen finder ikke 65725957's katalog for de berørte objekter
\\set ON_ERROR_STOP on
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '60s';

DO $l1b_ddl_fortryd_vagt$
DECLARE
  v_afvig text; v_n bigint; v_tabel text; v_ops text;
BEGIN
  -- Tilstand: alle 64 nye funktioner skal findes.
  SELECT string_agg(f, ', ') INTO v_afvig FROM unnest(ARRAY[
%s
  ]) f WHERE to_regprocedure(f) IS NULL;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_TILSTAND: blokkenes funktioner mangler (%%) — er fortryd allerede kørt? intet ændret', left(v_afvig, 400)
      USING ERRCODE = '55000';
  END IF;

  -- Drift: hver berørt funktion skal have præcis blokkenes krop og search_path.
  SELECT string_agg(format('%%s: md5 %%s, forventet %%s', e.sig, md5(p.prosrc), e.md5), '; ') INTO v_afvig
    FROM (VALUES
%s
    ) AS e(sig, md5, cfg, foer_md5, foer_cfg)
    LEFT JOIN pg_catalog.pg_proc p ON p.oid = to_regprocedure(e.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> e.md5 OR coalesce(array_to_string(p.proconfig, ', '), '') <> e.cfg;
  IF v_afvig IS NULL THEN
    SELECT string_agg(format('%%s: md5 %%s, forventet %%s', e.sig, md5(p.prosrc), e.md5), '; ') INTO v_afvig
      FROM (VALUES
%s
      ) AS e(sig, md5, cfg)
      LEFT JOIN pg_catalog.pg_proc p ON p.oid = to_regprocedure(e.sig)
     WHERE p.oid IS NULL OR md5(p.prosrc) <> e.md5 OR coalesce(array_to_string(p.proconfig, ', '), '') <> e.cfg;
  END IF;
  IF v_afvig IS NULL AND md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass)) <> %s THEN
    v_afvig := 'viewet private.reimport_1939_authorization';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_ops FROM pg_catalog.pg_constraint
   WHERE conname = 'reimport_event_operation_check' AND conrelid = 'private.reimport_event'::regclass;
  IF v_afvig IS NULL AND v_ops IS DISTINCT FROM %s THEN
    v_afvig := 'reimport_event_operation_check';
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DRIFT: afviger fra blokkene: %%; stop og afklar — intet ændret', left(v_afvig, 1500)
      USING ERRCODE = '55000';
  END IF;

  -- Data: intet må gå tabt.
  FOREACH v_tabel IN ARRAY ARRAY[%s] LOOP
    EXECUTE format('SELECT count(*) FROM private.%%I', v_tabel) INTO v_n;
    IF v_n <> 0 THEN
      RAISE EXCEPTION 'L1B_DDL_FORTRYD_DATA: private.%% har %% rækker — en import har skrevet; fortryd ville slette data. Intet ændret', v_tabel, v_n
        USING ERRCODE = '55000';
    END IF;
  END LOOP;
  SELECT count(*) INTO v_n FROM private.reimport_authorization WHERE import_metadata IS NOT NULL OR manifest_text_sha256 IS NOT NULL;
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DATA: %% reimport_authorization har import_metadata/manifest_text_sha256 — intet ændret', v_n
      USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM private.reimport_event WHERE operation = ANY (ARRAY[%s]);
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DATA: %% reimport_event har en af L1b''s nye operationer — intet ændret', v_n
      USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_DDL_FORTRYD_VAGT_OK: 89 funktioner, viewet og CHECK''en er blokkenes; ingen importdata';
END
$l1b_ddl_fortryd_vagt$;

-- 1. De 25 erstattede funktioners kroppe fra 65725957 (CREATE OR REPLACE bevarer ejer, rettigheder og kommentarer).
""" % (
    ",\n".join("    " + lit(s) for s in nye),
    rows_aendr, rows_nye, lit(view_md5_efter), lit(op_check_efter),
    ", ".join(lit(t) for t in TOMME), ", ".join(lit(o) for o in nye_ops)))
w("\n".join(defs))
w("""
-- 2. reimport_event's operations-CHECK tilbage til 65725957's 20 operationer (validerer rækkerne; datavagten har sikret dem).
ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check;
ALTER TABLE private.reimport_event ADD CONSTRAINT reimport_event_operation_check %s;

-- 3. Viewet over reimport_authorization: genskab 65725957's definition med samme ejer, rettigheder og kommentarer, og fjern
--    derefter de to kolonner, PR 2 tilføjede.
DO $l1b_ddl_fortryd_view$
DECLARE
  v_ejer oid; v_acl text[]; v_acl_eksplicit boolean; v_kom text; v_kol jsonb; a record; v_ny text[];
BEGIN
  SELECT c.relowner, (SELECT array_agg(x::text ORDER BY x::text) FROM unnest(coalesce(c.relacl, acldefault('r', c.relowner))) x),
         c.relacl IS NOT NULL,
         obj_description(c.oid, 'pg_class'),
         (SELECT coalesce(jsonb_object_agg(at.attname, col_description(c.oid, at.attnum)) FILTER (WHERE col_description(c.oid, at.attnum) IS NOT NULL), '{}')
            FROM pg_attribute at WHERE at.attrelid = c.oid AND at.attnum > 0)
    INTO v_ejer, v_acl, v_acl_eksplicit, v_kom, v_kol
    FROM pg_class c WHERE c.oid = 'private.reimport_1939_authorization'::regclass;
  IF v_ejer <> (SELECT oid FROM pg_roles WHERE rolname = current_user) THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_ACL: viewet ejes af %%, ikke %% — intet ændret', v_ejer::regrole, current_user USING ERRCODE = '55000';
  END IF;
  DROP VIEW private.reimport_1939_authorization;
  EXECUTE 'CREATE VIEW private.reimport_1939_authorization AS ' || %s;
  -- Fjern standardrettigheder, et nyt objekt måtte få, og læg de gamle på igen.
  FOR a IN SELECT DISTINCT x.grantee FROM pg_class c, aclexplode(c.relacl) x
            WHERE c.oid = 'private.reimport_1939_authorization'::regclass AND x.grantee <> c.relowner LOOP
    EXECUTE format('REVOKE ALL ON private.reimport_1939_authorization FROM %%s',
                   CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(a.grantee::regrole::text) END);
  END LOOP;
  FOR a IN SELECT x.grantee, x.privilege_type, x.is_grantable
             FROM unnest(v_acl) t, aclexplode(ARRAY[t::aclitem]) x WHERE x.grantee <> v_ejer LOOP
    EXECUTE format('GRANT %%s ON private.reimport_1939_authorization TO %%s%%s', a.privilege_type,
                   CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(a.grantee::regrole::text) END,
                   CASE WHEN a.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
  -- Var rettighederne skrevet ud før (ikke standard-NULL), så skriv dem ud igen (ejerens egne, uændret indhold).
  IF v_acl_eksplicit AND (SELECT relacl IS NULL FROM pg_class WHERE oid = 'private.reimport_1939_authorization'::regclass) THEN
    EXECUTE format('GRANT ALL ON private.reimport_1939_authorization TO %%I', current_user);
  END IF;
  IF v_kom IS NOT NULL THEN EXECUTE format('COMMENT ON VIEW private.reimport_1939_authorization IS %%L', v_kom); END IF;
  FOR a IN SELECT key, value FROM jsonb_each_text(v_kol) LOOP
    IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'private.reimport_1939_authorization'::regclass AND attname = a.key) THEN
      EXECUTE format('COMMENT ON COLUMN private.reimport_1939_authorization.%%I IS %%L', a.key, a.value);
    END IF;
  END LOOP;
  SELECT array_agg(x::text ORDER BY x::text) INTO v_ny FROM pg_class c, unnest(coalesce(c.relacl, acldefault('r', c.relowner))) x
   WHERE c.oid = 'private.reimport_1939_authorization'::regclass;
  IF v_ny IS DISTINCT FROM v_acl THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_ACL: viewets rettigheder %% ≠ før %%', v_ny, v_acl USING ERRCODE = '55000';
  END IF;
END
$l1b_ddl_fortryd_view$;
ALTER TABLE private.reimport_authorization DROP CONSTRAINT reimport_authorization_manifest_text_sha256_check;
ALTER TABLE private.reimport_authorization DROP COLUMN manifest_text_sha256;
ALTER TABLE private.reimport_authorization DROP COLUMN import_metadata;

-- 4. Blokkenes seks tabeller (tomme ifølge datavagten). Uden CASCADE: en uventet afhængighed stopper fortrydelsen.
%s

-- 5. Kolonnerne på L0's tabeller (deres CHECK'e følger med).
ALTER TABLE private.creation_import DROP COLUMN publiceret_at;
ALTER TABLE private.creation_import DROP COLUMN koersel;
ALTER TABLE private.creation_import_batch DROP COLUMN koersel;

-- 6. Blokkenes 64 nye funktioner (uden CASCADE).
%s

-- 7. Slutkontrol: 65725957's kroppe, view og CHECK; ingen af blokkenes objekter tilbage.
DO $l1b_ddl_fortryd_slut$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(e.sig, ', ') INTO v_afvig
    FROM (VALUES
%s
    ) AS e(sig, md5, cfg, foer_md5, foer_cfg)
    LEFT JOIN pg_catalog.pg_proc p ON p.oid = to_regprocedure(e.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> e.foer_md5 OR coalesce(array_to_string(p.proconfig, ', '), '') <> e.foer_cfg;
  IF v_afvig IS NULL AND md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass)) <> %s THEN v_afvig := 'viewet'; END IF;
  IF v_afvig IS NULL AND (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'reimport_event_operation_check'
                           AND conrelid = 'private.reimport_event'::regclass) IS DISTINCT FROM %s THEN v_afvig := 'operations-CHECK'; END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM pg_attribute WHERE NOT attisdropped AND (attrelid, attname) IN (
       ('private.creation_import'::regclass, 'koersel'), ('private.creation_import'::regclass, 'publiceret_at'),
       ('private.creation_import_batch'::regclass, 'koersel'), ('private.reimport_authorization'::regclass, 'import_metadata'),
       ('private.reimport_authorization'::regclass, 'manifest_text_sha256'))) THEN v_afvig := 'kolonner'; END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM unnest(ARRAY[%s]) t WHERE to_regclass('private.' || t) IS NOT NULL) THEN
    v_afvig := 'tabeller';
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_SLUT: kataloget er ikke 65725957''s: %%', left(v_afvig, 1500) USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_DDL_FORTRYD_OK: 25 kroppe, view, CHECK og kolonner som 65725957; 64 funktioner og 6 tabeller fjernet';
END
$l1b_ddl_fortryd_slut$;

SET LOCAL lock_timeout = DEFAULT;
SET LOCAL statement_timeout = DEFAULT;
""" % (op_check_foer, lit(view),
       "\n".join("DROP TABLE private.%s;" % t for t in NYE_TABELLER),
       drops, rows_aendr, lit(view_md5_foer), lit(op_check_foer), ", ".join(lit(t) for t in NYE_TABELLER)))
open(UD, "w").write("".join(out))
print("skrev", UD, len(nye), "nye,", len(aendrede), "ændrede, nye operationer:", ",".join(nye_ops))
