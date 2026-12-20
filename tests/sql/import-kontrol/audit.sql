-- tests/sql/import-kontrol/audit.sql — auditklassen mellem to snapshots (7b L1b Task 18). KUN på kopier og testbaser. Læser
-- kun; skriver intet uden for midlertidige tabeller (alt rulles tilbage).
-- Brug: psql -X -v foer=<snapshot> -v efter=<snapshot> -d <kopibase> -f tests/sql/import-kontrol/audit.sql   (se README.md)
--
-- Auditklassen (private.creation_import_tabelklasse(): change_set/change_event, reimport_authorization/_batch/_event,
-- interpretation_promotion_batch, creation_import_fortrydelse og _raekke) er sporet af, hvad der er sket. Den fjernes aldrig af
-- en fortrydelse og indgår hverken i TOTAL (indholdshash.sql) eller i tilstanden (tilstand.sql); den prøves her som et
-- tillæg, der kun kan vokse:
--   * ingen auditrække må forsvinde mellem to snapshots (en fortrydelse og en genåbning tilføjer, de sletter ikke);
--   * en eksisterende auditrække må kun ændres i de kolonner, som en kørsels afslutning flytter: reimport_authorization
--     (status, consumed_at) og reimport_batch (status, finalized_at, observed_counts), de to tabeller, hvis rækker skrives
--     åbne og afsluttes af finalize (private.creation_import_write har UPDATE-rækker for netop dem);
--   * nye rækker er tilladt og tælles pr. tabel (SKELET-lignende opregning: »AUDIT|NY|<tabel>|<antal>«).
-- Fejlkoder (én linje pr. fund: »<KODE>: <nøgle> (<detalje>)«; alle fund skrives, så SELECT 1/0 → exit ≠ 0):
--   IMPORT_AUDIT_SLETTET   en auditrække findes i foer, men ikke i efter (nøgle: <tabel> <pk>);
--   IMPORT_AUDIT_AENDRET   en auditrække er ændret i en kolonne uden for tilladelserne ovenfor (nøgle: <tabel> <pk>);
-- og for kaldet selv: IMPORT_AUDIT_VARIABEL_MANGLER, IMPORT_AUDIT_SNAPSHOT_MANGLER.
-- Opsummering: »IMPORT_AUDIT: auditraekker=<n> uaendret=<n> aendret=<n> slettet=<n> nye=<n> fund=<n>«. Grøn: sidste linje
-- »AUDIT_OK«, exit 0.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?foer}
  \if :{?efter}
  \else
    \echo 'IMPORT_AUDIT_VARIABEL_MANGLER: angiv -v efter=<snapshotnavn>'
    SELECT 1/0 AS efter_mangler;
  \endif
\else
  \echo 'IMPORT_AUDIT_VARIABEL_MANGLER: angiv -v foer=<snapshotnavn>'
  SELECT 1/0 AS foer_mangler;
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;

SELECT to_regclass('import_kontrol.snapshot_graense') IS NOT NULL AS au_findes \gset
\if :au_findes
\else
  \echo 'IMPORT_AUDIT_SNAPSHOT_MANGLER: skemaet import_kontrol findes ikke (kør snapshot.sql først)'
  SELECT 1/0 AS import_kontrol_mangler;
\endif
SELECT EXISTS (SELECT 1 FROM import_kontrol.snapshot_graense WHERE navn=:'foer')
       AND EXISTS (SELECT 1 FROM import_kontrol.snapshot_graense WHERE navn=:'efter') AS au_snapshots_findes \gset
\if :au_snapshots_findes
\else
  \echo 'IMPORT_AUDIT_SNAPSHOT_MANGLER: foer=':foer 'eller efter=':efter 'findes ikke'
  SELECT 1/0 AS snapshot_mangler;
\endif

CREATE TEMP TABLE au_fund(kode text, noegle text, detalje text) ON COMMIT DROP;
CREATE TEMP TABLE au_tilladt(tabel text, kolonne text) ON COMMIT DROP;
INSERT INTO au_tilladt VALUES ('private.reimport_authorization','status'),('private.reimport_authorization','consumed_at'),
  ('private.reimport_batch','status'),('private.reimport_batch','finalized_at'),('private.reimport_batch','observed_counts');

CREATE TEMP TABLE au_foer ON COMMIT DROP AS
SELECT s.tabel, s.pk, s.sha, s.kolonner FROM import_kontrol.snapshot s
  JOIN private.creation_import_tabelklasse() k ON k.tabel=s.tabel AND k.klasse='audit' WHERE s.navn=:'foer';
CREATE TEMP TABLE au_efter ON COMMIT DROP AS
SELECT s.tabel, s.pk, s.sha, s.kolonner FROM import_kontrol.snapshot s
  JOIN private.creation_import_tabelklasse() k ON k.tabel=s.tabel AND k.klasse='audit' WHERE s.navn=:'efter';

INSERT INTO au_fund
SELECT 'IMPORT_AUDIT_SLETTET', f.tabel||' '||f.pk::text, 'auditrækken findes ikke længere i '||:'efter'
  FROM au_foer f WHERE NOT EXISTS (SELECT 1 FROM au_efter e WHERE e.tabel=f.tabel AND e.pk=f.pk);

CREATE TEMP TABLE au_aendret ON COMMIT DROP AS
SELECT f.tabel, f.pk,
       CASE WHEN f.kolonner IS NULL OR e.kolonner IS NULL THEN NULL
            ELSE (SELECT coalesce(array_agg(n.k ORDER BY n.k COLLATE "C"),'{}') FROM jsonb_object_keys(f.kolonner||e.kolonner) n(k)
                   WHERE f.kolonner->n.k IS DISTINCT FROM e.kolonner->n.k) END AS kolonner
  FROM au_foer f JOIN au_efter e ON e.tabel=f.tabel AND e.pk=f.pk AND e.sha<>f.sha;
INSERT INTO au_fund
SELECT 'IMPORT_AUDIT_AENDRET', a.tabel||' '||a.pk::text,
       CASE WHEN a.kolonner IS NULL THEN 'kolonnebilledet mangler i snapshot '||:'foer'||' eller '||:'efter'
            ELSE 'ændrede kolonner {'||array_to_string(a.kolonner,',')||'}; uden tilladelse {'
                 ||array_to_string(ARRAY(SELECT k FROM unnest(a.kolonner) k
                                          WHERE NOT EXISTS (SELECT 1 FROM au_tilladt t WHERE t.tabel=a.tabel AND t.kolonne=k)),',')||'}' END
  FROM au_aendret a
 WHERE a.kolonner IS NULL OR EXISTS (SELECT 1 FROM unnest(a.kolonner) k
                                      WHERE NOT EXISTS (SELECT 1 FROM au_tilladt t WHERE t.tabel=a.tabel AND t.kolonne=k));

\pset tuples_only on
\pset format unaligned
SELECT 'AUDIT|NY|'||e.tabel||'|'||count(*) FROM au_efter e
 WHERE NOT EXISTS (SELECT 1 FROM au_foer f WHERE f.tabel=e.tabel AND f.pk=e.pk) GROUP BY e.tabel ORDER BY e.tabel;
\pset tuples_only off
\pset format aligned
SELECT (SELECT count(*) FROM au_foer) AS au_n_foer,
       (SELECT count(*) FROM au_foer f JOIN au_efter e ON e.tabel=f.tabel AND e.pk=f.pk AND e.sha=f.sha) AS au_n_uaendret,
       (SELECT count(*) FROM au_aendret) AS au_n_aendret,
       (SELECT count(*) FROM au_foer f WHERE NOT EXISTS (SELECT 1 FROM au_efter e WHERE e.tabel=f.tabel AND e.pk=f.pk)) AS au_n_slettet,
       (SELECT count(*) FROM au_efter e WHERE NOT EXISTS (SELECT 1 FROM au_foer f WHERE f.tabel=e.tabel AND f.pk=e.pk)) AS au_n_ny,
       (SELECT count(*) FROM au_fund) AS au_n_fund,
       (SELECT count(*)>0 FROM au_fund) AS au_har_fund,
       (SELECT coalesce(string_agg(f.kode||': '||f.noegle||' ('||f.detalje||')',E'\n' ORDER BY f.kode, f.noegle),'')
          FROM au_fund f) AS au_fund_tekst \gset
\echo 'IMPORT_AUDIT: auditraekker=':au_n_foer 'uaendret=':au_n_uaendret 'aendret=':au_n_aendret 'slettet=':au_n_slettet 'nye=':au_n_ny 'fund=':au_n_fund
\if :au_har_fund
  \echo :au_fund_tekst
  \echo 'IMPORT_AUDIT_FEJL: ':au_n_fund 'fund'
  SELECT 1/0 AS audit_fejlede;
\endif
ROLLBACK;
\echo 'AUDIT_OK'
