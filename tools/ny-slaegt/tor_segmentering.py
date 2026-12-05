#!/usr/bin/env python3
"""Tør segmentering af en gitignoreret stamtavletekst mod et facit (7b L1a, S1's første måling).

Brug (lokalt, ikke i pytest eller CI: teksten er gitignoreret):

    python3 tools/ny-slaegt/tor_segmentering.py --tekst <råtekst> --profil <segmentprofil> \\
        --forventet '<json>' [--sha256 <tekstens forventede sha256>]

`--forventet` er et JSON-objekt (eller en sti til en JSON-fil) med totalerne `poster`,
`unummererede`, `uplacerede_linjer` og `kontekstlinjer` samt antal nummererede poster pr. linje. Ud over facit kræves 0 i
strukturtællingerne (ulæste overskrifter, poster uden linje/slægtled, slægtledsfald, dubletter,
huller), se segment.afvigelser_fra_facit.

Udskriver kun tal, romertal, linjenumre og sha'er (JSON) — aldrig bogtekst. Exit 0 = facit;
1 = afvigelse; 2 = tekstens sha afviger fra --sha256 (intet segmenteret).
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import io
import json
import sys
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / '.claude' / 'skills' / 'daa-extract' / 'scripts'
sys.path.insert(0, str(SCRIPTS))
import segment  # noqa: E402


def _facit(value: str) -> dict:
    tekst = value if value.lstrip().startswith('{') else Path(value).read_text(encoding='utf-8')
    facit = json.loads(tekst)
    if not isinstance(facit, dict) or not all(isinstance(v, int) for v in facit.values()):
        raise SystemExit('--forventet skal være et JSON-objekt med heltal')
    mangler = [f for f in ('uplacerede_linjer', 'kontekstlinjer') if f not in facit]
    if mangler:
        raise SystemExit(f'--forventet skal låse {", ".join(mangler)} (uplaceret tekst må aldrig være stille)')
    return facit


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--tekst', required=True)
    parser.add_argument('--profil', required=True)
    parser.add_argument('--forventet', required=True)
    parser.add_argument('--sha256')
    args = parser.parse_args(argv)

    profil = segment.UDGAVE_PROFILER.get(args.profil)
    if profil is None or 'linje_romertal_kontekst' not in profil:
        raise SystemExit(f'ukendt eller ikke-generel segmentprofil: {args.profil}')
    facit = _facit(args.forventet)
    data = Path(args.tekst).read_bytes()
    sha = hashlib.sha256(data).hexdigest()
    if args.sha256 is not None and sha != args.sha256:
        print(json.dumps({'tekst_sha256': sha, 'forventet_sha256': args.sha256, 'status': 'sha_afviger'}))
        return 2
    tekst = data.decode('utf-8')
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        # Som segment.main: str.splitlines(), der også deler ved sideskift (\f).
        posts, rapport = segment.segmenter_stamtavle_generel(tekst.splitlines(), profil)
    afvigelser = segment.afvigelser_fra_facit(rapport, facit)
    # Rapportens linjenumre tæller splitlines(); til opslag i filen omregnes de til \n-linjer.
    starter, offset = [], 0
    for del_ in tekst.splitlines(True):
        starter.append(offset)
        offset += len(del_)
    rapport['ulaeste_overskrifter_fillinje'] = [tekst.count('\n', 0, starter[n - 1]) + 1
                                                for n in rapport['ulaeste_overskrifter']]
    unummererede = [p for p in posts if p['postklasse'] == 'unummereret']
    print(json.dumps({
        'tekst_sha256': sha,
        'profil': args.profil,
        'rapport': rapport,
        'unummererede': [{**{felt: p[felt] for felt in ('efter_lokal_id', 'foer_lokal_id') if felt in p},
                          'unummereret_nr': p['unummereret_nr'],
                          'tegn': len(p['raw_text'])} for p in unummererede],
        'afvigelser': afvigelser,
        'status': 'facit' if not afvigelser else 'afviger',
    }, ensure_ascii=False, sort_keys=True))
    return 0 if not afvigelser else 1


if __name__ == '__main__':
    sys.exit(main())
