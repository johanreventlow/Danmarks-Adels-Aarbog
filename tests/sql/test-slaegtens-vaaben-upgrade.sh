#!/usr/bin/env bash
# Slægtens og linjernes våben (plan docs/superpowers/plans/2026-12-07-slaegtens-vaaben.md, PR #660). Prods deploy-form:
# blokken `-- BEGIN slaegtens-vaaben` … `-- END slaegtens-vaaben` sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1).
# 1) Frisk reference (bootstrap + dblink + schema.sql + db-rls.sql): hele kataloget og funktionsretterne.
# 2) Prod-formet base (2. arg = prods SQL) med prods våbendata: coat_of_arms 1 og 2 indsat med faste id'er (sekvensen
#    ubrugt) og slægten med slug reventlow. Tænder: constraints og writere mangler på basen.
# 3) Deploy-transaktionen: præcis én ny våbenpost og én slægtskobling (uden setval ville nextval støde på id 1),
#    rækketal i alle andre tabeller uændrede, kataloget og funktionsretterne = frisk; det hele en gang til ændrer intet,
#    og hele db-rls.sql oveni ændrer hverken politikker, ACL eller funktionsretter.
# 4) Fuld db-verify på en anden, ens opgraderet base (OK: slaegtens-vaaben).
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "SLAEGTENS_VAABEN_UPGRADE_FAIL: $1" >&2; exit 1; }
FRA='-- BEGIN slaegtens-vaaben'; TIL='-- END slaegtens-vaaben'

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "blokken slaegtens-vaaben mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken slaegtens-vaaben skal stå sidst i db-migrations.sql"
[ "$(tail -1 "$tmp/base-db-migrations.sql")" != "$TIL" ] || fail "basen $base har allerede blokken slaegtens-vaaben"

deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
facl() { a "$1" "SELECT coalesce(string_agg(l, ' ' ORDER BY l COLLATE \"C\"), '') FROM (
  SELECT p.oid::regprocedure::text||':'||r AS l FROM pg_proc p, (VALUES ('anon'),('authenticated'),('service_role')) v(r)
   WHERE p.pronamespace IN ('public'::regnamespace,'private'::regnamespace) AND has_function_privilege(r, p.oid, 'EXECUTE')) s"; }
pol() { a "$1" "SELECT l FROM (SELECT schemaname||'.'||tablename||'|'||policyname||'|'||cmd||'|'||roles::text||'|'||
  coalesce(qual,'')||'|'||coalesce(with_check,'') AS l FROM pg_policies WHERE schemaname IN ('public','private')
  UNION ALL SELECT n.nspname||'.'||c.relname||'|acl|'||coalesce(c.relacl::text,'NULL')||'|'||c.relrowsecurity::text
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','v','m','S')) s
  ORDER BY l COLLATE \"C\""; }
# Rækketal pr. tabel undtagen coat_of_arms og relation (de tælles for sig).
data() { a "$1" "DO \$d\$ DECLARE r record; n bigint; BEGIN
  CREATE TEMP TABLE IF NOT EXISTS _sv_rt (t text, n bigint); TRUNCATE _sv_rt;
  FOR r IN SELECT c.oid::regclass AS rel FROM pg_class c WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace)
             AND c.relkind='r' AND c.oid NOT IN ('public.coat_of_arms'::regclass,'public.relation'::regclass) LOOP
    EXECUTE format('SELECT count(*) FROM %s', r.rel) INTO n; INSERT INTO _sv_rt VALUES (r.rel::text, n);
  END LOOP; END \$d\$; SELECT md5(string_agg(t||'='||n, ',' ORDER BY t)) FROM _sv_rt"; }
vaaben_n() { a "$1" "SELECT count(*) FROM coat_of_arms"; }
relation_n() { a "$1" "SELECT count(*) FROM relation"; }
koblinger() { a "$1" "SELECT count(*)||':'||coalesce(min(r.objekt_id)::text,'-') FROM relation r JOIN slaegt s ON s.id=r.subjekt_id
  WHERE r.subjekt_type='slaegt' AND s.slug='reventlow' AND r.rolle='vaaben' AND r.objekt_type='coat_of_arms'"; }
har() { a "$1" "SELECT to_regprocedure('public.red_saet_vaaben(text,bigint,bigint)') IS NOT NULL
  AND to_regprocedure('public.red_saet_vaabenmaerke(bigint,bigint)') IS NOT NULL
  AND (SELECT count(*) FROM pg_constraint WHERE conrelid='public.relation'::regclass
         AND conname IN ('relation_hoejst_et_vaaben_pr_ejer','relation_hoejst_et_vaabenmaerke')) = 2"; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
# Prods våbendata 7/12: to våben med faste id'er (sekvensen aldrig brugt) og slægten. Opdigtede noter.
prod_data() { q "$1" -c "INSERT INTO coat_of_arms(id,blasonering,note) VALUES (1,NULL,'testvåben A'),(2,NULL,'testvåben B') ON CONFLICT (id) DO NOTHING;
  INSERT INTO slaegt(navn,sorteringsnavn,slug) VALUES ('Testslægt','Testslægt','reventlow') ON CONFLICT (slug) DO NOTHING"; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
facl_fresh=$(facl "$dbf")
[ "$(har "$dbf")" = "t" ] || fail "schema.sql mangler writerne eller constraints"
# 2) Prod-formet base. Prods globale række for postgres er {postgres=X} (db-rls.sql kørt som postgres); lokalt kører
# filen som en anden superbruger, så den gøres eksplicit her (i CI en no-op).
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done
  q "$1" -c "ALTER DEFAULT PRIVILEGES FOR ROLE postgres REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC"
  prod_data "$1"; }
build_prod "$dbp"
[ "$(har "$dbp")" = "f" ] || fail "basen $base har allerede writerne eller constraints"
[ "$(koblinger "$dbp")" = "0:-" ] || fail "basen har allerede en slægtskobling"
data_foer=$(data "$dbp"); vaaben_foer=$(vaaben_n "$dbp"); relation_foer=$(relation_n "$dbp")
# 3) Deploy-transaktionen, derefter det hele igen.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(har "$dbp")" = "t" ] || fail "blokken gav ikke writerne og constraints"
[ "$(vaaben_n "$dbp")" = "$((vaaben_foer + 1))" ] || fail "våben ændret med andet end +1: $vaaben_foer → $(vaaben_n "$dbp")"
[ "$(relation_n "$dbp")" = "$((relation_foer + 1))" ] || fail "relationer ændret med andet end +1"
[ "$(koblinger "$dbp")" = "1:3" ] || fail "slægten skal have præcis én kobling til det nye våben 3, fik $(koblinger "$dbp")"
[ "$(data "$dbp")" = "$data_foer" ] || fail "rækketal uden for coat_of_arms og relation ændret af blokken"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" || true; fail "kataloget efter blokken ≠ frisk schema.sql"; }
facl_efter=$(facl "$dbp")
[ "$facl_efter" = "$facl_fresh" ] || { diff <(tr ' ' '\n' <<<"$facl_fresh") <(tr ' ' '\n' <<<"$facl_efter") >&2 || true
  fail "funktionsretterne efter blokken ≠ frisk base"; }
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
[ "$(vaaben_n "$dbp")" = "$((vaaben_foer + 1))" ] && [ "$(koblinger "$dbp")" = "1:3" ] \
  || fail "blokken to gange opretter mere end én våbenpost eller kobling"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
pol_foer=$(pol "$dbp")
[ "$(grep -c '|' <<<"$pol_foer")" -ge 100 ] || fail "politik-snapshottet er tomt"
q "$dbp" -1 -f db-rls.sql
[ "$(pol "$dbp")" = "$pol_foer" ] || fail "hele db-rls.sql oveni ændrer politikker/ACL"
[ "$(facl "$dbp")" = "$facl_efter" ] || fail "hele db-rls.sql oveni ændrer funktionsretterne"
# 4) Fuld db-verify på en anden, ens opgraderet base.
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy-transaktionen fejlede på verify-basen"; }
q "$dbv" -f tests/sql/run-db-verify-disposable.sql
dropdb "$dbf"; dropdb "$dbp"; dropdb "$dbv"
echo SLAEGTENS_VAABEN_UPGRADE_OK
