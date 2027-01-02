-- Fixturen til godser og embeder (#883, docs/superpowers/plans/2027-01-01-7b-l3-skriver.md). Læses af gruppen l3 (trinnene, tillaeg-l3-skriver.sql) og
-- gruppen l3_afslut (afslutning, frist og fortrydelse, tillaeg-l3-afslut.sql) og gruppen l3_slet (»Slet helt«, tillaeg-l3-sletning.sql) i tests/sql/test-tillaeg-kerne.sql, som giver hjælperne (ar_*, tf_*, tg_*, ts_*).
-- Alle navne, steder og datoer er opdigtede. Fixturen committes, så låsekaldet kan stå først i sin transaktion.
--   -95101 A  død; -95102 er samme person som A     -95103 B  død     -95104 C  nulevende
--   -95121 Prøvelund   -95122 Skyggeslette (»ikke et gods«)   -95123 Gammel Kvistegård (lagt sammen med Prøvelund)   -95124 Fjernelund
--   -95131 Prøveregimentet   -95132 Kvisteamtet
CREATE TEMP TABLE tl3_sag(navn text PRIMARY KEY, nr integer NOT NULL, praedikat text NOT NULL, ord jsonb NOT NULL);
INSERT INTO public.person(id,levende,privat,staged) VALUES (-95101,false,false,false),(-95102,false,false,false),(-95103,false,false,false),(-95104,true,true,false);
INSERT INTO public.estate(id,navn,slags) VALUES (-95121,'Prøvelund','gård'),(-95122,'Skyggeslette','ikke_gods'),(-95123,'Gammel Kvistegård',NULL),(-95124,'Fjernelund',NULL);
INSERT INTO public.organisation(id,navn,slags) VALUES (-95131,'Prøveregimentet','regiment'),(-95132,'Kvisteamtet','amt');
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES
  (-95141,'person',-95102,'person',-95101,'samme_som'),(-95142,'estate',-95123,'estate',-95121,'sammenlagt_i');
SELECT pg_temp.tf_post(95100+n,-95100-n) FROM unnest(ARRAY[1,3,4]) n \g /dev/null
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
SELECT s.source_persona_id,s.canonical_person_id,s.decision_status,s.version,s.evidence,s.decided_by,s.decided_by_name,s.decided_at
FROM private.source_persona_identity s JOIN tf_poster p ON s.source_persona_id=(p.post->>'principal')::uuid;

INSERT INTO tl3_sag VALUES
  ('gods',95101,'person.estate','"ejede 1712-31 Prøvelund og Fjernelund"'),
  ('nyt-gods',95103,'person.estate','"til Kvasteborg 1688"'),
  ('koeb',95101,'event.acquisition','{"raw":"køber 1715 Lilleborg (Kvistesogn)","normalized":"køb"}'),
  ('embede',95101,'event.appointment','{"raw":"bliver 1716 Oberst ved Prøveregimentet, Amtmand s.å."}'),
  ('naevnt',95103,'person.office','"nævnes 1690 som Foged i Kvisteamtet"'),
  ('hof',95103,'person.court_office','"Hofjunker ved det opdigtede Hof s.å."'),
  ('rang',95103,'person.rank','"Rang med Generalmajorer"'),
  ('krig',95103,'person.military_service','"Ritmester 1695"'),
  ('levende',95104,'person.office','"Foged 1990"');

SELECT pg_temp.ar_profil(x,-990061,pg_temp.ar_opsaetning(pg_temp.ar_tillaeg(NULL,'ny',ARRAY['person.estate','event.acquisition','event.appointment',
  'person.office','person.court_office','person.rank','person.military_service']))) FROM unnest(ARRAY['l3-ny','l3-andet','l3-mange']) x \g /dev/null
INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES (-990061,'opdigtet kilde til prøven af godser og embeder');
SELECT pg_temp.ar_import('l3-ny','l3-ny'),pg_temp.ar_import('l3-andet','l3-andet'),pg_temp.ar_import('l3-mange','l3-mange') \g /dev/null
SELECT pg_temp.tf_s3(pg_temp.tf_id('l3-ny'),$q$
  SELECT pg_temp.tf_forslag(s.navn,s.nr,s.praedikat,s.ord) FROM tl3_sag s ORDER BY s.navn COLLATE "C"
$q$) \g /dev/null

CREATE FUNCTION pg_temp.tl3_maal() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT pg_temp.tf_maal()||'{"godser":[-95124,-95123,-95122,-95121],"organisationer":[-95132,-95131]}'::jsonb
$$;
-- Arket: p_med skrives, resten af forslagene har en grund. p_nye: nøglerne på de nye mål, eller NULL for en payload uden listen.
CREATE FUNCTION pg_temp.tl3_ark(p_med text[],p_nye text[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_ark(pg_temp.tf_id('l3-ny'),ARRAY(SELECT navn FROM tf_forslag),
      (SELECT coalesce(jsonb_agg(pg_temp.tg_disp(jsonb_build_object('id',c.id),f.praedikat)),'[]')
         FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle WHERE NOT f.navn=ANY(p_med)))
    ||CASE WHEN p_nye IS NULL THEN '{}' ELSE jsonb_build_object('nye_maal',p_nye) END
$$;
CREATE FUNCTION pg_temp.tl3_nyt(p_art text,p_navn text) RETURNS text LANGUAGE sql AS $$ SELECT private.tillaeg_maal_noegle(p_art,p_navn) $$;
-- Alt, trinnene skriver i, og de rækker, de kan tænkes at røre.
CREATE FUNCTION pg_temp.tl3_raekker() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(e ORDER BY id) FROM public.estate e),(SELECT jsonb_agg(o ORDER BY id) FROM public.organisation o),
    (SELECT jsonb_agg(r ORDER BY id) FROM public.relation r),(SELECT jsonb_agg(a ORDER BY id) FROM public.assertion a),
    (SELECT jsonb_agg(c ORDER BY id) FROM public.conclusion c),(SELECT jsonb_agg(c ORDER BY id) FROM public.citation c),
    (SELECT jsonb_agg(p ORDER BY id) FROM private.interpretation_promotion p),(SELECT jsonb_agg(p ORDER BY id) FROM public.person p),
    (SELECT jsonb_agg(f ORDER BY id) FROM public.fact f))
$$;
CREATE FUNCTION pg_temp.tl3_uden_vagt(p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('session_replication_role','replica',true);
  EXECUTE p_sql;
  PERFORM set_config('session_replication_role','origin',true);
END $$;
COMMIT;
SET request.jwt.claim.sub='11000000-0000-0000-0000-00000000ca03';

CREATE FUNCTION pg_temp.tl3_laast(p_navn text,p_sql text,p_besked text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_stat text; v_besked text:='ingen fejl';
BEGIN
  BEGIN EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_stat=RETURNED_SQLSTATE,v_besked=MESSAGE_TEXT; END;
  PERFORM pg_temp.ts_tjek(p_navn,(v_stat='55000' AND v_besked LIKE 'ESTATE_IMPORT_AABEN: '||p_besked||'%kan fortrydes%') IS TRUE,v_besked);
END $$;
CREATE FUNCTION pg_temp.tl3_kan(p_navn text,p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_besked text;
BEGIN
  BEGIN EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE='P3210';
  EXCEPTION WHEN SQLSTATE 'P3210' THEN RETURN;
    WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_besked=MESSAGE_TEXT; END;
  PERFORM pg_temp.ts_tjek(p_navn,false,v_besked);
END $$;

-- ---------- et forhold ----------
CREATE FUNCTION pg_temp.tl3_tekst(p_navn text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE jsonb_typeof(ord) WHEN 'string' THEN ord#>>'{}' ELSE ord->>'raw' END FROM tl3_sag WHERE navn=p_navn
$$;
CREATE FUNCTION pg_temp.tl3_pos(p_navn text,p_ord text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('char_from',strpos(t,p_ord)-1,'char_to',strpos(t,p_ord)-1+length(p_ord)) FROM pg_temp.tl3_tekst(p_navn) t WHERE strpos(t,p_ord)>0
$$;
-- Ét led i listen; p_rolle og p_periode er felter, p_citat er ordene.
CREATE FUNCTION pg_temp.tl3_led(p_navn text,p_maal jsonb,p_rolle jsonb,p_periode jsonb,p_citat text DEFAULT NULL,p_naevnt boolean DEFAULT false) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('maal',p_maal,'rolle',p_rolle,'periode',coalesce(p_periode,'null'),'naevnt_som',p_naevnt,
    'citat',pg_temp.tl3_pos(p_navn,coalesce(p_citat,pg_temp.tl3_tekst(p_navn))))
$$;
CREATE FUNCTION pg_temp.tl3_payload(p_navn text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('person_id',-s.nr,'rule',translate(s.praedikat,'._','--')||'-v1','forhold',CASE s.navn
    WHEN 'gods' THEN jsonb_build_array(
      pg_temp.tl3_led('gods','{"id":-95121}','{"kode":"ejer"}',pg_temp.tl3_pos('gods','1712-31'),'ejede 1712-31 Prøvelund'),
      pg_temp.tl3_led('gods','{"id":-95124}','{"kode":"medejer"}',pg_temp.tl3_pos('gods','1712-31')))
    WHEN 'nyt-gods' THEN jsonb_build_array(pg_temp.tl3_led('nyt-gods',jsonb_build_object('ny',pg_temp.tl3_nyt('gods','Kvasteborg')),'{"kode":"ejer"}',pg_temp.tl3_pos('nyt-gods','1688')))
    WHEN 'koeb' THEN jsonb_build_array(pg_temp.tl3_led('koeb',jsonb_build_object('ny',pg_temp.tl3_nyt('gods','Kvasteborg')),'{"kode":"ejer"}',pg_temp.tl3_pos('koeb','1715'),'køber 1715 Lilleborg'))
    WHEN 'embede' THEN jsonb_build_array(
      pg_temp.tl3_led('embede','{"id":-95131}',pg_temp.tl3_pos('embede','Oberst'),pg_temp.tl3_pos('embede','1716'),'bliver 1716 Oberst ved Prøveregimentet'),
      pg_temp.tl3_led('embede','{"id":-95132}',pg_temp.tl3_pos('embede','Amtmand'),pg_temp.tl3_pos('embede','1716'),'Amtmand s.å.'))
    WHEN 'naevnt' THEN jsonb_build_array(pg_temp.tl3_led('naevnt','{"id":-95132}',pg_temp.tl3_pos('naevnt','Foged'),pg_temp.tl3_pos('naevnt','1690'),NULL,true))
    WHEN 'hof' THEN jsonb_build_array(pg_temp.tl3_led('hof',jsonb_build_object('ny',pg_temp.tl3_nyt('organisation','Det opdigtede Hof')),pg_temp.tl3_pos('hof','Hofjunker'),'{"tekst":"1691"}'))
    WHEN 'rang' THEN jsonb_build_array(pg_temp.tl3_led('rang','{"id":-95131}','{"tekst":"Generalmajors Rang"}',NULL))
    WHEN 'krig' THEN jsonb_build_array(pg_temp.tl3_led('krig','{"id":-95131}',pg_temp.tl3_pos('krig','Ritmester'),pg_temp.tl3_pos('krig','1695')))
    WHEN 'levende' THEN jsonb_build_array(pg_temp.tl3_led('levende','{"id":-95132}',pg_temp.tl3_pos('levende','Foged'),pg_temp.tl3_pos('levende','1990'))) END)
  FROM tl3_sag s WHERE s.navn=p_navn
$$;
-- Rollen eller perioden, som feltet siger det.
CREATE FUNCTION pg_temp.tl3_ord(p_navn text,p_felt jsonb) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_felt ? 'kode' THEN p_felt->>'kode' WHEN p_felt ? 'tekst' THEN p_felt->>'tekst'
    ELSE substr(pg_temp.tl3_tekst(p_navn),(p_felt->>'char_from')::integer+1,(p_felt->>'char_to')::integer-(p_felt->>'char_from')::integer) END
$$;
-- Siden, hvor forslagets første støttende observation begynder.
CREATE FUNCTION pg_temp.tl3_side(p_navn text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT o.page_from::text FROM tf_forslag f JOIN private.interpretation_current c ON c.interpretation_key=f.noegle
    JOIN private.interpretation_observation io ON io.interpretation_id=c.id AND io.evidence_role='supporting' JOIN private.source_observation o ON o.id=io.observation_id
   WHERE f.navn=p_navn ORDER BY io.ordinal LIMIT 1
$$;
CREATE FUNCTION pg_temp.tl3_skriv(p_navn text,p_payload jsonb,p_replay boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.tf_beslut(pg_temp.tf_id('l3-ny'),'forhold',noegle::text,p_payload,p_replay) FROM tf_forslag WHERE navn=p_navn
$$;
-- Hver række, trinnet skal have skrevet for elementet, og intet andet i dem.
CREATE FUNCTION pg_temp.tl3_tjek_skrevet(p_navn text,p_payload jsonb,q jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f jsonb; k jsonb; n integer; v_rolle text; v_per text; v_maal jsonb; v_type text; r jsonb; v_ev jsonb; i uuid:=pg_temp.tf_id('l3-ny');
BEGIN
  PERFORM pg_temp.ts_tjek(p_navn||': kvitteringen',q-'forhold'=jsonb_build_object('status','skrevet','antal',jsonb_array_length(p_payload->'forhold'))
    AND jsonb_array_length(q->'forhold')=jsonb_array_length(p_payload->'forhold'),q::text);
  FOR n IN 0..jsonb_array_length(p_payload->'forhold')-1 LOOP
    f:=p_payload->'forhold'->n; k:=q->'forhold'->n;
    v_rolle:=pg_temp.tl3_ord(p_navn,f->'rolle'); v_per:=CASE WHEN f->'periode'<>'null' THEN pg_temp.tl3_ord(p_navn,f->'periode') END;
    v_type:=CASE WHEN f->'naevnt_som'='true' THEN 'floruit' END;
    SELECT CASE WHEN f->'maal' ? 'id' THEN f->'maal'->'id' ELSE e.payload#>'{result_receipt,maal_id}' END INTO v_maal FROM (SELECT 1) x
      LEFT JOIN private.reimport_event e ON e.element_id='tillaeg:nyt_maal:'||(f->'maal'->>'ny') AND e.batch_id IN (SELECT c.batch_id FROM private.creation_import_batch c JOIN private.creation_import g ON g.id=c.import_id AND g.koersel=c.koersel WHERE g.id=i);
    PERFORM pg_temp.ts_tjek(p_navn||': kvitteringens id''er',(SELECT array_agg(x ORDER BY x COLLATE "C") FROM jsonb_object_keys(k) x)
      =ARRAY['assertion_id','citation_id','conclusion_id','maal_id','promotion_id','relation_id'] AND k->'maal_id'=v_maal,k::text);
    SELECT jsonb_strip_nulls(to_jsonb(x))-ARRAY['ejerperiode_start_min','ejerperiode_start_max','ejerperiode_end_min','ejerperiode_end_max','ejerperiode_type'] INTO r FROM public.relation x WHERE x.id=(k->>'relation_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': forholdet',r=jsonb_strip_nulls(jsonb_build_object('id',k->'relation_id','subjekt_type','person','subjekt_id',p_payload->'person_id',
      'objekt_type',CASE WHEN f->'rolle' ? 'kode' THEN 'estate' ELSE 'organisation' END,'objekt_id',v_maal,'rolle',v_rolle,'periode_raw',v_per,'period_type',v_type)),r::text);
    SELECT jsonb_strip_nulls(to_jsonb(x))-'calendar' INTO r FROM public.assertion x WHERE x.id=(k->>'assertion_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': påstanden',r=jsonb_strip_nulls(jsonb_build_object('id',k->'assertion_id','target_type','relation','target_id',k->'relation_id',
      'vaerdi_tekst',v_rolle,'date_raw',v_per,'date_qualifier',v_type,'uforanderlig',true)),r::text);
    SELECT jsonb_strip_nulls(to_jsonb(x)) INTO r FROM public.citation x WHERE x.id=(k->>'citation_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': citatet er udsnittet',r-'side'=jsonb_build_object('id',k->'citation_id','assertion_id',k->'assertion_id','source_id',-990061,
      'citat_tekst',pg_temp.tl3_ord(p_navn,f->'citat')) AND r->>'side'=pg_temp.tl3_side(p_navn),r::text);
    SELECT jsonb_strip_nulls(to_jsonb(x)) INTO r FROM public.conclusion x WHERE x.id=(k->>'conclusion_id')::bigint;
    PERFORM pg_temp.ts_tjek(p_navn||': konklusionen har intet stempel',r=jsonb_build_object('id',k->'conclusion_id','target_type','relation','target_id',k->'relation_id',
      'valgt_assertion_id',k->'assertion_id','status','afklaret'),r::text);
    SELECT x.evidence INTO v_ev FROM private.interpretation_promotion x WHERE x.id=(k->>'promotion_id')::uuid AND x.target_type='assertion' AND x.target_id=(k->>'assertion_id')::bigint
      AND x.rule_key=p_payload->>'rule' AND private.assertion_binding_current(x.id);
    PERFORM pg_temp.ts_tjek(p_navn||': bindingen gælder og har steder og summer, ikke ord',v_ev-'batch_id'=jsonb_build_object('operation','tillaeg','maal_id',v_maal,'naevnt_som',f->'naevnt_som',
      'rolle',CASE WHEN f->'rolle' ? 'tekst' THEN jsonb_build_object('sha256',encode(sha256(convert_to(v_rolle,'UTF8')),'hex')) ELSE f->'rolle' END,
      'periode',CASE WHEN f->'periode' ? 'tekst' THEN jsonb_build_object('sha256',encode(sha256(convert_to(v_per,'UTF8')),'hex')) ELSE f->'periode' END),v_ev::text);
    PERFORM pg_temp.ts_tjek(p_navn||': oprindelsen er bogen',private.relation_oprindelse((k->>'relation_id')::bigint)='bog',private.relation_oprindelse((k->>'relation_id')::bigint));
  END LOOP;
END $$;
-- Ét forslag: godkend med de nye mål, accepter, opret de nye mål, og prøv. p_sql køres uden om vagterne lige før, p_kald med dem. p_kode NULL: det skal lykkes.
CREATE FUNCTION pg_temp.tl3_proev(p_tjek text,p_navn text,p_payload jsonb,p_kode text,p_sql text DEFAULT NULL,p_kald text DEFAULT NULL,p_accept boolean DEFAULT true,
  p_godkend boolean DEFAULT true,p_med text[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v_foer jsonb; v_detail text; q jsonb; m record;
BEGIN
  IF p_godkend THEN
    PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark(coalesce(p_med,ARRAY[p_navn]),ARRAY[pg_temp.tl3_nyt('gods','Kvasteborg'),pg_temp.tl3_nyt('organisation','Det opdigtede Hof')]));
    PERFORM pg_temp.tf_beslut(i,'nyt_maal',pg_temp.tl3_nyt(x.art,x.navn),jsonb_build_object('art',x.art,'navn',x.navn))
      FROM (VALUES ('gods','Kvasteborg'),('organisation','Det opdigtede Hof')) x(art,navn);
    IF p_accept THEN PERFORM pg_temp.tf_accept(i,p_navn); END IF;
  END IF;
  IF p_sql IS NOT NULL THEN PERFORM pg_temp.tl3_uden_vagt(p_sql); END IF;
  IF p_kald IS NOT NULL THEN EXECUTE p_kald; PERFORM set_config('app.change_set_id','',true); END IF;
  v_foer:=pg_temp.tl3_raekker();
  IF p_kode IS NULL THEN
    BEGIN q:=pg_temp.tl3_skriv(p_navn,p_payload,true);
    EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ts_tjek(p_tjek||': skal lykkes',false,SQLERRM); END;
    PERFORM pg_temp.tl3_tjek_skrevet(p_navn,p_payload,q);
  ELSE
    v_detail:=pg_temp.ts_fejl(p_tjek,format('SELECT pg_temp.tl3_skriv(%L,%L)',p_navn,p_payload),p_kode);
    PERFORM pg_temp.ts_tjek(p_tjek||': fejlen nævner kun elementet',coalesce(v_detail,'') ~ '^element=tillaeg:forhold:[0-9a-f-]{36}$',v_detail);
    PERFORM pg_temp.ts_tjek(p_tjek||': intet skrevet',pg_temp.tl3_raekker() IS NOT DISTINCT FROM v_foer);
  END IF;
  RAISE EXCEPTION USING ERRCODE='P3210';
EXCEPTION WHEN SQLSTATE 'P3210' THEN NULL;
END $$;
-- Payloaden med én ændring på stien p_sti.
CREATE FUNCTION pg_temp.tl3_med(p_navn text,p_sti text,p_ny jsonb) RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT jsonb_set(pg_temp.tl3_payload(p_navn),p_sti::text[],p_ny) $$;

-- ---------- en hel udgivelse (l3_afslut og l3_slet) ----------
CREATE TEMP TABLE tl3_nye(navn text PRIMARY KEY, art text NOT NULL);
INSERT INTO tl3_nye VALUES ('Kvasteborg','gods'),('Det opdigtede Hof','organisation'),('Kvisteborg','gods');
-- Alle trin til og med udgivelsen, men ikke afslutningen. Det første nye gods og den første nye organisation får samme id. p_liste er godkendelsens nye mål, og p_opret er dem, der bliver oprettet.
CREATE FUNCTION pg_temp.tl3_udgiv(p_med text[] DEFAULT '{embede,gods,hof,koeb,krig,naevnt,nyt-gods,rang}',
  p_liste text[] DEFAULT ARRAY['Kvasteborg','Det opdigtede Hof'],p_opret text[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i uuid:=pg_temp.tf_id('l3-ny'); v_navn text; v_id bigint; v_personer jsonb:=(SELECT jsonb_agg(p ORDER BY id) FROM public.person p);
BEGIN
  v_id:=greatest(nextval(pg_get_serial_sequence('public.estate','id')),nextval(pg_get_serial_sequence('public.organisation','id')),800000);
  PERFORM setval(pg_get_serial_sequence('public.estate','id'),v_id),setval(pg_get_serial_sequence('public.organisation','id'),v_id);
  PERFORM pg_temp.tf_beslut(i,'godkendelse','l3-ny',pg_temp.tl3_ark(p_med,ARRAY(SELECT pg_temp.tl3_nyt(art,navn) FROM tl3_nye WHERE navn=ANY(p_liste))));
  PERFORM pg_temp.tf_beslut(i,'nyt_maal',pg_temp.tl3_nyt(art,navn),jsonb_build_object('art',art,'navn',navn)) FROM tl3_nye WHERE navn=ANY(coalesce(p_opret,p_liste));
  FOREACH v_navn IN ARRAY p_med LOOP
    PERFORM pg_temp.tf_accept(i,v_navn);
    PERFORM pg_temp.tl3_tjek_skrevet(v_navn,pg_temp.tl3_payload(v_navn),pg_temp.tl3_skriv(v_navn,pg_temp.tl3_payload(v_navn),true));
  END LOOP;
  -- Hverken kvittering, hændelse eller skriveliste har et ord fra forslagene, målene eller de læste værdier.
  PERFORM pg_temp.ts_tjek('ingen ord i hændelserne',NOT EXISTS (SELECT 1 FROM private.reimport_event e JOIN private.creation_import_batch c USING (batch_id)
    WHERE c.import_id=i AND e.operation='tillaeg' AND e.element_id ~ '^tillaeg:(forhold|nyt_maal):'
      AND (e.payload-ARRAY['trin','authorized_payload_sha256','result_receipt']<>'{}' OR regexp_replace((e.payload->'result_receipt')::text,'[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|: -?[0-9]+','','g')
        ~* 'prøve|kvist|kvaste|lund|borg|hof|oberst|amtmand|foged|ritmester|general|ejer|ejede|16[0-9]{2}|17[0-9]{2}')));
  PERFORM pg_temp.ts_tjek('intet hul i dækningen',NOT EXISTS (SELECT 1 FROM private.import_daekning(i) WHERE hul>0),(SELECT jsonb_agg(d) FROM private.import_daekning(i) d)::text);
  PERFORM pg_temp.ts_tjek('alle personer er urørt, også deres viste felter',v_personer=(SELECT jsonb_agg(p ORDER BY id) FROM public.person p));
  PERFORM public.red_import_skrevet(i);
  PERFORM pg_temp.tg_overgang(i,'activate');
END $$;
-- Et id fra kvitteringen i den gældende kørsel: forslag, leddets nummer fra 0 og felt.
CREATE FUNCTION pg_temp.tl3_k(p_navn text,p_nr integer,p_felt text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT e.payload#>>ARRAY['result_receipt','forhold',p_nr::text,p_felt] FROM tf_forslag f JOIN private.reimport_event e ON e.element_id='tillaeg:forhold:'||f.noegle
    JOIN private.creation_import_batch c USING (batch_id) JOIN private.creation_import i ON i.id=c.import_id AND i.koersel=c.koersel WHERE f.navn=p_navn
$$;
