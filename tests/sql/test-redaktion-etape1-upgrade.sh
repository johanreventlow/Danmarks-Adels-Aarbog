#!/usr/bin/env bash
# Redaktion etape 1, PR 2 (#552). Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-redaktion-etape1-upgrade.sh <database-præfiks> <prod-base-commit (40 hex-tegn)>
# Basen er prods SQL efter 20/12 §100 (7b L1b, a76db943). Blokken redaktion-etape1 lægges oven på og køres to gange;
# kataloget skal derefter svare til en frisk base af HEAD, og verify-enheden og testene nedenfor skal være grønne.
# Til sidst prøves tilbagerulningen docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql, og hele db-verify køres.
# De fem nyoprettede databaser bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_b prods base, urørt · <præfiks>_p prods base med blokken · <præfiks>_r tilbagerulningen
#   med prods standardrettigheder · <præfiks>_v kopi af _p til hele db-verify, som ændrer rettigheder og efterlader
#   prøvefunktioner. _b og _p kan derfor bruges som inddata til tools/redaktion-etape1-ddl/gen-fortryd.sh bagefter.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "REDAKTION_ETAPE1_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
[[ "$base" =~ ^[0-9a-f]{40}$ ]] || fail "base-commit skal være en fuld git-hash (40 hex-tegn)"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbb="${name}_b"; dbp="${name}_p"; dbr="${name}_r"; dbv="${name}_v"
fortryd=docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql
blok=redaktion-etape1

# Testene, der skal være grønne på den opgraderede base (hver fil slutter med »OK <filnavn uden .sql>«). Task 2-9 føjer
# deres nye testfiler til listen i samme commit. »fil:gruppe« kører filen med -v gruppe=<gruppe> og kræver »OK <fil> <gruppe>«.
tests=(test-tillid-noegle test-tillid-spaerring test-kortredaktoer test-godser-fase1 test-tillid-historik:find test-tillid-historik:linjer test-tillid-historik:handling)

# 0) Blokvagt: præcis ét BEGIN/END-par, blokken står sidst i db-migrations.sql uden egen transaktionsstyring, præcis én
#    verify-enhed, som står sidst i db-verify.sql, og hver af blokkens 24 funktioner er byte for byte den sidste definition af
#    funktionen i schema.sql (rettighederne sammenlignes i trin 3 som katalog).
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
awk -v fra="-- BEGIN $blok" -v til="-- END $blok" '$0==fra {p=1} p {print} $0==til {p=0}' db-migrations.sql > "$tmp/deploy.sql"
[ "$(head -1 "$tmp/deploy.sql")" = "-- BEGIN $blok" ] && [ "$(tail -1 "$tmp/deploy.sql")" = "-- END $blok" ] \
  || fail "blokken $blok kunne ikke skæres ud"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
[ "$(grep -cxF -- "-- BEGIN-VERIFY $blok" db-verify.sql)" = 1 ] && [ "$(grep -cxF -- "-- END-VERIFY $blok" db-verify.sql)" = 1 ] \
  || fail "verify-enheden $blok skal findes præcis én gang"
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
awk -v fra="-- BEGIN-VERIFY $blok" -v til="-- END-VERIFY $blok" '$0==fra {p=1} p {print} $0==til {p=0}' db-verify.sql > "$tmp/unit.sql"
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
print(f"OK 0 blokkens {len(blok)} funktioner er ordret schema.sql's; enheden står sidst i db-verify.sql")
PY
python3 -I "$tmp/funktionsvagt.py" "$tmp/deploy.sql" 24 || fail "funktionsvagten afviste blokken"

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$base:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END import-fortryd-l1b' ] ||
  fail "basens db-migrations.sql slutter ikke med import-fortryd-l1b (prods SQL efter §100)"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
groen() {
  local out
  out=$(q "$1" -f "$tmp/unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød på $1"; }
  grep -qF "OK: $blok — " <<<"$out" || fail "verify-enheden nåede ikke sin OK-linje på $1"
}
deploy() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" > /dev/null; }

# Alle funktioner i public og private, byte for byte: krop, indstillinger, SECURITY, ejer og hele rettighedssættet (sorteret;
# rækkefølgen i proacl er uden betydning). Kataloget ovenfor normaliserer kroppen og viser ikke ejeren.
funktioner() {
  q "$1" -At -c 'SET search_path = pg_catalog' -c "SELECT concat_ws('|', p.oid::regprocedure::text, md5(p.prosrc), md5(pg_get_functiondef(p.oid)),
      array_to_string(p.proconfig, ', '), p.prosecdef, p.proowner::regrole,
      (SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE \"C\") FROM unnest(coalesce(p.proacl, acldefault('f', p.proowner))) x))
    FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.prokind IN ('f', 'p')
    ORDER BY p.oid::regprocedure::text COLLATE \"C\"" > "$2"
}
rul_tilbage() { psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -f "$fortryd" 2>&1; }
# Kataloget og funktionerne på $1 skal være præcis udtrækket $2 (.kat og .fn); $3 siger hvornår.
uaendret() {
  katalog "$1" "$tmp/nu.kat"; funktioner "$1" "$tmp/nu.fn"
  cmp -s "$2.kat" "$tmp/nu.kat" || { diff "$2.kat" "$tmp/nu.kat" | head -10 >&2; fail "$3: kataloget på $1 er ikke som forventet"; }
  cmp -s "$2.fn" "$tmp/nu.fn" || { diff "$2.fn" "$tmp/nu.fn" | head -10 >&2; fail "$3: en funktions krop, indstillinger, ejer eller rettigheder på $1 er ikke som forventet"; }
}
afvist() {  # <db> <kode>: tilbagerulningen skal fejle med koden
  local out
  if out=$(rul_tilbage "$1"); then echo "$out" >&2; fail "tilbagerulningen gik igennem på $1, forventede $2"; fi
  grep -qF "$2" <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen fejlede uden $2 på $1"; }
}

# 1) Frisk base af HEAD: reference for kataloget.
bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do q "$dbf" -f "$fil" > /dev/null; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"
echo "OK 1 frisk base af HEAD"

# 2) Prods base; enheden er rød, før blokken er kørt.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbp" -f "$tmp/base-$fil" > /dev/null; done
if out=$(q "$dbp" -f "$tmp/unit.sql" 2>&1); then fail "verify-enheden er grøn før blokken"; fi
grep -qF "VERIFY_FAILED: $blok" <<<"$out" || { echo "$out" >&2; fail "forkert verify-fejl før blokken"; }
katalog "$dbp" "$tmp/base.kat"; funktioner "$dbp" "$tmp/base.fn"
createdb -T "$dbp" "$dbb"
createdb -T "$dbp" "$dbr"
echo "OK 2 verify-enheden er rød på prods base"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget, og kataloget svarer til den friske base.
deploy "$dbp"
groen "$dbp"
katalog "$dbp" "$tmp/foerste"
deploy "$dbp"
groen "$dbp"
katalog "$dbp" "$tmp/anden"
cmp -s "$tmp/foerste" "$tmp/anden" || fail "anden kørsel ændrede kataloget"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/anden" || fail "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"; funktioner "$dbp" "$tmp/blok.fn"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn"

# 4) Testene på den opgraderede base.
for t in "${tests[@]}"; do
  fil=${t%%:*}; gruppe=""; ok="OK $fil"
  if [ "$fil" != "$t" ]; then gruppe=${t#*:}; ok="OK $fil $gruppe"; fi
  # Variablen gives kun, når filen har grupper (bash 3.2: ingen tom matrix under set -u).
  out=$(q "$dbp" ${gruppe:+-v "gruppe=$gruppe"} -f "tests/sql/$fil.sql" 2>&1) \
    || { echo "$out" | tail -20 >&2; fail "$t fejlede på den opgraderede base"; }
  grep -qx "$ok" <<<"$out" || fail "$t nåede ikke sin OK-linje på den opgraderede base"
done
echo "OK 4 de ${#tests[@]} testkørsler er grønne på den opgraderede base"

# 5) Enhedens pins: hver funktion, blokken erstatter eller tilføjer (målt mod basen), ændres på skift i en transaktion, der
#    rulles tilbage. Enheden skal pege på netop den. En planner-indstilling uden for search_path er også pinnet.
LC_ALL=C comm -13 <(LC_ALL=C sort "$tmp/base.fn") <(LC_ALL=C sort "$tmp/blok.fn") | cut -d'|' -f1 > "$tmp/signaturer"
[ "$(wc -l < "$tmp/signaturer" | tr -d ' ')" = 24 ] || { cat "$tmp/signaturer" >&2; fail "blokken ændrer ikke præcis 24 funktioner"; }
roed_ved() {  # <signatur> <SQL, der ændrer den> [<det, enheden skal sige om den>]
  local out
  printf '%s\n' 'BEGIN;' "$2" > "$tmp/aendret.sql"
  cat "$tmp/unit.sql" >> "$tmp/aendret.sql"
  printf '\nROLLBACK;\n' >> "$tmp/aendret.sql"
  if out=$(q "$dbp" -f "$tmp/aendret.sql" 2>&1); then fail "verify-enheden er grøn med en ændret $1"; fi
  grep -qF "VERIFY_FAILED: $blok — $1 ${3:-har afvigende krop, SECURITY, volatilitet eller indstillinger}" <<<"$out" \
    || { echo "$out" >&2; fail "verify-enheden fejler ikke på $1"; }
}
while IFS= read -r sig; do
  roed_ved "$sig" "DO \$m\$ BEGIN EXECUTE regexp_replace(pg_get_functiondef('$sig'::regprocedure), '\\\$function\\\$\\s*\$', E'\\n-- ændret\\n\$function\$'); END \$m\$;"
done < "$tmp/signaturer"
roed_ved 'private.historik_saet_for_post(text,bigint)' 'ALTER FUNCTION private.historik_saet_for_post(text,bigint) RESET enable_memoize;'
# Rettighederne: mister authenticated EXECUTE på en af de fem erstattede red_*, kan redaktøren ikke længere kalde den. De to med ny
# signatur fanges af enhedens tidligere kontrol af versionsvagten, de tre andre af pinnen.
while IFS='|' read -r sig besked; do
  roed_ved "$sig" "REVOKE EXECUTE ON FUNCTION $sig FROM authenticated;" "$besked"
done <<'FEM'
public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)|skal kun kunne kaldes af authenticated
public.red_saet_estate(bigint,text,text,text,text)|skal kun kunne kaldes af authenticated
public.red_publicer_udgave(bigint)|har afvigende EXECUTE
public.red_sammenlaeg_estate(bigint,bigint)|har afvigende EXECUTE
public.red_slet_relation(bigint)|har afvigende EXECUTE
FEM
uaendret "$dbp" "$tmp/blok" "efter pin-prøverne"
groen "$dbp"
echo "OK 5 enheden er rød for hver af de 24 funktioner, når den ændres, og når authenticated mister EXECUTE på en af de fem erstattede red_*"

# 6) Tilbagerulningen er generatorens egen; den giver præcis basens katalog og funktioner, og blokken kan lægges på igen.
bash tools/redaktion-etape1-ddl/gen-fortryd.sh "$dbb" "$dbp" > "$tmp/fortryd.sql" || fail "gen-fortryd.sh fejlede"
cmp -s "$tmp/fortryd.sql" "$fortryd" || fail "$fortryd er ikke generatorens udskrift; dan den igen: bash tools/redaktion-etape1-ddl/gen-fortryd.sh $dbb $dbp $fortryd"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$fortryd"; then fail "tilbagerulningen må ikke have egen BEGIN/COMMIT"; fi
# Generatoren stopper, når en af basens erstattede funktioner har en kommentar (filen kan ikke genskabe den).
for sig in 'public.red_slet_relation(bigint)' 'public.red_saet_estate(bigint,text,text)'; do
  q "$dbb" -c "COMMENT ON FUNCTION $sig IS 'Eksempel'"
  if out=$(bash tools/redaktion-etape1-ddl/gen-fortryd.sh "$dbb" "$dbp" 2>&1); then out='ingen fejl'; fi
  q "$dbb" -c "COMMENT ON FUNCTION $sig IS NULL"
  grep -qF "GEN_FORTRYD_FEJL: har en kommentar, som tilbagerulningen ikke kan genskabe: $sig" <<<"$out" \
    || { tail -5 <<<"$out" >&2; fail "generatoren stopper ikke ved en kommentar på $sig"; }
done
uaendret "$dbb" "$tmp/base" "efter kommentarprøven"
out=$(rul_tilbage "$dbp") || { echo "$out" >&2; fail "tilbagerulningen fejlede på $dbp"; }
uaendret "$dbp" "$tmp/base" "efter tilbagerulningen"
deploy "$dbp"
groen "$dbp"
uaendret "$dbp" "$tmp/blok" "blokken efter tilbagerulningen"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/nu.kat" || fail "kataloget efter blok, tilbagerulning og blok afviger fra en frisk base"
echo "OK 6 tilbagerulning = basens katalog og funktioner; blokken igen = frisk"

# 7) Tilbagerulningen med rettigheder som i prod: nye funktioner i public får EXECUTE til klientrollerne, og service_role har
#    beholdt standardretten til begin_change_set (repoet lukker den kun for PUBLIC, anon og authenticated).
q "$dbr" -c 'ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role' \
  -c 'GRANT EXECUTE ON FUNCTION public.begin_change_set(text,text,text,bigint) TO service_role'
katalog "$dbr" "$tmp/r0.kat"; funktioner "$dbr" "$tmp/r0.fn"
afvist "$dbr" REDAKTION_ETAPE1_FORTRYD_DRIFT
uaendret "$dbr" "$tmp/r0" "tilbagerulning uden blokken"
deploy "$dbr"
groen "$dbr"
# Et sæt med nøgle, som tilbagerulningen skal sige går tabt.
q "$dbr" -c "SELECT set_config('request.headers', '{\"x-daa-handling\":\"00000000-0000-4000-8000-0000000000e1\"}', false), public.begin_change_set('eksempel', 'Eksempel')" > /dev/null
noegler() { q "$dbr" -At -c 'SELECT count(*) FROM public.change_set WHERE handling_noegle IS NOT NULL'; }
[ "$(noegler)" = 1 ] || fail "fixturen: sættet på $dbr fik ingen nøgle"
katalog "$dbr" "$tmp/r1.kat"; funktioner "$dbr" "$tmp/r1.fn"
# Uden -1 (og uden ON_ERROR_STOP på kommandolinjen) stopper filen før den første ændring.
out=$(psql -X -q -d "$dbr" -f "$fortryd" 2>&1) && { echo "$out" >&2; fail "tilbagerulningen gik igennem uden en transaktion"; }
grep -qF REDAKTION_ETAPE1_FORTRYD_TRANSAKTION <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen uden transaktion fejlede uden sin kode"; }
uaendret "$dbr" "$tmp/r1" "tilbagerulning uden en transaktion"
# En fejl midtvejs: et view på kolonnen stopper filens sidste ændring, efter at alle funktioner er skiftet. Intet står halvt.
q "$dbr" -c 'CREATE VIEW public.eksempel_noegler AS SELECT handling_noegle FROM public.change_set'
katalog "$dbr" "$tmp/rv.kat"; cp "$tmp/r1.fn" "$tmp/rv.fn"
afvist "$dbr" 'cannot drop column handling_noegle of table change_set because other objects depend on it'
uaendret "$dbr" "$tmp/rv" "fejl midtvejs i tilbagerulningen"
[ "$(noegler)" = 1 ] || fail "en fejl midtvejs i tilbagerulningen slettede nøglen"
q "$dbr" -c 'DROP VIEW public.eksempel_noegler'
# En funktion, der er ændret siden, overskrives ikke.
q "$dbr" -c "ALTER FUNCTION private.historik_navn(text,bigint) SET work_mem = '8MB'"
afvist "$dbr" 'REDAKTION_ETAPE1_FORTRYD_DRIFT: afviger fra blokken: private.historik_navn(text,bigint)'
q "$dbr" -c 'ALTER FUNCTION private.historik_navn(text,bigint) RESET work_mem'
uaendret "$dbr" "$tmp/r1" "tilbagerulning med en ændret funktion"
# Slutkontrollen kræver også rettighederne. En ret, service_role har fået efter udrulningen, følger med i CREATE OR REPLACE; den
# stopper filen. Det samme gør standardrettighederne på de to genskabte signaturer og en ret til en af klientrollerne, når filens
# egne REVOKE eller GRANT mangler (prøvet på en ændret kopi af filen).
slut_afviser() {  # <signatur>: kopien $tmp/aendret-fortryd.sql stopper på den
  local out
  ! cmp -s "$fortryd" "$tmp/aendret-fortryd.sql" || fail "slutkontrolprøven ændrede intet i filen ($1)"
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$dbr" -f "$tmp/aendret-fortryd.sql" 2>&1); then fail "slutkontrollen lod forkerte rettigheder på $1 passere"; fi
  grep -qF "REDAKTION_ETAPE1_FORTRYD_SLUT: funktionerne eller deres rettigheder er ikke basens: $1" <<<"$out" || { echo "$out" >&2; fail "slutkontrollen stoppede ikke på $1"; }
}
q "$dbr" -c 'GRANT EXECUTE ON FUNCTION public.red_slet_relation(bigint) TO service_role'
afvist "$dbr" 'REDAKTION_ETAPE1_FORTRYD_SLUT: funktionerne eller deres rettigheder er ikke basens: public.red_slet_relation(bigint)'
q "$dbr" -c 'REVOKE EXECUTE ON FUNCTION public.red_slet_relation(bigint) FROM service_role'
sed '/^REVOKE ALL ON FUNCTION public\.red_saet_estate(bigint,text,text) FROM /s/, service_role;/;/' "$fortryd" > "$tmp/aendret-fortryd.sql"
slut_afviser 'public.red_saet_estate(bigint,text,text)'
sed '/^REVOKE ALL ON FUNCTION public\.red_placer_sted(.*) FROM /s/ anon,//' "$fortryd" > "$tmp/aendret-fortryd.sql"
slut_afviser 'public.red_placer_sted(bigint,double precision,double precision,text,boolean)'
sed '/^GRANT EXECUTE ON FUNCTION public\.red_publicer_udgave(bigint) TO authenticated;$/d' "$fortryd" > "$tmp/aendret-fortryd.sql"
slut_afviser 'public.red_publicer_udgave(bigint)'
sed 's/^\(REVOKE ALL ON FUNCTION public\.begin_change_set(.*) FROM \).*;$/\1anon; GRANT EXECUTE ON FUNCTION public.begin_change_set(text,text,text,bigint) TO PUBLIC;/' "$fortryd" > "$tmp/aendret-fortryd.sql"
slut_afviser 'public.begin_change_set(text,text,text,bigint)'
uaendret "$dbr" "$tmp/r1" "tilbagerulning med forkerte rettigheder"
# Så den rigtige: basens katalog og rettigheder, også service_role's; ændringssættet står endnu, og indstillingerne gælder
# ikke efter filen.
indstillinger="SELECT concat_ws('|', current_setting('lock_timeout'), current_setting('statement_timeout'), current_setting('search_path'))"
standard=$(q "$dbr" -At -c "$indstillinger")
out=$(psql -X -1 -q -At -v ON_ERROR_STOP=1 -d "$dbr" -f "$fortryd" -c "$indstillinger" 2>&1) || { echo "$out" >&2; fail "tilbagerulningen fejlede på $dbr"; }
grep -qF 'REDAKTION_ETAPE1_FORTRYD: 1 ændringssæt har en handlingsnøgle, som går tabt' <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen skrev ikke antallet af tabte nøgler"; }
grep -qxF "$standard" <<<"$out" || { echo "$out" >&2; fail "tilbagerulningens indstillinger gælder efter filen (forventede $standard)"; }
uaendret "$dbr" "$tmp/r0" "tilbagerulning med prods rettigheder"
[ "$(q "$dbr" -At -c "SELECT count(*) FROM public.change_set WHERE operation = 'eksempel'")" = 1 ] || fail "tilbagerulningen slettede et ændringssæt"
afvist "$dbr" REDAKTION_ETAPE1_FORTRYD_DRIFT
uaendret "$dbr" "$tmp/r0" "tilbagerulning to gange"
echo "OK 7 tilbagerulning med prods rettigheder; afvist uden blok, uden transaktion, ved drift, ved forkerte rettigheder og to gange; fejl midtvejs ændrer intet"

# 8) Hele db-verify på en kopi af den opgraderede base: kørslen ændrer rettigheder og efterlader sine egne prøvefunktioner, og _p
#    skal forblive gyldig inddata til generatoren.
createdb -T "$dbp" "$dbv"
out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
if grep -q 'VERIFY_FAILED' <<<"$out"; then grep 'VERIFY_FAILED' <<<"$out" >&2; fail "db-verify melder fejl på den opgraderede base"; fi
grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden på den opgraderede base"
uaendret "$dbp" "$tmp/blok" "efter db-verify på kopien"
echo "OK 8 hele db-verify er grøn på en kopi af den opgraderede base"

echo "Baserne bevares: $dbf, $dbb, $dbp, $dbr og $dbv"
echo "OK test-redaktion-etape1-upgrade"
