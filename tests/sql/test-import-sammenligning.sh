#!/usr/bin/env bash
# 7b L0 Task 8: den tabeldækkende før/efter-sammenligning af en import (tests/sql/import-kontrol/snapshot.sql og
# sammenlign.sql) mod en COMMITTET syntetisk import med de rigtige writere (samme import som test-creation-import.sql's
# gruppe syntetisk, men committet; tests/sql/import-kontrol/test-*.sql). Kun lokalt/CI; aldrig mod prod.
# Brug (fra repo-roden): bash tests/sql/test-import-sammenligning.sh <db-præfiks>     (fx importcmp)
# Forbindelsen tages fra PG*-miljøet (lokalt: unix-socket; CI: PGHOST/PGUSER/PGPASSWORD). Rollen skal være superbruger
# (snapshot.sql kræver det, og uden_om_opdages bruger session_replication_role).
# Databaser: scriptet opretter, genopretter og dropper KUN <præfiks>_t (skabelon: frisk schema.sql + committet fixture)
# og klonerne <præfiks>_a, _u, _c, _m, _r og _f. Ved succes droppes de alle; ved fejl står de tilbage til fejlfinding.
# Tilfældene (hver skriver én linje »OK <navn>«):
#   alt_fundet                       før → import → efter: exit 0, og antallet af diffnøgler = antallet af distinkte
#                                    (tabel, pk) på listen med anden nettoeffekt end »ingen«.
#   uden_om_opdages                  en person skrevet i importens transaktion med session_replication_role=replica →
#                                    IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN for den person.
#   fremmed_session_opdages          en anden forbindelse indsætter en note mellem de to snapshots → IKKE_PAA_LISTEN.
#   fremmed_update_af_logget_noegle  efter importens COMMIT ændrer en anden forbindelse koen på en importperson (og, på en
#                                    anden klon, efter på en change_event fra importen) → INDHOLD_AFVIGER.
#   midlertidig_kun_paa_listen       kvitteringerne (INSERT+DELETE) giver ingen fejl; en opdigtet listerække med klassen
#                                    slettes uden diff giver præcis ét fund, IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN.
#   vindue_kun_egne_raekker          efter alt_fundet: snapshot → ægte replay → snapshot; vinduet ser kun autorisationens
#                                    nøgle (indholdet stemmer med replay-logningens after_sha256); før→sidste er også
#                                    grøn; et snapshot, mens en efterladt koblet batch står open, afvises.
# En negativ sammenligning tæller kun, hvis exit ≠ 0 kommer fra værktøjets egen fejl (linjen IMPORT_SAMMENLIGNING_FEJL
# og »division by zero« fra SELECT 1/0) og den forventede kode med den forventede nøgle står i udskriften.
set -euo pipefail
p=${1:?database-praefiks}
D=tests/sql/import-kontrol
[ -f "$D/snapshot.sql" ] && [ -f "$D/sammenlign.sql" ] || { echo "IMPORT_SAMMENLIGNING_TEST_FEJL: snapshot.sql/sammenlign.sql mangler i $D (kør fra repo-roden)" >&2; exit 1; }
T="${p}_t"; A="${p}_a"; U="${p}_u"; C="${p}_c"; M="${p}_m"; R="${p}_r"; F="${p}_f"
# Valgfrit 2. argument: en mappe, hvor sammenligningernes udskrifter (*.log) gemmes til eftersyn.
logmappe=${2:-}
tmp=$(mktemp -d); trap '[ -n "$logmappe" ] && mkdir -p "$logmappe" && cp "$tmp"/*.log "$logmappe"/ 2>/dev/null; rm -rf "$tmp"' EXIT

fail() { echo "IMPORT_SAMMENLIGNING_TEST_FEJL: $1" >&2; exit 1; }
q() { local out; out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" 2>&1) \
  || { echo "$out" | tail -20 >&2; fail "psql ${*:2} fejlede på $1"; }; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
koer() { local db=$1 fil=$2 out; shift 2
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" "$@" -f "$fil" 2>&1) || { echo "$out" | tail -20 >&2; fail "$fil fejlede på $db"; }; }
snap() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v navn="$2" -d "$1" -f "$D/snapshot.sql" 2>&1) \
    || { echo "$out" >&2; fail "snapshot $2 på $1 fejlede"; }
  grep -q "^IMPORT_SNAPSHOT_OK: navn=$2 " <<<"$out" || { echo "$out" >&2; fail "snapshot $2 på $1: OK-linjen mangler"; }; }
# sammenlign <db> <foer> <efter> <logfil>: kør værktøjet, gem udskrift og exit-kode.
sammenlign() { local rc=0
  env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v foer="$2" -v efter="$3" -v import_id="$(imp "$1")" -d "$1" \
    -f "$D/sammenlign.sql" > "$4" 2>&1 || rc=$?
  echo "$rc"; }
groen() { local rc; rc=$(sammenlign "$@")
  [ "$rc" = 0 ] && grep -q '^IMPORT_SAMMENLIGNING_OK: ' "$4" || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 var ikke grøn (exit $rc)"; }; }
# roed <db> <foer> <efter> <logfil> <kode> <nøgle>: exit ≠ 0 fra værktøjets egen fejl, og »<kode>: <nøgle> « står der.
roed() { local rc; rc=$(sammenlign "$1" "$2" "$3" "$4")
  [ "$rc" != 0 ] || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 var grøn, forventede $5"; }
  grep -q '^IMPORT_SAMMENLIGNING_FEJL: ' "$4" && grep -q 'division by zero' "$4" \
    || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 fejlede uden værktøjets egen fejl (exit $rc)"; }
  grep -qF "$5: $6 (" "$4" || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1: forventede »$5: $6«"; }; }
imp() { a "$1" "SELECT id FROM private.creation_import WHERE import_key='testslaegt-s-import'"; }
indst() { a "$1" "SELECT vaerdi FROM import_kontrol_test.indstilling WHERE navn='$2'"; }
felt() { sed -n "s/^IMPORT_SAMMENLIGNING: .*[ (]$2=\([0-9]*\).*/\1/p" "$1"; }

# Kun scriptets egne baser (præfikset) genoprettes.
for d in "$T" "$A" "$U" "$C" "$M" "$R" "$F"; do dropdb --if-exists "$d"; done

# Skabelonen: frisk schema.sql + db-rls.sql og den committede fixture (ingen import endnu).
createdb "$T"
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$T" -f "$f"; done
koer "$T" "$D/test-fixture.sql"
[ "$(a "$T" "SELECT count(*) FROM private.creation_import_write")" = 0 ] || fail "skabelonen har allerede listerækker"

# ---------- alt_fundet ----------
createdb -T "$T" "$A"
snap "$A" foer
koer "$A" "$D/test-import.sql"
snap "$A" efter
groen "$A" foer efter "$tmp/alt.log"
IMP=$(imp "$A")
# Uafhængig optælling (SQL her, ikke værktøjets egen): diffnøgler uden kontroltabellerne og listens nøgler i vinduet
# med anden nettoeffekt end »ingen«.
n_diff=$(a "$A" "SELECT count(*) FROM (SELECT tabel,pk,sha FROM import_kontrol.snapshot WHERE navn='foer') f
  FULL JOIN (SELECT tabel,pk,sha FROM import_kontrol.snapshot WHERE navn='efter') e ON e.tabel=f.tabel AND e.pk=f.pk
  WHERE (f.tabel IS NULL OR e.tabel IS NULL OR f.sha<>e.sha)
    AND coalesce(e.tabel,f.tabel) NOT IN ('private.creation_import','private.creation_import_batch','private.creation_import_write')")
n_liste=$(a "$A" "SELECT count(*) FROM (SELECT (array_agg(op ORDER BY id))[1] AS foerste, (array_agg(op ORDER BY id DESC))[1] AS sidste
  FROM private.creation_import_write
  WHERE import_id='$IMP' AND id>(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='foer')
    AND id<=(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='efter')
  GROUP BY tabel,pk) x WHERE NOT (foerste='INSERT' AND sidste='DELETE')")
[ "$n_diff" -gt 0 ] && [ "$n_diff" = "$n_liste" ] || { cat "$tmp/alt.log" >&2; fail "alt_fundet: $n_diff diffnøgler ≠ $n_liste listenøgler med nettoeffekt"; }
[ "$(felt "$tmp/alt.log" diffnoegler)" = "$n_diff" ] || fail "alt_fundet: værktøjets diffnoegler ≠ $n_diff"
[ "$(grep -cE '^(NY|ÆNDRET|SLETTET) ' "$tmp/alt.log")" = "$n_diff" ] || fail "alt_fundet: ikke én udskrevet linje pr. diffrække"
echo "OK alt_fundet ($n_diff diffnøgler = $n_liste listenøgler)"

# ---------- midlertidig_kun_paa_listen, del 1: kvitteringerne ----------
# Vinduet rummer kvitteringernes INSERT+DELETE (klasse midlertidig, nettoeffekt ingen), og alt_fundet var grøn.
[ "$(a "$A" "SELECT count(*) FROM private.creation_import_write WHERE import_id='$IMP' AND klasse='midlertidig'")" = 4 ] \
  || fail "midlertidig_kun_paa_listen: forventede 4 kvitteringsrækker på listen"
[ "$(felt "$tmp/alt.log" ingen)" = 2 ] || { cat "$tmp/alt.log" >&2; fail "midlertidig_kun_paa_listen: forventede 2 nøgler med nettoeffekt ingen"; }

# ---------- vindue_kun_egne_raekker ----------
snap "$A" foer_replay
koer "$A" "$D/test-replay.sql"
snap "$A" efter_replay
groen "$A" foer_replay efter_replay "$tmp/replay.log"
auth=$(a "$A" "SELECT pk::text FROM private.creation_import_write WHERE element_id='replay' AND after_sha256 IS NOT NULL
  AND id>(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='foer_replay')")
[ -n "$auth" ] || fail "vindue_kun_egne_raekker: replay-logningen mangler"
[ "$(felt "$tmp/replay.log" diffnoegler)" = 1 ] && [ "$(felt "$tmp/replay.log" listeraekker)" = 1 ] \
  && grep -qxF "NY private.reimport_authorization $auth" "$tmp/replay.log" \
  || { cat "$tmp/replay.log" >&2; fail "vindue_kun_egne_raekker: vinduet skulle kun se autorisationen $auth"; }
groen "$A" foer efter_replay "$tmp/hele.log"

# Klonerne til de negative tilfælde tages nu, før den efterladte batch.
createdb -T "$A" "$U"; createdb -T "$A" "$C"; createdb -T "$A" "$M"

koer "$A" "$D/test-efterladt-batch.sql"
rc=0; env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v navn=efterladt -d "$A" -f "$D/snapshot.sql" > "$tmp/efterladt.log" 2>&1 || rc=$?
batch=$(indst "$A" efterladt_batch)
[ "$rc" != 0 ] && grep -q "^IMPORT_SNAPSHOT_AABEN_BATCH: .*$batch" "$tmp/efterladt.log" && grep -q 'division by zero' "$tmp/efterladt.log" \
  || { cat "$tmp/efterladt.log" >&2; fail "vindue_kun_egne_raekker: snapshot med efterladt open batch blev ikke afvist (exit $rc)"; }
[ "$(a "$A" "SELECT (SELECT count(*) FROM import_kontrol.snapshot WHERE navn='efterladt')+(SELECT count(*) FROM import_kontrol.snapshot_graense WHERE navn='efterladt')")" = 0 ] \
  || fail "vindue_kun_egne_raekker: den afviste snapshot efterlod rækker"
echo "OK vindue_kun_egne_raekker"

# ---------- fremmed_update_af_logget_noegle ----------
person=$(a "$U" "SELECT pk::text FROM private.creation_import_write WHERE import_id='$(imp "$U")' AND tabel='person' AND op='INSERT' ORDER BY id LIMIT 1")
a "$U" "UPDATE public.person SET koen='ukendt' WHERE id=('$person'::jsonb->>'id')::bigint" >/dev/null
# Uden nyt snapshot: indholdskontrollen læser den aktuelle række, så værktøjet melder ændringen efter snapshottet.
roed "$U" foer efter_replay "$tmp/u-gammel.log" IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT "person $person"
snap "$U" efter_fremmed
roed "$U" foer efter_fremmed "$tmp/u.log" IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER "person $person"
event=$(a "$C" "SELECT pk::text FROM private.creation_import_write WHERE import_id='$(imp "$C")' AND tabel='change_event' AND op='INSERT' ORDER BY id LIMIT 1")
a "$C" "UPDATE public.change_event SET efter=coalesce(efter,'{}'::jsonb)||'{\"testslaegt\":\"fremmed\"}'::jsonb WHERE id=('$event'::jsonb->>'id')::bigint" >/dev/null
snap "$C" efter_fremmed
roed "$C" foer efter_fremmed "$tmp/c.log" IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER "change_event $event"
echo "OK fremmed_update_af_logget_noegle"

# ---------- midlertidig_kun_paa_listen, del 2: en opdigtet slettes-række uden diff ----------
a "$M" "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT w.import_id,w.batch_id,'opdigtet',max(w.seq)+1,'person','{\"id\":-990099}'::jsonb,'INSERT','slettes',true
    FROM private.creation_import_write w WHERE w.import_id='$(imp "$M")'
   GROUP BY w.import_id,w.batch_id ORDER BY max(w.id) DESC LIMIT 1" >/dev/null
snap "$M" efter_opdigtet
roed "$M" foer efter_opdigtet "$tmp/m.log" IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN 'person {"id": -990099}'
[ "$(felt "$tmp/m.log" fund)" = 1 ] || { cat "$tmp/m.log" >&2; fail "midlertidig_kun_paa_listen: forventede præcis ét fund (kvitteringerne må ikke give fejl)"; }
echo "OK midlertidig_kun_paa_listen"

# ---------- uden_om_opdages ----------
createdb -T "$T" "$R"
snap "$R" foer
koer "$R" "$D/test-import.sql" -v uden_om=1
snap "$R" efter
roed "$R" foer efter "$tmp/r.log" IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN "person {\"id\": $(indst "$R" uden_om_person)}"
echo "OK uden_om_opdages"

# ---------- fremmed_session_opdages ----------
createdb -T "$T" "$F"
snap "$F" foer
note=$(a "$F" "INSERT INTO public.note(target_type,target_id,indhold) SELECT 'person',vaerdi::bigint,'testslaegt-s fremmed note'
  FROM import_kontrol_test.indstilling WHERE navn='l0s.link' RETURNING id" | head -1)
koer "$F" "$D/test-import.sql"
snap "$F" efter
roed "$F" foer efter "$tmp/f.log" IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN "note {\"id\": $note}"
echo "OK fremmed_session_opdages"

for d in "$T" "$A" "$U" "$C" "$M" "$R" "$F"; do dropdb "$d"; done
echo IMPORT_SAMMENLIGNING_TEST_OK
