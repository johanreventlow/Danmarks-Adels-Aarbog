-- KUN LÆSNING. Hvordan importens vielser og poster er blevet til personer: kun antal og faste grunde. Brug: -v noegle=<import_key>
--   aegtefaeller      ægtefæller, importen har oprettet (»personer minus poster« duer ikke: en post kan være en person, basen kendte i forvejen)
--   kendt_person      ægtefæller, der er svaret som en person i basen;  samme_i_bogen: ægtefæller, der er samme person som en anden ægtefælle eller post
--   ikke_oprettet     vielser uden oprettet ægtefælle, pr. grund
--   poster_…          bogens poster på samme måde: oprettet, kendt person, samme person som en anden post, og svaret »opret ikke«
--   samme_person      forbindelser »samme person«, importen har skrevet
SET default_transaction_read_only = on;
WITH i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
 h AS (SELECT e.operation FROM i JOIN private.creation_import_batch c ON c.import_id = i.id JOIN private.reimport_event e ON e.batch_id = c.batch_id),
 d AS (SELECT x.* FROM i JOIN private.creation_import_disposition x ON x.import_id = i.id AND x.koersel = i.koersel),
 ident AS (SELECT d.noegle, d.vaerdi, EXISTS (SELECT 1 FROM private.source_persona_mention m WHERE m.persona_id = s.id AND m.mention_role = 'primary') AS post
             FROM d JOIN i ON true JOIN private.source_persona s ON s.source_id = i.source_id AND s.persona_key = d.noegle WHERE d.art = 'identitet')
SELECT jsonb_build_object(
  'aegtefaeller', (SELECT count(*) FROM h WHERE operation = 'spouse_create'),
  'kendt_person', (SELECT count(*) FROM ident WHERE NOT post AND vaerdi->>'grundlag' = 'kort_samme'),
  'samme_i_bogen', (SELECT count(*) FROM ident WHERE NOT post AND vaerdi->>'grundlag' = 'klynge' AND vaerdi->>'oprettelsespost' IS DISTINCT FROM noegle),
  'ikke_oprettet', (SELECT coalesce(jsonb_object_agg(grund, n), '{}'::jsonb) FROM (SELECT vaerdi->>'grund' AS grund, count(*) AS n FROM d WHERE art = 'aegteskab' AND vaerdi->>'valg' = 'disposition' GROUP BY 1) q),
  'poster_oprettet', (SELECT count(*) FROM h WHERE operation = 'person_from_persona'),
  'poster_kendt_person', (SELECT count(*) FROM ident WHERE post AND vaerdi->>'grundlag' = 'kort_samme'),
  'poster_samme_i_bogen', (SELECT count(*) FROM ident WHERE post AND vaerdi->>'grundlag' = 'klynge' AND vaerdi->>'oprettelsespost' IS DISTINCT FROM noegle),
  'poster_ikke_oprettet', (SELECT count(*) FROM d JOIN i ON true JOIN private.source_record r ON r.source_id = i.source_id AND r.record_key = d.noegle
     WHERE d.art = 'hovedpost' AND EXISTS (SELECT 1 FROM private.source_record_anchor_current a JOIN private.source_observation o ON o.occurrence_id = a.occurrence_id
       WHERE a.source_record_id = r.id AND o.observation_kind = 'person_post')),
  'samme_person', (SELECT count(*) FROM h WHERE operation = 'samme_som'))::text;
