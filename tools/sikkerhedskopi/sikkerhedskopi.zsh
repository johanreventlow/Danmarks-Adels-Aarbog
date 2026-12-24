#!/bin/zsh
# Indgang til sikkerhedskopien: kopi | status | godkend <navn> | udpak <navn> <mappe> | kraev-frisk |
# installer | afinstaller (se cli.py).
set -euo pipefail
umask 077

python=/opt/homebrew/bin/python3  # macOS' egen er for gammel
if ! "$python" -I -B -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
  print -u2 "STOP PYTHON: $python skal findes og være version 3.11 eller nyere"
  if [[ ${1:-} == (ugentlig|tjek) ]]; then  # startet af launchd: uden Python er der ingen anden til at sige til
    besked='display dialog "Sikkerhedskopien kan ikke køre: Python mangler. Kør: brew install python" with title "Sikkerhedskopi" buttons {"OK"} with icon caution giving up after 12600'
    if [[ -n ${SIKKERHEDSKOPI_TEST+x} ]]; then print "BEMÆRK DIALOG: Python mangler"; else /usr/bin/osascript -e "$besked"; fi
  fi
  exit 1
fi
exec "$python" -I -B "${0:A:h}/cli.py" "$@"
