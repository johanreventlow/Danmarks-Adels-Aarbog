#!/usr/bin/env bash
# Tillægskernen (#883) på friske baser. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-kerne.sh <database-præfiks>
# 1) To baser med samme data, men hver sin sortering (serverens egen og ICU på dansk), skal give samme kontrolsum: et ark laves på en kopi
#    og efterprøves i prod. 2) Gruppen udsnit i begge og i en tredje base med C: ordgrænserne må ikke afhænge af sorteringen. 3) De øvrige grupper i
#    test-tillaeg-kerne.sql på den første base. Udgivelse bruger en fjerde base, så to forbindelser kan se fixturen.
# Baserne bevares til inspektion: <præfiks>_libc · <præfiks>_icu · <præfiks>_c · <præfiks>_u · <præfiks>_g · <præfiks>_n · <præfiks>_d · <præfiks>_np · <præfiks>_nf · <præfiks>_nb · <præfiks>_nu · <præfiks>_p · <præfiks>_f · <præfiks>_v · <præfiks>_r · <præfiks>_fl.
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
opret() {  # <base> [createdb-argumenter]
  createdb "${@:2}" "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$1 kunne ikke oprettes"; }
}
byg() {  # <base>
  q "$1" -f schema.sql -f db-rls.sql > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$1 kunne ikke bygges"; }
}
sortering() { q "$1" -At -c "SELECT string_agg(x, '' ORDER BY x) FROM unnest(ARRAY['B','a','A','b','å','z']) x"; }
kontrolsum() {
  q "$1" -At -v gruppe=sum -f tests/sql/test-tillaeg-kerne.sql 2> "$tmp/sum.log" | grep -E '^SUM [0-9a-f]{64}$' || { tail -5 "$tmp/sum.log" >&2; fail "ingen sum fra $1"; }
}
a="${name}_libc"; b="${name}_icu"; c="${name}_c"
# Rollerne er fælles for hele serveren: opret dem én base ad gangen, før baserne bygges samtidig.
opret "$a"; opret "$c" -T template0 --locale=C; opret "$b" -T template0 --locale-provider=icu --icu-locale=da-DK --locale=C
byg "$a" & pid=$!
byg "$c" & pid_c=$!
byg "$b"
wait "$pid" || fail "$a kunne ikke bygges"; wait "$pid_c" || fail "$c kunne ikke bygges"

# Summen først: id'erne er kun ens, mens ingen anden prøve har brugt basernes tællere.
[ "$(sortering "$a")" != "$(sortering "$b")" ] || fail "de to baser sorterer ens; prøven beviser intet"
sum_a=$(kontrolsum "$a"); sum_b=$(kontrolsum "$b")
[ -n "$sum_a" ] && [ "$sum_a" = "$sum_b" ] || fail "kontrolsummen afhænger af basens sortering"
echo "OK 1 samme kontrolsum i to baser med hver sin sortering"

gruppe_ok() {  # <base> <gruppe>
  q "$1" -v gruppe="$2" -f tests/sql/test-tillaeg-kerne.sql > "$tmp/gruppe.log" 2>&1 || { tail -8 "$tmp/gruppe.log" >&2; fail "gruppen $2 er rød i $1"; }
  grep -E "^OK tillaeg-kerne: $2 \([0-9]+\)$" "$tmp/gruppe.log" || fail "gruppen $2 nåede ikke til enden i $1"
}
for base in "$a" "$b" "$c"; do gruppe_ok "$base" udsnit; done
echo "OK 2 samme udsnit i tre baser med hver sin sortering"
for base in "$a" "$b" "$c"; do gruppe_ok "$base" nye_navneled; done
for gruppe in status art binding; do gruppe_ok "$a" "$gruppe"; done
u="${name}_u"
opret "$u"; byg "$u"
gruppe_ok "$u" udgivelse
g="${name}_g"
opret "$g"; byg "$g"
gruppe_ok "$g" godkendelse
n="${name}_n"
opret "$n"; byg "$n"
gruppe_ok "$n" nye_godkendelse
d="${name}_d"
opret "$d"; byg "$d"
gruppe_ok "$d" nye_dublet
grep -E '^VARIGHED nye_dublet: [0-9.]+ s$' "$tmp/gruppe.log" || fail "gruppen nye_dublet målte ingen varighed"
np="${name}_np"
opret "$np"; byg "$np"
gruppe_ok "$np" nye_person
nf="${name}_nf"
opret "$nf"; byg "$nf"
gruppe_ok "$nf" nye_familie
nb="${name}_nb"
opret "$nb"; byg "$nb"
gruppe_ok "$nb" nye_barn
nu="${name}_nu"
opret "$nu"; byg "$nu"
gruppe_ok "$nu" nye_udgivelse
nr="${name}_nr"
opret "$nr"; byg "$nr"
gruppe_ok "$nr" nye_fortryd
ns="${name}_ns"
opret "$ns"; byg "$ns"
gruppe_ok "$ns" nye_slet
p="${name}_p"
opret "$p"; byg "$p"
gruppe_ok "$p" person
f="${name}_f"
opret "$f"; byg "$f"
q "$f" -v gruppe=faktum -f tests/sql/test-tillaeg-kerne.sql > "$tmp/faktum.log" 2>&1 || { tail -12 "$tmp/faktum.log" >&2; fail "gruppen faktum er rød i $f"; }
grep -E '^OK tillaeg-kerne: faktum \(10\)$' "$tmp/faktum.log" || fail "gruppen faktum nåede ikke til enden"
grep -E '^VARIGHED faktum: [0-9.]+ s$' "$tmp/faktum.log" || fail "gruppen faktum målte ingen varighed"
grep -E '^VARIGHED faktum, 200 oplysninger: [0-9.]+ s$' "$tmp/faktum.log" || fail "gruppen faktum målte ikke den lille mængde"
v="${name}_v"
opret "$v"; byg "$v"
gruppe_ok "$v" vielse
grep -E '^OK tillaeg-kerne: vielse \(10\)$' "$tmp/gruppe.log" || fail "gruppen vielse nåede ikke til enden"
grep -E '^VARIGHED vielse: [0-9.]+ s$' "$tmp/gruppe.log" || fail "gruppen vielse målte ingen varighed"
r="${name}_r"
opret "$r"; byg "$r"
gruppe_ok "$r" fortryd
grep -E '^OK tillaeg-kerne: fortryd \(18\)$' "$tmp/gruppe.log" || fail "gruppen fortryd nåede ikke til enden"
[ "$(grep -cE '^VARIGHED fortryd, (prøvekørsel|endelig): [0-9.]+ s$' "$tmp/gruppe.log")" = 2 ] || fail "gruppen fortryd målte ikke begge kørsler"
grep -E '^VARIGHED fortryd' "$tmp/gruppe.log"
fl="${name}_fl"
opret "$fl"; byg "$fl"
gruppe_ok "$fl" frist_lukkes
grep -E '^OK tillaeg-kerne: frist_lukkes \(9\)$' "$tmp/gruppe.log" || fail "gruppen frist_lukkes nåede ikke til enden"
echo "OK test-tillaeg-kerne"
