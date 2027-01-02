#!/usr/bin/env bash
# #622 punkt 1b, trin 1: udsnit af registret (én slægt, to personers aner, navnelisten, besiddelsernes slægter).
#   bash tests/sql/test-udsnit-622.sh <databasepræfiks> [--skriv]
# Gæstens svar i den lille base ligger i tests/fixtures/udsnit-622.json og redaktørens i udsnit-622-redaktoer.json til web/src/data/__tests__/udsnit622.test.ts; testen kræver, at filen er ens
# med databasens svar nu. --skriv skriver den i stedet.
# Bygger <præfiks>_u (person-kreds-622-data.sql og udsnit-622-data.sql) og <præfiks>_a (adgangsregel-622-data.sql med bogplaceringer), <præfiks>_l til lofterne og henter for
# gæst, medlem og redaktør de rækker, kalderen selv kan læse. udsnit_622_facit.py regner det ventede svar af dem. Først prøves facittet selv: mod svar
# skrevet i hånden og ved at slå én regel fra ad gangen. Derefter databasens funktioner, felt for felt og i samme orden: som de er, mens tabellen med
# slægtled venter på at blive bygget om, uden indeks, og efter at personer midt i data er gjort levende. Baserne slettes til sidst; scriptet nægter at køre, hvis en af dem findes i forvejen.
set -euo pipefail
cd "$(dirname "$0")/../.."
pfx=${1:?brug: test-udsnit-622.sh <databasepræfiks> [--skriv]}; skriv=${2:-}
[[ $skriv == '' || $skriv == --skriv ]] || { echo "UDSNIT_FEJL: ukendt valg" >&2; exit 1; }
[[ $pfx =~ ^[a-z][a-z0-9_]{0,40}$ ]] || { echo "UDSNIT_FEJL: ugyldigt præfiks" >&2; exit 1; }
dbu="${pfx}_u"; dba="${pfx}_a"; dbl="${pfx}_l"; tmp=$(mktemp -d); oprettet=()
fail() { echo "UDSNIT_FEJL: $*" >&2; exit 1; }
cleanup() { rc=$?; wait 2>/dev/null || true; for d in ${oprettet[@]+"${oprettet[@]}"}; do dropdb "$d" 2>/dev/null || true; done; rm -rf "$tmp"; exit $rc; }
trap cleanup EXIT
p() { local d=$1; shift; env -u PGOPTIONS psql -Xq -v ON_ERROR_STOP=1 -d "$d" "$@"; }
fil() { p "$1" "${@:3}" -f "$2" > /dev/null 2> "$tmp/err" || { grep -v NOTICE "$tmp/err" | tail -5 >&2; fail "$2"; }; }
createdb "$dbu" || fail "basen $dbu kan ikke oprettes"; oprettet+=("$dbu")
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do fil "$dbu" "$f"; done
createdb -T "$dbu" "$dba" || fail "basen $dba kan ikke oprettes"; oprettet+=("$dba")
fil "$dbu" tests/sql/fixtures/person-kreds-622-data.sql
fil "$dbu" tests/sql/fixtures/udsnit-622-data.sql
fil "$dba" tests/sql/fixtures/adgangsregel-622-data.sql -v n=300
fil "$dba" tests/sql/fixtures/koordinat-gemt-data.sql
red=a1500000-0000-0000-0000-000000000150
# 150-fixturen har oprettet redaktøren i den ene base; den anden får den samme.
p "$dbu" -c "INSERT INTO auth.users(id,email) VALUES ('$red','redaktion@proeve.invalid')" -c "INSERT INTO profiles(id,rolle,email) VALUES ('$red','redaktion','redaktion@proeve.invalid')"
fil "$dbu" tests/sql/fixtures/pk-fuld.sql; fil "$dba" tests/sql/fixtures/pk-fuld.sql

createdb -T "$dbu" "$dbl" || fail "basen $dbl kan ikke oprettes"; oprettet+=("$dbl")

# Som i prod. GitHubs PostgreSQL oversætter ellers store forespørgsler (JIT), og det koster mere end selve svaret.
for d in "$dbu" "$dba" "$dbl"; do p "$d" -c "ALTER DATABASE \"$d\" SET jit=off"; done

# Parametre, antal beregninger og lofter på begge sider af grænsen, i en kopi af basen og samtidig med resten.
p "$dbl" > /dev/null <<'SQL' & lofter=$!
CREATE FUNCTION pk.fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE p_sql; RETURN 'ingen fejl'; EXCEPTION WHEN invalid_parameter_value THEN RETURN SQLERRM; END $$;
CREATE FUNCTION pk.kraev(p_navn text,p_sql text,p_ventet text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text:=pk.fejl(p_sql); BEGIN IF v IS DISTINCT FROM p_ventet THEN RAISE EXCEPTION 'TEST_FAILED %: %, ventede %',p_navn,v,p_ventet; END IF; END $$;
CREATE FUNCTION pk.antal(p_svar jsonb,p_felt text) RETURNS integer LANGUAGE sql AS $$ SELECT jsonb_array_length(p_svar->p_felt) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pk TO anon;
BEGIN; SET LOCAL ROLE anon;
SELECT pk.kraev('ingen parameter','SELECT public.public_slaegt_udsnit()','UDSNIT_INPUT');
SELECT pk.kraev('begge parametre','SELECT public.public_slaegt_udsnit(920101,920001)','UDSNIT_INPUT');
SELECT pk.kraev('grundlaget, ingen parameter','SELECT public.public_slaegt_udsnit_grundlag(NULL,NULL)','UDSNIT_INPUT');
SELECT pk.kraev('navneliste '||x,'SELECT public.public_navneliste('||x||')','NAVNELISTE_INPUT') FROM unnest(ARRAY['NULL','-1','1000']) x;
SELECT pk.kraev('aner '||x,'SELECT public.public_ane_kreds('||x||')','ANE_KREDS_INPUT') FROM unnest(ARRAY['NULL','''{}''','''{920001,920002,920003}''','''{920001,NULL}''','''{NULL}''','''{{920001,920002}}''']) x;
DO $$ BEGIN IF public.public_ane_kreds('{920001,920001}') IS DISTINCT FROM public.public_ane_kreds('{920001}') THEN RAISE EXCEPTION 'TEST_FAILED: samme person to gange'; END IF;
  IF public.public_ane_kreds('{920001,920034}') IS NOT NULL OR public.public_ane_kreds('{920034,920001}') IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED: den ene er skjult'; END IF; END $$;
RESET ROLE;
-- Beregningen forfra køres én gang pr. kald, og slet ikke, når den gemte tabel er frisk.
CREATE SEQUENCE pk.beregnet; GRANT USAGE ON pk.beregnet TO PUBLIC;
ALTER FUNCTION private.person_kilde_koordinat_beregn() RENAME TO person_kilde_koordinat_beregn_ret;
CREATE FUNCTION private.person_kilde_koordinat_beregn() RETURNS SETOF private.person_kilde_koordinat LANGUAGE plpgsql AS $$
BEGIN PERFORM nextval('pk.beregnet'); RETURN QUERY SELECT * FROM private.person_kilde_koordinat_beregn_ret(); END $$;
-- Den gemte tabel hører til den gamle beregning; her gælder den som frisk.
UPDATE private.koordinat_tilstand SET version=private.koordinat_version();
DO $$ DECLARE v bigint; j jsonb; BEGIN
  PERFORM nextval('pk.beregnet'); j:=public.public_slaegt_udsnit(920101); v:=nextval('pk.beregnet');
  IF v<>2 THEN RAISE EXCEPTION 'TEST_FAILED: beregnet, mens tabellen var frisk'; END IF;
  INSERT INTO private.koordinat_foraeldet DEFAULT VALUES;
  j:=public.public_slaegt_udsnit(920101); v:=nextval('pk.beregnet');
  IF v<>4 THEN RAISE EXCEPTION 'TEST_FAILED: beregnet % gange',v-3; END IF;
  j:=public.public_navneliste(231); v:=nextval('pk.beregnet');
  IF v<>6 THEN RAISE EXCEPTION 'TEST_FAILED: navnelisten beregnet % gange',v-5; END IF;
  j:=public.public_besiddelse_slaegter(); v:=nextval('pk.beregnet');
  IF v<>8 THEN RAISE EXCEPTION 'TEST_FAILED: besiddelserne beregnet % gange',v-7; END IF;
  j:=public.public_navneliste(999); v:=nextval('pk.beregnet');
  IF v<>9 THEN RAISE EXCEPTION 'TEST_FAILED: en tom del beregner slægtled'; END IF; END $$;
ROLLBACK;

-- Grupperne: en kæde i den værste orden, 1-3000-2999-…-2, må ikke tage en runde pr. led. To grupper og en ring holdes adskilt.
BEGIN; SET LOCAL statement_timeout='2s';
DO $$ BEGIN
  IF (SELECT count(*)||' '||max(gruppe) FROM private.udsnit_grupper(ARRAY(SELECT i FROM generate_series(2,3000) i),ARRAY(SELECT CASE i WHEN 3000 THEN 1 ELSE i+1 END::bigint FROM generate_series(2,3000) i)))<>'3000 1'
    THEN RAISE EXCEPTION 'TEST_FAILED: en lang kæde'; END IF;
  IF (SELECT string_agg(knude||':'||gruppe,' ' ORDER BY knude) FROM private.udsnit_grupper('{5,6,7,-9,4}','{6,7,5,3,4}'))<>'-9:-9 3:-9 4:4 5:5 6:5 7:5' THEN RAISE EXCEPTION 'TEST_FAILED: ring og to grupper'; END IF;
  IF EXISTS (SELECT 1 FROM private.udsnit_grupper(NULL,NULL)) THEN RAISE EXCEPTION 'TEST_FAILED: ingen kanter'; END IF; END $$;
ROLLBACK;

-- Led: 930000 er i en slægt, og de næste er gift med hinanden i en kæde uden slægt. 940000 har en lige linje af aner; 940000-940002 er i kernen og kanten.
BEGIN; SET LOCAL session_replication_role=replica;
INSERT INTO slaegt(id,navn,sorteringsnavn,slug) VALUES (930001,'Prøve K','Prøve K','proeve-k'),(930002,'Prøve L','Prøve L','proeve-l'),(930003,'Prøve M','Prøve M','proeve-m'),(930004,'Prøve N','Prøve N','proeve-n');
INSERT INTO person(id,visning_navn,levende) SELECT i,'Prøve',false FROM generate_series(930000,930100) i UNION ALL SELECT i,'Prøve',false FROM generate_series(940000,940101) i
  UNION ALL SELECT i,'Prøve',false FROM generate_series(950000,957999) i UNION ALL SELECT i,'Prøve',false FROM generate_series(960000,960100) i UNION ALL VALUES (930200,'Prøve',false);
-- Lige efter det 100. led står en levende person: han må hverken give fejl eller stå i svaret.
INSERT INTO person(id,visning_navn,levende) SELECT i,'Prøve',true FROM unnest(ARRAY[930101,930201,940102]) i;
INSERT INTO person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (930000,930001,'editorial'),(940000,930002,'editorial'),(950000,930003,'editorial'),(960000,930004,'editorial');
INSERT INTO person_slaegt_membership(person_id,slaegt_id,membership_kind) VALUES (940001,920101,'editorial');
INSERT INTO family(id) SELECT i FROM generate_series(930001,930100) i UNION ALL SELECT i FROM generate_series(940001,940102) i UNION ALL VALUES (950000),(930101),(930200),(930201);
INSERT INTO family_member(family_id,person_id,rolle) SELECT i,i-1,'partner' FROM generate_series(930001,930100) i UNION ALL SELECT i,i,'partner' FROM generate_series(930001,930100) i
  UNION ALL SELECT i,i-1,'barn' FROM generate_series(940001,940102) i UNION ALL SELECT i,i,'partner' FROM generate_series(940001,940102) i
  UNION ALL SELECT 950000,i,CASE WHEN i=950000 THEN 'partner' ELSE 'barn' END FROM generate_series(950000,957999) i;
-- 930200 er gift med 930001 og dermed 100 led fra 930100, som 930000 er.
INSERT INTO family_member(family_id,person_id,rolle) VALUES (930101,930100,'partner'),(930101,930101,'partner'),(930200,930001,'partner'),(930200,930200,'partner'),
  (930201,930200,'partner'),(930201,930201,'partner');
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT i,'person',i,'person',i-1,'samme_som' FROM generate_series(960001,960100) i;
INSERT INTO conclusion(id,target_type,target_id,status) SELECT i,'relation',i,'afklaret' FROM generate_series(960001,960100) i;
INSERT INTO estate(id,navn) OVERRIDING SYSTEM VALUE VALUES (930001,'Prøve');
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (930101,'person',930100,'estate',930001,'ejer');
SET LOCAL ROLE anon;
DO $$ BEGIN IF jsonb_path_query_first(public.public_besiddelse_slaegter(),'$.besiddelser[*] ? (@.estate_id==930001).slaegter') IS DISTINCT FROM '[930001]' THEN RAISE EXCEPTION 'TEST_FAILED: 100 led til et gods'' slægt'; END IF;
  IF pk.antal(public.public_slaegt_udsnit(930001),'personer')<>102 THEN RAISE EXCEPTION 'TEST_FAILED: kæden er afkortet'; END IF;
  IF pk.antal(public.public_slaegt_udsnit(930002),'personer')<>102 THEN RAISE EXCEPTION 'TEST_FAILED: anerne er afkortet'; END IF;
  IF pk.antal(public.public_slaegt_udsnit(930003),'personer')<>8000 THEN RAISE EXCEPTION 'TEST_FAILED: 8.000 poster er afkortet'; END IF;
  IF pk.antal(public.public_slaegt_udsnit(930004),'personer')<>101 THEN RAISE EXCEPTION 'TEST_FAILED: personens poster er afkortet'; END IF;
  -- Den sidste i kæden finder sin slægt i den anden ende.
  IF public.public_slaegt_udsnit(p_person_id=>930100)->'slaegter'<>'[930001]' THEN RAISE EXCEPTION 'TEST_FAILED: slægten 100 led væk'; END IF; END $$;
RESET ROLE;
-- Én mere af hver, og de levende bliver synlige.
UPDATE person SET levende=false WHERE id IN (930101,930201,940102);
INSERT INTO person(id,visning_navn,levende) SELECT i,'Prøve',false FROM unnest(ARRAY[958000,960101]) i;
INSERT INTO family_member(family_id,person_id,rolle) VALUES (950000,958000,'barn');
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (960101,'person',960101,'person',960100,'samme_som');
INSERT INTO conclusion(id,target_type,target_id,status) VALUES (960101,'relation',960101,'afklaret');
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (930102,'person',930101,'estate',930001,'ejer');
SET LOCAL ROLE anon;
SELECT pk.kraev('101 led til et gods'' slægt','SELECT public.public_besiddelse_slaegter()','UDSNIT_LED');
SELECT pk.kraev('101 led i kernen','SELECT public.public_slaegt_udsnit(930001)','UDSNIT_LED');
SELECT pk.kraev('101 led til slægten','SELECT public.public_slaegt_udsnit(p_person_id=>930101)','UDSNIT_LED');
SELECT pk.kraev('for mange led af aner','SELECT public.public_slaegt_udsnit(930002)','UDSNIT_LED');
SELECT pk.kraev('8.001 poster','SELECT public.public_slaegt_udsnit(930003)','UDSNIT_STOR');
SELECT pk.kraev('101 led mellem en persons poster','SELECT public.public_slaegt_udsnit(930004)','UDSNIT_LED');
ROLLBACK;

-- Anekredsen: 970000 har 599 ægtefæller, 980000 har 60 led af aner, og 990000 har 60 led mellem sine poster. Lige efter står en levende.
BEGIN; SET LOCAL session_replication_role=replica;
INSERT INTO person(id,visning_navn,levende) SELECT i,'Prøve',i=970600 FROM generate_series(970000,970600) i UNION ALL SELECT i,'Prøve',i=980061 FROM generate_series(980000,980061) i
  UNION ALL SELECT i,'Prøve',false FROM generate_series(990000,990060) i;
INSERT INTO family(id) SELECT i FROM generate_series(980001,980061) i UNION ALL VALUES (970000);
INSERT INTO family_member(family_id,person_id,rolle) SELECT 970000,i,'partner' FROM generate_series(970000,970600) i
  UNION ALL SELECT i,i-1,'barn' FROM generate_series(980001,980061) i UNION ALL SELECT i,i,'partner' FROM generate_series(980001,980061) i;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT i,'person',i,'person',i-1,'samme_som' FROM generate_series(990001,990060) i;
INSERT INTO conclusion(id,target_type,target_id,status) SELECT i,'relation',i,'afklaret' FROM generate_series(990001,990060) i;
SET LOCAL ROLE anon;
DO $$ BEGIN IF pk.antal(public.public_ane_kreds('{970000}'),'personer')<>600 THEN RAISE EXCEPTION 'TEST_FAILED: 600 poster er afkortet'; END IF;
  IF pk.antal(public.public_ane_kreds('{980000}'),'personer')<>61 THEN RAISE EXCEPTION 'TEST_FAILED: 60 led af aner er afkortet'; END IF;
  IF pk.antal(public.public_ane_kreds('{990000}'),'personer')<>61 THEN RAISE EXCEPTION 'TEST_FAILED: 60 led mellem poster er afkortet'; END IF; END $$;
RESET ROLE;
UPDATE person SET levende=false WHERE id IN (970600,980061);
INSERT INTO person(id,visning_navn,levende) VALUES (990061,'Prøve',false);
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (990061,'person',990061,'person',990060,'samme_som');
INSERT INTO conclusion(id,target_type,target_id,status) VALUES (990061,'relation',990061,'afklaret');
SET LOCAL ROLE anon;
SELECT pk.kraev('601 poster i anekredsen','SELECT public.public_ane_kreds(''{970000}'')','ANE_KREDS_STOR');
SELECT pk.kraev('61 led af aner','SELECT public.public_ane_kreds(''{980000}'')','ANE_KREDS_LED');
SELECT pk.kraev('61 led mellem poster','SELECT public.public_ane_kreds(''{990000}'')','ANE_KREDS_LED');
ROLLBACK;

-- Navnelisten: 1.300 i samme del, fordi hjælpeopslagene kun tager 600 ad gangen. 1003999 er delens sidste nummer, og 1000500 er stifter af
-- linjen A9. I A8 går et kendt led forud for et ukendt, i A7 en post uden nummer forud for nr. 1 og i A6 »B« forud for »a«. Resten bruger linjerne fra næste del.
BEGIN; SET LOCAL session_replication_role=replica;
INSERT INTO person(id,visning_navn,levende) SELECT i,'Prøve',false FROM generate_series(1000000,1001299) i UNION ALL SELECT i,'Prøve',false FROM unnest(ARRAY[1003999,1004000,1004001,1004002,1004003]) i;
INSERT INTO private.person_kilde_koordinat(person_id,source_id,legacy_line_code,printed_number,generation_local)
  SELECT i,920001,'A9',i-1000000,CASE i WHEN 1000500 THEN 1 ELSE 2 END FROM generate_series(1000000,1001299) i UNION ALL VALUES (1004000,920001,'A9',5000,3);
INSERT INTO private.person_kilde_koordinat(person_id,source_id,legacy_line_code,printed_number,printed_number_label,generation_local) VALUES
  (1000010,920002,'A8',1,NULL,NULL),(1000020,920002,'A8',2,NULL,3),(1004001,920002,'A8',3,NULL,9),
  (1000030,920002,'A7',1,NULL,2),(1000040,920002,'A7',NULL,NULL,2),(1004002,920002,'A7',3,NULL,9),
  (1000050,920002,'A6',NULL,'a',2),(1000060,920002,'A6',NULL,'B',2),(1004003,920002,'A6',NULL,'c',9);
DELETE FROM private.koordinat_foraeldet; UPDATE private.koordinat_tilstand SET version=private.koordinat_version();
SET LOCAL ROLE anon;
DO $$ DECLARE j jsonb:=public.public_navneliste(251); s jsonb:=public.public_navneliste(252); BEGIN
  IF pk.antal(j,'personer')<>1301 OR pk.antal(j,'koordinater')<>1306 THEN RAISE EXCEPTION 'TEST_FAILED: 1.300 personer i én del: % og %',pk.antal(j,'personer'),pk.antal(j,'koordinater'); END IF;
  IF jsonb_path_query_array(s,'$.koordinater[*].person_id')<>'[1000020, 1000040, 1000060, 1000500, 1004000, 1004001, 1004002, 1004003]' THEN RAISE EXCEPTION 'TEST_FAILED: stifterne i en anden del: %',jsonb_path_query_array(s,'$.koordinater[*].person_id'); END IF;
  IF public.public_navneliste(0)->'dele'<>'252' THEN RAISE EXCEPTION 'TEST_FAILED: antal dele'; END IF; END $$;
RESET ROLE; UPDATE person SET levende=true WHERE id>=1004000; SET LOCAL ROLE anon;
DO $$ DECLARE s jsonb:=public.public_navneliste(252); BEGIN
  IF public.public_navneliste(0)->'dele'<>'251' THEN RAISE EXCEPTION 'TEST_FAILED: antallet af dele røber en skjult'; END IF;
  IF s->'personer'<>'[]' OR s->'koordinater'<>'[]' THEN RAISE EXCEPTION 'TEST_FAILED: en del med kun en skjult: %',s; END IF; END $$;
RESET ROLE; UPDATE person SET levende=true; SET LOCAL ROLE anon;
DO $$ BEGIN IF public.public_navneliste(0)<>'{"version":1,"del":0,"dele":1,"samme_som":[],"kontrolraekker":[]}' THEN
  RAISE EXCEPTION 'TEST_FAILED: ingen synlige'; END IF; END $$;
ROLLBACK;
SQL

# Alle par af disse prøves; de rammer hvert tilfælde i testdata.
par=1,2,3,8,11,13,15,20,21,22,24,25,26,30,32,33,34,35,36,41,44,50,51,53,56,57,59,60,65,67,70,72,73,80,81,90,91,100,101,113,114,131,133,135,137,140
# hent <base> <rolle> <fil> [sql før rolleskiftet] [sql før funktionerne] [par] [hver n'te person til anekredsen]: det, kalderen selv kan læse, medlemskaberne hentet som ejer, og databasens
# svar for hver slægt og hver person i basen, også dem, kalderen ikke må se, og et nummer, der ikke findes.
hent() {
  local r=anon uid=''; case $2 in medlem) r=authenticated;; redaktion) r=authenticated; uid=$red;; esac
  p "$1" -At > "$3" 2> "$3.err" <<SQL || { tail -3 "$3.err" >&2; fail "$1 som $2"; }
-- Med par spørges der kun om dem.
SELECT coalesce(string_agg(i::text,','),'') AS personer FROM (SELECT id AS i FROM person UNION ALL SELECT max(id)+7 FROM person) x WHERE '${6:-}'='' \gset
SELECT coalesce(string_agg(id::text,','),'') AS spurgte FROM unnest(ARRAY[:personer]::bigint[]) id WHERE id%${7:-1}=0 \gset
SELECT coalesce(string_agg(i::text,','),'') AS slaegter FROM (SELECT id AS i FROM slaegt UNION ALL SELECT max(id)+7 FROM slaegt) x WHERE '${6:-}'='' \gset
BEGIN; ${4:-}
SELECT 'redaktion|'||('$2'='redaktion');
SELECT 'skjulte|'||CASE WHEN '$2'='redaktion' THEN '[]' ELSE (SELECT coalesce(jsonb_agg(id),'[]')::text FROM person WHERE NOT entitet_offentlig('person',id)) END;
SELECT 'medlemskaber|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',m.person_id,'slaegt_id',m.slaegt_id,'art',m.membership_kind,
  'linjers',ARRAY(SELECT l.slaegt_id FROM person_lineage_membership pl JOIN lineage l ON l.id=pl.lineage_id WHERE pl.person_id=m.person_id))
  ORDER BY m.person_id,m.slaegt_id),'[]')::text FROM person_slaegt_membership m);
SELECT 'slaegter|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'status',status,'slug',slug,'navn',navn) ORDER BY id),'[]')::text FROM slaegt);
SELECT set_config('request.jwt.claim.sub','$uid',true) \g /dev/null
SET LOCAL ROLE $r;
SELECT 'fuld|'||pk.fuld()::text;
SELECT 'uden_linje|'||(public.public_slaegt_personer()->'slaegter_uden_linje')::text;
SELECT 'godser|'||(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]')::text FROM public.estate);
SELECT 'ejere|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('estate_id',objekt_id,'person_id',subjekt_id,'rolle',rolle) ORDER BY id),'[]')::text
  FROM public.relation WHERE subjekt_type='person' AND objekt_type='estate');
${5:-}
SELECT 'besiddelser|'||public.public_besiddelse_slaegter()::text;
SELECT 'slægt '||i||'|'||coalesce(public.public_slaegt_udsnit(p_slaegt_id=>i)::text,'null') FROM unnest(ARRAY[:slaegter]::bigint[]) i;
SELECT 'person '||i||'|'||coalesce(public.public_slaegt_udsnit(p_person_id=>i)::text,'null') FROM unnest(ARRAY[:personer]::bigint[]) i;
-- 0 er hovedet, 1 og 231 har personer, 2 og 230 er tomme, 232 og 999 ligger efter den sidste.
SELECT 'navne '||n||'|'||coalesce(public.public_navneliste(n)::text,'null') FROM unnest(ARRAY[0,1,2,230,231,232,999]) n WHERE '${6:-}'='';
-- Hver person alene og sammen med den næste i basen.
SELECT 'aner '||i||'|'||coalesce(public.public_ane_kreds(ARRAY[i])::text,'null') FROM unnest(ARRAY[:spurgte]::bigint[]) i;
SELECT 'aner '||i||' '||j||'|'||coalesce(public.public_ane_kreds(ARRAY[i,j])::text,'null') FROM (SELECT i,lead(i) OVER (ORDER BY i) AS j FROM unnest(ARRAY[:spurgte]::bigint[]) i) x
  WHERE j IS NOT NULL;
SELECT 'aner '||a||' '||b||'|'||coalesce(public.public_ane_kreds(ARRAY[a,b])::text,'null') FROM (SELECT 920000+x AS a,920000+y AS b
  FROM unnest(ARRAY[${6:-}]::bigint[]) x CROSS JOIN unnest(ARRAY[${6:-}]::bigint[]) y WHERE x>y) z;
ROLLBACK;
SQL
}
# Tabellen venter på ombygning: et mærke står, og den gemte tabel er bevidst forkert, så et svar derfra ville blive opdaget.
venter="INSERT INTO private.koordinat_foraeldet DEFAULT VALUES; UPDATE private.person_kilde_koordinat SET printed_number=777777,generation_local=NULL,legacy_line_code='I';"
# De gemte planer smides ud, så rækkernes orden ikke kommer af et indeks.
uindekseret="DISCARD PLANS; SET LOCAL enable_indexscan=off; SET LOCAL enable_indexonlyscan=off; SET LOCAL enable_bitmapscan=off;"
# 4 og 44 er i A's kerne, 6 og 9 i kanten, 10 og 86 er aner, 116 er stifter, 83 og 51 er en persons anden post.
levende="UPDATE person SET levende=true WHERE id IN (920004,920044,920006,920009,920010,920086,920116,920083,920051) OR id%17=3;"
# Hver person i basen ejer sit eget gods: så regnes slægterne for alle personer på én gang.
ejere="INSERT INTO estate(id,navn) OVERRIDING SYSTEM VALUE SELECT 5000000+id,'Prøve' FROM person; INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT 5000000+id,'person',id,'estate',5000000+id,'ejer' FROM person;"
for r in gaest medlem redaktion; do
  job=()
  for d in "$dbu" "$dba"; do
    # Uden indeks koster en anekreds i den store base sekunder, fordi tabellernes regler slår op for hver række; dér spørges hver 60.
    f="$tmp/${d##*_}-$r"; n=1; [ "$d" = "$dba" ] && n=60
    hent "$d" $r "$f" & job+=($!); hent "$d" $r "$f-uindekseret" "" "$uindekseret" "" $n & job+=($!)
    # Disse to ændrer de samme rækker og venter på hinanden; de køres derfor efter hinanden.
    { hent "$d" $r "$f-venter" "$venter" && hent "$d" $r "$f-levende" "$levende" && hent "$d" $r "$f-ejere" "$ejere" "" 1 &&
      hent "$d" $r "$f-ejereskjult" "$ejere $levende $venter" "" 1; } & job+=($!)
  done
  hent "$dbu" $r "$tmp/u-$r-par" "" "" $par & job+=($!)
  # Kun hver syvende ejer noget: ellers er alle på vejen til en slægt selv ejere, og så prøves vandringen ikke.
  { for k in 0 1 2 3 4 5 6; do hent "$dbu" $r "$tmp/u-$r-ejere$k" "${ejere//FROM person/FROM person WHERE id%7=$k}" "" 1 || exit 1; done; } & job+=($!)
  for j in "${job[@]}"; do wait "$j" || fail "$r"; done
done

PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=tests/sql python3 - "$tmp" "$skriv" <<'PY' || fail "facit"
import collections, json, sys
from udsnit_622_facit import DEL, REGLER, Facit, ider

def laes(navn):
    d = {}
    for linje in open(f'{sys.argv[1]}/{navn}', encoding='utf-8'):
        k, _, v = linje.rstrip('\n').partition('|'); d[k] = json.loads(v)
    for k in ('personer', 'familiemedlemmer', 'koordinater'): d['fuld'][k] = d['fuld'][k] or []
    return d

def alt(d, uden=None):
    """Alle svar på alle spørgsmål."""
    f = Facit(d, uden); s = f.synlige
    return {**{('slægt', x['id']): f.udsnit(slaegt=x['id']) for x in d['slaegter']}, **{('person', x): f.udsnit(person=x) for x in s},
            **{('aner', x): f.ane_kreds([x]) for x in s}, **{('navne', n): f.navneliste(n) for n in sorted({x // DEL + 1 for x in s} | {0, 2})}, 'besiddelser': f.besiddelser()}

def ens(hvad, fik, ventede):
    if fik != ventede: sys.exit(f'{hvad}: {fik}, ventede {ventede}')

ROLLER, TILSTANDE = ('gaest', 'medlem', 'redaktion'), ('', '-venter', '-levende', '-uindekseret', '-par', '-ejere', '-ejereskjult', *(f'-ejere{k}' for k in range(7)))
data = {(b, r): laes(f'{b}-{r}') for b in 'ua' for r in ROLLER}
for (b, r), d in data.items():
    svar = alt(d); skjulte = set(d['skjulte'])
    if r != 'redaktion' and not skjulte: sys.exit(f'{b} {r}: ingen skjulte i testdata')
    for k, v in svar.items():
        if ider(v if isinstance(v, dict) else None) & skjulte: sys.exit(f'{b} {r}: {k} nævner en skjult')
    f = Facit(d)
    for x in f.synlige:  # vises personen under præcis én slægt, er han i dens udsnit; ellers ville han få et træ uden sig selv
        if x not in {q['id'] for q in f.udsnit(person=x)['personer']}: sys.exit(f'{b} {r}: {x} mangler i sit eget udsnit')
    print(f'OK facit {b} {r}: {len(svar)} svar, {len(skjulte)} skjulte')
for b in 'ua': ens(f'{b}: medlem = gæst', alt(data[b, 'medlem']) == alt(data[b, 'gaest']), True)

# Svarene skrevet ud i hånden efter stamtræerne i fixtures/udsnit-622-data.sql. Tal under 1000 er 920000 + tallet.
N, A, B, C = 920000, 920101, 920102, 920103
g, red = Facit(data['u', 'gaest']), Facit(data['u', 'redaktion'])
kort = lambda l: sorted(x - N for x in l)
def delt(svar): alle, kant = {p['id'] for p in svar['personer']}, set(svar['kant']); return kort(alle - kant), kort(kant)
r = lambda *par: [x for a, b in par for x in range(a, b + 1)]
a_kerne = r((1, 5), (20, 26), (33, 33), (40, 42), (44, 45), (48, 48), (50, 62), (64, 69), (80, 83), (90, 93), (100, 101), (110, 112), (114, 115), (117, 123), (125, 128), (130, 140))
a_kant = r((6, 12), (14, 14), (84, 87), (94, 97))
ens('A for gæst', delt(g.udsnit(slaegt=A)), (a_kerne, a_kant))
ens('A for redaktør', delt(red.udsnit(slaegt=A)), (sorted(set(a_kerne) - {42, 44, 45, 119, 120} | {34, 35, 36, 37, 124}), sorted(a_kant + [42, 119, 120])))
b_kerne = r((1, 15), (20, 26), (50, 54), (60, 62), (64, 65), (80, 87), (90, 97), (110, 112), (116, 116), (125, 128), (135, 137))
ens('B for gæst', delt(g.udsnit(slaegt=B)), (b_kerne, []))
ens('C', (g.udsnit(slaegt=C), delt(red.udsnit(slaegt=C))[0]), (None, [40, 41, 42, 44, 45, 117, 118, 119, 120]))
ens('ukendt slægt, skjult og ukendt person', (g.udsnit(slaegt=N + 999), g.udsnit(person=N + 34), g.udsnit(person=N + 999)), (None, None, None))
ens('slægter for gæst', {n: g.slaegter(N + n) for n in (1, 2, 20, 21, 25, 30, 35, 41, 44, 51, 53, 57, 59, 60, 66, 68, 82, 101, 110, 113, 114, 118, 120, 121, 122, 123, 125, 126, 127, 128, 131, 133, 134, 135, 139, 140)},
    {1: [A], 2: [A, B], 20: [A, B], 21: [A, B], 25: [A, B], 30: [], 35: [], 41: [A], 44: [A], 51: [B], 53: [B], 57: [A], 59: [A], 60: [B], 66: [A], 68: [A], 82: [B],
     101: [A], 110: [A], 113: [], 114: [], 118: [A], 120: [A], 121: [A], 122: [A], 123: [A], 125: [A], 126: [A, B], 127: [A], 128: [B],
     131: [A], 133: [A], 134: [A], 135: [A, B], 139: [A], 140: [A]})
ens('slægter for redaktør', {n: red.slaegter(N + n) for n in (35, 41, 44, 118, 120)}, {35: [A], 41: [C], 44: [C], 118: [C], 120: [C]})
ens('person med én slægt får slægtens udsnit', g.udsnit(person=N + 59) == g.udsnit(slaegt=A), True)
ens('person med to slægter', [delt(g.udsnit(person=N + n)) for n in (25, 2, 20)], [([25, 26], []), ([1, 2, 3, 4, 5], [6, 7, 8, 9, 10, 11, 12, 14]), ([20, 21, 22, 23, 24], [])])
ens('person uden slægt', [delt(g.udsnit(person=N + n)) for n in (30, 113, 35)], [([30, 31, 32], []), ([113], []), ([35, 36, 37], [])])
u = g.udsnit(slaegt=A)
ens('stifterne', [kort({k['person_id'] for k in u['koordinater']}).count(n) for n in (1, 8, 116)], [1, 1, 1])
ens('stifterens øvrige kilder', ([k['source_id'] for k in u['koordinater'] if k['person_id'] == N + 116], [k['source_id'] for k in g.udsnit(slaegt=B)['koordinater'] if k['person_id'] == N + 116]),
    ([920002], [4, 920002]))
ens('evidens i A', [[f['subjekt_id'] - N for f in u[k]['fakta']] for k in ('skilsmisser', 'foedenavne', 'foraeldre_ukendt')], [[1, 5], [2, 11], [10]])
ens('henvisninger i A', [h['assertion_id'] for h in u['foraeldre_ukendt']['henvisninger']], [920107])
ens('postmarkeringer i A', [(m['subjekt_id'] - N, m['objekt_id'] - N) for m in u['postmarkeringer']], [(4, 2), (5, 3)])
ens('ugifte familier i A', [x - N for x in u['ugifte_familier']], [2, 26])
ens('uden linje i A', ([x['person_id'] - N for x in u['slaegter_uden_linje']], [x['person_id'] - N for x in red.udsnit(slaegt=A)['slaegter_uden_linje']]), ([67], [41, 67]))
aner = lambda *n: (lambda s: s and kort(p['id'] for p in s['personer']))(g.ane_kreds([N + x for x in n]))
ens('anekredse', [aner(1), aner(1, 30), aner(80), aner(90), aner(57), aner(100), aner(114), aner(1, 34)],
    [[1, 2, 3, 4, 8, 9, 10, 11], [1, 2, 3, 4, 8, 9, 10, 11, 30, 31], r((80, 87)), r((90, 97)), [55, 56, 57, 58], [100, 101], [114], None])
kontrol = {}
for m in g.navneliste(0)['kontrolraekker']:
    if m['family_id'] > N: kontrol.setdefault(m['family_id'] - N, []).append(m['person_id'] - N)
ens('kontrolrækker', kontrol, {9: [21, 24], 21: [57, 58], 28: [70, 71, 72], 29: [80, 82], 30: [81, 83], 31: [82, 84], 32: [83, 85], 33: [84, 86], 34: [85, 87],
                               35: [90, 92], 36: [91, 93], 37: [92, 94], 38: [93, 95], 39: [94, 96], 40: [95, 97]})
ens('navnelistens dele', (sorted(g.navneliste(0)), g.navneliste(0)['dele'], g.navneliste(2)['personer'], g.navneliste(2)['koordinater'], 'dele' in g.navneliste(231)),
    (['del', 'dele', 'kontrolraekker', 'samme_som', 'version'], 231, [], [], False))
ens('navnelistens personer', sorted(p['id'] for n in range(1, 232) for p in g.navneliste(n)['personer']), sorted(g.synlige))
ens('er_barn', [n for n in (1, 2, 114) if {p['id']: p['er_barn'] for p in g.navneliste(231)['personer']}[N + n]], [2, 114])
bes = lambda f: {b['estate_id'] - N: b['slaegter'] for b in f.besiddelser()['besiddelser'] if b['estate_id'] > N}
ens('besiddelser', bes(g), {1: [B], 2: [A], 3: [], 4: [], 5: [A, B], 6: [], 7: [], 8: [B], 9: [B]})
ens('redaktørens besiddelse med en levende ejer', bes(red)[3], [A])
print('OK svarene i hånden')

# Slås én regel fra, skal svaret ændre sig. Ellers rummer testdata ikke tilfældet, og en funktion uden reglen ville bestå.
rigtig = alt(data['u', 'gaest'])
blinde = [x for x in REGLER if alt(data['u', 'gaest'], x) == rigtig]
if blinde: sys.exit(f'testdata opdager ikke, hvis reglen mangler: {blinde}')
print(f'OK {len(REGLER)} regler slået fra én ad gangen')

# Databasens svar til klientens prøve. Hver række står én gang, i `fuld`; svarene nævner den ved dens plads dér, og ens svar står én gang.
def pladser(svar, fuld):
    if isinstance(svar, dict): return {k: pladser(v, fuld[k]) for k, v in svar.items() if k not in ('version', 'slaegter', 'kant')} | {k: svar[k] for k in ('slaegter', 'kant') if k in svar}
    nr = {json.dumps(x, sort_keys=True): i for i, x in enumerate(fuld)}
    return [nr[json.dumps(x, sort_keys=True)] for x in svar]
d, par = data['u', 'gaest'], laes('u-gaest-par')
ens('par og enkelte er hentet af samme base', par['fuld'], d['fuld'])
fuld = {**d['fuld'], 'slaegter_uden_linje': d['uden_linje']}; nr, opslag = {}, {}
def gem(navn, v):
    if v is not None: v = json.dumps(pladser(v, fuld), sort_keys=True); v = nr.setdefault(v, len(nr))
    opslag[navn] = v
for k, v in d.items():
    if k.partition(' ')[0] in ('slægt', 'person') or k.partition(' ')[0] == 'aner' and k.count(' ') == 1: gem(k, v)
for i, (k, v) in enumerate((k, v) for k, v in par.items() if k.startswith('aner ')):
    if i % 9 == 0: gem(k, v)
def skriv(fil, slaegter):
    ny = {'slaegter': slaegter, 'ejere': d['ejere'], 'godser': d['godser'], 'besiddelser': d['besiddelser']['besiddelser'],
          'fuld': fuld, 'opslag': opslag, 'svar': [json.loads(x) for x in nr]}
    tekst = '{\n' + ',\n'.join(f'"{k}":{json.dumps(v, ensure_ascii=False, separators=(",", ":"))}' for k, v in ny.items()) + '\n}\n'
    if sys.argv[2]: open(fil, 'w', encoding='utf-8').write(tekst); print(f'SKREVET {fil}: {len(tekst) // 1000} kB, {len(nr)} forskellige svar på {len(opslag)} opslag')
    elif json.load(open(fil, encoding='utf-8')) != ny: sys.exit(f'{fil} er ikke databasens svar længere; kør testen med --skriv, og se ændringen igennem')
    else: print(f'OK {fil} er databasens svar')
skriv('tests/fixtures/udsnit-622.json', [s for s in d['slaegter'] if s['status'] in ('active', 'historical')])
# Redaktøren ser også det skjulte og de slægter, der ikke er udgivet; hendes sider er kun slægternes.
d = data['u', 'redaktion']; fuld = {**d['fuld'], 'slaegter_uden_linje': d['uden_linje']}; nr, opslag = {}, {}
for k, v in d.items():
    if k.startswith('slægt '): gem(k, v)
skriv('tests/fixtures/udsnit-622-redaktoer.json', d['slaegter'])

# Databasens svar for hver slægt og person, i alle roller og tilstande.
antal = collections.Counter()
for b in 'ua':
    for r in ROLLER:
        for t in TILSTANDE:
            if b == 'a' and (t == '-par' or t[-1:].isdigit()): continue
            d = laes(f'{b}-{r}{t}'); f = Facit(d); skjulte = set(d['skjulte'])
            for n, svar in d.items():
                art, _, nr = n.partition(' ')
                if art not in ('slægt', 'person', 'aner', 'navne', 'besiddelser'): continue
                v = f.besiddelser() if art == 'besiddelser' else f.navneliste(int(nr)) if art == 'navne' else f.ane_kreds([int(x) for x in nr.split()]) if art == 'aner' else f.udsnit(**{'slaegt' if art == 'slægt' else 'person': int(nr)})
                if svar != v:
                    felter = sorted(k for k in {**(v or {}), **(svar or {})} if (v or {}).get(k) != (svar or {}).get(k))
                    sys.exit(f'{b} {r}{t}: udsnittet for {n} afviger i {felter}')
                if ider(svar) & skjulte: sys.exit(f'{b} {r}{t}: udsnittet for {n} nævner {sorted(ider(svar) & skjulte)}')
                if '777777' in json.dumps(svar): sys.exit(f'{b} {r}{t}: {n} kom fra den gemte tabel, mens den ventede')
                antal[art if art in ('aner', 'navne', 'besiddelser') else 'udsnit', t or '-gemt', svar is not None] += 1
if len(laes('u-gaest-levende')['skjulte']) < len(data['u', 'gaest']['skjulte']) + 9: sys.exit('for få blev skjult')
for (a, t, svar), n in sorted(antal.items()):
    if n < (3 if a == 'besiddelser' else 15): sys.exit(f'kun {n} svar{t}')
for a, navn in (('udsnit', 'slægtsudsnit'), ('aner', 'anekredse'), ('navne', 'navnelister'), ('besiddelser', 'besiddelser')):
    print(f'OK {navn}: ' + ', '.join(f'{t[1:]} {antal[a, t, True]} svar og {antal[a, t, False]} uden svar' for t in ('-gemt', *TILSTANDE[1:]) if antal[a, t, True]))
for r in ROLLER:  # alle personer som ejere: mange forskellige svar, ellers prøver det intet
    if len({str(b['slaegter']) for b in laes(f'u-{r}-ejere')['besiddelser']['besiddelser']}) < 4: sys.exit('for få forskellige svar')

import re
from udsnit_622_facit import BESIDDELSE
appens = set(re.findall(r"'([^']+)'", re.search(r'BESIDDELSE_ROLLER[^=]*= \[([^\]]*)\]', open('packages/core/src/estates.ts').read()).group(1)))
krop = open('schema.sql').read().split('CREATE OR REPLACE FUNCTION public.public_besiddelse_slaegter()')[1].split('$$;')[0]
ens('ejerrollerne', (set(re.findall(r"'([^']+)'", re.search(r"lower\(r\.rolle\) IN \(([^)]*)\)", krop).group(1))), BESIDDELSE), (appens, appens))
print('OK ejerrollerne er appens')
PY

wait $lofter || fail "parametre og lofter"

# 8.000 ejere, 2.000 af dem i en slægt og resten i familier uden: svaret skal komme, før en gæst bliver afbrudt (3 sekunder). Én mere giver loftet.
p "$dbl" > /dev/null <<'SQL' || fail "8.000 ejere"
BEGIN;
SET LOCAL session_replication_role=replica;
DELETE FROM relation WHERE objekt_type='estate' OR rolle='samme_som';
DELETE FROM family_member;
INSERT INTO slaegt(id,navn,sorteringsnavn,slug) VALUES (970001,'Prøve O','Prøve O','proeve-o');
INSERT INTO estate(id,navn) OVERRIDING SYSTEM VALUE SELECT i,'Prøve' FROM generate_series(970001,970400) i;
INSERT INTO person(id,visning_navn,levende) SELECT i,'Prøve',false FROM generate_series(970001,978001) i;
INSERT INTO person_slaegt_membership(person_id,slaegt_id,membership_kind) SELECT i,970001,'editorial' FROM generate_series(970001,972000) i;
-- Tre i hver familie, og hver fjerde familie har en partner fra slægten.
INSERT INTO family(id) SELECT i FROM generate_series(970001,972000) i;
INSERT INTO family_member(family_id,person_id,rolle) SELECT 970001+(i-972001)/3,i,CASE WHEN i%3=0 THEN 'barn' ELSE 'partner' END FROM generate_series(972001,978000) i
  UNION ALL SELECT i,i,'partner' FROM generate_series(970001,972000,4) i;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT i,'person',i,'estate',970001+i%400,'ejer' FROM generate_series(970001,978000) i;
ANALYZE family_member; ANALYZE relation;
SET LOCAL ROLE anon;
SET LOCAL statement_timeout='2s';
DO $$ BEGIN IF (SELECT count(*) FROM jsonb_path_query(public.public_besiddelse_slaegter(),'$.besiddelser[*] ? (@.estate_id>970000 && @.slaegter[0]==970001)'))<>400 THEN
  RAISE EXCEPTION 'TEST_FAILED: 8.000 ejere giver ikke alle godser deres slægt'; END IF; END $$;
RESET ROLE; RESET statement_timeout;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES (978001,'person',978001,'estate',970001,'ejer');
SET LOCAL ROLE anon;
SELECT pk.kraev('8.001 ejere','SELECT public.public_besiddelse_slaegter()','UDSNIT_STOR');
ROLLBACK;
SQL
echo "OK parametre, én beregning og lofter"
echo UDSNIT_OK
