#!/usr/bin/env bash
# Godsernes fase 1, reviewets rester (#529). Prods deploy-form: blokken `-- BEGIN godser-fase1-rester` …
# `-- END godser-fase1-rester` sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken erstatter tre
# red_*-RPC'er (samme signatur og ACL: REVOKE + GRANT til authenticated) og skaber triggerfunktionen
# private.validate_estate_kobling() (ingen klientret) med triggeren trg_estate_kobling_vagt på syv tabeller. Ingen data.
# 1) Frisk reference (bootstrap + dblink + schema.sql + db-rls.sql): hele kataloget; verify-enheden er grøn.
# 2) Prod-formet base (2. arg = prods SQL): basens skema + migrationer to gange + rls; postgres' globale standardret til
#    PUBLIC fjernet som i prod (ceremoni 1), og på deploy-basen tilmed en standardret, der giver nye funktioner EXECUTE til
#    klientrollerne (så blokkens REVOKE skal navngive dem). Godser som i prod: et sammenlagt par, et ejerforhold, et
#    faktum og en narrativ på den overlevende. Triggerne findes ikke, og verify-enheden er RØD på basen.
# 3) Deploy-transaktionen: kataloget efter = frisk; funktionsretterne = frisk og uændrede (ingen nye, ingen fjernet);
#    ingen data ændres; blokken to gange ændrer intet, og hele db-rls.sql oveni ændrer hverken politikker, ACL eller
#    funktionsretter.
# 4) Enheden og samtidighedstesten (dblink) er GRØNNE på den opgraderede base; fuld db-verify på en anden, ens
#    opgraderet base.
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN godser-fase1-rester'; TIL='-- END godser-fase1-rester'; N_FN=4; N_TRIG=7
RPC='red_sammenlaeg_estate(bigint,bigint) red_kopier_ejerforhold(bigint,bigint,text) red_hoerer_under(bigint,bigint,text,bigint,text)'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "GODSER_RESTER_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken godser-fase1-rester skal stå sidst i db-migrations.sql"
# Kun sætninger i kolonne 0 (funktionskroppene er indrykket). Tilladt: CREATE OR REPLACE FUNCTION/TRIGGER, REVOKE ALL
# på blokkens egne funktioner og GRANT EXECUTE til authenticated på de tre RPC'er — intet andet (ingen INSERT).
tilladt="$tmp/tilladt.txt"; : > "$tilladt"
echo "REVOKE ALL ON FUNCTION private.validate_estate_kobling() FROM PUBLIC,anon,authenticated,service_role;" >> "$tilladt"
for f in $RPC; do
  echo "REVOKE ALL ON FUNCTION public.$f FROM PUBLIC,anon,authenticated,service_role;" >> "$tilladt"
  echo "GRANT EXECUTE ON FUNCTION public.$f TO authenticated;" >> "$tilladt"; done
! grep -iE '^(drop|alter|grant|revoke|update |delete from|truncate|create (table|index|unique|policy|view|or replace view))' "$tmp/deploy.sql" \
  | grep -vxF -f "$tilladt" | grep -q . \
  || fail "blokken må hverken droppe, ændre eller give andre retter end REVOKE/GRANT på sine egne funktioner"
[ "$(grep -ciE '^(revoke|grant) ' "$tmp/deploy.sql")" = "$(wc -l < "$tilladt" | tr -d ' ')" ] \
  || fail "blokken skal rumme præcis de $(wc -l < "$tilladt" | tr -d ' ') REVOKE/GRANT-linjer"
! grep -iE '^insert into' "$tmp/deploy.sql" | grep -q . || fail "blokken må ikke indsætte data"
[ "$(grep -c '^CREATE OR REPLACE FUNCTION' "$tmp/deploy.sql")" = "$N_FN" ] || fail "blokken skal rumme præcis $N_FN funktioner"
[ "$(grep -c '^CREATE OR REPLACE TRIGGER' "$tmp/deploy.sql")" = "$N_TRIG" ] || fail "blokken skal rumme præcis $N_TRIG triggere"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
awk '$0=="-- BEGIN-VERIFY godser-fase1-rester" {p=1} p{print} $0=="-- END-VERIFY godser-fase1-rester" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY godser-fase1-rester" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY godser-fase1-rester" ] \
  || fail "verify-enheden godser-fase1-rester mangler i db-verify.sql"

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
# Funktionsretter for anon/authenticated/service_role på public- og private-funktioner.
facl() { a "$1" "SELECT coalesce(string_agg(l, ' ' ORDER BY l COLLATE \"C\"), '') FROM (
  SELECT p.oid::regprocedure::text||':'||r AS l FROM pg_proc p, (VALUES ('anon'),('authenticated'),('service_role')) v(r)
   WHERE p.pronamespace IN ('public'::regnamespace,'private'::regnamespace) AND has_function_privilege(r, p.oid, 'EXECUTE')) s"; }
pol() { a "$1" "SELECT l FROM (SELECT schemaname||'.'||tablename||'|'||policyname||'|'||cmd||'|'||roles::text||'|'||
  coalesce(qual,'')||'|'||coalesce(with_check,'') AS l FROM pg_policies WHERE schemaname IN ('public','private')
  UNION ALL SELECT n.nspname||'.'||c.relname||'|acl|'||coalesce(c.relacl::text,'NULL')||'|'||c.relrowsecurity::text
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','v','m','S')) s
  ORDER BY l COLLATE \"C\""; }
# Rækketal pr. tabel og indholdet af estate og relation hver for sig.
data() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "DO \$d\$ DECLARE r record; n bigint; BEGIN
  CREATE TEMP TABLE IF NOT EXISTS _g471_rt (t text, n bigint); TRUNCATE _g471_rt;
  FOR r IN SELECT c.oid::regclass AS rel FROM pg_class c WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) AND c.relkind='r' LOOP
    EXECUTE format('SELECT count(*) FROM %s', r.rel) INTO n; INSERT INTO _g471_rt VALUES (r.rel::text, n);
  END LOOP; END \$d\$;
  SELECT md5(string_agg(t||'='||n, ',' ORDER BY t COLLATE \"C\")) FROM _g471_rt;
  SELECT md5(coalesce(string_agg(id||':'||navn||':'||coalesce(slags,'NULL'), ',' ORDER BY id), '')) FROM public.estate;
  SELECT md5(coalesce(string_agg(id||':'||subjekt_type||subjekt_id||':'||objekt_type||objekt_id||':'||rolle, ',' ORDER BY id), ''))
    FROM public.relation"; }
# Enheden: tom forventning = grøn med alle tre OK-linjer; ellers rød med netop den tekst.
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ -z "$2" ] || { echo "$out" >&2; fail "godser-fase1-rester er grøn på $1 (forventede: $2)"; }
    [ "$(grep -c 'NOTICE:  OK: godser-fase1-rester — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "godser-fase1-rester: OK-linjen mangler"; }
  else
    [ -n "$2" ] || { echo "$out" >&2; fail "godser-fase1-rester fejlede efter blokken"; }
    grep -qF -- "$2" <<<"$out" || { echo "$out" >&2; fail "godser-fase1-rester fejlede af en anden grund end: $2"; }
  fi; }
# Blokkens spor: triggerfunktionen og de tre RPC'er med den nye krop (forhåndstjekket og låsene), og antal triggere.
artefakter() { a "$1" "SELECT ((SELECT count(*) FROM pg_proc WHERE oid::regprocedure::text = 'private.validate_estate_kobling()')
  + (SELECT count(*) FROM pg_proc WHERE oid::regprocedure::text = 'red_sammenlaeg_estate(bigint,bigint)' AND prosrc LIKE '%ESTATE_HOERER_UNDER_INDBYRDES%')
  + (SELECT count(*) FROM pg_proc WHERE oid::regprocedure::text = 'red_kopier_ejerforhold(bigint,bigint,text)' AND prosrc LIKE '%p_til_estate) ORDER BY e.id FOR NO KEY UPDATE%')
  + (SELECT count(*) FROM pg_proc WHERE oid::regprocedure::text = 'red_hoerer_under(bigint,bigint,text,bigint,text)' AND prosrc LIKE '%p_majorat) ORDER BY e.id FOR NO KEY UPDATE%'))
  ||','||(SELECT count(*) FROM pg_trigger WHERE tgname = 'trg_estate_kobling_vagt' AND NOT tgisinternal)"; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
# Prods globale række for postgres er {postgres=X} (ceremoni 1); lokalt kører filerne som en anden superbruger, så den
# gøres eksplicit her (i CI en no-op). Godserne som i prod efter fase 1: et sammenlagt par, et ejerforhold fra en
# afdød, et faktum og en narrativ på den overlevende.
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done
  q "$1" -c "ALTER DEFAULT PRIVILEGES FOR ROLE postgres REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC"
  q "$1" -c "INSERT INTO public.estate(id,navn,slags) VALUES (-952101,'Christianssæde med Pederstrup','gård'),(-952102,'Pederstrup','gård'),(-952103,'Pederstrup (dublet)','gård');
    INSERT INTO public.person(id,levende) VALUES (-952101,false);
    INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
      VALUES (-952101,'person',-952101,'estate',-952101,'ejer','1700-1720'),
             (-952102,'estate',-952103,'estate',-952102,'sammenlagt_i',NULL);
    INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) VALUES ('estate',-952102,'opført');
    INSERT INTO public.narrative(subjekt_type,subjekt_id,tekst) VALUES ('estate',-952102,'Gården nævnes.')"; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
facl_fresh=$(facl "$dbf")
[ "$(artefakter "$dbf")" = "$N_FN,$N_TRIG" ] || fail "schema.sql har ikke godser-fase1-rester: $(artefakter "$dbf")"
! tr ' ' '\n' <<<"$facl_fresh" | grep -E '^private\.validate_estate_kobling\(' | grep -q . \
  || fail "frisk base giver triggerfunktionen til en klientrolle"
unit "$dbf" ""

# 2) Prod-formet base; intet af blokken findes, og enheden er rød på den.
build_prod "$dbp"
# Standardrettighed: nye funktioner (alle skemaer), som postgres opretter, får EXECUTE til klientrollerne.
q "$dbp" -c "ALTER DEFAULT PRIVILEGES FOR ROLE postgres GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role"
[ "$(artefakter "$dbp")" = "0,0" ] || fail "basen $base har allerede triggerfunktionen, de nye kroppe eller triggerne: $(artefakter "$dbp")"
unit "$dbp" "VERIFY_FAILED: godser-fase1-rester — private.validate_estate_kobling() mangler"
facl_foer=$(facl "$dbp")
data_foer=$(data "$dbp")

# 3) Deploy-transaktionen, derefter det hele igen.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(artefakter "$dbp")" = "$N_FN,$N_TRIG" ] || fail "blokken gav ikke triggerfunktionen, de nye kroppe og triggerne: $(artefakter "$dbp")"
data_efter=$(data "$dbp")
[ "$data_efter" = "$data_foer" ] || fail "blokken ændrede data (rækketal, estate eller relation)"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" || true; fail "kataloget efter blokken ≠ frisk schema.sql"; }
facl_efter=$(facl "$dbp")
nye=$(comm -13 <(tr ' ' '\n' <<<"$facl_foer" | LC_ALL=C sort) <(tr ' ' '\n' <<<"$facl_efter" | LC_ALL=C sort) | paste -sd' ' -)
fjernet=$(comm -23 <(tr ' ' '\n' <<<"$facl_foer" | LC_ALL=C sort) <(tr ' ' '\n' <<<"$facl_efter" | LC_ALL=C sort) | paste -sd' ' -)
[ -z "$nye" ] && [ -z "$fjernet" ] || fail "blokken må hverken give eller fjerne funktionsretter; nye=[$nye] fjernet=[$fjernet]"
[ "$facl_efter" = "$facl_fresh" ] || { diff <(tr ' ' '\n' <<<"$facl_fresh") <(tr ' ' '\n' <<<"$facl_efter") >&2 || true
  fail "funktionsretterne efter blokken ≠ frisk base"; }
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
[ "$(data "$dbp")" = "$data_efter" ] || fail "blokken to gange ændrer data"
[ "$(facl "$dbp")" = "$facl_efter" ] || fail "blokken to gange ændrer funktionsretterne"
pol_foer=$(pol "$dbp")
[ "$(grep -c '|' <<<"$pol_foer")" -ge 100 ] || fail "politik-snapshottet er tomt"
q "$dbp" -1 -f db-rls.sql
[ "$(pol "$dbp")" = "$pol_foer" ] || fail "hele db-rls.sql oveni ændrer politikker/ACL (deploy-området er ufuldstændigt)"
[ "$(facl "$dbp")" = "$facl_efter" ] || fail "hele db-rls.sql oveni ændrer funktionsretterne"

# 4) Adfærd på den opgraderede base (enheden og samtidigheden); fuld db-verify på en anden, ens opgraderet base.
unit "$dbp" ""
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f tests/sql/test-godser-samtidighed.sql 2>&1) \
  || { echo "$out" >&2; fail "samtidighedstesten fejlede på den opgraderede base"; }
grep -qx 'OK test-godser-samtidighed' <<<"$out" || { echo "$out" >&2; fail "samtidighedstesten: OK-linjen mangler"; }
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy-transaktionen fejlede på verify-basen"; }
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) \
  || { echo "$out" | grep -E 'ERROR|FEJL' >&2; fail "fuld db-verify fejlede på verify-basen"; }
grep -q "NOTICE:  OK: full db-verify.sql completed" <<<"$out" || fail "fuld db-verify: OK-linjen mangler"
grep -q "NOTICE:  OK: godser-fase1-rester — " <<<"$out" || fail "fuld db-verify kørte ikke enheden godser-fase1-rester"
dropdb "$dbf"; dropdb "$dbp"; dropdb "$dbv"
echo GODSER_RESTER_UPGRADE_OK
