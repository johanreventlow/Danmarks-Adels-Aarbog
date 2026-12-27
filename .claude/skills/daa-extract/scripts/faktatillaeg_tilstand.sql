-- 7b L2/L3, PR 1b: kontrolsummen for det, et godkendt ark rører. Læser kun; køres af faktatillaeg_binding.py på en lokal kopi.
-- Variabler: maal (p_maal som JSON) og uden_import (tom, eller nøglen på en udgivet import, hvis egne rækker holdes ude af summen). Går gennem den offentlige funktion, som også afviser et id, der ikke findes. Den kræver en redaktør;
-- på kopien bruges kopiens egen.
\set ON_ERROR_STOP on
BEGIN READ ONLY;
SELECT coalesce((SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), '') AS redaktoer \gset
SELECT set_config('request.jwt.claim.sub', :'redaktoer', true) \g /dev/null
SELECT coalesce((SELECT i.id::text FROM private.creation_import i WHERE i.import_key = :'uden_import' AND i.status = 'publiceret'), '') AS uden_id \gset
SELECT :'uden_import' <> '' AND :'uden_id' = '' AS mangler \gset
\if :mangler
  DO $$ BEGIN RAISE EXCEPTION 'FAKTATILLAEG_IMPORT_IKKE_UDGIVET'; END $$;
\endif
SELECT jsonb_build_object('tilstand', public.red_tillaeg_status(nullif(:'uden_id', '')::uuid, :'maal'::jsonb) -> 'tilstand')::text;
ROLLBACK;
