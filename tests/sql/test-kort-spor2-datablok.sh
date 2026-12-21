#!/usr/bin/env bash
# Kortvisning spor 2 (Wikidata), Task 7: datablokken fra tools/kort-wikidata/runbook.py og den generiske
# fortryd-runbook docs/runbooks/2026-12-03-kort-spor2-fortryd.sql, kørt mod en syntetisk base som CI's
# (tests/sql/evidence-promotion-bootstrap.sql → schema.sql → db-rls.sql) med en opdigtet fixtur.
# Brug: test-kort-spor2-datablok.sh <database-præfiks>   (fx … ci_kortsp2_datablok)
#
# Fixtur (opdigtede navne, negative id'er): syv steder og seks godser. Inputfilen (som flet.py's godkendte fil, med
# .sha256 og .godkendt.json) giver syv klynger:
#   gods -7302,-7301  to godser deler ét NYT godssted (koordinat, forælder fra filen);
#   gods -7303        genbruger sted -7203 uden egen sted-linje (førtilstand fra alle_steder.json);
#   gods -7304        uden match (niveau 4): nyt godssted uden koordinat; forælderen genberegnes = sted_id -7202;
#   gods -7305        nyt godssted; sted_id -7204 har samme navn → forælderen = -7204's forælder (-7201);
#   gods -7306        områdemajorat: nyt godssted af type region, QID, ingen koordinat;
#   sted -7205        koordinat; sted -7206 land (type og QID, ingen koordinat). Sted -7207 (niveau 3) skrives ikke.
# Filerne har ingen BEGIN/COMMIT og ingen psql-metakommandoer (fix-runde 1): kørsel = `psql -1 -f` (eller MCP
# apply_migration), prøve = `psql -c BEGIN -f <fil> -c ROLLBACK`. Generatoren skriver <ud>.sha256 (tjekkes med
# sha256sum/shasum -c), og kørslens udskrift slutter med beviset KORT_SPOR2_BEVIS (shaer og forventede tal).
# Scenarier (hver på sin kopi af basen):
#   A  prøve ændrer intet; kørsel → ét sæt pr. klynge med præcis klyngens hændelser og målværdierne, verify-enheden
#      grøn; samme fil igen → alle syv KORT_SPOR2_SPRUNGET, intet skrevet to gange; fortryd-prøve ændrer intet; (d)
#      fortryd uden henvisninger → fortrudt=7 sprunget=0 fuld, steder og godser = før kørslen, ingen force, verify-enheden
#      grøn; igen → fortrudt=0.
#   B  (b) et gods omdøbt efter genereringen, et gods på en åben 7b-skriveliste, et gods i en sammenlagt_i-relation og
#      et sted, hvis koord_kilde er ændret (I3) → fire KORT_SPOR2_SPRUNGET, intet skrevet for dem; et gods på en LUKKET
#      7b-skriveliste skrives.
#   C  (c) et senere faktum med sted_id = det nye fælles godssted P → KORT_SPOR2_FORTRYD_AFVIST, P står; et gods omdøbt
#      efter kørslen → KORT_SPOR2_FORTRYD_DIVERGENS; resten fortrydes (delvis). Faktum fjernet → den afviste fortrydes.
#   E  krav 4: et redaktørsæt på et af filens godser efter DDL'en → KORT_SPOR2_ESTATE_SAET_EFTER_DDL, intet skrevet.
#   F  DDL'en mangler (estate.godssted_id) → KORT_SPOR2_DDL_MANGLER, intet skrevet.
#   G  fortryd, mens en anden session har et aktivt ændringssæt → KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER, intet fortrudt;
#      bagefter fortrydes alt.
#   H  et kort-spor2-sæt, hvis indsatte steds id mangler → KORT_SPOR2_FORTRYD_AFVIST (place_henvisninger(NULL) er tom);
#      et sæt, som red_fortryd_change_set afviser af en anden grund → KORT_SPOR2_FORTRYD_FEJL (listet, ikke afbrudt).
#   T  uden transaktion (psql uden -1) → KORT_SPOR2_IKKE_EN_TRANSAKTION for både datablok og fortryd, intet skrevet;
#      standard_conforming_strings = off → KORT_SPOR2_STANDARD_STRINGS.
#   S  strukturlåsen (steder fase 3): datablokken i det gamle format (uden advisory-låsene) → STEDER_STRUKTUR_MANGLER på
#      ikke-anvendte klynger, intet skrevet; efter den nye datablok springer det gamle format alle klynger over.
# Kun lokalt/CI. Ved succes droppes alle baser, scriptet selv oprettede (<præfiks>_base, _a … _t); ved fejl står de.
set -euo pipefail
name=${1:?database-præfiks}
base="${name}_base"
RUNBOOK=tools/kort-wikidata/runbook.py
FORTRYD=docs/runbooks/2026-12-03-kort-spor2-fortryd.sql
RED_UID='11000000-0000-0000-0000-00000000ca03'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
oprettet=()
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
koer() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}" 2>&1; }
fail() { echo "KORT_SPOR2_DATABLOK_FAIL: $1" >&2; exit 1; }
har() { grep -qF -- "$2" <<<"$1" || { echo "$1" >&2; fail "$3"; }; }
har_ikke() { ! grep -qF -- "$2" <<<"$1" || { echo "$1" >&2; fail "$3"; }; }
ny() { createdb -T "$base" "$1"; oprettet+=("$1"); }

# Basen: som CI, plus fixturen (committet).
createdb "$base"; oprettet+=("$base")
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do
  PGOPTIONS='-c client_min_messages=warning' psql -X -q -v ON_ERROR_STOP=1 -d "$base" -f "$f" >/dev/null \
    || fail "basen: $f fejlede"
done
cat > "$tmp/fixtur.sql" <<'SQL'
BEGIN;
\i tests/sql/fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();
INSERT INTO public.place(id, navn, parent_id) VALUES
  (-7201, 'Vesterby Sogn', NULL), (-7202, 'Lindeby', NULL), (-7203, 'Tornekær', -7201), (-7204, 'Bøgely', -7201),
  (-7205, 'Ravnsby', NULL), (-7206, 'Nordland', NULL), (-7207, 'Ukendtrup', NULL);
INSERT INTO public.estate(id, navn, slags, sted_id) VALUES
  (-7301, 'Lindholm', 'gård', -7201), (-7302, 'Stamhuset Lindholm', 'stamhus', -7201), (-7303, 'Tornekær', 'gård', -7203),
  (-7304, 'Ukendtgård', 'gård', -7202), (-7305, 'Bøgely', 'gård', -7204), (-7306, 'Grevskabet Nørrevig', 'grevskab', NULL);
COMMIT;
SQL
q "$base" -f "$tmp/fixtur.sql"
[ "$(a "$base" "SELECT count(*) FROM public.profiles WHERE rolle = 'redaktion'")" = 1 ] || fail "ventede præcis én redaktionsprofil"

# Inputfilen (som flet.py's godkendte fil) og alle_steder.json, uden for repoet.
python3 -I - "$tmp/in" <<'PY'
import hashlib, json, sys
from pathlib import Path
d = Path(sys.argv[1]); d.mkdir(parents=True)
def fs(navn, parent=None):
    return {"navn": navn, "lat": None, "lon": None, "type": None, "parent_id": parent, "koord_kilde": None,
            "koord_sikkerhed": None, "wikidata_qid": None}
def gods(i, navn, slags, sted_id, gruppe, niveau, qid, lat, lon, sik, typ, genbrug, parent, ryddet=False):
    # ryddet = flet har ryddet genbrug: først da genberegner datablokken forælderen fra sted_id (slutreview M3).
    gh = {"estate_ids": gruppe, "genbrug_place_id": genbrug, "parent_id": parent}
    if ryddet:
        gh["genbrug_ryddet"] = True
    return {"art": "gods", "id": i, "navn": navn, "niveau": niveau, "sikkerhed": sik, "qid": qid,
            "qid_rolle": "identitet" if qid else None, "lat": lat, "lon": lon,
            "type": typ, "godshandling": gh,
            "foer": {"navn": navn, "slags": slags, "sted_id": sted_id, "godssted_id": None}, "kandidater": []}
def sted(i, navn, niveau, qid, lat, lon, sik, typ):
    return {"art": "sted", "id": i, "navn": navn, "niveau": niveau, "sikkerhed": sik, "qid": qid,
            "qid_rolle": "identitet" if qid else None, "lat": lat, "lon": lon,
            "type": typ, "godshandling": None, "foer": fs(navn), "kandidater": []}
rows = [
    gods(-7301, "Lindholm", "gård", -7201, [-7301, -7302], 1, "Q2100500", 56.5, 9.5, "sikker", "gods", None, -7201),
    gods(-7302, "Stamhuset Lindholm", "stamhus", -7201, [-7301, -7302], 1, "Q2100500", 56.5, 9.5, "sikker", "gods", None, -7201),
    gods(-7303, "Tornekær", "gård", -7203, [-7303], 1, "Q2100501", 56.6, 9.6, "sikker", "gods", -7203, None),
    gods(-7304, "Ukendtgård", "gård", -7202, [-7304], 4, None, None, None, None, "gods", None, None, True),
    gods(-7305, "Bøgely", "gård", -7204, [-7305], 2, "Q2100502", 56.7, 9.7, "omtrentlig", "gods", None, None, True),
    gods(-7306, "Grevskabet Nørrevig", "grevskab", None, [-7306], 1, "Q2100503", None, None, None, "region", None, None),
    sted(-7205, "Ravnsby", 1, "Q2100505", 55.5, 10.5, "sikker", "by"),
    sted(-7206, "Nordland", 1, "Q2100506", None, None, None, "land"),
    sted(-7207, "Ukendtrup", 3, None, None, None, None, None),
]
tekst = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows)
(d / "match-godkendt.jsonl").write_text(tekst, encoding="utf-8")
sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
(d / "match-godkendt.jsonl.sha256").write_text(f"{sha}  match-godkendt.jsonl\n", encoding="utf-8")
(d / "match-godkendt.jsonl.godkendt.json").write_text(json.dumps(
    {"godkendt": True, "stop": False, "input_sha256": "a" * 64, "html_sha256": "b" * 64, "svar_sha256": "c" * 64,
     "output_sha256": sha, "afvist_identitet": {}, "antal": {}}), encoding="utf-8")
alle = [{"id": i, "navn": n, "type": None, "parent_id": p, "lat": None, "lon": None} for i, n, p in
        [(-7201, "Vesterby Sogn", None), (-7202, "Lindeby", None), (-7203, "Tornekær", -7201), (-7204, "Bøgely", -7201),
         (-7205, "Ravnsby", None), (-7206, "Nordland", None), (-7207, "Ukendtrup", None)]]
(d / "alle_steder.json").write_text(json.dumps(alle, ensure_ascii=False), encoding="utf-8")
PY
out=$(python3 -I "$RUNBOOK" "$tmp/in/match-godkendt.jsonl" "$tmp/blok.sql") || { echo "$out" >&2; fail "runbook.py fejlede"; }
grep -qE '^datablok: .* sha256 [0-9a-f]{64}$' <<<"$out" || { echo "$out" >&2; fail "runbook.py gav ingen sha256"; }
[ "$(grep -c '^-- KLYNGE ' "$tmp/blok.sql")" = 7 ] || fail "ventede 7 klynger i datablokken"
# I2: <ud>.sha256 ved siden af, tjekbar med de almindelige værktøjer (Linux: sha256sum, macOS: shasum -a 256).
[ -f "$tmp/blok.sql.sha256" ] || fail "I2: blok.sql.sha256 mangler"
if command -v sha256sum >/dev/null; then tjek=$(cd "$tmp" && sha256sum -c blok.sql.sha256); else tjek=$(cd "$tmp" && shasum -a 256 -c blok.sql.sha256); fi
[ "$tjek" = "blok.sql: OK" ] || fail "I2: sha-tjekket gav »$tjek«"
INPUT_SHA=$(python3 -I -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$tmp/in/match-godkendt.jsonl")
echo "datablok: $(grep -c '^DO \$kortspor2\$' "$tmp/blok.sql") DO-blokke, 7 klynger"

# Verify-enheden kort-spor2-koordinater (prod-ceremoniens port) skal være grøn på den skrevne og den fortrudte tilstand.
ENHED=kort-spor2-koordinater
awk -v fra="-- BEGIN-VERIFY $ENHED" -v til="-- END-VERIFY $ENHED" '$0==fra {p=1} p{print} $0==til {p=0}' db-verify.sql > "$tmp/v-unit.sql"
[ "$(head -1 "$tmp/v-unit.sql")" = "-- BEGIN-VERIFY $ENHED" ] && [ "$(tail -1 "$tmp/v-unit.sql")" = "-- END-VERIFY $ENHED" ] \
  || fail "verify-enheden $ENHED mangler i db-verify.sql"
unit() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$1" -f "$tmp/v-unit.sql" 2>&1) || { echo "$out" >&2; fail "verify-enheden er rød ($2)"; }
  [ "$(grep -c "NOTICE:  OK: $ENHED — " <<<"$out")" = 1 ] || { echo "$out" >&2; fail "verify-enheden: OK-linjen mangler ($2)"; }; }
# Kørsel i én transaktion (psql -1); prøve = BEGIN + filen + ROLLBACK i samme session. Ekstra argumenter ($2…) går
# FORAN filen (fx -c 'SET …').
blok() { koer "$1" -1 "${@:2}" -f "$tmp/blok.sql"; }
blok_proeve() { koer "$1" -c BEGIN -f "$tmp/blok.sql" -c ROLLBACK; }
fortryd() { koer "$1" -1 -f "$FORTRYD"; }
fortryd_proeve() { koer "$1" -c BEGIN -f "$FORTRYD" -c ROLLBACK; }
aftryk() { a "$1" "SELECT md5((SELECT string_agg(to_jsonb(p)::text, '|' ORDER BY p.id) FROM public.place p)
    || (SELECT string_agg(to_jsonb(e)::text, '|' ORDER BY e.id) FROM public.estate e))"; }
saet() { a "$1" "SELECT count(*) FROM public.change_set WHERE operation = 'kort_spor2'"; }
ufortrudte() { a "$1" "SELECT count(*) FROM public.change_set cs WHERE cs.operation = 'kort_spor2'
    AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)"; }
gs() { a "$1" "SELECT coalesce(godssted_id::text, '-') FROM public.estate WHERE id = $2"; }
sted() { a "$1" "SELECT concat_ws('|', p.navn, coalesce(p.type, '-'), coalesce(p.parent_id::text, '-'), coalesce(p.lat::text, '-'),
    coalesce(p.lon::text, '-'), coalesce(p.koord_kilde, '-'), coalesce(p.wikidata_qid, '-'), coalesce(p.koord_sikkerhed, '-'))
  FROM public.place p WHERE p.id = $2"; }
# Sættets hændelser i rækkefølge (tabel:op), for sættet med summary $2.
haendelser() { a "$1" "SELECT string_agg(ce.tabel || ':' || ce.op, ',' ORDER BY ce.seq) FROM public.change_event ce
    JOIN public.change_set cs ON cs.id = ce.change_set_id WHERE cs.operation = 'kort_spor2' AND cs.summary = '$2'"; }
SLUT7='KORT_SPOR2_DATABLOK skrevet=7 sprunget=0 klynger=7'

# --- A: kørsel, genkørsel og fuld fortrydelse ----------------------------------------------------------------------
db="${name}_a"; ny "$db"
A0=$(aftryk "$db")
out=$(blok_proeve "$db") || { echo "$out" >&2; fail "A: prøven fejlede"; }
har "$out" "$SLUT7" "A: prøven nåede ikke $SLUT7"
[ "$(tail -1 <<<"$out")" = "ROLLBACK" ] || { echo "$out" >&2; fail "A: prøven sluttede ikke med ROLLBACK"; }
[ "$(aftryk "$db")" = "$A0" ] && [ "$(saet "$db")" = 0 ] || fail "A: prøven efterlod data eller sæt"
out=$(blok "$db") || { echo "$out" >&2; fail "A: kørslen fejlede"; }
har "$out" "$SLUT7" "A: kørslen nåede ikke $SLUT7"
# I2: udskriften bærer beviset (inputfilens sha og de forventede tal) som sidste linje.
[ "$(tail -1 <<<"$out" | cut -d' ' -f1-2)" = "KORT_SPOR2_BEVIS input=$INPUT_SHA" ] || { echo "$out" >&2; fail "I2: sidste linje er ikke beviset"; }
har "$out" "klynger=7 godsklynger=5 stedklynger=2 godser=6" "I2: beviset mangler de forventede tal"
[ "$(saet "$db")" = 7 ] || fail "A: $(saet "$db") kort-spor2-sæt, ventede 7 (ét pr. klynge)"
[ "$(a "$db" "SELECT count(DISTINCT summary) FROM public.change_set WHERE operation = 'kort_spor2' AND summary LIKE 'kort-spor2: %'")" = 7 ] \
  || fail "A: sættenes summary er ikke syv forskellige 'kort-spor2: …'"
G1=$(gs "$db" -7301); [[ "$G1" =~ ^[0-9]+$ ]] || fail "A: gods -7301 fik intet godssted"
[ "$(gs "$db" -7302)" = "$G1" ] || fail "A: de to godser i gruppen deler ikke ét godssted"
[ "$(sted "$db" "$G1")" = "Lindholm|gods|-7201|56.5|9.5|wikidata|Q2100500|sikker" ] || fail "A: det fælles godssted: $(sted "$db" "$G1")"
[ "$(haendelser "$db" 'kort-spor2: gods -7302')" = "place:INSERT,estate:UPDATE,estate:UPDATE,place:UPDATE" ] \
  || fail "A: det fælles godssteds sæt: $(haendelser "$db" 'kort-spor2: gods -7302')"
[ "$(gs "$db" -7303)" = -7203 ] || fail "A: gods -7303 genbrugte ikke sted -7203"
[ "$(sted "$db" -7203)" = "Tornekær|gods|-7201|56.6|9.6|wikidata|Q2100501|sikker" ] || fail "A: det genbrugte sted: $(sted "$db" -7203)"
[ "$(haendelser "$db" 'kort-spor2: gods -7303')" = "place:UPDATE,estate:UPDATE,place:UPDATE" ] \
  || fail "A: det genbrugte steds sæt: $(haendelser "$db" 'kort-spor2: gods -7303')"
G4=$(gs "$db" -7304)
[ "$(sted "$db" "$G4")" = "Ukendtgård|gods|-7202|-|-|-|-|-" ] || fail "A: godssted uden koordinat/forælder = sted_id: $(sted "$db" "$G4")"
[ "$(haendelser "$db" 'kort-spor2: gods -7304')" = "place:INSERT,estate:UPDATE" ] || fail "A: sættet uden koordinat"
G5=$(gs "$db" -7305)
[ "$(sted "$db" "$G5")" = "Bøgely|gods|-7201|56.7|9.7|wikidata|Q2100502|omtrentlig" ] \
  || fail "A: forælderen fra stedet med samme navn: $(sted "$db" "$G5")"
G6=$(gs "$db" -7306)
[ "$(sted "$db" "$G6")" = "Nørrevig|region|-|-|-|wikidata|Q2100503|-" ] || fail "A: områdemajoratet: $(sted "$db" "$G6")"
[ "$(sted "$db" -7205)" = "Ravnsby|by|-|55.5|10.5|wikidata|Q2100505|sikker" ] || fail "A: stedet: $(sted "$db" -7205)"
[ "$(haendelser "$db" 'kort-spor2: sted -7205')" = "place:UPDATE" ] || fail "A: stedets sæt"
[ "$(sted "$db" -7206)" = "Nordland|land|-|-|-|wikidata|Q2100506|-" ] || fail "A: landet: $(sted "$db" -7206)"
[ "$(sted "$db" -7207)" = "Ukendtrup|-|-|-|-|-|-|-" ] || fail "A: niveau 3 blev skrevet"
[ "$(a "$db" "SELECT count(*) FROM public.change_event ce JOIN public.change_set cs ON cs.id = ce.change_set_id
      WHERE cs.operation = 'kort_spor2' AND ce.tabel = 'place' AND ce.row_pk->>'id' = '-7207'")" = 0 ] || fail "A: sted -7207 i et sæt"
unit "$db" "A efter kørslen"
A1=$(aftryk "$db")
# Samme fil igen: alle klynger springes over; intet skrevet to gange.
out=$(blok "$db") || { echo "$out" >&2; fail "A: genkørslen fejlede"; }
har "$out" "KORT_SPOR2_DATABLOK skrevet=0 sprunget=7 klynger=7" "A: genkørslen sprang ikke alle syv over"
[ "$(grep -c '^KORT_SPOR2_SPRUNGET nr=' <<<"$out")" = 7 ] || { echo "$out" >&2; fail "A: ventede 7 SPRUNGET-rækker"; }
[ "$(saet "$db")" = 7 ] && [ "$(aftryk "$db")" = "$A1" ] || fail "A: genkørslen skrev noget"
# Fortryd: prøven ændrer intet; (d) så alt uden force.
out=$(fortryd_proeve "$db") || { echo "$out" >&2; fail "A: fortryd-prøven fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=7 sprunget=0 fuld" "A: fortryd-prøven"
[ "$(tail -1 <<<"$out")" = "ROLLBACK" ] && [ "$(aftryk "$db")" = "$A1" ] && [ "$(ufortrudte "$db")" = 7 ] || fail "A: fortryd-prøven efterlod noget"
out=$(fortryd "$db") || { echo "$out" >&2; fail "A: fortrydelsen fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=7 sprunget=0 fuld" "(d) fortrydelsen var ikke fuld"
har_ikke "$out" "KORT_SPOR2_FORTRYD_AFVIST" "(d) en klynge blev afvist"
[ "$(aftryk "$db")" = "$A0" ] || fail "(d) steder og godser er ikke som før kørslen"
unit "$db" "A efter fortrydelsen"
[ "$(ufortrudte "$db")" = 0 ] || fail "(d) der står ufortrudte sæt"
[ "$(a "$db" "SELECT count(*) FROM public.change_set r JOIN public.change_set cs ON cs.id = r.reverterer_id
      WHERE cs.operation = 'kort_spor2' AND r.summary NOT LIKE '%tvunget%'")" = 7 ] || fail "(d) ikke syv fortrydelser uden force"
out=$(fortryd "$db") || { echo "$out" >&2; fail "A: anden fortrydelse fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=0 sprunget=0 fuld" "A: anden fortrydelse er ikke tom"
echo "A ok: 7 sæt, genkørsel sprang 7 over, fortrudt=7 fuld"

# --- B: (b) førtilstand ændret efter genereringen, 7b-skrivelisten og sammenlagt_i ------------------------------------
db="${name}_b"; ny "$db"
q "$db" -c "UPDATE public.estate SET navn = 'Tornekær Hovedgård' WHERE id = -7303"
cat > "$tmp/b.sql" <<'SQL'
BEGIN;
SET LOCAL session_replication_role = replica;  -- kun fixtur: uden FK-/fangsttriggere
INSERT INTO private.creation_import(id, import_key, source_id, profiles, profiles_sha256, principal_id)
VALUES ('00000000-0000-0000-0000-0000000007b1', 't7-aaben', -1, '[{"profile_id":"t7","profile_sha256":"0000000000000000000000000000000000000000000000000000000000000000"}]',
        private.reimport_canonical_json_sha256('[{"profile_id":"t7","profile_sha256":"0000000000000000000000000000000000000000000000000000000000000000"}]'),
        gen_random_uuid()),
       ('00000000-0000-0000-0000-0000000007b2', 't7-lukket', -1, '[{"profile_id":"t7","profile_sha256":"0000000000000000000000000000000000000000000000000000000000000000"}]',
        private.reimport_canonical_json_sha256('[{"profile_id":"t7","profile_sha256":"0000000000000000000000000000000000000000000000000000000000000000"}]'),
        gen_random_uuid());
UPDATE private.creation_import SET vindue_lukket_at = clock_timestamp(), vindue_lukket_grund = 'test' WHERE import_key = 't7-lukket';
INSERT INTO private.creation_import_write(import_id, batch_id, seq, tabel, pk, op, klasse, egen) VALUES
  ('00000000-0000-0000-0000-0000000007b1', gen_random_uuid(), 1, 'estate', '{"id": -7304}', 'INSERT', 'skelet', true),
  ('00000000-0000-0000-0000-0000000007b2', gen_random_uuid(), 1, 'estate', '{"id": -7305}', 'INSERT', 'skelet', true);
INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('estate', -7306, 'estate', -7305, 'sammenlagt_i');
COMMIT;
-- I3: kun koord_kilde ændret (lat/lon/navn/type/parent/QID som i filen); kernen ville overskrive den.
UPDATE public.place SET koord_kilde = 'redaktoer' WHERE id = -7205;
SQL
q "$db" -f "$tmp/b.sql"
out=$(blok "$db") || { echo "$out" >&2; fail "B: kørslen fejlede"; }
har "$out" "KORT_SPOR2_DATABLOK skrevet=3 sprunget=4 klynger=7" "B: ventede skrevet=3 sprunget=4"
har "$out" "sted -7205: sted -7205 står ikke som i filen" "I3: et sted med ændret koord_kilde blev ikke sprunget over"
[ "$(sted "$db" -7205)" = "Ravnsby|-|-|-|-|redaktoer|-|-" ] || fail "I3: stedet blev skrevet: $(sted "$db" -7205)"
har "$out" "gods -7303: gods -7303: navn, slags eller sted_id står ikke som i filen" "(b) det omdøbte gods blev ikke sprunget over"
har "$out" "gods -7304: står på en 7b-skriveliste, hvis fortrydelsesvindue er åbent" "B: 7b-skrivelisten blev ikke respekteret"
har "$out" "gods -7306: et gods er lagt sammen i et andet (sammenlagt_i)" "B: sammenlagt_i blev ikke respekteret"
grep -q 'NOTICE:  KORT_SPOR2_SPRUNGET klynge' <<<"$out" || { echo "$out" >&2; fail "B: ingen NOTICE KORT_SPOR2_SPRUNGET"; }
for e in -7303 -7304 -7306; do [ "$(gs "$db" $e)" = - ] || fail "B: gods $e fik et godssted"; done
[ "$(sted "$db" -7203)" = "Tornekær|-|-7201|-|-|-|-|-" ] || fail "(b) det genbrugte sted blev skrevet: $(sted "$db" -7203)"
[ "$(a "$db" "SELECT count(*) FROM public.change_set WHERE summary IN ('kort-spor2: gods -7303','kort-spor2: gods -7304','kort-spor2: gods -7306')")" = 0 ] \
  || fail "B: en sprunget klynge fik et ændringssæt"
[ "$(a "$db" "SELECT count(*) FROM public.place WHERE navn IN ('Ukendtgård', 'Nørrevig')")" = 0 ] || fail "B: en sprunget klynge oprettede et sted"
[[ "$(gs "$db" -7305)" =~ ^[0-9]+$ ]] || fail "B: gods -7305 (lukket 7b-vindue) blev ikke skrevet"
[ "$(saet "$db")" = 3 ] || fail "B: $(saet "$db") sæt, ventede 3"
echo "B ok: omdøbt, åben 7b, sammenlagt_i og ændret koord_kilde sprunget over; lukket 7b skrevet"

# --- C: (c) senere henvisning → AFVIST, P står; divergens → sprunget; delvis -----------------------------------------
db="${name}_c"; ny "$db"
out=$(blok "$db") || { echo "$out" >&2; fail "C: kørslen fejlede"; }
har "$out" "$SLUT7" "C: kørslen"
P=$(gs "$db" -7301); G4=$(gs "$db" -7304)
q "$db" -c "INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype, sted_id) VALUES (-7401, 'place', -7202, 'navn', $P)"
q "$db" -c "UPDATE public.estate SET navn = 'Ukendtgård II' WHERE id = -7304"
out=$(fortryd "$db") || { echo "$out" >&2; fail "C: fortrydelsen fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=5 sprunget=2 delvis" "(c) ventede fortrudt=5 sprunget=2 delvis"
har "$out" "KORT_SPOR2_FORTRYD_AFVIST sæt" "(c) ingen KORT_SPOR2_FORTRYD_AFVIST"
har "$out" "sted $P har 1 henvisning(er) fra fact.sted_id uden for sættet" "(c) afvisningen nævner ikke faktummet"
har "$out" "KORT_SPOR2_FORTRYD_DIVERGENS sæt" "C: ingen KORT_SPOR2_FORTRYD_DIVERGENS"
har_ikke "$out" " fuld" "C: delvis fortrydelse kaldt fuld"
[ "$(sted "$db" "$P")" = "Lindholm|gods|-7201|56.5|9.5|wikidata|Q2100500|sikker" ] || fail "(c) P står ikke: $(sted "$db" "$P")"
[ "$(gs "$db" -7301)" = "$P" ] && [ "$(gs "$db" -7302)" = "$P" ] || fail "(c) godserne peger ikke længere på P"
[ "$(gs "$db" -7304)" = "$G4" ] || fail "C: det divergerende sæt blev fortrudt"
[ "$(gs "$db" -7303)" = - ] && [ "$(sted "$db" -7205)" = "Ravnsby|-|-|-|-|-|-|-" ] || fail "C: de øvrige blev ikke fortrudt"
q "$db" -c "DELETE FROM public.fact WHERE id = -7401"
out=$(fortryd "$db") || { echo "$out" >&2; fail "C: anden fortrydelse fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=1 sprunget=1 delvis" "C: anden fortrydelse (faktum fjernet) ventede fortrudt=1 sprunget=1"
[ "$(a "$db" "SELECT count(*) FROM public.place WHERE id = $P")" = 0 ] && [ "$(gs "$db" -7301)" = - ] || fail "C: P blev ikke fortrudt"
echo "C ok: afvist ved henvisning, divergens sprunget, delvis"

# --- E: krav 4 — et redaktørsæt efter DDL'en på et af filens godser ------------------------------------------------
db="${name}_e"; ny "$db"
{ echo "BEGIN;"; echo "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;"
  echo "SET LOCAL ROLE authenticated;"; echo "SELECT public.red_saet_estate(-7301, 'Lindholm Nord', 'gård') IS NOT NULL;"
  echo "COMMIT;"; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -f - >/dev/null
E0=$(aftryk "$db")
out=$(blok "$db") && { echo "$out" >&2; fail "E: kørslen gik igennem trods et sæt efter DDL'en"; }
har "$out" "ERROR:  KORT_SPOR2_ESTATE_SAET_EFTER_DDL: 1 hændelser" "E: ventede KORT_SPOR2_ESTATE_SAET_EFTER_DDL"
har "$out" "redigeret efter spor 2's DDL" "E (minor 5): teksten siger ikke, at et gods er redigeret efter DDL'en"
[ "$(saet "$db")" = 0 ] && [ "$(aftryk "$db")" = "$E0" ] || fail "E: noget blev skrevet"
echo "E ok: KORT_SPOR2_ESTATE_SAET_EFTER_DDL, intet skrevet"

# --- F: DDL'en mangler ----------------------------------------------------------------------------------------------
db="${name}_f"; ny "$db"
q "$db" -c "ALTER TABLE public.estate DROP COLUMN godssted_id CASCADE"
out=$(blok "$db") && { echo "$out" >&2; fail "F: kørslen gik igennem uden DDL'en"; }
har "$out" "ERROR:  KORT_SPOR2_DDL_MANGLER" "F: ventede KORT_SPOR2_DDL_MANGLER"
[ "$(saet "$db")" = 0 ] || fail "F: noget blev skrevet"
echo "F ok: KORT_SPOR2_DDL_MANGLER"

# --- S: strukturlåsen (steder fase 3) — en datablok i det gamle format (uden advisory-låsene før LOCK TABLE) ----------
# Den gemte, pensionerede datablok fra prod har ikke låsene. På en ikke-anvendt klynge kalder den hjælperne uden
# strukturlåsen → STEDER_STRUKTUR_MANGLER, intet skrevet; på en base, hvor alle klynger allerede er anvendt, springes de
# over (ingen hjælperkald), så genkørslen fejler ikke — derfor ingen garanti for fejl ved genkørsel (database-current-state).
awk '/^-- STRUKTURLAAS: /{s=1} !s{print} /^-- STRUKTURLAAS slut$/{s=0}' "$tmp/blok.sql" > "$tmp/blok-gammel.sql"
grep -q 'steder_struktur_laas' "$tmp/blok.sql" || fail "S: den nye datablok tager ikke strukturlåsen"
! grep -q 'steder_struktur_laas\|daa-fortryd-slet' "$tmp/blok-gammel.sql" || fail "S: det gamle format har stadig låsene"
[ "$(($(wc -l < "$tmp/blok.sql") - $(wc -l < "$tmp/blok-gammel.sql")))" -ge 5 ] || fail "S: intet blev fjernet fra datablokken"
[ "$(grep -c '^-- KLYNGE ' "$tmp/blok-gammel.sql")" = 7 ] || fail "S: det gamle format mistede klynger"
db="${name}_s"; ny "$db"
S0=$(aftryk "$db")
out=$(koer "$db" -1 -f "$tmp/blok-gammel.sql") && { echo "$out" >&2; fail "S: det gamle format gik igennem på ikke-anvendte klynger"; }
har "$out" "ERROR:  STEDER_STRUKTUR_MANGLER" "S: ventede STEDER_STRUKTUR_MANGLER"
[ "$(saet "$db")" = 0 ] && [ "$(aftryk "$db")" = "$S0" ] || fail "S: noget blev skrevet"
out=$(blok "$db") || { echo "$out" >&2; fail "S: den nye datablok fejlede"; }
har "$out" "KORT_SPOR2_DATABLOK skrevet=7 sprunget=0 klynger=7" "S: den nye datablok skrev ikke alle syv"
S1=$(aftryk "$db")
out=$(koer "$db" -1 -f "$tmp/blok-gammel.sql") || { echo "$out" >&2; fail "S: det gamle format fejlede på anvendte klynger"; }
har "$out" "KORT_SPOR2_DATABLOK skrevet=0 sprunget=7 klynger=7" "S: det gamle format sprang ikke de anvendte klynger over"
[ "$(saet "$db")" = 7 ] && [ "$(aftryk "$db")" = "$S1" ] || fail "S: det gamle format skrev noget på anvendte klynger"
echo "S ok: gammelt format → STEDER_STRUKTUR_MANGLER på ikke-anvendte klynger, sprunget=7 på anvendte"

# --- G: fortryd afvises, mens en anden session har et aktivt ændringssæt ----------------------------------------------
db="${name}_g"; ny "$db"
out=$(blok "$db") || { echo "$out" >&2; fail "G: kørslen fejlede"; }
har "$out" "$SLUT7" "G: kørslen"
G_A=$(aftryk "$db")
{ echo "BEGIN;"; echo "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;"
  echo "SELECT public.begin_change_set('t7_aktiv', 'aktiv redaktør (test)') IS NOT NULL;"
  echo "SELECT pg_sleep(8);"; echo "ROLLBACK;"; } | env -u PGOPTIONS psql -X -q -At -d "$db" -f - >/dev/null 2>&1 &
bg=$!
for _ in $(seq 1 100); do
  [ "$(a "$db" "SELECT count(*) FROM pg_locks l WHERE l.relation = 'public.change_set'::regclass
        AND l.mode = 'RowExclusiveLock' AND l.granted AND l.pid <> pg_backend_pid()")" -gt 0 ] && break
  sleep 0.1
done
out=$(fortryd "$db") && { echo "$out" >&2; kill "$bg" 2>/dev/null || true; fail "G: fortrydelsen gik igennem med en aktiv redaktør"; }
har "$out" "ERROR:  KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER" "G: ventede KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER"
[ "$(ufortrudte "$db")" = 7 ] && [ "$(aftryk "$db")" = "$G_A" ] || fail "G: noget blev fortrudt"
wait "$bg" || true
out=$(fortryd "$db") || { echo "$out" >&2; fail "G: fortrydelsen efter redaktøren fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=7 sprunget=0 fuld" "G: fortrydelsen efter redaktøren"
echo "G ok: KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER, bagefter fuld"

# --- H: et indsat steds id mangler i hændelsen → afvist ----------------------------------------------------------
db="${name}_h"; ny "$db"
{ echo "BEGIN;"; echo "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;"
  echo "SELECT public.begin_change_set('kort_spor2', 'kort-spor2: sted -7999', 'place', -7999) IS NOT NULL;"
  echo "INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter)
        VALUES (current_setting('app.change_set_id')::bigint, 1, 'place', '{}', 'INSERT', NULL, '{}');"
  echo "COMMIT;"; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -f - >/dev/null
# Minor 1: et sæt, som red_fortryd_change_set afviser af en anden grund (her en hændelse på en ukendt tabel), springes
# over og listes med SQLSTATE; det afbryder ikke fortrydelsen af de øvrige.
{ echo "BEGIN;"; echo "SELECT set_config('request.jwt.claim.sub', '$RED_UID', true) IS NOT NULL;"
  echo "SELECT public.begin_change_set('kort_spor2', 'kort-spor2: sted -7998', 'place', -7998) IS NOT NULL;"
  echo "INSERT INTO public.change_event(change_set_id, seq, tabel, row_pk, op, foer, efter)
        VALUES (current_setting('app.change_set_id')::bigint, 1, 'kort_spor2_findes_ikke', '{\"id\": 1}', 'UPDATE', '{}', '{}');"
  echo "COMMIT;"; } | env -u PGOPTIONS psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -f - >/dev/null
out=$(fortryd_proeve "$db") || { echo "$out" >&2; fail "H: fortryd-prøven fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD_AFVIST sæt" "H: ventede KORT_SPOR2_FORTRYD_AFVIST"
har "$out" "et indsat steds id mangler i hændelsen" "H: afvisningen nævner ikke det manglende id"
grep -qE "^KORT_SPOR2_FORTRYD_FEJL sæt [0-9]+: [0-9A-Z]{5} " <<<"$out" || { echo "$out" >&2; fail "H (minor 1): ingen KORT_SPOR2_FORTRYD_FEJL med SQLSTATE"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=0 sprunget=2 delvis" "H: ventede fortrudt=0 sprunget=2 delvis"
echo "H ok: manglende sted-id afvist; et sæt, fortryd afviser, listet uden at afbryde"

# --- T: uden transaktion og uden standard_conforming_strings --------------------------------------------------------
db="${name}_t"; ny "$db"
T0=$(aftryk "$db")
out=$(koer "$db" -f "$tmp/blok.sql") && { echo "$out" >&2; fail "T: datablokken kørte uden transaktion"; }
har "$out" "ERROR:  KORT_SPOR2_IKKE_EN_TRANSAKTION" "T: datablokken uden -1 gav ikke KORT_SPOR2_IKKE_EN_TRANSAKTION"
[ "$(saet "$db")" = 0 ] && [ "$(aftryk "$db")" = "$T0" ] || fail "T: datablokken uden transaktion skrev noget"
out=$(blok "$db" -c "SET standard_conforming_strings = off") && { echo "$out" >&2; fail "T: datablokken kørte med standard_conforming_strings = off"; }
har "$out" "ERROR:  KORT_SPOR2_STANDARD_STRINGS" "T (minor 7): ventede KORT_SPOR2_STANDARD_STRINGS"
[ "$(saet "$db")" = 0 ] || fail "T: noget blev skrevet med standard_conforming_strings = off"
out=$(blok "$db") || { echo "$out" >&2; fail "T: kørslen fejlede"; }
har "$out" "$SLUT7" "T: kørslen"
out=$(koer "$db" -f "$FORTRYD") && { echo "$out" >&2; fail "T: fortrydelsen kørte uden transaktion"; }
har "$out" "ERROR:  KORT_SPOR2_IKKE_EN_TRANSAKTION" "T: fortrydelsen uden -1 gav ikke KORT_SPOR2_IKKE_EN_TRANSAKTION"
[ "$(ufortrudte "$db")" = 7 ] || fail "T: fortrydelsen uden transaktion fortrød noget"
echo "T ok: KORT_SPOR2_IKKE_EN_TRANSAKTION (datablok og fortryd), KORT_SPOR2_STANDARD_STRINGS"

# --- L: lånte punkter (qid_rolle = laant): QID'et skrives ALDRIG i place.wikidata_qid, kun i sættets beskrivelse -----------
# Et lånt sted og et lånt gods (to godser med samme lånte QID, som matcheren kan give) + et identitets-sted som kontrol.
mkdir -p "$tmp/inl"
python3 -I - "$tmp/inl" <<'PY'
import hashlib, json, sys
from pathlib import Path
d = Path(sys.argv[1])
def fs(navn):
    return {"navn": navn, "lat": None, "lon": None, "type": None, "parent_id": None, "koord_kilde": None,
            "koord_sikkerhed": None, "wikidata_qid": None}
def gods(i, navn, gruppe):
    return {"art": "gods", "id": i, "navn": navn, "niveau": 2, "sikkerhed": "omtrentlig", "qid": "Q2100511",
            "qid_rolle": "laant", "lat": 56.8, "lon": 9.8, "type": "gods",
            "godshandling": {"estate_ids": gruppe, "genbrug_place_id": None, "parent_id": -7202},
            "foer": {"navn": navn, "slags": "gård", "sted_id": -7202, "godssted_id": None}, "kandidater": []}
def sted(i, navn, qid, rolle, sik):
    return {"art": "sted", "id": i, "navn": navn, "niveau": 2 if rolle == "laant" else 1, "sikkerhed": sik, "qid": qid,
            "qid_rolle": rolle, "lat": 55.6, "lon": 10.6, "type": None, "godshandling": None, "foer": fs(navn),
            "kandidater": []}
rows = [gods(-7311, "Lånegård", [-7311]), gods(-7312, "Lånegård Sønder", [-7312]),
        sted(-7211, "Låneby", "Q2100510", "laant", "omtrentlig"),
        sted(-7212, "Egenby", "Q2100512", "identitet", "sikker")]
tekst = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows)
(d / "match-godkendt.jsonl").write_text(tekst, encoding="utf-8")
sha = hashlib.sha256(tekst.encode("utf-8")).hexdigest()
(d / "match-godkendt.jsonl.sha256").write_text(f"{sha}  match-godkendt.jsonl\n", encoding="utf-8")
(d / "match-godkendt.jsonl.godkendt.json").write_text(json.dumps(
    {"godkendt": True, "stop": False, "input_sha256": "a" * 64, "html_sha256": "b" * 64, "svar_sha256": "c" * 64,
     "output_sha256": sha, "afvist_identitet": {}, "antal": {}}), encoding="utf-8")
alle = [{"id": i, "navn": n, "type": None, "parent_id": None, "lat": None, "lon": None}
        for i, n in [(-7202, "Lindeby"), (-7211, "Låneby"), (-7212, "Egenby")]]
(d / "alle_steder.json").write_text(json.dumps(alle, ensure_ascii=False), encoding="utf-8")
PY
out=$(python3 -I "$RUNBOOK" "$tmp/inl/match-godkendt.jsonl" "$tmp/blok_l.sql") || { echo "$out" >&2; fail "L: runbook.py fejlede"; }
db="${name}_l"; ny "$db"
q "$db" -c "INSERT INTO public.place(id, navn) VALUES (-7211, 'Låneby'), (-7212, 'Egenby');
  INSERT INTO public.estate(id, navn, slags, sted_id) VALUES (-7311, 'Lånegård', 'gård', -7202), (-7312, 'Lånegård Sønder', 'gård', -7202)"
L0=$(aftryk "$db")
out=$(koer "$db" -1 -f "$tmp/blok_l.sql") || { echo "$out" >&2; fail "L: kørslen fejlede"; }
har "$out" "KORT_SPOR2_DATABLOK skrevet=4 sprunget=0 klynger=4" "L: kørslen nåede ikke 4 klynger"
# Det lånte sted: koordinat og omtrentlig, men INGEN QID i kolonnen; QID'et står i sættets beskrivelse.
[ "$(sted "$db" -7211)" = "Låneby|-|-|55.6|10.6|wikidata|-|omtrentlig" ] || fail "L: det lånte sted: $(sted "$db" -7211)"
[ "$(a "$db" "SELECT count(*) FROM public.change_set WHERE operation = 'kort_spor2'
      AND summary = 'kort-spor2: sted -7211 · punkt lånt fra Q2100510'")" = 1 ] || fail "L: sættets beskrivelse nævner ikke det lånte QID"
# Identitetsstedet (kontrol) skriver sit QID og har ingen »lånt«-tekst.
[ "$(sted "$db" -7212)" = "Egenby|-|-|55.6|10.6|wikidata|Q2100512|sikker" ] || fail "L: identitetsstedet: $(sted "$db" -7212)"
[ "$(a "$db" "SELECT count(*) FROM public.change_set WHERE operation = 'kort_spor2' AND summary = 'kort-spor2: sted -7212'")" = 1 ] \
  || fail "L: identitetsstedets sæt har en lånt-tekst"
# Det lånte gods: to godser med samme lånte QID får hver sit godssted (R1 grupperer kun identitet), ingen QID i kolonnen.
GL1=$(gs "$db" -7311); GL2=$(gs "$db" -7312)
[[ "$GL1" =~ ^[0-9]+$ ]] && [[ "$GL2" =~ ^[0-9]+$ ]] && [ "$GL1" != "$GL2" ] || fail "L: de to lånte godser deler godssted ($GL1/$GL2)"
for g in "$GL1" "$GL2"; do
  [ "$(a "$db" "SELECT p.type || '|' || p.lat || '|' || p.lon || '|' || coalesce(p.wikidata_qid, '-') || '|' || p.koord_sikkerhed
      FROM public.place p WHERE p.id = $g")" = "gods|56.8|9.8|-|omtrentlig" ] || fail "L: det lånte godssted $g: $(sted "$db" "$g")"
done
[ "$(a "$db" "SELECT count(*) FROM public.place WHERE wikidata_qid IN ('Q2100510', 'Q2100511')")" = 0 ] \
  || fail "L: et lånt QID blev skrevet i place.wikidata_qid"
[ "$(a "$db" "SELECT count(*) FROM public.change_set WHERE operation = 'kort_spor2' AND summary LIKE '% · punkt lånt fra Q2100511'")" = 2 ] \
  || fail "L: de lånte godsers sæt nævner ikke det lånte QID"
unit "$db" "L efter kørslen"
# Fortryd: alt tilbage som før kørslen (ingen QID at rydde, koordinaten og de nye godssteder væk).
out=$(fortryd "$db") || { echo "$out" >&2; fail "L: fortrydelsen fejlede"; }
har "$out" "KORT_SPOR2_FORTRYD fortrudt=4 sprunget=0 fuld" "L: fortrydelsen var ikke fuld"
[ "$(aftryk "$db")" = "$L0" ] || fail "L: steder og godser er ikke som før kørslen"
unit "$db" "L efter fortrydelsen"
echo "L ok: lånte punkter uden QID i kolonnen, QID i beskrivelsen, fortrudt fuldt"

for d in "${oprettet[@]}"; do dropdb "$d"; done
echo "OK test-kort-spor2-datablok"
