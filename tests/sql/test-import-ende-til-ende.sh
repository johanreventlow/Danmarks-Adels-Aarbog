#!/usr/bin/env bash
# 7b L0 Task 12: ende-til-ende-beviset for L0. Hele kæden med de rigtige værktøjer og writere:
#   afgørelsespakke (e2e_pakke.py, opdigtet) → manifest (build_import_manifest.py) → skrivning (apply_reimport.R --apply,
#   importstien: red_begin_import_batch / set_element / red_finalize_import_batch) → før/efter-sammenligning grøn
#   (snapshot.sql + sammenlign.sql) → samme id-fri TOTAL på to friske baser (indholdshash.sql) → replay giver
#   already_applied. Kun lokalt/CI; ALDRIG mod prod.
# Brug (fra repo-roden):
#   bash tests/sql/test-import-ende-til-ende.sh <db-præfiks>                       (fx e2e; to friske baser)
#   E2E_KOPI_BASE=<base> [E2E_ANTAL=n] [E2E_AKTOER=<uuid>] bash tests/sql/test-import-ende-til-ende.sh <præfiks>
#                                                                                  (en eksisterende lokal base, fx en
#                                                                                  restoret prod-kopi; se README.md)
# Forbindelse: PG*-miljøet, men kun til en LOKAL server (fælles vagt tests/sql/import-kontrol/lokal-forbindelse.sh, før
# første psql/createdb/dropdb/Rscript). PGSERVICE, PGSERVICEFILE og PGHOSTADDR afvises (IMPORT_MILJOE_IKKE_LOKAL);
# PGHOST skal være tom, en socket-mappe (absolut sti) eller localhost/127.0.0.1 (CI). Over en socket-mappe kontrolleres
# også serveren: inet_server_addr() skal være NULL (unix-socket). Med E2E_KOPI_BASE kræves unix-socket (PGHOST tom eller
# en sti, inet_server_addr() NULL). Scriptet sætter PGHOST/PGPORT/PGUSER eksplicit og fjerner PGOPTIONS, PGDATABASE og
# DAA_REIMPORT_ACTOR_ID, og R startes med --no-environ, så ~/.Renviron (som kan pege på prod) aldrig læses. Rollen skal
# være superbruger (snapshot.sql kræver det). dropdb --if-exists: en eksisterende base med et af scriptets egne navne
# (<præfiks>_a/_b/_k) droppes uden at spørge; vælg et præfiks, ingen anden base bruger.
# Databaser: uden E2E_KOPI_BASE opretter og dropper scriptet KUN <præfiks>_a og <præfiks>_b (friske, schema.sql +
# db-rls.sql + e2e-bootstrap.sql + e2e-fixture.sql) og <præfiks>_k (selvtesten af kopi-tilstanden). Ved succes droppes
# de; ved fejl står de tilbage til fejlfinding. Med E2E_KOPI_BASE oprettes og droppes INTET; basen bevares.
# Trin (hver skriver én linje »OK <navn>«; tider som »TID …«):
#   1. pakke_uafhaengig_af_basen   e2e_pakke.py bygger pakken af hver bases profil: bytes ens for A og B.
#   2. manifest_pr_base            build_import_manifest.py pr. base (placeringens uuid og import.id fra basen):
#                                  manifest_content_sha256 er forskellig for A og B (Ruling 28 er reelt prøvet).
#      dry_run_ruller_tilbage      (kun A) apply_reimport.R --dry-run: status finalized, intet tilbage i basen.
#   3-5. skrivning_groen_A/B       snapshot før → autorisation (e2e_autoriser.R, runnerens gateway) → --apply
#                                  (status finalized, committed) → snapshot efter → sammenlign.sql exit 0 og (PR 1's
#                                  fix-bølge, C4) uberoert.sql exit 0 med UBEROERT_OK 0 som sidste linje: importen har
#                                  ikke ændret eller rørt nogen eksisterende række (designvalg 13).
#   7. samme_total_to_baser        indholdshash.sql: TOTAL A = TOTAL B, linjer > 0; B's sekvenser er rykket 1000 frem.
#   8. replay_already_applied      tredje kørsel mod A med ny autorisation: status already_applied; præcis én ny
#                                  listerække (audit, element_id 'replay', autorisationen) og ingen forretningsrækker;
#                                  sammenligningen før/efter replay er grøn og ser kun autorisationen; før første →
#                                  efter replay er også grøn.
#      faerdig_trin_uden_gyldig_autorisation (7b L1a Task 11, rettelsesrunde 1, fund 2) på den færdige batch i A:
#                                  den forbrugte autorisation fra første kørsel og en ny, men udløbet autorisation
#                                  afvises begge af --apply med REIMPORT_WRITER_AUTHORIZATION_INVALID; --dry-run uden
#                                  autorisation (kædedriverens prøve) giver already_applied, committed false; intet
#                                  af det ændrer listen, batcherne eller autorisationerne (ud over den udstedte).
#      element_id_uden_navne       (M4) de opdigtede navne findes i basen (narrativerne), men ingen element_id på
#                                  listen indeholder dem; element_id'erne er præcis manifestets element_key'er (+ replay).
#      navn_valideres              (Ruling 29) præfiks/E2E_KOPI_BASE med »host=x« afvises med *_NAVN_UGYLDIG før
#                                  enhver forbindelse (her og i test-import-sammenligning.sh).
#      miljoe_valideres            (Codex HØJ4 = Fable I1) PGHOST=fjern.example, PGHOST med to værter, PGHOSTADDR,
#                                  PGSERVICE og PGSERVICEFILE afvises med IMPORT_MILJOE_IKKE_LOKAL uden forbindelses-
#                                  forsøg i begge scripts (PGCONNECT_TIMEOUT=1; koden skal stå der, ingen libpq-fejl);
#                                  her også E2E_KOPI_BASE over localhost.
#      kopi_tilstand               (kun ved unix-socket) scriptet køres med E2E_KOPI_BASE mod <præfiks>_k: exit 0, basen
#                                  bevaret; anden kørsel mod samme base afvises (E2E_FIXTURE_FINDES), basen bevaret.
set -euo pipefail
p=${1:?database-praefiks}
D=tests/sql/import-kontrol
S=.claude/skills/daa-extract/scripts
PY=${PYTHON:-python3}
ANTAL=${E2E_ANTAL:-2}
KOPI=${E2E_KOPI_BASE:-}
fail() { echo "IMPORT_E2E_TEST_FEJL: $1" >&2; exit 1; }
# Ruling 29: præfikset og E2E_KOPI_BASE skal være rene basenavne. En værdi med »=« eller mellemrum læses ellers af
# psql/createdb/R som en forbindelsesstreng (fx »e2e host=x«) og går uden om PGHOST-vagten nedenfor.
basenavn() { [[ "$1" =~ ^[a-z][a-z0-9_]*$ ]] || { echo "IMPORT_E2E_NAVN_UGYLDIG: $2='$1' er ikke et rent basenavn (^[a-z][a-z0-9_]*\$)" >&2; exit 1; }; }
basenavn "$p" præfiks
[ -z "$KOPI" ] || basenavn "$KOPI" E2E_KOPI_BASE
for f in "$D/snapshot.sql" "$D/sammenlign.sql" "$D/uberoert.sql" "$D/indholdshash.sql" "$D/hjaelpere.sql" "$D/e2e-fixture.sql" "$D/e2e-bootstrap.sql" \
         "$D/e2e_pakke.py" "$D/e2e_autoriser.R" "$D/lokal-forbindelse.sh" "$S/apply_reimport.R" "$S/build_import_manifest.py"; do
  [ -f "$f" ] || fail "$f mangler (kør fra repo-roden)"
done
case "$ANTAL" in ''|*[!0-9]*) fail "E2E_ANTAL=$ANTAL er ikke et positivt heltal";; esac
[ "$ANTAL" -ge 1 ] || fail "E2E_ANTAL skal være mindst 1"

# ---------- miljøet: kun en lokal server (fælles fail-closed vagt, lokal-forbindelse.sh) ----------
# Før enhver forbindelse: PGSERVICE/PGSERVICEFILE/PGHOSTADDR afvises, PGOPTIONS/PGDATABASE fjernes, og PGHOST skal være
# tom, en socket-mappe eller localhost/127.0.0.1; kopi-tilstanden kræver unix-socket (IMPORT_MILJOE_IKKE_LOKAL).
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe "${KOPI:+socket}"
unset DAA_REIMPORT_ACTOR_ID
start_db=${KOPI:-postgres}
a0() { psql -X -At -v ON_ERROR_STOP=1 -d "$start_db" -c "$1"; }
if [ -z "${PGHOST:-}" ]; then PGHOST=$(a0 "SHOW unix_socket_directories" | cut -d, -f1 | tr -d ' '); fi
[ -n "${PGPORT:-}" ] || PGPORT=$(a0 "SHOW port")
[ -n "${PGUSER:-}" ] || PGUSER=$(a0 "SELECT current_user")
export PGHOST PGPORT PGUSER
case "$PGHOST" in /*) unset PGPASSWORD ;; esac
# Serverens side (lokal_server): over en socket-mappe skal forbindelsen være unix-socket (inet_server_addr() NULL). Over
# localhost/127.0.0.1 (kun friske baser, CI) er adressen serverens egen (i CI en docker-adresse bag localhost:5432); en
# loopback-tunnel til en fjern server kan dér ikke skelnes (kendt rest, se lokal-forbindelse.sh og README.md).
lokal_miljoe "${KOPI:+socket}"
lokal_server "$start_db"
server=$LOKAL_SERVER
case "$PGHOST" in
  /*) ;;
  *) [ -z "$KOPI" ] && [ -n "$server" ] || fail "uventet forbindelse: PGHOST=$PGHOST server=${server:-unix-socket}" ;;
esac
[ "$(a0 "SELECT rolsuper FROM pg_roles WHERE rolname=current_user")" = t ] || fail "rollen $PGUSER er ikke superbruger"
echo "E2E_MILJOE: PGHOST=$PGHOST PGPORT=$PGPORT server=${server:-unix-socket} tilstand=${KOPI:+kopi($KOPI)}${KOPI:-friske baser} antal=$ANTAL"

logmappe=${2:-}
tmp=$(mktemp -d); trap '[ -n "$logmappe" ] && mkdir -p "$logmappe" && cp "$tmp"/*.log "$logmappe"/ 2>/dev/null; rm -rf "$tmp"' EXIT

q() { local out; out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" 2>&1) \
  || { echo "$out" | tail -20 >&2; fail "psql ${*:2} fejlede på $1"; }; }
a() { psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
koer() { local db=$1 fil=$2 out; shift 2
  out=$(psql -X -v ON_ERROR_STOP=1 -d "$db" "$@" -f "$fil" 2>&1) || { echo "$out" | tail -20 >&2; fail "$fil fejlede på $db"; }; }
nu() { "$PY" -c 'import time; print("%.3f" % time.time())'; }
dt() { "$PY" -c 'import sys; print("%.2f" % (float(sys.argv[2]) - float(sys.argv[1])))' "$1" "$2"; }
sha() { "$PY" "$D/e2e_pakke.py" sha "$1"; }
# jfelt <json-fil> <nøgle>…: værdien under nøglestien (true/false med små bogstaver).
jfelt() { "$PY" -c 'import functools,json,sys; v=functools.reduce(lambda d,k: d[k], sys.argv[2:], json.load(open(sys.argv[1], encoding="utf-8"))); print(str(v).lower() if isinstance(v, bool) else v)' "$@"; }
imp() { a "$1" "SELECT id FROM private.creation_import WHERE import_key='testslaegt-e2e-import'"; }
snap() { local out t0 t1; t0=$(nu)
  out=$(psql -X -v ON_ERROR_STOP=1 -v navn="$2" -d "$1" -f "$D/snapshot.sql" 2>&1) \
    || { echo "$out" >&2; fail "snapshot $2 på $1 fejlede"; }
  grep -q "^IMPORT_SNAPSHOT_OK: navn=$2 " <<<"$out" || { echo "$out" >&2; fail "snapshot $2 på $1: OK-linjen mangler"; }
  t1=$(nu); echo "TID $1 snapshot $2: $(dt "$t0" "$t1") s"; }
# groen <db> <foer> <efter> <logfil>: sammenlign.sql exit 0 og OK-linjen.
groen() { local rc=0 t0 t1; t0=$(nu)
  psql -X -v ON_ERROR_STOP=1 -v foer="$2" -v efter="$3" -v import_id="$(imp "$1")" -d "$1" \
    -f "$D/sammenlign.sql" > "$4" 2>&1 || rc=$?
  t1=$(nu); echo "TID $1 sammenlign $2 → $3: $(dt "$t0" "$t1") s"
  [ "$rc" = 0 ] && grep -q '^IMPORT_SAMMENLIGNING_OK: ' "$4" \
    || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 var ikke grøn (exit $rc)"; }; }
felt() { sed -n "s/^IMPORT_SAMMENLIGNING: .*[ (]$2=\([0-9]*\).*/\1/p" "$1"; }
# uberoert0 <db> <foer> <efter> <logfil> (fix-bølgen C4): uberoert.sql exit 0 og »UBEROERT_OK 0« som sidste linje.
uberoert0() { local rc=0 t0 t1; t0=$(nu)
  psql -X -v ON_ERROR_STOP=1 -v foer="$2" -v efter="$3" -v import_id="$(imp "$1")" -d "$1" \
    -f "$D/uberoert.sql" > "$4" 2>&1 || rc=$?
  t1=$(nu); echo "TID $1 uberoert $2 → $3: $(dt "$t0" "$t1") s"
  [ "$rc" = 0 ] && [ "$(tail -n 1 "$4")" = "UBEROERT_OK 0" ] \
    || { cat "$4" >&2; fail "uberoert $2 → $3 på $1: forventede exit 0 og UBEROERT_OK 0 som sidste linje (exit $rc)"; }; }
# idhash <db> <logfil>: indholdshash.sql grøn og TOTAL som sidste linje; skriver TOTAL-værdien.
idhash() { local rc=0 t0 t1; t0=$(nu)
  psql -X -v ON_ERROR_STOP=1 -v import_id="$(imp "$1")" -d "$1" -f "$D/indholdshash.sql" > "$2" 2>&1 || rc=$?
  t1=$(nu); echo "TID $1 indholdshash: $(dt "$t0" "$t1") s" >&2
  [ "$rc" = 0 ] && grep -q '^INDHOLDSHASH_OK: ' "$2" && grep -q '^INDHOLDSHASH: .* mangler=0 tabel_ukendt=0 .* fund=0$' "$2" \
    && [ "$(grep -c '^TOTAL|' "$2")" = 1 ] && tail -n 1 "$2" | grep -q '^TOTAL|[0-9a-f]\{64\}$' \
    || { cat "$2" >&2; fail "indholdshash på $1 fejlede eller sluttede ikke med TOTAL (exit $rc)"; }
  tail -n 1 "$2" | sed -n 's/^TOTAL|\([0-9a-f]\{64\}\)$/\1/p'; }
idlinjer() { grep -E '^[a-z_.]+\|[a-z]+\|(NY|ÆNDRET|SLETTET)\|[0-9a-f]{64}$' "$1" | LC_ALL=C sort; }
# R: altid --no-environ (ingen ~/.Renviron) og basen som PGDATABASE. Aktøren: i kopi-tilstanden E2E_AKTOER/den ene
# redaktør eksplicit; ellers ingen DAA_REIMPORT_ACTOR_ID, så runnerens resolve_import_actor prøves.
r() { local db=$1; shift
  if [ -n "$KOPI" ]; then env DAA_REIMPORT_ACTOR_ID="$AKTOER" PGDATABASE="$db" Rscript --no-environ "$@"
  else env PGDATABASE="$db" Rscript --no-environ "$@"; fi; }
redaktoer() { local n; n=$(a "$1" "SELECT count(*) FROM public.profiles WHERE rolle='redaktion'")
  [ "$n" = 1 ] || fail "$1 har $n redaktører; sæt E2E_AKTOER=<uuid> (kun kopi-tilstanden)"
  a "$1" "SELECT id FROM public.profiles WHERE rolle='redaktion'"; }

# forbered <db> <tag>: fixture, pakke, profil, preview og manifest for basen. Sætter intet i basen ud over fixturen.
forbered() { local db=$1 tag=$2 psha t0 t1
  koer "$db" "$D/e2e-fixture.sql" -v aktoer="$AKTOER" -v antal="$ANTAL"
  psha=$(a "$db" "SELECT profile_sha256 FROM private.reimport_writer_profile WHERE source_id=990041 AND profile_id='l0e2e-profil'")
  [ -n "$psha" ] || fail "$db: skriverprofilen mangler efter fixturen"
  "$PY" "$D/e2e_pakke.py" pakke --antal "$ANTAL" --profil-sha "$psha" --ud "$tmp/pakke_$tag.json"
  "$PY" "$D/e2e_pakke.py" profil --profil-sha "$psha" --ud "$tmp/profil_$tag.json"
  a "$db" "SELECT r.record_key||'|'||c.id FROM private.source_record_placement_current c
    JOIN private.source_record r ON r.id=c.source_record_id
    WHERE r.source_id=990041 AND c.decision_status='accepted' ORDER BY 1" > "$tmp/placeringer_$tag.txt"
  [ "$(wc -l < "$tmp/placeringer_$tag.txt" | tr -d ' ')" = "$ANTAL" ] || fail "$db: forventede $ANTAL accepterede placeringer"
  "$PY" "$D/e2e_pakke.py" preview --antal "$ANTAL" --placeringer "$tmp/placeringer_$tag.txt" --ud "$tmp/preview_$tag.json"
  t0=$(nu)
  "$PY" "$S/build_import_manifest.py" --pakke "$tmp/pakke_$tag.json" --profil "$tmp/profil_$tag.json" \
    --database-preview "$tmp/preview_$tag.json" --import-id "$(imp "$db")" --ud "$tmp/manifest_$tag.json" \
    > "$tmp/manifest_$tag.log" 2>&1 || { cat "$tmp/manifest_$tag.log" >&2; fail "build_import_manifest.py fejlede for $db"; }
  t1=$(nu); echo "TID $db build_import_manifest: $(dt "$t0" "$t1") s"
  [ "$(jfelt "$tmp/manifest_$tag.json" expected_counts person_creates)" = "$ANTAL" ] \
    && [ "$(jfelt "$tmp/manifest_$tag.json" expected_counts source_evidence)" = "$ANTAL" ] \
    && [ "$(jfelt "$tmp/manifest_$tag.json" provenance afgoerelser sprunget_over)" = 1 ] \
    || fail "$db: manifestets tællinger er ikke $ANTAL/$ANTAL med ét element sprunget over"; }

# apply <db> <tag> <kørsel>: autorisation (runnerens gateway) + apply_reimport.R --apply; stdout i <kørsel>.json.
apply() { local db=$1 tag=$2 k=$3 t0 t1 man="$tmp/manifest_$2.json"
  r "$db" "$D/e2e_autoriser.R" --manifest "$man" --preview-sha256 "$(sha "$tmp/preview_$tag.json")" \
    --ud "$tmp/auth_$k.json" > "$tmp/auth_$k.log" 2>&1 || { cat "$tmp/auth_$k.log" >&2; fail "autorisationen ($k) på $db fejlede"; }
  t0=$(nu)
  r "$db" "$S/apply_reimport.R" --manifest "$man" --manifest-sha256 "$(sha "$man")" \
    --preview-sha256 "$(sha "$tmp/preview_$tag.json")" --apply --authorization "$tmp/auth_$k.json" \
    > "$tmp/$k.json" 2> "$tmp/$k.log" || { cat "$tmp/$k.log" >&2; fail "apply_reimport.R --apply ($k) på $db fejlede"; }
  t1=$(nu); echo "TID $db apply $k (Rscript, hele kørslen): $(dt "$t0" "$t1") s"; }

# batchtid <db> <batch>: »writere|finalize-hale|i alt« i sekunder, målt i basen med clock_timestamp():
#   writere      første til sidste listerække i batchen (red_begin_import_batch's audit → finalize's logning af batchen,
#                trin 4);
#   finalize-hale sidste listerække → creation_import.updated_at (finalize trin 5-6: after_sha256 pr. listerække og
#                importens status; sættes kun ved forberedt → delvist skrevet, altså importens første batch);
#   i alt        begin → slutningen af red_finalize_import_batch. COMMIT (den udskudte vagt) er ikke med; Rscript-vægurets
#                tid er den øvre grænse.
batchtid() { a "$1" "SELECT round(extract(epoch FROM max(w.created_at)-min(w.created_at))::numeric,2)||'|'||
    round(extract(epoch FROM i.updated_at-max(w.created_at))::numeric,2)||'|'||
    round(extract(epoch FROM i.updated_at-min(w.created_at))::numeric,2)
  FROM private.creation_import_write w JOIN private.creation_import i ON i.id=w.import_id
  WHERE w.batch_id='$2' GROUP BY i.updated_at"; }

# skriv <db> <tag> <kørsel>: trin 3-5 (snapshot før → apply → snapshot efter → sammenlign grøn).
skriv() { local db=$1 tag=$2 k=$3 batch span
  snap "$db" foer
  apply "$db" "$tag" "$k"
  [ "$(jfelt "$tmp/$k.json" status)" = finalized ] && [ "$(jfelt "$tmp/$k.json" committed)" = true ] \
    || { cat "$tmp/$k.json" >&2; fail "$k på $db: forventede status finalized og committed"; }
  batch=$(jfelt "$tmp/$k.json" batch_id)
  span=$(batchtid "$db" "$batch")
  [ -n "$span" ] && [ "${span%%|*}" != "$span" ] || fail "$k på $db: batchtiden kunne ikke måles"
  echo "TID $db batchtransaktion $k ($ANTAL person_create + $ANTAL source_evidence; i basen): writere=$(echo "$span" | cut -d'|' -f1) s, finalize-hale=$(echo "$span" | cut -d'|' -f2) s, i alt begin → finalize=$(echo "$span" | cut -d'|' -f3) s (uden COMMIT; øvre grænse er Rscript-tiden ovenfor)"
  "$PY" -c 'import sys; sys.exit(0 if 0 <= float(sys.argv[1]) < 120 else 1)' "$(echo "$span" | cut -d'|' -f3)" \
    || fail "batchtransaktionen tog $(echo "$span" | cut -d'|' -f3) s (≥ prods statement_timeout på 120 s eller negativ)"
  [ "$(a "$db" "SELECT count(DISTINCT element_id) FROM private.creation_import_write WHERE batch_id='$batch' AND element_id IS NOT NULL")" = $((2*ANTAL)) ] \
    || fail "$k på $db: forventede $((2*ANTAL)) elementmærker på listen"
  [ "$(a "$db" "SELECT status FROM private.creation_import WHERE import_key='testslaegt-e2e-import'")" = 'delvist skrevet' ] \
    || fail "$k på $db: importens status er ikke »delvist skrevet«"
  snap "$db" efter
  groen "$db" foer efter "$tmp/skriv_$tag.log"
  uberoert0 "$db" foer efter "$tmp/uberoert_$tag.log"
  echo "OK skrivning_groen_$tag ($(felt "$tmp/skriv_$tag.log" diffnoegler) diffnøgler, batch $batch; UBEROERT_OK 0, $(sed -n 's/^IMPORT_UBEROERT: .* eksisterende=\([0-9]*\) .*/\1/p' "$tmp/uberoert_$tag.log") eksisterende rækker prøvet)"; }

# replay <db> <tag>: trin 8.
replay() { local db=$1 tag=$2 maks auth
  maks=$(a "$db" "SELECT coalesce(max(id),0) FROM private.creation_import_write")
  snap "$db" foer_replay
  apply "$db" "$tag" replay
  [ "$(jfelt "$tmp/replay.json" status)" = already_applied ] \
    || { cat "$tmp/replay.json" >&2; fail "replay på $db: forventede status already_applied"; }
  [ "$(a "$db" "SELECT count(*)||'|'||count(*) FILTER (WHERE element_id='replay' AND klasse='audit'
      AND tabel='private.reimport_authorization' AND after_sha256 IS NOT NULL)
      FROM private.creation_import_write WHERE id>$maks")" = '1|1' ] \
    || fail "replay på $db: forventede præcis én ny listerække (audit, replay, autorisationen)"
  snap "$db" efter_replay
  groen "$db" foer_replay efter_replay "$tmp/replay_$tag.log"
  auth=$(a "$db" "SELECT pk::text FROM private.creation_import_write WHERE id>$maks")
  [ "$(felt "$tmp/replay_$tag.log" diffnoegler)" = 1 ] && [ "$(felt "$tmp/replay_$tag.log" listeraekker)" = 1 ] \
    && grep -qxF "NY private.reimport_authorization $auth" "$tmp/replay_$tag.log" \
    && [ "$auth" = "$(jfelt "$tmp/auth_replay.json" id | sed 's/.*/{"id": "&"}/')" ] \
    || { cat "$tmp/replay_$tag.log" >&2; fail "replay på $db: vinduet skulle kun se autorisationen $auth"; }
  groen "$db" foer efter_replay "$tmp/kumulativ_$tag.log"
  echo "OK replay_already_applied (én audit-række $auth; før/efter replay og før første → efter replay grønne)"; }

# m4 <db> <tag>: element_id_uden_navne.
m4() { local db=$1 tag=$2 n_navn n_fund
  n_navn=$(a "$db" "SELECT count(*) FROM public.narrative WHERE tekst LIKE '%Testine Opdigtsen%'")
  [ "$n_navn" -ge "$ANTAL" ] || fail "element_id_uden_navne: de opdigtede navne findes ikke i $db's narrativer ($n_navn)"
  "$PY" "$D/e2e_pakke.py" navne --antal "$ANTAL" > "$tmp/navne.txt"
  n_fund=0
  while IFS= read -r navn; do
    n=$(a "$db" "SELECT count(*) FROM private.creation_import_write WHERE strpos(element_id,'$navn')>0
      OR strpos(element_id,'Opdigtsen')>0 OR strpos(element_id,'Testine')>0")
    n_fund=$((n_fund + n))
  done < "$tmp/navne.txt"
  [ "$n_fund" = 0 ] || fail "element_id_uden_navne: $n_fund listerækker har et navn i element_id"
  "$PY" -c 'import json,sys; [print(o["element_key"]) for o in json.load(open(sys.argv[1], encoding="utf-8"))["operations"]]' \
    "$tmp/manifest_$tag.json" | LC_ALL=C sort > "$tmp/noegler_ventet.txt"
  a "$db" "SELECT DISTINCT element_id FROM private.creation_import_write WHERE import_id='$(imp "$db")'
    AND element_id IS NOT NULL AND element_id<>'replay'" | LC_ALL=C sort > "$tmp/noegler_liste.txt"
  cmp -s "$tmp/noegler_ventet.txt" "$tmp/noegler_liste.txt" \
    || { diff "$tmp/noegler_ventet.txt" "$tmp/noegler_liste.txt" >&2 || true; fail "element_id_uden_navne: listens element_id'er ≠ manifestets element_key'er"; }
  echo "OK element_id_uden_navne ($n_navn narrativer med de opdigtede navne; $(wc -l < "$tmp/noegler_liste.txt" | tr -d ' ') element_id'er = manifestets pakkenøgler, ingen navne)"; }

# faerdig <db> <tag>: et færdigt trin og autorisationen (run_import_chain.py's prøve). Databasen afgør: en forbrugt eller
# udløbet autorisation går ikke igennem (red_preflight_reimport_authorization kræver status issued og expires_at i
# fremtiden), men en tør kørsel uden autorisation svarer already_applied og efterlader intet.
faerdig() { local db=$1 tag=$2 man="$tmp/manifest_$2.json" foer rc id
  taelling() { a "$db" "SELECT (SELECT count(*) FROM private.creation_import_write)||'|'||(SELECT count(*) FROM private.reimport_batch)||'|'||(SELECT count(*) FROM private.reimport_authorization)||'|'||(SELECT count(*) FROM private.reimport_authorization WHERE status='issued')"; }
  foer=$(taelling)
  rc=0; r "$db" "$S/apply_reimport.R" --manifest "$man" --manifest-sha256 "$(sha "$man")" \
    --preview-sha256 "$(sha "$tmp/preview_$tag.json")" --apply --authorization "$tmp/auth_forste_$tag.json" \
    > "$tmp/forbrugt.json" 2> "$tmp/forbrugt.log" || rc=$?
  [ "$rc" != 0 ] && grep -q 'REIMPORT_WRITER_AUTHORIZATION_INVALID' "$tmp/forbrugt.log" && [ "$(taelling)" = "$foer" ] \
    || { cat "$tmp/forbrugt.log" >&2; fail "faerdig_trin_uden_gyldig_autorisation: den forbrugte autorisation blev ikke afvist (exit $rc)"; }
  r "$db" "$D/e2e_autoriser.R" --manifest "$man" --preview-sha256 "$(sha "$tmp/preview_$tag.json")" \
    --ud "$tmp/auth_udloebet.json" > "$tmp/auth_udloebet.log" 2>&1 \
    || { cat "$tmp/auth_udloebet.log" >&2; fail "faerdig_trin_uden_gyldig_autorisation: autorisationen kunne ikke udstedes"; }
  id=$(jfelt "$tmp/auth_udloebet.json" id)
  q "$db" -c "UPDATE private.reimport_authorization SET expires_at=clock_timestamp()-interval '1 second' WHERE id='$id' AND status='issued'"
  [ "$(a "$db" "SELECT count(*) FROM private.reimport_authorization WHERE id='$id' AND status='issued' AND expires_at<clock_timestamp()")" = 1 ] \
    || fail "faerdig_trin_uden_gyldig_autorisation: autorisationen $id blev ikke udløbet"
  foer=$(taelling)
  rc=0; r "$db" "$S/apply_reimport.R" --manifest "$man" --manifest-sha256 "$(sha "$man")" \
    --preview-sha256 "$(sha "$tmp/preview_$tag.json")" --apply --authorization "$tmp/auth_udloebet.json" \
    > "$tmp/udloebet.json" 2> "$tmp/udloebet.log" || rc=$?
  [ "$rc" != 0 ] && grep -q 'REIMPORT_WRITER_AUTHORIZATION_INVALID' "$tmp/udloebet.log" && [ "$(taelling)" = "$foer" ] \
    || { cat "$tmp/udloebet.log" >&2; fail "faerdig_trin_uden_gyldig_autorisation: den udløbne autorisation blev ikke afvist (exit $rc)"; }
  r "$db" "$S/apply_reimport.R" --manifest "$man" --manifest-sha256 "$(sha "$man")" \
    --preview-sha256 "$(sha "$tmp/preview_$tag.json")" --dry-run > "$tmp/proeve.json" 2> "$tmp/proeve.log" \
    || { cat "$tmp/proeve.log" >&2; fail "faerdig_trin_uden_gyldig_autorisation: prøven (--dry-run) fejlede"; }
  [ "$(jfelt "$tmp/proeve.json" status)" = already_applied ] && [ "$(jfelt "$tmp/proeve.json" committed)" = false ] \
    && [ "$(taelling)" = "$foer" ] \
    || { cat "$tmp/proeve.json" >&2; fail "faerdig_trin_uden_gyldig_autorisation: prøven gav ikke already_applied uden spor"; }
  echo "OK faerdig_trin_uden_gyldig_autorisation (forbrugt og udløbet afvist; prøven uden autorisation already_applied, intet efterladt)"; }

# ---------- kopi-tilstanden: en eksisterende lokal base; intet oprettes eller droppes ----------
if [ -n "$KOPI" ]; then
  [ "$(a "$KOPI" "SELECT 1")" = 1 ] || fail "basen $KOPI findes ikke"
  AKTOER=${E2E_AKTOER:-$(redaktoer "$KOPI")}
  case "$AKTOER" in ????????-????-????-????-????????????) ;; *) fail "aktøren '$AKTOER' er ikke en uuid";; esac
  forbered "$KOPI" k
  skriv "$KOPI" k kopi
  tot=$(idhash "$KOPI" "$tmp/kopi_hash.log")
  echo "TOTAL $KOPI $tot ($(idlinjer "$tmp/kopi_hash.log" | wc -l | tr -d ' ') linjer)"
  replay "$KOPI" k
  m4 "$KOPI" k
  echo "IMPORT_E2E_KOPI_OK: $KOPI bevaret"
  exit 0
fi

# ---------- friske baser ----------
# Ruling 29: et præfiks/E2E_KOPI_BASE med en forbindelsesstreng afvises, før der forbindes. PGHOST peger på en mappe, der
# ikke findes, så enhver forbindelse ville give en anden fejl end navnekoden. Det samme for test-import-sammenligning.sh.
navn_afvist() { local rc=0 out; out=$(env "$@" 2>&1) || rc=$?
  [ "$rc" != 0 ] && grep -q '_NAVN_UGYLDIG: ' <<<"$out" && ! grep -qi 'connection\|forbind\|psql:' <<<"$out" \
    || { echo "$out" >&2; fail "navn_valideres: $* blev ikke afvist med _NAVN_UGYLDIG før forbindelse (exit $rc)"; }; }
navn_afvist PGHOST=/findes-ikke bash "$0" 'e2e host=x'
navn_afvist PGHOST=/findes-ikke E2E_KOPI_BASE='kopi host=x' bash "$0" e2e
navn_afvist PGHOST=/findes-ikke bash tests/sql/test-import-sammenligning.sh 'importcmp host=x'
echo "OK navn_valideres (præfiks og E2E_KOPI_BASE med »host=x« afvist før forbindelse, også i test-import-sammenligning.sh)"

# Codex HØJ4 = Fable I1: et miljø, der kan føre libpq til en anden server, afvises af den fælles vagt, før der forbindes.
# PGCONNECT_TIMEOUT=1 begrænser et eventuelt forsøg; testen kræver koden og ingen psql/createdb/dropdb/libpq-udskrift
# (og ikke scriptets E2E_MILJOE-linje, som først skrives efter forbindelsen). Præfikset er et engangsnavn.
miljoe_afvist() { local rc=0 out; out=$(env PGCONNECT_TIMEOUT=1 "$@" 2>&1) || rc=$?
  [ "$rc" != 0 ] && grep -q '^IMPORT_MILJOE_IKKE_LOKAL: ' <<<"$out" \
    && ! grep -qi 'psql:\|createdb:\|dropdb:\|could not\|kunne ikke\|E2E_MILJOE:\|IMPORT_SAMMENLIGNING_MILJOE:\|NOTICE' <<<"$out" \
    || { echo "$out" >&2; fail "miljoe_valideres: $* blev ikke afvist med IMPORT_MILJOE_IKKE_LOKAL før forbindelse (exit $rc)"; }; }
for script in "$0" tests/sql/test-import-sammenligning.sh; do
  miljoe_afvist PGHOST=fjern.example bash "$script" "${p}_mv"
  miljoe_afvist PGHOST=/tmp,fjern.example bash "$script" "${p}_mv"
  miljoe_afvist PGHOSTADDR=10.0.0.1 bash "$script" "${p}_mv"
  miljoe_afvist PGSERVICE=x bash "$script" "${p}_mv"
  miljoe_afvist PGSERVICEFILE=/findes-ikke/pg_service.conf bash "$script" "${p}_mv"
done
miljoe_afvist PGHOST=localhost E2E_KOPI_BASE="${p}_mvk" bash "$0" "${p}_mv"
echo "OK miljoe_valideres (fjern PGHOST, to værter, PGHOSTADDR, PGSERVICE, PGSERVICEFILE og kopi over localhost afvist før forbindelse i begge scripts)"

A="${p}_a"; B="${p}_b"; K="${p}_k"
for d in "$A" "$B" "$K"; do dropdb --if-exists "$d"; done
frisk() { createdb "$1"; for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$1" -f "$f"; done
  koer "$1" "$D/e2e-bootstrap.sql"; }
frisk "$A"; frisk "$B"
AKTOER=$(redaktoer "$A")
[ "$AKTOER" = "$(redaktoer "$B")" ] || fail "A og B har forskellig redaktør"
forbered "$A" a
forbered "$B" b
# B's sekvenser (også identity) rykkes 1000 frem efter fixturen og før importen: importens bigint-id'er bliver andre.
n_seq=$(a "$B" "SELECT count(setval(format('%I.%I',schemaname,sequencename)::regclass,coalesce(last_value,start_value)+1000,true))
  FROM pg_sequences WHERE schemaname IN ('public','private')")
[ "$n_seq" -gt 0 ] || fail "ingen sekvenser rykket i $B"

# 1. Pakken afhænger ikke af basen.
cmp -s "$tmp/pakke_a.json" "$tmp/pakke_b.json" || fail "pakke_uafhaengig_af_basen: pakken for A og B er forskellig"
echo "OK pakke_uafhaengig_af_basen (sha $(sha "$tmp/pakke_a.json"))"
# 2. Manifestet bærer basens placeringer og import.id: dets sha er forskellig mellem A og B.
msha_a=$(jfelt "$tmp/manifest_a.json" manifest_content_sha256); msha_b=$(jfelt "$tmp/manifest_b.json" manifest_content_sha256)
[ "$msha_a" != "$msha_b" ] || fail "manifest_pr_base: manifestet for A og B er ens ($msha_a); Ruling 28 prøves ikke"
echo "OK manifest_pr_base (A $msha_a ≠ B $msha_b)"

# Dry-run mod A: runneren autoriserer selv i transaktionen og ruller alt tilbage.
foer_dry=$(a "$A" "SELECT (SELECT count(*) FROM private.creation_import_write)||'|'||(SELECT count(*) FROM private.reimport_batch)||'|'||(SELECT count(*) FROM private.reimport_authorization)")
r "$A" "$S/apply_reimport.R" --manifest "$tmp/manifest_a.json" --manifest-sha256 "$(sha "$tmp/manifest_a.json")" \
  --preview-sha256 "$(sha "$tmp/preview_a.json")" --dry-run > "$tmp/dry.json" 2> "$tmp/dry.log" \
  || { cat "$tmp/dry.log" >&2; fail "apply_reimport.R --dry-run på $A fejlede"; }
[ "$(jfelt "$tmp/dry.json" status)" = finalized ] && [ "$(jfelt "$tmp/dry.json" committed)" = false ] \
  && [ "$(a "$A" "SELECT (SELECT count(*) FROM private.creation_import_write)||'|'||(SELECT count(*) FROM private.reimport_batch)||'|'||(SELECT count(*) FROM private.reimport_authorization)")" = "$foer_dry" ] \
  || { cat "$tmp/dry.json" >&2; fail "dry_run_ruller_tilbage: dry-run efterlod noget i $A"; }
echo "OK dry_run_ruller_tilbage"

# 3-6. Skrivningen mod A og B.
skriv "$A" a forste_a
skriv "$B" b forste_b

# 7. Samme id-fri TOTAL på to baser.
tot_a=$(idhash "$A" "$tmp/ha.log"); tot_b=$(idhash "$B" "$tmp/hb.log")
idlinjer "$tmp/ha.log" > "$tmp/ha.linjer"; idlinjer "$tmp/hb.log" > "$tmp/hb.linjer"
n_lin=$(wc -l < "$tmp/ha.linjer" | tr -d ' ')
[ "$n_lin" -gt 0 ] || fail "samme_total_to_baser: ingen linjer"
[ "$tot_a" = "$tot_b" ] \
  || { diff "$tmp/ha.linjer" "$tmp/hb.linjer" >&2 || true; fail "samme_total_to_baser: TOTAL $tot_a ($A) ≠ $tot_b ($B)"; }
echo "OK samme_total_to_baser (TOTAL $tot_a; $n_lin linjer; $n_seq sekvenser rykket i $B)"

# 8. Replay mod A og M4.
replay "$A" a
m4 "$A" a
faerdig "$A" a

# Kopi-tilstanden prøvet mod en base, scriptet selv har bygget (kun ved unix-socket; CI forbinder over TCP).
if [ -z "$server" ]; then
  frisk "$K"
  rc=0; E2E_KOPI_BASE="$K" E2E_ANTAL=1 bash "$0" "${p}_kopi" > "$tmp/kopi.log" 2>&1 || rc=$?
  [ "$rc" = 0 ] && grep -q "^IMPORT_E2E_KOPI_OK: $K bevaret$" "$tmp/kopi.log" && [ "$(a "$K" "SELECT 1")" = 1 ] \
    || { cat "$tmp/kopi.log" >&2; fail "kopi_tilstand: kørslen mod $K fejlede (exit $rc) eller basen er væk"; }
  grep '^TID ' "$tmp/kopi.log" | sed 's/^/  (kopi) /'
  rc=0; E2E_KOPI_BASE="$K" E2E_ANTAL=1 bash "$0" "${p}_kopi" > "$tmp/kopi2.log" 2>&1 || rc=$?
  [ "$rc" != 0 ] && grep -q 'E2E_FIXTURE_FINDES' "$tmp/kopi2.log" && [ "$(a "$K" "SELECT 1")" = 1 ] \
    || { cat "$tmp/kopi2.log" >&2; fail "kopi_tilstand: anden kørsel mod $K blev ikke afvist med E2E_FIXTURE_FINDES"; }
  echo "OK kopi_tilstand ($K bevaret efter begge kørsler; anden kørsel afvist)"
else
  echo "KOPI_TILSTAND_IKKE_PROEVET: forbindelsen går over TCP ($server); kopi-tilstanden kræver unix-socket"
fi

for d in "$A" "$B" "$K"; do dropdb --if-exists "$d"; done
echo IMPORT_E2E_TEST_OK
