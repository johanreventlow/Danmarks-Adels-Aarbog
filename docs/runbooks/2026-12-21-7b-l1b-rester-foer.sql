-- 7b L1b-rester: LÆSENDE FØR-KONTROL før blokken `import-l1b-rester` (db-migrations.sql). Rører ingenting: kører i en READ ONLY-transaktion og
-- ruller tilbage. Blokken overskriver 19 eksisterende funktioner uden selv at kontrollere deres krop; denne fil kræver, at de har præcis basens krop
-- (prod efter PR #777, 6e7736e2, §104; kroppene er uændrede siden PR #732, a76db943; samme md5'er som slutkontrollen i 2026-12-20-7b-l1b-rester-ddl-fortryd.sql), at ingen af de fire indeks og ingen af de
-- tre nye funktioner findes, og at kæden ikke har registreret gatekørsler (generator_version LIKE 'import-gate-%').
--
-- Kørsel (generalprøve og prod, lige før blokken): psql -X -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-21-7b-l1b-rester-foer.sql
-- Grøn: sidste linje er L1B_RESTER_FOER_OK. Rød: psql stopper med en af koderne (ERRCODE 55000) og et exit-kode forskellig fra 0:
--   L1B_RESTER_FOER_TRANSAKTION  filen kører ikke i en READ ONLY-transaktion (pooleren ignorerer PGOPTIONS; filen åbner selv BEGIN READ ONLY)
--   L1B_RESTER_FOER_KROP         en af de 19 funktioner har ikke basens krop (prods krop er ændret, eller blokken ligger allerede i basen)
--   L1B_RESTER_FOER_FINDES       et indeks eller en af de tre nye funktioner findes allerede (blokken er (delvist) kørt)
--   L1B_RESTER_FOER_GATE         der findes gatekørsler; uden blokken ville de være kildens nyeste kandidatkørsel
BEGIN READ ONLY;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';

DO $l1b_rester_foer$
DECLARE v_fejl text;
BEGIN
  IF current_setting('transaction_read_only') IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'L1B_RESTER_FOER_TRANSAKTION: filen skal køre i en READ ONLY-transaktion' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(x.sig, ', ' ORDER BY x.sig) INTO v_fejl
    FROM (VALUES
    ('private.import_fortryd_saet(uuid)','4e30a201709dad162a007fb873b7cf84'),
    ('private.import_fortryd_personer(text,jsonb)','9833e8e220c35725cb8f9fd720a7b0be'),
    ('private.begin_import_kerne(uuid,uuid,text,text,boolean)','88d5f5d958d73e7f55be593841df1a52'),
    ('private.import_vindue_vurder(uuid,boolean)','13fe4e1d598e592dca449d5984b803b2'),
    ('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)','fd22d042f0f36024fda1ed997eb9e263'),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)','31d01673e2964cb38e58a919f221a888'),
    ('public.red_apply_reimport_identity_rule(uuid,text,jsonb)','9ff650fc9d2b31cf6d180996794f34c9'),
    ('public.red_apply_reimport_spouse_create(uuid,text,jsonb)','f6690f47538cf201d092b351b7c96db9'),
    ('private.write_relation_persona(uuid,text,jsonb)','d3c529b877e599a14a2d8ca25d5dfd7c'),
    ('public.red_source_persona_queue(text,bigint,uuid,integer,text)','873f2e1a5068ed3bc5f99906ce177ef3'),
    ('public.red_source_persona_detail(uuid)','55393647d81f0b00401ce14f44cb1f6e'),
    ('public.red_afgoer_source_persona(uuid,integer,text,bigint,text,jsonb)','be176e7c8d12f50e70bde89fabb2f71d'),
    ('private.write_publication_identity(uuid,text,jsonb)','a5a6f50bb1b374259ebc6ff70062664b'),
    ('private.verify_publication_identity_input(uuid)','135b45d412bf31dd3b716fd4eb3980ee'),
    ('private.control_run_status(uuid)','9bd83b9b7287092c81c2f428496b3aed'),
    ('public.red_register_identity_control_run(uuid,text)','d51af991098cc7903d50d2f5980dded5'),
    ('private.check_family_corroboration(uuid,bigint,integer,text,jsonb)','e4c2809d07f79944d536c099570c88d8'),
    ('private.spouse_exception_projection(bigint)','a3b2d3265f2c96db50bdc623d9af895e'),
    ('private.person_purge_preview_fra_plan(bigint,jsonb)','05a106617f8f97eff44b2c08f5d8bd00')
    ) AS x(sig,md5)
   WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure(x.sig) AND md5(prosrc) = x.md5);
  IF v_fejl IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_RESTER_FOER_KROP: har ikke basens krop (eller mangler): %', v_fejl USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(x, ', ') INTO v_fejl FROM (
    SELECT 'indeks private.creation_import_source_id_idx' AS x WHERE to_regclass('private.creation_import_source_id_idx') IS NOT NULL
    UNION ALL SELECT 'indeks private.creation_import_fortrydelse_batch_idx' WHERE to_regclass('private.creation_import_fortrydelse_batch_idx') IS NOT NULL
    UNION ALL SELECT 'indeks private.creation_import_udskudt_interpretation_id_idx' WHERE to_regclass('private.creation_import_udskudt_interpretation_id_idx') IS NOT NULL
    UNION ALL SELECT 'indeks public.ix_change_event_vindue' WHERE to_regclass('public.ix_change_event_vindue') IS NOT NULL
    UNION ALL SELECT 'funktion private.gaeldende_kandidatkoersel(bigint)' WHERE to_regprocedure('private.gaeldende_kandidatkoersel(bigint)') IS NOT NULL
    UNION ALL SELECT 'funktion private.import_godkendelse_tillaeg(...)' WHERE to_regprocedure('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)') IS NOT NULL
    UNION ALL SELECT 'funktion private.import_vielser_er_familie(uuid,uuid)' WHERE to_regprocedure('private.import_vielser_er_familie(uuid,uuid)') IS NOT NULL
  ) y;
  IF v_fejl IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_RESTER_FOER_FINDES: findes allerede: %', v_fejl USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.source_persona_identity_candidate_run WHERE generator_version LIKE 'import-gate-%') THEN
    RAISE EXCEPTION 'L1B_RESTER_FOER_GATE: der findes gatekørsler (generator_version import-gate-%%)' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_foer$;
SELECT 'L1B_RESTER_FOER_OK' AS resultat;
ROLLBACK;
