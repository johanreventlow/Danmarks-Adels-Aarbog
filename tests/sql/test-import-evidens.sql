-- tests/sql/test-import-evidens.sql — SQL-testene for 7b L1a PR 2 (writerne for en ny slægts evidens), grupperet pr. task.
-- Kør én gruppe ad gangen FRA REPO-RODEN (gruppe register læser filer i repoet) på en frisk eller migreret base
-- (bootstrap + schema.sql + db-rls.sql, eventuelt med migrationerne):
--   psql -X -v ON_ERROR_STOP=1 -v gruppe=register -f tests/sql/test-import-evidens.sql
-- Grupper: register (operationsregistret, Task 5-7), struktur (Task 5: structure_create). Task 6 og 7 tilføjer persona og
-- placering.
-- Hver test skriver én linje `OK <navn>`; en fejl afbryder med ON_ERROR_STOP. Alle testdata er opdigtede og rulles
-- tilbage (BEGIN … ROLLBACK), så gruppen kan køres igen på samme base. Gruppen struktur indlæser selv
-- reimport-writer-v2-bootstrap.sql i sin transaktion (no-op på en base, der allerede er v2).
-- Tilfældene, der kræver en committet import og før/efter-snapshots (sammenlign.sql, uberoert.sql, indholdshash.sql på to
-- baser), står i tests/sql/test-import-sammenligning.sh (struktur_*), fordi snapshot.sql selv åbner en transaktion.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?gruppe}
\else
  \echo 'IMPORT_EVIDENS_TEST_FEJL: angiv -v gruppe=<navn>'
  SELECT 1/0 AS gruppe_mangler;
\endif
SELECT :'gruppe' IN ('register','struktur') AS gruppe_kendt,
       :'gruppe'='register' AS g_register, :'gruppe'='struktur' AS g_struktur \gset
\if :gruppe_kendt
\else
  \echo 'IMPORT_EVIDENS_TEST_FEJL: ukendt gruppe'
  SELECT 1/0 AS gruppe_ukendt;
\endif

-- =====================================================================================================================
-- Gruppe register (Codex H3): operationsregistret. Én række pr. ny L1a-operation (operation, element-præfiks, tællenøgle,
-- writer). For hver række kræves, at operationen står ALLE steder, en ny operation skal stå:
--   ops        reimport_event_operation_check (ensure_reimport_operations / tabellens CHECK);
--   autorisation  validate_reimport_authorization_payload godtager tællenøglen og præfikset og afviser en uoverensstemmende
--              tælling (opførsel, ikke tekst);
--   finalize   red_finalize_reimport tæller operationen under tællenøglen (ellers REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH);
--   replay     red_reimport_batch_result kender tællenøglen, præfikset og operationen;
--   writer     public.<writer>(uuid,text,jsonb) findes, kan kaldes af authenticated, ikke af anon eller PUBLIC;
--   acl-lister db-rls.sql (REVOKE, GRANT og red_surface_expected: mindst tre gange), db-verify.sql
--              ($public_red_acl_verify) og db-migrations.sql ($public_red_revoke's to_regprocedure-liste);
--   R          apply_reimport_helpers.R: operationen som dependency_class i validate_reimport_manifest, tællenøglen i
--              tællingerne og reimport_writer_expected_counts, og gatewayens dispatch (call(<op>, batch_id …) og
--              switch-grenen <op> = {). At en ukendt operation fejler i R, beviser tests/testthat/test-apply-reimport.R.
-- Task 6 og 7 tilføjer deres rækker i VALUES-listen nedenfor; intet andet i gruppen skal ændres.
-- =====================================================================================================================
\if :g_register
\set r_helpers `cat .claude/skills/daa-extract/scripts/apply_reimport_helpers.R`
\set rls_writere `grep -o 'public[.]red_apply_reimport_[a-z_]*(uuid,text,jsonb)' db-rls.sql`
\set verify_writere `grep -o 'public[.]red_apply_reimport_[a-z_]*(uuid,text,jsonb)' db-verify.sql`
\set migr_writere `grep -o "to_regprocedure('public[.]red_apply_reimport_[a-z_]*(uuid,text,jsonb)')" db-migrations.sql`
BEGIN;
CREATE TEMP TABLE register(operation text PRIMARY KEY, praefiks text NOT NULL, taellenoegle text NOT NULL,
                           writer text NOT NULL) ON COMMIT DROP;
INSERT INTO register VALUES
  ('structure_create','structure-create:','structure_create','red_apply_reimport_structure_create');
CREATE TEMP TABLE filer(navn text PRIMARY KEY, tekst text NOT NULL) ON COMMIT DROP;
INSERT INTO filer VALUES ('r',:'r_helpers'),('rls',:'rls_writere'),('verify',:'verify_writere'),('migr',:'migr_writere');
DO $t$
DECLARE r record; v_fejl text; v_def text; v_sig text; v_tekst text;
BEGIN
  IF (SELECT count(*) FROM filer WHERE length(tekst)>0)<>4 OR position('validate_reimport_manifest' IN
      (SELECT tekst FROM filer WHERE navn='r'))=0 THEN
    RAISE EXCEPTION 'TEST_FAILED: register — en af filerne kunne ikke læses (kør fra repo-roden)';
  END IF;
  FOR r IN SELECT * FROM register ORDER BY operation LOOP
    v_sig:='public.'||r.writer||'(uuid,text,jsonb)';
    -- ops
    SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
     WHERE conrelid='private.reimport_event'::regclass AND conname='reimport_event_operation_check';
    IF v_def IS NULL OR v_def !~ ('[{,]'||r.operation||'[,}]') THEN
      RAISE EXCEPTION 'TEST_FAILED: register ops — % mangler i reimport_event_operation_check',r.operation;
    END IF;
    -- autorisation (opførsel)
    BEGIN
      PERFORM private.validate_reimport_authorization_payload(
        jsonb_build_object('person_creates',0,'source_evidence',0,r.taellenoegle,1),
        jsonb_build_object(r.praefiks||'x','{}'::jsonb));
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'TEST_FAILED: register autorisation — % afvist: %',r.operation,SQLERRM;
    END;
    v_fejl:=NULL;
    BEGIN
      PERFORM private.validate_reimport_authorization_payload(
        jsonb_build_object('person_creates',0,'source_evidence',0,r.taellenoegle,2),
        jsonb_build_object(r.praefiks||'x','{}'::jsonb));
    EXCEPTION WHEN OTHERS THEN v_fejl:=SQLERRM;
    END;
    IF v_fejl IS DISTINCT FROM 'REIMPORT_WRITER_AUTHORIZATION_INVALID' THEN
      RAISE EXCEPTION 'TEST_FAILED: register autorisation — forkert tælling for % gav %',r.operation,v_fejl;
    END IF;
    -- finalize
    v_def:=pg_get_functiondef('public.red_finalize_reimport(uuid)'::regprocedure);
    IF position(format('jsonb_build_object(%L,count(*) FILTER(WHERE operation=%L))',r.taellenoegle,r.operation) IN v_def)=0
       OR position(format('v_batch.expected_counts ? %L',r.taellenoegle) IN v_def)=0 THEN
      RAISE EXCEPTION 'TEST_FAILED: register finalize — red_finalize_reimport tæller ikke %',r.operation;
    END IF;
    -- replay
    v_def:=pg_get_functiondef('public.red_reimport_batch_result(uuid,uuid)'::regprocedure);
    IF position(format('item.key !~ %L','^'||r.praefiks) IN v_def)=0
       OR position(format('v_batch.expected_counts ? %L',r.taellenoegle) IN v_def)=0
       OR position(format(',%L)',r.operation) IN v_def)=0 THEN
      RAISE EXCEPTION 'TEST_FAILED: register replay — red_reimport_batch_result kender ikke %',r.operation;
    END IF;
    -- writer
    IF to_regprocedure(v_sig) IS NULL THEN RAISE EXCEPTION 'TEST_FAILED: register writer — % findes ikke',v_sig; END IF;
    IF NOT has_function_privilege('authenticated',v_sig,'EXECUTE') OR has_function_privilege('anon',v_sig,'EXECUTE')
       OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                   WHERE p.oid=to_regprocedure(v_sig) AND a.grantee=0) THEN
      RAISE EXCEPTION 'TEST_FAILED: register writer — % har forkert ACL',v_sig;
    END IF;
    -- acl-lister
    SELECT tekst INTO v_tekst FROM filer WHERE navn='rls';
    IF (SELECT count(*) FROM regexp_split_to_table(v_tekst,E'\n') l WHERE l=v_sig)<3 THEN
      RAISE EXCEPTION 'TEST_FAILED: register acl — % står ikke tre gange i db-rls.sql',v_sig;
    END IF;
    SELECT tekst INTO v_tekst FROM filer WHERE navn='verify';
    IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_tekst,E'\n') l WHERE l=v_sig) THEN
      RAISE EXCEPTION 'TEST_FAILED: register acl — % mangler i db-verify.sql',v_sig;
    END IF;
    SELECT tekst INTO v_tekst FROM filer WHERE navn='migr';
    IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_tekst,E'\n') l WHERE l=format('to_regprocedure(%L)',v_sig)) THEN
      RAISE EXCEPTION 'TEST_FAILED: register acl — % mangler i db-migrations.sql''s $public_red_revoke$',v_sig;
    END IF;
    -- R
    SELECT tekst INTO v_tekst FROM filer WHERE navn='r';
    IF position(format('"%s"',r.operation) IN v_tekst)=0
       OR position(format('"%s"',r.taellenoegle) IN v_tekst)=0
       OR position(format('call("%s", batch_id',r.operation) IN v_tekst)=0
       OR position(format('%s = {',r.operation) IN v_tekst)=0
       OR position(format('public.%s($1,$2,$3::jsonb)',r.writer) IN v_tekst)=0 THEN
      RAISE EXCEPTION 'TEST_FAILED: register R — % mangler i apply_reimport_helpers.R',r.operation;
    END IF;
  END LOOP;
  RAISE NOTICE 'OK register (% operationer)',(SELECT count(*) FROM register);
END $t$;
\echo OK register
ROLLBACK;
\endif

-- =====================================================================================================================
-- Gruppe struktur (Task 5): structure_create skriver en ny slægt (inactive), rodlinje, linjer, stamtavleskema, entries og
-- brorækker under en import. Fixture (import-kontrol/struktur-hjaelpere.sql): kilde med sekvens-id, profilerne
-- st-struktur og st-anden, importen testslaegt-st-import og en eksisterende person med person_external_id-linje 'IX' i
-- kilden. Writerne kaldes som ejer med redaktørens uid; app.creation_import_element sættes pr. element (pg_temp.writer).
-- De committede tilfælde (sammenlign.sql grøn, uberoert.sql UBEROERT_OK 0, samme TOTAL på to baser og byttet
-- tilhørsforhold) står i test-import-sammenligning.sh (struktur_*).
-- =====================================================================================================================
\if :g_struktur
BEGIN;
\ir reimport-writer-v2-bootstrap.sql
\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere() IS NULL AS km_klar \gset
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true) IS NOT NULL AS uid_sat \gset
\ir import-kontrol/syntetisk-hjaelpere.sql
\ir import-kontrol/struktur-hjaelpere.sql
SELECT pg_temp.st_fixture() IS NULL AS st_klar \gset
-- Fixturens fremmede rækker (personen, dens eksterne id og en eventuel karantænerække), før nogen writer kører.
CREATE TEMP TABLE st_foer ON COMMIT DROP AS
SELECT 'person' AS tabel, to_jsonb(p) AS raekke FROM public.person p WHERE p.id=current_setting('st.person')::bigint
UNION ALL SELECT 'person_external_id', to_jsonb(e) FROM public.person_external_id e WHERE e.person_id=current_setting('st.person')::bigint
UNION ALL SELECT 'slaegtsnavn_karantaene', to_jsonb(k) FROM public.slaegtsnavn_karantaene k;

-- opretter_slaegt_inaktiv: én batch med testslaegt-a (linjer I og II). Slægten er inactive; roden har source_id og kode
-- NULL, slaegtsnavn og slaegt_id; linjerne har batchens kilde, roden som forælder, slaegtsnavn NULL, slaegt_id og
-- canonical_label; skemaet (slægt, kilde, stamtavle) har en entry pr. linje (code = kode, label = canonical_label,
-- sort_order) og én canonical-brorække entry → linje.
DO $t$
DECLARE v_res jsonb; v_s public.slaegt%ROWTYPE; v_rod public.lineage%ROWTYPE; v_src bigint:=current_setting('st.source')::bigint;
  v_p jsonb:=pg_temp.st_payload('testslaegt-a');
BEGIN
  v_res:=pg_temp.st_koer('a1',v_p);
  PERFORM set_config('st.b_a1',current_setting('st.batch'),true);
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (kvittering)',v_res->>'status','oprettet');
  SELECT * INTO v_s FROM public.slaegt WHERE slug='testslaegt-a';
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (slægt)',
    jsonb_build_array(v_s.navn,v_s.sorteringsnavn,v_s.status)::text,'["Testslaegt-a", "testslaegt-a", "inactive"]');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (kvitteringens slægt)',v_res->>'slaegt_id',v_s.id::text);
  SELECT * INTO v_rod FROM public.lineage WHERE slaegt_id=v_s.id AND parent_lineage_id IS NULL;
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (rod)',
    jsonb_build_array(v_rod.source_id,v_rod.kode,v_rod.navn,v_rod.slaegtsnavn,v_rod.canonical_label)::text,
    '[null, null, "Testslaegt-a", "Testslaegt-a", null]');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (én rod)',
    (SELECT count(*) FROM public.lineage WHERE slaegt_id=v_s.id AND parent_lineage_id IS NULL)::text,'1');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (linjer)',
    (SELECT string_agg(format('%s|%s|%s|%s|%s',l.kode,l.navn,l.canonical_label,l.parent_lineage_id=v_rod.id,
                              coalesce(l.slaegtsnavn,'∅')),';' ORDER BY l.kode)
       FROM public.lineage l WHERE l.slaegt_id=v_s.id AND l.source_id=v_src),
    'I|testslaegt-a linje I|testslaegt-a I|t|∅;II|testslaegt-a linje II|testslaegt-a II|t|∅');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (alle linjer i slægten)',
    (SELECT count(*) FROM public.lineage WHERE slaegt_id=v_s.id)::text,'3');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (skema)',
    (SELECT string_agg(format('%s|%s|%s',sc.source_id=v_src,sc.kind,sc.label),';') FROM public.lineage_scheme sc
      WHERE sc.slaegt_id=v_s.id),'t|stamtavle|testslaegt-a stamtavle');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (entries og brorækker)',
    (SELECT string_agg(format('%s|%s|%s|%s|%s',e.code,e.label,e.sort_order,l.kode,b.relation_kind),';' ORDER BY e.sort_order)
       FROM public.lineage_scheme sc JOIN public.lineage_scheme_entry e ON e.scheme_id=sc.id
       JOIN public.lineage_scheme_entry_lineage b ON b.entry_id=e.id JOIN public.lineage l ON l.id=b.lineage_id
      WHERE sc.slaegt_id=v_s.id),
    'I|testslaegt-a I|1|I|canonical;II|testslaegt-a II|2|II|canonical');
  PERFORM pg_temp.forvent('opretter_slaegt_inaktiv (hændelsen)',
    (SELECT format('%s|%s|%s',e.operation,e.payload->'result_receipt'->>'status',e.payload-'result_receipt'=v_p)
       FROM private.reimport_event e WHERE e.batch_id=current_setting('st.b_a1')::uuid),'structure_create|oprettet|t');
END $t$;
\echo OK opretter_slaegt_inaktiv

-- kilde_fra_batch: skemaets og linjernes kilde er batchens kilde (ovenfor); et source_id i payloaden afvises, øverst og
-- inde i skema, slaegt og en linje, før noget skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-k'); v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.slaegt;
  PERFORM pg_temp.forvent('kilde_fra_batch (øverst)',
    pg_temp.st_fejl('k1',v_p||jsonb_build_object('source_id',current_setting('st.source')::bigint)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (skema)',
    pg_temp.st_fejl('k2',jsonb_set(v_p,'{skema,source_id}',to_jsonb(current_setting('st.source')::bigint))),
    'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (slaegt)',
    pg_temp.st_fejl('k3',jsonb_set(v_p,'{slaegt,source_id}','1'::jsonb)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (linje)',
    pg_temp.st_fejl('k4',jsonb_set(v_p,'{linjer,0,source_id}','1'::jsonb)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('kilde_fra_batch (intet skrevet)',(SELECT count(*) FROM public.slaegt)::text,v_n::text);
END $t$;
\echo OK kilde_fra_batch

-- finalize_taelling_groen: finalize tæller structure_create under sin tællenøgle (batch a1 ovenfor); batch-resultatet
-- (replay) godtager den finaliserede batch; to autoriserede strukturelementer med kun ét skrevet giver
-- REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH.
DO $t$
DECLARE v_fin jsonb:=current_setting('st.finalize')::jsonb; v_b uuid; v_p1 jsonb:=pg_temp.st_payload('testslaegt-f1',ARRAY['F1']);
  v_p2 jsonb:=pg_temp.st_payload('testslaegt-f2',ARRAY['F2']); v_err text:='OK'; v_auth uuid;
BEGIN
  PERFORM pg_temp.forvent('finalize_taelling_groen (status)',v_fin->>'status','finalized');
  PERFORM pg_temp.forvent('finalize_taelling_groen (tælling)',(v_fin->'counts')::text,
    '{"person_creates": 0, "source_evidence": 0, "structure_create": 1}');
  SELECT authorization_id INTO v_auth FROM private.reimport_batch WHERE id=current_setting('st.b_a1')::uuid;
  PERFORM pg_temp.forvent('finalize_taelling_groen (replay)',
    (public.red_reimport_batch_result(v_auth,current_setting('st.b_a1')::uuid)->>'status'),'finalized');
  BEGIN
    v_b:=pg_temp.st_batch('f',jsonb_build_object('person_creates',0,'source_evidence',0,'structure_create',2),
      jsonb_build_object(pg_temp.st_element(v_p1),v_p1,pg_temp.st_element(v_p2),v_p2));
    PERFORM pg_temp.writer(pg_temp.st_element(v_p1),format('SELECT public.red_apply_reimport_structure_create(%L,%L,%L::jsonb)::text',
                                                           v_b,pg_temp.st_element(v_p1),v_p1));
    PERFORM public.red_finalize_import_batch(v_b);
    RAISE EXCEPTION 'ST_INGEN_FEJL';
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM pg_temp.nulstil();
  PERFORM pg_temp.forvent('finalize_taelling_groen (mangler én)',v_err,'REIMPORT_WRITER_FINALIZE_COUNT_MISMATCH');
END $t$;
\echo OK finalize_taelling_groen

-- genkoersel_genbruger: samme payload i en ny batch: kvitteringen siger genbrugt med de samme id'er, intet skrives i
-- strukturtabellerne (batchens liste har kun audit-rækker), og finalize er grøn.
DO $t$
DECLARE v_res jsonb; v_foer jsonb; v_n_foer bigint; v_n_efter bigint;
BEGIN
  SELECT payload->'result_receipt' INTO v_foer FROM private.reimport_event WHERE batch_id=current_setting('st.b_a1')::uuid;
  SELECT (SELECT count(*) FROM public.slaegt)+(SELECT count(*) FROM public.lineage)+(SELECT count(*) FROM public.lineage_scheme)
        +(SELECT count(*) FROM public.lineage_scheme_entry)+(SELECT count(*) FROM public.lineage_scheme_entry_lineage) INTO v_n_foer;
  v_res:=pg_temp.st_koer('a2',pg_temp.st_payload('testslaegt-a'));
  SELECT (SELECT count(*) FROM public.slaegt)+(SELECT count(*) FROM public.lineage)+(SELECT count(*) FROM public.lineage_scheme)
        +(SELECT count(*) FROM public.lineage_scheme_entry)+(SELECT count(*) FROM public.lineage_scheme_entry_lineage) INTO v_n_efter;
  PERFORM pg_temp.forvent('genkoersel_genbruger (kvittering)',v_res->>'status','genbrugt');
  PERFORM pg_temp.forvent('genkoersel_genbruger (samme id''er)',(v_res-'status')::text,(v_foer-'status')::text);
  PERFORM pg_temp.forvent('genkoersel_genbruger (intet nyt)',v_n_efter::text,v_n_foer::text);
  PERFORM pg_temp.forvent('genkoersel_genbruger (kun audit på listen)',
    (SELECT string_agg(DISTINCT w.klasse,',') FROM private.creation_import_write w
      WHERE w.batch_id=current_setting('st.batch')::uuid),'audit');
  PERFORM pg_temp.forvent('genkoersel_genbruger (finalize)',current_setting('st.finalize')::jsonb->>'status','finalized');
END $t$;
\echo OK genkoersel_genbruger

-- drift_afvises: samme slug med andet indhold → STRUCTURE_DRIFT med feltet; intet skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-a');
BEGIN
  PERFORM pg_temp.forvent('drift_afvises (slægtens navn)',
    pg_temp.st_fejl('d1',jsonb_set(v_p,'{slaegt,navn}','"Testslaegt-a anden"')),'STRUCTURE_DRIFT: slaegt.navn');
  PERFORM pg_temp.forvent('drift_afvises (sorteringsnavn)',
    pg_temp.st_fejl('d2',jsonb_set(v_p,'{slaegt,sorteringsnavn}','"testslaegt-a anden"')),'STRUCTURE_DRIFT: slaegt.sorteringsnavn');
  PERFORM pg_temp.forvent('drift_afvises (rodens slægtsnavn)',
    pg_temp.st_fejl('d3',jsonb_set(v_p,'{rod,slaegtsnavn}','"Testslaegt-b"')),'STRUCTURE_DRIFT: rod');
  PERFORM pg_temp.forvent('drift_afvises (en linjes etiket)',
    pg_temp.st_fejl('d4',jsonb_set(v_p,'{linjer,1,canonical_label}','"anden etiket"')),'STRUCTURE_DRIFT: linjer');
  PERFORM pg_temp.forvent('drift_afvises (en linje mere)',
    pg_temp.st_fejl('d5',pg_temp.st_payload('testslaegt-a',ARRAY['I','II','III'])),'STRUCTURE_DRIFT: linjer');
  PERFORM pg_temp.forvent('drift_afvises (skemaets etiket)',
    pg_temp.st_fejl('d6',jsonb_set(v_p,'{skema,label}','"anden stamtavle"')),'STRUCTURE_DRIFT: skema');
  PERFORM pg_temp.forvent('drift_afvises (sort_order)',
    pg_temp.st_fejl('d7',jsonb_set(jsonb_set(v_p,'{linjer,0,sort_order}','5'),'{linjer,1,sort_order}','6')),
    'STRUCTURE_DRIFT: skema.entries');
END $t$;
\echo OK drift_afvises

-- kode_kollision_afvises: en ny slægt, hvis linjekode allerede findes som linje i kilden (I fra testslaegt-a) eller som en
-- eksisterende persons person_external_id.linje i kilden (fixturens 'IX'; udførelsens Ruling 14), afvises før noget
-- skrives (ellers regenererer trg_regen_from_lineage personens visning og karantænerække). Desuden: en rod, hvis
-- slægtsnavn allerede er en anden slægts rod (lineage_slaegtsrod_uidx), og en kode i en anden kilde er ingen kollision.
DO $t$
BEGIN
  PERFORM pg_temp.forvent('kode_kollision_afvises (linje i kilden)',
    pg_temp.st_fejl('c1',pg_temp.st_payload('testslaegt-c',ARRAY['I'])),'STRUCTURE_KODE_KOLLISION: I');
  PERFORM pg_temp.forvent('kode_kollision_afvises (person_external_id.linje)',
    pg_temp.st_fejl('c2',pg_temp.st_payload('testslaegt-c',ARRAY['VIII','IX'])),'STRUCTURE_KODE_KOLLISION: IX');
  PERFORM pg_temp.forvent('kode_kollision_afvises (rodens slægtsnavn)',
    pg_temp.st_fejl('c3',jsonb_set(pg_temp.st_payload('testslaegt-c',ARRAY['VIII']),'{rod,slaegtsnavn}','"Testslaegt-a"')),
    'STRUCTURE_ROD_KOLLISION');
  PERFORM pg_temp.forvent('kode_kollision_afvises (ingen slægt c)',
    (SELECT count(*) FROM public.slaegt WHERE slug='testslaegt-c')::text,'0');
END $t$;
\echo OK kode_kollision_afvises

-- Payloadens øvrige form, profilen, elementnøglen og autorisationen: afvist før noget skrives.
DO $t$
DECLARE v_p jsonb:=pg_temp.st_payload('testslaegt-v');
BEGIN
  PERFORM pg_temp.forvent('payload_lukket (ekstra nøgle)',pg_temp.st_fejl('v1',v_p||'{"note":"x"}'),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (manglende rod)',pg_temp.st_fejl('v2',v_p-'rod'),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (skema ikke stamtavle)',
    pg_temp.st_fejl('v3',jsonb_set(v_p,'{skema,kind}','"editorial"')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (slug)',
    pg_temp.st_fejl('v4',jsonb_set(v_p,'{slaegt,slug}','"Testslaegt V"')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (dobbelt kode)',
    pg_temp.st_fejl('v5',pg_temp.st_payload('testslaegt-v',ARRAY['V','V'])),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (dobbelt sort_order)',
    pg_temp.st_fejl('v6',jsonb_set(v_p,'{linjer,1,sort_order}','1')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (tom kode)',
    pg_temp.st_fejl('v7',jsonb_set(v_p,'{linjer,0,kode}','" "')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (sort_order ikke heltal)',
    pg_temp.st_fejl('v8',jsonb_set(v_p,'{linjer,0,sort_order}','1.5')),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('payload_lukket (elementnøgle)',
    pg_temp.st_fejl('v9',v_p,'structure-create:'||repeat('0',64)),'STRUCTURE_PAYLOAD_INVALID');
  PERFORM pg_temp.forvent('profil_ikke_struktur',pg_temp.st_fejl('v10',v_p,NULL,'st-anden'),'STRUCTURE_PROFILE_INVALID');
  PERFORM pg_temp.forvent('ikke_autoriseret',
    (SELECT pg_temp.st_fejl_uautoriseret('v11',v_p)),'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED');
  PERFORM pg_temp.forvent('payload_lukket (intet skrevet)',
    (SELECT count(*) FROM public.slaegt WHERE slug='testslaegt-v')::text,'0');
END $t$;
\echo OK payload_lukket

-- ingen_fremmed_aendring: fixturens fremmede rækker (personen med linjen IX, dens eksterne id og karantænerækkerne) er
-- uændrede efter alle kørsler, også de afviste; importens liste har ingen række med egen=false uden for audit, ingen
-- UPDATE eller DELETE uden for audit, og ingen række i en tabel uden for strukturtabellerne og hændelsesloggen. (Den
-- committede version med uberoert.sql og UBEROERT_OK 0: test-import-sammenligning.sh, struktur_ingen_fremmed_aendring.)
DO $t$
BEGIN
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (fremmede rækker)',
    (WITH efter AS (
       SELECT 'person' AS tabel, to_jsonb(p) AS raekke FROM public.person p WHERE p.id=current_setting('st.person')::bigint
       UNION ALL SELECT 'person_external_id', to_jsonb(e) FROM public.person_external_id e
                  WHERE e.person_id=current_setting('st.person')::bigint
       UNION ALL SELECT 'slaegtsnavn_karantaene', to_jsonb(k) FROM public.slaegtsnavn_karantaene k)
     SELECT count(*) FROM ((SELECT * FROM st_foer EXCEPT ALL SELECT * FROM efter)
                           UNION ALL (SELECT * FROM efter EXCEPT ALL SELECT * FROM st_foer)) x)::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (personen findes)',
    (SELECT count(*) FROM st_foer WHERE tabel IN ('person','person_external_id'))::text,'2');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (listen)',
    (SELECT count(*) FROM private.creation_import_write w
      LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=w.tabel
     WHERE w.import_id=current_setting('st.import')::uuid AND k.klasse IS DISTINCT FROM 'audit'
       AND (NOT w.egen OR w.op<>'INSERT'))::text,'0');
  PERFORM pg_temp.forvent('ingen_fremmed_aendring (tabellerne)',
    (SELECT string_agg(DISTINCT w.tabel COLLATE "C",',' ORDER BY w.tabel COLLATE "C") FROM private.creation_import_write w
      WHERE w.import_id=current_setting('st.import')::uuid),
    'lineage,lineage_scheme,lineage_scheme_entry,lineage_scheme_entry_lineage,private.reimport_authorization,private.reimport_batch,private.reimport_event,slaegt');
END $t$;
\echo OK ingen_fremmed_aendring

-- under_import_groen: batch a1's liste (begin → writer → finalize): præcis strukturens rækker med klassen skelet (1 slægt,
-- 3 linjer, 1 skema, 2 entries, 2 brorækker), hændelsen som audit, elementmærket på strukturens rækker, en efterbilled-sha
-- på hver nøgle, kontrollen (regel 1) grøn og importens status delvist skrevet. (sammenlign.sql grøn på en committet
-- import: test-import-sammenligning.sh, struktur_under_import_groen.)
DO $t$
DECLARE v_b uuid:=current_setting('st.b_a1')::uuid;
BEGIN
  PERFORM pg_temp.forvent('under_import_groen (skrivelisten)',
    (SELECT string_agg(format('%s:%s:%s',x.tabel,x.klasse,x.n),',' ORDER BY x.tabel COLLATE "C") FROM
      (SELECT w.tabel,w.klasse,count(*) n FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.op='INSERT'
        GROUP BY w.tabel,w.klasse) x),
    'lineage:skelet:3,lineage_scheme:skelet:1,lineage_scheme_entry:skelet:2,lineage_scheme_entry_lineage:skelet:2,'
    'private.reimport_batch:audit:1,private.reimport_event:audit:1,slaegt:skelet:1');
  PERFORM pg_temp.forvent('under_import_groen (elementmærket)',
    (SELECT string_agg(DISTINCT w.element_id,',') FROM private.creation_import_write w WHERE w.batch_id=v_b AND w.klasse='skelet'),
    pg_temp.st_element(pg_temp.st_payload('testslaegt-a')));
  PERFORM pg_temp.forvent('under_import_groen (efterbilleder)',
    (SELECT count(*) FROM (SELECT DISTINCT ON (w.tabel,w.pk) w.after_sha256 FROM private.creation_import_write w
       WHERE w.batch_id=v_b ORDER BY w.tabel,w.pk,w.seq DESC) x WHERE x.after_sha256 IS NULL)::text,'0');
  PERFORM private.creation_import_kontroller(v_b);
  PERFORM pg_temp.forvent('under_import_groen (importstatus)',
    (SELECT status FROM private.creation_import WHERE id=current_setting('st.import')::uuid),'delvist skrevet');
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret IMMEDIATE;
  SET CONSTRAINTS private.trg_creation_import_batch_finaliseret DEFERRED;
END $t$;
\echo OK under_import_groen

-- rolle_afvist: en ikke-redaktør afvises af wrapperen (REIMPORT_WRITER_ROLE_FORBIDDEN), før batchen slås op.
DO $t$
DECLARE v_err text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca02',true);
  BEGIN
    PERFORM public.red_apply_reimport_structure_create(gen_random_uuid(),'structure-create:x','{}'::jsonb);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM;
  END;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  PERFORM pg_temp.forvent('rolle_afvist (medlem)',v_err,'REIMPORT_WRITER_ROLE_FORBIDDEN');
END $t$;
\echo OK rolle_afvist
ROLLBACK;
\endif
