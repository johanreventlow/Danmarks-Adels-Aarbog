#!/usr/bin/env bash
# Nye børn og ægtefæller i et tillæg (#883, blokken tillaeg-nye-personer). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-nye-personer-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL i tools/tillaeg-kerne-ddl/udgangspunkt.sh); kataloget og regelrækkerne skal derefter svare til en frisk base af
# HEAD, og blokken må ikke låse en tabel. Hele db-verify, slægtsnavnenes prøve og importens regler for ældre årbøger skal være grønne. Før-kontrollen siger ja på
# prods base og nej, når noget er anderledes. Tilbagerulningen giver præcis det katalog og de rækker, der var før, og nægter, når et tillæg har haft en ny person,
# uanset om det er udgivet, fortrudt eller slettet helt. Bagefter kan de tidligere blokke stadig rulles tilbage, slaegtsnavn-mandslinje først.
#
# Kommer en anden databaseændring i prod før denne, skal udgangspunktet skiftes i udgangspunkt.sh og intet andet sted; trin 0 stopper, hvis HEAD har en blok, basen
# ikke har. Den nye ændrings egen upgrade-test pensioneres (tests/ikke-i-ci.txt).
#
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD (forbliver ren; CI kører flere prøver på den) · <præfiks>_m frisk HEAD i
#   rækkefølgen schema → migrations → rls · <præfiks>_p prods base (_r: en prøve, der er rød på den) · <præfiks>_n prods base med blokken · <præfiks>_v hele db-verify · <præfiks>_k hele filkæden oven på
#   · <præfiks>_d og _d<bogstav> tilbagerulningen · <præfiks>_tr og _tf tillæg skrevet uden blokken · <præfiks>_i og _s de tidligere blokkes tilbagerulning
#   · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_NYE_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
# shellcheck source=../../tools/tillaeg-kerne-ddl/udgangspunkt.sh
. tools/tillaeg-kerne-ddl/udgangspunkt.sh
# faerdig sættes på sidste linje: bash 3.2 (macOS) giver ellers exit 0, når en ubundet variabel stopper prøven.
faerdig=''; tmp=$(mktemp -d); trap 'rc=$?; rm -rf "$tmp"; if [ -z "$faerdig" ] && [ "$rc" = 0 ]; then rc=1; fi; exit "$rc"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbn="${name}_n"; dbd="${name}_d"; dbi="${name}_i"
blok=tillaeg-nye-personer
ddl=tools/tillaeg-kerne-ddl
rulning=docs/runbooks/2026-12-28-$blok-ddl-fortryd.sql
for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blokken og verify-enheden står præcis én gang og sidst, uden egen transaktion; HEAD har ingen anden blok, som basen mangler. synk.py --tjek
#    er sammenligningen med schema.sql, prods SQL og summerne i koer-blok.zsh.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then fail "blokken må ikke have egen BEGIN/COMMIT"; fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp "$tmp/blokke.head" "$tmp/blokke.base" >&2 || fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift udgangspunktet i $ddl/udgangspunkt.sh"
python3 "$ddl/synk.py" --tjek || fail "før-kontrollen, tilbagerulningen og kørescriptet passer ikke til blokken; kør python3 $ddl/synk.py"
bash "$ddl/proev-synk.sh" || fail "synk.py ser ikke alt, den skal"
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
# Hver kode, scriptet og filerne kan stoppe med, skal stå i runbooken med det, man så gør.
grep -ohE "(stop|STOP|FEJL|BEMÆRK) TILLAEG_[A-Z_]+|RAISE EXCEPTION 'T[KN]_[A-Z_]+" "$ddl/koer-blok.zsh" "$ddl"/foer-tillaeg-{kerne,nye-personer}.sql "$ddl"/efter-*.sql "$ddl/gaest-tillaeg-kerne.sql" "$ddl"/kopi-*.sql \
  docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql "$rulning" | grep -oE '(T[KN]|TILLAEG)_[A-Z_]+$' | grep -vx TK_RULLES_TILBAGE | sort -u > "$tmp/koder"   # den ene er kopi-fortryd.sql's egen og når aldrig ud
[ "$(wc -l < "$tmp/koder")" -ge 60 ] && [ "$(grep -c '^TN_' "$tmp/koder")" -ge 11 ] || fail "koderne kunne ikke findes i scriptet"
while read -r kode; do
  grep -qE "\`(BEMÆRK )?${kode}[\`: ]" docs/runbooks/2026-12-26-tillaegskerne-ddl.md || fail "koden $kode står ikke i runbooken"
done < "$tmp/koder"
if command -v zsh > /dev/null; then
  for b in tillaeg-nye-personer tillaeg-kerne tillaeg-binding tillaeg-status; do
    env -u TILLAEG_TID_FAKTOR zsh "$ddl/koer-blok.zsh" "$b" > "$tmp/toerloeb.txt" 2>&1 && grep -q '^OK toerloeb: ' "$tmp/toerloeb.txt" || { cat "$tmp/toerloeb.txt" >&2; fail "tørløbet for $b fejlede"; }
  done
else
  echo "BEMÆRK: zsh findes ikke; tørløbet af koer-blok.zsh er sprunget over (SHA-summerne er kontrolleret)"
fi
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til alle fire blokkes filer"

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
# Enheden kører også i CI på andre udgaver og siger derfor ikke fejl, når hele blokken mangler; så siger den heller ikke antallet. Det kræver koer-blok.zsh også.
antal=$(sed -n 's/^ANTAL_NYE=//p' "$ddl/koer-blok.zsh"); [ "$antal" -gt 40 ] || fail "ANTAL_NYE mangler i koer-blok.zsh"
groen() { local out; out=$(enhed "$1") && grep -qF "OK: $blok — $antal funktioner" <<<"$out" || { echo "$out" >&2; fail "verify-enheden er ikke grøn på $1"; }; }
roed() { local out; if out=$(enhed "$1") && grep -qF "OK: $blok — $antal funktioner" <<<"$out"; then fail "verify-enheden er grøn på $1 uden blokken"; fi; }
deploy() { q "$1" -1 -f "$tmp/deploy.sql" > "$tmp/deploy.log" 2>&1 || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }; }
foer() { psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$1" -c 'SET TRANSACTION READ ONLY' -f "$ddl/foer-$blok.sql" 2>&1; }
# Kataloget tegn for tegn (også ejere, alle modtagere af rettigheder og kommentarer) og en sum pr. tabel over alle rækker.
praecis() {
  q "$1" -At -f "$ddl/katalog.sql" > "$2"
  q "$1" -At >> "$2" <<'SQL'
SET timezone='UTC';
SELECT format('SELECT %L||count(*)||'' ''||coalesce(md5(string_agg(md5(t::text),'''' ORDER BY md5(t::text))),'''') FROM %s t','data|'||oid::regclass||'|',oid::regclass)
  FROM pg_class WHERE relkind='r' AND relnamespace IN ('public'::regnamespace,'private'::regnamespace) ORDER BY oid::regclass::text COLLATE "C" \gexec
SQL
  [ "$(grep -c '^data|' "$2")" -gt 80 ] && [ "$(grep -c '^fn|' "$2")" -gt 500 ] || fail "udtrækket fra $1 er ikke helt"
}
ens() { praecis "$2" "$tmp/nu.praecis"; cmp -s "$1" "$tmp/nu.praecis" || { diff "$1" "$tmp/nu.praecis" | cut -c1-220 | head -20 >&2 || true; fail "$3"; }; }
# De låse på eksisterende tabeller ud over almindelig læsning og skrivning, som en fil tager; filen rulles tilbage. COLLATE "C": GitHubs base
# sorterer mellemrum og _ anderledes end en lokal.
laase() {
  q "$1" -At -c "SET client_min_messages=warning" -c BEGIN -c "CREATE TEMP TABLE eksisterende AS SELECT oid FROM pg_class" -f "$2" -c "SELECT DISTINCT (c.oid::regclass || ' ' || l.mode) COLLATE \"C\" FROM pg_locks l JOIN pg_class c ON c.oid = l.relation JOIN eksisterende e ON e.oid=c.oid
     WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm') AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
       AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) ORDER BY 1" -c ROLLBACK 2>&1
}

# 1) Frisk base af HEAD i begge rækkefølger og prods base, samtidig (uafhængige).
# Kataloget efter kun schema.sql og db-rls.sql er facit. Det tages, før db-migrations.sql kører: blokken ligger også dér og ville ellers overskrive det, den
# skal sammenlignes med.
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

# 2) Prods base: enheden er rød, og før-kontrollen er grøn. HEADs rettighedsfil skal også kunne køres, før blokken er der, uden at ændre noget.
roed "$dbp"; katalog "$dbp" "$tmp/base.kat"; praecis "$dbp" "$tmp/base.praecis"
createdb -T "$dbp" "${name}_r"     # gruppen skifter fortællekontrakten og dermed nogle rettigheder, så den får sin egen kopi
if out=$(q "${name}_r" -v gruppe=nye_godkendelse -f tests/sql/test-tillaeg-kerne.sql 2>&1); then fail "gruppen nye_godkendelse er grøn på prods base uden blokken"; fi
createdb -T "$dbp" "${name}_k"; laes_ind "${name}_k" db-rls.sql; paritet "$tmp/base.kat" "${name}_k" "HEADs db-rls.sql ændrer noget i prods base uden blokken"
python3 "$ddl/synk.py" --tjek-base "$dbp" || fail "tilstanden i før-kontrollen er ikke den, prods base har"
out=$(foer "$dbp") && grep -q '^OK foer: ' <<<"$out" || { tail -5 <<<"$out" >&2; fail "før-kontrollen er ikke grøn på prods base"; }
ens "$tmp/base.praecis" "$dbp" "før-kontrollen ændrede noget"
echo "OK 2 enheden er rød og før-kontrollen grøn på prods base ($PROD_SQL)"

# 3) Blokken låser ingen tabel, giver præcis en frisk base af HEAD, og to gange er som én.
createdb -T "$dbp" "$dbn"
out=$(laase "$dbn" "$tmp/deploy.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "blokken låser en tabel"; }
paritet "$tmp/base.kat" "$dbn" "låseprøven ændrede kataloget"
deploy "$dbn"; groen "$dbn"; paritet "$tmp/frisk.kat" "$dbn" "kataloget efter blokken afviger fra en frisk base af HEAD"
praecis "$dbn" "$tmp/blok.praecis"; deploy "$dbn"; ens "$tmp/blok.praecis" "$dbn" "anden kørsel af blokken ændrer noget"
groen "$dbn"; createdb -T "$dbn" "$dbd"; createdb -T "$dbn" "${name}_v"
deploy "${name}_k"
for fil in db-migrations.sql db-rls.sql; do laes_ind "${name}_k" "$fil"; done
paritet "$tmp/frisk.kat" "${name}_k" "hele migrationen oven på blokken afviger fra en frisk base"
out=$(q "${name}_v" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
! grep 'VERIFY_FAILED' <<<"$out" >&2 && grep -qF "OK: $blok — $antal funktioner" <<<"$out" && grep -qF 'OK: slaegtsnavn-mandslinje — ' <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" \
  || fail "db-verify nåede ikke til enden på den opgraderede base"
# Enheden siger nej, når redaktionen ikke kan kalde afslutningen eller »Slet helt«, og når en funktion har fået en anden ejer.
for a in 'REVOKE EXECUTE ON FUNCTION public.red_tillaeg_afslut(uuid) FROM authenticated' 'REVOKE EXECUTE ON FUNCTION public.red_slet_person_helt(bigint,text) FROM authenticated' \
  'ALTER FUNCTION private.tillaeg_ny(uuid,text) OWNER TO service_role'; do
  if out=$(q "$dbn" -1 -c "$a" -f "$tmp/enhed.sql" 2>&1); then fail "verify-enheden er grøn efter: $a"; fi
  grep -qE "VERIFY_FAILED: $blok — .* (mangler adgangen for authenticated|har en anden ejer)" <<<"$out" || { tail -3 <<<"$out" >&2; fail "verify-enheden stopper af noget andet end: $a"; }
done
slaegtsnavne() { local out; out=$(q "$1" -f tests/sql/test-slaegtsnavn-mandslinje.sql 2>&1) && grep -q 'OK test-slaegtsnavn-mandslinje' <<<"$out" || { tail -20 <<<"$out" >&2; fail "slægtsnavnenes prøve er rød på $1"; }; }
slaegtsnavne "$dbn"
ens "$tmp/blok.praecis" "$dbn" "prøverne på den opgraderede base ændrede noget"
antal_g=0
for g in $(sed -nE 's/^\\if :g_([a-z_]+)$/\1/p' tests/sql/test-ny-udgave-klassisk.sql); do
  createdb -T "$dbn" "${name}_g_$g"
  q "${name}_g_$g" -v gruppe="$g" -f tests/sql/test-ny-udgave-klassisk.sql > "$tmp/gruppe.log" 2>&1 || { tail -20 "$tmp/gruppe.log" >&2; fail "testgruppen $g fejlede på den opgraderede base"; }
  antal_g=$((antal_g + 1))
done
[ "$antal_g" -ge 15 ] || fail "test-ny-udgave-klassisk.sql har kun $antal_g grupper"
echo "OK 3 blokken to gange uden låse og med katalog og regler som en frisk base; hele db-verify, slægtsnavnenes prøve og $antal_g klassiske testgrupper er grønne"

# 4) Tilbagerulningen nægter ved hvert spor af en ny person i et tillæg; ellers er alt præcis som prods base.
rul_base=$dbd
rul_nye() { q "$1" -1 -f "$rulning" > "$tmp/rul.log" 2>&1 || { tail -5 "$tmp/rul.log" >&2; fail "tilbagerulningen fejlede på $1"; }; }
fortryd_nej() {  # <kode> <sql før tilbagerulningen, i samme transaktion>; på $rul_base
  local out
  if out=$(q "$rul_base" -1 -c "SET LOCAL session_replication_role=replica" -c "$2" -f "$rulning" 2>&1); then fail "tilbagerulningen nægtede ikke ($1)"; fi
  grep -qF "ERROR:  $1" <<<"$out" || { tail -5 <<<"$out" >&2; fail "tilbagerulningen fejlede uden $1"; }
  fortryd_ud=$out
}
raekke() {  # <tabel> <jsonb med de felter, der tæller>: en opdigtet række uden de øvrige regler
  echo "DO \$x\$ DECLARE r record; BEGIN FOR r IN SELECT conname FROM pg_constraint WHERE conrelid='$1'::regclass AND contype='c' LOOP EXECUTE format('ALTER TABLE $1 DROP CONSTRAINT %I', r.conname); END LOOP; END \$x\$;
  INSERT INTO $1 SELECT (jsonb_populate_record(NULL::$1, (SELECT jsonb_object_agg(a.attname, CASE WHEN NOT a.attnotnull THEN 'null' WHEN format_type(a.atttypid, NULL) LIKE '%[]' THEN '[]' ELSE CASE format_type(a.atttypid, NULL) WHEN 'uuid' THEN to_jsonb(gen_random_uuid()) WHEN 'text' THEN to_jsonb(repeat('0', 64))
    WHEN 'jsonb' THEN '{}' WHEN 'boolean' THEN 'false' WHEN 'timestamp with time zone' THEN to_jsonb(now()) ELSE '1' END END) FROM pg_attribute a WHERE a.attrelid = '$1'::regclass AND a.attnum > 0 AND NOT a.attisdropped) || '$2'::jsonb)).*"
}
# Kernens egen tilbagerulning nægter, så længe blokken ligger på.
if out=$(q "$dbd" -1 -f docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql 2>&1); then fail "kernen kunne rulles tilbage under blokken"; fi
grep -qF 'ERROR:  TK_FORTRYD_DRIFT: ' <<<"$out" || { tail -5 <<<"$out" >&2; fail "kernens tilbagerulning fejlede uden TK_FORTRYD_DRIFT"; }
alene() { fortryd_nej "TN_FORTRYD_BRUGT: $1 1" "$2"; grep -qE "TN_FORTRYD_BRUGT: $1 1\$" <<<"$fortryd_ud" || { echo "$fortryd_ud" >&2; fail "prøvens række er mere end ét spor ($1)"; }; n=$((n + 1)); }
n=0
while IFS='|' read -r spor tabel felter; do alene "$spor" "$(raekke "$tabel" "$felter")"; done <<'RAEKKER'
kort|private.creation_import_disposition|{"art":"identitet","vaerdi":{"foraeldre":[]}}
kort|private.creation_import_disposition|{"art":"identitet","vaerdi":{"familie":null}}
godkendelse|private.reimport_authorization|{"expected_counts":{"tillaeg":1},"authorized_elements":{"tillaeg:ny_person:p1":{}}}
godkendelse|private.reimport_authorization|{"expected_counts":{"tillaeg":1},"authorized_elements":{"tillaeg:ny_familie:p1":{}}}
godkendelse|private.reimport_authorization|{"expected_counts":{"tillaeg":1},"authorized_elements":{"tillaeg:nyt_barn:p1":{}}}
godkendelse|private.reimport_authorization|{"expected_counts":{"tillaeg":1},"authorized_elements":{"tillaeg:godkendelse:p":{"nye":[{"noegle":"p1"}]}}}
trin|private.reimport_event|{"operation":"tillaeg","payload":{"trin":"ny_person"}}
trin|private.reimport_event|{"operation":"tillaeg","payload":{"trin":"ny_familie"}}
trin|private.reimport_event|{"operation":"tillaeg","payload":{"trin":"nyt_barn"}}
kobling|private.source_persona_identity|{"evidence":{"rule":"tillaeg-ny-person-v1"}}
kobling|private.source_persona_identity_event|{"evidence":{"rule":"tillaeg-ny-person-v1"}}
RAEKKER
skrevet() { raekke private.reimport_batch "{\"id\":\"00000000-0000-0000-0000-0000000000$1\",\"status\":\"finalized\",\"expected_counts\":$2}"; echo ';'
  raekke private.creation_import_write "{\"id\":-${1#d},\"batch_id\":\"00000000-0000-0000-0000-0000000000$1\",\"op\":\"$3\",\"tabel\":\"$4\"}"; }
for tabel in person family family_member person_slaegt_membership person_lineage_membership; do alene skrevet "$(skrevet d1 '{"tillaeg":1}' INSERT $tabel)"; done
[ "$n" = 16 ] || fail "kun $n spor af en ny person er prøvet"
# En import, der ikke er lukket, uanset hvor langt den er nået. En, der kun er oprettet, har intet skrevet.
imp='"id":"00000000-0000-0000-0000-0000000000e1"'; led='"import_id":"00000000-0000-0000-0000-0000000000e1","batch_id":"00000000-0000-0000-0000-0000000000e2"'
import_med() { raekke private.creation_import "{$imp,\"status\":\"$1\",\"koersel\":1,\"import_key\":\"px\"}"; [ -z "${2:-}" ] || { echo ';'; raekke private.creation_import_batch "{$led}"; echo ';'
  raekke private.reimport_batch "{\"id\":\"00000000-0000-0000-0000-0000000000e2\",\"status\":\"$2\"}"; }; }
aabne=("$(import_med 'delvist skrevet')" "$(import_med skrevet)" "$(import_med 'skjult igen')" "$(import_med forberedt finalized)" "$(import_med publiceret open)")
for a in "${aabne[@]}"; do fortryd_nej 'TN_FORTRYD_IMPORT: 00000000-0000-0000-0000-0000000000e1' "$a"; done
# En almindelig bog, et tillæg kun på kendte, en frist lukket af redaktøren og en import, der kun er oprettet, er ikke spor.
q "$dbd" -1 -c 'SET LOCAL session_replication_role=replica' -c "$(raekke private.creation_import_disposition '{"art":"identitet","vaerdi":{"grundlag":"ny_person"}}')" \
  -c "$(raekke private.reimport_authorization '{"expected_counts":{"tillaeg":1},"authorized_elements":{"tillaeg:godkendelse:p":{"nye":[]},"tillaeg:person:p1":{}}}')" \
  -c "$(raekke private.reimport_event '{"operation":"tillaeg","payload":{"trin":"vielse"}}')" -c "$(raekke private.source_persona_identity '{"evidence":{"rule":"tillaeg-kendt-person-v1"}}')" \
  -c "$(skrevet d2 '{"person_creates":1}' INSERT person)" -c "$(skrevet d3 '{"tillaeg":1}' UPDATE person)" -c "$(skrevet d4 '{"tillaeg":1}' INSERT fact)" \
  -c "$(raekke private.creation_import '{"import_key":"p1","status":"publiceret","vindue_lukket_at":"2020-01-01","vindue_lukket_grund":"redaktoer_valg"}')" -c "$(raekke private.creation_import '{"import_key":"p2","status":"forberedt"}')" \
  -f "$rulning" -c 'DO $$ BEGIN RAISE EXCEPTION $x$PROEVEN RULLES TILBAGE$x$; END $$' > "$tmp/rul.log" 2>&1 || true
grep -qF 'PROEVEN RULLES TILBAGE' "$tmp/rul.log" || { tail -5 "$tmp/rul.log" >&2; fail "tilbagerulningen nægter ved noget, kernen selv kan klare"; }
# En senere ændring af en af de 51 funktioner ville forsvinde. Kernens linje om det samme ser kun kroppen; her tæller også resten.
f_ny='private.tillaeg_ny(uuid,text)'; f_gl='private.tillaeg_daekning(uuid)'
aendret() { q "$dbd" -At -c "SELECT regexp_replace(pg_get_functiondef('$1'::regprocedure), '(SELECT|select)', '\\1 ')"; }
drift=("DROP FUNCTION $f_ny" "$(aendret "$f_ny")" "$(aendret "$f_gl")" "GRANT EXECUTE ON FUNCTION $f_ny TO service_role" "REVOKE EXECUTE ON FUNCTION public.red_slet_person_helt(bigint,text) FROM authenticated"
  "ALTER FUNCTION $f_gl SECURITY INVOKER" "ALTER FUNCTION $f_gl VOLATILE" "ALTER FUNCTION $f_ny SET timezone='UTC'" "ALTER FUNCTION $f_ny OWNER TO service_role" "CREATE FUNCTION private.tillaeg_ny(integer) RETURNS integer LANGUAGE sql AS 'SELECT 1'")
navne=('kun en del af blokken findes' "$f_ny" "$f_gl" "$f_ny" 'public.red_slet_person_helt(bigint,text)' "$f_gl" "$f_gl" "$f_ny" "$f_ny" "$f_ny")
for i in "${!drift[@]}"; do fortryd_nej "TN_FORTRYD_DRIFT: ${navne[$i]}" "${drift[$i]}"; done
# I prod må Supabases egen rolle service_role kalde _version_delete_row. Den ene rolle på den ene funktion er i orden; en anden rolle er stadig en afvigelse.
f_vd='public._version_delete_row(text,jsonb)'
q "$dbd" -1 -c "GRANT EXECUTE ON FUNCTION $f_vd TO service_role" -f "$rulning" -c 'DO $$ BEGIN RAISE EXCEPTION $x$PROEVEN RULLES TILBAGE$x$; END $$' > "$tmp/rul.log" 2>&1 || true
grep -qF 'PROEVEN RULLES TILBAGE' "$tmp/rul.log" || { tail -5 "$tmp/rul.log" >&2; fail "tilbagerulningen nægter, fordi service_role må kalde $f_vd som i prod"; }
for rolle in anon authenticated PUBLIC; do fortryd_nej "TN_FORTRYD_DRIFT: $f_vd" "GRANT EXECUTE ON FUNCTION $f_vd TO $rolle"; done
enhed_med() { q "$dbd" -1 -c "GRANT EXECUTE ON FUNCTION $f_vd TO $1" -f "$tmp/enhed.sql" -c 'DO $$ BEGIN RAISE EXCEPTION $x$PROEVEN RULLES TILBAGE$x$; END $$' > "$tmp/rul.log" 2>&1 || true; }
enhed_med service_role
grep -qF "OK: $blok — $antal funktioner" "$tmp/rul.log" && grep -qF 'PROEVEN RULLES TILBAGE' "$tmp/rul.log" || { tail -5 "$tmp/rul.log" >&2; fail "verify-enheden er rød, fordi service_role må kalde $f_vd som i prod"; }
for rolle in anon authenticated PUBLIC; do enhed_med $rolle; grep -qF "$f_vd kan kaldes af andre end ejeren" "$tmp/rul.log" || { tail -5 "$tmp/rul.log" >&2; fail "verify-enheden siger ikke nej til $rolle"; }; done
if out=$(q "$dbd" -f "$rulning" 2>&1); then fail "tilbagerulningen kørte uden for en transaktion"; fi
grep -qF TN_FORTRYD_TRANSAKTION <<<"$out" || fail "tilbagerulningen siger ikke, at den kræver en transaktion"
# Med et fast snapshot ville den ikke se et kort, der blev gemt, mens den ventede på låsen.
for niveau in 'REPEATABLE READ' SERIALIZABLE; do
  if out=$(q "$dbd" -1 -c "SET TRANSACTION ISOLATION LEVEL $niveau" -f "$rulning" 2>&1); then fail "tilbagerulningen kørte med $niveau"; fi
  grep -qF 'TN_FORTRYD_TRANSAKTION: isolationsniveauet' <<<"$out" || { tail -3 <<<"$out" >&2; fail "tilbagerulningen stoppede af noget andet end $niveau"; }
done
# En udgivelse i gang har skrevet i kørslerne og holder deres lås, til den er gemt; så venter tilbagerulningen, og efter 300 ms stopper den.
q "$dbd" -c BEGIN -c 'LOCK TABLE private.reimport_batch IN ROW EXCLUSIVE MODE' -c 'SELECT pg_sleep(4)' -c COMMIT > /dev/null & igang=$!
sleep 1; if out=$(q "$dbd" -1 -f "$rulning" 2>&1); then fail "tilbagerulningen ventede ikke på en udgivelse i gang"; fi; wait "$igang"
grep -qF 'lock timeout' <<<"$out" || { tail -3 <<<"$out" >&2; fail "tilbagerulningen stoppede af noget andet end låsen"; }
ens "$tmp/blok.praecis" "$dbd" "tilbagerulningen nægtede, men ændrede noget"
ventet=$(printf 'private.%s ShareRowExclusiveLock\n' creation_import creation_import_batch creation_import_disposition creation_import_write reimport_authorization reimport_batch reimport_event source_persona_identity source_persona_identity_event)
out=$(laase "$dbd" "$rulning") && [ "$out" = "$ventet" ] || { echo "$out" >&2; fail "tilbagerulningen tager andre låse end ventet"; }
for i in 1 2; do rul_nye "$dbd"; ens "$tmp/base.praecis" "$dbd" "efter tilbagerulning nr. $i er kataloget eller data ikke præcis prods"; done
out=$(laase "$dbd" "$rulning") && [ -z "$out" ] || { echo "$out" >&2; fail "tilbagerulningen låser en tabel, når blokken allerede er væk"; }
fortryd_nej "TN_FORTRYD_DRIFT: $f_gl" "$(aendret "$f_gl")"     # også når blokken er væk, og nogen har ændret kernens udgave siden
roed "$dbd"; out=$(foer "$dbd") && grep -q '^OK foer: ' <<<"$out" || { tail -3 <<<"$out" >&2; fail "før-kontrollen er ikke grøn efter tilbagerulningen"; }
deploy "$dbd"; ens "$tmp/blok.praecis" "$dbd" "blokken efter en tilbagerulning giver noget andet end første gang"
echo "OK 4.1 tilbagerulningen giver præcis prods base, blokken kan lægges på igen, og den nægter ved $n spor, ${#aabne[@]} åbne importer og ${#drift[@]} ændrede funktioner; kernens egen nægter, mens blokken ligger på"


gruppe() { q "$1" -v gruppe="$2" -f tests/sql/test-tillaeg-kerne.sql > "$tmp/$1-$2.log" 2>&1 && grep -q "^OK tillaeg-kerne: $2 " "$tmp/$1-$2.log" || { tail -20 "$tmp/$1-$2.log" >&2; fail "gruppen $2 er rød på $1"; }; }
# De rigtige forløb. Kernens tillæg, udgivne og fortrudte, skrevet før blokken: den kan lægges på og tages af, uden at en række er rørt.
createdb -T "$dbp" "${name}_tr"; createdb -T "$dbp" "${name}_tf"
gruppe "${name}_tr" fortryd & pid_r=$!; gruppe "${name}_tf" faktum; wait "$pid_r" || fail "gruppen fortryd"
createdb -T "${name}_tr" "${name}_dt"; praecis "${name}_dt" "$tmp/dt.praecis"
deploy "${name}_dt"; rul_nye "${name}_dt"; ens "$tmp/dt.praecis" "${name}_dt" "blokken og tilbagerulningen ændrede noget i en base med kernens egne tillæg"
# Udgivet: efter en tilbagerulning kunne kernens fortrydelse ikke tage den nye person med. Fortrudt og slettet helt: kortet, godkendelsen og hændelserne ligger der
# endnu. Kernens »Slet helt« kender ikke navnene på dem, og et nyt forsøg på tillægget ville støde på dem. Derfor nej i alle tre.
for par in nye_udgivelse:u nye_fortryd:f nye_slet:s faktum:k nye_godkendelse:g; do createdb -T "$dbd" "${name}_d${par#*:}"; done
gruppe "${name}_du" nye_udgivelse & pid_u=$!; gruppe "${name}_df" nye_fortryd & pid_n=$!; gruppe "${name}_ds" nye_slet; gruppe "${name}_dg" nye_godkendelse
wait "$pid_u" || fail "gruppen nye_udgivelse"; wait "$pid_n" || fail "gruppen nye_fortryd"
for par in 'u:kort [0-9]+, godkendelse [0-9]+, trin [0-9]+, kobling [0-9]+, skrevet [0-9]+' 'f:kort [0-9]+, godkendelse [0-9]+, trin [0-9]+.*' 's:kort [0-9]+, .*'; do
  rul_base="${name}_d${par%%:*}"; fortryd_nej 'TN_FORTRYD_BRUGT: ' 'SELECT 1'
  grep -qE "TN_FORTRYD_BRUGT: ${par#*:}\$" <<<"$fortryd_ud" || { tail -3 <<<"$fortryd_ud" >&2; fail "tilbagerulningen siger ikke alle spor på $rul_base"; }
  sed -nE 's/^.*(TN_FORTRYD_BRUGT: .*)$/    \1/p' <<<"$fortryd_ud"
done
# Kun kendte, skrevet og udgivet under blokken, og så rullet tilbage: kernens egne funktioner skjuler og fortryder dem, og intet af dem er tilbage. Prøven efterlader også
# en import, der ikke er lukket; den stopper tilbagerulningen, til den er det.
dbo="${name}_dk"; gruppe "$dbo" faktum
rul_base=$dbo; fortryd_nej 'TN_FORTRYD_IMPORT: ' 'SELECT 1'
q "$dbo" -c "SET session_replication_role=replica" -c "UPDATE private.creation_import SET status='fortrudt' WHERE status='delvist skrevet'"
rul_nye "$dbo"
# Gruppen skifter selv fortællekontrakten og dermed nogle rettigheder; facit er derfor basen, hvor den samme gruppe har kørt på kernen alene.
q "$dbo" -At -f "$ddl/katalog.sql" > "$tmp/dk.kat"; q "${name}_tf" -At -f "$ddl/katalog.sql" > "$tmp/tf.kat"
[ "$(wc -l < "$tmp/tf.kat")" -gt 3000 ] && diff "$tmp/tf.kat" "$tmp/dk.kat" >&2 || fail "kataloget er ikke kernens efter tilbagerulningen på $dbo"
fortryd_tillaeg() {  # <base> <importens nøgle>: skjul og fortryd et udgivet tillæg, som programmet gør det: låsen først, så begge overgange og afslutningen
  q "$1" -At -v noegle="$2" <<'SQL' > "$tmp/fortryd.log" 2>&1 || { tail -5 "$tmp/fortryd.log" >&2; fail "kernen kunne ikke fortryde tillægget $2 efter tilbagerulningen"; }
BEGIN;
SELECT set_config('request.jwt.claim.sub', id::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', id)::text, true) FROM public.profiles WHERE rolle = 'redaktion' ORDER BY id LIMIT 1;
SELECT public.red_tillaeg_laas(i.id, 'fortryd', jsonb_build_array(jsonb_build_object('source_id', i.source_id, 'profile_id', i.profiles#>>'{0,profile_id}')), NULL, NULL, NULL) IS NOT NULL
  FROM private.creation_import i WHERE i.import_key = :'noegle';
SELECT set_config('proeve.noegle', :'noegle', true);
DO $$
DECLARE i private.creation_import%ROWTYPE; v_op text; v_n text; v jsonb; v_m text; v_p text; v_batch uuid;
BEGIN
  FOREACH v_op IN ARRAY ARRAY['hide', 'reverse'] LOOP
    SELECT * INTO STRICT i FROM private.creation_import WHERE import_key = current_setting('proeve.noegle');
    v_n := 'import-' || v_op || ':' || i.import_key;
    v := jsonb_build_object('status_foer', i.status, 'overgang_nr', (SELECT count(*) FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id
      JOIN private.reimport_authorization a ON a.id = b.authorization_id WHERE c.import_id = i.id AND a.expected_counts ?| ARRAY['import_activate', 'import_hide', 'import_reverse']));
    v_m := encode(sha256(convert_to(v_op || i.id, 'UTF8')), 'hex');
    v_p := CASE v_op WHEN 'reverse' THEN public.red_fortryd_import_preview(i.id)->>'preview_sha256' ELSE v_m END;
    v_batch := public.red_begin_import_overgang(i.id, public.red_authorize_import_reimport(v_m, v_p,
      jsonb_build_object('database_name', current_database(), 'system_identifier', (pg_control_system()).system_identifier::text)::text, i.source_id, i.profiles#>>'{0,profile_id}',
      i.profiles#>>'{0,profile_sha256}', jsonb_build_object('person_creates', 0, 'source_evidence', 0, 'import_' || v_op, 1), jsonb_build_object(v_n, v), gen_random_uuid(),
      clock_timestamp() + interval '1 hour', i.id, NULL, NULL), v_m, v_p);
    EXECUTE format('SELECT public.red_apply_reimport_import_%s($1, $2, $3)', v_op) USING v_batch, v_n, v;
    PERFORM public.red_finalize_import_batch(v_batch);
  END LOOP;
END $$;
SELECT public.red_tillaeg_afslut(id) FROM private.creation_import WHERE import_key = :'noegle';
COMMIT;
SQL
}
tillaeg_i() { q "$1" -At -c "SELECT string_agg(i.status || ' ' || (SELECT count(*) FROM private.creation_import_write w JOIN public.fact f ON f.id = (w.pk->>'id')::bigint WHERE w.import_id = i.id AND w.tabel = 'fact' AND w.op = 'INSERT'), ', ' ORDER BY i.import_key)
  FROM private.creation_import i WHERE i.import_key IN ('tf-faa', 'tf-mange', 'tf-ny')"; }
[ "$(tillaeg_i "$dbo")" = 'publiceret 200, publiceret 800, publiceret 5' ] || fail "prøvens tillæg på kendte er ikke som ventet før fortrydelsen: $(tillaeg_i "$dbo")"
# En frist, redaktøren lukkede under blokken, er stadig lukket for kernens funktioner.
frist() { q "$dbo" -c 'SET session_replication_role=replica' -c "UPDATE private.creation_import SET (vindue_lukket_at, vindue_lukket_grund) = ($1) WHERE import_key='tf-ny'"; }
frist "now(), 'redaktoer_valg'"
if (fortryd_tillaeg "$dbo" tf-ny) 2> /dev/null; then fail "kernen fortrød et tillæg, hvis frist redaktøren havde lukket"; fi
grep -q 'VINDUE_LUKKET' "$tmp/fortryd.log" || { tail -5 "$tmp/fortryd.log" >&2; fail "kernen siger ikke, at fristen er lukket"; }
frist 'NULL, NULL'
for noegle in tf-ny tf-faa tf-mange; do fortryd_tillaeg "$dbo" "$noegle"; done
[ "$(tillaeg_i "$dbo")" = 'fortrudt 0, fortrudt 0, fortrudt 0' ] || fail "et tillæg er ikke helt fortrudt: $(tillaeg_i "$dbo")"
echo "OK 4.2 tilbagerulningen nægter, når et tillæg med nye er udgivet, fortrudt eller slettet helt; med kun kendte i tillæggene lykkes den, og kernen kan fortryde dem bagefter"


# 5) Før-kontrollen: nej uden kernen, nej med blokken og nej ved hver afvigelse; rettelsen rulles tilbage.
if out=$(foer "$dbn"); then fail "før-kontrollen er grøn, efter blokken er lagt på"; fi; grep -qF TN_FOER_FINDES <<<"$out" || fail "før-kontrollen siger ikke, at blokken er der"
nej=0; tilstandskode=TN_FOER_TILSTAND
foer_nej() {  # <kode og det, den skal nævne> <sql>; på $dbp med før-kontrollen
  local out
  if out=$(psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -c BEGIN -c "$2" -f "$ddl/foer-$blok.sql" -c ROLLBACK 2>&1); then fail "før-kontrollen sagde ja ($1)"; fi
  grep -qF "ERROR:  $1" <<<"$out" || { tail -5 <<<"$out" >&2; fail "før-kontrollen fejlede uden $1"; }
  nej=$((nej + 1)); foer_ud=$out
}
foer_nej 'TN_FOER_FORGAENGER: tillaeg-kerne' 'DROP FUNCTION public.red_tillaeg_laas(uuid,text,jsonb,jsonb,text,jsonb)'
foer_nej 'TN_FOER_FORGAENGER: slaegtsnavn-mandslinje' 'DROP FUNCTION private.person_linjenavn(bigint)'
foer_nej TN_FOER_FINDES 'CREATE FUNCTION private.tillaeg_ny(integer) RETURNS integer LANGUAGE sql AS $$SELECT 1$$'
foer_nej TN_FOER_FINDES 'CREATE FUNCTION public.tillaeg_dato(text) RETURNS integer LANGUAGE sql AS $$SELECT 1$$'
foer_nej "TN_FOER_AFVIGER: $f_gl" "$(aendret "$f_gl")"     # her er $dbd's udgave blokkens, altså også en anden end kernens
foer_nej "TN_FOER_AFVIGER: $f_gl" "DO \$\$ BEGIN EXECUTE replace(pg_get_functiondef('$f_gl'::regprocedure), 'SELECT', 'SELECT '); END \$\$"
foer_nej "TN_FOER_AFVIGER: $f_gl" "ALTER FUNCTION $f_gl SECURITY INVOKER"
foer_nej "TN_FOER_AFVIGER: $f_gl" "ALTER FUNCTION $f_gl VOLATILE"
foer_nej "TN_FOER_AFVIGER: $f_gl" "ALTER FUNCTION $f_gl SET timezone='UTC'"
foer_nej "TN_FOER_AFVIGER: $f_gl" "GRANT EXECUTE ON FUNCTION $f_gl TO service_role"
foer_nej "TN_FOER_AFVIGER: $f_gl" "ALTER FUNCTION $f_gl OWNER TO service_role"
foer_nej "TN_FOER_AFVIGER: $f_gl" "CREATE FUNCTION private.tillaeg_daekning(integer) RETURNS integer LANGUAGE sql AS 'SELECT 1'"
foer_nej "TN_FOER_AFVIGER: $f_gl" "DROP FUNCTION $f_gl"
foer_nej 'TN_FOER_AFVIGER: public.red_tillaeg_afslut(uuid)' 'REVOKE EXECUTE ON FUNCTION public.red_tillaeg_afslut(uuid) FROM authenticated'
# Som i prod: service_role må kalde _version_delete_row (kendte-afvigelser.txt). Andre roller, og service_role med ret til at give den videre, er afvigelser.
out=$(psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -c BEGIN -c "GRANT EXECUTE ON FUNCTION $f_vd TO service_role" -f "$ddl/foer-$blok.sql" -c ROLLBACK 2>&1) && grep -q '^OK foer: ' <<<"$out" \
  || { tail -5 <<<"$out" >&2; fail "før-kontrollen siger nej, fordi service_role må kalde $f_vd som i prod"; }
for rolle in anon authenticated PUBLIC; do foer_nej "TN_FOER_AFVIGER: $f_vd" "GRANT EXECUTE ON FUNCTION $f_vd TO $rolle"; done
foer_nej "TN_FOER_TILSTAND: $f_vd=" "GRANT EXECUTE ON FUNCTION $f_vd TO service_role WITH GRANT OPTION"
for a in "${aabne[@]}"; do foer_nej 'TN_FOER_IMPORT: 00000000-0000-0000-0000-0000000000e1' "SET LOCAL session_replication_role=replica; $a"; done
# Det, summerne ovenfor ikke ser. Koden siger, hvilken del der er anderledes.
f_ip='private.import_personer(uuid)'; f_regel='private.check_import_regel(uuid,bigint,integer,text,jsonb)'
tilstand_nej() {  # <objekt> <del> <sql>
  foer_nej "$tilstandskode: $1=" "$3"
  grep -qE "$tilstandskode: .*=(-|[0-9a-f]{32}) \($2\)" <<<"$foer_ud" || { echo "$foer_ud" >&2; fail "før-kontrollen siger ikke, at det er $2"; }
}
tilstand_nej "$f_gl" egenskaber "ALTER FUNCTION $f_gl PARALLEL SAFE"
tilstand_nej "$f_regel" egenskaber "ALTER FUNCTION $f_regel STRICT"
tilstand_nej "$f_gl" 'kommentar/samme_navn' "COMMENT ON FUNCTION $f_gl IS 'proeve'"
tilstand_nej "$f_ip" 'kommentar/samme_navn' "CREATE FUNCTION public.import_personer(uuid) RETURNS jsonb LANGUAGE sql AS 'SELECT NULL::jsonb'"
tilstand_nej 'public.current_rolle()' adgang 'GRANT EXECUTE ON FUNCTION public.current_rolle() TO authenticated WITH GRANT OPTION'
tilstand_nej 'private.require_reimport_writer_editor()' 'krop.*' "CREATE OR REPLACE FUNCTION private.require_reimport_writer_editor() RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS 'BEGIN RETURN NULL; END'"
tilstand_nej 'private.require_reimport_writer_editor()' 'kommentar/samme_navn' "CREATE FUNCTION private.require_reimport_writer_editor(integer) RETURNS uuid LANGUAGE sql AS 'SELECT NULL::uuid'"
tilstand_nej 'private.creation_import_capture()' 'krop.*' "CREATE OR REPLACE FUNCTION private.creation_import_capture() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END'"
# En funktion, blokken kun kalder: et blanktegn i en streng, hvem der må kalde den, og ejeren.
tilstand_nej 'private.relation_fold_raw_text(text)' krop "DO \$\$ DECLARE d text := pg_get_functiondef('private.relation_fold_raw_text(text)'::regprocedure); BEGIN
  IF strpos(d, ''' ''') = 0 THEN RAISE EXCEPTION 'funktionen har ingen streng med et blanktegn'; END IF; EXECUTE replace(d, ''' ''', ''''''); END \$\$"
tilstand_nej "$f_ip" krop "DO \$\$ BEGIN EXECUTE replace(pg_get_functiondef('$f_ip'::regprocedure), 'SELECT', 'SELECT '); END \$\$"
tilstand_nej "$f_ip" adgang "GRANT EXECUTE ON FUNCTION $f_ip TO anon"
tilstand_nej "$f_ip" adgang "ALTER FUNCTION $f_ip OWNER TO service_role"
tilstand_nej private.reimport_event regler "DO \$\$ BEGIN EXECUTE (SELECT 'DROP INDEX ' || indexrelid::regclass FROM pg_index WHERE indrelid = 'private.reimport_event'::regclass AND NOT indisunique LIMIT 1); END \$\$"
tilstand_nej private.creation_import triggere 'CREATE RULE proeve AS ON INSERT TO private.creation_import DO INSTEAD NOTHING'
event_trigger='RETURNS event_trigger LANGUAGE plpgsql AS '"'BEGIN END'"
tilstand_nej 'event trigger proeve' ny "CREATE FUNCTION public.proeve_et() $event_trigger; CREATE EVENT TRIGGER proeve ON ddl_command_end EXECUTE FUNCTION public.proeve_et()"
tilstand_nej 'event trigger pgrst_ddl_watch' ny "CREATE FUNCTION public.proeve_et() $event_trigger; CREATE EVENT TRIGGER pgrst_ddl_watch ON ddl_command_end EXECUTE FUNCTION public.proeve_et()"
# Supabases egne er i orden og nævnes.
out=$(psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -c BEGIN -c "CREATE FUNCTION extensions.pgrst_ddl_watch() $event_trigger; CREATE EVENT TRIGGER pgrst_ddl_watch ON ddl_command_end EXECUTE FUNCTION extensions.pgrst_ddl_watch()" \
  -f "$ddl/foer-$blok.sql" -c ROLLBACK 2>&1) && grep -qx 'ANTAL event_triggere 1' <<<"$out" && grep -q '^OK event_triggere: .*pgrst_ddl_watch$' <<<"$out" && grep -q '^OK foer: ' <<<"$out" \
  || { tail -5 <<<"$out" >&2; fail "før-kontrollen siger nej til en af Supabases egne event triggere eller nævner den ikke"; }
tilstand_nej private.creation_import regler 'ALTER TABLE private.creation_import ADD CONSTRAINT proeve CHECK (status IS NOT NULL)'
tilstand_nej private.creation_import regler "DO \$\$ DECLARE r record; BEGIN FOR r IN SELECT conname FROM pg_constraint WHERE conrelid='private.creation_import'::regclass AND contype='c' AND pg_get_constraintdef(oid) LIKE '%skjult igen%' LOOP EXECUTE format('ALTER TABLE private.creation_import DROP CONSTRAINT %I',r.conname); END LOOP; END \$\$"
tilstand_nej private.creation_import_godkendelse triggere 'ALTER TABLE private.creation_import_godkendelse DISABLE TRIGGER USER'
tilstand_nej private.creation_import_godkendelse triggere 'ALTER TABLE private.creation_import_godkendelse DISABLE TRIGGER ALL'
tilstand_nej private.reimport_writer_profile triggere 'DROP TRIGGER trg_reimport_writer_profile_append_only ON private.reimport_writer_profile'
tilstand_nej private.creation_import_godkendelse kolonner 'ALTER TABLE private.creation_import_godkendelse ADD COLUMN proeve text'
tilstand_nej private.creation_import adgang 'ALTER TABLE private.creation_import DISABLE ROW LEVEL SECURITY'
tilstand_nej private.creation_import adgang 'GRANT SELECT ON private.creation_import TO authenticated'
tilstand_nej private.creation_import kolonner 'GRANT SELECT (id) ON private.creation_import TO authenticated'
tilstand_nej public.person adgang 'CREATE POLICY proeve ON public.person FOR SELECT TO anon USING (true)'
tilstand_nej private.interpretation_current adgang 'GRANT SELECT ON private.interpretation_current TO authenticated'
tilstand_nej "$f_gl" egenskaber "ALTER FUNCTION $f_gl COST 7"
tilstand_nej private.creation_import_disposition kolonner 'ALTER TABLE private.creation_import_disposition ADD COLUMN proeve text'
tilstand_nej private.creation_import_disposition triggere 'ALTER TABLE private.creation_import_disposition DISABLE TRIGGER USER'
tilstand_nej public.family_member triggere 'DROP TRIGGER trg_mandslinje_regen ON public.family_member'     # slægtsnavnene følger ikke længere med
foer_nej "TN_FOER_AFVIGER: $f_gl" "CREATE ROLE ${name}_ejer NOLOGIN; GRANT CREATE, USAGE ON SCHEMA private TO ${name}_ejer; ALTER FUNCTION $f_gl OWNER TO ${name}_ejer"
ens "$tmp/base.praecis" "$dbp" "prøverne af før-kontrollen ændrede noget"
echo "OK 5 før-kontrollen siger nej uden en af de tidligere blokke, med blokken og til $nej afvigelser"

# 6) Efter blokkens egen tilbagerulning kan de tidligere blokke stadig rulles tilbage, nyeste først (TIDLIGERE i udgangspunkt.sh). Uden en af dem, blokken bygger på,
#    siger før-kontrollen hvilken. $dbd fik blokken igen i trin 4.
createdb -T "$dbd" "$dbi"; rul_nye "$dbi"; ens "$tmp/base.praecis" "$dbi" "tilbagerulningen før de tidligere blokke"
slaegtsnavne "$dbi"
# Slægtsnavnenes tilbagerulning nægter stadig, når en person har fået et af de nye navne, og når en funktion er ændret siden.
sn=tools/slaegtsnavn-mandslinje-ddl/fortryd.sql
sn_nej() {  # <kode> <sql før tilbagerulningen, i samme transaktion>
  if out=$(q "$dbi" -1 -c "$2" -f "$sn" 2>&1); then fail "slægtsnavnenes tilbagerulning nægtede ikke ($1)"; fi
  grep -qF "$1" <<<"$out" || { tail -5 <<<"$out" >&2; fail "slægtsnavnenes tilbagerulning fejlede uden $1"; }
}
sn_nej NM_FORTRYD_KROP "CREATE OR REPLACE FUNCTION private.navn_i_log_navne(p_person_id bigint) RETURNS TABLE(fulde text[], korte text[], renset boolean) LANGUAGE sql AS 'SELECT NULL::text[],NULL::text[],true'"
sn_nej NM_FORTRYD_NAVNE "SET LOCAL session_replication_role=replica; INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-74200, 'person', -74104, 'slægtsnavn');
  INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst) VALUES (-74200, 'fact', -74200, 'Prøvefleth'); INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', -74200, -74200, 'afklaret')"
rullet=''
while IFS='|' read -r b_navn b_rul b_foer b_ok; do
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$b_rul" -f "$b_foer" 2>&1 < /dev/null) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $b_navn fejlede"; }
  grep -q "$b_ok" <<<"$out" || fail "før-kontrollen af $b_navn er ikke grøn efter tilbagerulningen"
  rullet="$rullet $b_navn"
  m=''; for b in $(cut -d'|' -f1 <<<"$FORGAENGERE"); do case "$rullet " in *" $b "*) m="$m${m:+, }$b" ;; esac; done
  if out=$(q "$dbi" -1 -f "$ddl/foer-$blok.sql" -f "$tmp/deploy.sql" 2>&1 < /dev/null); then fail "blokken kunne lægges på uden $m"; fi
  grep -qE "ERROR:  TN_FOER_FORGAENGER: $m\$" <<<"$out" || { tail -5 <<<"$out" >&2; fail "før-kontrollen siger ikke, at $m mangler"; }
  if [ "$b_navn" = slaegtsnavn-mandslinje ]; then     # begge blokke kan lægges på igen
    skaer db-verify.sql "-- BEGIN-VERIFY $b_navn" "-- END-VERIFY $b_navn" > "$tmp/sn-enhed.sql"
    if q "$dbi" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/sn-enhed.sql" > /dev/null 2>&1; then fail "verify-enheden $b_navn er grøn efter dens tilbagerulning"; fi
    createdb -T "$dbi" "${name}_s"
    skaer "$tmp/base-db-migrations.sql" "-- BEGIN $b_navn" "-- END $b_navn" > "$tmp/sn.sql"
    q "${name}_s" -1 -f "$tmp/sn.sql" > "$tmp/sn.log" 2>&1 || { tail -5 "$tmp/sn.log" >&2; fail "$b_navn kunne ikke lægges på igen"; }
    paritet "$tmp/base.kat" "${name}_s" "$b_navn efter sin tilbagerulning giver ikke prods katalog"
    deploy "${name}_s"; groen "${name}_s"; paritet "$tmp/frisk.kat" "${name}_s" "begge blokke igen giver ikke en frisk base af HEAD"; slaegtsnavne "${name}_s"
  fi
done <<<"$TIDLIGERE"
echo "OK 6 tilbagerulningerne af alle $(wc -w <<<"$rullet" | tr -d " ") tidligere blokke virker efter blokkens egen; slægtsnavnene og blokken kan lægges på igen"

echo "Baserne bevares: ${name}_*"
echo "OK test-tillaeg-nye-personer-upgrade"
faerdig=1
