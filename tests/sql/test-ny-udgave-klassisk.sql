-- Databaseudkastet for ældre udgaver (docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql). Kør med
--   python3 tools/ny-udgave/proev_udkast.py [--gruppe <navn>]
-- Alle data er opdigtede. Hver gruppe kører i sin egen transaktion, som rulles tilbage, eller i sin egen kopi af basen.
\set ON_ERROR_STOP on
\set QUIET on
SELECT :'gruppe'='profil' AS g_profil, :'gruppe'='kilde' AS g_kilde \gset

-- ===== profil: hver ny nøgle har én gyldig værdi, og uden dem er alt som før =====
\if :g_profil
BEGIN;
\ir import-kontrol/rygrad-fixture.sql
\ir import-kontrol/klassisk-fixture.sql
DO $test$
DECLARE r record; v_ok boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('doedsregel_version','2',true),('doedsregel_version','1',false),('doedsregel_version','3',false),('doedsregel_version','"2"',false),
    ('doedsregel_version','2.0',false),('doedsregel_version','null',false),
    ('kan_leve','true',true),('kan_leve','false',false),('kan_leve','"true"',false),('kan_leve','null',false),
    ('forslag_ophav','"menneske"',true),('forslag_ophav','"model"',false),('forslag_ophav','true',false),('forslag_ophav','null',false),
    ('uafklarede_forslag','true',true),('uafklarede_forslag','false',false),('uafklarede_forslag','null',false),
    ('mor_af_overskrift','true',true),('mor_af_overskrift','false',false),('mor_af_overskrift','null',false),
    ('ukendt_noegle','true',false)) x(noegle,vaerdi,gyldig) LOOP
    v_ok:=private.validate_reimport_writer_config(pg_temp.kl_config(jsonb_build_object(r.noegle,r.vaerdi::jsonb)));
    PERFORM pg_temp.kl_tjek(format('%s=%s',r.noegle,r.vaerdi),v_ok IS NOT DISTINCT FROM r.gyldig);
  END LOOP;
  PERFORM pg_temp.kl_tjek('version_2_kraever_graense',
    NOT private.validate_reimport_writer_config(pg_temp.kl_config('{"doedsregel_version":2}')-'doedsgraense'));
  PERFORM pg_temp.kl_tjek('alle_valg_sammen',private.validate_reimport_writer_config(pg_temp.kl_config(
    '{"doedsregel_version":2,"kan_leve":true,"forslag_ophav":"menneske","uafklarede_forslag":true,"mor_af_overskrift":true}')));
  PERFORM pg_temp.kl_tjek('gammel_profil_uaendret',private.validate_reimport_writer_config(pg_temp.kl_config('{}')));
  INSERT INTO private.relation_persona_profile(profile,source_id,predicate_forms,text_form)
  VALUES ('kl-uden-valg',-990061,'{"relation.marriage":"v3"}','raw');
  PERFORM pg_temp.kl_tjek('vielsesform_er_moderne',NOT EXISTS (SELECT 1 FROM private.relation_persona_profile WHERE vielsesform<>'moderne'));
  PERFORM pg_temp.kl_tjek('ukendt_vielsesform_afvises',
    pg_temp.kl_fejl($q$UPDATE private.relation_persona_profile SET vielsesform='gammel' WHERE profile='kl-uden-valg'$q$) IS NOT NULL);
END $test$;
ROLLBACK;
\endif

-- ===== kilde: scriptet opretter én gang, kan køres igen og afviser et andet indhold =====
\if :g_kilde
\set import_key px-1901
\set titel 'Prøvens Aarbog'
\set udgave 'Prøve 1901'
\set aar 1901
\set sidekort_fil `mktemp "${TMPDIR:-/tmp}/nyudg-sidekort.XXXXXX"`
\setenv KL_FIL :sidekort_fil
\setenv KL_BASE :DBNAME
\! printf '[{"pdf_fra":3,"pdf_til":9,"trykt_fra":1}]' > "$KL_FIL"
\ir ../../tools/ny-udgave/opret-kilde.sql
SELECT count(*)=1 AND bool_and(slags='DAA-udgave' AND NOT ekstern AND aar=1901 AND sidekort IS NOT NULL) AS ok_opret FROM public.source WHERE import_key='px-1901' \gset
\ir ../../tools/ny-udgave/opret-kilde.sql
SELECT count(*)=1 AS ok_igen FROM public.source WHERE import_key='px-1901' \gset
-- De afviste kald får deres egen psql: scriptet slår selv ON_ERROR_STOP til, og fejlen skal ikke stoppe testen.
\set fejl_1 `psql -X -q -d "$KL_BASE" -v import_key=px-1901 -v titel='En anden aarbog' -v udgave='Prøve 1901' -v aar=1901 -v sidekort_fil="$KL_FIL" -f tools/ny-udgave/opret-kilde.sql 2>&1 | grep -o 'KILDE_[A-Z_]*'`
\! printf '[{"pdf_fra":9,"pdf_til":3,"trykt_fra":1}]' > "$KL_FIL"
\set fejl_2 `psql -X -q -d "$KL_BASE" -v import_key=px-1902 -v titel='Prøvens Aarbog' -v udgave='Prøve 1902' -v aar=1902 -v sidekort_fil="$KL_FIL" -f tools/ny-udgave/opret-kilde.sql 2>&1 | grep -o 'KILDE_[A-Z_]*'`
\! printf 'null' > "$KL_FIL"
\set fejl_3 `psql -X -q -d "$KL_BASE" -v import_key=px-1902 -v titel='Prøvens Aarbog' -v udgave='Prøve 1902' -v aar=1902 -v sidekort_fil="$KL_FIL" -f tools/ny-udgave/opret-kilde.sql 2>&1 | grep -o 'KILDE_[A-Z_]*'`
\! rm -f "$KL_FIL"
\echo opret :ok_opret igen :ok_igen andet_indhold :fejl_1 baglæns :fejl_2 tomt :fejl_3
SELECT 1/(CASE WHEN :'ok_opret'='t' AND :'ok_igen'='t' AND :'fejl_1'='KILDE_FINDES_MED_ANDET_INDHOLD' AND :'fejl_2'='KILDE_SIDEKORT_UGYLDIGT'
               AND :'fejl_3'='KILDE_SIDEKORT_UGYLDIGT'
               AND (SELECT count(*) FROM public.source WHERE import_key LIKE 'px-190%')=1 THEN 1 ELSE 0 END) AS kilde_ok;
\endif
