-- FORTRYD DDL-blokken `nyeste-visninger` (db-migrations.sql): de to visninger får formen fra før, de tre indekser fjernes, og de to funktioners planlægningshint nulstilles. Rører ingen data.
-- Kørsel: ÉN transaktion (psql -X -1), kun efter projektejerens ja. Bagefter er verify-enhederne `nyeste-visninger` og `klassisk-import`
-- (den låser den ene funktions indstillinger) RØDE.
-- Afprøvet af tests/sql/test-nyeste-visninger-upgrade.sh.
-- Fail-closed (ERRCODE 55000, intet ændret): NYESTE_FORTRYD_TRANSAKTION (ikke én transaktion) · NYESTE_FORTRYD_TILSTAND (blokken er ikke i basen).
SET LOCAL nyeste.ddl_fortryd = 'i_transaktion';
DO $nyeste_fortryd$
BEGIN
  IF current_setting('nyeste.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'NYESTE_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
  IF (SELECT count(*) FROM pg_class c WHERE c.oid IN (to_regclass('private.interpretation_current'),to_regclass('private.interpretation_party_current')) AND c.relkind='v'
        AND c.reloptions=ARRAY['security_invoker=true'] AND pg_get_viewdef(c.oid) !~ 'SELECT DISTINCT ON') <> 2
     OR (SELECT count(*) FROM pg_class WHERE oid IN (to_regclass('private.ix_interpretation_source_persona'),to_regclass('private.ix_interpretation_party_source_persona'),
           to_regclass('private.ix_interpretation_observation_observation'))) <> 3
     OR (SELECT p.prorows FROM pg_proc p WHERE p.oid=to_regprocedure('private.relation_marriage_ordinals(uuid)')) IS DISTINCT FROM 2::real
     OR (SELECT p.proconfig FROM pg_proc p WHERE p.oid=to_regprocedure('private.foraelder_vielser(uuid,uuid,text)'))
        IS DISTINCT FROM ARRAY['search_path=pg_catalog, private','join_collapse_limit=20','from_collapse_limit=20'] THEN
    RAISE EXCEPTION 'NYESTE_FORTRYD_TILSTAND: blokken nyeste-visninger er ikke i basen (eller er allerede fortrudt) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$nyeste_fortryd$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE VIEW private.interpretation_current
WITH (security_invoker=true) AS
SELECT DISTINCT ON (interpretation_key) *
  FROM private.interpretation
 ORDER BY interpretation_key,version DESC,created_at DESC,id DESC;
CREATE OR REPLACE VIEW private.interpretation_party_current
WITH (security_invoker=true) AS
SELECT DISTINCT ON (interpretation_key,party_role) *
  FROM private.interpretation_party
 ORDER BY interpretation_key,party_role,version DESC;
DROP INDEX private.ix_interpretation_source_persona;
DROP INDEX private.ix_interpretation_party_source_persona;
DROP INDEX private.ix_interpretation_observation_observation;
ALTER FUNCTION private.relation_marriage_ordinals(uuid) ROWS 1000;
ALTER FUNCTION private.foraelder_vielser(uuid,uuid,text) RESET join_collapse_limit;
ALTER FUNCTION private.foraelder_vielser(uuid,uuid,text) RESET from_collapse_limit;
