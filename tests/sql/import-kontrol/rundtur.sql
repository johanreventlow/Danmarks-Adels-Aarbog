-- tests/sql/import-kontrol/rundtur.sql — den syntetiske rundtur for en import (7b L1b Task 18; plan B50, B50a, B51, K13).
-- Køres af tests/sql/test-import-rundtur.sh (én psql-session, fordi fixturens og writernes hjælpere er pg_temp-funktioner), mod en
-- frisk base, der kun har schema.sql og db-rls.sql. KUN på testbaser, aldrig i prod.
-- Variabler: -v ir=<mappen med denne fil> -v fx=<mappen med de forberedte fixtures (rygrad-fixture.sql uden ON COMMIT DROP og
-- fortryd-alt.sql med absolutte stier; test-import-rundtur.sh bygger dem)>.
--
-- Trin (hvert trin er ét eller flere COMMIT, så tilstandene kan sammenlignes mellem transaktioner):
--   S0 før       fixturen er indlæst; snapshot + tilstand.
--   S1 skrevet   pg_temp.ak_alt: S3-skelet, S5-personer, ægtefælle, familie, accept, vielse og fakta; snapshot, tilstand, TOTAL.
--   S2 aktiveret ak_overgang activate; S3 skjult: ak_overgang hide.
--   S4 fortrudt  fo_fortryd; snapshot + tilstand.
--   S5 genåbnet  red_genaabn_import, NY godkendelse for kørsel 2 (rygrad_godkend), hele S8 igen (vi_alt_igen); snapshot, tilstand,
--                TOTAL (nye person-id'er).
--   S6 fortrudt  fo_fortryd igen (den anden fortrydelse); snapshot + tilstand.
-- Hvert krav er sin egen kontrol, der skriver »RUNDTUR_OK <navn>« eller »RUNDTUR_FEJL <navn> (<detalje>)« (RAISE NOTICE) og tæller i
-- pg_temp.rt_resultat; til sidst fejler sessionen, hvis en kontrol er rød. Snapshots, tilstande og TOTAL står bagefter i basen
-- (import_kontrol.snapshot/tilstand), så skelet.sql, audit.sql og uberoert.sql kan køres på dem, og modbeviserne (en bevidst
-- ændring, der skal vende sammenligningen) kan køres af shell-scriptet. Hashene udskrives som »RUNDTUR_HASH <navn> <sha>«.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?ir}
\else
  \echo 'RUNDTUR_VARIABEL_MANGLER: angiv -v ir=<mappe>'
  SELECT 1/0 AS ir_mangler;
\endif
\if :{?fx}
\else
  \echo 'RUNDTUR_VARIABEL_MANGLER: angiv -v fx=<mappe>'
  SELECT 1/0 AS fx_mangler;
\endif

BEGIN;
\ir :fx/fortryd-alt.sql
COMMIT;
SET client_min_messages = notice;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',false) IS NOT NULL AS uid \gset

CREATE TEMP TABLE rt_resultat(nr serial, navn text, ok boolean, detalje text);
CREATE FUNCTION pg_temp.rt_tjek(p_navn text, p_ok boolean, p_detalje text DEFAULT '') RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO pg_temp.rt_resultat(navn,ok,detalje) VALUES (p_navn,coalesce(p_ok,false),p_detalje);
  IF coalesce(p_ok,false) THEN RAISE NOTICE 'RUNDTUR_OK %',p_navn;
  ELSE RAISE NOTICE 'RUNDTUR_FEJL % (%)',p_navn,p_detalje; END IF;
END $$;

-- ===== S0: før =====
\set navn S0
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s0 :tilstand
\echo RUNDTUR_HASH tilstand_S0 :t_s0

-- ===== S1: skrevet (hele S8 gennem de rigtige writere, committet) =====
BEGIN;
SELECT pg_temp.ak_alt(1)::text AS s_json \gset
SELECT (:'s_json'::jsonb)->>'import' AS imp, (:'s_json'::jsonb)->'personer' AS personer1, (:'s_json'::jsonb)->>'familie' AS familie1 \gset
COMMIT;
\echo import :imp
\set navn S1
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s1 :tilstand
\echo RUNDTUR_HASH tilstand_S1 :t_s1
\set import_id :imp
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_s1 :total
\echo RUNDTUR_HASH total_S1 :tot_s1
\set klasse ''

-- ===== S2: aktiveret, S3: skjult =====
BEGIN;
SELECT pg_temp.ak_overgang(:'imp'::uuid,'activate','rt-a') IS NOT NULL AS aktiveret \gset
COMMIT;
\set navn S2
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s2 :tilstand
\echo RUNDTUR_HASH tilstand_S2 :t_s2
BEGIN;
SELECT pg_temp.ak_overgang(:'imp'::uuid,'hide','rt-h') IS NOT NULL AS skjult \gset
COMMIT;
\set navn S3
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s3 :tilstand
\echo RUNDTUR_HASH tilstand_S3 :t_s3

-- ===== S4: fortrudt =====
BEGIN;
SELECT pg_temp.fo_fortryd(:'imp'::uuid,'rt-f1') IS NOT NULL AS fortrudt1 \gset
COMMIT;
\set navn S4
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s4 :tilstand
\echo RUNDTUR_HASH tilstand_S4 :t_s4

-- ===== S5: genåbnet og genkørt (en NY godkendelse for kørsel 2) =====
BEGIN;
SELECT public.red_genaabn_import(:'imp'::uuid) IS NOT NULL AS genaabnet \gset
SELECT pg_temp.rygrad_godkend(:'imp'::uuid,'rt-g2',(:'s_json'::jsonb)->'payload') IS NOT NULL AS godkendt2 \gset
SELECT pg_temp.vi_alt_igen(:'s_json'::jsonb,'rt-2')::text AS s2_json \gset
-- som ak_alt: fixturen har ikke dækningsgrundlaget til red_import_skrevet (egen test); statusgenvejen er den samme som i
-- test-import-fortryd.sql (s8_genkoersel_efter_genaabn).
UPDATE private.creation_import SET status='skrevet' WHERE id=:'imp'::uuid;
COMMIT;
SELECT (:'s2_json'::jsonb)->'personer' AS personer2, (:'s2_json'::jsonb)->>'familie' AS familie2 \gset
\set navn S5
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s5 :tilstand
\echo RUNDTUR_HASH tilstand_S5 :t_s5
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_s5 :total
\echo RUNDTUR_HASH total_S5 :tot_s5
\set klasse ''

-- ===== Modbevis for TOTAL (S5): en bevidst ændring i en nøgle skal vende hashen, og en tilbageføring skal stille den tilbage =====
-- (a) promotionens evidens (promotion_kind står i den stabile linje), (b) et påstandsindhold (indgår i fakta- og påstandsnøglen).
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.interpretation_promotion SET evidence=evidence||jsonb_build_object('promotion_kind','sabotage')
 WHERE id=(SELECT p.id FROM private.interpretation_promotion p WHERE p.evidence->>'promotion_kind'='validated_rule'
             ORDER BY p.id::text LIMIT 1);
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_evid :total
\set klasse ''
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.interpretation_promotion SET evidence=evidence||jsonb_build_object('promotion_kind','validated_rule')
 WHERE evidence->>'promotion_kind'='sabotage';
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_evid_tilbage :total
\set klasse ''
SELECT pg_temp.rt_tjek('promotionsevidens_aendring_aendrer_total',:'tot_evid'<>:'tot_s5','evidens ændret men TOTAL uændret '||:'tot_s5');
SELECT pg_temp.rt_tjek('promotionsevidens_tilbagefoersel_stiller_total_tilbage',:'tot_evid_tilbage'=:'tot_s5',
  'efter tilbageføring '||:'tot_evid_tilbage'||' mod '||:'tot_s5');
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE public.assertion SET vaerdi_tekst=vaerdi_tekst||' (sabotage)'
 WHERE id=(SELECT min(a.id) FROM public.assertion a WHERE a.vaerdi_tekst IS NOT NULL AND a.target_type='fact'
            AND a.id IN (SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w WHERE w.import_id=:'imp'::uuid
                          AND w.tabel='assertion' AND w.op='INSERT'));
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_vaerdi :total
\set klasse ''
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE public.assertion SET vaerdi_tekst=replace(vaerdi_tekst,' (sabotage)','') WHERE vaerdi_tekst LIKE '% (sabotage)';
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_vaerdi_tilbage :total
\set klasse ''
SELECT pg_temp.rt_tjek('indholdsnoegle_aendring_aendrer_total',:'tot_vaerdi'<>:'tot_s5' AND :'tot_evid'<>:'tot_s5'
  AND :'tot_vaerdi_tilbage'=:'tot_s5','påstandsværdi: '||:'tot_vaerdi'||', tilbage: '||:'tot_vaerdi_tilbage'||', S5: '||:'tot_s5');

-- ===== S6: fortrudt igen (den anden fortrydelse) =====
BEGIN;
SELECT pg_temp.fo_fortryd(:'imp'::uuid,'rt-f2') IS NOT NULL AS fortrudt2 \gset
COMMIT;
\set navn S6
\ir :ir/snapshot.sql
\ir :ir/tilstand.sql
\set t_s6 :tilstand
\echo RUNDTUR_HASH tilstand_S6 :t_s6

-- ===== Kontrollerne =====
SELECT pg_temp.rt_tjek('tilstand_s0_lig_s4',:'t_s0'=:'t_s4','S0 '||:'t_s0'||' mod S4 '||:'t_s4');
SELECT pg_temp.rt_tjek('tilstand_s0_lig_s6',:'t_s0'=:'t_s6','S0 '||:'t_s0'||' mod S6 '||:'t_s6');
SELECT pg_temp.rt_tjek('tilstand_aendrer_sig_ved_skrivning',:'t_s1'<>:'t_s0' AND :'t_s5'<>:'t_s0' AND :'t_s2'<>:'t_s1' AND :'t_s3'<>:'t_s2',
  'S1 '||:'t_s1'||' S2 '||:'t_s2'||' S3 '||:'t_s3');
SELECT pg_temp.rt_tjek('total_s1_lig_s5_med_nye_personid',:'tot_s1'=:'tot_s5','S1 '||:'tot_s1'||' mod S5 '||:'tot_s5');
SELECT pg_temp.rt_tjek('nye_personid_i_s5',
  (SELECT count(*) FROM jsonb_each_text(:'personer2'::jsonb))>=4
  AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(:'personer1'::jsonb) a JOIN jsonb_each_text(:'personer2'::jsonb) b ON a.value=b.value)
  AND :'familie1'<>:'familie2','person-id''erne i S5 skal være andre end i S1');
SELECT pg_temp.rt_tjek('anden_fortrydelse_virker',
  (SELECT status FROM private.creation_import WHERE id=:'imp'::uuid)='fortrudt'
  AND (SELECT count(*) FROM private.creation_import_fortrydelse WHERE import_id=:'imp'::uuid)=2
  AND (SELECT koersel FROM private.creation_import WHERE id=:'imp'::uuid)=2
  AND NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id IN (SELECT value::bigint FROM jsonb_each_text(:'personer2'::jsonb))),
  'status/antal fortrydelser/personer efter den anden fortrydelse');
SELECT pg_temp.rt_tjek('genaabning_gav_ny_koersel_og_godkendelse',
  (SELECT count(*) FROM private.creation_import_godkendelse WHERE import_id=:'imp'::uuid)=2
  AND (SELECT count(DISTINCT koersel) FROM private.creation_import_godkendelse WHERE import_id=:'imp'::uuid)=2,
  'en godkendelse pr. kørsel');

-- ===== Mutation af tilstanden (S6): en bevidst ændring af én fremmed række skal vende tilstanden, og tilbageføring stille den tilbage =====
SELECT id AS mut_id, coalesce(koen,'<null>') AS mut_koen FROM public.person WHERE id=(SELECT min(id) FROM public.person WHERE id<0) \gset
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE public.person SET koen=CASE WHEN koen='mand' THEN 'kvinde' ELSE 'mand' END WHERE id=:mut_id;
COMMIT;
\set navn S6m
\ir :ir/tilstand.sql
\set t_s6m :tilstand
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE public.person SET koen=NULLIF(:'mut_koen','<null>') WHERE id=:mut_id;
COMMIT;
\set navn S6t
\ir :ir/tilstand.sql
\set t_s6t :tilstand
SELECT pg_temp.rt_tjek('tilstand_aendring_aendrer_tilstand',:'t_s6m'<>:'t_s0' AND :'t_s6m'<>:'t_s6','mutationen ændrede ikke tilstanden');
SELECT pg_temp.rt_tjek('tilstand_tilbagefoersel_stiller_tilstand_tilbage',:'t_s6t'=:'t_s0','efter tilbageføring '||:'t_s6t'||' mod S0 '||:'t_s0');

-- ===== Resultat =====
SELECT count(*) FILTER (WHERE NOT ok) AS rt_roede, count(*) AS rt_ialt FROM pg_temp.rt_resultat \gset
\echo RUNDTUR_SLUT kontroller=:rt_ialt roede=:rt_roede
SELECT CASE WHEN :rt_roede>0 THEN 1/0 ELSE 1 END AS rundtur_groen;
