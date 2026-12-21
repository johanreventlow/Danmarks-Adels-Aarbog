#!/usr/bin/env bash
# Redaktion etape 1, PR 2 (#552): prøver koer-blok.zsh fra ende til anden på LOKALE, syntetiske baser. Aldrig mod prod, en kopi af
# prod eller et rigtigt dump. Fra repo-roden:
#   bash tools/redaktion-etape1-ddl/proev-lokalt.sh <præfiks> <skabelonbase> <arbejdsmappe>
# <skabelonbase> er bygget af a76db943 og urørt, fx <præfiks>_b fra tests/sql/test-redaktion-etape1-upgrade.sh.
# <arbejdsmappe> er en ny mappe til udskrifter og det syntetiske dump. Kræver zsh og en lokal superbruger over unix-socket.
#
# Kilden <præfiks>_k får den syntetiske historik (6.000 sæt), og alt i den ejes af rollen postgres, som ikke er superbruger, og som
# giver service_role EXECUTE på nye funktioner i public. Så står rettighederne som i prod (målt 21/12), også på begin_change_set.
# Baserne bevares: <præfiks>_k, <præfiks>_l og generalprøvens e1_gp_<UTC> (navnene skrives ud). Scriptet sletter ingen baser.
set -euo pipefail

navn=${1:?præfiks}
skabelon=${2:?skabelonbase}
mappe=${3:?arbejdsmappe}
fail() { echo "PROEV_FEJL: $1" >&2; exit 1; }
[[ "$navn" =~ ^[a-z][a-z0-9_]{0,40}$ ]] || fail "ugyldigt præfiks"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=../../tests/sql/import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe socket
lokal_server postgres
[ ! -e "$mappe" ] || fail "$mappe findes allerede"
mkdir -p "$mappe"
mappe=$(cd "$mappe" && pwd)
kilde="${navn}_k"; lille="${navn}_l"
blok=$mappe/blok.sql
fortryd=docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql
script=$PWD/tools/redaktion-etape1-ddl/koer-blok.zsh
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }

# <forventet exit> <forventet tekst i udskriften> <base> <argumenter…>. Hver linje skal have en af de tilladte former.
n=0
koer() {
  local kode=$1 tekst=$2 db=$3 rc=0
  shift 3
  n=$((n + 1))
  E1_DDL_TEST=1 E1_DDL_PRIVAT_ROD="$mappe/privat" PGDATABASE="$db" zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, forventede $kode"; }
  grep -qF -- "$tekst" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« skrev ikke »$tekst«"; }
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|HUSK|Brug)[ :].*|Næste:|zsh tools/redaktion-etape1-ddl/koer-blok\.zsh --.*|dropdb e1_gp_[0-9]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qi 'eksempel' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen"
}
katalog() {
  q "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"
  q "$1" -c 'SET search_path = pg_catalog' -c "SELECT concat_ws('|', p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid)), p.proowner::regrole,
      (SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE \"C\") FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) x))
    FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.prokind IN ('f', 'p') ORDER BY p.oid::regprocedure::text COLLATE \"C\"" >> "$2"
}
som_foer() { katalog "$kilde" "$mappe/nu"; cmp -s "$mappe/kat-foer" "$mappe/nu" || { diff "$mappe/kat-foer" "$mappe/nu" | head -10 >&2; fail "$1: kataloget er ændret"; }; }

# ---------- Kilden ----------
awk '$0=="-- BEGIN redaktion-etape1" {p=1} p {print} $0=="-- END redaktion-etape1" {p=0}' db-migrations.sql > "$blok"
createdb -T "$skabelon" "$lille"
createdb -T "$skabelon" "$kilde"
# Den syntetiske last kalder blokkens funktioner; blokken lægges på til lasten og rulles tilbage igen.
psql -X -1 -q -v ON_ERROR_STOP=1 -d "$kilde" -f "$blok" > /dev/null
psql -X -v ON_ERROR_STOP=1 -d "$kilde" -f tests/sql/maal-historik-syntetisk.sql > "$mappe/last.txt" 2>&1 || { tail -5 "$mappe/last.txt" >&2; fail "den syntetiske last fejlede"; }
psql -X -1 -q -v ON_ERROR_STOP=1 -d "$kilde" -f "$fortryd" > "$mappe/last-fortryd.txt" 2>&1 || fail "tilbagerulningen efter lasten fejlede"
# En base, hvor funktionerne ejes af superbrugeren og service_role ikke har begin_change_set, er ikke prods: koden siger det.
koer 1 'FEJL E1_FOER_SERVICE_ROLE public.begin_change_set(text,text,text,bigint) kan ikke kaldes af service_role' "$lille" --foer
q "$kilde" -c "DO \$ejer\$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT 1 AS nr, format('ALTER SCHEMA %I OWNER TO postgres', n.nspname) AS saetning FROM pg_namespace n WHERE n.nspname IN ('public', 'private', 'auth', 'storage', 'extensions')
    UNION ALL
    SELECT 2, format('ALTER TABLE %s OWNER TO postgres', c.oid::regclass) FROM pg_class c
     WHERE c.relnamespace::regnamespace::text IN ('public', 'private', 'auth', 'storage') AND c.relkind IN ('r', 'p', 'v', 'm', 'S')
       AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.classid = 'pg_class'::regclass AND d.deptype IN ('a', 'i', 'e') AND c.relkind = 'S')
    UNION ALL
    SELECT 3, format('ALTER ROUTINE %s OWNER TO postgres', p.oid::regprocedure) FROM pg_proc p
     WHERE p.pronamespace::regnamespace::text IN ('public', 'private', 'auth', 'storage')
       AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.classid = 'pg_proc'::regclass AND d.deptype = 'e')
    ORDER BY 1
  LOOP EXECUTE r.saetning; END LOOP;
END \$ejer\$" \
  -c 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO service_role' \
  -c 'GRANT EXECUTE ON FUNCTION public.begin_change_set(text,text,text,bigint) TO service_role'
# Fejl som dem, et Supabase-dump giver: data og et indeks i et fremmed skema, som ikke kan indlæses i en anden base.
fremmed() {  # <base> <skema>: en tabel, hvis CHECK og indeks kun virker i basen selv
  [ "$2" = private ] || q "$1" -c "CREATE SCHEMA $2"
  q "$1" \
    -c "CREATE FUNCTION $2.eks_kun_her(int) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS \$f\$ BEGIN IF current_database() <> '$1' THEN RAISE EXCEPTION 'kun her'; END IF; RETURN true; END \$f\$" \
    -c "CREATE TABLE $2.eks_hemmelig(x int CHECK ($2.eks_kun_her(x)))" -c "INSERT INTO $2.eks_hemmelig VALUES (1)" \
    -c "CREATE TABLE $2.eks_uden_data(x int)" -c "INSERT INTO $2.eks_uden_data VALUES (1)" -c "CREATE INDEX eks_ix ON $2.eks_uden_data($2.eks_kun_her(x))"
}
fremmed "$kilde" eks_vault
q "$kilde" -c 'ALTER SCHEMA eks_vault OWNER TO postgres' -c 'GRANT ALL ON ALL TABLES IN SCHEMA eks_vault TO postgres'
# Fra nu af kører hver ny forbindelse til kilden som postgres.
q "$kilde" -c "ALTER DATABASE $kilde SET role = 'postgres'"
[ "$(q "$kilde" -c "SELECT current_user || ' ' || current_setting('is_superuser')")" = 'postgres off' ] || fail "kilden køres ikke som postgres uden superbruger"
katalog "$kilde" "$mappe/kat-foer"
echo "OK 1 kilden $kilde ejes af postgres, med prods standardret og historik"

# ---------- Argumenter, testflag og SHA ----------
koer 0 'OK toerloeb: ' "$kilde"
koer 0 'OK toerloeb fortryd-ddl: ' "$kilde" fortryd-ddl
for a in rygrad --jeg-mener '' --help; do koer 2 'Brug: ' "$kilde" "$a"; done
koer 2 'Brug: ' "$kilde" --generalproeve
koer 2 'Brug: ' "$kilde" --generalproeve --foer
koer 2 'Brug: ' "$kilde" --foer --jeg-mener-det
koer 2 'Brug: ' "$kilde" --jeg-mener-det fortryd-ddl
koer 2 'Brug: ' "$kilde" fortryd-ddl --jeg-mener-det igen
for flag in true 0 ''; do
  rc=0; out=$(E1_DDL_TEST=$flag E1_DDL_PRIVAT_ROD="$mappe/privat" zsh "$script" 2>&1) || rc=$?
  [ "$rc" = 2 ] && grep -qF 'STOP E1_TESTFLAG' <<<"$out" || fail "E1_DDL_TEST='$flag' blev ikke afvist"
done
rc=0; out=$(E1_DDL_PRIVAT_ROD="$mappe/privat" zsh "$script" 2>&1) || rc=$?
[ "$rc" = 2 ] && grep -qF 'STOP E1_TESTFLAG' <<<"$out" || fail "E1_DDL_PRIVAT_ROD uden testflag blev ikke afvist"
rc=0; out=$(E1_DDL_TEST=1 E1_DDL_PRIVAT_ROD="$mappe/privat" PGDATABASE="$kilde" PGHOST=localhost zsh "$script" --foer 2>&1) || rc=$?
[ "$rc" = 1 ] && grep -qF 'STOP E1_IKKE_LOKAL' <<<"$out" || fail "testtilstanden godtog TCP"
# En kopi af checkoutet, hvor én af de fem filer er ændret, stopper før enhver forbindelse.
co=$mappe/checkout
mkdir -p "$co/tools/redaktion-etape1-ddl" "$co/docs/runbooks"
kopi() { cp db-migrations.sql db-verify.sql "$co/"; cp tools/redaktion-etape1-ddl/*.sql tools/redaktion-etape1-ddl/koer-blok.zsh "$co/tools/redaktion-etape1-ddl/"; cp "$fortryd" "$co/docs/runbooks/"; }
rigtig=$script
script=$co/tools/redaktion-etape1-ddl/koer-blok.zsh
for par in "blok db-migrations.sql /^-- END redaktion-etape1/" "enhed db-verify.sql /^-- END-VERIFY redaktion-etape1/" "foer tools/redaktion-etape1-ddl/foer.sql 1" \
           "maal tools/redaktion-etape1-ddl/maal.sql 1" "fortryd $fortryd 2"; do
  read -r hvad fil hvor <<<"$par"
  kopi
  awk -v m="$hvor" 'BEGIN {re = m; gsub(/^\/|\/$/, "", re)} (m ~ /^[0-9]+$/ && NR == m) || (m ~ /^\// && $0 ~ re) {print "-- ændret"} {print}' "$fil" > "$co/$fil"
  koer 1 "STOP E1_SHA: $hvad har sha256" "$kilde" --foer
done
kopi
echo "OK 2 kun de beskrevne argumenter, testflag og filer godtages"

# ---------- Før-målingen: grøn på kilden, og hver afvigelse har sin kode ----------
script=$rigtig
koer 0 'ANTAL change_set 6000' "$kilde" --foer
grep -qF 'ANTAL change_event 25000' "$mappe/ud-$n.txt" || fail "før-målingen skrev ikke antallet af hændelser"
grep -qF 'rolle postgres' "$mappe/ud-$n.txt" || fail "før-målingen kørte ikke som postgres"
afviger() {  # <kode og funktion> <ændring> <tilbage>
  q "$kilde" -c 'SET ROLE NONE' -c "$2"
  koer 1 "FEJL $1" "$kilde" --foer
  koer 1 'STOP E1_RULLET_TILBAGE' "$kilde" --jeg-mener-det
  q "$kilde" -c 'SET ROLE NONE' -c "$3"
}
f='public.red_slet_relation(bigint)'
afviger "E1_FOER_SERVICE_ROLE $f" "GRANT EXECUTE ON FUNCTION $f TO service_role" "REVOKE EXECUTE ON FUNCTION $f FROM service_role"
afviger "E1_FOER_RETTIGHEDER $f" "GRANT EXECUTE ON FUNCTION $f TO anon" "REVOKE EXECUTE ON FUNCTION $f FROM anon"
afviger "E1_FOER_RETTIGHEDER $f" "GRANT EXECUTE ON FUNCTION $f TO PUBLIC" "REVOKE EXECUTE ON FUNCTION $f FROM PUBLIC"
afviger "E1_FOER_RETTIGHEDER $f" "REVOKE EXECUTE ON FUNCTION $f FROM authenticated" "GRANT EXECUTE ON FUNCTION $f TO authenticated"
afviger "E1_FOER_INDSTILLINGER $f" "ALTER FUNCTION $f SET work_mem = '8MB'" "ALTER FUNCTION $f RESET work_mem"
afviger "E1_FOER_EJER $f ejes af $(q postgres -c 'SELECT current_user')" "ALTER FUNCTION $f OWNER TO SESSION_USER" "ALTER FUNCTION $f OWNER TO postgres"
afviger 'E1_FOER_MD5 private.person_purge_undtagelser()' \
  "DO \$m\$ BEGIN PERFORM set_config('e1.krop', pg_get_functiondef('private.person_purge_undtagelser()'::regprocedure), false); EXECUTE regexp_replace(current_setting('e1.krop'), '\\\$function\\\$\\s*\$', E'\\n-- ændret\\n\$function\$'); END \$m\$" \
  "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('private.person_purge_undtagelser()'::regprocedure), E'\\n-- ændret\\n\$function\$', '\$function\$'); END \$m\$"
afviger 'E1_FOER_MANGLER public.red_saet_estate(bigint,text,text)' 'ALTER FUNCTION public.red_saet_estate(bigint,text,text) RENAME TO red_saet_estate_vaek' 'ALTER FUNCTION public.red_saet_estate_vaek(bigint,text,text) RENAME TO red_saet_estate'
afviger 'E1_FOER_BLOK_DELVIS: 1 af' 'ALTER TABLE public.change_set ADD COLUMN handling_noegle uuid' 'ALTER TABLE public.change_set DROP COLUMN handling_noegle'
som_foer "efter prøverne af før-målingen"
echo "OK 3 før-målingen er grøn som postgres; ni afvigelser stopper både --foer og --jeg-mener-det med deres kode"

# ---------- Backup og generalprøve på det syntetiske dump ----------
koer 0 'OK backup: ' "$kilde" --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
[ "$(stat -f %Lp "$dump")" = 600 ] || fail "dumpet er ikke 0600"
echo "ANTAL dump_byte $(stat -f %z "$dump")"
koer 1 'STOP E1_GP_DUMP' postgres --generalproeve "$mappe/findes-ikke.dump"
koer 1 'STOP E1_GP_DUMP' postgres --generalproeve "$PWD/schema.sql"
foer_mb=$(df -m "$(q postgres -c 'SHOW data_directory')" | awk 'NR==2 {print $3}')
koer 0 'OK generalproeve: ' postgres --generalproeve "$dump"
cp "$mappe/ud-$n.txt" "$mappe/generalproeve.txt"
echo "ANTAL disk_brugt_af_generalproeven_mb $(( $(df -m "$(q postgres -c 'SHOW data_directory')" | awk 'NR==2 {print $3}') - foer_mb ))"
for l in 'ANTAL restore_fejl 2' 'ANTAL uden_subjekt_ufundet 0' 'ANTAL laas_AccessExclusiveLock_change_set 1' 'OK tilbagerulning: '; do
  grep -qF "$l" "$mappe/generalproeve.txt" || { cat "$mappe/generalproeve.txt" >&2; fail "generalprøven skrev ikke »$l«"; }
done
gp=$(sed -n 's/^dropdb //p' "$mappe/generalproeve.txt")
[ "$(q "$gp" -c "SELECT concat_ws(',', current_setting('log_min_messages'), current_setting('log_min_error_statement'), current_setting('log_statement'), current_setting('log_min_duration_statement'))")" = 'panic,panic,none,-1' ] \
  || fail "logningen er ikke slået fra på $gp"
som_foer "generalprøven rørte kilden"
echo "OK 4 backup og generalprøve ($gp); restore-fejl i et fremmed skema tåles"
# Samme prøve med en grænse på 1 ms: stopper, og kopien nævnes stadig. Og et dump, hvor en fejl rører private.
script=$co/tools/redaktion-etape1-ddl/koer-blok.zsh
sed -e 's/^GRAENSE_KOPI=700 /GRAENSE_KOPI=1 /' -e 's/^GRAENSE_PROD=1000 /GRAENSE_PROD=1 /' "$rigtig" > "$script"
! cmp -s "$rigtig" "$script" || fail "grænserne blev ikke ændret i kopien af scriptet"
sleep 1
koer 1 'STOP E1_LANGSOM: over 1 ms på kopien: historik_' postgres --generalproeve "$dump"
grep -q '^dropdb e1_gp_' "$mappe/ud-$n.txt" || fail "en stoppet generalprøve nævner ikke sin kopi"
# »COPY failed« nævner kun tabellens navn: findes den i public eller private, stopper prøven også.
fremmed "$lille" eks_vault
q "$lille" -c 'CREATE TABLE public.eks_hemmelig(x int)'
koer 0 'OK backup: ' "$lille" --backup
sleep 1
koer 1 'STOP E1_GP_RESTORE: kopien er ikke hel: data mangler' postgres --generalproeve "$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")"
fremmed "$lille" private
koer 0 'OK backup: ' "$lille" --backup
sleep 1
koer 1 'STOP E1_GP_RESTORE: kopien er ikke hel: en fejl rører' postgres --generalproeve "$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")"
script=$rigtig
echo "OK 5 generalprøven stopper ved en langsom historik og ved en ufuldstændig kopi"

# ---------- Udrulningen: en optaget tabel, en mistet forbindelse, og så den rigtige ----------
hold() { q "$kilde" -c 'BEGIN' -c 'LOCK TABLE public.change_set IN ACCESS SHARE MODE' -c "SELECT pg_sleep($1)" -c 'ROLLBACK' > /dev/null 2>&1 & holder=$!; sleep 1; }
hold 6
koer 1 'FEJL SQLSTATE 55P03' "$kilde" --jeg-mener-det
grep -qF 'STOP E1_RULLET_TILBAGE' "$mappe/ud-$n.txt" || fail "en låst tabel gav ikke E1_RULLET_TILBAGE"
wait "$holder"
som_foer "udrulning mod en låst tabel"
hold 6
( for _ in $(seq 60); do
    [ "$(q postgres -c "SELECT count(pg_terminate_backend(a.pid)) FROM pg_stat_activity a WHERE a.datname = '$kilde' AND a.application_name = 'redaktion-etape1-ddl' AND a.wait_event_type = 'Lock'")" = 0 ] || exit 0
    sleep 0.1
  done ) &
draeber=$!
koer 1 'STOP E1_UDFALD_UKENDT' "$kilde" --jeg-mener-det
wait "$draeber" "$holder"
som_foer "udrulning med mistet forbindelse"
koer 0 'OK udrulning: blokken redaktion-etape1 er i testbase' "$kilde" --jeg-mener-det
cp "$mappe/ud-$n.txt" "$mappe/udrulning.txt"
katalog "$kilde" "$mappe/kat-blok"
koer 1 'FEJL E1_FOER_BLOK_FINDES' "$kilde" --jeg-mener-det
koer 1 'FEJL E1_FOER_BLOK_FINDES' "$kilde" --foer
koer 0 'OK efter: ' "$kilde" --efter
cp "$mappe/ud-$n.txt" "$mappe/efter.txt"
grep -qx 'ANTAL uden_subjekt_ufundet 0' "$mappe/efter.txt" || fail "--efter skrev ikke ANTAL uden_subjekt_ufundet 0"
[ "$(q "$kilde" -c "SELECT string_agg(p.oid::regprocedure::text, ' ' ORDER BY p.oid::regprocedure::text) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
      AND has_function_privilege('service_role', p.oid, 'EXECUTE') AND p.proname IN ('begin_change_set', 'red_historik', 'red_min_handling', 'red_relation_oprindelse',
        'red_placer_sted', 'red_saet_estate', 'red_publicer_udgave', 'red_sammenlaeg_estate', 'red_slet_relation')")" = 'begin_change_set(text,text,text,bigint)' ] \
  || fail "service_role kan kalde andet end begin_change_set efter udrulningen"
# Et sæt uden post og en langsom historik giver BEMÆRK, ikke stop: blokken bliver stående.
script=$co/tools/redaktion-etape1-ddl/koer-blok.zsh
q "$kilde" -c "WITH s AS (INSERT INTO public.change_set(operation) VALUES ('red_slet_oplysning') RETURNING id)
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer) SELECT s.id, 1, 'conclusion', '{\"id\": -999999999}', 'DELETE', '{\"id\": -999999999}' FROM s"
koer 0 'BEMÆRK E1_LANGSOM: over 1 ms: historik_' "$kilde" --efter
grep -qF 'BEMÆRK E1_TAL: ikke 0: uden_subjekt_ufundet 1' "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "et sæt uden post gav ikke E1_TAL"; }
script=$rigtig
echo "OK 6 udrulning: 55P03 og mistet forbindelse ændrer intet; anden kørsel stoppes; --efter er grøn"

# ---------- Tilbagerulningen ----------
q "$kilde" -c 'GRANT EXECUTE ON FUNCTION public.red_slet_relation(bigint) TO service_role'
koer 1 'FEJL REDAKTION_ETAPE1_FORTRYD_SLUT' "$kilde" fortryd-ddl --jeg-mener-det
q "$kilde" -c 'REVOKE EXECUTE ON FUNCTION public.red_slet_relation(bigint) FROM service_role'
katalog "$kilde" "$mappe/nu"
cmp -s "$mappe/kat-blok" "$mappe/nu" || fail "en afvist tilbagerulning ændrede kataloget"
koer 0 'OK fortryd-ddl: ' "$kilde" fortryd-ddl --jeg-mener-det
cp "$mappe/ud-$n.txt" "$mappe/fortryd.txt"
som_foer "efter tilbagerulningen"
koer 1 'FEJL REDAKTION_ETAPE1_FORTRYD_DRIFT' "$kilde" fortryd-ddl --jeg-mener-det
koer 0 'OK foer: ' "$kilde" --foer
som_foer "til sidst"
echo "OK 7 tilbagerulningen giver præcis kildens katalog, ejere og rettigheder; to gange afvises"

echo "Baserne bevares: $kilde, $lille og $(cat "$mappe"/ud-*.txt | sed -n 's/^dropdb //p' | sort -u | tr '\n' ' ')"
echo "OK proev-lokalt ($n kørsler af koer-blok.zsh)"
