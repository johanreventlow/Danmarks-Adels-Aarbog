-- #600 del 2, delvis (projektejeren 3/12: »Delvis nu«): bløde orddelinger (U+00AD + luft) fjernes i data dér, hvor de
-- almindelige redaktørskrivere kan gøre det uden ny DDL. De 14 tekster med hændelser (review 37 A2-låsen) og
-- slægtsintroen (narrativ 592) er bevidst udenfor og venter på en senere, godkendt vej (#600).
--
-- Ceremonien (ÉN transaktion, som redaktør; hvert kald får sit eget ændringssæt, fordi app.change_set_id ryddes før hvert
-- kald — begin_change_set genbruger ellers transaktionens sæt, og mutate_person_narrative_record afviser et fremmed sæt):
--   1. red_revider_publiceret_person_narrative_record(247, 1, 'III-50', rens(tekst), <tilstand>)   publiceret, 0 hændelser
--   2. red_revider_publiceret_person_narrative_record(571, 1, 'V-80',   rens(tekst), <tilstand>)   publiceret, 0 hændelser
--   3. red_upsert_person_narrative_record(384, 1, 'IV-88', rens(tekst), privat uændret, <tilstand>) kladde
--   4. red_upsert_person_narrative_record(478, 1, 'V-177', rens(tekst), privat uændret, <tilstand>) kladde
--   5. red_ret_ocr_paastand(14764, <som vist>, {vaerdi_tekst: rens(værdi)})  navnet på person 1819 (1939, kilde 3)
--   rens(x) = samme regel som packages/core/src/orddeling.ts (rensOrddeling): U+00AD, vandret luft og højst ét linjeskift
--   efter den, der ikke indleder en tom linje. Wrapperens --maal efterprøver, at SQL-reglen giver præcis samme md5 som
--   rensOrddeling for alle fire tekster. Ingen narrativtekst forlader basen: rapporterne har kun id'er, antal og md5.
--
-- Trin (psql -v trin=…); hvert trins sidste udsagn bærer svaret:
--   maal     MÅL     forhåndsvagt; slutter med RAISE EXCEPTION 'MÅL OK: {…}' (intet skrives).
--   anonfoer ANON-FØR som anon uden uid, før SKRIV: gæstelæsningerne virker og viser i dag den bløde bindestreg.
--   proeve   PRØVE   MÅL's vagter + ceremonien + kontrol + fortryd af det hele + kontrol af at alt er som før; slutter
--                    med RAISE EXCEPTION 'PRØVE OK: {…}', så alt rulles tilbage.
--   skriv    SKRIV   samme FÆLLES + CEREMONI som PRØVE (uden fortryd), gemmer rapporten i en sessions-GUC, laver
--                    COMMIT og slutter med SELECT af rapporten (efter COMMIT).
--   anon     ANON-TJEK efter SKRIV: samme læsninger, nu uden blød bindestreg.
--   Under psql afslutter MÅL, ANON-FØR, PRØVE og ANON derfor med kode 3 og »… OK:«; det er forventet. Kun SKRIV giver 0.
--
-- Aktøren slås op i SQL (den eneste profil med rolle = 'redaktion'; ellers O600_AKTOER_FEJL), så dens uuid aldrig står
-- i teksten, i en kommando eller i et svar.
-- Kørsel: tools/600d2-2026-12-03/600d2.zsh i projektejerens shell (rækkefølgen står i wrapperens hoved).
-- Fortryd (efter SKRIV, som redaktør, præcis som PRØVE-HALE øver det): navnet med red_fortryd_change_set(<sæt nr 5>);
-- teksterne med red_fortryd_person_narrative_publication_event(<hændelse>, <aktuel state_sha256>) i omvendt rækkefølge
-- (ingen hændelser på dem, så A2's fortrydelsesregel spærrer ikke). Sæt- og hændelses-id'er står i SKRIV-rapporten.
-- Fejlkoder: O600_AKTOER_FEJL, O600_MAAL_FEJL, O600_CEREMONI_FEJL, O600_KONTROL_FEJL, O600_ANON_FEJL.
\set ON_ERROR_STOP on
\if :{?trin}
\else
  \echo 'O600_FEJL: angiv -v trin=maal|proeve|skriv|anon'
  SELECT 1/0 AS mangler_trin;
\endif
SELECT :'trin' IN ('maal','proeve','skriv','anonfoer','anon') AS o_kendt,
       :'trin' IN ('maal','proeve','skriv') AS o_faelles,
       :'trin' = 'maal' AS o_maal,
       :'trin' IN ('proeve','skriv') AS o_ceremoni,
       :'trin' = 'proeve' AS o_proeve,
       :'trin' = 'skriv' AS o_skriv,
       :'trin' IN ('anonfoer','anon') AS o_anon \gset
\if :o_kendt
\else
  \echo 'O600_FEJL: ukendt trin; brug maal, proeve, skriv, anonfoer eller anon'
  SELECT 1/0 AS ukendt_trin;
\endif
\if :o_faelles
-- ===== BEGIN-MARKØR FÆLLES (MÅL, PRØVE og SKRIV; ren SQL herfra) =====
BEGIN;
DO $o_aktoer$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.profiles p WHERE p.rolle = 'redaktion';
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'O600_AKTOER_FEJL: % profiler har rollen redaktion (forventet præcis 1)', v_n;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion'), true);
END $o_aktoer$;
SET LOCAL lock_timeout = '5s';

-- rensOrddeling (packages/core/src/orddeling.ts) i SQL. ARE-lookahead som i JS-regexen.
CREATE OR REPLACE FUNCTION pg_temp.o600_rens(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $o_rens$
  SELECT regexp_replace(p, E'­[ \t]*(\r?\n(?![ \t]*\r?\n)[ \t]*)?', '', 'g')
$o_rens$;

-- Målene, fastlåst 3/12 (md5 af tekst før og efter rens; målt i prod med læse-MCP).
CREATE TEMP TABLE o600_maal ON COMMIT DROP AS
SELECT * FROM (VALUES
  (1, 247::bigint, 'III-50', 'published', 'a33a34fcd75e8a6c731af284cfb60419', '615ea507c01f8dd042b46fae3b3fc12c'),
  (2, 571::bigint, 'V-80',   'published', '1c5071436a85a5fa386ae155bf0ef746', '57e04bc20788f5b74bafd6ed160e9dec'),
  (3, 384::bigint, 'IV-88',  'draft',     'e0aa819e60426a415ef75344af1be974', 'e0da28a263de9f55313c9949918191b1'),
  (4, 478::bigint, 'V-177',  'draft',     '044431e8c5602a4c338ee2294e93c68d', '44e3d68ff6bab08f2967b9e781cbce64')
) v(nr, person_id, record_key, status, md5_foer, md5_efter);

-- Forhåndsvagt: alt er som målt, ellers stop før noget skrives.
DO $o_maal$
DECLARE v_r record; v_n int; v_a public.assertion%ROWTYPE; v_valgt bigint; v_src bigint[];
BEGIN
  IF EXISTS (SELECT 1 FROM private.creation_import WHERE status IN ('forberedt','delvist skrevet')) THEN
    RAISE EXCEPTION 'O600_MAAL_FEJL: en 7b-import står åben';
  END IF;
  FOR v_r IN
    SELECT m.*, n.id AS narrative_id, n.tekst, n.subjekt_type, n.subjekt_id, n.source_id, rp.status AS binding_status,
           sr.record_key AS faktisk_key,
           (SELECT count(*) FROM public.haendelse h WHERE h.narrative_id = n.id) AS haendelser
      FROM o600_maal m
      LEFT JOIN public.narrative n ON n.id = m.person_id
      LEFT JOIN private.narrative_record_publication rp ON rp.narrative_id = n.id
      LEFT JOIN private.source_record sr ON sr.id = rp.source_record_id
  LOOP
    IF v_r.narrative_id IS NULL OR v_r.subjekt_type <> 'person' OR v_r.subjekt_id <> v_r.person_id OR v_r.source_id <> 1
       OR v_r.faktisk_key IS DISTINCT FROM v_r.record_key OR v_r.binding_status IS DISTINCT FROM v_r.status THEN
      RAISE EXCEPTION 'O600_MAAL_FEJL: narrativ for person % er ikke som målt (binding %, record %)',
        v_r.person_id, v_r.binding_status, v_r.faktisk_key;
    END IF;
    IF v_r.haendelser <> 0 THEN
      RAISE EXCEPTION 'O600_MAAL_FEJL: narrativ % har % hændelser', v_r.narrative_id, v_r.haendelser;
    END IF;
    IF md5(v_r.tekst) <> v_r.md5_foer OR md5(pg_temp.o600_rens(v_r.tekst)) <> v_r.md5_efter
       OR strpos(pg_temp.o600_rens(v_r.tekst), E'­') > 0 THEN
      RAISE EXCEPTION 'O600_MAAL_FEJL: teksten i narrativ % er ændret siden målingen', v_r.narrative_id;
    END IF;
  END LOOP;
  SELECT count(*) INTO v_n FROM o600_maal;
  IF v_n <> 4 THEN RAISE EXCEPTION 'O600_MAAL_FEJL: % mål', v_n; END IF;

  SELECT * INTO v_a FROM public.assertion WHERE id = 14764;
  SELECT c.valgt_assertion_id INTO v_valgt FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = 12068;
  v_src := ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = 14764 AND ci.source_id IS NOT NULL ORDER BY 1);
  IF v_a.id IS NULL OR v_a.target_type <> 'fact' OR v_a.target_id <> 12068 OR md5(v_a.vaerdi_tekst) <> '4995cf059378be3ab7f7e8c67b9510cd'
     OR pg_temp.o600_rens(v_a.vaerdi_tekst) <> 'Hans Pogwisch' OR v_valgt IS DISTINCT FROM 14764 OR v_src <> ARRAY[3::bigint]
     OR NOT EXISTS (SELECT 1 FROM public.fact f WHERE f.id = 12068 AND f.faktatype = 'navn' AND f.subjekt_type = 'person' AND f.subjekt_id = 1819) THEN
    RAISE EXCEPTION 'O600_MAAL_FEJL: påstand 14764 (navnet på person 1819) er ikke som målt';
  END IF;

  SELECT count(*) INTO v_n FROM public.narrative WHERE strpos(tekst, E'­') > 0;
  IF v_n <> 19 THEN RAISE EXCEPTION 'O600_MAAL_FEJL: % narrativer med blød bindestreg (målt 19)', v_n; END IF;
END $o_maal$;
-- ===== SLUT-MARKØR FÆLLES =====
\endif
\if :o_maal
-- ===== BEGIN-MARKØR MÅL-HALE =====
DO $o_maal_ok$
BEGIN
  RAISE EXCEPTION 'MÅL OK: %', jsonb_build_object('narrativer', 4, 'paastand', 14764, 'narrativer_med_shy', 19);
END $o_maal_ok$;
-- ===== SLUT-MARKØR MÅL-HALE =====
\endif
\if :o_ceremoni
-- ===== BEGIN-MARKØR CEREMONI =====
CREATE TEMP TABLE o600_rapport (nr int PRIMARY KEY, hvad text, change_set_id bigint, event_id uuid) ON COMMIT DROP;

DO $o_ceremoni$
DECLARE v_r record; v_state jsonb; v_res jsonb; v_cs bigint; v_tekst text; v_privat boolean; v_event uuid;
BEGIN
  FOR v_r IN SELECT * FROM o600_maal ORDER BY nr LOOP
    SELECT n.tekst, n.privat INTO v_tekst, v_privat FROM public.narrative n WHERE n.id = v_r.person_id;
    v_state := private.narrative_record_state(v_r.person_id, 1, v_r.record_key, false);
    IF v_state->>'publication_status' IS DISTINCT FROM v_r.status THEN
      RAISE EXCEPTION 'O600_CEREMONI_FEJL: person % har status % (forventet %)',
        v_r.person_id, v_state->>'publication_status', v_r.status;
    END IF;
    PERFORM set_config('app.change_set_id', '', true);
    IF v_r.status = 'published' THEN
      v_res := public.red_revider_publiceret_person_narrative_record(
        v_r.person_id, 1, v_r.record_key, pg_temp.o600_rens(v_tekst), v_state->>'state_sha256');
    ELSE
      v_res := public.red_upsert_person_narrative_record(
        v_r.person_id, 1, v_r.record_key, pg_temp.o600_rens(v_tekst), v_privat, v_state->>'state_sha256');
    END IF;
    v_event := (v_res->>'event_id')::uuid;
    SELECT e.change_set_id INTO v_cs FROM private.narrative_publication_event e
     WHERE e.id = v_event AND e.narrative_id = v_r.person_id;
    IF v_cs IS NULL OR v_event IS NULL THEN
      RAISE EXCEPTION 'O600_CEREMONI_FEJL: intet ændringssæt/hændelse for person %', v_r.person_id;
    END IF;
    INSERT INTO o600_rapport VALUES (v_r.nr, 'narrativ ' || v_r.person_id, v_cs, v_event);
  END LOOP;

  PERFORM set_config('app.change_set_id', '', true);
  v_res := public.red_ret_ocr_paastand(
    14764,
    jsonb_build_object('fact_id', 12068, 'faktatype', 'navn',
                       'vaerdi_tekst', (SELECT a.vaerdi_tekst FROM public.assertion a WHERE a.id = 14764),
                       'date_raw', NULL, 'valgt_assertion_id', 14764, 'citation_sources', jsonb_build_array(3)),
    jsonb_build_object('vaerdi_tekst', 'Hans Pogwisch'));
  v_cs := (v_res->>'change_set_id')::bigint;
  IF v_cs IS NULL THEN RAISE EXCEPTION 'O600_CEREMONI_FEJL: OCR-rettelsen gav intet ændringssæt'; END IF;
  INSERT INTO o600_rapport VALUES (5, 'påstand 14764', v_cs, NULL);
END $o_ceremoni$;

SET CONSTRAINTS ALL IMMEDIATE;

-- Kontrol: hver tekst er præcis rens(før), status uændret, seneste hændelse er vores; navnet er renset i cachen.
DO $o_kontrol$
DECLARE v_r record; v_n int; v_state jsonb;
BEGIN
  FOR v_r IN
    SELECT m.*, n.tekst, rp.status AS binding_status, o.event_id, e.event_type
      FROM o600_maal m
      JOIN public.narrative n ON n.id = m.person_id
      JOIN private.narrative_record_publication rp ON rp.narrative_id = n.id
      JOIN o600_rapport o ON o.nr = m.nr
      JOIN private.narrative_publication_event e ON e.id = o.event_id
  LOOP
    IF md5(v_r.tekst) <> v_r.md5_efter OR strpos(v_r.tekst, E'­') > 0 THEN
      RAISE EXCEPTION 'O600_KONTROL_FEJL: narrativ % har ikke den forventede tekst', v_r.person_id;
    END IF;
    IF v_r.binding_status <> v_r.status
       OR v_r.event_type <> (CASE v_r.status WHEN 'published' THEN 'published_revision' ELSE 'draft_updated' END) THEN
      RAISE EXCEPTION 'O600_KONTROL_FEJL: narrativ % fik status %/hændelse %', v_r.person_id, v_r.binding_status, v_r.event_type;
    END IF;
    v_state := private.narrative_record_state(v_r.person_id, 1, v_r.record_key, false);
    IF v_state->>'publication_status' IS DISTINCT FROM v_r.status
       OR v_state->>'latest_event_id' IS DISTINCT FROM v_r.event_id::text THEN
      RAISE EXCEPTION 'O600_KONTROL_FEJL: narrativ % står som % efter revisionen', v_r.person_id, v_state->>'publication_status';
    END IF;
  END LOOP;
  SELECT count(*) INTO v_n FROM o600_rapport WHERE nr BETWEEN 1 AND 4;
  IF v_n <> 4 THEN RAISE EXCEPTION 'O600_KONTROL_FEJL: % narrativrettelser', v_n; END IF;

  IF (SELECT md5(a.vaerdi_tekst) FROM public.assertion a WHERE a.id = 14764) <> 'd21baf9c7c5f1e4505830efbd72203cf'
     OR EXISTS (SELECT 1 FROM public.person p WHERE p.id = 1819
                 AND (strpos(coalesce(p.visning_navn, ''), E'­') > 0 OR strpos(coalesce(p.visning_fuldt_navn, ''), E'­') > 0))
     OR NOT EXISTS (SELECT 1 FROM public.paastand_korrektion k WHERE k.assertion_id = 14764 AND k.grund = 'ocr'
                     AND k.change_set_id = (SELECT change_set_id FROM o600_rapport WHERE nr = 5)) THEN
    RAISE EXCEPTION 'O600_KONTROL_FEJL: navnet på person 1819 er ikke renset';
  END IF;

  SELECT count(*) INTO v_n FROM public.narrative WHERE strpos(tekst, E'­') > 0;
  IF v_n <> 15 THEN RAISE EXCEPTION 'O600_KONTROL_FEJL: % narrativer med blød bindestreg (forventet 15)', v_n; END IF;
  IF EXISTS (SELECT 1 FROM public.assertion WHERE strpos(vaerdi_tekst, E'­') > 0) THEN
    RAISE EXCEPTION 'O600_KONTROL_FEJL: der står stadig en påstand med blød bindestreg';
  END IF;
END $o_kontrol$;

CREATE TEMP TABLE o600_svar ON COMMIT DROP AS
SELECT jsonb_build_object(
  'rettelser', (SELECT jsonb_agg(jsonb_build_object('nr', nr, 'hvad', hvad, 'change_set_id', change_set_id,
                                                    'event_id', event_id) ORDER BY nr) FROM o600_rapport),
  'narrativer_med_shy', (SELECT count(*) FROM public.narrative WHERE strpos(tekst, E'­') > 0)
) AS rapport;
-- ===== SLUT-MARKØR CEREMONI =====
\endif
\if :o_proeve
-- ===== BEGIN-MARKØR PRØVE-HALE =====
-- Fortryd øves her (alt rulles alligevel tilbage): omvendt rækkefølge, hvert kald i sit eget ændringssæt; bagefter skal
-- alt være som før ceremonien.
DO $o_fortryd$
DECLARE v_r record; v_state jsonb; v_n int;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM public.red_fortryd_change_set((SELECT change_set_id FROM o600_rapport WHERE nr = 5));
  FOR v_r IN SELECT m.*, o.event_id FROM o600_maal m JOIN o600_rapport o ON o.nr = m.nr ORDER BY m.nr DESC LOOP
    v_state := private.narrative_record_state(v_r.person_id, 1, v_r.record_key, false);
    PERFORM set_config('app.change_set_id', '', true);
    PERFORM public.red_fortryd_person_narrative_publication_event(v_r.event_id, v_state->>'state_sha256');
  END LOOP;
  SET CONSTRAINTS ALL IMMEDIATE;
  FOR v_r IN SELECT m.*, n.tekst, rp.status AS binding_status FROM o600_maal m
               JOIN public.narrative n ON n.id = m.person_id
               JOIN private.narrative_record_publication rp ON rp.narrative_id = n.id LOOP
    v_state := private.narrative_record_state(v_r.person_id, 1, v_r.record_key, false);
    IF md5(v_r.tekst) <> v_r.md5_foer OR v_r.binding_status <> v_r.status
       OR v_state->>'publication_status' IS DISTINCT FROM v_r.status THEN
      RAISE EXCEPTION 'O600_KONTROL_FEJL: fortryd gav ikke narrativ % tilbage (status %)',
        v_r.person_id, v_state->>'publication_status';
    END IF;
  END LOOP;
  IF (SELECT md5(a.vaerdi_tekst) FROM public.assertion a WHERE a.id = 14764) <> '4995cf059378be3ab7f7e8c67b9510cd' THEN
    RAISE EXCEPTION 'O600_KONTROL_FEJL: fortryd gav ikke påstand 14764 tilbage';
  END IF;
  SELECT count(*) INTO v_n FROM public.narrative WHERE strpos(tekst, E'­') > 0;
  IF v_n <> 19 THEN RAISE EXCEPTION 'O600_KONTROL_FEJL: % narrativer med blød bindestreg efter fortryd (forventet 19)', v_n; END IF;
END $o_fortryd$;
DO $o_proeve_ok$
BEGIN
  RAISE EXCEPTION 'PRØVE OK: %', (SELECT rapport || jsonb_build_object('fortryd_proevet', true) FROM o600_svar);
END $o_proeve_ok$;
-- ===== SLUT-MARKØR PRØVE-HALE =====
\endif
\if :o_skriv
-- ===== BEGIN-MARKØR SKRIV-HALE =====
SELECT set_config('o600.rapport', (SELECT rapport::text FROM o600_svar), false) IS NOT NULL AS rapport_gemt;
COMMIT;
SELECT current_setting('o600.rapport')::jsonb AS rapport;
-- ===== SLUT-MARKØR SKRIV-HALE =====
\endif
\if :o_anon
-- ===== BEGIN-MARKØR ANON-TJEK =====
-- Samme læsninger som web som gæst: bio-RPC'en (personsiden) og person-tabellen (navnet, web/src/data/model.ts).
-- trin=anonfoer (FØR SKRIV) beviser, at læsningerne virker på dagens data (blød bindestreg til stede);
-- trin=anon (EFTER SKRIV) kræver, at den er væk. Pr. person: mindst én 2018-20-række.
BEGIN;
SELECT set_config('request.jwt.claim.sub', '', true) IS NOT NULL
   AND set_config('request.jwt.claims', '', true) IS NOT NULL AS uid_ryddet,
       set_config('o600.anon_fase', :'trin', true) AS fase;
SET LOCAL ROLE anon;
DO $o_anon$
DECLARE v_efter boolean := current_setting('o600.anon_fase') = 'anon'; v_p bigint; v_rows int; v_shy int;
        v_kladder int; v_navn_shy boolean; v_svar jsonb := '{}';
BEGIN
  IF current_user <> 'anon' OR auth.uid() IS NOT NULL THEN
    RAISE EXCEPTION 'O600_ANON_FEJL: kører ikke som gæst uden uid';
  END IF;
  FOREACH v_p IN ARRAY ARRAY[247, 571]::bigint[] LOOP
    SELECT count(*), count(*) FILTER (WHERE strpos(b.narrative_text, E'­') > 0) INTO v_rows, v_shy
      FROM public.public_person_bio_source_versions_v2(ARRAY[v_p]) b WHERE b.source_id = 1;
    IF v_rows < 1 OR (v_efter AND v_shy <> 0) OR (NOT v_efter AND v_shy < 1) THEN
      RAISE EXCEPTION 'O600_ANON_FEJL: person % har % 2018-20-rækker, % med blød bindestreg (fase %)',
        v_p, v_rows, v_shy, current_setting('o600.anon_fase');
    END IF;
    v_svar := v_svar || jsonb_build_object(v_p::text, jsonb_build_object('raekker', v_rows, 'med_shy', v_shy));
  END LOOP;
  SELECT count(*) INTO v_kladder FROM public.public_person_bio_source_versions_v2(ARRAY[384, 478]::bigint[]) b;
  SELECT strpos(p.visning_fuldt_navn, E'­') > 0 INTO v_navn_shy
    FROM public.person p WHERE p.id = 1819 AND p.visning_fuldt_navn LIKE '%Pog%';
  IF v_kladder <> 0 OR v_navn_shy IS NULL OR v_navn_shy = v_efter THEN
    RAISE EXCEPTION 'O600_ANON_FEJL: kladder synlige %, navn 1819 med blød bindestreg % (fase %)',
      v_kladder, v_navn_shy, current_setting('o600.anon_fase');
  END IF;
  RAISE EXCEPTION 'ANON OK: %', v_svar || jsonb_build_object('fase', current_setting('o600.anon_fase'),
    'kladder_synlige', v_kladder, 'navn_1819_med_shy', v_navn_shy);
END $o_anon$;
-- ===== SLUT-MARKØR ANON-TJEK =====
\endif
