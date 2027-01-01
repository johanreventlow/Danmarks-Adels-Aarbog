#!/usr/bin/env bash
# Hjælperne til proev-lokalt-kerne.sh og proev-lokalt-nye.sh (#883); køres ikke selv. Filen indlæses fra repo-roden med . og kræver:
#   skabelon, navn, mappe   prøvens tre argumenter
#   blok                    den blok, prøven gælder (tillaeg-kerne eller tillaeg-nye-personer)
#   sha_navn                navnet på blokkens sum i koer-blok.zsh
# Den laver arbejdsmappen og hjælperne; baserne laver prøven selv.
# shellcheck shell=bash disable=SC2154,SC2034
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
  # Filnavnenes tidsstempel tages ud først: »…211850-foer« ligner et årstal.
  ! sed -E 's/[0-9]{14}//g' "$mappe/ud-$n.txt" | grep -iE 'falsk-adgangskode|Karen|Testgaard|Fiktiv|Opdigtet|Eksempel|17[0-9][0-9]-|18[0-9][0-9]-' > "$mappe/uventet" || fail "»$1« skrev data fra basen eller miljøet"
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
    zsh "$script" "$blok" --generalproeve "$2" > "$mappe/ud-$n.txt" 2>&1 || rc=$?
  if [ "$rc" != 0 ]; then
    svartid_godtaget "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "generalprøven blev ikke grøn"; }
    # Kun en grøn prøve gemmer kataloget til --efter; når prøven her godtager svartiden, gør den det i stedet for scriptet.
    cp "$(ls -t "$privat"/gp-katalog-aendret-*.txt | head -1)" "$privat/katalog-aendret-$blok-$(sed -n "s/^$sha_navn=\(............\).*/\1/p" $ddl/koer-blok.zsh).txt"
  fi
  udskrift_ok generalproeve
  skrev "$1"
}
nulevende() { skrev 'HUSK: disse fejlfiler kan rumme oplysninger om nulevende'; skrev "$privat/$1-"; }   # en rød kørsel nævner sin fejlfil
skrev() { grep -qF -- "$1" "$mappe/ud-$n.txt" || { cat "$mappe/ud-$n.txt" >&2; fail "udskriften mangler »$1«"; }; }
vis() { grep -E "$1" "$mappe/ud-$n.txt" | sed 's/^/    /'; }
katalog() { q "$base" -f $ddl/katalog.sql > "$1"; [ "$(wc -l < "$1")" -gt 3000 ] || fail "kataloget er tomt"; }
ens() { katalog "$mappe/nu"; cmp -s "$1" "$mappe/nu" || { diff "$1" "$mappe/nu" | cut -c1-200 | head -10 >&2 || true; fail "$2: kataloget er ændret"; }; }
ret() { q "$base" -c BEGIN -c 'SET LOCAL session_replication_role = replica' -c "$1" -c COMMIT > /dev/null; }   # en rettelse i prøvens egen base
dump() { koer 0 'OK backup: ' "$blok" --backup; local d; d=$(sed -n 's/^OK backup: //p' "$mappe/ud-$n.txt"); mv "$d" "$1"; mv "$d.antal" "$1.antal"; }

# Falske programmer foran i PATH: de kører det rigtige og ændrer én ting, så hver vagt i koer-blok.zsh prøves på det, den er der for. FALSK vælger hvad.
mkdir "$mappe/falsk"
for f in psql pg_restore grep df; do
  { echo '#!/usr/bin/env bash'; echo "rigtig=$(command -v $f)"; echo "tael=$mappe/falsk/tael"; } > "$mappe/falsk/$f"; chmod +x "$mappe/falsk/$f"
done
cat >> "$mappe/falsk/psql" <<'SH'
alt=" $* "
gang() { echo x >> "$tael-$1"; [ "$(wc -l < "$tael-$1")" -eq "$2" ]; }   # er det kald nr. $2 af slagsen?
case $FALSK in *:tx) [[ $alt == *"tillaeg sidste linje"* ]] || exec "$rigtig" "$@" ;; esac
case $FALSK in
  draebt:tx) kill -9 $$ ;;
  term:tx) kill -TERM $PPID; exit 0 ;;
  commit:tx) "$rigtig" "$@" || exit; echo 'psql: ERROR:  55P03: opdigtet, efter COMMIT' >&2; exit 3 ;;
  vaek:tx) "$rigtig" "$@" | sed '/^OK vaek: /d'; exit ;;
  laase:tx) "$rigtig" "$@" | sed 's/^MAAL laas_til_commit .*/MAAL laas_til_commit 5000.0 ms\
ANTAL laas_AccessExclusiveLock_person 1/'; exit ;;
  gaest) [[ $alt == *gaest-tillaeg-kerne.sql* ]] && gang gaest 2 && { "$rigtig" "$@" | sed 's/^\(SUM fakta anon 0 \).*/\1anderledes/'; exit; } ;;
  fortryd) [[ $alt == *kopi-fortryd.sql* ]] && gang fortryd 2 && { "$rigtig" "$@" | sed 's/^OK fortryd_import/ANTAL proeve 1\
&/'; exit; } ;;
  rundtur) [[ $alt == */katalog.sql* ]] && gang rundtur 3 && { "$rigtig" "$@"; echo 'fn|private.proeve()|x'; exit; } ;;
  katalog) [[ $alt == *inspect-catalog-parity.sql* ]] && gang katalog 2 && { "$rigtig" "$@"; echo 'fn|private.proeve()|x'; exit; } ;;
  frisk) [[ $alt == *"_frisk -f "*/schema.sql* ]] && { kill -TERM $PPID; exit 0; } ;;
  gammel) [[ $alt == ' --version ' ]] && { echo 'psql (PostgreSQL) 14.1'; exit; } ;;
esac
exec "$rigtig" "$@"
SH
cat >> "$mappe/falsk/pg_restore" <<'SH'
[[ $FALSK != ulaeselig ]] || { echo opdigtet >&2; exit 1; }
[[ $FALSK == post:* && " $* " == *' -d '* ]] || exec "$rigtig" "$@"
"$rigtig" "$@" || exit
post=$("$rigtig" -l "${@: -1}" | grep -E -- "^[0-9]+; [0-9]+ [0-9]+ ${FALSK#post:}( |\$)" | head -1)
[ -n "$post" ] || { echo 'posten findes ikke' >&2; exit 9; }
printf 'pg_restore: while PROCESSING TOC:\npg_restore: from TOC entry %s\npg_restore: error: could not execute query: ERROR:  opdigtet\nCommand was: x\n\npg_restore: warning: errors ignored on restore: 1\n' "$post" >&2
exit 1
SH
cat >> "$mappe/falsk/grep" <<'SH'
# Den første grep efter, at ændringen er gemt: den, der viser målingerne.
[[ $FALSK != gemt || "$*" != *'(MAAL|ANTAL)'*/@(udrulning|fortryd-ddl)-* ]] || kill -TERM $PPID
exec "$rigtig" "$@"
SH
cat >> "$mappe/falsk/df" <<'SH'
[[ $FALSK != plads ]] || { printf 'x\nx 1 1 1\n'; exit; }
exec "$rigtig" "$@"
SH
sed -i.bak '2i\
shopt -s extglob
' "$mappe/falsk/grep"
falsk() { rm -f "$mappe"/falsk/tael-*; miljoe=(PATH="$mappe/falsk:$PATH" FALSK="$1" "${@:2}"); }
privat=$mappe/privat/tillaeg-kerne
# Efter en grøn generalprøve: hver linje i listen passer på prøvens base, undtagen dem, der kun gælder prod (begrundelsen begynder med »prod: «), og der er ikke
# andre forskelle. En linje, der findes på begge sider, er to forskelle i tallet.
afvigelser_ok() {  # <listen>
  local egne prod linjer
  read -r egne prod linjer < <(awk -F'|' '$1=="katalog" && $5 ~ /^prod: / {p++; next} $1=="katalog" {e++; l += ($3 != "-") + ($4 != "-")} END{print e+0, p+0, l+0}' "$1")
  [ "$egne" -gt 0 ] || fail "$1 har ingen linjer for prøvens base"
  skrev "OK afvigelser: alle $egne "
  grep -qx "ANTAL katalog_oevrige_forskelle_fra_schema $linjer" "$mappe/ud-$n.txt" || fail "basen afviger på en ny måde fra schema.sql efter blokken"
  if [ "$prod" = 0 ]; then ! grep -q 'BEMÆRK TILLAEG_AFVIGELSE_VAEK' "$mappe/ud-$n.txt" || fail "en linje i $1 passer ikke på basen"
  else skrev "BEMÆRK TILLAEG_AFVIGELSE_VAEK: $prod af "; fi
}
