-- tests/sql/import-kontrol/hjaelpere.sql — fælles hjælpere for import-kontrolværktøjet (7b L1a Task 1). Indlæses med \ir
-- af snapshot.sql, sammenlign.sql, indholdshash.sql og uberoert.sql (L1a Task 4), så hvert script kan køre
-- alene. Idempotent: CREATE SCHEMA IF NOT EXISTS og CREATE OR REPLACE. KUN på kopier og testbaser; skemaet
-- import_kontrol står ikke i schema.sql. Kaldes inde i scriptets transaktion: i sammenlign.sql, indholdshash.sql og
-- uberoert.sql rulles den tilbage (de skriver intet), i snapshot.sql committes den sammen med snapshottet.
--
-- import_kontrol.kanonisk_tekst(jsonb) -> text: kanonisk json-tekst, uafhængig af basens kollation.
--   objekt  {"nøgle":værdi,…} uden mellemrum, nøglerne sorteret ORDER BY nøgle COLLATE "C" (bytevis i UTF-8);
--   array   [værdi,…] i arrayets egen rækkefølge;
--   skalar  jsonb::text (streng med jsonb's escaping, tal, true/false/null).
--   SQL-NULL giver NULL. Formatet er det samme som skemaets private.reimport_canonical_json_text, men den sorterer
--   nøglerne med basens standardkollation (ORDER BY 1 uden COLLATE "C"), så samme indhold kan give forskellig tekst på
--   to baser med forskellig kollation (fx C og ICU en-US: »B«/»a« og »_x«/»1x«). Skemaets funktion ændres ikke (gemte
--   hashes afhænger af den); på en base med kollation C giver de to samme tekst.
-- import_kontrol.kanonisk_sha(jsonb) -> text: sha256 (hex, små bogstaver) af kanonisk_tekst kodet som UTF-8.
--
-- Bruges til alt, der kanoniserer json til en sammenligning på tværs af baser (indholdshash.sql). Sammenligninger inden
-- for samme base beholder deres formel: snapshot.sql og sammenlign.sql's ik_raekke_sha (sha256(jsonb::text); jsonb's
-- tekstform ordner nøgler efter længde og bytes, uafhængigt af kollation) og indholdskontrollen mod after_sha256
-- (private.creation_import_after_sha, som finalize brugte på samme base).
--
-- Stabile nøgler (L1a Task 2): en reference (FK-kolonne eller polymorf _id) erstattes i den id-fri række af den
-- refererede rækkes stabile nøgle, så tilhørsforhold indgår i TOTAL uden id'er.
-- import_kontrol.noegleregler() -> (tabel, art, noegle text[], begrundelse): den eksplicitte liste, én række pr. tabel.
--   art naturlig  kolonnerne i en UNIQUE-constraint/-indeks (eller PK) uden egne id-/uuid-kolonner; referencer i den
--                 erstattes rekursivt af deres stabile nøgle.
--   art sortering en fuldt id-fri sorteringsnøgle (egne indholdskolonner og referencer), når tabellen ikke har en
--                 naturlig nøgle. Aldrig ordinal efter indsættelsesorden eller uuid.
--   art ingen     tabellen har ingen stabil nøgle (begrundelsen siger hvorfor); en reference til den giver
--                 INDHOLDSHASH_NOEGLEREGEL_MANGLER ligesom en tabel uden række.
--   Komponenter: et kolonnenavn (værdien, eller den refererede rækkes stabile nøgle, hvis kolonnen er en reference) eller
--   et anker »<tabel.kolonne«: den sorterede liste af stabile nøgler for rækkerne i <tabel>, hvis <kolonne> peger på
--   denne rækkes (enkeltkolonne-)primærnøgle. Ankeret bruges, hvor rækken ikke har id-frie egne kolonner, der skiller
--   (person: dens eksterne id'er; extraction_run: hvad kørslen skabte). Ankerets egen nøgleregel må ikke pege tilbage.
--   En komponent må ikke være en kolonne, som indholdshash.sql fjerner af anden grund end fk/polymorf (id, uuid uden FK,
--   timestamptz, aktør, cache, undtagelseslisten); indholdshash.sql afviser en sådan regel (INDHOLDSHASH_NOEGLEREGEL_UGYLDIG).
-- import_kontrol.noegleregel(tabel) -> text[]: reglens komponenter; NULL, hvis tabellen ikke har en (eller art ingen).
-- import_kontrol.polymorf_tabel(type) -> text: tabellen bag en polymorf type (eksplicit liste); NULL = ukendt.
-- import_kontrol.raekke(tabel, pk) -> jsonb: den aktuelle række (to_jsonb) med primærnøglen pk; NULL, hvis den ikke findes.
-- import_kontrol.reference_noegle(tabel, kolonne, raekke) -> text: den stabile nøgle for den række, som kolonnen i
--   rækken peger på (FK: den mindste fremmednøgle med kolonnen, derefter navnet; polymorf: typens tabel); NULL ved NULL.
-- import_kontrol.stabil_noegle(tabel, pk) -> text: kanonisk_sha af {"_tabel": tabel, <komponent>: værdi, …}. Afviser
--   (RAISE med koden som besked og detaljen i DETAIL):
--     INDHOLDSHASH_NOEGLEREGEL_MANGLER  tabellen har ingen regel (eller art ingen), eller en polymorf type er ukendt;
--     INDHOLDSHASH_NOEGLE_TVETYDIG      en anden række i HELE tabellen har samme nøgle (samme komponenter; referencer
--                                       sammenlignes på id, hvilket er nok, fordi deres egne nøgler er afprøvet entydige);
--     INDHOLDSHASH_NOEGLE_CYKLUS        rækken nås igen, mens dens egen nøgle beregnes;
--     INDHOLDSHASH_REFERENCE_MANGLER    den refererede række findes ikke (polymorf reference uden mål);
--     INDHOLDSHASH_NOEGLEREGEL_UGYLDIG  en komponent findes ikke som kolonne.
--   Nøglerne caches pr. transaktion i pg_temp.import_kontrol_noegle (oprettes ved første kald, ON COMMIT DROP), så hver
--   refereret række kun beregnes én gang, og kun rækker, der faktisk refereres, beregnes (I4). VOLATILE af den grund.
--   Cachen ugyldiggøres ikke: ændres data i samme transaktion efter første kald, er de cachede nøgler forældede.
--
-- Id-fri værdier (L1a Task 3):
-- import_kontrol.id_referencer() -> (tabel, kolonne, maal, maal_kolonne, maal_betingelse, begrundelse): id-kolonner
--   uden FK, der er referencer (place.parent_id; fix-runde 1: interpretation_key-kolonner → fortolkningsfamiliens
--   version 1, paastand_korrektion.interpretation_id); reference_noegle, stabil_noegle og indholdshash.sql behandler
--   dem som en FK.
-- import_kontrol.beregnede_komponenter() og beregnet_komponent(navn, tabel, række) (fix-runde 1): nøglekomponenter
--   »=navn«, der udledes af andre rækker (private.interpretation: =fortolkning_citater).
-- import_kontrol.manifest_normaliseret(tabel, kolonne, jsonb) -> jsonb: extraction_run.run_key, der ender på, og
--   input_sha256, der er, en private.reimport_batch.manifest_sha256, får sha'en erstattet af '<manifest_sha256>'.
-- import_kontrol.normaliseret_kolonne(tabel, kolonne) -> boolean: kolonner med ikke-injektiv normalisering;
--   stabil_noegle sammenligner tvillinger på den normaliserede værdi.
-- import_kontrol.tekst_idfri(text) / json_tekst_idfri(jsonb): [[<type>:<id>|…]] → [[<type>:<stabil nøgle>|…]].
-- import_kontrol.vaerdi_idfri(tabel, kolonne, jsonb): de to ovenfor; bruges for linjens kolonner og nøglernes egne
--   komponenter, så nøgle og linje ser samme værdi.
-- import_kontrol.payload_noegler() og payload_idfri(jsonb): audit-payload-projektionen (reimport_event.payload uden
--   _id/_ids-nøgler, uuid'er og nøgler med regel fjern; en sha256-nøgle uden regel giver INDHOLDSHASH_PAYLOAD_SHA_UKENDT).
-- Nøglekomponenter (noegleregler): et kolonnenavn, et anker »<tabel.kolonne« eller (fix-runde 1) en beregnet »=navn«.
CREATE SCHEMA IF NOT EXISTS import_kontrol;

CREATE OR REPLACE FUNCTION import_kontrol.kanonisk_tekst(p_value jsonb) RETURNS text
LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog AS $$
BEGIN
  CASE jsonb_typeof(p_value)
    WHEN 'object' THEN
      RETURN '{'||coalesce((SELECT string_agg(to_jsonb(e.key)::text||':'||import_kontrol.kanonisk_tekst(e.value), ','
                                              ORDER BY e.key COLLATE "C")
                              FROM jsonb_each(p_value) e),'')||'}';
    WHEN 'array' THEN
      RETURN '['||coalesce((SELECT string_agg(import_kontrol.kanonisk_tekst(x.value), ',' ORDER BY x.nr)
                              FROM jsonb_array_elements(p_value) WITH ORDINALITY x(value, nr)),'')||']';
    ELSE
      RETURN p_value::text;
  END CASE;
END $$;

CREATE OR REPLACE FUNCTION import_kontrol.kanonisk_sha(p_value jsonb) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT encode(sha256(convert_to(import_kontrol.kanonisk_tekst(p_value),'UTF8')),'hex')
$$;

-- Nøglereglerne (L1a Task 2). Mindst alle tabeller, som L0's syntetiske import (test-import.sql) og e2e'en
-- (test-import-ende-til-ende.sh) skriver, og alle tabeller, deres referencer når. Begrundelsen peger på constrainten
-- eller forklarer sorteringsnøglen. Tabelnavne i skrivelistens form (public uden skema, private med »private.«).
CREATE OR REPLACE FUNCTION import_kontrol.noegleregler()
RETURNS TABLE(tabel text, art text, noegle text[], begrundelse text)
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT * FROM (VALUES
    -- Kilder og slægt (fixturens og prods faste rækker, som importens rækker peger på).
    ('source', 'sortering', ARRAY['slags','titel','udgave','aar','import_key'],
     'kun UNIQUE (import_key) WHERE import_key IS NOT NULL (source_import_key_uidx); en DAA-udgave kendes på slags, titel, '
     'udgave og år; to kilder med samme værdier og uden import_key er tvetydige'),
    ('repository', 'sortering', ARRAY['navn','adresse'],
     'ingen UNIQUE; et arkiv kendes på navn og adresse (source.repository_id)'),
    ('slaegt', 'naturlig', ARRAY['slug'], 'UNIQUE (slug) (slaegt_slug_key)'),
    ('lineage_scheme', 'naturlig', ARRAY['slaegt_id','source_id','kind'],
     'UNIQUE (slaegt_id, source_id, kind) (lineage_scheme_slaegt_id_source_id_kind_key; source_id NULL dækkes af '
     'lineage_scheme_slaegt_kind_no_source_uidx)'),
    ('lineage_scheme_entry', 'naturlig', ARRAY['scheme_id','code'],
     'UNIQUE (scheme_id, code) (lineage_scheme_entry_scheme_id_code_key)'),
    -- PR 1's fix-bølge (A1): structure_create (planens Task 5) skriver rod, underlinjer med parent_lineage_id og
    -- brorækker, så linjerne skal kunne nøgles. Ruling 12 sagde (source_id, kode); det dækker ikke roden: en rod har
    -- source_id OG kode NULL (lineage_slaegtsrod_uidx), og med Reventlows rod og L1a's nye rødder i samme tabel er de
    -- tvillinger (INDHOLDSHASH_NOEGLE_TVETYDIG, vist i fixboelge-report.md). Derfor også slaegt_id og slaegtsnavn.
    ('lineage', 'sortering', ARRAY['source_id','kode','slaegt_id','slaegtsnavn'],
     'UNIQUE (source_id, kode) for en udgaves linjer; en slægtsrod har source_id og kode NULL og er entydig ved '
     'lineage_slaegtsrod_uidx (slaegtsnavn WHERE parent_lineage_id IS NULL) og sin slægt (slaegt_id → slaegt.slug). '
     'parent_lineage_id er ikke med (den står i linjens egen linje som forælderens nøgle, så en anden forælder giver en '
     'anden linje), og navn/canonical_label er foranderligt indhold. To rødder med samme slægt og slaegtsnavn eller to '
     'linjer uden kode i samme kilde og slægt er tvetydige'),
    ('lineage_scheme_entry_lineage', 'naturlig', ARRAY['entry_id','lineage_id','relation_kind'],
     'PK (entry_id, lineage_id, relation_kind): entry og linje som referencer (deres stabile nøgler); slaegt_id er med i '
     'begge FK''er og følger af dem'),
    -- Personer og narrativer.
    ('person', 'sortering', ARRAY['<person_external_id.person_id','=person_persona'],
     'person har ingen id-frie egne kolonner, der skiller (koen m.fl. er foranderligt indhold, visning_* er cache); '
     'nøglen er personens eksterne id''er (person_external_id: kilde + record_key). Ankeret er personens identitet, så et '
     'byttet person_external_id.person_id omdøber kun personerne; tilhørsforhold ses gennem de øvrige referencer. '
     '(L1b Task 18) En person UDEN eksterne id''er (en importeret ægtefælle fra spouse_create) kendes desuden på de personas, '
     'hvis accepterede identitet peger på den (=person_persona; NULL for en person med eksterne id''er, så de nøgler er '
     'uændrede i indhold og et byttet tilhørsforhold stadig kun flytter identitetslinjerne). En person uden begge dele er '
     'kun entydig, hvis ingen anden person i basen mangler dem'),
    ('person_external_id', 'sortering', ARRAY['source_id','record_key'],
     'UNIQUE (source_id, record_key) WHERE record_key IS NOT NULL (person_external_id_source_record_key_uidx); '
     'person_id er ikke med (den peger tilbage på personens anker); record_key NULL kan være tvetydig'),
    ('narrative', 'sortering', ARRAY['subjekt_type','subjekt_id','source_id','side'],
     'ingen UNIQUE; et narrativ kendes på subjekt, kilde og side. tekst er ikke med (foranderligt indhold, og den kan '
     'rumme [[person:<id>|…]], dvs. id''er); to narrativer om samme subjekt fra samme kilde og side er tvetydige'),
    ('text_mention', 'naturlig', ARRAY['kilde_type','kilde_id','maal_type','maal_id'],
     'PK (kilde_type, kilde_id, maal_type, maal_id): to polymorfe referencer'),
    ('private.narrative_record_publication', 'naturlig', ARRAY['narrative_id'],
     'UNIQUE (narrative_id) (narrative_record_publication_narrative_id_key); record_ref er uuid'),
    ('private.narrative_legacy_publication', 'naturlig', ARRAY['narrative_id'],
     'UNIQUE (narrative_id) (narrative_legacy_publication_narrative_id_key); PK legacy_publication_ref er uuid'),
    ('private.narrative_publication_event', 'sortering',
     ARRAY['narrative_id','binding_id','legacy_publication_ref','stream_version','event_type'],
     'UNIQUE (stream_ref, stream_version), men stream_ref er en uuid uden FK; strømmen kendes i stedet på narrativ og '
     'binding/legacy-publicering, og stream_version er versionen i strømmen (ikke indsættelsesorden på tværs)'),
    ('private.person_create_receipt', 'naturlig', ARRAY['person_id'], 'PK (person_id), en reference'),
    ('private.creation_import', 'naturlig', ARRAY['import_key'], 'UNIQUE (import_key)'),
    ('private.creation_import_godkendelse', 'naturlig', ARRAY['import_id','koersel'], 'PK (import_id, koersel)'),
    ('private.creation_import_disposition', 'naturlig', ARRAY['import_id','art','noegle'],
     'UNIQUE (import_id, koersel, art, noegle). Importreferencen går via godkendelsens sammensatte FK'),
    ('private.creation_import_udskudt', 'naturlig', ARRAY['import_id','element_id','person_id'],
     'UNIQUE (import_id, element_id, person_id): en vielse (element) udskyder en partner højst én gang. family_id er en '
     'reference (familiens nøgleregel nedenfor, Task 12); promotion_id er ikke med (en uuid)'),
    -- Familier (Task 12a, B37g): en familie har ingen id-frie egne kolonner, der skiller (type er foranderligt indhold); den kendes på sine
    -- medlemmer (beregnet komponent =familie_medlemmer: personaens nøgle, rolle og ordinal, sorteret), så to familier med samme medlemmer og
    -- type er tvetydige. Et medlem kendes på sin familie, sin persona (=medlem_persona) og sin rolle.
    ('family', 'sortering', ARRAY['type','=familie_medlemmer'],
     'ingen UNIQUE; en familie kendes på type og medlemmer (family_member: persona-nøgle, rolle, ordinal)'),
    ('family_member', 'naturlig', ARRAY['family_id','=medlem_persona','rolle'],
     'PK (family_id, person_id, rolle); person_id er id-holdig og er derfor erstattet af personens persona-nøgle (=medlem_persona)'),
    -- Fakta og deres evidens (L1b Task 18: S8's fakta-, navne- og fødselsskrivning). Et faktum har ingen id-frie egne
    -- kolonner ud over type og sted; dets indhold står i påstandene (beregnet komponent =fakta_indhold, læst direkte af
    -- påstandens egne kolonner, aldrig via påstandens nøgle, så der ikke opstår en cyklus). Påstanden nøgles på sit mål
    -- (polymorf reference) og sit indhold; citationen på sin påstand, kilde og side; konklusionen er unik pr. mål.
    ('fact', 'sortering', ARRAY['subjekt_type','subjekt_id','faktatype','sted_id','=fakta_indhold'],
     'ingen UNIQUE; et faktum kendes på subjekt, type, sted og påstandenes indhold (=fakta_indhold). To fakta på samme '
     'subjekt med samme type, sted og indhold er tvetydige'),
    ('assertion', 'sortering',
     ARRAY['target_type','target_id','vaerdi_tekst','objekt_type','objekt_id','date_min','date_max','date_qualifier','date_raw'],
     'ingen UNIQUE; en påstand kendes på sit mål (faktum eller relation, polymorf), værdi (tekst, påstået entitet) og '
     'fuzzy dato. calendar, date_certainty og uforanderlig står i linjen som egne kolonner, ikke i nøglen. To ens '
     'påstande på samme mål er tvetydige'),
    ('citation', 'sortering', ARRAY['assertion_id','source_id','side','citat_tekst','citat_dato','kvalitet'],
     'ingen UNIQUE; en citation kendes på sin påstand, kilde, side og tekst. To ens citationer på samme påstand er tvetydige'),
    ('conclusion', 'naturlig', ARRAY['target_type','target_id'], 'UNIQUE (target_type, target_id) (polymorf mål)'),
    -- Promotioner (L1b Task 18): fortolkningens nøgle (indhold og version, se private.interpretation), regelen, målets art og
    -- målets nøgle (polymorf reference). Familiemål er unikke pr. tilstand (evidence.state_sha256, id-afledt og fjernet i
    -- linjen); to promotioner af samme fortolkning til samme familie er derfor tvetydige, og en genbinding efter en rettelse
    -- (to tilstande) er et fund (fail-closed) i stedet for at blive stillet tavst sammen. batch_id (en audit-batch) er undtaget i
    -- indholdshash.sql (ih_undtagelse).
    ('private.interpretation_promotion', 'sortering',
     ARRAY['interpretation_id','rule_key','rule_version','target_type','target_id'],
     'UNIQUE (interpretation_id, target_type, target_id) for andre mål end familier og (interpretation_id, evidence.state_sha256) '
     'for familier; id er en uuid. Nøglen er fortolkningens nøgle (inkl. version), regelen og målet'),
    -- Kildeposter og deres evidens.
    ('private.extraction_run', 'sortering',
     ARRAY['source_id','run_key','schema_version','extractor_version','profile_version',
           '<private.source_record.created_run_id','<private.source_persona.created_run_id'],
     'UNIQUE (source_id, run_key), men run_key er id-afledt, når den ender på en reimport-batchs manifest_sha256 '
     '(L0: run_key_prefix||manifest-sha); den indgår derfor normaliseret (import_kontrol.manifest_normaliseret: '
     'manifest-sha''en erstattes af <manifest_sha256>, prefixet bevares; L1a Task 3). En kørsel kendes på kilde, '
     'normaliseret run_key, versioner og de kildeposter og personaer, den skabte (ankre; deres nøgler peger ikke '
     'tilbage på kørslen). Kørsler med id-frit run_key (fx interpretation-proposal:<runner_manifest_sha256>) er '
     'entydige uden ankre; to manifest-afledte kørsler med samme prefix, kilde og versioner og uden ankre er tvetydige'),
    ('private.source_rendition', 'naturlig', ARRAY['source_id','rendition_key'],
     'UNIQUE (source_id, rendition_key) (source_rendition_source_id_rendition_key_key)'),
    ('private.source_record', 'naturlig', ARRAY['source_id','record_key'],
     'UNIQUE (source_id, record_key) (source_record_source_id_record_key_key); public_ref er uuid'),
    ('private.source_record_occurrence', 'naturlig', ARRAY['rendition_id','extraction_run_id','occurrence_key'],
     'UNIQUE (rendition_id, extraction_run_id, occurrence_key) (source_record_occurrence_rendition_id_extraction_run_id_occ_key)'),
    ('private.source_record_anchor_event', 'naturlig', ARRAY['occurrence_id','source_record_id','version'],
     'UNIQUE (occurrence_id, source_record_id, version) (source_record_anchor_event_occurrence_id_source_record_id_v_key)'),
    ('private.source_observation', 'sortering',
     ARRAY['occurrence_id','parent_observation_id','clause_set_seq','clause_ordinal','observation_kind',
           'page_from','page_to','char_from','char_to','verbatim_text'],
     'kun UNIQUE (parent_observation_id, coalesce(clause_set_seq,1), clause_ordinal) for klausuler '
     '(ux_source_observation_clause_ordinal); en observation kendes på forekomst, forælder, klausulplads (trykt '
     'rækkefølge, ikke indsættelsesorden), art, side, tegnspænd og tekst. To id-frit ens observationer er tvetydige'),
    ('private.source_observation_text', 'naturlig', ARRAY['observation_id','rendition_id','version'],
     'UNIQUE (observation_id, rendition_id, version) (source_observation_text_observation_id_rendition_id_version_key)'),
    ('private.source_mention', 'sortering', ARRAY['observation_id','mention_kind','char_from','char_to','verbatim_text'],
     'ingen UNIQUE; en omtale kendes på observation, art, tegnspænd og tekst'),
    ('private.source_record_placement', 'sortering',
     ARRAY['source_record_id','scheme_entry_id','header_observation_id','supersedes_placement_id','printed_number',
           'generation_local','generation_global','generation_label_raw','kuld_label','section_path'],
     'ingen UNIQUE; en placering kendes på kildepost, skemapost, overskriftsobservation, den placering den afløser og '
     'de trykte felter'),
    -- Personaer, identitet og placeringer.
    ('private.source_persona', 'naturlig', ARRAY['source_id','persona_key'],
     'UNIQUE (source_id, persona_key) (source_persona_source_id_persona_key_key)'),
    ('private.source_persona_mention', 'naturlig', ARRAY['persona_id','ordinal'],
     'UNIQUE (persona_id, ordinal) (source_persona_mention_persona_id_ordinal_key)'),
    ('private.source_persona_identity', 'naturlig', ARRAY['source_persona_id'], 'PK (source_persona_id), en reference'),
    ('private.source_persona_identity_event', 'naturlig', ARRAY['source_persona_id','version'],
     'UNIQUE (source_persona_id, version) (source_persona_identity_event_source_persona_id_version_key)'),
    ('private.source_persona_placement', 'naturlig', ARRAY['source_persona_id','record_placement_id','placement_role'],
     'UNIQUE (source_persona_id, record_placement_id, placement_role) (source_persona_placement_business_key)'),
    ('private.source_persona_placement_decision', 'naturlig', ARRAY['placement_id','version'],
     'UNIQUE (placement_id, version) (source_persona_placement_decision_placement_id_version_key)'),
    ('private.reimport_writer_profile', 'naturlig', ARRAY['source_id','profile_id'],
     'PK (source_id, profile_id); id er en uuid'),
    -- Opslagstabeller med tekstnøgler (L1a Task 3). Tekst-FK'erne til dem (interpretation.predicate og
    -- .interpretation_kind, interpretation_promotion.rule_key/.rule_version, interpretation_promotion_rule.rule_key/
    -- .predicate) erstattes som alle FK'er af den refererede rækkes nøgle; nøglen er sha'en af tekstnøglen, så et andet
    -- prædikat eller en anden regel giver en anden linje. Rækkerne seedes af schema.sql og er ens på alle baser.
    ('private.interpretation_predicate', 'naturlig', ARRAY['predicate'],
     'PK (predicate); prædikatnavnerummet (opslagstabel, seedet i schema.sql). interpretation_kind er bestemt af prædikatet'),
    ('private.interpretation_promotion_rule', 'naturlig', ARRAY['rule_key','rule_version'],
     'PK (rule_key, rule_version); opslagstabel for promotionsregler. rule_key er selv en reference til regellinjen'),
    ('private.interpretation_promotion_rule_line', 'naturlig', ARRAY['rule_key'],
     'PK (rule_key); opslagstabel (regel → prædikat, seedet i schema.sql)'),
    -- Fortolkninger (fix-runde 1, Ruling 7). interpretation_key er en deterministisk uuid af materiale med source_id
    -- (interpretation_proposal_key/_material_v2), dvs. ikke ens på kopi og prod, og bruges ikke. Nøglen bygger på
    -- indhold: kilde, prædikat, version, værdi, den afløste version (supersedes_id, rekursivt) og de citerede klausuler
    -- (beregnet komponent, import_kontrol.beregnede_komponenter).
    ('private.interpretation', 'sortering',
     ARRAY['source_id','predicate','version','value','supersedes_id','=fortolkning_citater','=fortolkning_afloest'],
     'UNIQUE (interpretation_key, version), men interpretation_key er en uuid af materiale med source_id. Et forslag '
     'kendes på kilde, prædikat, værdi og citerede klausuler (post + klausul, som writerens nøglemateriale minus source_id); '
     'en senere version desuden på den version, den afløser. To fortolkninger med samme indhold og samme citater er '
     'tvetydige (writeren afviser samme nøglemateriale to gange: REIMPORT_WRITER_INTERPRETATION_PROPOSAL_EXISTS), med én '
     'undtagelse (L1b Task 17/18): en genåbnet kørsel skriver sit eget version-1-forslag med samme indhold og citater som '
     'den forrige kørsels, der overlever fortrydelsen (kun den accepterede version slettes; boerneklausul-v1 får koersel i '
     'nøglematerialet). De to adskilles af =fortolkning_afloest: kun den nuværende kørsels forslag har en accepteret '
     'efterfølger'),
    -- Steder (L1a Task 3): parent_id er en reference uden hård FK (import_kontrol.id_referencer).
    ('place', 'sortering', ARRAY['navn','type','parent_id'],
     'ingen UNIQUE; et sted kendes på navn, type og det overordnede sted (parent_id, rekursivt). lat/lon er ikke med '
     '(foranderligt indhold). To steder med samme navn og type under samme sted er tvetydige'),
    -- Audit (indgår ikke i TOTAL; deres indhold er pr. kørsel).
    ('change_set', 'sortering', ARRAY['operation','subjekt_type','subjekt_id'],
     'audit, men narrative_publication_event.change_set_id peger på den. Ingen UNIQUE; summary rummer id''er '
     '(»person 2«), created_at og aktøren er pr. kørsel. Kendes på operation og subjekt; to ændringssæt med samme '
     'operation på samme subjekt er tvetydige'),
    ('change_event', 'ingen', NULL::text[],
     'audit: row_pk, foer og efter rummer id''er, og seq er indsættelsesorden i ændringssættet'),
    ('private.reimport_authorization', 'ingen', NULL::text[],
     'audit: nonce og expires_at er pr. kørsel, database_identity rummer basens navn, og manifest_sha256 er id-afledt'),
    ('private.reimport_batch', 'ingen', NULL::text[],
     'audit: kendes kun på autorisationen (ingen stabil nøgle) og manifest_sha256 (id-afledt)'),
    ('private.reimport_event', 'ingen', NULL::text[],
     'audit: UNIQUE (batch_id, element_id), men batchen har ingen stabil nøgle')
  ) v(tabel, art, noegle, begrundelse)
$$;

CREATE OR REPLACE FUNCTION import_kontrol.noegleregel(p_tabel text) RETURNS text[]
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT r.noegle FROM import_kontrol.noegleregler() r WHERE r.tabel=p_tabel AND r.art<>'ingen'
$$;

-- Polymorfe typer → tabel (creation_import_polymorf()'s par). Typerne er tabelnavne i public (CHECK på
-- interpretation_promotion.target_type og relation's afbildet-regel); en type uden for listen er ukendt.
CREATE OR REPLACE FUNCTION import_kontrol.polymorf_tabel(p_type text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT v.tabel FROM (VALUES ('person','person'),('family','family'),('fact','fact'),('assertion','assertion'),
    ('relation','relation'),('narrative','narrative'),('haendelse','haendelse'),('lineage','lineage'),('source','source'),
    ('coat_of_arms','coat_of_arms'),('historical_event','historical_event'),('media','media'),('estate','estate'),
    ('place','place'),('organisation','organisation'),('note','note'),('story','story')) v(type, tabel)
   WHERE v.type=p_type
$$;

-- Id-kolonner uden FK, der er referencer (L1a Task 3): behandles som en FK-kolonne (fjernes og erstattes af den
-- refererede rækkes stabile nøgle; i en nøgleregel en reference). Eksplicit liste, hver med begrundelse.
-- maal_kolonne er kolonnen i målet, værdien slås op på (NULL = målets enkeltkolonne-primærnøgle); maal_betingelse er en
-- ekstra betingelse på målet (alias m), så opslaget rammer præcis én række.
-- Fix-runde 1 (Ruling 8): en fortolknings interpretation_key (uuid uden FK, fælles for alle versioner) peger på
-- fortolkningsfamilien; den nøgles som familiens version 1 (UNIQUE (interpretation_key, version)), hvis stabile nøgle
-- bygger på indhold (nøgleregel for private.interpretation). Uuid'en selv er deterministisk af materiale med source_id
-- og bruges ikke.
DROP FUNCTION IF EXISTS import_kontrol.id_referencer();
CREATE FUNCTION import_kontrol.id_referencer()
RETURNS TABLE(tabel text, kolonne text, maal text, maal_kolonne text, maal_betingelse text, begrundelse text)
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT * FROM (VALUES
    ('place', 'parent_id', 'place', NULL::text, NULL::text,
     'stedhierarki: self-reference uden hård FK (schema.sql: place.parent_id)'),
    ('private.interpretation_party', 'interpretation_key', 'private.interpretation', 'interpretation_key', 'm.version=1',
     'partens fortolkning (PK-del, ingen FK; schema.sql: interpretation_party, skrevet af write_relation_persona)'),
    ('private.marriage_ordinal_correction', 'interpretation_key', 'private.interpretation', 'interpretation_key', 'm.version=1',
     'fortolkningsfamilien (uuid uden FK)'),
    ('private.relation_classification_event', 'interpretation_key', 'private.interpretation', 'interpretation_key',
     'm.version=1', 'fortolkningsfamilien (uuid uden FK)'),
    ('private.relation_reopen', 'interpretation_key', 'private.interpretation', 'interpretation_key', 'm.version=1',
     'fortolkningsfamilien (uuid uden FK)'),
    ('private.identity_control_parent_card', 'interpretation_key', 'private.interpretation', 'interpretation_key',
     'm.version=1', 'fortolkningsfamilien (uuid uden FK)'),
    ('private.identity_control_sample', 'interpretation_key', 'private.interpretation', 'interpretation_key', 'm.version=1',
     'fortolkningsfamilien (uuid uden FK)'),
    ('private.text_revision_reconciliation', 'old_interpretation_key', 'private.interpretation', 'interpretation_key',
     'm.version=1', 'den afløste fortolkningsfamilie (uuid uden FK)'),
    ('private.text_revision_reconciliation', 'new_interpretation_key', 'private.interpretation', 'interpretation_key',
     'm.version=1', 'den nye fortolkningsfamilie (uuid uden FK)'),
    ('paastand_korrektion', 'interpretation_id', 'private.interpretation', NULL::text, NULL::text,
     'den rettede fortolkning (uuid uden FK; schema.sql: paastand_korrektion)')
  ) v(tabel, kolonne, maal, maal_kolonne, maal_betingelse, begrundelse)
$$;

-- Beregnede nøglekomponenter (fix-runde 1, Ruling 7): en komponent »=navn« i en nøgleregel er en værdi, som rækken
-- ikke selv har som kolonne, men som udledes id-frit af andre rækker. Eksplicit liste, hver med begrundelse;
-- indholdshash.sql afviser en ukendt (INDHOLDSHASH_NOEGLEREGEL_UGYLDIG).
CREATE OR REPLACE FUNCTION import_kontrol.beregnede_komponenter()
RETURNS TABLE(tabel text, navn text, begrundelse text)
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT * FROM (VALUES
    ('fact', 'fakta_indhold',
     'faktummets påstande (assertion med dette faktum som mål): værdi, påstået entitet (polymorf, som stabil nøgle), fuzzy dato '
     'og kalender, ordnet efter den kanoniske tekst. Læst direkte af påstandens egne kolonner (aldrig påstandens nøgle, som '
     'peger på faktummet). Id''er står ikke i værdien'),
    ('person', 'person_persona',
     'for en person uden person_external_id-rækker: de accepterede personas (private.source_persona_identity, persona_key), hvis '
     'identitet peger på personen, sorteret; NULL for en person med eksterne id''er. Skelner en importeret ægtefælle fra en '
     'eksisterende person uden eksterne id''er. Persona-nøglen er id-fri (source_persona.persona_key)'),
    ('family', 'familie_medlemmer',
     'familiens medlemmer: for hver family_member-række medlemmets persona-nøgle (source_persona_identity, accepteret; ellers personens egen '
     'stabile nøgle), rolle og ordinal, ordnet efter persona-nøgle og rolle. Personens id står ikke i værdien'),
    ('family_member', 'medlem_persona',
     'medlemmets persona-nøgle (source_persona_identity, accepteret, laveste persona_key); ellers personens stabile nøgle'),
    ('private.interpretation', 'fortolkning_afloest',
     'om en anden version afløser denne (en interpretation-række med supersedes_id = denne rækkes id): en bit, ingen id. '
     'Skelner en genåbnet kørsels forslag (accepteret version 2 afløser det) fra den forrige kørsels version 1, som overlever '
     'fortrydelsen uden sin accepterede efterfølger, når de to har samme indhold og citater (L1b Task 18)'),
    ('private.interpretation', 'fortolkning_citater',
     'de citerede klausuler (interpretation_observation: observationens stabile nøgle, evidence_role, ordinal, ordnet '
     'efter ordinal). Observationens nøgle bærer posten (forekomst, helpost) og klausulen (klausulsæt, ordinal, tekst), '
     'dvs. det, writerens nøglemateriale (interpretation_proposal_key_material_v2: record_key, ordinals, text_version) '
     'binder forslaget til, uden source_id. Versioner kopierer observationerne, så hver version har sine. text_version '
     '(fix-bølgen B4) er ikke en egen komponent, men bæres af klausulsættet: write_source_text_revision skriver altid et '
     'nyt sæt (clause_set_seq n+1, parent_text_id = tekstversionen), og citater slås op i det aktuelle sæt, så et forslag '
     'efter en revision citerer andre observationer end et før, også når klausulerne er ens (observationens nøgle har '
     'clause_set_seq; testen fortolkning_efter_tekstrevision, og uden clause_set_seq bliver de tvetydige)')
  ) v(tabel, navn, begrundelse)
$$;

CREATE OR REPLACE FUNCTION import_kontrol.beregnet_komponent(p_navn text, p_tabel text, p_raekke jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_ud jsonb;
BEGIN
  IF p_navn='person_persona' AND p_tabel='person' THEN
    IF EXISTS (SELECT 1 FROM public.person_external_id e WHERE e.person_id=(p_raekke->>'id')::bigint) THEN RETURN 'null'::jsonb; END IF;
    SELECT coalesce(jsonb_agg(sp.persona_key ORDER BY sp.persona_key COLLATE "C"),'[]'::jsonb) INTO v_ud
      FROM private.source_persona_identity i JOIN private.source_persona sp ON sp.id=i.source_persona_id
     WHERE i.canonical_person_id=(p_raekke->>'id')::bigint AND i.decision_status='accepted';
    RETURN v_ud;
  END IF;
  IF p_navn='fakta_indhold' AND p_tabel='fact' THEN
    SELECT coalesce(jsonb_agg(y.j ORDER BY import_kontrol.kanonisk_tekst(y.j) COLLATE "C"),'[]'::jsonb) INTO v_ud
      FROM (SELECT jsonb_build_object(
              'vaerdi_tekst',import_kontrol.vaerdi_idfri('assertion','vaerdi_tekst',to_jsonb(a.vaerdi_tekst)),
              'objekt',CASE WHEN a.objekt_id IS NULL THEN NULL ELSE to_jsonb(import_kontrol.stabil_noegle(
                         import_kontrol.polymorf_tabel(a.objekt_type),jsonb_build_object('id',a.objekt_id))) END,
              'date_min',a.date_min,'date_max',a.date_max,'date_qualifier',a.date_qualifier,'date_certainty',a.date_certainty,
              'date_raw',a.date_raw,'calendar',a.calendar) AS j
              FROM public.assertion a WHERE a.target_type='fact' AND a.target_id=(p_raekke->>'id')::bigint) y;
    RETURN v_ud;
  END IF;
  IF p_navn='familie_medlemmer' AND p_tabel='family' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object('medlem',m.noegle,'rolle',m.rolle,'ordinal',m.ordinal) ORDER BY m.noegle COLLATE "C",m.rolle),'[]'::jsonb)
      INTO v_ud FROM (SELECT import_kontrol.beregnet_komponent('medlem_persona','family_member',to_jsonb(fm))#>>'{}' AS noegle,fm.rolle,fm.ordinal
                        FROM public.family_member fm WHERE fm.family_id=(p_raekke->>'id')::bigint) m;
    RETURN v_ud;
  END IF;
  IF p_navn='medlem_persona' AND p_tabel='family_member' THEN
    SELECT to_jsonb(coalesce((SELECT min(sp.persona_key) FROM private.source_persona_identity i JOIN private.source_persona sp ON sp.id=i.source_persona_id
                               WHERE i.canonical_person_id=(p_raekke->>'person_id')::bigint AND i.decision_status='accepted'),
                             import_kontrol.stabil_noegle('person',jsonb_build_object('id',(p_raekke->>'person_id')::bigint))))
      INTO v_ud;
    RETURN v_ud;
  END IF;
  IF p_navn='fortolkning_afloest' AND p_tabel='private.interpretation' THEN
    RETURN to_jsonb(EXISTS (SELECT 1 FROM private.interpretation s WHERE s.supersedes_id=(p_raekke->>'id')::uuid));
  END IF;
  IF p_navn='fortolkning_citater' AND p_tabel='private.interpretation' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'observation',import_kontrol.stabil_noegle('private.source_observation',jsonb_build_object('id',io.observation_id)),
             'evidence_role',io.evidence_role,'ordinal',io.ordinal) ORDER BY io.ordinal),'[]'::jsonb)
      INTO v_ud FROM private.interpretation_observation io WHERE io.interpretation_id=(p_raekke->>'id')::uuid;
    RETURN v_ud;
  END IF;
  RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s: den beregnede komponent =%s er ukendt',
    p_tabel,p_navn);
END $$;

-- Manifest-normaliseringen (L1a Task 3, indsnævringen af L0's undtagelse for extraction_run.run_key/input_sha256):
-- run_key, der ENDER på en reimport-batchs manifest_sha256 (L0's writere: run_key_prefix||manifest_sha256,
-- 'relation-persona:'||profil||':'||manifest_sha256), og input_sha256, der ER en batchs manifest_sha256, er id-afledte
-- (manifestet dækker databasens uuid'er og import.id, build_import_manifest.py). Sha'en erstattes af
-- '<manifest_sha256>', prefixet bevares. Alle andre værdier (fx 'interpretation-proposal:'||runner_manifest_sha256, en
-- kalders run_key i write_header_evidence) hashes uændret. Kun værdier lig en manifest-sha i private.reimport_batch
-- normaliseres; et mønster alene (<prefix>:<64 hex>) er ikke nok, for runner-manifestets sha har samme form.
CREATE OR REPLACE FUNCTION import_kontrol.manifest_normaliseret(p_tabel text, p_kolonne text, p_v jsonb) RETURNS jsonb
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT CASE
    WHEN p_tabel='private.extraction_run' AND p_kolonne='run_key' AND jsonb_typeof(p_v)='string'
         AND length(p_v#>>'{}')>=64 AND right(p_v#>>'{}',64) ~ '^[0-9a-f]{64}$'
         AND EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.manifest_sha256=right(p_v#>>'{}',64))
      THEN to_jsonb(left(p_v#>>'{}',length(p_v#>>'{}')-64)||'<manifest_sha256>')
    WHEN p_tabel='private.extraction_run' AND p_kolonne='input_sha256' AND jsonb_typeof(p_v)='string'
         AND EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.manifest_sha256=p_v#>>'{}')
      THEN to_jsonb('<manifest_sha256>'::text)
    ELSE p_v END
$$;

-- Kolonner, hvis værdi normaliseres ikke-injektivt (to forskellige værdier kan give samme normaliserede); en
-- nøgleregel, der bruger dem, skal sammenligne tvillinger på den normaliserede værdi.
CREATE OR REPLACE FUNCTION import_kontrol.normaliseret_kolonne(p_tabel text, p_kolonne text) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT p_tabel='private.extraction_run' AND p_kolonne IN ('run_key','input_sha256')
$$;

-- Id'er i tekst (L1a Task 3): hvert token »[[<type>:<id>|« (parse_mentions' grammatik i schema.sql: typerne og id uden
-- foranstillet nul) erstattes af »[[<type>:<stabil nøgle>|«, hvor nøglen er import_kontrol.stabil_noegle for typens
-- tabel (import_kontrol.polymorf_tabel) og id'et. Visningsteksten bevares. Fejl som stabil_noegle (fx
-- INDHOLDSHASH_NOEGLE_TVETYDIG for en person uden eksterne id'er med en tvilling, INDHOLDSHASH_REFERENCE_MANGLER for et
-- link til en række, der ikke findes, INDHOLDSHASH_NOEGLEREGEL_MANGLER for en type uden nøgleregel).
CREATE OR REPLACE FUNCTION import_kontrol.tekst_idfri(p_tekst text) RETURNS text
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_ud text:=''; v_rest text:=p_tekst; v_m text[]; v_tok text; v_pos integer; v_tabel text; v_rel regclass;
  v_pkkol text;
BEGIN
  IF p_tekst IS NULL OR strpos(p_tekst,'[[')=0 THEN RETURN p_tekst; END IF;
  LOOP
    v_m:=regexp_match(v_rest,
      '\[\[(person|estate|place|organisation|source|coat_of_arms|family|historical_event|media|lineage):(0|[1-9][0-9]*)\|');
    EXIT WHEN v_m IS NULL;
    v_tok:='[['||v_m[1]||':'||v_m[2]||'|';
    v_pos:=strpos(v_rest,v_tok);
    v_tabel:=import_kontrol.polymorf_tabel(v_m[1]);
    v_rel:=import_kontrol.relation(v_tabel);
    IF v_rel IS NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_MANGLER' USING DETAIL=format('tekst-token %s: typen har ingen tabel',v_tok);
    END IF;
    SELECT min(a.attname) INTO v_pkkol
      FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
     WHERE i.indrelid=v_rel AND i.indisprimary HAVING count(*)=1;
    -- Fix-bølgen (C2): samme vagt som id-reference-grenen i reference_noegle: en tabel uden enkeltkolonne-primærnøgle
    -- giver et INDHOLDSHASH-fund i stedet for en rå fejl fra jsonb_build_object(NULL, …).
    IF v_pkkol IS NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('tekst-token %s: tabellen %s har ikke en '
        'primærnøgle med én kolonne',v_tok,v_tabel);
    END IF;
    v_ud:=v_ud||left(v_rest,v_pos-1)||'[['||v_m[1]||':'
          ||import_kontrol.stabil_noegle(v_tabel,jsonb_build_object(v_pkkol,v_m[2]::bigint))||'|';
    v_rest:=substr(v_rest,v_pos+length(v_tok));
  END LOOP;
  RETURN v_ud||v_rest;
END $$;

-- tekst_idfri på hver streng i en jsonb-værdi (rekursivt i objekter og arrays; nøglerne røres ikke).
CREATE OR REPLACE FUNCTION import_kontrol.json_tekst_idfri(p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
BEGIN
  CASE jsonb_typeof(p_v)
    WHEN 'string' THEN
      IF strpos(p_v#>>'{}','[[')=0 THEN RETURN p_v; END IF;
      RETURN to_jsonb(import_kontrol.tekst_idfri(p_v#>>'{}'));
    WHEN 'object' THEN
      RETURN coalesce((SELECT jsonb_object_agg(e.key,import_kontrol.json_tekst_idfri(e.value)) FROM jsonb_each(p_v) e),
                      '{}'::jsonb);
    WHEN 'array' THEN
      RETURN coalesce((SELECT jsonb_agg(import_kontrol.json_tekst_idfri(x.value) ORDER BY x.nr)
                         FROM jsonb_array_elements(p_v) WITH ORDINALITY x(value, nr)),'[]'::jsonb);
    ELSE RETURN p_v;
  END CASE;
END $$;

-- En reimport-batchs manifest_sha256 som værdi (PR 1's fix-bølge, B1/B2): batchmanifestet dækker databasens uuid'er og
-- import.id (build_import_manifest.py), så sha'en er id-afledt og erstattes af '<manifest_sha256>'. Afgøres på værdien
-- (som manifest_normaliseret), ikke på navnet: en værdi, der ikke er en batchs manifest_sha256, er et fund
-- (INDHOLDSHASH_MANIFEST_UKENDT), så en anden sha under samme navn ikke stilles tavst usynlig.
CREATE OR REPLACE FUNCTION import_kontrol.manifest_vaerdi(p_sted text, p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
BEGIN
  IF jsonb_typeof(p_v)='string' AND EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.manifest_sha256=p_v#>>'{}') THEN
    RETURN to_jsonb('<manifest_sha256>'::text);
  END IF;
  RAISE EXCEPTION 'INDHOLDSHASH_MANIFEST_UKENDT' USING DETAIL=format('%s=%s er ikke en reimport-batchs manifest_sha256',
    p_sted,coalesce(p_v::text,'NULL'));
END $$;

-- De fem unummererede posters record_key (planens designvalg 8): 'record-' + private.deterministic_uuid af navnefrie
-- værdier. Uuid'en er stabil (samme input → samme nøgle på kopi og prod), ikke en database-id. PR 2 (Codex' smalle runde
-- på N1/N2): uuid-vagterne må ikke ramme den.
--   import_kontrol.uuid_pladsholder(tekst): hver uuid i teksten → '<uuid>', UNDTAGEN en uuid lige efter 'record-' (som
--     bevares eksakt, så to forskellige unummererede poster ikke falder sammen i payload-projektionen og AUDITPAYLOAD).
--   import_kontrol.elementnoegle(sted, værdi): regel elementnoegle i de lukkede projektioner. Værdien skal være en
--     streng '<operation>:<nøgle>' (operation: små bogstaver, tal og bindestreg); rummer nøglen en uuid, skal den være
--     præcis 'record-<uuid>' (små hex-cifre, som deterministic_uuid skriver). Værdien bevares eksakt. Ellers er det
--     et fund: INDHOLDSHASH_ELEMENTNOEGLE_UGYLDIG (forkert form) eller INDHOLDSHASH_JSON_UUID_RAA (anden uuid).
CREATE OR REPLACE FUNCTION import_kontrol.uuid_pladsholder(p_tekst text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT regexp_replace(p_tekst,'(?<!record-)[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
                        '<uuid>','g')
$$;

CREATE OR REPLACE FUNCTION import_kontrol.elementnoegle(p_sted text, p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog AS $$
DECLARE v_m text[];
BEGIN
  IF jsonb_typeof(p_v) IS DISTINCT FROM 'string' THEN
    RAISE EXCEPTION 'INDHOLDSHASH_ELEMENTNOEGLE_UGYLDIG' USING DETAIL=format('%s=%s er ikke en streng',p_sted,
      coalesce(p_v::text,'NULL'));
  END IF;
  v_m:=regexp_match(p_v#>>'{}','^([a-z][a-z0-9-]*):(.+)$');
  IF v_m IS NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_ELEMENTNOEGLE_UGYLDIG' USING DETAIL=format('%s=%s har ikke formen <operation>:<nøgle>',
      p_sted,p_v::text);
  END IF;
  IF v_m[2] ~ '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
     AND v_m[2] !~ '^record-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_UUID_RAA' USING DETAIL=format('%s=%s: nøglen rummer en uuid, men er ikke '
      'record-<uuid> (designvalg 8)',p_sted,p_v::text);
  END IF;
  RETURN p_v;
END $$;

-- En reference som uuid-værdi i jsonb (PR 2, N1/N2): den stabile nøgle for rækken i p_maal (enkeltkolonne-primærnøgle)
-- med den værdi. NULL/json null → json null. En værdi, der ikke er en uuid-streng eller et heltal, er et fund
-- (INDHOLDSHASH_JSON_UUID_RAA); en række, der ikke findes, giver INDHOLDSHASH_REFERENCE_MANGLER (stabil_noegle).
CREATE OR REPLACE FUNCTION import_kontrol.json_reference(p_sted text, p_maal text, p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_rel regclass:=import_kontrol.relation(p_maal); v_pkkol text;
BEGIN
  IF p_v IS NULL OR jsonb_typeof(p_v)='null' THEN RETURN 'null'::jsonb; END IF;
  SELECT min(a.attname) INTO v_pkkol
    FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=v_rel AND i.indisprimary HAVING count(*)=1;
  IF v_pkkol IS NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s: målet %s har ikke en primærnøgle med én '
      'kolonne',p_sted,p_maal);
  END IF;
  IF NOT ((jsonb_typeof(p_v)='string'
           AND p_v#>>'{}' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
          OR jsonb_typeof(p_v)='number') THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_UUID_RAA' USING DETAIL=format('%s=%s er ikke en reference til %s',p_sted,p_v::text,
      p_maal);
  END IF;
  RETURN to_jsonb(import_kontrol.stabil_noegle(p_maal,jsonb_build_object(v_pkkol,p_v)));
END $$;

-- En fortolkningsnøgle (interpretation_key, uuid) som fortolkningsfamiliens stabile nøgle: version 1 af familien, som
-- id-referencerne gør (import_kontrol.id_referencer). NULL → json null; ingen version 1 → INDHOLDSHASH_REFERENCE_MANGLER.
CREATE OR REPLACE FUNCTION import_kontrol.fortolkning_noegle(p_sted text, p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_id uuid;
BEGIN
  IF p_v IS NULL OR jsonb_typeof(p_v)='null' THEN RETURN 'null'::jsonb; END IF;
  IF NOT (jsonb_typeof(p_v)='string'
          AND p_v#>>'{}' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_UUID_RAA' USING DETAIL=format('%s=%s er ikke en fortolkningsnøgle',p_sted,p_v::text);
  END IF;
  SELECT i.id INTO v_id FROM private.interpretation i WHERE i.interpretation_key=(p_v#>>'{}')::uuid AND i.version=1;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_REFERENCE_MANGLER' USING DETAIL=format('%s=%s: ingen fortolkning med version 1',p_sted,
      p_v#>>'{}');
  END IF;
  RETURN to_jsonb(import_kontrol.stabil_noegle('private.interpretation',jsonb_build_object('id',v_id)));
END $$;

-- Id-fri projektion af jsonb-kolonner med id'er (PR 1's fix-bølge, B1, Ruling 9a; PR 2, N1). En kolonne her hashes som
-- et objekt med en lukket nøgleliste: hver nøgle har en regel, og en nøgle uden regel er et fund
-- (INDHOLDSHASH_JSON_NOEGLE_UKENDT), ligesom en værdi, der ikke er et objekt. Reglerne:
--   behold     værdien hashes uændret; rummer den en uuid (også inde i en streng), er det et fund
--              (INDHOLDSHASH_JSON_UUID_RAA): en rå uuid skal omsættes til en stabil nøgle eller fjernes med begrundelse;
--   fjern      nøglen udelades (begrundelse: id pr. base, aktør);
--   manifest   import_kontrol.manifest_vaerdi;
--   elementnoegle runnerens elementnøgle '<operation>:<record_key>', valideret og bevaret eksakt; record_key må kun
--              rumme en uuid som 'record-<uuid>' (import_kontrol.elementnoegle; Codex' smalle runde på N1/N2);
--   reference  værdien (uuid) erstattes af den refererede rækkes stabile nøgle i maal (import_kontrol.json_reference);
--   fortolkning værdien (interpretation_key) erstattes af fortolkningsfamiliens stabile nøgle;
--   overskrift_ids (L1a Task 7) et objekt {niveau: uuid} med niveauerne linje, slaegtled, kuld og aegteskab; hver værdi
--              erstattes af den refererede rækkes stabile nøgle i maal (import_kontrol.overskrift_ids). Et ukendt niveau
--              er INDHOLDSHASH_JSON_NOEGLE_UKENDT, en værdi, der ikke er en uuid-streng, INDHOLDSHASH_JSON_UUID_RAA.
-- Kolonner med id'er, hvis id-frie indhold står i andre kolonner, er i stedet undtaget helt (indholdshash.sql:
-- ih_undtagelse). Generel regel (PR 2): jsonb i en hashet kolonne skal enten stå her (lukket), være undtaget eller være
-- uden id'er; den generelle håndhævelse for alle jsonb-kolonner er ikke indført (README, »Kendte rester«).
-- Nærmeste-reglens overskrifter (L1a Task 7, reglen overskrift_ids): {niveau: observations-uuid} → {niveau: stabil nøgle}.
-- Lukket niveauliste (som private.placement_header_violations); en værdi skal være en uuid-streng.
CREATE OR REPLACE FUNCTION import_kontrol.overskrift_ids(p_sted text, p_maal text, p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_ukendt text; v_ud jsonb:='{}'::jsonb; v_e record;
BEGIN
  IF p_v IS NULL OR jsonb_typeof(p_v)='null' THEN RETURN 'null'::jsonb; END IF;
  IF jsonb_typeof(p_v)<>'object' THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL=format('%s er ikke et objekt',p_sted);
  END IF;
  SELECT string_agg(e.key,', ' ORDER BY e.key COLLATE "C") INTO v_ukendt FROM jsonb_object_keys(p_v) e(key)
   WHERE e.key NOT IN ('linje','slaegtled','kuld','aegteskab');
  IF v_ukendt IS NOT NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL=format('%s: niveauet %s har ingen regel '
      '(import_kontrol.overskrift_ids)',p_sted,v_ukendt);
  END IF;
  FOR v_e IN SELECT e.key, e.value FROM jsonb_each(p_v) e ORDER BY e.key COLLATE "C" LOOP
    IF NOT (jsonb_typeof(v_e.value)='string'
            AND v_e.value#>>'{}' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') THEN
      RAISE EXCEPTION 'INDHOLDSHASH_JSON_UUID_RAA' USING DETAIL=format('%s.%s=%s er ikke en reference til %s',p_sted,
        v_e.key,v_e.value::text,p_maal);
    END IF;
    v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.json_reference(p_sted||'.'||v_e.key,p_maal,v_e.value));
  END LOOP;
  RETURN v_ud;
END $$;

DROP FUNCTION IF EXISTS import_kontrol.json_kolonne_regler();
CREATE FUNCTION import_kontrol.json_kolonne_regler()
RETURNS TABLE(tabel text, kolonne text, noegle text, regel text, maal text, begrundelse text)
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT * FROM (VALUES
    -- private.clause_disposition.evidence: skrevet af clause_write_set (clause_evidence, clause_revision,
    -- source_text_revision: batch_id, element_id, manifest_sha256, clause_rules_version), write_clause_revision og
    -- write_source_text_revision (… replaced_by_clause_set_seq; source_text_revision også text_id) og
    -- write_interpretation_proposal (batch_id, extraction_run_id, manifest_sha256, element_id); schema.sql ~4825,
    -- ~4892, ~5169-5184, ~5584.
    ('private.clause_disposition', 'evidence', 'batch_id', 'fjern', NULL::text, 'uuid på reimport-batchen (pr. base)'),
    ('private.clause_disposition', 'evidence', 'extraction_run_id', 'fjern', NULL,
     'uuid på fortolkningskørslen; kørslen hashes i sin egen linje (extraction_run, run_key)'),
    ('private.clause_disposition', 'evidence', 'manifest_sha256', 'manifest', NULL,
     'batchens manifest_sha256 (v_batch.manifest_sha256 / p_ctx->>''manifest_sha256''): id-afledt, normaliseres'),
    ('private.clause_disposition', 'evidence', 'element_id', 'elementnoegle', NULL,
     'runnerens elementnøgle (clause-evidence:<record_key>, interpretation-proposal:<record_key> …): id-fri (M4)'),
    ('private.clause_disposition', 'evidence', 'clause_rules_version', 'behold', NULL,
     'segmenteringens regelversion (payload)'),
    ('private.clause_disposition', 'evidence', 'replaced_by_clause_set_seq', 'behold', NULL,
     'det afløsende klausulsæts nummer'),
    ('private.clause_disposition', 'evidence', 'text_id', 'reference', 'private.source_observation_text',
     'den nye tekstversion, det gamle sæt blev erstattet af (write_source_text_revision trin 7); som tekstversionens '
     'stabile nøgle (helpost, rendition, version)'),
    -- private.source_observation_text.evidence: kun write_source_text_revision skriver tabellen (trin 4, schema.sql
    -- ~5151-5160).
    ('private.source_observation_text', 'evidence', 'batch_id', 'fjern', NULL, 'uuid på reimport-batchen (pr. base)'),
    ('private.source_observation_text', 'evidence', 'element_id', 'elementnoegle', NULL,
     'runnerens elementnøgle source-text-revision:<record_key>: id-fri (M4)'),
    ('private.source_observation_text', 'evidence', 'manifest_sha256', 'manifest', NULL,
     'batchens manifest_sha256: id-afledt, normaliseres'),
    ('private.source_observation_text', 'evidence', 'profile_id', 'behold', NULL,
     'writer-profilens navn (tekst fra profilen, ikke en række-id)'),
    ('private.source_observation_text', 'evidence', 'profile_sha256', 'behold', NULL,
     'reimport_canonical_json_sha256 af profilens writer_config (kilde-uafhængig konfiguration, ingen række-id''er)'),
    ('private.source_observation_text', 'evidence', 'projection_rule', 'behold', NULL, 'tekstprojektionens regel (payload)'),
    ('private.source_observation_text', 'evidence', 'segmenter_version', 'behold', NULL, 'segmenterens version (payload)'),
    ('private.source_observation_text', 'evidence', 'before_text_id', 'reference', 'private.source_observation_text',
     'den forrige gældende tekstversion (NULL = basisteksten); som dens stabile nøgle'),
    ('private.source_observation_text', 'evidence', 'before_text_sha256', 'behold', NULL, 'sha af helpostens tekst før'),
    ('private.source_observation_text', 'evidence', 'after_text_sha256', 'behold', NULL, 'sha af den nye tekst'),
    ('private.source_observation_text', 'evidence', 'actor_name', 'fjern', NULL, 'redaktørens navn (aktør)'),
    -- private.interpretation.decision_evidence: forældelsen ved en tekstrevision
    -- (private.supersede_for_text_revision, kaldt af write_source_text_revision trin 5, schema.sql ~5164-5167, ~24116).
    -- interpretation_accept (7b L1b Task 6) skriver {rule, package_sha256, batch_id}; family_id og method skrives af familie-accept-v1 (B32).
    -- Importens øvrige writere skriver ikke decision_evidence (NULL); redaktionelle afgørelser ligger uden for importen.
    ('private.interpretation', 'decision_evidence', 'batch_id', 'fjern', NULL, 'uuid på reimport-batchen (pr. base)'),
    ('private.interpretation', 'decision_evidence', 'element_id', 'elementnoegle', NULL,
     'runnerens elementnøgle source-text-revision:<record_key>: id-fri'),
    ('private.interpretation', 'decision_evidence', 'manifest_sha256', 'manifest', NULL,
     'batchens manifest_sha256: id-afledt, normaliseres'),
    ('private.interpretation', 'decision_evidence', 'text_id_before', 'reference', 'private.source_observation_text',
     'tekstversionen før revisionen (NULL = basisteksten)'),
    ('private.interpretation', 'decision_evidence', 'text_id_after', 'reference', 'private.source_observation_text',
     'den nye tekstversion'),
    ('private.interpretation', 'decision_evidence', 'text_version_after', 'behold', NULL, 'den nye tekstversions nummer'),
    ('private.interpretation', 'decision_evidence', 'before_text_sha256', 'behold', NULL, 'sha af teksten før'),
    ('private.interpretation', 'decision_evidence', 'after_text_sha256', 'behold', NULL, 'sha af teksten efter'),
    ('private.interpretation', 'decision_evidence', 'basis', 'behold', NULL, 'afgørelsens grundlag (source_text_revision)'),
    ('private.interpretation', 'decision_evidence', 'rule', 'behold', NULL, 'importens acceptregel (pakke-accept-v1 m.fl.)'),
    ('private.interpretation', 'decision_evidence', 'package_sha256', 'behold', NULL, 'S3-pakkens sha, accepten står på'),
    ('private.interpretation', 'decision_evidence', 'family_id', 'fjern', NULL,
     'familiens id (basens identity, familie-accept-v1, B32); familien hashes i sine egne rækker'),
    ('private.interpretation', 'decision_evidence', 'method', 'behold', NULL, 'family-structure-v1: ægteskabets læsere kræver den'),
    -- private.interpretation_promotion.evidence (L1b Task 18): skrevet af red_promote_interpretations_batch ({promotion_kind,
    -- preview_hash}) og af familiebindingen (promote_interpretation_family: {promotion_kind, family_id, state_sha256,
    -- preview_sha256, vielse_fact_id, supersedes_promotion_id}); schema.sql ~15920 og ~24810-24830. En ændring i evidensen
    -- skal ændre TOTAL (testen indholdsnoegle_aendring_aendrer_total): promotion_kind og de referencer, der står som
    -- stabile nøgler, indgår; hashes over id-holdig tilstand fjernes og står i målets egne rækker.
    ('private.interpretation_promotion', 'evidence', 'promotion_kind', 'behold', NULL::text,
     'promotionens art (validated_rule, structural_family): tekst fra writeren'),
    ('private.interpretation_promotion', 'evidence', 'family_id', 'reference', 'family',
     'familien, bindingen peger på; som familiens stabile nøgle (medlemmer og type)'),
    ('private.interpretation_promotion', 'evidence', 'vielse_fact_id', 'reference', 'fact',
     'vielsesfaktummet (NULL for andre bindinger); som faktummets stabile nøgle'),
    ('private.interpretation_promotion', 'evidence', 'supersedes_promotion_id', 'reference', 'private.interpretation_promotion',
     'den promotion, en rettelse afløser (NULL for en første binding); som dens stabile nøgle'),
    ('private.interpretation_promotion', 'evidence', 'state_sha256', 'fjern', NULL,
     'sha af familiens tilstand (medlemmernes person-id''er, evidence.state_sha256 i familiebindingen): id-afledt'),
    ('private.interpretation_promotion', 'evidence', 'preview_sha256', 'fjern', NULL,
     'sha af relationsbatchens preview (elementer med fortolknings- og person-id''er): id-afledt'),
    ('private.interpretation_promotion', 'evidence', 'preview_hash', 'fjern', NULL,
     'sha af assertion-previewet (items med fortolknings-id''er): id-afledt'),
    -- private.source_record_placement_decision.evidence (L1a Task 7): importens v1-afgørelse fra
    -- private.write_record_placement_import ({rule_version, header_ids, element_id}; planen i
    -- private.record_placement_plan). Ceremoniens øvrige nøgler (basis, record_key, manifest_sha256 …) står kun i
    -- migrationsafgørelser uden for importen og har bevidst ingen regel: i en importafgørelse er de et fund.
    ('private.source_record_placement_decision', 'evidence', 'rule_version', 'behold', NULL,
     'overskriftskørslens run_key (payloadens header_run_key): id-fri tekst'),
    ('private.source_record_placement_decision', 'evidence', 'element_id', 'elementnoegle', NULL,
     'runnerens elementnøgle record-placement:<record_key> (også record-<uuid>): id-fri (M4)'),
    ('private.source_record_placement_decision', 'evidence', 'header_ids', 'overskrift_ids', 'private.source_observation',
     'nærmeste-reglens overskrifter {niveau: observations-uuid}; uuid''en afledes af renditionens id (pr. base) og '
     'erstattes af observationens stabile nøgle (import_kontrol.overskrift_ids)')
  ) v(tabel, kolonne, noegle, regel, maal, begrundelse)
$$;

CREATE OR REPLACE FUNCTION import_kontrol.json_kolonne_idfri(p_tabel text, p_kolonne text, p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_ukendt text; v_ud jsonb:='{}'::jsonb; v_e record; v_r record; v_sted text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM import_kontrol.json_kolonne_regler() r WHERE r.tabel=p_tabel AND r.kolonne=p_kolonne)
     OR p_v IS NULL OR jsonb_typeof(p_v)='null' THEN
    RETURN p_v;
  END IF;
  IF jsonb_typeof(p_v)<>'object' THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL=format('%s.%s er ikke et objekt',p_tabel,p_kolonne);
  END IF;
  SELECT string_agg(e.key,', ' ORDER BY e.key COLLATE "C") INTO v_ukendt FROM jsonb_each(p_v) e
   WHERE NOT EXISTS (SELECT 1 FROM import_kontrol.json_kolonne_regler() r
                      WHERE r.tabel=p_tabel AND r.kolonne=p_kolonne AND r.noegle=e.key);
  IF v_ukendt IS NOT NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL=format('%s.%s: nøglen %s har ingen regel i '
      'import_kontrol.json_kolonne_regler()',p_tabel,p_kolonne,v_ukendt);
  END IF;
  FOR v_e IN SELECT e.key, e.value FROM jsonb_each(p_v) e ORDER BY e.key COLLATE "C" LOOP
    SELECT r.regel, r.maal INTO v_r FROM import_kontrol.json_kolonne_regler() r
     WHERE r.tabel=p_tabel AND r.kolonne=p_kolonne AND r.noegle=v_e.key;
    v_sted:=p_tabel||'.'||p_kolonne||'.'||v_e.key;
    IF v_r.regel='behold' THEN
      IF v_e.value::text ~ '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' THEN
        RAISE EXCEPTION 'INDHOLDSHASH_JSON_UUID_RAA' USING DETAIL=format('%s rummer en rå uuid (%s); omsæt den til en '
          'stabil nøgle (reference) eller fjern den med begrundelse',v_sted,v_e.value::text);
      END IF;
      v_ud:=v_ud||jsonb_build_object(v_e.key,v_e.value);
    ELSIF v_r.regel='elementnoegle' THEN
      v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.elementnoegle(v_sted,v_e.value));
    ELSIF v_r.regel='manifest' THEN
      v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.manifest_vaerdi(v_sted,v_e.value));
    ELSIF v_r.regel='reference' THEN
      v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.json_reference(v_sted,v_r.maal,v_e.value));
    ELSIF v_r.regel='fortolkning' THEN
      v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.fortolkning_noegle(v_sted,v_e.value));
    ELSIF v_r.regel='overskrift_ids' THEN
      v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.overskrift_ids(v_sted,v_r.maal,v_e.value));
    ELSIF v_r.regel<>'fjern' THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s: reglen %s er ukendt',v_sted,v_r.regel);
    END IF;
  END LOOP;
  RETURN v_ud;
END $$;

-- En ikke-reference-kolonnes id-fri værdi: manifest-normaliseringen, id'er i tekst og (fix-bølgen, B1) de lukkede
-- jsonb-projektioner. Bruges både i den id-fri række (indholdshash.sql) og for nøglereglernes egne komponenter
-- (stabil_noegle), så nøgle og linje ser samme værdi.
CREATE OR REPLACE FUNCTION import_kontrol.vaerdi_idfri(p_tabel text, p_kolonne text, p_v jsonb) RETURNS jsonb
LANGUAGE sql VOLATILE SET search_path = pg_catalog AS $$
  SELECT import_kontrol.json_tekst_idfri(import_kontrol.json_kolonne_idfri(p_tabel,p_kolonne,
           import_kontrol.manifest_normaliseret(p_tabel,p_kolonne,p_v)))
$$;

-- Payload-nøgler med en eksplicit regel i audit-payload-projektionen (L1a Task 3; fix-runde 1, review I2; PR 1's
-- fix-bølge, B2/B3):
--   behold    sha-nøgler, hvis grundlag er id-frit; de står i projektionen;
--   fjern     nøgler, der fjernes (hele værdien), hver med begrundelse: sha'er over id-holdig tilstand, aktørnavne og
--             heltals-id'er under nøgler, der ikke ender på _id;
--   manifest  en reimport-batchs manifest_sha256 (id-afledt): erstattes af '<manifest_sha256>' efter værdien
--             (import_kontrol.manifest_vaerdi; en anden værdi er INDHOLDSHASH_MANIFEST_UKENDT);
--   maengde   et array, som writeren ordner efter en uuid (id-afledt rækkefølge): elementerne projiceres og sorteres
--             bytevis efter deres kanoniske tekst, så kun mængden indgår.
-- En anden nøgle, der ender på sha256, er et fund (INDHOLDSHASH_PAYLOAD_SHA_UKENDT; fail-closed): den næste klasse skal
-- tage stilling i stedet for, at en id-fri sha stilles tavst usynlig. Reglerne gælder på alle niveauer, også inde i
-- result_receipt (fix-bølgen B2: før blev kvitteringen fjernet helt). Nøglen er kun navnet: et navn, der er id-frit i
-- én writer og id-afledt i en anden, skal have én regel for begge (se sheet_sha256).
-- Gennemgået for L1a's writere (B3; schema.sql): red_apply_reimport_source_evidence og _person_create (payloaden som
-- før), write_clause_evidence/write_clause_revision/write_source_text_revision (clause_write_prepare's nøglesæt og
-- kvitteringen i eventet), write_interpretation_proposal (result_receipt: claims og clause_dispositions),
-- write_record_persona, write_relation_persona og write_relation_person_create (result_receipt). write_header_evidence
-- skriver ingen reimport_event (kalderens run_key/input_sha256 står i extraction_run og hashes dér).
DROP FUNCTION IF EXISTS import_kontrol.payload_sha_tilladt();
CREATE OR REPLACE FUNCTION import_kontrol.payload_noegler()
RETURNS TABLE(noegle text, regel text, begrundelse text)
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT * FROM (VALUES
    ('rendition_content_sha256', 'behold', 'sha af renditionens indhold (bogteksten); build_import_manifest.py:_kildefelter'),
    ('placement_basis_sha256', 'behold', 'pakkens id-frie hash af placeringens indhold (grundlaget); build_import_manifest.py'),
    ('placement_review_sha256', 'behold',
     'input_sha256(art, grundlag): grundlaget uden database-felter; build_import_manifest.py'),
    ('placement_decision_sha256', 'behold', 'kanonisk sha af afgørelsen (valg og input_sha256); build_import_manifest.py'),
    ('runner_manifest_sha256', 'behold',
     'fortolkningsrunnerens manifest (build_43b_manifest.build_manifest): records, ledger-sha, profil, prompt, model, '
     'restore_identity og kildens source_id, men ingen række-id''er fra målbasen. Manifestet bygges én gang og afspilles '
     'uændret på kopi og prod, så værdien er ens dér; samme værdi som kørslens run_key/input_sha256, som hashes'),
    ('verbatim_sha256', 'behold',
     'sha af en citeret klausuls ordrette tekst (write_interpretation_proposal: cited_clauses[].verbatim_sha256)'),
    ('authorized_payload_sha256', 'fjern',
     'reimport_canonical_json_sha256 af den autoriserede payload med uuid''er (source_record_placement_id, '
     'source_persona_id); red_apply_reimport_person_create'),
    ('source_payload_sha256', 'fjern', 'en tidligere person_creates authorized_payload_sha256 (id-afledt, se ovenfor)'),
    ('s3_pakke_sha256', 'behold', 'S3-pakkens indhold, bundet til de autoriserede S3-manifester af import_godkendelse'),
    ('afgoerelse_sha256', 'behold', 'afgørelsesfilens hash, godkendt sammen med dispositionerne af import_godkendelse'),
    ('state_sha256', 'fjern', 'sha af narrativets publiceringstilstand med person-, narrativ- og bindings-id''er'),
    ('publication_state_sha256', 'fjern', 'som state_sha256 (narrative_publication_state, id-holdig)'),
    -- Fix-bølgen B3: klausul-writerne (clause_write_prepare's nøglesæt; build_source_text_revision_manifest.py,
    -- clause_segment.py) og deres kvitteringer.
    ('ledger_sha256', 'behold',
     'segmenteringens ledger (clause_segment.build_record_ledger: record_key, occurrence_key, klausuler uden tekst): id-fri'),
    ('parent_verbatim_sha256', 'behold', 'sha af helpostens gældende tekst (clause_write_prepare kontrollerer den mod basen)'),
    ('rendition_projection_sha256', 'behold', 'sha af renditionens tekstprojektion (bogteksten)'),
    ('replaces_clause_set_sha256', 'behold',
     'private.clause_set_sha256: ordinal, offsets, klassifikation, flag og tekst-sha pr. klausul; ingen id''er'),
    ('before_clause_set_sha256', 'behold', 'private.clause_set_sha256 (se replaces_clause_set_sha256)'),
    ('after_clause_set_sha256', 'behold', 'private.clause_set_sha256 (se replaces_clause_set_sha256)'),
    ('clause_set_sha256', 'behold', 'private.clause_set_sha256 (write_relation_persona''s payload)'),
    ('before_text_sha256', 'behold', 'sha af helpostens tekst før revisionen (source_text_revision)'),
    ('after_text_sha256', 'behold', 'sha af revisionens nye tekst (= sha af payloadens verbatim_text, kontrolleret)'),
    ('mention_text_sha256', 'behold', 'sha af omtalens tekst (write_record_persona, record_persona_create)'),
    ('sheet_sha256', 'fjern',
     'kortarkets manifest-sha (record_persona_ceremoni.sql): manifestlinjerne bærer person_id, mention_id og '
     'helpost_observation_id, dvs. id-afledt. Samme navn i write_relation_persona''s payload (navnegrundlagets ark) er '
     'måske id-frit, men får samme regel (navnekollision, se fixboelge-report.md)'),
    -- Fix-bølgen B2: kvitteringerne (result_receipt) rekursivt.
    ('value_sha256', 'behold',
     'interpretation_proposal_canonical_json_sha256 af den normaliserede værdi (write_interpretation_proposal): id-fri'),
    ('key_material_sha256', 'fjern',
     'sha af nøglematerialet (interpretation_proposal_key_material*: source_id indgår), id-afledt'),
    ('row_sha256', 'fjern',
     'sha af en kvitteringsrække (interpretation_proposal_*_receipt: interpretation_id, observation_id, created_at …)'),
    ('manifest_sha256', 'manifest',
     'reimport-batchens manifest_sha256 i en dispositions evidence (write_interpretation_proposal''s kvittering, '
     'clause_write_set): id-afledt'),
    ('family_member_keys', 'fjern',
     'write_relation_person_create: [family_id, person_id, rolle] med heltals-id''er; familien og medlemmerne hashes i '
     'deres egne linjer'),
    -- (PR 2, N2: parties_dropped og binding_loss har nu en regel i import_kontrol.payload_referencer().)
    ('clause_dispositions', 'maengde',
     'write_interpretation_proposal''s kvittering: dispositioner ordnet efter observation_id::text (uuid)'),
    -- Aktørens navn (som kolonnereglen aktoer i indholdshash.sql; fix-bølgen C1's eksplicitte liste).
    ('created_by_name', 'fjern', 'redaktørens navn'),
    ('decided_by_name', 'fjern', 'redaktørens navn (fx en dispositions kvittering)'),
    ('promoted_by_name', 'fjern', 'redaktørens navn'),
    ('reopened_by_name', 'fjern', 'redaktørens navn')
  ) v(noegle, regel, begrundelse)
$$;

-- Payload-nøgler, hvis værdi er en reference (PR 2, N2: Codex' runde 2 på fix-bølgen). De gælder FØR mønstrene
-- (_id/_ids, uuid-strenge), så tilhørsforholdet ikke filtreres ud: værdien (en uuid, et heltal eller et array af dem)
-- erstattes af den refererede rækkes stabile nøgle, og arrays sorteres som mængder EFTER omsætningen.
--   reference           én reference til maal (import_kontrol.json_reference; null bevares);
--   reference_maengde   et array af referencer til maal → sorteret array af stabile nøgler;
--   fortolkning_maengde et array af interpretation_key'er → sorteret array af fortolkningsfamiliernes stabile nøgler;
--   parter              write_source_text_revision's parties_dropped: to_jsonb(interpretation_party_current) pr. part,
--                       lukket nøgleliste (import_kontrol.part_idfri), sorteret efter projektionen;
--   promotioner         binding_loss/expected_binding_loss: en promotion har ingen stabil nøgle (README, »Rester«), så et
--                       ikke-tomt array er et fund (INDHOLDSHASH_NOEGLEREGEL_MANGLER); et tomt array bevares.
-- En reference, der ikke kan omsættes (rækken findes ikke, værdien er ikke en uuid), er et fund.
CREATE OR REPLACE FUNCTION import_kontrol.payload_referencer()
RETURNS TABLE(noegle text, regel text, maal text, begrundelse text)
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT * FROM (VALUES
    ('parent_observation_id', 'reference', 'private.source_observation',
     'helposten (clause_evidence, clause_revision, source_text_revision): observationens stabile nøgle'),
    ('run_id', 'reference', 'private.extraction_run',
     'kørslen, writeren skrev under (clause_write_prepare, write_interpretation_proposal): kørslens stabile nøgle'),
    ('text_id', 'reference', 'private.source_observation_text',
     'den nye tekstversion (source_text_revision): tekstversionens stabile nøgle'),
    ('before_text_id', 'reference', 'private.source_observation_text',
     'den forrige tekstversion (NULL = basisteksten)'),
    ('personas_on_old_set', 'reference_maengde', 'private.source_persona',
     'source_text_revision: personas med mention på det gamle sæt (skrives ikke om; kvitteringen er eneste spor)'),
    ('superseded_keys', 'fortolkning_maengde', NULL,
     'source_text_revision: de forældede fortolkningsnøgler (ordnet efter uuid)'),
    ('expected_superseded_keys', 'fortolkning_maengde', NULL,
     'source_text_revision-payloaden: de forventede forældede fortolkningsnøgler'),
    ('parties_dropped', 'parter', NULL,
     'source_text_revision: parterne på det gamle sæt (skrives ikke om; kvitteringen er eneste spor)'),
    ('binding_loss', 'promotioner', NULL, 'source_text_revision: de bindinger, revisionen ugyldiggør'),
    ('expected_binding_loss', 'promotioner', NULL, 'source_text_revision-payloaden: de forventede bindingstab')
  ) v(noegle, regel, maal, begrundelse)
$$;

-- En parts række (to_jsonb(private.interpretation_party_current)) id-frit med lukket nøgleliste: interpretation_key →
-- fortolkningsfamiliens stabile nøgle, source_persona_id → personaens stabile nøgle, party_role/version/
-- marriage_ordinal/post_offset/origin beholdes, origin_ref (relation_persona: batchens uuid; andre oprindelser: en
-- række-id) og created_at fjernes. En anden nøgle er INDHOLDSHASH_JSON_NOEGLE_UKENDT.
CREATE OR REPLACE FUNCTION import_kontrol.part_idfri(p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_ukendt text;
BEGIN
  IF jsonb_typeof(p_v)<>'object' THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL='parties_dropped: et element er ikke et objekt';
  END IF;
  SELECT string_agg(e.key,', ' ORDER BY e.key COLLATE "C") INTO v_ukendt FROM jsonb_object_keys(p_v) e(key)
   WHERE e.key NOT IN ('interpretation_key','party_role','version','source_persona_id','marriage_ordinal','post_offset',
                       'origin','origin_ref','created_at');
  IF v_ukendt IS NOT NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL=format('parties_dropped: nøglen %s har ingen regel '
      '(import_kontrol.part_idfri)',v_ukendt);
  END IF;
  RETURN jsonb_build_object(
    'fortolkning',import_kontrol.fortolkning_noegle('parties_dropped.interpretation_key',p_v->'interpretation_key'),
    'persona',import_kontrol.json_reference('parties_dropped.source_persona_id','private.source_persona',
                                            p_v->'source_persona_id'),
    'party_role',p_v->'party_role','version',p_v->'version','marriage_ordinal',p_v->'marriage_ordinal',
    'post_offset',p_v->'post_offset','origin',p_v->'origin');
END $$;

CREATE OR REPLACE FUNCTION import_kontrol.payload_reference(p_noegle text, p_regel text, p_maal text, p_v jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_sted text:='payload.'||p_noegle;
BEGIN
  IF p_regel='reference' THEN
    RETURN import_kontrol.json_reference(v_sted,p_maal,p_v);
  END IF;
  IF p_v IS NULL OR jsonb_typeof(p_v)='null' THEN RETURN 'null'::jsonb; END IF;
  IF jsonb_typeof(p_v)<>'array' THEN
    RAISE EXCEPTION 'INDHOLDSHASH_JSON_NOEGLE_UKENDT' USING DETAIL=format('%s er ikke et array (regel %s)',v_sted,p_regel);
  END IF;
  IF p_regel='promotioner' THEN
    IF jsonb_array_length(p_v)>0 THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_MANGLER' USING DETAIL=format('%s: %s promotion(er); en promotion har ingen '
        'stabil nøgle (private.interpretation_promotion)',v_sted,jsonb_array_length(p_v));
    END IF;
    RETURN '[]'::jsonb;
  END IF;
  RETURN coalesce((SELECT jsonb_agg(y.v ORDER BY import_kontrol.kanonisk_tekst(y.v) COLLATE "C")
                     FROM (SELECT CASE p_regel
                                    WHEN 'reference_maengde' THEN import_kontrol.json_reference(v_sted,p_maal,x.value)
                                    WHEN 'fortolkning_maengde' THEN import_kontrol.fortolkning_noegle(v_sted,x.value)
                                    WHEN 'parter' THEN import_kontrol.part_idfri(x.value) END AS v
                             FROM jsonb_array_elements(p_v) x(value)) y),'[]'::jsonb);
END $$;

-- Audit-payload-projektionen (L1a Task 3, Ruling 2): reimport_event.payload uden id'er, så writerens input (fx et navn)
-- indgår i TOTAL. Rekursivt: nøgler, der ender på _id eller _ids, fjernes; strenge, der er en uuid, fjernes (som
-- objektværdi med nøglen, som array-element); en uuid inde i en længere streng erstattes af '<uuid>'; nøgler med regel
-- fjern i payload_noegler() fjernes; en nøgle, der ender på sha256 uden regel dér, giver INDHOLDSHASH_PAYLOAD_SHA_UKENDT
-- (fix-runde 1; før: fjernet tavst); id'er i tekst erstattes (tekst_idfri). Fix-bølgen (B2): nøgler, der ender på _at
-- (tidsstempler i kvitteringer, fx created_at/decided_at og to_jsonb af en række), fjernes; regel manifest og maengde (se
-- payload_noegler); result_receipt projiceres rekursivt som resten. Heltals-id'er under andre nøgler kan ikke kendes og
-- ville slippe igennem (de kendte står som fjern, fx family_member_keys); ende-til-ende-testen med to baser fanger det
-- for de klasser, den kører.
CREATE OR REPLACE FUNCTION import_kontrol.payload_idfri(p_v jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE c_uuid constant text:='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'; v_ukendt text;
  v_ud jsonb:='{}'::jsonb; v_e record; v_regel text; v_ref record;
BEGIN
  CASE jsonb_typeof(p_v)
    WHEN 'string' THEN
      RETURN to_jsonb(import_kontrol.tekst_idfri(import_kontrol.uuid_pladsholder(p_v#>>'{}')));
    WHEN 'object' THEN
      SELECT string_agg(e.key,', ' ORDER BY e.key COLLATE "C") INTO v_ukendt FROM jsonb_each(p_v) e
       WHERE e.key ~ 'sha256$' AND NOT EXISTS (SELECT 1 FROM import_kontrol.payload_noegler() n WHERE n.noegle=e.key);
      IF v_ukendt IS NOT NULL THEN
        RAISE EXCEPTION 'INDHOLDSHASH_PAYLOAD_SHA_UKENDT' USING DETAIL=format('nøglen %s har ingen regel i '
          'import_kontrol.payload_noegler() (behold med id-frit grundlag eller fjern med begrundelse)',v_ukendt);
      END IF;
      FOR v_e IN SELECT e.key, e.value FROM jsonb_each(p_v) e ORDER BY e.key COLLATE "C" LOOP
        -- PR 2 (N2): referencerne først, så tilhørsforholdet ikke filtreres ud af mønstrene nedenfor.
        SELECT r.regel, r.maal INTO v_ref FROM import_kontrol.payload_referencer() r WHERE r.noegle=v_e.key;
        IF v_ref.regel IS NOT NULL THEN
          v_ud:=v_ud||jsonb_build_object(v_e.key,import_kontrol.payload_reference(v_e.key,v_ref.regel,v_ref.maal,v_e.value));
          CONTINUE;
        END IF;
        CONTINUE WHEN v_e.key ~ '_ids?$' OR v_e.key ~ '_at$'
                   OR (jsonb_typeof(v_e.value)='string' AND v_e.value#>>'{}' ~ ('^'||c_uuid||'$'));
        v_regel:=(SELECT n.regel FROM import_kontrol.payload_noegler() n WHERE n.noegle=v_e.key);
        CONTINUE WHEN v_regel='fjern';
        v_ud:=v_ud||jsonb_build_object(v_e.key,CASE
          WHEN v_regel='manifest' THEN import_kontrol.manifest_vaerdi('payload.'||v_e.key,v_e.value)
          WHEN v_regel='maengde' AND jsonb_typeof(v_e.value)='array'
            THEN (SELECT coalesce(jsonb_agg(y.v ORDER BY import_kontrol.kanonisk_tekst(y.v) COLLATE "C"),'[]'::jsonb)
                    FROM jsonb_array_elements(import_kontrol.payload_idfri(v_e.value)) y(v))
          ELSE import_kontrol.payload_idfri(v_e.value) END);
      END LOOP;
      RETURN v_ud;
    WHEN 'array' THEN
      RETURN coalesce((SELECT jsonb_agg(import_kontrol.payload_idfri(x.value) ORDER BY x.nr)
                         FROM jsonb_array_elements(p_v) WITH ORDINALITY x(value, nr)
                        WHERE NOT (jsonb_typeof(x.value)='string' AND x.value#>>'{}' ~ ('^'||c_uuid||'$'))),'[]'::jsonb);
    ELSE RETURN p_v;
  END CASE;
END $$;

CREATE OR REPLACE FUNCTION import_kontrol.relation(p_tabel text) RETURNS regclass
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT to_regclass(CASE WHEN p_tabel LIKE '%.%' THEN p_tabel ELSE 'public.'||p_tabel END)
$$;

-- Skrivelistens form for en relation: public uden skema, ellers skema.navn.
CREATE OR REPLACE FUNCTION import_kontrol.tabelnavn(p_rel regclass) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT CASE WHEN n.nspname='public' THEN c.relname::text ELSE n.nspname||'.'||c.relname END
    FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace WHERE c.oid=p_rel
$$;

-- Udtryk, der bygger rækkens primærnøgle som jsonb (samme form som skrivelistens pk) fra aliaset p_alias.
CREATE OR REPLACE FUNCTION import_kontrol.pk_udtryk(p_rel regclass, p_alias text) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT 'jsonb_build_object('||string_agg(format('%L,%I.%I',a.attname,p_alias,a.attname),',' ORDER BY a.attnum)||')'
    FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=p_rel AND i.indisprimary
$$;

-- Betingelse »<alias>.<pk-kolonne> = ($1->>'<pk-kolonne>')::<type> AND …« for en pk som jsonb i $1.
CREATE OR REPLACE FUNCTION import_kontrol.pk_betingelse(p_rel regclass, p_alias text) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT string_agg(format('%I.%I=($1->>%L)::%s',p_alias,a.attname,a.attname,format_type(a.atttypid,a.atttypmod)),' AND ')
    FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=p_rel AND i.indisprimary
$$;

CREATE OR REPLACE FUNCTION import_kontrol.raekke(p_tabel text, p_pk jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE v_rel regclass:=import_kontrol.relation(p_tabel); v_where text; v_j jsonb;
BEGIN
  IF v_rel IS NOT NULL THEN v_where:=import_kontrol.pk_betingelse(v_rel,'t'); END IF;
  IF v_rel IS NULL OR v_where IS NULL THEN RAISE EXCEPTION 'INDHOLDSHASH_TABEL_UKENDT' USING DETAIL=p_tabel; END IF;
  EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',v_rel,v_where) INTO v_j USING p_pk;
  RETURN v_j;
END $$;

-- Cachen pr. transaktion: (tabel, pk) → nøgle; noegle NULL = under beregning (cyklusvagten).
CREATE OR REPLACE FUNCTION import_kontrol.noegle_cache() RETURNS void
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
BEGIN
  IF to_regclass('pg_temp.import_kontrol_noegle') IS NULL THEN
    CREATE TEMP TABLE import_kontrol_noegle(tabel text, pk jsonb, noegle text, PRIMARY KEY (tabel, pk)) ON COMMIT DROP;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION import_kontrol.reference_noegle(p_tabel text, p_kolonne text, p_raekke jsonb) RETURNS text
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_rel regclass:=import_kontrol.relation(p_tabel); v_type_kol text; v_maal text; v_maal_rel regclass;
  v_pkkol text; v_k record; v_where text; v_mpk jsonb; v_mpks jsonb[];
BEGIN
  IF p_raekke IS NULL OR jsonb_typeof(p_raekke->p_kolonne) IS NULL OR jsonb_typeof(p_raekke->p_kolonne)='null' THEN
    RETURN NULL;
  END IF;
  SELECT p.type_kolonne INTO v_type_kol FROM private.creation_import_polymorf() p
   WHERE p.tabel=p_tabel AND p.id_kolonne=p_kolonne;
  IF v_type_kol IS NOT NULL THEN
    v_maal:=import_kontrol.polymorf_tabel(p_raekke->>v_type_kol);
    v_maal_rel:=import_kontrol.relation(v_maal);
    IF v_maal IS NULL OR v_maal_rel IS NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_MANGLER' USING DETAIL=format('polymorf type %s=%s i %s.%s har ingen tabel i '
        'import_kontrol.polymorf_tabel',v_type_kol,coalesce(p_raekke->>v_type_kol,'NULL'),p_tabel,p_kolonne);
    END IF;
    SELECT string_agg(a.attname,',') INTO v_pkkol
      FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
     WHERE i.indrelid=v_maal_rel AND i.indisprimary;
    RETURN import_kontrol.stabil_noegle(v_maal,jsonb_build_object(v_pkkol,p_raekke->p_kolonne));
  END IF;
  -- Id-reference uden FK (import_kontrol.id_referencer, fx place.parent_id): rækken i målet, hvis maal_kolonne (ellers
  -- enkeltkolonne-primærnøglen) har værdien, og som opfylder maal_betingelse (fx en fortolkningsfamilies version 1).
  SELECT r.* INTO v_k FROM import_kontrol.id_referencer() r WHERE r.tabel=p_tabel AND r.kolonne=p_kolonne;
  IF v_k.maal IS NOT NULL THEN
    v_maal:=v_k.maal;
    v_maal_rel:=import_kontrol.relation(v_maal);
    SELECT min(a.attname), min(format_type(a.atttypid,a.atttypmod)) INTO v_pkkol, v_where
      FROM pg_catalog.pg_attribute a
     WHERE a.attrelid=v_maal_rel AND a.attname=coalesce(v_k.maal_kolonne,
       (SELECT min(pa.attname) FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute pa ON pa.attrelid=i.indrelid
          AND pa.attnum=ANY(i.indkey) WHERE i.indrelid=v_maal_rel AND i.indisprimary HAVING count(*)=1));
    IF v_maal_rel IS NULL OR v_pkkol IS NULL OR import_kontrol.pk_udtryk(v_maal_rel,'m') IS NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('id-referencen %s.%s → %s: målet eller '
        'målkolonnen findes ikke',p_tabel,p_kolonne,v_maal);
    END IF;
    EXECUTE format('SELECT array_agg(%s) FROM %s m WHERE m.%I=($1->>%L)::%s%s',import_kontrol.pk_udtryk(v_maal_rel,'m'),
                   v_maal_rel,v_pkkol,p_kolonne,v_where,coalesce(' AND '||v_k.maal_betingelse,''))
      INTO v_mpks USING p_raekke;
    IF coalesce(cardinality(v_mpks),0)=0 THEN
      RAISE EXCEPTION 'INDHOLDSHASH_REFERENCE_MANGLER' USING DETAIL=format('%s.%s=%s: ingen række i %s (%s=%s%s)',p_tabel,
        p_kolonne,p_raekke->>p_kolonne,v_maal,v_pkkol,p_raekke->>p_kolonne,coalesce(', '||v_k.maal_betingelse,''));
    ELSIF cardinality(v_mpks)>1 THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLE_TVETYDIG' USING DETAIL=format('%s.%s=%s rammer %s rækker i %s',p_tabel,p_kolonne,
        p_raekke->>p_kolonne,cardinality(v_mpks),v_maal);
    END IF;
    RETURN import_kontrol.stabil_noegle(v_maal,v_mpks[1]);
  END IF;
  -- Fremmednøglen: den mindste med kolonnen (fx source_id → source frem for (created_run_id, source_id) → extraction_run).
  SELECT k.confrelid, k.conkey, k.confkey INTO v_k
    FROM pg_catalog.pg_constraint k JOIN pg_catalog.pg_attribute a ON a.attrelid=k.conrelid AND a.attname=p_kolonne
   WHERE k.conrelid=v_rel AND k.contype='f' AND a.attnum=ANY(k.conkey)
   ORDER BY cardinality(k.conkey), k.conname COLLATE "C" LIMIT 1;
  IF v_k.confrelid IS NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s.%s er hverken FK eller polymorf',p_tabel,p_kolonne);
  END IF;
  SELECT string_agg(format('m.%I=($1->>%L)::%s',ma.attname,ka.attname,format_type(ma.atttypid,ma.atttypmod)),' AND ')
    INTO v_where
    FROM generate_subscripts(v_k.conkey,1) s(n)
    JOIN pg_catalog.pg_attribute ka ON ka.attrelid=v_rel AND ka.attnum=v_k.conkey[s.n]
    JOIN pg_catalog.pg_attribute ma ON ma.attrelid=v_k.confrelid AND ma.attnum=v_k.confkey[s.n];
  EXECUTE format('SELECT %s FROM %s m WHERE %s',import_kontrol.pk_udtryk(v_k.confrelid,'m'),v_k.confrelid::regclass,v_where)
    INTO v_mpk USING p_raekke;
  IF v_mpk IS NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_REFERENCE_MANGLER' USING DETAIL=format('%s.%s=%s: ingen række i %s',p_tabel,p_kolonne,
      p_raekke->>p_kolonne,v_k.confrelid::regclass);
  END IF;
  RETURN import_kontrol.stabil_noegle(import_kontrol.tabelnavn(v_k.confrelid),v_mpk);
END $$;

CREATE OR REPLACE FUNCTION import_kontrol.stabil_noegle(p_tabel text, p_pk jsonb) RETURNS text
LANGUAGE plpgsql VOLATILE SET search_path = pg_catalog AS $$
DECLARE v_regel text[]; v_rel regclass; v_raekke jsonb; v_obj jsonb; v_c text; v_noegle text; v_fundet boolean:=false;
  v_anker_tabel text; v_anker_kol text; v_anker_rel regclass; v_pkkol text; v_pktype text; v_born jsonb; v_bpk jsonb;
  v_har_anker boolean:=false; v_alle_tomme boolean:=true; v_where text:=''; v_tvilling jsonb; v_type_kol text;
  v_pk_t text; v_pk_r text; v_ber jsonb; v_where_b text:='';
BEGIN
  IF p_pk IS NULL THEN RETURN NULL; END IF;
  PERFORM import_kontrol.noegle_cache();
  EXECUTE 'SELECT true, noegle FROM pg_temp.import_kontrol_noegle WHERE tabel=$1 AND pk=$2' INTO v_fundet, v_noegle
    USING p_tabel, p_pk;
  IF v_fundet THEN
    IF v_noegle IS NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLE_CYKLUS' USING DETAIL=format('%s %s nås igen under beregningen af sin egen nøgle',
        p_tabel,p_pk);
    END IF;
    RETURN v_noegle;
  END IF;
  v_regel:=import_kontrol.noegleregel(p_tabel);
  IF v_regel IS NULL OR cardinality(v_regel)=0 THEN
    RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_MANGLER' USING DETAIL=format('%s har ingen nøgleregel%s',p_tabel,
      coalesce(' ('||(SELECT r.begrundelse FROM import_kontrol.noegleregler() r WHERE r.tabel=p_tabel)||')',''));
  END IF;
  v_rel:=import_kontrol.relation(p_tabel);
  v_raekke:=import_kontrol.raekke(p_tabel,p_pk);
  IF v_raekke IS NULL THEN
    RAISE EXCEPTION 'INDHOLDSHASH_REFERENCE_MANGLER' USING DETAIL=format('%s %s findes ikke',p_tabel,p_pk);
  END IF;
  EXECUTE 'INSERT INTO pg_temp.import_kontrol_noegle(tabel,pk,noegle) VALUES ($1,$2,NULL)' USING p_tabel, p_pk;
  v_obj:=jsonb_build_object('_tabel',p_tabel);
  FOREACH v_c IN ARRAY v_regel LOOP
    IF left(v_c,1)='<' THEN
      -- Anker »<tabel.kolonne«: tabellen kan selv rumme et punktum (private.x), så kolonnen er efter det sidste.
      v_har_anker:=true;
      v_anker_kol:=substring(v_c from '\.([^.]+)$');
      v_anker_tabel:=substring(v_c from '^<(.+)\.[^.]+$');
      v_anker_rel:=import_kontrol.relation(v_anker_tabel);
      SELECT min(a.attname), min(format_type(a.atttypid,a.atttypmod))
        INTO v_pkkol, v_pktype
        FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
       WHERE i.indrelid=v_rel AND i.indisprimary
      HAVING count(*)=1;
      IF v_anker_rel IS NULL OR v_pkkol IS NULL OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_attribute a
           WHERE a.attrelid=v_anker_rel AND a.attname=v_anker_kol AND a.attnum>0 AND NOT a.attisdropped) THEN
        RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s: ankeret %s findes ikke, eller tabellen har '
          'ikke en primærnøgle med én kolonne',p_tabel,v_c);
      END IF;
      v_born:='[]'::jsonb;
      FOR v_bpk IN EXECUTE format('SELECT %s FROM %s c WHERE c.%I=($1->>%L)::%s',import_kontrol.pk_udtryk(v_anker_rel,'c'),
                                  v_anker_rel,v_anker_kol,v_pkkol,v_pktype) USING p_pk LOOP
        v_born:=v_born||to_jsonb(import_kontrol.stabil_noegle(v_anker_tabel,v_bpk));
      END LOOP;
      SELECT coalesce(jsonb_agg(x.v ORDER BY x.v COLLATE "C"),'[]'::jsonb) INTO v_born FROM jsonb_array_elements_text(v_born) x(v);
      IF jsonb_array_length(v_born)>0 THEN
        v_alle_tomme:=false;
      ELSE
        v_where:=v_where||format(' AND NOT EXISTS (SELECT 1 FROM %s c WHERE c.%I=t.%I)',v_anker_rel,v_anker_kol,v_pkkol);
      END IF;
      v_obj:=v_obj||jsonb_build_object(v_c,v_born);
    ELSIF left(v_c,1)='=' THEN
      -- Fix-runde 1: beregnet komponent »=navn« (import_kontrol.beregnet_komponent), fx en fortolknings citerede
      -- klausuler. Tvillinger sammenlignes på den beregnede værdi (efter de billige betingelser, se nedenfor).
      v_ber:=import_kontrol.beregnet_komponent(substr(v_c,2),p_tabel,v_raekke);
      v_obj:=v_obj||jsonb_build_object(v_c,v_ber);
      v_where_b:=v_where_b||format(' AND import_kontrol.beregnet_komponent(%L,%L,to_jsonb(t))=%L::jsonb',
                                   substr(v_c,2),p_tabel,v_ber);
    ELSE
      IF NOT v_raekke ? v_c THEN
        RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s: kolonnen %s findes ikke',p_tabel,v_c);
      END IF;
      SELECT p.type_kolonne INTO v_type_kol FROM private.creation_import_polymorf() p WHERE p.tabel=p_tabel AND p.id_kolonne=v_c;
      IF v_type_kol IS NOT NULL OR EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k JOIN pg_catalog.pg_attribute a
                                             ON a.attrelid=k.conrelid AND a.attname=v_c
                                            WHERE k.conrelid=v_rel AND k.contype='f' AND a.attnum=ANY(k.conkey))
         OR EXISTS (SELECT 1 FROM import_kontrol.id_referencer() x WHERE x.tabel=p_tabel AND x.kolonne=v_c) THEN
        v_obj:=v_obj||jsonb_build_object(v_c,import_kontrol.reference_noegle(p_tabel,v_c,v_raekke));
      ELSE
        -- L1a Task 3: samme id-fri værdi som i linjen (manifest-normalisering, id'er i tekst).
        v_obj:=v_obj||jsonb_build_object(v_c,import_kontrol.vaerdi_idfri(p_tabel,v_c,v_raekke->v_c));
      END IF;
      -- Tvillingesøgningen sammenligner referencer på id: deres egne nøgler er afprøvet entydige, så samme nøgle
      -- betyder samme række. En polymorf reference sammenlignes også på typen. En ikke-injektivt normaliseret kolonne
      -- (import_kontrol.normaliseret_kolonne, fx extraction_run.run_key) sammenlignes på den normaliserede værdi, så to
      -- værdier, der normaliseres ens, er tvillinger. id'er i tekst erstattes injektivt (entydige nøgler), så dér er
      -- sammenligning på rå værdi nok.
      v_where:=v_where||CASE
        WHEN jsonb_typeof(v_raekke->v_c)='null' THEN format(' AND t.%I IS NULL',v_c)
        WHEN import_kontrol.normaliseret_kolonne(p_tabel,v_c)
          THEN format(' AND import_kontrol.manifest_normaliseret(%L,%L,to_jsonb(t.%I))=%L::jsonb',
                      p_tabel,v_c,v_c,import_kontrol.manifest_normaliseret(p_tabel,v_c,v_raekke->v_c))
        ELSE format(' AND t.%I=r.%I',v_c,v_c) END;
      IF v_type_kol IS NOT NULL THEN
        v_where:=v_where||CASE WHEN jsonb_typeof(v_raekke->v_type_kol)='null' THEN format(' AND t.%I IS NULL',v_type_kol)
                               ELSE format(' AND t.%I=r.%I',v_type_kol,v_type_kol) END;
      END IF;
    END IF;
  END LOOP;
  v_noegle:=import_kontrol.kanonisk_sha(v_obj);
  -- Tvetydighed i HELE tabellen. Har rækken et ikke-tomt anker, kan ingen anden række have samme: ankerets rækker har
  -- entydige nøgler og peger kun på denne række.
  IF NOT v_har_anker OR v_alle_tomme THEN
    SELECT '('||string_agg(format('t.%I',a.attname),',' ORDER BY a.attnum)||')',
           '('||string_agg(format('r.%I',a.attname),',' ORDER BY a.attnum)||')'
      INTO v_pk_t, v_pk_r
      FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
     WHERE i.indrelid=v_rel AND i.indisprimary;
    -- De beregnede komponenter prøves kun på kandidaterne efter de billige betingelser (OFFSET 0 holder underforespørgslen
    -- adskilt, så planneren ikke beregner dem for hele tabellen).
    EXECUTE format('SELECT %s FROM (SELECT t.* FROM %s t, %s r WHERE %s AND %s IS DISTINCT FROM %s%s OFFSET 0) t WHERE true%s LIMIT 1',
                   import_kontrol.pk_udtryk(v_rel,'t'),v_rel,v_rel,import_kontrol.pk_betingelse(v_rel,'r'),v_pk_t,v_pk_r,v_where,
                   v_where_b)
      INTO v_tvilling USING p_pk;
    IF v_tvilling IS NOT NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLE_TVETYDIG' USING DETAIL=format('%s nøgle %s deles af %s og %s',p_tabel,v_noegle,
        p_pk,v_tvilling);
    END IF;
  END IF;
  EXECUTE 'UPDATE pg_temp.import_kontrol_noegle SET noegle=$3 WHERE tabel=$1 AND pk=$2' USING p_tabel, p_pk, v_noegle;
  RETURN v_noegle;
END $$;
