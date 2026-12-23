#!/bin/zsh
# Indgang til sikkerhedskopien: kopi | status | godkend <navn> | udpak <navn> <mappe> | kraev-frisk (se cli.py).
set -euo pipefail
umask 077

python=/opt/homebrew/bin/python3  # macOS' egen er for gammel
if ! "$python" -I -B -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
  print -u2 "STOP PYTHON: $python skal findes og være version 3.11 eller nyere"
  exit 1
fi
exec "$python" -I -B "${0:A:h}/cli.py" "$@"
