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
blok=tillaeg-kerne sha_navn=SHA_KERNE_BLOK
# shellcheck source=proev-lokalt-faelles.sh
. tools/tillaeg-kerne-ddl/proev-lokalt-faelles.sh || { echo "PROEV_FEJL: kør fra repo-roden" >&2; exit 1; }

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
[ -z "$(ls "$privat" | grep '[.]fejl[.]txt$')" ] || fail "en grøn kørsel efterlod en fejlfil"
koer 1 'FEJL TB_FOER_FINDES' tillaeg-binding --foer
koer 1 'FEJL VERIFY_FAILED: tillaeg-kerne' tillaeg-kerne --efter; nulevende verify
koer 0 'OK backup: ' tillaeg-kerne --backup
dump=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt")
koer 0 'OK backup_passer' tillaeg-kerne --foer
groen 'OK fortryd_ens: ' "$dump"
for t in 'OK visning: ' 'OK efter_kerne: ' 'OK katalog: ' 'OK gaest: ' 'OK fortryd_ens: ' 'OK rundtur_foer: ' 'OK rundtur_efter: ' 'ANTAL importer_fortrudt_helt 1' 'ANTAL visning_afviger 0'; do skrev "$t"; done
# De øvrige forskelle er ikke blokkens: kontraktversion 2 giver 20 gamle skrivefunktioner andre rettigheder end schema.sql (14 er åbne for authenticated eller
# service_role, 6 er lukkede), og to triggere får andre parenteser, når et dump læses ind.
afvigelser_ok $ddl/kendte-afvigelser.txt; skrev 'OK raekketal: alle '
kopi=$(sed -n 's/^dropdb //p' "$mappe/ud-$n.txt")
[ -n "$kopi" ] || fail "generalprøven nævner ikke kopien"
# Det, kontrollerne skrev på kopien, er rullet tilbage: hver person ligger, hvor dumpet lagde den. Og kopien har fået sin statistik.
[ "$(q "$kopi" -c 'SELECT max((ctid::text::point)[1]) = count(*) AND max((ctid::text::point)[0]) = 0 FROM public.person')" = t ] || fail "en af generalprøvens kontroller er gemt på kopien"
[ "$(q "$kopi" -c 'SELECT count(*) > 80 FROM pg_stat_user_tables WHERE last_analyze IS NOT NULL')" = t ] || fail "kopien har ingen statistik"
# Fejlfilerne er væk efter en grøn prøve, og alt andet kan kun ejeren læse.
if grep -q '^OK generalproeve: ' "$mappe/ud-$n.txt"; then [ -z "$(ls "$privat" | grep -E '(^|-)gp.*[.]fejl[.]txt$')" ] || fail "generalprøvens fejlfiler er ikke slettet"
  skrev "HUSK: dumpet $dump rummer oplysninger om nulevende"; skrev "HUSK: kopien $kopi "; fi
[ -z "$(find "$privat" -type f ! -perm 600)$(find "$privat" -type d ! -perm 700)" ] || fail "en fil eller mappe kan læses af andre"
vis '^(MAAL|ANTAL (laas|katalog|visning|anon|authenticated|importer|gp))'
# En generalprøve, der ikke kan begynde, rører ikke det katalog, den sidste grønne gemte til --efter.
falsk plads; koer 1 'STOP TILLAEG_GP_PLADS' tillaeg-kerne --generalproeve "$dump"; miljoe=()
[ -n "$(ls "$privat" | grep '^katalog-aendret-')" ] || fail "en prøve, der ikke begyndte, slettede kataloget fra den sidste grønne"
ens "$mappe/kat-foer" "trin 2"
echo "OK 2 før-kontrol, backup og generalprøve med bogens fortrydelse før og efter blokken"

# ---------- 3. Generalprøven stopper, når kopien ikke er i orden ----------
person=$(q "$base" -c "SELECT min(id) FROM public.person WHERE visning_foedt IS NOT NULL")
ret "UPDATE public.person SET visning_foedt = '1066' WHERE id = $person"; dump "$mappe/visning.dump"
koer 1 'STOP TILLAEG_GP_VISNING' tillaeg-kerne --generalproeve "$mappe/visning.dump"; skrev 'FEJL TK_GP_VISNING: 1'; skrev 'ANTAL visning_afviger_livsdatoer 1'
q "$base" -c "SELECT public.regen_person_visning($person)" > /dev/null
ret "UPDATE private.creation_import SET status = 'skjult igen'"; dump "$mappe/skjult.dump"
koer 1 'FEJL TK_FOER_SKJULT' tillaeg-kerne --generalproeve "$mappe/skjult.dump"
koer 1 'FEJL TK_FOER_SKJULT' tillaeg-kerne --foer; nulevende foer
koer 1 'STOP TILLAEG_RULLET_TILBAGE' tillaeg-kerne --jeg-mener-det; skrev 'FEJL TK_FOER_SKJULT'; nulevende udrulning
ret "UPDATE private.creation_import SET status = 'publiceret'"
koer 1 'STOP TILLAEG_GP_DUMP' tillaeg-kerne --generalproeve "$mappe/findes-ikke.dump"
# Kopien er ikke hel: en tabels rækker mangler, en regel i public kom ikke med, tallene passer ikke eller findes ikke.
q "$base" -c "ALTER TABLE public.change_event ADD CONSTRAINT proeve CHECK (current_database() !~ '_gp_')"; dump "$mappe/copy.dump"
koer 1 'STOP TILLAEG_GP_RESTORE' tillaeg-kerne --generalproeve "$mappe/copy.dump"; skrev 'FEJL TILLAEG_GP_COPY: en tabels rækker kom ikke med: change_event'
nulevende gp-restore
q "$base" -c 'ALTER TABLE public.change_event DROP CONSTRAINT proeve'
ret "INSERT INTO public.family_member(family_id, person_id, rolle) SELECT min(family_id), -4711, 'barn' FROM public.family_member"; dump "$mappe/regel.dump"
koer 1 'STOP TILLAEG_GP_RESTORE' tillaeg-kerne --generalproeve "$mappe/regel.dump"; skrev 'FEJL TILLAEG_GP_RESTORE_POST: FK CONSTRAINT public family_member'
ret "DELETE FROM public.family_member WHERE person_id = -4711"
cp "$dump" "$mappe/tal.dump"; sed 's/^\(ANTAL raekker_public.person\) .*/\1 4711/' "$dump.antal" > "$mappe/tal.dump.antal"
koer 1 'STOP TILLAEG_GP_ANTAL' tillaeg-kerne --generalproeve "$mappe/tal.dump"; skrev 'FEJL TILLAEG_GP_ANTAL: i dumpet raekker_public.person 4711'
cp "$dump" "$mappe/uden.dump"; koer 1 'STOP TILLAEG_GP_ANTAL' tillaeg-kerne --generalproeve "$mappe/uden.dump"
# En fejl i Supabases egne skemaer er i orden (den prøve fortsætter til de falske låse nedenfor); den samme fejl i private er ikke.
falsk 'post:TABLE private creation_import'
koer 1 'STOP TILLAEG_GP_RESTORE' tillaeg-kerne --generalproeve "$dump"; skrev 'FEJL TILLAEG_GP_RESTORE_POST: TABLE private creation_import'
falsk 'post:TABLE auth users'; miljoe+=(PATH="$mappe/falsk2:$mappe/falsk:$PATH")
mkdir "$mappe/falsk2"; sed 's/\$FALSK/laase:tx/g' "$mappe/falsk/psql" > "$mappe/falsk2/psql"; chmod +x "$mappe/falsk2/psql"
koer 1 'STOP TILLAEG_LAASE: uventede låse til COMMIT: laas_AccessExclusiveLock_person' tillaeg-kerne --generalproeve "$dump"
skrev 'ANTAL restore_fejl 1'; skrev 'STOP TILLAEG_LAAS_LANG'; skrev 'laas_til_commit 5000.0 ms'
# Hver sammenligning i generalprøven, når det, den ser, er lidt anderledes.
falsk gaest;   koer 1 'STOP TILLAEG_GAEST: gæst eller medlem ser noget andet efter blokken' tillaeg-kerne --generalproeve "$dump"
falsk fortryd; koer 1 'STOP TILLAEG_GP_FORTRYD_IMPORT: fortrydelsen af en udgivet import er ikke den samme' tillaeg-kerne --generalproeve "$dump"
falsk rundtur; koer 1 'STOP TILLAEG_GP_RUNDTUR' tillaeg-kerne --generalproeve "$dump"
falsk katalog; koer 1 'STOP TILLAEG_GP_KATALOG' tillaeg-kerne --generalproeve "$dump"; skrev '(1 linjer for meget, 0'
# Afbrudt, mens den friske base bygges: begge baser nævnes.
falsk frisk; koer 143 'HUSK: hjælpebasen ' tillaeg-kerne --generalproeve "$dump"
frisk=$(sed -n 's/^dropdb \(.*_frisk\)$/\1/p' "$mappe/ud-$n.txt"); [ -n "$frisk" ] && dropdb "$frisk" || fail "hjælpebasen nævnes ikke til sletning"
falsk ulaeselig; koer 1 'STOP TILLAEG_BACKUP: dumpet kan ikke læses igen' tillaeg-kerne --backup; skrev 'HUSK: backuppen blev ikke færdig'; nulevende backup
falsk gammel; koer 1 'STOP TILLAEG_FORBINDELSE: psql er version 14' tillaeg-kerne --foer
miljoe=()
# En rød generalprøve efterlader intet katalog, som --efter kunne sammenligne med.
[ -z "$(ls "$privat" | grep '^katalog-aendret-')" ] || fail "en rød generalprøve gemte det katalog, --efter bruger"
# En ny afvigelse stopper og bliver til et forslag uden data; den gælder først, når nogen har begrundet den og kørt synk.py.
q "$base" -c "COMMENT ON FUNCTION private.import_daekning(uuid) IS 'proeve'"; dump "$mappe/afvig1.dump"
koer 1 'STOP TILLAEG_GP_AFVIGELSE' tillaeg-kerne --generalproeve "$mappe/afvig1.dump"; skrev 'FEJL TK_FOER_TILSTAND: private.import_daekning(uuid)='
forslag=$(sed -n 's/.*Forslag til linjer: \([^ ]*\) .*/\1/p' "$mappe/ud-$n.txt")
[ "$(grep -cE '^foer[|]private.import_daekning.uuid.[|][0-9a-f]{32}[|][0-9a-f]{32}[|]$' "$forslag")" = 1 ] && [ "$(grep -vc '^#' "$forslag")" = 1 ] || { cat "$forslag" >&2; fail "forslaget er ikke den ene linje"; }
koer 1 'FEJL TK_FOER_TILSTAND: private.import_daekning(uuid)=' tillaeg-kerne --foer
co=$mappe/co; mkdir -p "$co/$ddl" "$co/tools/bogtekst-sletning-ddl" "$co/docs/runbooks" "$co/tests/sql"
cp tests/sql/evidence-promotion-bootstrap.sql tests/sql/inspect-catalog-parity.sql "$co/tests/sql/"
cp $ddl/*.* "$co/$ddl/"; cp tools/bogtekst-sletning-ddl/synk.py "$co/tools/bogtekst-sletning-ddl/"; cp docs/runbooks/2026-12-28-tillaeg-{kerne,nye-personer}-ddl-fortryd.sql "$co/docs/runbooks/"
cp schema.sql db-migrations.sql db-rls.sql db-verify.sql "$co/"
git init -q "$co"; echo "$(cd "$(git rev-parse --git-common-dir)" && pwd)/objects" > "$co/.git/objects/info/alternates"
# Prods egne afvigelser føjes til listen senere; sådan en linje må ikke gøre prøven rød, og en ny afvigelse skal stadig stoppe.
echo 'katalog|fn kun_i_prod()|0123456789abcdef0123456789abcdef|-|prod: en opdigtet funktion, som kun prod har' >> "$co/$ddl/kendte-afvigelser.txt"
grep '^foer' "$forslag" >> "$co/$ddl/kendte-afvigelser.txt"
! python3 "$co/$ddl/synk.py" > /dev/null 2>&1 || fail "synk.py godtog en afvigelse uden begrundelse"
sed -i.bak '$s/$/en opdigtet begrundelse, som er lang nok/' "$co/$ddl/kendte-afvigelser.txt"
python3 "$co/$ddl/synk.py" > "$mappe/synk.txt" 2>&1 || { cat "$mappe/synk.txt" >&2; fail "synk.py nægtede en begrundet afvigelse"; }
kunprod=$(grep -c '^katalog|.*|prod: ' "$co/$ddl/kendte-afvigelser.txt")
script=$co/$ddl/koer-blok.zsh; koer 0 'OK foer: ' tillaeg-kerne --foer
q "$base" -c 'COMMENT ON FUNCTION private.import_daekning(uuid) IS NULL' -c 'CREATE FUNCTION public.proeve_udenfor() RETURNS integer LANGUAGE sql AS $$SELECT 1$$' \
  -c 'ALTER FUNCTION public.proeve_udenfor() OWNER TO service_role' -c 'CREATE RULE proeve_regel AS ON INSERT TO public.fact_steddetalje DO INSTEAD NOTHING'; dump "$mappe/afvig2.dump"
koer 1 'STOP TILLAEG_GP_AFVIGELSE: 3 ting i kataloget' tillaeg-kerne --generalproeve "$mappe/afvig2.dump"; skrev "BEMÆRK TILLAEG_AFVIGELSE_VAEK: $kunprod af "
forslag=$(sed -n 's/.*Forslag til linjer: \([^ ]*\) .*/\1/p' "$mappe/ud-$n.txt")
for x in 'fn proeve_udenfor[(][)]' 'ejer FUNCTION public.proeve_udenfor[(][)]' 'regel fact_steddetalje.proeve_regel'; do
  grep -qE "^katalog[|]$x[|][0-9a-f]{32}[|]-[|]\$" "$forslag" || { cat "$forslag" >&2; fail "forslaget nævner ikke $x"; }
done
q "$base" -c 'DROP FUNCTION public.proeve_udenfor()' -c 'DROP RULE proeve_regel ON public.fact_steddetalje'
# Er fristen for at fortryde lukket (en rettelse i en af bogens personer, eller 14 dage), siger den det; det er hverken rødt eller tavst grønt.
ret "UPDATE private.creation_import SET vindue_lukket_at = now(), vindue_lukket_grund = 'proeve'"; dump "$mappe/lukket.dump"
groen 'BEMÆRK TILLAEG_INGEN_FORTRYDELIG' "$mappe/lukket.dump"; afvigelser_ok "$co/$ddl/kendte-afvigelser.txt"; skrev "BEMÆRK TILLAEG_AFVIGELSE_VAEK: $kunprod af "
script=$PWD/$ddl/koer-blok.zsh
ret "UPDATE private.creation_import SET vindue_lukket_at = NULL, vindue_lukket_grund = NULL"
ens "$mappe/kat-foer" "trin 3"
echo "OK 3 generalprøven stopper ved en gammel visning, en skjult bog, en kopi, der ikke er hel, og enhver ny afvigelse; en lukket fortrydelse nævnes"

# ---------- 3b. Kontrolfilerne hver for sig, på en kopi med generalprøvens navneform ----------
gp=${navn}_gp_00000000000001; createdb -T "$base" "$gp"
fil() { q "$gp" -c BEGIN -c "$1" -f "$ddl/$2" -c ROLLBACK 2>&1 || true; }   # <en ændring, der rulles tilbage> <fil>
fil 'SELECT 1' kopi-visning.sql | grep -q '^OK visning: ' || fail "kopi-visning.sql er ikke grøn på en uændret base"
fil "UPDATE public.person SET visning_floruit = '1066' WHERE id = $person" kopi-visning.sql | grep -q 'TK_GP_VISNING: 1$' || fail "kopi-visning.sql ser ikke en forkert floruit"
fil 'SELECT 1' gaest-tillaeg-kerne.sql > "$mappe/gaest"
for k in anon authenticated; do grep -qE "^SUM fakta $k 0 [0-9a-f]{32}\$" "$mappe/gaest" || fail "gaest-tillaeg-kerne.sql regner ikke oplysningernes sum ud for $k"; done
fil 'CREATE POLICY proeve ON public.person FOR SELECT TO authenticated USING (true)' gaest-tillaeg-kerne.sql > "$mappe/gaest2"
[ "$(grep '^SUM person anon' "$mappe/gaest")" = "$(grep '^SUM person anon' "$mappe/gaest2")" ] && [ "$(grep '^SUM person authenticated' "$mappe/gaest")" != "$(grep '^SUM person authenticated' "$mappe/gaest2")" ] \
  || fail "gaest-tillaeg-kerne.sql læser ikke som to forskellige kaldere"
fil 'SELECT 1' katalog.sql > "$mappe/kat1"
for s in 'GRANT EXECUTE ON FUNCTION private.import_daekning(uuid) TO service_role' "COMMENT ON FUNCTION private.import_daekning(uuid) IS 'proeve'" 'ALTER FUNCTION private.import_daekning(uuid) OWNER TO service_role' \
         'ALTER TABLE public.person DISABLE TRIGGER trg_person_offentlighed_regen' 'CREATE RULE proeve AS ON INSERT TO private.creation_import DO INSTEAD NOTHING' \
         "CREATE FUNCTION extensions.proeve_et() RETURNS event_trigger LANGUAGE plpgsql AS 'BEGIN END'; CREATE EVENT TRIGGER proeve ON ddl_command_end EXECUTE FUNCTION extensions.proeve_et()"; do
  fil "GRANT CREATE ON SCHEMA private TO service_role; $s" katalog.sql > "$mappe/kat2"
  [ "$(diff "$mappe/kat1" "$mappe/kat2" | grep -cE '^> (fn|trg|regel|evt)[|]')" = 1 ] || fail "katalog.sql ser ikke: $s"
done
dropdb "$gp"
echo "OK 3b kontrolfilerne ser hver sin fejl"

# ---------- 4. Udrulning, mens en læser holder en af tabellerne, og efterkontrol ----------
laeser() { q "$base" -c 'BEGIN' -c 'SELECT count(*) FROM private.reimport_event' -c 'SELECT pg_sleep(7)' -c 'COMMIT' > /dev/null & sleep 0.5; }
# Forbindelsen dør, scriptet afbrydes, eller fejlen kommer under COMMIT: udfaldet er ukendt, og der prøves ikke igen. Lige efter COMMIT er det kendt.
createdb -T "$base" "${navn}_u"
falsk draebt:tx PGDATABASE="${navn}_u"; koer 1 'STOP TILLAEG_UDFALD_UKENDT: forbindelsen gik tabt under udrulning' tillaeg-kerne --jeg-mener-det; skrev 'ANTAL udrulning_forsoeg 1'
falsk term:tx PGDATABASE="${navn}_u"; koer 1 'STOP TILLAEG_UDFALD_UKENDT: afbrudt under udrulning' tillaeg-kerne --jeg-mener-det
falsk ingen PGDATABASE="${navn}_u"; koer 0 'OK foer: ' tillaeg-kerne --foer
falsk commit:tx PGDATABASE="${navn}_u"; koer 1 'STOP TILLAEG_UDFALD_UKENDT: udrulning fejlede under eller efter COMMIT' tillaeg-kerne --jeg-mener-det; skrev 'ANTAL udrulning_forsoeg 1'
falsk ingen PGDATABASE="${navn}_u"; koer 1 'FEJL TK_FOER_FINDES' tillaeg-kerne --foer
falsk vaek:tx PGDATABASE="${navn}_u"; koer 1 'STOP TILLAEG_OK_MANGLER: blokken er der stadig' tillaeg-kerne fortryd-ddl --jeg-mener-det
falsk gemt PGDATABASE="${navn}_u"; koer 1 'STOP TILLAEG_AFBRUDT_EFTER: afbrudt, efter at udrulning var gemt. Blokken ER lagt på' tillaeg-kerne --jeg-mener-det
falsk gemt PGDATABASE="${navn}_u"; koer 1 'STOP TILLAEG_AFBRUDT_EFTER: afbrudt, efter at fortryd-ddl var gemt. Blokken ER fjernet' tillaeg-kerne fortryd-ddl --jeg-mener-det
falsk ingen PGDATABASE="${navn}_u"; koer 0 'OK foer: ' tillaeg-kerne --foer
miljoe=()
# En tidligere kørsel er stadig i gang i databasen: så siger --foer ikke OK, og intet lægges på.
PGAPPNAME=tillaeg-kerne-ddl q "$base" -c 'SELECT pg_sleep(600)' > /dev/null 2>&1 & igang=$!
sleep 0.5
koer 1 'STOP TILLAEG_STADIG_I_GANG' tillaeg-kerne --foer
koer 1 'STOP TILLAEG_STADIG_I_GANG' tillaeg-kerne --jeg-mener-det
koer 1 'STOP TILLAEG_STADIG_I_GANG' tillaeg-kerne fortryd-ddl --jeg-mener-det
[ "$(q "$base" -c "SELECT count(pg_terminate_backend(pid)) FROM pg_stat_activity WHERE datname = current_database() AND application_name = 'tillaeg-kerne-ddl'")" = 1 ] || fail "den anden kørsel var der ikke hele tiden"
wait "$igang" || true
koer 0 'OK foer: ' tillaeg-kerne --foer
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
# En gammel ting, blokken skulle have fjernet, er der stadig.
ka=$(ls "$privat"/katalog-aendret-*.txt); cp "$ka" "$mappe/ka"; q "$base" -f tests/sql/inspect-catalog-parity.sql | sed -n '1s/^/-/p' >> "$ka"
koer 1 'STOP TILLAEG_KATALOG' tillaeg-kerne --efter; skrev 'og 1 gamle er der stadig'
cp "$mappe/ka" "$ka"
q "$base" -c BEGIN -c 'GRANT EXECUTE ON FUNCTION public.red_tillaeg_afslut(uuid) TO anon' -f $ddl/gaest-tillaeg-kerne.sql -c ROLLBACK > "$mappe/gaest3" 2>&1 || true
grep -q 'TK_GAEST_ADGANG: anon' "$mappe/gaest3" || fail "gaest-tillaeg-kerne.sql ser ikke, at gæsten må kalde en af de nye funktioner"
profil() { ret "UPDATE private.creation_import SET (profiles, profiles_sha256) = (SELECT p, private.reimport_canonical_json_sha256(p) FROM (SELECT $1) x(p))"; }
profil "jsonb_set(profiles, '{0,profile_id}', '\"findes-ikke\"')"
koer 1 'FEJL TK_EFTER_PROFIL' tillaeg-kerne --efter
# En import, der er et tillæg: opsætningen kan læses, men så er blokken ikke lige lagt på.
tillaegsprofil="INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
  SELECT i.source_id, 'px-tillaeg', '1', private.reimport_canonical_json_sha256(c), c FROM private.creation_import i, LATERAL (SELECT jsonb_build_object('citation_label_template','{page_from}',
    'extractor_version','1','observation_extraction_method','x','rendition_key','x','rendition_kind','x','rendition_metadata','{}'::jsonb,'run_key_prefix','x','schema_version','1','tillaeg',
    jsonb_build_object('grundlag',NULL,'bogtekst','ingen','praedikater',(SELECT jsonb_build_array(min(praedikat)) FROM private.tillaeg_praedikater())))) x(c)"
ret "$tillaegsprofil"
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
koer 1 'FEJL TK_FORTRYD_BRUGT' tillaeg-kerne fortryd-ddl --jeg-mener-det; nulevende fortryd-ddl
ens "$mappe/kat-efter" "den afviste tilbagerulning"
ret "DELETE FROM private.tillaeg_udgivelse"
# En anden begynder på et tillæg, mens tilbagerulningen kører, og gemmer først, når den venter på låsen: så ser den det alligevel.
q "$base" -c BEGIN -c 'SET LOCAL session_replication_role = replica' -c "$tillaegsprofil" -c "DO \$\$ BEGIN
  FOR i IN 1..3000 LOOP EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE relation = 'private.reimport_writer_profile'::regclass AND NOT granted); PERFORM pg_sleep(0.01); END LOOP; END \$\$" -c COMMIT > /dev/null & samtidig=$!
sleep 0.5
koer 1 'FEJL TK_FORTRYD_BRUGT' tillaeg-kerne fortryd-ddl --jeg-mener-det; wait "$samtidig"
ret "DELETE FROM private.reimport_writer_profile WHERE profile_id = 'px-tillaeg'"
ens "$mappe/kat-efter" "tilbagerulningen, mens en anden begyndte"
# API-laget skal have besked om, at funktionerne er væk.
q "$base" -c 'LISTEN pgrst' -c "DO \$\$ BEGIN
  FOR i IN 1..3000 LOOP EXIT WHEN NOT EXISTS (SELECT 1 FROM pg_class WHERE relname = 'tillaeg_udgivelse'); PERFORM pg_sleep(0.1); END LOOP; END \$\$" -c 'SELECT pg_sleep(1)' -c 'SELECT 1' > "$mappe/besked" &
laeser; koer 0 'OK fortryd-ddl: ' tillaeg-kerne fortryd-ddl --jeg-mener-det; wait
grep -q 'notification "pgrst" with payload "reload schema"' "$mappe/besked" || fail "tilbagerulningen gav ikke API-laget besked"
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
