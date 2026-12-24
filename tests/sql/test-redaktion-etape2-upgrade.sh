#!/usr/bin/env bash
# Redaktion etape 2 (#552). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-redaktion-etape2-upgrade.sh <database-præfiks>
# Blokken redaktion-etape2 lægges to gange på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD,
# og verify-enhederne og testene skal være grønne. Tilbagerulningen docs/runbooks/2026-12-23-redaktion-etape2-ddl-fortryd.sql prøves
# uden data og med redaktørens ændringer, og hele db-verify er rød før blokken og grøn efter.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes (runbookens afsnit 7); trin 0 stopper, hvis HEAD har en
# blok, basen ikke har.
#
# De otte nyoprettede databaser bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_b prods base, urørt · <præfiks>_p prods base med blokken · <præfiks>_r data og tilbagerulning med
#   standardrettigheder til klientrollerne · <præfiks>_k kopi af _r efter tilbagerulningen · <præfiks>_u hele db-verify uden blokken · <præfiks>_v hele db-verify med blokken
#   · <præfiks>_i prods base, hvor blokken import-maaling er rullet tilbage.
#   _b og _p kan bruges som inddata til tools/redaktion-etape2-ddl/gen-fortryd.sh bagefter.
set -euo pipefail
PROD_SQL=6207b77deac0c486829cd7ab87d2c41568165e36     # det commit, hvis SQL er i prod (efter 23/12 §113, slaegt-samlet-622)

name=${1:?database-praefiks}
fail() { echo "REDAKTION_ETAPE2_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbb="${name}_b"; dbp="${name}_p"; dbr="${name}_r"; dbu="${name}_u"; dbv="${name}_v"
fortryd=docs/runbooks/2026-12-23-redaktion-etape2-ddl-fortryd.sql
ddl=tools/redaktion-etape2-ddl
blok=redaktion-etape2
# De verify-enheder, der nævner en af blokkens funktioner. Kun de to første er røde før blokken.
roede=(redaktion-etape1 redaktion-etape2)
enheder=(kildevaelger-389 datograenser-564 redaktion-etape1 steder-slet fortryd-kaskade redaktion-etape2)
# »fil:gruppe« kører filen med -v gruppe=<gruppe> og kræver »OK <fil> <gruppe>«, ellers »OK <fil>«.
tests=(test-redaktion-erstat-egen test-redaktion-embeder test-kildevaelger test-tillid-spaerring test-byejendom-ejerforhold
       test-tillid-historik:find test-tillid-historik:linjer test-tillid-historik:handling)

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst uden egen transaktionsstyring, verify-enheden står sidst i db-verify.sql,
#    HEAD har ingen anden blok, som basen mangler, hver af blokkens 6 funktioner er ordret den sidste definition i schema.sql, og
#    koer-blok.zsh er bundet til netop disse filer.
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
[ "$(tail -1 "$tmp/deploy.sql")" = "-- END $blok" ] || fail "blokken $blok kunne ikke skæres ud"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp -s "$tmp/blokke.head" "$tmp/blokke.base" || { diff "$tmp/blokke.base" "$tmp/blokke.head" >&2 || true
  fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL til prods nuværende SQL (runbookens afsnit 7)"; }
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
: > "$tmp/enheder.sql"
for e in "${enheder[@]}"; do
  [ "$(grep -cxF -- "-- BEGIN-VERIFY $e" db-verify.sql)" = 1 ] && [ "$(grep -cxF -- "-- END-VERIFY $e" db-verify.sql)" = 1 ] || fail "verify-enheden $e skal findes præcis én gang"
  skaer db-verify.sql "-- BEGIN-VERIFY $e" "-- END-VERIFY $e" > "$tmp/v-$e.sql"
  cat "$tmp/v-$e.sql" >> "$tmp/enheder.sql"
done
# Nævner en ny enhed en af funktionerne, skal den med på listen her og i koer-blok.zsh.
navne='red_edit_oplysning|red_tilfoej_embede|red_ret_embede|relationers_oprindelse|historik_handling_regel|historik_linjer_for'
awk -v re="$navne" '/^-- BEGIN-VERIFY /{e=$3; n=0} e!="" && $0 ~ re {n=1} /^-- END-VERIFY /{if (n) print e; e=""}' db-verify.sql > "$tmp/naevner"
[ "$(cat "$tmp/naevner")" = "$(printf '%s\n' "${enheder[@]}")" ] || { cat "$tmp/naevner" >&2; fail "listen over verify-enheder passer ikke med db-verify.sql"; }
cat > "$tmp/funktionsvagt.py" <<'PY'
import re
import sys
from pathlib import Path

HOVED = re.compile(r"^CREATE (?:OR REPLACE )?FUNCTION (?:public\.)?([a-z0-9_.]+)\s*\(", re.M | re.I)


def definitioner(tekst):
    """Hver funktions definitioner i rækkefølge, fra CREATE til og med linjen med den afsluttende dollar-citering."""
    ud = {}
    for m in HOVED.finditer(tekst):
        tag = re.compile(r"\bAS\s+(\$[A-Za-z0-9_]*\$)").search(tekst, m.start())
        if tag is None:
            sys.exit(f"ingen dollar-citering i {m.group(1)}")
        slut = tekst.index("\n", tekst.index(tag.group(1), tag.end()))
        ud.setdefault(m.group(1), []).append(tekst[m.start():slut + 1])
    return ud


schema = definitioner(Path("schema.sql").read_text())
blok = definitioner(Path(sys.argv[1]).read_text())
for navn, defs in blok.items():
    if len(defs) != 1:
        sys.exit(f"{navn} defineres {len(defs)} gange i blokken")
    if schema.get(navn, [None])[-1] != defs[0]:
        sys.exit(f"{navn} er ikke ordret den sidste definition i schema.sql")
if len(blok) != int(sys.argv[2]):
    sys.exit(f"blokken rummer {len(blok)} funktioner, forventede {sys.argv[2]}")
PY
python3 -I "$tmp/funktionsvagt.py" "$tmp/deploy.sql" 6 || fail "funktionsvagten afviste blokken"
sha() { python3 -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
bundet() { grep -qx "SHA_$1=$(sha "$2")" "$ddl/koer-blok.zsh" || fail "SHA_$1 i $ddl/koer-blok.zsh er ikke $(sha "$2")"; }
bundet BLOK "$tmp/deploy.sql"; bundet ENHEDER "$tmp/enheder.sql"; bundet FOER "$ddl/foer.sql"; bundet MAAL "$ddl/maal.sql"; bundet HISTORIK tools/redaktion-etape1-ddl/maal.sql
for fil in foer.sql gen-fortryd.sh koer-blok.zsh proev-lokalt.sh; do
  sed -nE 's/^(\\set )?PROD_SQL[ =]([0-9a-f]+).*/\2/p' "$ddl/$fil" > "$tmp/prod-sql"
  [ "$(cat "$tmp/prod-sql")" = "${PROD_SQL:0:8}" ] || fail "$ddl/$fil har ikke PROD_SQL ${PROD_SQL:0:8} præcis ét sted"
done
echo "OK 0 blokkens 6 funktioner er ordret schema.sql's, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
laes_ind() { q "$1" -f "$2" > "$tmp/ind.log" 2>&1 || { tail -5 "$tmp/ind.log" >&2; fail "$2 kunne ikke indlæses i $1"; }; }
enhed() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/v-$2.sql" 2>&1; }
groen() {  # <db> [enheder…]: enhederne er grønne, også i en skrivebeskyttet transaktion
  local e out db=$1
  shift
  for e in "${@:-${enheder[@]}}"; do
    out=$(enhed "$db" "$e") || { echo "$out" >&2; fail "verify-enheden $e er rød på $db"; }
    grep -qF "OK: $e — " <<<"$out" || { echo "$out" >&2; fail "verify-enheden $e nåede ikke sin OK-linje på $db"; }
  done
}
roed_foer() {  # <db>: uden blokken er netop de to enheder røde
  local e out
  for e in "${roede[@]}"; do
    if out=$(enhed "$1" "$e"); then fail "verify-enheden $e er grøn på $1 uden blokken"; fi
    grep -qF "VERIFY_FAILED: $e — " <<<"$out" || { echo "$out" >&2; fail "forkert fejl fra $e på $1 uden blokken"; }
  done
  groen "$1" kildevaelger-389 datograenser-564 steder-slet fortryd-kaskade
}
deploy() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" > "$tmp/deploy.log" 2>&1 || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }; }

# Alle funktioner i public og private, byte for byte: krop, indstillinger, SECURITY, ejer og hele rettighedssættet (sorteret;
# rækkefølgen i proacl er uden betydning). Kataloget ovenfor normaliserer kroppen og viser ikke ejeren.
funktioner() {
  q "$1" -At -c 'SET search_path = pg_catalog' -c "SELECT concat_ws('|', p.oid::regprocedure::text, md5(p.prosrc), md5(pg_get_functiondef(p.oid)),
      array_to_string(p.proconfig, ', '), p.prosecdef, p.proowner::regrole,
      (SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE \"C\") FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) x))
    FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.prokind IN ('f', 'p')
    ORDER BY p.oid::regprocedure::text COLLATE \"C\"" > "$2"
}
udtraek() { katalog "$1" "$2.kat"; funktioner "$1" "$2.fn"; }
rul_tilbage() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "${2:-$fortryd}" 2>&1; }
# Kataloget og funktionerne på $1 skal være præcis udtrækket $2 (.kat og .fn); $3 siger hvornår.
uaendret() {
  local x
  udtraek "$1" "$tmp/nu"
  for x in kat fn; do
    cmp -s "$2.$x" "$tmp/nu.$x" || { diff "$2.$x" "$tmp/nu.$x" | head -10 >&2; fail "$3: kataloget eller en funktions krop, ejer eller rettigheder på $1 er ikke som forventet"; }
  done
}
afvist() {  # <db> <kode> [fil]: tilbagerulningen skal fejle med koden
  local out
  if out=$(rul_tilbage "$1" "${3:-$fortryd}"); then echo "$out" >&2; fail "tilbagerulningen gik igennem på $1, forventede $2"; fi
  grep -qF "$2" <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen fejlede uden »$2« på $1"; }
}
lig() { [ "$1" = "$2" ] || fail "$3: fik »$1«, forventede »$2«"; }

# 1) Frisk base af HEAD: reference for kataloget.
bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"
echo "OK 1 frisk base af HEAD"

# 2) Prods base: to enheder er røde, og hele db-verify er rød, før blokken er kørt.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done
roed_foer "$dbp"
udtraek "$dbp" "$tmp/base"
for db in "$dbb" "$dbr" "$dbu"; do createdb -T "$dbp" "$db"; done
if out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbu" -f tests/sql/run-db-verify-disposable.sql 2>&1); then fail "hele db-verify er grøn uden blokken"; fi
grep -qE 'ERROR: .*red_(edit_oplysning|tilfoej_embede|ret_embede)' <<<"$out" || { tail -5 <<<"$out" >&2; fail "hele db-verify fejler af en anden grund uden blokken"; }
echo "OK 2 hele db-verify og enhederne ${roede[*]} er røde på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
deploy "$dbp"
groen "$dbp"
udtraek "$dbp" "$tmp/blok"
deploy "$dbp"
groen "$dbp"
uaendret "$dbp" "$tmp/blok" "anden kørsel af blokken"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/blok.kat" || fail "kataloget afviger fra en frisk base af HEAD"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enhederne grønne"

# 4) Testene på den opgraderede base.
for t in "${tests[@]}"; do
  fil=${t%%:*}; gruppe=""; ok="OK $fil"
  if [ "$fil" != "$t" ]; then gruppe=${t#*:}; ok="OK $fil $gruppe"; fi
  # Variablen gives kun, når filen har grupper (bash 3.2: ingen tom matrix under set -u).
  out=$(q "$dbp" ${gruppe:+-v "gruppe=$gruppe"} -f "tests/sql/$fil.sql" 2>&1) \
    || { echo "$out" | tail -20 >&2; fail "$t fejlede på den opgraderede base"; }
  grep -qx "$ok" <<<"$out" || fail "$t nåede ikke sin OK-linje på den opgraderede base"
done
uaendret "$dbp" "$tmp/blok" "efter testene"
echo "OK 4 de ${#tests[@]} testkørsler er grønne på den opgraderede base"

# 5) Enhedernes pins: hver funktion, blokken erstatter eller tilføjer (målt mod basen), ændres på skift i en transaktion, der rulles
#    tilbage. Enhederne skal pege på netop den, og de tre red_* også, når authenticated mister EXECUTE.
LC_ALL=C comm -13 <(LC_ALL=C sort "$tmp/base.fn") <(LC_ALL=C sort "$tmp/blok.fn") | cut -d'|' -f1 > "$tmp/signaturer"
[ "$(wc -l < "$tmp/signaturer" | tr -d ' ')" = 6 ] || { cat "$tmp/signaturer" >&2; fail "blokken ændrer ikke præcis 6 funktioner"; }
roed_ved() {  # <signatur> <SQL, der ændrer den>
  local out e=redaktion-etape2
  case "$1" in private.*) e=redaktion-etape1 ;; esac
  { printf '%s\n' 'BEGIN;' "$2"; cat "$tmp/v-$e.sql"; printf '\nROLLBACK;\n'; } > "$tmp/aendret.sql"
  if out=$(q "$dbp" -f "$tmp/aendret.sql" 2>&1); then fail "verify-enheden $e er grøn med en ændret $1"; fi
  grep -qF "VERIFY_FAILED: $e — $1 " <<<"$out" || { echo "$out" >&2; fail "verify-enheden $e fejler ikke på $1"; }
}
while IFS= read -r sig; do
  roed_ved "$sig" "DO \$m\$ BEGIN EXECUTE regexp_replace(pg_get_functiondef('$sig'::regprocedure), '\\\$function\\\$\\s*\$', E'\\n-- ændret\\n\$function\$'); END \$m\$;"
  case "$sig" in public.*) roed_ved "$sig" "REVOKE EXECUTE ON FUNCTION $sig FROM authenticated;" ;; esac
done < "$tmp/signaturer"
echo "OK 5 enhederne er røde for hver af de 6 funktioner, når den ændres, og når authenticated mister EXECUTE på en af de 3 red_*"

# 6) Tilbagerulningen er generatorens egen; den giver præcis basens katalog og funktioner, og blokken kan lægges på igen.
bash "$ddl/gen-fortryd.sh" "$dbb" "$dbp" > "$tmp/fortryd.sql" || fail "gen-fortryd.sh fejlede"
cmp -s "$tmp/fortryd.sql" "$fortryd" || fail "$fortryd er ikke generatorens udskrift; dan den igen: bash $ddl/gen-fortryd.sh $dbb $dbp $fortryd"
bundet FORTRYD "$fortryd"     # først her, så _b og _p findes, når filen skal dannes igen
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$fortryd"; then fail "tilbagerulningen må ikke have egen BEGIN/COMMIT"; fi
q "$dbp" -At -f "$ddl/foer.sql" > "$tmp/ud" 2>&1 && fail "foer.sql er grøn med blokken"
grep -qF E2_FOER_BLOK_FINDES "$tmp/ud" || fail "foer.sql fejler uden E2_FOER_BLOK_FINDES"
out=$(rul_tilbage "$dbp") || { echo "$out" >&2; fail "tilbagerulningen fejlede på $dbp"; }
uaendret "$dbp" "$tmp/base" "efter tilbagerulningen"
roed_foer "$dbp"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn efter tilbagerulningen"
deploy "$dbp"
groen "$dbp"
uaendret "$dbp" "$tmp/blok" "blokken efter tilbagerulningen"
echo "OK 6 tilbagerulning = basens katalog og funktioner; blokken igen = som første gang"

# 7) Med data, og hvor nye funktioner i public får EXECUTE til alle klientroller. Redaktørens ændringer laves med de rigtige funktioner.
#    Hvert kald er sin egen transaktion og dermed sit eget ændringssæt.
q "$dbr" -c 'ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role'
q "$dbr" -f tests/sql/fixtures/redaktion-etape2-data.sql
ejer() { q "$dbr" -At -c "$1"; }
red() {  # <udtryk>: kaldet som redaktør; svaret på stdout
  q "$dbr" -At -o "$tmp/red.ud" -c "SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', false)" -c 'SET ROLE authenticated' \
    -c "\\o $tmp/red.svar" -c "SELECT $1" 2> "$tmp/red.fejl" || { cat "$tmp/red.fejl" >&2; return 1; }
  cat "$tmp/red.svar"
}
saet() { ejer 'SELECT max(id) FROM change_set'; }
handling() { ejer "SELECT coalesce(private.historik_handling($1), 'ingen')"; }
oprindelse() { ejer "SELECT private.relation_oprindelse($1)"; }
# Sættet i personens historik, som redaktøren ser det: handling, linjernes op og antal.
historik() { red "coalesce((SELECT format('%s %s %s', coalesce(s->>'handling', 'ingen'), s->>'antal_linjer', (SELECT string_agg(l->>'op', ',') FROM jsonb_array_elements(s->'linjer') l))
  FROM jsonb_array_elements(public.red_historik('person', -58901)->'saet') s WHERE (s->>'id')::bigint = $1), 'findes ikke')"; }
# Alle rækker, redaktøren kan røre her, ord for ord.
raekker() { ejer "SELECT md5(jsonb_build_array((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM relation r), (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM assertion a),
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM citation c), (SELECT jsonb_agg(to_jsonb(k) ORDER BY k.id) FROM conclusion k))::text)"; }
aftryk() { q "$dbr" -At -1 -v maerke=foer -f "$ddl/maal.sql" -c "SELECT 'AFTRYK ' || current_setting('e2ddl.foer')"; }

gods=$(red "public.red_tilfoej_ejerforhold(-58901, -58931, 'ejer', '1710-1712', -58941, '12', 'ejede atter Eksempelgård 1710-12')")
red "public.red_edit_oplysning(-58973, '1751', '1751', 'Eksempelbrev', NULL, NULL, NULL, '1751-01-01', '1751-12-31', 'exact')" > /dev/null; cs_gammel=$(saet)
lig "$(oprindelse "$gods")/$(oprindelse -58951)/$(handling "$cs_gammel")" redaktion/bog/red_edit_oplysning "før blokken"
aftryk > "$tmp/aftryk.foer"
historik "$cs_gammel" > "$tmp/historik.foer"
udtraek "$dbr" "$tmp/r0"; foer=$(raekker)
afvist "$dbr" REDAKTION_ETAPE2_FORTRYD_DRIFT
uaendret "$dbr" "$tmp/r0" "tilbagerulning uden blokken"
deploy "$dbr"; deploy "$dbr"
groen "$dbr"
udtraek "$dbr" "$tmp/r1"
lig "$(raekker)" "$foer" "blokken ændrede data"
aftryk | cmp -s - "$tmp/aftryk.foer" || fail "blokken ændrede oprindelsen eller antallet af handlinger i de gamle data"
historik "$cs_gammel" | cmp -s - "$tmp/historik.foer" || fail "blokken ændrede historikken for en gammel ændring"

# De ti gamle argumenter, både efter plads og ved navn (som PostgREST kalder), og et kald med kun de to påkrævede.
valgt() { ejer 'SELECT valgt_assertion_id FROM conclusion WHERE id = -58993'; }
lig "$(red "public.red_edit_oplysning($(valgt), '1752', '1752', 'Eksempelbrev', NULL, NULL, NULL, '1752-01-01', '1752-12-31', 'exact')->>'erstattet'")" false "ti argumenter efter plads"
lig "$(red "public.red_edit_oplysning(p_assertion_id => $(valgt), p_vaerdi => '1753', p_date_raw => '1753', p_kilde_fritekst => 'Eksempelbrev', p_source_id => NULL, p_side_trykt => NULL,
  p_bogens_ord => NULL, p_date_min => '1753-01-01', p_date_max => '1753-12-31', p_date_qualifier => 'exact')->>'erstattet'")" false "ti navngivne argumenter"
lig "$(red "public.red_edit_oplysning($(valgt), '1753')->>'erstattet'")" false "to argumenter"
lig "$(ejer 'SELECT count(*) FROM assertion WHERE target_id = -58961')" 5 "gamle kald sletter ingen påstand"

# Redaktørens ændringer med blokken: et eget embede (rettet), et eget embede (fjernet igen), bogens embede rettet og en erstatning.
forventet() { ejer "SELECT quote_literal(jsonb_build_object('rolle', r.rolle, 'periode_raw', r.periode_raw, 'period_type', r.period_type, 'valgt_assertion_id', c.valgt_assertion_id))
  FROM relation r JOIN conclusion c ON c.target_type = 'relation' AND c.target_id = r.id WHERE r.id = $1"; }
eget=$(red "public.red_tilfoej_embede(-58901, -58922, 'Kammerjunker', '1720', false, -58941, '12', 'Kammerjunker 1720')")
red "public.red_ret_embede($eget, 'Kammerherre', '1720', false, $(forventet "$eget"))" > /dev/null; cs_ret_eget=$(saet)
fjernet=$(red "public.red_tilfoej_embede(-58901, -58922, 'Hofmester', '1721', false, -58941, '12', 'Hofmester 1721')")
red "public.red_slet_relation($fjernet)" > /dev/null; cs_fjernet=$(saet)
red "public.red_ret_embede(-58951, 'Oberst', '1705', false, $(forventet -58951))" > /dev/null; cs_ret=$(saet)
gammel_paastand=$(valgt)
lig "$(red "public.red_edit_oplysning($gammel_paastand, '1754', '1754', 'Eksempelbrev', NULL, NULL, NULL, '1754-01-01', '1754-12-31', 'exact', true)->>'erstattet'")" true "erstatningen"
cs_erstat=$(saet)
lig "$(handling "$cs_ret")/$(handling "$cs_erstat")/$(oprindelse "$eget")" red_ret_embede/red_edit_oplysning/redaktion "ændringerne med blokken"
historik "$cs_ret" > "$tmp/historik.ret"; historik "$cs_erstat" > "$tmp/historik.erstat"
lig "$(cat "$tmp/historik.erstat")" 'red_edit_oplysning 1 UPDATE' "erstatningens historik med blokken"

# Ét eget embede: tilbagerulningen stopper med antallet, og intet er ændret. To: antallet følger med.
efter=$(raekker)
afvist "$dbr" 'REDAKTION_ETAPE2_FORTRYD_EMBEDER: 1 embeder'
uaendret "$dbr" "$tmp/r1" "tilbagerulning med et eget embede"
to=$(red "public.red_tilfoej_embede(-58901, -58922, 'Gesandt', '1722', false, -58941, '12', 'Gesandt 1722')")
afvist "$dbr" 'REDAKTION_ETAPE2_FORTRYD_EMBEDER: 2 embeder'
red "public.red_fortryd_change_set($(saet))" > /dev/null
lig "$(ejer "SELECT count(*) FROM relation WHERE id = $to")/$(raekker)" "0/$efter" "det fortrudte embede er væk"
red "public.red_slet_relation($eget)" > /dev/null
efter=$(raekker)

# En fil uden transaktion, en optaget lås, en funktion, der er ændret siden, en afhængighed midtvejs og glemte rettigheder ændrer intet.
out=$(psql -X -q -d "$dbr" -f "$fortryd" 2>&1) && { echo "$out" >&2; fail "tilbagerulningen gik igennem uden en transaktion"; }
grep -qF REDAKTION_ETAPE2_FORTRYD_TRANSAKTION <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen uden transaktion fejlede uden sin kode"; }
q "$dbr" -o /dev/null -c 'BEGIN' -c "SELECT pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet', 0))" -c 'SELECT pg_sleep(5)' -c 'ROLLBACK' & holder=$!
for _ in $(seq 40); do
  [ "$(q "$dbr" -At -c "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND granted AND database = (SELECT oid FROM pg_database WHERE datname = current_database())")" = 0 ] || break
  sleep 0.1
done
afvist "$dbr" 'canceling statement due to lock timeout'
wait "$holder"
q "$dbr" -c "ALTER FUNCTION public.red_ret_embede(bigint,text,text,boolean,jsonb) SET work_mem = '8MB'"
afvist "$dbr" 'REDAKTION_ETAPE2_FORTRYD_DRIFT: afviger fra blokken: public.red_ret_embede(bigint,text,text,boolean,jsonb)'
q "$dbr" -c 'ALTER FUNCTION public.red_ret_embede(bigint,text,text,boolean,jsonb) RESET work_mem'
q "$dbr" -c "CREATE VIEW public.eksempel_kald AS SELECT public.red_edit_oplysning(1, 'Eksempel') AS svar"
afvist "$dbr" 'because other objects depend on it'
q "$dbr" -c 'DROP VIEW public.eksempel_kald'
gammel_sig='public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)'
sed '/^REVOKE ALL ON FUNCTION public\.red_edit_oplysning(.*text) FROM /s/, service_role;/;/' "$fortryd" > "$tmp/uden-revoke.sql"
if cmp -s "$fortryd" "$tmp/uden-revoke.sql"; then fail "slutkontrolprøven ændrede intet i filen"; fi
afvist "$dbr" "REDAKTION_ETAPE2_FORTRYD_SLUT: funktionerne eller deres rettigheder er ikke basens: $gammel_sig" "$tmp/uden-revoke.sql"
uaendret "$dbr" "$tmp/r1" "de fem afviste tilbagerulninger"
lig "$(raekker)" "$efter" "de fem afviste tilbagerulninger (data)"

# Så den rigtige. Data er uændret; de gamle ændringer har deres »Fortryd«; de nye ses stadig, men er ikke længere én handling.
out=$(rul_tilbage "$dbr") || { echo "$out" >&2; fail "tilbagerulningen fejlede på $dbr"; }
uaendret "$dbr" "$tmp/r0" "tilbagerulning med data"
lig "$(raekker)" "$efter" "tilbagerulningen ændrede data"
lig "$(handling "$cs_gammel")/$(oprindelse "$gods")/$(oprindelse -58951)" red_edit_oplysning/redaktion/bog "gamle ændringer efter tilbagerulningen"
lig "$(historik "$cs_ret")" "ingen$(sed 's/^red_ret_embede//' "$tmp/historik.ret")" "rettelsen i historikken efter tilbagerulningen"
lig "$(historik "$cs_erstat")" 'ingen 2 UPDATE,DELETE' "erstatningen i historikken efter tilbagerulningen"
lig "$(q "$dbr" -At -1 -v maerke=efter -f "$ddl/maal.sql" | grep -E '_saet_(ret|erstat|fjernet)' | tr '\n' ' ')" \
  'ANTAL efter_saet_ret_embede 2 ANTAL efter_saet_erstat_egen 1 ANTAL efter_saet_fjernet_embede 2 ' "optællingen efter tilbagerulningen"
# Fortrydelsen selv virker stadig, når den kaldes: rækkerne kommer tilbage med de samme id'er. Fortrydes fjernelsen af et eget embede,
# tæller det derimod som bogens og kan ikke fjernes, før blokken er lagt på igen. Prøves på en kopi.
kopi=$dbr; dbr="${name}_k"; createdb -T "$kopi" "$dbr"
red "public.red_fortryd_change_set($cs_erstat)" > /dev/null
lig "$(valgt)" "$gammel_paastand" "den gamle påstand efter »Fortryd« uden blokken"
red "public.red_fortryd_change_set($cs_ret)" > /dev/null
lig "$(ejer 'SELECT r.rolle || c.valgt_assertion_id FROM relation r JOIN conclusion c ON c.id = -58991 WHERE r.id = -58951')" Major-58971 "bogens embede efter »Fortryd« uden blokken"
red "public.red_fortryd_change_set($cs_fjernet)" > /dev/null
lig "$(oprindelse "$fjernet")" bog "et genskabt eget embede uden blokken"
if out=$(red "public.red_slet_relation($fjernet)" 2>&1); then fail "et genskabt eget embede kunne fjernes uden blokken"; fi
grep -qF RELATION_BOGENS_UDSAGN <<<"$out" || fail "forkert fejl ved fjernelse af et genskabt eget embede"
deploy "$dbr"
lig "$(oprindelse "$fjernet")" redaktion "et genskabt eget embede, når blokken er lagt på igen"
red "public.red_slet_relation($fjernet)" > /dev/null
dbr=$kopi
# Lægges blokken på igen, er handlingerne og historikken tilbage.
deploy "$dbr"
groen "$dbr"
uaendret "$dbr" "$tmp/r1" "blokken efter tilbagerulning med data"
lig "$(historik "$cs_ret")/$(historik "$cs_erstat")" "$(cat "$tmp/historik.ret")/$(cat "$tmp/historik.erstat")" "historikken, når blokken er lagt på igen"
echo "OK 7 data: ti gamle argumenter virker; tilbagerulningen stopper ved egne embeder og fem andre fejl; ellers er data og gamle handlinger urørte, og de nye ses uden »Fortryd«"

# 8) Hele db-verify er grøn på den opgraderede base, og hele db-migrations.sql og db-rls.sql oveni giver samme katalog.
createdb -T "$dbp" "$dbv"
for fil in db-migrations.sql db-rls.sql; do q "$dbv" -f "$fil" > /dev/null 2>&1 || fail "$fil oven på blokken fejlede"; done
katalog "$dbv" "$tmp/hele.kat"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/hele.kat" || fail "hele migrationen oven på blokken afviger fra en frisk base"
out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
if grep -q 'VERIFY_FAILED' <<<"$out"; then grep 'VERIFY_FAILED' <<<"$out" >&2; fail "db-verify melder fejl på den opgraderede base"; fi
grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden på den opgraderede base"
echo "OK 8 hele db-verify er grøn på den opgraderede base"

# 9) Blokken import-maaling (7b, §112) kan stadig rulles tilbage på prods base; dens egen upgrade-test kører ikke længere (tests/ikke-i-ci.txt).
createdb -T "$dbb" "${name}_i"
out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "${name}_i" -f docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql -f docs/runbooks/2026-12-23-7b-maaling-foer.sql 2>&1) \
  || { tail -5 <<<"$out" >&2; fail "7b's tilbagerulning fejlede på prods base"; }
grep -qx IMPORT_MAALING_FOER_OK <<<"$out" || fail "7b's før-kontrol er ikke grøn efter tilbagerulningen"
echo "OK 9 7b's tilbagerulning af import-maaling virker på prods base"

echo "Baserne bevares: ${name}_i, $dbf, $dbb, $dbp, $dbr, ${name}_k, $dbu og $dbv"
echo "OK test-redaktion-etape2-upgrade"
