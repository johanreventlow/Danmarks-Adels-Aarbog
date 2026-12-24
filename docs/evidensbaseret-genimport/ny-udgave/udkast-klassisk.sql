-- UDKAST. Må ikke køres i prod. Prøves kun i en engangsklynge: python3 tools/ny-udgave/proev_udkast.py
--
-- Ældre udgaver i klassisk form (spec 2026-12-24-ny-udgave-bardenfleth-design.md, afsnit 4: D1-D9). Alt nyt vælges i
-- profilen eller i en ny disposition; uden valget er adfærden uændret.
--
-- Ændringer i bestående funktioner står som navngivne rettelser (pg_temp.ret): den gamle tekst skal findes præcis én
-- gang, ellers stopper udkastet. Så overskriver det ikke lydløst en nyere krop. Ved indførelsen skrives de færdige kroppe i
-- schema.sql og db-migrations.sql (se README.md i samme mappe).
\set ON_ERROR_STOP on
BEGIN;

CREATE FUNCTION pg_temp.ret(p_funktion regprocedure, p_gammel text, p_ny text) RETURNS void LANGUAGE plpgsql AS $ret$
DECLARE v_def text:=pg_get_functiondef(p_funktion); v_antal integer;
BEGIN
  v_antal:=(length(v_def)-length(replace(v_def,p_gammel,'')))/length(p_gammel);
  IF v_antal<>1 THEN RAISE EXCEPTION 'UDKAST_RETTELSE_PASSER_IKKE: % (% steder): %',p_funktion,v_antal,left(p_gammel,80); END IF;
  EXECUTE replace(v_def,p_gammel,p_ny);
END $ret$;

-- ===== Profilvalg =====================================================================================================
-- doedsregel_version (D1), kan_leve (D2), forslag_ophav og uafklarede_forslag (D4), mor_af_overskrift (D5). Hver nøgle har
-- én gyldig værdi; den gamle adfærd vælges ved at udelade nøglen, så en profil aldrig kan sige det samme på to måder. Dødsregel 2 tror på et
-- dødsfaktum alene og kan derfor kun vælges, når krydstjekket (uafklarede_forslag) eller et menneske (forslag_ophav) står bag oplysningen.
SELECT pg_temp.ret('private.validate_reimport_writer_config(jsonb)',
$q$'persona_key_prefix','doedsgraense']))$q$,
$q$'persona_key_prefix','doedsgraense','doedsregel_version','kan_leve','forslag_ophav','uafklarede_forslag','mor_af_overskrift']))$q$);
SELECT pg_temp.ret('private.validate_reimport_writer_config(jsonb)',
$q$    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
$q$,
$q$    AND (NOT p_writer_config ? 'doedsregel_version'
         OR (p_writer_config->'doedsregel_version'='2'::jsonb AND p_writer_config->>'doedsregel_version'='2' AND p_writer_config ? 'doedsgraense'
             AND p_writer_config ?| ARRAY['uafklarede_forslag','forslag_ophav']))
    AND (NOT p_writer_config ? 'kan_leve' OR p_writer_config->'kan_leve'='true'::jsonb)
    AND (NOT p_writer_config ? 'forslag_ophav' OR p_writer_config->'forslag_ophav'='"menneske"'::jsonb)
    AND (NOT p_writer_config ? 'uafklarede_forslag' OR p_writer_config->'uafklarede_forslag'='true'::jsonb)
    AND (NOT p_writer_config ? 'mor_af_overskrift' OR p_writer_config->'mor_af_overskrift'='true'::jsonb)
    AND jsonb_typeof(p_writer_config->'rendition_metadata')='object'
$q$);

-- Vielsens sprogform hører til relationsprofilen, hvor kildens tekstform allerede står (D5, D7).
ALTER TABLE private.relation_persona_profile ADD COLUMN vielsesform text NOT NULL DEFAULT 'moderne'
  CONSTRAINT relation_persona_profile_vielsesform CHECK (vielsesform IN ('moderne','klassisk'));

-- Har en af importens profiler et af de nævnte valg? Importen kan have flere profiler (rygrad, relationspersonaer).
CREATE FUNCTION private.import_har_profilvalg(p_import_id uuid,p_noegler text[]) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT EXISTS (SELECT 1 FROM private.creation_import i CROSS JOIN LATERAL jsonb_array_elements(i.profiles) x
                   JOIN private.reimport_writer_profile p ON p.source_id=i.source_id AND p.profile_id=x->>'profile_id'
                    AND p.profile_sha256=x->>'profile_sha256'
                  WHERE i.id=p_import_id AND p.writer_config ?| p_noegler)
$$;
REVOKE ALL ON FUNCTION private.import_har_profilvalg(uuid,text[]) FROM PUBLIC,anon,authenticated,service_role;

-- ===== D1 Dødsregel version 2 =========================================================================================
-- Version 1 ser ikke forskel på et fødselsår og andre årstal, så et dødsår efter grænsen afviser personen. Version 2: død, når der er et
-- afklaret dødsfaktum; eller når et afklaret fødselsår (person.birth) er højst grænsen og intet fødselsår, heller ikke et uafklaret, er
-- senere; eller når version 1 er opfyldt. Et uafklaret dødsfaktum beviser intet. Negative år er uafklarede, som i persona_aar_og_faktum.
--
-- Et dødsfaktum tæller kun, når nogen står bag selve oplysningen: krydstjekkets bekræftelse (D4) eller et menneskes læsning. Det afgøres på
-- fortolkningen, ikke på profilen, for en import kan have flere profiler. At et forslag senere godkendes maskinelt, er ingen bekræftelse; mærket
-- læses derfor på alle versioner. En ægtefælles dødsår er læst af en regel uden krydstjek og beviser intet alene. Et ubekræftet fødselsår fra en
-- model kan kun blokere; et år, en regel har læst i ægtefællens eget stykke, tæller som i version 1.
CREATE FUNCTION private.persona_liv_v2(p_persona uuid)
RETURNS TABLE(aar integer[],foedselsaar integer[],faktum boolean) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
  WITH ic AS (
    SELECT i.predicate,i.status IN ('proposed','accepted') AS afklaret,i.derivation_kind,
           (i.derivation_kind='human_judgement' OR EXISTS (SELECT 1 FROM private.interpretation v
             WHERE v.interpretation_key=i.interpretation_key AND v.decision_evidence->'bekraeftet'='true'::jsonb AND v.value=i.value)) AS bekraeftet,
           coalesce(CASE jsonb_typeof(i.value) WHEN 'string' THEN i.value#>>'{}' ELSE i.value->>'raw' END,'') AS tekst
      FROM private.interpretation_current i
     WHERE i.source_persona_id=p_persona AND i.predicate IN ('person.birth','person.death','person.burial')
       AND i.status IN ('proposed','accepted','unresolved')
  ), y AS (
    SELECT m[1]::integer AS aar,bool_or(ic.afklaret AND (ic.bekraeftet OR ic.derivation_kind='deterministic')) AS afklaret
      FROM ic CROSS JOIN LATERAL regexp_matches(ic.tekst,'(?<![0-9])(1[0-9][0-9][0-9]|20[0-9][0-9])(?![0-9])','g') m
     WHERE ic.predicate='person.birth' GROUP BY 1
  )
  SELECT a.aar,coalesce((SELECT array_agg(CASE WHEN y.afklaret THEN y.aar ELSE -y.aar END ORDER BY y.aar) FROM y),ARRAY[]::integer[]),
         coalesce((SELECT bool_or(ic.afklaret AND ic.bekraeftet) FROM ic WHERE ic.predicate<>'person.birth'),false)
    FROM private.persona_aar_og_faktum(p_persona) a
$$;

-- Som version 1, men sha'en dækker også fødselsårene og regelversionen: et kort fra version 1 gælder aldrig under version 2.
CREATE FUNCTION private.person_from_persona_grundlag_v2(p_persona_key text,p_aar integer[],p_foedselsaar integer[],p_faktum boolean,p_graense integer)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_v1 jsonb:=private.person_from_persona_grundlag(p_persona_key,p_aar,p_faktum,p_graense);
  v_f integer[]; v_u integer[]; v_grund jsonb;
BEGIN
  SELECT coalesce(array_agg(DISTINCT abs(y) ORDER BY abs(y)),ARRAY[]::integer[]) INTO v_f FROM unnest(coalesce(p_foedselsaar,ARRAY[]::integer[])) y;
  SELECT coalesce(array_agg(DISTINCT -y ORDER BY -y),ARRAY[]::integer[]) INTO v_u
    FROM unnest(coalesce(p_foedselsaar,ARRAY[]::integer[])) y WHERE y<0 AND NOT -y=ANY(p_foedselsaar);
  v_grund:=(v_v1-ARRAY['regel_opfyldt','sha256'])||jsonb_build_object('foedselsaar',to_jsonb(v_f),'regel',2);
  IF cardinality(v_u)>0 THEN v_grund:=v_grund||jsonb_build_object('foedselsaar_uafklaret',to_jsonb(v_u)); END IF;
  RETURN v_grund||jsonb_build_object(
    'regel_opfyldt',p_graense IS NOT NULL AND ((v_v1->>'doedsfaktum')::boolean OR (v_v1->>'regel_opfyldt')::boolean
                    OR (cardinality(v_f)>cardinality(v_u) AND NOT EXISTS (SELECT 1 FROM unnest(v_f) y WHERE y>p_graense))),
    'sha256',private.reimport_canonical_json_sha256(v_grund));
END $$;

-- Det ene sted, der vælger version. Bruges af S5, S6 og identitetskernen, så de aldrig kan bruge hver sin.
CREATE FUNCTION private.doedsgrundlag_for_persona(p_persona uuid,p_writer_config jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
DECLARE v_key text; v_aar integer[]; v_f integer[]; v_faktum boolean; v_graense integer:=private.person_from_persona_graense(p_writer_config);
BEGIN
  SELECT persona_key INTO v_key FROM private.source_persona WHERE id=p_persona;
  IF p_writer_config ? 'doedsregel_version' THEN
    SELECT l.aar,l.foedselsaar,l.faktum INTO v_aar,v_f,v_faktum FROM private.persona_liv_v2(p_persona) l;
    RETURN private.person_from_persona_grundlag_v2(v_key,v_aar,v_f,v_faktum,v_graense);
  END IF;
  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(p_persona) a;
  RETURN private.person_from_persona_grundlag(v_key,v_aar,v_faktum,v_graense);
END $$;
REVOKE ALL ON FUNCTION private.persona_liv_v2(uuid),private.person_from_persona_grundlag_v2(text,integer[],integer[],boolean,integer),
  private.doedsgrundlag_for_persona(uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;

SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(v_persona) a;   -- Minor 6: fælles med S6
  v_grund:=private.person_from_persona_grundlag(v_persona_key,v_aar,v_faktum,v_graense);
$q$,
$q$  v_grund:=private.doedsgrundlag_for_persona(v_persona,v_profil.writer_config);   -- fælles med S6 og identitetskernen
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_create(uuid,text,jsonb)',
$q$  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(v_persona.id) a;
  v_grund:=private.person_from_persona_grundlag(v_persona.persona_key,v_aar,v_faktum,v_graense);
$q$,
$q$  v_grund:=private.doedsgrundlag_for_persona(v_persona.id,v_profil.writer_config);
$q$);
SELECT pg_temp.ret('private.check_import_regel(uuid,bigint,integer,text,jsonb)',
$q$  SELECT private.person_from_persona_graense(w.writer_config),w.writer_config->>'persona_key_prefix' INTO v_graense,v_praefiks
$q$,
$q$  SELECT private.person_from_persona_graense(w.writer_config),w.writer_config->>'persona_key_prefix',
         private.doedsgrundlag_for_persona(v_persona.id,w.writer_config) INTO v_graense,v_praefiks,v_g
$q$);
SELECT pg_temp.ret('private.check_import_regel(uuid,bigint,integer,text,jsonb)',
$q$  SELECT private.person_from_persona_grundlag(v_persona.persona_key,af.aar,af.faktum,v_graense) INTO v_g
    FROM private.persona_aar_og_faktum(v_persona.id) af;
$q$,'');

-- ===== D2 Svaret »kan leve« ===========================================================================================
-- Kortets svar kan_leve kræver profilvalget kan_leve, det aktuelle grundlag, og at dødsreglen IKKE er opfyldt. Personen oprettes levende og
-- privat. Skriveren for ægtefæller og bindingen til en eksisterende person får ikke svaret: de kræver stadig en afdød.
SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$                           AND p_payload#>'{doedsgrundlag,valg}'='"afdoed"'::jsonb
$q$,
$q$                           AND p_payload#>'{doedsgrundlag,valg}' IN ('"afdoed"'::jsonb,'"kan_leve"'::jsonb)
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$  v_graense:=private.person_from_persona_graense(v_profil.writer_config);
$q$,
$q$  IF p_payload#>>'{doedsgrundlag,valg}'='kan_leve' AND NOT v_profil.writer_config ? 'kan_leve' THEN
    RAISE EXCEPTION 'PERSON_FROM_PERSONA_PAYLOAD_UGYLDIG';
  END IF;
  v_graense:=private.person_from_persona_graense(v_profil.writer_config);
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$    IF NOT FOUND OR v_kort->>'valg' IS DISTINCT FROM 'afdoed' THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_KORT_MANGLER'; END IF;
$q$,
$q$    IF NOT FOUND OR v_kort->>'valg' IS DISTINCT FROM p_payload#>>'{doedsgrundlag,valg}' THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_KORT_MANGLER'; END IF;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$      RAISE EXCEPTION 'PERSON_FROM_PERSONA_KORT_FORAELDET';
    END IF;
$q$,
$q$      RAISE EXCEPTION 'PERSON_FROM_PERSONA_KORT_FORAELDET';
    END IF;
    -- Kilden viser selv, at personen er død: så er svaret »kan leve« en fejl, ikke forsigtighed.
    IF v_kort->>'valg'='kan_leve' AND (v_grund->>'regel_opfyldt')::boolean THEN RAISE EXCEPTION 'PERSON_FROM_PERSONA_DOEDSGRUNDLAG'; END IF;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$  UPDATE public.person SET levende=false,privat=false WHERE id=v_person;
$q$,
$q$  UPDATE public.person SET levende=coalesce(v_kort->>'valg'='kan_leve',false),privat=coalesce(v_kort->>'valg'='kan_leve',false) WHERE id=v_person;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_person_from_persona(uuid,text,jsonb)',
$q$                                       'doedsfaktum',v_grund->'doedsfaktum','graense',v_graense),
$q$,
$q$                                       'doedsfaktum',v_grund->'doedsfaktum','graense',v_graense)
                    ||CASE WHEN v_kort->>'valg'='kan_leve' THEN '{"valg":"kan_leve"}'::jsonb ELSE '{}'::jsonb END,
$q$);

-- Godkendelsen har i dag ingen formkontrol af dødskortet. Den får en, men kun når importens profil bruger et af de nye valg.
CREATE FUNCTION private.import_doedskort_ok(p_import_id uuid,p_vaerdi jsonb,p_har_person boolean) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT NOT private.import_har_profilvalg(p_import_id,ARRAY['doedsregel_version','kan_leve','forslag_ophav','uafklarede_forslag','mor_af_overskrift'])
      OR (NOT p_har_person AND p_vaerdi-ARRAY['valg','grundlag_sha256']='{}'::jsonb
          AND coalesce(jsonb_typeof(p_vaerdi->'grundlag_sha256')='string' AND p_vaerdi->>'grundlag_sha256' ~ '^[0-9a-f]{64}$',false)
          AND coalesce(p_vaerdi->'valg'='"afdoed"'::jsonb
               OR (p_vaerdi->'valg'='"kan_leve"'::jsonb AND private.import_har_profilvalg(p_import_id,ARRAY['kan_leve'])),false))
$$;
REVOKE ALL ON FUNCTION private.import_doedskort_ok(uuid,jsonb,boolean) FROM PUBLIC,anon,authenticated,service_role;
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$      IF (v_disposition->>'art'='foraeldre_par' AND private.foraeldre_par_vaerdi_ok(v_disposition->'vaerdi') IS NOT TRUE)
$q$,
$q$      IF (v_disposition->>'art'='foraeldre_par' AND private.foraeldre_par_vaerdi_ok(v_disposition->'vaerdi') IS NOT TRUE)
         OR (v_disposition->>'art'='doedsgrundlag'
          AND private.import_doedskort_ok(v_import.id,v_disposition->'vaerdi',v_disposition ? 'person_id') IS NOT TRUE)
$q$);

-- ===== D4 Forslagets ophav ============================================================================================
-- forslag_ophav: poster, et menneske har tastet ind, mærkes som menneskets læsning. uafklarede_forslag: et forslag, krydstjekket af liv og
-- død ikke kan bekræfte, skrives som uafklaret og tæller derfor aldrig som dødsbevis. Fødsel, død og begravelse skal have krydstjekkets svar
-- (uafklaret true eller false); mangler det, afvises posten.
SELECT pg_temp.ret('private.write_interpretation_proposal(uuid,text,jsonb)',
$q$    IF jsonb_typeof(v_claim)<>'object' OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(v_claim) k)
$q$,
$q$    IF jsonb_typeof(v_claim)<>'object'
       OR (v_profile.writer_config ? 'uafklarede_forslag' AND v_claim->>'persona_role'='principal'
           AND v_claim->>'predicate' IN ('person.birth','person.death','person.burial') AND NOT v_claim ? 'uafklaret')
       OR (SELECT array_agg(k ORDER BY k COLLATE "C") FROM jsonb_object_keys(
         CASE WHEN jsonb_typeof(v_claim->'uafklaret')='boolean' AND v_profile.writer_config ? 'uafklarede_forslag' THEN v_claim-'uafklaret' ELSE v_claim END) k)
$q$);
SELECT pg_temp.ret('private.write_interpretation_proposal(uuid,text,jsonb)',
$q$      derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id)
    VALUES(v_key,1,v_batch.source_id,CASE WHEN v_role='principal' THEN v_persona END,v_predicate.interpretation_kind,v_predicate.predicate,v_value,
      'interpretation-proposal-v1','model_inference',v_confidence,'proposed','model',p_payload->>'model_version',p_payload->>'prompt_version',v_run)
$q$,
$q$      derivation_kind,confidence,status,method,model_version,prompt_version,extraction_run_id,decided_by,decided_by_name,decided_at,decision_evidence)
    SELECT v_key,1,v_batch.source_id,CASE WHEN v_role='principal' THEN v_persona END,v_predicate.interpretation_kind,v_predicate.predicate,v_value,
      'interpretation-proposal-v1',CASE WHEN o.menneske THEN 'human_judgement' ELSE 'model_inference' END,v_confidence,
      CASE WHEN o.uafklaret THEN 'unresolved' ELSE 'proposed' END,CASE WHEN o.menneske THEN 'haandindtastning' ELSE 'model' END,
      p_payload->>'model_version',p_payload->>'prompt_version',v_run,
      CASE WHEN o.uafklaret THEN v_batch.principal_id END,
      CASE WHEN o.uafklaret THEN (SELECT coalesce(nullif(btrim(pr.navn),''),nullif(btrim(pr.email),''),pr.id::text) FROM public.profiles pr WHERE pr.id=v_batch.principal_id) END,
      CASE WHEN o.uafklaret THEN clock_timestamp() END,
      CASE WHEN o.uafklaret THEN '{"regel":"livskrydstjek-v1"}'::jsonb
           WHEN v_claim ? 'uafklaret' THEN '{"regel":"livskrydstjek-v1","bekraeftet":true}'::jsonb ELSE '{}'::jsonb END
    FROM (SELECT v_profile.writer_config ? 'forslag_ophav' AS menneske,coalesce(v_claim->'uafklaret'='true'::jsonb,false) AS uafklaret) o
$q$);

-- ===== D3 Aktivering med en levende person ============================================================================
-- En kladde om en person, der er levende og privat, kan ikke udgives, og i dag ruller det hele aktiveringen tilbage. Med profilvalget
-- kan_leve springes kladden over og bliver liggende uudgivet; kvitteringen siger hvor mange. Skjul og fortryd ser kun på udgivne tekster.
SELECT pg_temp.ret('public.red_apply_reimport_import_activate(uuid,text,jsonb)',
$q$  r record; v_state jsonb; v_res jsonb; v_narr jsonb:='[]'::jsonb; v_cs bigint; v_receipt jsonb;
BEGIN
$q$,
$q$  r record; v_state jsonb; v_res jsonb; v_narr jsonb:='[]'::jsonb; v_cs bigint; v_receipt jsonb; v_kan_leve boolean; v_sprunget integer:=0;
BEGIN
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_import_activate(uuid,text,jsonb)',
$q$  v_n_udskudt:=private.udskudte_skriv(v_import.id);
$q$,
$q$  v_n_udskudt:=private.udskudte_skriv(v_import.id);
  v_kan_leve:=private.import_har_profilvalg(v_import.id,ARRAY['kan_leve']);
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_import_activate(uuid,text,jsonb)',
$q$      RAISE EXCEPTION 'IMPORT_AKTIVERING_NARRATIV_STATUS' USING DETAIL=format('narrativ %s: %s',r.narrative_id,r.binding_status);
    END IF;
$q$,
$q$      RAISE EXCEPTION 'IMPORT_AKTIVERING_NARRATIV_STATUS' USING DETAIL=format('narrativ %s: %s',r.narrative_id,r.binding_status);
    END IF;
    IF v_kan_leve AND EXISTS (SELECT 1 FROM public.person p WHERE p.id=r.person_id AND p.levende AND p.privat) THEN
      v_sprunget:=v_sprunget+1;
      CONTINUE;
    END IF;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_import_activate(uuid,text,jsonb)',
$q$'udskudte',v_n_udskudt,'narrativer',v_narr);
$q$,
$q$'udskudte',v_n_udskudt,'narrativer',v_narr)
    ||CASE WHEN v_sprunget>0 THEN jsonb_build_object('sprunget_over',v_sprunget) ELSE '{}'::jsonb END;
$q$);

-- ===== D6 Henvisning til en flok ======================================================================================
-- Klassisk opstilling henviser til en hel flok (»Børn: Sjette Slægtled II«), ikke til numre. Søsteren til private.relation_child_ref giver
-- samme felter plus form='flok'; antallet står ikke i bogen og er derfor null, aldrig et optalt tal. Et spørgsmålstegn læses kun efter
-- børneordet eller sidst; alle andre steder giver NULL, så det bliver et kort. En henvisning med nummer hører til den gamle form.
CREATE FUNCTION private.relation_child_ref_flok(p_raw text) RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
DECLARE m text[]; v_led integer;
  v_ord constant text[]:=ARRAY['første','andet','tredje','fjerde','femte','sjette','syvende','ottende','niende','tiende',
    'ellevte','tolvte','trettende','fjortende','femtende','sekstende','syttende','attende','nittende','tyvende'];
BEGIN
  m:=regexp_match(btrim(translate(p_raw,chr(160)||chr(8239),'  ')),
    '^([Bb]ørn|[Ss]ønner|[Dd]øtre|[Ss]øn|[Dd]atter)( ?[(][?][)]|[?])?: *([[:alpha:]æøåÆØÅ]+) [Ss]lægtled(?: +([IVX]+))?( ?[(][?][)]|[?])?[.]?$');
  IF m IS NULL THEN RETURN NULL; END IF;
  v_led:=array_position(v_ord,lower(m[3]));
  IF v_led IS NULL THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('form','flok','count',NULL,
    'sex',CASE lower(m[1]) WHEN 'sønner' THEN 'mand' WHEN 'søn' THEN 'mand' WHEN 'døtre' THEN 'kvinde' WHEN 'datter' THEN 'kvinde' END,
    'uncertain',m[2] IS NOT NULL OR m[5] IS NOT NULL,'gen_local',v_led,'gen_through',NULL,'section',m[4],'nr_from',NULL,'nr_to',NULL);
END $$;
REVOKE ALL ON FUNCTION private.relation_child_ref_flok(text) FROM PUBLIC,anon,authenticated,service_role;

SELECT pg_temp.ret('private.foraeldre_par_vaerdi_ok(jsonb)',
$q$          OR ARRAY(SELECT x FROM jsonb_object_keys(k->'ref') x ORDER BY x COLLATE "C")
$q$,
$q$          OR (k->'ref' ? 'form' AND k#>'{ref,form}'<>'"flok"'::jsonb)
          OR ARRAY(SELECT x FROM jsonb_object_keys((k->'ref')-'form') x ORDER BY x COLLATE "C")
$q$);
SELECT pg_temp.ret('private.foraeldre_par_vaerdi_ok(jsonb)',
$q$          OR jsonb_typeof(k#>'{ref,count}')<>'number' OR$q$,
$q$          OR jsonb_typeof(k#>'{ref,count}')<>CASE WHEN k->'ref' ? 'form' THEN 'null' ELSE 'number' END OR$q$);

-- ===== D7 Klassisk vielsesform ========================================================================================
-- Formen følger kilden og læses af dens relationsprofiler; uden en klassisk række er alt som før.
CREATE FUNCTION private.kildens_vielsesform(p_source_id bigint) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM private.relation_persona_profile r WHERE r.source_id=p_source_id AND r.vielsesform='klassisk')
              THEN 'klassisk' ELSE 'moderne' END
$$;

-- Vielser i en klausul fra en klassisk stamtavle: hvert vielsesord (»Gift«, »viet«, »1602 g. m.«, »g. sst.«) og hvert senere nummer (»; 2° …«,
-- »3. Gang«), der ikke står lige efter et vielsesord. Parenteser tæller ikke (ægtefællens andre ægteskaber); en parentes, der er delt over to
-- klausuler, gælder til klausulens slutning og fra den næstes begyndelse.
CREATE FUNCTION private.aegteskab_markoerer_klassisk(p_tekst text) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v text:=translate(lower(coalesce(p_tekst,'')),chr(160)||chr(8239),'  '); v_ny text;
BEGIN
  FOR i IN 1..5 LOOP
    v_ny:=regexp_replace(v,'[(][^()]*[)]',' ','g');
    EXIT WHEN v_ny=v;
    v:=v_ny;
  END LOOP;
  v:=regexp_replace(regexp_replace(v,'^.*[)]',''),'[(].*$','');
  RETURN (SELECT count(*)::integer FROM regexp_matches(v,
    '(?<![a-zæøåé0-9])(?:(?:gift(?![a-zæøåé])|viet(?![a-zæøåé])|g[.] *(?=m[.]|med(?![a-zæøåé])|sst(?![a-zæøåé])|i |[0-9]))(?: *[1-9](?: *[°º]|[.] *gang(?![a-zæøåé])))?'
    '|[2-9](?: *[°º]|[.] *gang(?![a-zæøåé])))','g'));
END $$;

-- Bogens nummer på en vielse, også uden »g.« foran (»2° 5 Juni 1870 m. …«) og med årstallet først (»1602 g. 2° m. …«).
CREATE FUNCTION private.relation_book_ordinal_klassisk(p_raw text) RETURNS integer
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
  SELECT (regexp_match(translate(lower(p_raw),chr(160)||chr(8239),'  '),
    '^ *(?:[0-9]{4} +)?(?:(?:g[.]|gift|viet) *)?([1-9][0-9]?)(?: *[°º]|[.] *gang(?![a-zæøåé]))'))[1]::integer
$$;
REVOKE ALL ON FUNCTION private.kildens_vielsesform(bigint),private.aegteskab_markoerer_klassisk(text),
  private.relation_book_ordinal_klassisk(text) FROM PUBLIC,anon,authenticated,service_role;

SELECT pg_temp.ret('private.import_daekning(uuid)',
$q$  WITH imp AS (SELECT i.id,i.koersel,i.source_id FROM private.creation_import i WHERE i.id=p_import_id),
$q$,
$q$  WITH imp AS (SELECT i.id,i.koersel,i.source_id,private.kildens_vielsesform(i.source_id) AS vielsesform FROM private.creation_import i WHERE i.id=p_import_id),
$q$);
SELECT pg_temp.ret('private.import_daekning(uuid)',
$q$private.aegteskab_markoerer(co.verbatim_text) AS m
$q$,
$q$CASE WHEN (SELECT imp.vielsesform FROM imp)='klassisk' THEN private.aegteskab_markoerer_klassisk(co.verbatim_text)
                                                          ELSE private.aegteskab_markoerer(co.verbatim_text) END AS m
$q$);
SELECT pg_temp.ret('private.write_relation_persona(uuid,text,jsonb)',
$q$    v_book:=private.relation_book_ordinal(v_raw);
$q$,
$q$    v_book:=CASE WHEN private.kildens_vielsesform(v_batch.source_id)='klassisk' THEN private.relation_book_ordinal_klassisk(v_raw)
                 ELSE private.relation_book_ordinal(v_raw) END;
$q$);

COMMIT;
