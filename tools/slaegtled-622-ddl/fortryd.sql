-- #622 trin 3: tilbagerulning af blokken slaegtled-gemt-622. De fem funktioner ordret fra schema.sql i 70cfb2ca, derefter fjernes
-- mærkerne og de tre afledte tabeller; de rummer ingen oplysninger, som ikke kan regnes ud igen. CREATE OR REPLACE bevarer ejer og
-- rettigheder. DROP TRIGGER spærrer kort for læsning på 16 tabeller. Køres af koer-blok.zsh fortryd-ddl i én transaktion.
CREATE OR REPLACE FUNCTION public.public_person_source_coordinates()
RETURNS TABLE(person_id bigint, source_id bigint, legacy_line_code text, printed_number integer,
  printed_number_label text, generation_local integer, generation_global integer, kuld_label text,
  provenance_kind text, printed_page text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
#variable_conflict use_column
DECLARE
  -- POC 2026-11-13 (decisions): redaktionen ser også levende, private og staged personer. Én gang pr. kald.
  v_red boolean:=public.current_rolle()='redaktion';
BEGIN
  RETURN QUERY
  WITH m AS (
    -- Gældende memberships med deres bundne record-placement og dennes kilde.
    SELECT plm.person_id,sr.source_id,rp.id AS rp_id,rp.scheme_entry_id,rp.generation_local,rp.kuld_label,
           rp.printed_number
      FROM private.membership_current_set() c
      JOIN public.person_lineage_membership plm ON plm.person_id=c.person_id AND plm.lineage_id=c.lineage_id
      -- Castet er beskyttet: ét ugyldigt id i én række må ikke vælte RPC'en for alle læsere (rækken falder til legacy).
      JOIN private.source_record_placement rp
        ON rp.id=CASE WHEN plm.source_basis->>'record_placement_id'
                           ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                      THEN (plm.source_basis->>'record_placement_id')::uuid END
      JOIN private.source_record sr ON sr.id=rp.source_record_id
  ), ks AS (
    -- Kildegate: ingen to af kildens placements deler (entry, slægtled, kuld, trykt nummer); count DISTINCT over
    -- rækken ser NULL som ens. Placements tælles én gang, også med flere memberships.
    SELECT d.source_id
      FROM (SELECT DISTINCT m.source_id,m.rp_id,m.scheme_entry_id,m.generation_local,m.kuld_label,m.printed_number
              FROM m) d
     GROUP BY d.source_id
    HAVING count(*)=count(DISTINCT (d.scheme_entry_id,d.generation_local,d.kuld_label,d.printed_number))
  ), m1 AS (
    -- Entydighedsgate: præcis én pr. (person, kilde), i en kilde der består kildegaten.
    SELECT m.person_id,m.source_id,min(m.rp_id::text)::uuid AS rp_id
      FROM m JOIN ks ON ks.source_id=m.source_id
     GROUP BY m.person_id,m.source_id HAVING count(*)=1
  ), pl AS (
    SELECT m1.person_id,m1.source_id,e.code,rp.printed_number,rp.generation_local,rp.generation_global,rp.kuld_label,
           rp.source_record_id
      FROM m1
      JOIN private.source_record_placement rp ON rp.id=m1.rp_id
      JOIN public.lineage_scheme_entry e ON e.id=rp.scheme_entry_id
  ), side AS (
    -- Mindste PDF-side over postens accepterede ankre, kun for poster uden bogtrykt nøgle. Gældende anker = ingen nyere
    -- version for samme (forekomst, post), som source_record_anchor_current ((occurrence, record, version) er unik).
    SELECT a.source_record_id,min(o.page_from) AS page_from
      FROM private.source_record_anchor_event a
      JOIN private.source_record_occurrence o ON o.id=a.occurrence_id
      JOIN private.source_record r ON r.id=a.source_record_id
     WHERE a.decision_status='accepted' AND private.record_key_uden_bognoegle(r.record_key)
       AND NOT EXISTS (SELECT 1 FROM private.source_record_anchor_event n
                        WHERE n.occurrence_id=a.occurrence_id AND n.source_record_id=a.source_record_id
                          AND n.version>a.version)
     GROUP BY a.source_record_id
  ), lside AS (
    -- Legacy-rækkens poster: de publicerede bindinger på personens offentlige narrativer i kilden.
    SELECT n.subjekt_id AS person_id,n.source_id,min(side.page_from) AS page_from
      FROM private.narrative_record_publication b
      JOIN public.narrative n ON n.id=b.narrative_id
      JOIN side ON side.source_record_id=b.source_record_id
     WHERE b.status='published' AND n.subjekt_type='person' AND coalesce(n.privat,false)=false
     GROUP BY n.subjekt_id,n.source_id
  )
  -- Én række pr. legacy-række; en gældende placement uden legacy-række (målt 0) tabes ikke (FULL JOIN).
  SELECT coalesce(x.person_id,pl.person_id),coalesce(x.source_id,pl.source_id),
         CASE WHEN pl.person_id IS NULL THEN x.linje ELSE pl.code END,
         CASE WHEN pl.person_id IS NULL THEN x.nr ELSE substring(pl.printed_number from '^[0-9]+')::integer END,
         CASE WHEN pl.person_id IS NULL THEN x.nr::text ELSE pl.printed_number END,
         CASE WHEN pl.person_id IS NULL THEN x.slaegtled_lokal ELSE pl.generation_local END,
         CASE WHEN pl.person_id IS NULL THEN x.slaegtled_gennem ELSE pl.generation_global END,
         CASE WHEN pl.person_id IS NULL THEN x.kuld ELSE pl.kuld_label END,
         CASE WHEN pl.person_id IS NULL THEN 'legacy_external_id' ELSE 'placement' END,
         public.source_trykt_side(coalesce(x.source_id,pl.source_id),
           (CASE WHEN pl.person_id IS NULL THEN ls.page_from ELSE ps.page_from END)::text)
    FROM public.person_external_id x
    FULL JOIN pl ON pl.person_id=x.person_id AND pl.source_id=x.source_id
    LEFT JOIN side ps ON ps.source_record_id=pl.source_record_id
    LEFT JOIN lside ls ON ls.person_id=x.person_id AND ls.source_id=x.source_id
   WHERE (v_red OR public.entitet_offentlig('person',coalesce(x.person_id,pl.person_id)))
   ORDER BY 1,2;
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
    ('private.person_create_receipt', 'midlertidig', 'personoprettelseskvitteringen slettes igen i samme transaktion'),
    ('private.creation_import_slettetilladelse', 'midlertidig', 'slettetilladelse til en DELETE på append-only-evidens (B48); skrives og slettes i samme transaktion'),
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
    -- cache: ejerperioden (kort spor 3, invariant 4) = version_pk_registry.skip_cols for relation; trg_relation_periode
    -- skriver dem ved hver skrivning af relationen, også på fremmede rækker.
    ('relation', 'ejerperiode_start_min', 'cache'),
    ('relation', 'ejerperiode_start_max', 'cache'),
    ('relation', 'ejerperiode_end_min', 'cache'),
    ('relation', 'ejerperiode_end_max', 'cache'),
    ('relation', 'ejerperiode_type', 'cache')
  ) v(tabel, kolonne, art)
$creation_import_projektion$;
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
$purge_undtagelser$;
CREATE OR REPLACE FUNCTION public.red_slet_person_helt(p_person_id bigint,p_preview_sha256 text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $purge_execute$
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
  -- L1: delt kontraktlås. Gaten ovenfor læser ingen slette-/identitetstilstand.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  -- L1a (B52b): fortryd/slet-låsen delt lige efter kontraktlåsen og før stedstrukturen, som begin_import_kerne tager dem (P1a, P1b), så
  -- sletningen serialiseres mod red_fortryd_change_set (eksklusiv) og importens overgange i samme orden.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  -- L1b (steder fase 3): stedstrukturens lås efter fortryd/slet-låsen og før planen beregnes, så ingen flytning,
  -- sammenlægning eller fortrydelse ændrer P's koblinger (fact_stedform) mellem preview-hash og sletning.
  PERFORM private.steder_struktur_laas();
  -- B63: gaten efter låsene; en person, en fortrydelse har slettet, findes stadig gennem kopierne af sine rækker.
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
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
    SELECT p_person_id id WHERE EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id)
    UNION SELECT CASE WHEN subjekt_id=p_person_id THEN objekt_id ELSE subjekt_id END
    FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
      AND (subjekt_id=p_person_id OR objekt_id=p_person_id)) q;
  -- En anden sletning kan være committet mens vi ventede.
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  IF v_people IS NOT NULL THEN PERFORM private.lock_identity_people(v_people); END IF;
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
  -- 16b (B54, B55): dispositionens og køpostens person_id nulstilles (rækkerne bevares som audit); kopierne af importfortrydelsens
  -- slettede rækker for personen slettes.
  UPDATE private.creation_import_disposition t SET person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='private.creation_import_disposition' AND p.handling='nulstil');
  UPDATE private.creation_import_udskudt t SET person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='private.creation_import_udskudt' AND p.handling='nulstil');
  DELETE FROM private.creation_import_fortrydelse_raekke t WHERE (t.fortrydelse_id,t.tabel,t.pk) IN (SELECT (p->>'fortrydelse_id')::uuid,(p->>'tabel')::text,(p->'pk') FROM jsonb_array_elements(v_delete->'private.creation_import_fortrydelse_raekke') p);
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
$purge_execute$;
DROP TRIGGER koordinat_maerk ON public.person_external_id;
DROP TRIGGER koordinat_maerk ON public.person_lineage_membership;
DROP TRIGGER koordinat_maerk ON public.person_slaegt_membership;
DROP TRIGGER koordinat_maerk ON public.lineage_scheme_entry;
DROP TRIGGER koordinat_maerk ON public.lineage_scheme_entry_lineage;
DROP TRIGGER koordinat_maerk ON private.source_persona_placement;
DROP TRIGGER koordinat_maerk ON private.source_persona_placement_decision;
DROP TRIGGER koordinat_maerk ON private.source_record_placement;
DROP TRIGGER koordinat_maerk ON private.source_record_placement_decision;
DROP TRIGGER koordinat_maerk ON private.source_persona_identity;
DROP TRIGGER koordinat_maerk ON private.source_record;
DROP TRIGGER koordinat_maerk ON private.source_record_occurrence;
DROP TRIGGER koordinat_maerk ON private.source_record_anchor_event;
DROP TRIGGER koordinat_maerk ON private.narrative_record_publication;
DROP TRIGGER koordinat_maerk ON public.narrative;
DROP TRIGGER koordinat_maerk ON public.source;
DROP TRIGGER koordinat_maerk_ret ON public.narrative;
DROP TRIGGER koordinat_maerk_ret ON public.source;
DROP TABLE private.koordinat_foraeldet;
DROP TABLE private.koordinat_tilstand;
DROP TABLE private.person_kilde_koordinat;
DROP FUNCTION private.koordinat_ved_commit();
DROP FUNCTION private.koordinat_maerk();
DROP FUNCTION private.koordinat_genopbyg();
DROP FUNCTION private.koordinat_version();
DROP FUNCTION private.person_kilde_koordinat_beregn();
