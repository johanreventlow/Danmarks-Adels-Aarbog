\set ON_ERROR_STOP on
-- Redaktion etape 1, PR 2 (#552): tilbagerulning af blokken redaktion-etape1. Bringer kataloget tilbage til a76db943 (prods
-- SQL efter §100): 7 erstattede funktioner får basens krop, search_path og rettigheder (2 af dem med deres gamle
-- signatur), 17 nye funktioner fjernes, og change_set mister kolonnen handling_noegle og dens indeks.
--
-- GENERERET af tools/redaktion-etape1-ddl/gen-fortryd.sh; redigér ikke i hånden. Opgraderingstesten sammenligner med generatoren.
--
-- KØRES I ÉN TRANSAKTION: psql -X -1 -v ON_ERROR_STOP=1 -f <denne fil>. Så ruller enhver fejl alt tilbage, og intet står halvt.
-- Filen har ingen BEGIN/COMMIT og stopper før den første ændring, hvis den ikke køres i en transaktion.
-- KUN MED PSQL: første linje er en psql-kommando, så filen kan ikke køres gennem MCP (supabase-write) eller Supabases SQL-editor.
-- Projektejerens vej er zsh tools/redaktion-etape1-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det.
--
-- DATATAB: DROP COLUMN handling_noegle sletter de handlingsnøgler, der er gemt siden udrulningen; blokken kan lægges på igen,
-- men nøglerne kommer ikke tilbage. Ændringssættene selv og historikken i change_event røres ikke. Antallet skrives ud.
-- Sæt fra red_publicer_udgave, der er skrevet efter udrulningen, beholder kilden som subjekt; før udrulningen havde de intet subjekt.
-- KLIENTEN: web fra PR 3 kalder red_historik, red_min_handling, red_relation_oprindelse og de nye parametre på
-- red_saet_estate og red_placer_sted. Rul web tilbage FØR denne fil, ellers fejler de kald.
-- LÅSE: change_set låses ACCESS EXCLUSIVE fra start til COMMIT (højst 2 s ventetid, ellers 55P03 og intet ændret). Låsen tages FØR
-- drift-vagten, så også en kørsel, vagten afviser, kan holde andre skrivere og læsere af change_set i kø: op til 2 s, mens den
-- venter på låsen, og derefter så længe vagten varer.
--
-- Stopper med ERRCODE 55000, uden at noget er ændret:
--   REDAKTION_ETAPE1_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion
--   REDAKTION_ETAPE1_FORTRYD_DRIFT        en af blokkens funktioner mangler, er ændret siden eller ejes af en anden rolle (også når
--                                         blokken ikke er kørt, eller filen allerede er)
--   REDAKTION_ETAPE1_FORTRYD_SLUT         slutkontrollen finder ikke basens funktioner og rettigheder
SET LOCAL redaktion_etape1.fortryd = 'i_transaktion';
DO $fortryd_transaktion$
BEGIN
  IF current_setting('redaktion_etape1.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE1_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, public;

LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;

-- Blokkens 24 funktioner skal være præcis dem, der blev rullet ud: er en af dem ændret siden, ville basens krop
-- overskrive den nyere rettelse.
DO $fortryd_drift$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(b.sig || CASE WHEN p.oid IS NULL THEN ' (mangler)' ELSE '' END, ', ') INTO v_afvig FROM (VALUES
    ('private.historik_dato(date,date,text)', 'b5d4292f8c10b368e43df3233e648b05', 'search_path=pg_catalog, public, private'),
    ('private.historik_event_poster(bigint[])', 'fb482782cbe2de9cf75b8c69cdf6cefc', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off'),
    ('private.historik_handling(bigint)', 'f34c2c3c82b5504cdc94b9530eb311ca', 'search_path=pg_catalog, public, private'),
    ('private.historik_handling_for(bigint[])', '7b9b1d3a872ef4ded5b52184839d8ce4', 'search_path=pg_catalog, public, private'),
    ('private.historik_handling_regel()', 'dfc235cb2e4f8ffbefd06a49967b2229', 'search_path=pg_catalog, public, private'),
    ('private.historik_linjer(bigint,text,bigint)', 'fea15c58580558db7709dbe5f45c9beb', 'search_path=pg_catalog, public, private'),
    ('private.historik_linjer_for(bigint[],text,bigint)', 'cfd71c1c747fc6d4b50ec7d932c25fed', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off'),
    ('private.historik_navn(text,bigint)', 'c1c168b32d0804aafcaf5c5ad0a0fefa', 'search_path=pg_catalog, public, private'),
    ('private.historik_post_findes(text,bigint)', 'a4102077d5c9fc0575b66def0a1ba8af', 'search_path=pg_catalog, public, private'),
    ('private.historik_saet_for_post(text,bigint)', '3ba1221c079db203de3e9e4b793c5a0f', 'search_path=pg_catalog, public, private, enable_nestloop=off, enable_mergejoin=off, enable_memoize=off, jit=off'),
    ('private.historik_saet_json(bigint,text,bigint)', 'fa69a35b5b5ee77a0694d6134e1b728f', 'search_path=pg_catalog, public, private'),
    ('private.historik_side_json(bigint[],text,bigint)', '2c76741af3c98e8a4f4eeeab597ae174', 'search_path=pg_catalog, public, private'),
    ('private.person_purge_undtagelser()', 'a7373f543fb6ec53d40b3d14e24ee1cb', 'search_path=pg_catalog, public, private'),
    ('private.relation_oprindelse(bigint)', '1a2c0ccb4011a196837ccb07b4d7caf7', 'search_path=pg_catalog, public, private'),
    ('private.relationers_oprindelse(bigint[])', 'c7b824ebea9a0b4c2089b6560a6e5260', 'search_path=pg_catalog, public, private'),
    ('public.begin_change_set(text,text,text,bigint)', 'b8f80fbd23bbc7baa8f0138873a157f4', 'search_path=public'),
    ('public.red_historik(text,bigint,bigint,integer)', 'e5bbe11eaea7952556832f8b1f1c4687', 'search_path=pg_catalog, public, private'),
    ('public.red_min_handling(uuid)', 'f3e559f1eca9a67b84b963d9026b20ee', 'search_path=pg_catalog, public, private'),
    ('public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)', 'b245d8bb7e902b97b7b8416cbf3b21d1', 'search_path=public'),
    ('public.red_publicer_udgave(bigint)', '14a6d2e301ab0a50b2617997d5fee51a', 'search_path=public'),
    ('public.red_relation_oprindelse(bigint[])', '4c98a53f668668c582cf01e8a4769643', 'search_path=pg_catalog, public, private'),
    ('public.red_saet_estate(bigint,text,text,text,text)', '9e12941c9682b41dfbf6ab8810629735', 'search_path=public'),
    ('public.red_sammenlaeg_estate(bigint,bigint)', '524132220962ba79402ebe10f70f2009', 'search_path=public'),
    ('public.red_slet_relation(bigint)', '163e5ea7aad625e822d485f1919737a2', 'search_path=public')
    ) AS b(sig, body, config)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> b.body OR array_to_string(p.proconfig, ', ') IS DISTINCT FROM b.config
      OR p.proowner <> (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user);
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE1_FORTRYD_DRIFT: afviger fra blokken: % — stop og afklar; intet ændret', v_afvig USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'REDAKTION_ETAPE1_FORTRYD: % ændringssæt har en handlingsnøgle, som går tabt',
    (SELECT count(*) FROM public.change_set WHERE handling_noegle IS NOT NULL);
END
$fortryd_drift$;

-- 1. De 5 erstattede funktioner med uændret signatur. CREATE OR REPLACE bevarer ejeren og rettigheder, der ikke kommer fra
--    repoet (service_role); PUBLIC, anon og authenticated sættes til basens.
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
$function$
;
REVOKE ALL ON FUNCTION private.person_purge_undtagelser() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.begin_change_set(p_operation text, p_summary text, p_subjekt_type text DEFAULT NULL::text, p_subjekt_id bigint DEFAULT NULL::bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_existing text; v_id bigint; v_uid uuid; v_navn text; v_rolle text;
BEGIN
  v_existing := current_setting('app.change_set_id', true);
  IF v_existing IS NOT NULL AND v_existing <> '' THEN
    RETURN v_existing::bigint;  -- genbrug aktivt sæt; opret intet, nulstil intet
  END IF;
  v_uid := auth.uid();
  SELECT coalesce(p.navn, p.email, v_uid::text), p.rolle INTO v_navn, v_rolle
    FROM profiles p WHERE p.id = v_uid;
  v_navn  := coalesce(v_navn, 'ukendt');
  v_rolle := coalesce(v_rolle, 'medlem');
    INSERT INTO change_set(actor_id, actor_navn, actor_rolle, operation, summary,
                         subjekt_type, subjekt_id, subjekt_synlighed)
    VALUES (v_uid, v_navn, v_rolle, p_operation, p_summary,
            p_subjekt_type, p_subjekt_id, _subjekt_synlighed(p_subjekt_type, p_subjekt_id)) RETURNING id INTO v_id;
  PERFORM set_config('app.change_set_id', v_id::text, true);
  PERFORM set_config('app.change_seq', '0', true);
  RETURN v_id;
END $function$
;
REVOKE ALL ON FUNCTION public.begin_change_set(text,text,text,bigint) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.red_publicer_udgave(p_source_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_n integer; v_skip integer;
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
                 WHERE fm1.person_id = p.id))
    AND NOT EXISTS (SELECT 1 FROM private.creation_import i
                    JOIN private.creation_import_write w ON w.import_id = i.id AND w.tabel = 'person' AND w.op = 'INSERT'
                    WHERE i.status <> 'publiceret' AND w.pk = jsonb_build_object('id', p.id));
  GET DIAGNOSTICS v_n = ROW_COUNT;
  -- 7b L1b PR3 (Task 15c, B57): personer på skrivelisten for en import, der endnu ikke er aktiveret (status <> 'publiceret'), springes over;
  -- antallet returneres. Det er et filter, ikke en afvisning: resten af udgaven/udvalget publiceres som før.
  SELECT count(*) INTO v_skip FROM person p
  WHERE p.staged = true
    AND (EXISTS (SELECT 1 FROM person_external_id pei
                 WHERE pei.person_id = p.id AND pei.source_id = p_source_id)
      OR EXISTS (SELECT 1 FROM family_member fm1
                 JOIN family_member fm2 ON fm2.family_id = fm1.family_id
                 JOIN person_external_id pei ON pei.person_id = fm2.person_id
                   AND pei.source_id = p_source_id
                 WHERE fm1.person_id = p.id))
    AND EXISTS (SELECT 1 FROM private.creation_import i
                    JOIN private.creation_import_write w ON w.import_id = i.id AND w.tabel = 'person' AND w.op = 'INSERT'
                    WHERE i.status <> 'publiceret' AND w.pk = jsonb_build_object('id', p.id));
  RETURN jsonb_build_object('publiceret_source', p_source_id, 'personer_afstaget', v_n, 'springes_over_import', v_skip);
END $function$
;
REVOKE ALL ON FUNCTION public.red_publicer_udgave(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.red_publicer_udgave(bigint) TO authenticated;

CREATE OR REPLACE FUNCTION public.red_sammenlaeg_estate(p_fra bigint, p_til bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_fundet int := 0; v_fra_navn text; v_til_navn text; v_hvad text; v_rel record;
        v_ejer int := 0; v_afb int := 0; v_hu int := 0; v_n int;
        v_fra_sted bigint; v_til_sted bigint; v_sted text; v_fra_gs bigint; v_til_gs bigint; v_gs text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM private.steder_isolation_vagt('red_sammenlaeg_estate');
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  -- Strukturlåsen før godsrækkerne (Codex-review PR 1): red_sammenlaeg_sted låser kildestedets godser i id-orden, og
  -- omskrivningen af hører_under nedenfor låser et tredje gods FOR SHARE uden for id-orden; uden den fælles lås gav de
  -- to sammenlægninger baglås (40P01).
  PERFORM private.steder_struktur_laas();
  IF p_fra = p_til THEN
    RAISE EXCEPTION 'ESTATE_RELATION_SELV: gods % kan ikke lægges sammen i sig selv', p_fra USING ERRCODE = '23514';
  END IF;
  IF p_fra < p_til THEN
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_fra_navn, v_fra_sted, v_fra_gs FROM estate e WHERE e.id = p_fra FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_til_navn, v_til_sted, v_til_gs FROM estate e WHERE e.id = p_til FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
  ELSE
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_til_navn, v_til_sted, v_til_gs FROM estate e WHERE e.id = p_til FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
    SELECT e.navn, e.sted_id, e.godssted_id INTO v_fra_navn, v_fra_sted, v_fra_gs FROM estate e WHERE e.id = p_fra FOR NO KEY UPDATE;
    IF FOUND THEN v_fundet := v_fundet + 1; END IF;
  END IF;
  IF v_fundet <> 2 THEN
    RAISE EXCEPTION 'ESTATE_FINDES_IKKE: gods % eller gods % findes ikke', p_fra, p_til USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM estate e WHERE e.id IN (p_fra, p_til) AND e.slags = 'ikke_gods') THEN
    RAISE EXCEPTION 'ESTATE_IKKE_GODS: gods % eller gods % er markeret »ikke et gods« og kan ikke lægges sammen', p_fra, p_til
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_fra AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er allerede lagt sammen med et andet gods', p_fra USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_til AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er lagt sammen med et andet gods; læg sammen i det', p_til
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation r WHERE r.objekt_type = 'estate' AND r.objekt_id = p_fra AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_SAMMENLAGT_KAEDE: andre godser er lagt sammen i gods %, så det kan ikke selv lægges sammen', p_fra
      USING ERRCODE = '23514';
  END IF;
  -- Andre koblinger end dem, der flyttes (hver med sin typekolonne: et id alene kan være en anden entitets).
  v_hvad := CASE
    WHEN EXISTS (SELECT 1 FROM narrative x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'et narrativ'
    WHEN EXISTS (SELECT 1 FROM fact x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'et faktum'
    WHEN EXISTS (SELECT 1 FROM note x WHERE x.target_type = 'estate' AND x.target_id = p_fra) THEN 'en note'
    WHEN EXISTS (SELECT 1 FROM entity_description x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en beskrivelse'
    WHEN EXISTS (SELECT 1 FROM text_mention x WHERE x.maal_type = 'estate' AND x.maal_id = p_fra) THEN 'en tekstomtale'
    WHEN EXISTS (SELECT 1 FROM story x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en fortælling'
    WHEN EXISTS (SELECT 1 FROM haendelse x WHERE x.subjekt_type = 'estate' AND x.subjekt_id = p_fra) THEN 'en hændelse'
    WHEN EXISTS (SELECT 1 FROM relation r
                  WHERE ((r.subjekt_type = 'estate' AND r.subjekt_id = p_fra) OR (r.objekt_type = 'estate' AND r.objekt_id = p_fra))
                    AND NOT (r.rolle = 'hører_under'
                             OR (r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') AND r.objekt_type = 'estate' AND r.objekt_id = p_fra
                                 AND r.subjekt_type IS DISTINCT FROM 'estate'))) THEN 'en anden relation'
  END;
  IF v_hvad IS NOT NULL THEN
    RAISE EXCEPTION 'ESTATE_HAR_ANDRE_KOBLINGER: gods % har %, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først',
      p_fra, v_hvad USING ERRCODE = '23514';
  END IF;
  -- En hører_under direkte mellem de to ville efter omskrivningen pege fra det overlevende gods til sig selv.
  IF EXISTS (SELECT 1 FROM relation r WHERE r.rolle = 'hører_under' AND r.subjekt_type = 'estate' AND r.objekt_type = 'estate'
                AND ((r.subjekt_id = p_fra AND r.objekt_id = p_til) OR (r.subjekt_id = p_til AND r.objekt_id = p_fra))) THEN
    RAISE EXCEPTION 'ESTATE_HOERER_UNDER_INDBYRDES: gods % og gods % hører under hinanden; fjern den relation, før de lægges sammen',
      p_fra, p_til USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM relation a JOIN relation b
                ON b.subjekt_type = a.subjekt_type AND b.subjekt_id = a.subjekt_id
               AND b.objekt_type = 'estate' AND b.objekt_id = p_til AND b.rolle = 'afbildet'
              WHERE a.objekt_type = 'estate' AND a.objekt_id = p_fra AND a.rolle = 'afbildet') THEN
    RAISE EXCEPTION 'ESTATE_BILLEDE_PAA_BEGGE: samme billede er på gods % og gods %; fjern det ene først', p_fra, p_til
      USING ERRCODE = '23505';
  END IF;
  -- 7b (Codex-review PR 1): overtager målet kildens godssted, skrives målets række, og en ny henvisning til godsstedet
  -- opstår; ingen af dem må ligge i et åbent 7b-vindue.
  IF v_fra_gs IS NOT NULL AND v_til_gs IS NULL THEN
    IF private.kortred_7b_aaben('estate', p_til) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: estate % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_til USING ERRCODE = '55000';
    END IF;
    IF private.kortred_7b_aaben('place', v_fra_gs) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: place % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_fra_gs USING ERRCODE = '55000';
    END IF;
  END IF;
  -- Samme for stedet (sted_id), når målet overtager kildens.
  IF v_fra_sted IS NOT NULL AND v_til_sted IS NULL THEN
    IF private.kortred_7b_aaben('estate', p_til) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: estate % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_til USING ERRCODE = '55000';
    END IF;
    IF private.kortred_7b_aaben('place', v_fra_sted) THEN
      RAISE EXCEPTION 'PLACE_7B_LAAST: place % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', v_fra_sted USING ERRCODE = '55000';
    END IF;
  END IF;

  PERFORM begin_change_set('red_sammenlaeg_estate',
    format('Lagde gods %s »%s« sammen i gods %s »%s«', p_fra, v_fra_navn, p_til, v_til_navn), 'estate', p_til);
  FOR v_rel IN SELECT r.id, r.rolle FROM relation r
                WHERE r.objekt_type = 'estate' AND r.objekt_id = p_fra
                  AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet') ORDER BY r.id LOOP
    PERFORM red_flyt_estate_relation(v_rel.id, p_til);
    IF v_rel.rolle = 'afbildet' THEN v_afb := v_afb + 1; ELSE v_ejer := v_ejer + 1; END IF;
  END LOOP;
  UPDATE relation SET subjekt_id = p_til WHERE subjekt_type = 'estate' AND subjekt_id = p_fra AND rolle = 'hører_under';
  GET DIAGNOSTICS v_n = ROW_COUNT; v_hu := v_n;
  UPDATE relation SET objekt_id = p_til WHERE objekt_type = 'estate' AND objekt_id = p_fra AND rolle = 'hører_under';
  GET DIAGNOSTICS v_n = ROW_COUNT; v_hu := v_hu + v_n;
  -- Stedet: det beholdte gods overtager det sammenlagtes sted, hvis det selv mangler et; ellers beholdes dets eget
  -- (er de forskellige, meldes »konflikt«). Ændringen står i samme ændringssæt og fortrydes med det.
  v_sted := CASE WHEN v_fra_sted IS NULL THEN CASE WHEN v_til_sted IS NULL THEN 'ingen' ELSE 'beholdt' END
                 WHEN v_til_sted IS NULL THEN 'overtaget'
                 WHEN v_til_sted = v_fra_sted THEN 'beholdt'
                 ELSE 'konflikt' END;
  IF v_sted = 'overtaget' THEN
    UPDATE estate SET sted_id = v_fra_sted WHERE id = p_til;
  END IF;
  -- Godsstedet efter samme regel (trg_estate_godssted gælder for overtagelsen).
  IF v_fra_gs IS NOT NULL THEN
    v_gs := CASE WHEN v_til_gs IS NULL THEN 'overtaget' WHEN v_til_gs = v_fra_gs THEN 'beholdt' ELSE 'konflikt' END;
    IF v_gs = 'overtaget' THEN
      UPDATE estate SET godssted_id = v_fra_gs WHERE id = p_til;
    END IF;
  END IF;
  INSERT INTO relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('estate', p_fra, 'estate', p_til, 'sammenlagt_i');
  RETURN jsonb_build_object('flyttet_ejer', v_ejer, 'flyttet_afbildet', v_afb, 'flyttet_hoerer_under', v_hu, 'sted', v_sted)
    || CASE WHEN v_gs IS NULL THEN '{}'::jsonb
            WHEN v_gs = 'konflikt' THEN jsonb_build_object('godssted', v_gs, 'godssted_fra', v_fra_gs)
            ELSE jsonb_build_object('godssted', v_gs) END;
END
$function$
;
REVOKE ALL ON FUNCTION public.red_sammenlaeg_estate(bigint,bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.red_sammenlaeg_estate(bigint,bigint) TO authenticated;

CREATE OR REPLACE FUNCTION public.red_slet_relation(p_relation_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_role text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Review 37 D9: fortryd/slet-låsen (delt) før alle andre låse, også identitetsprotokollens; se red_fortryd_change_set.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  -- Klassificér uden rækkelås. Identity/absent tager den globale protokol før
  -- change_set; unrelated bevarer repository-ordenen change_set -> relation tuple.
  SELECT rolle INTO v_role FROM relation WHERE id=p_relation_id;
  IF NOT FOUND OR v_role IN ('samme_som','ikke_samme_som') THEN
    PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
    PERFORM private.guard_identity_mutation_snapshot();
    PERFORM private.prelock_identity_relation_delete(p_relation_id);
    PERFORM begin_change_set('red_slet_relation', format('Slettede relation %s', p_relation_id), NULL, NULL);
  ELSE
    PERFORM begin_change_set('red_slet_relation', format('Slettede relation %s', p_relation_id), NULL, NULL);
    -- Helperen tager kun tuple-lock. Rolle-drift til identity fejler retry-required;
    -- helperen tager aldrig advisory/generation sent.
    PERFORM private.prelock_identity_relation_delete(p_relation_id);
  END IF;
  PERFORM _delete_relation_evidence(p_relation_id);
END $function$
;
REVOKE ALL ON FUNCTION public.red_slet_relation(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.red_slet_relation(bigint) TO authenticated;

-- 2. De 2 funktioner med ny signatur: den nye fjernes, før den gamle genskabes, så der aldrig står to. Den genskabte er et
--    nyt objekt og får databasens standardrettigheder; derfor lukkes alle fire roller, før authenticated får EXECUTE.
DROP FUNCTION public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean);
DROP FUNCTION public.red_saet_estate(bigint,text,text,text,text);

CREATE OR REPLACE FUNCTION public.red_placer_sted(p_place_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text, p_fjern_qid boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_navn text; v_type text; v_lat double precision; v_lon double precision; v_kilde text; v_sik text; v_qid text;
  v_ny_lat double precision; v_ny_lon double precision; v_ny_kilde text; v_ny_sik text; v_ny_qid text; v_flyttet boolean;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM private.steder_isolation_vagt('red_placer_sted');
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
  SELECT p.navn, p.type, p.lat, p.lon, p.koord_kilde, p.koord_sikkerhed, p.wikidata_qid
    INTO v_navn, v_type, v_lat, v_lon, v_kilde, v_sik, v_qid
    FROM public.place p WHERE p.id = p_place_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'KORTRED_STED_UKENDT: sted % findes ikke', p_place_id USING ERRCODE = 'P0002';
  END IF;
  IF v_type IN ('land','region') THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: et %-sted får ikke et punkt', v_type USING ERRCODE = '22023';
  END IF;
  IF (p_lat IS NULL) <> (p_lon IS NULL) THEN
    RAISE EXCEPTION 'KORTRED_UGYLDIG: bredde og længde skal begge gives eller begge udelades' USING ERRCODE = '22023';
  END IF;
  IF p_lat IS NULL THEN
    IF p_sikkerhed IS NOT NULL THEN
      RAISE EXCEPTION 'KORTRED_UGYLDIG: sikkerhed kan ikke gives, når punktet fjernes' USING ERRCODE = '22023';
    END IF;
  ELSE
    -- BETWEEN er falsk for NaN og for ±Infinity.
    IF NOT (p_lat BETWEEN -90 AND 90) OR NOT (p_lon BETWEEN -180 AND 180) THEN
      RAISE EXCEPTION 'KORTRED_UGYLDIG: bredde skal ligge i [-90, 90] og længde i [-180, 180]' USING ERRCODE = '22023';
    END IF;
    IF p_sikkerhed IS NULL OR p_sikkerhed NOT IN ('sikker','omtrentlig') THEN
      RAISE EXCEPTION 'KORTRED_UGYLDIG: sikkerhed skal være sikker eller omtrentlig' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF private.kortred_7b_aaben('place', p_place_id) THEN
    RAISE EXCEPTION 'KORTRED_7B_AABEN: sted % er skrevet af en 7b-import, hvis fortrydelsesvindue er åbent', p_place_id
      USING ERRCODE = '55000';
  END IF;
  IF p_lat IS NULL THEN
    v_ny_lat := NULL; v_ny_lon := NULL; v_ny_sik := NULL; v_ny_kilde := 'redaktoer';
  ELSE
    v_flyttet := v_lat IS NULL OR v_lon IS NULL OR abs(p_lat - v_lat) > 1e-6 OR abs(p_lon - v_lon) > 1e-6;
    IF v_flyttet THEN
      v_ny_lat := p_lat; v_ny_lon := p_lon; v_ny_kilde := 'redaktoer';
    ELSE
      v_ny_lat := v_lat; v_ny_lon := v_lon; v_ny_kilde := v_kilde;
    END IF;
    v_ny_sik := p_sikkerhed;
  END IF;
  v_ny_qid := CASE WHEN coalesce(p_fjern_qid, false) THEN NULL ELSE v_qid END;
  IF v_ny_lat IS NOT DISTINCT FROM v_lat AND v_ny_lon IS NOT DISTINCT FROM v_lon
     AND v_ny_kilde IS NOT DISTINCT FROM v_kilde AND v_ny_sik IS NOT DISTINCT FROM v_sik
     AND v_ny_qid IS NOT DISTINCT FROM v_qid THEN
    RETURN;  -- intet at ændre: intet ændringssæt
  END IF;
  -- Teksten følger det, der faktisk ændres: punkt fjernet / sat / flyttet, sikkerhed ændret, Wikidata-ID fjernet.
  PERFORM begin_change_set('kortredaktoer',
    CASE WHEN p_lat IS NULL AND v_lat IS NOT NULL THEN format('Fjernede punktet for sted %s (%s)', p_place_id, v_navn)
         WHEN p_lat IS NOT NULL AND (v_lat IS NULL OR v_lon IS NULL) THEN format('Satte punktet for sted %s (%s) på kortet (%s)', p_place_id, v_navn, p_sikkerhed)
         WHEN p_lat IS NOT NULL AND v_flyttet THEN format('Flyttede punktet for sted %s (%s) på kortet (%s)', p_place_id, v_navn, p_sikkerhed)
         WHEN p_lat IS NOT NULL AND v_ny_sik IS DISTINCT FROM v_sik THEN format('Ændrede sikkerheden for sted %s (%s) til %s', p_place_id, v_navn, p_sikkerhed)
         WHEN v_ny_lat IS NOT DISTINCT FROM v_lat AND v_ny_lon IS NOT DISTINCT FROM v_lon
              AND v_ny_sik IS NOT DISTINCT FROM v_sik AND v_ny_qid IS DISTINCT FROM v_qid
           THEN format('Fjernede Wikidata-ID for sted %s (%s)', p_place_id, v_navn)  -- kun QID ændres
         ELSE format('Rettede sted %s (%s)', p_place_id, v_navn) END
    || CASE WHEN v_ny_qid IS DISTINCT FROM v_qid
             AND NOT (v_ny_lat IS NOT DISTINCT FROM v_lat AND v_ny_lon IS NOT DISTINCT FROM v_lon
                      AND v_ny_sik IS NOT DISTINCT FROM v_sik)
         THEN '; Wikidata-ID fjernet' ELSE '' END,
    'place', p_place_id);
  PERFORM private.saet_stedkoordinat(p_place_id, v_ny_lat, v_ny_lon, v_ny_kilde, v_ny_qid, v_ny_sik, NULL);
END
$function$
;
REVOKE ALL ON FUNCTION public.red_placer_sted(bigint,double precision,double precision,text,boolean) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.red_placer_sted(bigint,double precision,double precision,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.red_saet_estate(p_estate_id bigint, p_navn text, p_slags text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_navn text := btrim(p_navn); v_slags text := nullif(btrim(p_slags), ''); v_gammelt text; v_gammel_slags text;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  IF nullif(v_navn, '') IS NULL THEN
    RAISE EXCEPTION 'ESTATE_NAVN_TOMT: et gods skal have et navn' USING ERRCODE = '22023';
  END IF;
  SELECT e.navn, e.slags INTO v_gammelt, v_gammel_slags FROM estate e WHERE e.id = p_estate_id FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ESTATE_FINDES_IKKE: gods % findes ikke', p_estate_id USING ERRCODE = 'P0002';
  END IF;
  -- Sammenlign og citér uden mellemrum i enderne: et gammelt navn med mellemrum til sidst er ingen omdøbning.
  v_gammelt := btrim(v_gammelt);
  IF EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = p_estate_id
                AND r.rolle = 'sammenlagt_i') THEN
    RAISE EXCEPTION 'ESTATE_ER_SAMMENLAGT: gods % er lagt sammen med et andet gods; ret det i stedet', p_estate_id
      USING ERRCODE = '23514';
  END IF;
  IF v_navn IS NOT DISTINCT FROM v_gammelt AND v_slags IS NOT DISTINCT FROM v_gammel_slags THEN
    RETURN;  -- intet at ændre: intet ændringssæt
  END IF;
  PERFORM begin_change_set('red_saet_estate',
    format('Rettede gods %s: »%s« (%s) → »%s« (%s)', p_estate_id, v_gammelt, coalesce(v_gammel_slags,'art ukendt'),
           v_navn, coalesce(v_slags,'art ukendt')), 'estate', p_estate_id);
  IF v_navn IS DISTINCT FROM v_gammelt AND nullif(v_gammelt, '') IS NOT NULL THEN
    UPDATE citation c SET citat_tekst = v_gammelt
      FROM relation r, assertion a
     WHERE r.objekt_type = 'estate' AND r.objekt_id = p_estate_id AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer')
       AND a.target_type = 'relation' AND a.target_id = r.id
       AND c.assertion_id = a.id AND c.citat_tekst IS NULL;
  END IF;
  UPDATE estate SET navn = v_navn, slags = v_slags WHERE id = p_estate_id;
END
$function$
;
REVOKE ALL ON FUNCTION public.red_saet_estate(bigint,text,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.red_saet_estate(bigint,text,text) TO authenticated;

-- 3. De 17 nye funktioner (uden CASCADE).
DROP FUNCTION private.historik_dato(date,date,text);
DROP FUNCTION private.historik_event_poster(bigint[]);
DROP FUNCTION private.historik_handling(bigint);
DROP FUNCTION private.historik_handling_for(bigint[]);
DROP FUNCTION private.historik_handling_regel();
DROP FUNCTION private.historik_linjer(bigint,text,bigint);
DROP FUNCTION private.historik_linjer_for(bigint[],text,bigint);
DROP FUNCTION private.historik_navn(text,bigint);
DROP FUNCTION private.historik_post_findes(text,bigint);
DROP FUNCTION private.historik_saet_for_post(text,bigint);
DROP FUNCTION private.historik_saet_json(bigint,text,bigint);
DROP FUNCTION private.historik_side_json(bigint[],text,bigint);
DROP FUNCTION private.relation_oprindelse(bigint);
DROP FUNCTION private.relationers_oprindelse(bigint[]);
DROP FUNCTION public.red_historik(text,bigint,bigint,integer);
DROP FUNCTION public.red_min_handling(uuid);
DROP FUNCTION public.red_relation_oprindelse(bigint[]);

-- 4. Slutkontrol af funktionerne, før kolonnen fjernes: basens 7 kroppe, search_path og rettigheder, og ingen af blokkens
--    19 signaturer. PUBLIC og anon må ikke kalde nogen af de 7, authenticated kun dem med 'authenticated' i listen, og
--    service_role kun begin_change_set (en standardret i prod, som blokken ikke rører; den kræves ikke).
DO $fortryd_slut$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(b.sig, ', ') INTO v_afvig FROM (VALUES
    ('private.person_purge_undtagelser()', '6af894f57100e5bb098025bbc4d7154c', 'search_path=pg_catalog, public, private', ''),
    ('public.begin_change_set(text,text,text,bigint)', 'af6740b5c13705b95bf8b5d9c60a0832', 'search_path=public', ''),
    ('public.red_placer_sted(bigint,double precision,double precision,text,boolean)', '99f1da694e9dffe3529921fe8b6cd114', 'search_path=public', 'authenticated'),
    ('public.red_publicer_udgave(bigint)', '2de336f90be9467dbc4eb4189afa389d', 'search_path=public', 'authenticated'),
    ('public.red_saet_estate(bigint,text,text)', '68941b988fa09be01c9730764b45ca2d', 'search_path=public', 'authenticated'),
    ('public.red_sammenlaeg_estate(bigint,bigint)', '114d0cc25ce15e9a20f2f7e83a4e5555', 'search_path=public', 'authenticated'),
    ('public.red_slet_relation(bigint)', '7f76f5108d7d8ebd79121ada902930e6', 'search_path=public', 'authenticated')
    ) AS b(sig, body, config, klient)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> b.body OR array_to_string(p.proconfig, ', ') IS DISTINCT FROM b.config
      OR b.klient IS DISTINCT FROM (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE "C"), '') FROM (
           SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS navn
             FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
            WHERE x.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)) r
           WHERE NOT (r.navn = 'service_role' AND b.sig = 'public.begin_change_set(text,text,text,bigint)'));
  SELECT concat_ws(', ', v_afvig, string_agg(n.sig, ', ')) INTO v_afvig FROM unnest(ARRAY[
    'private.historik_dato(date,date,text)',
    'private.historik_event_poster(bigint[])',
    'private.historik_handling(bigint)',
    'private.historik_handling_for(bigint[])',
    'private.historik_handling_regel()',
    'private.historik_linjer(bigint,text,bigint)',
    'private.historik_linjer_for(bigint[],text,bigint)',
    'private.historik_navn(text,bigint)',
    'private.historik_post_findes(text,bigint)',
    'private.historik_saet_for_post(text,bigint)',
    'private.historik_saet_json(bigint,text,bigint)',
    'private.historik_side_json(bigint[],text,bigint)',
    'private.relation_oprindelse(bigint)',
    'private.relationers_oprindelse(bigint[])',
    'public.red_historik(text,bigint,bigint,integer)',
    'public.red_min_handling(uuid)',
    'public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)',
    'public.red_relation_oprindelse(bigint[])',
    'public.red_saet_estate(bigint,text,text,text,text)'
    ]) AS n(sig) WHERE to_regprocedure(n.sig) IS NOT NULL;
  IF v_afvig <> '' THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE1_FORTRYD_SLUT: funktionerne eller deres rettigheder er ikke basens: %', v_afvig USING ERRCODE = '55000';
  END IF;
END
$fortryd_slut$;

-- 5. Indekset og kolonnen (uden CASCADE).
DROP INDEX public.ix_change_set_handling_noegle;
ALTER TABLE public.change_set DROP COLUMN handling_noegle;

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
SET LOCAL search_path TO DEFAULT;
NOTIFY pgrst, 'reload schema';
