#!/usr/bin/env bash
# Publiceringsgatens opslag (#422 vej 1). Prods deploy-form: blokken `-- BEGIN publiceringsgate-opslag` …
# `-- END publiceringsgate-opslag` sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken sætter
# lock_timeout/statement_timeout og erstatter de to placement-views (samme kolonner, security_invoker). Ingen data.
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; viewene har LATERAL-formen.
# 2) Prod-formet base (2. arg = prods SQL) med en placement og en persona-placement, der har flere beslutninger:
#    viewene har DISTINCT ON-formen, kolonnelisterne er de forventede (spec'ens forhåndstjek), og verify-enheden er grøn
#    (den bevogter semantik, ikke form).
# 3) Deploy-transaktionen: kataloget efter = frisk; kolonnelister og data uændrede; enheden grøn; blokken to gange
#    ændrer intet.
# 4) Mutation: en forkert view-form (ORDER BY version ASC) i en transaktion, der rulles tilbage, gør enheden rød for
#    hvert view; en ny kolonne i en placement-tabel gør den rød med viewets navn (ikke EXCEPT's »same number of
#    columns«). Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Sætningsvagten prøves selv: en ekstra sætning i kolonne 0, indrykket eller efter et views slutning skal afvises.
# Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv oprettede (<db>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN publiceringsgate-opslag'; TIL='-- END publiceringsgate-opslag'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "PUBLICERINGSGATE_OPSLAG_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken publiceringsgate-opslag skal stå sidst i db-migrations.sql"
# Blokkens sætninger: præcis to SET LOCAL, to CREATE OR REPLACE VIEW og to nulstillinger; intet andet. Et views krop
# springes over fra »CREATE OR REPLACE VIEW« til dens slutlinje »  ) decision ON true;«; en anden ';' inde i kroppen
# afvises. Alle øvrige ikke-tomme linjer uden for kommentarer tæller som sætninger — også indrykkede og SELECT i kol. 0.
saetninger() { awk '
  /^--/ || /^[[:space:]]*$/ { next }
  inview { if ($0 == "  ) decision ON true;") inview = 0; else if ($0 ~ /;/) print "SEMIKOLON I VIEW: " $0; next }
  /^CREATE OR REPLACE VIEW / { print; inview = 1; next }
  { print }
  END { if (inview) print "VIEW UDEN SLUTLINJE" }' "$1"; }
vagt() { local saetn; saetn=$(saetninger "$1")
  [ "$(grep -cE '^SET LOCAL (lock_timeout|statement_timeout) = ' <<<"$saetn")" = 2 ] || { echo "blokken skal sætte lock_timeout og statement_timeout"; return 1; }
  [ "$(grep -cE '^SET LOCAL (lock_timeout|statement_timeout) TO DEFAULT;$' <<<"$saetn")" = 2 ] || { echo "blokken skal nulstille lock_timeout og statement_timeout til sidst"; return 1; }
  [ "$(grep -c '^CREATE OR REPLACE VIEW private\.source_\(record\|persona\)_placement_current$' <<<"$saetn")" = 2 ] \
    || { echo "blokken skal rumme præcis de to CREATE OR REPLACE VIEW"; return 1; }
  [ "$(wc -l <<<"$saetn" | tr -d ' ')" = 6 ] || { echo "$saetn"; echo "blokken må kun rumme SET LOCAL og de to views"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
# Vagten selv: en ekstra sætning efter det første views slutlinje skal afvises — i kolonne 0, indrykket eller som
# DROP — og det samme gælder en sætning efter slutlinjen på samme linje.
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP VIEW IF EXISTS private.x;'; do
  awk -v e="$ekstra" '{print} $0=="  ) decision ON true;" && !s {s=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
sed 's/^  ) decision ON true;$/  ) decision ON true; SELECT 1;/' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter viewets slutlinje"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
awk '$0=="-- BEGIN-VERIFY publiceringsgate-opslag" {p=1} p{print} $0=="-- END-VERIFY publiceringsgate-opslag" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY publiceringsgate-opslag" ] || fail "verify-enheden publiceringsgate-opslag mangler i db-verify.sql"

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
kolonner() { a "$1" "SELECT string_agg(c.relname||'.'||at.attname||':'||format_type(at.atttypid,at.atttypmod), ',' ORDER BY c.relname, at.attnum)
  FROM pg_attribute at JOIN pg_class c ON c.oid=at.attrelid
 WHERE c.oid IN ('private.source_record_placement_current'::regclass,'private.source_persona_placement_current'::regclass)
   AND at.attnum>0 AND NOT at.attisdropped"; }
# Viewenes form: antal views med LATERAL-formen (LIMIT 1) og med DISTINCT ON.
form() { a "$1" "SELECT count(*) FILTER (WHERE d LIKE '%LIMIT 1%')||','||count(*) FILTER (WHERE d LIKE '%DISTINCT ON%')
  FROM (SELECT pg_get_viewdef(v) AS d FROM unnest(ARRAY['private.source_record_placement_current'::regclass,
        'private.source_persona_placement_current'::regclass]) v) s"; }
data() { a "$1" "SELECT md5(string_agg(x, ',' ORDER BY x)) FROM (
  SELECT 'r:'||id||':'||version||':'||decision_status AS x FROM private.source_record_placement_current
  UNION ALL SELECT 'p:'||id||':'||version||':'||decision_status FROM private.source_persona_placement_current
  UNION ALL SELECT 'n:'||count(*) FROM private.source_record_placement_decision
  UNION ALL SELECT 'm:'||count(*) FROM private.source_persona_placement_decision) s"; }
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c 'NOTICE:  OK: publiceringsgate-opslag — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "publiceringsgate-opslag: OK-linjen mangler på $1"; }
  else echo "$out" >&2; fail "publiceringsgate-opslag er rød på $1"; fi; }
# Mutation: forkert form for ét view i en transaktion, der rulles tilbage; enheden skal fejle med netop det view.
mutation() { local db=$1 view=$2 tbl=$3 out
  out=$(env -u PGOPTIONS psql -X -1 -v ON_ERROR_STOP=1 -d "$db" -c "CREATE OR REPLACE VIEW private.$view WITH (security_invoker=true) AS
    SELECT placement.*,decision.version,decision.decision_status,decision.evidence,decision.decision_origin,decision.decided_by,
           decision.decided_by_name,decision.decided_at
      FROM private.$tbl placement JOIN (SELECT DISTINCT ON(placement_id) * FROM private.${tbl}_decision
       ORDER BY placement_id,version ASC) decision ON decision.placement_id=placement.id" -f "$tmp/v-unit.sql" 2>&1) \
    && { echo "$out" >&2; fail "mutation af $view gav ikke en rød enhed"; }
  grep -qF "PUBLICERINGSGATE_OPSLAG_VIEW_AFVIGER: $view" <<<"$out" || { echo "$out" >&2; fail "mutation af $view fejlede af en anden grund"; }; }
# Kolonne-drift: en ny kolonne i placement-tabellen (rulles tilbage) skal give enhedens egen fejl med viewets navn.
drift() { local db=$1 view=$2 tbl=$3 out
  out=$(env -u PGOPTIONS psql -X -1 -v ON_ERROR_STOP=1 -d "$db" -c "ALTER TABLE private.$tbl ADD COLUMN pgate_drift int" \
    -f "$tmp/v-unit.sql" 2>&1) && { echo "$out" >&2; fail "kolonne-drift i $tbl gav ikke en rød enhed"; }
  grep -qF "PUBLICERINGSGATE_OPSLAG_VIEW_AFVIGER: $view har kolonnerne" <<<"$out" \
    || { echo "$out" >&2; fail "kolonne-drift i $tbl gav ikke enhedens egen fejl"; }; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
# Prod-formet base + opdigtede placements med flere beslutninger (uden triggere/FK, kun til viewenes valg).
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done
  q "$1" -1 -c "SET LOCAL session_replication_role = replica;
    INSERT INTO private.source_record_placement(id,source_record_id,scheme_entry_id,header_observation_id) VALUES
      ('a7100000-0000-0000-0000-000000000001','a7100000-0000-0000-0000-0000000000a1',-1,'a7100000-0000-0000-0000-0000000000b1');
    INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name) VALUES
      ('a7100000-0000-0000-0000-000000000001',1,'accepted','{\"t\":1}','ingest','test'),
      ('a7100000-0000-0000-0000-000000000001',2,'superseded','{\"t\":2}','ingest','test');
    INSERT INTO private.source_persona_placement(id,source_persona_id,record_placement_id,placement_role,basis_observation_id) VALUES
      ('a7100000-0000-0000-0000-000000000011','a7100000-0000-0000-0000-0000000000c1','a7100000-0000-0000-0000-000000000001','principal_member','a7100000-0000-0000-0000-0000000000b1');
    INSERT INTO private.source_persona_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name) VALUES
      ('a7100000-0000-0000-0000-000000000011',1,'accepted','{\"t\":1}','ingest','test'),
      ('a7100000-0000-0000-0000-000000000011',2,'rejected','{\"t\":2}','ingest','test');"; }

FORVENTET='source_persona_placement_current.id:uuid,source_persona_placement_current.source_persona_id:uuid,source_persona_placement_current.record_placement_id:uuid,source_persona_placement_current.placement_role:text,source_persona_placement_current.basis_observation_id:uuid,source_persona_placement_current.initial_status:text,source_persona_placement_current.created_at:timestamp with time zone,source_persona_placement_current.version:integer,source_persona_placement_current.decision_status:text,source_persona_placement_current.evidence:jsonb,source_persona_placement_current.decision_origin:text,source_persona_placement_current.decided_by:uuid,source_persona_placement_current.decided_by_name:text,source_persona_placement_current.decided_at:timestamp with time zone,source_record_placement_current.id:uuid,source_record_placement_current.source_record_id:uuid,source_record_placement_current.scheme_entry_id:bigint,source_record_placement_current.printed_number:text,source_record_placement_current.generation_local:integer,source_record_placement_current.generation_global:integer,source_record_placement_current.generation_label_raw:text,source_record_placement_current.kuld_label:text,source_record_placement_current.section_path:text[],source_record_placement_current.header_observation_id:uuid,source_record_placement_current.supersedes_placement_id:uuid,source_record_placement_current.initial_status:text,source_record_placement_current.created_at:timestamp with time zone,source_record_placement_current.version:integer,source_record_placement_current.decision_status:text,source_record_placement_current.evidence:jsonb,source_record_placement_current.decision_origin:text,source_record_placement_current.decided_by:uuid,source_record_placement_current.decided_by_name:text,source_record_placement_current.decided_at:timestamp with time zone'

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(form "$dbf")" = "2,0" ] || fail "schema.sql har ikke LATERAL-formen: $(form "$dbf")"
[ "$(kolonner "$dbf")" = "$FORVENTET" ] || fail "frisk base har andre view-kolonner end forventet"

# 2) Prod-formet base: gammel form, forventede kolonner, enheden grøn.
build_prod "$dbp"
[ "$(form "$dbp")" = "0,2" ] || fail "basen $base har ikke DISTINCT ON-formen: $(form "$dbp")"
[ "$(kolonner "$dbp")" = "$FORVENTET" ] || fail "forhåndstjek: basens view-kolonner afviger fra den forventede liste"
unit "$dbp"
data_foer=$(data "$dbp")

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(form "$dbp")" = "2,0" ] || fail "blokken gav ikke LATERAL-formen: $(form "$dbp")"
[ "$(kolonner "$dbp")" = "$FORVENTET" ] || fail "blokken ændrede view-kolonnerne"
[ "$(data "$dbp")" = "$data_foer" ] || fail "blokken ændrede viewenes rækker eller beslutningerne"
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
mutation "$dbp" source_record_placement_current source_record_placement
mutation "$dbp" source_persona_placement_current source_persona_placement
drift "$dbp" source_record_placement_current source_record_placement
drift "$dbp" source_persona_placement_current source_persona_placement
unit "$dbp"
build_start "$dbv"
for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$dbv" -f "$tmp/$f"; done
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: publiceringsgate-opslag' "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden publiceringsgate-opslag"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo PUBLICERINGSGATE_OPSLAG_UPGRADE_OK
