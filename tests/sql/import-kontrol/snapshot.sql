-- tests/sql/import-kontrol/snapshot.sql — tabeldækkende øjebliksbillede til før/efter-sammenligningen af en import
-- (7b L0 Task 8; spec §6.2). KUN på kopier og testbaser, aldrig i prod; skemaet import_kontrol står ikke i schema.sql.
-- Brug: psql -X -v navn=<snapshotnavn> -d <kopibase> -f tests/sql/import-kontrol/snapshot.sql   (se README.md)
--
-- Fylder import_kontrol.snapshot(navn, tabel, pk, sha, kolonner) med én række pr. række i hver relation fra pg_catalog (relkind
-- r/p i public og private; partitioner tælles under deres forælder; skemaet import_kontrol selv er ikke med):
--   tabel  tabelnavnet uden præfiks for public (fx person) og med »private.« for private, som på skrivelisten;
--   pk     primærnøglens kolonner (pg_index.indisprimary) som jsonb, taget fra to_jsonb(r) præcis som
--          private.creation_import_pk gør, så nøglen kan joines med private.creation_import_write.pk; uden primærnøgle
--          er nøglen {"_raekke_sha": sha};
--   sha    sha256(to_jsonb(r)::text) som hex. timezone, extra_float_digits, IntervalStyle og bytea_output låses med
--          SET LOCAL til de værdier, private.creation_import_after_sha bruger, så to snapshots af uændrede rækker altid
--          er ens uanset sessionens indstillinger.
--   kolonner  (L1a Task 4) kolonnebilledet: {kolonnenavn: import_kontrol.kanonisk_sha(værdien)} for hver kolonne i
--          to_jsonb(r), også NULL-værdier (sha af json null). sammenlign.sql og uberoert.sql læser heraf, hvilke kolonner
--          en ÆNDRET række har ændret. Skalarer har kanonisk_tekst = jsonb::text, så udtrykket regner dem direkte (samme
--          værdi som kanonisk_sha, uden funktionskald); objekter og arrays går gennem kanonisk_sha.
-- Skrivelistens grænse gemmes i import_kontrol.snapshot_graense(navn, max_write_id) = coalesce(max(id), 0) fra
-- private.creation_import_write. Kontroltabellen private.creation_import gemmes desuden med hele rækken som jsonb i
-- import_kontrol.snapshot_kontrolraekke(navn, tabel, pk, raekke), så sammenlign.sql kan se, hvilke kolonner der ændrede sig. Snapshot og grænse læses i SAMME transaktion (REPEATABLE READ: ét MVCC-billede for
-- alle sætninger), så grænsen passer præcis til rækkerne.
-- Forudsætning: ingen import kører, mens snapshottet tages. En import løber i én transaktion (begin → writere →
-- finalize), så en igangværende batch er usynlig her; en efterladt, committet koblet batch med status open afvises
-- (IMPORT_SNAPSHOT_AABEN_BATCH).
-- Fejlkoder (linjen »<KODE>: …« skrives først, derefter SELECT 1/0, så psql slutter med exit ≠ 0):
--   IMPORT_SNAPSHOT_NAVN_MANGLER  -v navn mangler eller er tom;
--   IMPORT_SNAPSHOT_FORBUDT_BASE  basen hedder postgres (Supabase-prods navn): kør kun på en kopi med andet navn;
--   IMPORT_SNAPSHOT_ROLLE         rollen er hverken superbruger eller BYPASSRLS (RLS ville skjule rækker);
--   IMPORT_SNAPSHOT_L0_MANGLER    private.creation_import_write findes ikke (7b L0 er ikke på basen);
--   IMPORT_SNAPSHOT_NAVN_FINDES   der findes allerede et snapshot med navnet;
--   IMPORT_SNAPSHOT_AABEN_BATCH   en koblet batch (private.creation_import_batch) står open.
-- Udskriver til sidst »IMPORT_SNAPSHOT_OK: navn=… relationer=… raekker=… graense=…« (til I4-målingen med \timing).
\set ON_ERROR_STOP on
\set QUIET on
\if :{?navn}
\else
  \echo 'IMPORT_SNAPSHOT_NAVN_MANGLER: angiv -v navn=<snapshotnavn>'
  SELECT 1/0 AS navn_mangler;
\endif
SELECT btrim(:'navn')='' AS navn_tomt \gset
\if :navn_tomt
  \echo 'IMPORT_SNAPSHOT_NAVN_MANGLER: navnet er tomt'
  SELECT 1/0 AS navn_tomt;
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;
SET LOCAL timezone = 'UTC';
SET LOCAL extra_float_digits = 1;
SET LOCAL IntervalStyle = 'postgres';
SET LOCAL bytea_output = 'hex';

SELECT current_database()='postgres' AS forbudt_base,
       (SELECT r.rolsuper OR r.rolbypassrls FROM pg_catalog.pg_roles r WHERE r.rolname=current_user) AS ser_alt,
       to_regclass('private.creation_import_write') IS NOT NULL AND to_regclass('private.creation_import_batch') IS NOT NULL
         AS l0_findes \gset
\if :forbudt_base
  \echo 'IMPORT_SNAPSHOT_FORBUDT_BASE: basen hedder postgres; snapshot.sql må kun køre på en kopi eller testbase'
  SELECT 1/0 AS forbudt_base;
\endif
\if :ser_alt
\else
  \echo 'IMPORT_SNAPSHOT_ROLLE: rollen' :USER 'er hverken superbruger eller BYPASSRLS'
  SELECT 1/0 AS rolle_ser_ikke_alt;
\endif
\if :l0_findes
\else
  \echo 'IMPORT_SNAPSHOT_L0_MANGLER: private.creation_import_write/_batch findes ikke på basen'
  SELECT 1/0 AS l0_mangler;
\endif

CREATE SCHEMA IF NOT EXISTS import_kontrol;
-- Fælles hjælpere (kanonisk_tekst/kanonisk_sha; idempotent). Rækkens sha nedenfor bruger dem bevidst ikke: den
-- sammenlignes kun inden for samme base, og jsonb::text er allerede uafhængig af kollation (L1a Task 1). Kolonnebilledet
-- (L1a Task 4) bruger kanonisk_sha.
\ir hjaelpere.sql
CREATE TABLE IF NOT EXISTS import_kontrol.snapshot (
  navn text NOT NULL,
  tabel text NOT NULL,
  pk jsonb NOT NULL,
  sha text NOT NULL
);
-- L1a Task 4: kolonnebilledet. ADD COLUMN, så en base med snapshots fra en ældre snapshot.sql får kolonnen; de gamle
-- snapshots står med NULL, og sammenlign.sql/uberoert.sql melder et manglende kolonnebillede som fund.
ALTER TABLE import_kontrol.snapshot ADD COLUMN IF NOT EXISTS kolonner jsonb;
CREATE INDEX IF NOT EXISTS snapshot_navn_tabel_pk_idx ON import_kontrol.snapshot(navn,tabel,pk);
CREATE TABLE IF NOT EXISTS import_kontrol.snapshot_graense (
  navn text PRIMARY KEY,
  max_write_id bigint NOT NULL
);
-- Kolonnebilledet af kontroltabellen private.creation_import (få rækker): sammenlign.sql kræver, at importens egen række
-- kun har ændret status (forberedt → delvist skrevet) og updated_at (Codex MELLEM1).
CREATE TABLE IF NOT EXISTS import_kontrol.snapshot_kontrolraekke (
  navn text NOT NULL,
  tabel text NOT NULL,
  pk jsonb NOT NULL,
  raekke jsonb NOT NULL,
  PRIMARY KEY (navn, tabel, pk)
);

SELECT EXISTS (SELECT 1 FROM import_kontrol.snapshot_graense WHERE navn=:'navn')
    OR EXISTS (SELECT 1 FROM import_kontrol.snapshot WHERE navn=:'navn')
    OR EXISTS (SELECT 1 FROM import_kontrol.snapshot_kontrolraekke WHERE navn=:'navn') AS navn_findes \gset
\if :navn_findes
  \echo 'IMPORT_SNAPSHOT_NAVN_FINDES:' :navn
  SELECT 1/0 AS navn_findes;
\endif

SELECT count(*)>0 AS aaben_batch,
       coalesce(string_agg(c.batch_id::text||' (import '||c.import_id::text||')',', ' ORDER BY c.batch_id),'') AS aabne
  FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
 WHERE b.status='open' \gset
\if :aaben_batch
  \echo 'IMPORT_SNAPSHOT_AABEN_BATCH:' :aabne
  SELECT 1/0 AS aaben_batch;
\endif

INSERT INTO import_kontrol.snapshot_graense(navn,max_write_id)
SELECT :'navn', coalesce(max(w.id),0) FROM private.creation_import_write w;

-- Én INSERT pr. relation (\gexec). Nøglen bygges af billedet j=to_jsonb(r) med j->'kolonne', som creation_import_pk.
-- Kolonnebilledet: kanonisk_sha pr. kolonneværdi (skalarer direkte som sha256(jsonb::text), se hovedet).
SELECT format('INSERT INTO import_kontrol.snapshot(navn,tabel,pk,sha,kolonner) SELECT %L, %L, %s, x.sha, x.kolonner FROM '
              '(SELECT y.j, encode(sha256(convert_to(y.j::text,''UTF8'')),''hex'') AS sha, '
              '(SELECT jsonb_object_agg(e.key, CASE WHEN jsonb_typeof(e.value) IN (''object'',''array'') '
              'THEN import_kontrol.kanonisk_sha(e.value) '
              'ELSE encode(sha256(convert_to(e.value::text,''UTF8'')),''hex'') END) '
              'FROM jsonb_each(y.j) e) AS kolonner '
              'FROM (SELECT to_jsonb(r) AS j FROM %s r) y) x',
              :'navn', rel.tabel,
              coalesce(rel.pk_udtryk,'jsonb_build_object(''_raekke_sha'',x.sha)'),
              rel.oid::regclass)
  FROM (SELECT c.oid,
               CASE WHEN n.nspname='public' THEN c.relname::text ELSE n.nspname||'.'||c.relname END AS tabel,
               (SELECT 'jsonb_build_object('||string_agg(format('%L,x.j->%L',a.attname,a.attname),',' ORDER BY a.attnum)||')'
                  FROM pg_catalog.pg_index i
                  JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
                 WHERE i.indrelid=c.oid AND i.indisprimary) AS pk_udtryk
          FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
         WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p') AND NOT c.relispartition
           -- #622 trin 3: de gemte koordinater er afledte og skrives uden om skrivelisten; enheden slaegtled-gemt-622 dækker dem.
           AND NOT (n.nspname='private' AND c.relname IN ('person_kilde_koordinat','koordinat_foraeldet','koordinat_tilstand'))) rel
 ORDER BY rel.tabel \gexec

-- Kontrolrækkernes kolonnebillede (samme MVCC-billede; nøglen som i snapshottet).
INSERT INTO import_kontrol.snapshot_kontrolraekke(navn,tabel,pk,raekke)
SELECT :'navn', 'private.creation_import', jsonb_build_object('id',to_jsonb(i)->'id'), to_jsonb(i)
  FROM private.creation_import i;

-- Gør det nye navn synligt i planner-statistikken, før næste kontrol køres.
ANALYZE import_kontrol.snapshot;
ANALYZE import_kontrol.snapshot_kontrolraekke;

SELECT (SELECT count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
         WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p') AND NOT c.relispartition
           -- #622 trin 3: de gemte koordinater er afledte og skrives uden om skrivelisten; enheden slaegtled-gemt-622 dækker dem.
           AND NOT (n.nspname='private' AND c.relname IN ('person_kilde_koordinat','koordinat_foraeldet','koordinat_tilstand'))) AS relationer,
       (SELECT count(*) FROM import_kontrol.snapshot WHERE navn=:'navn') AS raekker,
       (SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'navn') AS graense \gset
COMMIT;
\echo 'IMPORT_SNAPSHOT_OK: navn=':navn 'relationer=':relationer 'raekker=':raekker 'graense=':graense
