#!/usr/bin/env bash
# Redaktion etape 1, PR 2 (#552): genererer docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql.
#   bash tools/redaktion-etape1-ddl/gen-fortryd.sh <foer-base> <efter-base> [udfil]     (fra repo-roden; uden udfil: stdout)
#
# To LOKALE, syntetiske baser (aldrig prod eller en kopi af prod): <foer-base> bygget af a76db943 (prods SQL efter §100)
# og <efter-base> = den samme med blokken redaktion-etape1 fra db-migrations.sql. Opgraderingstesten bygger begge og
# kontrollerer, at den committede fil er præcis generatorens:
#   bash tests/sql/test-redaktion-etape1-upgrade.sh <præfiks> a76db94358ca2ac310eeb0bb61deb54a422d4395
#   bash tools/redaktion-etape1-ddl/gen-fortryd.sh <præfiks>_b <præfiks>_p docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql
#
# Listerne over erstattede og nye funktioner udledes af de to baser (definition, rettigheder, kommentar), ikke af en liste
# i scriptet. Har blokken anden DDL end kolonnen og indekset, stopper scriptet. Kun katalogdata læses. Udskriften rummer
# hverken basenavne, roller fra maskinen eller tidspunkter, så den er ens hver gang.
set -euo pipefail
export LC_ALL=C

foer=${1:?foer-base}
efter=${2:?efter-base}
ud=${3:-}
fail() { echo "GEN_FORTRYD_FEJL: $1" >&2; exit 1; }
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=../../tests/sql/import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server "$foer"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Signaturerne skal være skemakvalificerede, også for public.
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" -c 'SET search_path = pg_catalog' "${@:2}"; }

# En linje pr. funktion: signatur | navn | md5(prosrc) | proconfig | EXECUTE uden ejeren | hele definitionen og kommentaren.
maal() {
  q "$1" -c "SELECT concat_ws('|', p.oid::regprocedure::text, p.pronamespace::regnamespace::text || '.' || p.proname, md5(p.prosrc),
      coalesce(array_to_string(p.proconfig, ', '), ''),
      (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE \"C\"), '') FROM (
         SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END || CASE WHEN x.is_grantable THEN '*' ELSE '' END AS navn
           FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x WHERE x.grantee <> p.proowner) r),
      md5(pg_get_functiondef(p.oid) || coalesce(obj_description(p.oid, 'pg_proc'), '')))
    FROM pg_proc p WHERE p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace) AND p.prokind IN ('f', 'p')" | sort > "$2"
}
maal "$foer" "$tmp/foer"
maal "$efter" "$tmp/efter"
cut -d'|' -f1 "$tmp/foer" > "$tmp/foer.sig"
cut -d'|' -f1 "$tmp/efter" > "$tmp/efter.sig"
comm -13 "$tmp/foer.sig" "$tmp/efter.sig" > "$tmp/nye"           # findes kun med blokken: droppes
comm -23 "$tmp/foer.sig" "$tmp/efter.sig" > "$tmp/gamle"         # blokken droppede dem: genskabes
comm -23 "$tmp/foer" "$tmp/efter" | cut -d'|' -f1 | comm -23 - "$tmp/gamle" > "$tmp/samme"   # samme signatur, ny definition
[ -s "$tmp/nye" ] && [ -s "$tmp/samme" ] || fail "baserne er ens; er blokken kørt på $efter?"

felt() { awk -F'|' -v s="$1" -v n="$2" '$1==s {print $n}' "$tmp/$3"; }
# En ny signatur af en funktion, blokken droppede: de to må aldrig stå samtidig (to kandidater giver PostgREST et tvetydigt kald).
: > "$tmp/ny_signatur"
while IFS= read -r s; do
  n=$(felt "$s" 2 foer)
  awk -F'|' -v n="$n" '$2==n {print $1}' "$tmp/efter" > "$tmp/x"
  [ "$(wc -l < "$tmp/x" | tr -d ' ')" = 1 ] || fail "$s er droppet, men $n har ikke præcis én ny signatur"
  cat "$tmp/x" >> "$tmp/ny_signatur"
done < "$tmp/gamle"
sort -o "$tmp/ny_signatur" "$tmp/ny_signatur"
comm -23 "$tmp/nye" "$tmp/ny_signatur" > "$tmp/helt_nye"

# Blokkens øvrige DDL er præcis kolonnen og dens indeks.
for b in foer efter; do
  if [ "$b" = foer ]; then d=$foer; else d=$efter; fi
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$d" -f tests/sql/inspect-catalog-parity.sql | grep -v '^fn|' | sort > "$tmp/kat-$b"
done
[ -z "$(comm -23 "$tmp/kat-foer" "$tmp/kat-efter")" ] || fail "blokken fjerner eller ændrer andet end funktioner: $(comm -23 "$tmp/kat-foer" "$tmp/kat-efter" | head -3)"
[ "$(comm -13 "$tmp/kat-foer" "$tmp/kat-efter" | cut -d'|' -f1,2 | tr '\n' ' ')" = 'col|change_set.handling_noegle idx|ix_change_set_handling_noegle ' ] \
  || fail "blokken tilføjer andet end kolonnen og indekset: $(comm -13 "$tmp/kat-foer" "$tmp/kat-efter" | cut -d'|' -f1,2)"

antal() { wc -l < "$1" | tr -d ' '; }
sort "$tmp/samme" "$tmp/gamle" > "$tmp/base"                       # de erstattede, med basens signatur
sort "$tmp/samme" "$tmp/nye" > "$tmp/blok"                         # alle funktioner i blokken
n_gen=$(antal "$tmp/base")
# Filen genskaber ikke kommentarer (COMMENT ON FUNCTION): en kommentar på en erstattet funktion ville gå tabt eller blive stående
# uden besked. Får en af dem en, skal generatoren først lære det.
kommentar=$(for b in "$foer" "$efter"; do
  q "$b" -c "SELECT p.oid::regprocedure::text FROM pg_proc p WHERE obj_description(p.oid, 'pg_proc') IS NOT NULL
      AND p.pronamespace IN ('public'::regnamespace, 'private'::regnamespace)" | sort > "$tmp/kommentar"
  comm -12 "$tmp/kommentar" "$tmp/blok"
  comm -12 "$tmp/kommentar" "$tmp/base"
done | sort -u)
[ -z "$kommentar" ] || fail "har en kommentar, som tilbagerulningen ikke kan genskabe: $kommentar"
vaerdier() {  # <signaturliste> <måling> [klient]: rækkerne (signatur, md5, proconfig[, EXECUTE uden ejeren]) til en VALUES-liste
  local k='' r
  while IFS= read -r s; do
    r=''
    [ -z "${3:-}" ] || r=", '$(felt "$s" 5 "$2")'"
    printf "%s('%s', '%s', '%s'%s)" "$k" "$s" "$(felt "$s" 3 "$2")" "$(felt "$s" 4 "$2")" "$r"
    k=$',\n    '
  done < "$1"
}
definition() {  # basens definition og rettigheder for én signatur; $2 = rollerne, der først lukkes ude
  local r
  q "$foer" -c "SELECT pg_get_functiondef('$1'::regprocedure)" |
    awk 'NR>1 {print p} {p=$0} END {if (NR==0) exit 1; if (p!="") print p}'   # uden psql's afsluttende tomme linje
  printf ';\nREVOKE ALL ON FUNCTION %s FROM %s;\n' "$1" "$2"
  r=$(felt "$1" 5 foer)
  case "$r" in
    '') ;;
    authenticated) printf 'GRANT EXECUTE ON FUNCTION %s TO authenticated;\n' "$1" ;;
    *) fail "$1 har uventede rettigheder i basen: $r" ;;
  esac
  printf '\n'
}

raekker_blok=$(vaerdier "$tmp/blok" efter)
raekker_base=$(vaerdier "$tmp/base" foer klient)
nye_liste=$(awk '{printf "%s\047%s\047", (NR>1 ? ",\n    " : ""), $0}' "$tmp/nye")

{
cat <<SQL
\\set ON_ERROR_STOP on
-- Redaktion etape 1, PR 2 (#552): tilbagerulning af blokken redaktion-etape1. Bringer kataloget tilbage til a76db943 (prods
-- SQL efter §100): $n_gen erstattede funktioner får basens krop, search_path og rettigheder ($(antal "$tmp/gamle") af dem med deres gamle
-- signatur), $(antal "$tmp/helt_nye") nye funktioner fjernes, og change_set mister kolonnen handling_noegle og dens indeks.
--
-- GENERERET af tools/redaktion-etape1-ddl/gen-fortryd.sh; redigér ikke i hånden. Opgraderingstesten sammenligner med generatoren.
--
-- KØRES I ÉN TRANSAKTION: psql -X -1 -v ON_ERROR_STOP=1 -f <denne fil>. Så ruller enhver fejl alt tilbage, og intet står halvt.
-- Filen har ingen BEGIN/COMMIT og stopper før den første ændring, hvis den ikke køres i en transaktion.
-- KUN MED PSQL: første linje er en psql-kommando, så filen kan ikke køres gennem MCP (supabase-write) eller Supabases SQL-editor.
-- Projektejerens vej er zsh tools/redaktion-etape1-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det.
--
-- DATATAB: DROP COLUMN handling_noegle sletter de handlingsnøgler, der er gemt siden udrulningen; blokken kan lægges på igen,
-- men nøglerne kommer ikke tilbage. Ændringssættene selv og historikken i change_event røres ikke. Antallet skrives ud.
-- Sæt fra red_publicer_udgave, der er skrevet efter udrulningen, beholder kilden som subjekt; før udrulningen havde de intet subjekt.
-- KLIENTEN: web fra PR 3 kalder red_historik, red_min_handling, red_relation_oprindelse og de nye parametre på
-- red_saet_estate og red_placer_sted. Rul web tilbage FØR denne fil, ellers fejler de kald.
-- LÅSE: change_set låses ACCESS EXCLUSIVE fra start til COMMIT (højst 2 s ventetid, ellers 55P03 og intet ændret). Låsen tages FØR
-- drift-vagten, så også en kørsel, vagten afviser, kan holde andre skrivere og læsere af change_set i kø: op til 2 s, mens den
-- venter på låsen, og derefter så længe vagten varer.
--
-- Stopper med ERRCODE 55000, uden at noget er ændret:
--   REDAKTION_ETAPE1_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion
--   REDAKTION_ETAPE1_FORTRYD_DRIFT        en af blokkens funktioner mangler, er ændret siden eller ejes af en anden rolle (også når
--                                         blokken ikke er kørt, eller filen allerede er)
--   REDAKTION_ETAPE1_FORTRYD_SLUT         slutkontrollen finder ikke basens funktioner og rettigheder
SET LOCAL redaktion_etape1.fortryd = 'i_transaktion';
DO \$fortryd_transaktion\$
BEGIN
  IF current_setting('redaktion_etape1.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE1_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
\$fortryd_transaktion\$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, public;

LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;

-- Blokkens $(antal "$tmp/blok") funktioner skal være præcis dem, der blev rullet ud: er en af dem ændret siden, ville basens krop
-- overskrive den nyere rettelse.
DO \$fortryd_drift\$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(b.sig || CASE WHEN p.oid IS NULL THEN ' (mangler)' ELSE '' END, ', ') INTO v_afvig FROM (VALUES
    $raekker_blok
    ) AS b(sig, body, config)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> b.body OR array_to_string(p.proconfig, ', ') IS DISTINCT FROM b.config
      OR p.proowner <> (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user);
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE1_FORTRYD_DRIFT: afviger fra blokken: % — stop og afklar; intet ændret', v_afvig USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'REDAKTION_ETAPE1_FORTRYD: % ændringssæt har en handlingsnøgle, som går tabt',
    (SELECT count(*) FROM public.change_set WHERE handling_noegle IS NOT NULL);
END
\$fortryd_drift\$;

-- 1. De $(antal "$tmp/samme") erstattede funktioner med uændret signatur. CREATE OR REPLACE bevarer ejeren og rettigheder, der ikke kommer fra
--    repoet (service_role); PUBLIC, anon og authenticated sættes til basens.
SQL
while IFS= read -r s; do definition "$s" 'PUBLIC, anon, authenticated'; done < "$tmp/samme"
echo "-- 2. De $(antal "$tmp/gamle") funktioner med ny signatur: den nye fjernes, før den gamle genskabes, så der aldrig står to. Den genskabte er et"
echo "--    nyt objekt og får databasens standardrettigheder; derfor lukkes alle fire roller, før authenticated får EXECUTE."
while IFS= read -r s; do printf 'DROP FUNCTION %s;\n' "$s"; done < "$tmp/ny_signatur"
echo
while IFS= read -r s; do definition "$s" 'PUBLIC, anon, authenticated, service_role'; done < "$tmp/gamle"
echo "-- 3. De $(antal "$tmp/helt_nye") nye funktioner (uden CASCADE)."
while IFS= read -r s; do printf 'DROP FUNCTION %s;\n' "$s"; done < "$tmp/helt_nye"
cat <<SQL

-- 4. Slutkontrol af funktionerne, før kolonnen fjernes: basens $n_gen kroppe, search_path og rettigheder, og ingen af blokkens
--    $(antal "$tmp/nye") signaturer. PUBLIC og anon må ikke kalde nogen af de $n_gen, authenticated kun dem med 'authenticated' i listen, og
--    service_role kun begin_change_set (en standardret i prod, som blokken ikke rører; den kræves ikke).
DO \$fortryd_slut\$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(b.sig, ', ') INTO v_afvig FROM (VALUES
    $raekker_base
    ) AS b(sig, body, config, klient)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> b.body OR array_to_string(p.proconfig, ', ') IS DISTINCT FROM b.config
      OR b.klient IS DISTINCT FROM (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE "C"), '') FROM (
           SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS navn
             FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
            WHERE x.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)) r
           WHERE NOT (r.navn = 'service_role' AND b.sig = 'public.begin_change_set(text,text,text,bigint)'));
  SELECT concat_ws(', ', v_afvig, string_agg(n.sig, ', ')) INTO v_afvig FROM unnest(ARRAY[
    $nye_liste
    ]) AS n(sig) WHERE to_regprocedure(n.sig) IS NOT NULL;
  IF v_afvig <> '' THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE1_FORTRYD_SLUT: funktionerne eller deres rettigheder er ikke basens: %', v_afvig USING ERRCODE = '55000';
  END IF;
END
\$fortryd_slut\$;

-- 5. Indekset og kolonnen (uden CASCADE).
DROP INDEX public.ix_change_set_handling_noegle;
ALTER TABLE public.change_set DROP COLUMN handling_noegle;

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
SET LOCAL search_path TO DEFAULT;
NOTIFY pgrst, 'reload schema';
SQL
} > "$tmp/ud"
if [ -n "$ud" ]; then
  cp "$tmp/ud" "$ud"
  echo "skrev $ud: $n_gen erstattede ($(antal "$tmp/gamle") med gammel signatur), $(antal "$tmp/helt_nye") nye" >&2
else
  cat "$tmp/ud"
fi
