#!/usr/bin/env bash
# Steder fase 4 (#602), Task 3: generatoren (tools/steder-fase4/generer.py) og datablokken mod en syntetisk base som CI's
# (tests/sql/evidence-promotion-bootstrap.sql → schema.sql → db-rls.sql) med den opdigtede fixtur
# tests/sql/fixtures/steder-fase4/ (seed.sql + afgoerelser.json, samlet.json, afvigelser.json).
# Brug: test-steder-fase4.sh <database-præfiks>   (fx … ci_steder_fase4)
#
# foer.json laves af seed-basen med tools/steder-fase4/foer.sql; generatorens private rod (STEDER_FASE4_PRIVAT_ROD) er
# en mktemp-mappe uden for repoet. Blokken køres med psql -1 (én transaktion). Scenarier, hver på sin kopi af basen:
#   A1  skrive-tilstand (generalprøve-flaget sat): bevis med tilstand=skriv og planens tal; eftertilstanden står som
#       planen (stikprøver på literaler: slettede kilder, flyttede fakta, et faktum flyttet til et nyt sted under en
#       genbrugt nøgle, nyt sted som forælder, godser, detaljer, anon);
#       samme blok på en kopi med forskudte sekvenser giver de samme FACIT-linjer, men andre kvitteringsdigests;
#   D   uden facit og uden flag → STEDER_FASE4_TILSTAND, intet ændret;
#   E   psql uden -1 → STEDER_FASE4_IKKE_EN_TRANSAKTION, intet ændret;
#   E2  standard_conforming_strings = off før filen → STEDER_FASE4_STANDARD_STRINGS, intet ændret;
#   U   en uid uden redaktionsprofil (egen generering) → STEDER_FASE4_AKTOER, intet ændret.
# Kun lokalt/CI. Ved succes droppes alle baser, scriptet selv oprettede (<præfiks>_base, _a1 …); ved fejl står de.
set -euo pipefail
name=${1:?database-præfiks}
base="${name}_base"
GEN=tools/steder-fase4/generer.py
FIX=tests/sql/fixtures/steder-fase4
RED_UID='22000000-0000-0000-0000-0000000000f4'
UDEN_UID='22000000-0000-0000-0000-0000000000f5'
tmp=$(mktemp -d)
priv=$(mktemp -d)
trap 'rm -rf "$tmp" "$priv"' EXIT
export STEDER_FASE4_PRIVAT_ROD="$priv"
oprettet=()
ok=()
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
koer() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}" 2>&1; }
fail() { echo "STEDER_FASE4_FAIL: $1" >&2; exit 1; }
har() { grep -qF -- "$2" <<<"$1" || { echo "$1" >&2; fail "$3"; }; }
ny() { createdb -T "$base" "$1"; oprettet+=("$1"); }
# Fingeraftryk af domænet og revisionen: md5 af sorterede udtræk + antal ændringssæt.
aftryk() {
  a "$1" "SELECT md5(concat_ws('#',
    (SELECT string_agg(concat_ws('|', id, navn, type, parent_id, lat, lon, wikidata_qid), ',' ORDER BY id) FROM public.place),
    (SELECT string_agg(concat_ws('|', id, place_id, navneform, detalje, opslag), ',' ORDER BY id) FROM public.place_navneform),
    (SELECT string_agg(concat_ws('|', fact_id, navneform_id), ',' ORDER BY fact_id) FROM public.fact_stedform),
    (SELECT string_agg(concat_ws('|', id, sted_id), ',' ORDER BY id) FROM public.fact),
    (SELECT string_agg(concat_ws('|', id, sted_id, godssted_id), ',' ORDER BY id) FROM public.estate)))
    || ':' || (SELECT count(*) FROM public.change_set)"
}
uaendret() { [ "$(aftryk "$1")" = "$FOER_AFTRYK" ] || fail "$2: basen er ændret"; }

# Basen: som CI, plus fixturen (committet).
createdb "$base"; oprettet+=("$base")
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do
  PGOPTIONS='-c client_min_messages=warning' psql -X -q -v ON_ERROR_STOP=1 -d "$base" -f "$f" >/dev/null \
    || fail "basen: $f fejlede"
done
q "$base" -f "$FIX/seed.sql"
[ "$(a "$base" "SELECT count(*) FROM public.profiles WHERE rolle = 'redaktion'")" = 1 ] || fail "ventede præcis én redaktionsprofil"
FOER_AFTRYK=$(aftryk "$base")

# foer.json fra seed-basen (read-only) og generering i den private rod.
env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$base" -f tools/steder-fase4/foer.sql > "$tmp/foer.json"
[ "$(aftryk "$base")" = "$FOER_AFTRYK" ] || fail "foer.sql ændrede basen"
gen() { python3 -I "$GEN" "$FIX/afgoerelser.json" "$FIX/samlet.json" "$FIX/afvigelser.json" "$tmp/foer.json" "$1" "$2"; }
out=$(gen "$priv/ud" "$RED_UID") || { echo "$out" >&2; fail "generer.py fejlede"; }
[ "$(wc -l <<<"$out" | tr -d ' ')" = 2 ] && [ "$(grep -cxE '[0-9a-f]{64}' <<<"$out")" = 2 ] || { echo "$out" >&2; fail "generer.py skal udskrive præcis to shaer"; }
PLAN_SHA=$(sed -n 1p <<<"$out"); BLOK_SHA=$(sed -n 2p <<<"$out")
if command -v sha256sum >/dev/null; then sumc() { (cd "$1" && sha256sum -c "$2"); }; else sumc() { (cd "$1" && shasum -a 256 -c "$2"); }; fi
[ "$(sumc "$priv/ud" plan.json.sha256)" = "plan.json: OK" ] || fail "plan.json.sha256 passer ikke"
[ "$(sumc "$priv/ud" datablok.sql.sha256)" = "datablok.sql: OK" ] || fail "datablok.sql.sha256 passer ikke"
grep -qF "$PLAN_SHA  plan.json" "$priv/ud/plan.json.sha256" || fail "plan.json.sha256 har ikke generatorens sha"
grep -qF "$BLOK_SHA  datablok.sql" "$priv/ud/datablok.sql.sha256" || fail "datablok.sql.sha256 har ikke generatorens sha"
[ "$(stat -c %a "$priv/ud/datablok.sql" 2>/dev/null || stat -f %Lp "$priv/ud/datablok.sql")" = 600 ] || fail "datablok.sql er ikke 0600"
BLOK="$priv/ud/datablok.sql"
! grep -qiE '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK)[[:space:]]*;' "$BLOK" || fail "datablokken har BEGIN/COMMIT/ROLLBACK"
! grep -qE '^[[:space:]]*\\' "$BLOK" || fail "datablokken har en psql-metakommando"
echo "datablok: $(grep -c '^-- KALD ' "$BLOK") kald"
INPUT=$(python3 -I -c 'import hashlib,sys; print(",".join(hashlib.sha256(open(p,"rb").read()).hexdigest() for p in sys.argv[1:]))' \
  "$FIX/afgoerelser.json" "$FIX/samlet.json" "$FIX/afvigelser.json" "$tmp/foer.json")
BEVIS_SKRIV="STEDER_FASE4_BEVIS tilstand=skriv input=$INPUT plan=$PLAN_SHA kald=18 saet=14"
FLAG="SET app.steder_fase4_generalproeve = 'ja'"

# --- A1: skrive-tilstand ---------------------------------------------------------------------------------------------
ny "${name}_a1"
r=$(koer "${name}_a1" -1 -c "$FLAG" -f "$BLOK") || { echo "$r" >&2; fail "A1: blokken fejlede"; }
sidste=$(tail -1 <<<"$r")
har "$sidste" "$BEVIS_SKRIV " "A1: bevislinjen er ikke sidst eller har forkerte tal"
har "$sidste" " detaljer=10 offentlige=8" "A1: detaljer/offentlige i beviset"
[ "$(grep -c '^STEDER_FASE4_KVITTERING ' <<<"$r")" = 14 ] || fail "A1: ventede 14 kvitteringslinjer"
[ "$(grep -c '^STEDER_FASE4_FACIT ' <<<"$r")" -gt 14 ] || fail "A1: for få FACIT-linjer"
grep -qF 'STEDER_FASE4_FACIT 18 fact UPDATE -138 ' <<<"$r" || fail "A1: flytningen af -138 til et nyt sted mangler i facit"
db="${name}_a1"
[ "$(a "$db" "SELECT count(*) FROM public.place WHERE id IN (-5,-6,-10,-12,-17,-19)")" = 0 ] || fail "A1: en sammenlægningskilde eller et tomt relativt sted findes stadig"
[ "$(a "$db" "SELECT count(*) FROM public.place WHERE id = -7 AND type = 'relativ_henvisning'")" = 1 ] || fail "A1: det relative sted med et uafklaret faktum er væk"
[ "$(a "$db" "SELECT string_agg(id || '=' || sted_id, ',' ORDER BY id) FROM public.fact WHERE id IN (-124,-121,-114,-113,-112,-110)")" \
  = "-124=-11,-121=-11,-114=-7,-113=-4,-112=-8,-110=-4" ] || fail "A1: faktaenes steder"
[ "$(a "$db" "SELECT p.navn || '|' || p.type || '|' || p.parent_id FROM public.place p JOIN public.place b ON b.parent_id = p.id WHERE b.id = -16")" \
  = "Testshire|region|-1" ] || fail "A1: -16 skal have det nye sted Testshire som forælder"
[ "$(a "$db" "SELECT p.navn || '|' || p.type || '|' || p.parent_id FROM public.place p JOIN public.fact f ON f.sted_id = p.id WHERE f.id = -138 AND p.id > 0")" \
  = "Testby Kirkegård|bygning|-2" ] || fail "A1: -138 skal stå på det nye sted under det genbrugte -2"
[ "$(a "$db" "SELECT navn FROM public.place WHERE id = -8") / $(a "$db" "SELECT navn FROM public.place WHERE id = -15")" \
  = "Testby Kirke / Gammel Testrup" ] || fail "A1: omdøbningerne"
[ "$(a "$db" "SELECT string_agg(id || ':' || sted_id || ':' || godssted_id, ',' ORDER BY id) FROM public.estate")" \
  = "-202:-3:-9,-201:-11:-9" ] || fail "A1: godserne"
[ "$(a "$db" "SELECT parent_id FROM public.place WHERE id = -13")" = "-11" ] || fail "A1: barnet -13 er ikke omhængt"
[ "$(a "$db" "SELECT string_agg(fact_id || ':' || detalje, ',' ORDER BY fact_id) FROM public.fact_steddetalje WHERE fact_id IN (-116,-113,-108)")" \
  = "-116:muret gravhvælving,-113:koret,-108:koret" ] || fail "A1: detaljerne (privilegeret)"
anon=$(env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -c "SET ROLE anon" \
  -c "SELECT string_agg(fact_id::text, ',' ORDER BY fact_id) FROM public.fact_steddetalje WHERE fact_id IN (-116,-113,-108)")
[ "$anon" = "-108" ] || fail "A1: anon ser andet end det offentlige faktum (${anon})"
[ "$(a "$db" "SELECT count(*) FROM public.change_set WHERE operation = 'steder' AND actor_id = '$RED_UID'")" = 14 ] || fail "A1: ventede 14 steder-sæt"
[ "$(a "$db" "SELECT opslag FROM public.place_navneform WHERE place_id = -18 AND navneform = 'Testmark og Testskov'")" = f ] || fail "A1: opslag_false"

# Facit er uafhængig af sekvenserne: forskudte id'er giver samme FACIT-linjer, men andre kvitteringsdigests.
ny "${name}_a1b"
a "${name}_a1b" "SELECT setval(pg_get_serial_sequence('public.place','id'), 17), setval(pg_get_serial_sequence('public.place_navneform','id'), 17), setval(pg_get_serial_sequence('public.change_set','id'), 17)" >/dev/null
r2=$(koer "${name}_a1b" -1 -c "$FLAG" -f "$BLOK") || { echo "$r2" >&2; fail "A1: blokken fejlede på kopien med forskudte sekvenser"; }
har "$(tail -1 <<<"$r2")" "$BEVIS_SKRIV " "A1: bevis på kopien med forskudte sekvenser"
[ "$(grep '^STEDER_FASE4_FACIT ' <<<"$r")" = "$(grep '^STEDER_FASE4_FACIT ' <<<"$r2")" ] || fail "A1: FACIT afhænger af sekvenserne"
[ "$(grep '^STEDER_FASE4_KVITTERING ' <<<"$r" | awk '{print $NF}')" != "$(grep '^STEDER_FASE4_KVITTERING ' <<<"$r2" | awk '{print $NF}')" ] \
  || fail "A1: kvitteringsdigesten skal følge de rigtige id'er"
ok+=(A1)

# --- D: uden facit og uden flag --------------------------------------------------------------------------------------
ny "${name}_d"
if r=$(koer "${name}_d" -1 -f "$BLOK"); then echo "$r" >&2; fail "D: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_TILSTAND" "D: ventede STEDER_FASE4_TILSTAND"
uaendret "${name}_d" D
ok+=(D)

# --- E: uden én transaktion ------------------------------------------------------------------------------------------
ny "${name}_e"
if r=$(koer "${name}_e" -c "$FLAG" -f "$BLOK"); then echo "$r" >&2; fail "E: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_IKKE_EN_TRANSAKTION" "E: ventede STEDER_FASE4_IKKE_EN_TRANSAKTION"
uaendret "${name}_e" E
ok+=(E)

# --- E2: standard_conforming_strings = off ---------------------------------------------------------------------------
ny "${name}_e2"
if r=$(koer "${name}_e2" -1 -c 'SET standard_conforming_strings = off' -c "$FLAG" -f "$BLOK"); then echo "$r" >&2; fail "E2: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_STANDARD_STRINGS" "E2: ventede STEDER_FASE4_STANDARD_STRINGS"
uaendret "${name}_e2" E2
ok+=(E2)

# --- U: uid uden redaktionsprofil ------------------------------------------------------------------------------------
out=$(gen "$priv/ud_u" "$UDEN_UID") || { echo "$out" >&2; fail "U: generer.py fejlede"; }
ny "${name}_u"
if r=$(koer "${name}_u" -1 -c "$FLAG" -f "$priv/ud_u/datablok.sql"); then echo "$r" >&2; fail "U: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_AKTOER" "U: ventede STEDER_FASE4_AKTOER"
uaendret "${name}_u" U
ok+=(U)

for d in "${oprettet[@]}"; do dropdb "$d"; done
echo "OK: ${ok[*]}"
