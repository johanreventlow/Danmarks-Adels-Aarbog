#!/usr/bin/env bash
# Kortvisning spor 3: blokken `-- BEGIN kort-spor3-perioder` … `-- END kort-spor3-perioder` sidst i db-migrations.sql
# (læseren private.laes_periode, triggeren trg_relation_periode, skip_cols for relation, CHECK relation_period_type_chk,
# red_ret_ejerforhold med læseren og engangsberegningen). Prods deploy-form: blokken alene i ÉN psql-transaktion (-1).
# Brug: test-kort-perioder-upgrade.sh <database-præfiks> <base-commit>   (fx … kortper_x 8863284f)
# 1) Frisk reference (bootstrap + schema.sql + db-rls.sql): hele kataloget; verify-enheden kort-spor3-perioder grøn.
# 2) Prod-formet base (2. arg = prods SQL, migrationer to gange). Fixtur: én person, to godser, tre importerede
#    ejerforhold (»1700-1720«, »1730-†«, en ulæst tekst) med erhvervelsesmåde; så, FØR blokken, to sæt med de rigtige
#    writers som redaktør: red_ret_ejerforhold (»1730-†« → »1730-1740«) og red_nulstil_erhvervelsesmaade over alle tre.
#    Forudsætninger: ingen trigger, skip_cols for relation uden felterne, felterne NULL, sættenes relation-events bærer
#    felterne (gammel form). Verify-enheden er rød med sin »mangler«-tekst.
# 3) Deploy-transaktionen: kataloget = frisk; enheden grøn; felterne = læsningen på alle tre; engangsberegningen logger
#    intet. Blokken to gange ændrer hverken katalog, data eller log; dens SET LOCAL gælder ikke efter den.
#    tests/sql/test-kort-perioder.sql er grøn på den opgraderede base.
# 4) Fortryd uden force af de to gamle sæt i omvendt rækkefølge (nulstillingen, så rettelsen): begge lykkes uden
#    divergenser; teksten er »1730-†« igen, felterne until_event med start 1730, erhvervelsesmåden genskabt; enheden grøn.
# 5) Mutationer (hver i en transaktion, der rulles tilbage): forkert start_min på ét ejerforhold (trigger slået fra og
#    til igen) og en relation uden for ejerforhold med felterne sat → enheden rød med sin præcise FEJL-tekst.
# 6) Hele den aktuelle db-migrations.sql to gange (+ db-rls.sql) oven på: kataloget = frisk, enheden grøn, felterne
#    uændrede.
# 7) Fuld db-verify (via CI's runner) på en anden, ens opgraderet base.
# Sætningsvagten prøves selv: en ekstra sætning i kolonne 0, indrykket, som DROP, efter en krops slutlinje eller i et
# funktionshoved skal afvises. Eksempeldata er opdigtede. Kun lokalt/CI. Ved succes droppes de tre baser, scriptet selv
# oprettede (<præfiks>_f, _p, _v); ved fejl står de tilbage.
set -euo pipefail
name=${1:?database}; base=${2:?base-commit}
dbf="${name}_f"; dbp="${name}_p"; dbv="${name}_v"
FRA='-- BEGIN kort-spor3-perioder'; TIL='-- END kort-spor3-perioder'
ENHED=kort-spor3-perioder
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in schema.sql db-rls.sql db-migrations.sql; do git show "$base:$f" > "$tmp/base-$f"; done
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "KORT_PERIODER_UPGRADE_FAIL: $1" >&2; exit 1; }

# Deploy-området, som prod-runneren skærer det (skal stå sidst).
awk -v fra="$FRA" -v til="$TIL" '$0==fra {p=1} p{print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "$FRA" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "$TIL" ] \
  || fail "deploy-området $FRA … $TIL mangler i db-migrations.sql"
[ "$(tail -1 db-migrations.sql)" = "$TIL" ] || fail "blokken kort-spor3-perioder skal stå sidst i db-migrations.sql"

# Blokkens sætninger, i rækkefølge. Blokkens funktioner bruger navngivne dollar-tags: en funktion tæller som ét
# »CREATE … FUNCTION <navn>«; hovedet springes over til linjen, der ender på »AS $tag$« (et ';' i hovedet afvises), og
# kroppen løber til første linje med tagget, som skal være præcis »$tag$;«. Alle øvrige ikke-tomme linjer uden for
# kommentarer i kolonne 0 tæller som sætninger — også indrykkede fortsættelseslinjer og SELECT i kolonne 0.
saetninger() { awk '
  function aabn(linje) {
    if (linje ~ /(^|[[:space:]])AS \$[A-Za-z_]+\$$/) { match(linje, /\$[A-Za-z_]+\$$/); tag = substr(linje, RSTART, RLENGTH); infn = 1 }
    else print "KROPSSTART: " linje
  }
  infn { if (index($0, tag)) { if ($0 != tag ";") print "KROPSSLUT: " $0; infn = 0 } next }
  inhead { if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
           if (index($0, "$")) { aabn($0); inhead = 0 } next }
  /^--/ || /^[[:space:]]*$/ { next }
  /^CREATE (OR REPLACE )?FUNCTION / { match($0, /^CREATE (OR REPLACE )?FUNCTION [A-Za-z_.]+/); print substr($0, 1, RLENGTH)
    if ($0 ~ /;/) print "SEMIKOLON I HOVED: " $0
    if (index($0, "$")) aabn($0); else inhead = 1; next }
  { print }
  END { if (infn || inhead) print "FUNKTION UDEN SLUTLINJE" }' "$1"; }
ALLE='FROM PUBLIC,anon,authenticated,service_role;'
EJERROLLER="('ejer','medejer','panthaver','forpagter','lejer')"
FORVENTET_SAETNINGER="SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE FUNCTION private.laes_periode
REVOKE ALL ON FUNCTION private.laes_periode(text) $ALLE
CREATE OR REPLACE FUNCTION private.relation_periode_laes
REVOKE ALL ON FUNCTION private.relation_periode_laes() $ALLE
CREATE OR REPLACE TRIGGER trg_relation_periode BEFORE INSERT OR UPDATE ON public.relation
  FOR EACH ROW EXECUTE FUNCTION private.relation_periode_laes();
UPDATE public.version_pk_registry
   SET skip_cols = ARRAY['start_min','start_max','end_min','end_max','period_type']
 WHERE tabel = 'relation';
ALTER TABLE public.relation DROP CONSTRAINT IF EXISTS relation_period_type_chk;
ALTER TABLE public.relation ADD CONSTRAINT relation_period_type_chk
  CHECK (period_type IS NULL OR period_type IN ('closed','open_start','open_end','ongoing','floruit','until_event'));
CREATE OR REPLACE FUNCTION red_ret_ejerforhold
REVOKE ALL ON FUNCTION public.red_ret_ejerforhold(bigint,text,text) $ALLE
GRANT EXECUTE ON FUNCTION public.red_ret_ejerforhold(bigint,text,text) TO authenticated;
UPDATE public.relation SET periode_raw = periode_raw
 WHERE objekt_type = 'estate' AND rolle IN $EJERROLLER;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;"
vagt() { local saetn; saetn=$(saetninger "$1")
  [ "$saetn" = "$FORVENTET_SAETNINGER" ] || { diff <(echo "$FORVENTET_SAETNINGER") <(echo "$saetn") || true
    echo "blokken må kun rumme de forventede sætninger, i den forventede rækkefølge"; return 1; }; }
msg=$(vagt "$tmp/deploy.sql") || { echo "$msg" >&2; fail "sætningsvagten afviste blokken"; }
FOERSTE_SLUT='$laes_periode$;'
grep -qxF "$FOERSTE_SLUT" "$tmp/deploy.sql" || fail "blokken har ikke slutlinjen $FOERSTE_SLUT"
for ekstra in 'SELECT 1;' '  SELECT 1;' 'DROP TABLE IF EXISTS private.x;'; do
  awk -v e="$ekstra" -v s="$FOERSTE_SLUT" '{print} $0==s && !n {n=1; print e}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
  ! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en ekstra sætning: »$ekstra«"
done
awk -v s="$FOERSTE_SLUT" '$0==s && !n {n=1; print s " SELECT 1;"; next} {print}' "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke en sætning efter en krops slutlinje"
awk '/^CREATE OR REPLACE FUNCTION red_ret_ejerforhold\(/ && !n {n=1; print; print "); SELECT 1; CREATE FUNCTION x("; next} {print}' \
  "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke et ';' i et funktionshoved"
awk '/^CREATE OR REPLACE FUNCTION private.laes_periode\(/ && !n {n=1; print "CREATE OR REPLACE FUNCTION private.laes_periode(p_tekst text); SELECT 1; --"; next} {print}' \
  "$tmp/deploy.sql" > "$tmp/deploy-ekstra.sql"
! vagt "$tmp/deploy-ekstra.sql" >/dev/null || fail "sætningsvagten afviste ikke et ';' i et funktionshoveds første linje"
# Blokkens tre funktioner (hoved og krop) er schema.sql's, ordret.
defn() { awk -v start="$2" -v slut="$3" 'index($0, start)==1 {p=1} p{print} p && $0==slut {exit}' "$1"; }
for spec in 'CREATE OR REPLACE FUNCTION private.laes_periode(|$laes_periode$;' \
            'CREATE OR REPLACE FUNCTION private.relation_periode_laes(|$relation_periode_laes$;' \
            'CREATE OR REPLACE FUNCTION red_ret_ejerforhold(|$ret_ejerforhold$;'; do
  d_blok=$(defn "$tmp/deploy.sql" "${spec%%|*}" "${spec#*|}"); d_schema=$(defn schema.sql "${spec%%|*}" "${spec#*|}")
  [ -n "$d_blok" ] && [ "$(tail -1 <<<"$d_blok")" = "${spec#*|}" ] || fail "kunne ikke skære ${spec%%|*} ud af blokken"
  [ "$d_blok" = "$d_schema" ] || fail "blokkens ${spec%%|*}… ≠ schema.sql's"
done
deploy() { env -u PGOPTIONS psql -X -q -1 -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" 2>&1; }

# Verify-enheden.
awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY $ENHED" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $ENHED" ] \
  || fail "verify-enheden $ENHED mangler i db-verify.sql"
unit() { local out
  if out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1); then
    [ "$(grep -c "NOTICE:  OK: $ENHED — " <<<"$out")" = 1 ] || { echo "$out" >&2; fail "$ENHED: OK-linjen mangler på $1 ($2)"; }
  else echo "$out" >&2; fail "verify-enheden $ENHED er rød på $1 ($2)"; fi; }
# Enheden rød med præcis teksten $3 (psql-input $4: SQL før enheden i samme transaktion, rulles tilbage).
unit_roed() { local out
  out=$( { echo "BEGIN;"; echo "${4:-}"; cat "$tmp/v-unit.sql"; echo "ROLLBACK;"; } \
    | env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f - 2>&1) && { echo "$out" >&2; fail "verify-enheden er grøn på $1 ($2)"; }
  [ "$(grep -cF "ERROR:  $3" <<<"$out")" = 1 ] || { echo "$out" >&2; fail "verify-enheden fejlede ikke med »$3« på $1 ($2)"; }; }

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
# Fixturens ejerforhold (opdigtede): id, periode, de fem felter (- = NULL), rolle og erhvervelsesmåde.
R1=-57701; R2=-57702; R3=-57703; RIDS="$R3,$R2,$R1"
felter() { a "$1" "SELECT string_agg(concat_ws('|', r.id, r.rolle, coalesce(r.periode_raw,'-'), coalesce(r.start_min::text,'-'),
    coalesce(r.start_max::text,'-'), coalesce(r.end_min::text,'-'), coalesce(r.end_max::text,'-'), coalesce(r.period_type,'-'),
    coalesce(r.erhvervelsesmaade,'-')), ' ' ORDER BY r.id DESC) FROM public.relation r WHERE r.id IN ($RIDS)"; }
# Data og log som ét fingeraftryk: alle relationer (hele rækken), antal ændringssæt og -events.
data_aftryk() { a "$1" "SELECT md5(coalesce(string_agg(to_jsonb(r)::text, '|' ORDER BY r.id),''))
    || ' sæt=' || (SELECT count(*) FROM public.change_set) || ' events=' || (SELECT count(*) FROM public.change_event)
  FROM public.relation r"; }
log_antal() { a "$1" "SELECT (SELECT count(*) FROM public.change_set) || '/' || (SELECT count(*) FROM public.change_event)"; }

# 1) Frisk reference.
build_start "$dbf"; q "$dbf" -f schema.sql; q "$dbf" -f db-rls.sql
kat "$dbf" "$tmp/kat-fresh.txt"
unit "$dbf" "frisk"
# Fixturens ulæste tekst er ulæst ifølge læseren (ellers prøver testen ikke klasse X).
[ "$(a "$dbf" "SELECT status FROM private.laes_periode('ca. 1750')")" = "ulaest" ] || fail "»ca. 1750« er ikke ulæst"

# 2) Prod-formet base med fixtur og to sæt fra før blokken.
build_prod "$dbp"
[ "$(a "$dbp" "SELECT count(*) FROM pg_trigger WHERE tgname = 'trg_relation_periode'")" = 0 ] \
  || fail "basen $base har allerede trg_relation_periode"
[ "$(a "$dbp" "SELECT coalesce(array_to_string(skip_cols, ','), 'NULL') FROM public.version_pk_registry WHERE tabel = 'relation'")" = "" ] \
  || fail "basen $base har skip_cols for relation: $(a "$dbp" "SELECT skip_cols FROM public.version_pk_registry WHERE tabel = 'relation'")"
cat > "$tmp/fixtur.sql" <<'SQL'
BEGIN;
\i tests/sql/fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO public.source(id, slags, titel) VALUES (-57701, 'bog', '__t4kp_kilde__');
INSERT INTO public.estate(id, navn, slags) VALUES (-57701, '__t4kp_gaard_a__', 'gård'), (-57702, '__t4kp_gaard_b__', 'gård');
INSERT INTO public.person(id) VALUES (-57701);
-- Importerede ejerforhold (som loaderen: relation, én uforanderlig påstand, én citation, én afklaret konklusion).
DO $f$
DECLARE r record; v_ass bigint;
BEGIN
  FOR r IN SELECT * FROM (VALUES (-57701::bigint, -57701::bigint, '1700-1720'), (-57702, -57702, '1730-†'),
                                 (-57703, -57701, 'ca. 1750')) v(rel, est, per) LOOP
    INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw, erhvervelsesmaade)
      VALUES (r.rel, 'person', -57701, 'estate', r.est, 'ejer', r.per, 'født/arvet');
    INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst, date_raw, uforanderlig)
      VALUES ('relation', r.rel, 'ejer', r.per, true) RETURNING id INTO v_ass;
    INSERT INTO public.citation(assertion_id, source_id, side, citat_tekst, kvalitet)
      VALUES (v_ass, -57701, '7', '__t4kp_citat__', 'primær');
    INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
      VALUES ('relation', r.rel, v_ass, 'afklaret', 'Import', current_date);
  END LOOP;
END
$f$;
COMMIT;
SQL
env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$tmp/fixtur.sql" >/dev/null 2>"$tmp/fixtur.err" \
  || { cat "$tmp/fixtur.err" >&2; fail "fixturen fejlede"; }
log0=$(log_antal "$dbp")
out=$(som_red "$dbp" "SELECT public.red_ret_ejerforhold($R2, 'ejer', '1730-1740');") \
  || { echo "$out" >&2; fail "red_ret_ejerforhold før blokken fejlede"; }
out=$(som_red "$dbp" "SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[$RIDS]::bigint[]);") \
  || { echo "$out" >&2; fail "red_nulstil_erhvervelsesmaade før blokken fejlede"; }
[ "$out" = 3 ] || fail "red_nulstil_erhvervelsesmaade før blokken ændrede $out rækker, ventede 3"
CS_RET=$(a "$dbp" "SELECT string_agg(id::text, ',') FROM public.change_set WHERE operation = 'red_ret_ejerforhold'")
CS_NUL=$(a "$dbp" "SELECT string_agg(id::text, ',') FROM public.change_set WHERE operation = 'red_nulstil_erhvervelsesmaade'")
[[ "$CS_RET" =~ ^[0-9]+$ && "$CS_NUL" =~ ^[0-9]+$ ]] || fail "ventede præcis ét sæt af hver slags (ret: $CS_RET, nulstil: $CS_NUL)"
FOER_BLOK="$R1|ejer|1700-1720|-|-|-|-|-|- $R2|ejer|1730-1740|-|-|-|-|-|- $R3|ejer|ca. 1750|-|-|-|-|-|-"
[ "$(felter "$dbp")" = "$FOER_BLOK" ] || fail "fixturen før blokken: $(felter "$dbp") (ventede $FOER_BLOK)"
# Sættene har gammel form: deres relation-events bærer de fem felter (skip_cols var tom).
GAMMEL_FORM=$(a "$dbp" "SELECT count(*) FILTER (WHERE change_set_id = $CS_RET) || '/' || count(*) FILTER (WHERE change_set_id = $CS_NUL)
  FROM public.change_event WHERE tabel = 'relation' AND op = 'UPDATE'
   AND foer ?& ARRAY['start_min','start_max','end_min','end_max','period_type']
   AND efter ?& ARRAY['start_min','start_max','end_min','end_max','period_type']")
[ "$GAMMEL_FORM" = "1/3" ] || fail "sættene fra før blokken har ikke gammel form (relation-events med felterne: $GAMMEL_FORM, ventede 1/3)"
unit_roed "$dbp" "basen $base uden blokken" \
  "FEJL: $ENHED — private.laes_periode(text) eller private.relation_periode_laes() mangler"
log1=$(log_antal "$dbp")
[ "$log1" != "$log0" ] || fail "writerne før blokken loggede intet"

# 3) Deploy-transaktionen, derefter én gang til.
out=$(deploy "$dbp") || { echo "$out" >&2; fail "deploy-transaktionen fejlede"; }
unit "$dbp" "efter blokken"
kat "$dbp" "$tmp/kat-efter.txt"
paritet "$tmp/kat-efter.txt" "kataloget efter blokken ≠ frisk schema.sql"
EFTER_BLOK="$R1|ejer|1700-1720|1700-01-01|1700-12-31|1720-01-01|1720-12-31|closed|- $R2|ejer|1730-1740|1730-01-01|1730-12-31|1740-01-01|1740-12-31|closed|- $R3|ejer|ca. 1750|-|-|-|-|-|-"
[ "$(felter "$dbp")" = "$EFTER_BLOK" ] || fail "felterne efter blokken: $(felter "$dbp") (ventede $EFTER_BLOK)"
[ "$(log_antal "$dbp")" = "$log1" ] || fail "engangsberegningen loggede ($log1 → $(log_antal "$dbp"))"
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
out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$dbp" -f tests/sql/test-kort-perioder.sql 2>&1) \
  || { echo "$out" >&2; fail "test-kort-perioder.sql fejlede på den opgraderede base"; }
grep -q '^OK test-kort-perioder$' <<<"$out" || { echo "$out" >&2; fail "test-kort-perioder.sql nåede ikke sin OK-linje"; }
[ "$(data_aftryk "$dbp")" = "$aftryk1" ] || fail "test-kort-perioder.sql efterlod data ($aftryk1 → $(data_aftryk "$dbp"))"

# 4) Fortryd uden force af de to sæt fra før blokken, i omvendt rækkefølge.
for cs in "$CS_NUL" "$CS_RET"; do
  out=$(som_red "$dbp" "SELECT public.red_fortryd_change_set($cs);") \
    || { echo "$out" >&2; fail "fortryd af sæt $cs (fra før blokken) uden force fejlede"; }
  grep -q '"divergenser": 0[,}]' <<<"$out" || { echo "$out" >&2; fail "fortryd af sæt $cs gav divergenser: $out"; }
  echo "fortryd af sæt $cs: $out"
done
FORTRUDT="$R1|ejer|1700-1720|1700-01-01|1700-12-31|1720-01-01|1720-12-31|closed|født/arvet $R2|ejer|1730-†|1730-01-01|1730-12-31|-|-|until_event|født/arvet $R3|ejer|ca. 1750|-|-|-|-|-|født/arvet"
[ "$(felter "$dbp")" = "$FORTRUDT" ] || fail "efter fortrydelserne: $(felter "$dbp") (ventede $FORTRUDT)"
unit "$dbp" "efter fortrydelserne"

# 5) Mutationer, rullet tilbage: enheden rød med sine præcise tekster, grøn bagefter.
unit_roed "$dbp" "forkert start_min på et ejerforhold" \
  "FEJL: $ENHED — 1 ejerforhold har felter, der ikke er læsningen af periode_raw (fx relation $R1)" \
  "ALTER TABLE public.relation DISABLE TRIGGER trg_relation_periode;
   UPDATE public.relation SET start_min = '1699-01-01' WHERE id = $R1;
   ALTER TABLE public.relation ENABLE TRIGGER trg_relation_periode;"
unit_roed "$dbp" "felter på en relation uden for ejerforhold" \
  "FEJL: $ENHED — 1 relationer uden for ejerforhold har start_*/end_*/period_type sat (fx relation -57799); felterne er skip_cols på hele relation og ville ikke blive versioneret — afgør designet før en ny rolle får perioder" \
  "INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw, start_min, period_type)
     VALUES (-57799, 'person', -57701, 'estate', -57701, 'beboer', '1700', '1700-01-01', 'floruit');"
unit "$dbp" "efter mutationerne (rullet tilbage)"
[ "$(felter "$dbp")" = "$FORTRUDT" ] || fail "mutationerne blev ikke rullet tilbage: $(felter "$dbp")"

# 6) Hele den aktuelle db-migrations.sql to gange oven på (som CI's migrationssti), så db-rls.sql.
for f in db-migrations.sql db-migrations.sql db-rls.sql; do
  out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$dbp" -f "$f" 2>&1 >/dev/null) \
    || { echo "$out" | tail -5 >&2; fail "$f fejlede på den opgraderede base"; }
done
unit "$dbp" "efter hele migrationen to gange"
kat "$dbp" "$tmp/kat-efter3.txt"
paritet "$tmp/kat-efter3.txt" "kataloget efter hele migrationen to gange ≠ frisk schema.sql"
[ "$(felter "$dbp")" = "$FORTRUDT" ] || fail "felterne efter hele migrationen: $(felter "$dbp") (ventede $FORTRUDT)"

# 7) Fuld db-verify på en ens opgraderet base.
build_prod "$dbv"
out=$(deploy "$dbv") || { echo "$out" >&2; fail "deploy på verify-basen fejlede"; }
PGDATABASE="$dbv" env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1 \
  || { tail -20 "$tmp/verify.log" >&2; fail "fuld db-verify fejlede på den opgraderede base"; }
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"
grep -q "NOTICE:  OK: $ENHED — " "$tmp/verify.log" || fail "fuld db-verify kørte ikke enheden $ENHED"

for d in "$dbf" "$dbp" "$dbv"; do dropdb "$d"; done
echo KORT_PERIODER_UPGRADE_OK
