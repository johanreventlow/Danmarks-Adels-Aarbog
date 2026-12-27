#!/usr/bin/env bash
# Import af ældre årbøger: opgraderingen af prod med blokken klassisk-import. Brug fra repo-roden på en lokal, disponibel server:
#   bash tests/sql/test-klassisk-import-upgrade.sh <database-præfiks>
# Blokken lægges på prods SQL (PROD_SQL nedenfor); kataloget skal derefter svare til en frisk base af HEAD, hele db-verify skal være grøn, og
# importens regler skal virke på den opgraderede base. Tilbagerulningen skal give basens katalog igen og nægte, når noget har brugt blokken.
#
# Kommer en anden databaseændring i prod før denne, skal PROD_SQL skiftes, og kun her: tools/klassisk-import-ddl/synk.py læser linjen og
# skriver tilbagerulningens gamle kroppe og før-kontrollens summer om. Kør det bagefter; trin 0 stopper, hvis noget mangler.
#
# Baserne bevares til inspektion; scriptet sletter ingen baser:
#   <præfiks>_f frisk HEAD · <præfiks>_m frisk HEAD i rækkefølgen schema → migrations → rls · <præfiks>_p prods base med blokken
#   · <præfiks>_v hele db-verify oven på blokken · <præfiks>_k hele filkæden oven på blokken
#   · <præfiks>_i prods base, hvor de elleve forrige blokke er rullet tilbage
#   · <præfiks>_g_<gruppe> testgrupperne fra test-ny-udgave-klassisk.sql på den opgraderede base.
set -euo pipefail
PROD_SQL=43957adb5ee6072bd2a9f1e7717194d9e3832c63     # det commit, hvis SQL er i prod (hele id'et; efter 27/12 §127, PR #957, tillaeg-status)

name=${1:?database-praefiks}
fail() { echo "KLASSISK_UPGRADE_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,35}$ ]] || fail "ugyldigt databasepræfiks: $name"

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dbf="${name}_f"; dbm="${name}_m"; dbp="${name}_p"; dbv="${name}_v"; dbk="${name}_k"; dbi="${name}_i"
blok=klassisk-import
ddl=tools/klassisk-import-ddl
fortryd=docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql

for fil in schema.sql db-migrations.sql db-rls.sql; do
  git show "$PROD_SQL:$fil" > "$tmp/base-$fil" || fail "$fil mangler ved $PROD_SQL"
done

# 0) Blokvagt: blok, verify-enhed, før-kontrol, tilbagerulning og kørescript er ens med schema.sql byte for byte; blokken står præcis én gang og
#    sidst, uden egen transaktionsstyring og uden DROP TRIGGER (den låser for læsning, også når triggeren ikke findes); verify-enheden står sidst i
#    db-verify.sql; og HEAD har ingen anden blok, som basen mangler.
python3 -I "$ddl/synk.py" --tjek || fail "blokken er ikke ens med schema.sql"
skaer() { awk -v fra="$2" -v til="$3" '$0==fra {p=1} p {print} $0==til {p=0}' "$1"; }
[ "$(grep -cxF -- "-- BEGIN $blok" db-migrations.sql)" = 1 ] && [ "$(grep -cxF -- "-- END $blok" db-migrations.sql)" = 1 ] \
  && [ "$(tail -1 db-migrations.sql)" = "-- END $blok" ] || fail "blokken $blok skal stå præcis én gang, sidst i db-migrations.sql"
skaer db-migrations.sql "-- BEGIN $blok" "-- END $blok" > "$tmp/deploy.sql"
if grep -Eiq '^[[:space:]]*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION)[[:space:]]*;' "$tmp/deploy.sql"; then
  fail "blokken må ikke have egen BEGIN/COMMIT (den køres i én transaktion udefra)"
fi
if grep -iq 'DROP TRIGGER' "$tmp/deploy.sql"; then fail "blokken må ikke have DROP TRIGGER"; fi
blokke() { grep -E '^-- BEGIN [a-z0-9-]+$' "$1" || true; }
blokke db-migrations.sql | grep -vxF -- "-- BEGIN $blok" > "$tmp/blokke.head"
blokke "$tmp/base-db-migrations.sql" > "$tmp/blokke.base"
cmp -s "$tmp/blokke.head" "$tmp/blokke.base" || { diff "$tmp/blokke.base" "$tmp/blokke.head" >&2 || true
  fail "HEAD og PROD_SQL har ikke de samme blokke før $blok; skift PROD_SQL til prods nuværende SQL"; }
[ "$(tail -1 db-verify.sql)" = "-- END-VERIFY $blok" ] || fail "verify-enheden $blok skal stå sidst i db-verify.sql"
skaer db-verify.sql "-- BEGIN-VERIFY $blok" "-- END-VERIFY $blok" > "$tmp/enhed.sql"
echo "OK 0 blokken er ens med schema.sql, basen har alle andre blokke, og koer-blok.zsh er bundet til filerne"

lokal_server postgres
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
katalog() { q "$1" -At -f tests/sql/inspect-catalog-parity.sql > "$2"; }
bootstrap() {
  createdb "$1"
  q "$1" -f tests/sql/evidence-promotion-bootstrap.sql
  q "$1" -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'
}
laes_ind() { q "$1" -f "$2" > "$tmp/ind.log" 2>&1 || { tail -5 "$tmp/ind.log" >&2; fail "$2 kunne ikke indlæses i $1"; }; }
enhed() { q "$1" -1 -c 'SET TRANSACTION READ ONLY' -f "$tmp/enhed.sql" 2>&1; }
groen() {
  local out
  out=$(enhed "$1") || { echo "$out" >&2; fail "verify-enheden $blok er rød på $1"; }
  grep -qF "OK: $blok — " <<<"$out" || { echo "$out" >&2; fail "verify-enheden $blok nåede ikke sin OK-linje på $1"; }
}
roed() {
  local out
  if out=$(enhed "$1"); then fail "verify-enheden $blok er grøn på $1 uden blokken"; fi
  grep -qF "VERIFY_FAILED: $blok — " <<<"$out" || { echo "$out" >&2; fail "forkert fejl fra $blok på $1 uden blokken"; }
}
# Lægger blokken på og skriver de låse, der ikke er almindelig læsning og skrivning, til $tmp/laase.txt.
deploy() {
  psql -X -1 -q -At -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/deploy.sql" -c "SELECT DISTINCT 'laas ' || c.oid::regclass || ' ' || l.mode
    FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm')
     AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock') AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace)" \
    2> "$tmp/deploy.log" | LC_ALL=C sort > "$tmp/laase.txt" || { cat "$tmp/deploy.log" >&2; fail "blokken fejlede på $1"; }
}
paritet() { katalog "$2" "$tmp/nu.kat"; bash tests/sql/check-catalog-parity.sh "$1" "$tmp/nu.kat" || fail "$3"; }
# Tilbagerulningen skal nægte med en bestemt kode og ikke ændre noget.
naegter() {  # <kode> <sql før tilbagerulningen, i samme transaktion>
  local out
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$dbp" -c "$2" -f "$fortryd" 2>&1 >/dev/null); then fail "tilbagerulningen nægtede ikke ($1)"; fi
  grep -qF "$1:" <<<"$out" || { echo "$out" >&2; fail "tilbagerulningen fejlede uden $1"; }
}

# 1) Frisk base af HEAD i begge katalogrækkefølger.
bootstrap "$dbf"
for fil in schema.sql db-rls.sql db-migrations.sql db-rls.sql; do laes_ind "$dbf" "$fil"; done
groen "$dbf"
katalog "$dbf" "$tmp/frisk.kat"
bootstrap "$dbm"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbm" "$fil"; done
groen "$dbm"
paritet "$tmp/frisk.kat" "$dbm" "rækkefølgen schema → migrations → rls giver et andet katalog"
echo "OK 1 frisk base af HEAD i begge rækkefølger"

# 2) Prods base: enheden er rød, før blokken er kørt, og før-kontrollen er grøn.
bootstrap "$dbp"
for fil in schema.sql db-migrations.sql db-rls.sql; do laes_ind "$dbp" "$tmp/base-$fil"; done
roed "$dbp"
katalog "$dbp" "$tmp/base.kat"
createdb -T "$dbp" "$dbi"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn på prods base"
echo "OK 2 verify-enheden er rød og før-kontrollen grøn på prods base ($PROD_SQL)"

# 3) Blokken to gange; anden kørsel ændrer ikke kataloget og låser ingen tabel, og kataloget svarer til den friske base.
deploy "$dbp"
diff - "$tmp/laase.txt" >&2 <<'LAASE' || fail "blokken tager andre låse, end runbooken lover"
laas private.creation_import_disposition AccessExclusiveLock
laas private.reimport_event AccessExclusiveLock
laas private.relation_persona_profile AccessExclusiveLock
LAASE
groen "$dbp"
paritet "$tmp/frisk.kat" "$dbp" "kataloget afviger fra en frisk base af HEAD"
katalog "$dbp" "$tmp/blok.kat"
deploy "$dbp"
[ ! -s "$tmp/laase.txt" ] || { cat "$tmp/laase.txt" >&2; fail "anden kørsel af blokken låser tabeller"; }
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "anden kørsel af blokken ændrer kataloget"
out=$(q "$dbp" -At -f "$ddl/foer.sql" 2>&1) && fail "foer.sql er grøn med blokken"
grep -qF KI_FOER_BLOK_FINDES <<<"$out" || fail "foer.sql fejler uden KI_FOER_BLOK_FINDES"
echo "OK 3 blokken to gange, katalogparitet med frisk base, enheden grøn, kun de ventede låse"

# 4) Verify-enheden fanger en mangelfuld blok, og før-kontrollen fanger en anden base: hver fejl lægges ind i en transaktion, som afbrydes.
fanger() {  # <base> <sql-fil> <ventet tekst> <sql>
  local out
  if out=$(psql -X -1 -q -v ON_ERROR_STOP=1 -d "$1" -c "$4" -f "$2" 2>&1 >/dev/null); then fail "$2 er grøn efter: $4"; fi
  grep -qF -- "$3" <<<"$out" || { echo "$out" >&2; fail "$2 fejler ikke med »$3« efter: $4"; }
}
e() { fanger "$dbp" "$tmp/enhed.sql" "$@"; }
e 'uden_klammer(text) mangler' 'DROP FUNCTION private.uden_klammer(text)'
e 'afvigende krop' "CREATE OR REPLACE FUNCTION private.kildens_vielsesform(p_source_id bigint) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, private AS 'SELECT ''moderne''::text'"
e 'afvigende krop' 'ALTER FUNCTION private.persona_liv_v2(uuid) SECURITY INVOKER'
e 'afvigende krop' 'ALTER FUNCTION private.persona_liv_v2(uuid) SET search_path = public'
e 'afvigende EXECUTE' 'GRANT EXECUTE ON FUNCTION private.vielse_senest(uuid) TO authenticated'
e 'afvigende EXECUTE' 'GRANT EXECUTE ON FUNCTION public.red_apply_reimport_samme_som(uuid,text,jsonb) TO anon'
e 'afvigende EXECUTE' 'GRANT EXECUTE ON FUNCTION public.red_apply_reimport_samme_som(uuid,text,jsonb) TO PUBLIC'
e 'afvigende EXECUTE' 'REVOKE EXECUTE ON FUNCTION public.red_apply_reimport_samme_som(uuid,text,jsonb) FROM authenticated'
e 'mere end én form' "CREATE FUNCTION private.sikkert_aar(integer) RETURNS integer LANGUAGE sql AS 'SELECT 1'"
e 'vielsesform mangler eller afviger' "ALTER TABLE private.relation_persona_profile ALTER vielsesform SET DEFAULT 'klassisk'"
e 'relation_persona_profile_vielsesform' 'ALTER TABLE private.relation_persona_profile DROP CONSTRAINT relation_persona_profile_vielsesform'
e 'creation_import_disposition_art_check' 'ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_art_check'
e 'creation_import_disposition_check' 'ALTER TABLE private.creation_import_disposition DROP CONSTRAINT creation_import_disposition_check'
e 'reimport_event_operation_check' "SELECT private.ensure_reimport_operations(ARRAY['noget_andet'])"
e 'app.import_samme_som' "CREATE FUNCTION private.tael_op() RETURNS text LANGUAGE sql AS \$x\$SELECT set_config('app.import_samme_som','x',true)\$x\$"
f() { fanger "$dbi" "$ddl/foer.sql" "$@"; }
f KI_FOER_BLOK_FINDES "CREATE FUNCTION private.uden_klammer(integer) RETURNS integer LANGUAGE sql AS 'SELECT 1'"
f KI_FOER_BLOK_FINDES 'ALTER TABLE private.relation_persona_profile ADD COLUMN vielsesform text'
f KI_FOER_FUNKTION 'ALTER FUNCTION private.import_daekning(uuid) SECURITY INVOKER'
f KI_FOER_FUNKTION 'GRANT EXECUTE ON FUNCTION public.red_finalize_reimport(uuid) TO anon'
f KI_FOER_REGEL "SELECT private.ensure_reimport_operations(ARRAY['noget_andet'])"
uden_noegler="SET LOCAL session_replication_role = replica"
batch() { echo "$uden_noegler; INSERT INTO private.reimport_batch(authorization_id,manifest_sha256,preview_sha256,principal_id,status,expected_counts,source_id,profile_id,profile_sha256)
  VALUES (gen_random_uuid(),repeat('a',64),repeat('a',64),gen_random_uuid(),'$1','$2',1,'px',repeat('a',64))"; }
f KI_FOER_IMPORT "$(batch open '{}')"
f KI_FOER_IMPORT "$uden_noegler; INSERT INTO private.creation_import(import_key,source_id,profiles,profiles_sha256,status,principal_id)
  SELECT 'px',1,p,private.reimport_canonical_json_sha256(p),'delvist skrevet',gen_random_uuid()
    FROM (SELECT private.creation_import_profiler_norm(jsonb_build_array(jsonb_build_object('profile_id','px','profile_sha256',repeat('a',64)))) p) x"
paritet "$tmp/blok.kat" "$dbp" "prøverne ændrede kataloget"
paritet "$tmp/base.kat" "$dbi" "prøverne ændrede kataloget på prods base"
echo "OK 4 verify-enheden fanger 15 bevidste fejl, og før-kontrollen 7"

# 5) Hele db-verify er grøn på prods base med blokken alene, og importens regler virker på den.
createdb -T "$dbp" "$dbv"
out=$(psql -X -q -v ON_ERROR_STOP=1 -d "$dbv" -f tests/sql/run-db-verify-disposable.sql 2>&1) || { tail -20 <<<"$out" >&2; fail "db-verify er rød på den opgraderede base"; }
if grep -q 'VERIFY_FAILED' <<<"$out"; then grep 'VERIFY_FAILED' <<<"$out" >&2; fail "db-verify melder fejl på den opgraderede base"; fi
grep -qF "OK: $blok — " <<<"$out" && grep -qF 'OK: full db-verify.sql completed' <<<"$out" || fail "db-verify nåede ikke til enden på den opgraderede base"
grupper=$(sed -nE 's/^\\if :g_([a-z_]+)$/\1/p' tests/sql/test-ny-udgave-klassisk.sql)
antal=0
for g in $grupper; do
  createdb -T "$dbp" "${name}_g_$g"
  q "${name}_g_$g" -v gruppe="$g" -f tests/sql/test-ny-udgave-klassisk.sql > "$tmp/gruppe.log" 2>&1 || { tail -20 "$tmp/gruppe.log" >&2; fail "testgruppen $g fejlede på den opgraderede base"; }
  antal=$((antal + 1))
done
[ "$antal" -ge 15 ] || fail "test-ny-udgave-klassisk.sql har kun $antal grupper"
echo "OK 5 hele db-verify og $antal testgrupper er grønne på den opgraderede base"

# 6) Tilbagerulningen nægter, når noget har brugt blokken. Ellers giver den basens katalog, og blokken kan lægges på igen.
naegter KI_FORTRYD_IMPORT "$(batch open '{}')"
naegter KI_FORTRYD_VIELSESFORM "INSERT INTO private.relation_persona_profile VALUES ('px',1,'{\"relation.marriage\":\"v3\"}','raw','klassisk')"
disposition() { echo "$uden_noegler; INSERT INTO private.creation_import_disposition(import_id,koersel,art,noegle,vaerdi,pakke_sha256,afgjort_af)
  VALUES (gen_random_uuid(),1,'$1','px','$2',repeat('a',64),gen_random_uuid())"; }
naegter KI_FORTRYD_DISPOSITION "$(disposition vielse_konfidens '{"konfidens":"formodet"}')"
naegter KI_FORTRYD_DISPOSITION "$(disposition samme_person '{}')"
naegter KI_FORTRYD_DISPOSITION "$(disposition foraeldre_par '{"klausuler":[{"ref":{"form":"flok"}}]}')"
for valg in '"doedsgraense":1900,"uafklarede_forslag":true,"doedsregel_version":2' '"kan_leve":true' '"forslag_ophav":"menneske"' '"uafklarede_forslag":true' '"mor_af_overskrift":true'; do
  profil='{"citation_label_template":"{page_from}","extractor_version":"1","observation_extraction_method":"x","rendition_key":"x","rendition_kind":"x","rendition_metadata":{},"run_key_prefix":"x","schema_version":"1",'"$valg}"
  naegter KI_FORTRYD_SKRIVERPROFIL "$uden_noegler; INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config)
    SELECT 1,'px','1',private.reimport_canonical_json_sha256(c),c FROM (SELECT '$profil'::jsonb) x(c)"
done
naegter KI_FORTRYD_SAMME_SOM "$uden_noegler; INSERT INTO private.reimport_event(batch_id,element_id,operation,payload,after_sha256) VALUES (gen_random_uuid(),'samme-som:px','samme_som','{}',repeat('a',64))"
naegter KI_FORTRYD_SAMME_SOM "$(batch finalized '{"samme_som":1}')"
paritet "$tmp/blok.kat" "$dbp" "tilbagerulningen nægtede, men ændrede kataloget"
q "$dbp" -1 -f "$fortryd" > /dev/null
paritet "$tmp/base.kat" "$dbp" "tilbagerulningen giver ikke basens katalog"
roed "$dbp"
q "$dbp" -At -f "$ddl/foer.sql" | grep -q '^OK foer: ' || fail "foer.sql er ikke grøn efter tilbagerulningen"
deploy "$dbp"
groen "$dbp"
paritet "$tmp/blok.kat" "$dbp" "blokken efter tilbagerulningen"
echo "OK 6 tilbagerulningen nægter, når den skal; ellers giver den basens katalog, og blokken kan lægges på igen"

# 7) Hele db-migrations.sql og db-rls.sql oveni giver samme katalog: ældre blokke sætter gamle kroppe tilbage undervejs, og deres vagter kender blokken.
createdb -T "$dbp" "$dbk"
for fil in db-migrations.sql db-rls.sql; do laes_ind "$dbk" "$fil"; done
paritet "$tmp/frisk.kat" "$dbk" "hele migrationen oven på blokken afviger fra en frisk base"
groen "$dbk"
echo "OK 7 hele filkæden kan køres oven på blokken og giver samme katalog"

# 8) Tidligere blokke, hvis egne upgrade-tests er pensioneret (tests/ikke-i-ci.txt), kan stadig rulles tilbage på prods base, nyeste først.
rul() {  # <navn> <tilbagerulning> <før-kontrol> <dens OK-linje>
  out=$(psql -X -q -At -1 -v ON_ERROR_STOP=1 -d "$dbi" -f "$2" -f "$3" 2>&1) || { tail -5 <<<"$out" >&2; fail "tilbagerulningen af $1 fejlede på prods base"; }
  grep -q "$4" <<<"$out" || fail "før-kontrollen af $1 er ikke grøn efter tilbagerulningen"
}
rul tillaeg-status docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql tools/tillaeg-kerne-ddl/foer.sql '^OK foer: '
rul vielse-tekst docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql tools/vielse-tekst-ddl/foer.sql '^OK foer: '
rul slaegtsmedlem-uden-linje tools/slaegtsmedlem-uden-linje-ddl/fortryd.sql tools/slaegtsmedlem-uden-linje-ddl/foer.sql '^OK foer: '
rul bogtekst-sletning docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql tools/bogtekst-sletning-ddl/foer.sql '^OK foer: '
rul ugift-union docs/runbooks/2026-12-26-ugift-union-ddl-fortryd.sql docs/runbooks/2026-12-26-ugift-union-foer.sql '^OK foer: '
rul slet-spaerring docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql docs/runbooks/2026-12-26-slet-spaerring-foer.sql '^OK foer: '
rul vielse-synlighed docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql tools/vielse-synlighed-ddl/foer.sql '^OK foer: '
rul import-dato-omkring docs/runbooks/2026-12-25-import-dato-omkring-ddl-fortryd.sql docs/runbooks/2026-12-25-import-dato-omkring-foer.sql IMPORT_DATO_FOER_OK
rul redaktion-etape3 docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql tools/redaktion-etape3-ddl/foer.sql '^OK foer: '
rul fakta-laeseregel docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql tools/fakta-laeseregel-ddl/foer.sql '^OK foer: '
rul import-maaling docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql docs/runbooks/2026-12-23-7b-maaling-foer.sql '^IMPORT_MAALING_FOER_OK$'
echo "OK 8 tilbagerulningerne af de elleve forrige blokke virker på prods base"

echo "Baserne bevares: $dbf, $dbm, $dbp, $dbv, $dbk, $dbi og ${name}_g_*"
echo "OK test-klassisk-import-upgrade"
