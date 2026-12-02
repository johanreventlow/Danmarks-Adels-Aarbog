#!/usr/bin/env bash
# #424 (rest fra #389): blokken `-- BEGIN sidekort-424` … `-- END sidekort-424` sidst i db-migrations.sql skifter
# kroppen af private.source_pdf_side, så et trykt interval også tjekkes på afsnittene imellem enderne. Prods
# deploy-form: blokken alene i ÉN psql-transaktion (-1). Ingen data.
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; verify-enheden sidekort-424 grøn.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange): verify-enheden rød med sin egen fejlkode.
# 3) Deploy-transaktionen: kataloget = frisk, verify grøn, test-kildevaelger.sql grøn; blokken to gange ændrer intet,
#    og dens SET LOCAL gælder ikke efter den.
# 4) Fortrydelsen (docs/runbooks/2026-12-02-sidekort-424-fortryd.sql) i ÉN transaktion: kataloget = prods før blokken,
#    verify rød; blokken igen: kataloget = frisk.
# 5) Hele den aktuelle db-migrations.sql to gange (+ db-rls.sql) oven på: kataloget = frisk, verify grøn.
# 6) Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Sætningsvagten afviser en ekstra sætning i blokken. Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv
# oprettede (<db>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN sidekort-424'; TIL='-- END sidekort-424'
FORTRYD=docs/runbooks/2026-12-02-sidekort-424-fortryd.sql
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "SIDEKORT_424_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken sidekort-424 skal stå sidst i db-migrations.sql"
[ -f "$FORTRYD" ] || fail "fortrydelsen $FORTRYD mangler"

# Blokkens (og fortrydelsens) sætninger, i rækkefølge; en funktion tæller som ét »CREATE … FUNCTION <navn>« (hovedet
# til »AS $$«, kroppen til første linje med '$$', som skal være præcis »END $$;«).
saetninger() { awk '
  infn { if (index($0, "$$")) { if ($0 != "END $$;") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$$")) { if ($0 !~ / AS \$\$$|^AS \$\$$/) print "KROPSSTART: " $0; inhead = 0; infn = 1 } next }
  /^--/ || /^[[:space:]]*$/ { next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z_.]+/); print substr($0, 1, RLENGTH)
    if (index($0, "$$")) { if ($0 !~ / AS \$\$$/) print "KROPSSTART: " $0; infn = 1 } else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
FORVENTET_SAETNINGER="SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE FUNCTION private.source_pdf_side
REVOKE ALL ON FUNCTION private.source_pdf_side(bigint,text) FROM PUBLIC,anon,authenticated,service_role;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;"
vagt() { local saetn; saetn=$(saetninger "$1")
  [ "$saetn" = "$FORVENTET_SAETNINGER" ] || { diff <(echo "$FORVENTET_SAETNINGER") <(echo "$saetn") || true
    echo "må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
msg=$(vagt "$FORTRYD") || { echo "$msg" >&2; fail "sætningsvagten afviste fortrydelsen"; }
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;'; do
  awk -v e="$ekstra" '{print} $0=="END $$;" && !s {s=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
awk '$0=="END $$;" && !s {s=1; print "END $$; SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter krops slutlinje"
# Blokkens krop er schema.sql's, og fortrydelsens er prods ($base).
krop() { awk '/^CREATE OR REPLACE FUNCTION private.source_pdf_side\(/ {p=1} p{print} p && $0=="END $$;" {exit}' "$1"; }
[ "$(krop "$tmp/deploy.sql")" = "$(krop schema.sql)" ] || fail "blokkens source_pdf_side ≠ schema.sql's"
[ "$(krop "$FORTRYD")" = "$(krop "$tmp/base-schema.sql")" ] || fail "fortrydelsens source_pdf_side ≠ prods ($base)"
[ "$(krop "$FORTRYD")" != "$(krop schema.sql)" ] || fail "fortrydelsen er lig blokken"
koer() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$2" 2>&1; }

awk '$0=="-- BEGIN-VERIFY sidekort-424" {p=1} p{print} $0=="-- END-VERIFY sidekort-424" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY sidekort-424" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY sidekort-424" ] \
  || fail "verify-enheden sidekort-424 mangler i db-verify.sql"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: sidekort-424 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "sidekort-424: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden sidekort-424 er rød på $1 ($2)"; fi; }
unit_roed() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på $1 ($2)"; }
  grep -q 'VERIFY_FAILED: sidekort-424: ' <<<"$out" || { echo "$out" >&2; fail "verify-enheden fejlede uden sin egen fejlkode på $1 ($2)"; }; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
# Kataloget efter de tidligere blokkes fortrydelseskæde (#564, så #389; prods rækkefølge omvendt), i en transaktion der
# rulles tilbage (basen er uændret bagefter). #389's vagt kræver, at #564 er fortrudt først.
FORTRYD_KAEDE=(docs/runbooks/2026-12-02-datograenser-564-fortryd.sql docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql)
kat_efter_fortrydelseskaede() { { echo "BEGIN;"; cat "${FORTRYD_KAEDE[@]}"; cat tests/sql/inspect-catalog-parity.sql; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f - > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$1" "$2" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$1" "$2" || true; fail "$3"; }; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
unit "$dbf" "frisk"

# 2) Prod-formet base.
build_prod "$dbp"
kat "$dbp" "$tmp/kat-prod.txt"
unit_roed "$dbp" "basen $base uden blokken"
kat_efter_fortrydelseskaede "$dbp" "$tmp/kat-kaede-fortrudt-uden.txt"
kat "$dbp" "$tmp/kat-prod-igen.txt"
cmp -s "$tmp/kat-prod.txt" "$tmp/kat-prod-igen.txt" || fail "prøven af fortrydelseskæden blev ikke rullet tilbage"
# Prods eneste sidekort (DAA 1939) giver samme omregning før og efter: målt på basen og efter blokken nedenfor.
OMREGNING="SELECT string_agg(coalesce(private.source_pdf_side(-42401, t),'NULL'), ' ' ORDER BY t)
  FROM unnest(ARRAY['1','55','55-58','50-70','56-60','1-92','64-65','92']) t"
FORM="BEGIN; INSERT INTO public.source(id,slags,titel,udgave,aar,sidekort) VALUES (-42401,'DAA-udgave','T424','DAA T424',1939,
  '[{\"pdf_fra\":490,\"pdf_til\":545,\"trykt_fra\":1},{\"pdf_fra\":547,\"pdf_til\":548,\"trykt_fra\":57},{\"pdf_fra\":550,\"pdf_til\":555,\"trykt_fra\":59},{\"pdf_fra\":571,\"pdf_til\":598,\"trykt_fra\":65}]');"
omregn() { { echo "$FORM"; echo "$OMREGNING;"; echo "ROLLBACK;"; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" -f - | tail -1; }
foer=$(omregn "$dbp")

# 3) Deploy-transaktionen, derefter én gang til.
out=$(koer "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
efter=$(omregn "$dbp")
[ "$foer" = "$efter" ] || fail "prods sidekort omregnes anderledes efter blokken ($foer → $efter)"
# Fortrydelseskæden (#564, så #389) virker også med sidekort-424 i basen (#389's fil dropper source_pdf_side uanset
# krop) og giver præcis samme katalog som uden blokken; sidekort-424 skal altså ikke fortrydes først.
kat_efter_fortrydelseskaede "$dbp" "$tmp/kat-kaede-fortrudt-med.txt"
paritet "$tmp/kat-kaede-fortrudt-uden.txt" "$tmp/kat-kaede-fortrudt-med.txt" \
  "fortrydelseskæden #564 → #389 giver et andet katalog, når sidekort-424 er i basen"
kat "$dbp" "$tmp/kat-efter-igen.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter-igen.txt" || fail "prøven af fortrydelseskæden blev ikke rullet tilbage"
out=$(koer "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
lekker=$( { cat "$tmp/deploy.sql"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; } \
  | env -u PGOPTIONS psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")
[ "$lekker" = "$standard" ] || fail "blokkens lock_timeout/statement_timeout gælder efter blokken ($lekker ≠ $standard)"
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f tests/sql/test-kildevaelger.sql 2>&1) \
  || { echo "$out" >&2; fail "test-kildevaelger.sql fejlede på den opgraderede base"; }

# 4) Fortrydelse, så blokken igen.
out=$(koer "$dbp" "$FORTRYD") || { echo "$out" >&2; fail "fortrydelsen fejlede"; }
kat "$dbp" "$tmp/kat-fortrudt.txt"
paritet "$tmp/kat-prod.txt" "$tmp/kat-fortrudt.txt" "kataloget efter fortrydelsen ≠ prods før blokken"
unit_roed "$dbp" "efter fortrydelsen"
out=$(koer "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "blokken efter fortrydelsen fejlede"; }
kat "$dbp" "$tmp/kat-igen.txt"
paritet "$tmp/kat-fresh.txt" "$tmp/kat-igen.txt" "kataloget efter blok → fortryd → blok ≠ frisk schema.sql"

# 5) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
done
unit "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-fresh.txt" "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"

# 6) Fuld db-verify på en ens opgraderet base.
build_prod "$dbv"
out=$(koer "$dbv" "$tmp/deploy.sql") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q 'NOTICE:  OK: sidekort-424 — ' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden sidekort-424"
grep -q 'NOTICE:  OK: kildevaelger-389 — ' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden kildevaelger-389"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo "SIDEKORT_424_UPGRADE_OK (prods sidekort: $efter)"
