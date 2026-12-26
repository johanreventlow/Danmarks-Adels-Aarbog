-- Læsereglen for fakta: står databasen, som blokken fakta-laeseregel forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion
-- (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   FL_FOER_GRUND        embederne fra §114 er ikke lagt på; kør dem først
--   FL_FOER_BLOK_FINDES  funktionen eller indekset findes allerede
--   FL_FOER_POLITIK      anon_read eller auth_read på fact er ikke den ventede
--   FL_FOER_IMPORT       en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $fl_foer$
BEGIN
  IF to_regprocedure('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)') IS NULL THEN
    RAISE EXCEPTION 'FL_FOER_GRUND: §114 er ikke lagt på' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('private.fakta_tilbagetrukne()') IS NOT NULL OR to_regclass('public.ix_conclusion_fakta_tilbagetrukne') IS NOT NULL THEN
    RAISE EXCEPTION 'FL_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  IF (SELECT count(*) FROM pg_policy p WHERE p.polrelid = 'public.fact'::regclass AND p.polname IN ('anon_read', 'auth_read')
        AND regexp_replace(pg_get_expr(p.polqual, p.polrelid), 'public\.', '', 'g') = 'entitet_offentlig(subjekt_type, subjekt_id)') <> 2 THEN
    RAISE EXCEPTION 'FL_FOER_POLITIK: politikkerne på fact er ikke de ventede' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'FL_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $fl_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'ANTAL tilbagetrukne ' || count(*) FROM public.conclusion WHERE target_type = 'fact' AND status = 'tilbagetrukket';
SELECT 'OK foer: databasen har §114, og blokken er ikke lagt på';
