#!/usr/bin/env bash
# 7b L1b-rester (indeks på tre fremmednøgler; fortrydelsen fjerner børneklausulens v1; tillægsgodkendelse med K2; hurtigere importvindue). Brug fra repo-roden på en lokal, disponibel
# PostgreSQL-server:
#   bash tests/sql/test-import-l1b-rester-upgrade.sh <database-præfiks> <prod-base-commit>
# Basen er prod efter PR #837 (8da9bdbb, §106), hvis db-migrations.sql slutter med blokken person-navn-i-log. Blokken import-l1b-rester lægges oven på
# to gange (idempotens), kataloget sammenlignes med en frisk schema.sql+db-rls.sql, og verify-enheden skal være grøn. Det forrige DDL-fortrydscript
# (docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql) afprøves også: det bringer kataloget tilbage til basens.
# De to nyoprettede databaser bevares til inspektion.
set -euo pipefail

name=${1:?database-praefiks}
base=${2:?base-commit}
fail() { echo "IMPORT_L1B_RESTER_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,58}$ ]] || fail "ugyldigt databasepræfiks: $name"
[[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || fail "base-commit skal være en git-hash"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbp="${name}_p"; dbb="${name}_b"
enhed=import-l1b-rester
for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$base:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $base"
done
[ "$(tail -1 "$tmp/base-db-migrations.sql")" = '-- END person-navn-i-log' ] ||
  fail "basens db-migrations.sql slutter ikke med person-navn-i-log (prods SQL efter PR #837)"

udsnit() {
  awk -v fra="$2" -v til="$3" '
    $0==fra { n++; if (n==1) p=1 }
    p { print }
    $0==til && p { p=0; m++ }
    END { if (n!=1 || m!=1) exit 1 }' "$1"
}
udsnit db-migrations.sql "-- BEGIN $enhed" "-- END $enhed" > "$tmp/deploy.sql" ||
  fail "migrationsblokken mangler eller er dubleret"
udsnit db-verify.sql "-- BEGIN-VERIFY $enhed" "-- END-VERIFY $enhed" > "$tmp/unit.sql" ||
  fail "verify-enheden mangler eller er dubleret"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
groen() {
  local out
  out=$(q "$1" -f "$tmp/unit.sql" 2>&1) || { echo "$out" >&2; fail "verify er rød på $1"; }
  grep -q "OK: $enhed — " <<<"$out" || fail "verify nåede ikke sin OK-linje på $1"
}

# Den læsende før-kontrol (docs/runbooks/2026-12-21-7b-l1b-rester-foer.sql): kører den mod en base og skriver sit resultat eller sin fejlkode.
foer=docs/runbooks/2026-12-21-7b-l1b-rester-foer.sql
foer_kode() { q "$1" -1 -c "SET TRANSACTION READ ONLY" -f "$foer" 2>&1 || true; }
foer_forvent() { # <db> <kode> <hvad>
  local out; out=$(foer_kode "$1")
  grep -q "$2" <<<"$out" || { echo "$out" >&2; fail "før-kontrollen skulle give $2 ($3)"; }
}

bootstrap "$dbf"
for fil in schema.sql db-rls.sql; do q "$dbf" -f "$fil" > /dev/null; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk"

bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbp" -f "$tmp/base-$fil" > /dev/null; done
out=$(q "$dbp" -f "$tmp/unit.sql" 2>&1) && fail "verify er grøn før blokken"
grep -qF 'VERIFY_FAILED: import-l1b-rester — indekset private.creation_import_source_id_idx på private.creation_import(source_id) mangler eller afviger' <<<"$out" ||
  { echo "$out" >&2; fail "forkert verify-fejl før blokken"; }

foer_forvent "$dbp" L1B_RESTER_FOER_OK "basen er grøn"
# Som runbooken (§8): blok og verify-enhed i én transaktion. En forkert EXECUTE (før-kontrollen ser den ikke) gør verify rød og ruller blokken tilbage.
q "$dbp" -c 'GRANT EXECUTE ON FUNCTION private.write_relation_persona(uuid,text,jsonb) TO authenticated'
foer_forvent "$dbp" L1B_RESTER_FOER_OK "før-kontrollen ser ikke rettigheder"
out=$(q "$dbp" -1 -f "$tmp/deploy.sql" -f "$tmp/unit.sql" 2>&1) && fail "blok + verify med en forkert EXECUTE skulle afvises"
grep -qF 'import-l1b-rester — private.write_relation_persona(uuid,text,jsonb) har afvigende EXECUTE' <<<"$out" || { echo "$out" >&2; fail "forkert verify-fejl ved ændret EXECUTE"; }
foer_forvent "$dbp" L1B_RESTER_FOER_OK "blokken rullede tilbage med verify"
q "$dbp" -c 'REVOKE EXECUTE ON FUNCTION private.write_relation_persona(uuid,text,jsonb) FROM authenticated'
q "$dbp" -1 -f "$tmp/deploy.sql" -f "$tmp/unit.sql"
foer_forvent "$dbp" L1B_RESTER_FOER_FINDES "efter blokken findes dens objekter"
groen "$dbp"
katalog "$dbp" "$tmp/foerste"
q "$dbp" -1 -f "$tmp/deploy.sql"
groen "$dbp"
katalog "$dbp" "$tmp/anden"
cmp -s "$tmp/foerste" "$tmp/anden" || fail "anden kørsel ændrede kataloget"
bash tests/sql/check-catalog-parity.sh "$tmp/frisk" "$tmp/anden"

# Kun de fortryd-grupper, blokken rører: børneklausulens v1 (import_fortryd_saet), tillægget, personsletningens forhåndsvisning (gældende kørsel) og vinduet
# (import_vindue_vurder). De øvrige ca. 70 grupper kører i test-import-fortryd-upgrade.sh på basen med blokken lagt på.
for db in "$dbf" "$dbp"; do
  for gruppe in skelet_boerneklausul_slettet tillaeg_fortryd purge_efter_fortryd_importperson \
      fremmed_change_set_lukker aendring_og_tilbagefoering_lukker vindue_foer_foerste_egne_change_set egne_change_sets_lukker_ikke \
      fjorten_dage_lukker frist_efter_skjul_lukker frist_afgraenser_opslaget kortred_praedikat_foelger_kolonnen kortred_aaben_lukker_efter_14_dage genaabn_kun_fra_fortrudt \
      ny_koersel_afspiller_ikke_gammel_batch purge_change_set_lukker_vindue narrativ_fortryd_lukker_vindue \
      s8_genkoersel_efter_genaabn fjernet_koepost_og_genaabn; do
    q "$db" -v gruppe="$gruppe" -f tests/sql/test-import-fortryd.sql
  done
done
# Fællesreglen for ægtefællens vielser prøves også i grupperne aegtefaelle og familie (CI-jobbets øvrige trin). Tillægsgodkendelsen (d), K2 og dødsgrundlaget (identity_rule/check_import_regel), relationspersonaens egen hovedpersona (gruppen tillaeg) samt det hurtige vindue (b): på både frisk og opgraderet base.
for db in "$dbf" "$dbp"; do
  q "$db" -v gruppe=tillaeg -f tests/sql/test-import-rygrad.sql
  q "$db" -v gruppe=identitet -f tests/sql/test-import-rygrad.sql
  q "$db" -f tests/sql/test-import-vindue-hurtig.sql
done
# (e) Gatekørsler (import-gate-*) er aldrig kildens gældende kandidatkørsel: hjælperen og de serverstier, der kan prøves uden de særlige bootstraps (kø/detalje,
# kontrolkørsel og stikprøvevagt, arkets projektion), på frisk og opgraderet base. De øvrige stier (afgørelse, publikationsidentitet, personsletning) har egne CI-trin.
for db in "$dbf" "$dbp"; do
  for t in test-gaeldende-kandidatkoersel test-identity-detail test-identity-control-run test-spouse-exception-projection; do
    q "$db" -f "tests/sql/$t.sql" > /dev/null
  done
done
for gruppe in register acl; do q "$dbp" -v gruppe="$gruppe" -f tests/sql/test-import-evidens.sql; done
if ! q "$dbp" -f tests/sql/run-db-verify-disposable.sql > "$tmp/verify.log" 2>&1; then
  tail -35 "$tmp/verify.log" >&2
  fail "fuld db-verify fejlede"
fi
grep -q 'OK: full db-verify.sql completed' "$tmp/verify.log" || fail "fuld db-verify nåede ikke sin OK-linje"

# DDL-fortryd: base + blok + fortryd = basens katalog (verify-enheden er rød igen); blokken igen = frisk.
fortryd=docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql
bootstrap "$dbb"
for fil in schema.sql db-migrations.sql db-rls.sql; do q "$dbb" -f "$tmp/base-$fil" > /dev/null; done
katalog "$dbb" "$tmp/base-katalog"
foer_forvent "$dbb" L1B_RESTER_FOER_OK "basen er grøn"
# FINDES: en af de nye funktioner ligger allerede i basen.
q "$dbb" -c "CREATE FUNCTION private.gaeldende_kandidatkoersel(bigint) RETURNS uuid LANGUAGE sql AS 'SELECT NULL::uuid'"
foer_forvent "$dbb" L1B_RESTER_FOER_FINDES "funktionen findes"
q "$dbb" -c "DROP FUNCTION private.gaeldende_kandidatkoersel(bigint)"
# KROP: en af de overskrevne funktioner har ikke basens krop.
q "$dbb" -c "CREATE TEMP TABLE krop AS SELECT pg_get_functiondef('private.control_run_status(uuid)'::regprocedure) AS d" \
  -c "DO \$k\$ BEGIN EXECUTE regexp_replace((SELECT d FROM krop),'\mBEGIN\M',E'-- aendret\nBEGIN'); END \$k\$" > /dev/null
foer_forvent "$dbb" L1B_RESTER_FOER_KROP "en krop er ændret"
q "$dbb" -c "DO \$k\$ BEGIN EXECUTE replace(pg_get_functiondef('private.control_run_status(uuid)'::regprocedure),E'-- aendret\n',''); END \$k\$"
foer_forvent "$dbb" L1B_RESTER_FOER_OK "kroppen er basens igen"
# GATE / DATA: en opdigtet gatekørsel (kilde -987655999; tabellen er append-only, så den fjernes igen med triggerne slået fra). Før-kontrollen og DDL-fortrydelsen afviser begge.
gate() { q "$dbb" -c "INSERT INTO public.source(id,titel,import_key) VALUES (-987655999,'gate A','verify:gate:a');
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,persona_count,candidate_count,created_by,created_by_name)
  VALUES (-987655999,'import-gate-2','{}',repeat('a',64),'{\"mode\":\"undecided\"}',repeat('b',64),repeat('c',64),0,0,'11000000-0000-0000-0000-000000005a09','gate')"; }
ugate() { q "$dbb" -c "SET session_replication_role=replica; DELETE FROM private.source_persona_identity_candidate_run WHERE source_id=-987655999; DELETE FROM public.source WHERE id=-987655999"; }
gate
foer_forvent "$dbb" L1B_RESTER_FOER_GATE "gatekørsel findes"
ugate
foer_forvent "$dbb" L1B_RESTER_FOER_OK "basen er grøn igen"
q "$dbb" -1 -f "$tmp/deploy.sql"
gate
out=$(q "$dbb" -1 -f "$fortryd" 2>&1) && fail "DDL-fortryd med gatekørsel skulle afvises"
grep -q 'L1B_RESTER_FORTRYD_DATA' <<<"$out" || { echo "$out" >&2; fail "forkert afvisning af fortryd med gatekørsel"; }
ugate
# Codex-fund 4: et udestående K2-tillæg (en ægtefælle med klynge, hvis oprettelsespost står som ny_person, endnu uden identitet). Den genskabte
# writer uden K2 ville afvise bindingen (IDENTITY_RULE_OPRETTELSESPOST), så DDL-fortrydelsen afviser. Opdigtede rækker (import -987655998), lagt og
# fjernet med triggerne slået fra (fremmednøglerne til godkendelsen og kilden er ikke en del af prøven).
k2() { q "$dbb" -c "SET session_replication_role=replica;
  INSERT INTO public.source(id,titel,import_key) VALUES (-987655998,'k2 A','verify:k2:a');
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
  SELECT '11000000-0000-0000-0000-00000000c2a1','verify:k2:import',-987655998,pr,private.reimport_canonical_json_sha256(pr),'delvist skrevet',
          '11000000-0000-0000-0000-000000005a09'::uuid
    FROM (SELECT jsonb_build_array(jsonb_build_object('profile_id','verify-k2','profile_sha256',repeat('f',64))) AS pr) x;
  INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af) VALUES
   ('11000000-0000-0000-0000-00000000c2a1',1,'identitet','k2-hovedpost','{\"grundlag\":\"ny_person\"}',repeat('d',64),'11000000-0000-0000-0000-000000005a09'),
   ('11000000-0000-0000-0000-00000000c2a1',1,'identitet','k2-aegtefaelle',
    jsonb_build_object('grundlag','klynge','klynge',repeat('e',64),'oprettelsespost','k2-hovedpost'),repeat('d',64),'11000000-0000-0000-0000-000000005a09')"; }
uk2() { q "$dbb" -c "SET session_replication_role=replica;
  DELETE FROM private.creation_import_disposition WHERE import_id='11000000-0000-0000-0000-00000000c2a1';
  DELETE FROM private.creation_import WHERE id='11000000-0000-0000-0000-00000000c2a1'; DELETE FROM public.source WHERE id=-987655998"; }
k2
out=$(q "$dbb" -1 -f "$fortryd" 2>&1) && fail "DDL-fortryd med et udestående K2-tillæg skulle afvises"
grep -q 'L1B_RESTER_FORTRYD_DATA' <<<"$out" || { echo "$out" >&2; fail "forkert afvisning af fortryd med et udestående K2-tillæg"; }
uk2
# Codex-fund 5: rækker fra en rigtig hovedgodkendelse i en åben kørsel, som basens writere ville behandle forkert. Hvert scenarie bygges med importfixturerne i én
# transaktion, DDL-fortrydelsen køres i samme transaktion, og alt rulles tilbage. Scenariets øvrige dispositioner tages ud, så kun den prøvede ægtefælle afgør svaret.
aaben() { # <navn> <gate/disp-json for ægtefællen> <status> <forventet fejl eller OK> [<,"status" på hovedpostens årstal>]
  local out sql="$tmp/aaben-$1.sql"
  cat > "$sql" <<SQL
BEGIN;
\\i $PWD/$D/fortryd-alt.sql
CREATE TEMP TABLE aaben_ctx AS SELECT pg_temp.pf_scenarie(88,0,true,jsonb_build_array('{"key":"dd-a","text":"Ane Alm, f. 1700. g. m. Tea Te, f. 1703.",
  "klausuler":["Ane Alm, f. 1700.","g. m. Tea Te, f. 1703."],"interps":[["person.birth","f. 1700"${5:-}]],"gate":"ny_person"}'::jsonb
  ||jsonb_build_object('aeg',jsonb_build_array('{"klausul":1,"raw":"g. m. Tea Te, f. 1703.","navn":"Tea Te","aar":"f. 1703"}'::jsonb||'$2'::jsonb)))) AS s;
SET CONSTRAINTS ALL IMMEDIATE;
SET LOCAL session_replication_role=replica;
DELETE FROM private.creation_import_disposition d USING aaben_ctx c WHERE d.import_id=(s->>'import')::uuid
   AND d.noegle NOT IN (s#>>'{records,dd-a,persona_key}',s#>>'{records,dd-a#1,persona_key}',s#>>'{records,dd-a#1,noegle}');
UPDATE private.creation_import i SET status='$3' FROM aaben_ctx c WHERE i.id=(s->>'import')::uuid;
SET LOCAL session_replication_role=origin;
\\i $fortryd
SELECT 'FORTRYD_GENNEMFOERT';
ROLLBACK;
SQL
  out=$(q "$dbb" -At -f "$sql" 2>&1) || true
  grep -qF "$4" <<<"$out" || { echo "$out" | tail -5 >&2; fail "DDL-fortryd med åben import ($1) skulle give: $4"; }
}
nej='"disp":{"valg":"disposition","grund":"ikke_oprettet"}'; ja='"disp":{"valg":"familie"}'
aaben ny-person-nej "{\"gate\":\"ny_person\",$nej}" 'delvist skrevet' 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet ægtefælle'
aaben ny-person-uden-raekke '{"gate":"ny_person"}' 'forberedt' 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet ægtefælle'
aaben kort-samme-nej "{\"gate\":\"kort_samme\",$nej}" 'delvist skrevet' 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet persona'
aaben kort-samme-ja "{\"gate\":\"kort_samme\",$ja}" 'delvist skrevet' 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet persona'
aaben ny-person-ja "{\"gate\":\"ny_person\",$ja}" 'delvist skrevet' FORTRYD_GENNEMFOERT
aaben nej-uden-identitet "{$nej}" 'delvist skrevet' FORTRYD_GENNEMFOERT
# Hovedpostens eneste årstal er uafklaret: basens regel ville regne det for dødsbevis.
aaben kun-uafklaret-aar "{$nej}" 'delvist skrevet' 'L1B_RESTER_FORTRYD_DATA: en åben import har en ubundet persona, hvis eneste årstal er uafklarede' ',"unresolved"'
aaben fortrudt-kort-samme "{\"gate\":\"kort_samme\",$nej}" fortrudt FORTRYD_GENNEMFOERT
# aegteskab-rækkerne selv (»ja« med ny_person, »nej« uden identitet) spærrer ikke for DDL-fortrydelsen: basens writere læser dem som før. Opdigtede
# rækker (import -987655997) ligger i basen under den vellykkede fortrydelse nedenfor og fjernes bagefter.
aeg() { q "$dbb" -c "SET session_replication_role=replica;
  INSERT INTO public.source(id,titel,import_key) VALUES (-987655997,'aeg A','verify:aeg:a');
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
  SELECT '11000000-0000-0000-0000-00000000ae61','verify:aeg:import',-987655997,pr,private.reimport_canonical_json_sha256(pr),'delvist skrevet',
          '11000000-0000-0000-0000-000000005a09'::uuid
    FROM (SELECT jsonb_build_array(jsonb_build_object('profile_id','verify-aeg','profile_sha256',repeat('f',64))) AS pr) x;
  INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af) VALUES
   ('11000000-0000-0000-0000-00000000ae61',1,'identitet','aeg-ja','{\"grundlag\":\"ny_person\"}',repeat('d',64),'11000000-0000-0000-0000-000000005a09'),
   ('11000000-0000-0000-0000-00000000ae61',1,'aegteskab','11000000-0000-0000-0000-00000000ae62#'||repeat('a',64),'{\"valg\":\"familie\"}',repeat('d',64),'11000000-0000-0000-0000-000000005a09'),
   ('11000000-0000-0000-0000-00000000ae61',1,'aegteskab','11000000-0000-0000-0000-00000000ae63#'||repeat('b',64),'{\"valg\":\"disposition\",\"grund\":\"ikke_oprettet\"}',repeat('d',64),
    '11000000-0000-0000-0000-000000005a09')"; }
uaeg() { q "$dbb" -c "SET session_replication_role=replica;
  DELETE FROM private.creation_import_disposition WHERE import_id='11000000-0000-0000-0000-00000000ae61';
  DELETE FROM private.creation_import WHERE id='11000000-0000-0000-0000-00000000ae61'; DELETE FROM public.source WHERE id=-987655997"; }
aeg
# Codex-fund 1: en gatekørsel, der registreres, mens DDL-fortrydelsen har bestået sit datatjek, men ikke har committet, skal blokeres (indsættelsen
# i kandidatkørslerne venter på fortrydelsens tabellås og får lock_timeout), så fortrydelsen aldrig committer med en gældende gatekørsel. To sessioner:
# fortrydelsen holdes åben med pg_sleep efter sidste sætning; registreringen prøves, mens den sover.
{ echo 'BEGIN;'; cat "$fortryd"; echo 'SELECT pg_sleep(4);'; echo 'COMMIT;'; } |
  PGAPPNAME=l1b-rester-fortryd-race psql -X -q -v ON_ERROR_STOP=1 -d "$dbb" > "$tmp/race-fortryd.log" 2>&1 &
fpid=$!
sover=0
for _ in $(seq 1 150); do
  if [ "$(q "$dbb" -At -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='l1b-rester-fortryd-race' AND state='active' AND query LIKE 'SELECT pg_sleep(4)%'")" = 1 ]; then
    sover=1; break
  fi
  sleep 0.1
done
[ "$sover" = 1 ] || { wait "$fpid" || true; cat "$tmp/race-fortryd.log" >&2; fail "DDL-fortrydelsen nåede ikke sin pause"; }
if out=$(q "$dbb" -c "SET lock_timeout='500ms'" -c "INSERT INTO public.source(id,titel,import_key) VALUES (-987655999,'gate A','verify:gate:a');
  INSERT INTO private.source_persona_identity_candidate_run(source_id,generator_version,config,config_sha256,input_spec,input_sha256,candidates_sha256,persona_count,candidate_count,created_by,created_by_name)
  VALUES (-987655999,'import-gate-2','{}',repeat('a',64),'{\"mode\":\"undecided\"}',repeat('b',64),repeat('c',64),0,0,'11000000-0000-0000-0000-000000005a09','gate')" 2>&1); then
  wait "$fpid" || true
  fail "en gatekørsel kunne registreres mellem DDL-fortrydelsens datatjek og commit"
fi
grep -q 'lock timeout' <<<"$out" || { echo "$out" >&2; wait "$fpid" || true; fail "gatekørslen blev afvist af en anden grund end fortrydelsens lås"; }
wait "$fpid" || { cat "$tmp/race-fortryd.log" >&2; fail "DDL-fortrydelsen fejlede under samtidig registrering"; }
[ "$(q "$dbb" -At -c "SELECT count(*) FROM private.source_persona_identity_candidate_run WHERE generator_version LIKE 'import-gate-%'")" = 0 ] ||
  fail "en gatekørsel står efter DDL-fortrydelsen"
uaeg
katalog "$dbb" "$tmp/efter-fortryd"
cmp -s "$tmp/base-katalog" "$tmp/efter-fortryd" || fail "DDL-fortryd bragte ikke kataloget tilbage til basens"
out=$(q "$dbb" -1 -f "$fortryd" 2>&1) && fail "DDL-fortryd uden blok skulle afvises"
grep -q 'L1B_RESTER_FORTRYD_TILSTAND' <<<"$out" || { echo "$out" >&2; fail "forkert afvisning af anden fortryd"; }
q "$dbb" -1 -f "$tmp/deploy.sql"
groen "$dbb"
katalog "$dbb" "$tmp/igen"
cmp -s "$tmp/foerste" "$tmp/igen" || fail "blokken efter fortryd afviger fra første kørsel"
echo "OK test-import-l1b-rester-upgrade ($dbf, $dbp og $dbb)"
