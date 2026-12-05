#!/usr/bin/env python3
"""Lokal accept af r2's kildeevidens på den gitignorerede tekst (7b L1a Task 10). Ikke pytest, ikke CI.

Brug:

    python3 tools/ny-slaegt/r2_kildeevidens.py --rendition work_2018_saerudgave/task-12d/rendition_7b.txt \\
        --profile .claude/skills/daa-extract/references/reimport-profiles/daa-2018-20-r2-source-evidence-v1.json \\
        --stamtavle-sider 370-384,404,406-409 --forventet '{"VI":43,"VII":10,"VIII":15,"S404":25,"unummererede":6}' \\
        [--slaegt-profil <slaegt-tekst-profil.json> --slaegt-tekster work_2018_saerudgave/task-12d/slaegt_tekster_7b.json] \\
        [--output-dir work_2018_saerudgave/r2-manifester]

Kontrollerer, at renditionens sha matcher profilen, at sidemarkørerne er præcis profilens sider, at
segmenteringen (generel profil, kun stamtavlesiderne) giver facit, at ALLE poster ankres som eksakte spænd
(0 spændfejl) i hele renditionen, og tæller poster, som eligibility-politikkens årstalsregel (v2) udelukker.

Udskriver kun tal, romertal og koordinater (JSON), aldrig bogtekst eller navne. Manifesterne indeholder
verbatim-tekst og skrives derfor kun til en mappe under en `work_*`-sti (gitignoreret; aldrig work_presens*).
Exit 0 = alt grønt; 1 = afvigelse; 2 = rendition-sha afviger.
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
import build_source_evidence_manifest as manifest_builder  # noqa: E402
import build_source_evidence_rendition as rendition  # noqa: E402
import evidence_runner  # noqa: E402
import segment  # noqa: E402
from reimport_profile import load_profile  # noqa: E402


def _tjek_output_dir(sti: Path) -> Path:
    dele = sti.resolve().parts
    if not any(d.startswith('work_') and not d.startswith('work_presens') for d in dele) \
            or any(d.startswith('work_presens') for d in dele):
        raise SystemExit('--output-dir skal ligge under en gitignoreret work_*-mappe (ikke work_presens*)')
    return sti


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--rendition', required=True)
    ap.add_argument('--profile', required=True)
    ap.add_argument('--stamtavle-sider', required=True)
    ap.add_argument('--forventet', required=True,
                    help='JSON: antal nummererede pr. linje (romertal) + "unummererede"')
    ap.add_argument('--slaegt-profil')
    ap.add_argument('--slaegt-tekster')
    ap.add_argument('--output-dir')
    args = ap.parse_args(argv)

    profil = load_profile(Path(args.profile))
    data = Path(args.rendition).read_bytes()
    sha = hashlib.sha256(data).hexdigest()
    if sha != profil['raw_text_sha256']:
        print(json.dumps({'status': 'rendition_sha_afviger', 'rendition_sha256': sha,
                          'profil_sha256': profil['raw_text_sha256']}))
        return 2
    rendition.check_page_markers(data, rendition.profile_pages(profil))

    forventet = json.loads(args.forventet if args.forventet.lstrip().startswith('{')
                           else Path(args.forventet).read_text(encoding='utf-8'))
    unum_forventet = forventet.pop('unummererede')
    baseline = sorted(f'{linje}.{nr}' for linje, antal in forventet.items() for nr in range(1, antal + 1))

    sider = rendition.parse_sider(args.stamtavle_sider)
    tekst = data.decode('utf-8')
    stamtavle = rendition.restrict_to_pages(tekst, sider)
    spec = segment.UDGAVE_PROFILER[profil['segment_profile']]
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        posts, rapport = segment.segmenter_stamtavle_generel(stamtavle.splitlines(), spec)
    afvigelser = []
    if rapport['ulaeste_overskrifter']:
        afvigelser.append('SEGMENTERING_ULAEST')
    try:
        ids = rendition.segment_parity(posts, baseline, profil['expected_counts']['source_evidence'],
                                       udgave=profil['segment_profile'], sider=sider)
    except rendition.RenditionError as fejl:
        ids = []
        afvigelser.append(str(fejl))
    unummererede = [p for p in posts if p['postklasse'] == 'unummereret']
    if len(unummererede) != unum_forventet:
        afvigelser.append('UNUMMEREREDE_ANTAL')

    resultat = {'rendition_sha256': sha, 'sider_i_renditionen': len(rendition.profile_pages(profil)),
                'poster': len(posts), 'unummererede': len(unummererede),
                'parity_ids': len(ids), 'rapport': {k: rapport[k] for k in ('poster', 'pr_linje')}}
    manifest = None
    try:
        manifest = manifest_builder.build_manifest(profil, data, posts)
        resultat['person_post_operationer'] = len(manifest['operations'])
        resultat['spaendfejl'] = 0
        resultat['noegler_unikke'] = len({o['source_record_key'] for o in manifest['operations']})
        resultat['unummererede_noegler_record_form'] = sum(
            1 for o in manifest['operations'] if o['source_record_key'].startswith('record-'))
        resultat['manifest_content_sha256'] = manifest['manifest_content_sha256']
        digest = rendition.segment_digest(posts, profil)
        resultat['segment_digest_sha256'] = digest['digest_sha256']
    except manifest_builder.ManifestError as fejl:
        resultat['spaendfejl'] = 1
        afvigelser.append(str(fejl))

    # Eligibility v2's årstalsregel pr. post: kun koordinater, aldrig tekst.
    udelukkede = []
    stoerste = {}
    kun_tolerant = 0
    for post in posts:
        if evidence_runner.tekstaar_over_graense(post['raw_text'], evidence_runner.DOEDSGRAENSE_DEFAULT):
            noegle = post['lokal_id']
            if noegle is None:
                retning, anker = manifest_builder.unummereret_lokal_anker(post)
                noegle = f"{retning} {anker} #{post['unummereret_nr']}"
            udelukkede.append(noegle)
            # Rene ciffervinduer (uden OCR-rettelse) over grænsen; er der ingen, skyldes udelukkelsen kun OCR.
            tekst_r = post['raw_text']
            over = [int(tekst_r[i:i + 4]) for i in range(len(tekst_r) - 3)
                    if tekst_r[i:i + 4].isascii() and tekst_r[i:i + 4].isdigit()
                    and evidence_runner.DOEDSGRAENSE_DEFAULT < int(tekst_r[i:i + 4]) <= evidence_runner.TEKSTAAR_AAR_MAX]
            if over:
                stoerste[noegle] = max(over)
            else:
                kun_tolerant += 1
    # Profilens regel (rendition_metadata.tekstaar_regel) afgør, om årstal faktisk udelukker; tallet over er
    # hypotetisk (grænsen 1906) og vises kun som information, når reglen er slået fra.
    regel = evidence_runner.tekstaar_regel_tilstand(
        profil['writer_config']['rendition_metadata'].get('tekstaar_regel', evidence_runner.REGEL_MANGLER))
    resultat['tekstaar_regel_aktiv'] = regel['aktiv']
    resultat['aar_over_graense_hypotetisk_1906'] = {
        'antal': len(udelukkede), 'poster': udelukkede,
        'stoerste_streng_aar_pr_post': stoerste, 'kun_ocr_tolerant': kun_tolerant}
    resultat['udelukket_af_aarstalsreglen'] = len(udelukkede) if regel['aktiv'] else 0

    slaegt_manifest = None
    if args.slaegt_profil and args.slaegt_tekster:
        sprofil = load_profile(Path(args.slaegt_profil))
        tekster = json.loads(Path(args.slaegt_tekster).read_text(encoding='utf-8'))
        try:
            slaegt_manifest = manifest_builder.build_manifest(sprofil, data, [], slaegt_tekster=tekster)
            resultat['slaegt_tekst_operationer'] = len(slaegt_manifest['operations'])
            resultat['slaegt_tekst_aar_over_graense'] = sum(
                1 for t in tekster if evidence_runner.tekstaar_over_graense(
                    t['raw_text'], evidence_runner.DOEDSGRAENSE_DEFAULT))
        except manifest_builder.ManifestError as fejl:
            afvigelser.append(f'SLAEGT_TEKST:{fejl}')

    if args.output_dir and manifest is not None:
        ud = _tjek_output_dir(Path(args.output_dir))
        ud.mkdir(parents=True, exist_ok=True)
        (ud / 'person-post-manifest.json').write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        if slaegt_manifest is not None:
            (ud / 'slaegt-tekst-manifest.json').write_text(
                json.dumps(slaegt_manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        resultat['skrevet_til'] = 'output-dir'
    resultat['afvigelser'] = afvigelser
    resultat['status'] = 'facit' if not afvigelser else 'afviger'
    print(json.dumps(resultat, ensure_ascii=False, indent=2, sort_keys=True))
    return 0 if not afvigelser else 1


if __name__ == '__main__':
    sys.exit(main())
