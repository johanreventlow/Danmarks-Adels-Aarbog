#!/usr/bin/env bash
# #389 kildevælgeren: fortryd-filen docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql mod en prod-formet base.
# Brug: test-kildevaelger-fortryd.sh <database-præfiks> <base-commit>   (fx … kv389_x e1f642ce)
# 1) Prod-formet base fra <base-commit> (bootstrap + schema.sql + db-migrations.sql to gange + db-rls.sql), som
#    test-kildevaelger-upgrade.sh. Prods ekstra EXECUTE for service_role på red_ret_ocr_paastand (prod: postgres,
#    service_role, authenticated; repo'et giver kun authenticated) efterlignes, så testen viser, at den bevares.
# 2) Katalogudtræk (inspect-catalog-parity.sql) før blokken. Verify-enheden kildevaelger-389 er rød.
# 3) Blokken med psql -1; enheden grøn. Data efter blokken: en redaktørbundet »min vurdering« via den nye writer (bliver
#    stående, som i prod).
# 4) Fortryd-filen med psql -1: kataloget = før blokken (check-catalog-parity.sh, ingen undtagelser); enheden rød igen
#    med sin egen »… mangler«; gamle navngivne og positionelle kald virker (GAMLE_KALD_OK: 7); den gamle
#    public_person_facts og en gammel writer håndterer rækken skrevet efter blokken.
# 5) Fortryd-filen igen: fejler rent (KILDEVAELGER_FORTRYD_IKKE_DEPLOYET, exit ≠ 0) og ændrer intet.
# 6) Blok → fortryd → blok: blokken kan deployes igen; kataloget = efter første blok; enheden grøn.
# Kun lokalt/CI. Ved succes droppes basen (<præfiks>_p), scriptet selv oprettede; ved fejl står den tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbp="${name}_p"
FRA='-- BEGIN kildevaelger-389'; TIL='-- END kildevaelger-389'
FORTRYD=docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "KILDEVAELGER_FORTRYD_FAIL: $1" >&2; exit 1; }
[ -f "$FORTRYD" ] || fail "$FORTRYD mangler"

awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
awk '$0=="-- BEGIN-VERIFY kildevaelger-389" {p=1} p{print} $0=="-- END-VERIFY kildevaelger-389" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY kildevaelger-389" ] || fail "verify-enheden kildevaelger-389 mangler"
# Filen må ikke selv styre transaktionen (den køres med -1 eller i en ydre transaktion).
! grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*(TRANSACTION|WORK)?[[:space:]]*;' "$FORTRYD" || fail "fortryd-filen må ikke rumme BEGIN/COMMIT/ROLLBACK"
grep -q "^SET LOCAL lock_timeout = '2s';$" "$FORTRYD" && grep -q "^SET LOCAL statement_timeout = '30s';$" "$FORTRYD" \
  && [ "$(tail -1 "$FORTRYD")" = "SET LOCAL statement_timeout TO DEFAULT;" ] || fail "fortryd-filens timeouts mangler"

run1() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$2" 2>&1; }
kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$1" "$2" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$1" "$2" || true; fail "$3"; }; }
unit_groen() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "enheden er rød ($2)"; }
  [ "$(grep -c 'NOTICE:  OK: kildevaelger-389 — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "enhedens OK-linje mangler ($2)"; }; }
unit_roed() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "enheden er grøn ($2)"; }
  grep -q 'VERIFY_FAILED: kildevaelger-389: public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean) mangler' <<<"$out" \
    || { echo "$out" >&2; fail "enheden fejlede ikke med sin egen »… mangler« ($2)"; }; }
ocr_acl() { a "$1" "SELECT array_to_string(ARRAY(SELECT CASE WHEN r.grantee=0 THEN 'PUBLIC' ELSE r.grantee::regrole::text END
  FROM aclexplode(p.proacl) r WHERE r.privilege_type='EXECUTE' ORDER BY 1),',')
  FROM pg_proc p WHERE p.oid=to_regprocedure('public.red_ret_ocr_paastand(bigint,jsonb,jsonb)')"; }

# Gamle kald som redaktør (som test-kildevaelger-upgrade.sh), rulles tilbage: citation uden kilde, fritekst som før.
gamle_kald() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" <<'SQL' 2>&1
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000038962','kv389-fortryd-gl@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000038962','redaktion','kv389 fortryd gl','kv389-fortryd-gl@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-38962,false,false);
DO $t$
DECLARE r jsonb; v_fact bigint; v_assert bigint; c record; n int := 0;
  forventet text[] := ARRAY['note p9','note navngivet','(kilde mangler)','note p7','note p9 opret','note p4','note navngivet edit'];
  cits bigint[] := ARRAY[]::bigint[];
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038962',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r := red_upsert_fakta('person',-38962,'titel','A',NULL,NULL,NULL,NULL,'note p9');
  v_fact := (r->>'fact_id')::bigint; v_assert := (r->>'assertion_id')::bigint; cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_upsert_fakta(p_subjekt_type=>'person',p_subjekt_id=>-38962,p_faktatype=>'titel',p_vaerdi=>'B',
         p_date_raw=>NULL,p_kilde_fritekst=>'note navngivet');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_tilfoej_oplysning(v_fact,'C');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_tilfoej_oplysning(v_fact,'D',NULL,NULL,NULL,NULL,'note p7');
  cits := cits || (r->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  r := red_opret_fakta('person',-38962,'titel','E',NULL,NULL,NULL,NULL,'note p9 opret');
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

# 1) Prod-formet base.
createdb "$dbp"; q "$dbp" -f tests/sql/evidence-promotion-bootstrap.sql
q "$dbp" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$dbp" -f "$tmp/$f"; done
to_regprocedure_gl=$(a "$dbp" "SELECT to_regprocedure('public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text)') IS NOT NULL")
[ "$to_regprocedure_gl" = t ] || fail "basen $base har ikke de gamle writer-signaturer"
q "$dbp" -c 'GRANT EXECUTE ON FUNCTION public.red_ret_ocr_paastand(bigint,jsonb,jsonb) TO service_role'
acl_ocr=$(ocr_acl "$dbp")
[ "$acl_ocr" = "authenticated,postgres,service_role" ] || fail "prods ACL på red_ret_ocr_paastand kunne ikke efterlignes: $acl_ocr"

# 2) Før blokken.
kat "$dbp" "$tmp/kat-foer.txt"
unit_roed "$dbp" "før blokken"

# 3) Blokken, og data skrevet efter den (redaktørens »min vurdering« bundet til en opdigtet DAA-udgave, side 5).
out=$(run1 "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "blokken fejlede"; }
unit_groen "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-blok.txt"
out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" <<'SQL' 2>&1
BEGIN;
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000038971','kv389-fortryd@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000038971','redaktion','kv389 fortryd','kv389-fortryd@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-38971,false,false);
INSERT INTO public.source(id,slags,titel,udgave,aar,sidekort) VALUES
  (-38971,'DAA-udgave','Fortryd-test','DAA T1950',1950,'[{"pdf_fra":20,"pdf_til":40,"trykt_fra":1}]');
DO $t$
DECLARE r jsonb; c record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038971',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r := red_upsert_fakta('person',-38971,'titel','Kammerherre',p_kilde_fritekst=>'opdigtet note',
         p_source_id=>-38971,p_side_trykt=>'5',p_bogens_ord=>false);
  RESET ROLE;
  SELECT * INTO c FROM citation WHERE id=(r->>'citation_id')::bigint;
  IF c.source_id IS DISTINCT FROM -38971 OR c.side IS DISTINCT FROM '24' OR c.kvalitet IS DISTINCT FROM 'sekundær' THEN
    RAISE EXCEPTION 'DATA_EFTER_BLOKKEN: citation (%,%,%)', c.source_id, c.side, c.kvalitet;
  END IF;
  RAISE NOTICE 'DATA_EFTER_BLOKKEN_OK';
END $t$;
COMMIT;
SQL
) || { echo "$out" >&2; fail "data efter blokken kunne ikke skrives"; }
grep -q 'DATA_EFTER_BLOKKEN_OK' <<<"$out" || { echo "$out" >&2; fail "data efter blokken: OK-linjen mangler"; }

# 4) Fortryd.
out=$(run1 "$dbp" "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen fejlede"; }
kat "$dbp" "$tmp/kat-fortryd.txt"
paritet "$tmp/kat-foer.txt" "$tmp/kat-fortryd.txt" "kataloget efter blok + fortryd ≠ før blokken"
[ "$(ocr_acl "$dbp")" = "$acl_ocr" ] || fail "red_ret_ocr_paastand's ACL er ændret: $(ocr_acl "$dbp")"
unit_roed "$dbp" "efter fortryd"
out=$(gamle_kald "$dbp") || { echo "$out" >&2; fail "gamle kald fejlede efter fortryd"; }
grep -q 'GAMLE_KALD_OK: 7' <<<"$out" || { echo "$out" >&2; fail "gamle kald: OK-linjen mangler efter fortryd"; }
# Den gamle læser og en gammel writer håndterer rækken fra efter blokken (data bliver stående).
out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" <<'SQL' 2>&1
BEGIN;
-- læseren kræver kontrakt v2 (som test-kildevaelger.sql); omdefinitionen rulles tilbage med transaktionen.
CREATE OR REPLACE FUNCTION public.narrative_record_contract_version() RETURNS integer LANGUAGE sql STABLE
  SET search_path=pg_catalog AS $$ SELECT 2 $$;
DO $t$
DECLARE n int; v_a bigint; r jsonb; c record;
BEGIN
  SELECT count(*) INTO n FROM public.public_person_facts(ARRAY[-38971]::bigint[]) f
   WHERE f.faktatype='titel' AND f.vaerdi_tekst='Kammerherre' AND f.source_id=-38971 AND f.chosen;
  IF n<>1 THEN RAISE EXCEPTION 'GAMMEL_LAESER: % rækker for rækken fra efter blokken (forventet 1)', n; END IF;
  SELECT a.id INTO v_a FROM assertion a JOIN fact f ON f.id=a.target_id AND a.target_type='fact'
   WHERE f.subjekt_type='person' AND f.subjekt_id=-38971 AND a.vaerdi_tekst='Kammerherre';
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038971',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r := red_edit_oplysning(v_a,'Overkammerherre',NULL,'opdigtet rettelse');
  RESET ROLE;
  SELECT * INTO c FROM citation WHERE id=(r->>'citation_id')::bigint;
  IF c.source_id IS NOT NULL OR c.kvalitet IS NOT NULL OR c.citat_tekst IS DISTINCT FROM 'opdigtet rettelse' THEN
    RAISE EXCEPTION 'GAMMEL_WRITER: citation (%,%,%)', c.source_id, c.kvalitet, c.citat_tekst;
  END IF;
  RAISE NOTICE 'DATA_EFTER_FORTRYD_OK';
END $t$;
ROLLBACK;
SQL
) || { echo "$out" >&2; fail "den gamle læser/writer fejlede på data fra efter blokken"; }
grep -q 'DATA_EFTER_FORTRYD_OK' <<<"$out" || { echo "$out" >&2; fail "data efter fortryd: OK-linjen mangler"; }
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")

# 5) Fortryd igen: fejler rent og ændrer intet.
out=$(run1 "$dbp" "$FORTRYD") && { echo "$out" >&2; fail "fortryd to gange lykkedes (vagten slog ikke til)"; }
grep -q 'KILDEVAELGER_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd to gange fejlede uden vagtens kode"; }
kat "$dbp" "$tmp/kat-fortryd2.txt"
cmp -s "$tmp/kat-fortryd.txt" "$tmp/kat-fortryd2.txt" || fail "fortryd to gange ændrede kataloget"

# 6) Blok → fortryd → blok.
out=$(run1 "$dbp" "$tmp/deploy.sql") || { echo "$out" >&2; fail "blokken kunne ikke deployes igen efter fortryd"; }
unit_groen "$dbp" "blok efter fortryd"
kat "$dbp" "$tmp/kat-blok2.txt"
paritet "$tmp/kat-blok.txt" "$tmp/kat-blok2.txt" "kataloget efter blok → fortryd → blok ≠ efter første blok"
[ "$(ocr_acl "$dbp")" = "$acl_ocr" ] || fail "red_ret_ocr_paastand's ACL er ændret efter ny blok: $(ocr_acl "$dbp")"
# Fortryd-filens SET LOCAL gælder ikke efter den i samme transaktion (prøvet med en fortryd, der rulles tilbage).
efter=$( { cat "$FORTRYD"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; echo "ROLLBACK;"; } \
  | { echo "BEGIN;"; cat; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
[ "$efter" = "$standard" ] || fail "fortryd-filens timeouts gælder efter den i samme transaktion ($efter ≠ $standard)"
unit_groen "$dbp" "efter prøve-fortryd med ROLLBACK"
# 7) Runbookens prøve (som MCP's apply_migration: én atomisk transaktion): filen + sentinel-blokken, der tjekker de gamle
#    signaturer og så kaster KILDEVAELGER_FORTRYD_PROEVE_OK. Transaktionen rulles tilbage; blokken står urørt.
#    Sentinel-blokken står ordret i docs/database-current-state.md (#389, »Fortrydelse«); testen skærer den ud derfra.
awk '$0=="DO $proeve_389$" {p=1} p{print} p && $0=="END $proeve_389$;" {exit}' docs/database-current-state.md > "$tmp/sentinel.sql"
[ "$(head -1 "$tmp/sentinel.sql")" = 'DO $proeve_389$' ] && [ "$(tail -1 "$tmp/sentinel.sql")" = 'END $proeve_389$;' ] \
  || fail "sentinel-blokken DO \$proeve_389\$ … mangler i docs/database-current-state.md"
out=$( { cat "$FORTRYD" "$tmp/sentinel.sql"; } | env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) \
  && { echo "$out" >&2; fail "prøven lykkedes (sentinel-blokken skal kaste)"; }
grep -q 'KILDEVAELGER_FORTRYD_PROEVE_OK' <<<"$out" || { echo "$out" >&2; fail "prøven fejlede uden KILDEVAELGER_FORTRYD_PROEVE_OK"; }
kat "$dbp" "$tmp/kat-proeve.txt"
cmp -s "$tmp/kat-blok2.txt" "$tmp/kat-proeve.txt" || fail "prøven ændrede kataloget"
unit_groen "$dbp" "efter runbookens prøve"
# Sentinel-blokken skal også kunne fejle: uden fortryd-filen (de nye signaturer står) giver den PROEVE_FEJL.
out=$(env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/sentinel.sql" 2>&1) && fail "sentinel-blokken lykkedes uden fortryd"
grep -q 'KILDEVAELGER_FORTRYD_PROEVE_FEJL' <<<"$out" || { echo "$out" >&2; fail "sentinel-blokken genkendte ikke manglende fortryd"; }

dropdb "$dbp"
echo KILDEVAELGER_FORTRYD_OK
