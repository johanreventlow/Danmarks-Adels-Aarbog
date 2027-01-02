// Lavet af tools/databasetyper/lav_typer.py ud fra schema.sql. Ret ikke i hånden; kør scriptet igen (#860 R39-22).
// Skemaet siger intet om, hvad der står i et JSON-felt, så indholdet kontrolleres ikke.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type Json = any;

export type Database = {
  public: {
    Tables: {
      assertion: {
        Row: { calendar: string | null; date_certainty: string | null; date_max: string | null; date_min: string | null; date_qualifier: string | null; date_raw: string | null; id: number; objekt_id: number | null; objekt_type: string | null; target_id: number; target_type: string; uforanderlig: boolean | null; vaerdi_tekst: string | null };
        Insert: { calendar?: string | null; date_certainty?: string | null; date_max?: string | null; date_min?: string | null; date_qualifier?: string | null; date_raw?: string | null; id?: number; objekt_id?: number | null; objekt_type?: string | null; target_id: number; target_type: string; uforanderlig?: boolean | null; vaerdi_tekst?: string | null };
        Update: { calendar?: string | null; date_certainty?: string | null; date_max?: string | null; date_min?: string | null; date_qualifier?: string | null; date_raw?: string | null; id?: number; objekt_id?: number | null; objekt_type?: string | null; target_id?: number; target_type?: string; uforanderlig?: boolean | null; vaerdi_tekst?: string | null };
        Relationships: [];
      };
      bookmark: {
        Row: { id: string; oprettet: string; person_id: number; user_id: string };
        Insert: { id?: string; oprettet?: string; person_id: number; user_id?: string };
        Update: { id?: string; oprettet?: string; person_id?: number; user_id?: string };
        Relationships: [{ foreignKeyName: "bookmark_person_id_fkey"; columns: ["person_id"]; isOneToOne: false; referencedRelation: "person"; referencedColumns: ["id"] }];
      };
      change_event: {
        Row: { change_set_id: number; efter: Json | null; foer: Json | null; id: number; op: string; row_pk: Json; seq: number; tabel: string };
        Insert: { change_set_id: number; efter?: Json | null; foer?: Json | null; id?: number; op: string; row_pk: Json; seq: number; tabel: string };
        Update: { change_set_id?: number; efter?: Json | null; foer?: Json | null; id?: number; op?: string; row_pk?: Json; seq?: number; tabel?: string };
        Relationships: [{ foreignKeyName: "change_event_change_set_id_fkey"; columns: ["change_set_id"]; isOneToOne: false; referencedRelation: "change_set"; referencedColumns: ["id"] }];
      };
      change_set: {
        Row: { actor_id: string | null; actor_navn: string | null; actor_rolle: string | null; created_at: string; handling_noegle: string | null; id: number; operation: string | null; renset_at: string | null; reverterer_id: number | null; subjekt_id: number | null; subjekt_synlighed: string | null; subjekt_type: string | null; summary: string | null };
        Insert: { actor_id?: string | null; actor_navn?: string | null; actor_rolle?: string | null; created_at?: string; handling_noegle?: string | null; id?: number; operation?: string | null; renset_at?: string | null; reverterer_id?: number | null; subjekt_id?: number | null; subjekt_synlighed?: string | null; subjekt_type?: string | null; summary?: string | null };
        Update: { actor_id?: string | null; actor_navn?: string | null; actor_rolle?: string | null; created_at?: string; handling_noegle?: string | null; id?: number; operation?: string | null; renset_at?: string | null; reverterer_id?: number | null; subjekt_id?: number | null; subjekt_synlighed?: string | null; subjekt_type?: string | null; summary?: string | null };
        Relationships: [{ foreignKeyName: "change_set_reverterer_id_fkey"; columns: ["reverterer_id"]; isOneToOne: false; referencedRelation: "change_set"; referencedColumns: ["id"] }];
      };
      citation: {
        Row: { assertion_id: number | null; citat_dato: string | null; citat_tekst: string | null; id: number; kvalitet: string | null; side: string | null; source_id: number | null; side_trykt: string | null };
        Insert: { assertion_id?: number | null; citat_dato?: string | null; citat_tekst?: string | null; id?: number; kvalitet?: string | null; side?: string | null; source_id?: number | null };
        Update: { assertion_id?: number | null; citat_dato?: string | null; citat_tekst?: string | null; id?: number; kvalitet?: string | null; side?: string | null; source_id?: number | null };
        Relationships: [{ foreignKeyName: "citation_assertion_id_fkey"; columns: ["assertion_id"]; isOneToOne: false; referencedRelation: "assertion"; referencedColumns: ["id"] }, { foreignKeyName: "citation_source_id_fkey"; columns: ["source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }];
      };
      coat_of_arms: {
        Row: { blasonering: string | null; id: number; note: string | null };
        Insert: { blasonering?: string | null; id?: number; note?: string | null };
        Update: { blasonering?: string | null; id?: number; note?: string | null };
        Relationships: [];
      };
      conclusion: {
        Row: { blaastemplet_af: string | null; blaastemplet_naar: string | null; id: number; status: string | null; target_id: number; target_type: string; valgt_assertion_id: number | null };
        Insert: { blaastemplet_af?: string | null; blaastemplet_naar?: string | null; id?: number; status?: string | null; target_id: number; target_type: string; valgt_assertion_id?: number | null };
        Update: { blaastemplet_af?: string | null; blaastemplet_naar?: string | null; id?: number; status?: string | null; target_id?: number; target_type?: string; valgt_assertion_id?: number | null };
        Relationships: [{ foreignKeyName: "conclusion_valgt_assertion_id_fkey"; columns: ["valgt_assertion_id"]; isOneToOne: false; referencedRelation: "assertion"; referencedColumns: ["id"] }];
      };
      entity_description: {
        Row: { created_at: string; created_by: string | null; id: number; kind: string; language_code: string; privat: boolean; status: string; subjekt_id: number; subjekt_type: string; tekst: string; version: number };
        Insert: { created_at?: string; created_by?: string | null; id?: number; kind: string; language_code?: string; privat?: boolean; status?: string; subjekt_id: number; subjekt_type: string; tekst: string; version?: number };
        Update: { created_at?: string; created_by?: string | null; id?: number; kind?: string; language_code?: string; privat?: boolean; status?: string; subjekt_id?: number; subjekt_type?: string; tekst?: string; version?: number };
        Relationships: [];
      };
      estate: {
        Row: { godssted_id: number | null; id: number; navn: string | null; slags: string | null; sted_id: number | null };
        Insert: { godssted_id?: number | null; id?: number; navn?: string | null; slags?: string | null; sted_id?: number | null };
        Update: { godssted_id?: number | null; id?: number; navn?: string | null; slags?: string | null; sted_id?: number | null };
        Relationships: [{ foreignKeyName: "estate_godssted_id_fkey"; columns: ["godssted_id"]; isOneToOne: false; referencedRelation: "place"; referencedColumns: ["id"] }, { foreignKeyName: "estate_sted_id_fkey"; columns: ["sted_id"]; isOneToOne: false; referencedRelation: "place"; referencedColumns: ["id"] }];
      };
      fact: {
        Row: { faktatype: string; id: number; sted_id: number | null; subjekt_id: number; subjekt_type: string };
        Insert: { faktatype: string; id?: number; sted_id?: number | null; subjekt_id: number; subjekt_type: string };
        Update: { faktatype?: string; id?: number; sted_id?: number | null; subjekt_id?: number; subjekt_type?: string };
        Relationships: [{ foreignKeyName: "fact_sted_id_fkey"; columns: ["sted_id"]; isOneToOne: false; referencedRelation: "place"; referencedColumns: ["id"] }];
      };
      fact_stedform: {
        Row: { fact_id: number; navneform_id: number };
        Insert: { fact_id: number; navneform_id: number };
        Update: { fact_id?: number; navneform_id?: number };
        Relationships: [{ foreignKeyName: "fact_stedform_fact_id_fkey"; columns: ["fact_id"]; isOneToOne: true; referencedRelation: "fact"; referencedColumns: ["id"] }, { foreignKeyName: "fact_stedform_navneform_id_fkey"; columns: ["navneform_id"]; isOneToOne: false; referencedRelation: "place_navneform"; referencedColumns: ["id"] }];
      };
      family: {
        Row: { id: number; type: string | null };
        Insert: { id?: number; type?: string | null };
        Update: { id?: number; type?: string | null };
        Relationships: [];
      };
      family_member: {
        Row: { family_id: number; konfidens: string | null; ordinal: number | null; person_id: number; rolle: string };
        Insert: { family_id: number; konfidens?: string | null; ordinal?: number | null; person_id: number; rolle: string };
        Update: { family_id?: number; konfidens?: string | null; ordinal?: number | null; person_id?: number; rolle?: string };
        Relationships: [{ foreignKeyName: "family_member_family_id_fkey"; columns: ["family_id"]; isOneToOne: false; referencedRelation: "family"; referencedColumns: ["id"] }, { foreignKeyName: "family_member_person_id_fkey"; columns: ["person_id"]; isOneToOne: false; referencedRelation: "person"; referencedColumns: ["id"] }];
      };
      feed_pin: {
        Row: { handling: string; id: number; kort_noegle: string; oprettet_af: string; oprettet_naar: string };
        Insert: { handling: string; id?: number; kort_noegle: string; oprettet_af?: string; oprettet_naar?: string };
        Update: { handling?: string; id?: number; kort_noegle?: string; oprettet_af?: string; oprettet_naar?: string };
        Relationships: [];
      };
      haendelse: {
        Row: { date_max: string | null; date_min: string | null; date_qualifier: string | null; date_raw: string | null; fact_id: number | null; feed_status: string; id: number; kategori: string | null; klausul: string; narrative_id: number; noegle: string; pass_version: string | null; relation_id: number | null; span_laengde: number | null; span_start: number | null; subjekt_id: number; subjekt_type: string };
        Insert: { date_max?: string | null; date_min?: string | null; date_qualifier?: string | null; date_raw?: string | null; fact_id?: number | null; feed_status?: string; id?: number; kategori?: string | null; klausul: string; narrative_id: number; noegle: string; pass_version?: string | null; relation_id?: number | null; span_laengde?: number | null; span_start?: number | null; subjekt_id: number; subjekt_type: string };
        Update: { date_max?: string | null; date_min?: string | null; date_qualifier?: string | null; date_raw?: string | null; fact_id?: number | null; feed_status?: string; id?: number; kategori?: string | null; klausul?: string; narrative_id?: number; noegle?: string; pass_version?: string | null; relation_id?: number | null; span_laengde?: number | null; span_start?: number | null; subjekt_id?: number; subjekt_type?: string };
        Relationships: [{ foreignKeyName: "haendelse_fact_id_fkey"; columns: ["fact_id"]; isOneToOne: false; referencedRelation: "fact"; referencedColumns: ["id"] }, { foreignKeyName: "haendelse_narrative_id_fkey"; columns: ["narrative_id"]; isOneToOne: false; referencedRelation: "narrative"; referencedColumns: ["id"] }, { foreignKeyName: "haendelse_relation_id_fkey"; columns: ["relation_id"]; isOneToOne: false; referencedRelation: "relation"; referencedColumns: ["id"] }];
      };
      historical_event: {
        Row: { id: number; navn: string | null };
        Insert: { id?: number; navn?: string | null };
        Update: { id?: number; navn?: string | null };
        Relationships: [];
      };
      import_korrektion: {
        Row: { actor_id: string | null; actor_navn: string | null; felt: string; id: number; import_key: string; importeret: Json; input_fingerprint: string; korrigeret: Json | null; opdateret_at: string; oprettet_at: string; record_key: string; status: string };
        Insert: { actor_id?: string | null; actor_navn?: string | null; felt: string; id?: number; import_key: string; importeret: Json; input_fingerprint: string; korrigeret?: Json | null; opdateret_at?: string; oprettet_at?: string; record_key: string; status: string };
        Update: { actor_id?: string | null; actor_navn?: string | null; felt?: string; id?: number; import_key?: string; importeret?: Json; input_fingerprint?: string; korrigeret?: Json | null; opdateret_at?: string; oprettet_at?: string; record_key?: string; status?: string };
        Relationships: [];
      };
      lineage: {
        Row: { canonical_label: string | null; id: number; kode: string | null; navn: string; parent_lineage_id: number | null; presens_kode: string | null; slaegt_id: number | null; slaegtsnavn: string | null; source_id: number | null; status: string | null };
        Insert: { canonical_label?: string | null; id?: number; kode?: string | null; navn: string; parent_lineage_id?: number | null; presens_kode?: string | null; slaegt_id?: number | null; slaegtsnavn?: string | null; source_id?: number | null; status?: string | null };
        Update: { canonical_label?: string | null; id?: number; kode?: string | null; navn?: string; parent_lineage_id?: number | null; presens_kode?: string | null; slaegt_id?: number | null; slaegtsnavn?: string | null; source_id?: number | null; status?: string | null };
        Relationships: [{ foreignKeyName: "lineage_parent_lineage_id_fkey"; columns: ["parent_lineage_id"]; isOneToOne: false; referencedRelation: "lineage"; referencedColumns: ["id"] }, { foreignKeyName: "lineage_slaegt_id_fkey"; columns: ["slaegt_id"]; isOneToOne: false; referencedRelation: "slaegt"; referencedColumns: ["id"] }, { foreignKeyName: "lineage_source_id_fkey"; columns: ["source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }];
      };
      lineage_scheme: {
        Row: { created_at: string; id: number; kind: string; label: string; slaegt_id: number; source_id: number | null };
        Insert: { created_at?: string; id?: number; kind: string; label: string; slaegt_id: number; source_id?: number | null };
        Update: { created_at?: string; id?: number; kind?: string; label?: string; slaegt_id?: number; source_id?: number | null };
        Relationships: [{ foreignKeyName: "lineage_scheme_slaegt_id_fkey"; columns: ["slaegt_id"]; isOneToOne: false; referencedRelation: "slaegt"; referencedColumns: ["id"] }, { foreignKeyName: "lineage_scheme_source_id_fkey"; columns: ["source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }];
      };
      lineage_scheme_entry: {
        Row: { code: string; created_at: string; id: number; label: string; scheme_id: number; slaegt_id: number; sort_order: number };
        Insert: { code: string; created_at?: string; id?: number; label: string; scheme_id: number; slaegt_id: number; sort_order: number };
        Update: { code?: string; created_at?: string; id?: number; label?: string; scheme_id?: number; slaegt_id?: number; sort_order?: number };
        Relationships: [{ foreignKeyName: "lineage_scheme_entry_scheme_slaegt_fkey"; columns: ["scheme_id", "slaegt_id"]; isOneToOne: false; referencedRelation: "lineage_scheme"; referencedColumns: ["id", "slaegt_id"] }];
      };
      lineage_scheme_entry_lineage: {
        Row: { created_at: string; entry_id: number; lineage_id: number; relation_kind: string; slaegt_id: number };
        Insert: { created_at?: string; entry_id: number; lineage_id: number; relation_kind: string; slaegt_id: number };
        Update: { created_at?: string; entry_id?: number; lineage_id?: number; relation_kind?: string; slaegt_id?: number };
        Relationships: [{ foreignKeyName: "lineage_scheme_entry_lineage_entry_slaegt_fkey"; columns: ["entry_id", "slaegt_id"]; isOneToOne: false; referencedRelation: "lineage_scheme_entry"; referencedColumns: ["id", "slaegt_id"] }, { foreignKeyName: "lineage_scheme_entry_lineage_lineage_slaegt_fkey"; columns: ["lineage_id", "slaegt_id"]; isOneToOne: false; referencedRelation: "lineage"; referencedColumns: ["id", "slaegt_id"] }];
      };
      media: {
        Row: { bredde: number | null; bucket: string; byte_size: number | null; created_at: string | null; datering: string | null; hoejde: number | null; id: number; kunstner: string | null; maa_publiceres: boolean; mime_type: string | null; original_filnavn: string | null; rettigheder_status: string; sha256: string | null; slags: string | null; storage_path: string | null; titel: string | null; upload_status: string };
        Insert: { bredde?: number | null; bucket?: string; byte_size?: number | null; created_at?: string | null; datering?: string | null; hoejde?: number | null; id?: number; kunstner?: string | null; maa_publiceres?: boolean; mime_type?: string | null; original_filnavn?: string | null; rettigheder_status?: string; sha256?: string | null; slags?: string | null; storage_path?: string | null; titel?: string | null; upload_status?: string };
        Update: { bredde?: number | null; bucket?: string; byte_size?: number | null; created_at?: string | null; datering?: string | null; hoejde?: number | null; id?: number; kunstner?: string | null; maa_publiceres?: boolean; mime_type?: string | null; original_filnavn?: string | null; rettigheder_status?: string; sha256?: string | null; slags?: string | null; storage_path?: string | null; titel?: string | null; upload_status?: string };
        Relationships: [];
      };
      media_variant: {
        Row: { bredde: number | null; byte_size: number | null; hoejde: number | null; id: number; media_id: number; mime_type: string | null; storage_path: string; tier: string };
        Insert: { bredde?: number | null; byte_size?: number | null; hoejde?: number | null; id?: number; media_id: number; mime_type?: string | null; storage_path: string; tier: string };
        Update: { bredde?: number | null; byte_size?: number | null; hoejde?: number | null; id?: number; media_id?: number; mime_type?: string | null; storage_path?: string; tier?: string };
        Relationships: [{ foreignKeyName: "media_variant_media_id_fkey"; columns: ["media_id"]; isOneToOne: false; referencedRelation: "media"; referencedColumns: ["id"] }];
      };
      narrative: {
        Row: { id: number; privat: boolean | null; side: string | null; source_id: number | null; subjekt_id: number; subjekt_type: string; tekst: string };
        Insert: { id?: number; privat?: boolean | null; side?: string | null; source_id?: number | null; subjekt_id: number; subjekt_type: string; tekst: string };
        Update: { id?: number; privat?: boolean | null; side?: string | null; source_id?: number | null; subjekt_id?: number; subjekt_type?: string; tekst?: string };
        Relationships: [{ foreignKeyName: "narrative_source_id_fkey"; columns: ["source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }];
      };
      note: {
        Row: { id: number; indhold: string | null; privat: boolean | null; target_id: number; target_type: string };
        Insert: { id?: number; indhold?: string | null; privat?: boolean | null; target_id: number; target_type: string };
        Update: { id?: number; indhold?: string | null; privat?: boolean | null; target_id?: number; target_type?: string };
        Relationships: [];
      };
      organisation: {
        Row: { id: number; navn: string | null; slags: string | null };
        Insert: { id?: number; navn?: string | null; slags?: string | null };
        Update: { id?: number; navn?: string | null; slags?: string | null };
        Relationships: [];
      };
      paastand_korrektion: {
        Row: { actor_id: string | null; actor_navn: string | null; assertion_id: number; change_set_id: number; efter: Json; foer: Json; grund: string; id: number; interpretation_id: string | null; oprettet_at: string };
        Insert: { actor_id?: string | null; actor_navn?: string | null; assertion_id: number; change_set_id: number; efter: Json; foer: Json; grund: string; id?: number; interpretation_id?: string | null; oprettet_at?: string };
        Update: { actor_id?: string | null; actor_navn?: string | null; assertion_id?: number; change_set_id?: number; efter?: Json; foer?: Json; grund?: string; id?: number; interpretation_id?: string | null; oprettet_at?: string };
        Relationships: [{ foreignKeyName: "paastand_korrektion_change_set_fkey"; columns: ["change_set_id"]; isOneToOne: false; referencedRelation: "change_set"; referencedColumns: ["id"] }];
      };
      person: {
        Row: { id: number; koen: string | null; levende: boolean | null; privat: boolean | null; staged: boolean | null; status: string | null; visning_doed: string | null; visning_efternavn: string | null; visning_floruit: string | null; visning_foedt: string | null; visning_fuldt_navn: string | null; visning_navn: string | null; visning_titel: string | null };
        Insert: { id?: number; koen?: string | null; levende?: boolean | null; privat?: boolean | null; staged?: boolean | null; status?: string | null; visning_doed?: string | null; visning_efternavn?: string | null; visning_floruit?: string | null; visning_foedt?: string | null; visning_fuldt_navn?: string | null; visning_navn?: string | null; visning_titel?: string | null };
        Update: { id?: number; koen?: string | null; levende?: boolean | null; privat?: boolean | null; staged?: boolean | null; status?: string | null; visning_doed?: string | null; visning_efternavn?: string | null; visning_floruit?: string | null; visning_foedt?: string | null; visning_fuldt_navn?: string | null; visning_navn?: string | null; visning_titel?: string | null };
        Relationships: [];
      };
      person_external_id: {
        Row: { kuld: string | null; linje: string | null; nr: number | null; person_id: number; record_key: string | null; slaegtled_gennem: number | null; slaegtled_lokal: number | null; source_id: number };
        Insert: { kuld?: string | null; linje?: string | null; nr?: number | null; person_id: number; record_key?: string | null; slaegtled_gennem?: number | null; slaegtled_lokal?: number | null; source_id: number };
        Update: { kuld?: string | null; linje?: string | null; nr?: number | null; person_id?: number; record_key?: string | null; slaegtled_gennem?: number | null; slaegtled_lokal?: number | null; source_id?: number };
        Relationships: [{ foreignKeyName: "person_external_id_person_id_fkey"; columns: ["person_id"]; isOneToOne: false; referencedRelation: "person"; referencedColumns: ["id"] }, { foreignKeyName: "person_external_id_source_id_fkey"; columns: ["source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }];
      };
      person_lineage_membership: {
        Row: { created_at: string; lineage_id: number; person_id: number; role: string; source_basis: Json; valid_from: string | null; valid_to: string | null };
        Insert: { created_at?: string; lineage_id: number; person_id: number; role: string; source_basis?: Json; valid_from?: string | null; valid_to?: string | null };
        Update: { created_at?: string; lineage_id?: number; person_id?: number; role?: string; source_basis?: Json; valid_from?: string | null; valid_to?: string | null };
        Relationships: [{ foreignKeyName: "person_lineage_membership_lineage_id_fkey"; columns: ["lineage_id"]; isOneToOne: false; referencedRelation: "lineage"; referencedColumns: ["id"] }, { foreignKeyName: "person_lineage_membership_person_id_fkey"; columns: ["person_id"]; isOneToOne: false; referencedRelation: "person"; referencedColumns: ["id"] }];
      };
      person_slaegt_membership: {
        Row: { created_at: string; membership_kind: string; person_id: number; slaegt_id: number; source_basis: Json };
        Insert: { created_at?: string; membership_kind: string; person_id: number; slaegt_id: number; source_basis?: Json };
        Update: { created_at?: string; membership_kind?: string; person_id?: number; slaegt_id?: number; source_basis?: Json };
        Relationships: [{ foreignKeyName: "person_slaegt_membership_person_id_fkey"; columns: ["person_id"]; isOneToOne: false; referencedRelation: "person"; referencedColumns: ["id"] }, { foreignKeyName: "person_slaegt_membership_slaegt_id_fkey"; columns: ["slaegt_id"]; isOneToOne: false; referencedRelation: "slaegt"; referencedColumns: ["id"] }];
      };
      place: {
        Row: { id: number; koord_kilde: string | null; koord_sikkerhed: string | null; lat: number | null; lon: number | null; navn: string | null; parent_id: number | null; type: string | null; wikidata_qid: string | null };
        Insert: { id?: number; koord_kilde?: string | null; koord_sikkerhed?: string | null; lat?: number | null; lon?: number | null; navn?: string | null; parent_id?: number | null; type?: string | null; wikidata_qid?: string | null };
        Update: { id?: number; koord_kilde?: string | null; koord_sikkerhed?: string | null; lat?: number | null; lon?: number | null; navn?: string | null; parent_id?: number | null; type?: string | null; wikidata_qid?: string | null };
        Relationships: [];
      };
      place_navneform: {
        Row: { detalje: string | null; detalje_redaktion: boolean; id: number; navneform: string; oprindelse: string; opslag: boolean; place_id: number };
        Insert: { detalje?: string | null; detalje_redaktion?: boolean; id?: number; navneform: string; oprindelse: string; opslag?: boolean; place_id: number };
        Update: { detalje?: string | null; detalje_redaktion?: boolean; id?: number; navneform?: string; oprindelse?: string; opslag?: boolean; place_id?: number };
        Relationships: [{ foreignKeyName: "place_navneform_place_id_fkey"; columns: ["place_id"]; isOneToOne: false; referencedRelation: "place"; referencedColumns: ["id"] }];
      };
      profiles: {
        Row: { email: string | null; id: string; navn: string | null; reventlow_person_id: number | null; rolle: string };
        Insert: { email?: string | null; id: string; navn?: string | null; reventlow_person_id?: number | null; rolle?: string };
        Update: { email?: string | null; id?: string; navn?: string | null; reventlow_person_id?: number | null; rolle?: string };
        Relationships: [{ foreignKeyName: "profiles_reventlow_person_id_fkey"; columns: ["reventlow_person_id"]; isOneToOne: false; referencedRelation: "person"; referencedColumns: ["id"] }];
      };
      relation: {
        Row: { ejerperiode_end_max: string | null; ejerperiode_end_min: string | null; ejerperiode_start_max: string | null; ejerperiode_start_min: string | null; ejerperiode_type: string | null; end_max: string | null; end_min: string | null; erhvervelsesmaade: string | null; id: number; konfidens: string | null; kvalifikator: Json | null; objekt_id: number; objekt_type: string; period_type: string | null; periode_raw: string | null; rolle: string; start_max: string | null; start_min: string | null; subjekt_id: number; subjekt_type: string };
        Insert: { ejerperiode_end_max?: string | null; ejerperiode_end_min?: string | null; ejerperiode_start_max?: string | null; ejerperiode_start_min?: string | null; ejerperiode_type?: string | null; end_max?: string | null; end_min?: string | null; erhvervelsesmaade?: string | null; id?: number; konfidens?: string | null; kvalifikator?: Json | null; objekt_id: number; objekt_type: string; period_type?: string | null; periode_raw?: string | null; rolle: string; start_max?: string | null; start_min?: string | null; subjekt_id: number; subjekt_type: string };
        Update: { ejerperiode_end_max?: string | null; ejerperiode_end_min?: string | null; ejerperiode_start_max?: string | null; ejerperiode_start_min?: string | null; ejerperiode_type?: string | null; end_max?: string | null; end_min?: string | null; erhvervelsesmaade?: string | null; id?: number; konfidens?: string | null; kvalifikator?: Json | null; objekt_id?: number; objekt_type?: string; period_type?: string | null; periode_raw?: string | null; rolle?: string; start_max?: string | null; start_min?: string | null; subjekt_id?: number; subjekt_type?: string };
        Relationships: [];
      };
      repository: {
        Row: { adresse: string | null; id: number; navn: string };
        Insert: { adresse?: string | null; id?: number; navn: string };
        Update: { adresse?: string | null; id?: number; navn?: string };
        Relationships: [];
      };
      slaegt: {
        Row: { created_at: string; id: number; navn: string; slug: string; sorteringsnavn: string; status: string };
        Insert: { created_at?: string; id?: number; navn: string; slug: string; sorteringsnavn: string; status?: string };
        Update: { created_at?: string; id?: number; navn?: string; slug?: string; sorteringsnavn?: string; status?: string };
        Relationships: [];
      };
      slaegtsnavn_karantaene: {
        Row: { n_distinct: number; noteret_at: string; person_id: number };
        Insert: { n_distinct: number; noteret_at?: string; person_id: number };
        Update: { n_distinct?: number; noteret_at?: string; person_id?: number };
        Relationships: [{ foreignKeyName: "slaegtsnavn_karantaene_person_id_fkey"; columns: ["person_id"]; isOneToOne: true; referencedRelation: "person"; referencedColumns: ["id"] }];
      };
      source: {
        Row: { aar: number | null; ekstern: boolean | null; id: number; import_key: string | null; repository_id: number | null; sidekort: Json | null; slags: string | null; titel: string | null; udgave: string | null };
        Insert: { aar?: number | null; ekstern?: boolean | null; id?: number; import_key?: string | null; repository_id?: number | null; sidekort?: Json | null; slags?: string | null; titel?: string | null; udgave?: string | null };
        Update: { aar?: number | null; ekstern?: boolean | null; id?: number; import_key?: string | null; repository_id?: number | null; sidekort?: Json | null; slags?: string | null; titel?: string | null; udgave?: string | null };
        Relationships: [{ foreignKeyName: "source_repository_id_fkey"; columns: ["repository_id"]; isOneToOne: false; referencedRelation: "repository"; referencedColumns: ["id"] }];
      };
      story: {
        Row: { date_max: string | null; date_min: string | null; date_qualifier: string | null; date_raw: string | null; fact_id: number | null; godkendt_af: string | null; godkendt_naar: string | null; haendelse_id: number | null; historical_event_id: number | null; id: number; llm_model: string | null; llm_naar: string | null; llm_promptversion: string | null; oprindelse: string; privat: boolean; publiceret_dato: string | null; relation_id: number | null; skabt_af: string; status: string; subjekt_id: number; subjekt_type: string; tekst: string; titel: string | null };
        Insert: { date_max?: string | null; date_min?: string | null; date_qualifier?: string | null; date_raw?: string | null; fact_id?: number | null; godkendt_af?: string | null; godkendt_naar?: string | null; haendelse_id?: number | null; historical_event_id?: number | null; id?: number; llm_model?: string | null; llm_naar?: string | null; llm_promptversion?: string | null; oprindelse?: string; privat?: boolean; publiceret_dato?: string | null; relation_id?: number | null; skabt_af?: string; status?: string; subjekt_id: number; subjekt_type: string; tekst: string; titel?: string | null };
        Update: { date_max?: string | null; date_min?: string | null; date_qualifier?: string | null; date_raw?: string | null; fact_id?: number | null; godkendt_af?: string | null; godkendt_naar?: string | null; haendelse_id?: number | null; historical_event_id?: number | null; id?: number; llm_model?: string | null; llm_naar?: string | null; llm_promptversion?: string | null; oprindelse?: string; privat?: boolean; publiceret_dato?: string | null; relation_id?: number | null; skabt_af?: string; status?: string; subjekt_id?: number; subjekt_type?: string; tekst?: string; titel?: string | null };
        Relationships: [{ foreignKeyName: "story_fact_id_fkey"; columns: ["fact_id"]; isOneToOne: false; referencedRelation: "fact"; referencedColumns: ["id"] }, { foreignKeyName: "story_haendelse_id_fkey"; columns: ["haendelse_id"]; isOneToOne: false; referencedRelation: "haendelse"; referencedColumns: ["id"] }, { foreignKeyName: "story_historical_event_id_fkey"; columns: ["historical_event_id"]; isOneToOne: false; referencedRelation: "historical_event"; referencedColumns: ["id"] }, { foreignKeyName: "story_relation_id_fkey"; columns: ["relation_id"]; isOneToOne: false; referencedRelation: "relation"; referencedColumns: ["id"] }];
      };
      story_kilde: {
        Row: { id: number; side: string | null; source_id: number; story_id: number };
        Insert: { id?: number; side?: string | null; source_id: number; story_id: number };
        Update: { id?: number; side?: string | null; source_id?: number; story_id?: number };
        Relationships: [{ foreignKeyName: "story_kilde_source_id_fkey"; columns: ["source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }, { foreignKeyName: "story_kilde_story_id_fkey"; columns: ["story_id"]; isOneToOne: false; referencedRelation: "story"; referencedColumns: ["id"] }];
      };
      suggestion: {
        Row: { art: string | null; created_at: string; felt: string | null; forslagsstiller: string | null; id: number; kilde_fritekst: string | null; kilde_source_id: number | null; note: string | null; payload: Json | null; status: string; subjekt_id: number | null; subjekt_type: string | null; vaerdi: string | null };
        Insert: { art?: string | null; created_at?: string; felt?: string | null; forslagsstiller?: string | null; id?: number; kilde_fritekst?: string | null; kilde_source_id?: number | null; note?: string | null; payload?: Json | null; status?: string; subjekt_id?: number | null; subjekt_type?: string | null; vaerdi?: string | null };
        Update: { art?: string | null; created_at?: string; felt?: string | null; forslagsstiller?: string | null; id?: number; kilde_fritekst?: string | null; kilde_source_id?: number | null; note?: string | null; payload?: Json | null; status?: string; subjekt_id?: number | null; subjekt_type?: string | null; vaerdi?: string | null };
        Relationships: [{ foreignKeyName: "suggestion_kilde_source_id_fkey"; columns: ["kilde_source_id"]; isOneToOne: false; referencedRelation: "source"; referencedColumns: ["id"] }];
      };
      text_mention: {
        Row: { kilde_id: number; kilde_type: string; maal_id: number; maal_type: string };
        Insert: { kilde_id: number; kilde_type: string; maal_id: number; maal_type: string };
        Update: { kilde_id?: number; kilde_type?: string; maal_id?: number; maal_type?: string };
        Relationships: [];
      };
      version_pk_registry: {
        Row: { pk_cols: string[]; skip_cols: string[]; tabel: string };
        Insert: { pk_cols: string[]; skip_cols?: string[]; tabel: string };
        Update: { pk_cols?: string[]; skip_cols?: string[]; tabel?: string };
        Relationships: [];
      };
      vocab: {
        Row: { code: string; label: string; scheme: string };
        Insert: { code: string; label: string; scheme: string };
        Update: { code?: string; label?: string; scheme?: string };
        Relationships: [];
      };
    };
    Views: {
      fact_steddetalje: {
        Row: { detalje: string | null; fact_id: number | null };
        Relationships: [];
      };
      person_source_coordinate_legacy: {
        Row: { generation_global: number | null; generation_local: number | null; kuld_label: string | null; legacy_line_code: string | null; person_id: number | null; printed_number: number | null; provenance_kind: string | null; source_id: number | null };
        Relationships: [];
      };
      red_doede_links: {
        Row: { kilde_id: number | null; kilde_type: string | null; maal_id: number | null; maal_type: string | null };
        Relationships: [];
      };
      red_foraeldre_konflikt: {
        Row: { antal_familier: number | null; antal_paastande: number | null; fact_id: number | null; person_id: number | null; status: string | null };
        Relationships: [];
      };
      red_konflikt: {
        Row: { antal_oplysninger: number | null; antal_vaerdier: number | null; fact_id: number | null; faktatype: string | null; person_id: number | null };
        Relationships: [];
      };
    };
    Functions: {
      current_rolle: { Args: Record<string, never>; Returns: string };
      entitet_offentlig: { Args: { p_type: string | null; p_id: number | string | null }; Returns: boolean };
      hist_events: { Args: { p_change_set_id: number | string | null }; Returns: Database['public']['Tables']['change_event']['Row'][] };
      hist_for_subjekt: { Args: { p_type: string | null; p_id: number | string | null }; Returns: Database['public']['Tables']['change_set']['Row'][] };
      hist_for_subjekter: { Args: { p_type: string | null; p_ids: (number | string)[] | null }; Returns: Database['public']['Tables']['change_set']['Row'][] };
      lineage_ancestors: { Args: { p_lineage_id: number | string | null }; Returns: number[] };
      lineage_descendants: { Args: { p_lineage_id: number | string | null }; Returns: number[] };
      lineage_effective_slaegtsnavn: { Args: { p_lineage_id: number | string | null }; Returns: string };
      media_object_synlig_anon: { Args: { p_name: string | null }; Returns: boolean };
      media_synlig_anon: { Args: { mid: number | string | null }; Returns: boolean };
      narrative_record_contract_version: { Args: Record<string, never>; Returns: number };
      person_daa_narrative_publication_allowed: { Args: { p_narrative_id: number | string | null }; Returns: boolean };
      person_offentlig: { Args: { pid: number | string | null }; Returns: boolean };
      public_ane_kreds: { Args: { p_person_ids: (number | string)[] | null }; Returns: Json };
      public_besiddelse_slaegter: { Args: Record<string, never>; Returns: Json };
      public_family_sources: { Args: { p_family_ids: (number | string)[] | null }; Returns: { family_id: number; slags: string; counterpart_person_id: number; source_record_ref: string; source_label: string; record_label: string; citation_label: string }[] };
      public_haendelse_feed: { Args: { p_fortsaet?: string | null; p_max_narrativer?: number | string | null; p_max_raekker?: number | string | null }; Returns: Json };
      public_navneliste: { Args: { p_del: number | string | null }; Returns: Json };
      public_person_bio_source_versions: { Args: { p_person_ids: (number | string)[] | null }; Returns: { person_id: number; record_ref: string; source_label: string; record_label: string; narrative_text: string; citation_label: string; provenance_kind: string }[] };
      public_person_bio_source_versions_v2: { Args: { p_person_ids: (number | string)[] | null }; Returns: { person_id: number; source_id: number; source_year: number; record_order: number; source_record_ref: string; source_label: string; record_label: string; narrative_text: string; citation_label: string; provenance_kind: string }[] };
      public_person_facts: { Args: { p_person_ids: (number | string)[] | null }; Returns: { person_id: number; fact_id: number; faktatype: string; conclusion_status: string; assertion_id: number; chosen: boolean; vaerdi_tekst: string; date_raw: string; date_min: string; date_max: string; date_qualifier: string; date_certainty: string; source_id: number; source_label: string; side: string; record_ref: string; record_label: string; citation_label: string; udgavens_ord: boolean }[] };
      public_person_koordinater_for: { Args: { p_person_ids: (number | string)[] | null }; Returns: { person_id: number; source_id: number; legacy_line_code: string; printed_number: number; printed_number_label: string; generation_local: number; generation_global: number; kuld_label: string; provenance_kind: string; printed_page: string }[] };
      public_person_kreds: { Args: { p_person_id: number | string | null }; Returns: Json };
      public_person_source_coordinates: { Args: Record<string, never>; Returns: { person_id: number; source_id: number; legacy_line_code: string; printed_number: number; printed_number_label: string; generation_local: number; generation_global: number; kuld_label: string; provenance_kind: string; printed_page: string }[] };
      public_person_source_coordinates_samlet: { Args: Record<string, never>; Returns: Json };
      public_personvaaben: { Args: Record<string, never>; Returns: Json };
      public_slaegt_familier: { Args: Record<string, never>; Returns: Json };
      public_slaegt_personer: { Args: Record<string, never>; Returns: Json };
      public_slaegt_udsnit: { Args: { p_slaegt_id?: number | string | null; p_person_id?: number | string | null }; Returns: Json };
      public_slaegt_udsnit_grundlag: { Args: { p_slaegt_id: number | string | null; p_person_id: number | string | null }; Returns: Json };
      public_slaegtsmedlemmer_uden_linje: { Args: { p_person_ids?: (number | string)[] | null }; Returns: { person_id: number; slaegt_id: number }[] };
      red_activate_1939_v50_batch: { Args: { b: string | null; a: string | null }; Returns: Json };
      red_activate_reimport_batch: { Args: { p_batch_id: string | null; p_authorization_id: string | null }; Returns: Json };
      red_afgoer_relation_interpretation: { Args: { p_interpretation_key: string | null; p_expected_version: number | string | null; p_action: string | null; p_family_id: number | string | null; p_note: string | null; p_context?: Json | null }; Returns: number };
      red_afgoer_source_persona: { Args: { p_source_persona_id: string | null; p_expected_version: number | string | null; p_action: string | null; p_canonical_person_id: number | string | null; p_note: string | null; p_context?: Json | null }; Returns: number };
      red_apply_1939_v50_canonical_delta: { Args: { b: string | null; e: string | null; p: Json | null }; Returns: undefined };
      red_apply_1939_v50_name_completion: { Args: { b: string | null; e: string | null; p: Json | null }; Returns: undefined };
      red_apply_1939_v50_person_create: { Args: { b: string | null; e: string | null; p: Json | null }; Returns: number };
      red_apply_1939_v50_source_evidence: { Args: { b: string | null; e: string | null; p: Json | null }; Returns: undefined };
      red_apply_reimport_canonical_delta: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: undefined };
      red_apply_reimport_cases: { Args: { p_authorization_id: string | null; p_manifest_sha256: string | null; p_approval_sha256: string | null }; Returns: Json };
      red_apply_reimport_clause_evidence: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_clause_revision: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_fact_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_family_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_family_marriage: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_header_evidence: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_identity_rule: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_import_activate: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_import_godkendelse: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_import_hide: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_import_reverse: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_interpretation_accept: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_interpretation_proposal: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_koen_rule: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_legacy_migration: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_membership_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_name_completion: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: undefined };
      red_apply_reimport_person_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: number };
      red_apply_reimport_person_from_persona: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: number };
      red_apply_reimport_publication_identity: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_publication_persona: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_record_persona: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_record_persona_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_record_placement: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_relation_disposition: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_relation_person_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_relation_persona: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_samme_som: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_source_evidence: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: undefined };
      red_apply_reimport_source_text_revision: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_spouse_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_spouse_name: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_structure_create: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_apply_reimport_tillaeg: { Args: { p_batch_id: string | null; p_element_id: string | null; p_payload: Json | null }; Returns: Json };
      red_authorize_1939_v50_cutover: { Args: { b: string | null; n: string | null; x: string | null }; Returns: string };
      red_authorize_1939_v50_name_completion: { Args: { m: string | null; b: string | null; mb: string | null; mc: string | null; c: Json | null; p: Json | null }; Returns: Json };
      red_authorize_1939_v50_reimport: { Args: { m: string | null; p: string | null; d: string | null; s: number | string | null; c: Json | null; e: Json | null; n: string | null; x: string | null }; Returns: string };
      red_authorize_1939_v50_reversal: { Args: { b: string | null; n: string | null; x: string | null }; Returns: string };
      red_authorize_import_reimport: { Args: { p_manifest_sha256: string | null; p_preview_sha256: string | null; p_database_identity: string | null; p_source_id: number | string | null; p_profile_id: string | null; p_profile_sha256: string | null; p_expected_counts: Json | null; p_authorized_elements: Json | null; p_nonce: string | null; p_expires_at: string | null; p_import_id: string | null; p_metadata: Json | null; p_manifest_text: string | null }; Returns: string };
      red_authorize_reimport: { Args: { p_manifest_sha256: string | null; p_preview_sha256: string | null; p_database_identity: string | null; p_source_id: number | string | null; p_profile_id: string | null; p_profile_sha256: string | null; p_expected_counts: Json | null; p_authorized_elements: Json | null; p_nonce: string | null; p_expires_at: string | null }; Returns: string };
      red_authorize_reimport_case_reversal: { Args: { p_batch_id: string | null; p_receipt_sha256: string | null; p_nonce: string | null; p_expires_at: string | null }; Returns: string };
      red_authorize_reimport_cases: { Args: { p_source_id: number | string | null; p_phase: string | null; p_operation: string | null; p_manifest_sha256: string | null; p_preview_sha256: string | null; p_approval_sha256: string | null; p_decisions_sha256: string | null; p_state_sha256: string | null; p_text_bundle_sha256: string | null; p_database_name: string | null; p_system_identifier: string | null; p_expected_counts: Json | null; p_authorized_elements: Json | null; p_nonce: string | null; p_expires_at: string | null }; Returns: string };
      red_authorize_reimport_cutover: { Args: { p_batch_id: string | null; p_nonce: string | null; p_expires_at: string | null }; Returns: string };
      red_authorize_reimport_name_completion: { Args: { p_manifest_sha256: string | null; p_source_batch_id: string | null; p_source_manifest_bytes_sha256: string | null; p_source_manifest_content_sha256: string | null; p_source_id: number | string | null; p_profile_id: string | null; p_profile_sha256: string | null; p_expected_counts: Json | null; p_payloads: Json | null }; Returns: Json };
      red_authorize_reimport_reversal: { Args: { p_batch_id: string | null; p_nonce: string | null; p_expires_at: string | null }; Returns: string };
      red_begin_1939_v50_name_completion: { Args: { a: string | null; m: string | null; b: string | null }; Returns: string };
      red_begin_1939_v50_reimport: { Args: { i: string | null; m: string | null; p: string | null }; Returns: string };
      red_begin_import_batch: { Args: { p_import_id: string | null; p_authorization_id: string | null; p_manifest_sha256: string | null; p_preview_sha256: string | null }; Returns: string };
      red_begin_import_overgang: { Args: { p_import_id: string | null; p_authorization_id: string | null; p_manifest_sha256: string | null; p_preview_sha256: string | null }; Returns: string };
      red_begin_reimport: { Args: { p_authorization_id: string | null; p_manifest_sha256: string | null; p_preview_sha256: string | null }; Returns: string };
      red_begin_reimport_name_completion: { Args: { p_authorization_id: string | null; p_manifest_sha256: string | null; p_source_batch_id: string | null }; Returns: string };
      red_bekraeft_media_upload: { Args: { p_media_id: number | string | null; p_byte_size?: number | string | null; p_sha256?: string | null }; Returns: undefined };
      red_classify_parent_card: { Args: { p_control_run_id: string | null; p_interpretation_key: string | null; p_expected_version: number | string | null; p_outcome: string | null; p_note: string | null; p_context: Json | null }; Returns: number };
      red_corroborate_family_identities: { Args: { p_control_run_id: string | null; p_expect_set_sha256: string | null }; Returns: number };
      red_create_import: { Args: { p_import_key: string | null; p_source_id: number | string | null; p_profiles: Json | null }; Returns: string };
      red_decide_interpretation: { Args: { p_interpretation_id: string | null; p_expected_version: number | string | null; p_decision_status: string | null; p_evidence: Json | null }; Returns: string };
      red_decide_relation_interpretations: { Args: { p_source_id: number | string | null; p_expect_set_sha256: string | null }; Returns: number };
      red_decide_source_persona_placement: { Args: { p_placement_id: string | null; p_expected_version: number | string | null; p_status: string | null; p_evidence: Json | null }; Returns: number };
      red_decide_source_record_placement: { Args: { p_placement_id: string | null; p_expected_version: number | string | null; p_status: string | null; p_evidence: Json | null }; Returns: number };
      red_edit_oplysning: { Args: { p_assertion_id: number | string | null; p_vaerdi: string | null; p_date_raw?: string | null; p_kilde_fritekst?: string | null; p_source_id?: number | string | null; p_side_trykt?: string | null; p_bogens_ord?: boolean | null; p_date_min?: string | null; p_date_max?: string | null; p_date_qualifier?: string | null; p_erstat_egen?: boolean | null }; Returns: Json };
      red_erstat_media_fil: { Args: { p_media_id: number | string | null; p_storage_path: string | null; p_mime: string | null; p_byte_size: number | string | null; p_bredde: number | string | null; p_hoejde: number | string | null; p_sha256: string | null; p_original_filnavn?: string | null; p_varianter?: Json | null }; Returns: undefined };
      red_evaluate_identity_control_run: { Args: { p_control_run_id: string | null }; Returns: string };
      red_finalize_1939_v50_name_completion: { Args: { b: string | null }; Returns: Json };
      red_finalize_1939_v50_reimport: { Args: { b: string | null }; Returns: Json };
      red_finalize_import_batch: { Args: { p_batch_id: string | null }; Returns: Json };
      red_finalize_reimport: { Args: { p_batch_id: string | null }; Returns: Json };
      red_finalize_reimport_name_completion: { Args: { p_batch_id: string | null }; Returns: Json };
      red_fjern_feed_pin: { Args: { p_kort_noegle: string | null }; Returns: undefined };
      red_fjern_ikke_samme_som: { Args: { p_relation_id: number | string | null }; Returns: undefined };
      red_fjern_media: { Args: { p_media_id: number | string | null }; Returns: undefined };
      red_fjern_samme_som: { Args: { p_relation_id: number | string | null }; Returns: undefined };
      red_flyt_barn: { Args: { p_fra_family_id: number | string | null; p_til_family_id: number | string | null; p_barn_id: number | string | null; p_rolle?: string | null }; Returns: undefined };
      red_flyt_estate_relation: { Args: { p_relation_id: number | string | null; p_til_estate: number | string | null }; Returns: undefined };
      red_flyt_fakta_sted: { Args: { p_fact_ids: (number | string)[] | null; p_til: number | string | null; p_navneform?: string | null; p_detalje?: string | null }; Returns: Json };
      red_fortryd_change_set: { Args: { p_change_set_id: number | string | null; p_force?: boolean | null }; Returns: Json };
      red_fortryd_import_preview: { Args: { p_import_id: string | null }; Returns: Json };
      red_fortryd_person_narrative_publication_event: { Args: { p_event_id: string | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_genaabn_import: { Args: { p_import_id: string | null }; Returns: Json };
      red_genaabn_relation_interpretation: { Args: { p_interpretation_id: string | null; p_expected_version: number | string | null; p_note: string | null; p_context: Json | null }; Returns: string };
      red_genopret_media: { Args: { p_media_id: number | string | null }; Returns: undefined };
      red_historik: { Args: { p_type: string | null; p_id: number | string | null; p_foer_id?: number | string | null; p_limit?: number | string | null }; Returns: Json };
      red_hoerer_under: { Args: { p_gaard: number | string | null; p_majorat: number | string | null; p_periode_raw: string | null; p_source_id: number | string | null; p_citat: string | null }; Returns: number };
      red_identity_candidate_input: { Args: { p_source_id: number | string | null; p_input_spec: Json | null }; Returns: Json };
      red_identity_control_sample: { Args: { p_control_run_id: string | null }; Returns: Json };
      red_ikke_samme_som: { Args: { p_a: number | string | null; p_b: number | string | null }; Returns: number };
      red_import_daekning: { Args: { p_import_id: string | null }; Returns: { record_key: string; art: string; antal: number; daekket: number; hul: number }[] };
      red_import_skrevet: { Args: { p_import_id: string | null }; Returns: Json };
      red_kasser_person_narrative_record: { Args: { p_person_id: number | string | null; p_source_id: number | string | null; p_record_key: string | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_kopier_ejerforhold: { Args: { p_relation_id: number | string | null; p_til_estate: number | string | null; p_citat: string | null }; Returns: number };
      red_kortredaktoer_liste: { Args: Record<string, never>; Returns: Json };
      red_lock_1939_v50_name_completion: { Args: { m: string | null }; Returns: undefined };
      red_lock_reimport_name_completion: { Args: { p_manifest_sha256: string | null; p_source_id: number | string | null; p_profile_id: string | null }; Returns: undefined };
      red_marker_post: { Args: { p_fra: number | string | null; p_til: number | string | null; p_rolle: string | null; p_source_id: number | string | null; p_citat: string | null }; Returns: number };
      red_marriage_ordinal_correction_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_match_personer: { Args: Record<string, never>; Returns: Json };
      red_media_efter_sha: { Args: { p_sha256: string | null }; Returns: { id: number; titel: string; upload_status: string; storage_path: string }[] };
      red_media_interne_felter: { Args: { p_ids: (number | string)[] | null }; Returns: { id: number; original_filnavn: string; sha256: string }[] };
      red_min_handling: { Args: { p_noegle: string | null }; Returns: Json };
      red_normaliser_forslag: { Args: { p_interpretation_id: string | null; p_expected_version: number | string | null; p_regel: string | null }; Returns: Json };
      red_nulstil_erhvervelsesmaade: { Args: { p_relation_ids: (number | string)[] | null }; Returns: number };
      red_ocr_historik: { Args: { p_import_key: string | null; p_record_key: string | null; p_felt: string | null }; Returns: { change_set_id: number; changed_at: string; actor_navn: string; operation: string; foer: Json; efter: Json }[] };
      red_opdater_media: { Args: { p_media_id: number | string | null; p_titel?: string | null; p_slags?: string | null; p_kunstner?: string | null; p_datering?: string | null }; Returns: undefined };
      red_opret_estate: { Args: { p_navn: string | null; p_slags?: string | null; p_sted_id?: number | string | null }; Returns: number };
      red_opret_fakta: { Args: { p_subjekt_type: string | null; p_subjekt_id: number | string | null; p_faktatype: string | null; p_vaerdi: string | null; p_date_min?: string | null; p_date_max?: string | null; p_date_qualifier?: string | null; p_date_raw?: string | null; p_kilde_fritekst?: string | null; p_source_id?: number | string | null; p_side_trykt?: string | null; p_bogens_ord?: boolean | null }; Returns: Json };
      red_opret_foraeldrefamilie: { Args: { p_foraelder: number | string | null }; Returns: number };
      red_opret_kilde: { Args: { p_titel: string | null; p_slags?: string | null; p_udgave?: string | null; p_ekstern?: boolean | null; p_aar?: number | string | null }; Returns: number };
      red_opret_media: { Args: { p_slags: string | null; p_titel?: string | null; p_kunstner?: string | null; p_datering?: string | null; p_bucket?: string | null; p_storage_path?: string | null; p_mime?: string | null; p_byte_size?: number | string | null; p_bredde?: number | string | null; p_hoejde?: number | string | null; p_sha256?: string | null; p_original_filnavn?: string | null; p_rettigheder_status?: string | null; p_maa_publiceres?: boolean | null }; Returns: number };
      red_opret_organisation: { Args: { p_navn: string | null; p_slags?: string | null }; Returns: number };
      red_opret_person: { Args: { p_navn: string | null; p_koen?: string | null; p_levende?: boolean | null; p_foedt_raw?: string | null; p_doed_raw?: string | null; p_titel_raw?: string | null; p_foedt_date_min?: string | null; p_foedt_date_max?: string | null; p_foedt_date_qualifier?: string | null; p_doed_date_min?: string | null; p_doed_date_max?: string | null; p_doed_date_qualifier?: string | null }; Returns: number };
      red_opret_sted: { Args: { p_navn: string | null; p_type: string | null; p_parent_id?: number | string | null }; Returns: Json };
      red_opret_story: { Args: { p_subjekt_type: string | null; p_subjekt_id: number | string | null; p_tekst: string | null; p_titel?: string | null; p_haendelse_id?: number | string | null; p_fact_id?: number | string | null; p_relation_id?: number | string | null; p_historical_event_id?: number | string | null; p_date_min?: string | null; p_date_max?: string | null; p_date_qualifier?: string | null; p_date_raw?: string | null; p_privat?: boolean | null }; Returns: number };
      red_opret_union: { Args: { p_partner_a: number | string | null; p_partner_b: number | string | null; p_type: string | null; p_ordinal?: number | string | null }; Returns: number };
      red_opret_vaaben: { Args: { p_blasonering: string | null; p_note?: string | null }; Returns: number };
      red_overview_mentions: { Args: { p_person_ids: (number | string)[] | null }; Returns: { narrative_id: number; detail_person_id: number }[] };
      red_paastand_historik: { Args: { p_assertion_id: number | string | null }; Returns: { korrektion_id: number; change_set_id: number; changed_at: string; actor_navn: string; grund: string; interpretation_id: string; foer: Json; efter: Json; fortrudt: boolean }[] };
      red_person_grid: { Args: Record<string, never>; Returns: { person_id: number; import_key: string; record_key: string; source_id: number; source_titel: string; source_udgave: string; linje: string; nr: number; slaegtled: number; navn: string; navn_assertion_id: number; foedsel_raw: string; foedsel_min: string; foedsel_max: string; foedsel_qualifier: string; foedsel_assertion_id: number; doed_raw: string; doed_min: string; doed_max: string; doed_qualifier: string; doed_assertion_id: number; input_fingerprint: Json; importeret: Json; korrigeret: Json; ocr_context: Json; kilde_side: Json; koen: string; levende: boolean; privat: boolean; staged: boolean; person_status: string; kanonisk_person_id: number; samme_som_status: string; antal_titler: number; antal_familier: number; antal_relationer: number; antal_kilde_assertions: number; qa_koder: string[]; qa_alvor: string; review_status: Json; kan_rettes: Json; blokarsager: Json }[] };
      red_person_grid_udsnit: { Args: { p_efter?: number | string | null; p_antal?: number | string | null; p_person_id?: number | string | null }; Returns: { person_id: number; import_key: string; record_key: string; source_id: number; source_titel: string; source_udgave: string; linje: string; nr: number; slaegtled: number; navn: string; navn_assertion_id: number; foedsel_raw: string; foedsel_min: string; foedsel_max: string; foedsel_qualifier: string; foedsel_assertion_id: number; doed_raw: string; doed_min: string; doed_max: string; doed_qualifier: string; doed_assertion_id: number; input_fingerprint: Json; importeret: Json; korrigeret: Json; ocr_context: Json; kilde_side: Json; koen: string; levende: boolean; privat: boolean; staged: boolean; person_status: string; kanonisk_person_id: number; samme_som_status: string; antal_titler: number; antal_familier: number; antal_relationer: number; antal_kilde_assertions: number; qa_koder: string[]; qa_alvor: string; review_status: Json; kan_rettes: Json; blokarsager: Json }[] };
      red_person_narrative_publication_history: { Args: { p_person_id: number | string | null }; Returns: { event_id: string; change_set_id: number; stream_version: number; event_type: string; source_record_ref: string; legacy_publication_ref: string; before_state_sha256: string; after_state_sha256: string; before_text: string; after_text: string; decided_by_name: string; created_at: string; can_reverse: boolean; blocking_reason: string }[] };
      red_person_narrative_records: { Args: { p_person_id: number | string | null }; Returns: { person_id: number; source_id: number; source_year: number; source_label: string; provenance_kind: string; record_key: string; source_record_ref: string; legacy_publication_ref: string; record_order: number; record_label: string; citation_label: string; narrative_id: number; narrative_text: string; narrative_private: boolean; narrative_side: string; publication_status: string; text_editable: boolean; allowed_actions: Json; withdrawn_history: Json; latest_event_version: number; published_text_sha256: string; eligibility_status: string; blocking_reason: string; state_sha256: string }[] };
      red_person_navn_i_log: { Args: { p_person_id: number | string | null }; Returns: Json };
      red_person_purge_udbakke: { Args: Record<string, never>; Returns: { bucket: string; sti: string; oprettet: string }[] };
      red_person_purge_udbakke_kvitter: { Args: { p_bucket: string | null; p_sti: string | null }; Returns: undefined };
      red_placer_gods: { Args: { p_estate_id: number | string | null; p_lat: number | string | null; p_lon: number | string | null; p_sikkerhed: string | null }; Returns: number };
      red_placer_sted: { Args: { p_place_id: number | string | null; p_lat: number | string | null; p_lon: number | string | null; p_sikkerhed: string | null; p_fjern_qid?: boolean | null; p_forventet_lat?: number | string | null; p_forventet_lon?: number | string | null; p_forventet_sikkerhed?: string | null; p_forventet_qid?: string | null; p_forventet_tom?: boolean | null }; Returns: undefined };
      red_preflight_1939_v50_name_completion: { Args: { a: string | null; b: string | null; m: string | null; p: Json | null }; Returns: Json };
      red_preflight_reimport_authorization: { Args: { p_authorization_id: string | null; p_manifest_sha256: string | null; p_preview_sha256: string | null }; Returns: Json };
      red_preflight_reimport_name_completion: { Args: { p_authorization_id: string | null; p_source_batch_id: string | null; p_manifest_sha256: string | null; p_payloads: Json | null }; Returns: Json };
      red_preview_interpretation_promotions: { Args: { p_items: Json | null }; Returns: Json };
      red_preview_placement_memberships: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_preview_reimport_cases: { Args: { p_source_id: number | string | null; p_phase: string | null; p_selection: Json | null }; Returns: Json };
      red_preview_relation_decisions: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_preview_relation_promotions: { Args: { p_source_id: number | string | null; p_items: Json | null }; Returns: Json };
      red_promote_interpretation: { Args: { p_interpretation_id: string | null; p_target_type: string | null; p_target_id: number | string | null; p_evidence: Json | null }; Returns: string };
      red_promote_interpretations_batch: { Args: { p_items: Json | null; p_preview_hash: string | null }; Returns: string };
      red_promote_placement_memberships: { Args: { p_source_id: number | string | null; p_preview_sha256: string | null }; Returns: number };
      red_promote_relation_interpretations_batch: { Args: { p_source_id: number | string | null; p_items: Json | null; p_preview_sha256: string | null }; Returns: string };
      red_publication_control: { Args: { p_candidate_run_id: string | null }; Returns: Json };
      red_publication_control_details: { Args: { p_candidate_run_id: string | null }; Returns: Json };
      red_publicer_narrative_record: { Args: { p_narrative_id: number | string | null; p_source_record_id: string | null; p_record_label: string | null; p_citation_label: string | null }; Returns: string };
      red_publicer_person_narrative_record: { Args: { p_person_id: number | string | null; p_source_id: number | string | null; p_record_key: string | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_publicer_personer: { Args: { p_person_ids: (number | string)[] | null }; Returns: Json };
      red_publicer_udgave: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_record_identity_candidates: { Args: { p_run: Json | null; p_candidates: Json | null }; Returns: string };
      red_rediger_story: { Args: { p_story_id: number | string | null; p_tekst: string | null; p_titel?: string | null; p_haendelse_id?: number | string | null; p_fact_id?: number | string | null; p_relation_id?: number | string | null; p_historical_event_id?: number | string | null; p_date_min?: string | null; p_date_max?: string | null; p_date_qualifier?: string | null; p_date_raw?: string | null; p_privat?: boolean | null }; Returns: undefined };
      red_register_identity_control_run: { Args: { p_candidate_run_id: string | null; p_cause?: string | null }; Returns: string };
      red_registrer_media_variant: { Args: { p_media_id: number | string | null; p_tier: string | null; p_storage_path: string | null; p_mime?: string | null; p_byte_size?: number | string | null; p_bredde?: number | string | null; p_hoejde?: number | string | null }; Returns: number };
      red_reimport_batch_result: { Args: { p_authorization_id: string | null; p_batch_id: string | null }; Returns: Json };
      red_relation: { Args: { p_subjekt_type: string | null; p_subjekt_id: number | string | null; p_objekt_type: string | null; p_objekt_id: number | string | null; p_rolle: string | null; p_periode_raw?: string | null }; Returns: number };
      red_relation_child_sheet_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_relation_disposition_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_relation_oprindelse: { Args: { p_relation_ids: (number | string)[] | null }; Returns: { relation_id: number; oprindelse: string }[] };
      red_relation_person_create_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_relation_persona_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_relation_persona_v2_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_relation_persona_v3_input: { Args: { p_source_id: number | string | null }; Returns: Json };
      red_rens_navn_i_log: { Args: { p_person_id: number | string | null; p_steder: string[] | null }; Returns: Json };
      red_ret_aegteskabsnummer: { Args: { p_interpretation_key: string | null; p_expected_party_version: number | string | null; p_note: string | null; p_ctx: Json | null }; Returns: number };
      red_ret_datolaesning: { Args: { p_assertion_id: number | string | null; p_forventet: Json | null; p_dato: Json | null }; Returns: Json };
      red_ret_ejerforhold: { Args: { p_relation_id: number | string | null; p_rolle: string | null; p_periode_raw: string | null }; Returns: number };
      red_ret_embede: { Args: { p_relation_id: number | string | null; p_rolle: string | null; p_periode_raw: string | null; p_naevnt_som: boolean | null; p_forventet: Json | null }; Returns: number };
      red_ret_forslag: { Args: { p_interpretation_id: string | null; p_expected_version: number | string | null; p_vaerdi: string | null; p_evidence: Json | null }; Returns: Json };
      red_ret_navneform_detalje: { Args: { p_navneform_id: number | string | null; p_detalje: string | null }; Returns: Json };
      red_ret_ocr_felt: { Args: { p_person_id: number | string | null; p_import_key: string | null; p_record_key: string | null; p_felt: string | null; p_input_fingerprint: string | null; p_korrigeret: Json | null; p_status?: string | null; p_actor_navn?: string | null }; Returns: Json };
      red_ret_ocr_paastand: { Args: { p_assertion_id: number | string | null; p_forventet: Json | null; p_ny: Json | null }; Returns: Json };
      red_ret_paastand: { Args: { p_assertion_id: number | string | null; p_forventet: Json | null; p_grund: string | null; p_interpretation_id: string | null; p_dato?: Json | null }; Returns: Json };
      red_ret_sted: { Args: { p_id: number | string | null; p_navn: string | null; p_type: string | null; p_parent_id: number | string | null }; Returns: Json };
      red_revalider_person_narrative_record: { Args: { p_person_id: number | string | null; p_source_id: number | string | null; p_record_key: string | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_reverse_1939_v50_reimport: { Args: { b: string | null; a: string | null }; Returns: Json };
      red_reverse_placement_membership: { Args: { p_person_id: number | string | null; p_lineage_id: number | string | null; p_note: string | null }; Returns: undefined };
      red_reverse_reimport: { Args: { p_batch_id: string | null; p_authorization_id: string | null }; Returns: Json };
      red_reverse_reimport_cases: { Args: { p_authorization_id: string | null; p_batch_id: string | null }; Returns: Json };
      red_reverse_reimport_publication: { Args: { p_batch_id: string | null; p_authorization_id: string | null }; Returns: Json };
      red_revider_publiceret_person_narrative_record: { Args: { p_person_id: number | string | null; p_source_id: number | string | null; p_record_key: string | null; p_tekst: string | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_saet_estate: { Args: { p_estate_id: number | string | null; p_navn: string | null; p_slags: string | null; p_forventet_navn?: string | null; p_forventet_slags?: string | null }; Returns: undefined };
      red_saet_portraet: { Args: { p_person_id: number | string | null; p_media_id?: number | string | null }; Returns: undefined };
      red_saet_vaaben: { Args: { p_ejer_type: string | null; p_ejer_id: number | string | null; p_vaaben_id?: number | string | null }; Returns: undefined };
      red_saet_vaabenmaerke: { Args: { p_vaaben_id: number | string | null; p_media_id?: number | string | null }; Returns: undefined };
      red_samme_som: { Args: { p_alias_id: number | string | null; p_objekt_id: number | string | null }; Returns: number };
      red_sammenlaeg_estate: { Args: { p_fra: number | string | null; p_til: number | string | null }; Returns: Json };
      red_sammenlaeg_sted: { Args: { p_fra: number | string | null; p_til: number | string | null; p_detalje?: string | null; p_opslag?: boolean | null }; Returns: Json };
      red_seal_identity_control_run: { Args: { p_control_run_id: string | null; p_sheet_sha256: string | null; p_rows_sha256: string | null }; Returns: undefined };
      red_seneste_aendringer: { Args: { p_foer_id?: number | string | null; p_limit?: number | string | null; p_noegle?: string | null }; Returns: Json };
      red_set_familie_konfidens: { Args: { p_family_id: number | string | null; p_person_id: number | string | null; p_rolle: string | null; p_konfidens: string | null }; Returns: undefined };
      red_set_familie_ordinal: { Args: { p_family_id: number | string | null; p_person_id: number | string | null; p_rolle: string | null; p_ordinal: number | string | null }; Returns: undefined };
      red_set_familie_type: { Args: { p_family_id: number | string | null; p_type: string | null }; Returns: undefined };
      red_set_feed_pin: { Args: { p_kort_noegle: string | null; p_handling: string | null }; Returns: undefined };
      red_set_haendelse_status: { Args: { p_haendelse_id: number | string | null; p_status: string | null }; Returns: undefined };
      red_set_koen: { Args: { p_person_id: number | string | null; p_koen: string | null }; Returns: undefined };
      red_set_konklusion: { Args: { p_assertion_id: number | string | null }; Returns: undefined };
      red_set_levende: { Args: { p_person_id: number | string | null; p_levende: boolean | null }; Returns: undefined };
      red_set_media_rettigheder: { Args: { p_media_id: number | string | null; p_status: string | null; p_maa_publiceres: boolean | null; p_licens?: string | null; p_kildehenvisning?: string | null; p_gengivelsestilladelse?: string | null; p_kilde_fritekst?: string | null }; Returns: undefined };
      red_set_privat: { Args: { p_person_id: number | string | null; p_privat: boolean | null }; Returns: undefined };
      red_set_story_kilder: { Args: { p_story_id: number | string | null; p_kilder: Json | null }; Returns: undefined };
      red_set_story_status: { Args: { p_story_id: number | string | null; p_status: string | null }; Returns: undefined };
      red_slet_familie: { Args: { p_family_id: number | string | null }; Returns: undefined };
      red_slet_familie_link: { Args: { p_family_id: number | string | null; p_person_id: number | string | null; p_rolle: string | null }; Returns: undefined };
      red_slet_kildetekst: { Args: { p_person_id: number | string | null; p_personaer: string[] | null; p_hele_poster: string[] | null; p_fund: Json | null; p_preview_sha256: string | null }; Returns: Json };
      red_slet_kildetekst_preview: { Args: { p_person_id: number | string | null; p_personaer: string[] | null; p_hele_poster: string[] | null; p_fund: Json | null }; Returns: Json };
      red_slet_kildetekst_uddrag: { Args: { p_fund: Json | null }; Returns: Json };
      red_slet_medierelation_uden_evidens: { Args: { p_relation_id: number | string | null }; Returns: undefined };
      red_slet_oplysning: { Args: { p_assertion_id: number | string | null }; Returns: undefined };
      red_slet_person: { Args: { p_person_id: number | string | null }; Returns: undefined };
      red_slet_person_helt: { Args: { p_person_id: number | string | null; p_preview_sha256: string | null }; Returns: Json };
      red_slet_person_helt_preview: { Args: { p_person_id: number | string | null }; Returns: Json };
      red_slet_person_preview: { Args: { p_person_id: number | string | null }; Returns: Json };
      red_slet_poster_uden_profil: { Args: { p_person_id: number | string | null; p_sum: string | null; p_fra: number | string | null }; Returns: Json };
      red_slet_relation: { Args: { p_relation_id: number | string | null }; Returns: undefined };
      red_slet_sted: { Args: { p_id: number | string | null }; Returns: Json };
      red_slet_story: { Args: { p_story_id: number | string | null }; Returns: undefined };
      red_slettede_personer: { Args: { p_limit?: number | string | null }; Returns: { change_set_id: number; slettet_naar: string; actor_navn: string; person_id: number; navn: string }[] };
      red_source_persona_detail: { Args: { p_source_persona_id: string | null }; Returns: Json };
      red_source_persona_history: { Args: { p_source_persona_id: string | null }; Returns: { version: number; decision_status: string; canonical_person_id: number; evidence: Json; decided_by_name: string; decided_at: string }[] };
      red_source_persona_queue: { Args: { p_status?: string | null; p_source_id?: number | string | null; p_cursor?: string | null; p_page_size?: number | string | null; p_mention_role?: string | null }; Returns: { source_persona_id: string; source_id: number; persona_key: string; decision_status: string; version: number; canonical_person_id: number; mention_count: number; best_tier: string; reason: string; mention_role: string }[] };
      red_sted_brug: { Args: { p_place_id: number | string | null }; Returns: Json };
      red_sted_navneformer: { Args: { p_place_id: number | string | null }; Returns: Json };
      red_sted_navneformer_alle: { Args: Record<string, never>; Returns: Json };
      red_suggest: { Args: { p_art: string | null; p_subjekt_type: string | null; p_subjekt_id: number | string | null; p_felt: string | null; p_vaerdi: string | null; p_kilde_fritekst?: string | null; p_payload?: Json | null; p_note?: string | null }; Returns: number };
      red_tilbagetraek_fakta: { Args: { p_fact_id: number | string | null }; Returns: undefined };
      red_tilbagetraek_legacy_narrative: { Args: { p_legacy_publication_ref: string | null; p_expected_state_sha256: string | null; p_begrundelse: string | null }; Returns: Json };
      red_tilbagetraek_narrative_record: { Args: { p_narrative_id: number | string | null }; Returns: undefined };
      red_tilbagetraek_person_narrative_record: { Args: { p_person_id: number | string | null; p_source_id: number | string | null; p_record_key: string | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_tilfoej_barn: { Args: { p_family_id: number | string | null; p_barn_id: number | string | null; p_rolle?: string | null; p_konfidens?: string | null }; Returns: undefined };
      red_tilfoej_ejerforhold: { Args: { p_person_id: number | string | null; p_estate_id: number | string | null; p_rolle: string | null; p_periode_raw: string | null; p_source_id: number | string | null; p_side_trykt: string | null; p_citat: string | null }; Returns: number };
      red_tilfoej_embede: { Args: { p_person_id: number | string | null; p_organisation_id: number | string | null; p_rolle: string | null; p_periode_raw: string | null; p_naevnt_som: boolean | null; p_source_id: number | string | null; p_side_trykt: string | null; p_citat: string | null }; Returns: number };
      red_tilfoej_foraeldre_paastand: { Args: { p_barn_id: number | string | null; p_family_id: number | string | null; p_source_id?: number | string | null; p_side?: string | null; p_citat?: string | null; p_kilde_fritekst?: string | null }; Returns: Json };
      red_tilfoej_navneform: { Args: { p_lineage_id: number | string | null; p_form: string | null; p_source_id: number | string | null; p_side_trykt?: string | null }; Returns: Json };
      red_tilfoej_oplysning: { Args: { p_fact_id: number | string | null; p_vaerdi: string | null; p_date_min?: string | null; p_date_max?: string | null; p_date_qualifier?: string | null; p_date_raw?: string | null; p_kilde_fritekst?: string | null; p_source_id?: number | string | null; p_side_trykt?: string | null; p_bogens_ord?: boolean | null }; Returns: Json };
      red_tilfoej_partner: { Args: { p_family_id: number | string | null; p_person_id: number | string | null; p_ordinal?: number | string | null }; Returns: undefined };
      red_tilfoej_relation: { Args: { p_subjekt_id: number | string | null; p_objekt_type: string | null; p_objekt_id: number | string | null; p_rolle: string | null; p_periode_raw?: string | null }; Returns: number };
      red_tillaeg_afslut: { Args: { p_import_id: string | null }; Returns: Json };
      red_tillaeg_laas: { Args: { p_import_id: string | null; p_formaal: string | null; p_profiler: Json | null; p_maal: Json | null; p_ark_sha256: string | null; p_tilstand: Json | null }; Returns: Json };
      red_tillaeg_status: { Args: { p_import_id: string | null; p_maal?: Json | null }; Returns: Json };
      red_udrens_media: { Args: { p_media_id: number | string | null }; Returns: Json };
      red_udrens_media_preview: { Args: { p_media_id: number | string | null }; Returns: Json };
      red_upload_media: { Args: { p_slags: string | null; p_titel: string | null; p_storage_path: string | null; p_mime: string | null; p_kunstner?: string | null; p_datering?: string | null; p_afbildet_person_id?: number | string | null; p_objekt_type?: string | null; p_objekt_id?: number | string | null; p_byte_size?: number | string | null; p_bredde?: number | string | null; p_hoejde?: number | string | null; p_sha256?: string | null; p_original_filnavn?: string | null; p_rettigheder_status?: string | null; p_maa_publiceres?: boolean | null }; Returns: number };
      red_upsert_fakta: { Args: { p_subjekt_type: string | null; p_subjekt_id: number | string | null; p_faktatype: string | null; p_vaerdi: string | null; p_date_min?: string | null; p_date_max?: string | null; p_date_qualifier?: string | null; p_date_raw?: string | null; p_kilde_fritekst?: string | null; p_source_id?: number | string | null; p_side_trykt?: string | null; p_bogens_ord?: boolean | null }; Returns: Json };
      red_upsert_narrativ: { Args: { p_subjekt_type: string | null; p_subjekt_id: number | string | null; p_tekst: string | null; p_privat: boolean | null; p_source_id: number | string | null; p_side?: string | null }; Returns: number };
      red_upsert_person_narrative_record: { Args: { p_person_id: number | string | null; p_source_id: number | string | null; p_record_key: string | null; p_tekst: string | null; p_privat: boolean | null; p_expected_state_sha256: string | null }; Returns: Json };
      red_vaelg_foraeldre: { Args: { p_assertion_id: number | string | null; p_konfidens?: string | null }; Returns: undefined };
      slaegtsnavn_normaliser: { Args: { s: string | null }; Returns: string[] };
      slaegtsnavn_suffiks_match: { Args: { navn: string | null; slaegtsnavn: string | null }; Returns: boolean };
      source_trykt_side: { Args: { p_source_id: number | string | null; p_side: string | null }; Returns: string };
    };
  };
};

export type RpcNavn = keyof Database['public']['Functions'];
