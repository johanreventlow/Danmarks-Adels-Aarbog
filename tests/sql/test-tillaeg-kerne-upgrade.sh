#!/usr/bin/env bash
# #883 opgave 4 og frem (blokken tillaeg-kerne). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-kerne-upgrade.sh <database-præfiks>
# Blokken lægges to gange på prods SQL (PROD_SQL); kataloget og regelrækkerne skal derefter svare til en frisk base af HEAD, hele db-verify og
# test-tillaeg-binding og grupperne person, binding, faktum, vielse og fortryd skal være grønne, og blokken må kun låse de tabeller, der står i trin 3.
# Før-kontrollen, tilbagerulningen og kørescriptet i tools/tillaeg-kerne-ddl prøves med: før-kontrollen siger ja på prods base og nej, når noget er anderledes
# eller en tidligere blok mangler; tilbagerulningen giver præcis det katalog og de rækker, der var før, og nægter, når et tillæg er begyndt.
# Kommer en anden databaseændring i prod før denne, skal udgangspunktet skiftes i tools/tillaeg-kerne-ddl/udgangspunkt.sh og intet andet sted; trin 0 stopper,
# hvis HEAD har en blok, basen ikke har. Den nye ændrings egen upgrade-test pensioneres (tests/ikke-i-ci.txt).
# Blokken tillaeg-nye-personer lægges på efter kernen (trin 3c): to gange, uden en lås, og så er kataloget en frisk base af HEAD. Kernen alene sammenlignes med
# schema.sql uden den sektion. Hele db-verify er grøn både med kun kernen og med begge.
# Baserne bevares til inspektion; scriptet sletter ingen baser: <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls
#   · <præfiks>_fk frisk HEAD uden tillaeg-nye-personer · <præfiks>_n og _nv begge blokke · <præfiks>_p prods base med blokken · <præfiks>_i prods base til de tidligere tilbagerulninger · <præfiks>_k hele filkæden oven på blokken
#   · <præfiks>_r tilbagerulningen · <præfiks>_v hele db-verify · <præfiks>_t test-tillaeg-binding, person og binding · <præfiks>_tf faktum · <præfiks>_tv vielse · <præfiks>_tr fortryd · <præfiks>_t_godkendelse og _t_udgivelse · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql.
set -euo pipefail
name=${1:?database-praefiks}
fail() { echo "TILLAEG_KERNE_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
# shellcheck source=../../tools/tillaeg-kerne-ddl/udgangspunkt.sh
. tools/tillaeg-kerne-ddl/udgangspunkt.sh
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbi="${name}_i"; dbk="${name}_k"; dbv="${name}_v"; dbt="${name}_t"
blok=tillaeg-kerne
nye=tillaeg-nye-personer
ddl=tools/tillaeg-kerne-ddl
for fil in schema.sql db-migrations.sql db-rls.sql db-verify.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blokken står præcis én gang og sidst før tillaeg-nye-personer, uden egen transaktion og uden DROP TRIGGER; HEAD har ingen anden blok, som basen mangler;
#    funktionskroppene er ordret som i schema.sql.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(grep -E '^-- BEGIN [a-z0-9-]+$' db-migrations.sql | tail -2)" = "-- BEGIN $blok
-- BEGIN $nye" ] && [ "$(tail -1 db-migrations.sql)" = "-- END $nye" ] || fail "blokkene $blok og $nye skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
skaer db-migrations.sql "-- BEGIN $nye" "-- END $nye" > "$tmp/nye.sql"
awk -v fra="-- BEGIN $nye" -v til="-- END $nye" '$0==fra {p=1; n++} !p {print} $0==til {p=0; n++} END {if (n!=2) exit 1}' schema.sql > "$tmp/schema-kerne.sql" || fail "sektionen $nye skal stå præcis én gang i schema.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then fail "blokken må ikke have egen BEGIN/COMMIT"; fi
if grep -v '^--' "$tmp/deploy.sql" | grep -Eiq 'drop[[:space:]]+trigger'; then fail "blokken må ikke fjerne triggere: det låser tabellen helt i prod"; fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -e "-- BEGIN $blok" -e "-- BEGIN $nye" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp "$tmp/blokke.head" "$tmp/blokke.base" >&2 || fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift udgangspunktet i $ddl/udgangspunkt.sh"
[ "$(grep -E '^-- BEGIN-VERIFY [a-z0-9-]+$' db-verify.sql | tail -2)" = "-- BEGIN-VERIFY $blok
-- BEGIN-VERIFY $nye" ] && [ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $nye" ] || fail "verify-enhederne $blok og $nye skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
python3 -I - "$PWD" "$tmp/deploy.sql" "$tmp/schema-kerne.sql" <<'PY' || fail "en funktion i blokken er ikke ens med schema.sql"
import importlib.util, sys
from pathlib import Path
rod = Path(sys.argv[1])
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("s", rod / "tools/bogtekst-sletning-ddl/synk.py")
s = importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)
blok = s.funktioner(Path(sys.argv[2]).read_text(encoding="utf-8"))
skema = s.funktioner(Path(sys.argv[3]).read_text(encoding="utf-8"))
# En fælles funktion findes også på basis. En blok, der udelader den, kan godt bestå sammenligningen af de øvrige funktioner.
faelles = {"private.check_import_regel", "private.decide_source_persona_identity", "public.red_reimport_batch_result",
           "private.assertion_binding_current", "private.person_purge_plan_fra_historik", "private.person_purge_tilladt", "private.bogtekst_element_noegler", "private.creation_import_tabelklasse",
           "private.creation_import_projektion", "private.family_event_binding_ok",
           "private.import_fortryd_beregn", "private.import_fortryd_slet_tabel",
           "private.person_purge_preview_fra_plan", "public.red_slet_person_helt_preview", "private.person_purge_laasemaengder", "private.bogtekst_kontrol", "private.bogtekst_omfang", "private.bogtekst_plan", "private.bogtekst_laasemaengde", "private.bogtekst_import_aaben", "private.bogtekst_valg_proev",
           "private.bogtekst_fundliste", "private.bogtekst_ukendte_fund", "private.bogtekst_kildetekst_svar", "public.red_slet_kildetekst",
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
# Blokkens egne: synk.py er sammenligningen med blokken og prods SQL og med de fem summer i kørescriptet.
python3 "$ddl/synk.py" --tjek || fail "før-kontrollen, tilbagerulningen og kørescriptet passer ikke til blokken; kør python3 $ddl/synk.py"
bash "$ddl/proev-synk.sh" || fail "synk.py ser ikke alt, den skal"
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
grep -ohE "(stop|STOP|FEJL|BEMÆRK) TILLAEG_[A-Z_]+|RAISE EXCEPTION 'TK_[A-Z_]+" "$ddl/koer-blok.zsh" "$ddl/foer-$blok.sql" "$ddl/efter-$blok.sql" "$ddl/gaest-$blok.sql" "$ddl"/kopi-*.sql \
  docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql | grep -oE '(TK|TILLAEG)_[A-Z_]+$' | grep -vx TK_RULLES_TILBAGE | sort -u > "$tmp/koder"   # den ene er kopi-fortryd.sql's egen og når aldrig ud
[ "$(wc -l < "$tmp/koder")" -ge 50 ] || fail "koderne kunne ikke findes i scriptet"
while read -r kode; do
  grep -qE "\`(BEMÆRK )?${kode}[\`: ]" docs/runbooks/2026-12-26-tillaegskerne-ddl.md || fail "koden $kode står ikke i runbooken"
done < "$tmp/koder"
if command -v zsh > /dev/null; then
  for b in tillaeg-kerne tillaeg-binding tillaeg-status; do
    env -u TILLAEG_TID_FAKTOR zsh "$ddl/koer-blok.zsh" "$b" > "$tmp/toerloeb.txt" 2>&1 && grep -q '^OK toerloeb: ' "$tmp/toerloeb.txt" || { cat "$tmp/toerloeb.txt" >&2; fail "tørløbet for $b fejlede"; }
  done
else
  echo "BEMÆRK: zsh findes ikke; tørløbet af koer-blok.zsh er sprunget over (SHA-summerne er kontrolleret)"
fi
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til alle tre blokkes filer"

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
# Testen kræver biografikontrakt version 2, som i prod. Den sættes på en kopi, så basen selv forbliver ren.
binding_test() {  # <kopi> <skabelon>
  createdb -T "$2" "$1"
  q "$1" -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/$1.log" 2>&1 || { tail -5 "$tmp/$1.log" >&2; fail "kontraktversionen kunne ikke sættes på $1"; }
  q "$1" -f tests/sql/test-tillaeg-binding.sql 2>&1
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
byg_fk() { laes_ind "${name}_fk" "$tmp/schema-kerne.sql"; laes_ind "${name}_fk" db-rls.sql; }
byg_p() { for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done; }
# Rollerne er fælles for hele serveren: opret dem én base ad gangen, før baserne bygges samtidig.
for base in "$dbf" "$dbm" "$dbp" "${name}_fk"; do bootstrap "$base"; done
byg_f & pid_f=$!; byg_m & pid_m=$!; byg_p
wait "$pid_f" || fail "den friske base kunne ikke bygges"; wait "$pid_m" || fail "den friske base kunne ikke bygges i den anden rækkefølge"
byg_fk; groen "${name}_fk"; katalog "${name}_fk" "$tmp/kerne.kat"
[ -s "$tmp/skema.kat" ] && [ -s "$tmp/skema.kat.raekker" ] || fail "kataloget efter schema.sql og db-rls.sql mangler"
paritet "$tmp/skema.kat" "$dbf" "migrationerne giver et andet katalog end schema.sql og db-rls.sql"
groen "$dbf"; katalog "$dbf" "$tmp/frisk.kat"
groen "$dbm"; paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base er rød: verify-enheden findes først med blokken.
roed "$dbp"; katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
python3 "$ddl/synk.py" --tjek-base "$dbi" || fail "tilstanden i før-kontrollen er ikke den, prods base har"
# Rettighedsfilen må også kunne køres før det nye bevis og dets RPC'er findes.
laes_ind "$dbp" db-rls.sql
katalog "$dbp" "$tmp/base.kat"; praecis "$dbp" "$tmp/base.praecis"
out=$(foer "$dbp") && grep -q '^OK foer: ' <<<"$out" || { tail -5 <<<"$out" >&2; fail "før-kontrollen er ikke grøn på prods base"; }
ens "$tmp/base.praecis" "$dbp" "før-kontrollen ændrede noget"
# Før-kontrollen siger nej, når noget er anderledes; rettelsen rulles tilbage.
nej=0
foer_nej() {  # <kode og det, den skal nævne> <sql>
  local out
  if out=$(psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -c BEGIN -c "$2" -f "$ddl/foer-$blok.sql" -c ROLLBACK 2>&1); then fail "før-kontrollen sagde ja ($1)"; fi
  grep -qF "ERROR:  $1" <<<"$out" || { tail -5 <<<"$out" >&2; fail "før-kontrollen fejlede uden $1"; }
  nej=$((nej + 1)); foer_ud=$out
}
foer_nej 'TK_FOER_AFVIGER: private.import_daekning(uuid)' 'ALTER FUNCTION private.import_daekning(uuid) SECURITY INVOKER'
foer_nej 'TK_FOER_AFVIGER: private.person_purge_tilladt(text,jsonb)' 'GRANT EXECUTE ON FUNCTION private.person_purge_tilladt(text,jsonb) TO service_role'
foer_nej 'TK_FOER_AFVIGER: public.red_genaabn_import(uuid)' 'REVOKE EXECUTE ON FUNCTION public.red_genaabn_import(uuid) FROM authenticated'
foer_nej 'TK_FOER_AFVIGER: private.assertion_binding_current(uuid)' 'ALTER FUNCTION private.assertion_binding_current(uuid) VOLATILE'
foer_nej 'TK_FOER_AFVIGER: private.import_fortryd_beregn(uuid)' "ALTER FUNCTION private.import_fortryd_beregn(uuid) SET timezone='GMT'"
foer_nej 'TK_FOER_AFVIGER: private.bogtekst_faste_ord()' 'CREATE FUNCTION private.bogtekst_faste_ord(integer) RETURNS integer LANGUAGE sql AS $$SELECT 1$$'
foer_nej 'TK_FOER_REGEL: private.reimport_event reimport_event_operation_check' 'ALTER TABLE private.reimport_event DROP CONSTRAINT reimport_event_operation_check'
foer_nej 'TK_FOER_FINDES' 'CREATE FUNCTION private.tillaeg_trin() RETURNS integer LANGUAGE sql AS $$SELECT 1$$'
foer_nej 'TK_FOER_FINDES' 'ALTER TABLE private.creation_import_godkendelse ADD ark_sha256 text'
foer_nej 'TK_FOER_FINDES' 'CREATE TABLE private.tillaeg_udgivelse()'
foer_nej 'TK_FOER_FINDES' 'CREATE TRIGGER trg_tillaeg_status BEFORE UPDATE ON private.creation_import FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger()'
foer_nej 'TK_FOER_FINDES' 'CREATE FUNCTION public.tillaeg_trin() RETURNS integer LANGUAGE sql AS $$SELECT 1$$'
foer_nej 'TK_FOER_FINDES' "CREATE FUNCTION public.import_tillaeg_config(uuid) RETURNS jsonb LANGUAGE sql AS 'SELECT NULL::jsonb'"
# Det, summerne ovenfor ikke ser. Koden siger, hvilken del der er anderledes.
f_dk='private.import_daekning(uuid)'; f_regel='private.check_import_regel(uuid,bigint,integer,text,jsonb)'
tilstand_nej() {  # <objekt> <del> <sql>
  foer_nej "TK_FOER_TILSTAND: $1=" "$3"
  grep -qE "TK_FOER_TILSTAND: .*=(-|[0-9a-f]{32}) \($2\)" <<<"$foer_ud" || { echo "$foer_ud" >&2; fail "før-kontrollen siger ikke, at det er $2"; }
}
tilstand_nej "$f_dk" egenskaber "ALTER FUNCTION $f_dk COST 7"
tilstand_nej "$f_dk" egenskaber "ALTER FUNCTION $f_dk PARALLEL SAFE"
tilstand_nej "$f_regel" egenskaber "ALTER FUNCTION $f_regel STRICT"
tilstand_nej "$f_dk" 'kommentar/samme_navn' "COMMENT ON FUNCTION $f_dk IS 'proeve'"
tilstand_nej "$f_dk" 'kommentar/samme_navn' "CREATE FUNCTION public.import_daekning(uuid) RETURNS jsonb LANGUAGE sql AS 'SELECT NULL::jsonb'"
tilstand_nej 'public.red_begin_reimport(uuid,text,text)' adgang 'GRANT EXECUTE ON FUNCTION public.red_begin_reimport(uuid,text,text) TO authenticated WITH GRANT OPTION'
tilstand_nej 'private.require_reimport_writer_editor()' 'krop.*' "CREATE OR REPLACE FUNCTION private.require_reimport_writer_editor() RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS 'BEGIN RETURN NULL; END'"
tilstand_nej 'private.require_reimport_writer_editor()' 'kommentar/samme_navn' "CREATE FUNCTION private.require_reimport_writer_editor(integer) RETURNS uuid LANGUAGE sql AS 'SELECT NULL::uuid'"
tilstand_nej 'private.creation_import_capture()' 'krop.*' "CREATE OR REPLACE FUNCTION private.creation_import_capture() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END'"
# En funktion, blokken kun kalder: et blanktegn i en streng, hvem der må kalde den, og ejeren.
tilstand_nej 'private.relation_fold_raw_text(text)' krop "DO \$\$ DECLARE d text := pg_get_functiondef('private.relation_fold_raw_text(text)'::regprocedure); BEGIN
  IF strpos(d, ''' ''') = 0 THEN RAISE EXCEPTION 'funktionen har ingen streng med et blanktegn'; END IF; EXECUTE replace(d, ''' ''', ''''''); END \$\$"
f_ip='private.import_personer(uuid)'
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
# F01, F02, F05: ejer, sprog og en tabelregel, der ikke er prøvet på rækkerne.
foer_nej "TK_FOER_AFVIGER: $f_dk" "CREATE ROLE ${name}_ejer NOLOGIN; GRANT CREATE, USAGE ON SCHEMA private TO ${name}_ejer; ALTER FUNCTION $f_dk OWNER TO ${name}_ejer"
foer_nej 'TK_FOER_AFVIGER: private.bogtekst_faste_ord()' "UPDATE pg_proc SET prolang=(SELECT oid FROM pg_language WHERE lanname='plpgsql') WHERE oid='private.bogtekst_faste_ord()'::regprocedure"
# En opdigtet import; dens profil findes kun, når den også skrives.
opdigtet() { echo "SET LOCAL session_replication_role=replica; INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,status,principal_id)
  SELECT 'px', 1, p, private.reimport_canonical_json_sha256(p), '$1', gen_random_uuid() FROM (SELECT jsonb_build_array(jsonb_build_object('profile_id','px','profile_sha256',repeat('0',64))) AS p) x"; }
# Den skjulte bog har en profil, der findes, så kun skjulningen kan stoppe den.
med_profil() {  # <importens status> <profilens sum> <dens opsætning>
  echo "$(opdigtet "$1"); ALTER TABLE private.reimport_writer_profile DROP CONSTRAINT reimport_writer_profile_check, DROP CONSTRAINT reimport_writer_profile_config_valid; INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) VALUES (1,'px','1',$2,'$3')"
}
foer_nej 'TK_FOER_SKJULT: ' "$(med_profil 'skjult igen' "repeat('0',64)" '{}')"
foer_nej 'TK_FOER_PROFIL: ' "$(med_profil publiceret "repeat('0',64)" '{"tillaeg":{}}')"   # et tillægs profil
foer_nej 'TK_FOER_PROFIL: ' "$(med_profil publiceret "repeat('1',64)" '{}')"               # samme navn, en anden sum
foer_nej 'TK_FOER_PROFIL: ' "$(opdigtet publiceret)"
ens "$tmp/base.praecis" "$dbp" "før-kontrollens prøver ændrede noget"
echo "OK 2 enheden er rød og før-kontrollen grøn på prods base ($PROD_SQL), og før-kontrollen siger nej til $nej afvigelser"

# Den låsende del står sidst: alt før mærket tager ingen lås på en tabel, der findes, og mærket er der, hvor koer-blok.zsh deler filen.
maerke=$(sed -n "s/^    DELT_BLOK='\(.*\)'\$/\1/p" "$ddl/koer-blok.zsh")
[ -n "$maerke" ] && [ "$(grep -cxF -- "$maerke" "$tmp/deploy.sql")" = 1 ] || fail "mærket for den låsende del står ikke præcis én gang i blokken"
awk -v m="$maerke" '$0==m {exit} {print}' "$tmp/deploy.sql" > "$tmp/uden-laase.sql"
awk -v m="$maerke" '$0==m {p=1} p {print}' "$tmp/deploy.sql" > "$tmp/laasende.sql"
if grep -Eiq '^(CREATE OR REPLACE FUNCTION|CREATE TABLE)' "$tmp/laasende.sql"; then fail "en funktion eller en ny tabel står efter den første låsende sætning"; fi
out=$(laase "$dbp" "$tmp/uden-laase.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "blokken låser en tabel før mærket"; }

# 3) Blokken låser kun det ventede; blokken to gange; katalog og regler som en frisk base; testene og hele db-verify.
ventet='private.creation_import ShareRowExclusiveLock
private.creation_import_disposition AccessExclusiveLock
private.creation_import_godkendelse AccessExclusiveLock
private.reimport_event AccessExclusiveLock'
out=$(laase "$dbp" "$tmp/deploy.sql") && [ "$out" = "$ventet" ] \
  || { echo "$out" >&2; fail "blokken tager andre låse end ventet"; }
paritet "$tmp/base.kat" "$dbp" "låseprøven ændrede kataloget"
deploy "$dbp"; groen "$dbp"; paritet "$tmp/kerne.kat" "$dbp" "kataloget eller reglerne afviger fra en frisk base af HEAD uden $nye"
katalog "$dbp" "$tmp/blok.kat"
out=$(laase "$dbp" "$tmp/deploy.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "anden kørsel af blokken låser en tabel"; }
praecis "$dbp" "$tmp/blok.praecis"
deploy "$dbp"; ens "$tmp/blok.praecis" "$dbp" "anden kørsel ændrer noget"
out=$(foer "$dbp") && fail "før-kontrollen er grøn, efter blokken er lagt på"; grep -qF TK_FOER_FINDES <<<"$out" || fail "før-kontrollen siger ikke, at blokken er der"
out=$(binding_test "$dbt" "$dbp") && grep -qx 'OK tillaeg-binding (6)' <<<"$out" || { tail -8 <<<"$out" >&2; fail "testen er ikke grøn på den opgraderede base"; }
out=$(q "$dbt" -v gruppe=person -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: person (2)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "persongruppen er rød på den opgraderede base"; }
out=$(q "$dbt" -v gruppe=binding -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: binding (3)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "bindingsgruppen er rød på den opgraderede base"; }
createdb -T "$dbp" "${name}_tf"
out=$(q "${name}_tf" -v gruppe=faktum -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: faktum (10)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "faktumgruppen er rød på den opgraderede base"; }
grep '^VARIGHED' <<<"$out" || fail "gruppen faktum målte ingen varighed"
createdb -T "$dbp" "${name}_tv"
out=$(q "${name}_tv" -v gruppe=vielse -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: vielse (10)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "vielsesgruppen er rød på den opgraderede base"; }
grep '^VARIGHED' <<<"$out" || fail "gruppen vielse målte ingen varighed"
createdb -T "$dbp" "${name}_tr"
out=$(q "${name}_tr" -v gruppe=fortryd -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qx 'OK tillaeg-kerne: fortryd (18)' <<<"$out" || { tail -20 <<<"$out" >&2; fail "fortrydelsesgruppen er rød på den opgraderede base"; }
grep '^VARIGHED' <<<"$out" || fail "gruppen fortryd målte ingen varighed"
# De to grupper, der rammer tillaeg_trin_godkendelse og tillaeg_daekning, på kernens egne udgaver: den næste blok erstatter begge.
for g in godkendelse:17 udgivelse:10; do
  createdb -T "$dbp" "${name}_t_${g%:*}"
  out=$(q "${name}_t_${g%:*}" -v gruppe="${g%:*}" -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
    grep -qx "OK tillaeg-kerne: ${g%:*} (${g#*:})" <<<"$out" || { tail -20 <<<"$out" >&2; fail "gruppen ${g%:*} er rød på kernen alene"; }
done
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
echo "OK 3 blokken to gange med kun de ventede låse, katalog og regler som en frisk base, test-tillaeg-binding, grupperne person, binding, faktum, vielse, fortryd, godkendelse og udgivelse, hele db-verify og $antal klassiske testgrupper"

# 3c) Den næste blok oven på kernen: den låser ingen tabel, giver præcis en frisk base af HEAD, og to gange er som én.
dbn="${name}_n"; createdb -T "$dbp" "$dbn"
nye_paa() { q "$1" -1 -f "$tmp/nye.sql" > "$tmp/nye.log" 2>&1 || { cat "$tmp/nye.log" >&2; fail "blokken $nye fejlede på $1"; }; }
out=$(laase "$dbn" "$tmp/nye.sql") && [ -z "$out" ] || { echo "$out" >&2; fail "blokken $nye låser en tabel"; }
paritet "$tmp/kerne.kat" "$dbn" "låseprøven af $nye ændrede kataloget"
nye_paa "$dbn"; paritet "$tmp/frisk.kat" "$dbn" "kataloget efter $nye afviger fra en frisk base af HEAD"
praecis "$dbn" "$tmp/nye.praecis"; nye_paa "$dbn"; ens "$tmp/nye.praecis" "$dbn" "anden kørsel af $nye ændrer noget"
groen "$dbn"; createdb -T "$dbn" "${dbn}v"
out=$(q "${dbn}v" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød med begge blokke"; }
# Enheden er også grøn uden blokken; med den skal den have talt funktionerne.
! grep 'VERIFY_FAILED' <<<"$out" >&2 && grep -qE "OK: $nye — [0-9]+ funktioner" <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden med begge blokke"
out=$(q "$dbn" -v gruppe=nye_godkendelse -f tests/sql/test-tillaeg-kerne.sql 2>&1) &&
  grep -qE '^OK tillaeg-kerne: nye_godkendelse ' <<<"$out" || { tail -20 <<<"$out" >&2; fail "gruppen nye_godkendelse er rød på den opgraderede base"; }
echo "OK 3c blokken $nye to gange oven på kernen, uden låse og med katalog som en frisk base; hele db-verify er grøn med og uden den"

# 3b) Tilbagerulningen: nægter, når et tillæg er begyndt, når en funktion er ændret siden, og uden for en transaktion; ellers er alt præcis som før.
rulning=docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql
dbr="${name}_r"; createdb -T "$dbp" "$dbr"
fortryd_nej() {  # <kode> <sql før tilbagerulningen, i samme transaktion>
  local out
  if out=$(q "$dbr" -1 -c "SET LOCAL session_replication_role=replica" -c "$2" -f "$rulning" 2>&1); then fail "tilbagerulningen nægtede ikke ($1)"; fi
  grep -qF "ERROR:  $1" <<<"$out" || { tail -5 <<<"$out" >&2; fail "tilbagerulningen fejlede uden $1"; }
}
raekke() {  # <tabel> <jsonb med de felter, der tæller>: en opdigtet række uden de øvrige regler
  echo "DO \$x\$ DECLARE r record; BEGIN FOR r IN SELECT conname FROM pg_constraint WHERE conrelid='$1'::regclass AND contype='c' LOOP EXECUTE format('ALTER TABLE $1 DROP CONSTRAINT %I', r.conname); END LOOP; END \$x\$;
  INSERT INTO $1 SELECT (jsonb_populate_record(NULL::$1, (SELECT jsonb_object_agg(a.attname, CASE WHEN NOT a.attnotnull THEN 'null' WHEN format_type(a.atttypid, NULL) LIKE '%[]' THEN '[]' ELSE CASE format_type(a.atttypid, NULL) WHEN 'uuid' THEN to_jsonb(gen_random_uuid()) WHEN 'text' THEN to_jsonb(repeat('0', 64))
    WHEN 'jsonb' THEN '{}' WHEN 'boolean' THEN 'false' WHEN 'timestamp with time zone' THEN to_jsonb(now()) ELSE '1' END END) FROM pg_attribute a WHERE a.attrelid = '$1'::regclass AND a.attnum > 0 AND NOT a.attisdropped) || '$2'::jsonb)).*"
}
n=0
while IFS='|' read -r tabel felter; do
  q "$dbr" -c BEGIN -c "SET LOCAL session_replication_role=replica" -c "$(raekke "$tabel" "$felter")" -c ROLLBACK > "$tmp/raekke.log" 2>&1 || { tail -3 "$tmp/raekke.log" >&2; fail "prøvens række i $tabel kunne ikke laves"; }
  # Reglerne på de to tabeller indgår i driftkontrollen og lægges derfor tilbage.
  regler=''
  case $tabel in private.creation_import_disposition | private.reimport_event)
    regler=$(q "$dbr" -At -c "SELECT string_agg(format('ALTER TABLE %s ADD CONSTRAINT %I %s NOT VALID', conrelid::regclass, conname, pg_get_constraintdef(oid)), '; ') FROM pg_constraint WHERE conrelid='$tabel'::regclass AND conname ~ '_(art|operation)_check$'") ;; esac
  regler=${regler// NOT VALID/}
  fortryd_nej TK_FORTRYD_BRUGT "$(raekke "$tabel" "$felter")${regler:+; $regler}"; n=$((n + 1))
done <<'RAEKKER'
private.tillaeg_udgivelse|{}
private.reimport_writer_profile|{"writer_config":{"tillaeg":{}}}
private.reimport_authorization|{"expected_counts":{"tillaeg":1}}
private.reimport_batch|{"expected_counts":{"tillaeg":1}}
private.reimport_event|{"operation":"tillaeg"}
private.creation_import_disposition|{"art":"forslag"}
private.creation_import_godkendelse|{"ark_sha256":"0"}
private.creation_import_godkendelse|{"tilstand_sha256":"0"}
private.interpretation_promotion|{"evidence":{"operation":"tillaeg"}}
private.source_persona_identity|{"evidence":{"rule":"tillaeg-kendt-person-v1"}}
private.source_persona_identity_event|{"evidence":{"rule":"tillaeg-kendt-person-v1"}}
RAEKKER
[ "$n" = 11 ] || fail "kun $n spor af et tillæg er prøvet"
fortryd_nej 'TK_FORTRYD_DRIFT: kun en del' 'DROP FUNCTION private.tillaeg_trin()'
fortryd_nej 'TK_FORTRYD_DRIFT: private.import_daekning(uuid)' "$(q "$dbr" -At -c "SELECT replace(pg_get_functiondef('private.import_daekning(uuid)'::regprocedure), 'SELECT', 'SELECT ')")"
if out=$(q "$dbr" -f "$rulning" 2>&1); then fail "tilbagerulningen kørte uden for en transaktion"; fi
grep -qF TK_FORTRYD_TRANSAKTION <<<"$out" || fail "tilbagerulningen siger ikke, at den kræver en transaktion"
ens "$tmp/blok.praecis" "$dbr" "tilbagerulningen nægtede, men ændrede noget"
for i in 1 2; do
  q "$dbr" -1 -f "$rulning" > "$tmp/rulning.log" 2>&1 || { tail -5 "$tmp/rulning.log" >&2; fail "tilbagerulning nr. $i fejlede"; }
  ens "$tmp/base.praecis" "$dbr" "efter tilbagerulning nr. $i er kataloget eller data ikke præcis som før blokken"
done
out=$(laase "$dbr" "$rulning") && [ -z "$out" ] || { echo "$out" >&2; fail "tilbagerulningen låser en tabel, når blokken allerede er væk"; }
roed "$dbr"; out=$(foer "$dbr") || { tail -3 <<<"$out" >&2; fail "før-kontrollen er ikke grøn efter tilbagerulningen"; }
deploy "$dbr"; groen "$dbr"; ens "$tmp/blok.praecis" "$dbr" "blokken efter en tilbagerulning giver noget andet end første gang"
echo "OK 3b tilbagerulningen nægter ved $n spor af et tillæg, ved ændrede funktioner og uden for en transaktion; ellers er katalog og data præcis som før, og blokken kan lægges på igen"

# 4) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først. Listen er
#    TIDLIGERE i udgangspunkt.sh.
kf=docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
  rullet="$rullet $1"
  # Mangler en af de blokke, tillaeg-kerne bygger på, siger før-kontrollen hvilken, og blokken kommer ikke på.
  local b m='' ; for b in $(cut -d'|' -f1 <<<"$FORGAENGERE"); do case "$rullet " in *" $b "*) m="$m${m:+, }$b" ;; esac; done
  [ -n "$m" ] || return 0
  if out=$(q "$dbi" -1 -f "$ddl/foer-$blok.sql" -f "$tmp/deploy.sql" 2>&1); then fail "blokken kunne lægges på uden $m"; fi
  grep -qE "ERROR:  TK_FOER_FORGAENGER: $m\$" <<<"$out" || { tail -5 <<<"$out" >&2; fail "før-kontrollen siger ikke, at $m mangler"; }
}
rul_til() {  # <navn eller tomt>: rul listen tilbage, til og med blokken <navn>; tomt = resten
  while [ -n "$rest" ]; do
    IFS='|' read -r b_navn b_rul b_foer b_ok <<<"$rest"
    rest=$(tail -n +2 <<<"$rest")
    rul "$b_navn" "$b_rul" "$b_foer" "$b_ok"
    [ "$b_navn" != "$1" ] || return 0
  done
}
rullet=''; rest=$TIDLIGERE
grep -q '^klassisk-import|' <<<"$TIDLIGERE" || fail "TIDLIGERE mangler klassisk-import, som trin 5 prøver"
# klassisk-imports enhed kender de funktioner, tillaeg-binding har ændret, og prøves derfor før tilbagerulningen.
skaer "$tmp/base-db-verify.sql" "-- BEGIN-VERIFY klassisk-import" "-- END-VERIFY klassisk-import" > "$tmp/ki-enhed.sql"
q "$dbi" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/ki-enhed.sql" > "$tmp/ki.log" 2>&1 || { tail -5 "$tmp/ki.log" >&2; fail "klassisk-imports verify-enhed er rød på prods base"; }
foer_klassisk=$(sed '/^klassisk-import|/,$d' <<<"$TIDLIGERE" | tail -1 | cut -d'|' -f1)
[ -z "$foer_klassisk" ] || rul_til "$foer_klassisk"
echo "OK 4 tilbagerulningen af$rullet virker på prods base"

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
rul_til ''
echo "OK 6 tilbagerulningerne af alle $(wc -w <<<"$rullet" | tr -d " ") tidligere blokke virker på prods base; uden en af de to, tillaeg-kerne bygger på, siger før-kontrollen hvilken"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbi, $dbk, $dbv, $dbt, $dbr og ${name}_g_*"
echo "OK test-tillaeg-kerne-upgrade"
