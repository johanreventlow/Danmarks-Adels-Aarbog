#!/bin/zsh -f
# Indgang til sikkerhedskopien: kopi | status | godkend <navn> | udpak <navn> <mappe> | kraev-frisk |
# installer | afinstaller (se cli.py).
set -euo pipefail
umask 077

python=/opt/homebrew/bin/python3  # macOS' egen er for gammel
if ! "$python" -I -B -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
  print -u2 "STOP PYTHON: $python skal findes og være version 3.11 eller nyere"
  exit 1  # startet af launchd: vagten i plisten viser en dialog
fi
# Er udgaven skadet, skrives kun fejltypen: et Python-spor rummer stier, og loggen må ikke.
# cli.py slutter altid selv med en slutkode. Gør den ikke det, er den tom eller afkortet, og så er intet kørt.
exec "$python" -I -B -c '
import runpy, sys
sys.argv = sys.argv[1:]
try:
    runpy.run_path(sys.argv[0], run_name="__main__")
except Exception as e:
    sys.exit(f"STOP SKADET: {type(e).__name__}")
sys.exit("STOP SKADET: cli.py er ikke hel")
' "${0:A:h}/cli.py" "$@"
