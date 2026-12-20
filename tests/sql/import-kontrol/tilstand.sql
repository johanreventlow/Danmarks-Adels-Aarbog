-- tests/sql/import-kontrol/tilstand.sql — id-fri tilstands-sha for basens rækker uden for skelettet (7b L1b Task 18).
-- KUN på kopier og testbaser, aldrig i prod; skemaet import_kontrol står ikke i schema.sql.
-- Brug: psql -X -v navn=<tilstandsnavn> -d <kopibase> -f tests/sql/import-kontrol/tilstand.sql   (se README.md)
--
-- Svarer på »er basen, hvor den var?«: efter en fortrydelse skal alt, en import skabte uden for skelettet, være væk, og alt
-- andet skal stå, som det stod (rundturen, test-import-rundtur.sh: tilstand S0 = S4 = S6). Skeletklassen (kildelaget,
-- fortolkninger m.m., som fortrydelsen bevidst lader stå) sammenlignes i skelet.sql, og auditklassen og de tre kontroltabeller
-- (private.creation_import, _batch, _write) ligger uden for tilstanden.
--
-- Omfang: tabellerne i klasserne slettes, midlertidig og aldrig i private.creation_import_tabelklasse(), undtagen afledte tabeller
-- (private.creation_import_afledt_tabel, fx slaegtsnavn_karantaene: ren projektion af andre rækker, invariant 4; en trigger må
-- slette en fremmed række i dem, så de kan ikke indgå i en »er basen, hvor den var«). Pr. tabel:
--   antal  rækker; og
--   sha    sha256 over rækkernes linjer, hver linje to_jsonb(r) uden de id-holdige og tids- og afledte kolonner, sorteret
--          efter linjen (kollation C). To tabeller med samme rækkeindhold har samme sha uanset id'er og indsættelsestid.
-- Kolonner, der fjernes fra linjen (alle fire er afledt af kataloget, ingen er opregnet pr. tabel):
--   * id'er: en primærnøgle med identity eller en standardværdi fra en sekvens (nextval), uuid-kolonner, fremmednøgle-
--     kolonner, polymorfe id-kolonner (private.creation_import_polymorf; typekolonnen bliver) og id-referencer uden FK
--     (import_kontrol.id_referencer);
--   * tid: timestamp og timestamptz;
--   * cache: kolonner af art cache i private.creation_import_projektion() (invariant 4: afledt, aldrig redigeret).
-- Grænse: en jsonb- eller tekstkolonne, der bærer et id i sin værdi (fx et evidensfelt), står uændret i linjen; tilstanden
-- sammenligner derfor KUN samme base før og efter (S0 mod S4), hvor de rækker, der findes i begge, har samme id'er. Mellem to
-- kørsler af samme import (nye id'er) sammenlignes TOTAL fra indholdshash.sql, som oversætter id'er til stabile nøgler.
-- Gemmer import_kontrol.tilstand(navn, tabel, antal, sha) (til diff af to tilstande) og sætter psql-variablene
--   :tilstand  den samlede sha (over tabel, antal og sha for alle tabeller i omfanget, sorteret efter tabel)
--   :tilstand_tabeller  antal tabeller i omfanget.
-- Fejlkoder (linjen »<KODE>: …« skrives først, derefter SELECT 1/0, så psql slutter med exit ≠ 0):
--   IMPORT_TILSTAND_NAVN_MANGLER   -v navn mangler eller er tomt;
--   IMPORT_TILSTAND_NAVN_FINDES    der findes allerede en tilstand med navnet;
--   IMPORT_TILSTAND_ROLLE          rollen er hverken superbruger eller BYPASSRLS (RLS ville skjule rækker);
--   IMPORT_TILSTAND_UKLASSIFICERET en tabel i public/private mangler en klasse i private.creation_import_tabelklasse().
-- Udskriver »TILSTAND_OK: navn=… tabeller=… raekker=…« og »TILSTAND|<navn>|<sha>«.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?navn}
\else
  \echo 'IMPORT_TILSTAND_NAVN_MANGLER: angiv -v navn=<tilstandsnavn>'
  SELECT 1/0 AS navn_mangler;
\endif
SELECT btrim(:'navn')='' AS navn_tomt \gset
\if :navn_tomt
  \echo 'IMPORT_TILSTAND_NAVN_MANGLER: navnet er tomt'
  SELECT 1/0 AS navn_tomt;
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;
SET LOCAL timezone = 'UTC';
SET LOCAL extra_float_digits = 1;
SET LOCAL IntervalStyle = 'postgres';
SET LOCAL bytea_output = 'hex';

SELECT (SELECT r.rolsuper OR r.rolbypassrls FROM pg_catalog.pg_roles r WHERE r.rolname=current_user) AS ser_alt \gset
\if :ser_alt
\else
  \echo 'IMPORT_TILSTAND_ROLLE: rollen' :USER 'er hverken superbruger eller BYPASSRLS'
  SELECT 1/0 AS rolle_ser_ikke_alt;
\endif

CREATE SCHEMA IF NOT EXISTS import_kontrol;
\ir hjaelpere.sql
CREATE TABLE IF NOT EXISTS import_kontrol.tilstand (
  navn text NOT NULL,
  tabel text NOT NULL,
  antal bigint NOT NULL,
  sha text NOT NULL,
  PRIMARY KEY (navn, tabel)
);

SELECT EXISTS (SELECT 1 FROM import_kontrol.tilstand WHERE navn=:'navn') AS navn_findes \gset
\if :navn_findes
  \echo 'IMPORT_TILSTAND_NAVN_FINDES:' :navn
  SELECT 1/0 AS navn_findes;
\endif

-- Relationerne i public/private uden klasse er et fund (en ny tabel uden klasse ville stå uden for tilstanden).
SELECT coalesce(string_agg(x.tabel,', ' ORDER BY x.tabel),'') AS uklassificeret, count(*)>0 AS er_uklassificeret
  FROM (SELECT CASE WHEN n.nspname='public' THEN c.relname::text ELSE n.nspname||'.'||c.relname END AS tabel
          FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
         WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p') AND NOT c.relispartition) x
 WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_tabelklasse() k WHERE k.tabel=x.tabel)
   AND x.tabel NOT IN ('private.creation_import','private.creation_import_batch','private.creation_import_write') \gset
\if :er_uklassificeret
  \echo 'IMPORT_TILSTAND_UKLASSIFICERET:' :uklassificeret
  SELECT 1/0 AS uklassificeret;
\endif

-- Én INSERT pr. tabel i omfanget (\gexec). Kolonnelisten af kolonner, der fjernes, bygges af kataloget (se hovedet).
SELECT format('INSERT INTO import_kontrol.tilstand(navn,tabel,antal,sha) '
              'SELECT %L, %L, count(*), encode(sha256(convert_to(coalesce(string_agg(y.linje,E''\n'' ORDER BY y.linje COLLATE "C"),''''),''UTF8'')),''hex'') '
              'FROM (SELECT (to_jsonb(r) - %L::text[])::text AS linje FROM %s r) y',
              :'navn', t.tabel, coalesce(f.kolonner,'{}'::text[]), t.rel)
  FROM (SELECT k.tabel, import_kontrol.relation(k.tabel) AS rel
          FROM private.creation_import_tabelklasse() k
         WHERE k.klasse IN ('slettes','midlertidig','aldrig')
           AND NOT private.creation_import_afledt_tabel(k.tabel)) t
  LEFT JOIN LATERAL (
    SELECT array_agg(DISTINCT a.attname::text ORDER BY a.attname::text) AS kolonner
      FROM pg_catalog.pg_attribute a
     WHERE a.attrelid=t.rel AND a.attnum>0 AND NOT a.attisdropped
       AND (a.atttypid IN ('uuid'::regtype,'timestamptz'::regtype,'timestamp'::regtype)
            OR (a.attidentity<>'' AND a.attnum=ANY(SELECT unnest(i.indkey) FROM pg_catalog.pg_index i WHERE i.indrelid=t.rel AND i.indisprimary))
            OR (a.attnum=ANY(SELECT unnest(i.indkey) FROM pg_catalog.pg_index i WHERE i.indrelid=t.rel AND i.indisprimary)
                AND EXISTS (SELECT 1 FROM pg_catalog.pg_attrdef d WHERE d.adrelid=t.rel AND d.adnum=a.attnum
                              AND pg_catalog.pg_get_expr(d.adbin,d.adrelid) LIKE 'nextval(%'))
            OR EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k WHERE k.conrelid=t.rel AND k.contype='f' AND a.attnum=ANY(k.conkey))
            OR EXISTS (SELECT 1 FROM private.creation_import_polymorf() p WHERE p.tabel=t.tabel AND p.id_kolonne=a.attname)
            OR EXISTS (SELECT 1 FROM import_kontrol.id_referencer() x WHERE x.tabel=t.tabel AND x.kolonne=a.attname)
            OR EXISTS (SELECT 1 FROM private.creation_import_projektion() pr WHERE pr.tabel=t.tabel AND pr.kolonne=a.attname AND pr.art='cache'))
  ) f ON true
 ORDER BY t.tabel \gexec

SELECT (SELECT count(*) FROM import_kontrol.tilstand WHERE navn=:'navn') AS tilstand_tabeller,
       (SELECT coalesce(sum(antal),0) FROM import_kontrol.tilstand WHERE navn=:'navn') AS tilstand_raekker,
       (SELECT encode(sha256(convert_to(string_agg(t.tabel||'|'||t.antal||'|'||t.sha,E'\n' ORDER BY t.tabel COLLATE "C"),'UTF8')),'hex')
          FROM import_kontrol.tilstand t WHERE t.navn=:'navn') AS tilstand \gset
COMMIT;
\echo 'TILSTAND_OK: navn=':navn 'tabeller=':tilstand_tabeller 'raekker=':tilstand_raekker
\echo TILSTAND|:navn|:tilstand
