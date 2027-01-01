-- De rækker, loadModel (web/src/data/model.ts) henter side for side, med samme SELECT, filter og orden, læst med kalderens egne rettigheder.
-- Facit for test-person-kreds-622.sh og test-udsnit-622.sh. Kun en engangsbase.
CREATE SCHEMA pk; GRANT USAGE ON SCHEMA pk TO anon,authenticated;
CREATE FUNCTION pk.evidens(p_type text,p_fakta text,p_status boolean,p_dato boolean) RETURNS jsonb LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT id,subjekt_id FROM public.fact WHERE subjekt_type=p_type AND faktatype=p_fakta),
  c AS (SELECT id,target_id,valgt_assertion_id,status FROM public.conclusion WHERE target_type='fact' AND status='afklaret' AND target_id IN (SELECT id FROM f)),
  a AS (SELECT id,date_min,date_max,vaerdi_tekst FROM public.assertion WHERE id IN (SELECT valgt_assertion_id FROM c))
  SELECT jsonb_build_object('fakta',(SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY id),'[]') FROM f),
    'konklusioner',(SELECT coalesce(jsonb_agg(to_jsonb(c)-'id'-CASE WHEN p_status THEN '' ELSE 'status' END ORDER BY id),'[]') FROM c),
    'paastande',(SELECT coalesce(jsonb_agg(CASE WHEN p_dato THEN to_jsonb(a)-'vaerdi_tekst' ELSE to_jsonb(a)-'date_min'-'date_max' END ORDER BY id),'[]') FROM a)) $$;
CREATE FUNCTION pk.fuld() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT jsonb_build_object(
 'personer',(SELECT jsonb_agg(to_jsonb(x)) FROM (SELECT id,visning_navn,visning_fuldt_navn,visning_foedt,visning_doed,visning_floruit,visning_titel,koen,privat,levende FROM public.person ORDER BY id) x),
 'familiemedlemmer',(SELECT jsonb_agg(to_jsonb(x)) FROM (SELECT family_id,person_id,rolle,ordinal,konfidens FROM public.family_member ORDER BY family_id,person_id,rolle) x),
 'ugifte_familier',(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]') FROM public.family WHERE type='ugift union'),
 'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',subjekt_id,'canonical',objekt_id) ORDER BY id),'[]') FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person'
    AND objekt_type='person' AND id IN (SELECT target_id FROM public.conclusion WHERE target_type='relation' AND status='afklaret')),
 'koordinater',(SELECT jsonb_agg(to_jsonb(x)) FROM (SELECT * FROM public.public_person_source_coordinates()) x),
 'postmarkeringer',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'id'),'[]') FROM (SELECT id,subjekt_id,objekt_id,rolle FROM public.relation WHERE subjekt_type='person' AND objekt_type='person'
    AND rolle IN ('henviser_til','fejlpost_af') ORDER BY id) x),
 'skilsmisser',pk.evidens('family','skilsmisse',true,true),'foedenavne',pk.evidens('person','fødenavn',false,false),'adelsnavne',pk.evidens('lineage','adelsnavn',false,false),
 'foraeldre_ukendt',pk.evidens('person','forældre_ukendt',false,false)||jsonb_build_object('henvisninger',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'id'),'[]') FROM (
    SELECT t.id,t.assertion_id,t.citat_tekst,t.source_id,t.side_trykt,(SELECT to_jsonb(s) FROM (SELECT udgave,titel FROM public.source WHERE id=t.source_id) s) AS source
      FROM public.citation t WHERE t.assertion_id IN (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type='fact' AND status='afklaret'
       AND target_id IN (SELECT id FROM public.fact WHERE subjekt_type='person' AND faktatype='forældre_ukendt')) ORDER BY t.id) x)),
 'linjer',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id FROM public.lineage ORDER BY id) x),
 'skemaer',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,slaegt_id,source_id,kind FROM public.lineage_scheme ORDER BY id) x),
 'skemaindgange',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,scheme_id,code,label FROM public.lineage_scheme_entry ORDER BY id) x),
 'skemalinjer',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT entry_id,lineage_id,relation_kind FROM public.lineage_scheme_entry_lineage ORDER BY entry_id,lineage_id,relation_kind) x),
 'kilder',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,slags,titel,udgave,aar,ekstern FROM public.source ORDER BY id) x)) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pk TO anon,authenticated;
