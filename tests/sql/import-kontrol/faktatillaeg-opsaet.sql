-- Opdigtet fixture til tests/sql/test-faktatillaeg-udtraek.py (7b L2/L3, det læsende udtræk). COMMITter, fordi udtrækket kører i
-- egne forbindelser. Kør i en kopi af testbasen (createdb -T reimport_legacy_empty_153), aldrig i den delte og ikke i udvaelg_20g.
-- To importer: person-701 (den, udtrækket læser) og person-702 (må ikke komme med). Nøglerne står i public.faktatillaeg_test.
-- Ord, der ender på »ord«, må ikke findes noget sted i udtrækket.
BEGIN;
\ir rygrad-fixture.sql
\ir hjaelpere.sql
\ir person-fixture.sql
\ir identitet-fixture.sql
\ir fakta-fixture.sql

CREATE TABLE public.faktatillaeg_test(navn text PRIMARY KEY, import_key text NOT NULL);
INSERT INTO public.faktatillaeg_test VALUES ('hoved','person-701'),('anden','person-702'),('ukendt','findes-ikke');

-- Offentlige personer, som fandtes før importen. Deres id'er ligger under dem, writerne opretter.
--   -990201 død, alias for ft-a   -990202 levende, alias for ft-grp   -990203 død partner   -990204 partner uden levende-svar
--   -990205 død partner med levende tvilling -990206   -990207 død, kanonisk række for ft-al   -990208 uden for alt
--   -990211 død partner (kladde) og -990212 samme menneske på en anden række   -990213 død, men privat partner
--   -990215 og -990216 to forskellige døde partnere
INSERT INTO public.person(id,staged,levende,privat) VALUES
  (-990201,false,false,false),(-990202,false,true,false),(-990203,false,false,false),(-990204,false,NULL,false),
  (-990205,false,false,false),(-990206,false,true,false),(-990207,false,false,false),(-990208,false,false,false),
  (-990211,true,false,false),(-990212,false,false,false),(-990213,false,false,true),
  (-990215,false,false,false),(-990216,false,false,false);
SELECT public.red_upsert_fakta('person',x.id,'navn',x.navn,NULL,NULL,NULL,NULL,'Opdigtet') IS NOT NULL
  FROM (VALUES (-990201,'Alias Opdigtsen'),(-990202,'Gruppeord Levende'),(-990203,'Else Prøvedatter'),(-990204,'Levendepartnerord Prøve'),
               (-990205,'Tvillingeord Partner'),(-990206,'Tvillingeord Levende'),(-990207,'Kanon Opdigtsen'),(-990208,'Udenforord Person'),
               (-990061,'Gammel Opdigtsen'),(-990211,'Dobbelt Prøve'),(-990212,'Dobbelt Prøve'),(-990213,'Privatpartnerord Prøve'),
               (-990215,'Første Prøve'),(-990216,'Anden Prøve')) x(id,navn) \g /dev/null

CREATE TEMP TABLE ft_person(noegle text PRIMARY KEY, id bigint NOT NULL) ON COMMIT DROP;
DO $$
DECLARE v_s jsonb; v_a jsonb; v_p jsonb; v_extra jsonb;
BEGIN
  -- Posterne: ft-a hovedpersonen; ft-obj objektformen; ft-kn accepteret uden for importen; ft-lev levende; ft-grp levende i
  -- samme_som-gruppen; ft-al alias; ft-par levende partner; ft-bind skrevne (bundne) oplysninger; ft-fm bindes til en
  -- person, der fandtes (ingen oprettelse). Vielsesreglerne: ft-v0 uden familie; ft-v1 kun selv partner; ft-v2 to vielser og ét
  -- registreret ægteskab; ft-vs samme ægtefælle på to rækker; ft-v3 to vielser og to døde ægtefæller (lovligt); ft-priv privat
  -- person; ft-pp privat partner.
  v_extra:=to_jsonb(ARRAY[
    '{"key":"ft-a","gate":"ny_person","interps":[["person.birth","f. 1700"],["person.death","† 1760"],
      ["person.name","Navneforslagsord"],["mention.person","Omtaleord"],["person.title","Opdigtridder"],
      ["person.estate","Prøvegaard 1700-10"],["event.acquisition","købte 1705 Prøvegaard"],
      ["person.office","amtmand i Prøveamt 1720-30"],["person.rank","kaptajn 1720","unresolved"],
      ["person.decoration","Prøveorden","superseded"],["person.burial","begr. 1760 i Prøvekirke"],
      ["event.marriage","g. 1720 m. Levendepartnerord"],["person.education","Prøveskole"],
      ["person.title","Løsgreveord",null,"uden_persona"],["lineage.adelsnavn","af Prøve",null,"uden_persona"]]}'::jsonb,
    '{"key":"ft-obj","gate":"ny_person","form":"objekt","interps":[["person.birth","f. 1701"],["person.title","Objektgreve"]]}',
    '{"key":"ft-kn","gate":"ny_person","interps":[["person.birth","f. 1702"],["person.title","Redaktørgreve"],
      ["event.marriage","g. 1720 i Prøvekirke m. Else Prøvedatter"]]}',
    '{"key":"ft-lev","gate":"ny_person","interps":[["person.birth","f. 1703"],["person.title","Levendetitelord"],
      ["lineage.adelsnavn","af Levendenavneord"]]}',
    '{"key":"ft-grp","gate":"ny_person","interps":[["person.birth","f. 1704"],["person.title","Gruppetitelord"]]}',
    '{"key":"ft-al","gate":"ny_person","interps":[["person.birth","f. 1706"],["person.title","Aliaspostgreve"]]}',
    '{"key":"ft-par","gate":"ny_person","interps":[["person.birth","f. 1707"],["person.title","Pargreve"],
      ["event.marriage","g. 1730 m. Levendepartnerord"]]}',
    '{"key":"ft-bind","gate":"ny_person","interps":[["person.name","Testa Bunden","accepted"],
      ["person.birth","f. 1705","accepted"],["person.death","† 1765"]]}',
    '{"key":"ft-fm","interps":[["person.birth","f. 1708"],["person.title","Fremmedtitelord"]]}',
    '{"key":"ft-v0","gate":"ny_person","interps":[["person.birth","f. 1709"],["event.marriage","g. 1731 m. Ukendtpartsord"]]}',
    '{"key":"ft-v1","gate":"ny_person","interps":[["person.birth","f. 1710"],["event.marriage","g. 1732 m. Enpartsmageord"]]}',
    '{"key":"ft-v2","gate":"ny_person","interps":[["person.birth","f. 1711"],["event.marriage","g. 1733 m. Tomageord"],
      ["event.marriage","g. 2. gang m. Andetmageord"]]}',
    '{"key":"ft-vs","gate":"ny_person","interps":[["person.birth","f. 1712"],["event.marriage","g. 1734 m. Dobbeltmageord"],
      ["event.marriage","g. 1735 m. Dobbeltmageord"]]}',
    '{"key":"ft-v3","gate":"ny_person","interps":[["person.birth","f. 1713"],["event.marriage","g. 1736 m. Første Prøve"],
      ["event.marriage","g. 1737 m. Anden Prøve"],["event.marriage","g. 1738 m. Erstattetmageord","superseded"]]}',
    '{"key":"ft-priv","gate":"ny_person","interps":[["person.birth","f. 1714"],["person.title","Privattitelord"],
      ["lineage.adelsnavn","af Privatnavneord"]]}',
    '{"key":"ft-pp","gate":"ny_person","interps":[["person.birth","f. 1715"],["event.marriage","g. 1739 m. Privatmageord"]]}']::jsonb[]);
  v_s:=pg_temp.pf_scenarie(701,0,true,v_extra);
  v_p:=pg_temp.fk_personer(v_s,'ft-s5',ARRAY['ft-a','ft-obj','ft-kn','ft-lev','ft-grp','ft-al','ft-par','ft-bind',
    'ft-v0','ft-v1','ft-v2','ft-vs','ft-v3','ft-priv','ft-pp']);
  PERFORM pg_temp.fk_koer((v_s->>'import')::uuid,'ft-bind',jsonb_build_array(
    pg_temp.fk_payload(v_s,'ft-bind','navn'),pg_temp.fk_payload(v_s,'ft-bind','fødsel')));
  -- En titel, redaktøren accepterer UDEN for importen: den nye version står ikke på skrivelisten, men nøglen gør.
  PERFORM private.decide_interpretation_core(i.id,i.version,'accepted','{"fixture":"faktatillaeg"}',
      '11000000-0000-0000-0000-00000000ca03','fixture')
    FROM private.interpretation i WHERE i.source_persona_id=(v_s#>>'{records,ft-kn,persona}')::uuid AND i.predicate='person.title';
  PERFORM private.decide_interpretation_core(i.id,i.version,'rejected','{"fixture":"faktatillaeg"}',
      '11000000-0000-0000-0000-00000000ca03','fixture')
    FROM private.interpretation i WHERE i.source_persona_id=(v_s#>>'{records,ft-a,persona}')::uuid AND i.predicate='person.office';
  -- ft-fm: et menneske binder personaen til en person, der fandtes (ingen batch åben).
  PERFORM set_config('app.creation_import_batch','',true);
  PERFORM private.decide_source_persona_identity((v_s#>>'{records,ft-fm,persona}')::uuid,-990061,0,'accepted',
    '{"basis":"web_detail","note":"før importen"}','human');
  INSERT INTO pg_temp.ft_person SELECT key,value::bigint FROM jsonb_each_text(v_p);

  -- Uden autovacuum i transaktionen bliver skrivelisteopslagene ellers langsomme ved den næste import.
  ANALYZE private.creation_import_write; ANALYZE private.creation_import_batch;
  v_a:=pg_temp.pf_scenarie(702,0,true,
    '[{"key":"andet","interps":[["person.birth","f. 1700"],["person.title","Andenimportord"]],"gate":"ny_person"}]');
  PERFORM pg_temp.fk_personer(v_a,'ft-andet-s5',ARRAY['andet']);
END $$;

-- Importens personer er kladder; ft-a udgives, så udtrækket ses med begge værdier.
UPDATE public.person SET staged=false WHERE id=(SELECT id FROM ft_person WHERE noegle='ft-a');

-- samme_som går fra alias til den kanoniske række.
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
SELECT 'person',-990201,'person',id,'samme_som' FROM ft_person WHERE noegle='ft-a'
UNION ALL SELECT 'person',-990202,'person',id,'samme_som' FROM ft_person WHERE noegle='ft-grp'
UNION ALL SELECT 'person',id,'person',-990207,'samme_som' FROM ft_person WHERE noegle='ft-al'
UNION ALL SELECT 'person',-990206,'person',-990205,'samme_som'
UNION ALL SELECT 'person',-990212,'person',-990211,'samme_som';

-- Referencedata: steder, godser (et sammenlagt, et »ikke et gods«) og to organisationer.
INSERT INTO public.place(id,navn,type) OVERRIDING SYSTEM VALUE VALUES
  (-990301,'Opdigt S.',NULL),(-990302,'Prøvekøbing By',NULL),(-990303,'Relativord','relativ_henvisning');
INSERT INTO public.place_navneform(place_id,navneform,oprindelse,opslag) VALUES
  (-990302,'Prøvekøbing','redaktion',true),(-990302,'Skjultformord','redaktion',false);
INSERT INTO public.estate(id,navn,slags,sted_id) OVERRIDING SYSTEM VALUE VALUES
  (-990401,'Prøvegaard','gård',-990301),(-990402,'Gammel Prøvegaard','gård',NULL),(-990403,'Prøveleddet','ikke_gods',NULL);
INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
VALUES ('estate',-990402,'estate',-990401,'sammenlagt_i');
INSERT INTO public.organisation(id,navn,slags) OVERRIDING SYSTEM VALUE VALUES
  (-990501,'Prøve Amt','amt'),(-990502,'Prøve Regiment','regiment');

-- Familier: ft-a med en død partner; ft-a's alias med en levende; ft-par med en partner uden levende-svar og med en død partner,
-- hvis tvilling lever; ft-kn med en død partner.
INSERT INTO public.family(id,type) OVERRIDING SYSTEM VALUE VALUES
  (-990601,'vielse'),(-990602,'vielse'),(-990603,'vielse'),(-990604,'vielse'),(-990605,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,ordinal)
SELECT -990601,id,'partner',1 FROM ft_person WHERE noegle='ft-a'
UNION ALL SELECT -990601,-990203,'partner',1
UNION ALL SELECT -990602,-990201,'partner',1 UNION ALL SELECT -990602,-990204,'partner',1
UNION ALL SELECT -990603,id,'partner',1 FROM ft_person WHERE noegle='ft-par'
UNION ALL SELECT -990603,-990204,'partner',2
UNION ALL SELECT -990604,id,'partner',2 FROM ft_person WHERE noegle='ft-par'
UNION ALL SELECT -990604,-990205,'partner',1
UNION ALL SELECT -990605,id,'partner',1 FROM ft_person WHERE noegle='ft-kn'
UNION ALL SELECT -990605,-990203,'partner',1;

-- Vielsesreglerne: 606 kun ft-v1 (en familie med personen og dens alias afvises af _tjek_partner_loft); 608 ft-v2; 609/610 ft-vs; 611/612 ft-v3; 613 privat partner.
INSERT INTO public.family(id,type) OVERRIDING SYSTEM VALUE
SELECT -g,'vielse' FROM generate_series(990606,990613) g WHERE g<>990607;
INSERT INTO public.family_member(family_id,person_id,rolle,ordinal)
SELECT x.fam,p.id,'partner',x.ord FROM (VALUES (-990606,'ft-v1',1),(-990608,'ft-v2',1),(-990609,'ft-vs',1),
    (-990610,'ft-vs',2),(-990611,'ft-v3',1),(-990612,'ft-v3',2),(-990613,'ft-pp',1)) x(fam,noegle,ord)
  JOIN ft_person p ON p.noegle=x.noegle
UNION ALL SELECT x.fam,x.id,'partner',1 FROM (VALUES (-990608,-990215),(-990609,-990211),(-990610,-990212),
    (-990611,-990215),(-990612,-990216),(-990613,-990213)) x(fam,id);

-- Et faktum med påstand, kilde og (hvis p_status gives) konklusion.
CREATE FUNCTION pg_temp.ft_fakta(p_type text,p_id bigint,p_faktatype text,p_tekst text,p_status text,p_dato text DEFAULT NULL,
  p_sted bigint DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_f bigint; v_a bigint;
BEGIN
  INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype,sted_id) VALUES (p_type,p_id,p_faktatype,p_sted) RETURNING id INTO v_f;
  INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw) VALUES ('fact',v_f,p_tekst,p_dato) RETURNING id INTO v_a;
  INSERT INTO public.citation(assertion_id,source_id) VALUES (v_a,-990061);
  IF p_status IS NOT NULL THEN
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_f,v_a,p_status);
  END IF;
END $$;
-- Et ejerforhold eller embede med påstand, kilde og (medmindre p_status er NULL) konklusion.
CREATE FUNCTION pg_temp.ft_forhold(p_person bigint,p_type text,p_maal bigint,p_rolle text,p_periode text,
  p_status text DEFAULT 'afklaret') RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_r bigint; v_a bigint;
BEGIN
  INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
    VALUES ('person',p_person,p_type,p_maal,p_rolle,p_periode) RETURNING id INTO v_r;
  INSERT INTO public.assertion(target_type,target_id) VALUES ('relation',v_r) RETURNING id INTO v_a;
  INSERT INTO public.citation(assertion_id,source_id) VALUES (v_a,-990061);
  IF p_status IS NOT NULL THEN
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('relation',v_r,v_a,p_status);
  END IF;
END $$;

SELECT pg_temp.ft_fakta('person',id,'titel','Trukketgreve','tilbagetrukket'),
       pg_temp.ft_fakta('person',id,'titel','Uafgjortgreve',NULL),
       pg_temp.ft_fakta('person',id,'begravelse',NULL,'afklaret','1760',-990302),
       pg_temp.ft_forhold(id,'estate',-990401,'ejer','1700-10'),
       pg_temp.ft_forhold(id,'organisation',-990501,'amtmand','1720-30'),
       pg_temp.ft_forhold(id,'estate',-990401,'medejer','1705','tilbagetrukket'),
       pg_temp.ft_forhold(id,'organisation',-990502,'oberst','1725',NULL)
  FROM ft_person WHERE noegle='ft-a' \g /dev/null
-- Anden påstand på begravelsen, uden kilde og ikke valgt.
INSERT INTO public.assertion(target_type,target_id,date_raw)
SELECT 'fact',f.id,'1761' FROM public.fact f JOIN ft_person p ON p.id=f.subjekt_id AND p.noegle='ft-a'
 WHERE f.subjekt_type='person' AND f.faktatype='begravelse';
SELECT pg_temp.ft_fakta('person',-990201,'titel','Aliasgreve','afklaret'),
       pg_temp.ft_fakta('family',-990601,'vielse','Kirkevielse','afklaret','1720'),
       pg_temp.ft_fakta('family',-990602,'vielse','Levendevielsesord','afklaret'),
       pg_temp.ft_fakta('family',-990603,'vielse','Levendevielsesord','afklaret'),
       pg_temp.ft_fakta('family',-990604,'vielse','Tvillingevielsesord','afklaret'),
       pg_temp.ft_fakta('person',-990061,'titel','Fremmedfaktaord','afklaret'),
       pg_temp.ft_forhold(-990061,'estate',-990401,'ejer','Fremmedforholdord'),
       pg_temp.ft_fakta('person',-990208,'titel','Udenforord','afklaret') \g /dev/null

SELECT pg_temp.ft_fakta('family',-990606,'vielse','Enpartsord','afklaret'),
       pg_temp.ft_fakta('family',-990611,'vielse','Lovligvielse','afklaret','1736'),
       pg_temp.ft_fakta('family',-990613,'vielse','Privatvielsesord','afklaret') \g /dev/null

-- Privat (død, men skjult af redaktionen): behandles som ikke død.
SELECT pg_temp.ft_fakta('person',id,'titel','Privatfaktaord','afklaret'),
       pg_temp.ft_forhold(id,'estate',-990401,'ejer','Privatforholdord')
  FROM ft_person WHERE noegle='ft-priv' \g /dev/null
UPDATE public.person SET privat=true WHERE id=(SELECT id FROM ft_person WHERE noegle='ft-priv');

-- Levende (egen række) og levende i gruppen: hverken tekst, fakta eller forhold må komme med.
SELECT pg_temp.ft_fakta('person',id,'titel','Levendefaktaord','afklaret'),
       pg_temp.ft_forhold(id,'estate',-990401,'ejer','Levendeforholdord')
  FROM ft_person WHERE noegle='ft-lev' \g /dev/null
UPDATE public.person SET levende=true WHERE id=(SELECT id FROM ft_person WHERE noegle='ft-lev');
SELECT pg_temp.ft_fakta('person',id,'titel','Gruppefaktaord','afklaret'),
       pg_temp.ft_forhold(id,'organisation',-990501,'Gruppeforholdord','1720')
  FROM ft_person WHERE noegle='ft-grp' \g /dev/null

INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,
  decided_by_name,decided_at)
SELECT i.source_persona_id,i.canonical_person_id,i.decision_status,i.version,i.evidence,i.decided_by,i.decided_by_name,i.decided_at
  FROM private.source_persona_identity i
 WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=i.source_persona_id);
COMMIT;
