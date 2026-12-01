#!/usr/bin/env bash
# 1939's datoer får læste grænser (#409). Prods deploy-form: blokken `-- BEGIN dato-409` … `-- END dato-409` sidst i
# db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken sætter lock_timeout/statement_timeout, kræver 6c-2b's
# journal, udvider paastand_korrektion_grund_check med 'datolaesning-v1', opretter red_ret_datolaesning og dens ACL.
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; funktionen og CHECK'en findes.
# 2) Prod-formet base (2. arg = prods SQL) med et opdigtet 1939-lignende faktum: funktionen mangler, CHECK'en tillader
#    ikke datolaesning-v1. Sætningsvagten (blokken rummer kun SET LOCAL, DO-vagten, CHECK-udvidelsen, funktionen og
#    REVOKE/GRANT) prøves selv med ekstra sætninger.
# 3) Deploy-transaktionen: kataloget efter = frisk; påstande, konklusioner og journal uændrede; verify-enheden grøn;
#    blokken to gange ændrer intet; blokkens timeouts gælder ikke efter den.
# 4) Mutation: en datolaesning-v1-række med foer.date_raw ≠ efter.date_raw (rulles tilbage) gør enheden rød, mens en
#    sammenhængende række holder den grøn. Fuld db-verify på en anden, ens opgraderet base.
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN dato-409'; TIL='-- END dato-409'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "DATO409_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken dato-409 skal stå sidst i db-migrations.sql"
# Blokkens sætninger. Kommentarer og tomme linjer springes over; DO-vagtens og funktionens kroppe erstattes af et
# mærke (de er afgrænset af deres egne dollar-tags), alt andet — også indrykkede linjer — skal være på listen.
saetninger() { awk '
  /^--/ || /^[[:space:]]*$/ { next }
  indo { if ($0 == "END $dato409_kraever$;") indo = 0; next }
  infn { if ($0 == "END $$;") infn = 0; next }
  $0 == "DO $dato409_kraever$ BEGIN" { print "<DO-vagt>"; indo = 1; next }
  $0 == "CREATE OR REPLACE FUNCTION public.red_ret_datolaesning(" { print "<funktion red_ret_datolaesning>"; infn = 1; next }
  { print }
  END { if (indo || infn) print "KROP UDEN SLUTLINJE" }' "$1"; }
FORVENTET_SAETN="SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
<DO-vagt>
ALTER TABLE public.paastand_korrektion DROP CONSTRAINT IF EXISTS paastand_korrektion_grund_check;
ALTER TABLE public.paastand_korrektion ADD CONSTRAINT paastand_korrektion_grund_check
  CHECK (grund IN ('bogen_har_ret','linjeskift-v1','ocr','datolaesning-v1'));
<funktion red_ret_datolaesning>
REVOKE ALL ON FUNCTION public.red_ret_datolaesning(bigint,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_ret_datolaesning(bigint,jsonb,jsonb) TO authenticated;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;"
vagt() { local s; s=$(saetninger "$1")
  [ "$s" = "$FORVENTET_SAETN" ] || { diff <(echo "$FORVENTET_SAETN") <(echo "$s") || true; echo "blokken må kun rumme SET LOCAL, DO-vagten, CHECK-udvidelsen, funktionen og REVOKE/GRANT"; return 1; }
  [ "$(grep -o '\$\$' "$1" | wc -l | tr -d ' ')" = 2 ] || { echo "blokken skal rumme præcis ét \$\$-par (funktionens krop)"; return 1; }
  [ "$(grep -o '\$dato409_kraever\$' "$1" | wc -l | tr -d ' ')" = 2 ] || { echo "DO-vagtens dollar-tag skal stå præcis to gange"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
# Vagten selv: en ekstra sætning (kolonne 0, indrykket, DROP, eller på samme linje som en slutlinje) skal afvises.
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE public.person;'; do
  awk -v e="$ekstra" '{print} /^GRANT EXECUTE ON FUNCTION public.red_ret_datolaesning/ && !s {s=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
sed 's/^END \$\$;$/END $$; SELECT 1;/' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter funktionens slutlinje"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
awk '$0=="-- BEGIN-VERIFY dato-409" {p=1} p{print} $0=="-- END-VERIFY dato-409" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY dato-409" ] || fail "verify-enheden dato-409 mangler i db-verify.sql"

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
funktion() { a "$1" "SELECT count(*) FROM pg_proc WHERE oid=to_regprocedure('public.red_ret_datolaesning(bigint,jsonb,jsonb)')"; }
check() { a "$1" "SELECT pg_get_constraintdef(oid) LIKE '%''datolaesning-v1''%' FROM pg_constraint
  WHERE conrelid='public.paastand_korrektion'::regclass AND conname='paastand_korrektion_grund_check'"; }
# Data, der ikke må ændres af blokken: påstande, konklusioner, fakta og journal.
data() { a "$1" "SELECT md5(string_agg(x, ',' ORDER BY x)) FROM (
  SELECT 'a:'||to_jsonb(a)::text AS x FROM public.assertion a
  UNION ALL SELECT 'c:'||to_jsonb(c)::text FROM public.conclusion c
  UNION ALL SELECT 'f:'||to_jsonb(f)::text FROM public.fact f
  UNION ALL SELECT 'k:'||to_jsonb(k)::text FROM public.paastand_korrektion k) s"; }
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: dato-409 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "dato-409: OK-linjen mangler på $1"; }
  else echo "$out" >&2; fail "dato-409 er rød på $1"; fi; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
# Prod-formet base + et opdigtet 1939-lignende faktum (fødsel med rå dato) og et ændringssæt til mutationen.
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done
  q "$1" -1 -c "INSERT INTO public.person(id,levende,privat,status) VALUES (-4099,false,false,'d409up');
    INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-4099,'person',-4099,'fødsel');
    INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,date_raw,date_min,date_max,calendar,uforanderlig)
      VALUES (-4099,'fact',-4099,'1700','ca. 1700','1695-01-01','1705-12-31','gregoriansk',true);
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',-4099,-4099,'afklaret');
    INSERT INTO public.change_set(id,operation,summary) VALUES (-4099,'d409up','opdigtet fixtur');"; }
# Mutation: en journalrække i en transaktion, der rulles tilbage. $2 = foer.date_raw, $3 = efter.date_raw.
raekke() { echo "INSERT INTO public.paastand_korrektion(assertion_id,interpretation_id,grund,foer,efter,change_set_id)
  VALUES (-4099,NULL,'datolaesning-v1',
    jsonb_build_object('date_raw','$1','date_min','1695-01-01','date_max','1705-12-31','date_qualifier',NULL,'date_certainty',NULL),
    jsonb_build_object('date_raw','$2','date_min','1698-01-01','date_max','1702-12-31','date_qualifier','about','date_certainty',NULL),
    -4099);"; }
koer_raekke() { { echo "BEGIN;"; raekke "$2" "$3"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(funktion "$dbf")" = 1 ] && [ "$(check "$dbf")" = t ] || fail "frisk base mangler red_ret_datolaesning eller CHECK'ens datolaesning-v1"

# 2) Prod-formet base: funktionen og værdien i CHECK'en mangler; enheden er rød (den fanger netop det).
build_prod "$dbp"
[ "$(funktion "$dbp")" = 0 ] || fail "basen $base har allerede red_ret_datolaesning"
[ "$(check "$dbp")" = f ] || fail "basen $base tillader allerede datolaesning-v1"
! env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v-unit.sql" >/dev/null 2>&1 || fail "enheden er grøn på basen uden blokken"
data_foer=$(data "$dbp")

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(funktion "$dbp")" = 1 ] && [ "$(check "$dbp")" = t ] || fail "blokken gav ikke funktionen og CHECK'ens datolaesning-v1"
[ "$(data "$dbp")" = "$data_foer" ] || fail "blokken ændrede påstande, konklusioner, fakta eller journal"
unit "$dbp"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" || true; fail "kataloget efter blokken ≠ frisk schema.sql"; }
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
# Blokkens SET LOCAL må ikke gælde for det, der kører efter den i samme transaktion (fx en senere blok eller db-rls).
efter=$( { cat "$tmp/deploy.sql"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; } \
  | env -u PGOPTIONS psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")
[ "$efter" = "$standard" ] || fail "blokkens lock_timeout/statement_timeout gælder efter blokken i samme transaktion ($efter ≠ $standard)"
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
[ "$(data "$dbp")" = "$data_foer" ] || fail "blokken to gange ændrer data"

# 4) Mutation (enheden kan fejle) og fuld db-verify på en ens opgraderet base.
out=$(koer_raekke "$dbp" "ca. 1700" "ca. 1700") || { echo "$out" >&2; fail "en sammenhængende datolaesning-v1-række gjorde enheden rød"; }
grep -q 'OK: dato-409' <<<"$out" || { echo "$out" >&2; fail "OK-linjen mangler ved en sammenhængende række"; }
out=$(koer_raekke "$dbp" "ca. 1700" "ca. 1701") && { echo "$out" >&2; fail "foer.date_raw ≠ efter.date_raw gav ikke en rød enhed"; }
grep -q 'VERIFY_FAILED: dato-409' <<<"$out" || { echo "$out" >&2; fail "mutationen fejlede af en anden grund end enhedens"; }
[ "$(a "$dbp" "SELECT count(*) FROM public.paastand_korrektion")" = 0 ] || fail "mutationens journalrække blev ikke rullet tilbage"
unit "$dbp"
build_start "$dbv"
for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$dbv" -f "$tmp/$f"; done
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: dato-409' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden dato-409"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo DATO409_UPGRADE_OK
