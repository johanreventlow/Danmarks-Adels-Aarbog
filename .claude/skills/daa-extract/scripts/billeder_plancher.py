#!/usr/bin/env python3
"""Udtræk portrætter fra en ældre udgaves plancher (ét portræt pr. side) til et manifest for R/billeder-2018-20-load.R.

  billeder_plancher.py --pdf P --liste <ud>/billeder.json --ud <ud>

Listen er lavet i hånden ud fra billedteksterne og rummer navne: liste, billeder og manifest må kun ligge i det private
kilderepo.  Kun sider på allowlisten i `ocr_forbered.py` udtrækkes.  Programmet viser kun antal.

billeder.json: {"udgave": "1948", "kilde": "<source.import_key>", "billeder": [{
  "side": PDF-side, "planche_ved": trykt nabo-side, "post": postnøgle, "titel": billedteksten,
  "aegtefaelle": {"navn": …, "aar": [født, død]}   kun når portrættet viser postens ægtefælle
  "kunstner", "teknik": valgfri
  "beskaer": [venstre, top, højre, bund] i pixel   papirkanten, der skæres væk}]}
"""
from __future__ import annotations

import argparse
import json
import subprocess
import tempfile
from pathlib import Path

import ocr_forbered
from billeder_2018_20 import lav_varianter


def stoerste_farvebillede(billeder: list[dict]) -> int:
    """Indekset på portrættet: plancherne har to svage papirlag, selve billedet (størst) og et vandmærke (ikke rgb)."""
    rgb = [i for i, b in enumerate(billeder) if b["color"] == "rgb"]
    if not rgb:
        raise ocr_forbered.ForberedError("INTET_PORTRAET")
    return max(rgb, key=lambda i: billeder[i]["width"] * billeder[i]["height"])


def post_til_manifest(post: dict, udgave: str) -> dict:
    """Felterne, som indlæsningen læser; `post` peger på personen eller på den, personen er gift med."""
    gift = post.get("aegtefaelle")
    return {
        "noegle": f"daa-{udgave}-s{post['side']:04d}-1", "side": post["side"], "titel": post["titel"],
        "kildested": f"planche ved s. {post['planche_ved']}", "kunstner": post.get("kunstner"), "datering": None,
        "slags": "portræt", "teknik": post.get("teknik"), "ekstra_tekst": False,
        "klasse": "aegtefaelle" if gift else "egen", "refs": [] if gift else [post["post"]],
        "aegtefaelle_anker": post["post"] if gift else None,
        "aegtefaelle_navn": gift["navn"] if gift else None, "aegtefaelle_aar": gift["aar"] if gift else None,
    }


def udtraek(pdf: Path, side: int, beskaer: list[int], maal: Path) -> None:
    from PIL import Image

    alle = subprocess.run(["pdfimages", "-list", "-f", str(side), "-l", str(side), str(pdf)],
                          capture_output=True, text=True, check=True).stdout.splitlines()[2:]
    # Maskerne har også et nummer, så de skal tælles med; `billeder_paa_side` springer dem over.
    numre = [i for i, linje in enumerate(alle) if linje.split()[2] == "image"]
    nr = numre[stoerste_farvebillede(ocr_forbered.billeder_paa_side(pdf, side))]
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["pdfimages", "-png", "-f", str(side), "-l", str(side), str(pdf), f"{tmp}/b"], check=True)
        with Image.open(f"{tmp}/b-{nr:03d}.png") as im:
            v, t, h, b = beskaer
            im.convert("RGB").crop((v, t, im.width - h, im.height - b)).save(maal, "JPEG", quality=92)


def byg(pdf: Path, liste: dict, ud: Path) -> dict:
    udgave = liste["udgave"]
    ocr_forbered.kontroller_udgave(f"daa:{udgave}", ocr_forbered.sha256_fil(pdf), [p["side"] for p in liste["billeder"]])
    billeder = []
    for post in liste["billeder"]:
        rec = post_til_manifest(post, udgave)
        large = ud / f"{rec['noegle']}-large.jpg"
        udtraek(pdf, post["side"], post["beskaer"], large)
        billeder.append(rec | lav_varianter(large, None, ud, rec["noegle"]))
    return {"udgave": udgave, "kilde": liste["kilde"], "billeder": billeder}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for navn in ("pdf", "liste", "ud"):
        ap.add_argument(f"--{navn}", type=Path, required=True)
    a = ap.parse_args(argv)
    manifest = byg(a.pdf, json.loads(a.liste.read_text(encoding="utf-8")), a.ud)
    (a.ud / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{len(manifest['billeder'])} billeder")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
