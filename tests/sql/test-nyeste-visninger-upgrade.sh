#!/usr/bin/env bash
# De to visninger af nyeste version uden DISTINCT ON: blokken nyeste-visninger alene på prods SQL. Blokvagt, før-kontrol, verify rød før og grøn
# efter, to installationer, katalogparitet mod frisk schema, samme rækker på opdigtede versioner, brug af indekset, tilbagerulning og fuld verify.
# Brug fra repo-roden: test-nyeste-visninger-upgrade.sh <database-præfiks>. Kun lokalt/CI; ingen data ud over opdigtede rækker.
# Ved fejl bliver baserne stående; en ny kørsel med samme præfiks fjerner først netop de seks, scriptet selv opretter (_f/_b/_p/_v/_i/_t).
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har.
set -euo pipefail
PROD_SQL=a9cdd90e5c5cc914c8db82b2ab369caf91840e22     # SQL'en i prod efter §130 (main 28/12), før blokken her
BLOK=nyeste-visninger
FOER=docs/runbooks/2026-12-28-nyeste-visninger-foer.sql
FORTRYD=docs/runbooks/2026-12-28-nyeste-visninger-ddl-fortryd.sql

fail() { echo "NYESTE_VISNINGER_UPGRADE_FAIL: $1" >&2; exit 1; }
name=${1:?database-praefiks}
[[ "$name" =~ ^[a-z][a-z0-9_]*$ && ${#name} -le 61 ]] || fail "ugyldigt databasepræfiks: $name"
dbf="${name}_f"; dbb="${name}_b"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"; dbt="${name}_t"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 0) Blokken står præcis én gang, sidst, uden egen transaktion; HEAD har ingen anden blok, som prods SQL mangler; visningerne er ordret schema.sql's.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $BLOK" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $BLOK" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $BLOK" ] || fail "blokken $BLOK skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $BLOK" "-- END $BLOK" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
for f in schema.sql db-rls.sql db-migrations.sql db-verify.sql; do
  git show "$PROD_SQL:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $PROD_SQL"
done
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $BLOK" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp -s "$tmp/blokke.head" "$tmp/blokke.base" || { diff "$tmp/blokke.base" "$tmp/blokke.head" >&2 || true; fail "HEAD har en blok, som prods SQL ikke har"; }
# Visningerne og indekserne i schema.sql er ordret blokkens (bortset fra CREATE OR REPLACE og IF NOT EXISTS); tilbagerulningens visninger er prods.
python3 -I - "$PWD" "$tmp" "$FORTRYD" <<'PY' || fail "schema.sql, blokken og tilbagerulningen passer ikke sammen"
import re, sys
from pathlib import Path
rod, tmp, fortryd = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
def dele(t):
    return {(m[1], m[2]): " ".join(m[3].split()) for m in re.finditer(r"^CREATE (?:OR REPLACE )?(VIEW|INDEX) (?:IF NOT EXISTS )?((?:private\.)?\w+)([^;]*);", t, re.M)}
blok, skema = dele((tmp / "deploy.sql").read_text()), dele((rod / "schema.sql").read_text())
base, gl = dele((tmp / "base-schema.sql").read_text()), dele((rod / fortryd).read_text())
ok = len(blok) == 5 and all(skema.get(k) == v for k, v in blok.items()) and len(gl) == 2 and all(base.get(k) == v for k, v in gl.items())
sys.exit(0 if ok else f"blok {sorted(blok)} fortryd {sorted(gl)}")
PY
skaer db-verify.sql "-- BEGIN-VERIFY $BLOK" "-- END-VERIFY $BLOK" > "$tmp/v-unit.sql"
[ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $BLOK" ] || fail "verify-enheden $BLOK mangler"
DDL=tools/nyeste-visninger-ddl/koer-blok.zsh
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$DDL" || fail "SHA_$1 i $DDL er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/v-unit.sql"; bundet FOER "$FOER"; bundet FORTRYD "$FORTRYD"
# Tørløbet opretter ingen forbindelse; det fanger fejl i selve kørescriptet.
command -v zsh > /dev/null || fail "zsh mangler; tørløbet af koer-blok.zsh kan ikke køres"
zsh "$DDL" > "$tmp/toerloeb.txt" 2>&1 || { cat "$tmp/toerloeb.txt" >&2; fail "tørløbet af koer-blok.zsh fejlede"; }
grep -q '^OK toerloeb: ' "$tmp/toerloeb.txt" || fail "tørløbet nåede ikke sin OK-linje"
echo "OK 0 blokken står sidst, er den eneste nye og svarer ordret til schema.sql, og koer-blok.zsh er bundet til filerne"

. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

p() { psql -X -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
q() { p "$1" -q "${@:2}" >/dev/null; }
deploy() { psql -X -1 -v ON_ERROR_STOP=1 -d "$1" "${@:2}" -f "$tmp/deploy.sql"; }
kat() { p "$1" -Atq -f tests/sql/inspect-catalog-parity.sql > "$2"; }
unit() {
  local out
  out=$(p "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -Fq "NOTICE:  OK: $BLOK — " <<<"$out" || fail "verify-enhedens OK-linje mangler på $1"
}
afvis() {
  local fejl=$1 out
  shift
  if out=$("$@" 2>&1); then fail "kaldet gik igennem, forventede fejl: $fejl"; fi
  grep -Fq "$fejl" <<<"$out" || { echo "$out" >&2; fail "kaldet fejlede uden: $fejl"; }
}
foer() { p "$1" -f "$FOER"; }
fortryd() { psql -X -1 -v ON_ERROR_STOP=1 -d "$1" -f "$FORTRYD"; }
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
for d in "$dbf" "$dbb" "$dbp" "$dbv" "$dbi" "$dbt"; do dropdb --if-exists "$d"; done

# 1) Frisk base af HEAD er facit. 2) Prods base: frisk schema og schema + migrationer skal være ens.
build_start "$dbf"; q "$dbf" -f schema.sql -f db-rls.sql; kat "$dbf" "$tmp/kat-frisk.txt"; unit "$dbf"
echo "OK 1 frisk base af HEAD"
build_start "$dbb"; q "$dbb" -f "$tmp/base-schema.sql" -f "$tmp/base-db-rls.sql"; kat "$dbb" "$tmp/kat-base-frisk.txt"
build_start "$dbp"; q "$dbp" -f "$tmp/base-schema.sql" -f "$tmp/base-db-migrations.sql" -f "$tmp/base-db-rls.sql"; kat "$dbp" "$tmp/kat-base.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base-frisk.txt" "$tmp/kat-base.txt"
createdb --template="$dbp" "$dbv"; createdb --template="$dbp" "$dbi"
echo "OK 2 prods base"

# 3) Før blokken: før-kontrollen er grøn, verify-enheden rød, og der er intet at fortryde.
foer "$dbp" > "$tmp/foer.txt"; grep -Fq NYESTE_FOER_OK "$tmp/foer.txt" || fail "før-kontrollen er ikke grøn på prods base"
afvis 'VERIFY_FAILED: nyeste-visninger — private.interpretation_current har ikke den ventede form' p "$dbp" -f "$tmp/v-unit.sql"
afvis NYESTE_FORTRYD_TILSTAND fortryd "$dbp"
echo "OK 3 før-kontrollen er grøn, og verify-enheden er rød før blokken"

# 4) Blokken to gange giver kataloget fra en frisk base.
for n in 1 2; do
  deploy "$dbp" > /dev/null; unit "$dbp"; kat "$dbp" "$tmp/kat-efter$n.txt"
  bash tests/sql/check-catalog-parity.sh "$tmp/kat-frisk.txt" "$tmp/kat-efter$n.txt"
done
afvis NYESTE_FOER_FORM foer "$dbp"
echo "OK 4 blokken to gange, katalogparitet med en frisk base"

# 4b) Opdigtede oplysninger i en, to og tre versioner (den nyeste også afvist og på en anden persona): samme rækker som DISTINCT ON, og et opslag på
#     én persona bruger indekset. Triggerne er slået fra for rækkerne, og alt rulles tilbage.
cat > "$tmp/versioner.sql" <<'SQL'
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,derivation_kind,confidence,status,method,
  extraction_run_id,supersedes_id,decision_evidence,decided_by,decided_by_name,decided_at,created_at)
SELECT md5('i'||k||'/'||v)::uuid,md5('n'||k)::uuid,v,-987655995,md5('p'||(k%500)||CASE WHEN v=3 THEN 'x' ELSE '' END)::uuid,'property','person.title',to_jsonb('Eksempel'||k),'1','model_inference',0.5,
       CASE WHEN v=3 THEN 'rejected' ELSE 'proposed' END,'test',md5('r')::uuid,CASE WHEN v>1 THEN md5('i'||k||'/'||(v-1))::uuid END,
       CASE WHEN v=3 THEN '{"test":true}'::jsonb ELSE '{}'::jsonb END,CASE WHEN v=3 THEN md5('u')::uuid END,CASE WHEN v=3 THEN 'Test' END,CASE WHEN v=3 THEN now() END,now()-make_interval(mins=>v)
  FROM generate_series(1,6000) k CROSS JOIN LATERAL generate_series(1,1+k%3) v;
INSERT INTO private.interpretation_party(interpretation_key,party_role,version,source_persona_id,origin,origin_ref)
SELECT md5('n'||k)::uuid,r,v,md5('p'||(k%500))::uuid,'relation_persona',md5('r')::uuid
  FROM generate_series(1,6000) k CROSS JOIN LATERAL generate_series(1,1+k%2) v CROSS JOIN (VALUES ('principal'),('child')) x(r);
INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
SELECT md5('i'||k||'/1')::uuid,md5('o'||(k%2000))::uuid,'supporting',1 FROM generate_series(1,6000) k;
SET LOCAL session_replication_role=origin;
ANALYZE private.interpretation; ANALYZE private.interpretation_party; ANALYZE private.interpretation_observation;
DO $t$
DECLARE v_n bigint; v_l text; v_plan text:='';
BEGIN
  SELECT count(*) INTO v_n FROM ((SELECT DISTINCT ON (interpretation_key) * FROM private.interpretation ORDER BY interpretation_key,version DESC,created_at DESC,id DESC) EXCEPT SELECT * FROM private.interpretation_current) x;
  IF v_n<>0 OR (SELECT count(*) FROM private.interpretation_current WHERE source_id=-987655995)<>6000 THEN RAISE EXCEPTION 'VERSIONER_FORTOLKNING: %',v_n; END IF;
  SELECT count(*) INTO v_n FROM ((SELECT DISTINCT ON (interpretation_key,party_role) * FROM private.interpretation_party ORDER BY interpretation_key,party_role,version DESC) EXCEPT SELECT * FROM private.interpretation_party_current) x;
  IF v_n<>0 OR (SELECT count(*) FROM private.interpretation_party_current WHERE origin_ref=md5('r')::uuid)<>12000 THEN RAISE EXCEPTION 'VERSIONER_PARTER: %',v_n; END IF;
  FOR v_l IN EXECUTE $q$EXPLAIN SELECT * FROM private.interpretation_current WHERE source_persona_id=md5('p7')::uuid$q$ LOOP v_plan:=v_plan||v_l||E'\n'; END LOOP;
  FOR v_l IN EXECUTE $q$EXPLAIN SELECT * FROM private.interpretation_party_current WHERE source_persona_id=md5('p7')::uuid$q$ LOOP v_plan:=v_plan||v_l||E'\n'; END LOOP;
  FOR v_l IN EXECUTE $q$EXPLAIN SELECT * FROM private.interpretation_observation WHERE observation_id=md5('o7')::uuid$q$ LOOP v_plan:=v_plan||v_l||E'\n'; END LOOP;
  IF v_plan !~ 'ix_interpretation_observation_observation' OR v_plan !~ 'ix_interpretation_source_persona' OR v_plan !~ 'ix_interpretation_party_source_persona' THEN RAISE EXCEPTION E'VERSIONER_INDEKS:\n%',v_plan; END IF;
END $t$;
\i :enhed
ROLLBACK;
SELECT 'VERSIONER_OK';
SQL
p "$dbp" -At -v enhed="$tmp/v-unit.sql" -f "$tmp/versioner.sql" 2>&1 | grep -qx VERSIONER_OK || { p "$dbp" -At -v enhed="$tmp/v-unit.sql" -f "$tmp/versioner.sql" 2>&1 | tail -8 >&2; fail "rækkerne eller indekset passer ikke på de opdigtede versioner"; }
echo "OK 4b samme rækker på 6.000 opdigtede oplysninger i op til tre versioner, og opslag på én persona eller ét tekststykke bruger indekserne"

# 5) Tilbagerulningen: kræver én transaktion, giver prods katalog tilbage, kan ikke køres to gange, og blokken kan lægges på igen.
afvis NYESTE_FORTRYD_TRANSAKTION p "$dbp" -f "$FORTRYD"
unit "$dbp"
fortryd "$dbp" > /dev/null; kat "$dbp" "$tmp/kat-fortrudt.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base.txt" "$tmp/kat-fortrudt.txt"
foer "$dbp" > /dev/null
afvis NYESTE_FORTRYD_TILSTAND fortryd "$dbp"
deploy "$dbp" > /dev/null; unit "$dbp"
echo "OK 5 tilbagerulningen giver prods katalog, og blokken kan lægges på igen"

# 6) Fuld verify på en base, der er opgraderet med blokken alene.
deploy "$dbv" > /dev/null
PGDATABASE="$dbv" p "$dbv" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede"; }
grep -Fq 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -Fq "NOTICE:  OK: $BLOK — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $BLOK"
echo "OK 6 fuld db-verify"


# Herfra de prøver, der før stod i test-tillaeg-binding-upgrade.sh (pensioneret; tests/ikke-i-ci.txt).
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
# Kataloget, regelrækkerne og om triggerne er slået til (tilbagerulningen slår to fra og til igen).
katalog() {
  q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"
  q "$1" -At -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule r ORDER BY rule_key, rule_version" \
    -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule_line r ORDER BY rule_key" \
    -c "SELECT tgrelid::regclass||' '||tgname||' '||tgenabled::text FROM pg_trigger WHERE NOT tgisinternal ORDER BY 1" > "$2.raekker"
}
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" && diff "$1.raekker" "$tmp/nu.kat.raekker" >&2 || fail "$3"; }
# 6b) Tillæggets bindinger og importens regler for ældre årbøger på den opgraderede base.
createdb -T "$dbp" "$dbt"
q "$dbt" -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > /dev/null
q "$dbt" -f tests/sql/test-tillaeg-binding.sql > "$tmp/binding.log" 2>&1 || { tail -8 "$tmp/binding.log" >&2; fail "test-tillaeg-binding.sql er rød på den opgraderede base"; }
antal=0
for g in $(grep -oE "'gruppe'='[a-z_]+'" tests/sql/test-ny-udgave-klassisk.sql | cut -d"'" -f4 | sort -u); do
  dropdb --if-exists "$dbt"; createdb -T "$dbp" "$dbt"
  q "$dbt" -v gruppe="$g" -f tests/sql/test-ny-udgave-klassisk.sql > "$tmp/gruppe.log" 2>&1 || { tail -20 "$tmp/gruppe.log" >&2; fail "testgruppen $g fejlede på den opgraderede base"; }
  antal=$((antal + 1))
done
[ "$antal" -ge 15 ] || fail "test-ny-udgave-klassisk.sql har kun $antal grupper"
echo "OK 6b test-tillaeg-binding og $antal klassiske testgrupper"

# 7) klassisk-imports tilbagerulning (dens upgrade-test er pensioneret) nægter stadig, når den skal, på prods base.
kf=docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql
skaer "$tmp/base-db-verify.sql" "-- BEGIN-VERIFY klassisk-import" "-- END-VERIFY klassisk-import" > "$tmp/ki-enhed.sql"
q "$dbi" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/ki-enhed.sql" > "$tmp/ki.log" 2>&1 || { tail -5 "$tmp/ki.log" >&2; fail "klassisk-imports verify-enhed er rød på prods base"; }
# tillaeg-binding ligger øverst i prods SQL og rulles tilbage først; derefter er klassisk-import den nyeste.
psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbi" -f docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql > /dev/null
katalog "$dbi" "$tmp/ki.kat"
naegter() {  # <kode> <sql før tilbagerulningen, i samme transaktion>
  local out
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$dbi" -c "$2" -f "$kf" 2>&1 >/dev/null); then fail "klassisk-imports tilbagerulning nægtede ikke ($1)"; fi
  grep -qF "$1:" <<<"$out" || { echo "$out" >&2; fail "klassisk-imports tilbagerulning fejlede uden $1"; }
}
uden_noegler="SET LOCAL session_replication_role = replica"
batch() { echo "$uden_noegler; INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'$1','$2',1,'px',repeat('a',64))"; }
disposition() { echo "$uden_noegler; INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
  VALUES (gen_random_uuid(),1,'$1','px','$2',repeat('a',64),gen_random_uuid())"; }
naegter KI_FORTRYD_IMPORT "$(batch open '{}')"
naegter KI_FORTRYD_VIELSESFORM "INSERT INTO private.relation_persona_profile VALUES ('px',1,'{\"relation.marriage\":\"v3\"}','raw','klassisk')"
naegter KI_FORTRYD_DISPOSITION "$(disposition vielse_konfidens '{"konfidens":"formodet"}')"
naegter KI_FORTRYD_DISPOSITION "$(disposition samme_person '{}')"
naegter KI_FORTRYD_DISPOSITION "$(disposition foraeldre_par '{"klausuler":[{"ref":{"form":"flok"}}]}')"
for valg in '"doedsgraense":1900,"uafklarede_forslag":true,"doedsregel_version":2' '"kan_leve":true' '"forslag_ophav":"menneske"' '"uafklarede_forslag":true' '"mor_af_overskrift":true'; do
  profil='{"citation_label_template":"{page_from}","extractor_version":"1","observation_extraction_method":"x","rendition_key":"x","rendition_kind":"x","rendition_metadata":{},"run_key_prefix":"x","schema_version":"1",'"$valg}"
  naegter KI_FORTRYD_SKRIVERPROFIL "$uden_noegler; INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
    SELECT 1,'px','1',private.reimport_canonical_json_sha256(c),c FROM (SELECT '$profil'::jsonb) x(c)"
done
naegter KI_FORTRYD_SAMME_SOM "$uden_noegler; INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) VALUES (gen_random_uuid(),'samme-som:px','samme_som','{}',repeat('a',64))"
naegter KI_FORTRYD_SAMME_SOM "$(batch finalized '{"samme_som":1}')"
paritet "$tmp/ki.kat" "$dbi" "tilbagerulningen nægtede, men ændrede kataloget"
echo "OK 7 klassisk-imports tilbagerulning nægter stadig på prods base"

# 8) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
rul klassisk-import "$kf" tools/klassisk-import-ddl/foer.sql '^OK foer: '
rul tillaeg-status docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql tools/tillaeg-kerne-ddl/foer.sql '^OK foer: '
rul vielse-tekst docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql tools/vielse-tekst-ddl/foer.sql '^OK foer: '
rul slaegtsmedlem-uden-linje tools/slaegtsmedlem-uden-linje-ddl/fortryd.sql tools/slaegtsmedlem-uden-linje-ddl/foer.sql '^OK foer: '
rul bogtekst-sletning docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql tools/bogtekst-sletning-ddl/foer.sql '^OK foer: '
rul ugift-union docs/runbooks/2026-12-26-ugift-union-ddl-fortryd.sql docs/runbooks/2026-12-26-ugift-union-foer.sql '^OK foer: '
rul slet-spaerring docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql docs/runbooks/2026-12-26-slet-spaerring-foer.sql '^OK foer: '
rul vielse-synlighed docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql tools/vielse-synlighed-ddl/foer.sql '^OK foer: '
rul import-dato-omkring docs/runbooks/2026-12-25-import-dato-omkring-ddl-fortryd.sql docs/runbooks/2026-12-25-import-dato-omkring-foer.sql IMPORT_DATO_FOER_OK
rul redaktion-etape3 docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql tools/redaktion-etape3-ddl/foer.sql '^OK foer: '
rul fakta-laeseregel docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql tools/fakta-laeseregel-ddl/foer.sql '^OK foer: '
rul import-maaling docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql docs/runbooks/2026-12-23-7b-maaling-foer.sql '^IMPORT_MAALING_FOER_OK$'
echo "OK 8 tilbagerulningerne af de tretten forrige blokke virker på prods base"

for d in "$dbb" "$dbp" "$dbv" "$dbi" "$dbt"; do dropdb "$d"; done   # _f bliver: CI prøver læsereglerne på den
echo "OK test-nyeste-visninger-upgrade"
