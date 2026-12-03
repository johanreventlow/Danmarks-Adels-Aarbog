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
