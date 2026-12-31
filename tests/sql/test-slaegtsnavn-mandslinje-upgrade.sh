#!/usr/bin/env bash
# Slægtsnavne, der følger mandslinjen (blokken slaegtsnavn-mandslinje). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-slaegtsnavn-mandslinje-upgrade.sh <database-præfiks>
# Blokken lægges på prods SQL (PROD_SQL nedenfor) med opdigtede personer; kataloget skal derefter svare til en frisk base af HEAD, og
# verify-enheden og testen skal være grønne. Tilbagerulningen tools/slaegtsnavn-mandslinje-ddl/fortryd.sql skal give basens katalog igen; blokken ændrer ingen viste navne.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har. Kroppene i foer.sql
# og fortryd.sql skal da ses efter.
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls · <præfiks>_p prods base med blokken
#   · <præfiks>_v hele db-verify med blokken · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql
set -euo pipefail
PROD_SQL=85543ec3a76e4f0e6ad979fdbbf4b4bc3e2ae2c1     # main 31/12 med ti-aar-efter-doeden (#991, §135), som er i prod

name=${1:?database-praefiks}
fail() { echo "SLAEGTSNAVN_MANDSLINJE_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"
blok=slaegtsnavn-mandslinje
ddl=tools/slaegtsnavn-mandslinje-ddl
fortryd=$ddl/fortryd.sql
soegeord=tools/navneformer-ddl/soegeord.sql

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst uden egen transaktionsstyring, verify-enheden står sidst i db-verify.sql, HEAD har
#    ingen anden blok, som basen mangler, de tre funktioner står ordret i schema.sql, tilbagerulningen har prods kroppe ordret, og koer-blok.zsh
#    er bundet til netop disse filer.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp -s "$tmp/blokke.head" "$tmp/blokke.base" || { diff "$tmp/blokke.base" "$tmp/blokke.head" >&2 || true
  fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL til prods nuværende SQL"; }
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
# Funktionerne i blokken er ordret schema.sql's (bortset fra »public.« foran navnet), og dem i tilbagerulningen er ordret prods.
python3 -I - "$PWD" "$tmp" "$fortryd" <<'PY' || fail "en funktion i blokken eller tilbagerulningen afviger"
import re, sys
from pathlib import Path
rod, tmp = Path(sys.argv[1]), Path(sys.argv[2])
MOENSTER = re.compile(r"^CREATE OR REPLACE FUNCTION (?:public\.)?([\w.]+)\(.*?\bAS (\$\w*\$).*?\2[^;]*;", re.M | re.S)
laes = lambda f: {m[1]: m[0].replace("FUNCTION public.", "FUNCTION ", 1) for m in MOENSTER.finditer(Path(f).read_text(encoding="utf-8"))}
for navn, del_, hel, antal in (("blokken", tmp / "deploy.sql", rod / "schema.sql", 11), ("tilbagerulningen", rod / sys.argv[3], tmp / "base-schema.sql", 3)):
    a, b = laes(del_), laes(hel)
    skaeve = [k for k, f in a.items() if b.get(k) != f]
    if skaeve or len(a) != antal:
        sys.exit(f"{navn}: {len(a)} funktioner (ventet {antal}); afvigende: {skaeve}")
PY
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet FORTRYD "$fortryd"; bundet SOEGEORD "$soegeord"
echo "OK 0 blokken er ens med schema.sql, tilbagerulningen er prods kroppe, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
laes_ind() { q "$1" -f "$2" > "$tmp/ind.log" 2>&1 || { tail -5 "$tmp/ind.log" >&2; fail "$2 kunne ikke indlæses i $1"; }; }
enhed() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/enhed.sql" 2>&1; }
groen() {
  local out
  out=$(enhed "$1") || { echo "$out" >&2; fail "verify-enheden $blok er rød på $1"; }
  grep -qF "OK: $blok — " <<<"$out" || { echo "$out" >&2; fail "verify-enheden $blok nåede ikke sin OK-linje på $1"; }
}
roed() {
  local out
  if out=$(enhed "$1"); then fail "verify-enheden $blok er grøn på $1 uden blokken"; fi
  grep -qF "VERIFY_FAILED: $blok — " <<<"$out" || { echo "$out" >&2; fail "forkert fejl fra $blok på $1 uden blokken"; }
}
deploy() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" > "$tmp/deploy.log" 2>&1 || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }; }
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" || fail "$3"; }
ren_test() { q "$1" -f tests/sql/test-slaegtsnavn-mandslinje.sql 2>&1; }

# 1) Frisk base af HEAD i begge katalogrækkefølger.
bootstrap "$dbf"
for fil in schema.sql db-rls.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk.kat"
bootstrap "$dbm"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbm" "$fil"; done
groen "$dbm"
paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base: enheden og testen er røde, før blokken er kørt.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done
roed "$dbp"
if out=$(ren_test "$dbp"); then fail "testen er grøn på prods base uden blokken"; fi
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbv"     # uden de opdigtede personer, til trin 6
# Seks opdigtede medlemmer af »Eksempelfleth«: to har navnet allerede (klammer; »til«), én efter en skrivemåde, tre ikke.
q "$dbp" <<'SQL'
INSERT INTO source(id, slags, titel) VALUES (-74001, 'bog', 'Prøvebogen');
INSERT INTO lineage(id, source_id, kode, navn, slaegtsnavn) VALUES (-74001, -74001, 'P', 'Prøveslægten', 'Eksempelfleth');
CREATE TEMP TABLE t AS SELECT -74100 - nr AS id, navn FROM unnest(ARRAY['Ole [Eksempelfleth]', 'Per Eksempelfleth til Prøvegaard', 'Bo von Eksempelflet', 'Ib', 'Jens Eksempelfleth Hansen', 'Nis']) WITH ORDINALITY x(navn, nr);
INSERT INTO person(id, levende, privat, staged) SELECT id, false, false, false FROM t;
INSERT INTO person_lineage_membership(person_id, lineage_id, role) SELECT id, -74001, 'member' FROM t;
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype) SELECT id, 'person', id, 'navn' FROM t;
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst) SELECT id, 'fact', id, navn FROM t;
INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) SELECT 'fact', id, id, 'afklaret' FROM t;
SQL
navne() { q "$1" -At -c "SELECT string_agg(visning_fuldt_navn, ' | ' ORDER BY id DESC) FROM person WHERE id BETWEEN -74106 AND -74101"; }
foer_navne='Ole [Eksempelfleth] | Per Eksempelfleth til Prøvegaard | Bo von Eksempelflet Eksempelfleth | Ib Eksempelfleth | Jens Eksempelfleth Hansen Eksempelfleth | Nis Eksempelfleth'
ens() { [ "$1" = "$2" ] || fail "$3: »$1«, ventet »$2«"; }
ens "$(navne "$dbp")" "$foer_navne" "navnene før blokken"
q "$dbp" -At -v trin=foer -f "$soegeord" > /dev/null
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn på prods base"
echo "OK 2 verify-enheden og testen er røde på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
deploy "$dbp"
ens "$(navne "$dbp")" "$foer_navne" "navnene efter blokken"
q "$dbp" -At -v trin=efter -f "$soegeord" | grep -q '^OK soegeord: ' || fail "søgeord er gået tabt"
groen "$dbp"
paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "anden kørsel af blokken ændrer kataloget"
out=$(q "$dbp" -At -f "$ddl/foer.sql" 2>&1) && fail "foer.sql er grøn med blokken"
grep -qF NM_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden NM_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn"

# 4) Testen på den opgraderede base.
out=$(ren_test "$dbp") || { echo "$out" | tail -20 >&2; fail "testen fejlede på den opgraderede base"; }
grep -q 'OK test-slaegtsnavn-mandslinje' <<<"$out" || fail "testen nåede ikke sin OK-linje"
echo "OK 4 testen er grøn på den opgraderede base"

# 5) Tilbagerulningen giver basens katalog, og blokken kan lægges på igen.
if out=$(q "$dbp" -1 -c "CREATE OR REPLACE FUNCTION private.navn_i_log_navne(p_person_id bigint) RETURNS TABLE(fulde text[], korte text[], renset boolean) LANGUAGE sql AS 'SELECT NULL::text[],NULL::text[],true'" -f "$fortryd" 2>&1); then
  fail "tilbagerulningen overskrev en nyere funktion"; fi
grep -qF NM_FORTRYD_KROP <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen fejlede uden NM_FORTRYD_KROP"; }
if out=$(q "$dbp" -1 -c "INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-74200, 'person', -74104, 'slægtsnavn');
  INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-74200, 'fact', -74200, 'Prøvefleth');
  INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', -74200, -74200, 'afklaret')" -f "$fortryd" 2>&1); then
  fail "tilbagerulningen gik igennem, selv om en person har et slægtsnavn"; fi
grep -qF NM_FORTRYD_NAVNE <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen fejlede uden NM_FORTRYD_NAVNE"; }
q "$dbp" -1 -f "$fortryd" > /dev/null
ens "$(navne "$dbp")" "$foer_navne" "navnene efter tilbagerulningen"
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn efter tilbagerulningen"
roed "$dbp"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 5 tilbagerulning = basens katalog; blokken igen = som første gang"

# 6) Hele db-verify er grøn på den opgraderede base, og hele db-migrations.sql og db-rls.sql oveni giver samme katalog.
deploy "$dbv"
for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbv" "$fil"; done
paritet "$tmp/frisk.kat" "$dbv" "hele migrationen oven på blokken afviger fra en frisk base"
out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
if grep -q 'VERIFY_FAILED' <<<"$out"; then grep 'VERIFY_FAILED' <<<"$out" >&2; fail "db-verify melder fejl på den opgraderede base"; fi
grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden på den opgraderede base"
echo "OK 6 hele db-verify er grøn på den opgraderede base"

# 7) Importens regler for ældre udgaver, i hver sin kopi af den friske base (overtaget fra test-tillaeg-binding-upgrade.sh).
antal=0
for g in $(sed -nE 's/^\\if :g_([a-z_]+)$/\1/p' tests/sql/test-ny-udgave-klassisk.sql); do
  createdb -T "$dbf" "${name}_g_$g"
  q "${name}_g_$g" -v gruppe="$g" -f tests/sql/test-ny-udgave-klassisk.sql > "$tmp/gruppe.log" 2>&1 || { tail -20 "$tmp/gruppe.log" >&2; fail "testgruppen $g fejlede"; }
  antal=$((antal + 1))
done
[ "$antal" -ge 15 ] || fail "test-ny-udgave-klassisk.sql har kun $antal grupper"
echo "OK 7 $antal klassiske testgrupper"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv og ${name}_g_*"
echo "OK test-slaegtsnavn-mandslinje-upgrade"
