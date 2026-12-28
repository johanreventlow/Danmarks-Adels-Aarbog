#!/usr/bin/env bash
# #883 opgave 4 og frem (blokken tillaeg-kerne). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-kerne-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget og regelrækkerne skal derefter svare til en frisk base af HEAD, hele db-verify og
# test-tillaeg-binding og grupperne person, binding, faktum, vielse og fortryd skal være grønne, og blokken må kun låse de tabeller, der står i trin 3.
# Mangler, til blokken er færdig (opgave 12): før-kontrol, tilbagerulning og binding til tools/tillaeg-kerne-ddl/koer-blok.zsh.
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har. Trin 4 skal rulle
# den nye ændring tilbage først, og dens egen upgrade-test pensioneres (tests/ikke-i-ci.txt).
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls
#   · <præfiks>_p prods base med blokken · <præfiks>_i prods base til de tidligere tilbagerulninger · <præfiks>_k hele filkæden oven på blokken
#   · <præfiks>_v hele db-verify · <præfiks>_t test-tillaeg-binding, person og binding · <præfiks>_tf faktum · <præfiks>_tv vielse · <præfiks>_tr fortryd · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql.
set -euo pipefail
PROD_SQL=bdf2e260a71126fb5d58a90a9d74b1ccc6a523f3     # SQL'en i prod efter tillaeg-binding (27/12, §129, PR #971)

name=${1:?database-praefiks}
fail() { echo "TILLAEG_KERNE_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbi="${name}_i"; dbk="${name}_k"; dbv="${name}_v"; dbt="${name}_t"
blok=tillaeg-kerne
ddl=tools/tillaeg-kerne-ddl
for fil in schema.sql db-migrations.sql db-rls.sql db-verify.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blokken står præcis én gang og sidst, uden egen transaktion og uden DROP TRIGGER; HEAD har ingen anden blok, som basen mangler;
#    funktionskroppene er ordret som i schema.sql.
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
# En fælles funktion findes også på basis. En blok, der udelader den, kan godt bestå sammenligningen af de øvrige funktioner.
faelles = {"private.check_import_regel", "private.decide_source_persona_identity", "public.red_reimport_batch_result",
           "private.assertion_binding_current", "private.person_purge_plan_fra_historik", "private.person_purge_tilladt", "private.bogtekst_element_noegler", "private.creation_import_tabelklasse",
           "private.creation_import_projektion", "private.family_event_binding_ok",
           "private.import_fortryd_beregn", "private.import_fortryd_slet_tabel",
           "private.person_purge_preview_fra_plan", "public.red_slet_person_helt_preview", "private.person_purge_laasemaengder", "private.bogtekst_kontrol", "private.bogtekst_laasemaengde", "private.bogtekst_import_aaben", "private.bogtekst_valg_proev",
           "public.red_create_import", "public.red_genaabn_import"}
mangler = {navn for navn in faelles if not any(f.signatur.startswith(navn + "(") for f in blok.values())}
if mangler:
    sys.exit(f"fælles funktioner uden erstatning i blokken: {sorted(mangler)}")
if any(f.signatur == "private.creation_import_capture()" for f in blok.values()):
    sys.exit("creation_import_capture skal komme fra basis")
skaeve = [f.signatur for k, f in blok.items() if k not in skema or (skema[k].krop, skema[k].indstillinger, skema[k].definer) != (f.krop, f.indstillinger, f.definer)]
if skaeve or not blok:
    sys.exit(f"{len(blok)} funktioner i blokken; afvigende: {skaeve}")
PY
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
# Blokkene tillaeg-binding og tillaeg-status kan stadig køres med samme script (deres egne upgrade-tests er pensioneret).
bf=docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql
skaer db-migrations.sql "-- BEGIN tillaeg-binding" "-- END tillaeg-binding" > "$tmp/binding.sql"
skaer db-verify.sql "-- BEGIN-VERIFY tillaeg-binding" "-- END-VERIFY tillaeg-binding" > "$tmp/binding-enhed.sql"
bundet BINDING_BLOK "$tmp/binding.sql"; bundet BINDING_ENHED "$tmp/binding-enhed.sql"; bundet BINDING_FOER "$ddl/foer-tillaeg-binding.sql"
bundet BINDING_MAAL "$ddl/maal-tillaeg-binding.sql"; bundet BINDING_FORTRYD "$bf"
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
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til de to forrige blokkes filer"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
# Kataloget, regelrækkerne og om triggerne er slået til.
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
  q "$1" -At -c "SET client_min_messages=warning" -c BEGIN -c "CREATE TEMP TABLE eksisterende AS SELECT oid FROM pg_class" -f "$2" -c "SELECT DISTINCT (c.oid::regclass || ' ' || l.mode) COLLATE \"C\" FROM pg_locks l JOIN pg_class c ON c.oid = l.relation JOIN eksisterende e ON e.oid=c.oid
     WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm') AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
       AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) ORDER BY 1" -c ROLLBACK 2>&1
}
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

# 2) Prods base er rød: verify-enheden findes først med blokken.
roed "$dbp"; katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
# Rettighedsfilen må også kunne køres før det nye bevis og dets RPC'er findes.
laes_ind "$dbp" db-rls.sql
katalog "$dbp" "$tmp/base.kat"

echo "OK 2 enheden er rød på prods base ($PROD_SQL)"

# 3) Blokken låser kun det ventede; blokken to gange; katalog og regler som en frisk base; testene og hele db-verify.
ventet='private.creation_import ShareRowExclusiveLock
private.creation_import_disposition AccessExclusiveLock
private.creation_import_godkendelse AccessExclusiveLock
private.reimport_event AccessExclusiveLock'
out=$(laase "$dbp" "$tmp/deploy.sql") && [ "$out" = "$ventet" ] \
  || { echo "$out" >&2; fail "blokken tager andre låse end ventet"; }
paritet "$tmp/base.kat" "$dbp" "låseprøven ændrede kataloget"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/frisk.kat" "$dbp" "kataloget eller reglerne afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
out=$(laase "$dbp" "$tmp/deploy.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "anden kørsel af blokken låser en tabel"; }
deploy "$dbp"; paritet "$tmp/blok.kat" "$dbp" "anden kørsel ændrer noget"
out=$(binding_test "$dbt" "$dbp") && grep -qx 'OK tillaeg-binding (6)' <<<"$out" || { tail -8 <<<"$out" >&2; fail "testen er ikke grøn på den opgraderede base"; }
out=$(q "$dbt" -v gruppe=person -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: person (2)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "persongruppen er rød på den opgraderede base"; }
out=$(q "$dbt" -v gruppe=binding -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: binding (3)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "bindingsgruppen er rød på den opgraderede base"; }
createdb -T "$dbp" "${name}_tf"
out=$(q "${name}_tf" -v gruppe=faktum -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: faktum (10)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "faktumgruppen er rød på den opgraderede base"; }
createdb -T "$dbp" "${name}_tv"
out=$(q "${name}_tv" -v gruppe=vielse -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: vielse (10)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "vielsesgruppen er rød på den opgraderede base"; }
createdb -T "$dbp" "${name}_tr"
out=$(q "${name}_tr" -v gruppe=fortryd -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: fortryd (18)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "fortrydelsesgruppen er rød på den opgraderede base"; }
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
echo "OK 3 blokken to gange med kun de ventede låse, katalog og regler som en frisk base, test-tillaeg-binding, grupperne person, binding, faktum, vielse og fortryd, hele db-verify og $antal klassiske testgrupper"

# 4) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
kf=docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
# klassisk-imports enhed kender de funktioner, tillaeg-binding har ændret, og prøves derfor før tilbagerulningen.
skaer "$tmp/base-db-verify.sql" "-- BEGIN-VERIFY klassisk-import" "-- END-VERIFY klassisk-import" > "$tmp/ki-enhed.sql"
q "$dbi" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/ki-enhed.sql" > "$tmp/ki.log" 2>&1 || { tail -5 "$tmp/ki.log" >&2; fail "klassisk-imports verify-enhed er rød på prods base"; }
rul tillaeg-binding "$bf" "$ddl/foer-tillaeg-binding.sql" '^OK foer: '
echo "OK 4 tilbagerulningen af tillaeg-binding virker på prods base"

# 5) klassisk-imports tilbagerulning nægter stadig, når den skal.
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
echo "OK 5 klassisk-imports tilbagerulning nægter stadig"

# 6) Resten af kæden af tilbagerulninger, nyeste først.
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
echo "OK 6 tilbagerulningerne af de tolv blokke før tillaeg-binding virker på prods base"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbi, $dbk, $dbv, $dbt og ${name}_g_*"
echo "OK test-tillaeg-kerne-upgrade"
