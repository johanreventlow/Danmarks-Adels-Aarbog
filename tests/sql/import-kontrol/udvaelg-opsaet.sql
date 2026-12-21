-- Opdigtet 7b L1b-fixture til udvælgertesten (Task 20g). Bygger flere importer på forskellige trin i ÉN transaktion og COMMITter,
-- fordi udvælgerne (psql -f i egne forbindelser) kun ser committede data. Kør i en kopi af testdatabasen (createdb -T), aldrig i
-- den delte. Importernes id står i public.udvaelg_test(navn, import_id).
--   godkendelse  import uden godkendelse (S3-batch og poster)       aeg-forud  som godkendelse, men med godkendelse og dispositioner
--   accept       S3-forslag klar til pakke-accept                    kaede      S5 kørt for et udsnit, ægtefæller oprettet, marriage i S3
BEGIN;
\ir rygrad-fixture.sql
\ir hjaelpere.sql
\ir person-fixture.sql
\ir fakta-fixture.sql
\ir koen-fixture.sql
\ir aegtefaelle-fixture.sql
\ir accept-fixture.sql
\ir familie-fixture.sql
CREATE TABLE public.udvaelg_test(navn text PRIMARY KEY, import_id uuid NOT NULL, scenarie jsonb NOT NULL);
DO $$
DECLARE v_s jsonb; v_ex jsonb:=pg_temp.fk_extra()||pg_temp.kn_extra()||pg_temp.ag_extra()||pg_temp.fm_extra(); v_n text; v_pl jsonb:='[]';
BEGIN
  v_s:=pg_temp.pf_scenarie(901,0,false,v_ex);
  INSERT INTO public.udvaelg_test VALUES ('godkendelse',(v_s->>'import')::uuid,v_s);
  v_s:=pg_temp.pf_scenarie(902,0,true,v_ex);
  INSERT INTO public.udvaelg_test VALUES ('forud',(v_s->>'import')::uuid,v_s);
  v_s:=pg_temp.accept_scenarie(903);
  INSERT INTO public.udvaelg_test VALUES ('accept',(v_s->>'import')::uuid,v_s);
  v_s:=pg_temp.pf_scenarie(904,0,true,v_ex);
  PERFORM pg_temp.fk_personer(v_s,'u-s5',ARRAY['fk-a','fk-b','kn-a','kn-b','ag-a','ag-b','fm-a','fm-b','fm-c','fm-c1','fm-c2','fm-c3','fm-c4','a','k']);
  PERFORM pg_temp.ag_koer((v_s->>'import')::uuid,'spouse_create','u-sp',jsonb_build_array(pg_temp.ag_create(v_s,'ag-a#1'),
    pg_temp.ag_create(v_s,'fm-a#1')));
  PERFORM pg_temp.fk_accept((v_s->>'import')::uuid,'u-acc',(SELECT id FROM private.interpretation WHERE predicate='person.birth'
    AND source_persona_id=(v_s#>>'{records,ag-a#1,persona}')::uuid));
  PERFORM pg_temp.fm_s3_flyt(v_s);
  INSERT INTO public.udvaelg_test VALUES ('kaede',(v_s->>'import')::uuid,v_s);
END $$;
-- accept-fixturen skriver en persona-identitet uden hændelse (en genvej, testgrupperne ruller tilbage); den udskudte kontrol fanger det
-- ved COMMIT, så hændelsen tilføjes her, ligesom i de rigtige skrivere.
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,
  decided_by_name,decided_at)
SELECT i.source_persona_id,i.canonical_person_id,i.decision_status,i.version,i.evidence,i.decided_by,i.decided_by_name,i.decided_at
  FROM private.source_persona_identity i
 WHERE NOT EXISTS (SELECT 1 FROM private.source_persona_identity_event e WHERE e.source_persona_id=i.source_persona_id);
COMMIT;
