-- 7b L1b-rester: FORTRYD DDL-blokken `import-l1b-rester` (db-migrations.sql). Bringer kataloget tilbage til prods stand efter
-- blokken fortryd-kaskade (af705c35, PR #823, §105; den, steder-slet, fortryd-d9-694, red-opret-foraeldrefamilie og redaktion-etape1 rører intet af det følgende, så kroppene er stadig import-fortryd-l1b's, a76db943) for alt, blokken rører: de tre fremmednøgleindeks og vinduets kandidatindeks
-- (ix_change_event_vindue) droppes, private.import_godkendelse_tillaeg og private.import_vielser_er_familie droppes, og private.begin_import_kerne(...), private.import_fortryd_saet(uuid), private.import_fortryd_personer(text,jsonb),
-- private.import_vindue_vurder(uuid,boolean), public.red_apply_reimport_import_godkendelse(uuid,text,jsonb), private.check_import_regel(...) og
-- public.red_apply_reimport_identity_rule(uuid,text,jsonb) genskabes med basens kroppe (kun v2 af børneklausulen i fortrydelsessættet; personfri
-- fortolkningskopier; det gamle
-- vindueopslag; godkendelsen uden tillægsgrenen; de to identitetswritere uden K2, uden kravet om en afdød målperson og personaens eget dødsgrundlag og uden vielsens »ja«), og
-- private.write_relation_persona(uuid,text,jsonb) uden kravet om importens egen hovedpersona, og public.red_apply_reimport_spouse_create(uuid,text,jsonb) uden kravet om »ja« til alle ægtefællens vielser, og
-- private.person_from_persona_grundlag(text,integer[],boolean,integer) og private.persona_aar_og_faktum(uuid), så et årstal fra en uafklaret fortolkning igen tæller som dødsbevis. Desuden genskabes de ti funktioner, der bruger
-- private.gaeldende_kandidatkoersel (red_source_persona_queue/_detail, red_afgoer_source_persona, write_publication_identity,
-- verify_publication_identity_input, control_run_status, red_register_identity_control_run, check_family_corroboration, spouse_exception_projection,
-- person_purge_preview_fra_plan), og hjælperen droppes. CREATE OR REPLACE bevarer ACL.
-- Allerede skrevne tillægsrækker (private.creation_import_disposition) står tilbage som gyldige dispositioner (skelet). Men i en åben kørsel (forberedt eller
-- delvist skrevet) stopper filen med L1B_RESTER_FORTRYD_DATA, når basens writere ville behandle en række forkert: en ubundet persona med identitet klynge eller
-- kort_samme (ingen krav om dødsgrundlag eller vielsens »ja«; et K2-tillæg afvises), eller en ubundet ægtefælle med ny_person uden »ja« til alle hendes vielser.
-- aegteskab-rækkerne selv spærrer ikke: basens writere og dækning læser dem præcis som før. En vielse med »nej« uden identitetsrække for ægtefællen kan ikke bindes
-- (basens spouse_create afviser med SPOUSE_CREATE_OPRETTELSESGATE, og efter filen kan ingen writer tilføje rækken i samme kørsel). Et »ja« med ny_person kan
-- skrives færdigt. Er en vielse endnu uafgjort i en åben kørsel, kan den først afgøres, når blokken er tilbage (ellers fortryd og ny kørsel).
-- Afprøvet af tests/sql/test-import-l1b-rester-upgrade.sh (base + blok + fortryd = basens katalog; anden fortryd afvist; blokken igen = frisk).
--
-- RÆKKEFØLGE: denne fil køres FØR 2026-12-20-7b-l1b-import-ddl-fortryd.sql (L1b-tilbagerulningen). Den pinner de gamle kroppe af
-- begin_import_kerne, import_fortryd_saet, import_fortryd_personer, import_vindue_vurder, red_apply_reimport_import_godkendelse, check_import_regel, red_apply_reimport_identity_rule, red_apply_reimport_spouse_create og person_purge_preview_fra_plan og kender ikke det nye indeks og den nye funktion, så efter
-- rester-blokken stopper den med L1B_DDL_FORTRYD_DRIFT, indtil denne fil er kørt.
--
-- Kørsel: ÉN transaktion, kun efter projektejerens ja: psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql
-- Rører ingen data, men afvises, hvis kæden har registreret gatekørsler (L1B_RESTER_FORTRYD_DATA): uden blokken bliver en gatekørsel igen kildens nyeste
-- kandidatkørsel, og stikprøvevagten i red_afgoer_source_persona og undtagelsesarkets rækker er åbne igen. Allerede fortrudte importer mister ikke noget; en fremtidig fortrydelse efter filen efterlader igen v1 (proposed) af
-- børneklausulen. Bagefter er verify-enheden `import-l1b-rester` RØD (»mangler«); enhederne import-fortryd-l1b og import-rygrad-l1b pinner ikke længere de kroppe, blokken har overskrevet, og er uændret grønne.
-- FØR og EFTER (runbooken 2026-12-20-7b-l1b-import-ddl.md §8): stop kæden, og sæt GATE_REGISTRERING_UNDERSTOETTET og TILLAEG_UNDERSTOETTET til False, indtil
-- blokken er tilbage. Tæl gatekørslerne (generator_version LIKE 'import-gate-%') efter COMMIT; er tallet over 0, køres blokken igen med det samme.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   L1B_RESTER_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion (psql -1)
--   L1B_RESTER_FORTRYD_TILSTAND     blokken er ikke i basen (et indeks mangler, eller en funktionskrop er ikke blokkens), eller fortryd er kørt
--   L1B_RESTER_FORTRYD_DATA         private.source_persona_identity_candidate_run har kørsler med generator_version LIKE 'import-gate-%' (gatekørsler skal fjernes først)
--                                   eller en åben import har en ubundet persona med identitet klynge/kort_samme eller en ubundet ny_person-ægtefælle uden »ja« til alle vielser, eller en ubundet persona, hvis eneste årstal er uafklarede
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
-- Codex-fund 1: red_record_identity_candidates indsætter kørslen i private.source_persona_identity_candidate_run (ROW EXCLUSIVE, efter sin kildelås
-- daa-identity-candidates:<kilde>). SHARE konflikter med den og holdes til commit, så ingen gatekørsel kan registreres mellem datatjekket nedenfor og
-- commit (registreringen venter, eller fortrydelsen får 55P03 og ruller tilbage). Det samme gælder dispositionerne (et K2-tillæg skrives i en importbatch).
LOCK TABLE private.source_persona_identity_candidate_run, private.creation_import_disposition IN SHARE MODE;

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
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_personer(text,jsonb)')
                     AND md5(prosrc) = '6b9b1c4d6934e74a7f4b3c4732cbd9d3')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.begin_import_kerne(uuid,uuid,text,text,boolean)')
                     AND md5(prosrc) = '5d0986960f51d34c9e0e5877220b99a5')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)')
                     AND md5(prosrc) = 'd0556f09e636792b61c706f3c0cb1fab')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.check_import_regel(uuid,bigint,integer,text,jsonb)')
                     AND md5(prosrc) = 'fe181d22617cf67c9cc5521dfeec1573')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_identity_rule(uuid,text,jsonb)')
                     AND md5(prosrc) = '4fae6949eafd987069a6f15efde4a42c')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_spouse_create(uuid,text,jsonb)')
                     AND md5(prosrc) = 'b6adb3424dc0e4ed922c4a39c2d21d86')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.person_from_persona_grundlag(text,integer[],boolean,integer)')
                     AND md5(prosrc) = '114cfd2894b9036adc5201444cbefd78')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.persona_aar_og_faktum(uuid)')
                     AND md5(prosrc) = '4c59df5a65a4918718d6cc41818a2e03')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.write_relation_persona(uuid,text,jsonb)')
                     AND md5(prosrc) = '82afd3f0a72ac255bf85c5132bd9cb01')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_source_persona_queue(text,bigint,uuid,integer,text)')
                     AND md5(prosrc) = '61d7f9e2119ad7fda519696798825b43')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_source_persona_detail(uuid)')
                     AND md5(prosrc) = '1411bb81debcf55acb25a058811c3d43')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_afgoer_source_persona(uuid,integer,text,bigint,text,jsonb)')
                     AND md5(prosrc) = '3c5d8240505e5e142b820f3010a2e26f')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.write_publication_identity(uuid,text,jsonb)')
                     AND md5(prosrc) = '568cae5e23eb835553a84fb33ac14a52')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.verify_publication_identity_input(uuid)')
                     AND md5(prosrc) = '4323be347e7b6270cf614991f457ff32')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.control_run_status(uuid)')
                     AND md5(prosrc) = '2aa78dd21ef8f440b7645b61dd2f140e')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_register_identity_control_run(uuid,text)')
                     AND md5(prosrc) = '6b2f9913e3c426133f960064cdb47732')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.check_family_corroboration(uuid,bigint,integer,text,jsonb)')
                     AND md5(prosrc) = '98638c51794c5bc2a82b18bead81ea3b')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.spouse_exception_projection(bigint)')
                     AND md5(prosrc) = 'b4c88e7fc2511c661e32bf63fd1122eb')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.person_purge_preview_fra_plan(bigint,jsonb)')
                     AND md5(prosrc) = '431c2db46d46f77c40b4f8362768feae')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.gaeldende_kandidatkoersel(bigint)')
                     AND md5(prosrc) = '62ee4e173b710aa08d3b63109bdca2bf')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)')
                     AND md5(prosrc) = '7a60cecd69af9ad5307990051126f5fc')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_vielser_er_familie(uuid,uuid)')
                     AND md5(prosrc) = '1a8816bc249cfda3efede2c9b19ee458') THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_TILSTAND: blokken import-l1b-rester er ikke (uændret) i basen — intet fortrudt' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_vagt$;

DO $l1b_rester_fortryd_data$
BEGIN
  IF EXISTS (SELECT 1 FROM private.source_persona_identity_candidate_run WHERE generator_version LIKE 'import-gate-%') THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_DATA: der findes gatekørsler (generator_version import-gate-%%) — uden blokken bliver de kildens nyeste kandidatkørsel; fjern dem først — intet fortrudt' USING ERRCODE = '55000';
  END IF;
  -- Åbne importkørsler (forberedt eller delvist skrevet; nuværende kørsel) med rækker, som basens writere ville behandle forkert, uanset om rækken kom fra
  -- hovedgodkendelsen eller et tillæg:
  -- (1) en ubundet persona med identitet klynge (medlem) eller kort_samme. Basens identity_rule binder uden personaens eget dødsgrundlag og uden vielsens »ja«
  --     (og afviser et K2-medlem, hvis oprettelsespost er ny_person).
  IF EXISTS (SELECT 1 FROM private.creation_import ci
               JOIN private.creation_import_disposition d ON d.import_id=ci.id AND d.koersel=ci.koersel AND d.art='identitet'
              WHERE ci.status IN ('forberedt','delvist skrevet')
                AND (d.vaerdi->>'grundlag'='kort_samme' OR (d.vaerdi->>'grundlag'='klynge' AND d.vaerdi->>'oprettelsespost' IS DISTINCT FROM d.noegle))
                AND NOT EXISTS (SELECT 1 FROM private.source_persona sp JOIN private.source_persona_identity spi ON spi.source_persona_id=sp.id
                                 WHERE sp.source_id=ci.source_id AND sp.persona_key=d.noegle)) THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet persona med identitet klynge eller kort_samme (også et K2-tillæg); den gamle identity_rule kræver hverken dødsgrundlag eller vielsens »ja« — bind den eller fortryd importen først — intet fortrudt' USING ERRCODE = '55000';
  END IF;
  -- (2) en ubundet ægtefælle uden hovedpost med identitet ny_person, hvis vielser ikke alle er afgjort med »ja« (rækken mangler, eller den er en disposition).
  --     Basens spouse_create ville oprette hende alligevel. Reglen er blokkens egen hjælper, som først droppes nedenfor.
  IF EXISTS (SELECT 1 FROM private.creation_import ci
               JOIN private.creation_import_disposition d ON d.import_id=ci.id AND d.koersel=ci.koersel AND d.art='identitet' AND d.vaerdi->>'grundlag'='ny_person'
               JOIN private.source_persona sp ON sp.source_id=ci.source_id AND sp.persona_key=d.noegle
              WHERE ci.status IN ('forberedt','delvist skrevet')
                AND NOT EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=sp.id AND rm.mention_role='primary')
                AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity spi WHERE spi.source_persona_id=sp.id)
                AND NOT private.import_vielser_er_familie(ci.id,sp.id)) THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet ægtefælle (ny_person), hvis vielser ikke alle er afgjort med »ja«; den gamle spouse_create ville oprette hende — afgør, bind eller fortryd importen først — intet fortrudt' USING ERRCODE = '55000';
  END IF;
  -- (3) en ubundet persona med identitetsrække, hvis eneste oplysning om alder er årstal fra uafklarede fortolkninger. Basens regel regner dem for dødsbevis,
  --     så basens person_from_persona og spouse_create ville kunne oprette personen uden dødskort.
  IF EXISTS (SELECT 1 FROM private.creation_import ci
               JOIN private.creation_import_disposition d ON d.import_id=ci.id AND d.koersel=ci.koersel AND d.art='identitet'
               JOIN private.source_persona sp ON sp.source_id=ci.source_id AND sp.persona_key=d.noegle
              CROSS JOIN LATERAL private.persona_aar_og_faktum(sp.id) af
              WHERE ci.status IN ('forberedt','delvist skrevet') AND NOT af.faktum AND cardinality(af.aar)>0 AND 0>ALL(af.aar)
                AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity spi WHERE spi.source_persona_id=sp.id)) THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet persona, hvis eneste årstal er uafklarede; de gamle writere regner dem for dødsbevis — afklar dem, bind den eller fortryd importen først — intet fortrudt' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_data$;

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

-- Basens spouse_create: uden kravet om »ja« til alle ægtefællens vielser.
CREATE OR REPLACE FUNCTION public.red_apply_reimport_spouse_create(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_profil private.reimport_writer_profile%ROWTYPE; v_import private.creation_import%ROWTYPE;
  v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record; v_persona private.source_persona%ROWTYPE;
  v_principal private.source_persona%ROWTYPE; v_principal_person bigint; v_graense integer; v_aar integer[]; v_faktum boolean;
  v_grund jsonb; v_kort jsonb; v_gate jsonb; v_navn text; v_person bigint; v_ident_version integer; v_receipt jsonb; v_basis text;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (Fælles): change_set først, før al anden DML, som person_from_persona.
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'SPOUSE_CREATE_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^spouse-create:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Lukket payload (B36b): præcis fire nøgler; dødsgrundlaget har sine to former (regel, eller kort med persona_key som nøgle).
  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")
        IS DISTINCT FROM ARRAY['doedsgrundlag','principal_persona_key','source_id','source_persona_id']
     OR jsonb_typeof(p_payload->'source_id') IS DISTINCT FROM 'number' OR (p_payload->>'source_id') !~ '^-?[0-9]{1,18}$'
     OR (p_payload->>'source_id')::bigint IS DISTINCT FROM v_batch.source_id
     OR jsonb_typeof(p_payload->'source_persona_id') IS DISTINCT FROM 'string'
     OR coalesce(p_payload->>'source_persona_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR jsonb_typeof(p_payload->'principal_persona_key') IS DISTINCT FROM 'string' OR btrim(p_payload->>'principal_persona_key')=''
     OR p_element_id IS DISTINCT FROM 'spouse-create:'||(SELECT sp.persona_key FROM private.source_persona sp
                                                          WHERE sp.id=(p_payload->>'source_persona_id')::uuid AND sp.source_id=v_batch.source_id)
     OR jsonb_typeof(p_payload->'doedsgrundlag') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload#>'{doedsgrundlag,basis}') IS DISTINCT FROM 'string'
     OR NOT (CASE p_payload#>>'{doedsgrundlag,basis}'
          WHEN 'regel' THEN p_payload->'doedsgrundlag'='{"basis":"regel"}'::jsonb
          WHEN 'kort' THEN ARRAY(SELECT key FROM jsonb_object_keys(p_payload->'doedsgrundlag') key ORDER BY key COLLATE "C")
                             =ARRAY['basis','noegle','valg']
                           AND jsonb_typeof(p_payload#>'{doedsgrundlag,noegle}')='string'
                           AND p_payload#>'{doedsgrundlag,valg}'='"afdoed"'::jsonb
          ELSE false END) THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_PAYLOAD_UGYLDIG';
  END IF;
  v_basis:=p_payload#>>'{doedsgrundlag,basis}';
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'spouse_create' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'SPOUSE_CREATE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_GODKENDELSE_MANGLER'; END IF;
  SELECT * INTO v_profil FROM private.reimport_writer_profile
   WHERE source_id=v_batch.source_id AND profile_id=v_batch.profile_id AND profile_sha256=v_batch.profile_sha256;
  v_graense:=CASE WHEN FOUND THEN private.person_from_persona_graense(v_profil.writer_config) END;
  IF v_graense IS NULL THEN RAISE EXCEPTION 'SPOUSE_CREATE_PROFIL_UGYLDIG'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Ægtefællens persona: importens egen, en ægtefælle i et gældende ægteskabsforslag, uden identitet.
  SELECT * INTO v_persona FROM private.source_persona WHERE id=(p_payload->>'source_persona_id')::uuid AND source_id=v_batch.source_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_persona.id);
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp JOIN private.interpretation_current ic
                   ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted')
                  WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse') THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_IKKE_AEGTEFAELLE';
  END IF;
  -- Hovedpersonen: den opgivne persona er hovedperson i netop disse ægteskaber, og dens accepterede identitet er importens egen person.
  SELECT * INTO v_principal FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'principal_persona_key';
  IF NOT FOUND THEN RAISE EXCEPTION 'SPOUSE_CREATE_HOVEDPERSON_UKENDT'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp
                   JOIN private.interpretation_party_current pr ON pr.interpretation_key=sp.interpretation_key AND pr.party_role='principal'
                   JOIN private.interpretation_current ic ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage'
                                                          AND ic.status IN ('proposed','accepted')
                  WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse' AND pr.source_persona_id=v_principal.id) THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_HOVEDPERSON_AFVIGER';
  END IF;
  SELECT canonical_person_id INTO v_principal_person FROM private.source_persona_identity
   WHERE source_persona_id=v_principal.id AND decision_status='accepted';
  IF v_principal_person IS NULL THEN RAISE EXCEPTION 'SPOUSE_CREATE_HOVEDPERSON_MANGLER'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_principal_person);
  -- Ægtefællen står uden identitet (version 0); ellers er den allerede bundet (led B) eller oprettet i en tidligere kørsel.
  IF EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_persona.id)
     OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_persona.id) THEN
    RAISE EXCEPTION 'SPOUSE_CREATE_IDENTITET_DRIFT';
  END IF;
  -- Navnet er mentionens ordrette tekst; en titel er ikke et navn (B36b, spec §17.5).
  SELECT m.verbatim_text INTO v_navn FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
   WHERE pm.persona_id=v_persona.id AND pm.mention_role='spouse' AND pm.ordinal=1;
  IF v_navn IS NULL OR btrim(v_navn)='' THEN RAISE EXCEPTION 'SPOUSE_CREATE_NAVN_MANGLER'; END IF;
  IF private.relation_name_has_title(v_navn) THEN RAISE EXCEPTION 'SPOUSE_CREATE_NAME_TITLE'; END IF;
  -- B25: oprettelsesgate. Kun en afgjort ny person for netop denne persona; payloaden er aldrig bevis.
  SELECT d.vaerdi INTO v_gate FROM private.creation_import_disposition d
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=v_persona.persona_key
     AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256 AND d.person_id IS NULL;
  IF NOT FOUND OR v_gate->>'grundlag' IS DISTINCT FROM 'ny_person' THEN RAISE EXCEPTION 'SPOUSE_CREATE_OPRETTELSESGATE'; END IF;

  -- Dødsgrundlaget genberegnes af personaens egne gældende person.*-fortolkninger (som person_from_persona, Task 7).
  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(v_persona.id) a;
  v_grund:=private.person_from_persona_grundlag(v_persona.persona_key,v_aar,v_faktum,v_graense);
  IF v_basis='regel' THEN
    IF NOT (v_grund->>'regel_opfyldt')::boolean THEN RAISE EXCEPTION 'SPOUSE_CREATE_DOEDSGRUNDLAG'; END IF;
  ELSE
    IF p_payload#>>'{doedsgrundlag,noegle}' IS DISTINCT FROM v_persona.persona_key OR p_payload#>>'{doedsgrundlag,valg}' IS DISTINCT FROM 'afdoed' THEN
      RAISE EXCEPTION 'SPOUSE_CREATE_PAYLOAD_UGYLDIG';
    END IF;
    SELECT d.vaerdi INTO v_kort FROM private.creation_import_disposition d
     WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='doedsgrundlag' AND d.noegle=v_persona.persona_key
       AND d.pakke_sha256=v_godkendelse.s3_pakke_sha256;
    IF NOT FOUND OR v_kort->>'valg' IS DISTINCT FROM 'afdoed' THEN RAISE EXCEPTION 'SPOUSE_CREATE_KORT_MANGLER'; END IF;
    IF v_kort->>'grundlag_sha256' IS DISTINCT FROM v_grund->>'sha256' THEN RAISE EXCEPTION 'SPOUSE_CREATE_KORT_FORAELDET'; END IF;
  END IF;

  -- Skrivningerne: personen staged, afdød og ikke privat; identiteten via person_create-oprindelsen (kvitteringen forbruges).
  v_person:=private.insert_person_with_receipt(true,NULL);
  UPDATE public.person SET levende=false,privat=false WHERE id=v_person;
  v_ident_version:=private.decide_source_persona_identity(v_persona.id,v_person,0,'accepted',
    jsonb_build_object('batch_id',p_batch_id,'profile_sha256',v_batch.profile_sha256,'method','spouse-create-v1'),'person_create');
  -- I4: hovedpersonens id står ikke i ægtefællens kvittering/hændelse (det kan afledes, og et andet id ville stå uden for sletningens inventar).
  v_receipt:=jsonb_build_object('status','oprettet','person_id',v_person,'source_persona_id',v_persona.id,
    'identity_version',v_ident_version,
    'doedsgrundlag',jsonb_build_object('basis',v_basis,'sha256',v_grund->>'sha256','aarstal',v_grund->'aarstal',
                                       'doedsfaktum',v_grund->'doedsfaktum','graense',v_graense));
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'spouse_create',v_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;

-- Basens dødsgrundlag (af705c35): uafklarede årstal tæller igen som dødsbevis, og sha'en skelner ikke.
CREATE OR REPLACE FUNCTION private.person_from_persona_grundlag(p_persona_key text,p_aarstal integer[],p_doedsfaktum boolean,
  p_graense integer)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_aar integer[]; v_grund jsonb;
BEGIN
  SELECT coalesce(array_agg(DISTINCT y ORDER BY y),ARRAY[]::integer[]) INTO v_aar
    FROM unnest(coalesce(p_aarstal,ARRAY[]::integer[])) y;
  v_grund:=jsonb_build_object('persona_key',p_persona_key,'aarstal',to_jsonb(v_aar),
    'doedsfaktum',coalesce(p_doedsfaktum,false),'graense',p_graense);
  RETURN v_grund||jsonb_build_object(
    'regel_opfyldt',(cardinality(v_aar)>0 OR coalesce(p_doedsfaktum,false))
                    AND NOT EXISTS (SELECT 1 FROM unnest(v_aar) y WHERE y>p_graense),
    'sha256',private.reimport_canonical_json_sha256(v_grund));
END $$;

CREATE OR REPLACE FUNCTION private.persona_aar_og_faktum(p_persona uuid)
RETURNS TABLE(aar integer[], faktum boolean) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
  SELECT coalesce(array_agg(DISTINCT y.aar ORDER BY y.aar) FILTER (WHERE y.aar IS NOT NULL),ARRAY[]::integer[]),
         coalesce(bool_or(ic.predicate IN ('person.death','person.burial')) FILTER (WHERE ic.status IN ('proposed','accepted')),false)
    FROM private.interpretation_current ic
    LEFT JOIN LATERAL (SELECT m[1]::integer AS aar
                         FROM regexp_matches(coalesce(CASE jsonb_typeof(ic.value) WHEN 'string' THEN ic.value#>>'{}' ELSE ic.value->>'raw' END,''),'(?<![0-9])(1[0-9][0-9][0-9]|20[0-9][0-9])(?![0-9])','g') m) y ON true
   WHERE ic.source_persona_id=p_persona AND ic.predicate LIKE 'person.%' AND ic.status IN ('proposed','accepted','unresolved')
$$;

-- Basens relationspersona-skriver (af705c35) uden kravet om importens egen hovedpersona.
CREATE OR REPLACE FUNCTION private.write_relation_persona(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE
  v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_interp private.interpretation%ROWTYPE; v_clause private.source_observation%ROWTYPE;
  v_book integer;
  v_record_key text; v_principal uuid; v_principal_n integer; v_spouse uuid; v_mention uuid; v_run uuid; v_run_key text;
  v_raw text; v_ordinal integer; v_year_ids uuid[]:='{}'; v_year_id uuid; v_pred text; v_year text; v_receipt jsonb;
  v_hash text; v_marriage boolean; v_from integer; v_to integer; v_name_from integer; v_name_to integer;
  v_key text; v_reuse uuid[]:='{}'; v_form text;
BEGIN
  -- Codex 6C-3a: kandidatopslaget nedenfor skal læse efter kildelåsen. Under REPEATABLE READ/SERIALIZABLE er snapshottet
  -- taget før låsen, så en konkurrerende batchs committede ægtefællepart kunne være usynlig og personaen genbruges to gange;
  -- kun READ COMMITTED godtages.
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'RELATION_PERSONA_ISOLATION'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  PERFORM private.require_reimport_writer_editor();
  PERFORM private.lock_reimport_writer(v_batch.source_id,v_batch.profile_id);
  -- Nye personas ændrer kandidatinputtet: delt kildelås, så de eksklusive maskin-RPC'er
  -- (kandidatkørsel, kontrolregistrering, bekræftelse) aldrig løber samtidig med writeren.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF NOT FOUND OR NOT v_auth.authorized_elements ? p_element_id
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  -- Trin 6d-3 (spec §5.1.1): profilen er data. Formen for (profil, batchens kilde, prædikat) styrer nøglesæt,
  -- proveniens og spændregel; uden række eller uden form for prædikatet afvises elementet.
  SELECT pp.predicate_forms->>(p_payload->>'predicate') INTO v_form
    FROM private.relation_persona_profile pp
   WHERE pp.profile=p_payload->>'profile' AND pp.source_id=v_batch.source_id;
  IF v_form IS NULL OR v_form NOT IN ('v1','v2','v3') THEN
    RAISE EXCEPTION 'RELATION_PERSONA_PROFILE_INVALID';
  END IF;
  v_marriage:=p_payload->>'predicate'='relation.marriage';
  IF jsonb_typeof(p_payload)<>'object'
     OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(p_payload) k)
        <> (SELECT array_agg(k ORDER BY k COLLATE "C") FROM unnest(
             ARRAY['birth_raw','clause_observation_id','clause_set_seq','clause_set_sha256','death_raw','interpretation_key',
                   'interpretation_version','marriage_ordinal','name_from','name_to','post_offset','predicate','profile',
                   'span_from','span_to']
             || CASE WHEN v_form='v3'
                     THEN ARRAY['name_basis','sheet_line','sheet_sha256'] ELSE '{}'::text[] END) k)
     OR p_element_id<>'relation-persona:'||coalesce(p_payload->>'interpretation_key','')
     OR coalesce(p_payload->>'predicate','') NOT IN ('relation.marriage','relation.child','relation.parent')
     -- v3 (2b-ii runde 2, spec §17.7): arkets proveniens; kun ægteskaber
     OR (v_form='v3' AND (
           NOT v_marriage OR coalesce(p_payload->>'name_basis','') NOT IN ('rule','sheet')
           OR coalesce(p_payload->>'sheet_sha256','') !~ '^[0-9a-f]{64}$'
           OR jsonb_typeof(p_payload->'sheet_line')<>'number' OR (p_payload->>'sheet_line') !~ '^[1-9][0-9]*$'))
     OR coalesce(p_payload->>'clause_set_sha256','') !~ '^[0-9a-f]{64}$'
     OR EXISTS (SELECT 1 FROM unnest(ARRAY['interpretation_version','clause_set_seq','post_offset','span_from','span_to']) k
                 WHERE jsonb_typeof(p_payload->k)<>'number' OR (p_payload->>k) !~ '^[0-9]+$')
     OR (v_marriage AND EXISTS (SELECT 1 FROM unnest(ARRAY['marriage_ordinal','name_from','name_to']) k
                                 WHERE jsonb_typeof(p_payload->k)<>'number' OR (p_payload->>k) !~ '^[0-9]+$'))
     OR (NOT v_marriage AND EXISTS (SELECT 1 FROM unnest(ARRAY['marriage_ordinal','name_from','name_to','birth_raw','death_raw']) k
                                     WHERE jsonb_typeof(p_payload->k)<>'null'))
     OR EXISTS (SELECT 1 FROM unnest(ARRAY['birth_raw','death_raw']) k
                 WHERE jsonb_typeof(p_payload->k) NOT IN ('string','null')
                    OR (jsonb_typeof(p_payload->k)='string' AND p_payload->>k !~ '^[0-9]{4}$')) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_INVALID';
  END IF;
  v_from:=(p_payload->>'span_from')::integer; v_to:=(p_payload->>'span_to')::integer;

  SELECT * INTO v_interp FROM private.interpretation_current
   WHERE interpretation_key=(p_payload->>'interpretation_key')::uuid;
  IF NOT FOUND OR v_interp.source_id<>v_batch.source_id OR v_interp.version<>(p_payload->>'interpretation_version')::integer
     OR v_interp.predicate<>p_payload->>'predicate' OR v_interp.status NOT IN ('proposed','accepted') THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_DRIFT';
  END IF;
  PERFORM 1 FROM private.interpretation WHERE id=v_interp.id FOR SHARE;
  IF EXISTS (SELECT 1 FROM private.interpretation_party_current
              WHERE interpretation_key=v_interp.interpretation_key AND source_persona_id IS NOT NULL) THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_EXISTS';
  END IF;

  IF (SELECT count(*) FROM private.interpretation_observation
       WHERE interpretation_id=v_interp.id AND evidence_role='supporting')<>1 THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_CLAUSE_INVALID';
  END IF;
  SELECT co.* INTO v_clause FROM private.clause_observation_current co
    JOIN private.interpretation_observation io
      ON io.observation_id=co.id AND io.interpretation_id=v_interp.id AND io.evidence_role='supporting'
   WHERE co.id=(p_payload->>'clause_observation_id')::uuid;
  IF NOT FOUND OR coalesce(v_clause.clause_set_seq,1)<>(p_payload->>'clause_set_seq')::integer
     OR private.clause_set_sha256(v_clause.parent_observation_id,coalesce(v_clause.clause_set_seq,1))
        IS DISTINCT FROM p_payload->>'clause_set_sha256' THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_CLAUSE_INVALID';
  END IF;

  v_raw:=v_interp.value->>'raw';
  IF v_form='v1' THEN
    IF v_to-v_from<>char_length(v_raw)
       OR substr(v_clause.verbatim_text,v_from+1,v_to-v_from)<>v_raw
       OR (char_length(v_clause.verbatim_text)-char_length(replace(v_clause.verbatim_text,v_raw,'')))/char_length(v_raw)<>1 THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
    END IF;
  ELSE
    -- v2/v3 (2b-ii errata §15.1, runde 2 §17.7): det eneste minimale ordnede ordvindue, i kildens tekstform (6d-3).
    IF (SELECT count(*) FROM private.relation_ordered_windows(v_clause.verbatim_text,v_raw,
                                                              private.relation_text_form(v_batch.source_id)))<>1
       OR NOT EXISTS (SELECT 1 FROM private.relation_ordered_windows(v_clause.verbatim_text,v_raw,
                                                                     private.relation_text_form(v_batch.source_id)) w
                       WHERE w.w_from=v_from AND w.w_to=v_to) THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
    END IF;
  END IF;
  IF (p_payload->>'post_offset')::integer<>v_clause.post_char_from+v_from THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
  END IF;

  -- Hovedpersonen (spec §22.1): eneste primary-mention på helposten, accepteret identitet.
  SELECT count(*),min(spm.persona_id::text)::uuid INTO v_principal_n,v_principal
    FROM private.source_mention sm
    JOIN private.source_persona_mention spm ON spm.mention_id=sm.id AND spm.mention_role='primary'
   WHERE sm.observation_id=v_clause.parent_observation_id;
  IF v_principal_n<>1 OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity
                                      WHERE source_persona_id=v_principal AND decision_status='accepted') THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_PRINCIPAL_INVALID';
  END IF;
  SELECT sr.record_key INTO v_record_key FROM private.source_record_anchor_current ac
    JOIN private.source_record sr ON sr.id=ac.source_record_id
   WHERE ac.occurrence_id=v_clause.occurrence_id AND ac.decision_status='accepted';

  IF v_marriage THEN
    v_name_from:=(p_payload->>'name_from')::integer; v_name_to:=(p_payload->>'name_to')::integer;
    SELECT o.marriage_ordinal INTO v_ordinal FROM private.relation_marriage_ordinals(v_clause.occurrence_id) o
     WHERE o.interpretation_key=v_interp.interpretation_key;
    IF v_ordinal IS DISTINCT FROM (p_payload->>'marriage_ordinal')::integer
       OR v_name_from<v_from OR v_name_to>v_to OR v_name_to<=v_name_from THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_SPAN_INVALID';
    END IF;
    -- #244 (spec §5): bogens »g. N°« må ikke modsige serverens nummer (alle profiler).
    v_book:=private.relation_book_ordinal(v_raw);
    IF v_book IS NOT NULL AND v_book<>v_ordinal THEN
      RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_ORDINAL_BOOK_MISMATCH';
    END IF;
  END IF;

  v_run_key:='relation-persona:'||(p_payload->>'profile')||':'||v_batch.manifest_sha256;
  INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest)
  VALUES (v_batch.source_id,v_run_key,'relation-persona-v1',p_payload->>'profile',p_payload->>'profile',
          v_batch.manifest_sha256,jsonb_build_object('batch_id',p_batch_id))
  ON CONFLICT (source_id,run_key) DO NOTHING;
  SELECT id INTO v_run FROM private.extraction_run
   WHERE source_id=v_batch.source_id AND run_key=v_run_key AND schema_version='relation-persona-v1'
     AND input_sha256=v_batch.manifest_sha256 AND manifest=jsonb_build_object('batch_id',p_batch_id);
  IF v_run IS NULL THEN RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_RUN_DRIFT'; END IF;

  IF v_marriage THEN
    -- Indholds-id (#151, spec 2026-10-21-trin5ab-indholds-id-design.md §3): persona og omtale får id af deres
    -- naturlige nøgle; en eksisterende række med samme id og anden nøgle fejler lukket.
    v_key:=v_record_key||'#rel-marriage-'||(p_payload->>'post_offset')||'-'||(v_to-v_from);
    -- Trin 6c-3a (spec 2026-11-07-trin6c3-a6b-resten-design.md §4.7 pkt. 1): genbrug af ægtefælle-personaen efter en
    -- kildetekst-revision. Kandidat = en persona, hvis gældende ægtefællepart ligger på en nøgle, hvis gældende version er
    -- forældet af en tekstrevision (grundlaget source_text_revision), med samme ægteskabsnummer, en ægtefælle-mention i
    -- samme forekomst med samme navn (lige efter saml_blanktegn_v1, sammenlignet her i basen) og ingen ægtefællepart på
    -- en levende nøgle (gældende status proposed/accepted). Én kandidat: parten peger på den; ingen ny persona, ingen ny
    -- mention, og kvitteringen får "reused": true. Ingen: oprettelse som før (samme indholds-id som en persona, der ikke
    -- er kandidat, giver stadig unique_violation). Flere: fejl lukket. Finalize-kontrollen er adskilt
    -- (verify_relation_persona_receipts).
    -- Kandidatopslaget serialiseres pr. kilde: lock_reimport_writer låser kun pr. (kilde, profil), og finalize ser kun egen
    -- part. Efter låsen ser opslaget (READ COMMITTED, nyt snapshot) en konkurrerende batchs committede ægtefællepart.
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-relation-persona-spouse:'||v_batch.source_id::text,0));
    SELECT coalesce(array_agg(DISTINCT pc.source_persona_id ORDER BY pc.source_persona_id),'{}') INTO v_reuse
      FROM private.interpretation_party_current pc
      JOIN private.interpretation_current ic ON ic.interpretation_key=pc.interpretation_key
     WHERE pc.party_role='spouse' AND pc.source_persona_id IS NOT NULL AND pc.marriage_ordinal=v_ordinal
       AND ic.source_id=v_batch.source_id AND ic.status='superseded'
       AND ic.decision_evidence->>'basis'='source_text_revision'
       AND EXISTS (SELECT 1 FROM private.source_persona_mention spm
                     JOIN private.source_mention sm ON sm.id=spm.mention_id
                     JOIN private.source_observation o ON o.id=sm.observation_id
                    WHERE spm.persona_id=pc.source_persona_id AND spm.mention_role='spouse'
                      AND o.occurrence_id=v_clause.occurrence_id
                      -- 6d-3: på en raw-kilde sammenlignes den foldede form (begge sider), så en fjernet orddeling genbruger.
                      AND private.saml_blanktegn_v1(private.relation_name_compare_text(v_batch.source_id,sm.verbatim_text))
                          =private.saml_blanktegn_v1(private.relation_name_compare_text(v_batch.source_id,
                             substr(v_clause.verbatim_text,v_name_from+1,v_name_to-v_name_from))))
       AND NOT EXISTS (SELECT 1 FROM private.interpretation_party_current lp
                         JOIN private.interpretation_current lc ON lc.interpretation_key=lp.interpretation_key
                        WHERE lp.party_role='spouse' AND lp.source_persona_id=pc.source_persona_id
                          AND lc.status IN ('proposed','accepted'));
    IF cardinality(v_reuse)>1 THEN
      RAISE EXCEPTION 'RELATION_PERSONA_REUSE_AMBIGUOUS: % kandidater',cardinality(v_reuse);
    END IF;
    IF cardinality(v_reuse)=1 THEN
      v_spouse:=v_reuse[1];
    ELSE
      v_spouse:=private.content_uuid('source-persona',jsonb_build_object('source_id',v_batch.source_id,'persona_key',v_key));
      BEGIN
        INSERT INTO private.source_persona(id,source_id,persona_key,created_run_id) VALUES (v_spouse,v_batch.source_id,v_key,v_run);
      EXCEPTION WHEN unique_violation THEN
        IF EXISTS (SELECT 1 FROM private.source_persona WHERE id=v_spouse
                    AND (source_id,persona_key) IS DISTINCT FROM (v_batch.source_id,v_key)) THEN
          RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: source-persona';
        END IF;
        RAISE;
      END;
      v_mention:=private.content_uuid('source-mention',jsonb_build_object('persona_id',v_spouse,'mention_role','spouse','ordinal',1));
      BEGIN
        INSERT INTO private.source_mention(id,observation_id,mention_kind,char_from,char_to,verbatim_text,created_run_id)
          VALUES (v_mention,v_clause.id,'person',v_name_from,v_name_to,
                  substr(v_clause.verbatim_text,v_name_from+1,v_name_to-v_name_from),v_run);
      EXCEPTION WHEN unique_violation THEN
        IF EXISTS (SELECT 1 FROM private.source_mention WHERE id=v_mention)
           AND NOT EXISTS (SELECT 1 FROM private.source_persona_mention WHERE mention_id=v_mention AND persona_id=v_spouse
                            AND mention_role='spouse' AND ordinal=1) THEN
          RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: source-mention';
        END IF;
        RAISE;
      END;
      INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
        VALUES (v_spouse,v_mention,'spouse',1);
    END IF;
    -- Årfortolkninger skrives som ellers, også på en genbrugt persona (ny nøgle, ny kørsel).
    FOREACH v_pred IN ARRAY ARRAY['person.birth','person.death'] LOOP
      v_year:=p_payload->>(CASE v_pred WHEN 'person.birth' THEN 'birth_raw' ELSE 'death_raw' END);
      CONTINUE WHEN v_year IS NULL;
      -- Året skal stå i ægtefællens eget segment (efter navnet, inden for spændet).
      IF strpos(substr(v_clause.verbatim_text,v_name_to+1,v_to-v_name_to),v_year)=0 THEN
        RAISE EXCEPTION 'REIMPORT_WRITER_RELATION_PERSONA_YEAR_INVALID';
      END IF;
      v_year_id:=gen_random_uuid();
      INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,
        predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
      VALUES (v_year_id,private.deterministic_uuid(jsonb_build_object('kind','relation-persona-year',
                'interpretation_key',v_interp.interpretation_key,'predicate',v_pred)::text),
              1,v_batch.source_id,v_spouse,'property',v_pred,to_jsonb(v_year),'relation-persona-v1',
              'deterministic',1,'proposed','relation-persona-v1',v_run);
      INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
        VALUES (v_year_id,v_clause.id,'supporting',1);
      v_year_ids:=v_year_ids||v_year_id;
    END LOOP;
  END IF;

  INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
  VALUES (v_interp.interpretation_key,'principal',
          (SELECT coalesce(max(version),0)+1 FROM private.interpretation_party
            WHERE interpretation_key=v_interp.interpretation_key AND party_role='principal'),
          v_principal,(p_payload->>'post_offset')::integer,'relation_persona',p_batch_id);
  IF v_marriage THEN
    INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,marriage_ordinal,
      post_offset,origin,origin_ref)
    VALUES (v_interp.interpretation_key,'spouse',
            (SELECT coalesce(max(version),0)+1 FROM private.interpretation_party
              WHERE interpretation_key=v_interp.interpretation_key AND party_role='spouse'),
            v_spouse,v_ordinal,(p_payload->>'post_offset')::integer,'relation_persona',p_batch_id);
  END IF;

  v_receipt:=jsonb_build_object('schema','relation-persona-receipt-v1',
    'principal_source_persona_id',v_principal,'spouse_source_persona_id',v_spouse,'mention_id',v_mention,
    'year_interpretation_ids',coalesce((SELECT jsonb_agg(y::text ORDER BY y::text COLLATE "C") FROM unnest(v_year_ids) y),'[]'::jsonb),
    'party_keys',(SELECT jsonb_agg(jsonb_build_array(pc.interpretation_key::text,pc.party_role,pc.version)
                                   ORDER BY pc.party_role COLLATE "C")
                    FROM private.interpretation_party_current pc WHERE pc.interpretation_key=v_interp.interpretation_key));
  -- 6c-3a: kun en genbrugskvittering bærer nøglen (mention_id er NULL); øvrige kvitteringer er uændrede.
  IF cardinality(v_reuse)=1 THEN v_receipt:=v_receipt||jsonb_build_object('reused',true); END IF;
  v_hash:=private.reimport_canonical_json_sha256(v_receipt);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'relation_persona',v_record_key,
          p_payload||jsonb_build_object('result_receipt',v_receipt),v_hash);
  RETURN jsonb_build_object('result_receipt_sha256',v_hash,'spouse_source_persona_id',v_spouse);
END $$;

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

-- Basens startkerne uden kørselsvagten (a76db943).
CREATE OR REPLACE FUNCTION private.begin_import_kerne(p_import_id uuid, p_authorization_id uuid,
  p_manifest_sha256 text, p_preview_sha256 text, p_overgang boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_foer jsonb; v_efter jsonb; v_auth_source bigint;
  v_auth_profil text; v_auth_sha text; v_batch uuid; v_status text; v_pk jsonb; v_kolonner text[];
  v_elements jsonb; v_noegle text; v_operation text; v_actor uuid; v_val jsonb;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  IF coalesce(current_setting('app.creation_import_batch',true),'')<>'' THEN RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG'; END IF;
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG'; END IF;
  -- B52a (P5): enhver overgang tager fortryd/slet-låsen delt lige efter creation_import-rækken og før samme_som-advisory'en, så
  -- red_fortryd_change_set (som tager den eksklusivt først) og en overgang serialiseres i stedet for at låse hinanden fast.
  IF p_overgang THEN
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
    -- B44b (16b-review I5): stedstrukturens lås lige efter fortryd/slet-låsen og før samme_som-advisory'en for alle overgange (personsletning og
    -- stedredigering tager den før samme_som); kernen kender ikke operationen før senere, så aktivér og skjul serialiseres også mod stedredigering.
    PERFORM private.steder_struktur_laas();
  END IF;
  -- B44a (P2, låseordenen i import-fortryd-l1b): samme_som-advisory'en tages her, én gang for enhver importbatch og overgang, efter
  -- creation_import-rækken og før kontrakten, så ingen writer kan tage change_set AE før advisory'en (ellers 40P01 mod red_samme_som).
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  IF NOT p_overgang AND v_import.status NOT IN ('forberedt','delvist skrevet') THEN RAISE EXCEPTION 'IMPORT_STATUS_UGYLDIG'; END IF;
  SELECT to_jsonb(a), a.source_id, a.profile_id, a.profile_sha256 INTO v_foer, v_auth_source, v_auth_profil, v_auth_sha
    FROM private.reimport_authorization a WHERE a.id=p_authorization_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'REIMPORT_WRITER_AUTHORIZATION_INVALID'; END IF;
  IF coalesce((v_foer->'import_metadata') ? 'import_id',false) AND v_foer#>>'{import_metadata,import_id}' IS DISTINCT FROM p_import_id::text THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  IF p_overgang THEN
    IF NOT coalesce((v_foer->'import_metadata') ? 'import_id',false) THEN RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG'; END IF;
    v_elements:=v_foer->'authorized_elements';
    IF jsonb_typeof(v_elements) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(v_elements))<>1 THEN
      RAISE EXCEPTION 'IMPORT_OVERGANG_MANIFEST_UGYLDIG';
    END IF;
    SELECT k INTO v_noegle FROM jsonb_object_keys(v_elements) k;
    v_operation:=CASE v_noegle WHEN 'import-activate:'||v_import.import_key THEN 'import_activate'
                               WHEN 'import-hide:'||v_import.import_key THEN 'import_hide'
                               WHEN 'import-reverse:'||v_import.import_key THEN 'import_reverse' END;
    IF v_operation IS NULL OR v_foer->'expected_counts'->>v_operation IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION 'IMPORT_OVERGANG_MANIFEST_UGYLDIG';
    END IF;
    IF NOT coalesce(v_import.status=ANY(private.import_overgang_startstatus(v_operation)),false) THEN
      RAISE EXCEPTION 'IMPORT_STATUS_UGYLDIG';
    END IF;
    -- B41b: elementets værdi er præcis {status_foer, overgang_nr}, og den passer til importens tilstand lige nu (status og antal tidligere
    -- overgangsbatches), før autorisationen forbruges; en autorisation udstedt i en tidligere tilstand kan ikke bruges efter en overgang.
    v_val:=v_elements->v_noegle;
    IF jsonb_typeof(v_val) IS DISTINCT FROM 'object'
       OR ARRAY(SELECT k FROM jsonb_object_keys(v_val) k ORDER BY k) IS DISTINCT FROM ARRAY['overgang_nr','status_foer']
       OR jsonb_typeof(v_val->'status_foer') IS DISTINCT FROM 'string' OR jsonb_typeof(v_val->'overgang_nr') IS DISTINCT FROM 'number'
       OR v_val->>'status_foer' IS DISTINCT FROM v_import.status
       OR (v_val->>'overgang_nr') !~ '^[0-9]+$'
       OR (v_val->>'overgang_nr')::integer IS DISTINCT FROM (
            SELECT count(*) FROM private.creation_import_batch c
              JOIN private.reimport_batch b ON b.id=c.batch_id
              JOIN private.reimport_authorization a ON a.id=b.authorization_id
             WHERE c.import_id=p_import_id AND a.expected_counts ?| ARRAY['import_activate','import_hide','import_reverse'])
    THEN
      RAISE EXCEPTION 'IMPORT_OVERGANG_TILSTAND_AFVIGER';
    END IF;
  ELSIF (v_foer->'expected_counts') ?| ARRAY['import_activate','import_hide','import_reverse'] THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  IF v_auth_source IS DISTINCT FROM v_import.source_id
     OR NOT v_import.profiles @> jsonb_build_array(jsonb_build_object('profile_id',v_auth_profil,'profile_sha256',v_auth_sha)) THEN
    RAISE EXCEPTION 'IMPORT_BATCH_GRUNDLAG_UGYLDIG';
  END IF;
  -- B41a: en overgang genafspilles aldrig. Et match på kilde, profil, manifest- og preview-hash (reimport_batch har et unikt
  -- replay-indeks) afvises FØR autorisationen forbruges; kalderen udsteder en ny autorisation med et nyt preview-hash.
  IF p_overgang AND EXISTS (SELECT 1 FROM private.reimport_batch b JOIN private.reimport_authorization a ON a.id=p_authorization_id
       WHERE b.source_id=a.source_id AND b.profile_id=a.profile_id AND b.profile_sha256=a.profile_sha256
         AND b.manifest_sha256=a.manifest_sha256 AND b.preview_sha256=a.preview_sha256 AND b.principal_id=v_actor) THEN
    RAISE EXCEPTION 'IMPORT_OVERGANG_KRAEVER_NY_AUTORISATION';
  END IF;
  v_batch:=private.begin_reimport_kerne(p_authorization_id,p_manifest_sha256,p_preview_sha256);
  SELECT to_jsonb(a) INTO v_efter FROM private.reimport_authorization a WHERE a.id=p_authorization_id;
  -- Kun kolonnenavnene; reimport_authorization er audit, ikke skelet, så ingen værdier (Ruling 7).
  SELECT array_agg(n.key ORDER BY n.key COLLATE "C") INTO v_kolonner
    FROM jsonb_each(v_efter) n WHERE n.value IS DISTINCT FROM v_foer->n.key;
  v_pk:=private.creation_import_pk('private.reimport_authorization',v_efter);
  SELECT status INTO v_status FROM private.reimport_batch WHERE id=v_batch;
  -- Et forældet elementmærke fra før begin må ikke mærke begins audit-rækker (Ruling 11).
  PERFORM set_config('app.creation_import_element','',true);
  IF v_status='open' THEN
    IF (v_foer->'expected_counts') ? 'interpretation_proposals' THEN
      IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_ISOLATION';
      END IF;
      IF EXISTS (SELECT 1 FROM private.creation_import_godkendelse g
                 WHERE g.import_id=p_import_id AND g.koersel=v_import.koersel) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_S3_LUKKET';
      END IF;
    END IF;
    INSERT INTO private.creation_import_batch(batch_id,import_id,begin_xid,koersel)
    VALUES(v_batch,p_import_id,pg_current_xact_id(),v_import.koersel);
    PERFORM private.creation_import_log(v_batch,'private.reimport_authorization',v_pk,'UPDATE','audit',
      v_kolonner,NULL,NULL);
    PERFORM private.creation_import_log(v_batch,'private.reimport_batch',
      private.creation_import_pk('private.reimport_batch',(SELECT to_jsonb(b) FROM private.reimport_batch b WHERE b.id=v_batch)),
      'INSERT','audit',NULL,NULL,NULL);
    PERFORM set_config('app.creation_import_batch',v_batch::text,true);
  ELSIF v_status='finalized' THEN
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_batch WHERE batch_id=v_batch AND import_id=p_import_id) THEN
      RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_batch
                    WHERE batch_id=v_batch AND import_id=p_import_id AND koersel=v_import.koersel) THEN
      RAISE EXCEPTION 'IMPORT_REPLAY_GAMMEL_KOERSEL';
    END IF;
    PERFORM private.creation_import_log(v_batch,'private.reimport_authorization',v_pk,'UPDATE','audit',
      v_kolonner,NULL,NULL);
    UPDATE private.creation_import_write
       SET element_id='replay',
           after_sha256=private.creation_import_after_sha('private.reimport_authorization',v_pk)
     WHERE batch_id=v_batch AND seq=(SELECT max(seq) FROM private.creation_import_write WHERE batch_id=v_batch);
  ELSE
    RAISE EXCEPTION 'IMPORT_BATCH_UGYLDIG';
  END IF;
  RETURN v_batch;
END $$;

-- Basens personopslag for fortrydelsens kopier (a76db943): fortolkningskopier er personfri.
CREATE OR REPLACE FUNCTION private.import_fortryd_personer(p_tabel text, p_row jsonb)
RETURNS bigint[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  IF p_tabel NOT IN ('person','person_external_id','family_member','person_slaegt_membership','person_lineage_membership',
      'slaegtsnavn_karantaene','private.creation_import_udskudt','private.source_persona_identity','private.source_persona_identity_event',
      'family','fact','narrative','text_mention','private.interpretation_promotion','fact_stedform','assertion','conclusion','relation',
      'citation','private.narrative_record_publication','private.narrative_publication_event',
      'estate','organisation','place','place_navneform','private.interpretation','private.interpretation_observation',
      'private.interpretation_party') THEN
    RAISE EXCEPTION 'IMPORT_FORTRYD_PERSONER_UKENDT_TABEL' USING DETAIL=p_tabel;
  END IF;
  RETURN coalesce((SELECT array_agg(DISTINCT x ORDER BY x) FROM unnest(CASE p_tabel
    WHEN 'person' THEN ARRAY[(p_row->>'id')::bigint]
    WHEN 'person_external_id' THEN ARRAY[(p_row->>'person_id')::bigint]
    WHEN 'family_member' THEN ARRAY[(p_row->>'person_id')::bigint]
    WHEN 'person_slaegt_membership' THEN ARRAY[(p_row->>'person_id')::bigint]
    WHEN 'person_lineage_membership' THEN ARRAY[(p_row->>'person_id')::bigint]
    WHEN 'slaegtsnavn_karantaene' THEN ARRAY[(p_row->>'person_id')::bigint]
    WHEN 'private.creation_import_udskudt' THEN ARRAY[(p_row->>'person_id')::bigint]
    WHEN 'private.source_persona_identity' THEN ARRAY[(p_row->>'canonical_person_id')::bigint]
    WHEN 'private.source_persona_identity_event' THEN ARRAY[(p_row->>'canonical_person_id')::bigint]
    WHEN 'family' THEN private.import_fortryd_entitet('family',(p_row->>'id')::bigint)
    WHEN 'fact' THEN private.import_fortryd_entitet(p_row->>'subjekt_type',(p_row->>'subjekt_id')::bigint)
    WHEN 'narrative' THEN private.import_fortryd_entitet(p_row->>'subjekt_type',(p_row->>'subjekt_id')::bigint)
      || coalesce((SELECT array_agg(y) FROM (SELECT unnest(private.import_fortryd_entitet(tm.maal_type,tm.maal_id)) y
                      FROM public.text_mention tm WHERE tm.kilde_type='narrative' AND tm.kilde_id=(p_row->>'id')::bigint) q),'{}')
    WHEN 'text_mention' THEN private.import_fortryd_entitet(p_row->>'kilde_type',(p_row->>'kilde_id')::bigint)
      || private.import_fortryd_entitet(p_row->>'maal_type',(p_row->>'maal_id')::bigint)
    WHEN 'private.interpretation_promotion' THEN private.import_fortryd_entitet(p_row->>'target_type',(p_row->>'target_id')::bigint)
    WHEN 'fact_stedform' THEN private.import_fortryd_entitet('fact',(p_row->>'fact_id')::bigint)
    WHEN 'estate' THEN '{}'::bigint[] WHEN 'organisation' THEN '{}'::bigint[] WHEN 'place' THEN '{}'::bigint[]
    WHEN 'place_navneform' THEN '{}'::bigint[] WHEN 'private.interpretation' THEN '{}'::bigint[]
    WHEN 'private.interpretation_observation' THEN '{}'::bigint[] WHEN 'private.interpretation_party' THEN '{}'::bigint[]
    WHEN 'assertion' THEN private.import_fortryd_entitet(p_row->>'target_type',(p_row->>'target_id')::bigint)
    WHEN 'conclusion' THEN private.import_fortryd_entitet(p_row->>'target_type',(p_row->>'target_id')::bigint)
    WHEN 'relation' THEN private.import_fortryd_entitet(p_row->>'subjekt_type',(p_row->>'subjekt_id')::bigint)
                         || private.import_fortryd_entitet(p_row->>'objekt_type',(p_row->>'objekt_id')::bigint)
    WHEN 'citation' THEN coalesce((SELECT private.import_fortryd_entitet(a.target_type,a.target_id)
                                     FROM public.assertion a WHERE a.id=(p_row->>'assertion_id')::bigint),'{}')
    WHEN 'private.narrative_record_publication' THEN coalesce((SELECT private.import_fortryd_entitet(n.subjekt_type,n.subjekt_id)
                                     FROM public.narrative n WHERE n.id=(p_row->>'narrative_id')::bigint),'{}')
    WHEN 'private.narrative_publication_event' THEN coalesce((SELECT private.import_fortryd_entitet(n.subjekt_type,n.subjekt_id)
                                     FROM public.narrative n WHERE n.id=(p_row->>'narrative_id')::bigint),'{}')
    ELSE NULL END) x WHERE x IS NOT NULL),'{}')
    -- S1: lukket liste (fail closed). En tabel uden for listen over personbærende og personfri tabeller afviser kopieringen.
    ;
END $$;

-- Basens ti funktioner, der slår kildens seneste kandidatkørsel op med ORDER BY run_seq DESC LIMIT 1 (a76db943); hjælperen droppes bagefter.
CREATE OR REPLACE FUNCTION public.red_source_persona_queue(
  p_status text DEFAULT NULL, p_source_id bigint DEFAULT NULL,
  p_cursor uuid DEFAULT NULL, p_page_size integer DEFAULT 50, p_mention_role text DEFAULT NULL
) RETURNS TABLE(
  source_persona_id uuid, source_id bigint, persona_key text,
  decision_status text, version integer, canonical_person_id bigint, mention_count bigint,
  best_tier text, reason text, mention_role text
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  IF auth.uid() IS NULL OR public.current_rolle()<>'redaktion' THEN RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('proposed','accepted','rejected','unresolved','superseded','new_person_needed',
                                               'duplicate_unresolved') THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_STATUS_INVALID';
  END IF;
  -- Trin 5b: rollefilter (hovedperson/ægtefælle).
  IF p_mention_role IS NOT NULL AND p_mention_role NOT IN ('primary','spouse') THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_STATUS_INVALID';
  END IF;
  RETURN QUERY
  SELECT persona.id,persona.source_id,persona.persona_key,
         coalesce(identity_state.decision_status,'proposed'),coalesce(identity_state.version,0),
         identity_state.canonical_person_id,
         (SELECT count(*) FROM private.source_persona_mention pm WHERE pm.persona_id=persona.id),
         (SELECT c.tier FROM private.source_persona_identity_candidate c
           WHERE c.source_persona_id=persona.id AND c.rank=1
             AND c.run_id=(SELECT r.id FROM private.source_persona_identity_candidate_run r
                            WHERE r.source_id=persona.source_id ORDER BY r.run_seq DESC LIMIT 1)),
         coalesce(identity_state.evidence->>'reason',
                  CASE WHEN identity_state.evidence->>'duplicate_binding'='rank' THEN 'duplicate_unresolved' END),
         (SELECT spm.mention_role FROM private.source_persona_mention spm WHERE spm.persona_id=persona.id ORDER BY spm.ordinal LIMIT 1)
    FROM private.source_persona persona
    LEFT JOIN private.source_persona_identity identity_state ON identity_state.source_persona_id=persona.id
   WHERE (p_source_id IS NULL OR persona.source_id=p_source_id)
     AND (p_cursor IS NULL OR persona.id>p_cursor)
     AND NOT private.persona_awaiting_control(persona.id)
     AND (p_mention_role IS NULL OR EXISTS (SELECT 1 FROM private.source_persona_mention spm
                                             WHERE spm.persona_id=persona.id AND spm.mention_role=p_mention_role))
     AND (p_status IS NULL
          OR (p_status='new_person_needed' AND identity_state.decision_status='unresolved'
              AND identity_state.evidence->>'reason'='new_person_needed')
          -- Dubletreglen (decisions 2026-10-25): accepteret til bedst rangerede, ægteskabet venter på redaktøren.
          OR (p_status='duplicate_unresolved' AND identity_state.decision_status='accepted'
              AND identity_state.evidence->>'duplicate_binding'='rank')
          OR (p_status NOT IN ('new_person_needed','duplicate_unresolved')
              AND coalesce(identity_state.decision_status,'proposed')=p_status))
   ORDER BY persona.id
   LIMIT greatest(1,least(coalesce(p_page_size,50),100));
END $$;
CREATE OR REPLACE FUNCTION public.red_source_persona_detail(p_source_persona_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.current_rolle()<>'redaktion' THEN
    RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN';
  END IF;
  SELECT jsonb_build_object(
    'persona',jsonb_build_object('source_persona_id',persona.id,'source_id',persona.source_id,
      'persona_key',persona.persona_key,'decision_status',coalesce(identity_state.decision_status,'proposed'),
      'version',coalesce(identity_state.version,0),'canonical_person_id',identity_state.canonical_person_id),
    'mentions',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'mention_kind',mention.mention_kind,'mention_role',persona_mention.mention_role,
      'verbatim_text',mention.verbatim_text,'observation_kind',observation.observation_kind,
      'page_from',observation.page_from,'page_to',observation.page_to,
      -- Trin 6a (Task 7): flere versioner kan være foretrukne efter to revisioner (tabellen er append-only);
      -- 'current' er den ene, helpost_text_current vælger.
      'text_versions',coalesce((SELECT jsonb_agg(jsonb_build_object('version',text_version.version,
        'verbatim_text',text_version.verbatim_text,'preferred',text_version.is_preferred,
        'current',text_version.id IS NOT DISTINCT FROM (SELECT c.text_id FROM private.helpost_text_current(observation.id) c))
        ORDER BY text_version.version) FROM private.source_observation_text text_version
        WHERE text_version.observation_id=observation.id),'[]'::jsonb))
      ORDER BY persona_mention.ordinal)
      FROM private.source_persona_mention persona_mention
      JOIN private.source_mention mention ON mention.id=persona_mention.mention_id
      JOIN private.source_observation observation ON observation.id=mention.observation_id
      WHERE persona_mention.persona_id=persona.id),'[]'::jsonb),
    'placements',coalesce((SELECT jsonb_agg(jsonb_build_object('placement_role',persona_placement.placement_role,
      'printed_number',record_placement.printed_number,'generation_label_raw',record_placement.generation_label_raw))
      FROM private.source_persona_placement_current persona_placement
      JOIN private.source_record_placement_current record_placement ON record_placement.id=persona_placement.record_placement_id
      WHERE persona_placement.source_persona_id=persona.id
        AND persona_placement.decision_status='accepted'
        AND record_placement.decision_status='accepted'),'[]'::jsonb),
    -- Bevarer også modstridende/tvivlsomme fortolkninger som læsbar kontekst.
    'interpretations',coalesce((SELECT jsonb_agg(jsonb_build_object('predicate',interpretation.predicate,
      'value',interpretation.value,'status',interpretation.status,'confidence',interpretation.confidence,
      'derivation_kind',interpretation.derivation_kind) ORDER BY interpretation.created_at)
      FROM private.interpretation interpretation
      WHERE interpretation.source_persona_id=persona.id),'[]'::jsonb),
    'candidates',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'candidate_id',c.id,'run_id',c.run_id,'rank',c.rank,'score',c.score,'tier',c.tier,'basis',c.basis,
        'person_id',p.id,'person_name',p.visning_navn,'born',p.visning_foedt,'died',p.visning_doed,
        -- Trin 5b: kandidatvisning — titler, egen post og familie med hovedpersonen.
        'titles',coalesce((SELECT jsonb_agg(DISTINCT a.vaerdi_tekst) FROM fact f JOIN conclusion k ON k.target_type='fact' AND k.target_id=f.id
                            JOIN assertion a ON a.id=k.valgt_assertion_id WHERE f.subjekt_type='person' AND f.subjekt_id=p.id AND f.faktatype='titel'),'[]'::jsonb),
        'own_post_key',(SELECT sr.record_key FROM private.source_persona_identity i2
            JOIN private.source_persona_mention spm ON spm.persona_id=i2.source_persona_id AND spm.mention_role='primary'
            JOIN private.source_mention sm ON sm.id=spm.mention_id
            JOIN private.source_observation o ON o.id=sm.observation_id AND o.parent_observation_id IS NULL
            JOIN private.source_record_anchor_current ac ON ac.occurrence_id=o.occurrence_id AND ac.decision_status='accepted'
            JOIN private.source_record sr ON sr.id=ac.source_record_id
           WHERE i2.canonical_person_id=p.id AND i2.decision_status='accepted' ORDER BY sr.record_key LIMIT 1),
        'family_id',(SELECT (f->>'family_id')::bigint FROM jsonb_array_elements(private.persona_family_context(persona.id)->'families') f
                      WHERE f->'partners' @> to_jsonb(p.id) LIMIT 1),
        'ordinal',(SELECT (f->>'ordinal')::int FROM jsonb_array_elements(private.persona_family_context(persona.id)->'families') f
                      WHERE f->'partners' @> to_jsonb(p.id) LIMIT 1)) ORDER BY c.rank)
      FROM private.source_persona_identity_candidate c
      JOIN public.person p ON p.id=c.candidate_person_id
      WHERE c.source_persona_id=persona.id
        AND c.run_id=(SELECT r.id FROM private.source_persona_identity_candidate_run r
                       WHERE r.source_id=persona.source_id ORDER BY r.run_seq DESC LIMIT 1)),'[]'::jsonb),
    -- Trin 5b: hvor ægtefællen står (hovedpersonens post og ægteskabets nummer).
    'family_context',(SELECT jsonb_build_object('principal_record_key',
        (SELECT sr.record_key FROM private.source_persona_mention spm JOIN private.source_mention sm ON sm.id=spm.mention_id
           JOIN private.source_observation o ON o.id=sm.observation_id
           JOIN private.source_record_anchor_current ac ON ac.occurrence_id=o.occurrence_id AND ac.decision_status='accepted'
           JOIN private.source_record sr ON sr.id=ac.source_record_id
          WHERE spm.persona_id=persona.id AND spm.mention_role='spouse' LIMIT 1),
        'marriage_ordinal',(fc->>'marriage_ordinal')::int)
      FROM private.persona_family_context(persona.id) fc WHERE fc IS NOT NULL),
    -- Trin 5b 2b-i (spec §6.2): hovedpersonens faktiske partnere og en udledt årsag til, at sagen står i køen.
    'principal_partners',coalesce((SELECT jsonb_agg(jsonb_build_object('person_id',pp.id,'family_id',(f->>'family_id')::bigint,
        'name',coalesce(pp.visning_fuldt_navn,pp.visning_navn),'born',pp.visning_foedt,'died',pp.visning_doed,
        'ordinal',(f->>'ordinal')::int,'konfidens',f->'konfidens') ORDER BY (f->>'family_id')::bigint,pp.id)
      FROM jsonb_array_elements(private.persona_family_context(persona.id)->'families') f
      CROSS JOIN LATERAL jsonb_array_elements_text(f->'partners') pid
      JOIN public.person pp ON pp.id=pid::bigint),'[]'::jsonb),
    'review_reason',CASE
      WHEN coalesce(identity_state.decision_status,'proposed')<>'proposed'
        OR NOT EXISTS (SELECT 1 FROM private.source_persona_mention m WHERE m.persona_id=persona.id AND m.mention_role='spouse') THEN NULL
      WHEN private.persona_family_context(persona.id) IS NULL THEN 'context_unavailable'
      WHEN jsonb_array_length(private.persona_family_context(persona.id)->'families')=0 THEN 'principal_no_family'
      WHEN EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c
                    CROSS JOIN LATERAL jsonb_array_elements(private.persona_family_context(persona.id)->'families') f
                    WHERE c.source_persona_id=persona.id AND c.rank=1
                      AND c.run_id=(SELECT r.id FROM private.source_persona_identity_candidate_run r
                                     WHERE r.source_id=persona.source_id ORDER BY r.run_seq DESC LIMIT 1)
                      AND f->'partners' @> to_jsonb(c.candidate_person_id)) THEN 'partner_is_candidate'
      ELSE 'partner_not_candidate' END,
    -- Synlig, ikke blokerende: målarkitekturen kræver, at kollisioner vises.
    'collisions',coalesce((SELECT jsonb_agg(DISTINCT jsonb_build_object('person_id',other.canonical_person_id,'persona_key',op.persona_key))
      FROM private.source_persona_identity other
      JOIN private.source_persona op ON op.id=other.source_persona_id
      WHERE other.decision_status='accepted' AND op.source_id=persona.source_id AND op.id<>persona.id
        AND other.canonical_person_id IN (SELECT c.candidate_person_id FROM private.source_persona_identity_candidate c
                                           WHERE c.source_persona_id=persona.id
                                             AND c.run_id=(SELECT r.id FROM private.source_persona_identity_candidate_run r
                                                            WHERE r.source_id=persona.source_id ORDER BY r.run_seq DESC LIMIT 1))),'[]'::jsonb)
  ) INTO v_result
  FROM private.source_persona persona
  LEFT JOIN private.source_persona_identity identity_state ON identity_state.source_persona_id=persona.id
  WHERE persona.id=p_source_persona_id;
  IF v_result IS NULL THEN RAISE EXCEPTION 'EVIDENCE_PERSONA_NOT_FOUND'; END IF;
  RETURN v_result;
END $$;
CREATE OR REPLACE FUNCTION public.red_afgoer_source_persona(
  p_source_persona_id uuid, p_expected_version integer, p_action text,
  p_canonical_person_id bigint, p_note text, p_context jsonb DEFAULT '{}'::jsonb
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_status text; v_basis text; v_evidence jsonb; v_cand record; v_source bigint; v_current_run uuid;
  v_ctx jsonb:=coalesce(p_context,'{}'::jsonb); v_person bigint:=p_canonical_person_id;
  -- record, ikke %ROWTYPE: kontroltabellerne oprettes i 5b-sektionen EFTER denne funktion, og plpgsql
  -- binder %ROWTYPE ved CREATE.
  v_smp record; v_seal record; v_pos text; v_dup jsonb; v_fam_pos text[]; v_bind text; v_fc jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.current_rolle()<>'redaktion' THEN RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN'; END IF;
  v_basis:=coalesce(v_ctx->>'basis','web_detail');
  IF jsonb_typeof(v_ctx)<>'object'
     OR EXISTS (SELECT 1 FROM jsonb_object_keys(v_ctx) k
                 WHERE k NOT IN ('basis','candidate_id','run_id','sheet_sha256','rows_sha256','line','control_run_id','display_position',
                                 'display_positions','deceased'))
     OR (v_ctx ? 'candidate_id') <> (v_ctx ? 'run_id')
     OR p_action NOT IN ('same','different','unresolved','new_person_needed')
     OR nullif(btrim(p_note),'') IS NULL
     OR (p_action<>'same' AND p_canonical_person_id IS NOT NULL)
     OR v_basis NOT IN ('web_detail','human_sheet')
     OR (v_basis='human_sheet' AND (coalesce(v_ctx->>'sheet_sha256','') !~ '^[0-9a-f]{64}$'
                                   OR coalesce(v_ctx->>'rows_sha256','') !~ '^[0-9a-f]{64}$'
                                   OR coalesce(v_ctx->>'line','') !~ '^[1-9][0-9]*$'))
     -- Trin 5b 2b-ii (spec §5.4): afdød efter aldersreglen, kun på et arks new_person_needed.
     OR (v_ctx ? 'deceased' AND (
          p_action<>'new_person_needed' OR v_basis<>'human_sheet'
       OR jsonb_typeof(v_ctx->'deceased')<>'object'
       OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(v_ctx->'deceased') k)
          <> ARRAY['clause_years','cutoff_year','rule']
       OR v_ctx#>>'{deceased,rule}' IS DISTINCT FROM 'aarstal-120-v1'
       OR v_ctx#>>'{deceased,cutoff_year}' IS DISTINCT FROM '1906'
       OR jsonb_typeof(v_ctx#>'{deceased,clause_years}')<>'array'
       OR jsonb_array_length(v_ctx#>'{deceased,clause_years}')=0
       OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_ctx#>'{deceased,clause_years}') y
                   WHERE jsonb_typeof(y)<>'number' OR (y#>>'{}') !~ '^[0-9]{4}$' OR (y#>>'{}')::int>1906))) THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_DECISION_INVALID';
  END IF;
  SELECT source_id INTO v_source FROM private.source_persona WHERE id=p_source_persona_id;
  IF v_source IS NULL THEN RAISE EXCEPTION 'EVIDENCE_PERSONA_BASIS_REQUIRED'; END IF;
  -- Delt kildelås: kandidatwriteren tager den eksklusivt (Task 2), så en ny kørsel ikke
  -- kan indsættes mellem aktualitetskontrollen nedenfor og denne transaktions commit.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  -- Trin 6b: en publiceringspersona kan ikke afgøres, før identitetsbatchen er finaliseret.
  IF private.persona_awaiting_control(p_source_persona_id) THEN RAISE EXCEPTION 'IDENTITY_AWAITING_PUBLICATION_CONTROL'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.source_persona_mention WHERE persona_id=p_source_persona_id) THEN
    RAISE EXCEPTION 'EVIDENCE_PERSONA_BASIS_REQUIRED';
  END IF;
  v_status:=CASE p_action WHEN 'same' THEN 'accepted' WHEN 'different' THEN 'rejected' ELSE 'unresolved' END;
  v_evidence:=jsonb_build_object('note',btrim(p_note),'action',p_action,'basis',v_basis);
  IF p_action='new_person_needed' THEN v_evidence:=v_evidence||'{"reason":"new_person_needed"}'; END IF;

  -- Trin 5b (spec §7.1): en stikprøvesag i en registreret, endnu ikke forseglet kørsel (hvis kandidatkørsel
  -- stadig er den gældende) kan slet ikke afgøres — ellers kunne den afgøres uden om arket og »vaskes« bagefter.
  IF EXISTS (SELECT 1 FROM private.identity_control_sample s JOIN private.identity_control_run r ON r.id=s.control_run_id
              WHERE s.source_persona_id=p_source_persona_id
                AND NOT EXISTS (SELECT 1 FROM private.identity_control_event e WHERE e.control_run_id=r.id)
                AND r.candidate_run_id=(SELECT cr.id FROM private.source_persona_identity_candidate_run cr
                                         WHERE cr.source_id=r.source_id ORDER BY cr.run_seq DESC LIMIT 1)) THEN
    RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_NOT_SEALED';
  END IF;
  -- En sag i en forseglet, aktiv kontrolkørsel afgøres kun fra arket.
  SELECT s.* INTO v_smp FROM private.identity_control_sample s
   WHERE s.source_persona_id=p_source_persona_id
     AND (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=s.control_run_id ORDER BY e.seq DESC LIMIT 1)='sealed';
  IF FOUND THEN
    SELECT * INTO v_seal FROM private.identity_control_event WHERE control_run_id=v_smp.control_run_id AND status='sealed';
    IF v_basis<>'human_sheet' OR v_ctx->>'control_run_id' IS DISTINCT FROM v_smp.control_run_id::text
       OR v_ctx ? 'candidate_id' OR v_ctx->>'sheet_sha256' IS DISTINCT FROM v_seal.sheet_sha256
       OR v_ctx->>'rows_sha256' IS DISTINCT FROM v_seal.rows_sha256
       OR p_expected_version IS DISTINCT FROM v_smp.identity_version
       OR (p_action='same' AND p_canonical_person_id IS NULL) <> (v_ctx ? 'display_position') THEN
      RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID';
    END IF;
    v_evidence:=v_evidence||jsonb_build_object('control_run_id',v_smp.control_run_id);
    IF v_ctx ? 'display_position' THEN
      v_pos:=v_ctx->>'display_position';
      IF v_pos !~ '^[1-3]$' OR NOT v_smp.mapping ? v_pos THEN RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID'; END IF;
      SELECT c.id,c.run_id,c.rank,c.candidate_person_id INTO v_cand
        FROM private.source_persona_identity_candidate c WHERE c.id=(v_smp.mapping->>v_pos)::uuid;
      v_person:=v_cand.candidate_person_id;
      v_evidence:=v_evidence||jsonb_build_object('candidate_id',v_cand.id,'run_id',v_cand.run_id,
        'candidate_rank',v_cand.rank,'display_position',v_pos::int);
    END IF;
    -- Spec §23.4 (errata 2026-10-10): `1=2` — flere pladser er samme individ (dublet i basen). Stigende, uden
    -- gentagelser, 2-3 pladser i mappingen, og den laveste er display_position i konteksten. Writeren ser aldrig
    -- 'expected'; status afgør enigheden. Dubletparret gemmes til del 2's samme_som-arbejde.
    -- Bindingen (decisions 2026-10-25, dubletreglen; retter pkt. 6) afhænger ikke af den blandede visningsplads:
    -- den post, der står som partner i en familie med hovedpersonen, vinder; står ingen eller flere der, den bedst
    -- rangerede kandidat, og evidensen markerer dubletten som uafklaret (ægteskabet bliver stående som forslag).
    IF v_ctx ? 'display_positions' THEN
      v_dup:=v_ctx->'display_positions';
      IF NOT v_ctx ? 'display_position' OR jsonb_typeof(v_dup)<>'array' OR jsonb_array_length(v_dup) NOT BETWEEN 2 AND 3
         OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_dup) e WHERE jsonb_typeof(e)<>'number' OR e::text !~ '^[1-3]$') THEN
        RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID';
      END IF;
      IF v_dup->>0<>v_pos
         OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_dup) WITH ORDINALITY e(v,o)
                     WHERE NOT v_smp.mapping ? e.v OR (o>1 AND e.v::int<=(v_dup->>(o::int-2))::int)) THEN
        RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID';
      END IF;
      -- En dublet skal være navnefæller efter udvælgelsens regel (§23.3 pkt. 3): samme visningsnavn eller fulde navn
      -- som den laveste plads. Ellers kunne `1=2=3` altid tælle som enighed (final review I1).
      IF EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_dup) e
                   JOIN private.source_persona_identity_candidate c ON c.id=(v_smp.mapping->>e)::uuid
                   JOIN public.person p ON p.id=c.candidate_person_id,
                   public.person f
                  WHERE f.id=v_person
                    AND NOT coalesce(lower(btrim(p.visning_navn))=lower(btrim(f.visning_navn)),false)
                    AND NOT coalesce(lower(btrim(p.visning_fuldt_navn))=lower(btrim(f.visning_fuldt_navn)),false)) THEN
        RAISE EXCEPTION 'IDENTITY_CONTROL_DUPLICATE_NOT_HOMONYM';
      END IF;
      v_fc:=private.persona_family_context(p_source_persona_id);
      SELECT coalesce(array_agg(e.v ORDER BY e.v),'{}') INTO v_fam_pos FROM jsonb_array_elements_text(v_dup) e(v)
        JOIN private.source_persona_identity_candidate c ON c.id=(v_smp.mapping->>e.v)::uuid
       WHERE c.candidate_person_id IN (
         SELECT pt::bigint FROM jsonb_array_elements(coalesce(v_fc->'families','[]'::jsonb)) f,
                LATERAL jsonb_array_elements_text(f->'partners') pt);
      IF cardinality(v_fam_pos)=1 THEN
        v_bind:=v_fam_pos[1];
      ELSE
        SELECT e.v INTO v_bind FROM jsonb_array_elements_text(v_dup) e(v)
          JOIN private.source_persona_identity_candidate c ON c.id=(v_smp.mapping->>e.v)::uuid
         -- hovedpersonen selv vælges aldrig foran en anden post (review 2026-10-25, fund 3)
         ORDER BY c.candidate_person_id IS NOT DISTINCT FROM private.spouse_principal_person(p_source_persona_id), c.rank, e.v::int
         LIMIT 1;
      END IF;
      SELECT c.id,c.run_id,c.rank,c.candidate_person_id INTO v_cand
        FROM private.source_persona_identity_candidate c WHERE c.id=(v_smp.mapping->>v_bind)::uuid;
      v_person:=v_cand.candidate_person_id;
      v_evidence:=v_evidence||jsonb_build_object('candidate_id',v_cand.id,'run_id',v_cand.run_id,
        'candidate_rank',v_cand.rank,'display_position',v_bind::int,
        'duplicate_binding',CASE WHEN cardinality(v_fam_pos)=1 THEN 'family' ELSE 'rank' END,
        'duplicate_family_matches',CASE WHEN v_fc IS NULL THEN NULL ELSE cardinality(v_fam_pos) END);
      v_evidence:=v_evidence||jsonb_build_object('display_positions',v_dup,'same_individual_person_ids',
        (SELECT jsonb_agg(c.candidate_person_id ORDER BY e.o) FROM jsonb_array_elements_text(v_dup) WITH ORDINALITY e(v,o)
           JOIN private.source_persona_identity_candidate c ON c.id=(v_smp.mapping->>e.v)::uuid));
    END IF;
  ELSIF v_ctx ? 'control_run_id' OR v_ctx ? 'display_position' OR v_ctx ? 'display_positions' THEN
    RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_CONTEXT_INVALID';
  ELSIF v_ctx ? 'candidate_id' THEN
    SELECT c.id,c.run_id,c.rank,c.source_persona_id,c.candidate_person_id INTO v_cand
      FROM private.source_persona_identity_candidate c WHERE c.id=(v_ctx->>'candidate_id')::uuid;
    IF NOT FOUND OR v_cand.run_id<>(v_ctx->>'run_id')::uuid OR v_cand.source_persona_id<>p_source_persona_id
       OR p_action<>'same' OR v_cand.candidate_person_id<>p_canonical_person_id THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_CANDIDATE_MISMATCH';
    END IF;
    SELECT r.id INTO v_current_run FROM private.source_persona_identity_candidate_run r
     WHERE r.source_id=v_source ORDER BY r.run_seq DESC LIMIT 1;
    IF v_current_run IS DISTINCT FROM v_cand.run_id THEN RAISE EXCEPTION 'EVIDENCE_IDENTITY_CANDIDATE_RUN_STALE'; END IF;
    v_evidence:=v_evidence||jsonb_build_object('candidate_id',v_cand.id,'run_id',v_cand.run_id,'candidate_rank',v_cand.rank);
  END IF;
  IF p_action='same' AND v_person IS NULL THEN RAISE EXCEPTION 'EVIDENCE_IDENTITY_DECISION_INVALID'; END IF;
  IF v_basis='human_sheet' THEN
    v_evidence:=v_evidence||jsonb_build_object('sheet_sha256',v_ctx->>'sheet_sha256',
      'rows_sha256',v_ctx->>'rows_sha256','line',(v_ctx->>'line')::int);
  END IF;
  IF v_ctx ? 'deceased' THEN v_evidence:=v_evidence||jsonb_build_object('deceased',v_ctx->'deceased'); END IF;
  RETURN private.decide_source_persona_identity(p_source_persona_id,v_person,p_expected_version,v_status,v_evidence,'human');
END $$;
CREATE OR REPLACE FUNCTION private.write_publication_identity(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE
  v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE; v_profile private.reimport_writer_profile%ROWTYPE;
  v_run private.source_persona_identity_candidate_run%ROWTYPE; v_latest uuid; v_record private.source_record%ROWTYPE;
  v_persona uuid; v_person bigint; v_binding uuid; v_answer text; v_outcome text; v_pre record; v_pb record;
  v_evidence jsonb; v_status text; v_target bigint; v_version integer; v_origin text; v_receipt jsonb;
  c_keys constant text[]:=ARRAY['answer','binding_id','binding_status','candidate_run_id','candidates_sha256',
    'expected_identity_version','outcome','person_id','persona_batch_id','rows_sha256','same_as_hint_person_id','sheet_line',
    'sheet_sha256','source_persona_id'];
  c_uuid constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
  -- (0) Codex 6B-02: kontrollen af seneste kørsel og bindingen skal læse efter kandidatlåsen. Under REPEATABLE READ/
  -- SERIALIZABLE er snapshottet taget før låsen og kan godtage en forældet kørsel; kun READ COMMITTED godtages.
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'PUBLICATION_IDENTITY_ISOLATION'; END IF;
  -- (1)
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  IF public.narrative_record_contract_version()<>2 THEN RAISE EXCEPTION 'REIMPORT_NARRATIVE_RECORD_CONTRACT_REQUIRED'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  PERFORM private.require_reimport_writer_editor();
  PERFORM private.lock_reimport_writer(v_batch.source_id,v_batch.profile_id);
  -- Eksklusiv kildelås: ingen ny kandidatkørsel kan registreres mellem efterprøvningen og commit.
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  SELECT * INTO v_profile FROM private.reimport_writer_profile
   WHERE source_id=v_batch.source_id AND profile_id=v_batch.profile_id AND profile_sha256=v_batch.profile_sha256;
  IF NOT FOUND OR v_auth.id IS NULL OR v_auth.source_id<>v_batch.source_id OR v_auth.profile_id<>v_batch.profile_id
     OR v_auth.profile_sha256<>v_batch.profile_sha256
     OR NOT v_auth.authorized_elements ? p_element_id
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF jsonb_typeof(p_payload)<>'object'
     OR ARRAY(SELECT key FROM jsonb_object_keys(p_payload) key ORDER BY key COLLATE "C")<>c_keys
     OR EXISTS (SELECT 1 FROM unnest(ARRAY['binding_id','binding_status','candidate_run_id','candidates_sha256','outcome',
                                           'persona_batch_id','source_persona_id']) k
                 WHERE jsonb_typeof(p_payload->k) IS DISTINCT FROM 'string')
     OR coalesce(p_payload->>'binding_id','') !~ c_uuid OR coalesce(p_payload->>'candidate_run_id','') !~ c_uuid
     OR coalesce(p_payload->>'persona_batch_id','') !~ c_uuid OR coalesce(p_payload->>'source_persona_id','') !~ c_uuid
     OR coalesce(p_payload->>'candidates_sha256','') !~ '^[0-9a-f]{64}$'
     OR p_payload->>'binding_status'<>'published'
     OR jsonb_typeof(p_payload->'expected_identity_version') IS DISTINCT FROM 'number'
     OR (p_payload->>'expected_identity_version') !~ '^(0|[1-9][0-9]{0,8})$'
     OR jsonb_typeof(p_payload->'person_id') IS DISTINCT FROM 'number' OR (p_payload->>'person_id') !~ '^-?[0-9]{1,18}$'
     OR p_payload->>'outcome' NOT IN ('enig','svag','uenig','navnefaelle','ingen_kandidat')
     OR jsonb_typeof(p_payload->'answer') NOT IN ('null','string')
     OR (jsonb_typeof(p_payload->'answer')='string' AND p_payload->>'answer' NOT IN ('S','F','U'))
     -- automatiske udfald: uden svar, eller S i stikprøven (F/U stopper arket før C); uenig og navnefaelle kræver S, F eller U
     OR (p_payload->>'outcome' IN ('enig','svag','ingen_kandidat') AND coalesce(p_payload->>'answer','S')<>'S')
     OR (p_payload->>'outcome' IN ('uenig','navnefaelle') AND p_payload->>'answer' IS NULL)
     -- arkfelterne er null præcis når svaret er null; hintet kun ved S
     OR (p_payload->>'answer' IS NULL AND (jsonb_typeof(p_payload->'sheet_sha256')<>'null' OR jsonb_typeof(p_payload->'rows_sha256')<>'null'
                                           OR jsonb_typeof(p_payload->'sheet_line')<>'null'
                                           OR jsonb_typeof(p_payload->'same_as_hint_person_id')<>'null'))
     OR (p_payload->>'answer' IS NOT NULL AND (jsonb_typeof(p_payload->'sheet_sha256') IS DISTINCT FROM 'string'
                                               OR jsonb_typeof(p_payload->'rows_sha256') IS DISTINCT FROM 'string'
                                               OR coalesce(p_payload->>'sheet_sha256','') !~ '^[0-9a-f]{64}$'
                                               OR coalesce(p_payload->>'rows_sha256','') !~ '^[0-9a-f]{64}$'
                                               OR jsonb_typeof(p_payload->'sheet_line') IS DISTINCT FROM 'number'
                                               OR coalesce(p_payload->>'sheet_line','') !~ '^[1-9][0-9]{0,8}$'))
     OR jsonb_typeof(p_payload->'same_as_hint_person_id') NOT IN ('null','number')
     OR (jsonb_typeof(p_payload->'same_as_hint_person_id')='number'
         AND (p_payload->>'answer' IS DISTINCT FROM 'S' OR (p_payload->>'same_as_hint_person_id') !~ '^-?[0-9]{1,18}$'
              OR p_payload->>'same_as_hint_person_id'=p_payload->>'person_id'
              OR NOT EXISTS (SELECT 1 FROM public.person q WHERE q.id::text=p_payload->>'same_as_hint_person_id')))
     OR p_element_id<>'publication-identity:'||(p_payload->>'source_persona_id') THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_PAYLOAD_INVALID';
  END IF;
  v_persona:=(p_payload->>'source_persona_id')::uuid; v_person:=(p_payload->>'person_id')::bigint;
  v_binding:=(p_payload->>'binding_id')::uuid; v_answer:=p_payload->>'answer'; v_outcome:=p_payload->>'outcome';

  -- (2) Kandidatkørslen er kildens seneste med de kandidater, arket blev bygget af; én kørsel pr. batch.
  SELECT * INTO v_run FROM private.source_persona_identity_candidate_run WHERE id=(p_payload->>'candidate_run_id')::uuid;
  SELECT r.id INTO v_latest FROM private.source_persona_identity_candidate_run r
   WHERE r.source_id=v_batch.source_id ORDER BY r.run_seq DESC LIMIT 1;
  IF v_run.id IS NULL OR v_run.source_id<>v_batch.source_id OR v_latest IS DISTINCT FROM v_run.id
     OR v_run.candidates_sha256<>p_payload->>'candidates_sha256'
     OR EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=p_batch_id AND e.operation='publication_identity'
                  AND e.payload->>'candidate_run_id' IS DISTINCT FROM v_run.id::text) THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_RUN_STALE';
  END IF;
  -- Kørslen er i list-tilstand og omfatter personaen (en undecided-kørsels input ændres af C selv); B-batchen er
  -- finaliseret, i kildens navn, og dens publication_persona-hændelse skrev personaen.
  IF v_run.input_spec->>'mode' IS DISTINCT FROM 'list' OR NOT coalesce(v_run.input_spec->'persona_ids' ? v_persona::text,false)
     OR NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
                     WHERE e.batch_id=(p_payload->>'persona_batch_id')::uuid AND e.operation='publication_persona'
                       AND e.payload->'result_receipt'->>'source_persona_id'=v_persona::text
                       AND b.status='finalized' AND b.source_id=v_batch.source_id) THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_PAYLOAD_INVALID';
  END IF;

  -- (3) Låse: recorden først (som publiceringswriterne, så C og en tilbagetrækning serialiseres på recorden), derefter
  -- personaen og recordens bindinger. Recorden findes uden lås og efterprøves under lås i (4).
  SELECT * INTO v_pre FROM private.publication_persona_binding(v_persona);
  IF v_pre.source_record_id IS NULL THEN RAISE EXCEPTION 'PUBLICATION_IDENTITY_BINDING_DRIFT'; END IF;
  SELECT * INTO v_record FROM private.source_record WHERE id=v_pre.source_record_id AND source_id=v_batch.source_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PUBLICATION_IDENTITY_BINDING_DRIFT'; END IF;
  PERFORM 1 FROM private.source_persona WHERE id=v_persona AND source_id=v_batch.source_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PUBLICATION_IDENTITY_PAYLOAD_INVALID'; END IF;
  PERFORM 1 FROM private.narrative_record_publication WHERE source_record_id=v_record.id ORDER BY id FOR UPDATE;
  -- Trin 6b opfølgning (I2): forventet version 0, eller den aktuelle version af en fortrudt publikationsidentitet (C køres
  -- igen efter fortrydelsen). Vagten gælder alle udfald: kernens human-oprindelse (S/F/U) har ingen versionsvagt. Persona-
  -- rækken er låst, og alle identitetsskrivninger låser den først, så tilstanden kan ikke skifte før kernen.
  IF (p_payload->>'expected_identity_version')::int<>0 AND NOT private.publication_identity_reverted(v_persona) THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_VERSION_CONFLICT: expected %, current % (ikke en fortrudt publikationsidentitet)',
      p_payload->>'expected_identity_version',
      coalesce((SELECT i.version FROM private.source_persona_identity i WHERE i.source_persona_id=v_persona),0);
  END IF;

  -- (4) For alle svar og oprindelser: den primære mention ligger i recordens gældende helpost (profilens slags), bindingen
  -- er recordens eneste publicerede og er payloadens, og subjektet er payloadens person.
  SELECT * INTO v_pb FROM private.publication_persona_binding(v_persona);
  IF v_pb.source_record_id IS DISTINCT FROM v_record.id OR v_pb.binding_status IS DISTINCT FROM 'published'
     OR v_pb.binding_id IS DISTINCT FROM v_binding OR v_pb.person_id IS DISTINCT FROM v_person
     OR NOT EXISTS (SELECT 1 FROM private.record_helpost_status(v_record.id,private.writer_config_helpost_kind(v_profile.writer_config)) h
                     WHERE h.status='ok' AND h.observation_id=v_pb.observation_id)
     OR (SELECT count(*) FROM private.narrative_record_publication b WHERE b.source_record_id=v_record.id AND b.status='published')<>1 THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_BINDING_DRIFT';
  END IF;

  -- (5) Udfaldet er klassifikatorens for de gemte kandidater; ved et automatisk udfald følger svaret stikprøven.
  IF private.publication_control_outcome(v_persona,v_run.id,v_person)->>'outcome' IS DISTINCT FROM v_outcome THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_OUTCOME_MISMATCH';
  END IF;
  IF v_outcome IN ('enig','svag','ingen_kandidat')
     AND private.publication_identity_in_sample(v_persona,v_run.id)<>(v_answer IS NOT NULL) THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_SAMPLE_MISMATCH';
  END IF;

  -- (6) Kernen med den forventede version (0, eller en fortrudt publikationsidentitets aktuelle version); en anden version
  -- giver kernens EVIDENCE_IDENTITY_VERSION_CONFLICT.
  v_evidence:=jsonb_build_object('binding_id',v_binding,'candidate_run_id',v_run.id,'candidates_sha256',v_run.candidates_sha256,
    'outcome',v_outcome,'reimport_batch_id',p_batch_id,'persona_batch_id',p_payload->>'persona_batch_id')
    || CASE WHEN v_answer IS NULL THEN '{}'::jsonb
            ELSE jsonb_build_object('answer',v_answer,'sheet_sha256',p_payload->>'sheet_sha256','rows_sha256',p_payload->>'rows_sha256',
                                    'line',(p_payload->>'sheet_line')::int) END
    || CASE WHEN jsonb_typeof(p_payload->'same_as_hint_person_id')='number'
            THEN jsonb_build_object('same_as_hint_person_id',(p_payload->>'same_as_hint_person_id')::bigint) ELSE '{}'::jsonb END;
  IF v_outcome IN ('enig','svag','ingen_kandidat') THEN
    v_origin:='publication_binding'; v_status:='accepted'; v_target:=v_person;
    v_evidence:=v_evidence||jsonb_build_object('authority','narrative_record_publication');
    v_version:=private.decide_source_persona_identity(v_persona,v_target,(p_payload->>'expected_identity_version')::int,
                                                      v_status,v_evidence,'publication_binding');
  ELSE
    v_origin:='human';
    v_status:=CASE WHEN v_answer='S' THEN 'accepted' ELSE 'unresolved' END;
    v_target:=CASE WHEN v_answer='S' THEN v_person END;
    v_evidence:=v_evidence||jsonb_build_object('basis','human_sheet')
      || CASE v_answer WHEN 'F' THEN jsonb_build_object('reason','publication_binding_disputed')
                       WHEN 'U' THEN jsonb_build_object('reason','unknown') ELSE '{}'::jsonb END;
    v_version:=private.decide_source_persona_identity(v_persona,v_target,(p_payload->>'expected_identity_version')::int,
                                                      v_status,v_evidence,'human');
  END IF;

  -- (7) Hændelsen bærer persona_batch_id øverst (Task 3's frigivelse) og kvitteringen i result_receipt (fortrydelsen).
  v_receipt:=jsonb_build_object('identity_version',v_version,'origin',v_origin,'decision_status',v_status);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,canonical_person_id,payload,after_sha256)
  VALUES(p_batch_id,p_element_id,'publication_identity',v_record.record_key,v_target,
         p_payload||jsonb_build_object('result_receipt',v_receipt),
         private.reimport_canonical_json_sha256(v_receipt||jsonb_build_object('source_persona_id',v_persona,'canonical_person_id',v_target)));
  RETURN v_receipt;
END $$;
CREATE OR REPLACE FUNCTION private.verify_publication_identity_input(p_batch_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_source bigint; v_runs text[]; v_run private.source_persona_identity_candidate_run%ROWTYPE; v_latest uuid;
BEGIN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'PUBLICATION_IDENTITY_ISOLATION'; END IF;
  SELECT b.source_id INTO v_source FROM private.reimport_batch b WHERE b.id=p_batch_id;
  SELECT array_agg(DISTINCT e.payload->>'candidate_run_id') INTO v_runs
    FROM private.reimport_event e WHERE e.batch_id=p_batch_id AND e.operation='publication_identity';
  IF v_runs IS NULL THEN RETURN; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  IF cardinality(v_runs)<>1 THEN RAISE EXCEPTION 'PUBLICATION_IDENTITY_RUN_STALE'; END IF;
  SELECT * INTO v_run FROM private.source_persona_identity_candidate_run r WHERE r.id::text=v_runs[1];
  SELECT r.id INTO v_latest FROM private.source_persona_identity_candidate_run r
   WHERE r.source_id=v_source ORDER BY r.run_seq DESC LIMIT 1;
  IF v_run.id IS NULL OR v_run.source_id<>v_source OR v_latest IS DISTINCT FROM v_run.id THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_RUN_STALE';
  END IF;
  IF private.reimport_canonical_json_sha256(private.identity_candidate_input(v_run.source_id,v_run.input_spec))<>v_run.input_sha256 THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_INPUT_DRIFT';
  END IF;
  IF EXISTS (
    WITH c AS (
      SELECT DISTINCT e.payload->>'persona_batch_id' AS b, e.payload->>'source_persona_id' AS p
        FROM private.reimport_event e WHERE e.batch_id=p_batch_id AND e.operation='publication_identity'
    ), req AS (
      SELECT be.batch_id::text AS b, be.payload->'result_receipt'->>'source_persona_id' AS p
        FROM private.reimport_event be
        LEFT JOIN public.person q ON q.id=be.canonical_person_id
       WHERE be.operation='publication_persona'
         AND be.batch_id IN (SELECT c.b::uuid FROM c)
         AND NOT coalesce(q.staged,false)
         AND (EXISTS (SELECT 1 FROM c WHERE c.p=be.payload->'result_receipt'->>'source_persona_id')
              OR ((NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
                                WHERE i.source_persona_id=(be.payload->'result_receipt'->>'source_persona_id')::uuid)
                   OR private.publication_identity_reverted((be.payload->'result_receipt'->>'source_persona_id')::uuid))
                  AND EXISTS (SELECT 1 FROM private.narrative_record_publication nb
                               WHERE nb.id=(be.payload->>'binding_id')::uuid AND nb.status='published')))
    )
    (SELECT c.b,c.p FROM c EXCEPT SELECT req.b,req.p FROM req)
    UNION ALL
    (SELECT req.b,req.p FROM req EXCEPT SELECT c.b,c.p FROM c)
  ) THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_SET_MISMATCH';
  END IF;
  PERFORM private.publication_identity_in_sample(NULL,v_run.id);   -- beregner (eller genbruger) transaktionens stikprøve
  IF EXISTS (SELECT s.source_persona_id FROM pg_temp.daa_publication_identity_sample s
              WHERE s.run_id=v_run.id AND s.source_persona_id IS NOT NULL
             EXCEPT
             SELECT (e.payload->>'source_persona_id')::uuid FROM private.reimport_event e
              WHERE e.batch_id=p_batch_id AND e.operation='publication_identity') THEN
    RAISE EXCEPTION 'PUBLICATION_IDENTITY_SAMPLE_MISMATCH';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION private.control_run_status(p_control_run_id uuid)
RETURNS TABLE(status text,reason text) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE r private.identity_control_run%ROWTYPE; v_last private.identity_control_event%ROWTYPE;
  v_seal private.identity_control_event%ROWTYPE; smp private.identity_control_sample%ROWTYPE;
  v_id private.source_persona_identity%ROWTYPE; v_cur uuid; v_wait boolean:=false;
  v_ev jsonb; v_at timestamptz; v_set text[]; v_es text;
BEGIN
  SELECT * INTO r FROM private.identity_control_run WHERE id=p_control_run_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'IDENTITY_CONTROL_RUN_UNKNOWN'; END IF;
  SELECT * INTO v_last FROM private.identity_control_event e WHERE e.control_run_id=r.id ORDER BY e.seq DESC LIMIT 1;
  IF v_last.status='failed' THEN RETURN QUERY SELECT 'failed'::text,v_last.reason; RETURN; END IF;
  SELECT * INTO v_seal FROM private.identity_control_event e WHERE e.control_run_id=r.id AND e.status='sealed';
  IF NOT FOUND THEN RETURN QUERY SELECT 'not_ready'::text,'ikke_forseglet'::text; RETURN; END IF;
  SELECT cr.id INTO v_cur FROM private.source_persona_identity_candidate_run cr
   WHERE cr.source_id=r.source_id ORDER BY cr.run_seq DESC LIMIT 1;
  IF v_cur IS DISTINCT FROM r.candidate_run_id THEN RETURN QUERY SELECT 'failed'::text,'kandidatkoersel_foraeldet'::text; RETURN; END IF;
  IF private.control_input_list_sha256(r.candidate_run_id) IS DISTINCT FROM r.input_list_sha256 THEN
    RETURN QUERY SELECT 'failed'::text,'kandidatinput_aendret'::text; RETURN;
  END IF;
  -- Spec §23.4: kun identitetssager; forældrekort indgår ikke i status.
  FOR smp IN SELECT * FROM private.identity_control_sample s WHERE s.control_run_id=r.id AND s.sample_kind='identity' ORDER BY s.id LOOP
    SELECT * INTO v_id FROM private.source_persona_identity i WHERE i.source_persona_id=smp.source_persona_id;
    IF coalesce(v_id.version,0)=smp.identity_version AND (v_id.source_persona_id IS NULL OR v_id.decision_status='proposed') THEN
      v_wait:=true; CONTINUE;
    END IF;
    -- Afgørelsen skal være netop den samplede version + 1 (ingen »vask« via en mellemliggende afgørelse); den læses
    -- som hændelsen for den version (uforanderlig).
    SELECT e.decision_status,e.evidence,e.decided_at INTO v_es,v_ev,v_at
      FROM private.source_persona_identity_event e
     WHERE e.source_persona_id=smp.source_persona_id AND e.version=smp.identity_version+1;
    IF NOT FOUND OR v_es<>'accepted' THEN
      RETURN QUERY SELECT 'failed'::text,'afvigelse'::text; RETURN;
    END IF;
    -- Den seneste status er autoritativ (§7.2): en senere afgørelse gør kørslen failed — undtagen når et dubletsvar
    -- afklares inden for den dubletmængde, mennesket selv nævnte (samme individ; dubletreglen, decisions 2026-10-25).
    IF v_id.version<>smp.identity_version+1
       AND NOT (v_id.decision_status='accepted' AND v_ev ? 'same_individual_person_ids'
                AND v_ev->'same_individual_person_ids' @> to_jsonb(v_id.canonical_person_id)) THEN
      RETURN QUERY SELECT 'failed'::text,'afvigelse'::text; RETURN;
    END IF;
    -- Enighed: maskinens kandidat er blandt de pladser, mennesket nævnte — én plads, eller flere ved en
    -- dublet (`1=2`, spec §23.4 errata 2026-10-10). Bindingen er evidensens display_position (dubletreglen).
    v_set:=ARRAY(SELECT smp.mapping->>p FROM jsonb_array_elements_text(
                   coalesce(v_ev->'display_positions',jsonb_build_array(v_ev->'display_position'))) p);
    IF v_ev->>'basis' IS DISTINCT FROM 'human_sheet' OR v_ev->>'sheet_sha256' IS DISTINCT FROM v_seal.sheet_sha256
       OR v_ev->>'rows_sha256' IS DISTINCT FROM v_seal.rows_sha256 OR v_ev->>'control_run_id' IS DISTINCT FROM r.id::text
       OR v_at<=v_seal.created_at OR smp.mapping->>(v_ev->>'display_position') IS DISTINCT FROM v_ev->>'candidate_id'
       OR NOT coalesce(smp.expected=ANY(v_set),false) THEN
      RETURN QUERY SELECT 'failed'::text,'afvigelse'::text; RETURN;
    END IF;
  END LOOP;
  IF v_wait THEN RETURN QUERY SELECT 'not_ready'::text,'uafgjort'::text; RETURN; END IF;
  RETURN QUERY SELECT 'passed'::text,'ok'::text;
END $$;
CREATE OR REPLACE FUNCTION public.red_register_identity_control_run(p_candidate_run_id uuid,p_cause text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_source bigint; v_cur uuid; v_ipop text; v_rpop text; v_run private.source_persona_identity_candidate_run%ROWTYPE;
  -- Indholds-id (#151, spec 2026-10-21-trin5ab-indholds-id-design.md §3): id af kandidatkørslen.
  v_id uuid:=private.content_uuid('identity-control-run',jsonb_build_object('candidate_run_id',p_candidate_run_id));
  v_existing uuid; v_excl text; v_alloc jsonb; v_k integer:=20;   -- K: projektejerens valg 2026-10-10 (spec §23.2)
BEGIN
  IF auth.uid() IS NULL OR public.current_rolle()<>'redaktion' THEN RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN'; END IF;
  SELECT source_id INTO v_source FROM private.source_persona_identity_candidate_run WHERE id=p_candidate_run_id;
  IF v_source IS NULL THEN RAISE EXCEPTION 'IDENTITY_CONTROL_RUN_INVALID'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  SELECT id INTO v_cur FROM private.source_persona_identity_candidate_run WHERE source_id=v_source ORDER BY run_seq DESC LIMIT 1;
  IF v_cur IS DISTINCT FROM p_candidate_run_id THEN RAISE EXCEPTION 'IDENTITY_CANDIDATE_RUN_STALE'; END IF;
  -- Idempotent (UNIQUE candidate_run_id): et gentaget kald returnerer den eksisterende kørsel, uanset
  -- dens status. Senere inputdrift fanges af statussen (kandidatinput_aendret), ikke her.
  SELECT id INTO v_existing FROM private.identity_control_run WHERE candidate_run_id=p_candidate_run_id;
  IF FOUND THEN RETURN v_existing; END IF;
  -- Spec §23.4 »Efter failed«: findes for kilden en kontrolkørsel, hvis seneste hændelse er failed eller en
  -- opgivet forsegling, kræver en ny kørsel en angivet årsag (rettelse + decisions-linje). Ellers kunne en
  -- triviel ny kandidatkørsel trække en ny stikprøve (final review I2). Årsagen gemmes på kørslen.
  IF nullif(btrim(p_cause),'') IS NULL AND EXISTS (
       SELECT 1 FROM private.identity_control_run r
        WHERE r.source_id=v_source
          AND (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=r.id ORDER BY e.seq DESC LIMIT 1)
              IN ('failed','sealed')) THEN
    RAISE EXCEPTION 'IDENTITY_CONTROL_PRIOR_FAILED';
  END IF;
  -- Kørslens input skal være uændret ved registreringen (samme kontrol som red_record_identity_candidates):
  -- ellers bygger stikprøven på kandidater, der ikke længere svarer til basen. Registrér straks efter kørslen.
  SELECT * INTO v_run FROM private.source_persona_identity_candidate_run WHERE id=p_candidate_run_id;
  IF private.reimport_canonical_json_sha256(private.identity_candidate_input(v_source,v_run.input_spec))<>v_run.input_sha256 THEN
    RAISE EXCEPTION 'IDENTITY_CONTROL_INPUT_DRIFT';
  END IF;

  -- DROP før CTAS: et andet kald i samme transaktion må ikke ramme 'already exists' — og
  -- IF NOT EXISTS ville lydløst genbruge første kalds population.
  DROP TABLE IF EXISTS pg_temp.ctl_elig, pg_temp.ctl_ipop, pg_temp.ctl_excl, pg_temp.ctl_cards;
  -- Spec §23.3: egnede, uafgjorte rang-1-personas med hovedperson og rang-1-person.
  CREATE TEMP TABLE pg_temp.ctl_elig ON COMMIT DROP AS
    SELECT c.source_persona_id AS pid,c.id AS cand_id,c.candidate_person_id AS p1,coalesce(i.version,0) AS ver,
           private.spouse_principal_person(c.source_persona_id) AS hp,
           CASE WHEN jsonb_array_length(private.persona_family_context(c.source_persona_id)->'families')=1
                THEN 'single_family' ELSE 'multi_family' END AS fam_stratum,
           sp.persona_key AS pkey,
           -- Trækning efter indhold (indholds-id-spec §3; erratum til 5b §23.3 pkt. 4).
           encode(extensions.digest(convert_to('control-sample-v2:'||v_run.input_sha256||':'||v_run.config_sha256||':'||sp.persona_key,
                  'UTF8'),'sha256'),'hex') AS h,
           '{}'::uuid[] AS homs
      FROM private.source_persona_identity_candidate c
      JOIN private.source_persona sp ON sp.id=c.source_persona_id
      LEFT JOIN private.source_persona_identity i ON i.source_persona_id=c.source_persona_id
     WHERE c.run_id=p_candidate_run_id AND c.rank=1 AND (c.basis->>'corroboration_eligible')::boolean IS TRUE
       AND (i.source_persona_id IS NULL OR i.decision_status='proposed');
  -- Navnefæller: andre gemte kandidater, ikke umulige, med samme visningsnavn eller fulde navn (pkt. 3).
  UPDATE pg_temp.ctl_elig e SET homs=coalesce((
    SELECT array_agg(c2.id ORDER BY c2.rank) FROM private.source_persona_identity_candidate c2
      JOIN public.person p2 ON p2.id=c2.candidate_person_id JOIN public.person p1 ON p1.id=e.p1
     WHERE c2.run_id=p_candidate_run_id AND c2.source_persona_id=e.pid AND c2.rank>1
       AND NOT private.candidate_impossible(e.hp,c2.candidate_person_id)
       AND (lower(btrim(p2.visning_navn))=lower(btrim(p1.visning_navn))
            OR lower(btrim(p2.visning_fuldt_navn))=lower(btrim(p1.visning_fuldt_navn)))),'{}');
  -- Udelukkelse (pkt. 2 og 5): umulig rang 1, eller flere navnefæller end kortet kan vise.
  CREATE TEMP TABLE pg_temp.ctl_excl ON COMMIT DROP AS
    SELECT pid,CASE WHEN private.candidate_impossible(hp,p1) THEN 'rang1_tidsumulig' ELSE 'navnefaeller_over_3' END AS reason
      FROM pg_temp.ctl_elig WHERE private.candidate_impossible(hp,p1) OR cardinality(homs)>2;
  CREATE TEMP TABLE pg_temp.ctl_ipop ON COMMIT DROP AS
    SELECT e.*,CASE WHEN cardinality(e.homs)>0 THEN 'navnefaelle' ELSE e.fam_stratum END AS stratum
      FROM pg_temp.ctl_elig e WHERE e.pid NOT IN (SELECT pid FROM pg_temp.ctl_excl);
  -- Forældrekort: gældende relation.parent med præcis én strukturel kandidatrække (én familie, én modpart).
  CREATE TEMP TABLE pg_temp.ctl_cards ON COMMIT DROP AS
    SELECT ic.interpretation_key AS k,ic.version AS v,min(sc.family_id) AS fam,min(sc.counterpart_person_id) AS cp,
           min(sc.counterpart_persona_id::text)::uuid AS cpp
      FROM private.interpretation_current ic
      CROSS JOIN LATERAL private.relation_structural_candidates(ic.interpretation_key) sc
     WHERE ic.source_id=v_source AND ic.predicate='relation.parent' AND ic.status='proposed'   -- børn: del 2 (errata §22.9)
     GROUP BY ic.interpretation_key,ic.version HAVING count(*)=1;
  SELECT private.reimport_canonical_json_sha256(coalesce(jsonb_agg(pid::text ORDER BY pid::text COLLATE "C"),'[]'::jsonb)) INTO v_ipop FROM pg_temp.ctl_ipop;
  SELECT private.reimport_canonical_json_sha256(coalesce(jsonb_agg(k::text ORDER BY k::text COLLATE "C"),'[]'::jsonb)) INTO v_rpop FROM pg_temp.ctl_cards;
  SELECT private.reimport_canonical_json_sha256(coalesce(jsonb_agg(pid::text ORDER BY pid::text COLLATE "C"),'[]'::jsonb)) INTO v_excl FROM pg_temp.ctl_excl;
  BEGIN
    INSERT INTO private.identity_control_run(id,source_id,candidate_run_id,identity_population_sha256,relation_population_sha256,
      input_list_sha256,excluded_sha256,k_random,cause,created_by)
      VALUES (v_id,v_source,p_candidate_run_id,v_ipop,v_rpop,private.control_input_list_sha256(p_candidate_run_id),v_excl,v_k,
              nullif(btrim(p_cause),''),auth.uid());
  EXCEPTION WHEN unique_violation THEN
    IF EXISTS (SELECT 1 FROM private.identity_control_run WHERE id=v_id AND candidate_run_id IS DISTINCT FROM p_candidate_run_id) THEN
      RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: identity-control-run';
    END IF;
    RAISE;
  END;
  INSERT INTO private.identity_control_exclusion(control_run_id,source_persona_id,reason) SELECT v_id,pid,reason FROM pg_temp.ctl_excl;
  BEGIN
    INSERT INTO private.identity_control_parent_card(id,control_run_id,interpretation_key,interpretation_version,family_id,
      counterpart_person_id,counterpart_persona_id,partner_ids)
    SELECT private.content_uuid('identity-control-parent-card',jsonb_build_object('control_run_id',v_id,'interpretation_key',k)),
           v_id,k,v,fam,cp,cpp,(SELECT array_agg(fm.person_id ORDER BY fm.person_id) FROM public.family_member fm
                                 WHERE fm.family_id=fam AND fm.rolle='partner') FROM pg_temp.ctl_cards;
  EXCEPTION WHEN unique_violation THEN
    IF EXISTS (SELECT 1 FROM pg_temp.ctl_cards x JOIN private.identity_control_parent_card pc
                 ON pc.id=private.content_uuid('identity-control-parent-card',jsonb_build_object('control_run_id',v_id,'interpretation_key',x.k))
                WHERE (pc.control_run_id,pc.interpretation_key) IS DISTINCT FROM (v_id,x.k)) THEN
      RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: identity-control-parent-card';
    END IF;
    RAISE;
  END;
  -- Stikprøve: alle navnefæller + K tilfældige fordelt med største rest. Visning pr. kort: rang 1, navnefæller,
  -- udfyldning efter rang blandt de mulige — højst 3, i blandet orden (spec §23.3 pkt. 5).
  v_alloc:=private.control_allocate((SELECT coalesce(jsonb_object_agg(stratum,n),'{}'::jsonb) FROM (
      SELECT stratum,count(*) AS n FROM pg_temp.ctl_ipop WHERE stratum<>'navnefaelle' GROUP BY stratum) q),v_k);
  BEGIN
  INSERT INTO private.identity_control_sample(id,control_run_id,sample_kind,stratum,source_persona_id,identity_version,mapping,expected)
  SELECT private.content_uuid('identity-control-sample',jsonb_build_object('control_run_id',v_id,'source_persona_id',x.pid)),
         v_id,'identity',x.stratum,x.pid,x.ver,
         (SELECT jsonb_object_agg(m.pos::text,m.cid::text) FROM (
            -- Visning efter indhold (indholds-id-spec §3): (input, config, persona_key, kandidatperson).
            SELECT d.cid,row_number() OVER (ORDER BY encode(extensions.digest(convert_to('control-display-v2:'||v_run.input_sha256||':'||
                     v_run.config_sha256||':'||x.pkey||':'||cc.candidate_person_id::text,'UTF8'),'sha256'),'hex') COLLATE "C") AS pos
              FROM (SELECT u.cid FROM (
                      SELECT x.cand_id AS cid,0 AS pri,1 AS rk
                      UNION ALL SELECT hm.cid,1,hm.o::integer FROM unnest(x.homs) WITH ORDINALITY hm(cid,o)
                      UNION ALL SELECT c2.id,2,c2.rank FROM private.source_persona_identity_candidate c2
                       WHERE c2.run_id=p_candidate_run_id AND c2.source_persona_id=x.pid AND c2.rank>1
                         AND c2.id<>ALL(x.homs) AND NOT private.candidate_impossible(x.hp,c2.candidate_person_id)) u
                    ORDER BY u.pri,u.rk LIMIT 3) d
              JOIN private.source_persona_identity_candidate cc ON cc.id=d.cid) m),
         x.cand_id::text
    FROM (SELECT p.*,row_number() OVER (PARTITION BY p.stratum ORDER BY p.h COLLATE "C") AS rn FROM pg_temp.ctl_ipop p) x
   WHERE x.stratum='navnefaelle' OR x.rn<=coalesce((v_alloc->>x.stratum)::integer,0);
  EXCEPTION WHEN unique_violation THEN
    IF EXISTS (SELECT 1 FROM pg_temp.ctl_ipop x JOIN private.identity_control_sample s
                 ON s.id=private.content_uuid('identity-control-sample',jsonb_build_object('control_run_id',v_id,'source_persona_id',x.pid))
                WHERE (s.control_run_id,s.source_persona_id) IS DISTINCT FROM (v_id,x.pid)) THEN
      RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: identity-control-sample';
    END IF;
    RAISE;
  END;
  IF (SELECT count(*) FROM private.identity_control_sample WHERE control_run_id=v_id)>40 THEN
    RAISE EXCEPTION 'IDENTITY_CONTROL_SAMPLE_TOO_LARGE';
  END IF;
  RETURN v_id;
END $$;
CREATE OR REPLACE FUNCTION private.check_family_corroboration(p_persona uuid,p_person bigint,p_expected integer,
  p_status text,p_evidence jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  -- Viewenes egne rækketyper: SELECT * i et view fryses ved oprettelsen.
  v_party private.interpretation_party_current%ROWTYPE; v_pparty private.interpretation_party_current%ROWTYPE;
  v_ic private.interpretation_current%ROWTYPE; v_ev private.reimport_event%ROWTYPE; v_occ uuid; v_principal uuid; v_n integer;
  v_pid bigint; v_fams integer; v_claims integer; v_fam bigint; v_partners bigint[]; v_cand private.source_persona_identity_candidate%ROWTYPE;
  v_cur uuid; v_source bigint;
BEGIN
  IF p_status<>'accepted' OR p_expected<>0 OR p_evidence->>'basis' IS DISTINCT FROM 'family_corroboration'
     OR p_evidence->>'method' IS DISTINCT FROM 'family-corroboration-v1' THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
  END IF;
  -- (a) proveniens
  SELECT * INTO v_party FROM private.interpretation_party_current WHERE source_persona_id=p_persona AND party_role='spouse';
  IF NOT FOUND OR v_party.origin<>'relation_persona' THEN RAISE EXCEPTION 'FAMILY_CORROBORATION_PROVENANCE_INVALID'; END IF;
  SELECT * INTO v_ic FROM private.interpretation_current WHERE interpretation_key=v_party.interpretation_key;
  IF v_ic.predicate<>'relation.marriage' OR v_ic.status NOT IN ('proposed','accepted') THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_PROVENANCE_INVALID';
  END IF;
  SELECT e.* INTO v_ev FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
   WHERE e.batch_id=v_party.origin_ref AND e.operation='relation_persona' AND b.status IN ('finalized','activated')
     AND e.payload->>'interpretation_key'=v_party.interpretation_key::text;
  SELECT * INTO v_pparty FROM private.interpretation_party_current WHERE interpretation_key=v_party.interpretation_key AND party_role='principal';
  IF v_ev.id IS NULL
     OR v_ev.payload->'result_receipt'->>'spouse_source_persona_id' IS DISTINCT FROM p_persona::text
     OR v_ev.payload->'result_receipt'->>'principal_source_persona_id' IS DISTINCT FROM v_pparty.source_persona_id::text
     OR (v_ev.payload->>'marriage_ordinal')::integer IS DISTINCT FROM v_party.marriage_ordinal
     OR (v_ev.payload->>'post_offset')::integer IS DISTINCT FROM v_party.post_offset THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_PROVENANCE_INVALID';
  END IF;
  SELECT o.occurrence_id INTO v_occ FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
   WHERE io.interpretation_id=v_ic.id AND io.evidence_role='supporting' AND io.ordinal=1;
  SELECT count(*),min(spm.persona_id::text)::uuid INTO v_n,v_principal
    FROM private.source_observation h JOIN private.source_mention sm ON sm.observation_id=h.id
    JOIN private.source_persona_mention spm ON spm.mention_id=sm.id AND spm.mention_role='primary'
   WHERE h.occurrence_id=v_occ AND h.parent_observation_id IS NULL;
  IF v_n<>1 OR v_principal IS DISTINCT FROM v_pparty.source_persona_id THEN RAISE EXCEPTION 'FAMILY_CORROBORATION_PROVENANCE_INVALID'; END IF;
  SELECT canonical_person_id INTO v_pid FROM private.source_persona_identity WHERE source_persona_id=v_principal AND decision_status='accepted';
  IF v_pid IS NULL THEN RAISE EXCEPTION 'FAMILY_CORROBORATION_PRINCIPAL_NOT_ACCEPTED'; END IF;
  -- (b) struktur, talt af kernen
  SELECT count(*) INTO v_claims FROM private.relation_marriage_ordinals(v_occ);
  SELECT count(DISTINCT family_id) INTO v_fams FROM public.family_member WHERE person_id=v_pid AND rolle='partner';
  IF v_claims<>v_fams THEN RAISE EXCEPTION 'FAMILY_CORROBORATION_COUNT_MISMATCH'; END IF;
  IF v_fams>1 AND EXISTS (SELECT 1 FROM public.family_member WHERE person_id=v_pid AND rolle='partner' AND ordinal IS NULL) THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_ORDINAL_NULL';
  END IF;
  -- Det gemte ægteskabsnummer skal stadig være det gældende: afvises en tidligere påstand i posten senere, rykker
  -- numrene, og det gemte nummer peger på en anden families ægtefælle (final review I3). Ved én familie er der
  -- kun ét valg, så forskydningen er uden betydning.
  IF v_fams>1 AND (SELECT o.marriage_ordinal FROM private.relation_marriage_ordinals(v_occ) o
                    WHERE o.interpretation_key=v_party.interpretation_key) IS DISTINCT FROM v_party.marriage_ordinal THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_ORDINAL_DRIFT';
  END IF;
  IF (SELECT count(*) FROM public.family_member WHERE person_id=v_pid AND rolle='partner'
       AND (v_fams=1 OR ordinal=v_party.marriage_ordinal))<>1 THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_FAMILY_INVALID';
  END IF;
  SELECT family_id INTO v_fam FROM public.family_member WHERE person_id=v_pid AND rolle='partner'
     AND (v_fams=1 OR ordinal=v_party.marriage_ordinal);
  SELECT array_agg(person_id ORDER BY person_id) INTO v_partners FROM public.family_member
   WHERE family_id=v_fam AND rolle='partner' AND person_id<>v_pid;
  IF v_partners IS DISTINCT FROM ARRAY[p_person] THEN RAISE EXCEPTION 'FAMILY_CORROBORATION_TARGET_INVALID'; END IF;
  IF EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND rolle='partner' AND konfidens IN ('omstridt','formodet')) THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_KONFIDENS';
  END IF;
  IF EXISTS (SELECT 1 FROM private.interpretation_party_current pc2
               JOIN private.source_persona_identity i2 ON i2.source_persona_id=pc2.source_persona_id AND i2.decision_status='accepted'
               JOIN private.interpretation_current ic2 ON ic2.interpretation_key=pc2.interpretation_key
               JOIN private.interpretation_observation io2 ON io2.interpretation_id=ic2.id AND io2.ordinal=1
               JOIN private.source_observation o2 ON o2.id=io2.observation_id
              WHERE pc2.party_role='spouse' AND pc2.source_persona_id<>p_persona AND i2.canonical_person_id=p_person
                AND o2.occurrence_id=v_occ) THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_DOUBLE_TARGET';
  END IF;
  -- (c) kandidat i den gældende kørsel + uændret familiekontekst
  SELECT source_id INTO v_source FROM private.source_persona WHERE id=p_persona;
  SELECT r.id INTO v_cur FROM private.source_persona_identity_candidate_run r WHERE r.source_id=v_source ORDER BY r.run_seq DESC LIMIT 1;
  SELECT * INTO v_cand FROM private.source_persona_identity_candidate WHERE id=(p_evidence->>'candidate_id')::uuid;
  IF v_cand.id IS NULL OR v_cand.source_persona_id<>p_persona OR v_cand.rank<>1 OR v_cand.run_id IS DISTINCT FROM v_cur
     OR v_cand.candidate_person_id<>p_person OR p_evidence->>'run_id' IS DISTINCT FROM v_cur::text
     OR v_cand.family_context_sha256 IS DISTINCT FROM
        private.reimport_canonical_json_sha256(private.persona_family_context(p_persona))
     OR (p_evidence->>'family_id')::bigint IS DISTINCT FROM v_fam THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_CANDIDATE_INVALID';
  END IF;
  -- (d) autorisation: bestået kontrolkørsel for netop denne kandidatkørsel; stikprøvesager er menneskets
  IF NOT EXISTS (SELECT 1 FROM private.identity_control_run r WHERE r.id=(p_evidence->>'control_run_id')::uuid AND r.candidate_run_id=v_cur)
     OR (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=(p_evidence->>'control_run_id')::uuid
          ORDER BY e.seq DESC LIMIT 1) IS DISTINCT FROM 'passed'
     OR EXISTS (SELECT 1 FROM private.identity_control_sample x WHERE x.control_run_id=(p_evidence->>'control_run_id')::uuid
                 AND x.source_persona_id=p_persona)
     -- spec §23.3 pkt. 2: en udelukket persona bekræftes aldrig maskinelt
     OR EXISTS (SELECT 1 FROM private.identity_control_exclusion x WHERE x.control_run_id=(p_evidence->>'control_run_id')::uuid
                 AND x.source_persona_id=p_persona) THEN
    RAISE EXCEPTION 'FAMILY_CORROBORATION_CONTROL_NOT_PASSED';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION private.spouse_exception_projection(p_source_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_s jsonb; v_o jsonb; v_run uuid;
BEGIN
  IF p_source_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.source WHERE id=p_source_id) THEN
    RAISE EXCEPTION 'SPOUSE_SHEET_INVALID';
  END IF;
  SELECT r.id INTO v_run FROM private.source_persona_identity_candidate_run r
   WHERE r.source_id=p_source_id ORDER BY r.run_seq DESC LIMIT 1;
  WITH sp AS (
    SELECT persona.id AS persona_id,coalesce(i.version,0) AS identity_version,private.persona_family_context(persona.id) AS fc
      FROM private.source_persona persona
      LEFT JOIN private.source_persona_identity i ON i.source_persona_id=persona.id
     WHERE persona.source_id=p_source_id
       AND coalesce(i.decision_status,'proposed')='proposed'
       AND EXISTS (SELECT 1 FROM private.source_persona_mention m WHERE m.persona_id=persona.id AND m.mention_role='spouse')
  ), cand AS (
    SELECT sp.*,c.id AS candidate_id,c.rank,c.tier,c.score,c.candidate_person_id,
           (SELECT count(*) FROM private.source_persona_identity_candidate x WHERE x.run_id=v_run AND x.source_persona_id=sp.persona_id) AS n,
           (SELECT f FROM jsonb_array_elements(sp.fc->'families') f WHERE f->'partners' @> to_jsonb(c.candidate_person_id) LIMIT 1) AS fam
      FROM sp JOIN private.source_persona_identity_candidate c
        ON c.run_id=v_run AND c.source_persona_id=sp.persona_id AND c.rank=1
     WHERE sp.fc IS NOT NULL
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'source_persona_id',cand.persona_id::text,'identity_version',cand.identity_version,
      'candidate_id',cand.candidate_id::text,'run_id',v_run::text,'candidate_rank',cand.rank,
      'candidate_tier',cand.tier,'candidate_score',cand.score,'candidate_count',cand.n,
      'candidate_person_id',cand.candidate_person_id,'principal_person_id',(cand.fc->>'principal_person_id')::bigint,
      'family_id',(cand.fam->>'family_id')::bigint,'family_ordinal',(cand.fam->>'ordinal')::int,
      -- #248 rute A (spec §3.3): andre ægtefæller i samme post, hvis kandidat nr. 1 eller accepterede identitet er den
      -- samme person (navnefælle); arket lader linjen stå ubesvaret.
      'post_rivals',(SELECT count(DISTINCT spm2.persona_id)
                       FROM private.source_persona_mention spm1
                       JOIN private.source_mention sm1 ON sm1.id=spm1.mention_id
                       JOIN private.source_observation o1 ON o1.id=sm1.observation_id
                       JOIN private.source_observation o2 ON o2.occurrence_id=o1.occurrence_id
                       JOIN private.source_mention sm2 ON sm2.observation_id=o2.id
                       JOIN private.source_persona_mention spm2 ON spm2.mention_id=sm2.id AND spm2.mention_role='spouse'
                      WHERE spm1.persona_id=cand.persona_id AND spm1.mention_role='spouse' AND spm2.persona_id<>cand.persona_id
                        AND (EXISTS (SELECT 1 FROM private.source_persona_identity_candidate x
                                      WHERE x.run_id=v_run AND x.source_persona_id=spm2.persona_id AND x.rank=1
                                        AND x.candidate_person_id=cand.candidate_person_id)
                          OR EXISTS (SELECT 1 FROM private.source_persona_identity i
                                      WHERE i.source_persona_id=spm2.persona_id AND i.decision_status='accepted'
                                        AND i.canonical_person_id=cand.candidate_person_id))),
      'candidate_display',(SELECT jsonb_build_object('visning_navn',p.visning_navn,'visning_fuldt_navn',p.visning_fuldt_navn,
                            'visning_foedt',p.visning_foedt,'visning_doed',p.visning_doed) FROM public.person p WHERE p.id=cand.candidate_person_id),
      'mentions',(SELECT jsonb_agg(jsonb_build_object('mention_role',spm.mention_role,'verbatim_text',sm.verbatim_text) ORDER BY spm.ordinal)
                    FROM private.source_persona_mention spm JOIN private.source_mention sm ON sm.id=spm.mention_id
                   WHERE spm.persona_id=cand.persona_id))
      ORDER BY cand.persona_id::text COLLATE "C"),'[]'::jsonb)
    INTO v_s FROM cand WHERE cand.fam IS NOT NULL;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_s) r JOIN private.identity_control_sample smp
               ON smp.source_persona_id=(r->>'source_persona_id')::uuid) THEN
    RAISE EXCEPTION 'SPOUSE_SHEET_CONTROL_SAMPLE';
  END IF;
  -- Gældende ordinal-afvigelse (2a-specen §4.5; Codex r2 #7): seneste hændelse, gældende version, samme tilstand,
  -- og numrene afviger stadig.
  WITH last AS (
    SELECT DISTINCT ON (e.interpretation_key) e.* FROM private.relation_classification_event e
      JOIN private.interpretation q ON q.id=e.interpretation_id AND q.source_id=p_source_id
     ORDER BY e.interpretation_key,e.seq DESC
  ), cur AS (
    SELECT l.*,ic.id AS cur_id,ic.version AS cur_version,private.relation_binding_state(ic.id) AS st
      FROM last l JOIN private.interpretation_current ic ON ic.interpretation_key=l.interpretation_key
     WHERE l.classification='ordinal_afvigelse' AND ic.id=l.interpretation_id AND ic.status='accepted'
  )
  -- Indholds-id (#151, spec §4 pkt. 1): v2 nøgler rækken på fortolkningsnøgle og version (intet tilfældigt
  -- afgørelsesversions-id, ingen tilstandshash); ligheden med den gældende tilstand tjekkes fortsat nedenfor.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'interpretation_key',cur.interpretation_key::text,'interpretation_version',cur.cur_version,
      'family_id',(cur.st#>>'{family,family_id}')::bigint,
      'principal_person_id',(SELECT (x->>'canonical_person_id')::bigint FROM jsonb_array_elements(cur.st->'parties') x WHERE x->>'party_role'='principal'),
      'spouse_person_id',(cur.st->>'counterpart_person_id')::bigint,
      'book_ordinal',(cur.st->>'book_ordinal')::int,'family_ordinal',(cur.st->>'family_ordinal')::int)
      ORDER BY cur.interpretation_key::text COLLATE "C"),'[]'::jsonb)
    INTO v_o
    FROM cur CROSS JOIN LATERAL (SELECT private.reimport_canonical_json_sha256(cur.st) AS l_sha) h
   WHERE cur.st IS NOT NULL AND h.l_sha=cur.state_sha256
     AND (cur.st->>'book_ordinal') IS DISTINCT FROM (cur.st->>'family_ordinal');
  RETURN jsonb_build_object('contract','spouse-exception-rows-v2','source_id',p_source_id,'s_rows',v_s,'o_rows',v_o);
END $$;
CREATE OR REPLACE FUNCTION private.person_purge_preview_fra_plan(p_person_id bigint,p_plan jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, private AS $purge_preview$
DECLARE v_navn text; v_plan jsonb := p_plan; v_result jsonb;
BEGIN
  SELECT visning_navn INTO v_navn FROM public.person WHERE id=p_person_id;
  IF NOT FOUND AND NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  WITH
  plan AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(v_plan)
    q(sted text,tabel text,pk jsonb,handling text,grund text,fase text,ekstra jsonb)),
  slettes AS MATERIALIZED (SELECT tabel,pk FROM plan WHERE handling='slet'),
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_del AS MATERIALIZED (SELECT (pk->>'id')::bigint AS id FROM slettes WHERE tabel='family' UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  x AS MATERIALIZED (SELECT (pk->>'source_persona_id')::uuid AS id FROM slettes WHERE tabel='private.source_persona_identity'),
  xy AS MATERIALIZED (SELECT id FROM x UNION SELECT source_persona_id FROM private.source_persona_identity_event
    WHERE canonical_person_id=p_person_id),
  candidates AS MATERIALIZED (SELECT id,run_id FROM private.source_persona_identity_candidate WHERE candidate_person_id=p_person_id),
  -- §4.3: population, mapping, expected, exclusions og forældrekort er selvstændige indgange.
  affected_control AS MATERIALIZED (
    SELECT s.control_run_id AS id FROM private.identity_control_sample s WHERE s.source_persona_id IN (SELECT id FROM xy)
      OR s.expected IN (SELECT id::text FROM candidates)
      OR EXISTS (SELECT 1 FROM jsonb_each_text(s.mapping) m WHERE m.value IN (SELECT id::text FROM candidates))
    UNION SELECT control_run_id FROM private.identity_control_exclusion WHERE source_persona_id IN (SELECT id FROM x)
    UNION SELECT control_run_id FROM private.identity_control_parent_card
      WHERE counterpart_person_id=p_person_id OR p_person_id=ANY(partner_ids) OR family_id IN (SELECT id FROM fam)
    UNION SELECT r.id FROM private.identity_control_run r WHERE r.candidate_run_id IN (SELECT run_id FROM candidates)),
  control AS MATERIALIZED (
    SELECT r.id,r.source_id,r.candidate_run_id,
      (SELECT e.status FROM private.identity_control_event e WHERE e.control_run_id=r.id ORDER BY e.seq DESC LIMIT 1) AS status,
      r.candidate_run_id=(SELECT cr.id FROM private.source_persona_identity_candidate_run cr
        WHERE cr.source_id=r.source_id ORDER BY cr.run_seq DESC LIMIT 1) AS gaeldende
    FROM private.identity_control_run r WHERE r.id IN (SELECT id FROM affected_control)),
  sources AS MATERIALIZED (
    SELECT source_id AS id FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT source_id FROM private.source_persona WHERE id IN (SELECT id FROM xy)
    UNION SELECT r.source_id FROM private.source_persona_identity_candidate_run r WHERE r.id IN (SELECT run_id FROM candidates)
    UNION SELECT source_id FROM control),
  c_removed AS MATERIALIZED (
    SELECT e.id,e.batch_id,e.payload->>'persona_batch_id' AS persona_batch_id
    FROM private.reimport_event e JOIN slettes d ON d.tabel='private.reimport_event' AND d.pk=jsonb_build_object('id',e.id)
    JOIN private.reimport_batch b ON b.id=e.batch_id AND b.status IN ('finalized','activated')
    WHERE e.operation='publication_identity'),
  blockers AS (
    SELECT jsonb_build_object('art',CASE WHEN sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN sted IN ('S39b','S39f','S49d') THEN 'anden_promotion'
      WHEN sted='L1b-disposition' THEN 'import_disposition'
      WHEN sted='L1b-udskudt' THEN 'import_udskudt' ELSE 'link_i_tekst' END,
      'sted',sted,'tabel',tabel,'pk',pk) AS j FROM plan WHERE handling='blokér'
    UNION ALL SELECT jsonb_build_object('art','aaben_koersel','pk',jsonb_build_object('id',id),
      'tabel','private.identity_control_run') FROM control WHERE status IS NULL OR status='sealed'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',b.id))
      FROM private.reimport_batch b WHERE b.source_id IN (SELECT id FROM sources) AND
        (b.status='open' OR (b.status='finalized' AND EXISTS (SELECT 1 FROM private.reimport_event e
          WHERE e.batch_id=b.id AND e.operation='person_create' AND e.canonical_person_id=p_person_id)))
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch','pk',jsonb_build_object('id',c.id))
      FROM private.reimport_batch c JOIN private.reimport_authorization a ON a.id=c.authorization_id AND a.operation='name_completion'
      JOIN private.reimport_batch b ON to_jsonb(b.id)=a.authorized_elements->'source_batch_id'
      WHERE c.source_id IN (SELECT id FROM sources) AND c.status='finalized' AND b.status='finalized'
        AND EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=b.id AND e.operation='person_create'
          AND e.canonical_person_id=p_person_id)
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued' AND expires_at>now()
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_batch','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_batch WHERE source_id IN (SELECT id FROM sources) AND status='open'
    UNION ALL SELECT jsonb_build_object('art','aaben_batch','tabel','private.reimport_case_authorization','pk',jsonb_build_object('id',id))
      FROM private.reimport_case_authorization WHERE source_id IN (SELECT id FROM sources) AND status='issued'
    -- Kun tab af den SIDSTE gyldige C-hændelse for B genlukker køen; en C i en anden batch tæller også.
    UNION ALL SELECT DISTINCT jsonb_build_object('art','aaben_batch','tabel','private.reimport_batch',
        'pk',jsonb_build_object('id',r.persona_batch_id)) FROM c_removed r
      WHERE r.persona_batch_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM private.reimport_event e JOIN private.reimport_batch b ON b.id=e.batch_id
        WHERE e.operation='publication_identity' AND e.payload->>'persona_batch_id'=r.persona_batch_id
          AND b.status IN ('finalized','activated') AND b.source_id IN (SELECT id FROM sources)
          AND e.id NOT IN (SELECT id FROM c_removed))
    UNION ALL SELECT jsonb_build_object('art','afventer_kontrol','tabel','private.source_persona','pk',jsonb_build_object('id',id))
      FROM xy WHERE private.persona_awaiting_control(id)
    UNION ALL SELECT jsonb_build_object('art','samme_som_knudepunkt','antal',count(DISTINCT
      CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END))
      FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
        AND (r.subjekt_id=p_person_id OR r.objekt_id=p_person_id)
      HAVING count(DISTINCT CASE WHEN r.subjekt_id=p_person_id THEN r.objekt_id ELSE r.subjekt_id END)>=2),
  affected_records AS MATERIALIZED (
    SELECT DISTINCT rp.source_record_id AS id FROM private.source_persona_placement_current pp
      JOIN private.source_record_placement_current rp ON rp.id=pp.record_placement_id
      WHERE pp.source_persona_id IN (SELECT id FROM x) AND pp.decision_status='accepted'
        AND pp.placement_role IN ('principal_member','co_principal') AND rp.decision_status='accepted'),
  stale_narratives AS MATERIALIZED (
    SELECT DISTINCT np.narrative_id AS id FROM private.narrative_record_publication np
      WHERE np.source_record_id IN (SELECT id FROM affected_records) AND np.status IN ('draft','published')
        AND np.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
    UNION SELECT h.narrative_id FROM public.haendelse h JOIN slettes d ON d.tabel='haendelse' AND d.pk=jsonb_build_object('id',h.id)
      WHERE h.narrative_id NOT IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='narrative')
        AND NOT EXISTS (SELECT 1 FROM public.haendelse kept WHERE kept.narrative_id=h.narrative_id AND kept.id NOT IN
          (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='haendelse'))),
  stale_bindings AS MATERIALIZED (
    SELECT p.id FROM private.interpretation_promotion p WHERE p.target_type='family' AND p.target_id IN (SELECT id FROM fam)
      AND p.id NOT IN (SELECT (pk->>'id')::uuid FROM slettes WHERE tabel='private.interpretation_promotion')),
  warnings AS (
    SELECT jsonb_build_object('art','fortrydelse_mistes','batch_id',batch_id,'vej',vej,'niveau',niveau) AS j
      FROM private.person_purge_fortrydelse(p_person_id,v_plan) WHERE niveau IS NOT NULL
    UNION ALL SELECT jsonb_build_object('art','kontrolkoersel_failer','control_run_id',id,'niveau','advarsel')
      FROM control WHERE status='passed' AND gaeldende
    UNION ALL SELECT jsonb_build_object('art','forældede_bindinger','niveau','advarsel',
      'narrativer',(SELECT count(*) FROM stale_narratives),'bindinger',(SELECT count(*) FROM stale_bindings))
      WHERE EXISTS (SELECT 1 FROM stale_narratives) OR EXISTS (SELECT 1 FROM stale_bindings)),
  -- Codex-fund B (runde 4): familieejerskab for de bevarede Fam_ind-familier (fi), afledt TRANSITIVT: familie → fakta
  -- → relationer (familie- eller fakta-ende) → noter, forslag og evidens; narrativ → hændelser; story → kilder. Kilderne
  -- er de levende rækker og de historik-events, der SLETTES (slettes-id'erne): alt familieindhold i historikken, der
  -- fjernes, ligger dér, så ingen fuld scanning af change_event (preview-loftet er 8 s). Samme mapping giver
  -- kategorierne og historiktællingen. Bruges kun til visning; sletningen afgøres af planen.
  fi AS MATERIALIZED (SELECT id FROM private.person_purge_familieindhold(p_person_id) EXCEPT SELECT id FROM fam_del),
  -- Koblinger (fact_stedform) er nøglet på {fact_id}; rid er da faktummets id, så de tælles under faktummets familie.
  ev AS MATERIALIZED (SELECT e.id,e.change_set_id,e.tabel,e.op,
      CASE e.tabel WHEN 'fact_stedform' THEN e.row_pk->>'fact_id' ELSE e.row_pk->>'id' END AS rid,v.j FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE EXISTS (SELECT 1 FROM fi) AND v.j IS NOT NULL
      AND e.id IN (SELECT (pk->>'id')::bigint FROM slettes WHERE tabel='change_event')),
  ofa AS MATERIALIZED (
    SELECT f.subjekt_id AS k,f.id::text AS id FROM public.fact f WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='fact' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  orl AS MATERIALIZED (
    SELECT r.subjekt_id AS k,r.id::text AS id FROM public.relation r WHERE r.subjekt_type='family' AND r.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT r.objekt_id,r.id::text FROM public.relation r WHERE r.objekt_type='family' AND r.objekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.subjekt_type='fact' AND r.subjekt_id::text=o.id
    UNION SELECT o.k,r.id::text FROM public.relation r JOIN ofa o ON r.objekt_type='fact' AND r.objekt_id::text=o.id
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT (j->>'objekt_id')::bigint,rid FROM ev
      WHERE tabel='relation' AND j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM fi)
    UNION SELECT o.k,ev.rid FROM ev JOIN ofa o ON ev.tabel='relation'
      AND ((ev.j->>'subjekt_type'='fact' AND ev.j->>'subjekt_id'=o.id) OR (ev.j->>'objekt_type'='fact' AND ev.j->>'objekt_id'=o.id))),
  onr AS MATERIALIZED (
    SELECT n.subjekt_id AS k,n.id::text AS id FROM public.narrative n WHERE n.subjekt_type='family' AND n.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='narrative' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  ost AS MATERIALIZED (
    SELECT t.subjekt_id AS k,t.id::text AS id FROM public.story t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT (j->>'subjekt_id')::bigint,rid FROM ev
      WHERE tabel='story' AND j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM fi)),
  -- Mål (fakta/relationer) for evidens og noter: (k, 'fact'|'relation', id).
  omaal AS MATERIALIZED (SELECT k,'fact'::text AS typ,id FROM ofa UNION ALL SELECT k,'relation',id FROM orl),
  oas AS MATERIALIZED (
    SELECT o.k,a.id::text AS id FROM public.assertion a JOIN omaal o ON a.target_type=o.typ AND a.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='assertion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  ocn AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.conclusion c JOIN omaal o ON c.target_type=o.typ AND c.target_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN omaal o ON ev.tabel='conclusion' AND ev.j->>'target_type'=o.typ AND ev.j->>'target_id'=o.id),
  oci AS MATERIALIZED (
    SELECT o.k,c.id::text AS id FROM public.citation c JOIN oas o ON c.assertion_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oas o ON ev.tabel='citation' AND ev.j->>'assertion_id'=o.id),
  ono AS MATERIALIZED (
    SELECT o.target_id AS k,o.id::text AS id FROM public.note o WHERE o.target_type='family' AND o.target_id IN (SELECT id FROM fi)
    UNION SELECT m.k,o.id::text FROM public.note o JOIN omaal m ON o.target_type=m.typ AND o.target_id::text=m.id
    UNION SELECT (j->>'target_id')::bigint,rid FROM ev
      WHERE tabel='note' AND j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM fi)
    UNION SELECT m.k,ev.rid FROM ev JOIN omaal m ON ev.tabel='note' AND ev.j->>'target_type'=m.typ AND ev.j->>'target_id'=m.id),
  -- Hændelser: levende under familien eller dens narrativ; historiske med samme beviser som historiklukningen (feed-dom
  -- åbnet for netop hændelsen med familien som subjekt, eller kaskadesletning af familiens narrativ).
  oha AS MATERIALIZED (
    SELECT h.subjekt_id AS k,h.id::text AS id FROM public.haendelse h WHERE h.subjekt_type='family' AND h.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT o.k,h.id::text FROM public.haendelse h JOIN onr o ON h.narrative_id::text=o.id
    UNION SELECT cs.subjekt_id,ev.rid FROM ev JOIN public.change_set cs ON cs.id=ev.change_set_id
      WHERE ev.tabel='haendelse' AND cs.operation='red_set_haendelse_status' AND cs.subjekt_type='family'
        AND cs.subjekt_id IN (SELECT id FROM fi) AND cs.summary LIKE '% på hændelse '||ev.rid
    UNION SELECT o.k,ev.rid FROM ev JOIN ev x ON x.change_set_id=ev.change_set_id AND x.tabel='narrative' AND x.op='DELETE'
      JOIN onr o ON o.id=x.rid WHERE ev.tabel='haendelse' AND ev.op='DELETE'),
  osk AS MATERIALIZED (
    SELECT o.k,t.id::text AS id FROM public.story_kilde t JOIN ost o ON t.story_id::text=o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN ost o ON ev.tabel='story_kilde' AND ev.j->>'story_id'=o.id),
  osg AS MATERIALIZED (
    SELECT g.subjekt_id AS k,g.id::text AS id FROM public.suggestion g WHERE g.subjekt_type='family' AND g.subjekt_id IN (SELECT id FROM fi)
    UNION SELECT m.k,g.id::text FROM public.suggestion g JOIN omaal m ON g.subjekt_type=m.typ AND g.subjekt_id::text=m.id),
  ofp AS MATERIALIZED (
    SELECT o.k,ev.rid AS id FROM ev JOIN ost o ON ev.tabel='feed_pin' AND ev.j->>'kort_noegle'='story:'||o.id
    UNION SELECT o.k,ev.rid FROM ev JOIN oha o ON ev.tabel='feed_pin'
      AND ev.j->>'kort_noegle' IN ('arkiv:'||o.id,'paadennedag:h:'||o.id)),
  own AS MATERIALIZED (
    SELECT k,'fact'::text AS tabel,id FROM ofa UNION SELECT k,'fact_stedform',id FROM ofa
    UNION SELECT k,'relation',id FROM orl UNION SELECT k,'narrative',id FROM onr
    UNION SELECT k,'story',id FROM ost UNION SELECT k,'assertion',id FROM oas UNION SELECT k,'conclusion',id FROM ocn
    UNION SELECT k,'citation',id FROM oci UNION SELECT k,'note',id FROM ono UNION SELECT k,'haendelse',id FROM oha
    UNION SELECT k,'story_kilde',id FROM osk UNION SELECT k,'suggestion',id FROM osg UNION SELECT k,'feed_pin',id FROM ofp),
  fi_slettes AS MATERIALIZED (SELECT o.k,d.tabel,(d.pk->>'id')::bigint AS id FROM slettes d JOIN own o
    ON o.tabel=d.tabel AND o.id=d.pk->>'id' WHERE d.tabel IN ('fact','note','narrative','haendelse','story','relation','suggestion')),
  fi_historik AS MATERIALIZED (SELECT o.k,count(DISTINCT ev.id) AS n FROM ev JOIN own o ON o.tabel=ev.tabel AND o.id=ev.rid GROUP BY o.k),
  steder AS (SELECT sted,jsonb_agg(jsonb_build_object('tabel',tabel,'pk',pk,'handling',handling,'grund',grund,'fase',fase,'ekstra',ekstra)
      ORDER BY tabel COLLATE "C",pk::text COLLATE "C") AS j FROM plan GROUP BY sted),
  storage AS (SELECT DISTINCT ekstra->>'bucket' AS bucket,ekstra->>'storage_path' AS sti
    FROM plan WHERE handling='slet' AND tabel IN ('media','media_variant') AND ekstra->>'storage_path' IS NOT NULL)
  SELECT jsonb_build_object(
    'person_id',p_person_id,'navn',v_navn,
    'steder',coalesce((SELECT jsonb_object_agg(sted,j) FROM steder),'{}'::jsonb),
    'historik',jsonb_build_object('events',(SELECT count(*) FROM slettes WHERE tabel='change_event'),
      'saet',(SELECT count(*) FROM slettes WHERE tabel='change_set')),
    'familier_slettes',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_del),'[]'::jsonb),
    'familier_bevares',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fam_keep),'[]'::jsonb),
    -- Review 37 P1+P2: kun vielser, der faktisk bliver stående. Bevarede familiers indhold, der slettes (Fam_ind),
    -- pr. familie; de låste medier står for sig.
    'vielser_staar',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM public.fact
      WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep) AND faktatype='vielse'
        AND jsonb_build_object('id',id) NOT IN (SELECT pk FROM slettes WHERE tabel='fact')),'[]'::jsonb),
    -- Codex-fund B: berørte familier udledes af hele Fam_ind-sletteplanen, alle kategorier inkl. historik, via den
    -- transitive ejerskabsmapping ovenfor (own), så en familie med fx kun en story, en relation eller kun historik vises.
    'familieindhold_slettes',coalesce((SELECT jsonb_agg(x.j ORDER BY x.k) FROM (
      SELECT k.id AS k,jsonb_build_object('family_id',k.id,
        'fakta',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='fact'),'[]'::jsonb),
        'noter',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='note'),'[]'::jsonb),
        'narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='narrative'),'[]'::jsonb),
        'haendelser',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='haendelse'),'[]'::jsonb),
        'stories',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='story'),'[]'::jsonb),
        'relationer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='relation'),'[]'::jsonb),
        'forslag',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM fi_slettes WHERE k=k.id AND tabel='suggestion'),'[]'::jsonb),
        -- Antal slettede historik-events om familiens indhold (medlemskaber er ikke indhold og tælles ikke).
        'historik',coalesce((SELECT n FROM fi_historik WHERE k=k.id),0)) AS j
      FROM fi k WHERE EXISTS (SELECT 1 FROM fi_slettes WHERE k=k.id) OR EXISTS (SELECT 1 FROM fi_historik WHERE k=k.id)) x),
      '[]'::jsonb),
    'medier_skjules',coalesce((SELECT jsonb_agg((pk->>'id')::bigint ORDER BY (pk->>'id')::bigint) FROM plan
      WHERE tabel='media' AND handling='skjul'),'[]'::jsonb),
    'samme_som_komponent',coalesce((SELECT jsonb_agg(pid ORDER BY pid) FROM public._samme_som_gruppe(p_person_id)),'[]'::jsonb),
    'forældes',jsonb_build_object('narrativer',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_narratives),'[]'::jsonb),
      'bindinger',coalesce((SELECT jsonb_agg(id ORDER BY id) FROM stale_bindings),'[]'::jsonb)),
    'storage',coalesce((SELECT jsonb_agg(jsonb_build_object('bucket',bucket,'sti',sti)
      ORDER BY bucket COLLATE "C",sti COLLATE "C") FROM storage),'[]'::jsonb),
    'blokeringer',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM (SELECT DISTINCT j FROM blockers) b),'[]'::jsonb),
    'advarsler',coalesce((SELECT jsonb_agg(j ORDER BY j::text COLLATE "C") FROM warnings),'[]'::jsonb),
    'til_kontrol',coalesce((SELECT jsonb_agg(to_jsonb(k) ORDER BY k.sted COLLATE "C",k.tabel COLLATE "C",k.pk::text COLLATE "C")
      FROM private.person_purge_kontrol(p_person_id,v_plan) k),'[]'::jsonb),
    'levende_bruger',EXISTS(SELECT 1 FROM public.profiles WHERE reventlow_person_id=p_person_id)) INTO v_result;
  RETURN v_result||jsonb_build_object('sha256',encode(extensions.digest(convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
END
$purge_preview$;
REVOKE ALL ON FUNCTION private.person_purge_preview_fra_plan(bigint,jsonb) FROM PUBLIC,anon,authenticated,service_role;
DROP FUNCTION private.gaeldende_kandidatkoersel(bigint);

-- Ingen genskabt krop bruger hjælperen længere.
DROP FUNCTION private.import_vielser_er_familie(uuid,uuid);

DO $l1b_rester_fortryd_slut$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_saet(uuid)')
                  AND md5(prosrc) = '4e30a201709dad162a007fb873b7cf84')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_vindue_vurder(uuid,boolean)')
                     AND md5(prosrc) = '13fe4e1d598e592dca449d5984b803b2')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.import_fortryd_personer(text,jsonb)')
                     AND md5(prosrc) = '9833e8e220c35725cb8f9fd720a7b0be')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.begin_import_kerne(uuid,uuid,text,text,boolean)')
                     AND md5(prosrc) = '88d5f5d958d73e7f55be593841df1a52')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)')
                     AND md5(prosrc) = 'fd22d042f0f36024fda1ed997eb9e263')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.check_import_regel(uuid,bigint,integer,text,jsonb)')
                     AND md5(prosrc) = '31d01673e2964cb38e58a919f221a888')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_identity_rule(uuid,text,jsonb)')
                     AND md5(prosrc) = '9ff650fc9d2b31cf6d180996794f34c9')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_apply_reimport_spouse_create(uuid,text,jsonb)')
                     AND md5(prosrc) = 'f6690f47538cf201d092b351b7c96db9')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.person_from_persona_grundlag(text,integer[],boolean,integer)')
                     AND md5(prosrc) = '77a50df63336cd3682d0b6635513d814')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.persona_aar_og_faktum(uuid)')
                     AND md5(prosrc) = '714c6ba5dfb82bf62689aefc96163130')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.write_relation_persona(uuid,text,jsonb)')
                     AND md5(prosrc) = 'd3c529b877e599a14a2d8ca25d5dfd7c')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_source_persona_queue(text,bigint,uuid,integer,text)')
                     AND md5(prosrc) = '873f2e1a5068ed3bc5f99906ce177ef3')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_source_persona_detail(uuid)')
                     AND md5(prosrc) = '55393647d81f0b00401ce14f44cb1f6e')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_afgoer_source_persona(uuid,integer,text,bigint,text,jsonb)')
                     AND md5(prosrc) = 'be176e7c8d12f50e70bde89fabb2f71d')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.write_publication_identity(uuid,text,jsonb)')
                     AND md5(prosrc) = 'a5a6f50bb1b374259ebc6ff70062664b')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.verify_publication_identity_input(uuid)')
                     AND md5(prosrc) = '135b45d412bf31dd3b716fd4eb3980ee')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.control_run_status(uuid)')
                     AND md5(prosrc) = '9bd83b9b7287092c81c2f428496b3aed')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('public.red_register_identity_control_run(uuid,text)')
                     AND md5(prosrc) = 'd51af991098cc7903d50d2f5980dded5')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.check_family_corroboration(uuid,bigint,integer,text,jsonb)')
                     AND md5(prosrc) = 'e4c2809d07f79944d536c099570c88d8')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.spouse_exception_projection(bigint)')
                     AND md5(prosrc) = 'a3b2d3265f2c96db50bdc623d9af895e')
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('private.person_purge_preview_fra_plan(bigint,jsonb)')
                     AND md5(prosrc) = '05a106617f8f97eff44b2c08f5d8bd00')
     OR to_regprocedure('private.gaeldende_kandidatkoersel(bigint)') IS NOT NULL
     OR to_regprocedure('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)') IS NOT NULL
     OR to_regprocedure('private.import_vielser_er_familie(uuid,uuid)') IS NOT NULL
     OR to_regclass('public.ix_change_event_vindue') IS NOT NULL THEN
    RAISE EXCEPTION 'L1B_RESTER_FORTRYD_SLUT: en funktion har ikke basens krop, eller et indeks eller en af de nye funktioner er ikke fjernet' USING ERRCODE = '55000';
  END IF;
END
$l1b_rester_fortryd_slut$;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
