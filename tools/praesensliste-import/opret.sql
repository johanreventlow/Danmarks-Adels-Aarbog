-- Importens profiler og importen selv (red_create_import), i én transaktion (#883). Genkørsel giver samme import-id. Køres af liste.py:
-- med noegle, kilde, aktoer, profiler (profiler.json's liste) og skriv=0|1. skriv=0 ruller tilbage.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL idle_in_transaction_session_timeout='60s';
SELECT set_config('request.jwt.claim.sub',:'aktoer',true),set_config('liste.p',:'profiler',true),set_config('liste.kilde',:'kilde',true) \g /dev/null
INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
SELECT :'kilde'::bigint,x->>'profile_id',x->>'profile_version',x->>'profile_sha256',x->'writer_config' FROM jsonb_array_elements(:'profiler'::jsonb) x
ON CONFLICT (source_id,profile_id) DO NOTHING;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(current_setting('liste.p')::jsonb) x WHERE NOT EXISTS (SELECT 1 FROM private.reimport_writer_profile w
      WHERE w.source_id=current_setting('liste.kilde')::bigint AND w.profile_id=x->>'profile_id' AND w.profile_version=x->>'profile_version'
        AND w.profile_sha256=x->>'profile_sha256' AND w.writer_config=x->'writer_config')) THEN
    RAISE EXCEPTION 'LISTE_PROFIL_DRIFT';
  END IF;
END $$;
SELECT jsonb_build_object('import_id',public.red_create_import(:'noegle',:'kilde'::bigint,
  (SELECT jsonb_agg(jsonb_build_object('profile_id',x->>'profile_id','profile_sha256',x->>'profile_sha256')) FROM jsonb_array_elements(:'profiler'::jsonb) x)))::text;
\if :skriv
COMMIT;
\else
ROLLBACK;
\endif
