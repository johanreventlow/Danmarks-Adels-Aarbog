#!/usr/bin/env bash
# 7b L1b PR 3, Task 16b: to-sessionstest af importfortrydelsen med de rigtige writere. Brug fra repo-roden:
#   bash tests/sql/test-import-fortryd-to-sessioner-fortryd.sh <database-præfiks>
# Egen syntetisk base <præfiks>_f (bootstrap + schema.sql + db-rls.sql), som droppes til sidst. Session A (fortryd-to-sessioner-a.sql)
# committer en importopsætning og kører en rigtig aktivering, en rigtig skjul igen og en rigtig fortrydelse af hele importen i committede
# transaktioner, som hver holdes åben i to sekunder efter writeren. Samtidig kører redaktørsessioner (fortryd-to-sessioner-b.sql, én
# psql-proces pr. kald): red_fortryd_change_set på et samme_som-sæt under aktiveringen og under fortrydelsen (fortryd_samme_som_under_import),
# en anden redaktørs fortrydelse af samme import (kaploeb_to_sessioner) og red_slet_person_helt på en af importens personer
# (ingen_deadlock_med_personsletning). Testen kræver: ingen 40P01 eller låsetimeout, alle sessioner færdige uden psql-fejl, kaldene reelt
# blokeret af A (>= 1000 ms), samme_som-fortrydelserne lykkedes bagefter, kapløbs-fortrydelsen afvist med en forretningsfejl, og effekterne
# står bagefter (importen fortrudt, personerne væk).
set -uo pipefail
name=${1:?database-praefiks}
fail() { echo "IMPORT_FORTRYD_TO_SESSIONER_FORTRYD_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,50}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
db="${name}_f"
tmp=$(mktemp -d)
export T2S_F="$tmp/f"
cleanup() { rm -rf "$tmp"; dropdb --if-exists "$db" 2>/dev/null; }
trap cleanup EXIT
dropdb --if-exists "$db" 2>/dev/null
createdb "$db" || fail "createdb"
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@"; }
q -f tests/sql/evidence-promotion-bootstrap.sql > /dev/null || fail "bootstrap"
q -f schema.sql > /dev/null 2>"$tmp/schema.err" || { tail -5 "$tmp/schema.err" >&2; fail "schema.sql"; }
q -f db-rls.sql > /dev/null 2>>"$tmp/schema.err" || { tail -5 "$tmp/schema.err" >&2; fail "db-rls.sql"; }

bkald() {  # runde kald
  psql -X -v ON_ERROR_STOP=1 -v runde="$1" -v kald="$2" -d "$db" -f "$D/fortryd-to-sessioner-b.sql" > "$tmp/b$1-$2.log" 2>&1
  echo "B_EXIT $2 runde $1: $?" >> "$tmp/b$1-$2.log"
}
brunde() {
  local n=$1; shift
  local i=0
  while [ ! -f "$T2S_F.klar$n" ] && [ $i -lt 1800 ]; do sleep 0.1; i=$((i+1)); done
  local pids=() k
  for k in "$@"; do bkald "$n" "$k" & pids+=($!); done
  wait "${pids[@]}"
  touch "$T2S_F.b$n"
}
( brunde 1 samme_som; touch "$T2S_F.klar2" "$T2S_F.b2"; brunde p pre; brunde 3 samme_som kaploeb slet ) &
bpid=$!
( cd "$D" && psql -X -v ON_ERROR_STOP=1 -d "$db" -f fortryd-to-sessioner-a.sql ) > "$tmp/a.log" 2>&1
arc=$?
touch "$T2S_F.klar1" "$T2S_F.klar3" "$T2S_F.klarp" "$T2S_F.b1" "$T2S_F.b3" "$T2S_F.bp"
wait $bpid
cat "$tmp"/a.log "$tmp"/b*.log | grep -E "A_OK|A_WRITER|B_RESULT|B_EXIT|ERROR|deadlock" || true
[ $arc -eq 0 ] || fail "session A fejlede (exit $arc)"
if grep -qiE "40P01|deadlock detected|55P03" "$tmp"/a.log "$tmp"/b*.log; then fail "deadlock eller låsetimeout"; fi
grep -q "A_WRITER_FAERDIG aktivering" "$tmp/a.log" || fail "aktiveringen kørte ikke"
grep -q "A_WRITER_FAERDIG fortryd" "$tmp/a.log" || fail "fortrydelsen kørte ikke"
for f in b1-samme_som b3-samme_som b3-kaploeb b3-slet; do
  [ -f "$tmp/$f.log" ] || fail "session $f kørte ikke"
  grep -qE "B_EXIT .* runde [13]: 0" "$tmp/$f.log" || fail "session $f fejlede"
done
# fortryd_samme_som_under_import: begge samme_som-fortrydelser venter på A og lykkes bagefter.
for f in b1-samme_som b3-samme_som; do
  grep -qE "B_RESULT samme_som ok [0-9]+" "$tmp/$f.log" || fail "B's samme_som lykkedes ikke ($f)"
done
# kaploeb_to_sessioner: den anden fortrydelse afvises med en forretningsfejl (ikke 40P01, 55P03) efter at have ventet på A.
grep -qE "B_RESULT kaploeb fejl:[0-9A-Z]{5} [0-9]+" "$tmp/b3-kaploeb.log" || fail "kapløbsfortrydelsens udfald afviger"
# ingen_deadlock_med_personsletning: personsletningen venter på A og afvises eller lykkes uden deadlock.
grep -qE "B_RESULT slet (ok|fejl:[0-9A-Z]{5}) [0-9]+" "$tmp/b3-slet.log" || fail "personsletningens udfald mangler"
for f in b1-samme_som b3-samme_som b3-kaploeb b3-slet; do
  k=${f#b?-}
  ms=$(grep -E "B_RESULT $k " "$tmp/$f.log" | tail -1 | awk '{print $NF}')
  [ "${ms:-0}" -ge 1000 ] || fail "B's $k ($f) var ikke blokeret af A (${ms:-0} ms)"
done
# B52b, B44b: personsletningen af en fremmed person og red_decide_relation_interpretations startede FØR A's fortrydelse og holdt låsene.
[ -f "$tmp/bp-pre.log" ] || fail "pre-sessionen kørte ikke"
grep -qE "B_EXIT pre runde p: 0" "$tmp/bp-pre.log" || fail "pre-sessionen fejlede"
grep -q "B_RESULT pre ok" "$tmp/bp-pre.log" || fail "pre-sessionens personsletning og beslutning lykkedes ikke"
grep -q "A_OK runde 3a" "$tmp/a.log" || fail "A ventede ikke på pre-sessionen"
grep -q "A_OK runde 3 effekt: status=fortrudt personer_vaek=true" "$tmp/a.log" || fail "effekten efter fortrydelsen afviger"
echo "OK test-import-fortryd-to-sessioner-fortryd ($db)"
