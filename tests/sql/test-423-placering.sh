#!/usr/bin/env bash
# #423 punkt 13: tillægget til 5c-1 (tools/placering-423) ende-til-ende på 5c-1's syntetiske mini-kilde. Først køres
# 150-ceremonien med I-3 publiceret og uafklaret (som prods V-82..V-92), derefter placeres I-3 af tillægget.
# Brug: bash tests/sql/test-423-placering.sh <basenavn> [med-script]
# med-script prøver også prod-scriptet koer.zsh; det kræver zsh og en lokal socket (tools/placering-423/proev-lokalt.sh).
set -euo pipefail
db=${1:?database}
MED_SCRIPT=${2:-}
S=.claude/skills/daa-extract/scripts
T=tools/placering-423
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 "$@"; }
v() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
fail() { echo "PLACERING423_TEST_FAILED: $*" >&2; exit 1; }
sha() { shasum -a 256 "$1" | cut -c1-64; }

createdb "$db"
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql tests/sql/1939-v50-writer-bootstrap.sql; do
  q -d "$db" -f "$f" >/dev/null; done
q -d "$db" -c 'BEGIN' -f tests/sql/reimport-writer-v2-bootstrap.sql -c 'COMMIT' >/dev/null
q -d "$db" -f db-rls.sql >/dev/null
(cd tests/sql/fixtures && q -d "$db" -c "SET c150.publicer_i3='1'" -f ceremoni-150.sql >/dev/null)

M=tests/sql/fixtures/manifest-150.json
echo '{"manifest_sha256":"'"$(sha $M)"'","sheet_sha256":"'"$(printf x | shasum -a 256 | cut -c1-64)"'","record_keys":[]}' > "$tmp/ingen.json"
q -At -d "$db" -v actor=a1500000-0000-0000-0000-000000000150 -v src=-1550 -v manifest_path=$M -v approvals_path="$tmp/ingen.json" \
  -v manifest_sha="$(sha $M)" -v approvals_sha="$(sha "$tmp/ingen.json")" -v go=deadbeef -v rendition_sha="$(printf '2%.0s' {1..64})" \
  -v expect_headers=3 -v expect_placements=3 -v expect_published=3 -v expect_bindings=3 -v expect_ledger=5 -v expect_revalidated=2 \
  -v expect_memberships=2 -f $S/fix_150_placement.sql > "$tmp/150.out" 2>&1 || fail "150-ceremonien: $(grep -o 'FIX150_[A-Z_]*' "$tmp/150.out" | head -1)"

# En anden slægt i samme kilde med de samme linjekoder og en placeret post, som trin 7b's import gav i prod. Den må hverken
# forveksles med filens slægt, tælles med eller ændres.
q -d "$db" >/dev/null <<'SQL'
BEGIN;
WITH s AS (INSERT INTO public.slaegt(navn,sorteringsnavn,slug,status) VALUES ('423 fremmed','423 fremmed','f423-fremmed','historical') RETURNING id),
l AS (INSERT INTO public.lineage(slaegt_id,canonical_label,navn) SELECT id,k||'. linje','423 fremmed '||k FROM s,unnest(ARRAY['I','II']) k RETURNING id,slaegt_id,canonical_label),
sc AS (INSERT INTO public.lineage_scheme(slaegt_id,source_id,kind,label) SELECT id,-1550,'stamtavle','423 fremmed' FROM s RETURNING id,slaegt_id),
e AS (INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order)
        SELECT id,slaegt_id,k,k||'. linje',n FROM sc,unnest(ARRAY['I','II']) WITH ORDINALITY u(k,n) RETURNING id,slaegt_id,label)
INSERT INTO public.lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind)
SELECT e.id,l.id,e.slaegt_id,'canonical' FROM e JOIN l ON l.canonical_label=e.label;
DO $f$
DECLARE o record; v_rec uuid; v_occ uuid; v_h uuid; v_t text:='Opdigtet fremmed post.';
BEGIN
  SELECT c.rendition_id,c.extraction_run_id,a.decided_by INTO o FROM private.source_record_occurrence c
    JOIN private.source_record_anchor_event a ON a.occurrence_id=c.id JOIN private.source_record r ON r.id=a.source_record_id
   WHERE r.source_id=-1550 AND r.record_key='I-1';
  INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id) VALUES (-1550,'F-1','person_post',o.extraction_run_id) RETURNING id INTO v_rec;
  INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,
    physical_fingerprint,structural_fingerprint,extraction_run_id)
    VALUES (o.rendition_id,'occ-F-1',10,10,5000,5000+char_length(v_t),v_t,repeat('3',64),repeat('4',64),o.extraction_run_id) RETURNING id INTO v_occ;
  INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name)
    VALUES (v_occ,v_rec,'accepted','{"fixture":"423"}',1,o.decided_by,'fixture');
  INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,
    extraction_method,extraction_run_id) VALUES (v_occ,'header',10,10,5000,5004,substr(v_t,1,4),'clear','fixture',o.extraction_run_id) RETURNING id INTO v_h;
  INSERT INTO private.source_record_placement(id,source_record_id,scheme_entry_id,header_observation_id,initial_status)
    SELECT v_rec,v_rec,e.id,v_h,'accepted' FROM public.lineage_scheme_entry e JOIN public.slaegt s ON s.id=e.slaegt_id AND s.navn='423 fremmed' WHERE e.code='I';
  INSERT INTO private.source_record_placement_decision(placement_id,version,decision_status,evidence,decision_origin,decided_by_name)
    VALUES (v_rec,1,'accepted','{"fixture":"423"}','migration','fixture');
END $f$;
COMMIT;
SQL

# poster.json for mini-kilden: I-3 fra manifestet, bundet til de tre eksisterende placeringer (samme tekst som byg.py).
v "$db" "SELECT count(*)||' '||encode(extensions.digest(string_agg(t,E'\n' ORDER BY t COLLATE \"C\"),'sha256'),'hex') FROM (
  SELECT concat_ws('|',r.record_key,e.code,coalesce(rp.printed_number,''),coalesce(rp.generation_local::text,''),
    coalesce(rp.generation_label_raw,''),coalesce(rp.generation_global::text,''),coalesce(rp.kuld_label,''),
    array_to_string(rp.section_path,',')) t FROM private.source_record_placement rp
    JOIN private.source_record r ON r.id=rp.source_record_id JOIN public.lineage_scheme_entry e ON e.id=rp.scheme_entry_id
   WHERE r.source_id=-1550 AND r.record_key<>'F-1') x" > "$tmp/eks"
python3 -I - "$M" "$tmp" <<'PY'
import copy, json, sys
from pathlib import Path
m = json.loads(Path(sys.argv[1]).read_text('utf-8')); tmp = Path(sys.argv[2])
antal, sha = (tmp / 'eks').read_text().split()
p = {x['record_key']: x for x in m['placements']}
god = {'source_id': -1550, 'slaegt': '150 fixture -1550', 'header_rule_version': 'header-2018-20-v1', 'rendition_sha256': '2' * 64,
       'eksisterende': {'antal': int(antal), 'sha256': sha}, 'poster': [p['I-3']]}
def skriv(navn, **aendring):
    d = copy.deepcopy(god)
    for sti, vaerdi in aendring.items():
        maal = d
        dele = sti.split('__')
        for k in dele[:-1]:
            maal = maal[int(k) if k.isdigit() else k]
        sidste = dele[-1]
        maal[int(sidste) if sidste.isdigit() else sidste] = vaerdi
    (tmp / f'{navn}.json').write_text(json.dumps(d, ensure_ascii=False), 'utf-8')
skriv('god')
skriv('ukendt_slaegt', slaegt='423 findes ikke')
skriv('fremmed_slaegt', slaegt='423 fremmed')
skriv('uden_slaegt', slaegt=None)
skriv('antal', eksisterende__antal=2)
skriv('indhold', eksisterende__sha256='0' * 64)
skriv('rendition', rendition_sha256='3' * 64)
skriv('overskrift', poster__0__header_ids={'linje': 'header:100', 'slaegtled': 'header:1501'})
skriv('sti', poster__0__section_path=[])
skriv('betegnelse', poster__0__generation_label_raw=None)
skriv('niveau', poster__0__header_ids={'linje': 'header:1500', 'slaegtled': 'header:1500'})
skriv('naermeste', poster__0__header_ids={'linje': 'header:100', 'slaegtled': 'header:200'},
      poster__0__section_path=['header:100', 'header:200'], poster__0__generation_label_raw='Første')
skriv('ukendt', poster__0__record_key='I-9')
skriv('forkert_post', poster=[p['I-2']])
skriv('linje', poster__0__entry_code='II')
skriv('kuld', poster__0__kuld_label='IX')
skriv('slaegtled', poster__0__generation_local=3)
PY

# koer <base> <fil> <afslutning> <sql…>: hele transaktionen, som prod-scriptet sætter den sammen.
koer() {
  local b=$1 f=$2 slut=$3; shift 3
  local a=(); for x in "$@"; do a+=(-f "$T/$x.sql"); done
  env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -v VERBOSITY=terse -d "$b" -v poster_path="$f" -v poster_sha="$(sha "$f")" \
    -f $T/indlaes.sql "${a[@]}" -c "$slut" > "$tmp/$b.out" 2>&1
}
kode() { grep -oE 'FIX423_[A-Z_]+[a-z_, ]*' "$tmp/$1.out" | head -1; }
efter() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -v poster_path="$tmp/god.json" -f $T/efter.sql | tail -1; }
# Indholdet af de tabeller, en afvist kørsel ikke må røre.
aftryk() { v "$1" "SELECT md5(string_agg(x,'|' ORDER BY x)) FROM (
  SELECT 'p'||t::text x FROM private.source_record_placement t UNION ALL SELECT 'd'||t::text FROM private.source_record_placement_decision t
  UNION ALL SELECT 'q'||t::text FROM private.source_persona_placement t UNION ALL SELECT 'l'||t::text FROM private.legacy_placement_disposition t
  UNION ALL SELECT 'm'||t::text FROM public.person_lineage_membership t UNION ALL SELECT 'c'||t::text FROM public.change_set t
  UNION ALL SELECT 'e'||t::text FROM private.narrative_publication_event t) y"; }
afvist() {  # <base> <fil> <kode>
  local foer; foer=$(aftryk "$1")
  if koer "$1" "$tmp/$2.json" COMMIT skriv; then fail "$2 blev godtaget"; fi
  grep -q "$3" "$tmp/$1.out" || fail "$2: ventede $3, fik $(kode "$1") $(grep -m1 ERROR "$tmp/$1.out")"
  [ "$(aftryk "$1")" = "$foer" ] || fail "$2: afvist kørsel skrev"
}

[ "$(efter "$db")" = "FIX423_EFTER tilstand=uplaceret" ] || fail "tilstand før: $(efter "$db")"
[ "$(v "$db" "SELECT private.narrative_record_state(-155003,-1550,'I-3')->>'publication_status'")" = published ] || fail "I-3 er ikke publiceret"

# Negativer: filen, databasen og bogens overskrifter skal passe sammen; intet skrives.
afvist "$db" ukendt_slaegt FIX423_PRE_POSTER
afvist "$db" uden_slaegt FIX423_PRE_POSTER
afvist "$db" fremmed_slaegt FIX423_PRE_EKSISTERENDE
afvist "$db" antal FIX423_PRE_EKSISTERENDE
afvist "$db" indhold FIX423_PRE_EKSISTERENDE
afvist "$db" rendition FIX423_PRE_RENDITION
afvist "$db" overskrift FIX423_PRE_OVERSKRIFT
afvist "$db" niveau FIX423_PRE_OVERSKRIFT
afvist "$db" sti FIX423_PRE_FELTER
afvist "$db" betegnelse FIX423_PRE_FELTER
afvist "$db" ukendt FIX423_PRE_POSTER
afvist "$db" forkert_post FIX423_PRE_FASE
afvist "$db" naermeste FIX423_POST_OVERSKRIFT
# En læser ville se et andet kuld eller slægtled: fanget efter skrivningen.
afvist "$db" kuld 'FIX423_POST_LAESERE koordinater'
afvist "$db" slaegtled 'FIX423_POST_LAESERE koordinater'

# En post i ledgeren, som filen ikke nævner → stop.
createdb -T "$db" "${db}_ledger"
q -d "${db}_ledger" -c "SELECT private.record_legacy_disposition(-155001,-1550,'unresolved',NULL,'{\"fixture\":\"423\"}')" >/dev/null
afvist "${db}_ledger" god FIX423_PRE_LEDGER

# »Samme som«-koblinger. kobl <base> <person>: afklaret kobling mellem personen og I-3.
kobl() {
  q -d "$1" >/dev/null <<SQL
BEGIN;
WITH r AS (INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
             VALUES ('person',-155003,'person',$2,'samme_som') RETURNING id)
INSERT INTO public.conclusion(target_type,target_id,status) SELECT 'relation',id,'afklaret' FROM r;
COMMIT;
SQL
}
# En person fra en anden kilde uden medlemskab (som 1939-posterne i prod): tilladt.
createdb -T "$db" "${db}_kobl"; kobl "${db}_kobl" -155101
koer "${db}_kobl" "$tmp/god.json" ROLLBACK skriv fortryd || fail "koblet person fra anden kilde: $(kode "${db}_kobl")"
# En person med tekst fra samme udgave: I-3's tekst holder op med at være en oversigtsomtale, så læseren ser noget andet.
createdb -T "$db" "${db}_komp"; kobl "${db}_komp" -155001
afvist "${db}_komp" god 'FIX423_POST_LAESERE biografier'
# Samme kobling, men I-3 placeres i en anden linje: linjekonflikt i komponenten.
q -d "${db}_komp" >/dev/null <<'SQL'
WITH s AS (SELECT id,slaegt_id FROM public.lineage_scheme WHERE source_id=-1550 AND kind='stamtavle' AND label='150 fixture'),
l AS (INSERT INTO public.lineage(slaegt_id,canonical_label,navn) SELECT slaegt_id,'II. linje','423 fixture linje' FROM s RETURNING id),
e AS (INSERT INTO public.lineage_scheme_entry(scheme_id,slaegt_id,code,label,sort_order) SELECT id,slaegt_id,'II','II. linje',2 FROM s RETURNING id)
INSERT INTO public.lineage_scheme_entry_lineage(entry_id,lineage_id,slaegt_id,relation_kind)
SELECT e.id,l.id,s.slaegt_id,'canonical' FROM s,l,e;
SQL
afvist "${db}_komp" linje FIX423_POST_KOMPONENT

# Generalprøvens form: kørsel + fortrydelse i én transaktion, rullet tilbage; intet er ændret.
foer=$(aftryk "$db")
koer "$db" "$tmp/god.json" ROLLBACK skriv fortryd || fail "prøve: $(kode "$db")"
grep -q '^FIX423_SKREVET poster=1 medlemskaber=1 revalideret=1$' "$tmp/$db.out" || fail "prøvens kvittering"
grep -q '^FIX423_FORTRUDT poster=1$' "$tmp/$db.out" || fail "prøvens fortrydelse"
[ "$(aftryk "$db")" = "$foer" ] || fail "prøven ændrede basen"

# Kørslen. I-3 får bogens plads og medlemskab; teksten er stadig publiceret; de gemte koordinater er bygget om ved COMMIT.
createdb -T "$db" "${db}_go"
koer "${db}_go" "$tmp/god.json" COMMIT skriv || fail "kørsel: $(kode "${db}_go")"
grep -q '^FIX423_SKREVET poster=1 medlemskaber=1 revalideret=1$' "$tmp/${db}_go.out" || fail "kvittering"
[ "$(efter "${db}_go")" = "FIX423_EFTER tilstand=placeret" ] || fail "tilstand efter: $(efter "${db}_go")"
[ "$(v "${db}_go" "SELECT rp.printed_number||'/'||rp.generation_local||'/'||(rp.evidence->>'basis') FROM private.source_record_placement_current rp
       JOIN private.source_record r ON r.id=rp.source_record_id WHERE r.record_key='I-3' AND r.source_id=-1550")" = "3/2/machine" ] || fail "placering"
[ "$(v "${db}_go" "SELECT string_agg(version||':'||disposition,',' ORDER BY version) FROM private.legacy_placement_disposition WHERE person_id=-155003")" \
  = "1:unresolved,2:mapped" ] || fail "ledgerversioner"
afvist "${db}_go" god FIX423_PRE_FASE

# Fortrydelse som sin egen transaktion; derefter kan hverken kørslen eller fortrydelsen køres igen.
koer "${db}_go" "$tmp/god.json" COMMIT fortryd || fail "fortrydelse: $(kode "${db}_go")"
[ "$(efter "${db}_go")" = "FIX423_EFTER tilstand=uplaceret" ] || fail "tilstand efter fortrydelse"
afvist "${db}_go" god FIX423_PRE_FASE
if koer "${db}_go" "$tmp/god.json" COMMIT fortryd; then fail "dobbelt fortrydelse godtaget"; fi
grep -q FIX423_FORTRYD_FASE "$tmp/${db}_go.out" || fail "ventede FIX423_FORTRYD_FASE"
# Fortrydelse uden en kørsel afvises.
if koer "$db" "$tmp/god.json" COMMIT fortryd; then fail "fortrydelse uden kørsel godtaget"; fi
grep -q FIX423_FORTRYD_FASE "$tmp/$db.out" || fail "ventede FIX423_FORTRYD_FASE (uden kørsel)"

if [ "$MED_SCRIPT" != med-script ]; then echo PLACERING423_TEST_OK; exit 0; fi

# Prod-scriptet i testtilstand: tørløb, afviste argumenter, krav om backup, backup → generalprøve → kørsel → fortrydelse.
command -v zsh >/dev/null || fail "zsh mangler"
mkdir "$tmp/privat"
K() { env -u PGOPTIONS PLC423_TEST=1 PLC423_PRIVAT_ROD="$tmp/privat" PLC423_POSTER="$tmp/god.json" PGDATABASE="${db}" zsh $T/koer.zsh "$@"; }
zsh $T/koer.zsh | grep -q '^OK toerloeb' || fail "tørløb"
if zsh $T/koer.zsh --jeg-mener-det ekstra >/dev/null 2>&1; then fail "ekstra argument godtaget"; fi
if zsh $T/koer.zsh fortryd >/dev/null 2>&1; then fail "fortryd uden flag godtaget"; fi
if PLC423_POSTER="$tmp/god.json" zsh $T/koer.zsh --efter >/dev/null 2>&1; then fail "testvariabel uden testflag godtaget"; fi
if K --jeg-mener-det > "$tmp/k.out" 2>&1; then fail "kørsel uden backup godtaget"; fi
grep -q PLC_BACKUP "$tmp/k.out" || fail "ventede PLC_BACKUP: $(tail -1 "$tmp/k.out")"
# En halv backup (.del) tæller ikke.
touch "$tmp/privat/placering-423/daa-test-1-foer-423.dump.del"
if K --jeg-mener-det > "$tmp/k.out" 2>&1; then fail "kørsel med halv backup godtaget"; fi
grep -q PLC_BACKUP "$tmp/k.out" || fail "halv backup: $(tail -1 "$tmp/k.out")"
K --backup > "$tmp/k.out" 2>&1 || fail "backup: $(tail -2 "$tmp/k.out")"
dump=$(sed -n 's/^OK backup: //p' "$tmp/k.out")
K --generalproeve "$dump" > "$tmp/k.out" 2>&1 || { cat "$tmp/k.out" >&2; fail "generalprøve"; }
dropdb "$(sed -n 's/^dropdb -h .* //p' "$tmp/k.out")"
# En låst række: SQLSTATE vises, og intet er ændret. En dræbt psql: udfaldet er ukendt, aldrig »intet er ændret«.
psql -X -q -d "$db" -c "BEGIN; SELECT 1 FROM public.person_external_id WHERE person_id=-155003 FOR UPDATE; SELECT pg_sleep(25)" >/dev/null 2>&1 & laas=$!
sleep 1
if K --jeg-mener-det > "$tmp/k.out" 2>&1; then fail "kørsel trods lås godtaget"; fi
grep -q 'FEJL SQLSTATE 55P03' "$tmp/k.out" && grep -q PLC_RULLET_TILBAGE "$tmp/k.out" || fail "lås: $(tail -2 "$tmp/k.out")"
K --jeg-mener-det > "$tmp/k.out" 2>&1 & k=$!
for _ in $(seq 60); do p=$(pgrep -f "psql.*skriv.sql" || true); [ -z "$p" ] || break; sleep 0.1; done
[ -n "$p" ] || fail "fandt ikke psql"
kill -9 $p; if wait $k; then fail "dræbt psql godtaget"; fi
grep -q PLC_UDFALD_UKENDT "$tmp/k.out" && ! grep -q 'intet er ændret' "$tmp/k.out" || fail "dræbt psql: $(tail -2 "$tmp/k.out")"
wait $laas || true
K --jeg-mener-det > "$tmp/k.out" 2>&1 || fail "prod-scriptets kørsel: $(tail -2 "$tmp/k.out")"
grep -q '^OK placering' "$tmp/k.out" || fail "prod-scriptets kvittering"
if K --jeg-mener-det > "$tmp/k.out" 2>&1; then fail "prod-scriptets genkørsel godtaget"; fi
# Scriptet afbrydes under transaktionen: udfaldet er ukendt, og det siges.
PLC423_TEST=1 PLC423_PRIVAT_ROD="$tmp/privat" PLC423_POSTER="$tmp/god.json" PGDATABASE="$db" zsh $T/koer.zsh fortryd --jeg-mener-det > "$tmp/k.out" 2>&1 & k=$!
for _ in $(seq 60); do p=$(pgrep -f "psql.*fortryd.sql" || true); [ -z "$p" ] || break; sleep 0.1; done
[ -n "$p" ] || fail "fandt ikke psql (fortryd)"
kill -TERM $k; kill -9 $p; if wait $k; then fail "afbrudt script gav exit 0"; fi
grep -q 'PLC_UDFALD_UKENDT: afbrudt' "$tmp/k.out" || fail "afbrudt script: $(tail -2 "$tmp/k.out")"
K fortryd --jeg-mener-det > "$tmp/k.out" 2>&1 || fail "prod-scriptets fortrydelse: $(tail -2 "$tmp/k.out")"
echo PLACERING423_SCRIPT_OK
