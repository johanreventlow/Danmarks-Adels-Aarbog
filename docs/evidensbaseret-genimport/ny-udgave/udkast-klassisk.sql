-- UDKAST. Må ikke køres i prod. Prøves kun i en engangsklynge: python3 tools/ny-udgave/proev_udkast.py
--
-- Ældre udgaver i klassisk form (spec 2026-12-24-ny-udgave-bardenfleth-design.md, afsnit 4: D1-D9). Alt nyt vælges i
-- profilen eller i en ny disposition; uden valget er adfærden uændret.
--
-- Ændringer i bestående funktioner står som navngivne rettelser (pg_temp.ret): den gamle tekst skal findes præcis én
-- gang, ellers stopper udkastet. Så overskriver det ikke lydløst en nyere krop. Ved indførelsen skrives de færdige kroppe i
-- schema.sql og db-migrations.sql (se README.md i samme mappe).
\set ON_ERROR_STOP on
BEGIN;

CREATE FUNCTION pg_temp.ret(p_funktion regprocedure, p_gammel text, p_ny text) RETURNS void LANGUAGE plpgsql AS $ret$
DECLARE v_def text:=pg_get_functiondef(p_funktion); v_antal integer;
BEGIN
  v_antal:=(length(v_def)-length(replace(v_def,p_gammel,'')))/length(p_gammel);
  IF v_antal<>1 THEN RAISE EXCEPTION 'UDKAST_RETTELSE_PASSER_IKKE: % (% steder): %',p_funktion,v_antal,left(p_gammel,80); END IF;
  EXECUTE replace(v_def,p_gammel,p_ny);
END $ret$;

-- ===== Profilvalg =====================================================================================================
-- doedsregel_version (D1), kan_leve (D2), forslag_ophav og uafklarede_forslag (D4), mor_af_overskrift (D5). Hver nøgle har
-- én gyldig værdi; den gamle adfærd vælges ved at udelade nøglen, så en profil aldrig kan sige det samme på to måder.
SELECT pg_temp.ret('private.validate_reimport_writer_config(jsonb)',
$q$'persona_key_prefix','doedsgraense']))$q$,
$q$'persona_key_prefix','doedsgraense','doedsregel_version','kan_leve','forslag_ophav','uafklarede_forslag','mor_af_overskrift']))$q$);
SELECT pg_temp.ret('private.validate_reimport_writer_config(jsonb)',
$q$    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
$q$,
$q$    AND (NOT p_writer_config ? 'doedsregel_version'
         OR (p_writer_config->'doedsregel_version'='2'::jsonb AND p_writer_config->>'doedsregel_version'='2' AND p_writer_config ? 'doedsgraense'))
    AND (NOT p_writer_config ? 'kan_leve' OR p_writer_config->'kan_leve'='true'::jsonb)
    AND (NOT p_writer_config ? 'forslag_ophav' OR p_writer_config->'forslag_ophav'='"menneske"'::jsonb)
    AND (NOT p_writer_config ? 'uafklarede_forslag' OR p_writer_config->'uafklarede_forslag'='true'::jsonb)
    AND (NOT p_writer_config ? 'mor_af_overskrift' OR p_writer_config->'mor_af_overskrift'='true'::jsonb)
    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
$q$);

-- Vielsens sprogform hører til relationsprofilen, hvor kildens tekstform allerede står (D5, D7).
ALTER TABLE private.relation_persona_profile ADD COLUMN vielsesform text NOT NULL DEFAULT 'moderne'
  CONSTRAINT relation_persona_profile_vielsesform CHECK (vielsesform IN ('moderne','klassisk'));

COMMIT;
