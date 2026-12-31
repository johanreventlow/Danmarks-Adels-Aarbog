#!/usr/bin/env bash
# Nye børn og ægtefæller i et tillæg (#883): prøver koer-blok.zsh tillaeg-nye-personer fra ende til anden på en LOKAL base med opdigtede data. Aldrig mod prod,
# en kopi af prod eller et rigtigt dump. Fra repo-roden:
#   bash tools/tillaeg-kerne-ddl/proev-lokalt-nye.sh <base på PROD_SQL med den udgivne opdigtede bog> <nyt præfiks> <ny arbejdsmappe>
# Skabelonen er den samme som til proev-lokalt-kerne.sh; prøven lægger selv kernen på med kørescriptet. Skabelonen læses kun; prøvens egne baser hedder
# <præfiks>_* og bevares. Det, de to blokke har til fælles (kopien, der ikke er hel, de øvrige forbindelsesvagter, afbrydelserne under COMMIT), prøver
# proev-lokalt-kerne.sh; her prøves det, der er blokkens eget. Kræver zsh og en lokal superbruger over unix-socket.
set -euo pipefail
skabelon=${1:?base med den udgivne bog}
navn=${2:?nyt præfiks}
mappe=${3:?ny arbejdsmappe}
blok=tillaeg-nye-personer sha_navn=SHA_NYE_BLOK
# shellcheck source=proev-lokalt-faelles.sh
. tools/tillaeg-kerne-ddl/proev-lokalt-faelles.sh || { echo "PROEV_FEJL: kør fra repo-roden" >&2; exit 1; }

createdb -T "$skabelon" "$base"
q "$base" -c 'SELECT public.regen_person_visning(id) FROM public.person' > /dev/null
q "$base" -c 'VACUUM ANALYZE' > /dev/null
katalog "$mappe/kat-prod"
[ "$(q "$base" -c "SELECT count(*) FROM private.creation_import WHERE status = 'publiceret'")" = 1 ] || fail "skabelonen har ingen udgivet bog"
data() { pg_dump --data-only --schema=public --schema=private "$base" 2> /dev/null | grep -vE '^.(un)?restrict ' | LC_ALL=C sort | shasum -a 256; }   # hver række i begge skemaer
import=$(q "$base" -c "SELECT id FROM private.creation_import WHERE status = 'publiceret'")

# ---------- 1. Argumenter, og kernen skal være der først ----------
koer 0 'OK toerloeb: ' $blok
koer 0 'OK toerloeb fortryd-ddl: ' $blok fortryd-ddl
koer 2 'Brug: ' $blok --ukendt
for a in --backup --foer --jeg-mener-det --efter 'fortryd-ddl --jeg-mener-det' '--generalproeve /dev/null'; do
  # shellcheck disable=SC2086
  { miljoe=(PGHOST=localhost); koer 1 'STOP TILLAEG_IKKE_LOKAL' $blok $a; miljoe=(TILLAEG_TID_FAKTOR=3); koer 2 'STOP TILLAEG_TESTFLAG' $blok $a
    miljoe=(-u TILLAEG_DDL_TEST); koer 2 'STOP TILLAEG_TESTFLAG' $blok $a; }
done
miljoe=()
touch "$mappe/gammel-kopi"
koer 1 'STOP TILLAEG_INGEN_FRISK_KOPI' $blok --jeg-mener-det
koer 1 'STOP TILLAEG_INGEN_FRISK_KOPI' $blok fortryd-ddl --jeg-mener-det
mv "$mappe/gammel-kopi" "$mappe/gammel-kopi-brugt"
koer 1 'FEJL TN_FOER_FORGAENGER: tillaeg-kerne' $blok --foer; nulevende foer
koer 1 'STOP TILLAEG_RULLET_TILBAGE' $blok --jeg-mener-det; skrev 'FEJL TN_FOER_FORGAENGER: tillaeg-kerne'
ens "$mappe/kat-prod" "trin 1"
# Kernens egen generalprøve først, som i prod, så dens --efter har et katalog at sammenligne med.
koer 0 'OK backup: ' tillaeg-kerne --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
blok=tillaeg-kerne sha_navn=SHA_KERNE_BLOK groen 'OK fortryd_ens: ' "$dump"
koer 0 'OK udrulning: ' tillaeg-kerne --jeg-mener-det
koer 0 'OK efter: ' tillaeg-kerne --efter; skrev 'OK katalog: det, blokken ændrede på kopien, er også ændret'
katalog "$mappe/kat-kerne"; data > "$mappe/data"
echo "OK 1 argumenter, tørløb, kun lokal socket, krav om frisk kopi, og blokken nægter uden kernen"

# ---------- 2. Før-kontrol, backup og generalprøve ----------
koer 0 'OK foer: ' $blok --foer; skrev 'BEMÆRK TILLAEG_INGEN_BACKUP'
# Verify-enheden alene er grøn uden blokken, for den kører også i CI på andre udgaver. Kørescriptet skal alligevel sige nej: udskriften har ikke antallet.
koer 1 'STOP TILLAEG_EFTER: verify-enheden er ikke grøn' $blok --efter; skrev 'FEJL TILLAEG_OK_MANGLER'
koer 0 'OK backup: ' $blok --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' $blok --foer
groen 'OK fortryd_ens: ' "$dump"
for t in 'OK visning: ' 'OK efter_nye: ' 'OK katalog: ' 'OK gaest: ' 'OK fortryd_ens: ' 'OK rundtur_foer: ' 'OK rundtur_efter: ' 'ANTAL importer_fortrudt_helt 1' 'ANTAL visning_afviger 0'; do skrev "$t"; done
afvigelser_ok $ddl/kendte-afvigelser.txt; skrev 'OK raekketal: alle '
! grep -qE '^ANTAL laas_(Access|Exclusive)' "$mappe/ud-$n.txt" || fail "blokken låser en tabel mod læsning"
kopi=$(sed -n 's/^dropdb //p' "$mappe/ud-$n.txt"); [ -n "$kopi" ] || fail "generalprøven nævner ikke kopien"
vis '^(MAAL|ANTAL (laas|katalog|visning|importer|gp))'
ens "$mappe/kat-kerne" "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve med bogens fortrydelse før og efter blokken"

# ---------- 3. Generalprøven og før-kontrollen siger nej ----------
ret "UPDATE private.creation_import SET status = 'skjult igen'"; dump "$mappe/skjult.dump"
koer 1 "FEJL TN_FOER_IMPORT: " $blok --generalproeve "$mappe/skjult.dump"
koer 1 'FEJL TN_FOER_IMPORT: ' $blok --foer; nulevende foer
koer 1 'STOP TILLAEG_RULLET_TILBAGE' $blok --jeg-mener-det; skrev 'FEJL TN_FOER_IMPORT: '; nulevende udrulning
ret "UPDATE private.creation_import SET status = 'publiceret'"
falsk laase:tx;  koer 1 'STOP TILLAEG_LAASE: uventede låse til COMMIT: laas_AccessExclusiveLock_person' $blok --generalproeve "$dump"; skrev 'STOP TILLAEG_LAAS_LANG'
falsk gaest;   koer 1 'STOP TILLAEG_GAEST: gæst eller medlem ser noget andet efter blokken' $blok --generalproeve "$dump"
falsk fortryd; koer 1 'STOP TILLAEG_GP_FORTRYD_IMPORT: fortrydelsen af en udgivet import er ikke den samme' $blok --generalproeve "$dump"
falsk rundtur; koer 1 'STOP TILLAEG_GP_RUNDTUR' $blok --generalproeve "$dump"
falsk katalog; koer 1 'STOP TILLAEG_GP_KATALOG' $blok --generalproeve "$dump"; skrev '(1 linjer for meget, 0'
miljoe=()
# Noget, blokken bruger, er anderledes i basen: det bliver til et forslag, og før-kontrollen siger nej.
q "$base" -c 'ALTER FUNCTION private.import_personer(uuid) STRICT'; dump "$mappe/afvig.dump"
koer 1 'STOP TILLAEG_GP_AFVIGELSE' $blok --generalproeve "$mappe/afvig.dump"; skrev 'FEJL TN_FOER_TILSTAND: private.import_personer(uuid)='
forslag=$(sed -n 's/.*Forslag til linjer: \([^ ]*\) .*/\1/p' "$mappe/ud-$n.txt")
[ "$(grep -cE '^foer[|]private.import_personer.uuid.[|][0-9a-f]{32}[|][0-9a-f]{32}[|]$' "$forslag")" = 1 ] || { cat "$forslag" >&2; fail "forslaget nævner ikke funktionen"; }
koer 1 'FEJL TN_FOER_TILSTAND: private.import_personer(uuid)=' $blok --foer
q "$base" -c 'ALTER FUNCTION private.import_personer(uuid) CALLED ON NULL INPUT'
[ -z "$(ls "$privat" | grep "^katalog-aendret-$blok-")" ] || fail "en rød generalprøve gemte det katalog, --efter bruger"
ens "$mappe/kat-kerne" "trin 3"; data | cmp - "$mappe/data" || fail "trin 3 ændrede data"
groen 'OK fortryd_ens: ' "$dump"     # en grøn igen, så --efter har et katalog at sammenligne med
echo "OK 3 generalprøven stopper ved en skjult bog, en uventet lås, en ændret gæst, fortrydelse, rundtur eller katalog og en ny afvigelse"

# ---------- 4. Udrulning og efterkontrol ----------
koer 0 'OK udrulning: ' $blok --jeg-mener-det
vis '^(MAAL|ANTAL (udrulning|laas))'
! grep -q '^ANTAL laas_' "$mappe/ud-$n.txt" || fail "udrulningen låste en tabel"
katalog "$mappe/kat-nye"; data | cmp - "$mappe/data" || fail "udrulningen ændrede data"
koer 1 'FEJL TN_FOER_FINDES' $blok --foer
koer 1 'FEJL TN_FOER_FINDES' $blok --jeg-mener-det
ens "$mappe/kat-nye" "anden udrulning"
koer 0 'OK efter: ' $blok --efter
skrev 'OK katalog: det, blokken ændrede på kopien, er også ændret'; skrev 'OK gaest: '; skrev 'OK efter_nye: '
koer 1 'STOP TILLAEG_KATALOG' tillaeg-kerne --efter     # kernens kontrol ser den nye bloks funktioner; derfor siger runbooken, at den ikke skal køres nu
# En rettighed for meget; en, der mangler; en manglende funktion; en indstilling, kun sammenligningen med kopien ser; og en opsætning, der ikke kan læses.
q "$base" -c 'GRANT EXECUTE ON FUNCTION private.tillaeg_ny(uuid,text) TO authenticated'
koer 1 'FEJL VERIFY_FAILED: tillaeg-nye-personer' $blok --efter
q "$base" -c 'REVOKE EXECUTE ON FUNCTION private.tillaeg_ny(uuid,text) FROM authenticated'
# Rollekontrollen lader først gæsten igennem, så kun medlemmet. Ændringen rulles tilbage.
for par in 'gæst:false' 'medlem:auth.uid() IS NULL'; do
  q "$base" -c BEGIN -c "CREATE OR REPLACE FUNCTION private.require_reimport_writer_editor() RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS
    'BEGIN IF ${par#*:} THEN RAISE EXCEPTION ''REIMPORT_WRITER_ROLE_FORBIDDEN''; END IF; RETURN NULL; END'" -f $ddl/efter-tillaeg-nye-personer.sql -c ROLLBACK > "$mappe/efter-fil" 2>&1 || true
  grep -qE "TN_EFTER_ADGANG: ${par%%:*}\$" "$mappe/efter-fil" || { tail -3 "$mappe/efter-fil" >&2; fail "efterkontrollen ser ikke, at rollekontrollen lader en ${par%%:*} komme igennem"; }
done
q "$base" -c 'ALTER FUNCTION private.tillaeg_ny(uuid,text) COST 99'
koer 1 'STOP TILLAEG_KATALOG' $blok --efter
q "$base" -c 'ALTER FUNCTION private.tillaeg_ny(uuid,text) COST 100'
profil() { ret "UPDATE private.creation_import SET (profiles, profiles_sha256) = (SELECT p, private.reimport_canonical_json_sha256(p) FROM (SELECT $1) x(p)) WHERE id = '$import'"; }
profil "jsonb_set(profiles, '{0,profile_id}', '\"findes-ikke\"')"
koer 1 "FEJL TN_EFTER_PROFIL: $import" $blok --efter
profil "$(q "$skabelon" -c "SELECT quote_literal(profiles::text) FROM private.creation_import WHERE id = '$import'")::jsonb"
koer 0 'OK efter: ' $blok --efter
ens "$mappe/kat-nye" "efterkontrollens prøver"; data | cmp - "$mappe/data" || fail "efterkontrollens prøver ændrede data"
echo "OK 4 udrulning uden låse, genkørsel og efterkontrol"

# ---------- 5. Tilbagerulningen ----------
koer 1 'FEJL TK_FORTRYD_DRIFT' tillaeg-kerne fortryd-ddl --jeg-mener-det     # kernen først ville efterlade blokken uden det, den bygger på
ret "UPDATE private.creation_import SET status = 'skjult igen'"
koer 1 "FEJL TN_FORTRYD_IMPORT: $import" $blok fortryd-ddl --jeg-mener-det; nulevende fortryd-ddl
ret "UPDATE private.creation_import SET status = 'publiceret'"
kort="INSERT INTO private.creation_import_disposition SELECT (jsonb_populate_record(d, jsonb_build_object('id', gen_random_uuid(), 'noegle', 'opdigtet', 'art', 'identitet', 'vaerdi', '{\"foraeldre\":[]}'::jsonb))).* FROM private.creation_import_disposition d LIMIT 1"
ret "$kort"
koer 1 'FEJL TN_FORTRYD_BRUGT: kort 1' $blok fortryd-ddl --jeg-mener-det
ret "DELETE FROM private.creation_import_disposition WHERE noegle = 'opdigtet'"
# En anden skriver en ny person, mens tilbagerulningen kører, og gemmer først, når den venter på låsen: så ser den det alligevel.
q "$base" -c BEGIN -c 'SET LOCAL session_replication_role = replica' -c "$kort" -c "DO \$\$ BEGIN
  FOR i IN 1..3000 LOOP EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE relation = 'private.creation_import_disposition'::regclass AND NOT granted); PERFORM pg_sleep(0.01); END LOOP; END \$\$" -c COMMIT > /dev/null & samtidig=$!
sleep 0.5
koer 1 'FEJL TN_FORTRYD_BRUGT: kort 1' $blok fortryd-ddl --jeg-mener-det; wait "$samtidig"
grep -qx 'ANTAL fortryd_ddl_forsoeg [1-9]' "$mappe/ud-$n.txt" || fail "tilbagerulningen nåede ikke at vente på den anden"
ret "DELETE FROM private.creation_import_disposition WHERE noegle = 'opdigtet'"
ens "$mappe/kat-nye" "de afviste tilbagerulninger"; data | cmp - "$mappe/data" || fail "de afviste tilbagerulninger ændrede data"
# Den låser kun mod skrivning: en læser midt i en transaktion holder den ikke op.
q "$base" -c BEGIN -c 'SELECT count(*) FROM private.reimport_event' -c 'SELECT pg_sleep(5)' -c COMMIT > /dev/null & laeser=$!
sleep 0.5; koer 0 'OK fortryd-ddl: ' $blok fortryd-ddl --jeg-mener-det
grep -qx 'ANTAL fortryd_ddl_forsoeg 1' "$mappe/ud-$n.txt" || fail "tilbagerulningen ventede på en læser"
wait "$laeser"; vis '^(MAAL|ANTAL (fortryd|laas))'
ens "$mappe/kat-kerne" "tilbagerulningen"; data | cmp - "$mappe/data" || fail "tilbagerulningen ændrede data"
koer 0 'OK fortryd-ddl: ' $blok fortryd-ddl --jeg-mener-det
ens "$mappe/kat-kerne" "tilbagerulningen igen"
koer 0 'OK foer: ' $blok --foer
koer 0 'OK efter: ' tillaeg-kerne --efter; skrev 'OK katalog: det, blokken ændrede på kopien, er også ændret'     # kernen er hel igen
koer 0 'OK udrulning: ' $blok --jeg-mener-det
ens "$mappe/kat-nye" "udrulningen igen"
koer 0 'OK fortryd-ddl: ' $blok fortryd-ddl --jeg-mener-det
koer 0 'OK fortryd-ddl: ' tillaeg-kerne fortryd-ddl --jeg-mener-det
ens "$mappe/kat-prod" "begge tilbagerulninger, den nyeste først"
echo "OK 5 tilbagerulning: afvist efter en ny person og ved en åben import; ellers er kataloget præcis kernens, og kernen kan rulles tilbage bagefter"
echo "Baserne bevares: ${navn}_*"
echo "OK proev-lokalt-nye"
