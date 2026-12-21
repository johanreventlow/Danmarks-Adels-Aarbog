-- 7b L1b-rester: FORTRYD DDL-blokken `import-l1b-rester` (db-migrations.sql). Bringer kataloget tilbage til prods stand efter
-- blokken import-fortryd-l1b (a76db943, PR #732) for alt, blokken rører: de tre fremmednøgleindeks og vinduets kandidatindeks
-- (ix_change_event_vindue) droppes, private.import_godkendelse_tillaeg droppes, og private.import_fortryd_saet(uuid),
-- private.import_vindue_vurder(uuid,boolean), public.red_apply_reimport_import_godkendelse(uuid,text,jsonb), private.check_import_regel(...) og
-- public.red_apply_reimport_identity_rule(uuid,text,jsonb) genskabes med basens kroppe (kun v2 af børneklausulen i fortrydelsessættet; det gamle
-- vindueopslag; godkendelsen uden tillægsgrenen; de to identitetswritere uden K2). CREATE OR REPLACE bevarer ACL.
-- Allerede skrevne tillægsrækker (private.creation_import_disposition) står tilbage som gyldige dispositioner; de er skelet og skader intet.
-- Afprøvet af tests/sql/test-import-l1b-rester-upgrade.sh (base + blok + fortryd = basens katalog; anden fortryd afvist; blokken igen = frisk).
--
-- RÆKKEFØLGE: denne fil køres FØR 2026-12-20-7b-l1b-import-ddl-fortryd.sql (L1b-tilbagerulningen). Den pinner de gamle kroppe af
-- import_fortryd_saet, import_vindue_vurder, red_apply_reimport_import_godkendelse, check_import_regel og red_apply_reimport_identity_rule og kender ikke det nye indeks og den nye funktion, så efter
-- rester-blokken stopper den med L1B_DDL_FORTRYD_DRIFT, indtil denne fil er kørt.
--
-- Kørsel: ÉN transaktion, kun efter projektejerens ja: psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql
-- Rører ingen data. Allerede fortrudte importer mister ikke noget; en fremtidig fortrydelse efter filen efterlader igen v1 (proposed) af
-- børneklausulen. Bagefter er verify-enheden `import-l1b-rester` RØD (»mangler«); enhederne import-fortryd-l1b og import-rygrad-l1b pinner ikke længere de tre funktioner og er uændret grønne.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   L1B_RESTER_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion (psql -1)
--   L1B_RESTER_FORTRYD_TILSTAND     blokken er ikke i basen (et indeks mangler, eller en funktionskrop er ikke blokkens), eller fortryd er kørt
--   L1B_RESTER_FORTRYD_SLUT         slutkontrollen finder ikke basens funktionskroppe
SET LOCAL l1b_rester.ddl_fortryd = 'i_transaktion';
DO $l1b_rester_fortryd_transaktion$
BEGIN
  IF current_setting('l1b_rester.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';

-- Fortryd/slet-låsen eksklusivt (fortrydelser og sletninger tager den delt), så ingen fortrydelse kører med den gamle eller nye krop midt i.
SELECT pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet', 0));

DO $l1b_rester_fortryd_vagt$
BEGIN
  IF to_regclass('private.creation_import_source_id_idx') IS NULL
     OR to_regclass('private.creation_import_fortrydelse_batch_idx') IS NULL
     OR to_regclass('private.creation_import_udskudt_interpretation_id_idx') IS NULL
     OR to_regclass('public.ix_change_event_vindue') IS NULL
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_saet(uuid)')
                     AND md5(prosrc) = 'd3997b291117550b44d1aeb9a6eaa4c4')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_vindue_vurder(uuid,boolean)')
                     AND md5(prosrc) = '3fee692973ce92cd6bea1ebbd280289d')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)')
                     AND md5(prosrc) = 'a00a9d7ac052a831fb3463476ee33877')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.check_import_regel(uuid,bigint,integer,text,jsonb)')
                     AND md5(prosrc) = 'e40d1abb20c63baf95996bcc5dff78bb')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_identity_rule(uuid,text,jsonb)')
                     AND md5(prosrc) = '4fae6949eafd987069a6f15efde4a42c')
     OR to_regprocedure('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_TILSTAND: blokken import-l1b-rester er ikke (uændret) i basen — intet fortrudt' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_vagt$;

DROP INDEX private.creation_import_source_id_idx;
DROP INDEX private.creation_import_fortrydelse_batch_idx;
DROP INDEX private.creation_import_udskudt_interpretation_id_idx;
DROP INDEX public.ix_change_event_vindue;

-- Basens vindueopslag (a76db943): læser hele intervallet i change_event og kalder personfunktionen pr. række.
CREATE OR REPLACE FUNCTION private.import_vindue_vurder(p_import_id uuid, p_fra_temp boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC' AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_t0 timestamptz; v_lav bigint; v_hoej bigint; v_noegler text[]; v_tabeller text[]; v_personer bigint[];
  v_vaek boolean; v_hit record; v_hit2 record; v_frem_t timestamptz; v_frist timestamptz; v_detalje jsonb:='{}'::jsonb;
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_FORTRYD_IMPORT_UKENDT'; END IF;
  IF v_import.vindue_lukket_at IS NOT NULL THEN
    RETURN jsonb_build_object('lukket',true,'grund',v_import.vindue_lukket_grund,'tidspunkt',v_import.vindue_lukket_at,'registreret',true);
  END IF;
  SELECT NULL::timestamptz AS t,NULL::bigint AS cs_id,NULL::text AS tabel INTO v_hit;
  SELECT NULL::timestamptz AS t,NULL::bigint AS cs_id INTO v_hit2;
  -- Sættets nøgler (offentlige tabeller, hvor change_event findes) og om en række i sættet er væk (en purge udefra: den skriver intet change_set).
  EXECUTE format('SELECT coalesce(array_agg(s.tabel||%L||s.pk::text) FILTER (WHERE s.tabel NOT LIKE %L),%L::text[]),
                         coalesce(array_agg(DISTINCT s.tabel) FILTER (WHERE s.tabel NOT LIKE %L),%L::text[]),
                         coalesce(bool_or(s.raekke IS NULL AND s.tabel NOT IN (%L,%L)),false)
                    FROM %s s','|','private.%','{}','private.%','{}','text_mention','slaegtsnavn_karantaene',
                 CASE WHEN p_fra_temp THEN 'pg_temp.ik_saet' ELSE 'private.import_fortryd_saet($1)' END)
    INTO v_noegler,v_tabeller,v_vaek USING p_import_id;
  v_personer:=private.import_personer(p_import_id);
  -- Fristen: 14 dage efter første publicering, også mens importen er skjult. Den beregnes FØR opslagene, fordi den begrænser dem opad: en
  -- fremmed ændring efter fristen kan ikke ændre udfaldet (grunden er 14_dage, hvad den end finder), så change_event læses kun frem til fristen.
  IF v_import.publiceret_at IS NOT NULL AND v_import.publiceret_at+interval '14 days'<=clock_timestamp() THEN
    v_frist:=v_import.publiceret_at+interval '14 days';
    SELECT max(cs.id) INTO v_hoej FROM public.change_set cs WHERE cs.created_at<v_frist;
  END IF;
  -- Nedre grænse for opslaget i change_set-id (B60). Ankeret er det LAVESTE change_set.id, hvis created_at ligger højst en time før importens
  -- første skrivning i den NUVÆRENDE kørsel (en genåbnet import har sine egne skrivninger fra den nye kørsel; kørsel 1's rækker er slettet af
  -- fortrydelsen). Planens »importens første egne change_set« er ikke et brugbart anker: begynder importen med batches, der ikke skriver
  -- et change_set (poster uden narrativ), ligger en redaktørs rettelse før det første egne sæt og ville blive overset. change_set.created_at er
  -- now() ved transaktionens begyndelse, skrivelistens created_at er clock_timestamp() på skrivetidspunktet, så sættet kan være ældre end
  -- skrivningen med hele transaktionens levetid; en time dækker det rigeligt (PostgREST's statement_timeout på 2 minutter gør en åben
  -- transaktion over en time umulig via API'et). change_set har ikke indeks på created_at, men tabellen er lille; change_event gennemsøges
  -- kun fra grænsen via indekset (change_set_id, seq).
  SELECT min(w.created_at) INTO v_t0 FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
   WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel;
  IF v_t0 IS NOT NULL THEN
    SELECT min(cs.id) INTO v_lav FROM public.change_set cs WHERE cs.created_at>=v_t0-interval '1 hour';
  END IF;
  IF v_lav IS NOT NULL AND (v_frist IS NULL OR v_hoej IS NOT NULL) THEN
    -- En fremmed change_event på en række i sættet, eller på en række, der hører til en af importens personer (et faktum, en relation, et
    -- medlemskab ...). Importens egne sæt (INSERT på change_set på skrivelisten, også skjulets reversaler) tæller ikke.
    SELECT cs.created_at AS t,ce.change_set_id AS cs_id,ce.tabel AS tabel INTO v_hit
      FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
     WHERE ce.change_set_id>=v_lav AND (v_hoej IS NULL OR ce.change_set_id<=v_hoej) AND (v_frist IS NULL OR cs.created_at<v_frist)
       AND ce.tabel=ANY(v_tabeller||private.import_vindue_persontabeller())
       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=p_import_id AND w.tabel='change_set' AND w.op='INSERT'
                          AND w.pk=jsonb_build_object('id',ce.change_set_id))
       AND ((ce.tabel||'|'||coalesce(private.creation_import_pk(ce.tabel,coalesce(ce.efter,ce.foer))::text,'')) = ANY(v_noegler)
            OR (ce.tabel=ANY(private.import_vindue_persontabeller())
                AND v_personer && private.import_fortryd_personer(ce.tabel,coalesce(ce.efter,ce.foer))))
     ORDER BY cs.created_at,ce.change_set_id LIMIT 1;
    -- En redaktørs narrativfortrydelse (eller anden publiceringshændelse) på en af importens narrativer under et sæt, importen ikke ejer.
    SELECT cs.created_at AS t,e.change_set_id AS cs_id INTO v_hit2
      FROM private.narrative_publication_event e JOIN public.change_set cs ON cs.id=e.change_set_id
     WHERE e.change_set_id>=v_lav AND (v_hoej IS NULL OR e.change_set_id<=v_hoej) AND (v_frist IS NULL OR cs.created_at<v_frist)
       AND e.narrative_id IN (SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
                               WHERE w.import_id=p_import_id AND w.tabel='narrative' AND w.op='INSERT')
       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=p_import_id AND w.tabel='change_set' AND w.op='INSERT'
                          AND w.pk=jsonb_build_object('id',e.change_set_id))
     ORDER BY cs.created_at,e.change_set_id LIMIT 1;
  END IF;
  v_frem_t:=least(v_hit.t,v_hit2.t,CASE WHEN v_vaek THEN clock_timestamp() END);
  IF v_hit.cs_id IS NOT NULL THEN v_detalje:=jsonb_build_object('change_set_id',v_hit.cs_id,'tabel',v_hit.tabel);
  ELSIF v_hit2.cs_id IS NOT NULL THEN v_detalje:=jsonb_build_object('change_set_id',v_hit2.cs_id,'tabel','private.narrative_publication_event');
  ELSIF v_vaek THEN v_detalje:=jsonb_build_object('raekke_vaek',true);
  END IF;
  IF v_frem_t IS NULL AND v_frist IS NULL THEN
    RETURN jsonb_build_object('lukket',false,'registreret',false);
  END IF;
  IF v_frist IS NOT NULL AND (v_frem_t IS NULL OR v_frist<v_frem_t) THEN
    RETURN jsonb_build_object('lukket',true,'grund','14_dage','tidspunkt',v_frist,'registreret',false,'detalje',jsonb_build_object('publiceret_at',v_import.publiceret_at));
  END IF;
  RETURN jsonb_build_object('lukket',true,'grund','fremmed_aendring','tidspunkt',v_frem_t,'registreret',false,'detalje',v_detalje);
END $$;

-- Basens godkendelsesskriver uden tillægsgrenen (a76db943); tillægsfunktionen droppes bagefter, så grenen aldrig peger på en manglende funktion.
CREATE OR REPLACE FUNCTION public.red_apply_reimport_import_godkendelse(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_actor uuid; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE;
  v_s3 jsonb; v_manifest jsonb; v_disposition jsonb; v_batch_ids uuid[]:='{}'; v_krav uuid[];
  v_text text; v_batch_id uuid; v_text_sha text; v_payload_sha text; v_person_id bigint; v_receipt jsonb;
  v_status text:='oprettet'; v_existing_event record;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Begin holder importrækken låst indtil finalize. Kræv den samme transaktion og aktiv fangst.
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_ISOLATION';
  END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^import-godkendelse:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR p_payload-ARRAY['s3_pakke_sha256','afgoerelse_sha256','s3_manifester','dispositioner']<>'{}'::jsonb
     OR jsonb_typeof(p_payload->'s3_pakke_sha256') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'s3_pakke_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'afgoerelse_sha256') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'afgoerelse_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'s3_manifester') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_payload->'dispositioner') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG';
  END IF;

  -- S3 har skeletklasse. Dens finaliserede batches i importen er også S3-grundlaget i efterfølgende kørsler.
  SELECT array_agg(s3.id ORDER BY s3.id) INTO v_krav
    FROM (SELECT b.id FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
           WHERE c.import_id=v_import.id AND c.import_finaliseret AND b.status='finalized'
             AND b.expected_counts ? 'interpretation_proposals'
           ORDER BY b.id FOR SHARE OF b) s3;
  FOR v_s3 IN SELECT value FROM jsonb_array_elements(p_payload->'s3_manifester') LOOP
    IF jsonb_typeof(v_s3) IS DISTINCT FROM 'object' OR v_s3-ARRAY['batch_id','manifest_text']<>'{}'::jsonb
       OR coalesce(v_s3->>'batch_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       OR jsonb_typeof(v_s3->'manifest_text') IS DISTINCT FROM 'string' THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG';
    END IF;
    v_batch_id:=(v_s3->>'batch_id')::uuid;
    IF (v_batch_id=ANY(v_krav)) IS DISTINCT FROM true OR v_batch_id=ANY(v_batch_ids) THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_S3_BATCHSAET';
    END IF;
    v_batch_ids:=array_append(v_batch_ids,v_batch_id);
    SELECT a.manifest_text_sha256 INTO v_text_sha
      FROM private.reimport_batch b JOIN private.reimport_authorization a ON a.id=b.authorization_id
     WHERE b.id=v_batch_id AND a.status='consumed' AND a.manifest_sha256=b.manifest_sha256
       AND a.import_metadata->>'import_id'=v_import.id::text;
    v_text:=v_s3->>'manifest_text';
    IF v_text_sha IS DISTINCT FROM encode(sha256(convert_to(v_text,'UTF8')),'hex') THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_MANIFESTHASH';
    END IF;
    -- Den samme tekst var gyldig JSON ved udstedelsen af batchens autorisation.
    v_manifest:=v_text::jsonb;
    IF (v_manifest#>>'{import,package_sha256}') IS DISTINCT FROM p_payload->>'s3_pakke_sha256' THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAKKESHA';
    END IF;
  END LOOP;
  SELECT array_agg(id ORDER BY id) INTO v_batch_ids FROM unnest(v_batch_ids) ids(id);
  IF v_krav IS NULL OR v_batch_ids IS DISTINCT FROM v_krav THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_S3_BATCHSAET';
  END IF;

  v_payload_sha:=encode(sha256(convert_to(p_payload::text,'UTF8')),'hex');
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse
   WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF FOUND THEN
    IF v_godkendelse.payload_sha256 IS DISTINCT FROM v_payload_sha THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT';
    END IF;
    v_status:='genkoersel_genbruger';
  ELSE
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d
                GROUP BY d->>'art',d->>'noegle' HAVING count(*)>1) THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
    END IF;
    INSERT INTO private.creation_import_godkendelse(
      import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
    VALUES (v_import.id,v_import.koersel,p_payload->>'s3_pakke_sha256',p_payload->>'afgoerelse_sha256',v_batch_ids,v_payload_sha);
    FOR v_disposition IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
      IF jsonb_typeof(v_disposition) IS DISTINCT FROM 'object'
         OR v_disposition-ARRAY['art','noegle','vaerdi','person_id']<>'{}'::jsonb
         OR coalesce(v_disposition->>'art','') NOT IN ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag')
         OR jsonb_typeof(v_disposition->'noegle') IS DISTINCT FROM 'string'
         OR coalesce(btrim(v_disposition->>'noegle'),'')='' OR btrim(v_disposition->>'noegle') ~* '^([+-]?[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'
         OR jsonb_typeof(v_disposition->'vaerdi') IS DISTINCT FROM 'object'
         OR jsonb_path_exists(v_disposition->'vaerdi',
           'strict $.** ? (@.type() == "object").keyvalue() ? (@.key like_regex "(^|_)ids?$" flag "i")')
         OR jsonb_path_exists(v_disposition->'vaerdi',
           'strict $.** ? (@.type() == "string" && @ like_regex "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$" flag "i")')
         OR (v_disposition ? 'person_id' AND (v_disposition->>'art' NOT IN ('identitet','prod_person')
              OR jsonb_typeof(v_disposition->'person_id') IS DISTINCT FROM 'number'
              OR coalesce(v_disposition->>'person_id','') !~ '^-?[0-9]{1,19}$'
              OR (v_disposition->>'person_id')::numeric NOT BETWEEN -9223372036854775808 AND 9223372036854775807))
         -- C-I2: formen for art identitet er lukket; S5's oprettelsesgate læser grundlag/klynge/oprettelsespost herfra.
         OR (v_disposition->>'art'='identitet'
          AND (coalesce(v_disposition->'vaerdi'->>'grundlag','') NOT IN ('ny_person','klynge','kort_samme')
            OR (v_disposition->'vaerdi'->>'grundlag'='klynge'
              AND (jsonb_typeof(v_disposition->'vaerdi'->'klynge') IS DISTINCT FROM 'string'
                OR jsonb_typeof(v_disposition->'vaerdi'->'oprettelsespost') IS DISTINCT FROM 'string'
                OR btrim(v_disposition->'vaerdi'->>'klynge')='' OR btrim(v_disposition->'vaerdi'->>'oprettelsespost')='')))) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
      END IF;
      -- B36a: formerne for hovedpost og aegteskab er lukkede (grunden står i vaerdi; ingen dispositionswriter).
      IF (v_disposition->>'art'='foraeldre_par' AND private.foraeldre_par_vaerdi_ok(v_disposition->'vaerdi') IS NOT TRUE)
         OR (v_disposition->>'art'='hovedpost'
          AND v_disposition->'vaerdi' NOT IN ('{"grund":"ikke_oprettet"}'::jsonb,'{"grund":"prod_person"}'::jsonb))
         OR (v_disposition->>'art'='aegteskab'
          AND ((v_disposition->>'noegle' !~ '^klausul:'
                AND (v_disposition->'vaerdi'='{"valg":"familie"}'::jsonb
                   OR ((v_disposition->'vaerdi')-ARRAY['valg','grund']='{}'::jsonb AND v_disposition->'vaerdi'->>'valg'='disposition'
                       AND jsonb_typeof(v_disposition->'vaerdi'->'grund')='string'
                       AND v_disposition->'vaerdi'->>'grund' IN ('nn','uden_navn','ikke_oprettet','prod_person','hovedpost_ikke_oprettet'))))
               -- B36g: klausuldispositionen, nøglen klausul:<occurrence_key>; daekker er et heltal >= 1 (gaten afkorter den til
               -- forekomstens frie markører, B36j; godkendelsen kender ikke antallet).
               OR (v_disposition->>'noegle' ~ '^klausul:.+$'
                AND ((v_disposition->'vaerdi')-ARRAY['valg','grund','daekker'])='{}'::jsonb AND v_disposition->'vaerdi'->>'valg'='klausul'
                AND jsonb_typeof(v_disposition->'vaerdi'->'grund')='string'
                AND v_disposition->'vaerdi'->>'grund' IN ('ikke_aegteskab','overset_godkendt')
                AND jsonb_typeof(v_disposition->'vaerdi'->'daekker')='number' AND (v_disposition->'vaerdi'->>'daekker') ~ '^[0-9]{1,6}$'
                AND (v_disposition->'vaerdi'->>'daekker')::integer>=1)) IS NOT TRUE) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
      END IF;
      v_person_id:=(v_disposition->>'person_id')::bigint;
      IF v_person_id IS NOT NULL THEN
        -- Læs den offentlige person og stabilisér referencen mod samtidig purge.
        PERFORM 1 FROM public.person WHERE id=v_person_id FOR SHARE;
        IF NOT FOUND OR NOT public.person_offentlig(v_person_id) THEN
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
        END IF;
      END IF;
      INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
      VALUES (v_import.id,v_import.koersel,v_disposition->>'art',v_disposition->>'noegle',v_disposition->'vaerdi',
              v_person_id,p_payload->>'s3_pakke_sha256',v_actor);
    END LOOP;
  END IF;

  v_receipt:=jsonb_build_object('status',v_status,'import_id',v_import.id,'koersel',v_import.koersel,
    's3_pakke_sha256',p_payload->>'s3_pakke_sha256','afgoerelse_sha256',p_payload->>'afgoerelse_sha256');
  SELECT operation,payload INTO v_existing_event FROM private.reimport_event
   WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_existing_event.operation IS DISTINCT FROM 'import_godkendelse'
       OR v_existing_event.payload->>'authorized_payload_sha256' IS DISTINCT FROM v_payload_sha THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT';
    END IF;
    RETURN v_receipt;
  END IF;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'import_godkendelse',
    jsonb_build_object('authorized_payload_sha256',v_payload_sha,'result_receipt',v_receipt),
    private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
-- Basens identitetswritere uden K2 (a76db943).
CREATE OR REPLACE FUNCTION private.check_import_regel(p_source_persona_id uuid,p_canonical_person_id bigint,
  p_expected_version integer,p_decision_status text,p_evidence jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_grundlag text; v_batch text; v_import private.creation_import%ROWTYPE; v_persona private.source_persona%ROWTYPE;
  v_pakke text; v_disp private.creation_import_disposition%ROWTYPE; v_op private.creation_import_disposition%ROWTYPE;
  v_noegler text[];
BEGIN
  v_grundlag:=CASE WHEN jsonb_typeof(p_evidence->'grundlag')='string' THEN p_evidence->>'grundlag' END;
  v_batch:=CASE WHEN jsonb_typeof(p_evidence->'batch_id')='string' THEN p_evidence->>'batch_id' END;
  v_noegler:=ARRAY['batch_id','grundlag',coalesce(CASE v_grundlag WHEN 'klynge' THEN 'klynge' WHEN 'kort_samme' THEN 'noegle' END,'?'),'rule','rule_version'];
  IF p_decision_status IS DISTINCT FROM 'accepted' OR p_expected_version IS DISTINCT FROM 0 OR p_canonical_person_id IS NULL
     OR v_grundlag IS NULL OR v_grundlag NOT IN ('klynge','kort_samme')
     OR ARRAY(SELECT k FROM jsonb_object_keys(p_evidence) k ORDER BY k COLLATE "C")
        IS DISTINCT FROM v_noegler
     OR p_evidence->'rule' IS DISTINCT FROM '"import-klynge-v1"'::jsonb
     OR p_evidence->'rule_version' IS DISTINCT FROM '1'::jsonb
     OR v_batch IS NULL OR v_batch !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR current_setting('app.creation_import_batch',true) IS DISTINCT FROM v_batch
     OR (v_grundlag='klynge' AND (jsonb_typeof(p_evidence->'klynge') IS DISTINCT FROM 'string'
                                  OR (p_evidence->>'klynge') !~ '^[0-9a-f]{64}$'))
     OR (v_grundlag='kort_samme' AND (jsonb_typeof(p_evidence->'noegle') IS DISTINCT FROM 'string'
                                      OR btrim(p_evidence->>'noegle')='')) THEN
    RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
  END IF;
  -- En åben importbatch, begyndt i denne transaktion, og den nuværende kørsels godkendelse.
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=v_batch::uuid AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  SELECT g.s3_pakke_sha256 INTO v_pakke FROM private.creation_import_godkendelse g
   WHERE g.import_id=v_import.id AND g.koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  -- Personaen er importens egen (INSERT på skrivelisten, også under S2b), og afgørelsen for den står i B2-tabellen (B8).
  SELECT * INTO v_persona FROM private.source_persona WHERE id=p_source_persona_id;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                               WHERE w.import_id=v_import.id AND w.tabel='private.source_persona' AND w.op='INSERT'
                                 AND w.pk=jsonb_build_object('id',p_source_persona_id)) THEN
    RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
  END IF;
  SELECT d.* INTO v_disp FROM private.creation_import_disposition d
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_persona.persona_key
     AND d.pakke_sha256=v_pakke;
  IF NOT FOUND OR v_disp.vaerdi->>'grundlag' IS DISTINCT FROM v_grundlag THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  IF v_grundlag='klynge' THEN
    -- Medlemmet peger på en anden oprettelsespost (aldrig sig selv); samme klynge hos begge rækker.
    IF v_disp.person_id IS NOT NULL OR v_disp.vaerdi->>'klynge' IS DISTINCT FROM p_evidence->>'klynge'
       OR coalesce(v_disp.vaerdi->>'oprettelsespost','')='' OR v_disp.vaerdi->>'oprettelsespost'=v_persona.persona_key THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
    SELECT d.* INTO v_op FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_disp.vaerdi->>'oprettelsespost'
       AND d.pakke_sha256=v_pakke;
    IF NOT FOUND OR v_op.person_id IS NOT NULL OR v_op.vaerdi->>'grundlag' IS DISTINCT FROM 'klynge'
       OR v_op.vaerdi->>'klynge' IS DISTINCT FROM p_evidence->>'klynge'
       OR v_op.vaerdi->>'oprettelsespost' IS DISTINCT FROM v_op.noegle THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
    -- Personen er den, S5 oprettede til oprettelsesposten i denne import (en person_from_persona-hændelse for den persona, med
    -- personen som resultat; oprettelsesposten har en accepteret identitet på den), og den står som INSERT på skrivelisten.
    IF NOT EXISTS (SELECT 1 FROM private.source_persona o JOIN private.source_persona_identity oi ON oi.source_persona_id=o.id
                    WHERE o.source_id=v_persona.source_id AND o.persona_key=v_op.noegle AND oi.decision_status='accepted'
                      AND oi.canonical_person_id=p_canonical_person_id
                      AND EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb
                                    ON cb.batch_id=e.batch_id AND cb.import_id=v_import.id
                                   WHERE e.operation='person_from_persona' AND e.canonical_person_id=p_canonical_person_id
                                     AND e.payload->>'source_persona_id'=o.id::text))
       OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                       WHERE w.import_id=v_import.id AND w.tabel='person' AND w.op='INSERT'
                         AND w.pk=jsonb_build_object('id',p_canonical_person_id))
       OR NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_canonical_person_id) THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
  ELSE
    -- kort_samme: en offentlig person, ikke importens egen, og den, afgørelsen udpeger.
    IF v_disp.person_id IS DISTINCT FROM p_canonical_person_id OR p_evidence->>'noegle' IS DISTINCT FROM v_persona.persona_key
       OR NOT public.person_offentlig(p_canonical_person_id)
       OR EXISTS (SELECT 1 FROM private.creation_import_write w
                   WHERE w.import_id=v_import.id AND w.tabel='person' AND w.op='INSERT'
                     AND w.pk=jsonb_build_object('id',p_canonical_person_id)) THEN
      RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID';
    END IF;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.red_apply_reimport_identity_rule(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_persona private.source_persona%ROWTYPE; v_grundlag text; v_disp private.creation_import_disposition%ROWTYPE;
  v_op private.creation_import_disposition%ROWTYPE; v_oprettelsesposten uuid; v_person bigint;
  v_ident private.source_persona_identity%ROWTYPE; v_version integer; v_status text; v_evidence jsonb; v_receipt jsonb;
  v_noegler text[]; v_evnoegle text;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'IDENTITY_RULE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN
    RAISE EXCEPTION 'IDENTITY_RULE_ISOLATION';
  END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^identity-rule:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Lukket payload (R8d): grundlaget afgør nøglesættet. ny_person og alt andet end klynge/kort_samme er ikke en regel (R8a).
  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' OR jsonb_typeof(p_payload->'grundlag') IS DISTINCT FROM 'string' THEN
    RAISE EXCEPTION 'IDENTITY_RULE_PAYLOAD_UGYLDIG';
  END IF;
  v_grundlag:=p_payload->>'grundlag';
  IF v_grundlag NOT IN ('klynge','kort_samme') THEN RAISE EXCEPTION 'IMPORT_REGEL_ORIGIN_INVALID'; END IF;
  IF v_grundlag='klynge' THEN v_noegler:=ARRAY['grundlag','identitet_version','klynge','rule','source_id','source_persona_id'];
  ELSE v_noegler:=ARRAY['grundlag','identitet_version','noegle','person_id','rule','source_id','source_persona_id']; END IF;
  v_evnoegle:=CASE v_grundlag WHEN 'klynge' THEN 'klynge' ELSE 'noegle' END;
  IF ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")
       IS DISTINCT FROM v_noegler
     OR p_payload->'rule' IS DISTINCT FROM '"import-klynge-v1"'::jsonb
     OR jsonb_typeof(p_payload->'source_id') IS DISTINCT FROM 'number'
     OR (p_payload->>'source_id') !~ '^-?[0-9]{1,18}$'
     OR (p_payload->>'source_id')::bigint IS DISTINCT FROM v_batch.source_id
     OR jsonb_typeof(p_payload->'source_persona_id') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'source_persona_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR jsonb_typeof(p_payload->'identitet_version') IS DISTINCT FROM 'number'
     OR (p_payload->>'identitet_version') !~ '^[0-9]{1,9}$'
     OR (v_grundlag='klynge' AND (jsonb_typeof(p_payload->'klynge') IS DISTINCT FROM 'string'
                                  OR (p_payload->>'klynge') !~ '^[0-9a-f]{64}$'))
     OR (v_grundlag='kort_samme' AND (jsonb_typeof(p_payload->'noegle') IS DISTINCT FROM 'string' OR btrim(p_payload->>'noegle')=''
                                      OR jsonb_typeof(p_payload->'person_id') IS DISTINCT FROM 'number'
                                      OR (p_payload->>'person_id') !~ '^-?[0-9]{1,18}$')) THEN
    RAISE EXCEPTION 'IDENTITY_RULE_PAYLOAD_UGYLDIG';
  END IF;

  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'identity_rule' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'IDENTITY_RULE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;

  -- Den nuværende kørsels godkendelse bærer afgørelserne (B2); payloaden er aldrig bevis.
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'IDENTITY_RULE_GODKENDELSE_MANGLER'; END IF;
  -- Ny binding ændrer kandidatinputtet for kilden: delt kildelås som S5 og relation_person_create.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Personaen: importens egen (INSERT under SAMME import, også S2b), i batchens kilde, med elementnøglen som sin egen.
  SELECT * INTO v_persona FROM private.source_persona WHERE id=(p_payload->>'source_persona_id')::uuid FOR UPDATE;
  IF NOT FOUND OR v_persona.source_id IS DISTINCT FROM v_batch.source_id THEN RAISE EXCEPTION 'IDENTITY_RULE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_persona.id);
  IF p_element_id<>'identity-rule:'||v_persona.persona_key
     OR (v_grundlag='kort_samme' AND p_payload->>'noegle' IS DISTINCT FROM v_persona.persona_key) THEN
    RAISE EXCEPTION 'IDENTITY_RULE_PAYLOAD_UGYLDIG';
  END IF;

  -- Afgørelsen for personaen (B8): grundlag, klynge-sha og (kort_samme) prod-personen skal stemme med payloaden.
  SELECT d.* INTO v_disp FROM private.creation_import_disposition d
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_persona.persona_key
     AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256;
  IF NOT FOUND OR v_disp.vaerdi->>'grundlag' IS DISTINCT FROM v_grundlag THEN RAISE EXCEPTION 'IDENTITY_RULE_DISPOSITION'; END IF;
  IF v_grundlag='klynge' THEN
    IF v_disp.person_id IS NOT NULL OR v_disp.vaerdi->>'klynge' IS DISTINCT FROM p_payload->>'klynge' THEN
      RAISE EXCEPTION 'IDENTITY_RULE_DISPOSITION';
    END IF;
    -- Medlemmet er ikke selv oprettelsesposten, og oprettelsesposten har en klyngerække med samme sha (R8b).
    IF coalesce(v_disp.vaerdi->>'oprettelsespost','')='' OR v_disp.vaerdi->>'oprettelsespost'=v_persona.persona_key THEN
      RAISE EXCEPTION 'IDENTITY_RULE_OPRETTELSESPOST';
    END IF;
    SELECT d.* INTO v_op FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_disp.vaerdi->>'oprettelsespost'
       AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256;
    IF NOT FOUND OR v_op.person_id IS NOT NULL OR v_op.vaerdi->>'grundlag' IS DISTINCT FROM 'klynge'
       OR v_op.vaerdi->>'klynge' IS DISTINCT FROM p_payload->>'klynge'
       OR v_op.vaerdi->>'oprettelsespost' IS DISTINCT FROM v_op.noegle THEN
      RAISE EXCEPTION 'IDENTITY_RULE_OPRETTELSESPOST';
    END IF;
    -- Personen er den, S5 har oprettet til oprettelsesposten i denne import; S5 skal være kørt.
    SELECT o.id,oi.canonical_person_id INTO v_oprettelsesposten,v_person
      FROM private.source_persona o JOIN private.source_persona_identity oi ON oi.source_persona_id=o.id
     WHERE o.source_id=v_batch.source_id AND o.persona_key=v_op.noegle AND oi.decision_status='accepted';
    IF NOT FOUND THEN RAISE EXCEPTION 'IDENTITY_RULE_OPRETTELSESPOST_IKKE_OPRETTET'; END IF;
    PERFORM private.kraev_egen_person(v_import.id,v_person);
  ELSE
    IF v_disp.person_id IS NULL OR v_disp.person_id IS DISTINCT FROM (p_payload->>'person_id')::bigint THEN
      RAISE EXCEPTION 'IDENTITY_RULE_DISPOSITION';
    END IF;
    v_person:=v_disp.person_id;
  END IF;

  -- Identitetsstrømmen: en række, der ikke er skrevet under importen, er fremmed (før al skrivning). En identitet skrevet under
  -- importen af samme regel, til samme person og med samme grundlag er en skeletgenafspilning (genbrugt); alt andet er drift.
  SELECT * INTO v_ident FROM private.source_persona_identity WHERE source_persona_id=v_persona.id;
  IF FOUND OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_persona.id) THEN
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                    WHERE w.import_id=v_import.id AND w.tabel='private.source_persona_identity' AND w.op='INSERT'
                      AND w.pk=jsonb_build_object('source_persona_id',v_persona.id)) THEN
      RAISE EXCEPTION 'IDENTITY_RULE_IDENTITET_FREMMED';
    END IF;
    IF v_ident.source_persona_id IS NULL OR v_ident.decision_status IS DISTINCT FROM 'accepted'
       OR v_ident.canonical_person_id IS DISTINCT FROM v_person
       OR v_ident.version IS DISTINCT FROM (p_payload->>'identitet_version')::integer+1
       OR v_ident.evidence->>'rule' IS DISTINCT FROM 'import-klynge-v1' OR v_ident.evidence->>'grundlag' IS DISTINCT FROM v_grundlag
       OR v_ident.evidence->>v_evnoegle IS DISTINCT FROM p_payload->>v_evnoegle THEN
      RAISE EXCEPTION 'IDENTITY_RULE_IDENTITET_DRIFT';
    END IF;
    v_version:=v_ident.version; v_status:='genbrugt';
  ELSE
    IF (p_payload->>'identitet_version')::integer<>0 THEN RAISE EXCEPTION 'IDENTITY_RULE_IDENTITET_DRIFT'; END IF;
    v_evidence:=jsonb_build_object('rule','import-klynge-v1','rule_version',1,'batch_id',p_batch_id,'grundlag',v_grundlag)
      ||CASE v_grundlag WHEN 'klynge' THEN jsonb_build_object('klynge',p_payload->>'klynge')
                        ELSE jsonb_build_object('noegle',v_persona.persona_key) END;
    v_version:=private.decide_source_persona_identity(v_persona.id,v_person,0,'accepted',v_evidence,'import_regel');
    v_status:='bundet';
  END IF;

  v_receipt:=jsonb_build_object('status',v_status,'source_persona_id',v_persona.id,'grundlag',v_grundlag,'person_id',v_person,
    'identity_version',v_version);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'identity_rule',v_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
DROP FUNCTION private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid);

-- Importens fortrydelsessæt: nettoeffekten pr. (tabel, pk) over hele skrivelisten (første op INSERT, sidste op ikke DELETE, klassen
-- slettes) og familie-accept-v1's rækker for importens familier (B50; kilde accept). raekke er den aktuelle række (NULL: væk).
CREATE OR REPLACE FUNCTION private.import_fortryd_saet(p_import_id uuid)
RETURNS TABLE(tabel text, pk jsonb, raekke jsonb, kilde text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC'
  SET extra_float_digits=1 SET IntervalStyle='postgres' SET bytea_output='hex' AS $$
BEGIN
  RETURN QUERY
  WITH net AS (
    SELECT w.tabel AS t, w.pk AS k,
           (array_agg(w.op ORDER BY w.id))[1] AS foerste, (array_agg(w.op ORDER BY w.id DESC))[1] AS sidste,
           (array_agg(w.klasse ORDER BY w.id))[1] AS klasse
      FROM private.creation_import_write w WHERE w.import_id=p_import_id GROUP BY w.tabel, w.pk
  ), levende AS (
    SELECT n.t, n.k, n.klasse FROM net n WHERE n.foerste='INSERT' AND n.sidste<>'DELETE'
  ), fam AS (
    SELECT (l.k->>'id')::bigint AS id FROM levende l WHERE l.t='family'
  ), acc AS (
    SELECT i.id, i.interpretation_key, i.version FROM private.interpretation i
     WHERE i.decision_evidence->>'rule' IN ('familie-accept-v1','boerneklausul-v1') AND i.decision_evidence->>'family_id' ~ '^[0-9]+$'
       AND (i.decision_evidence->>'family_id')::bigint IN (SELECT f.id FROM fam f)
       AND EXISTS (SELECT 1 FROM levende l WHERE l.t='private.interpretation' AND l.k=jsonb_build_object('id',i.id))
  ), kandidat AS (
    SELECT l.t, l.k, 'netto'::text AS kilde FROM levende l WHERE l.klasse='slettes'
    UNION
    SELECT 'private.interpretation', jsonb_build_object('id',a.id), 'accept' FROM acc a
    UNION
    SELECT 'private.interpretation_observation', l.k, 'accept' FROM levende l
     WHERE l.t='private.interpretation_observation' AND (l.k->>'interpretation_id')::uuid IN (SELECT a.id FROM acc a)
    UNION
    SELECT 'private.interpretation_party', l.k, 'accept' FROM levende l
     WHERE l.t='private.interpretation_party'
       AND EXISTS (SELECT 1 FROM acc a WHERE a.interpretation_key=(l.k->>'interpretation_key')::uuid AND a.version=(l.k->>'version')::integer)
  )
  SELECT k.t, k.k, private.creation_import_raekke(k.t,k.k), k.kilde FROM kandidat k ORDER BY k.t COLLATE "C", k.k::text COLLATE "C";
END $$;

DO $l1b_rester_fortryd_slut$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_saet(uuid)')
                  AND md5(prosrc) = '4e30a201709dad162a007fb873b7cf84')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_vindue_vurder(uuid,boolean)')
                     AND md5(prosrc) = '13fe4e1d598e592dca449d5984b803b2')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)')
                     AND md5(prosrc) = 'fd22d042f0f36024fda1ed997eb9e263')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.check_import_regel(uuid,bigint,integer,text,jsonb)')
                     AND md5(prosrc) = '31d01673e2964cb38e58a919f221a888')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_identity_rule(uuid,text,jsonb)')
                     AND md5(prosrc) = '9ff650fc9d2b31cf6d180996794f34c9')
     OR to_regprocedure('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)') IS NOT NULL
     OR to_regclass('public.ix_change_event_vindue') IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_SLUT: en funktion har ikke basens krop, eller et indeks eller den nye funktion er ikke fjernet' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_slut$;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
