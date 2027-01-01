-- Kun læsning. Først med nye=[], derefter med listen fra presens_kernark.py soeg.
-- Parametre import_id, maal (visning.json), nye (kort uden summer). Svaret er privat.
\set QUIET on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
WITH input AS (
  SELECT :'import_id'::uuid AS imp, :'maal'::jsonb AS maal, :'nye'::jsonb AS nye
), personer AS MATERIALIZED (
  SELECT p.id, jsonb_build_object(
    'koen',p.koen, 'slaegt_id',s.id, 'lineage_id',l0.id, 'flere',s.antal>1,
    'dublet',EXISTS (SELECT 1 FROM public._samme_som_gruppe(p.id) g
      JOIN public.person_slaegt_membership m ON m.person_id=g.pid
      WHERE g.pid<>p.id AND m.membership_kind='agnatic')
    ) AS data
  FROM input i CROSS JOIN LATERAL jsonb_array_elements_text(i.maal->'personer') k
  JOIN public.person p ON p.id=k::bigint
  CROSS JOIN LATERAL (
    SELECT count(*) AS antal, CASE WHEN count(*)=1 THEN min(m.slaegt_id) END AS id
    FROM public.person_slaegt_membership m WHERE m.person_id=p.id AND m.membership_kind='agnatic'
  ) s
  LEFT JOIN LATERAL (
    SELECT min(m.lineage_id) AS id
    FROM public.person_lineage_membership m JOIN public.lineage l ON l.id=m.lineage_id
    WHERE m.person_id=p.id HAVING count(*)=1 AND bool_and(m.role IN ('member','founder') AND l.slaegt_id=s.id)
  ) l0 ON true
), familier AS MATERIALIZED (
  SELECT f.id, jsonb_build_object(
    'type',f.type,'offentlig',public.family_offentlig(f.id),
    'ordinaler',ARRAY(SELECT m.ordinal FROM public.family_member m WHERE m.family_id=f.id AND m.rolle='partner' ORDER BY m.person_id),
    'boern',ARRAY(SELECT m.person_id FROM public.family_member m WHERE m.family_id=f.id AND m.rolle<>'partner' ORDER BY m.person_id),
    'kilder',ARRAY(SELECT DISTINCT x.source_id FROM private.interpretation_current x
      WHERE x.predicate='relation.child' AND x.status='accepted' AND x.decision_evidence->>'method'='relation-child-v1'
        AND x.decision_evidence->>'family_id'=f.id::text ORDER BY 1)
    ) AS data
  FROM input i CROSS JOIN LATERAL jsonb_array_elements_text(i.maal->'familier') k
  JOIN public.family f ON f.id=k::bigint
), fund AS (
  SELECT t.*,coalesce(nullif(p.visning_fuldt_navn,''),p.visning_navn) AS navn,p.visning_foedt AS foedt
  FROM input i CROSS JOIN LATERAL private.tillaeg_ligner(i.imp,i.nye) t
  LEFT JOIN public.person p ON p.id=t.person_id
), maal AS (
  SELECT i.maal || jsonb_build_object('personer',ARRAY(
    SELECT id FROM personer UNION SELECT m.person_id FROM public.family_member m
      JOIN familier f ON f.id=m.family_id WHERE m.rolle<>'partner' ORDER BY 1
  )) AS ud
  FROM input i
)
SELECT jsonb_build_object('import_id',i.imp,'nye',i.nye,
  'personer',(SELECT coalesce(jsonb_object_agg(id,data),'{}') FROM personer),
  'familier',(SELECT coalesce(jsonb_object_agg(id,data),'{}') FROM familier),
  'traef',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.persona_key,t.person_id,t.ny_persona_key,t.grund),'[]') FROM fund t),
  'summer',(SELECT coalesce(jsonb_object_agg(s.persona_key,s.kandidater_sha256),'{}') FROM private.tillaeg_kandidat_summer(i.imp,i.nye) s),
  'maal',m.ud,'tilstand',private.tillaeg_tilstand(m.ud,i.imp),
  'foer',private.tillaeg_tilstand(i.maal,i.imp))::text
FROM input i CROSS JOIN maal m;
COMMIT;
