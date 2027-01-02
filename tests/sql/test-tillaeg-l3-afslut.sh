#!/usr/bin/env bash
# Godser og embeder (#883): afslutningen, fristen, fortrydelsen, redaktørens låse og »Slet helt« af en person med dem. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-l3-afslut.sh <databasenavn>
# 1) Gruppen l3_afslut i tests/sql/test-tillaeg-kerne.sql (import-kontrol/tillaeg-l3-afslut.sql) er grøn på <databasenavn>_s. 2) Fjernes ét krav i
#    afslutningen eller én lås i godsfunktionerne, er gruppen rød netop dér og verify-enheden rød (<databasenavn>_v, som laves forfra hver gang).
# 3) Gruppen l3_slet (import-kontrol/tillaeg-l3-sletning.sql) er grøn på <databasenavn>_d og rød, når de læste ord eller fortrydelsens kopier glemmes.
# Baserne bevares til inspektion. Trinnene selv prøves i tests/sql/test-tillaeg-l3.sh.
set -euo pipefail
name=${1:?databasenavn}
fail() { echo "TILLAEG_L3_AFSLUT_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,44}$ ]] || fail "ugyldigt databasenavn: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
awk '$0 == "-- BEGIN-VERIFY tillaeg-l3" {p=1} p {print} $0 == "-- END-VERIFY tillaeg-l3" {p=0}' db-verify.sql > "$tmp/enhed.sql"
grep -qx -- '-- END-VERIFY tillaeg-l3' "$tmp/enhed.sql" || fail "verify-enheden mangler i db-verify.sql"

s="${name}_s"; v="${name}_v"; d="${name}_d"
createdb "$name"
psql -X -q -v ON_ERROR_STOP=1 -d "$name" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql > "$tmp/byg.log" 2>&1 \
  || { tail -5 "$tmp/byg.log" >&2; fail "basen kunne ikke bygges"; }
psql -X -q -v ON_ERROR_STOP=1 -d "$name" -f "$tmp/enhed.sql" > /dev/null 2>&1 || fail "verify-enheden er rød på en frisk base"
createdb -T "$name" "$s"
gruppen() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" -v gruppe="${2:-l3_afslut}" -f tests/sql/test-tillaeg-kerne.sql > "$tmp/gruppe.log" 2>&1; }
gruppen "$s" && grep -qx 'OK tillaeg-kerne: l3_afslut (1)' "$tmp/gruppe.log" || { tail -12 "$tmp/gruppe.log" >&2; fail "gruppen l3_afslut er rød"; }
for g in l3_nye_maal l3_afslut l3_bygget_paa l3_fortryd l3_redaktoer l3_to_tillaeg l3_hastighed; do grep -qx "OK $g" "$tmp/gruppe.log" || fail "gruppen kørte ikke $g"; done
grep VARIGHED "$tmp/gruppe.log" | sed 's/.*VARIGHED/VARIGHED/'
echo "OK 1 udgivelse, afslutning, fortrydelse, ny udgivelse, fristen og to tillæg efter hinanden"

antal=0
muter() {  # <funktion> <stykke> <erstatning>
  dropdb --if-exists "$v" 2> /dev/null; createdb -T "$name" "$v"
  psql -X -q -v ON_ERROR_STOP=1 -d "$v" -v sig="$1" -v fra="$2" -v til="$3" <<<"SELECT CASE WHEN length(d)-length(replace(d,:'fra',''))=length(:'fra') THEN replace(d,:'fra',:'til') ELSE 'SELECT 1/0' END
    FROM pg_get_functiondef(:'sig'::regprocedure) d \\gexec" > "$tmp/muter.log" 2>&1 || { tail -3 "$tmp/muter.log" >&2; fail "stykket står ikke præcis én gang i $1: $2"; }
}
roed() {  # <stykke> <ventet fejl> [<gruppe>]
  if gruppen "$v" "${3:-l3_afslut}"; then fail "gruppen ${3:-l3_afslut} er grøn uden: $1"; fi
  grep -qE "ERROR:  TILLAEG_KERNE_FAILED: $2" "$tmp/gruppe.log" || { tail -5 "$tmp/gruppe.log" >&2; fail "fejlede af en anden grund uden: $1"; }
}
vagt() {  # <funktion> <stykke> <erstatning> <ventet fejl>
  muter "$1" "$2" "$3"; roed "$2" "$4"
  if psql -X -q -v ON_ERROR_STOP=1 -d "$v" -f "$tmp/enhed.sql" > /dev/null 2>&1; then fail "verify-enheden er grøn uden: $2"; fi
  antal=$((antal + 1))
}
a='public.red_tillaeg_afslut(uuid)'
# Hver gren for forhold glemt.
vagt "$a" "WHEN 'relation' THEN EXISTS (SELECT 1 FROM egne_forhold f WHERE f.id=c.target_id) END" "END" "afslut: uden nye mål"
vagt "$a" "WHEN 'relation' THEN EXISTS (SELECT 1 FROM egne_forhold f WHERE f.id=c.target_id) END" "ELSE true END" "afslut: en konklusion om et fremmed forhold"
vagt "$a" "WHEN 'fact' THEN EXISTS (SELECT 1 FROM egne_fakta f WHERE f.id=c.target_id)" "WHEN 'fact' THEN true" "afslut: en konklusion om det faktum"
vagt "$a" "h.subjekt_type='person' AND " "" "afslut: ikke en person"
vagt "$a" "h.subjekt_id=ANY(v_maal.personer)" "true" "afslut: en person uden for målet"
vagt "$a" "CASE h.objekt_type WHEN 'estate' THEN v_maal.godser WHEN 'organisation' THEN v_maal.organisationer END" "v_maal.godser||v_maal.organisationer" "afslut: et gods, der har en organisations id"
vagt "$a" "AND n.id=h.objekt_id)) IS NOT TRUE" "AND n.id=h.objekt_id)) IS NULL" "afslut: godset står ikke i målet"
vagt "$a" "n.tabel=h.objekt_type AND " "" "afslut: et sted med det nye gods' id"
vagt "$a" "(SELECT count(*) FROM egne_paastande a WHERE a.target_type='relation' AND a.target_id=h.id)<>1" false "afslut: to påstande på ét forhold"
vagt "$a" "(a.vaerdi_tekst,a.date_raw,a.date_qualifier) IS NOT DISTINCT FROM (h.rolle,h.periode_raw,h.period_type)" "(a.date_raw,a.date_qualifier) IS NOT DISTINCT FROM (h.periode_raw,h.period_type)" "afslut: rollen er en anden"
vagt "$a" "(a.vaerdi_tekst,a.date_raw,a.date_qualifier) IS NOT DISTINCT FROM (h.rolle,h.periode_raw,h.period_type)" "(a.vaerdi_tekst,a.date_qualifier) IS NOT DISTINCT FROM (h.rolle,h.period_type)" "afslut: perioden er en anden"
vagt "$a" "(a.vaerdi_tekst,a.date_raw,a.date_qualifier) IS NOT DISTINCT FROM (h.rolle,h.periode_raw,h.period_type)" "(a.vaerdi_tekst,a.date_raw) IS NOT DISTINCT FROM (h.rolle,h.periode_raw)" "afslut: »nævnt som« står kun på forholdet"
vagt "$a" "JOIN egne_konklusioner k ON" "LEFT JOIN egne_konklusioner k ON" "afslut: konklusionen er væk"
vagt "$a" " AND k.valgt_assertion_id=a.id" "" "afslut: konklusionen vælger en anden påstand"
vagt "$a" "JOIN egne_citationer c ON c.assertion_id=a.id AND" "LEFT JOIN egne_citationer c ON c.assertion_id=a.id AND" "afslut: citatet er væk"
vagt "$a" " AND to_jsonb(c.id)=l.svar->'citation_id'" "" "afslut: to citater har byttet påstand"
vagt "$a" "AND coalesce(l.maal->'id',(SELECT to_jsonb(n.id) FROM nye_maal n WHERE n.noegle=l.maal->>'ny'))=to_jsonb(h.objekt_id)" "" "afslut: to led har byttet gods, også i beviset"
# Det godkendte led mod bindingens bevis, kvitteringens binding mod rækkerne, og hvert godkendt led mod forholdene.
vagt "$a" "(SELECT count(*) FROM led)<>(SELECT count(*) FROM egne_forhold)" false "afslut: trinnet tog fejl: kun det første led"
vagt "$a" "ELSE l.rolle END" "ELSE t.evidence->'rolle' END" "afslut: trinnet tog fejl: hvert led har det første leds rolle"
vagt "$a" "ELSE l.periode END" "ELSE t.evidence->'periode' END" "afslut: den godkendte periode mangler alle steder"
vagt "$a" "'naevnt_som',l.naevnt_som" "'naevnt_som',t.evidence->'naevnt_som'" "afslut: trinnet tog fejl: »nævnt som« er tabt"
vagt "$a" "encode(sha256(convert_to(l.rolle->>'tekst','UTF8')),'hex')" "t.evidence#>>'{rolle,sha256}'" "afslut: den læste rolle er en anden"
vagt "$a" "encode(sha256(convert_to(l.periode->>'tekst','UTF8')),'hex')" "t.evidence#>>'{periode,sha256}'" "afslut: den læste periode er en anden"
vagt "$a" "'maal_id',h.objekt_id" "'maal_id',t.evidence->'maal_id'" "afslut: bindingen nævner et andet gods"
vagt "$a" "'batch_id',l.batch_id" "'batch_id',t.evidence->'batch_id'" "afslut: bindingen nævner en anden skrivning"
vagt "$a" "t.id=(l.svar->>'promotion_id')::uuid AND t.target_type='assertion'" "t.target_type='assertion'" "afslut: kvitteringen har naboleddets binding"
vagt "$a" "::uuid AND t.target_type='assertion' AND t.target_id=a.id" "::uuid AND t.target_type='assertion'" "afslut: bindingerne på to led har byttet påstand"
vagt "$a" "::uuid AND t.target_type='assertion' AND t.target_id=a.id" "::uuid AND t.target_id=a.id" "afslut: bindingen er til en anden slags"
vagt "$a" " AND i.interpretation_key::text=(private.tillaeg_element_led(l.element_id))[2]" "" "afslut: bindingen er til et andet forslag"
vagt "$a" "AND e.payload->>'authorized_payload_sha256'=private.reimport_canonical_json_sha256(a.authorized_elements->e.element_id)" "" "afslut: elementet er et andet end det godkendte"
vagt "$a" "a.target_type<>'fact' AND NOT (a.target_type='relation' AND EXISTS (SELECT 1 FROM egne_forhold h WHERE h.id=a.target_id))" false "afslut: en påstand på et fremmed forhold"
vagt "$a" "NOT (a.target_type='relation' AND EXISTS (" "NOT (EXISTS (" "afslut: en påstand på et gods"
vagt "$a" "ON a.target_type='fact' AND a.target_id=f.id" "ON a.target_id=f.id" "afslut: uden nye mål"
vagt "$a" "WHERE a.target_type='fact' AND (f.id IS NULL" "WHERE (f.id IS NULL" "afslut: uden nye mål"
vagt "$a" "IS DISTINCT FROM ARRAY(SELECT x FROM unnest(private.tillaeg_nye_maal(p_import_id)) x ORDER BY x COLLATE \"C\")" "IS NULL" "afslut: et nyt mål på listen er ikke oprettet"
vagt "$a" "h.objekt_type=n.tabel AND h.objekt_id=n.id" "true" "afslut: et nyt gods har intet forhold"
vagt "$a" "h.objekt_type=n.tabel AND " "" "afslut: en ny organisation har intet forhold"
vagt "$a" "CASE WHEN a.target_type='relation' THEN x.tekst ELSE" "CASE WHEN false THEN x.tekst ELSE" "afslut: uden nye mål"
vagt "$a" "OR c.citat_tekst IS DISTINCT FROM CASE" "OR false AND c.citat_tekst IS DISTINCT FROM CASE" "afslut: citatet er hele teksten"
vagt "$a" "OR c.side IS DISTINCT FROM m.side::text" "" "afslut: siden er en anden"
vagt "$a" "c.citat_dato IS NOT NULL" false "afslut: citatet har en dato"
vagt "$a" "OR c.kvalitet IS NOT NULL" "" "afslut: citatet har en kvalitet"
vagt "$a" "c.source_id IS DISTINCT FROM v_import.source_id" false "afslut: citatet er fra en anden kilde"
# Redaktørens låse i fristen.
vagt 'public.red_saet_estate(bigint,text,text,text,text)' "private.kortred_7b_aaben('estate', p_estate_id)" false "ret arten på et nyt gods"
vagt 'public.red_flyt_estate_relation(bigint,bigint)' "private.kortred_7b_aaben('relation', p_relation_id)" false "flyt importens forhold"
vagt 'public.red_sammenlaeg_estate(bigint,bigint)' "private.kortred_7b_aaben('estate', p_fra)" false "læg et nyt gods væk"
echo "OK 2 gruppen l3_afslut er rød på det rigtige sted for hver af $antal fjernede krav, og verify-enheden er rød hver gang"

createdb -T "$name" "$d"
gruppen "$d" l3_slet && grep -qx 'OK tillaeg-kerne: l3_slet (1)' "$tmp/gruppe.log" || { tail -12 "$tmp/gruppe.log" >&2; fail "gruppen l3_slet er rød"; }
for g in l3_slet_udgivet l3_slet_fortrudt l3_slet_bagefter; do grep -qx "OK $g" "$tmp/gruppe.log" || fail "gruppen kørte ikke $g"; done
# De læste ord står kun under »tekst« i den godkendte payload; kopierne kender personen gennem forholdet.
t="IF v_type NOT IN ('string','number') THEN RETURN false; END IF;"
muter 'private.bogtekst_beholdes(text,jsonb)' "$t" "$t IF p_noegle='tekst' THEN RETURN true; END IF;"
roed "dækning af de læste ord" "det, der står tilbage af ordene: mærket -95103" l3_slet
muter 'private.import_fortryd_entitet(text,bigint,integer)' "IF lower(p_type)='relation' THEN" "IF false THEN"
roed "kopiernes person" "det, der står tilbage af ordene: mærket, fortrudt -95101" l3_slet
echo "OK 3 »Slet helt« tager forholdene, bogens ord og de læste ord, også i fortrydelsens kopier, og lader godser, organisationer og andre personer stå"
echo "OK test-tillaeg-l3-afslut"
