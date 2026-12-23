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
-- Kontrolnavnene står i listen i test-import-rundtur.sh, som kræver, at præcis de kører (RUNDTUR_SLUT kontroller=<antal>).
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
\ir :ir/tillaeg-hjaelpere.sql
BEGIN;
SELECT pg_temp.ak_alt(1)::text AS s_json \gset
-- import-l1b-rester (d): et tillæg i kørsel 1 (dødskort for en ubunden ægtefælle-persona), så skelet.sql har set det.
-- Kæden kører tillægget FØR red_import_skrevet, mens importen er åben. Fixturen ak_alt sætter derimod status skrevet direkte (den har ikke
-- dækningsgrundlaget til red_import_skrevet), så testen sætter statussen tilbage til delvist skrevet omkring tillægget og derefter frem igen:
-- samme tilstand som kæden har ved tillægget, ikke en anden vej gennem writeren.
UPDATE private.creation_import SET status='delvist skrevet' WHERE id=(:'s_json'::jsonb->>'import')::uuid;
SELECT pg_temp.tx_tillaeg(:'s_json'::jsonb,'rt-t1',1,jsonb_build_array(jsonb_build_object('art','doedsgrundlag',
  'noegle',(:'s_json'::jsonb)#>>'{records,fm-v#1,persona_key}','vaerdi',jsonb_build_object('valg','afdoed','grundlag_sha256',pg_temp.rygrad_sha('rt-kort'))))) IS NOT NULL AS tillaeg1 \gset
UPDATE private.creation_import SET status='skrevet' WHERE id=(:'s_json'::jsonb->>'import')::uuid;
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
-- Og et i kørsel 2 (nyt=1 i skelet.sql: nye skeletrækker er tilladt, når skrivelisten har en INSERT i vinduet).
SELECT pg_temp.tx_tillaeg(:'s_json'::jsonb,'rt-t2',2,jsonb_build_array(jsonb_build_object('art','doedsgrundlag',
  'noegle',(:'s_json'::jsonb)#>>'{records,fm-v#1,persona_key}','vaerdi',jsonb_build_object('valg','afdoed','grundlag_sha256',pg_temp.rygrad_sha('rt-kort'))))) IS NOT NULL AS tillaeg2 \gset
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

-- Fix-runde 1 (F4): mutationer af nøglerne selv. (a) referencenøglen family_id i promotionens evidens peges på en anden familie
-- (referencen oversættes til familiens stabile nøgle, så TOTAL skal vende); (b) en evidensnøgle uden regel er et fund
-- (INDHOLDSHASH_JSON_NOEGLE_UKENDT: fail-closed, kontrolleret på selve nøgleregelfunktionen, fordi et fund ellers standser
-- indholdshash.sql uden TOTAL); (c) en persona-nøgle ændres for en importeret ægtefælle uden eksterne id'er: ændringen ses kun
-- gennem den beregnede komponent =person_persona (ægtefællens nøgle), hvorfra de rækker, der refererer ægtefællen, får en anden
-- linje. Alle tilbageføres, og TOTAL skal stå som S5.
-- Fixturen har kun én familie, så family_id peges på en tom kopi af den (id -990001, kun i den levende tabel, ikke på listen).
SELECT p.id AS mf_id, p.evidence AS mf_evidence, (p.evidence->>'family_id')::bigint AS mf_familie
  FROM private.interpretation_promotion p WHERE p.evidence ? 'family_id' ORDER BY p.id::text LIMIT 1 \gset
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO public.family SELECT (jsonb_populate_record(NULL::public.family, to_jsonb(f)||jsonb_build_object('id',-990001))).*
  FROM public.family f WHERE f.id=:mf_familie;
UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,'{family_id}',to_jsonb(-990001::bigint)) WHERE id=:'mf_id'::uuid;
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_fam :total
\set klasse ''
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.interpretation_promotion SET evidence=:'mf_evidence'::jsonb WHERE id=:'mf_id'::uuid;
DELETE FROM public.family WHERE id=-990001;
COMMIT;
-- supersedes_promotion_id (reference → promotion): den anden strukturelle promotion afløser den første.
SELECT p.id AS ms_id, p.evidence AS ms_evidence FROM private.interpretation_promotion p
 WHERE p.evidence ? 'family_id' AND p.id<>:'mf_id'::uuid ORDER BY p.id::text LIMIT 1 \gset
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.interpretation_promotion SET evidence=jsonb_set(evidence,'{supersedes_promotion_id}',to_jsonb(:'mf_id'::text))
 WHERE id=:'ms_id'::uuid;
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_supersedes :total
\set klasse ''
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.interpretation_promotion SET evidence=:'ms_evidence'::jsonb WHERE id=:'ms_id'::uuid;
COMMIT;
SELECT i.source_persona_id AS mp_id, sp.persona_key AS mp_key
  FROM private.source_persona_identity i JOIN private.source_persona sp ON sp.id=i.source_persona_id
 WHERE i.decision_status='accepted'
   AND NOT EXISTS (SELECT 1 FROM public.person_external_id e WHERE e.person_id=i.canonical_person_id)
   AND i.canonical_person_id IN (SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
                                  WHERE w.import_id=:'imp'::uuid AND w.tabel='person' AND w.op='INSERT')
 ORDER BY sp.persona_key COLLATE "C" LIMIT 1 \gset
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.source_persona SET persona_key=persona_key||'-sabotage' WHERE id=:'mp_id'::uuid;
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_persona :total
\set klasse ''
BEGIN;
SET LOCAL session_replication_role = replica;
UPDATE private.source_persona SET persona_key=:'mp_key' WHERE id=:'mp_id'::uuid;
COMMIT;
\set klasse slettes
\ir :ir/indholdshash.sql
\set tot_noegle_tilbage :total
\set klasse ''
BEGIN;
\ir :ir/hjaelpere.sql
CREATE FUNCTION pg_temp.rt_ukendt_probe(p_ev jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_ren text:='ingen fejl'; v_uk text:='ingen fejl';
BEGIN
  BEGIN PERFORM import_kontrol.json_kolonne_idfri('private.interpretation_promotion','evidence',p_ev);
  EXCEPTION WHEN OTHERS THEN v_ren:=SQLERRM; END;
  BEGIN PERFORM import_kontrol.json_kolonne_idfri('private.interpretation_promotion','evidence',p_ev||jsonb_build_object('ukendt_noegle_x',1));
  EXCEPTION WHEN OTHERS THEN v_uk:=SQLERRM; END;
  RETURN v_ren||' / '||v_uk;
END $$;
SELECT pg_temp.rt_ukendt_probe('{"promotion_kind":"validated_rule"}'::jsonb) AS rt_ukendt \gset
ROLLBACK;
SELECT pg_temp.rt_tjek('promotionsevidens_familiereference_aendrer_total',:'tot_fam'<>:'tot_s5','family_id flyttet men TOTAL uændret '||:'tot_fam');
SELECT pg_temp.rt_tjek('promotionsevidens_promotionsreference_aendrer_total',:'tot_supersedes'<>:'tot_s5' AND :'tot_supersedes'<>:'tot_fam',
  'supersedes_promotion_id sat men TOTAL uændret '||:'tot_supersedes');
SELECT pg_temp.rt_tjek('promotionsevidens_ukendt_noegle_er_fund',:'rt_ukendt'='ingen fejl / INDHOLDSHASH_JSON_NOEGLE_UKENDT',:'rt_ukendt');
SELECT pg_temp.rt_tjek('persona_noegle_aendring_aendrer_total',:'tot_persona'<>:'tot_s5','persona_key ændret men TOTAL uændret '||:'tot_persona');
SELECT pg_temp.rt_tjek('noegle_mutationer_tilbagefoert_stiller_total_tilbage',:'tot_noegle_tilbage'=:'tot_s5',
  'efter tilbageføring '||:'tot_noegle_tilbage'||' mod S5 '||:'tot_s5');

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
