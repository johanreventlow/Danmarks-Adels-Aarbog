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
-- Summen udelader de rækker, importen har indsat (private.tillaeg_tilstand), så en rettelse af dem ses kun her. To prøver på netop de rækker:
-- en hændelse i ændringsloggen fra et andet ændringssæt end importens egne, og indholdet mod importens seneste efterbillede. Intet tidspunkt
-- sammenlignes: rækkerne fandtes ikke før importen.
WITH egne AS MATERIALIZED (
  SELECT w.tabel, w.pk, (array_agg(w.after_sha256 ORDER BY w.id DESC))[1] AS sha
    FROM private.creation_import_write w
   WHERE w.import_id = nullif(:'uden_id', '')::uuid
     AND w.tabel IN ('person','fact','assertion','citation','conclusion','relation','family','family_member','estate','organisation','place')
   GROUP BY w.tabel, w.pk
  HAVING coalesce(max(w.id) FILTER (WHERE w.op = 'INSERT') > coalesce(max(w.id) FILTER (WHERE w.op = 'DELETE'), 0), false))
SELECT EXISTS (SELECT 1 FROM egne e WHERE private.creation_import_after_sha(e.tabel, e.pk) IS DISTINCT FROM e.sha)
    OR EXISTS (SELECT 1 FROM public.change_event c JOIN egne e ON e.tabel = c.tabel AND e.pk = private.creation_import_pk(c.tabel, coalesce(c.efter, c.foer))
                WHERE c.tabel IN (SELECT tabel FROM egne)
                  AND NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = nullif(:'uden_id', '')::uuid
                                     AND w.tabel = 'change_set' AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', c.change_set_id))) AS roert \gset
\if :roert
  DO $$ BEGIN RAISE EXCEPTION 'FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN'; END $$;
\endif
SELECT jsonb_build_object('tilstand', public.red_tillaeg_status(nullif(:'uden_id', '')::uuid, :'maal'::jsonb) -> 'tilstand')::text;
ROLLBACK;
