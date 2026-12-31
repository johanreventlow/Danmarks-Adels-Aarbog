#!/usr/bin/env bash
# Et tillæg og en redaktør på samme tid (#883 opgave 11b). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server (Rscript og python3 på stien):
#   bash tests/sql/test-tillaeg-to-sessioner.sh <database-præfiks> [cellernes navne]
# Forventet: OK tabellaase: 26/26 · OK raekkelaase: 86/86 · OK advisory: 53/53 · OK laaseorden: 28/28 · OK to_forbindelser: 24/24, 0 x 40P01 i målet ·
# OK fortrydelse: 8/8. Cellen `laaseproeven` er de fire første.
#   TILLAEG_SAMTIDIGE=<n>      hvor mange celler der kører ad gangen (4)
#   TILLAEG_TID_FAKTOR=<n>     kun til GitHubs maskiner: ganger tidskravene
#   TILLAEG_FEJLFORM=1.5.0     serverens fejl i den form, RPostgres 1.5.0 giver dem (import-kontrol/rpostgres-150.R)
#   TILLAEG_MUTATION=<navn>    lægger en bevidst fejl i red_tillaeg_laas i testbaserne; prøven skal blive rød. Navnene står i tillaeg_to_sessioner.py.
#
# Vinduerne er farlige: engangsforsøg 28/12, ikke i CI. Hver udgave gav 40P01 i serverens egen tæller:
#   ring_raekker      P1a delt og ingen NOWAIT          k2_vindue, k3_vindue og k3_ventet     1 x 40P01 i hver
#   ring_sen_p1a      P7 uden NOWAIT                    sen_p1a                              1 x 40P01
#   ring_biografi     P6 efter P7 og uden NOWAIT        biografi                             1 x 40P01
#   ring_sletning     P4 før P1a, og P1a venter         slet_vindue                          1 x 40P01
#   ring_tre_parter   P1a og P2 venter                  tre_parter                           1 x 40P01
# Én fælles udgave kan ikke vise det hele: med P1a delt går red_flyt_barn fri, og tages P6 før P7, venter biografien kun.
#
# Bevidste fejl i red_tillaeg_laas samme dag, én ad gangen (engangsforsøg, ikke i CI):
#   * Den uafhængige kontrols 57: 55 gør prøven rød, alle i låseprøven. Før den fik hver lås for sig, var det 24. Kontrollen har også to fejl uden for de 57;
#     begge fanges, og kun glemt_laas ser, at et trins 55P03 ikke længere bliver til TILLAEG_TRIN_AFBRUDT.
#   * De 27 i driveren (ni låse udeladt, ventende eller flyttet): 27 gør låseprøven rød.
# Tre fejl er ufarlige:
#   * Tabellåsen på creation_import. Den strider kun mod EXCLUSIVE og ACCESS EXCLUSIVE, og dem tager ingen funktion på tabellen, kun DDL. Rækkelåsen lige
#     efter tager selv den samme tabellås. Kun listen over låsene fanger, at den mangler; ingen prøve holder tabellen.
#   * Den egne grænse på 5 s for P0. Fanges ikke. Uden den venter programmet, til dets egen transaction_timeout på 60 s stopper det (TILLAEG_TIDSGRAENSE).
#     Det har intet skrevet, og det holder ingen andre låse end P0.
#   * Oversættelsen af 40P01 i låsekaldet. Fanges ikke. Efter P0 venter kaldet ikke på noget, så serveren kan ikke vælge det som offer i en ring, og P0 tages
#     i samme orden af alle. Oversættelsen er et værn mod en lås, nogen senere glemmer NOWAIT på.
# Det, prøven ikke kan se: en rækkelås, hvis betingelse er blevet for snæver. Den kræver, at mindst én række i tabellen er låst, ikke at det er alle de rigtige.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_TO_SESSIONER_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,24}$ ]] || fail "ugyldigt databasepræfiks: $name"
[ -f tests/sql/import-kontrol/lokal-forbindelse.sh ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. tests/sql/import-kontrol/lokal-forbindelse.sh
lokal_miljoe
lokal_server postgres
unset DAA_REIMPORT_ACTOR_ID
# Standsepunkterne må aldrig nå en rigtig base.
! grep -l daa_teststop schema.sql db-migrations.sql db-rls.sql db-verify.sql || fail "et standsepunkt står i en fil til den rigtige base"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$1 kunne ikke bygges"; }; }
[ -z "$(psql -X -At -d postgres -c "SELECT 1 FROM pg_database WHERE starts_with(datname,'${name}_') LIMIT 1")" ] || fail "der findes baser med præfikset $name; brug et andet, eller fjern dem selv"
# Programmet kræver en kilde med positivt id, så fixturen køres i en kopi med 990061 (som i test-tillaeg-program.sh).
cp -R tests/sql "$tmp/sql"
grep -rl -- '-990061' "$tmp/sql" | xargs perl -pi -e 's/-990061(?!\d)/990061/g'
createdb "${name}_to"
q "${name}_to" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql
q "${name}_to" -v gruppe=program -f "$tmp/sql/test-tillaeg-kerne.sql" -f "$tmp/sql/import-kontrol/tillaeg-to-sessioner-opsaet.sql" -f "$tmp/sql/import-kontrol/tillaeg-to-sessioner-stop.sql"
# Fixturens fremmede, halve import i samme kilde er ikke en del af prøven; den ville selv spærre for sletningerne. Skabelonen `ingen` har kun tillægget
# på grundlagets tekst, fordi et åbent tillæg med ny tekst også spærrer.
luk="SET session_replication_role=replica; UPDATE private.creation_import SET status='fortrudt' WHERE import_key="
q "${name}_to" -c "$luk'person-970-fremmed'"
createdb -T "${name}_to" "${name}_ingen"
q "${name}_ingen" -c "$luk'pp-lille'" -c "DELETE FROM public.program_proeve WHERE navn<>'to-ingen'"
q "${name}_to" -c "DELETE FROM public.program_proeve WHERE navn<>'pp-lille'"
python3 tests/sql/import-kontrol/tillaeg_to_sessioner.py "$name" "$tmp" "${@:2}" || fail "en prøve er rød; de røde cellers baser ${name}_c_* er bevaret"
for b in to_udgiv to_fortryd ingen_udgiv ingen_fortryd ingen to; do dropdb --if-exists "${name}_$b"; done
echo "OK test-tillaeg-to-sessioner"
