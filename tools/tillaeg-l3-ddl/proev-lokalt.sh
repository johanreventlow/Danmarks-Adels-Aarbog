#!/usr/bin/env bash
# Prøver tools/tillaeg-l3-ddl/koer-blok.zsh fra ende til anden på LOKALE baser med opdigtede data. Aldrig mod prod, en kopi af prod eller et rigtigt dump.
# Fra repo-roden:
#   bash tools/tillaeg-l3-ddl/proev-lokalt.sh <nyt præfiks> <ny arbejdsmappe>
# Kræver zsh og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe). Baserne bygges af prods SQL (PROD_SQL i
# tests/sql/test-tillaeg-l3-upgrade.sh). <præfiks>_p ligner prod: db-migrations.sql er kørt. <præfiks>_s er bygget af schema.sql og db-rls.sql alene.
# <præfiks>_b er til reglerne i brug.
# Baserne og generalprøvens kopier (<præfiks>_p_gp_<stempel>) bevares; prøven sletter ingen baser.
set -euo pipefail
navn=${1:?nyt præfiks}
mappe=${2:?ny arbejdsmappe}
fail() { echo "PROEV_FEJL: $1" >&2; exit 1; }
[[ "$navn" =~ ^[a-z][a-z0-9_]{0,30}$ ]] || fail "ugyldigt præfiks"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=../../tests/sql/import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe socket
export PSQLRC=/dev/null
lokal_server postgres
[ ! -e "$mappe" ] || fail "$mappe findes allerede"
mkdir -p "$mappe"
mappe=$(cd "$mappe" && pwd)
ddl=tools/tillaeg-l3-ddl
base="${navn}_p"
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }

# Stand-in for kraev-frisk; den rigtige nås aldrig i testtilstand. Hjemmemappen er tom, så en svigtende vagt stadig ikke kan nå prod.
printf '#!/bin/sh\n[ "$1" = kraev-frisk ] && [ ! -e "%s/gammel-kopi" ]\n' "$mappe" > "$mappe/kraev.sh"
chmod +x "$mappe/kraev.sh"
mkdir "$mappe/hjem"

# koer <ventet exit> <ventet tekst> <argumenter…>. Hver linje skal have en af de tilladte former. En falsk adgangskode ligger i miljøet og må
# aldrig komme ud, og teksterne i basen heller ikke.
n=0; script=$PWD/$ddl/koer-blok.zsh; miljoe=()
koer() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1))
  env HOME="$mappe/hjem" PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" L3_DDL_TEST=1 L3_DDL_PRIVAT_ROD="$mappe/privat" L3_DDL_KRAEV="$mappe/kraev.sh" \
    env ${miljoe[@]+"${miljoe[@]}"} zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/tillaeg-l3-ddl/koer-blok\.zsh .*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$*« skrev en linje uden for de tilladte former"
  fi
  ! grep -qE 'falsk-adgangskode|Fixture binding|1\. jan 1800|Opdigtet' "$mappe/ud-$n.txt" || fail "»$*« skrev data fra basen eller miljøet"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E "$1" "$mappe/ud-$n.txt" | sed 's/^/    /'; }
# Det samme, som generalprøven sammenligner, og regelrækkerne.
katalog() {
  q "$1" -f tools/tillaeg-kerne-ddl/katalog.sql -c "SELECT to_jsonb(r) - 'created_at' FROM private.interpretation_promotion_rule r ORDER BY rule_key, rule_version" \
    -c "SELECT to_jsonb(r) - 'created_at' FROM private.interpretation_promotion_rule_line r ORDER BY rule_key" > "$2"
  [ "$(wc -l < "$2")" -gt 3000 ] || fail "kataloget er tomt"
}
ens() {  # <facit> <hvad>
  katalog "$base" "$mappe/nu"
  cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | cut -c1-200 | head -10 >&2 || true; fail "$2: kataloget er ændret"; }
}
psql_ned() {  # <base> <fil> <ventet kode>: filen skal stoppe med koden, og intet må være ændret
  local out
  if out=$(q "$1" -1 -f "$2" 2>&1); then fail "$2 stoppede ikke på $1, ventede $3"; fi
  grep -qF "$3" <<< "$out" || { tail -5 <<< "$out" >&2; fail "$2 stoppede af en anden grund end $3"; }
}

# ---------- Baserne ----------
prod=$(sed -nE 's/^PROD_SQL=([0-9a-f]{40}).*/\1/p' tests/sql/test-tillaeg-l3-upgrade.sh)
for fil in schema.sql db-migrations.sql db-rls.sql; do git show "$prod:$fil" > "$mappe/prod-$fil" || fail "$fil mangler ved PROD_SQL"; done
byg() {  # <base> <prods filer i rækkefølge>
  local b=$1 f; shift
  local filer=(); for f; do filer+=(-f "$mappe/prod-$f"); done
  [ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname = '$b'")" = 0 ] || fail "$b findes; vælg et nyt præfiks"
  createdb "$b"
  q "$b" -f tests/sql/evidence-promotion-bootstrap.sql "${filer[@]}" -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT \
    > "$mappe/byg-$b.log" 2>&1 || { tail -5 "$mappe/byg-$b.log" >&2; fail "$b kunne ikke bygges"; }
}
byg "$base" schema.sql db-migrations.sql db-rls.sql
byg "${navn}_s" schema.sql db-rls.sql
# Opdigtede bindinger med konklusioner, så læseren har noget at svare på. Fixturens ene binding til en regelversion, der ikke findes, kan et dump ikke bære.
q "$base" -c 'BEGIN' -f tests/sql/fixtures/binding-gaeldende.sql -c 'SET LOCAL session_replication_role = replica' \
  -c "INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact', -7490000-g, -7490000-g, 'afklaret' FROM generate_series(1,4000) g" \
  -c "DELETE FROM private.interpretation_promotion WHERE rule_version = 99" \
  -c COMMIT > "$mappe/data.log" 2>&1 || { tail -5 "$mappe/data.log" >&2; fail "testdata kunne ikke lægges ind"; }
q "$base" -c 'VACUUM ANALYZE'
katalog "$base" "$mappe/kat-foer"
katalog "${navn}_s" "$mappe/kat-foer-s"

# En kopi af scriptet og dets filer, som prøven må ændre i. Summerne rettes, så det er vagten bagefter, der prøves, ikke SHA-kontrollen.
co=$mappe/checkout
kopi() {
  mkdir -p "$co/$ddl" "$co/tools/tillaeg-kerne-ddl"
  cp db-migrations.sql db-verify.sql "$co/"; cp "$ddl"/* "$co/$ddl/"; cp tools/tillaeg-kerne-ddl/{maal-tillaeg-binding,katalog}.sql "$co/tools/tillaeg-kerne-ddl/"
  script=$co/$ddl/koer-blok.zsh
}
blok_med() {  # <sql>: sætningen lige efter mærket, altså under låsen
  kopi
  awk -v s="$1" '{print} /^-- BEGIN tillaeg-l3$/ {p=1} p && /^-- Herfra låses der\.$/ {print s; p=0}' db-migrations.sql > "$co/db-migrations.sql"
  local sum
  sum=$(awk '$0=="-- BEGIN tillaeg-l3" {p=1} p {print} $0=="-- END tillaeg-l3" {p=0}' "$co/db-migrations.sql" | shasum -a 256 | cut -d' ' -f1)
  sed "s/^SHA_BLOK=.*/SHA_BLOK=$sum/" "$ddl/koer-blok.zsh" > "$script"
  ! cmp -s "$ddl/koer-blok.zsh" "$script" || fail "kopien af scriptet er ikke ændret"
}
rigtig() { script=$PWD/$ddl/koer-blok.zsh; }

# ---------- 1. Før enhver forbindelse ----------
python3 $ddl/byg.py --tjek > "$mappe/byg-tjek.txt" || fail "byg.py --tjek er rød"
koer 0 'OK toerloeb: '
koer 0 'OK toerloeb fortryd-ddl: ' fortryd-ddl
koer 2 'Brug: ' --ukendt
koer 2 'Brug: ' --jeg-mener-det fortryd-ddl
koer 2 'Brug: ' --generalproeve
miljoe=(L3_DDL_TEST=0); koer 2 'STOP L3_TESTFLAG' --foer
miljoe=(-u L3_DDL_TEST); koer 2 'STOP L3_TESTFLAG' --foer
miljoe=(PGHOST=localhost); koer 1 'STOP L3_IKKE_LOKAL' --foer
miljoe=(PGUSER=postgres.xjnvdhajfyrcytatnzos); koer 1 'STOP L3_IKKE_LOKAL' --foer
miljoe=(-u L3_DDL_TEST -u L3_DDL_PRIVAT_ROD -u L3_DDL_KRAEV PGHOST=127.0.0.1); koer 1 'STOP L3_IKKE_LOKAL' --generalproeve "$mappe/findes-ikke"
miljoe=()
touch "$mappe/gammel-kopi"
koer 1 'STOP L3_INGEN_FRISK_KOPI' --jeg-mener-det
koer 1 'STOP L3_INGEN_FRISK_KOPI' fortryd-ddl --jeg-mener-det
mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
kopi
for fil in foer.sql fortryd.sql; do echo '-- ændret' >> "$co/$ddl/$fil"; koer 1 "STOP L3_SHA: ${fil%.sql}" ; cp "$ddl/$fil" "$co/$ddl/$fil"; done
sed 's/^-- END-VERIFY tillaeg-l3$/-- ændret\n&/' db-verify.sql > "$co/db-verify.sql"; koer 1 'STOP L3_SHA: enhed'; cp db-verify.sql "$co/"
sed 's/^-- END tillaeg-l3$/-- ændret\n&/' db-migrations.sql > "$co/db-migrations.sql"; koer 1 'STOP L3_SHA: blok'
rigtig
ens "$mappe/kat-foer" "trin 1"
echo "OK 1 argumenter, tørløb, kun lokal socket, krav om frisk kopi og låste filer"

# ---------- 2. Før-kontrol, backup og generalprøve ----------
koer 0 'BEMÆRK L3_INGEN_BACKUP' --foer
skrev 'ANTAL glemte_transaktioner 0'
koer 0 'OK backup: ' --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' --foer
# Svartiden er følsom for andet arbejde på maskinen. Er den det eneste røde, prøves én gang til; kravet på 10 % er det samme.
rc=0; (koer 0 'OK generalproeve: ' --generalproeve "$dump") 2> "$mappe/gp-1.txt" || rc=$?
n=$((n + 1))
if [ "$rc" != 0 ]; then
  grep -q '^STOP L3_SVARTID' "$mappe/ud-$n.txt" && ! grep -E '^(FEJL|STOP)' "$mappe/ud-$n.txt" | grep -qvE '^STOP (L3_SVARTID|generalproeve)' || { cat "$mappe/gp-1.txt" >&2; exit 1; }
  echo "    BEMÆRK: svartiden var over kravet første gang; prøver én gang til: $(grep '^STOP L3_SVARTID' "$mappe/ud-$n.txt")"
  koer 0 'OK generalproeve: ' --generalproeve "$dump"
fi
vis '^(MAAL|ANTAL (laas|katalog|gp|svartid))'
skrev 'BEMÆRK L3_IKKE_PROEVET'
# Bevidste fejl: en lås for meget, låse holdt for længe og en svartid, intet kan holde.
blok_med "LOCK TABLE public.person IN SHARE MODE; SELECT pg_sleep(0.6); SELECT pg_sleep(0.6);"
sed -i.bak 's/^GRAENSE_SVARTID=10 /GRAENSE_SVARTID=-99 /' "$script"
koer 1 'STOP L3_LAASE: uventede låse til COMMIT: laas_ShareLock_person' --generalproeve "$dump"
skrev 'STOP L3_LAAS_LANG: låsene blev holdt i over 1000 ms: laas_til_commit'
skrev 'STOP L3_SVARTID'
skrev 'STOP generalproeve: prod er ikke rørt. Udrul IKKE'
# En blok, der ændrer mere end ventet, og et dump, der mangler rækker.
blok_med "INSERT INTO public.source(titel) VALUES ('Opdigtet');"
koer 1 'STOP L3_GP_DATA' --generalproeve "$dump"
blok_med "CREATE OR REPLACE VIEW private.interpretation_promotion_rule_current WITH (security_invoker=true) AS SELECT DISTINCT ON (rule_key) * FROM private.interpretation_promotion_rule ORDER BY rule_key, rule_version DESC, status;"
koer 1 'STOP L3_GP_KATALOG' --generalproeve "$dump"
rigtig
sed 's/^\(ANTAL raekker_public.person\) .*/\1 1/' "$dump.antal" > "$dump.antal.ny"
cp "$dump.antal" "$dump.antal.rigtig"; cp "$dump.antal.ny" "$dump.antal"
koer 1 'STOP L3_GP_ANTAL' --generalproeve "$dump"
cp "$dump.antal.rigtig" "$dump.antal"
koer 1 'STOP L3_GP_DUMP' --generalproeve "$mappe/kraev.sh"
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup, generalprøve, og stop ved uventet lås, for lang lås, for langsom læsning, for mange ændringer og en kopi, der ikke er hel"

# ---------- 3. Før-kontrollen stopper, og intet ændres ----------
foer_ned() {  # <sql, der ødelægger> <ventet kode>: prøvet i en transaktion, der rulles tilbage
  local out
  if out=$(q "$base" -c BEGIN -c 'SET LOCAL session_replication_role = replica' -c "$1" -f $ddl/foer.sql 2>&1); then fail "før-kontrollen er grøn, ventede $2"; fi
  grep -qF "$2" <<< "$out" || { tail -5 <<< "$out" >&2; fail "før-kontrollen stoppede af en anden grund end $2"; }
}
krop="DO \$x\$ BEGIN EXECUTE replace(pg_get_functiondef('public.red_flyt_estate_relation(bigint,bigint)'::regprocedure), 'BEGIN', ' BEGIN'); END \$x\$"
foer_ned "$krop" 'L3_FOER_KROP: public.red_flyt_estate_relation(bigint,bigint)'
foer_ned 'ALTER FUNCTION private.tillaeg_kvittering_ord() VOLATILE' 'L3_FOER_KROP: private.tillaeg_kvittering_ord()'
foer_ned 'CREATE FUNCTION private.tillaeg_kvittering_ord(int) RETURNS int LANGUAGE sql AS $$SELECT 1$$' 'L3_FOER_KROP: private.tillaeg_kvittering_ord()'
foer_ned 'GRANT EXECUTE ON FUNCTION public.red_saet_estate(bigint,text,text,text,text) TO anon' 'L3_FOER_ADGANG: public.red_saet_estate(bigint,text,text,text,text)'
foer_ned 'GRANT EXECUTE ON FUNCTION public.red_tillaeg_afslut(uuid) TO service_role' 'L3_FOER_ADGANG: public.red_tillaeg_afslut(uuid)'
foer_ned 'REVOKE EXECUTE ON FUNCTION public.red_flyt_estate_relation(bigint,bigint) FROM authenticated' 'L3_FOER_ADGANG: public.red_flyt_estate_relation(bigint,bigint)'
foer_ned 'GRANT EXECUTE ON FUNCTION private.tillaeg_kvittering_ord() TO service_role' 'L3_FOER_ADGANG: private.tillaeg_kvittering_ord()'
foer_ned "CREATE FUNCTION private.forhold_tekst(text,jsonb) RETURNS text LANGUAGE sql AS 'SELECT NULL::text'" 'L3_FOER_DELVIST: funktioner 0 af 22'
foer_ned 'ALTER TABLE private.interpretation_promotion_rule DROP CONSTRAINT interpretation_promotion_rule_mode_check' 'L3_FOER_REGEL: interpretation_promotion_rule_mode_check'
import="ALTER TABLE private.creation_import DROP CONSTRAINT creation_import_profiles_check, DROP CONSTRAINT creation_import_profiles_sha256_check;
  INSERT INTO private.creation_import(id, import_key, source_id, profiles, profiles_sha256, status, principal_id) SELECT 'b0000000-0000-4000-8000-000000000001', 'opdigtet-tillaeg', -1, '[]', 'x', 'delvist skrevet', gen_random_uuid()"
foer_ned "$import" 'L3_FOER_IMPORT: b0000000-0000-4000-8000-000000000001'
# En anden, der har holdt reglernes tabel i over 10 sekunder, og en glemt transaktion, der ikke holder den: den første stopper, den anden siges kun.
q "$base" -c BEGIN -c 'SELECT count(*) FROM private.interpretation_promotion_rule' -c 'SELECT pg_sleep(14)' -c COMMIT > /dev/null & sleep 11
koer 1 'FEJL L3_FOER_OPTAGET: forbindelser 1, heraf backup 0, glemte transaktioner 0' --foer; wait
{ echo 'BEGIN; SELECT count(*) FROM public.vocab;'; sleep 14; echo 'COMMIT;'; } | q "$base" > /dev/null & sleep 11
koer 0 'BEMÆRK L3_ANDRE' --foer; skrev 'ANTAL glemte_transaktioner 1'; wait
# Den forkerte krop også gennem scriptet, hvor intet må være ændret bagefter.
q "$base" -c "$krop"; katalog "$base" "$mappe/kat-skaev"
koer 1 'FEJL L3_FOER_KROP: public.red_flyt_estate_relation(bigint,bigint)' --jeg-mener-det
skrev 'STOP L3_RULLET_TILBAGE'; skrev 'HUSK: disse fejlfiler'
ens "$mappe/kat-skaev" "den afviste udrulning"
awk '/^CREATE OR REPLACE FUNCTION public\.red_flyt_estate_relation\(/ {p=1} p {print} p && /^\$[a-z0-9_]*\$;$|^END;? *\$[a-z0-9_]*\$;$/ {exit}' $ddl/fortryd.sql > "$mappe/ret-krop.sql"
q "$base" -f "$mappe/ret-krop.sql"; ens "$mappe/kat-foer" "den rettede krop"
echo "OK 3 før-kontrollen stopper ved en forkert krop, form, regel eller adgang, en rest af blokken, en import, der er i gang, og en anden, der holder reglernes tabel længe"

# ---------- 4. Udrulningen ----------
# En sætning, der holder låsene for længe, ruller alt tilbage.
blok_med "SELECT pg_sleep(1.5);"
koer 1 'STOP L3_RULLET_TILBAGE' --jeg-mener-det
rigtig
ens "$mappe/kat-foer" "den langsomme udrulning"
# Et falsk psql, der dræber sig selv eller melder fejl efter COMMIT. Scriptet skal sige, at udfaldet er ukendt, ikke at alt er rullet tilbage.
mkdir "$mappe/falsk"
{ echo '#!/usr/bin/env bash'; echo "rigtig=$(command -v psql)"; cat << 'SH'; } > "$mappe/falsk/psql"
[[ " $* " == *'l3 sidste linje'* ]] || exec "$rigtig" "$@"
case $FALSK in draebt) kill -9 $$ ;; commit) "$rigtig" "$@" || exit; echo 'psql: ERROR:  55P03: opdigtet, efter COMMIT' >&2; exit 3 ;; esac
SH
chmod +x "$mappe/falsk/psql"
miljoe=(PATH="$mappe/falsk:$PATH" FALSK=draebt); koer 1 'STOP L3_UDFALD_UKENDT' --jeg-mener-det
ens "$mappe/kat-foer" "den dræbte udrulning"
miljoe=()
# En læser holder reglernes tabel i 7 s: længere, end scriptet er om at nå låsen, og kortere end dets ti forsøg.
laeser() { q "$base" -c 'BEGIN' -c 'SELECT count(*) FROM private.interpretation_promotion_rule' -c 'SELECT pg_sleep(7)' -c 'COMMIT' > "$mappe/laeser.txt" & sleep 0.5; }
laeser; koer 0 'OK udrulning: ' --jeg-mener-det; wait
grep -qE '^ANTAL udrulning_forsoeg ([2-9]|10)$' "$mappe/ud-$n.txt" || fail "udrulningen prøvede ikke igen, mens en læser holdt låsen"
vis '^(MAAL|ANTAL (udrulning|laas))'
katalog "$base" "$mappe/kat-blok"
koer 1 'BEMÆRK L3_BLOK_FINDES' --foer
koer 1 'FEJL L3_FOER_BLOK_FINDES' --jeg-mener-det
ens "$mappe/kat-blok" "anden udrulning"
koer 0 'OK efter: ' --efter
vis '^MAAL'
koer 0 'OK backup: ' --backup   # importens friske kopi tages, når blokken er på plads
echo "OK 4 udrulning, mens en læser holder låsen, genkørsel uden skade, efterkontrol, og rigtige ord ved en afbrudt kørsel"

# ---------- 5. Tilbagerulningen nægter, når reglerne er i brug ----------
brugt="${navn}_b"; createdb -T "$base" "$brugt"
q "$brugt" -c 'ALTER TABLE private.creation_import DROP CONSTRAINT creation_import_profiles_check, DROP CONSTRAINT creation_import_profiles_sha256_check' \
  -c 'ALTER TABLE private.reimport_writer_profile DROP CONSTRAINT reimport_writer_profile_config_valid' > /dev/null
ret() { q "$brugt" -c BEGIN -c 'SET LOCAL session_replication_role = replica' "${@/#/-c}" -c COMMIT; }
id="'b0000000-0000-4000-8000-000000000002'"
tillaeg() {  # <prædikat>
  ret "DELETE FROM private.creation_import WHERE id = $id" "DELETE FROM private.reimport_writer_profile WHERE profile_id = 'opdigtet'" \
    "INSERT INTO private.reimport_writer_profile(source_id, profile_id, profile_version, writer_config, profile_sha256)
       SELECT -1, 'opdigtet', '1', c, private.reimport_canonical_json_sha256(c) FROM (SELECT jsonb_build_object('tillaeg', jsonb_build_object('praedikater', jsonb_build_array('person.title', '$1'))) AS c) x" \
    "INSERT INTO private.creation_import(id, import_key, source_id, profiles, profiles_sha256, principal_id)
       SELECT $id, 'opdigtet-tillaeg', -1, jsonb_build_array(jsonb_build_object('profile_id', profile_id, 'profile_sha256', profile_sha256)), 'x', gen_random_uuid()
         FROM private.reimport_writer_profile WHERE profile_id = 'opdigtet'"
}
status() { ret "UPDATE private.creation_import SET status = '$1' WHERE id = $id"; }
katalog "$brugt" "$mappe/kat-brugt"
for praedikat in person.estate event.acquisition event.appointment person.office person.court_office person.rank person.military_service; do
  tillaeg $praedikat
  for s in 'delvist skrevet' skrevet publiceret 'skjult igen'; do status "$s"; psql_ned "$brugt" $ddl/fortryd.sql 'L3_FORTRYD_BRUGT: importer 1'; done
done
# En kørsel, der er godkendt, men intet har skrevet endnu, er også begyndt.
status forberedt
ret "INSERT INTO private.creation_import_batch(batch_id, import_id, begin_xid) VALUES ('b0000000-0000-4000-8000-000000000003', $id, pg_current_xact_id())"
psql_ned "$brugt" $ddl/fortryd.sql 'L3_FORTRYD_BRUGT: importer 1'
# Et fortrudt tillæg tæller ikke, medmindre en af dets påstande stadig er der.
status fortrudt
ret "INSERT INTO private.creation_import_write(import_id, batch_id, seq, tabel, pk, op, klasse, egen)
       SELECT $id, 'b0000000-0000-4000-8000-000000000003', 1, 'assertion', jsonb_build_object('id', min(id)), 'INSERT', 'slettes', true FROM public.assertion"
psql_ned "$brugt" $ddl/fortryd.sql 'L3_FORTRYD_BRUGT: raekker 1'
ret "UPDATE private.creation_import_write SET pk = '{\"id\": -1}' WHERE import_id = $id"
for regel in event-acquisition-v1 event-appointment-v1 person-office-v1 person-court-office-v1 person-rank-v1 person-military-service-v1 person-estate-v1; do
  ret "UPDATE private.interpretation_promotion SET rule_key = '$regel' WHERE id = (SELECT min(id::text)::uuid FROM private.interpretation_promotion)"
  psql_ned "$brugt" $ddl/fortryd.sql 'L3_FORTRYD_BRUGT: bindinger 1'
done
ret "UPDATE private.interpretation_promotion SET rule_key = 'person-birth-v1' WHERE rule_key = 'person-estate-v1'"
fortryd_ned() {  # <sql, der ødelægger> <ventet kode>
  local out
  if out=$(q "$brugt" -c BEGIN -c "$1" -f $ddl/fortryd.sql 2>&1); then fail "tilbagerulningen er grøn, ventede $2"; fi
  grep -qF "$2" <<< "$out" || { tail -5 <<< "$out" >&2; fail "tilbagerulningen stoppede af en anden grund end $2"; }
}
fortryd_ned "$krop" 'L3_FORTRYD_DRIFT: public.red_flyt_estate_relation(bigint,bigint)'
fortryd_ned "$(cat "$mappe/ret-krop.sql")" 'L3_FORTRYD_DRIFT: 21 af 22 funktioner er blokkens'
fortryd_ned "CREATE FUNCTION private.ny_bruger() RETURNS text LANGUAGE sql AS \$\$SELECT 'forhold_gods'\$\$" 'L3_FORTRYD_DRIFT: bruger blokken: private.ny_bruger()'
fortryd_ned "SELECT private.add_interpretation_promotion_rule_version('person-estate-v1','person.estate','property','assertion',NULL,'forhold_gods',true,false,false,'active','structural_relation')" 'L3_FORTRYD_DRIFT: en af reglerne har flere versioner'
if out=$(q "$brugt" -f $ddl/fortryd.sql 2>&1); then fail "tilbagerulningen kørte uden for en transaktion"; fi
grep -qF 'L3_FORTRYD_TRANSAKTION' <<< "$out" || fail "tilbagerulningen stoppede af en anden grund end den manglende transaktion"
cmp -s "$mappe/kat-brugt" <(katalog "$brugt" "$mappe/nu"; cat "$mappe/nu") || fail "en afvist tilbagerulning ændrede noget"
# En importør når en binding lige før tilbagerulningen: den venter på låsen, og når bindingen er gemt, nægter den.
base=$brugt
q "$brugt" -c BEGIN -c "SELECT 1 FROM private.interpretation_promotion_rule WHERE rule_key = 'person-estate-v1' FOR KEY SHARE" -c 'SET LOCAL session_replication_role = replica' \
  -c "UPDATE private.interpretation_promotion SET rule_key = 'person-estate-v1' WHERE id = (SELECT min(id::text)::uuid FROM private.interpretation_promotion)" -c 'SELECT pg_sleep(7)' -c COMMIT > /dev/null & sleep 0.5
koer 1 'FEJL L3_FORTRYD_BRUGT: bindinger 1' fortryd-ddl --jeg-mener-det; wait
grep -qE '^ANTAL fortryd_ddl_forsoeg ([2-9]|10)$' "$mappe/ud-$n.txt" || fail "tilbagerulningen ventede ikke på den, der skrev"
skrev 'STOP L3_RULLET_TILBAGE'
# Vejen tilbage, når der er data: efter fortrydelsen af importen er bindingen væk, og så virker tilbagerulningen.
ret "UPDATE private.interpretation_promotion SET rule_key = 'person-birth-v1' WHERE rule_key = 'person-estate-v1'"
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
base="${navn}_p"
echo "OK 5 tilbagerulningen nægter ved bindinger, begyndte importer, efterladte påstande og nyere ændringer, også når nogen skriver samtidig"

# ---------- 6. Tilbagerulningen ----------
laeser; koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det; wait
grep -qE '^ANTAL fortryd_ddl_forsoeg ([2-9]|10)$' "$mappe/ud-$n.txt" || fail "tilbagerulningen prøvede ikke igen, mens en læser holdt låsen"
vis '^(MAAL|ANTAL (fortryd|laas))'
ens "$mappe/kat-foer" "tilbagerulningen"
koer 0 'OK foer: ' --foer
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
ens "$mappe/kat-foer" "tilbagerulningen to gange"
miljoe=(PATH="$mappe/falsk:$PATH" FALSK=commit); koer 1 'STOP L3_UDFALD_UKENDT' --jeg-mener-det; miljoe=()
koer 1 'BEMÆRK L3_BLOK_FINDES' --foer   # det, --foer skal svare på bagefter: ændringen var gemt
ens "$mappe/kat-blok" "udrulningen med ukendt udfald"
echo "OK 6 tilbagerulning mens en læser holder låsen, to gange, katalog som før, og blokken igen"

# ---------- 7. Basen bygget af schema.sql og db-rls.sql alene ----------
base="${navn}_s"
koer 0 'OK udrulning: ' --jeg-mener-det
koer 0 'OK fortryd-ddl: ' fortryd-ddl --jeg-mener-det
ens "$mappe/kat-foer-s" "tilbagerulningen på den anden base"
koer 0 'OK foer: ' --foer
echo "OK 7 det samme på en base bygget af schema.sql og db-rls.sql alene"
echo "Baserne bevares: ${navn}_p, ${navn}_s, ${navn}_b og ${navn}_p_gp_*"
echo "OK proev-lokalt"
