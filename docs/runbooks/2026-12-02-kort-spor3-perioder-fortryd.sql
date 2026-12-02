-- Kortvisning spor 3: FORTRYD blokken `kort-spor3-perioder` (db-migrations.sql). Genskaber prods tilstand før blokken,
-- dvs. ved SQL-basen fd944934 (main efter 7b L0, prod efter §76): ingen trigger, ingen læser, ingen ejerperiode_*-kolonner,
-- skip_cols for relation tom, ingen CHECK på period_type, sletteinventarets undtagelser og importens projektioner som i
-- 7b L0, og red_ret_ejerforhold med sin gamle validering (regex). Afprøvet af tests/sql/test-kort-perioder-upgrade.sh
-- (trin 8).
--
-- Kørsel: ÉN transaktion, kun på projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-02-kort-spor3-perioder-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- NOTIFY pgrst bagefter: relation mister fem kolonner, som PostgREST's skemacache ellers stadig kender. (red_ret_ejerforhold
-- beholder signatur og ACL; de øvrige funktioner er private.)
-- Bagefter skal verify-enheden `kort-spor3-perioder` være RØD igen med
-- »FEJL: kort-spor3-perioder — private.laes_periode(text) eller private.relation_periode_laes() mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: triggeren trg_relation_periode skal findes. Ellers KORT_PERIODER_FORTRYD_IKKE_DEPLOYET (SQLSTATE 55000),
--      og hele transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet.
--   3. Vagt: de tre funktioner, filen erstatter (person_purge_undtagelser, creation_import_projektion,
--      red_ret_ejerforhold), skal have præcis blokkens krop (md5 af pg_proc.prosrc). Ellers har en senere ændring rørt
--      dem, og filen ville skrive fd944934's kroppe hen over den: KORT_PERIODER_FORTRYD_DRIFT (SQLSTATE 55000), intet
--      ændret. Byg i så fald fortrydelsen oven på den nye krop.
--   4. DROP TRIGGER trg_relation_periode.
--   5. skip_cols for relation tilbage til '{}' (som før blokken).
--   6. DROP CONSTRAINT relation_ejerperiode_orden, relation_ejerperiode_type_chk og relation_period_type_chk (den sidste
--      tilføjede blokken; #530's 'floruit'-værdier bliver stående).
--   7. private.creation_import_projektion() som ved fd944934 (sidste definition i db-migrations.sql, linje 54280,
--      ordret, 7b L0): uden de fem ejerperiode_*, som ellers ville nævne kolonner, der ikke findes.
--   8. DROP COLUMN de fem ejerperiode_*-kolonner (læsningen forsvinder med dem; den kan altid genberegnes fra teksten).
--   9. private.person_purge_undtagelser() som ved fd944934 (sidste definition i db-migrations.sql, linje 54858,
--      ordret, 7b L0): uden ejerperiode_type.
--  10. red_ret_ejerforhold som ved fd944934 (sidste definition i db-migrations.sql, linje 51716, ordret), med
--      REVOKE/GRANT som dér.
--  11. DROP private.relation_periode_laes() og private.laes_periode(text). Ingen CASCADE.
-- Testen viser, at kataloget efter blok + fortryd er lig basens katalog før blokken (inspect-catalog-parity.sql, ingen
-- undtagelser), at alle relationsrækker og loggen er som før blokken, og at ældre ændringssæt fra før blokken (også et
-- #530-formet sæt, der satte period_type) og et sæt skrevet, mens blokken stod, stadig fortrydes uden force. Blokken kan
-- deployes igen bagefter.
--
-- start_min/start_max/end_min/end_max/period_type røres IKKE: de er redaktionelle felter (#530's period_type = 'floruit'
-- står). Data skrevet efter blokken bliver stående: tekstrettelser af ejerforhold (periode_raw) og deres påstande. Web og
-- mobil læser ikke ejerperiode_* endnu (kortet læser periode_raw i packages/core/src/ejerraekke.ts) og skal ikke rulles
-- tilbage; læser en senere app-version kolonnerne, skal den rulles tilbage først. Den gamle validering afviser igen en
-- periode uden årstal (»-†«, »†«) og kender ikke U+2011 som bindestreg. En import (7b), der har skrevet relationer, mens
-- blokken stod, har efterbilleder uden ejerperiode_* (cache); de passer også efter fortrydelsen.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_kort_spor3_vagt$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.relation'::regclass AND tgname = 'trg_relation_periode') THEN
    RAISE EXCEPTION 'KORT_PERIODER_FORTRYD_IKKE_DEPLOYET: blokken kort-spor3-perioder er ikke i basen (trg_relation_periode mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_kort_spor3_vagt$;
DO $fortryd_kort_spor3_drift$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT x.sig, x.vores,
           (SELECT md5(p.prosrc) FROM pg_catalog.pg_proc p WHERE p.oid = pg_catalog.to_regprocedure(x.sig)) AS nu
      FROM (VALUES ('private.person_purge_undtagelser()', 'ce7453c539d3e3fb98706bfc61bf4222'),
                   ('private.creation_import_projektion()', 'ee151c3922bd4b786f806a1983678853'),
                   ('public.red_ret_ejerforhold(bigint,text,text)', 'ac31b0ac18f362eb55690b98b3861df2'))
           x(sig, vores)
  LOOP
    IF r.nu IS DISTINCT FROM r.vores THEN
      RAISE EXCEPTION 'KORT_PERIODER_FORTRYD_DRIFT: % har ikke blokkens krop (md5 %, ventede %) — intet fortrudt',
        r.sig, coalesce(r.nu, 'mangler'), r.vores USING ERRCODE = '55000';
    END IF;
  END LOOP;
END $fortryd_kort_spor3_drift$;
DROP TRIGGER trg_relation_periode ON public.relation;
UPDATE public.version_pk_registry SET skip_cols = '{}' WHERE tabel = 'relation';
ALTER TABLE public.relation DROP CONSTRAINT relation_ejerperiode_orden;
ALTER TABLE public.relation DROP CONSTRAINT relation_ejerperiode_type_chk;
ALTER TABLE public.relation DROP CONSTRAINT relation_period_type_chk;

-- fd944934: private.creation_import_projektion (sidste definition i db-migrations.sql, ordret).
CREATE OR REPLACE FUNCTION private.creation_import_projektion()
RETURNS TABLE(tabel text, kolonne text, art text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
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
    ('slaegtsnavn_karantaene', 'noteret_at', 'cache')
  ) v(tabel, kolonne, art)
$$;

ALTER TABLE public.relation
  DROP COLUMN ejerperiode_start_min,
  DROP COLUMN ejerperiode_start_max,
  DROP COLUMN ejerperiode_end_min,
  DROP COLUMN ejerperiode_end_max,
  DROP COLUMN ejerperiode_type;

-- fd944934: private.person_purge_undtagelser (sidste definition i db-migrations.sql, ordret).
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
RETURNS TABLE(tabel text, kolonne text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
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
    ('person_slaegt_membership', ARRAY['slaegt_id'], 'reference til opslag (slaegt)'),
    ('person_slaegt_membership', ARRAY['membership_kind'], 'kontrolleret værdi'),
    ('person_slaegt_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S7)'),
    ('profiles', ARRAY['id','rolle','email','navn'], 'brugerkonto, uden for scope (R15; spec §3)'),
    ('relation', ARRAY['id'], 'egen nøgle; P''s relationer findes via enderne (S14/S19)'),
    ('relation', ARRAY['rolle','erhvervelsesmaade','period_type','konfidens'], 'kontrolleret værdi'),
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
$$;

-- fd944934: red_ret_ejerforhold (sidste definition i db-migrations.sql, ordret).
CREATE OR REPLACE FUNCTION red_ret_ejerforhold(p_relation_id bigint, p_rolle text, p_periode_raw text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $ret_ejerforhold$
DECLARE v_per text := nullif(btrim(p_periode_raw), ''); v_r relation; v_est bigint; v_m text[]; v_a int; v_b int;
        v_valgt bigint; v_n int; v_c citation; v_ny bigint;
        v_roller constant text[] := ARRAY['ejer','medejer','panthaver','forpagter','lejer'];
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  SELECT * INTO v_r FROM relation r WHERE r.id = p_relation_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RELATION_FINDES_IKKE: relation % findes ikke', p_relation_id USING ERRCODE = 'P0002';
  END IF;
  IF v_r.subjekt_type IS DISTINCT FROM 'person' OR v_r.objekt_type IS DISTINCT FROM 'estate'
     OR v_r.rolle IS NULL OR NOT (v_r.rolle = ANY (v_roller))
     OR p_rolle IS NULL OR NOT (p_rolle = ANY (v_roller)) THEN
    RAISE EXCEPTION 'EJERFORHOLD_ROLLE: kun et forhold person → gods med en af rollerne ejer, medejer, panthaver, forpagter og lejer kan rettes (relation % er % → %, rolle %; ny rolle %)',
      p_relation_id, v_r.subjekt_type, v_r.objekt_type, v_r.rolle, p_rolle USING ERRCODE = '23514';
  END IF;
  v_est := v_r.objekt_id;
  -- Godsets række først, så relationen, som læses igen efter låsen.
  PERFORM 1 FROM estate e WHERE e.id = v_est FOR SHARE;
  SELECT * INTO v_r FROM relation r WHERE r.id = p_relation_id FOR UPDATE;
  IF NOT FOUND OR v_r.objekt_type IS DISTINCT FROM 'estate' OR v_r.objekt_id IS DISTINCT FROM v_est
     OR v_r.subjekt_type IS DISTINCT FROM 'person' OR v_r.rolle IS NULL OR NOT (v_r.rolle = ANY (v_roller)) THEN
    RAISE EXCEPTION 'ESTATE_FLYT_SAMTIDIG: relation % blev ændret undervejs; prøv igen', p_relation_id USING ERRCODE = '40001';
  END IF;
  IF EXISTS (SELECT 1 FROM estate e WHERE e.id = v_est AND e.slags = 'ikke_gods') THEN
    RAISE EXCEPTION 'ESTATE_IKKE_GODS: gods % er markeret »ikke et gods« og kan ikke have ejerforhold rettet', v_est
      USING ERRCODE = '23514';
  END IF;
  IF v_per IS NOT NULL THEN
    IF v_per !~ '\d{3,4}' THEN
      RAISE EXCEPTION 'EJERFORHOLD_PERIODE: perioden »%« indeholder intet årstal', v_per USING ERRCODE = '22023';
    END IF;
    v_m := regexp_match(v_per, '^(\d{4})\s*[-–—]\s*(\d{2}|\d{4})$');
    IF v_m IS NOT NULL THEN
      v_a := v_m[1]::int;
      v_b := CASE WHEN length(v_m[2]) = 2 THEN (v_a / 100) * 100 + v_m[2]::int ELSE v_m[2]::int END;
      IF v_a > v_b THEN
        RAISE EXCEPTION 'EJERFORHOLD_PERIODE: perioden »%« slutter før den starter', v_per USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;
  IF p_rolle = v_r.rolle AND v_per IS NOT DISTINCT FROM v_r.periode_raw THEN
    RAISE EXCEPTION 'EJERFORHOLD_UAENDRET: relation % har allerede rollen % og perioden »%«', p_relation_id, p_rolle, v_per
      USING ERRCODE = '22023';
  END IF;
  -- Kilden: den afklarede konklusions valgte påstand skal have præcis én citation (ellers gætter vi ikke).
  -- Konklusionen låses (FOR UPDATE), så en samtidig omvalg ikke kan slippe forbi mellem læsning og omstilling, og den valgte
  -- påstand skal høre til netop denne relation (en korrupt konklusion må ikke give en andens citation).
  SELECT k.valgt_assertion_id INTO v_valgt FROM conclusion k
   WHERE k.target_type = 'relation' AND k.target_id = p_relation_id AND k.status = 'afklaret' FOR UPDATE;
  IF v_valgt IS NULL THEN
    RAISE EXCEPTION 'EJERFORHOLD_KILDE_UKLAR: ejerforhold % har ingen afklaret konklusion med en valgt påstand', p_relation_id
      USING ERRCODE = '23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM assertion a WHERE a.id = v_valgt AND a.target_type = 'relation' AND a.target_id = p_relation_id) THEN
    RAISE EXCEPTION 'EJERFORHOLD_KILDE_UKLAR: konklusionen for ejerforhold % vælger en påstand, der ikke hører til forholdet', p_relation_id
      USING ERRCODE = '23514';
  END IF;
  SELECT count(*) INTO v_n FROM citation c WHERE c.assertion_id = v_valgt;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'EJERFORHOLD_KILDE_UKLAR: den valgte påstand for ejerforhold % har % citationer; præcis én kræves',
      p_relation_id, v_n USING ERRCODE = '23514';
  END IF;
  SELECT c.* INTO v_c FROM citation c WHERE c.assertion_id = v_valgt;

  PERFORM begin_change_set('red_ret_ejerforhold',
    format('Rettede ejerforhold %s til %s%s', p_relation_id, p_rolle, coalesce(' ' || v_per, '')), 'estate', v_est);
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst, date_raw, uforanderlig)
    VALUES ('relation', p_relation_id, p_rolle, v_per, false)
    RETURNING id INTO v_ny;
  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_ny, v_c.source_id, v_c.side, v_c.citat_tekst, v_c.kvalitet);
  UPDATE conclusion SET valgt_assertion_id = v_ny, status = 'afklaret',
         blaastemplet_af = 'Redaktør (godsoprydning fase 2)', blaastemplet_naar = current_date
   WHERE target_type = 'relation' AND target_id = p_relation_id;
  UPDATE relation SET rolle = p_rolle, periode_raw = v_per WHERE id = p_relation_id;
  RETURN v_ny;
END
$ret_ejerforhold$;
REVOKE ALL ON FUNCTION public.red_ret_ejerforhold(bigint,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_ret_ejerforhold(bigint,text,text) TO authenticated;

DROP FUNCTION private.relation_periode_laes();
DROP FUNCTION private.laes_periode(text);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
