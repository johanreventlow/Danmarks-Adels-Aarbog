#!/usr/bin/env bash
# 7b L0 (import-enhed og skriveliste). Prods deploy-form: blokken `-- BEGIN creation-import-l0` …
# `-- END creation-import-l0` sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken sætter
# lock_timeout/statement_timeout, opretter de tre tabeller (private.creation_import, …_batch, …_write), hjælperne og de
# tre red_* (red_create_import, red_begin_import_batch, red_finalize_import_batch), fangsttriggeren og
# TRUNCATE-afvisningen (trg_creation_import_truncate) på hver katalogtabel, den udskudte finalize-vagt på koblingen (Ruling 17) og private.person_purge_undtagelser() (endelig definition; ellers
# afviger prods katalog fra schema.sql) og nulstiller de to SET LOCAL sidst. Ingen eksisterende signatur ændres; ingen data.
# Brug: bash tests/sql/test-creation-import-upgrade.sh <db-præfiks> <prods-commit>   (fx l0t_up 5219475e)
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; verify-enheden er grøn.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange): ingen af de nye objekter; verify-enheden er RØD
#    (med sin egen fejlkode).
# 3) Deploy-transaktionen (blokken alene): verify-enheden grøn, kataloget = frisk, blokkens SET LOCAL gælder ikke
#    efter den, SQL-testgrupperne enhed/katalog/fangst/finalize er grønne; blokken to gange ændrer intet.
# 4) Hele den aktuelle db-migrations.sql to gange + db-rls.sql oven på: verify-enheden grøn, kataloget = frisk.
# 5) Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Sætningsvagten prøves selv: en ekstra sætning (kolonne 0, indrykket, DROP, efter en krops slutlinje, ';' i et
# funktionshoved) skal afvises. Kun lokalt/CI.
# Databaser: scriptet opretter og dropper KUN <præfiks>_f, <præfiks>_p og <præfiks>_v. Ved succes droppes de tre; ved
# fejl står de tilbage til fejlfinding.
set -euo pipefail
name=${1:?database-praefiks}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN creation-import-l0'; TIL='-- END creation-import-l0'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "CREATION_IMPORT_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken creation-import-l0 skal stå sidst i db-migrations.sql"

# Blokkens sætninger, i rækkefølge. En funktion tæller som ét »CREATE … FUNCTION <navn>«: hovedet springes over til
# »AS $$« (et ';' i hovedet afvises), kroppen til første linje med '$$', som skal være præcis »END $$;« eller »$$;«.
# DO-blokken springes over til sin slutlinje. En øvrig sætning står i kolonne 0 og tæller med sine første syv ord; dens
# fortsættelseslinjer må være indrykkede eller starte med ')', og et ';' må kun stå sidst i sætningens sidste linje.
# Alt andet uden for kommentarer (indrykket uden for en sætning, SELECT, DROP …) kommer med i listen og afvises.
saetninger() { awk '
  infn { if (index($0, "$$")) { if ($0 != "END $$;" && $0 != "$$;") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$$")) { if ($0 !~ / AS \$\$$|^AS \$\$$/) print "KROPSSTART: " $0; inhead = 0; infn = 1 } next }
  indo { if (index($0, "$creation_import_trigger$")) { if ($0 != "END $creation_import_trigger$;") print "DO-SLUT: " $0; indo = 0 } next }
  /^[[:space:]]*--/ || /^[[:space:]]*$/ { next }
  instmt { if ($0 ~ /;/) { if ($0 !~ /;$/ || gsub(/;/, ";") > 1) print "SEMIKOLON MIDT I SAETNING: " $0; instmt = 0 } next }
  /^[[:space:]]/ { print "INDRYKKET UDEN FOR SAETNING: " $0; next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z_.]+/); print substr($0, 1, RLENGTH)
    if (index($0, "$$")) { if ($0 !~ / AS \$\$$/) print "KROPSSTART: " $0; infn = 1 } else inhead = 1; next }
  /^DO \$creation_import_trigger\$$/ { print "DO $creation_import_trigger$"; indo = 1; next }
  { n = split($0, w, " "); s = w[1]; for (i = 2; i <= 7 && i <= n; i++) s = s " " w[i]
    if ($0 ~ /;$/) { if (gsub(/;/, ";") > 1) print "SEMIKOLON MIDT I SAETNING: " $0; print s }
    else { if ($0 ~ /;/) print "SEMIKOLON MIDT I SAETNING: " $0; print s; instmt = 1 } }
  END { if (infn || inhead || indo || instmt) print "SAETNING UDEN SLUT" }' "$1"; }
ALLE='FROM PUBLIC,anon,authenticated,service_role;'
FORVENTET_SAETNINGER="SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE FUNCTION private.creation_import_profiler_norm
CREATE TABLE IF NOT EXISTS private.creation_import (
CREATE TABLE IF NOT EXISTS private.creation_import_batch (
CREATE INDEX IF NOT EXISTS creation_import_batch_import_id_idx ON
ALTER TABLE private.creation_import ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.creation_import_batch ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.creation_import,private.creation_import_batch $ALLE
REVOKE ALL ON FUNCTION private.creation_import_profiler_norm(jsonb) $ALLE
CREATE OR REPLACE FUNCTION public.red_create_import
REVOKE ALL ON FUNCTION public.red_create_import(text,bigint,jsonb) $ALLE
GRANT EXECUTE ON FUNCTION public.red_create_import(text,bigint,jsonb) TO authenticated;
CREATE OR REPLACE FUNCTION private.creation_import_tabelklasse
CREATE OR REPLACE FUNCTION private.creation_import_projektion
CREATE OR REPLACE FUNCTION private.creation_import_polymorf
CREATE OR REPLACE FUNCTION private.creation_import_katalog_vagt
REVOKE ALL ON FUNCTION private.creation_import_tabelklasse(), private.creation_import_projektion(),
CREATE TABLE IF NOT EXISTS private.creation_import_write (
CREATE UNIQUE INDEX IF NOT EXISTS creation_import_write_batch_seq_key
CREATE INDEX IF NOT EXISTS creation_import_write_import_tabel_pk_idx ON
ALTER TABLE private.creation_import_write ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.creation_import_write $ALLE
CREATE OR REPLACE FUNCTION private.creation_import_pk
CREATE OR REPLACE FUNCTION private.creation_import_log
CREATE OR REPLACE FUNCTION private.creation_import_capture
CREATE OR REPLACE FUNCTION private.creation_import_after_sha
REVOKE ALL ON FUNCTION private.creation_import_pk(text,jsonb),
CREATE OR REPLACE FUNCTION public.red_begin_import_batch
REVOKE ALL ON FUNCTION public.red_begin_import_batch(uuid,uuid,text,text) $ALLE
GRANT EXECUTE ON FUNCTION public.red_begin_import_batch(uuid,uuid,text,text) TO authenticated;
CREATE OR REPLACE FUNCTION private.creation_import_afledt_tabel
CREATE OR REPLACE FUNCTION private.creation_import_kontroller
CREATE OR REPLACE FUNCTION public.red_finalize_import_batch
CREATE OR REPLACE FUNCTION private.creation_import_batch_finaliseret
REVOKE ALL ON FUNCTION private.creation_import_afledt_tabel(text), private.creation_import_kontroller(uuid),
REVOKE ALL ON FUNCTION public.red_finalize_import_batch(uuid) $ALLE
GRANT EXECUTE ON FUNCTION public.red_finalize_import_batch(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION private.creation_import_truncate_afvis
REVOKE ALL ON FUNCTION private.creation_import_truncate_afvis() $ALLE
DO \$creation_import_trigger\$
CREATE OR REPLACE FUNCTION private.person_purge_undtagelser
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
awk '/^CREATE OR REPLACE FUNCTION private.creation_import_profiler_norm\(/ && !s {s=1; print; print "); SELECT 1; CREATE FUNCTION x("; next} {print}' \
  "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke et ';' i et funktionshoved"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
# Verify-enheden creation-import-l0 (prods prøve og efterkontrol): rød før blokken, grøn efter.
awk '$0=="-- BEGIN-VERIFY creation-import-l0" {p=1} p{print} $0=="-- END-VERIFY creation-import-l0" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY creation-import-l0" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY creation-import-l0" ] \
  || fail "verify-enheden creation-import-l0 mangler i db-verify.sql"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: creation-import-l0 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "creation-import-l0: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden creation-import-l0 er rød på $1 ($2)"; fi; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }; }
# Antal af de nye objekter: tre tabeller, de tre red_* og de private creation_import_*-funktioner.
nye() { a "$1" "SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace='private'::regnamespace AND c.relkind='r'
    AND c.relname LIKE 'creation\_import%')||','||
  (SELECT count(*) FROM pg_proc p WHERE p.pronamespace='public'::regnamespace
    AND p.proname IN ('red_create_import','red_begin_import_batch','red_finalize_import_batch'))||','||
  (SELECT count(*) FROM pg_proc p WHERE p.pronamespace='private'::regnamespace AND p.proname LIKE 'creation\_import%')"; }
# SQL-testgrupperne på en opgraderet base. De rulles selv tilbage; finalize slutter med to rigtige transaktioner, som den
# udskudte vagt skal afvise ved COMMIT (afviser den ikke, er gruppen rød, og dens fixtur står i basen).
grupper() { local g out
  for g in enhed katalog fangst finalize; do
    out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v gruppe="$g" -d "$1" -f tests/sql/test-creation-import.sql 2>&1) \
      || { echo "$out" | tail -15 >&2; fail "test-creation-import.sql gruppe $g fejlede på $1 ($2)"; }
  done; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(nye "$dbf")" != "0,0,0" ] || fail "frisk base har ingen af de nye objekter"
nye_fresh=$(nye "$dbf")
unit "$dbf" "frisk"

# 2) Prod-formet base: ingen af de nye objekter, og verify-enheden er rød med sin egen fejlkode.
build_prod "$dbp"
[ "$(nye "$dbp")" = "0,0,0" ] || fail "basen $base har allerede nye objekter: $(nye "$dbp")"
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på basen uden blokken"; }
grep -q 'VERIFY_FAILED: creation-import-l0: ' <<<"$out" || { echo "$out" >&2; fail "verify-enheden fejlede uden sin egen fejlkode på basen uden blokken"; }

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(nye "$dbp")" = "$nye_fresh" ] || fail "efter blokken: nye objekter $(nye "$dbp") ≠ frisk $nye_fresh"
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
grupper "$dbp" "efter blokken"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
# Blokkens SET LOCAL må ikke gælde for det, der kører efter den i samme transaktion (fx en senere blok eller db-rls).
efter=$( { cat "$tmp/deploy.sql"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; } \
  | env -u PGOPTIONS psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")
[ "$efter" = "$standard" ] || fail "blokkens lock_timeout/statement_timeout gælder efter blokken i samme transaktion ($efter ≠ $standard)"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
unit "$dbp" "efter blokken to gange"
[ "$(nye "$dbp")" = "$nye_fresh" ] || fail "efter blokken to gange: nye objekter $(nye "$dbp") ≠ frisk $nye_fresh"

# 4) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
  [ "$(nye "$dbp")" = "$nye_fresh" ] || fail "efter $f: nye objekter $(nye "$dbp") ≠ frisk $nye_fresh"
done
unit "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"

# 5) Fuld db-verify på en ens opgraderet base.
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q 'NOTICE:  OK: creation-import-l0 — ' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden creation-import-l0"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo CREATION_IMPORT_UPGRADE_OK
