-- Opdigtet hjælper til import-l1b-rester (a): ét tillæg til kørslens godkendelse (som kæden: manifestklasse slettes med kørselsnummeret).
-- Kræver rygrad-fixturen (rygrad_autoriser, rygrad_sha) og et scenarie fra pf_scenarie (s->payload og s->pakke). p_rows er tillæggets dispositioner.
-- Giver kvitteringen og det, et replay skal bruge (manifest, preview, element, payload, metadata, counts).
CREATE FUNCTION pg_temp.tx_tillaeg(p_s jsonb,p_tryk text,p_koersel integer,p_rows jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_imp uuid:=(p_s->>'import')::uuid; v_el text:='import-godkendelse:tillaeg-'||left(pg_temp.rygrad_sha(p_tryk),8);
  v_m text:=pg_temp.rygrad_sha('tx-m:'||p_tryk); v_p text:=pg_temp.rygrad_sha('tx-p:'||p_tryk); v_auth uuid; v_batch uuid; v_res jsonb;
  v_payload jsonb:=jsonb_build_object('tillaeg_til',p_s#>>'{payload,afgoerelse_sha256}','s3_pakke_sha256',p_s->>'pakke',
    'afgoerelse_sha256',pg_temp.rygrad_sha('tx-afg:'||p_tryk),'dispositioner',p_rows);
  v_counts jsonb:='{"person_creates":0,"source_evidence":0,"import_godkendelse":1}';
  v_meta jsonb:=jsonb_build_object('operationsklasse','slettes','koersel',p_koersel);
BEGIN
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,v_counts,jsonb_build_object(v_el,v_payload),v_imp,v_meta);
  v_batch:=public.red_begin_import_batch(v_imp,v_auth,v_m,v_p);
  PERFORM set_config('app.creation_import_element','import_godkendelse:'||pg_temp.rygrad_sha(p_tryk),true);
  v_res:=public.red_apply_reimport_import_godkendelse(v_batch,v_el,v_payload);
  PERFORM public.red_finalize_import_batch(v_batch);
  RETURN v_res||jsonb_build_object('manifest',v_m,'preview',v_p,'element',v_el,'payload',v_payload,'metadata',v_meta,'counts',v_counts);
END $$;
-- Rækken »ny person« for en ægtefælle-persona (nøgle = persona_key).
CREATE FUNCTION pg_temp.tx_ny(p_noegle text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array(jsonb_build_object('art','identitet','noegle',p_noegle,'vaerdi','{"grundlag":"ny_person"}'::jsonb))
$$;
