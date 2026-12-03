#!/usr/bin/env bash
# Kortvisning spor 2 (Wikidata): blokken `-- BEGIN kort-spor2-koordinater` … `-- END kort-spor2-koordinater` sidst i
# db-migrations.sql (driftvagten KORT_SPOR2_DRIFT; place.koord_kilde/wikidata_qid/koord_sikkerhed og estate.godssted_id;
# vokabularet place_type/koord_kilde/koord_sikkerhed; backfill af eksisterende koordinater til 'ukendt'/'sikker'; fem
# CHECK'er; trg_place_domaene og trg_estate_godssted; indekset estate_godssted_id_idx; kernen private.saet_stedkoordinat og
# private.opret_godssted; inventaret private.place_henvisninger/place_henvisning_par). Prods deploy-form: blokken alene i
# ÉN psql-transaktion (-1).
# Brug: test-kort-spor2-upgrade.sh <database-præfiks> <base-commit>   (fx … ci_kortsp2_upgrade 61719a09)
# Base = prods SQL før blokken: 61719a09 (sidste DB-commit i main efter #619, oversigt-sti-422; prod efter §84).
# 0) Deploy-området skæres som prod-runneren: blokken skal stå sidst; den må kun rumme de forventede sætninger i den
#    forventede rækkefølge (sætningsvagten prøves selv med ekstra sætninger), og dens seks funktioner er schema.sql's, ordret.
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; verify-enheden kort-spor2-koordinater grøn.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange). Fixtur (opdigtet): tre steder (et med koordinat), tre
#    godser; FØR blokken to sæt med rigtige writers som redaktør: red_saet_estate (omdøbning af gods A) og
#    red_sammenlaeg_estate (B ind i C; C overtager B's sted, så sættet har en estate-UPDATE). Sættenes estate-events har
#    ingen godssted_id-nøgle. Forudsætnings-SQL'en (docs/runbooks/2026-12-03-kort-spor2-forudsaetning.sql) giver 0/0/0/0 på
#    basen (fjerde tal: 7b_finaliseret, målt på syntetiske finaliserede skrivninger) og præcis de forventede tal på konstruerede place-events og levende rækker, der bryder hver regel for sig, og
#    på rigtige place-events samlet (alt rulles tilbage). Enheden er rød med
#    sin »mangler«-tekst. Driftvagten: en af de nye kolonner med en anden type afviser blokken (KORT_SPOR2_DRIFT).
# 3) Deploy-transaktionen: kataloget = frisk; enheden grøn; backfill af stedet med koordinat ('ukendt'/'sikker'), stedet
#    uden røres ikke; intet logget. Blokken to gange ændrer hverken katalog, data eller log; dens SET LOCAL gælder ikke efter
#    den. De tre kort-spor2-testfiler er grønne på den opgraderede base og efterlader intet.
# 4) opret_godssted i hvert sit sæt (gods A får et nyt godssted; den overlevende C genbruger stedet med koordinat), så
#    fortryd uden force af de to gamle sæt, nyeste først: ingen divergenser, godssted_id står urørt, enheden grøn.
# 5) Mutationer (hver i en transaktion, der rulles tilbage) → enheden rød med sin præcise FEJL-tekst; et gyldigt sted med
#    Wikidata-koordinat → grøn.
# 6) Hele den aktuelle db-migrations.sql to gange (+ db-rls.sql) oven på: kataloget = frisk, enheden grøn, data uændret.
# 7) Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# 8) DDL-fortryd-runbooken docs/runbooks/2026-12-03-kort-spor2-ddl-fortryd.sql på en fjerde prod-formet base med samme
#    fixtur og sæt: før blokken fejler den rent (KORT_SPOR2_FORTRYD_IKKE_DEPLOYET); med blokken afviser den med
#    KORT_SPOR2_DATA_FINDES, når et gods har godssted_id, et sted har en kilde ≠ 'ukendt' eller en sikkerhed ≠ 'sikker',
#    og ændrer intet; ellers er kataloget og vokabularet = basens, place-rækkerne = basens, intet logget, enheden rød med
#    »mangler«. Et sæt skrevet, mens blokken stod (godssted_id i snapshottet), og de to gamle sæt fortrydes derefter uden
#    force uden divergenser; godserne er som før blokken. Anden kørsel fejler rent. Blokken igen: kataloget = frisk.
# Eksempeldata er opdigtede. Kun lokalt/CI. Ved succes droppes de fire baser, scriptet selv oprettede (<præfiks>_f, _p,
# _v, _r); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"; dbr="${name}_r"
FRA='-- BEGIN kort-spor2-koordinater'; TIL='-- END kort-spor2-koordinater'
ENHED=kort-spor2-koordinater
FORTRYD=docs/runbooks/2026-12-03-kort-spor2-ddl-fortryd.sql
FORUD=docs/runbooks/2026-12-03-kort-spor2-forudsaetning.sql
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "KORT_SPOR2_UPGRADE_FAIL: $1" >&2; exit 1; }

# 0) Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken kort-spor2-koordinater skal stå sidst i db-migrations.sql"

# Blokkens sætninger, i rækkefølge (som i test-kort-perioder-upgrade.sh; dollar-tags må her rumme cifre). En funktion
# tæller som ét »CREATE … FUNCTION <navn>«; hovedet springes over til linjen, der ender på »AS $tag$« (et ';' i hovedet
# afvises), og kroppen løber til første linje med tagget, som skal være præcis »$tag$;«. En DO-blok (»DO $tag$« alene på
# linjen) tæller som én sætning med samme slutregel. Alle øvrige ikke-tomme linjer uden for kommentarer i kolonne 0 tæller
# som sætninger — også indrykkede fortsættelseslinjer.
saetninger() { awk '
  function aabn(linje) {
    if (linje ~ /(^|[[:space:]])AS \$[A-Za-z0-9_]+\$$/) { match(linje, /\$[A-Za-z0-9_]+\$$/); tag = substr(linje, RSTART, RLENGTH); infn = 1 }
    else print "KROPSSTART: " linje
  }
  infn { if (index($0, tag)) { if ($0 != tag ";") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$")) { aabn($0); inhead = 0 } next }
  /^--/ || /^[[:space:]]*$/ { next }
  /^DO \$[A-Za-z0-9_]+\$$/ { print; tag = substr($0, 4); infn = 1; next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z_.]+/); print substr($0, 1, RLENGTH)
    if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
    if (index($0, "$")) aabn($0); else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
cat > "$tmp/forventet.txt" <<'SQL'
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $kort_spor2_drift$
ALTER TABLE public.place
  ADD COLUMN IF NOT EXISTS koord_kilde text,
  ADD COLUMN IF NOT EXISTS wikidata_qid text,
  ADD COLUMN IF NOT EXISTS koord_sikkerhed text;
ALTER TABLE public.estate
  ADD COLUMN IF NOT EXISTS godssted_id bigint REFERENCES public.place(id);
INSERT INTO vocab (scheme, code, label) VALUES
  ('place_type','gods',    'Gods'),
  ('place_type','kirke',   'Kirke'),
  ('place_type','bygning', 'Bygning'),
  ('place_type','gade',    'Gade'),
  ('place_type','bydel',   'Bydel'),
  ('place_type','by',      'By'),
  ('place_type','sogn',    'Sogn'),
  ('place_type','herred',  'Herred'),
  ('place_type','amt',     'Amt'),
  ('place_type','land',    'Land'),
  ('place_type','region',  'Region'),
  ('place_type','andet',   'Andet'),
  ('koord_kilde','wikidata',  'Wikidata'),
  ('koord_kilde','redaktoer', 'Redaktør'),
  ('koord_kilde','tng',       'TNG (reventlow.dk)'),
  ('koord_kilde','ukendt',    'Ukendt oprindelse'),
  ('koord_sikkerhed','sikker',     'Sikker placering'),
  ('koord_sikkerhed','omtrentlig', 'Omtrentlig placering')
ON CONFLICT (scheme, code) DO NOTHING;
UPDATE public.place SET koord_kilde = 'ukendt', koord_sikkerhed = 'sikker' WHERE lat IS NOT NULL AND koord_kilde IS NULL;
ALTER TABLE public.place DROP CONSTRAINT IF EXISTS place_latlon_par;
ALTER TABLE public.place ADD CONSTRAINT place_latlon_par CHECK ((lat IS NULL) = (lon IS NULL));
ALTER TABLE public.place DROP CONSTRAINT IF EXISTS place_koord_proveniens;
ALTER TABLE public.place ADD CONSTRAINT place_koord_proveniens
  CHECK (lat IS NULL OR (koord_kilde IS NOT NULL AND koord_sikkerhed IS NOT NULL));
ALTER TABLE public.place DROP CONSTRAINT IF EXISTS place_omraade_uden_koord;
ALTER TABLE public.place ADD CONSTRAINT place_omraade_uden_koord
  CHECK (type IS NULL OR type NOT IN ('land','region') OR lat IS NULL);
ALTER TABLE public.place DROP CONSTRAINT IF EXISTS place_qid_form;
ALTER TABLE public.place ADD CONSTRAINT place_qid_form CHECK (wikidata_qid IS NULL OR wikidata_qid ~ '^Q[1-9][0-9]*$');
ALTER TABLE public.place DROP CONSTRAINT IF EXISTS place_ikke_egen_foraelder;
ALTER TABLE public.place ADD CONSTRAINT place_ikke_egen_foraelder CHECK (parent_id IS NULL OR parent_id <> id);
CREATE OR REPLACE FUNCTION private.validate_place_domaene
REVOKE ALL ON FUNCTION private.validate_place_domaene() FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE TRIGGER trg_place_domaene BEFORE INSERT OR UPDATE OF type, koord_kilde, koord_sikkerhed, parent_id ON public.place
  FOR EACH ROW EXECUTE FUNCTION private.validate_place_domaene();
CREATE OR REPLACE FUNCTION private.validate_estate_godssted
REVOKE ALL ON FUNCTION private.validate_estate_godssted() FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE TRIGGER trg_estate_godssted BEFORE INSERT OR UPDATE OF godssted_id ON public.estate
  FOR EACH ROW EXECUTE FUNCTION private.validate_estate_godssted();
CREATE INDEX IF NOT EXISTS estate_godssted_id_idx ON public.estate (godssted_id);
CREATE OR REPLACE FUNCTION private.saet_stedkoordinat
REVOKE ALL ON FUNCTION private.saet_stedkoordinat(bigint,double precision,double precision,text,text,text,text)
  FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION private.opret_godssted
REVOKE ALL ON FUNCTION private.opret_godssted(bigint[],text,bigint,text,bigint) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION private.place_henvisning_par
REVOKE ALL ON FUNCTION private.place_henvisning_par() FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION private.place_henvisninger
REVOKE ALL ON FUNCTION private.place_henvisninger(bigint) FROM PUBLIC,anon,authenticated,service_role;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
SQL
vagt() { saetninger "$1" > "$tmp/saetn.txt"
  cmp -s "$tmp/forventet.txt" "$tmp/saetn.txt" || { diff "$tmp/forventet.txt" "$tmp/saetn.txt" || true
    echo "blokken må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
FOERSTE_SLUT='$place_domaene$;'
grep -qxF "$FOERSTE_SLUT" "$tmp/deploy.sql" || fail "blokken har ikke slutlinjen $FOERSTE_SLUT"
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;'; do
  awk -v e="$ekstra" -v s="$FOERSTE_SLUT" '{print} $0==s && !n {n=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
awk -v s="$FOERSTE_SLUT" '$0==s && !n {n=1; print s " SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter en krops slutlinje"
awk '/^CREATE OR REPLACE FUNCTION private.saet_stedkoordinat\(/ && !n {n=1; print; print "); SELECT 1; CREATE FUNCTION x("; next} {print}' \
  "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke et ';' i et funktionshoved"
DRIFT_SLUT='$kort_spor2_drift$;'
grep -qxF "$DRIFT_SLUT" "$tmp/deploy.sql" || fail "blokken har ikke vagtens slutlinje $DRIFT_SLUT"
awk -v s="$DRIFT_SLUT" '$0==s && !n {n=1; print s " SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter vagtens DO-blok"
# Blokkens seks funktioner (hoved og krop) er schema.sql's, ordret.
defn() { awk -v start="$2" -v slut="$3" 'index($0, start)==1 {p=1} p{print} p && $0==slut {exit}' "$1"; }
for spec in 'CREATE OR REPLACE FUNCTION private.validate_place_domaene(|$place_domaene$;' \
            'CREATE OR REPLACE FUNCTION private.validate_estate_godssted(|$estate_godssted$;' \
            'CREATE OR REPLACE FUNCTION private.saet_stedkoordinat(|$saet_stedkoordinat$;' \
            'CREATE OR REPLACE FUNCTION private.opret_godssted(|$opret_godssted$;' \
            'CREATE OR REPLACE FUNCTION private.place_henvisning_par(|$place_henvisning_par$;' \
            'CREATE OR REPLACE FUNCTION private.place_henvisninger(|$place_henvisninger$;'; do
  d_blok=$(defn "$tmp/deploy.sql" "${spec%%|*}" "${spec#*|}"); d_schema=$(defn schema.sql "${spec%%|*}" "${spec#*|}")
  [ -n "$d_blok" ] && [ "$(tail -1 <<<"$d_blok")" = "${spec#*|}" ] || fail "kunne ikke skære ${spec%%|*} ud af blokken"
  [ "$d_blok" = "$d_schema" ] || fail "blokkens ${spec%%|*}… ≠ schema.sql's"
done
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }

# Verify-enheden.
awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY $ENHED" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $ENHED" ] \
  || fail "verify-enheden $ENHED mangler i db-verify.sql"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $ENHED" ] || fail "verify-enheden $ENHED skal stå sidst i db-verify.sql"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c "NOTICE:  OK: $ENHED — " <<<"$out")" = 1 ] || { echo "$out" >&2; fail "$ENHED: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden $ENHED er rød på $1 ($2)"; fi; }
# Enheden rød med præcis teksten $3 (psql-input $4: SQL før enheden i samme transaktion, rulles tilbage).
unit_roed() { local out
  out=$( { echo "BEGIN;"; echo "${4:-}"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på $1 ($2)"; }
  # Præcis én fejllinje, og dens tekst er præcis $3 (ingen hale efter den).
  [ "$(grep -F "ERROR:  " <<<"$out" | sed 's/^.*ERROR:  //')" = "$3" ] \
    || { echo "$out" >&2; fail "verify-enheden fejlede ikke med præcis »$3« på $1 ($2)"; }; }
# Enheden grøn efter psql-input $3 i samme transaktion (rulles tilbage).
unit_groen_med() { local out
  out=$( { echo "BEGIN;"; echo "$3"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1 ($2)"; }
  [ "$(grep -c "NOTICE:  OK: $ENHED — " <<<"$out")" = 1 ] || { echo "$out" >&2; fail "$ENHED: OK-linjen mangler på $1 ($2)"; }; }

kat() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$1" -f tests/sql/inspect-catalog-parity.sql > "$2"; }
paritet() { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-fresh.txt" "$1" || true; fail "$2"; }; }
build_start() { createdb "$1"; q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'; }
build_prod() { build_start "$1"
  for f in base-schema.sql base-db-migrations.sql base-db-migrations.sql base-db-rls.sql; do q "$1" -f "$tmp/$f"; done; }

# Redaktør (kalder-matrix' redaktion: rolle OG uid) i sin egen transaktion, der committes; $2 = SQL, uddata = resultatet.
RED_UID='11000000-0000-0000-0000-00000000ca03'
som_red() { { echo "BEGIN;"
    echo "DO \$s\$ BEGIN PERFORM set_config('app.change_set_id', '', true); PERFORM set_config('request.jwt.claim.sub', '$RED_UID', true); END \$s\$;"
    echo "SET LOCAL ROLE authenticated;"; echo "$2"; echo "COMMIT;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1; }
# Som en runbook: sessionens egen rolle med redaktørens uid som aktør (kernen har ingen klient-EXECUTE), ét ændringssæt
# åbnet med begin_change_set, én transaktion, der committes; $2 = operation, $3 = SQL.
som_runbook() { { echo "BEGIN;"
    echo "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL AS aktoer_sat;"
    echo "SELECT set_config('app.change_set_id', '', true) IS NOT NULL;"
    echo "SELECT public.begin_change_set('$2', 'Testsæt (kort spor 2, opgraderingstest)', 'place', NULL) IS NOT NULL;"
    echo "$3"
    echo "SELECT set_config('app.change_set_id', '', true) IS NOT NULL;"
    echo "COMMIT;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1; }

# Fixturens rækker (opdigtede).
P_BY=-58201; P_SOGN=-58202; P_LANDSBY=-58203
E_A=-58201; E_B=-58202; E_C=-58203
cat > "$tmp/fixtur.sql" <<'SQL'
BEGIN;
\i tests/sql/fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO public.place(id, navn, type, parent_id, lat, lon) VALUES
  (-58201, '__t4k2_by__', 'by', NULL, 55.5, 10.5),
  (-58202, '__t4k2_sogn__', 'sogn', NULL, NULL, NULL),
  (-58203, '__t4k2_landsby__', 'by', -58202, NULL, NULL);
INSERT INTO public.estate(id, navn, slags, sted_id) VALUES
  (-58201, '__t4k2_gaard_a__', 'gård', NULL),
  (-58202, '__t4k2_gaard_b__', 'gård', -58203),
  (-58203, '__t4k2_gaard_c__', 'gård', NULL);
COMMIT;
SQL
# Godserne: id|navn|sted_id|godssted_id (- = NULL; også når kolonnen ikke findes) og om B er lagt sammen i C.
godser() { a "$1" "SELECT string_agg(concat_ws('|', e.id, e.navn, coalesce(e.sted_id::text,'-'),
    coalesce(to_jsonb(e)->>'godssted_id','-')), ' ' ORDER BY e.id DESC)
    || ' sammenlagt=' || (SELECT count(*) FROM public.relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = $E_B
                            AND r.rolle = 'sammenlagt_i')
  FROM public.estate e WHERE e.id IN ($E_A,$E_B,$E_C)"; }
# Stederne: id|type|lat|koord_kilde|koord_sikkerhed|wikidata_qid (- = NULL; også når kolonnerne ikke findes).
steder() { a "$1" "SELECT string_agg(concat_ws('|', p.id, coalesce(p.type,'-'), coalesce(p.lat::text,'-'),
    coalesce(to_jsonb(p)->>'koord_kilde','-'), coalesce(to_jsonb(p)->>'koord_sikkerhed','-'),
    coalesce(to_jsonb(p)->>'wikidata_qid','-')), ' ' ORDER BY p.id DESC)
  FROM public.place p WHERE p.id IN ($P_BY,$P_SOGN,$P_LANDSBY)"; }
# Data og log som ét fingeraftryk: place, estate og vocab (hele rækker), antal ændringssæt og -events.
data_aftryk() { a "$1" "SELECT md5((SELECT coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.id),'') FROM public.place p)
    || (SELECT coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id),'') FROM public.estate e)
    || (SELECT coalesce(string_agg(to_jsonb(v)::text, '|' ORDER BY v.scheme, v.code),'') FROM public.vocab v))
    || ' sæt=' || (SELECT count(*) FROM public.change_set) || ' events=' || (SELECT count(*) FROM public.change_event)"; }
log_antal() { a "$1" "SELECT (SELECT count(*) FROM public.change_set) || '/' || (SELECT count(*) FROM public.change_event)"; }
place_md5() { a "$1" "SELECT md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.id),'')) FROM public.place p"; }
estate_md5() { a "$1" "SELECT md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id),'')) FROM public.estate e"; }
vocab_md5() { a "$1" "SELECT md5(coalesce(string_agg(to_jsonb(v)::text, '|' ORDER BY v.scheme, v.code),'')) FROM public.vocab v"; }
forud() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -f "$FORUD" 2>&1; }

# Fixturen og de to sæt fra før blokken; sætter CS_OMD og CS_SAML.
forbered() { local d=$1 out log0
  env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$d" -f "$tmp/fixtur.sql" >/dev/null 2>"$tmp/fixtur.err" \
    || { cat "$tmp/fixtur.err" >&2; fail "fixturen fejlede på $d"; }
  log0=$(log_antal "$d")
  out=$(som_red "$d" "SELECT public.red_saet_estate($E_A, '__t4k2_gaard_a2__', 'gård');") \
    || { echo "$out" >&2; fail "red_saet_estate før blokken fejlede på $d"; }
  out=$(som_red "$d" "SELECT public.red_sammenlaeg_estate($E_B, $E_C)->>'sted';") \
    || { echo "$out" >&2; fail "red_sammenlaeg_estate før blokken fejlede på $d"; }
  [ "$out" = overtaget ] || fail "red_sammenlaeg_estate før blokken: sted »$out« på $d (ventede overtaget)"
  [ "$(log_antal "$d")" != "$log0" ] || fail "writerne før blokken loggede intet på $d"
  CS_OMD=$(a "$d" "SELECT string_agg(id::text, ',') FROM public.change_set WHERE operation = 'red_saet_estate'")
  CS_SAML=$(a "$d" "SELECT string_agg(id::text, ',') FROM public.change_set WHERE operation = 'red_sammenlaeg_estate'")
  [[ "$CS_OMD" =~ ^[0-9]+$ && "$CS_SAML" =~ ^[0-9]+$ ]] \
    || fail "ventede præcis ét sæt af hver slags på $d (omdøb: $CS_OMD, sammenlæg: $CS_SAML)"
  [ "$(godser "$d")" = "$FOER_BLOK" ] || fail "godserne før blokken på $d: $(godser "$d") (ventede $FOER_BLOK)"; }
FOER_BLOK="$E_A|__t4k2_gaard_a2__|-|- $E_B|__t4k2_gaard_b__|$P_LANDSBY|- $E_C|__t4k2_gaard_c__|$P_LANDSBY|- sammenlagt=1"
FORTRUDT_GODSER_UDEN="$E_A|__t4k2_gaard_a__|-|- $E_B|__t4k2_gaard_b__|$P_LANDSBY|- $E_C|__t4k2_gaard_c__|-|- sammenlagt=0"
STEDER_BASE="$P_BY|by|55.5|-|-|- $P_SOGN|sogn|-|-|-|- $P_LANDSBY|by|-|-|-|-"
STEDER_BLOK="$P_BY|by|55.5|ukendt|sikker|- $P_SOGN|sogn|-|-|-|- $P_LANDSBY|by|-|-|-|-"

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
unit "$dbf" "frisk"

# 2) Prod-formet base med fixtur og to sæt fra før blokken.
build_prod "$dbp"
[ "$(a "$dbp" "SELECT count(*) FROM pg_attribute WHERE attrelid IN ('public.place'::regclass, 'public.estate'::regclass)
     AND attname IN ('koord_kilde','wikidata_qid','koord_sikkerhed','godssted_id') AND NOT attisdropped")" = 0 ] \
  || fail "basen $base har allerede en af de nye kolonner"
[ "$(a "$dbp" "SELECT count(*) FROM pg_trigger WHERE tgname IN ('trg_place_domaene','trg_estate_godssted')")" = 0 ] \
  || fail "basen $base har allerede blokkens triggere"
[ "$(a "$dbp" "SELECT count(*) FROM public.vocab WHERE scheme IN ('place_type','koord_kilde','koord_sikkerhed')")" = 0 ] \
  || fail "basen $base har allerede vokabularet"
forbered "$dbp"
[ "$(steder "$dbp")" = "$STEDER_BASE" ] || fail "stederne før blokken: $(steder "$dbp") (ventede $STEDER_BASE)"
# Sættene har prods form: én estate-UPDATE hver, uden godssted_id-nøgle (kolonnen fandtes ikke).
FORM=$(a "$dbp" "SELECT count(*) FILTER (WHERE change_set_id = $CS_OMD) || '/' || count(*) FILTER (WHERE change_set_id = $CS_SAML)
    || '/' || count(*) FILTER (WHERE foer ? 'godssted_id' OR efter ? 'godssted_id')
  FROM public.change_event WHERE tabel = 'estate' AND change_set_id IN ($CS_OMD, $CS_SAML)")
[ "$FORM" = "1/1/0" ] || fail "sættene fra før blokken har ikke prods form (estate-events omdøb/sammenlæg/med godssted_id: $FORM, ventede 1/1/0)"
# Forudsætnings-SQL'en: én linje, 0/0/0 på basen (ingen place-events, ingen brudte rækker).
FORUD_NUL="KORT_SPOR2_FORUDSAETNING brud=0 koordinatændringer=0 live_brud=0 7b_finaliseret=0"
[ "$(forud "$dbp")" = "$FORUD_NUL" ] || fail "forudsætningen på basen: $(forud "$dbp") (ventede $FORUD_NUL)"
# Hver regel for sig (hver i sin transaktion, der rulles tilbage; præcis én linje, præcis de forventede tal):
# a) snapshot-reglerne: ét konstrueret place-event (UPDATE fra et rent snapshot med alle nøgler) i et ændringssæt, hvis
#    efter-snapshot har proveniensnøglerne og kun bryder den ene regel. Cyklussen: snapshot -58290 → -58291, og -58291
#    står nu under -58290 (ingen levende cyklus). Kontrol: et fuldt gyldigt Wikidata-snapshot = intet brud.
forud_i_tx() { local out
  out=$( { echo "BEGIN;"; echo "$2"; cat "$FORUD"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) || { echo "$out" >&2; fail "forudsætningen ($1) fejlede"; }
  [ "$(grep -c '^KORT_SPOR2_FORUDSAETNING' <<<"$out")" = 1 ] && grep -qx "KORT_SPOR2_FORUDSAETNING $3 7b_finaliseret=${4:-0}" <<<"$out" \
    || { echo "$out" >&2; fail "forudsætningen ($1) gav ikke $3"; }; }
RENT='{"id":-58290,"navn":"__t4k2_snap__","type":null,"parent_id":null,"lat":null,"lon":null,"koord_kilde":null,"wikidata_qid":null,"koord_sikkerhed":null}'
for spec in 'latlon-par|{"lat":55.1,"koord_kilde":"wikidata","koord_sikkerhed":"sikker","wikidata_qid":"Q5"}|brud=1 koordinatændringer=1 live_brud=0' \
            'proveniens|{"lat":55.1,"lon":10.1,"koord_kilde":"wikidata","koord_sikkerhed":null,"wikidata_qid":"Q5"}|brud=1 koordinatændringer=1 live_brud=0' \
            'region-med-koordinat|{"type":"region","lat":55.1,"lon":10.1,"koord_kilde":"wikidata","koord_sikkerhed":"sikker","wikidata_qid":"Q5"}|brud=1 koordinatændringer=1 live_brud=0' \
            'qid-form|{"wikidata_qid":"X12"}|brud=1 koordinatændringer=0 live_brud=0' \
            'ukendt-kilde|{"koord_kilde":"gaet"}|brud=1 koordinatændringer=0 live_brud=0' \
            'ukendt-sikkerhed|{"koord_sikkerhed":"maaske"}|brud=1 koordinatændringer=0 live_brud=0' \
            'ukendt-type|{"type":"slot"}|brud=1 koordinatændringer=0 live_brud=0' \
            'egen-foraelder|{"parent_id":-58290}|brud=1 koordinatændringer=0 live_brud=0' \
            'cyklus|{"parent_id":-58291}|brud=1 koordinatændringer=0 live_brud=0' \
            'gyldig-kontrol|{"type":"kirke","lat":55.1,"lon":10.1,"koord_kilde":"wikidata","koord_sikkerhed":"omtrentlig","wikidata_qid":"Q7"}|brud=0 koordinatændringer=1 live_brud=0'; do
  IFS='|' read -r regel efter forventet <<<"$spec"
  forud_i_tx "snapshot $regel" "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;
    INSERT INTO public.place(id, navn, parent_id) VALUES (-58291, '__t4k2_snap_barn__', -58290);
    SELECT public.begin_change_set('kort_spor2_forud_regel', 'konstrueret place-event', 'place', NULL) IS NOT NULL;
    INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter)
      VALUES (current_setting('app.change_set_id')::bigint, 1, 'place', '{\"id\":-58290}', 'UPDATE',
              '$RENT'::jsonb, '$RENT'::jsonb || '$efter'::jsonb);" "$forventet"
done
# b) live-reglerne: én eller to place-rækker, som de står nu, uden ændringssæt (intet logges).
for spec in "type|INSERT INTO public.place(id, navn, type) VALUES (-58292, '__t4k2_live__', 'slot');|1" \
            "latlon-par|INSERT INTO public.place(id, navn, lat) VALUES (-58292, '__t4k2_live__', 55.1);|1" \
            "region-med-koordinat|INSERT INTO public.place(id, navn, type, lat, lon) VALUES (-58292, '__t4k2_live__', 'region', 55.1, 10.1);|1" \
            "egen-foraelder|INSERT INTO public.place(id, navn, parent_id) VALUES (-58292, '__t4k2_live__', -58292);|1" \
            "cyklus|INSERT INTO public.place(id, navn, parent_id) VALUES (-58292, '__t4k2_live_a__', -58293), (-58293, '__t4k2_live_b__', -58292);|2" \
            "gyldig-kontrol|INSERT INTO public.place(id, navn, type, lat, lon, parent_id) VALUES (-58292, '__t4k2_live__', 'kirke', 55.1, 10.1, $P_SOGN);|0"; do
  IFS='|' read -r regel sql antal <<<"$spec"
  forud_i_tx "live $regel" "$sql" "brud=0 koordinatændringer=0 live_brud=$antal"
done
# b2) 7b-finalisering (I1): en syntetisk finaliseret skrivning på place (og på estate) giver 7b_finaliseret=1; en skrivning på en
# anden tabel, eller en uden gemt sha (ikke finaliseret), tæller ikke. FK'erne til import/batch slås fra med replica-rollen
# (transaktionen rulles tilbage; basen har ingen rigtige importer).
SYN7B="SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import_write(import_id, batch_id, seq, tabel, pk, op, klasse, egen, after_sha256) VALUES"
SHA64=$(printf '%064d' 0)
forud_i_tx "7b place" "$SYN7B ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 1, 'place', '{\"id\":-58295}', 'UPDATE', 'projektion', false, '$SHA64');" \
  "brud=0 koordinatændringer=0 live_brud=0" 1
forud_i_tx "7b estate" "$SYN7B ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 1, 'estate', '{\"id\":-58295}', 'UPDATE', 'projektion', false, '$SHA64');" \
  "brud=0 koordinatændringer=0 live_brud=0" 1
forud_i_tx "7b person (tæller ikke)" "$SYN7B ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 1, 'person', '{\"id\":-58295}', 'UPDATE', 'projektion', false, '$SHA64');" \
  "brud=0 koordinatændringer=0 live_brud=0" 0
forud_i_tx "7b place uden sha (tæller ikke)" "$SYN7B ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 1, 'place', '{\"id\":-58295}', 'INSERT', 'skelet', true, NULL);" \
  "brud=0 koordinatændringer=0 live_brud=0" 0
[ "$(forud "$dbp")" = "$FORUD_NUL" ] || fail "de konstruerede events og rækker blev ikke rullet tilbage"
# c) rigtige place-events (Ruling 2: begin_change_set + rå DML) samlet, i en transaktion, der rulles
# tilbage: e0 nyt sted uden koordinat (intet brud), e1 nyt sted med koordinat (brud: ingen proveniens; koordinatændring),
# e2 type 'slot' (domæne), e3 omdøbning af stedet med koordinat (snapshot med lat uden proveniensnøgler), e4 parent_id-
# cyklus (sognet under et sted, der står under sognet; -58204 indsat før sættet og derfor ikke logget). Live: stedet med
# type 'slot' og de to steder på cyklussen = 3.
forud_syn=$( { echo "BEGIN;"
    echo "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;"
    echo "INSERT INTO public.place(id, navn, parent_id) VALUES (-58204, '__t4k2_under_sogn__', $P_SOGN);"
    echo "SELECT public.begin_change_set('kort_spor2_forud_test', 'syntetiske place-events', 'place', NULL) IS NOT NULL;"
    echo "INSERT INTO public.place(id, navn) VALUES (-58205, '__t4k2_kontrol__');"
    echo "INSERT INTO public.place(id, navn, lat, lon) VALUES (-58209, '__t4k2_ny_koordinat__', 56.1, 9.1);"
    echo "UPDATE public.place SET type = 'slot' WHERE id = $P_LANDSBY;"
    echo "UPDATE public.place SET navn = navn || '_x' WHERE id = $P_BY;"
    echo "UPDATE public.place SET parent_id = -58204 WHERE id = $P_SOGN;"
    echo "SELECT 'events=' || count(*) FROM public.change_event WHERE tabel = 'place'
            AND change_set_id = current_setting('app.change_set_id')::bigint;"
    cat "$FORUD"
    echo "ROLLBACK;"; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) \
  || { echo "$forud_syn" >&2; fail "forudsætningen på syntetiske events fejlede"; }
grep -qx 'events=5' <<<"$forud_syn" || { echo "$forud_syn" >&2; fail "de syntetiske place-events blev ikke logget (ventede 5)"; }
[ "$(grep -c '^KORT_SPOR2_FORUDSAETNING' <<<"$forud_syn")" = 1 ] \
  && grep -qx 'KORT_SPOR2_FORUDSAETNING brud=4 koordinatændringer=1 live_brud=3 7b_finaliseret=0' <<<"$forud_syn" \
  || { echo "$forud_syn" >&2; fail "forudsætningen på syntetiske events gav ikke brud=4 koordinatændringer=1 live_brud=3"; }
[ "$(forud "$dbp")" = "$FORUD_NUL" ] || fail "de syntetiske events blev ikke rullet tilbage"
ROED_MANGLER="FEJL: $ENHED — place.koord_kilde/wikidata_qid/koord_sikkerhed (text) og estate.godssted_id (bigint) mangler eller er ikke NULL-bare uden default"
unit_roed "$dbp" "basen $base uden blokken" "$ROED_MANGLER"
# Driftvagten: en af de nye kolonner findes allerede med en anden type → blokken afvises, før noget er ændret.
kat "$dbp" "$tmp/kat-base-p.txt"
for drift in "place|koord_kilde|integer" "estate|godssted_id|text"; do
  IFS='|' read -r dt dk dty <<<"$drift"
  out=$( { echo "BEGIN;"; echo "ALTER TABLE public.$dt ADD COLUMN $dk $dty;"; cat "$tmp/deploy.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1) && { echo "$out" >&2; fail "blokken gik igennem med $dt.$dk som $dty"; }
  grep -qF "ERROR:  KORT_SPOR2_DRIFT: $dt.$dk findes allerede som $dty (ventet " <<<"$out" \
    || { echo "$out" >&2; fail "blokken afviste ikke $dt.$dk som $dty med KORT_SPOR2_DRIFT"; }
done
kat "$dbp" "$tmp/kat-base-p2.txt"
cmp -s "$tmp/kat-base-p.txt" "$tmp/kat-base-p2.txt" || fail "drift-prøverne ændrede kataloget på basen"
log1=$(log_antal "$dbp")

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
[ "$(steder "$dbp")" = "$STEDER_BLOK" ] || fail "stederne efter blokken: $(steder "$dbp") (ventede $STEDER_BLOK)"
[ "$(godser "$dbp")" = "$FOER_BLOK" ] || fail "godserne efter blokken: $(godser "$dbp") (ventede $FOER_BLOK)"
[ "$(log_antal "$dbp")" = "$log1" ] || fail "blokken loggede ($log1 → $(log_antal "$dbp"))"
[ "$(forud "$dbp")" = "$FORUD_NUL" ] || fail "forudsætningen efter blokken: $(forud "$dbp")"
aftryk1=$(data_aftryk "$dbp")
out=$(deploy "$dbp") || { echo "$out" >&2; fail "anden deploy-transaktion fejlede"; }
kat "$dbp" "$tmp/kat-efter2.txt"
cmp -s "$tmp/kat-efter.txt" "$tmp/kat-efter2.txt" || fail "blokken to gange ændrer kataloget"
[ "$(data_aftryk "$dbp")" = "$aftryk1" ] || fail "blokken to gange ændrer data eller log ($aftryk1 → $(data_aftryk "$dbp"))"
unit "$dbp" "efter blokken to gange"
# Blokkens SET LOCAL må ikke gælde for det, der kører efter den i samme transaktion.
efter=$( { cat "$tmp/deploy.sql"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; } \
  | env -u PGOPTIONS psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbp" -f - 2>&1 | tail -1)
standard=$(a "$dbp" "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout')")
[ "$efter" = "$standard" ] || fail "blokkens lock_timeout/statement_timeout gælder efter blokken i samme transaktion ($efter ≠ $standard)"
for t in domaene kerne henvisninger; do
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f "tests/sql/test-kort-spor2-$t.sql" 2>&1) \
    || { echo "$out" >&2; fail "test-kort-spor2-$t.sql fejlede på den opgraderede base"; }
  grep -qx "OK test-kort-spor2-$t" <<<"$out" || { echo "$out" >&2; fail "test-kort-spor2-$t.sql nåede ikke sin OK-linje"; }
  [ "$(data_aftryk "$dbp")" = "$aftryk1" ] || fail "test-kort-spor2-$t.sql efterlod data ($aftryk1 → $(data_aftryk "$dbp"))"
done

# 4) opret_godssted (hvert sit sæt, som datablokkens klynger), så fortryd uden force af de to sæt fra før blokken.
out=$(som_runbook "$dbp" kort_spor2_godssted "SELECT 'godssted=' || private.opret_godssted(ARRAY[$E_A]::bigint[], '__t4k2_godssted_a__', NULL, 'gods', NULL);") \
  || { echo "$out" >&2; fail "opret_godssted for gods A fejlede"; }
G1=$(sed -n 's/^godssted=//p' <<<"$out"); [[ "$G1" =~ ^[0-9]+$ ]] || { echo "$out" >&2; fail "opret_godssted for gods A gav intet sted-id"; }
out=$(som_runbook "$dbp" kort_spor2_godssted "SELECT 'godssted=' || private.opret_godssted(ARRAY[$E_C]::bigint[], NULL, $P_BY, 'gods', NULL);") \
  || { echo "$out" >&2; fail "opret_godssted for gods C fejlede"; }
[ "$(sed -n 's/^godssted=//p' <<<"$out")" = "$P_BY" ] || { echo "$out" >&2; fail "opret_godssted for gods C genbrugte ikke sted $P_BY"; }
[ "$(a "$dbp" "SELECT count(*) FROM public.change_set WHERE operation = 'kort_spor2_godssted'")" = 2 ] \
  || fail "opret_godssted skrev ikke i to sæt"
MED_GODSSTED="$E_A|__t4k2_gaard_a2__|-|$G1 $E_B|__t4k2_gaard_b__|$P_LANDSBY|- $E_C|__t4k2_gaard_c__|$P_LANDSBY|$P_BY sammenlagt=1"
[ "$(godser "$dbp")" = "$MED_GODSSTED" ] || fail "godserne efter opret_godssted: $(godser "$dbp") (ventede $MED_GODSSTED)"
unit "$dbp" "efter opret_godssted"
for cs in "$CS_SAML" "$CS_OMD"; do
  out=$(som_red "$dbp" "SELECT public.red_fortryd_change_set($cs);") \
    || { echo "$out" >&2; fail "fortryd af sæt $cs (fra før blokken) uden force fejlede"; }
  grep -q '"divergenser": 0[,}]' <<<"$out" || { echo "$out" >&2; fail "fortryd af sæt $cs gav divergenser: $out"; }
  echo "fortryd af sæt $cs: $out"
done
FORTRUDT="$E_A|__t4k2_gaard_a__|-|$G1 $E_B|__t4k2_gaard_b__|$P_LANDSBY|- $E_C|__t4k2_gaard_c__|-|$P_BY sammenlagt=0"
[ "$(godser "$dbp")" = "$FORTRUDT" ] || fail "efter fortrydelserne: $(godser "$dbp") (ventede $FORTRUDT; godssted_id skal stå)"
unit "$dbp" "efter fortrydelserne"

# 5) Mutationer, rullet tilbage: enheden rød med sine præcise tekster, grøn for et gyldigt sted, grøn bagefter.
unit_roed "$dbp" "en ny kolonne fjernet" "$ROED_MANGLER" \
  "ALTER TABLE public.place DROP COLUMN wikidata_qid CASCADE;"
unit_roed "$dbp" "fremmednøglen fjernet" \
  "FEJL: $ENHED — fremmednøglen estate_godssted_id_fkey (estate.godssted_id → place.id, uden ON DELETE-handling, valideret) mangler" \
  "ALTER TABLE public.estate DROP CONSTRAINT estate_godssted_id_fkey;"
unit_roed "$dbp" "fremmednøglen med ON DELETE SET NULL" \
  "FEJL: $ENHED — fremmednøglen estate_godssted_id_fkey (estate.godssted_id → place.id, uden ON DELETE-handling, valideret) mangler" \
  "ALTER TABLE public.estate DROP CONSTRAINT estate_godssted_id_fkey;
   ALTER TABLE public.estate ADD CONSTRAINT estate_godssted_id_fkey FOREIGN KEY (godssted_id) REFERENCES public.place(id) ON DELETE SET NULL;"
unit_roed "$dbp" "indekset fjernet" \
  "FEJL: $ENHED — indekset estate_godssted_id_idx på estate(godssted_id) mangler" \
  "DROP INDEX public.estate_godssted_id_idx;"
unit_roed "$dbp" "en CHECK fjernet" \
  "FEJL: $ENHED — CHECK place_omraade_uden_koord mangler, er ikke valideret eller har en anden definition" \
  "ALTER TABLE public.place DROP CONSTRAINT place_omraade_uden_koord;"
unit_roed "$dbp" "kernen kan kaldes af authenticated" \
  "FEJL: $ENHED — private.opret_godssted(bigint[],text,bigint,text,bigint) kan kaldes af PUBLIC eller en klientrolle" \
  "GRANT EXECUTE ON FUNCTION private.opret_godssted(bigint[],text,bigint,text,bigint) TO authenticated;"
unit_roed "$dbp" "inventaret som INVOKER" \
  "FEJL: $ENHED — private.place_henvisninger(bigint) er ikke SECURITY DEFINER med search_path=pg_catalog, public, private" \
  "ALTER FUNCTION private.place_henvisninger(bigint) SECURITY INVOKER;"
unit_roed "$dbp" "domænetriggeren slået fra" \
  "FEJL: $ENHED — trg_place_domaene mangler, er slået fra eller er ikke BEFORE INSERT OR UPDATE OF koord_kilde,koord_sikkerhed,parent_id,type FOR EACH ROW → private.validate_place_domaene()" \
  "ALTER TABLE public.place DISABLE TRIGGER trg_place_domaene;"
unit_roed "$dbp" "en kode mangler i vokabularet" \
  "FEJL: $ENHED — vokabularet koord_kilde er ikke præcis {redaktoer,tng,ukendt,wikidata}" \
  "DELETE FROM public.vocab WHERE scheme = 'koord_kilde' AND code = 'tng';"
unit_roed "$dbp" "en ny kolonne i skip_cols" \
  "FEJL: $ENHED — skip_cols for place eller estate nævner en af de nye kolonner; de skal versioneres" \
  "UPDATE public.version_pk_registry SET skip_cols = ARRAY['koord_kilde'] WHERE tabel = 'place';"
unit_roed "$dbp" "ukendt stedtype uden om triggeren" \
  "FEJL: $ENHED — 1 steder bryder stedreglerne (fx sted -58299: PLACE_TYPE_UKENDT)" \
  "ALTER TABLE public.place DISABLE TRIGGER trg_place_domaene;
   INSERT INTO public.place(id, navn, type) VALUES (-58299, '__t4k2_slot__', 'slot');
   ALTER TABLE public.place ENABLE TRIGGER trg_place_domaene;"
unit_roed "$dbp" "parent_id-cyklus uden om triggeren" \
  "FEJL: $ENHED — 2 steder bryder stedreglerne (fx sted -58299: PLACE_PARENT_CYKEL)" \
  "ALTER TABLE public.place DISABLE TRIGGER trg_place_domaene;
   INSERT INTO public.place(id, navn, parent_id) VALUES (-58299, '__t4k2_cyklus_a__', -58298), (-58298, '__t4k2_cyklus_b__', -58299);
   ALTER TABLE public.place ENABLE TRIGGER trg_place_domaene;"
unit_roed "$dbp" "et sogn som godssted uden om triggeren" \
  "FEJL: $ENHED — 1 godser har et område (sogn/herred/amt/land) som godssted (fx gods $E_B)" \
  "ALTER TABLE public.estate DISABLE TRIGGER trg_estate_godssted;
   UPDATE public.estate SET godssted_id = $P_SOGN WHERE id = $E_B;
   ALTER TABLE public.estate ENABLE TRIGGER trg_estate_godssted;"
unit_roed "$dbp" "en ny tabel med foo_type/foo_id" \
  "FEJL: $ENHED — henvisningspar udækket: t_k2_foo(foo_type,foo_id)" \
  "CREATE TABLE public.t_k2_foo (foo_type text, foo_id bigint);"
unit_roed "$dbp" "en ny fremmednøgle til place" \
  "FEJL: $ENHED — henvisningspar udækket: fremmednøgle til place: t_k2_fk(sted)" \
  "CREATE TABLE public.t_k2_fk (sted bigint REFERENCES public.place(id));"
unit_roed "$dbp" "entity_description tager imod place" \
  "FEJL: $ENHED — undtagelsen entity_description(subjekt_type,subjekt_id) hviler på, at trg_entity_description_subject afviser place som subjekt; det gør den ikke længere" \
  "DO \$m\$ BEGIN EXECUTE replace(pg_get_functiondef('public.validate_entity_description_subject()'::regprocedure),
     'ELSIF NEW.subjekt_type=''estate''', 'ELSIF NEW.subjekt_type=''place'' THEN PERFORM 1 FROM public.place WHERE id=NEW.subjekt_id; ELSIF NEW.subjekt_type=''estate'''); END \$m\$;"
ROED_ED="FEJL: $ENHED — undtagelsen entity_description(subjekt_type,subjekt_id) hviler på, at trg_entity_description_subject afviser place som subjekt; det gør den ikke længere"
unit_roed "$dbp" "trg_entity_description_subject kun ved INSERT" "$ROED_ED" \
  "DROP TRIGGER trg_entity_description_subject ON public.entity_description;
   CREATE TRIGGER trg_entity_description_subject BEFORE INSERT ON public.entity_description
     FOR EACH ROW EXECUTE FUNCTION public.validate_entity_description_subject();"
unit_roed "$dbp" "trg_entity_description_subject kun ved UPDATE OF subjekt_id" "$ROED_ED" \
  "DROP TRIGGER trg_entity_description_subject ON public.entity_description;
   CREATE TRIGGER trg_entity_description_subject BEFORE INSERT OR UPDATE OF subjekt_id ON public.entity_description
     FOR EACH ROW EXECUTE FUNCTION public.validate_entity_description_subject();"
unit_roed "$dbp" "trg_entity_description_subject slået fra" "$ROED_ED" \
  "ALTER TABLE public.entity_description DISABLE TRIGGER trg_entity_description_subject;"
unit_roed "$dbp" "en beskrivelse med et sted som subjekt uden om triggeren" "$ROED_ED" \
  "ALTER TABLE public.entity_description DISABLE TRIGGER trg_entity_description_subject;
   INSERT INTO public.entity_description(subjekt_type, subjekt_id, kind, tekst) VALUES ('place', $P_BY, 'overview', '__t4k2_beskrivelse__');
   ALTER TABLE public.entity_description ENABLE TRIGGER trg_entity_description_subject;"
unit_groen_med "$dbp" "trg_entity_description_subject ved UPDATE på alle kolonner" \
  "DROP TRIGGER trg_entity_description_subject ON public.entity_description;
   CREATE TRIGGER trg_entity_description_subject BEFORE INSERT OR UPDATE ON public.entity_description
     FOR EACH ROW EXECUTE FUNCTION public.validate_entity_description_subject();"
unit_groen_med "$dbp" "et gyldigt sted med Wikidata-koordinat" \
  "INSERT INTO public.place(id, navn, type, lat, lon, koord_kilde, wikidata_qid, koord_sikkerhed)
     VALUES (-58299, '__t4k2_kirke__', 'kirke', 55.1, 11.2, 'wikidata', 'Q123', 'omtrentlig');"
unit "$dbp" "efter mutationerne (rullet tilbage)"
[ "$(godser "$dbp")" = "$FORTRUDT" ] || fail "mutationerne blev ikke rullet tilbage: $(godser "$dbp")"

# 6) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
aftryk2=$(data_aftryk "$dbp")
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
done
unit "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"
[ "$(godser "$dbp")" = "$FORTRUDT" ] || fail "godserne efter hele migrationen: $(godser "$dbp") (ventede $FORTRUDT)"
[ "$(data_aftryk "$dbp")" = "$aftryk2" ] || fail "hele migrationen to gange ændrede data eller log ($aftryk2 → $(data_aftryk "$dbp"))"

# 7) Fuld db-verify på en ens opgraderet base.
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"

# 8) DDL-fortryd-runbooken på en fjerde prod-formet base med samme fixtur og sæt.
[ -f "$FORTRYD" ] || fail "$FORTRYD mangler"
! grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*(TRANSACTION|WORK)?[[:space:]]*;' "$FORTRYD" \
  || fail "fortryd-filen må ikke rumme BEGIN/COMMIT/ROLLBACK"
! grep -q '^\\' "$FORTRYD" || fail "fortryd-filen må ikke rumme psql-metakommandoer"
grep -q "^SET LOCAL lock_timeout = '2s';$" "$FORTRYD" && grep -q "^SET LOCAL statement_timeout = '30s';$" "$FORTRYD" \
  && [ "$(tail -1 "$FORTRYD")" = "SET LOCAL statement_timeout TO DEFAULT;" ] || fail "fortryd-filens timeouts mangler"
! grep -v '^--' "$FORUD" | grep -Eiqw '(INSERT|UPDATE|DELETE|MERGE|CREATE|ALTER|DROP|GRANT|REVOKE|TRUNCATE|COPY|SET|DO|CALL|LOCK)' \
  || fail "forudsætnings-SQL'en må kun læse (ingen DML, DDL, SET eller DO uden for kommentarer)"
! grep -q '^\\' "$FORUD" || fail "forudsætnings-SQL'en må ikke rumme psql-metakommandoer"
[ "$(grep -v '^--' "$FORUD" | grep -c ';')" = 1 ] || fail "forudsætnings-SQL'en skal være præcis én sætning"
# Datavagten står under tabellåsen (lock_timeout 2 s), og låsen efter ikke-deployet-vagten.
[ "$(grep -nE '^(DO \$fortryd_kort_spor2_vagt\$|LOCK TABLE public\.place, public\.estate IN SHARE ROW EXCLUSIVE MODE;|DO \$fortryd_kort_spor2_data\$)$' "$FORTRYD" \
     | cut -d: -f2- | tr '\n' '|')" = 'DO $fortryd_kort_spor2_vagt$|LOCK TABLE public.place, public.estate IN SHARE ROW EXCLUSIVE MODE;|DO $fortryd_kort_spor2_data$|' ] \
  || fail "fortryd-filen skal låse place og estate efter ikke-deployet-vagten og før datavagten"
run1() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$2" 2>&1; }
build_prod "$dbr"; forbered "$dbr"
kat "$dbr" "$tmp/kat-base.txt"
place_base=$(place_md5 "$dbr"); estate_base=$(estate_md5 "$dbr"); vocab_base=$(vocab_md5 "$dbr"); aftryk_base=$(data_aftryk "$dbr")
# 8a) Før blokken: fejler rent og ændrer intet.
out=$(run1 "$dbr" "$FORTRYD") && { echo "$out" >&2; fail "fortryd-filen gik igennem uden blokken"; }
grep -q 'KORT_SPOR2_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd-filen uden blokken fejlede uden vagtens kode"; }
[ "$(data_aftryk "$dbr")" = "$aftryk_base" ] || fail "fortryd-filen uden blokken ændrede data eller log"
out=$(deploy "$dbr") || { echo "$out" >&2; fail "deploy på fortryd-basen fejlede"; }
unit "$dbr" "efter blokken (fortryd-basen)"
kat "$dbr" "$tmp/kat-blok-r.txt"; aftryk_blok_r=$(data_aftryk "$dbr")
# 8b) Data skrevet med blokken → afvist med KORT_SPOR2_DATA_FINDES (i en transaktion, der rulles tilbage), intet ændret.
for spec in "UPDATE public.estate SET godssted_id = $P_BY WHERE id = $E_A;|1 godser har godssted_id, og 0 steder" \
            "UPDATE public.place SET koord_kilde = 'wikidata', wikidata_qid = 'Q1' WHERE id = $P_BY;|0 godser har godssted_id, og 1 steder" \
            "UPDATE public.place SET koord_sikkerhed = 'omtrentlig' WHERE id = $P_BY;|0 godser har godssted_id, og 1 steder"; do
  out=$( { echo "BEGIN;"; echo "${spec%%|*}"; cat "$FORTRYD"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbr" -f - 2>&1) && { echo "$out" >&2; fail "fortryd-filen gik igennem med data: ${spec%%|*}"; }
  grep -qF "ERROR:  KORT_SPOR2_DATA_FINDES: ${spec#*|} har en koordinat-proveniens fra efter blokken — intet fortrudt" <<<"$out" \
    || { echo "$out" >&2; fail "fortryd-filen afviste ikke »${spec%%|*}« med KORT_SPOR2_DATA_FINDES (${spec#*|})"; }
done
kat "$dbr" "$tmp/kat-blok-r2.txt"
cmp -s "$tmp/kat-blok-r.txt" "$tmp/kat-blok-r2.txt" || fail "fortryd-filens afvisninger ændrede kataloget"
[ "$(data_aftryk "$dbr")" = "$aftryk_blok_r" ] || fail "fortryd-filens afvisninger ændrede data eller log"
# 8c) Et sæt skrevet, mens blokken står (estate-snapshot med godssted_id), så fortryd-filen.
out=$(som_red "$dbr" "SELECT public.red_saet_estate($E_C, '__t4k2_gaard_c2__', 'gård');") \
  || { echo "$out" >&2; fail "red_saet_estate, mens blokken står, fejlede"; }
CS_BLOK=$(a "$dbr" "SELECT max(id) FROM public.change_set WHERE operation = 'red_saet_estate'")
[ "$CS_BLOK" != "$CS_OMD" ] || fail "sættet skrevet, mens blokken står, blev ikke fundet"
[ "$(a "$dbr" "SELECT count(*) FROM public.change_event WHERE change_set_id = $CS_BLOK AND tabel = 'estate'
     AND foer ? 'godssted_id' AND efter ? 'godssted_id'")" = 1 ] || fail "sættet, mens blokken står, har ikke godssted_id i snapshottet"
log_blok=$(log_antal "$dbr")
out=$(run1 "$dbr" "$FORTRYD") || { echo "$out" >&2; fail "fortryd-filen fejlede"; }
kat "$dbr" "$tmp/kat-fortryd.txt"
bash tests/sql/check-catalog-parity.sh "$tmp/kat-base.txt" "$tmp/kat-fortryd.txt" >/dev/null \
  || { bash tests/sql/check-catalog-parity.sh "$tmp/kat-base.txt" "$tmp/kat-fortryd.txt" || true; fail "kataloget efter blok + fortryd ≠ basen $base"; }
[ "$(vocab_md5 "$dbr")" = "$vocab_base" ] || fail "vokabularet efter blok + fortryd ≠ basens"
[ "$(place_md5 "$dbr")" = "$place_base" ] || fail "place-rækkerne efter blok + fortryd ≠ basens"
[ "$(log_antal "$dbr")" = "$log_blok" ] || fail "fortryd-filen loggede ($log_blok → $(log_antal "$dbr"))"
unit_roed "$dbr" "efter blok + fortryd" "$ROED_MANGLER"
for cs in "$CS_BLOK" "$CS_SAML" "$CS_OMD"; do
  out=$(som_red "$dbr" "SELECT public.red_fortryd_change_set($cs);") \
    || { echo "$out" >&2; fail "fortryd af sæt $cs efter fortryd-filen uden force fejlede"; }
  grep -q '"divergenser": 0[,}]' <<<"$out" || { echo "$out" >&2; fail "fortryd af sæt $cs efter fortryd-filen gav divergenser: $out"; }
  echo "efter fortryd-filen: fortryd af sæt $cs: $out"
  [ "$cs" != "$CS_BLOK" ] || [ "$(estate_md5 "$dbr")" = "$estate_base" ] || fail "godserne efter fortryd af sæt $CS_BLOK ≠ før blokken"
done
[ "$(godser "$dbr")" = "$FORTRUDT_GODSER_UDEN" ] || fail "efter fortryd-filen og de tre fortrydelser: $(godser "$dbr") (ventede $FORTRUDT_GODSER_UDEN)"
[ "$(steder "$dbr")" = "$STEDER_BASE" ] || fail "stederne efter fortryd-filen: $(steder "$dbr") (ventede $STEDER_BASE)"
# Fortryd-filen igen: fejler rent med vagtens kode og ændrer intet.
aftryk_fortrudt=$(data_aftryk "$dbr")
out=$(run1 "$dbr" "$FORTRYD") && { echo "$out" >&2; fail "fortryd to gange lykkedes (vagten slog ikke til)"; }
grep -q 'KORT_SPOR2_FORTRYD_IKKE_DEPLOYET' <<<"$out" || { echo "$out" >&2; fail "fortryd to gange fejlede uden vagtens kode"; }
kat "$dbr" "$tmp/kat-fortryd2.txt"
cmp -s "$tmp/kat-fortryd.txt" "$tmp/kat-fortryd2.txt" || fail "fortryd to gange ændrede kataloget"
[ "$(data_aftryk "$dbr")" = "$aftryk_fortrudt" ] || fail "fortryd to gange ændrede data eller log"
# Fortryd-filens SET LOCAL gælder ikke efter den i samme transaktion (prøvet på blok + fortryd, der rulles tilbage).
efter=$( { echo "BEGIN;"; cat "$tmp/deploy.sql" "$FORTRYD"; echo "SELECT current_setting('lock_timeout')||'|'||current_setting('statement_timeout');"; echo "ROLLBACK;"; } \
  | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$dbr" -f - 2>&1 | tail -1)
[ "$efter" = "$standard" ] || fail "fortryd-filens timeouts gælder efter den i samme transaktion ($efter ≠ $standard)"
# 8d) Blokken igen: kataloget = frisk, enheden grøn, backfill igen.
out=$(deploy "$dbr") || { echo "$out" >&2; fail "blokken kunne ikke deployes efter fortryd"; }
unit "$dbr" "blok efter fortryd"
kat "$dbr" "$tmp/kat-igen.txt"
paritet "$tmp/kat-igen.txt" "kataloget efter blok → fortryd → blok ≠ frisk schema.sql"
[ "$(steder "$dbr")" = "$STEDER_BLOK" ] || fail "stederne efter blokken igen: $(steder "$dbr") (ventede $STEDER_BLOK)"

for d in "$dbf" "$dbp" "$dbv" "$dbr"; do dropdb "$d"; done
echo "OK test-kort-spor2-upgrade"
