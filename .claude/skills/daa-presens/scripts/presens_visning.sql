-- KUN LÆSNING (#883 opgave 12b). Det, siden viser nu om dem, listen er koblet til: navn, fakta, forældre og alle ægteskaber, talt med hele samme_som-gruppen.
-- Samme øjebliksbillede giver målet og dets sum, så arket og kernen taler om den samme tilstand. Svaret rummer navne og datoer og skal gemmes privat.
--   psql -X -At -v ON_ERROR_STOP=1 -v import_id=<uuid> -v personer='[1,2]' -v steder='["Prøveby"]' -f presens_visning.sql | python3 presens_kernark.py gem --ud visning.json
\set QUIET on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
WITH bedt AS (SELECT DISTINCT e::bigint AS id FROM jsonb_array_elements_text(:'personer'::jsonb) e),
-- Den kanoniske række: den i gruppen, der ikke selv er en dublet.
grupper AS MATERIALIZED (SELECT b.id AS bedt,g.pid FROM bedt b CROSS JOIN LATERAL public._samme_som_gruppe(b.id) g),
aegteskaber AS MATERIALIZED (SELECT DISTINCT g.bedt,m.family_id,m.person_id AS gennem FROM grupper g JOIN public.family_member m ON m.person_id=g.pid AND m.rolle='partner'),
nabo AS MATERIALIZED (
  SELECT m.person_id AS id FROM aegteskaber a JOIN public.family_member m USING(family_id)
  UNION SELECT g.pid FROM grupper g UNION SELECT id FROM bedt
  UNION SELECT f.person_id FROM grupper g JOIN public.family_member b ON b.person_id=g.pid AND b.rolle='barn' JOIN public.family_member f ON f.family_id=b.family_id AND f.rolle='partner'),
person AS MATERIALIZED (
  SELECT p.id,jsonb_build_object('id',p.id,'navn',coalesce(nullif(p.visning_fuldt_navn,''),p.visning_navn),'titel',p.visning_titel,'foedt',p.visning_foedt,'doed',p.visning_doed) AS kort,p.visning_floruit AS floruit
  FROM nabo n JOIN public.person p ON p.id=n.id),
haendelser AS (
  SELECT f.subjekt_id AS family_id,jsonb_agg(jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'date_min',a.date_min,'date_max',a.date_max,
      'date_qualifier',a.date_qualifier,'sted',s.navn) ORDER BY f.id) AS liste
  FROM public.fact f LEFT JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id LEFT JOIN public.assertion a ON a.id=c.valgt_assertion_id LEFT JOIN public.place s ON s.id=f.sted_id
  WHERE f.subjekt_type='family' AND f.subjekt_id IN (SELECT family_id FROM aegteskaber) GROUP BY f.subjekt_id),
familie AS MATERIALIZED (
  SELECT x.family_id,jsonb_build_object('family_id',x.family_id,
    'partnere',(SELECT jsonb_agg(p.kort||jsonb_build_object('gruppe',ARRAY(SELECT g.pid FROM public._samme_som_gruppe(p.id) g ORDER BY 1),
        -- Tæller en vielse her med i personens årstal (regen_person_floruit)?
        'taeller_med',coalesce(m.konfidens,'') NOT IN ('formodet','omstridt') AND public.family_offentlig(x.family_id)) ORDER BY p.id)
      FROM public.family_member m JOIN person p ON p.id=m.person_id WHERE m.family_id=x.family_id AND m.rolle='partner'),
    'boern',(SELECT coalesce(jsonb_agg(p.kort ORDER BY m.ordinal,p.id),'[]') FROM public.family_member m JOIN person p ON p.id=m.person_id WHERE m.family_id=x.family_id AND m.rolle='barn'),
    'haendelser',coalesce(h.liste,'[]')) AS data
  FROM (SELECT DISTINCT family_id FROM aegteskaber) x LEFT JOIN haendelser h USING(family_id)),
-- Årstallene, siden viser, når hverken fødsel eller død er kendt: samme kilder som regen_person_floruit. Kun personens egen række, som dér.
aar AS (SELECT q.id,jsonb_build_array(min(extract(year FROM least(q.date_min,q.date_max)))::int,max(extract(year FROM greatest(q.date_min,q.date_max)))::int) AS aar
  FROM (SELECT b.id,a.date_min,a.date_max FROM bedt b JOIN public.fact f ON f.subjekt_type='person' AND f.subjekt_id=b.id AND f.faktatype NOT IN ('fødsel','død')
          JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status='afklaret' JOIN public.assertion a ON a.id=c.valgt_assertion_id
        UNION ALL
        SELECT b.id,a.date_min,a.date_max FROM bedt b JOIN public.family_member m ON m.person_id=b.id AND m.rolle='partner' AND coalesce(m.konfidens,'') NOT IN ('formodet','omstridt')
          JOIN public.fact f ON f.subjekt_type='family' AND f.subjekt_id=m.family_id AND public.family_offentlig(m.family_id)
          JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status='afklaret' JOIN public.assertion a ON a.id=c.valgt_assertion_id) q
  WHERE q.date_min IS NOT NULL OR q.date_max IS NOT NULL GROUP BY q.id),
steder AS (SELECT s.navn,ARRAY(SELECT p.id FROM public.place p WHERE lower(btrim(p.navn))=lower(btrim(s.navn)) ORDER BY 1) AS ider
  FROM (SELECT DISTINCT e AS navn FROM jsonb_array_elements_text(:'steder'::jsonb) e) s),
maal AS MATERIALIZED (SELECT jsonb_build_object(
  -- Ægtefællerne er med, også når ingen vielse skrives: listen er genkendt på dem, og summen skal se en rettelse af deres navn.
  'personer',(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]') FROM (SELECT id FROM bedt UNION SELECT m.person_id FROM aegteskaber a JOIN public.family_member m USING(family_id) WHERE m.rolle='partner') x),
  'familier',(SELECT coalesce(jsonb_agg(family_id ORDER BY family_id),'[]') FROM familie),'godser','[]'::jsonb,'organisationer','[]'::jsonb,
  'steder',(SELECT coalesce(jsonb_agg(DISTINCT s.ider[1] ORDER BY s.ider[1]),'[]') FROM steder s WHERE cardinality(s.ider)=1),
  'fortolkninger',(SELECT coalesce(jsonb_agg(f.interpretation_key ORDER BY f.interpretation_key::text COLLATE "C"),'[]') FROM private.creation_import i
    CROSS JOIN LATERAL private.tillaeg_forslag(i.source_id,ARRAY(SELECT b.id FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id=c.batch_id
      WHERE c.import_id=i.id AND c.import_finaliseret AND b.status='finalized' AND b.expected_counts ? 'interpretation_proposals')) f
    WHERE i.id=:'import_id'::uuid AND private.import_tillaeg_config(i.id)->'praedikater' ? f.predicate)) AS m)
SELECT jsonb_build_object('schema_version','daa-presens-visning/2','import_id',:'import_id'::uuid,'maal',maal.m,
  'tilstand',CASE WHEN maal.m->'personer'<>'[]' THEN private.tillaeg_tilstand(maal.m,:'import_id'::uuid) END,
  'faktatyper',(SELECT jsonb_object_agg(r.predicate,r.expected_fact_type) FROM private.interpretation_promotion_rule_current r WHERE r.status='active' AND r.target_type='assertion' AND r.expected_fact_type IS NOT NULL),
  'flere_fakta',(SELECT jsonb_agg(x.faktatype ORDER BY x.faktatype) FROM private.tillaeg_fakta_flere() x),
  'steder',(SELECT coalesce(jsonb_object_agg(s.navn,s.ider),'{}') FROM steder s),
  'familier',(SELECT coalesce(jsonb_agg(f.data ORDER BY f.family_id),'[]') FROM familie f),
  'personer',(SELECT coalesce(jsonb_agg(p.kort||jsonb_build_object('levende',x.levende,'kladde',x.staged,'gaest_ser',public.person_offentlig(x.id),'floruit',p.floruit,
      -- Linjens slægtsnavn, som siden sætter efter et nyt navn (regen_person_visning): kun når linjerne er enige om netop ét.
      'slaegtsnavn',(SELECT CASE WHEN count(DISTINCT sn.v)=1 THEN min(sn.v) END FROM (
          SELECT l.id FROM public.person_external_id e JOIN public.lineage l ON l.source_id=e.source_id AND l.kode=e.linje WHERE e.person_id=x.id
          UNION SELECT plm.lineage_id FROM public.person_lineage_membership plm WHERE plm.person_id=x.id AND plm.role='member') li
        CROSS JOIN LATERAL (SELECT public.lineage_effective_slaegtsnavn(li.id) AS v) sn),
      'floruit_aar',(SELECT q.aar FROM aar q WHERE q.id=x.id),
      -- Embeder står som forbindelser til en institution, ikke som stilling; en ny stilling kan være det samme.
      'embeder',(SELECT coalesce(jsonb_agg(jsonb_build_object('rolle',r.rolle,'organisation',o.navn,'periode',r.periode_raw) ORDER BY r.id),'[]') FROM grupper g
        JOIN public.relation r ON r.subjekt_type='person' AND r.subjekt_id=g.pid AND r.objekt_type='organisation' JOIN public.organisation o ON o.id=r.objekt_id WHERE g.bedt=x.id),
      'dublet_af',(SELECT min(r.objekt_id) FROM public.relation r WHERE r.subjekt_type='person' AND r.subjekt_id=x.id AND r.objekt_type='person' AND r.rolle='samme_som'),
      'gruppe',ARRAY(SELECT g.pid FROM grupper g WHERE g.bedt=x.id ORDER BY 1),
      'aegteskaber',ARRAY(SELECT DISTINCT a.family_id FROM aegteskaber a WHERE a.bedt=x.id ORDER BY 1),
      'foraeldre',(SELECT coalesce(jsonb_agg(DISTINCT q.kort),'[]') FROM grupper g JOIN public.family_member b ON b.person_id=g.pid AND b.rolle='barn'
        JOIN public.family_member f ON f.family_id=b.family_id AND f.rolle='partner' JOIN person q ON q.id=f.person_id WHERE g.bedt=x.id),
      'fakta',(SELECT coalesce(jsonb_agg(jsonb_build_object('fact_id',f.id,'person_id',f.subjekt_id,'faktatype',f.faktatype,'tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'date_min',a.date_min,
          'date_max',a.date_max,'date_qualifier',a.date_qualifier,'afklaret',coalesce(c.status='afklaret' AND a.id IS NOT NULL,false)) ORDER BY f.id),'[]')
        FROM grupper g JOIN public.fact f ON f.subjekt_type='person' AND f.subjekt_id=g.pid AND f.faktatype IN ('navn','titel','erhverv','fødsel','død','fødenavn','adelsnavn')
        LEFT JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id LEFT JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE g.bedt=x.id)) ORDER BY x.id),'[]')
    FROM bedt b JOIN public.person x ON x.id=b.id JOIN person p ON p.id=x.id))::text AS svar
FROM maal;
COMMIT;
