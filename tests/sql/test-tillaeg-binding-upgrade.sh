#!/usr/bin/env bash
# #883 opgave 2 og 3 (blokken tillaeg-binding). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-binding-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget og regelrækkerne skal derefter svare til en frisk base af HEAD, hele db-verify og
# tests/sql/test-tillaeg-binding.sql skal være grønne, og blokken må kun låse det, runbooken lover. Tilbagerulningen
# docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql skal give basens katalog og regler igen og kunne køres to gange.
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har. Md5-summerne i
# tools/tillaeg-kerne-ddl/foer-tillaeg-binding.sql og i tilbagerulningen skal da ses efter. Trin 6 skal rulle den nye ændring tilbage først, og dens
# egen upgrade-test pensioneres (tests/ikke-i-ci.txt).
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls
#   · <præfiks>_p prods base med blokken · <præfiks>_i prods base til de tidligere tilbagerulninger · <præfiks>_k hele filkæden oven på blokken
#   · <præfiks>_v hele db-verify · <præfiks>_t test-tillaeg-binding.sql · <præfiks>_r test-tillaeg-binding.sql før blokken
#   · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql.
set -euo pipefail
PROD_SQL=22cda8f0b96bea4d3a55375c580b91967f5f9b2f     # SQL'en i prod efter klassisk-import (27/12, §128, PR #965)

name=${1:?database-praefiks}
fail() { echo "TILLAEG_BINDING_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbi="${name}_i"; dbk="${name}_k"; dbv="${name}_v"; dbt="${name}_t"; dbr="${name}_r"
blok=tillaeg-binding
ddl=tools/tillaeg-kerne-ddl
fortryd=docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql
for fil in schema.sql db-migrations.sql db-rls.sql db-verify.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blokken står præcis én gang og sidst, uden egen transaktion og uden DROP TRIGGER; HEAD har ingen anden blok, som basen mangler;
#    funktionskroppene er ordret som i schema.sql; efter mærket »Herfra låses der« defineres ingen funktion.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then fail "blokken må ikke have egen BEGIN/COMMIT"; fi
if grep -v '^--' "$tmp/deploy.sql" | grep -Eiq 'drop[[:space:]]+trigger'; then fail "blokken må ikke fjerne triggere: det låser tabellen helt i prod"; fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp "$tmp/blokke.head" "$tmp/blokke.base" >&2 || fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
python3 -I - "$PWD" "$tmp/deploy.sql" <<'PY' || fail "en funktion i blokken er ikke ens med schema.sql"
import importlib.util, sys
from pathlib import Path
rod = Path(sys.argv[1])
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("s", rod / "tools/bogtekst-sletning-ddl/synk.py")
s = importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)
blok = s.funktioner(Path(sys.argv[2]).read_text(encoding="utf-8"))
skema = s.funktioner((rod / "schema.sql").read_text(encoding="utf-8"))
skaeve = [f.signatur for k, f in blok.items() if k not in skema or (skema[k].krop, skema[k].indstillinger, skema[k].definer) != (f.krop, f.indstillinger, f.definer)]
if skaeve or len(blok) != 11:
    sys.exit(f"{len(blok)} funktioner i blokken (ventet 11); afvigende: {skaeve}")
PY
[ "$(grep -c '^-- Herfra låses der\.$' "$tmp/deploy.sql")" = 1 ] || fail "mærket »Herfra låses der« skal stå præcis én gang i blokken"
awk '/^-- Herfra låses der\.$/ {exit} {print}' "$tmp/deploy.sql" > "$tmp/uden-laas.sql"
awk 'p {print} /^-- Herfra låses der\.$/ {p=1}' "$tmp/deploy.sql" > "$tmp/med-laas.sql"
if grep -q '^CREATE' "$tmp/med-laas.sql"; then fail "der defineres noget efter mærket, altså under låsen"; fi
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BINDING_BLOK "$tmp/deploy.sql"; bundet BINDING_ENHED "$tmp/enhed.sql"; bundet BINDING_FOER "$ddl/foer-tillaeg-binding.sql"
bundet BINDING_MAAL "$ddl/maal-tillaeg-binding.sql"; bundet BINDING_FORTRYD "$fortryd"
# Blokken tillaeg-status kan stadig køres med samme script (dens egen upgrade-test er pensioneret).
skaer db-migrations.sql "-- BEGIN tillaeg-status" "-- END tillaeg-status" > "$tmp/status.sql"
skaer db-verify.sql "-- BEGIN-VERIFY tillaeg-status" "-- END-VERIFY tillaeg-status" > "$tmp/status-enhed.sql"
bundet BLOK "$tmp/status.sql"; bundet ENHED "$tmp/status-enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet MAAL "$ddl/maal.sql"
bundet FORTRYD docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql
if command -v zsh > /dev/null; then
  for b in tillaeg-binding tillaeg-status; do
    zsh "$ddl/koer-blok.zsh" "$b" > "$tmp/toerloeb.txt" 2>&1 && grep -q '^OK toerloeb: ' "$tmp/toerloeb.txt" || { cat "$tmp/toerloeb.txt" >&2; fail "tørløbet for $b fejlede"; }
  done
else
  echo "BEMÆRK: zsh findes ikke; tørløbet af koer-blok.zsh er sprunget over (SHA-summerne er kontrolleret)"
fi
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
# Kataloget, regelrækkerne og om triggerne er slået til (tilbagerulningen slår to fra og til igen).
katalog() {
  q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"
  q "$1" -At -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule r ORDER BY rule_key, rule_version" \
    -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule_line r ORDER BY rule_key" \
    -c "SELECT tgrelid::regclass||' '||tgname||' '||tgenabled::text FROM pg_trigger WHERE NOT tgisinternal ORDER BY 1" > "$2.raekker"
}
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" && diff "$1.raekker" "$tmp/nu.kat.raekker" >&2 || fail "$3"; }
bootstrap() {
  createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
laes_ind() { q "$1" -f "$2" > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "$2 kunne ikke indlæses i $1"; }; }
enhed() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/enhed.sql" 2>&1; }
groen() { local out; out=$(enhed "$1") && grep -qF "OK: $blok — " <<<"$out" || { echo "$out" >&2; fail "verify-enheden er ikke grøn på $1"; }; }
roed() { local out; if out=$(enhed "$1"); then fail "verify-enheden er grøn på $1 uden blokken"; fi
  grep -qF "VERIFY_FAILED: $blok — " <<<"$out" || { echo "$out" >&2; fail "forkert fejl på $1"; }; }
deploy() { q "$1" -1 -f "$tmp/deploy.sql" > "$tmp/deploy.log" 2>&1 || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }; }
# De låse på eksisterende tabeller ud over almindelig læsning og skrivning, som en fil tager; filen rulles tilbage. COLLATE "C": GitHubs base
# sorterer mellemrum og _ anderledes end en lokal.
laase() {
  q "$1" -At -c BEGIN -f "$2" -c "SELECT DISTINCT (c.oid::regclass || ' ' || l.mode) COLLATE \"C\" FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
     WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm') AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
       AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) ORDER BY 1" -c ROLLBACK 2>&1
}
foer() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$ddl/foer-tillaeg-binding.sql" 2>&1; }
# Testen kræver biografikontrakt version 2, som i prod. Den sættes på en kopi, så basen selv forbliver ren.
binding_test() {  # <kopi> <skabelon>
  createdb -T "$2" "$1"
  q "$1" -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "kontraktversionen kunne ikke sættes på $1"; }
  q "$1" -f tests/sql/test-tillaeg-binding.sql 2>&1
}

# 1) Frisk base af HEAD i begge rækkefølger og prods base, samtidig (uafhængige).
byg_f() { for fil in schema.sql db-rls.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done; }
byg_m() { for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbm" "$fil"; done; }
byg_p() { for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done; }
# Rollerne er fælles for hele serveren: opret dem én base ad gangen, før baserne bygges samtidig.
for base in "$dbf" "$dbm" "$dbp"; do bootstrap "$base"; done
byg_f & pid_f=$!; byg_m & pid_m=$!; byg_p
wait "$pid_f" || fail "den friske base kunne ikke bygges"; wait "$pid_m" || fail "den friske base kunne ikke bygges i den anden rækkefølge"
groen "$dbf"; katalog "$dbf" "$tmp/frisk.kat"
groen "$dbm"; paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base er rød: enheden og testen. Før-kontrollen er grøn, og den fanger en manglende forgænger og en ændret funktion.
roed "$dbp"
if out=$(binding_test "$dbr" "$dbp"); then fail "testen er grøn på prods base uden blokken"; fi
grep -q 'interpretation_promotion_rule_mode_check' <<<"$out" || { tail -8 <<<"$out" >&2; fail "testen er rød af en anden grund"; }
foer "$dbp" | grep -q "OK foer: " || fail "før-kontrollen er ikke grøn på prods base"
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
afvises() {  # <kode> <sql før filen, i samme transaktion>
  local out
  if out=$(q "$dbp" -1 -c "$2" -f "$ddl/foer-tillaeg-binding.sql" 2>&1); then fail "før-kontrollen er grøn efter: $2"; fi
  grep -q "$1:" <<<"$out" || { echo "$out" >&2; fail "før-kontrollen fejler ikke med $1 efter: $2"; }
}
afvises TB_FOER_FORGAENGER 'ALTER FUNCTION private.tillaeg_tilstand(jsonb,uuid) RENAME TO vaek'
afvises TB_FOER_FORGAENGER 'ALTER FUNCTION private.kildens_vielsesform(bigint) RENAME TO vaek'
for f in 'private.binding_value_matches(text,jsonb,text,text)' 'private.assertion_binding_current(uuid)' 'private.validate_interpretation_promotion_rule_predicate()' \
  'private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)' \
  'private.validate_interpretation_promotion_items(jsonb,boolean)' 'public.public_person_facts(bigint[])'; do
  afvises TB_FOER_AFVIGER "UPDATE pg_proc SET prosrc = prosrc || ' ' WHERE oid = '$f'::regprocedure"
done
afvises TB_FOER_FINDES "CREATE FUNCTION private.tillaeg_udsnit(integer) RETURNS integer LANGUAGE sql AS 'SELECT 1'"
paritet "$tmp/base.kat" "$dbp" "prøverne ændrede kataloget"
echo "OK 2 enheden og testen er røde, og før-kontrollen grøn og vågen, på prods base ($PROD_SQL)"

# 3) Kun sætningerne efter mærket låser; blokken to gange; katalog og regler som en frisk base; testene og hele db-verify.
out=$(laase "$dbp" "$tmp/uden-laas.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "delen før mærket fejler eller låser en tabel"; }
out=$(laase "$dbp" "$tmp/deploy.sql") && [ "$out" = "private.interpretation_promotion_rule AccessExclusiveLock" ] \
  || { echo "$out" >&2; fail "blokken tager andre låse, end runbooken lover"; }
paritet "$tmp/base.kat" "$dbp" "låseprøven ændrede kataloget"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/frisk.kat" "$dbp" "kataloget eller reglerne afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
if out=$(foer "$dbp"); then fail "før-kontrollen er grøn, selv om blokken er lagt på"; fi
grep -q 'TB_FOER_FINDES' <<<"$out" || { echo "$out" >&2; fail "før-kontrollen er rød af en anden grund"; }
out=$(laase "$dbp" "$tmp/deploy.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "anden kørsel af blokken låser en tabel"; }
deploy "$dbp"; paritet "$tmp/blok.kat" "$dbp" "anden kørsel ændrer noget"
out=$(binding_test "$dbt" "$dbp") && grep -qx 'OK tillaeg-binding (6)' <<<"$out" || { tail -8 <<<"$out" >&2; fail "testen er ikke grøn på den opgraderede base"; }
createdb -T "$dbp" "$dbk"
for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbk" "$fil"; done
paritet "$tmp/frisk.kat" "$dbk" "hele migrationen oven på blokken afviger fra en frisk base"
createdb -T "$dbp" "$dbv"
out=$(q "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
! grep 'VERIFY_FAILED' <<<"$out" >&2 && grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden"
grupper=$(sed -nE 's/^\\if :g_([a-z_]+)$/\1/p' tests/sql/test-ny-udgave-klassisk.sql)
antal=0
for g in $grupper; do
  createdb -T "$dbp" "${name}_g_$g"
  q "${name}_g_$g" -v gruppe="$g" -f tests/sql/test-ny-udgave-klassisk.sql > "$tmp/gruppe.log" 2>&1 || { tail -20 "$tmp/gruppe.log" >&2; fail "testgruppen $g fejlede på den opgraderede base"; }
  antal=$((antal + 1))
done
[ "$antal" -ge 15 ] || fail "test-ny-udgave-klassisk.sql har kun $antal grupper"
echo "OK 3 blokken to gange med kun de ventede låse, katalog og regler som en frisk base, test-tillaeg-binding, hele db-verify og $antal klassiske testgrupper"

# 4) Tilbagerulningen giver basens katalog og regler, kan køres to gange, og blokken kan lægges på igen.
out=$(laase "$dbp" "$fortryd") || true
[ "$out" = "private.interpretation_promotion_rule AccessExclusiveLock
private.interpretation_promotion_rule ShareRowExclusiveLock
private.interpretation_promotion_rule_line AccessExclusiveLock
private.interpretation_promotion_rule_line ShareRowExclusiveLock" ] || { echo "$out" >&2; fail "tilbagerulningen tager andre låse end ventet"; }
q "$dbp" -1 -f "$fortryd" > /dev/null; paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog og regler"; roed "$dbp"
q "$dbp" -1 -f "$fortryd" > /dev/null; paritet "$tmp/base.kat" "$dbp" "anden tilbagerulning ændrer noget"
foer "$dbp" | grep -q "OK foer: " || fail "før-kontrollen er ikke grøn efter tilbagerulningen"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 4 tilbagerulning (to gange) = basens katalog og regler; blokken igen = som første gang"

# 5) klassisk-imports tilbagerulning (dens upgrade-test er pensioneret) nægter stadig, når den skal, på prods base.
kf=docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql
skaer "$tmp/base-db-verify.sql" "-- BEGIN-VERIFY klassisk-import" "-- END-VERIFY klassisk-import" > "$tmp/ki-enhed.sql"
q "$dbi" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/ki-enhed.sql" > "$tmp/ki.log" 2>&1 || { tail -5 "$tmp/ki.log" >&2; fail "klassisk-imports verify-enhed er rød på prods base"; }
katalog "$dbi" "$tmp/ki.kat"
naegter() {  # <kode> <sql før tilbagerulningen, i samme transaktion>
  local out
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$dbi" -c "$2" -f "$kf" 2>&1 >/dev/null); then fail "klassisk-imports tilbagerulning nægtede ikke ($1)"; fi
  grep -qF "$1:" <<<"$out" || { echo "$out" >&2; fail "klassisk-imports tilbagerulning fejlede uden $1"; }
}
uden_noegler="SET LOCAL session_replication_role = replica"
batch() { echo "$uden_noegler; INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'$1','$2',1,'px',repeat('a',64))"; }
disposition() { echo "$uden_noegler; INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
  VALUES (gen_random_uuid(),1,'$1','px','$2',repeat('a',64),gen_random_uuid())"; }
naegter KI_FORTRYD_IMPORT "$(batch open '{}')"
naegter KI_FORTRYD_VIELSESFORM "INSERT INTO private.relation_persona_profile VALUES ('px',1,'{\"relation.marriage\":\"v3\"}','raw','klassisk')"
naegter KI_FORTRYD_DISPOSITION "$(disposition vielse_konfidens '{"konfidens":"formodet"}')"
naegter KI_FORTRYD_DISPOSITION "$(disposition samme_person '{}')"
naegter KI_FORTRYD_DISPOSITION "$(disposition foraeldre_par '{"klausuler":[{"ref":{"form":"flok"}}]}')"
for valg in '"doedsgraense":1900,"uafklarede_forslag":true,"doedsregel_version":2' '"kan_leve":true' '"forslag_ophav":"menneske"' '"uafklarede_forslag":true' '"mor_af_overskrift":true'; do
  profil='{"citation_label_template":"{page_from}","extractor_version":"1","observation_extraction_method":"x","rendition_key":"x","rendition_kind":"x","rendition_metadata":{},"run_key_prefix":"x","schema_version":"1",'"$valg}"
  naegter KI_FORTRYD_SKRIVERPROFIL "$uden_noegler; INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
    SELECT 1,'px','1',private.reimport_canonical_json_sha256(c),c FROM (SELECT '$profil'::jsonb) x(c)"
done
naegter KI_FORTRYD_SAMME_SOM "$uden_noegler; INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) VALUES (gen_random_uuid(),'samme-som:px','samme_som','{}',repeat('a',64))"
naegter KI_FORTRYD_SAMME_SOM "$(batch finalized '{"samme_som":1}')"
paritet "$tmp/ki.kat" "$dbi" "tilbagerulningen nægtede, men ændrede kataloget"
echo "OK 5 klassisk-imports tilbagerulning nægter stadig på prods base"

# 6) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
rul klassisk-import "$kf" tools/klassisk-import-ddl/foer.sql '^OK foer: '
rul tillaeg-status docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql "$ddl/foer.sql" '^OK foer: '
rul vielse-tekst docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql tools/vielse-tekst-ddl/foer.sql '^OK foer: '
rul slaegtsmedlem-uden-linje tools/slaegtsmedlem-uden-linje-ddl/fortryd.sql tools/slaegtsmedlem-uden-linje-ddl/foer.sql '^OK foer: '
rul bogtekst-sletning docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql tools/bogtekst-sletning-ddl/foer.sql '^OK foer: '
rul ugift-union docs/runbooks/2026-12-26-ugift-union-ddl-fortryd.sql docs/runbooks/2026-12-26-ugift-union-foer.sql '^OK foer: '
rul slet-spaerring docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql docs/runbooks/2026-12-26-slet-spaerring-foer.sql '^OK foer: '
rul vielse-synlighed docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql tools/vielse-synlighed-ddl/foer.sql '^OK foer: '
rul import-dato-omkring docs/runbooks/2026-12-25-import-dato-omkring-ddl-fortryd.sql docs/runbooks/2026-12-25-import-dato-omkring-foer.sql IMPORT_DATO_FOER_OK
rul redaktion-etape3 docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql tools/redaktion-etape3-ddl/foer.sql '^OK foer: '
rul fakta-laeseregel docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql tools/fakta-laeseregel-ddl/foer.sql '^OK foer: '
rul import-maaling docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql docs/runbooks/2026-12-23-7b-maaling-foer.sql '^IMPORT_MAALING_FOER_OK$'
echo "OK 6 tilbagerulningerne af de tolv forrige blokke virker på prods base"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbi, $dbk, $dbv, $dbt, $dbr og ${name}_g_*"
echo "OK test-tillaeg-binding-upgrade"
