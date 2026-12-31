-- Opdigtede tillæg til importprogrammets prøver (#883 opgave 11a). Køres som gruppen `program` i test-tillaeg-kerne.sql, der har fixturhjælperne, og
-- COMMITter: programmet kører i sine egne forbindelser. tests/sql/test-tillaeg-program.sh kører filen i en kopi, hvor kilden -990061 har et positivt id,
-- som programmet kræver. Alle navne, datoer og steder er opdigtede.
-- `lille`: alle trin og alle slags mål. P1 og P2 er gift og kan ses. P3 (gift med P4) er nulevende. P5 og P6 er gift og kan ses, men deres barn er
-- nulevende. P8 og P9 er som P5 og P6, men ingen ved, om deres barn lever. `stor`: 137 personer med 750 erhverv og 50 vielser i en base med lige så mange rækker som den rigtige.
-- `grund` og `grundny`: en vielse og en skilsmisse på den familie, grundlaget selv har skrevet, med grundlagets egen binding som bevis; `grund` tager
-- forslagene fra grundlaget, `grundny` har ny bogtekst og egne forslag.
-- `lille` og `stor` bruger hver to profiler, og public.program_proeve(navn, import_id, ark) har arket uden de felter, der først kendes bagefter.
CREATE TABLE public.program_proeve(navn text PRIMARY KEY, import_id uuid NOT NULL, ark jsonb NOT NULL);
REVOKE ALL ON public.program_proeve FROM PUBLIC,anon,authenticated;
CREATE TEMP TABLE pg_kort(imp text NOT NULL, nr integer PRIMARY KEY, person_id bigint NOT NULL);
CREATE TEMP TABLE pg_plan(navn text PRIMARY KEY, imp text NOT NULL, fact_id bigint, familie bigint, sted bigint, partner integer, visning boolean NOT NULL DEFAULT false,
  bevis text NOT NULL DEFAULT 'persona' CHECK (bevis IN ('persona','familiebinding')));

CREATE FUNCTION pg_temp.pp_import(p_import text,p_praedikater text[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v jsonb:=pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',p_praedikater));
BEGIN
  PERFORM pg_temp.ar_profil(p_import||'-a',-990061,v),pg_temp.ar_profil(p_import||'-b',-990061,v);
  PERFORM pg_temp.ar_import(p_import,p_import||'-a',p_import||'-b');
END $$;
-- En post pr. person og en ny persona, som importen selv opretter; tillæggets persontrin kobler den. Som tr_koblinger i gruppen fortryd.
CREATE FUNCTION pg_temp.pp_kort(p_import text,p_fra integer,p_personer bigint[]) RETURNS void LANGUAGE plpgsql AS $$
DECLARE b uuid; n integer; v_post jsonb; v_persona uuid;
BEGIN
  FOR n IN 1..cardinality(p_personer) LOOP
    INSERT INTO tf_poster VALUES (p_fra+n-1,p_personer[n],pg_temp.accept_post(p_fra+n-1));
    INSERT INTO pg_kort VALUES (p_import,p_fra+n-1,p_personer[n]);
  END LOOP;
  b:=pg_temp.tg_aabn(pg_temp.tf_id(p_import),'{}',p_import||'-personaer-'||p_fra,'source_evidence');
  FOR n IN p_fra..p_fra+cardinality(p_personer)-1 LOOP
    SELECT post INTO STRICT v_post FROM tf_poster WHERE nr=n;
    INSERT INTO private.source_persona(source_id,persona_key,created_run_id)
      VALUES (-990061,'pp-kort-'||n,(v_post->>'run')::uuid) RETURNING id INTO v_persona;
    INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
      SELECT v_persona,m.mention_id,'primary',1 FROM private.source_persona_mention m WHERE m.persona_id=(v_post->>'principal')::uuid;
    UPDATE tf_poster SET post=post||jsonb_build_object('principal',v_persona) WHERE nr=n;
  END LOOP;
  PERFORM public.red_finalize_import_batch(b);
END $$;
-- Den anden part i den vielsesbinding, grundlaget har på forslagets familie: det, beviset »familiebinding« skal pege på.
CREATE FUNCTION pg_temp.pp_binding(p_familie bigint,p_person bigint) RETURNS TABLE(promotion_id uuid,persona_id uuid,persona_key text,person_id bigint) LANGUAGE sql STABLE AS $$
  SELECT b.id,s.id,s.persona_key,(x->>'canonical_person_id')::bigint FROM private.interpretation_promotion b
    CROSS JOIN LATERAL jsonb_array_elements(private.relation_binding_state(b.interpretation_id)->'parties') x JOIN private.source_persona s ON s.id=(x->>'source_persona_id')::uuid
  WHERE b.target_type='family' AND b.target_id=p_familie AND b.rule_key='relation-marriage-v1' AND x->'canonical_person_id'<>to_jsonb(p_person)
$$;
-- Arket: alt undtagen summerne over tilstanden, som regnes, når fixturen er gemt.
CREATE FUNCTION pg_temp.pp_ark(p_import text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i private.creation_import%ROWTYPE; v_maal jsonb;
BEGIN
  SELECT * INTO STRICT i FROM private.creation_import WHERE import_key=p_import;
  v_maal:=jsonb_build_object(
    'personer',ARRAY(SELECT person_id FROM pg_kort WHERE imp=p_import UNION SELECT f.person_id FROM pg_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import
      UNION SELECT m.person_id FROM pg_plan p JOIN public.family_member m ON m.family_id=p.familie WHERE p.imp=p_import AND m.rolle='partner' ORDER BY 1),
    'familier',ARRAY(SELECT DISTINCT familie FROM pg_plan WHERE imp=p_import AND familie IS NOT NULL ORDER BY 1),
    'godser','[]'::jsonb,'organisationer','[]'::jsonb,'steder',ARRAY(SELECT DISTINCT sted FROM pg_plan WHERE imp=p_import AND sted IS NOT NULL ORDER BY 1),
    'fortolkninger',ARRAY(SELECT f.noegle FROM pg_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import ORDER BY 1));
  INSERT INTO public.program_proeve VALUES (p_import,i.id,jsonb_build_object('schema_version','tillaeg-ark-v1','import_id',i.id,'import_key',p_import,
    'maal',v_maal,'afgoerelse_sha256',repeat('b',64),
    'vielser_i_kilden',(SELECT CASE WHEN private.import_tillaeg_config(i.id)->'praedikater' ? 'event.marriage' AND private.import_tillaeg_config(i.id)->>'bogtekst'='ny' THEN count(*) FILTER (WHERE f.praedikat='event.marriage') END
      FROM pg_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import),
    'personer',(SELECT coalesce(jsonb_agg(jsonb_build_object('persona_key','pp-kort-'||nr,'person_id',person_id) ORDER BY nr),'[]') FROM pg_kort WHERE imp=p_import)
      ||(SELECT coalesce(jsonb_agg(DISTINCT jsonb_build_object('persona_key',b.persona_key,'person_id',b.person_id)),'[]') FROM pg_plan p JOIN tf_forslag f USING(navn)
        CROSS JOIN LATERAL pg_temp.pp_binding(p.familie,f.person_id) b WHERE p.imp=p_import AND p.bevis='familiebinding'),
    'dispositioner','[]'::jsonb,
    'fakta',(SELECT coalesce(jsonb_agg(jsonb_build_object('noegle',f.noegle,'person_id',f.person_id,'udfald',CASE WHEN p.fact_id IS NULL THEN 'nyt' ELSE 'paastand' END,
        'fact_id',p.fact_id,'maa_aendre_visning',p.visning,'dato',CASE WHEN f.praedikat IN ('person.birth','person.death') THEN
          '{"date_min":"1764-01-01","date_max":"1764-12-31","date_qualifier":null,"date_certainty":null}'::jsonb END) ORDER BY f.noegle),'[]')
      FROM pg_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import AND p.familie IS NULL),
    'vielser',(SELECT coalesce(jsonb_agg(jsonb_build_object('noegle',f.noegle,'family_id',p.familie,'sted_id',p.sted,
        'bevis',CASE p.bevis WHEN 'persona' THEN jsonb_build_object('art','persona','persona_id',pg_temp.tf_persona(p.partner))
          ELSE (SELECT jsonb_build_object('art','familiebinding','promotion_id',b.promotion_id,'persona_id',b.persona_id) FROM pg_temp.pp_binding(p.familie,f.person_id) b) END,
        'dato',CASE f.praedikat WHEN 'event.divorce' THEN '{"char_from":6,"char_to":10,"date_min":"1763-01-01","date_max":"1763-12-31","date_qualifier":null,"date_certainty":null}'::jsonb
          ELSE '{"char_from":3,"char_to":14,"date_min":"1712-05-04","date_max":"1712-05-04","date_qualifier":null,"date_certainty":null}'::jsonb END) ORDER BY f.noegle),'[]')
      FROM pg_plan p JOIN tf_forslag f USING(navn) WHERE p.imp=p_import AND p.familie IS NOT NULL)));
END $$;

INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til programmets prøver');
INSERT INTO public.place(id,navn,type) VALUES (-98031,'Prøvelund','by');
INSERT INTO public.person(id,levende,privat,staged) VALUES (-98001,false,false,false),(-98002,false,false,false),(-98003,true,false,false),
  (-98004,false,false,false),(-98005,false,false,false),(-98006,false,false,false),(-98007,true,false,false),(-98008,false,false,false),(-98009,false,false,false),(-98010,NULL,false,false);
INSERT INTO public.family(id,type) VALUES (-98021,'vielse'),(-98022,'vielse'),(-98023,'vielse'),(-98024,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-98021,-98001,'partner','sikker'),(-98021,-98002,'partner','sikker'),
  (-98022,-98004,'partner','sikker'),(-98022,-98003,'partner','sikker'),(-98023,-98005,'partner','sikker'),(-98023,-98006,'partner','sikker'),(-98023,-98007,'barn','sikker'),
  (-98024,-98008,'partner','sikker'),(-98024,-98009,'partner','sikker'),(-98024,-98010,'barn','sikker');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-98011,'person',-98001,'erhverv');
SELECT pg_temp.tl_evidens('fact',-98011,'Kvastbinder',NULL) \g /dev/null
SELECT pg_temp.tf_post(98002,-98002),pg_temp.tf_post(98013,-98003),pg_temp.tf_post(98016,-98006),pg_temp.tf_post(98019,-98009) \g /dev/null

\if :{?program_stor}
INSERT INTO public.person(id,levende,privat,staged) SELECT -981000-n,false,false,false FROM generate_series(1,187) n;
INSERT INTO public.family(id,type) SELECT -982000-n,'vielse' FROM generate_series(1,50) n;
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens)
  SELECT -982000-n,-981000-x,'partner','sikker' FROM generate_series(1,50) n CROSS JOIN LATERAL (VALUES (n),(137+n)) v(x);
SELECT pg_temp.tf_post(981137+n,-981137-n) FROM generate_series(1,50) n \g /dev/null
-- Lige så mange læserrækker som den rigtige base (database-current-state.md: 2.362 personer, 9.290 fakta, 11.508 citationer).
INSERT INTO public.person(id,levende,privat,staged) SELECT -983000-n,n%10=0,false,false FROM generate_series(1,2200) n;
INSERT INTO public.family(id,type) SELECT -986000-n,'vielse' FROM generate_series(1,700) n;
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens)
  SELECT -986000-n,-983000-(3*n+x-3),CASE WHEN x=3 THEN 'barn' ELSE 'partner' END,'sikker' FROM generate_series(1,700) n CROSS JOIN generate_series(1,3) x;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT -9900000-n,'person',-983000-(1+n%2200),(ARRAY['erhverv','titel','uddannelse','tilnavn'])[1+n%4]
  FROM generate_series(1,9000) n;
SELECT count(pg_temp.tl_evidens('fact',-9900000-n,'Fyld '||n,NULL)) FROM generate_series(1,9000) n \g /dev/null
SELECT set_config('app.change_set_id','',true) \g /dev/null
SELECT pg_temp.pp_import('pp-stor',ARRAY['person.occupation','event.marriage']) \g /dev/null
SELECT pg_temp.pp_kort('pp-stor',981001,ARRAY(SELECT -981000-n FROM generate_series(1,137) n ORDER BY n)::bigint[]) \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('pp-stor'),$q$
  SELECT pg_temp.tf_forslag('stor-e-'||n,981001+(n-1)%137,'person.occupation',to_jsonb('Kvastbinder '||n)) FROM generate_series(1,750) n
  UNION ALL SELECT pg_temp.tf_forslag('stor-v-'||n,981000+n,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}') FROM generate_series(1,50) n$q$) \g /dev/null
INSERT INTO pg_plan(navn,imp) SELECT 'stor-e-'||n,'pp-stor' FROM generate_series(1,750) n;
INSERT INTO pg_plan(navn,imp,familie,sted,partner) SELECT 'stor-v-'||n,'pp-stor',-982000-n,-98031,981137+n FROM generate_series(1,50) n;
SELECT pg_temp.pp_ark('pp-stor') \g /dev/null
\elif :{?program_grundlag}
-- Grundlaget er fixturens almindelige, udgivne import; det har selv skrevet familien og dens vielsesbinding. Parrets to bogposter er koblet i forvejen.
CREATE TEMP TABLE pg_grund AS SELECT i.id,i.import_key,g.s3_batch_ids[1] AS batch FROM private.creation_import i JOIN private.creation_import_godkendelse g ON g.import_id=i.id AND g.koersel=i.koersel
  WHERE i.id=current_setting('tl.import')::uuid;
SELECT set_config('tl.praedikater',CASE :'program_grundlag' WHEN 'ny' THEN 'event.marriage,event.divorce' ELSE 'person.occupation,event.marriage,event.divorce' END,true) \g /dev/null
SELECT pg_temp.tf_post(98101,pg_temp.tl('tl-fm-a')) \g /dev/null
SELECT pg_temp.ar_profil('pp-grund-a',-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(import_key,:'program_grundlag',string_to_array(current_setting('tl.praedikater'),',')))) FROM pg_grund \g /dev/null
CREATE FUNCTION pg_temp.pp_grundforslag() RETURNS void LANGUAGE sql AS $$
  SELECT pg_temp.tf_forslag('grund-vielse',98101,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}'),pg_temp.tf_forslag('grund-skilsmisse',98101,'event.divorce','{"raw":"skilt 1763"}') $$;
INSERT INTO pg_plan(navn,imp,familie,sted,bevis) VALUES ('grund-vielse','pp-grund',pg_temp.tl('tl-fam'),-98031,'familiebinding'),('grund-skilsmisse','pp-grund',pg_temp.tl('tl-fam'),NULL,'familiebinding');
SELECT :'program_grundlag'='ny' AS egne_forslag \gset
\if :egne_forslag
SELECT pg_temp.ar_import('pp-grund','pp-grund-a') \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('pp-grund'),'SELECT pg_temp.pp_grundforslag()') \g /dev/null
\else
-- Forslag, som grundlaget har fra sin egen bogtekst, men ikke selv har brugt.
SELECT pg_temp.pp_grundforslag(),pg_temp.tf_forslag('grund-erhverv',98101,'person.occupation','"Mosevogter"') \g /dev/null
INSERT INTO pg_plan(navn,imp) VALUES ('grund-erhverv','pp-grund');
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT g.id,g.batch,980100+row_number() OVER (),'private.interpretation',jsonb_build_object('id',i.id),'INSERT','skelet',true
  FROM pg_grund g CROSS JOIN tf_forslag f JOIN private.interpretation i ON i.interpretation_key=f.noegle;
SELECT pg_temp.ar_import('pp-grund','pp-grund-a') \g /dev/null
\endif
SELECT pg_temp.pp_ark('pp-grund') \g /dev/null
\elif :{?program_l2}
\ir tillaeg-l2-ende-opsaet.sql
\else
SELECT pg_temp.pp_import('pp-lille',ARRAY['person.title','person.occupation','person.death','event.marriage','event.divorce']) \g /dev/null
SELECT pg_temp.pp_kort('pp-lille',98001,ARRAY[-98001]),pg_temp.pp_kort('pp-lille',98003,ARRAY[-98003,-98004,-98005]),pg_temp.pp_kort('pp-lille',98008,ARRAY[-98008]) \g /dev/null
-- P1 er også nævnt som ægtefælle i P2's bogpost. Det er ingen hovedomtale og må ikke standse tillægget.
INSERT INTO private.source_persona_mention(persona_id,mention_id,mention_role,ordinal)
  SELECT pg_temp.tf_persona(98001),m.mention_id,'spouse',2 FROM private.source_persona_mention m WHERE m.persona_id=pg_temp.tf_persona(98002) AND m.mention_role='primary';
SELECT pg_temp.tf_s3(pg_temp.tf_id('pp-lille'),$q$
  SELECT pg_temp.tf_forslag('titel',98001,'person.title','"baron"'),pg_temp.tf_forslag('erhverv',98001,'person.occupation','"Penselpasser"'),
    pg_temp.tf_forslag('erhverv-findes',98001,'person.occupation','"Kvastkløver"'),pg_temp.tf_forslag('doed',98001,'person.death','"1764"'),
    pg_temp.tf_forslag('nulevendes-erhverv',98003,'person.occupation','"Mosevogter"'),
    pg_temp.tf_forslag('vielse',98001,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}'),
    pg_temp.tf_forslag('skilsmisse',98001,'event.divorce','{"raw":"skilt 1763"}'),
    pg_temp.tf_forslag('nulevendes-vielse',98004,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}'),
    pg_temp.tf_forslag('vielse-nulevende-barn',98005,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}'),
    pg_temp.tf_forslag('vielse-ukendt-barn',98008,'event.marriage','{"raw":"g. 4. maj 1712 i Prøvelund"}')$q$) \g /dev/null
INSERT INTO pg_plan(navn,imp,fact_id,familie,sted,partner,visning) VALUES ('titel','pp-lille',NULL,NULL,NULL,NULL,true),('erhverv','pp-lille',NULL,NULL,NULL,NULL,false),
  ('erhverv-findes','pp-lille',-98011,NULL,NULL,NULL,false),('doed','pp-lille',NULL,NULL,NULL,NULL,true),('nulevendes-erhverv','pp-lille',NULL,NULL,NULL,NULL,false),
  ('vielse','pp-lille',NULL,-98021,-98031,98002,false),('skilsmisse','pp-lille',NULL,-98021,NULL,98002,false),
  ('nulevendes-vielse','pp-lille',NULL,-98022,-98031,98013,false),('vielse-nulevende-barn','pp-lille',NULL,-98023,-98031,98016,false),
  ('vielse-ukendt-barn','pp-lille',NULL,-98024,-98031,98019,false);
SELECT pg_temp.pp_ark('pp-lille') \g /dev/null
\endif
\if :{?ende_til_ende}
\ir tillaeg-ende-til-ende-opsaet.sql
\endif
-- Fixturhjælperne indsætter en identitet uden hændelse; modstykket skal findes før COMMIT.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=s.source_persona_id);
COMMIT;
SELECT set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',false) \g /dev/null
UPDATE public.program_proeve SET ark=ark||jsonb_build_object('tilstand',private.tillaeg_tilstand(ark->'maal',import_id));
ANALYZE;
\echo 'OK tillaeg-kerne: program'
