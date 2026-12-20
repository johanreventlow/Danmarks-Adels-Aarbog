-- Dataaudit 2026-12-20, runde 3: de to sidste rester (docs/decisions.md 2026-12-20).
-- Køres kun gennem tools/dataaudit/rettelser/runde3.zsh (--backup | --proeve | --jeg-mener-det | --fortryd), som sætter
-- blokken biografi-forlaengelse fra db-migrations.sql ind ved linjen @@BLOK@@ (DDL og data i samme transaktion).
--   1  1526  1939's eget »† 1660« (biografi 714, DAA 1939 s. 28) lægges på Henning Pogwischs 1939-række
--   2  6     biografien (narrativ 6, I-103, DAA 2018-20 s. 115) er afkortet efter »Gift 1673«; resten af posten føjes til bagest,
--            ordret efter work/raw_full.txt linje 1464-1468. De syv hændelser peger ind i den gamle del og flytter sig ikke.
-- Filen åbner transaktionen, men afslutter den ikke: wrapperen tilføjer ROLLBACK (prøve) eller COMMIT.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $i$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'DAR3_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.summary LIKE 'dataaudit-20261220c:%'
                AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)) THEN
    RAISE EXCEPTION 'DAR3_ALLEREDE: kørslen har allerede været kørt — intet skrevet';
  END IF;
  -- Funktionerne er enten prods version fra før blokken eller blokkens egen (efter en fortrudt kørsel); alt andet er drift.
  IF (SELECT count(*) FROM (VALUES
        ('private.mutate_person_narrative_record(text,bigint,bigint,text,text,boolean,text)', '50645455f693883926a141f22909b61e', '10f6bef7e4d2a6c7de17617b0e293ca2'),
        ('private.reverse_narrative_publication_event(uuid,text)', '609d18a848b9f31825c2bd3d02ad56d6', '3d6490833b8692c7d70ab887798652a1'),
        ('public.red_person_narrative_publication_history(bigint)', 'dbc912273168bb8c0c1aef84486ac057', '51ad4eb9b20c0de439becd2e14f9b96b')) v(f, foer, ny)
        JOIN pg_proc p ON p.oid = to_regprocedure(v.f) AND md5(p.prosrc) IN (v.foer, v.ny)) <> 3 THEN
    RAISE EXCEPTION 'DAR3_DRIFT: biografiens skrivefunktioner er ikke som forventet — intet skrevet';
  END IF;
END $i$;
-- @@BLOK@@
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '110s';

CREATE TEMP TABLE dar3_hale ON COMMIT DROP AS SELECT ' med Maria Elisabeth von Buchwaldt til Tresdorf (1690-1695) (DAA 1913,181) (F.: Gottorpsk hofråd Poul von B. til Sierhagen, Mühlenkamp samt Hasselburg og Ide Clarelia von Ahlefeldt), * 1650, boede på Wittenberg til sin død, † 1712. – 10 børn: Fjortende slægtled, II, nr. 109-118.'::text AS tekst;
CREATE TEMP TABLE dar3_saet (nr int PRIMARY KEY, cs bigint NOT NULL UNIQUE, event_id uuid, hvad text NOT NULL) ON COMMIT DROP;
CREATE FUNCTION pg_temp.dar3_billede() RETURNS TABLE (tabel text, id text, raekke jsonb) LANGUAGE sql STABLE AS $$
  SELECT 'narrative', n.id::text, to_jsonb(n) FROM public.narrative n WHERE n.id = 6
  UNION ALL SELECT 'binding', b.id::text, to_jsonb(b) FROM private.narrative_record_publication b WHERE b.narrative_id = 6
  UNION ALL SELECT 'haendelse', h.id::text, to_jsonb(h) FROM public.haendelse h WHERE h.narrative_id = 6
  UNION ALL SELECT 'fact', f.id::text, to_jsonb(f) FROM public.fact f WHERE f.subjekt_type = 'person' AND f.subjekt_id = 1526
  UNION ALL SELECT 'assertion', a.id::text, to_jsonb(a) FROM public.assertion a JOIN public.fact f ON a.target_type = 'fact' AND a.target_id = f.id
             WHERE f.subjekt_type = 'person' AND f.subjekt_id = 1526
  UNION ALL SELECT 'person', p.id::text, jsonb_build_array(p.visning_doed, p.visning_navn) FROM public.person p WHERE p.id IN (6, 1526)
$$;
CREATE TEMP TABLE dar3_foer ON COMMIT DROP AS SELECT * FROM pg_temp.dar3_billede();

-- Forudsætninger: rækkerne står præcis som målt 2026-12-20.
DO $i$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.narrative n WHERE n.id = 6 AND n.subjekt_type = 'person' AND n.subjekt_id = 6 AND n.source_id = 1
                    AND length(n.tekst) = 386 AND starts_with(n.tekst, 'Detlef til Lammershagen') AND right(n.tekst, 9) = 'Gift 1673')
     OR NOT EXISTS (SELECT 1 FROM private.narrative_record_publication b JOIN private.source_record r ON r.id = b.source_record_id
                     WHERE b.narrative_id = 6 AND b.status = 'published' AND r.source_id = 1 AND r.record_key = 'I-103')
     OR (SELECT count(*) FROM public.haendelse h WHERE h.narrative_id = 6) <> 7
     OR EXISTS (SELECT 1 FROM public.haendelse h JOIN public.narrative n ON n.id = h.narrative_id
                 WHERE n.id = 6 AND substr(n.tekst, h.span_start + 1, h.span_laengde) IS DISTINCT FROM h.klausul) THEN
    RAISE EXCEPTION 'DAR3_FORUDSAETNING: biografien eller dens hændelser står ikke som målt — intet skrevet';
  END IF;
  IF (SELECT array_agg(f.faktatype ORDER BY f.faktatype) FROM public.fact f WHERE f.subjekt_type = 'person' AND f.subjekt_id = 1526)
       IS DISTINCT FROM ARRAY['begravelse', 'navn']
     OR NOT EXISTS (SELECT 1 FROM public.relation WHERE rolle = 'samme_som' AND subjekt_type = 'person' AND objekt_type = 'person'
                       AND subjekt_id = 1526 AND objekt_id = 662)
     OR NOT EXISTS (SELECT 1 FROM public.narrative WHERE id = 714 AND subjekt_id = 1045 AND source_id = 3
                       AND strpos(tekst, 'Henning Pogwisch til Grünholz (Grønholt) † 1660, bgr. 11 Apr. 1661') > 0)
     OR private.source_pdf_side(3, '28') IS DISTINCT FROM '517' THEN
    RAISE EXCEPTION 'DAR3_FORUDSAETNING: 1526, sammenkoblingen eller bogens tekst står ikke som målt — intet skrevet';
  END IF;
  IF (SELECT count(*) FROM public.person WHERE id IN (6, 1526) AND levende IS FALSE AND privat IS FALSE AND staged IS FALSE) <> 2 THEN
    RAISE EXCEPTION 'DAR3_PORT: personerne er ikke afdøde og offentlige — intet skrevet';
  END IF;
END $i$;

DO $i$
DECLARE v_cs bigint; v_r jsonb; v_hash text;
BEGIN
  v_cs := public.begin_change_set('dataaudit-20261220c', 'dataaudit-20261220c: person 1526 død 1660 (DAA 1939)', 'person', 1526);
  INSERT INTO pg_temp.dar3_saet VALUES (1, v_cs, NULL, 'person 1526 død 1660 (DAA 1939)');
  PERFORM public.red_opret_fakta('person', 1526, 'død', NULL, '1660-01-01', '1660-12-31', NULL, '† 1660', '† 1660', 3, '28', true);

  -- Skriveren åbner selv sit ændringssæt og afviser et fremmed.
  PERFORM set_config('app.change_set_id', '', true);
  v_hash := private.narrative_record_state(6, 1, 'I-103', false) ->> 'state_sha256';
  v_r := public.red_revider_publiceret_person_narrative_record(6, 1, 'I-103',
           (SELECT n.tekst || h.tekst FROM public.narrative n, pg_temp.dar3_hale h WHERE n.id = 6), v_hash);
  INSERT INTO pg_temp.dar3_saet
    SELECT 2, e.change_set_id, e.id, 'person 6 biografien er hel (I-103)' FROM private.narrative_publication_event e
     WHERE e.id = (v_r ->> 'event_id')::uuid;
  PERFORM set_config('app.change_set_id', '', true);
END $i$;

-- Slutkontrol
DO $i$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(format('%s: fik %s', w.nr, e.faktisk), ' | ') INTO v_afvig
    FROM (VALUES (1, 'assertion/INSERT=1 citation/INSERT=1 conclusion/INSERT=1 fact/INSERT=1'), (2, 'narrative/UPDATE=1')) w(nr, aendringer)
    LEFT JOIN pg_temp.dar3_saet s USING (nr)
    CROSS JOIN LATERAL (SELECT string_agg(x.tabel || '/' || x.op || '=' || x.n, ' ' ORDER BY x.tabel, x.op) AS faktisk
                          FROM (SELECT ce.tabel, ce.op, count(*) n FROM public.change_event ce WHERE ce.change_set_id = s.cs GROUP BY 1, 2) x) e
   WHERE e.faktisk IS DISTINCT FROM w.aendringer;
  IF v_afvig IS NOT NULL THEN RAISE EXCEPTION 'DAR3_ANTAL: %', v_afvig; END IF;
  IF (SELECT n.tekst FROM public.narrative n WHERE n.id = 6)
       IS DISTINCT FROM (SELECT (f.raekke ->> 'tekst') || h.tekst FROM pg_temp.dar3_foer f, pg_temp.dar3_hale h WHERE f.tabel = 'narrative')
     OR (SELECT count(*) FROM public.haendelse h JOIN public.narrative n ON n.id = h.narrative_id
          WHERE n.id = 6 AND substr(n.tekst, h.span_start + 1, h.span_laengde) = h.klausul) <> 7
     OR private.narrative_record_state(6, 1, 'I-103', false) ->> 'publication_status' IS DISTINCT FROM 'published' THEN
    RAISE EXCEPTION 'DAR3_KONTROL: biografien er ikke som planen';
  END IF;
  IF (SELECT visning_doed FROM public.person WHERE id = 1526) IS DISTINCT FROM '† 1660'
     OR (SELECT count(*) FROM public.fact f
           JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
           JOIN public.assertion a ON a.id = c.valgt_assertion_id AND a.date_raw = '† 1660'
           JOIN public.citation ci ON ci.assertion_id = a.id AND ci.source_id = 3 AND ci.side = '517' AND ci.citat_tekst = '† 1660'
          WHERE f.subjekt_type = 'person' AND f.subjekt_id = 1526 AND f.faktatype = 'død') <> 1 THEN
    RAISE EXCEPTION 'DAR3_KONTROL: 1526 er ikke som planen';
  END IF;
END $i$;

SELECT s.nr, s.cs AS aendringssaet, s.hvad FROM pg_temp.dar3_saet s ORDER BY s.nr;
