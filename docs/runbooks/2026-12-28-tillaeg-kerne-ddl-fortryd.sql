\set ON_ERROR_STOP on
-- Tilbagerulning af blokken tillaeg-kerne (db-migrations.sql, #883 opgave 4-11): de ældre kroppe og de to tabelregler kommer tilbage, og alt nyt fjernes: de nye
-- funktioner, tabellen private.tillaeg_udgivelse, statusvagten på private.creation_import og de to kolonner på private.creation_import_godkendelse. Skal
-- køres i ÉN transaktion (psql -1, eller tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne fortryd-ddl) af funktionernes ejer. Kan køres igen.
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   TK_FORTRYD_TRANSAKTION  filen køres uden for en transaktion; så ville hver sætning gælde for sig
--   TK_FORTRYD_DRIFT        en funktion eller en regel er hverken blokkens eller den gamle, eller kun en del af blokken findes; en senere ændring har rørt den
--   TK_FORTRYD_BRUGT        der er registreret, godkendt eller skrevet et tillæg, også hvis det er fortrudt siden: de gamle funktioner kender ikke dets
--                           spor. Vejen frem er en rettelse, aldrig en tilbagerulning
--
-- Kroppene, summerne, reglerne og listen over nye funktioner skrives af tools/tillaeg-kerne-ddl/synk.py; ret dem ikke her.
-- Kør ikke db-rls.sql fra en udgave med blokken bagefter, før blokken er lagt på igen.
SET LOCAL tillaeg_kerne.fortryd = 'i_transaktion';
DO $fortryd_transaktion$
BEGIN
  IF current_setting('tillaeg_kerne.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'TK_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1); intet er ændret' USING ERRCODE = '55000';
  END IF;
END
$fortryd_transaktion$;
SET LOCAL client_min_messages = warning;   -- ingen linje for hver funktion, der er væk, når filen køres igen
SET LOCAL lock_timeout = '300ms';
SET LOCAL statement_timeout = '30s';
DO $tk_fortryd_drift$
DECLARE r record; v_sum text; v_ny integer := 0; v_gammel integer := 0;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    -- SYNK summer
    ('private.assertion_binding_current(uuid)', '435a721710786cf13c4535976fbf7289', 'c185d2b0e17e0ed549603c8c86dfc2ba'),
    ('private.begin_import_kerne(uuid,uuid,text,text,boolean)', '31120acbb661252df762c67e48cc78b7', '5d0986960f51d34c9e0e5877220b99a5'),
    ('private.bogtekst_egen_liste(bigint)', '6afc8c1f84cbd75bb9869bb56e39cbdd', NULL),
    ('private.bogtekst_element_noegler(text,jsonb)', '183d2dae98ee133bc0d1866be09b707c', 'e89f337cfdfecf013a5fed0e503ff0f8'),
    ('private.bogtekst_faste_ord()', 'b0634ec962613e7a00b4e7e0acae73a2', 'dc9a08a99ffbaf735b4b131fe0ce473c'),
    ('private.bogtekst_fundliste(jsonb)', '0804017554523ce115989a1d3e348921', 'c5961d1df21e8908aa33124ab3cbf8e3'),
    ('private.bogtekst_fundsvar(jsonb)', 'ea0f722a86ae78f2cb50b6ecde1dbb53', NULL),
    ('private.bogtekst_import_aaben(uuid)', '9f782dcc69be3bb1f64ec1c12c618274', 'c62ad88535405e658298889c8145d7c4'),
    ('private.bogtekst_kildetekst_svar(bigint,uuid[],jsonb,uuid[],jsonb)', '9f7121014049b0b8af89ef104805cc0e', 'c3cf6601a3e0d825eb9668513b588c05'),
    ('private.bogtekst_kildetekst_visning(bigint,uuid[],jsonb,uuid[],jsonb,jsonb)', '8f6fa09e0ba284a9671be9fedefcd959', NULL),
    ('private.bogtekst_kontrol(bigint,uuid[],jsonb)', 'f1ff4d3fe2e5bf8d1babe6ce5df8f79d', '3db30232ec8b4f8dd70e066186b0ea69'),
    ('private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb)', 'aad04e301c0fc1a2bbb78aa42b2995a6', '642a2db629bc2573222c3d4ac4e83884'),
    ('private.bogtekst_linje_paa(jsonb,jsonb)', '66aefd16de087b3aa4322a8740ef4cdf', NULL),
    ('private.bogtekst_linjenoegle(jsonb)', '19bb1a7468d96269766c0949207fa030', NULL),
    ('private.bogtekst_linjetekst(jsonb)', '91365e1da2bfdfdde4a48eb6b436b83c', NULL),
    ('private.bogtekst_net_brudt(bigint,jsonb)', '5421f8815d03bb8ecae3ba462cfbf6c3', NULL),
    ('private.bogtekst_net_foer(bigint,uuid[],jsonb,jsonb,text[])', '2649442262344b7e366d5dd3e192148c', NULL),
    ('private.bogtekst_omfang(uuid[],uuid[],boolean)', '48e644aa16ab23b8299886731af6c9aa', '09391fdf85b039eb71da6ddb13f0eb14'),
    ('private.bogtekst_personaer(bigint)', '5dca3270f1750b66ca0f14de0a32a194', NULL),
    ('private.bogtekst_plan(uuid[],uuid[],jsonb)', 'a5d46b8a56e269c63f21dc8ec9b483c6', '1a4128f5a88220720af896c6f88666c1'),
    ('private.bogtekst_skal_besvares(bigint,uuid[],uuid[],jsonb,jsonb,jsonb,jsonb)', 'c191cc1ffdeb02a396baf503d7a5b72b', NULL),
    ('private.bogtekst_steder()', 'cc361edb79565b6735abe8c175376881', '0446c4fbc4ac507e66aafe153128e4cf'),
    ('private.bogtekst_stykker(uuid[])', '3c8493f64f9c68db666e3945af6809fd', NULL),
    ('private.bogtekst_tilbage(jsonb)', 'b51f1aa40f8ba29ca8a8c661574cfcb3', NULL),
    ('private.bogtekst_uden_profil(bigint)', '3b493de61417deca6fee22b57cf0b8f0', NULL),
    ('private.bogtekst_uden_profil_raekker(bigint)', '00b48ef555f5e8eef824ab632b04b1f5', NULL),
    ('private.bogtekst_ukendte_fund(jsonb,jsonb)', '403b48fa7a75f6a622a855959564db81', '847c91b59a1e456e5df3391adf0638c5'),
    ('private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[])', 'b004c9a2072989601e6a0360286bfb6a', '0c95d642606b909a2302efd9124aedd3'),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)', '344121d5eadde6af1cca5f1e0bab739d', '8beb87b8717761338cf0a67324634807'),
    ('private.check_tillaeg_regel(uuid,bigint,integer,jsonb)', 'e1712711ce441263420c22db512c536b', NULL),
    ('private.creation_import_projektion()', '8c6ef5c371cf425cbbd3934f09a88612', 'b18a9ca1de67249270f67f99ca193972'),
    ('private.creation_import_tabelklasse()', 'e7454fb538a8c326896eafed6dd2d320', '5e3c0b233e0382e80a2fc3db7e990380'),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', '46bedef73ac7aff0f765a2f061edcb18', 'a89fec956ab3b5435245bfcbfdf6d4f0'),
    ('private.family_event_binding_ok(uuid)', 'f12bb49704849940f0ef7a29e930511b', '95d651133bcef236971d21227680751f'),
    ('private.import_daekning(uuid)', 'd997860c36ba509c1e6b296b57875950', 'a03ab134916a74c563f5525078868bb0'),
    ('private.import_fortryd_beregn(uuid)', 'e7c78d7feb972149f359cb3d66b5088a', '2b8c5a3392ef383bf4fe6b93d4afe855'),
    ('private.import_fortryd_slet_tabel(text)', '5afb29571c03ea7a10ee276c08f7a9d0', '74458b6079fa5be92c4ad74ab6e5f46f'),
    ('private.import_tillaeg_config(uuid)', '87b5ea2121a3f0d00d8853d9f17732d7', NULL),
    ('private.lock_reimport_writer(bigint,text)', '36f2b18f21e27c6238be3bc2f1206a2f', 'e4c9cda4f886c65a80a552d0ded5a225'),
    ('private.person_purge_laasemaengder(bigint)', '6989bc3144f6b60ac3e9dd589eac97b2', 'dcd5bf52429fa40a27f884a14bf96f04'),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)', 'd30d31e028ebdfed24e9d5fdff58120f', '0da1de9fb7588ce78fa4ec6ea021787c'),
    ('private.person_purge_preview_fra_plan(bigint,jsonb,jsonb)', 'fbf3ecabcf18912bc2276caac1e198ce', '7d23204c17dea3e5e8eb3a555f28d8c9'),
    ('private.person_purge_tilladt(text,jsonb)', 'bca286aa3d13f61e2caa20d4fe4c2e4c', 'd841a95a6117faadad29d571553ad8aa'),
    ('private.person_purge_undtagelser()', '0f82ac258fdbf55e4663df7861cf4bd5', '2f4e06145917e246f063946e6c702d79'),
    ('private.tillaeg_andres_personaer(bigint,uuid[])', 'c3a257965b2e84ff69a19b19299031ff', NULL),
    ('private.tillaeg_batchprofil(uuid,text,bigint,text)', 'ccdd3e45a96b343cc80c672d44156129', NULL),
    ('private.tillaeg_bevis(uuid,text)', '78e290f40661713247a3d9171129eb33', NULL),
    ('private.tillaeg_config_ok(jsonb)', '8c8c7cd0200d86e11ae6b15e93f33514', NULL),
    ('private.tillaeg_daekning(uuid)', '50ab0eda2f55025d8dbe2c2cca1afa07', NULL),
    ('private.tillaeg_egne(uuid)', 'e4758fe5803dcb90b21b1ba87036f3c2', NULL),
    ('private.tillaeg_element_led(text)', 'd1e2f9cf43307d46d5a0ef3c708b373f', NULL),
    ('private.tillaeg_fakta_flere()', '0751c2e8536dfd84e101d26b2290cefd', NULL),
    ('private.tillaeg_floruit_personer(uuid)', '3bfe7dd4bc12d84f8c7cf94e567c7c77', NULL),
    ('private.tillaeg_forslag(bigint,uuid[],uuid)', '3265acf95640cb02d4cab0d21b9e7a99', NULL),
    ('private.tillaeg_fortryd_maal(uuid)', '8171f5f61a2b2168f015ffcc99303dff', NULL),
    ('private.tillaeg_forudsaetning(uuid)', '5c2b65168029684bdb2aefa878b63897', NULL),
    ('private.tillaeg_grunde()', 'f75fdb9202722d0008c87bfbea492af6', NULL),
    ('private.tillaeg_kontroller(uuid,uuid)', '641e14c013a81770b66d29fbecc2f934', NULL),
    ('private.tillaeg_kort_fortrudt(uuid,integer)', '5613841d8a677ce6f654f1049c74841f', NULL),
    ('private.tillaeg_kortkobling(uuid[])', 'ac92871c45d8ea94a78cea7590a2d131', NULL),
    ('private.tillaeg_kraev_noegler(bigint,jsonb)', 'f23ed98b1eac7cb754e3bbb51cf23e81', NULL),
    ('private.tillaeg_kraev_operationer(uuid,jsonb)', '813a543e06a14951d07d29cd41ded68f', NULL),
    ('private.tillaeg_kvittering_ok(jsonb,text[])', '01b67bbb0361e9da57496911e5606e06', NULL),
    ('private.tillaeg_kvittering_ord()', '8e71c84e28db96d9a468d2757b833146', NULL),
    ('private.tillaeg_maal_kontroller(jsonb)', '225c2c18402709d107ac10332e911574', NULL),
    ('private.tillaeg_maalraekker(jsonb,jsonb)', '548f38c4ee39ec945c1f99a41bc52b91', NULL),
    ('private.tillaeg_operationer()', '71e64e99035b384d09a1988ea792b49f', NULL),
    ('private.tillaeg_person_kobling(private.creation_import,uuid,bigint)', 'a89d37d035f769211d7ce56555d556ec', NULL),
    ('private.tillaeg_person_ok(uuid,bigint)', 'c1d14611aae27f65102127996be10a1b', NULL),
    ('private.tillaeg_praedikater()', 'e1693865910696c6d8146d2bb8d563da', NULL),
    ('private.tillaeg_status_vagt()', '6747a03d8d49a7f3f0c34e690a02c087', NULL),
    ('private.tillaeg_tilstand(jsonb,uuid)', '6d796069054dcf37a5fcf2a4bb9ba7b1', 'c611b8f8d9ca2190671fd2ba132fce66'),
    ('private.tillaeg_trin()', '4b802c33f0bb4fc8e2ce27b64c2cfc7f', NULL),
    ('private.tillaeg_trin_accept(private.creation_import,private.reimport_batch,text,jsonb)', '0fb596e2155a2364f2f160ce82a2abb6', NULL),
    ('private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb)', 'cbb9ac256bbbec48de7d507b01b86d4f', NULL),
    ('private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)', '8b52376fdd16676095e20dc46147474d', NULL),
    ('private.tillaeg_trin_person(private.creation_import,private.reimport_batch,text,jsonb)', 'dfd8dd83c3196fb5f514f0143b092a4c', NULL),
    ('private.tillaeg_trin_vielse(private.creation_import,private.reimport_batch,text,jsonb)', '97f2e04ebf07e296b6622a74bae12b6b', NULL),
    ('private.tillaeg_udgivelse_vagt()', '0d618ee1899ca0e6273a7a608d09ce77', NULL),
    ('private.tillaeg_vielse_promotion(uuid)', 'fd96cea1a207e91fcb21e6c6c5808b94', NULL),
    ('private.tillaeg_visning(bigint[],uuid)', '89b65ae63755f902c600406839f8126d', NULL),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)', '8339dcefb9d0e16c5316f328377da2fa', '7f6196d2408bed8154775d874f8e1e3d'),
    ('private.validate_reimport_writer_config(jsonb)', '1ff8623df84109d3e7afa31d0341a13e', '122b5b62576067716f6458488722f115'),
    ('public.red_apply_reimport_tillaeg(uuid,text,jsonb)', '51c669a78ccf05e0aae2684d2c8e9c53', NULL),
    ('public.red_authorize_import_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamptz,uuid,jsonb,text)', '479a98a8cded58962f9d109b143aeba5', '2c03076d8acaf75aa258ec8d72696a8f'),
    ('public.red_authorize_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamptz)', 'c3b44d2b18f37299452d76b29cc35ff5', 'a889d2bdf3bf2cf3ac844cd38fd9de06'),
    ('public.red_begin_reimport(uuid,text,text)', '4d0459dad2f3798c844d982e9a4b98b6', 'c12d08e0001606ce74d5cb763b937d4c'),
    ('public.red_create_import(text,bigint,jsonb)', '62990e71510075489b29d2cde57961d2', 'ee7c0f68ba5eae8e80fdbb05833d903c'),
    ('public.red_finalize_import_batch(uuid)', 'b72774a63596b9e8906ab1754f6d8930', 'ca2e1242d7a56f053190b5d2b5b46613'),
    ('public.red_finalize_reimport(uuid)', 'e11ef62079f0ed7f5e64624fbfa71faa', '417296b902c85e63b4e817f484033843'),
    ('public.red_genaabn_import(uuid)', '61578e10362dfceb21ef47c203766abc', 'd1adf875a0013e129e11e8522ff8e0e1'),
    ('public.red_reimport_batch_result(uuid,uuid)', 'b5e54fc329b406bb4f98c6e70038672e', '03db9a8d263e33a0ca7a2cce10d5868c'),
    ('public.red_slet_kildetekst(bigint,uuid[],uuid[],jsonb,text)', '8049ef5be372a4583b4741c29e85c6c4', '9d6cd3534103b030cb347cd3f5f916f5'),
    ('public.red_slet_person_helt_preview(bigint)', 'd958b75a86ab3760fb975b419dc6e277', '4e53759e79693a3f5c836ab8a6bc97fd'),
    ('public.red_slet_poster_uden_profil(bigint,text,integer)', 'ef274d56b81600d0b9194a8a4aa3185b', NULL),
    ('public.red_tillaeg_afslut(uuid)', '6f17c4de97a58827955663ef679fea55', NULL),
    ('public.red_tillaeg_laas(uuid,text,jsonb,jsonb,text,jsonb)', 'ca9a575331f464f365ea9df3469928c9', NULL),
    ('public.red_tillaeg_status(uuid,jsonb)', '89bc869a183c740e11bd3273540e3c04', '2d9ad336d98a67ce432bebadc70542de')
    -- SYNK SLUT summer
  ) x(sig, ny, gammel) LOOP
    v_sum := NULL;
    SELECT md5(p.prosrc) INTO v_sum FROM pg_proc p WHERE p.oid = to_regprocedure(r.sig);
    IF v_sum = r.ny THEN v_ny := v_ny + 1;
    ELSIF v_sum IS NOT DISTINCT FROM r.gammel THEN v_gammel := v_gammel + 1;
    ELSE RAISE EXCEPTION 'TK_FORTRYD_DRIFT: %', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    -- SYNK regler
    ('private.creation_import_disposition', 'creation_import_disposition_art_check', $def$CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text, 'vielse_konfidens'::text, 'samme_person'::text, 'forslag'::text])))$def$, $def$CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text, 'vielse_konfidens'::text, 'samme_person'::text])))$def$),
    ('private.reimport_event', 'reimport_event_operation_check', $def$CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,samme_som,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create,tillaeg}'::text[])))$def$, $def$CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,samme_som,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}'::text[])))$def$)
    -- SYNK SLUT regler
  ) x(tabel, navn, ny, gammel) LOOP
    v_sum := NULL;
    SELECT pg_get_constraintdef(k.oid) INTO v_sum FROM pg_constraint k WHERE k.conrelid = to_regclass(r.tabel) AND k.conname = r.navn;
    IF v_sum = r.ny THEN v_ny := v_ny + 1;
    ELSIF v_sum = r.gammel THEN v_gammel := v_gammel + 1;
    ELSE RAISE EXCEPTION 'TK_FORTRYD_DRIFT: %', r.navn USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF v_ny > 0 AND v_gammel > 0 THEN
    RAISE EXCEPTION 'TK_FORTRYD_DRIFT: kun en del af blokken findes' USING ERRCODE = '55000';
  END IF;
END
$tk_fortryd_drift$;

-- Prods kroppe fra før blokken, ordret. De kommer tilbage, før de funktioner fjernes, som blokkens udgaver kalder. Ingen tabel låses her.
-- SYNK gamle kroppe
CREATE OR REPLACE FUNCTION private.validate_reimport_writer_config(p_writer_config jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
                     WHERE key <> ALL(ARRAY['citation_label_template','extractor_version','observation_extraction_method','rendition_key','rendition_kind','rendition_metadata','run_key_prefix','schema_version','text_form','helpost_observation_kind','persona_key_prefix','doedsgraense','doedsregel_version','kan_leve','forslag_ophav','uafklarede_forslag','mor_af_overskrift']))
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
    AND (NOT p_writer_config ? 'doedsgraense'
         OR (jsonb_typeof(p_writer_config->'doedsgraense')='number'
             AND (p_writer_config->>'doedsgraense') ~ '^[0-9][0-9][0-9][0-9]$'
             AND (p_writer_config->>'doedsgraense')::integer BETWEEN 1000 AND 1906))
    AND (NOT p_writer_config ? 'doedsregel_version'
         OR (p_writer_config->'doedsregel_version'='2'::jsonb AND p_writer_config->>'doedsregel_version'='2' AND p_writer_config ? 'doedsgraense'
             AND p_writer_config ?| ARRAY['uafklarede_forslag','forslag_ophav']))
    AND (NOT p_writer_config ? 'kan_leve' OR p_writer_config->'kan_leve'='true'::jsonb)
    AND (NOT p_writer_config ? 'forslag_ophav' OR p_writer_config->'forslag_ophav'='"menneske"'::jsonb)
    AND (NOT p_writer_config ? 'uafklarede_forslag' OR p_writer_config->'uafklarede_forslag'='true'::jsonb)
    AND (NOT p_writer_config ? 'mor_af_overskrift' OR p_writer_config->'mor_af_overskrift'='true'::jsonb)
    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
    AND jsonb_typeof(p_writer_config->'citation_label_template')='string'
    AND (length(p_writer_config->>'citation_label_template')-length(replace(p_writer_config->>'citation_label_template','{page_from}','')))/length('{page_from}')=1
    AND regexp_replace(p_writer_config->>'citation_label_template','\{page_from\}','', 'g') !~ '\{[^}]*\}'
  END;
$$;
CREATE OR REPLACE FUNCTION private.lock_reimport_writer(p_source_id bigint,p_profile_id text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF p_source_id IS NULL OR nullif(btrim(p_profile_id),'') IS NULL THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_LOCK_INVALID';
  END IF;
  PERFORM pg_advisory_xact_lock(
    hashtextextended('daa-reimport-writer:'||p_source_id::text||':'||p_profile_id,0)
  );
END $$;
CREATE OR REPLACE FUNCTION private.validate_reimport_authorization_payload(p_expected_counts jsonb,p_authorized_elements jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_person_creates bigint; v_source_evidence bigint; v_legacy_migrations bigint; v_clause_evidence bigint; v_interpretation_proposals bigint; v_clause_revisions bigint; v_relation_personas bigint; v_relation_person_creates bigint; v_relation_dispositions bigint; v_source_text_revisions bigint; v_publication_personas bigint; v_publication_identities bigint; v_record_personas bigint; v_structure_creates bigint; v_record_persona_creates bigint; v_header_evidences bigint; v_record_placements bigint; v_import_godkendelser bigint; v_interpretation_accepts bigint; v_person_from_personas bigint; v_identity_rules bigint; v_fact_creates bigint; v_koen_rules bigint; v_spouse_names bigint; v_spouse_creates bigint; v_family_creates bigint; v_family_marriages bigint; v_membership_creates bigint; v_import_activates bigint; v_import_hides bigint; v_import_reverses bigint; v_authorized_count bigint; v_samme_som bigint;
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
     OR (p_expected_counts ? 'import_godkendelse' AND (jsonb_typeof(p_expected_counts->'import_godkendelse')<>'number' OR coalesce(p_expected_counts->>'import_godkendelse','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'interpretation_accept' AND (jsonb_typeof(p_expected_counts->'interpretation_accept')<>'number' OR coalesce(p_expected_counts->>'interpretation_accept','') !~ '^[0-9]+$'))
OR (p_expected_counts ? 'person_from_persona' AND (jsonb_typeof(p_expected_counts->'person_from_persona')<>'number' OR coalesce(p_expected_counts->>'person_from_persona','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'identity_rule' AND (jsonb_typeof(p_expected_counts->'identity_rule')<>'number' OR coalesce(p_expected_counts->>'identity_rule','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'fact_create' AND (jsonb_typeof(p_expected_counts->'fact_create')<>'number' OR coalesce(p_expected_counts->>'fact_create','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'koen_rule' AND (jsonb_typeof(p_expected_counts->'koen_rule')<>'number' OR coalesce(p_expected_counts->>'koen_rule','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'spouse_name' AND (jsonb_typeof(p_expected_counts->'spouse_name')<>'number' OR coalesce(p_expected_counts->>'spouse_name','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'spouse_create' AND (jsonb_typeof(p_expected_counts->'spouse_create')<>'number' OR coalesce(p_expected_counts->>'spouse_create','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'family_create' AND (jsonb_typeof(p_expected_counts->'family_create')<>'number' OR coalesce(p_expected_counts->>'family_create','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'family_marriage' AND (jsonb_typeof(p_expected_counts->'family_marriage')<>'number' OR coalesce(p_expected_counts->>'family_marriage','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'membership_create' AND (jsonb_typeof(p_expected_counts->'membership_create')<>'number' OR coalesce(p_expected_counts->>'membership_create','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'import_activate' AND (jsonb_typeof(p_expected_counts->'import_activate')<>'number' OR coalesce(p_expected_counts->>'import_activate','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'import_hide' AND (jsonb_typeof(p_expected_counts->'import_hide')<>'number' OR coalesce(p_expected_counts->>'import_hide','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'samme_som' AND (jsonb_typeof(p_expected_counts->'samme_som')<>'number' OR coalesce(p_expected_counts->>'samme_som','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'import_reverse' AND (jsonb_typeof(p_expected_counts->'import_reverse')<>'number' OR coalesce(p_expected_counts->>'import_reverse','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(p_expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas','structure_create','record_persona_create','header_evidence','record_placement','import_godkendelse','interpretation_accept','person_from_persona','identity_rule','fact_create','koen_rule','spouse_name','spouse_create','family_create','family_marriage','membership_create','import_activate','import_hide','import_reverse','samme_som')) THEN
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
  v_import_godkendelser:=coalesce((p_expected_counts->>'import_godkendelse')::bigint,0);
  v_interpretation_accepts:=coalesce((p_expected_counts->>'interpretation_accept')::bigint,0);
  v_person_from_personas:=coalesce((p_expected_counts->>'person_from_persona')::bigint,0);
  v_identity_rules:=coalesce((p_expected_counts->>'identity_rule')::bigint,0);
  v_fact_creates:=coalesce((p_expected_counts->>'fact_create')::bigint,0);
  v_koen_rules:=coalesce((p_expected_counts->>'koen_rule')::bigint,0);
  v_spouse_names:=coalesce((p_expected_counts->>'spouse_name')::bigint,0);
  v_spouse_creates:=coalesce((p_expected_counts->>'spouse_create')::bigint,0);
  v_family_creates:=coalesce((p_expected_counts->>'family_create')::bigint,0);
  v_family_marriages:=coalesce((p_expected_counts->>'family_marriage')::bigint,0);
  v_membership_creates:=coalesce((p_expected_counts->>'membership_create')::bigint,0);
  v_import_activates:=coalesce((p_expected_counts->>'import_activate')::bigint,0);
  v_import_hides:=coalesce((p_expected_counts->>'import_hide')::bigint,0);
  v_samme_som:=coalesce((p_expected_counts->>'samme_som')::bigint,0);
  v_import_reverses:=coalesce((p_expected_counts->>'import_reverse')::bigint,0);
  SELECT count(*) INTO v_authorized_count FROM jsonb_object_keys(p_authorized_elements);
  IF v_authorized_count<>(v_person_creates+v_source_evidence+v_legacy_migrations+v_clause_evidence+v_interpretation_proposals+v_clause_revisions+v_relation_personas+v_relation_person_creates+v_relation_dispositions+v_source_text_revisions+v_publication_personas+v_publication_identities+v_record_personas+v_structure_creates+v_record_persona_creates+v_header_evidences+v_record_placements+v_import_godkendelser+v_interpretation_accepts+v_person_from_personas+v_identity_rules+v_fact_creates+v_koen_rules+v_spouse_names+v_spouse_creates+v_family_creates+v_family_marriages+v_membership_creates+v_import_activates+v_import_hides+v_import_reverses+v_samme_som)
     OR EXISTS(SELECT 1 FROM jsonb_each(p_authorized_elements) element
                WHERE jsonb_typeof(element.value)<>'object'
                   OR (element.key !~ '^person-create:.+$' AND element.key !~ '^source-evidence:.+$' AND element.key !~ '^legacy-migration:.+$' AND element.key !~ '^clause-evidence:.+$' AND element.key !~ '^interpretation-proposal:.+$' AND element.key !~ '^clause-revision:.+$' AND element.key !~ '^relation-persona:.+$' AND element.key !~ '^relation-person-create:.+$' AND element.key !~ '^relation-disposition:.+$' AND element.key !~ '^source-text-revision:.+$' AND element.key !~ '^publication-persona:.+$' AND element.key !~ '^publication-identity:.+$' AND element.key !~ '^record-persona:.+$' AND element.key !~ '^structure-create:.+$' AND element.key !~ '^record-persona-create:.+$' AND element.key !~ '^header-evidence:.+$' AND element.key !~ '^record-placement:.+$' AND element.key !~ '^import-godkendelse:.+$' AND element.key !~ '^interpretation-accept:.+$' AND element.key !~ '^person-from-persona:.+$' AND element.key !~ '^identity-rule:.+$' AND element.key !~ '^fact-create:.+$' AND element.key !~ '^koen-rule:.+$' AND element.key !~ '^spouse-name:.+$' AND element.key !~ '^spouse-create:.+$' AND element.key !~ '^family_create:.+$' AND element.key !~ '^family_marriage:.+$' AND element.key !~ '^membership-create:.+$' AND element.key !~ '^import-activate:.+$' AND element.key !~ '^import-hide:.+$' AND element.key !~ '^import-reverse:.+$' AND element.key !~ '^samme-som:.+$'))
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
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^record-placement:.+$')<>v_record_placements
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^import-godkendelse:.+$')<>v_import_godkendelser
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^interpretation-accept:.+$')<>v_interpretation_accepts
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^person-from-persona:.+$')<>v_person_from_personas
     OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^identity-rule:.+$')<>v_identity_rules
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^fact-create:.+$')<>v_fact_creates
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^koen-rule:.+$')<>v_koen_rules
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^spouse-name:.+$')<>v_spouse_names
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^spouse-create:.+$')<>v_spouse_creates
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^family_create:.+$')<>v_family_creates
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^family_marriage:.+$')<>v_family_marriages
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^membership-create:.+$')<>v_membership_creates
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^import-activate:.+$')<>v_import_activates
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^import-hide:.+$')<>v_import_hides
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^import-reverse:.+$')<>v_import_reverses
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^samme-som:.+$')<>v_samme_som THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION public.red_authorize_reimport(p_manifest_sha256 text,p_preview_sha256 text,p_database_identity text,p_source_id bigint,p_profile_id text,p_profile_sha256 text,p_expected_counts jsonb,p_authorized_elements jsonb,p_nonce uuid,p_expires_at timestamptz)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_id uuid; v_actor uuid;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  IF EXISTS(SELECT 1 FROM private.reimport_writer_profile WHERE source_id=p_source_id AND profile_id=p_profile_id AND profile_sha256 IS DISTINCT FROM p_profile_sha256) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_PROFILE_HASH_INVALID';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM private.reimport_writer_profile WHERE source_id=p_source_id AND profile_id=p_profile_id AND profile_sha256=p_profile_sha256 AND profile_sha256=private.reimport_canonical_json_sha256(writer_config)) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_PROFILE_INVALID';
  END IF;
  IF p_manifest_sha256 !~ '^[0-9a-f]{64}$' OR p_preview_sha256 !~ '^[0-9a-f]{64}$' OR p_nonce IS NULL OR p_database_identity IS DISTINCT FROM jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text OR p_expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  PERFORM private.validate_reimport_authorization_payload(p_expected_counts,p_authorized_elements);
  PERFORM private.lock_reimport_writer(p_source_id,p_profile_id);
  v_actor:=private.require_reimport_writer_editor();
  INSERT INTO private.reimport_authorization(operation,manifest_sha256,preview_sha256,database_identity,source_id,profile_id,profile_sha256,expected_counts,authorized_elements,principal_id,nonce,expires_at) VALUES('reimport',p_manifest_sha256,p_preview_sha256,p_database_identity,p_source_id,p_profile_id,p_profile_sha256,p_expected_counts,p_authorized_elements,v_actor,p_nonce,p_expires_at) RETURNING id INTO v_id;
  RETURN v_id;
END $$;
CREATE OR REPLACE FUNCTION public.red_begin_reimport(p_authorization_id uuid,p_manifest_sha256 text,p_preview_sha256 text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_source_id bigint; v_profile_id text;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  PERFORM private.require_reimport_writer_editor();
  SELECT source_id,profile_id INTO v_source_id,v_profile_id FROM private.reimport_authorization WHERE id=p_authorization_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  PERFORM private.lock_reimport_writer(v_source_id,v_profile_id);
  -- Genlæs efter låsen (discovery-to-lock drift): kernen nedenfor opdager tuplen igen, men først efter denne lås, så dens
  -- egen sammenligning ser aldrig en ændring sket, mens vi ventede. Vagten skal derfor stå her, før noget forbruges.
  IF NOT EXISTS (SELECT 1 FROM private.reimport_authorization a WHERE a.id=p_authorization_id
                   AND a.source_id IS NOT DISTINCT FROM v_source_id AND a.profile_id IS NOT DISTINCT FROM v_profile_id FOR UPDATE) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
  -- K2 (Codex 4a F1): en autorisation udstedt til en import (import_metadata.import_id) kan kun forbruges af importens egen
  -- startvej (red_begin_import_batch eller red_begin_import_overgang), ellers kunne dens batch skrives uden importkobling,
  -- skriveliste og finalize. Gamle autorisationer uden importbinding går den almindelige vej som hidtil.
  IF EXISTS (SELECT 1 FROM private.reimport_authorization a WHERE a.id=p_authorization_id AND coalesce(a.import_metadata ? 'import_id',false)) THEN
    RAISE EXCEPTION 'IMPORT_AUTORISATION_IMPORTBUNDET';
  END IF;
  RETURN private.begin_reimport_kerne(p_authorization_id,p_manifest_sha256,p_preview_sha256);
END $$;
CREATE OR REPLACE FUNCTION public.red_finalize_reimport(p_batch_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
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
         || CASE WHEN v_batch.expected_counts ? 'import_godkendelse'
                 THEN jsonb_build_object('import_godkendelse',count(*) FILTER(WHERE operation='import_godkendelse')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'interpretation_accept'
                 THEN jsonb_build_object('interpretation_accept',count(*) FILTER(WHERE operation='interpretation_accept')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'person_from_persona'
                 THEN jsonb_build_object('person_from_persona',count(*) FILTER(WHERE operation='person_from_persona')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'identity_rule'
                 THEN jsonb_build_object('identity_rule',count(*) FILTER(WHERE operation='identity_rule')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'fact_create'
                 THEN jsonb_build_object('fact_create',count(*) FILTER(WHERE operation='fact_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'koen_rule'
                 THEN jsonb_build_object('koen_rule',count(*) FILTER(WHERE operation='koen_rule')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'spouse_name'
                 THEN jsonb_build_object('spouse_name',count(*) FILTER(WHERE operation='spouse_name')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'spouse_create'
                 THEN jsonb_build_object('spouse_create',count(*) FILTER(WHERE operation='spouse_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'family_create'
                 THEN jsonb_build_object('family_create',count(*) FILTER(WHERE operation='family_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'family_marriage'
                 THEN jsonb_build_object('family_marriage',count(*) FILTER(WHERE operation='family_marriage')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'membership_create'
                 THEN jsonb_build_object('membership_create',count(*) FILTER(WHERE operation='membership_create')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'import_activate'
                 THEN jsonb_build_object('import_activate',count(*) FILTER(WHERE operation='import_activate')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'import_hide'
                 THEN jsonb_build_object('import_hide',count(*) FILTER(WHERE operation='import_hide')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'import_reverse'
                 THEN jsonb_build_object('import_reverse',count(*) FILTER(WHERE operation='import_reverse')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'samme_som'
                 THEN jsonb_build_object('samme_som',count(*) FILTER(WHERE operation='samme_som')) ELSE '{}'::jsonb END
    INTO v_counts FROM private.reimport_event WHERE batch_id=p_batch_id;
  IF v_counts<>v_batch.expected_counts THEN RAISE EXCEPTION 'REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH'; END IF;
  IF v_batch.expected_counts ? 'relation_personas' THEN PERFORM private.verify_relation_persona_receipts(p_batch_id); END IF;
  IF v_batch.expected_counts ? 'relation_person_creates' THEN PERFORM private.verify_relation_person_create_receipts(p_batch_id); END IF;
  IF v_batch.expected_counts ? 'relation_dispositions' THEN PERFORM private.verify_relation_disposition_receipts(p_batch_id); END IF;
  -- Trin 6b: kandidatinputtet bag C's afgørelser er uændret (én genberegning pr. batch).
  IF v_batch.expected_counts ? 'publication_identities' THEN PERFORM private.verify_publication_identity_input(p_batch_id); END IF;
  UPDATE private.reimport_batch SET status='finalized',observed_counts=v_counts,finalized_at=clock_timestamp() WHERE id=p_batch_id;
  RETURN jsonb_build_object('batch_id',p_batch_id,'status','finalized','counts',v_counts);
END $$;
CREATE OR REPLACE FUNCTION public.red_reimport_batch_result(p_authorization_id uuid,p_batch_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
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
  v_expected_legacy_migrations bigint; v_expected_clause_evidence bigint; v_expected_interpretation_proposals bigint; v_expected_clause_revisions bigint; v_expected_relation_personas bigint; v_expected_relation_person_creates bigint; v_expected_relation_dispositions bigint; v_expected_source_text_revisions bigint; v_expected_publication_personas bigint; v_expected_publication_identities bigint; v_expected_record_personas bigint; v_expected_structure_creates bigint; v_expected_record_persona_creates bigint; v_expected_header_evidences bigint; v_expected_record_placements bigint; v_expected_import_godkendelser bigint; v_expected_interpretation_accepts bigint; v_expected_person_from_personas bigint; v_expected_identity_rules bigint; v_expected_fact_creates bigint; v_expected_koen_rules bigint; v_expected_spouse_names bigint; v_expected_spouse_creates bigint; v_expected_family_creates bigint; v_expected_family_marriages bigint; v_expected_membership_creates bigint; v_expected_import_activates bigint; v_expected_import_hides bigint; v_expected_import_reverses bigint; v_expected_samme_som bigint;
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
     OR (v_batch.expected_counts ? 'import_godkendelse' AND (jsonb_typeof(v_batch.expected_counts->'import_godkendelse')<>'number' OR coalesce(v_batch.expected_counts->>'import_godkendelse','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'interpretation_accept' AND (jsonb_typeof(v_batch.expected_counts->'interpretation_accept')<>'number' OR coalesce(v_batch.expected_counts->>'interpretation_accept','') !~ '^[0-9]+$'))
OR (v_batch.expected_counts ? 'person_from_persona' AND (jsonb_typeof(v_batch.expected_counts->'person_from_persona')<>'number' OR coalesce(v_batch.expected_counts->>'person_from_persona','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'identity_rule' AND (jsonb_typeof(v_batch.expected_counts->'identity_rule')<>'number' OR coalesce(v_batch.expected_counts->>'identity_rule','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'fact_create' AND (jsonb_typeof(v_batch.expected_counts->'fact_create')<>'number' OR coalesce(v_batch.expected_counts->>'fact_create','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'koen_rule' AND (jsonb_typeof(v_batch.expected_counts->'koen_rule')<>'number' OR coalesce(v_batch.expected_counts->>'koen_rule','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'spouse_name' AND (jsonb_typeof(v_batch.expected_counts->'spouse_name')<>'number' OR coalesce(v_batch.expected_counts->>'spouse_name','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'spouse_create' AND (jsonb_typeof(v_batch.expected_counts->'spouse_create')<>'number' OR coalesce(v_batch.expected_counts->>'spouse_create','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'family_create' AND (jsonb_typeof(v_batch.expected_counts->'family_create')<>'number' OR coalesce(v_batch.expected_counts->>'family_create','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'family_marriage' AND (jsonb_typeof(v_batch.expected_counts->'family_marriage')<>'number' OR coalesce(v_batch.expected_counts->>'family_marriage','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'membership_create' AND (jsonb_typeof(v_batch.expected_counts->'membership_create')<>'number' OR coalesce(v_batch.expected_counts->>'membership_create','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'import_activate' AND (jsonb_typeof(v_batch.expected_counts->'import_activate')<>'number' OR coalesce(v_batch.expected_counts->>'import_activate','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'import_hide' AND (jsonb_typeof(v_batch.expected_counts->'import_hide')<>'number' OR coalesce(v_batch.expected_counts->>'import_hide','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'samme_som' AND (jsonb_typeof(v_batch.expected_counts->'samme_som')<>'number' OR coalesce(v_batch.expected_counts->>'samme_som','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'import_reverse' AND (jsonb_typeof(v_batch.expected_counts->'import_reverse')<>'number' OR coalesce(v_batch.expected_counts->>'import_reverse','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(v_batch.expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_batch.expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas','structure_create','record_persona_create','header_evidence','record_placement','import_godkendelse','interpretation_accept','person_from_persona','identity_rule','fact_create','koen_rule','spouse_name','spouse_create','family_create','family_marriage','membership_create','import_activate','import_hide','import_reverse','samme_som')) THEN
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
  v_expected_import_godkendelser:=coalesce((v_batch.expected_counts->>'import_godkendelse')::bigint,0);
  v_expected_interpretation_accepts:=coalesce((v_batch.expected_counts->>'interpretation_accept')::bigint,0);
  v_expected_person_from_personas:=coalesce((v_batch.expected_counts->>'person_from_persona')::bigint,0);
  v_expected_identity_rules:=coalesce((v_batch.expected_counts->>'identity_rule')::bigint,0);
  v_expected_fact_creates:=coalesce((v_batch.expected_counts->>'fact_create')::bigint,0);
  v_expected_koen_rules:=coalesce((v_batch.expected_counts->>'koen_rule')::bigint,0);
  v_expected_spouse_names:=coalesce((v_batch.expected_counts->>'spouse_name')::bigint,0);
  v_expected_spouse_creates:=coalesce((v_batch.expected_counts->>'spouse_create')::bigint,0);
  v_expected_family_creates:=coalesce((v_batch.expected_counts->>'family_create')::bigint,0);
  v_expected_family_marriages:=coalesce((v_batch.expected_counts->>'family_marriage')::bigint,0);
  v_expected_membership_creates:=coalesce((v_batch.expected_counts->>'membership_create')::bigint,0);
  v_expected_import_activates:=coalesce((v_batch.expected_counts->>'import_activate')::bigint,0);
  v_expected_import_hides:=coalesce((v_batch.expected_counts->>'import_hide')::bigint,0);
  v_expected_samme_som:=coalesce((v_batch.expected_counts->>'samme_som')::bigint,0);
  v_expected_import_reverses:=coalesce((v_batch.expected_counts->>'import_reverse')::bigint,0);
  SELECT count(*) INTO v_authorized_element_count FROM jsonb_object_keys(v_authorization.authorized_elements);
  IF v_authorized_element_count<>(v_expected_person_creates+v_expected_source_evidence+v_expected_legacy_migrations+v_expected_clause_evidence+v_expected_interpretation_proposals+v_expected_clause_revisions+v_expected_relation_personas+v_expected_relation_person_creates+v_expected_relation_dispositions+v_expected_source_text_revisions+v_expected_publication_personas+v_expected_publication_identities+v_expected_record_personas+v_expected_structure_creates+v_expected_record_persona_creates+v_expected_header_evidences+v_expected_record_placements+v_expected_import_godkendelser+v_expected_interpretation_accepts+v_expected_person_from_personas+v_expected_identity_rules+v_expected_fact_creates+v_expected_koen_rules+v_expected_spouse_names+v_expected_spouse_creates+v_expected_family_creates+v_expected_family_marriages+v_expected_membership_creates+v_expected_import_activates+v_expected_import_hides+v_expected_import_reverses+v_expected_samme_som)
     OR EXISTS(SELECT 1 FROM jsonb_each(v_authorization.authorized_elements) item
                WHERE jsonb_typeof(item.value)<>'object'
                   OR (item.key !~ '^person-create:' AND item.key !~ '^source-evidence:' AND item.key !~ '^legacy-migration:' AND item.key !~ '^clause-evidence:' AND item.key !~ '^interpretation-proposal:' AND item.key !~ '^clause-revision:' AND item.key !~ '^relation-persona:' AND item.key !~ '^relation-person-create:' AND item.key !~ '^relation-disposition:' AND item.key !~ '^source-text-revision:' AND item.key !~ '^publication-persona:' AND item.key !~ '^publication-identity:' AND item.key !~ '^record-persona:' AND item.key !~ '^structure-create:' AND item.key !~ '^record-persona-create:' AND item.key !~ '^header-evidence:' AND item.key !~ '^record-placement:' AND item.key !~ '^import-godkendelse:' AND item.key !~ '^interpretation-accept:' AND item.key !~ '^person-from-persona:' AND item.key !~ '^identity-rule:' AND item.key !~ '^fact-create:' AND item.key !~ '^koen-rule:' AND item.key !~ '^spouse-name:' AND item.key !~ '^spouse-create:' AND item.key !~ '^family_create:' AND item.key !~ '^family_marriage:' AND item.key !~ '^membership-create:' AND item.key !~ '^import-activate:' AND item.key !~ '^import-hide:' AND item.key !~ '^import-reverse:' AND item.key !~ '^samme-som:'))
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_authorization.authorized_elements) key
                LEFT JOIN private.reimport_event event ON event.batch_id=v_batch.id AND event.element_id=key
                WHERE event.id IS NULL)
     OR EXISTS(SELECT 1 FROM private.reimport_event event
                LEFT JOIN jsonb_object_keys(v_authorization.authorized_elements) key ON key=event.element_id
                WHERE event.batch_id=v_batch.id AND event.operation IN ('person_create','source_evidence','legacy_migration','clause_evidence','interpretation_proposal','clause_revision','relation_persona','relation_person_create','relation_disposition','source_text_revision','publication_persona','publication_identity','record_persona','structure_create','record_persona_create','header_evidence','record_placement','import_godkendelse','interpretation_accept','person_from_persona','identity_rule','fact_create','koen_rule','spouse_name','spouse_create','family_create','family_marriage','membership_create','import_activate','import_hide','import_reverse','samme_som') AND key IS NULL) THEN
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
END $$;
CREATE OR REPLACE FUNCTION private.decide_source_persona_identity(
  p_source_persona_id uuid,
  p_canonical_person_id bigint,
  p_expected_version integer,
  p_decision_status text,
  p_evidence jsonb,
  p_origin text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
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
  ELSIF p_origin='import_regel' THEN
    -- 7b L1b Task 8: regelafgørelse under en åben importbatch. Kernen efterprøver selv strukturen (hjælperen læser kun).
    PERFORM private.check_import_regel(p_source_persona_id,p_canonical_person_id,p_expected_version,p_decision_status,p_evidence);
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
END $$;
CREATE OR REPLACE FUNCTION private.family_event_binding_ok(p_promotion_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $family_event_binding_ok$
DECLARE v_faktatype text; v_vaerdi text; v_noegle uuid;
BEGIN
  SELECT r.expected_fact_type,r.value_kind,q.interpretation_key INTO v_faktatype,v_vaerdi,v_noegle
    FROM private.interpretation_promotion p
    JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version AND r.rule_mode='family_event'
    JOIN private.interpretation q ON q.id=p.interpretation_id
   WHERE p.id=p_promotion_id AND p.target_type='assertion';
  IF NOT FOUND THEN RETURN false; END IF;
  RETURN EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation_current cur ON cur.interpretation_key=v_noegle AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id AND f.subjekt_type='family' AND f.faktatype=v_faktatype
      JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted' AND i.canonical_person_id IS NOT NULL
     WHERE p.id=p_promotion_id
       AND a.objekt_type IS NULL AND a.objekt_id IS NULL
       AND private.binding_value_matches(v_vaerdi,cur.value,a.vaerdi_tekst,a.date_raw)
       AND EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id=f.subjekt_id AND m.rolle='partner'
                      AND m.person_id IN (SELECT g.pid FROM public._samme_som_gruppe(i.canonical_person_id) g))
  );
END $family_event_binding_ok$;
CREATE OR REPLACE FUNCTION private.assertion_binding_current(p_promotion_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE p.id=p_promotion_id AND p.target_type='assertion' AND r.rule_mode='text_assertion'
       AND f.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
       AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
       -- import-maaling: samme betingelse som på cur ovenfor, men kendt på forhånd, så interpretation_current kun slår én nøgle op og ikke hele tabellen.
       AND cur.interpretation_key=(SELECT q1.interpretation_key FROM private.interpretation_promotion p1
                                     JOIN private.interpretation q1 ON q1.id=p1.interpretation_id WHERE p1.id=p_promotion_id)
  )
  OR private.family_event_binding_ok(p_promotion_id)
$$;
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
RETURNS TABLE(tabel text, kolonne text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_undtagelser$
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
    ('change_set', ARRAY['handling_noegle'], 'tilfældig klientnøgle pr. handling; intet person-id'),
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
    ('private.person_kilde_koordinat', ARRAY['person_id','source_id','legacy_line_code','printed_number','printed_number_label','generation_local',
      'generation_global','kuld_label','provenance_kind','printed_page'],
      'afledt kopi af bogens data; red_slet_person_helt sletter rækkerne under genopbygningens lås'),
    ('private.koordinat_foraeldet', ARRAY['xid'], 'mål/teknik'),
    ('private.koordinat_tilstand', ARRAY['version'], 'hash/tælling'),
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
    ('private.bogtekst_sletbar', ARRAY['source_id','grund','oprettet_at'],
      'mærke på en kilde, hvis tekst må dækkes (#883); om udgaven, intet person-id, ingen klientadgang'),
    ('private.bogtekst_tilladelse', ARRAY['xid','backend_pid','tabel','pk'],
      'transaktionsbevis for dækning af bogens tekst (#883): rækkens nøgle; slettes i samme transaktion, ingen klientadgang'),
    ('private.creation_import_slettetilladelse', ARRAY['xid','backend_pid','batch_id','tabel'],
      'transaktionsbevis for importens sletning (B48, B48c): xid, backend, batch og tabelnavn; slettes i samme transaktion, ingen klientadgang'),
    ('private.creation_import_fortrydelse', ARRAY['id','import_id','batch_id','change_set_id','preview_sha256','foer_sha256','efter_sha256','antal'],
      'importfortrydelsens revisionsrække (B50-B53): ingen personreference; kopierne af de slettede rækker står i _raekke, ingen klientadgang (Task 16b)'),
    ('private.creation_import_fortrydelse_raekke', ARRAY['fortrydelse_id','tabel','pk'],
      'nøgle til kopien af en slettet række; personreferencerne (person_ids) og kopien (raekke) står i inventaret (L1b-fortrydelse), ingen klientadgang (Task 16b)'),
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
    ('private.creation_import', ARRAY['koersel'], 'importens kørselsgeneration'),
    ('private.creation_import_batch', ARRAY['koersel'], 'kørslen en importbatch blev begyndt i (replay-vagt)'),
    ('private.reimport_authorization', ARRAY['import_metadata'], 'import-id, operationsklasse og kørselsgeneration'),
    ('private.reimport_authorization', ARRAY['manifest_text_sha256'], 'hash af manifestets UTF-8-tekst'),
    ('private.creation_import_godkendelse', ARRAY['import_id','koersel','s3_batch_ids'], 'import og batchreferencer'),
    ('private.creation_import_godkendelse', ARRAY['s3_pakke_sha256','afgoerelse_sha256','payload_sha256'], 'hash'),
    ('private.creation_import_disposition', ARRAY['id','import_id','koersel'], 'egen nøgle/reference til godkendelse'),
    ('private.creation_import_disposition', ARRAY['art','noegle','vaerdi'], 'stabile kildenøgler og valg uden lokale id''er'),
    ('private.creation_import_disposition', ARRAY['pakke_sha256'], 'hash'),
    ('private.creation_import_disposition', ARRAY['afgjort_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_udskudt', ARRAY['id','import_id','batch_id','promotion_id'], 'egen nøgle/referencer til import, batch og promotion (teknik)'),
    ('private.creation_import_udskudt', ARRAY['element_id','rolle','ordinal','konfidens'], 'afgørelsespakkens element-nøgle og partnerrækkens indhold; intet person-id'),
    ('private.creation_import_udskudt', ARRAY['person_sha256'], 'hash'),
    ('private.creation_import_udskudt', ARRAY['interpretation_id','interpretation_version'], 'reference til den afgjorte vielsesfortolkning'),
    ('private.creation_import_udskudt', ARRAY['status','skrevet_at','oprettet_at'], 'kontrolleret værdi og tidsstempler'),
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
$purge_undtagelser$;
CREATE OR REPLACE FUNCTION private.person_purge_plan_fra_historik(p_person_id bigint,p_historik jsonb)
RETURNS TABLE(sted text, tabel text, pk jsonb, handling text, grund text, fase text, ekstra jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_plan$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1 UNION SELECT id FROM fam f WHERE NOT EXISTS (SELECT 1 FROM public.family WHERE id=f.id)),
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
          (a.target_type='fact' AND a.target_id IN (SELECT id FROM ff)) OR (a.target_type='relation' AND a.target_id IN (SELECT id FROM rf_all))))) AS family_target,
      -- B55a (16b fix-runde 3): en promotion, hvis INSERT står på en imports skriveliste, er importens egen; S39f viger for den.
      -- B55b (fix-runde 4): S39b viger også for den, når målet er en familie, der slettes (Fam_del).
      EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.tabel='private.interpretation_promotion' AND w.op='INSERT'
        AND w.pk=jsonb_build_object('id',t.id)) AS import_egen,
      t.target_type='family' AND t.target_id IN (SELECT id FROM fam_del) AS fam_del_target,
      -- R39: andres bevarede promotion, hvor P's persona er en gældende part, men ikke principal (S39f's betingelse).
      (t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep) AND NOT (coalesce(i.source_persona_id IN (SELECT id FROM x),false) OR EXISTS (
        SELECT 1 FROM private.interpretation_party_current principal
        WHERE principal.interpretation_key=i.interpretation_key AND principal.party_role='principal'
          AND principal.source_persona_id IN (SELECT id FROM x)))
        AND EXISTS (SELECT 1 FROM private.interpretation_party_current party
          WHERE party.interpretation_key=i.interpretation_key AND party.party_role<>'principal'
            AND party.source_persona_id IN (SELECT id FROM x))) AS blok_naer
    FROM private.interpretation_promotion t JOIN private.interpretation i ON i.id=t.interpretation_id
    WHERE (t.target_type='person' AND t.target_id=p_person_id)
      OR (t.target_type='family' AND t.target_id IN (SELECT id FROM fam))
      OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd))
      OR (t.target_type='assertion' AND t.target_id IN (SELECT id FROM a))
      OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
      OR (t.target_type='narrative' AND t.target_id IN (SELECT id FROM n))
      OR (t.target_type='haendelse' AND t.target_id IN (SELECT id FROM h))),
  -- Hver slettet promotion får ét sted: B55a- og B55b-rækkerne har deres egne inventarrækker (fix-runde 4), resten S39a/Prom_egen_fam som før.
  prom AS MATERIALIZED (SELECT id,
      CASE WHEN blok_naer AND import_egen THEN 'L1b-prom-import-naer'
           WHEN family_target AND NOT keep_family AND NOT own_binding AND import_egen AND fam_del_target THEN 'L1b-prom-import-fam'
           WHEN keep_family THEN 'Prom_egen_fam' ELSE 'S39a' END AS sted
    FROM prom_target WHERE NOT family_target OR own_binding OR (blok_naer AND import_egen)
      OR (family_target AND NOT keep_family AND import_egen AND fam_del_target)),
  prom_other AS MATERIALIZED (SELECT id FROM prom_target WHERE family_target AND NOT keep_family
    AND NOT own_binding AND NOT (import_egen AND fam_del_target)),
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
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='S39a')
  UNION ALL
  SELECT 'Prom_egen_fam'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='Prom_egen_fam')
  UNION ALL
  SELECT 'L1b-prom-import-naer'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='L1b-prom-import-naer')
  UNION ALL
  SELECT 'L1b-prom-import-fam'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='L1b-prom-import-fam')
  UNION ALL
  SELECT 'S39b'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom_other)
  UNION ALL
  -- R39: behold andres promotion intakt; P må først slettes efter redaktionel rettelse.
  -- interpretation_party_current afgrænser til den gældende part, aldrig historiske partsrækker.
  SELECT 'S39f'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM prom_target t WHERE t.blok_naer AND NOT t.import_egen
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
  UNION ALL
  SELECT 'L1b-disposition'::text,'private.creation_import_disposition'::text,jsonb_build_object('id',d.id),
         'nulstil'::text,'egen'::text,'{}'::jsonb,0
    FROM private.creation_import_disposition d WHERE d.person_id=p_person_id
  UNION ALL
  -- Task 4 / 16b (B55): en forberedt køpost for den udskudte partner og importens egne familier, der ville blive slettet (family_id-FK),
  -- blokerer; en skrevet eller fjernet række for partneren får sin person_id nulstillet.
  SELECT 'L1b-udskudt'::text,'private.creation_import_udskudt'::text,jsonb_build_object('id',u.id),
         'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.creation_import_udskudt u
   WHERE (u.person_id=p_person_id AND u.status='forberedt') OR u.family_id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'L1b-udskudt'::text,'private.creation_import_udskudt'::text,jsonb_build_object('id',u.id),
         'nulstil'::text,'egen'::text,'{}'::jsonb,0
    FROM private.creation_import_udskudt u WHERE u.person_id=p_person_id AND u.status<>'forberedt'
  UNION ALL
  SELECT 'L1b-fortrydelse'::text,'private.creation_import_fortrydelse_raekke'::text,
         jsonb_build_object('fortrydelse_id',f.fortrydelse_id,'tabel',f.tabel,'pk',f.pk),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.creation_import_fortrydelse_raekke f WHERE f.person_ids @> ARRAY[p_person_id]
  ), chosen AS (
    -- Én fysisk række, én handling. Blokér vinder altid (en løsnet/bevaret række med dødt link skal stoppe sletningen);
    -- derefter prioritet: S19/NY-B er delmængder; slet vinder over bevar_andres.
    -- S24's mellem-UPDATE er en udførelsesdetalje i ekstra, ikke en anden manifest-/facitrække.
    SELECT DISTINCT ON (tabel,pk) * FROM raw ORDER BY tabel,pk,(handling='blokér') DESC,prioritet,sted COLLATE "C"
  )
SELECT c.sted,c.tabel,c.pk,c.handling,c.grund,i.fase,c.ekstra FROM chosen c
JOIN private.person_purge_inventar() i ON (i.sted,i.tabel,i.handling)=(c.sted,c.tabel,c.handling)
  AND i.grund IS NOT DISTINCT FROM c.grund
$purge_plan$;
CREATE OR REPLACE FUNCTION private.person_purge_tilladt(p_tabel text, p_old jsonb)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_allowed$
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
              AND x.decision_status='accepted' AND x.canonical_person_id=m.person_id)
          -- B55a (16b fix-runde 3): importens egen promotion (INSERT på en imports skriveliste), hvor P's persona er en gældende part.
          OR (p_old->>'target_type'='family' AND EXISTS (SELECT 1 FROM private.creation_import_write w
              WHERE w.tabel='private.interpretation_promotion' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',p_old->'id'))
            AND EXISTS (SELECT 1 FROM private.interpretation_party_current pc
              JOIN private.source_persona_identity x ON x.source_persona_id=pc.source_persona_id
              WHERE pc.interpretation_key=i.interpretation_key AND pc.party_role<>'principal'
                AND x.decision_status='accepted' AND x.canonical_person_id=m.person_id))
          -- B55b (16b fix-runde 4): importens egen promotion på en familie, der slettes: Fam_del fra levende medlemskaber, og familien selv
          -- står i manifestet som slettet (familie), som for narrativ-publiceringen ovenfor.
          OR (p_old->>'target_type'='family' AND (p_old->>'target_id')::bigint IN (SELECT id FROM fam_del)
            AND EXISTS (SELECT 1 FROM private.creation_import_write w
              WHERE w.tabel='private.interpretation_promotion' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',p_old->'id'))
            AND EXISTS (SELECT 1 FROM private.person_purge_manifest q WHERE q.xid=m.xid AND q.backend_pid=m.backend_pid
              AND q.person_id=m.person_id AND q.tabel='family' AND q.grund='familie'
              AND q.pk=jsonb_build_object('id',(p_old->>'target_id')::bigint))))) INTO v_ok;
      RETURN v_ok;
    ELSE RETURN false;
  END CASE;
  RETURN false;
END
$purge_allowed$;
CREATE OR REPLACE FUNCTION private.person_purge_preview_fra_plan(p_person_id bigint,p_plan jsonb,p_bogplan jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $purge_preview$
DECLARE v_navn text; v_plan jsonb := p_plan; v_result jsonb; v_bogtekst jsonb;
BEGIN
  SELECT visning_navn INTO v_navn FROM public.person WHERE id=p_person_id;
  IF NOT FOUND AND NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  WITH
  plan AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_plan)
    q(sted text,tabel text,pk jsonb,handling text,grund text,fase text,ekstra jsonb)),
  slettes AS MATERIALIZED (SELECT tabel,pk FROM plan WHERE handling='slet'),
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_del AS MATERIALIZED (SELECT (pk->>'id')::bigint AS id FROM slettes WHERE tabel='family' UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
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
      r.candidate_run_id=private.gaeldende_kandidatkoersel(r.source_id) AS gaeldende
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
      WHEN sted IN ('S39b','S39f','S49d') THEN 'anden_promotion'
      WHEN sted='L1b-disposition' THEN 'import_disposition'
      WHEN sted='L1b-udskudt' THEN 'import_udskudt' ELSE 'link_i_tekst' END,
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
  -- #883: bogens tekst om personen. NULL uden mærkede kilder; så er svaret og summen som før.
  v_bogtekst:=private.bogtekst_preview_fra_plan(p_person_id,ARRAY(SELECT source_persona_id FROM private.source_persona_identity WHERE canonical_person_id=p_person_id AND decision_status='accepted' ORDER BY 1),p_bogplan);
  IF v_bogtekst IS NOT NULL THEN
    v_result:=v_result||jsonb_build_object('bogtekst',v_bogtekst,'blokeringer',(SELECT coalesce(jsonb_agg(j ORDER BY j::text COLLATE "C"),'[]') FROM (
      SELECT value AS j FROM jsonb_array_elements(v_result->'blokeringer')
      UNION SELECT jsonb_build_object('art','bogtekst_import_aaben','tabel','private.creation_import','pk',jsonb_build_object('id',value)) FROM jsonb_array_elements(v_bogtekst->'aabne_importer')
      UNION SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',value)) FROM jsonb_array_elements(v_bogtekst->'aabne_koersler')) b));
  END IF;
  RETURN v_result||jsonb_build_object('sha256',encode(extensions.digest(convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
END
$purge_preview$;
CREATE OR REPLACE FUNCTION public.red_slet_person_helt_preview(p_person_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, private SET jit = off AS $purge_preview$
DECLARE v_plan jsonb;
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan(p_person_id) p;
  RETURN private.person_purge_preview_fra_plan(p_person_id,v_plan,CASE WHEN EXISTS (SELECT 1 FROM private.bogtekst_sletbar) THEN
    private.bogtekst_plan_json(ARRAY(SELECT source_persona_id FROM private.source_persona_identity WHERE canonical_person_id=p_person_id AND decision_status='accepted'),'{}','[]') END);
END
$purge_preview$;
CREATE OR REPLACE FUNCTION private.person_purge_laasemaengder(p_person_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
WITH
  x AS MATERIALIZED (SELECT source_persona_id id FROM private.source_persona_identity
    WHERE canonical_person_id=p_person_id AND decision_status='accepted'),
  xy AS MATERIALIZED (SELECT id FROM x UNION SELECT source_persona_id FROM private.source_persona_identity_event
    WHERE canonical_person_id=p_person_id),
  candidates AS MATERIALIZED (SELECT id,run_id,source_persona_id FROM private.source_persona_identity_candidate
    WHERE candidate_person_id=p_person_id),
  fam AS MATERIALIZED (SELECT family_id id FROM public.family_member WHERE person_id=p_person_id),
  control AS MATERIALIZED (
    SELECT s.control_run_id id FROM private.identity_control_sample s WHERE s.source_persona_id IN (SELECT id FROM xy)
      OR s.expected IN (SELECT id::text FROM candidates)
      OR EXISTS (SELECT 1 FROM jsonb_each_text(s.mapping) m WHERE m.value IN (SELECT id::text FROM candidates))
    UNION SELECT control_run_id FROM private.identity_control_exclusion WHERE source_persona_id IN (SELECT id FROM x)
    UNION SELECT control_run_id FROM private.identity_control_parent_card
      WHERE counterpart_person_id=p_person_id OR p_person_id=ANY(partner_ids) OR family_id IN (SELECT id FROM fam)
    UNION SELECT id FROM private.identity_control_run WHERE candidate_run_id IN (SELECT run_id FROM candidates)),
  records AS MATERIALIZED (
    SELECT rp.source_record_id id FROM private.source_persona_placement pp
      JOIN private.source_record_placement rp ON rp.id=pp.record_placement_id WHERE pp.source_persona_id IN (SELECT id FROM xy)
    UNION SELECT b.source_record_id FROM private.narrative_record_publication b JOIN public.narrative n ON n.id=b.narrative_id
      WHERE (n.subjekt_type='person' AND n.subjekt_id=p_person_id)
         OR (n.subjekt_type='family' AND n.subjekt_id IN (SELECT id FROM private.person_purge_fam_del(p_person_id)
           UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)))
    -- #883: egne og andres poster, hvor bogens tekst om personen dækkes; ingen uden mærkede kilder.
    UNION SELECT o.id FROM private.bogtekst_omfang(ARRAY(SELECT id FROM x),'{}') o WHERE o.art IN ('egen','anden')),
  sources AS MATERIALIZED (
    SELECT source_id id FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT source_id FROM private.source_persona WHERE id IN (SELECT id FROM xy UNION SELECT source_persona_id FROM candidates)
    UNION SELECT source_id FROM private.source_persona_identity_candidate_run WHERE id IN (SELECT run_id FROM candidates)
    UNION SELECT source_id FROM private.identity_control_run WHERE id IN (SELECT id FROM control)
    UNION SELECT source_id FROM private.source_record WHERE id IN (SELECT id FROM records))
SELECT jsonb_build_object(
  'sources',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM sources WHERE id IS NOT NULL),'[]'::jsonb),
  'profiles',coalesce((SELECT jsonb_agg(jsonb_build_object('source_id',source_id,'profile_id',profile_id)
    ORDER BY source_id,profile_id COLLATE "C") FROM private.reimport_writer_profile WHERE source_id IN (SELECT id FROM sources)),'[]'::jsonb),
  'records',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM records),'[]'::jsonb),
  'personas',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM xy),'[]'::jsonb))
$$;
CREATE OR REPLACE FUNCTION private.bogtekst_steder()
RETURNS TABLE(tabel text, kolonne text, handling text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_steder$
  SELECT v.tabel, k.kolonne, v.handling, v.begrundelse FROM (VALUES
    -- ---------- Bogens lag: teksten selv ----------
    ('private.source_record_occurrence', ARRAY['verbatim_text'], 'daek_tekst', 'postens tekst, ordret'),
    ('private.source_observation', ARRAY['verbatim_text'], 'daek_tekst', 'helpostens, klausulens og overskriftens tekst, ordret'),
    ('private.source_observation_text', ARRAY['verbatim_text'], 'daek_tekst', 'en rettet eller ny læsning af samme tekst'),
    ('private.source_mention', ARRAY['verbatim_text'], 'daek_tekst', 'omtalens tekst, ordret (ofte et navn)'),
    ('private.source_record_occurrence', ARRAY['column_label'], 'daek_tekst', 'spaltens mærke; fri tekst fra siden, i tvivl dækkes den'),
    ('private.source_observation', ARRAY['column_label'], 'daek_tekst', 'spaltens mærke; fri tekst fra siden, i tvivl dækkes den'),
    ('private.source_record_placement', ARRAY['generation_label_raw','kuld_label','section_path'], 'daek_tekst', 'overskrifter afskrevet fra bogen; kan nævne en person (»Børn af …«)'),
    ('private.person_kilde_koordinat', ARRAY['kuld_label'], 'daek_tekst', 'afledt kopi af placeringens kuldoverskrift'),
    ('private.source_observation', ARRAY['clause_flags'], 'daek_json', 'segmenteringens flag; kan citere klausulen'),
    ('private.source_observation_text', ARRAY['evidence'], 'daek_json', 'grundlaget for den nye læsning; kan citere teksten'),
    ('private.source_rendition', ARRAY['metadata'], 'daek_json', 'gengivelsens metadata; fri JSON fra udtrækket'),
    ('private.extraction_run', ARRAY['manifest'], 'daek_json', 'udtrækkets manifest; fri JSON, kan bære uddrag'),
    ('private.source_record_anchor_event', ARRAY['evidence'], 'daek_json', 'grundlaget for forankringen; kan citere posten'),
    ('private.source_record_revision_event', ARRAY['evidence'], 'daek_json', 'grundlaget for revisionen; kan citere posten'),
    ('private.source_record_placement_decision', ARRAY['evidence'], 'daek_json', 'grundlaget for placeringen; kan citere overskriften'),
    ('private.source_persona_placement_decision', ARRAY['evidence'], 'daek_json', 'grundlaget for personaens placering; kan citere posten'),
    ('private.clause_disposition', ARRAY['evidence'], 'daek_json', 'grundlaget for klausulens afgørelse; kan citere klausulen'),
    -- ---------- Fortolkning, identitet og relationer ----------
    ('private.interpretation', ARRAY['value','decision_evidence'], 'daek_json', 'den læste værdi (navn, dato, ægteskab) og grundlaget for afgørelsen'),
    ('private.interpretation_promotion', ARRAY['evidence'], 'daek_json', 'grundlaget for overførslen til personen; kan bære den læste værdi'),
    ('private.source_persona_identity', ARRAY['evidence'], 'daek_json', 'grundlaget for identiteten; kan bære navne'),
    ('private.source_persona_identity_event', ARRAY['evidence'], 'daek_json', 'grundlaget for identiteten; kan bære navne'),
    ('private.source_persona_identity_candidate', ARRAY['basis'], 'daek_json', 'kandidatens sammenligningsgrundlag; kan bære navne og år'),
    ('private.source_persona_identity_candidate_run', ARRAY['config','input_spec'], 'daek_json', 'kørslens opsætning og input; fri JSON, i tvivl dækkes den'),
    ('private.relation_classification_event', ARRAY['evidence'], 'daek_json', 'grundlaget for klassifikationen; kan citere klausulen'),
    ('private.relation_reopen', ARRAY['context'], 'daek_json', 'arkets reference ved genåbningen; fri JSON'),
    ('private.relation_reopen', ARRAY['note'], 'daek_tekst', 'redaktørens note om genåbningen; kan nævne personen'),
    ('private.marriage_ordinal_correction', ARRAY['evidence'], 'daek_json', 'grundlaget for det rettede ægteskabsnummer, med redaktørens note'),
    ('private.legacy_placement_disposition', ARRAY['evidence'], 'daek_json', 'grundlaget for den ældre placeringsafgørelse; fri JSON'),
    ('private.text_revision_reconciliation', ARRAY['context'], 'daek_json', 'grundlaget for afstemningen efter en tekstrettelse; kan bære svaret'),
    ('private.identity_control_run', ARRAY['cause'], 'daek_tekst', 'fri tekst om anledningen til kontrollen'),
    ('private.identity_control_event', ARRAY['reason'], 'daek_tekst', 'fri tekst om udfaldet; kan nævne personen'),
    ('private.identity_control_parent_event', ARRAY['note'], 'daek_tekst', 'fri tekst om afvigelsen; kan nævne personen'),
    ('private.identity_control_sample', ARRAY['mapping'], 'daek_json', 'svarmulighedernes nøgler; fri JSON'),
    ('private.identity_control_sample', ARRAY['expected'], 'daek_tekst', 'det forventede svar; fri tekst'),
    -- ---------- Importens og redaktionens spor ----------
    ('private.reimport_authorization', ARRAY['authorized_elements','import_metadata'], 'daek_json', 'de godkendte elementer rummer hele posternes tekst'),
    ('private.reimport_event', ARRAY['payload'], 'daek_json', 'det skrevne element med postens tekst, klausuler og værdier'),
    ('private.reimport_case_authorization', ARRAY['authorized_elements'], 'daek_json', 'de godkendte sager; kan bære tekst'),
    ('private.reimport_case_event', ARRAY['payload'], 'daek_json', 'den skrevne sag; kan bære tekst'),
    ('private.creation_import_disposition', ARRAY['noegle'], 'daek_tekst', 'afgørelsens nøgle er fri tekst (slægt, post, klausul); i tvivl dækkes den'),
    ('private.creation_import_disposition', ARRAY['vaerdi'], 'daek_json', 'afgørelsens indhold; kan bære navn og grundlag'),
    ('private.creation_import_fortrydelse_raekke', ARRAY['raekke'], 'daek_json', 'fuld kopi af hver række, en fortrudt import slettede'),
    ('private.creation_import_write', ARRAY['foer','efter'], 'daek_json', 'de ændrede værdier i en opdateret række; i tvivl dækkes de'),
    ('private.narrative_publication_event', ARRAY['decision_basis'], 'daek_tekst', 'fri tekst om grundlaget for udgivelsen'),
    ('private.narrative_publication_event', ARRAY['before_state','after_state'], 'daek_json', 'biografiens tilstand før og efter; kan bære tekst og etiketter'),
    ('private.narrative_legacy_publication', ARRAY['baseline_state'], 'daek_json', 'den ældre biografis tilstand; kan bære tekst'),
    ('private.narrative_record_cutover_receipt', ARRAY['result'], 'daek_json', 'kvitteringen for overgangen; fri JSON'),
    ('private.entity_description_source', ARRAY['citation_note'], 'daek_tekst', 'fri note om kilden; kan citere bogen'),
    -- ---------- Personsiden: rækker om ANDRE kan bære den slettedes ord ----------
    ('public.narrative', ARRAY['tekst'], 'daek_tekst', 'biografiens tekst; en andens biografi kan nævne den slettede'),
    ('public.assertion', ARRAY['vaerdi_tekst','date_raw'], 'daek_tekst', 'påstandens ord fra bogen'),
    ('public.citation', ARRAY['citat_tekst'], 'daek_tekst', 'ordret uddrag af kilden'),
    ('public.relation', ARRAY['periode_raw'], 'daek_tekst', 'perioden, som bogen skriver den'),
    ('public.relation', ARRAY['kvalifikator'], 'daek_json', 'relationens tillæg; fri JSON, i tvivl dækkes den'),
    ('public.haendelse', ARRAY['klausul','noegle','date_raw'], 'daek_tekst', 'hændelsens klausul; nøglen er den normaliserede klausul, altså også bogens ord'),
    ('public.story', ARRAY['titel','tekst','date_raw'], 'daek_tekst', 'fortælling skrevet over biografien; kan gengive bogens ord'),
    ('public.note', ARRAY['indhold'], 'daek_tekst', 'redaktørens note; kan citere bogen'),
    ('public.entity_description', ARRAY['tekst'], 'daek_tekst', 'beskrivelse af et sted eller en slægt; kan citere bogen'),
    ('public.suggestion', ARRAY['vaerdi','note','kilde_fritekst'], 'daek_tekst', 'brugerens forslag; kan citere bogen'),
    ('public.suggestion', ARRAY['payload'], 'daek_json', 'brugerens forslag; kan citere bogen'),
    ('public.coat_of_arms', ARRAY['blasonering','note'], 'daek_tekst', 'våbenbeskrivelse; kan være afskrevet fra bogen'),
    ('public.lineage', ARRAY['navn','canonical_label'], 'daek_tekst', 'linjens navn kan være bogens overskrift med et personnavn'),
    ('public.lineage_scheme', ARRAY['label'], 'daek_tekst', 'inddelingens navn; kan være bogens overskrift'),
    ('public.lineage_scheme_entry', ARRAY['label'], 'daek_tekst', 'linjens overskrift i bogen; kan bære et personnavn'),
    ('public.person_external_id', ARRAY['linje','kuld'], 'daek_tekst', 'linje- og kuldmærke afskrevet fra bogen; en andens række kan nævne den slettede'),
    ('public.import_korrektion', ARRAY['importeret','korrigeret'], 'daek_json', 'bogens læsning og rettelsen af den'),
    ('public.paastand_korrektion', ARRAY['foer','efter'], 'daek_json', 'påstanden før og efter rettelsen'),
    ('public.change_event', ARRAY['foer','efter'], 'daek_json', 'fulde kopier af rækker; en andens række kan bære den slettedes ord'),
    ('public.change_set', ARRAY['summary'], 'daek_tekst', 'ændringens overskrift; kan nævne personen'),
    -- ---------- Rækker om personen, som personsletningen sletter ----------
    ('public.person', ARRAY['visning_navn','visning_foedt','visning_doed','visning_titel','visning_efternavn','visning_fuldt_navn','visning_floruit'],
      'slettes', 'personens egen visningscache; rækken slettes (inventar S1)'),
    ('public.person_lineage_membership', ARRAY['source_basis'], 'slettes', 'personens eget medlemskab; rækken slettes (inventar S8)'),
    ('public.person_slaegt_membership', ARRAY['source_basis'], 'slettes', 'personens eget medlemskab; rækken slettes (inventar S7)'),
    ('private.narrative_record_publication', ARRAY['record_label','citation_label'], 'slettes', 'etiketter på personens egen biografi; rækken slettes (inventar S22)'),
    -- ---------- Bliver: bogens lag ----------
    ('private.clause_disposition', ARRAY['decided_by_kind','disposition'], 'bliver', 'fast ord: CHECK-liste og private.vocab'),
    ('private.clause_disposition', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.extraction_run', ARRAY['extractor_version','profile_version','schema_version'], 'bliver', 'programmernes versionsnavne'),
    ('private.extraction_run', ARRAY['input_sha256'], 'bliver', 'kontrolsum af input'),
    ('private.extraction_run', ARRAY['run_key'], 'bliver', 'kørslens nøgle: præfiks og kontrolsum'),
    ('private.source_mention', ARRAY['mention_kind'], 'bliver', 'omtalens art, sat af skriveren (person_post, person)'),
    ('private.source_observation', ARRAY['bbox'], 'bliver', 'koordinater på siden, kun tal'),
    ('private.source_observation', ARRAY['clause_classification','observation_kind','quality_status'], 'bliver', 'fast ord: private.vocab og CHECK-liste'),
    ('private.source_observation', ARRAY['extraction_method'], 'bliver', 'udtræksmetodens navn, sat af profilen'),
    ('private.source_observation_text', ARRAY['bbox'], 'bliver', 'koordinater på siden, kun tal'),
    ('private.source_observation_text', ARRAY['method'], 'bliver', 'læsemetodens navn'),
    ('private.source_persona', ARRAY['persona_key'], 'bliver', 'postens nøgle (udgave#nummer) med programmets præfiks; intet navn'),
    ('private.source_persona_mention', ARRAY['mention_role'], 'bliver', 'omtalens rolle, sat af skriveren (primary, spouse)'),
    ('private.source_persona_placement', ARRAY['initial_status','placement_role'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_persona_placement_decision', ARRAY['decision_origin','decision_status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_persona_placement_decision', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.source_record', ARRAY['record_key'], 'bliver', 'postens nøgle: udgave#nummer eller record-uuid; intet navn'),
    ('private.source_record', ARRAY['record_kind'], 'bliver', 'postens art, sat af skriveren (person_post)'),
    ('private.source_record_anchor_event', ARRAY['decision_status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_record_anchor_event', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.source_record_occurrence', ARRAY['bbox'], 'bliver', 'koordinater på siden, kun tal'),
    ('private.source_record_occurrence', ARRAY['occurrence_key'], 'bliver', 'forekomstens nøgle, dannet af postens nøgle og position'),
    ('private.source_record_occurrence', ARRAY['physical_fingerprint','structural_fingerprint'], 'bliver', 'kontrolsummer af forekomsten'),
    ('private.source_record_placement', ARRAY['initial_status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_record_placement', ARRAY['printed_number'], 'bliver', 'postens trykte nummer; et tal eller tal med bogstav'),
    ('private.source_record_placement_decision', ARRAY['decision_origin','decision_status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_record_placement_decision', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.source_record_revision_event', ARRAY['decision_status','relation_kind'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_record_revision_event', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.source_rendition', ARRAY['content_sha256'], 'bliver', 'kontrolsum af gengivelsen'),
    ('private.source_rendition', ARRAY['rendition_key','rendition_kind'], 'bliver', 'gengivelsens nøgle og art fra skriverprofilen'),
    ('private.person_kilde_koordinat', ARRAY['legacy_line_code','printed_number_label','printed_page','provenance_kind'], 'bliver', 'linjekode, trykt nummer, sidetal og herkomst; ingen navne'),
    ('private.koordinat_tilstand', ARRAY['version'], 'bliver', 'projektionens versionsnavn'),
    -- ---------- Bliver: fortolkning, identitet og kontrol ----------
    ('private.interpretation', ARRAY['derivation_kind','interpretation_kind','predicate','status'], 'bliver', 'fast ord: CHECK-liste og private.interpretation_predicate'),
    ('private.interpretation', ARRAY['method','model_version','prompt_version','schema_version'], 'bliver', 'metodens, modellens og formatets versionsnavne'),
    ('private.interpretation', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.interpretation_observation', ARRAY['evidence_role'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.interpretation_party', ARRAY['origin','party_role'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.interpretation_predicate', ARRAY['category','interpretation_kind','introduced_in','predicate','status','value_kind'], 'bliver', 'prædikatkatalogets faste ord; konfiguration'),
    ('private.interpretation_promotion', ARRAY['rule_key','target_type'], 'bliver', 'regelnøgle fra regeltabellen og fast ord fra CHECK-liste'),
    ('private.interpretation_promotion', ARRAY['promoted_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.interpretation_promotion_batch', ARRAY['items_sha256','preview_hash','rule_profile_hash'], 'bliver', 'kontrolsummer af kørslen'),
    ('private.interpretation_promotion_batch', ARRAY['promoted_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.interpretation_promotion_rule', ARRAY['expected_fact_type','interpretation_kind','predicate','rule_key','rule_mode','status','target_type','value_kind'],
      'bliver', 'regelkatalogets faste ord; konfiguration'),
    ('private.interpretation_promotion_rule_line', ARRAY['predicate','rule_key'], 'bliver', 'regelkatalogets faste ord; konfiguration'),
    ('private.relation_persona_profile', ARRAY['predicate_forms','profile','text_form','vielsesform'], 'bliver', 'skriverens profiler; konfiguration fra en migration'),
    ('private.source_persona_identity', ARRAY['decision_status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_persona_identity', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.source_persona_identity_event', ARRAY['decision_status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.source_persona_identity_event', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.source_persona_identity_candidate', ARRAY['family_context_sha256'], 'bliver', 'kontrolsum af familiesammenhængen'),
    ('private.source_persona_identity_candidate', ARRAY['tier'], 'bliver', 'kandidatens trin, sat af generatoren'),
    ('private.source_persona_identity_candidate_run', ARRAY['candidates_sha256','config_sha256','input_sha256'], 'bliver', 'kontrolsummer af kørslen'),
    ('private.source_persona_identity_candidate_run', ARRAY['generator_version'], 'bliver', 'generatorens versionsnavn'),
    ('private.source_persona_identity_candidate_run', ARRAY['created_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.identity_control_run', ARRAY['excluded_sha256','identity_population_sha256','input_list_sha256','relation_population_sha256'], 'bliver', 'kontrolsummer af kontrollens grundlag'),
    ('private.identity_control_event', ARRAY['rows_sha256','sheet_sha256'], 'bliver', 'kontrolsummer af arket'),
    ('private.identity_control_event', ARRAY['status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.identity_control_exclusion', ARRAY['reason'], 'bliver', 'fast ord: CHECK-liste med to værdier'),
    ('private.identity_control_parent_event', ARRAY['outcome'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.identity_control_parent_event', ARRAY['rows_sha256','sheet_sha256'], 'bliver', 'kontrolsummer af arket'),
    ('private.identity_control_sample', ARRAY['sample_kind','stratum'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.identity_relation_update_prelock', ARRAY['current_signature','target_signature'], 'bliver', 'transaktionsbevis: relationens id, rolle og ender; slettes i samme transaktion'),
    ('private.relation_classification_event', ARRAY['classification'], 'bliver', 'fast ord: skriverens lukkede liste'),
    ('private.relation_classification_event', ARRAY['state_sha256'], 'bliver', 'kontrolsum af relationens tilstand'),
    ('private.relation_reopen', ARRAY['reopened_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.legacy_placement_disposition', ARRAY['disposition'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.legacy_placement_disposition', ARRAY['legacy_sha256'], 'bliver', 'kontrolsum af den ældre række'),
    ('private.legacy_placement_disposition', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.text_revision_reconciliation', ARRAY['outcome'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.text_revision_reconciliation', ARRAY['revision_element_id'], 'bliver', 'elementets nøgle: operation og postens nøgle'),
    ('private.text_revision_reconciliation', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    -- ---------- Bliver: importens drift ----------
    ('private.creation_import', ARRAY['import_key','status'], 'bliver', 'importens nøgle og faste status'),
    ('private.creation_import', ARRAY['profiles'], 'bliver', 'profilernes navne og kontrolsummer; bundet af profiles_sha256'),
    ('private.creation_import', ARRAY['profiles_sha256'], 'bliver', 'kontrolsum af profilerne'),
    ('private.creation_import', ARRAY['vindue_lukket_grund'], 'bliver', 'hvorfor fortrydelsesvinduet lukkede; tekst fra programmet om importen'),
    ('private.creation_import_disposition', ARRAY['art'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.creation_import_disposition', ARRAY['pakke_sha256'], 'bliver', 'kontrolsum af pakken'),
    ('private.creation_import_fortrydelse', ARRAY['antal'], 'bliver', 'antal rækker pr. tabel, kun tabelnavne og tal'),
    ('private.creation_import_fortrydelse', ARRAY['efter_sha256','foer_sha256','preview_sha256'], 'bliver', 'kontrolsummer af fortrydelsen'),
    ('private.creation_import_fortrydelse_raekke', ARRAY['pk','tabel'], 'bliver', 'den slettede rækkes nøgle og tabelnavn; kun id''er'),
    ('private.creation_import_godkendelse', ARRAY['afgoerelse_sha256','payload_sha256','s3_pakke_sha256'], 'bliver', 'kontrolsummer af godkendelsen'),
    ('private.creation_import_slettetilladelse', ARRAY['pk','tabel'], 'bliver', 'transaktionsbevis med rækkens nøgle; slettes i samme transaktion'),
    ('private.creation_import_udskudt', ARRAY['element_id'], 'bliver', 'elementets nøgle: operation og kontrolsum eller postnøgle'),
    ('private.creation_import_udskudt', ARRAY['konfidens','rolle','status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.creation_import_udskudt', ARRAY['person_sha256'], 'bliver', 'kontrolsum af personens tilstand'),
    ('private.creation_import_write', ARRAY['after_sha256'], 'bliver', 'kontrolsum af den skrevne række'),
    ('private.creation_import_write', ARRAY['element_id'], 'bliver', 'elementets nøgle: operation og kontrolsum eller postnøgle'),
    ('private.creation_import_write', ARRAY['klasse','kolonner','op','tabel'], 'bliver', 'tabel- og kolonnenavne og faste ord'),
    ('private.creation_import_write', ARRAY['pk'], 'bliver', 'den skrevne rækkes nøgle; kun id''er'),
    ('private.reimport_authorization', ARRAY['manifest_sha256','manifest_text_sha256','preview_sha256','profile_sha256'], 'bliver', 'kontrolsummer, der binder godkendelsen'),
    ('private.reimport_authorization', ARRAY['database_identity'], 'bliver', 'databasens navn og systemnummer eller batchens id'),
    ('private.reimport_authorization', ARRAY['expected_counts'], 'bliver', 'forventede antal pr. operation, kun tal'),
    ('private.reimport_authorization', ARRAY['operation','profile_id','status'], 'bliver', 'fast ord: CHECK-liste, og profilens navn'),
    ('private.reimport_batch', ARRAY['expected_counts','observed_counts'], 'bliver', 'antal pr. operation, kun tal'),
    ('private.reimport_batch', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'bliver', 'kontrolsummer, der binder kørslen'),
    ('private.reimport_batch', ARRAY['profile_id','status'], 'bliver', 'profilens navn og fast ord fra CHECK-liste'),
    ('private.reimport_event', ARRAY['after_sha256','before_sha256'], 'bliver', 'kontrolsummer af elementet'),
    ('private.reimport_event', ARRAY['element_id','source_record_key'], 'bliver', 'operation og postens nøgle (udgave#nummer); intet navn'),
    ('private.reimport_event', ARRAY['operation'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.reimport_case_authorization', ARRAY['approval_sha256','decisions_sha256','manifest_sha256','preview_sha256','state_sha256','text_bundle_sha256'],
      'bliver', 'kontrolsummer, der binder godkendelsen'),
    ('private.reimport_case_authorization', ARRAY['database_name','system_identifier'], 'bliver', 'databasens navn og systemnummer'),
    ('private.reimport_case_authorization', ARRAY['expected_counts'], 'bliver', 'forventede antal, kun tal'),
    ('private.reimport_case_authorization', ARRAY['operation','phase','status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.reimport_case_batch', ARRAY['expected_counts','observed_counts'], 'bliver', 'antal pr. handling, kun tal'),
    ('private.reimport_case_batch', ARRAY['manifest_sha256','preview_sha256'], 'bliver', 'kontrolsummer, der binder kørslen'),
    ('private.reimport_case_batch', ARRAY['operation','phase','status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.reimport_case_event', ARRAY['action','payload_schema_version','phase'], 'bliver', 'fast ord: CHECK-liste, og formatets version'),
    ('private.reimport_case_event', ARRAY['after_sha256','before_sha256'], 'bliver', 'kontrolsummer af sagen'),
    ('private.reimport_case_event', ARRAY['element_id'], 'bliver', 'sagens nummer og postens nøgle; intet navn'),
    ('private.reimport_name_completion_result', ARRAY['element_id'], 'bliver', 'operation og postens nøgle; intet navn'),
    ('private.reimport_name_completion_result', ARRAY['payload_sha256','result_sha256'], 'bliver', 'kontrolsummer af navnefuldførelsen'),
    ('private.reimport_writer_profile', ARRAY['profile_id','profile_version'], 'bliver', 'profilens navn og version'),
    ('private.reimport_writer_profile', ARRAY['profile_sha256'], 'bliver', 'kontrolsum af profilen'),
    ('private.reimport_writer_profile', ARRAY['writer_config'], 'bliver', 'skriverens opsætning; bundet til profile_sha256 af en CHECK, ingen bogtekst'),
    -- ---------- Bliver: udgivelse og teknik ----------
    ('private.narrative_legacy_publication', ARRAY['baseline_sha256'], 'bliver', 'kontrolsum af tilstanden'),
    ('private.narrative_legacy_publication', ARRAY['status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.narrative_publication_event', ARRAY['after_state_sha256','before_state_sha256'], 'bliver', 'kontrolsummer af tilstanden'),
    ('private.narrative_publication_event', ARRAY['event_type'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.narrative_publication_event', ARRAY['decided_by_name'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('private.narrative_record_cutover_receipt', ARRAY['approval_sha256','inventory_sha256','legacy_candidates_sha256','legacy_manifest_sha256',
      'record_candidates_sha256','record_manifest_sha256','result_sha256'], 'bliver', 'kontrolsummer af overgangen'),
    ('private.narrative_record_cutover_receipt', ARRAY['database_name','system_identifier'], 'bliver', 'databasens navn og systemnummer'),
    ('private.narrative_record_publication', ARRAY['status'], 'bliver', 'fast ord: CHECK-liste'),
    ('private.feed_cursor_noegle', ARRAY['noegle'], 'bliver', 'tilfældig krypteringsnøgle til feedets bladremærke'),
    ('private.person_purge_manifest', ARRAY['grund','pk','tabel'], 'bliver', 'personsletningens transaktionsmanifest: koder, tabelnavne og id''er; tømmes af sletningen'),
    ('private.person_purge_udbakke', ARRAY['bucket','sti'], 'bliver', 'filens plads i lageret; stien er dannet af indholdets kontrolsum'),
    ('private.vocab', ARRAY['code','label','scheme'], 'bliver', 'kontrolleret vokabular; konfiguration'),
    ('private.bogtekst_sletbar', ARRAY['grund'], 'bliver', 'hvorfor kilden er mærket; om udgaven, ikke om en person'),
    ('private.bogtekst_tilladelse', ARRAY['pk','tabel'], 'bliver', 'transaktionsbevis med rækkens nøgle; slettes i samme transaktion'),
    -- ---------- Bliver: public ----------
    ('public.assertion', ARRAY['calendar','date_certainty','date_qualifier','objekt_type','target_type'], 'bliver', 'kontrollerede værdier'),
    ('public.change_event', ARRAY['op','tabel'], 'bliver', 'fast ord og tabelnavn'),
    ('public.change_event', ARRAY['row_pk'], 'bliver', 'rækkens nøgle; kun id''er'),
    ('public.change_set', ARRAY['actor_navn'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('public.change_set', ARRAY['actor_rolle','operation','subjekt_synlighed','subjekt_type'], 'bliver', 'kontrollerede værdier og funktionsnavn'),
    ('public.citation', ARRAY['citat_dato','kvalitet','side'], 'bliver', 'kildens dato, kvalitet og sidetal; ikke postens tekst'),
    ('public.conclusion', ARRAY['blaastemplet_af'], 'bliver', 'udgave eller beslutning bag godkendelsen; ikke en person fra bogen'),
    ('public.conclusion', ARRAY['status','target_type'], 'bliver', 'kontrollerede værdier'),
    ('public.entity_description', ARRAY['kind','language_code','status','subjekt_type'], 'bliver', 'kontrollerede værdier og sprogkode'),
    ('public.estate', ARRAY['navn','slags'], 'bliver', 'ejendommens navn og art; et stedopslag, ikke en person'),
    ('public.fact', ARRAY['faktatype','subjekt_type'], 'bliver', 'kontrollerede værdier fra vokabularet'),
    ('public.family', ARRAY['type'], 'bliver', 'kontrolleret værdi'),
    ('public.family_member', ARRAY['konfidens','rolle'], 'bliver', 'kontrollerede værdier'),
    ('public.feed_pin', ARRAY['handling','kort_noegle'], 'bliver', 'fast ord og kortets nøgle: art, id og år; ingen navne'),
    ('public.haendelse', ARRAY['date_qualifier','feed_status','kategori','pass_version','subjekt_type'], 'bliver', 'kontrollerede værdier og programversion'),
    ('public.historical_event', ARRAY['navn'], 'bliver', 'den historiske begivenheds navn; et opslag, ikke en person fra bogen'),
    ('public.import_korrektion', ARRAY['actor_navn'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('public.import_korrektion', ARRAY['felt','status'], 'bliver', 'fast ord: CHECK-liste'),
    ('public.import_korrektion', ARRAY['import_key','record_key'], 'bliver', 'kildens og postens nøgle; intet navn'),
    ('public.import_korrektion', ARRAY['input_fingerprint'], 'bliver', 'kontrolsum af den importerede værdi'),
    ('public.lineage', ARRAY['kode','presens_kode','status'], 'bliver', 'linjens koder og status'),
    ('public.lineage', ARRAY['slaegtsnavn'], 'bliver', 'slægtens efternavn for hele linjen; ikke en enkelt persons navn'),
    ('public.lineage_scheme', ARRAY['kind'], 'bliver', 'kontrolleret værdi'),
    ('public.lineage_scheme_entry', ARRAY['code'], 'bliver', 'linjens kode i inddelingen'),
    ('public.lineage_scheme_entry_lineage', ARRAY['relation_kind'], 'bliver', 'fast ord: CHECK-liste'),
    ('public.media', ARRAY['bucket','mime_type','sha256','storage_path'], 'bliver', 'filens plads, type og kontrolsum'),
    ('public.media', ARRAY['datering','kunstner','original_filnavn','titel'], 'bliver', 'arkivets oplysninger om billedet; ikke afskrevet fra en mærket liste'),
    ('public.media', ARRAY['rettigheder_status','slags','upload_status'], 'bliver', 'kontrollerede værdier'),
    ('public.media_variant', ARRAY['mime_type','storage_path','tier'], 'bliver', 'filens plads, type og størrelse'),
    ('public.narrative', ARRAY['side','subjekt_type'], 'bliver', 'sidetal og kontrolleret værdi'),
    ('public.note', ARRAY['target_type'], 'bliver', 'kontrolleret værdi'),
    ('public.organisation', ARRAY['navn','slags'], 'bliver', 'organisationens navn og art; et opslag, ikke en person'),
    ('public.paastand_korrektion', ARRAY['actor_navn'], 'bliver', 'redaktørens navn, ikke en person fra bogen'),
    ('public.paastand_korrektion', ARRAY['grund'], 'bliver', 'fast ord: CHECK-liste'),
    ('public.person', ARRAY['koen','status'], 'bliver', 'kontrollerede værdier'),
    ('public.person_external_id', ARRAY['record_key'], 'bliver', 'postens nøgle: udgave#nummer eller record-uuid; intet navn'),
    ('public.person_lineage_membership', ARRAY['role'], 'bliver', 'kontrolleret værdi'),
    ('public.person_slaegt_membership', ARRAY['membership_kind'], 'bliver', 'kontrolleret værdi'),
    ('public.place', ARRAY['koord_kilde','koord_sikkerhed','type','wikidata_qid'], 'bliver', 'stedets koordinatkilde, type og Wikidata-nummer'),
    ('public.place', ARRAY['navn'], 'bliver', 'stedets navn; et opslag, ikke en person'),
    ('public.place_navneform', ARRAY['detalje','navneform','oprindelse'], 'bliver', 'stedets skrivemåder og præcisering; et opslag, ikke en person'),
    ('public.profiles', ARRAY['email','navn','rolle'], 'bliver', 'brugerkonto, ikke en person fra bogen'),
    ('public.relation', ARRAY['ejerperiode_type','erhvervelsesmaade','konfidens','objekt_type','period_type','rolle','subjekt_type'], 'bliver', 'kontrollerede værdier'),
    ('public.repository', ARRAY['adresse','navn'], 'bliver', 'arkivets navn og adresse; et opslag'),
    ('public.slaegt', ARRAY['navn','slug','sorteringsnavn','status'], 'bliver', 'slægtens navn og status; ikke en enkelt person'),
    ('public.source', ARRAY['import_key','slags','titel','udgave'], 'bliver', 'udgavens titel, nøgle og art; ikke postens tekst'),
    ('public.source', ARRAY['sidekort'], 'bliver', 'omregning fra PDF-side til trykt side, kun tal'),
    ('public.story', ARRAY['date_qualifier','oprindelse','status','subjekt_type'], 'bliver', 'kontrollerede værdier'),
    ('public.story', ARRAY['llm_model','llm_promptversion'], 'bliver', 'modellens og vejledningens versionsnavn'),
    ('public.story_kilde', ARRAY['side'], 'bliver', 'kildens sidetal'),
    ('public.suggestion', ARRAY['art','felt','status','subjekt_type'], 'bliver', 'kontrollerede værdier og feltnavn'),
    ('public.text_mention', ARRAY['kilde_type','maal_type'], 'bliver', 'kontrollerede værdier'),
    ('public.version_pk_registry', ARRAY['pk_cols','skip_cols','tabel'], 'bliver', 'tabel- og kolonnenavne; konfiguration'),
    ('public.vocab', ARRAY['code','label','scheme'], 'bliver', 'kontrolleret vokabular; konfiguration')
  ) v(tabel, kolonner, handling, begrundelse)
  CROSS JOIN LATERAL unnest(v.kolonner) k(kolonne)
$bogtekst_steder$;
CREATE OR REPLACE FUNCTION private.bogtekst_faste_ord()
RETURNS TABLE(noegle text, ord text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_faste_ord$
  SELECT 'predicate',p.predicate FROM private.interpretation_predicate p
  UNION ALL
  SELECT CASE w.scheme WHEN 'clause_classification' THEN 'classification' ELSE 'disposition' END,w.code FROM private.vocab w
   WHERE w.scheme IN ('clause_classification','clause_disposition_machine','clause_disposition_human')
  UNION ALL
  SELECT v.noegle,o.ord FROM (VALUES
    ('rule', ARRAY['familie-accept-v1','boerneklausul-v1','relationspersona-accept-v1','pakke-accept-v1','relationspersona-navn-v1',
      'import-klynge-v1','koen-v1','identity-per-actor-v1']),
    ('reason', ARRAY['new_person_needed','publication_binding_disputed','unknown']),
    ('basis', ARRAY['web_detail','human_sheet','family_corroboration','source_text_revision']),
    ('action', ARRAY['same','different','unresolved','new_person_needed']),
    ('duplicate_binding', ARRAY['rank','family']),
    ('status', ARRAY['proposed','accepted','rejected','unresolved','superseded','draft','published','withdrawn']),
    ('decision_status', ARRAY['proposed','accepted','rejected','unresolved','superseded']),
    ('interpretation_kind', ARRAY['property','relation','event','mention']),
    ('evidence_role', ARRAY['supporting','context','contradicting']),
    ('party_role', ARRAY['principal','spouse','child','parent']),
    ('placement_role', ARRAY['principal_member','co_principal','mentioned_spouse','child_reference']),
    ('target_type', ARRAY['person','family','fact','assertion','relation','narrative','haendelse','lineage','source','coat_of_arms',
      'historical_event']),
    ('operation', ARRAY['reimport','reversal','cutover','name_completion','person_create','source_evidence','clause_evidence','clause_revision',
      'source_text_revision','interpretation_proposal','relation_persona','relation_person_create','relation_disposition'])
  ) v(noegle, ordliste)
  CROSS JOIN LATERAL unnest(v.ordliste) o(ord)
$bogtekst_faste_ord$;
CREATE OR REPLACE FUNCTION private.bogtekst_omfang(p_personaer uuid[], p_hele_poster uuid[], p_maerkede boolean DEFAULT true)
RETURNS TABLE(art text, source_id bigint, id uuid) LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_omfang$
  WITH pers AS MATERIALIZED (SELECT p.id,p.source_id,to_jsonb(p.persona_key)::text AS noegle FROM private.source_persona p WHERE p.id=ANY(p_personaer)
      AND p_maerkede=EXISTS (SELECT 1 FROM private.bogtekst_sletbar s WHERE s.source_id=p.source_id)),
  -- En omtale i en overskrift gør ikke posten under den til personens.
  omtale AS MATERIALIZED (SELECT x.mention_role='primary' AND b.parent_observation_id IS NULL AS egen,b.id,b.occurrence_id FROM pers p JOIN private.source_persona_mention x ON x.persona_id=p.id
      JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id AND b.observation_kind NOT LIKE 'header%'),
  -- Heller ikke en primær omtale på en klausul i en andens post.
  egen AS MATERIALIZED (
    SELECT r.source_id,r.id FROM private.source_record r WHERE r.id=ANY(p_hele_poster)
      AND p_maerkede=EXISTS (SELECT 1 FROM private.bogtekst_sletbar s WHERE s.source_id=r.source_id)
    UNION SELECT r.source_id,r.id FROM omtale o JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id AND a.decision_status='accepted'
      JOIN private.source_record r ON r.id=a.source_record_id WHERE o.egen),
  -- Hver fortolkning, der i en version er eller var om personen, og hvad den nyeste siger. Skriverne kopierer beviserne til hver ny version.
  nu AS MATERIALIZED (
    SELECT i.id,i.source_id,i.interpretation_key,i.interpretation_kind,i.status<>'rejected' AS gaelder,coalesce(i.source_persona_id IN (SELECT id FROM pers),false) AS subjekt,
           EXISTS (SELECT 1 FROM private.interpretation_party_current y JOIN pers p ON p.id=y.source_persona_id WHERE y.interpretation_key=i.interpretation_key)
             OR i.interpretation_kind='relation' AND EXISTS (SELECT 1 FROM pers p WHERE p.source_id=i.source_id AND strpos(i.value::text,p.noegle)>0) AS part
      FROM (SELECT i.interpretation_key FROM private.interpretation i JOIN pers p ON p.id=i.source_persona_id
        UNION SELECT y.interpretation_key FROM private.interpretation_party y JOIN pers p ON p.id=y.source_persona_id
        UNION SELECT i.interpretation_key FROM private.interpretation i JOIN pers p ON p.source_id=i.source_id WHERE i.interpretation_kind='relation' AND strpos(i.value::text,p.noegle)>0) f
      CROSS JOIN LATERAL (SELECT * FROM private.interpretation_current c WHERE c.interpretation_key=f.interpretation_key) i),
  om AS (SELECT source_id,interpretation_key FROM nu WHERE subjekt OR part AND gaelder),
  binder AS MATERIALIZED (SELECT n.source_id,n.id,b.id AS observation_id,b.occurrence_id FROM nu n LEFT JOIN private.interpretation_observation x ON x.interpretation_id=n.id LEFT JOIN private.source_observation b ON b.id=x.observation_id WHERE (n.subjekt OR n.part) AND n.gaelder),
  bevis AS MATERIALIZED (
    SELECT i.source_id,i.interpretation_key FROM egen e JOIN private.source_record_anchor_event a ON a.source_record_id=e.id AND a.decision_status='accepted'
      JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id JOIN private.interpretation_observation x ON x.observation_id=b.id
      JOIN private.interpretation i ON i.id=x.interpretation_id EXCEPT SELECT * FROM om),
  anden AS MATERIALIZED (
    SELECT r.source_id,r.id FROM (SELECT occurrence_id FROM omtale UNION SELECT occurrence_id FROM binder) o
      JOIN private.source_record_anchor_event a ON a.occurrence_id=o.occurrence_id AND a.decision_status='accepted' JOIN private.source_record r ON r.id=a.source_record_id
    EXCEPT SELECT * FROM egen),
  fort AS (SELECT * FROM om UNION ALL SELECT * FROM bevis)
  SELECT 'egen',e.source_id,e.id FROM egen e
  UNION ALL SELECT 'anden',a.source_id,a.id FROM anden a
  UNION ALL SELECT 'om',f.source_id,f.interpretation_key FROM om f
  UNION ALL SELECT 'bevis',f.source_id,f.interpretation_key FROM bevis f
  UNION SELECT 'binder',b.source_id,b.id FROM binder b
  UNION SELECT 'loes',n.source_id,b.id FROM nu n JOIN private.interpretation i ON i.interpretation_key=n.interpretation_key JOIN private.interpretation_observation x ON x.interpretation_id=i.id JOIN private.source_observation b ON b.id=x.observation_id AND b.observation_kind NOT LIKE 'header%'
    WHERE b.id NOT IN (SELECT id FROM omtale) AND NOT EXISTS (SELECT 1 FROM binder g WHERE g.observation_id=b.id) AND NOT EXISTS (SELECT 1 FROM egen e JOIN private.source_record_anchor_event a ON a.source_record_id=e.id AND a.decision_status='accepted' WHERE a.occurrence_id=b.occurrence_id)
  UNION ALL SELECT 'afvist',n.source_id,n.id FROM nu n WHERE n.interpretation_kind='relation' AND n.part AND NOT n.gaelder AND n.interpretation_key NOT IN (SELECT interpretation_key FROM fort)
  UNION ALL SELECT 'naer',n.source_id,n.id FROM (
    SELECT p.source_id,p.id FROM (SELECT * FROM egen UNION ALL SELECT * FROM anden) r
        JOIN private.source_record_anchor_event a ON a.source_record_id=r.id AND a.decision_status='accepted' JOIN private.source_observation b ON b.occurrence_id=a.occurrence_id
        JOIN private.source_mention m ON m.observation_id=b.id JOIN private.source_persona_mention x ON x.mention_id=m.id JOIN private.source_persona p ON p.id=x.persona_id
    UNION SELECT p.source_id,p.id FROM fort f JOIN private.interpretation_party y ON y.interpretation_key=f.interpretation_key JOIN private.source_persona p ON p.id=y.source_persona_id
    UNION SELECT p.source_id,p.id FROM fort f JOIN private.interpretation i ON i.interpretation_key=f.interpretation_key AND i.interpretation_kind='relation'
        CROSS JOIN LATERAL jsonb_path_query(i.value,'strict $.**.persona_key') k JOIN private.source_persona p ON p.source_id=i.source_id AND p.persona_key=k#>>'{}') n
   WHERE n.id<>ALL(coalesce(p_personaer,'{}'))
$bogtekst_omfang$;
CREATE OR REPLACE FUNCTION private.bogtekst_element_noegler(p_element_id text, p_v jsonb)
RETURNS text[] LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_element_noegler$
  SELECT coalesce(array_agg(DISTINCT x) FILTER (WHERE x<>''),'{}') FROM (
    SELECT substr(p_element_id,strpos(p_element_id,':')+1)
    UNION ALL SELECT p_v->>k FROM unnest(ARRAY['noegle','source_record_key','record_key','persona_key','source_persona_id','interpretation_key','observation_id','clause_observation_id',
        'principal_persona_key','foraelder_persona_key','aegtefaelle_persona_key']) k
    UNION ALL SELECT b.value->>k FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_v->'born')='array' THEN p_v->'born' END) b CROSS JOIN unnest(ARRAY['record_key','persona_key']) k) n(x)
$bogtekst_element_noegler$;
CREATE OR REPLACE FUNCTION private.bogtekst_plan(p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb)
RETURNS TABLE(tabel text, pk jsonb, kolonne text, regel text, fra int, til int)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_plan$
#variable_conflict use_column
DECLARE
  v jsonb; v_ny jsonb; v_off jsonb; v_poster jsonb; v_bio jsonb; v_kilder bigint[]; v_egne uuid[]; v_andre uuid[]; v_om uuid[]; v_binder uuid[]; v_fort uuid[]; v_obs uuid[]; v_klausuler uuid[]; v_fundposter uuid[]; r record;
BEGIN
  p_fund:=(SELECT coalesce(jsonb_agg(f),'[]') FROM jsonb_array_elements(p_fund) f WHERE private.bogtekst_kan_daekkes(f->>'tabel',f->'pk'));
  SELECT coalesce(array_agg(id) FILTER (WHERE art='egen'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='anden'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='om'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='binder'),'{}'),coalesce(array_agg(id) FILTER (WHERE art IN ('om','bevis')),'{}')
    INTO v_egne,v_andre,v_om,v_binder,v_fort FROM private.bogtekst_omfang(p_personaer,p_hele_poster);
  -- Vælges et sted i en post, er posten berørt; vælges en fortolkning, gælder det alle dens versioner og kopier.
  SELECT coalesce(array_agg(DISTINCT a.source_record_id),'{}') INTO v_fundposter FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb)
    LEFT JOIN private.source_observation_text t ON t.id=CASE WHEN f.tabel='private.source_observation_text' THEN (f.pk->>'id')::uuid END
    JOIN private.source_observation b ON b.id=CASE f.tabel WHEN 'private.source_observation' THEN (f.pk->>'id')::uuid WHEN 'private.source_observation_text' THEN t.observation_id END AND b.observation_kind NOT LIKE 'header%'
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE a.source_record_id<>ALL(v_egne);
  v_andre:=ARRAY(SELECT unnest(v_andre) UNION SELECT unnest(v_fundposter));
  v_fort:=v_fort||ARRAY(SELECT i.interpretation_key FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb) JOIN private.interpretation i ON i.id=(f.pk->>'id')::uuid WHERE f.tabel='private.interpretation');
  SELECT coalesce(array_agg(s.source_id),'{}') INTO v_kilder FROM private.bogtekst_sletbar s;
  IF p_fund='[]' AND v_egne||v_andre||v_fort='{}' AND NOT EXISTS (SELECT 1 FROM private.source_persona WHERE id=ANY(p_personaer) AND source_id=ANY(v_kilder)) THEN RETURN; END IF;

  -- 1. En post har en gældende tekst og måske ældre udgaver. Egne poster dækkes helt i alle udgaver. I andres dækkes stykkerne i den
  -- gældende tekst; er posten rettet, dækkes de ældre udgaver og klausulsæt helt. Positioner gælder kun den udgave, de er målt i.
  WITH fund AS (SELECT * FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text,fra int,til int) WHERE f.kolonne='verbatim_text'),
  hel AS MATERIALIZED (
    SELECT f.post,coalesce(f.post=ANY(v_egne),false) AS egen,b.id,b.occurrence_id,b.verbatim_text=o.verbatim_text AS ens,n.text_id,n.verbatim_text AS nu
      FROM (SELECT p.id AS post,x.id FROM unnest(v_egne||v_andre) p(id) CROSS JOIN LATERAL private.bogtekst_postens_forekomster(p.id) x(id)
        -- Et valgt sted i en forekomst, der ikke har en godkendt kobling til en post.
        UNION SELECT NULL,b.occurrence_id FROM fund f LEFT JOIN private.source_observation_text t ON t.id=CASE WHEN f.tabel='private.source_observation_text' THEN (f.pk->>'id')::uuid END
          JOIN private.source_observation b ON b.id=CASE f.tabel WHEN 'private.source_observation' THEN (f.pk->>'id')::uuid WHEN 'private.source_observation_text' THEN t.observation_id END AND b.observation_kind NOT LIKE 'header%'
          WHERE NOT EXISTS (SELECT 1 FROM private.source_record_anchor_event a WHERE a.occurrence_id=b.occurrence_id AND a.decision_status='accepted')) f(post,occurrence_id) JOIN private.source_record_occurrence o ON o.id=f.occurrence_id
      JOIN private.source_observation b ON b.occurrence_id=o.id AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%'
      CROSS JOIN LATERAL private.helpost_text_current(b.id) n),
  klausul AS MATERIALIZED (
    SELECT h.id AS helpost,k.id,k.post_char_from,k.post_char_to,h.egen OR NOT x.gaeldende AS hel,
           (EXISTS (SELECT 1 FROM private.source_mention m JOIN private.source_persona_mention x ON x.mention_id=m.id WHERE m.observation_id=k.id AND x.persona_id=ANY(p_personaer))
             OR EXISTS (SELECT 1 FROM private.interpretation_observation x WHERE x.observation_id=k.id AND x.interpretation_id=ANY(v_binder))) AS om_personen
      FROM hel h JOIN private.source_observation k ON k.parent_observation_id=h.id LEFT JOIN private.clause_observation_current g ON g.id=k.id
      CROSS JOIN LATERAL (SELECT g.id IS NOT NULL AND k.parent_text_id IS NOT DISTINCT FROM h.text_id AS gaeldende) x),
  spaend AS MATERIALIZED (
    SELECT helpost,post_char_from AS fra,post_char_to AS til FROM klausul WHERE om_personen AND NOT hel
    -- En omtale lagt direkte på posten: kun omtalen selv.
    UNION SELECT h.id,m.char_from,m.char_to FROM hel h JOIN private.source_mention m ON m.observation_id=h.id JOIN private.source_persona_mention x ON x.mention_id=m.id
      WHERE NOT h.egen AND h.text_id IS NULL AND x.persona_id=ANY(p_personaer)
    UNION SELECT h.id,coalesce(f.fra,0),coalesce(f.til,char_length(h.nu)) FROM fund f JOIN hel h ON NOT h.egen AND f.pk=jsonb_build_object('id',coalesce(h.text_id,h.id))
        AND f.tabel=CASE WHEN h.text_id IS NULL THEN 'private.source_observation' ELSE 'private.source_observation_text' END),
  dele AS MATERIALIZED (   -- observationerne: helt (fra NULL) eller et stykke
    SELECT id,NULL::int AS fra,NULL::int AS til FROM hel WHERE egen OR text_id IS NOT NULL
    UNION ALL SELECT s.helpost,s.fra,s.til FROM spaend s JOIN hel h ON h.id=s.helpost AND h.text_id IS NULL
    UNION ALL SELECT id,NULL,NULL FROM klausul WHERE hel
    UNION ALL SELECT k.id,CASE WHEN s.fra>k.post_char_from OR s.til<k.post_char_to THEN greatest(s.fra-k.post_char_from,0) END,CASE WHEN s.fra>k.post_char_from OR s.til<k.post_char_to THEN least(s.til,k.post_char_to)-k.post_char_from END
        FROM klausul k JOIN spaend s ON s.helpost=k.helpost AND s.fra<k.post_char_to AND s.til>k.post_char_from WHERE NOT k.hel),
  -- En overskrift dækkes kun, når omtalen er bundet til netop den, eller redaktøren har valgt den.
  hoved AS MATERIALIZED (
    SELECT DISTINCT b.id,b.occurrence_id,b.char_from-o.char_from AS start,char_length(b.verbatim_text) AS laengde,substr(o.verbatim_text,b.char_from-o.char_from+1,char_length(b.verbatim_text))=b.verbatim_text AS paa_plads FROM (
        SELECT m.observation_id AS id FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id WHERE x.persona_id=ANY(p_personaer)
        UNION SELECT (f.pk->>'id')::uuid FROM fund f WHERE f.tabel='private.source_observation') q
      JOIN private.source_observation b ON b.id=q.id AND b.observation_kind LIKE 'header%' JOIN private.source_record_occurrence o ON o.id=b.occurrence_id JOIN private.source_rendition g ON g.id=o.rendition_id AND g.source_id=ANY(v_kilder)),
  ud AS (
    SELECT 'private.source_observation' AS tabel,d.id,'verbatim_text' AS kolonne,d.fra,d.til FROM dele d
    -- Er forekomstens tekst ikke præcis postens, er resten andres: den er en linje på kontrollisten, og redaktøren vælger stedet.
    UNION ALL SELECT 'private.source_record_occurrence',h.occurrence_id,'verbatim_text',d.fra,d.til FROM dele d JOIN hel h ON h.id=d.id WHERE h.ens
    UNION ALL SELECT 'private.source_observation_text',t.id,'verbatim_text',s.fra,s.til FROM hel h JOIN private.source_observation_text t ON t.observation_id=h.id
        LEFT JOIN spaend s ON s.helpost=h.id AND t.id=h.text_id WHERE h.egen OR t.id IS DISTINCT FROM h.text_id OR s.helpost IS NOT NULL
    UNION ALL SELECT 'private.source_mention',m.id,'verbatim_text',CASE WHEN d.fra IS NOT NULL THEN greatest(d.fra-m.char_from,0) END,CASE WHEN d.fra IS NOT NULL THEN least(d.til,m.char_to)-m.char_from END
        FROM dele d JOIN private.source_mention m ON m.observation_id=d.id WHERE d.fra IS NULL OR (d.fra<m.char_to AND d.til>m.char_from)
    UNION ALL SELECT t.tabel,t.id,'column_label',NULL,NULL FROM hel h CROSS JOIN LATERAL (VALUES ('private.source_observation',h.id),('private.source_record_occurrence',h.occurrence_id)) t(tabel,id) WHERE h.egen
    UNION ALL SELECT 'private.source_observation',id,'verbatim_text',NULL,NULL FROM hoved
    UNION ALL SELECT 'private.source_record_occurrence',occurrence_id,'verbatim_text',start,start+laengde FROM hoved WHERE paa_plads
    -- Et valgt sted i en forekomst, der ikke er præcis sin post.
    UNION ALL SELECT f.tabel,(f.pk->>'id')::uuid,'verbatim_text',f.fra,f.til FROM fund f WHERE f.tabel='private.source_record_occurrence' AND f.fra IS NOT NULL
    UNION ALL SELECT 'private.source_mention',m.id,'verbatim_text',NULL,NULL FROM hoved JOIN private.source_mention m ON m.observation_id=hoved.id)
  SELECT coalesce((SELECT jsonb_agg(jsonb_build_object('tabel',u.tabel,'pk',jsonb_build_object('id',u.id),'kolonne',u.kolonne,'regel',CASE WHEN u.fra IS NULL THEN 'hel' ELSE 'stykke' END,'fra',u.fra,'til',u.til)) FROM ud u),'[]'),
         coalesce((SELECT array_agg(h.id) FROM hel h WHERE h.egen),'{}')||coalesce((SELECT array_agg(k.id) FROM klausul k JOIN hel h ON h.id=k.helpost WHERE h.egen),'{}'),
         coalesce((SELECT array_agg(k.id) FROM klausul k WHERE k.om_personen),'{}'),
         coalesce((SELECT jsonb_agg(jsonb_build_object('post',h.post,'nu',h.nu,'fra',s.fra,'til',s.til)) FROM hel h LEFT JOIN spaend s ON s.helpost=h.id WHERE h.egen OR s.helpost IS NOT NULL),'[]')
    INTO v,v_obs,v_klausuler,v_poster;
  -- Biografien er bundet til sin post og dækkes på de samme pladser (hele posten: helt), når den er tegn for tegn lig den udgave, pladserne
  -- er målt i. Personens egen dækkes altid helt; den slettes med profilen. Dertil de steder, redaktøren har valgt i selve biografien.
  SELECT coalesce(jsonb_agg(DISTINCT jsonb_build_object('id',n.id,'subjekt',n.subjekt_type||'|'||n.subjekt_id,'tekst',n.tekst,'fra',q.fra,'til',q.til)),'[]') INTO v_bio FROM (
      SELECT b.narrative_id AS id,p.fra,p.til,p.nu AS lig FROM jsonb_to_recordset(v_poster) p(post uuid,nu text,fra int,til int) JOIN private.narrative_record_publication b ON b.source_record_id=p.post
      UNION ALL SELECT (f.pk->>'id')::bigint,coalesce(f.fra,0),coalesce(f.til,(SELECT char_length(x.tekst) FROM public.narrative x WHERE x.id=(f.pk->>'id')::bigint)),NULL FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,fra int,til int) WHERE f.tabel='public.narrative') q
    JOIN public.narrative n ON n.id=q.id AND n.source_id=ANY(v_kilder) AND (q.lig IS NULL OR n.tekst=q.lig OR q.fra IS NULL AND n.subjekt_type='person'
      AND n.subjekt_id IN (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=ANY(p_personaer) AND decision_status='accepted'));

  -- 2. Rækker, der hører til personens kildepersona, en egen post eller en dækket fortolkning: alle kolonner med bogens ord.
  FOR r IN SELECT q.tabel,q.valg,s.kolonne,s.handling FROM (VALUES
      ('private.source_observation','t.id=ANY($2)'), ('private.source_observation_text','t.observation_id=ANY($2)'), ('private.clause_disposition','t.observation_id=ANY($2)'),
      ('private.source_record_anchor_event','t.source_record_id=ANY($3)'), ('private.entity_description_source','t.source_record_id=ANY($3)'),
      ('private.narrative_publication_event','t.source_record_id=ANY($3)'), ('private.source_record_revision_event','(t.predecessor_record_id=ANY($3) OR t.successor_record_id=ANY($3))'),
      ('private.source_record_placement_decision','t.placement_id IN (SELECT id FROM private.source_record_placement WHERE source_record_id=ANY($3))'),
      ('private.source_persona_placement_decision','t.placement_id IN (SELECT id FROM private.source_persona_placement WHERE source_persona_id=ANY($1))'),
      ('private.source_persona_identity','t.source_persona_id=ANY($1)'), ('private.source_persona_identity_event','t.source_persona_id=ANY($1)'),
      ('private.source_persona_identity_candidate','t.source_persona_id=ANY($1)'), ('private.identity_control_sample','t.source_persona_id=ANY($1)'),
      ('private.identity_control_parent_event','t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE counterpart_persona_id=ANY($1))'),
      ('private.interpretation','t.interpretation_key=ANY($4)'), ('private.interpretation_promotion','t.interpretation_id IN (SELECT id FROM private.interpretation WHERE interpretation_key=ANY($4))'),
      ('private.relation_classification_event','t.interpretation_key=ANY($4)'), ('private.relation_reopen','t.interpretation_key=ANY($4)'),
      ('private.marriage_ordinal_correction','t.interpretation_key=ANY($4)'), ('private.text_revision_reconciliation','(t.old_interpretation_key=ANY($4) OR t.new_interpretation_key=ANY($4))'),
      ('private.creation_import_disposition','EXISTS (SELECT 1 FROM private.creation_import i JOIN private.source_record q ON q.source_id=i.source_id WHERE i.id=t.import_id AND q.id=ANY($3) AND t.noegle IN (q.record_key,''rygrad:''||q.record_key))')
    ) q(tabel,valg) JOIN private.bogtekst_steder() s ON s.tabel=q.tabel AND s.handling IN ('daek_tekst','daek_json') AND s.kolonne NOT IN ('verbatim_text','column_label','noegle') LOOP
    EXECUTE format($q$SELECT coalesce(jsonb_agg(jsonb_build_object('tabel',%L::text,'pk',private.creation_import_pk(%1$L,to_jsonb(t)),'kolonne',%L::text,'regel',%L::text,'fra',NULL,'til',NULL)),'[]')
      FROM %s t WHERE %s AND t.%I IS NOT NULL AND private.bogtekst_kilde(%1$L,to_jsonb(t))=ANY($5)$q$,
      r.tabel,r.kolonne,CASE r.handling WHEN 'daek_tekst' THEN 'hel' ELSE 'json_hel' END,r.tabel,r.valg,r.kolonne) INTO v_ny USING p_personaer,v_obs,v_egne,v_fort,v_kilder;
    v:=v||v_ny;
  END LOOP;

  -- Det offentlige. alle: også de tidligere udgaver i ændringsloggen dækkes helt, for rækken er om personen. Ellers følger kun de
  -- udgaver med, der er lig den nuværende; resten er en linje på kontrollisten.
  WITH bio AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_bio) b(id bigint,subjekt text,tekst text,fra int,til int)),
  haendelse AS (SELECT h.id FROM public.haendelse h JOIN bio b ON b.id=h.narrative_id WHERE b.fra IS NULL
      OR h.span_start<b.til AND h.span_start+h.span_laengde>b.fra AND substr(b.tekst,h.span_start+1,h.span_laengde)=h.klausul),
  -- Det, en fortolkning om personen er udgivet til. En påstand, en umærket eller ukendt bog også er kilde til, bliver; kontrollisten viser den altid.
  paastand AS MATERIALIZED (SELECT DISTINCT p.target_id AS id FROM private.interpretation i JOIN private.interpretation_promotion p ON p.interpretation_id=i.id AND p.target_type='assertion' WHERE i.interpretation_key=ANY(v_om)
      AND NOT EXISTS (SELECT 1 FROM public.citation c WHERE c.assertion_id=p.target_id AND (c.source_id=ANY(v_kilder)) IS NOT TRUE)),
  ud(tabel,id,kolonne,fra,til,alle) AS (
    SELECT 'public.narrative',id,'tekst',fra,til,fra IS NULL FROM bio
    UNION ALL SELECT 'public.haendelse',id,k,NULL,NULL,true FROM haendelse CROSS JOIN unnest(ARRAY['klausul','noegle','date_raw']) k
    UNION ALL SELECT 'public.assertion',id,k,NULL,NULL,true FROM paastand CROSS JOIN unnest(ARRAY['vaerdi_tekst','date_raw']) k
    UNION ALL SELECT 'public.citation',c.id,'citat_tekst',NULL,NULL,true FROM paastand JOIN public.citation c ON c.assertion_id=paastand.id
    UNION ALL SELECT 'public.paastand_korrektion',c.id,k,NULL,NULL,true FROM paastand JOIN public.paastand_korrektion c ON c.assertion_id=paastand.id CROSS JOIN unnest(ARRAY['foer','efter']) k
    UNION ALL SELECT f.tabel,(f.pk->>'id')::bigint,f.kolonne,f.fra,f.til,false FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text,fra int,til int)
      WHERE f.tabel LIKE 'public.%' AND f.tabel NOT IN ('public.narrative','public.change_event','public.person_external_id')
    -- Hændelsens nøgle er klausulen skrevet småt, så den følger med, når et sted i klausulen er valgt.
    UNION ALL SELECT f.tabel,(f.pk->>'id')::bigint,'noegle',NULL,NULL,false FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text) WHERE f.tabel='public.haendelse' AND f.kolonne='klausul')
  SELECT coalesce(jsonb_agg(jsonb_build_object('tabel',u.tabel,'pk',jsonb_build_object('id',u.id),'kolonne',u.kolonne,'regel',CASE WHEN s.handling='daek_json' THEN 'json_hel' WHEN u.fra IS NULL THEN 'hel' ELSE 'stykke' END,'fra',u.fra,'til',u.til,'alle',u.alle)),'[]')
    INTO v_off FROM ud u JOIN private.bogtekst_steder() s ON s.tabel=u.tabel AND s.kolonne=u.kolonne AND s.handling IN ('daek_tekst','daek_json');
  v:=v||v_off;
  -- Resten af redaktørens valg er enkelte felter: etiketter, noter og begrundelser. En fortolkning og en post er taget ovenfor. En identitet og
  -- dens seneste hændelse skal være ens (assert_identity_state_event_consistency), så et valg i den ene gælder også den anden.
  SELECT v||coalesce(jsonb_agg(jsonb_build_object('tabel',f.tabel,'pk',f.pk,'kolonne',f.kolonne,'regel',CASE WHEN s.handling='daek_json' THEN 'json_hel' WHEN f.fra IS NULL THEN 'hel' ELSE 'stykke' END,'fra',f.fra,'til',f.til)),'[]') INTO v
    FROM (SELECT * FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text,fra int,til int)
      UNION SELECT y.tabel,y.pk,f.kolonne,f.fra,f.til FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text,fra int,til int) JOIN private.source_persona_identity i JOIN private.source_persona_identity_event e USING (source_persona_id,version)
          ON f.tabel='private.source_persona_identity' AND i.source_persona_id::text=f.pk->>'source_persona_id' OR f.tabel='private.source_persona_identity_event' AND e.id::text=f.pk->>'id'
        CROSS JOIN LATERAL (VALUES ('private.source_persona_identity',private.creation_import_pk('private.source_persona_identity',to_jsonb(i))),('private.source_persona_identity_event',private.creation_import_pk('private.source_persona_identity_event',to_jsonb(e)))) y(tabel,pk)) f
      JOIN private.bogtekst_steder() s ON s.tabel=f.tabel AND s.kolonne=split_part(f.kolonne,'#',1) AND s.handling IN ('daek_tekst','daek_json')
   WHERE f.kolonne<>'verbatim_text' AND f.tabel<>'private.interpretation' AND (f.tabel LIKE 'private.%' OR f.tabel='public.person_external_id');

  -- 3. Kopierne, slået op på nøgle. Et element om personen eller en egen post dækkes helt; et om en andens berørte post får kun postens
  -- tekst dækket, og en påstand i det helt, når dens fortolkning er om personen.
  WITH haendelse AS MATERIALIZED (
    SELECT 'private.reimport_event' AS tabel,h.id,b.source_id,h.element_id,h.payload FROM private.reimport_event h JOIN private.reimport_batch b ON b.id=h.batch_id WHERE b.source_id=ANY(v_kilder)
    UNION ALL SELECT 'private.reimport_case_event',h.id,h.source_id,h.element_id,h.payload FROM private.reimport_case_event h WHERE h.source_id=ANY(v_kilder)),
  noegle AS MATERIALIZED (
    SELECT DISTINCT * FROM (
      SELECT r.source_id,unnest(ARRAY[r.record_key,'rygrad:'||r.record_key]),r.id=ANY(v_egne) FROM private.source_record r WHERE r.id=ANY(v_egne||v_andre)
      UNION ALL SELECT p.source_id,unnest(ARRAY[p.persona_key,p.id::text]),true FROM private.source_persona p WHERE p.id=ANY(p_personaer) AND p.source_id=ANY(v_kilder)
      UNION ALL SELECT k,x::text,true FROM unnest(v_fort||v_obs||v_klausuler) x CROSS JOIN unnest(v_kilder) k
      -- En dækket overskrifts element findes på kvitteringen; godkendelsen har det samme element_id.
      UNION ALL SELECT h.source_id,substr(h.element_id,strpos(h.element_id,':')+1),true FROM haendelse h WHERE h.element_id LIKE 'header-evidence:%'
        AND h.payload#>>'{result_receipt,observation_id}' IN (SELECT c.pk->>'id' FROM jsonb_to_recordset(v) c(tabel text,pk jsonb) WHERE c.tabel='private.source_observation')) n(source_id,noegle,helt)),
  -- Et valgt sted i en forekomst uden godkendt kobling eller uden for posten: kopierne findes på forekomstens egen nøgle (importens
  -- element_id), når de har dens tekst eller en udgave af den. En kopi med en anden tekst hører til en anden forekomst.
  valgt AS MATERIALIZED (SELECT DISTINCT g.source_id,substr(o.occurrence_key,strpos(o.occurrence_key,':')+1) AS noegle,x.tekst FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb)
      LEFT JOIN private.source_observation_text t ON t.id=CASE WHEN f.tabel='private.source_observation_text' THEN (f.pk->>'id')::uuid END LEFT JOIN private.source_observation b ON b.id=CASE f.tabel WHEN 'private.source_observation' THEN (f.pk->>'id')::uuid ELSE t.observation_id END AND b.observation_kind NOT LIKE 'header%'
      JOIN private.source_record_occurrence o ON o.id=CASE f.tabel WHEN 'private.source_record_occurrence' THEN (f.pk->>'id')::uuid ELSE b.occurrence_id END JOIN private.source_rendition g ON g.id=o.rendition_id AND g.source_id=ANY(v_kilder)
      CROSS JOIN LATERAL (SELECT o.verbatim_text UNION SELECT y.verbatim_text FROM private.source_observation y WHERE y.occurrence_id=o.id AND y.parent_observation_id IS NULL UNION SELECT z.verbatim_text FROM private.source_observation y JOIN private.source_observation_text z ON z.observation_id=y.id WHERE y.occurrence_id=o.id) x(tekst)),
  kilde AS MATERIALIZED (SELECT source_id,array_agg(noegle) FILTER (WHERE helt) AS helt,array_agg(noegle) FILTER (WHERE NOT helt) AS tekst FROM noegle GROUP BY 1),
  godkendelse AS MATERIALIZED (
    SELECT 'private.reimport_authorization' AS tabel,a.id,a.source_id,a.authorized_elements AS v FROM private.reimport_authorization a WHERE a.source_id=ANY(v_kilder)
    UNION ALL SELECT 'private.reimport_case_authorization',a.id,a.source_id,a.authorized_elements FROM private.reimport_case_authorization a WHERE a.source_id=ANY(v_kilder)),
  element(tabel,pk,rod,sti,source_id,element_id,v) AS MATERIALIZED (
    SELECT h.tabel,jsonb_build_object('id',h.id),'payload','{}'::text[],h.source_id,h.element_id,h.payload FROM haendelse h
    UNION ALL SELECT g.tabel,jsonb_build_object('id',g.id),'authorized_elements',e.sti,g.source_id,e.noegle,e.v FROM godkendelse g CROSS JOIN LATERAL (
      SELECT ARRAY[x.key] AS sti,x.key AS noegle,x.value AS v FROM jsonb_each(CASE WHEN jsonb_typeof(g.v)='object' THEN g.v END) x
      UNION ALL SELECT ARRAY['payloads',x.key],x.key,x.value FROM jsonb_each(CASE WHEN jsonb_typeof(g.v->'payloads')='object' THEN g.v->'payloads' END) x
      -- Importens egen godkendelse gælder hele listen: hver afgørelse for sig.
      UNION ALL SELECT ARRAY[x.key,'dispositioner',(d.nr-1)::text],NULL,d.value FROM jsonb_each(CASE WHEN jsonb_typeof(g.v)='object' THEN g.v END) x
        CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(x.value->'dispositioner')='array' THEN x.value->'dispositioner' END) WITH ORDINALITY d(value,nr)
      UNION ALL SELECT ARRAY[(x.nr-1)::text],x.value->>'element_id',x.value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(g.v)='array' THEN g.v END) WITH ORDINALITY x(value,nr)) e),
  -- OFFSET 0: ellers regnes nøglerne ud flere gange for hvert element.
  ramt AS MATERIALIZED (SELECT e.*,coalesce(n.k && k.helt,false) AS helt FROM element e LEFT JOIN kilde k ON k.source_id=e.source_id CROSS JOIN LATERAL (SELECT private.bogtekst_element_noegler(e.element_id,e.v) AS k OFFSET 0) n WHERE n.k && k.helt OR n.k && k.tekst
      OR EXISTS (SELECT 1 FROM valgt x WHERE x.source_id=e.source_id AND x.noegle=ANY(n.k) AND coalesce(coalesce(e.v->>'verbatim_text',e.v#>>'{narrative,text}')=x.tekst,true))),
  -- Kun hændelsen har kvitteringen, der siger, hvilken fortolkning en påstand blev til; godkendelsen har det samme element_id.
  krav AS MATERIALIZED (SELECT DISTINCT h.source_id,h.element_id,c.value->>'claim_id' AS claim FROM haendelse h CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(h.payload#>'{result_receipt,claims}')='array' THEN h.payload#>'{result_receipt,claims}' END) c
      WHERE c.value->>'interpretation_key'=ANY(v_fort::text[])),
  -- Et manifest er JSON skrevet som tekst; importens egen godkendelse bærer hele S3-manifester. Teksten kan ikke deles i elementer uden at
  -- skrive den om, så den dækkes helt, når en af nøglerne står i den som værdi, nøgle eller sidst i et element_id. Et manifest i et manifest
  -- har skråstreger foran citationstegnet.
  manifest AS (SELECT g.tabel,jsonb_build_object('id',g.id) AS pk,g.rod||'#'||b.sti::text AS kolonne FROM (
       SELECT tabel,to_jsonb(id) AS id,source_id,'authorized_elements' AS rod,v FROM godkendelse UNION ALL SELECT tabel,to_jsonb(id),source_id,'payload',payload FROM haendelse
       UNION ALL SELECT 'private.reimport_authorization',to_jsonb(id),source_id,'import_metadata',import_metadata FROM private.reimport_authorization WHERE source_id=ANY(v_kilder)) g
     JOIN (SELECT source_id,'[":]('||string_agg(DISTINCT regexp_replace(noegle,'([^[:alnum:]])','\\\1','g'),'|')||')\\*"' AS udtryk FROM (
         SELECT source_id,noegle FROM noegle UNION ALL SELECT source_id,noegle FROM valgt UNION ALL SELECT source_id,substr(element_id,strpos(element_id,':')+1) FROM krav) n GROUP BY 1) n ON n.source_id=g.source_id
     -- Kun en værdi med sådan en tekst gennemgås led for led: en godkendelse af en hel liste har titusindvis af led og som regel ingen.
     CROSS JOIN LATERAL private.bogtekst_manifester(g.v) b WHERE jsonb_path_exists(g.v,'strict $.** ? (@.type() == "string" && @ like_regex "^\\s*[\\[{]")') AND b.tekst ~ n.udtryk),
  -- En fortrudt imports kopier af de rækker, den slettede. Personens egne findes på det person-id, personaen var koblet til.
  kopi AS MATERIALIZED (SELECT f.*,c.source_id FROM private.creation_import_fortrydelse_raekke f JOIN private.creation_import_fortrydelse x ON x.id=f.fortrydelse_id JOIN private.creation_import c ON c.id=x.import_id WHERE c.source_id=ANY(v_kilder)),
  kopiperson AS MATERIALIZED (SELECT DISTINCT fortrydelse_id,(raekke->>'canonical_person_id')::bigint AS id FROM kopi WHERE tabel='private.source_persona_identity' AND (raekke->>'source_persona_id')::uuid=ANY(p_personaer)),
  -- En etiket, redaktøren har valgt, står også i det element, den er importeret fra, og i tilstanden på postens udgivelser.
  etiket AS MATERIALIZED (SELECT f.tabel,f.pk->>'id' AS id,x.sti,private.bogtekst_raekke(f.tabel,f.pk)#>x.sti AS v FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text)
      CROSS JOIN LATERAL (SELECT ARRAY[split_part(f.kolonne,'#',1)]||CASE WHEN strpos(f.kolonne,'#')>0 THEN substr(f.kolonne,strpos(f.kolonne,'#')+1)::text[] ELSE '{}' END AS sti) x
     WHERE f.tabel IN ('private.source_record_placement','public.lineage','public.lineage_scheme','public.lineage_scheme_entry')),
  placering AS MATERIALIZED (SELECT t.*,q.id AS post,q.source_id,q.record_key FROM etiket t JOIN private.source_record_placement p ON t.tabel='private.source_record_placement' AND p.id::text=t.id JOIN private.source_record q ON q.id=p.source_record_id),
  linje(tabel,id,source_id,kode) AS (SELECT 'public.lineage',id,source_id,kode FROM public.lineage UNION ALL SELECT 'public.lineage_scheme',id,source_id,NULL FROM public.lineage_scheme
      UNION ALL SELECT 'public.lineage_scheme_entry',n.id,s.source_id,n.code FROM public.lineage_scheme_entry n JOIN public.lineage_scheme s ON s.id=n.scheme_id),
  tilstand(tabel,pk,rod,sti,post,v) AS (
    SELECT 'private.narrative_publication_event',jsonb_build_object('id',e.id),x.k,'{}'::text[],e.source_record_id,x.v FROM private.narrative_publication_event e CROSS JOIN LATERAL (VALUES ('before_state',e.before_state),('after_state',e.after_state)) x(k,v)
    UNION ALL SELECT 'private.creation_import_fortrydelse_raekke',private.creation_import_pk('private.creation_import_fortrydelse_raekke',to_jsonb(q)-'source_id'),'raekke',ARRAY[k],(q.raekke->>'source_record_id')::uuid,q.raekke->k
      FROM kopi q CROSS JOIN unnest(ARRAY['before_state','after_state']) k WHERE q.tabel='private.narrative_publication_event'),
  etiketkopi(tabel,pk,rod,sti,nu,v) AS (
    SELECT e.tabel,e.pk,e.rod,e.sti||t.sti,e.v#>t.sti,t.v FROM placering t JOIN element e ON e.source_id=t.source_id AND e.element_id='record-placement:'||t.record_key
    UNION ALL SELECT s.tabel,s.pk,s.rod,s.sti||ARRAY['provenance','placements',(p.nr-1)::text]||t.sti,p.v#>t.sti,t.v FROM placering t JOIN tilstand s ON s.post=t.post
      CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(s.v#>'{provenance,placements}')='array' THEN s.v#>'{provenance,placements}' END) WITH ORDINALITY p(v,nr) WHERE p.v->>'record_placement_id'=t.id
    UNION ALL SELECT e.tabel,e.pk,e.rod,e.sti||y.sti,e.v#>y.sti,t.v FROM etiket t JOIN linje l ON l.tabel=t.tabel AND l.id::text=t.id JOIN element e ON e.source_id=l.source_id AND e.element_id LIKE 'structure-create:%' CROSS JOIN LATERAL (
      SELECT ARRAY['skema','label'] AS sti WHERE l.kode IS NULL
      UNION ALL SELECT ARRAY['linjer',(j.nr-1)::text,CASE t.tabel WHEN 'public.lineage' THEN t.sti[1] ELSE 'canonical_label' END] FROM jsonb_array_elements(CASE WHEN jsonb_typeof(e.v->'linjer')='array' THEN e.v->'linjer' END) WITH ORDINALITY j(v,nr) WHERE j.v->>'kode'=l.kode) y),
  ud(tabel,pk,kolonne,regel,fra,til) AS (
    SELECT tabel,pk,rod||'#'||sti::text,'hel',NULL::int,NULL::int FROM etiketkopi WHERE nu=v
    UNION ALL SELECT tabel,pk,rod||CASE WHEN sti='{}' THEN '' ELSE '#'||sti::text END,CASE WHEN helt THEN 'json_hel' ELSE 'json_tekst' END,NULL::int,NULL::int FROM ramt
    UNION ALL SELECT r.tabel,r.pk,r.rod||'#'||(r.sti||ARRAY['claims',(c.nr-1)::text])::text,'json_hel',NULL,NULL FROM element r CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(r.v->'claims')='array' THEN r.v->'claims' END) WITH ORDINALITY c(value,nr)
        JOIN krav k ON k.source_id=r.source_id AND k.element_id=r.element_id AND k.claim=c.value->>'claim_id'
    UNION ALL SELECT tabel,pk,kolonne,'hel',NULL,NULL FROM manifest
    UNION ALL SELECT 'private.creation_import_fortrydelse_raekke',private.creation_import_pk('private.creation_import_fortrydelse_raekke',to_jsonb(q)-'source_id'),'raekke','json_hel',NULL,NULL FROM kopi q
        WHERE EXISTS (SELECT 1 FROM kopiperson p WHERE p.fortrydelse_id=q.fortrydelse_id AND q.person_ids=ARRAY[p.id]) OR (q.raekke->>'source_persona_id')::uuid=ANY(p_personaer)
           OR (q.raekke->>'interpretation_key')::uuid=ANY(v_fort) OR (q.raekke->>'interpretation_id')::uuid IN (SELECT id FROM private.interpretation WHERE interpretation_key=ANY(v_fort)) OR (q.raekke->>'source_record_id')::uuid=ANY(v_egne)
    UNION ALL SELECT 'private.creation_import_fortrydelse_raekke',private.creation_import_pk('private.creation_import_fortrydelse_raekke',to_jsonb(q)-'source_id'),'raekke#{tekst}',CASE WHEN p.fra IS NULL THEN 'hel' ELSE 'stykke' END,p.fra,p.til
        FROM kopi b JOIN kopi q ON q.fortrydelse_id=b.fortrydelse_id AND q.tabel='narrative' AND q.raekke->'id'=b.raekke->'narrative_id' JOIN jsonb_to_recordset(v_poster) p(post uuid,nu text,fra int,til int) ON p.post=(b.raekke->>'source_record_id')::uuid
        WHERE b.tabel='private.narrative_record_publication' AND q.raekke->>'tekst'=p.nu
    -- Udgivelsens tilstand bærer hele biografien. Vælges de ældre udgaver, følger de tilstande, der ikke er lig den nuværende.
    UNION ALL SELECT 'private.narrative_publication_event',jsonb_build_object('id',e.id),x.k,'json_tekst',NULL,NULL FROM private.narrative_publication_event e CROSS JOIN LATERAL (VALUES ('before_state',e.before_state),('after_state',e.after_state)) x(k,v)
        WHERE e.source_id=ANY(v_kilder) AND (e.narrative_id IN (SELECT id FROM jsonb_to_recordset(v_bio) b(id bigint)) OR x.v#>>'{narrative,text}' IS DISTINCT FROM (SELECT n.tekst FROM public.narrative n WHERE n.id=e.narrative_id)
          AND e.narrative_id IN (SELECT (f.pk->>'id')::bigint FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb) WHERE f.tabel='public.change_event' AND f.pk->>'tabel'='narrative')))
  SELECT v||coalesce(jsonb_agg(to_jsonb(ud)),'[]') INTO v FROM ud;
  -- Er en slettet biografi dækket i kopien, følger kopierne af dens udgivelse.
  SELECT v||coalesce(jsonb_agg(jsonb_build_object('tabel','private.creation_import_fortrydelse_raekke','pk',private.creation_import_pk('private.creation_import_fortrydelse_raekke',to_jsonb(q)),'kolonne','raekke','regel','json_tekst','fra',NULL,'til',NULL)),'[]') INTO v
    FROM private.creation_import_fortrydelse_raekke q WHERE q.tabel='private.narrative_publication_event' AND EXISTS (SELECT 1 FROM jsonb_to_recordset(v) c(tabel text,pk jsonb) WHERE c.tabel='private.creation_import_fortrydelse_raekke' AND c.pk->>'tabel'='narrative'
      AND c.pk->>'fortrydelse_id'=q.fortrydelse_id::text AND c.pk#>'{pk,id}'=q.raekke->'narrative_id');
  -- Ændringsloggen følger rækken og slås kun op på dens nøgle; en slettet hændelse findes på biografiens person. En række, en fortrudt
  -- import har slettet, følger sin kopi.
  WITH kopi AS MATERIALIZED (SELECT 'public.'||(c.pk->>'tabel') AS tabel,c.pk->'pk' AS pk,c.kolonne,c.regel,c.fra,c.til,q.raekke FROM jsonb_to_recordset(v) c(tabel text,pk jsonb,kolonne text,regel text,fra int,til int)
      JOIN private.creation_import_fortrydelse_raekke q ON q.fortrydelse_id=(c.pk->>'fortrydelse_id')::uuid AND q.tabel=c.pk->>'tabel' AND q.pk=c.pk->'pk' WHERE c.tabel='private.creation_import_fortrydelse_raekke' AND c.pk->>'tabel' NOT LIKE 'private.%'),
  off AS MATERIALIZED (SELECT *,substr(tabel,8) AS navn,private.bogtekst_raekke(tabel,pk)->kolonne AS nu FROM jsonb_to_recordset(v_off) o(tabel text,pk jsonb,kolonne text,regel text,fra int,til int,alle boolean)
    UNION ALL SELECT k.tabel,k.pk,s.kolonne,CASE WHEN s.handling='daek_json' THEN 'json_hel' WHEN k.kolonne='raekke' THEN 'hel' ELSE k.regel END,k.fra,k.til,false,substr(k.tabel,8),k.raekke->s.kolonne FROM kopi k JOIN private.bogtekst_steder() s ON s.tabel=k.tabel AND s.handling IN ('daek_tekst','daek_json')
      WHERE k.kolonne IN ('raekke','raekke#'||ARRAY[s.kolonne]::text)),
  bio AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_bio) b(id bigint,subjekt text,tekst text,fra int,til int)),
  valgt AS (SELECT f.pk->>'tabel' AS navn,f.pk->>'id' AS id,f.kolonne FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb,kolonne text) WHERE f.tabel='public.change_event'),
  log AS MATERIALIZED (SELECT 'public.change_event' AS kopi,e.id,e.tabel,coalesce(e.efter,e.foer)->>'id' AS raekke,x.rod,x.o FROM private.bogtekst_log(ARRAY(SELECT navn||'|'||(pk->>'id') FROM off UNION SELECT subjekt FROM bio UNION SELECT navn||'|'||id FROM valgt)) e
      CROSS JOIN LATERAL (VALUES ('foer',e.foer),('efter',e.efter)) x(rod,o) WHERE x.o IS NOT NULL
    -- Importens skriveliste har kopier af de rækker, den ændrede.
    UNION ALL SELECT 'private.creation_import_write',w.id,w.tabel,w.pk->>'id',x.rod,x.o FROM private.creation_import_write w JOIN private.creation_import c ON c.id=w.import_id AND c.source_id=ANY(v_kilder)
      CROSS JOIN LATERAL (VALUES ('foer',w.foer),('efter',w.efter)) x(rod,o) WHERE x.o IS NOT NULL AND EXISTS (SELECT 1 FROM off WHERE off.navn=w.tabel AND off.pk->>'id'=w.pk->>'id')),
  ud AS (
    SELECT l.kopi,l.id,l.rod,o.kolonne,o.regel,o.fra,o.til FROM log l JOIN off o ON o.navn=l.tabel AND o.pk->>'id'=l.raekke
      WHERE o.alle OR l.o->o.kolonne=o.nu
    UNION ALL SELECT l.kopi,l.id,l.rod,k,'hel',NULL,NULL FROM log l JOIN bio b ON b.id=(l.o->>'narrative_id')::bigint CROSS JOIN unnest(ARRAY['klausul','noegle','date_raw']) k
      WHERE l.tabel='haendelse' AND (b.fra IS NULL OR (l.o->>'span_start')::int<b.til AND (l.o->>'span_start')::int+(l.o->>'span_laengde')::int>b.fra AND substr(b.tekst,(l.o->>'span_start')::int+1,(l.o->>'span_laengde')::int)=l.o->>'klausul')
    UNION ALL SELECT l.kopi,l.id,l.rod,w.kolonne,CASE s.handling WHEN 'daek_json' THEN 'json_hel' ELSE 'hel' END,NULL,NULL FROM log l JOIN valgt w ON w.navn=l.tabel AND w.id=l.raekke JOIN private.bogtekst_steder() s ON s.tabel='public.'||l.tabel AND s.kolonne=w.kolonne
      WHERE l.o->w.kolonne IS DISTINCT FROM private.bogtekst_raekke('public.'||l.tabel,jsonb_build_object('id',l.raekke))->w.kolonne)
  SELECT v||coalesce(jsonb_agg(jsonb_build_object('tabel',u.kopi,'pk',jsonb_build_object('id',u.id),'kolonne',u.rod||'#'||ARRAY[u.kolonne]::text,'regel',u.regel,'fra',u.fra,'til',u.til)),'[]') INTO v FROM ud u;

  -- Et led inde i noget, der dækkes helt, og et stykke inde i et større er allerede dækket.
  RETURN QUERY WITH alle AS MATERIALIZED (SELECT DISTINCT p.*,split_part(p.kolonne,'#',1) AS rod,CASE WHEN strpos(p.kolonne,'#')>0 THEN substr(p.kolonne,strpos(p.kolonne,'#')+1)::text[] ELSE '{}' END AS sti
      FROM jsonb_to_recordset(v) p(tabel text,pk jsonb,kolonne text,regel text,fra int,til int))
    SELECT a.tabel,a.pk,a.kolonne,a.regel,a.fra,a.til FROM alle a WHERE NOT EXISTS (SELECT 1 FROM alle b WHERE b.tabel=a.tabel AND b.pk=a.pk AND b.rod=a.rod AND (b.kolonne,b.regel,b.fra,b.til) IS DISTINCT FROM (a.kolonne,a.regel,a.fra,a.til)
        AND CASE WHEN b.regel IN ('hel','json_hel') THEN a.sti[1:cardinality(b.sti)]=b.sti AND (a.sti<>b.sti OR a.regel IN ('stykke','json_tekst')) ELSE a.regel='stykke' AND b.regel='stykke' AND a.sti=b.sti AND b.fra<=a.fra AND b.til>=a.til END)
     ORDER BY a.tabel COLLATE "C",a.pk::text COLLATE "C",a.kolonne COLLATE "C",a.regel COLLATE "C",a.fra,a.til;
END
$bogtekst_plan$;
CREATE OR REPLACE FUNCTION private.bogtekst_import_aaben(p_import_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_import_aaben$
BEGIN
  RETURN EXISTS (SELECT 1 FROM private.creation_import i WHERE i.id=p_import_id AND (i.status IN ('delvist skrevet','skrevet','skjult igen')
    OR i.status='forberedt' AND EXISTS (SELECT 1 FROM private.creation_import_batch b WHERE b.import_id=i.id)));
END
$bogtekst_import_aaben$;
CREATE OR REPLACE FUNCTION private.bogtekst_kontrol(p_person_id bigint, p_personaer uuid[], p_plan jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_kontrol$
DECLARE v_kilder bigint[]; v_navne jsonb; v_for text[]; v_sam text[]; v_sla text[]; v_aar text[]; v_ord text[]; v_par text[]; v_parled text[]; v_andre uuid[]; v_naer uuid[]; v_loes uuid[]; v_afvist uuid[]; v_personer bigint[]; v_naerposter uuid[]; v_om uuid[]; v_egne uuid[]; v_fam bigint[]; v_fast text[]; v_linjer jsonb; v_log jsonb; v_liste jsonb;
BEGIN
  SELECT coalesce(array_agg(source_id),'{}') INTO v_kilder FROM private.bogtekst_sletbar;
  v_navne:=private.bogtekst_soegenavne(p_person_id,p_personaer);
  v_for:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'fornavne')); v_sam:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'sammensatte'));
  v_sla:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'slaegtsnavne')); v_aar:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'foedselsaar')); v_ord:=v_for||v_sam||v_sla;
  -- »Z. Malurthøj«: parrene til bogtekst_find og det, teksten i den fælles form mindst må have, før det er værd at lede.
  v_par:=ARRAY(SELECT f||' '||s FROM unnest(v_for) f CROSS JOIN unnest(v_sla) s); v_parled:=ARRAY(SELECT DISTINCT left(f,n)||s FROM unnest(v_for) f CROSS JOIN unnest(v_sla) s CROSS JOIN generate_series(1,2) n);
  SELECT coalesce(jsonb_agg(DISTINCT jsonb_build_array(x.source_id,o.ord)),'[]') INTO v_liste FROM (SELECT s.source_id,g.navn FROM public.lineage_scheme s JOIN public.slaegt g ON g.id=s.slaegt_id WHERE s.source_id=ANY(v_kilder)
      UNION SELECT l.source_id,l.slaegtsnavn FROM public.lineage l WHERE l.source_id=ANY(v_kilder) UNION SELECT l.source_id,g.navn FROM public.lineage l JOIN public.slaegt g ON g.id=l.slaegt_id WHERE l.source_id=ANY(v_kilder)) x CROSS JOIN LATERAL private.bogtekst_navneord(ARRAY[x.navn]) o;
  -- De nærmeste: fra kilden, og når personen har en profil, fra familierne.
  SELECT coalesce(array_agg(id) FILTER (WHERE art='anden'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='naer'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='loes'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='afvist'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='om'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='egen'),'{}') INTO v_andre,v_naer,v_loes,v_afvist,v_om,v_egne FROM private.bogtekst_omfang(p_personaer,'{}');
  SELECT coalesce(array_agg(DISTINCT x.id),'{}') INTO v_personer FROM (
    SELECT canonical_person_id AS id FROM private.source_persona_identity WHERE source_persona_id=ANY(v_naer) AND decision_status='accepted'
    UNION SELECT b.person_id FROM public.family_member a JOIN public.family_member b ON b.family_id=a.family_id WHERE a.person_id=p_person_id) x WHERE x.id IS DISTINCT FROM p_person_id AND x.id IS NOT NULL;
  SELECT v_naer||coalesce(array_agg(source_persona_id),'{}') INTO v_naer FROM private.source_persona_identity WHERE canonical_person_id=ANY(v_personer) AND decision_status='accepted';
  SELECT v_andre||coalesce(array_agg(DISTINCT a.source_record_id),'{}') INTO v_naerposter FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id AND b.observation_kind NOT LIKE 'header%'
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.mention_role='primary' AND x.persona_id=ANY(v_naer||p_personaer);
  -- Det offentlige, der er bundet til personen på id, vises altid, til det er dækket: en påstand eller en relation, en fortolkning om personen er
  -- udgivet til, og en beskrivelse, der er skrevet efter personens egen post. Planen lader det stå, når en umærket bog også er kilden, og
  -- navnet står der ikke altid. Det, personsletningen selv sletter, er ikke med.
  v_fam:=ARRAY(SELECT id FROM private.person_purge_fam_del(p_person_id) UNION SELECT id FROM private.person_purge_familieindhold(p_person_id));
  v_fast:=ARRAY(WITH maal AS (SELECT p.target_type,p.target_id FROM private.interpretation i JOIN private.interpretation_promotion p ON p.interpretation_id=i.id AND p.target_type IN ('assertion','relation') WHERE i.interpretation_key=ANY(v_om)),
      om AS (SELECT * FROM maal UNION SELECT a.target_type,a.target_id FROM maal m JOIN public.assertion a ON m.target_type='assertion' AND a.id=m.target_id AND a.target_type='relation')
    SELECT o.target_type||'|'||o.target_id FROM om o LEFT JOIN public.assertion a ON o.target_type='assertion' AND a.id=o.target_id LEFT JOIN public.fact f ON a.target_type='fact' AND f.id=a.target_id
        LEFT JOIN public.relation r ON r.id=CASE WHEN o.target_type='relation' THEN o.target_id WHEN a.target_type='relation' THEN a.target_id END
      WHERE NOT EXISTS (SELECT 1 FROM (VALUES (f.subjekt_type,f.subjekt_id),(r.subjekt_type,r.subjekt_id),(r.objekt_type,r.objekt_id)) x(t,id) WHERE x.t='person' AND x.id=p_person_id OR x.t='family' AND x.id=ANY(v_fam))
    UNION SELECT 'entity_description|'||e.description_id FROM private.entity_description_source e WHERE e.source_record_id=ANY(v_egne));

  WITH celle AS MATERIALIZED (SELECT p.tabel,p.pk,jsonb_agg(to_jsonb(p)) AS celler FROM jsonb_to_recordset(p_plan) p(tabel text,pk jsonb,kolonne text,regel text,fra int,til int) GROUP BY 1,2),
  beroert AS MATERIALIZED (SELECT DISTINCT b.occurrence_id FROM celle c JOIN private.source_observation b ON b.id=(c.pk->>'id')::uuid WHERE c.tabel='private.source_observation' AND b.observation_kind NOT LIKE 'header%'),
  -- Hver posts gældende tekst. egen: hele posten dækkes. En forekomst uden godkendt kobling er sin egen gruppe uden post.
  forekomst AS (SELECT q.id AS post,q.source_id,f.id,q.id AS gruppe FROM private.source_record q CROSS JOIN LATERAL private.bogtekst_postens_forekomster(q.id) f(id) WHERE q.source_id=ANY(v_kilder)
    UNION ALL SELECT NULL,g.source_id,o.id,o.id FROM private.source_rendition g JOIN private.source_record_occurrence o ON o.rendition_id=g.id WHERE g.source_id=ANY(v_kilder)
      AND NOT EXISTS (SELECT 1 FROM private.source_record_anchor_event a WHERE a.occurrence_id=o.id AND a.decision_status='accepted')),
  post AS MATERIALIZED (
    SELECT q.post AS id,q.source_id,q.gruppe,b.page_from AS side,b.id AS helpost,b.occurrence_id,n.text_id,n.verbatim_text AS nu,x.tabel,x.pk,c.celler,b.occurrence_id IN (SELECT occurrence_id FROM beroert) AS beroert,
           EXISTS (SELECT 1 FROM jsonb_to_recordset(c.celler) y(kolonne text,regel text,fra int,til int) WHERE y.kolonne='verbatim_text' AND (y.regel='hel' OR y.fra=0 AND y.til=char_length(n.verbatim_text))) AS egen,coalesce(q.post=ANY(v_naerposter),false) AS naer
      FROM forekomst q JOIN private.source_observation b ON b.occurrence_id=q.id AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%' CROSS JOIN LATERAL private.helpost_text_current(b.id) n
      CROSS JOIN LATERAL (SELECT CASE WHEN n.text_id IS NULL THEN 'private.source_observation' ELSE 'private.source_observation_text' END AS tabel,jsonb_build_object('id',coalesce(n.text_id,b.id)) AS pk) x
      LEFT JOIN celle c ON c.tabel=x.tabel AND c.pk=x.pk),
  -- Forekomster, hvis tekst ikke er præcis postens eller overskriftens. Overskrifterne på deres plads har deres egen linje og er dækket med
  -- sort, så pladserne passer.
  skaev AS MATERIALIZED (
    SELECT o.id,g.source_id,o.page_from AS side,o.char_from,o.verbatim_text AS raa,private.bogtekst_daekket_raekke(NULL,jsonb_build_object('v',o.verbatim_text),
          (SELECT jsonb_agg(jsonb_build_object('kolonne','v','regel','stykke','fra',y.char_from-o.char_from,'til',y.char_from-o.char_from+char_length(y.verbatim_text))) FROM private.source_observation y
            WHERE y.occurrence_id=o.id AND y.observation_kind LIKE 'header%' AND substr(o.verbatim_text,y.char_from-o.char_from+1,char_length(y.verbatim_text))=y.verbatim_text))->>'v' AS tekst
      FROM private.source_rendition g JOIN private.source_record_occurrence o ON o.rendition_id=g.id WHERE g.source_id=ANY(v_kilder)
       AND NOT coalesce((SELECT bool_and(b.verbatim_text=o.verbatim_text) FROM private.source_observation b WHERE b.occurrence_id=o.id AND b.parent_observation_id IS NULL),false)),
  -- Postens ældre udgaver og dens forekomst, når den ikke er præcis posten. Dækker planen noget i posten, vises forekomsten altid, til et sted er
  -- valgt eller dækket.
  resten AS MATERIALIZED (
    SELECT p.*,x.aeldre,x.tabel AS xtabel,x.pk AS xpk,x.tekst,p.beroert AND NOT x.aeldre AND strpos(x.raa,'█')=0 AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel=x.tabel AND c.pk=jsonb_build_object('id',x.pk) AND c.celler @> '[{"kolonne":"verbatim_text"}]') AS altid FROM post p CROSS JOIN LATERAL (
      SELECT true AS aeldre,'private.source_observation' AS tabel,p.helpost AS pk,b.verbatim_text AS tekst,NULL AS raa FROM private.source_observation b WHERE b.id=p.helpost AND p.text_id IS NOT NULL
      UNION ALL SELECT true,'private.source_observation_text',t.id,t.verbatim_text,NULL FROM private.source_observation_text t WHERE t.observation_id=p.helpost AND t.id IS DISTINCT FROM p.text_id
      UNION ALL SELECT false,'private.source_record_occurrence',s.id,s.tekst,s.raa FROM skaev s WHERE s.id=p.occurrence_id) x WHERE x.tekst ~ '[[:alpha:]]'),
  -- Klausuler, der kun er bevis for en ugyldig forbindelse, og som ikke er dækket. Pladsen gælder kun i den udgave, klausulen er målt i.
  loesklausul AS MATERIALIZED (SELECT coalesce(k.parent_observation_id,k.id) AS helpost,k.parent_text_id,CASE WHEN g.id IS NOT NULL THEN k.post_char_from END AS fra,k.post_char_to AS til FROM private.source_observation k LEFT JOIN private.clause_observation_current g ON g.id=k.id
      WHERE k.id=ANY(v_loes) AND k.verbatim_text !~ '^█*$' AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',k.id))),
  -- En omtale af personen lagt direkte på posten og ikke inde i en klausul, planen dækker.
  loes AS (SELECT DISTINCT p.id FROM post p JOIN private.source_mention m ON m.observation_id=p.helpost JOIN private.source_persona_mention x ON x.mention_id=m.id WHERE p.beroert AND p.text_id IS NULL AND x.persona_id=ANY(p_personaer)
      AND NOT EXISTS (SELECT 1 FROM private.source_observation k JOIN private.clause_observation_current g ON g.id=k.id JOIN celle c ON c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',k.id) WHERE k.parent_observation_id=p.helpost
        AND k.post_char_from<=m.char_from AND k.post_char_to>=m.char_to AND c.celler @> '[{"kolonne":"verbatim_text","regel":"hel"}]')),
  -- Kildepersonas, der ikke er koblet til nogen. post: den post, personaen er om (primær), ellers en, den er nævnt i.
  loes_persona AS MATERIALIZED (SELECT s.id,s.source_id FROM private.source_persona s WHERE s.source_id=ANY(v_kilder) AND s.id<>ALL(p_personaer) AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id=s.id AND i.decision_status='accepted')),
  personanavn AS (SELECT n.persona_id,string_agg(n.navn,E'\n' ORDER BY n.navn COLLATE "C") AS tekst,array_agg(o.ord) AS foerste FROM private.bogtekst_personanavne(ARRAY(SELECT id FROM loes_persona)) n
      LEFT JOIN LATERAL (SELECT ord FROM private.bogtekst_navneord(ARRAY[n.navn]) WHERE foerste) o ON true GROUP BY 1),
  beroertperson AS MATERIALIZED (SELECT DISTINCT q.source_id,i.canonical_person_id AS person_id FROM post q JOIN private.source_observation k ON q.helpost IN (k.id,k.parent_observation_id) JOIN private.source_mention m ON m.observation_id=k.id
      JOIN private.source_persona_mention x ON x.mention_id=m.id AND x.mention_role='primary' JOIN private.source_persona_identity i ON i.source_persona_id=x.persona_id AND i.decision_status='accepted' WHERE q.beroert),
  bio AS MATERIALIZED (
    SELECT n.id,coalesce(p.source_id,n.source_id) AS source_id,n.side,n.tekst,p.id AS post,b.id IS NOT NULL AS bundet,p.id IS NOT NULL AND n.tekst=p.nu AND p.source_id IS NOT DISTINCT FROM n.source_id AS lig,c.celler,n.subjekt_type='person' AND n.subjekt_id=ANY(v_personer) OR coalesce(p.naer,false) AS naer,
           -- Posten er berørt, men biografien er en anden udgave eller har fået en anden kilde, eller den er slet ikke bundet til posten.
           c.celler IS NULL AND (coalesce(p.beroert AND (n.tekst<>p.nu OR p.source_id IS DISTINCT FROM n.source_id),false) OR b.id IS NULL AND n.source_id IS NOT NULL AND n.subjekt_type='person' AND (n.source_id,n.subjekt_id) IN (SELECT source_id,person_id FROM beroertperson)) AS altid
      FROM public.narrative n LEFT JOIN private.narrative_record_publication b ON b.narrative_id=n.id LEFT JOIN post p ON p.id=b.source_record_id LEFT JOIN celle c ON c.tabel='public.narrative' AND c.pk=jsonb_build_object('id',n.id)
     WHERE (n.source_id=ANY(v_kilder) OR p.beroert OR n.source_id IS NULL AND n.subjekt_type='person' AND n.subjekt_id=ANY(v_personer)) AND NOT (n.subjekt_type='person' AND n.subjekt_id IS NOT DISTINCT FROM p_person_id)),
  -- Biografiernes tidligere udgaver i ændringsloggen, dem, planen ikke dækker: én linje pr. biografi.
  bioudgave AS MATERIALIZED (SELECT b.id,b.source_id,b.naer,b.altid OR b.celler IS NOT NULL AS altid,count(DISTINCT e.id) AS antal,string_agg(DISTINCT x.t,E'\n\n') AS tekst
      FROM (SELECT DISTINCT ON (id) * FROM bio ORDER BY id) b JOIN private.bogtekst_log(ARRAY(SELECT 'narrative|'||id FROM bio)) e ON e.tabel='narrative' AND coalesce(e.efter,e.foer)->>'id'=b.id::text CROSS JOIN LATERAL (VALUES ('foer',e.foer->>'tekst'),('efter',e.efter->>'tekst')) x(rod,t)
     WHERE x.t<>b.tekst AND x.t !~ '^█*$' AND NOT EXISTS (SELECT 1 FROM celle c CROSS JOIN LATERAL jsonb_array_elements(c.celler) y WHERE c.tabel='public.change_event' AND c.pk=jsonb_build_object('id',e.id) AND y->>'kolonne'=x.rod||'#{tekst}') GROUP BY 1,2,3,4),
  hoved AS MATERIALIZED (SELECT b.id,b.page_from AS side,g.source_id,b.verbatim_text AS tekst,c.celler IS NOT NULL AS daekket FROM private.source_rendition g JOIN private.source_record_occurrence o ON o.rendition_id=g.id JOIN private.source_observation b ON b.occurrence_id=o.id
      LEFT JOIN celle c ON c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',b.id) WHERE g.source_id=ANY(v_kilder) AND b.observation_kind LIKE 'header%'),
  etiket AS (
    SELECT q.source_id,'private.source_record_placement' AS tabel,to_jsonb(p) AS raekke,e.kolonne,e.tekst,q.id=ANY(v_naerposter) AS naer FROM private.source_record q JOIN private.source_record_placement p ON p.source_record_id=q.id
        CROSS JOIN LATERAL (SELECT * FROM (VALUES ('generation_label_raw',p.generation_label_raw),('kuld_label',p.kuld_label)) x(kolonne,tekst)
          UNION ALL SELECT 'section_path#'||ARRAY[(x.nr-1)::text]::text,x.tekst FROM unnest(p.section_path) WITH ORDINALITY x(tekst,nr)) e WHERE q.source_id=ANY(v_kilder)
    UNION ALL SELECT k.source_id,'private.person_kilde_koordinat',to_jsonb(k),'kuld_label',k.kuld_label,k.person_id=ANY(v_personer) FROM private.person_kilde_koordinat k WHERE k.source_id=ANY(v_kilder) AND k.person_id IS DISTINCT FROM p_person_id
    UNION ALL SELECT x.source_id,'public.person_external_id',to_jsonb(x),e.kolonne,e.tekst,x.person_id=ANY(v_personer) FROM public.person_external_id x CROSS JOIN LATERAL (VALUES ('linje',x.linje),('kuld',x.kuld)) e(kolonne,tekst) WHERE x.source_id=ANY(v_kilder) AND x.person_id IS DISTINCT FROM p_person_id
    UNION ALL SELECT l.source_id,'public.lineage',to_jsonb(l),e.kolonne,e.tekst,false FROM public.lineage l CROSS JOIN LATERAL (VALUES ('navn',l.navn),('canonical_label',l.canonical_label)) e(kolonne,tekst) WHERE l.source_id=ANY(v_kilder)
    UNION ALL SELECT s.source_id,'public.lineage_scheme',to_jsonb(s),'label',s.label,false FROM public.lineage_scheme s WHERE s.source_id=ANY(v_kilder)
    UNION ALL SELECT s.source_id,'public.lineage_scheme_entry',to_jsonb(n),'label',n.label,false FROM public.lineage_scheme s JOIN public.lineage_scheme_entry n ON n.scheme_id=s.id WHERE s.source_id=ANY(v_kilder)),
  -- Påstande med henvisning til en mærket kilde, de nærmestes påstande uden kilde og dem, der altid vises.
  paastand AS MATERIALIZED (SELECT a.*,c.source_id,f.subjekt_type='person' AND f.subjekt_id=ANY(v_personer) AS naer,'assertion|'||a.id=ANY(v_fast) AS altid FROM public.assertion a LEFT JOIN LATERAL (SELECT min(c.source_id) FILTER (WHERE c.source_id=ANY(v_kilder)) AS source_id,count(c.source_id) AS n FROM public.citation c WHERE c.assertion_id=a.id) c ON true
      LEFT JOIN public.fact f ON a.target_type='fact' AND f.id=a.target_id
     WHERE (c.source_id IS NOT NULL OR 'assertion|'||a.id=ANY(v_fast) OR c.n=0 AND f.subjekt_type='person' AND f.subjekt_id=ANY(v_personer)) AND NOT coalesce(f.subjekt_type='person' AND f.subjekt_id=p_person_id,false)),
  offentlig(source_id,grund,tabel,raekke,kolonne,vaerdi,naer,altid) AS (
    SELECT NULL::bigint,'fri_tekst','public.note',to_jsonb(n),'indhold',to_jsonb(n.indhold),true,false FROM public.note n WHERE n.target_type='person' AND n.target_id=ANY(v_personer)
    UNION ALL SELECT NULL,'fri_tekst','public.story',to_jsonb(s),k,to_jsonb(s)->k,true,false FROM public.story s CROSS JOIN unnest(ARRAY['titel','tekst','date_raw']) k WHERE s.subjekt_type='person' AND s.subjekt_id=ANY(v_personer)
    UNION ALL SELECT NULL,'fri_tekst','public.suggestion',to_jsonb(s),k,to_jsonb(s)->k,true,false FROM public.suggestion s CROSS JOIN unnest(ARRAY['vaerdi','note','kilde_fritekst','payload']) k WHERE s.subjekt_type='person' AND s.subjekt_id=ANY(v_personer)
    UNION ALL SELECT NULL,'anden_oplysning','public.change_set',to_jsonb(c),'summary',to_jsonb(c.summary),coalesce(c.subjekt_type='person' AND c.subjekt_id=ANY(v_personer),false),false FROM public.change_set c WHERE NOT coalesce(c.subjekt_type='person' AND c.subjekt_id=p_person_id,false)
    UNION ALL SELECT p.source_id,'anden_oplysning','public.assertion',to_jsonb(p),k,to_jsonb(p)->k,coalesce(p.naer,false),p.altid FROM paastand p CROSS JOIN unnest(ARRAY['vaerdi_tekst','date_raw']) k
    UNION ALL SELECT c.source_id,'anden_oplysning','public.citation',to_jsonb(c),'citat_tekst',to_jsonb(c.citat_tekst),coalesce(p.naer,false),p.altid FROM public.citation c JOIN paastand p ON p.id=c.assertion_id WHERE c.source_id=ANY(v_kilder) OR c.source_id IS NULL
    UNION ALL SELECT p.source_id,'anden_oplysning','public.paastand_korrektion',to_jsonb(k),x,to_jsonb(k)->x,coalesce(p.naer,false),p.altid FROM public.paastand_korrektion k JOIN paastand p ON p.id=k.assertion_id CROSS JOIN unnest(ARRAY['foer','efter']) x
    UNION ALL SELECT s.id,'anden_oplysning','public.import_korrektion',to_jsonb(k),x,to_jsonb(k)->x,false,false FROM public.source s JOIN public.import_korrektion k ON k.import_key=s.import_key CROSS JOIN unnest(ARRAY['importeret','korrigeret']) x WHERE s.id=ANY(v_kilder)
    UNION ALL SELECT p.source_id,'anden_oplysning','public.relation',to_jsonb(r),x,to_jsonb(r)->x,'person' IN (r.subjekt_type,r.objekt_type) AND (r.subjekt_id=ANY(v_personer) OR r.objekt_id=ANY(v_personer)),r.altid FROM (SELECT r.*,'relation|'||r.id=ANY(v_fast) AS altid FROM public.relation r) r LEFT JOIN (SELECT target_id,min(source_id) AS source_id FROM paastand WHERE target_type='relation' GROUP BY 1) p ON p.target_id=r.id CROSS JOIN unnest(ARRAY['periode_raw','kvalifikator']) x WHERE r.altid OR p.target_id IS NOT NULL
    UNION ALL SELECT p.source_id,'anden_oplysning','public.coat_of_arms',to_jsonb(r),x,to_jsonb(r)->x,false,false FROM paastand p JOIN public.coat_of_arms r ON p.target_type='coat_of_arms' AND r.id=p.target_id CROSS JOIN unnest(ARRAY['note','blasonering']) x
    UNION ALL SELECT q.source_id,'anden_oplysning','public.entity_description',to_jsonb(d),'tekst',to_jsonb(d.tekst),false,'entity_description|'||d.id=ANY(v_fast) FROM private.entity_description_source e JOIN private.source_record q ON q.id=e.source_record_id AND q.source_id=ANY(v_kilder) JOIN public.entity_description d ON d.id=e.description_id),
  note AS (SELECT n.*,private.bogtekst_kilde(n.tabel,n.raekke) AS source_id,CASE WHEN n.tabel='private.interpretation' THEN (SELECT min(a.source_record_id::text)::uuid FROM private.interpretation_observation x JOIN private.source_observation b ON b.id=x.observation_id
             JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.interpretation_id=(n.raekke->>'id')::uuid) ELSE coalesce((n.raekke->>'source_record_id')::uuid,(SELECT p.source_record_id FROM private.source_record_placement p WHERE n.tabel='private.source_record_placement_decision' AND p.id=(n.raekke->>'placement_id')::uuid)) END AS post
      FROM private.bogtekst_noter(v_kilder,v_parled||ARRAY(SELECT o FROM unnest(v_ord) o WHERE EXISTS (SELECT 1 FROM unnest(v_kilder) s WHERE NOT (o=ANY(v_sla) AND v_liste @> jsonb_build_array(jsonb_build_array(s,o)))))) n WHERE NOT (n.tabel='private.creation_import_fortrydelse_raekke' AND n.raekke->'person_ids'=jsonb_build_array(p_person_id))),
  kand(nr,grund,source_id,side,post,persona,foerste,tabel,pk,raekke,kolonne,vaerdi,naer,altid,kopi) AS MATERIALIZED (
    SELECT row_number() OVER (),q.* FROM (
    SELECT CASE WHEN p.beroert AND p.celler IS NULL OR p.helpost IN (SELECT helpost FROM loesklausul) THEN 'rettet_uden_binding' WHEN p.id IN (SELECT id FROM loes) THEN 'omtale_uden_klausul' WHEN p.naer THEN 'navn_staar_stadig' ELSE 'ligner_ikke_bundet' END AS grund,
           p.source_id,p.side::text,p.id AS post,NULL::uuid AS persona,NULL::text[] AS foerste,p.tabel,p.pk,jsonb_build_object('gruppe',p.gruppe,'rang',1) AS raekke,'verbatim_text' AS kolonne,to_jsonb(p.nu) AS vaerdi,p.naer,
           p.beroert AND p.celler IS NULL OR p.helpost IN (SELECT helpost FROM loesklausul) OR coalesce(p.id IN (SELECT id FROM loes),false) AS altid,false AS kopi
      FROM post p WHERE NOT p.egen AND p.nu !~ '^█*$'
    UNION ALL SELECT CASE WHEN r.aeldre THEN 'aeldre_udgave' WHEN r.naer THEN 'navn_staar_stadig' ELSE 'ligner_ikke_bundet' END,r.source_id,r.side::text,r.id,NULL,NULL,r.xtabel,jsonb_build_object('id',r.xpk),jsonb_build_object('gruppe',r.gruppe,'rang',CASE WHEN r.aeldre THEN 3 ELSE 2 END),
           'verbatim_text',to_jsonb(r.tekst),r.naer,r.altid,false FROM resten r
    UNION ALL SELECT 'ligner_ikke_bundet',s.source_id,s.side::text,NULL,NULL,NULL,'private.source_record_occurrence',jsonb_build_object('id',s.id),NULL,'verbatim_text',to_jsonb(s.tekst),false,false,false FROM skaev s WHERE s.id NOT IN (SELECT occurrence_id FROM post)
    UNION ALL SELECT 'aeldre_udgave',b.source_id,NULL,NULL,NULL,NULL,'public.change_event',jsonb_build_object('tabel','narrative','id',b.id),jsonb_build_object('antal',b.antal),'tekst',to_jsonb(b.tekst),b.naer,b.altid,false FROM bioudgave b
    -- En afvist forbindelse dækkes ikke, men vises, til redaktøren har valgt den.
    UNION ALL SELECT 'anden_oplysning',i.source_id,NULL,NULL,NULL,NULL,'private.interpretation',jsonb_build_object('id',i.id),NULL,'value',i.value,false,true,false FROM private.interpretation i
      WHERE i.id=ANY(v_afvist) AND strpos(i.value::text,'█')=0 AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='private.interpretation' AND c.pk=jsonb_build_object('id',i.id))
    UNION ALL SELECT 'ubundet_person',s.source_id,o.side::text,o.id,s.id,n.foerste,NULL,NULL,CASE WHEN o.primaer THEN jsonb_build_object('gruppe',o.gruppe,'rang',0) END,CASE WHEN o.primaer THEN 'primaer' END,to_jsonb(n.tekst),false,false,false FROM loes_persona s JOIN personanavn n ON n.persona_id=s.id
      LEFT JOIN LATERAL (SELECT p.id,p.side,p.gruppe,x.mention_role='primary' AND b.id=p.helpost AS primaer FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id JOIN post p ON p.helpost IN (b.id,b.parent_observation_id)
         WHERE x.persona_id=s.id ORDER BY x.mention_role='primary' AND b.id=p.helpost DESC,p.id LIMIT 1) o ON true
    UNION ALL SELECT CASE WHEN b.bundet THEN 'biografi_aendret' ELSE 'biografi_uden_binding' END,b.source_id,b.side,b.post,NULL,NULL,'public.narrative',jsonb_build_object('id',b.id),NULL,'tekst',to_jsonb(b.tekst),b.naer,b.altid,b.lig FROM bio b
    -- En hændelse med en plads, der stadig passer, følger sin biografi. En uden vises: i en biografi, der er dækket i stykker, også uden navn.
    UNION ALL SELECT 'haendelse_uden_position',b.source_id,b.side,b.post,NULL,NULL,'public.haendelse',jsonb_build_object('id',h.id),NULL,'klausul',to_jsonb(h.klausul),b.naer,b.celler IS NOT NULL AND NOT b.celler @> '[{"kolonne":"tekst","regel":"hel"}]',false
      FROM bio b JOIN public.haendelse h ON h.narrative_id=b.id WHERE (substr(b.tekst,h.span_start+1,h.span_laengde)=h.klausul) IS NOT TRUE AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='public.haendelse' AND c.pk=jsonb_build_object('id',h.id))
    UNION ALL SELECT 'overskrift',h.source_id,h.side::text,NULL,NULL,NULL,'private.source_observation',jsonb_build_object('id',h.id),NULL,'verbatim_text',to_jsonb(h.tekst),false,false,false FROM hoved h WHERE NOT h.daekket
    UNION ALL SELECT CASE WHEN x.kopi THEN 'overskrift_kopi' ELSE 'overskrift' END,e.source_id,NULL,NULL,NULL,NULL,e.tabel,NULL,e.raekke,e.kolonne,to_jsonb(e.tekst),e.naer,x.kopi,false FROM etiket e CROSS JOIN LATERAL (SELECT e.tekst IN (SELECT tekst FROM hoved WHERE daekket) AS kopi) x WHERE e.tekst IS NOT NULL
    UNION ALL SELECT o.grund,o.source_id,NULL,NULL,NULL,NULL,o.tabel,NULL,o.raekke,o.kolonne,o.vaerdi,o.naer,o.altid,false FROM offentlig o WHERE jsonb_typeof(o.vaerdi)<>'null'
    UNION ALL SELECT CASE WHEN n.tabel IN ('private.interpretation','private.extraction_run','private.source_rendition','private.source_persona_identity_candidate_run','private.creation_import_disposition','private.creation_import_fortrydelse_raekke') THEN 'anden_oplysning' ELSE 'andens_note' END,
        n.source_id,NULL,n.post,(n.raekke->>'source_persona_id')::uuid,NULL,n.tabel,n.pk,NULL,n.kolonne,n.vaerdi,coalesce(n.post=ANY(v_naerposter),false) OR coalesce((n.raekke->>'source_persona_id')::uuid=ANY(v_naer),false),false,n.tabel='private.interpretation' FROM note n) q),
  -- Listens eget slægtsnavn står overalt i den og siger intet, undtagen efter et bogstav.
  soegeord AS MATERIALIZED (SELECT s.source_id,x.ord||v_par AS ord,x.ord||v_parled AS led FROM unnest(0||v_kilder) s(source_id) CROSS JOIN LATERAL (SELECT ARRAY(SELECT o FROM unnest(v_ord) o WHERE NOT (o=ANY(v_sla) AND v_liste @> jsonb_build_array(jsonb_build_array(s.source_id,o)))) AS ord) x),
  -- De, der har et af ordene, med planen lagt på. helt: der er intet tilbage at dække i feltet.
  tekst AS MATERIALIZED (
    SELECT k.nr,private.bogtekst_daek_json(d.v,false)=d.v AS helt,CASE WHEN jsonb_typeof(d.v)='string' THEN d.v#>>'{}' ELSE regexp_replace(d.v::text,'\\[nrt]',' ','g') END AS t,jsonb_typeof(d.v)='string' AS fri,x.pk,k.ord
      FROM (SELECT k.*,g.ord FROM kand k JOIN soegeord g ON g.source_id=coalesce(k.source_id,0) WHERE k.altid OR EXISTS (SELECT 1 FROM private.bogtekst_normal(CASE WHEN jsonb_typeof(k.vaerdi)='string' THEN k.vaerdi#>>'{}' ELSE regexp_replace(k.vaerdi::text,'\\[nrt]',' ','g') END) n CROSS JOIN unnest(g.led) o WHERE strpos(n,o)>0)) k
      CROSS JOIN LATERAL (SELECT CASE WHEN k.pk IS NOT NULL OR k.tabel IS NULL THEN k.pk ELSE private.creation_import_pk(regexp_replace(k.tabel,'^public\.',''),k.raekke) END AS pk) x
      LEFT JOIN celle c ON c.tabel=k.tabel AND c.pk=x.pk
      CROSS JOIN LATERAL (SELECT CASE WHEN c.celler IS NULL THEN k.vaerdi ELSE private.bogtekst_daekket_raekke(k.tabel,jsonb_build_object('v',k.vaerdi),
        (SELECT coalesce(jsonb_agg(y||jsonb_build_object('kolonne','v'||substr(y->>'kolonne',char_length(k.kolonne)+1))),'[]') FROM jsonb_array_elements(c.celler) y WHERE y->>'kolonne'=k.kolonne OR starts_with(y->>'kolonne',k.kolonne||'#')))->'v' END AS v) d),
  -- Uden ord: klausulen, der kun hænger på en ugyldig forbindelse, er selv et sted, der kan vælges. Det samme er det dækkede i en post på dets
  -- plads i forekomsten.
  fund AS MATERIALIZED (SELECT t.nr,f.* FROM tekst t CROSS JOIN LATERAL private.bogtekst_find(t.t,t.ord||v_aar) f
    UNION ALL SELECT k.nr,NULL,l.fra,l.til FROM kand k JOIN post p ON p.tabel=k.tabel AND p.pk=k.pk JOIN loesklausul l ON l.helpost=p.helpost AND l.parent_text_id IS NOT DISTINCT FROM p.text_id WHERE k.grund='rettet_uden_binding' AND l.fra IS NOT NULL
    UNION ALL SELECT k.nr,NULL,x.start+coalesce(y.fra,0),x.start+coalesce(y.til,char_length(b.verbatim_text)) FROM kand k JOIN skaev s ON k.altid AND k.tabel='private.source_record_occurrence' AND k.pk=jsonb_build_object('id',s.id) JOIN post p ON p.occurrence_id=s.id
        JOIN private.source_observation b ON b.id=p.helpost JOIN celle c ON c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',b.id) CROSS JOIN LATERAL jsonb_to_recordset(c.celler) y(kolonne text,fra int,til int)
        CROSS JOIN LATERAL (SELECT b.char_from-s.char_from AS start) x WHERE y.kolonne='verbatim_text' AND substr(s.raa,x.start+1,char_length(b.verbatim_text))=b.verbatim_text),
  maal AS (SELECT k.*,t.t,t.fri,t.helt,t.pk AS pk2,f.navne,f.point,f.fornavn,CASE WHEN t.fri THEN f.steder END AS steder,
             CASE WHEN k.altid AND NOT t.helt OR k.naer AND f.navne>0 OR f.point>=2 THEN 'vis' WHEN f.fornavn IS NOT NULL AND (k.foerste IS NULL OR EXISTS (SELECT 1 FROM unnest(k.foerste) e WHERE starts_with(f.fornavn,e))) THEN 'enkelt' END AS klasse
      FROM kand k JOIN tekst t ON t.nr=k.nr LEFT JOIN LATERAL (SELECT count(*) FILTER (WHERE f.ord=ANY(v_ord)) AS navne,min(f.ord) FILTER (WHERE f.ord=ANY(v_for)) AS fornavn,
          count(DISTINCT f.ord) FILTER (WHERE f.ord=ANY(v_for))+2*max((f.ord=ANY(v_sam))::int)+max((f.ord=ANY(v_sla) AND f.ord<>ALL(v_for))::int)+max((f.ord=ANY(v_aar))::int) AS point,
          (SELECT jsonb_agg(jsonb_build_object('fra',s.fra,'til',s.til) ORDER BY s.fra) FROM (SELECT DISTINCT y.fra,y.til FROM fund y WHERE y.nr=k.nr AND (y.ord IS NULL OR y.ord=ANY(v_ord))) s) AS steder FROM fund f WHERE f.nr=k.nr) f ON true),
  -- Én linje pr. post: linjen med nr viger for den med for_nr. En ubundet kildeperson overtager postens linje, den gældende tekst går forud for
  -- det uden for posten og for de ældre udgaver, og en biografi og en fortolkning, der er kopier, viger for posten eller kildepersonen.
  viger AS MATERIALIZED (
    SELECT t.nr,v.nr AS for_nr FROM maal t JOIN maal v ON v.raekke->>'gruppe'=t.raekke->>'gruppe' WHERE t.klasse IS NOT NULL AND v.klasse IS NOT NULL AND NOT t.altid AND t.kolonne='verbatim_text'
       AND (v.grund='ubundet_person' OR (t.raekke->'rang')>'1' AND (v.raekke->'rang',v.nr)<(t.raekke->'rang',t.nr))
    UNION SELECT t.nr,v.nr FROM maal t JOIN maal v ON v.post=t.post AND v.kolonne IN ('verbatim_text','primaer') WHERE t.kopi AND t.klasse IS NOT NULL AND v.klasse IS NOT NULL AND NOT v.kopi
    UNION SELECT t.nr,v.nr FROM maal t JOIN maal v ON v.persona=t.persona AND v.grund='ubundet_person' WHERE t.kopi AND t.tabel='private.interpretation' AND t.klasse IS NOT NULL AND v.klasse IS NOT NULL),
  -- Den, der overtager en linje, arver dens klasse: et sikkert sted må ikke ende i antallet.
  valgt AS MATERIALIZED (SELECT m.nr,m.grund,m.source_id,m.side,m.post,m.persona,m.tabel,m.raekke,m.kolonne,m.t,m.fri,m.helt,m.pk2,m.fornavn,m.steder,p.steder AS poststeder,p.tabel AS posttabel,p.pk2 AS postpk,
        CASE WHEN EXISTS (SELECT 1 FROM viger x JOIN maal t ON t.nr=x.nr WHERE x.for_nr=m.nr AND t.klasse='vis') THEN 'vis' ELSE m.klasse END AS klasse
      FROM maal m LEFT JOIN LATERAL (SELECT q.* FROM maal q WHERE m.kolonne='primaer' AND q.raekke->>'gruppe'=m.raekke->>'gruppe' AND q.kolonne='verbatim_text' AND q.klasse IS NOT NULL ORDER BY q.raekke->'rang',q.nr LIMIT 1) p ON true
     WHERE m.klasse IS NOT NULL AND m.nr NOT IN (SELECT nr FROM viger)),
  -- Den samme etiket eller note i flere rækker er ét sted i bogen.
  talt AS (SELECT v.*,a.antal FROM valgt v LEFT JOIN (SELECT source_id,fornavn,count(DISTINCT CASE WHEN kolonne='verbatim_text' AND post IS NOT NULL OR grund='ubundet_person' THEN nr::text ELSE md5(t) END) AS antal FROM valgt WHERE klasse='enkelt' GROUP BY 1,2) a
      ON v.klasse='enkelt' AND a.source_id IS NOT DISTINCT FROM v.source_id AND a.fornavn=v.fornavn),
  ud AS (
    SELECT jsonb_strip_nulls(jsonb_build_object('grund',grund,'source_id',source_id,'side',side,'source_record_id',post,'persona_id',CASE WHEN grund='ubundet_person' THEN persona END,'tabel',coalesce(tabel,posttabel),'pk',coalesce(pk2,postpk),
             'kolonne',CASE WHEN grund<>'ubundet_person' THEN kolonne WHEN posttabel IS NOT NULL THEN 'verbatim_text' END,'steder',CASE WHEN grund='ubundet_person' THEN poststeder WHEN fri AND tabel<>'public.change_event' THEN coalesce(steder,'[]') END,'antal',raekke->'antal','kan_daekkes',CASE WHEN helt AND tabel IS NOT NULL THEN false END)) AS l FROM talt WHERE klasse='vis' OR antal<=5
    UNION ALL SELECT DISTINCT jsonb_strip_nulls(jsonb_build_object('grund','navn_for_almindeligt','source_id',source_id,'antal',antal)) FROM talt WHERE antal>5
    UNION ALL SELECT jsonb_build_object('grund','navn_ikke_soegt','antal',jsonb_array_length(v_navne->'ikke_soegt')) WHERE v_navne->'ikke_soegt'<>'[]' AND v_ord<>'{}'
    UNION ALL SELECT jsonb_build_object('grund','intet_navn') WHERE v_ord='{}')
  SELECT coalesce((SELECT jsonb_agg(l) FROM ud),'[]'),
    coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.pk->'id','k',y->>'kolonne')) FROM celle c CROSS JOIN LATERAL jsonb_array_elements(c.celler) y WHERE c.tabel='public.change_event'),'[]')
    INTO v_linjer,v_log;

  -- Tidligere udgaver i ændringsloggen af de nærmestes andre rækker, af det, der altid vises, og af det, en fortrudt import har slettet: én linje pr. felt. Biografierne, der findes, er
  -- med ovenfor, og det, der kun er fra en umærket bog, bliver.
  WITH fakta AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=ANY(v_personer)),
  udgave AS MATERIALIZED (SELECT DISTINCT e.id,e.tabel,coalesce(e.efter,e.foer)->'id' AS raekke,s.kolonne,x.o->s.kolonne AS v,(coalesce(e.efter,e.foer)->>'source_id')::bigint AS source_id,y.altid
      FROM private.bogtekst_log(v_fast||ARRAY(SELECT 'person|'||x FROM unnest(v_personer) x UNION SELECT (l#>>'{pk,tabel}')||'|'||(l#>>'{pk,pk,id}') FROM jsonb_array_elements(v_linjer) l WHERE l->>'tabel'='private.creation_import_fortrydelse_raekke' UNION SELECT 'fact|'||id FROM fakta UNION SELECT 'assertion|'||a.id FROM public.assertion a JOIN fakta ON a.target_type='fact' AND a.target_id=fakta.id)) e
      CROSS JOIN LATERAL (VALUES ('foer',e.foer),('efter',e.efter)) x(rod,o) JOIN private.bogtekst_steder() s ON s.tabel='public.'||e.tabel AND s.handling IN ('daek_tekst','daek_json')
      CROSS JOIN LATERAL (SELECT coalesce(e.tabel||'|'||(coalesce(e.efter,e.foer)->>'id')=ANY(v_fast) OR e.tabel IN ('citation','paastand_korrektion') AND 'assertion|'||(coalesce(e.efter,e.foer)->>'assertion_id')=ANY(v_fast),false) AS altid) y
     WHERE jsonb_typeof(x.o->s.kolonne)<>'null' AND NOT coalesce((e.tabel='citation' OR NOT y.altid) AND private.bogtekst_kilde('public.'||e.tabel,coalesce(e.efter,e.foer))<>ALL(v_kilder) OR e.tabel='narrative' AND EXISTS (SELECT 1 FROM public.narrative n WHERE n.id=(coalesce(e.efter,e.foer)->>'id')::bigint),false) AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_log) c WHERE c->>'id'=e.id::text AND c->>'k'=x.rod||'#'||ARRAY[s.kolonne]::text)),
  ramt AS MATERIALIZED (SELECT * FROM udgave u WHERE u.altid AND private.bogtekst_daek_json(u.v,false)<>u.v OR EXISTS (SELECT 1 FROM private.bogtekst_find(CASE WHEN jsonb_typeof(u.v)='string' THEN u.v#>>'{}' ELSE regexp_replace(u.v::text,'\\[nrt]',' ','g') END,v_ord||v_par))),
  nu AS MATERIALIZED (SELECT r.*,private.bogtekst_raekke('public.'||r.tabel,jsonb_build_object('id',r.raekke))->r.kolonne AS v FROM (SELECT DISTINCT tabel,raekke,kolonne FROM ramt) r)
  SELECT v_linjer||coalesce(jsonb_agg(l),'[]') INTO v_linjer FROM (SELECT jsonb_strip_nulls(jsonb_build_object('grund','aeldre_udgave','source_id',min(r.source_id),'tabel','public.change_event','pk',jsonb_build_object('tabel',r.tabel,'id',r.raekke),'kolonne',r.kolonne,'antal',count(DISTINCT r.id),'kan_daekkes',CASE WHEN bool_and(private.bogtekst_daek_json(r.v,false)=r.v) THEN false END)) AS l
      FROM ramt r JOIN nu ON (nu.tabel,nu.raekke,nu.kolonne)=(r.tabel,r.raekke,r.kolonne) WHERE r.v IS DISTINCT FROM nu.v GROUP BY r.tabel,r.raekke,r.kolonne) q;
  -- kan_daekkes: om linjen kan vælges, eller den kun er oplysning. En ubundet kildeperson uden et sted vælges med sit id. Et felt, der er dækket
  -- helt, er kun på listen, når navnet står i en nøgle, der aldrig dækkes, og kan ikke vælges igen.
  RETURN (SELECT coalesce(jsonb_agg(l ORDER BY l->>'grund' COLLATE "C",l->>'source_id' COLLATE "C",l->>'side' COLLATE "C",l::text COLLATE "C"),'[]') FROM (
      SELECT jsonb_build_object('kan_daekkes',CASE WHEN x ? 'pk' THEN private.bogtekst_kan_daekkes(x->>'tabel',x->'pk') ELSE x ? 'persona_id' END)||x AS l FROM jsonb_array_elements(v_linjer) x) q);
END
$bogtekst_kontrol$;
CREATE OR REPLACE FUNCTION private.bogtekst_laasemaengde(p_person_id bigint, p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_laasemaengde$
DECLARE v_personaer uuid[]:='{}'; v_poster uuid[]:='{}';
BEGIN
  IF EXISTS (SELECT 1 FROM private.bogtekst_sletbar) THEN
    v_personaer:=ARRAY(SELECT source_persona_id FROM private.source_persona_identity WHERE canonical_person_id=p_person_id AND decision_status='accepted' UNION SELECT unnest(p_personaer) ORDER BY 1);
    v_poster:=ARRAY(SELECT o.id FROM private.bogtekst_omfang(v_personaer,p_hele_poster) o WHERE o.art IN ('egen','anden')
      UNION SELECT a.source_record_id FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb) LEFT JOIN private.source_observation_text t ON t.id=CASE WHEN f.tabel='private.source_observation_text' THEN (f.pk->>'id')::uuid END
        JOIN private.source_observation b ON b.id=CASE f.tabel WHEN 'private.source_observation' THEN (f.pk->>'id')::uuid WHEN 'private.source_observation_text' THEN t.observation_id END AND b.observation_kind NOT LIKE 'header%'
        JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted'
      UNION SELECT a.source_record_id FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb) JOIN private.source_record_anchor_event a ON a.occurrence_id=CASE WHEN f.tabel='private.source_record_occurrence' THEN (f.pk->>'id')::uuid END AND a.decision_status='accepted'
      -- Et valgt sted kan nå en biografi ad mange veje (selve teksten, loggen, en overskrift i dens udgivelse). Biografien udgives igen, og det kræver
      -- posten bag den; planen kender dem alle. Uden valgte steder er det posterne ovenfor.
      UNION SELECT e.source_record_id FROM jsonb_to_recordset(CASE WHEN p_fund<>'[]' THEN private.bogtekst_plan_json(v_personaer,p_hele_poster,p_fund) ELSE '[]' END) q(tabel text,pk jsonb)
        JOIN private.narrative_publication_event e ON e.id=CASE WHEN q.tabel='private.narrative_publication_event' THEN (q.pk->>'id')::uuid END ORDER BY 1);
  END IF;
  RETURN (WITH k AS MATERIALIZED (SELECT s.source_id AS id FROM private.bogtekst_sletbar s WHERE s.source_id IN (
      SELECT source_id FROM private.source_persona WHERE id=ANY(v_personaer) UNION SELECT source_id FROM private.source_record WHERE id=ANY(v_poster)
      UNION SELECT private.bogtekst_raekkes_kilde(f.tabel,f.pk) FROM jsonb_to_recordset(p_fund) f(tabel text,pk jsonb)))
  SELECT jsonb_build_object('kilder',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM k),'[]'),
    'profiler',coalesce((SELECT jsonb_agg(jsonb_build_object('source_id',w.source_id,'profile_id',w.profile_id) ORDER BY w.source_id,w.profile_id COLLATE "C") FROM private.reimport_writer_profile w JOIN k ON k.id=w.source_id),'[]'),
    'importer',coalesce((SELECT jsonb_agg(c.id ORDER BY c.id) FROM private.creation_import c JOIN k ON k.id=c.source_id),'[]'),
    'poster',to_jsonb(v_poster),'personaer',to_jsonb(v_personaer)));
END
$bogtekst_laasemaengde$;
CREATE OR REPLACE FUNCTION private.bogtekst_fundliste(p_fund jsonb)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_fundliste$
BEGIN
  IF jsonb_typeof(coalesce(p_fund,'[]'))<>'array' OR jsonb_array_length(coalesce(p_fund,'[]'))>50 OR EXISTS (SELECT 1 FROM jsonb_array_elements(p_fund) f WHERE jsonb_typeof(f) IS DISTINCT FROM 'object' OR jsonb_typeof(f->'tabel') IS DISTINCT FROM 'string'
       OR jsonb_typeof(f->'pk') IS DISTINCT FROM 'object' OR jsonb_typeof(f->'kolonne') IS DISTINCT FROM 'string' OR coalesce(f->>'fra','0') !~ '^[0-9]{1,8}$' OR coalesce(f->>'til','0') !~ '^[0-9]{1,8}$' OR (f->>'fra' IS NULL)<>(f->>'til' IS NULL)) THEN
    RAISE EXCEPTION 'Højst 50 steder med tabel, pk og kolonne' USING ERRCODE='22023';
  END IF;
  RETURN coalesce((SELECT jsonb_agg(f ORDER BY f::text COLLATE "C") FROM (SELECT DISTINCT jsonb_build_object('tabel',x->'tabel','pk',x->'pk','kolonne',x->'kolonne','fra',(x->>'fra')::int,'til',(x->>'til')::int) AS f FROM jsonb_array_elements(p_fund) x) q),'[]');
END
$bogtekst_fundliste$;
CREATE OR REPLACE FUNCTION private.bogtekst_ukendte_fund(p_fund jsonb, p_kontrol jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_ukendte_fund$
  SELECT coalesce(jsonb_agg(f),'[]') FROM jsonb_array_elements(p_fund) f WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_kontrol) l
    WHERE (l->>'kan_daekkes')::boolean AND l->'tabel'=f->'tabel' AND l->'pk'=f->'pk' AND l->'kolonne'=f->'kolonne'
      AND (f->>'fra' IS NULL AND l->>'tabel'<>'private.source_record_occurrence' OR l->>'grund' NOT LIKE 'overskrift%' AND l->'steder' @> jsonb_build_array(jsonb_build_object('fra',f->'fra','til',f->'til'))))
$bogtekst_ukendte_fund$;
CREATE OR REPLACE FUNCTION private.bogtekst_valg_proev(p_person_id bigint, p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb, p_alle uuid[])
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_valg_proev$
DECLARE v_rest jsonb:=p_fund;
BEGIN
  IF cardinality(p_personaer||p_hele_poster)+jsonb_array_length(p_fund)=0 THEN RAISE EXCEPTION 'Vælg mindst én' USING ERRCODE='22023'; END IF;
  IF cardinality(p_personaer||p_hele_poster)<>(SELECT count(*) FROM private.bogtekst_sletbar s JOIN (SELECT source_id FROM private.source_persona WHERE id=ANY(p_personaer)
      UNION ALL SELECT source_id FROM private.source_record WHERE id=ANY(p_hele_poster)) x ON x.source_id=s.source_id) THEN RAISE EXCEPTION 'BOGTEKST_IKKE_SLETBAR'; END IF;
  IF EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=ANY(p_personaer) AND decision_status='accepted') THEN RAISE EXCEPTION 'BOGTEKST_BUNDET'; END IF;
  IF v_rest<>'[]' THEN v_rest:=private.bogtekst_ukendte_fund(v_rest,private.bogtekst_kontrol(p_person_id,p_alle,private.bogtekst_plan_json(p_alle,'{}','[]'))); END IF;
  IF v_rest<>'[]' AND p_personaer<>'{}' THEN
    v_rest:=private.bogtekst_ukendte_fund(v_rest,private.bogtekst_kontrol(p_person_id,p_alle,private.bogtekst_plan_json(ARRAY(SELECT unnest(p_alle) EXCEPT SELECT unnest(p_personaer)),'{}','[]')));
  END IF;
  IF v_rest<>'[]' THEN RAISE EXCEPTION 'BOGTEKST_FUND_UKENDT'; END IF;
END
$bogtekst_valg_proev$;
CREATE OR REPLACE FUNCTION private.bogtekst_kildetekst_svar(p_person_id bigint, p_alle uuid[], p_plan jsonb, p_hele_poster uuid[], p_fund jsonb)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_kildetekst_svar$
  SELECT v||jsonb_build_object('sha256',encode(sha256(convert_to(v::text,'UTF8')),'hex')) FROM private.bogtekst_preview_fra_plan(p_person_id,p_alle,p_plan,private.bogtekst_plan_json(p_alle,p_hele_poster,p_fund)) v
$bogtekst_kildetekst_svar$;
CREATE OR REPLACE FUNCTION public.red_slet_kildetekst(p_person_id bigint, p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb, p_preview_sha256 text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, private SET jit = off AS $red_slet_kildetekst$
DECLARE v_personaer uuid[]; v_poster uuid[]; v_fund jsonb; v_alle uuid[]; v_laas jsonb; v_plan jsonb; v_preview jsonb; v_kilde bigint;
BEGIN
  PERFORM set_config('lock_timeout','5s',true);
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  v_personaer:=private.bogtekst_idliste(p_personaer); v_poster:=private.bogtekst_idliste(p_hele_poster); v_fund:=private.bogtekst_fundliste(p_fund);
  -- L0-L1c: importprogrammets lås, kontrakten, skriverlåse og importrækker, fortryd/slet, stedstrukturen og koordinaterne.
  v_laas:=private.bogtekst_laasemaengde(p_person_id,v_personaer,v_poster,v_fund);
  v_alle:=ARRAY(SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personaer'));
  PERFORM private.bogtekst_laas_importer(v_laas,'ydre');
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  PERFORM private.bogtekst_laas_importer(v_laas,'import');
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-koordinat-genopbyg',0));
  -- L5-L6: kandidater, poster og personaer. Personaens række spærrer for, at den får en profil imens.
  FOR v_kilde IN SELECT value::bigint FROM jsonb_array_elements_text(v_laas->'kilder') ORDER BY value::bigint LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_kilde::text,0));
  END LOOP;
  PERFORM 1 FROM private.source_record WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'poster')) ORDER BY id FOR UPDATE;
  PERFORM 1 FROM private.source_persona WHERE id=ANY(v_alle) ORDER BY id FOR UPDATE;
  PERFORM 1 FROM private.source_persona_identity WHERE source_persona_id=ANY(v_alle) ORDER BY source_persona_id FOR UPDATE;
  -- L7-L8. Planen læser ændringsloggen og må derfor først beregnes herefter.
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM private.guard_identity_mutation_snapshot();
  LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE;
  PERFORM private.bogtekst_valg_proev(p_person_id,v_personaer,v_poster,v_fund,v_alle);
  -- L11c-L13: rækkerne, der dækkes. Er noget kommet til eller ændret, er forhåndsvisningen ikke længere sand.
  v_plan:=private.bogtekst_laast_plan(v_personaer,v_poster,v_fund);
  IF v_plan IS NULL OR NOT private.bogtekst_laasemaengde(p_person_id,v_personaer,v_poster,v_fund) <@ v_laas THEN RAISE EXCEPTION 'BOGTEKST_PREVIEW_AENDRET'; END IF;
  v_preview:=private.bogtekst_kildetekst_svar(p_person_id,v_alle,v_plan,v_poster,v_fund);
  IF v_preview->>'sha256' IS DISTINCT FROM p_preview_sha256 THEN RAISE EXCEPTION 'BOGTEKST_PREVIEW_AENDRET'; END IF;
  IF v_preview->'aabne_importer'<>'[]' OR v_preview->'aabne_koersler'<>'[]' THEN RAISE EXCEPTION 'BOGTEKST_IMPORT_AABEN'; END IF;
  RETURN private.bogtekst_udfoer(v_plan);
END
$red_slet_kildetekst$;
CREATE OR REPLACE FUNCTION public.red_create_import(p_import_key text,p_source_id bigint,p_profiles jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_actor uuid; v_norm jsonb; v_sha text; v_row private.creation_import%ROWTYPE; v_id uuid;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  IF nullif(btrim(p_import_key),'') IS NULL THEN RAISE EXCEPTION 'IMPORT_NOEGLE_UGYLDIG'; END IF;
  v_norm:=private.creation_import_profiler_norm(p_profiles);
  IF v_norm IS NULL OR p_source_id IS NULL THEN RAISE EXCEPTION 'IMPORT_PROFIL_UGYLDIG'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_norm) e
              WHERE NOT EXISTS (SELECT 1 FROM private.reimport_writer_profile w
                                 WHERE w.source_id=p_source_id AND w.profile_id=e.value->>'profile_id'
                                   AND w.profile_sha256=e.value->>'profile_sha256')) THEN
    RAISE EXCEPTION 'IMPORT_PROFIL_UGYLDIG';
  END IF;
  v_sha:=private.reimport_canonical_json_sha256(v_norm);
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-creation-import:'||p_import_key,0));
  SELECT * INTO v_row FROM private.creation_import WHERE import_key=p_import_key;
  IF FOUND THEN
    IF v_row.source_id=p_source_id AND v_row.profiles_sha256=v_sha THEN RETURN v_row.id; END IF;
    RAISE EXCEPTION 'IMPORT_NOEGLE_KONFLIKT';
  END IF;
  INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
  VALUES(p_import_key,p_source_id,v_norm,v_sha,v_actor) RETURNING id INTO v_id;
  RETURN v_id;
END $$;
CREATE OR REPLACE FUNCTION private.creation_import_tabelklasse()
RETURNS TABLE(tabel text, klasse text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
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
    ('private.person_kilde_koordinat', 'slettes', 'afledt cache-tabel (invariant 4), som genopbygningen skriver uden om skrivelisten (#622)'),
    ('private.koordinat_tilstand', 'aldrig', 'skrives kun af genopbygningen, uden om skrivelisten (#622)'),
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
    ('private.creation_import_godkendelse', 'skelet', 'godkendt grundlag for kørslens skrivere'),
    ('private.creation_import_disposition', 'skelet', 'redaktionelle dispositioner overlever fortrydelse'),
    ('private.creation_import_udskudt', 'slettes', 'importens kø af udskudte familieled; fjernes sammen med importens rækker'),
    -- audit: administrative livscykluseffekter; bevares og fortrydes ikke (spec §6.2 regel 1).
    ('private.reimport_authorization', 'audit', 'autorisation og nonce; bevares'),
    ('private.reimport_batch', 'audit', 'batchens status; bevares'),
    ('private.reimport_event', 'audit', 'writerens hændelseslog; bevares'),
    ('change_set', 'audit', 'Redaktionens historik; bevares'),
    ('change_event', 'audit', 'Redaktionens historik; bevares'),
    ('private.interpretation_promotion_batch', 'audit', 'promotionsbatchens livscyklus; bevares'),
    ('private.creation_import_fortrydelse', 'audit', 'fortrydelsens kvittering (hash før og efter, antal); bevares (Task 16b)'),
    ('private.creation_import_fortrydelse_raekke', 'audit', 'fuld kopi af hver række, fortrydelsen slettede; slettes af personsletningen (Task 16b)'),
    -- midlertidig: indsat og slettet i samme transaktion.
    ('private.koordinat_foraeldet', 'midlertidig', 'mærket slettes af genopbygningen ved commit; skrives uden om skrivelisten (#622)'),
    ('private.person_create_receipt', 'midlertidig', 'personoprettelseskvitteringen slettes igen i samme transaktion'),
    ('private.creation_import_slettetilladelse', 'midlertidig', 'slettetilladelse til en DELETE på append-only-evidens (B48); skrives og slettes i samme transaktion'),
    ('private.bogtekst_tilladelse', 'midlertidig', 'tilladelse til at dække en række i bogens lag (#883); skrives og slettes i samme transaktion'),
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
    ('private.identity_mutation_generation', 'aldrig', 'singleton, som samme_som-mutationer opdaterer; kun importens egen samme_som-skriver må tælle den op (app.import_samme_som), og ændringen kommer ikke på skrivelisten'),
    ('private.identity_relation_update_prelock', 'aldrig', 'transaktionsbundet bevis for samme_som-relationsopdatering; holder kun, så længe en import ikke opdaterer identitetsrelationer'),
    ('private.reimport_name_completion_result', 'aldrig', 'navnekomplettering af eksisterende personer (red_apply_reimport_name_completion); ikke en del af en ny slægts oprettelse; tvivl'),
    ('private.reimport_case_authorization', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_batch', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.reimport_case_event', 'aldrig', 'sagsbaseret reimport (red_apply_reimport_cases); en anden writer end oprettelsen; tvivl'),
    ('private.bogtekst_sletbar', 'aldrig', 'mærket på kilder, hvis tekst må dækkes (#883); sættes af projektejeren, ikke af en import'),
    ('private.person_purge_manifest', 'aldrig', 'personsletningens manifest'),
    ('private.person_purge_udbakke', 'aldrig', 'personsletningens udbakke')
  ) v(tabel, klasse, begrundelse)
$$;
CREATE OR REPLACE FUNCTION private.creation_import_projektion()
RETURNS TABLE(tabel text, kolonne text, art text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $creation_import_projektion$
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
    -- Task 4: udskudte_skriv's UPDATE af en køpost (forberedt → skrevet).
    ('private.creation_import_udskudt', 'status', 'egen'),
    ('private.creation_import_udskudt', 'promotion_id', 'egen'),
    ('private.creation_import_udskudt', 'skrevet_at', 'egen'),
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
    -- cache: de gemte koordinater (#622 trin 3); genopbygningen skriver dem, også for fremmede personer.
    ('private.person_kilde_koordinat', 'legacy_line_code', 'cache'),
    ('private.person_kilde_koordinat', 'printed_number', 'cache'),
    ('private.person_kilde_koordinat', 'printed_number_label', 'cache'),
    ('private.person_kilde_koordinat', 'generation_local', 'cache'),
    ('private.person_kilde_koordinat', 'generation_global', 'cache'),
    ('private.person_kilde_koordinat', 'kuld_label', 'cache'),
    ('private.person_kilde_koordinat', 'provenance_kind', 'cache'),
    ('private.person_kilde_koordinat', 'printed_page', 'cache'),
    -- cache: ejerperioden (kort spor 3, invariant 4) = version_pk_registry.skip_cols for relation; trg_relation_periode
    -- skriver dem ved hver skrivning af relationen, også på fremmede rækker.
    ('relation', 'ejerperiode_start_min', 'cache'),
    ('relation', 'ejerperiode_start_max', 'cache'),
    ('relation', 'ejerperiode_end_min', 'cache'),
    ('relation', 'ejerperiode_end_max', 'cache'),
    ('relation', 'ejerperiode_type', 'cache')
  ) v(tabel, kolonne, art)
$creation_import_projektion$;
CREATE OR REPLACE FUNCTION public.red_finalize_import_batch(p_batch_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import uuid; v_begin_xid xid8; v_foer jsonb; v_efter jsonb; v_kolonner text[]; v_res jsonb; v_liste jsonb;
BEGIN
  PERFORM private.require_reimport_writer_editor();
  SELECT import_id, begin_xid INTO v_import, v_begin_xid FROM private.creation_import_batch WHERE batch_id=p_batch_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG'; END IF;
  IF coalesce(current_setting('app.creation_import_batch',true),'')<>p_batch_id::text
     OR v_begin_xid<>pg_current_xact_id() THEN
    RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
  END IF;
  PERFORM 1 FROM private.creation_import WHERE id=v_import FOR UPDATE;
  PERFORM private.require_reimport_open_batch(p_batch_id);
  -- 1. Regel 1, mens batchen er åben.
  PERFORM private.creation_import_kontroller(p_batch_id);
  -- 2. Nulstil indstillingerne.
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM set_config('app.creation_import_element','',true);
  -- 3. Den eksisterende ramme finaliserer batchen.
  SELECT to_jsonb(b) INTO v_foer FROM private.reimport_batch b WHERE b.id=p_batch_id;
  v_res:=public.red_finalize_reimport(p_batch_id);
  SELECT to_jsonb(b) INTO v_efter FROM private.reimport_batch b WHERE b.id=p_batch_id;
  -- 4. Batchrækkens UPDATE som audit (kun kolonnenavnene).
  SELECT array_agg(n.key ORDER BY n.key COLLATE "C") INTO v_kolonner
    FROM jsonb_each(v_efter) n WHERE n.value IS DISTINCT FROM v_foer->n.key;
  PERFORM private.creation_import_log(p_batch_id,'private.reimport_batch',
    private.creation_import_pk('private.reimport_batch',v_efter),'UPDATE','audit',v_kolonner,NULL,NULL);
  -- 5. Indholds-sha på den seneste logrække pr. nøgle.
  UPDATE private.creation_import_write w
     SET after_sha256=private.creation_import_after_sha(w.tabel,w.pk)
   WHERE w.id IN (SELECT DISTINCT ON (x.tabel,x.pk) x.id FROM private.creation_import_write x
                   WHERE x.batch_id=p_batch_id ORDER BY x.tabel,x.pk,x.seq DESC);
  -- 6. Importens status og koblingens markør.
  UPDATE private.creation_import SET status='delvist skrevet', updated_at=clock_timestamp()
   WHERE id=v_import AND status='forberedt';
  UPDATE private.creation_import_batch SET import_finaliseret=true WHERE batch_id=p_batch_id;
  SELECT coalesce(jsonb_object_agg(t.tabel,t.klasser),'{}'::jsonb) INTO v_liste
    FROM (SELECT x.tabel, jsonb_object_agg(x.klasse,x.n) AS klasser
            FROM (SELECT w.tabel, w.klasse, count(*) AS n FROM private.creation_import_write w
                   WHERE w.batch_id=p_batch_id GROUP BY w.tabel, w.klasse) x
           GROUP BY x.tabel) t;
  RETURN v_res||jsonb_build_object('skriveliste',v_liste);
END $$;
CREATE OR REPLACE FUNCTION public.red_authorize_import_reimport(
  p_manifest_sha256 text,p_preview_sha256 text,p_database_identity text,p_source_id bigint,p_profile_id text,
  p_profile_sha256 text,p_expected_counts jsonb,p_authorized_elements jsonb,p_nonce uuid,p_expires_at timestamptz,
  p_import_id uuid,p_metadata jsonb,p_manifest_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_id uuid; v_manifest jsonb; v_elements jsonb; v_text_sha text;
  v_is_s3 boolean:=p_expected_counts ? 'interpretation_proposals';
BEGIN
  PERFORM private.require_reimport_writer_editor();
  PERFORM private.validate_import_authorization_metadata(p_metadata);
  IF NOT EXISTS (SELECT 1 FROM private.creation_import i WHERE i.id=p_import_id AND i.source_id=p_source_id
       AND i.profiles @> jsonb_build_array(jsonb_build_object('profile_id',p_profile_id,'profile_sha256',p_profile_sha256))) THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;

  -- B21: hash den originale UTF-8-tekst ved udstedelse. Manifestets indre hash forbliver L1a's replaynøgle.
  IF v_is_s3 IS DISTINCT FROM (p_manifest_text IS NOT NULL) THEN
    RAISE EXCEPTION 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG';
  END IF;
  IF v_is_s3 THEN
    BEGIN
      v_manifest:=p_manifest_text::jsonb;
    EXCEPTION WHEN data_exception THEN
      RAISE EXCEPTION 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG';
    END;
    IF jsonb_typeof(v_manifest->'operations') IS DISTINCT FROM 'array'
       OR v_manifest->>'manifest_content_sha256' IS DISTINCT FROM p_manifest_sha256
       OR v_manifest->'source' IS DISTINCT FROM jsonb_build_object(
            'id',p_source_id,'profile_id',p_profile_id,'profile_sha256',p_profile_sha256)
       OR v_manifest#>>'{import,id}' IS DISTINCT FROM p_import_id::text
       OR coalesce(v_manifest#>>'{import,package_sha256}','') !~ '^[0-9a-f]{64}$'
       OR (v_manifest->'expected_counts')-'canonical_delta' IS DISTINCT FROM p_expected_counts
       OR p_expected_counts-ARRAY['person_creates','source_evidence','interpretation_proposals']<>'{}'::jsonb
       OR (v_manifest-ARRAY['source','import','expected_counts','operations','provenance','dispositions',
                             'manifest_content_sha256']) IS DISTINCT FROM coalesce(p_metadata,'{}'::jsonb)
       OR coalesce(p_metadata->>'operationsklasse','skelet')<>'skelet' THEN
      RAISE EXCEPTION 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_manifest->'operations') o
               WHERE o->>'dependency_class' IS DISTINCT FROM 'interpretation_proposal'
                  OR nullif(o->>'element_id','') IS NULL)
       OR jsonb_array_length(v_manifest->'operations')<>(SELECT count(*) FROM jsonb_object_keys(p_authorized_elements)) THEN
      RAISE EXCEPTION 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG';
    END IF;
    SELECT coalesce(jsonb_object_agg(o->>'element_id',o-ARRAY['element_id','dependency_class','element_key']),'{}'::jsonb)
      INTO v_elements FROM jsonb_array_elements(v_manifest->'operations') o;
    IF v_elements IS DISTINCT FROM p_authorized_elements THEN
      RAISE EXCEPTION 'IMPORT_AUTORISATION_MANIFEST_UGYLDIG';
    END IF;
    v_text_sha:=encode(sha256(convert_to(p_manifest_text,'UTF8')),'hex');
  END IF;

  v_id:=public.red_authorize_reimport(p_manifest_sha256,p_preview_sha256,p_database_identity,p_source_id,p_profile_id,
    p_profile_sha256,p_expected_counts,p_authorized_elements,p_nonce,p_expires_at);
  UPDATE private.reimport_authorization
     SET import_metadata=coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('import_id',p_import_id),
         manifest_text_sha256=v_text_sha
   WHERE id=v_id;
  RETURN v_id;
END $$;
CREATE OR REPLACE FUNCTION private.check_import_regel(p_source_persona_id uuid,p_canonical_person_id bigint,
  p_expected_version integer,p_decision_status text,p_evidence jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_grundlag text; v_batch text; v_import private.creation_import%ROWTYPE; v_persona private.source_persona%ROWTYPE;
  v_pakke text; v_disp private.creation_import_disposition%ROWTYPE; v_op private.creation_import_disposition%ROWTYPE;
  v_noegler text[]; v_graense integer; v_praefiks text; v_g jsonb;
BEGIN
  v_grundlag:=CASE WHEN jsonb_typeof(p_evidence->'grundlag')='string' THEN p_evidence->>'grundlag' END;
  v_batch:=CASE WHEN jsonb_typeof(p_evidence->'batch_id')='string' THEN p_evidence->>'batch_id' END;
  v_noegler:=ARRAY['batch_id','grundlag',coalesce(CASE v_grundlag WHEN 'klynge' THEN 'klynge' WHEN 'kort_samme' THEN 'noegle' END,'?'),'rule','rule_version'];
  IF p_decision_status IS DISTINCT FROM 'accepted' OR p_expected_version IS DISTINCT FROM 0 OR p_canonical_person_id IS NULL
     OR v_grundlag IS NULL OR v_grundlag NOT IN ('klynge','kort_samme')
     OR ARRAY(SELECT k FROM jsonb_object_keys(p_evidence) k ORDER BY k COLLATE "C")
        IS DISTINCT FROM v_noegler
     OR p_evidence->'rule' IS DISTINCT FROM '"import-klynge-v1"'::jsonb
     OR p_evidence->'rule_version' IS DISTINCT FROM '1'::jsonb
     OR v_batch IS NULL OR v_batch !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR current_setting('app.creation_import_batch',true) IS DISTINCT FROM v_batch
     OR (v_grundlag='klynge' AND (jsonb_typeof(p_evidence->'klynge') IS DISTINCT FROM 'string'
                                  OR (p_evidence->>'klynge') !~ '^[0-9a-f]{64}$'))
     OR (v_grundlag='kort_samme' AND (jsonb_typeof(p_evidence->'noegle') IS DISTINCT FROM 'string'
                                      OR btrim(p_evidence->>'noegle')='')) THEN
    RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
  END IF;
  -- En åben importbatch, begyndt i denne transaktion, og den nuværende kørsels godkendelse.
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=v_batch::uuid AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  SELECT g.s3_pakke_sha256 INTO v_pakke FROM private.creation_import_godkendelse g
   WHERE g.import_id=v_import.id AND g.koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  -- Personaen er importens egen (INSERT på skrivelisten, også under S2b), og afgørelsen for den står i B2-tabellen (B8).
  SELECT * INTO v_persona FROM private.source_persona WHERE id=p_source_persona_id;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                               WHERE w.import_id=v_import.id AND w.tabel='private.source_persona' AND w.op='INSERT'
                                 AND w.pk=jsonb_build_object('id',p_source_persona_id)) THEN
    RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
  END IF;
  SELECT d.* INTO v_disp FROM private.creation_import_disposition d
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_persona.persona_key
     AND d.pakke_sha256=v_pakke;
  IF NOT FOUND OR v_disp.vaerdi->>'grundlag' IS DISTINCT FROM v_grundlag THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  IF v_grundlag='klynge' THEN
    -- Medlemmet peger på en anden oprettelsespost (aldrig sig selv); samme klynge hos begge rækker.
    IF v_disp.person_id IS NOT NULL OR v_disp.vaerdi->>'klynge' IS DISTINCT FROM p_evidence->>'klynge'
       OR coalesce(v_disp.vaerdi->>'oprettelsespost','')='' OR v_disp.vaerdi->>'oprettelsespost'=v_persona.persona_key THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
    SELECT d.* INTO v_op FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_disp.vaerdi->>'oprettelsespost'
       AND d.pakke_sha256=v_pakke;
    -- import-l1b-rester (K2/F1b): oprettelsesposten står som klynge på sig selv; for et medlem, der er en relationspersona (ægtefælle: spouse-
    -- mention nr. 1, ingen primary-mention), må den i stedet stå som ny_person (en hovedpost, der stod alene i led A). Alle andre medlemmer: uændret.
    IF NOT FOUND OR v_op.person_id IS NOT NULL
       OR ((v_op.vaerdi->>'grundlag'='klynge' AND v_op.vaerdi->>'klynge' IS NOT DISTINCT FROM p_evidence->>'klynge'
            AND v_op.vaerdi->>'oprettelsespost' IS NOT DISTINCT FROM v_op.noegle)
           OR (v_op.vaerdi='{"grundlag":"ny_person"}'::jsonb
               AND EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=v_persona.id AND rm.mention_role='spouse' AND rm.ordinal=1)
       AND NOT EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=v_persona.id AND rm.mention_role='primary'))) IS NOT TRUE THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
    -- Personen er den, S5 oprettede til oprettelsesposten i denne import (en person_from_persona-hændelse for den persona, med
    -- personen som resultat; oprettelsesposten har en accepteret identitet på den), og den står som INSERT på skrivelisten.
    IF NOT EXISTS (SELECT 1 FROM private.source_persona o JOIN private.source_persona_identity oi ON oi.source_persona_id=o.id
                    WHERE o.source_id=v_persona.source_id AND o.persona_key=v_op.noegle AND oi.decision_status='accepted'
                      AND oi.canonical_person_id=p_canonical_person_id
                      AND EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb
                                    ON cb.batch_id=e.batch_id AND cb.import_id=v_import.id
                                   WHERE e.operation='person_from_persona' AND e.canonical_person_id=p_canonical_person_id
                                     AND e.payload->>'source_persona_id'=o.id::text))
       OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                       WHERE w.import_id=v_import.id AND w.tabel='person' AND w.op='INSERT'
                         AND w.pk=jsonb_build_object('id',p_canonical_person_id))
       OR NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_canonical_person_id) THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
  ELSE
    -- kort_samme: en offentlig person, ikke importens egen, og den, afgørelsen udpeger.
    IF v_disp.person_id IS DISTINCT FROM p_canonical_person_id OR p_evidence->>'noegle' IS DISTINCT FROM v_persona.persona_key
       OR NOT private.person_grundregel(p_canonical_person_id)
       OR EXISTS (SELECT 1 FROM private.creation_import_write w
                   WHERE w.import_id=v_import.id AND w.tabel='person' AND w.op='INSERT'
                     AND w.pk=jsonb_build_object('id',p_canonical_person_id)) THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
  END IF;
  -- import-l1b-rester (dødsgrundlag): importen omfatter kun afdøde. Målpersonen skal selv være registreret som afdød (levende=false; levende og uafklaret afvises,
  -- ellers ville bindingen bestå, hvis personen senere blev sat til afdød), og personaen skal have sit EGET dødsgrundlag: reglen (person_from_persona_grundlag
  -- med batchprofilens dødsgrænse) er opfyldt, eller kørslens godkendelse har et dødskort på det aktuelle grundlag. Kortets nøgle er persona_key (ægtefælle,
  -- som i spouse_create) eller record_key (hovedpost, som i S5). Ingen dødsgrænse = afvist.
  IF (SELECT levende FROM public.person WHERE id=p_canonical_person_id) IS DISTINCT FROM false THEN RAISE EXCEPTION 'IMPORT_REGEL_MAALPERSON_IKKE_AFDOED'; END IF;
  SELECT private.person_from_persona_graense(w.writer_config),w.writer_config->>'persona_key_prefix',
         private.doedsgrundlag_for_persona(v_persona.id,w.writer_config) INTO v_graense,v_praefiks,v_g
    FROM private.reimport_batch b JOIN private.reimport_writer_profile w
      ON w.source_id=b.source_id AND w.profile_id=b.profile_id AND w.profile_sha256=b.profile_sha256 WHERE b.id=v_batch::uuid;
  IF v_graense IS NULL OR ((v_g->>'regel_opfyldt')::boolean OR EXISTS (
       SELECT 1 FROM private.creation_import_disposition d
        WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='doedsgrundlag' AND d.pakke_sha256=v_pakke
          AND (d.noegle=v_persona.persona_key OR v_praefiks||d.noegle=v_persona.persona_key)
          AND d.vaerdi=jsonb_build_object('valg','afdoed','grundlag_sha256',v_g->>'sha256'))) IS NOT TRUE THEN
    RAISE EXCEPTION 'IMPORT_REGEL_DOEDSGRUNDLAG';
  END IF;
  -- import-l1b-rester (d): en ægtefælle uden egen hovedpost bindes kun, når alle hendes vielser er afgjort med »ja«.
  IF NOT EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=v_persona.id AND rm.mention_role='primary')
     AND NOT private.import_vielser_er_familie(v_import.id,v_persona.id) THEN
    RAISE EXCEPTION 'IMPORT_VIELSE_IKKE_FAMILIE';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION private.import_daekning(p_import_id uuid)
RETURNS TABLE(record_key text, art text, antal integer, daekket integer, hul integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
  WITH imp AS (SELECT i.id,i.koersel,i.source_id,private.kildens_vielsesform(i.source_id) AS vielsesform FROM private.creation_import i WHERE i.id=p_import_id),
  recs AS (
    SELECT sr.id AS record_id,sr.record_key,imp.id AS import_id,imp.koersel
      FROM imp JOIN private.source_record sr ON sr.source_id=imp.source_id
     WHERE EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=imp.id AND w.tabel='private.source_record'
                    AND w.op='INSERT' AND w.pk=jsonb_build_object('id',sr.id))),
  anker AS (
    SELECT DISTINCT r.record_id,ac.occurrence_id,occ.occurrence_key
      FROM recs r JOIN private.source_record_anchor_current ac ON ac.source_record_id=r.record_id AND ac.decision_status='accepted'
      JOIN private.source_record_occurrence occ ON occ.id=ac.occurrence_id),
  hoved AS (
    SELECT r.record_id,r.record_key,
           (EXISTS (SELECT 1 FROM private.creation_import_disposition d
                     WHERE d.import_id=r.import_id AND d.koersel=r.koersel AND d.art='hovedpost' AND d.noegle=r.record_key)) AS disp,
           (EXISTS (SELECT 1 FROM private.creation_import_disposition d
                     WHERE d.import_id=r.import_id AND d.koersel=r.koersel AND d.art='hovedpost' AND d.noegle=r.record_key
                       AND d.vaerdi->>'grund'='ikke_oprettet')) AS disp_oprettet,
           (EXISTS (SELECT 1 FROM anker ak
                      JOIN private.source_observation o ON o.occurrence_id=ak.occurrence_id
                       AND (o.observation_kind<>'clause' OR o.id IN (SELECT cc.id FROM private.clause_observation_current cc))
                      JOIN private.source_mention m ON m.observation_id=o.id
                      JOIN private.source_persona_mention pm ON pm.mention_id=m.id AND pm.mention_role='primary'
                      JOIN private.source_persona_identity si ON si.source_persona_id=pm.persona_id AND si.decision_status='accepted'
                                                             AND si.canonical_person_id IS NOT NULL
                     WHERE ak.record_id=r.record_id)) AS person
      FROM recs r),
  klausul AS (
    SELECT ak.record_id,ak.occurrence_key,co.id AS klausul_id,CASE WHEN (SELECT imp.vielsesform FROM imp)='klassisk' THEN private.aegteskab_markoerer_klassisk(co.verbatim_text)
                                                          ELSE private.aegteskab_markoerer(co.verbatim_text) END AS m
      FROM anker ak JOIN private.clause_observation_current co ON co.occurrence_id=ak.occurrence_id AND co.clause_classification='record_text'),
  klausul_m AS (SELECT * FROM klausul WHERE m>0),
  forslag AS (
    SELECT k.klausul_id,ic.interpretation_key,ic.id AS interpretation_id,i.id AS import_id,i.koersel
      FROM klausul_m k CROSS JOIN (SELECT id,koersel FROM imp) i
      JOIN private.interpretation_observation io ON io.observation_id=k.klausul_id AND io.evidence_role='supporting' AND io.ordinal=1
      JOIN private.interpretation_current ic ON ic.id=io.interpretation_id AND ic.predicate='relation.marriage' AND ic.status<>'rejected'),
  forslag_dak AS (
    SELECT f.klausul_id,
           (EXISTS (SELECT 1 FROM private.interpretation_party_current sp
                      JOIN private.source_persona_identity si ON si.source_persona_id=sp.source_persona_id
                                                             AND si.decision_status='accepted' AND si.canonical_person_id IS NOT NULL
                     WHERE sp.interpretation_key=f.interpretation_key AND sp.party_role='spouse')
            OR EXISTS (SELECT 1 FROM private.creation_import_udskudt u JOIN private.interpretation iu ON iu.id=u.interpretation_id
                        WHERE u.import_id=f.import_id AND u.status<>'fjernet' AND iu.interpretation_key=f.interpretation_key)
            OR EXISTS (SELECT 1 FROM private.creation_import_disposition d
                        WHERE d.import_id=f.import_id AND d.koersel=f.koersel AND d.art='aegteskab' AND d.vaerdi->>'valg'='disposition'
                          AND d.noegle=private.import_vielse_noegle(f.interpretation_id))) AS dak
      FROM forslag f),
  klausul_dak AS (
    SELECT km.record_id,km.occurrence_key,km.m,
           least(km.m,count(*) FILTER (WHERE fd.dak))::integer AS dak,
           greatest(0,km.m-count(fd.klausul_id))::integer AS frie
      FROM klausul_m km LEFT JOIN forslag_dak fd ON fd.klausul_id=km.klausul_id
     GROUP BY km.record_id,km.occurrence_key,km.klausul_id,km.m),
  post AS (SELECT kd.record_id,sum(kd.m)::integer AS antal,sum(kd.dak)::integer AS base FROM klausul_dak kd GROUP BY kd.record_id),
  forekomst AS (SELECT kd.record_id,kd.occurrence_key,sum(kd.frie)::integer AS loft FROM klausul_dak kd GROUP BY kd.record_id,kd.occurrence_key),
  kdisp AS (
    SELECT fo.record_id,
           sum(least(CASE WHEN jsonb_typeof(d.vaerdi->'daekker')='number' AND (d.vaerdi->>'daekker') ~ '^[0-9]{1,6}$'
                          THEN (d.vaerdi->>'daekker')::integer ELSE 0 END,fo.loft))::integer AS daekker
      FROM forekomst fo JOIN recs r ON r.record_id=fo.record_id
      JOIN private.creation_import_disposition d ON d.import_id=r.import_id AND d.koersel=r.koersel AND d.art='aegteskab'
                                                AND d.noegle='klausul:'||fo.occurrence_key AND d.vaerdi->>'valg'='klausul'
     GROUP BY fo.record_id)
  SELECT h.record_key,'hovedpost'::text,1,(h.person OR h.disp)::integer,1-(h.person OR h.disp)::integer FROM hoved h
  UNION ALL
  SELECT h.record_key,'aegteskab'::text,p.antal,
         CASE WHEN h.disp_oprettet THEN p.antal ELSE least(p.antal,p.base+coalesce(kd.daekker,0)) END,
         p.antal-CASE WHEN h.disp_oprettet THEN p.antal ELSE least(p.antal,p.base+coalesce(kd.daekker,0)) END
    FROM post p JOIN hoved h ON h.record_id=p.record_id LEFT JOIN kdisp kd ON kd.record_id=p.record_id
  UNION ALL
  -- C-I6: en ankret post uden nogen gældende record_text-klausul (S1 sprunget eller tom) har ingen ægteskabsrække at tælle; helpostens
  -- ægteskaber kan derfor ikke dækkes. Fail-closed: ét hul, indtil klausulerne findes. (En post uden ankring står kun som hul på hovedposten.)
  -- En hovedpostdisposition ikke_oprettet lukker hullet (som ægteskabsrækken): redaktøren har bevidst valgt ikke at oprette posten (N2).
  SELECT r.record_key,'klausuler'::text,1,h.disp_oprettet::integer,1-h.disp_oprettet::integer FROM recs r JOIN hoved h ON h.record_id=r.record_id
   WHERE EXISTS (SELECT 1 FROM anker ak WHERE ak.record_id=r.record_id)
     AND NOT EXISTS (SELECT 1 FROM klausul k WHERE k.record_id=r.record_id)
  UNION ALL
  SELECT d.noegle,'samme_person'::text,1,q.n,1-q.n FROM imp JOIN private.creation_import_disposition d ON d.import_id=imp.id AND d.koersel=imp.koersel AND d.art='samme_person'
    CROSS JOIN LATERAL (SELECT (EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id=c.batch_id
                                   JOIN public.relation r ON r.id=(e.payload#>>'{result_receipt,relation_id}')::bigint AND r.rolle='samme_som'
                                  WHERE c.import_id=imp.id AND c.koersel=imp.koersel AND e.operation='samme_som' AND e.element_id='samme-som:'||d.noegle))::integer AS n) q
  ORDER BY 1,2
$$;
CREATE OR REPLACE FUNCTION private.begin_import_kerne(p_import_id uuid, p_authorization_id uuid,
  p_manifest_sha256 text, p_preview_sha256 text, p_overgang boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_foer jsonb; v_efter jsonb; v_auth_source bigint;
  v_auth_profil text; v_auth_sha text; v_batch uuid; v_status text; v_pk jsonb; v_kolonner text[];
  v_elements jsonb; v_noegle text; v_operation text; v_actor uuid; v_val jsonb;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  IF coalesce(current_setting('app.creation_import_batch',true),'')<>'' THEN RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG'; END IF;
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG'; END IF;
  -- B52a (P5): enhver overgang tager fortryd/slet-låsen delt lige efter creation_import-rækken og før samme_som-advisory'en, så
  -- red_fortryd_change_set (som tager den eksklusivt først) og en overgang serialiseres i stedet for at låse hinanden fast.
  IF p_overgang THEN
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
    -- B44b (16b-review I5): stedstrukturens lås lige efter fortryd/slet-låsen og før samme_som-advisory'en for alle overgange (personsletning og
    -- stedredigering tager den før samme_som); kernen kender ikke operationen før senere, så aktivér og skjul serialiseres også mod stedredigering.
    PERFORM private.steder_struktur_laas();
  END IF;
  -- B44a (P2, låseordenen i import-fortryd-l1b): samme_som-advisory'en tages her, én gang for enhver importbatch og overgang, efter
  -- creation_import-rækken og før kontrakten, så ingen writer kan tage change_set AE før advisory'en (ellers 40P01 mod red_samme_som).
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  IF NOT p_overgang AND v_import.status NOT IN ('forberedt','delvist skrevet') THEN RAISE EXCEPTION 'IMPORT_STATUS_UGYLDIG'; END IF;
  SELECT to_jsonb(a), a.source_id, a.profile_id, a.profile_sha256 INTO v_foer, v_auth_source, v_auth_profil, v_auth_sha
    FROM private.reimport_authorization a WHERE a.id=p_authorization_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  IF coalesce((v_foer->'import_metadata') ? 'import_id',false) AND v_foer#>>'{import_metadata,import_id}' IS DISTINCT FROM p_import_id::text THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  IF p_overgang THEN
    IF NOT coalesce((v_foer->'import_metadata') ? 'import_id',false) THEN RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG'; END IF;
    v_elements:=v_foer->'authorized_elements';
    IF jsonb_typeof(v_elements) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(v_elements))<>1 THEN
      RAISE EXCEPTION 'IMPORT_OVERGANG_MANIFEST_UGYLDIG';
    END IF;
    SELECT k INTO v_noegle FROM jsonb_object_keys(v_elements) k;
    v_operation:=CASE v_noegle WHEN 'import-activate:'||v_import.import_key THEN 'import_activate'
                               WHEN 'import-hide:'||v_import.import_key THEN 'import_hide'
                               WHEN 'import-reverse:'||v_import.import_key THEN 'import_reverse' END;
    IF v_operation IS NULL OR v_foer->'expected_counts'->>v_operation IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION 'IMPORT_OVERGANG_MANIFEST_UGYLDIG';
    END IF;
    IF NOT coalesce(v_import.status=ANY(private.import_overgang_startstatus(v_operation)),false) THEN
      RAISE EXCEPTION 'IMPORT_STATUS_UGYLDIG';
    END IF;
    -- B41b: elementets værdi er præcis {status_foer, overgang_nr}, og den passer til importens tilstand lige nu (status og antal tidligere
    -- overgangsbatches), før autorisationen forbruges; en autorisation udstedt i en tidligere tilstand kan ikke bruges efter en overgang.
    v_val:=v_elements->v_noegle;
    IF jsonb_typeof(v_val) IS DISTINCT FROM 'object'
       OR ARRAY(SELECT k FROM jsonb_object_keys(v_val) k ORDER BY k) IS DISTINCT FROM ARRAY['overgang_nr','status_foer']
       OR jsonb_typeof(v_val->'status_foer') IS DISTINCT FROM 'string' OR jsonb_typeof(v_val->'overgang_nr') IS DISTINCT FROM 'number'
       OR v_val->>'status_foer' IS DISTINCT FROM v_import.status
       OR (v_val->>'overgang_nr') !~ '^[0-9]+$'
       OR (v_val->>'overgang_nr')::integer IS DISTINCT FROM (
            SELECT count(*) FROM private.creation_import_batch c
              JOIN private.reimport_batch b ON b.id=c.batch_id
              JOIN private.reimport_authorization a ON a.id=b.authorization_id
             WHERE c.import_id=p_import_id AND a.expected_counts ?| ARRAY['import_activate','import_hide','import_reverse'])
    THEN
      RAISE EXCEPTION 'IMPORT_OVERGANG_TILSTAND_AFVIGER';
    END IF;
  ELSIF (v_foer->'expected_counts') ?| ARRAY['import_activate','import_hide','import_reverse'] THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  IF v_auth_source IS DISTINCT FROM v_import.source_id
     OR NOT v_import.profiles @> jsonb_build_array(jsonb_build_object('profile_id',v_auth_profil,'profile_sha256',v_auth_sha)) THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  -- B41a: en overgang genafspilles aldrig. Et match på kilde, profil, manifest- og preview-hash (reimport_batch har et unikt
  -- replay-indeks) afvises FØR autorisationen forbruges; kalderen udsteder en ny autorisation med et nyt preview-hash.
  IF p_overgang AND EXISTS (SELECT 1 FROM private.reimport_batch b JOIN private.reimport_authorization a ON a.id=p_authorization_id
       WHERE b.source_id=a.source_id AND b.profile_id=a.profile_id AND b.profile_sha256=a.profile_sha256
         AND b.manifest_sha256=a.manifest_sha256 AND b.preview_sha256=a.preview_sha256 AND b.principal_id=v_actor) THEN
    RAISE EXCEPTION 'IMPORT_OVERGANG_KRAEVER_NY_AUTORISATION';
  END IF;
  v_batch:=private.begin_reimport_kerne(p_authorization_id,p_manifest_sha256,p_preview_sha256);
  SELECT to_jsonb(a) INTO v_efter FROM private.reimport_authorization a WHERE a.id=p_authorization_id;
  -- Kun kolonnenavnene; reimport_authorization er audit, ikke skelet, så ingen værdier (Ruling 7).
  SELECT array_agg(n.key ORDER BY n.key COLLATE "C") INTO v_kolonner
    FROM jsonb_each(v_efter) n WHERE n.value IS DISTINCT FROM v_foer->n.key;
  v_pk:=private.creation_import_pk('private.reimport_authorization',v_efter);
  SELECT status INTO v_status FROM private.reimport_batch WHERE id=v_batch;
  -- Et forældet elementmærke fra før begin må ikke mærke begins audit-rækker (Ruling 11).
  PERFORM set_config('app.creation_import_element','',true);
  IF v_status='open' THEN
    -- import-l1b-rester (Codex-fund #786): en autorisation med kørsel (operationsklasse slettes) åbner kun en batch i netop den kørsel. Ellers kunne en
    -- uforbrugt autorisation til kørsel 1 åbne en batch i kørsel 2 efter fortryd og genåbning og skrive dér. Fejlen ruller forbruget tilbage.
    -- Skelet-autorisationer har ingen kørsel og rammes ikke; replay af en finaliseret batch afvises nedenfor (IMPORT_REPLAY_GAMMEL_KOERSEL).
    IF coalesce((v_foer->'import_metadata') ? 'koersel',false)
       AND v_foer#>>'{import_metadata,koersel}' IS DISTINCT FROM v_import.koersel::text THEN
      RAISE EXCEPTION 'IMPORT_BATCH_KOERSEL_AFVIGER';
    END IF;
    IF (v_foer->'expected_counts') ? 'interpretation_proposals' THEN
      IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_ISOLATION';
      END IF;
      IF EXISTS (SELECT 1 FROM private.creation_import_godkendelse g
                 WHERE g.import_id=p_import_id AND g.koersel=v_import.koersel) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_S3_LUKKET';
      END IF;
    END IF;
    INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid,koersel)
    VALUES(v_batch,p_import_id,pg_current_xact_id(),v_import.koersel);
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
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_batch
                    WHERE batch_id=v_batch AND import_id=p_import_id AND koersel=v_import.koersel) THEN
      RAISE EXCEPTION 'IMPORT_REPLAY_GAMMEL_KOERSEL';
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
END $$;
CREATE OR REPLACE FUNCTION private.import_fortryd_beregn(p_import_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC'
  SET extra_float_digits=1 SET IntervalStyle='postgres' SET bytea_output='hex' AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_afv jsonb:='[]'::jsonb; v_rows jsonb; v_saet jsonb; v_sha text; v_hits jsonb;
  r record; c record; v_kol text[]; v_typ text[]; v_ref text[]; v_vaerdier jsonb; v_sql text; v_i integer; v_rel text; v_sel text; v_ids jsonb;
  v_vindue jsonb;
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_FORTRYD_IMPORT_UKENDT'; END IF;
  DROP TABLE IF EXISTS pg_temp.ik_saet;
  CREATE TEMP TABLE ik_saet(tabel text NOT NULL, pk jsonb NOT NULL, raekke jsonb, kilde text NOT NULL, PRIMARY KEY (tabel,pk)) ON COMMIT DROP;
  INSERT INTO pg_temp.ik_saet SELECT s.tabel,s.pk,s.raekke,s.kilde FROM private.import_fortryd_saet(p_import_id) s;
  IF NOT coalesce(v_import.status=ANY(private.import_overgang_startstatus('import_reverse')),false) THEN
    v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','STATUS','status',v_import.status));
  END IF;
  -- Rækker, importen skrev: væk eller ændret efter det seneste efterbillede.
  FOR r IN
    SELECT s.tabel,s.pk,s.raekke,
           (SELECT (array_agg(w.after_sha256 ORDER BY w.id DESC))[1] FROM private.creation_import_write w
             WHERE w.import_id=p_import_id AND w.tabel=s.tabel AND w.pk=s.pk) AS sha
      FROM pg_temp.ik_saet s ORDER BY s.tabel COLLATE "C",s.pk::text COLLATE "C" LOOP
    IF r.raekke IS NULL THEN
      IF r.tabel NOT IN ('text_mention','slaegtsnavn_karantaene') THEN
        v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','RAEKKE_VAEK','tabel',r.tabel,'pk',r.pk));
      END IF;
    ELSIF r.sha IS NOT NULL AND private.creation_import_after_sha(r.tabel,r.pk) IS DISTINCT FROM r.sha THEN
      v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','INDHOLD_AENDRET','tabel',r.tabel,'pk',r.pk));
    END IF;
  END LOOP;
  -- B53: indgående fremmednøgler fra rækker uden for sættet.
  FOR c IN
    SELECT con.conname,con.conrelid,con.confrelid,con.conkey,con.confkey,nr.nspname AS fra_skema,cr.relname AS fra_rel,
           CASE WHEN nr.nspname='public' THEN cr.relname::text ELSE nr.nspname||'.'||cr.relname END AS fra,
           CASE WHEN nt.nspname='public' THEN ct.relname::text ELSE nt.nspname||'.'||ct.relname END AS til
      FROM pg_catalog.pg_constraint con
      JOIN pg_catalog.pg_class cr ON cr.oid=con.conrelid JOIN pg_catalog.pg_namespace nr ON nr.oid=cr.relnamespace
      JOIN pg_catalog.pg_class ct ON ct.oid=con.confrelid JOIN pg_catalog.pg_namespace nt ON nt.oid=ct.relnamespace
     WHERE con.contype='f' AND nt.nspname IN ('public','private') AND nr.nspname IN ('public','private')
       AND (CASE WHEN nt.nspname='public' THEN ct.relname::text ELSE nt.nspname||'.'||ct.relname END)
           IN (SELECT DISTINCT s.tabel FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL)
     ORDER BY con.conname COLLATE "C" LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM private.creation_import_tabelklasse() k WHERE k.tabel=c.fra AND k.klasse='midlertidig');
    SELECT array_agg(a.attname::text ORDER BY u.ord), array_agg(format_type(a.atttypid,a.atttypmod) ORDER BY u.ord)
      INTO v_kol,v_typ FROM unnest(c.conkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_catalog.pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=u.attnum;
    SELECT array_agg(a.attname::text ORDER BY u.ord) INTO v_ref FROM unnest(c.confkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_catalog.pg_attribute a ON a.attrelid=c.confrelid AND a.attnum=u.attnum;
    v_sel:=(SELECT string_agg(format('s.raekke->>%L',x),',' ORDER BY ord) FROM unnest(v_ref) WITH ORDINALITY u(x,ord));
    EXECUTE format('SELECT coalesce(jsonb_agg(jsonb_build_array(%s)),''[]''::jsonb) FROM pg_temp.ik_saet s WHERE s.tabel=$1 AND s.raekke IS NOT NULL',v_sel)
      INTO v_vaerdier USING c.til;
    v_rel:=format('%I.%I',c.fra_skema,c.fra_rel);
    v_sql:=format($q$SELECT coalesce(jsonb_agg(h),'[]'::jsonb) FROM (
        SELECT jsonb_build_object('art','INDGAAENDE_FK','fra_tabel',$2,'fra_pk',private.creation_import_pk($2,to_jsonb(r)),
                 'til_tabel',$3,'fremmednoegle',$4) AS h
          FROM %s r
         WHERE (%s) IN (SELECT %s FROM jsonb_array_elements($1) j(v))
           AND NOT EXISTS (SELECT 1 FROM pg_temp.ik_saet x WHERE x.tabel=$2 AND x.pk=private.creation_import_pk($2,to_jsonb(r)))
         LIMIT 20) q$q$,
      v_rel,
      (SELECT string_agg(format('r.%I',x),',' ORDER BY ord) FROM unnest(v_kol) WITH ORDINALITY u(x,ord)),
      (SELECT string_agg(format('(j.v->>%s)::%s',ord-1,t),',' ORDER BY ord) FROM unnest(v_typ) WITH ORDINALITY u(t,ord)));
    EXECUTE v_sql INTO v_hits USING v_vaerdier,c.fra,c.til,c.conname;
    v_afv:=v_afv||v_hits;
  END LOOP;
  -- B53: indgående polymorfe referencer (type + id) fra rækker uden for sættet. Revisionsklassen (change_set) afviser ikke.
  FOR c IN SELECT p.tabel,p.type_kolonne,p.id_kolonne FROM private.creation_import_polymorf() p
            WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_tabelklasse() k WHERE k.tabel=p.tabel AND k.klasse IN ('audit','midlertidig'))
            ORDER BY p.tabel,p.type_kolonne LOOP
    v_rel:=CASE WHEN c.tabel LIKE 'private.%' THEN format('private.%I',substring(c.tabel FROM 9)) ELSE format('public.%I',c.tabel) END;
    FOR r IN SELECT DISTINCT s.tabel FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL AND s.tabel NOT LIKE 'private.%'
               AND s.raekke ? 'id' ORDER BY 1 LOOP
      SELECT coalesce(jsonb_agg(s.raekke->>'id'),'[]'::jsonb) INTO v_ids FROM pg_temp.ik_saet s WHERE s.tabel=r.tabel AND s.raekke IS NOT NULL;
      v_sql:=format($q$SELECT coalesce(jsonb_agg(h),'[]'::jsonb) FROM (
          SELECT jsonb_build_object('art','INDGAAENDE_POLYMORF','fra_tabel',$2,'fra_pk',private.creation_import_pk($2,to_jsonb(t)),
                   'til_tabel',$3,'kolonne',$4) AS h
            FROM %s t
           WHERE lower(t.%I::text)=$3 AND t.%I IN (SELECT x::bigint FROM jsonb_array_elements_text($1) x)
             AND NOT EXISTS (SELECT 1 FROM pg_temp.ik_saet y WHERE y.tabel=$2 AND y.pk=private.creation_import_pk($2,to_jsonb(t)))
           LIMIT 20) q$q$,v_rel,c.type_kolonne,c.id_kolonne);
      EXECUTE v_sql INTO v_hits USING v_ids,c.tabel,r.tabel,c.type_kolonne||'/'||c.id_kolonne;
      v_afv:=v_afv||v_hits;
    END LOOP;
  END LOOP;
  -- B53a: et fastgjort eller skjult feedkort (feed_pin) på en person eller familie i sættet; kortnøglen afkodes af feed_pin_maal.
  SELECT coalesce(jsonb_agg(q.h),'[]'::jsonb) INTO v_hits FROM (
    SELECT jsonb_build_object('art','INDGAAENDE_PIN','fra_tabel','feed_pin','fra_pk',jsonb_build_object('id',fp.id),
             'til_tabel',m.typ,'kortnoegle',fp.kort_noegle) AS h
      FROM public.feed_pin fp CROSS JOIN LATERAL private.feed_pin_maal(fp.kort_noegle) m
     WHERE EXISTS (SELECT 1 FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL AND s.tabel=m.typ AND s.raekke->>'id'=m.id::text)
     ORDER BY fp.id LIMIT 20) q;
  v_afv:=v_afv||v_hits;
  -- §5.6/B60 (Task 17): fortrydelsesvinduet håndhæves her, under de samme låse som writeren, og det er den samme beregning, som previewet og
  -- import_reverse bruger. Vinduet er lukket, når en redaktør har rørt importens rækker (et fremmed change_set, eller en række væk), eller
  -- fristen på 14 dage efter første publicering er gået, eller lukningen allerede er registreret på importen. En fortrudt import har intet vindue.
  IF v_import.status IS DISTINCT FROM 'fortrudt' THEN
    v_vindue:=private.import_vindue_vurder(p_import_id,true);
    IF (v_vindue->>'lukket')::boolean THEN
      v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','VINDUE_LUKKET','grund',v_vindue->>'grund'));
    END IF;
  END IF;
  SELECT coalesce(jsonb_agg(a ORDER BY a::text COLLATE "C"),'[]'::jsonb) INTO v_afv FROM jsonb_array_elements(v_afv) a;
  SELECT coalesce(jsonb_agg(jsonb_build_array(s.tabel,s.pk,private.creation_import_after_sha(s.tabel,s.pk))
                            ORDER BY s.tabel COLLATE "C",s.pk::text COLLATE "C"),'[]'::jsonb) INTO v_rows FROM pg_temp.ik_saet s;
  SELECT coalesce(jsonb_object_agg(q.tabel,q.n),'{}'::jsonb) INTO v_saet
    FROM (SELECT s.tabel,count(*) AS n FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL GROUP BY s.tabel) q;
  v_sha:=private.reimport_canonical_json_sha256(jsonb_build_object('import',p_import_id,'rows',v_rows,'afvigelser',v_afv));
  RETURN jsonb_build_object('preview_sha256',v_sha,'saet_sha256',private.reimport_canonical_json_sha256(v_rows),
    'saet',v_saet,'afvigelser',v_afv);
END $$;
CREATE OR REPLACE FUNCTION private.import_fortryd_slet_tabel(p_tabel text)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_rel text; v_pred text; v_n integer; r record; v_givet jsonb[]:='{}'; v_guc text:=coalesce(current_setting('app.creation_import_batch',true),'');
BEGIN
  v_rel:=CASE WHEN p_tabel LIKE 'private.%' THEN format('private.%I',substring(p_tabel FROM 9)) ELSE format('public.%I',p_tabel) END;
  SELECT string_agg(format('t.%I=(s.pk->>%L)::%s',a.attname,a.attname,format_type(a.atttypid,a.atttypmod)),' AND ')
    INTO v_pred FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=to_regclass(v_rel) AND i.indisprimary;
  IF v_pred IS NULL THEN RAISE EXCEPTION 'IMPORT_TABEL_PK_MANGLER' USING DETAIL=p_tabel; END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_slettetilladte_tabeller() t WHERE t.tabel=p_tabel) THEN
    FOR r IN SELECT s.raekke FROM pg_temp.ik_saet s WHERE s.tabel=p_tabel AND s.raekke IS NOT NULL ORDER BY s.pk::text COLLATE "C" LOOP
      v_givet:=v_givet||private.slettetilladelse_giv(p_tabel,r.raekke);
    END LOOP;
  END IF;
  EXECUTE format('DELETE FROM %s t USING pg_temp.ik_saet s WHERE s.tabel=%L AND s.raekke IS NOT NULL AND %s',v_rel,p_tabel,v_pred);
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF cardinality(v_givet)>0 THEN
    DELETE FROM private.creation_import_slettetilladelse s
     WHERE s.xid=pg_current_xact_id() AND s.backend_pid=pg_backend_pid() AND s.batch_id=v_guc::uuid
       AND s.tabel=p_tabel AND s.pk=ANY(v_givet);
  END IF;
  RETURN v_n;
END $$;
CREATE OR REPLACE FUNCTION public.red_genaabn_import(p_import_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import private.creation_import%ROWTYPE;
BEGIN
  PERFORM private.require_reimport_writer_editor();
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'IMPORT_GENAABN_ISOLATION'; END IF;
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GENAABN_IMPORT_UKENDT'; END IF;
  IF v_import.status IS DISTINCT FROM 'fortrudt' THEN RAISE EXCEPTION 'IMPORT_GENAABN_STATUS' USING DETAIL=v_import.status; END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c WHERE c.import_id=p_import_id AND NOT c.import_finaliseret) THEN
    RAISE EXCEPTION 'IMPORT_GENAABN_BATCH_AABEN';
  END IF;
  UPDATE private.creation_import
     SET status='forberedt',koersel=koersel+1,vindue_lukket_at=NULL,vindue_lukket_grund=NULL,publiceret_at=NULL,updated_at=clock_timestamp()
   WHERE id=p_import_id;
  RETURN jsonb_build_object('import_id',p_import_id,'status','forberedt','koersel',v_import.koersel+1);
END $$;
CREATE OR REPLACE FUNCTION private.tillaeg_tilstand(p_maal jsonb, p_uden_import uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC' SET datestyle='ISO, YMD'
  SET extra_float_digits=1 SET IntervalStyle='postgres' SET bytea_output='hex' SET jit=off AS $tillaeg_tilstand$
DECLARE
  v_noegler constant text[]:=ARRAY['personer','familier','godser','organisationer','steder','fortolkninger'];
  v_noegle text; v_liste jsonb; v_antal integer:=0; v_ok boolean; v_egne jsonb; v_egne_familier bigint[]; v_egne_medlemmer jsonb[];
  v_personer bigint[]; v_familier bigint[]; v_godser bigint[]; v_organisationer bigint[]; v_steder bigint[];
  v_fakta bigint[]; v_relationer bigint[]; v_paastande bigint[]; v_konklusioner bigint[]; v_r record; v_pk text; v_afledt text[]; v_sum text; v_dele jsonb:='{}';
BEGIN
  IF p_maal IS NULL OR jsonb_typeof(p_maal)<>'object' THEN RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL='målet er ikke et objekt'; END IF;
  IF NOT p_maal ?& v_noegler OR (SELECT count(*) FROM jsonb_object_keys(p_maal))<>cardinality(v_noegler) THEN
    RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL='nøglerne skal være præcis '||array_to_string(v_noegler,', ');
  END IF;
  FOREACH v_noegle IN ARRAY v_noegler LOOP
    v_liste:=p_maal->v_noegle;
    IF jsonb_typeof(v_liste)<>'array' THEN RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL=v_noegle||': er ikke en liste'; END IF;
    IF jsonb_array_length(v_liste)>5000 THEN RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL=v_noegle||': flere end 5.000'; END IF;
    v_antal:=v_antal+jsonb_array_length(v_liste);
    -- Formen først, så en værdi aldrig når en typeomregning, hvis fejltekst gentager den.
    SELECT coalesce(bool_and(CASE WHEN v_noegle='fortolkninger'
        THEN jsonb_typeof(e)='string' AND e#>>'{}' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
        ELSE jsonb_typeof(e)='number' AND CASE WHEN e#>>'{}' ~ '^-?(0|[1-9][0-9]{0,18})$'
          THEN (e#>>'{}')::numeric BETWEEN -9223372036854775808 AND 9223372036854775807 ELSE false END END),true)
      INTO v_ok FROM jsonb_array_elements(v_liste) e;
    IF NOT v_ok THEN
      RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL=v_noegle||CASE WHEN v_noegle='fortolkninger' THEN ': kun uuid''er med små bogstaver' ELSE ': kun hele tal' END;
    END IF;
    IF v_noegle='fortolkninger' THEN
      SELECT coalesce(bool_and(x.foer IS NULL OR x.foer COLLATE "C"<x.nu COLLATE "C"),true) INTO v_ok
        FROM (SELECT e.v AS nu,lag(e.v) OVER (ORDER BY e.nr) AS foer FROM jsonb_array_elements_text(v_liste) WITH ORDINALITY e(v,nr)) x;
    ELSE
      SELECT coalesce(bool_and(x.foer IS NULL OR x.foer<x.nu),true) INTO v_ok
        FROM (SELECT e.v::bigint AS nu,lag(e.v::bigint) OVER (ORDER BY e.nr) AS foer FROM jsonb_array_elements_text(v_liste) WITH ORDINALITY e(v,nr)) x;
    END IF;
    IF NOT v_ok THEN RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL=v_noegle||': skal være sorteret og uden gentagelser'; END IF;
  END LOOP;
  IF v_antal=0 THEN RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL='målet er tomt'; END IF;

  -- Importens egne rækker, pr. tabel: indsat af den og ikke slettet af den igen.
  SELECT coalesce(jsonb_object_agg(x.tabel,x.noegler),'{}') INTO v_egne FROM (
    SELECT w.tabel,jsonb_agg(w.pk) AS noegler FROM (
      SELECT i.tabel,i.pk FROM private.creation_import_write i WHERE i.import_id=p_uden_import AND i.op IN ('INSERT','DELETE')
       GROUP BY i.tabel,i.pk HAVING coalesce(max(i.id) FILTER (WHERE i.op='INSERT')>coalesce(max(i.id) FILTER (WHERE i.op='DELETE'),0),false)) w
     GROUP BY w.tabel) x;
  v_egne_familier:=ARRAY(SELECT (e->>'id')::bigint FROM jsonb_array_elements(v_egne->'family') e);
  v_egne_medlemmer:=ARRAY(SELECT e FROM jsonb_array_elements(v_egne->'family_member') e);

  v_familier:=ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(p_maal->'familier') e);
  v_godser:=ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(p_maal->'godser') e);
  v_organisationer:=ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(p_maal->'organisationer') e);
  v_steder:=ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(p_maal->'steder') e);
  -- Ægtefællerne følger med en nævnt familie, fordi en vielse flytter deres viste årstal. Målet udvides aldrig gennem importens egne rækker:
  -- ellers ville en ny vielse trække rækker ind, som ikke var i summen før. (En import kan ikke skrive samme_som.)
  WITH RECURSIVE gruppe(id) AS (
    (SELECT e::bigint FROM jsonb_array_elements_text(p_maal->'personer') e
     UNION
     SELECT m.person_id FROM public.family_member m WHERE m.family_id=ANY(v_familier) AND m.rolle='partner'
        AND jsonb_build_object('family_id',m.family_id,'person_id',m.person_id,'rolle',m.rolle)<>ALL(v_egne_medlemmer))
    UNION
    SELECT n.id FROM gruppe g CROSS JOIN LATERAL (
      SELECT r.objekt_id AS id FROM public.relation r
       WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=g.id
      UNION ALL
      SELECT r.subjekt_id FROM public.relation r
       WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.objekt_id=g.id) n)
  SELECT array_agg(id) INTO v_personer FROM gruppe;
  v_personer:=coalesce(v_personer,'{}');
  -- En familie, importen selv har oprettet, følges også, så andres rækker i den ses.
  v_familier:=ARRAY(SELECT unnest(v_familier) UNION SELECT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_personer)
    AND (m.family_id=ANY(v_egne_familier) OR jsonb_build_object('family_id',m.family_id,'person_id',m.person_id,'rolle',m.rolle)<>ALL(v_egne_medlemmer)));
  v_fakta:=ARRAY(
    SELECT f.id FROM public.fact f WHERE f.subjekt_type='person' AND f.subjekt_id=ANY(v_personer)
    UNION ALL SELECT f.id FROM public.fact f WHERE f.subjekt_type='family' AND f.subjekt_id=ANY(v_familier)
    UNION ALL SELECT f.id FROM public.fact f WHERE f.subjekt_type='estate' AND f.subjekt_id=ANY(v_godser)
    UNION ALL SELECT f.id FROM public.fact f WHERE f.subjekt_type='organisation' AND f.subjekt_id=ANY(v_organisationer)
    UNION ALL SELECT f.id FROM public.fact f WHERE f.subjekt_type='place' AND f.subjekt_id=ANY(v_steder));
  v_relationer:=ARRAY(SELECT x.id FROM (
    SELECT r.id,r.subjekt_type,r.objekt_type FROM public.relation r WHERE r.subjekt_type='person' AND r.subjekt_id=ANY(v_personer)
    UNION SELECT r.id,r.subjekt_type,r.objekt_type FROM public.relation r WHERE r.objekt_type='person' AND r.objekt_id=ANY(v_personer)
    UNION SELECT r.id,r.subjekt_type,r.objekt_type FROM public.relation r WHERE r.subjekt_type='family' AND r.subjekt_id=ANY(v_familier)
    UNION SELECT r.id,r.subjekt_type,r.objekt_type FROM public.relation r WHERE r.objekt_type='family' AND r.objekt_id=ANY(v_familier)
    -- Godsernes indbyrdes forhold; en fremmed persons ejerskab er ikke med. Organisationer og steder har ingen rolle imellem sig.
    UNION SELECT r.id,r.subjekt_type,r.objekt_type FROM public.relation r
     WHERE r.subjekt_type='estate' AND r.subjekt_id=ANY(v_godser) AND r.objekt_type NOT IN ('person','family')
    UNION SELECT r.id,r.subjekt_type,r.objekt_type FROM public.relation r
     WHERE r.objekt_type='estate' AND r.objekt_id=ANY(v_godser) AND r.subjekt_type NOT IN ('person','family')) x
   WHERE 'media' NOT IN (x.subjekt_type,x.objekt_type));
  v_paastande:=ARRAY(
    SELECT a.id FROM public.assertion a WHERE a.target_type='fact' AND a.target_id=ANY(v_fakta)
    UNION ALL SELECT a.id FROM public.assertion a WHERE a.target_type='relation' AND a.target_id=ANY(v_relationer));
  v_konklusioner:=ARRAY(
    SELECT c.id FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id=ANY(v_fakta)
    UNION ALL SELECT c.id FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=ANY(v_relationer));

  FOR v_r IN SELECT * FROM (VALUES ('person','id',v_personer),('fact','id',v_fakta),('assertion','id',v_paastande),('citation','assertion_id',v_paastande),
      ('conclusion','id',v_konklusioner),('relation','id',v_relationer),('family','id',v_familier),('family_member','family_id',v_familier),
      ('estate','id',v_godser),('organisation','id',v_organisationer),('place','id',v_steder)) x(tabel,kolonne,ider) LOOP
    SELECT string_agg(format('%L,t.%I',a.attname,a.attname),',') INTO STRICT v_pk FROM pg_index i JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
     WHERE i.indrelid=format('public.%I',v_r.tabel)::regclass AND i.indisprimary;
    v_afledt:=ARRAY(SELECT p.kolonne FROM private.creation_import_projektion() p WHERE p.tabel=v_r.tabel AND p.art='cache');
    -- Et tillæg bruger kun stedets id og navn. De fem kolonner skrives altid sammen (private.saet_stedkoordinat).
    IF v_r.tabel='place' THEN v_afledt:=v_afledt||ARRAY['lat','lon','koord_kilde','koord_sikkerhed','wikidata_qid']; END IF;
    EXECUTE format($q$SELECT encode(sha256(convert_to(coalesce(string_agg(x.r,E'\n' ORDER BY x.r COLLATE "C"),''),'UTF8')),'hex')
        FROM (SELECT (to_jsonb(t)-$2)::text AS r FROM public.%I t WHERE t.%I=ANY($1) AND jsonb_build_object(%s)<>ALL($3)) x$q$,v_r.tabel,v_r.kolonne,v_pk)
      INTO v_sum USING v_r.ider,v_afledt,ARRAY(SELECT e FROM jsonb_array_elements(v_egne->v_r.tabel) e);
    v_dele:=v_dele||jsonb_build_object(v_r.tabel,v_sum);
  END LOOP;
  RETURN jsonb_build_object('samlet',encode(sha256(convert_to(jsonb_build_object('maal',p_maal,'dele',v_dele)::text,'UTF8')),'hex'),'dele',v_dele);
END $tillaeg_tilstand$;
CREATE OR REPLACE FUNCTION public.red_tillaeg_status(p_import_id uuid, p_maal jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC' SET jit=off AS $red_tillaeg_status$
DECLARE v_import private.creation_import%ROWTYPE; v_tilstand jsonb; v_r record; v_mangler text;
BEGIN
  PERFORM private.require_reimport_writer_editor();
  IF p_import_id IS NOT NULL THEN
    SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_IMPORT_UKENDT'; END IF;
  END IF;
  IF p_maal IS NOT NULL OR p_import_id IS NULL THEN
    v_tilstand:=private.tillaeg_tilstand(p_maal,p_import_id);
    FOR v_r IN SELECT * FROM (VALUES ('personer','person'),('familier','family'),('godser','estate'),('organisationer','organisation'),('steder','place')) x(noegle,tabel) LOOP
      EXECUTE format('SELECT string_agg(x.id::text,'', '' ORDER BY x.id) FROM (SELECT e::bigint AS id FROM jsonb_array_elements_text($1) e
          WHERE NOT EXISTS (SELECT 1 FROM public.%I t WHERE t.id=e::bigint) ORDER BY 1 LIMIT 20) x',v_r.tabel) INTO v_mangler USING p_maal->v_r.noegle;
      IF v_mangler IS NOT NULL THEN RAISE EXCEPTION 'TILLAEG_MAAL_UGYLDIG' USING DETAIL=v_r.noegle||': findes ikke: '||v_mangler; END IF;
    END LOOP;
  END IF;
  IF p_import_id IS NULL THEN RETURN jsonb_build_object('tilstand',v_tilstand); END IF;
  RETURN jsonb_build_object('status',v_import.status,'koersel',v_import.koersel,'publiceret_at',v_import.publiceret_at,'tilstand',v_tilstand);
END $red_tillaeg_status$;
-- SYNK SLUT gamle kroppe

-- Tabellerne låses herfra og til COMMIT. Kontrollen af, om et tillæg er begyndt, står efter låsen, så ingen kan nå at begynde på et imellem.
DO $tk_fortryd_laas$
BEGIN
  IF to_regclass('private.tillaeg_udgivelse') IS NOT NULL THEN
    LOCK TABLE private.reimport_writer_profile, private.reimport_authorization, private.reimport_batch, private.interpretation_promotion,
      private.source_persona_identity, private.source_persona_identity_event IN SHARE ROW EXCLUSIVE MODE;
    LOCK TABLE private.tillaeg_udgivelse, private.creation_import, private.creation_import_godkendelse, private.creation_import_disposition, private.reimport_event
      IN ACCESS EXCLUSIVE MODE;
  END IF;
END
$tk_fortryd_laas$;
DO $tk_fortryd_brugt$
BEGIN
  IF to_regclass('private.tillaeg_udgivelse') IS NULL THEN RETURN; END IF;
  IF EXISTS (SELECT 1 FROM private.tillaeg_udgivelse)
     OR EXISTS (SELECT 1 FROM private.reimport_writer_profile WHERE writer_config ? 'tillaeg')
     OR EXISTS (SELECT 1 FROM private.reimport_authorization WHERE expected_counts ? 'tillaeg')
     OR EXISTS (SELECT 1 FROM private.reimport_batch WHERE expected_counts ? 'tillaeg')
     OR EXISTS (SELECT 1 FROM private.reimport_event WHERE operation = 'tillaeg')
     OR EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE art = 'forslag')
     OR EXISTS (SELECT 1 FROM private.creation_import_godkendelse WHERE ark_sha256 IS NOT NULL OR tilstand_sha256 IS NOT NULL)
     OR EXISTS (SELECT 1 FROM private.interpretation_promotion WHERE evidence->>'operation' = 'tillaeg')
     OR EXISTS (SELECT 1 FROM private.source_persona_identity WHERE evidence->>'rule' = 'tillaeg-kendt-person-v1')
     OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE evidence->>'rule' = 'tillaeg-kendt-person-v1') THEN
    RAISE EXCEPTION 'TK_FORTRYD_BRUGT: der findes spor af et tillæg; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
  DROP TRIGGER trg_tillaeg_status ON private.creation_import;
  DROP FUNCTION private.tillaeg_bevis(uuid, text);
  DROP TABLE private.tillaeg_udgivelse;
  ALTER TABLE private.creation_import_godkendelse DROP COLUMN ark_sha256, DROP COLUMN tilstand_sha256;
END
$tk_fortryd_brugt$;
-- SYNK gamle regler
DO $tk_regel$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.creation_import_disposition'::regclass AND conname = 'creation_import_disposition_art_check' AND pg_get_constraintdef(oid) = $def$CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text, 'vielse_konfidens'::text, 'samme_person'::text])))$def$) THEN
    ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_art_check,
      ADD CONSTRAINT creation_import_disposition_art_check CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text, 'vielse_konfidens'::text, 'samme_person'::text])));
  END IF;
END
$tk_regel$;
DO $tk_regel$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.reimport_event'::regclass AND conname = 'reimport_event_operation_check' AND pg_get_constraintdef(oid) = $def$CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,samme_som,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}'::text[])))$def$) THEN
    ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check,
      ADD CONSTRAINT reimport_event_operation_check CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,samme_som,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}'::text[])));
  END IF;
END
$tk_regel$;
-- SYNK SLUT gamle regler

-- Først de fire hjælpere, de gamle kroppe ovenfor ikke længere kalder, i planens rækkefølge; så resten.
-- SYNK nye funktioner
DROP FUNCTION IF EXISTS private.tillaeg_kort_fortrudt(uuid,integer);
DROP FUNCTION IF EXISTS private.bogtekst_personaer(bigint);
DROP FUNCTION IF EXISTS private.tillaeg_andres_personaer(bigint,uuid[]);
DROP FUNCTION IF EXISTS private.tillaeg_kortkobling(uuid[]);
DROP FUNCTION IF EXISTS private.bogtekst_egen_liste(bigint);
DROP FUNCTION IF EXISTS private.bogtekst_fundsvar(jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_kildetekst_visning(bigint,uuid[],jsonb,uuid[],jsonb,jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_linje_paa(jsonb,jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_linjenoegle(jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_linjetekst(jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_net_brudt(bigint,jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_net_foer(bigint,uuid[],jsonb,jsonb,text[]);
DROP FUNCTION IF EXISTS private.bogtekst_skal_besvares(bigint,uuid[],uuid[],jsonb,jsonb,jsonb,jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_stykker(uuid[]);
DROP FUNCTION IF EXISTS private.bogtekst_tilbage(jsonb);
DROP FUNCTION IF EXISTS private.bogtekst_uden_profil(bigint);
DROP FUNCTION IF EXISTS private.bogtekst_uden_profil_raekker(bigint);
DROP FUNCTION IF EXISTS private.check_tillaeg_regel(uuid,bigint,integer,jsonb);
DROP FUNCTION IF EXISTS private.import_tillaeg_config(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_batchprofil(uuid,text,bigint,text);
DROP FUNCTION IF EXISTS private.tillaeg_config_ok(jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_daekning(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_egne(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_element_led(text);
DROP FUNCTION IF EXISTS private.tillaeg_fakta_flere();
DROP FUNCTION IF EXISTS private.tillaeg_floruit_personer(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_forslag(bigint,uuid[],uuid);
DROP FUNCTION IF EXISTS private.tillaeg_fortryd_maal(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_forudsaetning(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_grunde();
DROP FUNCTION IF EXISTS private.tillaeg_kontroller(uuid,uuid);
DROP FUNCTION IF EXISTS private.tillaeg_kraev_noegler(bigint,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_kraev_operationer(uuid,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_kvittering_ok(jsonb,text[]);
DROP FUNCTION IF EXISTS private.tillaeg_kvittering_ord();
DROP FUNCTION IF EXISTS private.tillaeg_maal_kontroller(jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_maalraekker(jsonb,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_operationer();
DROP FUNCTION IF EXISTS private.tillaeg_person_kobling(private.creation_import,uuid,bigint);
DROP FUNCTION IF EXISTS private.tillaeg_person_ok(uuid,bigint);
DROP FUNCTION IF EXISTS private.tillaeg_praedikater();
DROP FUNCTION IF EXISTS private.tillaeg_status_vagt();
DROP FUNCTION IF EXISTS private.tillaeg_trin();
DROP FUNCTION IF EXISTS private.tillaeg_trin_accept(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_person(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_vielse(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_udgivelse_vagt();
DROP FUNCTION IF EXISTS private.tillaeg_vielse_promotion(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_visning(bigint[],uuid);
DROP FUNCTION IF EXISTS public.red_apply_reimport_tillaeg(uuid,text,jsonb);
DROP FUNCTION IF EXISTS public.red_slet_poster_uden_profil(bigint,text,integer);
DROP FUNCTION IF EXISTS public.red_tillaeg_afslut(uuid);
DROP FUNCTION IF EXISTS public.red_tillaeg_laas(uuid,text,jsonb,jsonb,text,jsonb);
-- SYNK SLUT nye funktioner

SET LOCAL client_min_messages TO DEFAULT;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
