#!/usr/bin/env python3
"""Udskriv r2-strukturkandidater uden kilde- eller posttekst."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / '.claude' / 'skills' / 'daa-extract' / 'scripts'))

import segment  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('raw_text', type=Path)
    args = parser.parse_args()
    lines = args.raw_text.read_text(encoding='utf-8', errors='replace').splitlines()
    profile = segment.UDGAVE_PROFILER['2018-20-r2']
    json.dump(segment.strukturkandidater(lines, profile), sys.stdout, indent=2)
    sys.stdout.write('\n')


if __name__ == '__main__':
    main()
