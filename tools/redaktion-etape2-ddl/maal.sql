-- Redaktion etape 2 (#552): før- og eftermålingen. Køres af koer-blok.zsh på begge sider af blokken og af tilbagerulningen, i
-- samme transaktion, og alene i en READ ONLY-transaktion (--foer og --efter). Virker med og uden blokken.
--   psql -X -1 -v maerke=foer|efter -f tools/redaktion-etape2-ddl/maal.sql
-- Læser kun og udskriver KUN linjer på formen ANTAL <mærke>_<navn> <helt tal>, aldrig id'er, navne eller tekst.
--   change_set, change_event     har nogen gemt noget?
--   saet_med_handling            ændringssæt, historikken kalder én handling (og derfor kan tilbyde »Fortryd« for)
--   embeder_/ejerforhold_<x>     bog, redaktion eller ingen (private.relationers_oprindelse); kun »redaktion« og »ingen« kan fjernes
--   saet_ret_embede              gemte rettelser fra red_ret_embede, som ikke er fortrudt
--   saet_erstat_egen             gemte erstatninger (red_edit_oplysning, der også slettede en påstand), som ikke er fortrudt
--   saet_fjernet_embede          fjernelser af et embede fra red_tilfoej_embede, som ikke er fortrudt
-- De tre sidste er 0, før blokken er kørt. De siger, hvor mange ændringssæt en tilbagerulning tager »Fortryd« fra (de to første),
-- eller hvor en senere »Fortryd« ville give et embede, der tæller som bogens (den tredje).
-- Oprindelsen gemmes som et fingeraftryk i e2ddl.<mærke>, så scriptet kan kræve, at ingen relation har skiftet oprindelse.
\set ON_ERROR_STOP on
WITH r AS MATERIALIZED (
  SELECT r.id, CASE r.objekt_type WHEN 'organisation' THEN 'embeder' ELSE 'ejerforhold' END AS slags FROM public.relation r
   WHERE r.subjekt_type = 'person' AND r.objekt_type IN ('organisation', 'estate')
), o AS MATERIALIZED (
  SELECT r.id, r.slags, x.oprindelse FROM private.relationers_oprindelse((SELECT array_agg(r.id) FROM r)) x JOIN r ON r.id = x.relation_id
), aaben AS (
  SELECT cs.id, cs.operation FROM public.change_set cs
   WHERE cs.operation IN ('red_ret_embede', 'red_edit_oplysning', 'red_slet_relation')
     AND NOT EXISTS (SELECT 1 FROM public.change_set f WHERE f.reverterer_id = cs.id)
), egne AS (
  SELECT ce.row_pk FROM public.change_set cs JOIN public.change_event ce ON ce.change_set_id = cs.id
   WHERE cs.operation = 'red_tilfoej_embede' AND ce.tabel = 'relation' AND ce.op = 'INSERT'
), antal(nr, navn, n) AS (
  SELECT 1, 'change_set', count(*) FROM public.change_set
  UNION ALL SELECT 2, 'change_event', count(*) FROM public.change_event
  UNION ALL SELECT 3, 'saet_med_handling', count(*) FROM private.historik_handling_for((SELECT array_agg(cs.id) FROM public.change_set cs))
  UNION ALL SELECT 4, s.slags || '_' || u.oprindelse, (SELECT count(*) FROM o WHERE o.slags = s.slags AND o.oprindelse = u.oprindelse)
    FROM unnest(ARRAY['embeder', 'ejerforhold']) s(slags), unnest(ARRAY['bog', 'redaktion', 'ingen']) u(oprindelse)
  UNION ALL SELECT 5, 'saet_ret_embede', count(*) FROM aaben WHERE aaben.operation = 'red_ret_embede'
  UNION ALL SELECT 6, 'saet_erstat_egen', count(*) FROM aaben WHERE aaben.operation = 'red_edit_oplysning'
      AND EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = aaben.id AND ce.tabel = 'assertion' AND ce.op = 'DELETE')
  UNION ALL SELECT 7, 'saet_fjernet_embede', count(*) FROM aaben WHERE aaben.operation = 'red_slet_relation'
      AND EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = aaben.id AND ce.tabel = 'relation' AND ce.op = 'DELETE'
                     AND ce.row_pk IN (SELECT egne.row_pk FROM egne))
)
SELECT coalesce((SELECT md5(string_agg(o.id || ':' || o.oprindelse, ',' ORDER BY o.id)) FROM o), 'ingen') AS e2_aftryk,
       (SELECT string_agg(format('ANTAL %s_%s %s', :'maerke', antal.navn, antal.n), E'\n' ORDER BY antal.nr, antal.navn) FROM antal) AS e2_linjer \gset
SELECT set_config('e2ddl.' || :'maerke', :'e2_aftryk', true) AS e2_sat \gset
\echo :e2_linjer
