#!/usr/bin/env bash
# Blokken tillaeg-l2 (#883, skriveren til øvrige oplysninger, opgave 1). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-l2.sh <databasenavn>
# 1) Verify-enheden og tests/sql/test-tillaeg-l2.sql er grønne på en frisk base. 2) Prøven er rød, når validatorens gren, viewets filter
#    eller en af rettelsernes afvisninger fjernes.
# 3) Hele db-migrations.sql kører to gange oven på den friske base, hvor de nye regler findes, og giver den samme base igen.
# 4) Trinnet faktum, sletning og fortrydelse: gruppen l2 i tests/sql/test-tillaeg-kerne.sql (import-kontrol/tillaeg-l2-skriver.sql og
#    tillaeg-l2-sletning.sql) på sin egen base, <databasenavn>_s. Lader dækningen de læste datoer stå, er »Slet helt« rød (<databasenavn>_d).
# 5) De samme former på en ny person (blokken tillaeg-nye-personer): gruppen nye_l2, <databasenavn>_n.
# Baserne bevares til inspektion. Opgraderingen fra prods SQL prøves i tests/sql/test-tillaeg-l2-upgrade.sh.
set -euo pipefail
name=${1:?databasenavn}
fail() { echo "TILLAEG_L2_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,44}$ ]] || fail "ugyldigt databasenavn: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$name" "$@"; }
awk '$0 == "-- BEGIN-VERIFY tillaeg-l2" {p=1} p {print} $0 == "-- END-VERIFY tillaeg-l2" {p=0}' db-verify.sql > "$tmp/enhed.sql"
grep -qx -- '-- END-VERIFY tillaeg-l2' "$tmp/enhed.sql" || fail "verify-enheden mangler i db-verify.sql"
groen() { q -f "$tmp/enhed.sql" > "$tmp/enhed.log" 2>&1 || { tail -3 "$tmp/enhed.log" >&2; fail "verify-enheden er rød $1"; }; }
proeve() { q -f tests/sql/test-tillaeg-l2.sql > "$tmp/proeve.log" 2>&1 && grep -qx 'OK tillaeg-l2 (6)' "$tmp/proeve.log" || { tail -8 "$tmp/proeve.log" >&2; fail "prøven er rød $1"; }; }

createdb "$name"
# Biografikontrakten skal være version 2, som i prod: læserens binding prøves gennem en udgivet biografi.
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql \
  -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "basen kunne ikke bygges"; }
groen "på en frisk base"; proeve "på en frisk base"
echo "OK 1 verify-enheden og prøven er grønne på en frisk base"

# 2) Hver ændring tages ud af basen igen, og prøven skal blive rød netop dér. Erstatningen skal ramme, ellers beviser prøven intet.
muter() {  # <base> <hvad> <DO-blok> <ventet fejl>
  local base="${name}_$1" out
  createdb -T "$name" "$base"
  psql -X -q -v ON_ERROR_STOP=1 -d "$base" -c "$3"
  if out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$base" -f tests/sql/test-tillaeg-l2.sql 2>&1); then fail "prøven er grøn uden $2"; fi
  grep -qF "TILLAEG_L2_FAILED: $4" <<<"$out" || { tail -5 <<<"$out" >&2; fail "uden $2 fejlede prøven af en anden grund"; }
  if psql -X -q -v ON_ERROR_STOP=1 -d "$base" -f "$tmp/enhed.sql" > /dev/null 2>&1; then fail "verify-enheden er grøn uden $2"; fi
}
muter validator "validatorens gren" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('private.validate_interpretation_promotion_items(jsonb,boolean)'::regprocedure); n text;
   BEGIN n:=replace(d,'WHEN checked.value_kind=''tekst_dato''','WHEN false'); IF n=d THEN RAISE EXCEPTION 'grenen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "validator: andre ord"
muter view "viewets filter" \
  "DO \$m\$ DECLARE d text:=pg_get_viewdef('private.interpretation_predicate_promotable'::regclass); n text;
   BEGIN n:=replace(d,'r.value_kind <> ''tekst_dato''::text','true'); IF n=d THEN RAISE EXCEPTION 'filteret findes ikke'; END IF;
     EXECUTE 'CREATE OR REPLACE VIEW private.interpretation_predicate_promotable WITH (security_invoker=true) AS '||n; END \$m\$" \
  "viewet har dekoration og ingen af de tre"
muter forslag "afvisningen i red_ret_paastand" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_ret_paastand(bigint,jsonb,text,uuid,jsonb)'::regprocedure); n text;
   BEGIN n:=replace(d,'r.value_kind=''tekst_dato''','false'); IF n=d THEN RAISE EXCEPTION 'afvisningen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "rettelse efter forslaget afvises: gældende binding, viewet uden filter"
muter ocr "afvisningen i red_ret_ocr_paastand" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_ret_ocr_paastand(bigint,jsonb,jsonb)'::regprocedure); n text;
   BEGIN n:=replace(d,'r.value_kind=''tekst_dato''','false'); IF n=d THEN RAISE EXCEPTION 'afvisningen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "rettelse som læsefejl afvises: gældende binding"
muter ocrtype "undtagelsen for ældre datotekster" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_ret_ocr_paastand(bigint,jsonb,jsonb)'::regprocedure); n text;
   BEGIN n:=replace(d,'v_a.date_raw IS NULL AND EXISTS (SELECT 1 FROM private.interpretation_promotion_rule_current','EXISTS (SELECT 1 FROM private.interpretation_promotion_rule_current'); IF n=d THEN RAISE EXCEPTION 'afvisningen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "en ældre påstand med datotekst rettes som læsefejl"
muter ocrgraense "undtagelsen for ord uden grænser" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_ret_ocr_paastand(bigint,jsonb,jsonb)'::regprocedure); n text;
   BEGIN n:=replace(d,'AND (v_a.date_min IS NOT NULL OR v_a.date_max IS NOT NULL) THEN','THEN'); IF n=d THEN RAISE EXCEPTION 'betingelsen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "en ældre påstand uden grænser rettes som læsefejl"
muter foraeldede "reglen om læste grænser i red_edit_oplysning" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)'::regprocedure); n text;
   BEGIN n:=replace(d,'AND p_vaerdi IS DISTINCT FROM v_old.vaerdi_tekst AND','AND false AND'); IF n=d THEN RAISE EXCEPTION 'betingelsen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "redaktørens påstand på bogens faktum rettes, og de gamle grænser følger ikke med"
muter faktatyper "afgrænsningen til faktatyper med reglen i red_edit_oplysning" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)'::regprocedure); n text;
   BEGIN n:=replace(d,'r.value_kind=''tekst_dato''','true'); IF n=d THEN RAISE EXCEPTION 'afgrænsningen findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "kun faktatyper med reglen mister grænserne, når ordene rettes"
muter forhold "kravet om et faktum i red_edit_oplysning" \
  "DO \$m\$ DECLARE d text:=pg_get_functiondef('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)'::regprocedure); n text;
   BEGIN n:=replace(d,'v_old.target_type=''fact'' AND v_old.date_raw IS NULL','v_old.date_raw IS NULL'); IF n=d THEN RAISE EXCEPTION 'kravet findes ikke'; END IF; EXECUTE n; END \$m\$" \
  "et forhold beholder sin periode, når ordene rettes"
echo "OK 2 prøven og verify-enheden er røde, når validatorens gren, viewets filter eller en af rettelsernes afvisninger fjernes"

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

# 4) Fixturen til trinnene committes, så den får sin egen base.
s="${name}_s"
createdb "$s"
psql -X -q -v ON_ERROR_STOP=1 -d "$s" -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql > "$tmp/byg-s.log" 2>&1 \
  || { tail -5 "$tmp/byg-s.log" >&2; fail "basen til trinnene kunne ikke bygges"; }
d="${name}_d"
createdb -T "$s" "$d"
n="${name}_n"
createdb -T "$s" "$n"
skriver() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" -v gruppe=l2 -f tests/sql/test-tillaeg-kerne.sql > "$tmp/skriver.log" 2>&1; }
skriver "$s" && grep -qx 'OK tillaeg-kerne: l2 (1)' "$tmp/skriver.log" || { tail -12 "$tmp/skriver.log" >&2; fail "gruppen l2 er rød"; }
for g in l2_slet_helt l2_fortryd_redaktoer l2_genudgivelse; do grep -qx "OK $g" "$tmp/skriver.log" || fail "gruppen l2 kørte ikke $g"; done
psql -X -q -v ON_ERROR_STOP=1 -d "$d" -c "DO \$m\$ DECLARE d text:=pg_get_functiondef('private.bogtekst_beholdes(text,jsonb)'::regprocedure); n text;
   BEGIN n:=replace(d,'NOT IN (''string'',''number'') THEN RETURN false; END IF;','NOT IN (''string'',''number'') THEN RETURN false; END IF; IF p_noegle IN (''date_min'',''date_max'') THEN RETURN true; END IF;');
     IF n=d THEN RAISE EXCEPTION 'stedet findes ikke'; END IF; EXECUTE n; END \$m\$"
if skriver "$d"; then fail "»Slet helt« er grøn, når de læste datoer bliver stående"; fi
grep -qF 'intet af bogens tekst og ingen af de læste datoer er tilbage nogen steder: udgivet' "$tmp/skriver.log" || { tail -5 "$tmp/skriver.log" >&2; fail "uden dækning af datoerne fejlede prøven af en anden grund"; }
echo "OK 4 trinnet faktum: form, sted, én værdi, flere værdier, »nævnt«-år, udgivelse, sletning, redaktørens arbejde, fortrydelse og ny udgivelse"
# 5) En ny person får de samme former, og »Slet helt« tager bogens ord og de læste grænser (import-kontrol/tillaeg-l2-nye.sql).
psql -X -q -v ON_ERROR_STOP=1 -d "$n" -v gruppe=nye_l2 -f tests/sql/test-tillaeg-kerne.sql > "$tmp/nye.log" 2>&1 && grep -qx 'OK tillaeg-kerne: nye_l2 (1)' "$tmp/nye.log" \
  || { tail -12 "$tmp/nye.log" >&2; fail "gruppen nye_l2 er rød"; }
echo "OK 5 en ny person får »nævnt«, dåb, begravelse og dekoration, og »Slet helt« tager ordene og grænserne"
echo "OK test-tillaeg-l2"
