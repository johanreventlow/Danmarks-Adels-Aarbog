#!/usr/bin/env bash
# #423 punkt 13: prøver hele forløbet inkl. prod-scriptet koer.zsh på syntetiske engangsbaser over den lokale socket.
# Baserne hedder plc423_proev* og slettes igen. Brug: bash tools/placering-423/proev-lokalt.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
unset PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE PGSERVICE PGSERVICEFILE PGHOSTADDR PGOPTIONS
ryd() { for d in $(psql -X -At -d postgres -c "SELECT datname FROM pg_database WHERE datname='plc423_proev' OR datname LIKE 'plc423\_proev\_%'"); do
  dropdb "$d"; done; }
trap ryd EXIT
bash tests/sql/test-423-placering.sh plc423_proev med-script
