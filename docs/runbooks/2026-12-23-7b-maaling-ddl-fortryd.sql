-- 7b efter målekørslen: FORTRYD DDL-blokken `import-maaling` (db-migrations.sql). Bringer kataloget tilbage til prods stand efter PR #858 (§111):
-- private.assertion_binding_current(uuid), private.foraeldre_par_vaerdi_ok(jsonb) og public.red_apply_reimport_family_create(uuid,text,jsonb) får
-- basens kroppe (ordret fra 754e3763), og private.boerneklausul_observation droppes. CREATE OR REPLACE bevarer ejer og rettigheder.
--
-- Rører ingen data. Færdige importer kan stå: ingen CHECK, trigger eller læser bruger de to importregler, og familiernes fortolkninger er gyldige
-- med begge kroppe. En ÅBEN import kan ikke: dens godkendte par med sex null bliver ugyldige for basens krop (FAMILY_CREATE_PAR_MANGLER), og basens
-- opslag finder ingen klausul. Filen afviser derfor, så længe en import er forberedt eller delvist skrevet; gør den færdig, eller fortryd den først.
--
-- RÆKKEFØLGE: denne fil køres FØR 2026-12-20-7b-l1b-rester-ddl-fortryd.sql og 2026-12-20-7b-l1b-import-ddl-fortryd.sql. Den sidste pinner basens krop af
-- foraeldre_par_vaerdi_ok og red_apply_reimport_family_create og stopper med L1B_DDL_FORTRYD_DRIFT, indtil denne fil er kørt.
--
-- Kørsel: ÉN transaktion, kun efter projektejerens ja, via tools/7b-maaling-ddl/koer-blok.zsh prod fortryd-ddl --jeg-mener-det (psql -X -1).
-- Bagefter er verify-enheden `import-maaling` RØD (»mangler« eller »afvigende krop«); de øvrige enheder er uændret grønne.
-- Afprøvet af tests/sql/test-import-maaling-upgrade.sh (base + blok + fortryd = basens katalog; anden fortryd afvist; blokken igen = frisk).
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   IMPORT_MAALING_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion (psql -1)
--   IMPORT_MAALING_FORTRYD_TILSTAND     blokken er ikke i basen (en krop er ikke blokkens), eller fortryd er kørt
--   IMPORT_MAALING_FORTRYD_DATA         en import er forberedt eller delvist skrevet
--   IMPORT_MAALING_FORTRYD_SLUT         slutkontrollen finder ikke basens kroppe
SET LOCAL import_maaling.ddl_fortryd = 'i_transaktion';
DO $import_maaling_fortryd_transaktion$
BEGIN
  IF current_setting('import_maaling.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'IMPORT_MAALING_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$import_maaling_fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
-- SHARE holdes til commit: ingen ny import kan oprettes, og ingen kan skifte status, mellem datatjekket og basens kroppe.
LOCK TABLE private.creation_import IN SHARE MODE;

DO $import_maaling_fortryd_vagt$
BEGIN
  IF EXISTS (SELECT 1 FROM (VALUES
    ('private.assertion_binding_current(uuid)','460d531c390b9279ec1a227ca00a1858'),
    ('private.foraeldre_par_vaerdi_ok(jsonb)','3f13d57da839c8084258b837c4b4b3f5'),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)','01d36253acc3f4f196f947643c7ab231'),
    ('private.boerneklausul_observation(uuid,integer,integer)','d112a2630780ace9f36b249e648799fb')
    ) AS x(sig,md5) WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure(x.sig) AND md5(prosrc) = x.md5)) THEN
    RAISE EXCEPTION 'IMPORT_MAALING_FORTRYD_TILSTAND: blokken import-maaling er ikke i basen (eller er allerede fortrudt) — intet ændret' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import WHERE status IN ('forberedt','delvist skrevet')) THEN
    RAISE EXCEPTION 'IMPORT_MAALING_FORTRYD_DATA: en import er forberedt eller delvist skrevet; gør den færdig, eller fortryd den først — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$import_maaling_fortryd_vagt$;

CREATE OR REPLACE FUNCTION private.assertion_binding_current(p_promotion_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
      JOIN public.assertion a ON a.id=p.target_id AND a.target_type='fact'
      JOIN public.fact f ON f.id=a.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE p.id=p_promotion_id AND p.target_type='assertion'
       AND f.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND f.subjekt_type='person' AND f.subjekt_id=i.canonical_person_id))
       AND private.binding_value_matches(r.value_kind,cur.value,a.vaerdi_tekst,a.date_raw)
  )
$$;

CREATE OR REPLACE FUNCTION private.foraeldre_par_vaerdi_ok(p_vaerdi jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
  SELECT coalesce(
    jsonb_typeof(p_vaerdi)='object'
    AND ARRAY(SELECT k FROM jsonb_object_keys(p_vaerdi) k ORDER BY k COLLATE "C")=ARRAY['input_sha256','klausuler','konfidens','kuld']
    AND jsonb_typeof(p_vaerdi->'input_sha256')='string' AND p_vaerdi->>'input_sha256' ~ '^[0-9a-f]{64}$'
    AND jsonb_typeof(p_vaerdi->'konfidens')='string' AND p_vaerdi->>'konfidens' IN ('sikker','sandsynlig','formodet')
    AND jsonb_typeof(p_vaerdi->'kuld') IN ('string','null')
    AND jsonb_typeof(p_vaerdi->'klausuler')='array' AND jsonb_array_length(p_vaerdi->'klausuler') BETWEEN 1 AND 20
    AND NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(p_vaerdi->'klausuler') k
       WHERE jsonb_typeof(k)<>'object'
          OR ARRAY(SELECT x FROM jsonb_object_keys(k) x ORDER BY x COLLATE "C")<>ARRAY['char_from','char_to','occurrence_key','ref']
          OR jsonb_typeof(k->'occurrence_key')<>'string' OR btrim(k->>'occurrence_key')=''
          OR jsonb_typeof(k->'char_from')<>'number' OR k->>'char_from' !~ '^[0-9]{1,9}$'
          OR jsonb_typeof(k->'char_to')<>'number' OR k->>'char_to' !~ '^[0-9]{1,9}$'
          OR (k->>'char_from')::bigint>=(k->>'char_to')::bigint
          OR jsonb_typeof(k->'ref')<>'object'
          OR ARRAY(SELECT x FROM jsonb_object_keys(k->'ref') x ORDER BY x COLLATE "C")
             <>ARRAY['count','gen_local','gen_through','nr_from','nr_to','section','sex','uncertain']
          OR jsonb_typeof(k#>'{ref,count}')<>'number' OR jsonb_typeof(k#>'{ref,sex}')<>'string' OR jsonb_typeof(k#>'{ref,uncertain}')<>'boolean'
          OR jsonb_typeof(k#>'{ref,gen_local}') NOT IN ('number','null') OR jsonb_typeof(k#>'{ref,gen_through}') NOT IN ('number','null')
          OR jsonb_typeof(k#>'{ref,section}') NOT IN ('string','null') OR jsonb_typeof(k#>'{ref,nr_from}') NOT IN ('number','null')
          OR jsonb_typeof(k#>'{ref,nr_to}') NOT IN ('number','null')),
    false)
$$;

CREATE OR REPLACE FUNCTION public.red_apply_reimport_family_create(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_actor_name text; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_forelder private.source_persona%ROWTYPE; v_forelder_person bigint; v_ordinal integer;
  v_aeg private.source_persona%ROWTYPE; v_aeg_person bigint; v_aeg_egen boolean:=false; v_vielse private.interpretation%ROWTYPE;
  v_occ uuid; v_klausul private.source_observation%ROWTYPE; v_b jsonb; v_barn private.source_persona%ROWTYPE; v_barn_person bigint;
  v_par jsonb; v_klausul_par jsonb; v_ref jsonb; v_ref_ny jsonb; v_konfidens text; v_fam bigint; v_alle bigint[]:='{}'; v_boern jsonb:='[]'::jsonb;
  v_born_rows jsonb:='[]'::jsonb; v_key uuid; v_id uuid; v_ny uuid; v_sha text; v_rule_ver integer; v_receipt jsonb; v_status text:='oprettet';
  v_pakke text; v_gaeldende private.interpretation%ROWTYPE; v_aegtl jsonb; v_reuse bigint; v_barn_ids bigint[]:='{}';
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (B44, »låseordenen i import-fortryd-l1b«): samme_som-advisory (P2) før change_set AE (P7), før al anden DML.
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'FAMILY_CREATE_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^family_create:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF NOT private.family_create_payload_ok(p_element_id,p_payload,v_batch.source_id) THEN RAISE EXCEPTION 'FAMILY_CREATE_PAYLOAD_UGYLDIG'; END IF;
  v_ordinal:=(p_payload->>'ordinal')::integer;
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'family_create' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'FAMILY_CREATE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_GODKENDELSE_MANGLER'; END IF;
  v_pakke:=v_godkendelse.s3_pakke_sha256;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Hovedpersonen: importens egen persona med en accepteret identitetsbinding (B37a); en offentlig hovedperson får ingen række her.
  SELECT * INTO v_forelder FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'foraelder_persona_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_forelder.id);
  SELECT canonical_person_id INTO v_forelder_person FROM private.source_persona_identity WHERE source_persona_id=v_forelder.id AND decision_status='accepted';
  IF v_forelder_person IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UBUNDET'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_forelder_person);
  v_alle:=ARRAY[v_forelder_person];

  -- Vielsen (ordinal>0): en gældende relation.marriage med hovedpersonen som principal, afgjort som familie af B2-rækken (B37c); ordinalen er serverens.
  IF v_ordinal>0 THEN
    SELECT ic.* INTO v_vielse FROM private.interpretation_current ic
      JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
     WHERE ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted') AND pr.source_persona_id=v_forelder.id
       AND private.import_vielse_noegle(ic.id)=p_payload->>'vielse_noegle';
    IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_VIELSE_UKENDT'; END IF;
    IF NOT EXISTS (SELECT 1 FROM private.creation_import_disposition d
                    WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab' AND d.noegle=p_payload->>'vielse_noegle'
                      AND d.pakke_sha256=v_pakke AND d.vaerdi='{"valg":"familie"}'::jsonb) THEN
      RAISE EXCEPTION 'FAMILY_CREATE_VIELSE_UDEN_FAMILIE';
    END IF;
    SELECT o.occurrence_id INTO v_occ FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
     WHERE io.interpretation_id=v_vielse.id AND io.evidence_role='supporting' AND io.ordinal=1;
    IF (SELECT mo.marriage_ordinal FROM private.relation_marriage_ordinals(v_occ) mo WHERE mo.interpretation_key=v_vielse.interpretation_key)
       IS DISTINCT FROM v_ordinal THEN
      RAISE EXCEPTION 'FAMILY_CREATE_ORDINAL';
    END IF;
    -- Ægtefællen (hvis der er en): ægtefælle-part i netop denne vielse; importens egen staged person får sin række her, en offentlig i element tre.
    IF p_payload->>'aegtefaelle_persona_key' IS NULL AND EXISTS (
         SELECT 1 FROM private.interpretation_party_current sp JOIN private.source_persona_identity i ON i.source_persona_id=sp.source_persona_id
          WHERE sp.interpretation_key=v_vielse.interpretation_key AND sp.party_role='spouse' AND i.decision_status='accepted') THEN
      RAISE EXCEPTION 'FAMILY_CREATE_AEGTEFAELLE_MANGLER';
    END IF;
    IF p_payload->>'aegtefaelle_persona_key' IS NOT NULL THEN
      SELECT * INTO v_aeg FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'aegtefaelle_persona_key';
      IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UKENDT'; END IF;
      IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp WHERE sp.interpretation_key=v_vielse.interpretation_key
                        AND sp.party_role='spouse' AND sp.source_persona_id=v_aeg.id) THEN
        RAISE EXCEPTION 'FAMILY_CREATE_IKKE_AEGTEFAELLE';
      END IF;
      SELECT canonical_person_id INTO v_aeg_person FROM private.source_persona_identity WHERE source_persona_id=v_aeg.id AND decision_status='accepted';
      IF v_aeg_person IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UBUNDET'; END IF;
      IF EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import.id AND w.tabel='person' AND w.op='INSERT'
                    AND w.pk=jsonb_build_object('id',v_aeg_person)) THEN
        v_aeg_egen:=true; v_alle:=v_alle||v_aeg_person;
      ELSIF NOT public.person_offentlig(v_aeg_person) THEN
        PERFORM private.kraev_egen_person(v_import.id,v_aeg_person);   -- skjult prod-person: IMPORT_PERSON_FREMMED
      END IF;
    END IF;
  ELSIF p_payload->>'aegtefaelle_persona_key' IS NOT NULL THEN
    RAISE EXCEPTION 'FAMILY_CREATE_PAYLOAD_UGYLDIG';
  END IF;

  -- Børnene: klausulens forekomst og observation (kun kildeidentitet i payloaden, B37d) og hvert barns godkendte B14-par (B37c).
  IF jsonb_array_length(p_payload->'born')>0 THEN
    SELECT oc.id INTO v_occ FROM private.source_record_occurrence oc JOIN private.source_rendition r ON r.id=oc.rendition_id
     WHERE oc.occurrence_key=p_payload#>>'{boerneklausul,occurrence_key}' AND r.source_id=v_batch.source_id
       AND EXISTS (SELECT 1 FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
                     JOIN private.source_observation o ON o.id=m.observation_id
                    WHERE pm.persona_id=v_forelder.id AND pm.mention_role='primary' AND o.occurrence_id=oc.id)
     ORDER BY oc.id LIMIT 1;
    IF v_occ IS NULL THEN
      IF EXISTS (SELECT 1 FROM private.source_record_occurrence oc JOIN private.source_rendition r ON r.id=oc.rendition_id
                  WHERE oc.occurrence_key=p_payload#>>'{boerneklausul,occurrence_key}' AND r.source_id=v_batch.source_id) THEN
        RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_FREMMED';
      END IF;
      RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_UKENDT';
    END IF;
    SELECT co.* INTO v_klausul FROM private.clause_observation_current co
     WHERE co.occurrence_id=v_occ AND co.char_from=(p_payload#>>'{boerneklausul,char_from}')::integer
       AND co.char_to=(p_payload#>>'{boerneklausul,char_to}')::integer;
    IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_UKENDT'; END IF;
    -- B37l: forælderens ægteskaber i denne kørsel og deres B2-valg (den delte regel family_barn_ordinal).
    SELECT coalesce(jsonb_agg(jsonb_build_object('ordinal',mo.marriage_ordinal,'valg',d.vaerdi->>'valg') ORDER BY mo.marriage_ordinal),'[]'::jsonb)
      INTO v_aegtl
      FROM private.interpretation_current ic
      JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
      JOIN LATERAL (SELECT o.occurrence_id FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
                     WHERE io.interpretation_id=ic.id AND io.evidence_role='supporting' AND io.ordinal=1) oc ON true
      JOIN LATERAL private.relation_marriage_ordinals(oc.occurrence_id) mo ON mo.interpretation_key=ic.interpretation_key
      LEFT JOIN private.creation_import_disposition d ON d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab'
           AND d.noegle=private.import_vielse_noegle(ic.id) AND d.pakke_sha256=v_pakke
     WHERE ic.predicate='relation.marriage' AND ic.status<>'rejected' AND pr.source_persona_id=v_forelder.id;
    IF private.family_barn_ordinal(v_aegtl) IS DISTINCT FROM v_ordinal THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE'; END IF;
    FOR v_b IN SELECT value FROM jsonb_array_elements(p_payload->'born') LOOP
      SELECT * INTO v_barn FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=v_b->>'persona_key';
      IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UKENDT'; END IF;
      SELECT canonical_person_id INTO v_barn_person FROM private.source_persona_identity WHERE source_persona_id=v_barn.id AND decision_status='accepted';
      IF v_barn_person IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_PERSONA_UBUNDET'; END IF;
      PERFORM private.kraev_egen_person(v_import.id,v_barn_person);
      -- C-I3: personaen er bundet til netop dette barns record_key (som membership_create): importens egen S5-hændelse om denne persona
      -- og denne person bærer barnets record_key. Payloaden er ikke bevis; et forkert persona_key/record_key-par afvises.
      IF NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id=e.batch_id AND cb.import_id=v_import.id
                      WHERE e.operation='person_from_persona' AND e.canonical_person_id=v_barn_person
                        AND e.payload->>'source_persona_id'=v_barn.id::text AND e.payload->>'record_key'=v_b->>'record_key') THEN
        RAISE EXCEPTION 'FAMILY_CREATE_BARN_PERSONA';
      END IF;
      IF v_barn_person=v_forelder_person OR v_barn_person=ANY(v_alle) THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KONFLIKT'; END IF;
      SELECT d.vaerdi INTO v_par FROM private.creation_import_disposition d
       WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='foraeldre_par'
         AND d.noegle=(v_b->>'record_key')||':'||(p_payload->>'record_key') AND d.pakke_sha256=v_pakke;
      IF NOT FOUND OR NOT private.foraeldre_par_vaerdi_ok(v_par) THEN RAISE EXCEPTION 'FAMILY_CREATE_PAR_MANGLER'; END IF;
      SELECT k INTO v_klausul_par FROM jsonb_array_elements(v_par->'klausuler') k
       WHERE k->>'occurrence_key'=p_payload#>>'{boerneklausul,occurrence_key}'
         AND (k->>'char_from')::integer=(p_payload#>>'{boerneklausul,char_from}')::integer
         AND (k->>'char_to')::integer=(p_payload#>>'{boerneklausul,char_to}')::integer;
      IF v_klausul_par IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KLAUSUL'; END IF;
      v_ref_ny:=v_klausul_par->'ref';
      IF v_ref IS NOT NULL AND v_ref IS DISTINCT FROM v_ref_ny THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KLAUSUL'; END IF;
      v_ref:=v_ref_ny;
      v_alle:=v_alle||v_barn_person; v_barn_ids:=v_barn_ids||v_barn_person;
      v_born_rows:=v_born_rows||jsonb_build_array(jsonb_build_object('person',v_barn_person,'konfidens',v_par->>'konfidens'));
      v_boern:=v_boern||jsonb_build_array(jsonb_build_object('record_key',v_b->>'record_key','persona_key',v_b->>'persona_key'));
    END LOOP;
  END IF;

  -- Genkørsel i en ny kørsel (B37n): samme element står på skrivelisten. Først nu, efter alle kontroller; intet skrives, men tilstanden skal være
  -- intakt og stemme præcis med payloaden (børnemængde, ægtefællerække, pakke-sha); ellers FAMILY_CREATE_AFVIGER.
  -- Task 17: kun en familie, importen stadig ejer (nettoeffekt): en INSERT, hvis række en senere DELETE på skrivelisten har fjernet (fortrydelsen
  -- slettede den, før importen blev genåbnet), er ikke »samme resultat«, og elementet opretter familien på ny.
  SELECT (w.pk->>'id')::bigint INTO v_reuse FROM private.creation_import_write w
   WHERE w.import_id=v_import.id AND w.tabel='family' AND w.op='INSERT' AND w.element_id=p_element_id
     AND NOT EXISTS (SELECT 1 FROM private.creation_import_write d WHERE d.import_id=w.import_id AND d.tabel='family' AND d.pk=w.pk
                       AND d.op='DELETE' AND d.id>w.id)
   ORDER BY w.seq LIMIT 1;
  IF v_reuse IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.family WHERE id=v_reuse)
       OR NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_reuse AND person_id=v_forelder_person AND rolle='partner')
       OR (SELECT count(*) FROM public.family_member WHERE family_id=v_reuse AND rolle='partner')<>1+(CASE WHEN v_aeg_egen THEN 1 ELSE 0 END)
       OR (v_aeg_egen AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_reuse AND person_id=v_aeg_person AND rolle='partner'
                                        AND ordinal IS NOT DISTINCT FROM v_ordinal))
       OR (SELECT coalesce(array_agg(person_id ORDER BY person_id),'{}') FROM public.family_member WHERE family_id=v_reuse AND rolle='barn')
          IS DISTINCT FROM (SELECT coalesce(array_agg(x ORDER BY x),'{}') FROM unnest(v_barn_ids) x)
       OR (cardinality(v_barn_ids)>0 AND NOT EXISTS (
            SELECT 1 FROM private.interpretation_current ic WHERE ic.predicate='relation.child' AND ic.status='accepted'
               AND ic.decision_evidence->>'family_id'=v_reuse::text AND ic.decision_evidence->>'package_sha256'=v_pakke
               AND private.relation_binding_state_sha256(ic.id) IS NOT NULL)) THEN
      RAISE EXCEPTION 'FAMILY_CREATE_AFVIGER';
    END IF;
    v_receipt:=jsonb_build_object('status','genbrugt','family_id',v_reuse,'ordinal',v_ordinal,'born',jsonb_array_length(p_payload->'born'));
    INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
    VALUES (p_batch_id,p_element_id,'family_create',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
            private.reimport_canonical_json_sha256(v_receipt));
    RETURN v_receipt;
  END IF;

  -- Låse som udskudte_skriv: samme_som-mutationen er allerede taget først (B44); personrækkerne i stigende id, derefter familierækkerne.
  SELECT array_agg(x ORDER BY x) INTO v_alle FROM (SELECT DISTINCT unnest(v_alle) x) q;
  PERFORM private.lock_identity_people(v_alle);
  PERFORM private.lock_family_rows(v_alle);
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text) INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;

  -- Skrivningerne. Elementnøglen sættes først, så skrivelisten bærer den (B37b).
  PERFORM set_config('app.creation_import_element',p_element_id,true);
  INSERT INTO public.family(type) VALUES (CASE WHEN v_ordinal>0 THEN 'vielse' END) RETURNING id INTO v_fam;
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_forelder_person,'partner',NULLIF(v_ordinal,0));
  IF v_aeg_egen THEN
    INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_aeg_person,'partner',v_ordinal);
  END IF;
  FOR v_b IN SELECT value FROM jsonb_array_elements(v_born_rows) LOOP
    INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (v_fam,(v_b->>'person')::bigint,'barn',v_b->>'konfidens');
  END LOOP;
  -- En barnerække kan ramme barnets eksisterende fødselsfamilie (udskudt EXCLUDE): gør den umiddelbar, så fejlen er writerens egen.
  BEGIN
    SET CONSTRAINTS public.family_member_en_foedselsfamilie IMMEDIATE;
    SET CONSTRAINTS public.family_member_en_foedselsfamilie DEFERRED;
  EXCEPTION WHEN exclusion_violation THEN
    RAISE EXCEPTION 'FAMILY_CREATE_BARN_KONFLIKT';
  END;

  IF jsonb_array_length(p_payload->'born')>0 THEN
    -- Task 17: den foreslåede version 1 af en tidligere kørsel overlever fortrydelsen (kun den accepterede version slettes), så en genåbnet
    -- kørsel må have sin egen nøgle; kørsel 1 beholder nøglen uændret.
    v_key:=private.deterministic_uuid((jsonb_build_object('kind','boerneklausul','import_id',v_import.id,'element',p_element_id)
      ||CASE WHEN v_import.koersel>1 THEN jsonb_build_object('koersel',v_import.koersel) ELSE '{}'::jsonb END)::text);
    v_id:=gen_random_uuid();
    INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
      schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    VALUES (v_id,v_key,1,v_batch.source_id,NULL,'relation','relation.child',jsonb_build_object('ref',v_ref,'boern',v_boern),
            'boerneklausul-v1','deterministic',1,'proposed','boerneklausul-v1',v_forelder.created_run_id);
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_id,v_klausul.id,'supporting',1);
    INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,post_offset,origin,origin_ref)
    VALUES (v_key,'principal',1,v_forelder.id,0,'relation_decision',p_batch_id);
    v_ny:=private.decide_interpretation_core(v_id,1,'accepted',
      jsonb_build_object('method','boerneklausul-v1','rule','boerneklausul-v1','family_id',v_fam,'package_sha256',v_pakke,
                         'batch_id',p_batch_id,'element_id',p_element_id),v_actor,v_actor_name);
    v_sha:=private.relation_binding_state_sha256(v_ny);
    IF v_sha IS NULL THEN RAISE EXCEPTION 'FAMILY_CREATE_BINDING_UGYLDIG'; END IF;
    SELECT rule_version INTO v_rule_ver FROM private.interpretation_promotion_rule_current WHERE rule_key='relation-child-v1';
    INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,evidence,promoted_by,promoted_by_name)
    VALUES (v_ny,'relation-child-v1',v_rule_ver,NULL,'family',v_fam,
            jsonb_build_object('promotion_kind','structural_family','family_id',v_fam,'vielse_fact_id',NULL,'state_sha256',v_sha,
                               'preview_sha256',NULL,'supersedes_promotion_id',NULL),v_actor,v_actor_name);
  END IF;

  -- B37e: kvitteringen bærer ingen person-id; hændelsen er knyttet til forælderen (personsletningen finder den, S41a).
  v_receipt:=jsonb_build_object('status',v_status,'family_id',v_fam,'ordinal',v_ordinal,'born',jsonb_array_length(p_payload->'born'),
    'interpretation_id',v_ny);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'family_create',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;

DROP FUNCTION private.boerneklausul_observation(uuid,integer,integer);

DO $import_maaling_fortryd_slut$
BEGIN
  IF to_regprocedure('private.boerneklausul_observation(uuid,integer,integer)') IS NOT NULL OR EXISTS (SELECT 1 FROM (VALUES
    ('private.assertion_binding_current(uuid)','a9f1bf5f87bd104c470159fd511a63f4'),
    ('private.foraeldre_par_vaerdi_ok(jsonb)','da787e01d95bb92451eac72c35e4de96'),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)','c583cb7c93f7fd3633562b8ed9c9f3e3')
    ) AS x(sig,md5) WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure(x.sig) AND md5(prosrc) = x.md5)) THEN
    RAISE EXCEPTION 'IMPORT_MAALING_FORTRYD_SLUT: en funktion har ikke basens krop, eller hjælpefunktionen er ikke fjernet' USING ERRCODE = '55000';
  END IF;
END
$import_maaling_fortryd_slut$;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
