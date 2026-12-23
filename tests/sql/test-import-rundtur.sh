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
#      promotionsevidens_familiereference_aendrer_total    family_id i evidensen peget på en anden familie vender TOTAL
#      promotionsevidens_promotionsreference_aendrer_total supersedes_promotion_id sat vender TOTAL
#      promotionsevidens_ukendt_noegle_er_fund             en evidensnøgle uden regel er INDHOLDSHASH_JSON_NOEGLE_UKENDT
#      persona_noegle_aendring_aendrer_total               en persona-nøgle (ses kun gennem =person_persona) vender TOTAL
#      noegle_mutationer_tilbagefoert_stiller_total_tilbage
#      tilstand_aendring_aendrer_tilstand, tilstand_tilbagefoersel_stiller_tilstand_tilbage   modbevis for tilstand.sql
# 2. Dette script kører så skelet.sql, audit.sql og uberoert.sql på de gemte snapshots og viser, at hver kontrol kan blive rød
#    (en bevidst ændring af ÉN række i en kopi af et snapshot skal vende sammenligningen):
#      skelet_s1_lig_s4_minus_accept          S1 mod S4: kun importens accept-versioner og børneklausulens v1 (B50/B50a, import-l1b-rester c) er væk (7 rækker)
#      skelet_s5_lig_s6_minus_accept          S5 mod S6 (anden runde, streng): præcis kørsel 2's 7 accept-rækker er væk, ingen ny
#      skelet_glemt_accept_version_opdages    en accept-version, den anden fortrydelse har glemt, er IMPORT_SKELET_NY, også med nyt=1
#      skelet_glemt_v1_opdages                en børneklausul-v1, den anden fortrydelse har glemt, er IMPORT_SKELET_NY, også med nyt=1
#      skelet_s4_lig_s6_bortset_fra_genkoersel S4 mod S6 (nyt=1): kun genkørslens egne INSERT'er på skrivelisten er nye
#      skelet_s1_lig_s6                       S1 mod S6 (nyt=1)
#      skelet_slaegt_status_undtaget          S1 mod S2: kun slaegt.status er ændret
#      skelet_genkoersel_kraever_nyt          S4 mod S6 uden nyt=1 afvises (IMPORT_SKELET_NY)
#      skelet_aendring_opdages, skelet_slettet_raekke_opdages, skelet_ny_raekke_opdages, skelet_slaegt_andet_end_status_opdages,
#      skelet_ny_raekke_uden_listeraekke_opdages (en ny række uden INSERT på listen er et fund, også med nyt=1)
#      audit_s0_til_s6_groen, audit_slettet_opdages, audit_aendring_opdages, audit_tilladt_afslutning_groen
#      uberoert_s0_s4_nul, uberoert_s0_s6_nul, uberoert_afledt_karantaene_slettet_tilladt, uberoert_ikke_afledt_slettet_afvist
#      klasse_filter_skjuler_ikke_ukendt_tabel  indholdshash.sql -v klasse=slettes giver stadig INDHOLDSHASH_TABEL_UKENDT for en
#                                               uklassificeret tabel
# Exit ≠ 0 fra rundtur.sql er rødt, også med RUNDTUR_SLUT og lutter kendte OK-navne, og antallet af kontroller skal passe.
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
# Den kendte liste over rundtur.sql's kontroller (fix-runde 1, F3): præcis disse skal køre, og RUNDTUR_SLUT skal melde samme antal.
KONTROLLER=(tilstand_s0_lig_s4 tilstand_s0_lig_s6 tilstand_aendrer_sig_ved_skrivning total_s1_lig_s5_med_nye_personid nye_personid_i_s5
            anden_fortrydelse_virker genaabning_gav_ny_koersel_og_godkendelse indholdsnoegle_aendring_aendrer_total
            promotionsevidens_aendring_aendrer_total promotionsevidens_tilbagefoersel_stiller_total_tilbage
            promotionsevidens_familiereference_aendrer_total promotionsevidens_promotionsreference_aendrer_total
            promotionsevidens_ukendt_noegle_er_fund
            persona_noegle_aendring_aendrer_total noegle_mutationer_tilbagefoert_stiller_total_tilbage
            tilstand_aendring_aendrer_tilstand tilstand_tilbagefoersel_stiller_tilstand_tilbage)
for n in "${KONTROLLER[@]}"; do
  if grep -q "RUNDTUR_OK $n\$" "$tmp/rundtur.log"; then ok "$n"
  elif grep -q "RUNDTUR_FEJL $n " "$tmp/rundtur.log"; then rod "$n" "$(grep "RUNDTUR_FEJL $n " "$tmp/rundtur.log" | head -1 | sed 's/.*RUNDTUR_FEJL //')"
  else rod "$n" "kontrollen kørte ikke (rundtur.sql stoppede, exit $rc)"; fi
done
if ! grep -q '^RUNDTUR_SLUT' "$tmp/rundtur.log"; then
  echo "TEST_FAILED: rundtur_syntetisk (rundtur.sql stoppede før den var færdig, exit $rc)" >&2
  grep -E 'ERROR|INDHOLDSHASH_|IMPORT_[A-Z_]+:|FEJL' "$tmp/rundtur.log" | cut -c1-400 | tail -n 20 >&2
  echo "basen $db er bevaret til fejlfinding" >&2
  exit 1
fi
# exit ≠ 0 er rødt, også når RUNDTUR_SLUT står i loggen og alle kendte navne er OK (fx en ny, ulistet kontrol, der er rød).
[ "$rc" = 0 ] || rod rundtur_exitkode "rundtur.sql sluttede med exit $rc" "$tmp/rundtur.log"
slut_n=$(sed -n 's/^RUNDTUR_SLUT kontroller=\([0-9]*\) roede=.*/\1/p' "$tmp/rundtur.log")
[ "$slut_n" = "${#KONTROLLER[@]}" ] || rod rundtur_antal_kontroller "RUNDTUR_SLUT melder kontroller=${slut_n:-?}; listen har ${#KONTROLLER[@]}" "$tmp/rundtur.log"
[ "$(grep -c 'RUNDTUR_OK ' "$tmp/rundtur.log")" = "${#KONTROLLER[@]}" ] \
  || rod rundtur_ulistet_kontrol "antallet af RUNDTUR_OK-linjer er ikke ${#KONTROLLER[@]}" "$tmp/rundtur.log"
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
# Præcise tal (fix-runde 1, F1; import-l1b-rester c): kørslens egne rækker er tre fortolkninger (familie-accept v2, børneklausulens v2 og dens
# foreslåede v1), deres tre observationer og v1's part.
ACC=' accept_slettet=7 nye=0 fund=0$'
groen skelet_s1_lig_s4_minus_accept "$rc" "$tmp/sk1.log" SKELET_OK "$ACC" '^SKELET\|ACCEPT_SLETTET\|private.interpretation\|3$' \
  '^SKELET\|ACCEPT_SLETTET\|private.interpretation_observation\|3$' '^SKELET\|ACCEPT_SLETTET\|private.interpretation_party\|1$'
# Den anden runde, streng form: S5 (genkørslen skrevet) mod S6 (fortrudt igen) = præcis kørsel 2's accept-versioner, ingen ny række.
rc=$(tool "$tmp/sk1b.log" skelet.sql -v foer=S5 -v efter=S6 -v import_id="$IMP" -v nyt=0)
groen skelet_s5_lig_s6_minus_accept "$rc" "$tmp/sk1b.log" SKELET_OK "$ACC" '^SKELET\|ACCEPT_SLETTET\|private.interpretation\|3$' \
  '^SKELET\|ACCEPT_SLETTET\|private.interpretation_observation\|3$' '^SKELET\|ACCEPT_SLETTET\|private.interpretation_party\|1$'
# Kørsel 2's tillæg (rundtur.sql) lægger én dispositionsrække til fixturens 107 (107 + tillægget + godkendelsen = 109 nye).
rc=$(tool "$tmp/sk2.log" skelet.sql -v foer=S4 -v efter=S6 -v import_id="$IMP" -v nyt=1)
groen skelet_s4_lig_s6_bortset_fra_genkoersel "$rc" "$tmp/sk2.log" SKELET_OK ' fund=0$' ' nye=109 ' 'uaendret=[1-9]' \
  '^SKELET\|NY\|private.creation_import_disposition\|108$' '^SKELET\|NY\|private.creation_import_godkendelse\|1$'
rc=$(tool "$tmp/sk3.log" skelet.sql -v foer=S1 -v efter=S6 -v import_id="$IMP" -v nyt=1)
groen skelet_s1_lig_s6 "$rc" "$tmp/sk3.log" SKELET_OK ' accept_slettet=7 nye=109 fund=0$'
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
# Den slettede skeletrække er ikke en accept-version: SLETTET (præcis ét fund uden for de syv accept-rækker, der står på fortrydelsens liste).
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
# Fix-runde 1 (F1): en accept-version, som den anden fortrydelse har glemt, står tilbage i S6 som en NY række MED en INSERT på
# skrivelisten (genkørslens egen). Den gengives her: kørsel 2's accepterede fortolkning lægges tilbage i den levende tabel fra
# fortrydelsens egen kopi (private.creation_import_fortrydelse_raekke) og som skeletrække i en kopi af S6 (S6l). nyt=1 må ikke
# dække den (IMPORT_SKELET_NY); uden den gengivne række er S4 mod S6 med nyt=1 grøn (skelet_s4_lig_s6_bortset_fra_genkoersel).
kopi S6 S6l
glemt=$(a "SELECT r.pk->>'id' FROM private.creation_import_fortrydelse_raekke r JOIN private.creation_import_fortrydelse f ON f.id=r.fortrydelse_id
  JOIN private.creation_import_write w ON w.import_id=f.import_id AND w.tabel=r.tabel AND w.pk=r.pk AND w.op='INSERT'
  WHERE f.import_id='$IMP' AND r.tabel='private.interpretation' AND r.raekke->>'status'='accepted' AND (r.raekke->>'version')::int>1
    AND r.raekke->'decision_evidence' ? 'family_id' AND w.id>(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='S4')
  ORDER BY r.pk->>'id' LIMIT 1")
[ -n "$glemt" ] || fail "skelet_accept_lækage: kørsel 2's accept-version fandtes ikke på fortrydelsens liste med en INSERT efter S4"
q -c "SET session_replication_role=replica;
  INSERT INTO private.interpretation SELECT (jsonb_populate_record(NULL::private.interpretation, r.raekke)).*
    FROM private.creation_import_fortrydelse_raekke r WHERE r.tabel='private.interpretation' AND r.pk->>'id'='$glemt';
  INSERT INTO import_kontrol.snapshot(navn,tabel,pk,sha,kolonner) VALUES
    ('S6l','private.interpretation',jsonb_build_object('id','$glemt'),'7777777777777777777777777777777777777777777777777777777777777777','{}')" \
  || fail "gengivelse af den glemte accept-version"
rc=$(tool "$tmp/sk10.log" skelet.sql -v foer=S4 -v efter=S6l -v import_id="$IMP" -v nyt=1)
roed skelet_glemt_accept_version_opdages "$rc" "$tmp/sk10.log" IMPORT_SKELET_NY 1
grep -q "^IMPORT_SKELET_NY: private.interpretation .*accept-version" "$tmp/sk10.log" \
  || rod skelet_glemt_accept_version_opdages "fundet skulle nævne accept-versionen" "$tmp/sk10.log"
q -c "SET session_replication_role=replica; DELETE FROM private.interpretation WHERE id='$glemt'" || fail "oprydning efter den gengivne accept-version"
# import-l1b-rester (c): samme modbevis for børneklausulens v1, som en fortrydelse har glemt (S6v = kopi af S6 med v1 lagt tilbage).
kopi S6 S6v
glemt_v1=$(a "SELECT r.pk->>'id' FROM private.creation_import_fortrydelse_raekke r JOIN private.creation_import_fortrydelse f ON f.id=r.fortrydelse_id
  JOIN private.creation_import_write w ON w.import_id=f.import_id AND w.tabel=r.tabel AND w.pk=r.pk AND w.op='INSERT'
  WHERE f.import_id='$IMP' AND r.tabel='private.interpretation' AND r.raekke->>'method'='boerneklausul-v1' AND (r.raekke->>'version')::int=1
    AND w.id>(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='S4')
  ORDER BY r.pk->>'id' LIMIT 1")
[ -n "$glemt_v1" ] || fail "skelet_glemt_v1: kørsel 2's børneklausul-v1 fandtes ikke på fortrydelsens liste med en INSERT efter S4"
q -c "SET session_replication_role=replica;
  INSERT INTO private.interpretation SELECT (jsonb_populate_record(NULL::private.interpretation, r.raekke)).*
    FROM private.creation_import_fortrydelse_raekke r WHERE r.tabel='private.interpretation' AND r.pk->>'id'='$glemt_v1';
  INSERT INTO import_kontrol.snapshot(navn,tabel,pk,sha,kolonner) VALUES
    ('S6v','private.interpretation',jsonb_build_object('id','$glemt_v1'),'8888888888888888888888888888888888888888888888888888888888888888','{}')" \
  || fail "gengivelse af den glemte børneklausul-v1"
rc=$(tool "$tmp/sk11.log" skelet.sql -v foer=S4 -v efter=S6v -v import_id="$IMP" -v nyt=1)
roed skelet_glemt_v1_opdages "$rc" "$tmp/sk11.log" IMPORT_SKELET_NY 1
q -c "SET session_replication_role=replica; DELETE FROM private.interpretation WHERE id='$glemt_v1'" || fail "oprydning efter den gengivne v1"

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
# Fix-runde 1 (F1): også efter den anden fortrydelse er alle fremmede (eksisterende) rækker, som de var før importen.
rc=$(tool "$tmp/ub1b.log" uberoert.sql -v foer=S0 -v efter=S6 -v import_id="$IMP")
groen uberoert_s0_s6_nul "$rc" "$tmp/ub1b.log" 'UBEROERT_OK 0' 'eksisterende=[1-9]' 'fremmede=0 '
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

# --- indholdshash.sql: klasse-filteret skjuler ikke en uklassificeret tabel (fix-runde 1, F2) ---
# En opdigtet listerække i en tabel uden klasse (private.findes_ikke) skal give INDHOLDSHASH_TABEL_UKENDT også med -v klasse=slettes
# (filteret skal ikke kunne gøre fundet usynligt). Rækken fjernes igen bagefter.
q -c "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT import_id,batch_id,'opdigtet',max(seq)+1,'private.findes_ikke','{\"id\":-990079}'::jsonb,'INSERT','slettes',true
    FROM private.creation_import_write WHERE import_id='$IMP' GROUP BY import_id,batch_id LIMIT 1" || fail "opdigtet listerække"
rc=0; env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" -f "$D/indholdshash.sql" -v import_id="$IMP" -v klasse=slettes > "$tmp/ih1.log" 2>&1 || rc=$?
if [ "$rc" != 0 ] && grep -q '^INDHOLDSHASH_TABEL_UKENDT: private.findes_ikke ' "$tmp/ih1.log" && ! grep -q '^TOTAL|' "$tmp/ih1.log"; then
  ok klasse_filter_skjuler_ikke_ukendt_tabel
else rod klasse_filter_skjuler_ikke_ukendt_tabel "forventede INDHOLDSHASH_TABEL_UKENDT for private.findes_ikke med klasse=slettes og exit ≠ 0 (exit $rc)" "$tmp/ih1.log"; fi
q -c "SET session_replication_role=replica; DELETE FROM private.creation_import_write WHERE import_id='$IMP' AND tabel='private.findes_ikke'" || fail "oprydning af den opdigtede listerække"

# ---------- Resultat ----------
if [ "$FEJL" != 0 ]; then echo "TEST_FAILED: rundtur_syntetisk ($FEJL røde kontroller; basen $db er bevaret)" >&2; exit 1; fi
dropdb --if-exists "$db" 2>"$tmp/dropdb.err" || { echo "ADVARSEL: basen $db kunne ikke droppes; drop den selv: $(cat "$tmp/dropdb.err")" >&2; }
echo "OK rundtur_syntetisk (S0..S6: tilstand S0=S4=S6, skelet S1=S4=S6 minus accept, TOTAL S1=S5 med nye person-id'er, anden fortrydelse)"
