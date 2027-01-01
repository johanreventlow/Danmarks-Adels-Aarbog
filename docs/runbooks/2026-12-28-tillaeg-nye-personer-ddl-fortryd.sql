\set ON_ERROR_STOP on
-- Tilbagerulning af blokken tillaeg-nye-personer (db-migrations.sql, #883): de funktioner, blokken erstattede, får kernens udgave tilbage, og de nye fjernes. Ingen
-- tabel og ingen række ændres. Bagefter er basen, som kernen (blokken tillaeg-kerne) efterlod den. Skal køres i ÉN transaktion (psql -1, eller
-- tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer fortryd-ddl) af funktionernes ejer. Kan køres igen. Skal kernen også af, så kør denne først.
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   TN_FORTRYD_TRANSAKTION  filen køres uden for en transaktion; så ville hver sætning gælde for sig. Eller isolationsniveauet er ikke read committed; så ville
--                           kontrollen ikke se det, en anden gemte, mens filen ventede på låsen
--   TN_FORTRYD_DRIFT        en af blokkens funktioner er hverken præcis blokkens eller præcis kernens (krop, sprog, indstillinger, ejer, hvem der må kalde den),
--                           eller kun en del af blokken findes. En senere ændring har rørt den og ville forsvinde
--   TN_FORTRYD_BRUGT        et tillæg har en ny person på et kort, i en godkendelse eller i det, det har skrevet; også når det er fortrudt siden, eller de nye er
--                           slettet helt. Kernens funktioner kender ikke de spor. Vejen frem er en rettelse, aldrig en tilbagerulning. Linjen siger hvilke spor
--   TN_FORTRYD_IMPORT       en import er ikke lukket. Gør den færdig, eller fortryd den, og prøv igen
--
-- Kroppene, summerne og listen over nye funktioner skrives af tools/tillaeg-kerne-ddl/synk.py ud fra schema.sql uden blokkens sektion; ret dem ikke her.
-- Kør ikke db-rls.sql fra en udgave med blokken bagefter, før blokken er lagt på igen.
SET LOCAL tillaeg_nye.fortryd = 'i_transaktion';
DO $fortryd_transaktion$
BEGIN
  IF current_setting('tillaeg_nye.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'TN_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1); intet er ændret' USING ERRCODE = '55000';
  END IF;
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION 'TN_FORTRYD_TRANSAKTION: isolationsniveauet skal være read committed; intet er ændret' USING ERRCODE = '55000';
  END IF;
END
$fortryd_transaktion$;
SET LOCAL client_min_messages = warning;   -- ingen linje for hver funktion, der er væk, når filen køres igen
SET LOCAL lock_timeout = '300ms';
SET LOCAL statement_timeout = '30s';
DO $tn_fortryd_drift$
DECLARE r record; v_ny integer := 0; v_gammel integer := 0;
BEGIN
  -- Af en funktion, blokken erstattede, skiftede kun kroppen; resten skal være det samme før og efter. gammel er NULL for en ny funktion, som før blokken ikke fandtes.
  -- I prod må Supabases egen rolle service_role kalde _version_delete_row (kendte-afvigelser.txt); det er den eneste undtagelse.
  FOR r IN SELECT x.*, p.oid AS fn, md5(p.prosrc) AS krop,
      (SELECT count(*) FROM pg_proc q WHERE q.pronamespace = split_part(x.sig, '.', 1)::regnamespace AND q.proname = split_part(split_part(x.sig, '(', 1), '.', 2)) AS former,
      ((SELECT l.lanname::text FROM pg_language l WHERE l.oid = p.prolang), p.provolatile::text, p.prosecdef, lower(array_to_string(p.proconfig, ', ')), p.proowner::regrole::text,
       (SELECT coalesce(string_agg(CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, ',' ORDER BY a.grantee::regrole::text COLLATE "C"), '')
          FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
         WHERE a.grantee <> p.proowner AND NOT (x.sig = 'public._version_delete_row(text,jsonb)' AND a.grantee::regrole::text = 'service_role')))
      IS NOT DISTINCT FROM (x.sprog, x.volatilitet, x.definer, lower(x.config), current_user::regrole::text, x.kalder) AS resten_ens
    FROM (VALUES
    -- SYNK summer
    ('private.bogtekst_faste_ord()', '01e69ae3a16840ca91684dfe54e0652c', 'b0634ec962613e7a00b4e7e0acae73a2', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_kontrol(bigint,uuid[],jsonb)', '1aedba3cb1aa66d636975ede43b5cd88', 'f1ff4d3fe2e5bf8d1babe6ce5df8f79d', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_personaer(bigint)', 'c4d8f41d6a4a9ea3ee31cc2c609cb779', '5dca3270f1750b66ca0f14de0a32a194', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.bogtekst_preview_fra_plan(bigint,uuid[],jsonb,jsonb)', '8afaa52f392a39a82ab5e9938536cbf9', 'cb1a9ee050b6665103fc7314b32ad556', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.decide_source_persona_identity(uuid,bigint,integer,text,jsonb,text)', '39d9c1e1328fb0dd9f777f9f65a6579b', '46bedef73ac7aff0f765a2f061edcb18', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.import_fortryd_beregn(uuid)', '1a7923a0caa029457048574992af80d6', 'e7c78d7feb972149f359cb3d66b5088a', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private, timezone=UTC, extra_float_digits=1, IntervalStyle=postgres, bytea_output=hex', ''),
    ('private.import_fortryd_slet_tabel(text)', 'a094f07e7fa939d81da7deb9864596f3', '5afb29571c03ea7a10ee276c08f7a9d0', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', ''),
    ('private.import_vindue_vurder(uuid,boolean)', 'b2ecdab4430fdab0298645d049a2cdca', '3fee692973ce92cd6bea1ebbd280289d', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private, timezone=UTC', ''),
    ('private.person_purge_historik(bigint)', '795dd5c00385bb5028f61a046ddd8eba', 'e3697e3f09915541a2674c564674047a', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_inventar()', 'f2c3a59c40c09b8feee43f2c0a71b7a2', 'b94e1c154f83a0f0e6b51363908fc6a4', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_kontrol(bigint,jsonb)', '0ac03e3a9a134a7b1f14d08bb84efee1', '329baf29f439420d12b00b7eb4c23023', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_naevner(jsonb,bigint,text[],text)', '0d133048784e52e119ca0e11b2ded608', NULL, 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_navnesoegning(bigint)', '83bc3977adb2163ca526429132092207', NULL, 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_plan_fra_historik(bigint,jsonb)', '131e53412e2c68000d064edad921cac6', 'd30d31e028ebdfed24e9d5fdff58120f', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_undtagelser()', 'a8768cfd9cbc48bf33b725d29162a0fc', '0f82ac258fdbf55e4663df7861cf4bd5', 'sql', 'i', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_purge_vielser(bigint)', '0dd81fbb407843ebdd92fcb4d3d69260', NULL, 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.person_slet_spaerring(bigint)', '4bb425523b7e99988ee6c3099fb8e589', 'd97be1fc69b47c8843b8f422bfc94ba1', 'plpgsql', 's', false, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_beslaegtet(uuid,jsonb,jsonb)', '89ee6d19418944740b8b060920230f40', NULL, 'sql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_daekning(uuid)', '52f19f776f846611c363adc944f0480e', '50ab0eda2f55025d8dbe2c2cca1afa07', 'sql', 's', true, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_dato(text)', '1d5d3b97aa5d3b4d939b36c63cb21679', NULL, 'plpgsql', 'i', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_er_dublet(bigint)', 'f5f6ac3fe4ae6ea073579b3c88a518c2', NULL, 'sql', 's', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_familie(uuid,text)', '2fcc0d3252998bcac1fa8f568dff1522', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_foraeldre(uuid,jsonb)', 'a108939ecb4bc4429501efd342c7723a', NULL, 'sql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_fortryd_maal(uuid)', '70befdd561436d3d229e36258b220bba', '8171f5f61a2b2168f015ffcc99303dff', 'plpgsql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_har_navn(text)', '45487f55d85c5125f14d0040b6473312', NULL, 'plpgsql', 'i', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_henvisning_ok(jsonb)', 'bc3c85187cc7288388a340bff4ab00da', NULL, 'plpgsql', 'i', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_hoved(jsonb)', 'fb71f448345946bebe63222fa324f080', NULL, 'sql', 's', false, 'search_path=pg_catalog, public', ''),
    ('private.tillaeg_kandidat_summer(uuid,jsonb)', '046a1ae6fccae1bae1c36d72a976ff3b', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_kort_med(bigint[],bigint[])', 'c511624d81d3eb69b5286f9e2dea4122', NULL, 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_kort_rens(jsonb,bigint[],bigint[])', '461fcbd3eabb12a3c5154ecaa4b16f78', NULL, 'plpgsql', 'i', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_kortkobling(uuid[])', '4e2c3ed572ffcbe37594c7ec51a3477e', 'ac92871c45d8ea94a78cea7590a2d131', 'sql', 's', true, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_ligner(uuid,jsonb)', '72739d5b9f3f0640dac1ec9e67817768', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_navneled(text)', '4e07b06476cea0e91f5299ef4fee79a1', NULL, 'plpgsql', 'i', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_ny(uuid,text)', 'eacbce706b9e81f0e62d27fbaa4b6c87', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_ny_kort(private.creation_import,text,jsonb)', '4198f0dfbab581e222306defb9f9da99', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_ny_person_ok(uuid,uuid,bigint)', '85cc6fc1c2cf4b2e34425d91a99e57ee', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_nye_kontrol(uuid)', '7dbe3a414c0b196928ea456d129e4060', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_nye_ok(jsonb)', '0e319d5d0578fe450f5c3c08081ee1d3', NULL, 'plpgsql', 'i', false, 'search_path=pg_catalog', ''),
    ('private.tillaeg_nye_raekker(uuid)', '14206073f8f35b3c5d7b0c536a5d3040', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_oploes(uuid,jsonb)', '3020671b02ae1e9bb64d7a117d550848', NULL, 'plpgsql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_trin()', 'ed84dc753649eb27a36dcd6a3b67da37', '4b802c33f0bb4fc8e2ce27b64c2cfc7f', 'sql', 's', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb)', '7fca311ec1c63f033de27a26ff64983c', 'cbb9ac256bbbec48de7d507b01b86d4f', 'plpgsql', 'v', false, 'search_path=pg_catalog, public, private, DateStyle=ISO, YMD', ''),
    ('private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)', 'b42834947c39c5c399d86faa92562503', '8b52376fdd16676095e20dc46147474d', 'plpgsql', 'v', false, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_trin_ny_familie(private.creation_import,private.reimport_batch,text,jsonb)', '51679fa82d9077ae3479f0750ab49933', NULL, 'plpgsql', 'v', false, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_trin_ny_person(private.creation_import,private.reimport_batch,text,jsonb)', '573073aff129fa794b811cbe51e4dcdf', NULL, 'plpgsql', 'v', false, 'search_path=pg_catalog, private', ''),
    ('private.tillaeg_trin_nyt_barn(private.creation_import,private.reimport_batch,text,jsonb)', '8217d6005e53bf158bfb229bb36c43db', NULL, 'plpgsql', 'v', false, 'search_path=pg_catalog, public, private', ''),
    ('private.tillaeg_trin_vielse(private.creation_import,private.reimport_batch,text,jsonb)', '65c576fd09f37c3ffd03b43a705806ba', '97f2e04ebf07e296b6622a74bae12b6b', 'plpgsql', 'v', false, 'search_path=pg_catalog, public, private, DateStyle=ISO, YMD', ''),
    ('public._version_delete_row(text,jsonb)', '6e933ce16169f97e29bcd614a8469fa2', '37cddb7dc2923f69a6cdf70429bd6e1d', 'plpgsql', 'v', false, 'search_path=public', ''),
    ('public.red_luk_import_vindue_nu(uuid,text,integer)', '776d172b8c0346e400db263776ec0661', NULL, 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated'),
    ('public.red_slet_person_helt(bigint,text)', 'df41a0c7b0e57cdb717863cc77691a38', '54efeba970750185f9485114957ba5e0', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private, jit=off', 'authenticated'),
    ('public.red_tillaeg_afslut(uuid)', '00fe86be896a98691210335472e0ba17', '6f17c4de97a58827955663ef679fea55', 'plpgsql', 'v', true, 'search_path=pg_catalog, public, private', 'authenticated')
    -- SYNK SLUT summer
  ) x(sig, ny, gammel, sprog, volatilitet, definer, config, kalder) LEFT JOIN pg_proc p ON p.oid = to_regprocedure(x.sig) LOOP
    IF r.fn IS NULL AND r.gammel IS NULL AND r.former = 0 THEN v_gammel := v_gammel + 1;
    ELSIF r.krop = r.ny AND r.resten_ens AND r.former = 1 THEN v_ny := v_ny + 1;
    ELSIF r.krop = r.gammel AND r.resten_ens AND r.former = 1 THEN v_gammel := v_gammel + 1;
    ELSE RAISE EXCEPTION 'TN_FORTRYD_DRIFT: %', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF v_ny > 0 AND v_gammel > 0 THEN
    RAISE EXCEPTION 'TN_FORTRYD_DRIFT: kun en del af blokken findes' USING ERRCODE = '55000';
  END IF;
END
$tn_fortryd_drift$;

-- Kernens kroppe, ordret. De kommer tilbage, før de funktioner fjernes, som blokkens udgaver kalder. Ejer og rettigheder følger med en funktion, der erstattes, og er lige
-- kontrolleret ovenfor. Ingen tabel låses her.
-- SYNK gamle kroppe
CREATE OR REPLACE FUNCTION private.person_slet_spaerring(p_person_id bigint)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = pg_catalog, public, private AS $person_slet_spaerring$
BEGIN
  RETURN CASE
    WHEN EXISTS (SELECT 1 FROM public.narrative n
                  WHERE n.subjekt_type = 'person' AND n.subjekt_id = p_person_id
                    AND (EXISTS (SELECT 1 FROM private.narrative_publication_event e WHERE e.narrative_id = n.id)
                      OR EXISTS (SELECT 1 FROM private.narrative_legacy_publication l WHERE l.narrative_id = n.id))) THEN 'publicering'
    WHEN EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.canonical_person_id = p_person_id)
      OR EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.canonical_person_id = p_person_id) THEN 'kildeidentitet'
    WHEN EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.candidate_person_id = p_person_id) THEN 'kandidat'
    WHEN EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.person_id = p_person_id)
      OR EXISTS (SELECT 1 FROM private.creation_import_udskudt u WHERE u.person_id = p_person_id) THEN 'import'
  END;
END $person_slet_spaerring$;
CREATE OR REPLACE FUNCTION _version_delete_row(p_tabel text, p_pk jsonb)
RETURNS void LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
  IF p_tabel='relation' THEN
    PERFORM private.prelock_identity_relation_delete((p_pk->>'id')::bigint);
  END IF;
  EXECUTE format('DELETE FROM %I WHERE %s', p_tabel, _version_pk_where(p_tabel, p_pk));
END $$;
CREATE OR REPLACE FUNCTION private.decide_source_persona_identity(
  p_source_persona_id uuid,
  p_canonical_person_id bigint,
  p_expected_version integer,
  p_decision_status text,
  p_evidence jsonb,
  p_origin text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_name text;
  v_current_version integer;
  v_new_version integer;
  v_purge_previous_version integer;
  v_decided_at timestamptz := clock_timestamp();
  v_pb record;
BEGIN
  IF v_actor IS NULL OR public.current_rolle()<>'redaktion' THEN
    RAISE EXCEPTION 'EVIDENCE_ROLE_FORBIDDEN';
  END IF;
  -- V-2/Q7: kun denne præcise form og en privat kvittering i samme transaktion/backend.
  -- Tjek før de generelle fejl, så ugyldige purge-kald altid fejler med purge-formfejlen.
  IF p_origin='person_purge' THEN
    IF p_decision_status IS DISTINCT FROM 'rejected' OR p_canonical_person_id IS NOT NULL
       OR p_expected_version IS DISTINCT FROM 0
       OR p_evidence IS DISTINCT FROM '{"reason":"not_a_person"}'::jsonb THEN
      RAISE EXCEPTION 'EVIDENCE_PERSON_PURGE_SHAPE';
    END IF;
    SELECT m.forrige_version INTO v_purge_previous_version FROM private.person_purge_manifest m
      WHERE m.xid=pg_current_xact_id() AND m.backend_pid=pg_backend_pid()
        AND m.tabel='private.source_persona_identity' AND m.grund='hel_stroem'
        AND m.pk=jsonb_build_object('source_persona_id',p_source_persona_id) AND m.forrige_version>=1;
    IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_PERSON_PURGE_SHAPE'; END IF;
  END IF;
  IF p_expected_version IS NULL OR p_expected_version<0 THEN
    RAISE EXCEPTION 'EVIDENCE_EXPECTED_VERSION_REQUIRED';
  END IF;
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text)
    INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;
  IF p_decision_status NOT IN ('accepted','rejected','unresolved','superseded')
     OR (p_decision_status='accepted' AND p_canonical_person_id IS NULL)
     OR (p_decision_status<>'accepted' AND p_canonical_person_id IS NOT NULL)
     OR jsonb_typeof(p_evidence)<>'object' OR p_evidence='{}'::jsonb THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_DECISION_INVALID';
  END IF;

  -- Persona-rækken findes også før første state-række og er derfor den stabile
  -- serialiseringslås for to samtidige initiale afgørelser.
  PERFORM 1 FROM private.source_persona
   WHERE id=p_source_persona_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_PERSONA_NOT_FOUND'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.source_persona_mention
     WHERE persona_id=p_source_persona_id
  ) THEN
    RAISE EXCEPTION 'EVIDENCE_PERSONA_BASIS_REQUIRED';
  END IF;
  SELECT version INTO v_current_version
    FROM private.source_persona_identity
   WHERE source_persona_id=p_source_persona_id FOR UPDATE;
  v_current_version:=coalesce(v_current_version,0);
  IF p_origin='person_purge' AND (v_current_version<>0 OR EXISTS (
      SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=p_source_persona_id)) THEN
    RAISE EXCEPTION 'EVIDENCE_PERSON_PURGE_SHAPE';
  END IF;
  IF v_current_version<>p_expected_version THEN
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_VERSION_CONFLICT: expected %, current %',
      p_expected_version,v_current_version;
  END IF;
  -- Trin 5b (spec §6.2): lås gammelt og nyt mål — og ved family_corroboration også hovedpersonen —
  -- i den totale orden (person → familie → medlemmer) før nogen efterprøvning eller skrivning.
  PERFORM private.lock_family_rows(ARRAY(SELECT DISTINCT x FROM unnest(ARRAY[
      (SELECT canonical_person_id FROM private.source_persona_identity WHERE source_persona_id=p_source_persona_id),
      p_canonical_person_id,
      CASE WHEN p_origin='family_corroboration' THEN private.spouse_principal_person(p_source_persona_id) END]) x
    WHERE x IS NOT NULL ORDER BY 1));
  -- Trin 5a-guard (#151): oprindelsen er strukturel. Kernen har ingen grants; kun
  -- serverfunktioner kalder den, og hver oprindelse har sine egne krav.
  IF p_origin='person_purge' THEN
    v_new_version:=v_purge_previous_version+1;
  ELSIF p_origin='human' THEN
    IF coalesce(p_evidence->>'basis','') NOT IN ('web_detail','human_sheet') THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
  ELSIF p_origin='person_create' THEN
    IF p_decision_status<>'accepted' OR p_expected_version<>0 OR NOT (p_evidence ? 'batch_id') OR p_evidence ? 'basis' THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
    -- Kvitteringen beviser, at personen er oprettet af insert_person_with_receipt i DENNE
    -- toptransaktion (xid8: epoke-sikker og ens i subtransaktioner); den forbruges én gang.
    DELETE FROM private.person_create_receipt WHERE person_id=p_canonical_person_id AND xact_id=pg_current_xact_id();
    IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_IDENTITY_CREATE_RECEIPT_MISSING'; END IF;
  ELSIF p_origin='legacy_match' THEN
    -- 149b: den faste 1:1-kobling via person_external_id, efterprøvet her — ikke kun i writeren.
    IF p_decision_status<>'accepted' OR p_expected_version<>0 OR p_evidence ? 'basis'
       OR p_evidence->>'authority' IS DISTINCT FROM 'person_external_id'
       OR (p_evidence->'person_external_id'->>'person_id')::bigint IS DISTINCT FROM p_canonical_person_id
       OR (p_evidence->'person_external_id'->>'source_id')::bigint IS DISTINCT FROM
          (SELECT sp.source_id FROM private.source_persona sp WHERE sp.id=p_source_persona_id)
       OR (SELECT count(*) FROM public.person_external_id x
            WHERE x.source_id=(p_evidence->'person_external_id'->>'source_id')::bigint
              AND x.record_key=p_evidence->'person_external_id'->>'record_key')<>1
       OR NOT EXISTS (SELECT 1 FROM public.person_external_id x
            WHERE x.source_id=(p_evidence->'person_external_id'->>'source_id')::bigint
              AND x.record_key=p_evidence->'person_external_id'->>'record_key' AND x.person_id=p_canonical_person_id)
       OR (SELECT count(*) FROM public.person_external_id x
            WHERE x.source_id=(p_evidence->'person_external_id'->>'source_id')::bigint AND x.person_id=p_canonical_person_id)<>1 THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
  ELSIF p_origin='reversal' THEN
    IF p_decision_status<>'superseded' OR NOT (p_evidence ? 'reversed_batch_id') OR p_evidence ? 'basis' THEN
      RAISE EXCEPTION 'EVIDENCE_IDENTITY_BASIS_REQUIRED';
    END IF;
  ELSIF p_origin='family_corroboration' THEN
    PERFORM private.check_family_corroboration(p_source_persona_id,p_canonical_person_id,p_expected_version,
                                                p_decision_status,p_evidence);
  ELSIF p_origin='relation_person_create' THEN
    -- Trin 5b 2b-ii (spec §6): kun en afdød-erklæret new_person_needed bliver til en ny person.
    IF p_decision_status<>'accepted' OR p_evidence ? 'basis' OR NOT (p_evidence ? 'batch_id')
       OR p_evidence->>'method' IS DISTINCT FROM 'relation-person-create-v1'
       OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
                       WHERE i.source_persona_id=p_source_persona_id AND i.decision_status='unresolved'
                         AND i.evidence->>'reason'='new_person_needed' AND i.evidence ? 'deceased'
                         AND i.evidence->'deceased'=p_evidence->'deceased') THEN
      RAISE EXCEPTION 'RELATION_PERSON_CREATE_ORIGIN_INVALID';
    END IF;
    DELETE FROM private.person_create_receipt WHERE person_id=p_canonical_person_id AND xact_id=pg_current_xact_id();
    IF NOT FOUND THEN RAISE EXCEPTION 'EVIDENCE_IDENTITY_CREATE_RECEIPT_MISSING'; END IF;
  ELSIF p_origin='publication_binding' THEN
    -- Trin 6b (spec §4.3.1): personaen peger på personen, recordens publicerede narrativ handler om. Kernen efterprøver
    -- selv strukturen (ikke kun writeren): bindingen er den, personaens primary-mention fører til via recordens gældende
    -- helpost (helpost-slagsen = mention-observationens slags, så reglen er ikke udgavebundet), den er publiceret og
    -- peger på målpersonen; personen har præcis én person_external_id for kilden; ingen anden persona har en mention i
    -- helposten. Writeren holder låsen på bindingen; kernen låser personaen og målpersonen som ved de øvrige oprindelser.
    -- Version 0, eller (trin 6b opfølgning, I2) den aktuelle version af en fortrudt publikationsidentitet: versionen er
    -- allerede lig den aktuelle (ovenfor), og identitetsrækken er låst, så vagten læser den tilstand, der overskrives.
    IF p_decision_status<>'accepted' OR (p_expected_version<>0 AND NOT private.publication_identity_reverted(p_source_persona_id))
       OR p_evidence ? 'basis'
       OR p_evidence->>'authority' IS DISTINCT FROM 'narrative_record_publication'
       OR coalesce(p_evidence->>'binding_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RAISE EXCEPTION 'PUBLICATION_BINDING_ORIGIN_INVALID';
    END IF;
    SELECT * INTO v_pb FROM private.publication_persona_binding(p_source_persona_id);
    IF v_pb.binding_status IS DISTINCT FROM 'published'
       OR v_pb.binding_id IS DISTINCT FROM (p_evidence->>'binding_id')::uuid
       OR v_pb.person_id IS DISTINCT FROM p_canonical_person_id
       OR (SELECT count(*) FROM public.person_external_id x JOIN private.source_persona sp ON sp.source_id=x.source_id
            WHERE sp.id=p_source_persona_id AND x.person_id=p_canonical_person_id)<>1
       OR EXISTS (SELECT 1 FROM private.source_persona_mention spm JOIN private.source_mention sm ON sm.id=spm.mention_id
                   WHERE sm.observation_id=v_pb.observation_id AND spm.persona_id<>p_source_persona_id) THEN
      RAISE EXCEPTION 'PUBLICATION_BINDING_ORIGIN_INVALID';
    END IF;
  ELSIF p_origin='import_regel' THEN
    -- 7b L1b Task 8: regelafgørelse under en åben importbatch. Kernen efterprøver selv strukturen (hjælperen læser kun).
    PERFORM private.check_import_regel(p_source_persona_id,p_canonical_person_id,p_expected_version,p_decision_status,p_evidence);
    -- Tillæggets identitetshændelse bevarer aktørens id uden at kopiere en profiltekst.
    IF p_evidence->>'rule'='tillaeg-kendt-person-v1' THEN v_actor_name:=v_actor::text; END IF;
  ELSE
    RAISE EXCEPTION 'EVIDENCE_IDENTITY_ORIGIN_INVALID';
  END IF;
  v_new_version:=coalesce(v_new_version,v_current_version+1);

  -- Indholds-id (#151, spec §3): hændelsens id afledes af (persona, version) for alle oprindelser.
  BEGIN
    INSERT INTO private.source_persona_identity_event(
      id,source_persona_id,canonical_person_id,decision_status,version,evidence,
      decided_by,decided_by_name,decided_at
    ) VALUES (
      private.content_uuid('identity-event',jsonb_build_object('source_persona_id',p_source_persona_id,'version',v_new_version)),
      p_source_persona_id,p_canonical_person_id,p_decision_status,v_new_version,
      p_evidence,v_actor,v_actor_name,v_decided_at
    );
  EXCEPTION WHEN unique_violation THEN
    IF EXISTS (SELECT 1 FROM private.source_persona_identity_event
                WHERE id=private.content_uuid('identity-event',jsonb_build_object('source_persona_id',p_source_persona_id,'version',v_new_version))
                  AND (source_persona_id,version) IS DISTINCT FROM (p_source_persona_id,v_new_version)) THEN
      RAISE EXCEPTION 'DETERMINISTIC_ID_COLLISION: identity-event';
    END IF;
    RAISE;
  END;
  INSERT INTO private.source_persona_identity(
    source_persona_id,canonical_person_id,decision_status,version,evidence,
    decided_by,decided_by_name,decided_at,updated_at
  ) VALUES (
    p_source_persona_id,p_canonical_person_id,p_decision_status,v_new_version,
    p_evidence,v_actor,v_actor_name,v_decided_at,v_decided_at
  )
  ON CONFLICT(source_persona_id) DO UPDATE SET
    canonical_person_id=excluded.canonical_person_id,
    decision_status=excluded.decision_status,
    version=excluded.version,
    evidence=excluded.evidence,
    decided_by=excluded.decided_by,
    decided_by_name=excluded.decided_by_name,
    decided_at=excluded.decided_at,
    updated_at=excluded.updated_at;
  RETURN v_new_version;
END $$;
CREATE OR REPLACE FUNCTION private.person_purge_inventar()
RETURNS TABLE(sted text, tabel text, kolonner text[], handling text, fase text, grund text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
  SELECT * FROM (VALUES
    -- §1a Kerne og hårde FK'er
    ('S1',   'person', ARRAY['id','status','koen','visning_navn','visning_foedt','visning_doed','visning_titel',
                             'visning_efternavn','visning_fuldt_navn','visning_floruit'], 'slet', '11', 'egen'),
    ('S2',   'person_external_id', ARRAY['person_id','source_id','record_key'], 'slet', '10', 'egen'),
    ('S3',   'family_member', ARRAY['person_id','family_id'], 'slet', '10', 'egen'),
    ('S4',   'slaegtsnavn_karantaene', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S5',   'profiles', ARRAY['reventlow_person_id'], 'nulstil', '10', 'andres_ref'),
    ('S6',   'bookmark', ARRAY['person_id'], 'slet', '4', 'egen'),
    ('S7',   'person_slaegt_membership', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S8',   'person_lineage_membership', ARRAY['person_id'], 'slet', '10', 'egen'),
    ('S9',   'private.person_create_receipt', ARRAY['person_id'], 'slet', '11', 'egen'),
    ('S10',  'private.source_persona_identity', ARRAY['source_persona_id','canonical_person_id'], 'slet', '2l+2m', 'hel_stroem'),
    ('S11a', 'private.source_persona_identity_event', ARRAY['source_persona_id'], 'slet', '2k', 'hel_stroem'),
    ('S11b', 'private.source_persona_identity_event', ARRAY['source_persona_id','canonical_person_id'], 'slet', '2k', 'andres_ref'),
    ('S11c', 'private.source_persona_identity_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S12',  'private.source_persona_identity_candidate', ARRAY['candidate_person_id'], 'slet', '2j', 'egen'),
    -- §1b Kerne-evidens
    ('S13',  'fact', ARRAY['subjekt_type','subjekt_id'], 'slet', '8', 'egen'),
    ('S13b', 'fact', ARRAY['subjekt_type','subjekt_id'], 'slet', '8', 'familie'),
    ('S14',  'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'egen'),
    ('S14b', 'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'familie'),
    ('S15',  'assertion', ARRAY['target_type','target_id'], 'slet', '6', 'egen'),
    ('S16',  'conclusion', ARRAY['target_type','target_id','valgt_assertion_id'], 'slet', '6', 'egen'),
    ('S17',  'citation', ARRAY['assertion_id'], 'slet', '6', 'egen'),
    ('S18',  'note', ARRAY['target_type','target_id'], 'slet', '6', 'egen'),
    ('S19',  'relation', ARRAY['subjekt_type','subjekt_id','objekt_type','objekt_id'], 'slet', '8', 'egen'),
    ('S20',  'assertion', ARRAY['objekt_type','objekt_id'], 'blokér', '0', NULL),
    ('NY-A', 'assertion', ARRAY['objekt_type','objekt_id'], 'blokér', '0', NULL),
    -- Steder fase 3: koblingen fra et af F's/F_fam's fakta til en navneform. Slettes eksplicit før faktummet; formen
    -- (place_navneform) er steddata og står.
    ('NY-F', 'fact_stedform', ARRAY['fact_id'], 'slet', '8', 'egen'),
    -- §1c Narrativ, publicering, formidling
    ('S21',  'narrative', ARRAY['subjekt_type','subjekt_id'], 'slet', '7', 'egen'),
    ('S22',  'private.narrative_record_publication', ARRAY['narrative_id'], 'slet', '3d', 'egen'),
    -- M2-4: et familienarrativ i N (Fam_del) har sin egen grund i append-only-tjekket.
    ('S23',  'private.narrative_publication_event', ARRAY['narrative_id'], 'slet', '3b', 'egen'),
    ('S23',  'private.narrative_publication_event', ARRAY['narrative_id'], 'slet', '3b', 'familie'),
    ('S23b', 'private.narrative_publication_event', ARRAY['before_state','after_state','decision_basis'], 'bevar_andres', NULL, NULL),
    ('S23b', 'private.narrative_legacy_publication', ARRAY['baseline_state'], 'bevar_andres', NULL, NULL),
    ('S24',  'private.narrative_legacy_publication', ARRAY['latest_event_id'], 'nulstil', '3a', 'egen'),
    ('S24',  'private.narrative_legacy_publication', ARRAY['narrative_id'], 'slet', '3c', 'egen'),
    ('S25',  'haendelse', ARRAY['narrative_id'], 'slet', '7', 'egen'),
    ('S26',  'haendelse', ARRAY['subjekt_type','subjekt_id'], 'slet', '5', 'egen'),
    ('S27',  'haendelse', ARRAY['fact_id','relation_id'], 'loesn', '5', 'andres_ref'),
    ('S28',  'text_mention', ARRAY['kilde_type','kilde_id'], 'slet', '6/7', 'afledt'),
    -- S29: link-tokens til P (og til Fam_del/M_del) i prosa, der bevares (slettegraf §4.1).
    ('S29',  'text_mention', ARRAY['maal_type','maal_id'], 'blokér', '0', NULL),
    ('S29',  'narrative', ARRAY['tekst'], 'blokér', '0', NULL),
    ('S29',  'note', ARRAY['indhold'], 'blokér', '0', NULL),
    ('S29',  'story', ARRAY['titel','tekst'], 'blokér', '0', NULL),
    ('S29',  'entity_description', ARRAY['tekst'], 'blokér', '0', NULL),
    ('S29',  'haendelse', ARRAY['klausul'], 'blokér', '0', NULL),
    ('S29',  'suggestion', ARRAY['vaerdi','note','kilde_fritekst','payload'], 'blokér', '0', NULL),
    ('S29',  'citation', ARRAY['citat_tekst'], 'blokér', '0', NULL),
    ('S29',  'assertion', ARRAY['vaerdi_tekst','date_raw'], 'blokér', '0', NULL),
    ('S29',  'media', ARRAY['titel'], 'blokér', '0', NULL),
    ('S30',  'story', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S30',  'story_kilde', ARRAY['story_id'], 'slet', '4', 'egen'),
    ('S31',  'story', ARRAY['haendelse_id','fact_id','relation_id'], 'loesn', '5-8', 'andres_ref'),
    ('S32',  'feed_pin', ARRAY['kort_noegle'], 'slet', '4', 'egen'),
    ('NY-B', 'feed_pin', ARRAY['kort_noegle'], 'slet', '4', 'egen'),
    ('S32c', 'feed_pin', ARRAY['kort_noegle'], 'bevar_andres', NULL, NULL),
    ('S33',  'entity_description', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S33',  'private.entity_description_source', ARRAY['description_id'], 'slet', '4', 'egen'),
    ('S34',  'suggestion', ARRAY['subjekt_type','subjekt_id'], 'slet', '4', 'egen'),
    ('S34b', 'suggestion', ARRAY['payload','vaerdi','note','kilde_fritekst'], 'blokér', '0', NULL),
    -- §1d Rettelsesjournaler, medier, familier
    ('S35',  'import_korrektion', ARRAY['import_key','record_key','importeret','korrigeret'], 'slet', '6', 'egen'),
    ('S36',  'paastand_korrektion', ARRAY['assertion_id','foer','efter'], 'slet', '6', 'egen'),
    ('S37',  'media', ARRAY['id','storage_path'], 'slet', '9', 'egen'),
    ('S37',  'media_variant', ARRAY['media_id','storage_path'], 'slet', '9', 'egen'),
    ('S37b', 'media', ARRAY['titel','original_filnavn','kunstner'], 'bevar_andres', NULL, NULL),
    -- NY-E (review 37 P1+P2): bevaret medie, en ikke-offentlig P var afbildet på → maa_publiceres=false. Ikke i
    -- manifestet (ingen append-only); ingen grund. Fase 9 sammen med medierne; L11b låser rækken.
    ('NY-E', 'media', ARRAY['id','maa_publiceres'], 'skjul', '9', NULL),
    ('S38',  'family', ARRAY['id'], 'slet', '10', 'familie'),
    ('S38b', 'family', ARRAY['id'], 'bevar_andres', NULL, NULL),
    ('S38b', 'citation', ARRAY['citat_tekst'], 'bevar_andres', NULL, NULL),
    ('S38b', 'assertion', ARRAY['vaerdi_tekst'], 'bevar_andres', NULL, NULL),
    -- §1e Private ledgers (+ »Afgørelser« Q6)
    ('S39a', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    ('S39b', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'blokér', '0', NULL),
    -- R39: andres binding til Fam_keep afhænger af en ikke-principal persona i X.
    ('S39f', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'blokér', '0', NULL),
    ('S39c', 'private.interpretation_promotion', ARRAY['target_type','target_id'], 'bevar_andres', NULL, NULL),
    ('Prom_egen_fam', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    ('S40',  'private.legacy_placement_disposition', ARRAY['person_id'], 'slet', '2i', 'egen'),
    ('S41a', 'private.reimport_event', ARRAY['canonical_person_id','payload'], 'slet', '2g', 'egen'),
    ('S41b', 'private.reimport_event', ARRAY['payload'], 'bevar_andres', NULL, NULL),
    ('S42',  'private.reimport_name_completion_result', ARRAY['person_id','fact_id','assertion_id','citation_id','conclusion_id'],
             'slet', '2f', 'egen'),
    ('S43a', 'private.reimport_case_event', ARRAY['action','payload'], 'slet', '2h', 'egen'),
    ('S43b', 'private.reimport_case_event', ARRAY['payload'], 'bevar_andres', NULL, NULL),
    ('S44a', 'private.reimport_authorization', ARRAY['authorized_elements'], 'bevar_andres', NULL, NULL),
    ('S44b', 'private.reimport_case_authorization', ARRAY['authorized_elements'], 'bevar_andres', NULL, NULL),
    ('S45a', 'private.identity_control_parent_card', ARRAY['counterpart_person_id','family_id','partner_ids'], 'slet', '2e', 'egen'),
    ('M5',   'private.identity_control_parent_event', ARRAY['card_id'], 'slet', '2d', 'afledt'),
    ('S45b', 'private.identity_control_parent_card', ARRAY['partner_ids','family_id'], 'bevar_andres', NULL, NULL),
    ('S45b', 'private.identity_control_parent_event', ARRAY['note'], 'bevar_andres', NULL, NULL),
    ('S46',  'private.identity_control_sample', ARRAY['mapping','expected'], 'bevar_andres', NULL, NULL),
    -- S47 henviser til S10-S12/S11c (slettegraf: uden egen handling).
    ('S47',  'private.source_persona_identity_candidate', ARRAY['basis'], 'ingen', NULL, NULL),
    ('S47',  'private.source_persona_identity', ARRAY['evidence'], 'ingen', NULL, NULL),
    ('S47',  'private.source_persona_identity_event', ARRAY['evidence'], 'ingen', NULL, NULL),
    ('S48',  'private.interpretation_promotion', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S48',  'private.relation_classification_event', ARRAY['state_sha256'], 'bevar_andres', NULL, NULL),
    ('S48',  'private.source_persona_identity_candidate', ARRAY['family_context_sha256'], 'bevar_andres', NULL, NULL),
    ('S49a', 'private.relation_reopen', ARRAY['superseded_promotion_id','from_family_id','to_family_id'], 'slet', '2b', 'afledt'),
    ('S49b', 'private.text_revision_reconciliation', ARRAY['old_promotion_id','new_promotion_id','revision_batch_id',
                                                           'revision_element_id'], 'slet', '2a', 'afledt'),
    ('S49c', 'private.marriage_ordinal_correction', ARRAY['family_id','evidence'], 'bevar_andres', NULL, NULL),
    -- S49d følger S39b: en genåbning til Fam_del, hvis promotion ikke er P's, blokerer.
    ('S49d', 'private.relation_reopen', ARRAY['from_family_id','to_family_id'], 'blokér', '0', NULL),
    ('S50',  'private.narrative_record_cutover_receipt', ARRAY['result'], 'bevar_andres', NULL, NULL),
    ('S51',  'private.identity_relation_update_prelock', ARRAY['locked_person_ids','relation_id','current_signature',
                                                              'target_signature'], 'ingen', NULL, NULL),
    -- S58: øvrige jsonb/fritekst på fortolkningsniveau eller i bogens lag (Q9: til_kontrol).
    ('S58',  'private.interpretation_promotion', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.interpretation', ARRAY['value','decision_evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_persona_identity_candidate', ARRAY['basis'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.relation_reopen', ARRAY['context','note'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.text_revision_reconciliation', ARRAY['context'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.relation_classification_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.marriage_ordinal_correction', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.legacy_placement_disposition', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_record_placement_decision', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58',  'private.source_persona_placement_decision', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('NY-C', 'private.identity_control_exclusion', ARRAY['source_persona_id'], 'bevar_andres', NULL, NULL),
    ('NY-D', 'private.relation_persona_profile', ARRAY['profile','source_id','predicate_forms','text_form','vielsesform'], 'ingen', NULL, NULL),
    -- Task 7 / R28: fritekstkontrol er selvstændig fra sletteplanen.
    ('S34b', 'suggestion', ARRAY['payload','vaerdi','note','kilde_fritekst'], 'bevar_andres', NULL, NULL),
    ('S38b', 'note', ARRAY['indhold'], 'bevar_andres', NULL, NULL),
    ('S38b', 'narrative', ARRAY['tekst'], 'bevar_andres', NULL, NULL),
    ('S58', 'note', ARRAY['indhold'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.identity_control_event', ARRAY['reason'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.identity_control_exclusion', ARRAY['reason'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_record_anchor_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_record_revision_event', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.source_observation_text', ARRAY['evidence'], 'bevar_andres', NULL, NULL),
    ('S58', 'private.entity_description_source', ARRAY['citation_note'], 'bevar_andres', NULL, NULL),
    -- 16b (B54): en disposition er en afgørelse, ikke persondata; sletningen nulstiller dens person_id og bevarer rækken som audit.
    ('L1b-disposition', 'private.creation_import_disposition', ARRAY['person_id'], 'nulstil', '10', 'egen'),
    -- 16b (B55): en forberedt køpost (en ventende skrivning) og importens egne familier blokerer stadig; en skrevet eller fjernet række er
    -- historik, og sletningen nulstiller dens person_id.
    ('L1b-udskudt', 'private.creation_import_udskudt', ARRAY['person_id','family_id'], 'blokér', '0', NULL),
    ('L1b-udskudt', 'private.creation_import_udskudt', ARRAY['person_id'], 'nulstil', '10', 'egen'),
    -- 16b: kopierne af rækker, en importfortrydelse slettede, hører til personen og slettes med den (rækken bevares for andre personer).
    ('L1b-fortrydelse', 'private.creation_import_fortrydelse_raekke', ARRAY['person_ids','raekke'], 'slet', '10', 'egen'),
    -- 16b (B55a, foreløbig): importens egen promotion (INSERT på en imports skriveliste) på en bevaret familie, hvor P's persona er en gældende
    -- part, men ikke principal; S39f viger, og promotionen slettes med P.
    ('L1b-prom-import-naer', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    -- 16b (B55b, foreløbig): importens egen promotion på en familie, der slettes (Fam_del); S39b viger, og promotionen slettes med familien.
    ('L1b-prom-import-fam', 'private.interpretation_promotion', ARRAY['target_type','target_id','interpretation_id'], 'slet', '2c', 'egen'),
    -- 16a (B48): slettetilladelsens pk er rækkenøglen på en række i en lukket evidensliste (uuid-nøgler, intet person-id); rækken
    -- findes kun inde i den transaktion, der sletter, og slettes igen i den.
    ('L1b-slettetilladelse', 'private.creation_import_slettetilladelse', ARRAY['pk'], 'ingen', NULL, NULL),
    -- §1f Historik (ingen append-only-trigger, derfor ingen grund; M2-4)
    ('S54',  'change_event', ARRAY['tabel','row_pk','foer','efter'], 'slet', '12', NULL),
    ('S57',  'change_event', ARRAY['row_pk','foer','efter'], 'bevar_andres', NULL, NULL),
    ('S52',  'change_set', ARRAY['subjekt_type','subjekt_id'], 'slet', '13', NULL),
    ('S53',  'change_set', ARRAY['summary'], 'slet', '13', NULL),
    ('S55',  'change_set', ARRAY['reverterer_id'], 'slet', '13', NULL),
    ('S52b', 'change_set', ARRAY['subjekt_id','summary'], 'bevar_andres', NULL, NULL),
    -- S56: indgående FK'er til change_set (oversigt; handlingen ligger i S23/S36 og i at sættet bevares).
    ('S56',  'private.narrative_publication_event', ARRAY['change_set_id'], 'ingen', NULL, NULL),
    ('S56',  'paastand_korrektion', ARRAY['change_set_id'], 'ingen', NULL, NULL),
    ('S56',  'private.reimport_case_batch', ARRAY['change_set_id'], 'ingen', NULL, NULL)
  ) v(sted, tabel, kolonner, handling, fase, grund)
$$;
CREATE OR REPLACE FUNCTION private.person_purge_historik(p_person_id bigint)
RETURNS TABLE(tabel text, pk jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_history$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1 UNION SELECT id FROM fam f WHERE NOT EXISTS (SELECT 1 FROM public.family WHERE id=f.id)),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  -- Fam_c: familier, hvis indhold slettes = Fam_del + Fam_ind (review 37 P1+P2, løsning A). Familie- og
  -- medlemsrækker følger stadig kun Fam_del.
  famc AS MATERIALIZED (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  -- Projektejeren 2026-11-20: en relation DIREKTE mellem et medie og en BEVARET familie i Fam_ind (Fam_ind \ Fam_del)
  -- er ikke familieindhold: koblingen og dens historik består, og mediet låses (NY-E), så redaktionen kan finde og
  -- genfrigive billedet. Kun medie↔familie; alt andet familieindhold slettes som i løsning A.
  rk AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
    OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
  f AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  ff AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
  fd AS MATERIALIZED (SELECT id FROM f UNION SELECT id FROM ff),
  r AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='person' AND subjekt_id=p_person_id) OR (objekt_type='person' AND objekt_id=p_person_id)
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
  rf AS MATERIALIZED (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM r) AND id NOT IN (SELECT id FROM rk) AND (
    (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
  rd AS MATERIALIZED (SELECT id FROM r UNION SELECT id FROM rf),
  a AS MATERIALIZED (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM fd))
    OR (target_type='relation' AND target_id IN (SELECT id FROM rd))),
  n AS MATERIALIZED (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  h AS MATERIALIZED (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
    OR (subjekt_type='person' AND subjekt_id=p_person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  s AS MATERIALIZED (SELECT id FROM public.story WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  ed AS MATERIALIZED (SELECT id FROM public.entity_description WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  media_ref AS MATERIALIZED (
    SELECT subjekt_id AS id FROM public.relation WHERE id IN (SELECT id FROM rd) AND subjekt_type='media'
    UNION SELECT objekt_id FROM public.relation WHERE id IN (SELECT id FROM rd) AND objekt_type='media'),
  md AS MATERIALIZED (SELECT id FROM media_ref m WHERE
    NOT EXISTS (SELECT 1 FROM public.relation t WHERE ((t.subjekt_type='media' AND t.subjekt_id=m.id)
      OR (t.objekt_type='media' AND t.objekt_id=m.id)) AND t.id NOT IN (SELECT id FROM rd))
    AND NOT EXISTS (SELECT 1 FROM public.fact t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.narrative t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.story t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.note t WHERE t.target_type='media' AND t.target_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.suggestion t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.entity_description t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    -- En mention fra en tekst, der selv slettes (P's/Fam_del's narrativ eller en note i nt), holder ikke mediet i live;
    -- ellers ville P's portræt overleve sletningen, blot fordi P's egen biografi linker til det.
    AND NOT EXISTS (SELECT 1 FROM public.text_mention t WHERE t.maal_type='media' AND t.maal_id=m.id
      AND NOT ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n))
        OR (t.kilde_type='note' AND t.kilde_id IN (SELECT nn.id FROM public.note nn WHERE (nn.target_type='person' AND nn.target_id=p_person_id)
          OR (nn.target_type='family' AND nn.target_id IN (SELECT id FROM famc))
          OR (nn.target_type='fact' AND nn.target_id IN (SELECT id FROM fd)) OR (nn.target_type='relation' AND nn.target_id IN (SELECT id FROM rd UNION SELECT id FROM rk))))))),
  pei_raw AS MATERIALIZED (
    SELECT source_id::text AS source_id,record_key FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT j->>'source_id',j->>'record_key' FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
      WHERE e.tabel='person_external_id' AND e.row_pk->>'person_id'=p_person_id::text),
  pei AS MATERIALIZED (SELECT DISTINCT k.import_key,q.record_key FROM pei_raw q JOIN public.source k ON k.id::text=q.source_id
    WHERE q.record_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.person_external_id t
      WHERE t.source_id::text=q.source_id AND t.record_key=q.record_key AND t.person_id<>p_person_id)),
  feed_rx AS (SELECT '^((portrait|citat|naevnt|dagensperson):'||p_person_id::text
    ||'|(jubilaeum|embede):'||p_person_id::text||':.*|slaegt:'||p_person_id::text||':[0-9]+|slaegt:[0-9]+:'
    ||p_person_id::text||'|paadennedag:'||p_person_id::text||':(født|død):[0-9]+)$' AS rx),
  -- Historiske mængder identificerer afhængige rækker. De gør IKKE alle events på en flyttet række til P's.
  -- Review 37 (Codex): også tidligere (fx fortrudte) fakta på Fam_c, kendt kun fra change_event, med evidenskæde.
  fv AS MATERIALIZED (SELECT id::text AS id FROM fd UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE e.tabel='fact' AND ((j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc)))),
  -- rk (bevaret medie↔familie-kobling) beholder sin historik. Nøglet på LEVENDE id: en tidligere slettet kobling til
  -- familien fjernes stadig.
  rv AS MATERIALIZED (SELECT id::text AS id FROM rd UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='relation' AND e.row_pk->>'id' NOT IN (SELECT id::text FROM rk) AND (
      (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'objekt_type'='person' AND j->>'objekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
      OR (j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM famc))
      OR (j->>'subjekt_type'='fact' AND j->>'subjekt_id' IN (SELECT id FROM fv))
      OR (j->>'objekt_type'='fact' AND j->>'objekt_id' IN (SELECT id FROM fv)))),
  av AS MATERIALIZED (SELECT id::text AS id FROM a UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='assertion' AND (
      (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
      OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv)))),
  sv AS MATERIALIZED (SELECT id::text AS id FROM s UNION SELECT e.row_pk->>'id' FROM public.change_event e
    CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
    WHERE e.tabel='story' AND ((j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
      OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc)))),
  -- Review 37 (Codex-fund A): version_pk_registry gemmer kun id+feed_status for haendelse, så ejerskabet af en tidligere
  -- (slettet/fortrudt) hændelse kan ikke læses af dens snapshot. Det kræver et ENTYDIGT bevis pr. hændelse; et sæts
  -- subjekt alene beviser intet, fordi begin_change_set genbruger et åbent sæt uden at skifte subjekt (Codex runde 4).
  --   Bevis 1 (feed-dom): sættet blev åbnet af red_set_haendelse_status for netop denne hændelse (summary slutter med
  --     »på hændelse <id>«), og sættets subjekt, som den skriver tager fra hændelsen, er P eller en familie i Fam_c.
  --   Bevis 2 (kaskadesletning): sættet sletter narrativer, og HVERT narrativ, det sletter, var P's/Fam_c's på
  --     sletningstidspunktet (DELETE-eventets foer); ingen skriver sletter hændelser direkte under et sæt.
  -- Blandede eller tvetydige sæt giver intet bevis: andres hændelses-events (kun id+feed_status) står, og sættet bevares
  -- som ethvert sæt med andres events (S52b/S57). En levende hændelse, der ikke slettes, røres aldrig. Gælder også P's
  -- egne person-hændelser.
  -- Modstridende bevis (Codex runde 5): har en tidligere hændelse OGSÅ en feed-dom under et andet subjekt end P/Fam_c,
  -- eller blev den kaskadeslettet (DELETE; runde 6: kun sletningen beviser tilhør til narrativet) i et sæt, der sletter
  -- et andet subjekts narrativ, er ejerskabet tvetydigt, og id'et udelades helt
  -- (events og pins står). Ingen skriver flytter i dag en hændelse eller et narrativ til et andet subjekt; reglen er
  -- fail-safe. Levende hændelser i H er P's nu og slettes med al deres historik som hidtil.
  hkonflikt AS MATERIALIZED (
    SELECT substring(cs.summary FROM ' på hændelse ([0-9]+)$') AS id FROM public.change_set cs
      WHERE cs.operation='red_set_haendelse_status' AND NOT coalesce((cs.subjekt_type='person' AND cs.subjekt_id=p_person_id)
        OR (cs.subjekt_type='family' AND cs.subjekt_id IN (SELECT id FROM famc)),false)
    UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
      WHERE ce.tabel='haendelse' AND ce.op='DELETE' AND EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id
        AND x.tabel='narrative' AND x.op='DELETE' AND NOT coalesce((x.foer->>'subjekt_type'='person' AND x.foer->>'subjekt_id'=p_person_id::text)
          OR (x.foer->>'subjekt_type'='family' AND x.foer->>'subjekt_id' IN (SELECT id::text FROM famc)),false))),
  hv AS MATERIALIZED (SELECT id::text AS id FROM h UNION (
    (SELECT ce.row_pk->>'id' FROM public.change_event ce JOIN public.change_set cs ON cs.id=ce.change_set_id
      WHERE ce.tabel='haendelse' AND cs.operation='red_set_haendelse_status'
        AND cs.summary LIKE '% på hændelse '||(ce.row_pk->>'id')
        AND ((cs.subjekt_type='person' AND cs.subjekt_id=p_person_id)
          OR (cs.subjekt_type='family' AND cs.subjekt_id IN (SELECT id FROM famc)))
    UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
      WHERE ce.tabel='haendelse' AND ce.op='DELETE'
        AND EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id AND x.tabel='narrative'
          AND x.op='DELETE')
        AND NOT EXISTS (SELECT 1 FROM public.change_event x WHERE x.change_set_id=ce.change_set_id AND x.tabel='narrative'
          AND x.op='DELETE' AND NOT coalesce((x.foer->>'subjekt_type'='person' AND x.foer->>'subjekt_id'=p_person_id::text)
            OR (x.foer->>'subjekt_type'='family' AND x.foer->>'subjekt_id' IN (SELECT id::text FROM famc)),false)))
    EXCEPT SELECT id::text FROM public.haendelse WHERE id NOT IN (SELECT id FROM h)
    EXCEPT SELECT id FROM hkonflikt WHERE id IS NOT NULL)),
  rel_images AS MATERIALIZED (
    SELECT e.row_pk->>'id' AS id,j FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j) WHERE e.tabel='relation' AND j IS NOT NULL),
  mv AS MATERIALIZED (SELECT id::text AS id FROM md UNION
    SELECT j->>'objekt_id' FROM rel_images t WHERE t.id IN (SELECT id FROM rv) AND j->>'objekt_type'='media'
      AND NOT EXISTS (SELECT 1 FROM public.media m WHERE m.id::text=t.j->>'objekt_id')
      AND NOT EXISTS (SELECT 1 FROM rel_images other
        WHERE ((other.j->>'objekt_type'='media' AND other.j->>'objekt_id'=t.j->>'objekt_id')
           OR (other.j->>'subjekt_type'='media' AND other.j->>'subjekt_id'=t.j->>'objekt_id'))
          AND NOT coalesce(
            (other.j->>'subjekt_type'='person' AND other.j->>'subjekt_id'=p_person_id::text)
            OR (other.j->>'objekt_type'='person' AND other.j->>'objekt_id'=p_person_id::text)
            OR (other.j->>'subjekt_type'='fact' AND other.j->>'subjekt_id' IN (SELECT id FROM fv))
            OR (other.j->>'objekt_type'='fact' AND other.j->>'objekt_id' IN (SELECT id FROM fv)),false))),
  e AS MATERIALIZED (
    SELECT ce.id,ce.change_set_id FROM public.change_event ce WHERE
      (ce.tabel='person' AND ce.row_pk->>'id'=p_person_id::text)
      OR (ce.tabel IN ('person_external_id','family_member','person_slaegt_membership','person_lineage_membership')
        AND ce.row_pk->>'person_id'=p_person_id::text)
      OR (ce.tabel='family_member' AND ce.row_pk->>'family_id' IN (SELECT id::text FROM fam_del))
      OR (ce.tabel='family' AND ce.row_pk->>'id' IN (SELECT id::text FROM fam_del))
      OR (ce.tabel='haendelse' AND ce.row_pk->>'id' IN (SELECT id FROM hv))
      OR (ce.tabel='media' AND ce.row_pk->>'id' IN (SELECT id FROM mv))
      OR (ce.tabel='fact' AND ce.row_pk->>'id' IN (SELECT id::text FROM fd))
      -- Steder fase 3: koblingen fra et af P's/Fam_c's fakta (levende eller tidligere, fv) til en navneform; nøglen er
      -- {fact_id}, så hvert koblingsevent følger sit faktum. Formens egne events (place_navneform) er steddata og står.
      OR (ce.tabel='fact_stedform' AND ce.row_pk->>'fact_id' IN (SELECT id FROM fv))
      OR (ce.tabel='relation' AND ce.row_pk->>'id' IN (SELECT id::text FROM rd))
      OR (ce.tabel='assertion' AND ce.row_pk->>'id' IN (SELECT id::text FROM a))
      OR (ce.tabel='narrative' AND ce.row_pk->>'id' IN (SELECT id::text FROM n))
      OR (ce.tabel='story' AND ce.row_pk->>'id' IN (SELECT id::text FROM s))
      OR (ce.tabel='entity_description' AND ce.row_pk->>'id' IN (SELECT id::text FROM ed))
      OR EXISTS (SELECT 1 FROM (VALUES(ce.foer),(ce.efter)) v(j) WHERE CASE ce.tabel
        WHEN 'profiles' THEN j->>'reventlow_person_id'=p_person_id::text
        WHEN 'fact' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'relation' THEN ce.row_pk->>'id' NOT IN (SELECT id::text FROM rk) AND (
          (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'objekt_type'='person' AND j->>'objekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
          OR (j->>'objekt_type'='family' AND j->>'objekt_id' IN (SELECT id::text FROM famc))
          OR (j->>'subjekt_type'='fact' AND j->>'subjekt_id' IN (SELECT id FROM fv))
          OR (j->>'objekt_type'='fact' AND j->>'objekt_id' IN (SELECT id FROM fv)))
        WHEN 'assertion' THEN (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
        WHEN 'conclusion' THEN (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
        WHEN 'citation' THEN j->>'assertion_id' IN (SELECT id FROM av)
        WHEN 'note' THEN (j->>'target_type'='person' AND j->>'target_id'=p_person_id::text)
          OR (j->>'target_type'='family' AND j->>'target_id' IN (SELECT id::text FROM famc))
          OR (j->>'target_type'='fact' AND j->>'target_id' IN (SELECT id FROM fv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id FROM rv))
          OR (j->>'target_type'='relation' AND j->>'target_id' IN (SELECT id::text FROM rk))
        WHEN 'narrative' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'story' THEN (j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text)
          OR (j->>'subjekt_type'='family' AND j->>'subjekt_id' IN (SELECT id::text FROM famc))
        WHEN 'story_kilde' THEN j->>'story_id' IN (SELECT id FROM sv)
        WHEN 'entity_description' THEN j->>'subjekt_type'='person' AND j->>'subjekt_id'=p_person_id::text
        WHEN 'feed_pin' THEN j->>'kort_noegle' ~ (SELECT rx FROM feed_rx)
          OR j->>'kort_noegle' IN (SELECT 'story:'||id FROM sv UNION SELECT 'arkiv:'||id FROM hv
            UNION SELECT 'paadennedag:h:'||id FROM hv UNION SELECT 'forbundet:'||id FROM fam_del)
        WHEN 'import_korrektion' THEN EXISTS (SELECT 1 FROM pei WHERE import_key=j->>'import_key' AND record_key=j->>'record_key')
        ELSE false END)),
  d0 AS MATERIALIZED (
    SELECT change_set_id AS id FROM e
    UNION SELECT id FROM public.change_set WHERE subjekt_type='person' AND subjekt_id=p_person_id AND reverterer_id IS NULL
    UNION SELECT change_set_id FROM private.narrative_publication_event WHERE narrative_id IN (SELECT id FROM n)
    UNION SELECT change_set_id FROM public.paastand_korrektion WHERE assertion_id::text IN (SELECT id FROM av)),
  c AS MATERIALIZED (SELECT cs.id FROM public.change_set cs JOIN d0 ON d0.id=cs.id
    WHERE NOT EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id=cs.id AND ce.id NOT IN (SELECT id FROM e))
      AND NOT EXISTS (SELECT 1 FROM private.narrative_publication_event t WHERE t.change_set_id=cs.id AND t.narrative_id NOT IN (SELECT id FROM n))
      AND NOT EXISTS (SELECT 1 FROM public.paastand_korrektion t WHERE t.change_set_id=cs.id AND t.assertion_id::text NOT IN (SELECT id FROM av))
      AND NOT EXISTS (SELECT 1 FROM private.reimport_case_batch t WHERE t.change_set_id=cs.id)),
  d(id) AS (SELECT id FROM c UNION SELECT cs.id FROM public.change_set cs JOIN d ON cs.reverterer_id=d.id)
SELECT 'change_event'::text,jsonb_build_object('id',id) FROM e
UNION ALL SELECT 'change_set',jsonb_build_object('id',id) FROM d
$purge_history$;
CREATE OR REPLACE FUNCTION private.person_purge_kontrol(p_person_id bigint,p_plan jsonb)
RETURNS TABLE(sted text,tabel text,pk jsonb,grund text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_control$
WITH plan AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(p_plan) q(tabel text,pk jsonb,handling text)),
  fam AS MATERIALIZED (SELECT family_id AS id FROM public.family_member WHERE person_id=p_person_id),
  fam_keep AS (SELECT id FROM fam WHERE id NOT IN
    (SELECT (pk->>'id')::bigint FROM plan WHERE tabel='family' AND handling='slet')),
  tokens AS (SELECT '(^|[^0-9])('||string_agg(id::text,'|' ORDER BY id)||')([^0-9]|$)' AS rx
    FROM (SELECT p_person_id AS id UNION SELECT id FROM fam) ids),
  navn AS MATERIALIZED (SELECT n.navn,substring(to_jsonb(n.navn)::text FROM 2 FOR length(to_jsonb(n.navn)::text)-2) AS json_navn
    -- Ceremoni 2: trimmet, så et navn af blanktegn ikke matcher enhver tekst med et mellemrum.
    FROM (SELECT nullif(btrim(visning_navn),'') AS navn FROM public.person WHERE id=p_person_id) n),
  -- Projektejeren 2026-11-20 (runde 4, E): bevarede medie↔familie-koblinger (rk) på Fam_ind-familier. Det låste billede
  -- og den bevarede evidens på koblingen kommer ALTID på listen (ikke kun ved navn/token, jf. Q8), så redaktøren ser dem
  -- før en genfrigivelse; evidensens tekst kan nævne personen uden token.
  -- Runde 6 (Codex): bevarede change_sets, som sletningen rører (subjekt P eller en Fam_c-familie, eller med events, der
  -- slettes nu), og hvis summary bærer P's indhold: en feed-nøgle med P's id (fx red_set_feed_pin 'embede:P:<titel>:<år>'),
  -- et [[person:P|…]]-token eller P's navn. De kommer på kontrollisten (Q8-mønstret); summary rettes ikke.
  famc AS MATERIALIZED (SELECT (pk->>'id')::bigint AS id FROM plan WHERE tabel='family' AND handling='slet'
    UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  cs_roert AS MATERIALIZED (
    SELECT id FROM public.change_set WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
      OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))
    UNION SELECT change_set_id FROM public.change_event
      WHERE id IN (SELECT (pk->>'id')::bigint FROM plan WHERE tabel='change_event' AND handling='slet')),
  -- Runde 7 (Codex): tekstmatch på det AKTUELLE navn overser et gammelt navn (fx to red_opret_person i samme sæt, P
  -- omdøbt senere). Operations-regel: et bevaret, rørt sæt fra en skriver, hvis summary kan bære personindhold (navn,
  -- titel, fritekst eller feed-/record-nøgle), kommer ALTID på listen; tekstmatchet er et ekstra net for øvrige
  -- operationer. Fortryd-sæt (»Fortrød: …«) af et sådant bevaret sæt følger med.
  cs_kontrol0 AS MATERIALIZED (
    SELECT cs.id FROM public.change_set cs CROSS JOIN navn
    WHERE cs.id IN (SELECT id FROM cs_roert)
      AND NOT EXISTS (SELECT 1 FROM plan d WHERE d.tabel='change_set' AND d.pk=jsonb_build_object('id',cs.id) AND d.handling='slet')
      AND (cs.operation IN ('red_opret_person','red_opret_estate','red_opret_kilde','red_opret_organisation','red_opret_media',
            'red_upload_media','red_ret_paastand','placement_membership_reversal','red_set_feed_pin','red_fjern_feed_pin',
            'red_ret_ocr_felt')
        OR cs.operation LIKE 'narrative\_record\_%'
        OR (cs.summary COLLATE "C") ~ ('(portrait|citat|naevnt|dagensperson|jubilaeum|embede|slaegt|paadennedag):([0-9]+:)?'
          ||p_person_id::text||'([^0-9]|$)')
        OR position((('[[person:'||p_person_id::text||'|') COLLATE "C") IN (cs.summary COLLATE "C"))>0
        OR (navn.navn IS NOT NULL AND position((navn.navn COLLATE "C") IN (cs.summary COLLATE "C"))>0))),
  cs_kontrol AS MATERIALIZED (
    SELECT id FROM cs_kontrol0
    UNION SELECT r.id FROM public.change_set r WHERE r.reverterer_id IN (SELECT id FROM cs_kontrol0)
      AND NOT EXISTS (SELECT 1 FROM plan d WHERE d.tabel='change_set' AND d.pk=jsonb_build_object('id',r.id) AND d.handling='slet')),
  rk AS MATERIALIZED (SELECT r.id,CASE WHEN r.subjekt_type='media' THEN r.subjekt_id ELSE r.objekt_id END AS media_id
    FROM public.relation r WHERE
      (r.subjekt_type='media' AND r.objekt_type='family' AND r.objekt_id IN (SELECT id FROM private.person_purge_familieindhold(p_person_id))
        AND r.objekt_id NOT IN (SELECT (pk->>'id')::bigint FROM plan WHERE tabel='family' AND handling='slet'))
      OR (r.objekt_type='media' AND r.subjekt_type='family' AND r.subjekt_id IN (SELECT id FROM private.person_purge_familieindhold(p_person_id))
        AND r.subjekt_id NOT IN (SELECT (pk->>'id')::bigint FROM plan WHERE tabel='family' AND handling='slet'))),
  tekster AS (
  SELECT 'S11c'::text AS sted,'private.source_persona_identity_event'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.source_persona_identity_event t WHERE true
  UNION ALL
  SELECT 'S34b'::text AS sted,'suggestion'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.payload::text,t.vaerdi::text,t.note::text,t.kilde_fritekst::text) AS tekst FROM public.suggestion t WHERE true
  UNION ALL
  SELECT 'S37b'::text AS sted,'media'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.titel::text,t.original_filnavn::text,t.kunstner::text) AS tekst FROM public.media t WHERE true
  UNION ALL
  SELECT 'S38b'::text AS sted,'narrative'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.tekst::text) AS tekst FROM public.narrative t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text AS sted,'note'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.indhold::text) AS tekst FROM public.note t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S58'::text AS sted,'note'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.indhold::text) AS tekst FROM public.note t WHERE (t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)) IS NOT TRUE
  UNION ALL
  SELECT 'S38b'::text AS sted,'assertion'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.vaerdi_tekst::text,t.date_raw::text) AS tekst FROM public.assertion t WHERE t.target_type='fact' AND t.target_id IN (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S38b'::text AS sted,'citation'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.citat_tekst::text) AS tekst FROM public.citation t WHERE t.assertion_id IN (SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S44b'::text AS sted,'private.reimport_case_authorization'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.authorized_elements::text) AS tekst FROM private.reimport_case_authorization t WHERE true
  UNION ALL
  SELECT 'S45b'::text AS sted,'private.identity_control_parent_event'::text AS tabel,jsonb_build_object('card_id',t.card_id,'seq',t.seq) AS pk,
    concat_ws(' ',t.note::text) AS tekst FROM private.identity_control_parent_event t WHERE true
  UNION ALL
  SELECT 'S49c'::text AS sted,'private.marriage_ordinal_correction'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.marriage_ordinal_correction t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.interpretation_promotion'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.interpretation_promotion t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.interpretation'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.value::text,t.decision_evidence::text) AS tekst FROM private.interpretation t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.source_persona_identity_candidate'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.basis::text) AS tekst FROM private.source_persona_identity_candidate t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.relation_reopen'::text AS tabel,jsonb_build_object('to_interpretation_id',t.to_interpretation_id) AS pk,
    concat_ws(' ',t.context::text,t.note::text) AS tekst FROM private.relation_reopen t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.text_revision_reconciliation'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.context::text) AS tekst FROM private.text_revision_reconciliation t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.relation_classification_event'::text AS tabel,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.relation_classification_event t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.legacy_placement_disposition'::text AS tabel,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.legacy_placement_disposition t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.source_record_placement_decision'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.source_record_placement_decision t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.source_persona_placement_decision'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.source_persona_placement_decision t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.identity_control_event'::text AS tabel,jsonb_build_object('control_run_id',t.control_run_id,'seq',t.seq) AS pk,
    concat_ws(' ',t.reason::text) AS tekst FROM private.identity_control_event t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.identity_control_exclusion'::text AS tabel,jsonb_build_object('control_run_id',t.control_run_id,'source_persona_id',t.source_persona_id) AS pk,
    concat_ws(' ',t.reason::text) AS tekst FROM private.identity_control_exclusion t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.source_record_anchor_event'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.source_record_anchor_event t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.source_record_revision_event'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.source_record_revision_event t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.source_observation_text'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.evidence::text) AS tekst FROM private.source_observation_text t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'private.entity_description_source'::text AS tabel,jsonb_build_object('description_id',t.description_id,'source_record_id',t.source_record_id) AS pk,
    concat_ws(' ',t.citation_note::text) AS tekst FROM private.entity_description_source t WHERE true
  UNION ALL
  -- Review 37 P3 (ceremoni 2): andre bevarede tekster, der kan nævne P i ren tekst. Søges som resten (navn og id-tal;
  -- projektejeren 25/11); id-tal i påstande er ofte årstal og står derfor som »kun_id«. Rækker, som S38b ovenfor
  -- allerede dækker (påstande og citater på bevarede familiers fakta), står ikke her igen.
  SELECT 'S58'::text AS sted,'story'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.titel::text,t.tekst::text) AS tekst FROM public.story t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'entity_description'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.tekst::text) AS tekst FROM public.entity_description t WHERE true
  UNION ALL
  SELECT 'S58'::text AS sted,'assertion'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.vaerdi_tekst::text) AS tekst FROM public.assertion t WHERE t.vaerdi_tekst IS NOT NULL
      AND (t.target_type='fact' AND t.target_id IN (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep))) IS NOT TRUE
      -- Evidens på bevarede medie↔familie-koblinger står allerede som NY-E (bevaret_evidens) nedenfor.
      AND (t.target_type='relation' AND t.target_id IN (SELECT id FROM rk)) IS NOT TRUE
  UNION ALL
  SELECT 'S58'::text AS sted,'citation'::text AS tabel,jsonb_build_object('id',t.id) AS pk,
    concat_ws(' ',t.citat_tekst::text) AS tekst FROM public.citation t WHERE t.citat_tekst IS NOT NULL
      -- IS NOT TRUE: et citat uden påstand (assertion_id NULL) skal også med.
      AND (t.assertion_id IN (SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fam_keep))) IS NOT TRUE
      AND (t.assertion_id IN (SELECT a.id FROM public.assertion a WHERE a.target_type='relation' AND a.target_id IN (SELECT id FROM rk))) IS NOT TRUE
  ),
  -- Review 37 P10 (ceremoni 2): ét fund pr. række. Et navnetræf er »fritekst«; et træf, der KUN er P's eller en families
  -- id som tal (ofte et årstal, sidetal eller en talværdi i kildedataenes JSON), er »kun_id«. Søgningen er lige så
  -- bred som før (projektejeren 25/11).
  traef AS (
    SELECT t.sted,t.tabel,t.pk,
      (navn.navn IS NOT NULL AND (position((navn.navn COLLATE "C") IN (t.tekst COLLATE "C"))>0
        OR position((navn.json_navn COLLATE "C") IN (t.tekst COLLATE "C"))>0)) AS navn_hit,
      (t.tekst COLLATE "C" ~ tokens.rx) AS id_hit, t.tekst
    FROM tekster t CROSS JOIN tokens CROSS JOIN navn
  )
-- Ceremoni 2b (projektejeren 25/11, efter måling i prod-kopien): P's EGET id som værdi for en nøgle med »person« i navnet
-- (fx identitetskandidaters "person_id": P), eller P i en liste under en person-/partner-nøgle (fx "person_ids": [..]),
-- er en ægte henvisning, ikke et årstal: grunden »id_henvisning« (vises åbent). Samme betydning som planens jrx; mønstret
-- starter med det faste ord, så regex-motoren ikke prøver hver position i lange JSON-tekster (en form med »"[a-z_]*« forrest
-- tog 44 s for den største profil i prod-kopien 25/11).
-- En families id eller et id under en anden nøgle forbliver »kun_id«. Kun på rækker, der allerede er træf.
SELECT t.sted,t.tabel,t.pk,CASE WHEN bool_or(t.navn_hit) THEN 'fritekst'
    WHEN bool_or(t.id_hit AND t.tekst COLLATE "C" ~ ('person[a-z_]*"\s*:\s*"?'||p_person_id::text||'"?\s*[],}]|(person|partner)[a-z_]*"\s*:\s*\[[^]]*\m'||p_person_id::text||'\M'))
      THEN 'id_henvisning'
    ELSE 'kun_id' END::text FROM traef t
WHERE (t.navn_hit OR t.id_hit)
  AND NOT EXISTS (SELECT 1 FROM plan d WHERE d.tabel=t.tabel AND d.pk=t.pk AND d.handling='slet')
GROUP BY t.sted,t.tabel,t.pk
UNION
SELECT 'NY-E'::text,'media'::text,jsonb_build_object('id',k.media_id),'laast_familiefoto'::text FROM rk k
  WHERE EXISTS (SELECT 1 FROM plan d WHERE d.tabel='media' AND d.pk=jsonb_build_object('id',k.media_id) AND d.handling='skjul')
UNION
SELECT 'NY-E'::text,'assertion'::text,jsonb_build_object('id',a.id),'bevaret_evidens'::text FROM public.assertion a
  WHERE a.target_type='relation' AND a.target_id IN (SELECT id FROM rk)
UNION
SELECT 'NY-E'::text,'citation'::text,jsonb_build_object('id',c.id),'bevaret_evidens'::text FROM public.citation c
  WHERE c.assertion_id IN (SELECT a.id FROM public.assertion a WHERE a.target_type='relation' AND a.target_id IN (SELECT id FROM rk))
UNION
SELECT CASE WHEN cs.subjekt_type='person' AND cs.subjekt_id=p_person_id THEN 'S52b' ELSE 'S57' END::text,'change_set'::text,
    jsonb_build_object('id',cs.id),'bevaret_summary'::text
  FROM cs_kontrol k JOIN public.change_set cs ON cs.id=k.id
$purge_control$;
CREATE OR REPLACE FUNCTION public.red_slet_person_helt(p_person_id bigint,p_preview_sha256 text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private SET jit = off AS $purge_execute$
DECLARE
  v_laas jsonb; v_nu jsonb; v_historik jsonb; v_plan jsonb; v_preview jsonb; v_delete jsonb;
  v_saet bigint[]; v_saet_nu bigint[]; v_medier bigint[]; v_medier_nu bigint[]; v_people bigint[]; v_deleted jsonb;
  v_source bigint; v_prof record; r record; v_persona uuid; v_sted text; v_handling text; v_art text; v_rest boolean;
  v_storage int; v_personas int:=0; v_pk_pred text; v_schema text; v_table text; v_bog jsonb; v_bogplan jsonb; v_bogsvar jsonb;
BEGIN
  PERFORM set_config('lock_timeout','5s',true);
  -- Review 37 P9: ingen statement_timeout her. PostgreSQL binder tidsgrænsen ved sætningens start, så en set_config
  -- inde i funktionen virker ikke på det kald, der allerede kører. Grænsen er kalderens rolle-statement_timeout
  -- (redaktøren 8 s via PostgREST); store profiler over 8 s står i backloggen (docs/decisions.md).
  -- Rollegate FØRST, også før kontraktlåsen og alle eksistens-/fremmed-sæt-læsninger.
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF btrim(coalesce(current_setting('app.change_set_id',true),''))<>'' THEN RAISE EXCEPTION 'PURGE_FREMMED_CHANGE_SET'; END IF;
  -- L0 (#883): kun for mærkede kilder, i importprogrammets orden: dets egen lås før kontrakten, skriverlåse og importrækker lige efter.
  v_bog:=private.bogtekst_laasemaengde(p_person_id,'{}','{}','[]');
  PERFORM private.bogtekst_laas_importer(v_bog,'ydre');
  -- L1: delt kontraktlås. Gaten ovenfor læser ingen slette-/identitetstilstand.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  -- Skriverlåsene her tages igen i L4 (samme transaktion, uden virkning). Den nødvendige lås er rækkelåsen på creation_import: sletningen
  -- lukker importens vindue til sidst, og taget dér ville den stå mod red_luk_import_vindue i omvendt orden (40P01).
  PERFORM private.bogtekst_laas_importer(v_bog,'import');
  -- L1a (B52b): fortryd/slet-låsen delt lige efter kontraktlåsen og før stedstrukturen, som begin_import_kerne tager dem (P1a, P1b), så
  -- sletningen serialiseres mod red_fortryd_change_set (eksklusiv) og importens overgange i samme orden.
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  -- L1b (steder fase 3): stedstrukturens lås efter fortryd/slet-låsen og før planen beregnes, så ingen flytning,
  -- sammenlægning eller fortrydelse ændrer P's koblinger (fact_stedform) mellem preview-hash og sletning.
  PERFORM private.steder_struktur_laas();
  -- L1c (#622 trin 3): genopbygningens lås før alle rækkelåse. Tages den sent, kan en rettelse, der holder den under sit
  -- commit og venter på en række her, give deadlock.
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-koordinat-genopbyg',0));
  -- B63: gaten efter låsene; en person, en fortrydelse har slettet, findes stadig gennem kopierne af sine rækker.
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  -- L2: rolle og fremmed sæt er allerede kontrolleret uden person-opslag før gaten.
  -- L3
  v_laas:=private.person_purge_laasemaengder(p_person_id);
  -- L4
  FOR v_prof IN SELECT * FROM jsonb_to_recordset(v_laas->'profiles') p(source_id bigint,profile_id text)
    ORDER BY source_id,profile_id COLLATE "C" LOOP
    PERFORM private.lock_reimport_writer(v_prof.source_id,v_prof.profile_id);
  END LOOP;
  -- L5
  FOR v_source IN SELECT value::bigint FROM jsonb_array_elements_text(v_laas->'sources') ORDER BY value::bigint LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('daa-identity-candidates:'||v_source::text,0));
  END LOOP;
  -- L5b: source_record FOR UPDATE før personas og change_set.
  PERFORM 1 FROM private.source_record WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'records'))
    ORDER BY id FOR UPDATE;
  -- L6
  PERFORM 1 FROM private.source_persona WHERE id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM private.source_persona_identity WHERE source_persona_id IN (SELECT value::uuid FROM jsonb_array_elements_text(v_laas->'personas'))
    ORDER BY source_persona_id FOR UPDATE;
  -- L6b: R31, ALLE helt slettede sæt, også publiceringssæt. Samme orden som K5.
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet
    FROM private.person_purge_historik(p_person_id) h WHERE h.tabel='change_set';
  PERFORM 1 FROM public.change_set WHERE id=ANY(v_saet) ORDER BY id FOR UPDATE;
  -- L7
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  PERFORM private.guard_identity_mutation_snapshot();
  -- L8: må IKKE styrkes (D-1).
  LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE;
  -- L9
  PERFORM 1 FROM public.source s JOIN public.person_external_id pei ON pei.source_id=s.id
    WHERE pei.person_id=p_person_id ORDER BY s.id,pei.source_id FOR UPDATE OF s,pei;
  -- L10
  SELECT array_agg(DISTINCT id ORDER BY id) INTO v_people FROM (
    SELECT p_person_id id WHERE EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id)
    UNION SELECT CASE WHEN subjekt_id=p_person_id THEN objekt_id ELSE subjekt_id END
    FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
      AND (subjekt_id=p_person_id OR objekt_id=p_person_id)) q;
  -- En anden sletning kan være committet mens vi ventede.
  IF NOT private.person_purge_findes(p_person_id) THEN RAISE EXCEPTION 'PURGE_FINDES_IKKE'; END IF;
  IF v_people IS NOT NULL THEN PERFORM private.lock_identity_people(v_people); END IF;
  -- L11
  PERFORM private.lock_family_rows(ARRAY[p_person_id]);
  -- L11b: planens md-mængde + de medier, der låses (NY-E); media FOR UPDATE i id-orden efter personer og familier.
  -- Historik påvirker hverken md eller NY-E; den autoritative plan med låst historik beregnes i L12.
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier
    FROM private.person_purge_plan_fra_historik(p_person_id,'[]'::jsonb) p WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  PERFORM 1 FROM public.media WHERE id=ANY(v_medier) ORDER BY id FOR UPDATE;
  -- L11c (#883): rækkerne, hvor bogens tekst dækkes, så de er de samme fra kontrolsummen til dækningen.
  IF EXISTS (SELECT 1 FROM private.bogtekst_sletbar) THEN
    v_bogplan:=private.bogtekst_laast_plan(ARRAY(SELECT value::uuid FROM jsonb_array_elements_text(v_bog->'personaer')),'{}','[]');
    IF v_bogplan IS NULL THEN RAISE EXCEPTION 'PURGE_LOCKSET_DRIFT'; END IF;
  END IF;
  -- L12: genberegn alle mængder; tag ALDRIG en ny, sent opdaget lås.
  v_nu:=private.person_purge_laasemaengder(p_person_id);
  SELECT coalesce(jsonb_agg(to_jsonb(h)),'[]'::jsonb) INTO v_historik FROM private.person_purge_historik(p_person_id) h;
  SELECT coalesce(array_agg((h.pk->>'id')::bigint ORDER BY (h.pk->>'id')::bigint),'{}') INTO v_saet_nu
    FROM jsonb_to_recordset(v_historik) h(tabel text,pk jsonb) WHERE h.tabel='change_set';
  SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.tabel COLLATE "C",p.pk::text COLLATE "C"),'[]'::jsonb)
    INTO v_plan FROM private.person_purge_plan_fra_historik(p_person_id,v_historik) p;
  SELECT coalesce(array_agg((p.pk->>'id')::bigint ORDER BY (p.pk->>'id')::bigint),'{}') INTO v_medier_nu
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling IN ('slet','skjul');
  IF NOT v_nu <@ v_laas OR NOT v_saet_nu <@ v_saet OR NOT v_medier_nu <@ v_medier OR NOT private.bogtekst_laasemaengde(p_person_id,'{}','{}','[]') <@ v_bog THEN
    RAISE EXCEPTION 'PURGE_LOCKSET_DRIFT';
  END IF;
  -- L13: låst historik og autoritativ plan fra L12 genbruges til preview/manifest/DML.
  v_preview:=private.person_purge_preview_fra_plan(p_person_id,v_plan,v_bogplan);
  IF v_preview->>'sha256' IS DISTINCT FROM p_preview_sha256 THEN RAISE EXCEPTION 'PURGE_PREVIEW_AENDRET'; END IF;
  IF jsonb_array_length(v_preview->'blokeringer')>0 THEN
    RAISE EXCEPTION 'PURGE_BLOKERET: %',v_preview->'blokeringer'->0->>'art';
  END IF;

  -- Fase 1: bevis for ALLE slet-/nulstil-/loesn-rækker. State-pk er Task 6's præcise kontrakt.
  INSERT INTO private.person_purge_manifest(xid,backend_pid,person_id,tabel,pk,grund,forrige_version)
  SELECT pg_current_xact_id(),pg_backend_pid(),p_person_id,p.tabel,
    CASE WHEN p.tabel='private.source_persona_identity' THEN jsonb_build_object('source_persona_id',p.pk->'source_persona_id') ELSE p.pk END,
    coalesce(p.grund,'historik'),(p.ekstra->>'forrige_version')::int
    FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,grund text,ekstra jsonb)
    WHERE p.handling IN ('slet','nulstil','loesn');
  SELECT coalesce(jsonb_object_agg(tabel,pks),'{}'::jsonb) INTO v_delete FROM (
    SELECT tabel,jsonb_agg(pk) pks FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
    WHERE handling='slet' GROUP BY tabel) q;
  -- Fase 2a-2l: afledte kvitteringer før promotions, events før state, mål stadig levende.
  DELETE FROM private.text_revision_reconciliation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.text_revision_reconciliation') p);
  DELETE FROM private.relation_reopen t WHERE t.to_interpretation_id IN (SELECT (p->>'to_interpretation_id')::uuid FROM jsonb_array_elements(v_delete->'private.relation_reopen') p);
  DELETE FROM private.interpretation_promotion t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.interpretation_promotion') p);
  DELETE FROM private.identity_control_parent_event t WHERE (t.card_id,t.seq) IN (SELECT (p->>'card_id')::uuid,(p->>'seq')::integer FROM jsonb_array_elements(v_delete->'private.identity_control_parent_event') p);
  DELETE FROM private.identity_control_parent_card t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.identity_control_parent_card') p);
  DELETE FROM private.reimport_name_completion_result t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.reimport_name_completion_result') p);
  DELETE FROM private.reimport_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_event') p);
  DELETE FROM private.reimport_case_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'private.reimport_case_event') p);
  DELETE FROM private.legacy_placement_disposition t WHERE (t.person_id,t.source_id,t.version) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint,(p->>'version')::integer FROM jsonb_array_elements(v_delete->'private.legacy_placement_disposition') p);
  DELETE FROM private.source_persona_identity_candidate t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_candidate') p);
  DELETE FROM private.source_persona_identity_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity_event') p);
  DELETE FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT (p->>'source_persona_id')::uuid FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p);
  -- Fase 2m / Q7: version n+1, ingen genbrug af gamle event-id’er.
  FOR v_persona IN SELECT (p->>'source_persona_id')::uuid
    FROM jsonb_array_elements(v_delete->'private.source_persona_identity') p ORDER BY 1 LOOP
    PERFORM private.decide_source_persona_identity(v_persona,NULL,0,'rejected','{"reason":"not_a_person"}'::jsonb,'person_purge');
    v_personas:=v_personas+1;
  END LOOP;
  -- Fase 3a-3d: bryd publiceringens FK-cirkel før event-/binding-sletning.
  UPDATE private.narrative_legacy_publication t SET latest_event_id=NULL WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_publication_event t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_publication_event') p);
  DELETE FROM private.narrative_legacy_publication t WHERE t.legacy_publication_ref IN (SELECT (p->>'legacy_publication_ref')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_legacy_publication') p);
  DELETE FROM private.narrative_record_publication t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'private.narrative_record_publication') p);
  -- Fase 4: børn eksplicit før forældre; alle id’er kommer fra det manifesterede sæt.
  DELETE FROM public.feed_pin t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'feed_pin') p);
  DELETE FROM public.bookmark t WHERE t.id IN (SELECT (p->>'id')::uuid FROM jsonb_array_elements(v_delete->'bookmark') p);
  DELETE FROM public.suggestion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'suggestion') p);
  DELETE FROM private.entity_description_source t WHERE (t.description_id,t.source_record_id) IN (SELECT (p->>'description_id')::bigint,(p->>'source_record_id')::uuid FROM jsonb_array_elements(v_delete->'private.entity_description_source') p);
  DELETE FROM public.entity_description t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'entity_description') p);
  DELETE FROM public.story_kilde t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story_kilde') p);
  DELETE FROM public.story t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'story') p);
  -- Fase 5: alle slettede hændelser før andre hændelsers løsnede ankre.
  DELETE FROM public.haendelse t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'haendelse') p);
  UPDATE public.haendelse t SET
    fact_id=CASE WHEN (p.ekstra->>'fact_id')::boolean THEN NULL ELSE t.fact_id END,
    relation_id=CASE WHEN (p.ekstra->>'relation_id')::boolean THEN NULL ELSE t.relation_id END
  FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text,ekstra jsonb)
  WHERE p.tabel='haendelse' AND p.handling='loesn' AND t.id=(p.pk->>'id')::bigint;
  -- S31: FK SET NULL løser story-ankrene i fase 5-8; ingen andre kolonner ændres.
  -- Fase 6: korrektionsjournalen før assertion (FK); citation → conclusion → assertion.
  DELETE FROM public.paastand_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'paastand_korrektion') p);
  DELETE FROM public.citation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'citation') p);
  DELETE FROM public.conclusion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'conclusion') p);
  DELETE FROM public.assertion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'assertion') p);
  DELETE FROM public.import_korrektion t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'import_korrektion') p);
  DELETE FROM public.note t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'note') p);
  -- Fase 7-8: tekst-mentions fjernes af tekstens egne triggere; relation før fact.
  DELETE FROM public.narrative t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'narrative') p);
  DELETE FROM public.relation t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'relation') p);
  -- Steder fase 3 (NY-F): koblingerne eksplicit før faktummet (ikke kun ved ON DELETE CASCADE); formen står.
  DELETE FROM public.fact_stedform t WHERE t.fact_id IN (SELECT (p->>'fact_id')::bigint FROM jsonb_array_elements(v_delete->'fact_stedform') p);
  DELETE FROM public.fact t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'fact') p);
  -- Fase 9: indholdsadresserede stier uden person-id, før medier/varianter slettes.
  INSERT INTO private.person_purge_udbakke(bucket,sti)
  SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL
    ON CONFLICT(bucket,sti) DO NOTHING;
  -- Antal unikke stier i denne sletning, også hvis en sti allerede ventede i udbakken.
  SELECT count(*) INTO v_storage FROM (SELECT DISTINCT p.ekstra->>'bucket',p.ekstra->>'storage_path'
    FROM jsonb_to_recordset(v_plan) p(tabel text,handling text,ekstra jsonb)
    WHERE p.handling='slet' AND p.tabel IN ('media','media_variant') AND p.ekstra->>'storage_path' IS NOT NULL) paths;
  DELETE FROM public.media_variant t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media_variant') p);
  DELETE FROM public.media t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'media') p);
  -- NY-E (review 37 P1+P2): bevarede medier, en ikke-offentlig P var afbildet på, mister frigivelsen; en redaktør må
  -- frigive dem igen. Låst i L11b. Intet sæt er åbent, så log_change skriver intet: intet spor af P i historikken.
  UPDATE public.media t SET maa_publiceres=false
    WHERE t.maa_publiceres AND t.id IN (SELECT (p.pk->>'id')::bigint
      FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text) WHERE p.tabel='media' AND p.handling='skjul');
  -- Fase 10: external-id/conclusion-regen før karantænen. Profiler beholder brugerkontoen (R15).
  UPDATE public.profiles t SET reventlow_person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='profiles' AND p.handling='nulstil');
  -- 16b (B54, B55): dispositionens og køpostens person_id nulstilles (rækkerne bevares som audit); kopierne af importfortrydelsens
  -- slettede rækker for personen slettes.
  UPDATE private.creation_import_disposition t SET person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='private.creation_import_disposition' AND p.handling='nulstil');
  UPDATE private.creation_import_udskudt t SET person_id=NULL
    WHERE t.id IN (SELECT (p.pk->>'id')::uuid FROM jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      WHERE p.tabel='private.creation_import_udskudt' AND p.handling='nulstil');
  DELETE FROM private.creation_import_fortrydelse_raekke t WHERE (t.fortrydelse_id,t.tabel,t.pk) IN (SELECT (p->>'fortrydelse_id')::uuid,(p->>'tabel')::text,(p->'pk') FROM jsonb_array_elements(v_delete->'private.creation_import_fortrydelse_raekke') p);
  DELETE FROM public.person_external_id t WHERE (t.person_id,t.source_id) IN (SELECT (p->>'person_id')::bigint,(p->>'source_id')::bigint FROM jsonb_array_elements(v_delete->'person_external_id') p);
  DELETE FROM public.family_member t WHERE (t.family_id,t.person_id,t.rolle) IN (SELECT (p->>'family_id')::bigint,(p->>'person_id')::bigint,(p->>'rolle')::text FROM jsonb_array_elements(v_delete->'family_member') p);
  DELETE FROM public.family t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'family') p);
  DELETE FROM public.person_slaegt_membership t WHERE (t.person_id,t.slaegt_id) IN (SELECT (p->>'person_id')::bigint,(p->>'slaegt_id')::bigint FROM jsonb_array_elements(v_delete->'person_slaegt_membership') p);
  DELETE FROM public.person_lineage_membership t WHERE (t.person_id,t.lineage_id) IN (SELECT (p->>'person_id')::bigint,(p->>'lineage_id')::bigint FROM jsonb_array_elements(v_delete->'person_lineage_membership') p);
  DELETE FROM public.slaegtsnavn_karantaene t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'slaegtsnavn_karantaene') p);
  -- De gemte koordinater er uden for planen og dens hash: en genopbygning efter forhåndsvisningen må ikke spærre for sletningen.
  DELETE FROM private.person_kilde_koordinat t WHERE t.person_id=p_person_id;
  -- Fase 11-13: person og dernæst historik. Ét DELETE af sæt håndterer self-FK ved statement-slut.
  DELETE FROM private.person_create_receipt t WHERE t.person_id IN (SELECT (p->>'person_id')::bigint FROM jsonb_array_elements(v_delete->'private.person_create_receipt') p);
  DELETE FROM public.person t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'person') p);
  DELETE FROM public.change_event t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_event') p);
  DELETE FROM public.change_set t WHERE t.id IN (SELECT (p->>'id')::bigint FROM jsonb_array_elements(v_delete->'change_set') p);

  -- #883: bogens tekst om personen dækkes i de rækker, der er tilbage.
  IF v_bogplan IS NOT NULL THEN v_bogsvar:=private.bogtekst_udfoer(v_bogplan); END IF;

  -- Forløb 7a: ingen slettet række tilbage. Indekseret PK-join; S10 sammenligner også det GAMLE mål,
  -- fordi den nye, afviste state-række bevidst har samme persona-PK. Manifestet er stadig til stede.
  FOR r IN SELECT DISTINCT p.tabel FROM jsonb_to_recordset(v_plan) p(tabel text,handling text) WHERE p.handling='slet' LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    SELECT string_agg(format('t.%1$I=k.%1$I',a.attname),' AND ' ORDER BY u.ord) INTO v_pk_pred
      FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=u.attnum
      WHERE c.conrelid=to_regclass(format('%I.%I',v_schema,v_table)) AND c.contype='p';
    IF v_pk_pred IS NULL THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM jsonb_array_elements($1->$2) d
      CROSS JOIN LATERAL jsonb_populate_record(NULL::%I.%I,d) k
      JOIN %I.%I t ON %s WHERE to_jsonb(t) @> d)',v_schema,v_table,v_schema,v_table,v_pk_pred)
      INTO v_rest USING v_delete,r.tabel;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.tabel; END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.media m JOIN jsonb_to_recordset(v_plan) p(tabel text,pk jsonb,handling text)
      ON p.tabel='media' AND p.handling='skjul' AND p.pk=jsonb_build_object('id',m.id) WHERE m.maa_publiceres) THEN
    RAISE EXCEPTION 'PURGE_REST: NY-E';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('typ',tabel,'id',(pk->>'id')::bigint)),'[]'::jsonb) INTO v_deleted
    FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid()
      AND tabel IN ('person','family','fact','relation','media');
  -- Forløb 7b: INVENTARETS polymorfe kolonnepar, ikke blot P. Også en sen række på et slettet fact/relation/family/media.
  -- Tilladte historiske/id-rester er navngivet: S11c, S23b, S41b, S43b, S45b, S46, S48,
  -- S49c, S50, NY-C, S57 ligger i evidence/arrays/tekst eller bogens lag, ikke i levende polymorfe ender.
  -- S32c og S39c peger på BEVAREDE familier. S52b er den eneste eksplicitte undtagelse nedenfor:
  -- bevarede change_set må stadig have subjekt_type=person, subjekt_id=P (kun historisk id).
  FOR r IN
    WITH cols AS MATERIALIZED (SELECT DISTINCT i.tabel,c FROM private.person_purge_inventar() i CROSS JOIN LATERAL unnest(i.kolonner) c)
    SELECT DISTINCT ON (i.tabel,c.c) i.sted,i.tabel,c.c AS type_col,regexp_replace(c.c,'_type$','_id') AS id_col
      FROM private.person_purge_inventar() i JOIN cols c ON c.tabel=i.tabel
      WHERE c.c ~ '_type$' AND EXISTS (SELECT 1 FROM cols k WHERE k.tabel=c.tabel AND k.c=regexp_replace(c.c,'_type$','_id'))
      ORDER BY i.tabel,c.c,i.sted COLLATE "C"
  LOOP
    v_schema:=CASE WHEN r.tabel LIKE 'private.%' THEN 'private' ELSE 'public' END;
    v_table:=CASE WHEN r.tabel LIKE 'private.%' THEN substring(r.tabel FROM 9) ELSE r.tabel END;
    EXECUTE format('SELECT EXISTS(SELECT 1 FROM %I.%I t JOIN jsonb_to_recordset($1) d(typ text,id bigint)
      ON lower(t.%I)=d.typ AND t.%I=d.id %s)',v_schema,v_table,r.type_col,r.id_col,
      CASE WHEN r.tabel='change_set' THEN 'WHERE NOT (d.typ=''person'' AND d.id=$2)' ELSE '' END)
      INTO v_rest USING v_deleted,p_person_id;
    IF v_rest THEN RAISE EXCEPTION 'PURGE_REST: %',r.sted; END IF;
  END LOOP;
  -- Den krævede EFTER-kontrol er en ny beregning; hash/manifest ovenfor genbrugte kun FØR-beregningen.
  -- plan-wrapperen materialiserer historik én gang, så begge tjek dækkes uden et separat historikkald.
  -- Restvindue: tekstskrivere låser ikke linkmål; et link kan stadig committe efter EFTER-kontrollen.
  SELECT p.sted,p.handling,CASE WHEN p.sted IN ('S20','NY-A') THEN 'anden_paastand'
      WHEN p.sted IN ('S39b','S39f','S49d') THEN 'anden_promotion' ELSE 'link_i_tekst' END
    INTO v_sted,v_handling,v_art
    FROM private.person_purge_plan(p_person_id) p WHERE p.handling IN ('slet','blokér')
    ORDER BY (p.handling='blokér') DESC,p.sted COLLATE "C" LIMIT 1;
  IF FOUND THEN
    IF v_handling='blokér' THEN RAISE EXCEPTION 'PURGE_BLOKERET: %',v_art; END IF;
    RAISE EXCEPTION 'PURGE_REST: %',v_sted;
  END IF;
  DELETE FROM private.person_purge_manifest WHERE xid=pg_current_xact_id() AND backend_pid=pg_backend_pid();
  RETURN jsonb_build_object('slettet',p_person_id,'storage_antal',v_storage,'personas_afvist',v_personas)||CASE WHEN v_bogsvar IS NULL THEN '{}' ELSE jsonb_build_object('bogtekst',v_bogsvar) END;
END
$purge_execute$;
CREATE OR REPLACE FUNCTION private.bogtekst_faste_ord()
RETURNS TABLE(noegle text, ord text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_faste_ord$
  SELECT 'predicate',p.predicate FROM private.interpretation_predicate p
  UNION ALL
  SELECT CASE w.scheme WHEN 'clause_classification' THEN 'classification' ELSE 'disposition' END,w.code FROM private.vocab w
   WHERE w.scheme IN ('clause_classification','clause_disposition_machine','clause_disposition_human')
  UNION ALL
  SELECT v.noegle,o.ord FROM (VALUES
    ('rule', ARRAY['familie-accept-v1','boerneklausul-v1','relationspersona-accept-v1','pakke-accept-v1','relationspersona-navn-v1',
      'import-klynge-v1','koen-v1','identity-per-actor-v1','tillaeg-accept-v1','tillaeg-kendt-person-v1']),
    ('reason', ARRAY['new_person_needed','publication_binding_disputed','unknown']),
    ('basis', ARRAY['web_detail','human_sheet','family_corroboration','source_text_revision']),
    ('action', ARRAY['same','different','unresolved','new_person_needed']),
    ('duplicate_binding', ARRAY['rank','family']),
    ('status', ARRAY['proposed','accepted','rejected','unresolved','superseded','draft','published','withdrawn']),
    ('decision_status', ARRAY['proposed','accepted','rejected','unresolved','superseded']),
    ('interpretation_kind', ARRAY['property','relation','event','mention']),
    ('evidence_role', ARRAY['supporting','context','contradicting']),
    ('party_role', ARRAY['principal','spouse','child','parent']),
    ('placement_role', ARRAY['principal_member','co_principal','mentioned_spouse','child_reference']),
    ('target_type', ARRAY['person','family','fact','assertion','relation','narrative','haendelse','lineage','source','coat_of_arms',
      'historical_event']),
    ('operation', ARRAY['reimport','reversal','cutover','name_completion','person_create','source_evidence','clause_evidence','clause_revision',
      'source_text_revision','interpretation_proposal','relation_persona','relation_person_create','relation_disposition','tillaeg'])
  ) v(noegle, ordliste)
  CROSS JOIN LATERAL unnest(v.ordliste) o(ord)
$bogtekst_faste_ord$;
CREATE OR REPLACE FUNCTION private.bogtekst_kontrol(p_person_id bigint, p_personaer uuid[], p_plan jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_kontrol$
DECLARE v_kilder bigint[]; v_navne jsonb; v_for text[]; v_sam text[]; v_sla text[]; v_aar text[]; v_ord text[]; v_par text[]; v_parled text[]; v_andre uuid[]; v_naer uuid[]; v_loes uuid[]; v_afvist uuid[]; v_personer bigint[]; v_naerposter uuid[]; v_om uuid[]; v_fort uuid[]; v_egne uuid[]; v_fam bigint[]; v_fast text[]; v_linjer jsonb; v_log jsonb; v_liste jsonb; v_kort uuid[]; v_kortposter uuid[]; v_andres uuid[]; v_spor uuid[]; v_sporposter uuid[]; v_hele uuid[]; v_bygger uuid[];
BEGIN
  SELECT coalesce(array_agg(source_id),'{}') INTO v_kilder FROM private.bogtekst_sletbar;
  v_navne:=private.bogtekst_soegenavne(p_person_id,p_personaer);
  v_for:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'fornavne')); v_sam:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'sammensatte'));
  v_sla:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'slaegtsnavne')); v_aar:=ARRAY(SELECT jsonb_array_elements_text(v_navne->'foedselsaar')); v_ord:=v_for||v_sam||v_sla;
  -- »Z. Malurthøj«: parrene til bogtekst_find og det, teksten i den fælles form mindst må have, før det er værd at lede.
  v_par:=ARRAY(SELECT f||' '||s FROM unnest(v_for) f CROSS JOIN unnest(v_sla) s); v_parled:=ARRAY(SELECT DISTINCT left(f,n)||s FROM unnest(v_for) f CROSS JOIN unnest(v_sla) s CROSS JOIN generate_series(1,2) n);
  SELECT coalesce(jsonb_agg(DISTINCT jsonb_build_array(x.source_id,o.ord)),'[]') INTO v_liste FROM (SELECT s.source_id,g.navn FROM public.lineage_scheme s JOIN public.slaegt g ON g.id=s.slaegt_id WHERE s.source_id=ANY(v_kilder)
      UNION SELECT l.source_id,l.slaegtsnavn FROM public.lineage l WHERE l.source_id=ANY(v_kilder) UNION SELECT l.source_id,g.navn FROM public.lineage l JOIN public.slaegt g ON g.id=l.slaegt_id WHERE l.source_id=ANY(v_kilder)) x CROSS JOIN LATERAL private.bogtekst_navneord(ARRAY[x.navn]) o;
  -- De nærmeste: fra kilden, og når personen har en profil, fra familierne.
  SELECT coalesce(array_agg(id) FILTER (WHERE art='anden'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='naer'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='loes'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='afvist'),'{}'),coalesce(array_agg(id) FILTER (WHERE art='om'),'{}'),coalesce(array_agg(id) FILTER (WHERE art IN ('om','bevis')),'{}'),coalesce(array_agg(id) FILTER (WHERE art='egen'),'{}') INTO v_andre,v_naer,v_loes,v_afvist,v_om,v_fort,v_egne FROM private.bogtekst_omfang(p_personaer,'{}');
  -- Personaer, et tillægs kort knytter til personen, men som siden er afgjort anderledes: teksten dækkes ikke, men hver post, de er nævnt i, vises altid.
  v_kort:=ARRAY(SELECT b.id FROM private.bogtekst_personaer(p_person_id) b WHERE b.art='anden' AND b.id<>ALL(p_personaer) ORDER BY 1); v_naer:=v_naer||v_kort;
  v_kortposter:=ARRAY(SELECT DISTINCT a.source_record_id FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id AND b.observation_kind NOT LIKE 'header%'
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.persona_id=ANY(v_kort));
  -- Personaer, der har været koblet til personen ad en anden vej: de vises altid, til deres tekst er dækket, og kan vælges som en ubundet.
  v_spor:=ARRAY(SELECT b.id FROM private.bogtekst_personaer(p_person_id) b WHERE b.art='spor' AND b.id<>ALL(p_personaer));
  v_sporposter:=ARRAY(SELECT DISTINCT a.source_record_id FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%'
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.mention_role='primary' AND x.persona_id=ANY(v_spor));
  -- Personens egne poster og dem, planen dækker helt: deres stykker i andres poster ses efter.
  v_hele:=v_egne||ARRAY(SELECT DISTINCT a.source_record_id FROM jsonb_to_recordset(p_plan) c(tabel text,pk jsonb,kolonne text) JOIN private.source_observation b ON b.id=CASE WHEN c.tabel='private.source_observation' THEN (c.pk->>'id')::uuid END
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE c.kolonne='column_label' AND a.source_record_id<>ALL(v_egne));
  -- Fortolkninger om en anden, der bygger på en klausul, som rører sådan et stykke: hendes stilling kan være læst som hans. Klausulen begynder tit før
  -- stykket (»Gift med …«) eller går videre efter det, og fortolkningen kan også bygge på andre klausuler; et eneste fælles tegn er nok.
  -- Kan pladserne ikke sammenlignes, er alt det, der bygger på posten, med: stykket er ikke fundet (en rettet post, og også når noget af stykket er dækket i
  -- den), klausulen er målt i en anden udgave af posten, eller posten er en anden læsning af siden, hvor stykket ikke er fundet.
  v_bygger:=ARRAY(WITH s AS MATERIALIZED (SELECT * FROM private.bogtekst_stykker(v_hele)),
      sted AS (SELECT s.helpost,s.fra,s.til FROM s UNION SELECT b.id,NULL,NULL FROM (SELECT DISTINCT post FROM s) q CROSS JOIN LATERAL private.bogtekst_postens_forekomster(q.post) f(id)
        JOIN private.source_observation b ON b.occurrence_id=f.id AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%' WHERE b.id NOT IN (SELECT helpost FROM s))
    SELECT DISTINCT i.id FROM sted s CROSS JOIN LATERAL private.helpost_text_current(s.helpost) n JOIN private.source_observation k ON (k.id=s.helpost OR k.parent_observation_id=s.helpost)
         AND (k.parent_text_id IS DISTINCT FROM n.text_id OR (k.post_char_from<s.til AND k.post_char_to>s.fra) IS NOT FALSE)
      JOIN private.interpretation_observation x ON x.observation_id=k.id JOIN private.interpretation_current i ON i.id=x.interpretation_id
     WHERE i.status<>'rejected' AND i.interpretation_key<>ALL(v_fort));
  -- Personaer uden en godkendt identitet, som et tillægs kort binder til en anden: de er ikke ubundne og kan ikke vælges her.
  v_andres:=private.tillaeg_andres_personaer(p_person_id,ARRAY(SELECT id FROM private.source_persona WHERE source_id=ANY(v_kilder) AND id<>ALL(p_personaer)));
  SELECT coalesce(array_agg(DISTINCT x.id),'{}') INTO v_personer FROM (
    SELECT canonical_person_id AS id FROM private.source_persona_identity WHERE source_persona_id=ANY(v_naer) AND decision_status='accepted'
    UNION SELECT b.person_id FROM public.family_member a JOIN public.family_member b ON b.family_id=a.family_id WHERE a.person_id=p_person_id) x WHERE x.id IS DISTINCT FROM p_person_id AND x.id IS NOT NULL;
  SELECT v_naer||coalesce(array_agg(source_persona_id),'{}') INTO v_naer FROM private.source_persona_identity WHERE canonical_person_id=ANY(v_personer) AND decision_status='accepted';
  SELECT v_andre||coalesce(array_agg(DISTINCT a.source_record_id),'{}') INTO v_naerposter FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id AND b.observation_kind NOT LIKE 'header%'
    JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.mention_role='primary' AND x.persona_id=ANY(v_naer||p_personaer);
  -- Det offentlige, der er bundet til personen på id, vises altid, til det er dækket: en påstand eller en relation, en fortolkning om personen er
  -- udgivet til, og en beskrivelse, der er skrevet efter personens egen post. Planen lader det stå, når en umærket bog også er kilden, og
  -- navnet står der ikke altid. Det, personsletningen selv sletter, er ikke med.
  v_fam:=ARRAY(SELECT id FROM private.person_purge_fam_del(p_person_id) UNION SELECT id FROM private.person_purge_familieindhold(p_person_id));
  v_fast:=ARRAY(WITH maal AS (SELECT p.target_type,p.target_id FROM private.interpretation i JOIN private.interpretation_promotion p ON p.interpretation_id=i.id AND p.target_type IN ('assertion','relation') WHERE i.interpretation_key=ANY(v_om) OR i.id=ANY(v_bygger)),
      om AS (SELECT * FROM maal UNION SELECT a.target_type,a.target_id FROM maal m JOIN public.assertion a ON m.target_type='assertion' AND a.id=m.target_id AND a.target_type='relation')
    SELECT o.target_type||'|'||o.target_id FROM om o LEFT JOIN public.assertion a ON o.target_type='assertion' AND a.id=o.target_id LEFT JOIN public.fact f ON a.target_type='fact' AND f.id=a.target_id
        LEFT JOIN public.relation r ON r.id=CASE WHEN o.target_type='relation' THEN o.target_id WHEN a.target_type='relation' THEN a.target_id END
      WHERE NOT EXISTS (SELECT 1 FROM (VALUES (f.subjekt_type,f.subjekt_id),(r.subjekt_type,r.subjekt_id),(r.objekt_type,r.objekt_id)) x(t,id) WHERE x.t='person' AND x.id=p_person_id OR x.t='family' AND x.id=ANY(v_fam))
    UNION SELECT 'entity_description|'||e.description_id FROM private.entity_description_source e WHERE e.source_record_id=ANY(v_egne));

  WITH celle AS MATERIALIZED (SELECT p.tabel,p.pk,jsonb_agg(to_jsonb(p)) AS celler FROM jsonb_to_recordset(p_plan) p(tabel text,pk jsonb,kolonne text,regel text,fra int,til int) GROUP BY 1,2),
  beroert AS MATERIALIZED (SELECT DISTINCT b.occurrence_id FROM celle c JOIN private.source_observation b ON b.id=(c.pk->>'id')::uuid WHERE c.tabel='private.source_observation' AND b.observation_kind NOT LIKE 'header%'),
  -- Hver posts gældende tekst. egen: hele posten dækkes. En forekomst uden godkendt kobling er sin egen gruppe uden post.
  forekomst AS (SELECT q.id AS post,q.source_id,f.id,q.id AS gruppe FROM private.source_record q CROSS JOIN LATERAL private.bogtekst_postens_forekomster(q.id) f(id) WHERE q.source_id=ANY(v_kilder)
    UNION ALL SELECT NULL,g.source_id,o.id,o.id FROM private.source_rendition g JOIN private.source_record_occurrence o ON o.rendition_id=g.id WHERE g.source_id=ANY(v_kilder)
      AND NOT EXISTS (SELECT 1 FROM private.source_record_anchor_event a WHERE a.occurrence_id=o.id AND a.decision_status='accepted')),
  post AS MATERIALIZED (
    SELECT q.post AS id,q.source_id,q.gruppe,b.page_from AS side,b.id AS helpost,b.occurrence_id,n.text_id,n.verbatim_text AS nu,x.tabel,x.pk,c.celler,b.occurrence_id IN (SELECT occurrence_id FROM beroert) AS beroert,
           EXISTS (SELECT 1 FROM jsonb_to_recordset(c.celler) y(kolonne text,regel text,fra int,til int) WHERE y.kolonne='verbatim_text' AND (y.regel='hel' OR y.fra=0 AND y.til=char_length(n.verbatim_text))) AS egen,coalesce(q.post=ANY(v_naerposter),false) AS naer
      FROM forekomst q JOIN private.source_observation b ON b.occurrence_id=q.id AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%' CROSS JOIN LATERAL private.helpost_text_current(b.id) n
      CROSS JOIN LATERAL (SELECT CASE WHEN n.text_id IS NULL THEN 'private.source_observation' ELSE 'private.source_observation_text' END AS tabel,jsonb_build_object('id',coalesce(n.text_id,b.id)) AS pk) x
      LEFT JOIN celle c ON c.tabel=x.tabel AND c.pk=x.pk),
  -- Forekomster, hvis tekst ikke er præcis postens eller overskriftens. Overskrifterne på deres plads har deres egen linje og er dækket med
  -- sort, så pladserne passer.
  skaev AS MATERIALIZED (
    SELECT o.id,g.source_id,o.page_from AS side,o.char_from,o.verbatim_text AS raa,private.bogtekst_daekket_raekke(NULL,jsonb_build_object('v',o.verbatim_text),
          (SELECT jsonb_agg(jsonb_build_object('kolonne','v','regel','stykke','fra',y.char_from-o.char_from,'til',y.char_from-o.char_from+char_length(y.verbatim_text))) FROM private.source_observation y
            WHERE y.occurrence_id=o.id AND y.observation_kind LIKE 'header%' AND substr(o.verbatim_text,y.char_from-o.char_from+1,char_length(y.verbatim_text))=y.verbatim_text))->>'v' AS tekst
      FROM private.source_rendition g JOIN private.source_record_occurrence o ON o.rendition_id=g.id WHERE g.source_id=ANY(v_kilder)
       AND NOT coalesce((SELECT bool_and(b.verbatim_text=o.verbatim_text) FROM private.source_observation b WHERE b.occurrence_id=o.id AND b.parent_observation_id IS NULL),false)),
  -- Postens ældre udgaver og dens forekomst, når den ikke er præcis posten. Dækker planen noget i posten, vises forekomsten altid, til et sted er
  -- valgt eller dækket.
  resten AS MATERIALIZED (
    SELECT p.*,x.aeldre,x.tabel AS xtabel,x.pk AS xpk,x.tekst,p.beroert AND NOT x.aeldre AND strpos(x.raa,'█')=0 AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel=x.tabel AND c.pk=jsonb_build_object('id',x.pk) AND c.celler @> '[{"kolonne":"verbatim_text"}]') AS altid FROM post p CROSS JOIN LATERAL (
      SELECT true AS aeldre,'private.source_observation' AS tabel,p.helpost AS pk,b.verbatim_text AS tekst,NULL AS raa FROM private.source_observation b WHERE b.id=p.helpost AND p.text_id IS NOT NULL
      UNION ALL SELECT true,'private.source_observation_text',t.id,t.verbatim_text,NULL FROM private.source_observation_text t WHERE t.observation_id=p.helpost AND t.id IS DISTINCT FROM p.text_id
      UNION ALL SELECT false,'private.source_record_occurrence',s.id,s.tekst,s.raa FROM skaev s WHERE s.id=p.occurrence_id) x WHERE x.tekst ~ '[[:alpha:]]'),
  -- Stykker af personens egne poster i andres, som planen ikke dækker af sig selv, fordi de ikke passer præcist (private.bogtekst_stykker). Er stedet
  -- ikke kendt (posten er rettet), kan der stå mere om personen, end navnet eller en klausul viser: linjen er der, til hele posten er dækket.
  stykker AS MATERIALIZED (SELECT * FROM private.bogtekst_stykker(v_hele)),
  stykke AS MATERIALIZED (SELECT s.helpost,s.fra,s.til FROM stykker s JOIN post p ON p.helpost=s.helpost AND NOT p.egen WHERE CASE WHEN s.fra IS NULL THEN p.nu ~ '[[:alpha:]]'
      ELSE substr(p.nu,s.fra+1,s.til-s.fra) ~ '[[:alpha:]]' AND NOT EXISTS (SELECT 1 FROM jsonb_to_recordset(p.celler) y(kolonne text,fra int,til int) WHERE y.kolonne='verbatim_text' AND y.fra<=s.fra AND y.til>=s.til) END),
  -- Den samme post i en anden læsning af siden, hvor stykket ikke er fundet: pladserne gælder kun i én læsning, så de er ikke sammenlignet.
  anden_laesning AS MATERIALIZED (SELECT DISTINCT p.helpost FROM stykker s JOIN post p ON p.id=s.post AND NOT p.egen WHERE p.helpost NOT IN (SELECT helpost FROM stykker) AND p.nu ~ '[[:alpha:]]'),
  -- Klausuler, der kun er bevis for en ugyldig forbindelse, og som ikke er dækket. Pladsen gælder kun i den udgave, klausulen er målt i.
  loesklausul AS MATERIALIZED (SELECT coalesce(k.parent_observation_id,k.id) AS helpost,k.parent_text_id,CASE WHEN g.id IS NOT NULL THEN k.post_char_from END AS fra,k.post_char_to AS til FROM private.source_observation k LEFT JOIN private.clause_observation_current g ON g.id=k.id
      WHERE k.id=ANY(v_loes) AND k.verbatim_text !~ '^█*$' AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',k.id))),
  -- En omtale af personen lagt direkte på posten og ikke inde i en klausul, planen dækker.
  loes AS (SELECT DISTINCT p.id FROM post p JOIN private.source_mention m ON m.observation_id=p.helpost JOIN private.source_persona_mention x ON x.mention_id=m.id WHERE p.beroert AND p.text_id IS NULL AND x.persona_id=ANY(p_personaer)
      AND NOT EXISTS (SELECT 1 FROM private.source_observation k JOIN private.clause_observation_current g ON g.id=k.id JOIN celle c ON c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',k.id) WHERE k.parent_observation_id=p.helpost
        AND k.post_char_from<=m.char_from AND k.post_char_to>=m.char_to AND c.celler @> '[{"kolonne":"verbatim_text","regel":"hel"}]')),
  -- Kildepersonas, der ikke er koblet til nogen, og dem, der gennem et tillægs kort hører til en anden profil. post: den post, personaen er om (primær), ellers en, den er nævnt i.
  loes_persona AS MATERIALIZED (SELECT s.id,s.source_id,CASE WHEN s.id=ANY(v_andres) THEN 'anden_profil' WHEN s.id=ANY(v_spor) THEN 'tidligere_koblet' ELSE 'ubundet_person' END AS grund FROM private.source_persona s WHERE s.source_id=ANY(v_kilder) AND s.id<>ALL(p_personaer) AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id=s.id AND i.decision_status='accepted')),
  -- Listens eget slægtsnavn står overalt i den og siger intet, undtagen efter et bogstav.
  soegeord AS MATERIALIZED (SELECT s.source_id,x.ord||v_par AS ord,x.ord||v_parled AS led FROM unnest(0||v_kilder) s(source_id) CROSS JOIN LATERAL (SELECT ARRAY(SELECT o FROM unnest(v_ord) o WHERE NOT (o=ANY(v_sla) AND v_liste @> jsonb_build_array(jsonb_build_array(s.source_id,o)))) AS ord) x),
  -- Kun dem med et af ordene i navnet, og de tidligere koblede, kan komme på listen. De findes først: efter en fortrudt import kan der være mange tusind.
  personanavn AS MATERIALIZED (SELECT n.persona_id,string_agg(n.navn,E'\n' ORDER BY n.navn COLLATE "C") AS tekst,array_agg(n.navn) AS navne FROM private.bogtekst_personanavne(ARRAY(SELECT id FROM loes_persona)) n GROUP BY 1),
  loes_valgt AS MATERIALIZED (SELECT s.*,n.tekst,n.persona_id IS NOT NULL AS har_navn,(SELECT array_agg(o.ord) FROM unnest(n.navne) x(navn) LEFT JOIN LATERAL (SELECT ord FROM private.bogtekst_navneord(ARRAY[x.navn]) WHERE foerste) o ON true) AS foerste
      FROM loes_persona s LEFT JOIN personanavn n ON n.persona_id=s.id JOIN soegeord g ON g.source_id=s.source_id WHERE s.grund='tidligere_koblet' OR EXISTS (SELECT 1 FROM private.bogtekst_normal(n.tekst) x CROSS JOIN unnest(g.led) o WHERE strpos(x,o)>0)),
  -- Den post, hver af dem står i: helst den, hun er hovedperson i. Regnes for alle på én gang.
  personaomtale AS MATERIALIZED (SELECT x.persona_id,coalesce(b.parent_observation_id,b.id) AS helpost,x.mention_role='primary' AND b.parent_observation_id IS NULL AS primaer FROM loes_valgt s JOIN private.source_persona_mention x ON x.persona_id=s.id JOIN private.source_mention m ON m.id=x.mention_id JOIN private.source_observation b ON b.id=m.observation_id),
  personapost AS MATERIALIZED (SELECT DISTINCT ON (o.persona_id) o.persona_id,p.id,p.side,p.gruppe,o.primaer FROM personaomtale o JOIN post p ON p.helpost=o.helpost ORDER BY o.persona_id,o.primaer DESC,p.id),
  beroertperson AS MATERIALIZED (SELECT DISTINCT q.source_id,i.canonical_person_id AS person_id FROM post q JOIN private.source_observation k ON q.helpost IN (k.id,k.parent_observation_id) JOIN private.source_mention m ON m.observation_id=k.id
      JOIN private.source_persona_mention x ON x.mention_id=m.id AND x.mention_role='primary' JOIN private.source_persona_identity i ON i.source_persona_id=x.persona_id AND i.decision_status='accepted' WHERE q.beroert),
  bio AS MATERIALIZED (
    SELECT n.id,coalesce(p.source_id,n.source_id) AS source_id,n.side,n.tekst,p.id AS post,b.id IS NOT NULL AS bundet,p.id IS NOT NULL AND n.tekst=p.nu AND p.source_id IS NOT DISTINCT FROM n.source_id AS lig,c.celler,n.subjekt_type='person' AND n.subjekt_id=ANY(v_personer) OR coalesce(p.naer,false) AS naer,
           -- Posten er berørt, men biografien er en anden udgave eller har fået en anden kilde, eller den er slet ikke bundet til posten.
           c.celler IS NULL AND (coalesce(p.beroert AND (n.tekst<>p.nu OR p.source_id IS DISTINCT FROM n.source_id),false) OR b.id IS NULL AND n.source_id IS NOT NULL AND n.subjekt_type='person' AND (n.source_id,n.subjekt_id) IN (SELECT source_id,person_id FROM beroertperson)) AS altid
      FROM public.narrative n LEFT JOIN private.narrative_record_publication b ON b.narrative_id=n.id LEFT JOIN post p ON p.id=b.source_record_id LEFT JOIN celle c ON c.tabel='public.narrative' AND c.pk=jsonb_build_object('id',n.id)
     WHERE (n.source_id=ANY(v_kilder) OR p.beroert OR n.source_id IS NULL AND n.subjekt_type='person' AND n.subjekt_id=ANY(v_personer)) AND NOT (n.subjekt_type='person' AND n.subjekt_id IS NOT DISTINCT FROM p_person_id)),
  -- Biografiernes tidligere udgaver i ændringsloggen, dem, planen ikke dækker: én linje pr. biografi.
  bioudgave AS MATERIALIZED (SELECT b.id,b.source_id,b.naer,b.altid OR b.celler IS NOT NULL AS altid,count(DISTINCT e.id) AS antal,string_agg(DISTINCT x.t,E'\n\n') AS tekst
      FROM (SELECT DISTINCT ON (id) * FROM bio ORDER BY id) b JOIN private.bogtekst_log(ARRAY(SELECT 'narrative|'||id FROM bio)) e ON e.tabel='narrative' AND coalesce(e.efter,e.foer)->>'id'=b.id::text CROSS JOIN LATERAL (VALUES ('foer',e.foer->>'tekst'),('efter',e.efter->>'tekst')) x(rod,t)
     WHERE x.t<>b.tekst AND x.t !~ '^█*$' AND NOT EXISTS (SELECT 1 FROM celle c CROSS JOIN LATERAL jsonb_array_elements(c.celler) y WHERE c.tabel='public.change_event' AND c.pk=jsonb_build_object('id',e.id) AND y->>'kolonne'=x.rod||'#{tekst}') GROUP BY 1,2,3,4),
  hoved AS MATERIALIZED (SELECT b.id,b.page_from AS side,g.source_id,b.verbatim_text AS tekst,c.celler IS NOT NULL AS daekket FROM private.source_rendition g JOIN private.source_record_occurrence o ON o.rendition_id=g.id JOIN private.source_observation b ON b.occurrence_id=o.id
      LEFT JOIN celle c ON c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',b.id) WHERE g.source_id=ANY(v_kilder) AND b.observation_kind LIKE 'header%'),
  etiket AS (
    SELECT q.source_id,'private.source_record_placement' AS tabel,to_jsonb(p) AS raekke,e.kolonne,e.tekst,q.id=ANY(v_naerposter) AS naer FROM private.source_record q JOIN private.source_record_placement p ON p.source_record_id=q.id
        CROSS JOIN LATERAL (SELECT * FROM (VALUES ('generation_label_raw',p.generation_label_raw),('kuld_label',p.kuld_label)) x(kolonne,tekst)
          UNION ALL SELECT 'section_path#'||ARRAY[(x.nr-1)::text]::text,x.tekst FROM unnest(p.section_path) WITH ORDINALITY x(tekst,nr)) e WHERE q.source_id=ANY(v_kilder)
    UNION ALL SELECT k.source_id,'private.person_kilde_koordinat',to_jsonb(k),'kuld_label',k.kuld_label,k.person_id=ANY(v_personer) FROM private.person_kilde_koordinat k WHERE k.source_id=ANY(v_kilder) AND k.person_id IS DISTINCT FROM p_person_id
    UNION ALL SELECT x.source_id,'public.person_external_id',to_jsonb(x),e.kolonne,e.tekst,x.person_id=ANY(v_personer) FROM public.person_external_id x CROSS JOIN LATERAL (VALUES ('linje',x.linje),('kuld',x.kuld)) e(kolonne,tekst) WHERE x.source_id=ANY(v_kilder) AND x.person_id IS DISTINCT FROM p_person_id
    UNION ALL SELECT l.source_id,'public.lineage',to_jsonb(l),e.kolonne,e.tekst,false FROM public.lineage l CROSS JOIN LATERAL (VALUES ('navn',l.navn),('canonical_label',l.canonical_label)) e(kolonne,tekst) WHERE l.source_id=ANY(v_kilder)
    UNION ALL SELECT s.source_id,'public.lineage_scheme',to_jsonb(s),'label',s.label,false FROM public.lineage_scheme s WHERE s.source_id=ANY(v_kilder)
    UNION ALL SELECT s.source_id,'public.lineage_scheme_entry',to_jsonb(n),'label',n.label,false FROM public.lineage_scheme s JOIN public.lineage_scheme_entry n ON n.scheme_id=s.id WHERE s.source_id=ANY(v_kilder)),
  -- Påstande med henvisning til en mærket kilde, de nærmestes påstande uden kilde og dem, der altid vises.
  paastand AS MATERIALIZED (SELECT a.*,c.source_id,f.subjekt_type='person' AND f.subjekt_id=ANY(v_personer) AS naer,'assertion|'||a.id=ANY(v_fast) AS altid FROM public.assertion a LEFT JOIN LATERAL (SELECT min(c.source_id) FILTER (WHERE c.source_id=ANY(v_kilder)) AS source_id,count(c.source_id) AS n FROM public.citation c WHERE c.assertion_id=a.id) c ON true
      LEFT JOIN public.fact f ON a.target_type='fact' AND f.id=a.target_id
     WHERE (c.source_id IS NOT NULL OR 'assertion|'||a.id=ANY(v_fast) OR c.n=0 AND f.subjekt_type='person' AND f.subjekt_id=ANY(v_personer)) AND NOT coalesce(f.subjekt_type='person' AND f.subjekt_id=p_person_id,false)),
  offentlig(source_id,grund,tabel,raekke,kolonne,vaerdi,naer,altid) AS (
    SELECT NULL::bigint,'fri_tekst','public.note',to_jsonb(n),'indhold',to_jsonb(n.indhold),true,false FROM public.note n WHERE n.target_type='person' AND n.target_id=ANY(v_personer)
    UNION ALL SELECT NULL,'fri_tekst','public.story',to_jsonb(s),k,to_jsonb(s)->k,true,false FROM public.story s CROSS JOIN unnest(ARRAY['titel','tekst','date_raw']) k WHERE s.subjekt_type='person' AND s.subjekt_id=ANY(v_personer)
    UNION ALL SELECT NULL,'fri_tekst','public.suggestion',to_jsonb(s),k,to_jsonb(s)->k,true,false FROM public.suggestion s CROSS JOIN unnest(ARRAY['vaerdi','note','kilde_fritekst','payload']) k WHERE s.subjekt_type='person' AND s.subjekt_id=ANY(v_personer)
    UNION ALL SELECT NULL,'anden_oplysning','public.change_set',to_jsonb(c),'summary',to_jsonb(c.summary),coalesce(c.subjekt_type='person' AND c.subjekt_id=ANY(v_personer),false),false FROM public.change_set c WHERE NOT coalesce(c.subjekt_type='person' AND c.subjekt_id=p_person_id,false)
    UNION ALL SELECT p.source_id,'anden_oplysning','public.assertion',to_jsonb(p),k,to_jsonb(p)->k,coalesce(p.naer,false),p.altid FROM paastand p CROSS JOIN unnest(ARRAY['vaerdi_tekst','date_raw']) k
    UNION ALL SELECT c.source_id,'anden_oplysning','public.citation',to_jsonb(c),'citat_tekst',to_jsonb(c.citat_tekst),coalesce(p.naer,false),p.altid FROM public.citation c JOIN paastand p ON p.id=c.assertion_id WHERE c.source_id=ANY(v_kilder) OR c.source_id IS NULL
    UNION ALL SELECT p.source_id,'anden_oplysning','public.paastand_korrektion',to_jsonb(k),x,to_jsonb(k)->x,coalesce(p.naer,false),p.altid FROM public.paastand_korrektion k JOIN paastand p ON p.id=k.assertion_id CROSS JOIN unnest(ARRAY['foer','efter']) x
    UNION ALL SELECT s.id,'anden_oplysning','public.import_korrektion',to_jsonb(k),x,to_jsonb(k)->x,false,false FROM public.source s JOIN public.import_korrektion k ON k.import_key=s.import_key CROSS JOIN unnest(ARRAY['importeret','korrigeret']) x WHERE s.id=ANY(v_kilder)
    UNION ALL SELECT p.source_id,'anden_oplysning','public.relation',to_jsonb(r),x,to_jsonb(r)->x,'person' IN (r.subjekt_type,r.objekt_type) AND (r.subjekt_id=ANY(v_personer) OR r.objekt_id=ANY(v_personer)),r.altid FROM (SELECT r.*,'relation|'||r.id=ANY(v_fast) AS altid FROM public.relation r) r LEFT JOIN (SELECT target_id,min(source_id) AS source_id FROM paastand WHERE target_type='relation' GROUP BY 1) p ON p.target_id=r.id CROSS JOIN unnest(ARRAY['periode_raw','kvalifikator']) x WHERE r.altid OR p.target_id IS NOT NULL
    UNION ALL SELECT p.source_id,'anden_oplysning','public.coat_of_arms',to_jsonb(r),x,to_jsonb(r)->x,false,false FROM paastand p JOIN public.coat_of_arms r ON p.target_type='coat_of_arms' AND r.id=p.target_id CROSS JOIN unnest(ARRAY['note','blasonering']) x
    UNION ALL SELECT q.source_id,'anden_oplysning','public.entity_description',to_jsonb(d),'tekst',to_jsonb(d.tekst),false,'entity_description|'||d.id=ANY(v_fast) FROM private.entity_description_source e JOIN private.source_record q ON q.id=e.source_record_id AND q.source_id=ANY(v_kilder) JOIN public.entity_description d ON d.id=e.description_id),
  note AS (SELECT n.*,private.bogtekst_kilde(n.tabel,n.raekke) AS source_id,CASE WHEN n.tabel='private.interpretation' THEN (SELECT min(a.source_record_id::text)::uuid FROM private.interpretation_observation x JOIN private.source_observation b ON b.id=x.observation_id
             JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' WHERE x.interpretation_id=(n.raekke->>'id')::uuid) ELSE coalesce((n.raekke->>'source_record_id')::uuid,(SELECT p.source_record_id FROM private.source_record_placement p WHERE n.tabel='private.source_record_placement_decision' AND p.id=(n.raekke->>'placement_id')::uuid)) END AS post
      FROM private.bogtekst_noter(v_kilder,v_parled||ARRAY(SELECT o FROM unnest(v_ord) o WHERE EXISTS (SELECT 1 FROM unnest(v_kilder) s WHERE NOT (o=ANY(v_sla) AND v_liste @> jsonb_build_array(jsonb_build_array(s,o)))))) n WHERE NOT (n.tabel='private.creation_import_fortrydelse_raekke' AND n.raekke->'person_ids'=jsonb_build_array(p_person_id))),
  -- Værdien af en fortolkning, der bygger på stykket, når den får sin egen linje. Dens grundlag er ikke bogens tekst; det søges som de andre noter.
  bygger AS MATERIALIZED (SELECT i.id,i.source_id,i.value FROM private.interpretation i WHERE i.id=ANY(v_bygger) AND strpos(i.value::text,'█')=0 AND private.bogtekst_daek_json(i.value,false)<>i.value
      AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='private.interpretation' AND c.pk=jsonb_build_object('id',i.id))),
  kand(nr,grund,source_id,side,post,persona,foerste,tabel,pk,raekke,kolonne,vaerdi,naer,altid,kopi) AS MATERIALIZED (
    SELECT row_number() OVER (),q.* FROM (
    SELECT CASE WHEN p.beroert AND p.celler IS NULL OR p.helpost IN (SELECT helpost FROM loesklausul) OR p.id=ANY(v_kortposter) THEN 'rettet_uden_binding' WHEN p.helpost IN (SELECT helpost FROM stykke) THEN 'stykke_i_andens_post' WHEN p.helpost IN (SELECT helpost FROM anden_laesning) THEN 'anden_laesning' WHEN p.id IN (SELECT id FROM loes) THEN 'omtale_uden_klausul' WHEN p.naer THEN 'navn_staar_stadig' ELSE 'ligner_ikke_bundet' END AS grund,
           p.source_id,p.side::text,p.id AS post,NULL::uuid AS persona,NULL::text[] AS foerste,p.tabel,p.pk,jsonb_build_object('gruppe',p.gruppe,'rang',1) AS raekke,'verbatim_text' AS kolonne,to_jsonb(p.nu) AS vaerdi,p.naer,
           p.beroert AND p.celler IS NULL OR p.helpost IN (SELECT helpost FROM loesklausul) OR coalesce(p.id IN (SELECT id FROM loes),false) OR coalesce(p.id=ANY(v_kortposter),false) OR p.helpost IN (SELECT helpost FROM stykke) OR p.helpost IN (SELECT helpost FROM anden_laesning) OR coalesce(p.id=ANY(v_sporposter),false) AS altid,false AS kopi
      FROM post p WHERE NOT p.egen AND p.nu !~ '^█*$'
    UNION ALL SELECT CASE WHEN r.aeldre THEN 'aeldre_udgave' WHEN r.naer THEN 'navn_staar_stadig' ELSE 'ligner_ikke_bundet' END,r.source_id,r.side::text,r.id,NULL,NULL,r.xtabel,jsonb_build_object('id',r.xpk),jsonb_build_object('gruppe',r.gruppe,'rang',CASE WHEN r.aeldre THEN 3 ELSE 2 END),
           'verbatim_text',to_jsonb(r.tekst),r.naer,r.altid,false FROM resten r
    UNION ALL SELECT 'ligner_ikke_bundet',s.source_id,s.side::text,NULL,NULL,NULL,'private.source_record_occurrence',jsonb_build_object('id',s.id),NULL,'verbatim_text',to_jsonb(s.tekst),false,false,false FROM skaev s WHERE s.id NOT IN (SELECT occurrence_id FROM post)
    UNION ALL SELECT 'aeldre_udgave',b.source_id,NULL,NULL,NULL,NULL,'public.change_event',jsonb_build_object('tabel','narrative','id',b.id),jsonb_build_object('antal',b.antal),'tekst',to_jsonb(b.tekst),b.naer,b.altid,false FROM bioudgave b
    -- En afvist forbindelse dækkes ikke, men vises, til redaktøren har valgt den.
    UNION ALL SELECT 'anden_oplysning',i.source_id,NULL,NULL,NULL,NULL,'private.interpretation',jsonb_build_object('id',i.id),NULL,'value',i.value,false,true,false FROM private.interpretation i
      WHERE i.id=ANY(v_afvist) AND strpos(i.value::text,'█')=0 AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='private.interpretation' AND c.pk=jsonb_build_object('id',i.id))
    UNION ALL SELECT 'bygger_paa_stykket',i.source_id,NULL,NULL,NULL,NULL,'private.interpretation',jsonb_build_object('id',i.id),NULL,'value',i.value,false,true,false FROM bygger i
    -- En tidligere koblet vises også uden et navn, til intet af det, hun er nævnt i, eller af det, der er læst om hende, står uden dækning.
    UNION ALL SELECT s.grund,s.source_id,o.side::text,o.id,s.id,s.foerste,NULL,NULL,CASE WHEN o.primaer THEN jsonb_build_object('gruppe',o.gruppe,'rang',0) END,CASE WHEN o.primaer THEN 'primaer' END,to_jsonb(coalesce(s.tekst,'-')),false,s.grund='tidligere_koblet',false FROM loes_valgt s
      LEFT JOIN personapost o ON o.persona_id=s.id
      WHERE CASE WHEN s.grund='tidligere_koblet' THEN EXISTS (SELECT 1 FROM private.source_persona_mention x JOIN private.source_mention m ON m.id=x.mention_id WHERE x.persona_id=s.id AND m.verbatim_text ~ '[[:alpha:]]')
        OR EXISTS (SELECT 1 FROM private.interpretation_current i WHERE i.source_persona_id=s.id AND strpos(i.value::text,'█')=0) ELSE s.har_navn END
    UNION ALL SELECT CASE WHEN b.bundet THEN 'biografi_aendret' ELSE 'biografi_uden_binding' END,b.source_id,b.side,b.post,NULL,NULL,'public.narrative',jsonb_build_object('id',b.id),NULL,'tekst',to_jsonb(b.tekst),b.naer,b.altid,b.lig FROM bio b
    -- En hændelse med en plads, der stadig passer, følger sin biografi. En uden vises: i en biografi, der er dækket i stykker, også uden navn.
    UNION ALL SELECT 'haendelse_uden_position',b.source_id,b.side,b.post,NULL,NULL,'public.haendelse',jsonb_build_object('id',h.id),NULL,'klausul',to_jsonb(h.klausul),b.naer,b.celler IS NOT NULL AND NOT b.celler @> '[{"kolonne":"tekst","regel":"hel"}]',false
      FROM bio b JOIN public.haendelse h ON h.narrative_id=b.id WHERE (substr(b.tekst,h.span_start+1,h.span_laengde)=h.klausul) IS NOT TRUE AND NOT EXISTS (SELECT 1 FROM celle c WHERE c.tabel='public.haendelse' AND c.pk=jsonb_build_object('id',h.id))
    UNION ALL SELECT 'overskrift',h.source_id,h.side::text,NULL,NULL,NULL,'private.source_observation',jsonb_build_object('id',h.id),NULL,'verbatim_text',to_jsonb(h.tekst),false,false,false FROM hoved h WHERE NOT h.daekket
    UNION ALL SELECT CASE WHEN x.kopi THEN 'overskrift_kopi' ELSE 'overskrift' END,e.source_id,NULL,NULL,NULL,NULL,e.tabel,NULL,e.raekke,e.kolonne,to_jsonb(e.tekst),e.naer,x.kopi,false FROM etiket e CROSS JOIN LATERAL (SELECT e.tekst IN (SELECT tekst FROM hoved WHERE daekket) AS kopi) x WHERE e.tekst IS NOT NULL
    UNION ALL SELECT o.grund,o.source_id,NULL,NULL,NULL,NULL,o.tabel,NULL,o.raekke,o.kolonne,o.vaerdi,o.naer,o.altid,false FROM offentlig o WHERE jsonb_typeof(o.vaerdi)<>'null'
    UNION ALL SELECT CASE WHEN n.tabel IN ('private.interpretation','private.extraction_run','private.source_rendition','private.source_persona_identity_candidate_run','private.creation_import_disposition','private.creation_import_fortrydelse_raekke') THEN 'anden_oplysning' ELSE 'andens_note' END,
        n.source_id,NULL,n.post,(n.raekke->>'source_persona_id')::uuid,NULL,n.tabel,n.pk,NULL,n.kolonne,n.vaerdi,coalesce(n.post=ANY(v_naerposter),false) OR coalesce((n.raekke->>'source_persona_id')::uuid=ANY(v_naer),false),false,n.tabel='private.interpretation' AND n.kolonne='value' FROM note n WHERE NOT (n.tabel='private.interpretation' AND n.kolonne='value' AND EXISTS (SELECT 1 FROM bygger b WHERE n.pk=jsonb_build_object('id',b.id)))) q),
  -- De, der har et af ordene, med planen lagt på. helt: der er intet tilbage at dække i feltet.
  tekst AS MATERIALIZED (
    SELECT k.nr,private.bogtekst_daek_json(d.v,false)=d.v AS helt,CASE WHEN jsonb_typeof(d.v)='string' THEN d.v#>>'{}' ELSE regexp_replace(d.v::text,'\\[nrt]',' ','g') END AS t,jsonb_typeof(d.v)='string' AS fri,x.pk,k.ord
      FROM (SELECT k.*,g.ord FROM kand k JOIN soegeord g ON g.source_id=coalesce(k.source_id,0) WHERE k.altid OR EXISTS (SELECT 1 FROM private.bogtekst_normal(CASE WHEN jsonb_typeof(k.vaerdi)='string' THEN k.vaerdi#>>'{}' ELSE regexp_replace(k.vaerdi::text,'\\[nrt]',' ','g') END) n CROSS JOIN unnest(g.led) o WHERE strpos(n,o)>0)) k
      CROSS JOIN LATERAL (SELECT CASE WHEN k.pk IS NOT NULL OR k.tabel IS NULL THEN k.pk ELSE private.creation_import_pk(regexp_replace(k.tabel,'^public\.',''),k.raekke) END AS pk) x
      LEFT JOIN celle c ON c.tabel=k.tabel AND c.pk=x.pk
      CROSS JOIN LATERAL (SELECT CASE WHEN c.celler IS NULL THEN k.vaerdi ELSE private.bogtekst_daekket_raekke(k.tabel,jsonb_build_object('v',k.vaerdi),
        (SELECT coalesce(jsonb_agg(y||jsonb_build_object('kolonne','v'||substr(y->>'kolonne',char_length(k.kolonne)+1))),'[]') FROM jsonb_array_elements(c.celler) y WHERE y->>'kolonne'=k.kolonne OR starts_with(y->>'kolonne',k.kolonne||'#')))->'v' END AS v) d),
  -- Uden ord: klausulen, der kun hænger på en ugyldig forbindelse, er selv et sted, der kan vælges. Det samme er det dækkede i en post på dets
  -- plads i forekomsten.
  fund AS MATERIALIZED (SELECT t.nr,f.* FROM tekst t CROSS JOIN LATERAL private.bogtekst_find(t.t,t.ord||v_aar) f
    UNION ALL SELECT k.nr,NULL,l.fra,l.til FROM kand k JOIN post p ON p.tabel=k.tabel AND p.pk=k.pk JOIN loesklausul l ON l.helpost=p.helpost AND l.parent_text_id IS NOT DISTINCT FROM p.text_id WHERE k.grund='rettet_uden_binding' AND l.fra IS NOT NULL
    UNION ALL SELECT k.nr,NULL,l.fra,l.til FROM kand k JOIN post p ON p.tabel=k.tabel AND p.pk=k.pk JOIN stykke l ON l.helpost=p.helpost WHERE k.kolonne='verbatim_text' AND l.fra IS NOT NULL
    UNION ALL SELECT k.nr,NULL,x.start+coalesce(y.fra,0),x.start+coalesce(y.til,char_length(b.verbatim_text)) FROM kand k JOIN skaev s ON k.altid AND k.tabel='private.source_record_occurrence' AND k.pk=jsonb_build_object('id',s.id) JOIN post p ON p.occurrence_id=s.id
        JOIN private.source_observation b ON b.id=p.helpost JOIN celle c ON c.tabel='private.source_observation' AND c.pk=jsonb_build_object('id',b.id) CROSS JOIN LATERAL jsonb_to_recordset(c.celler) y(kolonne text,fra int,til int)
        CROSS JOIN LATERAL (SELECT b.char_from-s.char_from AS start) x WHERE y.kolonne='verbatim_text' AND substr(s.raa,x.start+1,char_length(b.verbatim_text))=b.verbatim_text),
  -- Fundene samlet én gang pr. tekst. Læses de forfra for hver tekst, vokser tiden med kvadratet på listens længde.
  fundet AS MATERIALIZED (SELECT f.nr,count(*) FILTER (WHERE f.ord=ANY(v_ord)) AS navne,min(f.ord) FILTER (WHERE f.ord=ANY(v_for)) AS fornavn,
      count(DISTINCT f.ord) FILTER (WHERE f.ord=ANY(v_for))+2*max((f.ord=ANY(v_sam))::int)+max((f.ord=ANY(v_sla) AND f.ord<>ALL(v_for))::int)+max((f.ord=ANY(v_aar))::int) AS point,
      jsonb_agg(DISTINCT jsonb_build_object('fra',f.fra,'til',f.til)) FILTER (WHERE f.ord IS NULL OR f.ord=ANY(v_ord)) AS steder FROM fund f GROUP BY f.nr),
  maal AS (SELECT k.*,t.t,t.fri,t.helt,t.pk AS pk2,coalesce(f.navne,0) AS navne,f.point,f.fornavn,CASE WHEN t.fri THEN f.steder END AS steder,
             CASE WHEN k.altid AND (NOT t.helt OR k.grund='tidligere_koblet') OR k.naer AND f.navne>0 OR f.point>=2 THEN 'vis' WHEN f.fornavn IS NOT NULL AND (k.foerste IS NULL OR EXISTS (SELECT 1 FROM unnest(k.foerste) e WHERE starts_with(f.fornavn,e))) THEN 'enkelt' END AS klasse
      FROM kand k JOIN tekst t ON t.nr=k.nr LEFT JOIN fundet f ON f.nr=k.nr),
  -- Én linje pr. post: linjen med nr viger for den med for_nr. En ubundet kildeperson og en andens overtager postens linje, den gældende tekst går forud for
  -- det uden for posten og for de ældre udgaver, og en biografi og en fortolknings værdi, der er kopier, viger for posten eller kildepersonen.
  viger AS MATERIALIZED (
    SELECT t.nr,v.nr AS for_nr FROM maal t JOIN maal v ON v.raekke->>'gruppe'=t.raekke->>'gruppe' WHERE t.klasse IS NOT NULL AND v.klasse IS NOT NULL AND (NOT t.altid OR v.grund='tidligere_koblet') AND t.kolonne='verbatim_text'
       AND (v.grund IN ('ubundet_person','tidligere_koblet','anden_profil') OR (t.raekke->'rang')>'1' AND (v.raekke->'rang',v.nr)<(t.raekke->'rang',t.nr))
    UNION SELECT t.nr,v.nr FROM maal t JOIN maal v ON v.post=t.post AND v.kolonne IN ('verbatim_text','primaer') WHERE t.kopi AND t.klasse IS NOT NULL AND v.klasse IS NOT NULL AND NOT v.kopi
    UNION SELECT t.nr,v.nr FROM maal t JOIN maal v ON v.persona=t.persona AND v.grund IN ('ubundet_person','tidligere_koblet','anden_profil') WHERE t.kopi AND t.tabel='private.interpretation' AND t.klasse IS NOT NULL AND v.klasse IS NOT NULL),
  -- Den, der overtager en linje, arver dens klasse: et sikkert sted må ikke ende i antallet.
  valgt AS MATERIALIZED (SELECT m.nr,m.grund,m.source_id,m.side,m.post,m.persona,m.tabel,m.raekke,m.kolonne,m.t,m.fri,m.helt,m.pk2,m.fornavn,m.steder,p.steder AS poststeder,p.tabel AS posttabel,p.pk2 AS postpk,
        CASE WHEN EXISTS (SELECT 1 FROM viger x JOIN maal t ON t.nr=x.nr WHERE x.for_nr=m.nr AND t.klasse='vis') THEN 'vis' ELSE m.klasse END AS klasse
      FROM maal m LEFT JOIN LATERAL (SELECT q.* FROM maal q WHERE m.kolonne='primaer' AND q.raekke->>'gruppe'=m.raekke->>'gruppe' AND q.kolonne='verbatim_text' AND q.klasse IS NOT NULL ORDER BY q.raekke->'rang',q.nr LIMIT 1) p ON true
     WHERE m.klasse IS NOT NULL AND m.nr NOT IN (SELECT nr FROM viger)),
  -- Den samme etiket eller note i flere rækker er ét sted i bogen.
  talt AS (SELECT v.*,a.antal FROM valgt v LEFT JOIN (SELECT source_id,fornavn,count(DISTINCT CASE WHEN kolonne='verbatim_text' AND post IS NOT NULL OR grund IN ('ubundet_person','tidligere_koblet','anden_profil') THEN nr::text ELSE md5(t) END) AS antal FROM valgt WHERE klasse='enkelt' GROUP BY 1,2) a
      ON v.klasse='enkelt' AND a.source_id IS NOT DISTINCT FROM v.source_id AND a.fornavn=v.fornavn),
  ud AS (
    SELECT jsonb_strip_nulls(jsonb_build_object('grund',grund,'source_id',source_id,'side',side,'source_record_id',post,'persona_id',CASE WHEN grund IN ('ubundet_person','tidligere_koblet') THEN persona END,'tabel',coalesce(tabel,posttabel),'pk',coalesce(pk2,postpk),
             'kolonne',CASE WHEN grund NOT IN ('ubundet_person','tidligere_koblet','anden_profil') THEN kolonne WHEN posttabel IS NOT NULL THEN 'verbatim_text' END,'steder',CASE WHEN grund IN ('ubundet_person','tidligere_koblet','anden_profil') THEN poststeder WHEN fri AND tabel<>'public.change_event' THEN coalesce(steder,'[]') END,'antal',raekke->'antal','kan_daekkes',CASE WHEN helt AND tabel IS NOT NULL THEN false END)) AS l FROM talt WHERE klasse='vis' OR antal<=5
    UNION ALL SELECT DISTINCT jsonb_strip_nulls(jsonb_build_object('grund','navn_for_almindeligt','source_id',source_id,'antal',antal)) FROM talt WHERE antal>5
    UNION ALL SELECT jsonb_build_object('grund','navn_ikke_soegt','antal',jsonb_array_length(v_navne->'ikke_soegt')) WHERE v_navne->'ikke_soegt'<>'[]' AND v_ord<>'{}'
    UNION ALL SELECT jsonb_build_object('grund','intet_navn') WHERE v_ord='{}')
  SELECT coalesce((SELECT jsonb_agg(l) FROM ud),'[]'),
    coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.pk->'id','k',y->>'kolonne')) FROM celle c CROSS JOIN LATERAL jsonb_array_elements(c.celler) y WHERE c.tabel='public.change_event'),'[]')
    INTO v_linjer,v_log;

  -- Tidligere udgaver i ændringsloggen af de nærmestes andre rækker, af det, der altid vises, og af det, en fortrudt import har slettet: én linje pr. felt. Biografierne, der findes, er
  -- med ovenfor, og det, der kun er fra en umærket bog, bliver.
  WITH fakta AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=ANY(v_personer)),
  udgave AS MATERIALIZED (SELECT DISTINCT e.id,e.tabel,coalesce(e.efter,e.foer)->'id' AS raekke,s.kolonne,x.o->s.kolonne AS v,(coalesce(e.efter,e.foer)->>'source_id')::bigint AS source_id,y.altid
      FROM private.bogtekst_log(v_fast||ARRAY(SELECT 'person|'||x FROM unnest(v_personer) x UNION SELECT (l#>>'{pk,tabel}')||'|'||(l#>>'{pk,pk,id}') FROM jsonb_array_elements(v_linjer) l WHERE l->>'tabel'='private.creation_import_fortrydelse_raekke' UNION SELECT 'fact|'||id FROM fakta UNION SELECT 'assertion|'||a.id FROM public.assertion a JOIN fakta ON a.target_type='fact' AND a.target_id=fakta.id)) e
      CROSS JOIN LATERAL (VALUES ('foer',e.foer),('efter',e.efter)) x(rod,o) JOIN private.bogtekst_steder() s ON s.tabel='public.'||e.tabel AND s.handling IN ('daek_tekst','daek_json')
      CROSS JOIN LATERAL (SELECT coalesce(e.tabel||'|'||(coalesce(e.efter,e.foer)->>'id')=ANY(v_fast) OR e.tabel IN ('citation','paastand_korrektion') AND 'assertion|'||(coalesce(e.efter,e.foer)->>'assertion_id')=ANY(v_fast),false) AS altid) y
     WHERE jsonb_typeof(x.o->s.kolonne)<>'null' AND NOT coalesce((e.tabel='citation' OR NOT y.altid) AND private.bogtekst_kilde('public.'||e.tabel,coalesce(e.efter,e.foer))<>ALL(v_kilder) OR e.tabel='narrative' AND EXISTS (SELECT 1 FROM public.narrative n WHERE n.id=(coalesce(e.efter,e.foer)->>'id')::bigint),false) AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_log) c WHERE c->>'id'=e.id::text AND c->>'k'=x.rod||'#'||ARRAY[s.kolonne]::text)),
  ramt AS MATERIALIZED (SELECT * FROM udgave u WHERE u.altid AND private.bogtekst_daek_json(u.v,false)<>u.v OR EXISTS (SELECT 1 FROM private.bogtekst_find(CASE WHEN jsonb_typeof(u.v)='string' THEN u.v#>>'{}' ELSE regexp_replace(u.v::text,'\\[nrt]',' ','g') END,v_ord||v_par))),
  nu AS MATERIALIZED (SELECT r.*,private.bogtekst_raekke('public.'||r.tabel,jsonb_build_object('id',r.raekke))->r.kolonne AS v FROM (SELECT DISTINCT tabel,raekke,kolonne FROM ramt) r)
  SELECT v_linjer||coalesce(jsonb_agg(l),'[]') INTO v_linjer FROM (SELECT jsonb_strip_nulls(jsonb_build_object('grund','aeldre_udgave','source_id',min(r.source_id),'tabel','public.change_event','pk',jsonb_build_object('tabel',r.tabel,'id',r.raekke),'kolonne',r.kolonne,'antal',count(DISTINCT r.id),'kan_daekkes',CASE WHEN bool_and(private.bogtekst_daek_json(r.v,false)=r.v) THEN false END)) AS l
      FROM ramt r JOIN nu ON (nu.tabel,nu.raekke,nu.kolonne)=(r.tabel,r.raekke,r.kolonne) WHERE r.v IS DISTINCT FROM nu.v GROUP BY r.tabel,r.raekke,r.kolonne) q;
  -- kan_daekkes: om linjen kan vælges, eller den kun er oplysning. En ubundet kildeperson uden et sted vælges med sit id; en andens har intet id og kan ikke. Et felt, der er dækket
  -- helt, er kun på listen, når navnet står i en nøgle, der aldrig dækkes, og kan ikke vælges igen.
  RETURN (SELECT coalesce(jsonb_agg(l ORDER BY l->>'grund' COLLATE "C",l->>'source_id' COLLATE "C",l->>'side' COLLATE "C",l::text COLLATE "C"),'[]') FROM (
      SELECT jsonb_build_object('kan_daekkes',CASE WHEN x ? 'pk' THEN private.bogtekst_kan_daekkes(x->>'tabel',x->'pk') ELSE x ? 'persona_id' END)||x AS l FROM jsonb_array_elements(v_linjer) x) q);
END
$bogtekst_kontrol$;
CREATE OR REPLACE FUNCTION private.bogtekst_preview_fra_plan(p_person_id bigint, p_personaer uuid[], p_plan jsonb, p_kontrolplan jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_preview_fra_plan$
DECLARE v_poster jsonb; v_kilder bigint[];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM private.bogtekst_sletbar) THEN RETURN NULL; END IF;
  -- Kun en post, der dækkes helt, har kolonneetiketten med i planen.
  SELECT coalesce(jsonb_agg(p),'[]') INTO v_poster FROM (SELECT q.source_id,q.id,q.record_key,bool_or(c.kolonne='column_label') AS egen
      FROM jsonb_to_recordset(p_plan) c(tabel text,pk jsonb,kolonne text) JOIN private.source_observation b ON b.id=(c.pk->>'id')::uuid AND b.observation_kind NOT LIKE 'header%'
      JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id AND a.decision_status='accepted' JOIN private.source_record q ON q.id=a.source_record_id
     WHERE c.tabel='private.source_observation' GROUP BY 1,2,3) p;
  v_kilder:=ARRAY(SELECT source_id FROM jsonb_to_recordset(v_poster) p(source_id bigint) UNION SELECT p.source_id FROM private.source_persona p JOIN private.bogtekst_sletbar s ON s.source_id=p.source_id WHERE p.id=ANY(p_personaer));
  RETURN jsonb_build_object(
    'lister',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.source_id) FROM (SELECT source_id,count(*) FILTER (WHERE egen) AS egne_poster,count(*) FILTER (WHERE NOT egen) AS andres_poster
        FROM jsonb_to_recordset(v_poster) p(source_id bigint,egen boolean) GROUP BY 1) x),'[]'),
    'kontrol',private.bogtekst_kontrol(p_person_id,p_personaer,coalesce(p_kontrolplan,p_plan)),
    'bliver',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.source_id) FROM (SELECT source_id,count(*) AS poster FROM private.bogtekst_omfang(p_personaer,'{}',false) WHERE art IN ('egen','anden') GROUP BY 1) x),'[]'),
    'aabne_importer',coalesce((SELECT jsonb_agg(i.id ORDER BY i.id) FROM private.creation_import i WHERE i.source_id=ANY(v_kilder) AND private.bogtekst_import_aaben(i.id)),'[]'),
    -- En færdig kørsel, der venter på aktivering og har en berørt post med: aktiveringen ville skrive teksten ud igen.
    'aabne_koersler',coalesce((SELECT jsonb_agg(b.id ORDER BY b.id) FROM private.reimport_batch b WHERE b.source_id=ANY(v_kilder) AND b.status='finalized' AND EXISTS (SELECT 1 FROM private.reimport_event e
        JOIN jsonb_to_recordset(v_poster) p(source_id bigint,record_key text) ON p.source_id=b.source_id AND p.record_key=e.source_record_key WHERE e.batch_id=b.id AND e.operation='person_create')),'[]'),
    'plan_sha256',private.bogtekst_plan_sum(p_plan));
END
$bogtekst_preview_fra_plan$;
CREATE OR REPLACE FUNCTION private.import_fortryd_beregn(p_import_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,public,private SET timezone='UTC'
  SET extra_float_digits=1 SET IntervalStyle='postgres' SET bytea_output='hex' AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_afv jsonb:='[]'::jsonb; v_rows jsonb; v_saet jsonb; v_sha text; v_hits jsonb;
  r record; c record; v_kol text[]; v_typ text[]; v_ref text[]; v_vaerdier jsonb; v_sql text; v_i integer; v_rel text; v_sel text; v_ids jsonb;
  v_vindue jsonb; v_tillaeg uuid[];
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_FORTRYD_IMPORT_UKENDT'; END IF;
  DROP TABLE IF EXISTS pg_temp.ik_saet;
  CREATE TEMP TABLE ik_saet(tabel text NOT NULL, pk jsonb NOT NULL, raekke jsonb, kilde text NOT NULL, PRIMARY KEY (tabel,pk)) ON COMMIT DROP;
  INSERT INTO pg_temp.ik_saet SELECT s.tabel,s.pk,s.raekke,s.kilde FROM private.import_fortryd_saet(p_import_id) s;
  IF NOT coalesce(v_import.status=ANY(private.import_overgang_startstatus('import_reverse')),false) THEN
    v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','STATUS','status',v_import.status));
  END IF;
  -- Rækker, importen skrev: væk eller ændret efter det seneste efterbillede.
  FOR r IN
    SELECT s.tabel,s.pk,s.raekke,
           (SELECT (array_agg(w.after_sha256 ORDER BY w.id DESC))[1] FROM private.creation_import_write w
             WHERE w.import_id=p_import_id AND w.tabel=s.tabel AND w.pk=s.pk) AS sha
      FROM pg_temp.ik_saet s ORDER BY s.tabel COLLATE "C",s.pk::text COLLATE "C" LOOP
    IF r.raekke IS NULL THEN
      IF r.tabel NOT IN ('text_mention','slaegtsnavn_karantaene') THEN
        v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','RAEKKE_VAEK','tabel',r.tabel,'pk',r.pk));
      END IF;
    ELSIF r.sha IS NOT NULL AND private.creation_import_after_sha(r.tabel,r.pk) IS DISTINCT FROM r.sha THEN
      v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','INDHOLD_AENDRET','tabel',r.tabel,'pk',r.pk));
    END IF;
  END LOOP;
  -- #883: de tillæg, der har kort på importens egne personer. Personerne først: ellers læses profilerne for hvert kort i hele tabellen.
  WITH imp AS MATERIALIZED (SELECT DISTINCT d.import_id FROM private.creation_import_disposition d
     WHERE d.person_id IN (SELECT (s.pk->>'id')::bigint FROM pg_temp.ik_saet s WHERE s.tabel='person' AND s.raekke IS NOT NULL))
  SELECT coalesce(array_agg(imp.import_id),'{}') INTO v_tillaeg FROM imp WHERE private.import_tillaeg_config(imp.import_id) IS NOT NULL;
  -- B53: indgående fremmednøgler fra rækker uden for sættet.
  FOR c IN
    SELECT con.conname,con.conrelid,con.confrelid,con.conkey,con.confkey,nr.nspname AS fra_skema,cr.relname AS fra_rel,
           CASE WHEN nr.nspname='public' THEN cr.relname::text ELSE nr.nspname||'.'||cr.relname END AS fra,
           CASE WHEN nt.nspname='public' THEN ct.relname::text ELSE nt.nspname||'.'||ct.relname END AS til
      FROM pg_catalog.pg_constraint con
      JOIN pg_catalog.pg_class cr ON cr.oid=con.conrelid JOIN pg_catalog.pg_namespace nr ON nr.oid=cr.relnamespace
      JOIN pg_catalog.pg_class ct ON ct.oid=con.confrelid JOIN pg_catalog.pg_namespace nt ON nt.oid=ct.relnamespace
     WHERE con.contype='f' AND nt.nspname IN ('public','private') AND nr.nspname IN ('public','private')
       AND (CASE WHEN nt.nspname='public' THEN ct.relname::text ELSE nt.nspname||'.'||ct.relname END)
           IN (SELECT DISTINCT s.tabel FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL)
     ORDER BY con.conname COLLATE "C" LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM private.creation_import_tabelklasse() k WHERE k.tabel=c.fra AND k.klasse='midlertidig');
    SELECT array_agg(a.attname::text ORDER BY u.ord), array_agg(format_type(a.atttypid,a.atttypmod) ORDER BY u.ord)
      INTO v_kol,v_typ FROM unnest(c.conkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_catalog.pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=u.attnum;
    SELECT array_agg(a.attname::text ORDER BY u.ord) INTO v_ref FROM unnest(c.confkey) WITH ORDINALITY u(attnum,ord)
      JOIN pg_catalog.pg_attribute a ON a.attrelid=c.confrelid AND a.attnum=u.attnum;
    v_sel:=(SELECT string_agg(format('s.raekke->>%L',x),',' ORDER BY ord) FROM unnest(v_ref) WITH ORDINALITY u(x,ord));
    EXECUTE format('SELECT coalesce(jsonb_agg(jsonb_build_array(%s)),''[]''::jsonb) FROM pg_temp.ik_saet s WHERE s.tabel=$1 AND s.raekke IS NOT NULL',v_sel)
      INTO v_vaerdier USING c.til;
    v_rel:=format('%I.%I',c.fra_skema,c.fra_rel);
    v_sql:=format($q$SELECT coalesce(jsonb_agg(h),'[]'::jsonb) FROM (
        SELECT jsonb_build_object('art','INDGAAENDE_FK','fra_tabel',$2,'fra_pk',private.creation_import_pk($2,to_jsonb(r)),
                 'til_tabel',$3,'fremmednoegle',$4) AS h
          FROM %s r
         WHERE (%s) IN (SELECT %s FROM jsonb_array_elements($1) j(v))
           AND NOT EXISTS (SELECT 1 FROM pg_temp.ik_saet x WHERE x.tabel=$2 AND x.pk=private.creation_import_pk($2,to_jsonb(r)))%s
         LIMIT 20) q$q$,
      v_rel,
      (SELECT string_agg(format('r.%I',x),',' ORDER BY ord) FROM unnest(v_kol) WITH ORDINALITY u(x,ord)),
      (SELECT string_agg(format('(j.v->>%s)::%s',ord-1,t),',' ORDER BY ord) FROM unnest(v_typ) WITH ORDINALITY u(t,ord)),
      -- #883: et tillægs kort har sin egen regel nedenfor og tager ikke plads blandt de 20.
      CASE WHEN c.fra='private.creation_import_disposition' AND c.til='person' THEN ' AND r.import_id<>ALL($5)' ELSE '' END);
    EXECUTE v_sql INTO v_hits USING v_vaerdier,c.fra,c.til,c.conname,v_tillaeg;
    v_afv:=v_afv||v_hits;
  END LOOP;
  -- #883: kort i et tillæg, der ikke er fortrudt, peger på en af importens personer: tillægget skal fortrydes først. Kort fra en fortrudt kørsel
  -- spærrer ikke; import_fortryd_slet_tabel fjerner deres henvisning, lige før personen slettes.
  WITH kort AS MATERIALIZED (SELECT d.import_id,d.koersel FROM private.creation_import_disposition d
     WHERE d.person_id IN (SELECT (s.pk->>'id')::bigint FROM pg_temp.ik_saet s WHERE s.tabel='person' AND s.raekke IS NOT NULL) AND d.import_id=ANY(v_tillaeg))
  SELECT coalesce(jsonb_agg(q.h),'[]'::jsonb) INTO v_hits FROM (
    SELECT jsonb_build_object('art','TILLAEG_FORTRYD_FOERST','import_id',i.id,'import_key',i.import_key,'kort',count(*)) AS h
      FROM kort k JOIN private.creation_import i ON i.id=k.import_id
     WHERE NOT private.tillaeg_kort_fortrudt(k.import_id,k.koersel)
     GROUP BY i.id,i.import_key ORDER BY i.import_key COLLATE "C" LIMIT 20) q;
  v_afv:=v_afv||v_hits;
  -- B53: indgående polymorfe referencer (type + id) fra rækker uden for sættet. Revisionsklassen (change_set) afviser ikke.
  FOR c IN SELECT p.tabel,p.type_kolonne,p.id_kolonne FROM private.creation_import_polymorf() p
            WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_tabelklasse() k WHERE k.tabel=p.tabel AND k.klasse IN ('audit','midlertidig'))
            ORDER BY p.tabel,p.type_kolonne LOOP
    v_rel:=CASE WHEN c.tabel LIKE 'private.%' THEN format('private.%I',substring(c.tabel FROM 9)) ELSE format('public.%I',c.tabel) END;
    FOR r IN SELECT DISTINCT s.tabel FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL AND s.tabel NOT LIKE 'private.%'
               AND s.raekke ? 'id' ORDER BY 1 LOOP
      SELECT coalesce(jsonb_agg(s.raekke->>'id'),'[]'::jsonb) INTO v_ids FROM pg_temp.ik_saet s WHERE s.tabel=r.tabel AND s.raekke IS NOT NULL;
      v_sql:=format($q$SELECT coalesce(jsonb_agg(h),'[]'::jsonb) FROM (
          SELECT jsonb_build_object('art','INDGAAENDE_POLYMORF','fra_tabel',$2,'fra_pk',private.creation_import_pk($2,to_jsonb(t)),
                   'til_tabel',$3,'kolonne',$4) AS h
            FROM %s t
           WHERE lower(t.%I::text)=$3 AND t.%I IN (SELECT x::bigint FROM jsonb_array_elements_text($1) x)
             AND NOT EXISTS (SELECT 1 FROM pg_temp.ik_saet y WHERE y.tabel=$2 AND y.pk=private.creation_import_pk($2,to_jsonb(t)))
           LIMIT 20) q$q$,v_rel,c.type_kolonne,c.id_kolonne);
      EXECUTE v_sql INTO v_hits USING v_ids,c.tabel,r.tabel,c.type_kolonne||'/'||c.id_kolonne;
      v_afv:=v_afv||v_hits;
    END LOOP;
  END LOOP;
  -- B53a: et fastgjort eller skjult feedkort (feed_pin) på en person eller familie i sættet; kortnøglen afkodes af feed_pin_maal.
  SELECT coalesce(jsonb_agg(q.h),'[]'::jsonb) INTO v_hits FROM (
    SELECT jsonb_build_object('art','INDGAAENDE_PIN','fra_tabel','feed_pin','fra_pk',jsonb_build_object('id',fp.id),
             'til_tabel',m.typ,'kortnoegle',fp.kort_noegle) AS h
      FROM public.feed_pin fp CROSS JOIN LATERAL private.feed_pin_maal(fp.kort_noegle) m
     WHERE EXISTS (SELECT 1 FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL AND s.tabel=m.typ AND s.raekke->>'id'=m.id::text)
     ORDER BY fp.id LIMIT 20) q;
  v_afv:=v_afv||v_hits;
  -- §5.6/B60 (Task 17): fortrydelsesvinduet håndhæves her, under de samme låse som writeren, og det er den samme beregning, som previewet og
  -- import_reverse bruger. Vinduet er lukket, når en redaktør har rørt importens rækker (et fremmed change_set, eller en række væk), eller
  -- fristen på 14 dage efter første publicering er gået, eller lukningen allerede er registreret på importen. En fortrudt import har intet vindue.
  IF v_import.status IS DISTINCT FROM 'fortrudt' THEN
    v_vindue:=private.import_vindue_vurder(p_import_id,true);
    IF (v_vindue->>'lukket')::boolean THEN
      v_afv:=v_afv||jsonb_build_array(jsonb_build_object('art','VINDUE_LUKKET','grund',v_vindue->>'grund'));
    END IF;
  END IF;
  SELECT coalesce(jsonb_agg(a ORDER BY a::text COLLATE "C"),'[]'::jsonb) INTO v_afv FROM jsonb_array_elements(v_afv) a;
  SELECT coalesce(jsonb_agg(jsonb_build_array(s.tabel,s.pk,private.creation_import_after_sha(s.tabel,s.pk))
                            ORDER BY s.tabel COLLATE "C",s.pk::text COLLATE "C"),'[]'::jsonb) INTO v_rows FROM pg_temp.ik_saet s;
  SELECT coalesce(jsonb_object_agg(q.tabel,q.n),'{}'::jsonb) INTO v_saet
    FROM (SELECT s.tabel,count(*) AS n FROM pg_temp.ik_saet s WHERE s.raekke IS NOT NULL GROUP BY s.tabel) q;
  v_sha:=private.reimport_canonical_json_sha256(jsonb_build_object('import',p_import_id,'rows',v_rows,'afvigelser',v_afv));
  RETURN jsonb_build_object('preview_sha256',v_sha,'saet_sha256',private.reimport_canonical_json_sha256(v_rows),
    'saet',v_saet,'afvigelser',v_afv);
END $$;
CREATE OR REPLACE FUNCTION private.import_fortryd_slet_tabel(p_tabel text)
RETURNS integer LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_rel text; v_pred text; v_n integer; r record; v_givet jsonb[]:='{}'; v_guc text:=coalesce(current_setting('app.creation_import_batch',true),'');
BEGIN
  v_rel:=CASE WHEN p_tabel LIKE 'private.%' THEN format('private.%I',substring(p_tabel FROM 9)) ELSE format('public.%I',p_tabel) END;
  SELECT string_agg(format('t.%I=(s.pk->>%L)::%s',a.attname,a.attname,format_type(a.atttypid,a.atttypmod)),' AND ')
    INTO v_pred FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=to_regclass(v_rel) AND i.indisprimary;
  IF v_pred IS NULL THEN RAISE EXCEPTION 'IMPORT_TABEL_PK_MANGLER' USING DETAIL=p_tabel; END IF;
  -- #883: kortene i fortrudte tillæg bevares som revision uden personen, som ved personsletningen (L1b-disposition, nulstil). Fangsten er slået fra
  -- for netop den sætning: kortet er et andet tillægs række, og importens egne kontroller tillader ingen rettelse af det.
  IF p_tabel='person' THEN
    PERFORM set_config('app.creation_import_batch','',true);
    WITH kort AS MATERIALIZED (SELECT k.id,k.import_id,k.koersel FROM private.creation_import_disposition k
       WHERE k.person_id IN (SELECT (s.pk->>'id')::bigint FROM pg_temp.ik_saet s WHERE s.tabel='person' AND s.raekke IS NOT NULL))
    UPDATE private.creation_import_disposition d SET person_id=NULL FROM kort
     WHERE d.id=kort.id AND private.tillaeg_kort_fortrudt(kort.import_id,kort.koersel);
    PERFORM set_config('app.creation_import_batch',v_guc,true);
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_slettetilladte_tabeller() t WHERE t.tabel=p_tabel) THEN
    FOR r IN SELECT s.raekke FROM pg_temp.ik_saet s WHERE s.tabel=p_tabel AND s.raekke IS NOT NULL ORDER BY s.pk::text COLLATE "C" LOOP
      v_givet:=v_givet||private.slettetilladelse_giv(p_tabel,r.raekke);
    END LOOP;
  END IF;
  EXECUTE format('DELETE FROM %s t USING pg_temp.ik_saet s WHERE s.tabel=%L AND s.raekke IS NOT NULL AND %s',v_rel,p_tabel,v_pred);
  GET DIAGNOSTICS v_n=ROW_COUNT;
  IF cardinality(v_givet)>0 THEN
    DELETE FROM private.creation_import_slettetilladelse s
     WHERE s.xid=pg_current_xact_id() AND s.backend_pid=pg_backend_pid() AND s.batch_id=v_guc::uuid
       AND s.tabel=p_tabel AND s.pk=ANY(v_givet);
  END IF;
  RETURN v_n;
END $$;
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
    -- import-l1b-rester (b): kandidaterne findes først med indekset ix_change_event_vindue (en overmængde af de hændelser, betingelsen kan
    -- ramme), og den UÆNDREDE betingelse kører derefter kun på dem. r er alt, der fører til en af importens personer (samme opslag som
    -- private.import_fortryd_entitet/personer, uden dybdegrænse); k er kandidatnøglerne <type>|<id> (r, narrativer, der omtaler r, og sættets egne
    -- rækker); kand er hændelserne, hvis billede peger på en af dem. MATERIALIZED er hegnet: uden det kan den dyre betingelse skubbes ned
    -- til en gennemgang af hele change_event. Indeksudtrykket skal stå tegn for tegn ens i indekset og her.
    WITH RECURSIVE r(t,i) AS (
      SELECT 'person'::text,p FROM unnest(v_personer) p
      UNION SELECT 'family',m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_personer)
      UNION
      SELECT x.t,x.i FROM r JOIN (
        SELECT 'fact'::text AS t,f.id AS i,lower(f.subjekt_type) AS rt,f.subjekt_id AS ri FROM public.fact f
        UNION ALL SELECT 'relation',q.id,lower(q.subjekt_type),q.subjekt_id FROM public.relation q
        UNION ALL SELECT 'relation',q.id,lower(q.objekt_type),q.objekt_id FROM public.relation q
        UNION ALL SELECT 'assertion',a.id,lower(a.target_type),a.target_id FROM public.assertion a
        UNION ALL SELECT 'conclusion',c.id,lower(c.target_type),c.target_id FROM public.conclusion c
        UNION ALL SELECT 'narrative',n.id,lower(n.subjekt_type),n.subjekt_id FROM public.narrative n
        UNION ALL SELECT 'haendelse',h.id,lower(h.subjekt_type),h.subjekt_id FROM public.haendelse h
        UNION ALL SELECT 'note',o.id,lower(o.target_type),o.target_id FROM public.note o) x ON x.rt=r.t AND x.ri=r.i),
    k AS MATERIALIZED (
      SELECT DISTINCT u.k FROM (
        SELECT r.t||'|'||r.i AS k FROM r
        UNION ALL SELECT 'narrative|'||tm.kilde_id FROM public.text_mention tm JOIN r ON r.t=lower(tm.maal_type) AND r.i=tm.maal_id
                   WHERE tm.kilde_type='narrative'
        UNION ALL SELECT coalesce(n.tab||'|'||(n.pk->>'id'),'person|'||(n.pk->>'person_id'),'fact|'||(n.pk->>'fact_id'),'t|'||n.tab)
                    FROM (SELECT split_part(e,'|',1) AS tab,substr(e,strpos(e,'|')+1)::jsonb AS pk FROM unnest(v_noegler) e WHERE e IS NOT NULL) n) u
       WHERE u.k IS NOT NULL),
    kand AS MATERIALIZED (
      SELECT DISTINCT ON (c.id) c.id,c.change_set_id,c.tabel,c.foer,c.efter
        FROM k JOIN public.change_event c ON array_remove(ARRAY['t|'||c.tabel,c.tabel||'|'||(coalesce(c.efter,c.foer)->>'id'),
             'person|'||(coalesce(c.efter,c.foer)->>'person_id'),'fact|'||(coalesce(c.efter,c.foer)->>'fact_id'),
             'assertion|'||(coalesce(c.efter,c.foer)->>'assertion_id'),
             lower(coalesce(c.efter,c.foer)->>'subjekt_type')||'|'||(coalesce(c.efter,c.foer)->>'subjekt_id'),
             lower(coalesce(c.efter,c.foer)->>'objekt_type')||'|'||(coalesce(c.efter,c.foer)->>'objekt_id'),
             lower(coalesce(c.efter,c.foer)->>'target_type')||'|'||(coalesce(c.efter,c.foer)->>'target_id'),
             lower(coalesce(c.efter,c.foer)->>'kilde_type')||'|'||(coalesce(c.efter,c.foer)->>'kilde_id'),
             lower(coalesce(c.efter,c.foer)->>'maal_type')||'|'||(coalesce(c.efter,c.foer)->>'maal_id')],NULL) @> ARRAY[k.k]
       WHERE c.change_set_id>=v_lav AND (v_hoej IS NULL OR c.change_set_id<=v_hoej))
    SELECT cs.created_at AS t,ce.change_set_id AS cs_id,ce.tabel AS tabel INTO v_hit
      FROM kand ce JOIN public.change_set cs ON cs.id=ce.change_set_id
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
CREATE OR REPLACE FUNCTION private.tillaeg_kortkobling(p_personaer uuid[])
RETURNS TABLE(id uuid,person_id bigint,personer bigint[],afgjort boolean) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $tillaeg_kortkobling$
  WITH persona AS MATERIALIZED (SELECT s.id,s.source_id,s.persona_key FROM private.source_persona s JOIN private.bogtekst_sletbar b ON b.source_id=s.source_id WHERE s.id=ANY(p_personaer)),
  tillaeg AS MATERIALIZED (SELECT i.id,i.source_id FROM private.creation_import i WHERE i.source_id IN (SELECT source_id FROM persona)
      AND EXISTS (SELECT 1 FROM jsonb_array_elements(i.profiles) p JOIN private.reimport_writer_profile w ON w.source_id=i.source_id
        AND w.profile_id=p->>'profile_id' AND w.profile_sha256=p->>'profile_sha256' WHERE w.writer_config ? 'tillaeg')),
  kobling AS (SELECT s.id,d.person_id,d.afgjort_at AS hvornaar,d.koersel FROM tillaeg t JOIN private.creation_import_disposition d ON d.import_id=t.id AND d.art='identitet'
        JOIN persona s ON s.source_id=t.source_id AND s.persona_key=d.noegle
    UNION ALL SELECT s.id,r.person_ids[1],f.created_at,NULL FROM tillaeg t JOIN private.creation_import_fortrydelse f ON f.import_id=t.id
        JOIN private.creation_import_fortrydelse_raekke r ON r.fortrydelse_id=f.id AND r.tabel='private.source_persona_identity' JOIN persona s ON s.id=(r.pk->>'source_persona_id')::uuid)
  SELECT k.id,(array_agg(k.person_id ORDER BY k.hvornaar DESC,k.koersel DESC))[1],array_agg(DISTINCT k.person_id),
      EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id=k.id AND i.decision_status<>'proposed')
    FROM kobling k GROUP BY k.id
$tillaeg_kortkobling$;
CREATE OR REPLACE FUNCTION private.bogtekst_personaer(p_person_id bigint)
RETURNS TABLE(art text,id uuid) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $bogtekst_personaer$
  WITH godkendt AS (SELECT i.source_persona_id AS id FROM private.source_persona_identity i WHERE i.canonical_person_id=p_person_id AND i.decision_status='accepted'),
  -- Personens egne kort og kopier først; kun koblingerne af dem ses efter.
  spor AS (SELECT s.id FROM private.creation_import_disposition d JOIN private.creation_import i ON i.id=d.import_id JOIN private.source_persona s ON s.source_id=i.source_id AND s.persona_key=d.noegle
     WHERE d.person_id=p_person_id AND d.art='identitet'
    UNION SELECT (r.pk->>'source_persona_id')::uuid FROM private.creation_import_fortrydelse_raekke r WHERE r.person_ids @> ARRAY[p_person_id] AND r.tabel='private.source_persona_identity'),
  kort AS MATERIALIZED (SELECT CASE WHEN k.person_id IS NOT DISTINCT FROM p_person_id AND NOT k.afgjort THEN 'egen' ELSE 'anden' END AS art,k.id
    FROM private.tillaeg_kortkobling(ARRAY(SELECT s.id FROM spor s)) k WHERE p_person_id=ANY(k.personer) AND k.id NOT IN (SELECT g.id FROM godkendt g)),
  gammelt AS (SELECT DISTINCT u.id FROM godkendt g CROSS JOIN private.creation_import_fortrydelse f JOIN private.creation_import_fortrydelse_raekke r ON r.fortrydelse_id=f.id AND r.tabel='private.source_persona_identity'
      AND r.pk=jsonb_build_object('source_persona_id',g.id) CROSS JOIN LATERAL unnest(r.person_ids) u(id) WHERE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id=u.id)),
  andre AS MATERIALIZED (SELECT s.id FROM (SELECT id FROM spor UNION SELECT (r.pk->>'source_persona_id')::uuid FROM gammelt JOIN private.creation_import_fortrydelse_raekke r ON r.person_ids @> ARRAY[gammelt.id] AND r.tabel='private.source_persona_identity') x
      JOIN private.source_persona s ON s.id=x.id JOIN private.bogtekst_sletbar b ON b.source_id=s.source_id
     WHERE s.id NOT IN (SELECT id FROM kort) AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id=s.id AND i.decision_status='accepted'))
  SELECT 'egen',g.id FROM godkendt g
  UNION ALL SELECT k.art,k.id FROM kort k
  UNION ALL SELECT 'spor',a.id FROM andre a WHERE a.id<>ALL(private.tillaeg_andres_personaer(p_person_id,ARRAY(SELECT id FROM andre)))
$bogtekst_personaer$;
CREATE OR REPLACE FUNCTION private.tillaeg_fortryd_maal(p_import_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_maal jsonb; v_relationer bigint[]; v_fundet record; v_egne_offentlige boolean; v_ukendt boolean;
BEGIN
  WITH egne AS MATERIALIZED (SELECT * FROM private.tillaeg_egne(p_import_id)),
  paastande AS MATERIALIZED (
    SELECT a.target_type,a.target_id FROM egne w
      JOIN public.assertion a ON a.id=CASE WHEN w.tabel='assertion' THEN (w.pk->>'id')::bigint END
  ), fakta AS (
    SELECT f.subjekt_type,f.subjekt_id,f.sted_id FROM egne w
      JOIN public.fact f ON f.id=CASE WHEN w.tabel='fact' THEN (w.pk->>'id')::bigint END
    UNION
    SELECT f.subjekt_type,f.subjekt_id,f.sted_id FROM paastande a
      JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
  ), relationer AS MATERIALIZED (
    SELECT r.id,r.subjekt_type,r.subjekt_id,r.objekt_type,r.objekt_id FROM paastande a
      JOIN public.relation r ON a.target_type='relation' AND a.target_id=r.id
    UNION
    SELECT r.id,r.subjekt_type,r.subjekt_id,r.objekt_type,r.objekt_id FROM egne w
      JOIN public.relation r ON r.id=CASE WHEN w.tabel='relation' THEN (w.pk->>'id')::bigint END
  ), maal(art,id) AS (
    SELECT subjekt_type,subjekt_id FROM fakta
    UNION SELECT 'place',sted_id FROM fakta WHERE sted_id IS NOT NULL
    UNION SELECT subjekt_type,subjekt_id FROM relationer
    UNION SELECT objekt_type,objekt_id FROM relationer
    UNION SELECT 'family',f.id FROM egne w
       JOIN public.family f ON f.id=CASE WHEN w.tabel='family' THEN (w.pk->>'id')::bigint END
    UNION SELECT 'person',d.person_id FROM private.creation_import_disposition d JOIN private.creation_import i
       ON i.id=d.import_id AND i.koersel=d.koersel WHERE i.id=p_import_id AND d.art='identitet' AND d.person_id IS NOT NULL
    UNION SELECT 'person',unnest(private.import_personer(p_import_id))
    UNION SELECT 'person',u.person_id FROM private.creation_import_udskudt u WHERE u.import_id=p_import_id AND u.person_id IS NOT NULL
    UNION SELECT 'family',u.family_id FROM private.creation_import_udskudt u WHERE u.import_id=p_import_id AND u.family_id IS NOT NULL
    UNION SELECT 'person',m.person_id FROM private.creation_import_udskudt u JOIN public.family_member m ON m.family_id=u.family_id WHERE u.import_id=p_import_id
  ), fortolkninger AS (
    SELECT DISTINCT i.interpretation_key::text AS noegle FROM egne w
    JOIN private.interpretation_promotion p ON p.id=CASE WHEN w.tabel='private.interpretation_promotion' THEN (w.pk->>'id')::uuid END
    JOIN private.interpretation i ON i.id=p.interpretation_id
  )
  SELECT jsonb_build_object(
    'personer',ARRAY(SELECT id FROM maal WHERE art='person' ORDER BY id),
    'familier',ARRAY(SELECT id FROM maal WHERE art='family' ORDER BY id),
    'godser',ARRAY(SELECT id FROM maal WHERE art='estate' ORDER BY id),
    'organisationer',ARRAY(SELECT id FROM maal WHERE art='organisation' ORDER BY id),
    'steder',ARRAY(SELECT id FROM maal WHERE art='place' ORDER BY id),
    'fortolkninger',ARRAY(SELECT noegle FROM fortolkninger ORDER BY noegle COLLATE "C")),
    ARRAY(SELECT id FROM relationer),
    EXISTS (SELECT 1 FROM egne WHERE klasse='slettes'),
    EXISTS (SELECT 1 FROM fakta WHERE subjekt_type NOT IN ('person','family','estate','organisation','place'))
      OR EXISTS (SELECT 1 FROM paastande a WHERE
          NOT ((a.target_type='fact' AND EXISTS (SELECT 1 FROM public.fact f WHERE f.id=a.target_id))
            OR (a.target_type='relation' AND EXISTS (SELECT 1 FROM relationer r WHERE r.id=a.target_id))))
  INTO v_maal,v_relationer,v_egne_offentlige,v_ukendt;
  -- Visse relationsformer er med vilje uden for grundlagssummen (fx billeder).
  SELECT * INTO v_fundet FROM private.tillaeg_maalraekker(v_maal,'{}');
  IF v_ukendt OR NOT v_relationer <@ v_fundet.relationer
     OR (v_egne_offentlige AND NOT EXISTS (SELECT 1 FROM jsonb_each(v_maal) e WHERE e.value<>'[]'::jsonb)) THEN
    RAISE EXCEPTION 'TILLAEG_FORTRYD_MAAL_MANGLER';
  END IF;
  RETURN v_maal;
END $$;
CREATE OR REPLACE FUNCTION public.red_tillaeg_afslut(p_import_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE
  v_bevis private.tillaeg_udgivelse%ROWTYPE; v_import private.creation_import%ROWTYPE;
  v_maal record; v_visning jsonb; v_afledt jsonb; v_aendret jsonb:='[]'; v_antal jsonb; v_floruit bigint[]; v_titelkort bigint[]; v_personer bigint[];
  v_fejl text; r record;
  v_tom constant text:=encode(sha256(convert_to('null','UTF8')),'hex');
  v_blank constant text:=encode(sha256(convert_to('""','UTF8')),'hex');
BEGIN
  PERFORM private.require_reimport_writer_editor();
  v_bevis:=private.tillaeg_bevis(p_import_id,NULL);
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  IF v_import.status IS DISTINCT FROM (CASE WHEN v_bevis.formaal='udgiv' THEN 'publiceret' ELSE 'fortrudt' END)
     OR EXISTS (SELECT 1 FROM private.creation_import_batch WHERE import_id=p_import_id AND NOT import_finaliseret) THEN
    RAISE EXCEPTION 'TILLAEG_IKKE_FAERDIG';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
             WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel AND w.tabel='private.narrative_publication_event') THEN
    RAISE EXCEPTION 'TILLAEG_BIOGRAFI';
  END IF;
  IF v_bevis.tilstand<>'{}'::jsonb AND private.tillaeg_tilstand(v_bevis.maal,p_import_id) IS DISTINCT FROM v_bevis.tilstand THEN
    RAISE EXCEPTION 'TILLAEG_GRUNDLAG_ROERT';
  END IF;
  SELECT * INTO v_maal FROM private.tillaeg_maalraekker(v_bevis.maal,'{}');

  IF v_bevis.formaal='udgiv' THEN
    WITH egne AS MATERIALIZED (SELECT * FROM private.tillaeg_egne(p_import_id)),
    egne_fakta AS MATERIALIZED (
      SELECT f.* FROM egne w JOIN public.fact f ON f.id=CASE WHEN w.tabel='fact' THEN (w.pk->>'id')::bigint END
    ), egne_paastande AS MATERIALIZED (
      SELECT a.* FROM egne w JOIN public.assertion a ON a.id=CASE WHEN w.tabel='assertion' THEN (w.pk->>'id')::bigint END
    ), egne_konklusioner AS MATERIALIZED (
      SELECT c.* FROM egne w JOIN public.conclusion c ON c.id=CASE WHEN w.tabel='conclusion' THEN (w.pk->>'id')::bigint END
    ), egne_citationer AS MATERIALIZED (
      SELECT c.*,w.batch_id FROM egne w
        JOIN public.citation c ON c.id=CASE WHEN w.tabel='citation' THEN (w.pk->>'id')::bigint END
    ), skrevne AS MATERIALIZED (
      SELECT w.tabel,w.batch_id,w.element_id FROM private.creation_import_write w
      JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
      WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel AND w.op='INSERT'
        AND (w.klasse='slettes' OR (w.klasse='skelet' AND
          (b.begin_xid=v_bevis.xid OR w.tabel NOT LIKE 'private.%' OR private.tillaeg_element_led(w.element_id) IS NOT NULL)))
    ), afledte AS MATERIALIZED (
      SELECT t.tabel FROM (SELECT DISTINCT tabel FROM skrevne) t WHERE private.creation_import_afledt_tabel(t.tabel)
    ), bindinger AS (
      -- Én beregning pr. påstand, også når arket giver flere citationer til samme påstand.
      SELECT t.target_id,count(*) AS antal,min(s.page_from) AS side FROM egne w
      JOIN private.interpretation_promotion t ON t.id=CASE WHEN w.tabel='private.interpretation_promotion' THEN (w.pk->>'id')::uuid END
      LEFT JOIN LATERAL (
        SELECT o.page_from FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
        WHERE io.interpretation_id=t.interpretation_id AND io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1
      ) s ON true
      WHERE t.target_type='assertion' AND t.target_id IN (SELECT assertion_id FROM egne_citationer)
        AND private.assertion_binding_current(t.id)
      GROUP BY t.target_id
    )
    SELECT CASE
      WHEN EXISTS (
        SELECT 1 FROM egne_konklusioner c
        WHERE c.target_type<>'fact' OR NOT EXISTS (SELECT 1 FROM egne_fakta f WHERE f.id=c.target_id)
      ) THEN 'TILLAEG_KONKLUSION_FREMMED'
      WHEN EXISTS (SELECT 1 FROM egne_konklusioner WHERE blaastemplet_af IS NOT NULL)
        THEN 'TILLAEG_KONKLUSION_TEKST'
      WHEN EXISTS (
        SELECT 1 FROM skrevne w
        WHERE w.tabel NOT IN (SELECT tabel FROM afledte)
          AND NOT EXISTS (
            SELECT 1 FROM private.reimport_event e JOIN private.tillaeg_trin() t ON t.trin=e.payload->>'trin'
            WHERE e.batch_id=w.batch_id AND e.element_id=w.element_id AND e.operation='tillaeg'
              AND t.trin=(private.tillaeg_element_led(w.element_id))[1] AND w.tabel=ANY(t.tabeller))
      ) OR EXISTS (
        SELECT 1 FROM egne_fakta f
        WHERE f.faktatype='bopæl'
          OR (f.sted_id IS NOT NULL AND NOT f.sted_id=ANY(v_maal.steder))
          OR NOT coalesce(f.subjekt_id=ANY(CASE f.subjekt_type
            WHEN 'person' THEN v_maal.personer
            WHEN 'family' THEN ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(v_bevis.maal->'familier') e)
            WHEN 'estate' THEN v_maal.godser
            WHEN 'organisation' THEN v_maal.organisationer WHEN 'place' THEN v_maal.steder END),false)
      -- Visningen er kun kontrolleret for målets personer, så ingen andre må være rørt.
      ) OR EXISTS (
        SELECT 1 FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
        WHERE w.import_id=p_import_id AND b.koersel=v_import.koersel AND w.tabel='person' AND w.op='UPDATE' AND NOT (w.pk->>'id')::bigint=ANY(v_maal.personer)
      -- Et fremtidigt relationstrin skal tilføje sin egen gren for mål, påstande og citationer; indtil da kan ingen relation udgives, heller ikke uden påstand.
      ) OR EXISTS (SELECT 1 FROM egne WHERE tabel='relation') OR EXISTS (SELECT 1 FROM egne_paastande WHERE target_type<>'fact') THEN 'TILLAEG_SKRIVNING_UVENTET'
      WHEN EXISTS (
        SELECT 1 FROM egne_paastande a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id
        WHERE f.faktatype IN ('vielse','skilsmisse')
          AND (a.vaerdi_tekst IS NOT NULL OR a.objekt_id IS NOT NULL OR a.objekt_type IS NOT NULL OR a.calendar IS NOT NULL
               OR (a.date_raw IS NOT NULL AND NOT private.er_kun_dato(a.date_raw)))
      ) THEN 'TILLAEG_VIELSE_TEKST'
      WHEN EXISTS (
        SELECT 1 FROM egne_citationer c JOIN private.reimport_batch b ON b.id=c.batch_id
        LEFT JOIN private.reimport_writer_profile p ON (p.source_id,p.profile_id,p.profile_sha256)=(b.source_id,b.profile_id,b.profile_sha256)
        LEFT JOIN bindinger m ON m.target_id=c.assertion_id
        WHERE m.antal IS DISTINCT FROM 1::bigint OR m.side IS NULL OR c.side IS DISTINCT FROM m.side::text
          OR c.citat_dato IS NOT NULL OR c.kvalitet IS NOT NULL
          OR c.source_id IS DISTINCT FROM v_import.source_id OR nullif(p.writer_config->>'citation_label_template','') IS NULL
          OR c.citat_tekst IS DISTINCT FROM replace(p.writer_config->>'citation_label_template','{page_from}',m.side::text)
      ) THEN 'TILLAEG_CITAT_TEKST'
      WHEN EXISTS (
        SELECT 1 FROM egne_paastande a LEFT JOIN public.fact f ON a.target_id=f.id
        WHERE f.id IS NULL OR f.faktatype='bopæl' OR NOT f.id=ANY(v_maal.fakta)
      ) THEN 'TILLAEG_SKRIVNING_UVENTET'
    END,
    (SELECT coalesce(jsonb_object_agg(tabel,n),'{}') FROM (SELECT tabel,count(*) AS n FROM egne GROUP BY tabel) x),
    ARRAY(
      SELECT f.subjekt_id FROM egne w
      JOIN egne_fakta f ON f.id=CASE WHEN w.tabel='fact' THEN (w.pk->>'id')::bigint END
      JOIN private.reimport_event e ON e.batch_id=w.batch_id AND e.element_id=w.element_id
      JOIN private.reimport_batch b ON b.id=w.batch_id
      JOIN private.reimport_authorization a ON a.id=b.authorization_id
      WHERE f.subjekt_type='person' AND f.faktatype='titel'
        AND e.operation='tillaeg' AND e.payload->>'trin'='faktum'
        AND a.authorized_elements->w.element_id->'person_id'=to_jsonb(f.subjekt_id)
        AND a.authorized_elements->w.element_id->'maa_aendre_visning'='true'::jsonb
        AND f.id=private.person_visnings_fakt(f.subjekt_id,'titel')
    ) INTO v_fejl,v_antal,v_titelkort;
    IF v_fejl IS NOT NULL THEN RAISE EXCEPTION '%',v_fejl; END IF;
    -- En udgivelse skal altid kunne fortrydes: målet for fortrydelsen skal dække alt, importen har skrevet.
    PERFORM private.tillaeg_fortryd_maal(p_import_id);
    v_floruit:=private.tillaeg_floruit_personer(p_import_id);
  ELSE
    v_floruit:=ARRAY(SELECT e::bigint FROM jsonb_array_elements_text(v_bevis.visning->'floruit') e);
  END IF;

  v_visning:=private.tillaeg_visning(v_maal.personer);
  FOR r IN
    SELECT p.key::bigint AS person_id,f.key AS felt,f.value AS foer
    FROM jsonb_each(v_bevis.visning->'felter') p CROSS JOIN LATERAL jsonb_each_text(p.value) f
    WHERE f.value IS DISTINCT FROM v_visning->'felter'->p.key->>f.key
    ORDER BY p.key::bigint,f.key COLLATE "C"
  LOOP
    IF NOT (CASE WHEN r.felt='visning_floruit' THEN r.person_id=ANY(v_floruit)
                WHEN v_bevis.formaal='fortryd' THEN (v_bevis.visning->'egne'->r.person_id::text->r.felt) IS NOT NULL
                WHEN r.felt='visning_titel' THEN r.person_id=ANY(v_titelkort)
                ELSE r.foer IN (v_tom,v_blank) END) THEN
      -- Kun id og feltnavn: feltets indhold kan være om et nulevende menneske.
      RAISE EXCEPTION 'TILLAEG_VISNING_AENDRET' USING DETAIL=format('person_id=%s felt=%s',r.person_id,r.felt);
    END IF;
    v_aendret:=v_aendret||jsonb_build_array(jsonb_build_object('person_id',r.person_id,'felt',r.felt));
  END LOOP;
  -- Visningen er afledt (invariant 4): hvert ændret felt skal være det, konklusionerne giver, og ikke noget, et trin har skrevet selv. Den regnes
  -- forfra og rulles tilbage, så kontrollen ikke skriver, og kun de ændrede felter sammenlignes: en gammel afvigelse i et andet felt er ikke tillæggets.
  v_personer:=ARRAY(SELECT DISTINCT (e->>'person_id')::bigint FROM jsonb_array_elements(v_aendret) e ORDER BY 1);
  BEGIN
    PERFORM public.regen_person_visning(p) FROM unnest(v_personer) p;
    v_afledt:=private.tillaeg_visning(v_personer);
    RAISE EXCEPTION USING ERRCODE='TV001';
  EXCEPTION WHEN SQLSTATE 'TV001' THEN NULL;
  END;
  FOR r IN SELECT e->>'person_id' AS person_id,e->>'felt' AS felt FROM jsonb_array_elements(v_aendret) WITH ORDINALITY x(e,nr)
    WHERE v_afledt#>>ARRAY['felter',e->>'person_id',e->>'felt'] IS DISTINCT FROM v_visning#>>ARRAY['felter',e->>'person_id',e->>'felt'] ORDER BY nr LIMIT 1
  LOOP
    RAISE EXCEPTION 'TILLAEG_VISNING_AENDRET' USING DETAIL=format('person_id=%s felt=%s',r.person_id,r.felt);
  END LOOP;

  IF v_bevis.formaal='fortryd' THEN
    SELECT coalesce(jsonb_object_agg(tabel,n),'{}') INTO v_antal FROM (
      SELECT w.tabel,count(DISTINCT w.pk) AS n FROM private.creation_import_write w JOIN private.creation_import_batch b ON b.batch_id=w.batch_id
      WHERE w.import_id=p_import_id AND b.begin_xid=v_bevis.xid AND w.op='DELETE' GROUP BY w.tabel) x;
  END IF;
  DELETE FROM private.tillaeg_udgivelse WHERE import_id=p_import_id AND xid=v_bevis.xid;
  RETURN jsonb_build_object('antal',v_antal,'visning_aendret',v_aendret);
END $$;
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser()
RETURNS TABLE(tabel text, kolonne text, begrundelse text)
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_undtagelser$
  SELECT u.tabel, k.kolonne, u.begrundelse
    FROM (VALUES
    -- Hele tabeller (kolonne '*'): kun bogens lag og rene opslagstabeller uden P-sti.
    -- Bogens lag (Global Constraints; slettes aldrig). P's spor her er bogtekst og bevares; de steder, der læser dem
    -- (S46, S50, S58, NY-C), står i inventaret.
    ('private.source_record', ARRAY['*'], 'bogens lag'),
    ('private.source_record_occurrence', ARRAY['*'], 'bogens lag'),
    ('private.source_record_anchor_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_record_placement_decision', ARRAY['*'], 'bogens lag (underordnet source_record); evidence er S58'),
    ('private.source_record_revision_event', ARRAY['*'], 'bogens lag (underordnet source_record)'),
    ('private.source_observation', ARRAY['*'], 'bogens lag'),
    ('private.source_observation_text', ARRAY['*'], 'bogens lag (underordnet source_observation)'),
    ('private.source_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_rendition', ARRAY['*'], 'bogens lag'),
    ('private.extraction_run', ARRAY['*'], 'bogens lag'),
    ('private.source_persona', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_mention', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement', ARRAY['*'], 'bogens lag'),
    ('private.source_persona_placement_decision', ARRAY['*'], 'bogens lag; evidence er S58'),
    ('private.interpretation', ARRAY['*'], 'bogens lag; value/decision_evidence er S58'),
    ('private.interpretation_observation', ARRAY['*'], 'bogens lag'),
    ('private.interpretation_party', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_run', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_sample', ARRAY['*'], 'bogens lag; mapping/expected er S46'),
    ('private.identity_control_event', ARRAY['*'], 'bogens lag'),
    ('private.identity_control_exclusion', ARRAY['*'], 'bogens lag; source_persona_id er NY-C'),
    ('private.reimport_writer_profile', ARRAY['*'], 'bogens lag (skriverprofil)'),
    ('private.narrative_record_cutover_receipt', ARRAY['*'], 'bogens lag; result er S50'),
    ('private.clause_disposition', ARRAY['*'], 'bogens lag (slettegraf §3.2: vocab/clause_disposition, schema l. 1125-1135)'),
    -- Opslagstabeller uden P-sti (slettegraf §2.3 »øvrige«).
    ('source', ARRAY['*'], 'opslag: kilder/udgaver; ingen P-sti (slettegraf §2.3)'),
    ('place', ARRAY['*'], 'opslag: steder; ingen P-sti (slettegraf §2.3)'),
    ('estate', ARRAY['*'], 'opslag: ejendomme; ingen P-sti (slettegraf §2.3)'),
    ('organisation', ARRAY['*'], 'opslag: organisationer; ingen P-sti (slettegraf §2.3)'),
    ('lineage', ARRAY['*'], 'opslag: linjer; ingen P-sti (slettegraf §2.3)'),
    ('slaegt', ARRAY['*'], 'opslag: slægter; ingen P-sti (slettegraf §2.3)'),
    ('vocab', ARRAY['*'], 'opslag: kontrolleret vokabular (slettegraf §2.3)'),
    ('private.vocab', ARRAY['*'], 'opslag: kontrolleret vokabular for bogens lag (slettegraf §2.3, §3.2)'),

    -- Kolonne for kolonne. Faste begrundelser: egen nøgle · FK/reference til en ikke-person-tabel · kontrolleret
    -- værdi/status · hash/tælling · aktør (redaktør/bruger; brugerkonti er uden for scope, R15) · mål/teknik ·
    -- beskriver kun rækkens egen person/genstand (findes via inventarkolonnen og følger dens sted).
    -- public
    ('assertion', ARRAY['id'], 'egen nøgle; P''s påstande findes via target (S15)'),
    ('assertion', ARRAY['date_qualifier','date_certainty','calendar'], 'kontrolleret værdi'),
    ('bookmark', ARRAY['id'], 'egen nøgle'),
    ('bookmark', ARRAY['user_id'], 'aktør: brugerkonto (auth.users), uden for scope (R15)'),
    ('change_event', ARRAY['id','seq'], 'egen nøgle/rækkefølge'),
    ('change_event', ARRAY['change_set_id'], 'reference til change_set; sættet afgøres af S52-S55 (§2.4)'),
    ('change_event', ARRAY['op'], 'kontrolleret værdi'),
    ('change_set', ARRAY['id'], 'egen nøgle'),
    ('change_set', ARRAY['actor_id','actor_navn','actor_rolle'], 'aktør: redaktør, uden for scope (R15)'),
    ('change_set', ARRAY['operation','subjekt_synlighed'], 'kontrolleret værdi'),
    ('change_set', ARRAY['handling_noegle'], 'tilfældig klientnøgle pr. handling; intet person-id'),
    ('citation', ARRAY['id'], 'egen nøgle'),
    ('citation', ARRAY['source_id'], 'reference til opslag (source)'),
    ('citation', ARRAY['side','citat_dato'], 'kildens side/rå dato; beskriver kun citatet, intet person-id'),
    ('citation', ARRAY['kvalitet'], 'kontrolleret værdi'),
    ('coat_of_arms', ARRAY['id'], 'egen nøgle'),
    ('coat_of_arms', ARRAY['blasonering','note'], 'opslag: våbnets egen beskrivelse; ingen P-sti (våben er en entitet som place/estate, §2.3); ikke i §4.1''s scanliste'),
    ('conclusion', ARRAY['id'], 'egen nøgle'),
    ('conclusion', ARRAY['status'], 'kontrolleret værdi'),
    ('conclusion', ARRAY['blaastemplet_af'], 'proveniens (udgave eller ''Redaktør''), intet person-id'),
    ('entity_description', ARRAY['id','version'], 'egen nøgle/version'),
    ('entity_description', ARRAY['kind','language_code','status'], 'kontrolleret værdi'),
    ('entity_description', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('fact', ARRAY['id'], 'egen nøgle; P''s fakta findes via subjekt (S13)'),
    ('fact', ARRAY['faktatype'], 'kontrolleret værdi (vocab)'),
    ('fact', ARRAY['sted_id'], 'reference til opslag (place)'),
    ('fact_stedform', ARRAY['navneform_id'], 'steddata: reference til opslag (place_navneform)'),
    ('family', ARRAY['type'], 'kontrolleret værdi'),
    ('family_member', ARRAY['rolle','ordinal','konfidens'], 'beskriver kun rækkens eget medlemskab (S3)'),
    ('feed_pin', ARRAY['id'], 'egen nøgle'),
    ('feed_pin', ARRAY['handling'], 'kontrolleret værdi'),
    ('feed_pin', ARRAY['oprettet_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('haendelse', ARRAY['id'], 'egen nøgle'),
    ('haendelse', ARRAY['noegle','span_start','span_laengde'], 'position i rækkens eget narrativ (S25)'),
    ('haendelse', ARRAY['kategori','date_qualifier','feed_status'], 'kontrolleret værdi'),
    ('haendelse', ARRAY['date_raw'], 'rå dato fra rækkens egen klausul; intet person-id'),
    ('haendelse', ARRAY['pass_version'], 'udtræksversion (teknik)'),
    ('historical_event', ARRAY['id'], 'egen nøgle'),
    ('historical_event', ARRAY['navn'], 'opslag: historisk begivenhed; ingen P-sti'),
    ('import_korrektion', ARRAY['id'], 'egen nøgle'),
    ('import_korrektion', ARRAY['felt','status'], 'kontrolleret værdi'),
    ('import_korrektion', ARRAY['input_fingerprint'], 'hash'),
    ('import_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('lineage_scheme', ARRAY['id'], 'egen nøgle'),
    ('lineage_scheme', ARRAY['slaegt_id','source_id'], 'reference til opslag (slaegt/source)'),
    ('lineage_scheme', ARRAY['kind','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry', ARRAY['id','sort_order'], 'egen nøgle/rækkefølge'),
    ('lineage_scheme_entry', ARRAY['scheme_id','slaegt_id'], 'reference til opslag (lineage_scheme/slaegt)'),
    ('lineage_scheme_entry', ARRAY['code','label'], 'opslag: bogens linjeskema; ingen P-sti'),
    ('lineage_scheme_entry_lineage', ARRAY['entry_id','lineage_id','slaegt_id'], 'reference til opslag (linjeskema/lineage/slaegt)'),
    ('lineage_scheme_entry_lineage', ARRAY['relation_kind'], 'kontrolleret værdi'),
    ('media', ARRAY['slags','upload_status','rettigheder_status','mime_type'], 'kontrolleret værdi'),
    ('media', ARRAY['bucket'], 'lagerspand (teknik); stien er S37'),
    ('media', ARRAY['datering'], 'mediets rå dato; intet person-id'),
    ('media', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('media', ARRAY['sha256'], 'hash'),
    ('media_variant', ARRAY['id'], 'egen nøgle'),
    ('media_variant', ARRAY['tier','mime_type'], 'kontrolleret værdi'),
    ('media_variant', ARRAY['byte_size','bredde','hoejde'], 'mål'),
    ('narrative', ARRAY['id'], 'egen nøgle; P''s narrativer findes via subjekt (S21)'),
    ('narrative', ARRAY['source_id'], 'reference til opslag (source)'),
    ('narrative', ARRAY['side'], 'kildens side'),
    ('note', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['id'], 'egen nøgle'),
    ('paastand_korrektion', ARRAY['grund'], 'kontrolleret værdi (bogen_har_ret, linjeskift-v1)'),
    ('paastand_korrektion', ARRAY['interpretation_id'], 'reference til bogens lag (interpretation)'),
    ('paastand_korrektion', ARRAY['actor_id','actor_navn'], 'aktør: redaktør, uden for scope (R15)'),
    ('person_external_id', ARRAY['linje','nr','slaegtled_lokal','slaegtled_gennem','kuld'], 'beskriver kun rækkens egen person (S2)'),
    ('person_lineage_membership', ARRAY['lineage_id'], 'reference til opslag (lineage)'),
    ('person_lineage_membership', ARRAY['role'], 'kontrolleret værdi'),
    ('person_lineage_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S8)'),
    ('place_navneform', ARRAY['id','place_id','navneform','detalje','oprindelse','opslag','detalje_redaktion'], 'steddata, intet person-id: stedets skrivemåder og præciseringer; ingen P-sti'),
    ('person_slaegt_membership', ARRAY['slaegt_id'], 'reference til opslag (slaegt)'),
    ('person_slaegt_membership', ARRAY['membership_kind'], 'kontrolleret værdi'),
    ('person_slaegt_membership', ARRAY['source_basis'], 'kildegrundlag for rækkens eget medlemskab (placement-uuid, kilde, hash; S7)'),
    ('profiles', ARRAY['id','rolle','email','navn'], 'brugerkonto, uden for scope (R15; spec §3)'),
    ('relation', ARRAY['id'], 'egen nøgle; P''s relationer findes via enderne (S14/S19)'),
    ('relation', ARRAY['rolle','erhvervelsesmaade','period_type','konfidens','ejerperiode_type'], 'kontrolleret værdi'),
    ('relation', ARRAY['periode_raw'], 'rå periodetekst for rækkens egen relation; intet person-id'),
    ('relation', ARRAY['kvalifikator'], 'rollekvalifikation (fx primaer, bbox); intet person-id'),
    ('repository', ARRAY['id'], 'egen nøgle'),
    ('repository', ARRAY['navn','adresse'], 'opslag: arkiv; ingen P-sti'),
    ('slaegtsnavn_karantaene', ARRAY['n_distinct'], 'tælling'),
    ('private.person_kilde_koordinat', ARRAY['person_id','source_id','legacy_line_code','printed_number','printed_number_label','generation_local',
      'generation_global','kuld_label','provenance_kind','printed_page'],
      'afledt kopi af bogens data; red_slet_person_helt sletter rækkerne under genopbygningens lås'),
    ('private.koordinat_foraeldet', ARRAY['xid'], 'mål/teknik'),
    ('private.koordinat_tilstand', ARRAY['version'], 'hash/tælling'),
    ('story', ARRAY['id'], 'egen nøgle'),
    ('story', ARRAY['historical_event_id'], 'reference til opslag (historical_event)'),
    ('story', ARRAY['date_qualifier','status','oprindelse'], 'kontrolleret værdi'),
    ('story', ARRAY['date_raw'], 'rå dato for rækkens egen historie; intet person-id'),
    ('story', ARRAY['llm_model','llm_promptversion'], 'teknik'),
    ('story', ARRAY['skabt_af','godkendt_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('story_kilde', ARRAY['id'], 'egen nøgle'),
    ('story_kilde', ARRAY['source_id'], 'reference til opslag (source)'),
    ('story_kilde', ARRAY['side'], 'kildens side'),
    ('suggestion', ARRAY['id'], 'egen nøgle'),
    ('suggestion', ARRAY['status','art','felt'], 'kontrolleret værdi'),
    ('suggestion', ARRAY['forslagsstiller'], 'aktør: bruger, uden for scope (R15)'),
    ('suggestion', ARRAY['kilde_source_id'], 'reference til opslag (source)'),
    ('version_pk_registry', ARRAY['tabel','pk_cols','skip_cols'], 'metadata om versionerede tabeller; ingen rækkedata'),
    -- private
    ('private.person_purge_udbakke', ARRAY['bucket','sti'],
      'indholdsadresseret Storage-udbakke; ingen personreference eller klientadgang (Task 8a)'),
    ('private.person_purge_manifest', ARRAY['xid','backend_pid','person_id','tabel','pk','grund','forrige_version'],
      'internt transaktionsmanifest; tømmes af sletningen, ingen klientadgang (Task 5)'),
    ('private.bogtekst_sletbar', ARRAY['source_id','grund','oprettet_at'],
      'mærke på en kilde, hvis tekst må dækkes (#883); om udgaven, intet person-id, ingen klientadgang'),
    ('private.tillaeg_udgivelse', ARRAY['import_id','xid','formaal','profiler','maal','ark_sha256','tilstand','visning'],
      'udgivelsesbevis med id''er og summer; forsvinder før commit'),
    ('private.creation_import_godkendelse', ARRAY['ark_sha256','tilstand_sha256'], 'hash'),
    ('private.bogtekst_tilladelse', ARRAY['xid','backend_pid','tabel','pk'],
      'transaktionsbevis for dækning af bogens tekst (#883): rækkens nøgle; slettes i samme transaktion, ingen klientadgang'),
    ('private.creation_import_slettetilladelse', ARRAY['xid','backend_pid','batch_id','tabel'],
      'transaktionsbevis for importens sletning (B48, B48c): xid, backend, batch og tabelnavn; slettes i samme transaktion, ingen klientadgang'),
    ('private.creation_import_fortrydelse', ARRAY['id','import_id','batch_id','change_set_id','preview_sha256','foer_sha256','efter_sha256','antal'],
      'importfortrydelsens revisionsrække (B50-B53): ingen personreference; kopierne af de slettede rækker står i _raekke, ingen klientadgang (Task 16b)'),
    ('private.creation_import_fortrydelse_raekke', ARRAY['fortrydelse_id','tabel','pk'],
      'nøgle til kopien af en slettet række; personreferencerne (person_ids) og kopien (raekke) står i inventaret (L1b-fortrydelse), ingen klientadgang (Task 16b)'),
    ('private.entity_description_source', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.feed_cursor_noegle', ARRAY['noegle'], 'teknik: feedets krypteringsnøgle til bladremærker (review 37 Y3); ingen P-sti'),
    ('private.identity_control_parent_card', ARRAY['id','interpretation_key','interpretation_version'], 'egen nøgle/fortolkningsnøgle'),
    ('private.identity_control_parent_card', ARRAY['control_run_id','counterpart_persona_id'], 'reference til bogens lag'),
    ('private.identity_control_parent_event', ARRAY['seq','line'], 'egen rækkefølge/arklinje'),
    ('private.identity_control_parent_event', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.identity_control_parent_event', ARRAY['sheet_sha256','rows_sha256'], 'hash'),
    ('private.identity_control_parent_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.identity_mutation_generation', ARRAY['generation','guard_backend_pid'], 'teknik: generationstæller og backend'),
    ('private.identity_relation_update_prelock', ARRAY['backend_pid'], 'teknik: backend (transient, S51)'),
    ('private.interpretation_predicate', ARRAY['predicate','interpretation_kind','category','value_kind','status','introduced_in'], 'opslag: prædikatkatalog; ingen P-sti'),
    ('private.interpretation_promotion', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion', ARRAY['rule_key','rule_version','batch_id'], 'reference til regelkatalog/batch'),
    ('private.interpretation_promotion', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_batch', ARRAY['id'], 'egen nøgle'),
    ('private.interpretation_promotion_batch', ARRAY['rule_profile_hash','preview_hash','items_sha256'], 'hash'),
    ('private.interpretation_promotion_batch', ARRAY['requested_count'], 'tælling'),
    ('private.interpretation_promotion_batch', ARRAY['promoted_by','promoted_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.interpretation_promotion_rule', ARRAY['rule_key','rule_version','predicate','interpretation_kind','target_type','expected_fact_type','value_kind','status','rule_mode'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.interpretation_promotion_rule_line', ARRAY['rule_key','predicate'], 'opslag: regelkatalog; ingen P-sti'),
    ('private.legacy_placement_disposition', ARRAY['source_id','placement_id'], 'reference til opslag/bogens lag'),
    ('private.legacy_placement_disposition', ARRAY['version'], 'egen version'),
    ('private.legacy_placement_disposition', ARRAY['disposition'], 'kontrolleret værdi'),
    ('private.legacy_placement_disposition', ARRAY['legacy_sha256'], 'hash'),
    ('private.legacy_placement_disposition', ARRAY['decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.marriage_ordinal_correction', ARRAY['id','interpretation_key'], 'egen nøgle/fortolkningsnøgle'),
    ('private.marriage_ordinal_correction', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.marriage_ordinal_correction', ARRAY['party_version_from','party_version_to','ordinal_from','ordinal_to'], 'versions- og ordenstal'),
    ('private.marriage_ordinal_correction', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_legacy_publication', ARRAY['legacy_publication_ref'], 'egen nøgle'),
    ('private.narrative_legacy_publication', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.narrative_legacy_publication', ARRAY['baseline_sha256'], 'hash'),
    ('private.narrative_legacy_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['id','stream_ref','stream_version'], 'egen nøgle/strøm'),
    ('private.narrative_publication_event', ARRAY['binding_id','legacy_publication_ref','reversed_event_id','source_record_id','source_id'], 'reference til publiceringstilstand/bogens lag/opslag; P''s rækker findes via narrative_id (S23)'),
    ('private.narrative_publication_event', ARRAY['event_type'], 'kontrolleret værdi'),
    ('private.narrative_publication_event', ARRAY['before_state_sha256','after_state_sha256'], 'hash'),
    ('private.narrative_publication_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.narrative_record_contract', ARRAY['version'], 'kontraktversion (teknik)'),
    ('private.narrative_record_publication', ARRAY['id','record_ref'], 'egen nøgle/reference'),
    ('private.narrative_record_publication', ARRAY['source_record_id'], 'reference til bogens lag'),
    ('private.narrative_record_publication', ARRAY['record_label','citation_label'], 'bogens etiketter for posten; intet person-id'),
    ('private.narrative_record_publication', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_authorization', ARRAY['operation','status'], 'kontrolleret værdi'),
    ('private.reimport_authorization', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_authorization', ARRAY['database_identity'], 'teknik: databaseidentitet'),
    ('private.reimport_authorization', ARRAY['source_id','profile_id'], 'reference til opslag/skriverprofil'),
    ('private.reimport_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_batch', ARRAY['authorization_id','source_id','profile_id'], 'reference til autorisation/opslag/skriverprofil'),
    ('private.reimport_batch', ARRAY['manifest_sha256','preview_sha256','profile_sha256'], 'hash'),
    ('private.reimport_batch', ARRAY['status'], 'kontrolleret værdi'),
    ('private.reimport_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    -- 7b L0: importenheden. Importen er en kørsel (kilde + skriverprofiler + vindue), ikke en persons data; den
    -- peger aldrig på en person (decisions 2026-12-02 pkt. 8).
    ('private.creation_import', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import', ARRAY['import_key'], 'egen nøgle (importens navn); intet person-id'),
    ('private.creation_import', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.creation_import', ARRAY['profiles'], 'skriverprofiler (profil-id + hash); intet person-id'),
    ('private.creation_import', ARRAY['profiles_sha256'], 'hash'),
    ('private.creation_import', ARRAY['status'], 'kontrolleret værdi'),
    ('private.creation_import', ARRAY['koersel'], 'importens kørselsgeneration'),
    ('private.creation_import_batch', ARRAY['koersel'], 'kørslen en importbatch blev begyndt i (replay-vagt)'),
    ('private.reimport_authorization', ARRAY['import_metadata'], 'import-id, operationsklasse og kørselsgeneration'),
    ('private.reimport_authorization', ARRAY['manifest_text_sha256'], 'hash af manifestets UTF-8-tekst'),
    ('private.creation_import_godkendelse', ARRAY['import_id','koersel','s3_batch_ids'], 'import og batchreferencer'),
    ('private.creation_import_godkendelse', ARRAY['s3_pakke_sha256','afgoerelse_sha256','payload_sha256'], 'hash'),
    ('private.creation_import_disposition', ARRAY['id','import_id','koersel'], 'egen nøgle/reference til godkendelse'),
    ('private.creation_import_disposition', ARRAY['art','noegle','vaerdi'], 'stabile kildenøgler og valg uden lokale id''er'),
    ('private.creation_import_disposition', ARRAY['pakke_sha256'], 'hash'),
    ('private.creation_import_disposition', ARRAY['afgjort_af'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_udskudt', ARRAY['id','import_id','batch_id','promotion_id'], 'egen nøgle/referencer til import, batch og promotion (teknik)'),
    ('private.creation_import_udskudt', ARRAY['element_id','rolle','ordinal','konfidens'], 'afgørelsespakkens element-nøgle og partnerrækkens indhold; intet person-id'),
    ('private.creation_import_udskudt', ARRAY['person_sha256'], 'hash'),
    ('private.creation_import_udskudt', ARRAY['interpretation_id','interpretation_version'], 'reference til den afgjorte vielsesfortolkning'),
    ('private.creation_import_udskudt', ARRAY['status','skrevet_at','oprettet_at'], 'kontrolleret værdi og tidsstempler'),
    ('private.creation_import', ARRAY['vindue_lukket_grund'], 'teknik: redaktørens grund til at lukke vinduet; beskriver importen, intet person-id'),
    ('private.creation_import', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.creation_import_batch', ARRAY['batch_id'], 'egen nøgle/reference til reimport_batch (teknik)'),
    ('private.creation_import_batch', ARRAY['import_id'], 'reference til creation_import (teknik)'),
    -- Skrivelisten (designvalg 8, decisions 2026-12-02 pkt. 8): undtagelse med begrundelse, ikke på inventaret.
    ('private.creation_import_write', ARRAY['id'], 'egen nøgle'),
    ('private.creation_import_write', ARRAY['import_id','batch_id'], 'reference til creation_import/reimport_batch (teknik)'),
    ('private.creation_import_write', ARRAY['element_id'], 'teknik: afgørelsespakkens element-nøgle; intet person-id'),
    ('private.creation_import_write', ARRAY['seq'], 'egen rækkefølge'),
    ('private.creation_import_write', ARRAY['tabel','op','klasse'], 'kontrolleret værdi'),
    ('private.creation_import_write', ARRAY['after_sha256'], 'hash'),
    ('private.creation_import_write', ARRAY['pk','kolonner','foer','efter'],
      'skrivelisten (designvalg 8): primærnøgler (herunder person-id''er), navne på ændrede kolonner og før/efter-værdier kun for skeletprojektioner (slaegt.status); ingen navne eller tekst; purge af en importperson gør rækkerne stale, og L1b''s fortrydelse stopper med manuel disposition (spec §6.2 pkt. 2)'),
    ('private.reimport_case_authorization', ARRAY['id','nonce'], 'egen nøgle'),
    ('private.reimport_case_authorization', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_authorization', ARRAY['manifest_sha256','preview_sha256','approval_sha256','decisions_sha256','state_sha256','text_bundle_sha256'], 'hash'),
    ('private.reimport_case_authorization', ARRAY['database_name','system_identifier'], 'teknik: databaseidentitet'),
    ('private.reimport_case_authorization', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.reimport_case_authorization', ARRAY['expected_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_authorization', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_batch', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_batch', ARRAY['authorization_id','reversal_batch_id','source_id'], 'reference til autorisation/batch/opslag'),
    ('private.reimport_case_batch', ARRAY['phase','operation','status'], 'kontrolleret værdi'),
    ('private.reimport_case_batch', ARRAY['manifest_sha256','preview_sha256'], 'hash'),
    ('private.reimport_case_batch', ARRAY['expected_counts','observed_counts'], 'tællinger pr. operation'),
    ('private.reimport_case_batch', ARRAY['principal_id'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.reimport_case_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_case_event', ARRAY['batch_id','source_id'], 'reference til batch/opslag'),
    ('private.reimport_case_event', ARRAY['phase','payload_schema_version'], 'kontrolleret værdi'),
    ('private.reimport_case_event', ARRAY['element_id'], 'elementnøgle afledt af bogens record-nøgle; intet person-id'),
    ('private.reimport_case_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_event', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_event', ARRAY['batch_id'], 'reference til batch'),
    ('private.reimport_event', ARRAY['operation'], 'kontrolleret værdi'),
    ('private.reimport_event', ARRAY['element_id','source_record_key'], 'elementnøgle/record-nøgle fra bogens lag; intet person-id'),
    ('private.reimport_event', ARRAY['before_sha256','after_sha256'], 'hash'),
    ('private.reimport_name_completion_result', ARRAY['id'], 'egen nøgle'),
    ('private.reimport_name_completion_result', ARRAY['batch_id','source_batch_id'], 'reference til batch'),
    ('private.reimport_name_completion_result', ARRAY['element_id'], 'elementnøgle fra bogens lag; intet person-id'),
    ('private.reimport_name_completion_result', ARRAY['source_record_id','source_persona_id'], 'reference til bogens lag'),
    ('private.reimport_name_completion_result', ARRAY['payload_sha256','result_sha256'], 'hash'),
    ('private.relation_classification_event', ARRAY['interpretation_key','seq','interpretation_version'], 'fortolkningsnøgle/rækkefølge'),
    ('private.relation_classification_event', ARRAY['interpretation_id'], 'reference til bogens lag'),
    ('private.relation_classification_event', ARRAY['classification'], 'kontrolleret værdi'),
    ('private.relation_classification_event', ARRAY['created_by'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.relation_reopen', ARRAY['interpretation_key'], 'fortolkningsnøgle'),
    ('private.relation_reopen', ARRAY['to_interpretation_id','from_interpretation_id','spouse_source_persona_id'], 'reference til bogens lag'),
    ('private.relation_reopen', ARRAY['spouse_identity_version'], 'versionstal'),
    ('private.relation_reopen', ARRAY['reopened_by','reopened_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_candidate', ARRAY['id'], 'egen nøgle (kandidat-uuid; S46 refererer den)'),
    ('private.source_persona_identity_candidate', ARRAY['run_id','source_persona_id'], 'reference til kandidatkørsel/bogens lag'),
    ('private.source_persona_identity_candidate', ARRAY['rank','tier'], 'rang/kontrolleret værdi'),
    ('private.source_persona_identity_candidate_run', ARRAY['id','run_seq'], 'egen nøgle'),
    ('private.source_persona_identity_candidate_run', ARRAY['source_id'], 'reference til opslag (source)'),
    ('private.source_persona_identity_candidate_run', ARRAY['generator_version'], 'teknik'),
    ('private.source_persona_identity_candidate_run', ARRAY['config'], 'generatorindstillinger (fx topK); kildeniveau, intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['input_spec'], 'input-spec (mode, persona-uuid''er fra bogens lag; identity_candidate_input); intet person-id'),
    ('private.source_persona_identity_candidate_run', ARRAY['config_sha256','input_sha256','candidates_sha256'], 'hash (bliver forældet, M2; slettegraf §3.5)'),
    ('private.source_persona_identity_candidate_run', ARRAY['persona_count','candidate_count'], 'tælling'),
    ('private.source_persona_identity_candidate_run', ARRAY['created_by','created_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.source_persona_identity_event', ARRAY['id'], 'egen nøgle (indholdsafledt af persona og version, Q7)'),
    ('private.source_persona_identity_event', ARRAY['decision_status'], 'kontrolleret værdi'),
    ('private.source_persona_identity_event', ARRAY['version'], 'versionstal (Q7)'),
    ('private.source_persona_identity_event', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)'),
    ('private.text_revision_reconciliation', ARRAY['id'], 'egen nøgle'),
    ('private.text_revision_reconciliation', ARRAY['old_interpretation_key','new_interpretation_key'], 'fortolkningsnøgle'),
    ('private.text_revision_reconciliation', ARRAY['outcome'], 'kontrolleret værdi'),
    ('private.text_revision_reconciliation', ARRAY['decided_by','decided_by_name'], 'aktør: redaktør, uden for scope (R15)')
    ) u(tabel, kolonner, begrundelse)
    CROSS JOIN LATERAL unnest(u.kolonner) AS k(kolonne)
$purge_undtagelser$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin_godkendelse(
  p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,public,private AS $tillaeg_trin_godkendelse$
DECLARE
  v_bevis private.tillaeg_udgivelse:=private.tillaeg_bevis(p_import.id,'udgiv');
  v_config jsonb:=private.import_tillaeg_config(p_import.id);
  v_praedikater text[]:=ARRAY(SELECT jsonb_array_elements_text(v_config->'praedikater'));
  v_batches uuid[];
  v_pakke text;
BEGIN
  IF p_noegle IS DISTINCT FROM p_import.import_key THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_godkendelse g WHERE g.import_id=p_import.id AND g.koersel=p_import.koersel)
     OR EXISTS (
       SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id=c.batch_id
       WHERE c.import_id=p_import.id AND c.koersel=p_import.koersel AND e.operation='tillaeg'
     ) THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
     OR p_payload-ARRAY['ark_sha256','tilstand_sha256','afgoerelse_sha256','antal','vielser_i_kilden','personer','dispositioner'] IS DISTINCT FROM '{}'
     OR jsonb_typeof(p_payload->'antal') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_payload->'personer') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_payload->'dispositioner') IS DISTINCT FROM 'array'
     OR (jsonb_typeof(p_payload->'vielser_i_kilden') IS DISTINCT FROM 'null'
         AND (jsonb_typeof(p_payload->'vielser_i_kilden') IS DISTINCT FROM 'number'
           OR (p_payload->>'vielser_i_kilden' ~ '^[0-9]+$' AND pg_input_is_valid(p_payload->>'vielser_i_kilden','integer')) IS NOT TRUE))
     OR EXISTS (
       SELECT 1 FROM unnest(ARRAY['ark_sha256','tilstand_sha256','afgoerelse_sha256']) k
       WHERE jsonb_typeof(p_payload->k) IS DISTINCT FROM 'string' OR (p_payload->>k ~ '^[0-9a-f]{64}$') IS NOT TRUE
     ) THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'; END IF;
  IF NOT (p_payload->'antal' ?& v_praedikater)
     OR EXISTS (
       SELECT 1 FROM jsonb_each(p_payload->'antal') e
       WHERE (e.key=ANY(v_praedikater)) IS NOT TRUE OR jsonb_typeof(e.value) IS DISTINCT FROM 'number'
          OR (e.value::text ~ '^[0-9]+$' AND pg_input_is_valid(e.value::text,'integer')) IS NOT TRUE
     )
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
       WHERE jsonb_typeof(p) IS DISTINCT FROM 'object'
         OR CASE WHEN jsonb_typeof(p)='object' THEN p-ARRAY['persona_key','person_id'] IS DISTINCT FROM '{}' ELSE true END
         OR jsonb_typeof(p->'persona_key') IS DISTINCT FROM 'string' OR btrim(p->>'persona_key')=''
         OR jsonb_typeof(p->'person_id') IS DISTINCT FROM 'number'
         OR (p->>'person_id' ~ '^-?[0-9]+$' AND pg_input_is_valid(p->>'person_id','bigint')) IS NOT TRUE
     ) THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_PAYLOAD_UGYLDIG'; END IF;
  IF p_payload->>'ark_sha256' IS DISTINCT FROM v_bevis.ark_sha256
     OR p_payload->>'tilstand_sha256' IS DISTINCT FROM v_bevis.tilstand->>'samlet' THEN
    RAISE EXCEPTION 'TILLAEG_GODKENDELSE_AFVIGER';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
    WHERE NOT EXISTS (SELECT 1 FROM private.source_persona s WHERE s.source_id=p_import.source_id AND s.persona_key=p->>'persona_key')
  ) THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
      GROUP BY GROUPING SETS ((p->>'persona_key'),((p->>'person_id')::bigint)) HAVING count(*)>1) THEN
    RAISE EXCEPTION 'TILLAEG_PERSON_DOBBELT';
  END IF;
  -- Dispositionens fremmednøgle må kun nå personer, som låsekaldet allerede har låst.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
     WHERE (v_bevis.maal->'personer' @> jsonb_build_array(p->'person_id')) IS NOT TRUE) THEN
    RAISE EXCEPTION 'TILLAEG_UDEN_FOR_MAAL';
  END IF;
  -- Kortet må ikke modsige en kobling, der allerede er godkendt. Persontrinnet prøver det også, men en bundet persona behøver ikke det trin.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'personer') p
      JOIN private.source_persona s ON s.source_id=p_import.source_id AND s.persona_key=p->>'persona_key'
      JOIN private.source_persona_identity i ON i.source_persona_id=s.id AND i.decision_status='accepted'
     WHERE i.canonical_person_id IS DISTINCT FROM (p->>'person_id')::bigint) THEN
    RAISE EXCEPTION 'TILLAEG_PERSON_AFVIGER';
  END IF;

  IF v_config->>'bogtekst'='ny' THEN
    SELECT array_agg(b.id ORDER BY b.id),private.reimport_canonical_json_sha256(jsonb_agg(b.manifest_sha256 ORDER BY b.manifest_sha256 COLLATE "C"))
      INTO v_batches,v_pakke
    FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
    -- Intet kørselsfilter: forslagene overlever en fortrydelse og er også grundlaget i en ny kørsel (som den almindelige godkendelse).
    WHERE c.import_id=p_import.id AND c.import_finaliseret
      AND c.begin_xid IS DISTINCT FROM v_bevis.xid AND b.source_id=p_import.source_id AND b.status='finalized'
      AND b.expected_counts ? 'interpretation_proposals';
  ELSE
    SELECT g.s3_batch_ids,g.s3_pakke_sha256 INTO v_batches,v_pakke
    FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
    WHERE i.import_key=v_config->>'grundlag' AND i.source_id=p_import.source_id;
  END IF;
  IF coalesce(cardinality(v_batches),0)=0 THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_S3_BATCHSAET'; END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d
    WHERE jsonb_typeof(d) IS DISTINCT FROM 'object'
       OR CASE WHEN jsonb_typeof(d)='object' THEN d-ARRAY['noegle','praedikat','grund'] IS DISTINCT FROM '{}' ELSE true END
       OR jsonb_typeof(d->'noegle') IS DISTINCT FROM 'string'
       OR (d->>'noegle' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}#[0-9a-f]{64}$') IS NOT TRUE
       OR (d->>'praedikat'=ANY(v_praedikater)) IS NOT TRUE
       OR NOT EXISTS (SELECT 1 FROM private.tillaeg_grunde() g WHERE g.grund=d->>'grund')
  ) OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d GROUP BY d->>'noegle' HAVING count(*)>1
  ) THEN RAISE EXCEPTION 'TILLAEG_DISPOSITION_UGYLDIG'; END IF;
  IF EXISTS (
    WITH forslag AS MATERIALIZED (
      SELECT f.interpretation_key,f.predicate,private.import_vielse_noegle(f.id) AS noegle
      FROM private.tillaeg_forslag(p_import.source_id,v_batches) f WHERE f.predicate=ANY(v_praedikater)
    )
    SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d
    WHERE NOT EXISTS (SELECT 1 FROM forslag f WHERE f.interpretation_key=split_part(d->>'noegle','#',1)::uuid
        AND f.predicate=d->>'praedikat' AND f.noegle=d->>'noegle')
  ) THEN RAISE EXCEPTION 'TILLAEG_DISPOSITION_UGYLDIG'; END IF;

  INSERT INTO private.creation_import_godkendelse(
    import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256,ark_sha256,tilstand_sha256)
  VALUES (p_import.id,p_import.koersel,v_pakke,p_payload->>'afgoerelse_sha256',v_batches,
    private.reimport_canonical_json_sha256(p_payload),v_bevis.ark_sha256,v_bevis.tilstand->>'samlet');
  INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
  SELECT p_import.id,p_import.koersel,'identitet',p->>'persona_key','{"grundlag":"kendt_person"}',(p->>'person_id')::bigint,v_pakke,auth.uid()
  FROM jsonb_array_elements(p_payload->'personer') p
  UNION ALL
  SELECT p_import.id,p_import.koersel,'forslag',d->>'noegle',jsonb_build_object('praedikat',d->>'praedikat','grund',d->>'grund'),NULL,v_pakke,auth.uid()
  FROM jsonb_array_elements(p_payload->'dispositioner') d;
  RETURN jsonb_build_object('status','skrevet','personer',jsonb_array_length(p_payload->'personer'),
    'dispositioner',jsonb_array_length(p_payload->'dispositioner'),'afgoerelse_sha256',p_payload->>'afgoerelse_sha256');
END $tillaeg_trin_godkendelse$;
CREATE OR REPLACE FUNCTION private.tillaeg_daekning(p_import_id uuid)
RETURNS TABLE(record_key text,art text,antal integer,daekket integer,hul integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $tillaeg_daekning$
  WITH imp AS MATERIALIZED (
    SELECT i.id,i.import_key,i.koersel,i.source_id,c.config
    FROM private.creation_import i CROSS JOIN LATERAL (SELECT private.import_tillaeg_config(i.id) AS config OFFSET 0) c
    WHERE i.id=p_import_id AND c.config IS NOT NULL
  ), godkendt AS MATERIALIZED (
    SELECT g.*,i.import_key,i.source_id,i.config,
           a.authorized_elements->e.element_id AS ark
    FROM imp i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
    JOIN private.creation_import_batch c ON c.import_id=i.id AND c.koersel=i.koersel
    JOIN private.reimport_event e ON e.batch_id=c.batch_id AND e.operation='tillaeg'
      AND e.element_id='tillaeg:godkendelse:'||i.import_key AND e.payload->>'trin'='godkendelse'
    JOIN private.reimport_batch b ON b.id=e.batch_id
    JOIN private.reimport_authorization a ON a.id=b.authorization_id
    WHERE g.payload_sha256=e.payload->>'authorized_payload_sha256'
      AND g.payload_sha256=private.reimport_canonical_json_sha256(a.authorized_elements->e.element_id)
  ), ark AS MATERIALIZED (
    SELECT g.* FROM godkendt g WHERE (SELECT count(*) FROM godkendt)=1
  ), forslag AS MATERIALIZED (
    SELECT f.*,private.import_vielse_noegle(f.id) AS noegle
    FROM ark a CROSS JOIN LATERAL private.tillaeg_forslag(a.source_id,a.s3_batch_ids) f
    WHERE a.config->'praedikater' ? f.predicate
  ), binding AS MATERIALIZED (
    SELECT DISTINCT p.interpretation_id
    FROM private.tillaeg_egne(p_import_id) w
    JOIN private.interpretation_promotion p ON p.id=CASE WHEN w.tabel='private.interpretation_promotion' THEN (w.pk->>'id')::uuid ELSE NULL END
    JOIN forslag f ON f.id=p.interpretation_id
    WHERE private.assertion_binding_current(p.id)
  ), status AS (
    SELECT f.predicate,
      EXISTS (SELECT 1 FROM binding b WHERE b.interpretation_id=f.id) AS bundet,
      EXISTS (
        SELECT 1 FROM ark a JOIN private.creation_import_disposition d ON d.import_id=a.import_id AND d.koersel=a.koersel
        WHERE d.art='forslag' AND d.noegle=f.noegle AND d.pakke_sha256=a.s3_pakke_sha256
          AND d.vaerdi->>'praedikat'=f.predicate AND EXISTS (SELECT 1 FROM private.tillaeg_grunde() g WHERE g.grund=d.vaerdi->>'grund')
      ) AS disponeret
    FROM forslag f
  ), optalt AS (
    SELECT predicate,count(*)::integer AS n,count(*) FILTER (WHERE bundet IS DISTINCT FROM disponeret)::integer AS dak
    FROM status GROUP BY predicate
  )
  SELECT a.import_key,p.predicate,coalesce(o.n,0),coalesce(o.dak,0),
         greatest(coalesce(o.n-o.dak,0),abs(coalesce(o.n,0)-(a.ark->'antal'->>p.predicate)::integer))
  FROM ark a CROSS JOIN LATERAL jsonb_array_elements_text(a.config->'praedikater') p(predicate)
  LEFT JOIN optalt o USING (predicate)
  UNION ALL
  SELECT a.import_key,'vielser_i_kilden',coalesce(o.n,0),coalesce(o.dak,0),
         abs(coalesce(o.n,0)-(a.ark->>'vielser_i_kilden')::integer)
  FROM ark a LEFT JOIN optalt o ON o.predicate='event.marriage' WHERE a.ark->>'vielser_i_kilden' IS NOT NULL
  UNION ALL
  SELECT i.import_key,'forslag',0,0,1 FROM imp i WHERE NOT EXISTS (SELECT 1 FROM forslag)
$tillaeg_daekning$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin_faktum(
  p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,public,private SET DateStyle='ISO, YMD' AS $tillaeg_trin_faktum$
DECLARE
  v_bevis private.tillaeg_udgivelse:=private.tillaeg_bevis(p_import.id,'udgiv');
  v_forslag private.interpretation%ROWTYPE;
  v_ark private.creation_import_godkendelse%ROWTYPE;
  v_regel private.interpretation_promotion_rule%ROWTYPE;
  v_maal public.fact%ROWTYPE;
  v_felter constant text[]:=ARRAY['person_id','rule','udfald','fact_id','date_min','date_max',
    'date_qualifier','date_certainty','date_regel','maa_aendre_visning'];
  v_dato_felter constant text[]:=ARRAY['date_min','date_max','date_qualifier','date_certainty','date_regel'];
  v_visningsfelter text[];
  v_person bigint;
  v_persona_key text;
  v_poster uuid[];
  v_udfald text;
  v_grund text;
  v_tekst text;
  v_dato boolean;
  v_min date;
  v_max date;
  v_side integer;
  v_citat text;
  v_fact bigint;
  v_assertion bigint;
  v_citation bigint;
  v_conclusion bigint;
  v_promotion uuid;
  v_valideret record;
  v_foer jsonb;
  v_efter jsonb;
  v_karantaene jsonb;
BEGIN
  IF (p_noegle ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') IS NOT TRUE THEN
    RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT';
  END IF;
  SELECT * INTO v_forslag FROM private.interpretation_current WHERE interpretation_key=p_noegle::uuid;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG'; END IF;
  IF p_payload-v_felter IS DISTINCT FROM '{}' OR (p_payload ?& v_felter) IS NOT TRUE
     OR jsonb_typeof(p_payload->'person_id') IS DISTINCT FROM 'number'
     OR (p_payload->>'person_id' ~ '^-?[0-9]+$' AND pg_input_is_valid(p_payload->>'person_id','bigint')) IS NOT TRUE
     OR jsonb_typeof(p_payload->'rule') IS DISTINCT FROM 'string'
     OR jsonb_typeof(p_payload->'maa_aendre_visning') IS DISTINCT FROM 'boolean'
     OR (CASE p_payload->>'udfald'
       WHEN 'nyt' THEN p_payload->'fact_id' IS DISTINCT FROM 'null'
       WHEN 'paastand' THEN jsonb_typeof(p_payload->'fact_id') IS DISTINCT FROM 'number'
         OR (p_payload->>'fact_id' ~ '^-?[0-9]+$' AND pg_input_is_valid(p_payload->>'fact_id','bigint')) IS NOT TRUE
       ELSE true END) THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_PAYLOAD_UGYLDIG';
  END IF;
  v_person:=(p_payload->>'person_id')::bigint;
  v_udfald:=p_payload->>'udfald';

  SELECT * INTO v_ark FROM private.creation_import_godkendelse WHERE import_id=p_import.id AND koersel=p_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;
  IF v_forslag.source_id IS DISTINCT FROM p_import.source_id
     OR (private.import_tillaeg_config(p_import.id)->'praedikater' ? v_forslag.predicate) IS NOT TRUE
     OR NOT EXISTS (SELECT 1 FROM private.tillaeg_forslag(p_import.source_id,v_ark.s3_batch_ids,v_forslag.interpretation_key) f
                    WHERE f.id=v_forslag.id) THEN
    RAISE EXCEPTION 'TILLAEG_FORSLAG_FREMMED';
  END IF;
  IF (v_bevis.maal->'fortolkninger' ? p_noegle) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_UDEN_FOR_MAAL'; END IF;
  SELECT d.vaerdi->>'grund' INTO v_grund FROM private.creation_import_disposition d
  WHERE d.import_id=p_import.id AND d.koersel=p_import.koersel AND d.art='forslag'
    AND d.noegle=private.import_vielse_noegle(v_forslag.id);
  IF v_grund='afvist' OR v_forslag.status='rejected' THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_AFVIST'; END IF;
  -- Det udtrykkelige ikke-familievilkår svarer til delindekset med fortolkningens id først.
  IF v_grund IS NOT NULL OR strpos(v_forslag.value#>>'{}','█')>0 OR EXISTS (
    SELECT 1 FROM private.interpretation_promotion p
    WHERE p.interpretation_id=v_forslag.id AND p.target_type='assertion' AND p.target_type<>'family'
      AND private.assertion_binding_current(p.id)
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_DAEKKET'; END IF;

  -- En ældre accept kan genbruges af accepttrinnet. Hændelsen skal stadig høre til denne udgivelse og pege på denne version.
  IF v_forslag.status IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    -- Batchene som liste: så slås hændelsen op på sin entydige nøgle, også når planen er lagt, før tabellen voksede.
    SELECT 1 FROM private.reimport_event e
    WHERE e.batch_id=ANY(ARRAY(SELECT c.batch_id FROM private.creation_import_batch c
        WHERE c.import_id=p_import.id AND c.koersel=p_import.koersel AND c.begin_xid=v_bevis.xid))
      AND e.element_id='tillaeg:accept:'||p_noegle AND e.operation='tillaeg' AND e.payload->>'trin'='accept'
      AND e.payload#>'{result_receipt,interpretation_id}'=to_jsonb(v_forslag.id)
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_IKKE_ACCEPTERET'; END IF;

  SELECT s.persona_key INTO v_persona_key
  FROM private.source_persona s JOIN private.source_persona_identity i ON i.source_persona_id=s.id
  WHERE s.id=v_forslag.source_persona_id AND s.source_id=p_import.source_id
    AND i.decision_status='accepted' AND i.canonical_person_id=v_person;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_PERSON_AFVIGER'; END IF;
  PERFORM private.tillaeg_person_ok(p_import.id,v_person);

  -- Personaens primære omtale udpeger én post. Alle støtteobservationer skal være forankret til den.
  SELECT ARRAY(
    SELECT DISTINCT r.id FROM private.source_persona_mention pm
    JOIN private.source_mention m ON m.id=pm.mention_id
    JOIN private.source_observation om ON om.id=m.observation_id
    JOIN LATERAL (
      SELECT a.source_record_id FROM private.source_record_anchor_current a
      WHERE a.occurrence_id=om.occurrence_id AND a.decision_status='accepted' OFFSET 0
    ) a ON true
    JOIN private.source_record r ON r.id=a.source_record_id AND r.source_id=p_import.source_id
    WHERE pm.persona_id=v_forslag.source_persona_id AND pm.mention_role='primary'
  ) INTO v_poster;
  IF cardinality(v_poster) IS DISTINCT FROM 1 OR EXISTS (
    SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
    WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' AND (
      SELECT ao.decision_status FROM private.source_record_anchor_event ao
      WHERE ao.source_record_id=v_poster[1] AND ao.occurrence_id=o.occurrence_id ORDER BY ao.version DESC LIMIT 1
    ) IS DISTINCT FROM 'accepted'
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_FREMMED'; END IF;

  SELECT * INTO v_regel FROM private.interpretation_promotion_rule_current
  WHERE rule_key=p_payload->>'rule' AND predicate=v_forslag.predicate
    AND interpretation_kind=v_forslag.interpretation_kind AND status='active'
    AND rule_mode='text_assertion' AND target_type='assertion';
  IF NOT FOUND OR v_regel.expected_fact_type IS NOT DISTINCT FROM 'bopæl' THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_REGEL'; END IF;
  v_tekst:=v_forslag.value#>>'{}';
  IF jsonb_typeof(v_forslag.value) IS DISTINCT FROM 'string' OR nullif(btrim(v_tekst),'') IS NULL THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_VAERDI';
  END IF;
  v_dato:=v_regel.value_kind='date_raw';
  IF v_dato THEN
    -- Parrets faste ord hører kun til familiefakta. Selve datoen godkendes af den fælles grammatik.
    IF private.er_kun_dato(v_tekst) IS NOT TRUE OR v_tekst ~* '^(gift|viet|skilt) '
       OR p_payload->'date_regel' IS DISTINCT FROM '"datolaesning-v1"'
       OR EXISTS (
         SELECT 1 FROM unnest(ARRAY['date_min','date_max']) k
         WHERE p_payload->k IS DISTINCT FROM 'null'
           AND (jsonb_typeof(p_payload->k)='string' AND p_payload->>k ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                AND pg_input_is_valid(p_payload->>k,'date')) IS NOT TRUE
       )
       OR (p_payload->'date_qualifier' IS DISTINCT FROM 'null'
           AND (p_payload->>'date_qualifier'=ANY(ARRAY['before','after','between','about','floruit'])) IS NOT TRUE)
       OR (p_payload->'date_certainty' IS DISTINCT FROM 'null' AND p_payload->'date_certainty' IS DISTINCT FROM '"uncertain"') THEN
      RAISE EXCEPTION 'TILLAEG_DATO_UGYLDIG';
    END IF;
    v_min:=(p_payload->>'date_min')::date;
    v_max:=(p_payload->>'date_max')::date;
    IF (v_min IS NULL AND v_max IS NULL) OR v_min>v_max THEN RAISE EXCEPTION 'TILLAEG_DATO_UGYLDIG'; END IF;
  ELSIF EXISTS (SELECT 1 FROM unnest(v_dato_felter) k WHERE p_payload->k IS DISTINCT FROM 'null') THEN
    RAISE EXCEPTION 'TILLAEG_DATO_UGYLDIG';
  END IF;

  IF v_udfald='nyt' THEN
    IF NOT EXISTS (SELECT 1 FROM private.tillaeg_fakta_flere() f WHERE f.faktatype=v_regel.expected_fact_type)
       AND EXISTS (
         SELECT 1 FROM public._samme_som_gruppe(v_person) g
         JOIN public.fact f ON f.subjekt_type='person' AND f.subjekt_id=g.pid AND f.faktatype=v_regel.expected_fact_type
       ) THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_FINDES'; END IF;
  ELSE
    SELECT * INTO v_maal FROM public.fact x WHERE x.id=(p_payload->>'fact_id')::bigint;
    IF NOT FOUND OR v_maal.subjekt_type IS DISTINCT FROM 'person'
       OR v_maal.faktatype IS DISTINCT FROM v_regel.expected_fact_type THEN RAISE EXCEPTION 'TILLAEG_FAKTUM_MAAL'; END IF;
    IF v_maal.subjekt_id IS DISTINCT FROM v_person THEN
      IF EXISTS (SELECT 1 FROM public._samme_som_gruppe(v_person) g WHERE g.pid=v_maal.subjekt_id) THEN
        RAISE EXCEPTION 'TILLAEG_FAKTUM_ALIAS';
      END IF;
      RAISE EXCEPTION 'TILLAEG_FAKTUM_MAAL';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.conclusion c JOIN public.assertion a ON a.id=c.valgt_assertion_id
        AND a.target_type=c.target_type AND a.target_id=c.target_id
      WHERE c.target_type='fact' AND c.target_id=v_maal.id AND c.status='afklaret'
    ) THEN
      RAISE EXCEPTION 'TILLAEG_FAKTUM_MAAL';
    END IF;
    v_fact:=v_maal.id;
  END IF;
  SELECT o.page_from INTO v_side FROM private.interpretation_observation io
  JOIN private.source_observation o ON o.id=io.observation_id
  WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1;
  SELECT replace(nullif(w.writer_config->>'citation_label_template',''),'{page_from}',v_side::text) INTO v_citat
  FROM private.reimport_writer_profile w
  WHERE (w.source_id,w.profile_id,w.profile_sha256)=(p_batch.source_id,p_batch.profile_id,p_batch.profile_sha256);
  IF v_citat IS NULL THEN RAISE EXCEPTION 'TILLAEG_CITAT_TEKST'; END IF;

  SELECT to_jsonb(p) INTO v_foer FROM public.person p WHERE p.id=v_person;
  SELECT to_jsonb(k) INTO v_karantaene FROM public.slaegtsnavn_karantaene k WHERE k.person_id=v_person;

  IF v_udfald='nyt' THEN
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v_person,v_regel.expected_fact_type) RETURNING id INTO v_fact;
  END IF;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max,date_qualifier,date_certainty,calendar,uforanderlig)
  VALUES ('fact',v_fact,CASE WHEN NOT v_dato THEN v_tekst ELSE NULL END,CASE WHEN v_dato THEN v_tekst ELSE NULL END,v_min,v_max,
    p_payload->>'date_qualifier',p_payload->>'date_certainty',CASE WHEN v_dato THEN 'gregoriansk' ELSE NULL END,true)
  RETURNING id INTO v_assertion;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,citat_dato,kvalitet)
  VALUES (v_assertion,p_import.source_id,v_side::text,v_citat,NULL,NULL) RETURNING id INTO v_citation;
  IF v_udfald='nyt' THEN
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
    VALUES ('fact',v_fact,v_assertion,'afklaret',NULL,NULL) RETURNING id INTO v_conclusion;
  END IF;

  -- Forlåsningen dækker fortolkningen, reglen og personen. Assertionen er ny i denne transaktion.
  SELECT * INTO v_valideret FROM private.validate_interpretation_promotion_items(
    jsonb_build_array(jsonb_build_object('interpretation_id',v_forslag.id,'target_type','assertion','target_id',v_assertion)),false);
  IF v_valideret.eligible IS NOT TRUE OR (v_valideret.rule_key,v_valideret.rule_version) IS DISTINCT FROM (v_regel.rule_key,v_regel.rule_version) THEN
    RAISE EXCEPTION 'TILLAEG_BINDING';
  END IF;
  INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
  VALUES (v_forslag.id,v_regel.rule_key,v_regel.rule_version,'assertion',v_assertion,
    jsonb_build_object('operation','tillaeg','batch_id',p_batch.id),auth.uid(),auth.uid()::text)
  RETURNING id INTO v_promotion;
  IF private.assertion_binding_current(v_promotion) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_BINDING'; END IF;

  -- Også INSERT-triggere kan ændre personen. Kun den nye konklusions eget visningsfelt må skifte.
  SELECT to_jsonb(p) INTO v_efter FROM public.person p WHERE p.id=v_person;
  IF v_efter IS NULL OR EXISTS (SELECT 1 FROM jsonb_each(v_foer) f
    WHERE left(f.key,8) IS DISTINCT FROM 'visning_' AND f.value IS DISTINCT FROM v_efter->f.key) THEN
    RAISE EXCEPTION 'TILLAEG_PERSON_AENDRET';
  END IF;
  IF v_karantaene IS DISTINCT FROM (SELECT to_jsonb(k) FROM public.slaegtsnavn_karantaene k WHERE k.person_id=v_person) THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_KARANTAENE';
  END IF;

  IF v_udfald='nyt' AND v_regel.expected_fact_type='titel' AND private.person_visnings_fakt(v_person,'titel')=v_fact
     AND (p_payload->'maa_aendre_visning' IS DISTINCT FROM 'true' OR NOT EXISTS (
       SELECT 1 FROM private.creation_import_disposition d
       WHERE d.import_id=p_import.id AND d.koersel=p_import.koersel AND d.art='identitet'
         AND d.noegle=v_persona_key AND d.person_id=v_person AND d.pakke_sha256=v_ark.s3_pakke_sha256
         AND d.vaerdi='{"grundlag":"kendt_person"}'
     )) THEN RAISE EXCEPTION 'TILLAEG_TITEL_KORT'; END IF;

  v_visningsfelter:=ARRAY[]::text[];
  IF p_payload->'maa_aendre_visning'='true' AND v_udfald='nyt' THEN
    v_visningsfelter:=CASE v_regel.expected_fact_type
      WHEN 'navn' THEN ARRAY['visning_navn','visning_efternavn','visning_fuldt_navn']
      WHEN 'titel' THEN ARRAY['visning_titel']
      WHEN 'fødsel' THEN ARRAY['visning_foedt','visning_floruit']
      WHEN 'død' THEN ARRAY['visning_doed','visning_floruit']
      ELSE ARRAY[]::text[] END;
  END IF;
  IF (v_foer-v_visningsfelter) IS DISTINCT FROM (v_efter-v_visningsfelter)
     OR (v_foer->'visning_foedt' IS DISTINCT FROM v_efter->'visning_foedt'
         AND private.person_visnings_fakt(v_person,'fødsel') IS DISTINCT FROM v_fact)
     OR (v_foer->'visning_doed' IS DISTINCT FROM v_efter->'visning_doed'
         AND private.person_visnings_fakt(v_person,'død') IS DISTINCT FROM v_fact)
     OR (v_foer->'visning_floruit' IS DISTINCT FROM v_efter->'visning_floruit'
         AND (v_foer->'visning_foedt',v_foer->'visning_doed') IS NOT DISTINCT FROM (v_efter->'visning_foedt',v_efter->'visning_doed')) THEN
    -- Først de felter, trinnet slet ikke må ændre; er der ingen, dem, hvor ændringen ikke kommer fra det skrevne faktum. Aldrig indholdet.
    RAISE EXCEPTION 'TILLAEG_VISNING_AENDRET' USING DETAIL=(SELECT format('person_id=%s felt=%s',v_person,
        coalesce(string_agg(k,',' ORDER BY k COLLATE "C") FILTER (WHERE NOT k=ANY(v_visningsfelter)),string_agg(k,',' ORDER BY k COLLATE "C")))
      FROM jsonb_object_keys(v_foer||v_efter) k WHERE v_foer->k IS DISTINCT FROM v_efter->k);
  END IF;

  RETURN jsonb_build_object('status','skrevet','udfald',v_udfald,'fact_id',v_fact,'assertion_id',v_assertion,
    'citation_id',v_citation,'promotion_id',v_promotion,'conclusion_id',v_conclusion);
END $tillaeg_trin_faktum$;
CREATE OR REPLACE FUNCTION private.person_purge_plan_fra_historik(p_person_id bigint,p_historik jsonb)
RETURNS TABLE(sted text, tabel text, pk jsonb, handling text, grund text, fase text, ekstra jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_plan$
WITH RECURSIVE
  fam AS MATERIALIZED (SELECT DISTINCT family_id AS id FROM public.family_member WHERE person_id=p_person_id UNION SELECT id FROM private.person_purge_spoegelsesfamilier(p_person_id)),
  fam_del AS MATERIALIZED (
    SELECT id FROM fam f WHERE NOT EXISTS (
      SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle<>'partner')
    AND (SELECT count(*) FROM public.family_member m WHERE m.family_id=f.id AND m.person_id<>p_person_id AND m.rolle='partner')<=1 UNION SELECT id FROM fam f WHERE NOT EXISTS (SELECT 1 FROM public.family WHERE id=f.id)),
  fam_keep AS MATERIALIZED (SELECT id FROM fam EXCEPT SELECT id FROM fam_del),
  -- Fam_c: familier, hvis indhold slettes = Fam_del + Fam_ind (review 37 P1+P2, løsning A). Familie- og
  -- medlemsrækker følger stadig kun Fam_del.
  famc AS MATERIALIZED (SELECT id FROM fam_del UNION SELECT id FROM private.person_purge_familieindhold(p_person_id)),
  -- Projektejeren 2026-11-20: en relation DIREKTE mellem et medie og en BEVARET familie i Fam_ind (Fam_ind \ Fam_del)
  -- er ikke familieindhold: koblingen og dens historik består, og mediet låses (NY-E), så redaktionen kan finde og
  -- genfrigive billedet. Kun medie↔familie; alt andet familieindhold slettes som i løsning A.
  rk AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='media' AND objekt_type='family' AND objekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))
    OR (objekt_type='media' AND subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc EXCEPT SELECT id FROM fam_del))),
  f AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  ff AS MATERIALIZED (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)),
  fd AS MATERIALIZED (SELECT id FROM f UNION SELECT id FROM ff),
  r AS MATERIALIZED (SELECT id FROM public.relation WHERE
    (subjekt_type='person' AND subjekt_id=p_person_id) OR (objekt_type='person' AND objekt_id=p_person_id)
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM f)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM f))),
  -- Q5-ejerskab bruger HELE R_fam, også overlap med R. Kun tællermængden rf er disjunkt.
  rf_all AS MATERIALIZED (SELECT id FROM public.relation WHERE id NOT IN (SELECT id FROM rk) AND (
    (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc)) OR (objekt_type='family' AND objekt_id IN (SELECT id FROM famc))
    OR (subjekt_type='fact' AND subjekt_id IN (SELECT id FROM ff)) OR (objekt_type='fact' AND objekt_id IN (SELECT id FROM ff)))),
  rf AS MATERIALIZED (SELECT id FROM rf_all EXCEPT SELECT id FROM r),
  rd AS MATERIALIZED (SELECT id FROM r UNION SELECT id FROM rf),
  a AS MATERIALIZED (SELECT id FROM public.assertion WHERE (target_type='fact' AND target_id IN (SELECT id FROM fd))
    OR (target_type='relation' AND target_id IN (SELECT id FROM rd))),
  n AS MATERIALIZED (SELECT id FROM public.narrative WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  h AS MATERIALIZED (SELECT id FROM public.haendelse WHERE narrative_id IN (SELECT id FROM n)
    OR (subjekt_type='person' AND subjekt_id=p_person_id) OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  s AS MATERIALIZED (SELECT id FROM public.story WHERE (subjekt_type='person' AND subjekt_id=p_person_id)
    OR (subjekt_type='family' AND subjekt_id IN (SELECT id FROM famc))),
  ed AS MATERIALIZED (SELECT id FROM public.entity_description WHERE subjekt_type='person' AND subjekt_id=p_person_id),
  media_ref AS MATERIALIZED (
    SELECT subjekt_id AS id FROM public.relation WHERE id IN (SELECT id FROM rd) AND subjekt_type='media'
    UNION SELECT objekt_id FROM public.relation WHERE id IN (SELECT id FROM rd) AND objekt_type='media'),
  md AS MATERIALIZED (SELECT id FROM media_ref m WHERE
    NOT EXISTS (SELECT 1 FROM public.relation t WHERE ((t.subjekt_type='media' AND t.subjekt_id=m.id)
      OR (t.objekt_type='media' AND t.objekt_id=m.id)) AND t.id NOT IN (SELECT id FROM rd))
    AND NOT EXISTS (SELECT 1 FROM public.fact t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.narrative t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.story t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.note t WHERE t.target_type='media' AND t.target_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.suggestion t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    AND NOT EXISTS (SELECT 1 FROM public.entity_description t WHERE t.subjekt_type='media' AND t.subjekt_id=m.id)
    -- En mention fra en tekst, der selv slettes (P's/Fam_del's narrativ eller en note i nt), holder ikke mediet i live;
    -- ellers ville P's portræt overleve sletningen, blot fordi P's egen biografi linker til det.
    AND NOT EXISTS (SELECT 1 FROM public.text_mention t WHERE t.maal_type='media' AND t.maal_id=m.id
      AND NOT ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n))
        OR (t.kilde_type='note' AND t.kilde_id IN (SELECT nn.id FROM public.note nn WHERE (nn.target_type='person' AND nn.target_id=p_person_id)
          OR (nn.target_type='family' AND nn.target_id IN (SELECT id FROM famc))
          OR (nn.target_type='fact' AND nn.target_id IN (SELECT id FROM fd)) OR (nn.target_type='relation' AND nn.target_id IN (SELECT id FROM rd UNION SELECT id FROM rk))))))),
  pei_raw AS MATERIALIZED (
    SELECT source_id::text AS source_id,record_key FROM public.person_external_id WHERE person_id=p_person_id
    UNION SELECT j->>'source_id',j->>'record_key' FROM public.change_event e
      CROSS JOIN LATERAL (VALUES(e.foer),(e.efter)) v(j)
      WHERE e.tabel='person_external_id' AND e.row_pk->>'person_id'=p_person_id::text),
  pei AS MATERIALIZED (SELECT DISTINCT k.import_key,q.record_key FROM pei_raw q JOIN public.source k ON k.id::text=q.source_id
    WHERE q.record_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.person_external_id t
      WHERE t.source_id::text=q.source_id AND t.record_key=q.record_key AND t.person_id<>p_person_id)),
  feed_rx AS (SELECT '^((portrait|citat|naevnt|dagensperson):'||p_person_id::text
    ||'|(jubilaeum|embede):'||p_person_id::text||':.*|slaegt:'||p_person_id::text||':[0-9]+|slaegt:[0-9]+:'
    ||p_person_id::text||'|paadennedag:'||p_person_id::text||':(født|død):[0-9]+)$' AS rx),
  -- NY-E (review 37 P1+P2): bevarede medier, som en ikke-offentlig P er afbildet på (person→media, den retning
  -- media_afbilder_skjult læser). Relationen slettes (S14); frigivelsen låses, til en redaktør frigiver igen.
  ms AS MATERIALIZED (SELECT t.objekt_id AS id FROM public.relation t WHERE t.id IN (SELECT id FROM r)
    AND t.subjekt_type='person' AND t.subjekt_id=p_person_id AND t.rolle='afbildet' AND t.objekt_type='media'
    AND t.objekt_id NOT IN (SELECT id FROM md) AND private.person_purge_ikke_offentlig(p_person_id)
  -- + medier koblet direkte til en bevaret Fam_ind-familie (rk; kun for en ikke-offentlig P). Koblingen består og holder
  -- mediet i live, så det er aldrig i md. Én NY-E-række pr. medie (UNION).
  UNION SELECT CASE WHEN t.subjekt_type='media' THEN t.subjekt_id ELSE t.objekt_id END FROM public.relation t
    WHERE t.id IN (SELECT id FROM rk)
  -- + review 37 blok 3 (S4): billed-gaten følger familiens synlighed (media_afbilder_skjult læser media→family,
  -- 'afbildet'). Et medie, der afbilder en Fam_del-familie, mister koblingen med familien; lever det videre på en anden
  -- kobling (ikke i md), låses det som ovenfor, hvis familien var skjult FØR sletningen — uanset P's egen synlighed
  -- (en offentlig P med en levende eller privat partner). Planen beregnes, før noget slettes.
  UNION SELECT t.subjekt_id FROM public.relation t WHERE t.id IN (SELECT id FROM rd)
    AND t.subjekt_type='media' AND t.rolle='afbildet' AND t.objekt_type='family' AND t.objekt_id IN (SELECT id FROM fam_del)
    AND t.subjekt_id NOT IN (SELECT id FROM md) AND private.person_purge_familie_skjult(t.objekt_id)),
  x AS MATERIALIZED (SELECT source_persona_id AS id FROM private.source_persona_identity
    WHERE canonical_person_id=p_person_id AND decision_status='accepted'),
  -- persona_family_context(spouse) finder familier via PRINCIPALENS accepterede identitet.
  -- Gå baglæns fra fam; ægtefællens egen identitet behøver ikke pege på en person i fam.
  family_context_personas AS MATERIALIZED (
    SELECT DISTINCT spouse.source_persona_id AS id
    FROM public.family_member fm
    JOIN private.source_persona_identity i ON i.canonical_person_id=fm.person_id AND i.decision_status='accepted'
    JOIN private.interpretation_party_current principal ON principal.source_persona_id=i.source_persona_id
      AND principal.party_role='principal'
    JOIN private.interpretation_party_current spouse ON spouse.interpretation_key=principal.interpretation_key
      AND spouse.party_role='spouse'
    WHERE fm.family_id IN (SELECT id FROM fam) AND fm.rolle='partner'
      AND EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.source_persona_id=spouse.source_persona_id)),
  family_contexts AS MATERIALIZED (
    SELECT id,private.persona_family_context(id) AS context FROM family_context_personas),
  family_context_matches AS MATERIALIZED (
    SELECT c.id FROM family_contexts c WHERE EXISTS (
      SELECT 1 FROM jsonb_array_elements(c.context->'families') f WHERE f->>'family_id' IN (SELECT id::text FROM fam))),
  nt AS MATERIALIZED (SELECT id FROM public.note WHERE (target_type='person' AND target_id=p_person_id)
    OR (target_type='family' AND target_id IN (SELECT id FROM famc))
    OR (target_type='fact' AND target_id IN (SELECT id FROM fd)) OR (target_type='relation' AND target_id IN (SELECT id FROM rd))
    -- Sikkerhedsfund til rk (2026-11-20): en bevaret medie↔familie-kobling beholder sin evidenskæde (påstand, citat,
    -- konklusion; invariant 1, og evidensen er kun synlig, når relationen er), men noter og forslag på den er redaktionel
    -- fritekst og slettes som familieindhold, med historik.
    OR (target_type='relation' AND target_id IN (SELECT id FROM rk))),
  -- Forslag, der slettes: på P, på Fam_c, og på fakta/relationer, der slettes (fd, rd), samt på rk.
  sg AS MATERIALIZED (SELECT id FROM public.suggestion t WHERE (t.subjekt_type='person' AND t.subjekt_id=p_person_id)
    OR (t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM famc))
    OR (t.subjekt_type='fact' AND t.subjekt_id IN (SELECT id FROM fd))
    OR (t.subjekt_type='relation' AND t.subjekt_id IN (SELECT id FROM rd UNION SELECT id FROM rk))),
  hist AS MATERIALIZED (SELECT * FROM jsonb_to_recordset(p_historik) h(tabel text,pk jsonb)),
  -- Samme hændelsesmængde som historiklukningen (hv): levende H + hændelser, hvis events slettes. Så forsvinder også en
  -- levende feed_pin (arkiv:/paadennedag:h:) på en tidligere hændelse med entydigt ejerskabsbevis (runde 4, punkt C).
  hvp AS MATERIALIZED (SELECT id::text AS id FROM h UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
    WHERE ce.tabel='haendelse' AND ce.id IN (SELECT (pk->>'id')::bigint FROM hist WHERE tabel='change_event')),
  av AS MATERIALIZED (SELECT id::text AS id FROM a UNION SELECT ce.row_pk->>'id' FROM public.change_event ce
    JOIN hist ON hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',ce.id) WHERE ce.tabel='assertion'),
  prom_target AS MATERIALIZED (
    SELECT t.id,t.target_type,t.target_id,i.interpretation_key,
      (coalesce(i.source_persona_id IN (SELECT id FROM x),false) OR EXISTS (
        SELECT 1 FROM private.interpretation_party_current principal
        WHERE principal.interpretation_key=i.interpretation_key AND principal.party_role='principal'
          AND principal.source_persona_id IN (SELECT id FROM x))) AS own_binding,
      t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep) AS keep_family,
      (t.target_type='family' OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM ff))
        OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rf_all))
        OR (t.target_type='assertion' AND t.target_id IN (SELECT a.id FROM public.assertion a WHERE
          (a.target_type='fact' AND a.target_id IN (SELECT id FROM ff)) OR (a.target_type='relation' AND a.target_id IN (SELECT id FROM rf_all))))) AS family_target,
      -- B55a (16b fix-runde 3): en promotion, hvis INSERT står på en imports skriveliste, er importens egen; S39f viger for den.
      -- B55b (fix-runde 4): S39b viger også for den, når målet er en familie, der slettes (Fam_del).
      EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.tabel='private.interpretation_promotion' AND w.op='INSERT'
        AND w.pk=jsonb_build_object('id',t.id)) AS import_egen,
      -- Opgave 9: tillæggets vielse følger sit faktum (ff), som også kan slettes fra en familie, der selv bevares.
      (t.target_type='family' AND t.target_id IN (SELECT id FROM fam_del)
        OR (t.target_type='assertion' AND EXISTS (SELECT 1 FROM private.tillaeg_vielse_promotion(t.id) v
          WHERE v.fact_id IN (SELECT id FROM ff)))) AS fam_del_target,
      -- R39: andres bevarede promotion, hvor P's persona er en gældende part, men ikke principal (S39f's betingelse).
      (t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep) AND NOT (coalesce(i.source_persona_id IN (SELECT id FROM x),false) OR EXISTS (
        SELECT 1 FROM private.interpretation_party_current principal
        WHERE principal.interpretation_key=i.interpretation_key AND principal.party_role='principal'
          AND principal.source_persona_id IN (SELECT id FROM x)))
        AND EXISTS (SELECT 1 FROM private.interpretation_party_current party
          WHERE party.interpretation_key=i.interpretation_key AND party.party_role<>'principal'
            AND party.source_persona_id IN (SELECT id FROM x))) AS blok_naer
    FROM private.interpretation_promotion t JOIN private.interpretation i ON i.id=t.interpretation_id
    WHERE (t.target_type='person' AND t.target_id=p_person_id)
      OR (t.target_type='family' AND t.target_id IN (SELECT id FROM fam))
      OR (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd))
      OR (t.target_type='assertion' AND t.target_id IN (SELECT id FROM a))
      OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
      OR (t.target_type='narrative' AND t.target_id IN (SELECT id FROM n))
      OR (t.target_type='haendelse' AND t.target_id IN (SELECT id FROM h))),
  -- Hver slettet promotion får ét sted: B55a- og B55b-rækkerne har deres egne inventarrækker (fix-runde 4), resten S39a/Prom_egen_fam som før.
  prom AS MATERIALIZED (SELECT id,
      CASE WHEN blok_naer AND import_egen THEN 'L1b-prom-import-naer'
           WHEN family_target AND NOT keep_family AND NOT own_binding AND import_egen AND fam_del_target THEN 'L1b-prom-import-fam'
           WHEN keep_family THEN 'Prom_egen_fam' ELSE 'S39a' END AS sted
    FROM prom_target WHERE NOT family_target OR own_binding OR (blok_naer AND import_egen)
      OR (family_target AND NOT keep_family AND import_egen AND fam_del_target)),
  prom_other AS MATERIALIZED (SELECT id FROM prom_target WHERE family_target AND NOT keep_family
    AND NOT own_binding AND NOT (import_egen AND fam_del_target)),
  jrx AS (SELECT '"[a-z_]*person[a-z_]*": "?'||p_person_id::text||'"?[],}]|"[a-z_]*(person|partner)[a-z_]*": \[[^]]*\m'||p_person_id::text||'\M' AS rx),
  token_rx AS (SELECT '\[\[(person:'||p_person_id::text||'|family:('||coalesce((SELECT string_agg(id::text,'|') FROM fam_del),'(?!)')
    ||')|media:('||coalesce((SELECT string_agg(id::text,'|') FROM md),'(?!)')||'))[|\]]' AS rx),
  raw(sted,tabel,pk,handling,grund,ekstra,prioritet) AS (
  SELECT 'S1'::text,'person'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person t WHERE t.id=p_person_id
  UNION ALL
  SELECT 'S2'::text,'person_external_id'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_external_id t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S3'::text,'family_member'::text,jsonb_build_object('family_id',t.family_id,'person_id',t.person_id,'rolle',t.rolle),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.family_member t WHERE t.person_id=p_person_id OR t.family_id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'S4'::text,'slaegtsnavn_karantaene'::text,jsonb_build_object('person_id',t.person_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.slaegtsnavn_karantaene t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S5'::text,'profiles'::text,jsonb_build_object('id',t.id),'nulstil'::text,'andres_ref'::text,'{}'::jsonb,0
    FROM public.profiles t WHERE t.reventlow_person_id=p_person_id
  UNION ALL
  SELECT 'S6'::text,'bookmark'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.bookmark t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S7'::text,'person_slaegt_membership'::text,jsonb_build_object('person_id',t.person_id,'slaegt_id',t.slaegt_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_slaegt_membership t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S8'::text,'person_lineage_membership'::text,jsonb_build_object('person_id',t.person_id,'lineage_id',t.lineage_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.person_lineage_membership t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S9'::text,'private.person_create_receipt'::text,jsonb_build_object('person_id',t.person_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.person_create_receipt t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S10'::text,'private.source_persona_identity'::text,jsonb_build_object('source_persona_id',t.source_persona_id,'canonical_person_id',t.canonical_person_id),'slet'::text,'hel_stroem'::text,jsonb_build_object('forrige_version',(SELECT max(e.version) FROM private.source_persona_identity_event e WHERE e.source_persona_id=t.source_persona_id)),0
    FROM private.source_persona_identity t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S11a'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'slet'::text,'hel_stroem'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_event t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S11b'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'slet'::text,'andres_ref'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_event t WHERE t.source_persona_id NOT IN (SELECT id FROM x) AND t.canonical_person_id=p_person_id
  UNION ALL
  SELECT 'S12'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.source_persona_identity_candidate t WHERE t.candidate_person_id=p_person_id
  UNION ALL
  SELECT 'S13'::text,'fact'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.fact t WHERE t.id IN (SELECT id FROM f)
  UNION ALL
  SELECT 'S13b'::text,'fact'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.fact t WHERE t.id IN (SELECT id FROM ff)
  UNION ALL
  -- Steder fase 3: koblingen til en navneform. navneform_id står i ekstra, så previewets hash binder (fact_id,
  -- navneform_id): en omkobling på samme faktum giver en ny hash.
  SELECT 'NY-F'::text,'fact_stedform'::text,jsonb_build_object('fact_id',t.fact_id),'slet'::text,'egen'::text,
      jsonb_build_object('navneform_id',t.navneform_id),0
    FROM public.fact_stedform t WHERE t.fact_id IN (SELECT id FROM fd)
  UNION ALL
  SELECT 'S19'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.relation t WHERE t.id IN (SELECT id FROM r) AND ((t.subjekt_type='fact' AND t.subjekt_id IN (SELECT id FROM f)) OR (t.objekt_type='fact' AND t.objekt_id IN (SELECT id FROM f)))
  UNION ALL
  SELECT 'S14'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,1
    FROM public.relation t WHERE t.id IN (SELECT id FROM r)
  UNION ALL
  SELECT 'S14b'::text,'relation'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.relation t WHERE t.id IN (SELECT id FROM rf)
  UNION ALL
  SELECT 'S15'::text,'assertion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.id IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S16'::text,'conclusion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.conclusion t WHERE (t.target_type='fact' AND t.target_id IN (SELECT id FROM fd)) OR (t.target_type='relation' AND t.target_id IN (SELECT id FROM rd))
  UNION ALL
  SELECT 'S17'::text,'citation'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.citation t WHERE t.assertion_id IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S18'::text,'note'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.note t WHERE t.id IN (SELECT id FROM nt)
  UNION ALL
  SELECT 'S20'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.objekt_type='person' AND t.objekt_id=p_person_id AND t.id NOT IN (SELECT id FROM a)
  UNION ALL
  SELECT 'NY-A'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.assertion t WHERE t.objekt_type='family' AND t.objekt_id IN (SELECT id FROM fam_del) AND t.id NOT IN (SELECT id FROM a)
  UNION ALL
  SELECT 'S21'::text,'narrative'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.narrative t WHERE t.id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S22'::text,'private.narrative_record_publication'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.narrative_record_publication t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S23'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.narrative_publication_event t WHERE t.narrative_id IN (SELECT id FROM n) AND EXISTS (SELECT 1 FROM public.narrative q WHERE q.id=t.narrative_id AND q.subjekt_type='person')
  UNION ALL
  SELECT 'S23'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM private.narrative_publication_event t WHERE t.narrative_id IN (SELECT id FROM n) AND EXISTS (SELECT 1 FROM public.narrative q WHERE q.id=t.narrative_id AND q.subjekt_type='family')
  UNION ALL
  SELECT 'S24'::text,'private.narrative_legacy_publication'::text,jsonb_build_object('legacy_publication_ref',t.legacy_publication_ref),'slet'::text,'egen'::text,jsonb_build_object('nulstil_latest_event_id',t.latest_event_id IS NOT NULL),0
    FROM private.narrative_legacy_publication t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S25'::text,'haendelse'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.haendelse t WHERE t.narrative_id IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S26'::text,'haendelse'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.haendelse t WHERE t.id IN (SELECT id FROM h) AND t.narrative_id NOT IN (SELECT id FROM n)
  UNION ALL
  SELECT 'S27'::text,'haendelse'::text,jsonb_build_object('id',t.id),'loesn'::text,'andres_ref'::text,jsonb_build_object('fact_id',t.fact_id IN (SELECT id FROM fd),'relation_id',t.relation_id IN (SELECT id FROM rd)),0
    FROM public.haendelse t WHERE t.id NOT IN (SELECT id FROM h) AND (t.fact_id IN (SELECT id FROM fd) OR t.relation_id IN (SELECT id FROM rd))
  UNION ALL
  SELECT 'S28'::text,'text_mention'::text,jsonb_build_object('kilde_type',t.kilde_type,'kilde_id',t.kilde_id,'maal_type',t.maal_type,'maal_id',t.maal_id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM public.text_mention t WHERE (t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n)) OR (t.kilde_type='note' AND t.kilde_id IN (SELECT id FROM nt))
  UNION ALL
  SELECT 'S30'::text,'story'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.story t WHERE t.id IN (SELECT id FROM s)
  UNION ALL
  SELECT 'S30'::text,'story_kilde'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.story_kilde t WHERE t.story_id IN (SELECT id FROM s)
  UNION ALL
  SELECT 'S31'::text,'story'::text,jsonb_build_object('id',t.id),'loesn'::text,'andres_ref'::text,jsonb_build_object('fact_id',t.fact_id IN (SELECT id FROM fd),'relation_id',t.relation_id IN (SELECT id FROM rd),'haendelse_id',t.haendelse_id IN (SELECT id FROM h)),0
    FROM public.story t WHERE t.id NOT IN (SELECT id FROM s) AND (t.fact_id IN (SELECT id FROM fd) OR t.relation_id IN (SELECT id FROM rd) OR t.haendelse_id IN (SELECT id FROM h))
  UNION ALL
  SELECT 'NY-B'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.feed_pin t WHERE t.kort_noegle IN (SELECT 'story:'||id FROM s UNION SELECT 'paadennedag:h:'||id FROM hvp) OR t.kort_noegle='dagensperson:'||p_person_id::text
  UNION ALL
  SELECT 'S32'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,1
    FROM public.feed_pin t WHERE t.kort_noegle ~ (SELECT rx FROM feed_rx) OR t.kort_noegle IN (SELECT 'story:'||id FROM s UNION SELECT 'arkiv:'||id FROM hvp UNION SELECT 'paadennedag:h:'||id FROM hvp UNION SELECT 'forbundet:'||id FROM fam_del)
  UNION ALL
  SELECT 'S33'::text,'entity_description'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.entity_description t WHERE t.id IN (SELECT id FROM ed)
  UNION ALL
  SELECT 'S33'::text,'private.entity_description_source'::text,jsonb_build_object('description_id',t.description_id,'source_record_id',t.source_record_id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.entity_description_source t WHERE t.description_id IN (SELECT id FROM ed)
  UNION ALL
  SELECT 'S34'::text,'suggestion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.suggestion t WHERE t.id IN (SELECT id FROM sg)
  UNION ALL
  SELECT 'S35'::text,'import_korrektion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.import_korrektion t WHERE EXISTS (SELECT 1 FROM pei WHERE import_key=t.import_key AND record_key=t.record_key)
  UNION ALL
  SELECT 'S36'::text,'paastand_korrektion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM public.paastand_korrektion t WHERE t.assertion_id::text IN (SELECT id FROM av)
  UNION ALL
  SELECT 'S37'::text,'media'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,jsonb_build_object('bucket',t.bucket,'storage_path',t.storage_path),0
    FROM public.media t WHERE t.id IN (SELECT id FROM md)
  UNION ALL
  SELECT 'S37'::text,'media_variant'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,jsonb_build_object('bucket',(SELECT m.bucket FROM public.media m WHERE m.id=t.media_id),'storage_path',t.storage_path),0
    FROM public.media_variant t WHERE t.media_id IN (SELECT id FROM md)
  UNION ALL
  SELECT 'NY-E'::text,'media'::text,jsonb_build_object('id',t.id),'skjul'::text,NULL::text,'{}'::jsonb,0
    FROM public.media t WHERE t.id IN (SELECT id FROM ms)
  UNION ALL
  SELECT 'S38'::text,'family'::text,jsonb_build_object('id',t.id),'slet'::text,'familie'::text,'{}'::jsonb,0
    FROM public.family t WHERE t.id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'S39a'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='S39a')
  UNION ALL
  SELECT 'Prom_egen_fam'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='Prom_egen_fam')
  UNION ALL
  SELECT 'L1b-prom-import-naer'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='L1b-prom-import-naer')
  UNION ALL
  SELECT 'L1b-prom-import-fam'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom WHERE sted='L1b-prom-import-fam')
  UNION ALL
  SELECT 'S39b'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.interpretation_promotion t WHERE t.id IN (SELECT id FROM prom_other)
  UNION ALL
  -- R39: behold andres promotion intakt; P må først slettes efter redaktionel rettelse.
  -- interpretation_party_current afgrænser til den gældende part, aldrig historiske partsrækker.
  SELECT 'S39f'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM prom_target t WHERE t.blok_naer AND NOT t.import_egen
  UNION ALL
  SELECT 'S40'::text,'private.legacy_placement_disposition'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.legacy_placement_disposition t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S41a'::text,'private.reimport_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_event t WHERE t.canonical_person_id=p_person_id
  UNION ALL
  SELECT 'S42'::text,'private.reimport_name_completion_result'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_name_completion_result t WHERE t.person_id=p_person_id
  UNION ALL
  SELECT 'S43a'::text,'private.reimport_case_event'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.reimport_case_event t WHERE t.action='record_assign' AND t.payload->>'target_person_id'=p_person_id::text
  UNION ALL
  SELECT 'S45a'::text,'private.identity_control_parent_card'::text,jsonb_build_object('id',t.id),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.identity_control_parent_card t WHERE t.counterpart_person_id=p_person_id
  UNION ALL
  SELECT 'M5'::text,'private.identity_control_parent_event'::text,jsonb_build_object('card_id',t.card_id,'seq',t.seq),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.identity_control_parent_event t WHERE t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE counterpart_person_id=p_person_id)
  UNION ALL
  SELECT 'S49a'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.relation_reopen t WHERE t.superseded_promotion_id IN (SELECT id FROM prom)
  UNION ALL
  SELECT 'S49b'::text,'private.text_revision_reconciliation'::text,jsonb_build_object('id',t.id),'slet'::text,'afledt'::text,'{}'::jsonb,0
    FROM private.text_revision_reconciliation t WHERE t.old_promotion_id IN (SELECT id FROM prom) OR t.new_promotion_id IN (SELECT id FROM prom) OR EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id=t.revision_batch_id AND e.element_id=t.revision_element_id AND e.canonical_person_id=p_person_id)
  UNION ALL
  SELECT 'S49d'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.relation_reopen t WHERE t.superseded_promotion_id NOT IN (SELECT id FROM prom) AND (t.from_family_id IN (SELECT id FROM fam_del) OR t.to_family_id IN (SELECT id FROM fam_del))
  UNION ALL
  SELECT 'S54'::text,'change_event'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_event t WHERE EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S55'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NOT NULL AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S52'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NULL AND t.subjekt_type='person' AND t.subjekt_id=p_person_id AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S53'::text,'change_set'::text,jsonb_build_object('id',t.id),'slet'::text,NULL::text,'{}'::jsonb,0
    FROM public.change_set t WHERE t.reverterer_id IS NULL AND NOT (coalesce(t.subjekt_type,'')='person' AND t.subjekt_id IS NOT DISTINCT FROM p_person_id) AND EXISTS (SELECT 1 FROM hist WHERE hist.tabel='change_set' AND hist.pk=jsonb_build_object('id',t.id))
  UNION ALL
  SELECT 'S11c'::text,'private.source_persona_identity_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.source_persona_identity_event t WHERE t.source_persona_id NOT IN (SELECT id FROM x) AND t.evidence->'same_individual_person_ids' @> to_jsonb(p_person_id)
  UNION ALL
  SELECT 'S23b'::text,'private.narrative_publication_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_publication_event t WHERE t.narrative_id NOT IN (SELECT id FROM n) AND (t.before_state::text ~ (SELECT rx FROM jrx) OR t.after_state::text ~ (SELECT rx FROM jrx))
  UNION ALL
  SELECT 'S23b'::text,'private.narrative_legacy_publication'::text,jsonb_build_object('legacy_publication_ref',t.legacy_publication_ref),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_legacy_publication t WHERE t.narrative_id NOT IN (SELECT id FROM n) AND t.baseline_state::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S32c'::text,'feed_pin'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.feed_pin t WHERE t.kort_noegle IN (SELECT 'forbundet:'||id FROM fam_keep)
  UNION ALL
  SELECT 'S34b'::text,'suggestion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.suggestion t WHERE t.id NOT IN (SELECT id FROM sg)
      AND (t.vaerdi ~ (SELECT rx FROM jrx) OR t.note ~ (SELECT rx FROM jrx)
        OR t.kilde_fritekst ~ (SELECT rx FROM jrx) OR t.payload::text ~ (SELECT rx FROM jrx))
  UNION ALL
  SELECT 'S38b'::text,'note'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.note t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text,'narrative'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.narrative t WHERE t.subjekt_type='family' AND t.subjekt_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S37b'::text,'media'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.media t WHERE t.id IN (SELECT id FROM media_ref) AND t.id NOT IN (SELECT id FROM md)
  UNION ALL
  SELECT 'S38b'::text,'family'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.family t WHERE t.id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S38b'::text,'assertion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.assertion t WHERE t.target_type='fact' AND t.target_id IN (SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S38b'::text,'citation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.citation t WHERE t.assertion_id IN (SELECT a.id FROM public.assertion a JOIN public.fact f ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT id FROM fam_keep))
  UNION ALL
  SELECT 'S39c'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.interpretation_promotion t WHERE t.target_type='family' AND t.target_id IN (SELECT id FROM fam_keep)
  UNION ALL
  SELECT 'S41b'::text,'private.reimport_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_event t WHERE (t.operation='activation' AND t.payload->'post_activation_receipts' ? p_person_id::text) OR (t.operation='publication_identity' AND t.payload->>'same_as_hint_person_id'=p_person_id::text)
  UNION ALL
  SELECT 'S43b'::text,'private.reimport_case_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_case_event t WHERE t.action='identity_different' AND t.payload->'person_ids' @> to_jsonb(p_person_id)
  UNION ALL
  SELECT 'S44a'::text,'private.reimport_authorization'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_authorization t WHERE EXISTS (SELECT 1 FROM private.reimport_event e WHERE e.batch_id IN (SELECT b.id FROM private.reimport_batch b WHERE b.authorization_id=t.id) AND e.canonical_person_id=p_person_id) OR t.authorized_elements::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S44b'::text,'private.reimport_case_authorization'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.reimport_case_authorization t WHERE t.authorized_elements::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S45b'::text,'private.identity_control_parent_card'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_parent_card t WHERE p_person_id=ANY(t.partner_ids) AND t.counterpart_person_id<>p_person_id
  UNION ALL
  SELECT 'S45b'::text,'private.identity_control_parent_event'::text,jsonb_build_object('card_id',t.card_id,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_parent_event t WHERE t.card_id IN (SELECT id FROM private.identity_control_parent_card WHERE p_person_id=ANY(partner_ids) AND counterpart_person_id<>p_person_id)
  UNION ALL
  SELECT 'S46'::text,'private.identity_control_sample'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_sample t WHERE EXISTS (SELECT 1 FROM private.source_persona_identity_candidate c WHERE c.candidate_person_id=p_person_id AND (t.expected=c.id::text OR (jsonb_typeof(t.mapping)='object' AND EXISTS (SELECT 1 FROM jsonb_each_text(t.mapping) m WHERE m.value=c.id::text))))
  UNION ALL
  SELECT 'S48'::text,'private.interpretation_promotion'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.interpretation_promotion t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S48'::text,'private.relation_classification_event'::text,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.relation_classification_event t WHERE t.evidence->>'family_id' IN (SELECT id::text FROM fam)
  UNION ALL
  SELECT 'S48'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.source_persona_identity_candidate t WHERE t.source_persona_id IN (SELECT id FROM family_context_matches)
  UNION ALL
  SELECT 'S49c'::text,'private.marriage_ordinal_correction'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.marriage_ordinal_correction t WHERE t.family_id IN (SELECT id FROM fam)
  UNION ALL
  SELECT 'S50'::text,'private.narrative_record_cutover_receipt'::text,jsonb_build_object('nonce',t.nonce),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.narrative_record_cutover_receipt t WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(t.result->'record_events','[]')) e WHERE e->>'narrative_id' IN (SELECT id::text FROM n))
  UNION ALL
  SELECT 'S57'::text,'change_event'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.change_event t WHERE EXISTS (SELECT 1 FROM public.change_event e JOIN hist ON hist.tabel='change_event' AND hist.pk=jsonb_build_object('id',e.id) WHERE e.change_set_id=t.change_set_id)
  UNION ALL
  SELECT 'S52b'::text,'change_set'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM public.change_set t WHERE t.subjekt_type='person' AND t.subjekt_id=p_person_id
  UNION ALL
  SELECT 'NY-C'::text,'private.identity_control_exclusion'::text,jsonb_build_object('control_run_id',t.control_run_id,'source_persona_id',t.source_persona_id),'bevar_andres'::text,NULL::text,'{}'::jsonb,10
    FROM private.identity_control_exclusion t WHERE t.source_persona_id IN (SELECT id FROM x)
  UNION ALL
  SELECT 'S58'::text,'private.interpretation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.interpretation t WHERE t.value::text ~ (SELECT rx FROM jrx) OR t.decision_evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_persona_identity_candidate'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_persona_identity_candidate t WHERE t.basis::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.relation_reopen'::text,jsonb_build_object('to_interpretation_id',t.to_interpretation_id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.relation_reopen t WHERE t.context::text ~ (SELECT rx FROM jrx) OR t.note::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.text_revision_reconciliation'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.text_revision_reconciliation t WHERE t.context::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.relation_classification_event'::text,jsonb_build_object('interpretation_key',t.interpretation_key,'seq',t.seq),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.relation_classification_event t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.marriage_ordinal_correction'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.marriage_ordinal_correction t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.legacy_placement_disposition'::text,jsonb_build_object('person_id',t.person_id,'source_id',t.source_id,'version',t.version),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.legacy_placement_disposition t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_record_placement_decision'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_record_placement_decision t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S58'::text,'private.source_persona_placement_decision'::text,jsonb_build_object('id',t.id),'bevar_andres'::text,NULL::text,'{}'::jsonb,20
    FROM private.source_persona_placement_decision t WHERE t.evidence::text ~ (SELECT rx FROM jrx)
  UNION ALL
  SELECT 'S29'::text,'narrative'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.narrative t WHERE (t.id IN (SELECT id FROM n)) IS NOT TRUE AND (t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'note'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.note t WHERE (t.id IN (SELECT id FROM nt)) IS NOT TRUE AND (t.indhold::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'story'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.story t WHERE (t.id IN (SELECT id FROM s)) IS NOT TRUE AND (t.titel::text ~ (SELECT rx FROM token_rx) OR t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'entity_description'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.entity_description t WHERE (t.id IN (SELECT id FROM ed)) IS NOT TRUE AND (t.tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'haendelse'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.haendelse t WHERE (t.id IN (SELECT id FROM h)) IS NOT TRUE AND (t.klausul::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S34b'::text,'suggestion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.suggestion t WHERE t.id NOT IN (SELECT id FROM sg) AND (t.vaerdi::text ~ (SELECT rx FROM token_rx) OR t.note::text ~ (SELECT rx FROM token_rx) OR t.kilde_fritekst::text ~ (SELECT rx FROM token_rx) OR t.payload::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'assertion'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.assertion t WHERE (t.id IN (SELECT id FROM a)) IS NOT TRUE AND (t.vaerdi_tekst::text ~ (SELECT rx FROM token_rx) OR t.date_raw::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'citation'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.citation t WHERE (t.assertion_id IN (SELECT id FROM a)) IS NOT TRUE AND (t.citat_tekst::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'media'::text,jsonb_build_object('id',t.id),'blokér'::text,NULL::text,'{}'::jsonb,2
    FROM public.media t WHERE (t.id IN (SELECT id FROM md)) IS NOT TRUE AND (t.titel::text ~ (SELECT rx FROM token_rx))
  UNION ALL
  SELECT 'S29'::text,'text_mention'::text,jsonb_build_object('kilde_type',t.kilde_type,'kilde_id',t.kilde_id,'maal_type',t.maal_type,'maal_id',t.maal_id),'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM public.text_mention t WHERE ((t.maal_type='person' AND t.maal_id=p_person_id) OR (t.maal_type='family' AND t.maal_id IN (SELECT id FROM fam_del)) OR (t.maal_type='media' AND t.maal_id IN (SELECT id FROM md))) AND ((t.kilde_type='narrative' AND t.kilde_id IN (SELECT id FROM n)) OR (t.kilde_type='note' AND t.kilde_id IN (SELECT id FROM nt))) IS NOT TRUE
  UNION ALL
  SELECT 'L1b-disposition'::text,'private.creation_import_disposition'::text,jsonb_build_object('id',d.id),
         'nulstil'::text,'egen'::text,'{}'::jsonb,0
    FROM private.creation_import_disposition d WHERE d.person_id=p_person_id
  UNION ALL
  -- Task 4 / 16b (B55): en forberedt køpost for den udskudte partner og importens egne familier, der ville blive slettet (family_id-FK),
  -- blokerer; en skrevet eller fjernet række for partneren får sin person_id nulstillet.
  SELECT 'L1b-udskudt'::text,'private.creation_import_udskudt'::text,jsonb_build_object('id',u.id),
         'blokér'::text,NULL::text,'{}'::jsonb,0
    FROM private.creation_import_udskudt u
   WHERE (u.person_id=p_person_id AND u.status='forberedt') OR u.family_id IN (SELECT id FROM fam_del)
  UNION ALL
  SELECT 'L1b-udskudt'::text,'private.creation_import_udskudt'::text,jsonb_build_object('id',u.id),
         'nulstil'::text,'egen'::text,'{}'::jsonb,0
    FROM private.creation_import_udskudt u WHERE u.person_id=p_person_id AND u.status<>'forberedt'
  UNION ALL
  SELECT 'L1b-fortrydelse'::text,'private.creation_import_fortrydelse_raekke'::text,
         jsonb_build_object('fortrydelse_id',f.fortrydelse_id,'tabel',f.tabel,'pk',f.pk),'slet'::text,'egen'::text,'{}'::jsonb,0
    FROM private.creation_import_fortrydelse_raekke f WHERE f.person_ids @> ARRAY[p_person_id]
  ), chosen AS (
    -- Én fysisk række, én handling. Blokér vinder altid (en løsnet/bevaret række med dødt link skal stoppe sletningen);
    -- derefter prioritet: S19/NY-B er delmængder; slet vinder over bevar_andres.
    -- S24's mellem-UPDATE er en udførelsesdetalje i ekstra, ikke en anden manifest-/facitrække.
    SELECT DISTINCT ON (tabel,pk) * FROM raw ORDER BY tabel,pk,(handling='blokér') DESC,prioritet,sted COLLATE "C"
  )
SELECT c.sted,c.tabel,c.pk,c.handling,c.grund,i.fase,c.ekstra FROM chosen c
JOIN private.person_purge_inventar() i ON (i.sted,i.tabel,i.handling)=(c.sted,c.tabel,c.handling)
  AND i.grund IS NOT DISTINCT FROM c.grund
$purge_plan$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin_vielse(
  p_import private.creation_import,p_batch private.reimport_batch,p_noegle text,p_payload jsonb
) RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,public,private SET DateStyle='ISO, YMD' AS $tillaeg_trin_vielse$
DECLARE
  v_bevis private.tillaeg_udgivelse:=private.tillaeg_bevis(p_import.id,'udgiv');
  v_config jsonb:=private.import_tillaeg_config(p_import.id);
  v_forslag private.interpretation%ROWTYPE;
  v_batches uuid[];
  v_grundlag uuid;
  v_forslagsejer uuid;
  v_felter constant text[]:=ARRAY['family_id','bevis','dato','sted_id'];
  v_datofelter constant text[]:=ARRAY['char_from','char_to','date_min','date_max','date_qualifier','date_certainty','date_regel'];
  v_uuid constant text:='^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$';
  v_parbevis jsonb;
  v_dato jsonb;
  v_familie bigint;
  v_sted bigint;
  v_person bigint;
  v_aegtefaelle bigint;
  v_familietilstand jsonb;
  v_familier bigint[];
  v_persongruppe bigint[];
  v_aegtefaellegruppe bigint[];
  v_post uuid[];
  v_disposition text;
  v_raw text;
  v_dato_raw text;
  v_min date;
  v_max date;
  v_side integer;
  v_citat text;
  v_faktatype text;
  v_regelnoegle text;
  v_regelversion integer;
  v_personer_foer jsonb;
  v_fact bigint;
  v_assertion bigint;
  v_citation bigint;
  v_promotion uuid;
  v_conclusion bigint;
BEGIN
  IF (p_noegle ~ v_uuid) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;
  SELECT * INTO v_forslag FROM private.interpretation_current WHERE interpretation_key=p_noegle::uuid;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_NOEGLE_UKENDT'; END IF;

  IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'TILLAEG_VIELSE_PAYLOAD_UGYLDIG'; END IF;
  v_parbevis:=p_payload->'bevis';
  v_dato:=p_payload->'dato';
  IF p_payload-v_felter IS DISTINCT FROM '{}' OR (p_payload ?& v_felter) IS NOT TRUE
     OR EXISTS (
       SELECT 1 FROM unnest(ARRAY['family_id','sted_id']) k
       WHERE (k='family_id' OR p_payload->k IS DISTINCT FROM 'null')
         AND (jsonb_typeof(p_payload->k)='number' AND p_payload->>k ~ '^-?[0-9]+$'
              AND pg_input_is_valid(p_payload->>k,'bigint')) IS NOT TRUE
     )
     OR (CASE jsonb_typeof(v_parbevis) WHEN 'object' THEN
       CASE v_parbevis->>'art'
         WHEN 'persona' THEN v_parbevis-ARRAY['art','persona_id'] IS DISTINCT FROM '{}'
           OR (jsonb_typeof(v_parbevis->'persona_id')='string' AND v_parbevis->>'persona_id' ~ v_uuid) IS NOT TRUE
         WHEN 'familiebinding' THEN v_parbevis-ARRAY['art','promotion_id','persona_id'] IS DISTINCT FROM '{}'
           OR (jsonb_typeof(v_parbevis->'promotion_id')='string' AND v_parbevis->>'promotion_id' ~ v_uuid) IS NOT TRUE
           OR (jsonb_typeof(v_parbevis->'persona_id')='string' AND v_parbevis->>'persona_id' ~ v_uuid) IS NOT TRUE
         ELSE true END
       ELSE true END)
     OR (CASE jsonb_typeof(v_dato)
       WHEN 'null' THEN false
       WHEN 'object' THEN v_dato-v_datofelter IS DISTINCT FROM '{}' OR (v_dato ?& v_datofelter) IS NOT TRUE
       ELSE true END) THEN
    RAISE EXCEPTION 'TILLAEG_VIELSE_PAYLOAD_UGYLDIG';
  END IF;
  v_familie:=(p_payload->>'family_id')::bigint;
  v_sted:=(p_payload->>'sted_id')::bigint;

  SELECT g.s3_batch_ids INTO v_batches FROM private.creation_import_godkendelse g
  WHERE g.import_id=p_import.id AND g.koersel=p_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;
  -- Som i godkendelsestrinnet: med ny bogtekst er forslagene tillæggets egne, ellers grundlagets.
  v_forslagsejer:=p_import.id;
  IF v_config->>'grundlag' IS NOT NULL THEN
    SELECT i.id INTO v_grundlag FROM private.creation_import i
    WHERE i.import_key=v_config->>'grundlag' AND i.source_id=p_import.source_id;
    IF v_config->>'bogtekst' IS DISTINCT FROM 'ny' THEN v_forslagsejer:=v_grundlag; END IF;
  END IF;
  -- Første version udpeger forslagets skrivelinje også efter accept og genåbning.
  IF v_forslag.source_id IS DISTINCT FROM p_import.source_id
     OR (v_config->'praedikater' ? v_forslag.predicate) IS NOT TRUE
     OR NOT EXISTS (
       SELECT 1 FROM private.interpretation z
       JOIN private.creation_import_write w ON w.import_id=v_forslagsejer AND w.tabel='private.interpretation'
         AND w.pk=jsonb_build_object('id',z.id) AND w.op='INSERT' AND w.batch_id=ANY(v_batches)
       WHERE z.interpretation_key=v_forslag.interpretation_key AND z.version=1 AND z.source_id=p_import.source_id
         AND z.status IN ('proposed','unresolved')
     ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_FREMMED'; END IF;
  IF (v_bevis.maal->'fortolkninger' ? p_noegle) IS NOT TRUE
     OR (v_bevis.maal->'familier' @> jsonb_build_array(v_familie)) IS NOT TRUE THEN
    RAISE EXCEPTION 'TILLAEG_UDEN_FOR_MAAL';
  END IF;

  SELECT d.vaerdi->>'grund' INTO v_disposition FROM private.creation_import_disposition d
  WHERE d.import_id=p_import.id AND d.koersel=p_import.koersel AND d.art='forslag'
    AND d.noegle=private.import_vielse_noegle(v_forslag.id);
  IF v_disposition='afvist' OR v_forslag.status='rejected' THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_AFVIST'; END IF;
  IF v_disposition IS NOT NULL OR EXISTS (
    SELECT 1 FROM private.interpretation_promotion p
    WHERE p.interpretation_id=v_forslag.id AND p.target_type='assertion'
      AND private.assertion_binding_current(p.id)
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_DAEKKET'; END IF;
  IF v_forslag.status IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id=c.batch_id
    WHERE c.import_id=p_import.id AND c.koersel=p_import.koersel AND c.begin_xid=v_bevis.xid
      AND e.element_id='tillaeg:accept:'||p_noegle AND e.operation='tillaeg' AND e.payload->>'trin'='accept'
      AND e.payload#>'{result_receipt,interpretation_id}'=to_jsonb(v_forslag.id)
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_IKKE_ACCEPTERET'; END IF;

  -- Den primære omtale udpeger bogposten. Støtte fra andre poster kan ikke bruges til hverken dato eller sidetal.
  SELECT ARRAY(
    SELECT DISTINCT r.id FROM private.source_persona_mention pm
    JOIN private.source_mention m ON m.id=pm.mention_id
    JOIN private.source_observation o ON o.id=m.observation_id
    JOIN LATERAL (
      SELECT a.source_record_id FROM private.source_record_anchor_current a
      WHERE a.occurrence_id=o.occurrence_id AND a.decision_status='accepted' OFFSET 0
    ) a ON true
    JOIN private.source_record r ON r.id=a.source_record_id AND r.source_id=p_import.source_id
    WHERE pm.persona_id=v_forslag.source_persona_id AND pm.mention_role='primary'
  ) INTO v_post;
  IF cardinality(v_post) IS DISTINCT FROM 1 OR EXISTS (
    SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
    WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' AND (
      SELECT a.decision_status FROM private.source_record_anchor_event a
      WHERE a.source_record_id=v_post[1] AND a.occurrence_id=o.occurrence_id ORDER BY a.version DESC LIMIT 1
    ) IS DISTINCT FROM 'accepted'
  ) THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_FREMMED'; END IF;

  SELECT i.canonical_person_id INTO v_person
  FROM private.source_persona s JOIN private.source_persona_identity i ON i.source_persona_id=s.id
  WHERE s.id=v_forslag.source_persona_id AND s.source_id=p_import.source_id AND i.decision_status='accepted';
  IF v_person IS NULL THEN RAISE EXCEPTION 'TILLAEG_PERSON_AFVIGER'; END IF;
  PERFORM private.tillaeg_person_ok(p_import.id,v_person);

  IF v_parbevis->>'art'='persona' THEN
    SELECT i.canonical_person_id INTO v_aegtefaelle
    FROM private.source_persona s JOIN private.source_persona_identity i ON i.source_persona_id=s.id
    WHERE s.id=(v_parbevis->>'persona_id')::uuid AND s.source_id=p_import.source_id AND i.decision_status='accepted';
  ELSE
    -- En gammel familiebinding skal være grundlagets egen, og dens gemte tilstand skal stadig gælde.
    SELECT st.tilstand INTO v_familietilstand
    FROM private.interpretation_promotion p
    JOIN private.interpretation q ON q.id=p.interpretation_id
    CROSS JOIN LATERAL (
      SELECT i.id,i.status FROM private.interpretation i
      WHERE i.interpretation_key=q.interpretation_key ORDER BY i.version DESC LIMIT 1
    ) cur
    JOIN private.interpretation_promotion_rule r ON (r.rule_key,r.rule_version)=(p.rule_key,p.rule_version)
    CROSS JOIN LATERAL (SELECT private.relation_binding_state(q.id) AS tilstand OFFSET 0) st
    WHERE p.id=(v_parbevis->>'promotion_id')::uuid AND p.target_type='family' AND p.target_id=v_familie
      AND q.source_id=p_import.source_id AND q.predicate='relation.marriage' AND cur.id=q.id AND cur.status='accepted'
      AND r.rule_mode='structural_family' AND st.tilstand#>>'{family,family_id}'=v_familie::text
      AND private.reimport_canonical_json_sha256(st.tilstand)=p.evidence->>'state_sha256'
      AND EXISTS (
        SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_grundlag
          AND w.tabel='private.interpretation_promotion' AND w.pk=jsonb_build_object('id',p.id) AND w.op='INSERT'
      );
    -- Pakken nævner altid den anden parts persona: kun gennem den dækkes datoen i den gemte godkendelse, når den part slettes (bogtekst_element_noegler).
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_familietilstand->'parties') x WHERE x->'canonical_person_id'=to_jsonb(v_person)) THEN
      SELECT (x->>'canonical_person_id')::bigint INTO v_aegtefaelle FROM jsonb_array_elements(v_familietilstand->'parties') x
      WHERE x->'canonical_person_id' IS DISTINCT FROM to_jsonb(v_person) AND x->'source_persona_id'=v_parbevis->'persona_id';
    END IF;
  END IF;
  IF v_aegtefaelle IS NULL OR v_aegtefaelle IS NOT DISTINCT FROM v_person THEN RAISE EXCEPTION 'TILLAEG_VIELSE_FAMILIE'; END IF;
  PERFORM private.tillaeg_person_ok(p_import.id,v_aegtefaelle);

  -- Søg også uden for målet. De to personlåse beskytter mod nye medlemsrækker via deres fremmednøgler.
  SELECT ARRAY(
    SELECT a.family_id FROM public.family_member a
    JOIN public.family_member b ON b.family_id=a.family_id AND b.person_id=v_aegtefaelle AND b.rolle='partner'
    WHERE a.person_id=v_person AND a.rolle='partner' LIMIT 2
  ) INTO v_familier;
  IF v_familier IS DISTINCT FROM ARRAY[v_familie]
     OR NOT EXISTS (SELECT 1 FROM public.family f WHERE f.id=v_familie)
     OR EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id=v_familie AND m.rolle='partner'
                  AND m.person_id IS DISTINCT FROM v_person AND m.person_id IS DISTINCT FROM v_aegtefaelle) THEN
    RAISE EXCEPTION 'TILLAEG_VIELSE_FAMILIE';
  END IF;

  v_faktatype:=CASE v_forslag.predicate WHEN 'event.marriage' THEN 'vielse' WHEN 'event.divorce' THEN 'skilsmisse' ELSE NULL END;
  v_regelnoegle:=CASE v_forslag.predicate WHEN 'event.marriage' THEN 'event-marriage-v1' WHEN 'event.divorce' THEN 'event-divorce-v1' ELSE NULL END;
  SELECT r.rule_version INTO v_regelversion FROM private.interpretation_promotion_rule_current r
  WHERE r.rule_key=v_regelnoegle AND r.predicate=v_forslag.predicate AND r.interpretation_kind=v_forslag.interpretation_kind
    AND r.status='active' AND r.rule_mode='family_event' AND r.target_type='assertion'
    AND r.value_kind='date_span' AND r.expected_fact_type=v_faktatype;
  IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_VIELSE_REGEL'; END IF;
  -- En dublet (samme_som) er den samme person: står hændelsen på en familie mellem de to parters grupper, er den skrevet i forvejen.
  v_persongruppe:=ARRAY(SELECT g.pid FROM public._samme_som_gruppe(v_person) g);
  v_aegtefaellegruppe:=ARRAY(SELECT g.pid FROM public._samme_som_gruppe(v_aegtefaelle) g);
  IF EXISTS (
    SELECT 1 FROM public.family_member a
    JOIN public.family_member b ON b.family_id=a.family_id AND b.rolle='partner' AND b.person_id=ANY(v_aegtefaellegruppe)
    JOIN public.fact f ON f.subjekt_type='family' AND f.subjekt_id=a.family_id AND f.faktatype=v_faktatype
    WHERE a.rolle='partner' AND a.person_id=ANY(v_persongruppe)
  ) THEN
    RAISE EXCEPTION 'TILLAEG_FAKTUM_FINDES';
  END IF;
  IF v_dato='null' AND v_sted IS NULL THEN RAISE EXCEPTION 'TILLAEG_VIELSE_TOM'; END IF;
  IF v_sted IS NOT NULL AND ((v_bevis.maal->'steder' @> jsonb_build_array(v_sted)) IS NOT TRUE
     OR NOT EXISTS (SELECT 1 FROM public.place x WHERE x.id=v_sted)) THEN
    RAISE EXCEPTION 'TILLAEG_STED_UKENDT';
  END IF;

  v_raw:=v_forslag.value->>'raw';
  IF jsonb_typeof(v_forslag.value->'raw') IS DISTINCT FROM 'string' OR length(v_raw)>512 THEN
    RAISE EXCEPTION 'TILLAEG_VIELSE_VAERDI';
  END IF;
  IF v_dato IS DISTINCT FROM 'null' THEN
    IF EXISTS (
      SELECT 1 FROM unnest(ARRAY['char_from','char_to']) k
      WHERE (jsonb_typeof(v_dato->k)='number' AND v_dato->>k ~ '^[0-9]+$' AND pg_input_is_valid(v_dato->>k,'integer')) IS NOT TRUE
    ) OR EXISTS (
      SELECT 1 FROM unnest(ARRAY['date_min','date_max']) k
      WHERE v_dato->k IS DISTINCT FROM 'null'
        AND (jsonb_typeof(v_dato->k)='string' AND v_dato->>k ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
             AND pg_input_is_valid(v_dato->>k,'date')) IS NOT TRUE
    ) OR v_dato->'date_regel' IS DISTINCT FROM '"datolaesning-v1"'
      OR (v_dato->'date_qualifier' IS DISTINCT FROM 'null'
          AND (v_dato->>'date_qualifier'=ANY(ARRAY['exact','before','after','between','about'])) IS NOT TRUE)
      OR (v_dato->'date_certainty' IS DISTINCT FROM 'null'
          AND (v_dato->>'date_certainty'=ANY(ARRAY['certain','uncertain','ambiguous'])) IS NOT TRUE) THEN
      RAISE EXCEPTION 'TILLAEG_VIELSE_DATO_UGYLDIG';
    END IF;
    v_min:=(v_dato->>'date_min')::date;
    v_max:=(v_dato->>'date_max')::date;
    IF (v_min IS NULL AND v_max IS NULL) OR v_min>v_max THEN RAISE EXCEPTION 'TILLAEG_VIELSE_DATO_UGYLDIG'; END IF;
    BEGIN
      v_dato_raw:=private.tillaeg_udsnit(v_raw,(v_dato->>'char_from')::integer,(v_dato->>'char_to')::integer);
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM IS DISTINCT FROM 'TILLAEG_UDSNIT_UGYLDIG' THEN RAISE; END IF;
      RAISE EXCEPTION 'TILLAEG_VIELSE_DATO_UGYLDIG';
    END;
    IF private.er_kun_dato(v_dato_raw) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_VIELSE_DATO_UGYLDIG'; END IF;
  END IF;
  IF strpos(v_raw,'█')>0 THEN RAISE EXCEPTION 'TILLAEG_FORSLAG_DAEKKET'; END IF;

  SELECT o.page_from INTO v_side FROM private.interpretation_observation io
  JOIN private.source_observation o ON o.id=io.observation_id
  WHERE io.interpretation_id=v_forslag.id AND io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1;
  SELECT replace(nullif(w.writer_config->>'citation_label_template',''),'{page_from}',v_side::text) INTO v_citat
  FROM private.reimport_writer_profile w
  WHERE (w.source_id,w.profile_id,w.profile_sha256)=(p_batch.source_id,p_batch.profile_id,p_batch.profile_sha256);
  IF v_citat IS NULL THEN RAISE EXCEPTION 'TILLAEG_CITAT_TEKST'; END IF;

  -- Familiens konklusion er en kilde til begge partneres visning_floruit (invariant 4). Alt andet på de to rækker skal stå urørt.
  SELECT jsonb_agg(to_jsonb(p)-'visning_floruit' ORDER BY p.id) INTO v_personer_foer
  FROM public.person p WHERE p.id=ANY(ARRAY[v_person,v_aegtefaelle]);
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id)
  VALUES ('family',v_familie,v_faktatype,v_sted) RETURNING id INTO v_fact;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,objekt_type,objekt_id,date_raw,date_min,date_max,date_qualifier,date_certainty,calendar,uforanderlig)
  VALUES ('fact',v_fact,NULL,NULL,NULL,v_dato_raw,v_min,v_max,v_dato->>'date_qualifier',v_dato->>'date_certainty',NULL,true)
  RETURNING id INTO v_assertion;
  INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,citat_dato,kvalitet)
  VALUES (v_assertion,p_import.source_id,v_side::text,v_citat,NULL,NULL) RETURNING id INTO v_citation;
  INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
  VALUES (v_forslag.id,v_regelnoegle,v_regelversion,'assertion',v_assertion,
    jsonb_build_object('operation','tillaeg','batch_id',p_batch.id),auth.uid(),auth.uid()::text)
  RETURNING id INTO v_promotion;
  INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
  VALUES ('fact',v_fact,v_assertion,'afklaret',NULL,NULL) RETURNING id INTO v_conclusion;
  IF v_personer_foer IS DISTINCT FROM (
    SELECT jsonb_agg(to_jsonb(p)-'visning_floruit' ORDER BY p.id) FROM public.person p WHERE p.id=ANY(ARRAY[v_person,v_aegtefaelle])
  ) THEN RAISE EXCEPTION 'TILLAEG_PERSON_AENDRET'; END IF;
  IF private.family_event_binding_ok(v_promotion) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_BINDING'; END IF;

  RETURN jsonb_build_object('status','skrevet','family_id',v_familie,'fact_id',v_fact,'assertion_id',v_assertion,
    'citation_id',v_citation,'promotion_id',v_promotion,'conclusion_id',v_conclusion,'sted_id',v_sted);
END $tillaeg_trin_vielse$;
CREATE OR REPLACE FUNCTION private.tillaeg_trin()
RETURNS TABLE(trin text,nr integer,funktion regprocedure,tabeller text[]) LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $tillaeg_trin$
  VALUES
    ('godkendelse',1,'private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['private.creation_import_godkendelse','private.creation_import_disposition']),
    ('person',2,'private.tillaeg_trin_person(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['private.source_persona_identity','private.source_persona_identity_event']),
    ('accept',3,'private.tillaeg_trin_accept(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['private.interpretation','private.interpretation_observation']),
    ('faktum',4,'private.tillaeg_trin_faktum(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['fact','assertion','citation','conclusion','private.interpretation_promotion']),
    ('vielse',5,'private.tillaeg_trin_vielse(private.creation_import,private.reimport_batch,text,jsonb)'::regprocedure,
     ARRAY['fact','assertion','citation','conclusion','private.interpretation_promotion'])
$tillaeg_trin$;
-- SYNK SLUT gamle kroppe

-- Tabellerne låses herfra og til COMMIT, kun mod skrivning. Sporene søges efter låsen, så ingen kan nå at skrive en ny person imellem.
DO $tn_fortryd_laas$
BEGIN
  IF to_regprocedure('private.tillaeg_ny(uuid,text)') IS NULL THEN RETURN; END IF;   -- blokken er allerede væk
  LOCK TABLE private.creation_import, private.creation_import_batch, private.creation_import_disposition, private.creation_import_write, private.reimport_authorization,
    private.reimport_batch, private.reimport_event, private.source_persona_identity, private.source_persona_identity_event IN SHARE ROW EXCLUSIVE MODE;
END
$tn_fortryd_laas$;
DO $tn_fortryd_brugt$
DECLARE v text;
BEGIN
  SELECT string_agg(s.navn || ' ' || s.antal, ', ' ORDER BY s.nr) INTO v FROM (
    -- Kortet på en ny person. Felterne bliver på kortet, når tillægget fortrydes, og når personen slettes helt; kun id'erne tages ud. Ordet ny_person i grundlaget er
    -- ikke nok: det har en almindelig bogs kort også.
    SELECT 1 AS nr, 'kort' AS navn, count(*) AS antal FROM private.creation_import_disposition WHERE art = 'identitet' AND vaerdi ?| ARRAY['foraeldre', 'familie']
    UNION ALL
    -- En godkendelse, der nævner en ny, også en, der ikke er brugt.
    SELECT 2, 'godkendelse', count(*) FROM private.reimport_authorization a WHERE a.expected_counts ? 'tillaeg' AND EXISTS (
      SELECT 1 FROM jsonb_each(a.authorized_elements) e WHERE e.key ~ '^tillaeg:(ny_person|ny_familie|nyt_barn):' OR (e.key LIKE 'tillaeg:godkendelse:%' AND jsonb_path_exists(e.value, '$.nye[*]')))
    UNION ALL
    SELECT 3, 'trin', count(*) FROM private.reimport_event WHERE operation = 'tillaeg' AND payload->>'trin' IN ('ny_person', 'ny_familie', 'nyt_barn')
    UNION ALL
    SELECT 4, 'kobling', (SELECT count(*) FROM private.source_persona_identity WHERE evidence->>'rule' = 'tillaeg-ny-person-v1')
      + (SELECT count(*) FROM private.source_persona_identity_event WHERE evidence->>'rule' = 'tillaeg-ny-person-v1')
    UNION ALL
    -- En person, en familie eller et bånd, som et tillæg har skrevet. En bog skriver dem også, men uden tillæggets mærke på kørslen.
    SELECT 5, 'skrevet', count(*) FROM private.creation_import_write w JOIN private.reimport_batch b ON b.id = w.batch_id
     WHERE b.expected_counts ? 'tillaeg' AND w.op = 'INSERT' AND w.tabel IN ('person', 'family', 'family_member', 'person_slaegt_membership', 'person_lineage_membership')
  ) s WHERE s.antal > 0;
  IF v IS NOT NULL THEN
    RAISE EXCEPTION 'TN_FORTRYD_BRUGT: %', v USING ERRCODE = '55000', DETAIL = 'der findes spor af en ny person i et tillæg; blokken kan ikke rulles tilbage';
  END IF;
  -- Som i før-kontrollen.
  SELECT string_agg(i.id::text, ', ' ORDER BY i.id) INTO v FROM private.creation_import i WHERE private.bogtekst_import_aaben(i.id)
      OR EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE c.import_id = i.id AND b.status = 'open');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TN_FORTRYD_IMPORT: %', v USING ERRCODE = '55000'; END IF;
END
$tn_fortryd_brugt$;

-- Kernens kroppe ovenfor kalder ingen af dem, og ingen tabel, regel eller trigger bruger dem.
-- SYNK nye funktioner
DROP FUNCTION IF EXISTS private.person_purge_naevner(jsonb,bigint,text[],text);
DROP FUNCTION IF EXISTS private.person_purge_navnesoegning(bigint);
DROP FUNCTION IF EXISTS private.person_purge_vielser(bigint);
DROP FUNCTION IF EXISTS private.tillaeg_beslaegtet(uuid,jsonb,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_dato(text);
DROP FUNCTION IF EXISTS private.tillaeg_er_dublet(bigint);
DROP FUNCTION IF EXISTS private.tillaeg_familie(uuid,text);
DROP FUNCTION IF EXISTS private.tillaeg_foraeldre(uuid,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_har_navn(text);
DROP FUNCTION IF EXISTS private.tillaeg_henvisning_ok(jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_hoved(jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_kandidat_summer(uuid,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_kort_med(bigint[],bigint[]);
DROP FUNCTION IF EXISTS private.tillaeg_kort_rens(jsonb,bigint[],bigint[]);
DROP FUNCTION IF EXISTS private.tillaeg_ligner(uuid,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_navneled(text);
DROP FUNCTION IF EXISTS private.tillaeg_ny(uuid,text);
DROP FUNCTION IF EXISTS private.tillaeg_ny_kort(private.creation_import,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_ny_person_ok(uuid,uuid,bigint);
DROP FUNCTION IF EXISTS private.tillaeg_nye_kontrol(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_nye_ok(jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_nye_raekker(uuid);
DROP FUNCTION IF EXISTS private.tillaeg_oploes(uuid,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_ny_familie(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_ny_person(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS private.tillaeg_trin_nyt_barn(private.creation_import,private.reimport_batch,text,jsonb);
DROP FUNCTION IF EXISTS public.red_luk_import_vindue_nu(uuid,text,integer);
-- SYNK SLUT nye funktioner

SET LOCAL client_min_messages TO DEFAULT;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
