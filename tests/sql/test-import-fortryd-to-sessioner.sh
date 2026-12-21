#!/usr/bin/env bash
# 7b L1b PR 3, Task 15b (fix 1; N4/I2): to-sessionstest med de rigtige writere. Brug fra repo-roden:
#   bash tests/sql/test-import-fortryd-to-sessioner.sh <database-præfiks>
# Egen syntetisk base <præfiks>_a (bootstrap + schema.sql + db-rls.sql), som droppes til sidst. Session A (to-sessioner-a.sql) committer en
# importopsætning og kører en rigtig aktivering og en rigtig skjul igen i to committede transaktioner, som hver holdes åben i to sekunder
# efter writeren. Samtidig kører redaktørsessioner (to-sessioner-b.sql, én psql-proces pr. kald) red_set_koen, red_set_privat,
# red_samme_som og en narrativ-writer på importens personer og record. Testen kræver: ingen 40P01 eller låsetimeout, alle sessioner
# færdige uden fejl, koen og samme_som reelt blokeret af A (>= 1000 ms) og lykkedes bagefter, narrativ-writeren afvist med en forretningsfejl,
# og effekterne står bagefter (importens status, koen, samme_som-linket, staged).
set -uo pipefail
name=${1:?database-praefiks}
fail() { echo "IMPORT_FORTRYD_TO_SESSIONER_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,50}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
db="${name}_a"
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

# Redaktørsessionerne: pr. runde venter de på A's flag, kører samtidigt (én proces pr. kald), og bagefter signalerer en til A.
bkald() {  # runde kald
  psql -X -v ON_ERROR_STOP=1 -v runde="$1" -v kald="$2" -d "$db" -f "$D/to-sessioner-b.sql" > "$tmp/b$1-$2.log" 2>&1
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
( brunde 1 koen privat samme_som; brunde 2 koen privat; brunde 3 narrativ ) &
bpid=$!
psql -X -v ON_ERROR_STOP=1 -d "$db" -f "$D/to-sessioner-a.sql" > "$tmp/a.log" 2>&1
arc=$?
# Slip B løs, hvis A fejlede, så den ikke hænger.
touch "$T2S_F.klar1" "$T2S_F.klar2" "$T2S_F.klar3" "$T2S_F.b1" "$T2S_F.b2" "$T2S_F.b3"
wait $bpid
cat "$tmp"/a.log "$tmp"/b*.log | grep -E "A_OK|A_WRITER|B_RESULT|B_EXIT|ERROR|deadlock" || true
[ $arc -eq 0 ] || fail "session A fejlede (exit $arc)"
if grep -qiE "40P01|deadlock detected|55P03" "$tmp"/a.log "$tmp"/b*.log; then fail "deadlock eller låsetimeout"; fi
grep -q "A_WRITER_FAERDIG aktivering" "$tmp/a.log" || fail "aktiveringen kørte ikke"
grep -q "A_WRITER_FAERDIG skjul" "$tmp/a.log" || fail "skjul kørte ikke"
for f in b1-koen b1-privat b1-samme_som b2-koen b2-privat b3-narrativ; do
  [ -f "$tmp/$f.log" ] || fail "session $f kørte ikke"
  grep -qE "B_EXIT .* runde [123]: 0" "$tmp/$f.log" || fail "session $f fejlede"
done
for f in b1-koen b1-privat b1-samme_som b2-koen b2-privat; do
  k=${f#b?-}
  grep -qE "B_RESULT $k ok [0-9]+" "$tmp/$f.log" || fail "B's $k lykkedes ikke ($f)"
done
# Narrativ-writeren afvises med en forretningsfejl (ikke 40P01, 55P03): ok er ikke muligt med en forkert sha.
for f in b3-narrativ; do
  grep -qE "B_RESULT narrativ fejl:[0-9A-Z]{5} [0-9]+" "$tmp/$f.log" || fail "narrativ-writerens udfald afviger ($f)"
done
# De skrivende redaktørkald var reelt blokeret af A's lås (change_set ACCESS EXCLUSIVE, advisory) og lykkedes først bagefter.
for f in b1-koen b1-samme_som b2-koen b3-narrativ; do
  k=${f#b?-}
  ms=$(grep -E "B_RESULT $k " "$tmp/$f.log" | tail -1 | awk '{print $NF}')
  [ "${ms:-0}" -ge 1000 ] || fail "B's $k ($f) var ikke blokeret af A (${ms:-0} ms)"
done
grep -q "A_OK runde 1 effekt: status=publiceret koen_a=mand samme_som=1 staged_a=false" "$tmp/a.log" || fail "effekten efter aktiveringen afviger"
grep -q "A_OK runde 2 effekt: status=skjult igen koen_a=kvinde staged_a=true staged_alle=true" "$tmp/a.log" || fail "effekten efter skjul afviger"
grep -q "A_OK runde 3 effekt: status=publiceret staged_a=false" "$tmp/a.log" || fail "effekten efter genaktiveringen afviger"
echo "OK test-import-fortryd-to-sessioner ($db)"
