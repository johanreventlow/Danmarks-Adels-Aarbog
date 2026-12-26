-- Tilbagerulning af blokken klassisk-import: prods gamle kroppe og tabelregler kommer tilbage, og alt nyt fjernes. Ingen data røres. Skal
-- køres i ÉN transaktion (psql -1, eller tools/klassisk-import-ddl/koer-blok.zsh fortryd-ddl).
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   KI_FORTRYD_IMPORT         en import eller en importkørsel er åben
--   KI_FORTRYD_VIELSESFORM    en relationsprofil har vielsesform klassisk
--   KI_FORTRYD_DISPOSITION    en afgørelse bruger en af de nye arter (vielse_konfidens, samme_person) eller en henvisning til en flok
--   KI_FORTRYD_SKRIVERPROFIL  en skriverprofil har et af de nye valg; de gamle regler ville afvise den
--   KI_FORTRYD_SAMME_SOM      en importkørsel har skrevet eller fået lov til at skrive en samme_som-forbindelse
-- Er en ældre årbog først importeret med blokken, er vejen frem en rettelse, aldrig en tilbagerulning.
--
-- Kroppene, reglerne og listen over nye funktioner skrives af tools/klassisk-import-ddl/synk.py; ret dem ikke her.
-- Kør ikke db-rls.sql fra en udgave med blokken bagefter: den nævner en funktion, der så ikke findes.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
LOCK TABLE private.creation_import, private.reimport_writer_profile, private.reimport_authorization, private.reimport_batch IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE private.relation_persona_profile, private.creation_import_disposition, private.reimport_event IN ACCESS EXCLUSIVE MODE;
DO $klassisk_fortryd$
BEGIN
  IF EXISTS (SELECT 1 FROM private.creation_import i WHERE private.bogtekst_import_aaben(i.id))
     OR EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'KI_FORTRYD_IMPORT: en import eller en importkørsel er åben; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.relation_persona_profile WHERE vielsesform <> 'moderne') THEN
    RAISE EXCEPTION 'KI_FORTRYD_VIELSESFORM: en relationsprofil har vielsesform klassisk; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_disposition WHERE art IN ('vielse_konfidens', 'samme_person')
               OR art = 'foraeldre_par' AND jsonb_path_exists(vaerdi, '$.**.form ? (@ == "flok")')) THEN
    RAISE EXCEPTION 'KI_FORTRYD_DISPOSITION: en afgørelse bruger de nye arter; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_writer_profile
              WHERE writer_config ?| ARRAY['doedsregel_version', 'kan_leve', 'forslag_ophav', 'uafklarede_forslag', 'mor_af_overskrift']) THEN
    RAISE EXCEPTION 'KI_FORTRYD_SKRIVERPROFIL: en skriverprofil har et af de nye valg; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_event WHERE operation = 'samme_som')
     OR EXISTS (SELECT 1 FROM private.reimport_authorization WHERE expected_counts ? 'samme_som')
     OR EXISTS (SELECT 1 FROM private.reimport_batch WHERE expected_counts ? 'samme_som') THEN
    RAISE EXCEPTION 'KI_FORTRYD_SAMME_SOM: importen har skrevet eller fået lov til at skrive samme_som; blokken kan ikke rulles tilbage' USING ERRCODE = '55000';
  END IF;
END $klassisk_fortryd$;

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
                     WHERE key <> ALL(ARRAY['citation_label_template','extractor_version','observation_extraction_method','rendition_key','rendition_kind','rendition_metadata','run_key_prefix','schema_version','text_form','helpost_observation_kind','persona_key_prefix','doedsgraense']))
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
    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
    AND jsonb_typeof(p_writer_config->'citation_label_template')='string'
    AND (length(p_writer_config->>'citation_label_template')-length(replace(p_writer_config->>'citation_label_template','{page_from}','')))/length('{page_from}')=1
    AND regexp_replace(p_writer_config->>'citation_label_template','\{page_from\}','', 'g') !~ '\{[^}]*\}'
  END;
$$;
CREATE OR REPLACE FUNCTION private.validate_reimport_authorization_payload(p_expected_counts jsonb,p_authorized_elements jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_person_creates bigint; v_source_evidence bigint; v_legacy_migrations bigint; v_clause_evidence bigint; v_interpretation_proposals bigint; v_clause_revisions bigint; v_relation_personas bigint; v_relation_person_creates bigint; v_relation_dispositions bigint; v_source_text_revisions bigint; v_publication_personas bigint; v_publication_identities bigint; v_record_personas bigint; v_structure_creates bigint; v_record_persona_creates bigint; v_header_evidences bigint; v_record_placements bigint; v_import_godkendelser bigint; v_interpretation_accepts bigint; v_person_from_personas bigint; v_identity_rules bigint; v_fact_creates bigint; v_koen_rules bigint; v_spouse_names bigint; v_spouse_creates bigint; v_family_creates bigint; v_family_marriages bigint; v_membership_creates bigint; v_import_activates bigint; v_import_hides bigint; v_import_reverses bigint; v_authorized_count bigint;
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
     OR (p_expected_counts ? 'import_reverse' AND (jsonb_typeof(p_expected_counts->'import_reverse')<>'number' OR coalesce(p_expected_counts->>'import_reverse','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(p_expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas','structure_create','record_persona_create','header_evidence','record_placement','import_godkendelse','interpretation_accept','person_from_persona','identity_rule','fact_create','koen_rule','spouse_name','spouse_create','family_create','family_marriage','membership_create','import_activate','import_hide','import_reverse')) THEN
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
  v_import_reverses:=coalesce((p_expected_counts->>'import_reverse')::bigint,0);
  SELECT count(*) INTO v_authorized_count FROM jsonb_object_keys(p_authorized_elements);
  IF v_authorized_count<>(v_person_creates+v_source_evidence+v_legacy_migrations+v_clause_evidence+v_interpretation_proposals+v_clause_revisions+v_relation_personas+v_relation_person_creates+v_relation_dispositions+v_source_text_revisions+v_publication_personas+v_publication_identities+v_record_personas+v_structure_creates+v_record_persona_creates+v_header_evidences+v_record_placements+v_import_godkendelser+v_interpretation_accepts+v_person_from_personas+v_identity_rules+v_fact_creates+v_koen_rules+v_spouse_names+v_spouse_creates+v_family_creates+v_family_marriages+v_membership_creates+v_import_activates+v_import_hides+v_import_reverses)
     OR EXISTS(SELECT 1 FROM jsonb_each(p_authorized_elements) element
                WHERE jsonb_typeof(element.value)<>'object'
                   OR (element.key !~ '^person-create:.+$' AND element.key !~ '^source-evidence:.+$' AND element.key !~ '^legacy-migration:.+$' AND element.key !~ '^clause-evidence:.+$' AND element.key !~ '^interpretation-proposal:.+$' AND element.key !~ '^clause-revision:.+$' AND element.key !~ '^relation-persona:.+$' AND element.key !~ '^relation-person-create:.+$' AND element.key !~ '^relation-disposition:.+$' AND element.key !~ '^source-text-revision:.+$' AND element.key !~ '^publication-persona:.+$' AND element.key !~ '^publication-identity:.+$' AND element.key !~ '^record-persona:.+$' AND element.key !~ '^structure-create:.+$' AND element.key !~ '^record-persona-create:.+$' AND element.key !~ '^header-evidence:.+$' AND element.key !~ '^record-placement:.+$' AND element.key !~ '^import-godkendelse:.+$' AND element.key !~ '^interpretation-accept:.+$' AND element.key !~ '^person-from-persona:.+$' AND element.key !~ '^identity-rule:.+$' AND element.key !~ '^fact-create:.+$' AND element.key !~ '^koen-rule:.+$' AND element.key !~ '^spouse-name:.+$' AND element.key !~ '^spouse-create:.+$' AND element.key !~ '^family_create:.+$' AND element.key !~ '^family_marriage:.+$' AND element.key !~ '^membership-create:.+$' AND element.key !~ '^import-activate:.+$' AND element.key !~ '^import-hide:.+$' AND element.key !~ '^import-reverse:.+$'))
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
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^import-reverse:.+$')<>v_import_reverses THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION private.write_interpretation_proposal(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE
  v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_record private.source_record%ROWTYPE; v_parent uuid; v_persona uuid;
  v_run uuid; v_run_key text; v_run_manifest jsonb; v_claim jsonb; v_cited jsonb;
  v_predicate private.interpretation_predicate%ROWTYPE; v_interpretation uuid; v_key uuid;
  v_value_hash text; v_key_material_sha text; v_receipt_value_sha text;
  v_claim_count integer:=0; v_clause_count integer; v_ordinal integer; v_hash text;
  v_observation uuid; v_confidence numeric; v_role text; v_value jsonb;
  v_interpretation_row private.interpretation%ROWTYPE;
  v_before private.clause_disposition%ROWTYPE; v_written private.clause_disposition%ROWTYPE;
  v_observations jsonb; v_result_receipt jsonb;
  v_text_id uuid; v_text_version integer; v_key_material text; v_profile private.reimport_writer_profile%ROWTYPE;
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  PERFORM private.require_reimport_writer_editor();
  PERFORM private.lock_reimport_writer(v_batch.source_id,v_batch.profile_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF NOT FOUND OR NOT v_auth.authorized_elements ? p_element_id OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF jsonb_typeof(p_payload)<>'object'
     OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(p_payload) k)
        <> ARRAY['claims','model_version','prompt_version','runner_manifest_sha256','source_record_key']
     OR p_element_id<>'interpretation-proposal:'||coalesce(p_payload->>'source_record_key','')
     OR coalesce(p_payload->>'runner_manifest_sha256','') !~ '^[0-9a-f]{64}$'
     OR nullif(btrim(coalesce(p_payload->>'model_version','')),'') IS NULL
     OR nullif(btrim(coalesce(p_payload->>'prompt_version','')),'') IS NULL
     OR jsonb_typeof(p_payload->'claims')<>'array' OR jsonb_array_length(p_payload->'claims')=0 THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID';
  END IF;
  SELECT * INTO v_record FROM private.source_record WHERE source_id=v_batch.source_id AND record_key=p_payload->>'source_record_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID'; END IF;
  -- Helposten afgøres af den fælles regel (trin 6a, spec 4.2; trin 6c-1, spec 4.4): profilens helpost-slags, ikke
  -- ankerantallet. Radlås på recorden ovenfor og på helpost-observationen her mod samtidige klausul-writes.
  SELECT * INTO v_profile FROM private.reimport_writer_profile WHERE source_id=v_batch.source_id AND profile_id=v_batch.profile_id AND profile_sha256=v_batch.profile_sha256;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID'; END IF;
  v_parent:=private.record_helpost_observation(v_record.id,private.writer_config_helpost_kind(v_profile.writer_config));
  PERFORM 1 FROM private.source_observation WHERE id=v_parent FOR UPDATE;
  -- Helpostens gældende tekstversion (trin 6a): NULL = basisteksten (nøgle v1), ellers versionsnummeret (nøgle v2).
  SELECT c.text_id INTO v_text_id FROM private.helpost_text_current(v_parent) c;
  IF v_text_id IS NOT NULL THEN
    SELECT t.version INTO v_text_version FROM private.source_observation_text t WHERE t.id=v_text_id;
  END IF;
  -- S4 (review 35): enhver tidligere forslags-event for posten i samme kilde — ikke kun i
  -- denne batch. Et nyt batch må ikke lægge nye `proposed` ved siden af de gamle.
  -- reimport_event bærer ikke source_id, og record_key er kun unik pr. kilde, derfor joinet.
  -- Trin 6a (spec §4.4 pkt. 6; Codex F2): spærren åbner kun efter en faktisk kildetekst-revision. Hver nøgle fra
  -- postens tidligere forslags-events skal stå i superseded_keys i en source_text_revision-event for posten (og være
  -- forældet nu), og en revisions-event for posten skal have skrevet helpostens gældende tekstversion. Et grundlag
  -- (decision_evidence.basis) alene åbner ikke. Recorden og helposten er låst ovenfor, som revisionen låser dem.
  IF EXISTS(SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
             WHERE e.operation='interpretation_proposal' AND b.source_id=v_batch.source_id
               AND e.source_record_key=v_record.record_key) THEN
    IF v_text_id IS NULL
       OR NOT EXISTS(SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
                      WHERE e.operation='source_text_revision' AND b.source_id=v_batch.source_id
                        AND e.source_record_key=v_record.record_key
                        AND e.payload->>'text_id'=v_text_id::text AND e.payload->>'parent_observation_id'=v_parent::text)
       OR EXISTS(SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
                  WHERE e.operation='interpretation_proposal' AND b.source_id=v_batch.source_id
                    AND e.source_record_key=v_record.record_key
                    AND (jsonb_typeof(e.payload->'result_receipt'->'claims') IS DISTINCT FROM 'array'
                         OR jsonb_array_length(e.payload->'result_receipt'->'claims')=0))
       OR EXISTS(SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
                   CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(e.payload->'result_receipt'->'claims')='array'
                                                                THEN e.payload->'result_receipt'->'claims' ELSE '[]'::jsonb END) c(claim)
                  WHERE e.operation='interpretation_proposal' AND b.source_id=v_batch.source_id
                    AND e.source_record_key=v_record.record_key
                    AND (c.claim->>'interpretation_key' IS NULL
                         OR NOT EXISTS(SELECT 1 FROM private.reimport_event r JOIN private.reimport_batch rb ON rb.id=r.batch_id
                                        WHERE r.operation='source_text_revision' AND rb.source_id=v_batch.source_id
                                          AND r.source_record_key=v_record.record_key
                                          AND jsonb_typeof(r.payload->'superseded_keys')='array'
                                          AND r.payload->'superseded_keys' ? (c.claim->>'interpretation_key'))
                         OR NOT EXISTS(SELECT 1 FROM private.interpretation_current ic
                                        WHERE ic.interpretation_key::text=c.claim->>'interpretation_key' AND ic.status='superseded'))) THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_EXISTS';
    END IF;
  END IF;
  SELECT spm.persona_id INTO v_persona
    FROM private.source_mention sm JOIN private.source_persona_mention spm ON spm.mention_id=sm.id
   WHERE sm.observation_id=v_parent AND spm.mention_role='primary';
  IF (SELECT count(*) FROM private.source_mention sm JOIN private.source_persona_mention spm ON spm.mention_id=sm.id
       WHERE sm.observation_id=v_parent AND spm.mention_role='primary')<>1 THEN v_persona:=NULL; END IF;

  v_run_key:='interpretation-proposal:'||(p_payload->>'runner_manifest_sha256');
  v_run_manifest:=jsonb_build_object('runner_manifest_sha256',p_payload->>'runner_manifest_sha256','model_version',p_payload->>'model_version','prompt_version',p_payload->>'prompt_version');
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES(v_batch.source_id,v_run_key,'interpretation-proposal-v1',p_payload->>'model_version',p_payload->>'prompt_version',p_payload->>'runner_manifest_sha256',v_run_manifest)
  ON CONFLICT(source_id,run_key) DO NOTHING;
  SELECT id INTO v_run FROM private.extraction_run WHERE source_id=v_batch.source_id AND run_key=v_run_key;
  IF NOT EXISTS(SELECT 1 FROM private.extraction_run WHERE id=v_run AND source_id=v_batch.source_id AND run_key=v_run_key
     AND schema_version='interpretation-proposal-v1' AND extractor_version=p_payload->>'model_version'
     AND profile_version=p_payload->>'prompt_version' AND input_sha256=p_payload->>'runner_manifest_sha256' AND manifest=v_run_manifest) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_EXTRACTION_RUN_DRIFT';
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.proposal_clause_account(observation_id uuid PRIMARY KEY, disposition text NOT NULL) ON COMMIT DROP;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.proposal_claim_seen(claim_id text PRIMARY KEY) ON COMMIT DROP;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.proposal_claim_receipt(claim_id text PRIMARY KEY, receipt jsonb NOT NULL) ON COMMIT DROP;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.proposal_disposition_receipt(observation_id uuid PRIMARY KEY, receipt jsonb NOT NULL) ON COMMIT DROP;
  TRUNCATE pg_temp.proposal_clause_account;
  TRUNCATE pg_temp.proposal_claim_seen;
  TRUNCATE pg_temp.proposal_claim_receipt;
  TRUNCATE pg_temp.proposal_disposition_receipt;
  FOR v_claim IN SELECT value FROM jsonb_array_elements(p_payload->'claims') LOOP
    IF jsonb_typeof(v_claim)<>'object' OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(v_claim) k)
       <> ARRAY['cited_clauses','claim_id','confidence','interpretation_kind','persona_role','predicate','value']
       OR jsonb_typeof(v_claim->'cited_clauses')<>'array' OR jsonb_array_length(v_claim->'cited_clauses')=0
       OR v_claim->>'persona_role' NOT IN ('principal','other')
       OR nullif(btrim(coalesce(v_claim->>'claim_id','')),'') IS NULL
       OR EXISTS(SELECT 1 FROM pg_temp.proposal_claim_seen WHERE claim_id=v_claim->>'claim_id') THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID';
    END IF;
    INSERT INTO pg_temp.proposal_claim_seen(claim_id) VALUES(v_claim->>'claim_id');
    v_role:=v_claim->>'persona_role';
    IF v_role='principal' AND v_persona IS NULL THEN RAISE EXCEPTION 'REIMPORT_WRITER_PRINCIPAL_WITHOUT_PERSONA'; END IF;
    SELECT * INTO v_predicate FROM private.interpretation_predicate WHERE predicate=v_claim->>'predicate' AND status='active';
    IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_PREDICATE_INACTIVE'; END IF;
    IF v_claim->>'interpretation_kind' IS DISTINCT FROM v_predicate.interpretation_kind THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_KIND_INVALID';
    END IF;
    v_value:=private.normalize_interpretation_proposal_value(v_claim->'value');
    IF (v_predicate.value_kind IN ('text','date_raw') AND (jsonb_typeof(v_value)<>'string' OR btrim(v_value#>>'{}')=''))
       OR (v_predicate.value_kind NOT IN ('text','date_raw') AND (jsonb_typeof(v_value)<>'object' OR btrim(coalesce(v_value->>'raw',''))='')) THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_VALUE_KIND_INVALID';
    END IF;
    BEGIN v_confidence:=(v_claim->>'confidence')::numeric; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'REIMPORT_WRITER_CONFIDENCE_INVALID'; END;
    IF v_confidence IS NULL OR v_confidence<0 OR v_confidence>1 THEN RAISE EXCEPTION 'REIMPORT_WRITER_CONFIDENCE_INVALID'; END IF;
    v_value_hash:=encode(extensions.digest(convert_to(v_value::text,'UTF8'),'sha256'),'hex');
    v_receipt_value_sha:=private.interpretation_proposal_canonical_json_sha256(v_value);
    IF v_text_version IS NULL THEN
      v_key_material_sha:=private.interpretation_proposal_key_material_sha256(v_batch.source_id,v_record.record_key,v_predicate.predicate,v_claim->'cited_clauses',v_value);
      v_key:=private.interpretation_proposal_key(v_batch.source_id,v_record.record_key,v_predicate.predicate,v_claim->'cited_clauses',v_value);
    ELSE
      v_key_material:=private.interpretation_proposal_key_material_v2(v_batch.source_id,v_record.record_key,v_predicate.predicate,v_claim->'cited_clauses',v_value,v_text_version);
      v_key_material_sha:=encode(extensions.digest(convert_to(v_key_material,'UTF8'),'sha256'),'hex');
      v_key:=private.deterministic_uuid(v_key_material);
    END IF;
    IF EXISTS(SELECT 1 FROM private.interpretation WHERE interpretation_key=v_key) THEN RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_EXISTS'; END IF;
    INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,
      derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id)
    VALUES(v_key,1,v_batch.source_id,CASE WHEN v_role='principal' THEN v_persona END,v_predicate.interpretation_kind,v_predicate.predicate,v_value,
      'interpretation-proposal-v1','model_inference',v_confidence,'proposed','model',p_payload->>'model_version',p_payload->>'prompt_version',v_run)
    RETURNING id INTO v_interpretation;
    v_ordinal:=0;
    FOR v_cited IN SELECT value FROM jsonb_array_elements(v_claim->'cited_clauses') LOOP
      v_ordinal:=v_ordinal+1;
      IF jsonb_typeof(v_cited)<>'object' OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(v_cited) k)<>ARRAY['ordinal','verbatim_sha256'] THEN
        RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID';
      END IF;
      -- Citater slås op i det AKTUELLE klausulsæt (omsegmentering); et afløst sæt er ukendt.
      IF NOT EXISTS(SELECT 1 FROM private.clause_observation_current WHERE parent_observation_id=v_parent AND clause_ordinal=(v_cited->>'ordinal')::integer) THEN
        IF EXISTS(SELECT 1 FROM private.clause_observation_current WHERE parent_observation_id<>v_parent
          AND clause_ordinal=(v_cited->>'ordinal')::integer
          AND encode(extensions.digest(convert_to(verbatim_text,'UTF8'),'sha256'),'hex')=v_cited->>'verbatim_sha256') THEN
          RAISE EXCEPTION 'REIMPORT_WRITER_CLAUSE_FOREIGN_POST';
        END IF;
        RAISE EXCEPTION 'REIMPORT_WRITER_CLAUSE_UNKNOWN';
      END IF;
      SELECT id,encode(extensions.digest(convert_to(verbatim_text,'UTF8'),'sha256'),'hex') INTO v_observation,v_hash
        FROM private.clause_observation_current WHERE parent_observation_id=v_parent AND clause_ordinal=(v_cited->>'ordinal')::integer;
      IF v_hash IS DISTINCT FROM v_cited->>'verbatim_sha256' THEN RAISE EXCEPTION 'REIMPORT_WRITER_CLAUSE_HASH_MISMATCH'; END IF;
      INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
      VALUES(v_interpretation,v_observation,'supporting',v_ordinal);
      INSERT INTO pg_temp.proposal_clause_account VALUES(v_observation,CASE WHEN v_role='other' THEN 'afventer_identitet' ELSE 'fortolkning_foreslaaet' END)
      ON CONFLICT(observation_id) DO UPDATE SET disposition=CASE WHEN EXCLUDED.disposition='afventer_identitet' THEN EXCLUDED.disposition ELSE pg_temp.proposal_clause_account.disposition END;
    END LOOP;
    SELECT * INTO v_interpretation_row FROM private.interpretation WHERE id=v_interpretation;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'observation_id',io.observation_id,
      'clause_ordinal',o.clause_ordinal,
      'verbatim_sha256',encode(extensions.digest(convert_to(o.verbatim_text,'UTF8'),'sha256'),'hex'),
      'evidence_role',io.evidence_role,'link_ordinal',io.ordinal,
      'row_sha256',private.interpretation_proposal_canonical_json_sha256(private.interpretation_proposal_link_receipt(io))
    ) ORDER BY io.ordinal),'[]'::jsonb)
      INTO v_observations
      FROM private.interpretation_observation io
      JOIN private.source_observation o ON o.id=io.observation_id
     WHERE io.interpretation_id=v_interpretation;
    INSERT INTO pg_temp.proposal_claim_receipt(claim_id,receipt) VALUES(
      v_claim->>'claim_id',jsonb_build_object(
        'claim_id',v_claim->>'claim_id','interpretation_id',v_interpretation,
        'interpretation_key',v_key,'version',v_interpretation_row.version,
        'value_sha256',v_receipt_value_sha,'key_material_sha256',v_key_material_sha,
        'row_sha256',private.interpretation_proposal_canonical_json_sha256(private.interpretation_proposal_interpretation_receipt(v_interpretation_row)),
        'extraction_run_id',v_run,'observations',v_observations));
    v_claim_count:=v_claim_count+1;
  END LOOP;
  -- Én version pr. klausul pr. element. `afventer_identitet` har præcedens,
  -- fordi ethvert ubundet aktørclaim betyder, at klausulen fortsat kræver identitetsarbejde.
  FOR v_observation IN SELECT observation_id FROM pg_temp.proposal_clause_account ORDER BY observation_id::text COLLATE "C" LOOP
    SELECT * INTO v_before FROM private.clause_disposition
      WHERE observation_id=v_observation ORDER BY version DESC LIMIT 1 FOR UPDATE;
    IF NOT FOUND OR v_before.decided_by_kind<>'machine'
       OR coalesce(v_before.evidence->>'manifest_sha256','') !~ '^[0-9a-f]{64}$'
       OR (v_before.evidence->>'batch_id' IS NULL AND v_before.evidence->>'extraction_run_id' IS NULL)
       OR (v_before.evidence->>'batch_id' IS NOT NULL AND v_before.evidence->>'batch_id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
       OR (v_before.evidence->>'extraction_run_id' IS NOT NULL AND v_before.evidence->>'extraction_run_id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_INTERPRETATION_PROPOSAL_INVALID';
    END IF;
    INSERT INTO private.clause_disposition(observation_id,version,disposition,decided_by_kind,evidence)
    VALUES(v_observation,v_before.version+1,
      (SELECT disposition FROM pg_temp.proposal_clause_account WHERE observation_id=v_observation),
      'machine',jsonb_build_object('batch_id',p_batch_id,'extraction_run_id',v_run,'manifest_sha256',v_batch.manifest_sha256,'element_id',p_element_id))
    RETURNING * INTO v_written;
    INSERT INTO pg_temp.proposal_disposition_receipt(observation_id,receipt) VALUES(v_observation,
      jsonb_build_object('observation_id',v_observation,
        'before',private.interpretation_proposal_disposition_receipt(v_before)||jsonb_build_object('row_sha256',private.interpretation_proposal_canonical_json_sha256(private.interpretation_proposal_disposition_receipt(v_before))),
        'written',private.interpretation_proposal_disposition_receipt(v_written)||jsonb_build_object('row_sha256',private.interpretation_proposal_canonical_json_sha256(private.interpretation_proposal_disposition_receipt(v_written)))));
  END LOOP;
  SELECT count(*) INTO v_clause_count FROM pg_temp.proposal_disposition_receipt;
  v_result_receipt:=jsonb_build_object('schema_version','interpretation-proposal-result-v1',
    'claims',coalesce((SELECT jsonb_agg(receipt ORDER BY claim_id COLLATE "C") FROM pg_temp.proposal_claim_receipt),'[]'::jsonb),
    'clause_dispositions',coalesce((SELECT jsonb_agg(receipt ORDER BY observation_id::text COLLATE "C") FROM pg_temp.proposal_disposition_receipt),'[]'::jsonb));
  -- key_version og text_version (trin 6a; Codex F6) ligger ved siden af result_receipt, så projektionen kan
  -- genberegne nøglen med samme input; receiptets nøglesæt er uændret.
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256)
  VALUES(p_batch_id,p_element_id,'interpretation_proposal',v_record.record_key,
    p_payload||jsonb_build_object('run_id',v_run,'result_receipt',v_result_receipt,
      'key_version',CASE WHEN v_text_version IS NULL THEN 1 ELSE 2 END,'text_version',v_text_version),
    private.interpretation_proposal_canonical_json_sha256(v_result_receipt));
  RETURN jsonb_build_object('interpretations_written',v_claim_count,'clauses_dispositioned',v_clause_count,
    'run_id',v_run,'result_receipt_sha256',private.interpretation_proposal_canonical_json_sha256(v_result_receipt));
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
  v_expected_legacy_migrations bigint; v_expected_clause_evidence bigint; v_expected_interpretation_proposals bigint; v_expected_clause_revisions bigint; v_expected_relation_personas bigint; v_expected_relation_person_creates bigint; v_expected_relation_dispositions bigint; v_expected_source_text_revisions bigint; v_expected_publication_personas bigint; v_expected_publication_identities bigint; v_expected_record_personas bigint; v_expected_structure_creates bigint; v_expected_record_persona_creates bigint; v_expected_header_evidences bigint; v_expected_record_placements bigint; v_expected_import_godkendelser bigint; v_expected_interpretation_accepts bigint; v_expected_person_from_personas bigint; v_expected_identity_rules bigint; v_expected_fact_creates bigint; v_expected_koen_rules bigint; v_expected_spouse_names bigint; v_expected_spouse_creates bigint; v_expected_family_creates bigint; v_expected_family_marriages bigint; v_expected_membership_creates bigint; v_expected_import_activates bigint; v_expected_import_hides bigint; v_expected_import_reverses bigint;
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
     OR (v_batch.expected_counts ? 'import_reverse' AND (jsonb_typeof(v_batch.expected_counts->'import_reverse')<>'number' OR coalesce(v_batch.expected_counts->>'import_reverse','') !~ '^[0-9]+$'))
     OR (SELECT count(*) FROM jsonb_object_keys(v_batch.expected_counts)) NOT IN (2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28)
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_batch.expected_counts) key WHERE key NOT IN ('person_creates','source_evidence','legacy_migrations','clause_evidence','interpretation_proposals','clause_revisions','relation_personas','relation_person_creates','relation_dispositions','source_text_revision','publication_personas','publication_identities','record_personas','structure_create','record_persona_create','header_evidence','record_placement','import_godkendelse','interpretation_accept','person_from_persona','identity_rule','fact_create','koen_rule','spouse_name','spouse_create','family_create','family_marriage','membership_create','import_activate','import_hide','import_reverse')) THEN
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
  v_expected_import_reverses:=coalesce((v_batch.expected_counts->>'import_reverse')::bigint,0);
  SELECT count(*) INTO v_authorized_element_count FROM jsonb_object_keys(v_authorization.authorized_elements);
  IF v_authorized_element_count<>(v_expected_person_creates+v_expected_source_evidence+v_expected_legacy_migrations+v_expected_clause_evidence+v_expected_interpretation_proposals+v_expected_clause_revisions+v_expected_relation_personas+v_expected_relation_person_creates+v_expected_relation_dispositions+v_expected_source_text_revisions+v_expected_publication_personas+v_expected_publication_identities+v_expected_record_personas+v_expected_structure_creates+v_expected_record_persona_creates+v_expected_header_evidences+v_expected_record_placements+v_expected_import_godkendelser+v_expected_interpretation_accepts+v_expected_person_from_personas+v_expected_identity_rules+v_expected_fact_creates+v_expected_koen_rules+v_expected_spouse_names+v_expected_spouse_creates+v_expected_family_creates+v_expected_family_marriages+v_expected_membership_creates+v_expected_import_activates+v_expected_import_hides+v_expected_import_reverses)
     OR EXISTS(SELECT 1 FROM jsonb_each(v_authorization.authorized_elements) item
                WHERE jsonb_typeof(item.value)<>'object'
                   OR (item.key !~ '^person-create:' AND item.key !~ '^source-evidence:' AND item.key !~ '^legacy-migration:' AND item.key !~ '^clause-evidence:' AND item.key !~ '^interpretation-proposal:' AND item.key !~ '^clause-revision:' AND item.key !~ '^relation-persona:' AND item.key !~ '^relation-person-create:' AND item.key !~ '^relation-disposition:' AND item.key !~ '^source-text-revision:' AND item.key !~ '^publication-persona:' AND item.key !~ '^publication-identity:' AND item.key !~ '^record-persona:' AND item.key !~ '^structure-create:' AND item.key !~ '^record-persona-create:' AND item.key !~ '^header-evidence:' AND item.key !~ '^record-placement:' AND item.key !~ '^import-godkendelse:' AND item.key !~ '^interpretation-accept:' AND item.key !~ '^person-from-persona:' AND item.key !~ '^identity-rule:' AND item.key !~ '^fact-create:' AND item.key !~ '^koen-rule:' AND item.key !~ '^spouse-name:' AND item.key !~ '^spouse-create:' AND item.key !~ '^family_create:' AND item.key !~ '^family_marriage:' AND item.key !~ '^membership-create:' AND item.key !~ '^import-activate:' AND item.key !~ '^import-hide:' AND item.key !~ '^import-reverse:'))
     OR EXISTS(SELECT 1 FROM jsonb_object_keys(v_authorization.authorized_elements) key
                LEFT JOIN private.reimport_event event ON event.batch_id=v_batch.id AND event.element_id=key
                WHERE event.id IS NULL)
     OR EXISTS(SELECT 1 FROM private.reimport_event event
                LEFT JOIN jsonb_object_keys(v_authorization.authorized_elements) key ON key=event.element_id
                WHERE event.batch_id=v_batch.id AND event.operation IN ('person_create','source_evidence','legacy_migration','clause_evidence','interpretation_proposal','clause_revision','relation_persona','relation_person_create','relation_disposition','source_text_revision','publication_persona','publication_identity','record_persona','structure_create','record_persona_create','header_evidence','record_placement','import_godkendelse','interpretation_accept','person_from_persona','identity_rule','fact_create','koen_rule','spouse_name','spouse_create','family_create','family_marriage','membership_create','import_activate','import_hide','import_reverse') AND key IS NULL) THEN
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
CREATE OR REPLACE FUNCTION private.validate_interpretation_promotion_items(
  p_items jsonb,p_lock boolean DEFAULT false
) RETURNS TABLE(
  item_ordinal integer,interpretation_id uuid,target_type text,target_id bigint,
  eligible boolean,rule_key text,rule_version integer,reason_code text
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  IF jsonb_typeof(p_items)<>'array' OR jsonb_array_length(p_items)=0 THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_ITEMS_INVALID';
  END IF;
  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements(p_items) AS element(item)
     WHERE jsonb_typeof(element.item)<>'object'
        OR (SELECT array_agg(key ORDER BY key)
              FROM jsonb_object_keys(element.item) AS key)
             IS DISTINCT FROM ARRAY['interpretation_id','target_id','target_type']
        OR jsonb_typeof(element.item->'interpretation_id')<>'string'
        OR coalesce(element.item->>'interpretation_id','') !~*
             '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        OR jsonb_typeof(element.item->'target_type')<>'string'
        OR element.item->>'target_type'<>'assertion'
        OR jsonb_typeof(element.item->'target_id')<>'number'
        OR coalesce(element.item->>'target_id','') !~ '^-?[0-9]+$'
        OR length(element.item->>'target_id')>19
  ) THEN
    RAISE EXCEPTION 'EVIDENCE_PROMOTION_ITEMS_INVALID';
  END IF;

  -- Låseordenen følger de eksisterende writers: current fortolkning først
  -- (red_decide_interpretation låser kun denne), derefter source_persona og
  -- identity-state (red_decide_source_persona_identitys rækkefølge), så
  -- append-only placement og til sidst kanonisk assertion/fact. De gennemsete
  -- kanoniske writers tager ingen af de private låse, så der findes ingen
  -- modsat cyklus i den relevante writerflade. Ukendte UUID'er bevares som
  -- fail-closed output.
  -- Trin 6c-2b: mål-assertionen låses FOR NO KEY UPDATE (ikke FOR SHARE). To batches med hver sin nøgle mod samme
  -- assertion skal serialiseres, ellers kan begge passere ALREADY_BOUND_OTHER og skrive hver sin binding; den anden
  -- venter her, og RETURN QUERY nedenfor ser under READ COMMITTED (nyt snapshot pr. sætning) den førstes promotion.
  -- I dag maskeres kapløbet af rule_line-låsen (FOR UPDATE), fordi hver faktatype har netop ét prædikat; det er
  -- latent, så snart to prædikater deler expected_fact_type. NO KEY UPDATE blokerer ikke FK-indsættelser (KEY SHARE).
  -- Kendt følge: tekstrevisions-writeren (write_source_text_revision) låser assertion FOR SHARE og derefter persona,
  -- identitet og rivalnøgler; mod validatorens omvendte orden kan det i et teoretisk tilfælde give deadlock. Postgres
  -- afbryder da den ene side med 40P01; intet skrives halvt.
  -- Isolationsniveau: låsen lukker kapløbet under READ COMMITTED (redaktør-/PostgREST-vejen). Under REPEATABLE READ
  -- (overførselspakkens trin 08, transfer_pack.py bind_sql, én skriver i en ceremoni) læser RETURN QUERY transaktionens
  -- gamle snapshot og kan overse en samtidig batchs binding. Det hul dækkes af læserens n_bind=1-værn
  -- (public_person_facts viser ingen binding ved flere) og af ceremoniens efterkontrol: ingen assertion må have mere
  -- end én gældende binding. Under SERIALIZABLE afbryder Postgres i stedet den ene med 40001.
  IF p_lock THEN
    PERFORM 1
      FROM private.interpretation interpretation
     WHERE interpretation.id=ANY(ARRAY(
       SELECT current_interpretation.id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY interpretation.id FOR UPDATE;
    PERFORM 1
      FROM private.interpretation_promotion_rule_line rule_line
     WHERE rule_line.predicate=ANY(ARRAY(
       SELECT current_interpretation.predicate
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY rule_line.rule_key FOR UPDATE;
    PERFORM 1
      FROM private.source_persona persona
     WHERE persona.id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY persona.id FOR UPDATE;
    PERFORM 1
      FROM private.source_persona_identity identity_state
     WHERE identity_state.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY identity_state.source_persona_id FOR UPDATE;
    PERFORM 1
      FROM private.source_persona_placement placement
     WHERE placement.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
        WHERE requested.id=ANY(ARRAY(
          SELECT (element.item->>'interpretation_id')::uuid
            FROM jsonb_array_elements(p_items) AS element(item)
        ))
     ))
     ORDER BY placement.source_persona_id,placement.record_placement_id,placement.placement_role
       FOR SHARE;
    PERFORM 1
      FROM public.assertion assertion
     WHERE assertion.id=ANY(ARRAY(
       SELECT (element.item->>'target_id')::bigint
         FROM jsonb_array_elements(p_items) AS element(item)
     ))
     ORDER BY assertion.id FOR NO KEY UPDATE;
    PERFORM 1
      FROM public.fact fact
     WHERE fact.id=ANY(ARRAY(
       SELECT assertion.target_id
         FROM public.assertion assertion
        WHERE assertion.id=ANY(ARRAY(
          SELECT (element.item->>'target_id')::bigint
            FROM jsonb_array_elements(p_items) AS element(item)
        )) AND assertion.target_type='fact'
     ))
     ORDER BY fact.id FOR SHARE;
  END IF;

  RETURN QUERY
  WITH parsed AS (
    SELECT ordinal::integer AS item_ordinal,
           (element.item->>'interpretation_id')::uuid AS interpretation_id,
           element.item->>'target_type' AS target_type,
           (element.item->>'target_id')::bigint AS target_id,
           count(*) OVER (
             PARTITION BY (element.item->>'interpretation_id')::uuid,
                          element.item->>'target_type',(element.item->>'target_id')::bigint
           ) AS duplicate_count
      FROM jsonb_array_elements(p_items) WITH ORDINALITY AS element(item,ordinal)
  ), checked AS (
    SELECT parsed.*,requested.id AS requested_id,current_interpretation.id AS current_id,
           current_interpretation.status,current_interpretation.predicate,
           current_interpretation.interpretation_kind,current_interpretation.value,
           rule.rule_key,rule.rule_version,rule.expected_fact_type,rule.value_kind,
           rule.requires_persona_identity,rule.requires_principal_placement,rule.bulk_eligible,
           identity_state.canonical_person_id,
           assertion.id AS assertion_id,assertion.vaerdi_tekst,assertion.date_raw,
           fact.id AS fact_id,fact.subjekt_type,fact.subjekt_id,fact.faktatype,
           EXISTS (
             SELECT 1 FROM private.interpretation_observation observation
              WHERE observation.interpretation_id=current_interpretation.id
           ) AS has_observation,
           EXISTS (
             SELECT 1 FROM private.source_persona_placement_current placement
              WHERE placement.source_persona_id=current_interpretation.source_persona_id
                AND placement.decision_status='accepted'
                AND placement.placement_role IN ('principal_member','co_principal')
           ) AS has_principal_placement,
           EXISTS (
             SELECT 1 FROM private.interpretation_promotion promotion
              WHERE promotion.interpretation_id=current_interpretation.id
                AND promotion.target_type=parsed.target_type
                AND promotion.target_id=parsed.target_id
           ) AS already_promoted,
           -- Trin 6c-2b: højst én gældende binding pr. påstand (læseren kræver præcis én, på tværs af kilder). En anden
           -- fortolkning er en anden interpretation_key; versioner af samme nøgle er ikke »anden«. Kilde og persona
           -- indgår ikke: en binding fra enhver kilde spærrer, og to nøgler i samme batch mod samme påstand afvises begge.
           EXISTS (
             SELECT 1 FROM private.interpretation_promotion other_promotion
               JOIN private.interpretation other_interpretation
                 ON other_interpretation.id=other_promotion.interpretation_id
              WHERE other_promotion.target_type=parsed.target_type
                AND other_promotion.target_id=parsed.target_id
                AND other_interpretation.interpretation_key<>requested.interpretation_key
                AND private.assertion_binding_current(other_promotion.id)
           ) OR EXISTS (
             -- Rivalen behøver ikke selv være gyldig: ethvert kendt element med en anden nøgle mod samme assertion
             -- spærrer. Batchen er atomisk, så det påvirker kun previewets diagnose, ikke hvad der skrives.
             SELECT 1 FROM parsed other_item
               JOIN private.interpretation other_requested ON other_requested.id=other_item.interpretation_id
              WHERE other_item.target_type=parsed.target_type
                AND other_item.target_id=parsed.target_id
                AND other_requested.interpretation_key<>requested.interpretation_key
           ) AS already_bound_other
      FROM parsed
      LEFT JOIN private.interpretation requested ON requested.id=parsed.interpretation_id
      LEFT JOIN private.interpretation_current current_interpretation
        ON current_interpretation.interpretation_key=requested.interpretation_key
      LEFT JOIN private.interpretation_promotion_rule_current rule
        ON rule.predicate=current_interpretation.predicate
       AND rule.interpretation_kind=current_interpretation.interpretation_kind
       AND rule.target_type=parsed.target_type
       AND rule.status='active'
      LEFT JOIN private.source_persona_identity identity_state
        ON identity_state.source_persona_id=current_interpretation.source_persona_id
       AND identity_state.decision_status='accepted'
      LEFT JOIN public.assertion assertion
        ON assertion.id=parsed.target_id AND assertion.target_type='fact'
      LEFT JOIN public.fact fact ON fact.id=assertion.target_id
  )
  SELECT validated.item_ordinal,validated.interpretation_id,validated.target_type,validated.target_id,
         validated.reason_code IS NULL AS eligible,validated.rule_key,validated.rule_version,
         validated.reason_code
    FROM (
      SELECT checked.*,
        CASE
          WHEN checked.requested_id IS NULL THEN 'EVIDENCE_INTERPRETATION_NOT_FOUND'
          WHEN checked.current_id IS NULL OR checked.current_id<>checked.interpretation_id
            THEN 'EVIDENCE_INTERPRETATION_NOT_CURRENT'
          WHEN checked.status<>'accepted' THEN 'EVIDENCE_INTERPRETATION_NOT_ACCEPTED'
          WHEN checked.rule_key IS NULL THEN 'EVIDENCE_PROMOTION_RULE_NOT_ACTIVE'
          WHEN NOT checked.has_observation THEN 'EVIDENCE_INTERPRETATION_OBSERVATION_REQUIRED'
          WHEN checked.requires_persona_identity AND checked.canonical_person_id IS NULL
            THEN 'EVIDENCE_PROMOTION_IDENTITY_REQUIRED'
          WHEN checked.requires_principal_placement AND NOT checked.has_principal_placement
            THEN 'EVIDENCE_PROMOTION_PRINCIPAL_PLACEMENT_REQUIRED'
          WHEN checked.assertion_id IS NULL OR checked.fact_id IS NULL THEN 'EVIDENCE_PROMOTION_TARGET_NOT_FOUND'
          WHEN checked.requires_persona_identity
             AND (checked.subjekt_type<>'person' OR checked.subjekt_id<>checked.canonical_person_id)
            THEN 'EVIDENCE_PROMOTION_IDENTITY_MISMATCH'
          WHEN checked.faktatype<>checked.expected_fact_type THEN 'EVIDENCE_PROMOTION_FACT_TYPE_MISMATCH'
          WHEN checked.value_kind='text' AND lower(btrim(normalize(checked.value #>> '{}',NFC)))
               IS DISTINCT FROM lower(btrim(normalize(checked.vaerdi_tekst,NFC)))
            THEN 'EVIDENCE_PROMOTION_VALUE_MISMATCH'
          WHEN checked.value_kind='date_raw' AND lower(btrim(normalize(checked.value #>> '{}',NFC)))
               IS DISTINCT FROM lower(btrim(normalize(checked.date_raw,NFC)))
            THEN 'EVIDENCE_PROMOTION_VALUE_MISMATCH'
          WHEN jsonb_array_length(p_items)>1 AND NOT checked.bulk_eligible
            THEN 'EVIDENCE_PROMOTION_BULK_NOT_ELIGIBLE'
          WHEN checked.duplicate_count>1 THEN 'EVIDENCE_PROMOTION_DUPLICATE_ITEM'
          WHEN checked.already_promoted THEN 'EVIDENCE_PROMOTION_ALREADY_PROMOTED'
          WHEN checked.already_bound_other THEN 'ALREADY_BOUND_OTHER'
          ELSE NULL
        END AS reason_code
      FROM checked
    ) validated
   ORDER BY validated.item_ordinal;
END $$;
CREATE OR REPLACE FUNCTION private.write_relation_persona(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE
  v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_interp private.interpretation%ROWTYPE; v_clause private.source_observation%ROWTYPE;
  v_book integer;
  v_record_key text; v_principal uuid; v_principal_n integer; v_spouse uuid; v_mention uuid; v_run uuid; v_run_key text;
  v_raw text; v_ordinal integer; v_year_ids uuid[]:='{}'; v_year_id uuid; v_pred text; v_year text; v_receipt jsonb;
  v_hash text; v_marriage boolean; v_from integer; v_to integer; v_name_from integer; v_name_to integer;
  v_key text; v_reuse uuid[]:='{}'; v_form text;
BEGIN
  -- Codex 6C-3a: kandidatopslaget nedenfor skal læse efter kildelåsen. Under REPEATABLE READ/SERIALIZABLE er snapshottet
  -- taget før låsen, så en konkurrerende batchs committede ægtefællepart kunne være usynlig og personaen genbruges to gange;
  -- kun READ COMMITTED godtages.
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'RELATION_PERSONA_ISOLATION'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  PERFORM private.require_reimport_writer_editor();
  PERFORM private.lock_reimport_writer(v_batch.source_id,v_batch.profile_id);
  -- Nye personas ændrer kandidatinputtet: delt kildelås, så de eksklusive maskin-RPC'er
  -- (kandidatkørsel, kontrolregistrering, bekræftelse) aldrig løber samtidig med writeren.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF NOT FOUND OR NOT v_auth.authorized_elements ? p_element_id
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Trin 6d-3 (spec §5.1.1): profilen er data. Formen for (profil, batchens kilde, prædikat) styrer nøglesæt,
  -- proveniens og spændregel; uden række eller uden form for prædikatet afvises elementet.
  SELECT pp.predicate_forms->>(p_payload->>'predicate') INTO v_form
    FROM private.relation_persona_profile pp
   WHERE pp.profile=p_payload->>'profile' AND pp.source_id=v_batch.source_id;
  IF v_form IS NULL OR v_form NOT IN ('v1','v2','v3') THEN
    RAISE EXCEPTION 'RELATION_PERSONA_PROFILE_INVALID';
  END IF;
  v_marriage:=p_payload->>'predicate'='relation.marriage';
  IF jsonb_typeof(p_payload)<>'object'
     OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(p_payload) k)
        <> (SELECT array_agg(k ORDER BY k COLLATE "C") FROM unnest(
             ARRAY['birth_raw','clause_observation_id','clause_set_seq','clause_set_sha256','death_raw','interpretation_key',
                   'interpretation_version','marriage_ordinal','name_from','name_to','post_offset','predicate','profile',
                   'span_from','span_to']
             || CASE WHEN v_form='v3'
                     THEN ARRAY['name_basis','sheet_line','sheet_sha256'] ELSE '{}'::text[] END) k)
     OR p_element_id<>'relation-persona:'||coalesce(p_payload->>'interpretation_key','')
     OR coalesce(p_payload->>'predicate','') NOT IN ('relation.marriage','relation.child','relation.parent')
     -- v3 (2b-ii runde 2, spec §17.7): arkets proveniens; kun ægteskaber
     OR (v_form='v3' AND (
           NOT v_marriage OR coalesce(p_payload->>'name_basis','') NOT IN ('rule','sheet')
           OR coalesce(p_payload->>'sheet_sha256','') !~ '^[0-9a-f]{64}$'
           OR jsonb_typeof(p_payload->'sheet_line')<>'number' OR (p_payload->>'sheet_line') !~ '^[1-9][0-9]*$'))
     OR coalesce(p_payload->>'clause_set_sha256','') !~ '^[0-9a-f]{64}$'
     OR EXISTS (SELECT 1 FROM unnest(ARRAY['interpretation_version','clause_set_seq','post_offset','span_from','span_to']) k
                 WHERE jsonb_typeof(p_payload->k)<>'number' OR (p_payload->>k) !~ '^[0-9]+$')
     OR (v_marriage AND EXISTS (SELECT 1 FROM unnest(ARRAY['marriage_ordinal','name_from','name_to']) k
                                 WHERE jsonb_typeof(p_payload->k)<>'number' OR (p_payload->>k) !~ '^[0-9]+$'))
     OR (NOT v_marriage AND EXISTS (SELECT 1 FROM unnest(ARRAY['marriage_ordinal','name_from','name_to','birth_raw','death_raw']) k
                                     WHERE jsonb_typeof(p_payload->k)<>'null'))
     OR EXISTS (SELECT 1 FROM unnest(ARRAY['birth_raw','death_raw']) k
                 WHERE jsonb_typeof(p_payload->k) NOT IN ('string','null')
                    OR (jsonb_typeof(p_payload->k)='string' AND p_payload->>k !~ '^[0-9]{4}$')) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_INVALID';
  END IF;
  v_from:=(p_payload->>'span_from')::integer; v_to:=(p_payload->>'span_to')::integer;

  SELECT * INTO v_interp FROM private.interpretation_current
   WHERE interpretation_key=(p_payload->>'interpretation_key')::uuid;
  IF NOT FOUND OR v_interp.source_id<>v_batch.source_id OR v_interp.version<>(p_payload->>'interpretation_version')::integer
     OR v_interp.predicate<>p_payload->>'predicate' OR v_interp.status NOT IN ('proposed','accepted') THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_DRIFT';
  END IF;
  PERFORM 1 FROM private.interpretation WHERE id=v_interp.id FOR SHARE;
  IF EXISTS (SELECT 1 FROM private.interpretation_party_current
              WHERE interpretation_key=v_interp.interpretation_key AND source_persona_id IS NOT NULL) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_EXISTS';
  END IF;

  IF (SELECT count(*) FROM private.interpretation_observation
       WHERE interpretation_id=v_interp.id AND evidence_role='supporting')<>1 THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_CLAUSE_INVALID';
  END IF;
  SELECT co.* INTO v_clause FROM private.clause_observation_current co
    JOIN private.interpretation_observation io
      ON io.observation_id=co.id AND io.interpretation_id=v_interp.id AND io.evidence_role='supporting'
   WHERE co.id=(p_payload->>'clause_observation_id')::uuid;
  IF NOT FOUND OR coalesce(v_clause.clause_set_seq,1)<>(p_payload->>'clause_set_seq')::integer
     OR private.clause_set_sha256(v_clause.parent_observation_id,coalesce(v_clause.clause_set_seq,1))
        IS DISTINCT FROM p_payload->>'clause_set_sha256' THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_CLAUSE_INVALID';
  END IF;

  v_raw:=v_interp.value->>'raw';
  IF v_form='v1' THEN
    IF v_to-v_from<>char_length(v_raw)
       OR substr(v_clause.verbatim_text,v_from+1,v_to-v_from)<>v_raw
       OR (char_length(v_clause.verbatim_text)-char_length(replace(v_clause.verbatim_text,v_raw,'')))/char_length(v_raw)<>1 THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
    END IF;
  ELSE
    -- v2/v3 (2b-ii errata §15.1, runde 2 §17.7): det eneste minimale ordnede ordvindue, i kildens tekstform (6d-3).
    IF (SELECT count(*) FROM private.relation_ordered_windows(v_clause.verbatim_text,v_raw,
                                                              private.relation_text_form(v_batch.source_id)))<>1
       OR NOT EXISTS (SELECT 1 FROM private.relation_ordered_windows(v_clause.verbatim_text,v_raw,
                                                                     private.relation_text_form(v_batch.source_id)) w
                       WHERE w.w_from=v_from AND w.w_to=v_to) THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
    END IF;
  END IF;
  IF (p_payload->>'post_offset')::integer<>v_clause.post_char_from+v_from THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
  END IF;

  -- Hovedpersonen (spec §22.1): eneste primary-mention på helposten, accepteret identitet.
  SELECT count(*),min(spm.persona_id::text)::uuid INTO v_principal_n,v_principal
    FROM private.source_mention sm
    JOIN private.source_persona_mention spm ON spm.mention_id=sm.id AND spm.mention_role='primary'
   WHERE sm.observation_id=v_clause.parent_observation_id;
  IF v_principal_n<>1 OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity
                                      WHERE source_persona_id=v_principal AND decision_status='accepted') THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_PRINCIPAL_INVALID';
  END IF;
  -- import-l1b-rester (dom #786, fund 7): under en importbatch skal hovedpersonaen være importens egen (INSERT på skrivelisten); ellers kunne et
  -- manifest over hele kilden skrive ægtefællepersonaer på en anden imports poster. Uden importbatch (den gamle vej) er der ingen række og intet krav.
  PERFORM private.kraev_egen_persona(cb.import_id,v_principal) FROM private.creation_import_batch cb WHERE cb.batch_id=p_batch_id;
  SELECT sr.record_key INTO v_record_key FROM private.source_record_anchor_current ac
    JOIN private.source_record sr ON sr.id=ac.source_record_id
   WHERE ac.occurrence_id=v_clause.occurrence_id AND ac.decision_status='accepted';

  IF v_marriage THEN
    v_name_from:=(p_payload->>'name_from')::integer; v_name_to:=(p_payload->>'name_to')::integer;
    SELECT o.marriage_ordinal INTO v_ordinal FROM private.relation_marriage_ordinals(v_clause.occurrence_id) o
     WHERE o.interpretation_key=v_interp.interpretation_key;
    IF v_ordinal IS DISTINCT FROM (p_payload->>'marriage_ordinal')::integer
       OR v_name_from<v_from OR v_name_to>v_to OR v_name_to<=v_name_from THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
    END IF;
    -- #244 (spec §5): bogens »g. N°« må ikke modsige serverens nummer (alle profiler).
    v_book:=private.relation_book_ordinal(v_raw);
    IF v_book IS NOT NULL AND v_book<>v_ordinal THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_ORDINAL_BOOK_MISMATCH';
    END IF;
  END IF;

  v_run_key:='relation-persona:'||(p_payload->>'profile')||':'||v_batch.manifest_sha256;
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (v_batch.source_id,v_run_key,'relation-persona-v1',p_payload->>'profile',p_payload->>'profile',
          v_batch.manifest_sha256,jsonb_build_object('batch_id',p_batch_id))
  ON CONFLICT (source_id,run_key) DO NOTHING;
  SELECT id INTO v_run FROM private.extraction_run
   WHERE source_id=v_batch.source_id AND run_key=v_run_key AND schema_version='relation-persona-v1'
     AND input_sha256=v_batch.manifest_sha256 AND manifest=jsonb_build_object('batch_id',p_batch_id);
  IF v_run IS NULL THEN RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_RUN_DRIFT'; END IF;

  IF v_marriage THEN
    -- Indholds-id (#151, spec 2026-10-21-trin5ab-indholds-id-design.md §3): persona og omtale får id af deres
    -- naturlige nøgle; en eksisterende række med samme id og anden nøgle fejler lukket.
    v_key:=v_record_key||'#rel-marriage-'||(p_payload->>'post_offset')||'-'||(v_to-v_from);
    -- Trin 6c-3a (spec 2026-11-07-trin6c3-a6b-resten-design.md §4.7 pkt. 1): genbrug af ægtefælle-personaen efter en
    -- kildetekst-revision. Kandidat = en persona, hvis gældende ægtefællepart ligger på en nøgle, hvis gældende version er
    -- forældet af en tekstrevision (grundlaget source_text_revision), med samme ægteskabsnummer, en ægtefælle-mention i
    -- samme forekomst med samme navn (lige efter saml_blanktegn_v1, sammenlignet her i basen) og ingen ægtefællepart på
    -- en levende nøgle (gældende status proposed/accepted). Én kandidat: parten peger på den; ingen ny persona, ingen ny
    -- mention, og kvitteringen får "reused": true. Ingen: oprettelse som før (samme indholds-id som en persona, der ikke
    -- er kandidat, giver stadig unique_violation). Flere: fejl lukket. Finalize-kontrollen er adskilt
    -- (verify_relation_persona_receipts).
    -- Kandidatopslaget serialiseres pr. kilde: lock_reimport_writer låser kun pr. (kilde, profil), og finalize ser kun egen
    -- part. Efter låsen ser opslaget (READ COMMITTED, nyt snapshot) en konkurrerende batchs committede ægtefællepart.
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-relation-persona-spouse:'||v_batch.source_id::text,0));
    SELECT coalesce(array_agg(DISTINCT pc.source_persona_id ORDER BY pc.source_persona_id),'{}') INTO v_reuse
      FROM private.interpretation_party_current pc
      JOIN private.interpretation_current ic ON ic.interpretation_key=pc.interpretation_key
     WHERE pc.party_role='spouse' AND pc.source_persona_id IS NOT NULL AND pc.marriage_ordinal=v_ordinal
       AND ic.source_id=v_batch.source_id AND ic.status='superseded'
       AND ic.decision_evidence->>'basis'='source_text_revision'
       AND EXISTS (SELECT 1 FROM private.source_persona_mention spm
                     JOIN private.source_mention sm ON sm.id=spm.mention_id
                     JOIN private.source_observation o ON o.id=sm.observation_id
                    WHERE spm.persona_id=pc.source_persona_id AND spm.mention_role='spouse'
                      AND o.occurrence_id=v_clause.occurrence_id
                      -- 6d-3: på en raw-kilde sammenlignes den foldede form (begge sider), så en fjernet orddeling genbruger.
                      AND private.saml_blanktegn_v1(private.relation_name_compare_text(v_batch.source_id,sm.verbatim_text))
                          =private.saml_blanktegn_v1(private.relation_name_compare_text(v_batch.source_id,
                             substr(v_clause.verbatim_text,v_name_from+1,v_name_to-v_name_from))))
       AND NOT EXISTS (SELECT 1 FROM private.interpretation_party_current lp
                         JOIN private.interpretation_current lc ON lc.interpretation_key=lp.interpretation_key
                        WHERE lp.party_role='spouse' AND lp.source_persona_id=pc.source_persona_id
                          AND lc.status IN ('proposed','accepted'));
    IF cardinality(v_reuse)>1 THEN
      RAISE EXCEPTION 'RELATION_PERSONA_REUSE_AMBIGUOUS: % kandidater',cardinality(v_reuse);
    END IF;
    IF cardinality(v_reuse)=1 THEN
      v_spouse:=v_reuse[1];
    ELSE
      v_spouse:=private.content_uuid('source-persona',jsonb_build_object('source_id',v_batch.source_id,'persona_key',v_key));
      BEGIN
        INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) VALUES (v_spouse,v_batch.source_id,v_key,v_run);
      EXCEPTION WHEN unique_violation THEN
        IF EXISTS (SELECT 1 FROM private.source_persona WHERE id=v_spouse
                    AND (source_id,persona_key) IS DISTINCT FROM (v_batch.source_id,v_key)) THEN
          RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: source-persona';
        END IF;
        RAISE;
      END;
      v_mention:=private.content_uuid('source-mention',jsonb_build_object('persona_id',v_spouse,'mention_role','spouse','ordinal',1));
      BEGIN
        INSERT INTO private.source_mention(id,observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
          VALUES (v_mention,v_clause.id,'person',v_name_from,v_name_to,
                  substr(v_clause.verbatim_text,v_name_from+1,v_name_to-v_name_from),v_run);
      EXCEPTION WHEN unique_violation THEN
        IF EXISTS (SELECT 1 FROM private.source_mention WHERE id=v_mention)
           AND NOT EXISTS (SELECT 1 FROM private.source_persona_mention WHERE mention_id=v_mention AND persona_id=v_spouse
                            AND mention_role='spouse' AND ordinal=1) THEN
          RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: source-mention';
        END IF;
        RAISE;
      END;
      INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
        VALUES (v_spouse,v_mention,'spouse',1);
    END IF;
    -- Årfortolkninger skrives som ellers, også på en genbrugt persona (ny nøgle, ny kørsel).
    FOREACH v_pred IN ARRAY ARRAY['person.birth','person.death'] LOOP
      v_year:=p_payload->>(CASE v_pred WHEN 'person.birth' THEN 'birth_raw' ELSE 'death_raw' END);
      CONTINUE WHEN v_year IS NULL;
      -- Året skal stå i ægtefællens eget segment (efter navnet, inden for spændet).
      IF strpos(substr(v_clause.verbatim_text,v_name_to+1,v_to-v_name_to),v_year)=0 THEN
        RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_YEAR_INVALID';
      END IF;
      v_year_id:=gen_random_uuid();
      INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,
        predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
      VALUES (v_year_id,private.deterministic_uuid(jsonb_build_object('kind','relation-persona-year',
                'interpretation_key',v_interp.interpretation_key,'predicate',v_pred)::text),
              1,v_batch.source_id,v_spouse,'property',v_pred,to_jsonb(v_year),'relation-persona-v1',
              'deterministic',1,'proposed','relation-persona-v1',v_run);
      INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
        VALUES (v_year_id,v_clause.id,'supporting',1);
      v_year_ids:=v_year_ids||v_year_id;
    END LOOP;
  END IF;

  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
  VALUES (v_interp.interpretation_key,'principal',
          (SELECT coalesce(max(version),0)+1 FROM private.interpretation_party
            WHERE interpretation_key=v_interp.interpretation_key AND party_role='principal'),
          v_principal,(p_payload->>'post_offset')::integer,'relation_persona',p_batch_id);
  IF v_marriage THEN
    INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,marriage_ordinal,
      post_offset,origin,origin_ref)
    VALUES (v_interp.interpretation_key,'spouse',
            (SELECT coalesce(max(version),0)+1 FROM private.interpretation_party
              WHERE interpretation_key=v_interp.interpretation_key AND party_role='spouse'),
            v_spouse,v_ordinal,(p_payload->>'post_offset')::integer,'relation_persona',p_batch_id);
  END IF;

  v_receipt:=jsonb_build_object('schema','relation-persona-receipt-v1',
    'principal_source_persona_id',v_principal,'spouse_source_persona_id',v_spouse,'mention_id',v_mention,
    'year_interpretation_ids',coalesce((SELECT jsonb_agg(y::text ORDER BY y::text COLLATE "C") FROM unnest(v_year_ids) y),'[]'::jsonb),
    'party_keys',(SELECT jsonb_agg(jsonb_build_array(pc.interpretation_key::text,pc.party_role,pc.version)
                                   ORDER BY pc.party_role COLLATE "C")
                    FROM private.interpretation_party_current pc WHERE pc.interpretation_key=v_interp.interpretation_key));
  -- 6c-3a: kun en genbrugskvittering bærer nøglen (mention_id er NULL); øvrige kvitteringer er uændrede.
  IF cardinality(v_reuse)=1 THEN v_receipt:=v_receipt||jsonb_build_object('reused',true); END IF;
  v_hash:=private.reimport_canonical_json_sha256(v_receipt);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'relation_persona',v_record_key,
          p_payload||jsonb_build_object('result_receipt',v_receipt),v_hash);
  RETURN jsonb_build_object('result_receipt_sha256',v_hash,'spouse_source_persona_id',v_spouse);
END $$;
CREATE OR REPLACE FUNCTION private.person_purge_inventar()
RETURNS TABLE(sted text, tabel text, kolonner text[], handling text, fase text, grund text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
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
    -- 16b (B54): en disposition er en afgørelse, ikke persondata; sletningen nulstiller dens person_id og bevarer rækken som audit.
    ('L1b-disposition', 'private.creation_import_disposition', ARRAY['person_id'], 'nulstil', '10', 'egen'),
    -- 16b (B55): en forberedt køpost (en ventende skrivning) og importens egne familier blokerer stadig; en skrevet eller fjernet række er
    -- historik, og sletningen nulstiller dens person_id.
    ('L1b-udskudt', 'private.creation_import_udskudt', ARRAY['person_id','family_id'], 'blokér', '0', NULL),
    ('L1b-udskudt', 'private.creation_import_udskudt', ARRAY['person_id'], 'nulstil', '10', 'egen'),
    -- 16b: kopierne af rækker, en importfortrydelse slettede, hører til personen og slettes med den (rækken bevares for andre personer).
    ('L1b-fortrydelse', 'private.creation_import_fortrydelse_raekke', ARRAY['person_ids','raekke'], 'slet', '10', 'egen'),
    -- 16b (B55a, foreløbig): importens egen promotion (INSERT på en imports skriveliste) på en bevaret familie, hvor P's persona er en gældende
    -- part, men ikke principal; S39f viger, og promotionen slettes med P.
    ('L1b-prom-import-naer', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    -- 16b (B55b, foreløbig): importens egen promotion på en familie, der slettes (Fam_del); S39b viger, og promotionen slettes med familien.
    ('L1b-prom-import-fam', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    -- 16a (B48): slettetilladelsens pk er rækkenøglen på en række i en lukket evidensliste (uuid-nøgler, intet person-id); rækken
    -- findes kun inde i den transaktion, der sletter, og slettes igen i den.
    ('L1b-slettetilladelse', 'private.creation_import_slettetilladelse', ARRAY['pk'], 'ingen', NULL, NULL),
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
    ('private.relation_persona_profile', ARRAY['predicate_forms','profile','text_form'], 'bliver', 'skriverens profiler; konfiguration fra en migration'),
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
    ('private.identity_mutation_generation', 'aldrig', 'singleton, som samme_som-mutationer opdaterer; holder kun, så længe en import ikke skriver samme_som/ikke_samme_som'),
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
CREATE OR REPLACE FUNCTION private.creation_import_capture()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_guc text:=current_setting('app.creation_import_batch',true); v_batch uuid; v_tabel text; v_klasse text;
  v_old jsonb; v_new jsonb; v_pk jsonb; v_kolonner text[]; v_foer jsonb; v_efter jsonb; v_vaerdier text[];
BEGIN
  IF v_guc IS NULL OR v_guc='' THEN RETURN NULL; END IF;
  IF v_guc !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
  END IF;
  v_batch:=v_guc::uuid;
  IF NOT EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
                  WHERE c.batch_id=v_batch AND b.status='open' AND c.begin_xid=pg_current_xact_id()) THEN
    RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
  END IF;
  v_tabel:=CASE WHEN TG_TABLE_SCHEMA='public' THEN TG_TABLE_NAME::text ELSE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME END;
  SELECT k.klasse INTO v_klasse FROM private.creation_import_tabelklasse() k WHERE k.tabel=v_tabel;
  IF v_klasse IS NULL THEN RAISE EXCEPTION 'IMPORT_TABEL_UKLASSIFICERET' USING DETAIL=v_tabel; END IF;
  IF v_klasse='aldrig' THEN RAISE EXCEPTION 'IMPORT_TABEL_FORBUDT' USING DETAIL=v_tabel; END IF;
  IF TG_OP='INSERT' THEN
    v_new:=to_jsonb(NEW);
  ELSIF TG_OP='DELETE' THEN
    v_old:=to_jsonb(OLD);
  ELSE
    v_old:=to_jsonb(OLD); v_new:=to_jsonb(NEW);
    IF v_klasse='skelet' THEN
      SELECT array_agg(p.kolonne) INTO v_vaerdier FROM private.creation_import_projektion() p
       WHERE p.tabel=v_tabel AND p.art='egen';
    END IF;
    SELECT array_agg(n.key ORDER BY n.key COLLATE "C"),
           jsonb_object_agg(n.key,v_old->n.key) FILTER (WHERE n.key=ANY(v_vaerdier)),
           jsonb_object_agg(n.key,n.value) FILTER (WHERE n.key=ANY(v_vaerdier))
      INTO v_kolonner, v_foer, v_efter
      FROM jsonb_each(v_new) n WHERE n.value IS DISTINCT FROM v_old->n.key;
    IF v_kolonner IS NULL THEN RETURN NULL; END IF;
  END IF;
  v_pk:=private.creation_import_pk(v_tabel,coalesce(v_new,v_old));
  IF v_pk IS NULL THEN RAISE EXCEPTION 'IMPORT_TABEL_PK_MANGLER' USING DETAIL=v_tabel; END IF;
  PERFORM private.creation_import_log(v_batch,v_tabel,v_pk,TG_OP,
    CASE WHEN TG_OP='UPDATE' THEN 'projektion' ELSE v_klasse END,v_kolonner,v_foer,v_efter);
  RETURN NULL;
END $$;
CREATE OR REPLACE FUNCTION private.import_godkendelse_tillaeg(p_batch_id uuid,p_element_id text,p_payload jsonb,p_import_id uuid,p_actor uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_d jsonb; v_vaerdi jsonb;
  v_persona private.source_persona%ROWTYPE; v_person_id bigint; v_payload_sha text; v_findes integer; v_ens integer; v_antal integer;
  v_status text:='tillaeg_oprettet'; v_receipt jsonb; v_event record; v_koersel text;
  v_op_persona private.source_persona%ROWTYPE; v_op private.creation_import_disposition%ROWTYPE; v_aut_import text;
  v_vielse private.interpretation_current%ROWTYPE; v_noegle text; v_personaer uuid[]:='{}'; v_tjek record;
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  -- Formen er lukket: præcis fire nøgler, tre sha-værdier og mindst én disposition.
  IF NOT p_payload ?& ARRAY['tillaeg_til','s3_pakke_sha256','afgoerelse_sha256','dispositioner']
     OR p_payload-ARRAY['tillaeg_til','s3_pakke_sha256','afgoerelse_sha256','dispositioner']<>'{}'::jsonb
     OR jsonb_typeof(p_payload->'tillaeg_til') IS DISTINCT FROM 'string' OR coalesce(p_payload->>'tillaeg_til','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'s3_pakke_sha256') IS DISTINCT FROM 'string' OR coalesce(p_payload->>'s3_pakke_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'afgoerelse_sha256') IS DISTINCT FROM 'string' OR coalesce(p_payload->>'afgoerelse_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'dispositioner') IS DISTINCT FROM 'array'
     OR (CASE WHEN jsonb_typeof(p_payload->'dispositioner')='array' THEN jsonb_array_length(p_payload->'dispositioner')<1 ELSE true END) THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d GROUP BY d->>'art',d->>'noegle' HAVING count(*)>1) THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
  END IF;
  -- Bundet til kørslens godkendelse: samme pakke og tillaeg_til = basens afgørelse. Autorisationen skal høre til netop denne kørsel, så et
  -- uforbrugt tillæg fra en tidligere kørsel ikke kan anvendes i den næste.
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=p_import_id AND koersel=v_import.koersel;
  IF NOT FOUND OR v_godkendelse.s3_pakke_sha256 IS DISTINCT FROM p_payload->>'s3_pakke_sha256'
     OR v_godkendelse.afgoerelse_sha256 IS DISTINCT FROM p_payload->>'tillaeg_til' THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_GRUNDLAG';
  END IF;
  -- Autorisationens metadata skal nævne både kørslen og importen (import_id): begin_import_kerne tjekker kun import_id, når nøglen findes.
  SELECT a.import_metadata->>'koersel',a.import_metadata->>'import_id' INTO v_koersel,v_aut_import
    FROM private.reimport_batch b JOIN private.reimport_authorization a ON a.id=b.authorization_id
   WHERE b.id=p_batch_id;
  IF v_koersel IS DISTINCT FROM v_import.koersel::text OR v_aut_import IS DISTINCT FROM p_import_id::text THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_KOERSEL';
  END IF;
  v_payload_sha:=encode(sha256(convert_to(p_payload::text,'UTF8')),'hex');
  -- Elementernes form og art, før genbrugsvejen: også en genkørsel med uændrede rækker skal have lukket form (kun identitet, doedsgrundlag og aegteskab).
  FOR v_d IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
    IF jsonb_typeof(v_d) IS DISTINCT FROM 'object' OR v_d-ARRAY['art','noegle','vaerdi','person_id']<>'{}'::jsonb
       OR jsonb_typeof(v_d->'noegle') IS DISTINCT FROM 'string' OR jsonb_typeof(v_d->'vaerdi') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
    END IF;
    IF coalesce(v_d->>'art','') NOT IN ('identitet','doedsgrundlag','aegteskab') THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_ART'; END IF;
    -- aegteskab: præcis én vielse (nøglen fra import_vielse_noegle, aldrig klausul:), præcis to værdier (delmængde af hovedgodkendelsens form), intet person_id.
    IF v_d->>'art'='aegteskab' AND (v_d ? 'person_id' OR v_d->>'noegle' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}$'
         OR v_d->'vaerdi' NOT IN ('{"valg":"familie"}'::jsonb,'{"valg":"disposition","grund":"ikke_oprettet"}'::jsonb)) THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
    END IF;
  END LOOP;
  -- Genkørsel eller drift, før persona- og værdikontrollerne (formen er tjekket ovenfor): ingen af rækkerne står der (skrivevejen), alle står der uændret (genbrug), eller det er drift.
  SELECT count(x.id),count(x.id) FILTER (WHERE x.vaerdi=d->'vaerdi' AND x.person_id::text IS NOT DISTINCT FROM d->>'person_id'
                                            AND x.pakke_sha256=v_godkendelse.s3_pakke_sha256),count(*)
    INTO v_findes,v_ens,v_antal
    FROM jsonb_array_elements(p_payload->'dispositioner') d
    LEFT JOIN private.creation_import_disposition x ON x.import_id=p_import_id AND x.koersel=v_import.koersel
                                                  AND x.art=d->>'art' AND x.noegle=d->>'noegle';
  IF v_findes>0 THEN
    IF v_ens<>v_antal THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT'; END IF;
    v_status:='tillaeg_genbruger';
  ELSE
    FOR v_d IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
      v_noegle:=v_d->>'noegle';
      IF v_d->>'art'='aegteskab' THEN
        -- Vielsen: et gældende ægteskab i importens kilde, skrevet af importen selv, i en post på importens skriveliste, uden køpost og med præcis én
        -- ægtefælle. Rækken gælder ægtefællens persona, som derefter kontrolleres som for de to andre arter (egen, uden hovedpost, ubundet).
        SELECT ic.* INTO v_vielse FROM private.interpretation_current ic
         WHERE ic.interpretation_key=split_part(v_noegle,'#',1)::uuid AND ic.source_id=v_import.source_id AND ic.predicate='relation.marriage'
           AND ic.status IN ('proposed','accepted') AND private.import_vielse_noegle(ic.id)=v_noegle;
        IF NOT FOUND
           OR NOT EXISTS (SELECT 1 FROM private.interpretation i JOIN private.creation_import_write w ON w.import_id=p_import_id
                            AND w.tabel='private.interpretation' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',i.id)
                           WHERE i.interpretation_key=v_vielse.interpretation_key)
           OR NOT EXISTS (SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
                            JOIN private.source_record_anchor_current ac ON ac.occurrence_id=o.occurrence_id AND ac.decision_status='accepted'
                            JOIN private.creation_import_write w ON w.import_id=p_import_id AND w.tabel='private.source_record' AND w.op='INSERT'
                                                                AND w.pk=jsonb_build_object('id',ac.source_record_id)
                           WHERE io.interpretation_id=v_vielse.id AND io.evidence_role='supporting' AND io.ordinal=1)
           OR EXISTS (SELECT 1 FROM private.creation_import_udskudt u JOIN private.interpretation iu ON iu.id=u.interpretation_id
                       WHERE u.import_id=p_import_id AND u.status<>'fjernet' AND iu.interpretation_key=v_vielse.interpretation_key)
           OR (SELECT count(*) FROM private.interpretation_party_current sp
                WHERE sp.interpretation_key=v_vielse.interpretation_key AND sp.party_role='spouse')<>1 THEN
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_VIELSE';
        END IF;
        SELECT p.persona_key INTO v_noegle FROM private.interpretation_party_current sp JOIN private.source_persona p ON p.id=sp.source_persona_id
         WHERE sp.interpretation_key=v_vielse.interpretation_key AND sp.party_role='spouse';
        -- Er vielsen hovedpostens eneste, afgør valget børnenes familie (family_barn_ordinal): har importen allerede skrevet familien uden vielse for netop denne
        -- hovedpost (family_create med ordinal 0, ikke fjernet igen), kommer »ja« for sent. En anden hovedpost om samme menneske tæller ikke.
        IF v_d->'vaerdi'->>'valg'='familie' AND (SELECT count(*) FROM private.interpretation_party_current pr
               JOIN private.interpretation_party_current an ON an.source_persona_id=pr.source_persona_id AND an.party_role='principal'
               JOIN private.interpretation_current ia ON ia.interpretation_key=an.interpretation_key AND ia.predicate='relation.marriage' AND ia.status<>'rejected'
              WHERE pr.interpretation_key=v_vielse.interpretation_key AND pr.party_role='principal')=1 AND EXISTS (
             SELECT 1 FROM private.interpretation_party_current pr JOIN private.source_persona hp ON hp.id=pr.source_persona_id
               JOIN private.reimport_event e ON e.operation='family_create' AND e.payload->>'foraelder_persona_key'=hp.persona_key AND e.payload->'ordinal'='0'::jsonb
               JOIN private.creation_import_batch cb ON cb.batch_id=e.batch_id AND cb.import_id=p_import_id
               JOIN private.creation_import_write w ON w.import_id=p_import_id AND w.tabel='family' AND w.op='INSERT' AND w.element_id=e.element_id
                AND NOT EXISTS (SELECT 1 FROM private.creation_import_write x WHERE x.import_id=w.import_id AND x.tabel='family' AND x.pk=w.pk AND x.op='DELETE' AND x.id>w.id)
              WHERE pr.interpretation_key=v_vielse.interpretation_key AND pr.party_role='principal') THEN
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET';
        END IF;
      END IF;
      -- Personaen: i importens kilde, importens egen, en ægtefælle (spouse-mention nr. 1, ingen primary) i et gældende ægteskabsforslag
      -- (som spouse_create) og endnu uden identitet. En hovedpersona kan ikke få en række ad denne vej.
      SELECT * INTO v_persona FROM private.source_persona WHERE source_id=v_import.source_id AND persona_key=v_noegle FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_PERSONA'; END IF;
      PERFORM private.kraev_egen_persona(p_import_id,v_persona.id);
      IF NOT EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id=v_persona.id AND pm.mention_role='spouse' AND pm.ordinal=1)
         OR EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id=v_persona.id AND pm.mention_role='primary')
         OR NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp JOIN private.interpretation_current ic
                          ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted')
                         WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse') THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_PERSONA';
      END IF;
      IF EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_persona.id)
         OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_persona.id) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_PERSONA_BUNDET';
      END IF;
      IF v_d->>'art'<>'doedsgrundlag' THEN v_personaer:=v_personaer||v_persona.id; END IF;
      v_vaerdi:=v_d->'vaerdi'; v_person_id:=NULL;
      IF v_d->>'art'='identitet' THEN
        IF v_vaerdi='{"grundlag":"ny_person"}'::jsonb AND NOT v_d ? 'person_id' THEN
          NULL;
        ELSIF v_vaerdi='{"grundlag":"kort_samme"}'::jsonb AND jsonb_typeof(v_d->'person_id')='number'
              AND coalesce(v_d->>'person_id','') ~ '^-?[0-9]{1,19}$'
              AND (v_d->>'person_id')::numeric BETWEEN -9223372036854775808 AND 9223372036854775807 THEN
          v_person_id:=(v_d->>'person_id')::bigint;
          -- Stabilisér den offentlige person mod samtidig purge; importens egen person er ikke en kort_samme-person (som i identity_rule).
          PERFORM 1 FROM public.person WHERE id=v_person_id FOR SHARE;
          IF NOT FOUND OR NOT public.person_offentlig(v_person_id)
             OR EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=p_import_id AND w.tabel='person' AND w.op='INSERT'
                         AND w.pk=jsonb_build_object('id',v_person_id)) THEN
            RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
          END IF;
        ELSIF v_vaerdi->>'grundlag'='klynge' AND NOT v_d ? 'person_id' AND v_vaerdi ?& ARRAY['klynge','oprettelsespost']
              AND v_vaerdi-ARRAY['grundlag','klynge','oprettelsespost']='{}'::jsonb
              AND jsonb_typeof(v_vaerdi->'klynge')='string' AND coalesce(v_vaerdi->>'klynge','') ~ '^[0-9a-f]{64}$'
              AND jsonb_typeof(v_vaerdi->'oprettelsespost')='string' AND btrim(v_vaerdi->>'oprettelsespost')<>''
              AND v_vaerdi->>'oprettelsespost' IS DISTINCT FROM v_d->>'noegle' THEN
          -- K2/F1b: klyngen for en ægtefælle med egen hovedpost. Oprettelsesposten er en hovedpost (primary-mention) i importens egen skriveliste,
          -- står i kørslen som ny_person eller som klynge på sig selv med samme sha, og dens accepterede identitet er importens egen person.
          SELECT * INTO v_op_persona FROM private.source_persona WHERE source_id=v_import.source_id AND persona_key=v_vaerdi->>'oprettelsespost' FOR SHARE;
          IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG'; END IF;
          PERFORM private.kraev_egen_persona(p_import_id,v_op_persona.id);
          SELECT * INTO v_op FROM private.creation_import_disposition WHERE import_id=p_import_id AND koersel=v_import.koersel AND art='identitet'
             AND noegle=v_op_persona.persona_key AND pakke_sha256=v_godkendelse.s3_pakke_sha256;
          IF NOT FOUND OR v_op.person_id IS NOT NULL
             OR NOT EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id=v_op_persona.id AND pm.mention_role='primary')
             OR ((v_op.vaerdi='{"grundlag":"ny_person"}'::jsonb
                  OR (v_op.vaerdi->>'grundlag'='klynge' AND v_op.vaerdi->>'klynge' IS NOT DISTINCT FROM v_vaerdi->>'klynge'
                      AND v_op.vaerdi->>'oprettelsespost' IS NOT DISTINCT FROM v_op.noegle))) IS NOT TRUE
             OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity oi JOIN private.creation_import_write w
                              ON w.import_id=p_import_id AND w.tabel='person' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',oi.canonical_person_id)
                             WHERE oi.source_persona_id=v_op_persona.id AND oi.decision_status='accepted'
                               -- Samme oprindelsesbevis som check_import_regel: S5 oprettede netop denne person til netop oprettelsesposten.
                               AND EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb
                                             ON cb.batch_id=e.batch_id AND cb.import_id=p_import_id
                                            WHERE e.operation='person_from_persona' AND e.canonical_person_id=oi.canonical_person_id
                                              AND e.payload->>'source_persona_id'=v_op_persona.id::text)) THEN
            RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
          END IF;
        ELSE
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
        END IF;
      ELSIF v_d->>'art'='doedsgrundlag' AND (v_d ? 'person_id' OR v_vaerdi-ARRAY['valg','grundlag_sha256']<>'{}'::jsonb
            OR NOT v_vaerdi ?& ARRAY['valg','grundlag_sha256'] OR v_vaerdi->'valg' IS DISTINCT FROM '"afdoed"'::jsonb
            OR jsonb_typeof(v_vaerdi->'grundlag_sha256') IS DISTINCT FROM 'string' OR coalesce(v_vaerdi->>'grundlag_sha256','') !~ '^[0-9a-f]{64}$') THEN
        -- Serveren genberegner ikke grundlaget her; spouse_create gør det og afviser et forældet kort (SPOUSE_CREATE_KORT_FORAELDET).
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
      END IF;
      INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
      VALUES (p_import_id,v_import.koersel,v_d->>'art',v_d->>'noegle',v_vaerdi,v_person_id,v_godkendelse.s3_pakke_sha256,p_actor);
    END LOOP;
    -- Sammenhængen pr. ægtefælle, målt på kørslens samlede rækker (hovedgodkendelsen, tidligere tillæg og dette), når alle er skrevet: »nej« til en vielse
    -- kan ikke stå sammen med en identitetsrække eller et »ja« til en anden vielse, og et »ja« kræver en identitetsrække. Fejlen ruller hele tillægget tilbage.
    FOR v_tjek IN
      SELECT coalesce(v.nej,false) AS nej,coalesce(v.ja,false) AS ja,EXISTS (SELECT 1 FROM private.creation_import_disposition d
               WHERE d.import_id=p_import_id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=p.persona_key) AS identitet
        FROM private.source_persona p CROSS JOIN LATERAL (
          SELECT bool_or(d.vaerdi->>'valg'='disposition') AS nej,bool_or(d.vaerdi->>'valg'='familie') AS ja
            FROM private.interpretation_party_current sp
            JOIN private.interpretation_current ic ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status<>'rejected'
            JOIN private.creation_import_disposition d ON d.import_id=p_import_id AND d.koersel=v_import.koersel AND d.art='aegteskab'
                                                      AND d.noegle=private.import_vielse_noegle(ic.id)
           WHERE sp.source_persona_id=p.id AND sp.party_role='spouse') v
       WHERE p.id=ANY(v_personaer) LOOP
      IF v_tjek.nej AND (v_tjek.ja OR v_tjek.identitet) THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER'; END IF;
      IF v_tjek.ja AND NOT v_tjek.identitet THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_UDEN_IDENTITET'; END IF;
    END LOOP;
  END IF;

  v_receipt:=jsonb_build_object('status',v_status,'import_id',p_import_id,'koersel',v_import.koersel,
    's3_pakke_sha256',p_payload->>'s3_pakke_sha256','afgoerelse_sha256',p_payload->>'afgoerelse_sha256','antal',v_antal);
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'import_godkendelse' OR v_event.payload->>'authorized_payload_sha256' IS DISTINCT FROM v_payload_sha THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT';
    END IF;
    -- Replay af samme element i samme batch: den gemte kvittering (hændelsens after_sha256), ikke den genberegnede status.
    RETURN v_event.payload->'result_receipt';
  END IF;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'import_godkendelse',
    jsonb_build_object('authorized_payload_sha256',v_payload_sha,'result_receipt',v_receipt),
    private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_import_godkendelse(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_actor uuid; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE;
  v_s3 jsonb; v_manifest jsonb; v_disposition jsonb; v_batch_ids uuid[]:='{}'; v_krav uuid[];
  v_text text; v_batch_id uuid; v_text_sha text; v_payload_sha text; v_person_id bigint; v_receipt jsonb;
  v_status text:='oprettet'; v_existing_event record;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Begin holder importrækken låst indtil finalize. Kræv den samme transaktion og aktiv fangst.
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_ISOLATION';
  END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^import-godkendelse:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- import-l1b-rester (d): tillægsgodkendelsen (nøglen tillaeg_til) er sin egen vej; basens vej nedenfor er uændret.
  IF jsonb_typeof(p_payload)='object' AND p_payload ? 'tillaeg_til' THEN
    RETURN private.import_godkendelse_tillaeg(p_batch_id,p_element_id,p_payload,v_import.id,v_actor);
  END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR p_payload-ARRAY['s3_pakke_sha256','afgoerelse_sha256','s3_manifester','dispositioner']<>'{}'::jsonb
     OR jsonb_typeof(p_payload->'s3_pakke_sha256') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'s3_pakke_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'afgoerelse_sha256') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'afgoerelse_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'s3_manifester') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_payload->'dispositioner') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG';
  END IF;

  -- S3 har skeletklasse. Dens finaliserede batches i importen er også S3-grundlaget i efterfølgende kørsler.
  SELECT array_agg(s3.id ORDER BY s3.id) INTO v_krav
    FROM (SELECT b.id FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
           WHERE c.import_id=v_import.id AND c.import_finaliseret AND b.status='finalized'
             AND b.expected_counts ? 'interpretation_proposals'
           ORDER BY b.id FOR SHARE OF b) s3;
  FOR v_s3 IN SELECT value FROM jsonb_array_elements(p_payload->'s3_manifester') LOOP
    IF jsonb_typeof(v_s3) IS DISTINCT FROM 'object' OR v_s3-ARRAY['batch_id','manifest_text']<>'{}'::jsonb
       OR coalesce(v_s3->>'batch_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       OR jsonb_typeof(v_s3->'manifest_text') IS DISTINCT FROM 'string' THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG';
    END IF;
    v_batch_id:=(v_s3->>'batch_id')::uuid;
    IF (v_batch_id=ANY(v_krav)) IS DISTINCT FROM true OR v_batch_id=ANY(v_batch_ids) THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_S3_BATCHSAET';
    END IF;
    v_batch_ids:=array_append(v_batch_ids,v_batch_id);
    SELECT a.manifest_text_sha256 INTO v_text_sha
      FROM private.reimport_batch b JOIN private.reimport_authorization a ON a.id=b.authorization_id
     WHERE b.id=v_batch_id AND a.status='consumed' AND a.manifest_sha256=b.manifest_sha256
       AND a.import_metadata->>'import_id'=v_import.id::text;
    v_text:=v_s3->>'manifest_text';
    IF v_text_sha IS DISTINCT FROM encode(sha256(convert_to(v_text,'UTF8')),'hex') THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_MANIFESTHASH';
    END IF;
    -- Den samme tekst var gyldig JSON ved udstedelsen af batchens autorisation.
    v_manifest:=v_text::jsonb;
    IF (v_manifest#>>'{import,package_sha256}') IS DISTINCT FROM p_payload->>'s3_pakke_sha256' THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAKKESHA';
    END IF;
  END LOOP;
  SELECT array_agg(id ORDER BY id) INTO v_batch_ids FROM unnest(v_batch_ids) ids(id);
  IF v_krav IS NULL OR v_batch_ids IS DISTINCT FROM v_krav THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_S3_BATCHSAET';
  END IF;

  v_payload_sha:=encode(sha256(convert_to(p_payload::text,'UTF8')),'hex');
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse
   WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF FOUND THEN
    IF v_godkendelse.payload_sha256 IS DISTINCT FROM v_payload_sha THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT';
    END IF;
    v_status:='genkoersel_genbruger';
  ELSE
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d
                GROUP BY d->>'art',d->>'noegle' HAVING count(*)>1) THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
    END IF;
    INSERT INTO private.creation_import_godkendelse(
      import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
    VALUES (v_import.id,v_import.koersel,p_payload->>'s3_pakke_sha256',p_payload->>'afgoerelse_sha256',v_batch_ids,v_payload_sha);
    FOR v_disposition IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
      IF jsonb_typeof(v_disposition) IS DISTINCT FROM 'object'
         OR v_disposition-ARRAY['art','noegle','vaerdi','person_id']<>'{}'::jsonb
         OR coalesce(v_disposition->>'art','') NOT IN ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag')
         OR jsonb_typeof(v_disposition->'noegle') IS DISTINCT FROM 'string'
         OR coalesce(btrim(v_disposition->>'noegle'),'')='' OR btrim(v_disposition->>'noegle') ~* '^([+-]?[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'
         OR jsonb_typeof(v_disposition->'vaerdi') IS DISTINCT FROM 'object'
         OR jsonb_path_exists(v_disposition->'vaerdi',
           'strict $.** ? (@.type() == "object").keyvalue() ? (@.key like_regex "(^|_)ids?$" flag "i")')
         OR jsonb_path_exists(v_disposition->'vaerdi',
           'strict $.** ? (@.type() == "string" && @ like_regex "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$" flag "i")')
         OR (v_disposition ? 'person_id' AND (v_disposition->>'art' NOT IN ('identitet','prod_person')
              OR jsonb_typeof(v_disposition->'person_id') IS DISTINCT FROM 'number'
              OR coalesce(v_disposition->>'person_id','') !~ '^-?[0-9]{1,19}$'
              OR (v_disposition->>'person_id')::numeric NOT BETWEEN -9223372036854775808 AND 9223372036854775807))
         -- C-I2: formen for art identitet er lukket; S5's oprettelsesgate læser grundlag/klynge/oprettelsespost herfra.
         OR (v_disposition->>'art'='identitet'
          AND (coalesce(v_disposition->'vaerdi'->>'grundlag','') NOT IN ('ny_person','klynge','kort_samme')
            OR (v_disposition->'vaerdi'->>'grundlag'='klynge'
              AND (jsonb_typeof(v_disposition->'vaerdi'->'klynge') IS DISTINCT FROM 'string'
                OR jsonb_typeof(v_disposition->'vaerdi'->'oprettelsespost') IS DISTINCT FROM 'string'
                OR btrim(v_disposition->'vaerdi'->>'klynge')='' OR btrim(v_disposition->'vaerdi'->>'oprettelsespost')='')))) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
      END IF;
      -- B36a: formerne for hovedpost og aegteskab er lukkede (grunden står i vaerdi; ingen dispositionswriter).
      IF (v_disposition->>'art'='foraeldre_par' AND private.foraeldre_par_vaerdi_ok(v_disposition->'vaerdi') IS NOT TRUE)
         OR (v_disposition->>'art'='hovedpost'
          AND v_disposition->'vaerdi' NOT IN ('{"grund":"ikke_oprettet"}'::jsonb,'{"grund":"prod_person"}'::jsonb))
         OR (v_disposition->>'art'='aegteskab'
          AND ((v_disposition->>'noegle' !~ '^klausul:'
                AND (v_disposition->'vaerdi'='{"valg":"familie"}'::jsonb
                   OR ((v_disposition->'vaerdi')-ARRAY['valg','grund']='{}'::jsonb AND v_disposition->'vaerdi'->>'valg'='disposition'
                       AND jsonb_typeof(v_disposition->'vaerdi'->'grund')='string'
                       AND v_disposition->'vaerdi'->>'grund' IN ('nn','uden_navn','ikke_oprettet','prod_person','hovedpost_ikke_oprettet'))))
               -- B36g: klausuldispositionen, nøglen klausul:<occurrence_key>; daekker er et heltal >= 1 (gaten afkorter den til
               -- forekomstens frie markører, B36j; godkendelsen kender ikke antallet).
               OR (v_disposition->>'noegle' ~ '^klausul:.+$'
                AND ((v_disposition->'vaerdi')-ARRAY['valg','grund','daekker'])='{}'::jsonb AND v_disposition->'vaerdi'->>'valg'='klausul'
                AND jsonb_typeof(v_disposition->'vaerdi'->'grund')='string'
                AND v_disposition->'vaerdi'->>'grund' IN ('ikke_aegteskab','overset_godkendt')
                AND jsonb_typeof(v_disposition->'vaerdi'->'daekker')='number' AND (v_disposition->'vaerdi'->>'daekker') ~ '^[0-9]{1,6}$'
                AND (v_disposition->'vaerdi'->>'daekker')::integer>=1)) IS NOT TRUE) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
      END IF;
      v_person_id:=(v_disposition->>'person_id')::bigint;
      IF v_person_id IS NOT NULL THEN
        -- Læs den offentlige person og stabilisér referencen mod samtidig purge.
        PERFORM 1 FROM public.person WHERE id=v_person_id FOR SHARE;
        IF NOT FOUND OR NOT public.person_offentlig(v_person_id) THEN
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
        END IF;
      END IF;
      INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
      VALUES (v_import.id,v_import.koersel,v_disposition->>'art',v_disposition->>'noegle',v_disposition->'vaerdi',
              v_person_id,p_payload->>'s3_pakke_sha256',v_actor);
    END LOOP;
  END IF;

  v_receipt:=jsonb_build_object('status',v_status,'import_id',v_import.id,'koersel',v_import.koersel,
    's3_pakke_sha256',p_payload->>'s3_pakke_sha256','afgoerelse_sha256',p_payload->>'afgoerelse_sha256');
  SELECT operation,payload INTO v_existing_event FROM private.reimport_event
   WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_existing_event.operation IS DISTINCT FROM 'import_godkendelse'
       OR v_existing_event.payload->>'authorized_payload_sha256' IS DISTINCT FROM v_payload_sha THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT';
    END IF;
    RETURN v_receipt;
  END IF;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'import_godkendelse',
    jsonb_build_object('authorized_payload_sha256',v_payload_sha,'result_receipt',v_receipt),
    private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_person_from_persona(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_profil private.reimport_writer_profile%ROWTYPE; v_import private.creation_import%ROWTYPE;
  v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_record private.source_record%ROWTYPE; v_persona_key text; v_persona uuid; v_helpost uuid; v_mention uuid;
  v_mention_antal bigint; v_helpost_tekst text; v_graense integer; v_aar integer[]; v_faktum boolean; v_grund jsonb;
  v_gate jsonb; v_kort jsonb; v_kort_art text; v_art text; v_card jsonb; v_slaegt bigint; v_rp uuid; v_rp_antal bigint;
  v_pp uuid; v_pp_version integer; v_pp_status text; v_pp_antal bigint; v_pp_ny boolean:=false;
  v_person bigint; v_ident_version integer; v_state jsonb; v_narr jsonb; v_narrativ text; v_receipt jsonb;
  v_payload_sha text; v_ident_antal bigint; v_ident_aktuel integer;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (Fælles): change_set først, før al anden DML, som narrative_record_state; ellers opgraderes låsen midt i
  -- transaktionen, og to batches kan deadlocke (40P01).
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_ISOLATION';
  END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^person-from-persona:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Lukket payload: præcis seks nøgler, placering og dødsgrundlag i deres to former.
  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")
        <> ARRAY['doedsgrundlag','identitet_version','placering','record_key','source_id','source_persona_id']
     OR jsonb_typeof(p_payload->'record_key') IS DISTINCT FROM 'string' OR btrim(p_payload->>'record_key')=''
     OR p_element_id<>'person-from-persona:'||(p_payload->>'record_key')
     OR jsonb_typeof(p_payload->'source_id') IS DISTINCT FROM 'number'
     OR (p_payload->>'source_id') !~ '^-?[0-9]{1,18}$'
     OR (p_payload->>'source_id')::bigint IS DISTINCT FROM v_batch.source_id
     OR jsonb_typeof(p_payload->'source_persona_id') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'source_persona_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR jsonb_typeof(p_payload->'identitet_version') IS DISTINCT FROM 'number'
     OR (p_payload->>'identitet_version') !~ '^[0-9]{1,9}$'
     OR jsonb_typeof(p_payload->'placering') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload#>'{placering,art}') IS DISTINCT FROM 'string'
     OR NOT (CASE p_payload#>>'{placering,art}'
          WHEN 'stamtavle' THEN ARRAY(SELECT key FROM jsonb_object_keys(p_payload->'placering') key ORDER BY key COLLATE "C")
                                       =ARRAY['art','source_record_placement_id']
                                     AND jsonb_typeof(p_payload#>'{placering,source_record_placement_id}')='string'
                                     AND (p_payload#>>'{placering,source_record_placement_id}') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
          WHEN 'uden_koordinat' THEN ARRAY(SELECT key FROM jsonb_object_keys(p_payload->'placering') key ORDER BY key COLLATE "C")
                                       =ARRAY['art','noegle','slaegt_id']
                                     AND jsonb_typeof(p_payload#>'{placering,slaegt_id}')='number'
                                     AND (p_payload#>>'{placering,slaegt_id}') ~ '^[0-9]{1,18}$'
                                     AND jsonb_typeof(p_payload#>'{placering,noegle}')='string'
                                     AND p_payload#>>'{placering,noegle}'=p_payload->>'record_key'
          ELSE false END)
     OR jsonb_typeof(p_payload->'doedsgrundlag') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload#>'{doedsgrundlag,basis}') IS DISTINCT FROM 'string'
     OR NOT (CASE p_payload#>>'{doedsgrundlag,basis}'
          WHEN 'regel' THEN p_payload->'doedsgrundlag'='{"basis":"regel"}'::jsonb
          WHEN 'kort' THEN ARRAY(SELECT key FROM jsonb_object_keys(p_payload->'doedsgrundlag') key ORDER BY key COLLATE "C")
                             =ARRAY['basis','noegle','valg']
                           AND p_payload#>'{doedsgrundlag,noegle}'=to_jsonb(p_payload->>'record_key')
                           AND p_payload#>'{doedsgrundlag,valg}'='"afdoed"'::jsonb
          ELSE false END) THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG';
  END IF;
  v_art:=p_payload#>>'{placering,art}'; v_kort_art:=p_payload#>>'{doedsgrundlag,basis}';

  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede person.
  SELECT operation,payload,canonical_person_id INTO v_event FROM private.reimport_event
   WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'person_from_persona' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_DRIFT';
    END IF;
    RETURN v_event.canonical_person_id;
  END IF;

  -- Profilen slås op på (kilde, profil, sha) og bærer persona-nøglens prefix, helpostens slags og dødsgrænsen (B7).
  SELECT * INTO v_profil FROM private.reimport_writer_profile
   WHERE source_id=v_batch.source_id AND profile_id=v_batch.profile_id AND profile_sha256=v_batch.profile_sha256;
  IF NOT FOUND OR coalesce(v_profil.writer_config->>'persona_key_prefix','')='' THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_PROFIL_UGYLDIG';
  END IF;
  v_graense:=private.person_from_persona_graense(v_profil.writer_config);
  IF v_graense IS NULL THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_PROFIL_UGYLDIG'; END IF;
  -- Den nuværende kørsels godkendelse bærer alle valg (B2/B22); payloaden er aldrig bevis.
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_GODKENDELSE_MANGLER'; END IF;
  v_persona_key:=(v_profil.writer_config->>'persona_key_prefix')||(p_payload->>'record_key');
  -- Ny person ændrer kandidatinputtet for kilden: delt kildelås som relation_person_create.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Recorden: importens egen (INSERT under SAMME import), og endnu uden person og uden aktiv tekstbinding.
  SELECT * INTO v_record FROM private.source_record
   WHERE source_id=v_batch.source_id AND record_key=p_payload->>'record_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_RECORD_MANGLER'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                  WHERE w.import_id=v_import.id AND w.tabel='private.source_record' AND w.op='INSERT'
                    AND w.pk=jsonb_build_object('id',v_record.id)) THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_RECORD_FREMMED';
  END IF;
  IF EXISTS (SELECT 1 FROM public.person_external_id WHERE source_id=v_batch.source_id AND record_key=p_payload->>'record_key')
     OR EXISTS (SELECT 1 FROM private.narrative_record_publication WHERE source_record_id=v_record.id AND status IN ('draft','published')) THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_PERSON_FINDES';
  END IF;

  -- Personaen er S2b's: importens egen, med nøglen prefix+record_key, og dens ene mention er helpostens primary-mention.
  v_persona:=(p_payload->>'source_persona_id')::uuid;
  PERFORM 1 FROM private.source_persona
   WHERE id=v_persona AND source_id=v_batch.source_id AND persona_key=v_persona_key FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_persona);
  v_helpost:=private.record_helpost_observation(v_record.id,private.writer_config_helpost_kind(v_profil.writer_config));
  SELECT count(*),min(m.id::text)::uuid,min(o.verbatim_text) INTO v_mention_antal,v_mention,v_helpost_tekst
    FROM private.source_mention m JOIN private.source_observation o ON o.id=m.observation_id WHERE m.observation_id=v_helpost;
  IF v_mention_antal<>1
     OR (SELECT jsonb_agg(jsonb_build_array(pm.mention_id,pm.mention_role,pm.ordinal) ORDER BY pm.ordinal)
           FROM private.source_persona_mention pm WHERE pm.persona_id=v_persona)
        IS DISTINCT FROM jsonb_build_array(jsonb_build_array(v_mention,'primary',1))
     OR EXISTS (SELECT 1 FROM private.source_persona_mention spm WHERE spm.mention_id=v_mention AND spm.persona_id<>v_persona) THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_MENTION_DRIFT';
  END IF;
  -- Identitet: personaen står uden identitet, og payloadens version er den aktuelle (0); person_create kræver version 0.
  SELECT count(*),coalesce(max(version),0) INTO v_ident_antal,v_ident_aktuel
    FROM private.source_persona_identity WHERE source_persona_id=v_persona;
  IF v_ident_antal>0 OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_persona)
     OR (p_payload->>'identitet_version')::integer<>v_ident_aktuel THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_IDENTITET_DRIFT';
  END IF;

  -- B25: oprettelsesgate. Enten en afgjort ny person for netop denne persona, eller personaen er den valgte oprettelsespost
  -- i en sikker klynge (kun stamtavleposter: oprettelsesposten er medlemmet med en stamtavleplacering).
  SELECT d.vaerdi INTO v_gate FROM private.creation_import_disposition d
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_persona_key
     AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256 AND d.person_id IS NULL;
  IF NOT FOUND OR NOT coalesce(v_gate->>'grundlag'='ny_person'
       OR (v_gate->>'grundlag'='klynge' AND v_gate->>'oprettelsespost'=v_persona_key AND v_art='stamtavle'),false) THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_OPRETTELSESGATE';
  END IF;

  -- Placeringen: stamtavle kræver præcis én accepteret record-placering; uden_koordinat kræver slægtskortet (R7b).
  IF v_art='stamtavle' THEN
    SELECT count(*),min(pc.id::text)::uuid INTO v_rp_antal,v_rp
      FROM private.source_record_placement_current pc WHERE pc.source_record_id=v_record.id AND pc.decision_status='accepted';
    IF v_rp_antal<>1 OR v_rp IS DISTINCT FROM (p_payload#>>'{placering,source_record_placement_id}')::uuid THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_PLACERING';
    END IF;
    PERFORM 1 FROM private.source_record_placement WHERE id=v_rp FOR UPDATE;
    SELECT count(*) INTO v_pp_antal FROM private.source_persona_placement WHERE source_persona_id=v_persona;
    IF v_pp_antal>0 THEN
      -- Genbrug kun en accepteret hovedplacering på netop denne record-placering; alt andet er en konflikt.
      SELECT pc.id,pc.version INTO v_pp,v_pp_version FROM private.source_persona_placement_current pc
       WHERE pc.source_persona_id=v_persona AND pc.record_placement_id=v_rp AND pc.decision_status='accepted'
         AND pc.placement_role IN ('principal_member','co_principal');
      IF v_pp_antal<>1 OR v_pp IS NULL THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_PLACERING_KONFLIKT'; END IF;
    END IF;
  ELSE
    -- B26: en post med en record-placering hører i stamtavlen; slægtskortet gælder kun poster helt uden placering.
    IF EXISTS (SELECT 1 FROM private.source_record_placement WHERE source_record_id=v_record.id) THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_PLACERING';
    END IF;
    SELECT d.vaerdi INTO v_card FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='slaegt' AND d.noegle=p_payload->>'record_key'
       AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256;
    IF NOT FOUND THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_SLAEGTSKORT_MANGLER'; END IF;
    SELECT s.id INTO v_slaegt FROM public.slaegt s WHERE s.slug=v_card->>'struktur_noegle';
    -- Slægten skal være importens egen (INSERT på skrivelisten), ikke en eksisterende prod-slægt eller en anden imports.
    IF v_slaegt IS NULL OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                                        WHERE w.import_id=v_import.id AND w.tabel='slaegt' AND w.op='INSERT'
                                          AND w.pk=jsonb_build_object('id',v_slaegt)) THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_SLAEGT_FREMMED';
    END IF;
    IF v_slaegt IS DISTINCT FROM (p_payload#>>'{placering,slaegt_id}')::bigint THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_SLAEGT_AFVIGER';
    END IF;
  END IF;

  -- Dødsgrundlaget genberegnes fra personaens gældende person.*-fortolkninger: årstal 1000-2099 i værdiens tekst
  -- (S3 gemmer text/date_raw som JSON-streng, andre former som {"raw":...}; begge læses) og dødsfaktum = person.death
  -- eller person.burial. Fail-closed for levende: også unresolved fortolkninger tæller med (et sent år, redaktøren har
  -- sat til unresolved, må ikke gøre en levende afdød); rejected og superseded tæller ikke. Et dødsfaktum tæller kun fra
  -- proposed/accepted (et tvivlet faktum gør ikke en person afdød). Payloaden bærer ingen årstal.
  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(v_persona) a;   -- Minor 6: fælles med S6
  v_grund:=private.person_from_persona_grundlag(v_persona_key,v_aar,v_faktum,v_graense);
  IF v_kort_art='regel' THEN
    IF NOT (v_grund->>'regel_opfyldt')::boolean THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_DOEDSGRUNDLAG'; END IF;
  ELSE
    SELECT d.vaerdi INTO v_kort FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='doedsgrundlag' AND d.noegle=p_payload->>'record_key'
       AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256;
    IF NOT FOUND OR v_kort->>'valg' IS DISTINCT FROM 'afdoed' THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_KORT_MANGLER'; END IF;
    IF v_kort->>'grundlag_sha256' IS DISTINCT FROM v_grund->>'sha256' THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_KORT_FORAELDET';
    END IF;
  END IF;

  -- Skrivningerne. Personen: staged (publiceres først af en senere ceremoni), afdød og ikke privat.
  v_payload_sha:=private.reimport_canonical_json_sha256(p_payload);
  v_person:=private.insert_person_with_receipt(true,NULL);
  UPDATE public.person SET levende=false,privat=false WHERE id=v_person;
  INSERT INTO public.person_external_id(person_id,source_id,record_key)
  VALUES (v_person,v_batch.source_id,p_payload->>'record_key');
  IF v_art='stamtavle' THEN
    IF v_pp IS NULL THEN
      v_pp:=private.propose_source_persona_placement(v_persona,v_rp,'principal_member',v_helpost,
        jsonb_build_object('batch_id',p_batch_id,'authorized_payload_sha256',v_payload_sha),'reimport writer');
      v_pp_version:=public.red_decide_source_persona_placement(v_pp,1,'accepted',
        jsonb_build_object('batch_id',p_batch_id,'element_id',p_element_id,'authorized_payload_sha256',v_payload_sha));
      v_pp_ny:=true;
    END IF;
    v_ident_version:=private.decide_source_persona_identity(v_persona,v_person,0,'accepted',
      jsonb_build_object('batch_id',p_batch_id,'profile_sha256',v_batch.profile_sha256,'placement_id',v_pp,
                         'placering','stamtavle'),'person_create');
    v_state:=private.narrative_record_state(v_person,v_batch.source_id,p_payload->>'record_key',true);
    IF v_state->>'eligibility_status'<>'eligible' OR v_state->>'blocking_reason' IS NOT NULL
       OR v_state->>'authority_kind'<>'accepted_identity'
       OR v_state #> '{publication_state,authority,identity_people}' IS DISTINCT FROM jsonb_build_array(v_person)
       OR nullif(btrim(v_helpost_tekst),'') IS NULL THEN
      RAISE EXCEPTION 'PERSON_FROM_PERSONA_NARRATIV_UGYLDIG';
    END IF;
    -- Draft, aldrig publiceret her: personen er staged, så draften er skjult for læserne. Narrativfunktionen åbner et
    -- change_set, som bliver stående i transaktionen og afvises ved næste kald (NARRATIVE_RECORD_FOREIGN_CHANGE_SET), så
    -- app.change_set_id nulstilles ubetinget før og efter hvert narrativkald (Fælles; samme mønster som person_create i
    -- gatewayen). Writeren ejer selv sin låseorden (LOCK change_set først), så det ikke skjuler et fremmed change_set.
    PERFORM set_config('app.change_set_id','',true);
    v_narr:=public.red_upsert_person_narrative_record(v_person,v_batch.source_id,p_payload->>'record_key',
      v_helpost_tekst,false,v_state->>'state_sha256');
    PERFORM set_config('app.change_set_id','',true);
    v_narrativ:='draft';
  ELSE
    v_ident_version:=private.decide_source_persona_identity(v_persona,v_person,0,'accepted',
      jsonb_build_object('batch_id',p_batch_id,'profile_sha256',v_batch.profile_sha256,'placering','uden_koordinat'),
      'person_create');
    -- R7d: uden persona-placering er identiteten ikke en narrative_publication_state-autoritet; intet narrativ bindes.
    v_narrativ:='udskudt_uden_koordinat';
  END IF;

  v_receipt:=jsonb_build_object('status','oprettet','person_id',v_person,'source_persona_id',v_persona,
    'placering',v_art,'persona_placement_id',CASE WHEN v_art='stamtavle' THEN to_jsonb(v_pp) ELSE 'null'::jsonb END,
    'persona_placement',CASE WHEN v_art<>'stamtavle' THEN NULL WHEN v_pp_ny THEN 'oprettet' ELSE 'genbrugt' END,
    'identity_version',v_ident_version,
    'doedsgrundlag',jsonb_build_object('basis',v_kort_art,'sha256',v_grund->>'sha256','aarstal',v_grund->'aarstal',
                                       'doedsfaktum',v_grund->'doedsfaktum','graense',v_graense),
    'narrativ',v_narrativ,'narrative_id',CASE WHEN v_narr IS NULL THEN 'null'::jsonb ELSE v_narr->'narrative_id' END,
    'event_id',CASE WHEN v_narr IS NULL THEN 'null'::jsonb ELSE v_narr->'event_id' END);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'person_from_persona',p_payload->>'record_key',v_person,
          p_payload||jsonb_build_object('result_receipt',v_receipt),private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_person;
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
       OR NOT public.person_offentlig(p_canonical_person_id)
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
  SELECT private.person_from_persona_graense(w.writer_config),w.writer_config->>'persona_key_prefix' INTO v_graense,v_praefiks
    FROM private.reimport_batch b JOIN private.reimport_writer_profile w
      ON w.source_id=b.source_id AND w.profile_id=b.profile_id AND w.profile_sha256=b.profile_sha256 WHERE b.id=v_batch::uuid;
  SELECT private.person_from_persona_grundlag(v_persona.persona_key,af.aar,af.faktum,v_graense) INTO v_g
    FROM private.persona_aar_og_faktum(v_persona.id) af;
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
  WITH imp AS (SELECT i.id,i.koersel,i.source_id FROM private.creation_import i WHERE i.id=p_import_id),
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
    SELECT ak.record_id,ak.occurrence_key,co.id AS klausul_id,private.aegteskab_markoerer(co.verbatim_text) AS m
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
  ORDER BY 1,2
$$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_spouse_name(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_actor_name text; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_persona private.source_persona%ROWTYPE; v_mention private.source_mention%ROWTYPE; v_obs private.source_observation%ROWTYPE;
  v_navn text; v_key uuid; v_cur private.interpretation%ROWTYPE; v_id uuid; v_ny_id uuid; v_status text; v_receipt jsonb;
  v_person bigint; v_evidence jsonb;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_NAME_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'SPOUSE_NAME_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^spouse-name:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Lukket payload (B36c): præcis fire nøgler; ingen bogtekst, ingen person- eller persona-id'er.
  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")
        IS DISTINCT FROM ARRAY['name_from','name_to','observation_id','persona_key']
     OR jsonb_typeof(p_payload->'persona_key') IS DISTINCT FROM 'string' OR btrim(p_payload->>'persona_key')=''
     OR p_element_id<>'spouse-name:'||(p_payload->>'persona_key')
     OR jsonb_typeof(p_payload->'observation_id') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'observation_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR jsonb_typeof(p_payload->'name_from') IS DISTINCT FROM 'number' OR (p_payload->>'name_from') !~ '^[0-9]{1,9}$'
     OR jsonb_typeof(p_payload->'name_to') IS DISTINCT FROM 'number' OR (p_payload->>'name_to') !~ '^[0-9]{1,9}$'
     OR (p_payload->>'name_from')::integer>=(p_payload->>'name_to')::integer THEN
    RAISE EXCEPTION 'SPOUSE_NAME_PAYLOAD_UGYLDIG';
  END IF;
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering; ellers er det drift.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'spouse_name' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'SPOUSE_NAME_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_NAME_GODKENDELSE_MANGLER'; END IF;

  SELECT * INTO v_persona FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'persona_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_NAME_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_persona.id);
  -- Personaen er en ægtefælle i et gældende ægteskabsforslag; mentionen er dens eneste spouse-mention, og span og observation
  -- er netop mentionens (ellers drift).
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp JOIN private.interpretation_current ic
                   ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted')
                  WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse') THEN
    RAISE EXCEPTION 'SPOUSE_NAME_IKKE_AEGTEFAELLE';
  END IF;
  -- Minor 2: et ægteskab med vielsesdisposition nn/uden_navn har intet navn at acceptere (»NN« er en pladsholder, ikke et navn).
  IF EXISTS (SELECT 1 FROM private.interpretation_party_current sp
               JOIN private.interpretation_current ic ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage'
               JOIN private.creation_import_disposition d ON d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab'
                AND d.noegle=private.import_vielse_noegle(ic.id) AND d.vaerdi->>'valg'='disposition' AND d.vaerdi->>'grund' IN ('nn','uden_navn')
              WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse') THEN
    RAISE EXCEPTION 'SPOUSE_NAME_DISPOSITION';
  END IF;
  SELECT m.* INTO v_mention FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
   WHERE pm.persona_id=v_persona.id AND pm.mention_role='spouse' AND pm.ordinal=1;
  IF NOT FOUND OR v_mention.observation_id IS DISTINCT FROM (p_payload->>'observation_id')::uuid
     OR v_mention.char_from IS DISTINCT FROM (p_payload->>'name_from')::integer
     OR v_mention.char_to IS DISTINCT FROM (p_payload->>'name_to')::integer THEN
    RAISE EXCEPTION 'SPOUSE_NAME_MENTION_DRIFT';
  END IF;
  SELECT * INTO v_obs FROM private.clause_observation_current WHERE id=v_mention.observation_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_NAME_KLAUSUL_FORAELDET'; END IF;
  v_navn:=substr(v_obs.verbatim_text,v_mention.char_from+1,v_mention.char_to-v_mention.char_from);
  IF btrim(v_navn)='' OR v_navn IS DISTINCT FROM v_mention.verbatim_text THEN RAISE EXCEPTION 'SPOUSE_NAME_MENTION_DRIFT'; END IF;
  IF private.relation_name_has_title(v_navn) THEN RAISE EXCEPTION 'SPOUSE_NAME_TITLE'; END IF;

  v_key:=private.deterministic_uuid(jsonb_build_object('kind','spouse-name','source_persona_id',v_persona.id)::text);
  SELECT i.* INTO v_cur FROM private.interpretation i
   WHERE i.id=(SELECT c.id FROM private.interpretation_current c WHERE c.interpretation_key=v_key);
  IF NOT FOUND THEN
    SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text) INTO v_actor_name FROM public.profiles WHERE id=v_actor;
    IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;
    v_id:=gen_random_uuid();
    INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
      schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    VALUES (v_id,v_key,1,v_batch.source_id,v_persona.id,'property','person.name',to_jsonb(v_navn),'relationspersona-navn-v1',
            'deterministic',1,'proposed','relationspersona-navn-v1',v_persona.created_run_id);
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
      VALUES (v_id,v_obs.id,'supporting',1);
    v_evidence:=jsonb_build_object('rule','relationspersona-navn-v1','package_sha256',v_godkendelse.s3_pakke_sha256,'batch_id',p_batch_id);
    v_ny_id:=private.decide_interpretation_core(v_id,1,'accepted',v_evidence,v_actor,v_actor_name);
    v_status:='accepteret';
  ELSE
    -- Genkørsel: kun et forslag, importen selv har skrevet, med samme værdi og accepteret på samme regel, genbruges.
    IF v_cur.status<>'accepted' OR v_cur.value IS DISTINCT FROM to_jsonb(v_navn) OR v_cur.source_persona_id IS DISTINCT FROM v_persona.id
       OR v_cur.method IS DISTINCT FROM 'relationspersona-navn-v1'
       OR v_cur.decision_evidence->>'rule' IS DISTINCT FROM 'relationspersona-navn-v1'
       OR v_cur.decision_evidence->>'package_sha256' IS DISTINCT FROM v_godkendelse.s3_pakke_sha256   -- genbrug kræver samme regel OG samme pakke
       OR NOT EXISTS (SELECT 1 FROM private.interpretation i2 JOIN private.creation_import_write w ON w.pk=jsonb_build_object('id',i2.id)
                       WHERE i2.interpretation_key=v_key AND w.import_id=v_import.id AND w.tabel='private.interpretation' AND w.op='INSERT') THEN
      RAISE EXCEPTION 'SPOUSE_NAME_ANDEN_AFGOERELSE';
    END IF;
    v_ny_id:=v_cur.id; v_status:='genbrugt';
  END IF;

  SELECT canonical_person_id INTO v_person FROM private.source_persona_identity
   WHERE source_persona_id=v_persona.id AND decision_status='accepted';
  v_receipt:=jsonb_build_object('status',v_status,'interpretation_id',v_ny_id,'interpretation_key',v_key,'version',2,
    'source_persona_id',v_persona.id);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'spouse_name',v_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_spouse_create(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_profil private.reimport_writer_profile%ROWTYPE; v_import private.creation_import%ROWTYPE;
  v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record; v_persona private.source_persona%ROWTYPE;
  v_principal private.source_persona%ROWTYPE; v_principal_person bigint; v_graense integer; v_aar integer[]; v_faktum boolean;
  v_grund jsonb; v_kort jsonb; v_gate jsonb; v_navn text; v_person bigint; v_ident_version integer; v_receipt jsonb; v_basis text;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (Fælles): change_set først, før al anden DML, som person_from_persona.
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'SPOUSE_CREATE_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^spouse-create:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Lukket payload (B36b): præcis fire nøgler; dødsgrundlaget har sine to former (regel, eller kort med persona_key som nøgle).
  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")
        IS DISTINCT FROM ARRAY['doedsgrundlag','principal_persona_key','source_id','source_persona_id']
     OR jsonb_typeof(p_payload->'source_id') IS DISTINCT FROM 'number' OR (p_payload->>'source_id') !~ '^-?[0-9]{1,18}$'
     OR (p_payload->>'source_id')::bigint IS DISTINCT FROM v_batch.source_id
     OR jsonb_typeof(p_payload->'source_persona_id') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'source_persona_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR jsonb_typeof(p_payload->'principal_persona_key') IS DISTINCT FROM 'string' OR btrim(p_payload->>'principal_persona_key')=''
     OR p_element_id IS DISTINCT FROM 'spouse-create:'||(SELECT sp.persona_key FROM private.source_persona sp
                                                          WHERE sp.id=(p_payload->>'source_persona_id')::uuid AND sp.source_id=v_batch.source_id)
     OR jsonb_typeof(p_payload->'doedsgrundlag') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload#>'{doedsgrundlag,basis}') IS DISTINCT FROM 'string'
     OR NOT (CASE p_payload#>>'{doedsgrundlag,basis}'
          WHEN 'regel' THEN p_payload->'doedsgrundlag'='{"basis":"regel"}'::jsonb
          WHEN 'kort' THEN ARRAY(SELECT key FROM jsonb_object_keys(p_payload->'doedsgrundlag') key ORDER BY key COLLATE "C")
                             =ARRAY['basis','noegle','valg']
                           AND jsonb_typeof(p_payload#>'{doedsgrundlag,noegle}')='string'
                           AND p_payload#>'{doedsgrundlag,valg}'='"afdoed"'::jsonb
          ELSE false END) THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_PAYLOAD_UGYLDIG';
  END IF;
  v_basis:=p_payload#>>'{doedsgrundlag,basis}';
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'spouse_create' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'SPOUSE_CREATE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_GODKENDELSE_MANGLER'; END IF;
  SELECT * INTO v_profil FROM private.reimport_writer_profile
   WHERE source_id=v_batch.source_id AND profile_id=v_batch.profile_id AND profile_sha256=v_batch.profile_sha256;
  v_graense:=CASE WHEN FOUND THEN private.person_from_persona_graense(v_profil.writer_config) END;
  IF v_graense IS NULL THEN RAISE EXCEPTION 'SPOUSE_CREATE_PROFIL_UGYLDIG'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Ægtefællens persona: importens egen, en ægtefælle i et gældende ægteskabsforslag, uden identitet.
  SELECT * INTO v_persona FROM private.source_persona WHERE id=(p_payload->>'source_persona_id')::uuid AND source_id=v_batch.source_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_persona.id);
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp JOIN private.interpretation_current ic
                   ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted')
                  WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse') THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_IKKE_AEGTEFAELLE';
  END IF;
  -- Hovedpersonen: den opgivne persona er hovedperson i netop disse ægteskaber, og dens accepterede identitet er importens egen person.
  SELECT * INTO v_principal FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'principal_persona_key';
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_HOVEDPERSON_UKENDT'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp
                   JOIN private.interpretation_party_current pr ON pr.interpretation_key=sp.interpretation_key AND pr.party_role='principal'
                   JOIN private.interpretation_current ic ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage'
                                                          AND ic.status IN ('proposed','accepted')
                  WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse' AND pr.source_persona_id=v_principal.id) THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_HOVEDPERSON_AFVIGER';
  END IF;
  SELECT canonical_person_id INTO v_principal_person FROM private.source_persona_identity
   WHERE source_persona_id=v_principal.id AND decision_status='accepted';
  IF v_principal_person IS NULL THEN RAISE EXCEPTION 'SPOUSE_CREATE_HOVEDPERSON_MANGLER'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_principal_person);
  -- Ægtefællen står uden identitet (version 0); ellers er den allerede bundet (led B) eller oprettet i en tidligere kørsel.
  IF EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_persona.id)
     OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_persona.id) THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_IDENTITET_DRIFT';
  END IF;
  -- Navnet er mentionens ordrette tekst; en titel er ikke et navn (B36b, spec §17.5).
  SELECT m.verbatim_text INTO v_navn FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
   WHERE pm.persona_id=v_persona.id AND pm.mention_role='spouse' AND pm.ordinal=1;
  IF v_navn IS NULL OR btrim(v_navn)='' THEN RAISE EXCEPTION 'SPOUSE_CREATE_NAVN_MANGLER'; END IF;
  IF private.relation_name_has_title(v_navn) THEN RAISE EXCEPTION 'SPOUSE_CREATE_NAME_TITLE'; END IF;
  -- B25: oprettelsesgate. Kun en afgjort ny person for netop denne persona; payloaden er aldrig bevis.
  SELECT d.vaerdi INTO v_gate FROM private.creation_import_disposition d
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_persona.persona_key
     AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256 AND d.person_id IS NULL;
  IF NOT FOUND OR v_gate->>'grundlag' IS DISTINCT FROM 'ny_person' THEN RAISE EXCEPTION 'SPOUSE_CREATE_OPRETTELSESGATE'; END IF;

  -- Dødsgrundlaget genberegnes af personaens egne gældende person.*-fortolkninger (som person_from_persona, Task 7).
  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(v_persona.id) a;
  v_grund:=private.person_from_persona_grundlag(v_persona.persona_key,v_aar,v_faktum,v_graense);
  IF v_basis='regel' THEN
    IF NOT (v_grund->>'regel_opfyldt')::boolean THEN RAISE EXCEPTION 'SPOUSE_CREATE_DOEDSGRUNDLAG'; END IF;
  ELSE
    IF p_payload#>>'{doedsgrundlag,noegle}' IS DISTINCT FROM v_persona.persona_key OR p_payload#>>'{doedsgrundlag,valg}' IS DISTINCT FROM 'afdoed' THEN
      RAISE EXCEPTION 'SPOUSE_CREATE_PAYLOAD_UGYLDIG';
    END IF;
    SELECT d.vaerdi INTO v_kort FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='doedsgrundlag' AND d.noegle=v_persona.persona_key
       AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256;
    IF NOT FOUND OR v_kort->>'valg' IS DISTINCT FROM 'afdoed' THEN RAISE EXCEPTION 'SPOUSE_CREATE_KORT_MANGLER'; END IF;
    IF v_kort->>'grundlag_sha256' IS DISTINCT FROM v_grund->>'sha256' THEN RAISE EXCEPTION 'SPOUSE_CREATE_KORT_FORAELDET'; END IF;
  END IF;

  -- import-l1b-rester (d): kun når alle ægtefællens vielser er afgjort med »ja« i kørslen (fællesreglen, som identity_rule).
  IF NOT private.import_vielser_er_familie(v_import.id,v_persona.id) THEN RAISE EXCEPTION 'IMPORT_VIELSE_IKKE_FAMILIE'; END IF;

  -- Skrivningerne: personen staged, afdød og ikke privat; identiteten via person_create-oprindelsen (kvitteringen forbruges).
  v_person:=private.insert_person_with_receipt(true,NULL);
  UPDATE public.person SET levende=false,privat=false WHERE id=v_person;
  v_ident_version:=private.decide_source_persona_identity(v_persona.id,v_person,0,'accepted',
    jsonb_build_object('batch_id',p_batch_id,'profile_sha256',v_batch.profile_sha256,'method','spouse-create-v1'),'person_create');
  -- I4: hovedpersonens id står ikke i ægtefællens kvittering/hændelse (det kan afledes, og et andet id ville stå uden for sletningens inventar).
  v_receipt:=jsonb_build_object('status','oprettet','person_id',v_person,'source_persona_id',v_persona.id,
    'identity_version',v_ident_version,
    'doedsgrundlag',jsonb_build_object('basis',v_basis,'sha256',v_grund->>'sha256','aarstal',v_grund->'aarstal',
                                       'doedsfaktum',v_grund->'doedsfaktum','graense',v_graense));
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'spouse_create',v_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION private.foraeldre_par_vaerdi_ok(p_vaerdi jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT coalesce(
    jsonb_typeof(p_vaerdi)='object'
    AND ARRAY(SELECT k FROM jsonb_object_keys(p_vaerdi) k ORDER BY k COLLATE "C")=ARRAY['input_sha256','klausuler','konfidens','kuld']
    AND jsonb_typeof(p_vaerdi->'input_sha256')='string' AND p_vaerdi->>'input_sha256' ~ '^[0-9a-f]{64}$'
    AND jsonb_typeof(p_vaerdi->'konfidens')='string' AND p_vaerdi->>'konfidens' IN ('sikker','sandsynlig','formodet')
    AND jsonb_typeof(p_vaerdi->'kuld') IN ('string','null')
    AND jsonb_typeof(p_vaerdi->'klausuler')='array' AND jsonb_array_length(p_vaerdi->'klausuler') BETWEEN 1 AND 20
    AND NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(p_vaerdi->'klausuler') k
       WHERE jsonb_typeof(k)<>'object'
          OR ARRAY(SELECT x FROM jsonb_object_keys(k) x ORDER BY x COLLATE "C")<>ARRAY['char_from','char_to','occurrence_key','ref']
          OR jsonb_typeof(k->'occurrence_key')<>'string' OR btrim(k->>'occurrence_key')=''
          OR jsonb_typeof(k->'char_from')<>'number' OR k->>'char_from' !~ '^[0-9]{1,9}$'
          OR jsonb_typeof(k->'char_to')<>'number' OR k->>'char_to' !~ '^[0-9]{1,9}$'
          OR (k->>'char_from')::bigint>=(k->>'char_to')::bigint
          OR jsonb_typeof(k->'ref')<>'object'
          OR ARRAY(SELECT x FROM jsonb_object_keys(k->'ref') x ORDER BY x COLLATE "C")
             <>ARRAY['count','gen_local','gen_through','nr_from','nr_to','section','sex','uncertain']
          OR jsonb_typeof(k#>'{ref,count}')<>'number' OR jsonb_typeof(k#>'{ref,sex}') NOT IN ('string','null') OR jsonb_typeof(k#>'{ref,uncertain}')<>'boolean'
          OR jsonb_typeof(k#>'{ref,gen_local}') NOT IN ('number','null') OR jsonb_typeof(k#>'{ref,gen_through}') NOT IN ('number','null')
          OR jsonb_typeof(k#>'{ref,section}') NOT IN ('string','null') OR jsonb_typeof(k#>'{ref,nr_from}') NOT IN ('number','null')
          OR jsonb_typeof(k#>'{ref,nr_to}') NOT IN ('number','null')),
    false)
$$;
CREATE OR REPLACE FUNCTION private.family_create_payload_ok(p_element text,p_payload jsonb,p_source_id bigint)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_prev text; v_b jsonb;
BEGIN
  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")
        IS DISTINCT FROM ARRAY['aegtefaelle_persona_key','boerneklausul','born','foraelder_persona_key','ordinal','record_key','source_id','vielse_noegle']
     OR jsonb_typeof(p_payload->'source_id') IS DISTINCT FROM 'number' OR (p_payload->>'source_id') !~ '^-?[0-9]{1,18}$'
     OR (p_payload->>'source_id')::bigint IS DISTINCT FROM p_source_id
     OR jsonb_typeof(p_payload->'record_key') IS DISTINCT FROM 'string' OR btrim(p_payload->>'record_key')=''
     OR jsonb_typeof(p_payload->'ordinal') IS DISTINCT FROM 'number' OR (p_payload->>'ordinal') !~ '^[0-9]{1,2}$'
     OR jsonb_typeof(p_payload->'foraelder_persona_key') IS DISTINCT FROM 'string' OR btrim(p_payload->>'foraelder_persona_key')=''
     OR jsonb_typeof(p_payload->'aegtefaelle_persona_key') NOT IN ('string','null')
     OR (jsonb_typeof(p_payload->'aegtefaelle_persona_key')='string' AND btrim(p_payload->>'aegtefaelle_persona_key')='')
     OR jsonb_typeof(p_payload->'vielse_noegle') NOT IN ('string','null')
     OR (jsonb_typeof(p_payload->'vielse_noegle')='string' AND btrim(p_payload->>'vielse_noegle')='')
     OR (CASE WHEN (p_payload->>'ordinal') ~ '^[0-9]{1,2}$' THEN (p_payload->>'ordinal')::integer>0 END)
        IS DISTINCT FROM (jsonb_typeof(p_payload->'vielse_noegle')='string')
     OR (CASE WHEN (p_payload->>'ordinal') ~ '^[0-9]{1,2}$' THEN (p_payload->>'ordinal')::integer=0 END)
        AND jsonb_typeof(p_payload->'born')='array' AND jsonb_array_length(p_payload->'born')=0
     OR jsonb_typeof(p_payload->'born') IS DISTINCT FROM 'array' OR jsonb_array_length(p_payload->'born')>200
     OR (jsonb_array_length(p_payload->'born')=0) IS DISTINCT FROM (jsonb_typeof(p_payload->'boerneklausul')='null')
     OR p_element IS DISTINCT FROM 'family_create:'||encode(sha256(convert_to((p_payload->>'record_key')||':'||(p_payload->>'ordinal'),'UTF8')),'hex') THEN
    RETURN false;
  END IF;
  FOR v_b IN SELECT value FROM jsonb_array_elements(p_payload->'born') LOOP
    IF jsonb_typeof(v_b) IS DISTINCT FROM 'object'
       OR ARRAY(SELECT key FROM jsonb_object_keys(v_b) key ORDER BY key COLLATE "C") IS DISTINCT FROM ARRAY['persona_key','record_key']
       OR jsonb_typeof(v_b->'record_key') IS DISTINCT FROM 'string' OR btrim(v_b->>'record_key')=''
       OR jsonb_typeof(v_b->'persona_key') IS DISTINCT FROM 'string' OR btrim(v_b->>'persona_key')=''
       OR (v_prev IS NOT NULL AND v_b->>'record_key' COLLATE "C" <= v_prev COLLATE "C") THEN   -- sorteret og unikke
      RETURN false;
    END IF;
    v_prev:=v_b->>'record_key';
  END LOOP;
  IF jsonb_typeof(p_payload->'boerneklausul')='object' AND (
       ARRAY(SELECT key FROM jsonb_object_keys(p_payload->'boerneklausul') key ORDER BY key COLLATE "C")
         IS DISTINCT FROM ARRAY['char_from','char_to','occurrence_key']
       OR jsonb_typeof(p_payload#>'{boerneklausul,occurrence_key}') IS DISTINCT FROM 'string' OR btrim(p_payload#>>'{boerneklausul,occurrence_key}')=''
       OR jsonb_typeof(p_payload#>'{boerneklausul,char_from}') IS DISTINCT FROM 'number' OR (p_payload#>>'{boerneklausul,char_from}') !~ '^[0-9]{1,9}$'
       OR jsonb_typeof(p_payload#>'{boerneklausul,char_to}') IS DISTINCT FROM 'number' OR (p_payload#>>'{boerneklausul,char_to}') !~ '^[0-9]{1,9}$'
       OR (p_payload#>>'{boerneklausul,char_from}')::bigint>=(p_payload#>>'{boerneklausul,char_to}')::bigint) THEN
    RETURN false;
  END IF;
  RETURN true;
END $$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_family_create(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_actor_name text; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_forelder private.source_persona%ROWTYPE; v_forelder_person bigint; v_ordinal integer;
  v_aeg private.source_persona%ROWTYPE; v_aeg_person bigint; v_aeg_egen boolean:=false; v_vielse private.interpretation%ROWTYPE;
  v_occ uuid; v_klausul uuid; v_klausul_n integer; v_klausul_tekst boolean; v_b jsonb; v_barn private.source_persona%ROWTYPE; v_barn_person bigint;
  v_par jsonb; v_klausul_par jsonb; v_ref jsonb; v_ref_ny jsonb; v_konfidens text; v_fam bigint; v_alle bigint[]:='{}'; v_boern jsonb:='[]'::jsonb;
  v_born_rows jsonb:='[]'::jsonb; v_key uuid; v_id uuid; v_ny uuid; v_sha text; v_rule_ver integer; v_receipt jsonb; v_status text:='oprettet';
  v_pakke text; v_gaeldende private.interpretation%ROWTYPE; v_aegtl jsonb; v_reuse bigint; v_barn_ids bigint[]:='{}';
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (B44, »låseordenen i import-fortryd-l1b«): samme_som-advisory (P2) før change_set AE (P7), før al anden DML.
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'FAMILY_CREATE_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^family_create:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF NOT private.family_create_payload_ok(p_element_id,p_payload,v_batch.source_id) THEN RAISE EXCEPTION 'FAMILY_CREATE_PAYLOAD_UGYLDIG'; END IF;
  v_ordinal:=(p_payload->>'ordinal')::integer;
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'family_create' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'FAMILY_CREATE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_GODKENDELSE_MANGLER'; END IF;
  v_pakke:=v_godkendelse.s3_pakke_sha256;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Hovedpersonen: importens egen persona med en accepteret identitetsbinding (B37a); en offentlig hovedperson får ingen række her.
  SELECT * INTO v_forelder FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'foraelder_persona_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_forelder.id);
  SELECT canonical_person_id INTO v_forelder_person FROM private.source_persona_identity WHERE source_persona_id=v_forelder.id AND decision_status='accepted';
  IF v_forelder_person IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UBUNDET'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_forelder_person);
  v_alle:=ARRAY[v_forelder_person];

  -- Vielsen (ordinal>0): en gældende relation.marriage med hovedpersonen som principal, afgjort som familie af B2-rækken (B37c); ordinalen er serverens.
  IF v_ordinal>0 THEN
    SELECT ic.* INTO v_vielse FROM private.interpretation_current ic
      JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
     WHERE ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted') AND pr.source_persona_id=v_forelder.id
       AND private.import_vielse_noegle(ic.id)=p_payload->>'vielse_noegle';
    IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_VIELSE_UKENDT'; END IF;
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_disposition d
                    WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab' AND d.noegle=p_payload->>'vielse_noegle'
                      AND d.pakke_sha256=v_pakke AND d.vaerdi='{"valg":"familie"}'::jsonb) THEN
      RAISE EXCEPTION 'FAMILY_CREATE_VIELSE_UDEN_FAMILIE';
    END IF;
    SELECT o.occurrence_id INTO v_occ FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
     WHERE io.interpretation_id=v_vielse.id AND io.evidence_role='supporting' AND io.ordinal=1;
    IF (SELECT mo.marriage_ordinal FROM private.relation_marriage_ordinals(v_occ) mo WHERE mo.interpretation_key=v_vielse.interpretation_key)
       IS DISTINCT FROM v_ordinal THEN
      RAISE EXCEPTION 'FAMILY_CREATE_ORDINAL';
    END IF;
    -- Ægtefællen (hvis der er en): ægtefælle-part i netop denne vielse; importens egen staged person får sin række her, en offentlig i element tre.
    IF p_payload->>'aegtefaelle_persona_key' IS NULL AND EXISTS (
         SELECT 1 FROM private.interpretation_party_current sp JOIN private.source_persona_identity i ON i.source_persona_id=sp.source_persona_id
          WHERE sp.interpretation_key=v_vielse.interpretation_key AND sp.party_role='spouse' AND i.decision_status='accepted') THEN
      RAISE EXCEPTION 'FAMILY_CREATE_AEGTEFAELLE_MANGLER';
    END IF;
    IF p_payload->>'aegtefaelle_persona_key' IS NOT NULL THEN
      SELECT * INTO v_aeg FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'aegtefaelle_persona_key';
      IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UKENDT'; END IF;
      IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp WHERE sp.interpretation_key=v_vielse.interpretation_key
                        AND sp.party_role='spouse' AND sp.source_persona_id=v_aeg.id) THEN
        RAISE EXCEPTION 'FAMILY_CREATE_IKKE_AEGTEFAELLE';
      END IF;
      SELECT canonical_person_id INTO v_aeg_person FROM private.source_persona_identity WHERE source_persona_id=v_aeg.id AND decision_status='accepted';
      IF v_aeg_person IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UBUNDET'; END IF;
      IF EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import.id AND w.tabel='person' AND w.op='INSERT'
                    AND w.pk=jsonb_build_object('id',v_aeg_person)) THEN
        v_aeg_egen:=true; v_alle:=v_alle||v_aeg_person;
      ELSIF NOT public.person_offentlig(v_aeg_person) THEN
        PERFORM private.kraev_egen_person(v_import.id,v_aeg_person);   -- skjult prod-person: IMPORT_PERSON_FREMMED
      END IF;
    END IF;
  ELSIF p_payload->>'aegtefaelle_persona_key' IS NOT NULL THEN
    RAISE EXCEPTION 'FAMILY_CREATE_PAYLOAD_UGYLDIG';
  END IF;

  -- Børnene: klausulens forekomst og observation (kun kildeidentitet i payloaden, B37d) og hvert barns godkendte B14-par (B37c).
  IF jsonb_array_length(p_payload->'born')>0 THEN
    SELECT oc.id INTO v_occ FROM private.source_record_occurrence oc JOIN private.source_rendition r ON r.id=oc.rendition_id
     WHERE oc.occurrence_key=p_payload#>>'{boerneklausul,occurrence_key}' AND r.source_id=v_batch.source_id
       AND EXISTS (SELECT 1 FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
                     JOIN private.source_observation o ON o.id=m.observation_id
                    WHERE pm.persona_id=v_forelder.id AND pm.mention_role='primary' AND o.occurrence_id=oc.id)
     ORDER BY oc.id LIMIT 1;
    IF v_occ IS NULL THEN
      IF EXISTS (SELECT 1 FROM private.source_record_occurrence oc JOIN private.source_rendition r ON r.id=oc.rendition_id
                  WHERE oc.occurrence_key=p_payload#>>'{boerneklausul,occurrence_key}' AND r.source_id=v_batch.source_id) THEN
        RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_FREMMED';
      END IF;
      RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_UKENDT';
    END IF;
    -- import-maaling: spændet er et udsnit af klausulen, målt i forekomstens tekst. Præcis én klausul skal omslutte det, med samme tekst på stedet.
    SELECT count(*),min(k.observation_id::text)::uuid,bool_and(k.samme_tekst) INTO v_klausul_n,v_klausul,v_klausul_tekst
      FROM private.boerneklausul_observation(v_occ,(p_payload#>>'{boerneklausul,char_from}')::integer,(p_payload#>>'{boerneklausul,char_to}')::integer) k;
    IF v_klausul_n=0 THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_UKENDT'; END IF;
    IF v_klausul_n>1 THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_FLERTYDIG'; END IF;
    IF v_klausul_tekst IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_TEKST'; END IF;
    -- B37l: forælderens ægteskaber i denne kørsel og deres B2-valg (den delte regel family_barn_ordinal).
    SELECT coalesce(jsonb_agg(jsonb_build_object('ordinal',mo.marriage_ordinal,'valg',d.vaerdi->>'valg') ORDER BY mo.marriage_ordinal),'[]'::jsonb)
      INTO v_aegtl
      FROM private.interpretation_current ic
      JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
      JOIN LATERAL (SELECT o.occurrence_id FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
                     WHERE io.interpretation_id=ic.id AND io.evidence_role='supporting' AND io.ordinal=1) oc ON true
      JOIN LATERAL private.relation_marriage_ordinals(oc.occurrence_id) mo ON mo.interpretation_key=ic.interpretation_key
      LEFT JOIN private.creation_import_disposition d ON d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab'
           AND d.noegle=private.import_vielse_noegle(ic.id) AND d.pakke_sha256=v_pakke
     WHERE ic.predicate='relation.marriage' AND ic.status<>'rejected' AND pr.source_persona_id=v_forelder.id;
    IF private.family_barn_ordinal(v_aegtl) IS DISTINCT FROM v_ordinal THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE'; END IF;
    FOR v_b IN SELECT value FROM jsonb_array_elements(p_payload->'born') LOOP
      SELECT * INTO v_barn FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=v_b->>'persona_key';
      IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UKENDT'; END IF;
      SELECT canonical_person_id INTO v_barn_person FROM private.source_persona_identity WHERE source_persona_id=v_barn.id AND decision_status='accepted';
      IF v_barn_person IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UBUNDET'; END IF;
      PERFORM private.kraev_egen_person(v_import.id,v_barn_person);
      -- C-I3: personaen er bundet til netop dette barns record_key (som membership_create): importens egen S5-hændelse om denne persona
      -- og denne person bærer barnets record_key. Payloaden er ikke bevis; et forkert persona_key/record_key-par afvises.
      IF NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id=e.batch_id AND cb.import_id=v_import.id
                      WHERE e.operation='person_from_persona' AND e.canonical_person_id=v_barn_person
                        AND e.payload->>'source_persona_id'=v_barn.id::text AND e.payload->>'record_key'=v_b->>'record_key') THEN
        RAISE EXCEPTION 'FAMILY_CREATE_BARN_PERSONA';
      END IF;
      IF v_barn_person=v_forelder_person OR v_barn_person=ANY(v_alle) THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KONFLIKT'; END IF;
      SELECT d.vaerdi INTO v_par FROM private.creation_import_disposition d
       WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='foraeldre_par'
         AND d.noegle=(v_b->>'record_key')||':'||(p_payload->>'record_key') AND d.pakke_sha256=v_pakke;
      IF NOT FOUND OR NOT private.foraeldre_par_vaerdi_ok(v_par) THEN RAISE EXCEPTION 'FAMILY_CREATE_PAR_MANGLER'; END IF;
      SELECT k INTO v_klausul_par FROM jsonb_array_elements(v_par->'klausuler') k
       WHERE k->>'occurrence_key'=p_payload#>>'{boerneklausul,occurrence_key}'
         AND (k->>'char_from')::integer=(p_payload#>>'{boerneklausul,char_from}')::integer
         AND (k->>'char_to')::integer=(p_payload#>>'{boerneklausul,char_to}')::integer;
      IF v_klausul_par IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KLAUSUL'; END IF;
      v_ref_ny:=v_klausul_par->'ref';
      IF v_ref IS NOT NULL AND v_ref IS DISTINCT FROM v_ref_ny THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KLAUSUL'; END IF;
      v_ref:=v_ref_ny;
      v_alle:=v_alle||v_barn_person; v_barn_ids:=v_barn_ids||v_barn_person;
      v_born_rows:=v_born_rows||jsonb_build_array(jsonb_build_object('person',v_barn_person,'konfidens',v_par->>'konfidens'));
      v_boern:=v_boern||jsonb_build_array(jsonb_build_object('record_key',v_b->>'record_key','persona_key',v_b->>'persona_key'));
    END LOOP;
  END IF;

  -- Genkørsel i en ny kørsel (B37n): samme element står på skrivelisten. Først nu, efter alle kontroller; intet skrives, men tilstanden skal være
  -- intakt og stemme præcis med payloaden (børnemængde, ægtefællerække, pakke-sha); ellers FAMILY_CREATE_AFVIGER.
  -- Task 17: kun en familie, importen stadig ejer (nettoeffekt): en INSERT, hvis række en senere DELETE på skrivelisten har fjernet (fortrydelsen
  -- slettede den, før importen blev genåbnet), er ikke »samme resultat«, og elementet opretter familien på ny.
  SELECT (w.pk->>'id')::bigint INTO v_reuse FROM private.creation_import_write w
   WHERE w.import_id=v_import.id AND w.tabel='family' AND w.op='INSERT' AND w.element_id=p_element_id
     AND NOT EXISTS (SELECT 1 FROM private.creation_import_write d WHERE d.import_id=w.import_id AND d.tabel='family' AND d.pk=w.pk
                       AND d.op='DELETE' AND d.id>w.id)
   ORDER BY w.seq LIMIT 1;
  IF v_reuse IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_reuse)
       OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_reuse AND person_id=v_forelder_person AND rolle='partner')
       OR (SELECT count(*) FROM public.family_member WHERE family_id=v_reuse AND rolle='partner')<>1+(CASE WHEN v_aeg_egen THEN 1 ELSE 0 END)
       OR (v_aeg_egen AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_reuse AND person_id=v_aeg_person AND rolle='partner'
                                        AND ordinal IS NOT DISTINCT FROM v_ordinal))
       OR (SELECT coalesce(array_agg(person_id ORDER BY person_id),'{}') FROM public.family_member WHERE family_id=v_reuse AND rolle='barn')
          IS DISTINCT FROM (SELECT coalesce(array_agg(x ORDER BY x),'{}') FROM unnest(v_barn_ids) x)
       OR (cardinality(v_barn_ids)>0 AND NOT EXISTS (
            SELECT 1 FROM private.interpretation_current ic WHERE ic.predicate='relation.child' AND ic.status='accepted'
               AND ic.decision_evidence->>'family_id'=v_reuse::text AND ic.decision_evidence->>'package_sha256'=v_pakke
               AND private.relation_binding_state_sha256(ic.id) IS NOT NULL)) THEN
      RAISE EXCEPTION 'FAMILY_CREATE_AFVIGER';
    END IF;
    v_receipt:=jsonb_build_object('status','genbrugt','family_id',v_reuse,'ordinal',v_ordinal,'born',jsonb_array_length(p_payload->'born'));
    INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
    VALUES (p_batch_id,p_element_id,'family_create',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
            private.reimport_canonical_json_sha256(v_receipt));
    RETURN v_receipt;
  END IF;

  -- Låse som udskudte_skriv: samme_som-mutationen er allerede taget først (B44); personrækkerne i stigende id, derefter familierækkerne.
  SELECT array_agg(x ORDER BY x) INTO v_alle FROM (SELECT DISTINCT unnest(v_alle) x) q;
  PERFORM private.lock_identity_people(v_alle);
  PERFORM private.lock_family_rows(v_alle);
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text) INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;

  -- Skrivningerne. Elementnøglen sættes først, så skrivelisten bærer den (B37b).
  PERFORM set_config('app.creation_import_element',p_element_id,true);
  INSERT INTO public.family(type) VALUES (CASE WHEN v_ordinal>0 THEN 'vielse' END) RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_forelder_person,'partner',NULLIF(v_ordinal,0));
  IF v_aeg_egen THEN
    INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_aeg_person,'partner',v_ordinal);
  END IF;
  FOR v_b IN SELECT value FROM jsonb_array_elements(v_born_rows) LOOP
    INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (v_fam,(v_b->>'person')::bigint,'barn',v_b->>'konfidens');
  END LOOP;
  -- En barnerække kan ramme barnets eksisterende fødselsfamilie (udskudt EXCLUDE): gør den umiddelbar, så fejlen er writerens egen.
  BEGIN
    SET CONSTRAINTS public.family_member_en_foedselsfamilie IMMEDIATE;
    SET CONSTRAINTS public.family_member_en_foedselsfamilie DEFERRED;
  EXCEPTION WHEN exclusion_violation THEN
    RAISE EXCEPTION 'FAMILY_CREATE_BARN_KONFLIKT';
  END;

  IF jsonb_array_length(p_payload->'born')>0 THEN
    -- Task 17: en genåbnet kørsel har sin egen nøgle; kørsel 1 beholder nøglen uændret. (Siden import-l1b-rester sletter fortrydelsen både den
    -- foreslåede version 1 og den accepterede, så nøglen er ikke længere nødvendig for at undgå et sammenstød.)
    v_key:=private.deterministic_uuid((jsonb_build_object('kind','boerneklausul','import_id',v_import.id,'element',p_element_id)
      ||CASE WHEN v_import.koersel>1 THEN jsonb_build_object('koersel',v_import.koersel) ELSE '{}'::jsonb END)::text);
    v_id:=gen_random_uuid();
    INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
      schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    VALUES (v_id,v_key,1,v_batch.source_id,NULL,'relation','relation.child',jsonb_build_object('ref',v_ref,'boern',v_boern),
            'boerneklausul-v1','deterministic',1,'proposed','boerneklausul-v1',v_forelder.created_run_id);
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_id,v_klausul,'supporting',1);
    INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
    VALUES (v_key,'principal',1,v_forelder.id,0,'relation_decision',p_batch_id);
    v_ny:=private.decide_interpretation_core(v_id,1,'accepted',
      jsonb_build_object('method','boerneklausul-v1','rule','boerneklausul-v1','family_id',v_fam,'package_sha256',v_pakke,
                         'batch_id',p_batch_id,'element_id',p_element_id),v_actor,v_actor_name);
    v_sha:=private.relation_binding_state_sha256(v_ny);
    IF v_sha IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_BINDING_UGYLDIG'; END IF;
    SELECT rule_version INTO v_rule_ver FROM private.interpretation_promotion_rule_current WHERE rule_key='relation-child-v1';
    INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,evidence,promoted_by,promoted_by_name)
    VALUES (v_ny,'relation-child-v1',v_rule_ver,NULL,'family',v_fam,
            jsonb_build_object('promotion_kind','structural_family','family_id',v_fam,'vielse_fact_id',NULL,'state_sha256',v_sha,
                               'preview_sha256',NULL,'supersedes_promotion_id',NULL),v_actor,v_actor_name);
  END IF;

  -- B37e: kvitteringen bærer ingen person-id; hændelsen er knyttet til forælderen (personsletningen finder den, S41a).
  v_receipt:=jsonb_build_object('status',v_status,'family_id',v_fam,'ordinal',v_ordinal,'born',jsonb_array_length(p_payload->'born'),
    'interpretation_id',v_ny);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'family_create',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_family_marriage(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_actor_name text; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_forelder private.source_persona%ROWTYPE; v_forelder_person bigint; v_ordinal integer; v_aeg private.source_persona%ROWTYPE; v_aeg_person bigint;
  v_vielse private.interpretation%ROWTYPE; v_occ uuid; v_pakke text; v_fam bigint; v_fam_antal integer; v_alle bigint[];
  v_prev jsonb; v_item jsonb; v_sha text; v_receipt jsonb; v_status text:='oprettet'; v_promotion text; v_har_aeg boolean; v_udskudt boolean;
  v_n_pr integer; v_n_pr_ok integer; v_q integer; v_q_alle integer;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (B44, »låseordenen i import-fortryd-l1b«): samme_som-advisory (P2) før change_set AE (P7), før al anden DML.
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^family_marriage:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF NOT private.family_marriage_payload_ok(p_element_id,p_payload,v_batch.source_id) THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG'; END IF;
  v_ordinal:=(p_payload->>'ordinal')::integer;
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'family_marriage' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'FAMILY_MARRIAGE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_GODKENDELSE_MANGLER'; END IF;
  v_pakke:=v_godkendelse.s3_pakke_sha256;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Hovedpersonen: importens egen persona med en accepteret identitetsbinding.
  SELECT * INTO v_forelder FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'foraelder_persona_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_forelder.id);
  SELECT canonical_person_id INTO v_forelder_person FROM private.source_persona_identity WHERE source_persona_id=v_forelder.id AND decision_status='accepted';
  IF v_forelder_person IS NULL THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UBUNDET'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_forelder_person);

  -- Familien fra element 1: skrivelistens family_create-element med samme hex, og den findes endnu.
  SELECT count(*),min((w.pk->>'id')::bigint) INTO v_fam_antal,v_fam
    FROM private.creation_import_write w
   WHERE w.import_id=v_import.id AND w.tabel='family' AND w.op='INSERT'
     AND w.element_id='family_create:'||substr(p_element_id,length('family_marriage:')+1)
     AND EXISTS (SELECT 1 FROM public.family f WHERE f.id=(w.pk->>'id')::bigint);
  IF v_fam_antal<>1 THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_FAMILIE_MANGLER'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_forelder_person AND rolle='partner' AND ordinal=v_ordinal) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_FAMILIE_HOVEDPERSON';
  END IF;

  -- Vielsen: den gældende version for netop denne nøgle, hovedpersonen som principal; skal være accepteret som familie af importen selv.
  SELECT ic.* INTO v_vielse FROM private.interpretation_current ic
    JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
   WHERE ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted') AND pr.source_persona_id=v_forelder.id
     AND private.import_vielse_noegle(ic.id)=p_payload->>'vielse_noegle';
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_VIELSE_UKENDT'; END IF;
  IF v_vielse.status<>'accepted' OR v_vielse.decision_evidence->>'rule' IS DISTINCT FROM 'familie-accept-v1'
     OR v_vielse.decision_evidence->>'package_sha256' IS DISTINCT FROM v_pakke
     OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import.id AND w.tabel='private.interpretation'
                      AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_vielse.id)) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_IKKE_ACCEPTERET';
  END IF;
  IF v_vielse.decision_evidence->>'family_id' IS DISTINCT FROM v_fam::text THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_ANDEN_FAMILIE'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.creation_import_disposition d
                  WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab' AND d.noegle=p_payload->>'vielse_noegle'
                    AND d.pakke_sha256=v_pakke AND d.vaerdi='{"valg":"familie"}'::jsonb) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_VIELSE_UDEN_FAMILIE';
  END IF;
  SELECT o.occurrence_id INTO v_occ FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
   WHERE io.interpretation_id=v_vielse.id AND io.evidence_role='supporting' AND io.ordinal=1;
  IF (SELECT mo.marriage_ordinal FROM private.relation_marriage_ordinals(v_occ) mo WHERE mo.interpretation_key=v_vielse.interpretation_key)
     IS DISTINCT FROM v_ordinal THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_ORDINAL';
  END IF;

  -- Ægtefællen: ægtefælle-part i netop denne vielse med en accepteret identitetsbinding.
  SELECT * INTO v_aeg FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'aegtefaelle_persona_key';
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UKENDT'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp WHERE sp.interpretation_key=v_vielse.interpretation_key
                    AND sp.party_role='spouse' AND sp.source_persona_id=v_aeg.id) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_IKKE_AEGTEFAELLE';
  END IF;
  SELECT canonical_person_id INTO v_aeg_person FROM private.source_persona_identity WHERE source_persona_id=v_aeg.id AND decision_status='accepted';
  IF v_aeg_person IS NULL THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UBUNDET'; END IF;
  IF v_aeg_person=v_forelder_person THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_IKKE_AEGTEFAELLE'; END IF;
  v_har_aeg:=EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_aeg_person AND rolle='partner' AND ordinal=v_ordinal);
  IF NOT v_har_aeg AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_aeg_person) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_AFVIGER';
  END IF;
  IF NOT v_har_aeg AND NOT public.person_offentlig(v_aeg_person) THEN
    PERFORM private.kraev_egen_person(v_import.id,v_aeg_person);       -- skjult prod-person: IMPORT_PERSON_FREMMED
  END IF;

  -- Genkørsel i en ny kørsel (B37n): først nu, efter alle kontroller; intet skrives, men resultatet skal være det samme som en førstegangskørsel.
  SELECT count(*) INTO v_n_pr FROM private.interpretation_promotion WHERE interpretation_id=v_vielse.id AND target_type='family' AND target_id=v_fam;
  v_sha:=private.relation_binding_state_sha256(v_vielse.id);
  SELECT count(*) INTO v_n_pr_ok FROM private.interpretation_promotion
   WHERE interpretation_id=v_vielse.id AND target_type='family' AND target_id=v_fam AND v_sha IS NOT NULL AND evidence->>'state_sha256'=v_sha;
  SELECT count(*) FILTER (WHERE u.status='forberedt'),count(*) INTO v_q,v_q_alle FROM private.creation_import_udskudt u
   WHERE u.import_id=v_import.id AND u.family_id=v_fam AND u.person_id=v_aeg_person AND u.interpretation_id=v_vielse.id AND u.ordinal=v_ordinal;
  IF v_n_pr>0 OR v_q_alle>0 THEN
    -- Genbrug kun for en forberedt køpost (M-2): en køpost i anden tilstand (skrevet, fjernet) er ikke »samme resultat«.
    IF NOT (  (v_har_aeg AND v_n_pr=1 AND v_n_pr_ok=1 AND v_q_alle=0)
           OR (NOT v_har_aeg AND v_n_pr=0 AND v_q=1 AND v_q_alle=1)) THEN
      RAISE EXCEPTION 'FAMILY_MARRIAGE_AFVIGER';
    END IF;
    v_promotion:=CASE WHEN v_har_aeg THEN 'skrevet' ELSE 'udskudt' END;
    v_receipt:=jsonb_build_object('status','genbrugt','family_id',v_fam,'ordinal',v_ordinal,'promotion',v_promotion,'interpretation_id',v_vielse.id);
    INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
    VALUES (p_batch_id,p_element_id,'family_marriage',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
            private.reimport_canonical_json_sha256(v_receipt));
    RETURN v_receipt;
  END IF;

  -- Låse som udskudte_skriv: samme_som-mutationen er allerede taget først (B44); personrækkerne i stigende id, derefter familierækkerne.
  v_alle:=ARRAY(SELECT DISTINCT x FROM unnest(ARRAY[v_forelder_person,v_aeg_person]) x ORDER BY x);
  PERFORM private.lock_identity_people(v_alle);
  PERFORM private.lock_family_rows(v_alle);
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text) INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;

  -- Skrivningerne. Elementnøglen sættes først, så skrivelisten bærer den.
  PERFORM set_config('app.creation_import_element',p_element_id,true);
  IF NOT v_har_aeg THEN
    v_udskudt:=private.udskyd_partner(v_fam,v_aeg_person,v_ordinal,NULL,v_vielse.id);
    IF NOT v_udskudt THEN
      INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_aeg_person,'partner',v_ordinal);
    END IF;
  ELSE
    v_udskudt:=false;
  END IF;
  IF v_udskudt THEN
    v_promotion:='udskudt';     -- promotionen skrives af udskudte_skriv ved aktiveringen, når partnerrækken står
  ELSE
    v_prev:=private.preview_relation_promotions(v_vielse.source_id,
      jsonb_build_array(jsonb_build_object('interpretation_id',v_vielse.id::text,'family_id',v_fam)),false);
    v_item:=v_prev->'items'->0;
    IF NOT coalesce((v_item->>'eligible')::boolean,false) THEN
      RAISE EXCEPTION 'FAMILY_MARRIAGE_PROMOTION_UGYLDIG' USING DETAIL=coalesce(v_item->>'reason_code','RELATION_PROMOTION_STRUCTURE_INVALID');
    END IF;
    INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,evidence,promoted_by,promoted_by_name)
    VALUES (v_vielse.id,v_item->>'rule_key',(v_item->>'rule_version')::integer,NULL,'family',v_fam,
            jsonb_build_object('promotion_kind','structural_family','family_id',v_fam,'vielse_fact_id',(v_item->>'vielse_fact_id')::bigint,
                               'state_sha256',v_item->>'state_sha256','preview_sha256',v_prev->>'preview_sha256',
                               'supersedes_promotion_id',v_item->>'supersedes_promotion_id'),v_actor,v_actor_name);
    v_promotion:='skrevet';
  END IF;

  -- B37e: kvitteringen bærer ingen person-id; hændelsen er knyttet til forælderen (personsletningen finder den, S41a).
  v_receipt:=jsonb_build_object('status',v_status,'family_id',v_fam,'ordinal',v_ordinal,'promotion',v_promotion,'interpretation_id',v_vielse.id);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'family_marriage',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION public.red_apply_reimport_import_activate(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_event record; v_personer bigint[]; v_n_person integer; v_n_slaegt integer; v_n_udskudt integer;
  r record; v_state jsonb; v_res jsonb; v_narr jsonb:='[]'::jsonb; v_cs bigint; v_receipt jsonb;
BEGIN
  v_import:=private.import_overgang_guard(p_batch_id,p_element_id,p_payload,'import_activate');
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'import_activate' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'IMPORT_AKTIVERING_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  PERFORM private.import_overgang_laas(v_import.id,'forberedt');
  PERFORM private.import_narrativer(v_import.id,true);
  PERFORM set_config('app.creation_import_element',p_element_id,true);
  v_personer:=private.import_personer(v_import.id);
  PERFORM set_config('app.change_set_id','',true);
  UPDATE public.person SET staged=false WHERE id=ANY(v_personer) AND staged IS DISTINCT FROM false;
  GET DIAGNOSTICS v_n_person=ROW_COUNT;
  UPDATE public.slaegt SET status='historical'
   WHERE id IN (SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
                 WHERE w.import_id=v_import.id AND w.tabel='slaegt' AND w.op='INSERT') AND status IS DISTINCT FROM 'historical';
  GET DIAGNOSTICS v_n_slaegt=ROW_COUNT;
  v_n_udskudt:=private.udskudte_skriv(v_import.id);
  FOR r IN SELECT * FROM private.import_narrativer(v_import.id,false) LOOP
    IF r.binding_status='published' THEN CONTINUE; END IF;
    IF r.binding_status<>'draft' THEN
      RAISE EXCEPTION 'IMPORT_AKTIVERING_NARRATIV_STATUS' USING DETAIL=format('narrativ %s: %s',r.narrative_id,r.binding_status);
    END IF;
    PERFORM set_config('app.change_set_id','',true);
    v_state:=private.narrative_record_state(r.person_id,r.source_id,r.record_key,false);
    v_res:=public.red_publicer_person_narrative_record(r.person_id,r.source_id,r.record_key,v_state->>'state_sha256');
    PERFORM set_config('app.change_set_id','',true);
    SELECT e.change_set_id INTO v_cs FROM private.narrative_publication_event e WHERE e.id=(v_res->>'event_id')::uuid;
    v_narr:=v_narr||jsonb_build_array(jsonb_build_object('narrative_id',r.narrative_id,'record_key',r.record_key,
      'event_id',v_res->>'event_id','state_sha256',v_res->>'state_sha256','change_set_id',v_cs));
  END LOOP;
  -- Task 17: fristens grundlag er den FØRSTE publicering (da linkene blev offentlige); en genaktivering efter skjul flytter den ikke.
  UPDATE private.creation_import SET status='publiceret',publiceret_at=coalesce(publiceret_at,clock_timestamp()),updated_at=clock_timestamp() WHERE id=v_import.id;
  v_receipt:=jsonb_build_object('status','publiceret','personer',v_n_person,'slaegter',v_n_slaegt,'udskudte',v_n_udskudt,'narrativer',v_narr);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'import_activate',p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
-- SYNK SLUT gamle kroppe

-- SYNK nye funktioner
DROP FUNCTION private.aegtefaelle_foedselsaar(text);
DROP FUNCTION private.aegtefaelle_navn(bigint,text);
DROP FUNCTION private.aegtefaelle_navn_har_titel(bigint,text);
DROP FUNCTION private.aegteskab_markoerer_klassisk(text);
DROP FUNCTION private.aegteskabsoverskrift(text);
DROP FUNCTION private.barn_ordinal_af_overskrift(jsonb,integer,text);
DROP FUNCTION private.barn_overskrift(bigint,text);
DROP FUNCTION private.doedsgrundlag_for_persona(uuid,jsonb);
DROP FUNCTION private.er_titelord(text);
DROP FUNCTION private.foedt_efter(text,integer);
DROP FUNCTION private.foraelder_vielser(uuid,uuid,text);
DROP FUNCTION private.i_aaben_parentes(text);
DROP FUNCTION private.import_doedskort_ok(uuid,jsonb,boolean);
DROP FUNCTION private.import_har_profilvalg(uuid,text[]);
DROP FUNCTION private.import_postens_person(bigint,text,text);
DROP FUNCTION private.import_vielse_konfidens(uuid,text);
DROP FUNCTION private.kildens_vielsesform(bigint);
DROP FUNCTION private.kraev_samme_person_mulig(uuid,jsonb);
DROP FUNCTION private.navn_uden_titel(text);
DROP FUNCTION private.person_from_persona_grundlag_v2(text,integer[],integer[],boolean,integer,integer);
DROP FUNCTION private.persona_liv_v2(uuid);
DROP FUNCTION private.relation_book_ordinal_klassisk(text);
DROP FUNCTION private.relation_child_ref_flok(text);
DROP FUNCTION private.samme_person_vaerdi_ok(text,jsonb,boolean);
DROP FUNCTION private.sikkert_aar(text);
DROP FUNCTION private.tvivl_i_parentes(text);
DROP FUNCTION private.uden_klammer(text);
DROP FUNCTION private.vielse_aar_klassisk(text);
DROP FUNCTION private.vielse_ja_flytter_barn(uuid,text);
DROP FUNCTION private.vielse_konfidens_ok(bigint,jsonb,jsonb);
DROP FUNCTION private.vielse_nummer_klassisk(text,text);
DROP FUNCTION private.vielse_senest(uuid);
DROP FUNCTION public.red_apply_reimport_samme_som(uuid,text,jsonb);
-- SYNK SLUT nye funktioner

ALTER TABLE private.relation_persona_profile DROP COLUMN vielsesform;
-- SYNK gamle regler
ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_art_check,
  ADD CONSTRAINT creation_import_disposition_art_check CHECK ((art = ANY (ARRAY['slaegt'::text, 'identitet'::text, 'hovedpost'::text, 'aegteskab'::text, 'prod_person'::text, 'uden_familie'::text, 'foraeldre_par'::text, 'doedsgrundlag'::text])));
ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_check,
  ADD CONSTRAINT creation_import_disposition_check CHECK (((person_id IS NULL) OR (art = ANY (ARRAY['identitet'::text, 'prod_person'::text]))));
ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check,
  ADD CONSTRAINT reimport_event_operation_check CHECK ((operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,fact_create,family_create,family_marriage,header_evidence,identity_rule,import_activate,import_godkendelse,import_hide,import_reverse,interpretation_accept,interpretation_proposal,koen_rule,legacy_migration,membership_create,person_create,person_from_persona,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,spouse_create,spouse_name,structure_create}'::text[])));
-- SYNK SLUT gamle regler
NOTIFY pgrst, 'reload schema';
