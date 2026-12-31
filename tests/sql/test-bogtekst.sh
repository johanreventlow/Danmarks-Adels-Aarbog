#!/usr/bin/env bash
# Sletning af bogens tekst (#883): testharness (skabelon, fixtur og testgrupper).
#
# Brug:  bash tests/sql/test-bogtekst.sh <præfiks> [<gruppe> …]
#   præfiks   navn på engangsbaserne: <præfiks>_tmpl (skabelon) og én kopi pr. testgruppe, <præfiks>_<gruppe>.
#             Scriptet nægter at køre, hvis en base med præfikset allerede findes.
#   gruppe    register | daek | vaern | genkoersel | redaktion | plan | slet | review | aldrig_stille |
#             stykker | kildetekst | laesere; uden grupper køres alle.
#
# Skabelonen bygges som tests/sql/test-person-purge.sh: evidence-promotion-bootstrap.sql + schema.sql + db-rls.sql, så
# kontrakt v2 (reimport-writer-v2-bootstrap.sql) og til sidst tests/sql/fixtures/bogtekst.sql. Hver testgruppe får sin egen
# kopi (createdb -T), så en gruppe kan COMMIT'e i sin kopi (udskudte triggere kører ikke ved ROLLBACK).
#
# BOGTEKST_BASE=<base>: skabelonen er en kopi af den base (uden fixtur) i stedet for en frisk; så prøves en opgraderet base
# (test-bogtekst-upgrade.sh). Basen selv røres ikke.
#
# Baserne BEHOLDES som standard. BOGTEKST_DROP_DBS=1 sletter de baser, scriptet selv har oprettet i denne kørsel (og kun dem).
# Output: kun tal, id'er, tabel- og kolonnenavne og fejlkoder (ingen rækkeindhold).
set -uo pipefail
cd "$(dirname "$0")/../.."
PFX=${1:?brug: test-bogtekst.sh <præfiks> [<gruppe> …]}
shift
ALLE="register daek vaern genkoersel redaktion plan slet review aldrig_stille stykker kildetekst laesere"
GRUPPER=${*:-$ALLE}
[[ $PFX =~ ^[a-z][a-z0-9_]{0,40}$ ]] || { echo "BOGTEKST_FEJL: ugyldigt præfiks '$PFX'" >&2; exit 1; }
for g in $GRUPPER; do
  case " $ALLE " in *" $g "*) ;; *) echo "BOGTEKST_FEJL: ukendt gruppe '$g' (kendte: $ALLE)" >&2; exit 1;; esac
done
TMPL="${PFX}_tmpl"
LOG=$(mktemp -d)/build.log
CREATED=""

cleanup() {
  local rc=$?
  if [ "${BOGTEKST_DROP_DBS:-0}" = 1 ]; then
    for db in $CREATED; do dropdb "$db" >/dev/null 2>&1 || true; done
  elif [ -n "$CREATED" ]; then
    echo "beholdt:$CREATED"
  fi
  exit $rc
}
trap cleanup EXIT

die() { echo "BOGTEKST_FEJL: $*" >&2; exit 1; }
q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" >/dev/null 2>>"$LOG" \
        || { grep -v NOTICE "$LOG" | tail -8 >&2; return 1; }; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }

# Præfikset må ikke være i brug (så scriptet aldrig bygger oven på eller kopierer en fremmed base).
[ -z "$(a postgres "SELECT 1 FROM pg_database WHERE datname='$TMPL' OR datname LIKE '$(printf '%s' "$PFX" | sed 's/_/\\_/g')\_%' LIMIT 1")" ] \
  || die "en base med præfikset $PFX findes allerede; vælg et andet præfiks"

# ---------------------------------------------------------------------------------------------------------------------
# Skabelonen.
if [ -n "${BOGTEKST_BASE:-}" ]; then
  createdb -T "$BOGTEKST_BASE" "$TMPL" || die "createdb $TMPL af $BOGTEKST_BASE"; CREATED="$CREATED $TMPL"
else
  createdb "$TMPL" || die "createdb $TMPL"; CREATED="$CREATED $TMPL"
  for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do
    q "$TMPL" -f "$f" || die "byg $f"
  done
fi
# Registret skal findes, før den store fixtur bygges: en manglende funktion skal ses straks.
[ "$(a "$TMPL" 'SELECT count(*)>0 FROM private.bogtekst_steder()')" = t ] || die "registret private.bogtekst_steder() mangler eller er tomt"
q "$TMPL" -c 'BEGIN' -f tests/sql/reimport-writer-v2-bootstrap.sql -c 'COMMIT' || die "byg kontrakt v2"
q "$TMPL" -f tests/sql/fixtures/bogtekst.sql || die "byg tests/sql/fixtures/bogtekst.sql"
echo "fixtur: $(a "$TMPL" "SELECT string_agg(navn,' ' ORDER BY nr) FROM bogtekst_test.trin")"
# createdb -T kræver, at ingen er forbundet til skabelonen.
a postgres "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='$TMPL' AND pid<>pg_backend_pid()" >/dev/null

# ---------------------------------------------------------------------------------------------------------------------
# SQL-testgrupperne i tests/sql/test-bogtekst.sql, hver i sin egen kopi af skabelonen.
for g in $GRUPPER; do
  DB="${PFX}_$g"
  createdb -T "$TMPL" "$DB" || die "createdb $DB"; CREATED="$CREATED $DB"
  ud=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$DB" -v gruppe="$g" -f tests/sql/test-bogtekst.sql 2>&1)
  rc=$?
  printf '%s\n' "$ud" | grep -v NOTICE
  [ "$rc" = 0 ] || die "testgruppen $g fejlede"
done
echo BOGTEKST_OK
