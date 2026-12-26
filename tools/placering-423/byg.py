#!/usr/bin/env python3
"""#423 punkt 13: bygger poster.json (V-82..V-92) ud fra bogens tekst med 5c-1's egen manifestbygger.

Brug: python3 -I tools/placering-423/byg.py <raw_full.txt> <ud.json>
Filen rummer kun nøgler, tal og overskrifternes tegnpositioner; ingen navne. `eksisterende` binder kørslen til de 580
øvrige placeringer i slægten: antal og sha256 over deres værdier (samme tekst beregnes i skriv.sql).
"""
import hashlib
import json
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
SKILL = ROD / '.claude/skills/daa-extract'
sys.path.insert(0, str(SKILL / 'scripts'))
import build_header_manifest as bhm  # noqa: E402

NOEGLER = [f'V-{n}' for n in range(82, 93)]
FELTER = ('record_key', 'entry_code', 'printed_number', 'generation_local', 'generation_label_raw', 'generation_global',
          'kuld_label', 'section_path', 'header_ids')


def linje(p: dict) -> str:
    def t(v):
        return '' if v is None else str(v)
    return '|'.join([p['record_key'], p['entry_code'], *(t(p[k]) for k in (
        'printed_number', 'generation_local', 'generation_label_raw', 'generation_global', 'kuld_label')),
        ','.join(p['section_path'])])


def main(raw_sti: str, ud_sti: str) -> int:
    raw = Path(raw_sti).read_bytes()
    profil = json.loads((SKILL / 'references/reimport-profiles/daa-2018-20-source-evidence-v1.json').read_text('utf-8'))
    m = bhm.build_manifest(raw, {'raw_text_sha256': profil['raw_text_sha256'],
                                 'entry_codes': ['I', 'II', 'III', 'IV', 'V']}, [], [])
    if not all(m['invariants'].values()):
        raise SystemExit('BYG423_INVARIANTER')
    poster = [p for p in m['placements'] if p['record_key'] in NOEGLER]
    oevrige = [p for p in m['placements'] if p['record_key'] not in NOEGLER]
    if [p['record_key'] for p in poster] != NOEGLER:
        raise SystemExit('BYG423_POSTER')
    tekst = '\n'.join(sorted((linje(p) for p in oevrige), key=lambda s: s.encode('utf-8')))
    ud = {
        'source_id': 1,
        'slaegt': 'Reventlow',
        'header_rule_version': m['header_rule_version'],
        'rendition_sha256': hashlib.sha256(raw).hexdigest(),
        'eksisterende': {'antal': len(oevrige), 'sha256': hashlib.sha256(tekst.encode('utf-8')).hexdigest()},
        'poster': [{k: p[k] for k in FELTER} for p in poster],
    }
    Path(ud_sti).write_text(json.dumps(ud, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    print(f"BYG423_OK poster={len(poster)} eksisterende={len(oevrige)} {ud['eksisterende']['sha256']}")
    return 0


if __name__ == '__main__':
    raise SystemExit(main(*sys.argv[1:]))
