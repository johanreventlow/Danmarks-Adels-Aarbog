-- tests/sql/import-kontrol/uberoert.sql — »Reventlow uberørt« (7b L1a Task 4; spec §10.3, planens designvalg 13): den
-- opregnede liste over EKSISTERENDE rækker uden for importen, der er ændret mellem to snapshots (snapshot.sql). KUN på
-- kopier og testbaser. Læser kun; skriver intet uden for midlertidige tabeller (alt rulles tilbage).
-- Brug: psql -X -v foer=<snapshot> -v efter=<snapshot> -v import_id=<uuid> [-v tillad=<fil>] -d <kopibase> -f .../uberoert.sql
--
-- Fremmede rækker: (tabel, pk) i snapshot foer, som er ÆNDRET (anden sha i efter) eller SLETTET (mangler i efter), og som
-- importen ikke har oprettet: importens FØRSTE listerække for nøglen blandt id ≤ grænse(foer) er ikke en INSERT (eller
-- der er ingen). Rækker, importen skabte i en tidligere batch før foer, er dens egne; en række fra før importen, som
-- importen har slettet og indsat igen (før foer eller i vinduet), er stadig fremmed. De tre kontroltabeller (private.creation_import,
-- _batch og _write) er ikke med; dem kontrollerer sammenlign.sql. Nye rækker (kun i efter) er ikke med: dem dækker
-- sammenlign.sql's IKKE_PAA_LISTEN. Hvilke kolonner der ændrede sig, læses af snapshottenes kolonnebillede
-- (import_kontrol.snapshot.kolonner; et manglende billede er et fund).
-- RØRT (PR 1's fix-bølge, A3): en eksisterende række, importen ikke har oprettet, som er UÆNDRET mellem foer og efter
-- (samme sha), men som importen har listerækker for i vinduet (fx en UPDATE frem og tilbage), er også fremmed: importen
-- må ikke røre den (designvalg 13). Kolonnerne er foreningen af listerækkernes kolonner, {*} hvis nøglen har en INSERT-
-- eller DELETE-listerække. Kontrakt: vinduet foer → efter køres UDEN fremmede writere; en anden sessions ændring og
-- tilbagerulning uden listerække ser værktøjet ikke (samme sha, ingen listerække).
-- Den opregnede liste: én linje pr. fremmed række, sorteret efter tabel og pk,
--   FREMMED|<ÆNDRET|SLETTET|RØRT>|<tabel>|<pk>|{<ændrede/rørte kolonner>}|<element>|<tilladt|afvist>
-- hvor element er listerækkernes element_id for nøglen i vinduet (importen, id > grænse(foer) og ≤ grænse(efter);
-- kommasepareret, ∅ for NULL eller ingen listerække), og kolonnerne for SLETTET er {*} (hele rækken).
-- Uden tillad afvises ENHVER fremmed række, også en ændring kun i cache-kolonner (designvalg 13).
-- Med -v tillad=<fil> (L1b): en ÆNDRET eller RØRT række er tilladt, når HVER ændret (rørt) kolonne står i filen som
-- (tabel, pk, kolonne) med en grund; en RØRT række med {*} kan aldrig tillades. Filen læses på klientsiden (psql, ikke serveren). Format, én tilladelse pr. linje, tab-adskilt:
--   <tabel>\t<pk som json-objekt>\t<kolonne>\t<grund>
-- tabel i skrivelistens form (public uden skema, private med »private.«); pk sammenlignes som jsonb (mellemrum og
-- nøgleorden er ligegyldige); kolonnen skal være art cache for tabellen i private.creation_import_projektion(); grunden
-- må ikke være tom. Tomme linjer og linjer, der begynder med #, springes over. En linje, der ikke overholder formatet, er
-- et fund (fail-closed). En SLETTET række kan aldrig tillades, undtagen i en AFLEDT tabel (L1b Task 18:
-- private.creation_import_afledt_tabel, fx slaegtsnavn_karantaene, som regen_person_visning sletter fra også for en fremmed
-- person): dér er sletningen en afledning og er tilladt uden tilladelse. Tilladelser, ingen fremmed ændring brugte, udskrives som
-- TILLAD_UBRUGT|linje <n>|<tabel>|<pk>|<kolonne> og tælles, men er ikke et fund.
-- Fejlkoder (én linje pr. fund: »<KODE>: <nøgle> (<detalje>)«; alle fund skrives, så SELECT 1/0 → exit ≠ 0):
--   IMPORT_UBEROERT_AFVIGER          en fremmed række, der ikke er tilladt (nøgle: <tabel> <pk>; detaljen nævner de
--                                    ændrede kolonner, dem uden tilladelse og elementet);
--   IMPORT_UBEROERT_TILLAD_UGYLDIG   tilladelsesfilen kan ikke læses (nøgle: fil <sti>), eller en linje overholder ikke
--                                    formatet (nøgle: linje <n>);
-- og for kaldet selv: IMPORT_UBEROERT_VARIABEL_MANGLER, IMPORT_UBEROERT_SNAPSHOT_MANGLER (eller grænserne i forkert
-- orden), IMPORT_UBEROERT_IMPORT_UKENDT.
-- Opsummering: »IMPORT_UBEROERT: vindue=(…] eksisterende=<n> fremmede=<n> tilladt=<n> afvist=<n> listeraekker=<n>
-- tilladelser=<n> ubrugte=<n> fund=<n>« (eksisterende = rækker i foer uden for kontroltabellerne, som importen ikke har
-- oprettet). Grøn: sidste linje »UBEROERT_OK <antal fremmede rækker>«, exit 0.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?foer}
  \if :{?efter}
    \if :{?import_id}
    \else
      \echo 'IMPORT_UBEROERT_VARIABEL_MANGLER: angiv -v import_id=<uuid>'
      SELECT 1/0 AS import_id_mangler;
    \endif
  \else
    \echo 'IMPORT_UBEROERT_VARIABEL_MANGLER: angiv -v efter=<snapshotnavn>'
    SELECT 1/0 AS efter_mangler;
  \endif
\else
  \echo 'IMPORT_UBEROERT_VARIABEL_MANGLER: angiv -v foer=<snapshotnavn>'
  SELECT 1/0 AS foer_mangler;
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;

SELECT to_regclass('import_kontrol.snapshot_graense') IS NOT NULL AS iu_ik_findes \gset
\if :iu_ik_findes
\else
  \echo 'IMPORT_UBEROERT_SNAPSHOT_MANGLER: skemaet import_kontrol findes ikke (kør snapshot.sql først)'
  SELECT 1/0 AS import_kontrol_mangler;
\endif
SELECT coalesce((SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'foer'),-1) AS g_foer,
       coalesce((SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'efter'),-1) AS g_efter \gset
SELECT :g_foer<0 OR :g_efter<0 OR :g_foer>:g_efter AS iu_snapshot_ugyldig \gset
\if :iu_snapshot_ugyldig
  \echo 'IMPORT_UBEROERT_SNAPSHOT_MANGLER: foer=':foer '(grænse ':g_foer') efter=':efter '(grænse ':g_efter'); begge skal findes, og foer skal være taget først'
  SELECT 1/0 AS snapshot_ugyldig;
\endif
SELECT :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       AND EXISTS (SELECT 1 FROM private.creation_import i
                    WHERE :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                      AND i.id::text=:'import_id') AS iu_import_kendt \gset
\if :iu_import_kendt
\else
  \echo 'IMPORT_UBEROERT_IMPORT_UKENDT:' :import_id
  SELECT 1/0 AS import_ukendt;
\endif
-- Fælles hjælpere (idempotent; rulles tilbage med resten). Kolonnebilledet i snapshottet er bygget med kanonisk_sha.
\ir hjaelpere.sql

CREATE TEMP TABLE iu_fund(kode text, noegle text, detalje text) ON COMMIT DROP;

-- Tilladelseslisten (tom uden -v tillad).
CREATE TEMP TABLE iu_tillad(linje int, tabel text, pk jsonb, kolonne text, grund text) ON COMMIT DROP;
\if :{?tillad}
  -- Klientsiden: psql's backtick kører i kalderens skal (aldrig serverens filsystem); :'tillad' citeres som ét argument.
  \set iu_tillad_laesbar `test -f :'tillad' && test -r :'tillad' && echo true || echo false`
  \if :iu_tillad_laesbar
    \set iu_tillad_tekst `cat -- :'tillad'`
    CREATE TEMP TABLE iu_tillad_raa ON COMMIT DROP AS
    SELECT t.nr::int AS linje, regexp_replace(t.l, E'\r$', '') AS l
      FROM regexp_split_to_table(:'iu_tillad_tekst', E'\n') WITH ORDINALITY t(l, nr);
    DELETE FROM iu_tillad_raa WHERE btrim(l, E' \t')='' OR l ~ '^\s*#';
    -- Felterne og deres prøver (pk parses kun, når den er gyldig json; CASE bestemmer rækkefølgen).
    CREATE TEMP TABLE iu_tillad_felter ON COMMIT DROP AS
    SELECT y.*,
           y.antal=4 AND btrim(y.tabel)<>'' AND y.pk_ok AND btrim(y.grund, E' \t')<>''
             AND EXISTS (SELECT 1 FROM private.creation_import_projektion() p
                          WHERE p.tabel=y.tabel AND p.kolonne=y.kolonne AND p.art='cache') AS gyldig
      FROM (SELECT r.linje, cardinality(f) AS antal, coalesce(f[1],'') AS tabel, coalesce(f[2],'') AS pk_tekst,
                   coalesce(f[3],'') AS kolonne, coalesce(f[4],'') AS grund,
                   CASE WHEN pg_input_is_valid(coalesce(f[2],''),'jsonb')
                        THEN jsonb_typeof(f[2]::jsonb)='object' ELSE false END AS pk_ok
              FROM iu_tillad_raa r, LATERAL (SELECT string_to_array(r.l, E'\t') AS f) s) y;
    INSERT INTO iu_fund
    SELECT 'IMPORT_UBEROERT_TILLAD_UGYLDIG', 'linje '||x.linje,
           CASE WHEN x.antal<>4
                  THEN format('forventede 4 tab-adskilte felter (tabel, pk, kolonne, grund), fandt %s', x.antal)
                WHEN btrim(x.tabel)='' THEN 'tabel mangler'
                WHEN NOT x.pk_ok THEN 'pk er ikke et json-objekt'
                WHEN btrim(x.grund, E' \t')='' THEN 'grund mangler'
                ELSE format('kolonnen %s er ikke art cache for tabellen %s i private.creation_import_projektion()',
                            x.kolonne, x.tabel) END
      FROM iu_tillad_felter x WHERE NOT x.gyldig;
    INSERT INTO iu_tillad(linje, tabel, pk, kolonne, grund)
    SELECT x.linje, x.tabel, x.pk_tekst::jsonb, x.kolonne, x.grund FROM iu_tillad_felter x WHERE x.gyldig;
  \else
    INSERT INTO iu_fund VALUES ('IMPORT_UBEROERT_TILLAD_UGYLDIG', 'fil '||:'tillad', 'filen findes ikke eller kan ikke læses');
  \endif
\endif

-- Eksisterende rækker i foer uden for kontroltabellerne, som importen ikke har oprettet. Rækken er importens egen,
-- kun når importens FØRSTE listerække for nøglen (blandt id ≤ grænse(foer)) er en INSERT: importen skabte den. Er den
-- første en DELETE eller UPDATE, fandtes rækken før importen (importens sletninger og ændringer logges altid), også
-- når en senere batch har indsat den igen (DELETE … INSERT før foer, fx slaegtsnavn_karantaene via
-- regen_person_visning). En DELETE … INSERT i vinduet ændrer intet ved dette (listerækkerne ligger efter foer).
CREATE TEMP TABLE iu_eksisterende ON COMMIT DROP AS
SELECT f.tabel, f.pk, f.sha, f.kolonner
  FROM import_kontrol.snapshot f
 WHERE f.navn=:'foer'
   AND f.tabel NOT IN ('private.creation_import','private.creation_import_batch','private.creation_import_write')
   AND (SELECT (array_agg(w.op ORDER BY w.id))[1] FROM private.creation_import_write w
         WHERE w.import_id=:'import_id'::uuid AND w.tabel=f.tabel AND w.pk=f.pk AND w.id<=:g_foer)
       IS DISTINCT FROM 'INSERT';
-- De fremmede: ÆNDRET eller SLETTET mellem foer og efter, med de ændrede kolonner (NULL = kolonnebilledet mangler).
CREATE TEMP TABLE iu_fremmed ON COMMIT DROP AS
SELECT x.tabel, x.pk, CASE WHEN e.tabel IS NULL THEN 'SLETTET' ELSE 'ÆNDRET' END AS effekt,
       CASE WHEN e.tabel IS NULL THEN ARRAY['*']
            WHEN x.kolonner IS NULL OR e.kolonner IS NULL THEN NULL
            ELSE (SELECT coalesce(array_agg(n.k ORDER BY n.k COLLATE "C"),'{}')
                    FROM jsonb_object_keys(x.kolonner||e.kolonner) n(k)
                   WHERE x.kolonner->n.k IS DISTINCT FROM e.kolonner->n.k) END AS kolonner,
       (SELECT coalesce(string_agg(DISTINCT coalesce(w.element_id,'∅'), ',' ORDER BY coalesce(w.element_id,'∅')),'∅')
          FROM private.creation_import_write w
         WHERE w.import_id=:'import_id'::uuid AND w.tabel=x.tabel AND w.pk=x.pk
           AND w.id>:g_foer AND w.id<=:g_efter) AS element
  FROM iu_eksisterende x
  LEFT JOIN import_kontrol.snapshot e ON e.navn=:'efter' AND e.tabel=x.tabel AND e.pk=x.pk
 WHERE e.tabel IS NULL OR e.sha<>x.sha;
-- PR 1's fix-bølge (A3, Ruling 12): importen må slet ikke RØRE en fremmed række (designvalg 13), ikke kun lade den stå
-- med samme sluttilstand. En fremmed række uden nettoeffekt (samme sha i foer og efter), som importen har listerækker
-- for i vinduet (fx en UPDATE frem og tilbage, eller DELETE … INSERT med samme indhold), er derfor også fremmed med
-- effekten RØRT. Kolonnerne er foreningen af listerækkernes kolonner; har nøglen en INSERT- eller DELETE-listerække, er
-- de {*} (hele rækken). En fremmed sessions ændring og tilbagerulning UDEN listerække kan værktøjet ikke se (kendt rest:
-- vinduet køres uden fremmede writere).
INSERT INTO iu_fremmed(tabel, pk, effekt, kolonner, element)
SELECT x.tabel, x.pk, 'RØRT',
       CASE WHEN bool_or(w.op<>'UPDATE') THEN ARRAY['*']
            ELSE (SELECT coalesce(array_agg(DISTINCT k ORDER BY k),'{}')
                    FROM private.creation_import_write w2, unnest(w2.kolonner) k
                   WHERE w2.import_id=:'import_id'::uuid AND w2.tabel=x.tabel AND w2.pk=x.pk
                     AND w2.id>:g_foer AND w2.id<=:g_efter) END,
       coalesce(string_agg(DISTINCT coalesce(w.element_id,'∅'), ',' ORDER BY coalesce(w.element_id,'∅')),'∅')
  FROM iu_eksisterende x
  JOIN import_kontrol.snapshot e ON e.navn=:'efter' AND e.tabel=x.tabel AND e.pk=x.pk AND e.sha=x.sha
  JOIN private.creation_import_write w ON w.import_id=:'import_id'::uuid AND w.tabel=x.tabel AND w.pk=x.pk
                                      AND w.id>:g_foer AND w.id<=:g_efter
 GROUP BY x.tabel, x.pk;
-- Hver fremmed række er tilladt, når den er ÆNDRET eller RØRT med kendte kolonner (ikke {*}), og hver ændrede eller rørte
-- kolonne er opregnet i tilladelseslisten for (tabel, pk); eller når den er SLETTET i en afledt tabel (L1b Task 18). Listens kolonner er allerede prøvet som cache (ellers
-- TILLAD_UGYLDIG). For RØRT gælder altså samme cache-regel som for en nettoændring.
ALTER TABLE iu_fremmed ADD COLUMN uden_tilladelse text[];
UPDATE iu_fremmed f
   SET uden_tilladelse=CASE WHEN f.kolonner IS NULL OR f.effekt NOT IN ('ÆNDRET','RØRT') OR '*'=ANY(f.kolonner)
                              THEN f.kolonner
                            ELSE (SELECT coalesce(array_agg(k ORDER BY k COLLATE "C"),'{}') FROM unnest(f.kolonner) k
                                   WHERE NOT EXISTS (SELECT 1 FROM iu_tillad t
                                                      WHERE t.tabel=f.tabel AND t.pk=f.pk AND t.kolonne=k)) END;
ALTER TABLE iu_fremmed ADD COLUMN tilladt boolean;
UPDATE iu_fremmed f
   SET tilladt = (f.effekt IN ('ÆNDRET','RØRT') AND f.kolonner IS NOT NULL AND cardinality(f.kolonner)>0
                  AND NOT '*'=ANY(f.kolonner) AND cardinality(f.uden_tilladelse)=0)
                 -- L1b Task 18: en afledt tabel (private.creation_import_afledt_tabel: kun cache-kolonner uden for primærnøglen,
                 -- fx slaegtsnavn_karantaene) kan en trigger slette en fremmed række i: regen_person_visning sletter karantænen
                 -- for en fremmed person, når en importeret persons slægtsnavn bringer antallet af forskellige ned til ét.
                 -- Sletningen er en afledning, ikke en redaktionel ændring, og kræver ingen tilladelse.
                 OR (f.effekt='SLETTET' AND private.creation_import_afledt_tabel(f.tabel));
INSERT INTO iu_fund
SELECT 'IMPORT_UBEROERT_AFVIGER', f.tabel||' '||f.pk::text,
       CASE WHEN f.kolonner IS NULL
              THEN 'kolonnebilledet mangler i snapshot '||:'foer'||' eller '||:'efter'||' (tag begge snapshots med denne snapshot.sql)'
            ELSE format('kolonner {%s}; %s; element %s%s', array_to_string(f.kolonner,','),
                        CASE WHEN f.effekt='SLETTET' THEN 'rækken er slettet og kan ikke tillades'
                             WHEN f.effekt='RØRT' AND '*'=ANY(f.kolonner)
                               THEN 'rørt uden nettoeffekt med INSERT/DELETE på listen; kan ikke tillades'
                             WHEN f.effekt='RØRT'
                               THEN 'rørt uden nettoeffekt; uden tilladelse {'||array_to_string(f.uden_tilladelse,',')||'}'
                             ELSE 'uden tilladelse {'||array_to_string(f.uden_tilladelse,',')||'}' END,
                        f.element,
                        CASE WHEN (SELECT count(*) FROM iu_tillad)=0 THEN '; ingen gyldige tilladelser' ELSE '' END) END
  FROM iu_fremmed f WHERE NOT f.tilladt;

-- Udskrift: den opregnede liste, ubrugte tilladelser, opsummering og fund.
\pset tuples_only on
\pset format unaligned
SELECT 'FREMMED|'||f.effekt||'|'||f.tabel||'|'||f.pk::text||'|{'||coalesce(array_to_string(f.kolonner,','),'?')||'}|'
       ||f.element||'|'||CASE WHEN f.tilladt THEN 'tilladt' ELSE 'afvist' END
  FROM iu_fremmed f ORDER BY f.tabel, f.pk::text;
SELECT 'TILLAD_UBRUGT|linje '||t.linje||'|'||t.tabel||'|'||t.pk::text||'|'||t.kolonne
  FROM iu_tillad t
 WHERE NOT EXISTS (SELECT 1 FROM iu_fremmed f WHERE f.tilladt AND f.tabel=t.tabel AND f.pk=t.pk AND t.kolonne=ANY(f.kolonner))
 ORDER BY t.linje;
\pset tuples_only off
\pset format aligned
SELECT (SELECT count(*) FROM iu_eksisterende) AS iu_n_eksisterende,
       (SELECT count(*) FROM iu_fremmed) AS iu_n_fremmede,
       (SELECT count(*) FROM iu_fremmed WHERE tilladt) AS iu_n_tilladt,
       (SELECT count(*) FROM iu_fremmed WHERE NOT tilladt) AS iu_n_afvist,
       (SELECT count(*) FROM private.creation_import_write w
         WHERE w.import_id=:'import_id'::uuid AND w.id>:g_foer AND w.id<=:g_efter) AS iu_n_listeraekker,
       (SELECT count(*) FROM iu_tillad) AS iu_n_tilladelser,
       (SELECT count(*) FROM iu_tillad t
         WHERE NOT EXISTS (SELECT 1 FROM iu_fremmed f WHERE f.tilladt AND f.tabel=t.tabel AND f.pk=t.pk
                                                        AND t.kolonne=ANY(f.kolonner))) AS iu_n_ubrugte,
       (SELECT count(*) FROM iu_fund) AS iu_n_fund,
       (SELECT count(*)>0 FROM iu_fund) AS iu_har_fund,
       (SELECT coalesce(string_agg(f.kode||': '||f.noegle||' ('||f.detalje||')',E'\n' ORDER BY f.kode, f.noegle),'')
          FROM iu_fund f) AS iu_fund_tekst \gset
\echo 'IMPORT_UBEROERT: vindue=(':g_foer',':g_efter'] eksisterende=':iu_n_eksisterende 'fremmede=':iu_n_fremmede 'tilladt=':iu_n_tilladt 'afvist=':iu_n_afvist 'listeraekker=':iu_n_listeraekker 'tilladelser=':iu_n_tilladelser 'ubrugte=':iu_n_ubrugte 'fund=':iu_n_fund
\if :iu_har_fund
  \echo :iu_fund_tekst
  \echo 'IMPORT_UBEROERT_FEJL: ':iu_n_fund 'fund'
  SELECT 1/0 AS uberoert_fejlede;
\endif
ROLLBACK;
\echo 'UBEROERT_OK' :iu_n_fremmede
