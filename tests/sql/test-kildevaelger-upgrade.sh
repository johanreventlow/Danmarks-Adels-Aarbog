#!/usr/bin/env bash
# #389 kildevælgeren. Prods deploy-form: blokken `-- BEGIN kildevaelger-389` … `-- END kildevaelger-389` sidst i
# db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken sætter lock_timeout/statement_timeout, opretter de to
# hjælpere, dropper de gamle signaturer af de fire writers og opretter de nye (tre parametre sidst), skifter de tre
# OCR-funktioners kroppe, giver red_ret_paastand vagten mod redaktionens egne påstande (review I3) og
# dropper/opretter public_person_facts med kolonnen udgavens_ord. Ingen data.
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange): de gamle signaturer, én pr. navn; deres ACL gemmes.
# 3) Deploy-transaktionen: præcis én overload pr. navn (de nye), samme ACL som de gamle, kataloget = frisk; gamle
#    navngivne og positionelle kald virker; blokken to gange ændrer intet, og dens SET LOCAL gælder ikke efter den.
#    tests/sql/test-kildevaelger.sql er grøn på den opgraderede base.
# 4) Hele den aktuelle db-migrations.sql to gange (+ db-rls.sql) oven på: stadig præcis én overload pr. navn (ældre
#    blokke genskaber de gamle 9-/7-/4-argument-former og den gamle returtype; blokken sidst rydder op), kataloget = frisk.
# 5) Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Verify-enheden kildevaelger-389 (db-verify.sql) er rød på den prod-formede base, grøn på frisk base, efter blokken
# (én og to gange) og efter hele migrationen; den fanger også prods red_ret_paastand uden vagten (rullet tilbage).
# Sætningsvagten prøves selv: en ekstra sætning i kolonne 0, indrykket, som DROP eller efter en krops slutlinje skal
# afvises. Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de
# tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN kildevaelger-389'; TIL='-- END kildevaelger-389'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "KILDEVAELGER_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken kildevaelger-389 skal stå sidst i db-migrations.sql"

# Blokkens sætninger, i rækkefølge. En funktion tæller som ét »CREATE … FUNCTION <navn>«: hovedet springes over til
# »AS $$« (et ';' i hovedet afvises), kroppen til første linje med '$$', som skal være præcis »END $$;«. Alle øvrige
# ikke-tomme linjer uden for kommentarer i kolonne 0 tæller som sætninger — også indrykkede og SELECT i kolonne 0.
saetninger() { awk '
  infn { if (index($0, "$$")) { if ($0 != "END $$;") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$$")) { if ($0 !~ / AS \$\$$|^AS \$\$$/) print "KROPSSTART: " $0; inhead = 0; infn = 1 } next }
  /^--/ || /^[[:space:]]*$/ { next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z_.]+/); print substr($0, 1, RLENGTH)
    if (index($0, "$$")) { if ($0 !~ / AS \$\$$/) print "KROPSSTART: " $0; infn = 1 } else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
W9='text,bigint,text,text,date,date,text,text,text'; T7='bigint,text,date,date,text,text,text'; E4='bigint,text,text,text'
NY=',bigint,text,boolean'; ALLE='FROM PUBLIC,anon,authenticated,service_role;'
FORVENTET_SAETNINGER="SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE FUNCTION private.source_pdf_side
REVOKE ALL ON FUNCTION private.source_pdf_side(bigint,text) $ALLE
CREATE OR REPLACE FUNCTION private.red_kildecitation
REVOKE ALL ON FUNCTION private.red_kildecitation(bigint,text,boolean,text) $ALLE
DROP FUNCTION IF EXISTS public.red_upsert_fakta($W9);
DROP FUNCTION IF EXISTS public.red_tilfoej_oplysning($T7);
DROP FUNCTION IF EXISTS public.red_opret_fakta($W9);
DROP FUNCTION IF EXISTS public.red_edit_oplysning($E4);
CREATE OR REPLACE FUNCTION red_upsert_fakta
REVOKE ALL ON FUNCTION public.red_upsert_fakta($W9$NY) $ALLE
GRANT EXECUTE ON FUNCTION public.red_upsert_fakta($W9$NY) TO authenticated;
CREATE OR REPLACE FUNCTION red_tilfoej_oplysning
REVOKE ALL ON FUNCTION public.red_tilfoej_oplysning($T7$NY) $ALLE
GRANT EXECUTE ON FUNCTION public.red_tilfoej_oplysning($T7$NY) TO authenticated;
CREATE OR REPLACE FUNCTION red_opret_fakta
REVOKE ALL ON FUNCTION public.red_opret_fakta($W9$NY) $ALLE
GRANT EXECUTE ON FUNCTION public.red_opret_fakta($W9$NY) TO authenticated;
CREATE OR REPLACE FUNCTION red_edit_oplysning
REVOKE ALL ON FUNCTION public.red_edit_oplysning($E4$NY) $ALLE
GRANT EXECUTE ON FUNCTION public.red_edit_oplysning($E4$NY) TO authenticated;
CREATE OR REPLACE FUNCTION red_person_grid_udsnit
CREATE OR REPLACE FUNCTION red_ret_ocr_felt
CREATE OR REPLACE FUNCTION red_ret_ocr_paastand
CREATE OR REPLACE FUNCTION red_ret_paastand
REVOKE ALL ON FUNCTION red_ret_paastand(bigint,jsonb,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION red_ret_paastand(bigint,jsonb,text,uuid,jsonb) TO authenticated;
DROP FUNCTION IF EXISTS public.public_person_facts(bigint[]);
CREATE FUNCTION public.public_person_facts
REVOKE ALL ON FUNCTION public.public_person_facts(bigint[]) $ALLE
GRANT EXECUTE ON FUNCTION public.public_person_facts(bigint[]) TO anon,authenticated;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;"
vagt() { local saetn; saetn=$(saetninger "$1")
  [ "$saetn" = "$FORVENTET_SAETNINGER" ] || { diff <(echo "$FORVENTET_SAETNINGER") <(echo "$saetn") || true
    echo "blokken må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
# Vagten selv: en ekstra sætning efter den første krops slutlinje skal afvises — i kolonne 0, indrykket eller som DROP —
# og det samme gælder en sætning efter slutlinjen på samme linje og et ';' i et funktionshoved.
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;'; do
  awk -v e="$ekstra" '{print} $0=="END $$;" && !s {s=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
awk '$0=="END $$;" && !s {s=1; print "END $$; SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter en krops slutlinje"
awk '/^CREATE OR REPLACE FUNCTION red_upsert_fakta\($/ && !s {s=1; print; print "); SELECT 1; CREATE FUNCTION x("; next} {print}' \
  "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke et ';' i et funktionshoved"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
# Verify-enheden kildevaelger-389 (prods prøve og efterkontrol): rød før blokken, grøn efter.
awk '$0=="-- BEGIN-VERIFY kildevaelger-389" {p=1} p{print} $0=="-- END-VERIFY kildevaelger-389" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY kildevaelger-389" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY kildevaelger-389" ] \
  || fail "verify-enheden kildevaelger-389 mangler i db-verify.sql"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: kildevaelger-389 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "kildevaelger-389: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden kildevaelger-389 er rød på $1 ($2)"; fi; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }; }
NAVNE="'red_upsert_fakta','red_tilfoej_oplysning','red_opret_fakta','red_edit_oplysning','public_person_facts'"
# Alle overloads af de fem navne i public (signatur), sorteret.
overloads() { a "$1" "SELECT string_agg(p.oid::regprocedure::text, ' ' ORDER BY p.oid::regprocedure::text)
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN ($NAVNE)"; }
GAMLE="public_person_facts(bigint[]) red_edit_oplysning($E4) red_opret_fakta($W9) red_tilfoej_oplysning($T7) red_upsert_fakta($W9)"
NYE="public_person_facts(bigint[]) red_edit_oplysning($E4$NY) red_opret_fakta($W9$NY) red_tilfoej_oplysning($T7$NY) red_upsert_fakta($W9$NY)"
# ACL pr. navn (rettighederne for PUBLIC, anon, authenticated og service_role, sorteret) og udgavens_ord's plads.
acl() { a "$1" "SELECT string_agg(p.proname||':'||coalesce((SELECT string_agg(CASE WHEN r.grantee=0 THEN 'PUBLIC'
    ELSE r.grantee::regrole::text END||'='||r.privilege_type, ',' ORDER BY 1) FROM aclexplode(coalesce(p.proacl,
    acldefault('f',p.proowner))) r WHERE r.grantee=0 OR r.grantee::regrole::text IN ('anon','authenticated','service_role')),''),
    ' ' ORDER BY p.proname)
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN ($NAVNE)"; }
udgavens_ord() { a "$1" "SELECT coalesce((SELECT proargnames[array_upper(proargnames,1)] FROM pg_proc
  WHERE oid=to_regprocedure('public.public_person_facts(bigint[])')),'MANGLER')"; }
hjaelpere() { a "$1" "SELECT (to_regprocedure('private.source_pdf_side(bigint,text)') IS NOT NULL)::text||','||
  (to_regprocedure('private.red_kildecitation(bigint,text,boolean,text)') IS NOT NULL)::text"; }
# Gamle kald som redaktør (positionelle og navngivne med de gamle parametre), i en transaktion, der rulles tilbage:
# hvert kald skriver en citation uden kilde med fritekst eller '(kilde mangler)', som før #389.
gamle_kald() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" <<'SQL' 2>&1
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000038961','kv389-upgrade@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000038961','redaktion','kv389 upgrade','kv389-upgrade@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-38961,false,false);
DO $t$
DECLARE r jsonb; v_fact bigint; v_assert bigint; c record; n int := 0;
  forventet text[] := ARRAY['note p9','note navngivet','(kilde mangler)','note p7','note p9 opret','note p4','note navngivet edit'];
  cits bigint[] := ARRAY[]::bigint[];
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038961',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r := red_upsert_fakta('person',-38961,'titel','A',NULL,NULL,NULL,NULL,'note p9');
  v_fact := (r->>'fact_id')::bigint; v_assert := (r->>'assertion_id')::bigint; cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_upsert_fakta(p_subjekt_type=>'person',p_subjekt_id=>-38961,p_faktatype=>'titel',p_vaerdi=>'B',
         p_date_raw=>NULL,p_kilde_fritekst=>'note navngivet');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_tilfoej_oplysning(v_fact,'C');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_tilfoej_oplysning(v_fact,'D',NULL,NULL,NULL,NULL,'note p7');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_opret_fakta('person',-38961,'titel','E',NULL,NULL,NULL,NULL,'note p9 opret');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_edit_oplysning(v_assert,'F',NULL,'note p4');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_edit_oplysning(p_assertion_id=>v_assert,p_vaerdi=>'G',p_kilde_fritekst=>'note navngivet edit');
  cits := cits || (r->>'citation_id')::bigint;
  RESET ROLE;
  FOR i IN 1..cardinality(forventet) LOOP
    SELECT * INTO c FROM citation WHERE id=cits[i];
    IF c.id IS NULL OR c.source_id IS NOT NULL OR c.side IS NOT NULL OR c.kvalitet IS NOT NULL
       OR c.citat_tekst IS DISTINCT FROM forventet[i] THEN
      RAISE EXCEPTION 'GAMLE_KALD: kald % gav citation (%,%,%,%), forventet (NULL,NULL,%,NULL)',
        i, c.source_id, c.side, c.citat_tekst, c.kvalitet, forventet[i];
    END IF;
    n := n + 1;
  END LOOP;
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
[ "$(udgavens_ord "$dbf")" = "udgavens_ord" ] || fail "frisk public_person_facts slutter ikke med udgavens_ord"
acl_fresh=$(acl "$dbf")
unit "$dbf" "frisk"

# 2) Prod-formet base: de gamle signaturer, én pr. navn, ingen hjælpere.
build_prod "$dbp"
[ "$(overloads "$dbp")" = "$GAMLE" ] || fail "basen $base har ikke præcis de gamle signaturer: $(overloads "$dbp")"
[ "$(udgavens_ord "$dbp")" = "citation_label" ] || fail "basen $base har ikke den gamle public_person_facts"
[ "$(hjaelpere "$dbp")" = "false,false" ] || fail "basen $base har allerede hjælperne"
acl_gammel=$(acl "$dbp")
[ "$acl_gammel" = "$acl_fresh" ] || fail "forhåndstjek: prods ACL ($acl_gammel) ≠ frisk ($acl_fresh)"
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på basen uden blokken"; }
grep -q 'VERIFY_FAILED: kildevaelger-389: ' <<<"$out" || { echo "$out" >&2; fail "verify-enheden fejlede uden sin egen fejlkode på basen uden blokken"; }

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(overloads "$dbp")" = "$NYE" ] || fail "efter blokken ikke præcis én (ny) overload pr. navn: $(overloads "$dbp")"
[ "$(udgavens_ord "$dbp")" = "udgavens_ord" ] || fail "blokken gav ikke public_person_facts med udgavens_ord"
[ "$(hjaelpere "$dbp")" = "true,true" ] || fail "blokken oprettede ikke hjælperne"
[ "$(acl "$dbp")" = "$acl_gammel" ] || fail "de nye signaturer har ikke de gamles ACL: $(acl "$dbp")"
unit "$dbp" "efter blokken"
# Enheden fanger red_ret_paastand uden vagten (prods krop fra $base), også når alt andet er på plads; rulles tilbage.
awk '/^CREATE OR REPLACE FUNCTION red_ret_paastand\($/ {p=1} p{print} p && $0=="END $$;" {exit}' "$tmp/base-schema.sql" > "$tmp/gammel-rp.sql"
[ "$(tail -1 "$tmp/gammel-rp.sql")" = 'END $$;' ] && ! grep -q 'PAASTAND_IKKE_KILDEPAASTAND' "$tmp/gammel-rp.sql" \
  || fail "kunne ikke skære prods red_ret_paastand ud af $base"
out=$( { echo "BEGIN;"; cat "$tmp/gammel-rp.sql"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn med prods red_ret_paastand"; }
grep -q 'VERIFY_FAILED: kildevaelger-389: public.red_ret_paastand' <<<"$out" || { echo "$out" >&2; fail "verify-enheden fangede ikke prods red_ret_paastand"; }
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
out=$(gamle_kald "$dbp") || { echo "$out" >&2; fail "gamle kald fejlede efter blokken"; }
grep -q 'GAMLE_KALD_OK: 7' <<<"$out" || { echo "$out" >&2; fail "gamle kald: OK-linjen mangler"; }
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
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f tests/sql/test-kildevaelger.sql 2>&1) \
  || { echo "$out" >&2; fail "test-kildevaelger.sql fejlede på den opgraderede base"; }

# 4) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
  [ "$(overloads "$dbp")" = "$NYE" ] || fail "efter $f ikke præcis én overload pr. navn: $(overloads "$dbp")"
done
[ "$(acl "$dbp")" = "$acl_gammel" ] || fail "ACL ændret efter hele migrationen: $(acl "$dbp")"
unit "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"

# 5) Fuld db-verify på en ens opgraderet base.
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q 'NOTICE:  OK: kildevaelger-389 — ' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden kildevaelger-389"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo KILDEVAELGER_UPGRADE_OK
