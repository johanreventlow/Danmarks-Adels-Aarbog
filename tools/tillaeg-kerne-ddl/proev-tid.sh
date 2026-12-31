# shellcheck shell=bash
# Fælles for proev-lokalt.sh og proev-lokalt-kerne.sh (source): tidskravet på en maskine, der er optaget af andet.
#   TILLAEG_TID_FAKTOR=3 bash tools/tillaeg-kerne-ddl/proev-lokalt….sh …
# Faktoren gælder kun PRØVENS bedømmelse: er svartiden det eneste røde i en generalprøve, godtages den op til faktoren gange kravet, og tallene skrives ud.
# koer-blok.zsh får den aldrig at se: den tages ud af miljøet her, og scriptet nægter i enhver tilstand at køre med den. Uden faktoren gælder kravet, som det står.
tid_faktor=${TILLAEG_TID_FAKTOR-1}
[[ "$tid_faktor" =~ ^[1-9]$ ]] || fail "TILLAEG_TID_FAKTOR skal være et helt tal fra 1 til 9"
unset TILLAEG_TID_FAKTOR

svartid_godtaget() {  # <udskrift af en generalprøve, der gav exit 1>
  local tal
  [ "$tid_faktor" -gt 1 ] && grep -q '^STOP TILLAEG_SVARTID' "$1" || return 1
  ! grep -E '^(FEJL|STOP)' "$1" | grep -qvE '^STOP (TILLAEG_SVARTID|generalproeve)' || return 1
  tal=$(sed -n 's/^MAAL person_facts_foer \([0-9.]*\) ms$/\1/p; s/^MAAL person_facts_efter \([0-9.]*\) ms$/\1/p' "$1" | tr '\n' ' ')
  LC_ALL=C awk -v f="$tid_faktor" '{exit !(NF == 2 && $1 > 0 && $2 <= $1 * 1.1 * f)}' <<< "$tal" || return 1
  echo "    BEMÆRK: svartiden $tal(ms før og efter) er over kravet på 10 %, men under $tid_faktor gange; kravet er IKKE vist opfyldt. $(uptime | sed 's/.*load/load/')"
}
