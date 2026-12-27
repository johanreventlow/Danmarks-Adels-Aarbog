#!/usr/bin/env bash
# Tillægskernen (#883) på friske baser. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-kerne.sh <database-præfiks>
# 1) To baser med samme data, men hver sin sortering (serverens egen og ICU på dansk), skal give samme kontrolsum: et ark laves på en kopi
#    og efterprøves i prod. 2) Grupperne i test-tillaeg-kerne.sql på den første base.
# Baserne bevares til inspektion: <præfiks>_libc · <præfiks>_icu.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_KERNE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,57}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
byg() {  # <base> [createdb-argumenter]
  createdb "${@:2}" "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$1 kunne ikke bygges"; }
}
sortering() { q "$1" -At -c "SELECT string_agg(x, '' ORDER BY x) FROM unnest(ARRAY['B','a','A','b','å','z']) x"; }
kontrolsum() {
  q "$1" -At -v gruppe=sum -f tests/sql/test-tillaeg-kerne.sql 2> "$tmp/sum.log" | grep -E '^SUM [0-9a-f]{64}$' || { tail -5 "$tmp/sum.log" >&2; fail "ingen sum fra $1"; }
}
a="${name}_libc"; b="${name}_icu"
byg "$a" & pid=$!
byg "$b" -T template0 --locale-provider=icu --icu-locale=da-DK --locale=C
wait "$pid" || fail "$a kunne ikke bygges"

# Summen først: id'erne er kun ens, mens ingen anden prøve har brugt basernes tællere.
[ "$(sortering "$a")" != "$(sortering "$b")" ] || fail "de to baser sorterer ens; prøven beviser intet"
sum_a=$(kontrolsum "$a"); sum_b=$(kontrolsum "$b")
[ -n "$sum_a" ] && [ "$sum_a" = "$sum_b" ] || fail "kontrolsummen afhænger af basens sortering"
echo "OK 1 samme kontrolsum i to baser med hver sin sortering"

for gruppe in status; do
  q "$a" -v gruppe="$gruppe" -f tests/sql/test-tillaeg-kerne.sql > "$tmp/$gruppe.log" 2>&1 || { tail -8 "$tmp/$gruppe.log" >&2; fail "gruppen $gruppe er rød"; }
  grep -E "^OK tillaeg-kerne: $gruppe \([0-9]+\)$" "$tmp/$gruppe.log" || fail "gruppen $gruppe nåede ikke til enden"
done
echo "OK test-tillaeg-kerne"
