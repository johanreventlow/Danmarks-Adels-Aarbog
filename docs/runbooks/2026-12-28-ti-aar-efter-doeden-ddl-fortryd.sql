\set ON_ERROR_STOP on
-- Tilbagerulning af blokken ti-aar-efter-doeden (db-migrations.sql, #909): de 14 ældre kroppe kommer tilbage, de tre nye funktioner fjernes, og
-- visning_floruit regnes om for de samme ægtefæller. De skjulte personer kan derefter ses af gæster igen. Skal køres i ÉN transaktion (psql -1) af
-- funktionernes ejer. Kan køres igen. Kroppene er ordret fra e7a8131b0.
--
-- NÆGTER med ERRCODE 55000 og en af disse koder, og så er intet ændret:
--   TA_FORTRYD_TRANSAKTION  filen køres uden for en transaktion; så ville hver sætning gælde for sig
--   TA_FORTRYD_IMPORT       en import er i gang; vent, til den er skrevet færdig
--   TA_FORTRYD_DRIFT        en funktion er hverken blokkens eller den gamle; en senere blok har ændret den, og den skal rulles tilbage først
SET LOCAL ti_aar.fortryd = 'i_transaktion';
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $ti_aar_fortryd$
DECLARE r record; v_sum text; v_ny integer := 0; v_gammel integer := 0; v_partnere bigint[] := '{}';
BEGIN
  IF current_setting('ti_aar.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'TA_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1); intet er ændret' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.reimport_batch b WHERE b.status = 'open') OR EXISTS (SELECT 1 FROM private.creation_import i WHERE i.status = 'delvist skrevet') THEN
    RAISE EXCEPTION 'TA_FORTRYD_IMPORT: en import er i gang' USING ERRCODE = '55000';
  END IF;
  FOR r IN SELECT * FROM (VALUES
    ('private.person_nyligt_doed(bigint)','4a002e46b71c34ed69136a9ffc77fa81',NULL),
    ('private.person_grundregel(bigint)','02e97d1cebffcfb01a93cbd91823a3be',NULL),
    ('public.person_offentlig(bigint)','4233db1a819d2b14accd189102266e89','cc2eeeac252946b3c8396ffb49a1b65d'),
    ('public.regen_person_floruit(bigint)','354eee98254d8fc65479402c9cfcd85f','d4d31dc212dbbfcb0e145d8935f54945'),
    ('public.regen_gruppens_familier(bigint)','abaaab15ff58dca8ae82b8b49b60ba24',NULL),
    ('public.trg_regen_from_conclusion()','05e589510fbf897e92c5f7041dd5747e','02af16c616559a4ffaafaa89b1cbc258'),
    ('public.trg_regen_from_assertion()','00dcd2dbbc936d9a0b572ce43c66ce07','c69b0e8f828e3b035716f01ad3e4311c'),
    ('public.trg_regen_from_person_offentlighed()','3e1b30cc3affe21a07d0c83aa16147e7','89329dd5184eefc83091c167b0b377a9'),
    ('private.person_slet_aarsag(bigint)','0be5ec15007f16cb4e8b227befec500c','3234309baf48a28a12886e3d95775cf6'),
    ('private.person_purge_ikke_offentlig(bigint)','eff71cf1e922012c6d4c3846a6f1c88e','ecfa9f132bbf53106e23c39f6b66fcc5'),
    ('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)','95ea499358e7446214d2b9c5057f513a','aaf728dc7277a16a10853b8b5018ae68'),
    ('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)','397399291be3322db955eac2ff87f967','3f98a9580fe40e98b880c85bf96f835b'),
    ('private.udskyd_partner(bigint,bigint,integer,text,uuid)','57509b6ee836abf94ae6f8fdbf2922d2','01c3e872b7157faaa4956a8c5328cf6b'),
    ('private.udskudte_skriv(uuid)','9f777edbd73922e309f3710e06a4e7bc','83adfd9b1d9b07e8f301c647659df1c6'),
    ('private.check_import_regel(uuid,bigint,integer,text,jsonb)','8beb87b8717761338cf0a67324634807','dc7c309b043d9fe65b2617631399e154'),
    ('public.red_apply_reimport_family_create(uuid,text,jsonb)','3a8dc1612b0eda182e91dc414cb4808c','681c707992709741b1b29c62d7dea54b'),
    ('public.red_apply_reimport_family_marriage(uuid,text,jsonb)','8b77ee9fae99864fb43bfd4ec986017f','47207c41f5834841b8a207897e7b4fdb')
  ) x(sig,ny,gammel) LOOP
    SELECT md5(p.prosrc) INTO v_sum FROM pg_proc p WHERE p.oid = to_regprocedure(r.sig);
    IF v_sum = r.ny THEN v_ny := v_ny + 1;
    ELSIF v_sum IS NOT DISTINCT FROM r.gammel THEN v_gammel := v_gammel + 1;
    ELSE RAISE EXCEPTION 'TA_FORTRYD_DRIFT: % er hverken blokkens eller den gamle', r.sig USING ERRCODE = '55000';
    END IF;
  END LOOP;
  IF v_ny > 0 AND v_gammel > 0 THEN
    RAISE EXCEPTION 'TA_FORTRYD_DRIFT: kun en del af blokkens funktioner findes' USING ERRCODE = '55000';
  END IF;
  IF v_ny > 0 THEN
    v_partnere := ARRAY(SELECT DISTINCT m.person_id FROM public.family_member s JOIN public.family_member m ON m.family_id = s.family_id AND m.rolle = 'partner'
                         WHERE private.person_grundregel(s.person_id) AND private.person_nyligt_doed(s.person_id) ORDER BY 1);
  END IF;
  PERFORM set_config('ti_aar.partnere', v_partnere::text, true);
END
$ti_aar_fortryd$;

-- Prods kroppe fra før blokken, ordret.
CREATE OR REPLACE FUNCTION public.person_offentlig(pid bigint)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  -- FAIL-CLOSED på levende: 'levende = false' udelukker også NULL (NULL = false → NULL → ej true),
  -- så en person hvor levende aldrig blev sat ikke lækker. privat: NULL behandles som ikke-privat.
  -- staged (K2-kuratering): en ny udgaves poster skjules indtil redaktør har matchet dem; NULL =
  -- ikke-staget = synlig (kun loaderen sætter TRUE, så NULL-default er sikkert her). Cascader til
  -- fact/relation/narrative via entitet_offentlig (F-02c) — ét ændringspunkt for hele PII-fladen.
  -- #415: rækken er desuden skjult, hvis et andet medlem af dens samme_som-gruppe er levende/privat
  -- (person_gruppe_skjult, schema.sql) — en ældre udgaves alias må ikke vise en nulevende. staged smitter ikke.
  return exists (
    select 1 from public.person p
    where p.id = pid and p.levende = false
      and coalesce(p.privat, false) = false
      and coalesce(p.staged, false) = false
  ) and not public.person_gruppe_skjult(pid);
end
$$;

CREATE OR REPLACE FUNCTION public.regen_person_floruit(pid BIGINT)
RETURNS void LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
  WITH floruit_kilder AS (
    SELECT a.date_min, a.date_max FROM fact f
    JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status='afklaret'
    JOIN assertion a ON a.id=c.valgt_assertion_id
    WHERE f.subjekt_type='person' AND f.subjekt_id=pid AND f.faktatype NOT IN ('fødsel','død')
      AND (a.date_min IS NOT NULL OR a.date_max IS NOT NULL)
    UNION ALL
    SELECT a.date_min, a.date_max FROM family_member fm
    JOIN fact f ON f.subjekt_type='family' AND f.subjekt_id=fm.family_id
    JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status='afklaret'
    JOIN assertion a ON a.id=c.valgt_assertion_id
    WHERE fm.person_id=pid AND fm.rolle='partner' AND coalesce(fm.konfidens,'') NOT IN ('formodet','omstridt')
      AND (a.date_min IS NOT NULL OR a.date_max IS NOT NULL)
      AND NOT EXISTS (SELECT 1 FROM family_member m JOIN person q ON q.id=m.person_id
                      WHERE m.family_id=fm.family_id
                        AND (q.levende IS NOT FALSE OR coalesce(q.privat,false) OR coalesce(q.staged,false)
                             OR public.person_gruppe_skjult(q.id)))
  ),
  floruit AS (
    -- least/greatest normaliserer pr. række (en omvendt påstand date_min>date_max må ikke give '1400–1300');
    -- de ignorerer NULL, så åben ende (kun én grænse) giver samme år som før.
    SELECT min(extract(year FROM least(date_min,date_max)))::int AS lo,
           max(extract(year FROM greatest(date_min,date_max)))::int AS hi FROM floruit_kilder
  ),
  final AS (
    SELECT CASE
             WHEN coalesce(trim(p.visning_foedt),'') <> '' OR coalesce(trim(p.visning_doed),'') <> '' THEN NULL
             WHEN floruit.lo IS NULL THEN NULL
             WHEN floruit.lo = floruit.hi THEN floruit.lo::text
             ELSE floruit.lo || '–' || floruit.hi
           END AS floruit
    FROM person p CROSS JOIN floruit
    WHERE p.id = pid
  )
  UPDATE person p SET visning_floruit = final.floruit
  FROM final
  WHERE p.id = pid AND p.visning_floruit IS DISTINCT FROM final.floruit;
END $$;

CREATE OR REPLACE FUNCTION public.trg_regen_from_conclusion()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_subjekt_id BIGINT; v_type TEXT;
BEGIN
  SELECT f.subjekt_id, f.subjekt_type INTO v_subjekt_id, v_type FROM fact f
    WHERE f.id = coalesce(NEW.target_id, OLD.target_id)
      AND coalesce(NEW.target_type, OLD.target_type)='fact'
      AND (f.subjekt_type IN ('person','family') OR (f.subjekt_type = 'lineage' AND f.faktatype = 'navneform'));
  IF v_type = 'person' THEN PERFORM regen_person_visning(v_subjekt_id);
  ELSIF v_type = 'family' THEN PERFORM regen_familie_partnere(v_subjekt_id);
  ELSIF v_type = 'lineage' THEN PERFORM private.regen_navneform(v_subjekt_id);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.trg_regen_from_assertion()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_subjekt_id BIGINT; v_type TEXT;
BEGIN
  SELECT f.subjekt_id, f.subjekt_type INTO v_subjekt_id, v_type FROM fact f
    JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
    WHERE c.valgt_assertion_id = NEW.id
      AND (f.subjekt_type IN ('person','family') OR (f.subjekt_type = 'lineage' AND f.faktatype = 'navneform'));
  IF v_type = 'person' THEN PERFORM regen_person_visning(v_subjekt_id);
  ELSIF v_type = 'family' THEN PERFORM regen_familie_partnere(v_subjekt_id);
  ELSIF v_type = 'lineage' THEN PERFORM private.regen_navneform(v_subjekt_id);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.trg_regen_from_person_offentlighed()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_fid BIGINT;
BEGIN
  FOR v_fid IN SELECT DISTINCT fm.family_id FROM family_member fm
                WHERE fm.person_id IN (SELECT g.pid FROM _samme_som_gruppe(NEW.id) g)
                ORDER BY fm.family_id LOOP
    PERFORM regen_familie_partnere(v_fid);
  END LOOP;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION private.person_slet_aarsag(p_person_id bigint)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = pg_catalog, public, private AS $$
DECLARE v_levende boolean; v_privat boolean; v_staged boolean;
BEGIN
  IF public.person_offentlig(p_person_id) THEN RETURN NULL; END IF;
  SELECT p.levende, p.privat, p.staged INTO v_levende, v_privat, v_staged FROM public.person p WHERE p.id = p_person_id;
  IF NOT FOUND THEN RETURN 'findes_ikke'; END IF;
  IF v_levende IS DISTINCT FROM false THEN RETURN 'levende'; END IF;
  IF coalesce(v_privat, false) THEN RETURN 'privat'; END IF;
  IF coalesce(v_staged, false) THEN RETURN 'staged'; END IF;
  IF public.person_gruppe_skjult(p_person_id) THEN RETURN 'samme_som_skjult'; END IF;
  RETURN 'ukendt';
END $$;

CREATE OR REPLACE FUNCTION private.person_purge_ikke_offentlig(p_person_id bigint)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $purge_ikke_offentlig$
BEGIN
  RETURN EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id) AND NOT public.person_offentlig(p_person_id);
END
$purge_ikke_offentlig$;

CREATE OR REPLACE FUNCTION private.import_godkendelse_tillaeg(p_batch_id uuid,p_element_id text,p_payload jsonb,p_import_id uuid,p_actor uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_d jsonb; v_vaerdi jsonb;
  v_persona private.source_persona%ROWTYPE; v_person_id bigint; v_payload_sha text; v_findes integer; v_ens integer; v_antal integer;
  v_status text:='tillaeg_oprettet'; v_receipt jsonb; v_event record; v_koersel text;
  v_op_persona private.source_persona%ROWTYPE; v_op private.creation_import_disposition%ROWTYPE; v_aut_import text;
  v_vielse private.interpretation_current%ROWTYPE; v_noegle text; v_personaer uuid[]:='{}'; v_tjek record;
BEGIN
  SELECT * INTO v_import FROM private.creation_import WHERE id=p_import_id;
  -- Formen er lukket: præcis fire nøgler, tre sha-værdier og mindst én disposition.
  IF NOT p_payload ?& ARRAY['tillaeg_til','s3_pakke_sha256','afgoerelse_sha256','dispositioner']
     OR p_payload-ARRAY['tillaeg_til','s3_pakke_sha256','afgoerelse_sha256','dispositioner']<>'{}'::jsonb
     OR jsonb_typeof(p_payload->'tillaeg_til') IS DISTINCT FROM 'string' OR coalesce(p_payload->>'tillaeg_til','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'s3_pakke_sha256') IS DISTINCT FROM 'string' OR coalesce(p_payload->>'s3_pakke_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'afgoerelse_sha256') IS DISTINCT FROM 'string' OR coalesce(p_payload->>'afgoerelse_sha256','') !~ '^[0-9a-f]{64}$'
     OR jsonb_typeof(p_payload->'dispositioner') IS DISTINCT FROM 'array'
     OR (CASE WHEN jsonb_typeof(p_payload->'dispositioner')='array' THEN jsonb_array_length(p_payload->'dispositioner')<1 ELSE true END) THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_PAYLOAD_UGYLDIG';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'dispositioner') d GROUP BY d->>'art',d->>'noegle' HAVING count(*)>1) THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
  END IF;
  -- Bundet til kørslens godkendelse: samme pakke og tillaeg_til = basens afgørelse. Autorisationen skal høre til netop denne kørsel, så et
  -- uforbrugt tillæg fra en tidligere kørsel ikke kan anvendes i den næste.
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=p_import_id AND koersel=v_import.koersel;
  IF NOT FOUND OR v_godkendelse.s3_pakke_sha256 IS DISTINCT FROM p_payload->>'s3_pakke_sha256'
     OR v_godkendelse.afgoerelse_sha256 IS DISTINCT FROM p_payload->>'tillaeg_til' THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_GRUNDLAG';
  END IF;
  -- Autorisationens metadata skal nævne både kørslen og importen (import_id): begin_import_kerne tjekker kun import_id, når nøglen findes.
  SELECT a.import_metadata->>'koersel',a.import_metadata->>'import_id' INTO v_koersel,v_aut_import
    FROM private.reimport_batch b JOIN private.reimport_authorization a ON a.id=b.authorization_id
   WHERE b.id=p_batch_id;
  IF v_koersel IS DISTINCT FROM v_import.koersel::text OR v_aut_import IS DISTINCT FROM p_import_id::text THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_KOERSEL';
  END IF;
  v_payload_sha:=encode(sha256(convert_to(p_payload::text,'UTF8')),'hex');
  -- Elementernes form og art, før genbrugsvejen: også en genkørsel med uændrede rækker skal have lukket form (kun identitet, doedsgrundlag og aegteskab).
  FOR v_d IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
    IF jsonb_typeof(v_d) IS DISTINCT FROM 'object' OR v_d-ARRAY['art','noegle','vaerdi','person_id']<>'{}'::jsonb
       OR jsonb_typeof(v_d->'noegle') IS DISTINCT FROM 'string' OR jsonb_typeof(v_d->'vaerdi') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
    END IF;
    IF coalesce(v_d->>'art','') NOT IN ('identitet','doedsgrundlag','aegteskab') THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_ART'; END IF;
    -- aegteskab: præcis én vielse (nøglen fra import_vielse_noegle, aldrig klausul:), præcis to værdier (delmængde af hovedgodkendelsens form), intet person_id.
    IF v_d->>'art'='aegteskab' AND (v_d ? 'person_id' OR v_d->>'noegle' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}$'
         OR v_d->'vaerdi' NOT IN ('{"valg":"familie"}'::jsonb,'{"valg":"disposition","grund":"ikke_oprettet"}'::jsonb)) THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
    END IF;
  END LOOP;
  -- Genkørsel eller drift, før persona- og værdikontrollerne (formen er tjekket ovenfor): ingen af rækkerne står der (skrivevejen), alle står der uændret (genbrug), eller det er drift.
  SELECT count(x.id),count(x.id) FILTER (WHERE x.vaerdi=d->'vaerdi' AND x.person_id::text IS NOT DISTINCT FROM d->>'person_id'
                                            AND x.pakke_sha256=v_godkendelse.s3_pakke_sha256),count(*)
    INTO v_findes,v_ens,v_antal
    FROM jsonb_array_elements(p_payload->'dispositioner') d
    LEFT JOIN private.creation_import_disposition x ON x.import_id=p_import_id AND x.koersel=v_import.koersel
                                                  AND x.art=d->>'art' AND x.noegle=d->>'noegle';
  IF v_findes>0 THEN
    IF v_ens<>v_antal THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT'; END IF;
    v_status:='tillaeg_genbruger';
  ELSE
    FOR v_d IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
      v_noegle:=v_d->>'noegle';
      IF v_d->>'art'='aegteskab' THEN
        -- Vielsen: et gældende ægteskab i importens kilde, skrevet af importen selv, i en post på importens skriveliste, uden køpost og med præcis én
        -- ægtefælle. Rækken gælder ægtefællens persona, som derefter kontrolleres som for de to andre arter (egen, uden hovedpost, ubundet).
        SELECT ic.* INTO v_vielse FROM private.interpretation_current ic
         WHERE ic.interpretation_key=split_part(v_noegle,'#',1)::uuid AND ic.source_id=v_import.source_id AND ic.predicate='relation.marriage'
           AND ic.status IN ('proposed','accepted') AND private.import_vielse_noegle(ic.id)=v_noegle;
        IF NOT FOUND
           OR NOT EXISTS (SELECT 1 FROM private.interpretation i JOIN private.creation_import_write w ON w.import_id=p_import_id
                            AND w.tabel='private.interpretation' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',i.id)
                           WHERE i.interpretation_key=v_vielse.interpretation_key)
           OR NOT EXISTS (SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
                            JOIN private.source_record_anchor_current ac ON ac.occurrence_id=o.occurrence_id AND ac.decision_status='accepted'
                            JOIN private.creation_import_write w ON w.import_id=p_import_id AND w.tabel='private.source_record' AND w.op='INSERT'
                                                                AND w.pk=jsonb_build_object('id',ac.source_record_id)
                           WHERE io.interpretation_id=v_vielse.id AND io.evidence_role='supporting' AND io.ordinal=1)
           OR EXISTS (SELECT 1 FROM private.creation_import_udskudt u JOIN private.interpretation iu ON iu.id=u.interpretation_id
                       WHERE u.import_id=p_import_id AND u.status<>'fjernet' AND iu.interpretation_key=v_vielse.interpretation_key)
           OR (SELECT count(*) FROM private.interpretation_party_current sp
                WHERE sp.interpretation_key=v_vielse.interpretation_key AND sp.party_role='spouse')<>1 THEN
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_VIELSE';
        END IF;
        SELECT p.persona_key INTO v_noegle FROM private.interpretation_party_current sp JOIN private.source_persona p ON p.id=sp.source_persona_id
         WHERE sp.interpretation_key=v_vielse.interpretation_key AND sp.party_role='spouse';
        -- Er vielsen hovedpostens eneste, afgør valget børnenes familie (family_barn_ordinal): har importen allerede skrevet familien uden vielse for netop denne
        -- hovedpost (family_create med ordinal 0, ikke fjernet igen), kommer »ja« for sent. En anden hovedpost om samme menneske tæller ikke.
        IF private.import_har_profilvalg(p_import_id,ARRAY['mor_af_overskrift']) THEN
          IF v_d->'vaerdi'->>'valg'='familie' AND private.vielse_ja_flytter_barn(p_import_id,v_d->>'noegle') THEN
            RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET';
          END IF;
        ELSIF v_d->'vaerdi'->>'valg'='familie' AND (SELECT count(*) FROM private.interpretation_party_current pr
               JOIN private.interpretation_party_current an ON an.source_persona_id=pr.source_persona_id AND an.party_role='principal'
               JOIN private.interpretation_current ia ON ia.interpretation_key=an.interpretation_key AND ia.predicate='relation.marriage' AND ia.status<>'rejected'
              WHERE pr.interpretation_key=v_vielse.interpretation_key AND pr.party_role='principal')=1 AND EXISTS (
             SELECT 1 FROM private.interpretation_party_current pr JOIN private.source_persona hp ON hp.id=pr.source_persona_id
               JOIN private.reimport_event e ON e.operation='family_create' AND e.payload->>'foraelder_persona_key'=hp.persona_key AND e.payload->'ordinal'='0'::jsonb
               JOIN private.creation_import_batch cb ON cb.batch_id=e.batch_id AND cb.import_id=p_import_id
               JOIN private.creation_import_write w ON w.import_id=p_import_id AND w.tabel='family' AND w.op='INSERT' AND w.element_id=e.element_id
                AND NOT EXISTS (SELECT 1 FROM private.creation_import_write x WHERE x.import_id=w.import_id AND x.tabel='family' AND x.pk=w.pk AND x.op='DELETE' AND x.id>w.id)
              WHERE pr.interpretation_key=v_vielse.interpretation_key AND pr.party_role='principal') THEN
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET';
        END IF;
      END IF;
      -- Personaen: i importens kilde, importens egen, en ægtefælle (spouse-mention nr. 1, ingen primary) i et gældende ægteskabsforslag
      -- (som spouse_create) og endnu uden identitet. En hovedpersona kan ikke få en række ad denne vej.
      SELECT * INTO v_persona FROM private.source_persona WHERE source_id=v_import.source_id AND persona_key=v_noegle FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_PERSONA'; END IF;
      PERFORM private.kraev_egen_persona(p_import_id,v_persona.id);
      IF NOT EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id=v_persona.id AND pm.mention_role='spouse' AND pm.ordinal=1)
         OR EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id=v_persona.id AND pm.mention_role='primary')
         OR NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp JOIN private.interpretation_current ic
                          ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted')
                         WHERE sp.source_persona_id=v_persona.id AND sp.party_role='spouse') THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_PERSONA';
      END IF;
      IF EXISTS (SELECT 1 FROM private.source_persona_identity WHERE source_persona_id=v_persona.id)
         OR EXISTS (SELECT 1 FROM private.source_persona_identity_event WHERE source_persona_id=v_persona.id) THEN
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_PERSONA_BUNDET';
      END IF;
      IF v_d->>'art'<>'doedsgrundlag' THEN v_personaer:=v_personaer||v_persona.id; END IF;
      v_vaerdi:=v_d->'vaerdi'; v_person_id:=NULL;
      IF v_d->>'art'='identitet' THEN
        IF v_vaerdi='{"grundlag":"ny_person"}'::jsonb AND NOT v_d ? 'person_id' THEN
          NULL;
        ELSIF v_vaerdi='{"grundlag":"kort_samme"}'::jsonb AND jsonb_typeof(v_d->'person_id')='number'
              AND coalesce(v_d->>'person_id','') ~ '^-?[0-9]{1,19}$'
              AND (v_d->>'person_id')::numeric BETWEEN -9223372036854775808 AND 9223372036854775807 THEN
          v_person_id:=(v_d->>'person_id')::bigint;
          -- Stabilisér den offentlige person mod samtidig purge; importens egen person er ikke en kort_samme-person (som i identity_rule).
          PERFORM 1 FROM public.person WHERE id=v_person_id FOR SHARE;
          IF NOT FOUND OR NOT public.person_offentlig(v_person_id)
             OR EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=p_import_id AND w.tabel='person' AND w.op='INSERT'
                         AND w.pk=jsonb_build_object('id',v_person_id)) THEN
            RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
          END IF;
        ELSIF v_vaerdi->>'grundlag'='klynge' AND NOT v_d ? 'person_id' AND v_vaerdi ?& ARRAY['klynge','oprettelsespost']
              AND v_vaerdi-ARRAY['grundlag','klynge','oprettelsespost']='{}'::jsonb
              AND jsonb_typeof(v_vaerdi->'klynge')='string' AND coalesce(v_vaerdi->>'klynge','') ~ '^[0-9a-f]{64}$'
              AND jsonb_typeof(v_vaerdi->'oprettelsespost')='string' AND btrim(v_vaerdi->>'oprettelsespost')<>''
              AND v_vaerdi->>'oprettelsespost' IS DISTINCT FROM v_d->>'noegle' THEN
          -- K2/F1b: klyngen for en ægtefælle med egen hovedpost. Oprettelsesposten er en hovedpost (primary-mention) i importens egen skriveliste,
          -- står i kørslen som ny_person eller som klynge på sig selv med samme sha, og dens accepterede identitet er importens egen person.
          SELECT * INTO v_op_persona FROM private.source_persona WHERE source_id=v_import.source_id AND persona_key=v_vaerdi->>'oprettelsespost' FOR SHARE;
          IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG'; END IF;
          PERFORM private.kraev_egen_persona(p_import_id,v_op_persona.id);
          SELECT * INTO v_op FROM private.creation_import_disposition WHERE import_id=p_import_id AND koersel=v_import.koersel AND art='identitet'
             AND noegle=v_op_persona.persona_key AND pakke_sha256=v_godkendelse.s3_pakke_sha256;
          IF NOT FOUND OR v_op.person_id IS NOT NULL
             OR NOT EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id=v_op_persona.id AND pm.mention_role='primary')
             OR ((v_op.vaerdi='{"grundlag":"ny_person"}'::jsonb
                  OR (v_op.vaerdi->>'grundlag'='klynge' AND v_op.vaerdi->>'klynge' IS NOT DISTINCT FROM v_vaerdi->>'klynge'
                      AND v_op.vaerdi->>'oprettelsespost' IS NOT DISTINCT FROM v_op.noegle))) IS NOT TRUE
             OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity oi JOIN private.creation_import_write w
                              ON w.import_id=p_import_id AND w.tabel='person' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',oi.canonical_person_id)
                             WHERE oi.source_persona_id=v_op_persona.id AND oi.decision_status='accepted'
                               -- Samme oprindelsesbevis som check_import_regel: S5 oprettede netop denne person til netop oprettelsesposten.
                               AND EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch cb
                                             ON cb.batch_id=e.batch_id AND cb.import_id=p_import_id
                                            WHERE e.operation='person_from_persona' AND e.canonical_person_id=oi.canonical_person_id
                                              AND e.payload->>'source_persona_id'=v_op_persona.id::text)) THEN
            RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
          END IF;
        ELSE
          RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
        END IF;
      ELSIF v_d->>'art'='doedsgrundlag' AND (v_d ? 'person_id' OR v_vaerdi-ARRAY['valg','grundlag_sha256']<>'{}'::jsonb
            OR NOT v_vaerdi ?& ARRAY['valg','grundlag_sha256'] OR v_vaerdi->'valg' IS DISTINCT FROM '"afdoed"'::jsonb
            OR jsonb_typeof(v_vaerdi->'grundlag_sha256') IS DISTINCT FROM 'string' OR coalesce(v_vaerdi->>'grundlag_sha256','') !~ '^[0-9a-f]{64}$') THEN
        -- Serveren genberegner ikke grundlaget her; spouse_create gør det og afviser et forældet kort (SPOUSE_CREATE_KORT_FORAELDET).
        RAISE EXCEPTION 'IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG';
      END IF;
      INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,person_id,pakke_sha256,afgjort_af)
      VALUES (p_import_id,v_import.koersel,v_d->>'art',v_d->>'noegle',v_vaerdi,v_person_id,v_godkendelse.s3_pakke_sha256,p_actor);
    END LOOP;
    -- Sammenhængen pr. ægtefælle, målt på kørslens samlede rækker (hovedgodkendelsen, tidligere tillæg og dette), når alle er skrevet: »nej« til en vielse
    -- kan ikke stå sammen med en identitetsrække eller et »ja« til en anden vielse, og et »ja« kræver en identitetsrække. Fejlen ruller hele tillægget tilbage.
    FOR v_tjek IN
      SELECT coalesce(v.nej,false) AS nej,coalesce(v.ja,false) AS ja,EXISTS (SELECT 1 FROM private.creation_import_disposition d
               WHERE d.import_id=p_import_id AND d.koersel=v_import.koersel AND d.art='identitet' AND d.noegle=p.persona_key) AS identitet
        FROM private.source_persona p CROSS JOIN LATERAL (
          SELECT bool_or(d.vaerdi->>'valg'='disposition') AS nej,bool_or(d.vaerdi->>'valg'='familie') AS ja
            FROM private.interpretation_party_current sp
            JOIN private.interpretation_current ic ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status<>'rejected'
            JOIN private.creation_import_disposition d ON d.import_id=p_import_id AND d.koersel=v_import.koersel AND d.art='aegteskab'
                                                      AND d.noegle=private.import_vielse_noegle(ic.id)
           WHERE sp.source_persona_id=p.id AND sp.party_role='spouse') v
       WHERE p.id=ANY(v_personaer) LOOP
      IF v_tjek.nej AND (v_tjek.ja OR v_tjek.identitet) THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_UDELUKKER'; END IF;
      IF v_tjek.ja AND NOT v_tjek.identitet THEN RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_UDEN_IDENTITET'; END IF;
    END LOOP;
  END IF;

  v_receipt:=jsonb_build_object('status',v_status,'import_id',p_import_id,'koersel',v_import.koersel,
    's3_pakke_sha256',p_payload->>'s3_pakke_sha256','afgoerelse_sha256',p_payload->>'afgoerelse_sha256','antal',v_antal);
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'import_godkendelse' OR v_event.payload->>'authorized_payload_sha256' IS DISTINCT FROM v_payload_sha THEN
      RAISE EXCEPTION 'IMPORT_GODKENDELSE_DRIFT';
    END IF;
    -- Replay af samme element i samme batch: den gemte kvittering (hændelsens after_sha256), ikke den genberegnede status.
    RETURN v_event.payload->'result_receipt';
  END IF;
  INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'import_godkendelse',
    jsonb_build_object('authorized_payload_sha256',v_payload_sha,'result_receipt',v_receipt),
    private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;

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
  -- import-l1b-rester (d): tillægsgodkendelsen (nøglen tillaeg_til) er sin egen vej; basens vej nedenfor er uændret.
  IF jsonb_typeof(p_payload)='object' AND p_payload ? 'tillaeg_til' THEN
    RETURN private.import_godkendelse_tillaeg(p_batch_id,p_element_id,p_payload,v_import.id,v_actor);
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
    PERFORM private.kraev_samme_person_mulig(v_import.id,p_payload->'dispositioner');
    INSERT INTO private.creation_import_godkendelse(
      import_id,koersel,s3_pakke_sha256,afgoerelse_sha256,s3_batch_ids,payload_sha256)
    VALUES (v_import.id,v_import.koersel,p_payload->>'s3_pakke_sha256',p_payload->>'afgoerelse_sha256',v_batch_ids,v_payload_sha);
    FOR v_disposition IN SELECT value FROM jsonb_array_elements(p_payload->'dispositioner') LOOP
      IF jsonb_typeof(v_disposition) IS DISTINCT FROM 'object'
         OR v_disposition-ARRAY['art','noegle','vaerdi','person_id']<>'{}'::jsonb
         OR coalesce(v_disposition->>'art','') NOT IN ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag','vielse_konfidens','samme_person')
         OR jsonb_typeof(v_disposition->'noegle') IS DISTINCT FROM 'string'
         OR coalesce(btrim(v_disposition->>'noegle'),'')='' OR btrim(v_disposition->>'noegle') ~* '^([+-]?[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'
         OR jsonb_typeof(v_disposition->'vaerdi') IS DISTINCT FROM 'object'
         OR jsonb_path_exists(v_disposition->'vaerdi',
           'strict $.** ? (@.type() == "object").keyvalue() ? (@.key like_regex "(^|_)ids?$" flag "i")')
         OR jsonb_path_exists(v_disposition->'vaerdi',
           'strict $.** ? (@.type() == "string" && @ like_regex "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$" flag "i")')
         OR (v_disposition ? 'person_id' AND (v_disposition->>'art' NOT IN ('identitet','prod_person','samme_person')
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
         OR (v_disposition->>'art'='samme_person'
          AND NOT private.samme_person_vaerdi_ok(v_disposition->>'noegle',v_disposition->'vaerdi',v_disposition ? 'person_id'))
         OR (v_disposition->>'art'='vielse_konfidens'
          AND NOT private.vielse_konfidens_ok(v_import.source_id,v_disposition,p_payload->'dispositioner'))
         OR (v_disposition->>'art'='doedsgrundlag'
          AND private.import_doedskort_ok(v_import.id,v_disposition->'vaerdi',v_disposition ? 'person_id') IS NOT TRUE)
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

CREATE OR REPLACE FUNCTION private.udskyd_partner(p_family_id bigint,p_person_id bigint,p_ordinal integer,
  p_konfidens text,p_interpretation_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_guc text:=coalesce(current_setting('app.creation_import_batch',true),'');
  v_element text:=nullif(btrim(coalesce(current_setting('app.creation_import_element',true),'')),'');
  v_batch uuid; v_import uuid; v_int private.interpretation%ROWTYPE;
BEGIN
  IF v_guc !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RAISE EXCEPTION 'IMPORT_UDSKUDT_IMPORT_KRAEVET';
  END IF;
  v_batch:=v_guc::uuid;
  SELECT c.import_id INTO v_import FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
   WHERE c.batch_id=v_batch AND b.status='open' AND c.begin_xid=pg_current_xact_id();
  IF v_import IS NULL THEN RAISE EXCEPTION 'IMPORT_UDSKUDT_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'UDSKUDT_ISOLATION'; END IF;
  IF p_family_id IS NULL OR p_person_id IS NULL OR p_interpretation_id IS NULL OR v_element IS NULL
     OR p_ordinal<1 THEN
    RAISE EXCEPTION 'IMPORT_UDSKUDT_UGYLDIG';
  END IF;
  IF p_konfidens IS NOT NULL AND p_konfidens NOT IN ('sikker','sandsynlig','formodet','omstridt') THEN
    RAISE EXCEPTION 'IMPORT_UDSKUDT_UGYLDIG' USING DETAIL='konfidens';
  END IF;
  SELECT * INTO v_int FROM private.interpretation WHERE id=p_interpretation_id;
  IF NOT FOUND OR v_int.predicate<>'relation.marriage'
     OR NOT EXISTS (SELECT 1 FROM public.family WHERE id=p_family_id)
     OR NOT EXISTS (SELECT 1 FROM public.person WHERE id=p_person_id)
     OR EXISTS (SELECT 1 FROM public.family_member WHERE family_id=p_family_id AND person_id=p_person_id) THEN
    RAISE EXCEPTION 'IMPORT_UDSKUDT_UGYLDIG';
  END IF;
  -- Familien skal være importens egen (INSERT på skrivelisten, som kraev_egen_person for personer).
  IF NOT EXISTS (SELECT 1 FROM private.creation_import_write w
                  WHERE w.import_id=v_import AND w.tabel='family' AND w.op='INSERT'
                    AND w.pk=jsonb_build_object('id',p_family_id)) THEN
    RAISE EXCEPTION 'IMPORT_FAMILIE_FREMMED';
  END IF;
  -- Fortolkningen skal være den gældende, accepterede version, og dens afgjorte familie skal være denne.
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_current c
                  WHERE c.id=p_interpretation_id AND c.status='accepted') THEN
    RAISE EXCEPTION 'UDSKUDT_FORTOLKNING_IKKE_GAELDENDE';
  END IF;
  IF v_int.decision_evidence->>'family_id' IS DISTINCT FROM p_family_id::text THEN
    RAISE EXCEPTION 'UDSKUDT_FORTOLKNING_FORKERT_FAMILIE';
  END IF;
  IF NOT public.person_offentlig(p_person_id) THEN
    -- Skjult i forvejen: kalderen skriver rækken selv, men kun for en person, importen selv har oprettet.
    PERFORM private.kraev_egen_person(v_import,p_person_id);
    RETURN false;
  END IF;
  INSERT INTO private.creation_import_udskudt(import_id,batch_id,element_id,family_id,person_id,ordinal,konfidens,
    person_sha256,interpretation_id,interpretation_version)
  VALUES (v_import,v_batch,v_element,p_family_id,p_person_id,p_ordinal,p_konfidens,
    private.creation_import_after_sha('person',jsonb_build_object('id',p_person_id)),p_interpretation_id,v_int.version);
  RETURN true;
END $$;

CREATE OR REPLACE FUNCTION private.udskudte_skriv(p_import_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_guc text:=coalesce(current_setting('app.creation_import_batch',true),'');
  v_import uuid; v_actor uuid; v_actor_name text; v_persons bigint[]; v_alle bigint[]; r record; g record;
  v_prev jsonb; v_item jsonb; v_pr uuid; v_n integer:=0; v_rows integer;
BEGIN
  IF v_guc !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RAISE EXCEPTION 'IMPORT_UDSKUDT_IMPORT_KRAEVET';
  END IF;
  SELECT c.import_id INTO v_import FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
   WHERE c.batch_id=v_guc::uuid AND b.status='open' AND c.begin_xid=pg_current_xact_id();
  IF v_import IS NULL OR v_import IS DISTINCT FROM p_import_id THEN RAISE EXCEPTION 'IMPORT_UDSKUDT_IMPORT_KRAEVET'; END IF;
  -- Som de øvrige importwritere: gruppen og person_offentlig læses efter advisory-låsen, så under REPEATABLE READ
  -- ville en snapshot fra før låsen kunne overse et skjult medlem, der blev committet imellem.
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'UDSKUDT_ISOLATION'; END IF;
  v_actor:=private.require_reimport_writer_editor();
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text) INTO v_actor_name
    FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'IMPORT_UDSKUDT_UGYLDIG'; END IF;

  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  SELECT array_agg(DISTINCT u.person_id ORDER BY u.person_id) INTO v_persons
    FROM private.creation_import_udskudt u WHERE u.import_id=p_import_id AND u.status='forberedt';
  IF v_persons IS NULL THEN RETURN 0; END IF;
  -- Alle personer, der skal låses: de blokerende, deres samme_som-grupper og familiernes øvrige medlemmer.
  SELECT array_agg(DISTINCT x ORDER BY x) INTO v_alle FROM (
    SELECT gr.pid AS x FROM unnest(v_persons) p(id) CROSS JOIN LATERAL public._samme_som_gruppe(p.id) gr
    UNION
    SELECT m.person_id FROM public.family_member m
     WHERE m.family_id IN (SELECT u.family_id FROM private.creation_import_udskudt u
                            WHERE u.import_id=p_import_id AND u.status='forberedt')) q;
  PERFORM private.lock_identity_people(v_alle);
  PERFORM private.lock_family_rows(v_alle);
  PERFORM 1 FROM private.creation_import_udskudt u WHERE u.import_id=p_import_id AND u.status='forberedt'
   ORDER BY u.family_id,u.person_id,u.id FOR UPDATE;

  -- Validering før alle skrivninger.
  FOR r IN SELECT u.* FROM private.creation_import_udskudt u WHERE u.import_id=p_import_id AND u.status='forberedt'
            ORDER BY u.family_id,u.person_id,u.id LOOP
    IF private.creation_import_after_sha('person',jsonb_build_object('id',r.person_id)) IS DISTINCT FROM r.person_sha256
       OR NOT public.person_offentlig(r.person_id)
       OR NOT EXISTS (SELECT 1 FROM public.family WHERE id=r.family_id)
       OR EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id=r.family_id AND m.person_id=r.person_id)
       OR NOT EXISTS (SELECT 1 FROM private.interpretation_current c
                       WHERE c.id=r.interpretation_id AND c.version=r.interpretation_version AND c.status='accepted') THEN
      RAISE EXCEPTION 'UDSKUDT_MAAL_AENDRET';
    END IF;
  END LOOP;

  -- Skrivefasen: fejler promotionen, rulles hele kaldet tilbage (kalderens transaktion/savepoint).
  BEGIN
    FOR r IN SELECT u.* FROM private.creation_import_udskudt u WHERE u.import_id=p_import_id AND u.status='forberedt'
              ORDER BY u.family_id,u.person_id,u.id LOOP
      INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
      VALUES (r.family_id,r.person_id,'partner',r.ordinal,r.konfidens);
    END LOOP;
    FOR g IN SELECT DISTINCT u.family_id,u.interpretation_id FROM private.creation_import_udskudt u
              WHERE u.import_id=p_import_id AND u.status='forberedt' ORDER BY u.family_id,u.interpretation_id LOOP
      v_prev:=private.preview_relation_promotions(
        (SELECT i.source_id FROM private.interpretation i WHERE i.id=g.interpretation_id),
        jsonb_build_array(jsonb_build_object('interpretation_id',g.interpretation_id::text,'family_id',g.family_id)),false);
      v_item:=v_prev->'items'->0;
      -- RELATION_PROMOTION_ALREADY_APPLIED (netop denne tilstand er allerede bundet) er også en afvigelse: en genaktivering
      -- efter »skjul igen« hører til Task 16 og skal beslutte, hvordan en eksisterende binding genbruges.
      IF coalesce((v_item->>'eligible')::boolean,false) THEN
        INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,
          evidence,promoted_by,promoted_by_name)
        VALUES (g.interpretation_id,v_item->>'rule_key',(v_item->>'rule_version')::integer,NULL,'family',g.family_id,
          jsonb_build_object('promotion_kind','structural_family','family_id',g.family_id,
            'vielse_fact_id',(v_item->>'vielse_fact_id')::bigint,'state_sha256',v_item->>'state_sha256',
            'preview_sha256',v_prev->>'preview_sha256','supersedes_promotion_id',v_item->>'supersedes_promotion_id'),
          v_actor,v_actor_name)
        RETURNING id INTO v_pr;
      ELSE
        RAISE EXCEPTION 'UDSKUDT_MAAL_AENDRET' USING DETAIL=coalesce(v_item->>'reason_code','RELATION_PROMOTION_STRUCTURE_INVALID');
      END IF;
      UPDATE private.creation_import_udskudt u SET status='skrevet',promotion_id=v_pr,skrevet_at=clock_timestamp()
       WHERE u.import_id=p_import_id AND u.family_id=g.family_id AND u.interpretation_id=g.interpretation_id
         AND u.status='forberedt';
      GET DIAGNOSTICS v_rows=ROW_COUNT;
      v_n:=v_n+v_rows;
    END LOOP;
  END;
  RETURN v_n;
END $$;

CREATE OR REPLACE FUNCTION private.check_import_regel(p_source_persona_id uuid,p_canonical_person_id bigint,
  p_expected_version integer,p_decision_status text,p_evidence jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_grundlag text; v_batch text; v_import private.creation_import%ROWTYPE; v_persona private.source_persona%ROWTYPE;
  v_pakke text; v_disp private.creation_import_disposition%ROWTYPE; v_op private.creation_import_disposition%ROWTYPE;
  v_noegler text[]; v_graense integer; v_praefiks text; v_g jsonb;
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
    -- import-l1b-rester (K2/F1b): oprettelsesposten står som klynge på sig selv; for et medlem, der er en relationspersona (ægtefælle: spouse-
    -- mention nr. 1, ingen primary-mention), må den i stedet stå som ny_person (en hovedpost, der stod alene i led A). Alle andre medlemmer: uændret.
    IF NOT FOUND OR v_op.person_id IS NOT NULL
       OR ((v_op.vaerdi->>'grundlag'='klynge' AND v_op.vaerdi->>'klynge' IS NOT DISTINCT FROM p_evidence->>'klynge'
            AND v_op.vaerdi->>'oprettelsespost' IS NOT DISTINCT FROM v_op.noegle)
           OR (v_op.vaerdi='{"grundlag":"ny_person"}'::jsonb
               AND EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=v_persona.id AND rm.mention_role='spouse' AND rm.ordinal=1)
       AND NOT EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=v_persona.id AND rm.mention_role='primary'))) IS NOT TRUE THEN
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
  -- import-l1b-rester (dødsgrundlag): importen omfatter kun afdøde. Målpersonen skal selv være registreret som afdød (levende=false; levende og uafklaret afvises,
  -- ellers ville bindingen bestå, hvis personen senere blev sat til afdød), og personaen skal have sit EGET dødsgrundlag: reglen (person_from_persona_grundlag
  -- med batchprofilens dødsgrænse) er opfyldt, eller kørslens godkendelse har et dødskort på det aktuelle grundlag. Kortets nøgle er persona_key (ægtefælle,
  -- som i spouse_create) eller record_key (hovedpost, som i S5). Ingen dødsgrænse = afvist.
  IF (SELECT levende FROM public.person WHERE id=p_canonical_person_id) IS DISTINCT FROM false THEN RAISE EXCEPTION 'IMPORT_REGEL_MAALPERSON_IKKE_AFDOED'; END IF;
  SELECT private.person_from_persona_graense(w.writer_config),w.writer_config->>'persona_key_prefix',
         private.doedsgrundlag_for_persona(v_persona.id,w.writer_config) INTO v_graense,v_praefiks,v_g
    FROM private.reimport_batch b JOIN private.reimport_writer_profile w
      ON w.source_id=b.source_id AND w.profile_id=b.profile_id AND w.profile_sha256=b.profile_sha256 WHERE b.id=v_batch::uuid;
  IF v_graense IS NULL OR ((v_g->>'regel_opfyldt')::boolean OR EXISTS (
       SELECT 1 FROM private.creation_import_disposition d
        WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='doedsgrundlag' AND d.pakke_sha256=v_pakke
          AND (d.noegle=v_persona.persona_key OR v_praefiks||d.noegle=v_persona.persona_key)
          AND d.vaerdi=jsonb_build_object('valg','afdoed','grundlag_sha256',v_g->>'sha256'))) IS NOT TRUE THEN
    RAISE EXCEPTION 'IMPORT_REGEL_DOEDSGRUNDLAG';
  END IF;
  -- import-l1b-rester (d): en ægtefælle uden egen hovedpost bindes kun, når alle hendes vielser er afgjort med »ja«.
  IF NOT EXISTS (SELECT 1 FROM private.source_persona_mention rm WHERE rm.persona_id=v_persona.id AND rm.mention_role='primary')
     AND NOT private.import_vielser_er_familie(v_import.id,v_persona.id) THEN
    RAISE EXCEPTION 'IMPORT_VIELSE_IKKE_FAMILIE';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.red_apply_reimport_family_create(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_actor_name text; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_forelder private.source_persona%ROWTYPE; v_forelder_person bigint; v_ordinal integer;
  v_aeg private.source_persona%ROWTYPE; v_aeg_person bigint; v_aeg_egen boolean:=false; v_vielse private.interpretation%ROWTYPE;
  v_occ uuid; v_klausul uuid; v_klausul_n integer; v_klausul_tekst boolean; v_b jsonb; v_barn private.source_persona%ROWTYPE; v_barn_person bigint;
  v_par jsonb; v_klausul_par jsonb; v_ref jsonb; v_ref_ny jsonb; v_konfidens text; v_fam bigint; v_alle bigint[]:='{}'; v_boern jsonb:='[]'::jsonb;
  v_born_rows jsonb:='[]'::jsonb; v_key uuid; v_id uuid; v_ny uuid; v_sha text; v_rule_ver integer; v_receipt jsonb; v_status text:='oprettet';
  v_pakke text; v_gaeldende private.interpretation%ROWTYPE; v_aegtl jsonb; v_reuse bigint; v_barn_ids bigint[]:='{}'; v_mor boolean; v_overskrift jsonb;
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
  v_mor:=private.import_har_profilvalg(v_import.id,ARRAY['mor_af_overskrift']);
  IF NOT v_mor AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'born') b WHERE b ? 'overskrift') THEN
    RAISE EXCEPTION 'FAMILY_CREATE_PAYLOAD_UGYLDIG';
  END IF;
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
    -- import-maaling: spændet er et udsnit af klausulen, målt i forekomstens tekst. Præcis én klausul skal omslutte det, med samme tekst på stedet.
    SELECT count(*),min(k.observation_id::text)::uuid,bool_and(k.samme_tekst) INTO v_klausul_n,v_klausul,v_klausul_tekst
      FROM private.boerneklausul_observation(v_occ,(p_payload#>>'{boerneklausul,char_from}')::integer,(p_payload#>>'{boerneklausul,char_to}')::integer) k;
    IF v_klausul_n=0 THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_UKENDT'; END IF;
    IF v_klausul_n>1 THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_FLERTYDIG'; END IF;
    IF v_klausul_tekst IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAMILY_CREATE_KLAUSUL_TEKST'; END IF;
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
    IF v_mor THEN v_aegtl:=private.foraelder_vielser(v_import.id,v_forelder.id);
    ELSIF private.family_barn_ordinal(v_aegtl) IS DISTINCT FROM v_ordinal THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE'; END IF;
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
      IF v_mor THEN
        v_overskrift:=private.barn_overskrift(v_batch.source_id,v_b->>'record_key');
        IF v_b->'overskrift' IS DISTINCT FROM coalesce(v_overskrift-'navn','null'::jsonb) THEN RAISE EXCEPTION 'FAMILY_CREATE_OVERSKRIFT'; END IF;
        IF private.barn_ordinal_af_overskrift(v_aegtl,(v_overskrift->>'nummer')::integer,v_overskrift->>'navn') IS DISTINCT FROM v_ordinal THEN
          RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE';
        END IF;
      END IF;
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
  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
    VALUES (v_fam,v_forelder_person,'partner',NULLIF(v_ordinal,0),private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'));
  IF v_aeg_egen THEN
    INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
      VALUES (v_fam,v_aeg_person,'partner',v_ordinal,private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'));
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
    -- Task 17: en genåbnet kørsel har sin egen nøgle; kørsel 1 beholder nøglen uændret. (Siden import-l1b-rester sletter fortrydelsen både den
    -- foreslåede version 1 og den accepterede, så nøglen er ikke længere nødvendig for at undgå et sammenstød.)
    v_key:=private.deterministic_uuid((jsonb_build_object('kind','boerneklausul','import_id',v_import.id,'element',p_element_id)
      ||CASE WHEN v_import.koersel>1 THEN jsonb_build_object('koersel',v_import.koersel) ELSE '{}'::jsonb END)::text);
    v_id:=gen_random_uuid();
    INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,
      schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    VALUES (v_id,v_key,1,v_batch.source_id,NULL,'relation','relation.child',jsonb_build_object('ref',v_ref,'boern',v_boern),
            'boerneklausul-v1','deterministic',1,'proposed','boerneklausul-v1',v_forelder.created_run_id);
    INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) VALUES (v_id,v_klausul,'supporting',1);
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

CREATE OR REPLACE FUNCTION public.red_apply_reimport_family_marriage(p_batch_id uuid,p_element_id text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_actor uuid; v_actor_name text; v_batch private.reimport_batch%ROWTYPE; v_auth private.reimport_authorization%ROWTYPE;
  v_import private.creation_import%ROWTYPE; v_godkendelse private.creation_import_godkendelse%ROWTYPE; v_event record;
  v_forelder private.source_persona%ROWTYPE; v_forelder_person bigint; v_ordinal integer; v_aeg private.source_persona%ROWTYPE; v_aeg_person bigint;
  v_vielse private.interpretation%ROWTYPE; v_occ uuid; v_pakke text; v_fam bigint; v_fam_antal integer; v_alle bigint[];
  v_prev jsonb; v_item jsonb; v_sha text; v_receipt jsonb; v_status text:='oprettet'; v_promotion text; v_har_aeg boolean; v_udskudt boolean;
  v_n_pr integer; v_n_pr_ok integer; v_q integer; v_q_alle integer;
BEGIN
  v_actor:=private.require_reimport_writer_editor();
  -- Låseorden (B44, »låseordenen i import-fortryd-l1b«): samme_som-advisory (P2) før change_set AE (P7), før al anden DML.
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  SELECT * INTO v_auth FROM private.reimport_authorization WHERE id=v_batch.authorization_id;
  IF p_element_id IS NULL OR p_element_id !~ '^family_marriage:.+$' OR p_payload IS NULL
     OR v_auth.authorized_elements->p_element_id IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF NOT private.family_marriage_payload_ok(p_element_id,p_payload,v_batch.source_id) THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PAYLOAD_UGYLDIG'; END IF;
  v_ordinal:=(p_payload->>'ordinal')::integer;
  -- Genafspilning i samme batch: samme element og samme payload giver den lagrede kvittering.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN
    IF v_event.operation IS DISTINCT FROM 'family_marriage' OR (v_event.payload-'result_receipt') IS DISTINCT FROM p_payload THEN
      RAISE EXCEPTION 'FAMILY_MARRIAGE_DRIFT';
    END IF;
    RETURN v_event.payload->'result_receipt';
  END IF;
  SELECT * INTO v_godkendelse FROM private.creation_import_godkendelse WHERE import_id=v_import.id AND koersel=v_import.koersel;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_GODKENDELSE_MANGLER'; END IF;
  v_pakke:=v_godkendelse.s3_pakke_sha256;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-identity-candidates:'||v_batch.source_id::text,0));

  -- Hovedpersonen: importens egen persona med en accepteret identitetsbinding.
  SELECT * INTO v_forelder FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'foraelder_persona_key' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UKENDT'; END IF;
  PERFORM private.kraev_egen_persona(v_import.id,v_forelder.id);
  SELECT canonical_person_id INTO v_forelder_person FROM private.source_persona_identity WHERE source_persona_id=v_forelder.id AND decision_status='accepted';
  IF v_forelder_person IS NULL THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UBUNDET'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_forelder_person);

  -- Familien fra element 1: skrivelistens family_create-element med samme hex, og den findes endnu.
  SELECT count(*),min((w.pk->>'id')::bigint) INTO v_fam_antal,v_fam
    FROM private.creation_import_write w
   WHERE w.import_id=v_import.id AND w.tabel='family' AND w.op='INSERT'
     AND w.element_id='family_create:'||substr(p_element_id,length('family_marriage:')+1)
     AND EXISTS (SELECT 1 FROM public.family f WHERE f.id=(w.pk->>'id')::bigint);
  IF v_fam_antal<>1 THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_FAMILIE_MANGLER'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_forelder_person AND rolle='partner' AND ordinal=v_ordinal) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_FAMILIE_HOVEDPERSON';
  END IF;

  -- Vielsen: den gældende version for netop denne nøgle, hovedpersonen som principal; skal være accepteret som familie af importen selv.
  SELECT ic.* INTO v_vielse FROM private.interpretation_current ic
    JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
   WHERE ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted') AND pr.source_persona_id=v_forelder.id
     AND private.import_vielse_noegle(ic.id)=p_payload->>'vielse_noegle';
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_VIELSE_UKENDT'; END IF;
  IF v_vielse.status<>'accepted' OR v_vielse.decision_evidence->>'rule' IS DISTINCT FROM 'familie-accept-v1'
     OR v_vielse.decision_evidence->>'package_sha256' IS DISTINCT FROM v_pakke
     OR NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import.id AND w.tabel='private.interpretation'
                      AND w.op='INSERT' AND w.pk=jsonb_build_object('id',v_vielse.id)) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_IKKE_ACCEPTERET';
  END IF;
  IF v_vielse.decision_evidence->>'family_id' IS DISTINCT FROM v_fam::text THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_ANDEN_FAMILIE'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.creation_import_disposition d
                  WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='aegteskab' AND d.noegle=p_payload->>'vielse_noegle'
                    AND d.pakke_sha256=v_pakke AND d.vaerdi='{"valg":"familie"}'::jsonb) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_VIELSE_UDEN_FAMILIE';
  END IF;
  SELECT o.occurrence_id INTO v_occ FROM private.interpretation_observation io JOIN private.source_observation o ON o.id=io.observation_id
   WHERE io.interpretation_id=v_vielse.id AND io.evidence_role='supporting' AND io.ordinal=1;
  IF (SELECT mo.marriage_ordinal FROM private.relation_marriage_ordinals(v_occ) mo WHERE mo.interpretation_key=v_vielse.interpretation_key)
     IS DISTINCT FROM v_ordinal THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_ORDINAL';
  END IF;

  -- Ægtefællen: ægtefælle-part i netop denne vielse med en accepteret identitetsbinding.
  SELECT * INTO v_aeg FROM private.source_persona WHERE source_id=v_batch.source_id AND persona_key=p_payload->>'aegtefaelle_persona_key';
  IF NOT FOUND THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UKENDT'; END IF;
  IF NOT EXISTS (SELECT 1 FROM private.interpretation_party_current sp WHERE sp.interpretation_key=v_vielse.interpretation_key
                    AND sp.party_role='spouse' AND sp.source_persona_id=v_aeg.id) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_IKKE_AEGTEFAELLE';
  END IF;
  SELECT canonical_person_id INTO v_aeg_person FROM private.source_persona_identity WHERE source_persona_id=v_aeg.id AND decision_status='accepted';
  IF v_aeg_person IS NULL THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_PERSONA_UBUNDET'; END IF;
  IF v_aeg_person=v_forelder_person THEN RAISE EXCEPTION 'FAMILY_MARRIAGE_IKKE_AEGTEFAELLE'; END IF;
  v_har_aeg:=EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_aeg_person AND rolle='partner' AND ordinal=v_ordinal);
  IF NOT v_har_aeg AND EXISTS (SELECT 1 FROM public.family_member WHERE family_id=v_fam AND person_id=v_aeg_person) THEN
    RAISE EXCEPTION 'FAMILY_MARRIAGE_AFVIGER';
  END IF;
  IF NOT v_har_aeg AND NOT public.person_offentlig(v_aeg_person) THEN
    PERFORM private.kraev_egen_person(v_import.id,v_aeg_person);       -- skjult prod-person: IMPORT_PERSON_FREMMED
  END IF;

  -- Genkørsel i en ny kørsel (B37n): først nu, efter alle kontroller; intet skrives, men resultatet skal være det samme som en førstegangskørsel.
  SELECT count(*) INTO v_n_pr FROM private.interpretation_promotion WHERE interpretation_id=v_vielse.id AND target_type='family' AND target_id=v_fam;
  v_sha:=private.relation_binding_state_sha256(v_vielse.id);
  SELECT count(*) INTO v_n_pr_ok FROM private.interpretation_promotion
   WHERE interpretation_id=v_vielse.id AND target_type='family' AND target_id=v_fam AND v_sha IS NOT NULL AND evidence->>'state_sha256'=v_sha;
  SELECT count(*) FILTER (WHERE u.status='forberedt'),count(*) INTO v_q,v_q_alle FROM private.creation_import_udskudt u
   WHERE u.import_id=v_import.id AND u.family_id=v_fam AND u.person_id=v_aeg_person AND u.interpretation_id=v_vielse.id AND u.ordinal=v_ordinal;
  IF v_n_pr>0 OR v_q_alle>0 THEN
    -- Genbrug kun for en forberedt køpost (M-2): en køpost i anden tilstand (skrevet, fjernet) er ikke »samme resultat«.
    IF NOT (  (v_har_aeg AND v_n_pr=1 AND v_n_pr_ok=1 AND v_q_alle=0)
           OR (NOT v_har_aeg AND v_n_pr=0 AND v_q=1 AND v_q_alle=1)) THEN
      RAISE EXCEPTION 'FAMILY_MARRIAGE_AFVIGER';
    END IF;
    v_promotion:=CASE WHEN v_har_aeg THEN 'skrevet' ELSE 'udskudt' END;
    v_receipt:=jsonb_build_object('status','genbrugt','family_id',v_fam,'ordinal',v_ordinal,'promotion',v_promotion,'interpretation_id',v_vielse.id);
    INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
    VALUES (p_batch_id,p_element_id,'family_marriage',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
            private.reimport_canonical_json_sha256(v_receipt));
    RETURN v_receipt;
  END IF;

  -- Låse som udskudte_skriv: samme_som-mutationen er allerede taget først (B44); personrækkerne i stigende id, derefter familierækkerne.
  v_alle:=ARRAY(SELECT DISTINCT x FROM unnest(ARRAY[v_forelder_person,v_aeg_person]) x ORDER BY x);
  PERFORM private.lock_identity_people(v_alle);
  PERFORM private.lock_family_rows(v_alle);
  SELECT coalesce(nullif(btrim(navn),''),nullif(btrim(email),''),v_actor::text) INTO v_actor_name FROM public.profiles WHERE id=v_actor;
  IF v_actor_name IS NULL THEN RAISE EXCEPTION 'EVIDENCE_ACTOR_REQUIRED'; END IF;

  -- Skrivningerne. Elementnøglen sættes først, så skrivelisten bærer den.
  PERFORM set_config('app.creation_import_element',p_element_id,true);
  IF NOT v_har_aeg THEN
    v_udskudt:=private.udskyd_partner(v_fam,v_aeg_person,v_ordinal,private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'),v_vielse.id);
    IF NOT v_udskudt THEN
      INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
        VALUES (v_fam,v_aeg_person,'partner',v_ordinal,private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'));
    END IF;
  ELSE
    v_udskudt:=false;
  END IF;
  IF v_udskudt THEN
    v_promotion:='udskudt';     -- promotionen skrives af udskudte_skriv ved aktiveringen, når partnerrækken står
  ELSE
    v_prev:=private.preview_relation_promotions(v_vielse.source_id,
      jsonb_build_array(jsonb_build_object('interpretation_id',v_vielse.id::text,'family_id',v_fam)),false);
    v_item:=v_prev->'items'->0;
    IF NOT coalesce((v_item->>'eligible')::boolean,false) THEN
      RAISE EXCEPTION 'FAMILY_MARRIAGE_PROMOTION_UGYLDIG' USING DETAIL=coalesce(v_item->>'reason_code','RELATION_PROMOTION_STRUCTURE_INVALID');
    END IF;
    INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,batch_id,target_type,target_id,evidence,promoted_by,promoted_by_name)
    VALUES (v_vielse.id,v_item->>'rule_key',(v_item->>'rule_version')::integer,NULL,'family',v_fam,
            jsonb_build_object('promotion_kind','structural_family','family_id',v_fam,'vielse_fact_id',(v_item->>'vielse_fact_id')::bigint,
                               'state_sha256',v_item->>'state_sha256','preview_sha256',v_prev->>'preview_sha256',
                               'supersedes_promotion_id',v_item->>'supersedes_promotion_id'),v_actor,v_actor_name);
    v_promotion:='skrevet';
  END IF;

  -- B37e: kvitteringen bærer ingen person-id; hændelsen er knyttet til forælderen (personsletningen finder den, S41a).
  v_receipt:=jsonb_build_object('status',v_status,'family_id',v_fam,'ordinal',v_ordinal,'promotion',v_promotion,'interpretation_id',v_vielse.id);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'family_marriage',v_forelder_person,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;

DO $ti_aar_floruit$
DECLARE v_pid bigint;
BEGIN
  FOREACH v_pid IN ARRAY current_setting('ti_aar.partnere')::bigint[] LOOP
    PERFORM public.regen_person_floruit(v_pid);
  END LOOP;
END
$ti_aar_floruit$;
DROP FUNCTION IF EXISTS private.person_nyligt_doed(bigint), private.person_grundregel(bigint), public.regen_gruppens_familier(bigint);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
