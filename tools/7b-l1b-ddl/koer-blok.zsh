#!/usr/bin/env zsh
# 7b L1b (Task 19): prod-scriptet for de to navngivne blokke. Køres KUN af projektejeren i eget shell, fra et rent checkout af
# det godkendte commit. Runbook: docs/runbooks/2026-12-20-7b-l1b-import-ddl.md.
#
#   zsh tools/7b-l1b-ddl/koer-blok.zsh rygrad                   TØRLØB: udtræk + SHA-256-kontrol; ingen forbindelse
#   zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd                  TØRLØB for PR 3's blok
#   zsh tools/7b-l1b-ddl/koer-blok.zsh --foer                   læsende før-måling mod prod (READ ONLY-transaktion)
#   zsh tools/7b-l1b-ddl/koer-blok.zsh --backup                 pg_dump -Fc af prod til ~/.private/7b-l1b/ (0600) + sha256
#   zsh tools/7b-l1b-ddl/koer-blok.zsh rygrad --jeg-mener-det   PR 2's blok i prod
#   zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd --jeg-mener-det  PR 3's blok i prod (kun efter rygrad)
#   zsh tools/7b-l1b-ddl/koer-blok.zsh --efter                  læsende efterkontrol: før-målingen + verify-enhederne
#   zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd-ddl              TØRLØB for den forberedte DDL-fortryd (begge blokke)
#   zsh tools/7b-l1b-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det  DDL-fortryd i prod (kun i tilstand efter, uden importdata)
#
# --jeg-mener-det kører før-målingen (med -v forvent=foer, mellem eller efter), blokken og låserapporten i ÉN transaktion
# (psql -X -1 -v ON_ERROR_STOP=1). Afviger tilstanden, en md5 eller noget andet, stopper før-målingen, og intet er ændret. Efter
# COMMIT sendes NOTIFY pgrst, 'reload schema' (blokkene gør det ikke selv), og den læsende efterkontrol køres.
#
# Før enhver forbindelse: blokken udtrækkes fra checkoutet, som scriptet ligger i (præcis ét BEGIN/END-par), og blokkens,
# før-filens, låserapportens og verify-enhedernes SHA-256 skal være præcis værdierne nedenfor. Ukendte eller ekstra
# argumenter afvises. Timeouts sættes i transaktionen (blokken og før-filen gør det selv), ikke med PGOPTIONS (pooleren
# ignorerer den).
#
# Forbindelsen: SUPABASE_HOST/PORT/USER/PASSWORD/DB/SSLMODE i ~/.Renviron (udskrives aldrig); brugeren eller værten skal nævne
# prods projekt-id. Test: L1B_DDL_TEST=1 bruger PG*-miljøet mod en LOKAL unix-socket i stedet og skriver backup og udskrifter
# under L1B_DDL_PRIVAT_ROD (kun til lokale prøver; prods projekt-id må da ikke stå i miljøet). L1B_DDL_TEST skal være præcis 1
# eller usat; alt andet stopper med exit 2. Sessionerne hedder application_name 7b-l1b-ddl (PGAPPNAME). Mistes forbindelsen
# under deploy, siger scriptet UDFALD UKENDT og peger på --foer.
set -euo pipefail
setopt NO_XTRACE
umask 077
zmodload zsh/datetime

PROD_ID=xjnvdhajfyrcytatnzos
SHA_RYGRAD=7cec394a3ec238fb0e5990472b6564113cae8330671595bbba32228d0100e1f3
SHA_FORTRYD=569834e81ce6d7c8a63fee70c0998318f97417ac768af79da0d0aaa8a15ef5bd
SHA_FOER=afca48660726db4bd1e3221a28aa65534a5774d627a753fc9dd783ee75204f35
SHA_LAASE=6090a21789bf2769fc7c7f1b25e52f03449456d48a32dbcddafd75bfdf5cf467
SHA_ENHEDER=2bfa193c0d32f9c657148d1da560ffa6223645791a9d29fcd689815aed177fab
SHA_DDLF=1bc6625937a3e9827d47a4ae296521f1e13ff6342d8c453debf4e8a0bae1bd9d
ENHEDER=(import-rygrad-l1b import-fortryd-l1b import-evidens-l1a creation-import-l0 kortredaktoer-602 steder-kontekst steder-navneform)

COMMITTET=0; NABO_ROED=0
stop() {
  print -u2 -- "STOP: $1"
  (( COMMITTET )) && print -u2 -- "BLOKKEN ER COMMITTET — kør den ikke igen; gå til runbookens efterkontrol"
  exit 1
}
brug() { print -u2 "Brug: zsh koer-blok.zsh rygrad|fortryd|fortryd-ddl [--jeg-mener-det] | --foer | --efter | --backup"; exit 2; }

# --- argumenter (præcis én form; alt andet afvises) ----------------------------------------------------------------------
BLOK=''; TILSTAND=''
case "$#:${1:-}:${2:-}" in
  1:rygrad:|1:fortryd:|1:fortryd-ddl:)        BLOK=$1; TILSTAND=toerloeb ;;
  2:rygrad:--jeg-mener-det|2:fortryd:--jeg-mener-det|2:fortryd-ddl:--jeg-mener-det) BLOK=$1; TILSTAND=deploy ;;
  1:--foer:)   TILSTAND=foer ;;
  1:--efter:)  TILSTAND=efter ;;
  1:--backup:) TILSTAND=backup ;;
  *) brug ;;
esac

REPO=${0:A:h:h:h}
[[ -f $REPO/db-migrations.sql && -f $REPO/db-verify.sql && -f $REPO/tools/7b-l1b-ddl/koer-blok.zsh ]] \
  || stop "scriptet ligger ikke i et checkout ($REPO)"
F_FOER=$REPO/docs/runbooks/2026-12-20-7b-l1b-import-foer.sql
F_LAASE=$REPO/docs/runbooks/2026-12-20-7b-l1b-laase-rapport.sql
F_DDLF=$REPO/docs/runbooks/2026-12-20-7b-l1b-import-ddl-fortryd.sql
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

# Testflaget skal være præcis 1 eller helt usat; alt andet (true, yes, 0, tom streng …) er en fejl, aldrig et fald til prod.
if [[ -z ${L1B_DDL_TEST+x} ]]; then
  TEST=0
  [[ -z ${L1B_DDL_PRIVAT_ROD+x} ]] || { print -u2 "STOP: L1B_DDL_PRIVAT_ROD er sat uden L1B_DDL_TEST=1 — test eller prod?"; exit 2; }
elif [[ $L1B_DDL_TEST == 1 ]]; then
  TEST=1
else
  print -u2 "STOP: L1B_DDL_TEST skal være 1 eller usat (fik '${L1B_DDL_TEST}'); intet kørt"; exit 2
fi
if (( TEST )); then
  [[ -n ${L1B_DDL_PRIVAT_ROD:-} ]] || stop "testtilstand kræver L1B_DDL_PRIVAT_ROD"
  UD=$L1B_DDL_PRIVAT_ROD/7b-l1b
else
  UD=$HOME/.private/7b-l1b
fi
mkdir -p "$UD" && chmod 700 "$UD"
T=$(mktemp -d "$UD/tmp.XXXXXX")
trap 'rm -rf "$T"' EXIT

# --- 1. udtræk og SHA-256 (før enhver forbindelse) -----------------------------------------------------------------------
udtraek() {
  awk -v b="$2" -v e="$3" '$0==b{n++; if(n==1)p=1} p{print} $0==e&&p{p=0; m++} END{if(n!=1||m!=1) exit 1}' "$1" > "$4" \
    || stop "${2#-- } findes ikke præcis én gang i ${1:t}"
}
udtraek $REPO/db-migrations.sql '-- BEGIN import-rygrad-l1b' '-- END import-rygrad-l1b' $T/rygrad.sql
udtraek $REPO/db-migrations.sql '-- BEGIN import-fortryd-l1b' '-- END import-fortryd-l1b' $T/fortryd.sql
[[ "$(sha $T/rygrad.sql)" == $SHA_RYGRAD ]] || stop "import-rygrad-l1b har sha256 $(sha $T/rygrad.sql), godkendt $SHA_RYGRAD; intet kørt"
[[ "$(sha $T/fortryd.sql)" == $SHA_FORTRYD ]] || stop "import-fortryd-l1b har sha256 $(sha $T/fortryd.sql), godkendt $SHA_FORTRYD; intet kørt"
[[ "$(sha $F_FOER)" == $SHA_FOER ]] || stop "før-filen har sha256 $(sha $F_FOER), godkendt $SHA_FOER; intet kørt"
[[ "$(sha $F_LAASE)" == $SHA_LAASE ]] || stop "låserapporten har sha256 $(sha $F_LAASE), godkendt $SHA_LAASE; intet kørt"
: > $T/enheder.sql
for e in $ENHEDER; do
  udtraek $REPO/db-verify.sql "-- BEGIN-VERIFY $e" "-- END-VERIFY $e" $T/v-$e.sql
  cat $T/v-$e.sql >> $T/enheder.sql
done
[[ "$(sha $T/enheder.sql)" == $SHA_ENHEDER ]] || stop "verify-enhederne har sha256 $(sha $T/enheder.sql), godkendt $SHA_ENHEDER; intet kørt"
# Kør præcis de kontrollerede bytes: kopiér til tempmappen og kontrollér kopien.
cp $F_FOER $T/foer.sql; cp $F_LAASE $T/laase.sql; cp $F_DDLF $T/fortryd-ddl.sql
F_FOER=$T/foer.sql; F_LAASE=$T/laase.sql
[[ "$(sha $F_FOER)" == $SHA_FOER && "$(sha $F_LAASE)" == $SHA_LAASE ]] || stop "kopien af før-filen eller låserapporten afviger; intet kørt"
[[ "$(sha $T/fortryd-ddl.sql)" == $SHA_DDLF ]] || stop "DDL-fortryd-filen har sha256 $(sha $T/fortryd-ddl.sql), godkendt $SHA_DDLF; intet kørt"
HEAD=$(cd $REPO && git rev-parse HEAD)
print "Checkout $HEAD · SHA-256 OK: import-rygrad-l1b ${SHA_RYGRAD[1,12]}…, import-fortryd-l1b ${SHA_FORTRYD[1,12]}…, før-fil, låserapport, DDL-fortryd, ${#ENHEDER} verify-enheder"

# Hvilken tilstand før-filen skal finde, og hvad den efterlader.
case $BLOK in
  rygrad) forvent=foer; slut=mellem; navn=import-rygrad-l1b ;;
  fortryd) forvent=mellem; slut=efter; navn=import-fortryd-l1b ;;
  fortryd-ddl) forvent=efter; slut=foer; navn='DDL-fortryd af begge blokke' ;;
esac

if [[ $TILSTAND == toerloeb ]]; then
  print "TØRLØB ($BLOK): ingen forbindelse oprettet. Med --jeg-mener-det køres i ÉN transaktion:"
  print -r -- "  psql -X -1 -v ON_ERROR_STOP=1 -v forvent=$forvent -f ${F_FOER:t} -c '\timing on' -f <$navn, $(wc -l < $T/$BLOK.sql | tr -d ' ') linjer> -f ${F_LAASE:t}"
  if [[ $BLOK == fortryd-ddl ]]; then
    print "  derefter NOTIFY pgrst, 'reload schema' og før-målingen læsende (skal give tilstand foer og 65725957's md5'er)."
  else
    print "  derefter NOTIFY pgrst, 'reload schema' og den læsende efterkontrol (--efter)."
  fi
  print "TOERLOEB_OK"
  exit 0
fi

# --- 2. forbindelsen -----------------------------------------------------------------------------------------------------
if (( TEST )); then
  # Samme vagter som generalprøven: kun en lokal unix-socket.
  [[ "$(env)" != *$PROD_ID* ]] || stop "testtilstand må aldrig pege på prod (projekt-id i miljøet)"
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do [[ -z "${(P)v:-}" ]] || stop "testtilstand: $v er sat; kun en lokal socket er tilladt"; done
  [[ -z "${PGHOST:-}" || ( "${PGHOST:-}" == /* && "${PGHOST:-}" != *,* ) ]] || stop "testtilstand tillader kun én lokal unix-socket (PGHOST: ${PGHOST:-tom})"
  [[ -n "${PGDATABASE:-}" ]] || stop "testtilstand kræver PGDATABASE"
fi
unset PGOPTIONS PGHOSTADDR PGSERVICE PGSERVICEFILE
export PGAPPNAME=7b-l1b-ddl
if (( TEST )); then
  srv=$(psql -X -At -c "SELECT coalesce(host(inet_server_addr()),'')") || stop "testtilstand: kan ikke forbinde til $PGDATABASE"
  [[ -z "$srv" ]] || stop "testtilstand: serveren svarer over TCP ($srv), ikke unix-socket"
else
  for v in PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSSLMODE PGSSLROOTCERT PGPASSFILE; do unset $v; done
  while IFS='=' read -r k v; do
    [[ "$k" == SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE) ]] || continue
    v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
    case $k in
      SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
      SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;; SUPABASE_SSLMODE) export PGSSLMODE=$v;;
    esac
  done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB|SSLMODE)=' ~/.Renviron)
  : ${PGDATABASE:=postgres}; : ${PGSSLMODE:=require}; export PGDATABASE PGSSLMODE
  [[ -n "${PGHOST:-}" && -n "${PGUSER:-}" && -n "${PGPASSWORD:-}" ]] || stop "SUPABASE_HOST/USER/PASSWORD mangler i ~/.Renviron"
  [[ "$PGUSER" == *$PROD_ID* || "$PGHOST" == *$PROD_ID* ]] || stop "forbindelsen nævner ikke prods projekt-id"
fi
P=(psql -X -v ON_ERROR_STOP=1)
STEMPEL=$(date -u +%Y%m%d%H%M%SZ)
print "Forbindelse: ${PGUSER:-$USER} @ ${PGHOST:-socket}:${PGPORT:-5432}/$PGDATABASE (sslmode=${PGSSLMODE:-}) · $([[ $TEST == 1 ]] && print TEST || print PROD) · $TILSTAND"

laes_foer() {  # læsende før-måling; $1 = udskriftsfil
  "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -f $F_FOER > $1 2>&1 || { grep -E 'L1B_|ERROR' $1 >&2 || true; return 1; }
  grep -E 'transaction_read_only|L1B_' $1 | sed -E 's/^psql:[^ ]* //'
  grep -E '^ (public|private)\.[a-z_]+ +\| +[0-9]+$' $1 || true
  grep -qE '^ .* \| on +\|' $1 || stop "før-målingen kørte ikke i en READ ONLY-transaktion"
}
efterkontrol() {
  local fejl=0 ud
  laes_foer $UD/efter-$STEMPEL.txt || fejl=1
  grep -q 'L1B_FOER_OK: tilstand efter' $UD/efter-$STEMPEL.txt || { print "Før-målingen gav ikke tilstand efter"; fejl=1; }
  # Blokkenes to enheder afgør resultatet. De fem naboenheder er information: en af dem kan være rød i prod af en ældre
  # grund, og blokkene er allerede committet, når de køres. En rød naboenhed skal afklares, men ruller intet tilbage.
  for e in $ENHEDER; do
    ud=$UD/efter-$STEMPEL-$e.txt
    if "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -f $T/v-$e.sql > $ud 2>&1 && grep -q "OK: $e" $ud; then
      print "Verify $e: OK"
    elif [[ $e == import-rygrad-l1b || $e == import-fortryd-l1b ]]; then
      print "Verify $e: FEJL — $(grep -m1 -oE '(VERIFY_FAILED|FEJL|ERROR).*' $ud | cut -c1-200)"; fejl=1
    else
      print "Verify $e: FEJL (naboenhed, information; afklar før merge) — $(grep -m1 -oE '(VERIFY_FAILED|FEJL|ERROR).*' $ud | cut -c1-200)"
      NABO_ROED=1
    fi
  done
  return $fejl
}

case $TILSTAND in
  foer)
    laes_foer $UD/foer-$STEMPEL.txt || stop "før-målingen stoppede (se ovenfor; udskrift $UD/foer-$STEMPEL.txt)"
    print "FOER_OK: udskrift $UD/foer-$STEMPEL.txt"
    ;;
  efter)
    efterkontrol || stop "efterkontrollen er ikke grøn (udskrifter i $UD)"
    print "EFTER_OK$( (( NABO_ROED )) && print " (men en naboenhed er rød — se ovenfor)")"
    ;;
  backup)
    f=$UD/daa-prod-$STEMPEL-foer-7b-l1b.dump
    # pg_dump skal mindst have serverens hovedversion (prod: 17), ellers nægter den eller laver et ufuldstændigt dump.
    srv_major=$("${P[@]}" -At -c "SELECT current_setting('server_version_num')::int / 10000") || stop "kan ikke læse serverens version"
    dump_ver=$(pg_dump --version | awk '{print $3}'); dump_major=${dump_ver%%.*}
    print "pg_dump $dump_ver · server hovedversion $srv_major · port ${PGPORT:-5432}"
    (( dump_major >= srv_major )) || stop "pg_dump er version $dump_major, serveren $srv_major — installér PostgreSQL $srv_major's klient"
    if (( TEST )); then print "testtilstand: ingen pg_dump" > $f; else
      [[ "${PGPORT:-5432}" == 5432 ]] || stop "backup kræver Supabases session pooler (port 5432), ikke ${PGPORT}"
      pg_dump -Fc -f "$f" || stop "pg_dump fejlede (se ovenfor); ingen backup"
      pg_restore -l "$f" > /dev/null || stop "dumpet $f kan ikke læses af pg_restore -l"
    fi
    chmod 600 "$f"
    print "BACKUP_OK: $f  $(stat -f %z "$f") B  sha256 $(sha "$f")"
    ;;
  deploy)
    ud=$UD/deploy-$BLOK-$STEMPEL.txt
    t=$EPOCHREALTIME
    rc=0
    "${P[@]}" -1 -v forvent=$forvent -f $F_FOER -c '\timing on' -f $T/$BLOK.sql -f $F_LAASE > $ud 2>&1 || rc=$?
    if (( rc != 0 )); then
      grep -E 'ERROR|FATAL|L1B_|connection .*lost|server closed|could not' $ud | sed -E 's/^psql:[^ ]* //' >&2 || true
      if (( rc == 2 )) || grep -qE 'FATAL|connection to server was lost|server closed the connection|could not receive data|SSL SYSCALL' $ud; then
        stop "forbindelsen til serveren gik tabt under $navn (psql exit $rc; udskrift $ud). UDFALD UKENDT — kør --foer for at se tilstanden (L1B_TILSTAND), før noget køres igen"
      fi
      stop "$navn er IKKE kørt: transaktionen er rullet tilbage (psql exit $rc; udskrift $ud). 55P03/57014: find låseholderen (runbook afsnit 4) og prøv igen; andre fejl: stop og afklar"
    fi
    grep -q L1B_LAASE_RAPPORT_OK $ud || stop "låserapporten mangler i udskriften $ud — tjek med --efter, om blokken er committet"
    COMMITTET=1
    grep -E 'L1B_' $ud | sed -E 's/^psql:[^ ]* //'
    awk '/Lock *\|/' $ud
    print "DEPLOY: $navn committet på $(printf '%.0f' $(( (EPOCHREALTIME - t) * 1000 ))) ms; udskrift $ud"
    "${P[@]}" -q -c "NOTIFY pgrst, 'reload schema'" || print -u2 "ADVARSEL: NOTIFY pgrst fejlede — send den igen"
    if [[ $BLOK == fortryd-ddl ]]; then
      laes_foer $UD/efter-fortryd-ddl-$STEMPEL.txt || stop "før-målingen efter DDL-fortryd stoppede (udskrift $UD/efter-fortryd-ddl-$STEMPEL.txt)"
      grep -q 'L1B_FOER_OK: tilstand foer' $UD/efter-fortryd-ddl-$STEMPEL.txt || stop "før-målingen giver ikke tilstand foer efter DDL-fortryd"
      print "DEPLOY_OK: fortryd-ddl$([[ $TEST == 1 ]] && print ' (testtilstand)'): begge blokke er fortrudt; tilstand foer med 65725957's md5'er. Næste: get_advisors og runbookens afsnit 7.2"
    elif [[ $BLOK == rygrad ]]; then
      e=import-rygrad-l1b
      if "${P[@]}" -1 -c 'SET TRANSACTION READ ONLY' -f $T/v-$e.sql > $UD/efter-$STEMPEL-$e.txt 2>&1 && grep -q "OK: $e" $UD/efter-$STEMPEL-$e.txt; then
        print "Verify $e: OK"; print "DEPLOY_OK: rygrad$([[ $TEST == 1 ]] && print ' (testtilstand)'). Næste: koer-blok.zsh fortryd (tørløb), derefter fortryd --jeg-mener-det"
      else
        stop "verify $e er ikke grøn efter blokken (udskrift $UD/efter-$STEMPEL-$e.txt)"
      fi
    else
      efterkontrol || stop "efterkontrollen er ikke grøn (udskrifter i $UD)"
      print "DEPLOY_OK: begge blokke er i $([[ $TEST == 1 ]] && print 'testbasen (testtilstand)' || print prod)$( (( NABO_ROED )) && print " (men en naboenhed er rød — se ovenfor)"). Næste: get_advisors og runbookens efterkontrol"
    fi
    ;;
esac
