#!/usr/bin/env bash
# 7b L1a PR 2: deploy-blokken import-evidens-l1a oven på prods SQL-base.
# Brug: bash tests/sql/test-import-evidens-upgrade.sh <db-præfiks> <base-commit>
# Beviser: blokvagten (positivliste + negative mutanter; operations-DO'en sidst), verify rød før, driftvagten afviser
# en driftet ensure_reimport_operations og en operations-CHECK, der hverken er de 16 eller de 20, blok 2× (samme katalog og konfiguration), verify grøn, grupperne (også acl), fortryd-filen
# docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql (afviser drift og brug; blok → fortryd → katalog og md5 som
# basen → fortryd igen afvist → blok igen = samme katalog og md5), katalogparitet mod frisk schema.sql og fuld db-verify
# på en base, hvor anon og PUBLIC havde EXECUTE på de fire rammefunktioner (blokken rydder det).
# Scriptet opretter kun <præfiks>_f, <præfiks>_p og <præfiks>_v. De droppes ved succes og bevares ved fejl.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "IMPORT_EVIDENS_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] \
  || fail "præfiks='$name' er ikke et rent basenavn (^[a-z][a-z0-9_]*$)"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit='$base' er ikke en ren git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "$D/lokal-forbindelse.sh mangler (kør fra repo-roden)"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres

dbf="${name}_f"
dbp="${name}_p"
dbv="${name}_v"
FRA='-- BEGIN import-evidens-l1a'
TIL='-- END import-evidens-l1a'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END kort-spor2-koordinater' ] \
  || fail "basens db-migrations.sql slutter ikke med kort-spor2-koordinater"

q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }

# Præcis den blok, prod-ceremonien kører. Den skal stå sidst.
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] \
  || fail "blokken import-evidens-l1a skal stå sidst i db-migrations.sql"

# Blokken opretter ingen tabeller og har ingen direkte ALTER. Den eneste katalogændring af en eksisterende tabel er
# kaldet til ensure_reimport_operations, som udvider reimport_event_operation_check. 15 funktionsdefinitioner og de tre
# navngivne DO-blokke er den låste deploy-overflade. Vagten (Task 8-review I5) er en positivliste, ikke en sortliste:
#   1. topniveau: kommentarer (-- og /* */, også nestede) og dollar-citerede kroppe fjernes (toplevel), blokken deles ved »;«, og hver sætning skal
#      være præcis én af de fire SET LOCAL-linjer, »DO $…$« eller begynde med CREATE OR REPLACE FUNCTION, REVOKE ALL ON
#      FUNCTION eller GRANT EXECUTE ON FUNCTION (store/små bogstaver og linjeskift er ligegyldige). Dermed afvises
#      CREATE [GLOBAL|LOCAL] [TEMP|TEMPORARY|UNLOGGED] TABLE, CREATE TABLE … AS, SELECT … INTO og ALTER TABLE på topniveau.
#   2. hele teksten, også kroppene, med små bogstaver og samlede blanktegn: ingen »create … table«, »alter table« eller
#      »into temp/temporary/unlogged/table«, og intet dynamisk SQL: ordet »execute« må kun stå i »grant execute on
#      function« (blokken har ingen EXECUTE i en krop; dermed er også sammensatte strenge som 'ALTER '||'TABLE' og
#      EXECUTE 'SELECT … INTO x' lukket som klasse).
#   3. præcis ét kald til ensure_reimport_operations (signaturnavne i to_regprocedure tæller ikke).
toplevel() {
  LC_ALL=C awk '
  function norm(s) { gsub(/[ \t\r]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
  BEGIN { tag = ""; sq = 0; bc = 0; buf = "" }
  {
    line = $0; n = length(line); i = 1
    while (i <= n) {
      c = substr(line, i, 1)
      if (bc > 0) {
        if (substr(line, i, 2) == "/*") { bc++; i += 2; continue }
        if (substr(line, i, 2) == "*/") { bc--; i += 2; if (bc == 0) buf = buf " "; continue }
        i++; continue
      }
      if (tag != "") {
        if (substr(line, i, length(tag)) == tag) { i += length(tag); tag = ""; continue }
        i++; continue
      }
      if (sq) {
        buf = buf c
        if (c == "\047") {
          if (substr(line, i + 1, 1) == "\047") { buf = buf "\047"; i += 2; continue }
          sq = 0
        }
        i++; continue
      }
      if (substr(line, i, 2) == "--") break
      if (substr(line, i, 2) == "/*") { bc = 1; i += 2; continue }
      if (c == "\047") { sq = 1; buf = buf c; i++; continue }
      if (c == "$" && match(substr(line, i), /^\$([A-Za-z_][A-Za-z_0-9]*)?\$/)) {
        tag = substr(line, i, RLENGTH); i += RLENGTH; buf = buf "$$"; continue
      }
      if (c == ";") { s = norm(buf); if (s != "") print s; buf = ""; i++; continue }
      buf = buf c; i++
    }
    buf = buf " "
  }
  END { s = norm(buf); if (s != "") print s; if (tag != "" || sq || bc) print "UAFSLUTTET CITAT" }
  ' "$1"
}
blokvagt() {
  local fil=$1 s u fuld
  while IFS= read -r s; do
    u=$(LC_ALL=C tr 'a-z' 'A-Z' <<<"$s")
    case "$u" in
      "SET LOCAL LOCK_TIMEOUT = '2S'"|"SET LOCAL STATEMENT_TIMEOUT = '30S'") ;;
      "SET LOCAL LOCK_TIMEOUT TO DEFAULT"|"SET LOCAL STATEMENT_TIMEOUT TO DEFAULT") ;;
      'DO $$') ;;
      'CREATE OR REPLACE FUNCTION '*|'REVOKE ALL ON FUNCTION '*|'GRANT EXECUTE ON FUNCTION '*) ;;
      *) echo "blokvagt: sætning uden for positivlisten: ${s:0:120}" >&2; return 1 ;;
    esac
  done < <(toplevel "$fil")
  fuld=$(LC_ALL=C tr '\n\t\r' '   ' < "$fil" | LC_ALL=C tr 'A-Z' 'a-z' | LC_ALL=C tr -s ' ')
  if LC_ALL=C grep -Eq 'create (global |local )?((temp|temporary|unlogged) )?table|alter table|into (temp|temporary|unlogged|table) ' <<<"$fuld"; then
    echo "blokvagt: tabeloprettelse eller ALTER TABLE i blokkens tekst" >&2; return 1
  fi
  if LC_ALL=C sed 's/grant execute on function//g' <<<"$fuld" | LC_ALL=C grep -Eq '(^|[^a-z0-9_])execute([^a-z0-9_]|$)'; then
    echo "blokvagt: dynamisk SQL (execute) i blokkens tekst" >&2; return 1
  fi
  [ "$(LC_ALL=C grep -oE 'ensure_reimport_operations *\([^)]*\)' <<<"$fuld" \
       | LC_ALL=C grep -cvE '^ensure_reimport_operations *\(text\[\]\)$')" = 1 ] \
    || { echo "blokvagt: ikke præcis ét kald til ensure_reimport_operations" >&2; return 1; }
  [ "$(grep -c 'PERFORM private.ensure_reimport_operations' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^DO \$import_evidens_drift\$$' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^DO \$import_evidens_operations\$$' "$fil")" = 1 ] || return 1
  [ "$(grep -c '^DO \$import_evidens_l1a_seed\$$' "$fil")" = 1 ] || return 1
  # PR 2-slutkontrol M2: operations-DO'en (ACCESS EXCLUSIVE på private.reimport_event til COMMIT) er blokkens sidste
  # sætning før de to SET LOCAL … TO DEFAULT.
  [ "$(toplevel "$fil" | tail -3 | LC_ALL=C tr 'a-z' 'A-Z' | tr '\n' '|')" \
      = 'DO $$|SET LOCAL LOCK_TIMEOUT TO DEFAULT|SET LOCAL STATEMENT_TIMEOUT TO DEFAULT|' ] || return 1
  [ "$(grep -n '^DO \$' "$fil" | tail -1 | cut -d: -f2)" = 'DO $import_evidens_operations$' ] || return 1
  [ "$(grep -c '^CREATE OR REPLACE FUNCTION ' "$fil")" = 15 ] || return 1
  for fn in structure_create record_persona_create header_evidence record_placement; do
    grep -Fq "REVOKE ALL ON FUNCTION public.red_apply_reimport_${fn}(uuid,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;" "$fil" || return 1
    grep -Fq "GRANT EXECUTE ON FUNCTION public.red_apply_reimport_${fn}(uuid,text,jsonb) TO authenticated;" "$fil" || return 1
  done
}
blokvagt "$tmp/deploy.sql" || fail "blokvagten afviste deploy-blokken"
# Negative mutanter: hver form indsat (fra den rene blok) lige før END-markøren skal få vagten til at fejle.
mutant_nr=0
mutant() {
  mutant_nr=$((mutant_nr + 1))
  MUTANT="$1" awk -v til="$TIL" '$0 == til { print ENVIRON["MUTANT"] } { print }' "$tmp/deploy.sql" \
    > "$tmp/deploy-mutant.sql"
  ! blokvagt "$tmp/deploy-mutant.sql" 2>/dev/null || fail "blokvagten afviste ikke mutant $mutant_nr: $1"
}
mutant 'CREATE TABLE private.import_evidens_mutant(id integer);'
mutant 'create table private.import_evidens_mutant(id integer);'
mutant 'CREATE UNLOGGED TABLE private.import_evidens_mutant(id integer);'
mutant 'Create Temp Table import_evidens_mutant(id integer);'
mutant 'CREATE TEMPORARY TABLE import_evidens_mutant(id integer);'
mutant 'CREATE GLOBAL TEMPORARY TABLE import_evidens_mutant(id integer);'
mutant 'CREATE TABLE IF NOT EXISTS private.import_evidens_mutant(id integer);'
mutant 'CREATE TABLE private.import_evidens_mutant AS SELECT 1 AS id;'
mutant 'create table private.import_evidens_mutant as select 1 as id;'
mutant 'SELECT 1 AS id INTO private.import_evidens_mutant;'
mutant 'select 1 as id into unlogged import_evidens_mutant;'
mutant 'SELECT 1 AS id INTO TEMP import_evidens_mutant;'
mutant 'ALTER TABLE private.reimport_event ADD COLUMN mutant integer;'
mutant 'alter table private.reimport_event add column mutant integer;'
mutant "$(printf 'ALTER\nTABLE private.reimport_event\n  ADD COLUMN mutant integer;')"
mutant "$(printf 'CREATE\n  UNLOGGED\n  TABLE private.import_evidens_mutant(id integer);')"
mutant 'ALTER TABLE IF EXISTS ONLY private.reimport_event DROP CONSTRAINT reimport_event_operation_check;'
mutant "DO \$m\$ BEGIN EXECUTE 'alter table private.reimport_event add column mutant integer'; END \$m\$;"
mutant 'DO $m$ BEGIN CREATE TABLE private.import_evidens_mutant(id integer); END $m$;'
mutant "DO \$m\$ BEGIN EXECUTE 'SELECT 1 AS id INTO TABLE private.import_evidens_mutant'; END \$m\$;"
mutant "DO \$m\$ BEGIN EXECUTE 'SELECT 1 AS id INTO private.import_evidens_mutant'; END \$m\$;"
mutant "DO \$m\$ BEGIN EXECUTE 'ALTER '||'TABLE private.reimport_event ADD COLUMN mutant integer'; END \$m\$;"
mutant "DO \$m\$ BEGIN PERFORM private.ensure_reimport_operations(ARRAY['mutant']); END \$m\$;"
mutant "SELECT private.ensure_reimport_operations(ARRAY['mutant']);"
mutant 'INSERT INTO private.vocab(scheme,code,label) VALUES (''x'',''y'',''z'');'
mutant 'SET LOCAL session_replication_role = replica;'
mutant 'GRANT ALL ON FUNCTION public.red_finalize_reimport(uuid) TO anon;'
mutant '/* skjult */ CREATE TABLE private.import_evidens_mutant(id integer);'
mutant "$(printf '/* ydre /* indre */ stadig kommentar */ ALTER TABLE private.reimport_event\n  ADD COLUMN mutant integer;')"
mutant 'SELECT 1 /* uafsluttet kommentar'
# Et dollar-mærke inde i en kommentar må ikke skjule en sætning (før: toplevel læste $x$ … $x$ som en krop).
mutant '/* $x$ */ SELECT 1 AS id INTO private.import_evidens_mutant; /* $x$ */'
# M2: en sætning efter operations-DO'en (her en harmløs funktions-ACL) flytter den væk fra sin plads som den sidste.
mutant 'REVOKE ALL ON FUNCTION public.red_finalize_reimport(uuid) FROM anon;'
[ "$mutant_nr" = 32 ] || fail "blokvagtens mutanter: $mutant_nr kørt, forventet 32"

# Verify-enheden bruges både til før- og efterbeviset.
awk '$0=="-- BEGIN-VERIFY import-evidens-l1a" {p=1} p{print} $0=="-- END-VERIFY import-evidens-l1a" {p=0}' \
  db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = '-- BEGIN-VERIFY import-evidens-l1a' ] \
  && [ "$(tail -1 "$tmp/v-unit.sql")" = '-- END-VERIFY import-evidens-l1a' ] \
  || fail "verify-enheden import-evidens-l1a mangler i db-verify.sql"

unit_groen() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) \
    || { echo "$out" >&2; fail "verify-enheden er rød på $1 ($2)"; }
  [ "$(grep -c 'NOTICE:  OK: import-evidens-l1a — ' <<<"$out")" = 1 ] \
    || { echo "$out" >&2; fail "verify-enheden gav ikke præcis én OK-linje på $1 ($2)"; }
}
unit_roed() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) \
    && { echo "$out" >&2; fail "verify-enheden er grøn på basen uden blokken"; }
  grep -q 'FEJL: import-evidens-l1a ' <<<"$out" \
    || { echo "$out" >&2; fail "verify-enheden fejlede uden sin egen FEJL-kode"; }
}

deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() {
  bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
    || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }
}
nye() { a "$1" "SELECT
  (SELECT count(*) FROM pg_proc p WHERE p.pronamespace='public'::regnamespace
    AND p.proname IN ('red_apply_reimport_structure_create','red_apply_reimport_record_persona_create',
                      'red_apply_reimport_header_evidence','red_apply_reimport_record_placement'))||','||
  (SELECT count(*) FROM pg_proc p WHERE p.pronamespace='private'::regnamespace
    AND p.proname IN ('write_structure_create','write_record_persona_create','record_placement_semantik',
                      'record_placement_plan','record_placement_preview','write_header_evidence_import',
                      'write_record_placement_import'))||','||
  (SELECT count(*) FROM private.vocab WHERE scheme='observation_kind' AND code='slaegt_tekst')||','||
  (SELECT count(*) FROM private.interpretation_predicate WHERE introduced_in='trin7b-l1a')"; }
konfiguration() { a "$1" "SELECT jsonb_build_object(
  'vocab',(SELECT to_jsonb(v)-'created_at' FROM private.vocab v
            WHERE scheme='observation_kind' AND code='slaegt_tekst'),
  'predicates',(SELECT jsonb_agg(to_jsonb(p)-'created_at' ORDER BY p.predicate COLLATE \"C\")
                  FROM private.interpretation_predicate p WHERE introduced_in='trin7b-l1a'))::text"; }
# md5 over alle funktioner i public/private: signatur, md5(prosrc) og hele ACL'en (alle roller, sorteret). Sammen med
# katalogpariteten (layoutfri definition, klient-ACL, constraints) er det »katalog og md5 som basen«.
md5s() { a "$1" "SELECT md5(string_agg(p.oid::regprocedure::text||'='||md5(p.prosrc)||'|'||
  coalesce((SELECT string_agg(CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END||':'||x.privilege_type,
                              ',' ORDER BY CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END
                                           ||':'||x.privilege_type COLLATE \"C\")
              FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x),''),
  E'\n' ORDER BY p.oid::regprocedure::text COLLATE \"C\"))
  FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace,'private'::regnamespace)"; }
# Kører en mutation og en SQL-fil i ÉN transaktion; filen skal fejle med koden $4. Transaktionen rulles dermed tilbage.
skal_afvise() { local db=$1 mutation=$2 fil=$3 kode=$4 navn=$5 out
  out=$(env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$db" -c "$mutation" -f "$fil" 2>&1) \
    && { echo "$out" >&2; fail "$navn: $(basename "$fil") blev ikke afvist"; }
  grep -q "$kode" <<<"$out" || { echo "$out" >&2; fail "$navn: afvist uden $kode"; }
}
grupper() { local g out
  for g in register struktur persona placering slaegt_tekst acl; do
    out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v gruppe="$g" -d "$1" \
      -f tests/sql/test-import-evidens.sql 2>&1) \
      || { echo "$out" | tail -20 >&2; fail "test-import-evidens.sql gruppe $g fejlede på $1"; }
  done
}
build_start() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
build_base() {
  build_start "$1"
  q "$1" -f "$tmp/base-schema.sql"
  q "$1" -f "$tmp/base-db-migrations.sql"
  q "$1" -f "$tmp/base-db-rls.sql"
}

# Frisk reference til katalog og forventet L1a-overflade.
build_start "$dbf"
q "$dbf" -f schema.sql
q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(nye "$dbf")" = '4,7,1,7' ] || fail "frisk schema.sql har L1a-overfladen $(nye "$dbf"), forventet 4,7,1,7"
unit_groen "$dbf" frisk

# Prod-formet base ved base-commit: schema.sql + db-migrations.sql (+ ACL), verify rød før blokken. Basens katalog og
# md5 gemmes til fortrydelsens bevis.
build_base "$dbp"
[ "$(nye "$dbp")" = '0,0,0,0' ] || fail "basen $base har allerede L1a-overfladen: $(nye "$dbp")"
unit_roed "$dbp"
kat "$dbp" "$tmp/kat-base.txt"
md5_base=$(md5s "$dbp")

# Driftvagten (Task 8-review I2): en driftet ensure_reimport_operations (krop eller SECURITY) afviser blokken, intet ændret.
skal_afvise "$dbp" 'ALTER FUNCTION private.ensure_reimport_operations(text[]) SECURITY DEFINER' "$tmp/deploy.sql" \
  IMPORT_EVIDENS_DRIFT 'driftvagt (hjælperen SECURITY DEFINER)'
skal_afvise "$dbp" "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('private.ensure_reimport_operations(text[])'::regprocedure),
  'Sikkerhedsnet', 'Sikkerhedsnet (driftet)'); END \$m\$" "$tmp/deploy.sql" \
  IMPORT_EVIDENS_DRIFT 'driftvagt (hjælperens krop)'
# Task 8-review a: operations-CHECK'en skal være 7ab5f377's 16 eller blokkens 20; en 17. operation (en senere blok)
# eller en manglende afviser blokken, før noget ændres.
skal_afvise "$dbp" "SELECT private.ensure_reimport_operations(ARRAY['senere_operation'])" "$tmp/deploy.sql" \
  IMPORT_EVIDENS_DRIFT 'driftvagt (en 17. operation i CHECK)'
skal_afvise "$dbp" "ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check;
  ALTER TABLE private.reimport_event ADD CONSTRAINT reimport_event_operation_check CHECK (operation = ANY ('{activation,canonical_delta,clause_evidence,clause_revision,interpretation_proposal,legacy_migration,person_create,publication_identity,publication_persona,record_persona,relation_disposition,relation_person_create,relation_persona,source_evidence,source_text_revision}'::text[]))" \
  "$tmp/deploy.sql" IMPORT_EVIDENS_DRIFT 'driftvagt (en operation mangler i CHECK)'
[ "$(nye "$dbp")" = '0,0,0,0' ] || fail "en afvist deploy efterlod L1a-overflade: $(nye "$dbp")"
[ "$(md5s "$dbp")" = "$md5_base" ] || fail "en afvist deploy ændrede funktionerne"

# Deploy-blokken to gange, derefter verify og writergrupperne (også acl).
out=$(deploy "$dbp") || { echo "$out" >&2; fail "første deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-once.txt"
# PR 2-slutkontrol M4: blokkens ændring af kataloget er præcis de 15 funktioner og operations-CHECK'en. Runbookens §3
# punkt 9 sammenligner samme nøgleliste på prod-kopien (kopien mod sig selv, så historisk drift mellem prod og en frisk
# schema.sql ikke kan give falsk rød).
KAT_AENDRING='con|private.reimport_event.reimport_event_operation_check
fn|private.record_placement_plan(bigint,jsonb)
fn|private.record_placement_preview(bigint,jsonb)
fn|private.record_placement_semantik(jsonb)
fn|private.validate_reimport_authorization_payload(jsonb,jsonb)
fn|private.validate_reimport_writer_config(jsonb)
fn|private.write_header_evidence_import(uuid,text,jsonb)
fn|private.write_record_persona_create(uuid,text,jsonb)
fn|private.write_record_placement_import(uuid,text,jsonb)
fn|private.write_structure_create(uuid,text,jsonb)
fn|red_apply_reimport_header_evidence(uuid,text,jsonb)
fn|red_apply_reimport_record_persona_create(uuid,text,jsonb)
fn|red_apply_reimport_record_placement(uuid,text,jsonb)
fn|red_apply_reimport_structure_create(uuid,text,jsonb)
fn|red_finalize_reimport(uuid)
fn|red_reimport_batch_result(uuid,uuid)'
kat_aendring() { diff "$1" "$2" | grep '^[<>]' | cut -c3- | cut -d'|' -f1-2 | LC_ALL=C sort -u; }
[ "$(kat_aendring "$tmp/kat-base.txt" "$tmp/kat-once.txt")" = "$KAT_AENDRING" ] \
  || { kat_aendring "$tmp/kat-base.txt" "$tmp/kat-once.txt" >&2; fail "blokkens katalogændring er ikke præcis de 15 funktioner og CHECK'en"; }
konfiguration_once=$(konfiguration "$dbp")
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-twice.txt"
cmp -s "$tmp/kat-once.txt" "$tmp/kat-twice.txt" || fail "anden kørsel ændrede kataloget"
[ "$(konfiguration "$dbp")" = "$konfiguration_once" ] || fail "anden kørsel ændrede vocab/prædikat-konfigurationen"
unit_groen "$dbp" 'efter blokken to gange'
[ "$(nye "$dbp")" = '4,7,1,7' ] || fail "efter blokken to gange er L1a-overfladen $(nye "$dbp"), forventet 4,7,1,7"
md5_blok=$(md5s "$dbp")
grupper "$dbp"

# Fortryd (Task 8-review I4), før pariteten mod frisk schema.sql: det er base mod base, så det er uafhængigt af, om
# grenens schema.sql har alle basens blokke. Først vagterne: en senere ændring af eftertilstanden eller brug af de nye
# operationer afviser fortrydelsen, og intet ændres.
FORTRYD=docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql
[ -f "$FORTRYD" ] || fail "$FORTRYD mangler"
skal_afvise "$dbp" "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('public.red_finalize_reimport(uuid)'::regprocedure),
  'AS \$function\$', 'AS \$function\$ /* senere blok */'); END \$m\$" "$FORTRYD" \
  IMPORT_EVIDENS_FORTRYD_DRIFT 'fortryd (rammefunktion ændret af en senere blok)'
skal_afvise "$dbp" "SELECT private.ensure_reimport_operations(ARRAY['senere_operation'])" "$FORTRYD" \
  IMPORT_EVIDENS_FORTRYD_DRIFT 'fortryd (en senere operation i CHECK)'
skal_afvise "$dbp" 'GRANT EXECUTE ON FUNCTION private.write_structure_create(uuid,text,jsonb) TO authenticated' "$FORTRYD" \
  IMPORT_EVIDENS_FORTRYD_DRIFT 'fortryd (fremmed GRANT)'
skal_afvise "$dbp" 'ALTER FUNCTION private.ensure_reimport_operations(text[]) SECURITY DEFINER' "$FORTRYD" \
  IMPORT_EVIDENS_FORTRYD_DRIFT 'fortryd (driftet hjælper)'
skal_afvise "$dbp" "CREATE FUNCTION private.senere_bruger() RETURNS void LANGUAGE plpgsql AS
  \$m\$ BEGIN PERFORM private.record_placement_semantik('{}'::jsonb); END \$m\$" "$FORTRYD" \
  IMPORT_EVIDENS_FORTRYD_DRIFT 'fortryd (en senere funktion kalder en L1a-funktion)'
skal_afvise "$dbp" "INSERT INTO public.source(id,titel,udgave,slags) VALUES (-990771,'fortryd-test','fixture-fortryd','DAA-udgave');
  INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT -990771,'fortryd-profil','fortryd-v1',private.reimport_canonical_json_sha256(c),c
    FROM (SELECT '{\"writer_kind\":\"structure\",\"structure_profile_version\":\"fortryd-v1\"}'::jsonb AS c) x" "$FORTRYD" \
  IMPORT_EVIDENS_FORTRYD_I_BRUG 'fortryd (en strukturprofil findes)'
kat "$dbp" "$tmp/kat-afvist.txt"
cmp -s "$tmp/kat-twice.txt" "$tmp/kat-afvist.txt" || fail "en afvist fortrydelse ændrede kataloget"
[ "$(md5s "$dbp")" = "$md5_blok" ] || fail "en afvist fortrydelse ændrede funktionerne"

# Fortryd → katalog og md5 som basen; vocab- og prædikatrækkerne står uændret (append-only); verify rød.
out=$(env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbp" -f "$FORTRYD" 2>&1) \
  || { echo "$out" >&2; fail "fortrydelsen fejlede"; }
kat "$dbp" "$tmp/kat-fortrudt.txt"
cmp -s "$tmp/kat-base.txt" "$tmp/kat-fortrudt.txt" \
  || { diff "$tmp/kat-base.txt" "$tmp/kat-fortrudt.txt" | head -20 >&2; fail "kataloget efter fortryd ≠ basens"; }
[ "$(md5s "$dbp")" = "$md5_base" ] || fail "funktionernes md5/ACL efter fortryd ≠ basens"
[ "$(nye "$dbp")" = '0,0,1,7' ] || fail "efter fortryd er L1a-overfladen $(nye "$dbp"), forventet 0,0,1,7"
[ "$(konfiguration "$dbp")" = "$konfiguration_once" ] || fail "fortrydelsen ændrede vocab/prædikat-rækkerne"
unit_roed "$dbp"
out=$(env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbp" -f "$FORTRYD" 2>&1) \
  && { echo "$out" >&2; fail "anden fortrydelse blev ikke afvist"; }
grep -q IMPORT_EVIDENS_FORTRYD_IKKE_DEPLOYET <<<"$out" || { echo "$out" >&2; fail "anden fortrydelse afvist uden IKKE_DEPLOYET"; }

# Blokken igen: samme katalog og md5 som efter første deploy, verify grøn, grupperne grønne.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy efter fortryd fejlede"; }
kat "$dbp" "$tmp/kat-igen.txt"
cmp -s "$tmp/kat-twice.txt" "$tmp/kat-igen.txt" || fail "kataloget efter blok → fortryd → blok ≠ efter blokken"
[ "$(md5s "$dbp")" = "$md5_blok" ] || fail "funktionernes md5/ACL efter blok → fortryd → blok ≠ efter blokken"
unit_groen "$dbp" 'efter blok → fortryd → blok'
grupper "$dbp"

# Katalogparitet mod frisk schema.sql.
paritet "$tmp/kat-twice.txt" "kataloget efter blokken to gange ≠ frisk schema.sql"

# Fuld db-verify på en separat, ens opgraderet base.
build_base "$dbv"
# Task 8-review b: en base, hvor anon (og PUBLIC) har fået EXECUTE på de fire rammefunktioner, ryddes af blokken.
q "$dbv" -c 'GRANT EXECUTE ON FUNCTION public.red_finalize_reimport(uuid), public.red_reimport_batch_result(uuid,uuid),
  private.validate_reimport_writer_config(jsonb), private.validate_reimport_authorization_payload(jsonb,jsonb) TO anon, PUBLIC'
anon_rammer() { a "$dbv" "SELECT count(*) FILTER (WHERE has_function_privilege('anon',f,'EXECUTE'))||','||
  count(*) FILTER (WHERE EXISTS (SELECT 1 FROM pg_proc p,aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x
                                  WHERE p.oid=f::regprocedure AND x.grantee=0 AND x.privilege_type='EXECUTE'))
  FROM unnest(ARRAY['public.red_finalize_reimport(uuid)','public.red_reimport_batch_result(uuid,uuid)',
                    'private.validate_reimport_writer_config(jsonb)',
                    'private.validate_reimport_authorization_payload(jsonb,jsonb)']) f"; }
[ "$(anon_rammer)" = '4,4' ] || fail "anon/PUBLIC-GRANT på rammefunktionerne blev ikke sat før deploy: $(anon_rammer)"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "første deploy på verify-basen fejlede"; }
out=$(deploy "$dbv") || { echo "$out" >&2; fail "anden deploy på verify-basen fejlede"; }
[ "$(anon_rammer)" = '0,0' ] || fail "blokken ryddede ikke anon/PUBLIC-EXECUTE på rammefunktionerne: $(anon_rammer)"
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 \
  -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" \
  || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q 'NOTICE:  OK: import-evidens-l1a — ' "$tmp/verify.log" \
  || fail "fuld db-verify kørte ikke enheden import-evidens-l1a"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo IMPORT_EVIDENS_UPGRADE_OK
