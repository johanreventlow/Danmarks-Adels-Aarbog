-- LÆSENDE FØR-KONTROL før blokken `nyeste-visninger` (db-migrations.sql): visningerne og de to funktioner har formen fra før, indekserne findes ikke, versionen er
-- entydig, og ingen import er i gang. Åbner ingen transaktion og læser kun. Rød (ERRCODE 55000): NYESTE_FOER_FORM, NYESTE_FOER_NOEGLE eller
-- NYESTE_FOER_IMPORT.
\set ON_ERROR_STOP on
DO $nyeste_foer$
BEGIN
  IF (SELECT count(*) FROM pg_class c WHERE c.oid IN (to_regclass('private.interpretation_current'),to_regclass('private.interpretation_party_current')) AND c.relkind='v'
        AND c.reloptions=ARRAY['security_invoker=true'] AND pg_get_viewdef(c.oid) ~ 'SELECT DISTINCT ON') <> 2
     OR (SELECT count(*) FROM pg_class WHERE oid IN (to_regclass('private.ix_interpretation_source_persona'),to_regclass('private.ix_interpretation_party_source_persona'),
           to_regclass('private.ix_interpretation_observation_observation'))) <> 0
     OR (SELECT p.prorows FROM pg_proc p WHERE p.oid=to_regprocedure('private.relation_marriage_ordinals(uuid)')) IS DISTINCT FROM 1000::real
     OR (SELECT p.proconfig FROM pg_proc p WHERE p.oid=to_regprocedure('private.foraelder_vielser(uuid,uuid,text)')) IS DISTINCT FROM ARRAY['search_path=pg_catalog, private'] THEN
    RAISE EXCEPTION 'NYESTE_FOER_FORM: visningerne, indekserne eller de to funktioner har ikke formen fra før (blokken er kørt, eller de er ændret)' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='private.interpretation'::regclass AND contype='u' AND pg_get_constraintdef(oid)='UNIQUE (interpretation_key, version)')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='private.interpretation_party'::regclass AND contype='p' AND pg_get_constraintdef(oid)='PRIMARY KEY (interpretation_key, party_role, version)') THEN
    RAISE EXCEPTION 'NYESTE_FOER_NOEGLE: versionen er ikke entydig' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import WHERE status IN ('forberedt','delvist skrevet')) THEN
    RAISE EXCEPTION 'NYESTE_FOER_IMPORT: en import er forberedt eller delvist skrevet' USING ERRCODE = '55000';
  END IF;
END
$nyeste_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: NYESTE_FOER_OK' AS resultat;
