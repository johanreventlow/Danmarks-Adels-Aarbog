#!/usr/bin/env bash
# 7b L1b PR 3 (Task 15a). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-import-fortryd-upgrade.sh <database-præfiks> <prod-base-commit>
# Basen er prod efter biografi-forlaengelse (20/12 §99). Blokkene import-rygrad-l1b og import-fortryd-l1b lægges oven på i rækkefølge.
# De to nyoprettede databaser bevares til inspektion.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "IMPORT_FORTRYD_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit skal være en git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbp="${name}_p"
enhed=import-fortryd-l1b
for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$base:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END biografi-forlaengelse' ] ||
  fail "basens db-migrations.sql slutter ikke med biografi-forlaengelse (prods SQL efter §99)"

udsnit() {
  awk -v fra="$2" -v til="$3" '
    $0==fra { n++; if (n==1) p=1 }
    p { print }
    $0==til && p { p=0; m++ }
    END { if (n!=1 || m!=1) exit 1 }' "$1"
}
udsnit db-migrations.sql "-- BEGIN import-rygrad-l1b" "-- END import-rygrad-l1b" > "$tmp/deploy-rygrad.sql" ||
  fail "rygrad-blokken mangler eller er dubleret"
udsnit db-migrations.sql "-- BEGIN $enhed" "-- END $enhed" > "$tmp/deploy.sql" ||
  fail "migrationsblokken mangler eller er dubleret"
udsnit db-verify.sql "-- BEGIN-VERIFY $enhed" "-- END-VERIFY $enhed" > "$tmp/unit.sql" ||
  fail "verify-enheden mangler eller er dubleret"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
groen() {
  local out
  out=$(q "$1" -f "$tmp/unit.sql" 2>&1) || { echo "$out" >&2; fail "verify er rød på $1"; }
  grep -q "OK: $enhed — " <<<"$out" || fail "verify nåede ikke sin OK-linje på $1"
}

bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do q "$dbf" -f "$fil" > /dev/null; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"

bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbp" -f "$tmp/base-$fil" > /dev/null; done
q "$dbp" -1 -f "$tmp/deploy-rygrad.sql"
out=$(q "$dbp" -f "$tmp/unit.sql" 2>&1) && fail "verify er grøn før blokken"
grep -qF 'VERIFY_FAILED: import-fortryd-l1b — private.import_overgang_startstatus(text) mangler' <<<"$out" ||
  { echo "$out" >&2; fail "forkert verify-fejl før blokken"; }

q "$dbp" -1 -f "$tmp/deploy.sql"
groen "$dbp"
katalog "$dbp" "$tmp/foerste"
q "$dbp" -1 -f "$tmp/deploy.sql"
groen "$dbp"
katalog "$dbp" "$tmp/anden"
cmp -s "$tmp/foerste" "$tmp/anden" || fail "anden kørsel ændrede kataloget"
# schema.sql rummer også red_opret_foraeldrefamilie (blokken red-opret-foraeldrefamilie, lagt efter prods commit); læg den oven på,
# før kataloget sammenlignes med den friske base.
udsnit db-migrations.sql "-- BEGIN red-opret-foraeldrefamilie" "-- END red-opret-foraeldrefamilie" > "$tmp/deploy-foraeldrefamilie.sql" ||
  fail "blokken red-opret-foraeldrefamilie mangler eller er dubleret"
q "$dbp" -1 -f "$tmp/deploy-foraeldrefamilie.sql"
q "$dbp" -1 -f "$tmp/deploy-foraeldrefamilie.sql"
katalog "$dbp" "$tmp/tredje"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/tredje"

for db in "$dbf" "$dbp"; do
  for gruppe in begin_uaendret overgang_startstatus overgang_kun_et_element replay_gammel_koersel_afvist \
      s3_autorisation_uden_for_import_afvist skrevet_kraever_daekning skrevet_kraever_lukkede_batches \
      skrevet_kraever_godkendelse_nuvaerende_koersel skrevet_kraever_udskudt_forberedt stub_writere_afviser \
      laaseorden_family_create overgang_replay_afvist_foer_forbrug anden_aktivering_ny_autorisation \
      laase_samme_som_to_sessioner skriv_og_fjern_rundtur skriv_fjern_skriv slettetilladelse_kraeves \
      slettetilladelse_lukket_liste slettetilladelse_lever_kun_i_transaktion fjern_bevarer_fremmede \
      aktiver_skjul_aktiver aktivering_kun_importens_personer \
      aktivering_atomisk udskudte_skrives_ved_aktivering \
      skjul_fjerner_udskudte to_narrativer_skjules \
      udskudte_skriv_tager_selv_advisory \
      status_overgange anon_rest_og_rpc_foer_under_og_efter \
      b11_label_for_hovedperson boernekilde_vises_efter_aktivering \
      uden_koordinat_synlig_paa_slaegtssiden aktivering_roerer_ikke_kort_samme \
      overgang_forældet_autorisation_afvist overgang_forkert_nr_afvist \
      slettetilladelse_kun_i_batch fjern_rydder_kun_egne_tilladelser \
      aktivering_afviser_fremmede_narrativer aktivering_ingen_change_set \
      start_null_hash_afvist \
      purge_efter_fortryd_importperson kopi_personbaerende_har_person skelet_boerneklausul_slettet \
      feed_pin_stopper_fortryd laaseorden_fortryd_struktur_og_p8 \
      import_fortryd_personer_fan_out purge_historik_slettet_familie skjul_efter_partner_purge purge_redaktoer_slettet_familie \
      purge_spoegelsesfamilie_alle_medlemmer purge_barnloes_importaegtefaelle purge_fremmed_familie_ikke_spoegelse \
      fortryd_change_set_afviser_importens_saet redaktion_kan_ikke_fortryde_fortrydelsen \
      aktivering_ingen_change_set_udskudt \
      publicer_udgave_springer_import_over publicer_personer_springer_import_over publicer_efter_aktivering_uaendret \
      publicer_uden_import_bitidentisk \
      fremmed_change_set_lukker aendring_og_tilbagefoering_lukker vindue_foer_foerste_egne_change_set egne_change_sets_lukker_ikke \
      fjorten_dage_lukker frist_efter_skjul_lukker frist_afgraenser_opslaget kortred_praedikat_foelger_kolonnen kortred_aaben_lukker_efter_14_dage genaabn_kun_fra_fortrudt \
      ny_koersel_afspiller_ikke_gammel_batch purge_change_set_lukker_vindue narrativ_fortryd_lukker_vindue \
      s8_genkoersel_efter_genaabn fjernet_koepost_og_genaabn; do
    q "$db" -v gruppe="$gruppe" -f tests/sql/test-import-fortryd.sql
  done
done
for gruppe in register acl; do q "$dbp" -v gruppe="$gruppe" -f tests/sql/test-import-evidens.sql; done
if ! q "$dbp" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1; then
  tail -35 "$tmp/verify.log" >&2
  fail "fuld db-verify fejlede"
fi
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
echo "OK test-import-fortryd-upgrade ($dbf og $dbp)"
