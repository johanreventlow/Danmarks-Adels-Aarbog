#!/usr/bin/env bash
# Steder fase 3: blokken `-- BEGIN steder-navneform` … `-- END steder-navneform` i db-migrations.sql (navneformer og
# koblinger, strukturlås, nye red_*-writere, ændret fortryd og personsletning). Prods deploy-form: blokken alene i ÉN
# psql-transaktion (-1). Blokken behøver ikke stå sidst: senere blokke (fx 7b's import-rygrad-l1b) kan ligge efter eller før.
# Brug: test-steder-navneform-upgrade.sh <database-præfiks> <base-commit>   (fx … ci_navneform_upgrade a2ce435c)
# Base = prods SQL før blokken: a2ce435c (steder-kontekst, prod efter §92). Blokkens egen leverance er SELF=7e712234.
# Enkeltblok, reference, verify, SQL-test og DDL-fortryd bruger SELF. Trin 3 bruger de nutidige filer.
# 0) Deploy-området skæres ved markørerne. Sætningsvagten: kun forventede sætningstyper på øverste niveau, ingen
#    BEGIN/COMMIT/ROLLBACK, ingen psql-metakommandoer, ingen sletning af data, SET LOCAL-timeouts forrest og NOTIFY sidst;
#    vagten prøves selv med ekstra sætninger.
# 1) Frisk fase 3-reference (bootstrap + SELF-schema + SELF-rls): katalog og verify-enhed; nutidig reference til trin 3.
# 2) Prod-formet base (<base>): enheden RØD (»mangler«) FØR blokken; blokken alene i `psql -1` (med sine egne timeouts):
#    kataloget = frisk, enheden grøn, blokkens tid måles; blokken igen = uændret katalog; mutationer af enheden (rullet
#    tilbage) giver præcis VERIFY_FAILED-tekst; SQL-testene (navneform, kontekst, kortredaktør) er grønne på basen.
# 3) Hele db-migrations.sql to gange + db-rls.sql oven på: kataloget = nutidig frisk.
# 4) Fuld db-verify.sql (SELF's runner og verify) på en anden, ens opgraderet base.
# 5) DDL-fortryd-runbooken docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql på en tredje base: før blokken
#    afvises den rent og ændrer intet; efter blokken afvises den ved drift (ændret krop, proconfig eller klient-EXECUTE på
#    en delt funktion, eller en ændret politik:
#    STEDER_NAVNEFORM_FORTRYD_DRIFT) og med rækker (DATA, RELATIV) uden at ændre noget; uden
#    rækker (og med flaget SET LOCAL) → kataloget og funktionernes krop/ACL = basens; anden kørsel afvist; blokken igen = frisk;
#    kobl og fortryd (tabellerne tomme, historikken står) → afvist uden flag (HISTORIK), med flag historikken slettet;
#    med Supabase-standardrettigheder (service_role arver ALL) → fortryd = basens; en deaktiveret blok-trigger → DRIFT;
#    en navneform med en detalje uden for ordlyden får blokken til at fejle (PLACE_DETALJE_UDENFOR_ORDLYD) uden ændring.
# 6) Er 7b's blok import-rygrad-l1b i db-migrations.sql, giver begge rækkefølger (vores blok før/efter deres) samme katalog.
#    Findes den ikke, skrives SPRINGER OVER med begrundelsen.
# Eksempeldata er opdigtede. Kun lokalt/CI. Ved succes droppes de baser, scriptet selv oprettede (<præfiks>_f, _n, _p, _v, _r, _s
# og evt. _x, _y); ved fejl står de tilbage.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
SELF=7e712234
fail() { echo "STEDER_NAVNEFORM_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] || fail "præfiks='$name' er ikke et rent basenavn (^[a-z][a-z0-9_]*$)"
[[ ${#name} -le 61 ]] || fail "præfikset må højst have 61 tegn (inkl. suffix højst 63)"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit='$base' er ikke en ren git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "$D/lokal-forbindelse.sh mangler (kør fra repo-roden)"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres

dbf="${name}_f"; dbn="${name}_n"; dbp="${name}_p"; dbv="${name}_v"; dbr="${name}_r"; dbx="${name}_x"; dby="${name}_y"; dbs="${name}_s"
FRA='-- BEGIN steder-navneform'; TIL='-- END steder-navneform'
ENHED=steder-navneform
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
self="$tmp/self"
FORTRYD="$self/docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql"
# Bevar stierne, så både de historiske testfixtures og verify-runnerens \ir virker.
historiske=(
  schema.sql db-rls.sql db-migrations.sql db-verify.sql
  docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql
  tests/sql/evidence-promotion-bootstrap.sql
  tests/sql/test-steder-navneform.sql tests/sql/test-steder-kontekst.sql tests/sql/test-kortredaktoer.sql
  tests/sql/run-db-verify-disposable.sql tests/sql/reimport-writer-v2-bootstrap.sql
)
fixtures=$(git ls-tree -r --name-only "$SELF" -- tests/sql/fixtures/) || fail "fixtures kunne ikke listes ved $SELF"
[ -n "$fixtures" ] || fail "tests/sql/fixtures mangler ved $SELF"
while IFS= read -r f; do historiske+=("$f"); done <<<"$fixtures"
for f in "${historiske[@]}"; do
  mkdir -p "$(dirname "$self/$f")"
  git show "$SELF:$f" > "$self/$f" || fail "$f findes ikke ved $SELF"
done
for f in schema.sql db-rls.sql db-migrations.sql; do
  git show "$base:$f" > "$tmp/base-$f" || fail "$f findes ikke ved $base"
done
! grep -q "^$FRA\$" "$tmp/base-db-migrations.sql" || fail "basen $base rummer allerede blokken $ENHED"
grep -q '^-- END steder-kontekst$' "$tmp/base-db-migrations.sql" || fail "basens db-migrations.sql rummer ikke steder-kontekst"

q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }

# 0) Deploy-området, som prod-runneren skærer det.
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' "$self/db-migrations.sql" > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(grep -c "^$FRA\$" "$self/db-migrations.sql")" = 1 ] && [ "$(grep -c "^$TIL\$" "$self/db-migrations.sql")" = 1 ] \
  || fail "markørerne $FRA / $TIL skal stå præcis én gang"

# Sætningsvagten: øverste niveau parses (dollar-citater følges), hver sætnings åbning skal være en tilladt type.
cat > "$tmp/vagt.py" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding='utf-8').read().split('\n')
stmts, cur, dq = [], [], None
for ln in lines:
    if dq is None and not cur:
        s = ln.strip()
        if s == '' or s.startswith('--'):
            continue
    cur.append(ln)
    code = ln
    if dq is None:
        code = re.sub(r"--.*$", "", ln) if "'" not in ln else ln
    for m in re.finditer(r'\$[A-Za-z0-9_]*\$', code):
        t = m.group(0)
        if dq is None: dq = t
        elif t == dq: dq = None
    if dq is None and code.rstrip().endswith(';'):
        stmts.append(' '.join(' '.join(cur).split()))
        cur = []
if dq is not None or cur:
    print('OAFSLUTTET: dollar-citat eller sætning uden slutning'); sys.exit(1)
TILLADT = [
 r"^SET LOCAL (lock_timeout|statement_timeout) (=|TO) ",
 r"^CREATE OR REPLACE FUNCTION [a-z_]+(\.[a-z_0-9]+)?\(",
 r"^REVOKE ALL ON FUNCTION [a-z_]+(\.[a-z_0-9]+)?\(",
 r"^GRANT EXECUTE ON FUNCTION [a-z_]+(\.[a-z_0-9]+)?\(.*\) TO authenticated;$",
 r"^CREATE TABLE IF NOT EXISTS public\.(place_navneform|fact_stedform) \(",
 r"^CREATE (UNIQUE )?INDEX IF NOT EXISTS (place_navneform_unik|fact_stedform_navneform_idx) ON public\.(place_navneform|fact_stedform) ",
 r"^INSERT INTO (public\.)?vocab \(scheme, code, label\) VALUES \('place_type','relativ_henvisning','Relativ henvisning'\) ON CONFLICT",
 r"^INSERT INTO version_pk_registry \(tabel, pk_cols, skip_cols\) VALUES ",
 r"^CREATE OR REPLACE TRIGGER trg_place_navneform_regel BEFORE INSERT OR UPDATE OF place_id, navneform ON public\.place_navneform ",
 r"^CREATE OR REPLACE TRIGGER trg_place_navneform_detalje BEFORE INSERT OR UPDATE OF navneform, detalje ON public\.place_navneform ",
 r"^DO \$[A-Za-z0-9_]+\$ ",
 r"^DROP TRIGGER IF EXISTS trg_log_(place_navneform|fact_stedform) ON public\.(place_navneform|fact_stedform);$",
 r"^CREATE TRIGGER trg_log_(place_navneform|fact_stedform) AFTER INSERT OR UPDATE OR DELETE ON public\.(place_navneform|fact_stedform) ",
 r"^CREATE OR REPLACE VIEW public\.fact_steddetalje WITH \(security_invoker = true\) AS ",
 r"^REVOKE ALL ON public\.(fact_steddetalje|place_navneform, public\.fact_stedform) FROM ",
 r"^GRANT SELECT (\(id, detalje\) ON public\.place_navneform|\(fact_id, navneform_id\) ON public\.fact_stedform|ON public\.fact_steddetalje) TO anon, authenticated;$",
 r"^ALTER TABLE public\.(place_navneform|fact_stedform) ENABLE ROW LEVEL SECURITY;$",
 r"^DROP POLICY IF EXISTS (fact_stedform_laes|place_navneform_laes) ON public\.(fact_stedform|place_navneform);$",
 r"^CREATE POLICY (fact_stedform_laes|place_navneform_laes) ON public\.(fact_stedform|place_navneform) FOR SELECT TO anon, authenticated ",
 r"^NOTIFY pgrst, 'reload schema';$",
]
fejl = [s[:110] for s in stmts if not any(re.search(p, s) for p in TILLADT)]
if fejl:
    print('UVENTEDE SÆTNINGER:'); print('\n'.join(fejl)); sys.exit(1)
if not (stmts[0].startswith('SET LOCAL lock_timeout') and stmts[1].startswith('SET LOCAL statement_timeout')):
    print('SET LOCAL-timeouts skal stå forrest'); sys.exit(1)
if not (stmts[-3].startswith('SET LOCAL lock_timeout TO DEFAULT') and stmts[-2].startswith('SET LOCAL statement_timeout TO DEFAULT')
        and stmts[-1].startswith('NOTIFY pgrst')):
    print('timeouts skal nulstilles, og NOTIFY pgrst skal stå sidst'); sys.exit(1)
print(len(stmts))
PY
vagt() { python3 -I "$tmp/vagt.py" "$1"; }
antal=$(vagt "$tmp/deploy.sql") || { echo "$antal" >&2; fail "sætningsvagten afviste blokken"; }
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;' 'TRUNCATE public.place;' 'COMMIT;' 'DELETE FROM public.fact;' \
              'ALTER TABLE public.place DISABLE TRIGGER ALL;' 'ALTER TABLE public.place_navneform DISABLE ROW LEVEL SECURITY;'; do
  awk -v e="$ekstra" '{print} $0=="SET LOCAL statement_timeout = '"'30s'"';" && !n {n=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null 2>&1 || fail "sætningsvagten afviste ikke en ekstra sætning: »${ekstra}«"
done
# En sætning efter NOTIFY (efter blokkens sidste sætning) afvises også.
awk '{print} $0 ~ /^NOTIFY pgrst/ {print "SELECT 1;"}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null 2>&1 || fail "sætningsvagten afviste ikke en sætning efter NOTIFY"
! grep -q '^\\' "$tmp/deploy.sql" || fail "blokken rummer en psql-metakommando"
! grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*(TRANSACTION|WORK)?[[:space:]]*;' "$tmp/deploy.sql" \
  || fail "blokken må ikke rumme BEGIN/COMMIT/ROLLBACK (prod kører den i psql -1)"
echo "OK sætningsvagt: $antal sætninger på øverste niveau"

deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
# Skærer en navngiven blok (marker -- BEGIN <navn> … -- END <navn>) ud af db-migrations.sql.
skaer() { awk -v fra="-- BEGIN $1" -v til="-- END $1" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql; }

# Historisk verify til enkeltbloksporet, nutidig verify til den samlede migrationssti.
for f in "$self/db-verify.sql" db-verify.sql; do
  v_unit="$tmp/v-unit.sql"
  if [ "$f" = db-verify.sql ]; then v_unit="$tmp/v-unit-nu.sql"; fi
  awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' "$f" > "$v_unit"
  [ "$(head -1 "$v_unit")" = "-- BEGIN-VERIFY $ENHED" ] && [ "$(tail -1 "$v_unit")" = "-- END-VERIFY $ENHED" ] \
    || fail "verify-enheden $ENHED mangler i $f"
done
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "${3:-$tmp/v-unit.sql}" 2>&1); then
    [ "$(grep -c "NOTICE:  OK: $ENHED — " <<<"$out")" = 1 ] || { echo "$out" >&2; fail "$ENHED: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden $ENHED er rød på $1 ($2)"; fi; }
# Enheden rød med præcis teksten $3 (psql-input $4: SQL før enheden i samme transaktion, rulles tilbage).
unit_roed() { local out
  out=$( { echo "BEGIN;"; echo "${4:-}"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på $1 ($2)"; }
  [ "$(grep -F "ERROR:  " <<<"$out" | sed 's/^.*ERROR:  //')" = "$3" ] \
    || { echo "$out" >&2; fail "verify-enheden fejlede ikke med præcis »$3« på $1 ($2)"; }; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
# paritet <katalogfil> <fejltekst> [referencefil]: referencen er som standard den friske katalog (kat-fresh.txt).
paritet() { local ref="${3:-$tmp/kat-fresh.txt}"
  bash tests/sql/check-catalog-parity.sh "$ref" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$ref" "$1" || true; fail "$2"; }; }
build_start() { createdb "$1"; q "$1" -f "${2:-$self/tests/sql/evidence-promotion-bootstrap.sql}"
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_base() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }
# md5 over alle funktioner i public/private: signatur, krop, proconfig, SECURITY DEFINER og hele ACL'en.
md5s() { a "$1" "SELECT md5(string_agg(p.oid::regprocedure::text||'='||md5(p.prosrc)||'|'||coalesce(array_to_string(p.proconfig,','),'')||'|'||p.prosecdef::text||'|'||
  coalesce((SELECT string_agg(CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END||':'||x.privilege_type,
                              ',' ORDER BY CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END
                                           ||':'||x.privilege_type COLLATE \"C\")
              FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x),''),
  E'\n' ORDER BY p.oid::regprocedure::text COLLATE \"C\"))
  FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace,'private'::regnamespace)"; }
nye() { a "$1" "SELECT (to_regclass('public.place_navneform') IS NOT NULL)::int + (to_regclass('public.fact_stedform') IS NOT NULL)::int
     + (to_regclass('public.fact_steddetalje') IS NOT NULL)::int + (to_regprocedure('private.stedform_norm(text)') IS NOT NULL)::int
     + (to_regprocedure('public.red_ret_sted(bigint,text,text,bigint)') IS NOT NULL)::int"; }
sek() { python3 -I -c 'import time; print(time.time())'; }

# 1) Fase 3-reference til enkeltbloksporet. Separat nutidig reference til trin 3.
build_start "$dbf"; q "$dbf" -f "$self/schema.sql"; q "$dbf" -f "$self/db-rls.sql"
kat "$dbf" "$tmp/kat-fresh.txt"
[ "$(nye "$dbf")" = '5' ] || fail "frisk schema.sql har overfladen $(nye "$dbf"), forventet 5"
unit "$dbf" "frisk fase 3"
build_start "$dbn" tests/sql/evidence-promotion-bootstrap.sql
q "$dbn" -f schema.sql; q "$dbn" -f db-rls.sql
kat "$dbn" "$tmp/kat-nu.txt"
echo "OK 1 frisk reference"

# 2) Prod-formet base: enheden rød, blokken, blok to gange.
build_base "$dbp"
[ "$(nye "$dbp")" = '0' ] || fail "basen $base har allerede blokkens overflade: $(nye "$dbp")"
ROED_MANGLER="VERIFY_FAILED: $ENHED — place_navneform eller fact_stedform mangler"
unit_roed "$dbp" "basen $base uden blokken" "$ROED_MANGLER"
echo "OK 2a enheden er RØD på basen $base: $ROED_MANGLER"
t0=$(sek)
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
t1=$(sek)
echo "BLOK_TID_SEKUNDER=$(LC_ALL=C awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.2f", b-a}') (hele psql -1-kørslen af blokken alene på $base)"
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql + db-rls.sql"
[ "$(nye "$dbp")" = '5' ] || fail "overfladen efter blokken er $(nye "$dbp"), forventet 5"
echo "OK 2b blokken alene: katalog = frisk, enheden GRØN"
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
unit "$dbp" "efter blokken to gange"
echo "OK 2c blokken to gange: uændret katalog"
standard=$(a "$dbp" "SELECT 'timeouts=' || current_setting('lock_timeout') || '|' || current_setting('statement_timeout')")
# Mutationer af enheden (hver i en transaktion, der rulles tilbage).
unit_roed "$dbp" "tabelret til anon på place_navneform" \
  "VERIFY_FAILED: $ENHED — place_navneform har tabelrettigheder til klientroller (kun kolonne-SELECT ventet)" \
  "GRANT SELECT ON public.place_navneform TO anon;"
unit_roed "$dbp" "RLS slået fra på fact_stedform" \
  "VERIFY_FAILED: $ENHED — fact_stedform har ikke RLS slået til" \
  "ALTER TABLE public.fact_stedform DISABLE ROW LEVEL SECURITY;"
unit "$dbp" "efter mutationerne (rullet tilbage)"
echo "OK 2d mutationer af enheden giver præcis VERIFY_FAILED"
# SQL-testene på den opgraderede base (de rulles selv tilbage).
for t in test-steder-navneform test-steder-kontekst test-kortredaktoer; do
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "$self/tests/sql/$t.sql" 2>&1) \
    || { echo "$out" | tail -20 >&2; fail "$t.sql fejlede på den opgraderede base"; }
  grep -qx "OK $t" <<<"$out" || { echo "$out" >&2; fail "$t.sql nåede ikke sin OK-linje"; }
done
echo "OK 2e SQL-testene på den opgraderede base"

# 3) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
done
unit "$dbp" "efter hele migrationen to gange" "$tmp/v-unit-nu.sql"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ nutidens friske schema.sql" "$tmp/kat-nu.txt"
echo "OK 3 hele migrationen to gange + db-rls: katalog = frisk"

# 4) Fuld db-verify (SELF's verify og runner) på en ens opgraderet base.
build_base "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f "$self/tests/sql/run-db-verify-disposable.sql" > "$tmp/verify.log" 2>&1 \
  || { tail -30 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"
echo "OK 4 fuld db-verify på base + blok"

# 5) DDL-fortryd-runbooken på en tredje prod-formet base.
[ -f "$FORTRYD" ] || fail "$FORTRYD mangler"
! grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*(TRANSACTION|WORK)?[[:space:]]*;' "$FORTRYD" \
  || fail "fortryd-filen må ikke rumme BEGIN/COMMIT/ROLLBACK"
! grep -q '^\\' "$FORTRYD" || fail "fortryd-filen må ikke rumme psql-metakommandoer"
grep -q "^SET LOCAL lock_timeout = '2s';$" "$FORTRYD" && grep -q "^SET LOCAL statement_timeout = '30s';$" "$FORTRYD" \
  && [ "$(tail -2 "$FORTRYD" | head -1)" = "SET LOCAL statement_timeout TO DEFAULT;" ] \
  && [ "$(tail -1 "$FORTRYD")" = "NOTIFY pgrst, 'reload schema';" ] || fail "fortryd-filens timeouts eller NOTIFY mangler"
# Advisory-låsene står før enhver LOCK TABLE (global låserækkefølge).
laas_a=$(grep -n "hashtextextended('daa-steder-struktur'" "$FORTRYD" | head -1 | cut -d: -f1)
laas_t=$(grep -n '^LOCK TABLE' "$FORTRYD" | head -1 | cut -d: -f1)
[ -n "$laas_a" ] && [ -n "$laas_t" ] && [ "$laas_a" -lt "$laas_t" ] || fail "fortryd-filen tager ikke advisory-låsene før LOCK TABLE"
run1() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" "${@:2}" 2>&1; }
build_base "$dbr"
kat "$dbr" "$tmp/kat-base-r.txt"
md5_base=$(md5s "$dbr")
# 5a) Før blokken: fejler rent og ændrer intet.
out=$(run1 "$dbr" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd-filen gik igennem uden blokken"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd-filen uden blokken fejlede uden vagtens kode"; }
kat "$dbr" "$tmp/kat-r0.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-r0.txt" || fail "fortryd-filen uden blokken ændrede kataloget"
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "fortryd-filen uden blokken ændrede funktionerne"
echo "OK 5a fortryd før blokken: afvist uden ændring"
# 5b) Blokken, så rækker: fortryd afvises (DATA, RELATIV) uden ændring.
out=$(deploy "$dbr") || { echo "$out" >&2; fail "deploy på fortryd-basen fejlede"; }
unit "$dbr" "efter blokken (fortryd-basen)"
kat "$dbr" "$tmp/kat-r-blok.txt"
md5_blok=$(md5s "$dbr")
# Driftvagt: en omdefineret delt funktion (krop eller klient-EXECUTE) afvises med STEDER_NAVNEFORM_FORTRYD_DRIFT og intet ændres.
a "$dbr" "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('private.validate_place_domaene()'::regprocedure), 'RETURN NEW;', 'RETURN NEW; -- drift'); END \$m\$" >/dev/null
md5_drift=$(md5s "$dbr")
[ "$md5_drift" != "$md5_blok" ] || fail "krop-mutationen ændrede ikke funktionen"
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem trods en ændret krop"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_DRIFT: private.validate_place_domaene() har ikke blokkens definition' <<<"$out" || { echo "$out" >&2; fail "krop-drift fejlede ikke med den præcise DRIFT-tekst"; }
[ "$(md5s "$dbr")" = "$md5_drift" ] || fail "afvist fortryd (DRIFT krop) ændrede funktionerne"
[ "$(nye "$dbr")" = '5' ] || fail "afvist fortryd (DRIFT krop) rørte overfladen"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke genoprette den ændrede krop"; }
[ "$(md5s "$dbr")" = "$md5_blok" ] || fail "blokken genoprettede ikke kroppen"
a "$dbr" "GRANT EXECUTE ON FUNCTION private.stedform_norm(text) TO authenticated" >/dev/null
md5_drift=$(md5s "$dbr")
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem trods en ændret ACL"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_DRIFT: private.stedform_norm(text) har klient-EXECUTE «authenticated»' <<<"$out" || { echo "$out" >&2; fail "ACL-drift fejlede ikke med den præcise DRIFT-tekst"; }
[ "$(md5s "$dbr")" = "$md5_drift" ] || fail "afvist fortryd (DRIFT ACL) ændrede funktionerne"
a "$dbr" "REVOKE ALL ON FUNCTION private.stedform_norm(text) FROM PUBLIC,anon,authenticated,service_role" >/dev/null
[ "$(md5s "$dbr")" = "$md5_blok" ] || fail "ACL'en blev ikke genoprettet efter drift-prøven"
# Ændret funktionskonfiguration (samme krop og ACL): md5(prosrc) alene ville godkende, og CREATE OR REPLACE ville fjerne den.
RPS='public.red_placer_sted(bigint,double precision,double precision,text,boolean)'
a "$dbr" "ALTER FUNCTION $RPS SET lock_timeout = '9s'" >/dev/null
md5_drift=$(md5s "$dbr")
[ "$md5_drift" != "$md5_blok" ] || fail "lock_timeout-mutationen ændrede ikke funktionen"
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem trods en ændret proconfig"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_DRIFT: public.red_placer_sted(bigint, double precision, double precision, text, boolean) har ikke blokkens definition' <<<"$out" \
  || { echo "$out" >&2; fail "proconfig-drift fejlede ikke med den præcise DRIFT-tekst"; }
[ "$(md5s "$dbr")" = "$md5_drift" ] || fail "afvist fortryd (DRIFT proconfig) ændrede funktionerne"
[ "$(a "$dbr" "SELECT array_to_string(proconfig, ',') FROM pg_proc WHERE oid = '$RPS'::regprocedure")" = 'search_path=public,lock_timeout=9s' ] \
  || fail "afvist fortryd (DRIFT proconfig) fjernede lock_timeout"
a "$dbr" "ALTER FUNCTION $RPS RESET lock_timeout" >/dev/null
[ "$(md5s "$dbr")" = "$md5_blok" ] || fail "proconfig blev ikke genoprettet efter drift-prøven"
# Ændret politik på en tabel, filen dropper (roller), afvises; blokken genopretter politikken.
a "$dbr" "ALTER POLICY place_navneform_laes ON public.place_navneform TO anon" >/dev/null
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem trods en ændret politik"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_DRIFT: politik place_navneform.place_navneform_laes er ikke blokkens' <<<"$out" \
  || { echo "$out" >&2; fail "politik-drift fejlede ikke med den præcise DRIFT-tekst"; }
[ "$(nye "$dbr")" = '5' ] || fail "afvist fortryd (DRIFT politik) rørte overfladen"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke genoprette politikken"; }
kat "$dbr" "$tmp/kat-r-drift.txt"
cmp -s "$tmp/kat-r-blok.txt" "$tmp/kat-r-drift.txt" || fail "drift-prøven ændrede kataloget"
echo "OK 5a2 driftvagt: ændret krop, klient-EXECUTE, proconfig og politik afvises med STEDER_NAVNEFORM_FORTRYD_DRIFT uden ændring"
a "$dbr" "INSERT INTO public.place(navn, type) VALUES ('Fortrydby', 'by')" >/dev/null
a "$dbr" "INSERT INTO public.place_navneform(place_id, navneform, oprindelse)
          SELECT id, 'Fortrydby Kirke', 'import' FROM public.place WHERE navn = 'Fortrydby'" >/dev/null
out=$(run1 "$dbr" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd-filen gik igennem med navneformer og uden flag"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_DATA' <<<"$out" || { echo "$out" >&2; fail "fortryd med rækker fejlede uden DATA-koden"; }
kat "$dbr" "$tmp/kat-r1.txt"
cmp -s "$tmp/kat-r-blok.txt" "$tmp/kat-r1.txt" || fail "afvist fortryd (DATA) ændrede kataloget"
[ "$(a "$dbr" "SELECT count(*) FROM public.place_navneform")" = 1 ] || fail "afvist fortryd (DATA) rørte rækkerne"
a "$dbr" "INSERT INTO public.place(navn, type) VALUES ('Fortryd Henvisning', 'relativ_henvisning')" >/dev/null
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem med et relativ_henvisning-sted"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_RELATIV' <<<"$out" || { echo "$out" >&2; fail "fortryd med relativ_henvisning-sted fejlede uden RELATIV-koden"; }
kat "$dbr" "$tmp/kat-r1b.txt"
cmp -s "$tmp/kat-r-blok.txt" "$tmp/kat-r1b.txt" || fail "afvist fortryd (RELATIV) ændrede kataloget"
a "$dbr" "DELETE FROM public.place WHERE type = 'relativ_henvisning'" >/dev/null
echo "OK 5b fortryd med rækker: DATA og RELATIV afvist uden ændring"
# 5c) Med flaget: tabellerne droppes med rækkerne; kataloget og funktionerne = basens; enheden rød.
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen med flag fejlede"; }
kat "$dbr" "$tmp/kat-fortryd.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" || { diff "$tmp/kat-base-r.txt" "$tmp/kat-fortryd.txt" | head -20 >&2; fail "kataloget efter fortryd ≠ basens"; }
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "funktionernes krop/ACL efter fortryd ≠ basens"
[ "$(nye "$dbr")" = '0' ] || fail "overfladen efter fortryd er $(nye "$dbr"), forventet 0"
[ "$(a "$dbr" "SELECT count(*) FROM public.vocab WHERE scheme='place_type' AND code='relativ_henvisning'")" = 0 ] || fail "vokabularkoden relativ_henvisning blev ikke fjernet"
[ "$(a "$dbr" "SELECT count(*) FROM public.version_pk_registry WHERE tabel IN ('place_navneform','fact_stedform')")" = 0 ] \
  || fail "version_pk_registry-rækkerne blev ikke fjernet"
unit_roed "$dbr" "efter blok + fortryd" "$ROED_MANGLER"
echo "OK 5c fortryd med flag: katalog + funktioner = basens, enheden rød"
# 5d) Fortryd-filen igen: fejler rent og ændrer intet; timeouts gælder ikke efter den.
out=$(run1 "$dbr" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd to gange lykkedes (vagten slog ikke til)"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd to gange fejlede uden vagtens kode"; }
kat "$dbr" "$tmp/kat-r2.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-r2.txt" || fail "fortryd to gange ændrede kataloget"
efter=$( { echo "BEGIN;"; cat "$tmp/deploy.sql" "$FORTRYD"; echo "SELECT 'timeouts=' || current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbr" -f - 2>&1 | tail -1)
[ "$efter" = "$standard" ] || fail "fortryd-filens timeouts gælder efter den i samme transaktion ($efter ≠ $standard)"
echo "OK 5d anden fortryd afvist; timeouts nulstillet"
# 5e) Blokken igen: kataloget = frisk; så fortryd uden rækker og uden flag (stedet står tilbage uden formerne) = basens; blokken igen.
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke deployes efter fortryd"; }
unit "$dbr" "blok efter fortryd"
kat "$dbr" "$tmp/kat-igen.txt"
paritet "$tmp/kat-igen.txt" "kataloget efter blok → fortryd → blok ≠ frisk schema.sql"
out=$(run1 "$dbr" -f "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen uden rækker og uden flag fejlede"; }
kat "$dbr" "$tmp/kat-fortryd2.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-fortryd2.txt" || fail "kataloget efter fortryd uden rækker ≠ basens"
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "funktionernes krop/ACL efter fortryd uden rækker ≠ basens"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke deployes efter anden fortryd"; }
kat "$dbr" "$tmp/kat-igen2.txt"
paritet "$tmp/kat-igen2.txt" "kataloget efter blok → fortryd → blok → fortryd → blok ≠ frisk schema.sql"
[ "$(md5s "$dbr")" != "$md5_base" ] || fail "funktionerne er uændrede efter blokken igen"
echo "OK 5e fortryd uden rækker = basens; blokken igen = frisk"
# 5f) Kobl et placeret faktum til en ny navneform og fortryd sættet (begge committet): tabellerne er tomme, men
# historikken står. Uden flag afvist (HISTORIK) uden ændring; med flag slettes historikken, og kataloget = basens.
q "$dbr" -1 -f "$self/tests/sql/fixtures/kalder-matrix.sql" -c "SELECT pg_temp.km_kaldere()" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8401, 'Koblingsby', 'by')" \
  -c "INSERT INTO public.person(id, visning_navn, levende) VALUES (-8401, 'Ole Kobling', false)" \
  -c "INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-8401, 'person', -8401, 'død', -8401)"
q "$dbr" -1 -c "SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true)" -c "SET LOCAL ROLE authenticated" \
  -c "SELECT public.red_flyt_fakta_sted(ARRAY[-8401]::bigint[], -8401, 'Koblingsby Kirke')" \
  -c "SELECT public.red_fortryd_change_set(current_setting('app.change_set_id')::bigint, false)"
[ "$(a "$dbr" "SELECT (SELECT count(*) FROM public.place_navneform) || '|' || (SELECT count(*) FROM public.fact_stedform) || '|'
     || (SELECT count(*) FROM public.change_event WHERE tabel IN ('place_navneform','fact_stedform'))")" = '0|0|2' ] \
  || fail "5f-fixturen gav ikke tomme tabeller med to historikhændelser"
kat "$dbr" "$tmp/kat-r5f.txt"
out=$(run1 "$dbr" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem med koblingshistorik og uden flag"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_HISTORIK: 2 hændelser' <<<"$out" || { echo "$out" >&2; fail "fortryd med historik fejlede uden HISTORIK-koden"; }
kat "$dbr" "$tmp/kat-r5f2.txt"
cmp -s "$tmp/kat-r5f.txt" "$tmp/kat-r5f2.txt" || fail "afvist fortryd (HISTORIK) ændrede kataloget"
[ "$(nye "$dbr")" = '5' ] || fail "afvist fortryd (HISTORIK) rørte overfladen"
[ "$(a "$dbr" "SELECT count(*) FROM public.change_event WHERE tabel IN ('place_navneform','fact_stedform')")" = 2 ] || fail "afvist fortryd (HISTORIK) rørte historikken"
out=$(run1 "$dbr" -c "SET LOCAL steder_navneform.fortryd_slet_data = 'ja'" -f "$FORTRYD") || { echo "$out" >&2; fail "fortryd med historik og flag fejlede"; }
kat "$dbr" "$tmp/kat-fortryd3.txt"
cmp -s "$tmp/kat-base-r.txt" "$tmp/kat-fortryd3.txt" || fail "kataloget efter fortryd med historik ≠ basens"
[ "$(md5s "$dbr")" = "$md5_base" ] || fail "funktionerne efter fortryd med historik ≠ basens"
[ "$(a "$dbr" "SELECT count(*) FROM public.change_event WHERE tabel IN ('place_navneform','fact_stedform')")" = 0 ] || fail "fortryd med flag slettede ikke historikken"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke deployes efter fortryd med historik"; }
kat "$dbr" "$tmp/kat-igen3.txt"
paritet "$tmp/kat-igen3.txt" "kataloget efter fortryd med historik → blok ≠ frisk schema.sql"
echo "OK 5f koblingshistorik: afvist uden flag (HISTORIK); med flag slettet, katalog = basens; blokken igen = frisk"
# 5g) Supabase-lignende standardrettigheder (som prod; mønster fra test-transfer-5ab-ddl-upgrade.sh): service_role arver
# ALL på nye tabeller. Blok → fortryd uden rækker går igennem (driftvagten ser kun PUBLIC/anon/authenticated), kataloget
# og funktionerne = basens. Så blokken igen og en deaktiveret blok-trigger på fact: afvist med DRIFT, intet ændret.
build_start "$dbs"
q "$dbs" -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role" \
         -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO anon, authenticated, service_role" \
         -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role"
for f in base-schema.sql base-db-migrations.sql base-db-rls.sql; do q "$dbs" -f "$tmp/$f"; done
kat "$dbs" "$tmp/kat-base-s.txt"
md5_base_s=$(md5s "$dbs")
out=$(deploy "$dbs") || { echo "$out" >&2; fail "blokken kunne ikke deployes på den Supabase-lignende base"; }
[ "$(a "$dbs" "SELECT has_table_privilege('service_role', 'public.place_navneform', 'DELETE')::text")" = true ] \
  || fail "5g-fixturen: service_role arvede ikke tabelrettighederne (standardrettighederne virker ikke)"
out=$(run1 "$dbs" -f "$FORTRYD") || { echo "$out" >&2; fail "fortryd uden rækker på en base med Supabase-standardrettigheder blev afvist"; }
kat "$dbs" "$tmp/kat-fortryd-s.txt"
cmp -s "$tmp/kat-base-s.txt" "$tmp/kat-fortryd-s.txt" || { diff "$tmp/kat-base-s.txt" "$tmp/kat-fortryd-s.txt" | head -20 >&2; fail "kataloget efter fortryd (Supabase-rettigheder) ≠ basens"; }
[ "$(md5s "$dbs")" = "$md5_base_s" ] || fail "funktionerne efter fortryd (Supabase-rettigheder) ≠ basens"
out=$(deploy "$dbs") || { echo "$out" >&2; fail "blokken kunne ikke deployes igen på den Supabase-lignende base"; }
q "$dbs" -c "ALTER TABLE public.fact DISABLE TRIGGER trg_fact_stedform_invariant"
kat "$dbs" "$tmp/kat-s-dis.txt"
out=$(run1 "$dbs" -f "$FORTRYD") && { echo "$out" >&2; fail "fortryd gik igennem med en deaktiveret blok-trigger"; }
grep -q 'STEDER_NAVNEFORM_FORTRYD_DRIFT: trigger fact.trg_fact_stedform_invariant er ikke blokkens' <<<"$out" \
  || { echo "$out" >&2; fail "deaktiveret blok-trigger fejlede uden DRIFT-koden for triggeren"; }
kat "$dbs" "$tmp/kat-s-dis2.txt"
cmp -s "$tmp/kat-s-dis.txt" "$tmp/kat-s-dis2.txt" || fail "afvist fortryd (deaktiveret trigger) ændrede kataloget"
[ "$(nye "$dbs")" = '5' ] || fail "afvist fortryd (deaktiveret trigger) rørte overfladen"
q "$dbs" -c "ALTER TABLE public.fact ENABLE TRIGGER trg_fact_stedform_invariant"
echo "OK 5g Supabase-standardrettigheder: fortryd = basens; deaktiveret blok-trigger afvist med DRIFT"
# 5h) Detaljen er en del af bogens ordlyd: findes en række, der bryder reglen (her lagt ind med reglen slået fra), fejler
# blokken (PLACE_DETALJE_UDENFOR_ORDLYD) og ændrer intet; uden rækken går den igennem.
q "$dbs" -c "ALTER TABLE public.place_navneform DISABLE TRIGGER trg_place_navneform_detalje" \
         -c "INSERT INTO public.place(id, navn, type) VALUES (-8501, 'Ordlydsprøve', 'by')" \
         -c "INSERT INTO public.place_navneform(id, place_id, navneform, detalje, oprindelse) VALUES (-8501, -8501, 'Ordlydsprøve Kirke', 'koret', 'import')" \
         -c "ALTER TABLE public.place_navneform ENABLE TRIGGER trg_place_navneform_detalje"
kat "$dbs" "$tmp/kat-s-ord.txt"
md5_ord=$(md5s "$dbs")
out=$(deploy "$dbs") && { echo "$out" >&2; fail "blokken gik igennem med en navneform, hvis detalje ikke står i ordlyden"; }
grep -q 'PLACE_DETALJE_UDENFOR_ORDLYD' <<<"$out" || { echo "$out" >&2; fail "blokken fejlede uden PLACE_DETALJE_UDENFOR_ORDLYD"; }
kat "$dbs" "$tmp/kat-s-ord2.txt"
cmp -s "$tmp/kat-s-ord.txt" "$tmp/kat-s-ord2.txt" && [ "$(md5s "$dbs")" = "$md5_ord" ] || fail "den afviste blok (detalje uden for ordlyden) ændrede noget"
q "$dbs" -c "DELETE FROM public.place_navneform WHERE id = -8501" -c "DELETE FROM public.place WHERE id = -8501"
out=$(deploy "$dbs") || { echo "$out" >&2; fail "blokken kunne ikke deployes, efter rækken var fjernet"; }
echo "OK 5h en navneform med en detalje uden for ordlyden får blokken til at fejle uden ændring"

# 6) 7b's import-rygrad-l1b: begge rækkefølger giver samme katalog (kun hvis blokken findes i db-migrations.sql).
if grep -q '^-- BEGIN import-rygrad-l1b$' db-migrations.sql; then
  skaer import-rygrad-l1b > "$tmp/l1b.sql"
  [ -s "$tmp/l1b.sql" ] && [ "$(tail -1 "$tmp/l1b.sql")" = '-- END import-rygrad-l1b' ] || fail "kunne ikke skære import-rygrad-l1b ud"
  build_base "$dbx"; out=$(deploy "$dbx") || { echo "$out" >&2; fail "vores blok (først) fejlede"; }
  q "$dbx" -1 -f "$tmp/l1b.sql"; kat "$dbx" "$tmp/kat-x.txt"
  build_base "$dby"; q "$dby" -1 -f "$tmp/l1b.sql"; out=$(deploy "$dby") || { echo "$out" >&2; fail "vores blok (efter) fejlede"; }
  kat "$dby" "$tmp/kat-y.txt"
  cmp -s "$tmp/kat-x.txt" "$tmp/kat-y.txt" || { diff "$tmp/kat-x.txt" "$tmp/kat-y.txt" | head -20 >&2; fail "blokkenes rækkefølge giver forskelligt katalog"; }
  unit "$dbx" "vores blok før l1b"; unit "$dby" "vores blok efter l1b"
  echo "OK 6 begge rækkefølger (steder-navneform ↔ import-rygrad-l1b) giver samme katalog"
  drop_ekstra="$dbx $dby"
else
  echo "SPRINGER OVER: trin 6 (rækkefølge mod import-rygrad-l1b) — blokken import-rygrad-l1b findes ikke i db-migrations.sql i arbejdstræet (kun dette tjekket; origin/main er ikke undersøgt af scriptet), så der er intet at krydstjekke; tilføj trinnet, når 7b's blok lander"
  drop_ekstra=""
fi

# shellcheck disable=SC2086
for d in "$dbf" "$dbn" "$dbp" "$dbv" "$dbr" "$dbs" $drop_ekstra; do dropdb "$d"; done
echo "OK test-steder-navneform-upgrade"
