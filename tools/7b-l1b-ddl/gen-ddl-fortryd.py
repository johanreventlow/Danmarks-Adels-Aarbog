"""Genererer docs/runbooks/2026-12-20-7b-l1b-import-ddl-fortryd.sql ud fra to LOKALE, syntetiske baser (aldrig prod):
  argv[1] = base bygget fra 65725957 (tilstand foer), argv[2] = samme base med begge L1b-blokke (tilstand efter),
  argv[3] = udfil.
Kun katalogdata læses (pg_proc/pg_class/pg_depend/pg_get_functiondef/pg_get_viewdef); ingen persondata.

Generatoren afleder funktionerne, låselisten og afhængighedslisten af de to baser og asserter, at blokkenes øvrige DDL
(tabeller, kolonner, constraints, indeks, triggere, politikker) er præcis den, filen fjerner. Ændres en blok, fejler en
assert, indtil filen er tilpasset."""
import json
import os
import subprocess
import sys

FOER, EFTER, UD = sys.argv[1], sys.argv[2], sys.argv[3]
STI = "pg_catalog, public"   # filens egen search_path (SET LOCAL); md5 af viewdef afhænger af den


def q(db, sql, sti="pg_catalog"):
    env = dict(os.environ, PGOPTIONS="-c search_path=%s" % sti.replace(" ", "\\ "))
    r = subprocess.run(["psql", "-X", "-At", "-v", "ON_ERROR_STOP=1", "-d", db, "-c", sql],
                       capture_output=True, text=True, check=True, env=env)
    return r.stdout


def lit(s):
    return "'" + s.replace("'", "''") + "'"


# Signaturer skemakvalificeret (search_path pg_catalog). acl = rettighedssættet uden ejeren (ejeren hedder postgres i prod).
ACL_EXPR = """(SELECT coalesce(string_agg(CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END || ':' ||
                   x.privilege_type || CASE WHEN x.is_grantable THEN '*' ELSE '' END, ',' ORDER BY 1), '')
              FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x WHERE x.grantee <> p.proowner)"""
FN_SQL = """SELECT coalesce(json_agg(json_build_object('sig', p.oid::regprocedure::text, 'md5', md5(p.prosrc),
              'cfg', coalesce(array_to_string(p.proconfig, ', '), ''), 'acl', %s, 'secdef', p.prosecdef,
              'acl_null', p.proacl IS NULL, 'kom', md5(coalesce(obj_description(p.oid, 'pg_proc'), '')))
              ORDER BY p.oid::regprocedure::text), '[]')
            FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)""" % ACL_EXPR
foer = {f["sig"]: f for f in json.loads(q(FOER, FN_SQL))}
efter = {f["sig"]: f for f in json.loads(q(EFTER, FN_SQL))}
assert set(foer) <= set(efter), "en funktion forsvinder i blokkene"
NOEGLER = ("md5", "cfg", "acl", "secdef", "kom")
nye = sorted(set(efter) - set(foer))
aendrede = sorted(s for s in foer if any(foer[s][k] != efter[s][k] for k in NOEGLER))
assert len(nye) == 64 and len(aendrede) == 25, (len(nye), len(aendrede))
assert not any(foer[s]["acl_null"] for s in aendrede), "en af de 25 har standard-ACL (NULL) i 65725957; kan ikke genskabes præcist"
assert all(s.startswith(("public.", "private.")) for s in nye + aendrede)

# Ingen anden genstand må afhænge af de nye funktioner (ellers fejler DROP uden CASCADE).
dep = q(EFTER, """SELECT count(*) FROM pg_depend d JOIN pg_proc p ON p.oid = d.refobjid
                 WHERE d.refclassid = 'pg_proc'::regclass AND d.deptype = 'n'
                   AND p.oid::regprocedure::text = ANY (%s)""" % ("ARRAY[" + ",".join(lit(s) for s in nye) + "]::text[]")).strip()
assert dep == "0", "noget afhænger af en ny funktion: " + dep

# --- Blokkenes øvrige DDL: præcis de forventede objekter (review fund 9).
OBJ_SQL = r"""
SELECT 'tabel ' || c.oid::regclass::text || ' ' || c.relkind::text FROM pg_class c
 WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) AND c.relkind IN ('r','p','v','m','S','f')
UNION ALL
SELECT 'kolonne ' || a.attrelid::regclass::text || '.' || a.attname || ' ' || format_type(a.atttypid, a.atttypmod) || ' ' ||
       a.attnotnull::text || ' ' || coalesce(pg_get_expr(d.adbin, d.adrelid), '-')
  FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
 WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) AND c.relkind IN ('r','p') AND a.attnum > 0 AND NOT a.attisdropped
UNION ALL
SELECT 'constraint ' || co.conrelid::regclass::text || ':' || co.conname || ' ' || pg_get_constraintdef(co.oid)
  FROM pg_constraint co JOIN pg_class c ON c.oid = co.conrelid WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace)
UNION ALL
SELECT 'indeks ' || pg_get_indexdef(i.indexrelid) FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
 WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace)
UNION ALL
SELECT 'trigger ' || t.tgrelid::regclass::text || ':' ||
       CASE WHEN t.tgisinternal THEN 'RI ' || (SELECT co.conname FROM pg_constraint co WHERE co.oid = t.tgconstraint) || ' ' || t.tgfoid::regproc::text
            ELSE pg_get_triggerdef(t.oid) END
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace)
UNION ALL
SELECT 'politik ' || p.polrelid::regclass::text || ':' || p.polname || ' ' || coalesce(pg_get_expr(p.polqual, p.polrelid), '') || ' ' ||
       coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '')
  FROM pg_policy p"""
NYE_TABELLER = ["creation_import_disposition", "creation_import_fortrydelse_raekke", "creation_import_fortrydelse",
                "creation_import_godkendelse", "creation_import_slettetilladelse", "creation_import_udskudt"]
NYE_KOLONNER = [("creation_import", "publiceret_at"), ("creation_import", "koersel"), ("creation_import_batch", "koersel"),
                ("reimport_authorization", "manifest_text_sha256"), ("reimport_authorization", "import_metadata")]
NYE_CONSTRAINTS = {("creation_import", "creation_import_koersel_check"),
                   ("creation_import_batch", "creation_import_batch_koersel_check"),
                   ("reimport_authorization", "reimport_authorization_manifest_text_sha256_check")}
ob_foer = set(q(FOER, OBJ_SQL).splitlines())
ob_efter = set(q(EFTER, OBJ_SQL).splitlines())
assert not (ob_foer - ob_efter) - {l for l in ob_foer if "reimport_event_operation_check" in l}, \
    "blokkene ændrer/fjerner andet end operations-CHECK'en: %s" % sorted((ob_foer - ob_efter))[:5]


def rel_af(l):
    art, rest = l.split(" ", 1)
    if art == "indeks":
        return rest.split(" ON ", 1)[1].split(" ", 1)[0]
    navn = rest.split(" ", 1)[0].split(":", 1)[0]
    return navn if art == "tabel" else navn.rsplit(".", 1)[0] if art == "kolonne" else navn


uventet = []
for l in sorted(ob_efter - ob_foer):
    art, rel = l.split(" ", 1)[0], rel_af(l)
    if rel in ["private." + t for t in NYE_TABELLER]:
        continue
    if art == "constraint" and "reimport_event_operation_check" in l:
        continue
    if art == "kolonne" and tuple(l.split(" ")[1].split(".", 1)[1].split(".")) in NYE_KOLONNER:
        continue
    if art == "constraint" and (rel.split(".")[1], l.split(" ")[1].split(":")[1]) in NYE_CONSTRAINTS:
        continue
    if art == "trigger" and l.split(":", 1)[1].startswith("RI ") and \
            any(l.split(":", 1)[1].split(" ")[1].startswith(t) for t in NYE_TABELLER):
        continue   # fremmednøgle-triggere fra de nye tabeller på de refererede tabeller
    uventet.append(l)
assert not uventet, "blokkene har DDL, fortryd-filen ikke fjerner: %s" % uventet[:10]

# Låseliste: nye tabeller, tabeller de refererer, tabeller med nye kolonner/CHECK, reimport_event, viewet og write-tabellen.
fk_maal = set(q(EFTER, """SELECT DISTINCT co.confrelid::regclass::text FROM pg_constraint co
                          WHERE co.contype = 'f' AND co.conrelid::regclass::text = ANY (%s)""" %
                ("ARRAY[" + ",".join(lit("private." + t) for t in NYE_TABELLER) + "]::text[]")).split())
LAAS = sorted(fk_maal | {"private." + t for t in NYE_TABELLER} | {"private." + r for r, _ in NYE_KOLONNER} |
              {"private.reimport_event", "private.reimport_1939_authorization", "private.creation_import_write"},
              key=lambda r: (not r.startswith("public."), r))

# Afhængigheder af det, filen dropper (tabeller og kolonner), ejer-/OID-uafhængigt (review fund 4). pg_identify_object
# oversættes ikke (i modsætning til pg_describe_object), og OID-navne (toast, RI-triggere) normaliseres.
AFH_SQL = """SELECT coalesce(array_agg(DISTINCT regexp_replace(o.type || ' ' || o.identity, '_[0-9]{5,}', '_N', 'g') || ' -> ' ||
                     regexp_replace(r.type || ' ' || r.identity, '_[0-9]{5,}', '_N', 'g') || ' ' || d.deptype::text
                     ORDER BY regexp_replace(o.type || ' ' || o.identity, '_[0-9]{5,}', '_N', 'g') || ' -> ' ||
                     regexp_replace(r.type || ' ' || r.identity, '_[0-9]{5,}', '_N', 'g') || ' ' || d.deptype::text), '{}')
  FROM pg_depend d
  JOIN (SELECT to_regclass(t) AS rel, NULL::name AS att FROM unnest(%s::text[]) t
        UNION ALL SELECT to_regclass(k[1]), k[2]::name FROM (SELECT string_to_array(x, '|') k FROM unnest(%s::text[]) x) y) m
    ON d.refclassid = 'pg_class'::regclass AND d.refobjid = m.rel
   AND (m.att IS NULL OR d.refobjsubid = (SELECT a.attnum FROM pg_attribute a WHERE a.attrelid = m.rel AND a.attname = m.att))
  CROSS JOIN LATERAL pg_identify_object(d.classid, d.objid, d.objsubid) o
  CROSS JOIN LATERAL pg_identify_object(d.refclassid, d.refobjid, d.refobjsubid) r"""
afh_arg = ("ARRAY[" + ",".join(lit("private." + t) for t in NYE_TABELLER) + "]",
           "ARRAY[" + ",".join(lit("private.%s|%s" % k) for k in NYE_KOLONNER) + "]")
afh_sql = AFH_SQL % afh_arg
afh_efter = q(EFTER, "SELECT array_to_json(a)::text FROM (%s) s(a)" % afh_sql).strip()
afh_liste = json.loads(afh_efter)
assert 100 < len(afh_liste) < 400, len(afh_liste)
afh_array = "ARRAY[\n" + ",\n".join("      " + lit(x) for x in afh_liste) + "]"
assert not any(ch.isdigit() and len(ch) > 4 for x in afh_liste for ch in x.split("_") if ch.isdigit()), "OID i afhængighedslisten"

defs = []
for s in aendrede:
    d = q(FOER, "SELECT pg_get_functiondef(%s::regprocedure)" % lit(s), STI).rstrip("\n")
    assert d.startswith("CREATE OR REPLACE FUNCTION"), s
    defs.append("-- %s\n%s;\n" % (s, d))

view = q(FOER, "SELECT pg_get_viewdef('private.reimport_1939_authorization'::regclass)", STI).rstrip("\n")
CHK = "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'reimport_event_operation_check' AND conrelid = 'private.reimport_event'::regclass"
op_check_foer = q(FOER, CHK, STI).strip()
op_check_efter = q(EFTER, CHK, STI).strip()
VMD5 = "SELECT md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass))"
view_md5_foer = q(FOER, VMD5, STI).strip()
view_md5_efter = q(EFTER, VMD5, STI).strip()
OPS = "SELECT json_agg(x) FROM pg_constraint c, unnest(regexp_split_to_array(substring(pg_get_constraintdef(c.oid) from '\\{([^}]*)\\}'), ',')) x WHERE c.conname='reimport_event_operation_check'"
nye_ops = sorted(set(json.loads(q(EFTER, OPS))) - set(json.loads(q(FOER, OPS))))
assert len(nye_ops) == 14, nye_ops


def raekke(s, f, *ekstra):
    return "    (%s)" % ", ".join([lit(s), lit(f["md5"]), lit(f["cfg"]), lit(f["acl"]), "true" if f["secdef"] else "false",
                                   lit(f["kom"])] + list(ekstra))


rows_efter = ",\n".join(raekke(s, efter[s]) for s in aendrede + nye)
rows_foer = ",\n".join(raekke(s, foer[s]) for s in aendrede)
rows_acl = ",\n".join("    (%s, %s)" % (lit(s), lit(foer[s]["acl"])) for s in aendrede)
drops = "\n".join("DROP FUNCTION %s;" % s for s in nye)
TOMME = ["creation_import", "creation_import_batch", "creation_import_write"] + NYE_TABELLER

# Fælles kontrol: (sig, md5, cfg, acl, secdef, kom) mod kataloget; v_afvig får de afvigende.
KONTROL = """SELECT string_agg(format('%%s: md5 %%s/%%s, search_path «%%s»/«%%s», rettigheder «%%s»/«%%s», security definer %%s/%%s, kommentar %%s/%%s, ejer %%s',
                           e.sig, coalesce(n.md5, 'mangler'), e.md5, n.cfg, e.cfg, n.acl, e.acl, n.secdef, e.secdef, n.kom, e.kom, n.ejer), '; ')
    INTO v_afvig
    FROM (VALUES
%s
    ) AS e(sig, md5, cfg, acl, secdef, kom)
    LEFT JOIN LATERAL (
      SELECT md5(p.prosrc) AS md5, coalesce(array_to_string(p.proconfig, ', '), '') AS cfg, %s AS acl, p.prosecdef AS secdef,
             md5(coalesce(obj_description(p.oid, 'pg_proc'), '')) AS kom, p.proowner::regrole::text AS ejer,
             p.proowner = (SELECT oid FROM pg_roles WHERE rolname = current_user) AS egen
        FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig)) n ON true
   WHERE n.md5 IS NULL OR n.md5 <> e.md5 OR n.cfg <> e.cfg OR n.acl <> e.acl OR n.secdef <> e.secdef OR n.kom <> e.kom
      OR NOT n.egen;"""

out = []
w = out.append
w("""\\set ON_ERROR_STOP on
-- 7b L1b: forberedt DDL-fortryd for blokkene import-fortryd-l1b (PR 3) og import-rygrad-l1b (PR 2), i den rækkefølge.
-- Projektejerens valg (b), review-fund 6, 20/12; rettet efter Opus-review af fortrydelsen (fund 1-10). Bringer kataloget
-- tilbage til 65725957 (prods stand efter §97) for alt, de to blokke rører: de 25 erstattede funktioners kroppe, rettigheder,
-- SECURITY DEFINER og kommentarer, 64 nye funktioner, seks nye tabeller, fem nye kolonner, viewet
-- private.reimport_1939_authorization og reimport_event's operations-CHECK. Gælder KUN fra tilstand efter (begge blokke);
-- fra mellemtilstanden (kun PR 2) stopper den (L1B_DDL_FORTRYD_TILSTAND).
--
-- GENERERET af tools/7b-l1b-ddl/gen-ddl-fortryd.py fra en lokal base bygget fra 65725957 og samme base med begge blokke
-- (python3 -I gen-ddl-fortryd.py <foer-base> <efter-base> <udfil>); redigér ikke i hånden.
-- Køres KUN via tools/7b-l1b-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det (hash-bundet, psql -X -1 -v ON_ERROR_STOP=1),
-- efter før-filen med -v forvent=efter i samme transaktion. Én transaktion: enhver fejl ruller alt tilbage.
--
-- Rækkefølge: transaktionskontrol → fortryd/slet-låsen (daa-fortryd-slet, eksklusiv, som deploy og B52b) → ÉN LOCK TABLE af
-- alle berørte tabeller i ACCESS EXCLUSIVE → vagterne (under låsene, så en samtidig skrivning ikke kan smutte forbi) →
-- ændringerne → slutkontrol. Gæsternes læsninger af public.person og public.family står i kø fra LOCK til COMMIT.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   L1B_DDL_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion (psql -1)
--   L1B_DDL_FORTRYD_TILSTAND  ikke alle 64 nye funktioner findes (blokkene er ikke begge i basen, eller fortryd er kørt)
--   L1B_DDL_FORTRYD_DRIFT     en af de 89 berørte funktioner (krop, search_path, rettigheder, SECURITY DEFINER, kommentar,
--                             ejer), viewet, operations-CHECK'en eller afhængighederne af det, der droppes, afviger fra blokkenes
--   L1B_DDL_FORTRYD_DATA      blokkenes tabeller/kolonner eller creation_import* rummer data, som ville gå tabt
--   L1B_DDL_FORTRYD_ACL       viewets ejer eller rettigheder kunne ikke genskabes præcist
--   L1B_DDL_FORTRYD_SLUT      slutkontrollen finder ikke 65725957's katalog for de berørte objekter
SET LOCAL l1b.ddl_fortryd = 'i_transaktion';
DO $l1b_ddl_fortryd_transaktion$
BEGIN
  IF current_setting('l1b.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1, via koer-blok.zsh) — intet ændret'
      USING ERRCODE = '55000';
  END IF;
END
$l1b_ddl_fortryd_transaktion$;
SET LOCAL search_path = pg_catalog, public;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '60s';

-- Låse før vagterne: fortryd/slet-låsen eksklusivt (fortrydelser, sletninger og importer tager den delt først), derefter
-- alle berørte tabeller i én sætning. Findes en tabel ikke (fx anden kørsel), springes den over; tilstandsvagten stopper.
DO $l1b_ddl_fortryd_laas$
DECLARE v_rel text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet', 0));
  SELECT string_agg(t, ', ' ORDER BY nr) INTO v_rel
    FROM unnest(ARRAY[%s]) WITH ORDINALITY u(t, nr) WHERE to_regclass(t) IS NOT NULL;
  EXECUTE 'LOCK TABLE ' || v_rel || ' IN ACCESS EXCLUSIVE MODE';
  PERFORM set_config('l1b.ddl_fortryd_laast', clock_timestamp()::text, true);
END
$l1b_ddl_fortryd_laas$;

DO $l1b_ddl_fortryd_vagt$
DECLARE
  v_afvig text; v_n bigint; v_tabel text; v_ops text; v_afh text[];
BEGIN
  -- Tilstand: alle 64 nye funktioner skal findes.
  SELECT string_agg(f, ', ') INTO v_afvig FROM unnest(ARRAY[
%s
  ]) f WHERE to_regprocedure(f) IS NULL;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_TILSTAND: blokkenes funktioner mangler (%%) — er fortryd allerede kørt, eller er kun PR 2 lagt på? intet ændret', left(v_afvig, 400)
      USING ERRCODE = '55000';
  END IF;

  -- Drift: hver berørt funktion skal være præcis blokkenes (krop, search_path, rettighedssæt uden ejeren, SECURITY DEFINER,
  -- kommentar) og ejes af forbindelsens rolle.
  """ % (", ".join(lit(r) for r in LAAS), ",\n".join("    " + lit(s) for s in nye)))
w(KONTROL % (rows_efter, ACL_EXPR))
w("""
  IF v_afvig IS NULL AND md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass)) <> %s THEN
    v_afvig := 'viewet private.reimport_1939_authorization';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_ops FROM pg_catalog.pg_constraint
   WHERE conname = 'reimport_event_operation_check' AND conrelid = 'private.reimport_event'::regclass;
  IF v_afvig IS NULL AND v_ops IS DISTINCT FROM %s THEN
    v_afvig := 'reimport_event_operation_check';
  END IF;
  -- Afhængigheder af de tabeller og kolonner, der droppes: præcis blokkenes (et indeks, en constraint, et view eller en
  -- trigger, der er kommet til siden, ville ellers forsvinde lydløst eller stoppe midtvejs).
  IF v_afvig IS NULL THEN
    %s INTO v_afh;
    SELECT string_agg(x, '; ') INTO v_afvig FROM (
      (SELECT unnest(v_afh) EXCEPT SELECT unnest(%s::text[])) UNION ALL
      (SELECT '(mangler) ' || x FROM (SELECT unnest(%s::text[]) EXCEPT SELECT unnest(v_afh)) m(x))) d(x);
    IF v_afvig IS NOT NULL THEN v_afvig := 'afhængigheder: ' || v_afvig; END IF;
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DRIFT: afviger fra blokkene (nu/blokkene): %%; stop og afklar — intet ændret', left(v_afvig, 1500)
      USING ERRCODE = '55000';
  END IF;

  -- Data: intet må gå tabt (tabellerne er låst, så tallet holder til COMMIT).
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
  RAISE NOTICE 'L1B_DDL_FORTRYD_VAGT_OK: 89 funktioner, viewet, CHECK''en og %% afhængigheder er blokkenes; ingen importdata', cardinality(v_afh);
END
$l1b_ddl_fortryd_vagt$;

-- 1. De 25 erstattede funktioners kroppe fra 65725957 (CREATE OR REPLACE sætter SECURITY DEFINER og search_path fra
--    definitionen og bevarer ejer, rettigheder og kommentar; rettighederne lægges tilbage i trin 1b).
""" % (lit(view_md5_efter), lit(op_check_efter), AFH_SQL % afh_arg, afh_array, afh_array,
       ", ".join(lit(t) for t in TOMME), ", ".join(lit(o) for o in nye_ops)))
w("\n".join(defs))
w("""
-- 1b. 65725957's rettighedssæt på de 25 (kun hvor det afviger: alle andre bevares uændret, også rækkefølgen i ACL'en).
DO $l1b_ddl_fortryd_rettigheder$
DECLARE r record; g record; v_nu text; v_del text[];
BEGIN
  FOR r IN SELECT * FROM (VALUES
%s
  ) AS v(sig, acl) LOOP
    SELECT %s INTO v_nu FROM pg_proc p WHERE p.oid = to_regprocedure(r.sig);
    CONTINUE WHEN v_nu = r.acl;
    FOR g IN SELECT DISTINCT x.grantee FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
              WHERE p.oid = to_regprocedure(r.sig) AND x.grantee <> p.proowner LOOP
      EXECUTE format('REVOKE ALL ON FUNCTION %%s FROM %%s', r.sig,
                     CASE WHEN g.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(g.grantee::regrole::text) END);
    END LOOP;
    FOR g IN SELECT t FROM unnest(string_to_array(nullif(r.acl, ''), ',')) t LOOP
      v_del := string_to_array(rtrim(g.t, '*'), ':');
      EXECUTE format('GRANT %%s ON FUNCTION %%s TO %%s%%s', v_del[2], r.sig, v_del[1],
                     CASE WHEN right(g.t, 1) = '*' THEN ' WITH GRANT OPTION' ELSE '' END);
    END LOOP;
  END LOOP;
END
$l1b_ddl_fortryd_rettigheder$;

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

-- 4. Blokkenes seks tabeller (tomme ifølge datavagten, afhængighederne kontrolleret). Uden CASCADE.
%s

-- 5. Kolonnerne på L0's tabeller (deres CHECK'e følger med; afhængighederne er kontrolleret i vagten).
ALTER TABLE private.creation_import DROP COLUMN publiceret_at;
ALTER TABLE private.creation_import DROP COLUMN koersel;
ALTER TABLE private.creation_import_batch DROP COLUMN koersel;

-- 6. Blokkenes 64 nye funktioner (uden CASCADE).
%s

-- 7. Slutkontrol: 65725957's kroppe, rettigheder, SECURITY DEFINER, kommentarer, view og CHECK; ingen af blokkenes
--    objekter tilbage.
DO $l1b_ddl_fortryd_slut$
DECLARE v_afvig text;
BEGIN
  """ % (rows_acl, ACL_EXPR, op_check_foer, lit(view),
         "\n".join("DROP TABLE private.%s;" % t for t in NYE_TABELLER), drops))
w(KONTROL % (rows_foer, ACL_EXPR))
w("""
  IF v_afvig IS NULL AND md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass)) <> %s THEN v_afvig := 'viewet'; END IF;
  IF v_afvig IS NULL AND (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'reimport_event_operation_check'
                           AND conrelid = 'private.reimport_event'::regclass) IS DISTINCT FROM %s THEN v_afvig := 'operations-CHECK'; END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM pg_attribute WHERE NOT attisdropped AND (attrelid, attname) IN (
%s)) THEN v_afvig := 'kolonner'; END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM unnest(ARRAY[%s]) t WHERE to_regclass('private.' || t) IS NOT NULL) THEN
    v_afvig := 'tabeller';
  END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM unnest(ARRAY[
%s
     ]) f WHERE to_regprocedure(f) IS NOT NULL) THEN
    v_afvig := 'nye funktioner';
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_SLUT: kataloget er ikke 65725957''s: %%', left(v_afvig, 1500) USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_DDL_FORTRYD_OK: 25 funktioner (krop, rettigheder, SECURITY DEFINER, kommentar), view, CHECK og kolonner som 65725957; 64 funktioner og 6 tabeller fjernet; tabellerne låst %% ms indtil nu',
    round(extract(epoch FROM clock_timestamp() - current_setting('l1b.ddl_fortryd_laast')::timestamptz) * 1000);
END
$l1b_ddl_fortryd_slut$;

SET LOCAL lock_timeout = DEFAULT;
SET LOCAL statement_timeout = DEFAULT;
SET LOCAL search_path = DEFAULT;
""" % (lit(view_md5_foer), lit(op_check_foer),
       ",\n".join("       ('private.%s'::regclass, %s)" % (r, lit(k)) for r, k in NYE_KOLONNER),
       ", ".join(lit(t) for t in NYE_TABELLER), ",\n".join("       " + lit(s) for s in nye)))
open(UD, "w").write("".join(out))
print("skrev", UD, len(nye), "nye,", len(aendrede), "ændrede,", len(afh_liste), "afhængigheder, låser:", ", ".join(LAAS))
