#!/usr/bin/env bash
# #909 (blokken ti-aar-efter-doeden). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-ti-aar-efter-doeden-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget skal derefter svare til en frisk base af HEAD, hele db-verify og
# tests/sql/test-ti-aar-efter-doeden.sql skal være grønne, og blokken må ingen tabeller låse. Med opdigtede data må gæst og medlem kun miste de skjulte
# personer og det, der hører til dem. Tilbagerulningen docs/runbooks/2026-12-28-ti-aar-efter-doeden-ddl-fortryd.sql skal give basens katalog og data igen
# og kunne køres to gange.
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes; trin 0 stopper, hvis HEAD har en blok, basen ikke har. Md5-summerne i
# tools/ti-aar-ddl/foer.sql og i tilbagerulningen skal da ses efter. Trin 5 skal rulle den nye ændring tilbage først, og dens egen upgrade-test
# pensioneres (tests/ikke-i-ci.txt).
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls
#   · <præfiks>_p prods base med blokken · <præfiks>_i prods base til de tidligere tilbagerulninger · <præfiks>_k hele filkæden oven på blokken
#   · <præfiks>_v hele db-verify · <præfiks>_d opdigtede data før, efter og tilbage · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql.
set -euo pipefail
PROD_SQL=e7a8131b0821216903c8f69857661461b3fbbeaa     # SQL'en i prod efter navneformer (31/12, §134)

name=${1:?database-praefiks}
fail() { echo "TI_AAR_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbi="${name}_i"; dbk="${name}_k"; dbv="${name}_v"; dbd="${name}_d"
blok=ti-aar-efter-doeden
ddl=tools/ti-aar-ddl
fortryd=docs/runbooks/2026-12-28-ti-aar-efter-doeden-ddl-fortryd.sql
for fil in schema.sql db-migrations.sql db-rls.sql db-verify.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blokken står præcis én gang og sidst, uden egen transaktion og uden DROP TRIGGER; HEAD har ingen anden blok, som basen mangler;
#    funktionskroppene er ordret som i schema.sql (person_offentlig som i db-rls.sql).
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
rls = (rod / "db-rls.sql").read_text(encoding="utf-8")
skaeve = []
for k, f in blok.items():
    # Indstillinger og rettigheder sammenlignes med en frisk base i trin 3.
    if not (f.krop in rls if f.navn == "public.person_offentlig" else k in skema and skema[k].krop == f.krop):
        skaeve.append(f.signatur)
if skaeve or len(blok) != 17:
    sys.exit(f"{len(blok)} funktioner i blokken (ventet 17); afvigende: {skaeve}")
PY
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHED "$tmp/enhed.sql"; bundet FOER "$ddl/foer.sql"; bundet MAAL "$ddl/maal.sql"; bundet GAEST "$ddl/gaest.sql"
bundet FORTRYD "$fortryd"
if command -v zsh > /dev/null; then
  toerloeb() { zsh "$@" > "$tmp/toerloeb.txt" 2>&1 && grep -q '^OK toerloeb: ' "$tmp/toerloeb.txt" || { cat "$tmp/toerloeb.txt" >&2; fail "tørløbet $* fejlede"; }; }
  toerloeb "$ddl/koer-blok.zsh"
  # Blokkene tillaeg-binding og tillaeg-status kan stadig rulles tilbage med deres eget script (deres upgrade-tests er pensioneret).
  for b in tillaeg-binding tillaeg-status; do toerloeb tools/tillaeg-kerne-ddl/koer-blok.zsh "$b"; done
else
  echo "BEMÆRK: zsh findes ikke; tørløbene er sprunget over (blokkens SHA-summer er kontrolleret)"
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
foer() { q "$1" -At -1 -c 'SET TRANSACTION READ ONLY' -f "$ddl/foer.sql" 2>&1; }
# Opdigtede data: -93001 døde for tre år siden, -93002 er ægtefællen (uden egne årstal), -93003 barnet og -93004 en uden forbindelse. Alle tre er døde for længst.
DATA=$(cat <<'SQL'
BEGIN;
INSERT INTO public.person(id,levende,privat,staged) SELECT -93000-n,false,false,false FROM generate_series(1,4) n;
INSERT INTO public.source(id,slags,titel,udgave,aar) VALUES (-93000,'DAA-udgave','Eksempelårbog','Eksempelårbog 1900',1900);
INSERT INTO public.family(id,type) VALUES (-93011,'ægteskab');
INSERT INTO public.family_member(family_id,person_id,rolle,konfidens) VALUES (-93011,-93001,'partner','sikker'),(-93011,-93002,'partner','sikker'),(-93011,-93003,'barn','sikker');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-93101,'person',-93001,'død'),(-93102,'family',-93011,'vielse'),(-93103,'person',-93003,'død'),(-93104,'person',-93004,'død');
INSERT INTO public.assertion(id,target_type,target_id,date_min,date_max,date_raw) VALUES
  (-93101,'fact',-93101,current_date - interval '3 years',current_date - interval '3 years','for nylig'),(-93102,'fact',-93102,'1880-01-01','1880-12-31','1880'),
  (-93103,'fact',-93103,'1900-01-01','1900-12-31','1900'),(-93104,'fact',-93104,'1901-01-01','1901-12-31','1901');
INSERT INTO public.conclusion(id,target_type,target_id,valgt_assertion_id,status) SELECT i,'fact',i,i,'afklaret' FROM unnest(ARRAY[-93101,-93102,-93103,-93104]) i;
INSERT INTO public.citation(id,assertion_id,source_id,side) SELECT i,i,-93000,'1' FROM unnest(ARRAY[-93101,-93102,-93103,-93104]) i;
INSERT INTO public.note(id,target_type,target_id,indhold) VALUES (-93101,'person',-93001,'Eksempelnote'),(-93104,'person',-93004,'Eksempelnote');
COMMIT;
SQL
)
# Alt, hver kalder kan læse i public, én linje pr. række: <kalder> <tabel> <rækken>.
synlig() {  # <base> <fil>
  local kalder uid
  : > "$2"
  for kalder in anon authenticated; do
    uid=''; [ "$kalder" = anon ] || uid=00000000-0000-0000-0000-000000000001
    { echo "SELECT set_config('request.jwt.claim.sub','$uid',false) \\g /dev/null"; echo "SET ROLE $kalder;"
      q "$1" -At -c "SELECT format('SELECT ''$kalder %s '' || to_jsonb(x)::text FROM public.%I x;', c.relname, c.relname) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace
        AND c.relkind IN ('r','v') AND has_table_privilege('$kalder', c.oid, 'SELECT') ORDER BY c.relname"; } > "$tmp/synlig.sql"
    q "$1" -At -f "$tmp/synlig.sql" >> "$2" 2> "$tmp/synlig.err" || { tail -3 "$tmp/synlig.err" >&2; fail "tabellerne kunne ikke læses som $kalder"; }
  done
  LC_ALL=C sort -o "$2" "$2"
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
if out=$(q "$dbp" -f tests/sql/test-ti-aar-efter-doeden.sql 2>&1); then fail "testen er grøn på prods base uden blokken"; fi
grep -q 'KALDER_MATRIX_FAILED: dagen før tiårsdagen' <<<"$out" || { tail -8 <<<"$out" >&2; fail "testen er rød af en anden grund"; }
foer "$dbp" | grep -q "OK foer: " || fail "før-kontrollen er ikke grøn på prods base"
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
afvises() {  # <kode> <sql før filen, i samme transaktion>
  local out
  if out=$(q "$dbp" -1 -c "$2" -f "$ddl/foer.sql" 2>&1); then fail "før-kontrollen er grøn efter: $2"; fi
  grep -q "$1:" <<<"$out" || { echo "$out" >&2; fail "før-kontrollen fejler ikke med $1 efter: $2"; }
}
for f in $(sed -nE "s/^    \('((public|private)\.[^']+)', '[0-9a-f]{32}'\).*/\1/p" "$ddl/foer.sql"); do
  afvises TA_FOER_AFVIGER "UPDATE pg_proc SET prosrc = prosrc || ' ' WHERE oid = '$f'::regprocedure"
done
afvises TA_FOER_FINDES "CREATE FUNCTION private.person_grundregel(bigint) RETURNS boolean LANGUAGE sql AS 'SELECT true'"
aaben="SET LOCAL session_replication_role = replica; INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'open','{}',1,'px',repeat('a',64))"
afvises TA_FOER_IMPORT "$aaben"
afvises TA_FOER_UVALGT "INSERT INTO public.person(id,levende) VALUES (-93099,false); INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (-93099,'person',-93099,'død');
  INSERT INTO public.assertion(id,target_type,target_id,date_min,date_max) VALUES (-93099,'fact',-93099,current_date - 1000,current_date - 1000)"
paritet "$tmp/base.kat" "$dbp" "prøverne ændrede kataloget"
echo "OK 2 enheden og testen er røde, og før-kontrollen grøn og vågen, på prods base ($PROD_SQL)"

# 3) Ingen låse på tabeller; blokken to gange; katalog som en frisk base; testen og hele db-verify.
out=$(laase "$dbp" "$tmp/deploy.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "blokken låser en tabel"; }
paritet "$tmp/base.kat" "$dbp" "låseprøven ændrede kataloget"
createdb -T "$dbp" "$dbd"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
if out=$(foer "$dbp"); then fail "før-kontrollen er grøn, selv om blokken er lagt på"; fi
grep -q 'TA_FOER_FINDES' <<<"$out" || { echo "$out" >&2; fail "før-kontrollen er rød af en anden grund"; }
deploy "$dbp"; paritet "$tmp/blok.kat" "$dbp" "anden kørsel ændrer noget"
out=$(q "$dbp" -f tests/sql/test-ti-aar-efter-doeden.sql 2>&1) || { tail -8 <<<"$out" >&2; fail "testen er ikke grøn på den opgraderede base"; }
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
echo "OK 3 blokken to gange uden låse på tabeller, katalog som en frisk base, test-ti-aar-efter-doeden, hele db-verify og $antal klassiske testgrupper"

# 4) Med data: gæst og medlem mister kun den nyligt døde og det, der hører til; ændringsloggen røres ikke; tilbagerulningen giver alt igen.
q "$dbd" <<<"$DATA" > /dev/null
[ "$(q "$dbd" -At -c 'SELECT visning_floruit FROM public.person WHERE id = -93002')" = 1880 ] || fail "ægtefællen har ikke vielsens årstal før blokken"
synlig "$dbd" "$tmp/foer.ses"
out=$(foer "$dbd") || { echo "$out" >&2; fail "før-kontrollen er ikke grøn med data"; }
for linje in 'personer_foer 4' 'skjules_doed_inden_for_ti_aar 1' 'skjules_doedsaar_ukendt 0' 'skjules_raekker 1' 'familier_hvis_vielse_skjules 1'; do
  grep -qx "ANTAL $linje" <<<"$out" || { echo "$out" >&2; fail "før-kontrollen mangler »$linje«"; }
done
log() { q "$dbd" -At -c 'SELECT (SELECT count(*) FROM public.change_set), (SELECT count(*) FROM public.change_event)'; }
log_foer=$(log)
deploy "$dbd"; synlig "$dbd" "$tmp/efter.ses"
[ "$(log)" = "$log_foer" ] || fail "blokken skrev i ændringsloggen"
LC_ALL=C comm -23 "$tmp/foer.ses" "$tmp/efter.ses" | sed -E 's/^([a-z]+ [a-z_]+) .*"id": (-?[0-9]+).*/\1 \2/; s/^([a-z]+ family_member) .*"person_id": (-?[0-9]+).*/\1 \2/' | LC_ALL=C sort > "$tmp/vaek.txt"
for k in anon authenticated; do
  printf "$k %s\n" 'assertion -93101' 'assertion -93102' 'citation -93101' 'citation -93102' 'conclusion -93101' 'conclusion -93102' 'fact -93101' 'fact -93102' \
    'family_member -93001' 'note -93101' 'person -93001' 'person -93002'
done | LC_ALL=C sort > "$tmp/ventet.txt"
diff "$tmp/ventet.txt" "$tmp/vaek.txt" >&2 || fail "gæst eller medlem mistede noget andet end ventet"
# Familiens egen række (kun nummer og slags) kan altid læses. Ægtefællens række er stadig synlig, men uden årstallet fra den vielse, der nu er skjult.
nye=$(LC_ALL=C comm -13 "$tmp/foer.ses" "$tmp/efter.ses")
[ "$(wc -l <<<"$nye" | tr -d ' ')" = 2 ] && [ "$(grep -c '"id": -93002,.*"visning_floruit": null' <<<"$nye")" = 2 ] || { echo "$nye" >&2; fail "der er kommet andre rækker til end ægtefællens"; }
q "$dbd" -1 -c 'SET TRANSACTION READ ONLY' -At -f "$ddl/gaest.sql" > "$tmp/gaest.txt" 2>&1 && grep -qx 'ANTAL gaest_personer 3' "$tmp/gaest.txt" && grep -qx 'ANTAL skjulte_af_ti_aars_reglen 1' "$tmp/gaest.txt" \
  || { cat "$tmp/gaest.txt" >&2; fail "efterkontrollen af gæstens syn er ikke som ventet"; }
if out=$(q "$dbd" -f "$fortryd" 2>&1); then fail "tilbagerulningen kører uden for en transaktion"; fi
grep -q 'TA_FORTRYD_TRANSAKTION' <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen er rød af en anden grund"; }
if out=$(q "$dbd" -1 -c "$aaben" -f "$fortryd" 2>&1); then fail "tilbagerulningen kører under en import"; fi
grep -q 'TA_FORTRYD_IMPORT' <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen nægter af en anden grund"; }
out=$(laase "$dbd" "$fortryd") && [ -z "$out" ] || { echo "$out" >&2; fail "tilbagerulningen låser en tabel"; }
for gang in 1 2; do
  q "$dbd" -1 -f "$fortryd" > /dev/null; paritet "$tmp/base.kat" "$dbd" "tilbagerulning $gang giver ikke basens katalog"
  synlig "$dbd" "$tmp/tilbage.ses"; diff "$tmp/foer.ses" "$tmp/tilbage.ses" >&2 || fail "tilbagerulning $gang giver ikke det samme syn"
done
roed "$dbd"; foer "$dbd" | grep -q "OK foer: " || fail "før-kontrollen er ikke grøn efter tilbagerulningen"
deploy "$dbd"; groen "$dbd"; paritet "$tmp/blok.kat" "$dbd" "blokken efter tilbagerulningen"
echo "OK 4 gæst og medlem mister kun de ventede rækker, og tilbagerulningen (to gange) giver basens katalog og syn igen"

rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
# 5) navneformer, nyeste-visninger og tillaeg-binding rulles tilbage; derefter nægter klassisk-imports tilbagerulning stadig, når den skal (begges upgrade-tests er pensioneret).
rul navneformer tools/navneformer-ddl/fortryd.sql tools/navneformer-ddl/foer.sql '^OK foer: '
rul nyeste-visninger docs/runbooks/2026-12-28-nyeste-visninger-ddl-fortryd.sql docs/runbooks/2026-12-28-nyeste-visninger-foer.sql '^OK foer: '
rul tillaeg-binding docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql tools/tillaeg-kerne-ddl/foer-tillaeg-binding.sql '^OK foer: '
kf=docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql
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
echo "OK 5 navneformer, nyeste-visninger og tillaeg-binding kan rulles tilbage, og klassisk-imports tilbagerulning nægter stadig på prods base"

# 6) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
rul klassisk-import "$kf" tools/klassisk-import-ddl/foer.sql '^OK foer: '
rul tillaeg-status docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql tools/tillaeg-kerne-ddl/foer.sql '^OK foer: '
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

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbi, $dbk, $dbv, $dbd og ${name}_g_*"
echo "OK test-ti-aar-efter-doeden-upgrade"
