-- KUN LÆSNING (7b L1b, projektejerens klik-ark). Det, arket viser ud over kortene selv: posternes tekst og side, personaernes navn og årstal og de
-- personer i databasen, et identitetskort foreslår. Bruges af kort_ark.py; ingen af felterne indgår i kædens sha'er.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_id=<uuid> -v personer=<json-array af person-id'er> -f kort_ark_visning.sql
-- Output: ÉT JSON-objekt {poster, personaer, slaegter, personer} med navne: skriv det kun til en privat fil (0600), log det aldrig, og læs det ikke i en agent.
--   * poster     {record_key: {side_fra, side_til, slaegt, tekster}} for importens egne poster; samme tekstvalg som dødskortet (udvaelg_godkendelse.sql)
--   * personaer  {persona_key: {id, navn, foedt, doed}} for importens egne personaer; samme valg af navn og årstal som gatens input
--                (private.identity_candidate_input)
--   * slaegter   {slug: navn} for de slægter, importen selv har indsat
--   * personer   {person_id: {vises: false} | {vises: true, skjult, navn, foedt, doed, aegtefaeller, foraeldre}}. Maskeringen sker HER: kun en person, der
--                er registreret som afdød (levende = false), har andet end `vises`; NULL og ukendte id'er tæller som »kan være nulevende«, og en ægtefælle
--                eller forælder, der ikke selv er registreret som afdød, er udeladt. `skjult` er en afdød, læserne ikke kan se
--                (private.person_grundregel, samme regel som maalperson_kontrol.sql).
\set QUIET on
BEGIN READ ONLY;
WITH i AS (SELECT * FROM private.creation_import WHERE id = :'import_id'::uuid),
rec AS (SELECT r.id, r.record_key FROM private.source_record r
         WHERE r.source_id = (SELECT source_id FROM i)
           AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'private.source_record'
                          AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', r.id))),
po AS (SELECT rec.record_key, min(oc.page_from) AS side_fra, max(oc.page_to) AS side_til, jsonb_agg(oc.verbatim_text ORDER BY oc.occurrence_key COLLATE "C") AS tekster,
              (SELECT min(sl.slug COLLATE "C") FROM private.source_record_placement_current c JOIN public.lineage_scheme_entry le ON le.id = c.scheme_entry_id
                 JOIN public.slaegt sl ON sl.id = le.slaegt_id WHERE c.source_record_id = rec.id AND c.decision_status = 'accepted') AS slaegt
         FROM rec JOIN private.source_record_anchor_current ac ON ac.source_record_id = rec.id AND ac.decision_status = 'accepted'
         JOIN private.source_record_occurrence oc ON oc.id = ac.occurrence_id
        WHERE NOT EXISTS (SELECT 1 FROM private.source_observation o WHERE o.occurrence_id = oc.id AND o.observation_kind LIKE 'header%')
        GROUP BY rec.id, rec.record_key),
ps AS (SELECT sp.id, sp.persona_key FROM private.source_persona sp
        WHERE sp.source_id = (SELECT source_id FROM i)
          AND EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'private.source_persona'
                         AND w.op = 'INSERT' AND w.pk = jsonb_build_object('id', sp.id))),
fo AS (SELECT DISTINCT ON (ps.id, ic.predicate) ps.id, ic.predicate, ic.value #>> '{}' AS v
         FROM ps JOIN private.interpretation_current ic ON ic.source_persona_id = ps.id
        WHERE ic.predicate IN ('person.name', 'person.birth', 'person.death') AND ic.status IN ('accepted', 'proposed')
        ORDER BY ps.id, ic.predicate, (ic.status = 'accepted') DESC, ic.confidence DESC NULLS LAST, ic.interpretation_key),
pa AS (SELECT ps.id, ps.persona_key,
              coalesce((SELECT fo.v FROM fo WHERE fo.id = ps.id AND fo.predicate = 'person.name'),
                       (SELECT sm.verbatim_text FROM private.source_persona_mention pm JOIN private.source_mention sm ON sm.id = pm.mention_id
                         WHERE pm.persona_id = ps.id AND sm.mention_kind = 'person' ORDER BY pm.ordinal LIMIT 1)) AS navn,
              (SELECT fo.v FROM fo WHERE fo.id = ps.id AND fo.predicate = 'person.birth') AS foedt,
              (SELECT fo.v FROM fo WHERE fo.id = ps.id AND fo.predicate = 'person.death') AS doed
         FROM ps),
oe AS (SELECT DISTINCT v::bigint AS id FROM jsonb_array_elements_text(:'personer'::jsonb) v),
maa AS (SELECT p.id, NOT private.person_grundregel(p.id) AS skjult, p.visning_navn, p.visning_foedt, p.visning_doed FROM public.person p WHERE p.levende = false),
sl AS (SELECT s.slug, s.navn FROM public.slaegt s
        WHERE EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id = (SELECT id FROM i) AND w.tabel = 'slaegt' AND w.op = 'INSERT'
                         AND w.pk = jsonb_build_object('id', s.id)))
SELECT jsonb_build_object(
  'poster', coalesce((SELECT jsonb_object_agg(po.record_key, jsonb_build_object('side_fra', po.side_fra, 'side_til', po.side_til, 'slaegt', po.slaegt, 'tekster', po.tekster)) FROM po), '{}'::jsonb),
  'personaer', coalesce((SELECT jsonb_object_agg(pa.persona_key, jsonb_build_object('id', pa.id, 'navn', pa.navn, 'foedt', pa.foedt, 'doed', pa.doed)) FROM pa), '{}'::jsonb),
  'slaegter', coalesce((SELECT jsonb_object_agg(sl.slug, sl.navn) FROM sl), '{}'::jsonb),
  'personer', coalesce((SELECT jsonb_object_agg(oe.id::text, CASE WHEN maa.id IS NULL THEN jsonb_build_object('vises', false) ELSE jsonb_build_object(
      'vises', true, 'skjult', maa.skjult, 'navn', maa.visning_navn, 'foedt', maa.visning_foedt, 'doed', maa.visning_doed,
      'aegtefaeller', coalesce((SELECT jsonb_agg(DISTINCT m2.visning_navn) FROM public.family_member a JOIN public.family_member b ON b.family_id = a.family_id
                                 AND b.rolle = 'partner' AND b.person_id <> a.person_id JOIN maa m2 ON m2.id = b.person_id
                                WHERE a.person_id = maa.id AND a.rolle = 'partner' AND m2.visning_navn IS NOT NULL), '[]'::jsonb),
      'foraeldre', coalesce((SELECT jsonb_agg(DISTINCT m2.visning_navn) FROM public.family_member a JOIN public.family_member b ON b.family_id = a.family_id
                              AND b.rolle = 'partner' JOIN maa m2 ON m2.id = b.person_id
                             WHERE a.person_id = maa.id AND a.rolle = 'barn' AND m2.visning_navn IS NOT NULL), '[]'::jsonb)) END)
    FROM oe LEFT JOIN maa ON maa.id = oe.id), '{}'::jsonb))::text;
ROLLBACK;
