-- #622 trin 3: 40 opdigtede bogplaceringer med gældende medlemskaber oven på fixtures/adgangsregel-622-data.sql. Committes.
\set ON_ERROR_STOP on
SET client_min_messages=warning;
SET search_path=public,private,extensions,pg_catalog;
-- Fixturen skriver identitetsrækken uden den hændelse, den rigtige writer laver.
ALTER TABLE private.source_persona_identity DISABLE TRIGGER USER;
-- Mærket skal stadig sættes, men triggeren findes ikke på en base fra før trin 3.
DO $t$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='private.source_persona_identity'::regclass AND tgname='koordinat_maerk') THEN
    ALTER TABLE private.source_persona_identity ENABLE TRIGGER koordinat_maerk;
  END IF;
END $t$;
BEGIN;
\ir relation-5b.sql
\ir placement-150.sql
DO $data$
DECLARE f jsonb:=pg_temp.f150_source(-6220); p jsonb; v_obs uuid; v_rp uuid; v jsonb; i int;
BEGIN
  PERFORM private.write_header_evidence(-6220,(f->>'rend')::uuid,pg_temp.f150_run(),jsonb_build_array(pg_temp.f150_h('header_linje',500,'I DEN TESTSKE LINJE')));
  v_obs:=private.header_observation_uuid((f->>'rend')::uuid,'header-2018-20-v1',500);
  FOR i IN 1..40 LOOP
    p:=pg_temp.f150_post(f,'I-'||i,i,i,1+i%5);
    v_rp:=private.write_record_placement((p->>'record')::uuid,(f->>'entry')::bigint,
      jsonb_build_object('printed_number',i::text,'generation_local',1+i%5,'generation_global',3+i%5),v_obs,
      jsonb_build_object('rule_version','header-2018-20-v1','header_ids',jsonb_build_object('linje',v_obs)));
    PERFORM private.write_persona_placement((p->>'principal')::uuid,v_rp,(p->>'helpost')::uuid,'{"rule":"test"}');
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub',f->>'actor',true);
  v:=public.red_preview_placement_memberships(-6220);
  PERFORM public.red_promote_placement_memberships(-6220,v->>'preview_sha256');
END $data$;
COMMIT;
ALTER TABLE private.source_persona_identity ENABLE TRIGGER USER;
