-- KUN LÆSNING (#883 opgave 12b). Hvem i basen dem med egen post i listen er: stamtavlens post → postens hovedperson → den person, han eller hun er
-- koblet til, og personens ægtefæller, så listens ægtefæller kan genkendes. Er en post hverken fundet eller entydig, står den i `ikke_fundet`.
-- Svaret rummer navne og datoer og skal gemmes privat.
--   psql -X -At -v ON_ERROR_STOP=1 -v stamtavle=<source_id> -v noder="$(cat noder.json)" -f presens_kendte.sql | python3 presens_kernark.py gem --ud kendte.json
-- Med -v kilder='{"daa:tidlig":42}' er hver node bundet til sin egen kilde.
-- Medtag også stamtavlens udgave i kortet. En ukendt udgave må aldrig falde
-- tilbage på en post med samme nummer fra en anden bog.
\if :{?kilder}
WITH liste AS (
  SELECT key AS noegle,post,(:'kilder'::jsonb->>split_part(post,'#',1))::bigint AS kilde
  FROM jsonb_each(:'noder'::jsonb)
  CROSS JOIN LATERAL jsonb_array_elements_text(CASE WHEN jsonb_typeof(value)='array' THEN value ELSE jsonb_build_array(value) END) post
),
\else
WITH liste AS (SELECT key AS noegle,substring(value from '#(.*)$') AS post,:'stamtavle'::bigint AS kilde FROM jsonb_each_text(:'noder'::jsonb)),
\endif
fundet AS (
  SELECT l.noegle,array_agg(DISTINCT coalesce(d.kanon,i.canonical_person_id)) AS personer FROM liste l
    JOIN private.source_record r ON r.source_id=l.kilde AND (r.record_key=l.post OR r.record_key=substring(l.post from '#(.*)$'))
    JOIN private.source_record_anchor_current a ON a.source_record_id=r.id AND a.decision_status='accepted'
    JOIN private.source_observation o ON o.occurrence_id=a.occurrence_id
    JOIN private.source_mention m ON m.observation_id=o.id
    JOIN private.source_persona_mention pm ON pm.mention_id=m.id AND pm.mention_role='primary'
    JOIN private.source_persona sp ON sp.id=pm.persona_id AND sp.source_id=r.source_id
    JOIN private.source_persona_identity i ON i.source_persona_id=pm.persona_id AND i.decision_status='accepted'
    -- Er stamtavlens person selv en dublet, gælder den person, dubletten peger på.
    LEFT JOIN LATERAL (SELECT min(s.objekt_id) AS kanon FROM public.relation s WHERE s.rolle='samme_som' AND s.subjekt_type='person' AND s.objekt_type='person' AND s.subjekt_id=i.canonical_person_id) d ON true
   WHERE i.canonical_person_id IS NOT NULL GROUP BY l.noegle),
kendt AS (SELECT noegle,personer[1] AS person_id FROM fundet WHERE cardinality(personer)=1),
aegtefaelle AS (
  SELECT DISTINCT k.noegle,coalesce(d.kanon,n.person_id) AS id FROM kendt k CROSS JOIN LATERAL public._samme_som_gruppe(k.person_id) g
    JOIN public.family_member m ON m.person_id=g.pid AND m.rolle='partner'
    JOIN public.family_member n ON n.family_id=m.family_id AND n.rolle='partner' AND n.person_id<>m.person_id
    LEFT JOIN LATERAL (SELECT min(s.objekt_id) AS kanon FROM public.relation s WHERE s.rolle='samme_som' AND s.subjekt_type='person' AND s.objekt_type='person' AND s.subjekt_id=n.person_id) d ON true),
foedt AS (SELECT DISTINCT ON (f.subjekt_id) f.subjekt_id AS id,a.date_min,a.date_max,a.date_qualifier FROM public.fact f JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
    JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE f.subjekt_type='person' AND f.faktatype='fødsel' AND f.subjekt_id IN (SELECT id FROM aegtefaelle) ORDER BY f.subjekt_id,f.id),
-- Alle de navne, vi har om hende, også på en dublet: gift og ugift navn tæller begge.
navne AS (SELECT DISTINCT e.id,CASE f.faktatype WHEN 'navn' THEN 'navn' ELSE 'fødenavn' END AS slags,a.vaerdi_tekst AS tekst FROM (SELECT DISTINCT id FROM aegtefaelle) e
    CROSS JOIN LATERAL public._samme_som_gruppe(e.id) g JOIN public.fact f ON f.subjekt_type='person' AND f.subjekt_id=g.pid AND f.faktatype IN ('navn','fødenavn','adelsnavn')
    JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status='afklaret' JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE a.vaerdi_tekst IS NOT NULL)
SELECT jsonb_build_object('kendte',(SELECT coalesce(jsonb_object_agg(k.noegle,jsonb_build_object('person_id',k.person_id,'aegtefaeller',
    (SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',p.id,'navn',coalesce(nullif(p.visning_fuldt_navn,''),p.visning_navn),'date_min',f.date_min,'date_max',f.date_max,'date_qualifier',f.date_qualifier,
        'navne',ARRAY(SELECT x.tekst FROM navne x WHERE x.id=p.id AND x.slags='navn' ORDER BY 1),'foedenavne',ARRAY(SELECT x.tekst FROM navne x WHERE x.id=p.id AND x.slags<>'navn' ORDER BY 1)) ORDER BY p.id),'[]')
      FROM aegtefaelle e JOIN public.person p ON p.id=e.id LEFT JOIN foedt f ON f.id=e.id WHERE e.noegle=k.noegle))),'{}') FROM kendt k),
  'ikke_fundet',(SELECT coalesce(jsonb_agg(DISTINCT l.noegle ORDER BY l.noegle),'[]') FROM liste l WHERE NOT EXISTS (SELECT 1 FROM kendt k WHERE k.noegle=l.noegle)))::text AS svar;
