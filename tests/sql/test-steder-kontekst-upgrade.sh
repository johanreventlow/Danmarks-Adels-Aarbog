#!/usr/bin/env bash
# Steder-konteksten: blokken `-- BEGIN steder-kontekst` … `-- END steder-kontekst` i db-migrations.sql
# (private.sted_kerneord og public.red_sted_brug, begge kun læsning). Prods deploy-form: blokken alene i ÉN
# psql-transaktion (-1). Blokken behøver ikke stå sidst: senere blokke (steder-navneform m.fl.) ligger efter den.
# Brug: test-steder-kontekst-upgrade.sh <database-præfiks> <base-commit>   (fx … ci_steder_upgrade 7d7e8519)
# Base = prods SQL før blokken: 7d7e8519 (main efter #667; prod efter §91, kortredaktoer-602).
# Blokkens EGEN leverance er prods SQL efter blokken: a2ce435c (SELF). Efter blokken alene sammenlignes kataloget med en
# reference bygget fra SELF's schema.sql + db-rls.sql, og verify efter blokken alene er SELF's db-verify.sql (nutidens
# db-verify kender senere leverancer, som basen endnu ikke har). Nutidens fulde verify og fuld katalogparitet
# (nutidens schema.sql + db-rls.sql) kræver alle aktuelle blokke og prøves først i trin 3.
# 0) Deploy-området skæres som prod-runneren: den må kun rumme de forventede sætninger i den forventede rækkefølge
#    (vagten prøves selv med ekstra sætninger), og dens kode er schema.sql's afsnit, ordret.
# 1) Frisk reference (bootstrap + SELF's schema + rls): hele kataloget; verify-enheden steder-kontekst grøn. Desuden en
#    nutidig reference (bootstrap + nutidens schema + rls) til trin 3.
# 2) Prod-formet base (<base>): enheden rød med »mangler«; blokken i én transaktion: kataloget = SELF's friske, enheden
#    grøn; blokken to gange ændrer ikke kataloget. Mutationer af enheden (rullet tilbage) → præcis VERIFY_FAILED-tekst.
#    test-steder-kontekst og SELF's test-kortredaktoer (nutidens kræver red_placer_sted's signatur fra blokken
#    redaktion-etape1) er grønne på den opgraderede base.
# 3) Hele db-migrations.sql to gange + db-rls.sql oven på: kataloget = nutidens friske.
# 4) Fuld db-verify (SELF's, CI's runner) på en anden, ens opgraderet base.
# 5) DDL-fortryd-runbooken docs/runbooks/2026-12-08-steder-kontekst-ddl-fortryd.sql på en tredje base: før blokken fejler
#    den rent (STEDER_KONTEKST_FORTRYD_IKKE_DEPLOYET) og ændrer intet; efter blokken → kataloget og funktionernes krop/ACL
#    = basens, enheden rød; anden kørsel fejler rent; blokken igen: kataloget = SELF's friske.
# Eksempeldata er opdigtede. Kun lokalt/CI. Ved succes droppes de fem baser, scriptet selv oprettede (<præfiks>_f, _n,
# _p, _v, _r); ved fejl står de tilbage.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
SELF=a2ce435c   # prods SQL efter steder-kontekst-blokken (før steder-navneform)
fail() { echo "STEDER_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] || fail "præfiks='$name' er ikke et rent basenavn (^[a-z][a-z0-9_]*$)"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit='$base' er ikke en ren git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "$D/lokal-forbindelse.sh mangler (kør fra repo-roden)"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres

dbf="${name}_f"; dbn="${name}_n"; dbp="${name}_p"; dbv="${name}_v"; dbr="${name}_r"
FRA='-- BEGIN steder-kontekst'; TIL='-- END steder-kontekst'
ENHED=steder-kontekst
FORTRYD=docs/runbooks/2026-12-08-steder-kontekst-ddl-fortryd.sql
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
# SELF: blokkens egen leverance (prods SQL efter blokken). Referencen og verify efter blokken alene er SELF's.
for f in schema.sql db-rls.sql db-verify.sql; do
  git show "$SELF:$f" > "$tmp/self-$f" || fail "$f findes ikke ved $SELF"
done
mkdir -p "$tmp/self-tests/fixtures"   # testen \ir'er sin fixture ved siden af sig selv
for f in test-kortredaktoer.sql fixtures/kalder-matrix.sql; do
  git show "$SELF:tests/sql/$f" > "$tmp/self-tests/$f" || fail "tests/sql/$f findes ikke ved $SELF"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END kortredaktoer-602' ] \
  || fail "basens db-migrations.sql slutter ikke med kortredaktoer-602"

q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }

# 0) Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"

# Blokkens sætninger, i rækkefølge: en funktion tæller som ét »CREATE … FUNCTION <navn>«; hovedet løber til linjen, der
# ender på »AS $tag$«, og kroppen til første linje med tagget, som skal være præcis »$tag$;«. Alle øvrige ikke-tomme
# linjer uden for kommentarer i kolonne 0 tæller som sætninger.
saetninger() { awk '
  function aabn(linje) {
    if (linje ~ /(^|[[:space:]])AS \$[A-Za-z0-9_]+\$$/) { match(linje, /\$[A-Za-z0-9_]+\$$/); tag = substr(linje, RSTART, RLENGTH); infn = 1 }
    else print "KROPSSTART: " linje
  }
  infn { if (index($0, tag)) { if ($0 != tag ";") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$")) { aabn($0); inhead = 0 } next }
  /^--/ || /^[[:space:]]*$/ { next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z0-9_.]+/); print substr($0, 1, RLENGTH)
    if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
    if (index($0, "$")) aabn($0); else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
cat > "$tmp/forventet.txt" <<'SQL'
CREATE OR REPLACE FUNCTION private.sted_kerneord
REVOKE ALL ON FUNCTION private.sted_kerneord(text) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.red_sted_brug
REVOKE ALL ON FUNCTION public.red_sted_brug(bigint) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_sted_brug(bigint) TO authenticated;
SQL
vagt() { saetninger "$1" > "$tmp/saetn.txt"
  cmp -s "$tmp/forventet.txt" "$tmp/saetn.txt" || { diff "$tmp/forventet.txt" "$tmp/saetn.txt" || true
    echo "blokken må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
SLUT='$red_sted_brug$;'
grep -qxF "$SLUT" "$tmp/deploy.sql" || fail "blokken har ikke slutlinjen $SLUT"
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;' 'ALTER TABLE public.place DISABLE TRIGGER ALL;'; do
  awk -v e="$ekstra" '{print} $0=="REVOKE ALL ON FUNCTION private.sted_kerneord(text) FROM PUBLIC,anon,authenticated,service_role;" && !n {n=1; print e}' \
    "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »${ekstra}«"
done
awk '$0=="$red_sted_brug$;" {print $0 " SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter funktionens slutlinje"
# Blokkens kode er schema.sql's afsnit, ordret.
afsnit() { awk '/^-- ===== steder-kontekst: hvad bruger stedet/ {p=1} p{print} /^-- ===== slut: steder-kontekst =====/ {p=0}' "$1"; }
afsnit "$tmp/deploy.sql" > "$tmp/afsnit-blok.sql"; afsnit schema.sql > "$tmp/afsnit-schema.sql"
[ -s "$tmp/afsnit-blok.sql" ] || fail "kunne ikke skære afsnittet ud af blokken"
cmp -s "$tmp/afsnit-blok.sql" "$tmp/afsnit-schema.sql" || fail "blokkens kode ≠ schema.sql's afsnit"

deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }

# Verify-enheden (nutidens db-verify.sql; den må stå hvor som helst, senere enheder ligger efter den).
awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY $ENHED" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $ENHED" ] \
  || fail "verify-enheden $ENHED mangler i db-verify.sql"
# Enheden i SELF's db-verify.sql skal være den samme som nutidens (steder-navneform ændrer den ikke).
awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' "$tmp/self-db-verify.sql" > "$tmp/v-unit-self.sql"
cmp -s "$tmp/v-unit.sql" "$tmp/v-unit-self.sql" || fail "verify-enheden $ENHED er ændret siden $SELF"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c "NOTICE:  OK: $ENHED — " <<<"$out")" = 1 ] || { echo "$out" >&2; fail "$ENHED: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden $ENHED er rød på $1 ($2)"; fi; }
# Enheden rød med præcis teksten $3 (psql-input $4: SQL før enheden i samme transaktion, rulles tilbage).
unit_roed() { local out
  out=$( { echo "BEGIN;"; echo "${4:-}"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på $1 ($2)"; }
  [ "$(grep -F "ERROR:  " <<<"$out" | sed 's/^.*ERROR:  //')" = "$3" ] \
    || { echo "$out" >&2; fail "verify-enheden fejlede ikke med præcis »$3« på $1 ($2)"; }; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
# paritet <katalogfil> <fejltekst> [referencefil]: referencen er som standard SELF's friske katalog (kat-fresh.txt).
paritet() { local ref="${3:-$tmp/kat-fresh.txt}"
  bash tests/sql/check-catalog-parity.sh "$ref" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$ref" "$1" || true; fail "$2"; }; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_base() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }
# md5 over alle funktioner i public/private: signatur, krop og hele ACL'en.
md5s() { a "$1" "SELECT md5(string_agg(p.oid::regprocedure::text||'='||md5(p.prosrc)||'|'||
  coalesce((SELECT string_agg(CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END||':'||x.privilege_type,
                              ',' ORDER BY CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END
                                           ||':'||x.privilege_type COLLATE \"C\")
              FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x),''),
  E'\n' ORDER BY p.oid::regprocedure::text COLLATE \"C\"))
  FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace,'private'::regnamespace)"; }
nye() { a "$1" "SELECT count(*) FROM pg_proc p WHERE (p.pronamespace='public'::regnamespace AND p.proname='red_sted_brug')
     OR (p.pronamespace='private'::regnamespace AND p.proname='sted_kerneord')"; }

# 1) Frisk reference: SELF's schema.sql + db-rls.sql (blokkens egen leverance), og nutidens til trin 3.
build_start "$dbf"; q "$dbf" -f "$tmp/self-schema.sql"; q "$dbf" -f "$tmp/self-db-rls.sql"
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(nye "$dbf")" = '2' ] || fail "frisk schema.sql har overfladen $(nye "$dbf"), forventet 2"
unit "$dbf" "frisk"
build_start "$dbn"; q "$dbn" -f schema.sql; q "$dbn" -f db-rls.sql
kat "$dbn" "$tmp/kat-nu.txt"

# 2) Prod-formet base: enheden rød, blokken, blok to gange.
build_base "$dbp"
[ "$(nye "$dbp")" = '0' ] || fail "basen $base har allerede blokkens overflade: $(nye "$dbp")"
ROED_MANGLER="VERIFY_FAILED: $ENHED — public.red_sted_brug(bigint) mangler"
unit_roed "$dbp" "basen $base uden blokken" "$ROED_MANGLER"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ $SELF's friske schema.sql"
[ "$(nye "$dbp")" = '2' ] || fail "overfladen efter blokken er $(nye "$dbp"), forventet 2"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
unit "$dbp" "efter blokken to gange"
standard=$(a "$dbp" "SELECT 'timeouts=' || current_setting('lock_timeout') || '|' || current_setting('statement_timeout')")
# Mutationer af enheden (hver i en transaktion, der rulles tilbage).
unit_roed "$dbp" "red_sted_brug kan kaldes af anon" \
  "VERIFY_FAILED: $ENHED — red_sted_brug skal kun kunne kaldes af authenticated" \
  "GRANT EXECUTE ON FUNCTION public.red_sted_brug(bigint) TO anon;"
unit_roed "$dbp" "red_sted_brug kan kaldes af PUBLIC" \
  "VERIFY_FAILED: $ENHED — red_sted_brug skal kun kunne kaldes af authenticated" \
  "GRANT EXECUTE ON FUNCTION public.red_sted_brug(bigint) TO PUBLIC;"
unit_roed "$dbp" "red_sted_brug ikke SECURITY DEFINER" \
  "VERIFY_FAILED: $ENHED — red_sted_brug er ikke SECURITY DEFINER med search_path=public" \
  "ALTER FUNCTION public.red_sted_brug(bigint) SECURITY INVOKER;"
unit_roed "$dbp" "sted_kerneord uden fast search_path" \
  "VERIFY_FAILED: $ENHED — private.sted_kerneord er ikke IMMUTABLE med search_path=pg_catalog" \
  "ALTER FUNCTION private.sted_kerneord(text) RESET search_path;"
unit_roed "$dbp" "sted_kerneord kan kaldes af authenticated" \
  "VERIFY_FAILED: $ENHED — private.sted_kerneord kan kaldes af PUBLIC eller en klientrolle" \
  "GRANT EXECUTE ON FUNCTION private.sted_kerneord(text) TO authenticated;"
unit "$dbp" "efter mutationerne (rullet tilbage)"
# SQL-testene på den opgraderede base (de rulles selv tilbage).
for fil in tests/sql/test-steder-kontekst.sql "$tmp/self-tests/test-kortredaktoer.sql"; do
  t=$(basename "$fil" .sql)
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$fil" 2>&1) \
    || { echo "$out" | tail -20 >&2; fail "$t.sql fejlede på den opgraderede base"; }
  grep -qx "OK $t" <<<"$out" || { echo "$out" >&2; fail "$t.sql nåede ikke sin OK-linje"; }
done

# 3) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
done
unit "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ nutidens friske schema.sql" "$tmp/kat-nu.txt"

# 4) Fuld db-verify (SELF's) på en ens opgraderet base: runneren er CI's, med db-verify.sql peget på SELF's udgave.
build_base "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
sed -e "s#^.ir ../../db-verify.sql\$#\\\\i $tmp/self-db-verify.sql#" -e "s#^.ir reimport-writer-v2-bootstrap.sql\$#\\\\i tests/sql/reimport-writer-v2-bootstrap.sql#" \
  tests/sql/run-db-verify-disposable.sql > "$tmp/run-self-verify.sql"
grep -qF "\\i $tmp/self-db-verify.sql" "$tmp/run-self-verify.sql" || fail "kunne ikke pege runneren på $SELF's db-verify.sql"
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f "$tmp/run-self-verify.sql" > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"

# 5) DDL-fortryd-runbooken på en tredje prod-formet base.
[ -f "$FORTRYD" ] || fail "$FORTRYD mangler"
! grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*(TRANSACTION|WORK)?[[:space:]]*;' "$FORTRYD" \
  || fail "fortryd-filen må ikke rumme BEGIN/COMMIT/ROLLBACK"
! grep -q '^\\' "$FORTRYD" || fail "fortryd-filen må ikke rumme psql-metakommandoer"
grep -q "^SET LOCAL lock_timeout = '2s';$" "$FORTRYD" && grep -q "^SET LOCAL statement_timeout = '30s';$" "$FORTRYD" \
  && [ "$(tail -1 "$FORTRYD")" = "SET LOCAL statement_timeout TO DEFAULT;" ] || fail "fortryd-filens timeouts mangler"
run1() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$2" 2>&1; }
build_base "$dbr"
kat "$dbr" "$tmp/kat-base-r.txt"
md5_base=$(md5s "$dbr")
# 5a) Før blokken: fejler rent og ændrer intet.
out=$(run1 "$dbr" "$FORTRYD") && { echo "$out" >&2; fail "fortryd-filen gik igennem uden blokken"; }
grep -q 'STEDER_KONTEKST_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd-filen uden blokken fejlede uden vagtens kode"; }
kat "$dbr" "$tmp/kat-r0.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-r0.txt" || fail "fortryd-filen uden blokken ændrede kataloget"
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "fortryd-filen uden blokken ændrede funktionerne"
# 5b) Blokken, så fortryd-filen: kataloget og funktionerne = basens; enheden rød.
out=$(deploy "$dbr") || { echo "$out" >&2; fail "deploy på fortryd-basen fejlede"; }
unit "$dbr" "efter blokken (fortryd-basen)"
out=$(run1 "$dbr" "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen fejlede"; }
kat "$dbr" "$tmp/kat-fortryd.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" || { diff "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" | head -20 >&2; fail "kataloget efter fortryd ≠ basens"; }
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "funktionernes krop/ACL efter fortryd ≠ basens"
[ "$(nye "$dbr")" = '0' ] || fail "overfladen efter fortryd er $(nye "$dbr"), forventet 0"
unit_roed "$dbr" "efter blok + fortryd" "$ROED_MANGLER"
# 5c) Fortryd-filen igen: fejler rent og ændrer intet; timeouts gælder ikke efter den. Så blokken igen: kataloget = frisk.
out=$(run1 "$dbr" "$FORTRYD") && { echo "$out" >&2; fail "fortryd to gange lykkedes (vagten slog ikke til)"; }
grep -q 'STEDER_KONTEKST_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd to gange fejlede uden vagtens kode"; }
kat "$dbr" "$tmp/kat-r2.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-r2.txt" || fail "fortryd to gange ændrede kataloget"
efter=$( { echo "BEGIN;"; cat "$tmp/deploy.sql" "$FORTRYD"; echo "SELECT 'timeouts=' || current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbr" -f - 2>&1 | tail -1)
[ "$efter" = "$standard" ] || fail "fortryd-filens timeouts gælder efter den i samme transaktion ($efter ≠ $standard)"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke deployes efter fortryd"; }
unit "$dbr" "blok efter fortryd"
kat "$dbr" "$tmp/kat-igen.txt"
paritet "$tmp/kat-igen.txt" "kataloget efter blok → fortryd → blok ≠ $SELF's friske schema.sql"

for d in "$dbf" "$dbn" "$dbp" "$dbv" "$dbr"; do dropdb "$d"; done
echo "OK test-steder-kontekst-upgrade"
