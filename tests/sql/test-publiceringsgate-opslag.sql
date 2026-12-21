-- #422 vej 1: placement-viewene (private.source_record_placement_current og private.source_persona_placement_current)
-- skal give samme rækker som den gamle DISTINCT ON-form. Fixtures er opdigtede og indsættes uden triggere og
-- fremmednøgler (session_replication_role=replica, kun i denne transaktion), fordi testen kun handler om viewenes
-- valg af seneste beslutning; CHECK-begrænsningerne gælder stadig. Alt rulles tilbage.
-- Kør: psql -X -v ON_ERROR_STOP=1 -d <testbase> -f tests/sql/test-publiceringsgate-opslag.sql
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL session_replication_role = replica;

-- P1: v1 accepted, v2 rejected, v3 accepted. P2: kun v1 accepted. P3: v1 accepted, v2 superseded.
-- Persona-placement Q3 på P3 med v1 accepted. Q1 på P1 med v1 accepted, v2 rejected. Q2 på P2 med v1 accepted.
INSERT INTO private.source_record_placement(id,source_record_id,scheme_entry_id,header_observation_id) VALUES
  ('a7000000-0000-0000-0000-000000000001','a7000000-0000-0000-0000-0000000000a1',-1,'a7000000-0000-0000-0000-0000000000b1'),
  ('a7000000-0000-0000-0000-000000000002','a7000000-0000-0000-0000-0000000000a2',-1,'a7000000-0000-0000-0000-0000000000b1'),
  ('a7000000-0000-0000-0000-000000000003','a7000000-0000-0000-0000-0000000000a3',-1,'a7000000-0000-0000-0000-0000000000b1');
INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name) VALUES
  ('a7000000-0000-0000-0000-000000000001',1,'accepted','{"t":1}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000001',2,'rejected','{"t":2}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000001',3,'accepted','{"t":3}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000002',1,'accepted','{"t":1}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000003',1,'accepted','{"t":1}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000003',2,'superseded','{"t":2}','ingest','test');
INSERT INTO private.source_persona_placement(id,source_persona_id,record_placement_id,placement_role,basis_observation_id) VALUES
  ('a7000000-0000-0000-0000-000000000011','a7000000-0000-0000-0000-0000000000c1','a7000000-0000-0000-0000-000000000001','principal_member','a7000000-0000-0000-0000-0000000000b1'),
  ('a7000000-0000-0000-0000-000000000012','a7000000-0000-0000-0000-0000000000c2','a7000000-0000-0000-0000-000000000002','principal_member','a7000000-0000-0000-0000-0000000000b1'),
  ('a7000000-0000-0000-0000-000000000013','a7000000-0000-0000-0000-0000000000c3','a7000000-0000-0000-0000-000000000003','principal_member','a7000000-0000-0000-0000-0000000000b1');
INSERT INTO private.source_persona_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name) VALUES
  ('a7000000-0000-0000-0000-000000000011',1,'accepted','{"t":1}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000011',2,'rejected','{"t":2}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000012',1,'accepted','{"t":1}','ingest','test'),
  ('a7000000-0000-0000-0000-000000000013',1,'accepted','{"t":1}','ingest','test');
SET LOCAL session_replication_role = origin;

DO $t$
DECLARE v text;
BEGIN
  -- Seneste beslutning vælges uanset status (statusfiltret ligger hos brugerne af viewet).
  SELECT string_agg(id::text||':'||version||':'||decision_status||':'||(evidence->>'t'),' ' ORDER BY id) INTO v
    FROM private.source_record_placement_current WHERE id::text LIKE 'a7000000-%';
  IF v IS DISTINCT FROM 'a7000000-0000-0000-0000-000000000001:3:accepted:3 a7000000-0000-0000-0000-000000000002:1:accepted:1 a7000000-0000-0000-0000-000000000003:2:superseded:2' THEN
    RAISE EXCEPTION 'FEJL record-placement: %',v;
  END IF;
  SELECT string_agg(id::text||':'||version||':'||decision_status,' ' ORDER BY id) INTO v
    FROM private.source_persona_placement_current WHERE id::text LIKE 'a7000000-%';
  IF v IS DISTINCT FROM 'a7000000-0000-0000-0000-000000000011:2:rejected a7000000-0000-0000-0000-000000000012:1:accepted a7000000-0000-0000-0000-000000000013:1:accepted' THEN
    RAISE EXCEPTION 'FEJL persona-placement: %',v;
  END IF;
  -- Identitets-joinen fra narrative_publication_state (begge accepted): Q2 på P2 (begge accepted) giver præcis én
  -- række; P3's seneste er superseded og Q1's seneste rejected → ingen række for dem.
  SELECT string_agg(pp.id::text,' ' ORDER BY pp.id) INTO v
    FROM private.source_persona_placement_current pp
    JOIN private.source_record_placement_current rp ON rp.id=pp.record_placement_id
   WHERE rp.id::text LIKE 'a7000000-%' AND rp.decision_status='accepted' AND pp.decision_status='accepted';
  IF v IS DISTINCT FROM 'a7000000-0000-0000-0000-000000000012' THEN
    RAISE EXCEPTION 'FEJL identitets-joinen: forventet kun Q2 (a7000000-…012), fik %',v;
  END IF;
END $t$;

-- Plan-form (#422 vej 1): opslagene, som narrative_publication_state laver (record-placement pr. source_record_id,
-- persona-placement pr. record_placement_id), skal bruge LATERAL … LIMIT 1 (en Limit-node) og ikke DISTINCT ON over
-- hele beslutningstabellen (en Unique-node). Strukturelt, så resultatet ikke afhænger af tabellernes størrelse.
-- (Et filter på id alene skelner ikke: Postgres gør DISTINCT ON med konstant nøgle til Limit.)
DO $plan$
DECLARE v_plan text; r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('private.source_record_placement_current','source_record_id','a7000000-0000-0000-0000-0000000000a1'),
      ('private.source_persona_placement_current','record_placement_id','a7000000-0000-0000-0000-000000000001')) t(v,k,x) LOOP
    EXECUTE format('EXPLAIN (FORMAT JSON) SELECT * FROM %s WHERE %I=%L', r.v, r.k, r.x) INTO v_plan;
    IF v_plan NOT LIKE '%"Node Type": "Limit"%' OR v_plan LIKE '%"Node Type": "Unique"%' THEN
      RAISE EXCEPTION 'FEJL plan for %: forventet Limit og ingen Unique', r.v;
    END IF;
  END LOOP;
END $plan$;

ROLLBACK;
\echo OK test-publiceringsgate-opslag
