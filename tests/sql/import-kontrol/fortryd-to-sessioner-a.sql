-- 7b L1b PR 3, Task 16b: session A i fortrydelsens to-sessionstest (test-import-fortryd-to-sessioner-fortryd.sh). Opdigtede data.
-- A committer en importopsætning, kører en rigtig aktivering (runde 1), en rigtig skjul igen (runde 2) og en rigtig fortrydelse af hele
-- importen (runde 3) i tre committede transaktioner. Efter hver writer holder A transaktionen åben i to sekunder (med change_set ACCESS
-- EXCLUSIVE, personlåsene, samme_som-advisory'en og fortryd/slet-låsen), mens session B (fortryd-to-sessioner-b.sql) kalder rigtige
-- redaktørwritere. Flagfilerne (miljøvariablen T2S_F) synkroniserer sessionerne. A_OK-linjerne læses af scriptet.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
\ir rygrad-fixture.sql
\ir hjaelpere.sql
\ir person-fixture.sql
\ir fortryd-hjaelpere.sql
\ir aktiver-fixture.sql
\ir fortryd-import-fixture.sql
SELECT pg_temp.ak_scenarie(72,ARRAY['a','b']) AS s \gset
CREATE TABLE public.t2f_ctx(navn text PRIMARY KEY,v jsonb NOT NULL);
INSERT INTO public.t2f_ctx VALUES ('s',:'s'::jsonb);
-- Fire committede personer uden for importen: to samme_som-par, hvis change_sets redaktøren fortryder under A's overgange.
INSERT INTO public.person(id,levende,privat,staged) VALUES (-990951,false,false,false),(-990952,false,false,false),
  (-990953,false,false,false),(-990954,false,false,false),(-990955,false,false,false);
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
SELECT public.red_samme_som(-990951,-990952) IS NOT NULL;
SELECT set_config('app.change_set_id','',true);
SELECT public.red_samme_som(-990953,-990954) IS NOT NULL;
INSERT INTO public.t2f_ctx
SELECT 'cs'||row_number() OVER (ORDER BY cs.id),to_jsonb(cs.id)
  FROM (SELECT DISTINCT ce.change_set_id AS id FROM public.change_event ce
         WHERE ce.tabel='relation' AND ce.efter->>'rolle'='samme_som' AND ce.change_set_id IS NOT NULL) cs;
COMMIT;

-- ===== Runde 1: aktivering (B fortryder et samme_som-sæt, mens A holder importens låse) =====
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
CREATE TEMP TABLE t2s_run(batch uuid,el text);
DO $a$
DECLARE s jsonb:=(SELECT v FROM public.t2f_ctx WHERE navn='s'); v_import uuid:=(s->>'import')::uuid; v_key text; v_auth uuid; v_batch uuid; v_el text; v_payload jsonb;
BEGIN
  v_key:=(SELECT import_key FROM private.creation_import WHERE id=v_import);
  v_el:='import-activate:'||v_key;
  v_auth:=pg_temp.ft_overgang_auth(v_import,'import_activate','t2f-a');
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('t2f-a'),pg_temp.ft_p('t2f-a'));
  PERFORM public.red_apply_reimport_import_activate(v_batch,v_el,v_payload);
  INSERT INTO t2s_run VALUES (v_batch,v_el);
  RAISE NOTICE 'A_WRITER_FAERDIG aktivering';
END $a$;
\set sig `touch "$T2S_F.klar1"`
SELECT pg_sleep(2);
SELECT public.red_finalize_import_batch(batch) IS NOT NULL AS finaliseret FROM t2s_run;
COMMIT;
\set vent `i=0; while [ ! -f "$T2S_F.b1" ] && [ $i -lt 900 ]; do sleep 0.1; i=$((i+1)); done; if [ -f "$T2S_F.b1" ]; then echo ok; else echo timeout; fi`
SELECT CASE WHEN :'vent'='ok' THEN 'A_OK runde 1: session B faerdig' ELSE (1/0)::text END AS b1;

-- ===== Runde 2: skjul igen (uden B) =====
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
DO $a$
DECLARE s jsonb:=(SELECT v FROM public.t2f_ctx WHERE navn='s');
BEGIN
  PERFORM pg_temp.ak_overgang((s->>'import')::uuid,'hide','t2f-h');
END $a$;
COMMIT;

-- ===== Runde 3a (B52b, B44b): en redaktør starter FØR A's writer en personsletning af en FREMMED person og en red_decide_relation_interpretations på
-- importens kilde (kildelåsen, derefter personerne) og holder låsene i to sekunder. A starter først sin fortrydelse, når B holder dem. =====
\set sig `touch "$T2S_F.klarp"`
\set vent `i=0; while [ ! -f "$T2S_F.pre3" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done; if [ -f "$T2S_F.pre3" ]; then echo ok; else echo timeout; fi`
SELECT CASE WHEN :'vent'='ok' THEN 'A_OK runde 3a: B holder personsletningens og fortolkningsbeslutningens laase' ELSE (1/0)::text END AS pre3;

-- ===== Runde 3: fortrydelse af hele importen. B's autorisation og preview (to rigtige redaktører samtidig) oprettes først og committes =====
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
DO $a$
DECLARE s jsonb:=(SELECT v FROM public.t2f_ctx WHERE navn='s'); v_import uuid:=(s->>'import')::uuid; v_p text:=public.red_fortryd_import_preview(v_import)->>'preview_sha256'; v_b uuid;
BEGIN
  v_b:=pg_temp.fo_auth(v_import,'t2f-b',v_p);
  INSERT INTO public.t2f_ctx VALUES ('b',jsonb_build_object('auth',v_b,'m',pg_temp.ft_m('t2f-b'),'p',v_p,
    'el','import-reverse:'||(SELECT import_key FROM private.creation_import WHERE id=v_import)));
END $a$;
COMMIT;
BEGIN;
SELECT set_config('request.jwt.claim.sub',(SELECT id::text FROM public.profiles WHERE rolle='redaktion' ORDER BY id LIMIT 1),true);
DROP TABLE t2s_run;
CREATE TEMP TABLE t2s_run(batch uuid,el text);
DO $a$
DECLARE s jsonb:=(SELECT v FROM public.t2f_ctx WHERE navn='s'); v_import uuid:=(s->>'import')::uuid; v_key text; v_p text:=(SELECT v->>'p' FROM public.t2f_ctx WHERE navn='b');
  v_auth uuid; v_batch uuid; v_el text; v_payload jsonb;
BEGIN
  v_key:=(SELECT import_key FROM private.creation_import WHERE id=v_import);
  v_el:='import-reverse:'||v_key;
  v_auth:=pg_temp.fo_auth(v_import,'t2f-ra',v_p);
  v_payload:=(SELECT authorized_elements->v_el FROM private.reimport_authorization WHERE id=v_auth);
  v_batch:=public.red_begin_import_overgang(v_import,v_auth,pg_temp.ft_m('t2f-ra'),v_p);
  PERFORM public.red_apply_reimport_import_reverse(v_batch,v_el,v_payload);
  INSERT INTO t2s_run VALUES (v_batch,v_el);
  RAISE NOTICE 'A_WRITER_FAERDIG fortryd';
END $a$;
\set sig `touch "$T2S_F.klar3"`
SELECT pg_sleep(2);
SELECT public.red_finalize_import_batch(batch) IS NOT NULL AS finaliseret FROM t2s_run;
COMMIT;
\set vent `i=0; while [ ! -f "$T2S_F.b3" ] && [ $i -lt 900 ]; do sleep 0.1; i=$((i+1)); done; if [ -f "$T2S_F.b3" ]; then echo ok; else echo timeout; fi`
SELECT CASE WHEN :'vent'='ok' THEN 'A_OK runde 3: session B faerdig' ELSE (1/0)::text END AS b3;
SELECT 'A_OK runde 3 effekt: status=' || (SELECT status FROM private.creation_import WHERE id=(SELECT (v->>'import')::uuid FROM public.t2f_ctx WHERE navn='s'))
  || ' personer_vaek=' || NOT EXISTS (SELECT 1 FROM public.person WHERE id IN (SELECT value::bigint FROM public.t2f_ctx,jsonb_each_text(v->'personer') WHERE navn='s')) AS effekt3;
