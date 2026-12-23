-- tests/sql/import-kontrol/skelet.sql — sammenligning af skeletklassen mellem to snapshots af samme import (7b L1b Task 18;
-- planens B50/B50a). KUN på kopier og testbaser. Læser kun; skriver intet uden for midlertidige tabeller (alt rulles tilbage).
-- Brug: psql -X -v foer=<snapshot> -v efter=<snapshot> -v import_id=<uuid> [-v nyt=1] -d <kopibase> -f .../skelet.sql
--
-- Skeletklassen (private.creation_import_tabelklasse(): kildelaget, fortolkninger, personas, godkendelser, dispositioner,
-- slægten, linjeskemaet m.m.) er det, en fortrydelse bevidst lader stå: kildens læsning af bogen er ikke importens. Efter en
-- fortrydelse skal skelettet derfor være, som det var efter den første fulde skrivning (S1 = S4 = S6), med præcis disse
-- afvigelser, hver for sig målt og navngivet:
--   1. slaegt.status (en aktivering/skjulning flytter slægtens status; fortrydelsen lader den, hvor den står). Kun den
--      kolonne; enhver anden ændret skeletkolonne er et fund.
--   2. Importens familie-accept-versioner (B50/B50a): de accepterede fortolkninger (status accepted, version over 1), hvis
--      decision_evidence peger på en af importens familier (family_id), med deres observation og part. Fortrydelsen sletter
--      dem sammen med familien (en accept må ikke pege på en slettet familie); kun rækker i fortrydelsens egen rækkeliste
--      (private.creation_import_fortrydelse_raekke) og kun i de tre fortolkningstabeller er tilladt slettet. Enhver anden
--      slettet skeletrække er et fund. Det gælder også børneklausulens foreslåede v1 (method boerneklausul-v1, import-l1b-rester c):
--      den må slettes sammen med sin accept-version, observation og part. At den faktisk er slettet, kontrollerer fortrydelsens egen
--      test (skelet_boerneklausul_slettet); S1 mod S4 ser en glemt v1 som uændret. Står en v1 tilbage som NY række (fx S4 mod S6
--      efter en genkørsel), er det et fund (punkt 3).
--   3. Med -v nyt=1 (en genkørsel mellem snapshottene, S4 mod S6): nye skeletrækker, som importens skriveliste har som INSERT i
--      vinduet (id > grænse(foer) og ≤ grænse(efter)) for samme tabel og pk: godkendelsen og dispositionerne for den nye
--      kørsel, og de fortolkninger genkørslen selv opretter (regelfortolkninger og deres observation og part). Uden nyt=1
--      (S1 mod S4) er enhver ny skeletrække et fund. En ny række uden en INSERT på listen er altid et fund, og det er en ny række,
--      der er en accept-version (se punkt 2, læst fra den levende tabel), også med nyt=1: den skulle være fjernet igen.
-- Fejlkoder (én linje pr. fund: »<KODE>: <nøgle> (<detalje>)«; alle fund skrives, så SELECT 1/0 → exit ≠ 0):
--   IMPORT_SKELET_AENDRET       en række i skeletklassen er ændret i en anden kolonne end slaegt.status (nøgle: <tabel> <pk>);
--   IMPORT_SKELET_SLETTET       en skeletrække er slettet uden at være en af importens accept-versioner på fortrydelsens liste;
--   IMPORT_SKELET_NY            en ny skeletrække uden INSERT på skrivelisten i vinduet, eller (uden nyt=1) overhovedet;
-- og for kaldet selv: IMPORT_SKELET_VARIABEL_MANGLER, IMPORT_SKELET_SNAPSHOT_MANGLER, IMPORT_SKELET_IMPORT_UKENDT.
-- Opsummering: »IMPORT_SKELET: vindue=(…] skeletraekker=<n> uaendret=<n> status=<n> accept_slettet=<n> nye=<n> fund=<n>«, de
-- opregnede afvigelser som »SKELET|<STATUS|ACCEPT_SLETTET|NY>|<tabel>|<antal>«. Grøn: sidste linje »SKELET_OK«, exit 0.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?foer}
  \if :{?efter}
    \if :{?import_id}
    \else
      \echo 'IMPORT_SKELET_VARIABEL_MANGLER: angiv -v import_id=<uuid>'
      SELECT 1/0 AS import_id_mangler;
    \endif
  \else
    \echo 'IMPORT_SKELET_VARIABEL_MANGLER: angiv -v efter=<snapshotnavn>'
    SELECT 1/0 AS efter_mangler;
  \endif
\else
  \echo 'IMPORT_SKELET_VARIABEL_MANGLER: angiv -v foer=<snapshotnavn>'
  SELECT 1/0 AS foer_mangler;
\endif
\if :{?nyt}
\else
  \set nyt 0
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;

SELECT to_regclass('import_kontrol.snapshot_graense') IS NOT NULL AS sk_findes \gset
\if :sk_findes
\else
  \echo 'IMPORT_SKELET_SNAPSHOT_MANGLER: skemaet import_kontrol findes ikke (kør snapshot.sql først)'
  SELECT 1/0 AS import_kontrol_mangler;
\endif
SELECT coalesce((SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'foer'),-1) AS g_foer,
       coalesce((SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'efter'),-1) AS g_efter \gset
SELECT :g_foer<0 OR :g_efter<0 OR :g_foer>:g_efter AS sk_snapshot_ugyldig \gset
\if :sk_snapshot_ugyldig
  \echo 'IMPORT_SKELET_SNAPSHOT_MANGLER: foer=':foer '(grænse ':g_foer') efter=':efter '(grænse ':g_efter'); begge skal findes, og foer skal være taget først'
  SELECT 1/0 AS snapshot_ugyldig;
\endif
SELECT :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       AND EXISTS (SELECT 1 FROM private.creation_import i
                    WHERE :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                      AND i.id::text=:'import_id') AS sk_import_kendt \gset
\if :sk_import_kendt
\else
  \echo 'IMPORT_SKELET_IMPORT_UKENDT:' :import_id
  SELECT 1/0 AS import_ukendt;
\endif

CREATE TEMP TABLE sk_fund(kode text, noegle text, detalje text) ON COMMIT DROP;

-- Skeletrækkerne i de to snapshots (kun klassen skelet), med kolonnebilledet.
CREATE TEMP TABLE sk_foer ON COMMIT DROP AS
SELECT s.tabel, s.pk, s.sha, s.kolonner FROM import_kontrol.snapshot s
  JOIN private.creation_import_tabelklasse() k ON k.tabel=s.tabel AND k.klasse='skelet' WHERE s.navn=:'foer';
CREATE TEMP TABLE sk_efter ON COMMIT DROP AS
SELECT s.tabel, s.pk, s.sha, s.kolonner FROM import_kontrol.snapshot s
  JOIN private.creation_import_tabelklasse() k ON k.tabel=s.tabel AND k.klasse='skelet' WHERE s.navn=:'efter';

-- 1. Ændrede rækker: kun slaegt.status er tilladt (et manglende kolonnebillede er et fund).
CREATE TEMP TABLE sk_aendret ON COMMIT DROP AS
SELECT f.tabel, f.pk,
       CASE WHEN f.kolonner IS NULL OR e.kolonner IS NULL THEN NULL
            ELSE (SELECT coalesce(array_agg(n.k ORDER BY n.k COLLATE "C"),'{}') FROM jsonb_object_keys(f.kolonner||e.kolonner) n(k)
                   WHERE f.kolonner->n.k IS DISTINCT FROM e.kolonner->n.k) END AS kolonner
  FROM sk_foer f JOIN sk_efter e ON e.tabel=f.tabel AND e.pk=f.pk AND e.sha<>f.sha;
INSERT INTO sk_fund
SELECT 'IMPORT_SKELET_AENDRET', a.tabel||' '||a.pk::text,
       CASE WHEN a.kolonner IS NULL THEN 'kolonnebilledet mangler i snapshot '||:'foer'||' eller '||:'efter'
            ELSE 'ændrede kolonner {'||array_to_string(a.kolonner,',')||'}' END
  FROM sk_aendret a WHERE NOT (a.tabel='slaegt' AND a.kolonner=ARRAY['status']);

-- 2. Slettede rækker: kun importens accept-versioner på fortrydelsens egen liste.
CREATE TEMP TABLE sk_slettet ON COMMIT DROP AS
SELECT f.tabel, f.pk,
       r.raekke,
       (r.tabel IS NOT NULL) AS paa_fortrydelsens_liste
  FROM sk_foer f
  LEFT JOIN sk_efter e ON e.tabel=f.tabel AND e.pk=f.pk
  LEFT JOIN (SELECT rr.tabel, rr.pk, rr.raekke FROM private.creation_import_fortrydelse_raekke rr
               JOIN private.creation_import_fortrydelse fo ON fo.id=rr.fortrydelse_id AND fo.import_id=:'import_id'::uuid) r
         ON r.tabel=f.tabel AND r.pk=f.pk
 WHERE e.tabel IS NULL;
-- En accept-version: kun en accepteret fortolkning (version over 1) med family_id i decision_evidence, eller den observation eller
-- part, der hører til en sådan fortolkning (deres række bærer interpretation_id; fortolkningen er slettet i samme sæt).
-- import-l1b-rester (c): også børneklausulens foreslåede v1 (version 1, method boerneklausul-v1, proposed), når den accepterede version af
-- samme interpretation_key er slettet i samme sæt, med v1's observation og part. Fortrydelsen skal fjerne den; en v1, der står tilbage
-- efter en fortrydelse, er et fund (se punkt 3). familie-accept-v1's v1 er et S3-forslag og er ikke på listen.
CREATE TEMP TABLE sk_slet_i ON COMMIT DROP AS
SELECT s.pk, s.raekke
  FROM sk_slettet s
 WHERE s.tabel='private.interpretation' AND s.paa_fortrydelsens_liste
   AND ((s.raekke->>'status'='accepted' AND (s.raekke->>'version')::int>1 AND s.raekke->'decision_evidence' ? 'family_id')
     OR (s.raekke->>'status'='proposed' AND (s.raekke->>'version')::int=1 AND s.raekke->>'method'='boerneklausul-v1'
         AND EXISTS (SELECT 1 FROM sk_slettet a WHERE a.tabel='private.interpretation' AND a.paa_fortrydelsens_liste
                      AND a.raekke->>'interpretation_key'=s.raekke->>'interpretation_key'
                      AND a.raekke->>'status'='accepted' AND (a.raekke->>'version')::int>1 AND a.raekke->'decision_evidence' ? 'family_id')));
INSERT INTO sk_fund
SELECT 'IMPORT_SKELET_SLETTET', s.tabel||' '||s.pk::text,
       CASE WHEN NOT s.paa_fortrydelsens_liste THEN 'rækken står ikke på importens fortrydelsesliste'
            ELSE 'rækken er ikke en accept-version af importens familie eller børneklausulens v1 (B50a)' END
  FROM sk_slettet s
 WHERE NOT (s.paa_fortrydelsens_liste
            AND ((s.tabel='private.interpretation' AND EXISTS (SELECT 1 FROM sk_slet_i i WHERE i.pk=s.pk))
              OR (s.tabel IN ('private.interpretation_observation','private.interpretation_party')
                  AND EXISTS (SELECT 1 FROM sk_slet_i f2
                               WHERE CASE WHEN s.tabel='private.interpretation_observation'
                                          THEN f2.pk->>'id'=s.pk->>'interpretation_id'
                                          ELSE f2.raekke->>'interpretation_key'=s.pk->>'interpretation_key'
                                           AND f2.raekke->>'version'=s.pk->>'version' END))));

-- 3. Nye rækker: kun med nyt=1 og kun, når skrivelisten har en INSERT i vinduet for samme tabel og pk.
-- Task 18 fix-runde 1 (F1): en ny række, der er en accept-version af importens familie (læst fra den levende tabel: en accepteret
-- fortolkning med version over 1 og family_id i decision_evidence, eller dens observation eller part), er et fund, selv med nyt=1
-- og en INSERT på listen. En genkørsels accept-versioner opstår og forsvinder igen inden for vinduet; står de tilbage i snapshot
-- efter, har den anden fortrydelse glemt dem, og de må ikke dækkes af genkørslens egne INSERT'er.
CREATE TEMP TABLE sk_ny ON COMMIT DROP AS
SELECT e.tabel, e.pk,
       EXISTS (SELECT 1 FROM private.creation_import_write w
                WHERE w.import_id=:'import_id'::uuid AND w.tabel=e.tabel AND w.pk=e.pk AND w.op='INSERT'
                  AND w.id>:g_foer AND w.id<=:g_efter) AS paa_listen,
       EXISTS (SELECT 1 FROM private.interpretation i
                WHERE ((i.status='accepted' AND i.version>1 AND i.decision_evidence ? 'family_id')
                       OR (i.version=1 AND i.method='boerneklausul-v1'))
                  AND CASE e.tabel
                        WHEN 'private.interpretation' THEN i.id::text=e.pk->>'id'
                        WHEN 'private.interpretation_observation' THEN i.id::text=e.pk->>'interpretation_id'
                        WHEN 'private.interpretation_party' THEN i.interpretation_key::text=e.pk->>'interpretation_key'
                                                                AND i.version::text=e.pk->>'version'
                        ELSE false END) AS er_accept
  FROM sk_efter e LEFT JOIN sk_foer f ON f.tabel=e.tabel AND f.pk=e.pk WHERE f.tabel IS NULL;
INSERT INTO sk_fund
SELECT 'IMPORT_SKELET_NY', n.tabel||' '||n.pk::text,
       CASE WHEN :nyt<>1 THEN 'en ny skeletrække, hvor ingen er tilladt (nyt=0)'
            WHEN NOT n.paa_listen THEN 'rækken har ingen INSERT på skrivelisten i vinduet'
            ELSE 'rækken er en accept-version af importens familie eller børneklausulens v1 (B50a), som en fortrydelse skulle have fjernet' END
  FROM sk_ny n WHERE :nyt<>1 OR NOT n.paa_listen OR n.er_accept;

\pset tuples_only on
\pset format unaligned
SELECT 'SKELET|STATUS|slaegt|'||count(*) FROM sk_aendret WHERE tabel='slaegt' AND kolonner=ARRAY['status'] HAVING count(*)>0;
SELECT 'SKELET|ACCEPT_SLETTET|'||s.tabel||'|'||count(*) FROM sk_slettet s
 WHERE s.paa_fortrydelsens_liste GROUP BY s.tabel ORDER BY s.tabel;
SELECT 'SKELET|NY|'||n.tabel||'|'||count(*) FROM sk_ny n WHERE :nyt=1 AND n.paa_listen GROUP BY n.tabel ORDER BY n.tabel;
\pset tuples_only off
\pset format aligned
SELECT (SELECT count(*) FROM sk_foer) AS sk_n_foer,
       (SELECT count(*) FROM sk_foer f JOIN sk_efter e ON e.tabel=f.tabel AND e.pk=f.pk AND e.sha=f.sha) AS sk_n_uaendret,
       (SELECT count(*) FROM sk_aendret WHERE tabel='slaegt' AND kolonner=ARRAY['status']) AS sk_n_status,
       (SELECT count(*) FROM sk_slettet WHERE paa_fortrydelsens_liste) AS sk_n_slettet,
       (SELECT count(*) FROM sk_ny) AS sk_n_ny,
       (SELECT count(*) FROM sk_fund) AS sk_n_fund,
       (SELECT count(*)>0 FROM sk_fund) AS sk_har_fund,
       (SELECT coalesce(string_agg(f.kode||': '||f.noegle||' ('||f.detalje||')',E'\n' ORDER BY f.kode, f.noegle),'')
          FROM sk_fund f) AS sk_fund_tekst \gset
\echo 'IMPORT_SKELET: vindue=(':g_foer',':g_efter'] skeletraekker=':sk_n_foer 'uaendret=':sk_n_uaendret 'status=':sk_n_status 'accept_slettet=':sk_n_slettet 'nye=':sk_n_ny 'fund=':sk_n_fund
\if :sk_har_fund
  \echo :sk_fund_tekst
  \echo 'IMPORT_SKELET_FEJL: ':sk_n_fund 'fund'
  SELECT 1/0 AS skelet_fejlede;
\endif
ROLLBACK;
\echo 'SKELET_OK'
