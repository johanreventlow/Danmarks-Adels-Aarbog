-- tests/sql/import-kontrol/test-noegler.sql — opdigtede ændringer efter den syntetiske import til L1a Task 2's tilfælde i
-- test-import-sammenligning.sh (stabile nøgler for tilhørsforhold i indholdshash.sql). Kun på testscriptets engangsbaser
-- (kloner af _ha/_hb efter test-import.sql). Alt er opdigtet. Skrives som superbruger med
-- session_replication_role = replica, så hverken fangsten eller writernes vagter affyres: tilfældene prøver hashen, ikke
-- writerne. -v trin=…:
--   bytte          byttede_tilhoersforhold_opdages: de to importpersoners identitetsreferencer byttes
--                  (source_persona_identity og _event.canonical_person_id: persona p1 → person p2 og omvendt). Rækkerne,
--                  listen og alt id-frit indhold er uændret; kun hvem identiteten peger på, er byttet.
--   observationer  flere_observationer_samme_element: to klausulobservationer under samme element (person p1's
--                  forekomst og overskriftsobservation), id-frit ens bortset fra klausulsættet (clause_set_seq NULL og 2,
--                  begge clause_ordinal 1), og én omtale (source_mention) på hver, id-frit ens bortset fra observationen.
--                  De fire rækker føres på importens liste som opdigtede INSERT-rækker (klasse skelet) i den seneste
--                  batch; observationernes id'er gemmes i import_kontrol_test.indstilling (noegle_obs_a/_b).
--   tvilling       ens_eksisterende_rækker_tvetydige: en eksisterende person uden eksterne id'er (ikke på listen) ved
--                  siden af fixturens linkperson, som importens text_mention peger på. Person-reglens nøgle (de eksterne
--                  id'er) kan ikke skille de to; id'et gemmes i indstilling (noegle_tvilling).
--   levende_p1 /   egne_felter_byttet_opdages (fix-runde 1): importperson p1 (henholdsvis p2) får levende=true; den
--   levende_p2     anden forbliver false. Alt andet er ens, så de to kloner adskiller sig kun i, HVILKEN person der er
--                  levende.
--   bytte_obs      byttet_gennem_sorteringsnoegle (fix-runde 1): de to importpersonaers placeringer bytter
--                  basis_observation_id (persona p1's placering peger på p2's overskriftsobservation og omvendt). Målet er
--                  private.source_observation, hvis nøgle er en sorteringsnøgle (ikke et anker).
-- L1a Task 3 (de nye rækker føres på importens liste som opdigtede INSERT-rækker i den seneste batch, med tabellens klasse
-- fra creation_import_tabelklasse(); pg_temp.tn_liste):
--   forslag_a /    vocab_fk_bevares og koersel_run_key_synlig: én fortolkningslignende kørsel uden kildeposter og
--   forslag_b /    personaer (run_key 'interpretation-proposal:'||<runner-sha>, som write_interpretation_proposal) og ét
--   forslag_c      forslag (private.interpretation, status proposed) på persona p1 fra den kørsel. a: prædikat person.name,
--                  runner-sha 'a'×64; b: som a, men prædikat person.byname; c: som a, men runner-sha 'c'×64.
--   to_forslag     koersler_uden_poster_entydige: to fortolkningslignende kørsler uden kildeposter og personaer, ens bortset
--                  fra runner-sha'en ('a'×64 og 'c'×64).
--   to_manifest    manifestkoersler_tvetydige: to kørsler uden kildeposter og personaer, hvis run_key er samme prefix
--                  ('l0s-tom:') og hver sin af importens batch-manifest-sha'er (input_sha256 = sha'en): efter
--                  normaliseringen er de ens.
--   link_p2        tekstlink_til_anden_person: person p1's narrativ linker til importperson p2 i stedet for fixturens
--                  linkperson.
--   steder_a /     sted_parent_reference: tre steder (to amter A og B og et sogn); sognets parent_id peger på A
--   steder_b       (henholdsvis B).
--   aktoernavn     aktoernavn_fjernes: decided_by_name på importens persona-placeringsafgørelser, identiteter og
--                  identitetshændelser sættes til en anden (opdigtet) redaktør.
-- Task 3 fix-runde 1:
--   payload_sha    payload_sha_ukendt_fejler: person p1's person_create-hændelse (reimport_event, på listen) får en
--                  opdigtet nøgle testslaegt_sha256 i payloaden.
--   forslag_obs_p1 fortolkning_med_observation: ét forslag (som forslag_a) med én citeret klausul via
--   forslag_obs_p2 interpretation_observation (på listen): person p1's overskriftsobservation hhv. p2's (anden post).
--   parter_a /     parter_byttet_opdages: to forslag (person.name og person.byname, uden citater) og én
--   parter_b       principal-part pr. forslag (private.interpretation_party): a: name → persona p1, byname → p2; b: byttet.
-- PR 1's fix-bølge (A1):
--   struktur_a /   struktur_samme_total: en struktur som planens Task 5 (structure_create): slægten testslaegt-a (inactive),
--   struktur_b     dens rodlinje (source_id og kode NULL, slaegtsnavn), to underlinjer I og II (kildens linjer, kode),
--                  stamtavleskemaet (slægt, kilde, stamtavle), to entries og brorækkerne entry → linje (canonical); alt
--                  listet. Desuden en EKSISTERENDE rodlinje for fixturens slægt testslaegt-s (ikke listet), så to rødder
--                  med source_id og kode NULL står i tabellen (som Reventlows rod ved siden af L1a's nye slægter).
--                  a: II hænger under roden; b: II hænger under I (en anden forælder).
--   slet_a /       slettet_raekke_fejler (A2): to eksisterende steder (ikke listet); a sletter sted A, b sted B, og
--   slet_b         sletningen føres på listen som en opdigtet DELETE-række (klasse slettes) i den seneste batch. Stedernes
--                  id'er gemmes i indstilling (slet_a, slet_b).
--   disp_a /       disposition_evidens_idfri (B1): én klausulobservation under person p1's overskriftsobservation og
--   disp_b         dens maskinelle disposition (private.clause_disposition, version 1) med evidence som clause_write_set
--                  skriver den: batch_id (importens seneste batch), element_id, manifest_sha256 (batchens) og
--                  clause_rules_version (a: testregler-v1, b: testregler-v2); begge listet.
--   kvittering_a / payload_kvitteringer (B2/B3): fem opdigtede reimport_event-rækker (audit, listet) med payloads og
--   kvittering_a2 / result_receipt i de rigtige writeres form: clause_evidence, interpretation_proposal (claims med
--   kvittering_b   value/key_material/row_sha256 og clause_dispositions med evidence og tidsstempler), record_persona
--                  (sheet_sha256, mention_text_sha256), relation_person_create (family_member_keys med basens heltals-id'er,
--                  deceased_basis) og source_text_revision. Id'er, uuid'er, tidsstempler og row-sha'er er basens egne
--                  eller tilfældige; referencerne (parent_observation_id, run_id, personas_on_old_set) peger på
--                  rigtige rækker, og revisionens parter/bindinger/forældede nøgler er tomme (PR 2, N2: de omsættes nu til
--                  stabile nøgler og prøves med den rigtige writer, test-tekstrevision.sql). a2: som a, men
--                  clause_dispositions i omvendt rækkefølge (writerne ordner efter uuid). b: som a, men deceased_basis'
--                  clause_years er [1802] i stedet for [1801].
--   tekstrevision  fortolkning_efter_tekstrevision (B4): under person p1's helpost to klausulsæt med samme klausul
--                  (ordinal 1, samme tekst): sæt 1 på basisteksten og sæt 2 bundet til en tekstversion (version 2, som
--                  write_source_text_revision). To forslag med samme prædikat og værdi, hvert med citat fra sit sæt (som
--                  før og efter en tekstrevision, der ikke ændrer klausulerne); alt listet.
--   haendelse_     haendelse_slettet_fejler (C3): person p1's person_create-hændelse slettes uden om listen (dens nøgle
--   slettet        står som NY uden række), og p2's slettes med en opdigtet DELETE-listerække (INSERT … DELETE: nettoeffekt
--                  »ingen«).
--                  Hændelsernes id'er gemmes i indstilling (haendelse_p1, haendelse_p2).
\set ON_ERROR_STOP on
\set QUIET on
\if :{?trin}
\else
  \echo 'TEST_NOEGLER_VARIABEL_MANGLER: angiv -v trin=bytte|observationer|tvilling|levende_p1|levende_p2|bytte_obs|forslag_a|forslag_b|forslag_c|to_forslag|to_manifest|link_p2|steder_a|steder_b|aktoernavn|payload_sha|forslag_obs_p1|forslag_obs_p2|parter_a|parter_b|struktur_a|struktur_b|slet_a|slet_b|disp_a|disp_b|kvittering_a|kvittering_a2|kvittering_b|tekstrevision|haendelse_slettet'
  SELECT 1/0 AS trin_mangler;
\endif
SELECT :'trin'='bytte' AS t_bytte, :'trin'='observationer' AS t_obs, :'trin'='tvilling' AS t_tvilling,
       :'trin' IN ('levende_p1','levende_p2') AS t_levende, :'trin'='bytte_obs' AS t_bytte_obs,
       :'trin' IN ('forslag_a','forslag_b','forslag_c') AS t_forslag, :'trin'='to_forslag' AS t_to_forslag,
       :'trin'='to_manifest' AS t_to_manifest, :'trin'='link_p2' AS t_link_p2,
       :'trin' IN ('steder_a','steder_b') AS t_steder, :'trin'='aktoernavn' AS t_aktoernavn,
       :'trin'='payload_sha' AS t_payload_sha, :'trin' IN ('forslag_obs_p1','forslag_obs_p2') AS t_forslag_obs,
       :'trin' IN ('parter_a','parter_b') AS t_parter, :'trin' IN ('struktur_a','struktur_b') AS t_struktur, :'trin' IN ('slet_a','slet_b') AS t_slet, :'trin' IN ('disp_a','disp_b') AS t_disp,
       :'trin' IN ('kvittering_a','kvittering_a2','kvittering_b') AS t_kvittering, :'trin'='tekstrevision' AS t_tekstrevision,
       :'trin'='haendelse_slettet' AS t_haendelse_slettet,
       :'trin' IN ('bytte','observationer','tvilling','levende_p1','levende_p2','bytte_obs','forslag_a','forslag_b',
                   'forslag_c','to_forslag','to_manifest','link_p2','steder_a','steder_b','aktoernavn','payload_sha',
                   'forslag_obs_p1','forslag_obs_p2','parter_a','parter_b','struktur_a','struktur_b','slet_a','slet_b','disp_a','disp_b',
                   'kvittering_a','kvittering_a2','kvittering_b','tekstrevision','haendelse_slettet') AS t_kendt \gset
\if :t_kendt
\else
  \echo 'TEST_NOEGLER_TRIN_UKENDT:' :trin
  SELECT 1/0 AS trin_ukendt;
\endif
BEGIN;
SET LOCAL session_replication_role = replica;
SELECT set_config('test_noegler.trin',:'trin',true) IS NOT NULL AS trin_sat \gset
-- L1a Task 3: fører en opdigtet INSERT-række på importens liste (seneste batch, tabellens klasse).
CREATE FUNCTION pg_temp.tn_liste(p_tabel text, p_pk jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_imp uuid; v_batch uuid;
BEGIN
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT v_imp,v_batch,'opdigtet',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id=v_batch),p_tabel,p_pk,
         'INSERT',coalesce((SELECT k.klasse FROM private.creation_import_tabelklasse() k WHERE k.tabel=p_tabel),'skelet'),true;
END $$;
-- En fortolkningslignende kørsel som write_interpretation_proposal (run_key og input_sha256 af runner-sha'en).
CREATE FUNCTION pg_temp.tn_forslagskoersel(p_sha text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_run uuid;
BEGIN
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (-990031,'interpretation-proposal:'||p_sha,'interpretation-proposal-v1','testmodel-v1','testprompt-v1',p_sha,
          jsonb_build_object('runner_manifest_sha256',p_sha,'model_version','testmodel-v1','prompt_version','testprompt-v1'))
  RETURNING id INTO v_run;
  PERFORM pg_temp.tn_liste('private.extraction_run',jsonb_build_object('id',v_run));
  RETURN v_run;
END $$;
\if :t_bytte
DO $t$
DECLARE v_p1 bigint; v_p2 bigint; v_n integer; v_e integer;
BEGIN
  SELECT person_id INTO v_p1 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p1';
  SELECT person_id INTO v_p2 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p2';
  IF v_p1 IS NULL OR v_p2 IS NULL OR v_p1=v_p2 THEN RAISE EXCEPTION 'TEST_FAILED: bytte — importpersonerne findes ikke'; END IF;
  UPDATE private.source_persona_identity SET canonical_person_id=CASE canonical_person_id WHEN v_p1 THEN v_p2 ELSE v_p1 END
   WHERE canonical_person_id IN (v_p1,v_p2);
  GET DIAGNOSTICS v_n=ROW_COUNT;
  UPDATE private.source_persona_identity_event SET canonical_person_id=CASE canonical_person_id WHEN v_p1 THEN v_p2 ELSE v_p1 END
   WHERE canonical_person_id IN (v_p1,v_p2);
  GET DIAGNOSTICS v_e=ROW_COUNT;
  IF v_n<>2 OR v_e<>3 THEN
    RAISE EXCEPTION 'TEST_FAILED: bytte ramte % identiteter og % hændelser, forventede 2 og 3',v_n,v_e;
  END IF;
END $t$;
\endif
\if :t_obs
DO $t$
DECLARE v_imp uuid; v_batch uuid; v_seq integer; v_p private.source_observation%ROWTYPE; v_klasse text;
  v_a uuid; v_b uuid; v_ma uuid; v_mb uuid;
BEGIN
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  SELECT max(seq) INTO v_seq FROM private.creation_import_write WHERE batch_id=v_batch;
  SELECT o.* INTO v_p FROM private.source_observation o
    JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  IF v_p.id IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: observationer — person p1''s overskriftsobservation findes ikke'; END IF;
  SELECT min(code) INTO v_klasse FROM private.vocab WHERE scheme='clause_classification';
  -- Samme forekomst, forælder, art, side, spænd, tekst og clause_ordinal; kun klausulsættet skiller (NULL = sæt 1, og 2).
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,NULL) RETURNING id INTO v_a;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,2) RETURNING id INTO v_b;
  -- To omtaler, id-frit ens bortset fra observationen.
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
  VALUES (v_a,'person',v_p.char_from,v_p.char_to,v_p.verbatim_text,v_p.extraction_run_id) RETURNING id INTO v_ma;
  INSERT INTO private.source_mention(observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
  VALUES (v_b,'person',v_p.char_from,v_p.char_to,v_p.verbatim_text,v_p.extraction_run_id) RETURNING id INTO v_mb;
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT v_imp,v_batch,'opdigtet',v_seq+v.n,v.t,jsonb_build_object('id',v.x),'INSERT','skelet',true
    FROM (VALUES (1,'private.source_observation',v_a),(2,'private.source_observation',v_b),
                 (3,'private.source_mention',v_ma),(4,'private.source_mention',v_mb)) v(n,t,x);
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('noegle_obs_a',v_a::text),('noegle_obs_b',v_b::text);
END $t$;
\endif
\if :t_tvilling
DO $t$
DECLARE v_t bigint;
BEGIN
  IF (SELECT count(*) FROM public.person p WHERE NOT EXISTS (SELECT 1 FROM public.person_external_id e WHERE e.person_id=p.id))<>1 THEN
    RAISE EXCEPTION 'TEST_FAILED: tvilling — forventede præcis én person uden eksterne id''er (fixturens linkperson) før';
  END IF;
  INSERT INTO public.person(staged) VALUES (false) RETURNING id INTO v_t;
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('noegle_tvilling',v_t::text);
END $t$;
\endif
\if :t_levende
SELECT set_config('test_noegler.record_key','testslaegt-s-'||right(:'trin',2),true) IS NOT NULL AS rk_sat \gset
DO $t$
DECLARE v_n integer;
BEGIN
  UPDATE public.person p SET levende=true
    FROM public.person_external_id e
   WHERE e.person_id=p.id AND e.source_id=-990031 AND e.record_key=current_setting('test_noegler.record_key')
     AND NOT p.levende;
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: levende ramte % personer, forventede 1',v_n; END IF;
  IF (SELECT count(*) FROM public.person p JOIN public.person_external_id e ON e.person_id=p.id
       WHERE e.source_id=-990031 AND e.record_key IN ('testslaegt-s-p1','testslaegt-s-p2') AND p.levende)<>1 THEN
    RAISE EXCEPTION 'TEST_FAILED: levende — forventede præcis én levende importperson';
  END IF;
END $t$;
\endif
\if :t_bytte_obs
DO $t$
DECLARE v_o1 uuid; v_o2 uuid; v_n integer;
BEGIN
  SELECT o.id INTO v_o1 FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  SELECT o.id INTO v_o2 FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p2' AND o.parent_observation_id IS NULL;
  IF v_o1 IS NULL OR v_o2 IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: bytte_obs — overskriftsobservationerne findes ikke'; END IF;
  UPDATE private.source_persona_placement SET basis_observation_id=CASE basis_observation_id WHEN v_o1 THEN v_o2 ELSE v_o1 END
   WHERE basis_observation_id IN (v_o1,v_o2);
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>2 THEN RAISE EXCEPTION 'TEST_FAILED: bytte_obs ramte % placeringer, forventede 2',v_n; END IF;
END $t$;
\endif
\if :t_forslag
DO $t$
DECLARE v_trin text:=current_setting('test_noegler.trin'); v_run uuid; v_persona uuid; v_i uuid;
BEGIN
  SELECT id INTO v_persona FROM private.source_persona WHERE source_id=-990031 AND persona_key='l0s:testslaegt-s-p1';
  IF v_persona IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: forslag — persona p1 findes ikke'; END IF;
  v_run:=pg_temp.tn_forslagskoersel(repeat(CASE v_trin WHEN 'forslag_c' THEN 'c' ELSE 'a' END,64));
  INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
    value,schema_version,derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id)
  VALUES (gen_random_uuid(),1,-990031,v_persona,'property',
          CASE v_trin WHEN 'forslag_b' THEN 'person.byname' ELSE 'person.name' END,
          '{"text":"testslaegt-s forslag"}'::jsonb,'interpretation-proposal-v1','model_inference',0.9,'proposed','fixture',
          'testmodel-v1','testprompt-v1',v_run)
  RETURNING id INTO v_i;
  PERFORM pg_temp.tn_liste('private.interpretation',jsonb_build_object('id',v_i));
END $t$;
\endif
\if :t_to_forslag
SELECT pg_temp.tn_forslagskoersel(repeat('a',64)) IS NOT NULL AS k1, pg_temp.tn_forslagskoersel(repeat('c',64)) IS NOT NULL AS k2 \gset
\endif
\if :t_to_manifest
DO $t$
DECLARE v_sha text; v_run uuid; v_n integer:=0;
BEGIN
  FOR v_sha IN SELECT b.manifest_sha256 FROM private.reimport_batch b
                WHERE b.id IN (SELECT w.batch_id FROM private.creation_import_write w JOIN private.creation_import i ON i.id=w.import_id
                                WHERE i.import_key='testslaegt-s-import')
                ORDER BY b.manifest_sha256 COLLATE "C" LIMIT 2 LOOP
    INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
    VALUES (-990031,'l0s-tom:'||v_sha,'fixture-v1','fixture-v1','fixture-v1',v_sha,'{}'::jsonb) RETURNING id INTO v_run;
    PERFORM pg_temp.tn_liste('private.extraction_run',jsonb_build_object('id',v_run));
    INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('to_manifest_'||v_n,v_run::text);
    v_n:=v_n+1;
  END LOOP;
  IF v_n<>2 THEN RAISE EXCEPTION 'TEST_FAILED: to_manifest — forventede to batch-manifester, fandt %',v_n; END IF;
END $t$;
\endif
\if :t_link_p2
DO $t$
DECLARE v_p1 bigint; v_p2 bigint; v_n integer;
BEGIN
  SELECT person_id INTO v_p1 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p1';
  SELECT person_id INTO v_p2 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p2';
  UPDATE public.narrative SET tekst=regexp_replace(tekst,'\[\[person:[0-9]+\|','[[person:'||v_p2||'|')
   WHERE subjekt_type='person' AND subjekt_id=v_p1 AND tekst ~ '\[\[person:[0-9]+\|';
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: link_p2 ramte % narrativer, forventede 1',v_n; END IF;
END $t$;
\endif
\if :t_steder
DO $t$
DECLARE v_a bigint; v_b bigint; v_s bigint;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('testslaegt-s amt A','amt') RETURNING id INTO v_a;
  INSERT INTO public.place(navn,type) VALUES ('testslaegt-s amt B','amt') RETURNING id INTO v_b;
  INSERT INTO public.place(navn,type,parent_id)
  VALUES ('testslaegt-s sogn','sogn',CASE current_setting('test_noegler.trin') WHEN 'steder_b' THEN v_b ELSE v_a END)
  RETURNING id INTO v_s;
  PERFORM pg_temp.tn_liste('place',jsonb_build_object('id',v_a));
  PERFORM pg_temp.tn_liste('place',jsonb_build_object('id',v_b));
  PERFORM pg_temp.tn_liste('place',jsonb_build_object('id',v_s));
END $t$;
\endif
\if :t_aktoernavn
DO $t$
DECLARE v_n integer:=0; v_m integer;
BEGIN
  UPDATE private.source_persona_placement_decision d SET decided_by_name='testslaegt-s anden redaktør'
   WHERE d.decided_by_name IS NOT NULL AND d.placement_id IN (SELECT p.id FROM private.source_persona_placement p
     JOIN private.source_persona s ON s.id=p.source_persona_id WHERE s.persona_key LIKE 'l0s:testslaegt-s-p%');
  GET DIAGNOSTICS v_m=ROW_COUNT; v_n:=v_n+v_m;
  UPDATE private.source_persona_identity i SET decided_by_name='testslaegt-s anden redaktør'
   WHERE i.decided_by_name IS NOT NULL AND i.source_persona_id IN (SELECT s.id FROM private.source_persona s
     WHERE s.persona_key LIKE 'l0s:testslaegt-s-p%');
  GET DIAGNOSTICS v_m=ROW_COUNT; v_n:=v_n+v_m;
  UPDATE private.source_persona_identity_event i SET decided_by_name='testslaegt-s anden redaktør'
   WHERE i.decided_by_name IS NOT NULL AND i.source_persona_id IN (SELECT s.id FROM private.source_persona s
     WHERE s.persona_key LIKE 'l0s:testslaegt-s-p%');
  GET DIAGNOSTICS v_m=ROW_COUNT; v_n:=v_n+v_m;
  IF v_n<5 THEN RAISE EXCEPTION 'TEST_FAILED: aktoernavn ramte kun % rækker',v_n; END IF;
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('aktoernavn_raekker',v_n::text);
END $t$;
\endif
-- Task 3 fix-runde 1: et opdigtet forslag (version 1, status proposed) på persona p1 fra kørslen p_run; listet.
CREATE FUNCTION pg_temp.tn_forslag(p_run uuid, p_praedikat text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_persona uuid; v_i uuid;
BEGIN
  SELECT id INTO v_persona FROM private.source_persona WHERE source_id=-990031 AND persona_key='l0s:testslaegt-s-p1';
  IF v_persona IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: forslag — persona p1 findes ikke'; END IF;
  INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,
    value,schema_version,derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id)
  VALUES (gen_random_uuid(),1,-990031,v_persona,'property',p_praedikat,'{"text":"testslaegt-s forslag"}'::jsonb,
          'interpretation-proposal-v1','model_inference',0.9,'proposed','fixture','testmodel-v1','testprompt-v1',p_run)
  RETURNING id INTO v_i;
  PERFORM pg_temp.tn_liste('private.interpretation',jsonb_build_object('id',v_i));
  RETURN v_i;
END $$;
\if :t_payload_sha
DO $t$
DECLARE v_n integer;
BEGIN
  UPDATE private.reimport_event SET payload=payload||jsonb_build_object('testslaegt_sha256',repeat('7',64))
   WHERE element_id='person-create:testslaegt-s-p1';
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF v_n<>1 THEN RAISE EXCEPTION 'TEST_FAILED: payload_sha ramte % hændelser, forventede 1',v_n; END IF;
END $t$;
\endif
\if :t_forslag_obs
DO $t$
DECLARE v_i uuid; v_o uuid;
BEGIN
  v_i:=pg_temp.tn_forslag(pg_temp.tn_forslagskoersel(repeat('a',64)),'person.name');
  SELECT o.id INTO v_o FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-'||right(current_setting('test_noegler.trin'),2)
     AND o.parent_observation_id IS NULL;
  IF v_o IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: forslag_obs — overskriftsobservationen findes ikke'; END IF;
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  VALUES (v_i,v_o,'supporting',1);
  PERFORM pg_temp.tn_liste('private.interpretation_observation',
                           jsonb_build_object('interpretation_id',v_i,'observation_id',v_o));
END $t$;
\endif
\if :t_parter
DO $t$
DECLARE v_run uuid; v_a uuid; v_b uuid; v_ka uuid; v_kb uuid; v_p1 uuid; v_p2 uuid; v_byt boolean;
BEGIN
  v_byt:=current_setting('test_noegler.trin')='parter_b';
  SELECT id INTO v_p1 FROM private.source_persona WHERE source_id=-990031 AND persona_key='l0s:testslaegt-s-p1';
  SELECT id INTO v_p2 FROM private.source_persona WHERE source_id=-990031 AND persona_key='l0s:testslaegt-s-p2';
  v_run:=pg_temp.tn_forslagskoersel(repeat('a',64));
  v_a:=pg_temp.tn_forslag(v_run,'person.name');
  v_b:=pg_temp.tn_forslag(v_run,'person.byname');
  SELECT interpretation_key INTO v_ka FROM private.interpretation WHERE id=v_a;
  SELECT interpretation_key INTO v_kb FROM private.interpretation WHERE id=v_b;
  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
  VALUES (v_ka,'principal',1,CASE WHEN v_byt THEN v_p2 ELSE v_p1 END,0,'relation_persona',gen_random_uuid()),
         (v_kb,'principal',1,CASE WHEN v_byt THEN v_p1 ELSE v_p2 END,0,'relation_persona',gen_random_uuid());
  PERFORM pg_temp.tn_liste('private.interpretation_party',
                           jsonb_build_object('interpretation_key',k,'party_role','principal','version',1))
     FROM unnest(ARRAY[v_ka,v_kb]) k;
END $t$;
\endif
\if :t_struktur
DO $t$
DECLARE v_s bigint; v_rod bigint; v_i bigint; v_ii bigint; v_sch bigint; v_ei bigint; v_eii bigint; v_k bigint;
  v_b boolean:=current_setting('test_noegler.trin')='struktur_b';
BEGIN
  -- Strukturens kilde (eksisterende, ikke listet; source er klasse aldrig) får id fra sekvensen, så den har et andet id
  -- på _hb (sekvenserne rykket) end på _ha: linjernes og skemaets source_id skal indgå som kildens stabile nøgle.
  INSERT INTO public.source(titel,udgave,slags) VALUES ('testslaegt-a udgave 1','fixture-a','DAA-udgave') RETURNING id INTO v_k;
  -- Eksisterende rod for fixturens slægt (ikke listet): en anden række med source_id og kode NULL.
  INSERT INTO public.lineage(source_id,kode,navn,parent_lineage_id,slaegtsnavn,slaegt_id)
  VALUES (NULL,NULL,'testslaegt-s',NULL,'Testslaegt-s',-990031);
  INSERT INTO public.slaegt(navn,sorteringsnavn,slug,status) VALUES ('testslaegt-a','testslaegt-a','testslaegt-a','inactive')
  RETURNING id INTO v_s;
  INSERT INTO public.lineage(source_id,kode,navn,parent_lineage_id,slaegtsnavn,slaegt_id)
  VALUES (NULL,NULL,'testslaegt-a',NULL,'Testslaegt-a',v_s) RETURNING id INTO v_rod;
  INSERT INTO public.lineage(source_id,kode,navn,parent_lineage_id,slaegtsnavn,slaegt_id,canonical_label)
  VALUES (v_k,'I','testslaegt-a linje I',v_rod,NULL,v_s,'testslaegt-a I') RETURNING id INTO v_i;
  INSERT INTO public.lineage(source_id,kode,navn,parent_lineage_id,slaegtsnavn,slaegt_id,canonical_label)
  VALUES (v_k,'II','testslaegt-a linje II',CASE WHEN v_b THEN v_i ELSE v_rod END,NULL,v_s,'testslaegt-a II')
  RETURNING id INTO v_ii;
  INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) VALUES (v_s,v_k,'stamtavle','testslaegt-a')
  RETURNING id INTO v_sch;
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) VALUES (v_sch,v_s,'I','linje I',1)
  RETURNING id INTO v_ei;
  INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) VALUES (v_sch,v_s,'II','linje II',2)
  RETURNING id INTO v_eii;
  INSERT INTO public.lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind)
  VALUES (v_ei,v_i,v_s,'canonical'),(v_eii,v_ii,v_s,'canonical');
  PERFORM pg_temp.tn_liste('slaegt',jsonb_build_object('id',v_s));
  PERFORM pg_temp.tn_liste('lineage',jsonb_build_object('id',x)) FROM unnest(ARRAY[v_rod,v_i,v_ii]) x;
  PERFORM pg_temp.tn_liste('lineage_scheme',jsonb_build_object('id',v_sch));
  PERFORM pg_temp.tn_liste('lineage_scheme_entry',jsonb_build_object('id',x)) FROM unnest(ARRAY[v_ei,v_eii]) x;
  PERFORM pg_temp.tn_liste('lineage_scheme_entry_lineage',
                           jsonb_build_object('entry_id',e,'lineage_id',l,'relation_kind','canonical'))
     FROM (VALUES (v_ei,v_i),(v_eii,v_ii)) v(e,l);
END $t$;
\endif
\if :t_slet
DO $t$
DECLARE v_a bigint; v_b bigint; v_x bigint; v_imp uuid; v_batch uuid;
BEGIN
  INSERT INTO public.place(navn,type) VALUES ('testslaegt-s gammelt sted A','sogn') RETURNING id INTO v_a;
  INSERT INTO public.place(navn,type) VALUES ('testslaegt-s gammelt sted B','sogn') RETURNING id INTO v_b;
  v_x:=CASE current_setting('test_noegler.trin') WHEN 'slet_a' THEN v_a ELSE v_b END;
  DELETE FROM public.place WHERE id=v_x;
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT v_imp,v_batch,'opdigtet',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id=v_batch),'place',
         jsonb_build_object('id',v_x),'DELETE','slettes',false;
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('slet_a',v_a::text),('slet_b',v_b::text);
END $t$;
\endif
\if :t_kvittering
DO $t$
DECLARE v_trin text:=current_setting('test_noegler.trin'); v_imp uuid; v_batch uuid; v_manifest text; v_p1 bigint;
  v_p2 bigint; v_fam bigint; v_omvendt boolean; v_r text; v_ev jsonb; v_disp jsonb; v_parter jsonb; v_tab jsonb; v_e bigint; v_help1 uuid; v_help2 uuid; v_run uuid; v_persona2 uuid;
  v_ev_id bigint[]:='{}';
BEGIN
  v_omvendt:=v_trin='kvittering_a2';
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  SELECT manifest_sha256 INTO v_manifest FROM private.reimport_batch WHERE id=v_batch;
  SELECT person_id INTO v_p1 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p1';
  SELECT person_id INTO v_p2 FROM public.person_external_id WHERE source_id=-990031 AND record_key='testslaegt-s-p2';
  SELECT min(id) INTO v_fam FROM public.person;
  -- PR 2 (N2): referencerne i payloaden (parent_observation_id, run_id, personas_on_old_set) omsættes nu til stabile
  -- nøgler, så de skal pege på rigtige rækker: p1's og p2's helpost, p1-helpostens kørsel og p2's persona. Tekst-,
  -- part- og fortolkningsreferencerne prøves med den rigtige writer (test-tekstrevision.sql).
  SELECT o.id, o.extraction_run_id INTO v_help1, v_run FROM private.source_observation o
    JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  SELECT o.id INTO v_help2 FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p2' AND o.parent_observation_id IS NULL;
  SELECT id INTO v_persona2 FROM private.source_persona WHERE source_id=-990031 AND persona_key='l0s:testslaegt-s-p2';
  IF v_help1 IS NULL OR v_help2 IS NULL OR v_run IS NULL OR v_persona2 IS NULL THEN
    RAISE EXCEPTION 'TEST_FAILED: kvittering — helposter, kørsel eller persona p2 findes ikke';
  END IF;
  v_r:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
  -- En dispositionskvittering (interpretation_proposal_disposition_receipt + row_sha256).
  v_ev:=jsonb_build_object('batch_id',v_batch,'element_id','clause-evidence:testslaegt-s-p1','manifest_sha256',v_manifest,
                           'clause_rules_version','testregler-v1');
  v_disp:=jsonb_build_array(
    jsonb_build_object('observation_id',gen_random_uuid(),
      'before',jsonb_build_object('observation_id',gen_random_uuid(),'version',1,'disposition','afventer_fortolkning',
        'decided_by_kind','machine','evidence',v_ev,'decided_by',NULL,'decided_by_name',NULL,'decided_at',NULL,
        'created_at',clock_timestamp()::text,'row_sha256',v_r),
      'written',jsonb_build_object('observation_id',gen_random_uuid(),'version',2,'disposition','fortolkning_foreslaaet',
        'decided_by_kind','machine','evidence',v_ev-'clause_rules_version'||jsonb_build_object('extraction_run_id',
        gen_random_uuid()),'decided_by',NULL,'decided_by_name',NULL,'decided_at',NULL,'created_at',clock_timestamp()::text,
        'row_sha256',v_r)),
    jsonb_build_object('observation_id',gen_random_uuid(),
      'before',jsonb_build_object('observation_id',gen_random_uuid(),'version',1,'disposition','maskinelt_flagget',
        'decided_by_kind','machine','evidence',v_ev,'decided_by',NULL,'decided_by_name',NULL,'decided_at',NULL,
        'created_at',clock_timestamp()::text,'row_sha256',v_r),
      'written',jsonb_build_object('observation_id',gen_random_uuid(),'version',2,'disposition','afventer_identitet',
        'decided_by_kind','machine','evidence',v_ev,'decided_by',NULL,'decided_by_name',NULL,'decided_at',NULL,
        'created_at',clock_timestamp()::text,'row_sha256',v_r)));
  v_parter:=jsonb_build_array(
    jsonb_build_object('interpretation_key',gen_random_uuid(),'party_role','principal','version',1,'source_persona_id',
      gen_random_uuid(),'marriage_ordinal',NULL,'post_offset',0,'origin','relation_persona','origin_ref',gen_random_uuid(),
      'created_at',clock_timestamp()::text),
    jsonb_build_object('interpretation_key',gen_random_uuid(),'party_role','spouse','version',1,'source_persona_id',
      gen_random_uuid(),'marriage_ordinal',1,'post_offset',12,'origin','relation_persona','origin_ref',gen_random_uuid(),
      'created_at',clock_timestamp()::text));
  v_tab:=jsonb_build_array(
    jsonb_build_object('promotion_id',gen_random_uuid(),'target_type','fact','interpretation_key',gen_random_uuid(),
                       'target_id',v_fam),
    jsonb_build_object('promotion_id',gen_random_uuid(),'target_type','relation','interpretation_key',gen_random_uuid(),
                       'target_id',v_fam+1));
  IF v_omvendt THEN
    SELECT jsonb_agg(x.v ORDER BY x.n DESC) INTO v_disp FROM jsonb_array_elements(v_disp) WITH ORDINALITY x(v,n);
    SELECT jsonb_agg(x.v ORDER BY x.n DESC) INTO v_parter FROM jsonb_array_elements(v_parter) WITH ORDINALITY x(v,n);
    SELECT jsonb_agg(x.v ORDER BY x.n DESC) INTO v_tab FROM jsonb_array_elements(v_tab) WITH ORDINALITY x(v,n);
  END IF;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256) VALUES
  (v_batch,'clause-evidence:testslaegt-s-p1','clause_evidence','testslaegt-s-p1',jsonb_build_object(
     'source_record_key','testslaegt-s-p1','clause_rules_version','testregler-v1','segmenter_version','testseg-v1',
     'ledger_sha256',repeat('1',64),'parent_verbatim_sha256',repeat('2',64),'rendition_content_sha256',repeat('3',64),
     'rendition_projection_sha256',repeat('4',64),'gap_charset',jsonb_build_array(' '),
     'clauses',jsonb_build_array(jsonb_build_object('ordinal',1,'char_from',0,'char_to',5,'classification','biografisk',
       'flags','[]'::jsonb,'rendition_char_from',0,'rendition_char_to',5,'verbatim_sha256',repeat('5',64))),
     'parent_observation_id',v_help1,'run_id',v_run,'clauses_written',1),repeat('a',64))
  RETURNING id INTO v_e; v_ev_id:=v_ev_id||v_e;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256) VALUES
  (v_batch,'interpretation-proposal:testslaegt-s-p1','interpretation_proposal','testslaegt-s-p1',jsonb_build_object(
     'source_record_key','testslaegt-s-p1','runner_manifest_sha256',repeat('6',64),'model_version','testmodel-v1',
     'prompt_version','testprompt-v1','claims','[]'::jsonb,'run_id',v_run,'key_version',1,'text_version',NULL,
     'result_receipt',jsonb_build_object('schema_version','interpretation-proposal-result-v1',
       'claims',jsonb_build_array(jsonb_build_object('claim_id','c1','interpretation_id',gen_random_uuid(),
         'interpretation_key',gen_random_uuid(),'version',1,'value_sha256',repeat('7',64),'key_material_sha256',v_r,
         'row_sha256',v_r,'extraction_run_id',gen_random_uuid(),
         'observations',jsonb_build_array(jsonb_build_object('observation_id',gen_random_uuid(),'clause_ordinal',1,
           'verbatim_sha256',repeat('5',64),'evidence_role','supporting','link_ordinal',1,'row_sha256',v_r)))),
       'clause_dispositions',v_disp)),repeat('b',64))
  RETURNING id INTO v_e; v_ev_id:=v_ev_id||v_e;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,canonical_person_id,payload,after_sha256) VALUES
  (v_batch,'record-persona:testslaegt-s-p2','record_persona','testslaegt-s-p2',v_p2,jsonb_build_object(
     'mention_id',gen_random_uuid(),'mention_text_sha256',repeat('8',64),'person_id',v_p2,'persona_key','l0s:testslaegt-s-p2',
     'sheet_line',1,'sheet_sha256',v_r,'source_id',-990031,'source_record_key','testslaegt-s-p2',
     'result_receipt',jsonb_build_object('source_persona_id',gen_random_uuid(),'mention_id',gen_random_uuid(),
       'person_id',v_p2,'sheet_sha256',v_r)),repeat('c',64))
  RETURNING id INTO v_e; v_ev_id:=v_ev_id||v_e;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,canonical_person_id,payload,after_sha256) VALUES
  (v_batch,'relation-person-create:testslaegt-s-p1:1','relation_person_create','testslaegt-s-p1',v_p1,jsonb_build_object(
     'source_record_key','testslaegt-s-p1','citation_label','testslaegt-s side 1',
     'result_receipt',jsonb_build_object('schema','relation-person-create-receipt-v1','person_id',v_p1,'fact_id',v_fam,
       'assertion_id',v_fam,'citation_id',v_fam,'conclusion_id',v_fam,'family_id',v_fam,
       'family_member_keys',jsonb_build_array(jsonb_build_array(v_fam,v_p1,'partner'),jsonb_build_array(v_fam,v_p2,'partner')),
       'identity_version',2,'deceased_basis',jsonb_build_object('clause_years',
         jsonb_build_array(CASE v_trin WHEN 'kvittering_b' THEN 1802 ELSE 1801 END),'cutoff_year',1906,
         'rule','aarstal-120-v1'))),repeat('d',64))
  RETURNING id INTO v_e; v_ev_id:=v_ev_id||v_e;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,before_sha256,after_sha256) VALUES
  (v_batch,'source-text-revision:testslaegt-s-p2','source_text_revision','testslaegt-s-p2',jsonb_build_object(
     'source_record_key','testslaegt-s-p2','before_text_sha256',repeat('9',64),'after_text_sha256',repeat('e',64),
     'replaces_clause_set_seq',1,'replaces_clause_set_sha256',repeat('f',64),'ledger_sha256',repeat('1',64),
     'parent_observation_id',v_help2,'run_id',v_run,'text_id',NULL,'text_version',2,
     'before_text_id',NULL,'clause_set_seq',2,'clauses_written',1,'clauses_replaced',1,
     'superseded_keys','[]'::jsonb,'binding_loss','[]'::jsonb,'parties_dropped','[]'::jsonb,
     'personas_on_old_set',jsonb_build_array(v_persona2),'before_clause_set_sha256',repeat('f',64),
     'after_clause_set_sha256',repeat('0',64)),repeat('9',64),repeat('e',64))
  RETURNING id INTO v_e; v_ev_id:=v_ev_id||v_e;
  PERFORM pg_temp.tn_liste('private.reimport_event',jsonb_build_object('id',x)) FROM unnest(v_ev_id) x;
END $t$;
\endif
\if :t_haendelse_slettet
DO $t$
DECLARE v_e1 bigint; v_e2 bigint; v_imp uuid; v_batch uuid;
BEGIN
  SELECT id INTO v_e1 FROM private.reimport_event WHERE element_id='person-create:testslaegt-s-p1';
  SELECT id INTO v_e2 FROM private.reimport_event WHERE element_id='person-create:testslaegt-s-p2';
  IF v_e1 IS NULL OR v_e2 IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: haendelse_slettet — hændelserne findes ikke'; END IF;
  DELETE FROM private.reimport_event WHERE id IN (v_e1,v_e2);
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT v_imp,v_batch,'opdigtet',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id=v_batch),
         'private.reimport_event',jsonb_build_object('id',v_e2),'DELETE','audit',true;
  INSERT INTO import_kontrol_test.indstilling(navn,vaerdi) VALUES ('haendelse_p1',v_e1::text),('haendelse_p2',v_e2::text);
END $t$;
\endif
\if :t_tekstrevision
DO $t$
DECLARE v_p private.source_observation%ROWTYPE; v_rendition uuid; v_txt uuid; v_klasse text; v_o1 uuid; v_o2 uuid;
  v_run uuid; v_i1 uuid; v_i2 uuid;
BEGIN
  SELECT o.* INTO v_p FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  SELECT r.rendition_id INTO v_rendition FROM private.source_record_occurrence r WHERE r.id=v_p.occurrence_id;
  IF v_p.id IS NULL OR v_rendition IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: tekstrevision — helposten findes ikke'; END IF;
  SELECT min(code) INTO v_klasse FROM private.vocab WHERE scheme='clause_classification';
  INSERT INTO private.source_observation_text(observation_id,rendition_id,version,verbatim_text,char_from,char_to)
  VALUES (v_p.id,v_rendition,2,v_p.verbatim_text||' (revideret)',v_p.char_from,v_p.char_to) RETURNING id INTO v_txt;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq,parent_text_id)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,NULL,NULL) RETURNING id INTO v_o1;
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq,parent_text_id)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,2,v_txt) RETURNING id INTO v_o2;
  v_run:=pg_temp.tn_forslagskoersel(repeat('a',64));
  v_i1:=pg_temp.tn_forslag(v_run,'person.name');
  v_i2:=pg_temp.tn_forslag(v_run,'person.name');
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
  VALUES (v_i1,v_o1,'supporting',1),(v_i2,v_o2,'supporting',1);
  PERFORM pg_temp.tn_liste('private.source_observation_text',jsonb_build_object('id',v_txt));
  PERFORM pg_temp.tn_liste('private.source_observation',jsonb_build_object('id',x)) FROM unnest(ARRAY[v_o1,v_o2]) x;
  PERFORM pg_temp.tn_liste('private.interpretation_observation',jsonb_build_object('interpretation_id',i,'observation_id',o))
     FROM (VALUES (v_i1,v_o1),(v_i2,v_o2)) v(i,o);
END $t$;
\endif
\if :t_disp
DO $t$
DECLARE v_imp uuid; v_batch uuid; v_manifest text; v_p private.source_observation%ROWTYPE; v_klasse text; v_o uuid; v_d uuid;
BEGIN
  SELECT id INTO v_imp FROM private.creation_import WHERE import_key='testslaegt-s-import';
  SELECT batch_id INTO v_batch FROM private.creation_import_write WHERE import_id=v_imp ORDER BY id DESC LIMIT 1;
  SELECT manifest_sha256 INTO v_manifest FROM private.reimport_batch WHERE id=v_batch;
  SELECT o.* INTO v_p FROM private.source_observation o JOIN private.source_record_occurrence r ON r.id=o.occurrence_id
   WHERE r.occurrence_key='person-create:testslaegt-s-p1' AND o.parent_observation_id IS NULL;
  IF v_p.id IS NULL OR v_manifest IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: disp — helpost eller batch mangler'; END IF;
  SELECT min(code) INTO v_klasse FROM private.vocab WHERE scheme='clause_classification';
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,
    quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,
    clause_classification,clause_flags,clause_set_seq)
  VALUES (v_p.occurrence_id,'clause',v_p.page_from,v_p.page_to,v_p.char_from,v_p.char_to,v_p.verbatim_text,'clear','fixture',
          v_p.extraction_run_id,v_p.id,0,v_p.char_to-v_p.char_from,1,v_klasse,'[]'::jsonb,NULL) RETURNING id INTO v_o;
  INSERT INTO private.clause_disposition(observation_id,version,disposition,decided_by_kind,evidence)
  VALUES (v_o,1,'afventer_fortolkning','machine',jsonb_build_object('batch_id',v_batch,'element_id',
          'clause-evidence:testslaegt-s-p1','manifest_sha256',v_manifest,'clause_rules_version',
          CASE current_setting('test_noegler.trin') WHEN 'disp_b' THEN 'testregler-v2' ELSE 'testregler-v1' END))
  RETURNING id INTO v_d;
  PERFORM pg_temp.tn_liste('private.source_observation',jsonb_build_object('id',v_o));
  PERFORM pg_temp.tn_liste('private.clause_disposition',jsonb_build_object('id',v_d));
END $t$;
\endif
COMMIT;
\echo 'TEST_NOEGLER_OK:' :trin
