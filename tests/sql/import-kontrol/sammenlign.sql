-- tests/sql/import-kontrol/sammenlign.sql — uafhængig før/efter-sammenligning af en import mod dens skriveliste
-- (7b L0 Task 8; spec §6.2). Beviser, at private.creation_import_write er fuldstændig: hver række, der er ændret
-- mellem to snapshots (snapshot.sql), står på listen med samme nettoeffekt og samme indhold, og listen nævner intet,
-- der ikke skete. KUN på kopier og testbaser. Læser kun; skriver intet uden for midlertidige tabeller.
-- Brug: psql -X -v foer=<snapshot> -v efter=<snapshot> -v import_id=<uuid> -d <kopibase> -f .../sammenlign.sql
--
-- Diffen læser kun import_kontrol.snapshot (pg_catalog-bygget, uafhængig af tabelklassekataloget): pr. (tabel, pk)
-- NY (kun i efter), SLETTET (kun i før) eller ÆNDRET (begge, forskellig sha). Hver diffrække udskrives som
-- »<effekt> <tabel> <pk>«. De tre kontroltabeller (private.creation_import, private.creation_import_batch,
-- private.creation_import_write) indgår ikke i diffen; de kontrolleres for sig (nederst).
-- Listen: kun importens listerækker i snapshotvinduet id > grænse(foer) AND id <= grænse(efter). Et snapshot før
-- importens første batch giver hele importens kumulative nettoeffekt; et snapshot før en replay giver kun replayens
-- egne rækker (de oprindelige INSERT-logninger ligger før vinduet).
-- Nettoeffekten pr. (tabel, pk) på listen (nettoeffekt.sql, delt med indholdshash.sql), rækkerne ordnet efter id:
--   første op INSERT, sidste op DELETE                → ingen (kun lovlig for klassen midlertidig i én batch, fx kvitteringerne);
--   første op INSERT, ellers                          → NY;
--   første op UPDATE/DELETE, sidste op DELETE         → SLETTET (rækken fandtes før);
--   ellers (kun UPDATE, eller DELETE … INSERT)        → ÆNDRET.
-- En nøgle er audit, når mindst én af dens listerækker i vinduet har klassen audit (klassen fra listerækken, ikke fra
-- tabelklasse(): en fanget UPDATE på en audit-tabel har klassen projektion). For audit sammenlignes kun (tabel, pk),
-- ikke nettoeffekten: en autorisation kan være oprettet før vinduet eller i samme transaktion som batchen (M5).
-- Fejlkoder (én linje pr. fund: »<KODE>: <tabel> <pk> (<detalje>)«; alle fund skrives, så SELECT 1/0 → exit ≠ 0):
--   IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN     en diffnøgle uden samme nettoeffekt på listen (audit: uden listerække);
--   IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN      nettoeffekt NY eller SLETTET på listen uden diffnøgle, eller nettoeffekt
--                                            »ingen«, medmindre alle nøglens listerækker har klassen midlertidig og
--                                            ligger i samme batch (planens designvalg 2, Ruling 23). Undtaget er altså
--                                            kun midlertidig i én batch og ÆNDRET uden diff (en UPDATE, der endte på
--                                            samme værdi);
--   IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER     diffnøgle med nettoeffekt NY/ÆNDRET (alle klasser, også audit): rækkens
--                                            aktuelle private.creation_import_after_sha ≠ after_sha256 på nøglens seneste
--                                            listerække i vinduet (fx en fremmed UPDATE efter finalize);
--   IMPORT_SAMMENLIGNING_SHA_MANGLER         nøglens seneste listerække i vinduet har after_sha256 NULL;
--   IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN  (L1a Task 4) ÆNDRET-diffnøgle på listen, hvis ændrede kolonner
--                                            (snapshottenes kolonnebillede) ikke alle står i foreningen af listens
--                                            kolonner for nøglen i vinduet; detaljen nævner de overskydende kolonner og
--                                            listens. Cache-kolonner er ikke undtaget. En INSERT/DELETE på nøglen i
--                                            vinduet dækker hele rækken. Et manglende kolonnebillede er også et fund;
--   IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT  rækken er ændret siden efter-snapshottet (indholdskontrollen læser den
--                                            aktuelle række, så intet må skrive mellem snapshot efter og sammenligningen);
--   IMPORT_SAMMENLIGNING_KONTROLTABEL        en kontroltabel er vokset med andet end importens egne rækker, eller en
--                                            eksisterende række er ændret eller slettet (importens egen
--                                            creation_import-række må kun ændre status forberedt → delvist skrevet og
--                                            updated_at, som red_finalize_import_batch gør; kolonnerne læses af
--                                            snapshottenes kolonnebillede, og mangler det, er det også et fund);
-- og for kaldet selv: IMPORT_SAMMENLIGNING_VARIABEL_MANGLER, IMPORT_SAMMENLIGNING_SNAPSHOT_MANGLER (eller grænserne i
-- forkert orden), IMPORT_SAMMENLIGNING_IMPORT_UKENDT.
-- Grøn: »IMPORT_SAMMENLIGNING_OK: …«, exit 0.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?foer}
  \if :{?efter}
    \if :{?import_id}
    \else
      \echo 'IMPORT_SAMMENLIGNING_VARIABEL_MANGLER: angiv -v import_id=<uuid>'
      SELECT 1/0 AS import_id_mangler;
    \endif
  \else
    \echo 'IMPORT_SAMMENLIGNING_VARIABEL_MANGLER: angiv -v efter=<snapshotnavn>'
    SELECT 1/0 AS efter_mangler;
  \endif
\else
  \echo 'IMPORT_SAMMENLIGNING_VARIABEL_MANGLER: angiv -v foer=<snapshotnavn>'
  SELECT 1/0 AS foer_mangler;
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;
-- Samme fire indstillinger som snapshot.sql og creation_import_after_sha (kontrollen af efter-snapshottet nedenfor).
SET LOCAL timezone = 'UTC';
SET LOCAL extra_float_digits = 1;
SET LOCAL IntervalStyle = 'postgres';
SET LOCAL bytea_output = 'hex';

SELECT to_regclass('import_kontrol.snapshot_graense') IS NOT NULL AS ik_findes \gset
\if :ik_findes
\else
  \echo 'IMPORT_SAMMENLIGNING_SNAPSHOT_MANGLER: skemaet import_kontrol findes ikke (kør snapshot.sql først)'
  SELECT 1/0 AS import_kontrol_mangler;
\endif
SELECT coalesce((SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'foer'),-1) AS g_foer,
       coalesce((SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn=:'efter'),-1) AS g_efter \gset
SELECT :g_foer<0 OR :g_efter<0 OR :g_foer>:g_efter AS snapshot_ugyldig \gset
\if :snapshot_ugyldig
  \echo 'IMPORT_SAMMENLIGNING_SNAPSHOT_MANGLER: foer=':foer '(grænse ':g_foer') efter=':efter '(grænse ':g_efter'); begge skal findes, og foer skal være taget først'
  SELECT 1/0 AS snapshot_ugyldig;
\endif
SELECT :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       AND EXISTS (SELECT 1 FROM private.creation_import i
                    WHERE :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                      AND i.id::text=:'import_id') AS import_kendt \gset
\if :import_kendt
\else
  \echo 'IMPORT_SAMMENLIGNING_IMPORT_UKENDT:' :import_id
  SELECT 1/0 AS import_ukendt;
\endif
-- Fælles hjælpere (idempotent; rulles tilbage med resten). Sammenligningen her er inden for samme base og bruger dem
-- bevidst ikke: ik_raekke_sha er snapshot.sql's formel (jsonb::text, uafhængig af kollation), og indholdskontrollen
-- bruger private.creation_import_after_sha som finalize (samme base, samme kollation). L1a Task 1.
\ir hjaelpere.sql

-- Hele rækkens sha (snapshot.sql's formel) for den aktuelle række med nøglen p_pk; NULL, hvis den ikke findes.
CREATE FUNCTION pg_temp.ik_raekke_sha(p_tabel text, p_pk jsonb) RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE v_rel regclass:=to_regclass(CASE WHEN p_tabel LIKE 'private.%' THEN p_tabel ELSE 'public.'||p_tabel END);
  v_where text; v_j jsonb;
BEGIN
  SELECT string_agg(format('t.%I=($1->>%L)::%s',a.attname,a.attname,format_type(a.atttypid,a.atttypmod)),' AND ')
    INTO v_where
    FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=v_rel AND i.indisprimary;
  IF v_rel IS NULL OR v_where IS NULL THEN RETURN NULL; END IF;
  EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',v_rel,v_where) INTO v_j USING p_pk;
  RETURN CASE WHEN v_j IS NULL THEN NULL ELSE encode(sha256(convert_to(v_j::text,'UTF8')),'hex') END;
END $$;

CREATE TEMP TABLE ik_kontrol(tabel text PRIMARY KEY) ON COMMIT DROP;
INSERT INTO ik_kontrol VALUES ('private.creation_import'),('private.creation_import_batch'),('private.creation_import_write');

-- Diffen (kun snapshots).
CREATE TEMP TABLE ik_diff ON COMMIT DROP AS
SELECT coalesce(e.tabel,f.tabel) AS tabel, coalesce(e.pk,f.pk) AS pk,
       CASE WHEN f.tabel IS NULL THEN 'NY' WHEN e.tabel IS NULL THEN 'SLETTET' ELSE 'ÆNDRET' END AS effekt,
       e.sha AS efter_sha, f.kolonner AS foer_kolonner, e.kolonner AS efter_kolonner
  FROM (SELECT tabel,pk,sha,kolonner FROM import_kontrol.snapshot WHERE navn=:'foer') f
  FULL JOIN (SELECT tabel,pk,sha,kolonner FROM import_kontrol.snapshot WHERE navn=:'efter') e ON e.tabel=f.tabel AND e.pk=f.pk
 WHERE f.tabel IS NULL OR e.tabel IS NULL OR f.sha<>e.sha;
CREATE TEMP TABLE ik_kontroldiff ON COMMIT DROP AS SELECT d.* FROM ik_diff d WHERE d.tabel IN (SELECT tabel FROM ik_kontrol);
DELETE FROM ik_diff d WHERE d.tabel IN (SELECT tabel FROM ik_kontrol);

-- Listen i vinduet, nettoeffekt pr. (tabel, pk): ik_liste (reglen står i nettoeffekt.sql, delt med indholdshash.sql).
\ir nettoeffekt.sql

CREATE TEMP TABLE ik_fund(kode text, tabel text, pk jsonb, detalje text) ON COMMIT DROP;
-- Diffnøgle uden samme nettoeffekt på listen.
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN', d.tabel, d.pk,
       format('diff=%s liste=%s', d.effekt, coalesce(l.netto||CASE WHEN l.audit THEN '/audit' ELSE '' END,'∅'))
  FROM ik_diff d LEFT JOIN ik_liste l ON l.tabel=d.tabel AND l.pk=d.pk
 WHERE l.tabel IS NULL OR (NOT l.audit AND l.netto<>d.effekt);
-- Nettoeffekt NY/SLETTET på listen uden diffnøgle, og nettoeffekt »ingen« uden for klassen midlertidig i én batch
-- (planens designvalg 2, Ruling 23: rækker, der kun står på listen, er kun lovlige for midlertidig, indsat og slettet
-- i samme batch).
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN', l.tabel, l.pk,
       format('liste=%s%s diff=∅ listerække=%s', l.netto,
              CASE WHEN l.netto<>'ingen' THEN ''
                   WHEN NOT l.kun_midlertidig THEN ' uden for klassen midlertidig'
                   ELSE ' på tværs af batches' END,
              l.sidste_id)
  FROM ik_liste l LEFT JOIN ik_diff d ON d.tabel=l.tabel AND d.pk=l.pk
 WHERE d.tabel IS NULL
   AND (l.netto IN ('NY','SLETTET') OR (l.netto='ingen' AND NOT (l.kun_midlertidig AND l.en_batch)));
-- Indhold (alle klasser, også audit): den aktuelle række mod after_sha256 på nøglens seneste listerække i vinduet, og
-- den aktuelle række mod efter-snapshottet.
CREATE TEMP TABLE ik_indhold ON COMMIT DROP AS
SELECT d.tabel, d.pk, d.efter_sha, l.after_sha, l.sidste_id,
       private.creation_import_after_sha(d.tabel,d.pk) AS aktuel_after_sha,
       pg_temp.ik_raekke_sha(d.tabel,d.pk) AS aktuel_sha
  FROM ik_diff d JOIN ik_liste l ON l.tabel=d.tabel AND l.pk=d.pk
 WHERE d.effekt IN ('NY','ÆNDRET') AND (l.audit OR l.netto=d.effekt);
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_SHA_MANGLER', i.tabel, i.pk, format('listerække=%s', i.sidste_id)
  FROM ik_indhold i WHERE i.after_sha IS NULL;
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER', i.tabel, i.pk,
       format('listerække=%s after_sha256=%s aktuel=%s', i.sidste_id, left(i.after_sha,12), coalesce(left(i.aktuel_after_sha,12),'∅'))
  FROM ik_indhold i WHERE i.after_sha IS NOT NULL AND i.after_sha IS DISTINCT FROM i.aktuel_after_sha;
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT', i.tabel, i.pk, 'rækken er ændret efter snapshot ' || :'efter'
  FROM ik_indhold i WHERE i.aktuel_sha IS DISTINCT FROM i.efter_sha;

-- Kolonnediffen (L1a Task 4): for hver ÆNDRET-diffnøgle på listen skal de ændrede kolonner (snapshottenes
-- kolonnebillede) være ⊆ foreningen af listens kolonner for nøglen i vinduet. En INSERT eller DELETE på nøglen i vinduet
-- (DELETE … INSERT, eller audit oprettet i vinduet) dækker hele rækken. Cache-kolonner er ikke undtaget: en fremmed
-- ændring af visning_* på en logget række er netop det, after_sha256 ikke ser. En nøgle uden listerække er allerede
-- IKKE_PAA_LISTEN og prøves ikke her. Mangler kolonnebilledet i et af snapshottene (taget med en ældre snapshot.sql), er
-- det også et fund.
CREATE TEMP TABLE ik_listekolonner ON COMMIT DROP AS
SELECT w.tabel, w.pk, bool_or(w.op<>'UPDATE') AS hele_raekken,
       coalesce(array_agg(DISTINCT k.kolonne) FILTER (WHERE k.kolonne IS NOT NULL),'{}') AS kolonner
  FROM private.creation_import_write w LEFT JOIN LATERAL unnest(w.kolonner) k(kolonne) ON true
 WHERE w.id>:g_foer AND w.id<=:g_efter AND w.import_id=:'import_id'::uuid
 GROUP BY w.tabel, w.pk;
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN', d.tabel, d.pk,
       CASE WHEN d.foer_kolonner IS NULL OR d.efter_kolonner IS NULL
              THEN 'kolonnebilledet mangler i snapshot '||CASE WHEN d.foer_kolonner IS NULL THEN :'foer' ELSE :'efter' END
                   ||' (tag begge snapshots med denne snapshot.sql)'
            ELSE format('kolonner {%s} ikke på listen {%s}',
                        (SELECT string_agg(n, ',' ORDER BY n COLLATE "C") FROM unnest(x.aendret) n WHERE n<>ALL(lk.kolonner)),
                        (SELECT string_agg(n, ',' ORDER BY n COLLATE "C") FROM unnest(lk.kolonner) n)) END
  FROM ik_diff d
  JOIN ik_listekolonner lk ON lk.tabel=d.tabel AND lk.pk=d.pk
  LEFT JOIN LATERAL (SELECT array_agg(n.k) AS aendret
                       FROM jsonb_object_keys(coalesce(d.foer_kolonner,'{}')||coalesce(d.efter_kolonner,'{}')) n(k)
                      WHERE d.foer_kolonner->n.k IS DISTINCT FROM d.efter_kolonner->n.k) x ON true
 WHERE d.effekt='ÆNDRET' AND NOT lk.hele_raekken
   AND (d.foer_kolonner IS NULL OR d.efter_kolonner IS NULL OR NOT (coalesce(x.aendret,'{}') <@ lk.kolonner));

-- Kontroltabellerne må kun være vokset med importens egne rækker:
--   creation_import_write: ingen eksisterende række ændret eller slettet; hver ny række er importens og ligger i vinduet,
--     og vinduet rummer ikke andre rækker end de nye (ingen fremmed import, intet sent committet id);
--   creation_import_batch: ingen eksisterende række ændret; nye koblinger er importens;
--   creation_import: kun importens egen række må være ny eller ændret, og ændret kun som red_finalize_import_batch gør
--     det (trin 6: status forberedt → delvist skrevet og updated_at; Codex MELLEM1). Hvilke kolonner der ændrede sig,
--     læses af snapshottenes kolonnebillede (import_kontrol.snapshot_kontrolraekke); mangler det, er det et fund.
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KONTROLTABEL', k.tabel, k.pk, format('eksisterende række %s', lower(k.effekt))
  FROM ik_kontroldiff k
 WHERE k.effekt<>'NY' AND NOT (k.tabel='private.creation_import' AND k.pk->>'id'=:'import_id' AND k.effekt='ÆNDRET');
-- Kolonnebillederne (tom, hvis snapshottene er taget med en ældre snapshot.sql uden tabellen: så er det et fund).
CREATE TEMP TABLE ik_kontrolbillede(navn text, tabel text, pk jsonb, raekke jsonb) ON COMMIT DROP;
SELECT to_regclass('import_kontrol.snapshot_kontrolraekke') IS NOT NULL AS ik_kontrolbillede_findes \gset
\if :ik_kontrolbillede_findes
  INSERT INTO ik_kontrolbillede
  SELECT navn, tabel, pk, raekke FROM import_kontrol.snapshot_kontrolraekke WHERE navn IN (:'foer', :'efter');
\endif
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KONTROLTABEL', k.tabel, k.pk,
       CASE WHEN f.raekke IS NULL OR e.raekke IS NULL
              THEN 'importens række er ændret, men kolonnebilledet mangler i snapshot '||
                   CASE WHEN f.raekke IS NULL THEN :'foer' ELSE :'efter' END||' (tag begge snapshots med denne snapshot.sql)'
            ELSE format('importens række: ændrede kolonner {%s}, status %s → %s; kun status forberedt → delvist skrevet og updated_at er lovlige',
                        d.kol, f.raekke->>'status', e.raekke->>'status') END
  FROM ik_kontroldiff k
  LEFT JOIN ik_kontrolbillede f ON f.navn=:'foer' AND f.tabel=k.tabel AND f.pk=k.pk
  LEFT JOIN ik_kontrolbillede e ON e.navn=:'efter' AND e.tabel=k.tabel AND e.pk=k.pk
  LEFT JOIN LATERAL (SELECT string_agg(n, ',' ORDER BY n COLLATE "C") AS kol,
                            coalesce(bool_and(n IN ('status','updated_at')),true) AS kun_lovlige
                       FROM jsonb_object_keys(f.raekke||e.raekke) n
                      WHERE f.raekke->n IS DISTINCT FROM e.raekke->n) d ON true
 WHERE k.tabel='private.creation_import' AND k.pk->>'id'=:'import_id' AND k.effekt='ÆNDRET'
   AND (f.raekke IS NULL OR e.raekke IS NULL OR NOT d.kun_lovlige
        OR f.raekke->>'status' IS DISTINCT FROM 'forberedt' OR e.raekke->>'status' IS DISTINCT FROM 'delvist skrevet');
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KONTROLTABEL', k.tabel, k.pk,
       CASE WHEN w.id IS NULL THEN 'ny listerække findes ikke længere'
            WHEN w.import_id::text<>:'import_id' THEN 'ny listerække fra en anden import ('||w.import_id||')'
            ELSE format('ny listerække uden for vinduet (%s, %s]', :g_foer, :g_efter) END
  FROM ik_kontroldiff k LEFT JOIN private.creation_import_write w ON w.id=(k.pk->>'id')::bigint
 WHERE k.tabel='private.creation_import_write' AND k.effekt='NY'
   AND (w.id IS NULL OR w.import_id::text<>:'import_id' OR w.id<=:g_foer OR w.id>:g_efter);
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KONTROLTABEL', 'private.creation_import_write', jsonb_build_object('id',w.id),
       'listerække i vinduet mangler i snapshot '||:'efter'||' eller tilhører en anden import ('||w.import_id||')'
  FROM private.creation_import_write w
 WHERE w.id>:g_foer AND w.id<=:g_efter
   AND (w.import_id::text<>:'import_id'
        OR NOT EXISTS (SELECT 1 FROM ik_kontroldiff k WHERE k.tabel='private.creation_import_write' AND k.effekt='NY'
                                                        AND (k.pk->>'id')::bigint=w.id));
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KONTROLTABEL', k.tabel, k.pk,
       CASE WHEN c.batch_id IS NULL THEN 'ny kobling findes ikke længere' ELSE 'ny kobling til en anden import ('||c.import_id||')' END
  FROM ik_kontroldiff k LEFT JOIN private.creation_import_batch c ON c.batch_id::text=k.pk->>'batch_id'
 WHERE k.tabel='private.creation_import_batch' AND k.effekt='NY' AND (c.batch_id IS NULL OR c.import_id::text<>:'import_id');
INSERT INTO ik_fund
SELECT 'IMPORT_SAMMENLIGNING_KONTROLTABEL', k.tabel, k.pk, 'ny import'
  FROM ik_kontroldiff k
 WHERE k.tabel='private.creation_import' AND k.effekt='NY' AND k.pk->>'id'<>:'import_id';

-- Udskrift: diffrækkerne, en opsummering og fundene.
\pset tuples_only on
\pset format unaligned
SELECT d.effekt||' '||d.tabel||' '||d.pk::text FROM ik_diff d ORDER BY d.tabel, d.pk::text, d.effekt;
\pset tuples_only off
\pset format aligned
SELECT (SELECT count(*) FROM ik_diff) AS n_diff,
       (SELECT count(*) FROM ik_diff WHERE effekt='NY') AS n_ny,
       (SELECT count(*) FROM ik_diff WHERE effekt='ÆNDRET') AS n_aendret,
       (SELECT count(*) FROM ik_diff WHERE effekt='SLETTET') AS n_slettet,
       (SELECT coalesce(sum(n),0) FROM ik_liste) AS n_listeraekker,
       (SELECT count(*) FROM ik_liste) AS n_listenoegler,
       (SELECT count(*) FROM ik_liste WHERE netto='ingen') AS n_ingen,
       (SELECT count(*) FROM ik_kontroldiff) AS n_kontrol,
       (SELECT count(*) FROM import_kontrol.snapshot WHERE navn=:'foer') AS n_snap_foer,
       (SELECT count(DISTINCT tabel) FROM import_kontrol.snapshot WHERE navn=:'foer') AS n_rel_foer,
       (SELECT count(*) FROM import_kontrol.snapshot WHERE navn=:'efter') AS n_snap_efter,
       (SELECT count(DISTINCT tabel) FROM import_kontrol.snapshot WHERE navn=:'efter') AS n_rel_efter,
       (SELECT count(*) FROM ik_fund) AS n_fund,
       (SELECT count(*)>0 FROM ik_fund) AS har_fund,
       (SELECT coalesce(string_agg(f.kode||': '||f.tabel||' '||f.pk::text||' ('||f.detalje||')',E'\n'
                                   ORDER BY f.kode, f.tabel, f.pk::text),'') FROM ik_fund f) AS fund_tekst \gset
\echo 'IMPORT_SAMMENLIGNING_OMFANG: snapshot foer: ':n_snap_foer 'rækker i ':n_rel_foer 'ikke-tomme relationer; snapshot efter: ':n_snap_efter 'rækker i ':n_rel_efter 'ikke-tomme relationer'
\echo 'IMPORT_SAMMENLIGNING: vindue=(':g_foer',':g_efter'] diffnoegler=':n_diff '(NY=':n_ny 'ÆNDRET=':n_aendret 'SLETTET=':n_slettet') listeraekker=':n_listeraekker 'listenoegler=':n_listenoegler '(ingen=':n_ingen') kontroltabelraekker=':n_kontrol 'fund=':n_fund
\if :har_fund
  \echo :fund_tekst
  \echo 'IMPORT_SAMMENLIGNING_FEJL: ':n_fund 'fund'
  SELECT 1/0 AS sammenligning_fejlede;
\endif
ROLLBACK;
\echo 'IMPORT_SAMMENLIGNING_OK: foer=':foer 'efter=':efter 'import=':import_id
