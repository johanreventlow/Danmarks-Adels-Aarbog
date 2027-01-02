-- KUN LÆSNING (#883 opgave 11a). Det, build_import_manifest.py --tillaeg skal bruge fra basen: importen, forslagene i den og hvad en gæst kan se af arkets
-- mål. Svaret rummer bogens ord (forslagenes værdier) og skal gemmes privat.
--   psql -X -At -v ON_ERROR_STOP=1 -v import_id=<uuid> -v maal=<arkets mål som JSON> -f tillaeg_forslag.sql > forslag.json
WITH i AS (SELECT x.*,private.import_tillaeg_config(x.id) AS config FROM private.creation_import x WHERE x.id=:'import_id'::uuid),
maal AS (SELECT :'maal'::jsonb AS m),
-- Samme batchsæt som godkendelsestrinnet: egne forslag, når tillægget har ny bogtekst; ellers grundlagets.
batches AS (SELECT CASE WHEN i.config->>'bogtekst'='ny' THEN ARRAY(SELECT b.id FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
      WHERE c.import_id=i.id AND c.import_finaliseret AND b.source_id=i.source_id AND b.status='finalized' AND b.expected_counts ? 'interpretation_proposals')
    ELSE (SELECT g.s3_batch_ids FROM private.creation_import x JOIN private.creation_import_godkendelse g ON g.import_id=x.id AND g.koersel=x.koersel
      WHERE x.import_key=i.config->>'grundlag' AND x.source_id=i.source_id) END AS ider FROM i),
forslag AS MATERIALIZED (SELECT f.id,f.interpretation_key,f.predicate FROM i,batches,LATERAL private.tillaeg_forslag(i.source_id,batches.ider) f WHERE i.config->'praedikater' ? f.predicate),
personer AS (SELECT e::bigint AS id FROM maal,jsonb_array_elements_text(m->'personer') e),
familier AS (SELECT e::bigint AS id FROM maal,jsonb_array_elements_text(m->'familier') e),
-- Grundlagets egne vielsesbindinger på arkets familier med de to parter, som bindingen selv nævner dem: beviset »familiebinding« skal pege på den anden part.
-- Gælder en binding ikke længere, har den ingen parter, og så afvises kun de vielser, der bruger den som bevis.
bindinger AS (SELECT p.id,p.target_id,(SELECT coalesce(jsonb_agg(jsonb_build_object('persona_id',s.id,'persona_key',s.persona_key,'person_id',x->'canonical_person_id') ORDER BY s.persona_key COLLATE "C"),'[]')
    FROM jsonb_array_elements(private.relation_binding_state(q.id)->'parties') x JOIN private.source_persona s ON s.id=(x->>'source_persona_id')::uuid) AS parter
  FROM i JOIN private.creation_import g ON g.import_key=i.config->>'grundlag' AND g.source_id=i.source_id
    JOIN private.creation_import_write w ON w.import_id=g.id AND w.tabel='private.interpretation_promotion' AND w.op='INSERT'
    JOIN private.interpretation_promotion p ON p.id=(w.pk->>'id')::uuid AND p.target_type='family' AND p.target_id IN (SELECT id FROM familier)
    JOIN private.interpretation q ON q.id=p.interpretation_id AND q.predicate='relation.marriage')
SELECT (jsonb_build_object('schema_version','tillaeg-forslag-v1',
  'import',jsonb_build_object('id',i.id,'import_key',i.import_key,'status',i.status,'koersel',i.koersel,'source_id',i.source_id,'profiler',i.profiles,
    -- Arket, importen er godkendt med: en fortrydelse skal bygges af det samme. Null, når intet er godkendt endnu.
    'ark_sha256',(SELECT g.ark_sha256 FROM private.creation_import_godkendelse g WHERE g.import_id=i.id AND g.koersel=i.koersel),
    'praedikater',(SELECT jsonb_agg(p ORDER BY p COLLATE "C") FROM jsonb_array_elements_text(i.config->'praedikater') p),
    'overgange',(SELECT count(*) FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id JOIN private.reimport_authorization a ON a.id=b.authorization_id
      WHERE c.import_id=i.id AND a.expected_counts ?| ARRAY['import_activate','import_hide','import_reverse'])),
  'regler',(SELECT coalesce(jsonb_object_agg(r.predicate,jsonb_build_object('regel',r.rule_key,'dato',r.value_kind='date_raw','faktatype',r.expected_fact_type,
      -- Kun af disse slags må en person få flere fakta.
      'flere',EXISTS (SELECT 1 FROM private.tillaeg_fakta_flere() x WHERE x.faktatype=r.expected_fact_type))
      -- Bogens ord og læste grænser (7b L2). Mærket står kun på de regler, så resten af svaret er uændret.
      ||CASE WHEN r.value_kind='tekst_dato' THEN '{"tekst_dato":true}'::jsonb ELSE '{}'::jsonb END),'{}') FROM private.interpretation_promotion_rule_current r
    WHERE r.status='active' AND r.rule_mode='text_assertion' AND r.target_type='assertion'),
  'grunde',(SELECT jsonb_agg(g.grund ORDER BY g.grund COLLATE "C") FROM private.tillaeg_grunde() g),
  -- Alle kildens personaer og den person, hver af dem er koblet til; null, når ingen er godkendt. En koblet persona skal ikke kobles igen.
  'personaer',(SELECT coalesce(jsonb_agg(jsonb_build_object('persona_key',s.persona_key,'persona_id',s.id,'person_id',n.canonical_person_id) ORDER BY s.persona_key COLLATE "C"),'[]')
    FROM private.source_persona s LEFT JOIN private.source_persona_identity n ON n.source_persona_id=s.id AND n.decision_status='accepted' WHERE s.source_id=i.source_id),
  'forslag',(SELECT coalesce(jsonb_agg(jsonb_build_object('noegle',v.interpretation_key,'version',v.version,'praedikat',v.predicate,'value',v.value,
      'value_sha256',private.reimport_canonical_json_sha256(v.value),'persona_key',s.persona_key,'persona_id',s.id,
      'person_id',(SELECT n.canonical_person_id FROM private.source_persona_identity n WHERE n.source_persona_id=s.id AND n.decision_status='accepted'),
      -- Som faktum- og vielsestrinnet: hvor mange poster personens hovedomtaler står i.
      'hovedposter',(SELECT count(DISTINCT r.id) FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
        JOIN private.source_observation o ON o.id=m.observation_id JOIN private.source_record_anchor_current a ON a.occurrence_id=o.occurrence_id AND a.decision_status='accepted'
        JOIN private.source_record r ON r.id=a.source_record_id AND r.source_id=i.source_id WHERE pm.persona_id=s.id AND pm.mention_role='primary'))
      ORDER BY v.interpretation_key),'[]') FROM forslag f JOIN private.interpretation v ON v.id=f.id JOIN private.source_persona s ON s.id=v.source_persona_id),
  'bindinger',(SELECT coalesce(jsonb_agg(jsonb_build_object('promotion_id',id,'family_id',target_id,'parter',parter) ORDER BY id),'[]') FROM bindinger),
  'synlige',jsonb_build_object('personer',ARRAY(SELECT id FROM personer WHERE public.person_offentlig(id) ORDER BY 1),
    'par',ARRAY(SELECT id FROM familier WHERE private.family_par_offentligt(id) ORDER BY 1),
    'familier',ARRAY(SELECT id FROM familier WHERE public.entitet_offentlig('family',id) ORDER BY 1),
    -- Familier, som tællingens kald af public_person_kreds når: en part, eller et barn i målet, må ses. Tællingen tager altid en nævnt families parter med.
    'kredse',ARRAY(SELECT id FROM familier f WHERE EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND public.person_offentlig(m.person_id)
      AND (m.rolle='partner' OR (m.rolle='barn' AND m.person_id IN (SELECT id FROM personer)))) ORDER BY 1)))
  -- Godser og embeder (7b L3): kun når importen har et prædikat med en regel for forhold, så alle andre importers svar er uændret.
  ||(SELECT CASE WHEN count(*)>0 THEN jsonb_build_object('forholdsregler',jsonb_object_agg(r.predicate,
      jsonb_build_object('regel',r.rule_key,'art',CASE r.value_kind WHEN 'forhold_gods' THEN 'gods' ELSE 'organisation' END))) ELSE '{}' END
    FROM private.interpretation_promotion_rule_current r
    WHERE r.status='active' AND r.rule_mode='structural_relation' AND r.target_type='assertion' AND i.config->'praedikater' ? r.predicate))::text AS svar
FROM i
