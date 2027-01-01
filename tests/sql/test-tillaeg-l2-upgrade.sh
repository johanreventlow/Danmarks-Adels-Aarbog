#!/usr/bin/env bash
# #883, skriveren til øvrige oplysninger (blokken tillaeg-l2). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-l2-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget og regelrækkerne skal derefter svare til en frisk base af HEAD, hele db-verify,
# tests/sql/test-tillaeg-l2.sql, tests/sql/test-tillaeg-binding.sql og importens regler for ældre årbøger skal være grønne, og blokken må kun
# låse reglernes tabel og viewet, første gang.
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes, og python3 tools/tillaeg-l2-ddl/byg.py køres; trin 0 stopper, hvis HEAD har en blok,
# basen ikke har, eller hvis kørescriptets filer ikke passer til PROD_SQL og blokken.
# Trin 4 ruller blokken tilbage og lægger den på igen. Selve kørescriptet prøves af tools/tillaeg-l2-ddl/proev-lokalt.sh, som ikke kører i CI.
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls
#   · <præfiks>_p prods base med blokken · <præfiks>_k hele filkæden oven på blokken · <præfiks>_v hele db-verify · <præfiks>_t test-tillaeg-binding
#   og test-tillaeg-l2 · <præfiks>_r test-tillaeg-l2 før blokken · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql
#   · <præfiks>_n tilbagerulningen · <præfiks>_n_l2 og <præfiks>_n_nye_l2 den med en fortrudt og en udgivet import.
set -euo pipefail
PROD_SQL=7b1d29e811fd9aeb1db147c2cb2050aadb449955     # SQL'en i prod efter tillaeg-nye-personer (1/1-2027, §139, PR #1007)

name=${1:?database-praefiks}
fail() { echo "TILLAEG_L2_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbk="${name}_k"; dbv="${name}_v"; dbt="${name}_t"; dbr="${name}_r"; dbn="${name}_n"
blok=tillaeg-l2
for fil in schema.sql db-migrations.sql db-rls.sql; do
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
if grep -Eq '^CREATE .*FUNCTION' "$tmp/med-laas.sql"; then fail "der defineres en funktion efter mærket, altså under låsen"; fi
ddl=tools/tillaeg-l2-ddl
python3 $ddl/byg.py --tjek > /dev/null || fail "$ddl passer ikke til PROD_SQL og blokken; kør python3 $ddl/byg.py"
out=$(zsh $ddl/koer-blok.zsh 2>&1) && grep -q '^OK toerloeb: ' <<<"$out" || { echo "$out" >&2; fail "kørescriptets tørløb er rødt"; }
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og kørescriptets filer passer til begge"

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
# De låse på eksisterende tabeller og views ud over almindelig læsning og skrivning, som en fil tager; filen rulles tilbage. COLLATE "C": GitHubs
# base sorterer mellemrum og _ anderledes end en lokal.
laase() {
  q "$1" -At -c BEGIN -f "$2" -c "SELECT DISTINCT (c.oid::regclass || ' ' || l.mode) COLLATE \"C\" FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
     WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm') AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
       AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) ORDER BY 1" -c ROLLBACK 2>&1
}
# Testene kræver biografikontrakt version 2, som i prod. Den sættes på en kopi, så basen selv forbliver ren.
kopi_v2() {  # <kopi> <skabelon>
  createdb -T "$2" "$1"
  q "$1" -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "kontraktversionen kunne ikke sættes på $1"; }
}

# 1) Frisk base af HEAD i begge rækkefølger og prods base, samtidig (uafhængige). Kataloget efter kun schema.sql og db-rls.sql er facit: det tages,
#    før db-migrations.sql kører, fordi blokken også ligger dér.
byg_f() {
  for fil in schema.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
  katalog "$dbf" "$tmp/skema.kat"
  for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
}
byg_m() { for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbm" "$fil"; done; }
byg_p() { for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done; }
# Rollerne er fælles for hele serveren: opret dem én base ad gangen, før baserne bygges samtidig.
for base in "$dbf" "$dbm" "$dbp"; do bootstrap "$base"; done
byg_f & pid_f=$!; byg_m & pid_m=$!; byg_p
wait "$pid_f" || fail "den friske base kunne ikke bygges"; wait "$pid_m" || fail "den friske base kunne ikke bygges i den anden rækkefølge"
[ -s "$tmp/skema.kat" ] && [ -s "$tmp/skema.kat.raekker" ] || fail "kataloget efter schema.sql og db-rls.sql mangler"
paritet "$tmp/skema.kat" "$dbf" "migrationerne giver et andet katalog end schema.sql og db-rls.sql"
groen "$dbf"; katalog "$dbf" "$tmp/frisk.kat"
groen "$dbm"; paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base er rød: enheden og testen.
roed "$dbp"; katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbn"
kopi_v2 "$dbr" "$dbp"
if out=$(q "$dbr" -f tests/sql/test-tillaeg-l2.sql 2>&1); then fail "testen er grøn på prods base uden blokken"; fi
grep -q 'TILLAEG_L2_FAILED: de fire regelrækker' <<<"$out" || { tail -8 <<<"$out" >&2; fail "testen er rød af en anden grund"; }
echo "OK 2 enheden og testen er røde på prods base ($PROD_SQL)"

# 3) Kun sætningerne efter mærket låser; blokken to gange; katalog og regler som en frisk base; testene og hele db-verify.
out=$(laase "$dbp" "$tmp/uden-laas.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "delen før mærket fejler eller låser en tabel"; }
out=$(laase "$dbp" "$tmp/deploy.sql") && [ "$out" = "private.interpretation_predicate_promotable AccessExclusiveLock
private.interpretation_promotion_rule AccessExclusiveLock" ] || { echo "$out" >&2; fail "blokken tager andre låse end ventet"; }
paritet "$tmp/base.kat" "$dbp" "låseprøven ændrede kataloget"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/frisk.kat" "$dbp" "kataloget eller reglerne afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
out=$(laase "$dbp" "$tmp/deploy.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "anden kørsel af blokken låser en tabel"; }
deploy "$dbp"; paritet "$tmp/blok.kat" "$dbp" "anden kørsel ændrer noget"
kopi_v2 "$dbt" "$dbp"
out=$(q "$dbt" -f tests/sql/test-tillaeg-l2.sql 2>&1) && grep -qx 'OK tillaeg-l2 (6)' <<<"$out" || { tail -8 <<<"$out" >&2; fail "test-tillaeg-l2 er ikke grøn på den opgraderede base"; }
out=$(q "$dbt" -f tests/sql/test-tillaeg-binding.sql 2>&1) && grep -qx 'OK tillaeg-binding (6)' <<<"$out" || { tail -8 <<<"$out" >&2; fail "test-tillaeg-binding er ikke grøn på den opgraderede base"; }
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
echo "OK 3 blokken to gange med kun de ventede låse, katalog og regler som en frisk base, test-tillaeg-l2, test-tillaeg-binding, hele db-verify og $antal klassiske testgrupper"

# 4) Kørescriptets før-kontrol er grøn på prods base og siger til, når blokken er der. Tilbagerulningen giver prods katalog og regler igen, to gange, og nægter,
#    når en binding bruger reglerne. Blokken kan lægges på igen.
foer() {  # <base> <ventet tekst> <ventet: 0 eller 1>
  local rc=0 out; out=$(q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f $ddl/foer.sql 2>&1) || rc=1
  [ "$rc" = "$3" ] && grep -qF "$2" <<<"$out" || { echo "$out" >&2; fail "før-kontrollen på $1 gav ikke »$2«"; }
}
fortryd() { q "$1" -1 -f $ddl/fortryd.sql > "$tmp/fortryd.log" 2>&1; }
foer "$dbn" 'OK foer: ' 0
deploy "$dbn"; foer "$dbn" 'L2_FOER_BLOK_FINDES' 1
fortryd "$dbn" || { tail -5 "$tmp/fortryd.log" >&2; fail "tilbagerulningen fejlede"; }
paritet "$tmp/base.kat" "$dbn" "tilbagerulningen giver ikke prods katalog og regler"; roed "$dbn"; foer "$dbn" 'OK foer: ' 0
fortryd "$dbn" || { tail -5 "$tmp/fortryd.log" >&2; fail "tilbagerulningen kan ikke køres igen"; }
paritet "$tmp/base.kat" "$dbn" "tilbagerulningen to gange ændrer noget"
deploy "$dbn"; groen "$dbn"; paritet "$tmp/blok.kat" "$dbn" "blokken oven på tilbagerulningen giver et andet katalog"
# En opdigtet binding uden sin fortolkning, lagt ind uden triggere og fremmednøgler: alene regelnøglen skal stoppe tilbagerulningen.
q "$dbn" -c BEGIN -c 'SET LOCAL session_replication_role = replica' -c "INSERT INTO private.interpretation_promotion(id, interpretation_id, rule_key, rule_version, target_type,
  target_id, evidence, promoted_by, promoted_by_name) VALUES (gen_random_uuid(), gen_random_uuid(), 'person-floruit-v1', 1, 'assertion', -1, '{\"prøve\": 1}', gen_random_uuid(), 'prøve')" -c COMMIT
! fortryd "$dbn" && grep -qF 'L2_FORTRYD_BRUGT: bindinger 1' "$tmp/fortryd.log" || { tail -5 "$tmp/fortryd.log" >&2; fail "tilbagerulningen nægter ikke, når en regel er i brug"; }
paritet "$tmp/blok.kat" "$dbn" "den afviste tilbagerulning ændrede noget"
# De rigtige importprogrammers data: gruppen l2 ender med en fortrudt import, nye_l2 med en udgivet.
for g in l2 nye_l2; do
  createdb -T "$dbp" "${dbn}_$g"
  q "${dbn}_$g" -v gruppe="$g" -f tests/sql/test-tillaeg-kerne.sql > "$tmp/gruppe.log" 2>&1 && grep -qx "OK tillaeg-kerne: $g (1)" "$tmp/gruppe.log" \
    || { tail -12 "$tmp/gruppe.log" >&2; fail "gruppen $g er rød på den opgraderede base"; }
done
fortryd "${dbn}_l2" || { tail -5 "$tmp/fortryd.log" >&2; fail "tilbagerulningen virker ikke efter en fortrudt import"; }
! fortryd "${dbn}_nye_l2" && grep -q 'L2_FORTRYD_BRUGT: bindinger [1-9][0-9]*, importer 1, paastande [1-9]' "$tmp/fortryd.log" \
  || { tail -5 "$tmp/fortryd.log" >&2; fail "tilbagerulningen nægter ikke med en udgivet import"; }
echo "OK 4 tilbagerulningen to gange med katalog og regler som i prod, og blokken igen; den nægter, når en regel er i brug og med en udgivet import, og virker efter en fortrudt"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbk, $dbv, $dbt, $dbr, $dbn* og ${name}_g_*"
echo "OK test-tillaeg-l2-upgrade"
