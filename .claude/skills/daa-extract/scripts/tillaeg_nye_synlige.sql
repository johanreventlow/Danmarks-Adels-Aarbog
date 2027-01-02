-- KUN LÆSNING (#883, planens opgave 11). De nyes egen vækst er fast nul: intet om dem må kunne ses af en gæst eller et medlem. apply_reimport.R
-- --tillaeg kører filen efter skrivningen og før COMMIT. Første del finder med programmets egen rolle id'erne på alt, der er skrevet om de nye og deres
-- familier (:'maal'); anden del tæller, hvad læseren kan se af det (:'grundlag'). En ny families egen række (id og art) og den kendte partners række
-- må ses og tælles ikke her.
-- Slægts- og linjemedlemskaberne kan ingen læser læse som tabel; de ses kun gennem de samlede læseres svar, som er med.
-- Alt, en gæst eller et medlem kan læse, skal enten være med her eller stå med en grund i prøven nye_laeseveje (tillaeg_program.py), som bliver rød ved en
-- ukendt vej. Vejene ser id'er: et svar, der kun nævner et navn, ses ikke her, for en ny kan hedde det samme som en kendt.

-- del: grundlag
WITH m AS (SELECT :'maal'::jsonb AS m),
p AS MATERIALIZED (SELECT e::bigint AS id FROM m,jsonb_array_elements_text(m->'personer') e),
f AS MATERIALIZED (SELECT e::bigint AS id FROM m,jsonb_array_elements_text(m->'familier') e),
fakta AS MATERIALIZED (SELECT x.id FROM public.fact x WHERE (x.subjekt_type='person' AND x.subjekt_id IN (SELECT id FROM p))
  OR (x.subjekt_type='family' AND x.subjekt_id IN (SELECT id FROM f))),
forhold AS MATERIALIZED (SELECT x.id FROM public.relation x WHERE (x.subjekt_type='person' AND x.subjekt_id IN (SELECT id FROM p))
  OR (x.objekt_type='person' AND x.objekt_id IN (SELECT id FROM p)) OR (x.subjekt_type='family' AND x.subjekt_id IN (SELECT id FROM f))
  OR (x.objekt_type='family' AND x.objekt_id IN (SELECT id FROM f))),
paastande AS MATERIALIZED (SELECT a.id FROM public.assertion a WHERE (a.target_type='fact' AND a.target_id IN (SELECT id FROM fakta))
  OR (a.target_type='relation' AND a.target_id IN (SELECT id FROM forhold)))
-- `set` er de nye personer, programmets rolle selv kan se. Ser den dem ikke alle, er prøven intet værd, og programmet stopper.
SELECT (m.m||jsonb_build_object('set',(SELECT count(*) FROM public.person x WHERE x.id IN (SELECT id FROM p)),'fakta',ARRAY(SELECT id FROM fakta),'forhold',ARRAY(SELECT id FROM forhold),'paastande',ARRAY(SELECT id FROM paastande),
  'konklusioner',ARRAY(SELECT c.id FROM public.conclusion c WHERE (c.target_type='fact' AND c.target_id IN (SELECT id FROM fakta))
    OR (c.target_type='relation' AND c.target_id IN (SELECT id FROM forhold))),
  'citationer',ARRAY(SELECT c.id FROM public.citation c WHERE c.assertion_id IN (SELECT id FROM paastande))))::text AS svar FROM m

-- del: taelling
WITH g AS MATERIALIZED (SELECT :'grundlag'::jsonb AS g),
i AS MATERIALIZED (SELECT x.key AS art,e::bigint AS id FROM g,jsonb_each(g.g-'set') x,jsonb_array_elements_text(x.value) e),
p AS MATERIALIZED (SELECT coalesce(array_agg(id),'{}') AS ider FROM i WHERE art='personer'),
alle AS MATERIALIZED (SELECT id FROM i WHERE art IN ('personer','maalpersoner')),
fam AS MATERIALIZED (SELECT coalesce(array_agg(DISTINCT id),'{}') AS ider FROM i WHERE art IN ('familier','maalfamilier')),
-- De samlede læseres svar: hvert sted, et person-id kan stå.
svar AS MATERIALIZED (
  SELECT 'slaegt_personer' AS vej,public.public_slaegt_personer() AS j UNION ALL SELECT 'slaegt_familier',public.public_slaegt_familier()
  UNION ALL SELECT 'kreds',public.public_person_kreds(a.id) FROM alle a
  UNION ALL SELECT 'kildekoordinater_samlet',jsonb_build_object('koordinater',public.public_person_source_coordinates_samlet())
  UNION ALL SELECT 'feed',public.public_haendelse_feed()
  UNION ALL SELECT 'personvaaben',public.public_personvaaben()
  -- Udsnittene (#622): hver slægt for sig, og de nye selv. De kendte i målet er med gennem deres slægt, så der er få kald, også ved et stort tillæg.
  UNION ALL SELECT 'slaegt_udsnit',public.public_slaegt_udsnit(s.id,NULL) FROM public.slaegt s
  UNION ALL SELECT 'slaegt_udsnit',public.public_slaegt_udsnit(NULL,x.id) FROM p,unnest(p.ider) x(id)
  UNION ALL SELECT 'slaegt_udsnit_grundlag',public.public_slaegt_udsnit_grundlag(s.id,NULL) FROM public.slaegt s
  UNION ALL SELECT 'slaegt_udsnit_grundlag',public.public_slaegt_udsnit_grundlag(NULL,x.id) FROM p,unnest(p.ider) x(id)
  UNION ALL SELECT 'ane_kreds',public.public_ane_kreds(ARRAY[a.id]) FROM alle a
  -- Del 0 siger, hvor mange dele der er.
  UNION ALL SELECT 'navneliste',public.public_navneliste(d) FROM generate_series(0,least((public.public_navneliste(0)->>'dele')::int,999)) d),
naevnt AS (SELECT svar.vej,q.v#>>'{}' AS id FROM svar,unnest(ARRAY['$.personer[*].id','$.familiemedlemmer[*].person_id','$.samme_som[*].alias','$.samme_som[*].canonical',
  '$.postmarkeringer[*].subjekt_id','$.postmarkeringer[*].objekt_id','$.koordinater[*].person_id','$.slaegter_uden_linje[*].person_id','$.kontrolraekker[*].person_id','$.ider[*]','$.kant[*]',
  '$.foedenavne.fakta[*].subjekt_id','$.rows[*].subjekt_id','$.baerere[*].person_id','$.arvinger[*][0]']) sti,LATERAL jsonb_path_query(svar.j,sti::jsonpath) q(v)),
-- Ét tal pr. vej, så en prøve kan vise, at hver vej faktisk finder noget, når læseren må se det.
led(vej,n) AS (
  SELECT 'person',count(*) FROM public.person x,p WHERE x.id=ANY(p.ider)
  UNION ALL SELECT 'medlemsraekker',count(*) FROM public.family_member x,p WHERE x.person_id=ANY(p.ider)
  UNION ALL SELECT 'fakta',count(*) FROM public.fact x WHERE x.id IN (SELECT id FROM i WHERE art='fakta')
  UNION ALL SELECT 'forhold',count(*) FROM public.relation x WHERE x.id IN (SELECT id FROM i WHERE art='forhold')
  UNION ALL SELECT 'paastande',count(*) FROM public.assertion x WHERE x.id IN (SELECT id FROM i WHERE art='paastande')
  UNION ALL SELECT 'konklusioner',count(*) FROM public.conclusion x WHERE x.id IN (SELECT id FROM i WHERE art='konklusioner')
  UNION ALL SELECT 'citationer',count(*) FROM public.citation x WHERE x.id IN (SELECT id FROM i WHERE art='citationer')
  UNION ALL SELECT 'person_offentlig',count(*) FROM p,unnest(p.ider) q(id) WHERE public.person_offentlig(q.id)
  UNION ALL SELECT 'person_fakta',count(*) FROM p,LATERAL public.public_person_facts(p.ider) x
  UNION ALL SELECT 'koordinater_for',count(*) FROM p,LATERAL public.public_person_koordinater_for(p.ider) x WHERE x.person_id=ANY(p.ider)
  UNION ALL SELECT 'kildekoordinater',count(*) FROM p,LATERAL public.public_person_source_coordinates() x WHERE x.person_id=ANY(p.ider)
  UNION ALL SELECT 'bio_udgaver',count(*) FROM p,LATERAL public.public_person_bio_source_versions(p.ider) x
  UNION ALL SELECT 'bio_udgaver_v2',count(*) FROM p,LATERAL public.public_person_bio_source_versions_v2(p.ider) x
  UNION ALL SELECT 'uden_linje',count(*) FROM p,LATERAL public.public_slaegtsmedlemmer_uden_linje(p.ider) x WHERE x.person_id=ANY(p.ider)
  UNION ALL SELECT 'familie_kilder',count(*) FROM p,fam,LATERAL public.public_family_sources(fam.ider) x
    WHERE x.counterpart_person_id=ANY(p.ider) OR x.family_id IN (SELECT id FROM i WHERE art='familier')
  UNION ALL SELECT 'steddetaljer',count(*) FROM public.fact_steddetalje x WHERE x.fact_id IN (SELECT id FROM i WHERE art='fakta')
  UNION ALL SELECT 'gamle_koordinater',count(*) FROM public.person_source_coordinate_legacy x,p WHERE x.person_id=ANY(p.ider)
  UNION ALL SELECT 'konflikter',count(*) FROM public.red_konflikt x,p WHERE x.person_id=ANY(p.ider)
  UNION ALL SELECT s.vej,count(n.id) FROM (SELECT DISTINCT vej FROM svar) s LEFT JOIN naevnt n ON n.vej=s.vej AND n.id IN (SELECT id::text FROM i WHERE art='personer') GROUP BY s.vej)
SELECT jsonb_build_object('rolle',current_user,'synlige',sum(n),'led',jsonb_object_agg(vej,n))::text AS svar FROM led

-- del: egne
-- Kun ved fortrydelse: de personer og familier, importen har oprettet (målet er {"import_id": …}).
SELECT json_build_object('personer',coalesce(json_agg(w.id ORDER BY w.id) FILTER (WHERE w.tabel='person'),'[]'),
  'familier',coalesce(json_agg(w.id ORDER BY w.id) FILTER (WHERE w.tabel='family'),'[]'))::text AS svar
FROM (SELECT DISTINCT tabel,(pk->>'id')::bigint AS id FROM private.creation_import_write
  WHERE import_id=((:'maal'::jsonb)->>'import_id')::uuid AND tabel IN ('person','family') AND op='INSERT') w
