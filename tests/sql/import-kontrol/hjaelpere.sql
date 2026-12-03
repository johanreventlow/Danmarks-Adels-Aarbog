-- tests/sql/import-kontrol/hjaelpere.sql — fælles hjælpere for import-kontrolværktøjet (7b L1a Task 1). Indlæses med \ir
-- af snapshot.sql, sammenlign.sql og indholdshash.sql (og af uberoert.sql, når den kommer), så hvert script kan køre
-- alene. Idempotent: CREATE SCHEMA IF NOT EXISTS og CREATE OR REPLACE. KUN på kopier og testbaser; skemaet
-- import_kontrol står ikke i schema.sql. Kaldes inde i scriptets transaktion: i sammenlign.sql og indholdshash.sql
-- rulles den tilbage (de skriver intet), i snapshot.sql committes den sammen med snapshottet.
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
    -- Personer og narrativer.
    ('person', 'sortering', ARRAY['<person_external_id.person_id'],
     'person har ingen id-frie egne kolonner, der skiller (koen m.fl. er foranderligt indhold, visning_* er cache); '
     'nøglen er personens eksterne id''er (person_external_id: kilde + record_key). Ankeret er personens identitet, så et '
     'byttet person_external_id.person_id omdøber kun personerne; tilhørsforhold ses gennem de øvrige referencer. En '
     'person uden eksterne id''er er kun entydig, hvis ingen anden person i basen mangler dem'),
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
    -- Kildeposter og deres evidens.
    ('private.extraction_run', 'sortering',
     ARRAY['source_id','schema_version','extractor_version','profile_version',
           '<private.source_record.created_run_id','<private.source_persona.created_run_id'],
     'UNIQUE (source_id, run_key), men run_key og input_sha256 er id-afledte i L0 (undtagelseslisten i '
     'indholdshash.sql: manifest-sha''en dækker uuid''er); en kørsel kendes i stedet på kilde, versioner og de '
     'kildeposter og personaer, den skabte (ankre; deres nøgler peger ikke tilbage på kørslen). En kørsel, der ikke '
     'skabte nogen af dem, er kun entydig, hvis ingen anden kørsel på kilden med samme versioner heller gjorde'),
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
  v_pkkol text; v_k record; v_where text; v_mpk jsonb;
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
  v_pk_t text; v_pk_r text;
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
    ELSE
      IF NOT v_raekke ? v_c THEN
        RAISE EXCEPTION 'INDHOLDSHASH_NOEGLEREGEL_UGYLDIG' USING DETAIL=format('%s: kolonnen %s findes ikke',p_tabel,v_c);
      END IF;
      SELECT p.type_kolonne INTO v_type_kol FROM private.creation_import_polymorf() p WHERE p.tabel=p_tabel AND p.id_kolonne=v_c;
      IF v_type_kol IS NOT NULL OR EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k JOIN pg_catalog.pg_attribute a
                                             ON a.attrelid=k.conrelid AND a.attname=v_c
                                            WHERE k.conrelid=v_rel AND k.contype='f' AND a.attnum=ANY(k.conkey)) THEN
        v_obj:=v_obj||jsonb_build_object(v_c,import_kontrol.reference_noegle(p_tabel,v_c,v_raekke));
      ELSE
        v_obj:=v_obj||jsonb_build_object(v_c,v_raekke->v_c);
      END IF;
      -- Tvillingesøgningen sammenligner referencer på id: deres egne nøgler er afprøvet entydige, så samme nøgle
      -- betyder samme række. En polymorf reference sammenlignes også på typen.
      v_where:=v_where||CASE WHEN jsonb_typeof(v_raekke->v_c)='null' THEN format(' AND t.%I IS NULL',v_c)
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
    EXECUTE format('SELECT %s FROM %s t, %s r WHERE %s AND %s IS DISTINCT FROM %s%s LIMIT 1',
                   import_kontrol.pk_udtryk(v_rel,'t'),v_rel,v_rel,import_kontrol.pk_betingelse(v_rel,'r'),v_pk_t,v_pk_r,v_where)
      INTO v_tvilling USING p_pk;
    IF v_tvilling IS NOT NULL THEN
      RAISE EXCEPTION 'INDHOLDSHASH_NOEGLE_TVETYDIG' USING DETAIL=format('%s nøgle %s deles af %s og %s',p_tabel,v_noegle,
        p_pk,v_tvilling);
    END IF;
  END IF;
  EXECUTE 'UPDATE pg_temp.import_kontrol_noegle SET noegle=$3 WHERE tabel=$1 AND pk=$2' USING p_tabel, p_pk, v_noegle;
  RETURN v_noegle;
END $$;
