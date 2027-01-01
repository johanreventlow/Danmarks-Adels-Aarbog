#!/usr/bin/env zsh
# Tillægskernen (#883): prod-scriptet for blokkene i docs/superpowers/plans/2026-12-26-tillaegskerne.md: tillaeg-status (opgave 5a) og tillaeg-binding
# (opgave 2 og 3) og tillaeg-kerne (opgave 5-12), og for tillaeg-nye-personer (docs/superpowers/plans/2026-12-28-tillaeg-nye-personer.md), som lægges på efter dem.
# Køres efter projektejerens ja, fra et rent checkout af det godkendte commit. Runbook: docs/runbooks/2026-12-26-tillaegskerne-ddl.md.
# Bygget efter tools/slet-spaerring-ddl/koer-blok.zsh; transaktionen efter tools/vielse-tekst-ddl/koer-blok.zsh.
#
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok>                                TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> --backup                       pg_dump -Fc af prod til ~/.private/tillaeg-kerne/ (0600)
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> --generalproeve <dumpfil>      hele forløbet på en LOKAL kopi; rører ikke prod
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> --foer                         læsende før-kontrol mod prod (READ ONLY-transaktion)
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> --jeg-mener-det                blokken i prod
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> --efter                        læsende efterkontrol mod prod: verify-enhed og svartid
# --generalproeve af alle andre end tillaeg-status måler desuden læserens public_person_facts før og efter blokken og stopper, hvis den er over 10 % langsommere.
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> fortryd-ddl                    TØRLØB for tilbagerulningen
#   zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> fortryd-ddl --jeg-mener-det    tilbagerulning i prod
#
# --jeg-mener-det kræver først en frisk sikkerhedskopi (kraev-frisk, docs/runbooks/sikkerhedskopi.md) og kører derefter i ÉN transaktion:
#   foer.sql, som kun læser
#   som én besked til serveren: blokken, verify-enheden og COMMIT
# tillaeg-kerne er for stor til én besked. Dens funktioner sendes for sig efter foer.sql og låser ingen tabeller; den låsende del, verify-enheden og COMMIT er
# den ene besked. MAAL laas_til_commit er derfor tiden fra den første låsende sætning til COMMIT. tillaeg-nye-personer har kun funktioner, så hele blokken sendes for
# sig, og den ene besked er verify-enheden og COMMIT.
# Stopper en af dem før COMMIT, er intet ændret. Kommer fejlen under eller efter COMMIT, siger scriptet, at udfaldet er ukendt. Er en lås optaget i
# over 300 ms, rulles alt tilbage og prøves igen, højst 10 gange. fortryd-ddl kræver også en frisk kopi og kører tilbagerulningen på samme måde.
#
# Før enhver forbindelse: blokken og verify-enheden udtrækkes fra checkoutet (præcis ét par hver), og blokkens SHA-256 nedenfor
# skal passe. Ukendte eller ekstra argumenter afvises med exit 2.
#
# Udskrift: kun OK-linjer, MAAL- og ANTAL-tal og koder. Alt andet, psql siger, skrives til filer i ~/.private/tillaeg-kerne/
# (0600), fordi en fejltekst fra databasen kan bære data om nulevende.
#
# Forbindelsen til prod: SUPABASE_HOST/PORT/USER/PASSWORD/DB i ~/.Renviron (udskrives aldrig); brugeren eller værten skal
# nævne prods projekt-id, og certifikatet kontrolleres (verify-full). Test: TILLAEG_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket,
# skriver under TILLAEG_DDL_PRIVAT_ROD og kalder TILLAEG_DDL_KRAEV i stedet for kraev-frisk (den rigtige nås aldrig i testtilstand).
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_BLOK=c7fa57cdc6cf0b90c32c6fe76a3a3aa551b1f7c2d9e406ecaebf60ad8ce7b7f1
SHA_FOER=a8a249a24b911d4b25af98738876a1a23e415e77d5409800d90c770b1902ce15
SHA_FORTRYD=9e004b9ac67a15bf350039dc1931826cfded5a2a2c68bcf487258fd2c6ce1c2b
SHA_ENHED=4c008f0b2ac82d9bd3a297d8ea910ab0dff6c57a956053b824c4bffcc25527e1
SHA_MAAL=7039805cc60aed3d80210f25f0a3e33485a522d97e8f33e9f3f13570587264ed
# Blokken tillaeg-binding.
SHA_BINDING_BLOK=7d614c75f830776406b98250c7f9b67c89b2c505bac94126c61086a108123e3c
SHA_BINDING_FOER=c79008cd2da68fce44e3471db5e3ea1eff19517bdc7204a74968cb66f7895336
SHA_BINDING_FORTRYD=3e8ec5b511ee5f656b092502a055c21feaef3dbd13e290d880466552405db99a
SHA_BINDING_ENHED=adb9249db7c8242afaa234205681247acb8ecdfafa0333bc7c425869e58904d9
SHA_BINDING_MAAL=6f55a5f380f354f0a51783ed12d8731c2eb2bab385176ad9468bf559a4ec3261
# Blokken tillaeg-kerne: skrives af tools/tillaeg-kerne-ddl/synk.py. Målingen er tillaeg-bindings.
SHA_KERNE_BLOK=d6d1570371833e31e17f3029edbfb9759bac57c6230ddddb8fbb67025f1af6d9
SHA_KERNE_FOER=41ba6f3cd50e474f7e3d161da8afb1b62fc1304bc7bfd988319be4227c093f05
SHA_KERNE_FORTRYD=041998eb8dbbc4fc5c57bb2e7b4af04d79ffdc083ca3329eb8a17ae5a74d6da5
SHA_KERNE_ENHED=bf485b20dd6b4e24c3585ce43dae1a04109153e67865d94227a2b8f1a09e54ce
SHA_KERNE_HJAELP=19bf6d61d08cf6a3cc521b07575e6f9215e052e01d503c8aaf3bba5a0ace2012
# Blokken tillaeg-nye-personer: skrives også af synk.py. ANTAL_NYE er blokkens funktioner; verify-enheden er også grøn uden blokken, men siger så ikke antallet.
SHA_NYE_BLOK=4a9981620ca1aaa38b42b25aa5f7c5eb41af6ba9da0ec93b6609cc1cb2c6645c
SHA_NYE_FOER=9b536ea7464428481eb41965d2df5c8cac883cb8f3bb4c1af2ba99432108bf32
SHA_NYE_FORTRYD=fc65e480cac318e8ccc493cb652bdd57b94f40cf476e638b3fcbc64e26a2628f
SHA_NYE_ENHED=dd6f6bd293abbd42b7f0f774a6929da777c0f9021e1702e60a43cb86cdc7d352
SHA_NYE_HJAELP=7f0ca01e7d1aaaf7353cece12eea4a730154277376fb6f13a136cb8d9733277e
ANTAL_NYE=51
GRAENSE_LAAS=1000    # ms, fra blokkens start til lige før COMMIT i generalprøven
GRAENSE_TILSTAND=2000 # ms, kontrolsummen over 400 personer (projektplanens krav)
GRAENSE_SVARTID=10   # procent, public_person_facts må højst blive så meget langsommere af tillaeg-binding
FORSOEG=10           # så mange gange prøves en transaktion, der ikke fik sine låse
FRI_MB=2048          # mindste fri plads til generalprøven
GRAENSE_TJEK=500     # ms, så længe må en af de to nye regler højst være om at læse sin tabel, før det nævnes; ved 1000 ms afbrydes blokken
# De skemaer, Supabase selv ejer. Kun dem må pg_restore melde fejl i på en lokal kopi.
SUPABASE_SKEMAER='auth storage realtime _realtime _analytics extensions graphql graphql_public vault pgsodium pgsodium_masks pgbouncer supabase_functions supabase_migrations net cron pgmq etl'

BLOK=${1:-}
HJAELP=(); SHA_HJAELP=''   # de ekstra kontroller for tillaeg-kerne og tillaeg-nye-personer; summen er af dem i denne rækkefølge. Den første er efterkontrollen
OK_EFTER=''          # efterkontrollens OK-linje
SENERE=''            # en blok, der lægges på bagefter; dens sektion skæres fra schema.sql, når kataloget sammenlignes
OK_ENHED="OK: $BLOK — "
DELT_BLOK=''; DELT_FORTRYD=''   # linjen, hvor den låsende del begynder; tom = hele filen sendes i én besked
# Pr. blok: før-kontrol, mål og tilbagerulning (filer), og de ventede låse (tom = ingen; ellers som generalprøvens ANTAL-linjer).
case $BLOK in
  tillaeg-status)
    F_FOER=tools/tillaeg-kerne-ddl/foer.sql; F_MAAL=tools/tillaeg-kerne-ddl/maal.sql
    F_FORTRYD=docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql
    VENTEDE_LAASE=''     # hverken blokken eller tilbagerulningen låser tabeller
    LAASER='og låser ingen tabeller'; FJERNET='de to funktioner' ;;
  tillaeg-binding)
    F_FOER=tools/tillaeg-kerne-ddl/foer-tillaeg-binding.sql; F_MAAL=tools/tillaeg-kerne-ddl/maal-tillaeg-binding.sql
    F_FORTRYD=docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql
    SHA_BLOK=$SHA_BINDING_BLOK; SHA_FOER=$SHA_BINDING_FOER; SHA_FORTRYD=$SHA_BINDING_FORTRYD; SHA_ENHED=$SHA_BINDING_ENHED; SHA_MAAL=$SHA_BINDING_MAAL
    VENTEDE_LAASE='laas_AccessExclusiveLock_interpretation_promotion_rule laas_AccessExclusiveLock_interpretation_promotion_rule_line laas_ShareRowExclusiveLock_interpretation_promotion_rule laas_ShareRowExclusiveLock_interpretation_promotion_rule_line'
    LAASER='og låser kun reglernes tabeller'; FJERNET='de fem funktioner, de tre regler og den nye regelform' ;;
  tillaeg-kerne)
    F_FOER=tools/tillaeg-kerne-ddl/foer-tillaeg-kerne.sql; F_MAAL=tools/tillaeg-kerne-ddl/maal-tillaeg-binding.sql
    F_FORTRYD=docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql
    SHA_BLOK=$SHA_KERNE_BLOK; SHA_FOER=$SHA_KERNE_FOER; SHA_FORTRYD=$SHA_KERNE_FORTRYD; SHA_ENHED=$SHA_KERNE_ENHED; SHA_MAAL=$SHA_BINDING_MAAL
    HJAELP=(efter-tillaeg-kerne.sql gaest-tillaeg-kerne.sql kopi-visning.sql kopi-fortryd.sql katalog.sql kendte-afvigelser.txt)
    SHA_HJAELP=$SHA_KERNE_HJAELP; OK_EFTER='OK efter_kerne: '; SENERE=tillaeg-nye-personer
    DELT_BLOK='-- De eksisterende tabeller låses sidst og kun første gang.'
    DELT_FORTRYD='-- Tabellerne låses herfra og til COMMIT. Kontrollen af, om et tillæg er begyndt, står efter låsen, så ingen kan nå at begynde på et imellem.'
    # laas_…_tillaeg_udgivelse: den nye tabel, som ingen andre kan se, før der gemmes. De seks sidste tager kun tilbagerulningen: ingen må nå at begynde på
    # et tillæg, mens den kører.
    VENTEDE_LAASE='laas_AccessExclusiveLock_tillaeg_udgivelse laas_ShareLock_tillaeg_udgivelse laas_ShareRowExclusiveLock_tillaeg_udgivelse laas_ShareRowExclusiveLock_creation_import laas_AccessExclusiveLock_creation_import_disposition laas_AccessExclusiveLock_creation_import_godkendelse laas_AccessExclusiveLock_reimport_event laas_AccessExclusiveLock_creation_import laas_ShareRowExclusiveLock_reimport_writer_profile laas_ShareRowExclusiveLock_reimport_authorization laas_ShareRowExclusiveLock_reimport_batch laas_ShareRowExclusiveLock_interpretation_promotion laas_ShareRowExclusiveLock_source_persona_identity laas_ShareRowExclusiveLock_source_persona_identity_event'
    LAASER='og låser kun importens tabeller'; FJERNET='tillæggets funktioner, tabel, trigger og kolonner (prods tidligere kroppe er tilbage)' ;;
  tillaeg-nye-personer)
    F_FOER=tools/tillaeg-kerne-ddl/foer-tillaeg-nye-personer.sql; F_MAAL=tools/tillaeg-kerne-ddl/maal-tillaeg-binding.sql
    F_FORTRYD=docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql
    SHA_BLOK=$SHA_NYE_BLOK; SHA_FOER=$SHA_NYE_FOER; SHA_FORTRYD=$SHA_NYE_FORTRYD; SHA_ENHED=$SHA_NYE_ENHED; SHA_MAAL=$SHA_BINDING_MAAL
    HJAELP=(efter-tillaeg-nye-personer.sql gaest-tillaeg-kerne.sql kopi-visning.sql kopi-fortryd.sql katalog.sql kendte-afvigelser.txt)
    SHA_HJAELP=$SHA_NYE_HJAELP; OK_EFTER='OK efter_nye: '; OK_ENHED="OK: $BLOK — $ANTAL_NYE funktioner"
    DELT_BLOK="-- END $BLOK"   # blokken har kun funktioner og er for stor til én besked; ingen del af den låser
    DELT_FORTRYD='-- Tabellerne låses herfra og til COMMIT, kun mod skrivning. Sporene søges efter låsen, så ingen kan nå at skrive en ny person imellem.'
    # Kun tilbagerulningen: ingen må nå at skrive en ny person, mens den kører.
    VENTEDE_LAASE='laas_ShareRowExclusiveLock_creation_import laas_ShareRowExclusiveLock_creation_import_batch laas_ShareRowExclusiveLock_creation_import_disposition laas_ShareRowExclusiveLock_creation_import_write laas_ShareRowExclusiveLock_reimport_authorization laas_ShareRowExclusiveLock_reimport_batch laas_ShareRowExclusiveLock_reimport_event laas_ShareRowExclusiveLock_source_persona_identity laas_ShareRowExclusiveLock_source_persona_identity_event'
    LAASER='og låser ingen tabeller; tilbagerulningen låser importens tabeller mod skrivning'; FJERNET='de nye børns og ægtefællers funktioner (kernens tidligere kroppe er tilbage)' ;;
  *) print -u2 "Brug: zsh tools/tillaeg-kerne-ddl/koer-blok.zsh <blok> …; kendte blokke: tillaeg-status, tillaeg-binding, tillaeg-kerne, tillaeg-nye-personer"; exit 2 ;;
esac
shift
KALD="zsh tools/tillaeg-kerne-ddl/koer-blok.zsh $BLOK"
GPDB=''; GPFRISK=''; GP_OK=0; HALV=''; RYDDET=0
stop() { print -u2 -- "STOP $1: $2"; exit 1; }
brug() { print -u2 "Brug: $KALD [--backup | --generalproeve <dumpfil> | --foer | --jeg-mener-det | --efter | fortryd-ddl [--jeg-mener-det]]"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
TILSTAND=''; DUMP=''
if (( $# == 0 )); then TILSTAND=toerloeb
elif (( $# == 1 )); then
  case $1 in
    --backup) TILSTAND=backup ;; --foer) TILSTAND=foer ;; --jeg-mener-det) TILSTAND=deploy ;; --efter) TILSTAND=efter ;;
    fortryd-ddl) TILSTAND=fortryd-toerloeb ;;
    *) brug ;;
  esac
elif (( $# == 2 )); then
  if [[ $1 == fortryd-ddl && $2 == --jeg-mener-det ]]; then TILSTAND=fortryd
  elif [[ $1 == --generalproeve && -n $2 && $2 != -* ]]; then TILSTAND=generalproeve; DUMP=$2
  else brug; fi
else brug; fi

# Prøvernes faktor på tidskravene må aldrig komme med her, heller ikke i testtilstand: grænserne i generalprøven og udrulningen gælder, som de står.
[[ -z ${TILLAEG_TID_FAKTOR+x} ]] || { print -u2 "STOP TILLAEG_TESTFLAG: TILLAEG_TID_FAKTOR er sat; den gælder kun prøverne. Kør: unset TILLAEG_TID_FAKTOR. Intet kørt"; exit 2; }

# Testflaget skal være præcis 1 eller helt usat; alt andet er en fejl, aldrig et fald til prod.
TEST=0
if [[ -n ${TILLAEG_DDL_TEST+x} ]]; then
  [[ $TILLAEG_DDL_TEST == 1 ]] || { print -u2 "STOP TILLAEG_TESTFLAG: TILLAEG_DDL_TEST skal være 1 eller usat; intet kørt"; exit 2; }
  [[ -n ${TILLAEG_DDL_PRIVAT_ROD:-} ]] || { print -u2 "STOP TILLAEG_TESTFLAG: testtilstand kræver TILLAEG_DDL_PRIVAT_ROD"; exit 2; }
  [[ -n ${TILLAEG_DDL_KRAEV:-} ]] || { print -u2 "STOP TILLAEG_TESTFLAG: testtilstand kræver TILLAEG_DDL_KRAEV (stand-in for kraev-frisk)"; exit 2; }
  TEST=1; UD=$TILLAEG_DDL_PRIVAT_ROD/tillaeg-kerne
else
  [[ -z ${TILLAEG_DDL_KRAEV+x} ]] || { print -u2 "STOP TILLAEG_TESTFLAG: TILLAEG_DDL_KRAEV er sat uden TILLAEG_DDL_TEST=1 — test eller prod?"; exit 2; }
  [[ -z ${TILLAEG_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP TILLAEG_TESTFLAG: TILLAEG_DDL_PRIVAT_ROD er sat uden TILLAEG_DDL_TEST=1 — test eller prod?"; exit 2; }
  UD=$HOME/.private/tillaeg-kerne
fi

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/tillaeg-kerne-ddl/koer-blok.zsh ]] \
  || stop TILLAEG_CHECKOUT "scriptet ligger ikke i et checkout af repoet"
T=$(mktemp -d)
ryd_op() {  # [<exitkoden>]
  local rc=${1:-$?}
  (( ! RYDDET )) || return 0
  RYDDET=1
  trap '' INT TERM HUP
  rm -rf "$T"
  if [[ -n $HALV && -e $HALV ]]; then
    mv -f "$HALV" "$HALV.ufuldstaendig"
    print -- "HUSK: backuppen blev ikke færdig. Den halve fil hedder nu $HALV.ufuldstaendig og kan rumme oplysninger om nulevende. Brug den ikke"
  fi
  # En fejltekst fra databasen kan citere rækker om nulevende, i alle tilstande. Efter en grøn kørsel er der intet at bruge filerne til.
  local f med=''; f=()
  [[ -z ${STEMPEL:-} ]] || f=($UD/*-$STEMPEL.fejl.txt(N))
  if [[ $TILSTAND == generalproeve ]]; then rc=$(( ! GP_OK )); med=' sammen med kopien og dumpet'; fi
  if (( rc == 0 )); then (( ! $#f )) || rm -f -- $f
  else
    [[ $TILSTAND != generalproeve ]] || print -u2 -- "STOP generalproeve: prod er ikke rørt. Udrul IKKE. Vis linjerne${GPDB:+, og slet kopien}"
    f=(${^f}(NL+0))
    (( ! $#f )) || print -- "HUSK: disse fejlfiler kan rumme oplysninger om nulevende. Slet dem$med, når årsagen er fundet: $f"
  fi
  (( ! GP_OK )) || print -- "HUSK: dumpet $DUMP rummer oplysninger om nulevende. --foer bruger det endnu; slet det og $DUMP.antal, når blokken er lagt på, eller når du tager et nyt"
  [[ -z $GPDB ]] || print -- "HUSK: kopien $GPDB ligger stadig på maskinen og rummer oplysninger om nulevende. Slet den nu:
dropdb $GPDB"
  [[ -z $GPFRISK ]] || print -- "HUSK: hjælpebasen $GPFRISK (kun tomme tabeller) ligger der måske også. Slet den:
dropdb $GPFRISK"
}
afbrudt() { ryd_op $1; trap - EXIT; exit $1; }
faelder() { trap 'afbrudt 130' INT; trap 'afbrudt 143' TERM; trap 'afbrudt 129' HUP; }
trap ryd_op EXIT
faelder

# --- 1. udtræk og SHA-256 (før enhver forbindelse); der køres kun de kontrollerede kopier -----------------------------------
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop TILLAEG_UDTRAEK "»${2#-- }« findes ikke præcis én gang i ${1:t}; intet kørt"
}
udtraek $REPO/db-migrations.sql "-- BEGIN $BLOK" "-- END $BLOK" $T/blok.sql
udtraek $REPO/db-verify.sql "-- BEGIN-VERIFY $BLOK" "-- END-VERIFY $BLOK" $T/enhed.sql
cp $REPO/$F_FOER $T/foer.sql
cp $REPO/$F_FORTRYD $T/fortryd.sql
cp $REPO/$F_MAAL $T/maal.sql
for par in blok:$SHA_BLOK foer:$SHA_FOER fortryd:$SHA_FORTRYD enhed:$SHA_ENHED maal:$SHA_MAAL; do
  [[ "$(sha $T/${par%%:*}.sql)" == ${par#*:} ]] || stop TILLAEG_SHA "${par%%:*} har sha256 $(sha $T/${par%%:*}.sql), godkendt ${par#*:}; intet kørt"
done
# Deler en fil ved linjen, hvor låsene begynder; de to dele er tilsammen filen, hvis sum lige er kontrolleret.
del() {  # <fil uden .sql> <linjen>
  awk -v m="$2" -v a=$T/$1-1.sql -v b=$T/$1-2.sql '$0==m{n++} {print > (n ? b : a)} END{if(n!=1) exit 1}' $T/$1.sql && cat $T/$1-1.sql $T/$1-2.sql | cmp -s - $T/$1.sql \
    || stop TILLAEG_UDTRAEK "linjen, hvor $1 begynder at låse, findes ikke præcis én gang; intet kørt"
}
if (( $#HJAELP )); then
  for f in $HJAELP; do cp $REPO/tools/tillaeg-kerne-ddl/$f $T/$f; done
  cat $T/${^HJAELP} > $T/hjaelp.sql
  [[ "$(sha $T/hjaelp.sql)" == $SHA_HJAELP ]] || stop TILLAEG_SHA "kontrolfilerne har sha256 $(sha $T/hjaelp.sql), godkendt $SHA_HJAELP; intet kørt"
fi
[[ -z $DELT_BLOK ]] || del blok "$DELT_BLOK"
[[ -z $DELT_FORTRYD ]] || { del fortryd "$DELT_FORTRYD"; cp $T/fortryd-2.sql $T/fortryd.sql; }
# Tilbagerulningen lægges ind i én -c-besked, og der virker psql's egne \-kommandoer ikke; transaktionen og stop ved fejl står scriptet selv for.
grep -v '^\\set ' $T/fortryd.sql > $T/fortryd-ind.sql
print "OK sha: blok ${SHA_BLOK[1,12]}, foer ${SHA_FOER[1,12]}, fortryd ${SHA_FORTRYD[1,12]}, enhed ${SHA_ENHED[1,12]}, maal ${SHA_MAAL[1,12]}; checkout $(cd $REPO && git rev-parse --verify -q HEAD 2> /dev/null || print ukendt)"

if [[ $TILSTAND == toerloeb ]]; then
  print "OK toerloeb: ingen forbindelse oprettet. --jeg-mener-det kræver en frisk sikkerhedskopi og kører i ÉN transaktion før-kontrollen, blokken ($(wc -l < $T/blok.sql | tr -d ' ') linjer) og verify-enheden"
  exit 0
elif [[ $TILSTAND == fortryd-toerloeb ]]; then
  print "OK toerloeb fortryd-ddl: ingen forbindelse oprettet. fortryd-ddl --jeg-mener-det fjerner $FJERNET"
  exit 0
fi

# --- 2a. frisk sikkerhedskopi, før noget skrives i prod (før PG-variablerne sættes; kopiværktøjet læser selv sine) ------------------
if [[ $TILSTAND == (deploy|fortryd) ]]; then
  if (( TEST )); then
    $TILLAEG_DDL_KRAEV kraev-frisk || stop TILLAEG_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  else
    zsh $REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk || stop TILLAEG_INGEN_FRISK_KOPI "kraev-frisk er ikke grøn; intet er ændret"
  fi
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
kun_lokalt() {
  local v
  for v in ${(k)parameters[(I)PG*]}; do [[ "${(P)v}" != *$PROD_ID* ]] || stop TILLAEG_IKKE_LOKAL "$v nævner prods projekt-id; denne tilstand er kun lokal"; done
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop TILLAEG_IKKE_LOKAL "$v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "$PGHOST" == /* && "$PGHOST" != *,* ) ]] || stop TILLAEG_IKKE_LOKAL "PGHOST skal være tom eller en socket-mappe"
}
if (( TEST )) || [[ $TILSTAND == generalproeve ]]; then
  kun_lokalt
  TESTBASE=${PGDATABASE:-tillaeg}
  if [[ $TILSTAND == generalproeve ]]; then export PGDATABASE=postgres; else [[ -n "${PGDATABASE:-}" ]] || stop TILLAEG_IKKE_LOKAL "testtilstand kræver PGDATABASE"; fi
else
  for v in PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE PGSSLROOTCERT PGPASSFILE; do unset $v; done
  while IFS='=' read -r k v; do
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; export PGDATABASE
  # Som sikkerhedskopien: serveren skal bevise med Supabases eget rodcertifikat, at den er den rigtige. ~/.Renviron kan ikke slække på det.
  export PGSSLMODE=verify-full PGSSLROOTCERT=$REPO/tools/sikkerhedskopi/supabase-ca.crt
  [[ -r $PGSSLROOTCERT ]] || stop TILLAEG_FORBINDELSE "certifikatet tools/sikkerhedskopi/supabase-ca.crt mangler"
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop TILLAEG_FORBINDELSE "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop TILLAEG_FORBINDELSE "forbindelsen nævner ikke prods projekt-id"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=tillaeg-kerne-ddl PGCLIENTENCODING=UTF8 PGCONNECT_TIMEOUT=20
mkdir -p "$UD"
chmod 700 "$UD"
STEMPEL=$(date -u +%Y%m%d%H%M%S)
P=(psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=verbose)
MILJOE=prod; (( TEST )) && MILJOE=testbase; [[ $TILSTAND != generalproeve ]] || MILJOE='lokal kopi'
PRAEFIKS=daa-prod; (( TEST )) && PRAEFIKS=daa-test
if [[ $TILSTAND == generalproeve ]]; then UKENDT='Det gælder kun kopien'; SE_EFTER='Det gælder kun kopien'
else
  UKENDT='UDFALD UKENDT — kør --foer, før noget køres igen (runbookens afsnit »Hvis noget går galt«; en udrulning og en tilbagerulning læses forskelligt)'
  SE_EFTER='Blokken ER lagt på; kør den ikke igen, kør --efter'
  [[ $TILSTAND != fortryd ]] || SE_EFTER='Blokken ER fjernet; kør --foer'
fi

# Kun kendte linjeformer når terminalen: tal, OK-linjer, egne koder og SQLSTATE.
tal() { grep -E '^((MAAL|ANTAL) [A-Za-z0-9_.]+ -?[0-9]+([.][0-9]+)?( ms)?|OK .*)$' "$1" || true; }
koder() {
  # Efter en TK_- eller TN_-kode må det stå, som filerne selv skriver: navne på blokke, funktioner, regler og tabeller, id'er og antal.
  grep -oE '(TILLAEG_STATUS_(FOER|FORTRYD)_[A-Z0-9_]+|TB_(FOER|FORTRYD)_[A-Z0-9_]+|T[KN]_(FOER|FORTRYD|EFTER|GAEST|GP)_[A-Z0-9_]+(: ([A-Za-z0-9_.,()=/ -]|\[\])+)?|VERIFY_FAILED: tillaeg-(status|binding|kerne|nye-personer))' "$1" | sort -u | sed 's/^/FEJL /' >&2 \
    || sed -nE 's/^.*(ERROR|FATAL|PANIC): +([0-9A-Z]{5})(:.*)?$/FEJL SQLSTATE \2/p' "$1" | sort -u >&2
}
tabt() { (( $1 == 2 || $1 > 128 )) || grep -qE 'FATAL|connection to server|server closed the connection|could not receive data|SSL SYSCALL|SSL connection' "$2"; }

srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'') || '|' || current_setting('server_version_num')::int / 10000 || '|' || current_user" 2> $UD/forbindelse-$STEMPEL.fejl.txt) \
  || stop TILLAEG_FORBINDELSE "kan ikke forbinde til databasen (udskrift $UD/forbindelse-$STEMPEL.fejl.txt)"
rm -f $UD/forbindelse-$STEMPEL.fejl.txt
SRV_MAJOR=${${srv#*|}%%|*}
# Ældre psql viser kun det sidste svar på en besked med flere sætninger; så ville tiden og låsene mangle.
KLIENT=$(psql --version | awk '{split($3, v, "."); print v[1]}')
(( KLIENT >= 15 )) || stop TILLAEG_FORBINDELSE "psql er version $KLIENT; der kræves mindst 15"
if [[ $MILJOE != prod ]]; then [[ -z "${srv%%|*}" ]] || stop TILLAEG_IKKE_LOKAL "serveren svarer over TCP, ikke en lokal socket"; fi
print "OK forbindelse: $MILJOE, rolle ${srv##*|}, PostgreSQL $SRV_MAJOR"

# Efter en tabt forbindelse kan databasen stadig være i gang med det sidste kald, eller med COMMIT. Så længe er basens tilstand ikke afgjort: --foer ville sige
# OK om en blok, der er lagt på et øjeblik senere. Kun denne base, og ikke forbindelser, der bare står åbne (pooleren gemmer dem).
ingen_anden() {
  local n i
  for i in {1..6}; do
    n=$("${P[@]}" -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$PGAPPNAME' AND datname = current_database() AND pid <> pg_backend_pid() AND state IS DISTINCT FROM 'idle'" 2> /dev/null) \
      || stop TILLAEG_FORBINDELSE "kan ikke se, om en tidligere kørsel stadig er i gang; intet er ændret"
    [[ $n != 0 ]] || return 0
    sleep 1
  done
  stop TILLAEG_STADIG_I_GANG "$n anden forbindelse med dette scripts navn arbejder stadig i basen, så udfaldet af den er ikke afgjort. Vent et par minutter, og kør --foer igen. Intet er ændret"
}
[[ $TILSTAND != (foer|deploy|fortryd) ]] || ingen_anden

# --- 3. byggestenene -----------------------------------------------------------------------------------------------------
# Navnet sættes også i transaktionen, for pooleren giver det ikke altid videre. Falder nettet mellem to beskeder, slipper databasen låsene efter ét minut.
NAVN=(-c "SET LOCAL application_name = '$PGAPPNAME'" -c "SET LOCAL idle_in_transaction_session_timeout = '60s'")
GRAENSER=(-c "SET LOCAL lock_timeout = '300ms'" -c "SET LOCAL statement_timeout = '30s'")
# Alt fra blokkens første sætning til og med COMMIT sendes som én besked, for i prod koster hver besked en tur over nettet, mens låsene holdes. Blokken
# tillaeg-status låser ingen tabeller; tillaeg-binding gør, og bruger samme vej.
med_laase() {  # <navn> <filer…>: MED_LAASE = tidtagning, filerne, tid og låse, COMMIT. Filerne må kun rumme SQL
  local navn=$1 f
  shift
  MED_LAASE="SELECT set_config('tillaegddl.start', clock_timestamp()::text, true);"$'\n'
  # Filerne kan sætte grænserne tilbage til sidst, så de gives igen før hver. Grænsen på 1 sekund gælder hver sætning for sig.
  for f; do MED_LAASE+="SET LOCAL lock_timeout = '300ms'; SET LOCAL statement_timeout = '1s';"$'\n'"$(<$f)"$'\n'; done
  # Tiden fra lige før den første sætning, og låse på eksisterende tabeller ud over almindelig læsning og skrivning.
  MED_LAASE+="SET LOCAL statement_timeout = '1s';
SELECT 'MAAL $navn ' || round(1000 * extract(epoch FROM clock_timestamp() - current_setting('tillaegddl.start')::timestamptz), 1) || ' ms'
    || coalesce((SELECT string_agg(DISTINCT E'\\nANTAL laas_' || l.mode || '_' || c.relname || ' 1', '') FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
         WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.granted AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
           AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) AND c.relkind IN ('r', 'p', 'v', 'm')), '');
COMMIT;
SELECT 'tillaeg sidste linje'"
}
laes() {  # <navn> <sql-fil> <OK-linjens begyndelse>: én fil i en READ ONLY-transaktion
  local ud=$UD/$1-$STEMPEL
  local -a laengere=()
  # Gæstekontrollen læser alle personer, påstande og fakta to gange i én sætning. Den låser intet, og prods server er langsom (31/12: over 30 sekunder).
  [[ $1 != *gaest* ]] || laengere=(-c "SET LOCAL statement_timeout = '10min'")
  if ! "${P[@]}" -1 -c 'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY' "${GRAENSER[@]}" "${laengere[@]}" -c "SELECT 'ro ' || current_setting('transaction_read_only')" -f $2 > $ud.txt 2> $ud.fejl.txt; then
    tal $ud.txt; koder $ud.fejl.txt; return 1
  fi
  grep -qx 'ro on' $ud.txt || { print -u2 "FEJL TILLAEG_IKKE_READ_ONLY: transaktionen var ikke skrivebeskyttet"; return 1; }
  grep -qhF -- "$3" $ud.txt $ud.fejl.txt || { print -u2 "FEJL TILLAEG_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
laesetid() {  # <navn>: så længe læser de to nye regler deres tabel, mens den er helt låst
  LC_ALL=C awk -v g=$GRAENSE_TJEK '$1=="MAAL" && $2 ~ /_tjek$/ && $3+0 > g {f=1} END{exit f}' $UD/$1-$STEMPEL.txt \
    || print "BEMÆRK TILLAEG_LANG_LAESNING: en af de to nye regler er over $GRAENSE_TJEK ms om at læse sin tabel. Ved 1000 ms bliver blokken afbrudt (SQLSTATE 57014) og rullet tilbage; så hjælper det ikke at prøve igen"
}
enhed() { laes verify$1 $T/enhed.sql "$OK_ENHED" && print "OK verify: enheden $BLOK er grøn"; }
svartid() {  # tillaeg-status: kontrolsummen på basens egne data, over grænsen er en bemærkning. De andre: læserens svartid, kun tallet
  laes maal$1 $T/maal.sql 'OK maal: ' || return 1
  if [[ $BLOK != tillaeg-status ]]; then
    # Uden rækker er tiden målt på ingenting og må ikke tælle som grøn.
    grep -qE '^ANTAL svartid_raekker [1-9]' $UD/maal$1-$STEMPEL.txt \
      || { print -u2 "FEJL TILLAEG_MAAL_TOM: læserens funktion gav ingen rækker, så svartiden er ikke målt på noget"; return 1; }
    return 0
  fi
  LC_ALL=C awk -v g=$GRAENSE_TILSTAND '$1=="MAAL" && $2=="tilstand" && $3+0 > g {f=1} END{exit f}' $UD/maal$1-$STEMPEL.txt \
    || print "BEMÆRK TILLAEG_LANGSOM: kontrolsummen tog over $GRAENSE_TILSTAND ms. Funktionerne må blive; kør --efter igen, og sig det til den, der bygger opgave 5b"
}
svartid_tal() { LC_ALL=C awk '$1=="MAAL" && $2=="person_facts" {print $3}' $UD/maal$1-$STEMPEL.txt; }
# Linjen med tiden er det sidste før COMMIT. Står den der, kan COMMIT være gennemført, selv om psql melder en fejl.
ved_commit() { grep -qE '^MAAL (blok_til_commit|laas_til_commit|fortryd) ' $1; }
transaktion() {  # <navn> <psql-argumenter…>: alt eller intet. Argumenterne køres først; til sidst MED_LAASE, som selv slutter med COMMIT
  local navn=$1 ud=$UD/$1-$STEMPEL rc=0 t n
  shift
  trap "print -u2 'STOP TILLAEG_UDFALD_UKENDT: afbrudt under $navn. $UKENDT'; afbrudt 1" INT TERM HUP
  for (( n = 1; ; n++ )); do
    rc=0; t=$EPOCHREALTIME
    "${P[@]}" -c 'BEGIN ISOLATION LEVEL READ COMMITTED' "${NAVN[@]}" "${GRAENSER[@]}" "$@" -c "$MED_LAASE" > $ud.txt 2> $ud.fejl.txt || rc=$?
    # 55P03: låsen kom ikke i tide; 40P01: databasen afbrød os. Begge dele er rullet helt tilbage, når COMMIT ikke var nået.
    (( (rc == 1 || rc == 3) && n < FORSOEG )) && ! ved_commit $ud.txt && grep -qE 'ERROR: +(55P03|40P01):' $ud.fejl.txt || break
    sleep 1
  done
  print "ANTAL ${navn//-/_}_forsoeg $n"
  if (( rc )); then
    koder $ud.fejl.txt
    if tabt $rc $ud.fejl.txt; then
      stop TILLAEG_UDFALD_UKENDT "forbindelsen gik tabt under $navn. $UKENDT"
    fi
    if ved_commit $ud.txt; then
      stop TILLAEG_UDFALD_UKENDT "$navn fejlede under eller efter COMMIT, så ændringen kan være gennemført. $UKENDT"
    fi
    stop TILLAEG_RULLET_TILBAGE "$navn er IKKE gennemført; hele transaktionen er rullet tilbage, og intet er ændret (udskrift $ud.fejl.txt)"
  fi
  grep -qx 'tillaeg sidste linje' $ud.txt || stop TILLAEG_UDFALD_UKENDT "$navn nåede ikke sin sidste linje. $UKENDT"
  # Herfra er ændringen gemt. En afbrydelse skal sige det, indtil tilstanden selv har sagt det (faelder i afsnit 4).
  trap "print -u2 'STOP TILLAEG_AFBRUDT_EFTER: afbrudt, efter at $navn var gemt. $SE_EFTER'; afbrudt 1" INT TERM HUP
  tal $ud.txt
  print "MAAL ${navn//-/_}_hele_turen $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms"
}
laeg_paa() {  # <navn>: før-kontrollen, og så blokken og verify-enheden i samme transaktion
  if [[ -n $DELT_BLOK ]]; then
    med_laase laas_til_commit $T/blok-2.sql $T/enhed.sql
    transaktion $1 -f $T/foer.sql "${GRAENSER[@]}" -f $T/blok-1.sql
  else
    med_laase blok_til_commit $T/blok.sql $T/enhed.sql
    transaktion $1 -f $T/foer.sql
  fi
  grep -qF "$OK_ENHED" $UD/$1-$STEMPEL.fejl.txt || stop TILLAEG_OK_MANGLER "verify-enhedens OK-linje mangler i $1. $SE_EFTER"
  [[ $TILSTAND != generalproeve ]] || faelder
}
fjernede() { sed -nE "s/^DROP FUNCTION IF EXISTS (.*);\$/'\1'/p" $T/fortryd.sql | paste -sd, -; }  # de funktioner, tilbagerulningen fjerner, som en liste til SQL
rul_tilbage() {  # <navn>: tilbagerulningen, og at blokken er væk, i én transaktion
  if [[ $BLOK == tillaeg-status ]]; then
    print -r -- "SELECT 'OK vaek: de to funktioner er fjernet' WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname IN ('tillaeg_tilstand', 'red_tillaeg_status')
    AND pronamespace IN ('public'::regnamespace, 'private'::regnamespace));" > $T/fortryd-vaek.sql
  elif [[ $BLOK == tillaeg-nye-personer ]]; then
    # Tilbagerulningen har selv kontrolleret navnene; at kernens kroppe er tilbage, kontrollerer --foer og generalprøvens rundtur.
    print -r -- "SELECT 'OK vaek: blokken er fjernet' WHERE NOT EXISTS (SELECT 1 FROM unnest(ARRAY[$(fjernede)]) s WHERE to_regprocedure(s) IS NOT NULL);" > $T/fortryd-vaek.sql
  elif [[ $BLOK == tillaeg-kerne ]]; then
    print -r -- "SELECT 'OK vaek: blokken er fjernet' WHERE to_regclass('private.tillaeg_udgivelse') IS NULL AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_tillaeg_status')
  AND NOT EXISTS (SELECT 1 FROM unnest(ARRAY[$(fjernede)]) s WHERE to_regprocedure(s) IS NOT NULL)
  AND NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'private.creation_import_godkendelse'::regclass AND attname IN ('ark_sha256', 'tilstand_sha256') AND NOT attisdropped);" > $T/fortryd-vaek.sql
  else
    print -r -- "SELECT 'OK vaek: blokken er fjernet' WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname IN ('tillaeg_har_ordtegn', 'tillaeg_deler_ord', 'tillaeg_udsnit', 'date_span_matches', 'family_event_binding_ok')
    AND pronamespace IN ('public'::regnamespace, 'private'::regnamespace))
  AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion_rule_line WHERE rule_key IN ('person-occupation-v1', 'event-marriage-v1', 'event-divorce-v1'))
  AND NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.interpretation_promotion_rule'::regclass AND strpos(pg_get_constraintdef(oid), 'family_event') > 0);" > $T/fortryd-vaek.sql
  fi
  med_laase fortryd $T/fortryd-ind.sql $T/fortryd-vaek.sql
  if [[ -n $DELT_FORTRYD ]]; then transaktion $1 -f $T/fortryd-1.sql; else transaktion $1; fi
  grep -qF 'OK vaek: ' $UD/$1-$STEMPEL.txt || stop TILLAEG_OK_MANGLER "blokken er der stadig efter $1"
  [[ $TILSTAND != generalproeve ]] || faelder
}

# --- 3b. kun tillaeg-kerne og tillaeg-nye-personer (dem med HJAELP) ---------------------------------------------------------
paa_kopien() {  # <navn> <sql-fil> <OK-linjens begyndelse>: en fil, der skriver, i en transaktion, der rulles tilbage. Kun i generalprøven
  local ud=$UD/$1-$STEMPEL
  [[ $TILSTAND == generalproeve && -n $GPDB && $PGDATABASE == $GPDB ]] || stop TILLAEG_IKKE_LOKAL "$1 må kun køre på generalprøvens kopi"
  if ! "${P[@]}" -c 'BEGIN ISOLATION LEVEL READ COMMITTED' -c "SET LOCAL statement_timeout = '30min'" -f $2 -c ROLLBACK > $ud.txt 2> $ud.fejl.txt; then tal $ud.txt; koder $ud.fejl.txt; return 1; fi
  grep -qF -- "$3" $ud.txt || { print -u2 "FEJL TILLAEG_OK_MANGLER: $1 nåede ikke sin OK-linje"; return 1; }
  tal $ud.txt
}
katalog() {  # <sql-fil> <udfil> [<base>]
  LC_ALL=C "${P[@]}" -d ${3:-$PGDATABASE} -1 -c 'SET TRANSACTION READ ONLY' -f $1 2> $UD/katalog-$STEMPEL.fejl.txt | LC_ALL=C sort > $2 || return 1
  (( $(grep -c '^fn|' $2 || true) >= 100 )) || { print -u2 "FEJL TILLAEG_KATALOG_TOM: kataloget kunne ikke læses"; return 1; }
}
# Kopien indlæses med --no-owner, så alt dér har samme ejer. Ejerne i basen står i dumpets indholdsfortegnelse. Hver ting i public og private med en anden ejer
# end skemaet private bliver en linje i udskriften; en frisk base har ingen, så linjen er en afvigelse.
med_ejere() {  # <udskrift af kataloget>
  awk 'FNR == NR {if ($4 == "SCHEMA" && $5 == "-" && $6 == "private") std = $NF; next}
    std == "" {exit 1}
    match($0, /^[0-9]+; [0-9]+ [0-9]+ (TABLE|VIEW|MATERIALIZED VIEW|FOREIGN TABLE|SEQUENCE|FUNCTION|PROCEDURE|AGGREGATE|TYPE|DOMAIN) (public|private) /) && $NF != std {
      ejer = $NF; sub(/^[0-9]+; [0-9]+ [0-9]+ /, ""); sub(/ [^ ]+$/, ""); sub(/ public /, " public."); sub(/ private /, " private."); print "ejer|" $0 "|" ejer}' $T/poster $T/poster >> $1 \
    && LC_ALL=C sort -o $1 $1
}
ens() {  # <a> <b>: to udskrifter skal være ens; siger kun hvor mange linjer der ikke er
  cmp -s $1 $2 && return 0
  print "ANTAL linjer_der_afviger $(LC_ALL=C diff $1 $2 | grep -c '^[<>]' || true)"
  return 1
}
PARITET=$REPO/tests/sql/inspect-catalog-parity.sql
KATALOG_AENDRET=$UD/katalog-aendret-$BLOK-${SHA_BLOK[1,12]}.txt   # det, blokken ændrede på kopien, og som --efter kontrollerer i prod; kun fra en grøn generalprøve
GP_AENDRET=$UD/gp-katalog-aendret-$STEMPEL.txt                    # det samme, mens generalprøven kører
FORSLAG=$UD/gp-afvigelser-$STEMPEL.txt
KUN_PROD='prod: '; (( ! TEST )) || KUN_PROD=''   # begrundelsens begyndelse i en linje, der kun gælder prod; den opdigtede prøvebase har den ikke
# Afvigelser mellem basen og schema.sql skal stå med en begrundelse i kendte-afvigelser.txt. En ny skrives som et forslag: navn, to summer og, for kataloget,
# den tekniske beskrivelse; aldrig data. Et menneske skriver begrundelsen, og linjen bliver committet.
afvigelse_foer() {  # generalprøven: før-kontrollen fandt en funktion eller tabel, der er anderledes
  local x sum form='^(.+)=(-|[0-9a-f]{32}) \((.*)\)$'
  while IFS= read -r x; do
    [[ $x =~ $form ]] || continue
    sum=$(awk -v n="'$match[1]'," 'index($0, n) && /^    \(.(erstattet|kaldt|tabel)., / {s=$NF; gsub(/[^0-9a-f]/, "", s); print s; exit}' $T/foer.sql)
    print -r -- "# anderledes: $match[3]
foer|$match[1]|$match[2]|${sum:--}|$KUN_PROD"
  done < <(sed -nE 's/^.*ERROR: +55000: T[KN]_FOER_TILSTAND: //p' $UD/gp-foer-$STEMPEL.fejl.txt | awk '{gsub(/\), /, ")\n"); print}') > $FORSLAG
  [[ -s $FORSLAG ]] || { rm -f $FORSLAG; return 0; }
  stop TILLAEG_GP_AFVIGELSE "$(grep -c '^foer|' $FORSLAG) ting, blokken bruger, er anderledes end i schema.sql og står ikke i tools/tillaeg-kerne-ddl/kendte-afvigelser.txt. Forslag til linjer: $FORSLAG (runbookens afsnit 5)"
}
afvigelse_katalog() {  # generalprøven, efter blokken: resten af kataloget
  local l side art noegle
  while IFS= read -r l; do
    side=${l%%|*}; l=${l#*|}; art=${l%%|*}; l=${l#*|}; noegle=${l%%|*}; l=${l#*|}
    print -rn -- "$l" > $T/afv
    print -r -- "$art $noegle|$side|$(sha $T/afv | cut -c1-32)|${${l[1,400]}//|/ }"
  done < <(LC_ALL=C comm -23 $T/p-efter $T/p-frisk | sed 's/^/1|/'; LC_ALL=C comm -13 $T/p-efter $T/p-frisk | sed 's/^/2|/') > $T/afv-alle
  LC_ALL=C awk -F'|' '{k[$1]; s[$1, $2]=$3} END{for (x in k) print "katalog|" x "|" ((x, 1) in s ? s[x, 1] : "-") "|" ((x, 2) in s ? s[x, 2] : "-")}' $T/afv-alle | LC_ALL=C sort > $T/afv-nu
  { grep '^katalog|' $T/kendte-afvigelser.txt || true; } | cut -d'|' -f1-4 | LC_ALL=C sort > $T/afv-kendt
  LC_ALL=C comm -23 $T/afv-nu $T/afv-kendt > $T/afv-nye
  l=$(LC_ALL=C comm -13 $T/afv-nu $T/afv-kendt | wc -l | tr -d ' ')
  (( l == 0 )) || print "BEMÆRK TILLAEG_AFVIGELSE_VAEK: $l af linjerne i kendte-afvigelser.txt passer ikke på denne base (runbookens afsnit 5)"
  if [[ -s $T/afv-nye ]]; then
    while IFS= read -r l; do
      noegle=${${l#katalog|}%%|*}
      awk -F'|' -v k="$noegle" '$1==k {print "# " ($2==1 ? "i basen:      " : "i schema.sql: ") $4}' $T/afv-alle
      print -r -- "$l|$KUN_PROD"
    done < $T/afv-nye > $FORSLAG
    stop TILLAEG_GP_AFVIGELSE "$(wc -l < $T/afv-nye | tr -d ' ') ting i kataloget er anderledes end i schema.sql og står ikke i tools/tillaeg-kerne-ddl/kendte-afvigelser.txt. Forslag til linjer: $FORSLAG (runbookens afsnit 5)"
  fi
  print "OK afvigelser: alle $(wc -l < $T/afv-nu | tr -d ' ') forskelle mellem basen og schema.sql er kendte og begrundede"
}
# En funktion, blokken erstatter, kan have en kendt afvigelse i basen (Supabases rettigheder). Den er i orden, når navnet og summen af hele linjen står i
# kendte-afvigelser.txt; afvigelse_katalog kontrollerer bagefter også summen i schema.sql.
ukendte_linjer() {  # linjer af kataloget ind; dem, der ikke er kendt i basen, ud
  local l r art noegle
  while IFS= read -r l; do
    r=$l; art=${r%%|*}; r=${r#*|}; noegle=${r%%|*}; r=${r#*|}
    print -rn -- "$r" > $T/ukendt
    grep -qF -- "katalog|$art $noegle|$(sha $T/ukendt | cut -c1-32)|" $T/kendte-afvigelser.txt || print -r -- "$l"
  done
}
kopi_foer() {  # generalprøven, før blokken
  paa_kopien gp-visning $T/kopi-visning.sql 'OK visning: ' \
    || stop TILLAEG_GP_VISNING "visningscachen er ikke det, basen selv regner ud, så et tillæg kan blive afvist på noget, det ikke har del i. Ret den, før blokken lægges på (runbookens afsnit 5)"
  katalog $T/katalog.sql $T/k-foer && katalog $PARITET $T/p-foer && med_ejere $T/p-foer || stop TILLAEG_GP "kataloget kunne ikke læses"
  laes gp-gaest-foer $T/gaest-tillaeg-kerne.sql 'OK gaest: ' || stop TILLAEG_GAEST "gæstens kontrol er ikke grøn på kopien før blokken"
  paa_kopien gp-fortryd-import-foer $T/kopi-fortryd.sql 'OK fortryd_import: ' || stop TILLAEG_GP_FORTRYD_IMPORT "fortrydelserne kunne ikke beregnes før blokken"
}
kopi_efter() {  # generalprøven, lige efter blokken
  local frisk=${GPDB}_frisk f a b
  katalog $T/katalog.sql $T/k-efter && katalog $PARITET $T/p-efter && med_ejere $T/p-efter || stop TILLAEG_GP "kataloget kunne ikke læses"
  laes gp-efter $T/$HJAELP[1] "$OK_EFTER" || stop TILLAEG_EFTER "opsætningen kan ikke læses for alle importer på kopien"
  # Kataloget, som det skal være: en frisk base af dette checkouts schema.sql og db-rls.sql. Lægges en anden blok på bagefter (SENERE), er dens sektion skåret fra.
  awk -v s="$SENERE" '$0=="-- BEGIN " s{p=1} !p{print} $0=="-- END " s{p=0}' $REPO/schema.sql > $T/schema.sql
  GPFRISK=$frisk
  createdb $frisk 2> $UD/gp-frisk-$STEMPEL.fejl.txt || stop TILLAEG_GP_FRISK "kan ikke oprette en frisk base"
  for f in $REPO/tests/sql/evidence-promotion-bootstrap.sql $T/schema.sql $REPO/db-rls.sql; do
    "${P[@]}" -d $frisk -f $f > /dev/null 2>> $UD/gp-frisk-$STEMPEL.fejl.txt || { dropdb $frisk; stop TILLAEG_GP_FRISK "den friske base kunne ikke bygges (udskrift $UD/gp-frisk-$STEMPEL.fejl.txt)"; }
  done
  katalog $PARITET $T/p-frisk $frisk || { dropdb $frisk; stop TILLAEG_GP_FRISK "den friske base har intet katalog"; }
  dropdb $frisk && GPFRISK=''
  { LC_ALL=C comm -13 $T/p-foer $T/p-efter | sed 's/^/+/'; LC_ALL=C comm -23 $T/p-foer $T/p-efter | sed 's/^/-/'; } > $GP_AENDRET
  a=$(sed -n 's/^+//p' $GP_AENDRET | LC_ALL=C sort | LC_ALL=C comm -23 - $T/p-frisk | ukendte_linjer | wc -l | tr -d ' ')
  b=$(sed -n 's/^-//p' $GP_AENDRET | LC_ALL=C sort | LC_ALL=C comm -12 - $T/p-frisk | wc -l | tr -d ' ')
  print "ANTAL katalog_aendret $(wc -l < $GP_AENDRET | tr -d ' ')"
  print "ANTAL katalog_oevrige_forskelle_fra_schema $(LC_ALL=C comm -3 $T/p-efter $T/p-frisk | wc -l | tr -d ' ')"
  (( a == 0 && b == 0 )) || stop TILLAEG_GP_KATALOG "det, blokken lagde på, er ikke det, schema.sql og db-rls.sql siger ($a linjer for meget, $b, der skulle være væk)"
  print "OK katalog: alt, blokken ændrede, er som i en frisk base af schema.sql og db-rls.sql"
  afvigelse_katalog
  laes gp-gaest-efter $T/gaest-tillaeg-kerne.sql 'OK gaest: ' || stop TILLAEG_GAEST "gæst eller medlem kan mere, end de må, på kopien"
  ens $UD/gp-gaest-foer-$STEMPEL.txt $UD/gp-gaest-efter-$STEMPEL.txt || stop TILLAEG_GAEST "gæst eller medlem ser noget andet efter blokken end før den"
  paa_kopien gp-fortryd-import-efter $T/kopi-fortryd.sql 'OK fortryd_import: ' || stop TILLAEG_GP_FORTRYD_IMPORT "fortrydelserne kunne ikke beregnes efter blokken"
  ens $UD/gp-fortryd-import-foer-$STEMPEL.txt $UD/gp-fortryd-import-efter-$STEMPEL.txt \
    || stop TILLAEG_GP_FORTRYD_IMPORT "fortrydelsen af en udgivet import er ikke den samme før og efter blokken. Find årsagen, før blokken lægges på (sammenlign $UD/gp-fortryd-import-foer-$STEMPEL.txt med -efter-)"
  if grep -qx 'ANTAL importer_fortrudt_helt 0' $UD/gp-fortryd-import-efter-$STEMPEL.txt; then
    print "BEMÆRK TILLAEG_INGEN_FORTRYDELIG: ingen udgivet import kan fortrydes på kopien (heller ikke før blokken), så en hel fortrydelse er IKKE prøvet på prods data; kun beregningen er"
  else print "OK fortryd_ens: skjul og fortryd gør det samme før og efter blokken"; fi
}
kopi_rundtur() {  # <foer|efter>: kataloget skal være præcis det, det var
  katalog $T/katalog.sql $T/k-nu || stop TILLAEG_GP "kataloget kunne ikke læses"
  ens $T/k-$1 $T/k-nu || stop TILLAEG_GP_RUNDTUR "kataloget er ikke præcis, som det var $([[ $1 == foer ]] && print 'før blokken' || print 'første gang blokken lå på')"
  print "OK rundtur_$1: kataloget er tegn for tegn det samme"
}
efter_hjaelp() {  # --efter
  laes efter $T/$HJAELP[1] "$OK_EFTER" || stop TILLAEG_EFTER "efterkontrollen er ikke grøn, se koden ovenfor (udskrift $UD/efter-$STEMPEL.fejl.txt)"
  laes gaest $T/gaest-tillaeg-kerne.sql 'OK gaest: ' || stop TILLAEG_GAEST "gæstekontrollen er ikke grøn. FEJL TK_GAEST_ADGANG ovenfor: gæst eller medlem kan mere, end de må. SQLSTATE 57014: kontrollen nåede ikke at blive færdig (udskrift $UD/gaest-$STEMPEL.fejl.txt)"
  if [[ ! -s $KATALOG_AENDRET ]]; then
    print "BEMÆRK TILLAEG_INTET_KATALOG: der er ingen generalprøve af præcis denne blok på maskinen, så kataloget er kun kontrolleret af verify-enheden"
    return 0
  fi
  katalog $PARITET $T/p-nu || stop TILLAEG_EFTER "kataloget kunne ikke læses"
  local a=$(sed -n 's/^+//p' $KATALOG_AENDRET | LC_ALL=C sort | LC_ALL=C comm -23 - $T/p-nu | wc -l | tr -d ' ') b=$(sed -n 's/^-//p' $KATALOG_AENDRET | LC_ALL=C sort | LC_ALL=C comm -12 - $T/p-nu | wc -l | tr -d ' ')
  (( a == 0 && b == 0 )) || stop TILLAEG_KATALOG "kataloget er ikke som på generalprøvens kopi: $a ting mangler eller er anderledes, og $b gamle er der stadig"
  print "OK katalog: det, blokken ændrede på kopien, er også ændret i $MILJOE"
}

# Antal rækker i hver tabel i public og private. De to første linjer er dem, --foer sammenligner med.
raekketal() {
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -c "SELECT 'ANTAL change_set ' || count(*) FROM public.change_set" -c "SELECT 'ANTAL change_event ' || count(*) FROM public.change_event" \
    -c "SELECT 'ANTAL raekker_' || n.nspname || '.' || c.relname || ' ' || (xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
          FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname IN ('public', 'private') AND c.relkind = 'r' ORDER BY n.nspname COLLATE \"C\", c.relname COLLATE \"C\""
}
# pg_restore nævner kun postens nummer; skemaet står i dumpets indholdsfortegnelse. En fejl er kun i orden, når posten hører til Supabases egne skemaer.
restore_hel() {  # <dump> <fejltekst>
  local uden
  ! grep -q 'COPY failed' $2 || { print -u2 "FEJL TILLAEG_GP_COPY: en tabels rækker kom ikke med: $(sed -nE 's/^.*COPY failed for table "([A-Za-z0-9_]+)".*$/\1/p' $2 | sort -u | paste -sd' ' -)"; return 1; }
  uden=$(awk '/^pg_restore: from TOC entry / {exit} /^pg_restore: error:/ {n++} END{print n+0}' $2)
  (( uden == 0 )) || { print -u2 "FEJL TILLAEG_GP_RESTORE_POST: $uden fejl uden for dumpets poster"; return 1; }
  pg_restore -l $1 > $T/poster || return 1
  awk -v ok="$SUPABASE_SKEMAER" 'BEGIN {split(ok, s, " "); for (i in s) mit[s[i]] = 1}
    function del(  i) {  # nummer; oid oid TYPE [ORD …] skema navn … ejer
      type = ""; for (i = 4; i <= NF && $i ~ /^[A-Z]+$/; i++) type = type (type == "" ? "" : " ") $i
      skema = $i; navn = $(i + 1); if (navn ~ /^[A-Z]+$/ && i + 2 <= NF) navn = navn " " $(i + 2); ejer = $NF }
    FNR == NR {if ($1 ~ /^[0-9]+;$/) post[$1] = $0; next}
    /^pg_restore: from TOC entry [0-9]+;/ {
      nr = $5; if (nr in set) next; set[nr] = 1
      if (!(nr in post)) {print "ukendt post " nr; next}
      $0 = post[nr]; del()
      if (skema in mit) next
      if (skema == "-" && type ~ /^(EXTENSION|EVENT TRIGGER|PUBLICATION)$/) next
      if (skema == "-" && type == "SCHEMA" && navn in mit) next
      if (skema == "-" && type ~ /^(COMMENT|ACL)$/) {split(navn, d, " "); if (d[1] == "EXTENSION" || d[1] == "EVENT" || (d[1] == "SCHEMA" && d[2] in mit)) next}
      if (type == "DEFAULT ACL" && ejer == "supabase_admin") next
      print type " " skema " " navn }' $T/poster $2 > $T/poster-fejl
  [[ ! -s $T/poster-fejl ]] || { sed 's/[^A-Za-z0-9_., ()-]/?/g; s/^/FEJL TILLAEG_GP_RESTORE_POST: /' $T/poster-fejl | head -20 >&2; return 1; }
}

# --- 4. tilstandene ------------------------------------------------------------------------------------------------------
case $TILSTAND in
  foer)
    laes foer $T/foer.sql 'OK foer: ' || stop TILLAEG_FOER "før-kontrollen er ikke grøn; intet er ændret (udskrift $UD/foer-$STEMPEL.fejl.txt)"
    laesetid foer
    a=($UD/$PRAEFIKS-*-foer-$BLOK.dump.antal(NOn))
    if (( ! $#a )) || [[ ! -f ${a[1]%.antal} ]]; then print "BEMÆRK TILLAEG_INGEN_BACKUP: der er ingen backup fra --backup; tag en, før blokken lægges på"
    elif cmp -s <(grep '^ANTAL change_' $a[1]) <(grep '^ANTAL change_' $UD/foer-$STEMPEL.txt); then print "OK backup_passer: der er ikke gemt noget siden ${${a[1]:t}%.antal}"
    else print "BEMÆRK TILLAEG_NYE_DATA: der er gemt noget siden ${${a[1]:t}%.antal}; tag en ny backup, før blokken lægges på"; fi
    ;;

  deploy)
    laeg_paa udrulning
    print "OK udrulning: blokken $BLOK er i $MILJOE, og verify-enheden er grøn. Næste:"
    faelder
    print -r -- "$KALD --efter"
    ;;

  efter)
    enhed '' || stop TILLAEG_EFTER "verify-enheden er ikke grøn i $MILJOE (udskrift $UD/verify-$STEMPEL.fejl.txt)"
    (( ! $#HJAELP )) || efter_hjaelp
    svartid '' || stop TILLAEG_MAAL "målingen svarede ikke, eller den var tom (udskrift $UD/maal-$STEMPEL.fejl.txt)"
    print "OK efter: blokken er på plads i $MILJOE"
    ;;

  fortryd)
    rul_tilbage fortryd-ddl
    print "OK fortryd-ddl: $FJERNET er fjernet i $MILJOE"
    faelder
    ;;

  backup)
    f=$UD/$PRAEFIKS-$STEMPEL-foer-$BLOK.dump
    dump_major=$(pg_dump --version | awk '{split($3, v, "."); print v[1]}')
    (( dump_major >= SRV_MAJOR )) || stop TILLAEG_BACKUP "pg_dump er version $dump_major, serveren $SRV_MAJOR — installér PostgreSQL $SRV_MAJOR's klient"
    [[ $MILJOE != prod || "${PGPORT:-5432}" == 5432 ]] || stop TILLAEG_BACKUP "backup kræver Supabases session pooler (port 5432)"
    antal=$(raekketal 2> $UD/backup-$STEMPEL.fejl.txt) || stop TILLAEG_BACKUP "kan ikke tælle rækkerne; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    HALV=$f
    pg_dump -Fc -f "$f" 2>> $UD/backup-$STEMPEL.fejl.txt || stop TILLAEG_BACKUP "pg_dump fejlede; der er ingen backup (udskrift $UD/backup-$STEMPEL.fejl.txt)"
    pg_restore -l "$f" > /dev/null 2>> $UD/backup-$STEMPEL.fejl.txt || stop TILLAEG_BACKUP "dumpet kan ikke læses igen; brug det ikke"
    # Tallene skal være dumpets: er der gemt noget imens, passer de måske ikke, og så ville generalprøven stoppe på det.
    [[ "$(raekketal 2>> $UD/backup-$STEMPEL.fejl.txt)" == "$antal" ]] || stop TILLAEG_BACKUP "der blev gemt noget i basen, mens dumpet blev taget; tag et nyt"
    HALV=''
    chmod 600 "$f"
    print -r -- "$antal" > $f.antal
    print "OK backup: $f"
    print "ANTAL backup_byte $(wc -c < "$f" | tr -d ' ')"
    print "OK backup_sha256: $(sha "$f")"
    print "Næste:"
    print -r -- "$KALD --generalproeve ${(q)f}"
    ;;

  generalproeve)
    [[ -f $DUMP && -r $DUMP ]] || stop TILLAEG_GP_DUMP "dumpfilen findes ikke: $DUMP"
    DUMP=${DUMP:A}
    [[ $DUMP != $REPO/* ]] || stop TILLAEG_GP_DUMP "dumpfilen ligger i repoet; dumps må kun ligge uden for det"
    pg_restore -l "$DUMP" > /dev/null 2> $UD/gp-dump-$STEMPEL.fejl.txt || stop TILLAEG_GP_DUMP "filen kan ikke læses som et dump (pg_dump -Fc)"
    [[ "$("${P[@]}" -c "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon', 'authenticated', 'service_role', 'postgres')")" == 4 ]] \
      || stop TILLAEG_GP_ROLLER "rollerne anon, authenticated, service_role og postgres skal findes lokalt (runbookens afsnit »Hvis noget går galt«)"
    # Tallene fra --backup er det eneste, der kan vise, at alle rækker kom med.
    [[ -s $DUMP.antal ]] && grep -q '^ANTAL raekker_' $DUMP.antal || stop TILLAEG_GP_ANTAL "ved siden af dumpet mangler $DUMP.antal med antallet af rækker i hver tabel; tag et nyt dump med --backup"
    fri=$(df -m "$("${P[@]}" -c 'SHOW data_directory')" | awk 'NR==2 {print $4}')
    print "ANTAL fri_disk_mb $fri"
    (( fri >= FRI_MB )) || stop TILLAEG_GP_PLADS "generalprøven kræver mindst $FRI_MB MB fri disk; intet kørt"
    # Først nu begynder en ny prøve. Bliver den rød, må --efter ikke sammenligne med den forrige.
    rm -f $KATALOG_AENDRET

    navn=tillaeg_gp_$STEMPEL; (( ! TEST )) || navn=${TESTBASE}_gp_$STEMPEL
    print "OK kopi_navn: $navn"
    GPDB=$navn
    createdb $navn 2> $UD/gp-createdb-$STEMPEL.fejl.txt || { GPDB=''; stop TILLAEG_GP_KOPI "kan ikke oprette $navn"; }
    export PGDATABASE=$navn
    # En fejl må ikke skrive data fra kopien i den lokale Postgres-log. Gælder fra næste forbindelse.
    for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 log_min_duration_sample=-1 \
             log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
      "${P[@]}" -c "ALTER DATABASE $navn SET ${g%%=*} = '${g#*=}'" 2>> $UD/gp-createdb-$STEMPEL.fejl.txt || stop TILLAEG_GP_LOG "logningen kunne ikke slås fra på kopien"
    done
    [[ "$("${P[@]}" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" == panicpanicnone ]] \
      || stop TILLAEG_GP_LOG "logningen kunne ikke slås fra på kopien"

    # Et Supabase-dump giver fejl i Supabases egne skemaer, og pg_restore slutter da med en fejlkode. Alt andet end dem er en fejl, og hver tabel i public og
    # private skal have lige så mange rækker som i basen, dumpet er taget af.
    f=$UD/gp-restore-$STEMPEL.fejl.txt
    rc=0
    # Kun med --verbose nævner pg_restore den post, en fejl hører til.
    LC_ALL=C pg_restore --verbose --no-owner -d $navn "$DUMP" > /dev/null 2> $f || rc=$?
    (( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' $f; } \
      || stop TILLAEG_GP_RESTORE "kopien er ikke hel: pg_restore nåede ikke til ende, exit $rc (udskrift $f)"
    print "ANTAL restore_fejl $(grep -c '^pg_restore: error:' $f || true)"
    restore_hel $DUMP $f || stop TILLAEG_GP_RESTORE "kopien er ikke hel (udskrift $f)"
    raekketal > $T/antal 2>> $f || stop TILLAEG_GP_ANTAL "rækkerne på kopien kunne ikke tælles"
    if ! cmp -s $T/antal $DUMP.antal; then
      { LC_ALL=C diff $DUMP.antal $T/antal || true; } | sed -nE 's/^< ANTAL ([A-Za-z0-9_.]+ [0-9]+)$/FEJL TILLAEG_GP_ANTAL: i dumpet \1/p; s/^> ANTAL ([A-Za-z0-9_.]+ [0-9]+)$/FEJL TILLAEG_GP_ANTAL: på kopien \1/p' | head -40 >&2
      stop TILLAEG_GP_ANTAL "kopien har ikke lige så mange rækker som dumpet, så den er ikke hel"
    fi
    print "OK raekketal: alle $(grep -c '^ANTAL raekker_' $T/antal) tabeller har lige så mange rækker på kopien som i dumpet"
    # Uden statistik kan planerne på en frisk kopi blive langt langsommere end i prod.
    "${P[@]}" -c 'ANALYZE' > /dev/null 2> $UD/gp-analyze-$STEMPEL.fejl.txt || stop TILLAEG_GP_RESTORE "ANALYZE på kopien fejlede (udskrift $UD/gp-analyze-$STEMPEL.fejl.txt)"
    print "OK kopi: $navn er indlæst, og Postgres-loggen er slået fra på den"

    laes gp-foer $T/foer.sql 'OK foer: ' || { afvigelse_foer; false; } || stop TILLAEG_FOER "kopien står ikke, som blokken forventer (udskrift $UD/gp-foer-$STEMPEL.fejl.txt)"
    laesetid gp-foer
    (( ! $#HJAELP )) || kopi_foer
    if [[ $BLOK != tillaeg-status ]]; then
      svartid -gp-foer || stop TILLAEG_GP "målingen svarede ikke på kopien før blokken, eller den var tom (udskrift $UD/maal-gp-foer-$STEMPEL.fejl.txt)"
    fi
    laeg_paa gp-blok
    enhed -gp1 || stop TILLAEG_GP "verify-enheden er ikke grøn på kopien"
    (( ! $#HJAELP )) || kopi_efter
    svartid -gp || stop TILLAEG_GP "målingen svarede ikke på kopien, eller den var tom (udskrift $UD/maal-gp-$STEMPEL.fejl.txt)"
    langsom=''
    if [[ $BLOK != tillaeg-status ]]; then
      t_foer=$(svartid_tal -gp-foer); t_efter=$(svartid_tal -gp)
      [[ -n $t_foer && -n $t_efter ]] || stop TILLAEG_GP "svartiden mangler i målingen"
      print "MAAL person_facts_foer $t_foer ms"
      print "MAAL person_facts_efter $t_efter ms"
      LC_ALL=C awk -v a=$t_foer -v b=$t_efter -v g=$GRAENSE_SVARTID 'BEGIN{exit !(b+0 > a*(1+g/100))}' && langsom="$t_foer ms før, $t_efter ms efter"
    fi
    rul_tilbage gp-fortryd
    (( ! $#HJAELP )) || kopi_rundtur foer
    print "OK tilbagerulning: kopien er som før blokken"
    laeg_paa gp-blok-igen
    enhed -gp2 || stop TILLAEG_GP "verify-enheden er ikke grøn efter blok, tilbagerulning og blok"
    (( ! $#HJAELP )) || kopi_rundtur efter
    gp=($UD/gp-(blok|fortryd|blok-igen)-$STEMPEL.txt)
    laase=$(cat $gp | awk -v v="$VENTEDE_LAASE" 'BEGIN{split(v,x," "); for(i in x) ok[x[i]]=1} $1=="ANTAL" && $2 ~ /^laas_/ && !($2 in ok) && !set[$2]++ {printf "%s  ", $2}')
    laas=$(cat $gp | LC_ALL=C awk -v g=$GRAENSE_LAAS '$1=="MAAL" && ($2=="blok_til_commit" || $2=="laas_til_commit" || $2=="fortryd") && $3+0 > g {printf "%s %s ms  ", $2, $3}')
    [[ -z $laase ]] || print -u2 "STOP TILLAEG_LAASE: uventede låse til COMMIT: $laase"
    [[ -z $laas ]] || print -u2 "STOP TILLAEG_LAAS_LANG: transaktionen var åben i over $GRAENSE_LAAS ms: $laas. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $langsom ]] || print -u2 "STOP TILLAEG_SVARTID: public_person_facts er over $GRAENSE_SVARTID % langsommere: $langsom. Er maskinen belastet, så kør generalprøven igen, når den er i ro"
    [[ -z $laase$laas$langsom ]] || exit 1
    GP_OK=1
    (( ! $#HJAELP )) || mv -f $GP_AENDRET $KATALOG_AENDRET
    print "OK generalproeve: alle trin er grønne; blokken er under $GRAENSE_LAAS ms om $([[ -n $DELT_BLOK ]] && print 'den låsende del' || print 'det hele') $LAASER"
    ;;
esac
