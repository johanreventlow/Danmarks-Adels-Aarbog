#!/usr/bin/env bash
# #564 datogrænser ved redigering og »Opret person«. Prods deploy-form: blokken `-- BEGIN datograenser-564` …
# `-- END datograenser-564` sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken sætter
# lock_timeout/statement_timeout, dropper de ældre signaturer (red_edit_oplysning med 4 og 7 argumenter, red_opret_person
# med 6) og opretter de nye (red_edit_oplysning med 10, red_opret_person med 12). Ingen data.
# Brug: test-datograenser-upgrade.sh <database-præfiks> <base-commit>   (fx … dg564_x 65c97c27)
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange): de gamle signaturer, én pr. navn; deres ACL gemmes.
# 3) Deploy-transaktionen: præcis én overload pr. navn (de nye), samme ACL som de gamle, kataloget = frisk; gamle
#    positionelle og navngivne kald virker; blokken to gange ændrer intet, og dens SET LOCAL gælder ikke efter den.
#    tests/sql/test-redaktion-oplysning.sql (med #564's funktionelle tests) er grøn på den opgraderede base.
# 4) Hele den aktuelle db-migrations.sql to gange (+ db-rls.sql) oven på: stadig præcis én overload pr. navn (ældre
#    blokke genskaber de gamle former; blokken sidst rydder op), kataloget = frisk.
# 5) Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Verify-enheden datograenser-564 (db-verify.sql) er rød på den prod-formede base med den præcise tekst fra runbooken,
# grøn på frisk base, efter blokken (én og to gange) og efter hele migrationen. Den fanger også prods kroppe lagt under de
# nye signaturer (rullet tilbage). Enheden kildevaelger-389 er grøn både før og efter blokken.
# Sætningsvagten prøves selv: en ekstra sætning i kolonne 0, indrykket, som DROP, efter en krops slutlinje eller i et
# funktionshoved skal afvises. Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p,
# _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN datograenser-564'; TIL='-- END datograenser-564'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "DATOGRAENSER_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken datograenser-564 skal stå sidst i db-migrations.sql"

# Blokkens sætninger, i rækkefølge (samme vagt som test-kildevaelger-upgrade.sh). En funktion tæller som ét
# »CREATE … FUNCTION <navn>«: hovedet springes over til »AS $$« (et ';' i hovedet afvises), kroppen til første linje med
# '$$', som skal være præcis »END $$;«. Alle øvrige ikke-tomme linjer uden for kommentarer i kolonne 0 tæller som
# sætninger — også indrykkede og SELECT i kolonne 0.
saetninger() { awk '
  infn { if (index($0, "$$")) { if ($0 != "END $$;") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$$")) { if ($0 !~ / AS \$\$$|^AS \$\$$/) print "KROPSSTART: " $0; inhead = 0; infn = 1 } next }
  /^--/ || /^[[:space:]]*$/ { next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z_.]+/); print substr($0, 1, RLENGTH)
    if (index($0, "$$")) { if ($0 !~ / AS \$\$$/) print "KROPSSTART: " $0; infn = 1 } else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
E4='bigint,text,text,text'; E7="$E4,bigint,text,boolean"; E10="$E7,date,date,text"
P6='text,text,boolean,text,text,text'; P12="$P6,date,date,text,date,date,text"
ALLE='FROM PUBLIC,anon,authenticated,service_role;'
FORVENTET_SAETNINGER="SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DROP FUNCTION IF EXISTS public.red_edit_oplysning($E4);
DROP FUNCTION IF EXISTS public.red_edit_oplysning($E7);
DROP FUNCTION IF EXISTS public.red_opret_person($P6);
CREATE OR REPLACE FUNCTION red_edit_oplysning
REVOKE ALL ON FUNCTION public.red_edit_oplysning($E10) $ALLE
GRANT EXECUTE ON FUNCTION public.red_edit_oplysning($E10) TO authenticated;
CREATE OR REPLACE FUNCTION red_opret_person
REVOKE ALL ON FUNCTION public.red_opret_person($P12) $ALLE
GRANT EXECUTE ON FUNCTION public.red_opret_person($P12) TO authenticated;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;"
vagt() { local saetn; saetn=$(saetninger "$1")
  [ "$saetn" = "$FORVENTET_SAETNINGER" ] || { diff <(echo "$FORVENTET_SAETNINGER") <(echo "$saetn") || true
    echo "blokken må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;'; do
  awk -v e="$ekstra" '{print} $0=="END $$;" && !s {s=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
awk '$0=="END $$;" && !s {s=1; print "END $$; SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter en krops slutlinje"
awk '/^CREATE OR REPLACE FUNCTION red_edit_oplysning\($/ && !s {s=1; print; print "); SELECT 1; CREATE FUNCTION x("; next} {print}' \
  "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke et ';' i et funktionshoved"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }

# Verify-enhederne: datograenser-564 (prods prøve og efterkontrol) og kildevaelger-389 (skal forblive grøn).
udskaer_enhed() { awk -v fra="-- BEGIN-VERIFY $1" -v til="-- END-VERIFY $1" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$2"
  [ "$(head -1 "$2")" = "-- BEGIN-VERIFY $1" ] && [ "$(tail -1 "$2")" = "-- END-VERIFY $1" ] || fail "verify-enheden $1 mangler i db-verify.sql"; }
udskaer_enhed datograenser-564 "$tmp/v-unit.sql"
udskaer_enhed kildevaelger-389 "$tmp/v-389.sql"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: datograenser-564 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "datograenser-564: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden datograenser-564 er rød på $1 ($2)"; fi; }
unit389() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-389.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: kildevaelger-389 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "kildevaelger-389: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden kildevaelger-389 er rød på $1 ($2)"; fi; }
# Den præcise røde tekst på prods base (står ordret i docs/database-current-state.md §71, Forhåndstjek).
ROED="VERIFY_FAILED: datograenser-564: public.red_edit_oplysning($E10) mangler"

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }; }
NAVNE="'red_edit_oplysning','red_opret_person'"
overloads() { a "$1" "SELECT string_agg(p.oid::regprocedure::text, ' ' ORDER BY p.oid::regprocedure::text)
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN ($NAVNE)"; }
GAMLE="red_edit_oplysning($E7) red_opret_person($P6)"
NYE="red_edit_oplysning($E10) red_opret_person($P12)"
acl() { a "$1" "SELECT string_agg(p.proname||':'||coalesce((SELECT string_agg(CASE WHEN r.grantee=0 THEN 'PUBLIC'
    ELSE r.grantee::regrole::text END||'='||r.privilege_type, ',' ORDER BY 1) FROM aclexplode(coalesce(p.proacl,
    acldefault('f',p.proowner))) r WHERE r.grantee=0 OR r.grantee::regrole::text IN ('anon','authenticated','service_role')),''),
    ' ' ORDER BY p.proname)
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN ($NAVNE)"; }
# Gamle kald som redaktør (positionelle og navngivne med de gamle parametre), i en transaktion, der rulles tilbage. De
# gamle kald sender ingen grænser: ved uændret datotekst beholdes de gamle grænser; red_opret_person som før #564.
gamle_kald() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" <<'SQL' 2>&1
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000056401','dg564-upgrade@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000056401','redaktion','dg564 upgrade','dg564-upgrade@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-56401,false,false);
DO $t$
DECLARE v_fact bigint; v_a bigint; v_n bigint; v_pid bigint; n int := 0; r record;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-56401,'fødsel') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,date_raw,uforanderlig)
    VALUES ('fact',v_fact,'2. jan. 1801','1801-01-02','1801-01-02','exact','2. jan. 1801',true) RETURNING id INTO v_a;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000056401',true);
  SET LOCAL ROLE authenticated;
  -- 4 positionelle (som web før #389)
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(v_a,'2. jan. 1801','2. jan. 1801','note p4')->>'ny_assertion_id')::bigint;
  IF (SELECT (date_min,date_qualifier) FROM assertion WHERE id=v_n) IS DISTINCT FROM ('1801-01-02'::date,'exact'::text) THEN
    RAISE EXCEPTION 'GAMLE_KALD: 4 positionelle mistede grænserne'; END IF;
  n := n + 1;
  -- 7 positionelle (som web efter #389, uden kilde)
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(v_a,'v',NULL,'note p7',NULL,NULL,NULL)->>'ny_assertion_id')::bigint;
  IF (SELECT (vaerdi_tekst,date_max) FROM assertion WHERE id=v_n) IS DISTINCT FROM ('v'::text,'1801-01-02'::date) THEN
    RAISE EXCEPTION 'GAMLE_KALD: 7 positionelle'; END IF;
  n := n + 1;
  -- navngivne med de gamle parametre
  PERFORM set_config('app.change_set_id','',true);
  v_n := (red_edit_oplysning(p_assertion_id=>v_a,p_vaerdi=>'w',p_kilde_fritekst=>'note navngivet')->>'ny_assertion_id')::bigint;
  IF (SELECT citat_tekst FROM citation WHERE assertion_id=v_n) IS DISTINCT FROM 'note navngivet' THEN
    RAISE EXCEPTION 'GAMLE_KALD: navngivet'; END IF;
  n := n + 1;
  -- red_opret_person: 1, 6 positionelle og navngivne
  PERFORM set_config('app.change_set_id','',true);
  v_pid := red_opret_person('Testperson Opgradering Et');
  n := n + 1;
  PERFORM set_config('app.change_set_id','',true);
  v_pid := red_opret_person('Testperson Opgradering To','mand',false,'1801','1870','Kammerjunker');
  SELECT a.date_raw, a.date_min INTO r FROM fact f JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
    JOIN assertion a ON a.id=c.valgt_assertion_id
   WHERE f.subjekt_type='person' AND f.subjekt_id=v_pid AND f.faktatype='fødsel';
  IF r.date_raw IS DISTINCT FROM '1801' OR r.date_min IS NOT NULL THEN
    RAISE EXCEPTION 'GAMLE_KALD: 6 positionelle red_opret_person gav (%,%)', r.date_raw, r.date_min; END IF;
  n := n + 1;
  PERFORM set_config('app.change_set_id','',true);
  v_pid := red_opret_person(p_navn=>'Testperson Opgradering Tre',p_doed_raw=>'1871');
  n := n + 1;
  RESET ROLE;
  RAISE NOTICE 'GAMLE_KALD_OK: %', n;
END $t$;
ROLLBACK;
SQL
}
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(overloads "$dbf")" = "$NYE" ] || fail "frisk base har ikke de nye signaturer: $(overloads "$dbf")"
acl_fresh=$(acl "$dbf")
unit "$dbf" "frisk"
unit389 "$dbf" "frisk"

# 2) Prod-formet base: de gamle signaturer, én pr. navn.
build_prod "$dbp"
[ "$(overloads "$dbp")" = "$GAMLE" ] || fail "basen $base har ikke præcis de gamle signaturer: $(overloads "$dbp")"
acl_gammel=$(acl "$dbp")
[ "$acl_gammel" = "$acl_fresh" ] || fail "forhåndstjek: prods ACL ($acl_gammel) ≠ frisk ($acl_fresh)"
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på basen uden blokken"; }
grep -qF "$ROED" <<<"$out" || { echo "$out" >&2; fail "verify-enheden fejlede ikke med »$ROED« på basen uden blokken"; }
unit389 "$dbp" "basen uden blokken"

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(overloads "$dbp")" = "$NYE" ] || fail "efter blokken ikke præcis én (ny) overload pr. navn: $(overloads "$dbp")"
[ "$(acl "$dbp")" = "$acl_gammel" ] || fail "de nye signaturer har ikke de gamles ACL: $(acl "$dbp")"
unit "$dbp" "efter blokken"
unit389 "$dbp" "efter blokken"
# Enheden fanger prods kroppe lagt under de nye signaturer (fx en blok, der kun ændrede hovedet); rulles tilbage.
awk '/^CREATE OR REPLACE FUNCTION red_edit_oplysning\($/ {p=1} p{print} p && $0=="END $$;" {exit}' "$tmp/base-schema.sql" \
  | sed 's/p_bogens_ord boolean DEFAULT NULL)$/p_bogens_ord boolean DEFAULT NULL, p_date_min date DEFAULT NULL, p_date_max date DEFAULT NULL, p_date_qualifier text DEFAULT NULL)/' \
  > "$tmp/gammel-edit.sql"
grep -q 'p_date_qualifier text DEFAULT NULL)$' "$tmp/gammel-edit.sql" && grep -q 'Kendt begrænsning' "$tmp/gammel-edit.sql" \
  || fail "kunne ikke skære prods red_edit_oplysning ud af $base"
awk '/^CREATE OR REPLACE FUNCTION red_opret_person\($/ {p=1} p{print} p && $0=="END $$;" {exit}' "$tmp/base-schema.sql" \
  | sed 's/p_titel_raw text DEFAULT NULL$/p_titel_raw text DEFAULT NULL, p_foedt_date_min date DEFAULT NULL, p_foedt_date_max date DEFAULT NULL, p_foedt_date_qualifier text DEFAULT NULL, p_doed_date_min date DEFAULT NULL, p_doed_date_max date DEFAULT NULL, p_doed_date_qualifier text DEFAULT NULL/' \
  > "$tmp/gammel-opret.sql"
grep -q 'p_doed_date_qualifier text DEFAULT NULL$' "$tmp/gammel-opret.sql" && ! grep -q 'p_date_min => p_foedt_date_min' "$tmp/gammel-opret.sql" \
  || fail "kunne ikke skære prods red_opret_person ud af $base"
for g in edit:red_edit_oplysning opret:red_opret_person; do
  out=$( { echo "BEGIN;"; cat "$tmp/gammel-${g%%:*}.sql"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn med prods ${g#*:} under den nye signatur"; }
  grep -q "VERIFY_FAILED: datograenser-564: public.${g#*:}(.*) mangler grænsereglen" <<<"$out" \
    || { echo "$out" >&2; fail "verify-enheden fangede ikke prods ${g#*:} under den nye signatur"; }
done
unit "$dbp" "efter prøverne med prods kroppe (rullet tilbage)"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
out=$(gamle_kald "$dbp") || { echo "$out" >&2; fail "gamle kald fejlede efter blokken"; }
grep -q 'GAMLE_KALD_OK: 6' <<<"$out" || { echo "$out" >&2; fail "gamle kald: OK-linjen mangler"; }
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
# Blokkens SET LOCAL må ikke gælde for det, der kører efter den i samme transaktion (fx en senere blok eller db-rls).
efter=$( { cat "$tmp/deploy.sql"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; } \
  | env -u PGOPTIONS psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")
[ "$efter" = "$standard" ] || fail "blokkens lock_timeout/statement_timeout gælder efter blokken i samme transaktion ($efter ≠ $standard)"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
unit "$dbp" "efter blokken to gange"
[ "$(overloads "$dbp")" = "$NYE" ] || fail "efter blokken to gange ikke præcis én overload pr. navn: $(overloads "$dbp")"
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f tests/sql/test-redaktion-oplysning.sql 2>&1) \
  || { echo "$out" >&2; fail "test-redaktion-oplysning.sql fejlede på den opgraderede base"; }
grep -q 'NOTICE:  OK: #564 ' <<<"$out" || { echo "$out" >&2; fail "test-redaktion-oplysning.sql kørte ikke #564's tests"; }

# 4) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
  [ "$(overloads "$dbp")" = "$NYE" ] || fail "efter $f ikke præcis én overload pr. navn: $(overloads "$dbp")"
done
[ "$(acl "$dbp")" = "$acl_gammel" ] || fail "ACL ændret efter hele migrationen: $(acl "$dbp")"
unit "$dbp" "efter hele migrationen to gange"
unit389 "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"

# 5) Fuld db-verify på en ens opgraderet base.
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q 'NOTICE:  OK: datograenser-564 — ' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden datograenser-564"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo DATOGRAENSER_UPGRADE_OK
