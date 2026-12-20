-- Før-måling for 7b L1b (blokkene import-rygrad-l1b og import-fortryd-l1b). Kun læsning; skriver tal og md5'er, aldrig
-- persondata. Runbook: 2026-12-20-7b-l1b-import-ddl.md.
--
-- Alene (læsende, før og efter DDL):
--   psql -X -1 -v ON_ERROR_STOP=1 -c 'SET TRANSACTION READ ONLY' -f docs/runbooks/2026-12-20-7b-l1b-import-foer.sql
-- I deploy-transaktionen (tools/7b-l1b-ddl/koer-blok.zsh) køres filen med -v forvent=foer (før PR 2's blok) eller
-- -v forvent=mellem (før PR 3's blok); en anden tilstand stopper hele transaktionen, før blokken køres.
--
-- Tilstande (aflæst af kataloget, ikke af et flag):
--   foer    prods SQL efter §97 (65725957): ingen af blokkenes nye funktioner findes
--   mellem  import-rygrad-l1b er lagt på, import-fortryd-l1b ikke
--   efter   begge blokke er lagt på
-- I hver tilstand skal md5(prosrc) og search_path for de 25 prodfunktioner, blokkene erstatter, være præcis den forventede.
-- Værdierne er målt lokalt på en base bygget fra 65725957 (schema.sql + db-migrations.sql + db-rls.sql) og samme base med
-- blokkene lagt på (samme normalisering som verify-enhederne: md5(prosrc)). Den første læsende kørsel mod prod er den
-- egentlige prøve af, at prod står på 65725957.
--
-- Stopkoder (SQLSTATE 55000, intet ændret):
--   L1B_FOER_TILSTAND        blandet tilstand, eller tilstanden er ikke den, -v forvent kræver
--   L1B_FOER_MD5             en erstattet prodfunktion har en anden krop, search_path, rettighedssæt (uden ejeren) eller
--                            SECURITY DEFINER end forventet i tilstanden (rettigheder og SECURITY DEFINER er ens i alle tre)
--   L1B_FOER_OPERATIONER     reimport_event's operations-CHECK har ikke 20 (foer), 31 (mellem) eller 34 (efter) operationer
--   L1B_FOER_AABEN_BATCH     en reimport_batch står 'open' (en import kører)
--   L1B_FOER_IMPORT_FINDES   private.creation_import har rækker før PR 3's blok (prod havde 0 den 20/12; fund 5 kræver en afgørelse)
--   L1B_FOER_AKTIV_SESSION   en anden session kører en import-, fortryd- eller sletteskrivning (også en anden forespørgsel,
--                            fx via MCP, der nævner navnene; egne målinger med application_name 7b-l1b-* tælles ikke)
--   L1B_FOER_SESSIONER_USYNLIGE  rollen kan ikke se andre rollers sessioner (pg_read_all_stats); vagten ville være blind
--   L1B_FOER_ANON_LAEKAGE    anon kan se en levende eller privat person
\set ON_ERROR_STOP on

\if :{?forvent}
SELECT set_config('l1b.forvent', :'forvent', false) AS forvent;
\else
SELECT set_config('l1b.forvent', '', false) AS forvent;
\endif

-- 1. Forbindelse og grænser (før denne fil sætter sine egne). Rollernes egne indstillinger fra pg_roles.
SELECT current_user AS rolle, current_database() AS base, current_setting('server_version') AS version,
       current_setting('transaction_read_only') AS transaction_read_only,
       current_setting('statement_timeout') AS statement_timeout, current_setting('lock_timeout') AS lock_timeout,
       current_setting('idle_in_transaction_session_timeout') AS idle_in_tx_timeout;
SELECT r.rolname AS rolle, coalesce(array_to_string(r.rolconfig, ', '), '') AS rolle_indstillinger
  FROM pg_catalog.pg_roles r
 WHERE r.rolname IN (current_user, 'authenticated', 'anon', 'authenticator')
 ORDER BY 1;

DO $l1b_graenser$
BEGIN
  RAISE NOTICE 'L1B_GRAENSER: rolle %, statement_timeout %, lock_timeout %, idle_in_transaction_session_timeout %, read_only %',
    current_user, current_setting('statement_timeout'), current_setting('lock_timeout'),
    current_setting('idle_in_transaction_session_timeout'), current_setting('transaction_read_only');
END
$l1b_graenser$;

SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '60s';

-- 2. Rækkeantal (fund 4, 5, 12). Tabeller, der først findes efter en blok, springes over.
SELECT t.tabel,
       (xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM %s', t.tabel), false, true, '')))[1]::text::bigint
         AS raekker
  FROM unnest(ARRAY['public.change_event','public.change_set','private.reimport_event','private.reimport_batch',
                    'private.narrative_publication_event','private.creation_import','private.creation_import_batch',
                    'private.creation_import_write','private.creation_import_godkendelse','private.creation_import_disposition',
                    'private.creation_import_udskudt','private.creation_import_slettetilladelse',
                    'private.creation_import_fortrydelse','private.creation_import_fortrydelse_raekke']) WITH ORDINALITY t(tabel, nr)
 WHERE to_regclass(t.tabel) IS NOT NULL
 ORDER BY t.nr;

-- 3. Tilstand, md5-vagt, operationer, åbne importer og samtidige sessioner.
DO $l1b_foer$
DECLARE
  r record;
  v_forvent text := current_setting('l1b.forvent', true);
  v_tilstand text;
  v_ryg int; v_fort int; v_afvig text; v_n bigint; v_def text; v_ops int; v_ops_forvent int;
  v_status text; v_sessioner text;
  v_rygrad_ny text[] := ARRAY['private.aegteskab_markoerer(text)',
      'private.boerneklausul_binding_state(uuid)',
      'private.check_import_regel(uuid,bigint,integer,text,jsonb)',
      'private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)',
      'private.fact_create_har_sted(text)',
      'private.family_barn_ordinal(jsonb)',
      'private.family_create_payload_ok(text,jsonb,bigint)',
      'private.family_marriage_payload_ok(text,jsonb,bigint)',
      'private.foraeldre_par_vaerdi_ok(jsonb)',
      'private.import_daekning(uuid)',
      'private.import_vielse_noegle(uuid)',
      'private.koen_titelord(text)',
      'private.kraev_egen_person(uuid,bigint)',
      'private.kraev_egen_persona(uuid,uuid)',
      'private.person_from_persona_graense(jsonb)',
      'private.person_from_persona_grundlag(text,integer[],boolean,integer)',
      'private.persona_aar_og_faktum(uuid)',
      'private.udskudte_skriv(uuid)',
      'private.udskyd_partner(bigint,bigint,integer,text,uuid)',
      'private.validate_import_authorization_metadata(jsonb)',
      'public.red_apply_reimport_fact_create(uuid,text,jsonb)',
      'public.red_apply_reimport_family_create(uuid,text,jsonb)',
      'public.red_apply_reimport_family_marriage(uuid,text,jsonb)',
      'public.red_apply_reimport_identity_rule(uuid,text,jsonb)',
      'public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
      'public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)',
      'public.red_apply_reimport_koen_rule(uuid,text,jsonb)',
      'public.red_apply_reimport_membership_create(uuid,text,jsonb)',
      'public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
      'public.red_apply_reimport_spouse_create(uuid,text,jsonb)',
      'public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
      'public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone,uuid,jsonb,text)',
      'public.red_import_daekning(uuid)'];
  v_fortryd_ny text[] := ARRAY['private.begin_import_kerne(uuid,uuid,text,text,boolean)',
      'private.begin_reimport_kerne(uuid,text,text)',
      'private.creation_import_raekke(text,jsonb)',
      'private.creation_import_slettetilladte_tabeller()',
      'private.import_fortryd_beregn(uuid)',
      'private.import_fortryd_entitet(text,bigint,integer)',
      'private.import_fortryd_personer(text,jsonb)',
      'private.import_fortryd_raekkefoelge()',
      'private.import_fortryd_saet(uuid)',
      'private.import_fortryd_slet_tabel(text)',
      'private.import_narrativer(uuid,boolean)',
      'private.import_overgang_guard(uuid,text,jsonb,text)',
      'private.import_overgang_laas(uuid,text)',
      'private.import_overgang_startstatus(text)',
      'private.import_personer(uuid)',
      'private.import_vindue_persontabeller()',
      'private.import_vindue_vurder(uuid,boolean)',
      'private.person_purge_findes(bigint)',
      'private.person_purge_spoegelsesfamilier(bigint)',
      'private.slettetilladelse_giv(text,jsonb)',
      'private.slettetilladelse_ryd()',
      'private.slettetilladelse_tilladt(text,jsonb)',
      'private.udskudte_fjern(uuid)',
      'public.red_apply_reimport_import_activate(uuid,text,jsonb)',
      'public.red_apply_reimport_import_hide(uuid,text,jsonb)',
      'public.red_apply_reimport_import_reverse(uuid,text,jsonb)',
      'public.red_begin_import_overgang(uuid,uuid,text,text)',
      'public.red_fortryd_import_preview(uuid)',
      'public.red_genaabn_import(uuid)',
      'public.red_import_skrevet(uuid)',
      'public.red_luk_import_vindue(uuid)'];
BEGIN
  -- Tilstanden: alle eller ingen af hver bloks nye funktioner.
  SELECT count(*) INTO v_ryg FROM unnest(v_rygrad_ny) s WHERE to_regprocedure(s) IS NOT NULL;
  SELECT count(*) INTO v_fort FROM unnest(v_fortryd_ny) s WHERE to_regprocedure(s) IS NOT NULL;
  v_tilstand := CASE
    WHEN v_ryg = 0 AND v_fort = 0 AND to_regclass('private.creation_import_godkendelse') IS NULL THEN 'foer'
    WHEN v_ryg = cardinality(v_rygrad_ny) AND v_fort = 0 AND to_regclass('private.creation_import_godkendelse') IS NOT NULL
         AND to_regclass('private.creation_import_fortrydelse') IS NULL THEN 'mellem'
    WHEN v_ryg = cardinality(v_rygrad_ny) AND v_fort = cardinality(v_fortryd_ny)
         AND to_regclass('private.creation_import_fortrydelse') IS NOT NULL THEN 'efter'
  END;
  RAISE NOTICE 'L1B_TILSTAND: % (rygrad-funktioner %/%, fortryd-funktioner %/%)',
    coalesce(v_tilstand, 'blandet'), v_ryg, cardinality(v_rygrad_ny), v_fort, cardinality(v_fortryd_ny);
  IF v_tilstand IS NULL THEN
    RAISE EXCEPTION 'L1B_FOER_TILSTAND: blandet tilstand (rygrad %/%, fortryd %/%) — intet ændret',
      v_ryg, cardinality(v_rygrad_ny), v_fort, cardinality(v_fortryd_ny) USING ERRCODE = '55000';
  END IF;
  IF coalesce(v_forvent, '') <> '' AND v_forvent <> v_tilstand THEN
    RAISE EXCEPTION 'L1B_FOER_TILSTAND: tilstanden er %, kørslen kræver % — intet ændret', v_tilstand, v_forvent
      USING ERRCODE = '55000';
  END IF;

  -- md5(prosrc) og search_path for de erstattede prodfunktioner (og PR 2's to, som PR 3 erstatter) i tilstanden.
  SELECT string_agg(format('%s: md5 %s, forventet %s (search_path «%s», forventet «%s»; rettigheder «%s», forventet «%s»; security definer %s, forventet %s)', x.sig,
                           coalesce(x.nu_md5, 'mangler'), coalesce(x.forventet, 'mangler'), coalesce(x.nu_cfg, ''), x.cfg,
                           coalesce(x.nu_acl, ''), x.acl, x.nu_secdef, x.secdef),
                    '; ' ORDER BY x.sig)
    INTO v_afvig
    FROM (SELECT v.sig, v.cfg, v.acl, v.secdef,
                 CASE v_tilstand WHEN 'foer' THEN v.foer WHEN 'mellem' THEN v.mellem ELSE v.efter END AS forventet,
                 (SELECT md5(p.prosrc) FROM pg_catalog.pg_proc p WHERE p.oid = to_regprocedure(v.sig)) AS nu_md5,
                 (SELECT coalesce(array_to_string(p.proconfig, ', '), '') FROM pg_catalog.pg_proc p
                   WHERE p.oid = to_regprocedure(v.sig)) AS nu_cfg,
                 -- Rettighedssættet uden ejeren (ejeren hedder postgres i prod, en anden lokalt) og SECURITY DEFINER.
                 (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END || ':' || a.privilege_type
                                             || CASE WHEN a.is_grantable THEN '*' ELSE '' END, ',' ORDER BY 1), '')
                    FROM pg_catalog.pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                   WHERE p.oid = to_regprocedure(v.sig) AND a.grantee <> p.proowner) AS nu_acl,
                 (SELECT p.prosecdef FROM pg_catalog.pg_proc p WHERE p.oid = to_regprocedure(v.sig)) AS nu_secdef
            FROM (VALUES
    ('private.creation_import_projektion()','ee151c3922bd4b786f806a1983678853','355e9c07faf73674302df70e40e1bb17','355e9c07faf73674302df70e40e1bb17','search_path=pg_catalog, public, private','',true),
    ('private.creation_import_tabelklasse()','c7f3ce4aa7d51d239fc65bc0ac9f7364','15c6b8b387413ca23e3aa1cfbf09b3d3','31500bebd07601f58dd71ef5cb1ef44f','search_path=pg_catalog, public, private','',true),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)','f5d6f60beb8d03f92a1cecf874e88bff','a89fec956ab3b5435245bfcbfdf6d4f0','a89fec956ab3b5435245bfcbfdf6d4f0','search_path=pg_catalog, public, private','',true),
    ('private.kortred_7b_aaben(text,jsonb)','e4e986977290a4e1032ad73d50e791f7','e4e986977290a4e1032ad73d50e791f7','e385147e98a82a45ce09e0aed5490797','search_path=pg_catalog, public, private','',true),
    ('private.person_purge_historik(bigint)','a308e1960dfbc0c47082d39ef61eb9f7','a308e1960dfbc0c47082d39ef61eb9f7','e3697e3f09915541a2674c564674047a','search_path=pg_catalog, public, private','',true),
    ('private.person_purge_inventar()','ba250e5d1fdb988412163f8cad00014c','ed1725155c8f660944445583625a31af','1012451163fc54d89550794c5f989089','search_path=pg_catalog, public, private','',true),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)','89241a6ac819c898c96a93918b13945b','b41aed75b8f097016ecc502049355772','0da1de9fb7588ce78fa4ec6ea021787c','search_path=pg_catalog, public, private','',true),
    ('private.person_purge_preview_fra_plan(bigint,jsonb)','b7f49b5c4d4bf1449ec25a0fa82e5515','a63f8345e49815f2aaae53262547d933','05a106617f8f97eff44b2c08f5d8bd00','search_path=pg_catalog, public, private','',true),
    ('private.person_purge_tilladt(text,jsonb)','bc7bfeb491a444fb1fb5d26ec7c477fc','bc7bfeb491a444fb1fb5d26ec7c477fc','d841a95a6117faadad29d571553ad8aa','search_path=pg_catalog, public, private','',true),
    ('private.person_purge_undtagelser()','6eb1b358000d7e1217e7e7f707541b4a','626e8dec8759a5f865eb8a6a25fa7a49','6af894f57100e5bb098025bbc4d7154c','search_path=pg_catalog, public, private','',true),
    ('private.reject_evidence_mutation()','77b4976586a9766e4cf76bdcfdedaf6b','77b4976586a9766e4cf76bdcfdedaf6b','63000f2070fecc2f5dfa183c75528dba','search_path=pg_catalog, public, private','',true),
    ('private.reject_narrative_publication_event_mutation()','e4525e87966eb69c2176515ff1dde411','e4525e87966eb69c2176515ff1dde411','68ff5e900a5e7be33e0d7865b8a66122','search_path=pg_catalog, public, private','',true),
    ('private.relation_binding_state(uuid)','4d20097fbc8988e166a4253ad8d43b25','bffdd6ff316da003c99022e03df3e83f','bffdd6ff316da003c99022e03df3e83f','search_path=pg_catalog, public, private','',true),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)','e44d78414f39ecf4db00557a8a5bde03','1c32c313e4b10b75a696ff8548b999ca','3bcffd7e69bc2510c8d6e361f4e88911','search_path=pg_catalog','',true),
    ('private.validate_reimport_writer_config(jsonb)','6932b297f0e0113be5047b75be254c67','3f55d47412a203c076812c7048a5ef9a','3f55d47412a203c076812c7048a5ef9a','search_path=pg_catalog','',true),
    ('public.red_begin_import_batch(uuid,uuid,text,text)','c661cb8aeb5bb12e10ec202ec784779d','2a66c5c508e1fd2dce42e772c8958e8d','1fbc68450bf523ba329f98899e365faa','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_begin_reimport(uuid,text,text)','6cd182522164151870627f8e219d3684','6cd182522164151870627f8e219d3684','c12d08e0001606ce74d5cb763b937d4c','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_decide_interpretation(uuid,integer,text,jsonb)','7036a467ed02c33209909cf7407b9e15','a2f3b5ad9fa647b5d0c320a6f83955c8','a2f3b5ad9fa647b5d0c320a6f83955c8','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_finalize_reimport(uuid)','1d73bc72dd370aa7305e03d469e78aad','06653931b702b5ea65346d785606d63d','4a677d8797f8a6a9bdabd3eb3508bcd5','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_fortryd_change_set(bigint,boolean)','6395ab6ab3da56d5fb55f2d830f85e07','6395ab6ab3da56d5fb55f2d830f85e07','a0f403813c2c8899e98440b8f346e624','search_path=public','authenticated:EXECUTE',true),
    ('public.red_publicer_personer(bigint[])','dba0281fe1bb517aefafa189af736c25','dba0281fe1bb517aefafa189af736c25','7157447061779f1f3990a181f5db4e71','search_path=public','authenticated:EXECUTE',true),
    ('public.red_publicer_udgave(bigint)','e592bc2eb71210c6b0efa6954bc957a8','e592bc2eb71210c6b0efa6954bc957a8','2de336f90be9467dbc4eb4189afa389d','search_path=public','authenticated:EXECUTE',true),
    ('public.red_reimport_batch_result(uuid,uuid)','478305e4a7244fad6b9bc801c8974e2c','141d1d9298323c9f05af12da7cfb2639','91151b17c2ea2f4678c231af7ddeec13','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_slet_person_helt(bigint,text)','96755e876e0223e12d1f0230ff94742a','96755e876e0223e12d1f0230ff94742a','afc8f7a840138864245ea7c167dffe4f','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_slet_person_helt_preview(bigint)','c8bcdd73bff6a35861a44d41f942b26c','c8bcdd73bff6a35861a44d41f942b26c','04f087c20fe057f9a46f70e581dfd109','search_path=pg_catalog, public, private','authenticated:EXECUTE',true),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)',NULL,'bd01808db61600428143732304aff3a6','c583cb7c93f7fd3633562b8ed9c9f3e3','search_path=pg_catalog, public, private, extensions','authenticated:EXECUTE',true),
    ('public.red_apply_reimport_family_marriage(uuid,text,jsonb)',NULL,'fe6abe84cec3c620db1ada459eca0c1d','1800f86342d04a5961f14fe2e325f09f','search_path=pg_catalog, public, private, extensions','authenticated:EXECUTE',true)
                 ) v(sig, foer, mellem, efter, cfg, acl, secdef)) x
   WHERE x.nu_md5 IS DISTINCT FROM x.forventet
      OR (x.forventet IS NOT NULL AND (x.nu_cfg IS DISTINCT FROM x.cfg OR x.nu_acl IS DISTINCT FROM x.acl
                                       OR x.nu_secdef IS DISTINCT FROM x.secdef));
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_FOER_MD5: i tilstand % afviger: % — intet ændret', v_tilstand, v_afvig USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_MD5_OK: 25 erstattede prodfunktioner (+ PR 2''s family_create/family_marriage) har de forventede kroppe, rettigheder og SECURITY DEFINER for tilstand %', v_tilstand;

  -- Viewets ejer (DDL-fortrydelsen kræver, at forbindelsens rolle ejer det; måles her, så det ikke opdages først ved brug).
  SELECT format('%s (forbindelsens rolle: %s)', c.relowner::regrole, CASE WHEN c.relowner = ro.oid THEN 'ja' ELSE 'NEJ' END)
    INTO v_status
    FROM pg_catalog.pg_class c, pg_catalog.pg_roles ro
   WHERE c.oid = 'private.reimport_1939_authorization'::regclass AND ro.rolname = current_user;
  RAISE NOTICE 'L1B_VIEW_EJER: private.reimport_1939_authorization ejes af %', v_status;
  v_status := NULL;

  -- Operations-CHECK'en på reimport_event (fund 5 i måleliste: 20 i prod efter L1a, 31 efter PR 2, 34 efter PR 3).
  SELECT count(*), max(pg_get_constraintdef(c.oid)) INTO v_n, v_def
    FROM pg_catalog.pg_constraint c
   WHERE c.conrelid = 'private.reimport_event'::regclass AND c.contype = 'c'
     AND pg_get_constraintdef(c.oid) LIKE '%operation%' AND pg_get_constraintdef(c.oid) LIKE '%source_evidence%';
  v_ops := CASE WHEN v_n = 1 THEN
             (SELECT count(DISTINCT m[1]) FROM regexp_matches(v_def, $re$'([a-z_]+)'$re$, 'g') m)
               + coalesce((SELECT cardinality(string_to_array(btrim(substring(v_def FROM '\{([^}]*)\}'), ' '), ','))
                            WHERE v_def LIKE '%ANY%{%'), 0)
           END;
  v_ops_forvent := CASE v_tilstand WHEN 'foer' THEN 20 WHEN 'mellem' THEN 31 ELSE 34 END;
  RAISE NOTICE 'L1B_OPERATIONER: % CHECK, % operationer (forventet %)', v_n, v_ops, v_ops_forvent;
  IF v_n <> 1 OR v_ops IS DISTINCT FROM v_ops_forvent THEN
    RAISE EXCEPTION 'L1B_FOER_OPERATIONER: % CHECK med % operationer, forventet 1 med % i tilstand % — intet ændret',
      v_n, v_ops, v_ops_forvent, v_tilstand USING ERRCODE = '55000';
  END IF;

  -- Åbne importbatches og importer (fund 5, måleliste 1 og 8).
  SELECT count(*) INTO v_n FROM private.reimport_batch WHERE status = 'open';
  RAISE NOTICE 'L1B_AABNE_BATCHES: %', v_n;
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'L1B_FOER_AABEN_BATCH: % reimport_batch står open — vent, til importen er færdig; intet ændret', v_n
      USING ERRCODE = '55000';
  END IF;
  IF v_tilstand = 'efter' THEN
    EXECUTE $q$SELECT coalesce(string_agg(format('%s=%s (publiceret_at udfyldt %s)', status, n, m), ', ' ORDER BY status), 'ingen')
                 FROM (SELECT status, count(*) n, count(publiceret_at) m FROM private.creation_import GROUP BY status) s$q$ INTO v_status;
  ELSE
    SELECT coalesce(string_agg(format('%s=%s', status, n), ', ' ORDER BY status), 'ingen') INTO v_status
      FROM (SELECT status, count(*) n FROM private.creation_import GROUP BY status) s;
  END IF;
  RAISE NOTICE 'L1B_IMPORTER: %', v_status;
  IF v_tilstand IN ('foer', 'mellem') AND EXISTS (SELECT 1 FROM private.creation_import) THEN
    RAISE EXCEPTION 'L1B_FOER_IMPORT_FINDES: private.creation_import har rækker (%); publiceret_at efterfyldes ikke (fund 5) — afklar med projektejeren; intet ændret',
      v_status USING ERRCODE = '55000';
  END IF;

  -- Andre sessioner (måleliste 8). Forespørgslens tekst vises ikke; kun de red_*-funktioner, den nævner. Fail-closed: kan rollen
  -- ikke se andre rollers sessioner (pg_read_all_stats), stopper filen i stedet for at tælle 0. Egne målinger (application_name
  -- 7b-l1b-*, eller denne fils egen tekst) tælles ikke med; en anden samtidig forespørgsel, der nævner navnene (fx via MCP), gør.
  -- Kun sessioner i denne database tælles (andre baser kan ikke skrive her); skjulte sessioner stopper dog overalt i klyngen.
  IF NOT pg_has_role(current_user, 'pg_read_all_stats', 'USAGE')
     AND NOT (SELECT ro.rolsuper FROM pg_catalog.pg_roles ro WHERE ro.rolname = current_user) THEN
    RAISE EXCEPTION 'L1B_FOER_SESSIONER_USYNLIGE: % kan ikke se andre rollers sessioner (mangler pg_read_all_stats); sessionsvagten ville være blind — intet ændret',
      current_user USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM pg_catalog.pg_stat_activity a
   WHERE a.pid <> pg_backend_pid() AND a.query = '<insufficient privilege>';
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'L1B_FOER_SESSIONER_USYNLIGE: % sessioner er skjult for % — intet ændret', v_n, current_user
      USING ERRCODE = '55000';
  END IF;
  SELECT count(*), string_agg(format('pid %s %s/%s %s %s s [%s]', a.pid, a.usename, coalesce(nullif(a.application_name, ''), '-'),
                                     a.state, coalesce(round(extract(epoch FROM clock_timestamp() - a.xact_start))::text, '-'),
                                     coalesce((SELECT string_agg(DISTINCT m[1], ',') FROM regexp_matches(a.query, '(red_[a-z0-9_]+)', 'g') m), '')),
                              '; ' ORDER BY a.pid)
    INTO v_n, v_sessioner
    FROM pg_catalog.pg_stat_activity a
   WHERE a.pid <> pg_backend_pid() AND a.datname = current_database()
     AND a.backend_type = 'client backend' AND a.state IS DISTINCT FROM 'idle';
  RAISE NOTICE 'L1B_ANDRE_SESSIONER: % ikke-ledige (%)', v_n, coalesce(v_sessioner, 'ingen');
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_stat_activity a
              WHERE a.pid <> pg_backend_pid() AND a.datname = current_database() AND a.backend_type = 'client backend' AND a.state IS DISTINCT FROM 'idle'
                AND coalesce(a.application_name, '') NOT LIKE '7b-l1b-%'
                AND strpos(a.query, '$l1b_' || 'foer$') = 0
                AND a.query ~ '(red_slet_person_helt|red_fortryd_change_set|red_fortryd_import|red_begin_import|red_begin_reimport|red_apply_reimport|red_finalize_import|red_finalize_reimport|red_luk_import_vindue|red_genaabn_import)') THEN
    RAISE EXCEPTION 'L1B_FOER_AKTIV_SESSION: en anden session kører en import-, fortryd- eller sletteskrivning (eller en forespørgsel, der nævner en) — vent; intet ændret'
      USING ERRCODE = '55000';
  END IF;

  RAISE NOTICE 'L1B_FOER_OK: tilstand %', v_tilstand;
END
$l1b_foer$;

-- 4. Gæsteprøven (invariant 8, måleliste 10): som anon er 0 levende eller private personer synlige. Antallet af synlige
-- personer skal være det samme før og efter DDL (blokkene ændrer ingen læsepolitik).
SET LOCAL ROLE anon;
SELECT count(*) AS anon_synlige_personer,
       set_config('l1b.anon_laek', count(*) FILTER (WHERE levende IS NOT FALSE OR privat IS NOT FALSE)::text, false)::bigint
         AS anon_levende_eller_private
  FROM public.person;
RESET ROLE;
DO $l1b_anon$
BEGIN
  IF current_setting('l1b.anon_laek')::bigint <> 0 THEN
    RAISE EXCEPTION 'L1B_FOER_ANON_LAEKAGE: anon ser % levende eller private personer — stop; intet ændret',
      current_setting('l1b.anon_laek') USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_ANON_OK: 0 levende eller private personer synlige for anon';
END
$l1b_anon$;
