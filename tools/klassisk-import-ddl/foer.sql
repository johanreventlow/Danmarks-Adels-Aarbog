-- Import af ældre årbøger: står databasen, som blokken klassisk-import forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   KI_FOER_BLOK_FINDES  noget fra blokken findes allerede
--   KI_FOER_FUNKTION     en funktion, blokken erstatter, er ikke den, tilbagerulningen ville sætte tilbage: en anden ændring er kommet i
--                        prod siden. Skift PROD_SQL i tests/sql/test-klassisk-import-upgrade.sh, og kør synk.py og testene igen
--   KI_FOER_REGEL        en af de tre tabelregler, blokken udvider, er ikke den ventede
--   KI_FOER_IMPORT       en import eller en importkørsel er åben; gør den færdig, eller fortryd den
-- Listerne skrives af tools/klassisk-import-ddl/synk.py; ret dem ikke her.
\set ON_ERROR_STOP on
DO $ki_foer$
DECLARE r record; v_oid oid;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
               AND pronamespace::regnamespace::text || '.' || proname = ANY (ARRAY[
    -- SYNK nye navne
    'private.aegtefaelle_foedselsaar',
    'private.aegtefaelle_navn',
    'private.aegtefaelle_navn_har_titel',
    'private.aegteskab_markoerer_klassisk',
    'private.aegteskabsoverskrift',
    'private.barn_ordinal_af_overskrift',
    'private.barn_overskrift',
    'private.doedsgrundlag_for_persona',
    'private.er_titelord',
    'private.foedt_efter',
    'private.foraelder_vielser',
    'private.i_aaben_parentes',
    'private.import_doedskort_ok',
    'private.import_har_profilvalg',
    'private.import_postens_person',
    'private.import_vielse_konfidens',
    'private.kildens_vielsesform',
    'private.kraev_samme_person_mulig',
    'private.navn_uden_titel',
    'private.person_from_persona_grundlag_v2',
    'private.persona_liv_v2',
    'private.relation_book_ordinal_klassisk',
    'private.relation_child_ref_flok',
    'private.samme_person_vaerdi_ok',
    'private.sikkert_aar',
    'private.tvivl_i_parentes',
    'private.uden_klammer',
    'private.vielse_aar_klassisk',
    'private.vielse_ja_flytter_barn',
    'private.vielse_konfidens_ok',
    'private.vielse_nummer_klassisk',
    'private.vielse_senest',
    'public.red_apply_reimport_samme_som'
    -- SYNK SLUT nye navne
     ]))
     OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'private.relation_persona_profile'::regclass AND attname = 'vielsesform' AND NOT attisdropped)
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid IN ('private.creation_import_disposition'::regclass, 'private.reimport_event'::regclass)
                  AND pg_get_constraintdef(oid) ~ 'samme_person|vielse_konfidens|samme_som') THEN
    RAISE EXCEPTION 'KI_FOER_BLOK_FINDES: blokken er allerede lagt på, helt eller delvist' USING ERRCODE = '55000';
  END IF;
  FOR r IN SELECT * FROM (VALUES
    -- SYNK summer
    ('private.bogtekst_steder()','c2278fa835274021ae9b6bad5626f5a4','search_path=pg_catalog, public, private',true,false),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)','fe181d22617cf67c9cc5521dfeec1573','search_path=pg_catalog, public, private',true,false),
    ('private.creation_import_capture()','a75f44ecfcb5aa4d7a2238474596e4bd','search_path=pg_catalog, private',true,false),
    ('private.creation_import_tabelklasse()','240b6cc46d67704cb67b17732919419c','search_path=pg_catalog, public, private',true,false),
    ('private.family_create_payload_ok(text,jsonb,bigint)','e19816713488ae8e9b5053846b48eb8d','search_path=pg_catalog',true,false),
    ('private.foraeldre_par_vaerdi_ok(jsonb)','3f13d57da839c8084258b837c4b4b3f5','search_path=pg_catalog',true,false),
    ('private.import_daekning(uuid)','7514b82217c79678dad288b9d39697d9','search_path=pg_catalog, public, private',true,false),
    ('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)','7a60cecd69af9ad5307990051126f5fc','search_path=pg_catalog, public, private',true,false),
    ('private.person_purge_inventar()','1012451163fc54d89550794c5f989089','search_path=pg_catalog, public, private',true,false),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)','60275fc1a511fc618fc59a64816b5948','search_path=pg_catalog, public, private',true,false),
    ('private.validate_reimport_authorization_payload(jsonb,jsonb)','3bcffd7e69bc2510c8d6e361f4e88911','search_path=pg_catalog',true,false),
    ('private.validate_reimport_writer_config(jsonb)','3f55d47412a203c076812c7048a5ef9a','search_path=pg_catalog',true,false),
    ('private.write_interpretation_proposal(uuid,text,jsonb)','98c6f9b3dea1582e5ddf23a6709affe4','search_path=pg_catalog, public, private, extensions',true,false),
    ('private.write_relation_persona(uuid,text,jsonb)','82afd3f0a72ac255bf85c5132bd9cb01','search_path=pg_catalog, public, private, extensions',true,false),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)','01d36253acc3f4f196f947643c7ab231','search_path=pg_catalog, public, private, extensions',true,true),
    ('public.red_apply_reimport_family_marriage(uuid,text,jsonb)','1800f86342d04a5961f14fe2e325f09f','search_path=pg_catalog, public, private, extensions',true,true),
    ('public.red_apply_reimport_import_activate(uuid,text,jsonb)','68cbe5549b42517b61b0e7582a76a5fe','search_path=pg_catalog, public, private',true,true),
    ('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)','d0556f09e636792b61c706f3c0cb1fab','search_path=pg_catalog, private',true,true),
    ('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)','e4e405b0deb57a8f21a3e8ff03ae1e22','search_path=pg_catalog, public, private, extensions',true,true),
    ('public.red_apply_reimport_spouse_create(uuid,text,jsonb)','b6adb3424dc0e4ed922c4a39c2d21d86','search_path=pg_catalog, public, private, extensions',true,true),
    ('public.red_apply_reimport_spouse_name(uuid,text,jsonb)','9d3f00a98c7953820bd5d60608a2cf11','search_path=pg_catalog, public, private, extensions',true,true),
    ('public.red_finalize_reimport(uuid)','4a677d8797f8a6a9bdabd3eb3508bcd5','search_path=pg_catalog, public, private',true,true),
    ('public.red_reimport_batch_result(uuid,uuid)','91151b17c2ea2f4678c231af7ddeec13','search_path=pg_catalog, public, private',true,true)
    -- SYNK SLUT summer
  ) AS p(sig, body_md5, config, definer, klient) LOOP
    v_oid := to_regprocedure(r.sig);
    IF v_oid IS NULL OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = v_oid AND md5(p.prosrc) = r.body_md5 AND p.prosecdef = r.definer
                                       AND array_to_string(p.proconfig, ', ') = r.config)
       OR ARRAY(SELECT rol FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) rol WHERE has_function_privilege(rol, v_oid, 'EXECUTE'))
          IS DISTINCT FROM (CASE WHEN r.klient THEN ARRAY['authenticated'] ELSE '{}' END) THEN
      RAISE EXCEPTION 'KI_FOER_FUNKTION: % mangler eller er ikke den ventede', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    -- SYNK regler
    ('private.creation_import_disposition','creation_import_disposition_art_check',$def$CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text])))$def$),
    ('private.creation_import_disposition','creation_import_disposition_check',$def$CHECK (((person_id IS NULL) OR (art = ANY (ARRAY['identitet'::text, 'prod_person'::text]))))$def$),
    ('private.reimport_event','reimport_event_operation_check',$def$CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}'::text[])))$def$)
    -- SYNK SLUT regler
  ) AS c(tabel, navn, definition) LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = to_regclass(r.tabel) AND c.conname = r.navn AND c.contype = 'c'
                     AND c.convalidated AND pg_get_constraintdef(c.oid) = r.definition) THEN
      RAISE EXCEPTION 'KI_FOER_REGEL: % på % er ikke den ventede', r.navn, r.tabel USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM private.creation_import i WHERE private.bogtekst_import_aaben(i.id))
     OR EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'KI_FOER_IMPORT: en import eller en importkørsel er åben' USING ERRCODE = '55000';
  END IF;
END $ki_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL reimport_event ' || count(*) FROM private.reimport_event;
SELECT 'ANTAL creation_import_disposition ' || count(*) FROM private.creation_import_disposition;
SELECT 'ANTAL relation_persona_profile ' || count(*) FROM private.relation_persona_profile;
SELECT 'OK foer: databasen står, som blokken forventer, og blokken er ikke lagt på';
