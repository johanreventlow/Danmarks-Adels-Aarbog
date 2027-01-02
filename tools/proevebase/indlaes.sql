-- Lægger data.sql (lav_data.py) i en tom engangsbase med schema.sql og db-rls.sql, og regner de afledte felter ud med databasens egne funktioner.
-- psql -v data=<fil>. Kun en lokal prøvebase; alt er opdigtet.
\set ON_ERROR_STOP on
SET client_min_messages=warning;
-- Som Supabase: brugeren læses af nøglen. Prøvernes udgave i evidence-promotion-bootstrap.sql kender kun den gamle indstilling.
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT coalesce(nullif(current_setting('request.jwt.claim.sub',true),''),nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub')::uuid $$;
GRANT USAGE ON SCHEMA public,auth TO anon,authenticated;
GRANT SELECT ON public.red_foraeldre_konflikt TO authenticated;
-- Prods tidsgrænser, så en langsom forespørgsel fejler her, som den ville dér.
ALTER ROLE anon SET statement_timeout='3s'; ALTER ROLE authenticated SET statement_timeout='8s';
SELECT format('ALTER DATABASE %I SET jit=off',current_database()) \gexec

BEGIN;
-- Uden triggere (ændringslog, løbende genberegning); kun ejerforholdets periode skal læses, mens rækkerne kommer ind.
ALTER TABLE relation ENABLE ALWAYS TRIGGER trg_relation_periode;
SET LOCAL session_replication_role=replica;
DELETE FROM conclusion; DELETE FROM assertion; DELETE FROM relation; DELETE FROM media; DELETE FROM coat_of_arms; DELETE FROM fact; DELETE FROM lineage; DELETE FROM slaegt;
\i :data
INSERT INTO auth.users(id,email) VALUES ('00000000-0000-4000-8000-000000000001','redaktoer@proeve.invalid');
INSERT INTO profiles(id,rolle,email) VALUES ('00000000-0000-4000-8000-000000000001','redaktion','redaktoer@proeve.invalid');
-- Biografierne udgives som i prod (narrativkontrakt 2): hver tekst har en udgivelse og en hændelse med teksten.
UPDATE private.narrative_record_contract SET version=2;
INSERT INTO change_set(id,operation) VALUES (1,'proevebase') ON CONFLICT DO NOTHING;
INSERT INTO private.narrative_legacy_publication(legacy_publication_ref,narrative_id,source_id,baseline_state,baseline_sha256,status)
  SELECT md5('n'||id)::uuid,id,source_id,'{}',repeat('0',64),'grandfathered_publication' FROM narrative WHERE subjekt_type='person';
UPDATE private.narrative_legacy_publication l SET baseline_state=s.t,baseline_sha256=encode(extensions.digest(s.t::text,'sha256'),'hex'),latest_event_id=md5('e'||l.narrative_id)::uuid
  FROM (SELECT legacy_publication_ref AS ref,private.narrative_legacy_publication_state(legacy_publication_ref) AS t FROM private.narrative_legacy_publication) s WHERE s.ref=l.legacy_publication_ref;
INSERT INTO private.narrative_publication_event(id,change_set_id,stream_ref,stream_version,event_type,narrative_id,source_id,legacy_publication_ref,decision_basis,
    before_state,after_state,before_state_sha256,after_state_sha256,decided_by_name)
  SELECT latest_event_id,1,legacy_publication_ref,1,'baseline',narrative_id,source_id,legacy_publication_ref,'proevebase',baseline_state,baseline_state,baseline_sha256,baseline_sha256,'proevebase'
    FROM private.narrative_legacy_publication;
SELECT count(regen_person_visning(id)) AS personer_med_visning FROM person;
ALTER TABLE relation ENABLE TRIGGER trg_relation_periode;
COMMIT;

-- Indlæsningen sprang databasens egne kontroller over. Her ses efter, at hver fremmednøgle peger på noget, og tællerne sættes efter de sidste numre.
DO $$ DECLARE c record; n bigint; BEGIN
  FOR c IN SELECT k.conrelid::regclass t,k.confrelid::regclass m,a.attname k,b.attname mk FROM pg_constraint k
             JOIN pg_attribute a ON a.attrelid=k.conrelid AND a.attnum=k.conkey[1] JOIN pg_attribute b ON b.attrelid=k.confrelid AND b.attnum=k.confkey[1]
            WHERE k.contype='f' AND cardinality(k.conkey)=1 AND k.connamespace IN ('public'::regnamespace,'private'::regnamespace) LOOP
    EXECUTE format('SELECT count(*) FROM %s x WHERE x.%I IS NOT NULL AND NOT EXISTS (SELECT 1 FROM %s y WHERE y.%I=x.%I)',c.t,c.k,c.m,c.mk,c.k) INTO n;
    IF n>0 THEN RAISE EXCEPTION 'PROEVEBASE_FREMMEDNOEGLE: % rækker i %.% peger på intet',n,c.t,c.k; END IF;
  END LOOP;
  FOR c IN SELECT table_name t FROM information_schema.columns WHERE table_schema='public' AND column_name='id' AND is_identity='YES' LOOP
    EXECUTE format('SELECT setval(pg_get_serial_sequence(%L,''id''),greatest((SELECT max(id) FROM public.%I),1))','public.'||quote_ident(c.t),c.t);
  END LOOP;
END $$;
SELECT private.koordinat_genopbyg() AS slaegtled;
ANALYZE;
