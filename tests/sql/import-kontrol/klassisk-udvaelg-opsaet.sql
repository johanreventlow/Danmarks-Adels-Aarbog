-- Opdigtet fixture til udvælgertesten for ældre udgaver (test-ny-udgave-udvaelg.py): scenariet fra klassisk-ende-fixture.sql på tre trin.
-- COMMITter som udvaelg-opsaet.sql, fordi udvælgerne kører i egne forbindelser; kør kun i en kopi af engangsbasen.
--   godkendelse  poster, forslag og overskrifter, ikke godkendt     forud  godkendt, ingen personer endnu
--   kaede        personer og ægtefæller oprettet, familierne mangler
--   samme        to poster er godkendt som samme person og oprettet; samme_skrevet: forbindelsen er skrevet; samme_fjernet: og fjernet igen
-- `forventet` er de payloads, skriverne godtager i gruppen ende_til_ende.
BEGIN;
\ir fortryd-alt.sql
\ir klassisk-fixture.sql
\ir klassisk-ende-fixture.sql
CREATE TABLE public.klassisk_udvaelg_test(navn text PRIMARY KEY, import_id uuid NOT NULL, profil text NOT NULL, scenarie jsonb NOT NULL, forventet jsonb NOT NULL);
DO $$
DECLARE s jsonb; v_imp uuid; v_f jsonb; v_poster text[]:=ARRAY['et-g1','et-g2','et-f','et-4a','et-4b','et-d','et-e','et-c']; v_l jsonb;
BEGIN
  PERFORM pg_temp.kl_brug_profil('{"doedsregel_version":2,"kan_leve":true,"uafklarede_forslag":true,"mor_af_overskrift":true}');
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form,vielsesform) VALUES ('et-klassisk',-990061,'{"relation.marriage":"v3"}','raw','klassisk');
  INSERT INTO public.person(id,levende,privat,staged) VALUES (-990821,false,false,false);
  s:=pg_temp.et_scenarie(921);
  INSERT INTO public.klassisk_udvaelg_test VALUES ('godkendelse',(s->>'import')::uuid,(pg_temp.rygrad_profil()).profile_id,s,'{}');
  FOR i IN 922..923 LOOP
    s:=pg_temp.et_scenarie(i); v_imp:=(s->>'import')::uuid;
    s:=jsonb_set(s,'{payload,dispositioner}',pg_temp.et_dispositioner(s));
    PERFORM pg_temp.rygrad_godkend(v_imp,'et-godkend-'||i,s->'payload'); PERFORM pg_temp.fm_s3_flyt(s);
    v_l:=pg_temp.pf_payload(s,'et-l','{"art":"stamtavle"}',jsonb_build_object('basis','kort','noegle',s#>>'{records,et-l,key}','valg','kan_leve'));
    IF i=922 THEN
      v_f:=(SELECT jsonb_agg(pg_temp.pf_payload(s,n)) FROM unnest(v_poster) n)||jsonb_build_array(v_l);
    ELSE
      PERFORM pg_temp.fk_personer(s,'et-s5-'||i,v_poster); PERFORM pg_temp.kl_opret(s,'et-l','kan_leve');
      PERFORM pg_temp.ag_koer(v_imp,'spouse_create','et-s6-'||i,jsonb_build_array(pg_temp.ag_create(s,'et-f#1'),pg_temp.ag_create(s,'et-f#2'),pg_temp.ag_create(s,'et-4b#1')));
      v_f:=(SELECT jsonb_agg(pg_temp.kl_familie(s,foraelder,ordinal,boern,klausul,partner)) FROM (VALUES
        ('et-g1',0,ARRAY['et-g2'],1,NULL),('et-g2',0,ARRAY['et-f'],1,NULL),('et-f',1,ARRAY['et-4a'],2,'et-f#1'),('et-f',2,ARRAY['et-4b'],2,'et-f#2'),
        ('et-4b',1,'{}'::text[],NULL,'et-4b#1'),('et-d',0,ARRAY['et-c'],1,NULL),('et-c',0,ARRAY['et-l'],1,NULL)) t(foraelder,ordinal,boern,klausul,partner));
    END IF;
    INSERT INTO public.klassisk_udvaelg_test VALUES (CASE i WHEN 922 THEN 'forud' ELSE 'kaede' END,v_imp,(pg_temp.rygrad_profil()).profile_id,s,v_f);
  END LOOP;
  FOR i IN 931..933 LOOP
    s:=pg_temp.kl_scenarie(i,jsonb_build_array(pg_temp.ss_post('kl-a'),pg_temp.ss_post('kl-b'),pg_temp.ss_post('kl-c')),'{}',NULL,'[{"post":"kl-b","maal":"kl-a"}]');
    PERFORM pg_temp.kl_opret(s,p,'regel') FROM unnest(ARRAY['kl-a','kl-b','kl-c']) p;
    IF i>931 THEN v_l:=pg_temp.kl_samme(s,'kl-b','ss-udvaelg-'||i); END IF;
    IF i=933 THEN PERFORM public.red_fjern_samme_som((v_l#>>'{kvitteringer,0,relation_id}')::bigint); PERFORM set_config('app.change_set_id','',true); END IF;
    INSERT INTO public.klassisk_udvaelg_test VALUES ((ARRAY['samme','samme_skrevet','samme_fjernet'])[i-930],(s->>'import')::uuid,(pg_temp.rygrad_profil()).profile_id,s,
      jsonb_build_array(jsonb_build_object('record_key',s#>>'{records,kl-b,key}','source_id',-990061)));
  END LOOP;
END $$;
COMMIT;
