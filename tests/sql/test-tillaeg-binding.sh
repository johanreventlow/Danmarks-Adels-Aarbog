#!/usr/bin/env bash
# Blokken tillaeg-binding (#883) på en frisk base. Brug fra repo-roden på en lokal, disponibel PostgreSQL-server:
#   bash tests/sql/test-tillaeg-binding.sh <databasenavn>
# 1) Prøven er grøn på en frisk base af schema.sql, og tilbagerulningen nægter, når tillægskernen findes. Resten køres på <databasenavn>_uden_kerne,
#    som er skemaet lige før kernen (UDEN_KERNE). 2) Tilbagerulningen (docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql) fjerner alt, kan køres igen, og så er prøven og verify-enheden røde. 3) Blokken fra db-migrations.sql giver den friske bases katalog og regler tilbage; anden kørsel
#    låser intet. 4) Tilbagerulningen nægter, når en binding bruger en af reglerne, og når en senere blok har ændret noget. 5) Uden transaktion
#    ændrer den intet.
# Baserne bevares til inspektion.
set -euo pipefail
name=${1:?databasenavn}
fail() { echo "TILLAEG_BINDING_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]{0,44}$ ]] || fail "ugyldigt databasenavn: $name"
D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "kør fra repo-roden"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fortryd=docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql
UDEN_KERNE=bdf2e260a71126fb5d58a90a9d74b1ccc6a523f3     # SQL'en i prod efter tillaeg-binding (27/12, §129), før blokken tillaeg-kerne
q() { psql -X -q -v ON_ERROR_STOP=1 -d "$name" "$@"; }
udsnit() {  # <fil> <startlinje> <slutlinje> <til>
  awk -v a="$2" -v b="$3" '$0 == a {p=1} p {print} $0 == b {p=0}' "$1" > "$4"; [ -s "$4" ] && grep -qxF -- "$3" "$4" || fail "$2 mangler i $1"
}
udsnit db-migrations.sql '-- BEGIN tillaeg-binding' '-- END tillaeg-binding' "$tmp/blok.sql"
udsnit db-verify.sql '-- BEGIN-VERIFY tillaeg-binding' '-- END-VERIFY tillaeg-binding' "$tmp/enhed.sql"
groen() { q -f "$tmp/enhed.sql" > "$tmp/enhed.log" 2>&1 || { tail -3 "$tmp/enhed.log" >&2; fail "verify-enheden er rød $1"; }; }
proeve() { q -f tests/sql/test-tillaeg-binding.sql > "$tmp/proeve.log" 2>&1 && grep -qx 'OK tillaeg-binding (6)' "$tmp/proeve.log" || { tail -8 "$tmp/proeve.log" >&2; fail "prøven er rød $1"; }; }
roed() {  # <hvad> <kode> <argumenter til q>: skal fejle netop sådan
  local out
  if out=$(q "${@:3}" 2>&1); then fail "$1 gik igennem"; fi
  grep -qF "$2" <<<"$out" || { tail -5 <<<"$out" >&2; fail "$1 fejlede af en anden grund"; }
}
katalog() {
  q -At -f tests/sql/inspect-catalog-parity.sql > "$tmp/$1.kat"
  q -At -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule r ORDER BY rule_key" \
    -c "SELECT to_jsonb(r)-'created_at' FROM private.interpretation_promotion_rule_line r ORDER BY rule_key" \
    -c "SELECT tgrelid::regclass||' '||tgname||' '||tgenabled::text FROM pg_trigger WHERE NOT tgisinternal ORDER BY 1" > "$tmp/$1.raekker"
}
ens() { bash tests/sql/check-catalog-parity.sh "$tmp/$1.kat" "$tmp/$2.kat" > /dev/null && diff "$tmp/$1.raekker" "$tmp/$2.raekker" >&2 || fail "$3"; }
# De låse, der spærrer for læsere eller skrivere, som en fil efterlader på eksisterende tabeller.
laase() {
  q -At -c BEGIN -f "$1" -c "SELECT DISTINCT c.oid::regclass || ' ' || l.mode FROM pg_locks l JOIN pg_class c ON c.oid = l.relation
     WHERE l.pid = pg_backend_pid() AND l.granted AND c.relkind IN ('r', 'p', 'v', 'm') AND l.mode NOT IN ('AccessShareLock', 'RowExclusiveLock', 'RowShareLock')
       AND c.relnamespace IN ('public'::regnamespace, 'private'::regnamespace) ORDER BY 1" -c ROLLBACK
}

createdb "$name"
# Biografikontrakten skal være version 2, som i prod: læserens binding prøves gennem en udgivet biografi.
q -f tests/sql/evidence-promotion-bootstrap.sql -f schema.sql -f db-rls.sql \
  -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "basen kunne ikke bygges"; }
groen "på en frisk base"; proeve "på en frisk base"
roed "tilbagerulning oven på tillægskernen" TB_FORTRYD_KERNE -1 -f "$fortryd"
echo "OK 1 prøven er grøn på en frisk base, og tilbagerulningen nægter under tillægskernen"

# Resten prøves på basen, før tillægskernen kom til: tilbagerulningen kan kun køres dér.
name="${name}_uden_kerne"
for fil in schema.sql db-rls.sql; do git show "$UDEN_KERNE:$fil" > "$tmp/uden-$fil" || fail "$fil mangler ved $UDEN_KERNE"; done
createdb "$name"
q -f tests/sql/evidence-promotion-bootstrap.sql -f "$tmp/uden-schema.sql" -f "$tmp/uden-db-rls.sql" \
  -c BEGIN -f tests/sql/reimport-writer-v2-bootstrap.sql -c COMMIT > "$tmp/byg.log" 2>&1 || { tail -5 "$tmp/byg.log" >&2; fail "basen uden tillægskernen kunne ikke bygges"; }
groen "uden tillægskernen"; proeve "uden tillægskernen"; katalog frisk

q -1 -f "$fortryd"; katalog uden
if bash tests/sql/check-catalog-parity.sh "$tmp/frisk.kat" "$tmp/uden.kat" > /dev/null 2>&1; then fail "tilbagerulningen ændrede intet"; fi
q -1 -f "$fortryd"; katalog uden2; ens uden uden2 "tilbagerulningen kan ikke køres igen"
[ "$(q -At -c "SELECT count(*) FROM private.interpretation_promotion_rule WHERE rule_key ~ '^(person-occupation|event-)' OR rule_mode = 'family_event'")" = 0 ] || fail "reglerne er ikke fjernet"
roed "prøven uden blokken" 'violates check constraint "interpretation_promotion_rule_mode_check"' -f tests/sql/test-tillaeg-binding.sql
roed "verify-enheden uden blokken" 'VERIFY_FAILED: tillaeg-binding' -f "$tmp/enhed.sql"
roed "den gamle append-only-regel" EVIDENCE_APPEND_ONLY -c "DELETE FROM private.interpretation_promotion_rule WHERE rule_key = 'person-name-v1'"
echo "OK 2 tilbagerulningen fjerner blokken og kan køres igen"

[ "$(laase "$tmp/blok.sql")" = "private.interpretation_promotion_rule AccessExclusiveLock" ] || fail "blokken låser mere end reglernes tabel"
q -1 -f "$tmp/blok.sql"; katalog blok; ens frisk blok "blokken giver et andet katalog end den friske base"
[ -z "$(laase "$tmp/blok.sql")" ] || fail "anden kørsel låser en tabel"
q -1 -f "$tmp/blok.sql"; katalog blok2; ens blok blok2 "anden kørsel ændrer noget"
groen "efter blokken"; proeve "efter blokken"
echo "OK 3 blokken giver den friske base tilbage, låser kun reglernes tabel første gang og intet anden gang"

roed "tilbagerulning efter en ny regelversion" TB_FORTRYD_DRIFT -c BEGIN \
  -c "SELECT private.add_interpretation_promotion_rule_version('event-marriage-v1','event.marriage','event','assertion','vielse','date_span',true,false,false,'retired','family_event')" -f "$fortryd"
roed "tilbagerulning efter en senere krop" TB_FORTRYD_DRIFT -c BEGIN \
  -c "CREATE OR REPLACE FUNCTION private.date_span_matches(p_interpretation_value jsonb, p_vaerdi_tekst text, p_date_raw text) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false'" -f "$fortryd"
roed "tilbagerulning under tillægskernen" TB_FORTRYD_KERNE -c BEGIN -c "CREATE TABLE private.tillaeg_udgivelse(id bigint)" -f "$fortryd"
roed "tilbagerulning med en binding" TB_FORTRYD_BRUGT -c BEGIN -c "SET LOCAL session_replication_role = replica" \
  -c "INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
      VALUES (gen_random_uuid(),'event-marriage-v1',1,'assertion',-1,'{\"proeve\":1}',gen_random_uuid(),'proeve')" -f "$fortryd"
katalog slut; ens blok slut "en afvist tilbagerulning ændrede noget"
echo "OK 4 tilbagerulningen nægter, når blokken er i brug eller ændret"

# 5) Filen køres, som en operatør kunne skrive kommandoen: uden -1 og uden ON_ERROR_STOP. Intet må ændres, hverken funktionskroppe eller andet.
aftryk() {
  katalog_i="$1"
  { psql -X -q -At -v ON_ERROR_STOP=1 -d "$katalog_i" -c "SELECT p.oid::regprocedure||' '||md5(p.prosrc) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
       WHERE n.nspname IN ('public','private') ORDER BY 1" -c "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='private.interpretation_promotion_rule'::regclass ORDER BY 1" \
      -c "SELECT to_jsonb(r)::text FROM private.interpretation_promotion_rule r ORDER BY rule_key,rule_version" \
      -c "SELECT tgrelid::regclass||' '||tgname||' '||tgenabled::text FROM pg_trigger WHERE NOT tgisinternal ORDER BY 1"; } | shasum -a 256
}
urort() {  # <base> <kode> <hvad> <psql-argumenter>
  local foer efter out
  foer=$(aftryk "$1")
  out=$(psql -X -d "$1" "${@:4}" -f "$fortryd" 2>&1) || true
  efter=$(aftryk "$1")
  [ "$foer" = "$efter" ] || fail "$3 ændrede databasen"
  grep -qF "$2" <<<"$out" || { tail -5 <<<"$out" >&2; fail "$3 gav ikke $2"; }
}
urort "$name" TB_FORTRYD_TRANSAKTION "en ubrugt blok, filen uden transaktion"
urort "$name" TB_FORTRYD_TRANSAKTION "en ubrugt blok, ON_ERROR_STOP uden transaktion" -v ON_ERROR_STOP=1
brugt="${name}_brugt"
createdb -T "$name" "$brugt"
psql -X -q -v ON_ERROR_STOP=1 -d "$brugt" -c "SET session_replication_role = replica" \
  -c "INSERT INTO private.interpretation_promotion(interpretation_id,rule_key,rule_version,target_type,target_id,evidence,promoted_by,promoted_by_name)
      VALUES (gen_random_uuid(),'event-marriage-v1',1,'assertion',-1,'{\"proeve\":1}',gen_random_uuid(),'proeve')"
urort "$brugt" TB_FORTRYD_TRANSAKTION "en brugt regel, psql -f alene"
urort "$brugt" TB_FORTRYD_TRANSAKTION "en brugt regel, ON_ERROR_STOP uden -1" -v ON_ERROR_STOP=1
urort "$brugt" TB_FORTRYD_BRUGT "en brugt regel, psql -1 -f" -1
echo "OK 5 tilbagerulningen ændrer intet uden transaktion eller med en regel i brug, uanset hvordan filen køres"
echo "OK test-tillaeg-binding"
