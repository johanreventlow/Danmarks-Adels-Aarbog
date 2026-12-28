#!/usr/bin/env bash
# Tillægskernen (#883): prøver koer-blok.zsh tillaeg-kerne fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod, en kopi af prod eller
# et rigtigt dump. Fra repo-roden:
#   bash tools/tillaeg-kerne-ddl/proev-lokalt-kerne.sh <base på PROD_SQL med den udgivne opdigtede bog> <nyt præfiks> <ny arbejdsmappe>
# Basen laves af tests/sql/test-tillaeg-bog.sh (BEHOLD=<navn>). Den læses kun (createdb -T); prøvens egne baser hedder <præfiks>_* og bevares.
# Kræver zsh og en lokal superbruger over unix-socket (PGHOST tom eller en socket-mappe).
set -euo pipefail
skabelon=${1:?base med den udgivne bog}
navn=${2:?nyt præfiks}
mappe=${3:?ny arbejdsmappe}
fail() { echo "PROEV_FEJL: $1" >&2; exit 1; }
[[ "$navn" =~ ^[a-z][a-z0-9_]{0,30}$ ]] || fail "ugyldigt præfiks"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=../../tests/sql/import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
# shellcheck source=proev-tid.sh
. tools/tillaeg-kerne-ddl/proev-tid.sh
lokal_miljoe socket
export PSQLRC=/dev/null
lokal_server postgres
[ ! -e "$mappe" ] || fail "$mappe findes allerede"
mkdir -p "$mappe"
mappe=$(cd "$mappe" && pwd)
base="${navn}_k"
ddl=tools/tillaeg-kerne-ddl
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }

printf '#!/bin/sh\necho kaldt >> "%s/kraev-kald"\n[ "$1" = kraev-frisk ] && [ ! -e "%s/gammel-kopi" ]\n' "$mappe" "$mappe" > "$mappe/kraev.sh"
chmod +x "$mappe/kraev.sh"

udskrift_ok() {  # <kaldet>: kun de tilladte former, og hverken bogens ord eller adgangskoden
  if grep -vE '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9.]+( ms)?|(OK|FEJL|STOP|BEMÆRK|Brug|HUSK)[ :].*|Næste:|zsh tools/tillaeg-kerne-ddl/koer-blok\.zsh tillaeg-.*|dropdb [a-z0-9_]+)$' "$mappe/ud-$n.txt" > "$mappe/uventet"; then
    cat "$mappe/uventet" >&2; fail "»$1« skrev en linje uden for de tilladte former"
  fi
  ! grep -qiE 'falsk-adgangskode|Karen|Testgaard|Fiktiv|Opdigtet|Eksempel|17[0-9][0-9]-|18[0-9][0-9]-' "$mappe/ud-$n.txt" || fail "»$1« skrev data fra basen eller miljøet"
}
# koer <ventet exit> <ventet tekst> <argumenter…>. Hver linje skal have en af de tilladte former; bogens ord og en falsk adgangskode må aldrig komme ud.
# Svigter en af scriptets vagter, må prøven stadig ikke kunne nå prod: hjemmemappen er tom (ingen ~/.Renviron, ingen ~/.private), og værtsnavnene findes ikke.
mkdir "$mappe/hjem"
n=0; script=$PWD/$ddl/koer-blok.zsh; miljoe=()
koer() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1))
  env HOME="$mappe/hjem" PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" TILLAEG_DDL_TEST=1 TILLAEG_DDL_PRIVAT_ROD="$mappe/privat" TILLAEG_DDL_KRAEV="$mappe/kraev.sh" \
    env ${miljoe[@]+"${miljoe[@]}"} zsh "$script" "$@" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = "$kode" ] || { cat "$mappe/ud-$n.txt" >&2; fail "»$*« gav exit $rc, ventede $kode"; }
  skrev "$tekst"
  udskrift_ok "$*"
}
# En generalprøve, der skal blive grøn. Svartiden kan godtages med TILLAEG_TID_FAKTOR (proev-tid.sh); alt andet skal være grønt.
groen() {  # <ventet tekst> <dump>
  local rc=0
  n=$((n + 1))
  env PGPASSWORD=falsk-adgangskode-4711 PGDATABASE="$base" HOME="$mappe/hjem" TILLAEG_DDL_TEST=1 TILLAEG_DDL_PRIVAT_ROD="$mappe/privat" TILLAEG_DDL_KRAEV="$mappe/kraev.sh" \
    zsh "$script" tillaeg-kerne --generalproeve "$2" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  [ "$rc" = 0 ] || svartid_godtaget "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "generalprøven blev ikke grøn"; }
  udskrift_ok generalproeve
  skrev "$1"
}
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E "$1" "$mappe/ud-$n.txt" | sed 's/^/    /'; }
katalog() { q "$base" -f $ddl/katalog.sql > "$1"; [ "$(wc -l < "$1")" -gt 3000 ] || fail "kataloget er tomt"; }
ens() { katalog "$mappe/nu"; cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | cut -c1-200 | head -10 >&2 || true; fail "$2: kataloget er ændret"; }; }
ret() { q "$base" -c BEGIN -c 'SET LOCAL session_replication_role = replica' -c "$1" -c COMMIT > /dev/null; }   # en rettelse i prøvens egen base
dump() { pg_dump -Fc -f "$1" "$base"; }

createdb -T "$skabelon" "$base"
# Bogprøvens »kendte person« er skrevet ind med navn og år uden oplysninger bag; generalprøven ville med rette stoppe ved den (prøves i trin 3).
q "$base" -c 'SELECT public.regen_person_visning(id) FROM public.person' > /dev/null
q "$base" -c 'VACUUM ANALYZE' > /dev/null
katalog "$mappe/kat-foer"
[ "$(q "$base" -c "SELECT count(*) FROM private.creation_import WHERE status = 'publiceret'")" = 1 ] || fail "skabelonen har ingen udgivet bog"

# ---------- 1. Intet andet end en lokal socket, og intet uden en frisk kopi ----------
koer 0 'OK toerloeb: ' tillaeg-kerne
koer 0 'OK toerloeb fortryd-ddl: ' tillaeg-kerne fortryd-ddl
koer 2 'Brug: ' tillaeg-kerne --ukendt
koer 2 'Brug: ' tillaeg-kerne --foer --jeg-mener-det
# Hver tilstand, der forbinder, mod hver form, der ikke er en lokal socket.
for m in PGHOST=localhost PGHOST=127.0.0.1 PGHOST=db.xjnvdhajfyrcytatnzos.eksempel.invalid PGUSER=postgres.xjnvdhajfyrcytatnzos PGHOSTADDR=127.0.0.1 PGSERVICE=findes-ikke PGSERVICEFILE=/dev/null; do
  miljoe=("$m")
  for a in --backup --foer --jeg-mener-det --efter 'fortryd-ddl --jeg-mener-det' '--generalproeve /dev/null'; do
    # shellcheck disable=SC2086
    koer 1 'STOP TILLAEG_IKKE_LOKAL' tillaeg-kerne $a
  done
done
# Prøvernes faktor på tidskravene kan ikke komme med, hverken i generalprøven eller i den rigtige kørsel.
miljoe=(TILLAEG_TID_FAKTOR=3)
for a in '' --backup --foer --jeg-mener-det --efter 'fortryd-ddl --jeg-mener-det' '--generalproeve /dev/null'; do
  # shellcheck disable=SC2086
  koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne $a
done
miljoe=(-u TILLAEG_DDL_TEST -u TILLAEG_DDL_KRAEV TILLAEG_TID_FAKTOR=3); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne --jeg-mener-det
miljoe=(TILLAEG_DDL_TEST=0); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne --foer
miljoe=(TILLAEG_DDL_TEST=); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne --jeg-mener-det
miljoe=(TILLAEG_DDL_KRAEV=); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne --jeg-mener-det
# Glemmes testflaget, mens testens øvrige flag er sat, må scriptet ikke falde til prod.
miljoe=(-u TILLAEG_DDL_TEST); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne --foer
miljoe=(-u TILLAEG_DDL_TEST -u TILLAEG_DDL_KRAEV); koer 2 'STOP TILLAEG_TESTFLAG' tillaeg-kerne --jeg-mener-det
miljoe=()
touch "$mappe/gammel-kopi"
koer 1 'STOP TILLAEG_INGEN_FRISK_KOPI' tillaeg-kerne --jeg-mener-det
koer 1 'STOP TILLAEG_INGEN_FRISK_KOPI' tillaeg-kerne fortryd-ddl --jeg-mener-det
mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
ens "$mappe/kat-foer" "trin 1"
echo "OK 1 argumenter, tørløb, kun lokal socket i alle seks tilstande, og krav om frisk kopi"

# ---------- 2. Før-kontrol, backup og generalprøve ----------
koer 0 'OK foer: ' tillaeg-kerne --foer
skrev 'BEMÆRK TILLAEG_INGEN_BACKUP'
koer 1 'FEJL TB_FOER_FINDES' tillaeg-binding --foer
koer 1 'FEJL VERIFY_FAILED: tillaeg-kerne' tillaeg-kerne --efter
koer 0 'OK backup: ' tillaeg-kerne --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' tillaeg-kerne --foer
groen 'OK fortryd_ens: ' "$dump"
for t in 'OK visning: ' 'OK efter_kerne: ' 'OK katalog: ' 'OK gaest: ' 'OK fortryd_ens: ' 'OK rundtur_foer: ' 'OK rundtur_efter: ' 'ANTAL importer_fortrudt_helt 1' 'ANTAL visning_afviger 0'; do skrev "$t"; done
# De øvrige forskelle er ikke blokkens: kontraktversion 2 lukker 20 gamle skrivefunktioner, og to triggere får andre parenteser, når et dump læses ind.
grep -qE '^ANTAL katalog_oevrige_forskelle_fra_schema 44$' "$mappe/ud-$n.txt" || fail "basen afviger på en ny måde fra schema.sql efter blokken"
vis '^(MAAL|ANTAL (laas|katalog|visning|anon|authenticated|importer|gp))'
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve med bogens fortrydelse før og efter blokken"

# ---------- 3. Generalprøven stopper, når kopien ikke er i orden ----------
person=$(q "$base" -c "SELECT min(id) FROM public.person WHERE visning_foedt IS NOT NULL")
ret "UPDATE public.person SET visning_foedt = '1066' WHERE id = $person"; dump "$mappe/visning.dump"
koer 1 'STOP TILLAEG_GP_VISNING' tillaeg-kerne --generalproeve "$mappe/visning.dump"; skrev 'FEJL TK_GP_VISNING: 1'; skrev 'ANTAL visning_afviger_livsdatoer 1'
q "$base" -c "SELECT public.regen_person_visning($person)" > /dev/null
ret "UPDATE private.creation_import SET status = 'skjult igen'"; dump "$mappe/skjult.dump"
koer 1 'FEJL TK_FOER_SKJULT' tillaeg-kerne --generalproeve "$mappe/skjult.dump"
koer 1 'FEJL TK_FOER_SKJULT' tillaeg-kerne --foer
koer 1 'STOP TILLAEG_RULLET_TILBAGE' tillaeg-kerne --jeg-mener-det; skrev 'FEJL TK_FOER_SKJULT'
ret "UPDATE private.creation_import SET status = 'publiceret'"
# Er fristen for at fortryde lukket (en rettelse i en af bogens personer, eller 14 dage), siger den det; det er hverken rødt eller tavst grønt.
ret "UPDATE private.creation_import SET vindue_lukket_at = now(), vindue_lukket_grund = 'proeve'"; dump "$mappe/lukket.dump"
groen 'BEMÆRK TILLAEG_INGEN_FORTRYDELIG' "$mappe/lukket.dump"
ret "UPDATE private.creation_import SET vindue_lukket_at = NULL, vindue_lukket_grund = NULL"
koer 1 'STOP TILLAEG_GP_DUMP' tillaeg-kerne --generalproeve "$mappe/findes-ikke.dump"
ens "$mappe/kat-foer" "trin 3"
echo "OK 3 generalprøven stopper ved en gammel visning, en skjult bog og et dump, der mangler; en lukket fortrydelse nævnes"

# ---------- 4. Udrulning, mens en læser holder en af tabellerne, og efterkontrol ----------
laeser() { q "$base" -c 'BEGIN' -c 'SELECT count(*) FROM private.reimport_event' -c 'SELECT pg_sleep(7)' -c 'COMMIT' > /dev/null & sleep 0.5; }
laeser; koer 0 'OK udrulning: ' tillaeg-kerne --jeg-mener-det; wait
! grep -qx 'ANTAL udrulning_forsoeg 1' "$mappe/ud-$n.txt" || fail "udrulningen ventede ikke på læseren"
vis '^(MAAL|ANTAL (udrulning|laas))'
katalog "$mappe/kat-efter"
koer 1 'FEJL TK_FOER_FINDES' tillaeg-kerne --foer
koer 1 'FEJL TK_FOER_FINDES' tillaeg-kerne --jeg-mener-det
ens "$mappe/kat-efter" "anden udrulning"
koer 0 'OK efter: ' tillaeg-kerne --efter
skrev 'OK katalog: det, blokken ændrede på kopien, er også ændret'; skrev 'OK gaest: '; skrev 'OK efter_kerne: '
# Efterkontrollen ser en rettighed for meget, en gammel krop og en profil, der mangler.
q "$base" -c 'GRANT SELECT ON private.tillaeg_udgivelse TO authenticated'
koer 1 'FEJL VERIFY_FAILED: tillaeg-kerne' tillaeg-kerne --efter
q "$base" -c 'REVOKE SELECT ON private.tillaeg_udgivelse FROM authenticated'
q "$base" -c 'GRANT EXECUTE ON FUNCTION public.red_tillaeg_afslut(uuid) TO anon'
koer 1 'FEJL VERIFY_FAILED: tillaeg-kerne' tillaeg-kerne --efter
q "$base" -c 'REVOKE EXECUTE ON FUNCTION public.red_tillaeg_afslut(uuid) FROM anon'
# En indstilling, verify-enheden ikke ser på: det ser kun sammenligningen med generalprøvens kopi.
q "$base" -c 'ALTER FUNCTION private.tillaeg_grunde() COST 99'
koer 1 'STOP TILLAEG_KATALOG' tillaeg-kerne --efter
q "$base" -c 'ALTER FUNCTION private.tillaeg_grunde() COST 100'
profil() { ret "UPDATE private.creation_import SET (profiles, profiles_sha256) = (SELECT p, private.reimport_canonical_json_sha256(p) FROM (SELECT $1) x(p))"; }
profil "jsonb_set(profiles, '{0,profile_id}', '\"findes-ikke\"')"
koer 1 'FEJL TK_EFTER_PROFIL' tillaeg-kerne --efter
# En import, der er et tillæg: opsætningen kan læses, men så er blokken ikke lige lagt på.
ret "INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT i.source_id, 'px-tillaeg', '1', private.reimport_canonical_json_sha256(c), c FROM private.creation_import i, LATERAL (SELECT jsonb_build_object('citation_label_template','{page_from}',
    'extractor_version','1','observation_extraction_method','x','rendition_key','x','rendition_kind','x','rendition_metadata','{}'::jsonb,'run_key_prefix','x','schema_version','1','tillaeg',
    jsonb_build_object('grundlag',NULL,'bogtekst','ingen','praedikater',(SELECT jsonb_build_array(min(praedikat)) FROM private.tillaeg_praedikater())))) x(c)"
profil "(SELECT jsonb_build_array(jsonb_build_object('profile_id',profile_id,'profile_sha256',profile_sha256)) FROM private.reimport_writer_profile WHERE profile_id = 'px-tillaeg')"
koer 1 'FEJL TK_EFTER_TILLAEG' tillaeg-kerne --efter
koer 1 'FEJL TK_FORTRYD_BRUGT' tillaeg-kerne fortryd-ddl --jeg-mener-det
ret "DELETE FROM private.reimport_writer_profile WHERE profile_id = 'px-tillaeg'"
profil "$(q "$skabelon" -c "SELECT quote_literal(profiles::text) FROM private.creation_import")::jsonb"
koer 0 'OK efter: ' tillaeg-kerne --efter
ens "$mappe/kat-efter" "efterkontrollens prøver"
echo "OK 4 udrulning mens en læser holder låsen, genkørsel og efterkontrol"

# ---------- 5. Tilbagerulningen: aldrig når et tillæg er begyndt; ellers præcis som før ----------
ret "INSERT INTO private.tillaeg_udgivelse(import_id, xid, formaal, profiler, maal, tilstand, visning) VALUES (gen_random_uuid(), pg_current_xact_id(), 'udgiv', '{}', '{}', '{}', '{}')"
# Beviset er midlertidigt og altid slettet igen, når en udgivelse er gemt; en række udefra er en fejl, som allerede verify-enheden siger nej til.
koer 1 'FEJL VERIFY_FAILED: tillaeg-kerne' tillaeg-kerne --efter
koer 1 'FEJL TK_FORTRYD_BRUGT' tillaeg-kerne fortryd-ddl --jeg-mener-det
ens "$mappe/kat-efter" "den afviste tilbagerulning"
ret "DELETE FROM private.tillaeg_udgivelse"
laeser; koer 0 'OK fortryd-ddl: ' tillaeg-kerne fortryd-ddl --jeg-mener-det; wait
vis '^(MAAL|ANTAL (fortryd|laas))'
grep -qx 'ANTAL fortryd_ddl_forsoeg [2-9]' "$mappe/ud-$n.txt" || fail "tilbagerulningen prøvede ikke igen, mens en læser holdt låsen"
ens "$mappe/kat-foer" "tilbagerulningen"
koer 0 'OK fortryd-ddl: ' tillaeg-kerne fortryd-ddl --jeg-mener-det
ens "$mappe/kat-foer" "tilbagerulningen igen"
koer 0 'OK foer: ' tillaeg-kerne --foer
koer 0 'OK udrulning: ' tillaeg-kerne --jeg-mener-det
ens "$mappe/kat-efter" "udrulningen igen"
echo "OK 5 tilbagerulning: afvist, når et tillæg er begyndt; ellers er kataloget præcis som før, og blokken kan lægges på igen"
echo "Baserne bevares: ${navn}_*"
echo "OK proev-lokalt-kerne"
