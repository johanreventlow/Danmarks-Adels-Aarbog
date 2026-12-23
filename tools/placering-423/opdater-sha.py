#!/usr/bin/env python3
"""Skriver de fem filers SHA-256 ind i koer.zsh. Køres efter hver ændring af filerne, før review."""
import hashlib
import re
from pathlib import Path

HER = Path(__file__).resolve().parent
fil = HER / 'koer.zsh'
s = fil.read_text('utf-8')
for navn in ('poster.json', 'indlaes.sql', 'skriv.sql', 'fortryd.sql', 'efter.sql'):
    sha = hashlib.sha256((HER / navn).read_bytes()).hexdigest()
    s, n = re.subn(rf'(?m)^(  {re.escape(navn)} +)\S+$', rf'\g<1>{sha}', s)
    if n != 1:
        raise SystemExit(f'OPDATER_SHA: {navn}')
fil.write_text(s, 'utf-8')
print('OPDATER_SHA_OK')
