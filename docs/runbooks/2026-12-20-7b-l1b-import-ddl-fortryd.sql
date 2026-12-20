\set ON_ERROR_STOP on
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
    FROM unnest(ARRAY['public.family', 'public.person', 'private.creation_import', 'private.creation_import_batch', 'private.creation_import_disposition', 'private.creation_import_fortrydelse', 'private.creation_import_fortrydelse_raekke', 'private.creation_import_godkendelse', 'private.creation_import_slettetilladelse', 'private.creation_import_udskudt', 'private.creation_import_write', 'private.interpretation', 'private.reimport_1939_authorization', 'private.reimport_authorization', 'private.reimport_batch', 'private.reimport_event']) WITH ORDINALITY u(t, nr) WHERE to_regclass(t) IS NOT NULL;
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
    'private.aegteskab_markoerer(text)',
    'private.begin_import_kerne(uuid,uuid,text,text,boolean)',
    'private.begin_reimport_kerne(uuid,text,text)',
    'private.boerneklausul_binding_state(uuid)',
    'private.check_import_regel(uuid,bigint,integer,text,jsonb)',
    'private.creation_import_raekke(text,jsonb)',
    'private.creation_import_slettetilladte_tabeller()',
    'private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)',
    'private.fact_create_har_sted(text)',
    'private.family_barn_ordinal(jsonb)',
    'private.family_create_payload_ok(text,jsonb,bigint)',
    'private.family_marriage_payload_ok(text,jsonb,bigint)',
    'private.foraeldre_par_vaerdi_ok(jsonb)',
    'private.import_daekning(uuid)',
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
    'private.import_vielse_noegle(uuid)',
    'private.import_vindue_persontabeller()',
    'private.import_vindue_vurder(uuid,boolean)',
    'private.koen_titelord(text)',
    'private.kraev_egen_person(uuid,bigint)',
    'private.kraev_egen_persona(uuid,uuid)',
    'private.person_from_persona_graense(jsonb)',
    'private.person_from_persona_grundlag(text,integer[],boolean,integer)',
    'private.person_purge_findes(bigint)',
    'private.person_purge_spoegelsesfamilier(bigint)',
    'private.persona_aar_og_faktum(uuid)',
    'private.slettetilladelse_giv(text,jsonb)',
    'private.slettetilladelse_ryd()',
    'private.slettetilladelse_tilladt(text,jsonb)',
    'private.udskudte_fjern(uuid)',
    'private.udskudte_skriv(uuid)',
    'private.udskyd_partner(bigint,bigint,integer,text,uuid)',
    'private.validate_import_authorization_metadata(jsonb)',
    'public.red_apply_reimport_fact_create(uuid,text,jsonb)',
    'public.red_apply_reimport_family_create(uuid,text,jsonb)',
    'public.red_apply_reimport_family_marriage(uuid,text,jsonb)',
    'public.red_apply_reimport_identity_rule(uuid,text,jsonb)',
    'public.red_apply_reimport_import_activate(uuid,text,jsonb)',
    'public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
    'public.red_apply_reimport_import_hide(uuid,text,jsonb)',
    'public.red_apply_reimport_import_reverse(uuid,text,jsonb)',
    'public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)',
    'public.red_apply_reimport_koen_rule(uuid,text,jsonb)',
    'public.red_apply_reimport_membership_create(uuid,text,jsonb)',
    'public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
    'public.red_apply_reimport_spouse_create(uuid,text,jsonb)',
    'public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
    'public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone,uuid,jsonb,text)',
    'public.red_begin_import_overgang(uuid,uuid,text,text)',
    'public.red_fortryd_import_preview(uuid)',
    'public.red_genaabn_import(uuid)',
    'public.red_import_daekning(uuid)',
    'public.red_import_skrevet(uuid)',
    'public.red_luk_import_vindue(uuid)'
  ]) f WHERE to_regprocedure(f) IS NULL;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_TILSTAND: blokkenes funktioner mangler (%) — er fortryd allerede kørt, eller er kun PR 2 lagt på? intet ændret', left(v_afvig, 400)
      USING ERRCODE = '55000';
  END IF;

  -- Drift: hver berørt funktion skal være præcis blokkenes (krop, search_path, rettighedssæt uden ejeren, SECURITY DEFINER,
  -- kommentar) og ejes af forbindelsens rolle.
  SELECT string_agg(format('%s: md5 %s/%s, search_path «%s»/«%s», rettigheder «%s»/«%s», security definer %s/%s, kommentar %s/%s, ejer %s',
                           e.sig, coalesce(n.md5, 'mangler'), e.md5, n.cfg, e.cfg, n.acl, e.acl, n.secdef, e.secdef, n.kom, e.kom, n.ejer), '; ')
    INTO v_afvig
    FROM (VALUES
    ('private.creation_import_projektion()', '355e9c07faf73674302df70e40e1bb17', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.creation_import_tabelklasse()', '31500bebd07601f58dd71ef5cb1ef44f', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', 'a89fec956ab3b5435245bfcbfdf6d4f0', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.kortred_7b_aaben(text,jsonb)', 'e385147e98a82a45ce09e0aed5490797', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_historik(bigint)', 'e3697e3f09915541a2674c564674047a', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_inventar()', '1012451163fc54d89550794c5f989089', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)', '0da1de9fb7588ce78fa4ec6ea021787c', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_preview_fra_plan(bigint,jsonb)', '05a106617f8f97eff44b2c08f5d8bd00', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_tilladt(text,jsonb)', 'd841a95a6117faadad29d571553ad8aa', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_undtagelser()', '6af894f57100e5bb098025bbc4d7154c', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.reject_evidence_mutation()', '63000f2070fecc2f5dfa183c75528dba', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.reject_narrative_publication_event_mutation()', '68ff5e900a5e7be33e0d7865b8a66122', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.relation_binding_state(uuid)', 'bffdd6ff316da003c99022e03df3e83f', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)', '3bcffd7e69bc2510c8d6e361f4e88911', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.validate_reimport_writer_config(jsonb)', '3f55d47412a203c076812c7048a5ef9a', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_begin_import_batch(uuid,uuid,text,text)', '1fbc68450bf523ba329f98899e365faa', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_begin_reimport(uuid,text,text)', 'c12d08e0001606ce74d5cb763b937d4c', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_decide_interpretation(uuid,integer,text,jsonb)', 'a2f3b5ad9fa647b5d0c320a6f83955c8', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_finalize_reimport(uuid)', '4a677d8797f8a6a9bdabd3eb3508bcd5', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_fortryd_change_set(bigint,boolean)', 'a0f403813c2c8899e98440b8f346e624', 'search_path=public', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_publicer_personer(bigint[])', '7157447061779f1f3990a181f5db4e71', 'search_path=public', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_publicer_udgave(bigint)', '2de336f90be9467dbc4eb4189afa389d', 'search_path=public', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_reimport_batch_result(uuid,uuid)', '91151b17c2ea2f4678c231af7ddeec13', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_slet_person_helt(bigint,text)', 'afc8f7a840138864245ea7c167dffe4f', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_slet_person_helt_preview(bigint)', '04f087c20fe057f9a46f70e581dfd109', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.aegteskab_markoerer(text)', '6b500b650a8d0692fcf5735efce6e20f', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.begin_import_kerne(uuid,uuid,text,text,boolean)', '88d5f5d958d73e7f55be593841df1a52', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.begin_reimport_kerne(uuid,text,text)', 'e279ace80215ef1d06ae3668707e04a9', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.boerneklausul_binding_state(uuid)', '71b33884187f6b0fd6c7ecea3f91563a', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)', '31d01673e2964cb38e58a919f221a888', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.creation_import_raekke(text,jsonb)', '3ee5f4f925d554b62cac9b520ed591e3', 'search_path=pg_catalog, private, TimeZone=UTC, extra_float_digits=1, IntervalStyle=postgres, bytea_output=hex', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.creation_import_slettetilladte_tabeller()', '77e78c992fb35192801e36f2fb227689', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)', '1d3b26c1ca702a5d8d2ef9888613f65b', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.fact_create_har_sted(text)', '53a2dd21c5696d1ce65ade188b342c58', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.family_barn_ordinal(jsonb)', 'bc266a98aa395b5468424f262dbf7b7e', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.family_create_payload_ok(text,jsonb,bigint)', 'e19816713488ae8e9b5053846b48eb8d', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.family_marriage_payload_ok(text,jsonb,bigint)', '4fc82d8725af4d27408fd7cc439d8e80', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.foraeldre_par_vaerdi_ok(jsonb)', 'da787e01d95bb92451eac72c35e4de96', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_daekning(uuid)', '7514b82217c79678dad288b9d39697d9', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_fortryd_beregn(uuid)', '2b8c5a3392ef383bf4fe6b93d4afe855', 'search_path=pg_catalog, public, private, TimeZone=UTC, extra_float_digits=1, IntervalStyle=postgres, bytea_output=hex', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_fortryd_entitet(text,bigint,integer)', 'f540ca03590a0c2072a0fb9c4ed0cf15', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_fortryd_personer(text,jsonb)', '9833e8e220c35725cb8f9fd720a7b0be', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_fortryd_raekkefoelge()', 'd831c9895a0a34b1d3f12e40e04a74f8', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_fortryd_saet(uuid)', '4e30a201709dad162a007fb873b7cf84', 'search_path=pg_catalog, public, private, TimeZone=UTC, extra_float_digits=1, IntervalStyle=postgres, bytea_output=hex', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_fortryd_slet_tabel(text)', '74458b6079fa5be92c4ad74ab6e5f46f', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_narrativer(uuid,boolean)', 'a083dbc9fd8b972b0a1a85b44ad7151b', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_overgang_guard(uuid,text,jsonb,text)', '943ea63220a4364f9bc1aed47dc06df6', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_overgang_laas(uuid,text)', 'abd36926173077d19eb9831d7e711a5b', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_overgang_startstatus(text)', '5abb47a586e5b588cf38d8f9d5c48e07', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_personer(uuid)', 'f9afa22c851dedb770119301ff8e4d45', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_vielse_noegle(uuid)', '36d37045b898101b016aa6bea6dd5a83', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_vindue_persontabeller()', 'b8a1c453b5aeea9ef0a85230cad25194', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.import_vindue_vurder(uuid,boolean)', '13fe4e1d598e592dca449d5984b803b2', 'search_path=pg_catalog, public, private, TimeZone=UTC', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.koen_titelord(text)', '8b9255035b6451b193779649f2ecd339', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.kraev_egen_person(uuid,bigint)', '271ff9e3319480f636322f59f27f335e', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.kraev_egen_persona(uuid,uuid)', 'da1686b1b44e9d32c7367f2941559159', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_from_persona_graense(jsonb)', '19c829db05a7fdedace2b39f933b2263', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_from_persona_grundlag(text,integer[],boolean,integer)', '77a50df63336cd3682d0b6635513d814', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_findes(bigint)', '6ab751a2c3c42acd6d1664dd033e8133', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_spoegelsesfamilier(bigint)', '302ecee8caf6aca2eef621cd6f46ceed', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.persona_aar_og_faktum(uuid)', '714c6ba5dfb82bf62689aefc96163130', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.slettetilladelse_giv(text,jsonb)', '688d331d58c7107247e3c1344b8bf40f', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.slettetilladelse_ryd()', '1ab650cabe5079ead518d01db1b10d1e', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.slettetilladelse_tilladt(text,jsonb)', '96c99f813e5236f1e1c02a8f800beba4', 'search_path=pg_catalog, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.udskudte_fjern(uuid)', '5d2a29dfe74f0dda3ef79d307eaa5273', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.udskudte_skriv(uuid)', '83adfd9b1d9b07e8f301c647659df1c6', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.udskyd_partner(bigint,bigint,integer,text,uuid)', '01c3e872b7157faaa4956a8c5328cf6b', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.validate_import_authorization_metadata(jsonb)', '86abab180f1dee365b525c804c2ef9dd', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_fact_create(uuid,text,jsonb)', '50a2d2cf4371f70efa5a1ed843b33b4e', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)', 'c583cb7c93f7fd3633562b8ed9c9f3e3', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_family_marriage(uuid,text,jsonb)', '1800f86342d04a5961f14fe2e325f09f', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_identity_rule(uuid,text,jsonb)', '9ff650fc9d2b31cf6d180996794f34c9', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_import_activate(uuid,text,jsonb)', '68cbe5549b42517b61b0e7582a76a5fe', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)', 'fd22d042f0f36024fda1ed997eb9e263', 'search_path=pg_catalog, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_import_hide(uuid,text,jsonb)', '9e9acab6df41c7cb6b0cc2539c29a5bd', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_import_reverse(uuid,text,jsonb)', '7f17b9c97732164c1a82e59ea7fcea8b', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)', '6b05deeba0252945f950a9503c638d3b', 'search_path=pg_catalog, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_koen_rule(uuid,text,jsonb)', '6297dc21adb7e456bf8b2c0363108612', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_membership_create(uuid,text,jsonb)', 'c3656d4a00519a7b8668fb5d257d7639', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)', 'e4e405b0deb57a8f21a3e8ff03ae1e22', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_spouse_create(uuid,text,jsonb)', 'f6690f47538cf201d092b351b7c96db9', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_apply_reimport_spouse_name(uuid,text,jsonb)', '9d3f00a98c7953820bd5d60608a2cf11', 'search_path=pg_catalog, public, private, extensions', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone,uuid,jsonb,text)', '2c03076d8acaf75aa258ec8d72696a8f', 'search_path=pg_catalog, private', 'service_role:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_begin_import_overgang(uuid,uuid,text,text)', '71146b4b2ad1cb05da4286d174ffb3f8', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_fortryd_import_preview(uuid)', 'c28ec817b895b23fb4b6a781b480420d', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_genaabn_import(uuid)', 'd1adf875a0013e129e11e8522ff8e0e1', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_import_daekning(uuid)', 'ca6688ebcee6614e3bbddb9c3b149a14', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_import_skrevet(uuid)', '5f56ed1b3e3adc1879b9e398f29a8d9a', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_luk_import_vindue(uuid)', '9b2d0d3f97d13d47345276f8207d227c', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e')
    ) AS e(sig, md5, cfg, acl, secdef, kom)
    LEFT JOIN LATERAL (
      SELECT md5(p.prosrc) AS md5, coalesce(array_to_string(p.proconfig, ', '), '') AS cfg, (SELECT coalesce(string_agg(CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END || ':' ||
                   x.privilege_type || CASE WHEN x.is_grantable THEN '*' ELSE '' END, ',' ORDER BY 1), '')
              FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x WHERE x.grantee <> p.proowner) AS acl, p.prosecdef AS secdef,
             md5(coalesce(obj_description(p.oid, 'pg_proc'), '')) AS kom, p.proowner::regrole::text AS ejer,
             p.proowner = (SELECT oid FROM pg_roles WHERE rolname = current_user) AS egen
        FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig)) n ON true
   WHERE n.md5 IS NULL OR n.md5 <> e.md5 OR n.cfg <> e.cfg OR n.acl <> e.acl OR n.secdef <> e.secdef OR n.kom <> e.kom
      OR NOT n.egen;
  IF v_afvig IS NULL AND md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass)) <> 'c50cdf643770e9586f09639a241edc4b' THEN
    v_afvig := 'viewet private.reimport_1939_authorization';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO v_ops FROM pg_catalog.pg_constraint
   WHERE conname = 'reimport_event_operation_check' AND conrelid = 'private.reimport_event'::regclass;
  IF v_afvig IS NULL AND v_ops IS DISTINCT FROM 'CHECK ((operation = ANY (''{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}''::text[])))' THEN
    v_afvig := 'reimport_event_operation_check';
  END IF;
  -- Afhængigheder af de tabeller og kolonner, der droppes: præcis blokkenes (et indeks, en constraint, et view eller en
  -- trigger, der er kommet til siden, ville ellers forsvinde lydløst eller stoppe midtvejs).
  IF v_afvig IS NULL THEN
    SELECT coalesce(array_agg(DISTINCT regexp_replace(o.type || ' ' || o.identity, '_[0-9]{5,}', '_N', 'g') || ' -> ' ||
                     regexp_replace(r.type || ' ' || r.identity, '_[0-9]{5,}', '_N', 'g') || ' ' || d.deptype::text
                     ORDER BY regexp_replace(o.type || ' ' || o.identity, '_[0-9]{5,}', '_N', 'g') || ' -> ' ||
                     regexp_replace(r.type || ' ' || r.identity, '_[0-9]{5,}', '_N', 'g') || ' ' || d.deptype::text), '{}')
  FROM pg_depend d
  JOIN (SELECT to_regclass(t) AS rel, NULL::name AS att FROM unnest(ARRAY['private.creation_import_disposition','private.creation_import_fortrydelse_raekke','private.creation_import_fortrydelse','private.creation_import_godkendelse','private.creation_import_slettetilladelse','private.creation_import_udskudt']::text[]) t
        UNION ALL SELECT to_regclass(k[1]), k[2]::name FROM (SELECT string_to_array(x, '|') k FROM unnest(ARRAY['private.creation_import|publiceret_at','private.creation_import|koersel','private.creation_import_batch|koersel','private.reimport_authorization|manifest_text_sha256','private.reimport_authorization|import_metadata']::text[]) x) y) m
    ON d.refclassid = 'pg_class'::regclass AND d.refobjid = m.rel
   AND (m.att IS NULL OR d.refobjsubid = (SELECT a.attnum FROM pg_attribute a WHERE a.attrelid = m.rel AND a.attname = m.att))
  CROSS JOIN LATERAL pg_identify_object(d.classid, d.objid, d.objsubid) o
  CROSS JOIN LATERAL pg_identify_object(d.refclassid, d.refobjid, d.refobjsubid) r INTO v_afh;
    SELECT string_agg(x, '; ') INTO v_afvig FROM (
      (SELECT unnest(v_afh) EXCEPT SELECT unnest(ARRAY[
      'default value for private.creation_import_batch.koersel -> table column private.creation_import_batch.koersel a',
      'default value for private.creation_import_disposition.afgjort_at -> table column private.creation_import_disposition.afgjort_at a',
      'default value for private.creation_import_disposition.id -> table column private.creation_import_disposition.id a',
      'default value for private.creation_import_fortrydelse_raekke.person_ids -> table column private.creation_import_fortrydelse_raekke.person_ids a',
      'default value for private.creation_import_fortrydelse.created_at -> table column private.creation_import_fortrydelse.created_at a',
      'default value for private.creation_import_fortrydelse.id -> table column private.creation_import_fortrydelse.id a',
      'default value for private.creation_import_godkendelse.godkendt_at -> table column private.creation_import_godkendelse.godkendt_at a',
      'default value for private.creation_import_udskudt.id -> table column private.creation_import_udskudt.id a',
      'default value for private.creation_import_udskudt.oprettet_at -> table column private.creation_import_udskudt.oprettet_at a',
      'default value for private.creation_import_udskudt.rolle -> table column private.creation_import_udskudt.rolle a',
      'default value for private.creation_import_udskudt.status -> table column private.creation_import_udskudt.status a',
      'default value for private.creation_import.koersel -> table column private.creation_import.koersel a',
      'index private.creation_import_disposition_person_id_idx -> table column private.creation_import_disposition.person_id a',
      'index private.creation_import_fortrydelse_import_idx -> table column private.creation_import_fortrydelse.import_id a',
      'index private.creation_import_fortrydelse_raekke_person_idx -> table column private.creation_import_fortrydelse_raekke.person_ids a',
      'index private.creation_import_udskudt_family_id_idx -> table column private.creation_import_udskudt.family_id a',
      'index private.creation_import_udskudt_person_id_idx -> table column private.creation_import_udskudt.person_id a',
      'rule "_RETURN" on private.reimport_1939_authorization -> table column private.reimport_authorization.import_metadata n',
      'rule "_RETURN" on private.reimport_1939_authorization -> table column private.reimport_authorization.manifest_text_sha256 n',
      'table constraint creation_import_batch_koersel_check on private.creation_import_batch -> table column private.creation_import_batch.koersel a',
      'table constraint creation_import_batch_koersel_check on private.creation_import_batch -> table column private.creation_import_batch.koersel n',
      'table constraint creation_import_disposition_art_check on private.creation_import_disposition -> table column private.creation_import_disposition.art a',
      'table constraint creation_import_disposition_art_check on private.creation_import_disposition -> table column private.creation_import_disposition.art n',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.art a',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.art n',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.person_id a',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.person_id n',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.art a',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.import_id a',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.koersel a',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.noegle a',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_disposition.import_id a',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_disposition.koersel a',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_godkendelse.import_id n',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_godkendelse.koersel n',
      'table constraint creation_import_disposition_noegle_check on private.creation_import_disposition -> table column private.creation_import_disposition.noegle a',
      'table constraint creation_import_disposition_noegle_check on private.creation_import_disposition -> table column private.creation_import_disposition.noegle n',
      'table constraint creation_import_disposition_pakke_sha256_check on private.creation_import_disposition -> table column private.creation_import_disposition.pakke_sha256 a',
      'table constraint creation_import_disposition_pakke_sha256_check on private.creation_import_disposition -> table column private.creation_import_disposition.pakke_sha256 n',
      'table constraint creation_import_disposition_person_id_fkey on private.creation_import_disposition -> table column private.creation_import_disposition.person_id a',
      'table constraint creation_import_disposition_pkey on private.creation_import_disposition -> table column private.creation_import_disposition.id a',
      'table constraint creation_import_fortrydelse_antal_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.antal a',
      'table constraint creation_import_fortrydelse_antal_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.antal n',
      'table constraint creation_import_fortrydelse_batch_id_fkey on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.batch_id a',
      'table constraint creation_import_fortrydelse_efter_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.efter_sha256 a',
      'table constraint creation_import_fortrydelse_efter_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.efter_sha256 n',
      'table constraint creation_import_fortrydelse_foer_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.foer_sha256 a',
      'table constraint creation_import_fortrydelse_foer_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.foer_sha256 n',
      'table constraint creation_import_fortrydelse_import_id_fkey on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.import_id a',
      'table constraint creation_import_fortrydelse_pkey on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.id a',
      'table constraint creation_import_fortrydelse_preview_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.preview_sha256 a',
      'table constraint creation_import_fortrydelse_preview_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.preview_sha256 n',
      'table constraint creation_import_fortrydelse_raekke_fortrydelse_id_fkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.fortrydelse_id a',
      'table constraint creation_import_fortrydelse_raekke_fortrydelse_id_fkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse.id n',
      'table constraint creation_import_fortrydelse_raekke_pk_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.pk a',
      'table constraint creation_import_fortrydelse_raekke_pk_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.pk n',
      'table constraint creation_import_fortrydelse_raekke_pkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.fortrydelse_id a',
      'table constraint creation_import_fortrydelse_raekke_pkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.pk a',
      'table constraint creation_import_fortrydelse_raekke_pkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.tabel a',
      'table constraint creation_import_fortrydelse_raekke_raekke_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.raekke a',
      'table constraint creation_import_fortrydelse_raekke_raekke_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.raekke n',
      'table constraint creation_import_fortrydelse_raekke_tabel_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.tabel a',
      'table constraint creation_import_fortrydelse_raekke_tabel_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.tabel n',
      'table constraint creation_import_godkendelse_afgoerelse_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.afgoerelse_sha256 a',
      'table constraint creation_import_godkendelse_afgoerelse_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.afgoerelse_sha256 n',
      'table constraint creation_import_godkendelse_import_id_fkey on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.import_id a',
      'table constraint creation_import_godkendelse_koersel_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.koersel a',
      'table constraint creation_import_godkendelse_koersel_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.koersel n',
      'table constraint creation_import_godkendelse_payload_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.payload_sha256 a',
      'table constraint creation_import_godkendelse_payload_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.payload_sha256 n',
      'table constraint creation_import_godkendelse_pkey on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.import_id a',
      'table constraint creation_import_godkendelse_pkey on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.koersel a',
      'table constraint creation_import_godkendelse_s3_batch_ids_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_batch_ids a',
      'table constraint creation_import_godkendelse_s3_batch_ids_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_batch_ids n',
      'table constraint creation_import_godkendelse_s3_pakke_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_pakke_sha256 a',
      'table constraint creation_import_godkendelse_s3_pakke_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_pakke_sha256 n',
      'table constraint creation_import_koersel_check on private.creation_import -> table column private.creation_import.koersel a',
      'table constraint creation_import_koersel_check on private.creation_import -> table column private.creation_import.koersel n',
      'table constraint creation_import_slettetilladelse_pk_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.pk a',
      'table constraint creation_import_slettetilladelse_pk_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.pk n',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.backend_pid a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.batch_id a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.pk a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.tabel a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.xid a',
      'table constraint creation_import_slettetilladelse_tabel_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.tabel a',
      'table constraint creation_import_slettetilladelse_tabel_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.tabel n',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.promotion_id a',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.promotion_id n',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.skrevet_at a',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.skrevet_at n',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status a',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status n',
      'table constraint creation_import_udskudt_element_id_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.element_id a',
      'table constraint creation_import_udskudt_element_id_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.element_id n',
      'table constraint creation_import_udskudt_family_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.family_id a',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id a',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id n',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status a',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status n',
      'table constraint creation_import_udskudt_import_id_element_id_person_id_key on private.creation_import_udskudt -> table column private.creation_import_udskudt.element_id a',
      'table constraint creation_import_udskudt_import_id_element_id_person_id_key on private.creation_import_udskudt -> table column private.creation_import_udskudt.import_id a',
      'table constraint creation_import_udskudt_import_id_element_id_person_id_key on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id a',
      'table constraint creation_import_udskudt_import_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.import_id a',
      'table constraint creation_import_udskudt_interpretation_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.interpretation_id a',
      'table constraint creation_import_udskudt_interpretation_version_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.interpretation_version a',
      'table constraint creation_import_udskudt_interpretation_version_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.interpretation_version n',
      'table constraint creation_import_udskudt_konfidens_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.konfidens a',
      'table constraint creation_import_udskudt_konfidens_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.konfidens n',
      'table constraint creation_import_udskudt_person_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id a',
      'table constraint creation_import_udskudt_person_sha256_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_sha256 a',
      'table constraint creation_import_udskudt_person_sha256_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_sha256 n',
      'table constraint creation_import_udskudt_pkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.id a',
      'table constraint creation_import_udskudt_rolle_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.rolle a',
      'table constraint creation_import_udskudt_rolle_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.rolle n',
      'table constraint creation_import_udskudt_status_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status a',
      'table constraint creation_import_udskudt_status_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status n',
      'table constraint reimport_authorization_manifest_text_sha256_check on private.reimport_authorization -> table column private.reimport_authorization.manifest_text_sha256 a',
      'table constraint reimport_authorization_manifest_text_sha256_check on private.reimport_authorization -> table column private.reimport_authorization.manifest_text_sha256 n',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_disposition i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_fortrydelse i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_fortrydelse_raekke i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_godkendelse i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_slettetilladelse i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_udskudt i',
      'trigger trg_creation_import on private.creation_import_disposition -> table private.creation_import_disposition a',
      'trigger trg_creation_import on private.creation_import_fortrydelse -> table private.creation_import_fortrydelse a',
      'trigger trg_creation_import on private.creation_import_fortrydelse_raekke -> table private.creation_import_fortrydelse_raekke a',
      'trigger trg_creation_import on private.creation_import_godkendelse -> table private.creation_import_godkendelse a',
      'trigger trg_creation_import on private.creation_import_slettetilladelse -> table private.creation_import_slettetilladelse a',
      'trigger trg_creation_import on private.creation_import_udskudt -> table private.creation_import_udskudt a',
      'trigger trg_creation_import_truncate on private.creation_import_disposition -> table private.creation_import_disposition a',
      'trigger trg_creation_import_truncate on private.creation_import_fortrydelse -> table private.creation_import_fortrydelse a',
      'trigger trg_creation_import_truncate on private.creation_import_fortrydelse_raekke -> table private.creation_import_fortrydelse_raekke a',
      'trigger trg_creation_import_truncate on private.creation_import_godkendelse -> table private.creation_import_godkendelse a',
      'trigger trg_creation_import_truncate on private.creation_import_slettetilladelse -> table private.creation_import_slettetilladelse a',
      'trigger trg_creation_import_truncate on private.creation_import_udskudt -> table private.creation_import_udskudt a',
      'type private.creation_import_disposition -> table private.creation_import_disposition i',
      'type private.creation_import_fortrydelse -> table private.creation_import_fortrydelse i',
      'type private.creation_import_fortrydelse_raekke -> table private.creation_import_fortrydelse_raekke i',
      'type private.creation_import_godkendelse -> table private.creation_import_godkendelse i',
      'type private.creation_import_slettetilladelse -> table private.creation_import_slettetilladelse i',
      'type private.creation_import_udskudt -> table private.creation_import_udskudt i']::text[])) UNION ALL
      (SELECT '(mangler) ' || x FROM (SELECT unnest(ARRAY[
      'default value for private.creation_import_batch.koersel -> table column private.creation_import_batch.koersel a',
      'default value for private.creation_import_disposition.afgjort_at -> table column private.creation_import_disposition.afgjort_at a',
      'default value for private.creation_import_disposition.id -> table column private.creation_import_disposition.id a',
      'default value for private.creation_import_fortrydelse_raekke.person_ids -> table column private.creation_import_fortrydelse_raekke.person_ids a',
      'default value for private.creation_import_fortrydelse.created_at -> table column private.creation_import_fortrydelse.created_at a',
      'default value for private.creation_import_fortrydelse.id -> table column private.creation_import_fortrydelse.id a',
      'default value for private.creation_import_godkendelse.godkendt_at -> table column private.creation_import_godkendelse.godkendt_at a',
      'default value for private.creation_import_udskudt.id -> table column private.creation_import_udskudt.id a',
      'default value for private.creation_import_udskudt.oprettet_at -> table column private.creation_import_udskudt.oprettet_at a',
      'default value for private.creation_import_udskudt.rolle -> table column private.creation_import_udskudt.rolle a',
      'default value for private.creation_import_udskudt.status -> table column private.creation_import_udskudt.status a',
      'default value for private.creation_import.koersel -> table column private.creation_import.koersel a',
      'index private.creation_import_disposition_person_id_idx -> table column private.creation_import_disposition.person_id a',
      'index private.creation_import_fortrydelse_import_idx -> table column private.creation_import_fortrydelse.import_id a',
      'index private.creation_import_fortrydelse_raekke_person_idx -> table column private.creation_import_fortrydelse_raekke.person_ids a',
      'index private.creation_import_udskudt_family_id_idx -> table column private.creation_import_udskudt.family_id a',
      'index private.creation_import_udskudt_person_id_idx -> table column private.creation_import_udskudt.person_id a',
      'rule "_RETURN" on private.reimport_1939_authorization -> table column private.reimport_authorization.import_metadata n',
      'rule "_RETURN" on private.reimport_1939_authorization -> table column private.reimport_authorization.manifest_text_sha256 n',
      'table constraint creation_import_batch_koersel_check on private.creation_import_batch -> table column private.creation_import_batch.koersel a',
      'table constraint creation_import_batch_koersel_check on private.creation_import_batch -> table column private.creation_import_batch.koersel n',
      'table constraint creation_import_disposition_art_check on private.creation_import_disposition -> table column private.creation_import_disposition.art a',
      'table constraint creation_import_disposition_art_check on private.creation_import_disposition -> table column private.creation_import_disposition.art n',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.art a',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.art n',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.person_id a',
      'table constraint creation_import_disposition_check on private.creation_import_disposition -> table column private.creation_import_disposition.person_id n',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.art a',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.import_id a',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.koersel a',
      'table constraint creation_import_disposition_import_id_koersel_art_noegle_key on private.creation_import_disposition -> table column private.creation_import_disposition.noegle a',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_disposition.import_id a',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_disposition.koersel a',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_godkendelse.import_id n',
      'table constraint creation_import_disposition_import_id_koersel_fkey on private.creation_import_disposition -> table column private.creation_import_godkendelse.koersel n',
      'table constraint creation_import_disposition_noegle_check on private.creation_import_disposition -> table column private.creation_import_disposition.noegle a',
      'table constraint creation_import_disposition_noegle_check on private.creation_import_disposition -> table column private.creation_import_disposition.noegle n',
      'table constraint creation_import_disposition_pakke_sha256_check on private.creation_import_disposition -> table column private.creation_import_disposition.pakke_sha256 a',
      'table constraint creation_import_disposition_pakke_sha256_check on private.creation_import_disposition -> table column private.creation_import_disposition.pakke_sha256 n',
      'table constraint creation_import_disposition_person_id_fkey on private.creation_import_disposition -> table column private.creation_import_disposition.person_id a',
      'table constraint creation_import_disposition_pkey on private.creation_import_disposition -> table column private.creation_import_disposition.id a',
      'table constraint creation_import_fortrydelse_antal_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.antal a',
      'table constraint creation_import_fortrydelse_antal_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.antal n',
      'table constraint creation_import_fortrydelse_batch_id_fkey on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.batch_id a',
      'table constraint creation_import_fortrydelse_efter_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.efter_sha256 a',
      'table constraint creation_import_fortrydelse_efter_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.efter_sha256 n',
      'table constraint creation_import_fortrydelse_foer_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.foer_sha256 a',
      'table constraint creation_import_fortrydelse_foer_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.foer_sha256 n',
      'table constraint creation_import_fortrydelse_import_id_fkey on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.import_id a',
      'table constraint creation_import_fortrydelse_pkey on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.id a',
      'table constraint creation_import_fortrydelse_preview_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.preview_sha256 a',
      'table constraint creation_import_fortrydelse_preview_sha256_check on private.creation_import_fortrydelse -> table column private.creation_import_fortrydelse.preview_sha256 n',
      'table constraint creation_import_fortrydelse_raekke_fortrydelse_id_fkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.fortrydelse_id a',
      'table constraint creation_import_fortrydelse_raekke_fortrydelse_id_fkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse.id n',
      'table constraint creation_import_fortrydelse_raekke_pk_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.pk a',
      'table constraint creation_import_fortrydelse_raekke_pk_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.pk n',
      'table constraint creation_import_fortrydelse_raekke_pkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.fortrydelse_id a',
      'table constraint creation_import_fortrydelse_raekke_pkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.pk a',
      'table constraint creation_import_fortrydelse_raekke_pkey on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.tabel a',
      'table constraint creation_import_fortrydelse_raekke_raekke_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.raekke a',
      'table constraint creation_import_fortrydelse_raekke_raekke_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.raekke n',
      'table constraint creation_import_fortrydelse_raekke_tabel_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.tabel a',
      'table constraint creation_import_fortrydelse_raekke_tabel_check on private.creation_import_fortrydelse_raekke -> table column private.creation_import_fortrydelse_raekke.tabel n',
      'table constraint creation_import_godkendelse_afgoerelse_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.afgoerelse_sha256 a',
      'table constraint creation_import_godkendelse_afgoerelse_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.afgoerelse_sha256 n',
      'table constraint creation_import_godkendelse_import_id_fkey on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.import_id a',
      'table constraint creation_import_godkendelse_koersel_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.koersel a',
      'table constraint creation_import_godkendelse_koersel_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.koersel n',
      'table constraint creation_import_godkendelse_payload_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.payload_sha256 a',
      'table constraint creation_import_godkendelse_payload_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.payload_sha256 n',
      'table constraint creation_import_godkendelse_pkey on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.import_id a',
      'table constraint creation_import_godkendelse_pkey on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.koersel a',
      'table constraint creation_import_godkendelse_s3_batch_ids_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_batch_ids a',
      'table constraint creation_import_godkendelse_s3_batch_ids_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_batch_ids n',
      'table constraint creation_import_godkendelse_s3_pakke_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_pakke_sha256 a',
      'table constraint creation_import_godkendelse_s3_pakke_sha256_check on private.creation_import_godkendelse -> table column private.creation_import_godkendelse.s3_pakke_sha256 n',
      'table constraint creation_import_koersel_check on private.creation_import -> table column private.creation_import.koersel a',
      'table constraint creation_import_koersel_check on private.creation_import -> table column private.creation_import.koersel n',
      'table constraint creation_import_slettetilladelse_pk_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.pk a',
      'table constraint creation_import_slettetilladelse_pk_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.pk n',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.backend_pid a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.batch_id a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.pk a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.tabel a',
      'table constraint creation_import_slettetilladelse_pkey on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.xid a',
      'table constraint creation_import_slettetilladelse_tabel_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.tabel a',
      'table constraint creation_import_slettetilladelse_tabel_check on private.creation_import_slettetilladelse -> table column private.creation_import_slettetilladelse.tabel n',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.promotion_id a',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.promotion_id n',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.skrevet_at a',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.skrevet_at n',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status a',
      'table constraint creation_import_udskudt_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status n',
      'table constraint creation_import_udskudt_element_id_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.element_id a',
      'table constraint creation_import_udskudt_element_id_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.element_id n',
      'table constraint creation_import_udskudt_family_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.family_id a',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id a',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id n',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status a',
      'table constraint creation_import_udskudt_forberedt_person_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status n',
      'table constraint creation_import_udskudt_import_id_element_id_person_id_key on private.creation_import_udskudt -> table column private.creation_import_udskudt.element_id a',
      'table constraint creation_import_udskudt_import_id_element_id_person_id_key on private.creation_import_udskudt -> table column private.creation_import_udskudt.import_id a',
      'table constraint creation_import_udskudt_import_id_element_id_person_id_key on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id a',
      'table constraint creation_import_udskudt_import_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.import_id a',
      'table constraint creation_import_udskudt_interpretation_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.interpretation_id a',
      'table constraint creation_import_udskudt_interpretation_version_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.interpretation_version a',
      'table constraint creation_import_udskudt_interpretation_version_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.interpretation_version n',
      'table constraint creation_import_udskudt_konfidens_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.konfidens a',
      'table constraint creation_import_udskudt_konfidens_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.konfidens n',
      'table constraint creation_import_udskudt_person_id_fkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_id a',
      'table constraint creation_import_udskudt_person_sha256_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_sha256 a',
      'table constraint creation_import_udskudt_person_sha256_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.person_sha256 n',
      'table constraint creation_import_udskudt_pkey on private.creation_import_udskudt -> table column private.creation_import_udskudt.id a',
      'table constraint creation_import_udskudt_rolle_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.rolle a',
      'table constraint creation_import_udskudt_rolle_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.rolle n',
      'table constraint creation_import_udskudt_status_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status a',
      'table constraint creation_import_udskudt_status_check on private.creation_import_udskudt -> table column private.creation_import_udskudt.status n',
      'table constraint reimport_authorization_manifest_text_sha256_check on private.reimport_authorization -> table column private.reimport_authorization.manifest_text_sha256 a',
      'table constraint reimport_authorization_manifest_text_sha256_check on private.reimport_authorization -> table column private.reimport_authorization.manifest_text_sha256 n',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_disposition i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_fortrydelse i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_fortrydelse_raekke i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_godkendelse i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_slettetilladelse i',
      'toast table pg_toast.pg_toast_N -> table private.creation_import_udskudt i',
      'trigger trg_creation_import on private.creation_import_disposition -> table private.creation_import_disposition a',
      'trigger trg_creation_import on private.creation_import_fortrydelse -> table private.creation_import_fortrydelse a',
      'trigger trg_creation_import on private.creation_import_fortrydelse_raekke -> table private.creation_import_fortrydelse_raekke a',
      'trigger trg_creation_import on private.creation_import_godkendelse -> table private.creation_import_godkendelse a',
      'trigger trg_creation_import on private.creation_import_slettetilladelse -> table private.creation_import_slettetilladelse a',
      'trigger trg_creation_import on private.creation_import_udskudt -> table private.creation_import_udskudt a',
      'trigger trg_creation_import_truncate on private.creation_import_disposition -> table private.creation_import_disposition a',
      'trigger trg_creation_import_truncate on private.creation_import_fortrydelse -> table private.creation_import_fortrydelse a',
      'trigger trg_creation_import_truncate on private.creation_import_fortrydelse_raekke -> table private.creation_import_fortrydelse_raekke a',
      'trigger trg_creation_import_truncate on private.creation_import_godkendelse -> table private.creation_import_godkendelse a',
      'trigger trg_creation_import_truncate on private.creation_import_slettetilladelse -> table private.creation_import_slettetilladelse a',
      'trigger trg_creation_import_truncate on private.creation_import_udskudt -> table private.creation_import_udskudt a',
      'type private.creation_import_disposition -> table private.creation_import_disposition i',
      'type private.creation_import_fortrydelse -> table private.creation_import_fortrydelse i',
      'type private.creation_import_fortrydelse_raekke -> table private.creation_import_fortrydelse_raekke i',
      'type private.creation_import_godkendelse -> table private.creation_import_godkendelse i',
      'type private.creation_import_slettetilladelse -> table private.creation_import_slettetilladelse i',
      'type private.creation_import_udskudt -> table private.creation_import_udskudt i']::text[]) EXCEPT SELECT unnest(v_afh)) m(x))) d(x);
    IF v_afvig IS NOT NULL THEN v_afvig := 'afhængigheder: ' || v_afvig; END IF;
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DRIFT: afviger fra blokkene (nu/blokkene): %; stop og afklar — intet ændret', left(v_afvig, 1500)
      USING ERRCODE = '55000';
  END IF;

  -- Data: intet må gå tabt (tabellerne er låst, så tallet holder til COMMIT).
  FOREACH v_tabel IN ARRAY ARRAY['creation_import', 'creation_import_batch', 'creation_import_write', 'creation_import_disposition', 'creation_import_fortrydelse_raekke', 'creation_import_fortrydelse', 'creation_import_godkendelse', 'creation_import_slettetilladelse', 'creation_import_udskudt'] LOOP
    EXECUTE format('SELECT count(*) FROM private.%I', v_tabel) INTO v_n;
    IF v_n <> 0 THEN
      RAISE EXCEPTION 'L1B_DDL_FORTRYD_DATA: private.% har % rækker — en import har skrevet; fortryd ville slette data. Intet ændret', v_tabel, v_n
        USING ERRCODE = '55000';
    END IF;
  END LOOP;
  SELECT count(*) INTO v_n FROM private.reimport_authorization WHERE import_metadata IS NOT NULL OR manifest_text_sha256 IS NOT NULL;
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DATA: % reimport_authorization har import_metadata/manifest_text_sha256 — intet ændret', v_n
      USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM private.reimport_event WHERE operation = ANY (ARRAY['fact_create', 'family_create', 'family_marriage', 'identity_rule', 'import_activate', 'import_godkendelse', 'import_hide', 'import_reverse', 'interpretation_accept', 'koen_rule', 'membership_create', 'person_from_persona', 'spouse_create', 'spouse_name']);
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_DATA: % reimport_event har en af L1b''s nye operationer — intet ændret', v_n
      USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_DDL_FORTRYD_VAGT_OK: 89 funktioner, viewet, CHECK''en og % afhængigheder er blokkenes; ingen importdata', cardinality(v_afh);
END
$l1b_ddl_fortryd_vagt$;

-- 1. De 25 erstattede funktioners kroppe fra 65725957 (CREATE OR REPLACE sætter SECURITY DEFINER og search_path fra
--    definitionen og bevarer ejer, rettigheder og kommentar; rettighederne lægges tilbage i trin 1b).
-- private.creation_import_projektion()
CREATE OR REPLACE FUNCTION private.creation_import_projektion()
 RETURNS TABLE(tabel text, kolonne text, art text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT * FROM (VALUES
    -- egen: person.staged/levende/privat (ægtefællewriteren) og koen (S7).
    ('person', 'staged', 'egen'),
    ('person', 'levende', 'egen'),
    ('person', 'privat', 'egen'),
    ('person', 'koen', 'egen'),
    ('slaegt', 'status', 'egen'),
    ('narrative', 'privat', 'egen'),
    -- narrative har ingen published_at; bindingens BEFORE-trigger sætter den ved publicering (Codex fund 1).
    ('private.narrative_record_publication', 'status', 'egen'),
    ('private.narrative_record_publication', 'published_at', 'egen'),
    -- Præcis SET-listen i decide_source_persona_identity's ON CONFLICT (source_persona_id) DO UPDATE.
    ('private.source_persona_identity', 'canonical_person_id', 'egen'),
    ('private.source_persona_identity', 'decision_status', 'egen'),
    ('private.source_persona_identity', 'version', 'egen'),
    ('private.source_persona_identity', 'evidence', 'egen'),
    ('private.source_persona_identity', 'decided_by', 'egen'),
    ('private.source_persona_identity', 'decided_by_name', 'egen'),
    ('private.source_persona_identity', 'decided_at', 'egen'),
    ('private.source_persona_identity', 'updated_at', 'egen'),
    -- cache: visningscachen (invariant 4) = version_pk_registry.skip_cols for person.
    ('person', 'visning_navn', 'cache'),
    ('person', 'visning_foedt', 'cache'),
    ('person', 'visning_doed', 'cache'),
    ('person', 'visning_titel', 'cache'),
    ('person', 'visning_efternavn', 'cache'),
    ('person', 'visning_fuldt_navn', 'cache'),
    ('person', 'visning_floruit', 'cache'),
    -- cache: slægtsnavnskarantænen, som regen_person_visning upserter (ON CONFLICT (person_id) DO UPDATE SET n_distinct,
    -- noteret_at), også for fremmede personer.
    ('slaegtsnavn_karantaene', 'n_distinct', 'cache'),
    ('slaegtsnavn_karantaene', 'noteret_at', 'cache'),
    -- cache: ejerperioden (kort spor 3, invariant 4) = version_pk_registry.skip_cols for relation; trg_relation_periode
    -- skriver dem ved hver skrivning af relationen, også på fremmede rækker.
    ('relation', 'ejerperiode_start_min', 'cache'),
    ('relation', 'ejerperiode_start_max', 'cache'),
    ('relation', 'ejerperiode_end_min', 'cache'),
    ('relation', 'ejerperiode_end_max', 'cache'),
    ('relation', 'ejerperiode_type', 'cache')
  ) v(tabel, kolonne, art)
$function$;

-- private.creation_import_tabelklasse()
CREATE OR REPLACE FUNCTION private.creation_import_tabelklasse()
 RETURNS TABLE(tabel text, klasse text, begrundelse text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT * FROM (VALUES
    -- slettes: importens kanoniske rækker og hele identitets- og narrativpubliceringsstrømmen (spec §6.2 pkt. 3).
    ('person', 'slettes', 'importens personer'),
    ('person_external_id', 'slettes', 'eksterne id''er for importens personer'),
    ('fact', 'slettes', 'importens fakta'),
    ('assertion', 'slettes', 'importens påstande (undtagelsen fra invariant 1, afgrænset i spec §6.2 pkt. 3)'),
    ('citation', 'slettes', 'importens citationer'),
    ('conclusion', 'slettes', 'importens konklusioner'),
    ('relation', 'slettes', 'importens relationer'),
    ('family', 'slettes', 'importens familier'),
    ('family_member', 'slettes', 'importens familiemedlemskaber'),
    ('person_slaegt_membership', 'slettes', 'slægtsmedlemskaber for importens personer'),
    ('person_lineage_membership', 'slettes', 'linjemedlemskaber for importens personer'),
    ('narrative', 'slettes', 'importens personnarrativer'),
    ('place', 'slettes', 'nye steder, importen opretter'),
    ('place_navneform', 'slettes', 'navneformer for nye steder, importen opretter; importens fortryd sletter dem'),
    ('fact_stedform', 'slettes', 'importens koblinger fra fakta til navneformer; slettes med faktummet'),
    ('estate', 'slettes', 'nye godser, importen opretter'),
    ('organisation', 'slettes', 'nye organisationer, importen opretter'),
    ('text_mention', 'slettes', 'afledt linkindeks: narrativ-triggeren indsætter i den, når et importnarrativ har et link (Codex fund 10)'),
    ('slaegtsnavn_karantaene', 'slettes', 'afledt cache-tabel (invariant 4), som regen_person_visning vedligeholder, ligesom text_mention; aldrig ville afvise hver importperson med mere end ét efternavn'),
    ('private.source_persona_identity', 'slettes', 'identitetens aktuelle række for importens personas (hele strømmen slettes)'),
    ('private.source_persona_identity_event', 'slettes', 'identitetens events for importens personas (hele strømmen slettes)'),
    ('private.narrative_record_publication', 'slettes', 'narrativbindingen for importens narrativer (hele strømmen slettes)'),
    ('private.narrative_publication_event', 'slettes', 'publiceringsevents for importens narrativer (hele strømmen slettes)'),
    ('private.interpretation_promotion', 'slettes', 'promotionsrækker til slettede mål; ellers afvises en genkørsel som allerede promoveret'),
    -- skelet: bliver stående ved fortrydelse og genbruges ved næste kørsel (spec §5.6, §6.2 pkt. 4).
    ('slaegt', 'skelet', 'slægten; står som inactive efter fortrydelse'),
    ('lineage', 'skelet', 'slægtens linjer'),
    ('lineage_scheme', 'skelet', 'stamtavleskema'),
    ('lineage_scheme_entry', 'skelet', 'stamtavleskemaets entries'),
    ('lineage_scheme_entry_lineage', 'skelet', 'entries'' kobling til linjer'),
    ('private.source_rendition', 'skelet', 'bogens lag: rendition'),
    ('private.extraction_run', 'skelet', 'bogens lag: udtrækskørsel'),
    ('private.source_record', 'skelet', 'bogens lag: records'),
    ('private.source_record_occurrence', 'skelet', 'bogens lag: records'' forekomster'),
    ('private.source_record_anchor_event', 'skelet', 'bogens lag: records'' ankerhændelser'),
    ('private.source_record_revision_event', 'skelet', 'bogens lag: records'' revisionshændelser'),
    ('private.source_record_placement', 'skelet', 'bogens lag: record-placements'),
    ('private.source_record_placement_decision', 'skelet', 'bogens lag: record-placements'' afgørelser'),
    ('private.source_observation', 'skelet', 'bogens lag: observationer'),
    ('private.source_observation_text', 'skelet', 'bogens lag: observationernes tekst'),
    ('private.clause_disposition', 'skelet', 'bogens lag: klausuler (slettegraf §3.2)'),
    ('private.source_mention', 'skelet', 'bogens lag: mentions'),
    ('private.interpretation', 'skelet', 'bogens lag: fortolkninger'),
    ('private.interpretation_observation', 'skelet', 'bogens lag: fortolkningernes observationer'),
    ('private.interpretation_party', 'skelet', 'bogens lag: fortolkningernes parter'),
    ('private.source_persona', 'skelet', 'bogens lag: personas'),
    ('private.source_persona_mention', 'skelet', 'bogens lag: personas'' mentions'),
    ('private.source_persona_placement', 'skelet', 'bogens lag: persona-placements'),
    ('private.source_persona_placement_decision', 'skelet', 'bogens lag: persona-placements'' afgørelser'),
    ('private.identity_control_run', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrolkørsel'),
    ('private.identity_control_sample', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens stikprøve'),
    ('private.identity_control_event', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens hændelser'),
    ('private.identity_control_exclusion', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): identitetskontrollens udelukkelser'),
    ('private.reimport_writer_profile', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): skriverprofiler (data)'),
    ('private.narrative_record_cutover_receipt', 'skelet', 'bogens lag ifølge personsletningens bogtabel(): narrativkontraktens cutover-kvittering'),
    -- audit: administrative livscykluseffekter; bevares og fortrydes ikke (spec §6.2 regel 1).
    ('private.reimport_authorization', 'audit', 'autorisation og nonce; bevares'),
    ('private.reimport_batch', 'audit', 'batchens status; bevares'),
    ('private.reimport_event', 'audit', 'writerens hændelseslog; bevares'),
    ('change_set', 'audit', 'Redaktionens historik; bevares'),
    ('change_event', 'audit', 'Redaktionens historik; bevares'),
    ('private.interpretation_promotion_batch', 'audit', 'promotionsbatchens livscyklus; bevares'),
    -- midlertidig: indsat og slettet i samme transaktion.
    ('private.person_create_receipt', 'midlertidig', 'personoprettelseskvitteringen slettes igen i samme transaktion'),
    -- aldrig: en importwriter må ikke røre tabellen (redaktionelt indhold, formidling, konfiguration, andre writeres spor).
    ('profiles', 'aldrig', 'brugerprofiler'),
    ('bookmark', 'aldrig', 'brugernes bogmærker'),
    ('story', 'aldrig', 'redaktionel formidling'),
    ('story_kilde', 'aldrig', 'redaktionel formidling'),
    ('feed_pin', 'aldrig', 'redaktionel formidling'),
    ('haendelse', 'aldrig', 'formidlingslaget (S12) skrives efter publiceringen og står uden for skrivelisten'),
    ('media', 'aldrig', 'billeder og billedkoblinger (S12) står uden for skrivelisten'),
    ('media_variant', 'aldrig', 'billedvarianter står uden for skrivelisten'),
    ('note', 'aldrig', 'redaktionelle noter'),
    ('suggestion', 'aldrig', 'brugerforslag'),
    ('import_korrektion', 'aldrig', 'redaktionel OCR-rettelse (B12)'),
    ('paastand_korrektion', 'aldrig', 'redaktionel rettelse af påstande'),
    ('historical_event', 'aldrig', 'redaktionelle historiske begivenheder'),
    ('coat_of_arms', 'aldrig', 'våben; tvivl: oprettes ikke af importwriterne i dag'),
    ('entity_description', 'aldrig', 'redaktionelle beskrivelser af entiteter; tvivl'),
    ('repository', 'aldrig', 'arkiver; tvivl: oprettes ikke af importwriterne i dag'),
    ('source', 'aldrig', 'kilden findes før importen (creation_import.source_id er NOT NULL)'),
    ('vocab', 'aldrig', 'kontrolleret vokabular; ændres ved migration, ikke af en import'),
    ('version_pk_registry', 'aldrig', 'historikkens nøgleregister; konfiguration'),
    ('private.vocab', 'aldrig', 'kontrolleret vokabular; ændres ved migration, ikke af en import'),
    ('private.entity_description_source', 'aldrig', 'kilder til redaktionelle beskrivelser; tvivl'),
    ('private.feed_cursor_noegle', 'aldrig', 'feedets cursornøgle; formidling'),
    ('private.interpretation_predicate', 'aldrig', 'prædikatkatalog; konfiguration'),
    ('private.interpretation_promotion_rule', 'aldrig', 'promotionsregler; konfiguration'),
    ('private.interpretation_promotion_rule_line', 'aldrig', 'promotionsregler; konfiguration'),
    ('private.relation_persona_profile', 'aldrig', 'relationspersona-writerens profiler; data fra migration'),
    ('private.narrative_record_contract', 'aldrig', 'narrativkontraktens version; ændres ved cutover, ikke af en import'),
    ('private.narrative_legacy_publication', 'aldrig', 'ældre publiceringsform før kontrakt v2'),
    ('private.legacy_placement_disposition', 'aldrig', 'ældre placeringsafgørelser (1939-sporet)'),
    ('private.marriage_ordinal_correction', 'aldrig', 'redaktionel rettelse af ægteskabsnumre'),
    ('private.text_revision_reconciliation', 'aldrig', 'skrives af private.write_text_revision_reconciliation, tekstrevisions-writeren inde i en reimport-batch for en eksisterende udgave; ikke en del af oprettelsen'),
    ('private.relation_classification_event', 'aldrig', 'redaktionel relationsklassifikation'),
    ('private.relation_reopen', 'aldrig', 'redaktionel genåbning af relationer'),
    ('private.identity_control_parent_card', 'aldrig', 'forældrekort i identitetskontrollen; uden for bogtabel(); tvivl'),
    ('private.identity_control_parent_event', 'aldrig', 'forældrekortenes hændelser; uden for bogtabel(); tvivl'),
    ('private.source_persona_identity_candidate_run', 'aldrig', 'kandidatkørsel; skrives af red_record_identity_candidates i egen transaktion, ikke under en importbatch; tvivl'),
    ('private.source_persona_identity_candidate', 'aldrig', 'kandidater; skrives af red_record_identity_candidates i egen transaktion, ikke under en importbatch; tvivl'),
    ('private.identity_mutation_generation', 'aldrig', 'singleton, som samme_som-mutationer opdaterer; holder kun, så længe en import ikke skriver samme_som/ikke_samme_som'),
    ('private.identity_relation_update_prelock', 'aldrig', 'transaktionsbundet bevis for samme_som-relationsopdatering; holder kun, så længe en import ikke opdaterer identitetsrelationer'),
    ('private.reimport_name_completion_result', 'aldrig', 'navnekomplettering af eksisterende personer (red_apply_reimport_name_completion); ikke en del af en ny slægts oprettelse; tvivl'),
    ('private.reimport_case_authorization', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_batch', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_event', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.person_purge_manifest', 'aldrig', 'personsletningens manifest'),
    ('private.person_purge_udbakke', 'aldrig', 'personsletningens udbakke')
  ) v(tabel, klasse, begrundelse)
$function$;

-- private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)
CREATE OR REPLACE FUNCTION private.decide_source_persona_identity(p_source_persona_id uuid, p_canonical_person_id bigint, p_expected_version integer, p_decision_status text, p_evidence jsonb, p_origin text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_name text;
  v_current_version integer;
  v_new_version integer;
  v_purge_previous_version integer;
  v_decided_at timestamptz := clock_timestamp();
  v_pb record;
BEGIN
  IF v_actor IS NULL OR public.current_rolle()<>'redaktion' THEN
    RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN';
  END IF;
  -- V-2/Q7: kun denne præcise form og en privat kvittering i samme transaktion/backend.
  -- Tjek før de generelle fejl, så ugyldige purge-kald altid fejler med purge-formfejlen.
  IF p_origin='person_purge' THEN
    IF p_decision_status IS DISTINCT FROM 'rejected' OR p_canonical_person_id IS NOT NULL
       OR p_expected_version IS DISTINCT FROM 0
       OR p_evidence IS DISTINCT FROM '{"reason":"not_a_person"}'::jsonb THEN
      RAISE EXCEPTION 'EVIDENCE_PERSON_PURGE_SHAPE';
    END IF;
    SELECT m.forrige_version INTO v_purge_previous_version FROM private.person_purge_manifest m
      WHERE m.xid=pg_current_xact_id() AND m.backend_pid=pg_backend_pid()
        AND m.tabel='private.source_persona_identity' AND m.grund='hel_stroem'
        AND m.pk=jsonb_build_object('source_persona_id',p_source_persona_id) AND m.forrige_version>=1;
    IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_PERSON_PURGE_SHAPE'; END IF;
  END IF;
  IF p_expected_version IS NULL OR p_expected_version<0 THEN
    RAISE EXCEPTION 'EVIDENCE_EXPECTED_VERSION_REQUIRED';
  END IF;
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text)
    INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;
  IF p_decision_status NOT IN ('accepted','rejected','unresolved','superseded')
     OR (p_decision_status='accepted' AND p_canonical_person_id IS NULL)
     OR (p_decision_status<>'accepted' AND p_canonical_person_id IS NOT NULL)
     OR jsonb_typeof(p_evidence)<>'object' OR p_evidence='{}'::jsonb THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_DECISION_INVALID';
  END IF;

  -- Persona-rækken findes også før første state-række og er derfor den stabile
  -- serialiseringslås for to samtidige initiale afgørelser.
  PERFORM 1 FROM private.source_persona
   WHERE id=p_source_persona_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_PERSONA_NOT_FOUND'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.source_persona_mention
     WHERE persona_id=p_source_persona_id
  ) THEN
    RAISE EXCEPTION 'EVIDENCE_PERSONA_BASIS_REQUIRED';
  END IF;
  SELECT version INTO v_current_version
    FROM private.source_persona_identity
   WHERE source_persona_id=p_source_persona_id FOR UPDATE;
  v_current_version:=coalesce(v_current_version,0);
  IF p_origin='person_purge' AND (v_current_version<>0 OR EXISTS (
      SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=p_source_persona_id)) THEN
    RAISE EXCEPTION 'EVIDENCE_PERSON_PURGE_SHAPE';
  END IF;
  IF v_current_version<>p_expected_version THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_VERSION_CONFLICT: expected %, current %',
      p_expected_version,v_current_version;
  END IF;
  -- Trin 5b (spec §6.2): lås gammelt og nyt mål — og ved family_corroboration også hovedpersonen —
  -- i den totale orden (person → familie → medlemmer) før nogen efterprøvning eller skrivning.
  PERFORM private.lock_family_rows(ARRAY(SELECT DISTINCT x FROM unnest(ARRAY[
      (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=p_source_persona_id),
      p_canonical_person_id,
      CASE WHEN p_origin='family_corroboration' THEN private.spouse_principal_person(p_source_persona_id) END]) x
    WHERE x IS NOT NULL ORDER BY 1));
  -- Trin 5a-guard (#151): oprindelsen er strukturel. Kernen har ingen grants; kun
  -- serverfunktioner kalder den, og hver oprindelse har sine egne krav.
  IF p_origin='person_purge' THEN
    v_new_version:=v_purge_previous_version+1;
  ELSIF p_origin='human' THEN
    IF coalesce(p_evidence->>'basis','') NOT IN ('web_detail','human_sheet') THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
  ELSIF p_origin='person_create' THEN
    IF p_decision_status<>'accepted' OR p_expected_version<>0 OR NOT (p_evidence ? 'batch_id') OR p_evidence ? 'basis' THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
    -- Kvitteringen beviser, at personen er oprettet af insert_person_with_receipt i DENNE
    -- toptransaktion (xid8: epoke-sikker og ens i subtransaktioner); den forbruges én gang.
    DELETE FROM private.person_create_receipt WHERE person_id=p_canonical_person_id AND xact_id=pg_current_xact_id();
    IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_IDENTITY_CREATE_RECEIPT_MISSING'; END IF;
  ELSIF p_origin='legacy_match' THEN
    -- 149b: den faste 1:1-kobling via person_external_id, efterprøvet her — ikke kun i writeren.
    IF p_decision_status<>'accepted' OR p_expected_version<>0 OR p_evidence ? 'basis'
       OR p_evidence->>'authority' IS DISTINCT FROM 'person_external_id'
       OR (p_evidence->'person_external_id'->>'person_id')::bigint IS DISTINCT FROM p_canonical_person_id
       OR (p_evidence->'person_external_id'->>'source_id')::bigint IS DISTINCT FROM
          (SELECT sp.source_id FROM private.source_persona sp WHERE sp.id=p_source_persona_id)
       OR (SELECT count(*) FROM public.person_external_id x
            WHERE x.source_id=(p_evidence->'person_external_id'->>'source_id')::bigint
              AND x.record_key=p_evidence->'person_external_id'->>'record_key')<>1
       OR NOT EXISTS (SELECT 1 FROM public.person_external_id x
            WHERE x.source_id=(p_evidence->'person_external_id'->>'source_id')::bigint
              AND x.record_key=p_evidence->'person_external_id'->>'record_key' AND x.person_id=p_canonical_person_id)
       OR (SELECT count(*) FROM public.person_external_id x
            WHERE x.source_id=(p_evidence->'person_external_id'->>'source_id')::bigint AND x.person_id=p_canonical_person_id)<>1 THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
  ELSIF p_origin='reversal' THEN
    IF p_decision_status<>'superseded' OR NOT (p_evidence ? 'reversed_batch_id') OR p_evidence ? 'basis' THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
  ELSIF p_origin='family_corroboration' THEN
    PERFORM private.check_family_corroboration(p_source_persona_id,p_canonical_person_id,p_expected_version,
                                                p_decision_status,p_evidence);
  ELSIF p_origin='relation_person_create' THEN
    -- Trin 5b 2b-ii (spec §6): kun en afdød-erklæret new_person_needed bliver til en ny person.
    IF p_decision_status<>'accepted' OR p_evidence ? 'basis' OR NOT (p_evidence ? 'batch_id')
       OR p_evidence->>'method' IS DISTINCT FROM 'relation-person-create-v1'
       OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
                       WHERE i.source_persona_id=p_source_persona_id AND i.decision_status='unresolved'
                         AND i.evidence->>'reason'='new_person_needed' AND i.evidence ? 'deceased'
                         AND i.evidence->'deceased'=p_evidence->'deceased') THEN
      RAISE EXCEPTION 'RELATION_PERSON_CREATE_ORIGIN_INVALID';
    END IF;
    DELETE FROM private.person_create_receipt WHERE person_id=p_canonical_person_id AND xact_id=pg_current_xact_id();
    IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_IDENTITY_CREATE_RECEIPT_MISSING'; END IF;
  ELSIF p_origin='publication_binding' THEN
    -- Trin 6b (spec §4.3.1): personaen peger på personen, recordens publicerede narrativ handler om. Kernen efterprøver
    -- selv strukturen (ikke kun writeren): bindingen er den, personaens primary-mention fører til via recordens gældende
    -- helpost (helpost-slagsen = mention-observationens slags, så reglen er ikke udgavebundet), den er publiceret og
    -- peger på målpersonen; personen har præcis én person_external_id for kilden; ingen anden persona har en mention i
    -- helposten. Writeren holder låsen på bindingen; kernen låser personaen og målpersonen som ved de øvrige oprindelser.
    -- Version 0, eller (trin 6b opfølgning, I2) den aktuelle version af en fortrudt publikationsidentitet: versionen er
    -- allerede lig den aktuelle (ovenfor), og identitetsrækken er låst, så vagten læser den tilstand, der overskrives.
    IF p_decision_status<>'accepted' OR (p_expected_version<>0 AND NOT private.publication_identity_reverted(p_source_persona_id))
       OR p_evidence ? 'basis'
       OR p_evidence->>'authority' IS DISTINCT FROM 'narrative_record_publication'
       OR coalesce(p_evidence->>'binding_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION 'PUBLICATION_BINDING_ORIGIN_INVALID';
    END IF;
    SELECT * INTO v_pb FROM private.publication_persona_binding(p_source_persona_id);
    IF v_pb.binding_status IS DISTINCT FROM 'published'
       OR v_pb.binding_id IS DISTINCT FROM (p_evidence->>'binding_id')::uuid
       OR v_pb.person_id IS DISTINCT FROM p_canonical_person_id
       OR (SELECT count(*) FROM public.person_external_id x JOIN private.source_persona sp ON sp.source_id=x.source_id
            WHERE sp.id=p_source_persona_id AND x.person_id=p_canonical_person_id)<>1
       OR EXISTS (SELECT 1 FROM private.source_persona_mention spm JOIN private.source_mention sm ON sm.id=spm.mention_id
                   WHERE sm.observation_id=v_pb.observation_id AND spm.persona_id<>p_source_persona_id) THEN
      RAISE EXCEPTION 'PUBLICATION_BINDING_ORIGIN_INVALID';
    END IF;
  ELSE
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_ORIGIN_INVALID';
  END IF;
  v_new_version:=coalesce(v_new_version,v_current_version+1);

  -- Indholds-id (#151, spec §3): hændelsens id afledes af (persona, version) for alle oprindelser.
  BEGIN
    INSERT INTO private.source_persona_identity_event(
      id,source_persona_id,canonical_person_id,decision_status,version,evidence,
      decided_by,decided_by_name,decided_at
    ) VALUES (
      private.content_uuid('identity-event',jsonb_build_object('source_persona_id',p_source_persona_id,'version',v_new_version)),
      p_source_persona_id,p_canonical_person_id,p_decision_status,v_new_version,
      p_evidence,v_actor,v_actor_name,v_decided_at
    );
  EXCEPTION WHEN unique_violation THEN
    IF EXISTS (SELECT 1 FROM private.source_persona_identity_event
                WHERE id=private.content_uuid('identity-event',jsonb_build_object('source_persona_id',p_source_persona_id,'version',v_new_version))
                  AND (source_persona_id,version) IS DISTINCT FROM (p_source_persona_id,v_new_version)) THEN
      RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: identity-event';
    END IF;
    RAISE;
  END;
  INSERT INTO private.source_persona_identity(
    source_persona_id,canonical_person_id,decision_status,version,evidence,
    decided_by,decided_by_name,decided_at,updated_at
  ) VALUES (
    p_source_persona_id,p_canonical_person_id,p_decision_status,v_new_version,
    p_evidence,v_actor,v_actor_name,v_decided_at,v_decided_at
  )
  ON CONFLICT(source_persona_id) DO UPDATE SET
    canonical_person_id=excluded.canonical_person_id,
    decision_status=excluded.decision_status,
    version=excluded.version,
    evidence=excluded.evidence,
    decided_by=excluded.decided_by,
    decided_by_name=excluded.decided_by_name,
    decided_at=excluded.decided_at,
    updated_at=excluded.updated_at;
  RETURN v_new_version;
END $function$;

-- private.kortred_7b_aaben(text,jsonb)
CREATE OR REPLACE FUNCTION private.kortred_7b_aaben(p_tabel text, p_pk jsonb)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM private.creation_import_write w
      JOIN private.creation_import i ON i.id = w.import_id
     WHERE w.tabel = p_tabel
       AND w.pk = p_pk
       AND i.status <> 'fortrudt'
       AND i.vindue_lukket_at IS NULL);
$function$;

-- private.person_purge_historik(bigint)
CREATE OR REPLACE FUNCTION private.person_purge_historik(p_person_id bigint)
 RETURNS TABLE(tabel text, pk jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  -- Fam_c: familier, hvis indhold slettes = Fam_del + Fam_ind (review 37 P1+P2, løsning A). Familie- og
  -- medlemsrækker følger stadig kun Fam_del.
  famc AS MATERIALIZED (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  -- Projektejeren 2026-11-20: en relation DIREKTE mellem et medie og en BEVARET familie i Fam_ind (Fam_ind \ Fam_del)
  -- er ikke familieindhold: koblingen og dens historik består, og mediet låses (NY-E), så redaktionen kan finde og
  -- genfrigive billedet. Kun medie↔familie; alt andet familieindhold slettes som i løsning A.
  rk AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
    OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
  f AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  ff AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
  fd AS MATERIALIZED (SELECT id FROM f UNION SELECT id FROM ff),
  r AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='person' AND subjekt_id=p_person_id) OR (objekt_type='person' AND objekt_id=p_person_id)
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
  rf AS MATERIALIZED (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM r) AND id NOT IN (SELECT id FROM rk) AND (
    (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
  rd AS MATERIALIZED (SELECT id FROM r UNION SELECT id FROM rf),
  a AS MATERIALIZED (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM fd))
    OR (target_type='relation' AND target_id IN (SELECT id FROM rd))),
  n AS MATERIALIZED (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  h AS MATERIALIZED (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
    OR (subjekt_type='person' AND subjekt_id=p_person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  s AS MATERIALIZED (SELECT id FROM public.story WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  ed AS MATERIALIZED (SELECT id FROM public.entity_description WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  media_ref AS MATERIALIZED (
    SELECT subjekt_id AS id FROM public.relation WHERE id IN (SELECT id FROM rd) AND subjekt_type='media'
    UNION SELECT objekt_id FROM public.relation WHERE id IN (SELECT id FROM rd) AND objekt_type='media'),
  md AS MATERIALIZED (SELECT id FROM media_ref m WHERE
    NOT EXISTS (SELECT 1 FROM public.relation t WHERE ((t.subjekt_type='media' AND t.subjekt_id=m.id)
      OR (t.objekt_type='media' AND t.objekt_id=m.id)) AND t.id NOT IN (SELECT id FROM rd))
    AND NOT EXISTS (SELECT 1 FROM public.fact t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.narrative t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.story t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.note t WHERE t.target_type='media' AND t.target_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.suggestion t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.entity_description t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    -- En mention fra en tekst, der selv slettes (P's/Fam_del's narrativ eller en note i nt), holder ikke mediet i live;
    -- ellers ville P's portræt overleve sletningen, blot fordi P's egen biografi linker til det.
    AND NOT EXISTS (SELECT 1 FROM public.text_mention t WHERE t.maal_type='media' AND t.maal_id=m.id
      AND NOT ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n))
        OR (t.kilde_type='note' AND t.kilde_id IN (SELECT nn.id FROM public.note nn WHERE (nn.target_type='person' AND nn.target_id=p_person_id)
          OR (nn.target_type='family' AND nn.target_id IN (SELECT id FROM famc))
          OR (nn.target_type='fact' AND nn.target_id IN (SELECT id FROM fd)) OR (nn.target_type='relation' AND nn.target_id IN (SELECT id FROM rd UNION SELECT id FROM rk))))))),
  pei_raw AS MATERIALIZED (
    SELECT source_id::text AS source_id,record_key FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT j->>'source_id',j->>'record_key' FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
      WHERE e.tabel='person_external_id' AND e.row_pk->>'person_id'=p_person_id::text),
  pei AS MATERIALIZED (SELECT DISTINCT k.import_key,q.record_key FROM pei_raw q JOIN public.source k ON k.id::text=q.source_id
    WHERE q.record_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.person_external_id t
      WHERE t.source_id::text=q.source_id AND t.record_key=q.record_key AND t.person_id<>p_person_id)),
  feed_rx AS (SELECT '^((portrait|citat|naevnt|dagensperson):'||p_person_id::text
    ||'|(jubilaeum|embede):'||p_person_id::text||':.*|slaegt:'||p_person_id::text||':[0-9]+|slaegt:[0-9]+:'
    ||p_person_id::text||'|paadennedag:'||p_person_id::text||':(født|død):[0-9]+)$' AS rx),
  -- Historiske mængder identificerer afhængige rækker. De gør IKKE alle events på en flyttet række til P's.
  -- Review 37 (Codex): også tidligere (fx fortrudte) fakta på Fam_c, kendt kun fra change_event, med evidenskæde.
  fv AS MATERIALIZED (SELECT id::text AS id FROM fd UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE e.tabel='fact' AND ((j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc)))),
  -- rk (bevaret medie↔familie-kobling) beholder sin historik. Nøglet på LEVENDE id: en tidligere slettet kobling til
  -- familien fjernes stadig.
  rv AS MATERIALIZED (SELECT id::text AS id FROM rd UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='relation' AND e.row_pk->>'id' NOT IN (SELECT id::text FROM rk) AND (
      (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'objekt_type'='person' AND j->>'objekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
      OR (j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM famc))
      OR (j->>'subjekt_type'='fact' AND j->>'subjekt_id' IN (SELECT id FROM fv))
      OR (j->>'objekt_type'='fact' AND j->>'objekt_id' IN (SELECT id FROM fv)))),
  av AS MATERIALIZED (SELECT id::text AS id FROM a UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='assertion' AND (
      (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
      OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv)))),
  sv AS MATERIALIZED (SELECT id::text AS id FROM s UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE e.tabel='story' AND ((j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc)))),
  -- Review 37 (Codex-fund A): version_pk_registry gemmer kun id+feed_status for haendelse, så ejerskabet af en tidligere
  -- (slettet/fortrudt) hændelse kan ikke læses af dens snapshot. Det kræver et ENTYDIGT bevis pr. hændelse; et sæts
  -- subjekt alene beviser intet, fordi begin_change_set genbruger et åbent sæt uden at skifte subjekt (Codex runde 4).
  --   Bevis 1 (feed-dom): sættet blev åbnet af red_set_haendelse_status for netop denne hændelse (summary slutter med
  --     »på hændelse <id>«), og sættets subjekt, som den skriver tager fra hændelsen, er P eller en familie i Fam_c.
  --   Bevis 2 (kaskadesletning): sættet sletter narrativer, og HVERT narrativ, det sletter, var P's/Fam_c's på
  --     sletningstidspunktet (DELETE-eventets foer); ingen skriver sletter hændelser direkte under et sæt.
  -- Blandede eller tvetydige sæt giver intet bevis: andres hændelses-events (kun id+feed_status) står, og sættet bevares
  -- som ethvert sæt med andres events (S52b/S57). En levende hændelse, der ikke slettes, røres aldrig. Gælder også P's
  -- egne person-hændelser.
  -- Modstridende bevis (Codex runde 5): har en tidligere hændelse OGSÅ en feed-dom under et andet subjekt end P/Fam_c,
  -- eller blev den kaskadeslettet (DELETE; runde 6: kun sletningen beviser tilhør til narrativet) i et sæt, der sletter
  -- et andet subjekts narrativ, er ejerskabet tvetydigt, og id'et udelades helt
  -- (events og pins står). Ingen skriver flytter i dag en hændelse eller et narrativ til et andet subjekt; reglen er
  -- fail-safe. Levende hændelser i H er P's nu og slettes med al deres historik som hidtil.
  hkonflikt AS MATERIALIZED (
    SELECT substring(cs.summary FROM ' på hændelse ([0-9]+)$') AS id FROM public.change_set cs
      WHERE cs.operation='red_set_haendelse_status' AND NOT coalesce((cs.subjekt_type='person' AND cs.subjekt_id=p_person_id)
        OR (cs.subjekt_type='family' AND cs.subjekt_id IN (SELECT id FROM famc)),false)
    UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
      WHERE ce.tabel='haendelse' AND ce.op='DELETE' AND EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id
        AND x.tabel='narrative' AND x.op='DELETE' AND NOT coalesce((x.foer->>'subjekt_type'='person' AND x.foer->>'subjekt_id'=p_person_id::text)
          OR (x.foer->>'subjekt_type'='family' AND x.foer->>'subjekt_id' IN (SELECT id::text FROM famc)),false))),
  hv AS MATERIALIZED (SELECT id::text AS id FROM h UNION (
    (SELECT ce.row_pk->>'id' FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
      WHERE ce.tabel='haendelse' AND cs.operation='red_set_haendelse_status'
        AND cs.summary LIKE '% på hændelse '||(ce.row_pk->>'id')
        AND ((cs.subjekt_type='person' AND cs.subjekt_id=p_person_id)
          OR (cs.subjekt_type='family' AND cs.subjekt_id IN (SELECT id FROM famc)))
    UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
      WHERE ce.tabel='haendelse' AND ce.op='DELETE'
        AND EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id AND x.tabel='narrative'
          AND x.op='DELETE')
        AND NOT EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id AND x.tabel='narrative'
          AND x.op='DELETE' AND NOT coalesce((x.foer->>'subjekt_type'='person' AND x.foer->>'subjekt_id'=p_person_id::text)
            OR (x.foer->>'subjekt_type'='family' AND x.foer->>'subjekt_id' IN (SELECT id::text FROM famc)),false)))
    EXCEPT SELECT id::text FROM public.haendelse WHERE id NOT IN (SELECT id FROM h)
    EXCEPT SELECT id FROM hkonflikt WHERE id IS NOT NULL)),
  rel_images AS MATERIALIZED (
    SELECT e.row_pk->>'id' AS id,j FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='relation' AND j IS NOT NULL),
  mv AS MATERIALIZED (SELECT id::text AS id FROM md UNION
    SELECT j->>'objekt_id' FROM rel_images t WHERE t.id IN (SELECT id FROM rv) AND j->>'objekt_type'='media'
      AND NOT EXISTS (SELECT 1 FROM public.media m WHERE m.id::text=t.j->>'objekt_id')
      AND NOT EXISTS (SELECT 1 FROM rel_images other
        WHERE ((other.j->>'objekt_type'='media' AND other.j->>'objekt_id'=t.j->>'objekt_id')
           OR (other.j->>'subjekt_type'='media' AND other.j->>'subjekt_id'=t.j->>'objekt_id'))
          AND NOT coalesce(
            (other.j->>'subjekt_type'='person' AND other.j->>'subjekt_id'=p_person_id::text)
            OR (other.j->>'objekt_type'='person' AND other.j->>'objekt_id'=p_person_id::text)
            OR (other.j->>'subjekt_type'='fact' AND other.j->>'subjekt_id' IN (SELECT id FROM fv))
            OR (other.j->>'objekt_type'='fact' AND other.j->>'objekt_id' IN (SELECT id FROM fv)),false))),
  e AS MATERIALIZED (
    SELECT ce.id,ce.change_set_id FROM public.change_event ce WHERE
      (ce.tabel='person' AND ce.row_pk->>'id'=p_person_id::text)
      OR (ce.tabel IN ('person_external_id','family_member','person_slaegt_membership','person_lineage_membership')
        AND ce.row_pk->>'person_id'=p_person_id::text)
      OR (ce.tabel='family_member' AND ce.row_pk->>'family_id' IN (SELECT id::text FROM fam_del))
      OR (ce.tabel='family' AND ce.row_pk->>'id' IN (SELECT id::text FROM fam_del))
      OR (ce.tabel='haendelse' AND ce.row_pk->>'id' IN (SELECT id FROM hv))
      OR (ce.tabel='media' AND ce.row_pk->>'id' IN (SELECT id FROM mv))
      OR (ce.tabel='fact' AND ce.row_pk->>'id' IN (SELECT id::text FROM fd))
      -- Steder fase 3: koblingen fra et af P's/Fam_c's fakta (levende eller tidligere, fv) til en navneform; nøglen er
      -- {fact_id}, så hvert koblingsevent følger sit faktum. Formens egne events (place_navneform) er steddata og står.
      OR (ce.tabel='fact_stedform' AND ce.row_pk->>'fact_id' IN (SELECT id FROM fv))
      OR (ce.tabel='relation' AND ce.row_pk->>'id' IN (SELECT id::text FROM rd))
      OR (ce.tabel='assertion' AND ce.row_pk->>'id' IN (SELECT id::text FROM a))
      OR (ce.tabel='narrative' AND ce.row_pk->>'id' IN (SELECT id::text FROM n))
      OR (ce.tabel='story' AND ce.row_pk->>'id' IN (SELECT id::text FROM s))
      OR (ce.tabel='entity_description' AND ce.row_pk->>'id' IN (SELECT id::text FROM ed))
      OR EXISTS (SELECT 1 FROM (VALUES(ce.foer),(ce.efter)) v(j) WHERE CASE ce.tabel
        WHEN 'profiles' THEN j->>'reventlow_person_id'=p_person_id::text
        WHEN 'fact' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'relation' THEN ce.row_pk->>'id' NOT IN (SELECT id::text FROM rk) AND (
          (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'objekt_type'='person' AND j->>'objekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
          OR (j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM famc))
          OR (j->>'subjekt_type'='fact' AND j->>'subjekt_id' IN (SELECT id FROM fv))
          OR (j->>'objekt_type'='fact' AND j->>'objekt_id' IN (SELECT id FROM fv)))
        WHEN 'assertion' THEN (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
        WHEN 'conclusion' THEN (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
        WHEN 'citation' THEN j->>'assertion_id' IN (SELECT id FROM av)
        WHEN 'note' THEN (j->>'target_type'='person' AND j->>'target_id'=p_person_id::text)
          OR (j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM famc))
          OR (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id::text FROM rk))
        WHEN 'narrative' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'story' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'story_kilde' THEN j->>'story_id' IN (SELECT id FROM sv)
        WHEN 'entity_description' THEN j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text
        WHEN 'feed_pin' THEN j->>'kort_noegle' ~ (SELECT rx FROM feed_rx)
          OR j->>'kort_noegle' IN (SELECT 'story:'||id FROM sv UNION SELECT 'arkiv:'||id FROM hv
            UNION SELECT 'paadennedag:h:'||id FROM hv UNION SELECT 'forbundet:'||id FROM fam_del)
        WHEN 'import_korrektion' THEN EXISTS (SELECT 1 FROM pei WHERE import_key=j->>'import_key' AND record_key=j->>'record_key')
        ELSE false END)),
  d0 AS MATERIALIZED (
    SELECT change_set_id AS id FROM e
    UNION SELECT id FROM public.change_set WHERE subjekt_type='person' AND subjekt_id=p_person_id AND reverterer_id IS NULL
    UNION SELECT change_set_id FROM private.narrative_publication_event WHERE narrative_id IN (SELECT id FROM n)
    UNION SELECT change_set_id FROM public.paastand_korrektion WHERE assertion_id::text IN (SELECT id FROM av)),
  c AS MATERIALIZED (SELECT cs.id FROM public.change_set cs JOIN d0 ON d0.id=cs.id
    WHERE NOT EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id=cs.id AND ce.id NOT IN (SELECT id FROM e))
      AND NOT EXISTS (SELECT 1 FROM private.narrative_publication_event t WHERE t.change_set_id=cs.id AND t.narrative_id NOT IN (SELECT id FROM n))
      AND NOT EXISTS (SELECT 1 FROM public.paastand_korrektion t WHERE t.change_set_id=cs.id AND t.assertion_id::text NOT IN (SELECT id FROM av))
      AND NOT EXISTS (SELECT 1 FROM private.reimport_case_batch t WHERE t.change_set_id=cs.id)),
  d(id) AS (SELECT id FROM c UNION SELECT cs.id FROM public.change_set cs JOIN d ON cs.reverterer_id=d.id)
SELECT 'change_event'::text,jsonb_build_object('id',id) FROM e
UNION ALL SELECT 'change_set',jsonb_build_object('id',id) FROM d
$function$;

-- private.person_purge_inventar()
CREATE OR REPLACE FUNCTION private.person_purge_inventar()
 RETURNS TABLE(sted text, tabel text, kolonner text[], handling text, fase text, grund text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT * FROM (VALUES
    -- §1a Kerne og hårde FK'er
    ('S1',   'person', ARRAY['id','status','koen','visning_navn','visning_foedt','visning_doed','visning_titel',
                             'visning_efternavn','visning_fuldt_navn','visning_floruit'], 'slet', '11', 'egen'),
    ('S2',   'person_external_id', ARRAY['person_id','source_id','record_key'], 'slet', '10', 'egen'),
    ('S3',   'family_member', ARRAY['person_id','family_id'], 'slet', '10', 'egen'),
    ('S4',   'slaegtsnavn_karantaene', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S5',   'profiles', ARRAY['reventlow_person_id'], 'nulstil', '10', 'andres_ref'),
    ('S6',   'bookmark', ARRAY['person_id'], 'slet', '4', 'egen'),
    ('S7',   'person_slaegt_membership', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S8',   'person_lineage_membership', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S9',   'private.person_create_receipt', ARRAY['person_id'], 'slet', '11', 'egen'),
    ('S10',  'private.source_persona_identity', ARRAY['source_persona_id','canonical_person_id'], 'slet', '2l+2m', 'hel_stroem'),
    ('S11a', 'private.source_persona_identity_event', ARRAY['source_persona_id'], 'slet', '2k', 'hel_stroem'),
    ('S11b', 'private.source_persona_identity_event', ARRAY['source_persona_id','canonical_person_id'], 'slet', '2k', 'andres_ref'),
    ('S11c', 'private.source_persona_identity_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S12',  'private.source_persona_identity_candidate', ARRAY['candidate_person_id'], 'slet', '2j', 'egen'),
    -- §1b Kerne-evidens
    ('S13',  'fact', ARRAY['subjekt_type','subjekt_id'], 'slet', '8', 'egen'),
    ('S13b', 'fact', ARRAY['subjekt_type','subjekt_id'], 'slet', '8', 'familie'),
    ('S14',  'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'egen'),
    ('S14b', 'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'familie'),
    ('S15',  'assertion', ARRAY['target_type','target_id'], 'slet', '6', 'egen'),
    ('S16',  'conclusion', ARRAY['target_type','target_id','valgt_assertion_id'], 'slet', '6', 'egen'),
    ('S17',  'citation', ARRAY['assertion_id'], 'slet', '6', 'egen'),
    ('S18',  'note', ARRAY['target_type','target_id'], 'slet', '6', 'egen'),
    ('S19',  'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'egen'),
    ('S20',  'assertion', ARRAY['objekt_type','objekt_id'], 'blokér', '0', NULL),
    ('NY-A', 'assertion', ARRAY['objekt_type','objekt_id'], 'blokér', '0', NULL),
    -- Steder fase 3: koblingen fra et af F's/F_fam's fakta til en navneform. Slettes eksplicit før faktummet; formen
    -- (place_navneform) er steddata og står.
    ('NY-F', 'fact_stedform', ARRAY['fact_id'], 'slet', '8', 'egen'),
    -- §1c Narrativ, publicering, formidling
    ('S21',  'narrative', ARRAY['subjekt_type','subjekt_id'], 'slet', '7', 'egen'),
    ('S22',  'private.narrative_record_publication', ARRAY['narrative_id'], 'slet', '3d', 'egen'),
    -- M2-4: et familienarrativ i N (Fam_del) har sin egen grund i append-only-tjekket.
    ('S23',  'private.narrative_publication_event', ARRAY['narrative_id'], 'slet', '3b', 'egen'),
    ('S23',  'private.narrative_publication_event', ARRAY['narrative_id'], 'slet', '3b', 'familie'),
    ('S23b', 'private.narrative_publication_event', ARRAY['before_state','after_state','decision_basis'], 'bevar_andres', NULL, NULL),
    ('S23b', 'private.narrative_legacy_publication', ARRAY['baseline_state'], 'bevar_andres', NULL, NULL),
    ('S24',  'private.narrative_legacy_publication', ARRAY['latest_event_id'], 'nulstil', '3a', 'egen'),
    ('S24',  'private.narrative_legacy_publication', ARRAY['narrative_id'], 'slet', '3c', 'egen'),
    ('S25',  'haendelse', ARRAY['narrative_id'], 'slet', '7', 'egen'),
    ('S26',  'haendelse', ARRAY['subjekt_type','subjekt_id'], 'slet', '5', 'egen'),
    ('S27',  'haendelse', ARRAY['fact_id','relation_id'], 'loesn', '5', 'andres_ref'),
    ('S28',  'text_mention', ARRAY['kilde_type','kilde_id'], 'slet', '6/7', 'afledt'),
    -- S29: link-tokens til P (og til Fam_del/M_del) i prosa, der bevares (slettegraf §4.1).
    ('S29',  'text_mention', ARRAY['maal_type','maal_id'], 'blokér', '0', NULL),
    ('S29',  'narrative', ARRAY['tekst'], 'blokér', '0', NULL),
    ('S29',  'note', ARRAY['indhold'], 'blokér', '0', NULL),
    ('S29',  'story', ARRAY['titel','tekst'], 'blokér', '0', NULL),
    ('S29',  'entity_description', ARRAY['tekst'], 'blokér', '0', NULL),
    ('S29',  'haendelse', ARRAY['klausul'], 'blokér', '0', NULL),
    ('S29',  'suggestion', ARRAY['vaerdi','note','kilde_fritekst','payload'], 'blokér', '0', NULL),
    ('S29',  'citation', ARRAY['citat_tekst'], 'blokér', '0', NULL),
    ('S29',  'assertion', ARRAY['vaerdi_tekst','date_raw'], 'blokér', '0', NULL),
    ('S29',  'media', ARRAY['titel'], 'blokér', '0', NULL),
    ('S30',  'story', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S30',  'story_kilde', ARRAY['story_id'], 'slet', '4', 'egen'),
    ('S31',  'story', ARRAY['haendelse_id','fact_id','relation_id'], 'loesn', '5-8', 'andres_ref'),
    ('S32',  'feed_pin', ARRAY['kort_noegle'], 'slet', '4', 'egen'),
    ('NY-B', 'feed_pin', ARRAY['kort_noegle'], 'slet', '4', 'egen'),
    ('S32c', 'feed_pin', ARRAY['kort_noegle'], 'bevar_andres', NULL, NULL),
    ('S33',  'entity_description', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S33',  'private.entity_description_source', ARRAY['description_id'], 'slet', '4', 'egen'),
    ('S34',  'suggestion', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S34b', 'suggestion', ARRAY['payload','vaerdi','note','kilde_fritekst'], 'blokér', '0', NULL),
    -- §1d Rettelsesjournaler, medier, familier
    ('S35',  'import_korrektion', ARRAY['import_key','record_key','importeret','korrigeret'], 'slet', '6', 'egen'),
    ('S36',  'paastand_korrektion', ARRAY['assertion_id','foer','efter'], 'slet', '6', 'egen'),
    ('S37',  'media', ARRAY['id','storage_path'], 'slet', '9', 'egen'),
    ('S37',  'media_variant', ARRAY['media_id','storage_path'], 'slet', '9', 'egen'),
    ('S37b', 'media', ARRAY['titel','original_filnavn','kunstner'], 'bevar_andres', NULL, NULL),
    -- NY-E (review 37 P1+P2): bevaret medie, en ikke-offentlig P var afbildet på → maa_publiceres=false. Ikke i
    -- manifestet (ingen append-only); ingen grund. Fase 9 sammen med medierne; L11b låser rækken.
    ('NY-E', 'media', ARRAY['id','maa_publiceres'], 'skjul', '9', NULL),
    ('S38',  'family', ARRAY['id'], 'slet', '10', 'familie'),
    ('S38b', 'family', ARRAY['id'], 'bevar_andres', NULL, NULL),
    ('S38b', 'citation', ARRAY['citat_tekst'], 'bevar_andres', NULL, NULL),
    ('S38b', 'assertion', ARRAY['vaerdi_tekst'], 'bevar_andres', NULL, NULL),
    -- §1e Private ledgers (+ »Afgørelser« Q6)
    ('S39a', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    ('S39b', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'blokér', '0', NULL),
    -- R39: andres binding til Fam_keep afhænger af en ikke-principal persona i X.
    ('S39f', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'blokér', '0', NULL),
    ('S39c', 'private.interpretation_promotion', ARRAY['target_type','target_id'], 'bevar_andres', NULL, NULL),
    ('Prom_egen_fam', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    ('S40',  'private.legacy_placement_disposition', ARRAY['person_id'], 'slet', '2i', 'egen'),
    ('S41a', 'private.reimport_event', ARRAY['canonical_person_id','payload'], 'slet', '2g', 'egen'),
    ('S41b', 'private.reimport_event', ARRAY['payload'], 'bevar_andres', NULL, NULL),
    ('S42',  'private.reimport_name_completion_result', ARRAY['person_id','fact_id','assertion_id','citation_id','conclusion_id'],
             'slet', '2f', 'egen'),
    ('S43a', 'private.reimport_case_event', ARRAY['action','payload'], 'slet', '2h', 'egen'),
    ('S43b', 'private.reimport_case_event', ARRAY['payload'], 'bevar_andres', NULL, NULL),
    ('S44a', 'private.reimport_authorization', ARRAY['authorized_elements'], 'bevar_andres', NULL, NULL),
    ('S44b', 'private.reimport_case_authorization', ARRAY['authorized_elements'], 'bevar_andres', NULL, NULL),
    ('S45a', 'private.identity_control_parent_card', ARRAY['counterpart_person_id','family_id','partner_ids'], 'slet', '2e', 'egen'),
    ('M5',   'private.identity_control_parent_event', ARRAY['card_id'], 'slet', '2d', 'afledt'),
    ('S45b', 'private.identity_control_parent_card', ARRAY['partner_ids','family_id'], 'bevar_andres', NULL, NULL),
    ('S45b', 'private.identity_control_parent_event', ARRAY['note'], 'bevar_andres', NULL, NULL),
    ('S46',  'private.identity_control_sample', ARRAY['mapping','expected'], 'bevar_andres', NULL, NULL),
    -- S47 henviser til S10-S12/S11c (slettegraf: uden egen handling).
    ('S47',  'private.source_persona_identity_candidate', ARRAY['basis'], 'ingen', NULL, NULL),
    ('S47',  'private.source_persona_identity', ARRAY['evidence'], 'ingen', NULL, NULL),
    ('S47',  'private.source_persona_identity_event', ARRAY['evidence'], 'ingen', NULL, NULL),
    ('S48',  'private.interpretation_promotion', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S48',  'private.relation_classification_event', ARRAY['state_sha256'], 'bevar_andres', NULL, NULL),
    ('S48',  'private.source_persona_identity_candidate', ARRAY['family_context_sha256'], 'bevar_andres', NULL, NULL),
    ('S49a', 'private.relation_reopen', ARRAY['superseded_promotion_id','from_family_id','to_family_id'], 'slet', '2b', 'afledt'),
    ('S49b', 'private.text_revision_reconciliation', ARRAY['old_promotion_id','new_promotion_id','revision_batch_id',
                                                           'revision_element_id'], 'slet', '2a', 'afledt'),
    ('S49c', 'private.marriage_ordinal_correction', ARRAY['family_id','evidence'], 'bevar_andres', NULL, NULL),
    -- S49d følger S39b: en genåbning til Fam_del, hvis promotion ikke er P's, blokerer.
    ('S49d', 'private.relation_reopen', ARRAY['from_family_id','to_family_id'], 'blokér', '0', NULL),
    ('S50',  'private.narrative_record_cutover_receipt', ARRAY['result'], 'bevar_andres', NULL, NULL),
    ('S51',  'private.identity_relation_update_prelock', ARRAY['locked_person_ids','relation_id','current_signature',
                                                              'target_signature'], 'ingen', NULL, NULL),
    -- S58: øvrige jsonb/fritekst på fortolkningsniveau eller i bogens lag (Q9: til_kontrol).
    ('S58',  'private.interpretation_promotion', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.interpretation', ARRAY['value','decision_evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_persona_identity_candidate', ARRAY['basis'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.relation_reopen', ARRAY['context','note'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.text_revision_reconciliation', ARRAY['context'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.relation_classification_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.marriage_ordinal_correction', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.legacy_placement_disposition', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_record_placement_decision', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_persona_placement_decision', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('NY-C', 'private.identity_control_exclusion', ARRAY['source_persona_id'], 'bevar_andres', NULL, NULL),
    ('NY-D', 'private.relation_persona_profile', ARRAY['profile','source_id','predicate_forms','text_form'], 'ingen', NULL, NULL),
    -- Task 7 / R28: fritekstkontrol er selvstændig fra sletteplanen.
    ('S34b', 'suggestion', ARRAY['payload','vaerdi','note','kilde_fritekst'], 'bevar_andres', NULL, NULL),
    ('S38b', 'note', ARRAY['indhold'], 'bevar_andres', NULL, NULL),
    ('S38b', 'narrative', ARRAY['tekst'], 'bevar_andres', NULL, NULL),
    ('S58', 'note', ARRAY['indhold'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.identity_control_event', ARRAY['reason'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.identity_control_exclusion', ARRAY['reason'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_record_anchor_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_record_revision_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_observation_text', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.entity_description_source', ARRAY['citation_note'], 'bevar_andres', NULL, NULL),
    -- §1f Historik (ingen append-only-trigger, derfor ingen grund; M2-4)
    ('S54',  'change_event', ARRAY['tabel','row_pk','foer','efter'], 'slet', '12', NULL),
    ('S57',  'change_event', ARRAY['row_pk','foer','efter'], 'bevar_andres', NULL, NULL),
    ('S52',  'change_set', ARRAY['subjekt_type','subjekt_id'], 'slet', '13', NULL),
    ('S53',  'change_set', ARRAY['summary'], 'slet', '13', NULL),
    ('S55',  'change_set', ARRAY['reverterer_id'], 'slet', '13', NULL),
    ('S52b', 'change_set', ARRAY['subjekt_id','summary'], 'bevar_andres', NULL, NULL),
    -- S56: indgående FK'er til change_set (oversigt; handlingen ligger i S23/S36 og i at sættet bevares).
    ('S56',  'private.narrative_publication_event', ARRAY['change_set_id'], 'ingen', NULL, NULL),
    ('S56',  'paastand_korrektion', ARRAY['change_set_id'], 'ingen', NULL, NULL),
    ('S56',  'private.reimport_case_batch', ARRAY['change_set_id'], 'ingen', NULL, NULL)
  ) v(sted, tabel, kolonner, handling, fase, grund)
$function$;

-- private.person_purge_plan_fra_historik(bigint,jsonb)
CREATE OR REPLACE FUNCTION private.person_purge_plan_fra_historik(p_person_id bigint, p_historik jsonb)
 RETURNS TABLE(sted text, tabel text, pk jsonb, handling text, grund text, fase text, ekstra jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  -- Fam_c: familier, hvis indhold slettes = Fam_del + Fam_ind (review 37 P1+P2, løsning A). Familie- og
  -- medlemsrækker følger stadig kun Fam_del.
  famc AS MATERIALIZED (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  -- Projektejeren 2026-11-20: en relation DIREKTE mellem et medie og en BEVARET familie i Fam_ind (Fam_ind \ Fam_del)
  -- er ikke familieindhold: koblingen og dens historik består, og mediet låses (NY-E), så redaktionen kan finde og
  -- genfrigive billedet. Kun medie↔familie; alt andet familieindhold slettes som i løsning A.
  rk AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
    OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
  f AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  ff AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
  fd AS MATERIALIZED (SELECT id FROM f UNION SELECT id FROM ff),
  r AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='person' AND subjekt_id=p_person_id) OR (objekt_type='person' AND objekt_id=p_person_id)
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
  -- Q5-ejerskab bruger HELE R_fam, også overlap med R. Kun tællermængden rf er disjunkt.
  rf_all AS MATERIALIZED (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM rk) AND (
    (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
  rf AS MATERIALIZED (SELECT id FROM rf_all EXCEPT SELECT id FROM r),
  rd AS MATERIALIZED (SELECT id FROM r UNION SELECT id FROM rf),
  a AS MATERIALIZED (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM fd))
    OR (target_type='relation' AND target_id IN (SELECT id FROM rd))),
  n AS MATERIALIZED (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  h AS MATERIALIZED (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
    OR (subjekt_type='person' AND subjekt_id=p_person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  s AS MATERIALIZED (SELECT id FROM public.story WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  ed AS MATERIALIZED (SELECT id FROM public.entity_description WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  media_ref AS MATERIALIZED (
    SELECT subjekt_id AS id FROM public.relation WHERE id IN (SELECT id FROM rd) AND subjekt_type='media'
    UNION SELECT objekt_id FROM public.relation WHERE id IN (SELECT id FROM rd) AND objekt_type='media'),
  md AS MATERIALIZED (SELECT id FROM media_ref m WHERE
    NOT EXISTS (SELECT 1 FROM public.relation t WHERE ((t.subjekt_type='media' AND t.subjekt_id=m.id)
      OR (t.objekt_type='media' AND t.objekt_id=m.id)) AND t.id NOT IN (SELECT id FROM rd))
    AND NOT EXISTS (SELECT 1 FROM public.fact t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.narrative t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.story t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.note t WHERE t.target_type='media' AND t.target_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.suggestion t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.entity_description t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    -- En mention fra en tekst, der selv slettes (P's/Fam_del's narrativ eller en note i nt), holder ikke mediet i live;
    -- ellers ville P's portræt overleve sletningen, blot fordi P's egen biografi linker til det.
    AND NOT EXISTS (SELECT 1 FROM public.text_mention t WHERE t.maal_type='media' AND t.maal_id=m.id
      AND NOT ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n))
        OR (t.kilde_type='note' AND t.kilde_id IN (SELECT nn.id FROM public.note nn WHERE (nn.target_type='person' AND nn.target_id=p_person_id)
          OR (nn.target_type='family' AND nn.target_id IN (SELECT id FROM famc))
          OR (nn.target_type='fact' AND nn.target_id IN (SELECT id FROM fd)) OR (nn.target_type='relation' AND nn.target_id IN (SELECT id FROM rd UNION SELECT id FROM rk))))))),
  pei_raw AS MATERIALIZED (
    SELECT source_id::text AS source_id,record_key FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT j->>'source_id',j->>'record_key' FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
      WHERE e.tabel='person_external_id' AND e.row_pk->>'person_id'=p_person_id::text),
  pei AS MATERIALIZED (SELECT DISTINCT k.import_key,q.record_key FROM pei_raw q JOIN public.source k ON k.id::text=q.source_id
    WHERE q.record_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.person_external_id t
      WHERE t.source_id::text=q.source_id AND t.record_key=q.record_key AND t.person_id<>p_person_id)),
  feed_rx AS (SELECT '^((portrait|citat|naevnt|dagensperson):'||p_person_id::text
    ||'|(jubilaeum|embede):'||p_person_id::text||':.*|slaegt:'||p_person_id::text||':[0-9]+|slaegt:[0-9]+:'
    ||p_person_id::text||'|paadennedag:'||p_person_id::text||':(født|død):[0-9]+)$' AS rx),
  -- NY-E (review 37 P1+P2): bevarede medier, som en ikke-offentlig P er afbildet på (person→media, den retning
  -- media_afbilder_skjult læser). Relationen slettes (S14); frigivelsen låses, til en redaktør frigiver igen.
  ms AS MATERIALIZED (SELECT t.objekt_id AS id FROM public.relation t WHERE t.id IN (SELECT id FROM r)
    AND t.subjekt_type='person' AND t.subjekt_id=p_person_id AND t.rolle='afbildet' AND t.objekt_type='media'
    AND t.objekt_id NOT IN (SELECT id FROM md) AND private.person_purge_ikke_offentlig(p_person_id)
  -- + medier koblet direkte til en bevaret Fam_ind-familie (rk; kun for en ikke-offentlig P). Koblingen består og holder
  -- mediet i live, så det er aldrig i md. Én NY-E-række pr. medie (UNION).
  UNION SELECT CASE WHEN t.subjekt_type='media' THEN t.subjekt_id ELSE t.objekt_id END FROM public.relation t
    WHERE t.id IN (SELECT id FROM rk)
  -- + review 37 blok 3 (S4): billed-gaten følger familiens synlighed (media_afbilder_skjult læser media→family,
  -- 'afbildet'). Et medie, der afbilder en Fam_del-familie, mister koblingen med familien; lever det videre på en anden
  -- kobling (ikke i md), låses det som ovenfor, hvis familien var skjult FØR sletningen — uanset P's egen synlighed
  -- (en offentlig P med en levende eller privat partner). Planen beregnes, før noget slettes.
  UNION SELECT t.subjekt_id FROM public.relation t WHERE t.id IN (SELECT id FROM rd)
    AND t.subjekt_type='media' AND t.rolle='afbildet' AND t.objekt_type='family' AND t.objekt_id IN (SELECT id FROM fam_del)
    AND t.subjekt_id NOT IN (SELECT id FROM md) AND private.person_purge_familie_skjult(t.objekt_id)),
  x AS MATERIALIZED (SELECT source_persona_id AS id FROM private.source_persona_identity
    WHERE canonical_person_id=p_person_id AND decision_status='accepted'),
  -- persona_family_context(spouse) finder familier via PRINCIPALENS accepterede identitet.
  -- Gå baglæns fra fam; ægtefællens egen identitet behøver ikke pege på en person i fam.
  family_context_personas AS MATERIALIZED (
    SELECT DISTINCT spouse.source_persona_id AS id
    FROM public.family_member fm
    JOIN private.source_persona_identity i ON i.canonical_person_id=fm.person_id AND i.decision_status='accepted'
    JOIN private.interpretation_party_current principal ON principal.source_persona_id=i.source_persona_id
      AND principal.party_role='principal'
    JOIN private.interpretation_party_current spouse ON spouse.interpretation_key=principal.interpretation_key
      AND spouse.party_role='spouse'
    WHERE fm.family_id IN (SELECT id FROM fam) AND fm.rolle='partner'
      AND EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.source_persona_id=spouse.source_persona_id)),
  family_contexts AS MATERIALIZED (
    SELECT id,private.persona_family_context(id) AS context FROM family_context_personas),
  family_context_matches AS MATERIALIZED (
    SELECT c.id FROM family_contexts c WHERE EXISTS (
      SELECT 1 FROM jsonb_array_elements(c.context->'families') f WHERE f->>'family_id' IN (SELECT id::text FROM fam))),
  nt AS MATERIALIZED (SELECT id FROM public.note WHERE (target_type='person' AND target_id=p_person_id)
    OR (target_type='family' AND target_id IN (SELECT id FROM famc))
    OR (target_type='fact' AND target_id IN (SELECT id FROM fd)) OR (target_type='relation' AND target_id IN (SELECT id FROM rd))
    -- Sikkerhedsfund til rk (2026-11-20): en bevaret medie↔familie-kobling beholder sin evidenskæde (påstand, citat,
    -- konklusion; invariant 1, og evidensen er kun synlig, når relationen er), men noter og forslag på den er redaktionel
    -- fritekst og slettes som familieindhold, med historik.
    OR (target_type='relation' AND target_id IN (SELECT id FROM rk))),
  -- Forslag, der slettes: på P, på Fam_c, og på fakta/relationer, der slettes (fd, rd), samt på rk.
  sg AS MATERIALIZED (SELECT id FROM public.suggestion t WHERE (t.subjekt_type='person' AND t.subjekt_id=p_person_id)
    OR (t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM famc))
    OR (t.subjekt_type='fact' AND t.subjekt_id IN (SELECT id FROM fd))
    OR (t.subjekt_type='relation' AND t.subjekt_id IN (SELECT id FROM rd UNION SELECT id FROM rk))),
  hist AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(p_historik) h(tabel text,pk jsonb)),
  -- Samme hændelsesmængde som historiklukningen (hv): levende H + hændelser, hvis events slettes. Så forsvinder også en
  -- levende feed_pin (arkiv:/paadennedag:h:) på en tidligere hændelse med entydigt ejerskabsbevis (runde 4, punkt C).
  hvp AS MATERIALIZED (SELECT id::text AS id FROM h UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
    WHERE ce.tabel='haendelse' AND ce.id IN (SELECT (pk->>'id')::bigint FROM hist WHERE tabel='change_event')),
  av AS MATERIALIZED (SELECT id::text AS id FROM a UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
    JOIN hist ON hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',ce.id) WHERE ce.tabel='assertion'),
  prom_target AS MATERIALIZED (
    SELECT t.id,t.target_type,t.target_id,i.interpretation_key,
      (coalesce(i.source_persona_id IN (SELECT id FROM x),false) OR EXISTS (
        SELECT 1 FROM private.interpretation_party_current principal
        WHERE principal.interpretation_key=i.interpretation_key AND principal.party_role='principal'
          AND principal.source_persona_id IN (SELECT id FROM x))) AS own_binding,
      t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep) AS keep_family,
      (t.target_type='family' OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM ff))
        OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rf_all))
        OR (t.target_type='assertion' AND t.target_id IN (SELECT a.id FROM public.assertion a WHERE
          (a.target_type='fact' AND a.target_id IN (SELECT id FROM ff)) OR (a.target_type='relation' AND a.target_id IN (SELECT id FROM rf_all))))) AS family_target
    FROM private.interpretation_promotion t JOIN private.interpretation i ON i.id=t.interpretation_id
    WHERE (t.target_type='person' AND t.target_id=p_person_id)
      OR (t.target_type='family' AND t.target_id IN (SELECT id FROM fam))
      OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd))
      OR (t.target_type='assertion' AND t.target_id IN (SELECT id FROM a))
      OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
      OR (t.target_type='narrative' AND t.target_id IN (SELECT id FROM n))
      OR (t.target_type='haendelse' AND t.target_id IN (SELECT id FROM h))),
  prom AS MATERIALIZED (SELECT id,keep_family FROM prom_target WHERE NOT family_target OR own_binding),
  prom_other AS MATERIALIZED (SELECT id FROM prom_target WHERE family_target AND NOT keep_family
    AND NOT own_binding),
  jrx AS (SELECT '"[a-z_]*person[a-z_]*": "?'||p_person_id::text||'"?[],}]|"[a-z_]*(person|partner)[a-z_]*": \[[^]]*\m'||p_person_id::text||'\M' AS rx),
  token_rx AS (SELECT '\[\[(person:'||p_person_id::text||'|family:('||coalesce((SELECT string_agg(id::text,'|') FROM fam_del),'(?!)')
    ||')|media:('||coalesce((SELECT string_agg(id::text,'|') FROM md),'(?!)')||'))[|\]]' AS rx),
  raw(sted,tabel,pk,handling,grund,ekstra,prioritet) AS (
  SELECT 'S1'::text,'person'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person t WHERE t.id=p_person_id
  UNION ALL
  SELECT 'S2'::text,'person_external_id'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_external_id t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S3'::text,'family_member'::text,jsonb_build_object('family_id',t.family_id,'person_id',t.person_id,'rolle',t.rolle),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.family_member t WHERE t.person_id=p_person_id OR t.family_id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'S4'::text,'slaegtsnavn_karantaene'::text,jsonb_build_object('person_id',t.person_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.slaegtsnavn_karantaene t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S5'::text,'profiles'::text,jsonb_build_object('id',t.id),'nulstil'::text,'andres_ref'::text,'{}'::jsonb,0
    FROM public.profiles t WHERE t.reventlow_person_id=p_person_id
  UNION ALL
  SELECT 'S6'::text,'bookmark'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.bookmark t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S7'::text,'person_slaegt_membership'::text,jsonb_build_object('person_id',t.person_id,'slaegt_id',t.slaegt_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_slaegt_membership t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S8'::text,'person_lineage_membership'::text,jsonb_build_object('person_id',t.person_id,'lineage_id',t.lineage_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_lineage_membership t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S9'::text,'private.person_create_receipt'::text,jsonb_build_object('person_id',t.person_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.person_create_receipt t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S10'::text,'private.source_persona_identity'::text,jsonb_build_object('source_persona_id',t.source_persona_id,'canonical_person_id',t.canonical_person_id),'slet'::text,'hel_stroem'::text,jsonb_build_object('forrige_version',(SELECT max(e.version) FROM private.source_persona_identity_event e WHERE e.source_persona_id=t.source_persona_id)),0
    FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S11a'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'slet'::text,'hel_stroem'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_event t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S11b'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'slet'::text,'andres_ref'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_event t WHERE t.source_persona_id NOT IN (SELECT id FROM x) AND t.canonical_person_id=p_person_id
  UNION ALL
  SELECT 'S12'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_candidate t WHERE t.candidate_person_id=p_person_id
  UNION ALL
  SELECT 'S13'::text,'fact'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.fact t WHERE t.id IN (SELECT id FROM f)
  UNION ALL
  SELECT 'S13b'::text,'fact'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.fact t WHERE t.id IN (SELECT id FROM ff)
  UNION ALL
  -- Steder fase 3: koblingen til en navneform. navneform_id står i ekstra, så previewets hash binder (fact_id,
  -- navneform_id): en omkobling på samme faktum giver en ny hash.
  SELECT 'NY-F'::text,'fact_stedform'::text,jsonb_build_object('fact_id',t.fact_id),'slet'::text,'egen'::text,
      jsonb_build_object('navneform_id',t.navneform_id),0
    FROM public.fact_stedform t WHERE t.fact_id IN (SELECT id FROM fd)
  UNION ALL
  SELECT 'S19'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.relation t WHERE t.id IN (SELECT id FROM r) AND ((t.subjekt_type='fact' AND t.subjekt_id IN (SELECT id FROM f)) OR (t.objekt_type='fact' AND t.objekt_id IN (SELECT id FROM f)))
  UNION ALL
  SELECT 'S14'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,1
    FROM public.relation t WHERE t.id IN (SELECT id FROM r)
  UNION ALL
  SELECT 'S14b'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.relation t WHERE t.id IN (SELECT id FROM rf)
  UNION ALL
  SELECT 'S15'::text,'assertion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.id IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S16'::text,'conclusion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.conclusion t WHERE (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd)) OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
  UNION ALL
  SELECT 'S17'::text,'citation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.citation t WHERE t.assertion_id IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S18'::text,'note'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.note t WHERE t.id IN (SELECT id FROM nt)
  UNION ALL
  SELECT 'S20'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.objekt_type='person' AND t.objekt_id=p_person_id AND t.id NOT IN (SELECT id FROM a)
  UNION ALL
  SELECT 'NY-A'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.objekt_type='family' AND t.objekt_id IN (SELECT id FROM fam_del) AND t.id NOT IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S21'::text,'narrative'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.narrative t WHERE t.id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S22'::text,'private.narrative_record_publication'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.narrative_record_publication t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S23'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.narrative_publication_event t WHERE t.narrative_id IN (SELECT id FROM n) AND EXISTS (SELECT 1 FROM public.narrative q WHERE q.id=t.narrative_id AND q.subjekt_type='person')
  UNION ALL
  SELECT 'S23'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM private.narrative_publication_event t WHERE t.narrative_id IN (SELECT id FROM n) AND EXISTS (SELECT 1 FROM public.narrative q WHERE q.id=t.narrative_id AND q.subjekt_type='family')
  UNION ALL
  SELECT 'S24'::text,'private.narrative_legacy_publication'::text,jsonb_build_object('legacy_publication_ref',t.legacy_publication_ref),'slet'::text,'egen'::text,jsonb_build_object('nulstil_latest_event_id',t.latest_event_id IS NOT NULL),0
    FROM private.narrative_legacy_publication t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S25'::text,'haendelse'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.haendelse t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S26'::text,'haendelse'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.haendelse t WHERE t.id IN (SELECT id FROM h) AND t.narrative_id NOT IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S27'::text,'haendelse'::text,jsonb_build_object('id',t.id),'loesn'::text,'andres_ref'::text,jsonb_build_object('fact_id',t.fact_id IN (SELECT id FROM fd),'relation_id',t.relation_id IN (SELECT id FROM rd)),0
    FROM public.haendelse t WHERE t.id NOT IN (SELECT id FROM h) AND (t.fact_id IN (SELECT id FROM fd) OR t.relation_id IN (SELECT id FROM rd))
  UNION ALL
  SELECT 'S28'::text,'text_mention'::text,jsonb_build_object('kilde_type',t.kilde_type,'kilde_id',t.kilde_id,'maal_type',t.maal_type,'maal_id',t.maal_id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM public.text_mention t WHERE (t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n)) OR (t.kilde_type='note' AND t.kilde_id IN (SELECT id FROM nt))
  UNION ALL
  SELECT 'S30'::text,'story'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.story t WHERE t.id IN (SELECT id FROM s)
  UNION ALL
  SELECT 'S30'::text,'story_kilde'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.story_kilde t WHERE t.story_id IN (SELECT id FROM s)
  UNION ALL
  SELECT 'S31'::text,'story'::text,jsonb_build_object('id',t.id),'loesn'::text,'andres_ref'::text,jsonb_build_object('fact_id',t.fact_id IN (SELECT id FROM fd),'relation_id',t.relation_id IN (SELECT id FROM rd),'haendelse_id',t.haendelse_id IN (SELECT id FROM h)),0
    FROM public.story t WHERE t.id NOT IN (SELECT id FROM s) AND (t.fact_id IN (SELECT id FROM fd) OR t.relation_id IN (SELECT id FROM rd) OR t.haendelse_id IN (SELECT id FROM h))
  UNION ALL
  SELECT 'NY-B'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.feed_pin t WHERE t.kort_noegle IN (SELECT 'story:'||id FROM s UNION SELECT 'paadennedag:h:'||id FROM hvp) OR t.kort_noegle='dagensperson:'||p_person_id::text
  UNION ALL
  SELECT 'S32'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,1
    FROM public.feed_pin t WHERE t.kort_noegle ~ (SELECT rx FROM feed_rx) OR t.kort_noegle IN (SELECT 'story:'||id FROM s UNION SELECT 'arkiv:'||id FROM hvp UNION SELECT 'paadennedag:h:'||id FROM hvp UNION SELECT 'forbundet:'||id FROM fam_del)
  UNION ALL
  SELECT 'S33'::text,'entity_description'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.entity_description t WHERE t.id IN (SELECT id FROM ed)
  UNION ALL
  SELECT 'S33'::text,'private.entity_description_source'::text,jsonb_build_object('description_id',t.description_id,'source_record_id',t.source_record_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.entity_description_source t WHERE t.description_id IN (SELECT id FROM ed)
  UNION ALL
  SELECT 'S34'::text,'suggestion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.suggestion t WHERE t.id IN (SELECT id FROM sg)
  UNION ALL
  SELECT 'S35'::text,'import_korrektion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.import_korrektion t WHERE EXISTS (SELECT 1 FROM pei WHERE import_key=t.import_key AND record_key=t.record_key)
  UNION ALL
  SELECT 'S36'::text,'paastand_korrektion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.paastand_korrektion t WHERE t.assertion_id::text IN (SELECT id FROM av)
  UNION ALL
  SELECT 'S37'::text,'media'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,jsonb_build_object('bucket',t.bucket,'storage_path',t.storage_path),0
    FROM public.media t WHERE t.id IN (SELECT id FROM md)
  UNION ALL
  SELECT 'S37'::text,'media_variant'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,jsonb_build_object('bucket',(SELECT m.bucket FROM public.media m WHERE m.id=t.media_id),'storage_path',t.storage_path),0
    FROM public.media_variant t WHERE t.media_id IN (SELECT id FROM md)
  UNION ALL
  SELECT 'NY-E'::text,'media'::text,jsonb_build_object('id',t.id),'skjul'::text,NULL::text,'{}'::jsonb,0
    FROM public.media t WHERE t.id IN (SELECT id FROM ms)
  UNION ALL
  SELECT 'S38'::text,'family'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.family t WHERE t.id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'S39a'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE NOT keep_family)
  UNION ALL
  SELECT 'Prom_egen_fam'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE keep_family)
  UNION ALL
  SELECT 'S39b'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom_other)
  UNION ALL
  -- R39: behold andres promotion intakt; P må først slettes efter redaktionel rettelse.
  -- interpretation_party_current afgrænser til den gældende part, aldrig historiske partsrækker.
  SELECT 'S39f'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM prom_target t WHERE t.keep_family AND NOT t.own_binding AND EXISTS (
      SELECT 1 FROM private.interpretation_party_current party
      WHERE party.interpretation_key=t.interpretation_key AND party.party_role<>'principal'
        AND party.source_persona_id IN (SELECT id FROM x))
  UNION ALL
  SELECT 'S40'::text,'private.legacy_placement_disposition'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.legacy_placement_disposition t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S41a'::text,'private.reimport_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_event t WHERE t.canonical_person_id=p_person_id
  UNION ALL
  SELECT 'S42'::text,'private.reimport_name_completion_result'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_name_completion_result t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S43a'::text,'private.reimport_case_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_case_event t WHERE t.action='record_assign' AND t.payload->>'target_person_id'=p_person_id::text
  UNION ALL
  SELECT 'S45a'::text,'private.identity_control_parent_card'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.identity_control_parent_card t WHERE t.counterpart_person_id=p_person_id
  UNION ALL
  SELECT 'M5'::text,'private.identity_control_parent_event'::text,jsonb_build_object('card_id',t.card_id,'seq',t.seq),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.identity_control_parent_event t WHERE t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE counterpart_person_id=p_person_id)
  UNION ALL
  SELECT 'S49a'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.relation_reopen t WHERE t.superseded_promotion_id IN (SELECT id FROM prom)
  UNION ALL
  SELECT 'S49b'::text,'private.text_revision_reconciliation'::text,jsonb_build_object('id',t.id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.text_revision_reconciliation t WHERE t.old_promotion_id IN (SELECT id FROM prom) OR t.new_promotion_id IN (SELECT id FROM prom) OR EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=t.revision_batch_id AND e.element_id=t.revision_element_id AND e.canonical_person_id=p_person_id)
  UNION ALL
  SELECT 'S49d'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.relation_reopen t WHERE t.superseded_promotion_id NOT IN (SELECT id FROM prom) AND (t.from_family_id IN (SELECT id FROM fam_del) OR t.to_family_id IN (SELECT id FROM fam_del))
  UNION ALL
  SELECT 'S54'::text,'change_event'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_event t WHERE EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S55'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NOT NULL AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S52'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NULL AND t.subjekt_type='person' AND t.subjekt_id=p_person_id AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S53'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NULL AND NOT (coalesce(t.subjekt_type,'')='person' AND t.subjekt_id IS NOT DISTINCT FROM p_person_id) AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S11c'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.source_persona_identity_event t WHERE t.source_persona_id NOT IN (SELECT id FROM x) AND t.evidence->'same_individual_person_ids' @> to_jsonb(p_person_id)
  UNION ALL
  SELECT 'S23b'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_publication_event t WHERE t.narrative_id NOT IN (SELECT id FROM n) AND (t.before_state::text ~ (SELECT rx FROM jrx) OR t.after_state::text ~ (SELECT rx FROM jrx))
  UNION ALL
  SELECT 'S23b'::text,'private.narrative_legacy_publication'::text,jsonb_build_object('legacy_publication_ref',t.legacy_publication_ref),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_legacy_publication t WHERE t.narrative_id NOT IN (SELECT id FROM n) AND t.baseline_state::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S32c'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.feed_pin t WHERE t.kort_noegle IN (SELECT 'forbundet:'||id FROM fam_keep)
  UNION ALL
  SELECT 'S34b'::text,'suggestion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.suggestion t WHERE t.id NOT IN (SELECT id FROM sg)
      AND (t.vaerdi ~ (SELECT rx FROM jrx) OR t.note ~ (SELECT rx FROM jrx)
        OR t.kilde_fritekst ~ (SELECT rx FROM jrx) OR t.payload::text ~ (SELECT rx FROM jrx))
  UNION ALL
  SELECT 'S38b'::text,'note'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.note t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text,'narrative'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.narrative t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S37b'::text,'media'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.media t WHERE t.id IN (SELECT id FROM media_ref) AND t.id NOT IN (SELECT id FROM md)
  UNION ALL
  SELECT 'S38b'::text,'family'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.family t WHERE t.id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text,'assertion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.assertion t WHERE t.target_type='fact' AND t.target_id IN (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S38b'::text,'citation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.citation t WHERE t.assertion_id IN (SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S39c'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.interpretation_promotion t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S41b'::text,'private.reimport_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_event t WHERE (t.operation='activation' AND t.payload->'post_activation_receipts' ? p_person_id::text) OR (t.operation='publication_identity' AND t.payload->>'same_as_hint_person_id'=p_person_id::text)
  UNION ALL
  SELECT 'S43b'::text,'private.reimport_case_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_case_event t WHERE t.action='identity_different' AND t.payload->'person_ids' @> to_jsonb(p_person_id)
  UNION ALL
  SELECT 'S44a'::text,'private.reimport_authorization'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_authorization t WHERE EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id IN (SELECT b.id FROM private.reimport_batch b WHERE b.authorization_id=t.id) AND e.canonical_person_id=p_person_id) OR t.authorized_elements::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S44b'::text,'private.reimport_case_authorization'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_case_authorization t WHERE t.authorized_elements::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S45b'::text,'private.identity_control_parent_card'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_parent_card t WHERE p_person_id=ANY(t.partner_ids) AND t.counterpart_person_id<>p_person_id
  UNION ALL
  SELECT 'S45b'::text,'private.identity_control_parent_event'::text,jsonb_build_object('card_id',t.card_id,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_parent_event t WHERE t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE p_person_id=ANY(partner_ids) AND counterpart_person_id<>p_person_id)
  UNION ALL
  SELECT 'S46'::text,'private.identity_control_sample'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_sample t WHERE EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.candidate_person_id=p_person_id AND (t.expected=c.id::text OR (jsonb_typeof(t.mapping)='object' AND EXISTS (SELECT 1 FROM jsonb_each_text(t.mapping) m WHERE m.value=c.id::text))))
  UNION ALL
  SELECT 'S48'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.interpretation_promotion t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S48'::text,'private.relation_classification_event'::text,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.relation_classification_event t WHERE t.evidence->>'family_id' IN (SELECT id::text FROM fam)
  UNION ALL
  SELECT 'S48'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.source_persona_identity_candidate t WHERE t.source_persona_id IN (SELECT id FROM family_context_matches)
  UNION ALL
  SELECT 'S49c'::text,'private.marriage_ordinal_correction'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.marriage_ordinal_correction t WHERE t.family_id IN (SELECT id FROM fam)
  UNION ALL
  SELECT 'S50'::text,'private.narrative_record_cutover_receipt'::text,jsonb_build_object('nonce',t.nonce),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_record_cutover_receipt t WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(t.result->'record_events','[]')) e WHERE e->>'narrative_id' IN (SELECT id::text FROM n))
  UNION ALL
  SELECT 'S57'::text,'change_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.change_event t WHERE EXISTS (SELECT 1 FROM public.change_event e JOIN hist ON hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',e.id) WHERE e.change_set_id=t.change_set_id)
  UNION ALL
  SELECT 'S52b'::text,'change_set'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.change_set t WHERE t.subjekt_type='person' AND t.subjekt_id=p_person_id
  UNION ALL
  SELECT 'NY-C'::text,'private.identity_control_exclusion'::text,jsonb_build_object('control_run_id',t.control_run_id,'source_persona_id',t.source_persona_id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_exclusion t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S58'::text,'private.interpretation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.interpretation t WHERE t.value::text ~ (SELECT rx FROM jrx) OR t.decision_evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_persona_identity_candidate t WHERE t.basis::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.relation_reopen t WHERE t.context::text ~ (SELECT rx FROM jrx) OR t.note::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.text_revision_reconciliation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.text_revision_reconciliation t WHERE t.context::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.relation_classification_event'::text,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.relation_classification_event t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.marriage_ordinal_correction'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.marriage_ordinal_correction t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.legacy_placement_disposition'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.legacy_placement_disposition t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_record_placement_decision'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_record_placement_decision t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_persona_placement_decision'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_persona_placement_decision t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S29'::text,'narrative'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.narrative t WHERE (t.id IN (SELECT id FROM n)) IS NOT TRUE AND (t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'note'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.note t WHERE (t.id IN (SELECT id FROM nt)) IS NOT TRUE AND (t.indhold::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'story'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.story t WHERE (t.id IN (SELECT id FROM s)) IS NOT TRUE AND (t.titel::text ~ (SELECT rx FROM token_rx) OR t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'entity_description'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.entity_description t WHERE (t.id IN (SELECT id FROM ed)) IS NOT TRUE AND (t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'haendelse'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.haendelse t WHERE (t.id IN (SELECT id FROM h)) IS NOT TRUE AND (t.klausul::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S34b'::text,'suggestion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.suggestion t WHERE t.id NOT IN (SELECT id FROM sg) AND (t.vaerdi::text ~ (SELECT rx FROM token_rx) OR t.note::text ~ (SELECT rx FROM token_rx) OR t.kilde_fritekst::text ~ (SELECT rx FROM token_rx) OR t.payload::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.assertion t WHERE (t.id IN (SELECT id FROM a)) IS NOT TRUE AND (t.vaerdi_tekst::text ~ (SELECT rx FROM token_rx) OR t.date_raw::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'citation'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.citation t WHERE (t.assertion_id IN (SELECT id FROM a)) IS NOT TRUE AND (t.citat_tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'media'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.media t WHERE (t.id IN (SELECT id FROM md)) IS NOT TRUE AND (t.titel::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'text_mention'::text,jsonb_build_object('kilde_type',t.kilde_type,'kilde_id',t.kilde_id,'maal_type',t.maal_type,'maal_id',t.maal_id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.text_mention t WHERE ((t.maal_type='person' AND t.maal_id=p_person_id) OR (t.maal_type='family' AND t.maal_id IN (SELECT id FROM fam_del)) OR (t.maal_type='media' AND t.maal_id IN (SELECT id FROM md))) AND ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n)) OR (t.kilde_type='note' AND t.kilde_id IN (SELECT id FROM nt))) IS NOT TRUE
  ), chosen AS (
    -- Én fysisk række, én handling. Blokér vinder altid (en løsnet/bevaret række med dødt link skal stoppe sletningen);
    -- derefter prioritet: S19/NY-B er delmængder; slet vinder over bevar_andres.
    -- S24's mellem-UPDATE er en udførelsesdetalje i ekstra, ikke en anden manifest-/facitrække.
    SELECT DISTINCT ON (tabel,pk) * FROM raw ORDER BY tabel,pk,(handling='blokér') DESC,prioritet,sted COLLATE "C"
  )
SELECT c.sted,c.tabel,c.pk,c.handling,c.grund,i.fase,c.ekstra FROM chosen c
JOIN private.person_purge_inventar() i ON (i.sted,i.tabel,i.handling)=(c.sted,c.tabel,c.handling)
  AND i.grund IS NOT DISTINCT FROM c.grund
$function$;

-- private.person_purge_preview_fra_plan(bigint,jsonb)
CREATE OR REPLACE FUNCTION private.person_purge_preview_fra_plan(p_person_id bigint, p_plan jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_navn text; v_plan jsonb := p_plan; v_result jsonb;
BEGIN
  SELECT visning_navn INTO v_navn FROM public.person WHERE id=p_person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  WITH
  plan AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_plan)
    q(sted text,tabel text,pk jsonb,handling text,grund text,fase text,ekstra jsonb)),
  slettes AS MATERIALIZED (SELECT tabel,pk FROM plan WHERE handling='slet'),
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_del AS MATERIALIZED (SELECT (pk->>'id')::bigint AS id FROM slettes WHERE tabel='family'),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  x AS MATERIALIZED (SELECT (pk->>'source_persona_id')::uuid AS id FROM slettes WHERE tabel='private.source_persona_identity'),
  xy AS MATERIALIZED (SELECT id FROM x UNION SELECT source_persona_id FROM private.source_persona_identity_event
    WHERE canonical_person_id=p_person_id),
  candidates AS MATERIALIZED (SELECT id,run_id FROM private.source_persona_identity_candidate WHERE candidate_person_id=p_person_id),
  -- §4.3: population, mapping, expected, exclusions og forældrekort er selvstændige indgange.
  affected_control AS MATERIALIZED (
    SELECT s.control_run_id AS id FROM private.identity_control_sample s WHERE s.source_persona_id IN (SELECT id FROM xy)
      OR s.expected IN (SELECT id::text FROM candidates)
      OR EXISTS (SELECT 1 FROM jsonb_each_text(s.mapping) m WHERE m.value IN (SELECT id::text FROM candidates))
    UNION SELECT control_run_id FROM private.identity_control_exclusion WHERE source_persona_id IN (SELECT id FROM x)
    UNION SELECT control_run_id FROM private.identity_control_parent_card
      WHERE counterpart_person_id=p_person_id OR p_person_id=ANY(partner_ids) OR family_id IN (SELECT id FROM fam)
    UNION SELECT r.id FROM private.identity_control_run r WHERE r.candidate_run_id IN (SELECT run_id FROM candidates)),
  control AS MATERIALIZED (
    SELECT r.id,r.source_id,r.candidate_run_id,
      (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=r.id ORDER BY e.seq DESC LIMIT 1) AS status,
      r.candidate_run_id=(SELECT cr.id FROM private.source_persona_identity_candidate_run cr
        WHERE cr.source_id=r.source_id ORDER BY cr.run_seq DESC LIMIT 1) AS gaeldende
    FROM private.identity_control_run r WHERE r.id IN (SELECT id FROM affected_control)),
  sources AS MATERIALIZED (
    SELECT source_id AS id FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT source_id FROM private.source_persona WHERE id IN (SELECT id FROM xy)
    UNION SELECT r.source_id FROM private.source_persona_identity_candidate_run r WHERE r.id IN (SELECT run_id FROM candidates)
    UNION SELECT source_id FROM control),
  c_removed AS MATERIALIZED (
    SELECT e.id,e.batch_id,e.payload->>'persona_batch_id' AS persona_batch_id
    FROM private.reimport_event e JOIN slettes d ON d.tabel='private.reimport_event' AND d.pk=jsonb_build_object('id',e.id)
    JOIN private.reimport_batch b ON b.id=e.batch_id AND b.status IN ('finalized','activated')
    WHERE e.operation='publication_identity'),
  blockers AS (
    SELECT jsonb_build_object('art',CASE WHEN sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN sted IN ('S39b','S39f','S49d') THEN 'anden_promotion' ELSE 'link_i_tekst' END,
      'sted',sted,'tabel',tabel,'pk',pk) AS j FROM plan WHERE handling='blokér'
    UNION ALL SELECT jsonb_build_object('art','aaben_koersel','pk',jsonb_build_object('id',id),
      'tabel','private.identity_control_run') FROM control WHERE status IS NULL OR status='sealed'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',b.id))
      FROM private.reimport_batch b WHERE b.source_id IN (SELECT id FROM sources) AND
        (b.status='open' OR (b.status='finalized' AND EXISTS (SELECT 1 FROM private.reimport_event e
          WHERE e.batch_id=b.id AND e.operation='person_create' AND e.canonical_person_id=p_person_id)))
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',c.id))
      FROM private.reimport_batch c JOIN private.reimport_authorization a ON a.id=c.authorization_id AND a.operation='name_completion'
      JOIN private.reimport_batch b ON to_jsonb(b.id)=a.authorized_elements->'source_batch_id'
      WHERE c.source_id IN (SELECT id FROM sources) AND c.status='finalized' AND b.status='finalized'
        AND EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=b.id AND e.operation='person_create'
          AND e.canonical_person_id=p_person_id)
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued' AND expires_at>now()
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_batch','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_batch WHERE source_id IN (SELECT id FROM sources) AND status='open'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued'
    -- Kun tab af den SIDSTE gyldige C-hændelse for B genlukker køen; en C i en anden batch tæller også.
    UNION ALL SELECT DISTINCT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch',
        'pk',jsonb_build_object('id',r.persona_batch_id)) FROM c_removed r
      WHERE r.persona_batch_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
        WHERE e.operation='publication_identity' AND e.payload->>'persona_batch_id'=r.persona_batch_id
          AND b.status IN ('finalized','activated') AND b.source_id IN (SELECT id FROM sources)
          AND e.id NOT IN (SELECT id FROM c_removed))
    UNION ALL SELECT jsonb_build_object('art','afventer_kontrol','tabel','private.source_persona','pk',jsonb_build_object('id',id))
      FROM xy WHERE private.persona_awaiting_control(id)
    UNION ALL SELECT jsonb_build_object('art','samme_som_knudepunkt','antal',count(DISTINCT
      CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END))
      FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
        AND (r.subjekt_id=p_person_id OR r.objekt_id=p_person_id)
      HAVING count(DISTINCT CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END)>=2),
  affected_records AS MATERIALIZED (
    SELECT DISTINCT rp.source_record_id AS id FROM private.source_persona_placement_current pp
      JOIN private.source_record_placement_current rp ON rp.id=pp.record_placement_id
      WHERE pp.source_persona_id IN (SELECT id FROM x) AND pp.decision_status='accepted'
        AND pp.placement_role IN ('principal_member','co_principal') AND rp.decision_status='accepted'),
  stale_narratives AS MATERIALIZED (
    SELECT DISTINCT np.narrative_id AS id FROM private.narrative_record_publication np
      WHERE np.source_record_id IN (SELECT id FROM affected_records) AND np.status IN ('draft','published')
        AND np.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
    UNION SELECT h.narrative_id FROM public.haendelse h JOIN slettes d ON d.tabel='haendelse' AND d.pk=jsonb_build_object('id',h.id)
      WHERE h.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
        AND NOT EXISTS (SELECT 1 FROM public.haendelse kept WHERE kept.narrative_id=h.narrative_id AND kept.id NOT IN
          (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='haendelse'))),
  stale_bindings AS MATERIALIZED (
    SELECT p.id FROM private.interpretation_promotion p WHERE p.target_type='family' AND p.target_id IN (SELECT id FROM fam)
      AND p.id NOT IN (SELECT (pk->>'id')::uuid FROM slettes WHERE tabel='private.interpretation_promotion')),
  warnings AS (
    SELECT jsonb_build_object('art','fortrydelse_mistes','batch_id',batch_id,'vej',vej,'niveau',niveau) AS j
      FROM private.person_purge_fortrydelse(p_person_id,v_plan) WHERE niveau IS NOT NULL
    UNION ALL SELECT jsonb_build_object('art','kontrolkoersel_failer','control_run_id',id,'niveau','advarsel')
      FROM control WHERE status='passed' AND gaeldende
    UNION ALL SELECT jsonb_build_object('art','forældede_bindinger','niveau','advarsel',
      'narrativer',(SELECT count(*) FROM stale_narratives),'bindinger',(SELECT count(*) FROM stale_bindings))
      WHERE EXISTS (SELECT 1 FROM stale_narratives) OR EXISTS (SELECT 1 FROM stale_bindings)),
  -- Codex-fund B (runde 4): familieejerskab for de bevarede Fam_ind-familier (fi), afledt TRANSITIVT: familie → fakta
  -- → relationer (familie- eller fakta-ende) → noter, forslag og evidens; narrativ → hændelser; story → kilder. Kilderne
  -- er de levende rækker og de historik-events, der SLETTES (slettes-id'erne): alt familieindhold i historikken, der
  -- fjernes, ligger dér, så ingen fuld scanning af change_event (preview-loftet er 8 s). Samme mapping giver
  -- kategorierne og historiktællingen. Bruges kun til visning; sletningen afgøres af planen.
  fi AS MATERIALIZED (SELECT id FROM private.person_purge_familieindhold(p_person_id) EXCEPT SELECT id FROM fam_del),
  -- Koblinger (fact_stedform) er nøglet på {fact_id}; rid er da faktummets id, så de tælles under faktummets familie.
  ev AS MATERIALIZED (SELECT e.id,e.change_set_id,e.tabel,e.op,
      CASE e.tabel WHEN 'fact_stedform' THEN e.row_pk->>'fact_id' ELSE e.row_pk->>'id' END AS rid,v.j FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE EXISTS (SELECT 1 FROM fi) AND v.j IS NOT NULL
      AND e.id IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='change_event')),
  ofa AS MATERIALIZED (
    SELECT f.subjekt_id AS k,f.id::text AS id FROM public.fact f WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='fact' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  orl AS MATERIALIZED (
    SELECT r.subjekt_id AS k,r.id::text AS id FROM public.relation r WHERE r.subjekt_type='family' AND r.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT r.objekt_id,r.id::text FROM public.relation r WHERE r.objekt_type='family' AND r.objekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.subjekt_type='fact' AND r.subjekt_id::text=o.id
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.objekt_type='fact' AND r.objekt_id::text=o.id
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT (j->>'objekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT o.k,ev.rid FROM ev JOIN ofa o ON ev.tabel='relation'
      AND ((ev.j->>'subjekt_type'='fact' AND ev.j->>'subjekt_id'=o.id) OR (ev.j->>'objekt_type'='fact' AND ev.j->>'objekt_id'=o.id))),
  onr AS MATERIALIZED (
    SELECT n.subjekt_id AS k,n.id::text AS id FROM public.narrative n WHERE n.subjekt_type='family' AND n.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='narrative' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  ost AS MATERIALIZED (
    SELECT t.subjekt_id AS k,t.id::text AS id FROM public.story t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='story' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  -- Mål (fakta/relationer) for evidens og noter: (k, 'fact'|'relation', id).
  omaal AS MATERIALIZED (SELECT k,'fact'::text AS typ,id FROM ofa UNION ALL SELECT k,'relation',id FROM orl),
  oas AS MATERIALIZED (
    SELECT o.k,a.id::text AS id FROM public.assertion a JOIN omaal o ON a.target_type=o.typ AND a.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='assertion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  ocn AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.conclusion c JOIN omaal o ON c.target_type=o.typ AND c.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='conclusion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  oci AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.citation c JOIN oas o ON c.assertion_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oas o ON ev.tabel='citation' AND ev.j->>'assertion_id'=o.id),
  ono AS MATERIALIZED (
    SELECT o.target_id AS k,o.id::text AS id FROM public.note o WHERE o.target_type='family' AND o.target_id IN (SELECT id FROM fi)
    UNION SELECT m.k,o.id::text FROM public.note o JOIN omaal m ON o.target_type=m.typ AND o.target_id::text=m.id
    UNION SELECT (j->>'target_id')::bigint,rid FROM ev
      WHERE tabel='note' AND j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM fi)
    UNION SELECT m.k,ev.rid FROM ev JOIN omaal m ON ev.tabel='note' AND ev.j->>'target_type'=m.typ AND ev.j->>'target_id'=m.id),
  -- Hændelser: levende under familien eller dens narrativ; historiske med samme beviser som historiklukningen (feed-dom
  -- åbnet for netop hændelsen med familien som subjekt, eller kaskadesletning af familiens narrativ).
  oha AS MATERIALIZED (
    SELECT h.subjekt_id AS k,h.id::text AS id FROM public.haendelse h WHERE h.subjekt_type='family' AND h.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,h.id::text FROM public.haendelse h JOIN onr o ON h.narrative_id::text=o.id
    UNION SELECT cs.subjekt_id,ev.rid FROM ev JOIN public.change_set cs ON cs.id=ev.change_set_id
      WHERE ev.tabel='haendelse' AND cs.operation='red_set_haendelse_status' AND cs.subjekt_type='family'
        AND cs.subjekt_id IN (SELECT id FROM fi) AND cs.summary LIKE '% på hændelse '||ev.rid
    UNION SELECT o.k,ev.rid FROM ev JOIN ev x ON x.change_set_id=ev.change_set_id AND x.tabel='narrative' AND x.op='DELETE'
      JOIN onr o ON o.id=x.rid WHERE ev.tabel='haendelse' AND ev.op='DELETE'),
  osk AS MATERIALIZED (
    SELECT o.k,t.id::text AS id FROM public.story_kilde t JOIN ost o ON t.story_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN ost o ON ev.tabel='story_kilde' AND ev.j->>'story_id'=o.id),
  osg AS MATERIALIZED (
    SELECT g.subjekt_id AS k,g.id::text AS id FROM public.suggestion g WHERE g.subjekt_type='family' AND g.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT m.k,g.id::text FROM public.suggestion g JOIN omaal m ON g.subjekt_type=m.typ AND g.subjekt_id::text=m.id),
  ofp AS MATERIALIZED (
    SELECT o.k,ev.rid AS id FROM ev JOIN ost o ON ev.tabel='feed_pin' AND ev.j->>'kort_noegle'='story:'||o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oha o ON ev.tabel='feed_pin'
      AND ev.j->>'kort_noegle' IN ('arkiv:'||o.id,'paadennedag:h:'||o.id)),
  own AS MATERIALIZED (
    SELECT k,'fact'::text AS tabel,id FROM ofa UNION SELECT k,'fact_stedform',id FROM ofa
    UNION SELECT k,'relation',id FROM orl UNION SELECT k,'narrative',id FROM onr
    UNION SELECT k,'story',id FROM ost UNION SELECT k,'assertion',id FROM oas UNION SELECT k,'conclusion',id FROM ocn
    UNION SELECT k,'citation',id FROM oci UNION SELECT k,'note',id FROM ono UNION SELECT k,'haendelse',id FROM oha
    UNION SELECT k,'story_kilde',id FROM osk UNION SELECT k,'suggestion',id FROM osg UNION SELECT k,'feed_pin',id FROM ofp),
  fi_slettes AS MATERIALIZED (SELECT o.k,d.tabel,(d.pk->>'id')::bigint AS id FROM slettes d JOIN own o
    ON o.tabel=d.tabel AND o.id=d.pk->>'id' WHERE d.tabel IN ('fact','note','narrative','haendelse','story','relation','suggestion')),
  fi_historik AS MATERIALIZED (SELECT o.k,count(DISTINCT ev.id) AS n FROM ev JOIN own o ON o.tabel=ev.tabel AND o.id=ev.rid GROUP BY o.k),
  steder AS (SELECT sted,jsonb_agg(jsonb_build_object('tabel',tabel,'pk',pk,'handling',handling,'grund',grund,'fase',fase,'ekstra',ekstra)
      ORDER BY tabel COLLATE "C",pk::text COLLATE "C") AS j FROM plan GROUP BY sted),
  storage AS (SELECT DISTINCT ekstra->>'bucket' AS bucket,ekstra->>'storage_path' AS sti
    FROM plan WHERE handling='slet' AND tabel IN ('media','media_variant') AND ekstra->>'storage_path' IS NOT NULL)
  SELECT jsonb_build_object(
    'person_id',p_person_id,'navn',v_navn,
    'steder',coalesce((SELECT jsonb_object_agg(sted,j) FROM steder),'{}'::jsonb),
    'historik',jsonb_build_object('events',(SELECT count(*) FROM slettes WHERE tabel='change_event'),
      'saet',(SELECT count(*) FROM slettes WHERE tabel='change_set')),
    'familier_slettes',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_del),'[]'::jsonb),
    'familier_bevares',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_keep),'[]'::jsonb),
    -- Review 37 P1+P2: kun vielser, der faktisk bliver stående. Bevarede familiers indhold, der slettes (Fam_ind),
    -- pr. familie; de låste medier står for sig.
    'vielser_staar',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM public.fact
      WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep) AND faktatype='vielse'
        AND jsonb_build_object('id',id) NOT IN (SELECT pk FROM slettes WHERE tabel='fact')),'[]'::jsonb),
    -- Codex-fund B: berørte familier udledes af hele Fam_ind-sletteplanen, alle kategorier inkl. historik, via den
    -- transitive ejerskabsmapping ovenfor (own), så en familie med fx kun en story, en relation eller kun historik vises.
    'familieindhold_slettes',coalesce((SELECT jsonb_agg(x.j ORDER BY x.k) FROM (
      SELECT k.id AS k,jsonb_build_object('family_id',k.id,
        'fakta',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='fact'),'[]'::jsonb),
        'noter',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='note'),'[]'::jsonb),
        'narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='narrative'),'[]'::jsonb),
        'haendelser',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='haendelse'),'[]'::jsonb),
        'stories',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='story'),'[]'::jsonb),
        'relationer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='relation'),'[]'::jsonb),
        'forslag',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='suggestion'),'[]'::jsonb),
        -- Antal slettede historik-events om familiens indhold (medlemskaber er ikke indhold og tælles ikke).
        'historik',coalesce((SELECT n FROM fi_historik WHERE k=k.id),0)) AS j
      FROM fi k WHERE EXISTS (SELECT 1 FROM fi_slettes WHERE k=k.id) OR EXISTS (SELECT 1 FROM fi_historik WHERE k=k.id)) x),
      '[]'::jsonb),
    'medier_skjules',coalesce((SELECT jsonb_agg((pk->>'id')::bigint ORDER BY (pk->>'id')::bigint) FROM plan
      WHERE tabel='media' AND handling='skjul'),'[]'::jsonb),
    'samme_som_komponent',coalesce((SELECT jsonb_agg(pid ORDER BY pid) FROM public._samme_som_gruppe(p_person_id)),'[]'::jsonb),
    'forældes',jsonb_build_object('narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_narratives),'[]'::jsonb),
      'bindinger',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_bindings),'[]'::jsonb)),
    'storage',coalesce((SELECT jsonb_agg(jsonb_build_object('bucket',bucket,'sti',sti)
      ORDER BY bucket COLLATE "C",sti COLLATE "C") FROM storage),'[]'::jsonb),
    'blokeringer',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM (SELECT DISTINCT j FROM blockers) b),'[]'::jsonb),
    'advarsler',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM warnings),'[]'::jsonb),
    'til_kontrol',coalesce((SELECT jsonb_agg(to_jsonb(k) ORDER BY k.sted COLLATE "C",k.tabel COLLATE "C",k.pk::text COLLATE "C")
      FROM private.person_purge_kontrol(p_person_id,v_plan) k),'[]'::jsonb),
    'levende_bruger',EXISTS(SELECT 1 FROM public.profiles WHERE reventlow_person_id=p_person_id)) INTO v_result;
  RETURN v_result||jsonb_build_object('sha256',encode(extensions.digest(convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
END
$function$;

-- private.person_purge_tilladt(text,jsonb)
CREATE OR REPLACE FUNCTION private.person_purge_tilladt(p_tabel text, p_old jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  m private.person_purge_manifest%ROWTYPE;
  v_pk jsonb;
  v_n int;
  v_ok boolean;
BEGIN
  -- Standard-afvisning omfatter ALLE bogtabeller, også når ejeren har manifesteret dem ved en fejl.
  IF NOT EXISTS (SELECT 1 FROM private.person_purge_tilladte_tabeller() t WHERE t.tabel=p_tabel) THEN
    RETURN false;
  END IF;
  v_pk:=CASE p_tabel
    WHEN 'private.legacy_placement_disposition' THEN
      jsonb_build_object('person_id',p_old->'person_id','source_id',p_old->'source_id','version',p_old->'version')
    WHEN 'private.identity_control_parent_event' THEN jsonb_build_object('card_id',p_old->'card_id','seq',p_old->'seq')
    WHEN 'private.relation_reopen' THEN jsonb_build_object('to_interpretation_id',p_old->'to_interpretation_id')
    ELSE jsonb_build_object('id',p_old->'id') END;
  SELECT * INTO m FROM private.person_purge_manifest
    WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid() AND tabel=p_tabel AND pk=v_pk;
  IF NOT FOUND THEN RETURN false; END IF;

  CASE p_tabel
    WHEN 'private.source_persona_identity_event' THEN
      IF m.grund IN ('egen','andres_ref') THEN
        RETURN coalesce((p_old->>'canonical_person_id')::bigint=m.person_id,false);
      ELSIF m.grund='hel_stroem' THEN
        -- V2-1: kvitteringen er på STATE-rækken. Sammenlign aldrig med max(version) i en DELETE-rækketrigger.
        SELECT q.forrige_version INTO v_n FROM private.person_purge_manifest q
          WHERE q.xid=m.xid AND q.backend_pid=m.backend_pid AND q.person_id=m.person_id
            AND q.tabel='private.source_persona_identity' AND q.grund='hel_stroem'
            AND q.pk=jsonb_build_object('source_persona_id',p_old->'source_persona_id');
        RETURN v_n IS NOT NULL AND (p_old->>'version')::int<=v_n
          AND EXISTS (SELECT 1 FROM private.source_persona_identity i
            WHERE i.source_persona_id=(p_old->>'source_persona_id')::uuid
              AND i.decision_status='accepted' AND i.canonical_person_id=m.person_id)
          AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e
            WHERE e.source_persona_id=(p_old->>'source_persona_id')::uuid AND e.version>v_n);
      END IF;
    WHEN 'private.source_persona_identity_candidate' THEN
      RETURN m.grund='egen' AND coalesce((p_old->>'candidate_person_id')::bigint=m.person_id,false);
    WHEN 'private.legacy_placement_disposition', 'private.reimport_name_completion_result' THEN
      RETURN m.grund='egen' AND coalesce((p_old->>'person_id')::bigint=m.person_id,false);
    WHEN 'private.reimport_event' THEN
      RETURN m.grund='egen' AND coalesce((p_old->>'canonical_person_id')::bigint=m.person_id,false);
    WHEN 'private.reimport_case_event' THEN
      RETURN m.grund='egen' AND coalesce(p_old->>'action'='record_assign'
        AND p_old->'payload'->>'target_person_id'=m.person_id::text,false);
    WHEN 'private.identity_control_parent_card' THEN
      RETURN m.grund='egen' AND coalesce((p_old->>'counterpart_person_id')::bigint=m.person_id,false);
    WHEN 'private.identity_control_parent_event' THEN
      RETURN m.grund='afledt' AND EXISTS (SELECT 1 FROM private.person_purge_manifest q
        WHERE q.xid=m.xid AND q.backend_pid=m.backend_pid AND q.person_id=m.person_id
          AND q.tabel='private.identity_control_parent_card' AND q.grund='egen'
          AND q.pk=jsonb_build_object('id',p_old->'card_id'));
    WHEN 'private.relation_reopen' THEN
      RETURN m.grund='afledt' AND EXISTS (SELECT 1 FROM private.person_purge_manifest q
        WHERE q.xid=m.xid AND q.backend_pid=m.backend_pid AND q.person_id=m.person_id
          AND q.tabel='private.interpretation_promotion' AND q.grund='egen'
          AND q.pk=jsonb_build_object('id',p_old->'superseded_promotion_id'));
    WHEN 'private.text_revision_reconciliation' THEN
      RETURN m.grund='afledt' AND EXISTS (SELECT 1 FROM private.person_purge_manifest q
        WHERE q.xid=m.xid AND q.backend_pid=m.backend_pid AND q.person_id=m.person_id AND q.grund='egen'
          AND ((q.tabel='private.interpretation_promotion' AND q.pk IN (
            jsonb_build_object('id',p_old->'old_promotion_id'),jsonb_build_object('id',p_old->'new_promotion_id')))
          OR (q.tabel='private.reimport_event' AND EXISTS (SELECT 1 FROM private.reimport_event e
            WHERE q.pk=jsonb_build_object('id',e.id) AND e.batch_id=(p_old->>'revision_batch_id')::uuid
              AND e.element_id=p_old->>'revision_element_id'))));
    WHEN 'private.narrative_publication_event' THEN
      RETURN EXISTS (SELECT 1 FROM public.narrative n WHERE n.id=(p_old->>'narrative_id')::bigint
        AND ((m.grund='egen' AND n.subjekt_type='person' AND n.subjekt_id=m.person_id)
          OR (m.grund='familie' AND n.subjekt_type='family'
            AND n.subjekt_id IN (SELECT id FROM private.person_purge_fam_del(m.person_id)) AND EXISTS (
            SELECT 1 FROM private.person_purge_manifest q WHERE q.xid=m.xid AND q.backend_pid=m.backend_pid
              AND q.person_id=m.person_id AND q.tabel='family' AND q.grund='familie'
              AND q.pk=jsonb_build_object('id',n.subjekt_id)))
          -- Review 37 P1+P2: en BEVARET familie i Fam_ind, uafhængigt beregnet fra levende medlemskab og offentlighed.
          -- Fam_del kræver fortsat family-beviset ovenfor.
          OR (m.grund='familie' AND n.subjekt_type='family'
            AND n.subjekt_id IN (SELECT id FROM private.person_purge_familieindhold(m.person_id))
            AND n.subjekt_id NOT IN (SELECT id FROM private.person_purge_fam_del(m.person_id)))));
    WHEN 'private.interpretation_promotion' THEN
      IF m.grund<>'egen' THEN RETURN false; END IF;
      -- Uafhængigt ejerskab fra levende mål, aldrig fra person_purge_plan eller et mål i manifestet.
      -- Q5: hele R_fam (også overlap med R) kræver principal-persona i X. Bevarede familier er Q6-bindinger.
      WITH fam AS (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=m.person_id),
      fam_del AS (SELECT id FROM private.person_purge_fam_del(m.person_id)),
      famc AS (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(m.person_id)),
      rk AS (SELECT id FROM public.relation WHERE
        (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
        OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
      f AS (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=m.person_id),
      ff AS (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
      r AS (SELECT id FROM public.relation WHERE
        (subjekt_type='person' AND subjekt_id=m.person_id) OR (objekt_type='person' AND objekt_id=m.person_id)
        OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
      rf AS (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM rk) AND (
        (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
        OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
      n AS (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=m.person_id)
        OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
      a AS (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM f UNION SELECT id FROM ff))
        OR (target_type='relation' AND target_id IN (SELECT id FROM r UNION SELECT id FROM rf))),
      h AS (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
        OR (subjekt_type='person' AND subjekt_id=m.person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)))
      SELECT EXISTS (SELECT 1 FROM private.interpretation i WHERE i.id=(p_old->>'interpretation_id')::uuid
        AND ((p_old->>'target_type'='person' AND (p_old->>'target_id')::bigint=m.person_id
                AND EXISTS (SELECT 1 FROM public.person WHERE id=m.person_id))
          OR (p_old->>'target_type'='family' AND (p_old->>'target_id')::bigint IN (SELECT id FROM fam))
          OR (p_old->>'target_type'='fact' AND (p_old->>'target_id')::bigint IN (SELECT id FROM f UNION SELECT id FROM ff))
          OR (p_old->>'target_type'='relation' AND (p_old->>'target_id')::bigint IN (SELECT id FROM r UNION SELECT id FROM rf))
          OR (p_old->>'target_type'='assertion' AND (p_old->>'target_id')::bigint IN (SELECT id FROM a))
          OR (p_old->>'target_type'='narrative' AND (p_old->>'target_id')::bigint IN (SELECT id FROM n))
          OR (p_old->>'target_type'='haendelse' AND (p_old->>'target_id')::bigint IN (SELECT id FROM h)))
        AND (NOT (p_old->>'target_type'='family'
          OR (p_old->>'target_type'='fact' AND (p_old->>'target_id')::bigint IN (SELECT id FROM ff))
          OR (p_old->>'target_type'='relation' AND (p_old->>'target_id')::bigint IN (SELECT id FROM rf))
          OR (p_old->>'target_type'='assertion' AND (p_old->>'target_id')::bigint IN (SELECT id FROM public.assertion
            WHERE (target_type='fact' AND target_id IN (SELECT id FROM ff))
              OR (target_type='relation' AND target_id IN (SELECT id FROM rf)))))
          OR EXISTS (SELECT 1 FROM private.source_persona_identity x WHERE x.source_persona_id=i.source_persona_id
            AND x.decision_status='accepted' AND x.canonical_person_id=m.person_id)
          -- Relationsfortolkninger har source_persona_id NULL; P's persona står som principal-part (Q6, 8b-runde 2).
          OR EXISTS (SELECT 1 FROM private.interpretation_party_current pc
            JOIN private.source_persona_identity x ON x.source_persona_id=pc.source_persona_id
            WHERE pc.interpretation_key=i.interpretation_key AND pc.party_role='principal'
              AND x.decision_status='accepted' AND x.canonical_person_id=m.person_id))) INTO v_ok;
      RETURN v_ok;
    ELSE RETURN false;
  END CASE;
  RETURN false;
END
$function$;

-- private.person_purge_undtagelser()
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
 RETURNS TABLE(tabel text, kolonne text, begrundelse text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
  SELECT u.tabel, k.kolonne, u.begrundelse
    FROM (VALUES
    -- Hele tabeller (kolonne '*'): kun bogens lag og rene opslagstabeller uden P-sti.
    -- Bogens lag (Global Constraints; slettes aldrig). P's spor her er bogtekst og bevares; de steder, der læser dem
    -- (S46, S50, S58, NY-C), står i inventaret.
    ('private.source_record', ARRAY['*'], 'bogens lag'),
    ('private.source_record_occurrence', ARRAY['*'], 'bogens lag'),
    ('private.source_record_anchor_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement_decision', ARRAY['*'], 'bogens lag (underordnet source_record); evidence er S58'),
    ('private.source_record_revision_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_observation', ARRAY['*'], 'bogens lag'),
    ('private.source_observation_text', ARRAY['*'], 'bogens lag (underordnet source_observation)'),
    ('private.source_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_rendition', ARRAY['*'], 'bogens lag'),
    ('private.extraction_run', ARRAY['*'], 'bogens lag'),
    ('private.source_persona', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement_decision', ARRAY['*'], 'bogens lag; evidence er S58'),
    ('private.interpretation', ARRAY['*'], 'bogens lag; value/decision_evidence er S58'),
    ('private.interpretation_observation', ARRAY['*'], 'bogens lag'),
    ('private.interpretation_party', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_run', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_sample', ARRAY['*'], 'bogens lag; mapping/expected er S46'),
    ('private.identity_control_event', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_exclusion', ARRAY['*'], 'bogens lag; source_persona_id er NY-C'),
    ('private.reimport_writer_profile', ARRAY['*'], 'bogens lag (skriverprofil)'),
    ('private.narrative_record_cutover_receipt', ARRAY['*'], 'bogens lag; result er S50'),
    ('private.clause_disposition', ARRAY['*'], 'bogens lag (slettegraf §3.2: vocab/clause_disposition, schema l. 1125-1135)'),
    -- Opslagstabeller uden P-sti (slettegraf §2.3 »øvrige«).
    ('source', ARRAY['*'], 'opslag: kilder/udgaver; ingen P-sti (slettegraf §2.3)'),
    ('place', ARRAY['*'], 'opslag: steder; ingen P-sti (slettegraf §2.3)'),
    ('estate', ARRAY['*'], 'opslag: ejendomme; ingen P-sti (slettegraf §2.3)'),
    ('organisation', ARRAY['*'], 'opslag: organisationer; ingen P-sti (slettegraf §2.3)'),
    ('lineage', ARRAY['*'], 'opslag: linjer; ingen P-sti (slettegraf §2.3)'),
    ('slaegt', ARRAY['*'], 'opslag: slægter; ingen P-sti (slettegraf §2.3)'),
    ('vocab', ARRAY['*'], 'opslag: kontrolleret vokabular (slettegraf §2.3)'),
    ('private.vocab', ARRAY['*'], 'opslag: kontrolleret vokabular for bogens lag (slettegraf §2.3, §3.2)'),

    -- Kolonne for kolonne. Faste begrundelser: egen nøgle · FK/reference til en ikke-person-tabel · kontrolleret
    -- værdi/status · hash/tælling · aktør (redaktør/bruger; brugerkonti er uden for scope, R15) · mål/teknik ·
    -- beskriver kun rækkens egen person/genstand (findes via inventarkolonnen og følger dens sted).
    -- public
    ('assertion', ARRAY['id'], 'egen nøgle; P''s påstande findes via target (S15)'),
    ('assertion', ARRAY['date_qualifier','date_certainty','calendar'], 'kontrolleret værdi'),
    ('bookmark', ARRAY['id'], 'egen nøgle'),
    ('bookmark', ARRAY['user_id'], 'aktør: brugerkonto (auth.users), uden for scope (R15)'),
    ('change_event', ARRAY['id','seq'], 'egen nøgle/rækkefølge'),
    ('change_event', ARRAY['change_set_id'], 'reference til change_set; sættet afgøres af S52-S55 (§2.4)'),
    ('change_event', ARRAY['op'], 'kontrolleret værdi'),
    ('change_set', ARRAY['id'], 'egen nøgle'),
    ('change_set', ARRAY['actor_id','actor_navn','actor_rolle'], 'aktør: redaktør, uden for scope (R15)'),
    ('change_set', ARRAY['operation','subjekt_synlighed'], 'kontrolleret værdi'),
    ('citation', ARRAY['id'], 'egen nøgle'),
    ('citation', ARRAY['source_id'], 'reference til opslag (source)'),
    ('citation', ARRAY['side','citat_dato'], 'kildens side/rå dato; beskriver kun citatet, intet person-id'),
    ('citation', ARRAY['kvalitet'], 'kontrolleret værdi'),
    ('coat_of_arms', ARRAY['id'], 'egen nøgle'),
    ('coat_of_arms', ARRAY['blasonering','note'], 'opslag: våbnets egen beskrivelse; ingen P-sti (våben er en entitet som place/estate, §2.3); ikke i §4.1''s scanliste'),
    ('conclusion', ARRAY['id'], 'egen nøgle'),
    ('conclusion', ARRAY['status'], 'kontrolleret værdi'),
    ('conclusion', ARRAY['blaastemplet_af'], 'proveniens (udgave eller ''Redaktør''), intet person-id'),
    ('entity_description', ARRAY['id','version'], 'egen nøgle/version'),
    ('entity_description', ARRAY['kind','language_code','status'], 'kontrolleret værdi'),
    ('entity_description', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('fact', ARRAY['id'], 'egen nøgle; P''s fakta findes via subjekt (S13)'),
    ('fact', ARRAY['faktatype'], 'kontrolleret værdi (vocab)'),
    ('fact', ARRAY['sted_id'], 'reference til opslag (place)'),
    ('fact_stedform', ARRAY['navneform_id'], 'steddata: reference til opslag (place_navneform)'),
    ('family', ARRAY['type'], 'kontrolleret værdi'),
    ('family_member', ARRAY['rolle','ordinal','konfidens'], 'beskriver kun rækkens eget medlemskab (S3)'),
    ('feed_pin', ARRAY['id'], 'egen nøgle'),
    ('feed_pin', ARRAY['handling'], 'kontrolleret værdi'),
    ('feed_pin', ARRAY['oprettet_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('haendelse', ARRAY['id'], 'egen nøgle'),
    ('haendelse', ARRAY['noegle','span_start','span_laengde'], 'position i rækkens eget narrativ (S25)'),
    ('haendelse', ARRAY['kategori','date_qualifier','feed_status'], 'kontrolleret værdi'),
    ('haendelse', ARRAY['date_raw'], 'rå dato fra rækkens egen klausul; intet person-id'),
    ('haendelse', ARRAY['pass_version'], 'udtræksversion (teknik)'),
    ('historical_event', ARRAY['id'], 'egen nøgle'),
    ('historical_event', ARRAY['navn'], 'opslag: historisk begivenhed; ingen P-sti'),
    ('import_korrektion', ARRAY['id'], 'egen nøgle'),
    ('import_korrektion', ARRAY['felt','status'], 'kontrolleret værdi'),
    ('import_korrektion', ARRAY['input_fingerprint'], 'hash'),
    ('import_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('lineage_scheme', ARRAY['id'], 'egen nøgle'),
    ('lineage_scheme', ARRAY['slaegt_id','source_id'], 'reference til opslag (slaegt/source)'),
    ('lineage_scheme', ARRAY['kind','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry', ARRAY['id','sort_order'], 'egen nøgle/rækkefølge'),
    ('lineage_scheme_entry', ARRAY['scheme_id','slaegt_id'], 'reference til opslag (lineage_scheme/slaegt)'),
    ('lineage_scheme_entry', ARRAY['code','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry_lineage', ARRAY['entry_id','lineage_id','slaegt_id'], 'reference til opslag (linjeskema/lineage/slaegt)'),
    ('lineage_scheme_entry_lineage', ARRAY['relation_kind'], 'kontrolleret værdi'),
    ('media', ARRAY['slags','upload_status','rettigheder_status','mime_type'], 'kontrolleret værdi'),
    ('media', ARRAY['bucket'], 'lagerspand (teknik); stien er S37'),
    ('media', ARRAY['datering'], 'mediets rå dato; intet person-id'),
    ('media', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('media', ARRAY['sha256'], 'hash'),
    ('media_variant', ARRAY['id'], 'egen nøgle'),
    ('media_variant', ARRAY['tier','mime_type'], 'kontrolleret værdi'),
    ('media_variant', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('narrative', ARRAY['id'], 'egen nøgle; P''s narrativer findes via subjekt (S21)'),
    ('narrative', ARRAY['source_id'], 'reference til opslag (source)'),
    ('narrative', ARRAY['side'], 'kildens side'),
    ('note', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['grund'], 'kontrolleret værdi (bogen_har_ret, linjeskift-v1)'),
    ('paastand_korrektion', ARRAY['interpretation_id'], 'reference til bogens lag (interpretation)'),
    ('paastand_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('person_external_id', ARRAY['linje','nr','slaegtled_lokal','slaegtled_gennem','kuld'], 'beskriver kun rækkens egen person (S2)'),
    ('person_lineage_membership', ARRAY['lineage_id'], 'reference til opslag (lineage)'),
    ('person_lineage_membership', ARRAY['role'], 'kontrolleret værdi'),
    ('person_lineage_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S8)'),
    ('place_navneform', ARRAY['id','place_id','navneform','detalje','oprindelse','opslag','detalje_redaktion'], 'steddata, intet person-id: stedets skrivemåder og præciseringer; ingen P-sti'),
    ('person_slaegt_membership', ARRAY['slaegt_id'], 'reference til opslag (slaegt)'),
    ('person_slaegt_membership', ARRAY['membership_kind'], 'kontrolleret værdi'),
    ('person_slaegt_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S7)'),
    ('profiles', ARRAY['id','rolle','email','navn'], 'brugerkonto, uden for scope (R15; spec §3)'),
    ('relation', ARRAY['id'], 'egen nøgle; P''s relationer findes via enderne (S14/S19)'),
    ('relation', ARRAY['rolle','erhvervelsesmaade','period_type','konfidens','ejerperiode_type'], 'kontrolleret værdi'),
    ('relation', ARRAY['periode_raw'], 'rå periodetekst for rækkens egen relation; intet person-id'),
    ('relation', ARRAY['kvalifikator'], 'rollekvalifikation (fx primaer, bbox); intet person-id'),
    ('repository', ARRAY['id'], 'egen nøgle'),
    ('repository', ARRAY['navn','adresse'], 'opslag: arkiv; ingen P-sti'),
    ('slaegtsnavn_karantaene', ARRAY['n_distinct'], 'tælling'),
    ('story', ARRAY['id'], 'egen nøgle'),
    ('story', ARRAY['historical_event_id'], 'reference til opslag (historical_event)'),
    ('story', ARRAY['date_qualifier','status','oprindelse'], 'kontrolleret værdi'),
    ('story', ARRAY['date_raw'], 'rå dato for rækkens egen historie; intet person-id'),
    ('story', ARRAY['llm_model','llm_promptversion'], 'teknik'),
    ('story', ARRAY['skabt_af','godkendt_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('story_kilde', ARRAY['id'], 'egen nøgle'),
    ('story_kilde', ARRAY['source_id'], 'reference til opslag (source)'),
    ('story_kilde', ARRAY['side'], 'kildens side'),
    ('suggestion', ARRAY['id'], 'egen nøgle'),
    ('suggestion', ARRAY['status','art','felt'], 'kontrolleret værdi'),
    ('suggestion', ARRAY['forslagsstiller'], 'aktør: bruger, uden for scope (R15)'),
    ('suggestion', ARRAY['kilde_source_id'], 'reference til opslag (source)'),
    ('version_pk_registry', ARRAY['tabel','pk_cols','skip_cols'], 'metadata om versionerede tabeller; ingen rækkedata'),
    -- private
    ('private.person_purge_udbakke', ARRAY['bucket','sti'],
      'indholdsadresseret Storage-udbakke; ingen personreference eller klientadgang (Task 8a)'),
    ('private.person_purge_manifest', ARRAY['xid','backend_pid','person_id','tabel','pk','grund','forrige_version'],
      'internt transaktionsmanifest; tømmes af sletningen, ingen klientadgang (Task 5)'),
    ('private.entity_description_source', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.feed_cursor_noegle', ARRAY['noegle'], 'teknik: feedets krypteringsnøgle til bladremærker (review 37 Y3); ingen P-sti'),
    ('private.identity_control_parent_card', ARRAY['id','interpretation_key','interpretation_version'], 'egen nøgle/fortolkningsnøgle'),
    ('private.identity_control_parent_card', ARRAY['control_run_id','counterpart_persona_id'], 'reference til bogens lag'),
    ('private.identity_control_parent_event', ARRAY['seq','line'], 'egen rækkefølge/arklinje'),
    ('private.identity_control_parent_event', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.identity_control_parent_event', ARRAY['sheet_sha256','rows_sha256'], 'hash'),
    ('private.identity_control_parent_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.identity_mutation_generation', ARRAY['generation','guard_backend_pid'], 'teknik: generationstæller og backend'),
    ('private.identity_relation_update_prelock', ARRAY['backend_pid'], 'teknik: backend (transient, S51)'),
    ('private.interpretation_predicate', ARRAY['predicate','interpretation_kind','category','value_kind','status','introduced_in'], 'opslag: prædikatkatalog; ingen P-sti'),
    ('private.interpretation_promotion', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion', ARRAY['rule_key','rule_version','batch_id'], 'reference til regelkatalog/batch'),
    ('private.interpretation_promotion', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_batch', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion_batch', ARRAY['rule_profile_hash','preview_hash','items_sha256'], 'hash'),
    ('private.interpretation_promotion_batch', ARRAY['requested_count'], 'tælling'),
    ('private.interpretation_promotion_batch', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_rule', ARRAY['rule_key','rule_version','predicate','interpretation_kind','target_type','expected_fact_type','value_kind','status','rule_mode'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.interpretation_promotion_rule_line', ARRAY['rule_key','predicate'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.legacy_placement_disposition', ARRAY['source_id','placement_id'], 'reference til opslag/bogens lag'),
    ('private.legacy_placement_disposition', ARRAY['version'], 'egen version'),
    ('private.legacy_placement_disposition', ARRAY['disposition'], 'kontrolleret værdi'),
    ('private.legacy_placement_disposition', ARRAY['legacy_sha256'], 'hash'),
    ('private.legacy_placement_disposition', ARRAY['decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.marriage_ordinal_correction', ARRAY['id','interpretation_key'], 'egen nøgle/fortolkningsnøgle'),
    ('private.marriage_ordinal_correction', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.marriage_ordinal_correction', ARRAY['party_version_from','party_version_to','ordinal_from','ordinal_to'], 'versions- og ordenstal'),
    ('private.marriage_ordinal_correction', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_legacy_publication', ARRAY['legacy_publication_ref'], 'egen nøgle'),
    ('private.narrative_legacy_publication', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.narrative_legacy_publication', ARRAY['baseline_sha256'], 'hash'),
    ('private.narrative_legacy_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['id','stream_ref','stream_version'], 'egen nøgle/strøm'),
    ('private.narrative_publication_event', ARRAY['binding_id','legacy_publication_ref','reversed_event_id','source_record_id','source_id'], 'reference til publiceringstilstand/bogens lag/opslag; P''s rækker findes via narrative_id (S23)'),
    ('private.narrative_publication_event', ARRAY['event_type'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['before_state_sha256','after_state_sha256'], 'hash'),
    ('private.narrative_publication_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_record_contract', ARRAY['version'], 'kontraktversion (teknik)'),
    ('private.narrative_record_publication', ARRAY['id','record_ref'], 'egen nøgle/reference'),
    ('private.narrative_record_publication', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.narrative_record_publication', ARRAY['record_label','citation_label'], 'bogens etiketter for posten; intet person-id'),
    ('private.narrative_record_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_authorization', ARRAY['operation','status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_authorization', ARRAY['database_identity'], 'teknik: databaseidentitet'),
    ('private.reimport_authorization', ARRAY['source_id','profile_id'], 'reference til opslag/skriverprofil'),
    ('private.reimport_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_batch', ARRAY['authorization_id','source_id','profile_id'], 'reference til autorisation/opslag/skriverprofil'),
    ('private.reimport_batch', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_batch', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    -- 7b L0: importenheden. Importen er en kørsel (kilde + skriverprofiler + vindue), ikke en persons data; den
    -- peger aldrig på en person (decisions 2026-12-02 pkt. 8).
    ('private.creation_import', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import', ARRAY['import_key'], 'egen nøgle (importens navn); intet person-id'),
    ('private.creation_import', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.creation_import', ARRAY['profiles'], 'skriverprofiler (profil-id + hash); intet person-id'),
    ('private.creation_import', ARRAY['profiles_sha256'], 'hash'),
    ('private.creation_import', ARRAY['status'], 'kontrolleret værdi'),
    ('private.creation_import', ARRAY['vindue_lukket_grund'], 'teknik: redaktørens grund til at lukke vinduet; beskriver importen, intet person-id'),
    ('private.creation_import', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_batch', ARRAY['batch_id'], 'egen nøgle/reference til reimport_batch (teknik)'),
    ('private.creation_import_batch', ARRAY['import_id'], 'reference til creation_import (teknik)'),
    -- Skrivelisten (designvalg 8, decisions 2026-12-02 pkt. 8): undtagelse med begrundelse, ikke på inventaret.
    ('private.creation_import_write', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import_write', ARRAY['import_id','batch_id'], 'reference til creation_import/reimport_batch (teknik)'),
    ('private.creation_import_write', ARRAY['element_id'], 'teknik: afgørelsespakkens element-nøgle; intet person-id'),
    ('private.creation_import_write', ARRAY['seq'], 'egen rækkefølge'),
    ('private.creation_import_write', ARRAY['tabel','op','klasse'], 'kontrolleret værdi'),
    ('private.creation_import_write', ARRAY['after_sha256'], 'hash'),
    ('private.creation_import_write', ARRAY['pk','kolonner','foer','efter'],
      'skrivelisten (designvalg 8): primærnøgler (herunder person-id''er), navne på ændrede kolonner og før/efter-værdier kun for skeletprojektioner (slaegt.status); ingen navne eller tekst; purge af en importperson gør rækkerne stale, og L1b''s fortrydelse stopper med manuel disposition (spec §6.2 pkt. 2)'),
    ('private.reimport_case_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_case_authorization', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_authorization', ARRAY['manifest_sha256','preview_sha256','approval_sha256','decisions_sha256','state_sha256','text_bundle_sha256'], 'hash'),
    ('private.reimport_case_authorization', ARRAY['database_name','system_identifier'], 'teknik: databaseidentitet'),
    ('private.reimport_case_authorization', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.reimport_case_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_batch', ARRAY['authorization_id','reversal_batch_id','source_id'], 'reference til autorisation/batch/opslag'),
    ('private.reimport_case_batch', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_batch', ARRAY['manifest_sha256','preview_sha256'], 'hash'),
    ('private.reimport_case_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_event', ARRAY['batch_id','source_id'], 'reference til batch/opslag'),
    ('private.reimport_case_event', ARRAY['phase','payload_schema_version'], 'kontrolleret værdi'),
    ('private.reimport_case_event', ARRAY['element_id'], 'elementnøgle afledt af bogens record-nøgle; intet person-id'),
    ('private.reimport_case_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_event', ARRAY['batch_id'], 'reference til batch'),
    ('private.reimport_event', ARRAY['operation'], 'kontrolleret værdi'),
    ('private.reimport_event', ARRAY['element_id','source_record_key'], 'elementnøgle/record-nøgle fra bogens lag; intet person-id'),
    ('private.reimport_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_name_completion_result', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_name_completion_result', ARRAY['batch_id','source_batch_id'], 'reference til batch'),
    ('private.reimport_name_completion_result', ARRAY['element_id'], 'elementnøgle fra bogens lag; intet person-id'),
    ('private.reimport_name_completion_result', ARRAY['source_record_id','source_persona_id'], 'reference til bogens lag'),
    ('private.reimport_name_completion_result', ARRAY['payload_sha256','result_sha256'], 'hash'),
    ('private.relation_classification_event', ARRAY['interpretation_key','seq','interpretation_version'], 'fortolkningsnøgle/rækkefølge'),
    ('private.relation_classification_event', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.relation_classification_event', ARRAY['classification'], 'kontrolleret værdi'),
    ('private.relation_classification_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.relation_reopen', ARRAY['interpretation_key'], 'fortolkningsnøgle'),
    ('private.relation_reopen', ARRAY['to_interpretation_id','from_interpretation_id','spouse_source_persona_id'], 'reference til bogens lag'),
    ('private.relation_reopen', ARRAY['spouse_identity_version'], 'versionstal'),
    ('private.relation_reopen', ARRAY['reopened_by','reopened_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_candidate', ARRAY['id'], 'egen nøgle (kandidat-uuid; S46 refererer den)'),
    ('private.source_persona_identity_candidate', ARRAY['run_id','source_persona_id'], 'reference til kandidatkørsel/bogens lag'),
    ('private.source_persona_identity_candidate', ARRAY['rank','tier'], 'rang/kontrolleret værdi'),
    ('private.source_persona_identity_candidate_run', ARRAY['id','run_seq'], 'egen nøgle'),
    ('private.source_persona_identity_candidate_run', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.source_persona_identity_candidate_run', ARRAY['generator_version'], 'teknik'),
    ('private.source_persona_identity_candidate_run', ARRAY['config'], 'generatorindstillinger (fx topK); kildeniveau, intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['input_spec'], 'input-spec (mode, persona-uuid''er fra bogens lag; identity_candidate_input); intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['config_sha256','input_sha256','candidates_sha256'], 'hash (bliver forældet, M2; slettegraf §3.5)'),
    ('private.source_persona_identity_candidate_run', ARRAY['persona_count','candidate_count'], 'tælling'),
    ('private.source_persona_identity_candidate_run', ARRAY['created_by','created_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_event', ARRAY['id'], 'egen nøgle (indholdsafledt af persona og version, Q7)'),
    ('private.source_persona_identity_event', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity_event', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.text_revision_reconciliation', ARRAY['id'], 'egen nøgle'),
    ('private.text_revision_reconciliation', ARRAY['old_interpretation_key','new_interpretation_key'], 'fortolkningsnøgle'),
    ('private.text_revision_reconciliation', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.text_revision_reconciliation', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)')
    ) u(tabel, kolonner, begrundelse)
    CROSS JOIN LATERAL unnest(u.kolonner) AS k(kolonne)
$function$;

-- private.reject_evidence_mutation()
CREATE OR REPLACE FUNCTION private.reject_evidence_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
BEGIN
  -- Statement-triggere har intet OLD. Løftet gælder kun DELETE på en privat række.
  IF TG_OP='DELETE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private' THEN
    IF private.person_purge_tilladt(
      CASE TG_TABLE_SCHEMA WHEN 'public' THEN TG_TABLE_NAME ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END,
      to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'EVIDENCE_APPEND_ONLY: %.% kan ikke %',TG_TABLE_SCHEMA,TG_TABLE_NAME,TG_OP;
END $function$;

-- private.reject_narrative_publication_event_mutation()
CREATE OR REPLACE FUNCTION private.reject_narrative_publication_event_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
BEGIN
  -- Statement-triggere har intet OLD. Løftet gælder kun DELETE på en privat række.
  IF TG_OP='DELETE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private' THEN
    IF private.person_purge_tilladt(
      CASE TG_TABLE_SCHEMA WHEN 'public' THEN TG_TABLE_NAME ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END,
      to_jsonb(OLD)) THEN
      RETURN OLD;
    END IF;
  END IF;
  RAISE EXCEPTION 'NARRATIVE_PUBLICATION_EVENT_APPEND_ONLY';
END
$function$;

-- private.relation_binding_state(uuid)
CREATE OR REPLACE FUNCTION private.relation_binding_state(p_interpretation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_i private.interpretation%ROWTYPE; v_role text; v_parties jsonb;
  v_a bigint; v_b bigint; v_fams bigint[]; v_rows jsonb; v_book integer; v_famord integer; v_rule jsonb; v_rivals uuid[]; v_nb bigint;
BEGIN
  SELECT * INTO v_i FROM private.interpretation WHERE id=p_interpretation_id;
  -- Trin 5b 2b-iii (spec §7): børneflokken bindes til familien; reglen genberegnes mod familien, som den ser ud nu.
  IF FOUND AND v_i.predicate='relation.child' THEN
    IF v_i.decision_evidence->>'method' IS DISTINCT FROM 'relation-child-v1' THEN RETURN NULL; END IF;
    v_rule:=private.relation_child_rule(v_i.id);
    IF v_rule IS NULL OR NOT coalesce((v_rule->>'ok')::boolean,false)
       OR (v_rule->>'family_id')::bigint IS DISTINCT FROM (v_i.decision_evidence->>'family_id')::bigint THEN
      RETURN NULL;
    END IF;
    SELECT jsonb_agg(jsonb_build_object('party_role',pc.party_role,'version',pc.version,
             'source_persona_id',pc.source_persona_id::text,'identity_version',i.version,
             'decision_status',i.decision_status,'canonical_person_id',i.canonical_person_id))
      INTO v_parties
      FROM private.interpretation_party_current pc
      LEFT JOIN private.source_persona_identity i ON i.source_persona_id=pc.source_persona_id
     WHERE pc.interpretation_key=v_i.interpretation_key AND pc.party_role='principal';
    SELECT jsonb_agg(jsonb_build_array(fm.person_id,fm.rolle,fm.ordinal,fm.konfidens) ORDER BY fm.person_id,fm.rolle COLLATE "C")
      INTO v_rows
      FROM public.family_member fm
     WHERE fm.family_id=(v_rule->>'family_id')::bigint
       AND ((fm.person_id=(v_rule->>'principal_person_id')::bigint AND fm.rolle='partner') OR fm.rolle='barn');
    RETURN jsonb_build_object('contract','relation-binding-state-v1',
      'interpretation',jsonb_build_object('interpretation_id',v_i.id::text,'interpretation_key',v_i.interpretation_key::text,
        'version',v_i.version,'status',v_i.status,'predicate',v_i.predicate,'source_id',v_i.source_id),
      'parties',v_parties,
      'family',jsonb_build_object('family_id',(v_rule->>'family_id')::bigint,'rows',v_rows),
      'counterpart_person_id',(v_rule->>'principal_person_id')::bigint,
      'children',jsonb_build_object('count',v_rule#>'{ref,count}','section',v_rule#>'{ref,section}',
        'nr_from',v_rule#>'{ref,nr_from}','nr_to',v_rule#>'{ref,nr_to}','sex',v_rule#>'{ref,sex}'),
      'flock_digest',v_rule->>'flock_digest');
  END IF;
  IF NOT FOUND OR v_i.predicate NOT IN ('relation.marriage','relation.parent') THEN RETURN NULL; END IF;
  v_role:=CASE v_i.predicate WHEN 'relation.marriage' THEN 'spouse' ELSE 'parent' END;
  SELECT jsonb_agg(jsonb_build_object('party_role',pc.party_role,'version',pc.version,
           'source_persona_id',pc.source_persona_id::text,'identity_version',i.version,
           'decision_status',i.decision_status,'canonical_person_id',i.canonical_person_id)
         ORDER BY pc.party_role COLLATE "C")
    INTO v_parties
    FROM private.interpretation_party_current pc
    LEFT JOIN private.source_persona_identity i ON i.source_persona_id=pc.source_persona_id
   WHERE pc.interpretation_key=v_i.interpretation_key AND pc.party_role IN ('principal',v_role);
  IF coalesce(jsonb_array_length(v_parties),0)<>2
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_parties) x
                 WHERE x->>'decision_status' IS DISTINCT FROM 'accepted' OR x->>'canonical_person_id' IS NULL) THEN
    RETURN NULL;
  END IF;
  SELECT (x->>'canonical_person_id')::bigint INTO v_a FROM jsonb_array_elements(v_parties) x WHERE x->>'party_role'='principal';
  SELECT (x->>'canonical_person_id')::bigint INTO v_b FROM jsonb_array_elements(v_parties) x WHERE x->>'party_role'=v_role;
  IF v_a=v_b THEN RETURN NULL; END IF;
  -- Dubletreglen (decisions 2026-10-25): en uafklaret dublet (ingen eller flere af dubletpladserne i familien) binder
  -- identiteten til den bedst rangerede kandidat, men ægteskabet venter på redaktøren (ny identitetsafgørelse).
  IF v_role='spouse' AND EXISTS (SELECT 1 FROM private.interpretation_party_current pc
       JOIN private.source_persona_identity i ON i.source_persona_id=pc.source_persona_id
      WHERE pc.interpretation_key=v_i.interpretation_key AND pc.party_role='spouse'
        AND i.evidence->>'duplicate_binding'='rank') THEN
    RETURN NULL;
  END IF;
  -- v_nb (#248): ægtefællens accepterede personas, højst 2 — forfilter til vagten nedenfor, i samme udsagn.
  SELECT array_agg(a.family_id ORDER BY a.family_id),
         (SELECT count(*) FROM (SELECT 1 FROM private.source_persona_identity i2
                                 WHERE i2.canonical_person_id=v_b AND i2.decision_status='accepted' LIMIT 2) x)
    INTO v_fams,v_nb
    FROM public.family_member a
    JOIN public.family_member b ON b.family_id=a.family_id AND b.person_id=v_b AND b.rolle='partner'
   WHERE a.person_id=v_a AND a.rolle=CASE v_role WHEN 'spouse' THEN 'partner' ELSE 'barn' END;
  IF coalesce(cardinality(v_fams),0)<>1 THEN RETURN NULL; END IF;
  -- #248 rute A (spec §3.3): en anden ægtefælle i samme post afgjort til samme person er et dobbeltmål (navnefælle);
  -- ægteskabet venter på redaktøren, som maskinvejens FAMILY_CORROBORATION_DOUBLE_TARGET. Funktionen kaldes for hver
  -- kilderække i public_family_sources, så først et billigt opslag i personindekset (næsten altid tomt).
  -- Ægtefællens egen persona er én af personens accepterede; en rival kræver mindst to (v_nb).
  -- Trin 6c-3a (§4.7 pkt. 2): en rival, hvis påstand er afvist eller forældet (superseded), tæller ikke.
  IF v_role='spouse' AND v_nb=2 THEN
    SELECT array_agg(i2.source_persona_id) INTO v_rivals FROM private.source_persona_identity i2
     WHERE i2.canonical_person_id=v_b AND i2.decision_status='accepted'
       AND i2.source_persona_id<>(SELECT (x->>'source_persona_id')::uuid FROM jsonb_array_elements(v_parties) x WHERE x->>'party_role'='spouse');
    -- Basistabeller med seneste version via (nøgle, version)-indekset; de gældende views beregner hele tabellen.
    IF v_rivals IS NOT NULL AND EXISTS (
         SELECT 1 FROM private.source_persona_mention spm
           JOIN private.source_mention sm ON sm.id=spm.mention_id
           JOIN private.source_observation o2 ON o2.id=sm.observation_id
           JOIN private.interpretation_party pp ON pp.source_persona_id=spm.persona_id AND pp.party_role='spouse'
           CROSS JOIN LATERAL (SELECT q.predicate,q.status FROM private.interpretation q
                                WHERE q.interpretation_key=pp.interpretation_key ORDER BY q.version DESC LIMIT 1) ic2
          WHERE spm.persona_id=ANY(v_rivals) AND spm.mention_role='spouse'
            AND NOT EXISTS (SELECT 1 FROM private.interpretation_party n WHERE n.interpretation_key=pp.interpretation_key
                              AND n.party_role='spouse' AND n.version>pp.version)
            AND ic2.predicate='relation.marriage' AND ic2.status NOT IN ('rejected','superseded')
            AND o2.occurrence_id=(SELECT o.occurrence_id FROM private.interpretation_observation io
                                    JOIN private.source_observation o ON o.id=io.observation_id
                                   WHERE io.interpretation_id=v_i.id AND io.evidence_role='supporting' AND io.ordinal=1)) THEN
      RETURN NULL;
    END IF;
  END IF;
  SELECT jsonb_agg(jsonb_build_array(fm.person_id,fm.rolle,fm.ordinal,fm.konfidens) ORDER BY fm.person_id,fm.rolle COLLATE "C")
    INTO v_rows
    FROM public.family_member fm
   WHERE fm.family_id=v_fams[1]
     AND ((fm.person_id=v_a AND fm.rolle=CASE v_role WHEN 'spouse' THEN 'partner' ELSE 'barn' END)
       OR (fm.person_id=v_b AND fm.rolle='partner'));
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_rows) x WHERE x->>3='omstridt') THEN RETURN NULL; END IF;
  IF v_role='spouse' THEN
    SELECT pc.marriage_ordinal INTO v_book FROM private.interpretation_party_current pc
     WHERE pc.interpretation_key=v_i.interpretation_key AND pc.party_role='spouse';
    SELECT fm.ordinal INTO v_famord FROM public.family_member fm
     WHERE fm.family_id=v_fams[1] AND fm.person_id=v_a AND fm.rolle='partner';
  END IF;
  RETURN jsonb_build_object('contract','relation-binding-state-v1',
    'interpretation',jsonb_build_object('interpretation_id',v_i.id::text,'interpretation_key',v_i.interpretation_key::text,
      'version',v_i.version,'status',v_i.status,'predicate',v_i.predicate,'source_id',v_i.source_id),
    'parties',v_parties,
    'family',jsonb_build_object('family_id',v_fams[1],'rows',v_rows),'counterpart_person_id',v_b,
    'book_ordinal',v_book,'family_ordinal',v_famord);
END $function$;

-- private.validate_reimport_authorization_payload(jsonb,jsonb)
CREATE OR REPLACE FUNCTION private.validate_reimport_authorization_payload(p_expected_counts jsonb, p_authorized_elements jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_person_creates bigint; v_source_evidence bigint; v_legacy_migrations bigint; v_clause_evidence bigint; v_interpretation_proposals bigint; v_clause_revisions bigint; v_relation_personas bigint; v_relation_person_creates bigint; v_relation_dispositions bigint; v_source_text_revisions bigint; v_publication_personas bigint; v_publication_identities bigint; v_record_personas bigint; v_structure_creates bigint; v_record_persona_creates bigint; v_header_evidences bigint; v_record_placements bigint; v_authorized_count bigint;
BEGIN
  IF jsonb_typeof(p_expected_counts)<>'object' OR jsonb_typeof(p_authorized_elements)<>'object'
     OR jsonb_typeof(p_expected_counts->'person_creates')<>'number'
     OR jsonb_typeof(p_expected_counts->'source_evidence')<>'number'
     OR coalesce(p_expected_counts->>'person_creates','') !~ '^[0-9]+$'
     OR coalesce(p_expected_counts->>'source_evidence','') !~ '^[0-9]+$'
     OR (p_expected_counts ? 'legacy_migrations' AND (jsonb_typeof(p_expected_counts->'legacy_migrations')<>'number' OR coalesce(p_expected_counts->>'legacy_migrations','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'clause_evidence' AND (jsonb_typeof(p_expected_counts->'clause_evidence')<>'number' OR coalesce(p_expected_counts->>'clause_evidence','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'interpretation_proposals' AND (jsonb_typeof(p_expected_counts->'interpretation_proposals')<>'number' OR coalesce(p_expected_counts->>'interpretation_proposals','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'clause_revisions' AND (jsonb_typeof(p_expected_counts->'clause_revisions')<>'number' OR coalesce(p_expected_counts->>'clause_revisions','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'relation_personas' AND (jsonb_typeof(p_expected_counts->'relation_personas')<>'number' OR coalesce(p_expected_counts->>'relation_personas','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'relation_person_creates' AND (jsonb_typeof(p_expected_counts->'relation_person_creates')<>'number' OR coalesce(p_expected_counts->>'relation_person_creates','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'relation_dispositions' AND (jsonb_typeof(p_expected_counts->'relation_dispositions')<>'number' OR coalesce(p_expected_counts->>'relation_dispositions','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'source_text_revision' AND (jsonb_typeof(p_expected_counts->'source_text_revision')<>'number' OR coalesce(p_expected_counts->>'source_text_revision','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'publication_personas' AND (jsonb_typeof(p_expected_counts->'publication_personas')<>'number' OR coalesce(p_expected_counts->>'publication_personas','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'publication_identities' AND (jsonb_typeof(p_expected_counts->'publication_identities')<>'number' OR coalesce(p_expected_counts->>'publication_identities','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'record_personas' AND (jsonb_typeof(p_expected_counts->'record_personas')<>'number' OR coalesce(p_expected_counts->>'record_personas','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'structure_create' AND (jsonb_typeof(p_expected_counts->'structure_create')<>'number' OR coalesce(p_expected_counts->>'structure_create','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'record_persona_create' AND (jsonb_typeof(p_expected_counts->'record_persona_create')<>'number' OR coalesce(p_expected_counts->>'record_persona_create','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'header_evidence' AND (jsonb_typeof(p_expected_counts->'header_evidence')<>'number' OR coalesce(p_expected_counts->>'header_evidence','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'record_placement' AND (jsonb_typeof(p_expected_counts->'record_placement')<>'number' OR coalesce(p_expected_counts->>'record_placement','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(p_expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas','structure_create','record_persona_create','header_evidence','record_placement')) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
  v_person_creates:=(p_expected_counts->>'person_creates')::bigint;
  v_source_evidence:=(p_expected_counts->>'source_evidence')::bigint;
  v_legacy_migrations:=coalesce((p_expected_counts->>'legacy_migrations')::bigint,0);
  v_clause_evidence:=coalesce((p_expected_counts->>'clause_evidence')::bigint,0);
  v_interpretation_proposals:=coalesce((p_expected_counts->>'interpretation_proposals')::bigint,0);
  v_clause_revisions:=coalesce((p_expected_counts->>'clause_revisions')::bigint,0);
  v_relation_personas:=coalesce((p_expected_counts->>'relation_personas')::bigint,0);
  v_relation_person_creates:=coalesce((p_expected_counts->>'relation_person_creates')::bigint,0);
  v_relation_dispositions:=coalesce((p_expected_counts->>'relation_dispositions')::bigint,0);
  v_source_text_revisions:=coalesce((p_expected_counts->>'source_text_revision')::bigint,0);
  v_publication_personas:=coalesce((p_expected_counts->>'publication_personas')::bigint,0);
  v_publication_identities:=coalesce((p_expected_counts->>'publication_identities')::bigint,0);
  v_record_personas:=coalesce((p_expected_counts->>'record_personas')::bigint,0);
  v_structure_creates:=coalesce((p_expected_counts->>'structure_create')::bigint,0);
  v_record_persona_creates:=coalesce((p_expected_counts->>'record_persona_create')::bigint,0);
  v_header_evidences:=coalesce((p_expected_counts->>'header_evidence')::bigint,0);
  v_record_placements:=coalesce((p_expected_counts->>'record_placement')::bigint,0);
  SELECT count(*) INTO v_authorized_count FROM jsonb_object_keys(p_authorized_elements);
  IF v_authorized_count<>(v_person_creates+v_source_evidence+v_legacy_migrations+v_clause_evidence+v_interpretation_proposals+v_clause_revisions+v_relation_personas+v_relation_person_creates+v_relation_dispositions+v_source_text_revisions+v_publication_personas+v_publication_identities+v_record_personas+v_structure_creates+v_record_persona_creates+v_header_evidences+v_record_placements)
     OR EXISTS(SELECT 1 FROM jsonb_each(p_authorized_elements) element
                WHERE jsonb_typeof(element.value)<>'object'
                   OR (element.key !~ '^person-create:.+$' AND element.key !~ '^source-evidence:.+$' AND element.key !~ '^legacy-migration:.+$' AND element.key !~ '^clause-evidence:.+$' AND element.key !~ '^interpretation-proposal:.+$' AND element.key !~ '^clause-revision:.+$' AND element.key !~ '^relation-persona:.+$' AND element.key !~ '^relation-person-create:.+$' AND element.key !~ '^relation-disposition:.+$' AND element.key !~ '^source-text-revision:.+$' AND element.key !~ '^publication-persona:.+$' AND element.key !~ '^publication-identity:.+$' AND element.key !~ '^record-persona:.+$' AND element.key !~ '^structure-create:.+$' AND element.key !~ '^record-persona-create:.+$' AND element.key !~ '^header-evidence:.+$' AND element.key !~ '^record-placement:.+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^person-create:.+$')<>v_person_creates
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^source-evidence:.+$')<>v_source_evidence
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^legacy-migration:.+$')<>v_legacy_migrations
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^clause-evidence:.+$')<>v_clause_evidence
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^interpretation-proposal:.+$')<>v_interpretation_proposals
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^clause-revision:.+$')<>v_clause_revisions
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^relation-persona:.+$')<>v_relation_personas
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^relation-person-create:.+$')<>v_relation_person_creates
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^relation-disposition:.+$')<>v_relation_dispositions
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^source-text-revision:.+$')<>v_source_text_revisions
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^publication-persona:.+$')<>v_publication_personas
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^publication-identity:.+$')<>v_publication_identities
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^record-persona:.+$')<>v_record_personas
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^structure-create:.+$')<>v_structure_creates
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^record-persona-create:.+$')<>v_record_persona_creates
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^header-evidence:.+$')<>v_header_evidences
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^record-placement:.+$')<>v_record_placements THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
END $function$;

-- private.validate_reimport_writer_config(jsonb)
CREATE OR REPLACE FUNCTION private.validate_reimport_writer_config(p_writer_config jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  -- 7b L1a Task 5: strukturformen (structure_create) er præcis {writer_kind: "structure", structure_profile_version}
  -- uden rendition-nøgler. Alle andre former har ingen writer_kind og valideres som hidtil.
  SELECT CASE WHEN jsonb_typeof(p_writer_config)='object' AND p_writer_config ? 'writer_kind' THEN
    ARRAY(SELECT key FROM jsonb_object_keys(p_writer_config) key ORDER BY key COLLATE "C")
      = ARRAY['structure_profile_version','writer_kind']
    AND jsonb_typeof(p_writer_config->'writer_kind')='string' AND p_writer_config->>'writer_kind'='structure'
    AND jsonb_typeof(p_writer_config->'structure_profile_version')='string'
    AND btrim(p_writer_config->>'structure_profile_version')<>''
  ELSE
  jsonb_typeof(p_writer_config)='object'
    AND p_writer_config ?& ARRAY['citation_label_template','extractor_version','observation_extraction_method','rendition_key','rendition_kind','rendition_metadata','run_key_prefix','schema_version']
    AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(p_writer_config) key
                     WHERE key <> ALL(ARRAY['citation_label_template','extractor_version','observation_extraction_method','rendition_key','rendition_kind','rendition_metadata','run_key_prefix','schema_version','text_form','helpost_observation_kind','persona_key_prefix']))
    AND NOT EXISTS (
      SELECT 1 FROM unnest(ARRAY['run_key_prefix','schema_version','extractor_version','rendition_key','rendition_kind','observation_extraction_method']) key
      WHERE jsonb_typeof(p_writer_config->key)<>'string' OR btrim(p_writer_config->>key)=''
    )
    AND (NOT p_writer_config ? 'text_form'
         OR (jsonb_typeof(p_writer_config->'text_form')='string'
             AND p_writer_config->>'text_form' IN ('raw','folded_projection@anywhere','folded_projection@page_header')))
    AND (NOT p_writer_config ? 'helpost_observation_kind'
         OR (jsonb_typeof(p_writer_config->'helpost_observation_kind')='string'
             AND btrim(p_writer_config->>'helpost_observation_kind')<>''))
    AND (NOT p_writer_config ? 'persona_key_prefix'
         OR (jsonb_typeof(p_writer_config->'persona_key_prefix')='string'
             AND p_writer_config->>'persona_key_prefix'<>''))
    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
    AND jsonb_typeof(p_writer_config->'citation_label_template')='string'
    AND (length(p_writer_config->>'citation_label_template')-length(replace(p_writer_config->>'citation_label_template','{page_from}','')))/length('{page_from}')=1
    AND regexp_replace(p_writer_config->>'citation_label_template','\{page_from\}','', 'g') !~ '\{[^}]*\}'
  END;
$function$;

-- public.red_begin_import_batch(uuid,uuid,text,text)
CREATE OR REPLACE FUNCTION public.red_begin_import_batch(p_import_id uuid, p_authorization_id uuid, p_manifest_sha256 text, p_preview_sha256 text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_import private.creation_import%ROWTYPE; v_foer jsonb; v_efter jsonb; v_auth_source bigint;
  v_auth_profil text; v_auth_sha text; v_batch uuid; v_status text; v_pk jsonb; v_kolonner text[];
BEGIN
  PERFORM private.require_reimport_writer_editor();
  IF coalesce(current_setting('app.creation_import_batch',true),'')<>'' THEN RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG'; END IF;
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG'; END IF;
  IF v_import.status NOT IN ('forberedt','delvist skrevet') THEN RAISE EXCEPTION 'IMPORT_STATUS_UGYLDIG'; END IF;
  SELECT to_jsonb(a), a.source_id, a.profile_id, a.profile_sha256 INTO v_foer, v_auth_source, v_auth_profil, v_auth_sha
    FROM private.reimport_authorization a WHERE a.id=p_authorization_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  IF v_auth_source IS DISTINCT FROM v_import.source_id
     OR NOT v_import.profiles @> jsonb_build_array(jsonb_build_object('profile_id',v_auth_profil,'profile_sha256',v_auth_sha)) THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  v_batch:=public.red_begin_reimport(p_authorization_id,p_manifest_sha256,p_preview_sha256);
  SELECT to_jsonb(a) INTO v_efter FROM private.reimport_authorization a WHERE a.id=p_authorization_id;
  -- Kun kolonnenavnene; reimport_authorization er audit, ikke skelet, så ingen værdier (Ruling 7).
  SELECT array_agg(n.key ORDER BY n.key COLLATE "C") INTO v_kolonner
    FROM jsonb_each(v_efter) n WHERE n.value IS DISTINCT FROM v_foer->n.key;
  v_pk:=private.creation_import_pk('private.reimport_authorization',v_efter);
  SELECT status INTO v_status FROM private.reimport_batch WHERE id=v_batch;
  -- Et forældet elementmærke fra før begin må ikke mærke begins audit-rækker (Ruling 11).
  PERFORM set_config('app.creation_import_element','',true);
  IF v_status='open' THEN
    INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid) VALUES(v_batch,p_import_id,pg_current_xact_id());
    PERFORM private.creation_import_log(v_batch,'private.reimport_authorization',v_pk,'UPDATE','audit',
      v_kolonner,NULL,NULL);
    PERFORM private.creation_import_log(v_batch,'private.reimport_batch',
      private.creation_import_pk('private.reimport_batch',(SELECT to_jsonb(b) FROM private.reimport_batch b WHERE b.id=v_batch)),
      'INSERT','audit',NULL,NULL,NULL);
    PERFORM set_config('app.creation_import_batch',v_batch::text,true);
  ELSIF v_status='finalized' THEN
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_batch WHERE batch_id=v_batch AND import_id=p_import_id) THEN
      RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
    END IF;
    PERFORM private.creation_import_log(v_batch,'private.reimport_authorization',v_pk,'UPDATE','audit',
      v_kolonner,NULL,NULL);
    UPDATE private.creation_import_write
       SET element_id='replay',
           after_sha256=private.creation_import_after_sha('private.reimport_authorization',v_pk)
     WHERE batch_id=v_batch AND seq=(SELECT max(seq) FROM private.creation_import_write WHERE batch_id=v_batch);
  ELSE
    RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
  END IF;
  RETURN v_batch;
END $function$;

-- public.red_begin_reimport(uuid,text,text)
CREATE OR REPLACE FUNCTION public.red_begin_reimport(p_authorization_id uuid, p_manifest_sha256 text, p_preview_sha256 text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_auth private.reimport_authorization%ROWTYPE; v_replay private.reimport_batch%ROWTYPE; v_replay_auth private.reimport_authorization%ROWTYPE; v_id uuid; v_actor uuid; v_discovered_source_id bigint; v_discovered_profile_id text;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_actor:=private.require_reimport_writer_editor();
  SELECT source_id,profile_id INTO v_discovered_source_id,v_discovered_profile_id FROM private.reimport_authorization WHERE id=p_authorization_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  PERFORM private.lock_reimport_writer(v_discovered_source_id,v_discovered_profile_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=p_authorization_id FOR UPDATE;
  IF NOT FOUND OR v_auth.source_id IS DISTINCT FROM v_discovered_source_id OR v_auth.profile_id IS DISTINCT FROM v_discovered_profile_id OR v_auth.operation<>'reimport' OR v_auth.status<>'issued' OR v_auth.expires_at<=clock_timestamp() OR v_auth.principal_id<>v_actor OR v_auth.manifest_sha256<>p_manifest_sha256 OR v_auth.preview_sha256<>p_preview_sha256 OR v_auth.database_identity IS DISTINCT FROM jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  SELECT * INTO v_replay FROM private.reimport_batch WHERE source_id=v_auth.source_id AND profile_id=v_auth.profile_id AND profile_sha256=v_auth.profile_sha256 AND manifest_sha256=v_auth.manifest_sha256 AND preview_sha256=v_auth.preview_sha256 AND principal_id=v_actor AND status='finalized' ORDER BY finalized_at DESC,id LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    SELECT * INTO v_replay_auth FROM private.reimport_authorization WHERE id=v_replay.authorization_id;
    IF NOT FOUND OR v_replay.expected_counts IS DISTINCT FROM v_auth.expected_counts OR v_replay_auth.authorized_elements IS DISTINCT FROM v_auth.authorized_elements THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_REPLAY_DRIFT';
    END IF;
    UPDATE private.reimport_authorization SET status='consumed',consumed_at=clock_timestamp() WHERE id=v_auth.id;
    RETURN v_replay.id;
  END IF;
  UPDATE private.reimport_authorization SET status='consumed',consumed_at=clock_timestamp() WHERE id=v_auth.id;
  INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,source_id,profile_id,profile_sha256,principal_id,expected_counts) VALUES(v_auth.id,v_auth.manifest_sha256,v_auth.preview_sha256,v_auth.source_id,v_auth.profile_id,v_auth.profile_sha256,v_actor,v_auth.expected_counts) RETURNING id INTO v_id;
  RETURN v_id;
END $function$;

-- public.red_decide_interpretation(uuid,integer,text,jsonb)
CREATE OR REPLACE FUNCTION public.red_decide_interpretation(p_interpretation_id uuid, p_expected_version integer, p_decision_status text, p_evidence jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_current private.interpretation%ROWTYPE;
  v_actor uuid := auth.uid();
  v_actor_name text;
  v_new_id uuid := gen_random_uuid();
BEGIN
  IF v_actor IS NULL OR public.current_rolle()<>'redaktion' THEN
    RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN';
  END IF;
  IF p_expected_version IS NULL OR p_expected_version<1 THEN
    RAISE EXCEPTION 'EVIDENCE_EXPECTED_VERSION_REQUIRED';
  END IF;
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text)
    INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;
  IF p_decision_status NOT IN ('accepted','rejected','unresolved','superseded')
     OR jsonb_typeof(p_evidence)<>'object' OR p_evidence='{}'::jsonb THEN
    RAISE EXCEPTION 'EVIDENCE_DECISION_INVALID';
  END IF;
  -- Trin 6a (spec §4.4 pkt. 6, Codex F2): grundlaget er reserveret til forældelsen ved kildetekst-revision
  -- (private.supersede_for_text_revision), så redaktør-RPC'en ikke kan efterligne en revision.
  IF p_evidence->>'basis'='source_text_revision' THEN
    RAISE EXCEPTION 'EVIDENCE_BASIS_RESERVED: source_text_revision';
  END IF;
  -- Trin 6m del 2 (blok 6m-a): grundlaget er reserveret til red_ret_forslag, så en afgørelse ikke kan efterligne
  -- den menneskelige læsning.
  IF p_evidence->>'basis'='menneske-laesning-v1' THEN
    RAISE EXCEPTION 'EVIDENCE_BASIS_RESERVED: menneske-laesning-v1';
  END IF;

  SELECT * INTO v_current FROM private.interpretation
   WHERE id=p_interpretation_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_INTERPRETATION_NOT_FOUND'; END IF;
  IF v_current.status<>'proposed' THEN
    RAISE EXCEPTION 'EVIDENCE_INTERPRETATION_NOT_PROPOSED';
  END IF;
  IF v_current.version<>p_expected_version OR EXISTS (
    SELECT 1 FROM private.interpretation newer
     WHERE newer.interpretation_key=v_current.interpretation_key
       AND newer.version>v_current.version
  ) THEN
    RAISE EXCEPTION 'EVIDENCE_INTERPRETATION_VERSION_CONFLICT';
  END IF;

  INSERT INTO private.interpretation(
    id,interpretation_key,version,source_id,source_persona_id,
    interpretation_kind,predicate,value,schema_version,derivation_kind,
    confidence,status,method,model_version,prompt_version,extraction_run_id,
    supersedes_id,decision_evidence,decided_by,decided_by_name,decided_at
  ) VALUES (
    v_new_id,v_current.interpretation_key,v_current.version+1,v_current.source_id,
    v_current.source_persona_id,v_current.interpretation_kind,v_current.predicate,
    v_current.value,v_current.schema_version,v_current.derivation_kind,
    v_current.confidence,p_decision_status,v_current.method,v_current.model_version,
    v_current.prompt_version,v_current.extraction_run_id,v_current.id,p_evidence,
    v_actor,v_actor_name,clock_timestamp()
  );
  INSERT INTO private.interpretation_observation(
    interpretation_id,observation_id,evidence_role,ordinal
  )
  SELECT v_new_id,observation_id,evidence_role,ordinal
    FROM private.interpretation_observation
   WHERE interpretation_id=v_current.id;
  RETURN v_new_id;
END $function$;

-- public.red_finalize_reimport(uuid)
CREATE OR REPLACE FUNCTION public.red_finalize_reimport(p_batch_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_batch private.reimport_batch%ROWTYPE; v_counts jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  PERFORM private.lock_reimport_writer(v_batch.source_id,v_batch.profile_id);
  SELECT jsonb_build_object('person_creates',count(*) FILTER(WHERE operation='person_create'),'source_evidence',count(*) FILTER(WHERE operation='source_evidence'))
         || CASE WHEN v_batch.expected_counts ? 'legacy_migrations'
                 THEN jsonb_build_object('legacy_migrations',count(*) FILTER(WHERE operation='legacy_migration')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'clause_evidence'
                 THEN jsonb_build_object('clause_evidence',count(*) FILTER(WHERE operation='clause_evidence')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'interpretation_proposals'
                 THEN jsonb_build_object('interpretation_proposals',count(*) FILTER(WHERE operation='interpretation_proposal')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'clause_revisions'
                 THEN jsonb_build_object('clause_revisions',count(*) FILTER(WHERE operation='clause_revision')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'relation_personas'
                 THEN jsonb_build_object('relation_personas',count(*) FILTER(WHERE operation='relation_persona')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'relation_person_creates'
                 THEN jsonb_build_object('relation_person_creates',count(*) FILTER(WHERE operation='relation_person_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'relation_dispositions'
                 THEN jsonb_build_object('relation_dispositions',count(*) FILTER(WHERE operation='relation_disposition')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'source_text_revision'
                 THEN jsonb_build_object('source_text_revision',count(*) FILTER(WHERE operation='source_text_revision')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'publication_personas'
                 THEN jsonb_build_object('publication_personas',count(*) FILTER(WHERE operation='publication_persona')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'publication_identities'
                 THEN jsonb_build_object('publication_identities',count(*) FILTER(WHERE operation='publication_identity')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'record_personas'
                 THEN jsonb_build_object('record_personas',count(*) FILTER(WHERE operation='record_persona')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'structure_create'
                 THEN jsonb_build_object('structure_create',count(*) FILTER(WHERE operation='structure_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'record_persona_create'
                 THEN jsonb_build_object('record_persona_create',count(*) FILTER(WHERE operation='record_persona_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'header_evidence'
                 THEN jsonb_build_object('header_evidence',count(*) FILTER(WHERE operation='header_evidence')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'record_placement'
                 THEN jsonb_build_object('record_placement',count(*) FILTER(WHERE operation='record_placement')) ELSE '{}'::jsonb END
    INTO v_counts FROM private.reimport_event WHERE batch_id=p_batch_id;
  IF v_counts<>v_batch.expected_counts THEN RAISE EXCEPTION 'REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH'; END IF;
  IF v_batch.expected_counts ? 'relation_personas' THEN PERFORM private.verify_relation_persona_receipts(p_batch_id); END IF;
  IF v_batch.expected_counts ? 'relation_person_creates' THEN PERFORM private.verify_relation_person_create_receipts(p_batch_id); END IF;
  IF v_batch.expected_counts ? 'relation_dispositions' THEN PERFORM private.verify_relation_disposition_receipts(p_batch_id); END IF;
  -- Trin 6b: kandidatinputtet bag C's afgørelser er uændret (én genberegning pr. batch).
  IF v_batch.expected_counts ? 'publication_identities' THEN PERFORM private.verify_publication_identity_input(p_batch_id); END IF;
  UPDATE private.reimport_batch SET status='finalized',observed_counts=v_counts,finalized_at=clock_timestamp() WHERE id=p_batch_id;
  RETURN jsonb_build_object('batch_id',p_batch_id,'status','finalized','counts',v_counts);
END $function$;

-- public.red_fortryd_change_set(bigint,boolean)
CREATE OR REPLACE FUNCTION public.red_fortryd_change_set(p_change_set_id bigint, p_force boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  ev change_event; v_new_cs bigint; v_orig change_set;
  v_link_rows jsonb := '{}'; v_link_row record; v_link record; v_link_cols text[];
  v_cur jsonb; v_pids bigint[] := '{}'; v_narr bigint[] := '{}'; v_notes bigint[] := '{}';
  v_div int := 0; pid bigint; v_forventet jsonb; v_contract_version integer; v_lock record; v_pin_maal record;
  v_cur_cmp jsonb; v_forv_cmp jsonb;
  v_ref_kandidater jsonb; v_ref_rows jsonb := '{}'; v_ref_row record; v_ref_foer jsonb; v_sted record; v_ref_tabel record;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  v_contract_version:=public.narrative_record_contract_version();
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Review 37 D9: fortrydelsen låser sættets rækker i sin egen faste orden (person → … → assertion → citation →
  -- conclusion → … → relation), mens slette-RPC'erne følger FK-ordenen (conclusion/relation før assertion). De to
  -- kunne derfor låse hinanden fast. Den fælles fortryd/slet-lås serialiserer dem: fortrydelsen tager den eksklusivt,
  -- slette-RPC'erne delt (de låser ikke hinanden ud). Den tages lige efter kontraktlåsen (som forbliver den første,
  -- narrativ-kontraktens Task 6) og før alle rækkelåse; slette-RPC'erne uden kontraktlås tager den først, og
  -- red_slet_person tager den også lige efter kontraktlåsen. Cutoveren tager aldrig fortryd/slet-låsen: ingen cyklus.
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0));
  -- Steder fase 3: stedstrukturen skrives serielt. Rører sættet place, place_navneform eller fact_stedform, tages
  -- strukturlåsen her — efter fortryd/slet-låsen og før alle tabel- og rækkelåse (låserækkefølgen ved alle indgange).
  IF EXISTS (SELECT 1 FROM change_event ce WHERE ce.change_set_id=p_change_set_id
              AND ce.tabel IN ('place','place_navneform','fact_stedform')) THEN
    PERFORM private.steder_struktur_laas();
  END IF;
  -- Publication writers hold ACCESS EXCLUSIVE while allocating their audit
  -- set and appending its event. Take the weakest conflicting table lock before
  -- the dedicated-routing predicate so the predicate cannot race an uncommitted
  -- event. ACCESS SHARE remains compatible with ordinary legacy writers and
  -- preserves their identity-advisory -> change_set ordering.
  LOCK TABLE public.change_set IN ACCESS SHARE MODE;
  IF EXISTS (
    SELECT 1
    FROM private.narrative_publication_event
    WHERE change_set_id = p_change_set_id
  ) OR (
    v_contract_version >= 2
    AND EXISTS (
      SELECT 1
      FROM public.change_event ce
      WHERE ce.change_set_id = p_change_set_id
        AND ce.tabel = 'narrative'
        AND ce.row_pk ? 'id'
        AND (
          EXISTS (
            SELECT 1
            FROM private.narrative_publication_event npe
            WHERE npe.narrative_id = (ce.row_pk->>'id')::bigint
          )
          OR EXISTS (
            SELECT 1
            FROM private.narrative_legacy_publication nlp
            WHERE nlp.narrative_id = (ce.row_pk->>'id')::bigint
          )
        )
    )
  ) THEN
    RAISE EXCEPTION 'NARRATIVE_RECORD_DEDICATED_REVERSAL_REQUIRED';
  END IF;
  -- K5: lås sættets række, så to samtidige fortrydelser af samme sæt serialiseres; den anden ser bagefter
  -- (nyt snapshot pr. sætning) den førstes reversal nedenfor og afvises — også med p_force.
  SELECT * INTO v_orig FROM change_set WHERE id=p_change_set_id FOR UPDATE;
  IF v_orig.id IS NULL THEN RAISE EXCEPTION 'FEJL: change_set % findes ikke', p_change_set_id; END IF;
  -- Review 37 R37C2-1: en fortrydelse kan ikke selv fortrydes. Fortrydelsessættet logger ingen events (inverse-DML
  -- kører med app.change_set_id nullet, se nedenfor), så en ny fortrydelse ville melde succes og skrive »Fortrød:
  -- Fortrød: …« uden at ændre noget. Afvis i stedet, også med p_force. Kun denne funktion opretter sæt med
  -- operation 'fortryd' eller reverterer_id, så de to kendetegn falder sammen; begge tjekkes.
  IF v_orig.operation = 'fortryd' OR v_orig.reverterer_id IS NOT NULL THEN
    RAISE EXCEPTION 'FORTRYD_AF_FORTRYDELSE'
      USING DETAIL = format('change_set %s er selv en fortrydelse og kan ikke fortrydes.', p_change_set_id),
            HINT = 'Gentag i stedet den oprindelige ændring.';
  END IF;
  -- allerede reverteret? (reversal-kæde; M3)
  IF EXISTS (SELECT 1 FROM change_set WHERE reverterer_id=p_change_set_id) THEN
    RAISE EXCEPTION 'FEJL: change_set % er allerede fortrudt', p_change_set_id;
  END IF;

  -- Forudscan HELE sættet før reversal-audit eller inverse DML. Hvis nogen inverse
  -- operation kan indsætte, opdatere eller slette en identitetsrelation, tages den
  -- fælles advisory+generation-protokol én gang i den globale rækkefølge.
  IF EXISTS (
    SELECT 1 FROM change_event ce
    WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND (
      (p_force IS TRUE) OR CASE ce.op
        WHEN 'INSERT' THEN ce.efter->>'rolle' IN ('samme_som','ikke_samme_som')
        WHEN 'DELETE' THEN ce.foer->>'rolle' IN ('samme_som','ikke_samme_som')
        WHEN 'UPDATE' THEN ce.foer->>'rolle' IN ('samme_som','ikke_samme_som')
                            OR ce.efter->>'rolle' IN ('samme_som','ikke_samme_som')
        ELSE false
      END)
  ) THEN
    PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
    PERFORM private.guard_identity_mutation_snapshot();
  END IF;

  -- åbn reversal-sæt (re-entrant: triggere fanger ikke restore-DML ind under DET, da vi
  -- bevidst NULLER app.change_set_id under selve inverse — se nedenfor). Vi logger restore
  -- som ÉT change_set uden child-events for ikke at dobbelt-logge; reversal-kæden er sporet.
  PERFORM set_config('app.change_set_id','',true);  -- undgå at inverse-DML re-logges
  IF pg_get_serial_sequence('public.change_set','id') IS NULL THEN
    RAISE EXCEPTION 'CHANGE_SET_SEQUENCE_MISSING';
  ELSE
    INSERT INTO change_set(actor_id, actor_navn, actor_rolle, operation, summary,
                           subjekt_type, subjekt_id, subjekt_synlighed, reverterer_id)
      VALUES (auth.uid(),
              coalesce((SELECT coalesce(p.navn, p.email, auth.uid()::text) FROM profiles p WHERE p.id=auth.uid()), 'ukendt'),
              current_rolle(), 'fortryd',
              format('Fortrød: %s', coalesce(v_orig.summary,'(uden tekst)')),
              v_orig.subjekt_type, v_orig.subjekt_id, v_orig.subjekt_synlighed, p_change_set_id)
      RETURNING id INTO v_new_cs;
  END IF;

  -- K5 (kodereview 36): verifikationen nedenfor læser uden lås og skriver bagefter; uden låse kunne en samtidig
  -- redigering (T2 gemmer mellem T1's tjek og skrivning) blive overskrevet uden divergens. Lås derfor ALLE berørte,
  -- eksisterende rækker FOR UPDATE før første tjek, i en fast rækkefølge efter change_set (som writerne): først
  -- personer i stigende id (sættets personrækker og personmål fra relationer/pins — samme orden som
  -- identitetsprotokollen og red_saet_portraet), derefter pin-familier og resten efter (tabel, numerisk
  -- id, row_pk). En samtidig writer venter nu på fortrydelsen, eller fortrydelsen venter på writeren og ser bagefter
  -- dens committede værdi (nyt snapshot pr. sætning under READ COMMITTED) og afviser den som divergens. En række, som
  -- sættet slettede (og fortrydelsen genindsætter), findes ikke og kan ikke låses.
  PERFORM 1 FROM person lp
   WHERE lp.id IN (
     SELECT (ce.row_pk->>'id')::bigint FROM change_event ce
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='person'
     UNION
     SELECT (x.r->>'subjekt_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND x.r->>'subjekt_type'='person'
     UNION
     SELECT (x.r->>'objekt_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='relation' AND x.r->>'objekt_type'='person'
     UNION
     -- R6: også pins i foer/efter, før K5 låser pin-rækken. Ellers kan en
     -- inverse genindsætte P's pin efter sletningen eller danne pin→person-cyklus.
     SELECT m.id FROM change_event ce
       CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
       CROSS JOIN LATERAL private.feed_pin_maal(x.r->>'kort_noegle') m
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='feed_pin' AND m.typ='person'
     UNION
     -- Review 37 R37B-1: linjemedlemskabets person. trg_lineage_membership_regen opdaterer personen, og medlemskabets
     -- writere (promotion, red_reverse_placement_membership, personsletningerne) låser personen FØR medlemskabet. Uden
     -- denne linje låste fortrydelsen medlemskabet i K5 og fik personen sent via triggeren: deadlock mod en writer.
     -- (conclusion og person_external_id får personen sent via triggeren i de almindelige writeres orden: conclusion →
     -- person og external-id → person, så de låses IKKE her. Personsletningen, som låser personen først, er en
     -- slette-RPC og venter på fortryd/slet-låsen.)
     SELECT (x.r->>'person_id')::bigint
       FROM change_event ce CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      WHERE ce.change_set_id=p_change_set_id AND ce.tabel='person_lineage_membership')
   ORDER BY lp.id FOR UPDATE;
  -- Familier følger personerne, stadig før K5's øvrige rækker. Samme parser
  -- som red_set_feed_pin; ingen ny nøglegrammatik eller sen rækkelås i restore-helperen.
  PERFORM 1 FROM family lf WHERE lf.id IN (
    SELECT m.id FROM change_event ce
      CROSS JOIN LATERAL (VALUES (ce.foer),(ce.efter)) x(r)
      CROSS JOIN LATERAL private.feed_pin_maal(x.r->>'kort_noegle') m
     WHERE ce.change_set_id=p_change_set_id AND ce.tabel='feed_pin' AND m.typ='family')
   ORDER BY lf.id FOR KEY SHARE;
  FOR v_lock IN
    SELECT d.tabel, d.row_pk
      FROM (SELECT DISTINCT ce.tabel, ce.row_pk FROM change_event ce WHERE ce.change_set_id=p_change_set_id) d
     ORDER BY d.tabel COLLATE "C",
              CASE WHEN d.row_pk->>'id' ~ '^-?[0-9]{1,18}$' THEN (d.row_pk->>'id')::bigint END,
              d.row_pk::text COLLATE "C"
  LOOP
    PERFORM _version_lock_row(v_lock.tabel, v_lock.row_pk);
  END LOOP;

  -- Steder fase 3: rækker, som en inverse kan give en stedhenvisning — en hændelse i sættet, hvis foer har en (et polymorft
  -- par fra private.place_henvisning_par() med type 'place', eller fact.sted_id, estate.sted_id/godssted_id,
  -- place.parent_id). Kun de rækker fastholdes til slutkontrollen nedenfor (en inverse skriver altid et foer). Alle
  -- tabellerne har pk id. Fastholdelsen sker her, før første inverse, mængdevis pr. tabel (lineært; ingen jsonb, der
  -- vokser række for række): v_ref_rows = nøgle → rækken, som den står før fortrydelsen (mangler = rækken findes ikke).
  SELECT coalesce(jsonb_object_agg(k, jsonb_build_object('tabel',tabel,'pk',row_pk)), '{}') INTO v_ref_kandidater
    FROM (SELECT DISTINCT ce.tabel||':'||ce.row_pk::text AS k, ce.tabel, ce.row_pk FROM change_event ce
           WHERE ce.change_set_id=p_change_set_id AND ce.foer IS NOT NULL AND ce.row_pk ? 'id'
             AND (EXISTS (SELECT 1 FROM private.place_henvisning_par() p
                           WHERE p.tabel = ce.tabel AND lower(btrim(ce.foer->>p.type_kol)) = 'place'
                             AND ce.foer->>p.id_kol IS NOT NULL)
                  OR EXISTS (SELECT 1 FROM (VALUES ('fact','sted_id'),('estate','sted_id'),('estate','godssted_id'),
                                                   ('place','parent_id')) f(tabel,kol)
                              WHERE f.tabel = ce.tabel AND ce.foer->>f.kol IS NOT NULL))) x;
  FOR v_ref_tabel IN
    SELECT v.value->>'tabel' AS tabel, array_agg((v.value->'pk'->>'id')::bigint) AS ids
      FROM jsonb_each(v_ref_kandidater) v GROUP BY 1 ORDER BY 1
  LOOP
    EXECUTE format($q$SELECT coalesce(jsonb_object_agg(%L||':'||jsonb_build_object('id',t.id)::text, to_jsonb(t)), '{}')
                        FROM public.%I t WHERE t.id = ANY ($1)$q$, v_ref_tabel.tabel, v_ref_tabel.tabel)
      INTO v_ref_foer USING v_ref_tabel.ids;
    v_ref_rows := v_ref_rows || v_ref_foer;
  END LOOP;

  -- inverse-apply i OMVENDT seq-orden, alt i denne ene transaktion
  FOR ev IN SELECT * FROM change_event WHERE change_set_id=p_change_set_id ORDER BY seq DESC LOOP
    -- Gamle navneformsnapshots mangler markøren og repræsenterer bogens umarkerede tilstand.
    -- Supplér både til sammenligning og restore. En manglende række (SQL-NULL) bevares.
    IF ev.tabel = 'place_navneform' THEN
      IF NOT (ev.foer ? 'detalje_redaktion') THEN
        ev.foer := ev.foer || '{"detalje_redaktion":false}'::jsonb;
      END IF;
      IF NOT (ev.efter ? 'detalje_redaktion') THEN
        ev.efter := ev.efter || '{"detalje_redaktion":false}'::jsonb;
      END IF;
    END IF;

    -- optimistisk verifikation (B9): nuværende tilstand skal matche hvad sættet efterlod
    v_cur := _version_current_row(ev.tabel, ev.row_pk);
    -- B9-divergens for ALLE op-typer (review09 H1): DELETE efterlod række ABSENT (NULL),
    -- INSERT/UPDATE efterlod ev.efter. Lukker blind PK-overskrivning ved DELETE-inverse.
    v_forventet := CASE WHEN ev.op='DELETE' THEN NULL ELSE ev.efter END;
    -- Review 37 D2: sammenlign kun på kolonner, der står i BÅDE den nuværende række og snapshottet. En kolonne
    -- tilføjet efter sættet (fx relation.kvalifikator) mangler i ev.efter, og en droppet kolonne mangler i v_cur;
    -- ingen af dem er en nyere ændring. Kendt rest (accepteret): når fortrydelsen sletter en række, sættet
    -- indsatte, går en værdi i en senere tilføjet kolonne tabt — kun relevant, hvis en nyere ændring rørte netop
    -- den kolonne. En række, der mangler på den ene side, sammenlignes stadig helt (NULL ≠ række).
    IF v_cur IS NOT NULL AND v_forventet IS NOT NULL THEN
      v_cur_cmp  := v_cur - ARRAY(SELECT k FROM jsonb_object_keys(v_cur) k WHERE NOT v_forventet ? k);
      v_forv_cmp := v_forventet - ARRAY(SELECT k FROM jsonb_object_keys(v_forventet) k WHERE NOT v_cur ? k);
    ELSE
      v_cur_cmp := v_cur; v_forv_cmp := v_forventet;
    END IF;
    -- En nyere rettelse kan have efterladt samme tekst og markør. Sammenlign hændelses-id med
    -- sættets sidste hændelse på rækken, også når en senere rettelse genbruger et ældre sæt.
    IF v_cur_cmp IS DISTINCT FROM v_forv_cmp
       OR (ev.tabel = 'place_navneform'
           AND v_cur @> '{"detalje_redaktion":true}'::jsonb
           AND ev.foer @> '{"detalje_redaktion":false}'::jsonb
           AND EXISTS (
             SELECT 1 FROM change_event nyere
              WHERE nyere.tabel = ev.tabel AND nyere.row_pk = ev.row_pk
                AND nyere.change_set_id <> p_change_set_id
                AND nyere.id > (SELECT max(egen.id) FROM change_event egen
                                 WHERE egen.change_set_id = p_change_set_id
                                   AND egen.tabel = ev.tabel AND egen.row_pk = ev.row_pk)
                AND NOT EXISTS (SELECT 1 FROM change_set f WHERE f.reverterer_id = nyere.change_set_id)
           )) THEN
      v_div := v_div + 1;
      IF p_force IS NOT TRUE THEN
        RAISE EXCEPTION 'FEJL: nyere ændring rører %/% — afvist (brug force)', ev.tabel, ev.row_pk;
      END IF;
    END IF;
    -- Steder fase 3 (Codex-review PR 1): inversen af en faktaoprettelse sletter faktummet og via ON DELETE CASCADE dets
    -- kobling i fact_stedform. Sættets egne koblingshændelser har højere seq og er allerede fortrudt her; en kobling, der
    -- står endnu, er derfor en nyere ændring og afvises som divergens (med p_force slettes den med faktummet).
    IF ev.op='INSERT' AND ev.tabel='fact'
       AND EXISTS (SELECT 1 FROM public.fact_stedform s WHERE s.fact_id = (ev.row_pk->>'id')::bigint) THEN
      v_div := v_div + 1;
      IF p_force IS NOT TRUE THEN
        RAISE EXCEPTION 'FEJL: nyere ændring rører %/% — afvist (brug force)', 'fact_stedform',
          jsonb_build_object('fact_id', (ev.row_pk->>'id')::bigint);
      END IF;
    END IF;
    -- Efter K5-låsene: en inverse, der efterlader en pin, skal have eksisterende
    -- mål, også med force. Kun eksistenskontrol her; mållåsene blev taget før
    -- pin-rækken. INSERT-inverse fjerner pinnen og behøver ikke et levende mål.
    IF ev.tabel='feed_pin' AND ev.op IN ('DELETE','UPDATE') THEN
      FOR v_pin_maal IN SELECT m.typ,m.id FROM private.feed_pin_maal(ev.foer->>'kort_noegle') m LOOP
        IF v_pin_maal.typ='person' THEN
          PERFORM 1 FROM public.person WHERE id=v_pin_maal.id;
        ELSIF v_pin_maal.typ='family' THEN
          PERFORM 1 FROM public.family WHERE id=v_pin_maal.id;
        ELSE
          RAISE EXCEPTION 'POLYMORF_SUBJEKT_FINDES_IKKE: % %',v_pin_maal.typ,v_pin_maal.id;
        END IF;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'POLYMORF_SUBJEKT_FINDES_IKKE: % %',v_pin_maal.typ,v_pin_maal.id;
        END IF;
      END LOOP;
    END IF;
    -- D-9: fasthold v_cur før rækkens FØRSTE inverse. Et sæt kan røre samme
    -- række flere gange; kun sluttilstandens indførte links skal kontrolleres.
    -- Ingen mållåse her eller i slutkontrollen: K5/R33's prelock er uændret.
    IF ev.tabel IN ('narrative','note','story','entity_description')
       AND NOT (v_link_rows ? (ev.tabel||':'||(ev.row_pk->>'id'))) THEN
      v_link_rows := v_link_rows || jsonb_build_object(ev.tabel||':'||(ev.row_pk->>'id'),
        jsonb_build_object('tabel',ev.tabel,'pk',ev.row_pk,'foer',v_cur));
    END IF;
    -- Steder fase 3, stedvagten (FK-del): fact.sted_id, estate.sted_id/godssted_id (hårde FK'er) og place.parent_id
    -- (trg_place_domaene) afviser et dødt sted, idet inversen skrives — før slutkontrollen. Tjek derfor her, med samme
    -- betingelse som FK'en/triggeren (kun en ny eller ændret værdi), så fejlen bliver FORTRYD_DOED_LINK og ikke rå
    -- 23503/P0002; også med p_force. Kendt begrænsning: et sæt, der slettede en forælder FØR dens barn (kun muligt uden om
    -- writerne, da trg_place_slet_i_brug først kører ved commit), afvises, fordi barnet genskabes først.
    IF ev.op <> 'INSERT' AND ev.tabel IN ('fact','estate','place') THEN
      FOR v_sted IN
        SELECT DISTINCT (ev.foer->>k.kol)::bigint AS id
          FROM (VALUES ('fact','sted_id'),('estate','sted_id'),('estate','godssted_id'),('place','parent_id')) k(tabel,kol)
         WHERE k.tabel = ev.tabel AND ev.foer->>k.kol IS NOT NULL
           AND (ev.foer->>k.kol) IS DISTINCT FROM (v_cur->>k.kol)
           AND NOT (k.kol = 'parent_id' AND ev.foer->>'parent_id' = ev.foer->>'id')
         ORDER BY 1
      LOOP
        IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_sted.id) THEN
          RAISE EXCEPTION 'FORTRYD_DOED_LINK: place %', v_sted.id;
        END IF;
      END LOOP;
    END IF;
    -- anvend inverse
    IF ev.op='INSERT' THEN
      PERFORM _version_delete_row(ev.tabel, ev.row_pk);
    ELSE  -- DELETE eller UPDATE: genskab foer-tilstand
      PERFORM _version_upsert_row(ev.tabel, ev.foer);
    END IF;
    -- saml berørte for cache/indeks-regen
    IF ev.tabel='person'    THEN v_pids := v_pids || (ev.row_pk->>'id')::bigint; END IF;
    IF ev.tabel='conclusion' THEN
      SELECT f.subjekt_id INTO pid FROM fact f
        WHERE f.id=(coalesce(ev.foer,ev.efter)->>'target_id')::bigint AND f.subjekt_type='person';
      IF pid IS NOT NULL THEN v_pids := v_pids || pid; END IF;
    END IF;
    IF ev.tabel='narrative' THEN v_narr := v_narr || (ev.row_pk->>'id')::bigint; END IF;
    IF ev.tabel='note'      THEN v_notes := v_notes || (ev.row_pk->>'id')::bigint; END IF;
  END LOOP;

  -- D-9: EFTER alle inverser, så et mål genskabt i samme sæt nu findes.
  -- Sammenlign (type,id) pr. tekstkolonne, ikke visningstekst eller hele strengen.
  -- Eksisterende døde links må blive stående; p_force omgår aldrig denne kontrol.
  FOR v_link_row IN SELECT value AS r FROM jsonb_each(v_link_rows) LOOP
    v_cur := _version_current_row(v_link_row.r->>'tabel',v_link_row.r->'pk');
    v_link_cols := CASE v_link_row.r->>'tabel'
      WHEN 'narrative' THEN ARRAY['tekst'] WHEN 'note' THEN ARRAY['indhold']
      WHEN 'story' THEN ARRAY['titel','tekst'] WHEN 'entity_description' THEN ARRAY['tekst'] END;
    FOR v_link IN
      SELECT DISTINCT m.maal_type,m.maal_id
        FROM jsonb_each_text(v_cur) t
        CROSS JOIN LATERAL private.parse_mentions_klikbare(t.value) m
       WHERE t.key=ANY(v_link_cols) AND m.maal_type IN ('person','family','media','place')
         AND NOT EXISTS (SELECT 1 FROM private.parse_mentions_klikbare(v_link_row.r->'foer'->>t.key) old_m
           WHERE (old_m.maal_type,old_m.maal_id)=(m.maal_type,m.maal_id))
       ORDER BY m.maal_type,m.maal_id
    LOOP
      IF (v_link.maal_type='person' AND NOT EXISTS (SELECT 1 FROM public.person WHERE id=v_link.maal_id))
         OR (v_link.maal_type='family' AND NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_link.maal_id))
         OR (v_link.maal_type='media' AND NOT EXISTS (SELECT 1 FROM public.media WHERE id=v_link.maal_id))
         OR (v_link.maal_type='place' AND NOT EXISTS (SELECT 1 FROM public.place WHERE id=v_link.maal_id)) THEN
        RAISE EXCEPTION 'FORTRYD_DOED_LINK: % %',v_link.maal_type,v_link.maal_id;
      END IF;
    END LOOP;
  END LOOP;
  -- Steder fase 3, stedvagten (slutkontrol): EFTER alle inverser skal hver stedhenvisning, som fortrydelsen indførte i en
  -- genskabt eller ændret række, pege på et sted, der findes — de polymorfe par fra private.place_henvisning_par() med
  -- type 'place' (sammenlignet som lower(btrim(type))) og FK-kolonnerne ovenfor. Eksisterende døde henvisninger må blive
  -- stående; p_force omgår aldrig kontrollen.
  FOR v_ref_row IN SELECT key, value->>'tabel' AS tabel, value->'pk' AS pk FROM jsonb_each(v_ref_kandidater) ORDER BY key LOOP
    v_ref_foer := v_ref_rows->v_ref_row.key;
    EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE t.id = $1', v_ref_row.tabel)
      INTO v_cur USING (v_ref_row.pk->>'id')::bigint;
    CONTINUE WHEN v_cur IS NULL;
    FOR v_sted IN
      SELECT DISTINCT (v_cur->>k.id_kol)::bigint AS id
        FROM (SELECT p.type_kol, p.id_kol FROM private.place_henvisning_par() p WHERE p.tabel = v_ref_row.tabel
              UNION ALL
              SELECT NULL, f.kol
                FROM (VALUES ('fact','sted_id'),('estate','sted_id'),('estate','godssted_id'),('place','parent_id')) f(tabel,kol)
               WHERE f.tabel = v_ref_row.tabel) k
       WHERE v_cur->>k.id_kol IS NOT NULL
         AND (k.type_kol IS NULL OR lower(btrim(v_cur->>k.type_kol)) = 'place')
         AND NOT ((v_ref_foer->>k.id_kol) IS NOT DISTINCT FROM (v_cur->>k.id_kol)
                  AND (k.type_kol IS NULL OR lower(btrim(v_ref_foer->>k.type_kol)) = 'place'))
       ORDER BY 1
    LOOP
      IF NOT EXISTS (SELECT 1 FROM public.place WHERE id = v_sted.id) THEN
        RAISE EXCEPTION 'FORTRYD_DOED_LINK: place %', v_sted.id;
      END IF;
    END LOOP;
  END LOOP;

  -- regenerér afledte projektioner ÉN gang (B8 + hyperlinks)
  FOR pid IN SELECT DISTINCT unnest(v_pids) LOOP
    PERFORM regen_person_visning(pid);
  END LOOP;
  -- text_mention regenereres af mention-trigger ved narrativ/note-skrivning (Task 10);
  -- ved restore kalder vi den eksplicit (funktion tilføjes i Task 10):
  PERFORM _regen_mentions_for('narrative', n) FROM unnest(v_narr) n;
  PERFORM _regen_mentions_for('note', n)      FROM unnest(v_notes) n;

  IF v_div > 0 THEN
    UPDATE change_set SET summary = summary || format(' [%s divergenser tvunget]', v_div) WHERE id=v_new_cs;
  END IF;
  RETURN jsonb_build_object('reversal_change_set', v_new_cs, 'divergenser', v_div);
END $function$;

-- public.red_publicer_personer(bigint[])
CREATE OR REPLACE FUNCTION public.red_publicer_personer(p_person_ids bigint[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_n integer;
BEGIN
  IF current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'Kun redaktion må publicere personer (din rolle: %)', current_rolle();
  END IF;
  IF p_person_ids IS NULL OR array_length(p_person_ids, 1) IS NULL THEN
    RAISE EXCEPTION 'p_person_ids må ikke være tom';
  END IF;
  PERFORM begin_change_set('red_publicer_personer',
    format('Publicerede %s valgt(e) person(er)', array_length(p_person_ids, 1)), NULL, NULL);
  -- Rydder staged for de valgte personer + deres familie-partnere (fx en 1939-ægtefælle-stub
  -- uden eget external_id — samme partner-stub-inklusion som red_publicer_udgave, blot scopet
  -- til udvalget i stedet for hele kilden).
  UPDATE person p SET staged = false
  WHERE p.staged = true
    AND (p.id = ANY(p_person_ids)
      OR EXISTS (SELECT 1 FROM family_member fm1
                 JOIN family_member fm2 ON fm2.family_id = fm1.family_id
                 WHERE fm1.person_id = p.id AND fm2.person_id = ANY(p_person_ids)));
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN jsonb_build_object('valgte_person_ids', p_person_ids, 'personer_afstaget', v_n);
END $function$;

-- public.red_publicer_udgave(bigint)
CREATE OR REPLACE FUNCTION public.red_publicer_udgave(p_source_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_n integer;
BEGIN
  IF current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'Kun redaktion må publicere en udgave (din rolle: %)', current_rolle();
  END IF;
  -- Review 37 D7: publiceringen er ét ændringssæt (som red_publicer_personer), så den står i historikken og kan
  -- fortrydes med ét klik (personerne skjules igen), hvis intet er redigeret siden (projektejeren 2026-11-22).
  PERFORM begin_change_set('red_publicer_udgave', format('Publicerede udgave %s', p_source_id), NULL, NULL);
  UPDATE person p SET staged = false
  WHERE p.staged = true
    AND (EXISTS (SELECT 1 FROM person_external_id pei
                 WHERE pei.person_id = p.id AND pei.source_id = p_source_id)
      OR EXISTS (SELECT 1 FROM family_member fm1
                 JOIN family_member fm2 ON fm2.family_id = fm1.family_id
                 JOIN person_external_id pei ON pei.person_id = fm2.person_id
                   AND pei.source_id = p_source_id
                 WHERE fm1.person_id = p.id));
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN jsonb_build_object('publiceret_source', p_source_id, 'personer_afstaget', v_n);
END $function$;

-- public.red_reimport_batch_result(uuid,uuid)
CREATE OR REPLACE FUNCTION public.red_reimport_batch_result(p_authorization_id uuid, p_batch_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_authorization private.reimport_authorization%ROWTYPE;
  v_batch private.reimport_batch%ROWTYPE;
  v_actor uuid;
  v_expected_person_creates bigint;
  v_person_create_count bigint;
  v_valid_person_create_count bigint;
  v_distinct_record_key_count bigint;
  v_distinct_element_id_count bigint;
  v_distinct_person_id_count bigint;
  v_expected_source_evidence bigint;
  v_expected_legacy_migrations bigint; v_expected_clause_evidence bigint; v_expected_interpretation_proposals bigint; v_expected_clause_revisions bigint; v_expected_relation_personas bigint; v_expected_relation_person_creates bigint; v_expected_relation_dispositions bigint; v_expected_source_text_revisions bigint; v_expected_publication_personas bigint; v_expected_publication_identities bigint; v_expected_record_personas bigint; v_expected_structure_creates bigint; v_expected_record_persona_creates bigint; v_expected_header_evidences bigint; v_expected_record_placements bigint;
  v_authorized_element_count bigint;
  v_person_id_map jsonb;
  v_discovered_source_id bigint;
  v_discovered_profile_id text;
  v_discovered_auth_source_id bigint;
  v_discovered_auth_profile_id text;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN
    RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED';
  END IF;
  v_actor:=private.require_reimport_writer_editor();
  SELECT source_id,profile_id INTO v_discovered_source_id,v_discovered_profile_id
    FROM private.reimport_batch WHERE id=p_batch_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID'; END IF;
  SELECT source_id,profile_id INTO v_discovered_auth_source_id,v_discovered_auth_profile_id
    FROM private.reimport_authorization WHERE id=p_authorization_id;
  IF NOT FOUND OR v_discovered_auth_source_id IS DISTINCT FROM v_discovered_source_id OR v_discovered_auth_profile_id IS DISTINCT FROM v_discovered_profile_id THEN RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID'; END IF;
  PERFORM private.lock_reimport_writer(v_discovered_source_id,v_discovered_profile_id);
  SELECT * INTO v_authorization FROM private.reimport_authorization WHERE id=p_authorization_id FOR UPDATE;
  IF NOT FOUND OR v_authorization.operation<>'reimport'
     OR v_authorization.status<>'consumed' OR v_authorization.principal_id<>v_actor THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  SELECT * INTO v_batch FROM private.reimport_batch WHERE id=p_batch_id FOR UPDATE;
  IF NOT FOUND
     OR v_batch.source_id IS DISTINCT FROM v_discovered_source_id
     OR v_batch.profile_id IS DISTINCT FROM v_discovered_profile_id
     OR v_authorization.source_id IS DISTINCT FROM v_discovered_auth_source_id
     OR v_authorization.profile_id IS DISTINCT FROM v_discovered_auth_profile_id
     OR v_batch.principal_id<>v_actor
     OR v_batch.source_id<>v_authorization.source_id
     OR v_batch.profile_id<>v_authorization.profile_id
     OR v_batch.profile_sha256<>v_authorization.profile_sha256
     OR v_batch.manifest_sha256<>v_authorization.manifest_sha256
     OR v_batch.preview_sha256<>v_authorization.preview_sha256 THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  IF v_batch.status='open' THEN
    IF v_batch.authorization_id<>v_authorization.id THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
    END IF;
    RETURN jsonb_build_object('batch_id',v_batch.id,'status','open','replayed',false,'person_id_map','{}'::jsonb) || private.relation_batch_results(v_batch.id);
  END IF;
  IF v_batch.status<>'finalized' OR v_batch.finalized_at IS NULL
     OR v_batch.observed_counts IS DISTINCT FROM v_batch.expected_counts
     OR jsonb_typeof(v_batch.expected_counts)<>'object'
     OR coalesce(v_batch.expected_counts->>'person_creates','') !~ '^[0-9]+$'
     OR coalesce(v_batch.expected_counts->>'source_evidence','') !~ '^[0-9]+$'
     OR (v_batch.expected_counts ? 'legacy_migrations' AND (jsonb_typeof(v_batch.expected_counts->'legacy_migrations')<>'number' OR coalesce(v_batch.expected_counts->>'legacy_migrations','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'clause_evidence' AND (jsonb_typeof(v_batch.expected_counts->'clause_evidence')<>'number' OR coalesce(v_batch.expected_counts->>'clause_evidence','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'interpretation_proposals' AND (jsonb_typeof(v_batch.expected_counts->'interpretation_proposals')<>'number' OR coalesce(v_batch.expected_counts->>'interpretation_proposals','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'clause_revisions' AND (jsonb_typeof(v_batch.expected_counts->'clause_revisions')<>'number' OR coalesce(v_batch.expected_counts->>'clause_revisions','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'relation_personas' AND (jsonb_typeof(v_batch.expected_counts->'relation_personas')<>'number' OR coalesce(v_batch.expected_counts->>'relation_personas','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'relation_person_creates' AND (jsonb_typeof(v_batch.expected_counts->'relation_person_creates')<>'number' OR coalesce(v_batch.expected_counts->>'relation_person_creates','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'relation_dispositions' AND (jsonb_typeof(v_batch.expected_counts->'relation_dispositions')<>'number' OR coalesce(v_batch.expected_counts->>'relation_dispositions','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'source_text_revision' AND (jsonb_typeof(v_batch.expected_counts->'source_text_revision')<>'number' OR coalesce(v_batch.expected_counts->>'source_text_revision','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'publication_personas' AND (jsonb_typeof(v_batch.expected_counts->'publication_personas')<>'number' OR coalesce(v_batch.expected_counts->>'publication_personas','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'publication_identities' AND (jsonb_typeof(v_batch.expected_counts->'publication_identities')<>'number' OR coalesce(v_batch.expected_counts->>'publication_identities','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'record_personas' AND (jsonb_typeof(v_batch.expected_counts->'record_personas')<>'number' OR coalesce(v_batch.expected_counts->>'record_personas','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'structure_create' AND (jsonb_typeof(v_batch.expected_counts->'structure_create')<>'number' OR coalesce(v_batch.expected_counts->>'structure_create','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'record_persona_create' AND (jsonb_typeof(v_batch.expected_counts->'record_persona_create')<>'number' OR coalesce(v_batch.expected_counts->>'record_persona_create','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'header_evidence' AND (jsonb_typeof(v_batch.expected_counts->'header_evidence')<>'number' OR coalesce(v_batch.expected_counts->>'header_evidence','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'record_placement' AND (jsonb_typeof(v_batch.expected_counts->'record_placement')<>'number' OR coalesce(v_batch.expected_counts->>'record_placement','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(v_batch.expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_batch.expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas','structure_create','record_persona_create','header_evidence','record_placement')) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  v_expected_person_creates:=(v_batch.expected_counts->>'person_creates')::bigint;
  v_expected_source_evidence:=(v_batch.expected_counts->>'source_evidence')::bigint;
  v_expected_legacy_migrations:=coalesce((v_batch.expected_counts->>'legacy_migrations')::bigint,0);
  v_expected_clause_evidence:=coalesce((v_batch.expected_counts->>'clause_evidence')::bigint,0);
  v_expected_interpretation_proposals:=coalesce((v_batch.expected_counts->>'interpretation_proposals')::bigint,0);
  v_expected_clause_revisions:=coalesce((v_batch.expected_counts->>'clause_revisions')::bigint,0);
  v_expected_relation_personas:=coalesce((v_batch.expected_counts->>'relation_personas')::bigint,0);
  v_expected_relation_person_creates:=coalesce((v_batch.expected_counts->>'relation_person_creates')::bigint,0);
  v_expected_relation_dispositions:=coalesce((v_batch.expected_counts->>'relation_dispositions')::bigint,0);
  v_expected_source_text_revisions:=coalesce((v_batch.expected_counts->>'source_text_revision')::bigint,0);
  v_expected_publication_personas:=coalesce((v_batch.expected_counts->>'publication_personas')::bigint,0);
  v_expected_publication_identities:=coalesce((v_batch.expected_counts->>'publication_identities')::bigint,0);
  v_expected_record_personas:=coalesce((v_batch.expected_counts->>'record_personas')::bigint,0);
  v_expected_structure_creates:=coalesce((v_batch.expected_counts->>'structure_create')::bigint,0);
  v_expected_record_persona_creates:=coalesce((v_batch.expected_counts->>'record_persona_create')::bigint,0);
  v_expected_header_evidences:=coalesce((v_batch.expected_counts->>'header_evidence')::bigint,0);
  v_expected_record_placements:=coalesce((v_batch.expected_counts->>'record_placement')::bigint,0);
  SELECT count(*) INTO v_authorized_element_count FROM jsonb_object_keys(v_authorization.authorized_elements);
  IF v_authorized_element_count<>(v_expected_person_creates+v_expected_source_evidence+v_expected_legacy_migrations+v_expected_clause_evidence+v_expected_interpretation_proposals+v_expected_clause_revisions+v_expected_relation_personas+v_expected_relation_person_creates+v_expected_relation_dispositions+v_expected_source_text_revisions+v_expected_publication_personas+v_expected_publication_identities+v_expected_record_personas+v_expected_structure_creates+v_expected_record_persona_creates+v_expected_header_evidences+v_expected_record_placements)
     OR EXISTS(SELECT 1 FROM jsonb_each(v_authorization.authorized_elements) item
                WHERE jsonb_typeof(item.value)<>'object'
                   OR (item.key !~ '^person-create:' AND item.key !~ '^source-evidence:' AND item.key !~ '^legacy-migration:' AND item.key !~ '^clause-evidence:' AND item.key !~ '^interpretation-proposal:' AND item.key !~ '^clause-revision:' AND item.key !~ '^relation-persona:' AND item.key !~ '^relation-person-create:' AND item.key !~ '^relation-disposition:' AND item.key !~ '^source-text-revision:' AND item.key !~ '^publication-persona:' AND item.key !~ '^publication-identity:' AND item.key !~ '^record-persona:' AND item.key !~ '^structure-create:' AND item.key !~ '^record-persona-create:' AND item.key !~ '^header-evidence:' AND item.key !~ '^record-placement:'))
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_authorization.authorized_elements) key
                LEFT JOIN private.reimport_event event ON event.batch_id=v_batch.id AND event.element_id=key
                WHERE event.id IS NULL)
     OR EXISTS(SELECT 1 FROM private.reimport_event event
                LEFT JOIN jsonb_object_keys(v_authorization.authorized_elements) key ON key=event.element_id
                WHERE event.batch_id=v_batch.id AND event.operation IN ('person_create','source_evidence','legacy_migration','clause_evidence','interpretation_proposal','clause_revision','relation_persona','relation_person_create','relation_disposition','source_text_revision','publication_persona','publication_identity','record_persona','structure_create','record_persona_create','header_evidence','record_placement') AND key IS NULL) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  SELECT count(*),
    count(*) FILTER (WHERE e.source_record_key IS NOT NULL AND e.source_record_key<>''
      AND e.canonical_person_id IS NOT NULL AND e.canonical_person_id>0
      AND e.element_id='person-create:'||e.source_record_key
      AND e.payload->>'source_record_key'=e.source_record_key),
    count(DISTINCT e.source_record_key),count(DISTINCT e.element_id),count(DISTINCT e.canonical_person_id),
    coalesce(jsonb_object_agg(e.source_record_key,e.canonical_person_id ORDER BY e.element_id),'{}'::jsonb)
  INTO v_person_create_count,v_valid_person_create_count,v_distinct_record_key_count,
    v_distinct_element_id_count,v_distinct_person_id_count,v_person_id_map
  FROM private.reimport_event e
  WHERE e.batch_id=v_batch.id AND e.operation='person_create';
  IF v_person_create_count<>v_expected_person_creates
     OR v_valid_person_create_count<>v_person_create_count
     OR v_distinct_record_key_count<>v_person_create_count
     OR v_distinct_element_id_count<>v_person_create_count
     OR v_distinct_person_id_count<>v_person_create_count THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_BATCH_RESULT_INVALID';
  END IF;
  RETURN jsonb_build_object('batch_id',v_batch.id,'status','finalized','replayed',true,'person_id_map',v_person_id_map) || private.relation_batch_results(v_batch.id);
END $function$;

-- public.red_slet_person_helt(bigint,text)
CREATE OR REPLACE FUNCTION public.red_slet_person_helt(p_person_id bigint, p_preview_sha256 text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_laas jsonb; v_nu jsonb; v_historik jsonb; v_plan jsonb; v_preview jsonb; v_delete jsonb;
  v_saet bigint[]; v_saet_nu bigint[]; v_medier bigint[]; v_medier_nu bigint[]; v_people bigint[]; v_deleted jsonb;
  v_source bigint; v_prof record; r record; v_persona uuid; v_sted text; v_handling text; v_art text; v_rest boolean;
  v_storage int; v_personas int:=0; v_pk_pred text; v_schema text; v_table text;
BEGIN
  PERFORM set_config('lock_timeout','5s',true);
  -- Review 37 P9: ingen statement_timeout her. PostgreSQL binder tidsgrænsen ved sætningens start, så en set_config
  -- inde i funktionen virker ikke på det kald, der allerede kører. Grænsen er kalderens rolle-statement_timeout
  -- (redaktøren 8 s via PostgREST); store profiler over 8 s står i backloggen (docs/decisions.md).
  -- Rollegate FØRST, også før kontraktlåsen og alle eksistens-/fremmed-sæt-læsninger.
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF btrim(coalesce(current_setting('app.change_set_id',true),''))<>'' THEN RAISE EXCEPTION 'PURGE_FREMMED_CHANGE_SET'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  -- L1: delt kontraktlås. Gaten ovenfor læser ingen slette-/identitetstilstand.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  -- L1b (steder fase 3): stedstrukturens lås lige efter kontraktlåsen og før planen beregnes, så ingen flytning,
  -- sammenlægning eller fortrydelse ændrer P's koblinger (fact_stedform) mellem preview-hash og sletning. Sletningen tager
  -- ikke daa-fortryd-slet; låsen kræver blot, at kontraktlåsen holdes (L1).
  PERFORM private.steder_struktur_laas();
  -- L2: rolle og fremmed sæt er allerede kontrolleret uden person-opslag før gaten.
  -- L3
  v_laas:=private.person_purge_laasemaengder(p_person_id);
  -- L4
  FOR v_prof IN SELECT * FROM jsonb_to_recordset(v_laas->'profiles') p(source_id bigint,profile_id text)
    ORDER BY source_id,profile_id COLLATE "C" LOOP
    PERFORM private.lock_reimport_writer(v_prof.source_id,v_prof.profile_id);
  END LOOP;
  -- L5
  FOR v_source IN SELECT value::bigint FROM jsonb_array_elements_text(v_laas->'sources') ORDER BY value::bigint LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  END LOOP;
  -- L5b: source_record FOR UPDATE før personas og change_set.
  PERFORM 1 FROM private.source_record WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'records'))
    ORDER BY id FOR UPDATE;
  -- L6
  PERFORM 1 FROM private.source_persona WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM private.source_persona_identity WHERE source_persona_id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY source_persona_id FOR UPDATE;
  -- L6b: R31, ALLE helt slettede sæt, også publiceringssæt. Samme orden som K5.
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet
    FROM private.person_purge_historik(p_person_id) h WHERE h.tabel='change_set';
  PERFORM 1 FROM public.change_set WHERE id=ANY(v_saet) ORDER BY id FOR UPDATE;
  -- L7
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM private.guard_identity_mutation_snapshot();
  -- L8: må IKKE styrkes (D-1).
  LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE;
  -- L9
  PERFORM 1 FROM public.source s JOIN public.person_external_id pei ON pei.source_id=s.id
    WHERE pei.person_id=p_person_id ORDER BY s.id,pei.source_id FOR UPDATE OF s,pei;
  -- L10
  SELECT array_agg(DISTINCT id ORDER BY id) INTO v_people FROM (
    SELECT p_person_id id UNION SELECT CASE WHEN subjekt_id=p_person_id THEN objekt_id ELSE subjekt_id END
    FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
      AND (subjekt_id=p_person_id OR objekt_id=p_person_id)) q;
  -- En anden sletning kan være committet mens vi ventede.
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  PERFORM private.lock_identity_people(v_people);
  -- L11
  PERFORM private.lock_family_rows(ARRAY[p_person_id]);
  -- L11b: planens md-mængde + de medier, der låses (NY-E); media FOR UPDATE i id-orden efter personer og familier.
  -- Historik påvirker hverken md eller NY-E; den autoritative plan med låst historik beregnes i L12.
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier
    FROM private.person_purge_plan_fra_historik(p_person_id,'[]'::jsonb) p WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  PERFORM 1 FROM public.media WHERE id=ANY(v_medier) ORDER BY id FOR UPDATE;
  -- L12: genberegn alle mængder; tag ALDRIG en ny, sent opdaget lås.
  v_nu:=private.person_purge_laasemaengder(p_person_id);
  SELECT coalesce(jsonb_agg(to_jsonb(h)),'[]'::jsonb) INTO v_historik FROM private.person_purge_historik(p_person_id) h;
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet_nu
    FROM jsonb_to_recordset(v_historik) h(tabel text,pk jsonb) WHERE h.tabel='change_set';
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan_fra_historik(p_person_id,v_historik) p;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier_nu
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  IF NOT v_nu <@ v_laas OR NOT v_saet_nu <@ v_saet OR NOT v_medier_nu <@ v_medier THEN
    RAISE EXCEPTION 'PURGE_LOCKSET_DRIFT';
  END IF;
  -- L13: låst historik og autoritativ plan fra L12 genbruges til preview/manifest/DML.
  v_preview:=private.person_purge_preview_fra_plan(p_person_id,v_plan);
  IF v_preview->>'sha256' IS DISTINCT FROM p_preview_sha256 THEN RAISE EXCEPTION 'PURGE_PREVIEW_AENDRET'; END IF;
  IF jsonb_array_length(v_preview->'blokeringer')>0 THEN
    RAISE EXCEPTION 'PURGE_BLOKERET: %',v_preview->'blokeringer'->0->>'art';
  END IF;

  -- Fase 1: bevis for ALLE slet-/nulstil-/loesn-rækker. State-pk er Task 6's præcise kontrakt.
  INSERT INTO private.person_purge_manifest(xid,backend_pid,person_id,tabel,pk,grund,forrige_version)
  SELECT pg_current_xact_id(),pg_backend_pid(),p_person_id,p.tabel,
    CASE WHEN p.tabel='private.source_persona_identity' THEN jsonb_build_object('source_persona_id',p.pk->'source_persona_id') ELSE p.pk END,
    coalesce(p.grund,'historik'),(p.ekstra->>'forrige_version')::int
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,grund text,ekstra jsonb)
    WHERE p.handling IN ('slet','nulstil','loesn');
  SELECT coalesce(jsonb_object_agg(tabel,pks),'{}'::jsonb) INTO v_delete FROM (
    SELECT tabel,jsonb_agg(pk) pks FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
    WHERE handling='slet' GROUP BY tabel) q;
  -- Fase 2a-2l: afledte kvitteringer før promotions, events før state, mål stadig levende.
  DELETE FROM private.text_revision_reconciliation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.text_revision_reconciliation') p);
  DELETE FROM private.relation_reopen t WHERE t.to_interpretation_id IN (SELECT (p->>'to_interpretation_id')::uuid FROM jsonb_array_elements(v_delete->'private.relation_reopen') p);
  DELETE FROM private.interpretation_promotion t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.interpretation_promotion') p);
  DELETE FROM private.identity_control_parent_event t WHERE (t.card_id,t.seq) IN (SELECT (p->>'card_id')::uuid,(p->>'seq')::integer FROM jsonb_array_elements(v_delete->'private.identity_control_parent_event') p);
  DELETE FROM private.identity_control_parent_card t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.identity_control_parent_card') p);
  DELETE FROM private.reimport_name_completion_result t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.reimport_name_completion_result') p);
  DELETE FROM private.reimport_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_event') p);
  DELETE FROM private.reimport_case_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_case_event') p);
  DELETE FROM private.legacy_placement_disposition t WHERE (t.person_id,t.source_id,t.version) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint,(p->>'version')::integer FROM jsonb_array_elements(v_delete->'private.legacy_placement_disposition') p);
  DELETE FROM private.source_persona_identity_candidate t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_candidate') p);
  DELETE FROM private.source_persona_identity_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_event') p);
  DELETE FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT (p->>'source_persona_id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p);
  -- Fase 2m / Q7: version n+1, ingen genbrug af gamle event-id’er.
  FOR v_persona IN SELECT (p->>'source_persona_id')::uuid
    FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p ORDER BY 1 LOOP
    PERFORM private.decide_source_persona_identity(v_persona,NULL,0,'rejected','{"reason":"not_a_person"}'::jsonb,'person_purge');
    v_personas:=v_personas+1;
  END LOOP;
  -- Fase 3a-3d: bryd publiceringens FK-cirkel før event-/binding-sletning.
  UPDATE private.narrative_legacy_publication t SET latest_event_id=NULL WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_publication_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_publication_event') p);
  DELETE FROM private.narrative_legacy_publication t WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_record_publication t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_record_publication') p);
  -- Fase 4: børn eksplicit før forældre; alle id’er kommer fra det manifesterede sæt.
  DELETE FROM public.feed_pin t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'feed_pin') p);
  DELETE FROM public.bookmark t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'bookmark') p);
  DELETE FROM public.suggestion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'suggestion') p);
  DELETE FROM private.entity_description_source t WHERE (t.description_id,t.source_record_id) IN (SELECT (p->>'description_id')::bigint,(p->>'source_record_id')::uuid FROM jsonb_array_elements(v_delete->'private.entity_description_source') p);
  DELETE FROM public.entity_description t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'entity_description') p);
  DELETE FROM public.story_kilde t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story_kilde') p);
  DELETE FROM public.story t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story') p);
  -- Fase 5: alle slettede hændelser før andre hændelsers løsnede ankre.
  DELETE FROM public.haendelse t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'haendelse') p);
  UPDATE public.haendelse t SET
    fact_id=CASE WHEN (p.ekstra->>'fact_id')::boolean THEN NULL ELSE t.fact_id END,
    relation_id=CASE WHEN (p.ekstra->>'relation_id')::boolean THEN NULL ELSE t.relation_id END
  FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,ekstra jsonb)
  WHERE p.tabel='haendelse' AND p.handling='loesn' AND t.id=(p.pk->>'id')::bigint;
  -- S31: FK SET NULL løser story-ankrene i fase 5-8; ingen andre kolonner ændres.
  -- Fase 6: korrektionsjournalen før assertion (FK); citation → conclusion → assertion.
  DELETE FROM public.paastand_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'paastand_korrektion') p);
  DELETE FROM public.citation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'citation') p);
  DELETE FROM public.conclusion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'conclusion') p);
  DELETE FROM public.assertion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'assertion') p);
  DELETE FROM public.import_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'import_korrektion') p);
  DELETE FROM public.note t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'note') p);
  -- Fase 7-8: tekst-mentions fjernes af tekstens egne triggere; relation før fact.
  DELETE FROM public.narrative t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'narrative') p);
  DELETE FROM public.relation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'relation') p);
  -- Steder fase 3 (NY-F): koblingerne eksplicit før faktummet (ikke kun ved ON DELETE CASCADE); formen står.
  DELETE FROM public.fact_stedform t WHERE t.fact_id IN (SELECT (p->>'fact_id')::bigint FROM jsonb_array_elements(v_delete->'fact_stedform') p);
  DELETE FROM public.fact t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'fact') p);
  -- Fase 9: indholdsadresserede stier uden person-id, før medier/varianter slettes.
  INSERT INTO private.person_purge_udbakke(bucket,sti)
  SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL
    ON CONFLICT(bucket,sti) DO NOTHING;
  -- Antal unikke stier i denne sletning, også hvis en sti allerede ventede i udbakken.
  SELECT count(*) INTO v_storage FROM (SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL) paths;
  DELETE FROM public.media_variant t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media_variant') p);
  DELETE FROM public.media t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media') p);
  -- NY-E (review 37 P1+P2): bevarede medier, en ikke-offentlig P var afbildet på, mister frigivelsen; en redaktør må
  -- frigive dem igen. Låst i L11b. Intet sæt er åbent, så log_change skriver intet: intet spor af P i historikken.
  UPDATE public.media t SET maa_publiceres=false
    WHERE t.maa_publiceres AND t.id IN (SELECT (p.pk->>'id')::bigint
      FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling='skjul');
  -- Fase 10: external-id/conclusion-regen før karantænen. Profiler beholder brugerkontoen (R15).
  UPDATE public.profiles t SET reventlow_person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='profiles' AND p.handling='nulstil');
  DELETE FROM public.person_external_id t WHERE (t.person_id,t.source_id) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint FROM jsonb_array_elements(v_delete->'person_external_id') p);
  DELETE FROM public.family_member t WHERE (t.family_id,t.person_id,t.rolle) IN (SELECT (p->>'family_id')::bigint,(p->>'person_id')::bigint,(p->>'rolle')::text FROM jsonb_array_elements(v_delete->'family_member') p);
  DELETE FROM public.family t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'family') p);
  DELETE FROM public.person_slaegt_membership t WHERE (t.person_id,t.slaegt_id) IN (SELECT (p->>'person_id')::bigint,(p->>'slaegt_id')::bigint FROM jsonb_array_elements(v_delete->'person_slaegt_membership') p);
  DELETE FROM public.person_lineage_membership t WHERE (t.person_id,t.lineage_id) IN (SELECT (p->>'person_id')::bigint,(p->>'lineage_id')::bigint FROM jsonb_array_elements(v_delete->'person_lineage_membership') p);
  DELETE FROM public.slaegtsnavn_karantaene t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'slaegtsnavn_karantaene') p);
  -- Fase 11-13: person og dernæst historik. Ét DELETE af sæt håndterer self-FK ved statement-slut.
  DELETE FROM private.person_create_receipt t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'private.person_create_receipt') p);
  DELETE FROM public.person t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'person') p);
  DELETE FROM public.change_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_event') p);
  DELETE FROM public.change_set t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_set') p);

  -- Forløb 7a: ingen slettet række tilbage. Indekseret PK-join; S10 sammenligner også det GAMLE mål,
  -- fordi den nye, afviste state-række bevidst har samme persona-PK. Manifestet er stadig til stede.
  FOR r IN SELECT DISTINCT p.tabel FROM jsonb_to_recordset(v_plan) p(tabel text,handling text) WHERE p.handling='slet' LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    SELECT string_agg(format('t.%1$I=k.%1$I',a.attname),' AND ' ORDER BY u.ord) INTO v_pk_pred
      FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=u.attnum
      WHERE c.conrelid=to_regclass(format('%I.%I',v_schema,v_table)) AND c.contype='p';
    IF v_pk_pred IS NULL THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM jsonb_array_elements($1->$2) d
      CROSS JOIN LATERAL jsonb_populate_record(NULL::%I.%I,d) k
      JOIN %I.%I t ON %s WHERE to_jsonb(t) @> d)',v_schema,v_table,v_schema,v_table,v_pk_pred)
      INTO v_rest USING v_delete,r.tabel;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.media m JOIN jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      ON p.tabel='media' AND p.handling='skjul' AND p.pk=jsonb_build_object('id',m.id) WHERE m.maa_publiceres) THEN
    RAISE EXCEPTION 'PURGE_REST: NY-E';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('typ',tabel,'id',(pk->>'id')::bigint)),'[]'::jsonb) INTO v_deleted
    FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid()
      AND tabel IN ('person','family','fact','relation','media');
  -- Forløb 7b: INVENTARETS polymorfe kolonnepar, ikke blot P. Også en sen række på et slettet fact/relation/family/media.
  -- Tilladte historiske/id-rester er navngivet: S11c, S23b, S41b, S43b, S45b, S46, S48,
  -- S49c, S50, NY-C, S57 ligger i evidence/arrays/tekst eller bogens lag, ikke i levende polymorfe ender.
  -- S32c og S39c peger på BEVAREDE familier. S52b er den eneste eksplicitte undtagelse nedenfor:
  -- bevarede change_set må stadig have subjekt_type=person, subjekt_id=P (kun historisk id).
  FOR r IN
    WITH cols AS MATERIALIZED (SELECT DISTINCT i.tabel,c FROM private.person_purge_inventar() i CROSS JOIN LATERAL unnest(i.kolonner) c)
    SELECT DISTINCT ON (i.tabel,c.c) i.sted,i.tabel,c.c AS type_col,regexp_replace(c.c,'_type$','_id') AS id_col
      FROM private.person_purge_inventar() i JOIN cols c ON c.tabel=i.tabel
      WHERE c.c ~ '_type$' AND EXISTS (SELECT 1 FROM cols k WHERE k.tabel=c.tabel AND k.c=regexp_replace(c.c,'_type$','_id'))
      ORDER BY i.tabel,c.c,i.sted COLLATE "C"
  LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I t JOIN jsonb_to_recordset($1) d(typ text,id bigint)
      ON lower(t.%I)=d.typ AND t.%I=d.id %s)',v_schema,v_table,r.type_col,r.id_col,
      CASE WHEN r.tabel='change_set' THEN 'WHERE NOT (d.typ=''person'' AND d.id=$2)' ELSE '' END)
      INTO v_rest USING v_deleted,p_person_id;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.sted; END IF;
  END LOOP;
  -- Den krævede EFTER-kontrol er en ny beregning; hash/manifest ovenfor genbrugte kun FØR-beregningen.
  -- plan-wrapperen materialiserer historik én gang, så begge tjek dækkes uden et separat historikkald.
  -- Restvindue: tekstskrivere låser ikke linkmål; et link kan stadig committe efter EFTER-kontrollen.
  SELECT p.sted,p.handling,CASE WHEN p.sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN p.sted IN ('S39b','S39f','S49d') THEN 'anden_promotion' ELSE 'link_i_tekst' END
    INTO v_sted,v_handling,v_art
    FROM private.person_purge_plan(p_person_id) p WHERE p.handling IN ('slet','blokér')
    ORDER BY (p.handling='blokér') DESC,p.sted COLLATE "C" LIMIT 1;
  IF FOUND THEN
    IF v_handling='blokér' THEN RAISE EXCEPTION 'PURGE_BLOKERET: %',v_art; END IF;
    RAISE EXCEPTION 'PURGE_REST: %',v_sted;
  END IF;
  DELETE FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid();
  RETURN jsonb_build_object('slettet',p_person_id,'storage_antal',v_storage,'personas_afvist',v_personas);
END
$function$;

-- public.red_slet_person_helt_preview(bigint)
CREATE OR REPLACE FUNCTION public.red_slet_person_helt_preview(p_person_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE v_plan jsonb;
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan(p_person_id) p;
  RETURN private.person_purge_preview_fra_plan(p_person_id,v_plan);
END
$function$;

-- 1b. 65725957's rettighedssæt på de 25 (kun hvor det afviger: alle andre bevares uændret, også rækkefølgen i ACL'en).
DO $l1b_ddl_fortryd_rettigheder$
DECLARE r record; g record; v_nu text; v_del text[];
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('private.creation_import_projektion()', ''),
    ('private.creation_import_tabelklasse()', ''),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', ''),
    ('private.kortred_7b_aaben(text,jsonb)', ''),
    ('private.person_purge_historik(bigint)', ''),
    ('private.person_purge_inventar()', ''),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)', ''),
    ('private.person_purge_preview_fra_plan(bigint,jsonb)', ''),
    ('private.person_purge_tilladt(text,jsonb)', ''),
    ('private.person_purge_undtagelser()', ''),
    ('private.reject_evidence_mutation()', ''),
    ('private.reject_narrative_publication_event_mutation()', ''),
    ('private.relation_binding_state(uuid)', ''),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)', ''),
    ('private.validate_reimport_writer_config(jsonb)', ''),
    ('public.red_begin_import_batch(uuid,uuid,text,text)', 'authenticated:EXECUTE'),
    ('public.red_begin_reimport(uuid,text,text)', 'authenticated:EXECUTE'),
    ('public.red_decide_interpretation(uuid,integer,text,jsonb)', 'authenticated:EXECUTE'),
    ('public.red_finalize_reimport(uuid)', 'authenticated:EXECUTE'),
    ('public.red_fortryd_change_set(bigint,boolean)', 'authenticated:EXECUTE'),
    ('public.red_publicer_personer(bigint[])', 'authenticated:EXECUTE'),
    ('public.red_publicer_udgave(bigint)', 'authenticated:EXECUTE'),
    ('public.red_reimport_batch_result(uuid,uuid)', 'authenticated:EXECUTE'),
    ('public.red_slet_person_helt(bigint,text)', 'authenticated:EXECUTE'),
    ('public.red_slet_person_helt_preview(bigint)', 'authenticated:EXECUTE')
  ) AS v(sig, acl) LOOP
    SELECT (SELECT coalesce(string_agg(CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END || ':' ||
                   x.privilege_type || CASE WHEN x.is_grantable THEN '*' ELSE '' END, ',' ORDER BY 1), '')
              FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x WHERE x.grantee <> p.proowner) INTO v_nu FROM pg_proc p WHERE p.oid = to_regprocedure(r.sig);
    CONTINUE WHEN v_nu = r.acl;
    FOR g IN SELECT DISTINCT x.grantee FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
              WHERE p.oid = to_regprocedure(r.sig) AND x.grantee <> p.proowner LOOP
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %s', r.sig,
                     CASE WHEN g.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(g.grantee::regrole::text) END);
    END LOOP;
    FOR g IN SELECT t FROM unnest(string_to_array(nullif(r.acl, ''), ',')) t LOOP
      v_del := string_to_array(rtrim(g.t, '*'), ':');
      EXECUTE format('GRANT %s ON FUNCTION %s TO %s%s', v_del[2], r.sig, v_del[1],
                     CASE WHEN right(g.t, 1) = '*' THEN ' WITH GRANT OPTION' ELSE '' END);
    END LOOP;
  END LOOP;
END
$l1b_ddl_fortryd_rettigheder$;

-- 2. reimport_event's operations-CHECK tilbage til 65725957's 20 operationer (validerer rækkerne; datavagten har sikret dem).
ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check;
ALTER TABLE private.reimport_event ADD CONSTRAINT reimport_event_operation_check CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,header_evidence,interpretation_proposal,legacy_migration,person_create,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,structure_create}'::text[])));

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
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_ACL: viewet ejes af %, ikke % — intet ændret', v_ejer::regrole, current_user USING ERRCODE = '55000';
  END IF;
  DROP VIEW private.reimport_1939_authorization;
  EXECUTE 'CREATE VIEW private.reimport_1939_authorization AS ' || ' SELECT id,
    operation,
    manifest_sha256,
    preview_sha256,
    database_identity,
    source_id,
    expected_counts,
    authorized_elements,
    principal_id,
    nonce,
    expires_at,
    status,
    consumed_at,
    created_at,
    profile_id,
    profile_sha256
   FROM private.reimport_authorization;';
  -- Fjern standardrettigheder, et nyt objekt måtte få, og læg de gamle på igen.
  FOR a IN SELECT DISTINCT x.grantee FROM pg_class c, aclexplode(c.relacl) x
            WHERE c.oid = 'private.reimport_1939_authorization'::regclass AND x.grantee <> c.relowner LOOP
    EXECUTE format('REVOKE ALL ON private.reimport_1939_authorization FROM %s',
                   CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(a.grantee::regrole::text) END);
  END LOOP;
  FOR a IN SELECT x.grantee, x.privilege_type, x.is_grantable
             FROM unnest(v_acl) t, aclexplode(ARRAY[t::aclitem]) x WHERE x.grantee <> v_ejer LOOP
    EXECUTE format('GRANT %s ON private.reimport_1939_authorization TO %s%s', a.privilege_type,
                   CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(a.grantee::regrole::text) END,
                   CASE WHEN a.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
  -- Var rettighederne skrevet ud før (ikke standard-NULL), så skriv dem ud igen (ejerens egne, uændret indhold).
  IF v_acl_eksplicit AND (SELECT relacl IS NULL FROM pg_class WHERE oid = 'private.reimport_1939_authorization'::regclass) THEN
    EXECUTE format('GRANT ALL ON private.reimport_1939_authorization TO %I', current_user);
  END IF;
  IF v_kom IS NOT NULL THEN EXECUTE format('COMMENT ON VIEW private.reimport_1939_authorization IS %L', v_kom); END IF;
  FOR a IN SELECT key, value FROM jsonb_each_text(v_kol) LOOP
    IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'private.reimport_1939_authorization'::regclass AND attname = a.key) THEN
      EXECUTE format('COMMENT ON COLUMN private.reimport_1939_authorization.%I IS %L', a.key, a.value);
    END IF;
  END LOOP;
  SELECT array_agg(x::text ORDER BY x::text) INTO v_ny FROM pg_class c, unnest(coalesce(c.relacl, acldefault('r', c.relowner))) x
   WHERE c.oid = 'private.reimport_1939_authorization'::regclass;
  IF v_ny IS DISTINCT FROM v_acl THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_ACL: viewets rettigheder % ≠ før %', v_ny, v_acl USING ERRCODE = '55000';
  END IF;
END
$l1b_ddl_fortryd_view$;
ALTER TABLE private.reimport_authorization DROP CONSTRAINT reimport_authorization_manifest_text_sha256_check;
ALTER TABLE private.reimport_authorization DROP COLUMN manifest_text_sha256;
ALTER TABLE private.reimport_authorization DROP COLUMN import_metadata;

-- 4. Blokkenes seks tabeller (tomme ifølge datavagten, afhængighederne kontrolleret). Uden CASCADE.
DROP TABLE private.creation_import_disposition;
DROP TABLE private.creation_import_fortrydelse_raekke;
DROP TABLE private.creation_import_fortrydelse;
DROP TABLE private.creation_import_godkendelse;
DROP TABLE private.creation_import_slettetilladelse;
DROP TABLE private.creation_import_udskudt;

-- 5. Kolonnerne på L0's tabeller (deres CHECK'e følger med; afhængighederne er kontrolleret i vagten).
ALTER TABLE private.creation_import DROP COLUMN publiceret_at;
ALTER TABLE private.creation_import DROP COLUMN koersel;
ALTER TABLE private.creation_import_batch DROP COLUMN koersel;

-- 6. Blokkenes 64 nye funktioner (uden CASCADE).
DROP FUNCTION private.aegteskab_markoerer(text);
DROP FUNCTION private.begin_import_kerne(uuid,uuid,text,text,boolean);
DROP FUNCTION private.begin_reimport_kerne(uuid,text,text);
DROP FUNCTION private.boerneklausul_binding_state(uuid);
DROP FUNCTION private.check_import_regel(uuid,bigint,integer,text,jsonb);
DROP FUNCTION private.creation_import_raekke(text,jsonb);
DROP FUNCTION private.creation_import_slettetilladte_tabeller();
DROP FUNCTION private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text);
DROP FUNCTION private.fact_create_har_sted(text);
DROP FUNCTION private.family_barn_ordinal(jsonb);
DROP FUNCTION private.family_create_payload_ok(text,jsonb,bigint);
DROP FUNCTION private.family_marriage_payload_ok(text,jsonb,bigint);
DROP FUNCTION private.foraeldre_par_vaerdi_ok(jsonb);
DROP FUNCTION private.import_daekning(uuid);
DROP FUNCTION private.import_fortryd_beregn(uuid);
DROP FUNCTION private.import_fortryd_entitet(text,bigint,integer);
DROP FUNCTION private.import_fortryd_personer(text,jsonb);
DROP FUNCTION private.import_fortryd_raekkefoelge();
DROP FUNCTION private.import_fortryd_saet(uuid);
DROP FUNCTION private.import_fortryd_slet_tabel(text);
DROP FUNCTION private.import_narrativer(uuid,boolean);
DROP FUNCTION private.import_overgang_guard(uuid,text,jsonb,text);
DROP FUNCTION private.import_overgang_laas(uuid,text);
DROP FUNCTION private.import_overgang_startstatus(text);
DROP FUNCTION private.import_personer(uuid);
DROP FUNCTION private.import_vielse_noegle(uuid);
DROP FUNCTION private.import_vindue_persontabeller();
DROP FUNCTION private.import_vindue_vurder(uuid,boolean);
DROP FUNCTION private.koen_titelord(text);
DROP FUNCTION private.kraev_egen_person(uuid,bigint);
DROP FUNCTION private.kraev_egen_persona(uuid,uuid);
DROP FUNCTION private.person_from_persona_graense(jsonb);
DROP FUNCTION private.person_from_persona_grundlag(text,integer[],boolean,integer);
DROP FUNCTION private.person_purge_findes(bigint);
DROP FUNCTION private.person_purge_spoegelsesfamilier(bigint);
DROP FUNCTION private.persona_aar_og_faktum(uuid);
DROP FUNCTION private.slettetilladelse_giv(text,jsonb);
DROP FUNCTION private.slettetilladelse_ryd();
DROP FUNCTION private.slettetilladelse_tilladt(text,jsonb);
DROP FUNCTION private.udskudte_fjern(uuid);
DROP FUNCTION private.udskudte_skriv(uuid);
DROP FUNCTION private.udskyd_partner(bigint,bigint,integer,text,uuid);
DROP FUNCTION private.validate_import_authorization_metadata(jsonb);
DROP FUNCTION public.red_apply_reimport_fact_create(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_family_create(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_family_marriage(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_identity_rule(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_import_activate(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_import_godkendelse(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_import_hide(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_import_reverse(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_interpretation_accept(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_koen_rule(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_membership_create(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_person_from_persona(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_spouse_create(uuid,text,jsonb);
DROP FUNCTION public.red_apply_reimport_spouse_name(uuid,text,jsonb);
DROP FUNCTION public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone,uuid,jsonb,text);
DROP FUNCTION public.red_begin_import_overgang(uuid,uuid,text,text);
DROP FUNCTION public.red_fortryd_import_preview(uuid);
DROP FUNCTION public.red_genaabn_import(uuid);
DROP FUNCTION public.red_import_daekning(uuid);
DROP FUNCTION public.red_import_skrevet(uuid);
DROP FUNCTION public.red_luk_import_vindue(uuid);

-- 7. Slutkontrol: 65725957's kroppe, rettigheder, SECURITY DEFINER, kommentarer, view og CHECK; ingen af blokkenes
--    objekter tilbage.
DO $l1b_ddl_fortryd_slut$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(format('%s: md5 %s/%s, search_path «%s»/«%s», rettigheder «%s»/«%s», security definer %s/%s, kommentar %s/%s, ejer %s',
                           e.sig, coalesce(n.md5, 'mangler'), e.md5, n.cfg, e.cfg, n.acl, e.acl, n.secdef, e.secdef, n.kom, e.kom, n.ejer), '; ')
    INTO v_afvig
    FROM (VALUES
    ('private.creation_import_projektion()', 'ee151c3922bd4b786f806a1983678853', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.creation_import_tabelklasse()', 'c7f3ce4aa7d51d239fc65bc0ac9f7364', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', 'f5d6f60beb8d03f92a1cecf874e88bff', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.kortred_7b_aaben(text,jsonb)', 'e4e986977290a4e1032ad73d50e791f7', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_historik(bigint)', 'a308e1960dfbc0c47082d39ef61eb9f7', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_inventar()', 'ba250e5d1fdb988412163f8cad00014c', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)', '89241a6ac819c898c96a93918b13945b', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_preview_fra_plan(bigint,jsonb)', 'b7f49b5c4d4bf1449ec25a0fa82e5515', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_tilladt(text,jsonb)', 'bc7bfeb491a444fb1fb5d26ec7c477fc', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.person_purge_undtagelser()', '6eb1b358000d7e1217e7e7f707541b4a', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.reject_evidence_mutation()', '77b4976586a9766e4cf76bdcfdedaf6b', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.reject_narrative_publication_event_mutation()', 'e4525e87966eb69c2176515ff1dde411', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.relation_binding_state(uuid)', '4d20097fbc8988e166a4253ad8d43b25', 'search_path=pg_catalog, public, private', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)', 'e44d78414f39ecf4db00557a8a5bde03', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('private.validate_reimport_writer_config(jsonb)', '6932b297f0e0113be5047b75be254c67', 'search_path=pg_catalog', '', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_begin_import_batch(uuid,uuid,text,text)', 'c661cb8aeb5bb12e10ec202ec784779d', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_begin_reimport(uuid,text,text)', '6cd182522164151870627f8e219d3684', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_decide_interpretation(uuid,integer,text,jsonb)', '7036a467ed02c33209909cf7407b9e15', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_finalize_reimport(uuid)', '1d73bc72dd370aa7305e03d469e78aad', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_fortryd_change_set(bigint,boolean)', '6395ab6ab3da56d5fb55f2d830f85e07', 'search_path=public', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_publicer_personer(bigint[])', 'dba0281fe1bb517aefafa189af736c25', 'search_path=public', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_publicer_udgave(bigint)', 'e592bc2eb71210c6b0efa6954bc957a8', 'search_path=public', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_reimport_batch_result(uuid,uuid)', '478305e4a7244fad6b9bc801c8974e2c', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_slet_person_helt(bigint,text)', '96755e876e0223e12d1f0230ff94742a', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e'),
    ('public.red_slet_person_helt_preview(bigint)', 'c8bcdd73bff6a35861a44d41f942b26c', 'search_path=pg_catalog, public, private', 'authenticated:EXECUTE', true, 'd41d8cd98f00b204e9800998ecf8427e')
    ) AS e(sig, md5, cfg, acl, secdef, kom)
    LEFT JOIN LATERAL (
      SELECT md5(p.prosrc) AS md5, coalesce(array_to_string(p.proconfig, ', '), '') AS cfg, (SELECT coalesce(string_agg(CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END || ':' ||
                   x.privilege_type || CASE WHEN x.is_grantable THEN '*' ELSE '' END, ',' ORDER BY 1), '')
              FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x WHERE x.grantee <> p.proowner) AS acl, p.prosecdef AS secdef,
             md5(coalesce(obj_description(p.oid, 'pg_proc'), '')) AS kom, p.proowner::regrole::text AS ejer,
             p.proowner = (SELECT oid FROM pg_roles WHERE rolname = current_user) AS egen
        FROM pg_proc p WHERE p.oid = to_regprocedure(e.sig)) n ON true
   WHERE n.md5 IS NULL OR n.md5 <> e.md5 OR n.cfg <> e.cfg OR n.acl <> e.acl OR n.secdef <> e.secdef OR n.kom <> e.kom
      OR NOT n.egen;
  IF v_afvig IS NULL AND md5(pg_get_viewdef('private.reimport_1939_authorization'::regclass)) <> 'c7fae2f967198ea0e3fc13d78fee709c' THEN v_afvig := 'viewet'; END IF;
  IF v_afvig IS NULL AND (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'reimport_event_operation_check'
                           AND conrelid = 'private.reimport_event'::regclass) IS DISTINCT FROM 'CHECK ((operation = ANY (''{activation,canonical_delta,clause_evidence,clause_revision,header_evidence,interpretation_proposal,legacy_migration,person_create,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,structure_create}''::text[])))' THEN v_afvig := 'operations-CHECK'; END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM pg_attribute WHERE NOT attisdropped AND (attrelid, attname) IN (
       ('private.creation_import'::regclass, 'publiceret_at'),
       ('private.creation_import'::regclass, 'koersel'),
       ('private.creation_import_batch'::regclass, 'koersel'),
       ('private.reimport_authorization'::regclass, 'manifest_text_sha256'),
       ('private.reimport_authorization'::regclass, 'import_metadata'))) THEN v_afvig := 'kolonner'; END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM unnest(ARRAY['creation_import_disposition', 'creation_import_fortrydelse_raekke', 'creation_import_fortrydelse', 'creation_import_godkendelse', 'creation_import_slettetilladelse', 'creation_import_udskudt']) t WHERE to_regclass('private.' || t) IS NOT NULL) THEN
    v_afvig := 'tabeller';
  END IF;
  IF v_afvig IS NULL AND EXISTS (SELECT 1 FROM unnest(ARRAY[
       'private.aegteskab_markoerer(text)',
       'private.begin_import_kerne(uuid,uuid,text,text,boolean)',
       'private.begin_reimport_kerne(uuid,text,text)',
       'private.boerneklausul_binding_state(uuid)',
       'private.check_import_regel(uuid,bigint,integer,text,jsonb)',
       'private.creation_import_raekke(text,jsonb)',
       'private.creation_import_slettetilladte_tabeller()',
       'private.decide_interpretation_core(uuid,integer,text,jsonb,uuid,text)',
       'private.fact_create_har_sted(text)',
       'private.family_barn_ordinal(jsonb)',
       'private.family_create_payload_ok(text,jsonb,bigint)',
       'private.family_marriage_payload_ok(text,jsonb,bigint)',
       'private.foraeldre_par_vaerdi_ok(jsonb)',
       'private.import_daekning(uuid)',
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
       'private.import_vielse_noegle(uuid)',
       'private.import_vindue_persontabeller()',
       'private.import_vindue_vurder(uuid,boolean)',
       'private.koen_titelord(text)',
       'private.kraev_egen_person(uuid,bigint)',
       'private.kraev_egen_persona(uuid,uuid)',
       'private.person_from_persona_graense(jsonb)',
       'private.person_from_persona_grundlag(text,integer[],boolean,integer)',
       'private.person_purge_findes(bigint)',
       'private.person_purge_spoegelsesfamilier(bigint)',
       'private.persona_aar_og_faktum(uuid)',
       'private.slettetilladelse_giv(text,jsonb)',
       'private.slettetilladelse_ryd()',
       'private.slettetilladelse_tilladt(text,jsonb)',
       'private.udskudte_fjern(uuid)',
       'private.udskudte_skriv(uuid)',
       'private.udskyd_partner(bigint,bigint,integer,text,uuid)',
       'private.validate_import_authorization_metadata(jsonb)',
       'public.red_apply_reimport_fact_create(uuid,text,jsonb)',
       'public.red_apply_reimport_family_create(uuid,text,jsonb)',
       'public.red_apply_reimport_family_marriage(uuid,text,jsonb)',
       'public.red_apply_reimport_identity_rule(uuid,text,jsonb)',
       'public.red_apply_reimport_import_activate(uuid,text,jsonb)',
       'public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
       'public.red_apply_reimport_import_hide(uuid,text,jsonb)',
       'public.red_apply_reimport_import_reverse(uuid,text,jsonb)',
       'public.red_apply_reimport_interpretation_accept(uuid,text,jsonb)',
       'public.red_apply_reimport_koen_rule(uuid,text,jsonb)',
       'public.red_apply_reimport_membership_create(uuid,text,jsonb)',
       'public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
       'public.red_apply_reimport_spouse_create(uuid,text,jsonb)',
       'public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
       'public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamp with time zone,uuid,jsonb,text)',
       'public.red_begin_import_overgang(uuid,uuid,text,text)',
       'public.red_fortryd_import_preview(uuid)',
       'public.red_genaabn_import(uuid)',
       'public.red_import_daekning(uuid)',
       'public.red_import_skrevet(uuid)',
       'public.red_luk_import_vindue(uuid)'
     ]) f WHERE to_regprocedure(f) IS NOT NULL) THEN
    v_afvig := 'nye funktioner';
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_DDL_FORTRYD_SLUT: kataloget er ikke 65725957''s: %', left(v_afvig, 1500) USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'L1B_DDL_FORTRYD_OK: 25 funktioner (krop, rettigheder, SECURITY DEFINER, kommentar), view, CHECK og kolonner som 65725957; 64 funktioner og 6 tabeller fjernet; tabellerne låst % ms indtil nu',
    round(extract(epoch FROM clock_timestamp() - current_setting('l1b.ddl_fortryd_laast')::timestamptz) * 1000);
END
$l1b_ddl_fortryd_slut$;

SET LOCAL lock_timeout = DEFAULT;
SET LOCAL statement_timeout = DEFAULT;
SET LOCAL search_path = DEFAULT;
