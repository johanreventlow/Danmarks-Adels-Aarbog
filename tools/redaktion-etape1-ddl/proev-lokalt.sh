#!/usr/bin/env bash
# Redaktion etape 1, PR 2 (#552): prøver koer-blok.zsh fra ende til anden på LOKALE, syntetiske baser. Aldrig mod prod, en kopi af
# prod eller et rigtigt dump. Fra repo-roden:
#   bash tools/redaktion-etape1-ddl/proev-lokalt.sh <præfiks> <skabelonbase> <arbejdsmappe>
# <skabelonbase> er bygget af a76db943 og urørt, fx <præfiks>_b fra tests/sql/test-redaktion-etape1-upgrade.sh.
# <arbejdsmappe> er en ny mappe til udskrifter og det syntetiske dump. Kræver zsh og en lokal superbruger over unix-socket.
#
# Kilden <præfiks>_k får den syntetiske historik (6.000 sæt), og alt i den ejes af rollen postgres, som ikke er superbruger, og som
# giver service_role EXECUTE på nye funktioner i public. Så står rettighederne som i prod (målt 21/12), også på begin_change_set.
# Baserne bevares: <præfiks>_k, <præfiks>_l og generalprøvernes e1_gptest_<UTC> (navnene skrives ud). Scriptet sletter ingen baser.
# Køres det igen med samme præfiks, genbruges de to første. En rigtig prod-kopi hedder e1_gp_<UTC>.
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

# Kører et kald i sin egen procesgruppe og afbryder det, når en proces i gruppen svarer til <mønster>:
#   ctrl-c = SIGINT til hele gruppen (som i Terminal), restore = SIGTERM kun til pg_restore, forbindelse = databasen lukker forbindelsen
cat > "$mappe/afbryd.py" <<'PY'
import os
import signal
import subprocess
import sys
import time

hvad, moenster, *kald = sys.argv[1:]
p = subprocess.Popen(kald, start_new_session=True)
for _ in range(1200):
    ids = subprocess.run(["pgrep", "-g", str(p.pid), "-f", moenster], capture_output=True, text=True).stdout.split()
    if ids:
        break
    if p.poll() is not None:
        sys.exit("kaldet sluttede, før det kunne afbrydes")
    time.sleep(0.02)
if hvad == "restore":
    os.kill(int(ids[0]), signal.SIGTERM)
else:
    time.sleep(0.1 if "restore" in moenster else 1.5)
    if hvad == "ctrl-c":
        os.killpg(p.pid, signal.SIGINT)
    else:
        subprocess.run(["psql", "-X", "-q", "-o", "/dev/null", "-d", "postgres", "-c", "SELECT pg_terminate_backend(pid) FROM pg_stat_activity"
                        " WHERE application_name = 'redaktion-etape1-ddl' AND state = 'active' AND query LIKE '%pg_sleep(20)%'"], check=True)
sys.exit(p.wait())
PY

# <forventet exit> <forventet tekst i udskriften> <base> <argumenter…>. Hver linje skal have en af de tilladte former.
# Er AFBRYD sat (<hvad> <mønster>), afbrydes kaldet undervejs.
n=0
AFBRYD=()
koer() {
  local kode=$1 tekst=$2 db=$3 rc=0
  shift 3
  n=$((n + 1))
  E1_DDL_TEST=1 E1_DDL_PRIVAT_ROD="$mappe/privat" PGDATABASE="$db" ${AFBRYD[@]+python3 -I "$mappe/afbryd.py" "${AFBRYD[@]}"} zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, forventede $kode"; }
  grep -qF -- "$tekst" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« skrev ikke »$tekst«"; }
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|HUSK|Brug)[ :].*|Næste:|zsh tools/redaktion-etape1-ddl/koer-blok\.zsh --.*|dropdb e1_gptest_[0-9]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qi 'eksempel' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen"
}
# En generalprøve, der stopper: siger, at prod ikke er rørt, nævner kopien og viser aldrig videre til en kommando mod prod.
gp_stop() {  # <forventet exit> <forventet tekst> <dumpfil>
  sleep 1
  koer "$1" "$2" postgres --generalproeve "$3"
  grep -qF 'STOP generalproeve: prod er ikke rørt. Udrul IKKE. Vis linjerne, og slet kopien' "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "den stoppede generalprøve siger ikke, at prod er urørt"; }
  tail -1 "$mappe/ud-$n.txt" | grep -q '^dropdb e1_gptest_' || { cat "$mappe/ud-$n.txt" >&2; fail "den stoppede generalprøve slutter ikke med kopiens navn"; }
  ! grep -qE -- '--foer|--efter|--jeg-mener-det|UDFALD UKENDT|OK generalproeve' "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "den stoppede generalprøve viser videre til prod"; }
}
variant() {  # <sed-argumenter…>: scriptet i kopien af checkoutet, hvor hvert udtryk skal have ændret noget
  local foer; script=$co/tools/redaktion-etape1-ddl/koer-blok.zsh
  cp "$rigtig" "$script"
  for udtryk in "$@"; do
    foer=$(shasum "$script"); sed -i '' -E -e "$udtryk" "$script"
    [ "$foer" != "$(shasum "$script")" ] || fail "»$udtryk« ændrede ikke scriptet"
  done
}
sov_i_blok='s/^(  transaktion \$1 -f \$T\/foer\.sql) /\1 -c "SELECT pg_sleep(20)" /'
sov_i_maal='s/psql -X (-f \$T\/maal\.sql)/psql -X -c "SELECT pg_sleep(20)" \1/'
katalog() {
  q "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"
  q "$1" -c 'SET search_path = pg_catalog' -c "SELECT concat_ws('|', p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid)), p.proowner::regrole,
      (SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE \"C\") FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) x))
    FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.prokind IN ('f', 'p') ORDER BY p.oid::regprocedure::text COLLATE \"C\"" >> "$2"
}
som_foer() { katalog "$kilde" "$mappe/nu"; cmp -s "$mappe/kat-foer" "$mappe/nu" || { diff "$mappe/kat-foer" "$mappe/nu" | head -10 >&2; fail "$1: kataloget er ændret"; }; }

# ---------- Kilden ----------
awk '$0=="-- BEGIN redaktion-etape1" {p=1} p {print} $0=="-- END redaktion-etape1" {p=0}' db-migrations.sql > "$blok"
# Fejl som dem, et Supabase-dump giver: data og et indeks i et fremmed skema, som ikke kan indlæses i en anden base.
fremmed() {  # <base> <skema>: en tabel, hvis CHECK og indeks kun virker i basen selv
  [ "$2" = private ] || q "$1" -c "CREATE SCHEMA $2"
  q "$1" \
    -c "CREATE FUNCTION $2.eks_kun_her(int) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS \$f\$ BEGIN IF current_database() <> '$1' THEN RAISE EXCEPTION 'kun her'; END IF; RETURN true; END \$f\$" \
    -c "CREATE TABLE $2.eks_hemmelig(x int CHECK ($2.eks_kun_her(x)))" -c "INSERT INTO $2.eks_hemmelig VALUES (1)" \
    -c "CREATE TABLE $2.eks_uden_data(x int)" -c "INSERT INTO $2.eks_uden_data VALUES (1)" -c "CREATE INDEX eks_ix ON $2.eks_uden_data($2.eks_kun_her(x))"
}
# Det, prøverne lægger i de to baser, fjernes igen, så næste kørsel med samme præfiks kan bruge dem.
nulstil() {
  q "$lille" -c 'SET client_min_messages = warning' -c 'DROP SCHEMA IF EXISTS eks_vault CASCADE' -c 'DROP TABLE IF EXISTS public.eks_hemmelig, private.eks_hemmelig, private.eks_uden_data' \
    -c 'DROP FUNCTION IF EXISTS private.eks_kun_her(int)' -c "REVOKE EXECUTE ON FUNCTION $begin_cs FROM service_role"
  q "$kilde" -c 'SET ROLE NONE' -c "DELETE FROM public.change_event WHERE row_pk = '{\"id\": -999999999}'" -c "DELETE FROM public.change_set s WHERE s.operation = 'red_slet_oplysning'
    AND s.subjekt_id IS NULL AND NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.change_set_id = s.id)"
}
begin_cs='public.begin_change_set(text,text,text,bigint)'
if [ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname IN ('$kilde', '$lille')")" = 2 ]; then
  echo "Bruger $kilde og $lille fra en tidligere kørsel"
else
  createdb -T "$skabelon" "$lille"
  createdb -T "$skabelon" "$kilde"
  # Den syntetiske last kalder blokkens funktioner; blokken lægges på til lasten og rulles tilbage igen.
  psql -X -1 -q -v ON_ERROR_STOP=1 -d "$kilde" -f "$blok" > /dev/null
  psql -X -v ON_ERROR_STOP=1 -d "$kilde" -f tests/sql/maal-historik-syntetisk.sql > "$mappe/last.txt" 2>&1 || { tail -5 "$mappe/last.txt" >&2; fail "den syntetiske last fejlede"; }
  psql -X -1 -q -v ON_ERROR_STOP=1 -d "$kilde" -f "$fortryd" > "$mappe/last-fortryd.txt" 2>&1 || fail "tilbagerulningen efter lasten fejlede"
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
  fremmed "$kilde" eks_vault
  q "$kilde" -c 'ALTER SCHEMA eks_vault OWNER TO postgres' -c 'GRANT ALL ON ALL TABLES IN SCHEMA eks_vault TO postgres'
  # Fra nu af kører hver ny forbindelse til kilden som postgres.
  q "$kilde" -c "ALTER DATABASE $kilde SET role = 'postgres'"
fi
nulstil
[ "$(q "$kilde" -c "SELECT current_user || ' ' || current_setting('is_superuser')")" = 'postgres off' ] || fail "kilden køres ikke som postgres uden superbruger"
katalog "$kilde" "$mappe/kat-foer"
echo "OK 1 kilden $kilde ejes af postgres, med prods standardret og historik"

# ---------- Argumenter, testflag og SHA ----------
# En base, hvor service_role ikke har begin_change_set, er ikke prods: koden siger det. Bagefter får den lille base rettigheden.
koer 1 'FEJL E1_FOER_SERVICE_ROLE public.begin_change_set(text,text,text,bigint) kan ikke kaldes af service_role' "$lille" --foer
q "$lille" -c "GRANT EXECUTE ON FUNCTION $begin_cs TO service_role"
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
grep -qF 'BEMÆRK E1_INGEN_BACKUP' "$mappe/ud-$n.txt" || fail "før-målingen siger ikke, at der mangler en backup"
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
koer 0 "OK backup_passer: der er ikke gemt noget siden $(basename "$dump")" "$kilde" --foer
sed -i '' 's/^ANTAL change_set 6000$/ANTAL change_set 5999/' "$dump.antal"
koer 0 "BEMÆRK E1_NYE_DATA: der er gemt noget siden $(basename "$dump")" "$kilde" --foer
sed -i '' 's/^ANTAL change_set 5999$/ANTAL change_set 6000/' "$dump.antal"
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
# Samme prøve, hvor alle tre grænser er brudt: hver har sin linje.
variant 's/^GRAENSE_KOPI=700 /GRAENSE_KOPI=1 /' 's/^GRAENSE_BLOK=1000 /GRAENSE_BLOK=1 /' \
  's/^(  transaktion \$1 -f \$T\/foer\.sql) /\1 -c "LOCK TABLE public.person IN SHARE MODE" /'
gp_stop 1 'STOP E1_LANGSOM: over 1 ms på kopien: historik_' "$dump"
grep -qE '^STOP E1_BLOK_LANGSOM: blokken tog over 1 ms på kopien: [0-9.]+ ms' "$mappe/ud-$n.txt" || fail "en langsom blok gav ikke E1_BLOK_LANGSOM"
grep -qE '^STOP E1_LAASE: .*: laas_ShareLock_person *$' "$mappe/ud-$n.txt" || fail "en låst tabel mere gav ikke E1_LAASE"

# Afbrudt med Ctrl-C under restore, under blokken og under målingen; et dræbt pg_restore; en lukket forbindelse; en manglende
# OK-linje. Alle på et lille dump, og alle skal nævne kopien og holde projektejeren væk fra prod.
koer 0 'OK backup: ' "$lille" --backup
smaa=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
script=$rigtig
AFBRYD=(ctrl-c 'pg_restore --no-owner'); gp_stop 130 'OK kopi_navn: e1_gptest_' "$smaa"
! grep -q '^OK kopi: ' "$mappe/ud-$n.txt" || fail "restore nåede at blive færdig, før den blev afbrudt"
AFBRYD=(restore 'pg_restore --no-owner'); gp_stop 1 'STOP E1_GP_RESTORE: kopien er ikke hel: pg_restore nåede ikke til ende' "$smaa"
variant "$sov_i_blok"
AFBRYD=(ctrl-c 'blok[.]sql'); gp_stop 1 'STOP E1_UDFALD_UKENDT: afbrudt under gp-blok. Det gælder kun kopien' "$smaa"
AFBRYD=(forbindelse 'blok[.]sql'); gp_stop 1 'STOP E1_UDFALD_UKENDT: forbindelsen gik tabt under gp-blok. Det gælder kun kopien' "$smaa"
variant "$sov_i_maal"
AFBRYD=(ctrl-c 'maal[.]sql'); gp_stop 130 'OK verify: ' "$smaa"
AFBRYD=()
variant "s/grep -qF 'OK: redaktion-etape1 — ' (\\\$UD)/grep -qF 'findes ikke' \\1/"
gp_stop 1 "STOP E1_OK_MANGLER: verify-enhedens OK-linje mangler i gp-blok. Det gælder kun kopien" "$smaa"
# En backup, der går i stykker, må ikke kunne forveksles med en hel.
printf '#!/bin/sh\nprintf halv > "$3"\nexit 1\n' > "$mappe/halv_dump"; chmod 700 "$mappe/halv_dump"
variant "s|^    pg_dump -Fc|    $mappe/halv_dump -Fc|"
sleep 1
koer 1 'STOP E1_BACKUP: pg_dump fejlede' "$lille" --backup
halv=$(sed -n 's/^HUSK: backuppen blev ikke færdig. Den halve fil hedder nu \(.*[.]ufuldstaendig\) og kan .*/\1/p' "$mappe/ud-$n.txt")
[ -f "$halv" ] && [ ! -e "${halv%.ufuldstaendig}" ] || fail "den halve backup blev ikke omdøbt"
script=$rigtig

# »COPY failed« nævner kun tabellens navn: findes den i public eller private, stopper prøven også.
fremmed "$lille" eks_vault
q "$lille" -c 'CREATE TABLE public.eks_hemmelig(x int)'
sleep 1
koer 0 'OK backup: ' "$lille" --backup
gp_stop 1 'STOP E1_GP_RESTORE: kopien er ikke hel: data mangler' "$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")"
fremmed "$lille" private
sleep 1
koer 0 'OK backup: ' "$lille" --backup
gp_stop 1 'STOP E1_GP_RESTORE: kopien er ikke hel: en fejl rører' "$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")"
echo "OK 5 generalprøven stopper ved langsom historik, langsom blok, ekstra lås, ufuldstændig kopi og afbrydelse, nævner altid kopien og viser aldrig videre til prod"

# ---------- Udrulningen: en optaget tabel, en mistet forbindelse, og så den rigtige ----------
hold() { q "$kilde" -c 'BEGIN' -c "LOCK TABLE public.change_set IN ${2:-ACCESS SHARE} MODE" -c "SELECT pg_sleep($1)" -c 'ROLLBACK' > /dev/null 2>&1 & holder=$!; sleep 1; }
hold 5 'ACCESS EXCLUSIVE'
koer 1 'FEJL SQLSTATE 55P03' "$kilde" --foer
grep -qF 'STOP E1_FOER' "$mappe/ud-$n.txt" || fail "en optaget tabel gav ikke E1_FOER"
wait "$holder"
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
grep -qF 'kør --foer, før noget køres igen' "$mappe/ud-$n.txt" || fail "et ukendt udfald i udrulningen viser ikke til --foer"
som_foer "udrulning med mistet forbindelse"
variant "$sov_i_blok"
AFBRYD=(ctrl-c 'blok[.]sql'); koer 1 'STOP E1_UDFALD_UKENDT: afbrudt under udrulning. UDFALD UKENDT — kør --foer' "$kilde" --jeg-mener-det
AFBRYD=(); script=$rigtig
som_foer "udrulning afbrudt med Ctrl-C"
# En rød verify-enhed ruller hele blokken tilbage: her en funktion for meget i private.historik_*.
q "$kilde" -c 'CREATE FUNCTION private.historik_ekstra() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$'
koer 1 'FEJL VERIFY_FAILED: redaktion-etape1' "$kilde" --jeg-mener-det
grep -qF 'STOP E1_RULLET_TILBAGE' "$mappe/ud-$n.txt" || fail "en rød verify-enhed gav ikke E1_RULLET_TILBAGE"
[ "$(q "$kilde" -c "SELECT count(*) FROM information_schema.columns WHERE table_name = 'change_set' AND column_name = 'handling_noegle'")" = 0 ] || fail "kolonnen findes efter en rød verify-enhed"
q "$kilde" -c 'DROP FUNCTION private.historik_ekstra()'
som_foer "udrulning med rød verify-enhed"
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
variant 's/^GRAENSE_PROD=1000 /GRAENSE_PROD=1 /'
q "$kilde" -c "WITH s AS (INSERT INTO public.change_set(operation) VALUES ('red_slet_oplysning') RETURNING id)
  INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer) SELECT s.id, 1, 'conclusion', '{\"id\": -999999999}', 'DELETE', '{\"id\": -999999999}' FROM s"
koer 0 'BEMÆRK E1_LANGSOM: over 1 ms: historik_' "$kilde" --efter
grep -qF 'BEMÆRK E1_TAL: ikke 0: uden_subjekt_ufundet 1' "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "et sæt uden post gav ikke E1_TAL"; }
script=$rigtig
echo "OK 6 udrulning: 55P03, mistet forbindelse, Ctrl-C og rød verify-enhed ændrer intet; anden kørsel stoppes; --efter er grøn"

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
nulstil
echo "OK 7 tilbagerulningen giver præcis kildens katalog, ejere og rettigheder; to gange afvises"

echo "Baserne bevares: $kilde, $lille og $(cat "$mappe"/ud-*.txt | sed -n 's/^dropdb //p' | sort -u | tr '\n' ' ')"
echo "OK proev-lokalt ($n kørsler af koer-blok.zsh)"
