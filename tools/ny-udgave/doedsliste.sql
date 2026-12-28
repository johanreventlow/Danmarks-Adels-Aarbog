-- KUN LÆSNING. Hver person, importen vil regne for død uden en sikker dødsdato, og hver, der kun er død på et bekræftet dødsår og ikke har et eget,
-- sikkert fødselsår (en andens dødsår, reglerne ikke genkender, kan kun ses her). Ingen id'er fra basen: nøglen og grundlagets sum er ens på to kopier.
-- Kun dem, trinnet opretter: s5 = bogens poster, s6 = ægtefællerne. Svaret må kun ligge i bogens private mappe.
-- Brug: -v noegle=<import_key> -v rygrad=<rygradsprofilens id> -v trin=<s5|s6>
-- MATERIALIZED: ellers regnes grundlaget om, hver gang betingelsen bruger det (målt med 790 ægtefæller: 8,5 minut mod 2,4), og grænsen er 15 minutter.
SET default_transaction_read_only = on;
WITH i AS (SELECT * FROM private.creation_import WHERE import_key = :'noegle'),
 k AS (SELECT w.writer_config AS c FROM i JOIN private.reimport_writer_profile w ON w.source_id = i.source_id AND w.profile_id = :'rygrad'),
 p AS MATERIALIZED (SELECT s.persona_key, private.doedsgrundlag_for_persona(s.id, k.c) AS g,
              EXISTS (SELECT 1 FROM private.creation_import_disposition d JOIN i ON d.import_id = i.id AND d.koersel = i.koersel WHERE d.art = 'doedsgrundlag' AND d.vaerdi->>'valg' = 'afdoed'
                       AND d.noegle IN (s.persona_key, substr(s.persona_key, length(k.c->>'persona_key_prefix') + 1))) AS svaret
         FROM i JOIN private.source_persona s ON s.source_id = i.source_id CROSS JOIN k
        WHERE EXISTS (SELECT 1 FROM private.source_persona_mention m WHERE m.persona_id = s.id AND m.mention_role = 'primary') = (:'trin' = 's5'))
SELECT coalesce(jsonb_agg(g || jsonb_build_object('persona_key', persona_key, 'svaret', svaret)), '[]'::jsonb)::text FROM p
 WHERE ((g->>'regel_opfyldt')::boolean OR svaret)
   AND NOT ((g->>'doedsfaktum')::boolean
            AND jsonb_array_length(coalesce(g->'foedselsaar', '[]'::jsonb)) > jsonb_array_length(coalesce(g->'foedselsaar_uafklaret', '[]'::jsonb)));
