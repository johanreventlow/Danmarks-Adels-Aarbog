#!/usr/bin/env bash
# #564 datogrænser: fortryd-filen docs/runbooks/2026-12-02-datograenser-564-fortryd.sql mod en prod-formet base.
# Brug: test-datograenser-fortryd.sh <database-præfiks> <base-commit>   (fx … dg564_x 65c97c27)
# 1) Prod-formet base fra <base-commit> (bootstrap + schema.sql + db-migrations.sql to gange + db-rls.sql), som
#    test-datograenser-upgrade.sh.
# 2) Katalogudtræk (inspect-catalog-parity.sql), ACL og md5(pg_get_functiondef) før blokken. Verify-enheden
#    datograenser-564 er rød med runbookens tekst.
# 3) Blokken med psql -1; enheden grøn. Data efter blokken: en redaktørrettelse med grænser via den nye writer (bliver
#    stående, som i prod).
# 4) Fortryd-filen med psql -1: kataloget = før blokken (check-catalog-parity.sh, ingen undtagelser); ACL og md5 = før
#    blokken (md5 = prods, målt 2/12); enheden rød igen med samme tekst; gamle positionelle og navngivne kald virker
#    (GAMLE_KALD_OK: 4); den gamle writer håndterer rækken skrevet efter blokken.
# 5) Fortryd-filen igen: fejler rent (DATOGRAENSER_FORTRYD_IKKE_DEPLOYET, exit ≠ 0) og ændrer intet.
# 6) Blok → fortryd → blok: blokken kan deployes igen; kataloget = efter første blok; enheden grøn. Fortryd-filens SET
#    LOCAL gælder ikke efter den; runbookens prøve (filen + sentinel-blokken fra docs/database-current-state.md §71)
#    fejler med DATOGRAENSER_FORTRYD_PROEVE_OK og ændrer intet, og sentinel-blokken alene fejler med
#    DATOGRAENSER_FORTRYD_PROEVE_FEJL.
# Kun lokalt/CI. Ved succes droppes basen (<præfiks>_p), scriptet selv oprettede; ved fejl står den tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbp="${name}_p"
FRA='-- BEGIN datograenser-564'; TIL='-- END datograenser-564'
FORTRYD=docs/runbooks/2026-12-02-datograenser-564-fortryd.sql
E7='bigint,text,text,text,bigint,text,boolean'; E10="$E7,date,date,text"
P6='text,text,boolean,text,text,text'; P12="$P6,date,date,text,date,date,text"
# Prods md5(pg_get_functiondef) før blokken (målt 2/12 read-only; docs/database-current-state.md §71).
PROD_MD5="red_edit_oplysning($E7)=c34f54d8833afe93301d637eaeef4f45 red_opret_person($P6)=066a949ace252dcb7ff86d5cd015d5a4"
ROED="VERIFY_FAILED: datograenser-564: public.red_edit_oplysning($E10) mangler"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "DATOGRAENSER_FORTRYD_FAIL: $1" >&2; exit 1; }
[ -f "$FORTRYD" ] || fail "$FORTRYD mangler"

awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
awk '$0=="-- BEGIN-VERIFY datograenser-564" {p=1} p{print} $0=="-- END-VERIFY datograenser-564" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY datograenser-564" ] || fail "verify-enheden datograenser-564 mangler"
# Filen må ikke selv styre transaktionen (den køres med -1 eller i en ydre transaktion).
! grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*(TRANSACTION|WORK)?[[:space:]]*;' "$FORTRYD" || fail "fortryd-filen må ikke rumme BEGIN/COMMIT/ROLLBACK"
grep -q "^SET LOCAL lock_timeout = '2s';$" "$FORTRYD" && grep -q "^SET LOCAL statement_timeout = '30s';$" "$FORTRYD" \
  && [ "$(tail -1 "$FORTRYD")" = "SET LOCAL statement_timeout TO DEFAULT;" ] || fail "fortryd-filens timeouts mangler"

run1() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$2" 2>&1; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$1" "$2" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$1" "$2" || true; fail "$3"; }; }
unit_groen() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "enheden er rød ($2)"; }
  [ "$(grep -c 'NOTICE:  OK: datograenser-564 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "enhedens OK-linje mangler ($2)"; }; }
unit_roed() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "enheden er grøn ($2)"; }
  grep -qF "$ROED" <<<"$out" || { echo "$out" >&2; fail "enheden fejlede ikke med »$ROED« ($2)"; }; }
# md5(pg_get_functiondef) og ACL for de to navne (alle overloads i public), sorteret.
md5s() { a "$1" "SELECT string_agg(p.oid::regprocedure::text||'='||md5(pg_get_functiondef(p.oid)), ' ' ORDER BY 1)
  FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('red_edit_oplysning','red_opret_person')"; }
acls() { a "$1" "SELECT string_agg(p.oid::regprocedure::text||'='||coalesce(p.proacl::text,'NULL'), ' ' ORDER BY 1)
  FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('red_edit_oplysning','red_opret_person')"; }

# Gamle kald som redaktør, rulles tilbage: de gamle signaturer virker, og red_opret_person gemmer fødslen uden grænser.
gamle_kald() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" <<'SQL' 2>&1
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000056402','dg564-fortryd-gl@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000056402','redaktion','dg564 fortryd gl','dg564-fortryd-gl@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-56402,false,false);
DO $t$
DECLARE v_fact bigint; v_a bigint; v_n bigint; v_pid bigint; n int := 0;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-56402,'død') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_raw,uforanderlig)
    VALUES ('fact',v_fact,'1802','1802',true) RETURNING id INTO v_a;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000056402',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(v_a,'1803','1803','note p4')->>'ny_assertion_id')::bigint; n := n + 1;
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(v_a,'1804',NULL,'note p7',NULL,NULL,NULL)->>'ny_assertion_id')::bigint; n := n + 1;
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(p_assertion_id=>v_a,p_vaerdi=>'1805',p_kilde_fritekst=>'navngivet')->>'ny_assertion_id')::bigint; n := n + 1;
  PERFORM set_config('app.change_set_id','',true);
  v_pid := red_opret_person('Testperson Fortryd Gammel','kvinde',false,'1806',NULL,NULL);
  IF (SELECT a.date_min FROM fact f JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
        JOIN assertion a ON a.id=c.valgt_assertion_id
       WHERE f.subjekt_type='person' AND f.subjekt_id=v_pid AND f.faktatype='fødsel') IS NOT NULL THEN
    RAISE EXCEPTION 'GAMLE_KALD: den gamle red_opret_person gav grænser';
  END IF;
  n := n + 1;
  RESET ROLE;
  RAISE NOTICE 'GAMLE_KALD_OK: %', n;
END $t$;
ROLLBACK;
SQL
}

# 1) Prod-formet base.
createdb "$dbp"; q "$dbp" -f tests/sql/evidence-promotion-bootstrap.sql
q "$dbp" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$dbp" -f "$tmp/$f"; done
[ "$(a "$dbp" "SELECT to_regprocedure('public.red_edit_oplysning($E7)') IS NOT NULL AND to_regprocedure('public.red_opret_person($P6)') IS NOT NULL")" = t ] \
  || fail "basen $base har ikke de gamle signaturer"

# 2) Før blokken.
kat "$dbp" "$tmp/kat-foer.txt"
md5_foer=$(md5s "$dbp"); acl_foer=$(acls "$dbp")
[ "$md5_foer" = "$PROD_MD5" ] || fail "basen $base's kroppe ≠ prods (md5): $md5_foer"
unit_roed "$dbp" "før blokken"

# 3) Blokken, og data skrevet efter den (en redaktørrettelse med grænser, committet).
out=$(run1 "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "blokken fejlede"; }
unit_groen "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-blok.txt"
out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" <<'SQL' 2>&1
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000056411','dg564-fortryd@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000056411','redaktion','dg564 fortryd','dg564-fortryd@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-56411,false,false);
DO $t$
DECLARE v_fact bigint; v_a bigint; v_n bigint;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-56411,'fødsel') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_raw,uforanderlig)
    VALUES ('fact',v_fact,'1810','1810',true) RETURNING id INTO v_a;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000056411',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(v_a,'7. okt. 1811','7. okt. 1811',NULL,
           p_date_min=>'1811-10-07',p_date_max=>'1811-10-07',p_date_qualifier=>'exact')->>'ny_assertion_id')::bigint;
  RESET ROLE;
  IF (SELECT (date_min,date_qualifier) FROM assertion WHERE id=v_n) IS DISTINCT FROM ('1811-10-07'::date,'exact'::text) THEN
    RAISE EXCEPTION 'DATA_EFTER_BLOKKEN: grænserne blev ikke gemt';
  END IF;
  RAISE NOTICE 'DATA_EFTER_BLOKKEN_OK';
END $t$;
COMMIT;
SQL
) || { echo "$out" >&2; fail "data efter blokken kunne ikke skrives"; }
grep -q 'DATA_EFTER_BLOKKEN_OK' <<<"$out" || { echo "$out" >&2; fail "data efter blokken: OK-linjen mangler"; }

# 4) Fortryd.
out=$(run1 "$dbp" "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen fejlede"; }
kat "$dbp" "$tmp/kat-fortryd.txt"
paritet "$tmp/kat-foer.txt" "$tmp/kat-fortryd.txt" "kataloget efter blok + fortryd ≠ før blokken"
[ "$(md5s "$dbp")" = "$md5_foer" ] || fail "kroppene efter fortryd ≠ før blokken: $(md5s "$dbp")"
[ "$(acls "$dbp")" = "$acl_foer" ] || fail "ACL efter fortryd ≠ før blokken: $(acls "$dbp")"
unit_roed "$dbp" "efter fortryd"
out=$(gamle_kald "$dbp") || { echo "$out" >&2; fail "gamle kald fejlede efter fortryd"; }
grep -q 'GAMLE_KALD_OK: 4' <<<"$out" || { echo "$out" >&2; fail "gamle kald: OK-linjen mangler efter fortryd"; }
# Den gamle writer håndterer rækken fra efter blokken (data bliver stående; ved uændret tekst følger grænserne med).
out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" <<'SQL' 2>&1
BEGIN;
DO $t$
DECLARE v_a bigint; v_n bigint;
BEGIN
  SELECT a.id INTO v_a FROM assertion a JOIN fact f ON f.id=a.target_id AND a.target_type='fact'
   WHERE f.subjekt_type='person' AND f.subjekt_id=-56411 AND a.date_raw='7. okt. 1811';
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000056411',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(v_a,'7. okt. 1811','7. okt. 1811','opdigtet rettelse')->>'ny_assertion_id')::bigint;
  RESET ROLE;
  IF (SELECT date_min FROM assertion WHERE id=v_n) IS DISTINCT FROM '1811-10-07'::date THEN
    RAISE EXCEPTION 'GAMMEL_WRITER: grænserne fulgte ikke med';
  END IF;
  RAISE NOTICE 'DATA_EFTER_FORTRYD_OK';
END $t$;
ROLLBACK;
SQL
) || { echo "$out" >&2; fail "den gamle writer fejlede på data fra efter blokken"; }
grep -q 'DATA_EFTER_FORTRYD_OK' <<<"$out" || { echo "$out" >&2; fail "data efter fortryd: OK-linjen mangler"; }
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")

# 5) Fortryd igen: fejler rent og ændrer intet.
out=$(run1 "$dbp" "$FORTRYD") && { echo "$out" >&2; fail "fortryd to gange lykkedes (vagten slog ikke til)"; }
grep -q 'DATOGRAENSER_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd to gange fejlede uden vagtens kode"; }
kat "$dbp" "$tmp/kat-fortryd2.txt"
cmp -s "$tmp/kat-fortryd.txt" "$tmp/kat-fortryd2.txt" || fail "fortryd to gange ændrede kataloget"

# 6) Blok → fortryd → blok.
out=$(run1 "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "blokken kunne ikke deployes igen efter fortryd"; }
unit_groen "$dbp" "blok efter fortryd"
kat "$dbp" "$tmp/kat-blok2.txt"
paritet "$tmp/kat-blok.txt" "$tmp/kat-blok2.txt" "kataloget efter blok → fortryd → blok ≠ efter første blok"
# Fortryd-filens SET LOCAL gælder ikke efter den i samme transaktion (prøvet med en fortryd, der rulles tilbage).
efter=$( { cat "$FORTRYD"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; echo "ROLLBACK;"; } \
  | { echo "BEGIN;"; cat; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
[ "$efter" = "$standard" ] || fail "fortryd-filens timeouts gælder efter den i samme transaktion ($efter ≠ $standard)"
unit_groen "$dbp" "efter prøve-fortryd med ROLLBACK"
# Runbookens prøve (som MCP's apply_migration: én atomisk transaktion): filen + sentinel-blokken, der tjekker de gamle
# signaturer og så kaster DATOGRAENSER_FORTRYD_PROEVE_OK. Sentinel-blokken står ordret i docs/database-current-state.md
# (§71, »Fortrydelse«); testen skærer den ud derfra.
awk '$0=="DO $proeve_564$" {p=1} p{print} p && $0=="END $proeve_564$;" {exit}' docs/database-current-state.md > "$tmp/sentinel.sql"
[ "$(head -1 "$tmp/sentinel.sql")" = 'DO $proeve_564$' ] && [ "$(tail -1 "$tmp/sentinel.sql")" = 'END $proeve_564$;' ] \
  || fail "sentinel-blokken DO \$proeve_564\$ … mangler i docs/database-current-state.md"
out=$( { cat "$FORTRYD" "$tmp/sentinel.sql"; } | env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) \
  && { echo "$out" >&2; fail "prøven lykkedes (sentinel-blokken skal kaste)"; }
grep -q 'DATOGRAENSER_FORTRYD_PROEVE_OK' <<<"$out" || { echo "$out" >&2; fail "prøven fejlede uden DATOGRAENSER_FORTRYD_PROEVE_OK"; }
kat "$dbp" "$tmp/kat-proeve.txt"
cmp -s "$tmp/kat-blok2.txt" "$tmp/kat-proeve.txt" || fail "prøven ændrede kataloget"
unit_groen "$dbp" "efter runbookens prøve"
out=$(env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/sentinel.sql" 2>&1) && fail "sentinel-blokken lykkedes uden fortryd"
grep -q 'DATOGRAENSER_FORTRYD_PROEVE_FEJL' <<<"$out" || { echo "$out" >&2; fail "sentinel-blokken genkendte ikke manglende fortryd"; }

dropdb "$dbp"
echo DATOGRAENSER_FORTRYD_OK
