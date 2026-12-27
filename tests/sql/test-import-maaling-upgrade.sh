#!/usr/bin/env bash
# 7b efter målekørslen (blokken import-maaling: parrets form, børneklausulens opslag og den gældende binding). Brug fra repo-roden på en lokal,
# disponibel PostgreSQL-server:
#   bash tests/sql/test-import-maaling-upgrade.sh <database-præfiks> 754e3763…  (prods SQL efter PR #858, §111)
# Basen er prod: db-migrations.sql slutter med blokken person-kreds-622. Først vises adfærdstestene RØDE mod prods kroppe; så lægges blokken på to gange
# (idempotens), kataloget sammenlignes med en frisk schema.sql+db-rls.sql, og testene og verify er grønne. Før-kontrollen og DDL-fortrydelsen
# (docs/runbooks/2026-12-23-7b-maaling-*.sql) afprøves: fortrydelsen giver basens katalog, og blokken kan lægges på igen.
# Eksempeldata er opdigtede. Scriptets egne fire baser (præfiks + _f/_p/_b/_x) droppes efter succes; ved fejl står de tilbage, og en ny kørsel med samme
# præfiks fjerner først netop dem.
set -euo pipefail

fail() { echo "IMPORT_MAALING_UPGRADE_FAIL: $1" >&2; exit 1; }
name=${1:?database-praefiks}
base=${2:?base-commit}
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit skal være en git-hash"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres

enhed=import-maaling
foer=docs/runbooks/2026-12-23-7b-maaling-foer.sql
fortryd=docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql
dbf="${name}_f"; dbp="${name}_p"; dbb="${name}_b"; dbx="${name}_x"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for fil in schema.sql db-migrations.sql db-rls.sql; do git show "$base:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $base"; done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END person-kreds-622' ] || fail "basens db-migrations.sql slutter ikke med person-kreds-622 (prods SQL efter §111)"
udsnit() {
  awk -v fra="$2" -v til="$3" '$0==fra { n++; if (n==1) p=1 } p { print } $0==til && p { p=0; m++ } END { if (n!=1 || m!=1) exit 1 }' "$1"
}
udsnit db-migrations.sql "-- BEGIN $enhed" "-- END $enhed" > "$tmp/deploy.sql" || fail "migrationsblokken mangler eller er dubleret"
udsnit db-verify.sql "-- BEGIN-VERIFY $enhed" "-- END-VERIFY $enhed" > "$tmp/unit.sql" || fail "verify-enheden mangler eller er dubleret"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then fail "blokken må ikke have egen BEGIN/COMMIT"; fi

q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
groen() {
  local out
  out=$(q "$1" -f "$tmp/unit.sql" 2>&1) || { echo "$out" >&2; fail "verify er rød på $1"; }
  grep -q "OK: $enhed — " <<<"$out" || fail "verify nåede ikke sin OK-linje på $1"
}
roed() { # <hvad> <forventet fejltekst> <kommando…>
  local hvad=$1 tekst=$2 out; shift 2
  if out=$("$@" 2>&1); then fail "$hvad skulle være rød"; fi
  grep -qF -- "$tekst" <<<"$out" || { tail -5 <<<"$out" >&2; fail "$hvad fejlede uden: $tekst"; }
}
foer_groen() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$foer" 2>&1 | grep -qx ' IMPORT_MAALING_FOER_OK' || fail "før-kontrollen er ikke grøn på $1 ($2)"; }
foer_roed() { roed "før-kontrollen ($3)" "$2" q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$foer"; }
adfaerd() { # de tre funktioners adfærd på base $1
  q "$1" -v gruppe=familie -f tests/sql/test-import-rygrad.sql
  q "$1" -f tests/sql/test-binding-gaeldende.sql
}

for d in "$dbf" "$dbp" "$dbb" "$dbx"; do dropdb --if-exists "$d"; done
bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do q "$dbf" -f "$fil" > /dev/null; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"

bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbp" -f "$tmp/base-$fil" > /dev/null; done
createdb --template="$dbp" "$dbb"
katalog "$dbb" "$tmp/base-katalog"

# 1) Prods kroppe er røde på de rigtige data: hovedgodkendelsen afviser »2 børn« (sex null). Med blokkens form af parret alene finder prods opslag ingen
#    klausul. Den gamle binding læser hele fortolkningstabellen.
roed "verify før blokken" 'VERIFY_FAILED: import-maaling — private.assertion_binding_current(uuid) har afvigende krop' q "$dbp" -f "$tmp/unit.sql"
roed "familien med sex null på prods krop" 'IMPORT_GODKENDELSE_' q "$dbp" -v gruppe=familie -f tests/sql/test-import-rygrad.sql
roed "bindingens opslag på prods krop" 'BINDING_TEST_FAILED: ét opslag læser få rækker' q "$dbp" -f tests/sql/test-binding-gaeldende.sql
python3 -I - "$tmp" <<'PY'
import sys
from pathlib import Path
t = Path(sys.argv[1]); b = (t / "deploy.sql").read_text(encoding="utf-8")
i = b.index("-- family_create (B37a-j)."); j = b.index("SET LOCAL lock_timeout TO DEFAULT;")
(t / "uden-family-create.sql").write_text(b[:i] + b[j:], encoding="utf-8")
PY
createdb --template="$dbp" "$dbx"
q "$dbx" -1 -f "$tmp/uden-family-create.sql"
roed "udsnittet af klausulen på prods family_create" 'FAMILY_CREATE_KLAUSUL_UKENDT' q "$dbx" -v gruppe=familie -f tests/sql/test-import-rygrad.sql
dropdb "$dbx"
echo "OK 1 testene er røde mod prods kroppe"

# 2) Før-kontrollen, blokken + verify i én transaktion, blokken igen, katalogparitet. Blokken retter selv en forkert EXECUTE (den har sin
#    REVOKE med), som før-kontrollen ikke ser. Stopper verify, ruller hele transaktionen tilbage.
foer_groen "$dbp" "basen"
q "$dbp" -c 'GRANT EXECUTE ON FUNCTION private.assertion_binding_current(uuid) TO authenticated'
roed "blok + ændret krop + verify" 'private.foraeldre_par_vaerdi_ok(jsonb) har afvigende krop' q "$dbp" -1 -f "$tmp/deploy.sql" \
  -c "CREATE OR REPLACE FUNCTION private.foraeldre_par_vaerdi_ok(p_vaerdi jsonb) RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY DEFINER SET search_path=pg_catalog AS 'SELECT true'" \
  -f "$tmp/unit.sql"
foer_groen "$dbp" "blokken rullede tilbage med verify"
q "$dbp" -1 -f "$tmp/deploy.sql" -f "$tmp/unit.sql"
foer_roed "$dbp" IMPORT_MAALING_FOER_FINDES "blokken er på"
katalog "$dbp" "$tmp/foerste"
q "$dbp" -1 -f "$tmp/deploy.sql"
groen "$dbp"
katalog "$dbp" "$tmp/anden"
cmp -s "$tmp/foerste" "$tmp/anden" || fail "anden kørsel ændrede kataloget"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/anden"
echo "OK 2 blokken to gange, og kataloget svarer til frisk schema"

# 3) Adfærden på frisk og opgraderet base, og fortrydelsen af familier med børneklausul.
for d in "$dbf" "$dbp"; do
  adfaerd "$d" > "$tmp/adfaerd.log" 2>&1 || { tail -5 "$tmp/adfaerd.log" >&2; fail "adfærden er rød på $d"; }
  for gruppe in skelet_boerneklausul_slettet boernekilde_vises_efter_aktivering s8_genkoersel_efter_genaabn; do
    q "$d" -v gruppe="$gruppe" -f tests/sql/test-import-fortryd.sql > "$tmp/adfaerd.log" 2>&1 || { tail -5 "$tmp/adfaerd.log" >&2; fail "fortrydgruppen $gruppe er rød på $d"; }
  done
done
echo "OK 3 adfærden er grøn på frisk og opgraderet base"

# 4) DDL-fortryd.
roed "DDL-fortryd før blokken" IMPORT_MAALING_FORTRYD_TILSTAND q "$dbb" -1 -f "$fortryd"
q "$dbb" -c "DO \$k\$ BEGIN EXECUTE regexp_replace(pg_get_functiondef('private.foraeldre_par_vaerdi_ok(jsonb)'::regprocedure),'SELECT coalesce',E'SELECT\\n coalesce'); END \$k\$"
foer_roed "$dbb" IMPORT_MAALING_FOER_KROP "en krop er ændret"
q "$dbb" -c "DO \$k\$ BEGIN EXECUTE regexp_replace(pg_get_functiondef('private.foraeldre_par_vaerdi_ok(jsonb)'::regprocedure),E'SELECT\\n coalesce','SELECT coalesce'); END \$k\$"
foer_groen "$dbb" "kroppen er basens igen"
q "$dbb" -1 -f "$tmp/deploy.sql"
roed "DDL-fortryd uden transaktion" IMPORT_MAALING_FORTRYD_TRANSAKTION q "$dbb" -f "$fortryd"
# En åben import (opdigtet, lagt med triggerne slået fra) spærrer; en fortrudt gør ikke.
import() { q "$dbb" -c "SET session_replication_role=replica; $1"; }
import "INSERT INTO public.source(id,titel,import_key) VALUES (-987655997,'maaling A','verify:maaling:a');
  INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,principal_id)
  SELECT 'verify-maaling',-987655997,p,private.reimport_canonical_json_sha256(p),'11000000-0000-0000-0000-000000005a09'
    FROM (SELECT jsonb_build_array(jsonb_build_object('profile_id','x','profile_sha256',repeat('a',64))) AS p) x"
roed "DDL-fortryd med en åben import" IMPORT_MAALING_FORTRYD_DATA q "$dbb" -1 -f "$fortryd"
import "UPDATE private.creation_import SET status='delvist skrevet' WHERE import_key='verify-maaling'"
roed "DDL-fortryd med en delvist skrevet import" IMPORT_MAALING_FORTRYD_DATA q "$dbb" -1 -f "$fortryd"
import "DELETE FROM private.creation_import WHERE import_key='verify-maaling'; DELETE FROM public.source WHERE id=-987655997"
q "$dbb" -1 -f "$fortryd" -f "$foer" > /dev/null
katalog "$dbb" "$tmp/efter-fortryd"
cmp -s "$tmp/base-katalog" "$tmp/efter-fortryd" || { diff "$tmp/base-katalog" "$tmp/efter-fortryd" | head >&2; fail "fortryd giver ikke basens katalog"; }
roed "anden DDL-fortryd" IMPORT_MAALING_FORTRYD_TILSTAND q "$dbb" -1 -f "$fortryd"
q "$dbb" -1 -f "$tmp/deploy.sql" -f "$tmp/unit.sql"
katalog "$dbb" "$tmp/igen"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/igen"
echo "OK 4 før-kontrol og DDL-fortryd"

# 5) Generalprøvens bevis (tools/7b-maaling-ddl/bevis.sql): samme mønster som importens eksport, rød på en tom base, grøn på en base med opdigtede poster.
bevis=tools/7b-maaling-ddl/bevis.sql
diff <(grep -F 'slægtled,?(?:' "$bevis") <(grep -F 'slægtled,?(?:' .claude/skills/daa-extract/scripts/foraeldre_par_eksport.sql) || fail "bevisets mønster er ikke eksportens"
koer_bevis() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$bevis"; }
roed "beviset på en tom base" IMPORT_MAALING_BEVIS_TOM koer_bevis "$dbf"
q "$dbb" -f tests/sql/import-kontrol/udvaelg-opsaet.sql > "$tmp/opsaet.log" 2>&1 || { tail -5 "$tmp/opsaet.log" >&2; fail "fixturen kunne ikke lægges"; }
# De committede bindinger er differentialtestens egen fixtur (gyldige og ugyldige grene og 8.000 fyldrækker).
sed -e 's/^ROLLBACK;$/COMMIT;/' -e "s#^\\\\ir #\\\\ir $PWD/tests/sql/#" tests/sql/test-binding-gaeldende.sql > "$tmp/bindinger.sql"
q "$dbb" -f "$tmp/bindinger.sql" > "$tmp/opsaet.log" 2>&1 || { tail -5 "$tmp/opsaet.log" >&2; fail "bindingerne kunne ikke lægges"; }
koer_bevis "$dbb" > "$tmp/bevis.txt" || { cat "$tmp/bevis.txt" >&2; fail "beviset er rødt på en base med poster"; }
grep -qx IMPORT_MAALING_BEVIS_OK "$tmp/bevis.txt" || fail "beviset nåede ikke sin OK-linje"
grep -Eqx 'ANTAL bevis_henvisning_uden_koen [1-9][0-9]*' "$tmp/bevis.txt" || fail "beviset fandt ingen henvisning uden køn"
for nul in klausul_gammelt_opslag klausul_ingen klausul_flere klausul_anden_tekst henvisning_ikke_laest; do
  grep -qx "ANTAL bevis_$nul 0" "$tmp/bevis.txt" || fail "bevis_$nul skulle være 0 på fixturens poster"
done
grep -Evq '^(ANTAL [a-z_]+ [0-9]+|MAAL [a-z_]+ [0-9.]+ ms|IMPORT_MAALING_BEVIS_OK)$' "$tmp/bevis.txt" && fail "beviset viser andet end tal"
cat "$tmp/bevis.txt"
echo "OK 5 generalprøvens bevis"

# 6) Fuld nutidig verify på den opgraderede base.
q "$dbp" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
echo "OK 6 fuld db-verify"

for d in "$dbf" "$dbp" "$dbb"; do dropdb "$d"; done
echo "OK test-import-maaling-upgrade"
