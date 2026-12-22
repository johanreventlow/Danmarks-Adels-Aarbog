-- KUN LÆSNING (7b L1b, Task 5). Skriver intet; kører i en read-only transaktion og afsluttes med ROLLBACK.
--
-- Eksporterer gate-inputtet til `import-gate` (packages/identity-candidates, `cli.ts import-gate --input <fil> --led A|B`).
-- Output er ÉN JSON-linje og indeholder personnavne: skriv den til en 0600-fil, operatøren selv vælger, og læs den aldrig
-- i en agent. Eksempel (aktøren er en redaktørs uuid, som i packages/identity-candidates/sql/export-input.sql):
--
--   psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v actor=<uuid> -v led=A|B [-v year_fallback=date_raw-v1] \
--        -f kandidatgate_eksport.sql > <0600-fil>
--
-- Led A er importens hovedposter (personaer med en `primary`-mention), led B ægtefællerne (`spouse`-mention og ingen `primary`).
-- Har leddet ingen uafgjorte personaer, er svaret {led, tom: true}, og serverens kandidatinput kaldes ikke (det afviser en tom liste).
--
-- Formen er {source_id, input_spec, input_sha256, gate_input_sha256, input:{personas, persons, write_list, egne_personer}}:
--   * input_spec / input_sha256   serverens RENE kandidatinput (red_identity_candidate_input), uændret. Registreringen
--                                 (red_record_identity_candidates) genberegner det og afviser ellers med INPUT_DRIFT.
--   * gate_input_sha256           serverens kanoniske hash af det UDVIDEDE og beskårne input nedenfor (gatens eget input).
--   * personas   kun importens EGNE personas (INSERT på private.source_persona under importen, som
--                private.kraev_egen_persona) på det valgte led med UAFGJORT identitet (ingen identitetsrække eller 'proposed';
--                som 'undecided'), mode 'list'; med persona_key, uden family_context.
--   * persons    kun det frames bruger: id, visning_navn, koen; fødsels- og dødsfakta med valgte påstandes datogrænser.
--                Ingen same_as, faktatekst, titler eller bogreferencer (M4).
--   * write_list person-id'er, importen har INDSAT (private.creation_import_write, tabel person, op INSERT); aldrig prod-kandidater.
--   * egne_personer  [{person_id, persona_keys}] én række pr. egen person (INSERT under importen) med de af importens
--                personas (alle, også de afgjorte), der har en accepteret identitet til den. Bruges kun i led B.
\set ON_ERROR_STOP on
\if :{?year_fallback}
\else
  \set year_fallback ''
\endif
SET default_transaction_read_only=on;
BEGIN;
-- ekko af aktøren må ikke i filen
SELECT set_config('request.jwt.claim.sub', :'actor', true) IS NOT NULL AS ok \g /dev/null
WITH imp AS (
  SELECT id, source_id FROM private.creation_import WHERE id = :'import_id'::uuid
), eje_alle AS (
  SELECT DISTINCT w.pk->>'id' AS pid
    FROM imp JOIN private.creation_import_write w ON w.import_id = imp.id
   WHERE w.tabel = 'private.source_persona' AND w.op = 'INSERT'
), uafgjort AS (
  SELECT ps.source_persona_id AS persona_id
    FROM imp JOIN private.interpretation_current c ON c.source_id = imp.source_id AND c.predicate = 'relation.marriage' AND c.status IN ('proposed', 'accepted')
    JOIN private.creation_import ci ON ci.id = imp.id
    JOIN private.interpretation_party_current ps ON ps.interpretation_key = c.interpretation_key AND ps.party_role = 'spouse'
   GROUP BY ps.source_persona_id
  HAVING NOT bool_or(
           EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.import_id = imp.id AND d.koersel = ci.koersel AND d.art = 'aegteskab'
                      AND d.vaerdi->>'valg' = 'disposition' AND d.noegle = private.import_vielse_noegle(c.id))
           OR EXISTS (SELECT 1 FROM private.creation_import_udskudt u JOIN private.interpretation iu ON iu.id = u.interpretation_id
                       WHERE u.import_id = imp.id AND u.status <> 'fjernet' AND iu.interpretation_key = c.interpretation_key)
           OR EXISTS (SELECT 1 FROM private.interpretation_observation io JOIN private.source_observation ob ON ob.id = io.observation_id
                        JOIN private.source_record_anchor_current ac ON ac.occurrence_id = ob.occurrence_id AND ac.decision_status = 'accepted'
                        JOIN private.source_record r ON r.id = ac.source_record_id
                        JOIN private.creation_import_disposition d ON d.import_id = imp.id AND d.koersel = ci.koersel AND d.art = 'hovedpost'
                                                                  AND d.noegle = r.record_key AND d.vaerdi->>'grund' = 'ikke_oprettet'
                       WHERE io.interpretation_id = c.id AND io.evidence_role = 'supporting' AND io.ordinal = 1))
), eje AS (
  -- Led A: kun importens personas med uafgjort identitet (ingen identitetsrække eller 'proposed'), som den gamle 'undecided'.
  -- I kørsel 2 overlever ægtefællepersonaerne i skelettet: de hører til led B, også da.
  SELECT e.pid FROM eje_alle e
   WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
                      WHERE i.source_persona_id = e.pid::uuid AND i.decision_status <> 'proposed')
     AND EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id = e.pid::uuid
                   AND pm.mention_role = CASE :'led' WHEN 'A' THEN 'primary' WHEN 'B' THEN 'spouse' END AND (:'led' = 'A' OR pm.ordinal = 1))
     -- Led B er præcis de personaer, serverens tillægsgren tager imod: spouse-mention nr. 1, ingen primary og ingen identitetsrække eller
     -- -hændelse overhovedet, heller ikke en 'proposed' (IMPORT_GODKENDELSE_TILLAEG_PERSONA og _PERSONA_BUNDET).
     AND (:'led' = 'A' OR (NOT EXISTS (SELECT 1 FROM private.source_persona_mention pm WHERE pm.persona_id = e.pid::uuid AND pm.mention_role = 'primary')
                           AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity i WHERE i.source_persona_id = e.pid::uuid)
                           AND NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event h WHERE h.source_persona_id = e.pid::uuid)))
     -- Led B: kun de ægtefæller, tillægget kan afgøre (samme prædikat som udvaelg_tillaeg.sql): i en gældende vielse, og ingen af hendes vielser
     -- er disponeret, udskudt eller hører til en hovedpost, der er disponeret »ikke_oprettet«.
     AND (:'led' = 'A' OR EXISTS (SELECT 1 FROM uafgjort WHERE uafgjort.persona_id = e.pid::uuid))
), spec AS (
  SELECT jsonb_build_object('mode', 'list', 'persona_ids', (SELECT jsonb_agg(pid ORDER BY pid) FROM eje))
         || CASE WHEN :'year_fallback' = '' THEN '{}'::jsonb ELSE jsonb_build_object('year_fallback', :'year_fallback') END AS s
), srv AS (
  SELECT imp.id AS import_id, imp.source_id, red_identity_candidate_input(imp.source_id, spec.s) AS r
    FROM imp, spec
   WHERE EXISTS (SELECT 1 FROM eje)   -- en tom liste afvises af serveren: intet kald, se det tomme svar nederst
), skriveliste AS (
  SELECT coalesce(jsonb_agg(DISTINCT (w.pk->>'id')::bigint ORDER BY (w.pk->>'id')::bigint), '[]'::jsonb) AS ids
    FROM srv JOIN private.creation_import_write w ON w.import_id = srv.import_id AND w.tabel = 'person' AND w.op = 'INSERT'
), personas AS (
  SELECT coalesce(jsonb_agg((p - 'family_context') || jsonb_build_object('persona_key', sp.persona_key)
                            ORDER BY p->>'source_persona_id' COLLATE "C"), '[]'::jsonb) AS arr
    FROM srv
    CROSS JOIN LATERAL jsonb_array_elements(srv.r->'input'->'personas') p
    JOIN private.source_persona sp ON sp.id = (p->>'source_persona_id')::uuid
), persons AS (
  SELECT jsonb_build_object(
    'persons', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', e->'id', 'visning_navn', e->'visning_navn', 'koen', e->'koen')
                                          ORDER BY (e->>'id')::bigint), '[]'::jsonb)
                  FROM jsonb_array_elements(srv.r->'input'->'persons'->'persons') e),
    'facts', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', e->'id', 'subjekt_id', e->'subjekt_id', 'faktatype', e->'faktatype')
                                        ORDER BY (e->>'id')::bigint), '[]'::jsonb)
                FROM jsonb_array_elements(srv.r->'input'->'persons'->'facts') e WHERE e->>'faktatype' IN ('fødsel', 'død')),
    'concs', (SELECT coalesce(jsonb_agg(jsonb_build_object('target_id', c->'target_id', 'valgt_assertion_id', c->'valgt_assertion_id')
                                        ORDER BY (c->>'target_id')::bigint), '[]'::jsonb)
                FROM jsonb_array_elements(srv.r->'input'->'persons'->'concs') c
               WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(srv.r->'input'->'persons'->'facts') f
                              WHERE f->>'id' = c->>'target_id' AND f->>'faktatype' IN ('fødsel', 'død'))),
    'assertions', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', a->'id', 'date_min', a->'date_min', 'date_max', a->'date_max')
                                             ORDER BY (a->>'id')::bigint), '[]'::jsonb)
                     FROM jsonb_array_elements(srv.r->'input'->'persons'->'assertions') a
                    WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(srv.r->'input'->'persons'->'concs') c
                                   JOIN jsonb_array_elements(srv.r->'input'->'persons'->'facts') f ON f->>'id' = c->>'target_id'
                                  WHERE c->>'valgt_assertion_id' = a->>'id' AND f->>'faktatype' IN ('fødsel', 'død'))),
    'extIds', '[]'::jsonb) AS v
    FROM srv
), egne AS (
  SELECT coalesce(jsonb_agg(jsonb_build_object('person_id', g.person_id, 'persona_keys', g.keys) ORDER BY g.person_id), '[]'::jsonb) AS arr
    FROM (
      SELECT i.canonical_person_id AS person_id, jsonb_agg(sp.persona_key ORDER BY sp.persona_key COLLATE "C") AS keys
        FROM srv
        JOIN eje_alle ON true
        JOIN private.source_persona sp ON sp.id = eje_alle.pid::uuid AND sp.source_id = srv.source_id
        JOIN private.source_persona_identity i ON i.source_persona_id = sp.id AND i.decision_status = 'accepted'
        JOIN private.creation_import_write w ON w.import_id = srv.import_id AND w.tabel = 'person' AND w.op = 'INSERT'
                                            AND (w.pk->>'id')::bigint = i.canonical_person_id
       GROUP BY i.canonical_person_id
    ) g
), inp AS (
  SELECT srv.source_id, srv.r,
         jsonb_build_object('personas', pe.arr, 'persons', ps.v, 'write_list', sl.ids, 'egne_personer', eg.arr) AS v
    FROM srv, personas pe, persons ps, skriveliste sl, egne eg
)
SELECT jsonb_build_object('source_id', source_id, 'input_spec', r->'input_spec', 'input_sha256', r->'input_sha256',
                          'gate_input_sha256', private.reimport_canonical_json_sha256(v), 'input', v)
  FROM inp
UNION ALL
SELECT jsonb_build_object('led', :'led', 'tom', true) FROM imp WHERE NOT EXISTS (SELECT 1 FROM eje);
ROLLBACK;
