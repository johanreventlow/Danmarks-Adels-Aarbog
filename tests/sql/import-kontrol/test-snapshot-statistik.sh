#!/usr/bin/env bash
# Task 13: planner-statistikken skal kende det nye navn, straks efter at snapshot.sql har committet.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
. ./lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

db="import_snapshot_statistik_$$"
createdb --template=template0 "$db"
trap 'dropdb "$db"' EXIT

psql -X -v ON_ERROR_STOP=1 -d "$db" <<'SQL'
SET default_statistics_target = 100;
-- hjaelpere.sql opretter også funktioner over tabeller, som snapshottet ikke bruger; deres kroppe valideres ikke her.
SET check_function_bodies = off;
-- Kun de relationer, snapshot.sql kræver. Otte rækker gør begge navne hyppige
-- også i den lille kontroltabel, så begge optræder i most_common_vals.
CREATE SCHEMA private;
CREATE TABLE private.creation_import_write (id bigint PRIMARY KEY);
CREATE TABLE private.creation_import_batch (batch_id bigint, import_id uuid);
CREATE TABLE private.reimport_batch (id bigint PRIMARY KEY, status text);
CREATE TABLE private.creation_import (id bigint PRIMARY KEY);
INSERT INTO private.creation_import SELECT generate_series(1,8);

\set navn foer
\i snapshot.sql
ALTER TABLE import_kontrol.snapshot SET (autovacuum_enabled = false);
ALTER TABLE import_kontrol.snapshot_kontrolraekke SET (autovacuum_enabled = false);
-- Etabler kendt statistik for kun det gamle navn, også med den gamle snapshot.sql.
ANALYZE import_kontrol.snapshot;
ANALYZE import_kontrol.snapshot_kontrolraekke;

\set navn efter
\i snapshot.sql
DO $$
DECLARE
  tabel text;
BEGIN
  FOREACH tabel IN ARRAY ARRAY['snapshot', 'snapshot_kontrolraekke'] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_stats
      WHERE schemaname = 'import_kontrol' AND tablename = tabel AND attname = 'navn'
        AND 'efter' = ANY (most_common_vals::text::text[])
    ) THEN
      RAISE EXCEPTION 'IMPORT_SNAPSHOT_STATISTIK_MANGLER: import_kontrol.%.navn kender ikke efter', tabel;
    END IF;
  END LOOP;
END;
$$;
\echo 'OK snapshot_statistik'
SQL
