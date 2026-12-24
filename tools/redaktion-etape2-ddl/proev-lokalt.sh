#!/usr/bin/env bash
# Redaktion etape 2 (#552): prøver koer-blok.zsh fra ende til anden på en LOKAL, syntetisk base. Aldrig mod prod, en kopi af prod eller
# et rigtigt dump. Fra repo-roden:
#   bash tools/redaktion-etape2-ddl/proev-lokalt.sh <nyt præfiks> <skabelonbase> <ny arbejdsmappe>
# <skabelonbase> er bygget af PROD_SQL og urørt: <præfiks>_b fra tests/sql/test-redaktion-etape2-upgrade.sh.
# Kræver zsh og en lokal superbruger. Alle arvede PG-variabler fjernes først, og serveren skal svare på socketen i /tmp: en tidligere
# øvelse landede på den rigtige server, fordi vinduet havde dens variabler. Derfor er der ingen måde at vælge en anden server på.
#
# Basen <præfiks>_k får den syntetiske historik (tests/sql/maal-historik-syntetisk.sql) og de opdigtede embeder, og alt i den ejes af
# rollen postgres, som ikke er superbruger. Nye funktioner i public får her EXECUTE til anon, authenticated og service_role; i prod
# får kun service_role det (målt 21/12). Blokken og tilbagerulningen skal lukke selv. Basen bevares; scriptet sletter ingen baser.
set -euo pipefail
PROD_SQL=6207b77d     # det commit, hvis SQL er i prod
while IFS= read -r v; do unset "$v"; done < <(compgen -v PG)
export PGHOST=/tmp PSQLRC=/dev/null

navn=${1:?nyt præfiks}
skabelon=${2:?skabelonbase}
mappe=${3:?ny arbejdsmappe}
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
kilde="${navn}_k"
fortryd=docs/runbooks/2026-12-23-redaktion-etape2-ddl-fortryd.sql
ddl=tools/redaktion-etape2-ddl
rigtig=$PWD/$ddl/koer-blok.zsh
script=$rigtig
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
som_ejer() { q "$kilde" -c 'SET ROLE NONE' "$@"; }

# Kører et kald i sin egen procesgruppe og afbryder det, mens psql kører blokken: ctrl-c = SIGINT til gruppen, forbindelse = databasen
# lukker forbindelsen.
cat > "$mappe/afbryd.py" <<'PY'
import os
import signal
import subprocess
import sys
import time

hvad, *kald = sys.argv[1:]
p = subprocess.Popen(kald, start_new_session=True)
finder = "SELECT pid FROM pg_stat_activity WHERE application_name = 'redaktion-etape2-ddl' AND state = 'active' AND query LIKE '%pg_sleep(20)%'"
for _ in range(600):
    pid = subprocess.run(["psql", "-X", "-At", "-d", "postgres", "-c", finder], capture_output=True, text=True).stdout.strip()
    if pid:
        break
    if p.poll() is not None:
        sys.exit("kaldet sluttede, før det kunne afbrydes")
    time.sleep(0.05)
else:
    os.killpg(p.pid, signal.SIGKILL)
    sys.exit("fandt aldrig den sovende transaktion")
if hvad == "ctrl-c":
    os.killpg(p.pid, signal.SIGINT)
else:
    subprocess.run(["psql", "-X", "-q", "-o", os.devnull, "-d", "postgres", "-c", f"SELECT pg_terminate_backend({int(pid)})"], check=True)
sys.exit(p.wait())
PY

# <forventet exit> <forventet tekst i udskriften> <argumenter…>. Hver linje skal have en af de tilladte former. En falsk adgangskode
# ligger i miljøet ved hvert kald og må aldrig komme ud. Er AFBRYD sat, afbrydes kaldet undervejs.
n=0
AFBRYD=''
kanarie=eksempel-adgangskode-4711
koer() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1))
  PGPASSWORD=$kanarie E2_DDL_TEST=1 E2_DDL_PRIVAT_ROD="$mappe/privat" PGDATABASE="$kilde" ${AFBRYD:+python3 -I "$mappe/afbryd.py" "$AFBRYD"} zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, forventede $kode"; }
  grep -qF -- "$tekst" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« skrev ikke »$tekst«"; }
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug)[ :].*|zsh tools/redaktion-etape2-ddl/koer-blok\.zsh --efter)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qi 'eksempel' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen eller miljøet"
}
skrev() { grep -qE -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
sovende() {  # scriptet i kopien af checkoutet, hvor transaktionen sover lige før blokken
  script=$co/$ddl/koer-blok.zsh
  sed 's/^    transaktion udrulning -f /    transaktion udrulning -c "SELECT pg_sleep(20)" -f /' "$rigtig" > "$script"
  if cmp -s "$rigtig" "$script"; then fail "den sovende udgave er ikke ændret"; fi
}
katalog() {
  q "$kilde" -f tests/sql/inspect-catalog-parity.sql > "$1"
  q "$kilde" -c 'SET search_path = pg_catalog' -c "SELECT concat_ws('|', p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid)), p.proowner::regrole,
      (SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE \"C\") FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) x))
    FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.prokind IN ('f', 'p') ORDER BY p.oid::regprocedure::text COLLATE \"C\"" >> "$1"
}
som() { katalog "$mappe/nu"; cmp -s "$mappe/kat-$1" "$mappe/nu" || { diff "$mappe/kat-$1" "$mappe/nu" | head -10 >&2; fail "$2: kataloget er ikke som $1"; }; }
red() {  # <udtryk>: kaldet som redaktør i sin egen transaktion; svaret på stdout
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$kilde" -o /dev/null -c "SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', false)" \
    -c 'SET ROLE authenticated' -c "\\o $mappe/red.svar" -c "SELECT $1" 2> "$mappe/red.fejl" || { cat "$mappe/red.fejl" >&2; return 1; }
  cat "$mappe/red.svar"
}
historik_tid() {  # <mærke>: etape 1's måling af historikkens hastighed; blokken ændrer en af dens funktioner
  psql -X -d "$kilde" -f tools/redaktion-etape1-ddl/maal.sql > "$mappe/historik-$1.txt" 2> "$mappe/historik-$1.fejl" || { tail -3 "$mappe/historik-$1.fejl" >&2; fail "historikmålingen fejlede"; }
  LC_ALL=C awk -v m="$1" '$1=="MAAL" && $2 ~ /^historik_.*_median$/ && $3+0 > h {h=$3+0} END {printf "MAAL hoejeste_historikmedian_%s %s ms\n", m, h}' "$mappe/historik-$1.txt"
}

# ---------- Kilden ----------
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$kilde'")" = 0 ] || fail "$kilde findes; vælg et nyt præfiks"
createdb -T "$skabelon" "$kilde"
psql -X -v ON_ERROR_STOP=1 -d "$kilde" -f tests/sql/maal-historik-syntetisk.sql > "$mappe/last.txt" 2>&1 || { tail -5 "$mappe/last.txt" >&2; fail "den syntetiske last fejlede"; }
q "$kilde" -f tests/sql/fixtures/redaktion-etape2-data.sql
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
  -c 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role' \
  -c "ALTER DATABASE $kilde SET role = 'postgres'"      # fra nu af kører hver ny forbindelse som postgres
[ "$(q "$kilde" -c "SELECT current_user || ' ' || current_setting('is_superuser')")" = 'postgres off' ] || fail "kilden køres ikke som postgres uden superbruger"
q "$kilde" -c 'SET ROLE NONE' -c 'ANALYZE'
red "public.red_tilfoej_ejerforhold(-58901, -58931, 'ejer', '1710-1712', -58941, '12', 'ejede atter Eksempelgård 1710-12')" > /dev/null
katalog "$mappe/kat-foer"
historik_tid foer
echo "OK 1 kilden $kilde ejes af postgres og har historik, embeder og et eget ejerforhold"

# ---------- Argumenter, testflag og SHA ----------
koer 0 'OK toerloeb: '
koer 0 'OK toerloeb fortryd-ddl: ' fortryd-ddl
for a in --jeg-mener '' --help --backup prod; do koer 2 'Brug: ' "$a"; done
koer 2 'Brug: ' --foer --jeg-mener-det
koer 2 'Brug: ' --jeg-mener-det fortryd-ddl
koer 2 'Brug: ' fortryd-ddl --jeg-mener-det igen
testflag() {  # <kode> <variabler og kald…>
  local kode=$1 rc=0 out
  shift
  out=$(env "$@" 2>&1) || rc=$?
  [ "$rc" != 0 ] && grep -qF "STOP $kode" <<<"$out" || { echo "$out" >&2; fail "$kode kom ikke ved: $*"; }
}
# Uden forbindelse: alle fire er tørløb eller stopper på testflaget, før noget læses.
for flag in true 0 ''; do testflag E2_TESTFLAG E2_DDL_TEST=$flag E2_DDL_PRIVAT_ROD="$mappe/privat" zsh "$script"; done
testflag E2_TESTFLAG E2_DDL_PRIVAT_ROD="$mappe/privat" zsh "$script"
test_env=(E2_DDL_TEST=1 E2_DDL_PRIVAT_ROD="$mappe/privat" PGDATABASE="$kilde")
testflag E2_IKKE_LOKAL "${test_env[@]}" PGHOST=localhost zsh "$script" --jeg-mener-det
testflag E2_IKKE_LOKAL "${test_env[@]}" PGHOSTADDR=127.0.0.1 zsh "$script" --jeg-mener-det
testflag E2_IKKE_LOKAL "${test_env[@]}" PGUSER=postgres.xjnvdhajfyrcytatnzos zsh "$script" --jeg-mener-det
# En kopi af checkoutet, hvor én af filerne er ændret, stopper før enhver forbindelse.
co=$mappe/checkout
mkdir -p "$co/$ddl" "$co/tools/redaktion-etape1-ddl" "$co/docs/runbooks"
kopi() { cp db-migrations.sql db-verify.sql "$co/"; cp "$ddl"/*.sql "$ddl/koer-blok.zsh" "$co/$ddl/"; cp tools/redaktion-etape1-ddl/maal.sql "$co/tools/redaktion-etape1-ddl/"; cp "$fortryd" "$co/docs/runbooks/"; }
script=$co/$ddl/koer-blok.zsh
for par in "blok db-migrations.sql END redaktion-etape2" "enheder db-verify.sql END-VERIFY steder-slet" "foer $ddl/foer.sql" "maal $ddl/maal.sql" "historik tools/redaktion-etape1-ddl/maal.sql" "fortryd $fortryd"; do
  read -r hvad fil hvor <<<"$par"
  kopi
  awk -v m="-- $hvor" '(m == "-- " && NR == 2) || $0 == m {print "-- ændret"} {print}' "$fil" > "$co/$fil"
  koer 1 "STOP E2_SHA: $hvad har sha256" --jeg-mener-det
done
kopi
script=$rigtig
som foer "efter prøverne af argumenter og filer"
echo "OK 2 kun de beskrevne argumenter, testflag og filer godtages; TCP og prods navn afvises i testtilstand"

# ---------- Før-målingen: grøn på kilden, og hver afvigelse har sin kode ----------
koer 0 'OK foer_samlet: ' --foer
skrev '^OK forbindelse: testbase, rolle postgres'
skrev '^OK verify_foer: enheden redaktion-etape1 er rød'
skrev '^OK verify_foer: enheden redaktion-etape2 er rød'
[ "$(grep -c '^OK verify_foer: enheden .* er grøn$' "$mappe/ud-$n.txt")" = 4 ] || fail "før-målingen viser ikke fire grønne enheder"
skrev '^ANTAL foertal_ejerforhold_redaktion [1-9]'
afviger() {  # <kode og funktion> <ændring> <tilbage>
  som_ejer -c "$2"
  koer 1 "FEJL $1" --foer
  koer 1 'STOP E2_FOER' --jeg-mener-det
  som_ejer -c "$3"
}
f='public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)'
g='private.historik_handling_regel()'
afviger "E2_FOER_RETTIGHEDER $f" "GRANT EXECUTE ON FUNCTION $f TO anon" "REVOKE EXECUTE ON FUNCTION $f FROM anon"
afviger "E2_FOER_RETTIGHEDER $f" "GRANT EXECUTE ON FUNCTION $f TO service_role" "REVOKE EXECUTE ON FUNCTION $f FROM service_role"
afviger "E2_FOER_INDSTILLINGER $f" "ALTER FUNCTION $f SET work_mem = '8MB'" "ALTER FUNCTION $f RESET work_mem"
afviger "E2_FOER_EJER $f" "ALTER FUNCTION $f OWNER TO SESSION_USER" "ALTER FUNCTION $f OWNER TO postgres"
afviger "E2_FOER_MANGLER $g" "ALTER FUNCTION $g RENAME TO historik_handling_regel_vaek" "ALTER FUNCTION private.historik_handling_regel_vaek() RENAME TO historik_handling_regel"
afviger "E2_FOER_MD5 $g" \
  "DO \$m\$ BEGIN EXECUTE regexp_replace(pg_get_functiondef('$g'::regprocedure), '\\\$function\\\$\\s*\$', E'\\n-- ændret\\n\$function\$'); END \$m\$" \
  "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('$g'::regprocedure), E'\\n-- ændret\\n\$function\$', '\$function\$'); END \$m\$"
afviger 'E2_FOER_BLOK_DELVIS: 1 af' "CREATE FUNCTION public.red_ret_embede(bigint,text,text,boolean,jsonb) RETURNS void LANGUAGE sql AS ''" 'DROP FUNCTION public.red_ret_embede(bigint,text,text,boolean,jsonb)'
afviger "E2_FOER_FLERE_FORMER $f" "CREATE FUNCTION public.red_edit_oplysning(bigint) RETURNS void LANGUAGE sql AS ''" 'DROP FUNCTION public.red_edit_oplysning(bigint)'
# Funktioner, blokken ikke rører, men som enheden redaktion-etape1 kræver bagefter.
h='private.historik_navn(text,bigint)'
afviger "E2_FOER_MD5 $h" \
  "DO \$m\$ BEGIN EXECUTE regexp_replace(pg_get_functiondef('$h'::regprocedure), '\\\$function\\\$\\s*\$', E'\\n-- ændret\\n\$function\$'); END \$m\$" \
  "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('$h'::regprocedure), E'\\n-- ændret\\n\$function\$', '\$function\$'); END \$m\$"
afviger 'E2_FOER_HISTORIK_ANTAL: 13' "CREATE FUNCTION private.historik_ekstra() RETURNS int LANGUAGE sql AS 'SELECT 1'" 'DROP FUNCTION private.historik_ekstra()'
# Noget, kun enheden ser: rød af en anden grund end den ventede.
som_ejer -c 'ALTER INDEX public.ix_change_set_handling_noegle RENAME TO eks_ix'
koer 1 'FEJL E2_FOER_GRUND: enheden redaktion-etape1' --foer
skrev '^FEJL VERIFY_FAILED: redaktion-etape1 — indekset ix_change_set_handling_noegle mangler'
koer 1 'STOP E2_FOER' --jeg-mener-det
som_ejer -c 'ALTER INDEX public.eks_ix RENAME TO ix_change_set_handling_noegle'
som foer "efter prøverne af før-målingen"
echo "OK 3 før-målingen viser to røde og fire grønne enheder; elleve afvigelser stopper både --foer og --jeg-mener-det med deres kode"

# ---------- Udrulningen: afbrudt, mistet forbindelse, rød enhed, og så den rigtige ----------
sovende
AFBRYD=ctrl-c; koer 1 'STOP E2_UDFALD_UKENDT: afbrudt under udrulning. UDFALD UKENDT — kør --foer' --jeg-mener-det
som foer "udrulning afbrudt med Ctrl-C"
AFBRYD=forbindelse; koer 1 'STOP E2_UDFALD_UKENDT: forbindelsen gik tabt under udrulning' --jeg-mener-det
som foer "udrulning med mistet forbindelse"
AFBRYD=''; script=$rigtig
# En overbelastet red_*-funktion, som først enheden efter blokken ser, ruller blokken tilbage.
som_ejer -c "CREATE FUNCTION public.red_tilfoej_embede(bigint) RETURNS void LANGUAGE sql AS ''"
koer 1 'FEJL VERIFY_FAILED: redaktion-etape2' --jeg-mener-det
skrev '^STOP E2_RULLET_TILBAGE'
som_ejer -c 'DROP FUNCTION public.red_tilfoej_embede(bigint)'
som foer "udrulning med rød verify-enhed"
koer 0 'OK udrulning: blokken redaktion-etape2 er i testbase, og alle 6 verify-enheder er grønne' --jeg-mener-det
cp "$mappe/ud-$n.txt" "$mappe/udrulning.txt"
grep '^MAAL ' "$mappe/udrulning.txt"
! grep -q '^ANTAL laas_' "$mappe/udrulning.txt" || fail "blokken låser en tabel til COMMIT"
tal_af() { sed -n "s/^ANTAL $1_//p" "$mappe/udrulning.txt"; }
[ -n "$(tal_af foer)" ] && [ "$(tal_af foer)" = "$(tal_af efter)" ] || fail "før- og eftertallene er ikke ens"
gemt=$(sed -n 's/^OK backup: .* ligger i //p' "$mappe/udrulning.txt")
[ -n "$(find "$gemt" -perm 600)" ] && [ "$(grep -c '^-- .* · ejer postgres · proacl ' "$gemt")" = 4 ] || fail "de fire funktioner er ikke gemt med ejer og rettigheder i en fil, der er 0600"
katalog "$mappe/kat-blok"
if cmp -s "$mappe/kat-foer" "$mappe/kat-blok"; then fail "udrulningen ændrede ikke kataloget"; fi
koer 1 'FEJL E2_FOER_BLOK_FINDES' --jeg-mener-det
koer 1 'FEJL E2_FOER_BLOK_FINDES' --foer
koer 0 'OK efter: ' --efter
[ "$(grep -c '^OK verify: enheden .* er grøn$' "$mappe/ud-$n.txt")" = 6 ] || fail "--efter viser ikke seks grønne enheder"
skrev '^MAAL historik_person_side1_median '
skrev '^(OK historik: |BEMÆRK E2_LANGSOM: over 1000 ms)'
# En langsom historik er en bemærkning, ikke et stop.
script=$co/$ddl/koer-blok.zsh
sed 's/^GRAENSE_PROD=1000 /GRAENSE_PROD=1 /' "$rigtig" > "$script"
if cmp -s "$rigtig" "$script"; then fail "grænsen er ikke ændret i kopien"; fi
koer 0 'BEMÆRK E2_LANGSOM: over 1 ms: historik_' --efter
skrev '^OK efter: '
script=$rigtig
historik_tid efter
echo "OK 4 udrulning: Ctrl-C, mistet forbindelse og rød verify-enhed ændrer intet; seks enheder er grønne bagefter; anden kørsel stoppes"

# ---------- Tilbagerulningen ----------
forventet() { q "$kilde" -c "SELECT quote_literal(jsonb_build_object('rolle', r.rolle, 'periode_raw', r.periode_raw, 'period_type', r.period_type, 'valgt_assertion_id', c.valgt_assertion_id))
  FROM relation r JOIN conclusion c ON c.target_type = 'relation' AND c.target_id = r.id WHERE r.id = $1"; }
eget=$(red "public.red_tilfoej_embede(-58901, -58922, 'Kammerjunker', '1720', false, -58941, '12', 'Kammerjunker 1720')")
red "public.red_ret_embede(-58951, 'Oberst', '1705', false, $(forventet -58951))" > /dev/null
red "public.red_edit_oplysning(-58973, '1754', '1754', 'Eksempelbrev', NULL, NULL, NULL, '1754-01-01', '1754-12-31', 'exact', true)" > /dev/null
koer 1 'FEJL REDAKTION_ETAPE2_FORTRYD_EMBEDER: 1 embeder' fortryd-ddl --jeg-mener-det
skrev '^STOP E2_RULLET_TILBAGE'
som blok "tilbagerulning med et eget embede"
red "public.red_slet_relation($eget)" > /dev/null
koer 0 'OK efter: ' --efter
skrev '^ANTAL eftertal_saet_ret_embede 1$'; skrev '^ANTAL eftertal_saet_erstat_egen 1$'; skrev '^ANTAL eftertal_saet_fjernet_embede 1$'
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
skrev '^BEMÆRK E2_UDEN_FORTRYD: 2 gemte rettelser'; skrev '^BEMÆRK E2_FJERNEDE_EMBEDER: 1 fjernede embeder'
som foer "efter tilbagerulningen"
koer 1 'FEJL REDAKTION_ETAPE2_FORTRYD_DRIFT' fortryd-ddl --jeg-mener-det
koer 0 'OK foer_samlet: ' --foer
koer 0 'OK udrulning: ' --jeg-mener-det
som blok "blokken efter tilbagerulningen"
koer 0 'OK efter: ' --efter
echo "OK 5 tilbagerulningen stopper ved et eget embede, giver ellers præcis kildens katalog, ejere og rettigheder, og blokken kan lægges på igen"

if grep -rlF "$kanarie" "$mappe"/ud-*.txt "$mappe/privat" > "$mappe/fund"; then cat "$mappe/fund" >&2; fail "adgangskoden fra miljøet står i en udskrift"; fi
echo "OK 6 adgangskoden fra miljøet står hverken på skærmen eller i filerne"
echo "Basen bevares: $kilde (nu med blokken). Prøvet mod $PROD_SQL"
echo "OK proev-lokalt ($n kørsler af koer-blok.zsh)"
