#!/usr/bin/env bash
# Lokal prøve af tools/koen på en frisk base med opdigtede personer (ikke koblet til CI).
# Kræver PGHOST som socket-mappe og zsh.  Basen droppes ved succes.
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${PGHOST:-}" in /*) ;; *) echo "KOEN_TEST: PGHOST skal være en socket-mappe" >&2; exit 2;; esac
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
export PGDATABASE="koen_liste_$$_$RANDOM" KOEN_TEST=1
uid=11000000-0000-0000-0000-00000000ca03
q() { psql -X -q -v ON_ERROR_STOP=1 "$@"; }
a() { psql -X -At -v ON_ERROR_STOP=1 -c "$1"; }
fail() { echo "KOEN_TEST_FAIL: $1 (base $PGDATABASE står tilbage)" >&2; exit 1; }
PGDATABASE=postgres createdb "$PGDATABASE"
{ q -f tests/sql/evidence-promotion-bootstrap.sql; q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; q -f schema.sql; q -f db-rls.sql
  { cat tests/sql/fixtures/kalder-matrix.sql; echo "SELECT pg_temp.km_kaldere();"; } | q; } >/dev/null 2>&1
# 1 far uden køn med eget slægtsnavn, 2 hans hustru af samme slægt, 3 deres søn (arver først navnet, når det ses, hvem der er faren), 4 har køn i forvejen, 5 har et andet køn, 6 kan være nulevende,
# 7 gift med 4 og læst som samme køn, 8 og 9 er samme person med hvert sit læste køn, 10 er gift med 5 og en uden køn (11),
# 12 er 3's hustru og selv en post, reglen ikke sætter, 13 er samme person som 15 (kvinde) gennem 14 uden køn.
q >/dev/null <<SQL
SET request.jwt.claim.sub='$uid';
INSERT INTO source(id,titel,udgave) VALUES (990001,'Prøvebog','1900');
INSERT INTO person(id,levende,koen) SELECT 9000+i, i=6, CASE i WHEN 4 THEN 'mand' WHEN 5 THEN 'kvinde' WHEN 15 THEN 'kvinde' END FROM generate_series(1,15) i;
INSERT INTO family(id) VALUES (9101),(9102),(9103),(9104),(9105);
INSERT INTO family_member(family_id,person_id,rolle) VALUES (9101,9001,'partner'),(9101,9002,'partner'),(9101,9003,'barn'),(9102,9004,'partner'),(9102,9007,'partner'),
  (9103,9003,'partner'),(9103,9012,'partner'),(9104,9005,'partner'),(9104,9010,'partner'),(9105,9010,'partner'),(9105,9011,'partner');
INSERT INTO lineage(source_id,kode,navn,slaegtsnavn) VALUES (990001,'X','Prøvelinje','Opdigtet');
INSERT INTO person_external_id(person_id,source_id,linje,nr) SELECT 9000+i,990001,'X',i FROM generate_series(1,3) i;
INSERT INTO relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',9008,'person',9009,'samme_som'),
  ('person',9013,'person',9014,'samme_som'),('person',9015,'person',9014,'samme_som');
SELECT red_upsert_fakta('person',p.id,'navn','Prøve '||p.id,p_kilde_fritekst=>'opdigtet') FROM person p WHERE id BETWEEN 9001 AND 9010;
SELECT red_upsert_fakta('person',9001,'slægtsnavn','Opdigtet-Gren',p_kilde_fritekst=>'opdigtet');
INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,status,principal_id)
  SELECT 'proeve',990001,p,private.reimport_canonical_json_sha256(p),'publiceret','$uid' FROM (SELECT jsonb_build_array(jsonb_build_object('profile_id','p','profile_sha256',repeat('0',64))) AS p) x;
INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256) VALUES (990001,'r','1','1','1',repeat('0',64));
INSERT INTO private.source_persona(source_id,persona_key,created_run_id) SELECT 990001,'P:'||i,(SELECT id FROM private.extraction_run WHERE source_id=990001) FROM generate_series(1,13) i;
BEGIN;
INSERT INTO private.source_persona_identity(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  SELECT id,9000+substr(persona_key,3)::int,'accepted',1,'{"a":1}','$uid','prøve',now() FROM private.source_persona WHERE source_id=990001 AND persona_key<>'P:11' AND persona_key<>'P:10';
INSERT INTO private.source_persona_identity_event(source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at)
  SELECT source_persona_id,canonical_person_id,decision_status,version,evidence,decided_by,decided_by_name,decided_at FROM private.source_persona_identity;
COMMIT;
SQL
cat > "$tmpd/l.json" <<'J'
{"import_key":"proeve","saettes":{"P:1":"mand","P:3":"mand","P:4":"mand","P:5":"mand","P:6":"mand","P:7":"mand","P:8":"mand","P:9":"kvinde","P:11":"mand","P:13":"mand"},"ikke_sat":["P:12"]}
J
snap() { a "SELECT string_agg(id-9000||'='||coalesce(koen,'-'), ',' ORDER BY id) FROM person WHERE id BETWEEN 9001 AND 9015"; }
foer=$(snap)
zsh tools/koen/koer.zsh "$tmpd/l.json" > "$tmpd/proeve" 2>&1 || { cat "$tmpd/proeve"; fail "prøven fejlede"; }
grep -q '^PRØVE: rullet tilbage' "$tmpd/proeve" && [ "$(snap)" = "$foer" ] || fail "prøven ændrede data"
zsh tools/koen/koer.zsh "$tmpd/l.json" --jeg-mener-det > "$tmpd/gem" 2>&1 || { cat "$tmpd/gem"; fail "kørslen fejlede"; }
[ "$(snap)" = "1=mand,2=kvinde,3=mand,4=mand,5=kvinde,6=-,7=-,8=-,9=-,10=-,11=-,12=-,13=-,14=-,15=kvinde" ] || { cat "$tmpd/gem"; fail "forkerte køn: $(snap)"; }
rap=$(tr -d ' \n+' < "$tmpd/gem")
for k in '"saettes":2' '"har_samme_koen":1' '"har_andet_koen":1' '"kan_vaere_nulevende":1' '"aegtefaelle_modsiger":1' '"samme_person_modsiger":3' '"poster_uden_person":1' '"kvinde":1' '"aegtefaelle_uden_koen":1' 'Opdigtet-Gren'; do
  case "$rap" in *"$k"*) ;; *) cat "$tmpd/gem"; fail "rapporten mangler $k";; esac
done
cs=$(a "SELECT id FROM change_set WHERE operation='red_set_koen' ORDER BY id DESC")
[ "$(echo "$cs" | wc -l | tr -d ' ')" = 2 ] || fail "ventede to ændringssæt, fik: $cs"
zsh tools/koen/koer.zsh "$tmpd/l.json" --jeg-mener-det > "$tmpd/igen" 2>&1 || fail "gentagelsen fejlede"
[ "$(a "SELECT count(*) FROM change_set WHERE operation='red_set_koen'")" = 2 ] || fail "gentagelsen skrev igen"
sed 's/proeve/ukendt/' "$tmpd/l.json" > "$tmpd/u.json"
echo '{"import_key":"proeve"}' > "$tmpd/tom.json"
for f in u tom; do   # en ukendt bog og en tom liste
  if zsh tools/koen/koer.zsh "$tmpd/$f.json" > "$tmpd/u" 2>&1; then fail "$f skulle stoppe"; fi
  grep -q 'KOEN_FEJL: ingen af en bogs poster' "$tmpd/u" || { cat "$tmpd/u"; fail "forkert fejl: $f"; }
done
for c in $cs; do q -c "SELECT set_config('request.jwt.claim.sub','$uid',false)" -c "SELECT red_fortryd_change_set($c)" >/dev/null; done
[ "$(snap)" = "$foer" ] || fail "fortryd gav ikke det gamle tilbage: $(snap)"
echo "KOEN_LISTE_TEST_OK"
[ "${BEHOLD:-}" = 1 ] && { cat "$tmpd/gem"; echo "$PGDATABASE"; } || PGDATABASE=postgres dropdb "$PGDATABASE"
