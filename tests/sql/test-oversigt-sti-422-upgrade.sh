#!/usr/bin/env bash
# Oversigtsreglens sti (#422, efter vej 1). Prods deploy-form: blokken `-- BEGIN oversigt-sti-422` … `-- END
# oversigt-sti-422` sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken sætter lock_timeout/
# statement_timeout, erstatter kroppen af private.overview_mention_narratives (samme signatur, STABLE SECURITY DEFINER,
# search_path=pg_catalog) og gentager REVOKE. Ingen data.
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; funktionens krop er den nye.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange): kroppen er prods gamle (md5 nedenfor), og
#    tests/sql/test-overview-mention.sql er grøn på den — også »staget mellemled«: den gamle krop har samme filter, blot
#    som WHERE, der skubbes ned på alle kanter (langsomt, samme svar).
# 3) Deploy-transaktionen: kroppen er den nye; proconfig, prosecdef, provolatile og ACL uændrede; kataloget = frisk;
#    test-overview-mention.sql grøn; blokken to gange ændrer intet; dens SET LOCAL gælder ikke efter den.
# 4) Mutation: kroppen uden stiens filter (rulles tilbage) gør test-overview-mention.sql rød med »staget mellemled«.
#    Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Sætningsvagten prøves selv: en ekstra sætning efter funktionens slutning (egen linje, indrykket eller på samme linje)
# skal afvises.
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN oversigt-sti-422'; TIL='-- END oversigt-sti-422'
FN='private.overview_mention_narratives(bigint[])'
GL_MD5=a5f071fe461983e600f0c62a3be81098   # prods krop (main 0b937376 = prod 3/12)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "OVERSIGT_STI_422_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken oversigt-sti-422 skal stå sidst i db-migrations.sql"
# Blokkens sætninger: præcis to SET LOCAL, én CREATE OR REPLACE FUNCTION, én REVOKE og to nulstillinger; intet andet.
# Funktionens hoved og krop springes over fra »CREATE OR REPLACE FUNCTION« til slutlinjen »END $$;«; et ';' i hovedet
# (før »AS $$«) afvises. Alle øvrige ikke-tomme linjer uden for kommentarer tæller som sætninger — også indrykkede.
saetninger() { awk '
  /^--/ || /^[[:space:]]*$/ { next }
  infn { if ($0 == "END $$;") infn = 0; else if (!body && $0 ~ /;/) print "SEMIKOLON I HOVEDET: " $0;
         if ($0 ~ /AS \$\$$/) body = 1; next }
  /^CREATE OR REPLACE FUNCTION / { print; infn = 1; body = 0; next }
  { print }
  END { if (infn) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
vagt() { local saetn; saetn=$(saetninger "$1")
  [ "$(grep -cE '^SET LOCAL (lock_timeout|statement_timeout) = ' <<<"$saetn")" = 2 ] || { echo "blokken skal sætte lock_timeout og statement_timeout"; return 1; }
  [ "$(grep -cE '^SET LOCAL (lock_timeout|statement_timeout) TO DEFAULT;$' <<<"$saetn")" = 2 ] || { echo "blokken skal nulstille lock_timeout og statement_timeout til sidst"; return 1; }
  [ "$(grep -c '^CREATE OR REPLACE FUNCTION private\.overview_mention_narratives(p_person_ids bigint\[\])$' <<<"$saetn")" = 1 ] \
    || { echo "blokken skal rumme præcis én CREATE OR REPLACE FUNCTION private.overview_mention_narratives"; return 1; }
  [ "$(grep -c '^REVOKE ALL ON FUNCTION private\.overview_mention_narratives(bigint\[\]) FROM PUBLIC,anon,authenticated,service_role;$' <<<"$saetn")" = 1 ] \
    || { echo "blokken skal gentage REVOKE"; return 1; }
  [ "$(wc -l <<<"$saetn" | tr -d ' ')" = 6 ] || { echo "$saetn"; echo "blokken må kun rumme SET LOCAL, funktionen og REVOKE"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP FUNCTION IF EXISTS private.x();'; do
  awk -v e="$ekstra" '{print} $0=="END $$;" && !s {s=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
sed 's/^END \$\$;$/END $$; SELECT 1;/' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter funktionens slutlinje"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
krop() { a "$1" "SELECT md5(prosrc) FROM pg_proc WHERE oid='$FN'::regprocedure"; }
egenskaber() { a "$1" "SELECT array_to_string(proconfig,',')||'|'||prosecdef::text||'|'||provolatile::text||'|'||coalesce(proacl::text,'')
  FROM pg_proc WHERE oid='$FN'::regprocedure"; }
ov_test() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/test-overview-mention.sql 2>&1; }
ov_groen() { local out; out=$(ov_test "$1") && grep -q OVERVIEW_MENTION_TEST_OK <<<"$out" \
  || { echo "$out" | tail -5 >&2; fail "test-overview-mention.sql er rød på $1"; }; }
ov_roed_staget() { local out; out=$(ov_test "$1") && { echo "$out" | tail -3 >&2; fail "test-overview-mention.sql er grøn på $1 ($2)"; }
  grep -qF "staget mellemled forventet [] fik" <<<"$out" || { echo "$out" | tail -5 >&2; fail "test-overview-mention.sql fejlede af en anden grund på $1 ($2)"; }; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
ny_md5=$(krop "$dbf")
[ "$ny_md5" != "$GL_MD5" ] || fail "schema.sql har stadig prods gamle krop"

# 2) Prod-formet base: gammel krop; samme svar som den nye (testen grøn).
build_prod "$dbp"
[ "$(krop "$dbp")" = "$GL_MD5" ] || fail "basen $base har ikke prods krop ($GL_MD5): $(krop "$dbp")"
egensk_foer=$(egenskaber "$dbp")
[ "$egensk_foer" = "$(egenskaber "$dbf")" ] || fail "forhåndstjek: funktionens egenskaber afviger mellem base og frisk ($egensk_foer)"
ov_groen "$dbp"

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(krop "$dbp")" = "$ny_md5" ] || fail "blokken gav ikke schema.sql's krop"
[ "$(egenskaber "$dbp")" = "$egensk_foer" ] || fail "blokken ændrede proconfig/prosecdef/provolatile/ACL: $(egenskaber "$dbp")"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" || true; fail "kataloget efter blokken ≠ frisk schema.sql"; }
ov_groen "$dbp"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
efter=$( { cat "$tmp/deploy.sql"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; } \
  | env -u PGOPTIONS psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")
[ "$efter" = "$standard" ] || fail "blokkens lock_timeout/statement_timeout gælder efter blokken i samme transaktion ($efter ≠ $standard)"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"

# 4) Mutation: uden stiens filter skal testen fange det. Kroppen bygges af blokken med filteret fjernet.
sed -e 's/,public\.person_offentlig(u\.b) FROM reach JOIN u ON u\.a=reach\.pid WHERE reach\.ok/,true FROM reach JOIN u ON u.a=reach.pid WHERE reach.ok/' \
  "$tmp/deploy.sql" > "$tmp/mutant.sql"
! cmp -s "$tmp/deploy.sql" "$tmp/mutant.sql" || fail "mutationen ramte ikke stiens filter i blokken"
q "$dbp" -1 -f "$tmp/mutant.sql"
ov_roed_staget "$dbp" "mutant uden stiens filter"
q "$dbp" -1 -f "$tmp/deploy.sql"
ov_groen "$dbp"
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify blev ikke færdig"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo OVERSIGT_STI_422_UPGRADE_OK
