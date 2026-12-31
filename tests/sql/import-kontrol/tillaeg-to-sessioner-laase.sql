-- Rækker til låseprøven i tests/sql/test-tillaeg-to-sessioner.sh (#883 opgave 11b): mindst én række, som red_tillaeg_laas rammer, i hver tabel med en
-- rækkelås. Køres kun i låseprøvens egne kopier, så de andre cellers tillæg er uændret. Prøven kalder låsen direkte og udgiver intet, så rækkerne skal
-- kun kunne låses; derfor uden triggere. Variabler: imp (importens id), formaal (udgiv eller fortryd) og kilde. Alt er opdigtet.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (-98071,'person',-98001,'organisation',-97041,'embede');
INSERT INTO public.person_lineage_membership(person_id,lineage_id,role) VALUES (-98001,-97082,'member');
INSERT INTO public.person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (-98001,-97081,'editorial');
INSERT INTO public.slaegtsnavn_karantaene(person_id,n_distinct) VALUES (-98001,2);
INSERT INTO public.place_navneform(id,place_id,navneform,oprindelse) VALUES (-98072,-98031,'Prøvelunde','redaktion');
INSERT INTO public.fact_stedform(fact_id,navneform_id) VALUES (-98011,-98072);
INSERT INTO private.interpretation_party(interpretation_key,party_role,version,origin,origin_ref)
  SELECT (ark->'maal'->'fortolkninger'->>0)::uuid,'principal',1,'relation_decision',gen_random_uuid() FROM public.program_proeve;
-- Importens kø. Fortolkningen er en, grundlaget har brugt, så køen også trækker en promotion med ind i udgivelsens låse.
INSERT INTO private.creation_import_udskudt(import_id,batch_id,element_id,family_id,person_id,person_sha256,interpretation_id,interpretation_version)
  SELECT :'imp',gen_random_uuid(),'laaseproeve',-98021,-98001,repeat('0',64),i.id,i.version
  FROM private.interpretation_promotion p JOIN private.interpretation i ON i.id=p.interpretation_id
  WHERE NOT EXISTS (SELECT 1 FROM private.creation_import_write w WHERE w.import_id=:'imp' AND w.pk=jsonb_build_object('id',p.id)) ORDER BY p.id LIMIT 1;
-- Fortrydelsens mål er det, tillægget selv har skrevet på. Et gods og en organisation kommer kun med gennem et egent faktum.
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT * FROM (VALUES (-98073,'estate',-98041,'note'),(-98074,'organisation',-97041,'note')) v WHERE :'formaal'='fortryd';
INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
  SELECT :'imp',b.batch_id,980070+f.nr,'fact',jsonb_build_object('id',f.id),'INSERT','slettes',true
  FROM (VALUES (1,-98073),(2,-98074)) f(nr,id) CROSS JOIN LATERAL (SELECT w.batch_id FROM private.creation_import_write w
    WHERE w.import_id=:'imp' AND w.tabel='fact' AND w.op='INSERT' ORDER BY w.id LIMIT 1) b WHERE :'formaal'='fortryd';
UPDATE public.program_proeve SET ark=jsonb_set(ark,'{maal,organisationer}','[-97041]');
UPDATE public.program_proeve SET ark=ark||jsonb_build_object('tilstand',private.tillaeg_tilstand(ark->'maal',import_id));
COMMIT;
