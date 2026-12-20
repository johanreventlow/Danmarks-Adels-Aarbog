#!/usr/bin/env bash
# 7b L1b PR 3, Task 18: tilstands-sha og den syntetiske rundtur (test rundtur_syntetisk). Brug fra repo-roden:
#   bash tests/sql/test-import-rundtur.sh <database-præfiks>        (fx rundtur)
# Egen syntetisk base <præfiks>_a (bootstrap + schema.sql + db-rls.sql, ingen prod, ingen eksisterende data), som droppes til sidst
# (ved fejl står den tilbage til fejlfinding). Forbindelsen tages fra PG*-miljøet gennem den fælles vagt lokal-forbindelse.sh
# (kun en lokal server; rollen skal være superbruger: snapshot.sql og modbeviserne bruger session_replication_role).
#
# 1. tests/sql/import-kontrol/rundtur.sql kører hele rundturen i ÉN psql-session (writernes hjælpere er pg_temp-funktioner):
#    S0 før, S1 skrevet, S2 aktiveret, S3 skjult, S4 fortrudt, S5 genåbnet (red_genaabn_import + NY godkendelse for kørsel 2 + hele
#    S8 igen), S6 fortrudt igen. Snapshots og tilstande står bagefter i basen. Dens egne kontroller (hver sin linje »OK <navn>«):
#      tilstand_s0_lig_s4, tilstand_s0_lig_s6              id-fri tilstand (tilstand.sql) efter hver fortrydelse = før importen
#      tilstand_aendrer_sig_ved_skrivning                  tilstanden S1, S2, S3, S5 afviger fra S0 (kontrollen kan blive rød)
#      total_s1_lig_s5_med_nye_personid, nye_personid_i_s5 samme id-frie TOTAL (klasse slettes) med helt nye person-id'er
#      anden_fortrydelse_virker, genaabning_gav_ny_koersel_og_godkendelse
#      indholdsnoegle_aendring_aendrer_total               en ændret påstandsværdi eller promotionsevidens vender TOTAL
#      promotionsevidens_aendring_aendrer_total, promotionsevidens_tilbagefoersel_stiller_total_tilbage
#      tilstand_aendring_aendrer_tilstand, tilstand_tilbagefoersel_stiller_tilstand_tilbage   modbevis for tilstand.sql
# 2. Dette script kører så skelet.sql, audit.sql og uberoert.sql på de gemte snapshots og viser, at hver kontrol kan blive rød
#    (en bevidst ændring af ÉN række i en kopi af et snapshot skal vende sammenligningen):
#      skelet_s1_lig_s4_minus_accept          S1 mod S4: kun importens accept-versioner (B50/B50a) er væk
#      skelet_s4_lig_s6_bortset_fra_genkoersel S4 mod S6 (nyt=1): kun genkørslens egne INSERT'er på skrivelisten er nye
#      skelet_s1_lig_s6                       S1 mod S6 (nyt=1)
#      skelet_slaegt_status_undtaget          S1 mod S2: kun slaegt.status er ændret
#      skelet_genkoersel_kraever_nyt          S4 mod S6 uden nyt=1 afvises (IMPORT_SKELET_NY)
#      skelet_aendring_opdages, skelet_slettet_raekke_opdages, skelet_ny_raekke_opdages, skelet_slaegt_andet_end_status_opdages
#      audit_s0_til_s6_groen, audit_slettet_opdages, audit_aendring_opdages, audit_tilladt_afslutning_groen
#      uberoert_s0_s4_nul, uberoert_afledt_karantaene_slettet_tilladt, uberoert_ikke_afledt_slettet_afvist
# Hver rød kontrol skriver »TEST_FAILED: <navn> (<detalje>)« på stderr; scriptet slutter med exit 1, hvis en kontrol er rød eller
# en forventet kontrol mangler.
set -uo pipefail
name=${1:?database-praefiks}
FEJL=0
fail() { echo "TEST_FAILED: $1" >&2; exit 1; }
ok() { echo "OK $1"; }
rod() { echo "TEST_FAILED: $1 ($2)" >&2; FEJL=$((FEJL+1)); [ -z "${3:-}" ] || tail -n 25 "$3" >&2; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,50}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
ROOT=$(pwd)
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
db="${name}_a"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dropdb --if-exists "$db" 2>/dev/null
createdb "$db" || fail "createdb"
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@"; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
q -f tests/sql/evidence-promotion-bootstrap.sql > /dev/null || fail "bootstrap"
q -f schema.sql > /dev/null 2>"$tmp/schema.err" || { tail -5 "$tmp/schema.err" >&2; fail "schema.sql"; }
q -f db-rls.sql > /dev/null 2>>"$tmp/schema.err" || { tail -5 "$tmp/schema.err" >&2; fail "db-rls.sql"; }

# Fixturen: rygrad-fixture.sql opretter midlertidige tabeller ON COMMIT DROP, som kun overlever én transaktion; rundturen skal
# committe mellem trinene (snapshot.sql tager sit eget REPEATABLE READ-billede), så tabellerne beholdes til sessionens slutning, og
# \ir-stierne gøres absolutte (kopierne ligger uden for repoet). Selve fixturefilerne røres ikke.
mkdir -p "$tmp/fx"
sed -e 's/ ON COMMIT DROP//' -e "s#\\\\ir \\.\\./#\\\\ir $ROOT/tests/sql/#" "$D/rygrad-fixture.sql" > "$tmp/fx/rygrad-fixture.sql" || fail "sed rygrad-fixture"
sed -e "s#^\\\\ir rygrad-fixture.sql#\\\\ir $tmp/fx/rygrad-fixture.sql#" -e "s#^\\\\ir \\([a-z-]*\\.sql\\)#\\\\ir $ROOT/$D/\\1#" "$D/fortryd-alt.sql" > "$tmp/fx/fortryd-alt.sql" || fail "sed fortryd-alt"
grep -q "ON COMMIT DROP" "$tmp/fx/rygrad-fixture.sql" && fail "ON COMMIT DROP står stadig i den forberedte rygrad-fixture"

# ---------- 1. Rundturen ----------
env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v ir="$ROOT/$D" -v fx="$tmp/fx" -d "$db" -f "$D/rundtur.sql" > "$tmp/rundtur.log" 2>&1
rc=$?
for n in tilstand_s0_lig_s4 tilstand_s0_lig_s6 tilstand_aendrer_sig_ved_skrivning total_s1_lig_s5_med_nye_personid nye_personid_i_s5 \
         anden_fortrydelse_virker genaabning_gav_ny_koersel_og_godkendelse indholdsnoegle_aendring_aendrer_total \
         promotionsevidens_aendring_aendrer_total promotionsevidens_tilbagefoersel_stiller_total_tilbage \
         tilstand_aendring_aendrer_tilstand tilstand_tilbagefoersel_stiller_tilstand_tilbage; do
  if grep -q "RUNDTUR_OK $n\$" "$tmp/rundtur.log"; then ok "$n"
  elif grep -q "RUNDTUR_FEJL $n " "$tmp/rundtur.log"; then rod "$n" "$(grep "RUNDTUR_FEJL $n " "$tmp/rundtur.log" | head -1 | sed 's/.*RUNDTUR_FEJL //')"
  else rod "$n" "kontrollen kørte ikke (rundtur.sql stoppede, exit $rc)"; fi
done
if [ "$rc" != 0 ] && ! grep -q '^RUNDTUR_SLUT' "$tmp/rundtur.log"; then
  echo "TEST_FAILED: rundtur_syntetisk (rundtur.sql stoppede før den var færdig, exit $rc)" >&2
  grep -E 'ERROR|INDHOLDSHASH_|IMPORT_[A-Z_]+:|FEJL' "$tmp/rundtur.log" | cut -c1-400 | tail -n 20 >&2
  echo "basen $db er bevaret til fejlfinding" >&2
  exit 1
fi
grep -E '^RUNDTUR_HASH ' "$tmp/rundtur.log" | sed 's/^RUNDTUR_HASH /HASH /'
IMP=$(sed -n 's/^import \([0-9a-f-]\{36\}\)$/\1/p' "$tmp/rundtur.log" | head -1)
[ -n "$IMP" ] || fail "importens id blev ikke udskrevet af rundtur.sql"

# ---------- 2. Værktøjerne på de gemte snapshots ----------
# tool <logfil> <script> <args…>: kører scriptet mod basen, giver exit-koden.
tool() { local log=$1 s=$2 rc=0; shift 2
  env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" -f "$D/$s" "$@" > "$log" 2>&1 || rc=$?
  echo "$rc"; }
# groen <navn> <rc> <log> <mønster…>: exit 0, den sidste linje er »<slut>«, og hvert mønster står i loggen.
groen() { local n=$1 rc=$2 log=$3 slut=$4; shift 4
  [ "$rc" = 0 ] && [ "$(tail -n 1 "$log")" = "$slut" ] || { rod "$n" "forventede exit 0 og slutlinjen $slut (exit $rc)" "$log"; return 0; }
  local m; for m in "$@"; do grep -qE -- "$m" "$log" || { rod "$n" "mønsteret $m mangler" "$log"; return 0; }; done
  ok "$n"; }
# roed <navn> <rc> <log> <kode> <antal fund>: exit ≠ 0, værktøjets egen fejl, og præcis så mange fund med koden.
roed() { local n=$1 rc=$2 log=$3 kode=$4 antal=$5 fundet
  fundet=$(grep -c "^$kode: " "$log")
  if [ "$rc" != 0 ] && grep -q 'division by zero' "$log" && [ "$fundet" = "$antal" ]; then ok "$n"
  else rod "$n" "forventede $antal fund med $kode og exit ≠ 0 (fandt $fundet, exit $rc)" "$log"; fi; }
# kopi <fra> <til>: en kopi af et snapshot (rækker og grænse), som en mutation kan ændre uden at røre originalen.
kopi() {
  q -c "INSERT INTO import_kontrol.snapshot(navn,tabel,pk,sha,kolonner) SELECT '$2',tabel,pk,sha,kolonner FROM import_kontrol.snapshot WHERE navn='$1'" || fail "kopi $1 → $2"
  q -c "INSERT INTO import_kontrol.snapshot_graense(navn,max_write_id) SELECT '$2',max_write_id FROM import_kontrol.snapshot_graense WHERE navn='$1'" || fail "grænse $1 → $2"; }

# --- skelet.sql ---
rc=$(tool "$tmp/sk1.log" skelet.sql -v foer=S1 -v efter=S4 -v import_id="$IMP" -v nyt=0)
groen skelet_s1_lig_s4_minus_accept "$rc" "$tmp/sk1.log" SKELET_OK 'accept_slettet=[1-9]' ' nye=0 fund=0$' '^SKELET\|ACCEPT_SLETTET\|private.interpretation\|[1-9]'
rc=$(tool "$tmp/sk2.log" skelet.sql -v foer=S4 -v efter=S6 -v import_id="$IMP" -v nyt=1)
groen skelet_s4_lig_s6_bortset_fra_genkoersel "$rc" "$tmp/sk2.log" SKELET_OK ' fund=0$' '^SKELET\|NY\|private.creation_import_godkendelse\|1$' 'uaendret=[1-9]'
rc=$(tool "$tmp/sk3.log" skelet.sql -v foer=S1 -v efter=S6 -v import_id="$IMP" -v nyt=1)
groen skelet_s1_lig_s6 "$rc" "$tmp/sk3.log" SKELET_OK ' fund=0$' 'accept_slettet=[1-9]'
rc=$(tool "$tmp/sk4.log" skelet.sql -v foer=S1 -v efter=S2 -v import_id="$IMP" -v nyt=0)
groen skelet_slaegt_status_undtaget "$rc" "$tmp/sk4.log" SKELET_OK '^SKELET\|STATUS\|slaegt\|1$' ' status=1 ' ' fund=0$'
rc=$(tool "$tmp/sk5.log" skelet.sql -v foer=S4 -v efter=S6 -v import_id="$IMP" -v nyt=0)
if [ "$rc" != 0 ] && grep -q '^IMPORT_SKELET_NY: ' "$tmp/sk5.log"; then ok skelet_genkoersel_kraever_nyt
else rod skelet_genkoersel_kraever_nyt "S4 mod S6 uden nyt=1 skulle afvises med IMPORT_SKELET_NY (exit $rc)" "$tmp/sk5.log"; fi
# Modbeviser: ÉN række ændret i en kopi af S4 (S4m …), og S1 mod kopien skal blive rød.
kopi S4 S4a; kopi S4 S4d; kopi S4 S4n; kopi S4 S4s
q -c "UPDATE import_kontrol.snapshot SET sha='0000000000000000000000000000000000000000000000000000000000000000',
        kolonner=kolonner||jsonb_build_object('sha256','andet')
      WHERE navn='S4a' AND (tabel,pk)=(SELECT tabel,pk FROM import_kontrol.snapshot WHERE navn='S4a' AND tabel='private.source_record' ORDER BY pk::text LIMIT 1)" || fail "mutation S4a"
rc=$(tool "$tmp/sk6.log" skelet.sql -v foer=S1 -v efter=S4a -v import_id="$IMP" -v nyt=0)
roed skelet_aendring_opdages "$rc" "$tmp/sk6.log" IMPORT_SKELET_AENDRET 1
q -c "DELETE FROM import_kontrol.snapshot WHERE navn='S4d' AND (tabel,pk)=(SELECT tabel,pk FROM import_kontrol.snapshot WHERE navn='S4d' AND tabel='private.source_record' ORDER BY pk::text LIMIT 1)" || fail "mutation S4d"
rc=$(tool "$tmp/sk7.log" skelet.sql -v foer=S1 -v efter=S4d -v import_id="$IMP" -v nyt=0)
# Den slettede skeletrække er ikke en accept-version: SLETTET (præcis ét fund uden for de fire accept-rækker, der står på fortrydelsens liste).
roed skelet_slettet_raekke_opdages "$rc" "$tmp/sk7.log" IMPORT_SKELET_SLETTET 1
q -c "INSERT INTO import_kontrol.snapshot(navn,tabel,pk,sha,kolonner) VALUES ('S4n','private.source_record','{\"id\": \"00000000-0000-0000-0000-000000000001\"}','1111111111111111111111111111111111111111111111111111111111111111','{}')" || fail "mutation S4n"
rc=$(tool "$tmp/sk8.log" skelet.sql -v foer=S1 -v efter=S4n -v import_id="$IMP" -v nyt=0)
roed skelet_ny_raekke_opdages "$rc" "$tmp/sk8.log" IMPORT_SKELET_NY 1
# Også med nyt=1 er en ny række uden INSERT på skrivelisten et fund.
rc=$(tool "$tmp/sk8b.log" skelet.sql -v foer=S4 -v efter=S4n -v import_id="$IMP" -v nyt=1)
roed skelet_ny_raekke_uden_listeraekke_opdages "$rc" "$tmp/sk8b.log" IMPORT_SKELET_NY 1
q -c "UPDATE import_kontrol.snapshot SET sha='2222222222222222222222222222222222222222222222222222222222222222',
        kolonner=kolonner||jsonb_build_object('navn','andet')
      WHERE navn='S4s' AND (tabel,pk)=(SELECT tabel,pk FROM import_kontrol.snapshot WHERE navn='S4s' AND tabel='slaegt' ORDER BY pk::text LIMIT 1)" || fail "mutation S4s"
rc=$(tool "$tmp/sk9.log" skelet.sql -v foer=S1 -v efter=S4s -v import_id="$IMP" -v nyt=0)
roed skelet_slaegt_andet_end_status_opdages "$rc" "$tmp/sk9.log" IMPORT_SKELET_AENDRET 1

# --- audit.sql ---
rc=$(tool "$tmp/au1.log" audit.sql -v foer=S0 -v efter=S6)
groen audit_s0_til_s6_groen "$rc" "$tmp/au1.log" AUDIT_OK ' aendret=0 slettet=0 nye=[1-9]' ' fund=0$' '^AUDIT\|NY\|private.creation_import_fortrydelse\|2$'
kopi S6 S6d; kopi S6 S6a; kopi S6 S6t
q -c "DELETE FROM import_kontrol.snapshot WHERE navn='S6d' AND (tabel,pk)=(SELECT tabel,pk FROM import_kontrol.snapshot WHERE navn='S6d' AND tabel='private.reimport_event' ORDER BY pk::text LIMIT 1)" || fail "mutation S6d"
rc=$(tool "$tmp/au2.log" audit.sql -v foer=S6 -v efter=S6d)
roed audit_slettet_opdages "$rc" "$tmp/au2.log" IMPORT_AUDIT_SLETTET 1
q -c "UPDATE import_kontrol.snapshot SET sha='3333333333333333333333333333333333333333333333333333333333333333',
        kolonner=kolonner||jsonb_build_object('payload','andet')
      WHERE navn='S6a' AND (tabel,pk)=(SELECT tabel,pk FROM import_kontrol.snapshot WHERE navn='S6a' AND tabel='private.reimport_event' ORDER BY pk::text LIMIT 1)" || fail "mutation S6a"
rc=$(tool "$tmp/au3.log" audit.sql -v foer=S6 -v efter=S6a)
roed audit_aendring_opdages "$rc" "$tmp/au3.log" IMPORT_AUDIT_AENDRET 1
q -c "UPDATE import_kontrol.snapshot SET sha='4444444444444444444444444444444444444444444444444444444444444444',
        kolonner=kolonner||jsonb_build_object('status','andet')
      WHERE navn='S6t' AND (tabel,pk)=(SELECT tabel,pk FROM import_kontrol.snapshot WHERE navn='S6t' AND tabel='private.reimport_batch' ORDER BY pk::text LIMIT 1)" || fail "mutation S6t"
rc=$(tool "$tmp/au4.log" audit.sql -v foer=S6 -v efter=S6t)
groen audit_tilladt_afslutning_groen "$rc" "$tmp/au4.log" AUDIT_OK ' aendret=1 slettet=0 ' ' fund=0$'

# --- uberoert.sql ---
rc=$(tool "$tmp/ub1.log" uberoert.sql -v foer=S0 -v efter=S4 -v import_id="$IMP")
groen uberoert_s0_s4_nul "$rc" "$tmp/ub1.log" 'UBEROERT_OK 0' 'eksisterende=[1-9]' 'fremmede=0 '
# En fremmed afledt karantænerække, der er væk efter fortrydelsen (regen_person_visning sletter den, også for en fremmed
# person), tilføjes til en kopi af S0; en fremmed note (ikke afledt) tilføjes til en anden.
kopi S0 S0q; kopi S0 S0n
q -c "INSERT INTO import_kontrol.snapshot(navn,tabel,pk,sha,kolonner) VALUES
  ('S0q','slaegtsnavn_karantaene','{\"person_id\": -999001}','5555555555555555555555555555555555555555555555555555555555555555',
   '{\"person_id\":\"a\",\"n_distinct\":\"b\",\"noteret_at\":\"c\"}'),
  ('S0n','note','{\"id\": -999001}','6666666666666666666666666666666666666666666666666666666666666666',
   '{\"id\":\"a\",\"indhold\":\"b\",\"privat\":\"c\",\"target_id\":\"d\",\"target_type\":\"e\"}')" || fail "mutation S0q/S0n"
rc=$(tool "$tmp/ub2.log" uberoert.sql -v foer=S0q -v efter=S4 -v import_id="$IMP")
groen uberoert_afledt_karantaene_slettet_tilladt "$rc" "$tmp/ub2.log" 'UBEROERT_OK 1' '^FREMMED\|SLETTET\|slaegtsnavn_karantaene\|\{"person_id": -999001\}\|\{\*\}\|.*\|tilladt$' ' tilladt=1 afvist=0 '
rc=$(tool "$tmp/ub3.log" uberoert.sql -v foer=S0n -v efter=S4 -v import_id="$IMP")
roed uberoert_ikke_afledt_slettet_afvist "$rc" "$tmp/ub3.log" IMPORT_UBEROERT_AFVIGER 1

# ---------- Resultat ----------
if [ "$FEJL" != 0 ]; then echo "TEST_FAILED: rundtur_syntetisk ($FEJL røde kontroller; basen $db er bevaret)" >&2; exit 1; fi
dropdb --if-exists "$db" 2>/dev/null
echo "OK rundtur_syntetisk (S0..S6: tilstand S0=S4=S6, skelet S1=S4=S6 minus accept, TOTAL S1=S5 med nye person-id'er, anden fortrydelse)"
