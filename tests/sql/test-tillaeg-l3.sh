#!/usr/bin/env bash
# Blokken tillaeg-l3 (#883, skriveren til godser og embeder, opgave 1-3). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-l3.sh <databasenavn> [regler|trin]
# »regler« er 1-3, »trin« er 4-5; uden kører alt. CI har de to dele som hvert sit trin, for samlet tager de omkring ti minutter.
# 1) Verify-enheden og tests/sql/test-tillaeg-l3.sql er grønne på en frisk base. 2) Fjernes ét krav, er prøven rød netop dér og verify-enheden rød
#    (<databasenavn>_m). 3) Hele db-migrations.sql kører to gange oven på den friske base, hvor de nye regler findes, og giver den samme base igen.
# 4) Trinnene: gruppen l3 i tests/sql/test-tillaeg-kerne.sql (import-kontrol/tillaeg-l3-skriver.sql) på sin egen base, <databasenavn>_s. 5) Fjernes
#    én vagt i trinnene eller i godkendelsen, er gruppen rød netop dér (<databasenavn>_v, som laves forfra hver gang).
# Baserne bevares til inspektion. Afslutningen, fristen, fortrydelsen og godsernes lås prøves i test-tillaeg-l3-afslut.sh, opgraderingen fra prods SQL i test-tillaeg-l3-upgrade.sh.
set -euo pipefail
name=${1:?databasenavn}; del=${2:-alt}
fail() { echo "TILLAEG_L3_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,44}$ ]] || fail "ugyldigt databasenavn: $name"
[[ "$del" =~ ^(alt|regler|trin)$ ]] || fail "ukendt del: $del"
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
proeve() { q -f tests/sql/test-tillaeg-l3.sql > "$tmp/proeve.log" 2>&1 && grep -qx 'OK tillaeg-l3 (8)' "$tmp/proeve.log" || { tail -8 "$tmp/proeve.log" >&2; fail "prøven er rød $1"; }; }

if [ "$del" != trin ]; then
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
n='private.tillaeg_maal_navneform(text)'
muter "$n" "normalize(translate(p_navn,c_blank||c_usynlig,repeat(' ',length(c_blank))),NFC)" "translate(p_navn,c_blank||c_usynlig,repeat(' ',length(c_blank)))" "navneform nr. 10"
muter "$n" "||c_usynlig" "" "navneform nr. 8"
muter "$n" "chr(8203)||" "" "navneform nr. 15"
muter "$n" "chr(8288)||" "" "navneform nr. 16"
muter "$n" "||'()'" "" "navneform nr. 5"
muter "$n" "lower(" "(" "navneform nr. 1"
muter "$n" "' +'" "'~'" "navneform nr. 5"
muter 'private.tillaeg_maal_noegle(text,text)' "p_art||':'||" "" "nøglen på et nyt mål"
n='private.tillaeg_kort_tekst_ok(text)'
muter "$n" "length(p_tekst)<=200 AND " "" "skrives: længden"
muter "$n" "private.tillaeg_har_ordtegn(p_tekst) AND " "" "skrives: "
muter "$n" "p_tekst=normalize(p_tekst,NFC)" true "skrives: A.sgård"
muter "$n" "^ | \$|  |[" "[" "skrives:  Prøvelund"
muter "$n" "\\0001-\\001F" "" "skrives: tegn 1"
muter "$n" "\\007F-\\00A0" "" "skrives: tegn 127"
muter "$n" "\\00AD" "" "skrives: tegn 173"
muter "$n" "\\1680" "" "skrives: tegn 5760"
muter "$n" "\\2000-\\200F" "" "skrives: tegn 8194"
muter "$n" "\\2028-\\202F" "" "skrives: tegn 8232"
muter "$n" "\\205F-\\206F" "" "skrives: tegn 8287"
muter "$n" "\\205F-\\206F" "\\205F" "skrives: tegn 8288"
muter "$n" "\\2588" "" "skrives: Prøvel██"
muter "$n" "\\3000" "" "skrives: tegn 12288"
muter "$n" "\\FEFF" "" "skrives: tegn 65279"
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

fi
[ "$del" != regler ] || { echo "OK test-tillaeg-l3 regler"; exit 0; }

# 4) Fixturen til trinnene committes, så den får sin egen base. _u er den samme base før fixturen; hver mutation begynder dér.
s="${name}_s"; u="${name}_u"; v="${name}_v"
createdb "$u"
psql -X -q -v ON_ERROR_STOP=1 -d "$u" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql > "$tmp/byg-u.log" 2>&1 \
  || { tail -5 "$tmp/byg-u.log" >&2; fail "basen til trinnene kunne ikke bygges"; }
createdb -T "$u" "$s"
skriver() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" -v gruppe=l3 -f tests/sql/test-tillaeg-kerne.sql > "$tmp/skriver.log" 2>&1; }
skriver "$s" && grep -qx 'OK tillaeg-kerne: l3 (1)' "$tmp/skriver.log" || { tail -12 "$tmp/skriver.log" >&2; fail "gruppen l3 er rød"; }
for g in l3_nyt_maal l3_samtidig l3_forhold; do grep -qx "OK $g" "$tmp/skriver.log" || fail "gruppen l3 kørte ikke $g"; done
echo "OK 4 trinnene: afvisninger, navnet findes og to forbindelser"

# 5) Som i 2, men gennem en udgivelse. Basen er scriptets egen og laves forfra hver gang, fordi fixturen gemmes.
antal=0
vagt() {  # <funktion> <stykke> <erstatning> <ventet fejl>
  dropdb --if-exists "$v" 2> /dev/null; createdb -T "$u" "$v"
  psql -X -q -v ON_ERROR_STOP=1 -d "$v" -v sig="$1" -v fra="$2" -v til="$3" <<<"SELECT CASE WHEN length(d)-length(replace(d,:'fra',''))=length(:'fra') THEN replace(d,:'fra',:'til') ELSE 'SELECT 1/0' END
    FROM pg_get_functiondef(:'sig'::regprocedure) d \\gexec" > "$tmp/muter.log" 2>&1 || { tail -3 "$tmp/muter.log" >&2; fail "stykket står ikke præcis én gang i $1: $2"; }
  if skriver "$v"; then fail "gruppen l3 er grøn uden: $2"; fi
  grep -qE "ERROR:  TILLAEG_KERNE_FAILED: $4" "$tmp/skriver.log" || { tail -5 "$tmp/skriver.log" >&2; fail "fejlede af en anden grund uden: $2"; }
  if psql -X -q -v ON_ERROR_STOP=1 -d "$v" -f "$tmp/enhed.sql" > /dev/null 2>&1; then fail "verify-enheden er grøn uden: $2"; fi
  antal=$((antal + 1))
}
t='private.tillaeg_trin_nyt_maal(private.creation_import,private.reimport_batch,text,jsonb)'
vagt "$t" "  PERFORM private.tillaeg_bevis(p_import.id,'udgiv');" "" "nyt_maal kræver låsebevis"
vagt "$t" "p_payload-ARRAY['art','navn'] IS DISTINCT FROM '{}'" false "formen: .*slags"
vagt "$t" "(p_payload->>'art' IN ('gods','organisation')) IS NOT TRUE" false "formen: .\"navn\":\"Kvasteborg"
vagt "$t" "jsonb_typeof(p_payload->'navn') IS DISTINCT FROM 'string'" false 'formen: .*"navn":7'
vagt "$t" "NOT private.tillaeg_kort_tekst_ok(v_navn)" false 'formen: .*"navn":""'
vagt "$t" "p_noegle IS DISTINCT FROM private.tillaeg_maal_noegle(p_payload->>'art',v_navn)" false "nøglen er en anden sum"
vagt "$t" "IF v_nye IS NULL THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;" "" "før godkendelsen"
vagt "$t" "NOT p_noegle=ANY(v_nye)" false "ikke på listen"
vagt "$t" "private.tillaeg_maal_navneform(e.navn)=v_form" "e.navn=v_navn" "findes: PRØVELUND"
vagt "$t" "private.tillaeg_maal_navneform(o.navn)=v_form" "o.navn=v_navn" "findes: KVISTEAMTET"
g='private.tillaeg_trin_godkendelse(private.creation_import,private.reimport_batch,text,jsonb)'
vagt "$g" "jsonb_typeof(p_payload->'nye_maal')<>'array'" false "godkendelsens liste: null"
vagt "$g" "jsonb_typeof(m)<>'string' OR m#>>'{}' !~ '^[0-9a-f]{64}\$'" false "godkendelsens liste: \\[\"Kvasteborg"
vagt "$g" "SELECT count(*)<>count(DISTINCT m) FROM" "SELECT false FROM" "godkendelsens liste: \\[\"aaaa"
vagt 'private.tillaeg_nye_maal(uuid)' "AND g.payload_sha256=private.reimport_canonical_json_sha256(a.authorized_elements->e.element_id)" "" "listen gælder ikke med en anden sum"
f='private.tillaeg_forhold_felt(jsonb,text)'
vagt "$f" "jsonb_typeof(p_felt) IS DISTINCT FROM 'object'" false "formen: rollen null"
vagt "$f" "p_felt-'tekst'::text<>'{}'" false "formen: rollen med både sted og tekst"
vagt "$f" "jsonb_typeof(p_felt->'tekst')<>'string'" false "formen: en læst periode som tal"
vagt "$f" "NOT private.tillaeg_kort_tekst_ok(v)" false "formen: en tom læst rolle"
vagt "$f" "RAISE EXCEPTION 'TILLAEG_LAEST_STAAR_I_TEKSTEN';" "NULL;" "læst, men står i teksten: embede rolle Oberst"
vagt "$f" "v_o:=lower(v COLLATE \"und-x-icu\");" "v_o:=v;" "læst, men står i teksten: embede rolle Oberst"
vagt "$f" "EXIT WHEN v_naeste=0;" "EXIT WHEN v_naeste=0 OR v_fra>0;" "læst, men står i teksten anden gang"
vagt "$f" "p_felt-ARRAY['char_from','char_to']<>'{}'" false "formen: citatet har et felt for meget"
vagt "$f" "IF v ~ U&'^[\\0009-\\000D \\00A0]|[\\0009-\\000D \\00A0]\$' THEN" "IF false THEN" "udsnittet: citat .\"char_from\":6,\"char_to\":18"
t='private.tillaeg_trin_forhold(private.creation_import,private.reimport_batch,text,jsonb)'
vagt "$t" "private.tillaeg_bevis(p_import.id,'udgiv')" "(SELECT x FROM private.tillaeg_udgivelse x LIMIT 1)" "forhold kræver låsebevis"
vagt "$t" "p_payload-ARRAY['person_id','rule','forhold'] IS DISTINCT FROM '{}'" false "formen: et felt for meget"
vagt "$t" "(jsonb_typeof(p_payload->'person_id')='number' AND p_payload->>'person_id' ~ '^-?[0-9]{1,18}\$') IS NOT TRUE" false "formen: uden person"
vagt "$t" "jsonb_typeof(p_payload->'rule') IS DISTINCT FROM 'string'" false "formen: reglen null"
vagt "$t" "jsonb_typeof(p_payload->'forhold') IS DISTINCT FROM 'array'" false "formen: uden liste"
vagt "$t" "jsonb_array_length(p_payload->'forhold') NOT BETWEEN 1 AND 5" false "formen: listen tom"
vagt "$t" "NOT BETWEEN 1 AND 5" "NOT BETWEEN 1 AND 6" "formen: seks led"
vagt "$t" "IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_GODKENDELSE_FOERST'; END IF;" "" "før godkendelsen"
vagt "$t" "OR NOT EXISTS (SELECT 1 FROM private.tillaeg_forslag(p_import.source_id,v_ark.s3_batch_ids,v_forslag.interpretation_key) x WHERE x.id=v_forslag.id)" "" "accepteret af en anden"
vagt "$t" "(private.import_tillaeg_config(p_import.id)->'praedikater' ? v_forslag.predicate) IS NOT TRUE" false "et forslag af en art, importen ikke skriver"
vagt "$t" "(v_bevis.maal->'fortolkninger' ? p_noegle) IS NOT TRUE" false "uden for målets forslag"
vagt "$t" "v_grund='afvist' OR v_forslag.status='rejected'" false "et forslag med en grund"
vagt "$t" "v_grund IS NOT NULL OR " "" "accepteret, men med en anden grund"
vagt "$t" "strpos(v_forslag.value::text,'█')>0" false "dækket tekst"
vagt "$t" "AND private.assertion_binding_current(p.id))" "AND false)" "samme forslag to gange"
vagt "$t" "v_forslag.status IS DISTINCT FROM 'accepted'" "false" "accepten er taget tilbage"
vagt "$t" "c.begin_xid=v_bevis.xid))
       AND e.element_id='tillaeg:accept" "true))
       AND e.element_id='tillaeg:accept" "accepteret i en anden udgivelse"
vagt "$t" "c.begin_xid=v_bevis.xid))
         AND e.element_id='tillaeg:nyt" "true))
         AND e.element_id='tillaeg:nyt" "et nyt mål fra en anden udgivelse"
vagt "$t" "i.source_persona_id=v_forslag.source_persona_id" "true" "en anden person"
vagt "$t" "PERFORM private.tillaeg_person_ok(p_import.id,v_person);" "" "personen er uden for målet"
vagt "$t" "v_foer->'levende' IS DISTINCT FROM 'false'" "v_foer->'levende'='true'" "uvist, om personen lever"
vagt "$t" "v_foer->'levende' IS DISTINCT FROM 'false'" false "en nulevende"
vagt "$t" "cardinality(v_poster) IS DISTINCT FROM 1 OR EXISTS (" "EXISTS (SELECT 1 WHERE false) AND EXISTS (" "støtten er fra en anden post"
vagt "$t" "AND rule_mode='structural_relation'" "" "reglen skriver et faktum"
vagt "$t" "IF v_tekst IS NULL THEN RAISE EXCEPTION 'TILLAEG_FORHOLD_VAERDI'; END IF;" "" "et forslag, der er et tal"
vagt "$t" "IF v_side IS NULL THEN RAISE EXCEPTION 'TILLAEG_CITAT_TEKST'; END IF;" "" "uden støtte i bogen"
vagt "$t" "io.evidence_role='supporting' ORDER BY io.ordinal LIMIT 1" "true ORDER BY io.ordinal LIMIT 1" "embede: citatet er udsnittet"
vagt "$t" "ORDER BY io.ordinal LIMIT 1" "ORDER BY io.ordinal DESC LIMIT 1" "embede: citatet er udsnittet"
vagt "$t" "(f ?& ARRAY['maal','rolle','periode','naevnt_som','citat']) IS NOT TRUE" false "formen: leddet uden periode"
vagt "$t" "f-ARRAY['maal','rolle','periode','naevnt_som','citat'] IS DISTINCT FROM '{}'" false "formen: leddet har et felt for meget"
vagt "$t" "jsonb_typeof(f->'maal')<>'object'" false "formen: målet null"
vagt "$t" "jsonb_typeof(f->'naevnt_som')<>'boolean'" false "formen: »nævnt som« null"
vagt "$t" "(v_art='estate' AND f->'naevnt_som'='true')" false "formen: et gods kan ikke være »nævnt som«"
vagt "$t" "f->'citat' ? 'tekst'" false "formen: citatet som tekst"
vagt "$t" "AND e.payload#>>'{result_receipt,tabel}'=v_art" "" "et nyt mål af den anden art"
vagt "$t" "IF NOT FOUND THEN RAISE EXCEPTION 'TILLAEG_NYT_MAAL_MANGLER'; END IF;" "" "et nyt mål fra en anden udgivelse"
vagt "$t" "(f->'maal')-'ny'::text<>'{}'" false "formen: målet med to"
vagt "$t" "jsonb_build_array(v_maal)) IS NOT TRUE" "jsonb_build_array(v_maal)) IS NOT TRUE AND false" "målet står ikke i arket"
vagt "$t" "w.op='INSERT' AND w.pk" "false AND w.pk" "et mål fra et andet åbent tillæg: udgivet i går"
vagt "$t" "AND i.id<>p_import.id" "" "et mål, importen selv har oprettet"
vagt "$t" "AND i.status<>'fortrudt'" "" "et mål fra et andet åbent tillæg: fortrudt"
vagt "$t" "AND i.vindue_lukket_at IS NULL" "" "et mål fra et andet åbent tillæg: fristen er lukket"
vagt "$t" "AND (i.publiceret_at IS NULL OR i.publiceret_at+interval '14 days'>clock_timestamp())" "" "et mål fra et andet åbent tillæg: fristen er udløbet"
vagt "$t" "e.slags='ikke_gods'" false "»ikke et gods«"
vagt "$t" "r.rolle='sammenlagt_i'" false "et sammenlagt gods"
vagt "$t" "jsonb_typeof(f->'rolle')<>'object' OR (f->'rolle')-'kode'::text<>'{}'" false "formen: et gods har kun en kode som rolle"
vagt "$t" "(v_rolle=ANY(ARRAY['ejer','medejer','panthaver','forpagter','lejer'])) IS NOT TRUE" false "rollen på et gods: .\"kode\":\"Ejer"
vagt "$t" "lower(v_rolle)=ANY(ARRAY['afbildet'" "v_rolle=ANY(ARRAY['afbildet'" "systemets eget ord som embede: Sammenlagt_I"
vagt "$t" "v_laest.status='omvendt'" false "periode: 1731-1712"
vagt "$t" "(v_laest.status IS DISTINCT FROM 'laest' AND v_periode !~ '[0-9]{3,4}')" false "periode: samme Aar"
vagt "$t" "public._samme_som_gruppe(v_person) g" "(SELECT v_person AS pid) g" "findes: på dubletten"
vagt "$t" "private.tillaeg_maal_navneform(x.rolle)=private.tillaeg_maal_navneform(v_rolle)" "x.rolle=v_rolle" "findes: med små bogstaver"
vagt "$t" "coalesce(private.tillaeg_maal_navneform(regexp_replace(x.periode,c_streg,'-','g')),'')=coalesce(private.tillaeg_maal_navneform(regexp_replace(v_periode,c_streg,'-','g')),'')" \
  "private.tillaeg_maal_navneform(regexp_replace(x.periode,c_streg,'-','g'))=private.tillaeg_maal_navneform(regexp_replace(v_periode,c_streg,'-','g'))" "findes uden periode: ingen"
vagt "$t" "regexp_replace(x.periode,c_streg,'-','g')" "x.periode" "findes, ulæst periode skrevet ca. 1712–31"
vagt "$t" "regexp_replace(v_periode,c_streg,'-','g')" "v_periode" "findes, ulæst periode skrevet ca. 1712-31, og forslagets er »ca. 1712–31«"
vagt "$t" "v_laest.status='laest' AND EXISTS" "false AND EXISTS" "findes, periode skrevet '1712-1731'"
vagt "$t" "(l.start_min,l.start_max,l.end_min,l.end_max) IS NOT DISTINCT FROM (v_laest.start_min,v_laest.start_max,v_laest.end_min,v_laest.end_max)" true "findes: en anden periode"
vagt "$t" "SELECT r.rolle,r.periode_raw
                  UNION ALL " "" "findes uden periode: ingen"
vagt "$t" "FROM public.assertion a WHERE a.target_type='relation' AND a.target_id=r.id" "FROM public.assertion a WHERE false" "findes, men rettet til medejer"
vagt "$t" "coalesce(a.vaerdi_tekst,r.rolle)" "a.vaerdi_tekst" "findes, og påstanden har ingen rolle"
vagt "$t" "a.target_type='relation' AND " "" "en påstand på et faktum med forholdets id"
vagt "$t" "r.objekt_type=v_art AND r.objekt_id=v_maal" "r.objekt_id=v_maal" "samme id i den anden tabel"
vagt "$t" "IF v_valideret.eligible IS NOT TRUE OR (v_valideret.rule_key,v_valideret.rule_version) IS DISTINCT FROM (v_regel.rule_key,v_regel.rule_version) THEN" "IF false THEN" "validatoren siger nej"
vagt "$t" "IF private.assertion_binding_current(v_promotion) IS NOT TRUE THEN RAISE EXCEPTION 'TILLAEG_BINDING'; END IF;" "" "en trigger ændrer rolle"
vagt "$t" "RAISE EXCEPTION 'TILLAEG_PERSON_AENDRET';" "NULL;" "en trigger ændrer person"
echo "OK 5 gruppen l3 er rød på det rigtige sted for hver af $antal fjernede vagter, og verify-enheden er rød hver gang"
echo "OK test-tillaeg-l3"
