#!/usr/bin/env bash
# Kortredaktøren (#602): blokken `-- BEGIN kortredaktoer-602` … `-- END kortredaktoer-602` sidst i db-migrations.sql
# (private.kortred_7b_aaben, public.red_kortredaktoer_liste/red_placer_sted/red_placer_gods, private.place_slet_i_brug og
# constraint-triggeren trg_place_slet_i_brug). Prods deploy-form: blokken alene i ÉN psql-transaktion (-1).
# Brug: test-kortredaktoer-upgrade.sh <database-præfiks> <base-commit>   (fx … ci_kortred_upgrade 31dd18fd)
# Base = prods SQL før blokken: 31dd18fd (sidste DB-commit i main; prod efter §89, import-evidens-l1a).
# 0) Deploy-området skæres som prod-runneren: blokken skal stå sidst; den må kun rumme de forventede sætninger i den
#    forventede rækkefølge (vagten prøves selv med ekstra sætninger), og dens kode er schema.sql's afsnit, ordret.
# 1) Frisk reference (bootstrap + schema + rls): hele kataloget; verify-enheden kortredaktoer-602 grøn.
# 2) Prod-formet base (<base>): enheden rød med »mangler«; blokken i én transaktion: kataloget = frisk, enheden grøn;
#    blokken to gange ændrer ikke kataloget, og anden kørsel tager ingen ACCESS EXCLUSIVE-lås på place (R8); blokkens
#    SET LOCAL gælder ikke efter den. Mutationer af enheden (rullet tilbage) → præcis VERIFY_FAILED-tekst. De to SQL-tests
#    (test-kortredaktoer, test-kortredaktoer-slettevagt) er grønne på den opgraderede base.
# 3) Hele db-migrations.sql to gange + db-rls.sql oven på: kataloget = frisk.
# 4) Fuld db-verify (CI's runner) på en anden, ens opgraderet base.
# 5) DDL-fortryd-runbooken docs/runbooks/2026-12-07-kortredaktoer-602-ddl-fortryd.sql på en tredje base: før blokken fejler
#    den rent (KORTRED_FORTRYD_IKKE_DEPLOYET) og ændrer intet; efter blok + to sæt skrevet med writerne → kataloget =
#    basens, enheden rød; sættene fortrydes uden force uden divergenser (data som før); anden kørsel fejler rent; blokken
#    igen: kataloget = frisk.
# Eksempeldata er opdigtede. Kun lokalt/CI. Ved succes droppes de fire baser, scriptet selv oprettede (<præfiks>_f, _p,
# _v, _r); ved fejl står de tilbage.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "KORTRED_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] || fail "præfiks='$name' er ikke et rent basenavn (^[a-z][a-z0-9_]*$)"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit='$base' er ikke en ren git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "$D/lokal-forbindelse.sh mangler (kør fra repo-roden)"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres

dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"; dbr="${name}_r"
FRA='-- BEGIN kortredaktoer-602'; TIL='-- END kortredaktoer-602'
ENHED=kortredaktoer-602
FORTRYD=docs/runbooks/2026-12-07-kortredaktoer-602-ddl-fortryd.sql
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END import-evidens-l1a' ] \
  || fail "basens db-migrations.sql slutter ikke med import-evidens-l1a"

q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }

# 0) Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken kortredaktoer-602 skal stå sidst i db-migrations.sql"

# Blokkens sætninger, i rækkefølge (som i test-kort-spor2-upgrade.sh): en funktion tæller som ét »CREATE … FUNCTION
# <navn>«; hovedet løber til linjen, der ender på »AS $tag$«, og kroppen til første linje med tagget, som skal være præcis
# »$tag$;«. En DO-blok (»DO $tag$« alene på linjen) tæller som én sætning med samme slutregel. Alle øvrige ikke-tomme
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
  /^DO \$[A-Za-z0-9_]+\$$/ { print; tag = substr($0, 4); infn = 1; next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z0-9_.]+/); print substr($0, 1, RLENGTH)
    if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
    if (index($0, "$")) aabn($0); else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
cat > "$tmp/forventet.txt" <<'SQL'
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE FUNCTION private.kortred_7b_aaben
REVOKE ALL ON FUNCTION private.kortred_7b_aaben(text,bigint) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.red_kortredaktoer_liste
REVOKE ALL ON FUNCTION public.red_kortredaktoer_liste() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_kortredaktoer_liste() TO authenticated;
CREATE OR REPLACE FUNCTION public.red_placer_sted
REVOKE ALL ON FUNCTION public.red_placer_sted(bigint,double precision,double precision,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_placer_sted(bigint,double precision,double precision,text,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.red_placer_gods
REVOKE ALL ON FUNCTION public.red_placer_gods(bigint,double precision,double precision,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_placer_gods(bigint,double precision,double precision,text) TO authenticated;
CREATE OR REPLACE FUNCTION private.place_slet_i_brug
REVOKE ALL ON FUNCTION private.place_slet_i_brug() FROM PUBLIC,anon,authenticated,service_role;
DO $place_slet_i_brug_trigger$
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
SQL
vagt() { saetninger "$1" > "$tmp/saetn.txt"
  cmp -s "$tmp/forventet.txt" "$tmp/saetn.txt" || { diff "$tmp/forventet.txt" "$tmp/saetn.txt" || true
    echo "blokken må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
SLUT='$place_slet_i_brug_trigger$;'
grep -qxF "$SLUT" "$tmp/deploy.sql" || fail "blokken har ikke slutlinjen $SLUT"
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;' 'ALTER TABLE public.place DISABLE TRIGGER ALL;'; do
  awk -v e="$ekstra" '{print} $0=="REVOKE ALL ON FUNCTION private.place_slet_i_brug() FROM PUBLIC,anon,authenticated,service_role;" && !n {n=1; print e}' \
    "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »${ekstra}«"
done
awk '$0=="$place_slet_i_brug_trigger$;" {print $0 " SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter DO-blokkens slutlinje"
# R8: triggeren oprettes betinget; et ubetinget DROP TRIGGER (ACCESS EXCLUSIVE på place) må ikke vende tilbage.
! grep -Eiq '^[[:space:]]*DROP[[:space:]]+TRIGGER' "$tmp/deploy.sql" || fail "blokken må ikke rumme DROP TRIGGER (ACCESS EXCLUSIVE på place)"
# Blokkens kode er schema.sql's afsnit, ordret.
afsnit() { awk '/^-- ===== #602 kortredaktør, del A: arbejdsliste/ {p=1} p{print} /^-- ===== slut: #602 kortredaktør, del A =====/ {p=0}' "$1"; }
afsnit "$tmp/deploy.sql" > "$tmp/afsnit-blok.sql"; afsnit schema.sql > "$tmp/afsnit-schema.sql"
[ -s "$tmp/afsnit-blok.sql" ] || fail "kunne ikke skære afsnittet ud af blokken"
cmp -s "$tmp/afsnit-blok.sql" "$tmp/afsnit-schema.sql" || fail "blokkens kode ≠ schema.sql's afsnit"

deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }

# Verify-enheden.
awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY $ENHED" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $ENHED" ] \
  || fail "verify-enheden $ENHED mangler i db-verify.sql"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $ENHED" ] || fail "verify-enheden $ENHED skal stå sidst i db-verify.sql"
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
paritet() { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }; }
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
nye() { a "$1" "SELECT
  (SELECT count(*) FROM pg_proc p WHERE (p.pronamespace='public'::regnamespace AND p.proname IN
      ('red_kortredaktoer_liste','red_placer_sted','red_placer_gods'))
     OR (p.pronamespace='private'::regnamespace AND p.proname IN ('kortred_7b_aaben','place_slet_i_brug')))||','||
  (SELECT count(*) FROM pg_trigger WHERE tgname='trg_place_slet_i_brug')"; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(nye "$dbf")" = '5,1' ] || fail "frisk schema.sql har overfladen $(nye "$dbf"), forventet 5,1"
unit "$dbf" "frisk"

# 2) Prod-formet base: enheden rød, blokken, blok to gange.
build_base "$dbp"
[ "$(nye "$dbp")" = '0,0' ] || fail "basen $base har allerede blokkens overflade: $(nye "$dbp")"
ROED_MANGLER="VERIFY_FAILED: $ENHED — public.red_kortredaktoer_liste() mangler"
unit_roed "$dbp" "basen $base uden blokken" "$ROED_MANGLER"
kat "$dbp" "$tmp/kat-base.txt"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
[ "$(nye "$dbp")" = '5,1' ] || fail "overfladen efter blokken er $(nye "$dbp"), forventet 5,1"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
unit "$dbp" "efter blokken to gange"
# R8: anden kørsel tager ingen ACCESS EXCLUSIVE-lås på place (triggeren oprettes kun, når den mangler).
laas=$( { echo "BEGIN;"; cat "$tmp/deploy.sql"
          echo "SELECT 'laas=' || count(*) FROM pg_locks WHERE pid = pg_backend_pid() AND locktype = 'relation'
                  AND relation = 'public.place'::regclass AND mode = 'AccessExclusiveLock';"
          echo "SELECT 'timeouts=' || current_setting('lock_timeout') || '|' || current_setting('statement_timeout');"
          echo "ROLLBACK;"; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) \
  || { echo "$laas" >&2; fail "låsprøven fejlede"; }
grep -qx 'laas=0' <<<"$laas" || { echo "$laas" >&2; fail "anden kørsel af blokken tog ACCESS EXCLUSIVE på place"; }
standard=$(a "$dbp" "SELECT 'timeouts=' || current_setting('lock_timeout') || '|' || current_setting('statement_timeout')")
grep -qx "$standard" <<<"$laas" || { echo "$laas" >&2; fail "blokkens SET LOCAL gælder efter den i samme transaktion"; }
# Mutationer af enheden (hver i en transaktion, der rulles tilbage).
unit_roed "$dbp" "arbejdslisten kan kaldes af anon" \
  "VERIFY_FAILED: $ENHED — public.red_kortredaktoer_liste() skal kun kunne kaldes af authenticated" \
  "GRANT EXECUTE ON FUNCTION public.red_kortredaktoer_liste() TO anon;"
unit_roed "$dbp" "placer_sted kan kaldes af PUBLIC" \
  "VERIFY_FAILED: $ENHED — public.red_placer_sted(bigint,double precision,double precision,text,boolean) skal kun kunne kaldes af authenticated" \
  "GRANT EXECUTE ON FUNCTION public.red_placer_sted(bigint,double precision,double precision,text,boolean) TO PUBLIC;"
unit_roed "$dbp" "placer_gods ikke SECURITY DEFINER" \
  "VERIFY_FAILED: $ENHED — public.red_placer_gods(bigint,double precision,double precision,text) er ikke SECURITY DEFINER med search_path=public" \
  "ALTER FUNCTION public.red_placer_gods(bigint,double precision,double precision,text) SECURITY INVOKER;"
unit_roed "$dbp" "7b-prædikatet kan kaldes af authenticated" \
  "VERIFY_FAILED: $ENHED — private.kortred_7b_aaben(text,bigint) kan kaldes af PUBLIC eller en klientrolle" \
  "GRANT EXECUTE ON FUNCTION private.kortred_7b_aaben(text,bigint) TO authenticated;"
unit_roed "$dbp" "slettevagtens funktion kan kaldes af anon" \
  "VERIFY_FAILED: $ENHED — private.place_slet_i_brug() kan kaldes af PUBLIC eller en klientrolle" \
  "GRANT EXECUTE ON FUNCTION private.place_slet_i_brug() TO anon;"
ROED_TRIG="VERIFY_FAILED: $ENHED — trg_place_slet_i_brug er ikke en aktiv AFTER DELETE FOR EACH ROW-constraint-trigger, DEFERRABLE INITIALLY DEFERRED, der kalder private.place_slet_i_brug()"
unit_roed "$dbp" "triggeren slået fra" "$ROED_TRIG" "ALTER TABLE public.place DISABLE TRIGGER trg_place_slet_i_brug;"
unit_roed "$dbp" "triggeren ikke udskudt" "$ROED_TRIG" \
  "DROP TRIGGER trg_place_slet_i_brug ON public.place;
   CREATE CONSTRAINT TRIGGER trg_place_slet_i_brug AFTER DELETE ON public.place
     FOR EACH ROW EXECUTE FUNCTION private.place_slet_i_brug();"
unit_roed "$dbp" "triggeren kun deferrable, ikke initially deferred" "$ROED_TRIG" \
  "DROP TRIGGER trg_place_slet_i_brug ON public.place;
   CREATE CONSTRAINT TRIGGER trg_place_slet_i_brug AFTER DELETE ON public.place
     DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION private.place_slet_i_brug();"
unit_roed "$dbp" "triggeren er en almindelig trigger" "$ROED_TRIG" \
  "DROP TRIGGER trg_place_slet_i_brug ON public.place;
   CREATE TRIGGER trg_place_slet_i_brug AFTER DELETE ON public.place
     FOR EACH ROW EXECUTE FUNCTION private.place_slet_i_brug();"
unit_roed "$dbp" "triggeren mangler" "VERIFY_FAILED: $ENHED — trg_place_slet_i_brug mangler på place" \
  "DROP TRIGGER trg_place_slet_i_brug ON public.place;"
unit "$dbp" "efter mutationerne (rullet tilbage)"
# De to SQL-tests på den opgraderede base (de rulles selv tilbage).
for t in test-kortredaktoer test-kortredaktoer-slettevagt; do
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "tests/sql/$t.sql" 2>&1) \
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
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"

# 4) Fuld db-verify på en ens opgraderet base.
build_base "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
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
RED_UID='11000000-0000-0000-0000-00000000ca03'
som_red() { { echo "BEGIN;"
    echo "DO \$s\$ BEGIN PERFORM set_config('app.change_set_id', '', true); PERFORM set_config('request.jwt.claim.sub', '$RED_UID', true); END \$s\$;"
    echo "SET LOCAL ROLE authenticated;"; echo "$2"; echo "COMMIT;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1; }
cat > "$tmp/fixtur.sql" <<'SQL'
BEGIN;
\i tests/sql/fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO public.place(id, navn, type, parent_id, lat, lon) VALUES
  (-60201, '__t3kr_by__', 'by', NULL, NULL, NULL);
INSERT INTO public.estate(id, navn, slags, sted_id) VALUES
  (-60201, '__t3kr_gaard__', 'gård', NULL);
COMMIT;
SQL
# Data (place, estate og godssted-oprettelsen) og log som fingeraftryk.
data_aftryk() { a "$1" "SELECT md5((SELECT coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.id),'') FROM public.place p)
    || (SELECT coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id),'') FROM public.estate e))
    || ' sæt=' || (SELECT count(*) FROM public.change_set) || ' events=' || (SELECT count(*) FROM public.change_event)"; }
build_base "$dbr"
env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbr" -f "$tmp/fixtur.sql" >/dev/null 2>"$tmp/fixtur.err" \
  || { cat "$tmp/fixtur.err" >&2; fail "fixturen fejlede på $dbr"; }
kat "$dbr" "$tmp/kat-base-r.txt"
md5_base=$(md5s "$dbr")
aftryk_base=$(data_aftryk "$dbr")
# 5a) Før blokken: fejler rent og ændrer intet.
out=$(run1 "$dbr" "$FORTRYD") && { echo "$out" >&2; fail "fortryd-filen gik igennem uden blokken"; }
grep -q 'KORTRED_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd-filen uden blokken fejlede uden vagtens kode"; }
[ "$(data_aftryk "$dbr")" = "$aftryk_base" ] || fail "fortryd-filen uden blokken ændrede data eller log"
kat "$dbr" "$tmp/kat-r0.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-r0.txt" || fail "fortryd-filen uden blokken ændrede kataloget"
# 5b) Blokken, to sæt skrevet med writerne (placering af et sted og af et gods → nyt godssted).
out=$(deploy "$dbr") || { echo "$out" >&2; fail "deploy på fortryd-basen fejlede"; }
unit "$dbr" "efter blokken (fortryd-basen)"
out=$(som_red "$dbr" "SELECT public.red_placer_sted(-60201, 55.5, 10.5, 'sikker');") \
  || { echo "$out" >&2; fail "red_placer_sted fejlede"; }
out=$(som_red "$dbr" "SELECT 'godssted=' || public.red_placer_gods(-60201, 55.6, 10.6, 'omtrentlig');") \
  || { echo "$out" >&2; fail "red_placer_gods fejlede"; }
G=$(sed -n 's/^godssted=//p' <<<"$out"); [[ "$G" =~ ^[0-9]+$ ]] || { echo "$out" >&2; fail "red_placer_gods gav intet sted-id"; }
SAETTE=$(a "$dbr" "SELECT string_agg(id::text, ' ' ORDER BY id DESC) FROM public.change_set WHERE operation = 'kortredaktoer'")
[ "$(wc -w <<<"$SAETTE" | tr -d " ")" = 2 ] || fail "ventede præcis to kortredaktoer-sæt, fik »${SAETTE}«"
[ "$(a "$dbr" "SELECT lat||'|'||koord_kilde||'|'||koord_sikkerhed FROM public.place WHERE id = $G")" = '55.6|redaktoer|omtrentlig' ] \
  || fail "godsstedet har ikke det placerede punkt"
# 5c) Fortryd-filen: kataloget og funktionerne (krop og ACL) = basens; enheden rød; ingen data ændret af filen.
aftryk_blok=$(data_aftryk "$dbr")
out=$(run1 "$dbr" "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen fejlede"; }
kat "$dbr" "$tmp/kat-fortryd.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" || true; fail "kataloget efter blok + fortryd ≠ basen $base"; }
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" || { diff "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" | head -20 >&2; fail "kataloget efter fortryd ≠ basens"; }
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "funktionernes krop/ACL efter fortryd ≠ basens"
[ "$(nye "$dbr")" = '0,0' ] || fail "overfladen efter fortryd er $(nye "$dbr"), forventet 0,0"
[ "$(data_aftryk "$dbr")" = "$aftryk_blok" ] || fail "fortryd-filen ændrede data eller log"
unit_roed "$dbr" "efter blok + fortryd" "$ROED_MANGLER"
# 5d) Sættene (skrevet med writerne, mens blokken stod) fortrydes uden force, nyeste først; data som før placeringerne.
for cs in $SAETTE; do
  out=$(som_red "$dbr" "SELECT public.red_fortryd_change_set($cs);") \
    || { echo "$out" >&2; fail "fortryd af sæt $cs efter fortryd-filen uden force fejlede"; }
  grep -q '"divergenser": 0[,}]' <<<"$out" || { echo "$out" >&2; fail "fortryd af sæt $cs gav divergenser: $out"; }
  echo "efter fortryd-filen: fortryd af sæt $cs: $out"
done
[ "$(a "$dbr" "SELECT count(*) FROM public.place WHERE id = $G")" = 0 ] || fail "godsstedet blev ikke fjernet af fortrydelsen"
[ "$(a "$dbr" "SELECT coalesce(lat::text,'-')||'|'||coalesce(koord_kilde,'-') FROM public.place WHERE id = -60201")" = '-|-' ] \
  || fail "stedets punkt blev ikke fortrudt"
[ "$(a "$dbr" "SELECT coalesce(godssted_id::text,'-') FROM public.estate WHERE id = -60201")" = '-' ] || fail "godssted_id blev ikke fortrudt"
# 5e) Fortryd-filen igen: fejler rent og ændrer intet. Så blokken igen: kataloget = frisk.
aftryk_fortrudt=$(data_aftryk "$dbr")
out=$(run1 "$dbr" "$FORTRYD") && { echo "$out" >&2; fail "fortryd to gange lykkedes (vagten slog ikke til)"; }
grep -q 'KORTRED_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd to gange fejlede uden vagtens kode"; }
[ "$(data_aftryk "$dbr")" = "$aftryk_fortrudt" ] || fail "fortryd to gange ændrede data eller log"
efter=$( { echo "BEGIN;"; cat "$tmp/deploy.sql" "$FORTRYD"; echo "SELECT 'timeouts=' || current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbr" -f - 2>&1 | tail -1)
[ "$efter" = "$standard" ] || fail "fortryd-filens timeouts gælder efter den i samme transaktion ($efter ≠ $standard)"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke deployes efter fortryd"; }
unit "$dbr" "blok efter fortryd"
kat "$dbr" "$tmp/kat-igen.txt"
paritet "$tmp/kat-igen.txt" "kataloget efter blok → fortryd → blok ≠ frisk schema.sql"

for d in "$dbf" "$dbp" "$dbv" "$dbr"; do dropdb "$d"; done
echo "OK test-kortredaktoer-upgrade"
