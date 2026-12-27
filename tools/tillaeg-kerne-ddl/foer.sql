-- LÆSENDE FØR-KONTROL før blokken tillaeg-status (db-migrations.sql, #883 opgave 5a). Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer) og
-- lige før blokken i samme transaktion. Læser kun kataloget og to antal. Fejler med ERRCODE 55000 og en kode:
--   TILLAEG_STATUS_FOER_FORGAENGER  blokken vielse-tekst er ikke i basen; blokken er kun prøvet efter den
--   TILLAEG_STATUS_FOER_FINDES   en eller begge blokkens funktioner findes allerede (også i en anden form)
--   TILLAEG_STATUS_FOER_AFVIGER  en funktion eller kolonne, blokken bruger, mangler eller er ikke repoets
\set ON_ERROR_STOP on
DO $tillaeg_status_foer$
DECLARE v text;
BEGIN
  IF to_regprocedure('private.er_kun_dato(text)') IS NULL THEN
    RAISE EXCEPTION 'TILLAEG_STATUS_FOER_FORGAENGER: blokken vielse-tekst skal lægges på først' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text) INTO v FROM pg_proc p
   WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.proname IN ('tillaeg_tilstand', 'red_tillaeg_status');
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TILLAEG_STATUS_FOER_FINDES: %', v USING ERRCODE = '55000'; END IF;
  SELECT string_agg(x.navn, ', ' ORDER BY x.navn) INTO v FROM (
    SELECT b.sig AS navn FROM (VALUES
      ('private.creation_import_projektion()', 'b18a9ca1de67249270f67f99ca193972'),
      ('private.require_reimport_writer_editor()', 'e5487605e9e29c69e84d56d97edfabcc'),
      ('public.current_rolle()', '11949c52eef2c3c40e57891325a439e9')) AS b(sig, krop)
      LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig) WHERE md5(p.prosrc) IS DISTINCT FROM b.krop
    UNION ALL
    SELECT k.tabel || '.' || k.kolonne FROM (VALUES
      ('private.creation_import', 'status'), ('private.creation_import', 'koersel'), ('private.creation_import', 'publiceret_at'),
      ('private.creation_import_write', 'pk'), ('private.creation_import_write', 'op')) AS k(tabel, kolonne)
     WHERE NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = to_regclass(k.tabel) AND a.attname = k.kolonne AND NOT a.attisdropped)) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TILLAEG_STATUS_FOER_AFVIGER: %', v USING ERRCODE = '55000'; END IF;
END
$tillaeg_status_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: det, blokken bruger, er repoets, og blokken er der ikke' AS resultat;
