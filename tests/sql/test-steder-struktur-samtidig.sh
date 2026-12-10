#!/usr/bin/env bash
# Steder fase 3 (#602), Task 3: strukturlåsen med to rigtige sessioner. Stedstrukturen skrives serielt bag den eksklusive
# advisory-lås daa-steder-struktur, taget efter fortryd/slet-låsen (delt) og før tabel- og rækkelåse.
# Forløb 1: session A tager låsene i rækkefølge (fortryd/slet delt → private.steder_struktur_laas()), skriver et punkt
# med private.saet_stedkoordinat i sit eget ændringssæt og venter på et signal. Session B (redaktøren, rigtig klientrolle)
# kalder red_placer_sted på samme sted. Positivt bevis (ikke tid): B er blokeret af netop A på en ikke-tildelt
# advisory-lås med nøglen daa-steder-struktur (pg_blocking_pids + pg_locks). Signalet (UPDATE i en signaltabel)
# slipper A, A committer, B gennemføres; ingen 40P01, begge exit 0, punktet er B's, to sæt.
# Forløb 2 (Task 5, Review Focus 5): A lægger sted X sammen i Y (red_sammenlaeg_sted) og venter på signalet; B
# (kortredaktøren) kalder red_placer_sted(X) og er blokeret af A på strukturlåsen. A committer → B afvises med
# KORTRED_STED_UKENDT (X findes ikke mere); ingen 40P01, X er væk, Y har X's navn som form.
# Forløb 3 (Task 5): A lægger X2 sammen i Y2, mens B kalder red_placer_gods for et gods på X2 (opret_godssted under
# strukturlåsen). B venter, A committer, B gennemføres med godsstedet under Y2; ingen 40P01.
# Forløb 4 (Task 7, laas): A fortryder et committet steder-sæt (red_fortryd_change_set) og holder daa-steder-struktur
# eksklusivt til COMMIT; B (red_placer_sted) venter på A's eksklusive fortryd/slet-lås, C (narrativkontraktlåsen delt →
# strukturlåsen, som personsletningen) venter på A's strukturlås; efter COMMIT er låsen væk, B og C gennemføres.
# Forløb 5 (Task 7): fortryd af et sæt uden stedtabeller (kun note) tager ikke strukturlåsen.
# Forløb 6-7 (Codex-review PR 1): red_sammenlaeg_estate og red_sammenlaeg_sted samtidig, begge rækkefølger: den ene venter
# på den anden på strukturlåsen; ingen 40P01.
# Forløb 8-9 (runde 2): godsrunnerens mønster (fortryd/slet + strukturlås på sessionen før REPEATABLE READ og LOCK TABLE,
# red_saet_estate) mod red_sammenlaeg_sted, begge rækkefølger: venter på strukturlåsen; ingen 40P01.
# Brug: bash tests/sql/test-steder-struktur-samtidig.sh <dbnavn>   (lokalt: sn_t3_…; CI: ci_steder_struktur)
# Basen bygges som CI's friske sti (bootstrap → schema.sql → db-rls.sql) med en committet, opdigtet fixtur. Logs i en
# mktemp-mappe under $RUNNER_TEMP (CI) eller $TMPDIR; kun forløbsnavne og koder på stdout.
# Basen droppes KUN i CI (miljøvariablen CI sat) og kun efter succes; lokalt står den altid tilbage.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB=${1:?dbnavn}; [[ $DB =~ ^[a-z][a-z0-9_]{0,40}$ ]] || { echo "ugyldigt dbnavn" >&2; exit 2; }
out=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:?TMPDIR mangler}}/sst.XXXXXX"); jobs=(); scen='build'
RED_UID='11000000-0000-0000-0000-00000000ca03'
exec 3>&1
cleanup() {
  rc=$?
  psql -XAtq -d "$DB" -c "SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE datname=current_database() AND application_name LIKE 'sst_%' AND pid<>pg_backend_pid()" >/dev/null 2>&1 || true
  for pid in ${jobs[@]+"${jobs[@]}"}; do wait "$pid" 2>/dev/null || true; done
  if [ "$rc" = 0 ] && [ -n "${CI:-}" ]; then dropdb "$DB" >/dev/null 2>&1 || true; fi
  [ "$rc" = 0 ] || printf '%s\nSTEDER_STRUKTUR_SAMTIDIG_FEJL (logs: %s)\n' "$scen" "$out" >&3
  exit "$rc"
}
trap cleanup EXIT
q() { env -u PGOPTIONS psql -Xq -v ON_ERROR_STOP=1 -d "$DB" "$@" >/dev/null 2>>"$out/build.log"; }
a() { env -u PGOPTIONS psql -XAtq -v ON_ERROR_STOP=1 -d "$DB" -c "$1" 2>>"$out/build.log"; }
fail() { echo "STEDER_STRUKTUR_SAMTIDIG_FAIL: $1" >&2; exit 1; }

createdb "$DB"
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do
  PGOPTIONS='-c client_min_messages=warning' q -f "$f"
done
# Fixtur (committet, opdigtet): redaktøren, et sted og signaltabellen.
q -c "BEGIN" -f tests/sql/fixtures/kalder-matrix.sql -c "SELECT pg_temp.km_kaldere()" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8301, 'Samtidigby', 'by')" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8302, 'Samtidigkilde', 'by'), (-8303, 'Samtidigmål', 'by')" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8304, 'Samtidigkilde to', 'by'), (-8305, 'Samtidigmål to', 'by')" \
  -c "INSERT INTO public.estate(id, navn, sted_id) VALUES (-8301, 'Samtidiggods', -8304)" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8306, 'Samtidigby to', 'by'), (-8307, 'Samtidigby tre', 'by')" \
  -c "INSERT INTO public.note(id, target_type, target_id, indhold) VALUES (-8301, 'place', -8307, 'Samtidignote')" \
  -c "CREATE SCHEMA sst_test" \
  -c "CREATE TABLE sst_test.signal(id int PRIMARY KEY, klar boolean NOT NULL)" \
  -c "INSERT INTO sst_test.signal VALUES (1, false)" \
  -c "COMMIT"

start() {
  local name=$1
  printf '%s\n' "$2" > "$out/$scen-$name.sql"
  ( if env -u PGOPTIONS psql -Xq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -d "$DB" \
      -c "SET application_name='sst_$name'; SET statement_timeout='20s'; SET deadlock_timeout='200ms';" \
      -f "$out/$scen-$name.sql" >"$out/$scen-$name.log" 2>&1; then
      printf '0'; else printf '%s' "$?"; fi ) >"$out/$scen-$name.rc" &
  jobs+=("$!")
}
# Vent på en betingelse (positivt bevis, ikke tid): op til ~10 s i små skridt.
vent() {
  local k
  for k in $(seq 1 200); do
    [ "$(a "$1")" = t ] && return 0
    sleep 0.05
  done
  return 1
}
# A holder strukturlåsen (tildelt, eksklusiv) og venter i signal-løkken.
a_holder() {
  vent "SELECT EXISTS (SELECT 1 FROM pg_stat_activity s JOIN pg_locks l ON l.pid = s.pid
    WHERE s.datname = current_database() AND s.application_name = 'sst_A'
      AND l.locktype = 'advisory' AND l.objsubid = 1 AND l.granted AND l.mode = 'ExclusiveLock'
      AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-steder-struktur', 0))"
}
# B er blokeret af netop A på en ikke-tildelt advisory-lås med strukturlåsens nøgle.
observe() {
  vent "SELECT EXISTS (SELECT 1 FROM pg_stat_activity w JOIN pg_stat_activity b ON b.pid = ANY (pg_blocking_pids(w.pid))
    WHERE w.datname = current_database() AND b.datname = current_database()
      AND w.application_name = 'sst_$1' AND b.application_name = 'sst_$2'
      AND EXISTS (SELECT 1 FROM pg_locks l WHERE l.pid = w.pid AND NOT l.granted AND l.locktype = 'advisory'
                    AND l.objsubid = 1 AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('$3', 0)))"
}
finish() { for pid in ${jobs[@]+"${jobs[@]}"}; do wait "$pid" || true; done; jobs=(); }
rc() { cat "$out/$scen-$1.rc" 2>/dev/null || echo X; }

# --- Forløb 1: A (låsene + saet_stedkoordinat) holder; B (red_placer_sted) venter på strukturlåsen -------------------
scen=forloeb1
start A "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SELECT pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet', 0)) IS NULL;
SELECT private.steder_struktur_laas() IS NULL;
SELECT public.begin_change_set('steder_test', 'Samtidighed A (steder struktur)', 'place', -8301) IS NOT NULL;
SELECT private.saet_stedkoordinat(-8301, 56.1, 11.1, 'redaktoer', NULL, 'sikker', NULL) IS NULL;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
a_holder || fail "forløb 1: A fik ikke strukturlåsen"
start B "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_placer_sted(-8301, 55.5, 10.5, 'omtrentlig') IS NULL;
COMMIT;"
observe B A daa-steder-struktur || fail "forløb 1: B blev ikke blokeret af A på strukturlåsen"
# B har fået fortryd/slet-låsen delt (forenelig med A's delte) og venter kun på strukturlåsen: endnu intet committet.
[ "$(a "SELECT (lat IS NULL)::text FROM public.place WHERE id = -8301")" = true ] || fail "forløb 1: et punkt er synligt før A committer"
[ "$(a "SELECT count(*) FROM public.change_set WHERE subjekt_type = 'place' AND subjekt_id = -8301")" = 0 ] \
  || fail "forløb 1: et sæt er synligt før A committer"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
[ "$(rc A)" = 0 ] || fail "forløb 1: A fejlede (rc $(rc A))"
[ "$(rc B)" = 0 ] || fail "forløb 1: B fejlede (rc $(rc B))"
! grep -q '40P01' "$out/$scen-A.log" "$out/$scen-B.log" || fail "forløb 1: baglås (40P01)"
! grep -qE 'ERROR|FATAL' "$out/$scen-A.log" "$out/$scen-B.log" || fail "forløb 1: en session gav en fejl"
[ "$(a "SELECT lat || '|' || lon || '|' || koord_kilde || '|' || koord_sikkerhed FROM public.place WHERE id = -8301")" = "55.5|10.5|redaktoer|omtrentlig" ] \
  || fail "forløb 1: punktet er ikke B's: $(a "SELECT lat || '|' || lon FROM public.place WHERE id = -8301")"
[ "$(a "SELECT count(*) FROM public.change_event WHERE tabel = 'place' AND row_pk->>'id' = '-8301'")" = 2 ] \
  || fail "forløb 1: ventede to place-hændelser (A's og B's)"
echo "forloeb1|A=0|B=0|B ventede på daa-steder-struktur hos A|ingen 40P01"

# --- Forløb 2: A (red_sammenlaeg_sted X → Y) holder; B (red_placer_sted X) venter og afvises bagefter -----------------
scen=forloeb2
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
start A "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_sted(-8302, -8303) IS NOT NULL;
RESET ROLE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
a_holder || fail "forløb 2: A fik ikke strukturlåsen"
start B "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_placer_sted(-8302, 55.5, 10.5, 'omtrentlig') IS NULL;
COMMIT;"
observe B A daa-steder-struktur || fail "forløb 2: B blev ikke blokeret af A på strukturlåsen"
[ "$(a "SELECT count(*) FROM public.place WHERE id = -8302")" = 1 ] || fail "forløb 2: X er væk, før A committer"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
[ "$(rc A)" = 0 ] || fail "forløb 2: A fejlede (rc $(rc A))"
[ "$(rc B)" != 0 ] || fail "forløb 2: B lykkedes, men X skulle være væk"
grep -q 'KORTRED_STED_UKENDT' "$out/$scen-B.log" || fail "forløb 2: B fejlede af en anden grund end KORTRED_STED_UKENDT"
! grep -q '40P01' "$out/$scen-A.log" "$out/$scen-B.log" || fail "forløb 2: baglås (40P01)"
! grep -qE 'ERROR|FATAL' "$out/$scen-A.log" || fail "forløb 2: A gav en fejl"
[ "$(a "SELECT count(*) FROM public.place WHERE id = -8302")" = 0 ] || fail "forløb 2: X findes stadig"
[ "$(a "SELECT count(*) FROM public.place_navneform WHERE place_id = -8303 AND navneform = 'Samtidigkilde'")" = 1 ] \
  || fail "forløb 2: Y har ikke X's navn som form"
[ "$(a "SELECT (lat IS NULL)::text FROM public.place WHERE id = -8303")" = true ] || fail "forløb 2: Y fik et punkt"
echo "forloeb2|A=0|B=KORTRED_STED_UKENDT|B ventede på daa-steder-struktur hos A|ingen 40P01"

# --- Forløb 3: A (red_sammenlaeg_sted X2 → Y2) holder; B (red_placer_gods for et gods på X2) venter og gennemføres -----
scen=forloeb3
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
start A "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_sted(-8304, -8305) IS NOT NULL;
RESET ROLE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
a_holder || fail "forløb 3: A fik ikke strukturlåsen"
start B "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_placer_gods(-8301, 55.6, 10.6, 'sikker') IS NOT NULL;
COMMIT;"
observe B A daa-steder-struktur || fail "forløb 3: B blev ikke blokeret af A på strukturlåsen"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
[ "$(rc A)" = 0 ] || fail "forløb 3: A fejlede (rc $(rc A))"
[ "$(rc B)" = 0 ] || fail "forløb 3: B fejlede (rc $(rc B))"
! grep -q '40P01' "$out/$scen-A.log" "$out/$scen-B.log" || fail "forløb 3: baglås (40P01)"
! grep -qE 'ERROR|FATAL' "$out/$scen-A.log" "$out/$scen-B.log" || fail "forløb 3: en session gav en fejl"
[ "$(a "SELECT count(*) FROM public.place WHERE id = -8304")" = 0 ] || fail "forløb 3: X2 findes stadig"
[ "$(a "SELECT e.sted_id || '|' || p.parent_id || '|' || p.type || '|' || p.lat FROM public.estate e JOIN public.place p ON p.id = e.godssted_id WHERE e.id = -8301")" = "-8305|-8305|gods|55.6" ] \
  || fail "forløb 3: godsstedet ligger ikke under Y2: $(a "SELECT e.sted_id || '|' || coalesce(e.godssted_id::text, '-') FROM public.estate e WHERE e.id = -8301")"
echo "forloeb3|A=0|B=0|B ventede på daa-steder-struktur hos A|godssted under Y2|ingen 40P01"

# --- Forløb 4 (Task 7, laas): A fortryder et committet steder-sæt og holder strukturlåsen til COMMIT -------------------
# Sættet (red_ret_sted, omdøbning af -8306) er committet. A kører red_fortryd_change_set i en frisk transaktion og venter
# på signalet: pg_locks viser daa-steder-struktur i ExclusiveLock hos A. B (red_placer_sted på et andet sted) er blokeret
# af A — på fortryd/slet-låsen, som fortrydelsen holder eksklusivt før strukturlåsen. C (personsletningens indgang:
# narrativkontraktlåsen delt → strukturlåsen) er blokeret af A på selve strukturlåsen. Efter A's COMMIT er låsen væk, B og
# C gennemføres, ingen 40P01.
scen=forloeb4
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
q -c "BEGIN" -c "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true)" -c "SET LOCAL ROLE authenticated" \
  -c "SELECT public.red_ret_sted(-8306, 'Samtidig omdøbt', 'by', NULL)" -c "COMMIT"
cs_sted=$(a "SELECT max(id) FROM public.change_set WHERE operation = 'steder' AND subjekt_type = 'place' AND subjekt_id = -8306")
[ -n "$cs_sted" ] || fail "forløb 4: intet steder-sæt for -8306"
[ "$(a "SELECT navn FROM public.place WHERE id = -8306")" = "Samtidig omdøbt" ] || fail "forløb 4: omdøbningen er ikke committet"
start A "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_fortryd_change_set($cs_sted, false) IS NOT NULL;
RESET ROLE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
a_holder || fail "forløb 4: A (fortryd af et steder-sæt) holder ikke strukturlåsen eksklusivt"
start B "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_placer_sted(-8307, 55.7, 10.7, 'omtrentlig') IS NULL;
COMMIT;"
observe B A daa-fortryd-slet || fail "forløb 4: B blev ikke blokeret af A (fortryd/slet-låsen)"
start C "BEGIN;
SELECT pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract', 0)) IS NULL;
SELECT private.steder_struktur_laas() IS NULL;
COMMIT;"
observe C A daa-steder-struktur || fail "forløb 4: C blev ikke blokeret af A på strukturlåsen"
[ "$(a "SELECT navn FROM public.place WHERE id = -8306")" = "Samtidig omdøbt" ] || fail "forløb 4: fortrydelsen er synlig før COMMIT"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
[ "$(rc A)" = 0 ] || fail "forløb 4: A fejlede (rc $(rc A))"
[ "$(rc B)" = 0 ] || fail "forløb 4: B fejlede (rc $(rc B))"
[ "$(rc C)" = 0 ] || fail "forløb 4: C fejlede (rc $(rc C))"
! grep -q '40P01' "$out/$scen-A.log" "$out/$scen-B.log" "$out/$scen-C.log" || fail "forløb 4: baglås (40P01)"
! grep -qE 'ERROR|FATAL' "$out/$scen-A.log" "$out/$scen-B.log" "$out/$scen-C.log" || fail "forløb 4: en session gav en fejl"
[ "$(a "SELECT count(*) FROM pg_locks l WHERE l.locktype = 'advisory' AND l.objsubid = 1
       AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-steder-struktur', 0)")" = 0 ] \
  || fail "forløb 4: strukturlåsen holdes stadig efter COMMIT"
[ "$(a "SELECT navn FROM public.place WHERE id = -8306")" = "Samtidigby to" ] || fail "forløb 4: fortrydelsen gav ikke navnet tilbage"
[ "$(a "SELECT lat || '|' || lon FROM public.place WHERE id = -8307")" = "55.7|10.7" ] || fail "forløb 4: B's punkt mangler"
echo "forloeb4|A=0|B=0|C=0|A holdt daa-steder-struktur|B ventede på daa-fortryd-slet hos A|C ventede på daa-steder-struktur hos A|ingen 40P01"

# --- Forløb 5 (Task 7, laas): fortryd af et sæt uden stedtabeller tager ikke strukturlåsen -------------------------------
# Sættet retter kun en note. A fortryder det og venter på signalet; først bevis for, at A er forbi fortrydelsen (holder
# fortryd/slet-låsen eksklusivt og står i signal-løkken), så at A ikke holder strukturlåsen.
scen=forloeb5
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
q -c "BEGIN" -c "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true)" \
  -c "SELECT public.begin_change_set('note_test', 'Samtidighed: noteret (uden stedtabeller)', 'place', -8307)" \
  -c "UPDATE public.note SET indhold = 'Rettet samtidignote' WHERE id = -8301" -c "COMMIT"
cs_note=$(a "SELECT max(id) FROM public.change_set WHERE operation = 'note_test'")
[ "$(a "SELECT string_agg(DISTINCT tabel, ',') FROM public.change_event WHERE change_set_id = $cs_note")" = note ] \
  || fail "forløb 5: notesættet rører andet end note"
start A "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_fortryd_change_set($cs_note, false) IS NOT NULL;
RESET ROLE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
vent "SELECT EXISTS (SELECT 1 FROM pg_stat_activity s JOIN pg_locks l ON l.pid = s.pid
    WHERE s.datname = current_database() AND s.application_name = 'sst_A' AND s.query LIKE '%sst_test.signal%'
      AND l.locktype = 'advisory' AND l.objsubid = 1 AND l.granted AND l.mode = 'ExclusiveLock'
      AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-fortryd-slet', 0))" \
  || fail "forløb 5: A nåede ikke signal-løkken efter fortrydelsen"
[ "$(a "SELECT count(*) FROM pg_stat_activity s JOIN pg_locks l ON l.pid = s.pid
    WHERE s.datname = current_database() AND s.application_name = 'sst_A' AND l.locktype = 'advisory' AND l.objsubid = 1
      AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-steder-struktur', 0)")" = 0 ] \
  || fail "forløb 5: fortryd af et sæt uden stedtabeller tog strukturlåsen"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
[ "$(rc A)" = 0 ] || fail "forløb 5: A fejlede (rc $(rc A))"
! grep -qE 'ERROR|FATAL' "$out/$scen-A.log" || fail "forløb 5: A gav en fejl"
[ "$(a "SELECT indhold FROM public.note WHERE id = -8301")" = "Samtidignote" ] || fail "forløb 5: fortrydelsen gav ikke noten tilbage"
echo "forloeb5|A=0|ingen strukturlås for et sæt uden stedtabeller"

# --- Forløb 6 og 7 (Codex-review PR 1, fund 4): sted- og godssammenlægning samtidig ------------------------------------
# Majoratet M og gården G ligger begge på kildestedet P (M.id < G.id); gården X hører under M og har en ejer. E lægger X
# sammen i G (red_sammenlaeg_estate), S lægger P sammen i Q (red_sammenlaeg_sted). Uden strukturlåsen i E: E låser G,
# S låser M og venter på G, E omskriver X's hører_under til G → M, og vagten vil have M FOR SHARE: baglås (40P01). Nu tager
# E strukturlåsen før godsrækkerne, så den ene venter på den anden på daa-steder-struktur.
q -c "BEGIN" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8320, 'Godskilde', 'by'), (-8321, 'Godsmål', 'by'), (-8330, 'Godskilde to', 'by'), (-8331, 'Godsmål to', 'by')" \
  -c "INSERT INTO public.estate(id, navn, slags, sted_id) VALUES (-8324, 'Samtidigmajorat', 'grevskab', -8320), (-8323, 'Samtidiggård', 'gård', -8320), (-8322, 'Dubletgård', 'gård', NULL)" \
  -c "INSERT INTO public.estate(id, navn, slags, sted_id) VALUES (-8334, 'Samtidigmajorat to', 'grevskab', -8330), (-8333, 'Samtidiggård to', 'gård', -8330), (-8332, 'Dubletgård to', 'gård', NULL)" \
  -c "INSERT INTO public.person(id, visning_navn, levende) VALUES (-8320, 'Jens Godsejer', false), (-8330, 'Hans Godsejer', false)" \
  -c "INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-8320, 'estate', -8322, 'estate', -8324, 'hører_under'), (-8321, 'person', -8320, 'estate', -8322, 'ejer')" \
  -c "INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (-8330, 'estate', -8332, 'estate', -8334, 'hører_under'), (-8331, 'person', -8330, 'estate', -8332, 'ejer')" \
  -c "INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-8330, 'person', -8330, 'død', -8330)" \
  -c "COMMIT"
z_venter() {
  vent "SELECT EXISTS (SELECT 1 FROM pg_stat_activity s WHERE s.datname = current_database() AND s.application_name = 'sst_Z'
    AND s.query LIKE '%sst_test.signal%' AND s.state = 'active')"
}
blokeret_af() {
  vent "SELECT EXISTS (SELECT 1 FROM pg_stat_activity w JOIN pg_stat_activity b ON b.pid = ANY (pg_blocking_pids(w.pid))
    WHERE w.datname = current_database() AND w.application_name = 'sst_$1' AND b.application_name = 'sst_$2')"
}

# Forløb 6: godssammenlægningen først. Z holder X's ejerforhold, så E står inde i red_flyt_estate_relation (efter
# godsrækkerne); S startes og må vente på E — på strukturlåsen, ikke på G's række.
scen=forloeb6
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
start Z "BEGIN;
SELECT 1 FROM public.relation WHERE id = -8321 FOR UPDATE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
z_venter || fail "forløb 6: Z nåede ikke signal-løkken"
start E "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_estate(-8322, -8323) IS NOT NULL;
COMMIT;"
blokeret_af E Z || fail "forløb 6: E blev ikke blokeret af Z (ejerforholdet)"
start S "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_sted(-8320, -8321) IS NOT NULL;
COMMIT;"
blokeret_af S E || fail "forløb 6: S blev ikke blokeret af E"
s_paa_struktur=$(a "SELECT EXISTS (SELECT 1 FROM pg_stat_activity w JOIN pg_locks l ON l.pid = w.pid
    WHERE w.datname = current_database() AND w.application_name = 'sst_S' AND NOT l.granted AND l.locktype = 'advisory'
      AND l.objsubid = 1 AND ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('daa-steder-struktur', 0))")
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
! grep -q '40P01' "$out/$scen-E.log" "$out/$scen-S.log" || fail "forløb 6: baglås (40P01) mellem gods- og stedsammenlægning"
[ "$(rc Z)" = 0 ] || fail "forløb 6: Z fejlede (rc $(rc Z))"
[ "$(rc E)" = 0 ] || fail "forløb 6: E fejlede (rc $(rc E))"
[ "$(rc S)" = 0 ] || fail "forløb 6: S fejlede (rc $(rc S))"
! grep -qE 'ERROR|FATAL' "$out/$scen-E.log" "$out/$scen-S.log" || fail "forløb 6: en session gav en fejl"
[ "$s_paa_struktur" = t ] || fail "forløb 6: S ventede ikke på strukturlåsen hos E"
[ "$(a "SELECT count(*) FROM public.place WHERE id = -8320")" = 0 ] || fail "forløb 6: P findes stadig"
[ "$(a "SELECT string_agg(e.id || ':' || coalesce(e.sted_id::text, '-'), ',' ORDER BY e.id) FROM public.estate e WHERE e.id IN (-8324, -8323)")" = "-8324:-8321,-8323:-8321" ] \
  || fail "forløb 6: M og G ligger ikke på Q"
[ "$(a "SELECT r.subjekt_id || '>' || r.objekt_id FROM public.relation r WHERE r.id = -8320")" = "-8323>-8324" ] \
  || fail "forløb 6: X's hører_under blev ikke G's"
echo "forloeb6|Z=0|E=0|S=0|S ventede på daa-steder-struktur hos E|ingen 40P01"

# Forløb 7: stedsammenlægningen først. Z holder faktummet på P2, så S står ved fakta-låsene (efter strukturlåsen og
# godsrækkerne); E startes og venter på S på strukturlåsen, før den låser et gods.
scen=forloeb7
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
start Z "BEGIN;
SELECT 1 FROM public.fact WHERE id = -8330 FOR UPDATE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
z_venter || fail "forløb 7: Z nåede ikke signal-løkken"
start S "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_sted(-8330, -8331) IS NOT NULL;
COMMIT;"
blokeret_af S Z || fail "forløb 7: S blev ikke blokeret af Z (faktummet)"
start E "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_estate(-8332, -8333) IS NOT NULL;
COMMIT;"
observe E S daa-steder-struktur || fail "forløb 7: E blev ikke blokeret af S på strukturlåsen"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
finish
! grep -q '40P01' "$out/$scen-E.log" "$out/$scen-S.log" || fail "forløb 7: baglås (40P01) mellem sted- og godssammenlægning"
[ "$(rc Z)" = 0 ] || fail "forløb 7: Z fejlede (rc $(rc Z))"
[ "$(rc S)" = 0 ] || fail "forløb 7: S fejlede (rc $(rc S))"
[ "$(rc E)" = 0 ] || fail "forløb 7: E fejlede (rc $(rc E))"
! grep -qE 'ERROR|FATAL' "$out/$scen-E.log" "$out/$scen-S.log" || fail "forløb 7: en session gav en fejl"
[ "$(a "SELECT count(*) FROM public.place WHERE id = -8330")" = 0 ] || fail "forløb 7: P2 findes stadig"
[ "$(a "SELECT r.subjekt_id || '>' || r.objekt_id FROM public.relation r WHERE r.id = -8330")" = "-8333>-8334" ] \
  || fail "forløb 7: X2's hører_under blev ikke G2's"
echo "forloeb7|Z=0|S=0|E=0|E ventede på daa-steder-struktur hos S|ingen 40P01"

# --- Forløb 8 og 9 (Codex-review PR 1, runde 2): godsrunneren (R/godser-fase1.R) mod en stedsammenlægning ------------
# Runneren R tager fortryd/slet-låsen (delt) og strukturlåsen på sessionen FØR BEGIN ISOLATION LEVEL REPEATABLE READ,
# så LOCK TABLE estate, relation IN SHARE ROW EXCLUSIVE MODE, og kalder red_saet_estate på et gods, som sammenlægningen
# S (P3 → Q3) også rører. Uden strukturlåsen hos runneren: S låser godset FOR NO KEY UPDATE, R får tabellåsen og venter
# på godset, S's UPDATE estate venter på tabellåsen (40P01). Nu venter den ene på den anden på strukturlåsen.
q -c "BEGIN" \
  -c "INSERT INTO public.place(id, navn, type) VALUES (-8340, 'Runnerkilde', 'by'), (-8341, 'Runnermål', 'by'), (-8350, 'Runnerkilde to', 'by'), (-8351, 'Runnermål to', 'by')" \
  -c "INSERT INTO public.estate(id, navn, slags, sted_id) VALUES (-8340, 'Runnergård', 'gård', -8340), (-8350, 'Runnergård to', 'gård', -8350)" \
  -c "INSERT INTO public.person(id, visning_navn, levende) VALUES (-8350, 'Lars Runner', false)" \
  -c "INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-8350, 'person', -8350, 'død', -8350)" \
  -c "CREATE SEQUENCE sst_test.runner_signal MINVALUE 0 START 0" \
  -c "COMMIT"
# Runnerens signal er en sekvens: under REPEATABLE READ ser signal-løkken ikke en senere UPDATE af signaltabellen, men en
# sekvens læses uden om øjebliksbilledet.
runner_sql() { # runner_sql <gods-id> <nyt navn> <signalværdi>: runner-mønstret, venter på signalet før COMMIT
  printf '%s\n' "SELECT pg_advisory_lock_shared(hashtextextended('daa-fortryd-slet', 0)) IS NULL;" \
    "SELECT pg_advisory_lock(hashtextextended('daa-steder-struktur', 0)) IS NULL;" \
    "BEGIN ISOLATION LEVEL REPEATABLE READ;" \
    "LOCK TABLE public.estate, public.relation IN SHARE ROW EXCLUSIVE MODE;" \
    "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;" \
    "SELECT public.red_saet_estate($1, '$2', 'gård') IS NOT NULL;" \
    "DO \$v\$ BEGIN WHILE (SELECT last_value FROM sst_test.runner_signal) < $3 LOOP PERFORM pg_sleep(0.02); END LOOP; END \$v\$;" \
    "COMMIT;" \
    "SELECT pg_advisory_unlock(hashtextextended('daa-steder-struktur', 0)) AND pg_advisory_unlock_shared(hashtextextended('daa-fortryd-slet', 0));"
}

# Forløb 8: runneren først (holder strukturlåsen og tabellåsene, venter på signalet); S venter på strukturlåsen.
scen=forloeb8
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
start R "$(runner_sql -8340 'Runnergård omdøbt' 8)"
vent "SELECT EXISTS (SELECT 1 FROM pg_stat_activity s WHERE s.datname = current_database() AND s.application_name = 'sst_R'
    AND s.query LIKE '%sst_test.runner_signal%' AND s.state = 'active')" || fail "forløb 8: R nåede ikke signal-løkken"
start S "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_sted(-8340, -8341) IS NOT NULL;
COMMIT;"
observe S R daa-steder-struktur || fail "forløb 8: S blev ikke blokeret af runneren på strukturlåsen"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
a "SELECT setval('sst_test.runner_signal', 8)" >/dev/null
finish
! grep -q '40P01' "$out/$scen-R.log" "$out/$scen-S.log" || fail "forløb 8: baglås (40P01) mellem runner og stedsammenlægning"
[ "$(rc R)" = 0 ] || fail "forløb 8: R fejlede (rc $(rc R))"
[ "$(rc S)" = 0 ] || fail "forløb 8: S fejlede (rc $(rc S))"
! grep -qE 'ERROR|FATAL' "$out/$scen-R.log" "$out/$scen-S.log" || fail "forløb 8: en session gav en fejl"
[ "$(a "SELECT navn || '|' || sted_id FROM public.estate WHERE id = -8340")" = "Runnergård omdøbt|-8341" ] \
  || fail "forløb 8: godset har ikke runnerens navn og målets sted"
echo "forloeb8|R=0|S=0|S ventede på daa-steder-struktur hos runneren|ingen 40P01"

# Forløb 9: sammenlægningen først (Z holder faktummet på P4, så S står efter godsrækkerne med strukturlåsen); runneren
# venter på strukturlåsen på sessionen, før den tager øjebliksbillede og tabellåse.
scen=forloeb9
a "UPDATE sst_test.signal SET klar = false WHERE id = 1" >/dev/null
start Z "BEGIN;
SELECT 1 FROM public.fact WHERE id = -8350 FOR UPDATE;
DO \$v\$ BEGIN
  WHILE NOT (SELECT klar FROM sst_test.signal WHERE id = 1) LOOP PERFORM pg_sleep(0.02); END LOOP;
END \$v\$;
COMMIT;"
z_venter || fail "forløb 9: Z nåede ikke signal-løkken"
start S "BEGIN;
SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
SET LOCAL ROLE authenticated;
SELECT public.red_sammenlaeg_sted(-8350, -8351) IS NOT NULL;
COMMIT;"
blokeret_af S Z || fail "forløb 9: S blev ikke blokeret af Z (faktummet)"
start R "$(runner_sql -8350 'Runnergård to omdøbt' 9)"
observe R S daa-steder-struktur || fail "forløb 9: runneren blev ikke blokeret af S på strukturlåsen"
a "UPDATE sst_test.signal SET klar = true WHERE id = 1" >/dev/null
a "SELECT setval('sst_test.runner_signal', 9)" >/dev/null
finish
! grep -q '40P01' "$out/$scen-R.log" "$out/$scen-S.log" || fail "forløb 9: baglås (40P01) mellem stedsammenlægning og runner"
[ "$(rc Z)" = 0 ] || fail "forløb 9: Z fejlede (rc $(rc Z))"
[ "$(rc S)" = 0 ] || fail "forløb 9: S fejlede (rc $(rc S))"
[ "$(rc R)" = 0 ] || fail "forløb 9: R fejlede (rc $(rc R))"
! grep -qE 'ERROR|FATAL' "$out/$scen-R.log" "$out/$scen-S.log" || fail "forløb 9: en session gav en fejl"
[ "$(a "SELECT navn || '|' || sted_id FROM public.estate WHERE id = -8350")" = "Runnergård to omdøbt|-8351" ] \
  || fail "forløb 9: godset har ikke runnerens navn og målets sted"
echo "forloeb9|Z=0|S=0|R=0|runneren ventede på daa-steder-struktur hos S|ingen 40P01"

echo "OK test-steder-struktur-samtidig"
