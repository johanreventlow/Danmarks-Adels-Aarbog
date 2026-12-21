-- 7b L1b PR 3, Task 15b (fix 1, N4/I2): session A i to-sessionstesten (test-import-fortryd-to-sessioner.sh). Opdigtede data.
-- A COMMITTER en importopsætning (staged personer med kladde-narrativer), COMMITTER derefter en rigtig aktivering og en rigtig skjul igen gennem
-- writerne. Hver gang A har kørt writeren, holder den transaktionen åben i to sekunder (med change_set ACCESS EXCLUSIVE, personlåsene og
-- samme_som-advisory'en), mens session B (to-sessioner-b.sql) kalder rigtige redaktørwritere på importens personer og records. Flagfilerne
-- (miljøvariablen T2S_F) synkroniserer de to sessioner. A_OK-linjerne læses af scriptet.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
\ir rygrad-fixture.sql
\ir hjaelpere.sql
\ir person-fixture.sql
\ir fortryd-hjaelpere.sql
\ir aktiver-fixture.sql
SELECT pg_temp.ak_scenarie(71,ARRAY['a','b']) AS s \gset
CREATE TEMP TABLE t2s_ctx AS SELECT :'s'::jsonb AS s;
-- En committet person uden for importen (samme_som-mål for redaktøren).
INSERT INTO public.person(id,levende,privat,staged) VALUES (-990951,false,false,false);
COMMIT;

-- ===== Runde 1: aktivering =====
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
CREATE TEMP TABLE t2s_run(batch uuid,el text);
DO $a$
DECLARE s jsonb:=(SELECT s FROM t2s_ctx); v_import uuid:=(s->>'import')::uuid; v_key text; v_auth uuid; v_batch uuid; v_el text; v_payload jsonb; v_r jsonb;
BEGIN
  v_key:=(SELECT import_key FROM private.creation_import WHERE id=v_import);
  v_el:='import-activate:'||v_key;
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_activate','t2s-a');
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('t2s-a'),pg_temp.ft_p('t2s-a'));
  v_r:=public.red_apply_reimport_import_activate(v_batch,v_el,v_payload);
  INSERT INTO t2s_run VALUES (v_batch,v_el);
  RAISE NOTICE 'A_WRITER_FAERDIG aktivering % personer, % narrativer',v_r->>'personer',jsonb_array_length(v_r->'narrativer');
END $a$;
\set sig `touch "$T2S_F.klar1"`
SELECT pg_sleep(2);
SELECT public.red_finalize_import_batch(batch) IS NOT NULL AS finaliseret FROM t2s_run;
COMMIT;
\set vent `i=0; while [ ! -f "$T2S_F.b1" ] && [ $i -lt 900 ]; do sleep 0.1; i=$((i+1)); done; if [ -f "$T2S_F.b1" ]; then echo ok; else echo timeout; fi`
SELECT CASE WHEN :'vent'='ok' THEN 'A_OK runde 1: session B faerdig' ELSE (1/0)::text END AS b1;
-- Effekterne efter runde 1 (som ejer): importen er publiceret, B's koen og samme_som-link står.
SELECT 'A_OK runde 1 effekt: status=' || (SELECT status FROM private.creation_import WHERE id=(SELECT (s->>'import')::uuid FROM t2s_ctx))
  || ' koen_a=' || coalesce((SELECT koen FROM public.person WHERE id=(SELECT (s#>>'{personer,a}')::bigint FROM t2s_ctx)),'-')
  || ' samme_som=' || (SELECT count(*) FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
        AND ((subjekt_id=(SELECT (s#>>'{personer,b}')::bigint FROM t2s_ctx) AND objekt_id=-990951) OR (objekt_id=(SELECT (s#>>'{personer,b}')::bigint FROM t2s_ctx) AND subjekt_id=-990951)))
  || ' staged_a=' || (SELECT staged FROM public.person WHERE id=(SELECT (s#>>'{personer,a}')::bigint FROM t2s_ctx)) AS effekt1;

-- ===== Runde 2: skjul igen =====
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
DROP TABLE t2s_run;
CREATE TEMP TABLE t2s_run(batch uuid,el text);
DO $a$
DECLARE s jsonb:=(SELECT s FROM t2s_ctx); v_import uuid:=(s->>'import')::uuid; v_key text; v_auth uuid; v_batch uuid; v_el text; v_payload jsonb; v_r jsonb;
BEGIN
  v_key:=(SELECT import_key FROM private.creation_import WHERE id=v_import);
  v_el:='import-hide:'||v_key;
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_hide','t2s-h');
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('t2s-h'),pg_temp.ft_p('t2s-h'));
  v_r:=public.red_apply_reimport_import_hide(v_batch,v_el,v_payload);
  INSERT INTO t2s_run VALUES (v_batch,v_el);
  RAISE NOTICE 'A_WRITER_FAERDIG skjul % personer, % narrativer',v_r->>'personer',jsonb_array_length(v_r->'narrativer');
END $a$;
\set sig `touch "$T2S_F.klar2"`
SELECT pg_sleep(2);
SELECT public.red_finalize_import_batch(batch) IS NOT NULL AS finaliseret FROM t2s_run;
COMMIT;
\set vent `i=0; while [ ! -f "$T2S_F.b2" ] && [ $i -lt 900 ]; do sleep 0.1; i=$((i+1)); done; if [ -f "$T2S_F.b2" ]; then echo ok; else echo timeout; fi`
SELECT CASE WHEN :'vent'='ok' THEN 'A_OK runde 2: session B faerdig' ELSE (1/0)::text END AS b2;
SELECT 'A_OK runde 2 effekt: status=' || (SELECT status FROM private.creation_import WHERE id=(SELECT (s->>'import')::uuid FROM t2s_ctx))
  || ' koen_a=' || coalesce((SELECT koen FROM public.person WHERE id=(SELECT (s#>>'{personer,a}')::bigint FROM t2s_ctx)),'-')
  || ' staged_a=' || (SELECT staged FROM public.person WHERE id=(SELECT (s#>>'{personer,a}')::bigint FROM t2s_ctx))
  || ' staged_alle=' || (SELECT bool_and(staged) FROM public.person WHERE id IN (SELECT (value)::bigint FROM t2s_ctx, jsonb_each_text(s->'personer'))) AS effekt2;

-- ===== Runde 3: aktivering igen (B46), mens en narrativ-writer på importens record kører alene mod den =====
-- (En narrativ-writer og red_samme_som/red_set_privat på SAMME person deadlocker i dag uafhængigt af importen: red_samme_som låser personen (lock_identity_people, schema.sql ca. 10895) før change_set (begin_change_set, ca. 10917), mens narrativ-writeren tager change_set ACCESS EXCLUSIVE (ca. 19281) før personen (ca. 19284). Det er en eksisterende redaktør-mod-redaktør-cyklus, ikke R37B-6; derfor kører narrativ-writeren i sin egen runde.)
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
DROP TABLE t2s_run;
CREATE TEMP TABLE t2s_run(batch uuid,el text);
DO $a$
DECLARE s jsonb:=(SELECT s FROM t2s_ctx); v_import uuid:=(s->>'import')::uuid; v_key text; v_auth uuid; v_batch uuid; v_el text; v_payload jsonb; v_r jsonb;
BEGIN
  v_key:=(SELECT import_key FROM private.creation_import WHERE id=v_import);
  v_el:='import-activate:'||v_key;
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_activate','t2s-a2');
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('t2s-a2'),pg_temp.ft_p('t2s-a2'));
  v_r:=public.red_apply_reimport_import_activate(v_batch,v_el,v_payload);
  INSERT INTO t2s_run VALUES (v_batch,v_el);
  RAISE NOTICE 'A_WRITER_FAERDIG genaktivering % personer, % narrativer',v_r->>'personer',jsonb_array_length(v_r->'narrativer');
END $a$;
\set sig `touch "$T2S_F.klar3"`
SELECT pg_sleep(2);
SELECT public.red_finalize_import_batch(batch) IS NOT NULL AS finaliseret FROM t2s_run;
COMMIT;
\set vent `i=0; while [ ! -f "$T2S_F.b3" ] && [ $i -lt 900 ]; do sleep 0.1; i=$((i+1)); done; if [ -f "$T2S_F.b3" ]; then echo ok; else echo timeout; fi`
SELECT CASE WHEN :'vent'='ok' THEN 'A_OK runde 3: session B faerdig' ELSE (1/0)::text END AS b3;
SELECT 'A_OK runde 3 effekt: status=' || (SELECT status FROM private.creation_import WHERE id=(SELECT (s->>'import')::uuid FROM t2s_ctx))
  || ' staged_a=' || (SELECT staged FROM public.person WHERE id=(SELECT (s#>>'{personer,a}')::bigint FROM t2s_ctx)) AS effekt3;
