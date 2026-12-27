#!/usr/bin/env bash
# #883 opgave 5a (blokken tillaeg-status). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og
# gruppen status i test-tillaeg-kerne.sql skal være grønne.
# Tilbagerulningen docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql skal give basens katalog igen.
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har. Trin 5 skal da
# rulle den nye ændring tilbage først, og dens egen upgrade-test pensioneres (tests/ikke-i-ci.txt).
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls
#   · <præfiks>_p prods base med blokken · <præfiks>_v hele db-verify · <præfiks>_i prods base, hvor de tidligere blokke er rullet tilbage.
set -euo pipefail
# MIDLERTIDIG: spidsen af fix/883-vielse-tekst (PR #958), som lægges i prod før denne blok. SKIFT DEN TIL MERGE-COMMIT'ET, når #958 er flettet:
# spidsen kan forsvinde, når grenen slettes, og det er merge-commit'et, hvis SQL er i prod.
PROD_SQL=561976a6303bf68a8f8e9d862e797ac831ae10db     # SQL'en i prod efter vielse-tekst (den næste efter 26/12 §125)

name=${1:?database-praefiks}
fail() { echo "TILLAEG_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"; dbi="${name}_i"; blok=tillaeg-status
fortryd=docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql
for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokken står sidst, uden egen transaktion; HEAD har ingen anden blok, som basen mangler; funktionerne er ordret som i schema.sql.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] \
  || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then fail "blokken må ikke have egen BEGIN/COMMIT"; fi
if grep -v '^--' "$tmp/deploy.sql" | grep -Eiq 'drop[[:space:]]+trigger'; then fail "blokken må ikke fjerne triggere: det låser tabellen helt i prod"; fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp "$tmp/blokke.head" "$tmp/blokke.base" >&2 || fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
for f in 'private.tillaeg_tilstand' 'public.red_tillaeg_status'; do
  krop() { awk -v f="CREATE OR REPLACE FUNCTION $f(" 'index($0,f)==1 {p=1} p {print} p && /^(END )?\$[a-z_]*\$;/ {exit}' "$1"; }
  krop schema.sql > "$tmp/a"; krop "$tmp/deploy.sql" > "$tmp/b"
  [ -s "$tmp/a" ] && cmp "$tmp/a" "$tmp/b" >&2 || fail "$f er ikke ens i schema.sql og blokken"
done
ddl=tools/tillaeg-kerne-ddl
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet MAAL "$ddl/maal.sql"; bundet FORTRYD "$fortryd"
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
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
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" || fail "$3"; }
foer() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$ddl/foer.sql" 2>&1; }
ren_test() { q "$1" -v gruppe=status -f tests/sql/test-tillaeg-kerne.sql 2>&1; }

# 1) Frisk base af HEAD og prods base, samtidig (uafhængige).
byg_f() { bootstrap "$dbf"; for fil in schema.sql db-rls.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done; }
byg_m() { bootstrap "$dbm"; for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbm" "$fil"; done; }
byg_p() { bootstrap "$dbp"; for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done; }
byg_f & pid_f=$!; byg_m & pid_m=$!; byg_p
wait "$pid_f" || fail "den friske base kunne ikke bygges"; wait "$pid_m" || fail "den friske base kunne ikke bygges i den anden rækkefølge"
groen "$dbf"; katalog "$dbf" "$tmp/frisk.kat"
groen "$dbm"; paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
ren_test "$dbf" | grep -qx 'OK tillaeg-kerne: status (7)' || fail "testen er ikke grøn på den friske base"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base er rød: enheden, og testen med netop den fejl, blokken retter.
roed "$dbp"
if out=$(ren_test "$dbp"); then fail "testen er grøn på prods base uden blokken"; fi
grep -q 'function private.tillaeg_tilstand(jsonb, unknown) does not exist' <<<"$out" || { echo "$out" >&2; fail "testen er rød af en anden grund"; }
foer "$dbp" | grep -q "OK foer: " || fail "før-kontrollen er ikke grøn på prods base"
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
if out=$(q "$dbp" -1 -c 'ALTER FUNCTION private.er_kun_dato(text) RENAME TO vaek' -f "$ddl/foer.sql" 2>&1); then fail "før-kontrollen er grøn uden forgængeren"; fi
grep -q 'TILLAEG_STATUS_FOER_FORGAENGER' <<<"$out" || { echo "$out" >&2; fail "før-kontrollen uden forgængeren er rød af en anden grund"; }
paritet "$tmp/base.kat" "$dbp" "prøven uden forgængeren ændrede kataloget"
echo "OK 2 enheden og testen er røde, og før-kontrollen grøn, på prods base ($PROD_SQL)"

# 3) Blokken to gange, uden at låse en tabel; testen, og hele migrationen og hele db-verify på en kopi.
laaser_intet() {  # <fil>: ingen lås på eksisterende tabeller ud over almindelig læsning og skrivning
  local out
  out=$(q "$dbp" -At -c BEGIN -f "$1" -c "SELECT DISTINCT 'laas ' || c.oid::regclass || ' ' || l.mode FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
     WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm') AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
       AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace)" -c ROLLBACK 2>&1) && [ -z "$out" ] || { echo "$out" >&2; fail "$1 fejler eller låser en tabel"; }
}
laaser_intet "$tmp/deploy.sql"
deploy "$dbp"; laaser_intet "$fortryd"; groen "$dbp"; paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
if out=$(foer "$dbp"); then fail "før-kontrollen er grøn, selv om blokken er lagt på"; fi
grep -q 'TILLAEG_STATUS_FOER_FINDES' <<<"$out" || { echo "$out" >&2; fail "før-kontrollen er rød af en anden grund"; }
deploy "$dbp"; paritet "$tmp/blok.kat" "$dbp" "anden kørsel ændrer kataloget"
ren_test "$dbp" | grep -qx 'OK tillaeg-kerne: status (7)' || fail "testen er ikke grøn på den opgraderede base"
createdb -T "$dbp" "$dbv"
for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbv" "$fil"; done
paritet "$tmp/frisk.kat" "$dbv" "hele migrationen oven på blokken afviger fra en frisk base"
out=$(q "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
! grep 'VERIFY_FAILED' <<<"$out" >&2 && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden"
echo "OK 3 blokken to gange uden at låse en tabel, katalogparitet, testen, hele migrationen og hele db-verify"

# 4) Tilbagerulningen giver basens katalog, og blokken kan lægges på igen.
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"; roed "$dbp"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 4 tilbagerulning = basens katalog; blokken igen = som første gang"
# 5) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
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
echo "OK 5 tilbagerulningerne af vielse-tekst, slaegtsmedlem-uden-linje, bogtekst-sletning, ugift-union, slet-spaerring, vielse-synlighed, import-dato-omkring, redaktion-etape3, fakta-laeseregel og import-maaling virker på prods base"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv og $dbi"
echo "OK test-tillaeg-upgrade"
