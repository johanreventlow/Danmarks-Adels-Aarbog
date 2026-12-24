#!/usr/bin/env bash
# Kør ci_lokalt.py i en Claude Code-cloudsession: tools/ci-lokalt/i-skyen.sh [samme argumenter, undtagen --ref og --typecheck]
# Sessionen kører som root, og PostgreSQL nægter at starte som root. Derfor køres scriptet som brugeren `ci`.
# PostgreSQL 17, R, zsh, xxd og en_US.UTF-8 installeres af cloud-miljøets setup-script i /opt/mm.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
[ "$(id -u)" = 0 ] || { echo "i-skyen.sh: kun til cloud-containeren (root); brug ci_lokalt.py direkte" >&2; exit 2; }
[ -x /opt/mm/envs/daa/bin/initdb ] || { echo "i-skyen.sh: /opt/mm mangler — kør sessionen i projektets cloud-miljø" >&2; exit 2; }

id ci >/dev/null 2>&1 || useradd -m ci
install -m 644 "$SSL_CERT_FILE" /home/ci/ca.crt  # originalen ligger i /root, som ci ikke kan læse
som_ci=(runuser -u ci -- env HOME=/home/ci USER=ci LOGNAME=ci
  PATH="/opt/mm/envs/daa/bin:$PATH" SSL_CERT_FILE=/home/ci/ca.crt NODE_EXTRA_CA_CERTS=/home/ci/ca.crt PIP_CERT=/home/ci/ca.crt)
"${som_ci[@]}" git config --global --replace-all safe.directory '*'

sha=$(git stash create)  # arbejdstræets sporede ændringer, som ci_lokalt.py selv gør det
exec "${som_ci[@]}" python3 tools/ci-lokalt/ci_lokalt.py --ref "${sha:-$(git rev-parse HEAD)}" "$@"
