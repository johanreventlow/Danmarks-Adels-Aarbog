#!/usr/bin/env bash
# Blokken tillaeg-l3 (#883, skriveren til godser og embeder, opgave 1). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-l3.sh <databasenavn>
# 1) Verify-enheden og tests/sql/test-tillaeg-l3.sql er grønne på en frisk base. 2) Fjernes ét krav, er prøven rød netop dér og verify-enheden rød
#    (<databasenavn>_m). 3) Hele db-migrations.sql kører to gange oven på den friske base, hvor de nye regler findes, og giver den samme base igen.
# Baserne bevares til inspektion. Opgraderingen fra prods SQL prøves i tests/sql/test-tillaeg-l3-upgrade.sh.
set -euo pipefail
name=${1:?databasenavn}
fail() { echo "TILLAEG_L3_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,44}$ ]] || fail "ugyldigt databasenavn: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$name" "$@"; }
awk '$0 == "-- BEGIN-VERIFY tillaeg-l3" {p=1} p {print} $0 == "-- END-VERIFY tillaeg-l3" {p=0}' db-verify.sql > "$tmp/enhed.sql"
grep -qx -- '-- END-VERIFY tillaeg-l3' "$tmp/enhed.sql" || fail "verify-enheden mangler i db-verify.sql"
groen() { q -f "$tmp/enhed.sql" > "$tmp/enhed.log" 2>&1 || { tail -3 "$tmp/enhed.log" >&2; fail "verify-enheden er rød $1"; }; }
proeve() { q -f tests/sql/test-tillaeg-l3.sql > "$tmp/proeve.log" 2>&1 && grep -qx 'OK tillaeg-l3 (7)' "$tmp/proeve.log" || { tail -8 "$tmp/proeve.log" >&2; fail "prøven er rød $1"; }; }

createdb "$name"
# Biografikontrakten skal være version 2, som i prod: fixturen udgiver en biografi.
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql \
  -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "basen kunne ikke bygges"; }
groen "på en frisk base"; proeve "på en frisk base"
echo "OK 1 verify-enheden og prøven er grønne på en frisk base"

# 2) Ét krav ad gangen tages ud, og prøven skal blive rød netop dér. Stykket skal stå præcis én gang i funktionen, ellers beviser prøven intet.
m="${name}_m"
createdb -T "$name" "$m"
mq() { psql -X -q -v ON_ERROR_STOP=1 -d "$m" "$@"; }
antal=0
roed() {  # <ventet fejl> <hvad>
  local out
  if out=$(mq -f tests/sql/test-tillaeg-l3.sql 2>&1); then fail "prøven er grøn uden: $2"; fi
  grep -qxE "psql:.*ERROR:  TILLAEG_L3_FAILED: $1" <<<"$out" || { tail -5 <<<"$out" >&2; fail "fejlede af en anden grund uden: $2"; }
  if mq -f "$tmp/enhed.sql" > /dev/null 2>&1; then fail "verify-enheden er grøn uden: $2"; fi
  antal=$((antal + 1))
}
muter() {  # <funktion> <stykke> <erstatning> <ventet fejl>
  mq -At -c "SELECT pg_get_functiondef('$1'::regprocedure)" > "$tmp/foer.sql"
  mq -v sig="$1" -v fra="$2" -v til="$3" <<<"SELECT CASE WHEN length(d)-length(replace(d,:'fra',''))=length(:'fra') THEN replace(d,:'fra',:'til') ELSE 'SELECT 1/0' END
    FROM pg_get_functiondef(:'sig'::regprocedure) d \\gexec" > "$tmp/muter.log" 2>&1 || { tail -3 "$tmp/muter.log" >&2; fail "stykket står ikke præcis én gang i $1: $2"; }
  roed "$4" "$2"
  mq -f "$tmp/foer.sql"
}
b='private.relation_binding_ok(uuid)'
muter "$b" "v_cur.id IS DISTINCT FROM v_fortolkning" false "binding: en gammel forslagsversion"
muter "$b" "v_cur.status IS DISTINCT FROM 'accepted'" false "binding: et forslag, der ikke er accepteret"
muter "$b" "(v_cur.predicate=v_praedikat AND v_cur.interpretation_kind=v_slags) IS NOT TRUE" false "binding: et andet prædikat"
muter "$b" "v_tekst IS NULL" false "binding: et forslag uden et eneste ord"
muter "$b" "strpos(v_cur.value::text,'█')>0" false "binding: dækket tekst kun i hændelsens normaliserede form"
muter "$b" "v_a.target_type IS DISTINCT FROM 'relation'" false "samme id: kun den rigtige regel binder"
muter "$b" "v_a.date_min IS NOT NULL OR " "" "binding: en datogrænse, fra"
muter "$b" " OR v_a.date_max IS NOT NULL" "" "binding: en datogrænse, til"
muter "$b" "v_a.objekt_type IS NOT NULL OR v_a.objekt_id IS NOT NULL" false "binding: påstanden peger på noget"
muter "$b" "strpos(concat(v_a.vaerdi_tekst,v_a.date_raw),'█')>0" false "binding: dækket rolle, og summen passer"
muter "$b" "v_maalart IS DISTINCT FROM (CASE v_form WHEN 'forhold_gods' THEN 'estate' ELSE 'organisation' END)" false "binding: forkert målart for et embede"
muter "$b" "v_subjekttype IS DISTINCT FROM 'person'" false "binding: forholdet er ikke en persons"
muter "$b" " AND i.canonical_person_id=v_person" "" "binding: forkert person"
muter "$b" "NOT v_ev ?& ARRAY['operation','batch_id','maal_id','rolle','periode','naevnt_som']" false "evidence: uden operation"
muter "$b" "(v_ev - ARRAY['operation','batch_id','maal_id','rolle','periode','naevnt_som'])<>'{}'" false "evidence: en ukendt nøgle"
muter "$b" "v_ev->'operation'<>'\"tillaeg\"'" false "evidence: en anden operation"
muter "$b" "(jsonb_typeof(v_ev->'batch_id')='string' AND v_ev->>'batch_id' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\$') IS NOT TRUE" false "evidence: batch_id er ikke en uuid"
muter "$b" "(jsonb_typeof(v_ev->'maal_id')='number' AND v_ev->>'maal_id' ~ '^-?[0-9]{1,18}\$') IS NOT TRUE" false "evidence: maal_id null"
muter "$b" "jsonb_typeof(v_ev->'naevnt_som')<>'boolean'" false "evidence: naevnt_som null"
muter "$b" "v_a.date_qualifier IS DISTINCT FROM (CASE WHEN v_ev->'naevnt_som'='true' THEN 'floruit' END)" false "binding: »nævnt som« uden at bindingen siger det"
muter "$b" "IF v_ev->'naevnt_som'='true' THEN RETURN false; END IF;" "" "evidence: »nævnt som« på et gods"
muter "$b" "(v_a.vaerdi_tekst IN ('ejer','medejer','panthaver','forpagter','lejer')) IS NOT TRUE" false "evidence: et ord, der ikke er en ejerrolle"
muter "$b" "v_ev->'rolle'<>jsonb_build_object('kode',v_a.vaerdi_tekst)" false "binding: en anden ejerrolle"
muter "$b" "NOT private.forhold_felt_ok(v_ev->'rolle',v_tekst,v_a.vaerdi_tekst)" false "binding: en anden rolle"
muter "$b" "RETURN v_a.date_raw IS NULL" "RETURN true" "binding: en periode, bindingen ikke har"
muter "$b" "RETURN private.forhold_felt_ok(v_ev->'periode',v_tekst,v_a.date_raw)" "RETURN true" "binding: en anden periode"
f='private.forhold_felt_ok(jsonb,text,text)'
muter "$f" " OR private.tillaeg_har_ordtegn(p_vaerdi) IS NOT TRUE" "" "evidence: sum af en tom rolle"
muter "$f" "p_felt=jsonb_build_object('sha256',encode(sha256(convert_to(p_vaerdi,'UTF8')),'hex'))" true "binding: en anden læst rolle"
muter "$f" "(p_felt - ARRAY['char_from','char_to'])<>'{}'" false "evidence: en ukendt nøgle ved positionerne"
muter "$f" "jsonb_typeof(p_felt->'char_from')='number' AND " "" "evidence: positioner som tekst \(start\)"
muter "$f" "jsonb_typeof(p_felt->'char_to')='number' AND " "" "evidence: positioner som tekst \(slut\)"
muter "$f" "WHEN raise_exception THEN" "WHEN division_by_zero THEN" "binding: en anden tekst i forslaget"
muter "$f" "private.tillaeg_udsnit(p_tekst,(p_felt->>'char_from')::integer,(p_felt->>'char_to')::integer)" \
  "substr(p_tekst,(p_felt->>'char_from')::integer+1,greatest((p_felt->>'char_to')::integer-(p_felt->>'char_from')::integer,0))" "evidence: midt i et ord"
muter 'private.forhold_tekst(text,jsonb)' "strpos(v_tekst,'█')>0 OR " "" "teksten: dækket tekst"
muter 'private.forhold_tekst(text,jsonb)' " OR NOT private.tillaeg_har_ordtegn(v_tekst)" "" "teksten: kun tegnsætning"
muter 'private.assertion_binding_current(uuid)' " OR private.relation_binding_ok(p_promotion_id)" "" "rigtige ord binder: embede"
v='private.validate_interpretation_promotion_items(jsonb,boolean)'
muter "$v" "assertion.target_type=CASE WHEN rule.rule_mode='structural_relation' THEN 'relation' ELSE 'fact' END" "assertion.target_type IN ('fact','relation')" "validator: en faktumpåstand for et embede"
muter "$v" "private.forhold_tekst(checked.interpretation_kind,checked.value) IS NULL" false "validator: forslaget er et tal"
muter "$v" "checked.maalart IS DISTINCT FROM CASE checked.value_kind WHEN 'forhold_gods' THEN 'estate' ELSE 'organisation' END" false "validator: forkert målart for et embede"
muter 'private.preview_interpretation_promotions(jsonb,boolean)' "WHEN r.rule_mode='structural_relation' THEN" "WHEN false THEN" "batchvejen afviser formen"
t='private.validate_interpretation_promotion_rule_predicate()'
muter "$t" "NEW.rule_mode='structural_relation'" false "triggeren: en egenskab med tekst"
muter "$t" "pr.interpretation_kind=NEW.interpretation_kind" true "triggeren: en egenskab som hændelse"
a='private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)'
muter "$a" "p_rule_mode='structural_relation'" false "add_interpretation_promotion_rule_version: en egenskab med tekst"
muter "$a" "pr.interpretation_kind=p_interpretation_kind" true "add_interpretation_promotion_rule_version: en egenskab som hændelse"
# CHECK'en til sidst; basen bruges ikke mere.
mq <<<"SELECT CASE WHEN d<>n THEN 'ALTER TABLE private.interpretation_promotion_rule DROP CONSTRAINT interpretation_promotion_rule_mode_check, ADD CONSTRAINT interpretation_promotion_rule_mode_check '||n ELSE 'SELECT 1/0' END
  FROM (SELECT pg_get_constraintdef(oid) AS d,replace(pg_get_constraintdef(oid),'(expected_fact_type IS NULL) AND (value_kind = ANY','(value_kind = ANY') AS n
          FROM pg_constraint WHERE conname='interpretation_promotion_rule_mode_check') x \\gexec"
roed "CHECK: et forhold med faktatype" "CHECK'ens krav om ingen faktatype"
echo "OK 2 prøven er rød på det rigtige sted for hvert af $antal fjernede krav, og verify-enheden er rød hver gang"

# 3) Ældre blokke genskaber ældre kroppe undervejs; den sidste blok skal stille dem tilbage, og ingen af de ældre må støde på de nye regelrækker.
katalog() {
  q -At -f tests/sql/inspect-catalog-parity.sql > "$tmp/$1.kat"
  q -At -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule r ORDER BY rule_key,rule_version" \
    -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule_line r ORDER BY rule_key" \
    -c "SELECT tgrelid::regclass||' '||tgname||' '||tgenabled::text FROM pg_trigger WHERE NOT tgisinternal ORDER BY 1" > "$tmp/$1.raekker"
}
for koersel in 1 2; do
  q -f db-migrations.sql > "$tmp/mig.log" 2>&1 || { grep -m5 -E 'ERROR|FEJL' "$tmp/mig.log" >&2; fail "db-migrations.sql fejlede, kørsel $koersel"; }
  q -f db-rls.sql > "$tmp/rls.log" 2>&1 || { tail -5 "$tmp/rls.log" >&2; fail "db-rls.sql fejlede, kørsel $koersel"; }
  groen "efter db-migrations.sql, kørsel $koersel"; proeve "efter db-migrations.sql, kørsel $koersel"
  katalog "mig$koersel"
done
diff "$tmp/mig1.raekker" "$tmp/mig2.raekker" >&2 && diff "$tmp/mig1.kat" "$tmp/mig2.kat" >&2 || fail "anden kørsel af db-migrations.sql ændrer noget"
echo "OK 3 db-migrations.sql kører to gange oven på de nye regler, og prøven er stadig grøn"
echo "OK test-tillaeg-l3"
