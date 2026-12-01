#!/usr/bin/env bash
# Henvisnings- og fejlposter (#541). Prods deploy-form: blokken `-- BEGIN henvisningsposter` … `-- END henvisningsposter`
# sidst i db-migrations.sql alene, i ÉN psql-transaktion (-1). Blokken indsætter to roller i vocab (henviser_til,
# fejlpost_af), skaber tre private funktioner (vagten private.relation_postmarkering_guard(), reglerne
# private.postmarkering_tjek(text,bigint,bigint,bigint) og den udskudte vagt private.relation_postmarkering_udskudt(); alle
# REVOKE fra alle klientroller), to triggere på public.relation (trg_postmarkering_vagt BEFORE og CONSTRAINT TRIGGER
# trg_postmarkering_udskudt DEFERRABLE INITIALLY DEFERRED, som kun kan gøres idempotent med DROP TRIGGER IF EXISTS +
# CREATE) og writeren red_marker_post (REVOKE + GRANT til authenticated; db-rls.sql's allow-liste nævner den også, så
# hele db-rls.sql oveni ændrer intet; den køres ikke i prod-ceremonien, jf. ACCESS EXCLUSIVE-låsene).
# 1) Frisk reference (bootstrap + dblink + schema.sql + db-rls.sql): hele kataloget; verify-enheden er grøn.
# 2) Prod-formet base (2. arg = prods SQL): basens skema + migrationer to gange + rls; postgres' globale standardret til
#    PUBLIC fjernet som i prod (ceremoni 1), og på deploy-basen tilmed en standardret, der giver nye funktioner EXECUTE
#    til klientrollerne (så blokkens REVOKE skal navngive dem, også på de tre private funktioner). Et ejerforhold og en
#    samme_som mellem to personer med evidens som i prod. Rollerne, funktionerne og triggeren findes ikke på basen, og
#    verify-enheden er RØD på den.
# 3) Deploy-transaktionen: kataloget efter = frisk; funktionsretterne = frisk og præcis den ene nye ret; kun vocab ændres
#    (+2), relationerne og deres evidens er uændrede; blokken to gange ændrer intet, og hele db-rls.sql oveni ændrer
#    hverken politikker, ACL eller funktionsretter.
# 4) Enheden er GRØN på den opgraderede base og RØD, når en markering uden kilde står i en åben transaktion (som
#    red_relation ville efterlade den, før den udskudte vagt afviser den ved COMMIT); tests/sql/test-henvisningsposter.sql
#    består på den (writer, vagt, POSTMARKERING_KILDE, fortryd, personsletning og gæstelæsning på en prod-formet base);
#    fuld db-verify på en anden, ens opgraderet base.
# Kun lokalt/CI. Scriptet DROPPER INTET: de tre baser (<db>_f, _p, _v) står tilbage og ryddes af den, der kører det.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN henvisningsposter'; TIL='-- END henvisningsposter'; N_FN=4; N_TRIG=2; N_VOCAB=2
# regprocedure::text uden public. (search_path), sorteret som facl() (COLLATE "C").
NYE_RETTER='red_marker_post(bigint,bigint,text,bigint,text):authenticated'
FUNKTIONER="'red_marker_post(bigint,bigint,text,bigint,text)','private.relation_postmarkering_guard()','private.postmarkering_tjek(text,bigint,bigint,bigint)','private.relation_postmarkering_udskudt()'"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "HENVISNINGSPOSTER_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken henvisningsposter skal stå sidst i db-migrations.sql"
# Kun sætninger i kolonne 0 (funktionskroppene er indrykket). Tilladt: CREATE OR REPLACE FUNCTION, INSERT i vocab, den ene
# CREATE OR REPLACE TRIGGER, DROP TRIGGER IF EXISTS + CREATE CONSTRAINT TRIGGER for den udskudte vagt, REVOKE ALL på
# blokkens fire funktioner og GRANT EXECUTE til authenticated på writeren — intet andet.
tilladt="$tmp/tilladt.txt"
cat > "$tilladt" <<'EOF'
REVOKE ALL ON FUNCTION private.relation_postmarkering_guard() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.postmarkering_tjek(text,bigint,bigint,bigint) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.relation_postmarkering_udskudt() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.red_marker_post(bigint,bigint,text,bigint,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_marker_post(bigint,bigint,text,bigint,text) TO authenticated;
CREATE OR REPLACE TRIGGER trg_postmarkering_vagt BEFORE INSERT OR UPDATE ON public.relation
DROP TRIGGER IF EXISTS trg_postmarkering_udskudt ON public.relation;
CREATE CONSTRAINT TRIGGER trg_postmarkering_udskudt AFTER INSERT OR UPDATE ON public.relation
EOF
! grep -iE '^(drop|alter|grant|revoke|update |delete from|truncate|create (table|index|unique|policy|view|trigger|constraint|or replace view|or replace trigger))' "$tmp/deploy.sql" \
  | grep -vxF -f "$tilladt" | grep -q . \
  || fail "blokken må hverken droppe, ændre eller give andre retter end REVOKE/GRANT på sine egne funktioner"
[ "$(grep -ciE '^(revoke|grant) ' "$tmp/deploy.sql")" = 5 ] || fail "blokken skal rumme præcis de 5 REVOKE/GRANT-linjer"
[ "$(grep -ciE '^drop ' "$tmp/deploy.sql")" = 1 ] || fail "blokken skal rumme præcis én DROP (TRIGGER IF EXISTS trg_postmarkering_udskudt)"
! grep -iE '^insert into' "$tmp/deploy.sql" | grep -qviE '^insert into vocab ' || fail "blokken må kun indsætte i vocab"
[ "$(grep -c '^CREATE OR REPLACE FUNCTION' "$tmp/deploy.sql")" = "$N_FN" ] || fail "blokken skal rumme præcis $N_FN funktioner"
[ "$(grep -ci 'create or replace trigger\|create trigger\|create constraint trigger' "$tmp/deploy.sql" || true)" = "$N_TRIG" ] || fail "blokken skal rumme præcis $N_TRIG triggere"
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }
awk '$0=="-- BEGIN-VERIFY henvisningsposter" {p=1} p{print} $0=="-- END-VERIFY henvisningsposter" {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY henvisningsposter" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY henvisningsposter" ] \
  || fail "verify-enheden henvisningsposter mangler i db-verify.sql"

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
# Rækketal pr. tabel uden for vocab, vocab-tallet og indholdet af relation og relationernes evidens hver for sig.
data() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -c "DO \$d\$ DECLARE r record; n bigint; BEGIN
  CREATE TEMP TABLE IF NOT EXISTS _hp541_rt (t text, n bigint); TRUNCATE _hp541_rt;
  FOR r IN SELECT c.oid::regclass AS rel FROM pg_class c WHERE c.relnamespace IN ('public'::regnamespace,'private'::regnamespace) AND c.relkind='r' LOOP
    EXECUTE format('SELECT count(*) FROM %s', r.rel) INTO n; INSERT INTO _hp541_rt VALUES (r.rel::text, n);
  END LOOP; END \$d\$;
  SELECT md5(string_agg(t||'='||n, ',' ORDER BY t COLLATE \"C\")) FROM _hp541_rt WHERE t<>'vocab';
  SELECT n FROM _hp541_rt WHERE t='vocab';
  SELECT md5(coalesce(string_agg(to_jsonb(r)::text, ',' ORDER BY id), '')) FROM public.relation r;
  SELECT md5(coalesce(string_agg(x, ',' ORDER BY x COLLATE \"C\"), '')) FROM (
    SELECT 'a:'||to_jsonb(a)::text AS x FROM public.assertion a WHERE a.target_type='relation'
    UNION ALL SELECT 'c:'||to_jsonb(c)::text FROM public.conclusion c WHERE c.target_type='relation'
    UNION ALL SELECT 'i:'||to_jsonb(i)::text FROM public.citation i JOIN public.assertion a ON a.id=i.assertion_id WHERE a.target_type='relation') s"; }
# Enheden: tom forventning = grøn med OK-linjen; ellers rød med netop den tekst.
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ -z "$2" ] || { echo "$out" >&2; fail "henvisningsposter er grøn på $1 (forventede: $2)"; }
    [ "$(grep -c 'NOTICE:  OK: henvisningsposter — ' <<<"$out")" = 1 ] || { echo "$out" >&2; fail "henvisningsposter: OK-linjen mangler"; }
  else
    [ -n "$2" ] || { echo "$out" >&2; fail "henvisningsposter fejlede efter blokken"; }
    grep -qF -- "$2" <<<"$out" || { echo "$out" >&2; fail "henvisningsposter fejlede af en anden grund end: $2"; }
  fi; }
# Vocab-roller, blokkens funktioner og triggeren.
artefakter() { a "$1" "SELECT (SELECT count(*) FROM public.vocab WHERE scheme='rolle' AND code IN ('henviser_til','fejlpost_af'))||','||
  (SELECT count(*) FROM pg_proc WHERE oid::regprocedure::text IN ($FUNKTIONER))||','||
  (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.relation'::regclass AND tgname IN ('trg_postmarkering_vagt','trg_postmarkering_udskudt'))"; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
# Prods globale række for postgres er {postgres=X} (ceremoni 1); lokalt kører filerne som en anden superbruger, så den
# gøres eksplicit her (i CI en no-op). Data som i prod (opdigtede): et ejerforhold person → gods og en samme_som mellem to
# personer, hver med én uforanderlig påstand, én citation og én afklaret konklusion.
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done
  q "$1" -c "ALTER DEFAULT PRIVILEGES FOR ROLE postgres REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC"
  q "$1" -c "INSERT INTO public.estate(id,navn) VALUES (-954101,'Opdigtet gård');
    INSERT INTO public.person(id,levende) VALUES (-954101,false),(-954102,false),(-954103,false);
    INSERT INTO public.source(id,slags,titel) VALUES (-954101,'DAA-udgave','Opdigtet udgave');
    INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw)
      VALUES (-954101,'person',-954101,'estate',-954101,'ejer','1700-1720'),
             (-954102,'person',-954102,'person',-954103,'samme_som',NULL);
    INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst,date_raw,uforanderlig)
      VALUES (-954101,'relation',-954101,'ejer','1700-1720',true),(-954102,'relation',-954102,'samme_som',NULL,true);
    INSERT INTO public.citation(assertion_id,source_id,side,citat_tekst,kvalitet)
      VALUES (-954101,-954101,'12','opdigtet citat','primær'),(-954102,-954101,'13','opdigtet citat','primær');
    INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status,blaastemplet_af,blaastemplet_naar)
      VALUES ('relation',-954101,-954101,'afklaret','Import',current_date),('relation',-954102,-954102,'afklaret','Import',current_date)"; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
facl_fresh=$(facl "$dbf")
[ "$(artefakter "$dbf")" = "$N_VOCAB,$N_FN,$N_TRIG" ] || fail "schema.sql har ikke henvisningsposter: $(artefakter "$dbf")"
for r in $NYE_RETTER; do grep -qxF "$r" <<<"$(tr ' ' '\n' <<<"$facl_fresh")" || fail "frisk base giver ikke $r"; done
! tr ' ' '\n' <<<"$facl_fresh" | grep -E '^(red_marker_post\(.*:(anon|service_role)|private\.(relation_postmarkering_guard|postmarkering_tjek|relation_postmarkering_udskudt)\(.*:.*)$' | grep -q . \
  || fail "frisk base giver writeren til anon/service_role eller en af de private funktioner til en klientrolle"
unit "$dbf" ""

# 2) Prod-formet base; rollerne, funktionerne og triggeren findes ikke, og enheden er rød på den.
build_prod "$dbp"
# Standardrettighed: nye funktioner (alle skemaer), som postgres opretter, får EXECUTE til klientrollerne.
q "$dbp" -c "ALTER DEFAULT PRIVILEGES FOR ROLE postgres GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role"
[ "$(artefakter "$dbp")" = "0,0,0" ] || fail "basen $base har allerede rollerne, funktionerne eller triggeren: $(artefakter "$dbp")"
[ "$(a "$dbp" "SELECT count(*) FROM public.relation WHERE id IN (-954101,-954102)")" = 2 ] || fail "basen har ikke de prod-formede relationer"
unit "$dbp" "VERIFY_FAILED: henvisningsposter — vocab rolle mangler: henviser_til fejlpost_af"
facl_foer=$(facl "$dbp")
data_foer=$(data "$dbp")

# 3) Deploy-transaktionen, derefter det hele igen.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
[ "$(artefakter "$dbp")" = "$N_VOCAB,$N_FN,$N_TRIG" ] || fail "blokken gav ikke rollerne, funktionerne og triggeren: $(artefakter "$dbp")"
data_efter=$(data "$dbp")
[ "$(sed -n 1p <<<"$data_efter")" = "$(sed -n 1p <<<"$data_foer")" ] || fail "rækketal uden for vocab ændret af blokken"
[ "$(sed -n 2p <<<"$data_efter")" = "$(( $(sed -n 2p <<<"$data_foer") + N_VOCAB ))" ] || fail "vocab fik ikke præcis $N_VOCAB nye rækker"
[ "$(sed -n 3p <<<"$data_efter")" = "$(sed -n 3p <<<"$data_foer")" ] || fail "relation-rækkerne ændret af blokken"
[ "$(sed -n 4p <<<"$data_efter")" = "$(sed -n 4p <<<"$data_foer")" ] || fail "relationernes påstande, konklusioner eller citationer ændret af blokken"
kat "$dbp" "$tmp/kat-efter.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$tmp/kat-efter.txt" || true; fail "kataloget efter blokken ≠ frisk schema.sql"; }
facl_efter=$(facl "$dbp")
nye=$(comm -13 <(tr ' ' '\n' <<<"$facl_foer" | LC_ALL=C sort) <(tr ' ' '\n' <<<"$facl_efter" | LC_ALL=C sort) | paste -sd' ' -)
fjernet=$(comm -23 <(tr ' ' '\n' <<<"$facl_foer" | LC_ALL=C sort) <(tr ' ' '\n' <<<"$facl_efter" | LC_ALL=C sort) | paste -sd' ' -)
[ "$nye" = "$NYE_RETTER" ] && [ -z "$fjernet" ] || fail "blokken skulle give præcis den ene nye ret; nye=[$nye] fjernet=[$fjernet]"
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

# 4) Adfærd på den opgraderede base; fuld db-verify på en anden, ens opgraderet base.
unit "$dbp" ""
{ echo "INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('person',-954102,'person',-954103,'fejlpost_af');"
  cat "$tmp/v-unit.sql"; } > "$tmp/v-unit-uden-kilde.sql"
out=$(env -u PGOPTIONS psql -X -1 -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/v-unit-uden-kilde.sql" 2>&1) \
  && { echo "$out" >&2; fail "enheden er grøn med en markering uden kilde"; }
grep -qF "VERIFY_FAILED: henvisningsposter — 1 markeringer mangler kilden" <<<"$out" \
  || { echo "$out" >&2; fail "enheden afviste markeringen uden kilde af en anden grund"; }
[ "$(a "$dbp" "SELECT count(*) FROM public.relation WHERE rolle IN ('henviser_til','fejlpost_af')")" = 0 ] \
  || fail "markeringen uden kilde blev stående"
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f tests/sql/test-henvisningsposter.sql 2>&1) \
  || { echo "$out" | grep -E 'ERROR|FEJL' >&2; fail "test-henvisningsposter.sql fejlede på den opgraderede base"; }
grep -qx 'OK test-henvisningsposter' <<<"$out" || fail "test-henvisningsposter.sql: OK-linjen mangler på den opgraderede base"
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy-transaktionen fejlede på verify-basen"; }
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) \
  || { echo "$out" | grep -E 'ERROR|FEJL' >&2; fail "fuld db-verify fejlede på verify-basen"; }
grep -q "NOTICE:  OK: full db-verify.sql completed" <<<"$out" || fail "fuld db-verify: OK-linjen mangler"
grep -q "NOTICE:  OK: henvisningsposter — " <<<"$out" || fail "fuld db-verify kørte ikke enheden henvisningsposter"
echo "Baser efterladt (ryddes af den, der kører scriptet): $dbf $dbp $dbv"
echo HENVISNINGSPOSTER_UPGRADE_OK
