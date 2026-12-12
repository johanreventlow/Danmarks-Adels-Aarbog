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
#   A-fortryd  fortryd.py af A1-kvitteringerne: hele kørslen (14 sæt) giver domænet tilbage (md5 af place, navneformer,
#       koblinger, fakta og godser lig før-kopien); samme fil igen afvises; én afgørelse (--afgoerelse) fortryder kun sine
#       sæt; en afvigelse på et berørt sted stopper fortrydelsen (STEDER_FASE4_EFTER: fortryd);
#   A2  generalprøvens facit (generer.py --facit/--facit-sql) mod en kopi med forskudte sekvenser og en anden fysisk
#       rækkefølge af en kildes fakta: sammenligningstilstand, bevis med tilstand=sammenlign; kontrol af, at faktahændelsernes
#       seq-rækkefølge faktisk er en anden end i A1 (ellers er scenariet ugyldigt);
#   A3  sammenligning med extra_float_digits = 0 og en anden TimeZone i sessionen (prods server har 0/UTC): samme bevis,
#       fordi blokken selv låser indstillingerne, og snapshots har koordinaterne uafkortet (#699);
#   A-kaede  hver afgørelse fortrydes for sig (senest udførte først) -> domænet lig før-kopien;
#   A-afvigelse  en række i en afgørelses omfang ændres efter kørslen -> dens fortrydelse stopper med EFTER: fortryd;
#   B   et faktum flyttet ind på en kilde efter foer.json -> STEDER_FASE4_FOERBILLEDE, intet ændret;
#   C   facit med én ændret digest -> STEDER_FASE4_EFTER: kald, intet ændret;
#   F   synlighed: levende/privat faktum har detaljer, anon ser præcis den offentlige mængde; en plan, der gør det levende
#       faktum offentligt, stoppes (STEDER_FASE4_EFTER: gdpr);
#   M   sammenlægning ind i et sted under et nyt sted (egen plan): generalprøve, derefter sammenligning med forskudte sekvenser;
#   G   efter A1 slettes personen bag et flyttet faktum helt (red_slet_person_helt) → fortrydelsen afvises med
#       STEDER_FASE4_FORTRYD_KVITTERING, intet fortrudt;
#   P   prod-skabelonen (STEDER_FASE4_PROD_TEST=1): forkert sha, fremmed facit.sql, generalprøve-flag i PGOPTIONS og fjern
#       vært stopper før forbindelse; tør kørsel (bevis, intet ændret); --jeg-mener-det (markørfil 0600, bevis, 14 sæt), og
#       udskriften er fortryd.py's input;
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
dom() {
  a "$1" "SELECT md5(concat_ws('#',
    (SELECT string_agg(concat_ws('|', id, navn, type, parent_id, lat, lon, wikidata_qid), ',' ORDER BY id) FROM public.place),
    (SELECT string_agg(concat_ws('|', id, place_id, navneform, detalje, opslag), ',' ORDER BY id) FROM public.place_navneform),
    (SELECT string_agg(concat_ws('|', fact_id, navneform_id), ',' ORDER BY fact_id) FROM public.fact_stedform),
    (SELECT string_agg(concat_ws('|', id, sted_id), ',' ORDER BY id) FROM public.fact),
    (SELECT string_agg(concat_ws('|', id, sted_id, godssted_id), ',' ORDER BY id) FROM public.estate)))"
}
aftryk() { echo "$(dom "$1"):$(a "$1" "SELECT count(*) FROM public.change_set")"; }
uaendret() { [ "$(aftryk "$1")" = "$FOER_AFTRYK" ] || fail "$2: basen er ændret"; }
kopi() { createdb -T "$1" "$2"; oprettet+=("$2"); }

# Basen: som CI, plus fixturen (committet).
createdb "$base"; oprettet+=("$base")
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do
  PGOPTIONS='-c client_min_messages=warning' psql -X -q -v ON_ERROR_STOP=1 -d "$base" -f "$f" >/dev/null \
    || fail "basen: $f fejlede"
done
q "$base" -f "$FIX/seed.sql"
[ "$(a "$base" "SELECT count(*) FROM public.profiles WHERE rolle = 'redaktion'")" = 1 ] || fail "ventede præcis én redaktionsprofil"
FOER_AFTRYK=$(aftryk "$base")
FOER_DOM=$(dom "$base")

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
# A1-kørslens kvitteringer og bevis (fra a1, ikke a1b) er fortrydelsens input; hele udskriften er facittens kilde.
printf '%s\n' "$r" | grep -E '^STEDER_FASE4_(KVITTERING|BEVIS) ' > "$tmp/kvit.txt"
KVIT="$tmp/kvit.txt"
printf '%s\n' "$r" > "$tmp/a1.out"
python3 -I "$GEN" --facit "$tmp/a1.out" "$priv/facit/facit.json" >/dev/null || fail "facit.json kunne ikke laves af A1-udskriften"
python3 -I "$GEN" --facit-sql "$priv/facit/facit.json" "$priv/facit/facit.sql" >/dev/null || fail "facit.sql kunne ikke laves"
FACITSQL="$priv/facit/facit.sql"
# Sammenligningstilstand: facit.sql og blokken i samme transaktion (ingen generalprøve-flag).
sammenlign() { koer "$1" -1 -f "$FACITSQL" -f "${2:-$BLOK}"; }
BEVIS_SAML="STEDER_FASE4_BEVIS tilstand=sammenlign input=$INPUT plan=$PLAN_SHA kald=18 saet=14 "
# Hændelsesrækkefølgen (seq) for fakta i sammenlægningen af sted -5 (kilde med tre fakta).
fakta_orden() {
  a "$1" "SELECT string_agg(ce.row_pk->>'id', ',' ORDER BY ce.seq) FROM public.change_event ce
          JOIN public.change_set cs ON cs.id = ce.change_set_id
          WHERE cs.operation = 'steder' AND cs.summary LIKE 'Lagde sted -5 (%' AND ce.tabel = 'fact'"
}
ORDEN_A1=$(fakta_orden "${name}_a1")
[ "$(tr ',' '\n' <<<"$ORDEN_A1" | wc -l | tr -d ' ')" -ge 3 ] || fail "A1: sammenlægningen af -5 skal have mindst tre faktahændelser (${ORDEN_A1})"

# --- A2: sammenligning mod facit på en kopi med forskudte sekvenser og en anden fysisk rækkefølge af kildens fakta ------
ny "${name}_a2"
a "${name}_a2" "SELECT setval(pg_get_serial_sequence('public.place','id'), nextval(pg_get_serial_sequence('public.place','id')) + 17),
                       setval(pg_get_serial_sequence('public.place_navneform','id'), nextval(pg_get_serial_sequence('public.place_navneform','id')) + 17)" >/dev/null
# De første fakta på kilden (-108, -109) flyttes væk og tilbage: en UPDATE uden værdiændring er HOT, bevarer indeksposten
# (og dermed rækkefølgen) og flytter intet; ændringen af det indekserede sted_id giver nye tupler bagerst, så writerens
# masse-UPDATE møder dem i en anden orden. Værdierne er de samme bagefter (triggere slået fra, så omskrivningen ikke selv
# bliver en ændringshændelse).
a "${name}_a2" "SET session_replication_role = replica; UPDATE public.fact SET sted_id = -1 WHERE id IN (-108, -109); UPDATE public.fact SET sted_id = -5 WHERE id IN (-108, -109)" >/dev/null
A2_AFTRYK_FOER=$(dom "${name}_a2")
[ "$A2_AFTRYK_FOER" = "$FOER_DOM" ] || fail "A2: omskrivningen ændrede domænet"
r=$(sammenlign "${name}_a2") || { echo "$r" >&2; fail "A2: blokken i sammenligningstilstand fejlede"; }
har "$(tail -1 <<<"$r")" "$BEVIS_SAML" "A2: bevislinjen (sammenlign) mangler eller har forkerte tal"
[ "$(grep -c '^STEDER_FASE4_FACIT ' <<<"$r")" = 0 ] || fail "A2: sammenligningstilstand må ikke skrive FACIT-linjer"
ORDEN_A2=$(fakta_orden "${name}_a2")
[ -n "$ORDEN_A2" ] && [ "$ORDEN_A2" != "$ORDEN_A1" ] \
  || fail "A2: scenariet er ugyldigt, faktahændelsernes rækkefølge er den samme som i A1 ($ORDEN_A1 / $ORDEN_A2)"
[ "$(dom "${name}_a2")" != "$FOER_DOM" ] || fail "A2: blokken ændrede intet"
ok+=(A2)

# --- A3: sammenligning under prods sessionsindstillinger (#699) --------------------------------------------------------
# Facit er skrevet i A1 med serverens standard (extra_float_digits = 1, lokal tid); prod har extra_float_digits = 0 og
# TimeZone = UTC. Fixturens koordinater har 16 cifre, så to_jsonb af dem skrives forskelligt med 0 og 1. Blokken låser
# selv begge indstillinger (extra_float_digits = 1, TimeZone = UTC), så facit er ens uanset sessionen.
ny "${name}_a3"
r=$(koer "${name}_a3" -1 -c "SET extra_float_digits = 0" -c "SET TimeZone = 'Pacific/Chatham'" -f "$FACITSQL" -f "$BLOK") \
  || { echo "$r" >&2; fail "A3: blokken under prods sessionsindstillinger fejlede (facit afhænger af sessionen)"; }
har "$(tail -1 <<<"$r")" "$BEVIS_SAML" "A3: bevislinjen (sammenlign) mangler eller har forkerte tal"
# Snapshots har fixturens 16-cifrede koordinater uafkortet (med extra_float_digits = 0 ville de have 15 cifre, og fortryd
# ville afrunde koordinaten).
[ "$(a "${name}_a3" "SELECT count(*) FROM public.change_event WHERE tabel = 'place'
      AND '56.29876543210987' IN (foer->>'lat', efter->>'lat')")" -ge 1 ] || fail "A3: koordinaten er afkortet i snapshottet"
ok+=(A3)

# --- A-fortryd: hele kørslen fortrydes fra kvitteringen; domænet er lig før-kopien --------------------------------------
fort() { python3 -I tools/steder-fase4/fortryd.py "$KVIT" "$priv/ud/plan.json" "$tmp/foer.json" "$@"; }
FORTRYD="$priv/ud/fortryd.sql"
out=$(fort "$FORTRYD") || { echo "$out" >&2; fail "A-fortryd: fortryd.py fejlede"; }
grep -qxE '[0-9a-f]{64}' <<<"$out" || fail "A-fortryd: fortryd.py skal udskrive én sha"
[ "$(sumc "$priv/ud" fortryd.sql.sha256)" = "fortryd.sql: OK" ] || fail "A-fortryd: fortryd.sql.sha256 passer ikke"
! grep -qiE '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK)[[:space:]]*;' "$FORTRYD" || fail "A-fortryd: BEGIN/COMMIT i fortryd.sql"
! grep -qE '^[[:space:]]*\\' "$FORTRYD" || fail "A-fortryd: psql-metakommando i fortryd.sql"
kopi "${name}_a1" "${name}_af"
[ "$(dom "${name}_af")" != "$FOER_DOM" ] || fail "A-fortryd: blokken ændrede intet"
r=$(koer "${name}_af" -1 -f "$FORTRYD") || { echo "$r" >&2; fail "A-fortryd: fortryd.sql fejlede"; }
[ "$(tail -1 <<<"$r")" = "STEDER_FASE4_FORTRYDT saet=14" ] || { echo "$r" >&2; fail "A-fortryd: ventede STEDER_FASE4_FORTRYDT saet=14"; }
[ "$(dom "${name}_af")" = "$FOER_DOM" ] || fail "A-fortryd: domænerækkerne er ikke lig før-kopien"
[ "$(a "${name}_af" "SELECT count(*) FROM public.change_set WHERE operation = 'fortryd' AND actor_id = '$RED_UID'")" = 14 ] || fail "A-fortryd: ventede 14 fortryd-sæt"
# Samme fil en gang til: sættene er allerede fortrudt, så kvitteringskontrollen afviser (intet skrives).
if r=$(koer "${name}_af" -1 -f "$FORTRYD"); then echo "$r" >&2; fail "A-fortryd: gentagelsen skulle fejle"; fi
har "$r" "STEDER_FASE4_FORTRYD_KVITTERING" "A-fortryd: gentagelsen skulle afvises af kvitteringskontrollen"
[ "$(a "${name}_af" "SELECT count(*) FROM public.change_set WHERE operation = 'fortryd'")" = 14 ] || fail "A-fortryd: gentagelsen skrev"
# Én afgørelse (den sidste kalds): kun dens sæt fortrydes, og faktum -138 står igen, hvor foer.json har det.
AFG=$(awk '$2 == 18 {print $3}' "$KVIT")
[ -n "$AFG" ] || fail "A-fortryd: kald 18 har ingen kvittering"
FORTRYD1="$priv/ud/fortryd_en.sql"
out=$(fort "$FORTRYD1" --afgoerelse "$AFG") || { echo "$out" >&2; fail "A-fortryd: fortryd.py --afgoerelse fejlede"; }
N1=$(awk -v a="$AFG" '$3 == a' "$KVIT" | wc -l | tr -d ' ')
kopi "${name}_a1" "${name}_ae"
r=$(koer "${name}_ae" -1 -f "$FORTRYD1") || { echo "$r" >&2; fail "A-fortryd: én afgørelse fejlede"; }
[ "$(tail -1 <<<"$r")" = "STEDER_FASE4_FORTRYDT saet=$N1" ] || { echo "$r" >&2; fail "A-fortryd: én afgørelse: ventede saet=$N1"; }
[ "$(a "${name}_ae" "SELECT sted_id FROM public.fact WHERE id = -138")" = "$(a "$base" "SELECT sted_id FROM public.fact WHERE id = -138")" ] \
  || fail "A-fortryd: -138 står ikke, hvor den stod"
[ "$(a "${name}_ae" "SELECT count(*) FROM public.change_set WHERE operation = 'fortryd'")" = "$N1" ] || fail "A-fortryd: én afgørelse fortrød flere sæt"
# Sammenligningen virker: en afvigelse på et berørt sted, som fortrydelsen ikke retter, stopper den, og intet er fortrudt.
kopi "${name}_a1" "${name}_ax"
a "${name}_ax" "UPDATE public.place SET wikidata_qid = 'Q1' WHERE id = -1" >/dev/null
if r=$(koer "${name}_ax" -1 -f "$FORTRYD"); then echo "$r" >&2; fail "A-fortryd: en afvigelse skulle stoppe fortrydelsen"; fi
har "$r" "STEDER_FASE4_EFTER: fortryd sted" "A-fortryd: ventede STEDER_FASE4_EFTER: fortryd sted"
[ "$(a "${name}_ax" "SELECT count(*) FROM public.change_set WHERE operation = 'fortryd'")" = 0 ] || fail "A-fortryd: afvist fortrydelse skrev alligevel"
ok+=(A-fortryd)

# --- A-kaede: hver afgørelse fortrydes for sig, senest udførte først (efter sit sidste sæt); domænet er lig før-kopien ----
kopi "${name}_a1" "${name}_ak"
awk '$1 == "STEDER_FASE4_KVITTERING" {sidste[$3] = $4} END {for (x in sidste) print sidste[x], x}' "$KVIT" | sort -rn | awk '{print $2}' > "$tmp/afgoerelser.txt"
[ "$(wc -l < "$tmp/afgoerelser.txt" | tr -d ' ')" -ge 8 ] || fail "A-kaede: for få afgørelser i kvitteringen"
i=0
while IFS= read -r afg; do
  i=$((i+1))
  python3 -I tools/steder-fase4/fortryd.py "$KVIT" "$priv/ud/plan.json" "$tmp/foer.json" "$priv/kaede/$i.sql" --afgoerelse "$afg" >/dev/null \
    || fail "A-kaede: fortryd.py fejlede for afgørelse $afg"
  n=$(awk -v a="$afg" '$1 == "STEDER_FASE4_KVITTERING" && $3 == a' "$KVIT" | wc -l | tr -d ' ')
  r=$(koer "${name}_ak" -1 -f "$priv/kaede/$i.sql") || { echo "$r" >&2; fail "A-kaede: afgørelse $afg kunne ikke fortrydes"; }
  [ "$(tail -1 <<<"$r")" = "STEDER_FASE4_FORTRYDT saet=$n" ] || { echo "$r" >&2; fail "A-kaede: afgørelse $afg: ventede saet=$n"; }
done < "$tmp/afgoerelser.txt"
[ "$(a "${name}_ak" "SELECT count(*) FROM public.change_set WHERE operation = 'fortryd'")" = 14 ] || fail "A-kaede: ventede 14 fortryd-sæt"
[ "$(dom "${name}_ak")" = "$FOER_DOM" ] || fail "A-kaede: domænerækkerne er ikke lig før-kopien efter fortrydelse én for én"
ok+=(A-kaede)

# --- A-afvigelse: en række i en afgørelses eget omfang ændres efter kørslen -> dens fortrydelse stopper, intet fortrudt ----
# Afgørelsen for sted -6 (pr_faktum til -4) har -4 i sit omfang (faktaenes mål). Ingen af dens egne sæt skriver stedet -4,
# så writeren (red_fortryd_change_set) ser ingen afvigelse; først blokkens efterkontrol mod foer.json finder, at -4 ikke er
# som før kørslen: STEDER_FASE4_EFTER: fortryd sted. Havde et af afgørelsens egne sæt rørt rækken, var det writerens egen
# afvigelsesfejl, der stoppede (ikke blokkens).
awk '$1 == "STEDER_FASE4_KVITTERING" && $3 == "-6"' "$KVIT" | grep -q . || fail "A-afvigelse: afgørelsen -6 har ingen sæt i kvitteringen"
kopi "${name}_a1" "${name}_an"
a "${name}_an" "UPDATE public.place SET navn = navn || ' x' WHERE id = -4" >/dev/null
AN_AFTRYK=$(aftryk "${name}_an")
out=$(fort "$priv/ud/fortryd_6.sql" --afgoerelse -6) || { echo "$out" >&2; fail "A-afvigelse: fortryd.py fejlede"; }
if r=$(koer "${name}_an" -1 -f "$priv/ud/fortryd_6.sql"); then echo "$r" >&2; fail "A-afvigelse: fortrydelsen skulle stoppe"; fi
har "$r" "STEDER_FASE4_EFTER: fortryd sted -4" "A-afvigelse: ventede STEDER_FASE4_EFTER: fortryd sted -4"
[ "$(aftryk "${name}_an")" = "$AN_AFTRYK" ] || fail "A-afvigelse: den afviste fortrydelse ændrede basen"
ok+=(A-afvigelse)

# --- B: et faktum flyttet ind på en sammenlægningskilde efter foer.json -> FOERBILLEDE, intet ændret --------------------
ny "${name}_b"
a "${name}_b" "SET session_replication_role = replica; UPDATE public.fact SET sted_id = -5 WHERE id = -101" >/dev/null
B_AFTRYK=$(aftryk "${name}_b")
# Sekvenserne bag change_set/place/place_navneform: før-billedet stopper før det første writerkald, så ingen nextval er brugt
# (en rullet tilbage skrivning ville ellers stadig have flyttet dem).
sekvenser() {
  local s1 s2 s3
  s1=$(a "$1" "SELECT pg_get_serial_sequence('public.change_set','id')")
  s2=$(a "$1" "SELECT pg_get_serial_sequence('public.place','id')")
  s3=$(a "$1" "SELECT pg_get_serial_sequence('public.place_navneform','id')")
  a "$1" "SELECT concat_ws(',', (SELECT last_value || ':' || is_called FROM $s1), (SELECT last_value || ':' || is_called FROM $s2),
                          (SELECT last_value || ':' || is_called FROM $s3))"
}
B_SEKV=$(sekvenser "${name}_b")
if r=$(sammenlign "${name}_b"); then echo "$r" >&2; fail "B: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_FOERBILLEDE: fakta -101" "B: ventede STEDER_FASE4_FOERBILLEDE: fakta -101"
[ "$(aftryk "${name}_b")" = "$B_AFTRYK" ] || fail "B: basen er ændret"
[ "$(sekvenser "${name}_b")" = "$B_SEKV" ] || fail "B: en sekvens er flyttet (før-billedet skal stoppe før det første writerkald)"
ok+=(B)

# --- C: facit med én ændret digest -> EFTER: kald, intet ændret ---------------------------------------------------------
python3 -I -c 'import re, sys
s = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"\x27([0-9a-f]{32})\x27\)", s)
d = m.group(1)
n = ("0" if d[0] != "0" else "1") + d[1:]
open(sys.argv[2], "w", encoding="utf-8").write(s[:m.start(1)] + n + s[m.end(1):])' "$FACITSQL" "$tmp/facit_c.sql"
! cmp -s "$FACITSQL" "$tmp/facit_c.sql" || fail "C: facit-filen blev ikke ændret"
ny "${name}_c"
if r=$(koer "${name}_c" -1 -f "$tmp/facit_c.sql" -f "$BLOK"); then echo "$r" >&2; fail "C: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_EFTER: kald" "C: ventede STEDER_FASE4_EFTER: kald"
har "$r" "facit" "C: fejlen skal nævne facit"
uaendret "${name}_c" C
ok+=(C)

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

# --- F: synlighed. Det levende (-116) og det private (-113) faktum har detaljer i den privilegerede tabel; anon ser præcis
# --- den offentlige mængde (afdøde, ikke-private personer), og blokken består; en plan, der kalder det levende faktum
# --- offentligt, stoppes af den privilegerede kontrol.
ny "${name}_f"
r=$(sammenlign "${name}_f") || { echo "$r" >&2; fail "F: blokken fejlede"; }
har "$(tail -1 <<<"$r")" "$BEVIS_SAML" "F: bevis (sammenlign)"
har "$(tail -1 <<<"$r")" " detaljer=10 offentlige=8" "F: detaljer/offentlige i beviset"
db="${name}_f"
[ "$(a "$db" "SELECT count(*) FROM public.fact_steddetalje WHERE fact_id IN (-116,-113)")" = 2 ] \
  || fail "F: det levende og det private faktum skal have detaljer i den privilegerede tabel"
F_OFF=$(a "$db" "SELECT string_agg(d.fact_id::text, ',' ORDER BY d.fact_id) FROM public.fact_steddetalje d JOIN public.fact f ON f.id = d.fact_id
                 JOIN public.person p ON f.subjekt_type = 'person' AND p.id = f.subjekt_id WHERE NOT p.levende AND NOT p.privat")
[ "$(tr ',' '\n' <<<"$F_OFF" | wc -l | tr -d ' ')" = 8 ] || fail "F: ventede 8 offentlige detaljer efter personernes flag (${F_OFF})"
[ "$(a "$db" "SELECT count(*) FROM public.fact_steddetalje")" = 10 ] || fail "F: ventede 10 detaljer i alt"
anon=$(env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -c "SET ROLE anon" \
  -c "SELECT string_agg(fact_id::text, ',' ORDER BY fact_id) FROM public.fact_steddetalje")
[ "$anon" = "$F_OFF" ] || fail "F: anon ser ikke præcis den offentlige mængde (${anon} mod ${F_OFF})"
# Samme mængde afledt af selve synlighedsfunktionen (blokkens eget udtryk), ikke kun af personernes flag.
F_OFF2=$(a "$db" "SELECT string_agg(d.fact_id::text, ',' ORDER BY d.fact_id) FROM public.fact_steddetalje d JOIN public.fact f ON f.id = d.fact_id
                  WHERE public.entitet_offentlig(f.subjekt_type, f.subjekt_id)")
[ "$F_OFF2" = "$F_OFF" ] || fail "F: entitet_offentlig giver ikke den samme offentlige mængde som personernes flag (${F_OFF2} mod ${F_OFF})"
case ",$anon," in *,-116,*|*,-113,*) fail "F: anon ser det levende eller det private faktums detalje";; esac
# Planens offentlige mængde manipuleret til at omfatte det levende faktum -116.
python3 -I -c 'import sys
s = open(sys.argv[1], encoding="utf-8").read()
i = s.index("-- 7. GDPR")
k = s.index("\nEND ", i)
ny = "(VALUES ((-116)::bigint, (\x27x\x27)::text), ((-113)::bigint, (\x27x\x27)::text), "
open(sys.argv[2], "w", encoding="utf-8").write(s[:i] + s[i:k].replace("(VALUES ", ny) + s[k:])' "$BLOK" "$tmp/blok_f.sql"
! cmp -s "$BLOK" "$tmp/blok_f.sql" || fail "F: den manipulerede blok er ikke ændret"
ny "${name}_f2"
if r=$(koer "${name}_f2" -1 -f "$FACITSQL" -f "$tmp/blok_f.sql"); then echo "$r" >&2; fail "F: den manipulerede plan skulle stoppes"; fi
har "$r" "STEDER_FASE4_EFTER: gdpr -116" "F: ventede STEDER_FASE4_EFTER: gdpr -116"
uaendret "${name}_f2" F
ok+=(F)

# --- G: personsletning efter kørslen fjerner hændelser fra et sæt -> fortryd afvises, intet fortrydes --------------------
kopi "${name}_a1" "${name}_g"
PID=$(a "${name}_g" "SELECT subjekt_id FROM public.fact WHERE id = -138")
[ -n "$PID" ] || fail "G: faktum -138 har ingen person"
AKTOER="SELECT set_config('request.jwt.claim.sub', '$RED_UID', false)"
psql_g() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "${name}_g" -c "$AKTOER" "$@"; }
[ "$(psql_g -c "SELECT jsonb_array_length(public.red_slet_person_helt_preview($PID)->'blokeringer')" | tail -1)" = 0 ] \
  || fail "G: personsletningen er blokeret (fixturen skal kunne slettes)"
SHA=$(psql_g -c "SELECT public.red_slet_person_helt_preview($PID)->>'sha256'" | tail -1)
[[ "$SHA" =~ ^[0-9a-f]{64}$ ]] || fail "G: preview gav ingen sha256"
psql_g -c "SELECT set_config('app.change_set_id', '', false)" -c "SELECT public.red_slet_person_helt($PID, '$SHA')" >/dev/null \
  || fail "G: personsletningen fejlede"
[ "$(a "${name}_g" "SELECT count(*) FROM public.person WHERE id = $PID")" = 0 ] || fail "G: personen findes stadig"
G_AFTRYK=$(aftryk "${name}_g")
# Kvitteringskontrollen går i kørselsrækkefølge og nævner det første sæt, hvis hændelser personsletningen har fjernet.
saet_haendelser() { a "$1" "SELECT string_agg(cs.id || ':' || (SELECT count(*) FROM public.change_event e WHERE e.change_set_id = cs.id), ' ' ORDER BY cs.id) FROM public.change_set cs WHERE cs.operation = 'steder'"; }
G_SAET=$(python3 -I -c 'import sys
f = [x.split(":") for x in sys.argv[1].split()]
e = [x.split(":") for x in sys.argv[2].split()]
print(next((a[0] for a, b in zip(f, e) if a != b), ""))' "$(saet_haendelser "${name}_a1")" "$(saet_haendelser "${name}_g")")
[ -n "$G_SAET" ] || fail "G: personsletningen ændrede ingen af sættenes hændelser"
if r=$(koer "${name}_g" -1 -f "$FORTRYD"); then echo "$r" >&2; fail "G: fortrydelsen skulle afvises"; fi
grep -qE "STEDER_FASE4_FORTRYD_KVITTERING ${G_SAET}( |\$)" <<<"$r" || { echo "$r" >&2; fail "G: ventede STEDER_FASE4_FORTRYD_KVITTERING $G_SAET (præcist sæt-id)"; }
[ "$(aftryk "${name}_g")" = "$G_AFTRYK" ] || fail "G: den afviste fortrydelse ændrede basen"
[ "$(a "${name}_g" "SELECT count(*) FROM public.change_set WHERE operation = 'fortryd'")" = 0 ] || fail "G: noget blev fortrudt"
ok+=(G)

# --- M: sammenlægning, hvis mål ligger under et nyt sted oprettet i samme kørsel (Testborg -16 får det nye Testshire som
# --- forælder; Ukendtrup -20 lægges sammen i den). Generalprøve på én kopi, sammenligning på en anden med forskudte sekvenser.
# Et mål, der selv er nyt (red_opret_sted i samme kørsel), kan generatoren ikke udtrykke (sammenlægningens mål skal stå i
# foer.json), og writeren afviser polymorfe henvisninger til kilden (PLACE_HAR_HENVISNINGER), så det er den nærmeste variant.
python3 -I -c 'import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
d["afgoerelser"].append({"place_id": -20, "navn": "Ukendtrup",
  "forslag": {"handling": "sammenlaeg", "rent_navn": None, "sammenlaeg_med": -16, "type": None,
              "foraelder": {"id": None, "navn": None}, "nye_steder": [], "fakta": [], "opgaver": []},
  "afgoerelse": {"valg": "godkend", "tid": "2026-12-11T00:00:00Z"}})
d["antal"] = len(d["afgoerelser"])
json.dump(d, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False)' "$FIX/afgoerelser.json" "$tmp/afgoerelser-m.json"
out=$(python3 -I "$GEN" "$tmp/afgoerelser-m.json" "$FIX/samlet.json" "$FIX/afvigelser.json" "$tmp/foer.json" "$priv/ud_m" "$RED_UID") \
  || { echo "$out" >&2; fail "M: generer.py fejlede"; }
M_PLAN=$(sed -n 1p <<<"$out")
[ "$M_PLAN" != "$PLAN_SHA" ] || fail "M: planen er den samme som A1's"
M_BLOK="$priv/ud_m/datablok.sql"
ny "${name}_m1"
r=$(koer "${name}_m1" -1 -c "$FLAG" -f "$M_BLOK") || { echo "$r" >&2; fail "M: generalprøven fejlede"; }
har "$(tail -1 <<<"$r")" "STEDER_FASE4_BEVIS tilstand=skriv " "M: bevis (skriv)"
[ "$(a "${name}_m1" "SELECT count(*) FROM public.place WHERE id = -20")" = 0 ] || fail "M: kilden -20 findes stadig"
[ "$(a "${name}_m1" "SELECT p.navn || '|' || p.id FROM public.place p WHERE p.id = (SELECT parent_id FROM public.place WHERE id = -16)" | cut -d'|' -f1)" = "Testshire" ] \
  || fail "M: målet -16 skal have det nye Testshire som forælder"
[ "$(a "${name}_m1" "SELECT count(*) FROM public.fact WHERE sted_id = -16")" = 6 ] || fail "M: ventede 6 fakta på målet -16 (eget + fem fra -20)"
printf '%s\n' "$r" > "$tmp/m1.out"
python3 -I "$GEN" --facit "$tmp/m1.out" "$priv/facit_m/facit.json" >/dev/null || fail "M: facit.json"
python3 -I "$GEN" --facit-sql "$priv/facit_m/facit.json" "$priv/facit_m/facit.sql" >/dev/null || fail "M: facit.sql"
ny "${name}_m2"
a "${name}_m2" "SELECT setval(pg_get_serial_sequence('public.place','id'), nextval(pg_get_serial_sequence('public.place','id')) + 17),
                       setval(pg_get_serial_sequence('public.place_navneform','id'), nextval(pg_get_serial_sequence('public.place_navneform','id')) + 17)" >/dev/null
r2=$(koer "${name}_m2" -1 -f "$priv/facit_m/facit.sql" -f "$M_BLOK") || { echo "$r2" >&2; fail "M: sammenligningen mod facit fejlede på kopien med forskudte sekvenser"; }
har "$(tail -1 <<<"$r2")" "STEDER_FASE4_BEVIS tilstand=sammenlign " "M: bevis (sammenlign)"
har "$(tail -1 <<<"$r2")" "plan=$M_PLAN " "M: planens sha i beviset"
ok+=(M)

# --- P: prod-skabelonen (tools/steder-fase4/prod.zsh.skabelon) i testtilstand mod en lokal base ----------------------------
# STEDER_FASE4_PROD_TEST=1: forbindelsen fra PG*-miljøet (kun lokal socket/loopback) i stedet for ~/.Renviron, og en markørfil
# i stedet for pg_dump (CI's klient er v16). Godkendelsen er de otte shaer (facit.sql inkl.) + commit. Koden ligger i et
# lille git-repo i $tmp (kopi af tools/steder-fase4), så commit- og urørt-tjekkene kan prøves uden at røre arbejdskopien.
command -v zsh >/dev/null || fail "P: zsh mangler (CI installerer det i samme trin)"
PREPO="$tmp/prepo"
mkdir -p "$PREPO/tools"
cp -R tools/steder-fase4 "$PREPO/tools/steder-fase4"
rm -rf "$PREPO/tools/steder-fase4/__pycache__"
printf '__pycache__/\n' > "$PREPO/.gitignore"
# Et nedarvet GIT_DIR/GIT_WORK_TREE/GIT_INDEX_FILE (fx fra en lokal CI-runner) ville sende init/add/commit ind i det
# rigtige repo i stedet for $PREPO; ryd dem, så prøverepoet altid er sit eget.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
git -C "$PREPO" init -q
git -C "$PREPO" add -A
git -C "$PREPO" -c user.name=t -c user.email=t@example.invalid commit -q -m t
PCOMMIT=$(git -C "$PREPO" rev-parse HEAD)
SKAB="$PREPO/tools/steder-fase4/prod.zsh.skabelon"
KOPI="$PREPO/tools/steder-fase4/kopi.zsh"
PFAC="$priv/facit/facit.json"
godk() {  # godk <ud> <facit_sql> [feltet der saettes forkert: plan|commit]
  python3 -I -c 'import hashlib, json, sys
ud, fsql, fejl, commit = sys.argv[1:5]
n = ["afgoerelser", "samlet", "afvigelser", "foer", "plan", "datablok", "facit"]
p = dict(zip(n, sys.argv[5:12]))
p["facit_sql"] = fsql
s = {k: hashlib.sha256(open(v, "rb").read()).hexdigest() for k, v in p.items()}
if fejl == "plan": s["plan"] = ("0" if s["plan"][0] != "0" else "1") + s["plan"][1:]
if fejl == "commit": commit = ("0" if commit[0] != "0" else "1") + commit[1:]
json.dump({"commit": commit, "filer": p, "sha256": s}, open(ud, "w"))' "$1" "$2" "${3:-}" "$PCOMMIT" \
    "$FIX/afgoerelser.json" "$FIX/samlet.json" "$FIX/afvigelser.json" "$tmp/foer.json" "$priv/ud/plan.json" "$BLOK" "$PFAC"
}
godk "$tmp/godk.json" "$FACITSQL"
godk "$tmp/godk_fejl.json" "$FACITSQL" plan
godk "$tmp/godk_commit.json" "$FACITSQL" commit
godk "$tmp/godk_facitsql.json" "$tmp/facit_c.sql"
# facit fra en anden plan (scenarie M's), ellers konsistent: afvises før forbindelse
PFAC_A="$PFAC"; PFAC="$priv/facit_m/facit.json"
godk "$tmp/godk_andenplan.json" "$priv/facit_m/facit.sql"
PFAC="$PFAC_A"
ny "${name}_p"
P_EXTRA=()
prod() {  # prod <PGHOST-eller-tom> <godkendelse|--foer> [flag] ; P_EXTRA = ekstra miljø (NAVN=værdi)
  local e=(STEDER_FASE4_PROD_TEST=1 STEDER_FASE4_REPO="$PREPO" PGDATABASE="${name}_p")
  [ -z "$1" ] || e+=(PGHOST="$1")
  [ "${#P_EXTRA[@]}" = 0 ] || e+=("${P_EXTRA[@]}")
  env "${e[@]}" zsh "$SKAB" "${@:2}" 2>&1
}
P_AFTRYK=$(aftryk "${name}_p")
ingen_forb() { ! grep -qF "Forbindelse:" <<<"$r" || fail "P: $1 må stoppe før forbindelse"; }
# forkert sha (og en vært, der ikke findes): stop før forbindelse
if r=$(prod /findes/ikke "$tmp/godk_fejl.json"); then echo "$r" >&2; fail "P: forkert sha skulle stoppe"; fi
har "$r" "sha256 for plan" "P: ventede en sha-afvisning"; ingen_forb "forkert sha"
# facit.sql, der ikke er lavet af den godkendte facit.json (og som har en forkert sha mod godkendelsen)
if r=$(prod "" "$tmp/godk_facitsql.json"); then echo "$r" >&2; fail "P: en fremmed facit.sql skulle stoppe"; fi
har "$r" "facit.sql er ikke lavet af den godkendte facit.json" "P: ventede facit.sql-afvisningen"; ingen_forb "fremmed facit.sql"
if r=$(prod "" "$tmp/godk_andenplan.json"); then echo "$r" >&2; fail "P: en facit fra en anden plan skulle stoppe"; fi
har "$r" "facit.json er ikke fra den godkendte plan" "P: ventede afvisning af facit fra en anden plan"; ingen_forb "facit fra en anden plan"
# forkert commit og urørt-tjek
if r=$(prod "" "$tmp/godk_commit.json"); then echo "$r" >&2; fail "P: forkert commit skulle stoppe"; fi
har "$r" "ikke det godkendte commit" "P: ventede commit-afvisningen"; ingen_forb "forkert commit"
printf '# rørt\n' >> "$PREPO/tools/steder-fase4/foer.sql"
if r=$(prod "" "$tmp/godk.json"); then echo "$r" >&2; fail "P: et snavset træ skulle stoppe"; fi
har "$r" "ucommittede ændringer" "P: ventede afvisning af et snavset træ"; ingen_forb "snavset træ"
git -C "$PREPO" checkout -q -- tools/steder-fase4/foer.sql
# generalprøve-flaget i PGOPTIONS
P_EXTRA=(PGOPTIONS='-c app.steder_fase4_generalproeve=ja')
if r=$(prod "" "$tmp/godk.json"); then echo "$r" >&2; fail "P: PGOPTIONS med generalprøve-flaget skulle stoppe"; fi
har "$r" "steder_fase4_generalproeve" "P: ventede afvisning af generalprøve-flaget"; ingen_forb "PGOPTIONS"
P_EXTRA=()
# en fjern vært i testtilstand og prods projekt-id afvises
if r=$(prod db.example.invalid "$tmp/godk.json"); then echo "$r" >&2; fail "P: en fjern vært skulle afvises i testtilstand"; fi
har "$r" "kun en lokal socket" "P: ventede afvisning af fjern vært"; ingen_forb "fjern vært"
if r=$(prod db.xjnvdhajfyrcytatnzos.supabase.co "$tmp/godk.json"); then echo "$r" >&2; fail "P: prods projekt-id skulle afvises i testtilstand"; fi
har "$r" "må aldrig pege på prod" "P: ventede afvisning af prods projekt-id"; ingen_forb "prods projekt-id"
# prod-tilstand (uden testflaget) mod en fremmed vært i en falsk ~/.Renviron: stop før forbindelse
mkdir -p "$tmp/hjem"
printf 'SUPABASE_HOST=db.example.invalid\nSUPABASE_USER=postgres\nSUPABASE_PASSWORD=x\n' > "$tmp/hjem/.Renviron"
if r=$(env -u STEDER_FASE4_PROD_TEST HOME="$tmp/hjem" STEDER_FASE4_REPO="$PREPO" zsh "$SKAB" "$tmp/godk.json" 2>&1); then echo "$r" >&2; fail "P: prod uden projekt-id skulle stoppe"; fi
har "$r" "det er ikke prod" "P: ventede afvisning af en vært uden projekt-id"; ingen_forb "prod uden projekt-id"
# brugeren er ikke medlem af anon
psql -X -q -v ON_ERROR_STOP=1 -d postgres -c "DROP ROLE IF EXISTS ${name}_noanon" -c "CREATE ROLE ${name}_noanon LOGIN PASSWORD 'x'" >/dev/null
P_EXTRA=(PGUSER="${name}_noanon" PGPASSWORD=x)
if r=$(prod "" "$tmp/godk.json"); then echo "$r" >&2; fail "P: en bruger uden anon skulle stoppe"; fi
har "$r" "ikke medlem af rollen anon" "P: ventede anon-afvisningen"
P_EXTRA=()
# flaget i selve databasen
a "${name}_p" "ALTER DATABASE ${name}_p SET app.steder_fase4_generalproeve = 'ja'" >/dev/null
if r=$(prod "" "$tmp/godk.json"); then echo "$r" >&2; fail "P: flaget i databasen skulle stoppe"; fi
har "$r" "er sat i basen" "P: ventede afvisning af flaget i databasen"
a "${name}_p" "ALTER DATABASE ${name}_p RESET app.steder_fase4_generalproeve" >/dev/null
[ "$(aftryk "${name}_p")" = "$P_AFTRYK" ] || fail "P: en afvist kørsel ændrede basen"
# en fejlende blok: et faktum flyttet ind på en sammenlægningskilde efter foer.json -> FOERBILLEDE, fejllinjerne vises
ny "${name}_p2"
a "${name}_p2" "SET session_replication_role = replica; UPDATE public.fact SET sted_id = -5 WHERE id = -101" >/dev/null
P2_AFTRYK=$(aftryk "${name}_p2")
p2() { local e=(STEDER_FASE4_PROD_TEST=1 STEDER_FASE4_REPO="$PREPO" PGDATABASE="${name}_p2"); env "${e[@]}" zsh "$SKAB" "$@" 2>&1; }
if r=$(p2 "$tmp/godk.json"); then echo "$r" >&2; fail "P: en fejlende blok skulle melde fejl (tør)"; fi
har "$r" "STEDER_FASE4_FOERBILLEDE: fakta -101" "P: fejllinjen skal vises (tør)"
har "$r" "kørslen fejlede" "P: ventede STOP-linjen (tør)"
if r=$(p2 "$tmp/godk.json" --jeg-mener-det); then echo "$r" >&2; fail "P: en fejlende blok skulle melde fejl (prod)"; fi
har "$r" "STEDER_FASE4_FOERBILLEDE: fakta -101" "P: fejllinjen skal vises (prod)"
! grep -qF "COMMITTET" <<<"$r" || fail "P: en rullet tilbage kørsel må ikke melde COMMITTET"
[ "$(aftryk "${name}_p2")" = "$P2_AFTRYK" ] || fail "P: den fejlende kørsel ændrede basen"
# tør kørsel: bevis, intet ændret, udskriften privat (0600)
r=$(prod "" "$tmp/godk.json") || { echo "$r" >&2; fail "P: den tørre kørsel fejlede"; }
har "$r" "STEDER_FASE4_BEVIS tilstand=sammenlign input=$INPUT plan=$PLAN_SHA " "P: den tørre kørsel skal vise beviset"
har "$r" "TOER_KOERSEL_OK" "P: den tørre kørsel skal melde TOER_KOERSEL_OK"
! grep -qE 'STEDER_FASE4_(KVITTERING|FACIT) ' <<<"$r" || fail "P: kvitteringer må ikke vises"
[ "$(aftryk "${name}_p")" = "$P_AFTRYK" ] || fail "P: den tørre kørsel ændrede basen"
ls "$priv"/steder-fase4/koersel-*-toer.out >/dev/null 2>&1 || fail "P: den tørre kørsels udskrift mangler"
# --foer: read-only foer.json fra basen, privat fil
r=$(prod "" --foer) || { echo "$r" >&2; fail "P: --foer fejlede"; }
har "$r" "FOER_OK" "P: --foer skal melde FOER_OK"
FOERFIL=$(ls "$priv"/steder-fase4/foer-*.json 2>/dev/null | head -1)
[ -n "$FOERFIL" ] || fail "P: foer-filen mangler"
permis() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
[ "$(permis "$FOERFIL")" = 600 ] || fail "P: foer-filen er ikke 0600"
# foer.json bærer et tagettidspunkt ("taget"); resten skal være ens.
[ "$(sed -E 's/"taget" : "[^"]*"//' "$FOERFIL")" = "$(sed -E 's/"taget" : "[^"]*"//' "$tmp/foer.json")" ] || fail "P: --foer giver ikke den samme foer.json som foer.sql"
[ "$(aftryk "${name}_p")" = "$P_AFTRYK" ] || fail "P: --foer ændrede basen"
# prod-kørsel: backup (markør, 0600), bevis, 14 sæt; udskriften er fortryd.py's input og giver domænet tilbage
r=$(prod "" "$tmp/godk.json" --jeg-mener-det) || { echo "$r" >&2; fail "P: --jeg-mener-det fejlede"; }
har "$r" "STEDER_FASE4_BEVIS tilstand=sammenlign input=$INPUT plan=$PLAN_SHA " "P: kørslen skal vise beviset"
har "$r" "DEPLOY_OK" "P: kørslen skal melde DEPLOY_OK"
! grep -qE 'STEDER_FASE4_(KVITTERING|FACIT) ' <<<"$r" || fail "P: kvitteringer må ikke vises"
MARK=$(ls "$priv"/steder-fase4/backup-*.markoer 2>/dev/null | head -1)
[ -n "$MARK" ] || fail "P: backup-markøren mangler"
[ "$(permis "$MARK")" = 600 ] || fail "P: backup-markøren er ikke 0600"
POUT=$(ls -t "$priv"/steder-fase4/koersel-*-prod.out 2>/dev/null | head -1)
[ -n "$POUT" ] && [ "$(permis "$POUT")" = 600 ] || fail "P: kørslens udskrift mangler eller er ikke 0600"
[ "$(a "${name}_p" "SELECT count(*) FROM public.change_set WHERE operation = 'steder' AND actor_id = '$RED_UID'")" = 14 ] || fail "P: ventede 14 steder-sæt"
[ "$(dom "${name}_p")" != "$FOER_DOM" ] || fail "P: kørslen ændrede intet"
# en anden kørsel afvises (før-billedet passer ikke længere), og intet skrives
P_EFTER=$(aftryk "${name}_p")
if r=$(prod "" "$tmp/godk.json" --jeg-mener-det); then echo "$r" >&2; fail "P: en anden --jeg-mener-det skulle afvises"; fi
har "$r" "STEDER_FASE4_FOERBILLEDE" "P: den anden kørsel skulle afvises af før-billedet"
[ "$(aftryk "${name}_p")" = "$P_EFTER" ] || fail "P: den afviste anden kørsel ændrede basen"
python3 -I tools/steder-fase4/fortryd.py "$POUT" "$priv/ud/plan.json" "$tmp/foer.json" "$priv/ud/fortryd_p.sql" >/dev/null \
  || fail "P: fortryd.py afviste skabelonens udskrift"
# fortryd via skabelonen: en ændret fil (sha passer ikke) afvises før forbindelse; den rigtige fortryder hele kørslen
cp "$priv/ud/fortryd_p.sql" "$tmp/fortryd_x.sql"
cp "$priv/ud/fortryd_p.sql.sha256" "$tmp/fortryd_x.sql.sha256"
printf '\n-- ændret\n' >> "$tmp/fortryd_x.sql"
if r=$(prod "" --fortryd "$tmp/fortryd_x.sql"); then echo "$r" >&2; fail "P: en ændret fortryd-fil skulle afvises"; fi
har "$r" "sha256 passer ikke" "P: ventede sha-afvisningen af fortryd-filen"; ingen_forb "ændret fortryd-fil"
r=$(prod "" --fortryd "$priv/ud/fortryd_p.sql") || { echo "$r" >&2; fail "P: fortrydelsen af prod-kørslen fejlede"; }
har "$r" "STEDER_FASE4_FORTRYDT saet=14" "P: ventede STEDER_FASE4_FORTRYDT saet=14"
[ "$(dom "${name}_p")" = "$FOER_DOM" ] || fail "P: domænet er ikke lig før-kopien efter fortrydelsen"
FFORT=$(ls -t "$priv"/steder-fase4/fortryd-*.out 2>/dev/null | head -1)
[ -n "$FFORT" ] && [ "$(permis "$FFORT")" = 600 ] || fail "P: fortrydelsens udskrift mangler eller er ikke 0600"
# kopi.zsh: nægter prods projekt-id og en fjern server, kører ellers psql med udskriften i en privat fil
kopi() { env STEDER_FASE4_PROD_TEST=1 "$@" 2>&1; }
if r=$(kopi PGHOST="$PGHOST" PGUSER="postgres.xjnvdhajfyrcytatnzos" PGDATABASE="${name}_p" zsh "$KOPI" k-afvist.out -c 'SELECT 1'); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise prods projekt-id"; fi
har "$r" "prods projekt-id" "P: kopi.zsh: ventede afvisning"
if r=$(kopi PGDATABASE="${name}_p" env -u PGHOST zsh "$KOPI" k-ingenvaert.out -c 'SELECT 1'); then echo "$r" >&2; fail "P: kopi.zsh skulle kræve PGHOST"; fi
r=$(kopi PGDATABASE="${name}_p" zsh "$KOPI" k-ok.out -c 'SELECT 42') || { echo "$r" >&2; fail "P: kopi.zsh fejlede mod en lokal kopi"; }
[ "$(cat "$priv/steder-fase4/k-ok.out")" = 42 ] && [ "$(permis "$priv/steder-fase4/k-ok.out")" = 600 ] || fail "P: kopi.zsh' udskrift mangler eller er ikke 0600"
[ ! -e "$priv/steder-fase4/k-afvist.out" ] || fail "P: kopi.zsh skrev en fil trods afvisning"
# forbindelsesargumenter og metakommandoer afvises før forbindelse (allow-list: kun -c/-f/-v med værdi)
if r=$(kopi PGDATABASE="${name}_p" zsh "$KOPI" k-d.out -d "host=db.example.invalid dbname=x" -c 'SELECT 1'); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise -d"; fi
har "$r" "er ikke tilladt" "P: kopi.zsh: ventede afvisning af -d"
if r=$(kopi PGDATABASE="${name}_p" zsh "$KOPI" k-h.out -h 10.0.0.1 -c 'SELECT 1'); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise -h"; fi
har "$r" "er ikke tilladt" "P: kopi.zsh: ventede afvisning af -h"
if r=$(kopi PGDATABASE="${name}_p" zsh "$KOPI" k-uri.out postgresql://db.example.invalid/x); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise en URI"; fi
if r=$(kopi PGDATABASE="${name}_p" zsh "$KOPI" k-meta.out -c '\c postgres'); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise en metakommando"; fi
har "$r" "metakommandoer" "P: kopi.zsh: ventede afvisning af metakommando"
printf 'SELECT 1;\n  \\c postgres\n' > "$tmp/meta.sql"
if r=$(kopi PGDATABASE="${name}_p" zsh "$KOPI" k-fmeta.out -f "$tmp/meta.sql"); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise en -f-fil med metakommando"; fi
har "$r" "metakommando" "P: kopi.zsh: ventede afvisning af -f-fil med metakommando"
# STEDER_FASE4_CI_TCP uden testflaget gør intet: samme afvisning af en ikke-lokal server er stadig gældende, og prods projekt-id afvises
if r=$(env STEDER_FASE4_CI_TCP=1 PGHOST=localhost PGUSER="postgres.xjnvdhajfyrcytatnzos" PGDATABASE="${name}_p" zsh "$KOPI" k-ci.out -c 'SELECT 1' 2>&1); then echo "$r" >&2; fail "P: kopi.zsh skulle afvise prods projekt-id også med CI_TCP"; fi
har "$r" "prods projekt-id" "P: kopi.zsh: projekt-id og CI_TCP"
for x in k-d k-h k-uri k-meta k-fmeta k-ci; do [ ! -e "$priv/steder-fase4/$x.out" ] || fail "P: kopi.zsh skrev $x.out trods afvisning"; done
psql -X -q -d postgres -c "DROP ROLE IF EXISTS ${name}_noanon" >/dev/null
ok+=(P)

# --- U: uid uden redaktionsprofil ------------------------------------------------------------------------------------
out=$(gen "$priv/ud_u" "$UDEN_UID") || { echo "$out" >&2; fail "U: generer.py fejlede"; }
ny "${name}_u"
if r=$(koer "${name}_u" -1 -c "$FLAG" -f "$priv/ud_u/datablok.sql"); then echo "$r" >&2; fail "U: blokken skulle fejle"; fi
har "$r" "STEDER_FASE4_AKTOER" "U: ventede STEDER_FASE4_AKTOER"
uaendret "${name}_u" U
ok+=(U)

for d in "${oprettet[@]}"; do dropdb "$d"; done
echo "OK: ${ok[*]}"
