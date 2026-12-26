-- Vielsesreglen: står databasen, som blokken vielse-synlighed forventer, og hvad bliver synligt? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer) og lige før blokken i samme transaktion (--jeg-mener-det).
--
-- Læser kun. Udskriver antal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   VS_FOER_GRUND        læsereglen fra §115 er ikke lagt på
--   VS_FOER_BLOK_FINDES  funktionen findes allerede
--   VS_FOER_POLITIK      en af de seks politikker på fact, citation og note er ikke den ventede
--   VS_FOER_TIMEOUT      databasens deadlock_timeout er under 1 sekund; så er scriptets ventetid på låse ikke kort nok
--   VS_FOER_IMPORT       en import er åben; vent, til den er afsluttet
\set ON_ERROR_STOP on
DO $vs_foer$
BEGIN
  IF to_regprocedure('private.fakta_tilbagetrukne()') IS NULL THEN
    RAISE EXCEPTION 'VS_FOER_GRUND: §115 er ikke lagt på' USING ERRCODE = '55000';
  END IF;
  IF to_regprocedure('private.family_par_offentligt(bigint)') IS NOT NULL THEN
    RAISE EXCEPTION 'VS_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  IF (SELECT count(*) FROM pg_policy p JOIN (VALUES
        ('fact', '(entitet_offentlig(subjekt_type, subjekt_id) AND (NOT (id = ANY (( SELECT fakta_tilbagetrukne() AS fakta_tilbagetrukne)::bigint[]))))'),
        ('citation', '(EXISTS ( SELECT 1 FROM assertion a WHERE (a.id = citation.assertion_id)))'),
        ('note', '((COALESCE(privat, false) = false) AND CASE WHEN (target_type = ''fact''::text) THEN (EXISTS ( SELECT 1 FROM fact f WHERE (f.id = note.target_id))) WHEN (target_type = ''relation''::text) THEN (EXISTS ( SELECT 1 FROM relation r WHERE (r.id = note.target_id))) ELSE entitet_offentlig(target_type, target_id) END)')
        ) v(tabel, udtryk) ON p.polrelid = ('public.' || v.tabel)::regclass
       WHERE p.polname IN ('anon_read', 'auth_read')
         AND regexp_replace(regexp_replace(pg_get_expr(p.polqual, p.polrelid), '(public|private)\.', '', 'g'), '\s+', ' ', 'g') = v.udtryk) <> 6 THEN
    RAISE EXCEPTION 'VS_FOER_POLITIK: politikkerne på fact, citation og note er ikke de ventede' USING ERRCODE = '55000';
  END IF;
  IF current_setting('deadlock_timeout')::interval < interval '1 second' THEN
    RAISE EXCEPTION 'VS_FOER_TIMEOUT: deadlock_timeout er %', current_setting('deadlock_timeout') USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'VS_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
END $vs_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
-- nye: vielser og skilsmisser, der bliver synlige. fritekst: tekst ud over en almindelig dato og et stednavn (læses med --fritekst).
-- uenige_par: parret (samme_som regnet sammen) står også i en familie, gæsten allerede ser, med en anden vielsesdato eller et andet sted.
WITH fakta AS MATERIALIZED (
  SELECT f.id, f.subjekt_id AS family_id, f.faktatype, f.sted_id, public.family_offentlig(f.subjekt_id) AS i_dag, a.date_min, a.date_max,
         (SELECT count(*) >= 2 AND bool_and(public.person_offentlig(m.person_id)) FROM public.family_member m
           WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner') AS par,
         (SELECT array_agg(x.kanon ORDER BY x.kanon) FROM (SELECT (SELECT min(g.pid) FROM public._samme_som_gruppe(m.person_id) g) AS kanon
            FROM public.family_member m WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner') x) AS parret
    FROM public.fact f LEFT JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id LEFT JOIN public.assertion a ON a.id = c.valgt_assertion_id
   WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse') AND c.status IS DISTINCT FROM 'tilbagetrukket'
), nye AS (SELECT * FROM fakta WHERE par AND NOT i_dag)
SELECT 'ANTAL ' || navn || ' ' || antal FROM (
  SELECT 1 AS nr, 'nye_vielser' AS navn, count(*) AS antal FROM nye WHERE faktatype = 'vielse'
  UNION ALL SELECT 2, 'nye_skilsmisser', count(*) FROM nye WHERE faktatype = 'skilsmisse'
  UNION ALL SELECT 3, 'nye_familier', count(DISTINCT family_id) FROM nye
  UNION ALL SELECT 4, 'nye_med_fritekst', count(*) FROM nye n
     WHERE EXISTS (SELECT 1 FROM public.assertion a WHERE a.target_type = 'fact' AND a.target_id = n.id AND (a.vaerdi_tekst IS NOT NULL OR a.objekt_id IS NOT NULL OR length(a.date_raw) > 20))
        OR EXISTS (SELECT 1 FROM public.fact_steddetalje d WHERE d.fact_id = n.id AND d.detalje IS NOT NULL)
  UNION ALL SELECT 5, 'uenige_par', count(DISTINCT n.parret) FROM nye n JOIN fakta o ON o.i_dag AND o.faktatype = n.faktatype AND o.parret = n.parret
     WHERE (o.date_min, o.date_max) IS DISTINCT FROM (n.date_min, n.date_max) OR o.sted_id IS DISTINCT FROM n.sted_id) x ORDER BY nr;
SELECT 'OK foer: databasen har §115, og blokken er ikke lagt på';
