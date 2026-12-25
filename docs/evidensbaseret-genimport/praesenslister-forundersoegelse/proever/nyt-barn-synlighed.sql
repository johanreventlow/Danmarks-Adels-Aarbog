-- Prøve til tillægget (#883), N6: hvad et nyt, levende barn ændrer for en gæst. Kun opdigtede data; rulles tilbage. Kræver writer-kontrakt 2.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
\ir ../../../../tests/sql/fixtures/relation-5b.sql
\ir ../../../../tests/sql/fixtures/relation-2a.sql
\ir ../../../../tests/sql/fixtures/relation-child.sql
CREATE OR REPLACE FUNCTION pg_temp.fc_bind(p_src bigint,p_iid uuid,p_fam bigint,p_actor uuid) RETURNS text LANGUAGE plpgsql AS $$
DECLARE items jsonb:=jsonb_build_array(jsonb_build_object('interpretation_id',p_iid::text,'family_id',p_fam)); pv jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
  SET LOCAL ROLE authenticated;
  pv:=red_preview_relation_promotions(p_src,items);
  IF NOT (pv->'items'->0->>'eligible')::boolean THEN RESET ROLE; RETURN pv->'items'->0->>'reason_code'; END IF;
  PERFORM red_promote_relation_interpretations_batch(p_src,items,pv->>'preview_sha256');
  RESET ROLE;
  RETURN 'BOUND';
END $$;
-- Som anon uden uid (gæst; redaktøren ser også familier med levende, jf. test-family-sources.sql). Uid'en sættes tilbage.
CREATE OR REPLACE FUNCTION pg_temp.fc_boern(p_fam bigint) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE n integer; v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true);
  SET LOCAL ROLE anon;
  SELECT count(*) INTO n FROM public.public_family_sources(ARRAY[p_fam]) s WHERE s.slags='boern' AND s.counterpart_person_id=-5701;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',v_for,true);
  RETURN n;
END $$;
-- Afgjort og publiceret flok: returnerer {fam, iid}.
CREATE OR REPLACE FUNCTION pg_temp.fc_decided(p_actor uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE f jsonb; k uuid; v_iid uuid;
BEGIN
  PERFORM pg_temp.f5b_actor(p_actor);
  f:=pg_temp.fc_setup('3 sønner: Andet slægtled, V, nr. 2-4',p_actor);
  k:=(f->'claim'->>'key')::uuid;
  PERFORM pg_temp.f2a_publish(-5701,f->'source',f->'post',-5701,p_actor,'Ole Alfa. 3 sønner: Andet slægtled, V, nr. 2-4');
  SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
  IF pg_temp.fc_decide(k,1,'same',NULL,pg_temp.fc_ctx(),p_actor)<>'OK' THEN RAISE EXCEPTION 'RELATION_CHILD_TEST_FAILED: afgør'; END IF;
  SELECT id INTO v_iid FROM private.interpretation_current WHERE interpretation_key=k;
  RETURN jsonb_build_object('fam',(f->>'family')::bigint,'iid',v_iid);
END $$;
CREATE FUNCTION pg_temp.gaest(p_fam bigint[]) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_o boolean:=(SELECT bool_and(family_offentlig(id)) FROM unnest(p_fam) id); r text; v_for text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
BEGIN
  PERFORM set_config('request.jwt.claim.sub','',true); SET LOCAL ROLE anon;
  SELECT format('familie=%s medlemsrækker=%s i_public_slaegt_familier=%s offentlig=%s kilder=%s',
    (SELECT count(*) FROM family WHERE id=ANY(p_fam)),
    (SELECT string_agg(rolle||':'||person_id,',' ORDER BY person_id DESC) FROM family_member WHERE family_id=ANY(p_fam)),
    (SELECT count(*) FROM jsonb_array_elements(public_slaegt_familier()->'familiemedlemmer') m WHERE (m->>'family_id')::bigint=ANY(p_fam)),
    v_o,
    (SELECT count(*) FROM public_family_sources(p_fam))) INTO r;
  RESET ROLE; PERFORM set_config('request.jwt.claim.sub',v_for,true); RETURN r;
END $$;
DO $x$
DECLARE a uuid:='11000000-0000-0000-0000-0000002b3001'; d jsonb; f bigint; i uuid; ny bigint;
BEGIN
  d:=pg_temp.fc_decided(a); f:=(d->>'fam')::bigint; i:=(d->>'iid')::uuid;
  RAISE NOTICE 'binding: %',pg_temp.fc_bind(-5701,i,f,a);
  RAISE NOTICE '0 før: % | floruit %',pg_temp.gaest(ARRAY[f]),(SELECT visning_floruit FROM person WHERE id=-5701);
  BEGIN
    INSERT INTO person(id,levende,privat,status,koen) VALUES (-5720,true,true,'2b3','mand');
    INSERT INTO family_member(family_id,person_id,rolle) VALUES (f,-5720,'barn');
    RAISE NOTICE '1 levende barn i samme familie: %',pg_temp.gaest(ARRAY[f]);
    RAISE NOTICE '1 regel ok=% brud=%',private.relation_child_rule(i)->>'ok',private.relation_child_rule(i)->'brud';
    RAISE NOTICE '1 genbinding: %',pg_temp.fc_bind(-5701,i,f,a);
    UPDATE person SET levende=false,privat=false WHERE id=-5720;
    RAISE NOTICE '1 barnet senere død og ikke privat: %',pg_temp.gaest(ARRAY[f]);
    RAISE EXCEPTION 'tilbage';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'tilbage' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO person(id,levende,privat,status,koen) VALUES (-5721,true,true,'2b3','mand');
    INSERT INTO family(type) VALUES ('vielse') RETURNING id INTO ny;
    INSERT INTO family_member(family_id,person_id,rolle,ordinal) VALUES (ny,-5701,'partner',2),(ny,-5721,'barn',NULL);
    RAISE NOTICE '2 levende barn i nyt ægteskab, gammel familie: %',pg_temp.gaest(ARRAY[f]);
    RAISE NOTICE '2 ny familie: %',pg_temp.gaest(ARRAY[ny]);
    RAISE NOTICE '2 regel ok=% brud=%; genbinding: %',private.relation_child_rule(i)->>'ok',private.relation_child_rule(i)->'brud',pg_temp.fc_bind(-5701,i,f,a);
    RAISE EXCEPTION 'tilbage';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'tilbage' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO person(id,levende,privat,status,koen,staged) VALUES (-5722,false,false,'2b3','mand',true);
    INSERT INTO family_member(family_id,person_id,rolle) VALUES (f,-5722,'barn');
    RAISE NOTICE '3 forberedt (staged) barn i kendt familie før udgivelse: %',pg_temp.gaest(ARRAY[f]);
    RAISE EXCEPTION 'tilbage';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'tilbage' THEN RAISE; END IF; END;
END $x$;
ROLLBACK;
