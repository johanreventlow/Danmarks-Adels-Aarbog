#!/usr/bin/env bash
# Lokal prøve af docs/runbooks/2026-12-02-embede-naevnt-som-530.sql på en frisk, syntetisk base (ikke koblet til CI).
# Bygger base (bootstrap + dblink + schema.sql + db-rls.sql + redaktør fra kalder-matrix), indsætter syntetiske embeder,
# erstatter runbookens målblok med de syntetiske mål og afprøver: tom målblok stopper; prøve uændret; skriv; gentagelse
# afvist (drift); drift i periode afvist uden spor; fortryd gendanner. Basen droppes ved succes (kun den egne).
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${PGHOST:-}" in ""|localhost|127.0.0.1|/*) ;; *) echo "EMBEDE530_TEST: afviser ikke-lokal PGHOST" >&2; exit 2;; esac
tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
db="embede530_$$_$RANDOM"
uid=11000000-0000-0000-0000-00000000ca03
RB=docs/runbooks/2026-12-02-embede-naevnt-som-530.sql
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" 2>/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
fail() { echo "EMBEDE530_TEST_FAIL: $1 (base $db står tilbage)" >&2; exit 1; }
createdb "$db"
q -f tests/sql/evidence-promotion-bootstrap.sql >/dev/null
q -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions' >/dev/null
q -f schema.sql >/dev/null; q -f db-rls.sql >/dev/null
{ cat tests/sql/fixtures/kalder-matrix.sql; echo "SELECT pg_temp.km_kaldere();"; } | q >/dev/null
# To embeder på én opdigtet person: 95301 (mål, »var 1675 ritmester«) og 95302 (ikke mål). Hver med importeret påstand,
# én citation og en afklaret konklusion.
q <<'SQL'
INSERT INTO source(id,slags,titel,udgave,aar) VALUES (-95300,'DAA-udgave','Test 530','DAA T530',1930);
INSERT INTO person(id,levende,privat) VALUES (95300,false,false);
INSERT INTO organisation(id,navn) VALUES (95300,'Testregiment');
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES
  (95301,'person',95300,'organisation',95300,'ritmester','1675 (juni)'),
  (95302,'person',95300,'organisation',95300,'major','1676 (23. okt.)');
INSERT INTO assertion(id,target_type,target_id,vaerdi_tekst,date_raw,uforanderlig) VALUES
  (95311,'relation',95301,'ritmester','1675 (juni)',true),
  (95312,'relation',95302,'major','1676 (23. okt.)',true);
INSERT INTO citation(assertion_id,source_id,side,citat_tekst) VALUES (95311,-95300,'55','var 1675 (juni) ritmester'),
  (95312,-95300,'55','1676 (23. okt.) major');
INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES
  ('relation',95301,95311,'afklaret'),('relation',95302,95312,'afklaret');
SQL
maal() { # $1 = periode i målblokken (tom = ingen rækker); skriver en kopi af runbooken med den syntetiske målblok
  python3 - "$RB" "$tmpd/rb.sql" "$1" <<'PY'
import sys
rb = open(sys.argv[1], encoding="utf-8").read()
a, b = rb.index("-- MAAL-START"), rb.index("-- MAAL-SLUT") + len("-- MAAL-SLUT")
blok = "-- MAAL-START\n-- MAAL-SLUT" if not sys.argv[3] else (
        "-- MAAL-START\nINSERT INTO embede530_maal(relation_id, valgt_assertion_id, rolle, periode_raw) VALUES\n"
        f"  (95301, 95311, 'ritmester', '{sys.argv[3]}');\n-- MAAL-SLUT")
open(sys.argv[2], "w", encoding="utf-8").write(rb[:a] + blok + rb[b:])
PY
}
snap() { a "SELECT string_agg(r.id||':'||coalesce(r.period_type,'-')||':'||k.valgt_assertion_id||':'||coalesce(r.periode_raw,''),',' ORDER BY r.id)
  ||'|a='||(SELECT count(*) FROM assertion WHERE target_type='relation' AND target_id IN (95301,95302))
  ||'|c='||(SELECT count(*) FROM citation c JOIN assertion x ON x.id=c.assertion_id WHERE x.target_id IN (95301,95302) AND x.target_type='relation')
  FROM relation r JOIN conclusion k ON k.target_type='relation' AND k.target_id=r.id WHERE r.id IN (95301,95302)"; }
run() { env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" -v redaktoer_uid=$uid "$@"; }
fore=$(snap)
# Den indcheckede runbook (prods 27 mål) mod denne base: drift-vagten afviser, intet skrives.
if run -v skriv=1 -f "$RB" > $tmpd/prodmaal 2>&1; then fail "prods mål skulle afvises på en base uden dem"; fi
grep -q 'EMBEDE530_DRIFT' $tmpd/prodmaal || { cat $tmpd/prodmaal; fail "prods mål: forkert fejl"; }
[ "$(snap)" = "$fore" ] || fail "prods mål efterlod spor"
# En runbook uden målrækker stopper (tom målblok) og ændrer intet.
maal ''
if run -v skriv=1 -f "$tmpd/rb.sql" > $tmpd/tom 2>&1; then fail "tom målblok skulle stoppe"; fi
grep -q 'EMBEDE530_FEJL: målblokken er tom' $tmpd/tom || { cat $tmpd/tom; fail "tom målblok: forkert fejl"; }
[ "$(snap)" = "$fore" ] || fail "tom målblok ændrede data"
maal '1675 (juni)'
# Uden uid: stopper.
if env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" -f "$tmpd/rb.sql" >/dev/null 2>&1; then fail "uden uid skulle stoppe"; fi
# Prøve: ROLLBACK, intet ændret.
run -f "$tmpd/rb.sql" > $tmpd/proeve 2>&1 || { cat $tmpd/proeve; fail "prøvekørsel fejlede"; }
grep -q 'EMBEDE530: ROLLBACK' $tmpd/proeve || fail "prøven rullede ikke tilbage"
[ "$(snap)" = "$fore" ] || fail "prøven ændrede data"
# Drift: målblokkens periode afviger fra relationen → afvist, intet skrevet.
maal '1675'
if run -v skriv=1 -f "$tmpd/rb.sql" > $tmpd/drift 2>&1; then fail "drift i periode skulle stoppe"; fi
grep -q 'EMBEDE530_DRIFT: relation 95301' $tmpd/drift || { cat $tmpd/drift; fail "drift: forkert fejl"; }
[ "$(snap)" = "$fore" ] || fail "drift efterlod spor"
# Skriv.
maal '1675 (juni)'
run -v skriv=1 -f "$tmpd/rb.sql" > $tmpd/skriv 2>&1 || { cat $tmpd/skriv; fail "skrivekørsel fejlede"; }
grep -q 'EMBEDE530: COMMIT' $tmpd/skriv || fail "ikke committet"
ny=$(a "SELECT valgt_assertion_id FROM conclusion WHERE target_type='relation' AND target_id=95301")
[ "$ny" != 95311 ] || fail "konklusionen peger stadig på den gamle påstand"
[ "$(a "SELECT period_type||'|'||periode_raw FROM relation WHERE id=95301")" = "floruit|1675 (juni)" ] || fail "relation 95301 ikke floruit"
[ "$(a "SELECT coalesce(period_type,'-') FROM relation WHERE id=95302")" = "-" ] || fail "relation 95302 blev ændret"
[ "$(a "SELECT vaerdi_tekst||'|'||date_raw||'|'||date_qualifier||'|'||uforanderlig FROM assertion WHERE id=$ny")" = "ritmester|1675 (juni)|floruit|false" ] \
  || fail "ny påstand forkert: $(a "SELECT vaerdi_tekst||'|'||date_raw||'|'||coalesce(date_qualifier,'-')||'|'||uforanderlig FROM assertion WHERE id=$ny")"
[ "$(a "SELECT source_id||'|'||side||'|'||citat_tekst FROM citation WHERE assertion_id=$ny")" = "-95300|55|var 1675 (juni) ritmester" ] || fail "citation ikke kopieret"
[ "$(a "SELECT count(*) FROM assertion WHERE id=95311 AND date_qualifier IS NULL AND uforanderlig")" = 1 ] || fail "den gamle påstand blev ændret"
[ "$(a "SELECT count(*) FROM change_set WHERE operation='embede_naevnt_som_530'")" = 1 ] || fail "forventede ét ændringssæt"
cs=$(a "SELECT max(id) FROM change_set WHERE operation='embede_naevnt_som_530'")
rep=$(tr -d ' \n+' < $tmpd/skriv)
for k in '"markeret_naevnt_som":1' '"relation_ids":[95301]' "\"change_set_id\":\"$cs\""; do
  case "$rep" in *"$k"*) ;; *) fail "rapporten mangler $k";; esac
done
# Gentagelse: drift-vagten afviser (period_type er sat, valgt påstand er en anden); intet ændres.
efter=$(snap)
if run -v skriv=1 -f "$tmpd/rb.sql" > $tmpd/igen 2>&1; then fail "gentagelse skulle afvises"; fi
grep -q 'EMBEDE530_DRIFT' $tmpd/igen || { cat $tmpd/igen; fail "gentagelse: forkert fejl"; }
[ "$(snap)" = "$efter" ] || fail "gentagelsen ændrede data"
# Fortryd: alt som før (period_type tom, konklusionen tilbage, den nye påstand og citation væk).
q -c "SELECT set_config('request.jwt.claim.sub','$uid',false)" -c "SELECT red_fortryd_change_set($cs)" >/dev/null \
  || fail "red_fortryd_change_set fejlede"
[ "$(snap)" = "$fore" ] || fail "fortryd gendannede ikke: $(snap) ≠ $fore"
echo "EMBEDE530_TEST_OK: tom målblok og drift stopper uden spor; skriv markerede 95301 (ny påstand floruit, citation kopieret, gammel bevaret); gentagelse afvist; fortryd gendannede"
dropdb "$db"
