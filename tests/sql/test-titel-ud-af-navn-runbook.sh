#!/usr/bin/env bash
# Lokal prøve af docs/runbooks/2026-11-28-titel-ud-af-navn.sql på en frisk, syntetisk base (ikke koblet til CI).
# Bygger base (bootstrap + dblink + schema.sql + db-rls.sql + redaktør fra kalder-matrix), indsætter opdigtede personer,
# kører runbooken uden og med skriv, og afprøver red_fortryd_change_set. Basen droppes ved succes (kun den egne).
set -euo pipefail
cd "$(dirname "$0")/../.."
# Kun lokalt: afvis fjern vært (basen oprettes og droppes).
case "${PGHOST:-}" in ""|localhost|127.0.0.1|/*) ;; *) echo "TITEL_TEST: afviser ikke-lokal PGHOST" >&2; exit 2;; esac
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
db="titel_ud_af_navn_$$_$RANDOM"
uid=11000000-0000-0000-0000-00000000ca03
rb=docs/runbooks/2026-11-28-titel-ud-af-navn.sql
q() { local e; e=$(mktemp -p "$tmpd"); env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" 2>"$e" || { cat "$e" >&2; return 1; }; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
fail() { echo "TITEL_TEST_FAIL: $1 (base $db står tilbage)" >&2; exit 1; }
createdb "$db"
q -f tests/sql/evidence-promotion-bootstrap.sql >/dev/null
q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions' >/dev/null
q -f schema.sql >/dev/null; q -f db-rls.sql >/dev/null
{ cat tests/sql/fixtures/kalder-matrix.sql; echo "SELECT pg_temp.km_kaldere();"; } | q >/dev/null
# Opdigtede personer (alle navne er fiktive). fakt(pid, faktatype, værdi, status) opretter fact+assertion+conclusion.
q >/dev/null <<'SQL'
CREATE FUNCTION pg_temp.fakt(p bigint, t text, v text, s text DEFAULT 'afklaret') RETURNS void LANGUAGE plpgsql AS $$
DECLARE f bigint; a bigint;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',p,t) RETURNING id INTO f;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',f,v,true) RETURNING id INTO a;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
    VALUES ('fact',f,a,s,'test',current_date);
END $$;
INSERT INTO person(id,levende,koen) VALUES
  (9201,false,'kvinde'),(9202,false,'kvinde'),(9203,false,'mand'),(9204,false,'kvinde'),(9205,false,'kvinde'),
  (9206,false,'mand'),(9207,false,'mand'),(9208,false,'mand'),(9209,false,'kvinde'),(9210,false,'kvinde'),
  (9211,false,'mand'),(9212,false,'kvinde'),(9213,false,'mand'),(9214,false,'mand'),(9215,false,'mand'),(9216,false,'kvinde'),
  (9217,false,'mand'),(9218,false,'mand');
SELECT pg_temp.fakt(9201,'navn','Ida Marie rigsgrevinde von Probstein');
SELECT pg_temp.fakt(9202,'navn','Karen komtesse Testrup');
SELECT pg_temp.fakt(9203,'navn','Greve Hans Testrup');
SELECT pg_temp.fakt(9204,'navn','Anna, grevinde Testrup');
SELECT pg_temp.fakt(9205,'navn','Lise baronesse friherreinde Testrup');
SELECT pg_temp.fakt(9206,'navn','Karl fürst Testrup');
SELECT pg_temp.fakt(9207,'navn','Per baron Testrup'); SELECT pg_temp.fakt(9207,'titel','Greve');
SELECT pg_temp.fakt(9208,'navn','Jens baron Testrup'); SELECT pg_temp.fakt(9208,'titel','Baron','omstridt');
SELECT pg_temp.fakt(9209,'navn','Mia Sofie Comtesse Testrup'); SELECT pg_temp.fakt(9209,'titel','comtesse');
-- 9210: kvinde, egen titel = feminin af mandens titel (9211: greve) -> tjek_aegteskabstitel
SELECT pg_temp.fakt(9210,'navn','Eva grevinde Testrup'); SELECT pg_temp.fakt(9210,'titel','Grevinde');
SELECT pg_temp.fakt(9211,'navn','Gert Testrup'); SELECT pg_temp.fakt(9211,'titel','Greve');
SELECT pg_temp.fakt(9212,'navn','Dorte baronesse Testrup'); SELECT pg_temp.fakt(9212,'fødenavn','Andersen');
SELECT pg_temp.fakt(9213,'navn','Baronsen Testrup');
SELECT pg_temp.fakt(9214,'navn','Ole   greve Testrup til Fiktivgaard');
SELECT pg_temp.fakt(9215,'navn','Ib Testrup');
DO $$ DECLARE f bigint; a bigint; BEGIN
  SELECT id INTO f FROM fact WHERE subjekt_id=9215 AND faktatype='navn';
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',f,'Ib greve Testrup',true);
END $$;
SELECT pg_temp.fakt(9216,'navn','Rut  BARONESSE  Prøvehus'); SELECT pg_temp.fakt(9216,'fødenavn','prøvehus');
SELECT pg_temp.fakt(9217,'navn','Hans Testrup greve');
SELECT pg_temp.fakt(9218,'navn','Nils rigsfriherre Testrup');
INSERT INTO family(id) VALUES (9301);
INSERT INTO family_member(family_id,person_id,rolle) VALUES (9301,9210,'partner'),(9301,9211,'partner');
SQL
snap() { a "SELECT md5(string_agg(x, '|' ORDER BY x)) FROM (
  SELECT 'f'||id||subjekt_id||faktatype AS x FROM fact UNION ALL SELECT 'a'||id||coalesce(vaerdi_tekst,'') FROM assertion
  UNION ALL SELECT 'c'||id||coalesce(valgt_assertion_id,0)||coalesce(status,'') FROM conclusion) s"; }
fore=$(snap)
run() { env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" -v redaktoer_uid=$uid "$@" -f $rb; }
# Uden skriv: ROLLBACK, intet ændret.
run > $tmpd/proeve 2>&1 || { cat $tmpd/proeve; fail "prøvekørsel fejlede"; }
grep -q 'TITEL: ROLLBACK' $tmpd/proeve || fail "prøven rullede ikke tilbage"
[ "$(snap)" = "$fore" ] || fail "prøven ændrede data"
# Uden uid: stopper.
if env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" -f $rb >/dev/null 2>&1; then fail "uden uid skulle stoppe"; fi
# Med skriv.
run -v skriv=1 > $tmpd/skriv 2>&1 || { cat $tmpd/skriv; fail "skrivekørsel fejlede"; }
grep -q 'TITEL: COMMIT' $tmpd/skriv || fail "ikke committet"
# Valgt (afklaret) værdi pr. person og faktatype, sorteret; kun de skrevne ændres.
val() { a "SELECT coalesce(string_agg(a.vaerdi_tekst, ' / ' ORDER BY a.vaerdi_tekst),'-') FROM fact f JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status='afklaret' JOIN assertion a ON a.id=c.valgt_assertion_id WHERE f.subjekt_type='person' AND f.subjekt_id=$1 AND f.faktatype='$2'"; }
chk() { [ "$(val $1 $2)" = "$3" ] || fail "person $1 $2: forventede »$3«, fik »$(val $1 $2)«"; }
chk 9201 navn 'Ida Marie von Probstein'; chk 9201 titel 'Rigsgrevinde'; chk 9201 fødenavn 'von Probstein'
chk 9202 navn 'Karen Testrup'; chk 9202 titel 'Komtesse'; chk 9202 fødenavn 'Testrup'
chk 9209 navn 'Mia Sofie Testrup'; chk 9209 titel 'comtesse'; chk 9209 fødenavn 'Testrup'
chk 9203 navn 'Greve Hans Testrup'; chk 9204 navn 'Anna, grevinde Testrup'; chk 9205 navn 'Lise baronesse friherreinde Testrup'
chk 9206 navn 'Karl fürst Testrup'; chk 9218 navn 'Nils rigsfriherre Testrup'; chk 9207 navn 'Per baron Testrup'; chk 9207 titel 'Greve'; chk 9207 fødenavn '-'
chk 9208 navn 'Jens baron Testrup'; chk 9210 navn 'Eva grevinde Testrup'; chk 9210 fødenavn '-'
chk 9212 navn 'Dorte baronesse Testrup'; chk 9212 fødenavn 'Andersen'; chk 9213 navn 'Baronsen Testrup'
chk 9214 navn 'Ole   greve Testrup til Fiktivgaard'; chk 9215 navn 'Ib Testrup'; chk 9217 navn 'Hans Testrup greve'
chk 9216 navn 'Rut Prøvehus'; chk 9216 titel 'Baronesse'; chk 9216 fødenavn 'prøvehus'
# Gamle navne-påstande findes stadig (uforanderlige påstande slettes aldrig).
[ "$(a "SELECT count(*) FROM assertion WHERE vaerdi_tekst IN ('Ida Marie rigsgrevinde von Probstein','Karen komtesse Testrup','Mia Sofie Comtesse Testrup')")" = 3 ] || fail "gamle navne-påstande mangler"
# Visningscachen: ingen titelord i visning_navn for de skrevne; visning_titel sat.
[ "$(a "SELECT visning_navn||'|'||coalesce(visning_titel,'') FROM person WHERE id=9201")" = "Ida Marie von Probstein|Rigsgrevinde" ] || fail "visning 9201"
[ "$(a "SELECT visning_navn||'|'||coalesce(visning_titel,'') FROM person WHERE id=9202")" = "Karen Testrup|Komtesse" ] || fail "visning 9202"
[ "$(a "SELECT visning_navn||'|'||coalesce(visning_titel,'') FROM person WHERE id=9209")" = "Mia Sofie Testrup|comtesse" ] || fail "visning 9209"
# Ét ændringssæt med forventet label; titel sprunget over for 9209 (ingen ny titel-påstand), skrevet for 9201/9202.
[ "$(a "SELECT count(*) FROM change_set WHERE summary LIKE 'Titel ud af navnet%'")" = 1 ] || fail "forventede ét ændringssæt"
cs=$(a "SELECT max(id) FROM change_set WHERE summary LIKE 'Titel ud af navnet%'")
[ "$(a "SELECT summary FROM change_set WHERE id=$cs")" = "Titel ud af navnet (4 personer)" ] || fail "forkert ændringssæt-label"
[ "$(a "SELECT count(*) FROM fact WHERE subjekt_id=9209 AND faktatype='titel'")" = 1 ] || fail "9209 fik en ekstra titel-fakt"
# Idempotent: ny kørsel skriver 0.
run -v skriv=1 > $tmpd/igen 2>&1 || { cat $tmpd/igen; fail "gentagelsen fejlede"; }
tr -d ' \n+' < $tmpd/igen | grep -q '"skrevet":0' || fail "gentagelse skulle skrive 0"
[ "$(a "SELECT count(*) FROM change_set WHERE summary LIKE 'Titel ud af navnet%'")" = 1 ] || fail "gentagelsen åbnede et ændringssæt"
# Rapporten fra skrivekørslen.
rep=$(tr -d ' \n+' < $tmpd/skriv)
for k in '"kandidater":15' '"skrevet":4' '"titel_skrevet":3' '"foedenavn_skrevet":3' '"til_gods":1' '"titel_foerst_sidst":2' '"komma":1' '"flere_titelord":1' \
  '"fyrste_prins":2' '"eksisterende_titel":2' '"eksisterende_foedenavn":1' '"tjek_aegteskabstitel":1' \
  '"titel_foerst_sidst":[9203,9217]' '"til_gods":[9214]' '"komma":[9204]' '"flere_titelord":[9205]' '"fyrste_prins":[9206,9218]' \
  '"eksisterende_titel":[9207,9208]' '"eksisterende_foedenavn":[9212]' '"tjek_aegteskabstitel":[9210]'; do
  case "$rep" in *"$k"*) ;; *) echo "$rep" >&2; fail "rapporten mangler $k";; esac
done
case "$rep" in *Testrup*|*Probstein*) fail "rapporten rummer navne";; esac
# Fortryd: alt som før.
q -c "SELECT set_config('request.jwt.claim.sub','$uid',false)" -c "SELECT red_fortryd_change_set($cs)" >/dev/null \
  || fail "fortryd fejlede"
chk 9201 navn 'Ida Marie rigsgrevinde von Probstein'; chk 9201 titel '-'; chk 9201 fødenavn '-'
chk 9202 navn 'Karen komtesse Testrup'; chk 9209 navn 'Mia Sofie Comtesse Testrup'; chk 9209 titel 'comtesse'
[ "$(a "SELECT visning_navn FROM person WHERE id=9201")" = "Ida Marie rigsgrevinde von Probstein" ] || fail "fortryd gendannede ikke visning"
echo "TITEL_TEST_OK: prøve uændret; skriv ramte kun 9201/9202/9209/9216; gamle påstande bevaret; gentagelse 0; fortryd gendannede"
dropdb "$db"
