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
-- senere, og intet andet årstal på personen ligger mere end 105 år efter det tidligste fødselsår (så er et af dem fejllæst, og et menneske skal
-- se posten); eller når version 1 er opfyldt. Et uafklaret dødsfaktum beviser intet. Negative år er uafklarede, som i persona_aar_og_faktum.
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
-- p_vielse_senest: det år, en ægtefælle senest er blevet gift. Er det før grænsen, er fødslen det også; bruges kun, når intet fødselsår er kendt.
CREATE FUNCTION private.person_from_persona_grundlag_v2(p_persona_key text,p_aar integer[],p_foedselsaar integer[],p_faktum boolean,p_graense integer,
  p_vielse_senest integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
DECLARE v_v1 jsonb:=private.person_from_persona_grundlag(p_persona_key,p_aar,p_faktum,p_graense);
  v_f integer[]; v_u integer[]; v_grund jsonb;
BEGIN
  SELECT coalesce(array_agg(DISTINCT abs(y) ORDER BY abs(y)),ARRAY[]::integer[]) INTO v_f FROM unnest(coalesce(p_foedselsaar,ARRAY[]::integer[])) y;
  SELECT coalesce(array_agg(DISTINCT -y ORDER BY -y),ARRAY[]::integer[]) INTO v_u
    FROM unnest(coalesce(p_foedselsaar,ARRAY[]::integer[])) y WHERE y<0 AND NOT -y=ANY(p_foedselsaar);
  v_grund:=(v_v1-ARRAY['regel_opfyldt','sha256'])||jsonb_build_object('foedselsaar',to_jsonb(v_f),'regel',2);
  IF cardinality(v_u)>0 THEN v_grund:=v_grund||jsonb_build_object('foedselsaar_uafklaret',to_jsonb(v_u)); END IF;
  IF p_vielse_senest IS NOT NULL AND cardinality(v_f)=0 THEN v_grund:=v_grund||jsonb_build_object('vielse_senest',p_vielse_senest); END IF;
  RETURN v_grund||jsonb_build_object(
    'regel_opfyldt',p_graense IS NOT NULL AND ((v_v1->>'doedsfaktum')::boolean OR (v_v1->>'regel_opfyldt')::boolean
                    OR coalesce((v_grund->>'vielse_senest')::integer<=p_graense,false)
                    OR (cardinality(v_f)>cardinality(v_u) AND NOT EXISTS (SELECT 1 FROM unnest(v_f) y WHERE y>p_graense)
                        AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_v1->'aarstal') y WHERE y::integer>v_f[1]+105))),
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
    RETURN private.person_from_persona_grundlag_v2(v_key,v_aar,v_f,v_faktum,v_graense,private.vielse_senest(p_persona));
  END IF;
  SELECT a.aar,a.faktum INTO v_aar,v_faktum FROM private.persona_aar_og_faktum(p_persona) a;
  RETURN private.person_from_persona_grundlag(v_key,v_aar,v_faktum,v_graense);
END $$;
REVOKE ALL ON FUNCTION private.persona_liv_v2(uuid),private.person_from_persona_grundlag_v2(text,integer[],integer[],boolean,integer,integer),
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
-- børneordet eller sidst; alle andre steder giver NULL, så det bliver et kort. Et nøgent »Børn:« betyder næste slægtled uden floknummer
-- (gen_local og section er null), og »Børn: 1—4.« det samme med bogens numre. »nr.« hører til den gamle form.
CREATE FUNCTION private.relation_child_ref_flok(p_raw text) RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
DECLARE m text[]; v_led integer;
  v_ord constant text[]:=ARRAY['første','andet','tredje','fjerde','femte','sjette','syvende','ottende','niende','tiende',
    'ellevte','tolvte','trettende','fjortende','femtende','sekstende','syttende','attende','nittende','tyvende'];
BEGIN
  m:=regexp_match(btrim(translate(p_raw,chr(160)||chr(8239)||chr(10),'   ')),
    '^([Bb]ørn|[Ss]ønner|[Dd]øtre|[Ss]øn|[Dd]atter)( ?[(][?][)]|[?])?:'
    '(?: *([[:alpha:]æøåÆØÅ]+) [Ss]lægte?led(?: +([IVX]+))?( ?[(][?][)]|[?])?| *([0-9]{1,3})(?: *[-‑–—] *([0-9]{1,3}))?)?[.]?$');
  IF m IS NULL THEN RETURN NULL; END IF;
  v_led:=array_position(v_ord,lower(m[3]));
  IF v_led IS NULL AND m[3] IS NOT NULL OR m[7]::integer<m[6]::integer THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('form','flok','count',NULL,
    'sex',CASE lower(m[1]) WHEN 'sønner' THEN 'mand' WHEN 'søn' THEN 'mand' WHEN 'døtre' THEN 'kvinde' WHEN 'datter' THEN 'kvinde' END,
    'uncertain',m[2] IS NOT NULL OR m[5] IS NOT NULL,'gen_local',v_led,'gen_through',NULL,'section',m[4],
    'nr_from',m[6]::integer,'nr_to',coalesce(m[7],m[6])::integer);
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

-- Bogens nummer på en vielse, også når modellens citat kun er navnet: det sidste nummer i klausulen foran citatet, efter det seneste semikolon og
-- uden for parenteser.
CREATE FUNCTION private.vielse_nummer_klassisk(p_foer text,p_raw text) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,private AS $$
DECLARE v text:=translate(lower(p_foer),chr(160)||chr(8239),'  '); v_nr integer:=private.relation_book_ordinal_klassisk(p_raw);
BEGIN
  IF v_nr IS NOT NULL OR v IS NULL THEN RETURN v_nr; END IF;
  FOR i IN 1..5 LOOP v:=regexp_replace(v,'[(][^()]*[)]',' ','g'); END LOOP;
  IF strpos(v,'(')>0 THEN RETURN NULL; END IF;
  RETURN (SELECT m[1]::integer FROM regexp_matches(regexp_replace(v,'^.*;',''),'(?<![0-9])([1-9][0-9]?)(?: *[°º]|[.] *gang(?![a-zæøåé]))','g')
                 WITH ORDINALITY x(m,n) ORDER BY n DESC LIMIT 1);
END $$;

-- Mønstrene til de fire næste funktioner står ordret i segment_flok.py og klassiske_regler.py; test_klassisk_udkast.py holder dem ens, og begge sprog
-- prøves med samme eksempler.
--
-- Boligen i skarpe parenteser (»[Testby ved Prøveaa.]«) bliver til et mellemrum, al anden tekst i dem til mærket ¤, som intet sikkert årstal kan indeholde.
CREATE FUNCTION private.uden_klammer(p_tekst text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
  SELECT regexp_replace(regexp_replace(regexp_replace(p_tekst,
    '\[(?=[^\]\[]*'||'(?<![A-Za-zæøå])(?:Ca|Cirka|Circa|O|C|Omk|Omkr|Omkring|Omtr|Omtrent|Omtrentlig|Henved|Vist|Vistnok|Maaskee?|Måske|Formentlig|Formodentlig|Muligvis|Rimeligvis|Sandsynligvis|Antageligt?|Angiveligt?|Anslaaet|Skønsmæssigt?|Usikkert?|Uvist?|Tvivlsomt?|Tvivl|Skøn|Senere|Senest|Tidligst|Tidligere|Efter|Eft|El|Ell|Eller|Før|Inden|Endnu|Siden|Ikke|Ej|Rettere|Mellem|Aar|Aaret|Aarene|Følge|Tiden|Fødselsaaret|Folketælling|Folketællingen|Kirkebog|Kirkebogen|Embedstid|Bevilling)(?![A-Za-zæøå])'||')[^\]\[]*\]','¤','g'),
    '\[ *[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*(?:(?:,? |, ?)(?:(?:ved|i|paa|på|pr[.]) )?[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*)*[.]? *\]',' ','g'),
    '\[[^\]\[]*\]','¤','g')
$$;

-- Ét lag parenteser: et sted, en tvilling, en nær slægtnings død eller et kirkemærke (»1840 (Kbh.)«, »1920 (Broder † 1921)«) bliver til et mellemrum. Enhver
-- anden kan være et forbehold (»1905 i Prøveby (?)«) og bliver til mærket ¤.
CREATE FUNCTION private.tvivl_i_parentes(p_tekst text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
  SELECT regexp_replace(regexp_replace(regexp_replace(p_tekst,
    '[(](?=[^()]*'||'(?<![A-Za-zæøå])(?:Ca|Cirka|Circa|O|C|Omk|Omkr|Omkring|Omtr|Omtrent|Omtrentlig|Henved|Vist|Vistnok|Maaskee?|Måske|Formentlig|Formodentlig|Muligvis|Rimeligvis|Sandsynligvis|Antageligt?|Angiveligt?|Anslaaet|Skønsmæssigt?|Usikkert?|Uvist?|Tvivlsomt?|Tvivl|Skøn|Senere|Senest|Tidligst|Tidligere|Efter|Eft|El|Ell|Eller|Før|Inden|Endnu|Siden|Ikke|Ej|Rettere|Mellem|Aar|Aaret|Aarene|Følge|Tiden|Fødselsaaret|Folketælling|Folketællingen|Kirkebog|Kirkebogen|Embedstid|Bevilling)(?![A-Za-zæøå])'||')[^()]*[)]','¤','g'),
    '[(] *(?:Tvill(?:[.]|ing(?:er)?)|Kbh(?:v?n)?[.]?|(?!(?:N[.]?B|E[.]?L|C[.]?A|U)[.]? *[)])(?:[A-ZÆØÅ][.]? ?){1,3}[*]?(?:[0-9][.]?)?|M[.]t[.] ?Kfh[.]|(?:i|paa|på|ved)(?: (?:[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*|i|paa|på|ved|og|af|v[.]|pr[.]|du|de|la|der|am|an))* [A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*|(?:(?:[Tt]villing)?(?:[Bb]ro(?:de)?r|[Ss]øster)(?:en)?|Fader(?:en)?|Moder(?:en)?|Enken?|Enkemanden?|Manden|Hustruen) †[^()?A-Za-zæøå]*) *[)]',' ','g'),
    '[(][^()]*[)]','¤','g')
$$;

-- Det ene årstal i teksten, når hele teksten har en kendt form (»4 Maj 1840 i Prøveby«). NULL ved flere årstal eller et ukendt ord ved årstallet
-- (»1900 ell. senere«): året kan bevise, at nogen er død.
CREATE FUNCTION private.sikkert_aar(p_tekst text) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,private AS $$
DECLARE v text:=regexp_replace(private.uden_klammer(regexp_replace(translate(p_tekst,chr(160)||chr(8239),'  '),E'[ \t\n\r]',' ','g')),' +',' ','g');
BEGIN
  IF v IS NULL OR v ~ '(?<![A-Za-zæøå])(?:Ca|Cirka|Circa|O|C|Omk|Omkr|Omkring|Omtr|Omtrent|Omtrentlig|Henved|Vist|Vistnok|Maaskee?|Måske|Formentlig|Formodentlig|Muligvis|Rimeligvis|Sandsynligvis|Antageligt?|Angiveligt?|Anslaaet|Skønsmæssigt?|Usikkert?|Uvist?|Tvivlsomt?|Tvivl|Skøn|Senere|Senest|Tidligst|Tidligere|Efter|Eft|El|Ell|Eller|Før|Inden|Endnu|Siden|Ikke|Ej|Rettere|Mellem|Aar|Aaret|Aarene|Følge|Tiden|Fødselsaaret|Folketælling|Folketællingen|Kirkebog|Kirkebogen|Embedstid|Bevilling)(?![A-Za-zæøå])'
     OR EXISTS (SELECT 1 FROM regexp_split_to_table(v,',') l
       WHERE l !~ ('^(?:'||' ?(?:(?:†|d[.]|død|begr[.]|begravet|bisat|døbt) ?)?(?:sm?st[.] )?(?:(?:i|paa|på|ved)(?: (?:[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*|i|paa|på|ved|og|af|v[.]|pr[.]|du|de|la|der|am|an))* [A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]* )?(?:(?:(?:d[.] ?)?[0-9]{1,2}(?:[.]|/[0-9]{1,2}[.]?)?(?: (?:[Jj]an(?:uar)?|[Ff]eb(?:r|ruar)?|[Mm]ar(?:ts)?|[Aa]pr(?:il)?|[Mm]a[ji]|[Jj]uni?|[Jj]uli?|[Aa]ug(?:ust)?|[Ss]ep(?:t|tbr|tember)?|[Oo][kc]t(?:br|ober)?|[Nn]ov(?:br|ember)?|[Dd]ec(?:br|ember)?)[.]?)?|(?:[Jj]an(?:uar)?|[Ff]eb(?:r|ruar)?|[Mm]ar(?:ts)?|[Aa]pr(?:il)?|[Mm]a[ji]|[Jj]uni?|[Jj]uli?|[Aa]ug(?:ust)?|[Ss]ep(?:t|tbr|tember)?|[Oo][kc]t(?:br|ober)?|[Nn]ov(?:br|ember)?|[Dd]ec(?:br|ember)?)[.]?) )?(?:1[0-9]{3}|20[0-9]{2})(?: (?:i|paa|på|ved)(?: (?:[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*|i|paa|på|ved|og|af|v[.]|pr[.]|du|de|la|der|am|an))* [A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*| sm?st[.])? ?[.]? ?(?:[—–] ?(?:(?:Børn|Sønner|Døtre|Søn|Datter):(?: [A-ZÆØÅ][a-zæøå]+ [Ss]lægte?led(?: [IVX]+)?| [0-9]{1,3}(?: ?[—–-] ?[0-9]{1,3})?)?[.]? ?)?)?'||')$')
         AND l !~ ('^(?:'||' ?(?:(?:†|d[.]|død|begr[.]|begravet|bisat|døbt) ?)?(?:(?:i|paa|på|ved)(?: (?:[A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*|i|paa|på|ved|og|af|v[.]|pr[.]|du|de|la|der|am|an))* [A-ZÆØÅÄÖÜ][A-Za-zÀ-ÖØ-öø-ÿ.''’-]*|sm?st[.])? ?'||')$')) THEN RETURN NULL; END IF;
  RETURN (SELECT CASE WHEN count(DISTINCT m[1])=1 THEN min(m[1])::integer END FROM regexp_matches(v,'(1[0-9]{3}|20[0-9]{2})','g') m);
END $$;

-- Slutter teksten inde i en parentes? Navnet efter den er så en andens ægtefælle (»Gift m. A. B. (g. 2° m. C. D.)«).
CREATE FUNCTION private.i_aaben_parentes(p_foer text) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
DECLARE v text:=p_foer;
BEGIN
  WHILE v ~ '[(][^()]*[)]' LOOP v:=regexp_replace(v,'[(][^()]*[)]',' ','g'); END LOOP;
  RETURN strpos(v,'(')>0;
END $$;

-- Vielsens år i teksten før ægtefællens navn: det sikre årstal efter det sidste vielsesord eller nummer. NULL ved tvivl: et fødsels- eller
-- dødstegn (også i en parentes), en parentes uden slutning, eller at en anden ægtefælle allerede er nævnt efter vielsesordet.
CREATE FUNCTION private.vielse_aar_klassisk(p_foer text) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,private AS $$
DECLARE v text:=translate(p_foer,chr(160)||chr(8239),'  '); v_dele text[]; c_liv constant text:='†|(?<![a-zæøåé])(?:f|d|født|død)(?![a-zæøåé])';
BEGIN
  FOR i IN 1..5 LOOP
    v:=regexp_replace(v,'[(][^()]*(?:'||c_liv||')[^()]*[)]',' † ','gi');
    v:=private.tvivl_i_parentes(v);
  END LOOP;
  IF v ~ '[()]' OR p_foer ~ '[?]|(?<![A-Za-zæøå])(?:[Rr]ettere|[Uu]sikk|[Uu]vis|[Tt]vivl|[Ff]ormentlig|[Ff]ormodentlig|[Vv]istnok|[Mm]aaske|[Mm]åske|[Mm]uligvis|[Rr]imeligvis|[Ss]andsynlig|[Aa]ntagelig|[Aa]ngivelig|[Aa]nslaa|[Ss]kønsm|[Gg]ætning|[Ii]følge|[Kk]ilder|[Aa]ttest|[Kk]irkebog|[Ff]ødselsaar|[Gg]ravsten|[Hh]enved|[Ee]ll[.]|[Ii]kke sikk|[Ff]orkert|[Ff]ejl)' THEN RETURN NULL; END IF;
  v:=(regexp_match(v,'^.*(?:(?<![a-zæøåé])(?:gift|viet|kopuleret|g[.])|[0-9] *[°º]|[.] *gang(?![a-zæøåé]))(.*)$','i'))[1];
  IF v IS NULL OR v ~* (';|(?<![a-zæøåé])og(?![a-zæøåé])|'||c_liv) THEN RETURN NULL; END IF;
  -- Året står mellem vielsesordet og »m.«; efter det kommer kun ægtefællens titel.
  v_dele:=regexp_split_to_array(v,'(?<![a-zæøåé])(?:m[.]|med(?![a-zæøåé]))','i');
  RETURN CASE WHEN cardinality(v_dele)=2 AND v_dele[2] !~ '[0-9]' THEN private.sikkert_aar(v_dele[1]) END;
END $$;

-- Står der ved et »f.« et årstal efter det givne, sikkert eller ej (»f. 1930 i Prøveby (?)«)? Hele resten af teksten læses,
-- også parenteser og en senere ægtefælle: et årstal for meget koster et kort, et for lidt kan gøre en levende person offentlig.
CREATE FUNCTION private.foedt_efter(p_tekst text,p_aar integer) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,private AS $$
  SELECT EXISTS (SELECT 1 FROM regexp_matches(p_tekst,'(?<![A-Za-zÀ-ÖØ-öø-ÿ0-9])(?:f[.]|[Ff]ødt)([^†;,]*)','g') f
    CROSS JOIN LATERAL regexp_matches(f[1],'(?<![0-9])(1[0-9]{3}|20[0-9]{2})(?![0-9])','g') a WHERE a[1]::integer>p_aar)
$$;

-- Senest hvilket år blev ægtefællen gift? Det tidligste af vielsens år og hovedpersonens bekræftede død. NULL for alle andre personaer, og når
-- ægtefællens egen tekst nævner et fødselsår, der ikke passer med en voksen (14 år) ved vielsen: så kan personen leve, og et kort afgør det.
-- NULL også, når hovedpersonens egne årstal modsiger hinanden: et årstal i en af vielserne, sikkert eller ej, efter døden (så er døden en andens),
-- eller et bevisår, hvor hovedpersonen ikke var fyldt 14 (en trykfejl).
CREATE FUNCTION private.vielse_senest(p_persona uuid) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  WITH v AS (
    SELECT ic.id,ic.interpretation_key,ic.value->>'raw' AS raw,pr.source_persona_id AS hovedperson
      FROM private.interpretation_party_current sp
      JOIN private.interpretation_current ic ON ic.interpretation_key=sp.interpretation_key AND ic.predicate='relation.marriage' AND ic.status<>'rejected'
      JOIN private.interpretation_party_current pr ON pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal'
     WHERE sp.source_persona_id=p_persona AND sp.party_role='spouse' AND private.kildens_vielsesform(ic.source_id)='klassisk'
  ), stykke AS (
    SELECT co.verbatim_text AS tekst,mo.post_offset-co.post_char_from+strpos(v.raw,sm.verbatim_text)-1 AS foer,length(sm.verbatim_text) AS navn
      FROM v JOIN private.interpretation_observation io ON io.interpretation_id=v.id AND io.evidence_role='supporting' AND io.ordinal=1
      JOIN private.clause_observation_current co ON co.id=io.observation_id
      JOIN LATERAL private.relation_marriage_ordinals(co.occurrence_id) mo ON mo.interpretation_key=v.interpretation_key
      JOIN private.source_persona_mention pm ON pm.persona_id=p_persona AND pm.mention_role='spouse'
      JOIN private.source_mention sm ON sm.id=pm.mention_id AND strpos(v.raw,sm.verbatim_text)>0
  ), hoved AS (
    SELECT max(abs(f)) AS foedt FROM (SELECT DISTINCT hovedperson FROM v) h CROSS JOIN LATERAL private.persona_liv_v2(h.hovedperson) l CROSS JOIN LATERAL unnest(l.foedselsaar) f
  ), alle_vielser AS (   -- hovedpersonens øvrige vielser også; kan ægtefællens plads ikke findes, tæller hele teksten
    SELECT left(co.verbatim_text,(SELECT mo.post_offset-co.post_char_from+strpos(ic.value->>'raw',sm.verbatim_text)-1
             FROM private.relation_marriage_ordinals(co.occurrence_id) mo
             JOIN private.interpretation_party_current sp ON sp.interpretation_key=ic.interpretation_key AND sp.party_role='spouse'
             JOIN private.source_persona_mention pm ON pm.persona_id=sp.source_persona_id AND pm.mention_role='spouse'
             JOIN private.source_mention sm ON sm.id=pm.mention_id AND strpos(ic.value->>'raw',sm.verbatim_text)>0
            WHERE mo.interpretation_key=ic.interpretation_key LIMIT 1)) AS foran,co.verbatim_text AS hele
      FROM (SELECT DISTINCT hovedperson FROM v) h
      JOIN private.interpretation_party_current pr ON pr.source_persona_id=h.hovedperson AND pr.party_role='principal'
      JOIN private.interpretation_current ic ON ic.interpretation_key=pr.interpretation_key AND ic.predicate='relation.marriage' AND ic.status<>'rejected'
      JOIN private.interpretation_observation io ON io.interpretation_id=ic.id AND io.evidence_role='supporting' AND io.ordinal=1
      JOIN private.clause_observation_current co ON co.id=io.observation_id
  ), aar AS (
    SELECT 'vielse' AS slags,private.vielse_aar_klassisk(left(tekst,foer)) AS y FROM stykke
    UNION ALL
    -- Er hovedpersonens død omtalt flere gange, gælder den seneste, og kun når alle årstal er sikre.
    SELECT 'doed',CASE WHEN bool_and(x.y IS NOT NULL) THEN max(x.y) END
      FROM v JOIN private.interpretation_current d ON d.source_persona_id=v.hovedperson AND d.predicate IN ('person.death','person.burial') AND d.status IN ('proposed','accepted')
      CROSS JOIN LATERAL (SELECT private.sikkert_aar(coalesce(CASE jsonb_typeof(d.value) WHEN 'string' THEN d.value#>>'{}' ELSE d.value->>'raw' END,'')) AS y) x
     WHERE d.derivation_kind='human_judgement' OR EXISTS (SELECT 1 FROM private.interpretation b
             WHERE b.interpretation_key=d.interpretation_key AND b.decision_evidence->'bekraeftet'='true'::jsonb AND b.value=d.value)
     GROUP BY v.interpretation_key)
  SELECT m.y FROM (SELECT min(y) AS y,min(y) FILTER (WHERE slags='vielse') AS vielse,min(y) FILTER (WHERE slags='doed') AS doed FROM aar) m
   -- Ingen gifter sig efter sin død: så er et af årene en andens, og intet er bevist.
   WHERE coalesce(m.vielse<=m.doed,true)
     AND NOT EXISTS (SELECT 1 FROM alle_vielser a CROSS JOIN LATERAL regexp_matches(coalesce(a.foran,a.hele),'(?<![0-9])(1[0-9]{3}|20[0-9]{2})(?![0-9])','g') x WHERE x[1]::integer>m.doed)
     AND NOT EXISTS (SELECT 1 FROM hoved h WHERE h.foedt>m.y-14) AND (SELECT bool_and(NOT private.foedt_efter(substr(tekst,foer+navn+1),m.y-14)) FROM stykke)
$$;

-- Ægtefællens fødselsår i klausulens tekst efter navnet. Modellen gengiver kun navnet i en vielse, så året står uden for dens citat, og
-- dødsreglen ville kræve et kort for hver ægtefælle. Året må aldrig være en andens: »f.« skal følge lige efter navnet, når parenteser er taget
-- ud, teksten må kun have ét »f.« eller »født«, og året skal være sikkert; ellers er svaret NULL.
CREATE FUNCTION private.aegtefaelle_foedselsaar(p_tekst text) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog,private AS $$
DECLARE v text:=regexp_replace(translate(p_tekst,chr(160)||chr(8239),'  '),E'[ \t\n\r]',' ','g'); v_dele text[]; v_aar integer;
BEGIN
  FOR i IN 1..5 LOOP v:=private.tvivl_i_parentes(v); END LOOP;   -- indefra: et muligt forbehold bliver til ¤, andet til mellemrum
  v:=private.uden_klammer(v);
  -- Resten af navnet må stå imellem (»til Prøvegaard«, »von Prøve«), men ikke en ny person.
  v_dele:=regexp_match(v,'^(?:[ ¤]+(?:til|paa|på|af|von|v[.]|de|van) (?![^,;†]*(?:[Dd]atter|[Ss]øn|[Ss]øster|[Bb]ro[dr]|[Ee]nke|[Gg]ift|gteskab|[Ff]ader|[Mm]oder|[Ff]orældre|[Mm]yndling| (?:og|med|m[.]) ))[^,;†]*(?=,))?(?:[ ,¤]*,)? *f[.]([^†;,]*)(?:,([^†;]*))?(.*)$');
  -- Tvivl efter årstallet (»f. 1900, rettere 1930«) og et årstal mere, undtagen efter et udsagnsord (»f. 1596, levede 1625«).
  IF v_dele IS NULL OR v ~ '[()]' OR coalesce(v_dele[2],'') ~ '(?:^|,)(?! *(?:levede|var|fik|solgte|købte|ejede|arvede|falden|druknet|myrdet|ihjelstukken|boede|udvandrede)(?![a-zæøå]))[^,]*[0-9]{4}'
     OR coalesce(v_dele[2],'') ~ '^ *(?:[a-zæøå][^,]*)?¤|^ *(?!(?:i|paa|på|ved|g|d|gift|viet|død|døbt|dbt|sst|smst|indskr|immatr|indsk|stud|student|cand|exam|overord|kgl|dr|mag|fhv|konf|dimit|(?:levede|var|fik|solgte|købte|ejede|arvede|falden|druknet|myrdet|ihjelstukken|boede|udvandrede))(?![a-zæøå]))[a-zæøå]|^ *[0-9]{1,2}[.]? *(?:ell?[.]|eller|og)(?![a-zæøå])'
     OR p_tekst ~ '[?]|(?<![A-Za-zæøå])(?:[Rr]ettere|[Uu]sikk|[Uu]vis|[Tt]vivl|[Ff]ormentlig|[Ff]ormodentlig|[Vv]istnok|[Mm]aaske|[Mm]åske|[Mm]uligvis|[Rr]imeligvis|[Ss]andsynlig|[Aa]ntagelig|[Aa]ngivelig|[Aa]nslaa|[Ss]kønsm|[Gg]ætning|[Ii]følge|[Kk]ilder|[Aa]ttest|[Kk]irkebog|[Ff]ødselsaar|[Gg]ravsten|[Hh]enved|[Ee]ll[.]|[Ii]kke sikk|[Ff]orkert|[Ff]ejl)'   -- tvivl hvor som helst i teksten, også i en parentes
     OR (SELECT count(*) FROM regexp_matches(v,'(?<![A-Za-zÀ-ÖØ-öø-ÿ0-9])(?:f[.]|[Ff]ødt)','g'))<>1 THEN RETURN NULL; END IF;
  v_aar:=private.sikkert_aar(v_dele[1]);
  -- Også i en parentes: »f. 1896; (født 1926)«. Et fødselsår, der kan være en nulevendes, gør det læste usikkert (samme år som FOEDT_GRAENSE i Python).
  RETURN CASE WHEN v_aar<2000 AND NOT private.foedt_efter(p_tekst,1906) THEN v_aar::text END;
END $$;
REVOKE ALL ON FUNCTION private.kildens_vielsesform(bigint),private.aegteskab_markoerer_klassisk(text),private.aegtefaelle_foedselsaar(text),
  private.vielse_nummer_klassisk(text,text),private.sikkert_aar(text),private.uden_klammer(text),private.tvivl_i_parentes(text),private.i_aaben_parentes(text),private.vielse_aar_klassisk(text),
  private.vielse_senest(uuid),private.foedt_efter(text,integer),  private.relation_book_ordinal_klassisk(text) FROM PUBLIC,anon,authenticated,service_role;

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
$q$    v_book:=CASE WHEN private.kildens_vielsesform(v_batch.source_id)='klassisk' THEN private.vielse_nummer_klassisk(left(v_clause.verbatim_text,v_from),v_raw)
                 ELSE private.relation_book_ordinal(v_raw) END;
$q$);
SELECT pg_temp.ret('private.write_relation_persona(uuid,text,jsonb)',
$q$       OR v_name_from<v_from OR v_name_to>v_to OR v_name_to<=v_name_from THEN
$q$,
$q$       OR v_name_from<v_from OR v_name_to>v_to OR v_name_to<=v_name_from
       OR (private.kildens_vielsesform(v_batch.source_id)='klassisk' AND private.i_aaben_parentes(left(v_clause.verbatim_text,v_name_from))) THEN
$q$);
SELECT pg_temp.ret('private.write_relation_persona(uuid,text,jsonb)',
$q$      IF strpos(substr(v_clause.verbatim_text,v_name_to+1,v_to-v_name_to),v_year)=0 THEN
$q$,
$q$      IF (CASE WHEN v_pred='person.birth' AND private.kildens_vielsesform(v_batch.source_id)='klassisk'
              THEN v_year IS DISTINCT FROM private.aegtefaelle_foedselsaar(substr(v_clause.verbatim_text,v_name_to+1))
              ELSE strpos(substr(v_clause.verbatim_text,v_name_to+1,v_to-v_name_to),v_year)=0 END) THEN
$q$);

-- ===== Hastighed: genbrugsopslaget =====================================================================================
-- Genbrug af en ægtefælle efter en tekstrevision (6c-3a) blev slået op for hvert ægteskab, også når kilden ingen tekstrevision har. Opslaget læser
-- alle påstande igen for hver ægtefælle, der allerede er skrevet, så tiden voksede med kvadratet på antallet: 10 sekunder pr. ægteskab ved 300,
-- og alle ligger i én transaktion. Værnet er en del af opslagets egen betingelse, så svaret er uændret.
SELECT pg_temp.ret('private.write_relation_persona(uuid,text,jsonb)',
$q$    SELECT coalesce(array_agg(DISTINCT pc.source_persona_id ORDER BY pc.source_persona_id),'{}') INTO v_reuse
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
$q$,
$q$    IF EXISTS (SELECT 1 FROM private.interpretation i WHERE i.source_id=v_batch.source_id AND i.status='superseded'
                 AND i.decision_evidence->>'basis'='source_text_revision') THEN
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
    END IF;
$q$);

-- ===== D10 En titel midt i ægtefællens navn ===========================================================================
-- De ældre årbøger skriver »Else Baronesse von Prøve«. Navnet er »Else von Prøve«; titlen er ikke en del af det. Mentionen er stadig
-- bogens ordrette tekst. Kun præcis ét titelord med et navn før og efter tages ud; alt andet giver NULL, og titelspærringen gælder som før.
-- Navne med »til«, »og«, »af« eller en fyrstetitel er steder eller fyrstenavne og røres ikke. Python-tvilling: klassiske_regler.navn_uden_titel.
CREATE FUNCTION private.er_titelord(p_ord text) RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path=pg_catalog,private AS $$
  SELECT private.relation_name_has_title(p_ord) OR lower(p_ord) IN ('comtesse','friin','freiin','freiherr')
$$;
CREATE FUNCTION private.navn_uden_titel(p_navn text) RETURNS text LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog,private AS $$
DECLARE v_ord text[]:=string_to_array(p_navn,' '); v_antal integer:=cardinality(v_ord); v_nr integer; v_o text; i integer;
BEGIN
  FOR i IN 1..v_antal LOOP
    v_o:=v_ord[i];
    IF v_o !~ '^[A-Za-zÀ-ÖØ-öø-ÿ][A-Za-zÀ-ÖØ-öø-ÿ''’-]*[.]?$' OR lower(v_o) IN ('til','og','af','prins','prinsesse','hertug','hertuginde') THEN RETURN NULL; END IF;
    IF private.er_titelord(v_o) THEN
      IF v_nr IS NOT NULL OR v_o ~ '[^A-Za-zÀ-ÖØ-öø-ÿ]' THEN RETURN NULL; END IF;
      v_nr:=i;
    END IF;
  END LOOP;
  IF v_nr IS NULL OR v_nr=1 OR v_nr=v_antal OR v_ord[1] !~ '^[A-ZÀ-ÖØ-Þ]' OR v_ord[v_nr-1] !~ '^[A-ZÀ-ÖØ-Þ]' OR v_ord[v_antal] !~ '^[A-ZÀ-ÖØ-Þ]' THEN
    RETURN NULL;
  END IF;
  RETURN array_to_string(v_ord[:v_nr-1]||v_ord[v_nr+1:],' ');
END $$;
-- Navnet, importen skriver for en ægtefælle; udvælgerne bruger samme funktion.
CREATE FUNCTION private.aegtefaelle_navn(p_source_id bigint,p_tekst text) RETURNS text LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $$
  SELECT CASE WHEN private.kildens_vielsesform(p_source_id)='klassisk' THEN coalesce(private.navn_uden_titel(p_tekst),p_tekst) ELSE p_tekst END
$$;
-- Titelspærringen for ægtefællens navn: en ældre udgave spærrer også de gamle stavemåder, når titlen ikke kunne tages ud.
CREATE FUNCTION private.aegtefaelle_navn_har_titel(p_source_id bigint,p_navn text) RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,private AS $$
  SELECT private.relation_name_has_title(p_navn) OR (private.kildens_vielsesform(p_source_id)='klassisk'
    AND EXISTS (SELECT 1 FROM regexp_split_to_table(p_navn,'[^0-9A-Za-zÀ-ÖØ-öø-ÿ]+') o WHERE private.er_titelord(o)))
$$;
REVOKE ALL ON FUNCTION private.aegtefaelle_navn_har_titel(bigint,text),private.er_titelord(text),private.navn_uden_titel(text),private.aegtefaelle_navn(bigint,text) FROM PUBLIC,anon,authenticated,service_role;
-- Er et ord taget ud, er værdien ikke bogens ordrette tekst: så gælder regel v2, og beviset bærer ordet.
SELECT pg_temp.ret('public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
$q$  v_person bigint; v_evidence jsonb;
$q$,
$q$  v_person bigint; v_evidence jsonb; v_regel text:='relationspersona-navn-v1'; v_titel text;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
$q$to_jsonb(v_navn),'relationspersona-navn-v1',
            'deterministic',1,'proposed','relationspersona-navn-v1',$q$,
$q$to_jsonb(v_navn),v_regel,
            'deterministic',1,'proposed',v_regel,$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
$q$jsonb_build_object('rule','relationspersona-navn-v1','package_sha256',v_godkendelse.s3_pakke_sha256,'batch_id',p_batch_id);$q$,
$q$jsonb_build_object('rule',v_regel,'package_sha256',v_godkendelse.s3_pakke_sha256,'batch_id',p_batch_id)
                ||CASE WHEN v_titel IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('udeladt_ord',v_titel) END;$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
$q$v_cur.method IS DISTINCT FROM 'relationspersona-navn-v1'$q$,
$q$v_cur.method IS DISTINCT FROM v_regel$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
$q$v_cur.decision_evidence->>'rule' IS DISTINCT FROM 'relationspersona-navn-v1'$q$,
$q$v_cur.decision_evidence->>'rule' IS DISTINCT FROM v_regel OR v_cur.decision_evidence->>'udeladt_ord' IS DISTINCT FROM v_titel$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_name(uuid,text,jsonb)',
$q$  IF private.relation_name_has_title(v_navn) THEN RAISE EXCEPTION 'SPOUSE_NAME_TITLE'; END IF;
$q$,
$q$  v_navn:=private.aegtefaelle_navn(v_batch.source_id,v_navn);
  IF v_navn<>v_mention.verbatim_text THEN
    v_regel:='relationspersona-navn-v2';
    SELECT o INTO STRICT v_titel FROM regexp_split_to_table(v_mention.verbatim_text,' ') o WHERE private.er_titelord(o);
  END IF;
  IF private.aegtefaelle_navn_har_titel(v_batch.source_id,v_navn) THEN RAISE EXCEPTION 'SPOUSE_NAME_TITLE'; END IF;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_spouse_create(uuid,text,jsonb)',
$q$  IF private.relation_name_has_title(v_navn) THEN RAISE EXCEPTION 'SPOUSE_CREATE_NAME_TITLE'; END IF;
$q$,
$q$  v_navn:=private.aegtefaelle_navn(v_batch.source_id,v_navn);
  IF private.aegtefaelle_navn_har_titel(v_batch.source_id,v_navn) THEN RAISE EXCEPTION 'SPOUSE_CREATE_NAME_TITLE'; END IF;
$q$);

-- ===== D5 Mor pr. barn ================================================================================================
-- Har forælderen flere ægteskaber, siger bogens overskrift over barnet, hvilket det er af (»af andet Ægteskab med …«). Overskriften læses af
-- barnets godkendte placering, aldrig af payloaden, og nummeret holdes op mod bogens egne numre på vielserne, ikke mod rækkefølgen.
CREATE FUNCTION private.aegteskabsoverskrift(p_tekst text) RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
DECLARE m text[]; v_nr integer;
  v_ord constant text[]:=ARRAY['første','andet','tredje','fjerde','femte','sjette','syvende','ottende','niende'];
BEGIN
  m:=regexp_match(btrim(translate(p_tekst,chr(160)||chr(8239),'  ')),
    '^(?:[Bb]ørn +)?[Aa]f (?:([[:alpha:]æøåÆØÅ]+|[1-9])[.]? +)?[ÆæÄä]gteskab(?: +(?:med|m[.]) *([^:]+))? *[:.]?$');
  v_nr:=CASE WHEN m[1] ~ '^[1-9]$' THEN m[1]::integer ELSE array_position(v_ord,lower(m[1])) END;
  RETURN jsonb_build_object('nummer',v_nr,'navn',CASE WHEN v_nr IS NOT NULL THEN nullif(btrim(m[2]),'') END);
END $$;

-- Overskriften over en post i kilden: {observation_id, nummer, navn}. NULL, når placeringen ingen ægteskabsoverskrift har, eller når postens
-- godkendte placeringer ikke er enige om den.
CREATE FUNCTION private.barn_overskrift(p_source_id bigint,p_record_key text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT CASE WHEN count(DISTINCT o.id)=1 AND bool_and(o.id IS NOT NULL)
              THEN jsonb_build_object('observation_id',min(o.id::text))||private.aegteskabsoverskrift(min(o.verbatim_text)) END
    FROM private.source_record r
    JOIN private.source_record_placement_current pc ON pc.source_record_id=r.id AND pc.decision_status='accepted'
    LEFT JOIN private.source_observation o ON o.id::text=pc.evidence#>>'{header_ids,aegteskab}' AND o.observation_kind='header_aegteskab'
   WHERE r.source_id=p_source_id AND r.record_key=p_record_key
$$;

-- Forælderens ikke-afviste ægteskaber: {ordinal, valg} som family_barn_ordinal bruger dem, plus bogens nummer, ægtefællens navn i bogen og `overset`: har
-- posten flere vielser i teksten, end der er læst?
-- p_ja er en vielse, der skal regnes som et »ja«, før rækken er skrevet (tillægget).
CREATE FUNCTION private.foraelder_vielser(p_import_id uuid,p_persona uuid,p_ja text DEFAULT NULL) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('ordinal',mo.marriage_ordinal,'valg',CASE WHEN n.noegle=p_ja THEN 'familie' ELSE d.vaerdi->>'valg' END,
           'bogens_nummer',CASE WHEN private.kildens_vielsesform(ic.source_id)='klassisk'
                                THEN private.vielse_nummer_klassisk(left(oc.verbatim_text,mo.post_offset-oc.post_char_from),ic.value->>'raw')
                                ELSE private.relation_book_ordinal(ic.value->>'raw') END,
           'overset',private.kildens_vielsesform(ic.source_id)='klassisk'
                     AND (SELECT sum(private.aegteskab_markoerer_klassisk(a.verbatim_text)) FROM private.clause_observation_current a WHERE a.occurrence_id=oc.occurrence_id)
                         >(SELECT count(*) FROM private.relation_marriage_ordinals(oc.occurrence_id)),
           'navn',(SELECT string_agg(sm.verbatim_text,' ' ORDER BY sm.id) FROM private.interpretation_party_current sp
                     JOIN private.source_persona_mention pm ON pm.persona_id=sp.source_persona_id AND pm.mention_role='spouse'
                     JOIN private.source_mention sm ON sm.id=pm.mention_id
                    WHERE sp.interpretation_key=ic.interpretation_key AND sp.party_role='spouse'))
         ORDER BY mo.marriage_ordinal),'[]'::jsonb)
    FROM private.creation_import i
    JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
    -- Forælderens poster er dem, hvor mindst én vielse har fået parter. Alle vielser i posten er mulige: en uden brugbart navn har ingen parter, men er
    -- stadig en mulig mor. Taltes den ikke, fik børnene den anden hustru som mor, uden at bogen siger det.
    JOIN LATERAL (SELECT DISTINCT o.occurrence_id FROM private.interpretation_party_current pr
                    JOIN private.interpretation_current x ON x.interpretation_key=pr.interpretation_key AND x.predicate='relation.marriage' AND x.status<>'rejected'
                    JOIN private.interpretation_observation io ON io.interpretation_id=x.id AND io.evidence_role='supporting' AND io.ordinal=1
                    JOIN private.clause_observation_current o ON o.id=io.observation_id
                   WHERE pr.party_role='principal' AND pr.source_persona_id=p_persona) post ON true
    JOIN LATERAL private.relation_marriage_ordinals(post.occurrence_id) mo ON true
    JOIN private.interpretation_current ic ON ic.interpretation_key=mo.interpretation_key AND ic.predicate='relation.marriage' AND ic.status<>'rejected'
     AND NOT EXISTS (SELECT 1 FROM private.interpretation_party_current pr
                      WHERE pr.interpretation_key=ic.interpretation_key AND pr.party_role='principal' AND pr.source_persona_id IS DISTINCT FROM p_persona)
    JOIN LATERAL (SELECT o.occurrence_id,o.verbatim_text,o.post_char_from FROM private.interpretation_observation io JOIN private.clause_observation_current o ON o.id=io.observation_id
                   WHERE io.interpretation_id=ic.id AND io.evidence_role='supporting' AND io.ordinal=1) oc ON true
    CROSS JOIN LATERAL (SELECT private.import_vielse_noegle(ic.id) AS noegle) n
    LEFT JOIN private.creation_import_disposition d ON d.import_id=i.id AND d.koersel=i.koersel AND d.art='aegteskab' AND d.noegle=n.noegle
                                                   AND d.pakke_sha256=g.s3_pakke_sha256
   WHERE i.id=p_import_id
$$;

-- Barnets familie: vielsen med overskriftens nummer. Nummer 1 er også den ene vielse uden nummer, når en anden har 2, eller når der kun er den
-- (og teksten ikke har en vielse mere, medmindre overskriften nævner hendes navn).
-- Nævner overskriften et navn, skal dets sidste ord (efternavnet) stå i ægtefællens navn; fornavne staves forskelligt og prøves ikke. Uden læseligt
-- nummer gælder dagens regel. Peger overskriften ikke på præcis én vielse, der bliver til en familie, får barnet ingen mor (0): hellere det
-- end den eneste kendte, når bogen siger en anden.
CREATE FUNCTION private.barn_ordinal_af_overskrift(p_aegteskaber jsonb,p_nummer integer,p_navn text) RETURNS integer
LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  WITH v AS (
    SELECT x->>'valg' AS valg,(x->>'ordinal')::integer AS ordinal,(x->>'bogens_nummer')::integer AS nr,coalesce((x->>'overset')::boolean,false) AS overset,
           regexp_split_to_array(lower(coalesce(x->>'navn','')),'[ .,:;()-]+') AS ord
      FROM jsonb_array_elements(p_aegteskaber) x
  ), efternavn AS (
    SELECT (array_agg(w ORDER BY n DESC))[1] AS w FROM regexp_split_to_table(lower(p_navn),'[ .,:;()-]+') WITH ORDINALITY y(w,n) WHERE char_length(w)>=3
  ), m AS (
    SELECT v.* FROM v,efternavn e
     WHERE (v.nr=p_nummer OR (p_nummer=1 AND v.nr IS NULL AND (SELECT count(*) FROM v u WHERE u.nr IS NULL)=1
                              AND ((SELECT count(*) FROM v u)=1 AND (e.w IS NOT NULL OR NOT v.overset) OR EXISTS (SELECT 1 FROM v u WHERE u.nr=2))))
       AND (e.w IS NULL OR e.w=ANY(v.ord))
  )
  SELECT CASE WHEN p_nummer IS NULL THEN private.family_barn_ordinal(p_aegteskaber)
              WHEN (SELECT count(*) FROM m)=1 THEN (SELECT CASE WHEN m.valg='familie' THEN m.ordinal ELSE 0 END FROM m)
              ELSE 0 END
$$;

-- Ville et »ja« til vielsen flytte et barn, hvis familie importen allerede har skrevet (og ikke fjernet igen)?
CREATE FUNCTION private.vielse_ja_flytter_barn(p_import_id uuid,p_vielse_noegle text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT EXISTS (
    SELECT 1 FROM private.creation_import i
      JOIN private.interpretation_party_current pr ON pr.party_role='principal' AND pr.interpretation_key=split_part(p_vielse_noegle,'#',1)::uuid
      JOIN private.source_persona hp ON hp.id=pr.source_persona_id
      JOIN private.creation_import_batch cb ON cb.import_id=i.id
      JOIN private.reimport_event e ON e.batch_id=cb.batch_id AND e.operation='family_create' AND e.payload->>'foraelder_persona_key'=hp.persona_key
      JOIN private.creation_import_write w ON w.import_id=i.id AND w.tabel='family' AND w.op='INSERT' AND w.element_id=e.element_id
       AND NOT EXISTS (SELECT 1 FROM private.creation_import_write x WHERE x.import_id=w.import_id AND x.tabel='family' AND x.pk=w.pk AND x.op='DELETE' AND x.id>w.id)
     CROSS JOIN LATERAL (SELECT private.foraelder_vielser(i.id,hp.id,p_vielse_noegle) AS aeg) a
     CROSS JOIN LATERAL jsonb_array_elements(e.payload->'born') b
     CROSS JOIN LATERAL (SELECT private.barn_overskrift(i.source_id,b->>'record_key') AS o) o
     WHERE i.id=p_import_id
       AND private.barn_ordinal_af_overskrift(a.aeg,(o.o->>'nummer')::integer,o.o->>'navn') IS DISTINCT FROM (e.payload->>'ordinal')::integer)
$$;
REVOKE ALL ON FUNCTION private.aegteskabsoverskrift(text),private.barn_overskrift(bigint,text),private.foraelder_vielser(uuid,uuid,text),
  private.barn_ordinal_af_overskrift(jsonb,integer,text),private.vielse_ja_flytter_barn(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Payloadens form: et barn må bære nøglen overskrift ({observation_id, nummer} eller null). Om den skal være der, afgør skriveren efter profilen.
SELECT pg_temp.ret('private.family_create_payload_ok(text,jsonb,bigint)',
$q$       OR ARRAY(SELECT key FROM jsonb_object_keys(v_b) key ORDER BY key COLLATE "C") IS DISTINCT FROM ARRAY['persona_key','record_key']
$q$,
$q$       OR ARRAY(SELECT key FROM jsonb_object_keys(v_b-'overskrift') key ORDER BY key COLLATE "C") IS DISTINCT FROM ARRAY['persona_key','record_key']
       OR (jsonb_typeof(v_b->'overskrift')<>'null' AND (jsonb_typeof(v_b->'overskrift')<>'object'
           OR ARRAY(SELECT key FROM jsonb_object_keys(v_b->'overskrift') key ORDER BY key COLLATE "C") IS DISTINCT FROM ARRAY['nummer','observation_id']
           OR jsonb_typeof(v_b#>'{overskrift,nummer}') NOT IN ('number','null') OR jsonb_typeof(v_b#>'{overskrift,observation_id}')<>'string'))
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_family_create(uuid,text,jsonb)',
$q$v_barn_ids bigint[]:='{}';
BEGIN$q$,
$q$v_barn_ids bigint[]:='{}'; v_mor boolean; v_overskrift jsonb;
BEGIN$q$);
SELECT pg_temp.ret('public.red_apply_reimport_family_create(uuid,text,jsonb)',
$q$  v_pakke:=v_godkendelse.s3_pakke_sha256;
$q$,
$q$  v_pakke:=v_godkendelse.s3_pakke_sha256;
  v_mor:=private.import_har_profilvalg(v_import.id,ARRAY['mor_af_overskrift']);
  IF NOT v_mor AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_payload->'born') b WHERE b ? 'overskrift') THEN
    RAISE EXCEPTION 'FAMILY_CREATE_PAYLOAD_UGYLDIG';
  END IF;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_family_create(uuid,text,jsonb)',
$q$    IF private.family_barn_ordinal(v_aegtl) IS DISTINCT FROM v_ordinal THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE'; END IF;
$q$,
$q$    IF v_mor THEN v_aegtl:=private.foraelder_vielser(v_import.id,v_forelder.id);
    ELSIF private.family_barn_ordinal(v_aegtl) IS DISTINCT FROM v_ordinal THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE'; END IF;
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_family_create(uuid,text,jsonb)',
$q$      IF v_barn_person=v_forelder_person OR v_barn_person=ANY(v_alle) THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KONFLIKT'; END IF;
$q$,
$q$      IF v_barn_person=v_forelder_person OR v_barn_person=ANY(v_alle) THEN RAISE EXCEPTION 'FAMILY_CREATE_BARN_KONFLIKT'; END IF;
      IF v_mor THEN
        v_overskrift:=private.barn_overskrift(v_batch.source_id,v_b->>'record_key');
        IF v_b->'overskrift' IS DISTINCT FROM coalesce(v_overskrift-'navn','null'::jsonb) THEN RAISE EXCEPTION 'FAMILY_CREATE_OVERSKRIFT'; END IF;
        IF private.barn_ordinal_af_overskrift(v_aegtl,(v_overskrift->>'nummer')::integer,v_overskrift->>'navn') IS DISTINCT FROM v_ordinal THEN
          RAISE EXCEPTION 'FAMILY_CREATE_BARN_FAMILIE';
        END IF;
      END IF;
$q$);
SELECT pg_temp.ret('private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)',
$q$        IF v_d->'vaerdi'->>'valg'='familie' AND (SELECT count(*) FROM private.interpretation_party_current pr
$q$,
$q$        IF private.import_har_profilvalg(p_import_id,ARRAY['mor_af_overskrift']) THEN
          IF v_d->'vaerdi'->>'valg'='familie' AND private.vielse_ja_flytter_barn(p_import_id,v_d->>'noegle') THEN
            RAISE EXCEPTION 'IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET';
          END IF;
        ELSIF v_d->'vaerdi'->>'valg'='familie' AND (SELECT count(*) FROM private.interpretation_party_current pr
$q$);

-- ===== D9 Usikkerhed på en vielse =====================================================================================
-- En særskilt disposition ved siden af vielsens egen, for flere steder i kæden kræver vielsens værdi ordret. Kun sandsynlig og formodet: sikker er
-- standarden, og en omstridt vielse får ingen kildebinding (relation_binding_state) og kan derfor slet ikke skrives som familie af importen.
ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_art_check;
ALTER TABLE private.creation_import_disposition ADD CONSTRAINT creation_import_disposition_art_check CHECK (art IN
  ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag','vielse_konfidens'));
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$NOT IN ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag')$q$,
$q$NOT IN ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag','vielse_konfidens')$q$);
-- Vielsen skal findes i importens kilde og må ikke være fravalgt i samme godkendelse. »Ja« til vielsen kræves ikke her: importen skriver det først i
-- tillægget, når ægtefællen er afgjort. Siger tillægget nej, bliver der ingen familie, og konfidensen har ingen virkning.
CREATE FUNCTION private.vielse_konfidens_ok(p_source_id bigint,p_disposition jsonb,p_dispositioner jsonb) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT coalesce(p_disposition->'vaerdi' IN ('{"konfidens":"sandsynlig"}'::jsonb,'{"konfidens":"formodet"}'::jsonb)
    AND EXISTS (SELECT 1 FROM private.interpretation_current ic
                 WHERE ic.interpretation_key=CASE WHEN p_disposition->>'noegle' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}$'
                                                  THEN split_part(p_disposition->>'noegle','#',1)::uuid END
                   AND ic.source_id=p_source_id AND ic.predicate='relation.marriage' AND ic.status IN ('proposed','accepted')
                   AND private.import_vielse_noegle(ic.id)=p_disposition->>'noegle')
    AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_dispositioner) x WHERE x->>'art'='aegteskab' AND x->>'noegle'=p_disposition->>'noegle'
                      AND x->'vaerdi'<>'{"valg":"familie"}'::jsonb),false)
$$;
REVOKE ALL ON FUNCTION private.vielse_konfidens_ok(bigint,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$      IF (v_disposition->>'art'='foraeldre_par' AND private.foraeldre_par_vaerdi_ok(v_disposition->'vaerdi') IS NOT TRUE)
$q$,
$q$      IF (v_disposition->>'art'='foraeldre_par' AND private.foraeldre_par_vaerdi_ok(v_disposition->'vaerdi') IS NOT TRUE)
         OR (v_disposition->>'art'='vielse_konfidens'
          AND NOT private.vielse_konfidens_ok(v_import.source_id,v_disposition,p_payload->'dispositioner'))
$q$);

CREATE FUNCTION private.import_vielse_konfidens(p_import_id uuid,p_vielse_noegle text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT d.vaerdi->>'konfidens' FROM private.creation_import i
    JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
    JOIN private.creation_import_disposition d ON d.import_id=i.id AND d.koersel=i.koersel AND d.pakke_sha256=g.s3_pakke_sha256
   WHERE i.id=p_import_id AND d.art='vielse_konfidens' AND d.noegle=p_vielse_noegle
$$;
REVOKE ALL ON FUNCTION private.import_vielse_konfidens(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

SELECT pg_temp.ret('public.red_apply_reimport_family_create(uuid,text,jsonb)',
$q$  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_forelder_person,'partner',NULLIF(v_ordinal,0));
  IF v_aeg_egen THEN
    INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_aeg_person,'partner',v_ordinal);
$q$,
$q$  INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
    VALUES (v_fam,v_forelder_person,'partner',NULLIF(v_ordinal,0),private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'));
  IF v_aeg_egen THEN
    INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
      VALUES (v_fam,v_aeg_person,'partner',v_ordinal,private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'));
$q$);
SELECT pg_temp.ret('public.red_apply_reimport_family_marriage(uuid,text,jsonb)',
$q$    v_udskudt:=private.udskyd_partner(v_fam,v_aeg_person,v_ordinal,NULL,v_vielse.id);
    IF NOT v_udskudt THEN
      INSERT INTO public.family_member(family_id,person_id,rolle,ordinal) VALUES (v_fam,v_aeg_person,'partner',v_ordinal);
$q$,
$q$    v_udskudt:=private.udskyd_partner(v_fam,v_aeg_person,v_ordinal,private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'),v_vielse.id);
    IF NOT v_udskudt THEN
      INSERT INTO public.family_member(family_id,person_id,rolle,ordinal,konfidens)
        VALUES (v_fam,v_aeg_person,'partner',v_ordinal,private.import_vielse_konfidens(v_import.id,p_payload->>'vielse_noegle'));
$q$);

-- ===== D8 Samme person i to poster eller udgaver =======================================================================
-- Registreringen følger mønstret for de øvrige operationer: nøglen samme_som findes kun i antalsobjektet, når importen skriver en forbindelse.
SELECT private.ensure_reimport_operations(ARRAY['samme_som']);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$v_import_reverses bigint; v_authorized_count bigint;$q$,
$q$v_import_reverses bigint; v_authorized_count bigint; v_samme_som bigint;$q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$     OR (p_expected_counts ? 'import_reverse' AND ($q$,
$q$     OR (p_expected_counts ? 'samme_som' AND (jsonb_typeof(p_expected_counts->'samme_som')<>'number' OR coalesce(p_expected_counts->>'samme_som','') !~ '^[0-9]+$'))
     OR (p_expected_counts ? 'import_reverse' AND ($q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$,26,27,28)$q$,
$q$,26,27,28,29)$q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$'import_hide','import_reverse')) THEN$q$,
$q$'import_hide','import_reverse','samme_som')) THEN$q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$  v_import_reverses:=coalesce($q$,
$q$  v_samme_som:=coalesce((p_expected_counts->>'samme_som')::bigint,0);
  v_import_reverses:=coalesce($q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$+v_import_reverses)$q$,
$q$+v_import_reverses+v_samme_som)$q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$v_expected_import_reverses bigint;$q$,
$q$v_expected_import_reverses bigint; v_expected_samme_som bigint;$q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$     OR (v_batch.expected_counts ? 'import_reverse' AND ($q$,
$q$     OR (v_batch.expected_counts ? 'samme_som' AND (jsonb_typeof(v_batch.expected_counts->'samme_som')<>'number' OR coalesce(v_batch.expected_counts->>'samme_som','') !~ '^[0-9]+$'))
     OR (v_batch.expected_counts ? 'import_reverse' AND ($q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$,26,27,28)$q$,
$q$,26,27,28,29)$q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$'import_hide','import_reverse')) THEN$q$,
$q$'import_hide','import_reverse','samme_som')) THEN$q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$  v_expected_import_reverses:=coalesce($q$,
$q$  v_expected_samme_som:=coalesce((v_batch.expected_counts->>'samme_som')::bigint,0);
  v_expected_import_reverses:=coalesce($q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$+v_expected_import_reverses)$q$,
$q$+v_expected_import_reverses+v_expected_samme_som)$q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$ AND element.key !~ '^import-reverse:.+$'))$q$,
$q$ AND element.key !~ '^import-reverse:.+$' AND element.key !~ '^samme-som:.+$'))$q$);
SELECT pg_temp.ret('private.validate_reimport_authorization_payload(jsonb,jsonb)',
$q$key WHERE key ~ '^import-reverse:.+$')<>v_import_reverses THEN$q$,
$q$key WHERE key ~ '^import-reverse:.+$')<>v_import_reverses
      OR (SELECT count(*) FROM jsonb_object_keys(p_authorized_elements) key WHERE key ~ '^samme-som:.+$')<>v_samme_som THEN$q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$ AND item.key !~ '^import-reverse:'))$q$,
$q$ AND item.key !~ '^import-reverse:' AND item.key !~ '^samme-som:'))$q$);
SELECT pg_temp.ret('public.red_reimport_batch_result(uuid,uuid)',
$q$'import_hide','import_reverse') AND key IS NULL) THEN$q$,
$q$'import_hide','import_reverse','samme_som') AND key IS NULL) THEN$q$);
SELECT pg_temp.ret('public.red_finalize_reimport(uuid)',
$q$                 THEN jsonb_build_object('import_reverse',count(*) FILTER(WHERE operation='import_reverse')) ELSE '{}'::jsonb END
$q$,
$q$                 THEN jsonb_build_object('import_reverse',count(*) FILTER(WHERE operation='import_reverse')) ELSE '{}'::jsonb END
         || CASE WHEN v_batch.expected_counts ? 'samme_som'
                 THEN jsonb_build_object('samme_som',count(*) FILTER(WHERE operation='samme_som')) ELSE '{}'::jsonb END
$q$);

-- Identitetsvagten tæller hver ændring op i private.identity_mutation_generation, som en import ellers aldrig må røre. Kun skriveren nedenfor sætter
-- app.import_samme_som til sin batch, mens den skriver sin ene forbindelse. Tælleren er ikke importens data og kommer ikke på skrivelisten.
SELECT pg_temp.ret('private.creation_import_capture()',
$q$  IF v_klasse='aldrig' THEN RAISE EXCEPTION 'IMPORT_TABEL_FORBUDT' USING DETAIL=v_tabel; END IF;
$q$,
$q$  IF v_tabel='private.identity_mutation_generation' AND TG_OP='UPDATE' AND current_setting('app.import_samme_som',true)=v_batch::text THEN
    RETURN NULL;
  END IF;
  IF v_klasse='aldrig' THEN RAISE EXCEPTION 'IMPORT_TABEL_FORBUDT' USING DETAIL=v_tabel; END IF;
$q$);
SELECT pg_temp.ret('private.creation_import_tabelklasse()',
$q$holder kun, så længe en import ikke skriver samme_som/ikke_samme_som$q$,
$q$kun importens egen samme_som-skriver må tælle den op (app.import_samme_som), og ændringen kommer ikke på skrivelisten$q$);

-- Dispositionen: nøglen er aliaspostens record_key, og målet er en anden post i importen eller en person, der findes i forvejen (person_id-kolonnen).
CREATE FUNCTION private.samme_person_vaerdi_ok(p_noegle text,p_vaerdi jsonb,p_har_person boolean) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
  SELECT coalesce(jsonb_typeof(p_vaerdi)='object' AND jsonb_typeof(p_vaerdi->'begrundelse')='string' AND btrim(p_vaerdi->>'begrundelse')<>''
    AND CASE p_vaerdi->>'maal'
      WHEN 'post' THEN NOT p_har_person AND p_vaerdi-ARRAY['maal','begrundelse','record_key']='{}'::jsonb AND jsonb_typeof(p_vaerdi->'record_key')='string'
                       AND btrim(p_vaerdi->>'record_key')<>'' AND p_vaerdi->>'record_key'<>p_noegle
      WHEN 'person' THEN p_har_person AND p_vaerdi-ARRAY['maal','begrundelse']='{}'::jsonb
      ELSE false END,false)
$$;
REVOKE ALL ON FUNCTION private.samme_person_vaerdi_ok(text,jsonb,boolean) FROM PUBLIC,anon,authenticated,service_role;
ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_art_check;
ALTER TABLE private.creation_import_disposition ADD CONSTRAINT creation_import_disposition_art_check CHECK (art IN
  ('slaegt','identitet','hovedpost','aegteskab','prod_person','uden_familie','foraeldre_par','doedsgrundlag','vielse_konfidens','samme_person'));
ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_check;
ALTER TABLE private.creation_import_disposition ADD CONSTRAINT creation_import_disposition_check CHECK (person_id IS NULL OR art IN ('identitet','prod_person','samme_person'));
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$'doedsgrundlag','vielse_konfidens')$q$,
$q$'doedsgrundlag','vielse_konfidens','samme_person')$q$);
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$v_disposition->>'art' NOT IN ('identitet','prod_person')$q$,
$q$v_disposition->>'art' NOT IN ('identitet','prod_person','samme_person')$q$);
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$         OR (v_disposition->>'art'='vielse_konfidens'
$q$,
$q$         OR (v_disposition->>'art'='samme_person'
          AND NOT private.samme_person_vaerdi_ok(v_disposition->>'noegle',v_disposition->'vaerdi',v_disposition ? 'person_id'))
         OR (v_disposition->>'art'='vielse_konfidens'
$q$);

-- To kendte blindgyder afvises, før noget er skrevet. En kæde (A er B, og B er C) kan ikke skrives i enhver rækkefølge: begge skal pege på C. Og en
-- person fra en anden import, der stadig kan fortrydes, må ikke bindes: forbindelsen ville spærre den imports fortrydelse. Vent, til dens vindue er
-- lukket og registreret (red_luk_import_vindue) eller 14 dage efter publiceringen.
CREATE FUNCTION private.kraev_samme_person_mulig(p_import_id uuid,p_dispositioner jsonb) RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,private AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_dispositioner) a JOIN jsonb_array_elements(p_dispositioner) b ON b->>'noegle'=a#>>'{vaerdi,record_key}' AND b->>'noegle'<>a->>'noegle'
              WHERE a->>'art'='samme_person' AND b->>'art'='samme_person') THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_SAMME_PERSON_KAEDE';
  END IF;
  -- CASE, så et ugyldigt id når formkontrollen i stedet for at fejle her.
  IF EXISTS (SELECT 1 FROM (SELECT CASE WHEN x->>'art'='samme_person' AND x->>'person_id' ~ '^-?[0-9]{1,18}$' THEN (x->>'person_id')::bigint END AS id
                              FROM jsonb_array_elements(p_dispositioner) x) d
               CROSS JOIN LATERAL (SELECT pid FROM public._samme_som_gruppe(d.id) UNION SELECT d.id) g(pid)
               JOIN private.creation_import_write w ON w.tabel='person' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',g.pid)
               JOIN private.creation_import i ON i.id=w.import_id
              WHERE d.id IS NOT NULL AND i.id<>p_import_id AND i.status<>'fortrudt' AND i.vindue_lukket_at IS NULL
                AND (i.publiceret_at IS NULL OR i.publiceret_at+interval '14 days'>clock_timestamp())) THEN
    RAISE EXCEPTION 'IMPORT_GODKENDELSE_SAMME_PERSON_ANDEN_IMPORT';
  END IF;
END $$;
REVOKE ALL ON FUNCTION private.kraev_samme_person_mulig(uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
SELECT pg_temp.ret('public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)',
$q$    INSERT INTO private.creation_import_godkendelse(
$q$,
$q$    PERFORM private.kraev_samme_person_mulig(v_import.id,p_payload->'dispositioner');
    INSERT INTO private.creation_import_godkendelse(
$q$);

-- En godkendt forbindelse, der ikke er skrevet, er et hul i dækningen: ellers ville læseren se den samme person to gange.
SELECT pg_temp.ret('private.import_daekning(uuid)',
$q$  ORDER BY 1,2
$q$,
$q$  UNION ALL
  SELECT d.noegle,'samme_person'::text,1,q.n,1-q.n FROM imp JOIN private.creation_import_disposition d ON d.import_id=imp.id AND d.koersel=imp.koersel AND d.art='samme_person'
    CROSS JOIN LATERAL (SELECT (EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_event e ON e.batch_id=c.batch_id
                                   JOIN public.relation r ON r.id=(e.payload#>>'{result_receipt,relation_id}')::bigint AND r.rolle='samme_som'
                                  WHERE c.import_id=imp.id AND c.koersel=imp.koersel AND e.operation='samme_som' AND e.element_id='samme-som:'||d.noegle))::integer AS n) q
  ORDER BY 1,2
$q$);

-- Personen bag en post i importens kilde: den accepterede identitet på postens egen persona.
CREATE FUNCTION private.import_postens_person(p_source_id bigint,p_prefix text,p_record_key text) RETURNS bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,private AS $$
  SELECT i.canonical_person_id FROM private.source_persona sp JOIN private.source_persona_identity i ON i.source_persona_id=sp.id AND i.decision_status='accepted'
   WHERE sp.source_id=p_source_id AND sp.persona_key=p_prefix||p_record_key
$$;
REVOKE ALL ON FUNCTION private.import_postens_person(bigint,text,text) FROM PUBLIC,anon,authenticated,service_role;

-- Skriveren. Elementet er samme-som:<record_key>, payloaden {record_key, source_id}; begge personer findes af serveren. Retningen er altid
-- importens egen post → målet, og er målet selv et alias, bruges gruppens kanoniske person. Kræver, at hele målets gruppe er død og ikke privat:
-- livsstatus og privat smitter via samme_som, så en levende i gruppen ville skjule den nye person og omvendt. Påstanden bærer den godkendte
-- begrundelse og er uforanderlig som importens øvrige; en redaktør kan stadig fjerne en forkert forbindelse med red_fjern_samme_som, men før importen er
-- færdig viser dækningen så et hul, og næste batch skriver den igen. Har redaktionen allerede forbundet de to, er elementet dækket (»findes«).
-- Låseorden som family_create.
CREATE FUNCTION public.red_apply_reimport_samme_som(p_batch_id uuid,p_element_id text,p_payload jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,private,extensions AS $$
DECLARE v_batch private.reimport_batch%ROWTYPE; v_import private.creation_import%ROWTYPE; v_event record; v_disp private.creation_import_disposition%ROWTYPE;
  v_config jsonb; v_prefix text; v_alias bigint; v_maal bigint; v_valgt bigint; v_gruppe bigint[]; v_rel bigint; v_side integer; v_ass bigint;
  v_status text:='oprettet'; v_receipt jsonb;
BEGIN
  PERFORM private.require_reimport_writer_editor();
  PERFORM pg_advisory_xact_lock(hashtext('samme_som_mutation'));
  LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;
  SELECT i.* INTO v_import FROM private.creation_import_batch c JOIN private.creation_import i ON i.id=c.import_id
   WHERE c.batch_id=p_batch_id AND c.begin_xid=pg_current_xact_id_if_assigned() AND NOT c.import_finaliseret
     AND current_setting('app.creation_import_batch',true)=p_batch_id::text;
  IF NOT FOUND THEN RAISE EXCEPTION 'SAMME_SOM_IMPORT_KRAEVET'; END IF;
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'SAMME_SOM_ISOLATION'; END IF;
  v_batch:=private.require_reimport_open_batch(p_batch_id);
  IF p_element_id IS NULL OR p_element_id !~ '^samme-som:.+$' OR p_payload IS NULL
     OR (SELECT a.authorized_elements->p_element_id FROM private.reimport_authorization a WHERE a.id=v_batch.authorization_id) IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION 'REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED';
  END IF;
  IF p_payload IS DISTINCT FROM jsonb_build_object('record_key',substr(p_element_id,11),'source_id',v_batch.source_id) THEN
    RAISE EXCEPTION 'SAMME_SOM_PAYLOAD_UGYLDIG';
  END IF;
  -- Genafspilning i samme batch: elementet er bundet til autorisationens payload, så den lagrede kvittering gælder.
  SELECT operation,payload INTO v_event FROM private.reimport_event WHERE batch_id=p_batch_id AND element_id=p_element_id;
  IF FOUND THEN RETURN v_event.payload->'result_receipt'; END IF;
  SELECT d.* INTO v_disp FROM private.creation_import_disposition d
    JOIN private.creation_import_godkendelse g ON g.import_id=d.import_id AND g.koersel=d.koersel AND g.s3_pakke_sha256=d.pakke_sha256
   WHERE d.import_id=v_import.id AND d.koersel=v_import.koersel AND d.art='samme_person' AND d.noegle=p_payload->>'record_key';
  IF NOT FOUND THEN RAISE EXCEPTION 'SAMME_SOM_DISPOSITION_MANGLER'; END IF;
  SELECT w.writer_config INTO STRICT v_config FROM private.reimport_writer_profile w
   WHERE w.source_id=v_batch.source_id AND w.profile_id=v_batch.profile_id AND w.profile_sha256=v_batch.profile_sha256;
  v_prefix:=v_config->>'persona_key_prefix';

  v_alias:=private.import_postens_person(v_batch.source_id,v_prefix,v_disp.noegle);
  v_maal:=coalesce(v_disp.person_id,private.import_postens_person(v_batch.source_id,v_prefix,v_disp.vaerdi->>'record_key'));
  IF v_alias IS NULL OR v_maal IS NULL THEN RAISE EXCEPTION 'SAMME_SOM_PERSON_MANGLER'; END IF;
  IF v_alias=v_maal THEN RAISE EXCEPTION 'SAMME_SOM_SIG_SELV'; END IF;
  PERFORM private.kraev_egen_person(v_import.id,v_alias);
  v_valgt:=v_maal;
  -- Gruppens kanoniske person: den, der ikke selv peger videre.
  SELECT r.id INTO v_rel FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=v_alias;
  SELECT array_agg(g.pid ORDER BY g.pid) INTO v_gruppe FROM (SELECT pid FROM public._samme_som_gruppe(v_maal) UNION SELECT v_maal) g(pid);
  SELECT g.pid INTO STRICT v_maal FROM unnest(v_gruppe) g(pid)
   WHERE NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=g.pid);
  PERFORM private.lock_identity_people(v_gruppe||v_alias);
  IF EXISTS (SELECT 1 FROM public.person p WHERE p.id=ANY(v_gruppe||v_alias) AND p.levende IS DISTINCT FROM false) THEN RAISE EXCEPTION 'SAMME_SOM_IKKE_AFDOED'; END IF;
  IF EXISTS (SELECT 1 FROM public.person p WHERE p.id=ANY(v_gruppe||v_alias) AND p.privat IS DISTINCT FROM false) THEN RAISE EXCEPTION 'SAMME_SOM_PRIVAT'; END IF;

  IF v_alias=ANY(v_gruppe) THEN
    -- De to er allerede forbundet: af en tidligere batch eller af redaktionen, som kan have valgt den modsatte retning.
    IF v_rel IS NULL THEN
      SELECT r.id INTO STRICT v_rel FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=v_valgt;
    END IF;
    v_status:=CASE WHEN EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=v_import.id AND w.tabel='relation' AND w.op='INSERT'
                                  AND w.pk=jsonb_build_object('id',v_rel)) THEN 'genbrugt' ELSE 'findes' END;
  ELSIF v_rel IS NOT NULL OR EXISTS (SELECT 1 FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
                                       AND r.objekt_id=v_alias) THEN
    RAISE EXCEPTION 'SAMME_SOM_AFVIGER';                 -- posten er allerede forbundet med en anden, i den ene eller den anden retning
  ELSE
    IF private.identity_components_have_rejection(v_alias,v_maal) THEN RAISE EXCEPTION 'SAMME_SOM_MODSAGT'; END IF;
    SELECT o.page_from INTO v_side FROM private.source_persona sp JOIN private.source_persona_mention pm ON pm.persona_id=sp.id AND pm.mention_role='primary'
      JOIN private.source_mention m ON m.id=pm.mention_id JOIN private.source_observation o ON o.id=m.observation_id
     WHERE sp.source_id=v_batch.source_id AND sp.persona_key=v_prefix||v_disp.noegle ORDER BY pm.ordinal LIMIT 1;
    IF v_side IS NULL THEN RAISE EXCEPTION 'SAMME_SOM_SIDE'; END IF;
    PERFORM set_config('app.import_samme_som',p_batch_id::text,true);
    INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',v_alias,'person',v_maal,'samme_som') RETURNING id INTO v_rel;
    PERFORM set_config('app.import_samme_som','',true);
    INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) VALUES ('relation',v_rel,v_disp.vaerdi->>'begrundelse') RETURNING id INTO v_ass;
    INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,kvalitet)
      VALUES (v_ass,v_batch.source_id,v_side::text,replace(v_config->>'citation_label_template','{page_from}',v_side::text),'primær');
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
      VALUES ('relation',v_rel,v_ass,'afklaret','samme-som-v1',current_date);
  END IF;

  v_receipt:=jsonb_build_object('status',v_status,'alias_id',v_alias,'objekt_id',v_maal,'relation_id',v_rel);
  INSERT INTO private.reimport_event(batch_id,element_id,operation,source_record_key,canonical_person_id,payload,after_sha256)
  VALUES (p_batch_id,p_element_id,'samme_som',v_disp.noegle,v_alias,p_payload||jsonb_build_object('result_receipt',v_receipt),
          private.reimport_canonical_json_sha256(v_receipt));
  RETURN v_receipt;
END $$;
REVOKE ALL ON FUNCTION public.red_apply_reimport_samme_som(uuid,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_apply_reimport_samme_som(uuid,text,jsonb) TO authenticated;

-- ===== Hastighed: den gældende fortolkning slås op alene ==============================================================
-- interpretation_current finder den nyeste version af ALLE fortolkninger, og valideringen slog op i den 7 gange pr. oplysning. På DAA 1929 (15.800
-- fortolkninger) kostede et opslag ca. 0,1 s, og prisen vokser med hele basen, ikke med bogen. Opslaget er nu bundet til én nøgle ad gangen. Rækken er den
-- samme som i interpretation_current (samme orden); låseordenen er uændret.

SELECT pg_temp.ret('private.validate_interpretation_promotion_items(jsonb,boolean)',
$g$     WHERE interpretation.id=ANY(ARRAY(
       SELECT current_interpretation.id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
$g$,
$n$     WHERE interpretation.id=ANY(ARRAY(
       SELECT current_interpretation.id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
$n$);

SELECT pg_temp.ret('private.validate_interpretation_promotion_items(jsonb,boolean)',
$g$     WHERE rule_line.predicate=ANY(ARRAY(
       SELECT current_interpretation.predicate
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
$g$,
$n$     WHERE rule_line.predicate=ANY(ARRAY(
       SELECT current_interpretation.predicate
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
$n$);

SELECT pg_temp.ret('private.validate_interpretation_promotion_items(jsonb,boolean)',
$g$     WHERE persona.id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
$g$,
$n$     WHERE persona.id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
$n$);

SELECT pg_temp.ret('private.validate_interpretation_promotion_items(jsonb,boolean)',
$g$     WHERE identity_state.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
$g$,
$n$     WHERE identity_state.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
$n$);

SELECT pg_temp.ret('private.validate_interpretation_promotion_items(jsonb,boolean)',
$g$     WHERE placement.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation_current current_interpretation
         JOIN private.interpretation requested
           ON requested.interpretation_key=current_interpretation.interpretation_key
$g$,
$n$     WHERE placement.source_persona_id=ANY(ARRAY(
       SELECT current_interpretation.source_persona_id
         FROM private.interpretation requested
         CROSS JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
             ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation
$n$);

SELECT pg_temp.ret('private.validate_interpretation_promotion_items(jsonb,boolean)',
$g$      LEFT JOIN private.interpretation_current current_interpretation
        ON current_interpretation.interpretation_key=requested.interpretation_key
$g$,
$n$      LEFT JOIN LATERAL (SELECT * FROM private.interpretation gaeldende WHERE gaeldende.interpretation_key=requested.interpretation_key
         ORDER BY gaeldende.version DESC,gaeldende.created_at DESC,gaeldende.id DESC LIMIT 1) current_interpretation ON true
$n$);

COMMIT;
