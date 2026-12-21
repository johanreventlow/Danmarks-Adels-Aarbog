#!/usr/bin/env python3
"""Kontrollér PR 3's r2-segmentering og strukturprofiler mod lokale arbejdsfiler.

Kør lokalt med --tekst <raw_370_384_404_412.txt> --slaegt-tekster <slaegt_tekster_7b.json>.
JSON-resultatet indeholder kun tal og SHA-256-værdier. Exit 0 ved match,
1 ved afvigende tællinger eller slugs, 2 ved læsefejl eller afvigende teksthash.
"""
from __future__ import annotations

import argparse
from collections import Counter
import contextlib
import hashlib
import io
import json
from pathlib import Path
import sys

DAA_EXTRACT = Path(__file__).resolve().parents[2] / ".claude" / "skills" / "daa-extract"
sys.path.insert(0, str(DAA_EXTRACT / "scripts"))
import reimport_profile  # noqa: E402
import segment  # noqa: E402

TEKST_SHA256 = "0576e3d3973803cf85259a0c7d31166ffb0547af5f09c8c37a3c647a50be2e00"
FOREKOMSTER = {
    "tekst": 48,
    "slaegtled": 25,
    "gruppebeskrivelse": 24,
    "gruppeindledning": 7,
    "aegteskab": 3,
    "efterskrift": 1,
    "billedtekst": 12,
    "overskriftsfortsaettelse": 10,
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tekst", required=True, type=Path)
    parser.add_argument("--slaegt-tekster", required=True, type=Path)
    args = parser.parse_args()
    try:
        data = args.tekst.read_bytes()
        sha = hashlib.sha256(data).hexdigest()
        if sha != TEKST_SHA256:
            print(json.dumps({"tekst_sha256": sha, "forventet_sha256": TEKST_SHA256}))
            return 2
        tekster = json.loads(args.slaegt_tekster.read_text(encoding="utf-8"))
        tekst_slugs = {tekst["slaegt_slug"] for tekst in tekster}
        profiler = DAA_EXTRACT / "references" / "reimport-profiles"
        profil_slugs = [
            reimport_profile.load_profile(fil)["struktur"]["slaegt"]["slug"]
            for fil in profiler.glob("ny-slaegt-struktur-*-v1.json")
        ]
    except (OSError, ValueError, KeyError, TypeError):
        print(json.dumps({"inputfejl": 1}))
        return 2

    linjer = data.decode("utf-8", errors="replace").splitlines()
    profil = segment.UDGAVE_PROFILER["2018-20-r2"]
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        kandidater = segment.strukturkandidater(linjer, profil)
        _, rapport = segment.segmenter_stamtavle_generel(linjer, profil)

    klassifikationer = profil["strukturklassifikationer"]
    shaer = [k["sha256"] for k in kandidater]
    forekomster = Counter(klassifikationer.get(sha) for sha in shaer)
    resultat = {
        "kandidater": len(shaer),
        "unikke_kandidater": len(set(shaer)),
        "forekomster_pr_type": {art: forekomster[art] for art in FOREKOMSTER},
        "andre_forekomster": sum(antal for art, antal in forekomster.items() if art not in FOREKOMSTER),
        "uplacerede_linjer": rapport["uplacerede_linjer"],
        "kontekstlinjer": rapport["kontekstlinjer"],
        "ulaeste_overskrifter": len(rapport["ulaeste_overskrifter"]),
        "nummererede": rapport["poster"],
        "unummererede": rapport["unummererede"],
        "strukturprofiler": len(profil_slugs),
        "tekster": len(tekster),
        "slugs_kun_i_profiler": len(set(profil_slugs) - tekst_slugs),
        "slugs_kun_i_tekster": len(tekst_slugs - set(profil_slugs)),
    }
    forventet = {
        "kandidater": 130,
        "unikke_kandidater": 109,
        "forekomster_pr_type": FOREKOMSTER,
        "andre_forekomster": 0,
        "uplacerede_linjer": 13,
        "kontekstlinjer": 11,
        "ulaeste_overskrifter": 0,
        "nummererede": 93,
        "unummererede": 8,
        "strukturprofiler": 3,
        "tekster": 3,
        "slugs_kun_i_profiler": 0,
        "slugs_kun_i_tekster": 0,
    }
    print(json.dumps({"tekst_sha256": sha, **resultat}, sort_keys=True))
    return 0 if resultat == forventet else 1


if __name__ == "__main__":
    sys.exit(main())
