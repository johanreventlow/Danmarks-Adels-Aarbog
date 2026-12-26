-- KUN LÆSNING (7b L2/L3, tillæg til udgivne personer). Læser importens forslag og det, databasen har, til de lokale værktøjer.
-- Brug: psql -q -X -A -t -v ON_ERROR_STOP=1 -v import_key=<nøgle> -v i_planen=<prædikat,prædikat,…> -f <fil>
-- Output: ÉT JSON-dokument (»daa-faktatillaeg-udtraek/1«) på én linje; samme database giver samme bytes.
-- Ukendt importnøgle: FAKTATILLAEG_IMPORT_UKENDT. Et led i i_planen, der ikke findes i prædikatlisten: FAKTATILLAEG_PRAEDIKAT_UKENDT.
-- Begge stopper uden output.
-- Rummer bogtekst og navne: skriv kun til en 0600-fil uden for repoet.
--
-- Levende (invariant 8): tekst, fakta og forhold udleveres kun for personer, importen oprettede, hvor hele samme_som-gruppen har
-- levende=false, og ingen i den er privat. »doed« og »gruppe_doed« false betyder derfor »ikke død eller privat«. Kladder (staged)
-- spærrer ikke. »udeladt_ikke_doed« er antallet af importens personer, der er holdt ude af den grund.
-- Ægtefæller: en partners navn kræver det samme af partnerens gruppe. En families fakta kræver mindst to mennesker som partnere,
-- alle døde. En vielses tekst kræver en registreret partner uden for personens gruppe, at alle sådanne er døde, og at de er mindst
-- lige så mange som de gældende vielsesforslag om personen.
-- Kendte rester: ét forslag om et uregistreret ægteskab nr. 2 kan ikke afsløres ved tælling, og anden tekst (fx »solgt til …«)
-- kan nævne uregistrerede personer. Værktøjet må derfor ikke bruges på en bog med nulevende uden ny vurdering.
\set QUIET on
\set ON_ERROR_STOP on
BEGIN READ ONLY;
SELECT EXISTS (SELECT 1 FROM private.creation_import WHERE import_key = :'import_key') AS kendt \gset
\if :kendt
\else
DO $$ BEGIN RAISE EXCEPTION 'FAKTATILLAEG_IMPORT_UKENDT'; END $$;
\endif
-- Et stavet forkert eller tomt led ville ellers stille give færre tekster.
SELECT cardinality(l.liste) > 0 AND NOT EXISTS (
         SELECT 1 FROM unnest(l.liste) AS led(navn)
          WHERE NOT EXISTS (SELECT 1 FROM private.interpretation_predicate p WHERE p.predicate = led.navn)) AS kendte
  FROM (SELECT string_to_array(:'i_planen', ',') AS liste) l \gset
\if :kendte
\else
DO $$ BEGIN RAISE EXCEPTION 'FAKTATILLAEG_PRAEDIKAT_UKENDT'; END $$;
\endif
WITH imp AS (SELECT id, import_key, source_id FROM private.creation_import WHERE import_key = :'import_key'),
ip AS MATERIALIZED (SELECT u.id FROM imp CROSS JOIN LATERAL unnest(private.import_personer(imp.id)) AS u(id)),
gr AS MATERIALIZED (SELECT ip.id AS person_id, g.pid FROM ip CROSS JOIN LATERAL public._samme_som_gruppe(ip.id) g),
grp AS MATERIALIZED (
  SELECT gr.person_id AS id, jsonb_agg(gr.pid ORDER BY gr.pid) AS gruppe, array_agg(gr.pid) AS medlemmer,
         bool_and(q.levende IS FALSE AND NOT coalesce(q.privat, false)) IS TRUE AS doed
    FROM gr LEFT JOIN public.person q ON q.id = gr.pid
   GROUP BY gr.person_id),
-- De personer, der må udleveres indhold om: medlemmerne af importens døde grupper.
doede AS MATERIALIZED (SELECT DISTINCT gr.pid AS id FROM gr JOIN grp ON grp.id = gr.person_id WHERE grp.doed),
fam AS MATERIALIZED (
  SELECT DISTINCT m.family_id AS id FROM public.family_member m JOIN doede d ON d.id = m.person_id WHERE m.rolle = 'partner'),
part AS MATERIALIZED (
  SELECT m.family_id, m.person_id, g.doed, g.menneske
    FROM fam
    JOIN public.family_member m ON m.family_id = fam.id AND m.rolle = 'partner'
    CROSS JOIN LATERAL (
      SELECT bool_and(q.levende IS FALSE AND NOT coalesce(q.privat, false)) IS TRUE AS doed, min(x.pid) AS menneske
        FROM public._samme_som_gruppe(m.person_id) x LEFT JOIN public.person q ON q.id = x.pid) g),
-- Gældende version pr. fortolkningsnøgle på skrivelisten (en senere afgørelse står ikke selv på listen). Viewet
-- interpretation_current læses ikke, for det sorterer alle fortolkninger i databasen.
noegler AS MATERIALIZED (
  SELECT DISTINCT i.interpretation_key
    FROM imp JOIN private.creation_import_write w ON w.import_id = imp.id AND w.tabel = 'private.interpretation' AND w.op = 'INSERT'
    JOIN private.interpretation i ON i.id = (w.pk->>'id')::uuid),
cur AS MATERIALIZED (
  SELECT i.* FROM noegler n CROSS JOIN LATERAL (
    SELECT x.id, x.interpretation_key, x.version, x.predicate, x.value, x.status, x.source_persona_id
      FROM private.interpretation x WHERE x.interpretation_key = n.interpretation_key
     ORDER BY x.version DESC, x.created_at DESC, x.id DESC LIMIT 1) i),
-- Forslagets bogpost (den mindste record_key, hvis der er flere). Viewet over ankringerne sorterer hele tabellen og læses én gang.
anker AS MATERIALIZED (
  SELECT occurrence_id, source_record_id FROM private.source_record_anchor_current WHERE decision_status = 'accepted'),
poster AS MATERIALIZED (
  SELECT c.id, min(r.record_key COLLATE "C") AS post
    FROM cur c
    JOIN private.interpretation_observation io ON io.interpretation_id = c.id AND io.evidence_role = 'supporting'
    JOIN private.source_observation o ON o.id = io.observation_id
    JOIN anker a ON a.occurrence_id = o.occurrence_id
    JOIN private.source_record r ON r.id = a.source_record_id AND r.source_id = (SELECT source_id FROM imp)
   GROUP BY c.id),
f AS MATERIALIZED (
  SELECT c.*, si.canonical_person_id AS person_id,
         EXISTS (SELECT 1 FROM ip WHERE ip.id = si.canonical_person_id) AS fra_importen,
         EXISTS (SELECT 1 FROM private.interpretation_promotion p
                  WHERE p.interpretation_id = c.id AND p.target_type = 'assertion'
                    AND private.assertion_binding_current(p.id)) AS har_binding,
         poster.post,
         (SELECT coalesce(jsonb_agg(io.observation_id ORDER BY io.ordinal, io.observation_id), '[]'::jsonb)
            FROM private.interpretation_observation io
           WHERE io.interpretation_id = c.id AND io.evidence_role = 'supporting') AS observationer
    FROM cur c
    LEFT JOIN poster ON poster.id = c.id
    LEFT JOIN private.source_persona_identity si
      ON si.source_persona_id = c.source_persona_id AND si.decision_status = 'accepted'),
-- Må personens vielsestekster udleveres? Teksten nævner ægtefællen, så hver partner uden for gruppen skal være død, og der skal være
-- mindst lige så mange mennesker blandt dem som forslag. Uden en sådan partner er svaret nej. Regnes én gang pr. person.
vielse AS MATERIALIZED (
  SELECT d.id AS person_id,
         coalesce((SELECT bool_and(mage.doed) AND count(DISTINCT mage.menneske) >= (
                            SELECT count(*) FROM f v
                             WHERE v.predicate = 'event.marriage' AND v.status <> 'superseded' AND v.person_id = ANY (d.medlemmer))
                     FROM part egen JOIN part mage ON mage.family_id = egen.family_id
                    WHERE egen.person_id = ANY (d.medlemmer) AND mage.person_id <> ALL (d.medlemmer)), false) AS maa
    FROM grp d WHERE d.doed),
forslag AS (
  SELECT f.*,
         CASE WHEN f.predicate = ANY (string_to_array(:'i_planen', ','))
               AND f.status <> 'superseded'
               AND NOT (f.predicate IN ('person.birth', 'person.death') AND f.har_binding)
               -- Uden persona læses kun linjens adelsnavn; ellers kræves en af importens døde personer.
               AND CASE WHEN f.source_persona_id IS NULL THEN f.predicate = 'lineage.adelsnavn'
                        ELSE EXISTS (SELECT 1 FROM grp WHERE grp.id = f.person_id AND grp.doed) END
               AND (f.predicate <> 'event.marriage'
                    OR EXISTS (SELECT 1 FROM vielse WHERE vielse.person_id = f.person_id AND vielse.maa))
              THEN CASE jsonb_typeof(f.value) WHEN 'string' THEN f.value #>> '{}' ELSE f.value->>'raw' END
         END AS tekst
    FROM f),
fakta AS (
  SELECT ft.id, ft.subjekt_type, ft.subjekt_id, ft.faktatype, ft.sted_id, co.status AS konklusion,
         (SELECT coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'tekst', a.vaerdi_tekst, 'dato', a.date_raw,
                    'valgt', coalesce(a.id = co.valgt_assertion_id, false),
                    'kilder', (SELECT coalesce(jsonb_agg(DISTINCT c.source_id ORDER BY c.source_id), '[]'::jsonb)
                                 FROM public.citation c WHERE c.assertion_id = a.id AND c.source_id IS NOT NULL))
                    ORDER BY a.id), '[]'::jsonb)
            FROM public.assertion a WHERE a.target_type = 'fact' AND a.target_id = ft.id) AS paastande
    FROM public.fact ft
    LEFT JOIN public.conclusion co ON co.target_type = 'fact' AND co.target_id = ft.id
   WHERE (ft.subjekt_type = 'person' AND ft.subjekt_id IN (SELECT id FROM doede))
      OR (ft.subjekt_type = 'family' AND ft.subjekt_id IN
            (SELECT family_id FROM part GROUP BY family_id HAVING bool_and(doed) AND count(DISTINCT menneske) >= 2))),
forhold AS (
  SELECT r.id, r.subjekt_id, r.objekt_type, r.objekt_id, r.rolle, r.periode_raw, co.status AS konklusion,
         (SELECT coalesce(jsonb_agg(DISTINCT c.source_id ORDER BY c.source_id), '[]'::jsonb)
            FROM public.assertion a JOIN public.citation c ON c.assertion_id = a.id AND c.source_id IS NOT NULL
           WHERE a.target_type = 'relation' AND a.target_id = r.id) AS kilder
    FROM public.relation r
    LEFT JOIN public.conclusion co ON co.target_type = 'relation' AND co.target_id = r.id
   WHERE r.subjekt_type = 'person' AND r.subjekt_id IN (SELECT id FROM doede)
     AND r.objekt_type IN ('estate', 'organisation')),
-- Et sted slås op på sit navn og på de navneformer, der må bruges til opslag (spec 2026-12-10, steder-navneform).
former AS (
  SELECT p.id, p.navn AS form FROM public.place p WHERE btrim(p.navn) <> ''
  UNION
  SELECT n.place_id, n.navneform FROM public.place_navneform n WHERE n.opslag)
SELECT jsonb_build_object(
  'format', 'daa-faktatillaeg-udtraek/1',
  'import_key', imp.import_key,
  'source_id', imp.source_id,
  'udeladt_ikke_doed', (SELECT count(*) FROM grp WHERE NOT doed),
  'forslag', (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'noegle', x.interpretation_key, 'version', x.version, 'praedikat', x.predicate, 'tekst', x.tekst, 'status', x.status,
        'person_id', x.person_id, 'fra_importen', x.fra_importen, 'post', x.post, 'observationer', x.observationer,
        'har_binding', x.har_binding)
      ORDER BY x.post COLLATE "C", x.predicate COLLATE "C", x.interpretation_key), '[]'::jsonb) FROM forslag x),
  'personer', (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id, 'gruppe', grp.gruppe, 'gruppe_doed', grp.doed,
        -- samme_som går fra alias til den kanoniske række. Enhver kant følges uanset konklusionens status, som _samme_som_gruppe
        -- gør i levende-vagten: gruppen og den kanoniske række må ikke være uenige om, hvem der er samme menneske.
        'kanonisk', NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.rolle = 'samme_som' AND r.subjekt_type = 'person'
                                   AND r.objekt_type = 'person' AND r.subjekt_id = p.id),
        'staged', coalesce(p.staged, false))
      ORDER BY p.id), '[]'::jsonb) FROM grp JOIN public.person p ON p.id = grp.id),
  'fakta', (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', x.id, 'subjekt', jsonb_build_array(x.subjekt_type, x.subjekt_id), 'type', x.faktatype,
        'konklusion', x.konklusion, 'sted_id', x.sted_id, 'paastande', x.paastande)
      ORDER BY x.id), '[]'::jsonb) FROM fakta x),
  'familier', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', fam.id, 'partnere',
        (SELECT coalesce(jsonb_agg(jsonb_build_object('id', part.person_id, 'doed', part.doed,
                    'navn', CASE WHEN part.doed THEN coalesce(p.visning_fuldt_navn, p.visning_navn) END)
                    ORDER BY part.person_id), '[]'::jsonb)
           FROM part JOIN public.person p ON p.id = part.person_id WHERE part.family_id = fam.id))
      ORDER BY fam.id), '[]'::jsonb) FROM fam),
  'forhold', (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', x.id, 'person_id', x.subjekt_id, 'maal', jsonb_build_array(x.objekt_type, x.objekt_id), 'rolle', x.rolle,
'periode', x.periode_raw, 'konklusion', x.konklusion, 'kilder', x.kilder)
      ORDER BY x.id), '[]'::jsonb) FROM forhold x),
  'godser', (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', e.id, 'navn', e.navn, 'slags', e.slags, 'sted', pl.navn,
        'sammenlagt_i', (SELECT min(r.objekt_id) FROM public.relation r WHERE r.rolle = 'sammenlagt_i'
                           AND r.subjekt_type = 'estate' AND r.subjekt_id = e.id AND r.objekt_type = 'estate'))
      ORDER BY e.id), '[]'::jsonb) FROM public.estate e LEFT JOIN public.place pl ON pl.id = e.sted_id),
  'organisationer', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'navn', o.navn, 'slags', o.slags)
      ORDER BY o.id), '[]'::jsonb) FROM public.organisation o),
  'steder', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'former', s.former) ORDER BY s.id), '[]'::jsonb)
      FROM (SELECT p.id, jsonb_agg(former.form ORDER BY former.form COLLATE "C") AS former
              FROM former JOIN public.place p ON p.id = former.id AND p.type IS DISTINCT FROM 'relativ_henvisning'
             GROUP BY p.id) s)
)::text
  FROM imp;
ROLLBACK;
