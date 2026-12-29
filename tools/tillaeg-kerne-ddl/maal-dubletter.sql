-- Målingen før opgave 10 (docs/superpowers/plans/2026-12-28-tillaeg-nye-personer.md, opgave 2): hver kendt person i en import søges, som om han var ny.
-- Kør kun på en lokal kopi, fra repo-roden:
--   psql -X -v ON_ERROR_STOP=1 -d <kopi> -v importer='<mønster til import_key, fx reventlow-%>' -v ventet=114 -f tools/tillaeg-kerne-ddl/maal-dubletter.sql
-- Udskriften er KUN antal og tid: ingen navne, datoer, id'er eller nøgler. Filen skriver i den kopi, den kører mod,
-- men kun inde i en transaktion, der altid rulles tilbage (og ikke kan gemmes), og den afviser alt andet end en lokal socket. Hver import tæller som én liste.
-- En søgt person er en, listens godkendelse har et kort på (kendt_person). Han søges alene, med listens egne forslag om navn og fødsel, og med det, basen ved om
-- hans familie: forældreparret (kun når familien har netop to partnere), forældrenes familie, hans slægt og én ægtefælle. »Selv« er hans gruppes kanoniske
-- person. En person uden navneforslag kan ikke søges og tælles for sig. Har importen selv oprettet personen, er han ikke kandidat: målingen er til lister
-- med kendte. Påstande, en af de målte importer har skrevet, holdes ude. En pladsholder (»(Datter)«, »N. N.«) er ikke et navn.
-- ventet er antallet af forskellige personer, der skal søges. Sidste linje er BESTÅET eller IKKE BESTÅET efter planens krav.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?importer}
\else
  \set importer '%'
\endif
\if :{?ventet}
\else
  \set ventet ''
\endif
BEGIN;
SET LOCAL search_path=pg_catalog,public,private;
\pset footer off
-- Kun en lokal socket: over TCP kan man ikke se forskel på kopien og den rigtige base.
SELECT inet_server_addr() IS NULL AND left(:'HOST',1)='/' AS maal_lokal \gset
\if :maal_lokal
\else
  DO $$ BEGIN RAISE EXCEPTION 'MAAL_KUN_LOKAL_SOCKET'; END $$;
\endif
\ir maal-dubletter-krop.sql
SELECT linje FROM maal_ud ORDER BY nr,orden;
ROLLBACK;
