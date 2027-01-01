#!/usr/bin/env bash
# Sletning af bogens tekst (#883) mod samtidige ændringer: to rigtige forbindelser, begge rækkefølger, hver sag i sin egen base.
#
# Brug:  bash tests/sql/test-bogtekst-samtidig.sh <præfiks>
#   ONLY=<regex>             kun de sager, hvis navn passer (fx ONLY='^luk_')
#   BOGTEKST_DROP_DBS=1      slet skabelonen til sidst (sagernes egne baser slettes altid, når sagen er grøn)
#   BOGTEKST_LOG_DIR=<sti>   her lægges sessionernes logfiler; ellers $RUNNER_TEMP eller $TMPDIR
#   BOGTEKST_FEJL=<sql-fil>  køres mod skabelonen, før sagerne begynder: en bevidst fejl, som en sag skal fange
#   BOGTEKST_TMPL=<base>     brug en færdig skabelon (fejlfinding)
#
# S er sletningen, W den anden ændring, H holder porten (lås 911011).
#   _w  W er færdig, men ikke gemt; S skal ses vente på W's lås. Derefter gemmer W, og de udskudte triggere kører, mens S venter.
#   _s  S har alle sine låse og stopper ved porten, før den første række dækkes; W skal ses vente på S's lås.
# Hver sag kræver: den navngivne lås (ikke en tilfældig), præcis de ventede udfald, ingen 40P01, ingen rester i tilladelserne, og at A's
# ord bagefter ikke står andre steder, end hvis sletningen var kørt alene. Findes A stadig, gøres arbejdet færdigt, og så må ordet ikke
# stå nogen steder. Udskrift: sag|S|W|låsen, der blev ventet på. Kun navne på sager, tabeller og fejlkoder.
set -euo pipefail
cd "$(dirname "$0")/../.."
PFX=${1:?brug: test-bogtekst-samtidig.sh <præfiks>}
[[ $PFX =~ ^[a-z][a-z0-9_]{0,35}$ ]] || { echo "BOGTEKST_FEJL: ugyldigt præfiks" >&2; exit 2; }
unset PGOPTIONS
UD=$(mktemp -d "${BOGTEKST_LOG_DIR:-${RUNNER_TEMP:-${TMPDIR:?TMPDIR mangler}}}/bogtekst-samtidig.XXXXXX")
TMPL=${BOGTEKST_TMPL:-${PFX}_tmpl}
SAG=byg; DB=''; JOBS=(); EGEN_TMPL=0; ANTAL=0
exec 3>&1
ryd_op() {
  local rc=$? p
  if [ -n "$DB" ]; then
    psql -XAtq -d "$DB" -c "SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE datname=current_database() AND application_name LIKE 'bts_%' AND pid<>pg_backend_pid()" >/dev/null 2>&1 || true
    for p in ${JOBS[@]+"${JOBS[@]}"}; do wait "$p" 2>/dev/null || true; done
  fi
  if [ "$EGEN_TMPL" = 1 ] && [ "${BOGTEKST_DROP_DBS:-0}" = 1 ]; then dropdb "$TMPL" >/dev/null 2>&1 || true; fi
  [ "$rc" = 0 ] || printf 'BOGTEKST_SAMTIDIG_FEJL: %s (base %s, log %s)\n' "$SAG" "${DB:-ingen}" "$UD" >&3
  exit "$rc"
}
trap ryd_op EXIT
fejl() { printf 'FEJL %s: %s\n' "$SAG" "$*" >&3; exit 1; }
q() { psql -Xq -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null 2>>"$UD/byg.log" || { grep -v NOTICE "$UD/byg.log" | tail -5 >&3; return 1; }; }
a() { psql -XAtq -v ON_ERROR_STOP=1 -d "$DB" -c "$1" 2>>"$UD/byg.log"; }

# ---------------------------------------------------------------------------------------------------------------------
# Skabelonen: som tests/sql/test-bogtekst.sh, med porten og hjælperne oveni.
if [ -z "${BOGTEKST_TMPL:-}" ]; then
  [ -z "$(psql -XAtq -d postgres -c "SELECT 1 FROM pg_database WHERE left(datname,length('${PFX}_'))='${PFX}_' LIMIT 1")" ] || fejl "præfikset $PFX er i brug"
  createdb "$TMPL"; EGEN_TMPL=1
  for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$TMPL" -f "$f"; done
  q "$TMPL" -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT
  q "$TMPL" -f tests/sql/fixtures/bogtekst.sql
  q "$TMPL" -f tests/sql/fixtures/bogtekst-samtidig.sql
fi
[ -z "${BOGTEKST_FEJL:-}" ] || [ "$EGEN_TMPL" = 1 ] || fejl "BOGTEKST_FEJL ændrer skabelonen og kan ikke bruges med BOGTEKST_TMPL"
[ -z "${BOGTEKST_FEJL:-}" ] || q "$TMPL" -f "$BOGTEKST_FEJL"

# ---------------------------------------------------------------------------------------------------------------------
# Styringen af sessionerne.
start() {  # navn sql
  printf '%s\n' "$2" >"$UD/$SAG-$1.sql"
  ( rc=0
    psql -Xq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -d "$DB" -c "SET application_name='bts_$1'; SET statement_timeout='30s'; SET deadlock_timeout='200ms';" \
      -f "$UD/$SAG-$1.sql" >"$UD/$SAG-$1.log" 2>&1 || rc=$?
    printf '%s' "$rc" >"$UD/$SAG-$1.rc" ) &
  JOBS+=("$!")
}
# Venter $1 på $2 ved netop låsen $3? »n:<tekst>« og »h:<tekst>« er navngivne låse (hashtextextended og hashtext), »911011« porten,
# »r:<tabel>« en række i tabellen og »t:<tabel>« hele tabellen.
laasvilkaar() {
  local noegle
  case $1 in
    n:*) noegle="hashtextextended('${1#n:}',0)" ;;
    h:*) noegle="hashtext('${1#h:}')::bigint" ;;
    r:*) echo "l.locktype='transactionid' AND EXISTS (SELECT 1 FROM pg_locks t WHERE t.pid=l.pid AND t.locktype='tuple' AND t.granted AND t.relation='${1#r:}'::regclass)"; return ;;
    t:*) echo "l.locktype='relation' AND l.relation='${1#t:}'::regclass"; return ;;
    *) noegle=$1 ;;
  esac
  echo "l.locktype='advisory' AND l.objsubid=1 AND ((l.classid::bigint<<32)|l.objid::bigint)=$noegle"
}
venter() {
  local w=$1 b=$2 laas=$3 vilkaar k
  vilkaar=$(laasvilkaar "$laas")
  for k in {1..100}; do
    if [ "$(a "SELECT count(*) FROM pg_stat_activity w JOIN pg_stat_activity b ON b.pid=ANY(pg_blocking_pids(w.pid)) JOIN pg_locks l ON l.pid=w.pid AND NOT l.granted
        WHERE w.datname=current_database() AND w.application_name='bts_$w' AND b.application_name='bts_$b' AND $vilkaar")" != 0 ]; then return 0; fi
    # Er sessionen allerede færdig, kommer ventetiden aldrig.
    [ ! -f "$UD/$SAG-$w.rc" ] || break
    sleep 0.05
  done
  fejl "$w ventede ikke på $b ved $laas ($(a "SELECT string_agg(l.locktype||coalesce(' '||l.relation::regclass::text,''),',') FROM pg_locks l JOIN pg_stat_activity p USING (pid) WHERE p.datname=current_database() AND p.application_name='bts_$w' AND NOT l.granted"); $w: $(udfald "$w"))"
}
hold() {
  local k
  start H "BEGIN; SELECT pg_advisory_xact_lock(911011); SELECT pg_sleep(30); ROLLBACK;"
  for k in {1..100}; do
    [ "$(a "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND application_name='bts_H' AND wait_event='PgSleep'")" = 0 ] || return 0
    sleep 0.05
  done
  fejl "porten blev ikke lukket"
}
slip() { a "SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE datname=current_database() AND application_name='bts_H'" >/dev/null; }
faerdige() { local p; for p in "${JOBS[@]}"; do wait "$p" || true; done; }
# Udfaldet: OK, fejlkoden fra beskeden (P0001) eller SQLSTATE. En afvist sletning siger også hvorfor.
fejlkode() { sed -nE 's/.*ERROR:  P0001: (PURGE_BLOKERET: [a-z_]+|[A-Z0-9_]+).*/\1/p; s/.*ERROR:  ([A-Z0-9]{5}): .*/\1/p' "$1" | head -1; }
udfald() {
  local c; c=$(fejlkode "$UD/$SAG-$1.log")
  if [ -n "$c" ]; then echo "$c"
  elif [ ! -f "$UD/$SAG-$1.rc" ]; then echo ikke_faerdig
  elif [ "$(cat "$UD/$SAG-$1.rc")" != 0 ]; then echo ukendt_fejl
  else echo OK; fi
}
skal() { [ "$2" = "$3" ] || fejl "$1 gav »$2«, ventet »$3«"; }

som() { printf 'SET LOCAL ROLE authenticated; %s RESET ROLE;' "$1"; }
slet() { som "SELECT bogtekst_test.slet('$1');"; }
# Rækkerne med A's ord, når sletningen $1 er kørt alene (rullet tilbage).
maal_alene() {
  psql -Xq -v ON_ERROR_STOP=1 -d "$DB" >/dev/null 2>"$UD/$SAG-alene.log" <<SQL || fejl "sletningen $1 kan ikke køres alene: $(sed -nE 's/.*ERROR:  ([^ ]+).*/\1/p' "$UD/$SAG-alene.log" | head -1)"
BEGIN;
$(slet "$1")
SET CONSTRAINTS ALL IMMEDIATE;
\copy (SELECT tabel,bogtekst_test.noegle(tabel,pk,r) FROM bogtekst_test.med_ord('Zaxaria')) TO '$UD/$SAG-alene.txt'
ROLLBACK;
\copy bogtekst_test.alene FROM '$UD/$SAG-alene.txt'
SQL
}
W_alene() {
  printf 'BEGIN;\n%s\nSET CONSTRAINTS ALL IMMEDIATE;\nROLLBACK;\n' "$W" >"$UD/$SAG-foer.sql"
  psql -Xq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -d "$DB" -f "$UD/$SAG-foer.sql" >"$UD/$SAG-foer.log" 2>&1 || fejl "W kan ikke køres alene: $(fejlkode "$UD/$SAG-foer.log")"
}

# Én sag. Opsætningen (en funktion) laver valget S og sætter W. Resten er forventningerne:
#   $1 navn  $2 rækkefølge (w|s)  $3 opsætning  $4 låsen, taberen venter ved  $5 S's udfald  $6 W's udfald
#   $7 S igen med en ny forhåndsvisning, når den tabte (ellers -)  $8 vinderen, hvis ord måles (S, W eller -)  $9 portens sted (DAEK), eller
#   UDLOEB, når S skal vente længere end sin låsegrænse
sag() {
  local navn=$1 orden=$2 opsaet=$3 laas=$4 vil_s=$5 vil_w=$6 igen=$7 vinder=$8 sted=${9:-DAEK} rest n
  SAG=${navn}_$orden
  if [ -n "${ONLY:-}" ] && ! [[ $SAG =~ $ONLY ]]; then return 0; fi
  DB="${PFX}_$SAG"; JOBS=(); W=''; ANTAL=$((ANTAL+1))
  createdb -T "$TMPL" "$DB"
  $opsaet
  a "UPDATE bogtekst_test.valg SET vis=bogtekst_test.se(navn)" >/dev/null || fejl "forhåndsvisningen"
  [ "$vinder" = - ] || maal_alene "$vinder"
  W_alene
  hold
  if [ "$orden" = w ]; then
    start W "BEGIN; $W SET LOCAL lock_timeout=0; SELECT pg_advisory_xact_lock(911011); COMMIT;"
    venter W H 911011
    start S "BEGIN; $(slet S) COMMIT;"
    venter S W "$laas"
    # W bliver ved med at holde låsen, til S har givet op.
    if [ "$sted" = UDLOEB ]; then wait "${JOBS[2]}" || true; fi
  else
    start S "BEGIN; SET LOCAL bogtekst_test.pause='$sted'; $(slet S) COMMIT;"
    venter S H 911011
    start W "BEGIN; $W COMMIT;"
    venter W S "$laas"
  fi
  slip; faerdige
  ! grep -qE 'ERROR:  (40P01|57014)' "$UD/$SAG-S.log" "$UD/$SAG-W.log" || fejl "baglås eller hængende session (S: $(udfald S), W: $(udfald W))"
  skal S "$(udfald S)" "$vil_s"; skal W "$(udfald W)" "$vil_w"
  skal rester "$(a "SELECT (SELECT count(*) FROM private.bogtekst_tilladelse)+(SELECT count(*) FROM private.person_purge_manifest)")" 0
  if [ "$vinder" != - ]; then
    skal "ord uden for det, sletningen alene lader stå" "$(a "SELECT string_agg(DISTINCT m.tabel,' ') FROM bogtekst_test.med_ord('Zaxaria') m WHERE NOT EXISTS (SELECT 1 FROM bogtekst_test.alene x WHERE x.tabel=m.tabel AND x.noegle=bogtekst_test.noegle(m.tabel,m.pk,m.r))")" ''
  else
    skal 'dækkede rækker efter en tabt sletning' "$(a "SELECT count(*) FROM bogtekst_test.med_ord('█')")" 0
  fi
  # Rullet tilbage, så efterprøven nedenfor stadig har A og kan måle, om hele arbejdet kan gøres færdigt.
  if [ "$igen" != - ]; then
    printf "BEGIN; UPDATE bogtekst_test.valg SET vis=bogtekst_test.se(navn) WHERE navn='S'; %s SET CONSTRAINTS ALL IMMEDIATE; ROLLBACK;" "$(slet S)" >"$UD/$SAG-igen.sql"
    rest=OK; psql -Xq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -d "$DB" -f "$UD/$SAG-igen.sql" >"$UD/$SAG-igen.log" 2>&1 || rest=$(fejlkode "$UD/$SAG-igen.log")
    skal 'S igen' "$rest" "$igen"
  fi
  # Efterprøven. En åben import og en ventende godkendelse spærrer med rette: importen regnes for fortrudt og godkendelsen for udløbet.
  # Er A slettet af vinderen, er hun målt ovenfor.
  if [ "$(a "SELECT count(*) FROM public.person WHERE id=bogtekst_test.id('A')")" = 1 ]; then
    a "BEGIN; SET LOCAL session_replication_role=replica; UPDATE private.creation_import SET status='fortrudt' WHERE private.bogtekst_import_aaben(id); UPDATE private.reimport_authorization SET status='expired' WHERE status='issued'; COMMIT" >/dev/null
    rest=$(a "SELECT bogtekst_test.faerdig()") || fejl "arbejdet kan ikke gøres færdigt: $(sed -nE 's/.*ERROR:  ([^ ]+).*/\1/p' "$UD/byg.log" | tail -1)"
    skal 'ord tilbage til sidst' "$rest" ''
  fi
  if declare -F "efter_$navn" >/dev/null; then "efter_$navn" "$orden"; fi
  printf '%s|%s|%s|%s%s\n' "$SAG" "$(udfald S)" "$(udfald W)" "$laas" "$([ "$igen" = - ] || echo "|igen: $igen")"
  dropdb "$DB"; DB=''
}

# ---------------------------------------------------------------------------------------------------------------------
# Redaktørens valg. Kun id'er; opslagene står i fixturen.
valg_person() { q "$DB" -c "INSERT INTO bogtekst_test.valg(navn,hel_person,person) VALUES ('$1',true,bogtekst_test.id('$2'))"; }
valg_post() { q "$DB" -c "INSERT INTO bogtekst_test.valg(navn,hel_person,person,poster) VALUES ('$1',false,bogtekst_test.id('A'),ARRAY[bogtekst_test.post('$2','$3')])"; }
valg_ubundet() { q "$DB" -c "INSERT INTO bogtekst_test.valg(navn,hel_person,personaer) VALUES ('$1',false,ARRAY[bogtekst_test.ubundet()])"; }

# 1. Udgivelse. Biografien lægges først tilbage til kladde, så den kan udgives igen.
udgiv() {  # person kilde nøgle
  local sum; sum=$(a "SELECT bogtekst_test.til_kladde('$1','$2','$3')") || fejl "kladden"
  W=$(som "SELECT bogtekst_test.redaktoer(),public.red_publicer_person_narrative_record(bogtekst_test.id('$1'),bogtekst_test.id('$2'),'$3','$sum');")
}
op_udgiv_egen() { udgiv A liste1 'L1#2'; valg_person S A; }
op_udgiv_post() { udgiv F liste2 bt-f/2; valg_post S liste2 bt-f/2; }
# F's biografi nævner A og vælges på kontrollisten sammen med kildepersonen uden profil. F's egen post er ikke med i valget,
# og W trækker biografien tilbage (samme vej og låse som en udgivelse; F's biografi har hændelser og kan ikke omskrives).
op_udgiv_fund() {
  q "$DB" <<'SQL'
INSERT INTO bogtekst_test.valg(navn,hel_person,personaer,fund)
  SELECT 'S',false,ARRAY[bogtekst_test.ubundet()],jsonb_build_array(jsonb_build_object('tabel','public.narrative','pk',jsonb_build_object('id',b.narrative_id),'kolonne','tekst'))
    FROM private.narrative_record_publication b WHERE b.source_record_id=bogtekst_test.post('liste1','L1#1');
SQL
  W=$(som "SELECT bogtekst_test.redaktoer(),public.red_tilbagetraek_person_narrative_record(bogtekst_test.id('F'),bogtekst_test.id('liste1'),'L1#1','$(a "SELECT bogtekst_test.biografi_sum('F','liste1','L1#1')")');")
}
# Overskriften over B's post nævner A og vælges på A's kontrolliste, mens B's biografi udgives med mere tekst.
op_udgiv_overskrift() {
  q "$DB" <<'SQL'
INSERT INTO bogtekst_test.valg(navn,hel_person,person,fund)
  SELECT 'S',false,bogtekst_test.id('A'),jsonb_agg(DISTINCT jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne'))
    FROM (SELECT bogtekst_test.redaktoer()) r,LATERAL (SELECT public.red_slet_person_helt_preview(bogtekst_test.id('A')) AS v) p,jsonb_array_elements(p.v#>'{bogtekst,kontrol}') k
   WHERE k->>'tabel'='private.source_record_placement' AND (SELECT source_record_id FROM private.source_record_placement WHERE id=(k->'pk'->>'id')::uuid)=bogtekst_test.post('liste1','L1#3');
SQL
  W=$(som "SELECT bogtekst_test.redaktoer(),public.red_revider_publiceret_person_narrative_record(bogtekst_test.id('B'),bogtekst_test.id('liste1'),'L1#3',(SELECT max(n.tekst) FROM public.narrative n WHERE n.subjekt_type='person' AND n.subjekt_id=bogtekst_test.id('B') AND n.source_id=bogtekst_test.id('liste1'))||' Boede i Nordby.','$(a "SELECT bogtekst_test.biografi_sum('B','liste1','L1#3')")');")
}
# 2. Importvinduet.
op_luk() { valg_person S A; W=$(som "SELECT bogtekst_test.redaktoer(),public.red_luk_import_vindue(bogtekst_test.uid('import_udgivet'));"); }
op_genaabn() { valg_person S A; W=$(som "SELECT bogtekst_test.redaktoer(),public.red_genaabn_import(bogtekst_test.uid('import_fortrudt'));"); }
# Den, der kommer først, lukker vinduet, og grunden bliver stående.
efter_luk() { skal vindue "$(a "SELECT vindue_lukket_grund FROM private.creation_import WHERE id=bogtekst_test.uid('import_udgivet')")" "$([ "$1" = w ] && echo fremmed_aendring || echo bogtekst_daekket)"; }
# 3. Importprogrammet: en ny kørsel med den tekst, der slettes, og en overgang af den udgivne import.
op_import() { a "SELECT bogtekst_test.ny_import()" >/dev/null; valg_post S liste2 bt-s-a; W="SELECT bogtekst_test.koer('import2');"; }
op_skriver() { op_import; W="SELECT bogtekst_test.koer('import2',false);"; }
skjul() { a "SELECT bogtekst_test.ny_overgang('skjul',bogtekst_test.uid('import_udgivet'),'hide')" >/dev/null; W="SELECT bogtekst_test.koer('skjul');"; }
op_skjul() { valg_ubundet S; skjul; }
op_skjul_person() { valg_person S A; skjul; }
# Et valgt sted i en liste, hvor A ellers ikke står. w: en påstand om B, så kun stedets kilde siger, at listens importer skal låses.
# s: teksten fra den fortrudte import, som den ventende import vil skrive igen.
valg_fund_i_liste2() {  # hvilke linjer på kontrollisten
  a "SELECT bogtekst_test.kun_liste1()" >/dev/null
  q "$DB" -v linjer="$1" <<'SQL'
INSERT INTO bogtekst_test.valg(navn,hel_person,person,fund)
  SELECT 'S',false,bogtekst_test.id('A'),jsonb_agg(jsonb_build_object('tabel',k->'tabel','pk',k->'pk','kolonne',k->'kolonne')||CASE WHEN k->>'tabel'='public.assertion' THEN k#>'{steder,0}' ELSE '{}' END)
    FROM (SELECT bogtekst_test.redaktoer()) r,LATERAL (SELECT public.red_slet_person_helt_preview(bogtekst_test.id('A')) AS v) p,jsonb_array_elements(p.v#>'{bogtekst,kontrol}') k
   WHERE k->>'source_id'=bogtekst_test.id('liste2')::text AND CASE :'linjer' WHEN 'paastand' THEN k->>'tabel'='public.assertion' ELSE k->>'tabel'='private.source_observation'
     AND k#>>'{pk,id}' IN (SELECT b.id::text FROM private.source_observation b JOIN private.source_record_anchor_event a ON a.occurrence_id=b.occurrence_id WHERE a.source_record_id IN (bogtekst_test.post('liste2','bt-s-a'),bogtekst_test.post('liste2','bt-s-f'))) END;
SQL
}
op_fund_paastand() { op_import; q "$DB" -c "DELETE FROM bogtekst_test.valg"; valg_fund_i_liste2 paastand; }
op_fund_tekst() { op_import; q "$DB" -c "DELETE FROM bogtekst_test.valg"; valg_fund_i_liste2 tekst; }
# A slettes, og liste 2 er kun et spor: dens skriverlåse skal tages i det første trin som de andre. Tog sletningen dem efter kontraktlåsen, ville
# den vente på importen med den lås i hånden, som importen selv skal bruge.
op_spor() { op_import; q "$DB" -c "DELETE FROM bogtekst_test.valg"; a "SELECT bogtekst_test.spor_i_liste2()" >/dev/null; valg_person S A; }
# 4 og 6. En rettelse af F's post, hvor A er nævnt: som en kørsel med sin godkendelse og som en ny godkendelse alene. Elementet ligger i
# skabelonen.
rettelse() { a "SELECT bogtekst_test.godkend('rettelse')" >/dev/null; W="SELECT bogtekst_test.koer('rettelse');"; }
op_rettelse() { valg_post S liste1 'L1#1'; rettelse; }
op_rettelse_person() { valg_person S A; rettelse; }
op_godkend() { valg_person S A; W="SELECT bogtekst_test.godkend('rettelse');"; }
# 5. To sletninger, der begge rører F's post.
op_to_poster() { valg_post S liste1 'L1#1'; valg_post W liste1 'L1#1'; W=$(slet W); }
op_person_post() { valg_person S A; valg_post W liste1 'L1#1'; W=$(slet W); }
efter_person_post() {
  [ "$1" = s ] || return 0
  a "UPDATE bogtekst_test.valg SET vis=bogtekst_test.se(navn) WHERE navn='W'; BEGIN; $(slet W) COMMIT;" >/dev/null || fejl "W kan ikke slette posten bagefter"
  skal 'F-posten bagefter' "$(a "SELECT verbatim_text ~ '^█+$' FROM private.source_observation b JOIN private.source_record_anchor_event x ON x.occurrence_id=b.occurrence_id AND x.decision_status='accepted' WHERE x.source_record_id=bogtekst_test.post('liste1','L1#1') AND b.parent_observation_id IS NULL AND b.observation_kind NOT LIKE 'header%'")" t
}
# 7. Kildepersonen får en profil imens.
op_profil() {
  valg_ubundet S
  W=$(som "SELECT bogtekst_test.redaktoer(),public.red_afgoer_source_persona('$(a "SELECT bogtekst_test.ubundet()")',0,'same',bogtekst_test.id('A'),'Samme person som i den nye udgave','{\"basis\":\"web_detail\"}');")
}

#   navn          orden opsætning, låsen, S, W, S igen, vinder, portens sted
# 1. Udgivelse. S først: biografien er væk eller dækket, så udgivelsens sum passer ikke.
sag udgiv_egen      w op_udgiv_egen         r:private.source_record                                        PURGE_PREVIEW_AENDRET            OK                                     OK                                       -
sag udgiv_egen      s op_udgiv_egen         r:private.source_record                                        OK                               NARRATIVE_RECORD_PERSON_NOT_FOUND      -                                        S
sag udgiv_post      w op_udgiv_post         r:private.source_record                                        BOGTEKST_PREVIEW_AENDRET         OK                                     OK                                       -
sag udgiv_post      s op_udgiv_post         r:private.source_record                                        OK                               NARRATIVE_RECORD_STATE_STALE           -                                        S
sag udgiv_fund      w op_udgiv_fund         r:private.source_record                                        BOGTEKST_PREVIEW_AENDRET         OK                                     OK                                       -
sag udgiv_fund      s op_udgiv_fund         r:private.source_record                                        OK                               NARRATIVE_RECORD_STATE_STALE           -                                        S
sag udgiv_overskrift w op_udgiv_overskrift   r:private.source_record                                        BOGTEKST_PREVIEW_AENDRET         OK                                     OK                                       -
sag udgiv_overskrift s op_udgiv_overskrift   r:private.source_record                                        OK                               NARRATIVE_RECORD_STATE_STALE           -                                        S
# 2. Vinduet. Begge vil have det lukket. Lukker W først, passer det antal importer, redaktøren har sagt ja til at lukke, ikke længere, så S skal
# have en ny forhåndsvisning og går derefter igennem. En genåbnet import, der har kørt, er åben.
sag luk             w op_luk                r:private.creation_import                                      PURGE_PREVIEW_AENDRET            OK                                     OK                                       -
sag luk             s op_luk                r:private.creation_import                                      OK                               OK                                     -                                        S
sag genaabn         w op_genaabn            r:private.creation_import                                      PURGE_PREVIEW_AENDRET            OK                                     'PURGE_BLOKERET: bogtekst_import_aaben'  -
sag genaabn         s op_genaabn            r:private.creation_import                                      OK                               OK                                     -                                        S
# 3. Importprogrammet. S først: godkendelsen er dækket med resten, så elementet er ikke længere det, der blev godkendt.
sag import          w op_import             n:daa-reimport:-990061:bt-samtidig                             BOGTEKST_PREVIEW_AENDRET         OK                                     BOGTEKST_IMPORT_AABEN                    -
sag import          s op_import             n:daa-reimport:-990061:bt-samtidig                             OK                               REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED -                                        S
sag skriver         w op_skriver            n:daa-reimport-writer:-990061:bt-samtidig                      BOGTEKST_PREVIEW_AENDRET         OK                                     BOGTEKST_IMPORT_AABEN                    -
sag skriver         s op_skriver            n:daa-reimport-writer:-990061:bt-samtidig                      OK                               REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED -                                        S
sag skjul           w op_skjul              n:daa-reimport:-990061:rygrad-relation-v1                      BOGTEKST_PREVIEW_AENDRET         OK                                     BOGTEKST_IMPORT_AABEN                    -
sag skjul           s op_skjul              n:daa-reimport:-990061:rygrad-relation-v1                      OK                               OK                                     -                                        S
sag skjul_person    w op_skjul_person       n:daa-reimport:-990061:rygrad-relation-v1                      PURGE_PREVIEW_AENDRET            OK                                     'PURGE_BLOKERET: bogtekst_import_aaben'  -
sag skjul_person    s op_skjul_person       n:daa-reimport:-990061:rygrad-relation-v1                      'PURGE_BLOKERET: aaben_batch'    OK                                     -                                        - L7
sag fund_import     w op_fund_paastand      n:daa-reimport:-990061:bt-samtidig                             BOGTEKST_PREVIEW_AENDRET         OK                                     BOGTEKST_IMPORT_AABEN                    -
sag fund_import     s op_fund_tekst         n:daa-reimport:-990061:bt-samtidig                             OK                               REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED -                                        S
sag spor            w op_spor               n:daa-reimport:-990061:bt-samtidig                             PURGE_PREVIEW_AENDRET            OK                                     OK                                       -
sag udloeb          w op_import             'n:daa-reimport:-990061:bt-samtidig'                           55P03                            OK                                     BOGTEKST_IMPORT_AABEN                    - UDLOEB
# 4. Tekstrettelse. En personsletning afvises, mens en godkendelse venter (aaben_batch); S stopper derfor ved L7 og ikke ved DAEK.
sag rettelse        w op_rettelse           n:daa-reimport:-883001:t5-source-text-revision                 BOGTEKST_PREVIEW_AENDRET         OK                                     OK                                       -
sag rettelse        s op_rettelse           n:daa-reimport:-883001:t5-source-text-revision                 OK                               REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED -                                        S
sag rettelse_person w op_rettelse_person    n:daa-reimport:-883001:t5-source-text-revision                 PURGE_PREVIEW_AENDRET            OK                                     OK                                       -
sag rettelse_person s op_rettelse_person    n:daa-reimport:-883001:t5-source-text-revision                 'PURGE_BLOKERET: aaben_batch'    OK                                     -                                        - L7
# 5. En anden sletning. person_post_s: S har også dækket det manifest, der ligger som tekst i godkendelsen, så W's plan er en anden end den, hun
# så. W afvises og kan slette posten med en ny forhåndsvisning (efter_person_post), også når A er væk.
sag to_poster       w op_to_poster          n:daa-reimport:-990061:rygrad-relation-v1                      BOGTEKST_PREVIEW_AENDRET         OK                                     OK                                       W
sag to_poster       s op_to_poster          n:daa-reimport:-990061:rygrad-relation-v1                      OK                               BOGTEKST_PREVIEW_AENDRET               -                                        S
sag person_post     w op_person_post        n:daa-reimport:-990061:rygrad-relation-v1                      PURGE_PREVIEW_AENDRET            OK                                     OK                                       W
sag person_post     s op_person_post        n:daa-reimport:-990061:rygrad-relation-v1                      OK                               BOGTEKST_PREVIEW_AENDRET               -                                        S
# 6. En ny godkendelse af listen. godkend_s viser, at S holder skriverlåsen, når den dækker, ikke hvilket trin der tog den: personsletningen
# tager den både lige efter kontraktlåsen og i L4. At importrækkerne låses tidligt, vises af luk_s.
sag godkend         w op_godkend            n:daa-reimport-writer:-883001:t5-source-text-revision          PURGE_PREVIEW_AENDRET            OK                                     'PURGE_BLOKERET: aaben_batch'            -
sag godkend         s op_godkend            n:daa-reimport-writer:-883001:t5-source-text-revision          OK                               BOGTEKST_DAEKKET                       -                                        S
# 7. Profilen. S først: kildepersonens tekst er dækket; at hun derefter bindes, er tilladt.
sag profil          w op_profil             n:daa-identity-candidates:-990061                              BOGTEKST_BUNDET                  OK                                     BOGTEKST_BUNDET                          -
sag profil          s op_profil             n:daa-identity-candidates:-990061                              OK                               OK                                     -                                        S

[ "$ANTAL" -gt 0 ] || { SAG=valg; fejl "ingen sager passer til ONLY"; }
SAG=slut
echo "BOGTEKST_SAMTIDIG_OK: $ANTAL sager"
