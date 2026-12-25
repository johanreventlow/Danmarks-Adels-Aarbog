# Kommandoerne i docs/runbooks/gendan-fra-sikkerhedskopi.md:  source tools/sikkerhedskopi/gendan.zsh  og så  gendan <trin>
# Indlæses i vinduet, så adgangskoden kun findes dér. Alt, der rører det nye projekt, ser først efter, at det er mærket med netop
# det id og den kopi (_g_rigtigt). Skærmen viser koder og antal, aldrig databasens egne fejltekster, for de kan rumme data.

unsetopt aliases  # vinduets egne genveje (fx rm -i) må ikke komme med ind i kommandoerne; slås til igen til sidst

GENDAN_V=${${(%):-%x}:A:h}
GENDAN_B=/opt/homebrew/opt/postgresql@17/bin
GENDAN_VORES='^[0-9]+; [0-9]+ [0-9]+ (([A-Z]+ )+(public|private) |SCHEMA - private |(ACL|COMMENT) - SCHEMA (public|private) |DEFAULT ACL - |POLICY storage objects )'

GENDAN_FASTE='STOP MAERKE (ANDET_PROJEKT|KONTROLSUM|ANDEN_KOPI|IKKE_TOMT)$|STOP RAEKKER$|ERROR:  [0-9A-Z]{3}[0-9][0-9A-Z]$|STOP GAEST (TABELLER [0-9]+|(anon|authenticated|medlem) (INGEN|[0-9]+ (NULEVENDE|PERSONER|FAKTA|FORBINDELSER|FAMILIEPLADSER|TEKSTER|NOTER|HISTORIER|HAENDELSER|BILLEDER|STEDER)))$'

gendan() {
  emulate -L zsh
  unsetopt aliases  # kommandoer inde i $( ) læses først, når de køres
  local hvad=${1-}
  (( $# )) && shift
  case $hvad in
    udpak|forbind|ryd) _g_$hvad "$@" ;;  # ændrer vinduets egne værdier
    tael|maerk|luk|udvidelser|data|koer-fil|regler|roller|sammenlign|find|skjul|billeder|gaest|konti|aabn|kode|net) ( setopt pipe_fail; umask 077; _g_${hvad/-/_} "$@" ) ;;
    *) _g_stop BRUG "ukendt trin; se vejledningen" ;;
  esac
}

_g_stop() { echo "STOP $1: $2"; return 1 }
# Spørger, og stopper ved Ctrl-D og et tomt svar. Svaret lægges i den kaldendes egen variabel; med s vises det ikke.
_g_spoerg() {
  read -r${3-} "$1?$2" && [[ -n ${(P)1} ]] || { echo; _g_stop AFBRUDT "intet svar; kommandoen er ikke gennemført"; return 1 }
  [[ -z ${3-} ]] || echo
}
_g_py() { /opt/homebrew/bin/python3 -I -B "$@" }
_g_sk() { zsh -f "$GENDAN_V/sikkerhedskopi.zsh" "$@" }
_g_psql() { "$GENDAN_B/psql" -X -w -q -P pager=off -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate "$@" }
_g_gammelt() { sed -n 's/^PROD_ID = "\([a-z]\{20\}\)".*/\1/p' "$GENDAN_V/miljoe.py" }

# Kører ét program. Dets egen tekst bliver i mappen; herfra vises kun koder fra listen GENDAN_FASTE, aldrig resten af linjen.
_g_koer() {
  local navn=$1 kode svar=$GENDAN_U/svar.txt
  shift
  "$@" > "$svar" 2>&1
  kode=$?
  (( kode == 0 )) && { echo "OK $navn"; return 0 }
  svar=$(grep -oE "$GENDAN_FASTE" "$svar" 2>/dev/null | head -1)
  echo "STOP $navn, kode $kode${svar:+: $svar}"
  return $kode
}

# En ændring af netop én række. Er det ikke én, rulles den tilbage uden en databasefejl: ved fejl skriver Postgres hele sætningen i sin log.
# Derfor får databasen heller aldrig et navn, en adresse eller en adgangskode i en sætning; det slås op her i vinduet.
_g_en() { [[ $(printf '%s\n' 'BEGIN;' "WITH x AS ($1 RETURNING 1) SELECT count(*) = 1 AS en FROM x \\gset" '\if :en' 'COMMIT;' '\echo EN' '\else' 'ROLLBACK;' '\endif' | _g_psql) == EN ]] || { echo "STOP RAEKKER"; return 1 } }

# --- kopien ------------------------------------------------------------------------------------------------------------
_g_udpak() {
  local navn mappe="$HOME/daa-gendan-$(date +%Y%m%d-%H%M%S)"
  unset GENDAN_U  # fejler det her, må den forrige kopi ikke blive brugt i stedet
  _g_spoerg navn "Kopiens navn: " || return 1
  mkdir -m 700 "$mappe" 2>/dev/null || { _g_stop MAPPE "mappen findes allerede; prøv igen"; return 1 }
  if ! _g_sk udpak "$navn" "$mappe"; then
    rmdir "$mappe" 2>/dev/null
    _g_stop UDPAK "kopien er ikke pakket ud"
    return 1
  fi
  GENDAN_U=$mappe
}

_g_felt() { _g_py -c 'import json, sys
v = json.load(open(sys.argv[1]))
for n in sys.argv[2:]: v = v[n]
print(v)' "$GENDAN_U/indhold.json" "$@" 2>/dev/null }
_g_raekker() { "$GENDAN_B/pg_restore" -a -n "$1" -t "$2" -f - "$GENDAN_U/db.dump" 2>/dev/null | awk '/^COPY /{i=1; next} /^\\\.$/{i=0} i{n++} END{print n+0}' }

_g_tael() {
  local par navn n ventet tid mangler filer=()
  [[ -s ${GENDAN_U-}/db.dump ]] || { _g_stop MAPPE "pak kopien ud først"; return 1 }
  "$GENDAN_B/pg_restore" --version > /dev/null 2>&1 || { _g_stop PROGRAM "pg_restore kan ikke starte; kopien fejler ikke noget"; return 1 }
  "$GENDAN_B/pg_restore" -f /dev/null "$GENDAN_U/db.dump" 2>/dev/null || { _g_stop KOPI "databasekopien kan ikke læses"; return 1 }
  for par in person:public.person fact:public.fact media:public.media konti:auth.users change_set:public.change_set change_event:public.change_event filer:; do
    navn=${par%%:*} par=${par#*:}
    if [[ -n $par ]]; then n=$(_g_raekker ${par%.*} ${par#*.}); else filer=("$GENDAN_U"/filer/**/*(N.)) n=${#filer}; fi &&
      ventet=$(_g_felt antal $navn) || { _g_stop TAELLING "$navn kan ikke tælles"; return 1 }
    echo "$navn $n"
    [[ $n == $ventet ]] || { _g_stop AFVIGER "$navn var $ventet, da kopien blev taget; vælg ikke en ældre kopi af den grund"; return 1 }
    (( n )) || echo "BEMÆRK TOM: $navn"
  done
  tid=$(_g_felt tid) && mangler=$(_g_felt mangler_i_storage) || { _g_stop TAELLING "kopiens dato kan ikke læses"; return 1 }
  (( mangler == 0 )) || echo "BEMÆRK MANGLER_I_STORAGE: $mangler billedfiler manglede allerede, da kopien blev taget"
  echo "OK tael: kopien er fra $tid"
}

# --- forbindelsen og mærket ----------------------------------------------------------------------------------------------
_g_forbind() {
  local v host id kode gammelt=$(_g_gammelt)
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done
  unset NY_ID
  _g_spoerg host "Værtsnavn: " && _g_spoerg id "Projektets id: " && _g_spoerg kode "Adgangskode: " s || return 1
  [[ -n $gammelt && $id =~ '^[a-z]{20}$' && $id != $gammelt && $host =~ '^[A-Za-z0-9.-]+$' && $host != *$gammelt* ]] ||
    { _g_stop FORKERT_PROJEKT "værtsnavnet eller id'et er skrevet forkert, eller det er det gamle projekt"; return 1 }
  typeset -g NY_ID=$id
  export PGHOST=$host PGPORT=5432 PGUSER=postgres.$id PGDATABASE=postgres PGPASSWORD=$kode PGCONNECT_TIMEOUT=20
  export PGSSLMODE=verify-full PGSSLROOTCERT=$GENDAN_V/supabase-ca.crt
  echo "OK forbind"
}

_g_id() {
  local gammelt=$(_g_gammelt)
  [[ -n $gammelt && ${NY_ID-} =~ '^[a-z]{20}$' && $NY_ID != $gammelt && ${PGUSER-} == postgres.$NY_ID && ${PGHOST-} != *$gammelt* ]] ||
    { _g_stop FORKERT_PROJEKT "kør »gendan forbind« med det nye projekt"; return 1 }
  [[ -s ${GENDAN_U-}/db.dump ]] || { _g_stop MAPPE "pak kopien ud først"; return 1 }
  KOPI=$(shasum -a 256 "$GENDAN_U/db.dump" | cut -c1-64)
}
_g_rigtigt() {
  local KOPI
  _g_id || return 1
  [[ $(_g_psql -Atc "SELECT projekt || ' ' || kopi FROM gendannelse.maerke" 2>/dev/null) == "$NY_ID $KOPI" ]] ||
    { _g_stop MAERKE "projektet er ikke mærket med denne kopi, eller det svarer ikke; intet er ændret"; return 1 }
}
_g_maerk() {
  local KOPI
  _g_id && _g_koer mærket _g_psql -v projekt=$NY_ID -v kopi=$KOPI -f "$GENDAN_V/maerke.sql" && echo $NY_ID > "$GENDAN_U/projekt.txt"
}

# --- data og regler --------------------------------------------------------------------------------------------------------
_g_luk() {
  local x sql=
  for x in TABLES SEQUENCES FUNCTIONS; do sql+="ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON $x FROM anon, authenticated, service_role;"; done
  _g_rigtigt && _g_koer standardrettigheder _g_psql -1 -c "$sql"
}

# Alle konti spærres, før de kan ses af andre end os. Kan det ikke lade sig gøre, bliver intet lagt ind.
GENDAN_SPAER="UPDATE auth.users SET banned_until = '2999-12-31';
DO \$\$ BEGIN IF EXISTS (SELECT 1 FROM auth.users WHERE banned_until IS NULL OR banned_until < now() + interval '100 years') THEN RAISE EXCEPTION 'STOP'; END IF; END \$\$;"
_g_indlaes() {
  local ud=("$GENDAN_B/pg_restore" --no-owner -f -) dump=$GENDAN_U/db.dump
  { echo 'BEGIN;' && $ud -a -n auth -t users "$dump" && echo "$GENDAN_SPAER" && $ud -a -n auth -t identities "$dump" &&
    $ud -L "$GENDAN_U/db.dump.liste" "$dump" && echo 'COMMIT;' } | _g_psql  # uden COMMIT rulles alt tilbage
}
_g_liste() { "$GENDAN_B/pg_restore" -l "$1" 2>/dev/null | grep -E "$GENDAN_VORES" | grep -vE 'DEFAULT ACL .* supabase_admin$' > "$1.liste" }
_g_udvidelser() {
  local kopiens projektets x mangler=0
  _g_rigtigt || return 1
  kopiens=$("$GENDAN_B/pg_restore" -l "$GENDAN_U/db.dump" 2>/dev/null | sed -n 's/^[0-9]*; [0-9]* [0-9]* EXTENSION - \([a-z_0-9-]*\).*/\1/p' | grep .) &&
    projektets=$(_g_psql -Atc "SELECT extname FROM pg_extension" 2>/dev/null) || { _g_stop UDVIDELSER "listen kan ikke læses"; return 1 }
  for x in ${(f)kopiens}; do (( ${${(f)projektets}[(Ie)$x]} )) || { echo "BEMÆRK mangler: $x"; mangler=1 }; done
  (( mangler )) || echo "OK udvidelser"
}
_g_data() {
  local findes par navn n ventet
  _g_rigtigt || return 1
  findes=$(_g_psql -Atc "SELECT to_regclass('public.person') IS NOT NULL" 2>/dev/null) || { _g_stop SVAR "projektet svarer ikke; intet er ændret"; return 1 }
  if [[ $findes == f ]]; then
    [[ $(_g_psql -Atc "SELECT count(*) FROM pg_default_acl, aclexplode(defaclacl) WHERE defaclrole = current_user::regrole AND defaclnamespace IN (0, 'public'::regnamespace)
      AND grantee IN ('anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)" 2>/dev/null) == 0 ]] || { _g_stop AABENT "kør »gendan luk« først; intet er lagt ind"; return 1 }
    _g_liste "$GENDAN_U/db.dump" || { _g_stop LISTE "kopiens indhold kan ikke læses"; return 1 }
    _g_koer data _g_indlaes && _g_koer optælling _g_psql -c ANALYZE || return 1
  fi
  for par in person:public.person fact:public.fact media:public.media konti:auth.users change_set:public.change_set change_event:public.change_event identiteter:auth.identities; do
    navn=${par%%:*} par=${par#*:}
    n=$(_g_psql -Atc "SELECT count(*) FROM $par" 2>/dev/null) && ventet=$(_g_raekker ${par%.*} ${par#*.}) && [[ $n == $ventet ]] ||
      { _g_stop ANTAL "$navn er ikke det samme som i kopien"; return 1 }
    echo "$navn $n"
  done
  echo "OK antal"
}

# Ændringer i prod samme dag som kopien eller senere, efter overskrifterne i docs/database-historik.md.
_g_aendringer() { _g_py -c 'import json, re, sys
fra = json.load(open(sys.argv[1]))["tid"][:10]
alle = 0
for x in open(sys.argv[2], encoding="utf-8"):
    if x.startswith("## ") and (d := re.findall(r"(\d{4})-(\d\d)-(\d\d)(?:/(?:(\d\d)-)?(\d\d))?", x)):
        alle += 1
        if max(f"{a}-{m2 or m}-{d2 or dag}" for a, m, dag, m2, d2 in d) >= fra: print(x[3:].strip())
sys.exit(not alle)' "$GENDAN_U/indhold.json" "$GENDAN_V/../../docs/database-historik.md" 2>/dev/null }
_g_koer_fil() {
  local fil
  _g_rigtigt && _g_spoerg fil "Filens navn: " || return 1
  [[ -f $fil ]] || { _g_stop FIL "den findes ikke; intet er ændret"; return 1 }
  _g_koer ændring _g_psql -1 -f "$fil"
}
_g_roller() { _g_rigtigt && _g_psql -Atc "SELECT rolname, rolconfig FROM pg_roles WHERE rolconfig IS NOT NULL ORDER BY 1" 2>/dev/null || _g_stop ROLLER "de kunne ikke læses" }
_g_regler() {
  local nye
  _g_rigtigt || return 1
  nye=$(_g_aendringer) || { _g_stop HISTORIK "docs/database-historik.md kan ikke læses"; return 1 }
  if [[ -n $nye && ${1-} != lagt-paa ]]; then
    echo "$nye"
    _g_stop AENDRINGER "databasen er ændret samme dag som kopien eller senere; intet er gjort"
    return 1
  fi
  _g_koer regler _g_psql -1 -f "$GENDAN_V/../../db-rls.sql" ||
    _g_stop AELDRE_DATABASE "intet er ændret; som regel bruger reglerne noget, kopien ikke har"
}

_g_opbygning() {
  _g_liste "$1" && "$GENDAN_B/pg_restore" -s --no-owner -L "$1.liste" -f - "$1" 2>/dev/null | grep -vE '^(--|\\(un)?restrict|$)' > "$1.sql"
}
_g_sammenlign() {
  local kode n U=$GENDAN_U
  _g_rigtigt && _g_koer læst "$GENDAN_B/pg_dump" -w -Fc -s -f "$U/ny.dump" || return 1
  _g_opbygning "$U/db.dump" && _g_opbygning "$U/ny.dump" || { _g_stop OPBYGNING "en af de to kan ikke læses"; return 1 }
  diff "$U/db.dump.sql" "$U/ny.dump.sql" > "$U/forskelle.txt" 2>/dev/null
  kode=$?
  (( kode < 2 )) || { _g_stop DIFF "sammenligningen fejlede"; return 1 }
  n=$(awk '/^[<>]/{n++} END{print n+0}' "$U/forskelle.txt") || { _g_stop DIFF "sammenligningen fejlede"; return 1 }
  cut -c1-200 "$U/forskelle.txt"
  echo "Linjer, der er forskellige: $n"
}

# --- det, der er sket siden kopien -----------------------------------------------------------------------------------------
_g_find() {
  local ord= sql liste
  case ${1-} in
    person) sql="SELECT id, visning_navn, levende, privat FROM public.person ORDER BY id" ;;
    billede) sql="SELECT id, titel, storage_path, maa_publiceres FROM public.media ORDER BY id" ;;
    manglende) sql="SELECT id, titel, sti FROM (SELECT id, titel, bucket, upload_status, storage_path AS sti FROM public.media
      UNION ALL SELECT m.id, m.titel, m.bucket, m.upload_status, v.storage_path FROM public.media m JOIN public.media_variant v ON v.media_id = m.id) f
      WHERE upload_status = 'klar' AND NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = f.bucket AND o.name = f.sti) ORDER BY 1, 3" ;;
    *) _g_stop BRUG "find person, find billede eller find manglende"; return 1 ;;
  esac
  _g_rigtigt || return 1
  [[ $1 == manglende ]] || _g_spoerg ord "En del af navnet eller titlen: " || return 1
  liste=$(_g_psql -At -F ' | ' -c "$sql" 2>/dev/null) || { _g_stop FIND "der kunne ikke søges"; return 1 }
  echo "${${sql#SELECT }%% FROM*}"
  print -r -- "$liste" | grep -iF -- "$ord" | grep . || echo "findes ikke"
}
_g_skjul() {
  local nr saet
  case ${1-} in
    person) saet="public.person SET privat = true" ;;
    billede) saet="public.media SET maa_publiceres = false" ;;
    *) _g_stop BRUG "skjul person eller skjul billede"; return 1 ;;
  esac
  _g_rigtigt || return 1
  _g_spoerg nr "Nummer: " || return 1
  [[ $nr =~ '^[0-9]+$' ]] || { _g_stop NUMMER "skriv kun nummeret"; return 1 }
  _g_koer skjult _g_en "UPDATE $saet WHERE id = $nr"
}

_g_billeder() { _g_rigtigt && _g_py "$GENDAN_V/laeg_op.py" "$GENDAN_U" "$NY_ID" }

_g_gaest() {
  _g_rigtigt && _g_koer gæstekontrol _g_psql -v VERBOSITY=terse -f "$GENDAN_V/gaestetjek.sql" && grep -oE 'OK (anon|authenticated|medlem): ser [0-9]+ personer, 0 nulevende og intet af det skjulte$|BEMÆRK medlem: basen har intet almindeligt medlem at prøve med$' "$GENDAN_U/svar.txt"
}

# --- konti og åbning -------------------------------------------------------------------------------------------------------
_g_konti() {
  _g_rigtigt || return 1
  _g_psql -At -F ' ' -c "SELECT coalesce(p.rolle, 'uden profil'), CASE WHEN u.banned_until > now() THEN 'spærret' ELSE 'ÅBEN' END, u.email
    FROM auth.users u LEFT JOIN public.profiles p USING (id) ORDER BY p.rolle = 'redaktion' DESC NULLS LAST, 3" 2>/dev/null || _g_stop KONTI "de kunne ikke læses"
}
_g_konto() {  # finder kontoens id her i vinduet, så adressen ikke når databasen
  local mail liste
  _g_rigtigt && _g_spoerg mail "Kontoens mailadresse: " s || return 1
  liste=$(_g_psql -At -F ' ' -c "SELECT id, lower(email) FROM auth.users WHERE email IS NOT NULL" 2>/dev/null) || { _g_stop KONTI "de kunne ikke læses"; return 1 }
  id=$(print -r -- "$liste" | GENDAN_MAIL=${(L)mail} awk '$2 == ENVIRON["GENDAN_MAIL"] {print $1}')
  [[ $id =~ '^[0-9a-f-]{36}$' ]] || { _g_stop KONTO "der er ikke netop én konto med den adresse; intet er ændret"; return 1 }
}
# Åbner én konto og sætter dens gamle adgangskode ud af kraft med en tilfældig, ingen kender. Den nye sættes med »gendan kode«.
_g_aabn() {
  local id
  _g_konto && _g_koer åbnet _g_en "UPDATE auth.users SET banned_until = NULL,
    encrypted_password = extensions.crypt(gen_random_uuid()::text || gen_random_uuid()::text, extensions.gen_salt('bf', 10)) WHERE id = '$id'"
}
_g_kode() { local id; _g_konto && _g_py "$GENDAN_V/saet_kode.py" "$GENDAN_U" "$NY_ID" "$id" }

_g_net_antal() {
  curl -fsS -I -H "apikey: $1" -H "Prefer: count=exact" "https://$NY_ID.supabase.co/rest/v1/person?select=id&$2" 2>/dev/null |
    tr -d '\r' | sed -nE 's|^[Cc]ontent-[Rr]ange: .*/([0-9]+)$|\1|p' | grep .
}
_g_net() { _g_proev_net || _g_stop NET "SLÅ DATA API FRA IGEN NU" }  # uanset hvorfor den stoppede
_g_proev_net() {
  local noegle skjulte synlige
  _g_rigtigt && _g_spoerg noegle "Den offentlige nøgle: " s || return 1
  skjulte=$(_g_net_antal "$noegle" "or=(levende.is.null,levende.is.true,privat.is.true,staged.is.true)") && [[ $skjulte == 0 ]] &&
    synlige=$(_g_net_antal "$noegle" "levende=is.false") && (( synlige > 0 )) && { echo "OK net: 0 skjulte, $synlige afdøde"; return 0 }
  _g_stop SVAR "skjulte: ${skjulte:-intet svar}, afdøde: ${synlige:-ikke prøvet}"
}

# --- oprydning -------------------------------------------------------------------------------------------------------------
_g_ryd() {
  local v m=${1:-${GENDAN_U-}} galt=0 svar
  m=${m:+$HOME/${m#$HOME/}}
  # En database, der kører i en anden mappe, kan være i brug i et andet vindue. Siger ejeren ikke STOP, sker der intet, heller ikke her.
  if [[ -n $m && $m != ${GENDAN_U-} && -d $m/klynge ]] && "$GENDAN_B/pg_ctl" -D "$m/klynge" status > /dev/null 2>&1; then
    _g_spoerg svar "Databasen i ${m:t} kører. Skriv STOP for at stoppe og slette den: " || return 1
    [[ $svar == STOP ]] || { _g_stop FORTRUDT "intet er ændret"; return 1 }
  fi
  for v in ${(k)parameters[(I)PG*]}; do unset $v; done
  unset NY_ID GENDAN_U
  [[ -z $m ]] || _g_slet "$m" || galt=1
  for v in "$HOME"/daa-gendan-<->-<->(N/); do
    _g_stop ANDRE "en mappe fra et andet vindue eller en tidligere dag; er den ikke i brug, så kør: gendan ryd ${v:t}" || galt=1
  done
  [[ ! -e $HOME/daa-udpak ]] || _g_stop DAA_UDPAK "~/daa-udpak ligger der stadig; slet den efter sikkerhedskopi.md, »Gendan i en lokal database«, trin 6" || galt=1
  (( galt == 0 )) && echo "OK ryd"
  return $galt
}
_g_slet() {
  local m=$1
  [[ $m =~ "^$HOME/daa-gendan-[0-9]{8}-[0-9]{6}$" && -d $m && ! -h $m ]] || { _g_stop NAVN "der er ingen mappe af det navn, som »gendan udpak« har lavet"; return 1 }
  if [[ -d $m/klynge ]]; then
    "$GENDAN_B/pg_ctl" -D "$m/klynge" -m fast -w stop > /dev/null 2>&1
    "$GENDAN_B/pg_ctl" -D "$m/klynge" status > /dev/null 2>&1
    (( $? == 3 )) || { _g_stop DATABASE "databasen i $m er ikke stoppet; mappen er IKKE slettet"; return 1 }
  fi
  rm -rf -- "$m"
  [[ ! -e $m ]] || { _g_stop RESTER "$m er ikke slettet"; return 1 }
  echo "OK slettet: $m"
}

setopt aliases
